# SocksDeck Standalone VPS Installation

## Resource handling

- Full installation is the default and includes all bundled proxy engines.
- RAM, CPU and free disk are inspected and reported as recommendations; these figures do not block installation.
- Lite recommendations: 480 MiB total RAM, 256 MiB currently available RAM, 1 CPU and 7 GiB free root disk.
- Full recommendations: 2 GiB total RAM, 2 GiB currently available RAM, 2 CPUs and 10 GiB free root disk.
- Agent recommendations: 512 MiB total and available RAM, 1 CPU and 2 GiB free root disk.
- Hardware limits remain physical: low-memory VPS instances may trigger OOM kills, and low-disk systems may run out of space. A successful preflight is not a capacity or stability guarantee.

## Current installer scope

The standalone installer creates a self-hosted SocksDeck control panel on one Debian or Ubuntu VPS. It does not require a second control-plane server or an external OIDC provider.

Supported release candidates:

- Debian 12 or 13
- Ubuntu 22.04 or 24.04
- x86_64 or ARM64
- systemd
- No hard blocking RAM, CPU or disk quota; the preflight reports observed values against the advisory thresholds above.

The installer is intentionally not advertised as supporting Rocky Linux, Alpine, containers, non-systemd hosts or unvalidated releases.

## Before installation

1. Point a DNS A record for the panel hostname to the VPS public IPv4 address. If using IPv6, configure the AAAA record correctly as well.
2. Allow inbound TCP 80 and 443 in the VPS provider firewall and the host firewall. SocksDeck does not change firewall rules.
3. Download and extract the matching `SocksDeck-ControlPlane-linux-x64` or `linux-arm64` release bundle.
4. Run the installer from the extracted bundle root, where `SocksDeck.Api`, `wwwroot`, `install.sh`, `database/` and `deploy/` are present.

The installer performs a read-only resource and port preflight. Full checks TCP 80, 443, 5080, 5432, 1080, 3128, 8443 and 8388, plus UDP 8388. It refuses to continue if required ports are occupied or if PostgreSQL, Caddy, 3proxy or SocksDeck is already installed. It does not kill processes or overwrite an existing installation.

## Install

First inspect the plan without changing the server:

```bash
sudo bash ./install.sh --profile full --domain panel.example.com --dry-run
```

Then install:

```bash
sudo bash ./install.sh --profile lite --domain panel.example.com
```

The installer:

- Installs PostgreSQL and Caddy from maintained package repositories.
- Creates a dedicated SocksDeck database and separate API/runtime/migration/authenticator roles.
- Generates a local PostgreSQL certificate authority and a server certificate with localhost SANs.
- Configures PostgreSQL to listen only on loopback and requires TLS/SCRAM for the SocksDeck API login.
- Applies ordered database migrations 001–015.
- Generates a random database credential and stores it in a root-owned environment file readable only by the dedicated API service group.
- Creates persistent ASP.NET Data Protection keys so local browser sessions survive API restarts.
- Installs the API and web panel under a non-login service account.
- Configures Caddy as the HTTPS reverse proxy for the supplied domain.
- Starts the API and Caddy services and checks API readiness.
- Installs 3proxy for SOCKS5 and HTTP CONNECT. Full installs Xray and sing-box. Resource recommendations do not block installation; actual runtime capacity depends on available RAM, CPU and disk.

The installer does not create a default administrator password. It does not modify host firewall rules, SSH configuration, DNS records, existing active PostgreSQL services or unrelated services.

## First administrator

After installation, open:

```
https://panel.example.com
```

The first-run page prompts you to create the installation's owner account and tenant. Use a unique password of at least 12 characters. The bootstrap operation is one-time and is protected against concurrent attempts.

The browser session uses an HttpOnly, Secure, SameSite=Strict cookie. Mutating authenticated requests require an antiforgery token. OIDC remains available as an optional authentication mode for a later Cloud configuration.

## Installed services and data

- API and panel: `socksdeck-api.service`
- Reverse proxy and HTTPS: `caddy.service`
- PostgreSQL: distribution-managed PostgreSQL service
- API binary: `/opt/socksdeck-control-plane`
- API environment and PostgreSQL CA: `/etc/socksdeck`
- Persistent cookie/Data Protection keys: `/var/lib/socksdeck-api/keys`
- PostgreSQL database: `socksdeck`

The PostgreSQL API login is restricted to loopback TLS. The API itself binds to `127.0.0.1:5080`; Caddy is the public HTTPS entry point.

## Uninstall and data retention

The existing control-plane uninstaller removes the API service and binaries. Its default behavior preserves configuration and persistent session keys. The explicit `--purge` option deletes those application secrets and keys.

PostgreSQL, the SocksDeck database, Caddy, certificates and DNS are not automatically removed by the control-plane uninstaller. This is deliberate to prevent accidental data loss; database destruction must be an explicit separate operation.

## Functional scope of the current standalone installer

The current standalone installer is intended to provision the first usable single-VPS ADM: local owner authentication, the web panel, PostgreSQL, host-service administration through the restricted privileged executor, 3proxy SOCKS5/HTTP CONNECT account management, and optional Xray/sing-box engine setup in Full profile. Lite defers these engines and uses a lower advisory resource profile (480 MiB total RAM, 256 MiB available RAM and 7 GiB free disk); this is not a guarantee that every 512 MB VPS can run it reliably. These functions still require a clean-install rehearsal and end-to-end functional validation before production use. The standalone installation does not by itself certify remote multi-VPS management, Windows agent interoperability, commercial multi-tenancy, usage accounting or every advertised protocol. Follow the [first-VPS quickstart](quickstart-first-vps.md) and use a disposable VPS for beta testing.
