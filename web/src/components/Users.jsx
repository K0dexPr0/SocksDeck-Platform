import React, { useCallback, useEffect, useState } from 'react';
import { apiFetch } from '../api';
import { useI18n } from '../i18n';
import { Badge, Modal, formatBytes, formatDate } from './HudUi';

function Users() {
  const { t, lang } = useI18n();
  const [users, setUsers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [dialog, setDialog] = useState(null);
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

  const openQuota = (u) => {
    setDialog({ kind: 'quota', user: u });
    setForm({ maxConnections: String(u.maxConnections ?? ''), dataQuotaMB: u.dataQuotaBytes > 0 ? String((u.dataQuotaBytes / 1048576).toFixed(2)) : '0' });
  };
  const openPassword = (u) => {
    setDialog({ kind: 'password', user: u });
    setForm({ newPassword: '' });
  };

  const submit = async (e) => {
    e.preventDefault();
    if (!dialog) return;
    setBusy(true);
    try {
      const id = dialog.user.accountId;
      if (dialog.kind === 'quota') {
        await apiFetch(`/api/v1/tenant/dashboard/users/${id}/quotas`, {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ maxConnections: Number(form.maxConnections), dataQuotaBytes: Math.round(Number(form.dataQuotaMB) * 1048576) }),
        });
      } else {
        await apiFetch(`/api/v1/tenant/dashboard/users/${id}/password`, {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ newPassword: form.newPassword }),
        });
      }
      setDialog(null);
      await load();
    } catch (err) {
      setError(err.message || t('error'));
    } finally { setBusy(false); }
  };

  if (loading) return <div className="loading">{t('loading')}</div>;

  return (
    <div className="users-container">
      <header className="page-heading">
        <div>
          <p className="eyebrow">◈ {t('nav_users')}</p>
          <h1>{t('users_title')}</h1>
          <p className="muted">{t('users_sub')}</p>
        </div>
        <button type="button" className="button button-secondary" onClick={load}>↻ {t('refresh')}</button>
      </header>
      {error && <div className="notice notice-error">{error}</div>}
      {users.length === 0 ? (
        <div className="content-card empty-state"><div className="empty-icon">◈</div><p>{t('users_empty')}</p></div>
      ) : (
        <section className="content-card">
          <div className="table-wrap">
            <table>
              <thead><tr>
                <th>{t('users_email')}</th><th>{t('users_max_conn')}</th><th>{t('users_quota')}</th>
                <th>{t('users_used')}</th><th>{t('users_state')}</th><th>{t('col_actions')}</th>
              </tr></thead>
              <tbody>
                {users.map((u) => (
                  <tr key={u.accountId}>
                    <td><span className="node-name">{u.email}</span><span className="node-id">{formatDate(u.createdAt, lang)}</span></td>
                    <td>{u.maxConnections ?? '—'}</td>
                    <td>{u.dataQuotaBytes > 0 ? formatBytes(u.dataQuotaBytes) : t('unlimited')}</td>
                    <td>{u.usedBytes > 0 ? formatBytes(u.usedBytes) : '0 B'}</td>
                    <td><Badge state={u.isEnabled ? 'on' : 'off'}>{u.isEnabled ? t('users_enabled') : t('users_disabled')}</Badge></td>
                    <td>
                      <div className="row-actions">
                        {u.isEnabled && <button className="button button-secondary button-small" onClick={() => openPassword(u)}>{t('users_reset_pass')}</button>}
                        <button className="button button-quiet button-small" onClick={() => openQuota(u)}>{t('users_edit_quota')}</button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}

      {dialog && (
        <Modal title={dialog.kind === 'quota' ? `${t('users_edit_quota')} · ${dialog.user.email}` : `${t('users_reset_pass')} · ${dialog.user.email}`} onClose={() => setDialog(null)}>
          <form className="hud-form" onSubmit={submit}>
            {dialog.kind === 'quota' ? (
              <>
                <div className="field"><label>{t('users_max_conn')}</label><input type="number" min="0" value={form.maxConnections} onChange={(e) => setForm({ ...form, maxConnections: e.target.value })} required /></div>
                <div className="field"><label>{t('users_quota_mb')}</label><input type="number" min="0" step="0.01" value={form.dataQuotaMB} onChange={(e) => setForm({ ...form, dataQuotaMB: e.target.value })} required /></div>
              </>
            ) : (
              <div className="field"><label>{t('users_new_pass')}</label><input type="password" minLength={8} autoComplete="new-password" value={form.newPassword} onChange={(e) => setForm({ ...form, newPassword: e.target.value })} required /></div>
            )}
            <div className="hud-form-actions">
              <button type="submit" className="button button-primary" disabled={busy}>{t('save')}</button>
              <button type="button" className="button button-quiet" onClick={() => setDialog(null)}>{t('cancel')}</button>
            </div>
          </form>
        </Modal>
      )}
    </div>
  );
}

export default Users;
