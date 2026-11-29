"""Read Debezium customer events and materialize state + analytics in ClickHouse.

The state table supports Customer 360 queries. The event table supports
email-domain analytics and data-quality monitoring.
"""
import os
from pyspark.sql import SparkSession
from pyspark.sql.functions import (
    coalesce, col, concat_ws, from_json, from_unixtime, lower, lit,
    regexp_extract, to_timestamp, when,
)
from pyspark.sql.types import LongType, StringType, StructField, StructType

BOOTSTRAP_SERVERS = os.getenv("KAFKA_BOOTSTRAP_SERVERS", "kafka:9092")
TOPIC = os.getenv("KAFKA_TOPIC", "dbserver1.public.customers")
CHECKPOINT = os.getenv("SPARK_CHECKPOINT_DIR", "/opt/spark-data/checkpoints/customers")
STARTING_OFFSETS = os.getenv("STARTING_OFFSETS", "earliest")
JDBC_URL = os.getenv("CLICKHOUSE_JDBC_URL", "jdbc:clickhouse://clickhouse:8123/cdc")
if "http_connection_provider=" not in JDBC_URL:
    JDBC_URL += ("&" if "?" in JDBC_URL else "?") + "http_connection_provider=HTTP_URL_CONNECTION"
CLICKHOUSE_USER = os.getenv("CLICKHOUSE_USER", "default")
CLICKHOUSE_PASSWORD = os.getenv("CLICKHOUSE_PASSWORD", "clickhouse")

customer_schema = StructType([
    StructField("id", LongType(), True),
    StructField("name", StringType(), True),
    StructField("email", StringType(), True),
    StructField("created_at", StringType(), True),
])
envelope_schema = StructType([
    StructField("op", StringType(), True),
    StructField("ts_ms", LongType(), True),
    StructField("before", customer_schema, True),
    StructField("after", customer_schema, True),
])

spark = (SparkSession.builder.appName("customers-debezium-cdc")
         .config("spark.sql.shuffle.partitions", "3")
         .config("spark.jars.packages",
                 "org.apache.spark:spark-sql-kafka-0-10_2.12:3.5.3,"
                 "com.clickhouse:clickhouse-jdbc:0.6.5").getOrCreate())
spark.sparkContext.setLogLevel("WARN")

kafka_events = (spark.readStream.format("kafka")
    .option("kafka.bootstrap.servers", BOOTSTRAP_SERVERS)
    .option("subscribe", TOPIC)
    .option("startingOffsets", STARTING_OFFSETS)
    .option("kafka.group.id", os.getenv("KAFKA_GROUP_ID", "spark-customers-cdc"))
    .load())

parsed = (kafka_events.select(
    col("partition"), col("offset"),
    from_json(col("value").cast("string"), envelope_schema).alias("event"))
    .where(col("event").isNotNull())
    .where(col("event.op").isin("c", "u", "d", "r")))

with_row = parsed.withColumn(
    "row",
    when(col("event.op") == "d", col("event.before")).otherwise(col("event.after")),
)

email = coalesce(col("row.email"), lit(""))
event_time = coalesce(
    from_unixtime((coalesce(col("event.ts_ms"), lit(0)).cast("double") / lit(1000.0)))
        .cast("timestamp"),
    lit("1970-01-01 00:00:00").cast("timestamp"),
)

# Keep the original versioned current-state record and add event-level fields
# for analytics. Kafka partition + offset uniquely identifies a source record.
records = (with_row.where(col("row").isNotNull()).select(
    col("row.id").cast("long").alias("id"),
    coalesce(col("row.name"), lit("")).alias("name"),
    email.alias("email"),
    coalesce(to_timestamp(col("row.created_at")),
             lit("1970-01-01 00:00:00").cast("timestamp")).alias("created_at"),
    (coalesce(col("event.ts_ms"), lit(0)).cast("long") * lit(1000000)
        + col("offset").cast("long")).alias("version"),
    when(col("event.op") == "d", lit(1)).otherwise(lit(0))
        .cast("long").alias("is_deleted"),
    concat_ws(":", col("partition").cast("string"), col("offset").cast("string"))
        .alias("event_id"),
    col("event.op").alias("operation"),
    event_time.alias("event_time"),
    lower(regexp_extract(email, r"@([^@]+)$", 1)).alias("email_domain"),
    when(email.rlike(r"^[^@\s]+@[^@\s]+\.[^@\s]+$"), lit(1))
        .otherwise(lit(0)).cast("long").alias("email_valid"),
    col("partition").cast("int").alias("source_partition"),
    col("offset").cast("long").alias("source_offset"),
))


def write_jdbc(df, table_name):
    (df.write.format("jdbc")
        .option("url", JDBC_URL)
        .option("dbtable", table_name)
        .option("driver", "com.clickhouse.jdbc.ClickHouseDriver")
        .option("user", CLICKHOUSE_USER)
        .option("password", CLICKHOUSE_PASSWORD)
        .option("batchsize", "1000")
        .option("numPartitions", "1")
        .mode("append").save())


def write_microbatch(batch_df, batch_id):
    if batch_df.rdd.isEmpty():
        return

    # Sink 1: versioned latest-state projection for Customer 360.
    state_columns = ["id", "name", "email", "created_at", "version", "is_deleted"]
    write_jdbc(batch_df.select(*state_columns), "customers_spark")

    # Sink 2: immutable CDC event facts for domain analytics and data quality.
    event_columns = [
        "event_id", "customer_id", "operation", "email_domain", "event_time",
        "email_valid", "source_partition", "source_offset",
    ]
    write_jdbc(batch_df.select(*[
        col("id").alias("customer_id") if name == "customer_id" else col(name)
        for name in event_columns
    ]), "customer_cdc_events_spark")
    print(f"Committed Spark micro-batch {batch_id} to state and analytics tables")


query = (records.writeStream.foreachBatch(write_microbatch)
    .option("checkpointLocation", CHECKPOINT)
    .trigger(processingTime="5 seconds").start())
query.awaitTermination()
