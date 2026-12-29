// One row per customer with derived dimensions and CDC event measures.
// FINAL gives query-time ReplacingMergeTree semantics.
/* eslint-disable */
cube(`CustomerAnalytics`, {
  sql: `
    SELECT * FROM cdc.customer_analytics FINAL
  `,

  public: true,

  dimensions: {
    customerId: {
      sql: `customer_id`,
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
      sql: `email_domain`,
      type: `string`,
      title: 'Email Domain',
    },
    emailValid: {
      sql: `email_valid`,
      type: `boolean`,
      title: 'Email Valid',
    },
    isDeleted: {
      sql: `is_deleted`,
      type: `boolean`,
      title: 'Deleted',
    },
    signupDate: {
      sql: `signup_date`,
      type: `time`,
      title: 'Signup Date',
    },
    lastEventDate: {
      sql: `last_event_date`,
      type: `time`,
      title: 'Last Event Date',
    },
  },

  measures: {
    customers: {
      sql: `customer_id`,
      type: `count`,
      title: 'Customers',
    },
    totalEvents: {
      sql: `total_events`,
      type: `sum`,
      title: 'Total CDC Events',
    },
    creates: {
      sql: `creates`,
      type: `sum`,
      title: 'Creates',
    },
    updates: {
      sql: `updates`,
      type: `sum`,
      title: 'Updates',
    },
    deletes: {
      sql: `deletes`,
      type: `sum`,
      title: 'Deletes',
    },
    invalidEmailEvents: {
      sql: `invalid_email_events`,
      type: `sum`,
      title: 'Invalid Email Events',
    },
    avgDaysSinceSignup: {
      sql: `days_since_signup`,
      type: `avg`,
      title: 'Avg Days Since Signup',
    },
  },
});