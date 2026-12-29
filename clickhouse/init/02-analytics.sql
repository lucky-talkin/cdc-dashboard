-- Dimensional summary table for CDC analytics.
-- One row per customer (a dimension), enriched with derived dimensions and
-- measures aggregated from the CDC event stream in customer_cdc_events_spark.
--
-- Rebuild from scratch any time with:
--   TRUNCATE TABLE cdc.customer_analytics;
--   <run the INSERT from clickhouse/queries/analytics.sql>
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

-- Dimensional rollup table: signup / churn activity by day.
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