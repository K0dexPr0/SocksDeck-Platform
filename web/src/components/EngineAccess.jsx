import React, { useCallback, useEffect, useState } from 'react';
import { apiFetch } from '../api';
import { useI18n } from '../i18n';
import { Badge, CopyButton, Modal, QrCode, formatDate } from './HudUi';

function ShareResult({ link, t }) {
  return (
    <div className="share-box">
      <div className="share-link">
        <div className="eyebrow" style={{ marginBottom: 6 }}>{t('access_share_link')}</div>
        <code>{link}</code>
        <div style={{ marginTop: 10 }}><CopyButton value={link} /></div>
      </div>
      <div className="qr-frame"><QrCode value={link} /></div>
    </div>
  );
}

function EngineAccess() {
  const { t, lang } = useI18n();
  const [proxyStatus, setProxyStatus] = useState(null);
  const [protocolStatus, setProtocolStatus] = useState(null);
  const [proxyUsers, setProxyUsers] = useState([]);
  const [clients, setClients] = useState([]);
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(true);
  const [dialog, setDialog] = useState(null);
  const [form, setForm] = useState({});
  const [share, setShare] = useState(null);
  const [busy, setBusy] = useState(false);
  const [oneTime, setOneTime] = useState({}); // proxyUserId -> password (session only)

  const host = typeof window !== 'undefined' ? window.location.hostname : '';

  const load = useCallback(async () => {
    try {
      const [ps, es, pu, pc] = await Promise.allSettled([
        apiFetch('/api/v1/tenant/proxy/3proxy/status'),
        apiFetch('/api/v1/tenant/protocols/status'),
        apiFetch('/api/v1/tenant/proxy/3proxy/users'),
        apiFetch('/api/v1/tenant/protocols/clients'),
      ]);
      if (ps.status === 'fulfilled') setProxyStatus(ps.value);
      if (es.status === 'fulfilled') setProtocolStatus(es.value);
      if (pu.status === 'fulfilled') setProxyUsers(Array.isArray(pu.value) ? pu.value : []);
      if (pc.status === 'fulfilled') setClients(Array.isArray(pc.value) ? pc.value : []);
      setError(null);
    } catch (err) {
      setError(err.message || t('error'));
    } finally { setLoading(false); }
  }, [t]);

  useEffect(() => { load(); }, [load]);

  const post = async (path, body) => {
    setBusy(true);
    try {
      const res = await apiFetch(path, body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : { method: 'POST' });
      await load();
      return res;
    } finally { setBusy(false); }
  };

  const proxyLink = (username, password, port) => `socks5://${encodeURIComponent(username)}:${encodeURIComponent(password)}@${host}:${port || proxyStatus?.socks5Port || 1080}`;
  const httpLink = (username, password, port) => `http://${encodeURIComponent(username)}:${encodeURIComponent(password)}@${host}:${port || proxyStatus?.httpConnectPort || 3128}`;

  const openCreateProxy = () => { setDialog({ kind: 'createProxy' }); setForm({ username: '', password: '', expiresAt: '' }); setShare(null); };
  const openRotate = (user) => { setDialog({ kind: 'rotate', user }); setForm({ password: '' }); setShare(null); };
  const openProxyLink = (user) => { setDialog({ kind: 'proxyLink', user }); setForm({ password: oneTime[user.proxyUserId] || '' }); setShare(null); };
  const openCreateClient = (protocol) => { setDialog({ kind: 'createClient', protocol }); setForm({ displayName: '', expiresAt: '' }); setShare(null); };

  const submit = async (e) => {
    e.preventDefault();
    try {
      if (dialog.kind === 'createProxy') {
        const expiresAt = form.expiresAt ? new Date(form.expiresAt).toISOString() : null;
        const res = await post('/api/v1/tenant/proxy/3proxy/users', { username: form.username, password: form.password, expiresAt });
        if (res?.user?.proxyUserId) setOneTime(prev => ({ ...prev, [res.user.proxyUserId]: form.password }));
        setShare({ socks5: proxyLink(res?.user?.proxyUsername || form.username, form.password), http: httpLink(res?.user?.proxyUsername || form.username, form.password) });
      } else if (dialog.kind === 'rotate') {
        await post(`/api/v1/tenant/proxy/3proxy/users/${dialog.user.proxyUserId}/rotate-password`, { password: form.password });
        setOneTime(prev => ({ ...prev, [dialog.user.proxyUserId]: form.password }));
        setShare({ socks5: proxyLink(dialog.user.proxyUsername, form.password), http: httpLink(dialog.user.proxyUsername, form.password) });
      } else if (dialog.kind === 'proxyLink') {
        setShare({ socks5: proxyLink(dialog.user.proxyUsername, form.password), http: httpLink(dialog.user.proxyUsername, form.password) });
      } else if (dialog.kind === 'createClient') {
        const path = dialog.protocol === 'xray' ? '/api/v1/tenant/protocols/xray/vless-reality/clients' : '/api/v1/tenant/protocols/sing-box/shadowsocks-2022/clients';
        const expiresAt = form.expiresAt ? new Date(form.expiresAt).toISOString() : null;
        const res = await post(path, { displayName: form.displayName, expiresAt });
        setShare({ link: res?.shareLink || res?.configuration || 'OK' });
      }
    } catch (err) {
      setError(err.message || t('error'));
    }
  };

  const getShareLink = async (client) => {
    try {
      setBusy(true);
      const res = await apiFetch(`/api/v1/tenant/protocols/clients/${client.protocolClientId}/share-link`);
      const link = typeof res === 'string' ? res : res?.shareLink;
      setDialog({ kind: 'showLink', client });
      setShare({ link });
    } catch (err) {
      setError(err.message || t('error'));
    } finally { setBusy(false); }
  };

  if (loading) return <div className="loading">{t('loading')}</div>;

  return (
    <div className="access-container">
      <header className="page-heading">
        <div>
          <p className="eyebrow">◈ {t('nav_access')}</p>
          <h1>{t('access_title')}</h1>
          <p className="muted">{t('access_sub')}</p>
        </div>
        <button type="button" className="button button-secondary" onClick={load}>↻ {t('refresh')}</button>
      </header>
      {error && <div className="notice notice-error">{error}</div>}

      <div className="engine-grid">
        <div className="engine-card">
          <div className="engine-head">
            <span className="engine-name">3proxy · SOCKS5 / HTTP CONNECT</span>
            <Badge state={proxyStatus?.status === 'active' ? 'on' : 'off'}>{proxyStatus?.status === 'active' ? t('online') : proxyStatus?.status || t('offline')}</Badge>
          </div>
          <p className="muted">{t('access_socks_port')}: <span className="engine-port">{proxyStatus?.socks5Port ?? '—'}</span> · {t('access_http_port')}: <span className="engine-port">{proxyStatus?.httpConnectPort ?? '—'}</span></p>
        </div>
        <div className="engine-card">
          <div className="engine-head">
            <span className="engine-name">Xray · VLESS / REALITY</span>
            <Badge state={protocolStatus?.xray?.status === 'active' ? 'on' : 'off'}>{protocolStatus?.xray?.status === 'active' ? t('online') : protocolStatus?.xray?.status || t('offline')}</Badge>
          </div>
          <p className="muted">{t('access_xray_port')}: <span className="engine-port">{protocolStatus?.xray?.port ?? '—'}</span></p>
        </div>
        <div className="engine-card">
          <div className="engine-head">
            <span className="engine-name">sing-box · Shadowsocks 2022</span>
            <Badge state={protocolStatus?.singBox?.status === 'active' ? 'on' : 'off'}>{protocolStatus?.singBox?.status === 'active' ? t('online') : protocolStatus?.singBox?.status || t('offline')}</Badge>
          </div>
          <p className="muted">{t('access_ss_port')}: <span className="engine-port">{protocolStatus?.singBox?.port ?? '—'}</span></p>
        </div>
      </div>

      <section className="content-card">
        <div className="section-heading">
          <div><h3>{t('access_proxy_users')}</h3><p className="muted">{t('access_proxy')}</p></div>
          <button type="button" className="button button-primary button-small" onClick={openCreateProxy}>+ {t('access_new_user')}</button>
        </div>
        {proxyUsers.length === 0 ? (
          <div className="empty-state"><div className="empty-icon">◈</div><p>{t('users_empty')}</p></div>
        ) : (
          <div className="table-wrap">
            <table>
              <thead><tr><th>{t('access_username')}</th><th>{t('users_state')}</th><th>{t('access_expires')}</th><th>{t('access_rotated')}</th><th>{t('col_actions')}</th></tr></thead>
              <tbody>
                {proxyUsers.map(u => (
                  <tr key={u.proxyUserId}>
                    <td><span className="node-name">{u.displayUsername}</span><span className="node-id">{u.proxyUsername}</span></td>
                    <td><Badge state={u.isEnabled ? 'on' : 'off'}>{u.isEnabled ? t('users_enabled') : t('users_disabled')}</Badge></td>
                    <td>{u.expiresAt ? formatDate(u.expiresAt, lang) : t('never')}</td>
                    <td>{u.lastRotatedAt ? formatDate(u.lastRotatedAt, lang) : '—'}</td>
                    <td>
                      <div className="row-actions">
                        <button className="button button-secondary button-small" onClick={() => openProxyLink(u)}>{t('access_share_link')}</button>
                        <button className="button button-quiet button-small" onClick={() => openRotate(u)}>{t('access_rotate')}</button>
                        <button className="button button-quiet button-small" disabled={busy} onClick={() => post(`/api/v1/tenant/proxy/3proxy/users/${u.proxyUserId}/${u.isEnabled ? 'disable' : 'enable'}`)}>
                          {u.isEnabled ? t('access_disable') : t('access_enable')}
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className="content-card">
        <div className="section-heading">
          <div><h3>{t('access_protocol_clients')}</h3><p className="muted">{t('access_protocols')}</p></div>
          <div className="row-actions">
            <button type="button" className="button button-primary button-small" onClick={() => openCreateClient('xray')}>+ VLESS/REALITY</button>
            <button type="button" className="button button-secondary button-small" onClick={() => openCreateClient('ss')}>+ Shadowsocks 2022</button>
          </div>
        </div>
        {clients.length === 0 ? (
          <div className="empty-state"><div className="empty-icon">◈</div><p>{t('users_empty')}</p></div>
        ) : (
          <div className="table-wrap">
            <table>
              <thead><tr><th>{t('access_display_name')}</th><th>{t('access_protocol')}</th><th>{t('users_state')}</th><th>{t('access_expires')}</th><th>{t('col_actions')}</th></tr></thead>
              <tbody>
                {clients.map(c => (
                  <tr key={c.protocolClientId}>
                    <td><span className="node-name">{c.displayName}</span><span className="node-id">{c.clientName}</span></td>
                    <td><span className="role-chip">{c.protocol}</span></td>
                    <td><Badge state={c.isEnabled ? 'on' : 'off'}>{c.isEnabled ? t('users_enabled') : t('users_disabled')}</Badge></td>
                    <td>{c.expiresAt ? formatDate(c.expiresAt, lang) : t('never')}</td>
                    <td>
                      <div className="row-actions">
                        <button className="button button-secondary button-small" disabled={busy} onClick={() => getShareLink(c)}>{t('access_get_link')} / {t('access_qr')}</button>
                        <button className="button button-quiet button-small" disabled={busy} onClick={() => post(`/api/v1/tenant/protocols/clients/${c.protocolClientId}/renew`, { expiresAt: new Date(Date.now() + 30 * 86400 * 1000).toISOString() })}>{t('access_ttl')}</button>
                        <button className="button button-quiet button-small" disabled={busy} onClick={() => post(`/api/v1/tenant/protocols/clients/${c.protocolClientId}/${c.isEnabled ? 'disable' : 'enable'}`)}>
                          {c.isEnabled ? t('access_disable') : t('access_enable')}
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      {dialog && (
        <Modal title={
          dialog.kind === 'createProxy' ? t('access_new_user') :
          dialog.kind === 'rotate' ? `${t('access_rotate')} · ${dialog.user.displayUsername}` :
          dialog.kind === 'proxyLink' ? `${t('access_share_link')} · ${dialog.user.displayUsername}` :
          dialog.kind === 'createClient' ? (dialog.protocol === 'xray' ? t('access_create_vless') : t('access_create_ss')) : t('access_share_link')
        } onClose={() => { setDialog(null); setShare(null); }}>
          {dialog.kind === 'showLink' ? (
            share?.link ? <ShareResult link={share.link} t={t} /> : <p className="muted">{t('access_get_link')}</p>
          ) : (
            <form className="hud-form" onSubmit={submit}>
              {dialog.kind === 'createProxy' && (
                <>
                  <div className="field"><label>{t('access_username')}</label><input value={form.username} onChange={(e) => setForm({ ...form, username: e.target.value })} required /></div>
                  <div className="field"><label>{t('access_password')}</label><input type="text" autoComplete="off" value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} minLength={8} required /></div>
                  <div className="field"><label>{t('access_expiry')}</label><input type="datetime-local" value={form.expiresAt} onChange={(e) => setForm({ ...form, expiresAt: e.target.value })} /></div>
                </>
              )}
              {dialog.kind === 'rotate' && (
                <div className="field"><label>{t('access_password')}</label><input type="text" autoComplete="off" value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} minLength={8} required /></div>
              )}
              {dialog.kind === 'proxyLink' && (
                <div className="field"><label>{t('access_password')}</label><input type="password" autoComplete="off" value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} required /></div>
              )}
              {dialog.kind === 'createClient' && (
                <>
                  <div className="field"><label>{t('access_display_name')}</label><input value={form.displayName} onChange={(e) => setForm({ ...form, displayName: e.target.value })} required /></div>
                  <div className="field"><label>{t('access_expiry')}</label><input type="datetime-local" value={form.expiresAt} onChange={(e) => setForm({ ...form, expiresAt: e.target.value })} /></div>
                </>
              )}
              <div className="hud-form-actions">
                <button type="submit" className="button button-primary" disabled={busy}>{t('confirm')}</button>
                <button type="button" className="button button-quiet" onClick={() => { setDialog(null); setShare(null); }}>{t('close')}</button>
              </div>
              {share && (share.socks5 || share.link) && (
                <>
                  <div className="notice">{t('access_one_time_hint')}</div>
                  {share.socks5 && <ShareResult link={share.socks5} t={t} />}
                  {share.http && <ShareResult link={share.http} t={t} />}
                  {share.link && <ShareResult link={share.link} t={t} />}
                </>
              )}
            </form>
          )}
        </Modal>
      )}
    </div>
  );
}

export default EngineAccess;
