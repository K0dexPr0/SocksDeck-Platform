# Stage 0 security review

- **Status:** Static design review completed; owner accepted baseline on 2026-12-22; implementation testing pending
- **Date:** 2026-12-22
- **Scope:** Architecture, threat model, legacy compatibility boundary and initial deployment plan

## Executive result

The proposed control-plane/data-plane separation is directionally sound, and the design correctly avoids treating a public proxy listener as a management endpoint. However, SocksDeck is **not approved for production deployment**. Several security controls remain design requirements rather than implemented and tested controls.

This review is a static architecture review. It is not a penetration test, code audit of an implemented platform, or security certification.

## Findings and required decisions

| ID | Priority | Finding | Required action | Gate |
|---|---|---|---|---|
| SEC-001 | Critical | Multi-tenant isolation is only a design requirement today | Implement tenant-scoped authorization and negative cross-tenant tests before customer data is hosted | Before Cloud beta |
| SEC-002 | Critical | Public proxy listeners could be abused if enabled without policy | Default-deny listeners; require auth, ACLs, limits and exposure tests | Before any public proxy |
| SEC-003 | High | Agent identity and command authentication mechanism is undecided | Choose identity bootstrap, rotation, revocation, command expiry and replay defense | Before agent implementation |
| SEC-004 | High | No secret-management mechanism has been selected | Define key storage, encryption at rest, rotation, backup and recovery | Before storing production secrets |
| SEC-005 | High | Unrestricted remote shell would create fleet-wide compromise risk | Keep command API typed and allowlisted; no arbitrary shell endpoint | Architectural invariant |
| SEC-006 | High | Engine-level per-user usage accounting is not yet validated | Test byte counters and attribution for each engine/version; do not bill from estimates | Before billing |
| SEC-007 | High | Legacy BAT panel uses a shared query-token pattern for management | Preserve the legacy artifact, restrict exposure and assess a compatible hardening path; do not reuse this auth model in Cloud | Before remote legacy exposure |
| SEC-008 | Medium | TLS, session, CSRF, rate-limit and audit controls are not implemented yet | Convert requirements into API and dashboard tests | Before Cloud beta |
| SEC-009 | Medium | Installer and dependency integrity controls are not implemented | Pin versions, verify checksums/signatures, and test rollback | Before VPS installer release |
| SEC-010 | Medium | The discussed 1-GB VPS may be undersized for combined roles | Benchmark or separate control-plane and data-plane workloads | Before production sizing |

Priority labels express engineering urgency, not an assertion that a vulnerability has already been exploited.

## Required architecture decisions

The following choices remain open and must be recorded as ADRs before implementation reaches the relevant component:

1. User authentication provider, MFA policy and account recovery.
2. Agent identity model: mutual TLS, short-lived enrollment tokens or a layered approach.
3. Secret storage and encryption-key management on the selected hosting provider.
4. Agent command schema, signing/authentication, expiry, idempotency and replay handling.
5. Audit retention, access policy and tamper-evidence requirements.
6. Exact engine versions and reliable per-user usage accounting support.

## Security acceptance gates

### Before first VPS proxy listener

- [ ] Authentication and ACL policy configured.
- [ ] Explicit bind address and firewall policy reviewed.
- [ ] No management or database port exposed publicly.
- [ ] Unauthorized and unauthenticated connection tests pass.
- [ ] Configuration backup and rollback tested.

### Before first Windows agent

- [ ] Unique device identity and secure enrollment implemented.
- [ ] Revocation and rotation tested.
- [ ] Agent command allowlist and expiry implemented.
- [ ] Replay and stale-command tests pass.
- [ ] Agent continues last known-good operation while offline.

### Before Cloud beta

- [ ] Tenant isolation tests pass for every API resource and background job.
- [ ] RBAC and MFA policy implemented.
- [ ] CSRF/session protections and rate limits tested.
- [ ] Audit events are generated for sensitive actions.
- [ ] Secret values are absent from logs and error responses.
- [ ] Backup restore and incident recovery are exercised.

### Before commercial billing

- [ ] Per-user usage measurement validated per supported engine.
- [ ] Measurement units, reset windows and attribution limitations documented.
- [ ] Reconciliation and dispute investigation process implemented.
- [ ] Quotas fail safely and cannot be bypassed through alternate listeners.

## Stage 0 disposition

- Architecture baseline: reviewed; no fundamental blocker to proceeding with a non-production prototype.
- Threat model: reviewed; open decisions remain.
- Legacy BAT: archived and described; runtime regression is not yet executed.
- Upstream licensing: unresolved; no source redistribution clearance is assumed.
- VPS runbook: draft only; no server changes are authorized by this document.

**Decision:** The owner accepted the documented security baseline and clean-room implementation policy on 2026-12-22. Proceed with repository-level Stage 1 and non-production prototypes. This acceptance does not mean controls are implemented, does not clear legacy licensing, and does not authorize production deployment, public proxy listeners, firewall changes or DNS changes.
