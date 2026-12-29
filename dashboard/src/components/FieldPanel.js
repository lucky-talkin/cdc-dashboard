import React from 'react';
import { useDispatch, useSelector } from 'react-redux';
import { toggleMeasure, toggleDimension, clearSelection } from '../store/cubeSlice';

function FieldPanel({ cube }) {
  const dispatch = useDispatch();
  const { selectedMeasures, selectedDimensions } = useSelector((s) => s.cube);

  if (!cube) {
    return (
      <aside className="field-panel">
        <div className="field-panel-empty">Select a dataset</div>
      </aside>
    );
  }

  const dimensions = cube.dimensions || [];
  const measures = cube.measures || [];

  return (
    <aside className="field-panel">
      <div className="field-panel-header">
        <h2>{cube.meta?.title || cube.name}</h2>
        {cube.meta?.description && <p>{cube.meta.description}</p>}
        <button className="btn btn-ghost btn-sm" onClick={() => dispatch(clearSelection())}>
          Clear selection
        </button>
      </div>

      <div className="field-group">
        <div className="field-group-title">
          Dimensions
          <span className="count">{selectedDimensions.length}</span>
        </div>
        {dimensions.map((d) => (
          <label className="field-item" key={d.name}>
            <input
              type="checkbox"
              checked={selectedDimensions.includes(d.name)}
              onChange={() => dispatch(toggleDimension(d.name))}
            />
            <span className={`type-badge type-${d.type}`}>{d.type === 'time' ? 'T' : d.type === 'number' ? '#' : 'Aa'}</span>
            <span className="field-label">{d.meta?.title || d.shortTitle || d.name}</span>
          </label>
        ))}
      </div>

      <div className="field-group">
        <div className="field-group-title">
          Measures
          <span className="count">{selectedMeasures.length}</span>
        </div>
        {measures.map((m) => (
          <label className="field-item" key={m.name}>
            <input
              type="checkbox"
              checked={selectedMeasures.includes(m.name)}
              onChange={() => dispatch(toggleMeasure(m.name))}
            />
            <span className="type-badge type-measure">Σ</span>
            <span className="field-label">{m.meta?.title || m.shortTitle || m.name}</span>
          </label>
        ))}
      </div>
    </aside>
  );
}

export default FieldPanel;