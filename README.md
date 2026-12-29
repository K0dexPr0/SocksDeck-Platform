# SocksDeck Platform

<p align="center">
  <strong>A unified proxy infrastructure and server-management platform.</strong><br />
  One control layer. Multiple proxy engines. Secure access at scale.
</p>

<p align="center">
  <strong>Project status:</strong> Active implementation · Stages 1W–2E integrated on main; standalone VPS ADM validation and remaining Stage 2A work ongoing · <strong>Deployment:</strong> Linux VPS + Windows nodes · <strong>Repository:</strong> Public
</p>

---

## Overview

**SocksDeck Platform** is the planned foundation for managing proxy infrastructure across standalone Linux servers and remotely connected Windows devices.

The project brings together two operating modes:

- **SocksDeck VPS** — a standalone server installation with proxy engines, an administrative CLI, diagnostics, certificates, firewall integration and service management.
- **SocksDeck Cloud** — a multi-user control plane for managing multiple VPS nodes, Windows agents, proxy services, credentials, devices and usage from a web dashboard.

The platform is designed around a strict separation between the **control plane** and the **data plane**. The control plane manages configuration and operations; proxy traffic should flow directly through the selected proxy node rather than being unnecessarily relayed through the central dashboard server.

The existing **SocksDeck BAT** remains a compatibility requirement. Its current workflows must be preserved while functionality is migrated behind a safer, testable architecture.

> **Development status:** The Stage 1 foundation and Stage 2A–2E implementation slices are integrated on `main`, including the signed remote-agent command channel, standalone local authentication, host-service administration, 3proxy, and Xray/sing-box foundations. The standalone VPS ADM still requires end-to-end validation and completion of its remaining installer, persistence, dashboard, proxy lifecycle, and recovery gates; the repository does not become production-ready until local platform test suites, PostgreSQL integration, clean VPS installation, update/rollback and external client interoperability tests pass. No stable VPS installer release is implied by a development branch. VMess, Trojan, Hysteria2, TUIC and advanced accounting remain subsequent stages.

## First usable VPS installation

The repository includes a local build and standalone installation path for the VPS ADM. Full installation is the default and includes all bundled proxy engines; the Lite profile defers Xray/sing-box. Hardware checks are advisory, but physical resource limits still apply. Start with [Quickstart — first functional SocksDeck VPS](docs/operations/quickstart-first-vps.md). You can build locally without GitHub Actions or publishing a release. The public `install-vps.sh` bootstrap is intended for stable GitHub Releases only; no stable release is currently published, and customer installation must wait for the release and signature gates. Use a clean disposable VPS for validation; do not treat a development-branch package as a production release.

## Engineering documentation

The Stage 0 architecture and security baseline is documented here:

- [System architecture](docs/architecture/system-overview.md)
- [Initial security threat model](docs/security/threat-model.md)
- [Stage 0 security review](docs/security/stage-0-security-review.md)
- [Architecture decision record 0001](docs/decisions/0001-platform-architecture.md)
- [SocksDeck BAT compatibility baseline](docs/compatibility/socksdeck-bat.md)
- [Legacy source review and reuse policy](docs/compatibility/legacy-source-review.md)
- [Development environment baseline](docs/operations/development-environment.md)
- [VPS deployment and recovery runbook (draft)](docs/operations/vps-deployment-recovery.md)
- [Security baseline acceptance (ADR 0002)](docs/decisions/0002-security-baseline-acceptance.md)
- [Stage 1 VPS core implementation plan](docs/operations/stage-1-vps-core-plan.md)
- [Stage 1U–1V agent and control-plane installation](docs/operations/stage-1v-control-plane-installation.md)
- [Stage 2E secure remote agent command channel](docs/architecture/stage-2e-secure-agent-command-channel.md)
- [ADM VPS self-update and rollback](docs/operations/adm-self-update.md)
- [Customer-safe signed release distribution (design proposal)](docs/architecture/customer-release-distribution.md)
- [Local release build and packaging without GitHub Actions](docs/operations/local-release-build.md)
- [Run SocksDeck validation locally on Windows and Linux](docs/operations/local-release-build.md#run-validation-locally)
- [Stage 1W signed node telemetry](docs/security/stage-1w-node-telemetry.md)
- [Stage 2A standalone VPS installation](docs/operations/stage-2a-standalone-installation.md)
- [Stage 2A standalone VPS ADM architecture](docs/architecture/stage-2a-standalone-vps-adm.md)
- [Stage 2A implementation plan](docs/operations/stage-2a-implementation-plan.md)
- [Stage 2A local authentication and session security](docs/security/stage-2a-local-auth-http.md)
- [Stage 2B host service administration](docs/operations/stage-2b-host-service-management.md)
- [Stage 2B privileged executor security](docs/security/stage-2b-host-service-management.md)
- [Stage 2C 3proxy SOCKS5 and HTTP CONNECT](docs/operations/stage-2c-3proxy-socks-http.md)
- [Stage 2C proxy credential security](docs/security/stage-2c-3proxy-socks-http.md)
- [Stage 2D Xray and sing-box protocols](docs/operations/stage-2d-xray-singbox-engines.md)
- [Stage 2D protocol security](docs/security/stage-2d-xray-singbox-engines.md)

These documents describe the intended design and review status; they do not imply that planned components are already implemented.

## Product goals

- Manage HTTP, HTTPS proxy (HTTP CONNECT over TLS), and SOCKS5 services.
- Integrate specialized protocol engines where appropriate, including Xray and sing-box.
- Support standalone VPS administration and centralized multi-node management.
- Register and manage Windows devices without requiring inbound ports on their local networks.
- Provide user credentials, access controls, expiration, revocation and usage visibility.
- Preserve useful capabilities from the existing SocksDeck BAT and the two legacy Kodex administration projects.
- Use safe installers, configuration backups, validation, rollback and regression tests.
- Prevent unauthenticated or open proxy access by default.

## Deployment modes

| Capability | SocksDeck VPS | SocksDeck Cloud |
|---|---|---|
| Standalone Linux proxy node | Yes | Managed node |
| Local administrative CLI | Yes | Node-side |
| Central web dashboard | Optional/local | Core interface |
| Multiple VPS nodes | Manual/independent | Centralized |
| Windows agent management | Future integration | Core capability |
| Multi-tenant users and roles | Local administration | Required |
| Central usage and audit views | Limited/local | Required |

## High-level architecture

```mermaid
flowchart TB
    U[Administrators and customers] --> UI[Web dashboard]
    CLI[Administrative CLI] --> API
    UI --> API[ASP.NET Core control API]
    API <--> DB[(PostgreSQL)]
    API <--> HUB[Agent communication gateway]
    HUB <-->|Outbound TLS connection| LA[Linux node agent]
    HUB <-->|Outbound TLS connection| WA[Windows agent]
    LA --> LP[Linux proxy engines]
    WA --> WP[Windows-managed services]
    LP --> T((Client traffic))
    WP --> T
```

### Control plane

Planned core technologies:

- **ASP.NET Core** — API, authentication, authorization and orchestration.
- **PostgreSQL** — persistent platform data and tenant-scoped records.
- **SignalR / secure WebSocket transport** — agent status and command communication where appropriate.
- **Caddy** — TLS termination and reverse proxy.
- **Responsive web dashboard** — administration, node status, credentials, devices, usage and audit views.

### Data plane

Proxy engines run on the nodes that handle client traffic. The central control plane should not become a mandatory traffic relay.

Candidate engine responsibilities:

| Engine | Intended responsibility |
|---|---|
| 3proxy or validated equivalent | HTTP proxy, HTTPS CONNECT and SOCKS5 |
| Xray | Supported VLESS, VMess, Trojan and other configured transports |
| sing-box | Supported proxy protocols and transports |
| OpenVPN | VPN service integration as a separate service |

Actual protocol availability depends on the selected engine, version, configuration and interoperability tests. The platform must not advertise a protocol as supported until its implementation and authentication path have passed integration tests.

**Terminology:** An HTTPS proxy generally means an HTTP proxy connection protected by TLS, including HTTP CONNECT. It is not synonymous with a VLESS or Trojan service that happens to use TLS.

## Management model

SocksDeck distinguishes the following objects. They are not interchangeable:

- **Tenant** — an isolated customer or organization boundary.
- **User** — a human identity with assigned roles and permissions.
- **Credential / token** — an access credential used by a client or service.
- **Device** — a registered installation or managed endpoint, such as a Windows agent.
- **Node** — a VPS or machine running one or more managed services.
- **Proxy service** — a configured listener or proxy instance on a node.
- **Connection / session** — an active client connection, where observable by the engine.
- **Usage record** — measured traffic attributed to a user, credential, service or time interval when the engine provides reliable accounting.

A credential is not a device, and a device is not an active connection. Usage attribution must be based on reliable engine telemetry or an explicitly documented accounting mechanism.

## Planned dashboard

The Cloud dashboard is expected to include:

- **Overview:** node health, service state, active connections and usage summaries.
- **Nodes:** VPS and Windows agent registration, connectivity and health.
- **Proxy services:** listeners, protocols, ports, status and configuration.
- **Users and tenants:** accounts, roles, isolation and access policies.
- **Credentials:** token creation, expiry, rotation, revocation and usage association.
- **Devices:** registration, last-seen status, authorization and revocation.
- **Analytics:** traffic and service metrics with clear attribution limits.
- **Security and audit:** administrative actions, authentication events and configuration changes.

## Security principles

Security is a baseline requirement, not a later enhancement.

1. **Default deny:** never expose an unauthenticated public proxy.
2. **Tenant isolation:** enforce tenant boundaries in server-side authorization and data access.
3. **Least privilege:** use role-based access control for administrators, operators and customers.
4. **Credential hygiene:** store secrets securely, support rotation and revocation, and never write credentials to logs.
5. **Secure agent channel:** Windows and Linux agents initiate authenticated outbound TLS connections. No inbound home-router port forwarding is required for agent control.
6. **No arbitrary remote shell:** dashboard operations must use explicit, validated actions rather than unrestricted command execution.
7. **Configuration safety:** validate changes, back up previous configurations and support rollback.
8. **Web protections:** secure cookies, CSRF protection where applicable, input validation, rate limits and session controls.
9. **Auditing:** record sensitive administrative actions without exposing secret values.
10. **Network boundaries:** separate management access from public proxy listeners and restrict listeners to intended interfaces.

## Legacy project integration

The platform will evaluate and selectively integrate capabilities from:

- [Kodex-DLC-ADM](https://github.com/K0dexPr0/Kodex-DLC-ADM)
- [kodexdev](https://github.com/K0dexPr0/kodexdev)

The goal is to retain useful administration features—not to copy defects or represent incomplete menu entries as working functionality.

Areas identified for engineering review include:

- Xray and sing-box detection, status and inbound inspection.
- VLESS link export and QR generation.
- Certificate issuance, installation and renewal.
- Firewall, port and process diagnostics.
- Logs, service restart and configuration validation.
- Interactive and non-interactive CLI workflows.

Known issues to address during migration include inconsistent module path resolution, installer download paths that do not match the repository layout, architecture assumptions in binary installation, incomplete menu actions, overlapping certificate implementations and the incorrect use of an interactive TUI as a systemd daemon.

**Compatibility rule:** The existing SocksDeck BAT must remain available during migration. Changes should be developed against a copy, with regression tests for existing workflows. Do not replace or silently break the current BAT.

Source reuse is subject to reviewing each upstream project's license and applicable third-party dependencies. No redistribution rights are assumed.

## Repository structure

The initial structure is planned as follows. Directories will be introduced as their corresponding components are implemented.

```text
SocksDeck-Platform/
├── README.md
├── LICENSE
├── docs/
│   ├── architecture/
│   ├── security/
│   ├── protocols/
│   ├── operations/
│   └── decisions/
├── src/
│   ├── control-plane/
│   │   ├── api/
│   │   ├── dashboard/
│   │   └── database/
│   ├── agents/
│   │   ├── linux/
│   │   └── windows/
│   ├── engines/
│   │   ├── http-proxy/
│   │   ├── socks5/
│   │   ├── xray/
│   │   └── sing-box/
│   ├── admin/
│   │   ├── certificates/
│   │   ├── firewall/
│   │   ├── monitoring/
│   │   └── diagnostics/
│   └── cli/
├── legacy/
│   └── socksdeck-bat/
├── installer/
├── deploy/
│   ├── caddy/
│   ├── systemd/
│   └── examples/
└── tests/
    ├── integration/
    ├── security/
    └── regression/
```

## Implementation roadmap

| Stage | Scope | Exit criteria |
|---|---|---|
| 0 — Foundation | Repository structure, architecture decisions, threat model and compatibility baseline | Documented design and reproducible development setup |
| 1 — VPS core | Linux service manager, CLI, diagnostics, secure configuration and backups | Reliable installation, status, restart and rollback tests |
| 2 — Proxy engines | HTTP/HTTPS CONNECT and SOCKS5 engine integration | Authenticated protocol tests and isolation checks |
| 3 — Local management | Local API or panel, users and credentials | Secure local administration and lifecycle management |
| 4 — Cloud control plane | API, database, dashboard, tenants, RBAC and node registry | Multi-tenant authorization and audit tests |
| 5 — Windows integration | Outbound agent, device registration and BAT compatibility bridge | Remote management without inbound home-network ports |
| 6 — Commercial readiness | Metering, quotas, operational hardening, monitoring and deployment automation | Security review, load tests, recovery tests and documented support boundaries |

Stages may overlap in design, but production exposure must be gated by the relevant security and integration tests.

## Initial deployment targets

- Ubuntu 24.04 LTS as the initial Linux target.
- Linux x86-64 first; ARM64 after installer and engine validation.
- Windows agent for managed Windows devices.
- Caddy for HTTPS ingress.
- PostgreSQL for persistent control-plane data.

A small VPS with 1 GB RAM may be suitable for a lightweight proxy node, but it should not be assumed to have sufficient capacity for the complete commercial control plane, database and several proxy engines. Capacity must be measured before choosing a combined deployment.

The existing domain's DNS and nameserver configuration must not be changed as part of initial setup. Cloud access should be introduced through a specifically configured subdomain and DNS records after inspecting the current DNS provider configuration.

## Development standards

- Prefer small, reviewable changes over monolithic installers.
- Make installation and upgrade operations idempotent.
- Detect operating system and CPU architecture before downloading binaries.
- Verify release checksums and signatures where available.
- Back up existing service configuration before modifying it.
- Validate generated configuration before applying it.
- Keep secrets out of source control, logs and diagnostic output.
- Test failure paths, rollback and offline-agent behavior.
- Document whether each feature is implemented, experimental or planned.
- Preserve legacy behavior until a tested replacement is available.

## License

**License: not yet selected.**

The project license will be chosen after reviewing the licensing terms of the legacy projects and all planned dependencies. Until then, the repository is publicly readable but the project remains all rights reserved by their respective owners; public visibility does not grant permission to redistribute the code or bundled components.


## Install SocksDeck on a new VPS

> **Distribution status:** the source repository is public, so the VPS bootstrap can retrieve public GitHub Releases without GitHub CLI or credentials. However, no stable release is currently published. Public source visibility does not make a development branch an installable release. Before external beta onboarding, publish a tested stable release and add an independently verifiable publisher signature; the SHA-256 manifest currently detects corruption but is not a publisher signature.

> **Release gate:** Run this procedure only after the bootstrap has been merged into `main`, a stable `vX.Y.Z` GitHub Release has been published, and the clean-install checks have passed. The installer consumes stable releases only; it does not install from a development branch. The commands below deliberately fetch the bootstrap from `main`, not from this feature branch.

Bootstrap source: [`install-vps.sh`](install-vps.sh).

### What the installer deploys

The standalone VPS installation provisions the SocksDeck API and web panel, PostgreSQL, Caddy HTTPS ingress, 3proxy (SOCKS5 and HTTP CONNECT), Xray-core and sing-box, local authentication, the host/proxy management services, and the ADM updater/menu. It supports Debian 12/13 and Ubuntu 22.04/24.04/26.04 on x86_64 and ARM64 **as installer candidates**; each OS/architecture combination remains subject to release validation. It requires systemd, at least 2 available CPU cores, 2 GB available RAM and 10 GB available root-disk space. The installer refuses to overwrite detected existing SocksDeck, PostgreSQL, Caddy, or 3proxy installations and does not change firewall rules.

### 1. Prepare the VPS

1. Create a fresh Debian/Ubuntu VPS and take a provider snapshot.
2. Point a dedicated DNS name (for example, `panel.example.com`) to the VPS public IP. Do not change your domain's nameservers.
3. Confirm TCP ports 80 and 443 are reachable for HTTPS certificate issuance. The installer also checks its application/proxy ports before making changes.
4. Connect over SSH using a non-root sudo-capable account.
5. Ensure `curl`, `python3`, `tar`, `sha256sum`, `awk`, `uname` and `sudo` are available. No GitHub account, GitHub CLI or access token is required.

### 2. Download and run the verified installer

Replace the example domain with the DNS name configured for your VPS. First run the non-destructive preflight:

```bash
curl --fail --silent --show-error --location https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install-vps.sh -o /tmp/socksdeck-install-vps.sh && bash /tmp/socksdeck-install-vps.sh --domain panel.example.com --dry-run
```

If the preflight output is correct, run the installation:

```bash
bash /tmp/socksdeck-install-vps.sh --domain panel.example.com
```

For a single copy/paste invocation, the bootstrap can also be downloaded and run directly:

```bash
curl --fail --silent --show-error --location https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install-vps.sh -o /tmp/socksdeck-install-vps.sh && bash /tmp/socksdeck-install-vps.sh --domain panel.example.com
```

The bootstrap requires `curl`, `openssl`, `python3`, `tar`, `sha256sum`, `awk`, `uname` and `sudo`. It runs as your normal user, validates stable-release metadata and asset URLs, verifies the Ed25519 signature of `SHA256SUMS.txt` against a pinned public-key fingerprint, then verifies the package hash. It rejects traversal paths, links, special files, duplicate entries and archives exceeding the 1 GiB compressed-download and 2 GiB uncompressed-expansion limits before extracting to a private temporary directory and invoking the installer with `sudo`. The archive checks run in trusted bootstrap/updater code; no executable from the downloaded archive is run during validation. It automatically selects the x64 or ARM64 package. **The production key fingerprint is not yet pinned in this development branch**, so both bootstrap and updater intentionally fail closed until the maintainer supplies the public key and fingerprint. No stable release is published. The installer checks prerequisites and stops on detected conflicts rather than overwriting an existing server setup.

### 3. Open the panel and administer the VPS

When installation reports success:

- Open `https://panel.example.com` (replace with your actual hostname).
- Complete the first local administrator setup shown by the panel.
- Open the interactive VPS administration menu with:

  ```bash
  sudo socksdeck-adm
  ```

- Run the standalone updater directly with:

  ```bash
  sudo socksdeck-update
  ```

The ADM menu provides service status, panel/API update, logs and restart. The updater downloads stable releases only, verifies SHA-256, backs up the application and PostgreSQL, applies forward migrations, replaces API and panel assets together, and checks readiness before completing. See [ADM update and rollback](docs/operations/adm-self-update.md).

### Important deployment boundaries

- This procedure installs **one standalone VPS**. It does not configure your other VPSs or Windows devices; remote node enrollment and multi-node management are separate follow-up operations.
- The initial installation does not change firewall rules. Review the provider firewall and host firewall before exposing any proxy listener. Never expose an unauthenticated proxy.
- The control-plane package and release must exist before this command can install anything. A draft PR or branch build is not an installable stable release.
- Do not run the installer on a VPS containing production services until its inventory, backup, firewall plan and recovery access have been reviewed.
- The repository is public, but a stable release with the correct control-plane asset and SHA-256 manifest must exist before the bootstrap can install anything.

## Standalone Installer (Local)

The repository also ships a standalone installer under `deploy/installer/linux/install-standalone.sh` for local development and validation. It works from the source tree without requiring a GitHub Release and supports the new i18n, preview and uninstall features.

### Prerequisites

- A Linux VPS (Debian 12/13 or Ubuntu 22.04/24.04/26.04) with systemd.
- A public DNS name whose A/AAAA record points to the VPS public IP. This domain is required because the installer uses Caddy to issue an HTTPS certificate.

### Quick start

```bash
sudo bash deploy/installer/linux/install-standalone.sh --domain panel.tu-dominio.com
```

### Options

| Option | Description |
|---|---|
| `--domain FQDN` | Public DNS name for the HTTPS panel (required). Example: `panel.tu-dominio.com`. Must resolve to the VPS public IP via A/AAAA records. |
| `--profile full\|lite` | Full install all proxy engines; Lite defers Xray/sing-box. |
| `--dry-run` | Validate platform, resources and ports without changing the VPS. |
| `--preview` / `--ephemeral` | Temporary test mode (implies `--dry-run`). HUD marks simulation; no permanent files. `SOCKSDECK_PREVIEW=1` and all system‑changing actions are blocked with a localized note. |
| `--lang es\|en\|pt` | UI language. Resolution priority: `--lang` > `SOCKSDECK_LANG` > `/etc/socksdeck/lang` > prompt > `es`. Persisted on successful install. |
| `--uninstall` | Cleanly remove everything SocksDeck installed (stops/disables systemd units, removes binaries, configs, cronjobs, users, database, Caddy with `caddy validate`+rollback, reports removed/failed, log at `/var/log/socksdeck-uninstall.log`). Confirmation word is language‑specific: `BORRAR`/`DELETE`/`APAGAR`. |
| `--adm-key KEY` | ADM license key. Format: `ADM-XXXX-XXXX-XXXX` where each `X` is `A-Z` or `0-9` (this is a **format**, not a literal key). Optional; generate a real key with `bash licencia/new-key.sh`. Activates against the license office before install. |
| `--api URL` | License office API base URL (default `https://api.socksdeck-jdlc.online/v1`). |
| `--help` | Show help. |

### License keys (KEYS)

Keys are stored in the license office SQLite database (`licencia/server/db.sqlite`, table `keys`). Generate a new key from the repository root on the license office host:

```bash
bash licencia/new-key.sh --plan full --slots 1 --expires 2027-12-31
```

Example output (generated randomly on each run; do not reuse this example):

```text
ADM-A1B2-C3D4-E5F6
```

Then pass the real key to the installer:

```bash
sudo bash deploy/installer/linux/install-standalone.sh \
  --profile full --domain socksdeck-jdlc.online \
  --adm-key <TU-KEY> --api https://api.socksdeck-jdlc.online/v1
```

`--adm-key` is optional if you do not need license activation. If you need to revoke a key manually, run:

```bash
sqlite3 licencia/server/db.sqlite "UPDATE keys SET revoked=1 WHERE key='<TU-KEY>';"
```

### What it deploys

- SocksDeck API and web panel, PostgreSQL (loopback only), Caddy HTTPS ingress, 3proxy (SOCKS5/HTTP CONNECT), Xray and sing-box (profile-dependent), local authentication, host/proxy management services, and the ADM menu.
- Resource checks are advisory; low-resource VPS may use the `lite` profile.

### After installation

- Open `https://<your-domain>` (replace with the domain you passed).
- Administer the VPS:

  ```bash
  sudo socksdeck-adm
  ```

- Control automatic ADM menu launch for interactive root SSH logins:

  ```bash
  sudo socksdeck-ssh-menu status
  sudo socksdeck-ssh-menu disable  # restore a normal shell on next login
  sudo socksdeck-ssh-menu enable   # show ADM automatically again
  ```

  The automatic menu does not affect non-interactive SSH commands, SCP, SFTP,
  RSYNC, local consoles or non-root users. See
  [Automatic SSH ADM menu](docs/operations/automatic-ssh-adm-menu.md).

- Update the installer:

  ```bash
  sudo socksdeck-update
  ```

- Explore the menu in preview mode:

  ```bash
  sudo socksdeck-adm --preview
  ```

- Switch language on the fly:

  ```bash
  SOCKSDECK_LANG=en sudo socksdeck-adm
  ```
