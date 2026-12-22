# ADR 0002 — Approved security baseline and clean-room implementation

- **Status:** Accepted by project owner
- **Date:** 2026-12-22
- **Scope:** SocksDeck Platform development and non-production prototypes

## Decision

The project owner has approved the Stage 0 security model and the clean-room implementation policy.

SocksDeck Platform will be implemented as a new codebase. The legacy repositories `Kodex-DLC-ADM` and `kodexdev` may be used as capability references during analysis, but their source code, assets or bundled dependencies must not be copied into this repository unless provenance, license compatibility and redistribution rights are established and explicitly approved.

The archived SocksDeck BAT remains a compatibility artifact. It must be preserved byte-for-byte; new work must not silently replace or modify it.

## Mandatory security requirements

1. **Default deny:** no unauthenticated public proxy listener.
2. **Tenant isolation:** tenant context is derived from authenticated identity and enforced server-side at every data-access boundary. Never trust a client-supplied TenantId as authorization.
3. **Identity and authorization:** authenticated identities, explicit roles and least privilege for every privileged operation.
4. **Agent trust:** outbound TLS connections, authenticated enrollment, unique device identity, revocation and replay-resistant command handling.
5. **Secrets:** no secrets in source control, logs, URLs, diagnostics or plaintext configuration. Define encryption and key rotation before storing production secrets.
6. **No arbitrary remote shell:** agents accept only versioned, typed, allow-listed operations with validation, expiry, idempotency and audit.
7. **Web security:** secure session handling, CSRF protection where applicable, rate limits, input validation and safe error responses.
8. **Auditability:** record security-relevant administrative actions without recording secret values.
9. **Safe configuration lifecycle:** validate, back up, apply and verify changes; provide rollback.
10. **Network separation:** management endpoints and proxy listeners have separate exposure policies.

## Stage 1 implementation boundaries

- Local development and non-production scaffolding only.
- API binds to loopback by default.
- No public listener, customer registration, proxy provisioning, remote command execution, billing or production secrets.
- No VPS, DNS, firewall or existing service changes are authorized by this decision.
- A production deployment requires separate explicit approval after security and operational gates pass.

## Open gates

- Resolve provenance and licensing of legacy code and third-party dependencies before any reuse.
- Complete Windows 10/11 BAT runtime regression tests; the existing CI check proves file integrity only.
- Select and implement authentication, MFA/recovery, agent identity, secret/key management, command signing/replay protection and audit retention.
- Add automated tenant-isolation, authentication, authorization, abuse/rate-limit and proxy exposure tests before multi-tenant exposure.
- Validate capacity and deployment topology against the actual VPS before deployment.

## Consequences

The clean-room approach may require more implementation effort, but avoids assuming rights that have not been established and allows the platform to replace unsafe legacy patterns. Acceptance of this ADR is approval of the design baseline, not evidence that the controls are already implemented.
