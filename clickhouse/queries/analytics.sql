-- Refresh the Cube summary tables (CustomerAnalytics / CustomerDailyActivity)
-- from the live CDC facts, on demand.
--
-- Since clickhouse/init/02-analytics.sql defines them as REFRESHABLE
-- materialized views (REFRESH EVERY 60 SECOND), they refresh themselves and
-- this script is only needed for an immediate rebuild — e.g. right after a
-- big backfill, or while demoing with fresh seeded data.
--
-- Run with:
--   ./scripts/refresh_analytics.sh
-- or manually:
--   docker compose exec -i clickhouse clickhouse-client \
--     --user default --password clickhouse --database cdc \
--     < clickhouse/queries/analytics.sql

-- Rebuild from scratch. TRUNCATE is required for the daily rollup
-- (SummingMergeTree would otherwise double-count) and keeps analytics
-- consistent with the facts. The scheduled refresh runs atomically and
-- will replace these rows with a fresh full rebuild within a minute, so
-- any overlap between this script and the scheduler is self-healing.
TRUNCATE TABLE cdc.customer_analytics;
TRUNCATE TABLE cdc.customer_daily_activity;

-- State comes from the native Kafka-engine projection (cdc.customers);
-- measures from Spark's CDC facts. Both are ReplacingMergeTrees with
-- eventual dedup, so read them with FINAL for exact results.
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
FROM (SELECT * FROM cdc.customers FINAL) AS s
LEFT JOIN (
    SELECT event_id, argMax(customer_id, source_offset) AS customer_id,
           any(operation) AS operation, any(email_valid) AS email_valid,
           argMax(event_time, source_offset) AS event_time
    FROM cdc.customer_cdc_events_spark FINAL
    GROUP BY event_id
) AS e ON e.customer_id = s.id
GROUP BY s.id, s.name, s.email, s.is_deleted, s.created_at;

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
    FROM cdc.customer_cdc_events_spark FINAL
    GROUP BY event_id
)
GROUP BY event_date, email_domain, operation;

-- Show what the scheduled refreshes are doing.
SELECT name, last_refresh_status, last_refresh_time, next_refresh_time
FROM system.view_refreshes
WHERE database = 'cdc';