# Spark Structured Streaming CDC lab

This optional service adds a real stream-processing stage between Kafka and ClickHouse.

## Use case: Customer 360 + email-domain analytics

The job maintains two complementary ClickHouse projections from the same Debezium stream:

1. **Customer 360 state** in `cdc.customers_spark`: latest customer values, with delete markers.
2. **CDC event facts** in `cdc.customer_cdc_events_spark`: one record per Kafka partition/offset, including operation, event time, email domain, and an email-format quality flag.

This enables operational queries for current customers and analytical queries such as customer signups/updates/deletes by email domain, plus invalid-email monitoring. It is a deliberately small example of why Spark is useful before ClickHouse: business rules and derived columns can be implemented with DataFrame transformations rather than only a materialized-view projection.

## Run

Start the base stack and register Debezium:

```bash
docker compose up -d
bash scripts/register-connector.sh
```

Create the event analytics table. This is required for existing ClickHouse volumes because init scripts are only applied when the data directory is initialized:

```bash
docker compose exec -i clickhouse clickhouse-client \
  --user "$CLICKHOUSE_USER" --password "$CLICKHOUSE_PASSWORD" \
  < clickhouse/queries/spark-analytics.sql
```

If your shell does not have the ClickHouse variables exported, pass the values from your local `.env` or run clickhouse-client interactively and execute the CREATE TABLE statement from that SQL file.

Start or rebuild Spark:

```bash
docker compose --profile spark up -d --build --force-recreate spark
docker compose logs -f --tail=100 spark
```

## Generate changes

```bash
docker compose exec postgres psql -U cdc -d inventory -c \
  "INSERT INTO public.customers (name, email) VALUES ('Spark Learner', 'spark@example.com');"

docker compose exec postgres psql -U cdc -d inventory -c \
  "UPDATE public.customers SET email = 'spark.updated@example.com' WHERE name = 'Spark Learner';"

docker compose exec postgres psql -U cdc -d inventory -c \
  "INSERT INTO public.customers (name, email) VALUES ('Invalid Email Demo', 'not-an-email');"

docker compose exec postgres psql -U cdc -d inventory -c \
  "DELETE FROM public.customers WHERE name = 'Spark Learner';"
```

## Verify

Current customer state (the delete marker is filtered out):

```sql
SELECT id, name, email, created_at
FROM cdc.customers_spark FINAL
WHERE is_deleted = 0
ORDER BY id;
```

CDC analytics by email domain:

```sql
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
```

Find invalid email events:

```sql
SELECT customer_id, operation, email_domain, event_time, event_id
FROM cdc.customer_cdc_events_spark FINAL
WHERE email_valid = 0
ORDER BY event_time DESC;
```

Run SQL using `docker compose exec clickhouse clickhouse-client`.

## How it works

- Spark reads Debezium's JSON envelope from `dbserver1.public.customers`.
- `c`, `u`, and `r` use `after`; `d` uses `before`.
- The state projection retains the existing version calculation and delete marker.
- The event projection derives `event_id = partition:offset`, event time, lower-cased email domain, and a simple email-format validation flag.
- `foreachBatch` writes both projections through JDBC.
- The event table uses `ReplacingMergeTree` keyed by `event_id`, so retries can be collapsed at query time with `FINAL`.

## Important operational notes

- This is a local single-process Spark learning setup (`local[*]`), not a production Spark cluster.
- JDBC writes in `foreachBatch` are at-least-once. A batch can be retried, so sinks must be designed for replay. The event table's event key supports deduplication; the state table uses its existing versioned ReplacingMergeTree model.
- The two JDBC writes are not a cross-table transaction. If the second write fails after the first succeeds, Spark may retry the batch. ReplacingMergeTree handles repeated records at query/merge time, but this is not atomic multi-sink delivery.
- Keep the checkpoint volume. Do not remove it for a normal restart. Resetting it causes replay from the configured starting offsets.
- The email validation expression is intentionally illustrative, not a full RFC-compliant email validator.
- For production, add malformed-envelope quarantine, schema evolution handling, monitoring/alerts, and a durable idempotent sink strategy.
