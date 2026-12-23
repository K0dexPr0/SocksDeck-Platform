# Stage 2C — 3proxy SOCKS5 and HTTP CONNECT

## Delivered scope

The standalone VPS installer now provisions a first usable authenticated proxy engine:

- 3proxy from its signed upstream APT repository, current channel, version 1.0.6 or newer.
- SOCKS5 TCP listener on port 1080.
- HTTP proxy / CONNECT TCP listener on port 3128.
- Per-tenant accounts with independent usernames, password rotation, enable/disable, and optional expiration.
- Shared engine configuration rebuilt from a narrowly scoped database snapshot function.
- One-minute reconciliation removes expired accounts from the live proxy configuration.
- API and browser panel expose status, account listing, account creation, disable/enable, and password rotation.

The control plane does not relay proxy traffic. Clients connect directly to the VPS proxy listeners.

## Installation

The release bundle's root-level command is:

```bash
sudo bash install.sh --domain panel.example.com
```

The installer preflights TCP ports 80, 443, 5080, 5432, 1080, and 3128. It installs the signed 3proxy APT repository and refuses versions older than 1.0.6 because the password helper requires 3proxy's BLAKE2b-crypt format. It does not open firewall ports, stop unrelated processes, or deploy to a remote VPS.

Supported installer candidates remain Debian 12/13 and Ubuntu 22.04/24.04/26.04, x86_64 and aarch64, with systemd. Platform detection is not equivalent to a successful end-to-end install test on every release/architecture.

## Ports and client configuration

| Protocol | Address | Port | Authentication |
|---|---|---:|---|
| SOCKS5 | VPS public IP or DNS | TCP 1080 | Username/password |
| HTTP CONNECT | VPS public IP or DNS | TCP 3128 | Username/password |

The firewall is deliberately unchanged. Allow TCP 1080 and 3128 in the VPS provider firewall and the host firewall before exposing the service. Do not expose unauthenticated listeners.

A tenant username is namespaced as `<tenant-slug>.<username>` to avoid cross-tenant collisions. The user password is accepted only for hashing, stored as a 3proxy BLAKE2b-crypt hash, and never returned by the API. Password rotation requires the client to update its saved credentials.

## Privilege separation

- API process runs as `socksdeck-api` and has no root shell.
- Proxy engine runs as unprivileged `socksdeck-proxy`.
- Root-only proxy helper is activated through `socksdeck-proxyctl.socket`, group-scoped to `socksdeck-api`.
- The helper accepts only password hashing and a typed proxy-config update; it has no shell operation and no arbitrary file path input.
- Config files are stored under `/etc/socksdeck-proxy`, root-owned and readable only by the proxy service group.
- Proxy users are tenant-RLS protected. Runtime cannot directly SELECT password hashes. A NOLOGIN BYPASSRLS role owns a SECURITY DEFINER snapshot function that returns only active usernames and hashes to the backend config reconciler.
- Config changes are applied after database commit. If the helper is unavailable, the database change remains durable and the API reports pending reconciliation; the background reconciler retries.

## API routes

All routes are under the authenticated tenant context:

- `GET /api/v1/tenant/proxy/3proxy/status`
- `GET /api/v1/tenant/proxy/3proxy/users`
- `POST /api/v1/tenant/proxy/3proxy/users`
- `POST /api/v1/tenant/proxy/3proxy/users/{id}/enable`
- `POST /api/v1/tenant/proxy/3proxy/users/{id}/disable`
- `POST /api/v1/tenant/proxy/3proxy/users/{id}/rotate-password`

Read operations require an active tenant membership. Mutations require tenant owner/admin. Passwords must be 16–128 characters and contain no control characters. Usernames must be 3–32 letters, digits, dots, underscores, or hyphens.

## Current limits

This is the first proxy-engine slice, not the full protocol roadmap. It does not yet provide per-user traffic quotas, traffic accounting, subscription URLs/QR codes, per-user IP restrictions, inbound/outbound routing, TLS/REALITY, Xray-core, or sing-box. Those are separate follow-on stages. The host firewall remains untouched.
