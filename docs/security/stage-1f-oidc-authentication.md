# Stage 1F — OIDC bearer authentication foundation

## Implemented

- Provider-neutral OpenID Connect discovery through a configured HTTPS Authority.
- Required Audience; partial configuration fails startup.
- JWT signature, issuer, audience, lifetime and signing-key validation.
- Explicit signing-algorithm allowlist: RS256, ES256 and PS256.
- HTTPS-only metadata, bounded metadata backchannel timeout, 60-second clock skew.
- Inbound claim mapping and token persistence disabled.
- Tokens without a subject claim are rejected.
- A named authorization policy requires an authenticated principal with a subject.
- Health endpoints remain anonymous. Host inventory is unavailable (503) until OIDC is configured; when configured it requires the signed platform permission claim socksdeck:platform:host.read in addition to an authenticated subject. Ordinary tenant users must not receive this claim.

## Configuration

Inject both settings from the deployment secret/configuration provider:

- SocksDeck__Authentication__Authority — HTTPS OIDC issuer/discovery base URL.
- SocksDeck__Authentication__Audience — API audience registered with the identity provider.

No client secret is required by the API's JWT bearer validation flow. Do not configure HTTP metadata or disable issuer, audience, signature or lifetime validation.

## Deliberately not included

- User/password database or custom password authentication.
- Interactive browser login; the future web client must use Authorization Code + PKCE with the selected identity provider.
- MFA enrollment/recovery or assurance-level policy. These depend on the selected provider and must be configured there, then mapped to a server-side policy.
- Tenant selection/membership resolution and transaction-local tenant context middleware.
- Platform-admin authorization for host inventory. This slice applies authentication only; host inventory must receive an explicit platform permission gate before production exposure.
- Public ingress, VPS deployment, agent enrollment or service execution.

OIDC validates who issued the token and its subject. It does not establish a SocksDeck tenant membership or role. Never treat arbitrary token role/group claims or client-supplied tenant IDs as SocksDeck authorization.
