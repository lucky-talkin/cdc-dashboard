import cubejs from '@cubejs-client/core';

const apiUrl = process.env.REACT_APP_CUBEJS_URL || 'http://localhost:4000';

// CUBEJS_API_SECRET from docker-compose (dev only — change for real use).
const apiToken = process.env.REACT_APP_CUBEJS_TOKEN || 'dev-secret-change-me';

export const cubeApi = cubejs(apiToken, {
  apiUrl: `${apiUrl}/cubejs-api/v1`,
  // Simple request/response flow that fits a redux-thunk data layer.
  loadStrategy: 'http',
});

export default cubeApi;