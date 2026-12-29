import React, { useEffect } from 'react';
import { useDispatch, useSelector } from 'react-redux';
import TopBar from './components/TopBar';
import Sidebar from './components/Sidebar';
import FieldPanel from './components/FieldPanel';
import ExplorerGrid from './components/ExplorerGrid';
import {
  fetchMeta,
  runQuery,
  selectCube,
} from './store/cubeSlice';
import './styles.css';

function App() {
  const dispatch = useDispatch();
  const cube = useSelector(selectCube);
  const { dataset, selectedMeasures, selectedDimensions, status, metaStatus } =
    useSelector((state) => state.cube);
  const [pivotMode, setPivotMode] = React.useState(false);

  useEffect(() => {
    dispatch(fetchMeta());
  }, [dispatch]);

  // Auto-run the query (debounced) whenever the selection changes.
  useEffect(() => {
    if (!cube) return;
    if (!selectedMeasures.length && !selectedDimensions.length) return;

    const handle = setTimeout(() => {
      dispatch(
        runQuery({
          cube: dataset,
          measures: selectedMeasures,
          dimensions: selectedDimensions,
        })
      );
    }, 400);
    return () => clearTimeout(handle);
  }, [dispatch, cube, dataset, selectedMeasures, selectedDimensions]);

  return (
    <div className="app">
      <TopBar
        dataset={dataset}
        status={status}
        metaStatus={metaStatus}
        onRefresh={() =>
          dispatch(
            runQuery({ cube: dataset, measures: selectedMeasures, dimensions: selectedDimensions })
          )
        }
      />
      <div className="app-body">
        <Sidebar />
        <FieldPanel cube={cube} />
        <main className="main">
          <ExplorerGrid cube={cube} pivotMode={pivotMode} setPivotMode={setPivotMode} />
        </main>
      </div>
    </div>
  );
}

export default App;