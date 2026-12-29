-- Kept for reference: the table is now created by clickhouse/init/01-schema.sql.
-- One row per Kafka source record; event_id is partition:offset.
-- Note: event_time is plain DateTime, not DateTime64(..., 'UTC') — the
-- ClickHouse JDBC driver reports tz-aware DateTime64 as
-- TIMESTAMP_WITH_TIMEZONE, which Spark's JDBC catalog cannot map.
CREATE TABLE IF NOT EXISTS cdc.customer_cdc_events_spark
(
    event_id String,
    customer_id UInt64,
    operation LowCardinality(String),
    email_domain String,
    event_time DateTime,
    email_valid UInt8,
    source_partition Int32,
    source_offset UInt64
)
ENGINE = ReplacingMergeTree(source_offset)
ORDER BY event_id;

-- Customer changes grouped by email domain and minute.
-- FINAL removes retried duplicate event_id rows during the query.
SELECT
    toStartOfMinute(event_time) AS minute,
    email_domain,
    countIf(operation = 'c') AS creates,
    countIf(operation = 'u') AS updates,
    countIf(operation = 'd') AS deletes,
    countIf(email_valid = 0) AS invalid_email_events
FROM cdc.customer_cdc_events_spark FINAL
GROUP BY minute, email_domain
ORDER BY minute DESC, email_domain;

-- Inspect invalid email events.
SELECT customer_id, operation, email_domain, event_time, event_id
FROM cdc.customer_cdc_events_spark FINAL
WHERE email_valid = 0
ORDER BY event_time DESC;
