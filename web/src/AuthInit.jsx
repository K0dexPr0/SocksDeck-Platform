import React, { useEffect, useState } from 'react';
import { useI18n } from './i18n';

function AuthInit({ children }) {
  const { t } = useI18n();
  const [status, setStatus] = useState('loading');
  const [bootstrapRequired, setBootstrapRequired] = useState(false);
  const [oidcEnabled, setOidcEnabled] = useState(false);

  useEffect(() => {
    (async () => {
      try {
        const res = await fetch('/app-config.json');
        if (!res.ok) throw new Error('No se pudo leer /app-config.json');
        const config = await res.json();
        window.SocksDeckAuth.configure(config);
        setOidcEnabled(Boolean(config?.oidcConfigured));

        // Local auth status decides whether the first-run wizard is shown.
        try {
          const authStatus = await fetch('/api/v1/local-auth/status');
          if (authStatus.ok) {
            const data = await authStatus.json();
            setBootstrapRequired(Boolean(data.bootstrapRequired));
          }
        } catch { /* local auth endpoint may be unavailable */ }

        if (await window.SocksDeckAuth.checkLocalSession()) {
          const tenants = await fetch('/api/v1/me/tenants');
          if (tenants.ok) {
            const tenantList = await tenants.json();
            if (Array.isArray(tenantList) && tenantList.length > 0) {
              window.__SOCKSDECK_TENANT_ID = tenantList[0].tenantId;
            }
          }
          setStatus('authenticated');
        } else {
          setStatus('unauthenticated');
        }
      } catch (e) {
        setStatus('error');
      }
    })();
  }, []);

  if (status === 'loading') return <div className="login-shell"><div className="loading">{t('loading')}</div></div>;
  if (status === 'error') return <div className="login-shell"><div className="error">{t('auth_error')}: /app-config.json</div></div>;
  if (status === 'unauthenticated') return <LoginView bootstrapRequired={bootstrapRequired} oidcEnabled={oidcEnabled} />;
  return children;
}

function LoginView({ bootstrapRequired, oidcEnabled }) {
  const { t, lang, setLang, theme, toggleTheme } = useI18n();
  const [mode, setMode] = useState(bootstrapRequired ? 'wizard' : 'login');

  return (
    <div className="login-shell">
      <nav className="navbar" style={{ margin: '0 -20px 0', width: 'calc(100% + 40px)' }}>
        <div className="navbar-brand">
          <span className="brand-mark">SD</span>
          <span>
            <span className="brand-title">{t('brand')}</span>
            <span className="brand-sub">{t('tagline')}</span>
          </span>
        </div>
        <div className="nav-controls">
          <span className="hud-live">HUD</span>
          <select aria-label={t('language')} className="hud-select" value={lang} onChange={(e) => setLang(e.target.value)}>
            <option value="es">ES</option>
            <option value="en">EN</option>
            <option value="pt">PT</option>
          </select>
          <button type="button" className="button button-quiet button-small" onClick={toggleTheme}>
            {theme === 'dark' ? t('theme_light') : t('theme_dark')}
          </button>
        </div>
      </nav>
      <div className="login-hud">
        <div className="login-copy">
          <p className="eyebrow">◈ {t('auth_title')}</p>
          <h1>SocksDeck<span style={{ color: 'var(--accent)' }}>.</span></h1>
          <p className="lead">{t('auth_subtitle')}</p>
          <div className="feature-row">
            <span><i className="feature-dot" />3proxy · SOCKS5 / HTTP CONNECT</span>
            <span><i className="feature-dot" />Xray VLESS / REALITY</span>
            <span><i className="feature-dot" />sing-box Shadowsocks 2022</span>
            <span><i className="feature-dot" />PostgreSQL TLS · Caddy</span>
          </div>
        </div>
        <div className="login-card">
          <div className="card-icon">◈</div>
          <h2>{bootstrapRequired ? t('auth_wizard_title') : t('auth_title')}</h2>
          <p className="muted">{bootstrapRequired ? t('auth_wizard_hint') : t('auth_subtitle')}</p>
          <div className="hud-line" />
          {bootstrapRequired && (
            <div className="hud-tabs">
              <button type="button" className={'hud-tab ' + (mode === 'wizard' ? 'active' : '')} onClick={() => setMode('wizard')}>{t('auth_wizard_title')}</button>
              <button type="button" className={'hud-tab ' + (mode === 'login' ? 'active' : '')} onClick={() => setMode('login')}>{t('auth_login_submit')}</button>
            </div>
          )}
          {mode === 'wizard' && bootstrapRequired ? <BootstrapForm /> : <LocalLoginForm />}
          {oidcEnabled && (
            <button type="button" className="button button-secondary button-wide" style={{ marginTop: 12 }} onClick={() => window.SocksDeckAuth.login()}>
              {t('auth_oidc')}
            </button>
          )}
          <p className="footer-note"> Joel DLC / KodexDev · SocksDeck ADM</p>
        </div>
      </div>
    </div>
  );
}

function BootstrapForm() {
  const { t } = useI18n();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [slug, setSlug] = useState('default');
  const [displayName, setDisplayName] = useState('SocksDeck');
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  const submit = async (e) => {
    e.preventDefault();
    setBusy(true); setError(null);
    try {
      await window.SocksDeckAuth.bootstrapLocal(email, password, slug, displayName);
      window.location.reload();
    } catch (err) {
      setError(err.message || t('auth_error'));
    } finally { setBusy(false); }
  };

  return (
    <form className="hud-form" onSubmit={submit}>
      <div className="field"><label>{t('auth_email')}</label><input type="email" autoComplete="username" value={email} onChange={(e) => setEmail(e.target.value)} required /></div>
      <div className="field"><label>{t('auth_password')}</label><input type="password" autoComplete="new-password" minLength={12} value={password} onChange={(e) => setPassword(e.target.value)} required /></div>
      <div className="field-row">
        <div className="field"><label>{t('auth_tenant_slug')}</label><input value={slug} onChange={(e) => setSlug(e.target.value)} required /></div>
        <div className="field"><label>{t('auth_tenant_name')}</label><input value={displayName} onChange={(e) => setDisplayName(e.target.value)} required /></div>
      </div>
      <button type="submit" className="button button-primary button-wide" disabled={busy}>{t('auth_wizard_submit')}</button>
      {error && <p className="error">{error}</p>}
    </form>
  );
}

function LocalLoginForm() {
  const { t } = useI18n();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);
  return (
    <form className="hud-form" onSubmit={async (e) => {
      e.preventDefault();
      setBusy(true); setError(null);
      try {
        await window.SocksDeckAuth.loginLocal(email, password);
        window.location.reload();
      } catch (err) {
        setError(err.message || t('auth_error'));
      } finally { setBusy(false); }
    }}>
      <div className="field"><label>{t('auth_email')}</label><input type="email" autoComplete="username" value={email} onChange={(e) => setEmail(e.target.value)} required /></div>
      <div className="field"><label>{t('auth_password')}</label><input type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} required /></div>
      <button type="submit" className="button button-primary button-wide" disabled={busy}>{t('auth_login_submit')}</button>
      {error && <p className="error">{error}</p>}
    </form>
  );
}

export default AuthInit;
