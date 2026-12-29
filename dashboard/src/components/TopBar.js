import React from 'react';

function TopBar({ dataset, status, metaStatus, onRefresh }) {
  const connected = metaStatus === 'succeeded';
  const loading = status === 'loading';

  return (
    <header className="topbar">
      <div className="topbar-left">
        <span className="logo" aria-hidden="true">
          ▦
        </span>
        <span className="product">CDC Analytics</span>
        <nav className="breadcrumb">
          <span className="crumb">Dashboards</span>
          <span className="crumb-sep">/</span>
          <span className="crumb crumb-current">{dataset || 'Explorer'}</span>
        </nav>
      </div>
      <div className="topbar-right">
        <span className={`conn ${connected ? 'conn-ok' : 'conn-bad'}`}>
          <span className="dot" />
          {connected ? 'Cube.js connected' : 'Connecting…'}
        </span>
        <button
          className="btn btn-primary"
          onClick={onRefresh}
          disabled={loading || !connected}
        >
          {loading ? 'Running…' : 'Run query'}
        </button>
      </div>
    </header>
  );
}

export default TopBar;