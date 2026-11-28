FROM apache/spark:3.5.3

USER root
WORKDIR /opt/spark-app
COPY customers_cdc.py /opt/spark-app/customers_cdc.py
RUN mkdir -p /opt/spark-data && chown -R spark:spark /opt/spark-app /opt/spark-data
USER spark

CMD ["/opt/spark/bin/spark-submit", "--master", "local[*]", "--packages", "org.apache.spark:spark-sql-kafka-0-10_2.12:3.5.3,com.clickhouse:clickhouse-jdbc:0.6.5:all", "/opt/spark-app/customers_cdc.py"]