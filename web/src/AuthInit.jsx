import React, { useEffect, useState } from 'react';

function AuthInit({ children }) {
  const [status, setStatus] = useState('loading');

  useEffect(() => {
    (async () => {
      try {
        // Step 1: load /app-config.json (OIDC config)
        const res = await fetch('/app-config.json');
        if (!res.ok) throw new Error('No se pudo leer /app-config.json');
        const config = await res.json();
        window.SocksDeckAuth.configure(config);

        // Step 2: check local session
        if (await window.SocksDeckAuth.checkLocalSession()) {
          // Step 3: load tenants and set the global tenant id
          const tenants = await fetch('/api/v1/me/tenants');
          if (tenants.ok && tenants.data) {
            const tenantList = Array.isArray(tenants.data) ? tenants.data : [];
            if (tenantList.length > 0) {
              // Set first tenant as default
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

  if (status === 'loading') return <div>Cargando...</div>;
  if (status === 'error') return <div>Error de configuración</div>;
  if (status === 'unauthenticated') return <LoginView />;
  return children;
}

function LoginView() {
  return (
    <div className="login-view">
      <h2>SocksDeck — Iniciar sesión</h2>
      <button onClick={() => window.SocksDeckAuth.login()}>Login con OIDC</button>
      <LocalLoginForm />
    </div>
  );
}

function LocalLoginForm() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);
  return (
    <form onSubmit={async (e) => {
      e.preventDefault();
      setBusy(true);
      setError(null);
      try {
        await window.SocksDeckAuth.loginLocal(email, password);
        // After login, reload to re-check session
        window.location.reload();
      } catch (err) {
        setError(err.message);
      } finally {
        setBusy(false);
      }
    }}>
      <input type="email" placeholder="Email" value={email} onChange={(e) => setEmail(e.target.value)} required />
      <input type="password" placeholder="Password" value={password} onChange={(e) => setPassword(e.target.value)} required />
      <button type="submit" disabled={busy}>Login local</button>
      {error && <p className="error">{error}</p>}
    </form>
  );
}

export default AuthInit;
