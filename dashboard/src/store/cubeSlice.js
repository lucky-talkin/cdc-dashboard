import { createSlice, createAsyncThunk } from '@reduxjs/toolkit';
import { cubeApi } from '../api/cubeClient';

const DEFAULT_DATASET = 'CustomerDailyActivity';

/** Fetch the cube data model (all public cubes with dimensions & measures). */
export const fetchMeta = createAsyncThunk('cube/fetchMeta', async () => {
  const meta = await cubeApi.meta();
  const cubes = Array.isArray(meta) ? meta : meta.cubes || [];
  return cubes.filter((c) => c.public !== false);
});

/** Run a cube query against ClickHouse and return AG Grid-ready rows. */
export const runQuery = createAsyncThunk(
  'cube/runQuery',
  async ({ cube, measures, dimensions }) => {
    const qualify = (m) => (cube && !m.includes('.') ? `${cube}.${m}` : m);

    const query = {
      measures: measures.length
        ? measures.map(qualify)
        : undefined,
      dimensions: dimensions.length
        ? dimensions.map(qualify)
        : undefined,
      order: dimensions.length
        ? { [qualify(dimensions[0])]: 'asc' }
        : undefined,
      limit: 10000,
    };

    const resultSet = await cubeApi.load(query);
    // @cubejs-client/core returns a Query object; rawData() is a method.
    const rows =
      typeof resultSet.rawData === 'function'
        ? resultSet.rawData()
        : resultSet.rawData || [];

    return { rows, query };
  }
);

const initialState = {
  metaStatus: 'idle', // idle | loading | succeeded | failed
  metaError: null,
  cubes: [],

  dataset: DEFAULT_DATASET,
  selectedMeasures: [],
  selectedDimensions: [],

  status: 'idle', // idle | loading | succeeded | failed
  error: null,
  rows: [],
  lastQuery: null,
  lastRunAt: null,
};

const cubeSlice = createSlice({
  name: 'cube',
  initialState,
  reducers: {
    setDataset(state, action) {
      state.dataset = action.payload;
      state.selectedMeasures = [];
      state.selectedDimensions = [];
      state.rows = [];
      state.lastQuery = null;
    },
    toggleMeasure(state, action) {
      const key = action.payload;
      const idx = state.selectedMeasures.indexOf(key);
      if (idx >= 0) state.selectedMeasures.splice(idx, 1);
      else state.selectedMeasures.push(key);
    },
    toggleDimension(state, action) {
      const key = action.payload;
      const idx = state.selectedDimensions.indexOf(key);
      if (idx >= 0) state.selectedDimensions.splice(idx, 1);
      else state.selectedDimensions.push(key);
    },
    clearSelection(state) {
      state.selectedMeasures = [];
      state.selectedDimensions = [];
    },
  },
  extraReducers: (builder) => {
    builder
      .addCase(fetchMeta.pending, (state) => {
        state.metaStatus = 'loading';
      })
      .addCase(fetchMeta.fulfilled, (state, action) => {
        state.metaStatus = 'succeeded';
        state.cubes = action.payload;
        // Sensible defaults: first cube, its first measure + first dimension.
        // Meta member names are cube-qualified ("Cube.member"); strip the
        // prefix so the UI and query layer work with bare member names.
        const bare = (qualified) => qualified.split('.').pop();
        const first = action.payload.find((c) => c.name === DEFAULT_DATASET)
          || action.payload[0];
        if (first) {
          state.dataset = first.name;
          state.selectedMeasures = first.measures?.length
            ? [bare(first.measures[0].name)]
            : [];
          state.selectedDimensions = first.dimensions?.length
            ? [bare(first.dimensions[0].name)]
            : [];
        }
      })
      .addCase(fetchMeta.rejected, (state, action) => {
        state.metaStatus = 'failed';
        state.metaError = action.error.message;
      })
      .addCase(runQuery.pending, (state) => {
        state.status = 'loading';
        state.error = null;
      })
      .addCase(runQuery.fulfilled, (state, action) => {
        state.status = 'succeeded';
        state.rows = action.payload.rows;
        state.lastQuery = action.payload.query;
        state.lastRunAt = new Date().toISOString();
      })
      .addCase(runQuery.rejected, (state, action) => {
        state.status = 'failed';
        state.error = action.error.message || 'Query failed';
      });
  },
});

export const {
  setDataset,
  toggleMeasure,
  toggleDimension,
  clearSelection,
} = cubeSlice.actions;

export const selectCube = (state) =>
  state.cube.cubes.find((c) => c.name === state.cube.dataset);

export default cubeSlice.reducer;