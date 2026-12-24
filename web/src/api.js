// Minimal API client for the SocksDeck dashboard (same-origin).
// Delegates to window.SocksDeckAuth.apiFetch which handles:
//   - OIDC Bearer token (when authenticated via OIDC)
//   - Local auth cookie + X-SocksDeck-CSRF header (when authenticated locally)
// Uses global window.__SOCKSDECK_TENANT_ID set by AuthInit after tenant selection.

export async function apiFetch(path, options = {}, tenantId = null) {
  if (!tenantId && typeof window !== 'undefined' && window.__SOCKSDECK_TENANT_ID) {
    tenantId = window.__SOCKSDECK_TENANT_ID;
  }
  if (!window.SocksDeckAuth) {
    throw new Error('El módulo de autenticación (auth.js) aún no está disponible.');
  }
  const response = await window.SocksDeckAuth.apiFetch(path, options, tenantId);
  if (response.status === 401) {
    // Session expired — redirect to login
    if (typeof window !== 'undefined') window.location.replace('/');
    throw new Error('Sesión expirada. Inicia sesión nuevamente.');
  }
  if (response.status === 204) return null;
  let data = null;
  try {
    const text = await response.text();
    data = text ? JSON.parse(text) : null;
  } catch {
    data = null;
  }
  if (!response.ok) {
    const message = data && data.error
      ? data.error
      : `La solicitud no pudo completarse (HTTP ${response.status}).`;
    throw new Error(message);
  }
  return data;
}

export function setTenantId(id) {
  if (typeof window !== 'undefined') window.__SOCKSDECK_TENANT_ID = id;
}

export async function loadTenants() {
  return apiFetch('/api/v1/me/tenants');
}
