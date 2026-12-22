# Stage 2A — Standalone VPS ADM deployment architecture

## Objective

Deliver a genuinely self-contained SocksDeck VPS installation. An administrator must be able to obtain the release bundle, run `sudo bash install.sh` on a supported Linux VPS, complete a guided first-run setup, and reach a working local web administration panel without provisioning a second control-plane server.

This is the standalone operating mode. SocksDeck Cloud remains an optional higher-level control plane for managing multiple VPS and Windows nodes. Cloud must not be a runtime dependency of a standalone VPS.

## Product boundary

The standalone installation must manage the machine on which it is installed:

- Host inventory: CPU, memory, disks, network interfaces, uptime and load.
- Service administration: allowlisted service status/start/stop/restart with audit events.
- Network administration: listening ports, firewall status/rules, DNS and connectivity diagnostics.
- Proxy engines: install, validate, configure, start, stop, restart, upgrade and remove supported engines.
- Proxy objects: listeners/inbounds, protocols, transports, credentials, expiry, quotas, revocation and usage where the engine exposes reliable counters.
- Operations: configuration backup, validation before activation, rollback on failed activation, and structured logs.
- Access: local first-owner bootstrap, secure sessions, password hashing, CSRF protection, rate limits and recovery procedures.
- Compatibility: preserve the existing SocksDeck BAT workflows and never silently replace the legacy BAT.

The installer must not expose an unauthenticated proxy, open management ports broadly, disable an existing firewall, overwrite existing service configuration, or execute user-supplied shell text as an administrative action.

## Deployment topology

A standalone release consists of:

1. SocksDeck API and static web panel, published as a self-contained Linux binary.
2. PostgreSQL local instance for durable state and audit.
3. A local identity provider or first-party local authentication implementation. This is a release blocker: the current API requires external OIDC and cannot yet provide a guided local administrator login.
4. Caddy for HTTPS termination when a DNS name is supplied. A documented secure local-only bootstrap path is required when no domain is available; plain public HTTP is not acceptable.
5. A restricted SocksDeck service account for the API.
6. A separate privileged node-side executor/agent with a narrow allowlist. The web API must not run as root and must not gain arbitrary shell access.
7. Proxy engines installed independently from the API, each with version pinning, checksum/signature verification, health checks and configuration ownership boundaries.

PostgreSQL and the API run on the same VPS in standalone mode. The database must retain the existing role separation, forced tenant RLS, least-privilege runtime role and audit protections. Cloud mode may use an external managed PostgreSQL service.

## Installer contract

The primary entry point is:

```sh
sudo bash install.sh
```

The installer must:

- Detect supported Debian/Ubuntu releases and x86_64/ARM64 architecture; do not hard-code Ubuntu 24.04.
- Require root only after explaining the planned changes.
- Run read-only OS, architecture, memory, disk, port and dependency preflight first.
- Detect conflicting installations and existing listeners; never kill processes or overwrite files to make a port free.
- Offer explicit install, repair/update and uninstall paths.
- Generate secrets with a cryptographically secure random source and store them in root-owned files with restrictive permissions.
- Install PostgreSQL, database roles, schema migrations, local identity, API, service units and HTTPS ingress in a deterministic order.
- Create exactly one initial owner through a one-time bootstrap flow; do not ship default credentials.
- Validate database readiness, API health, panel assets, TLS and service status before reporting success.
- Record versions and checksums, preserve configuration/data on update, and support rollback.
- Be idempotent: rerunning must not duplicate users, credentials, services, firewall rules or database objects.
- Support non-interactive execution through documented flags and environment files, without logging secrets.

## Management safety model

Administrative operations are explicit typed actions, never arbitrary command strings. Each operation has:

- A fixed operation identifier and validated parameters.
- Server-side authorization and a policy check.
- A bounded timeout and output size.
- An audit record with actor, target, outcome and timestamp; secret values are redacted.
- A preflight and rollback strategy when configuration changes.
- An allowlisted executor implementation with narrowly scoped OS privileges.

The first local operations should be read-only inventory and service status. Mutating operations follow only after the executor, authorization, audit and rollback contracts pass integration tests.

## Proxy engine integration order

1. 3proxy: SOCKS5, HTTP proxy and HTTP CONNECT; validate authentication and traffic accounting.
2. Xray-core: VLESS, VMess, Trojan and Shadowsocks, with explicitly tested transports/security modes.
3. sing-box: additional supported protocols and routing capabilities.
4. WireGuard and OpenVPN as separate VPN service integrations.
5. Hysteria2 and TUIC only after engine-specific compatibility and client interoperability tests.

The panel must show only protocol/transport combinations that the installed engine version can actually configure and validate. No marketing-level protocol checklist is a substitute for end-to-end client tests.

## Delivery gates

### Gate A — Installable foundation
- One release bundle contains `install.sh`, API, local database setup, authentication bootstrap, systemd units, migrations, health checks and uninstall/repair tooling.
- Fresh-install tests cover supported Debian/Ubuntu versions and x64/ARM64.
- Reinstall, interrupted install, existing-port conflict, invalid domain, missing disk space and rollback tests pass.
- First owner can log in without a separately provisioned OIDC provider.

### Gate B — Real VPS administration
- Dashboard shows live host resources and service/port inventory.
- Allowlisted service actions work and are audited.
- No API process runs as root; no arbitrary shell endpoint exists.
- Restart/reboot persistence and recovery are tested.

### Gate C — First usable proxy
- 3proxy can be installed and managed through the panel.
- Authenticated SOCKS5 and HTTP CONNECT clients connect successfully from an external network.
- Credentials can be created, rotated and revoked.
- Invalid credentials are rejected; no open proxy is exposed.
- Config changes are validated, backed up and rolled back on failure.

### Gate D — Protocol expansion
- Xray and sing-box integrations pass engine-specific config validation and client interoperability tests.
- Expiry, quotas and usage are enforced only where reliable engine hooks exist.
- Cloud enrollment remains compatible and does not route proxy traffic through the control plane.

## Current blockers

The existing Stage 1 foundation is not yet a standalone ADM installer:

- The current API only enables its authenticated administration endpoints when external OIDC is configured.
- The current control-plane installer expects an already-published API bundle, a prepared environment file, a PostgreSQL CA certificate, provisioned database roles/schema and an externally registered OIDC client.
- The current panel manages tenants and node enrollment; it does not yet administer local proxy engines or proxy credentials.
- The existing agent does not yet provide the complete local privileged executor needed for VPS administration.

These are implementation gaps, not steps the VPS owner should have to perform manually in the final product.
