import React, { useCallback, useEffect, useState } from 'react';
import { apiFetch } from '../api';
import { useI18n } from '../i18n';
import { Badge, Meter, Modal, formatBytes } from './HudUi';

function QuotaEditor() {
  const { t } = useI18n();
  const [users, setUsers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [selected, setSelected] = useState(null);
  const [form, setForm] = useState({});
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      setLoading(true);
      const data = await apiFetch('/api/v1/tenant/dashboard/users');
      setUsers(Array.isArray(data) ? data : []);
      setError(null);
    } catch (err) {
      setError(err.message || t('error'));
    } finally { setLoading(false); }
  }, [t]);

  useEffect(() => { load(); }, [load]);

  const submit = async (e) => {
    e.preventDefault();
    if (!selected) return;
    setBusy(true);
    try {
      await apiFetch(`/api/v1/tenant/dashboard/users/${selected.accountId}/quotas`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ maxConnections: Number(form.maxConnections), dataQuotaBytes: Math.round(Number(form.dataQuotaMB) * 1048576) }),
      });
      setSelected(null);
      await load();
    } catch (err) {
      setError(err.message || t('error'));
    } finally { setBusy(false); }
  };

  if (loading) return <div className="loading">{t('loading')}</div>;

  return (
    <div className="quota-container">
      <header className="page-heading">
        <div>
          <p className="eyebrow">◈ {t('nav_quota')}</p>
          <h1>{t('quota_title')}</h1>
          <p className="muted">{t('quota_sub')}</p>
        </div>
        <button type="button" className="button button-secondary" onClick={load}>↻ {t('refresh')}</button>
      </header>
      {error && <div className="notice notice-error">{error}</div>}
      {users.length === 0 ? (
        <div className="content-card empty-state"><div className="empty-icon">◈</div><p>{t('users_empty')}</p></div>
      ) : (
        <div className="engine-grid">
          {users.map((u) => {
            const quota = Number(u.dataQuotaBytes) || 0;
            const used = Number(u.usedBytes) || 0;
            return (
              <div className="content-card" key={u.accountId} style={{ marginTop: 0 }}>
                <div className="engine-head">
                  <span className="engine-name">{u.email}</span>
                  <Badge state={u.isEnabled ? 'on' : 'off'}>{u.isEnabled ? t('users_enabled') : t('users_disabled')}</Badge>
                </div>
                <p className="muted">{t('users_max_conn')}: <strong style={{ color: 'var(--text)' }}>{u.maxConnections ?? '—'}</strong></p>
                <Meter
                  label={t('quota_usage')}
                  used={used}
                  total={quota > 0 ? quota : used}
                  format={formatBytes}
                />
                <div className="hud-form-actions" style={{ marginTop: 14 }}>
                  <button type="button" className="button button-primary button-small" onClick={() => {
                    setSelected(u);
                    setForm({ maxConnections: String(u.maxConnections ?? ''), dataQuotaMB: quota > 0 ? String((quota / 1048576).toFixed(2)) : '0' });
                  }}>{t('quota_update')}</button>
                </div>
              </div>
            );
          })}
        </div>
      )}

      {selected && (
        <Modal title={`${t('quota_update')} · ${selected.email}`} onClose={() => setSelected(null)}>
          <form className="hud-form" onSubmit={submit}>
            <div className="field"><label>{t('users_max_conn')}</label><input type="number" min="0" value={form.maxConnections} onChange={(e) => setForm({ ...form, maxConnections: e.target.value })} required /></div>
            <div className="field"><label>{t('users_quota_mb')}</label><input type="number" min="0" step="0.01" value={form.dataQuotaMB} onChange={(e) => setForm({ ...form, dataQuotaMB: e.target.value })} required /></div>
            <div className="hud-form-actions">
              <button type="submit" className="button button-primary" disabled={busy}>{t('save')}</button>
              <button type="button" className="button button-quiet" onClick={() => setSelected(null)}>{t('cancel')}</button>
            </div>
          </form>
        </Modal>
      )}
    </div>
  );
}

export default QuotaEditor;
