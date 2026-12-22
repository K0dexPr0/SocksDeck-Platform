# Stage 2A — Standalone VPS implementation plan

**Status:** Planning baseline derived from the current `main` branch. This document is an execution plan, not a claim that the standalone VPS ADM is implemented or production-ready.

## Verified starting point

The current repository contains:

- A .NET 10 ASP.NET Core API and static web panel, published as self-contained Linux bundles.
- PostgreSQL persistence, tenant membership resolution, forced tenant row-level security, and audited node lifecycle operations.
- OIDC bearer authentication. The API does not yet provide local username/password authentication or a first-owner setup flow.
- Linux and Windows node-agent installation workflows and a Linux control-plane service installer.
- A Linux control-plane installer that expects an externally prepared environment file, PostgreSQL CA certificate, provisioned database/schema/roles, and OIDC client. It enables but does not start the API service.
- Agent enrollment and heartbeat foundations. The current agent workflow is not yet a complete local privileged VPS executor.
- No verified end-to-end VPS proxy-engine management surface in the API/panel.

The existing control-plane installer is not the standalone VPS ADM installer. Do not relabel it or expose it as such.

## Product boundary

Stage 2A delivers a single-machine SocksDeck VPS product that can be installed and administered without a separately provisioned Cloud control plane or external OIDC provider. Cloud remains an optional management layer for multiple VPS and Windows nodes.

The standalone VPS must administer its own host and proxy services. Proxy data-plane traffic remains on the VPS; it must not be routed through the Cloud control plane.

## Work packages and exit criteria

### 2A.1 — Installer platform contract

Implement a new standalone entry point, `install.sh`, separate from the existing control-plane installer.

- Detect Debian/Ubuntu family, release, init system, architecture and required capabilities before mutation.
- Support validated Debian/Ubuntu LTS/current stable releases on x86_64 and ARM64; maintain an explicit tested matrix rather than assuming Ubuntu 24.04.
- Run read-only preflight for memory, disk, ports, existing services, firewall state and package manager availability.
- Refuse unsupported systems and conflicting installations with actionable diagnostics.
- Never kill processes, overwrite existing configuration, disable a firewall or change DNS automatically.
- Provide explicit install, repair/update and uninstall modes; default uninstall preserves user data.
- Provide dry-run mode and deterministic, idempotent execution.

**Tests:** mocked OS/release/architecture matrix; unsupported OS; occupied ports; low disk; absent systemd; pre-existing installation; interrupted install; dry-run non-mutation; repeat install; uninstall preserve/purge behavior.

### 2A.2 — Local identity and bootstrap

Replace the external-OIDC dependency for standalone mode with first-party local authentication while keeping Cloud OIDC support intact.

- One-time owner bootstrap; no shipped/default password.
- Password hashing using a maintained, memory-hard password hashing implementation.
- Secure, HTTP-only, SameSite cookies; CSRF protection for state-changing browser requests.
- Login throttling, generic authentication errors, session rotation and logout/revocation.
- Recovery procedure that requires local host access and produces auditable events.
- Explicit separation between standalone local roles and Cloud tenant roles.

**Tests:** bootstrap can run only once; password never stored or logged in plaintext; brute-force throttling; session fixation; CSRF rejection; cookie flags; logout invalidation; recovery authorization; Cloud OIDC regression.

### 2A.3 — Local persistence

- Provision a local PostgreSQL instance and dedicated database/migration/runtime roles.
- Reuse tenant isolation and forced RLS where applicable; define a single-host standalone tenant boundary explicitly.
- Run versioned migrations as a dedicated migration identity, never as the API runtime role.
- Configure local backups, restore verification, retention and disk-space safeguards.
- Keep database credentials root-owned and inaccessible to the web process except through its restricted service group.

**Tests:** fresh database, migration ordering, interrupted migration recovery, least-privilege runtime role, RLS negative tests, backup/restore, disk-full behavior.

### 2A.4 — Privileged host executor

- Run the API as an unprivileged dedicated service account.
- Introduce a separate node-side executor with a narrow, typed operation allowlist.
- Initial operations: read-only host inventory, service inventory, listening-port inventory and firewall status.
- Mutations must be explicit operations with validated parameters, bounded time/output, authorization, audit, preflight and rollback.
- No arbitrary shell endpoint, command interpolation, user-supplied executable path or unrestricted root API.

**Tests:** API identity is non-root; unauthorized operation denied; malformed parameters rejected; command injection payloads rejected; output/time bounds; audit redaction; executor unavailable behavior; privilege-boundary tests.

### 2A.5 — Local panel and host administration

- First-run owner setup and login.
- Host CPU, memory, disk, network and uptime views with collection timestamps.
- Service status and allowlisted lifecycle actions.
- Listening ports, firewall state and connectivity diagnostics.
- Clear distinction between observed, unavailable and stale metrics.
- Responsive dashboard served locally by the API; no public management listener by default.

**Tests:** authenticated route coverage, anonymous denial, stale telemetry, service action audit, CSP/security headers, local-only bootstrap access.

### 2A.6 — Proxy engine lifecycle

Integrate one engine at a time behind a typed engine adapter. Start with 3proxy for authenticated SOCKS5, HTTP proxy and HTTP CONNECT.

- Pin supported engine versions and verify release checksums/signatures.
- Install into a platform-owned path; do not overwrite unmanaged engine configuration.
- Generate configuration from validated typed models.
- Validate configuration before activation; backup and rollback on failed activation.
- Keep proxy listeners separate from management ingress.
- Require authentication by default; never create an open proxy.
- Attribute usage only when reliable engine counters are available.

**Tests:** config validation, service start/stop/restart, authenticated external SOCKS5 and HTTP CONNECT clients, invalid credential rejection, listener exposure, traffic counters, rotation/revocation, rollback, upgrade and uninstall.

Xray, sing-box, WireGuard, OpenVPN, Hysteria2 and TUIC are later integrations. A protocol is not marked supported until configuration validation and client interoperability tests pass.

### 2A.7 — Compatibility and release

- Preserve the existing SocksDeck BAT unchanged as a compatibility surface.
- Do not silently replace the BAT or alter its existing workflows.
- Build a compatibility bridge only through documented, versioned interfaces.
- Publish checksummed release bundles for each supported OS/architecture.
- Provide upgrade, rollback, backup/restore and recovery documentation.

**Tests:** BAT file hash/baseline checks, regression fixtures for existing workflows, release artifact verification, clean install matrix, upgrade-from-previous-release, rollback and restore drills.

## Implementation order

1. 2A.1 installer preflight and platform matrix.
2. 2A.2 local identity/bootstrap design and security tests.
3. 2A.3 local database provisioning and migration lifecycle.
4. 2A.4 privileged executor and read-only inventory.
5. 2A.5 local panel authentication and host administration.
6. 2A.6 3proxy integration and external client tests.
7. 2A.7 compatibility, release packaging and recovery validation.

Work may be parallelized only where contracts are stable. Do not expose public management or proxy listeners until the corresponding authentication, authorization, isolation and integration gates pass.

## Explicit non-goals for this slice

- No production deployment to the user's contracted VPS.
- No DNS or nameserver changes.
- No billing/payment processing.
- No claim of support for untested protocols or operating-system releases.
- No modification of the existing SocksDeck BAT.
- No assumption that the current Cloud control-plane installer is a standalone VPS product.

## Definition of done

Stage 2A is complete only when a clean supported VPS can be installed through the standalone installer, bootstrapped locally without external OIDC, securely administered through its panel, and run at least one authenticated proxy engine with validated configuration, backup/rollback, external client interoperability and a passing cross-platform installer test matrix.
