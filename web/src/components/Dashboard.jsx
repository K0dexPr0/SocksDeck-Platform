import React, { useCallback, useEffect, useState } from 'react';
import { apiFetch } from '../api';
import { useI18n } from '../i18n';
import { Badge, Meter, Modal, formatBytes, formatDate } from './HudUi';

function telemetrySummary(telemetry, t) {
  if (!telemetry) return '—';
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
  return parts.join(' · ') || '—';
}

function statusKey(status) {
  return ({ online: 'status_online', pending: 'status_pending', offline: 'status_offline', disabled: 'status_disabled', revoked: 'status_revoked' })[status] || status;
}

function Dashboard() {
  const { t, lang } = useI18n();
  const [nodes, setNodes] = useState([]);
  const [services, setServices] = useState([]);
  const [audit, setAudit] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [pendingOp, setPendingOp] = useState(null);
  const [reason, setReason] = useState(t('op_audit_reason'));
  const [confirmation, setConfirmation] = useState('');
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      const [metrics, svc, log] = await Promise.allSettled([
        apiFetch('/api/v1/tenant/dashboard/metrics'),
        apiFetch('/api/v1/host/services'),
        apiFetch('/api/v1/host/services/audit?limit=12'),
      ]);
      if (metrics.status === 'fulfilled') {
        const data = metrics.value;
        setNodes(Array.isArray(data) ? data : Array.isArray(data?.nodes) ? data.nodes : []);
      }
      if (svc.status === 'fulfilled') setServices(Array.isArray(svc.value) ? svc.value : []);
      if (log.status === 'fulfilled') setAudit(Array.isArray(log.value) ? log.value : []);
      setError(null);
    } catch (err) {
      setError(err.message || t('error'));
    } finally {
      setLoading(false);
    }
  }, [t]);

  useEffect(() => {
    load();
    const interval = setInterval(load, 30000);
    return () => clearInterval(interval);
  }, [load]);

  const runOp = async () => {
    if (!pendingOp) return;
    setBusy(true);
    try {
      const body = { reason: reason.trim(), confirmation: (pendingOp.operation === 'stop' || pendingOp.operation === 'restart') ? confirmation.trim() : undefined };
      await apiFetch(`/api/v1/host/services/${encodeURIComponent(pendingOp.service)}/${pendingOp.operation}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      });
      setPendingOp(null); setConfirmation('');
      await load();
    } catch (err) {
      setError(err.message || t('error'));
    } finally { setBusy(false); }
  };

  const primary = nodes[0]?.telemetry || nodes[0]?.telemetrySnapshot;
  const mem = primary?.memory;
  const disks = Array.isArray(primary?.disks) ? primary.disks : [];
  const rootDisk = disks.find(d => d.mountPoint === '/' || String(d.mountPoint).toUpperCase() === 'C:\\') || disks[0];

  if (loading && nodes.length === 0) return <div className="loading">{t('loading')}</div>;

  return (
    <div className="dashboard-container">
      <header className="page-heading">
        <div>
          <p className="eyebrow">◈ {t('dash_eyebrow')}</p>
          <h1>{t('dash_title')}</h1>
          <p className="muted">{t('dash_subtitle')}</p>
        </div>
        <button type="button" className="button button-secondary" onClick={load}>↻ {t('refresh')}</button>
      </header>
      {error && <div className="notice notice-error">{error}</div>}

      <section className="stats-grid">
        <div className="stat-card">
          <span className="stat-label">{t('stat_nodes')}</span>
          <strong>{nodes.length}</strong>
          <span className="stat-foot">{t('stat_nodes_foot')}</span>
        </div>
        <div className="stat-card">
          <span className="stat-label">{t('stat_online')}</span>
          <strong style={{ color: 'var(--success)' }}>{nodes.filter(n => n.status === 'online').length}</strong>
          <span className="stat-foot">{t('stat_online_foot')}</span>
        </div>
        <div className="stat-card">
          <span className="stat-label">{t('stat_pending')}</span>
          <strong style={{ color: 'var(--warning)' }}>{nodes.filter(n => n.status === 'pending').length}</strong>
          <span className="stat-foot">{t('stat_pending_foot')}</span>
        </div>
        <div className="stat-card">
          <span className="stat-label">{t('stat_disabled')}</span>
          <strong style={{ color: 'var(--danger)' }}>{nodes.filter(n => n.status === 'disabled' || n.status === 'revoked').length}</strong>
          <span className="stat-foot">{t('stat_disabled_foot')}</span>
        </div>
      </section>

      {primary && (
        <section className="content-card">
          <div className="section-heading">
            <div>
              <h3>{t('col_resources')}</h3>
              <p className="muted">{nodes[0]?.displayName || nodes[0]?.nodeName || nodes[0]?.nodeId}</p>
            </div>
          </div>
          <div className="meter-grid">
            {mem && <Meter label="RAM" used={Number(mem.totalBytes) - Number(mem.availableBytes)} total={Number(mem.totalBytes)} format={formatBytes} />}
            {rootDisk && <Meter label={`DISK ${rootDisk.mountPoint || ''}`} used={Number(rootDisk.totalBytes) - Number(rootDisk.availableBytes)} total={Number(rootDisk.totalBytes)} format={formatBytes} />}
            <Meter label="CPU" used={Number(primary.logicalProcessorCount) || 0} total={Number(primary.logicalProcessorCount) || 0} format={(v) => `${v} vCPU`} />
          </div>
        </section>
      )}

      <section className="content-card">
        <div className="section-heading">
          <div>
            <h3>{t('dash_services_title')}</h3>
            <p className="muted">{t('dash_services_sub')}</p>
          </div>
          <Badge state={services.length ? 'ok' : 'warn'}>{services.length} systemd</Badge>
        </div>
        {services.length === 0 ? (
          <div className="empty-state"><div className="empty-icon">◈</div><p>{t('dash_no_services')}</p></div>
        ) : (
          <div className="table-wrap">
            <table>
              <thead><tr><th>{t('col_service')}</th><th>{t('col_state')}</th><th>{t('col_actions')}</th></tr></thead>
              <tbody>
                {services.map((s) => {
                  const active = s.activeState === 'active';
                  return (
                    <tr key={s.service}>
                      <td><span className="node-name">{s.service}</span><span className="node-id">{s.loadState} · {s.unitFileState}</span></td>
                      <td><Badge state={active ? 'on' : 'off'}>{active ? t('online') : s.activeState || t('offline')}</Badge></td>
                      <td>
                        <div className="row-actions">
                          {!active && <button className="button button-secondary button-small" onClick={() => setPendingOp({ service: s.service, operation: 'start' })}>{t('op_start')}</button>}
                          {active && <button className="button button-danger button-small" onClick={() => setPendingOp({ service: s.service, operation: 'stop' })}>{t('op_stop')}</button>}
                          <button className="button button-quiet button-small" onClick={() => setPendingOp({ service: s.service, operation: 'restart' })}>{t('op_restart')}</button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className="content-card">
        <div className="section-heading">
          <div>
            <h3>{t('dash_nodes_title')}</h3>
            <p className="muted">{t('dash_nodes_sub')}</p>
          </div>
        </div>
        {nodes.length === 0 ? (
          <div className="empty-state"><div className="empty-icon">◈</div><p>{t('dash_no_nodes')}</p></div>
        ) : (
          <div className="table-wrap">
            <table>
              <thead><tr><th>{t('col_node')}</th><th>{t('col_status')}</th><th>{t('col_resources')}</th><th>{t('col_system')}</th><th>{t('col_last_seen')}</th></tr></thead>
              <tbody>
                {nodes.map((node) => (
                  <tr key={node.nodeId}>
                    <td><span className="node-name">{node.displayName || node.nodeName || 'Nodo'}</span><span className="node-id">{node.nodeId}</span></td>
                    <td><span className={'status status-' + (node.status || 'offline')}>{t(statusKey(node.status))}</span></td>
                    <td>{telemetrySummary(node.telemetry || node.telemetrySnapshot, t)}</td>
                    <td className="node-id">{node.telemetry?.operatingSystem || '—'}</td>
                    <td>{formatDate(node.collectedAt || node.lastSeenAt, lang)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      {audit.length > 0 && (
        <section className="content-card">
          <div className="section-heading">
            <div><h3>{t('dash_audit_title')}</h3><p className="muted">{t('dash_audit_sub')}</p></div>
          </div>
          <div className="table-wrap">
            <table>
              <thead><tr><th>{t('col_when')}</th><th>{t('col_service')}</th><th>{t('col_operation')}</th><th>{t('col_reason')}</th><th>{t('col_outcome')}</th></tr></thead>
              <tbody>
                {audit.map((a) => (
                  <tr key={a.auditId || a.eventId || `${a.at}-${a.service}`}>
                    <td>{formatDate(a.at || a.timestamp, lang)}</td>
                    <td className="node-id">{a.service}</td>
                    <td>{a.operation}</td>
                    <td>{a.reason}</td>
                    <td><Badge state={a.outcome}>{a.outcome}</Badge></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}

      {pendingOp && (
        <Modal title={`${t('op_' + pendingOp.operation)} · ${pendingOp.service}`} onClose={() => setPendingOp(null)}>
          <div className="hud-form">
            <div className="field"><label>{t('op_reason_prompt')}</label><input value={reason} onChange={(e) => setReason(e.target.value)} minLength={3} required /></div>
            {(pendingOp.operation === 'stop' || pendingOp.operation === 'restart') && (
              <div className="field"><label>{t('op_confirm_text')}</label><input value={confirmation} onChange={(e) => setConfirmation(e.target.value)} placeholder="CONFIRM" required /></div>
            )}
            <div className="hud-form-actions">
              <button type="button" className="button button-danger" disabled={busy || (pendingOp.operation !== 'start' && confirmation !== 'CONFIRM')} onClick={runOp}>{t('confirm')}</button>
              <button type="button" className="button button-quiet" onClick={() => setPendingOp(null)}>{t('cancel')}</button>
            </div>
          </div>
        </Modal>
      )}
    </div>
  );
}

export default Dashboard;
