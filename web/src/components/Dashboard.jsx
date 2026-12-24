import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { apiFetch } from '../api';

function formatBytes(value) {
  const bytes = Number(value);
  if (!Number.isFinite(bytes) || bytes < 0) return '—';
  if (bytes === 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  const exponent = Math.min(Math.floor(Math.log(bytes) / Math.log(1024)), units.length - 1);
  return (bytes / Math.pow(1024, exponent)).toFixed(exponent >= 2 ? 1 : 0) + ' ' + units[exponent];
}

function formatDate(value) {
  if (!value) return '—';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return new Intl.DateTimeFormat('es', { dateStyle: 'medium', timeStyle: 'short' }).format(date);
}

function statusLabel(status) {
  const labels = { online: 'En línea', pending: 'Pendiente', offline: 'Desconectado', disabled: 'Deshabilitado', revoked: 'Revocado' };
  return labels[status] || status;
}

function telemetrySummary(telemetry) {
  if (!telemetry) return 'Esperando informe';
  const parts = [];
  if (telemetry.logicalProcessorCount != null) parts.push('CPU ' + telemetry.logicalProcessorCount);
  const mem = telemetry.memory;
  if (mem && Number.isFinite(Number(mem.totalBytes)) && Number.isFinite(Number(mem.availableBytes))) {
    parts.push('RAM ' + formatBytes(Math.max(0, Number(mem.totalBytes) - Number(mem.availableBytes))) + ' / ' + formatBytes(mem.totalBytes));
  }
  const disks = Array.isArray(telemetry.disks) ? telemetry.disks : [];
  const disk = disks.find(d => d.mountPoint === '/' || String(d.mountPoint).toUpperCase() === 'C:\\') || disks[0];
  if (disk) {
    parts.push('Disco ' + formatBytes(Math.max(0, Number(disk.totalBytes) - Number(disk.availableBytes))) + ' / ' + formatBytes(disk.totalBytes));
  }
  return parts.join(' · ') || 'Sin datos';
}

function Dashboard() {
  const [nodes, setNodes] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);

  useEffect(() => {
    async function loadMetrics() {
      try {
        setLoading(true);
        const data = await apiFetch('/api/v1/tenant/dashboard/metrics');
        if (Array.isArray(data)) {
          setNodes(data);
        } else if (data && Array.isArray(data.nodes)) {
          setNodes(data.nodes);
        } else {
          setNodes([]);
        }
      } catch (err) {
        setError(err.message || 'Error cargando métricas');
      } finally {
        setLoading(false);
      }
    }
    loadMetrics();
    const interval = setInterval(loadMetrics, 30000); // Refresh every 30 seconds
    return () => clearInterval(interval);
  }, []);

  if (loading && nodes.length === 0) return <div className="loading">Cargando métricas...</div>;
  if (error) return <div className="error-text">{error}</div>;

  return (
    <div className="dashboard-container">
      <header className="section-heading">
        <div>
          <p className="eyebrow">PANEL ADMINISTRATIVO</p>
          <h2>Dashboard</h2>
          <p className="muted">Métricas en tiempo real de nodos del tenant (actualización cada 30s)</p>
        </div>
        <Link to="/dashboard" className="button button-secondary">Actualizar</Link>
      </header>

      <section className="stats-grid">
        <div className="stat-card">
          <span className="stat-label">Total nodos</span>
          <strong>{nodes.length}</strong>
          <span className="stat-foot">Inventario del tenant</span>
        </div>
        <div className="stat-card">
          <span className="stat-label">En línea</span>
          <strong style={{ color: 'var(--success)' }}>{nodes.filter(n => n.status === 'online').length}</strong>
          <span className="stat-foot">Operativos ahora</span>
        </div>
        <div className="stat-card">
          <span className="stat-label">Pendientes</span>
          <strong style={{ color: 'var(--warning)' }}>{nodes.filter(n => n.status === 'pending').length}</strong>
          <span className="stat-foot">Esperando heartbeat</span>
        </div>
        <div className="stat-card">
          <span className="stat-label">Deshabilitados</span>
          <strong style={{ color: 'var(--danger)' }}>{nodes.filter(n => n.status === 'disabled' || n.status === 'revoked').length}</strong>
          <span className="stat-foot">Revocados o inactivos</span>
        </div>
      </section>

      <section className="content-card">
        <div className="section-heading">
          <div>
            <h3>Nodos y telemetría</h3>
            <p className="muted">CPU, RAM, disco y estado de cada nodo</p>
          </div>
        </div>
        {nodes.length === 0 ? (
          <div className="empty-state">
            <div className="empty-icon">◈</div>
            <p>No hay nodos registrados para este tenant.</p>
          </div>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Nodo</th>
                  <th>Estado</th>
                  <th>Recursos</th>
                  <th>Sistema</th>
                  <th>Última telemetría</th>
                </tr>
              </thead>
              <tbody>
                {nodes.map((node) => (
                  <tr key={node.nodeId}>
                    <td>
                      <span className="node-name">{node.displayName || node.nodeName || 'Nodo'}</span>
                      <span className="node-id">{node.nodeId}</span>
                    </td>
                    <td>
                      <span className={'status status-' + (node.status || 'offline')}>
                        {statusLabel(node.status)}
                      </span>
                    </td>
                    <td>{telemetrySummary(node.telemetry || node.telemetrySnapshot)}</td>
                    <td className="node-id">{node.telemetry?.operatingSystem || '—'}</td>
                    <td>{formatDate(node.collectedAt || node.lastSeenAt)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
}

export default Dashboard;