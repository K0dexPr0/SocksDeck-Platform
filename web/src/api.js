// Minimal API client for the SocksDeck dashboard (same-origin).
// Supports OIDC Bearer token or local auth cookie + CSRF header.

const config = (window.__SOCKSDECK_CONFIG || {});

async function getConfig() {
  const res = await fetch('/app-config.json');
  return res.json();
}

export async function apiFetch(path, options = {}, token = null, tenantId = null) {
  const headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'credentials': 'same-origin',
  };
  if (options.csrf) {
    // fetch CSRF token from /api/v1/local-auth/csrf
    const csrfRes = await fetch('/api/v1/local-auth/csrf');
    if (csrfRes.ok) {
      const data = await csrfRes.json();
      headers['X-SocksDeck-CSRF'] = data.token || data.csrfToken || '';
    }
  }
  if (token) headers['Authorization'] = 'Bearer ' + token;
  if (tenantId) headers['X-SocksDeck-Tenant'] = tenantId;

  const res = await fetch(path, {
    ...options,
    headers,
  });
  if (res.status === 204) return null;
  const text = await res.text();
  try {
    return { status: res.status, data: text ? JSON.parse(text) : null };
  } catch {
    return { status: res.status, data: text };
  }
}

export async function initAuth() {
  const config = await getConfig();
  return config;
}

export { apiFetch };
