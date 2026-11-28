# Spark Structured Streaming CDC lab

This optional service adds a real stream-processing stage between Kafka and ClickHouse.

## Use case

Imagine the event stream is no longer just a direct copy of database rows. Before analytical storage, you may need to:

- normalize or enrich events from multiple topics;
- join customer changes with reference data;
- compute rolling aggregates or session windows;
- apply business rules and route invalid events to a dead-letter topic;
- process large event volumes with a distributed Spark cluster.

Spark Structured Streaming is useful for these transformations. It reads Debezium's Kafka topic, parses the CDC envelope, selects the correct row image (`before` for deletes, `after` for create/update), and writes a versioned change record to ClickHouse.

## Run

Start the base stack and register Debezium:

```bash
docker compose up -d
bash scripts/register-connector.sh
```

Start the optional Spark profile:

```bash
docker compose --profile spark up -d --build spark
docker compose logs -f spark
```

The Spark container downloads the Kafka source and ClickHouse JDBC packages from Maven when it starts. The first start needs internet access.

Generate source changes:

```bash
docker compose exec postgres psql -U cdc -d inventory -c \
  "INSERT INTO public.customers (name, email) VALUES ('Spark Learner', 'spark@example.com');"

docker compose exec postgres psql -U cdc -d inventory -c \
  "UPDATE public.customers SET email = 'spark.updated@example.com' WHERE name = 'Spark Learner';"

docker compose exec postgres psql -U cdc -d inventory -c \
  "DELETE FROM public.customers WHERE name = 'Spark Learner';"
```

Inspect the Spark sink:

```sql
SELECT id, name, email, version, is_deleted
FROM cdc.customers_spark
ORDER BY id, version;

SELECT id, name, email
FROM cdc.customers_spark FINAL
WHERE is_deleted = 0
ORDER BY id;
```

Run these queries with clickhouse-client inside the ClickHouse container.

## How the code works

1. `readStream.format("kafka")` creates a streaming DataFrame over the Debezium topic.
2. `from_json` parses each Kafka value using the Debezium envelope schema.
3. The operation code is interpreted: `c` create, `u` update, `d` delete, `r` snapshot read.
4. The row image is selected from `after`, except deletes which use `before`.
5. A version is formed from Debezium's millisecond event timestamp and the Kafka offset. Events for one customer key stay in one Kafka partition, so the offset breaks same-millisecond ties for that key.
6. `foreachBatch` writes each micro-batch to ClickHouse over JDBC.
7. Spark checkpoints source progress under `/opt/spark-data/checkpoints/customers`, persisted in the `spark_checkpoints` Docker volume.

## Compare both ingestion paths

The original native ClickHouse path remains enabled and writes to `cdc.customers`. Spark writes to `cdc.customers_spark`. Both read the same Kafka topic using different consumer groups and separate destination tables.

| Concern | ClickHouse Kafka Engine | Spark Structured Streaming |
|---|---|---|
| Setup | Small and SQL-centric | More moving parts |
| Transformations | SQL materialized views | Full Spark DataFrame / SQL API |
| Enrichment | Straightforward projections | Joins, windows, stateful processing |
| Operational model | ClickHouse consumes Kafka | Separate Spark streaming application |
| Best fit | Direct Kafka-to-ClickHouse ingestion | Complex transformations before serving |

## Important learning notes

- This is a local single-process Spark learning setup (`local[*]`), not a production Spark cluster.
- The ClickHouse destination is separate so the two approaches do not compete for the same table.
- `foreachBatch` plus JDBC is at-least-once in this sample: a retry can append a duplicate. ReplacingMergeTree and the `version` column provide a current-state query pattern, but production systems should design idempotency and replay explicitly.
- Kafka offsets are partition-local. The source primary key is the Kafka message key, so updates for one customer stay on one partition; the offset breaks same-millisecond ties for that key.
- The checkpoint volume matters. Do not delete it if Spark should resume from prior offsets. To intentionally replay from the beginning, stop Spark and remove the checkpoint volume, then restart with `STARTING_OFFSETS=earliest`.
- This demo schema is narrow. Schema evolution, malformed-event handling, dead-letter routing, authentication, and production deployment sizing are follow-up exercises.