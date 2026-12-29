import { configureStore } from '@reduxjs/toolkit';
import cubeReducer from './cubeSlice';

export const store = configureStore({
  reducer: {
    cube: cubeReducer,
  },
});