import React, { useMemo, useRef } from 'react';
import { useSelector } from 'react-redux';
import { AgGridReact } from 'ag-grid-react';
import { AllCommunityModule } from 'ag-grid-community';
import * as AgEnterprise from 'ag-grid-enterprise';
import { LicenseManager } from 'ag-grid-enterprise';

// AG Grid v37: pivot/row-group features live in the enterprise bundle and must
// be registered via the `modules` prop, or rows with rowGroup cols render blank.
const AllEnterpriseModule = AgEnterprise.AllEnterpriseModule;
import 'ag-grid-community/styles/ag-grid.css';
import 'ag-grid-community/styles/ag-theme-quartz.css';

// Optional: set REACT_APP_AG_GRID_LICENSE_KEY in dashboard/.env to remove
// the enterprise watermark (free trial key from ag-grid.com).
if (process.env.REACT_APP_AG_GRID_LICENSE_KEY && typeof LicenseManager.setLicenseKey === 'function') {
  LicenseManager.setLicenseKey(process.env.REACT_APP_AG_GRID_LICENSE_KEY);
}

const numberFormatter = new Intl.NumberFormat('en-US');

// Build stamp so we can tell which bundle a browser tab is actually running.
const BUILD_STAMP = 'v3-2026-12-29-23:00';

function formatCell(value, type) {
  if (value === null || value === undefined) return '';
  if (type === 'number' || type === 'boolean') return String(value);
  if (typeof value === 'number') return numberFormatter.format(value);
  if (value instanceof Date) return value.toLocaleString();
  return String(value);
}

function buildColumnDefs(cube, selectedDimensions, selectedMeasureNames, pivotMode) {
  const defs = [];
  const cubeName = cube.name;
  // Query fields come back qualified: "CubeName.memberName".
  const q = (member) => (member.includes('.') ? member : `${cubeName}.${member}`);
  // Members may be stored bare ("events") or qualified ("Cube.events").
  const bare = (name) => name.split('.').pop();

  const findDim = (name) =>
    (cube.dimensions || []).find((d) => bare(d.name) === bare(name));
  const findMeasure = (name) =>
    (cube.measures || []).find((m) => bare(m.name) === bare(name));

  selectedDimensions.forEach((dimName) => {
    const dim = findDim(dimName);
    if (!dim) return;
    const dimKey = bare(dim.name);
    const isTime = dim.type === 'time';
    const isNumber = dim.type === 'number';
    defs.push({
      colId: q(dimKey),
      headerName: dim.meta?.title || dim.shortTitle || dimKey,
      field: q(dimKey),
      // Only pivot into row groups when pivot mode is on; otherwise these
      // columns would be pulled out of the data rows and render blank.
      rowGroup: pivotMode || undefined,
      hide: pivotMode && !selectedMeasureNames.length,
      filter: isTime ? 'agDateColumnFilter' : isNumber ? 'agNumberColumnFilter' : 'agTextColumnFilter',
      valueGetter: (params) => {
        const v = params.data?.[q(dimKey)];
        if (v == null) return v;
        if (isTime) return new Date(v);
        if (isNumber) return Number(v);
        return v;
      },
      cellRenderer: (params) => formatCell(params.value, dim.type),
    });
  });

  selectedMeasureNames.forEach((measureName) => {
    const measure = findMeasure(measureName);
    if (!measure) return;
    const measureKey = bare(measure.name);
    defs.push({
      colId: q(measureKey),
      headerName: measure.meta?.title || measure.shortTitle || measureKey,
      field: q(measureKey),
      agg: 'sum',
      filter: 'agNumberColumnFilter',
      // Cube serializes numbers as strings (e.g. "9"); coerce before display.
      valueGetter: (params) => Number(params.data?.[q(measureKey)] ?? 0),
      cellRenderer: (params) =>
        numberFormatter.format(Math.round((Number(params.value ?? 0)) * 100) / 100),
    });
  });

  return defs;
}

function ExplorerGrid({ cube, pivotMode, setPivotMode }) {
  const gridRef = useRef(null);
  const { rows, status, error, selectedMeasures, selectedDimensions, lastRunAt } =
    useSelector((s) => s.cube);

  const columnDefs = useMemo(() => {
    if (!cube) return [];
    return buildColumnDefs(cube, selectedDimensions, selectedMeasures, pivotMode);
  }, [cube, selectedDimensions, selectedMeasures, pivotMode]);

  const defaultColDef = useMemo(
    () => ({
      flex: 1,
      minWidth: 120,
      resizable: true,
      sortable: true,
      filter: true,
    }),
    []
  );

  const exportData = () => {
    if (!gridRef.current) return;
    gridRef.current.api.exportDataAsCsv({ fileName: 'cdc-export.csv' });
  };

  return (
    <section className="grid-panel">
      <div className="grid-toolbar">
        <div className="grid-toolbar-left">
          <label className="toggle">
            <input
              type="checkbox"
              checked={pivotMode}
              onChange={(e) => setPivotMode(e.target.checked)}
            />
            <span>Pivot mode</span>
          </label>
          <span className="grid-hint" title={`build ${BUILD_STAMP}`}>
            {selectedDimensions.length} dimension{selectedDimensions.length === 1 ? '' : 's'} ·{' '}
            {selectedMeasures.length} measure{selectedMeasures.length === 1 ? '' : 's'}
          </span>
        </div>
        <div className="grid-toolbar-right">
          {lastRunAt && (
            <span className="grid-meta">
              Updated {new Date(lastRunAt).toLocaleTimeString()} · {rows.length} rows · {BUILD_STAMP}
            </span>
          )}
          <button className="btn btn-ghost btn-sm" onClick={exportData} disabled={!rows.length}>
            Export CSV
          </button>
        </div>
      </div>

      {status === 'failed' && <div className="grid-error">{error}</div>}

      {!selectedDimensions.length && !selectedMeasures.length && (
        <div className="grid-empty">
          <h3>Build your view</h3>
          <p>Select dimensions and measures on the left. The grid queries ClickHouse through Cube.js.</p>
        </div>
      )}

      {(selectedDimensions.length > 0 || selectedMeasures.length > 0) && (
        <div
          className={`ag-theme-quartz grid ${status === 'loading' ? 'grid-loading' : ''}`}
        >
          <AgGridReact
            key={pivotMode ? 'pivot' : 'table'}
            ref={gridRef}
            modules={[AllCommunityModule, ...(AllEnterpriseModule ? [AllEnterpriseModule] : [])]}
            rowData={rows}
            columnDefs={columnDefs}
            defaultColDef={defaultColDef}
            pivotMode={pivotMode}
            groupRowRendererParams={{ name: 'Group' }}
            groupDefaultExpanded={-1}
            animateRows={false}
            headerHeight={36}
            rowHeight={32}
            suppressAggFuncInHeader={false}
            pagination={false}
          />
        </div>
      )}
    </section>
  );
}

export default ExplorerGrid;