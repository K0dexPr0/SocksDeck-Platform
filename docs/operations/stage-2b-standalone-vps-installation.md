# Stage 2B — Standalone VPS installation

## Scope

The standalone installer turns a matching SocksDeck Control Plane release bundle into a local VPS ADM foundation. It installs the API and web panel, a dedicated local PostgreSQL database, local first-owner authentication, and Caddy HTTPS ingress.

The first 3proxy engine is now included: authenticated SOCKS5 and HTTP CONNECT listeners are created from the panel, with daily quota and expiry controls. Xray-core, sing-box, traffic analytics, and advanced protocol features remain subsequent stages.

## Supported platforms

- Debian 12 and 13
- Ubuntu 22.04 and 24.04
- x86_64 and aarch64
- systemd-based VPS with at least 2 GiB available memory, 2 logical CPUs, and 10 GiB available disk

The installer uses the release bundle's self-contained API binary. It does not require a separately installed .NET runtime.

## Install

Extract the matching Linux architecture release bundle, then run from its root:

```sh
sudo bash install.sh --domain panel.example.com
```

The installer asks for confirmation unless `--yes` is supplied. To inspect platform, resource, port, and bundle checks without changing the machine:

```sh
bash install.sh --domain panel.example.com --dry-run
```

The domain must be a DNS hostname, not a URL or bare IP. Point its A/AAAA records at the VPS before relying on Caddy's automatic HTTPS certificate issuance.

## What the installer changes

1. Verifies the OS release, architecture, systemd, resources, and TCP ports 80, 443, 5080, and 5432.
2. Installs PostgreSQL, Caddy, OpenSSL, and required system packages using APT.
3. Creates a private CA and a PostgreSQL server certificate with loopback IP SAN; the API connects to PostgreSQL using `SSL Mode=VerifyFull`.
4. Adds narrowly scoped PostgreSQL roles and a dedicated `socksdeck` database.
5. Applies migrations 001–010 as `socksdeck_migrator`, not as the API runtime login.
6. Creates the non-login `socksdeck-api` service account, installs the API and static panel, and writes a generated database secret to a root-owned environment file readable only by the service group.
7. Installs the isolated Hostd broker, creates its dedicated Unix-socket group, and grants socket access only to the API service account.
8. Configures Caddy to reverse-proxy the chosen hostname to `127.0.0.1:5080`.
9. Enables Hostd, the API, and Caddy, then waits for the broker socket and API readiness endpoint.

## Network exposure

The API binds only to loopback. PostgreSQL is used only over loopback and its runtime login is required to use TLS. The installer does not open ports or disable an existing firewall.

Allow inbound TCP 80 and 443 in the VPS provider firewall and the host firewall if enabled. Do **not** expose TCP 5080 or 5432 publicly. DNS and provider firewall configuration remain operator responsibilities.

## First administrator

After installation, open `https://panel.example.com`. The first-run screen creates the local owner and the first tenant. The bootstrap operation is one-time and transactionally serialized; no default username, password, or backdoor is created.

Use a unique password of at least 12 characters. After bootstrap, the login form uses local password authentication and a Secure, HttpOnly, SameSite=Strict session cookie with CSRF protection.

## Safety and recovery

- The installer refuses existing SocksDeck paths, service accounts, PostgreSQL roles, or a database with the same name rather than overwriting an unverified installation.
- It does not terminate processes, change firewall rules, change DNS, or disable system security controls.
- Existing Caddy configuration is backed up before the SocksDeck import is appended.
- PostgreSQL CA private material is kept under root-only permissions; the API receives only the public CA certificate.
- The database password is generated during installation and is not printed to the terminal.
- If installation stops part-way through, inspect the reported error and system logs before retrying. Do not delete PostgreSQL data or configuration as a generic recovery step.

## Current limitations

This stage installs the standalone control-plane and local authentication foundation. It does not yet provide:
- privileged host administration, package updates, firewall or systemd lifecycle operations from the panel;
- proxy listeners or client credentials;
- SOCKS5 or HTTP CONNECT service validation;
- Xray-core or sing-box configuration and lifecycle management;
- automated certificate renewal for proxy listeners;
- Cloud multi-node orchestration or the mobile application.

These capabilities are not marked as supported until their implementation and integration tests pass.
