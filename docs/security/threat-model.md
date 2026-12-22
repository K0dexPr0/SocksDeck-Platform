# Initial security threat model

- **Status:** Initial baseline; requires review before production
- **Date:** 2026-12-22
- **Scope:** SocksDeck control plane, Linux/Windows agents, proxy engines and administration interfaces

## Security objectives

1. Prevent unauthorized use of proxy services.
2. Prevent one tenant from accessing another tenant's users, credentials, nodes, configuration or usage.
3. Prevent an attacker from taking over a managed node through the control plane.
4. Protect credentials, agent identities and TLS private keys.
5. Preserve a known-good service configuration during failed updates or control-plane outages.
6. Make sensitive administrative actions attributable and auditable.
7. Minimize the impact of a compromised user account, agent or proxy credential.

## Assets

- User passwords, sessions and MFA material if enabled.
- Tenant records and authorization policies.
- Proxy credentials, access tokens and device identities.
- TLS certificates and private keys.
- Desired and applied node configurations.
- Agent command channel and command-signing/authentication material.
- Usage records, audit events and operational logs.
- VPS access credentials and deployment secrets.

## Trust boundaries

- Public internet to dashboard/API ingress.
- One tenant to another tenant.
- Control plane to each managed node.
- Agent process to local operating system and proxy engine.
- Proxy listener to external client.
- Administrator workstation to privileged management interfaces.
- Build and release pipeline to deployed artifacts.

Every boundary requires explicit authentication, authorization, validation and logging appropriate to the data crossing it.

## Threat register

| Threat | Potential impact | Required control |
|---|---|---|
| Public unauthenticated proxy listener | Abuse, bandwidth theft, provider suspension | Default-deny listener policy, authentication, ACLs, exposure tests |
| Cross-tenant IDOR or query leakage | Customer data or node compromise | Server-side tenant scoping, authorization tests, database constraints where appropriate |
| Stolen/replayed agent credential | Unauthorized node control | Unique revocable identity, rotation, replay-resistant commands, short-lived authorization |
| Malicious or compromised administrator | Fleet-wide compromise | RBAC, least privilege, re-authentication for sensitive actions, immutable audit destination where feasible |
| Command injection through dashboard fields | Remote code execution | No arbitrary shell API; typed operations, strict validation, parameterized process invocation |
| Malicious configuration or engine parser exploit | Service outage or node compromise | Allowlisted schema, engine validation, least-privilege service account, backup and rollback |
| Secret leakage in logs or exports | Credential takeover | Redaction, secret scanning, restricted log access, no secret query parameters |
| Agent offline or delayed command delivery | Stale or unsafe state | Desired-state revisions, expiry, idempotency, acknowledgements, safe offline behavior |
| Dependency or installer compromise | Fleet compromise | Pinned versions, checksum/signature verification, trusted release sources, update review |
| Resource exhaustion | Service degradation | Rate limits, quotas, connection limits, bounded queues and monitoring |
| TLS/DNS misconfiguration | Interception or loss of service | Certificate validation, controlled DNS changes, renewal monitoring |
| Inaccurate usage attribution | Incorrect billing or customer disputes | Do not bill on unvalidated estimates; reconcile engine counters and document measurement semantics |

## Mandatory security requirements

### Identity and authorization

- All management endpoints require authentication.
- Authorization is enforced on the server for every object and action.
- Tenant context is derived from the authenticated principal, not trusted from a client-supplied tenant ID.
- Roles are explicit and least-privilege; customer roles cannot administer other tenants or platform infrastructure.
- Credentials and device identities can be revoked independently.
- Sensitive operations require audit events.

### Agent channel

- Each agent has a unique identity and revocation path.
- TLS certificate validation is mandatory.
- Commands are typed, scoped to a registered node and versioned.
- Commands have unique IDs, expiry and idempotency/replay handling.
- Agents reject unknown command types and stale desired-state revisions.
- The platform must not expose an unrestricted remote shell through the agent.
- Agent updates must be authenticated and integrity-checked.

### Proxy services

- Public listeners require explicit authorization policy before activation.
- Management ports must not be exposed as public proxy ports.
- Authentication, ACLs, connection limits and rate limits are configured per service where supported.
- Default bind addresses must be explicit; no accidental wildcard listener.
- Credentials are stored hashed or encrypted according to their use. Recoverable client secrets must be encrypted at rest with managed key material and never logged.
- Protocol support and accounting capabilities are verified per engine and version.

### Configuration and operations

- Back up active configuration before modification.
- Validate candidate configuration before applying it.
- Apply changes atomically where possible.
- Health-check after apply; roll back to the last known-good version on failure.
- Restrict service OS permissions and filesystem access.
- Do not run the management API or agent as root/Administrator unless a narrowly scoped privileged helper is justified and reviewed.

### Web application and data

- Use secure session cookies and CSRF protection for cookie-authenticated state changes.
- Apply input validation, output encoding, rate limits and security headers.
- Keep secrets out of source control, client-side bundles, logs and error responses.
- Encrypt network traffic; protect database backups and deployment secrets.
- Audit access to sensitive configuration and credential lifecycle events.

## Security acceptance tests before production

- Anonymous requests cannot create, list or modify proxy credentials or services.
- Tenant A cannot read or mutate Tenant B resources, including by guessing IDs.
- Revoked agent identities cannot reconnect or execute queued commands.
- Expired and replayed commands are rejected.
- Malformed configuration does not replace the last known-good configuration.
- A failed engine restart triggers a recoverable failure state and rollback path.
- Public proxy listeners reject clients without valid credentials and policy.
- Management endpoints are not reachable through public proxy listeners.
- Logs and error responses do not contain secrets.
- Rate and resource limits prevent unbounded command, login and connection floods.

## Open questions

- Which authentication provider and MFA policy will be used?
- Will agent identity use client certificates, short-lived tokens, or a layered approach?
- Which secret-management/KMS option is available on the selected VPS/provider?
- Which engines expose reliable per-user byte counters, and at what granularity?
- Which audit events require tamper-evident external storage?

These questions must be resolved before production deployment. This document is an initial threat model, not a completed penetration test or security certification.
