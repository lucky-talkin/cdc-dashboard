// Native Kafka-Engine CDC path: current-state customers (ReplacingMergeTree).
/* eslint-disable */
cube(`Customers`, {
  sql: `
    SELECT * FROM cdc.customers FINAL
  `,

  public: true,

  dimensions: {
    id: {
      sql: `id`,
      type: `number`,
      title: 'Customer ID',
      primaryKey: true,
    },
    name: {
      sql: `name`,
      type: `string`,
      title: 'Name',
    },
    email: {
      sql: `email`,
      type: `string`,
      title: 'Email',
    },
    emailDomain: {
      sql: `substring(email, position(email, '@') + 1)`,
      type: `string`,
      title: 'Email Domain',
    },
    createdAt: {
      sql: `created_at`,
      type: `time`,
      title: 'Created At',
    },
    isDeleted: {
      sql: `is_deleted`,
      type: `boolean`,
      title: 'Deleted',
    },
  },

  measures: {
    customers: {
      sql: `id`,
      type: `count`,
      title: 'Customers',
    },
    activeCustomers: {
      sql: `id`,
      type: `count`,
      filters: [{ sql: `is_deleted = 0` }],
      title: 'Active Customers',
    },
  },
});