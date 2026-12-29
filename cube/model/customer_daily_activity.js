// Daily activity rollup (SummingMergeTree). Ideal for pivot exploration:
// group by signup date, email domain, operation and compare event counts.
/* eslint-disable */
cube(`CustomerDailyActivity`, {
  sql: `
    SELECT * FROM cdc.customer_daily_activity
  `,

  public: true,

  dimensions: {
    eventDate: {
      sql: `event_date`,
      type: `time`,
      title: 'Event Date',
    },
    emailDomain: {
      sql: `email_domain`,
      type: `string`,
      title: 'Email Domain',
    },
    operation: {
      sql: `operation`,
      type: `string`,
      title: 'CDC Operation',
    },
  },

  measures: {
    events: {
      sql: `events`,
      type: `sum`,
      title: 'Total Events',
    },
    uniqueCustomers: {
      sql: `unique_customers`,
      type: `sum`,
      title: 'Unique Customers',
    },
    avgEventsPerCustomer: {
      sql: `events`,
      type: `avg`,
      title: 'Avg Events / Customer',
    },
  },
});