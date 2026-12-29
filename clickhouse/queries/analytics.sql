-- Populate / refresh the dimensional summary table from the CDC event facts.
-- Customers come from the current-state table (cdc.customers FINAL), measures
-- from customer_cdc_events_spark FINAL (deduplicated on event_id).
--
-- Run with:
--   docker compose exec -i clickhouse clickhouse-client \
--     --user default --password clickhouse \
--     < clickhouse/queries/analytics.sql
-- Rebuild at any time by truncating first:
--   TRUNCATE TABLE cdc.customer_analytics;

INSERT INTO cdc.customer_analytics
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
-- Note: ClickHouse doesn't accept "FROM table FINAL AS alias"; wrap in a subquery.
FROM (SELECT * FROM cdc.customers FINAL) AS s
LEFT JOIN (
    SELECT event_id, argMax(customer_id, source_offset) AS customer_id,
           any(operation) AS operation, any(email_valid) AS email_valid,
           argMax(event_time, source_offset) AS event_time
    FROM cdc.customer_cdc_events_spark
    GROUP BY event_id
) AS e ON e.customer_id = s.id
GROUP BY s.id, s.name, s.email, s.is_deleted, s.created_at;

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
-- ---------------------------------------------------------------------------
-- Populate the daily-activity rollup from the CDC event facts.
-- Re-run safely: truncate first to avoid double counting (SummingMergeTree).
--   TRUNCATE TABLE cdc.customer_daily_activity;
INSERT INTO cdc.customer_daily_activity
SELECT
    toDate(event_time) AS event_date,
    email_domain,
    operation,
    count() AS events,
    uniqExact(customer_id) AS unique_customers
FROM (
    SELECT event_id, any(customer_id) AS customer_id, any(operation) AS operation,
           any(email_domain) AS email_domain, any(event_time) AS event_time
    FROM cdc.customer_cdc_events_spark
    GROUP BY event_id
)
GROUP BY event_date, email_domain, operation;
