
FROM apache/spark:3.5.3

USER root

WORKDIR /opt/spark-app

COPY customers_cdc.py /opt/spark-app/customers_cdc.py

# Create writable directories for Spark and Ivy
RUN mkdir -p /opt/spark-data /opt/spark-ivy \
    && chown -R spark:spark /opt/spark-app /opt/spark-data /opt/spark-ivy

USER spark

CMD ["/opt/spark/bin/spark-submit", \
     "--master", "local[*]", \
     "--conf", "spark.jars.ivy=/opt/spark-ivy", \
     "--packages", "org.apache.spark:spark-sql-kafka-0-10_2.12:3.5.3,com.clickhouse:clickhouse-jdbc:0.6.5", \
     "/opt/spark-app/customers_cdc.py"]
