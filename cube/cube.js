const {
  ClickHouseDriver,
} = require('@cubejs-backend/clickhouse-driver');

// Inside the compose network, ClickHouse is reachable by service name on 8123.

module.exports = {
  apiSecret: process.env.CUBEJS_API_SECRET || 'dev-secret-change-me',

  driverFactory: () =>
    new ClickHouseDriver({
      host: 'clickhouse',
      port: 8123,
      user: process.env.CUBEJS_DB_CLICKHOUSE_USER || 'default',
      password: process.env.CUBEJS_DB_CLICKHOUSE_PASSWORD || 'clickhouse',
    }),
};