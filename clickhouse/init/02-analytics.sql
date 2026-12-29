-- Dimensional summary tables for CDC analytics, exposed via Cube as
-- CustomerAnalytics and CustomerDailyActivity.
--
-- These are REFRESHABLE materialized views: ClickHouse owns their freshness
-- (REFRESH EVERY 60 SECOND) and rebuilds them from the CDC facts on a
-- schedule. Nothing external needs to run, so the dashboard can never serve
-- stale summaries silently.
--
-- Refreshable MVs are experimental in ClickHouse 24.8; the server enables
-- them via the allow_experimental_refreshable_materialized_view setting
-- (configured in docker-compose.yml for the clickhouse service).
--
-- Source dedup: cdc.customers and cdc.customer_cdc_events_spark are
-- ReplacingMergeTrees whose dedup is eventual, so refresh queries apply
-- FINAL to read exact, deduplicated state.
CREATE TABLE IF NOT EXISTS cdc.customer_analytics
(
    -- Dimensions
    customer_id UInt64,
    name String,
    email String,
    email_domain LowCardinality(String),
    email_valid UInt8,
    is_deleted UInt8,
    signup_date Date,
    last_event_date Date,
    -- Measures
    total_events UInt64,
    creates UInt64,
    updates UInt64,
    deletes UInt64,
    invalid_email_events UInt64,
    days_since_signup UInt32
)
ENGINE = ReplacingMergeTree(last_event_date)
ORDER BY customer_id;

-- Dimensional rollup: activity by day / domain / operation.
CREATE TABLE IF NOT EXISTS cdc.customer_daily_activity
(
    event_date Date,
    email_domain LowCardinality(String),
    operation LowCardinality(String),
    events UInt64,
    unique_customers UInt64
)
ENGINE = SummingMergeTree((events, unique_customers))
PARTITION BY toYYYYMM(event_date)
ORDER BY (event_date, email_domain, operation);

-- Full refresh every 60s. Each refresh atomically replaces the view contents.
CREATE MATERIALIZED VIEW IF NOT EXISTS cdc.customer_analytics_refresh
REFRESH EVERY 60 SECOND
TO cdc.customer_analytics
AS
SELECT
    s.id AS customer_id,
    s.name,
    s.email,
    lower(extract(s.email, '^[^@]+@(.+)$')) AS email_domain,
    toUInt8(match(s.email, '^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$')) AS email_valid,
    s.is_deleted,
    toDate(s.created_at) AS signup_date,
    toDate(max(e.event_time)) AS last_event_date,
    count(e.event_id) AS total_events,
    countIf(e.operation = 'c') AS creates,
    countIf(e.operation = 'u') AS updates,
    countIf(e.operation = 'd') AS deletes,
    countIf(e.email_valid = 0) AS invalid_email_events,
    dateDiff('day', toDate(s.created_at), toDate(now())) AS days_since_signup
FROM (SELECT * FROM cdc.customers FINAL) AS s
LEFT JOIN (
    SELECT event_id, argMax(customer_id, source_offset) AS customer_id,
           any(operation) AS operation, any(email_valid) AS email_valid,
           argMax(event_time, source_offset) AS event_time
    FROM cdc.customer_cdc_events_spark FINAL
    GROUP BY event_id
) AS e ON e.customer_id = s.id
GROUP BY s.id, s.name, s.email, s.is_deleted, s.created_at;

CREATE MATERIALIZED VIEW IF NOT EXISTS cdc.customer_daily_activity_refresh
REFRESH EVERY 60 SECOND
TO cdc.customer_daily_activity
AS
SELECT
    toDate(event_time) AS event_date,
    email_domain,
    operation,
    count() AS events,
    uniqExact(customer_id) AS unique_customers
FROM (
    SELECT event_id, any(customer_id) AS customer_id, any(operation) AS operation,
           any(email_domain) AS email_domain, any(event_time) AS event_time
    FROM cdc.customer_cdc_events_spark FINAL
    GROUP BY event_id
)
GROUP BY event_date, email_domain, operation;

-- Manual refresh (on-demand, e.g. right after a big backfill):
--   SYSTEM STOP REFRESH cdc.customer_analytics_refresh;
--   INSERT INTO ... (see clickhouse/queries/analytics.sql)
--   SYSTEM START REFRESH cdc.customer_analytics_refresh;

-- ---------------------------------------------------------------------------
-- Example analytical queries
-- ---------------------------------------------------------------------------

-- Signups by day: dimension = signup_date, measures = customers & events.
SELECT
    signup_date,
    count() AS customers,
    sum(creates) AS create_events,
    sum(updates) AS update_events,
    sum(deletes) AS delete_events
FROM cdc.customer_analytics
GROUP BY signup_date
ORDER BY signup_date;

-- Signup quality by email domain: which domains churn or carry bad data?
SELECT
    email_domain,
    count() AS customers,
    countIf(is_deleted = 1) AS deleted_customers,
    sum(invalid_email_events) AS invalid_email_events,
    avg(days_since_signup) AS avg_age_days
FROM cdc.customer_analytics
GROUP BY email_domain
ORDER BY customers DESC
LIMIT 20;

-- Churn analysis: deletions by signup cohort.
SELECT
    signup_date,
    countIf(is_deleted = 1) AS churned,
    count() AS total,
    round(100 * countIf(is_deleted = 1) / count(), 2) AS churn_pct
FROM cdc.customer_analytics
GROUP BY signup_date
HAVING churned > 0
ORDER BY signup_date DESC;