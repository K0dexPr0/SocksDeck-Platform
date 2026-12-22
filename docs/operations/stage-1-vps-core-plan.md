# Stage 1 — VPS core and installable management foundation

- **Status:** Authorized; implementation in progress
- **Date:** 2026-12-22
- **Target OS:** Ubuntu 24.04 LTS, x86-64 initially
- **Product goal:** Installable VPS Administration Manager with remotely accessible web panel

## Objective

Build SocksDeck as a real VPS administration product—not merely a local CLI or localhost API. The intended installation runs on a management VPS and provides a web panel to administer that VPS and, as multi-node capabilities are implemented, additional VPS nodes and Windows devices.

The first development slices are deliberately read-only/local so the foundations can be validated safely. This is a sequencing decision, not a restriction on the final product. Installation and configuration of the contracted VPS is a planned milestone after installer, security, capacity and recovery checks pass.

## Deployment model

1. **Management VPS:** hosts the control API, web dashboard, persistent database, HTTPS ingress and management services.
2. **Managed Linux VPS:** runs an authenticated SocksDeck agent and assigned proxy engines. A node may also host the management plane in a small standalone deployment.
3. **Managed Windows device:** runs an outbound-only agent; the existing BAT remains supported during migration.
4. **Proxy data plane:** HTTP proxy, HTTPS proxy/HTTP CONNECT, SOCKS5 and additional validated protocols run on the selected node. Customer traffic does not have to transit the central control plane.

## Stage 1A — Read-only CLI foundation

- Maintain the existing .NET 10 solution and stable CLI command contract.
- help, version and doctor remain safe and read-only.
- Diagnostics never print secrets or execute arbitrary input.
- CI builds and tests on Linux and Windows.

## Stage 1B — Local control API prototype

- Add ASP.NET Core API to the existing solution.
- Expose a minimal liveness endpoint.
- Bind explicitly to 127.0.0.1:5080 during local development.
- Keep this API free of production claims: no public authentication, tenant management, agent enrollment, proxy provisioning or customer traffic yet.
- Document how the local prototype transitions into the installed service.

The loopback binding is temporary for development. The eventual installed product must provide remote HTTPS dashboard/API access through a hardened reverse proxy and authenticated sessions.

## Stage 1C — VPS host inventory and local state

- [x] Define versioned local application configuration and schema validation before introducing persistent state.
- [x] Add atomic writes, restrictive permissions and migration/backup tests for local state.
- [x] Add a read-only host inventory API for hostname, OS/distribution, architecture, logical CPU count, memory, ready disks, network-interface metadata and running systemd services when available.
- [x] Inspect systemd using a fixed executable and fixed argument list; no shell or user-supplied command input.
- [x] Exclude IP/MAC addresses, environment values, credentials, private keys and service environment data.
- [x] Bound systemd inspection to a three-second timeout and 500 returned services.
- [x] Add Linux/Windows CI coverage for inventory invariants.
- [ ] Run the collector against the contracted Ubuntu VPS after the remote access and approval procedure is ready; no VPS changes are required for this read-only check.

## Stage 1D — Safe local service operations

After a dedicated security review:

- [x] Define a typed allowlist of service identifiers and fixed operation contracts; the executor remains disabled.
- [x] Reject arbitrary service names, executable paths, argument lists and command execution from untrusted input.
- Preflight checks and engine-specific configuration validation.
- Protected backup before change; health check after change; rollback on failure.
- Audit log for every privileged operation.
- Least-privilege service account and narrowly scoped privileged helper, if required.

## Stage 1E — Installer and system service

After local behavior and security tests pass:

- Create a versioned, idempotent Ubuntu 24.04 installer and uninstaller.
- Create dedicated service accounts and restrictive file permissions.
- Install and manage SocksDeck through systemd.
- Define safe upgrade, backup, restore and rollback paths.
- Verify package/download integrity and architecture before installation.
- Do not silently change existing SSH, firewall, DNS, Caddy or unrelated VPS services.
- Produce an explicit preflight report and require approval before applying host changes.

## Stage 1F — Web management access

- Evolve the API into an authenticated management service.
- Add a responsive web dashboard for the installed VPS.
- Provide secure HTTPS ingress and session protections.
- Start with host health, service inventory and audited local operations.
- Keep public proxy listeners closed until a separately reviewed proxy-service stage.
- Do not claim multi-tenant or multi-node management until those controls exist and pass tests.

## Boundaries for the current local development slice

- No production deployment or mutation of the contracted VPS from the current prototype branch.
- No public API/dashboard listener in the local prototype.
- No public proxy listener or open proxy.
- No firewall, DNS, nameserver or TLS certificate changes in this development slice.
- No proxy engine installation in this development slice.
- No arbitrary shell or remote command execution.
- No customer billing or payment processing.
- No reuse of unlicensed legacy source code.

These are boundaries for the current slice, not permanent exclusions from the SocksDeck product roadmap.

## Acceptance criteria

- [ ] .NET solution builds from a clean checkout with the pinned SDK.
- [ ] Automated tests pass on Linux and Windows.
- [ ] CLI commands match documented contracts and remain read-only.
- [ ] API prototype binds only to loopback during local development.
- [ ] Host inventory is read-only and redacts secrets.
- [ ] Privileged operations use typed allowlists, backups, validation, rollback and audit.
- [ ] Installer is repeatable, integrity-checked and tested on disposable Ubuntu 24.04.
- [ ] Service recovery and upgrade paths are tested before installation on the contracted VPS.
- [ ] Remote panel requires authenticated HTTPS access and passes web security tests.
- [ ] Documentation distinguishes implemented behavior from planned behavior.

## Deployment gate for the contracted VPS

The contracted VPS is a real target for SocksDeck installation, not an excluded environment. Before installation, produce a preflight report covering OS, architecture, CPU, memory, disk, existing services, ports, firewall, DNS assumptions, backup and recovery. Review resource fit for control-plane and proxy workloads. Then present the exact changes and rollback plan for approval. Do not change unrelated services or DNS/nameserver settings.

## Rollback

Repository prototypes can be reverted without host impact. Once an installer exists, rollback must restore the prior service/configuration state and must never remove unrelated VPS data or services.
