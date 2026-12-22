# Stage 1N — SocksDeck web admin panel

## Scope

The API serves a dependency-free static web panel from its own origin. The first panel provides:

- OIDC login using Authorization Code + PKCE (S256).
- Active tenant discovery and tenant selection.
- Node inventory and status summary.
- Owner/admin node disable, enable and revoke actions.
- One-time enrollment-token generation and copy.
- Clear role-aware UI; server-side authorization remains authoritative.

The panel does not yet configure proxy protocols, manage listeners, install agents, execute OS commands, or change firewall rules.

## Configuration

The API's existing OIDC bearer validation must be configured, plus these public web-client settings:

- SocksDeck:Authentication:Authority — exact OIDC issuer URL (HTTPS).
- SocksDeck:Authentication:Audience — audience expected by the API for access tokens.
- SocksDeck:Web:ClientId — public SPA client ID; never a client secret.
- SocksDeck:Web:Scope — space-separated scopes, including openid and the provider's API scope.
- SocksDeck:Web:RedirectUri — exact HTTPS callback URI on the same host as the panel, normally https://panel.example.com/.

Register the client at the identity provider as a public client:

1. Authorization Code grant enabled.
2. PKCE S256 required.
3. Exact redirect URI registered.
4. Token endpoint CORS permits the panel origin.
5. Access tokens are JWTs with the configured API audience.
6. ID-token signing algorithm is RS256, ES256 or PS256.
7. The authorization, token and JWKS endpoints published by discovery use the configured issuer origin (the panel CSP allows only that HTTPS origin plus itself).

No client secret is used by the browser. No refresh token is requested. The access token remains in JavaScript memory only; sessionStorage holds only the short-lived PKCE verifier/state/nonce during the redirect round trip. Reloading the page requires a new login. The sign-out control clears the local browser session; it does not terminate the identity provider's single-sign-on session. ID-token signature, issuer, audience, expiry and nonce are verified against the provider JWKS before the access token is accepted by the UI. The API independently validates every access token.

## API additions

- GET /api/v1/me/tenants — returns active memberships for the authenticated issuer/subject pair; no client-supplied tenant ID is trusted.
- GET /app-config.json — exposes only public browser configuration and uses no-store caching.

All tenant API calls remain same-origin and use the X-SocksDeck-Tenant selector header. PostgreSQL membership resolution and RLS remain authoritative.

## Security headers and transport

The API adds a restrictive Content-Security-Policy, no-sniff, frame denial, no-referrer and permissions-policy headers. The page loads only first-party scripts and styles. Dynamic values are inserted as text, not HTML.

Production access still requires a TLS reverse proxy in front of the loopback-bound API. Configure proxy access logs to redact query parameters on the OIDC callback path so authorization codes and state values are not retained. Do not expose the API directly to the Internet. No VPS, DNS, firewall or public ingress changes are part of this stage.
