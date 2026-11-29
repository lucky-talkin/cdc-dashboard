"""Read Debezium customer events from Kafka and materialize them in ClickHouse.

Demonstrates Kafka ingestion, JSON parsing, CDC operation handling, foreachBatch,
JDBC writes, and checkpoint-based recovery.
"""
import os
from pyspark.sql import SparkSession
from pyspark.sql.functions import coalesce, col, from_json, lit, to_timestamp, when
from pyspark.sql.types import LongType, StringType, StructField, StructType

BOOTSTRAP_SERVERS = os.getenv("KAFKA_BOOTSTRAP_SERVERS", "kafka:9092")
TOPIC = os.getenv("KAFKA_TOPIC", "dbserver1.public.customers")
CHECKPOINT = os.getenv("SPARK_CHECKPOINT_DIR", "/opt/spark-data/checkpoints/customers")
STARTING_OFFSETS = os.getenv("STARTING_OFFSETS", "earliest")
JDBC_URL = os.getenv("CLICKHOUSE_JDBC_URL", "jdbc:clickhouse://clickhouse:8123/cdc")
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
        .config(
                "spark.jars.packages",
                "org.apache.spark:spark-sql-kafka-0-10_2.12:3.5.3,"
                "com.clickhouse:clickhouse-jdbc:0.6.5"
            ).getOrCreate())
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

with_row = parsed.withColumn("row",
    when(col("event.op") == "d", col("event.before")).otherwise(col("event.after")))

records = (with_row.where(col("row").isNotNull()).select(
    col("row.id").cast("long").alias("id"),
    coalesce(col("row.name"), lit("")).alias("name"),
    coalesce(col("row.email"), lit("")).alias("email"),
    coalesce(to_timestamp(col("row.created_at")),
             lit("1970-01-01 00:00:00").cast("timestamp")).alias("created_at"),
    (coalesce(col("event.ts_ms"), lit(0)).cast("long") * lit(1000000)
        + col("offset").cast("long")).alias("version"),
    when(col("event.op") == "d", lit(1)).otherwise(lit(0))
        .cast("long").alias("is_deleted")))

def write_microbatch(batch_df, batch_id):
    if batch_df.rdd.isEmpty():
        return
    (
        batch_df.write
        .format("jdbc")
        .option("url", "jdbc:clickhouse://clickhouse:8123/cdc?http_connection_provider=HTTP_URL_CONNECTION")
        .option("dbtable", "customers_spark")
        .option("driver", "com.clickhouse.jdbc.ClickHouseDriver")
        .option("user", os.getenv("CLICKHOUSE_USER", "default"))
        .option("password", os.getenv("CLICKHOUSE_PASSWORD", ""))
        .mode("append")
        .save()
    )
    print(f"Committed Spark micro-batch {batch_id}")

query = (records.writeStream.foreachBatch(write_microbatch)
    .option("checkpointLocation", CHECKPOINT)
    .trigger(processingTime="5 seconds").start())
query.awaitTermination()