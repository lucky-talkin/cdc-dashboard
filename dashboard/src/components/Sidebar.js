import React from 'react';
import { useDispatch, useSelector } from 'react-redux';
import { setDataset } from '../store/cubeSlice';

function Sidebar() {
  const dispatch = useDispatch();
  const { cubes, dataset, metaStatus, metaError } = useSelector((state) => state.cube);

  return (
    <aside className="sidebar">
      <div className="sidebar-section">Datasets</div>
      {metaStatus === 'loading' && <div className="sidebar-empty">Loading…</div>}
      {metaStatus === 'failed' && (
        <div className="sidebar-empty sidebar-error">
          Cube.js unreachable.
          <br />
          <code style={{ wordBreak: 'break-all' }}>{metaError}</code>
          <br />
          Start it with:
          <br />
          <code>docker compose up -d cube</code>
        </div>
      )}
      <ul className="dataset-list">
        {cubes.map((c) => (
          <li key={c.name}>
            <button
              className={`dataset-item ${c.name === dataset ? 'active' : ''}`}
              onClick={() => dispatch(setDataset(c.name))}
              title={c.meta?.description || c.name}
            >
              <span className="dataset-icon">▤</span>
              {c.meta?.title || c.name}
            </button>
          </li>
        ))}
      </ul>
      {/* <div className="sidebar-footer">
        Powered by Cube.js + ClickHouse
      </div> */}
    </aside>
  );
}

export default Sidebar;