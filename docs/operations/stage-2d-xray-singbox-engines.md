# Stage 2D — Xray-core, sing-box and first advanced protocols

## Installed engines

The standalone installer pins and verifies these official upstream releases:

| Engine | Version | amd64 | arm64 |
|---|---|---|---|
| Xray-core | 26.12.22 | `Xray-linux-64.zip` | `Xray-linux-arm64-v8a.zip` |
| sing-box | 1.14.10 | `sing-box-1.14.10-linux-amd64.tar.gz` | `sing-box-1.14.10-linux-arm64.tar.gz` |

The installer verifies the SHA-256 digest for each official GitHub release asset before extraction and verifies the installed binary version.

## Protocols implemented in this slice

- **Xray VLESS + REALITY** — TCP port 8443. Each client receives a UUID and a VLESS share URI. REALITY server key material is generated once by Xray, held in a root-only file, and only the public key/short ID are returned to the API. The REALITY fallback target is `www.microsoft.com:443`; the server name is `www.microsoft.com`.
- **sing-box Shadowsocks 2022** — TCP/UDP port 8388 using `2022-blake3-aes-128-gcm`. Each client receives an independent 128-bit user key; the server key is generated and stored root-only. The API returns a Shadowsocks 2022 share URI containing the server/user key pair.

The panel supports creating clients, listing clients, optional expiry (maximum two years), enabling/disabling, 30-day renewal, credential rotation and recovering a share link. A transaction-scoped advisory lock enforces a shared active-client ceiling of 1,000 across both engines. Client credentials are returned only in the creation/rotation/share-link response; list APIs do not disclose them.

## API routes

- `GET /api/v1/tenant/protocols/status`
- `GET /api/v1/tenant/protocols/clients`
- `GET /api/v1/tenant/protocols/clients/{id}`
- `POST /api/v1/tenant/protocols/xray/vless-reality/clients`
- `POST /api/v1/tenant/protocols/sing-box/shadowsocks-2022/clients`
- `GET /api/v1/tenant/protocols/clients/{id}/share-link`
- `POST /api/v1/tenant/protocols/clients/{id}/enable`
- `POST /api/v1/tenant/protocols/clients/{id}/renew`
- `POST /api/v1/tenant/protocols/clients/{id}/disable`
- `POST /api/v1/tenant/protocols/clients/{id}/rotate-credential`

Mutations require tenant owner/admin. Expired and disabled clients are omitted from engine configuration. A background reconciler refreshes both engines every minute; config writes are idempotent and unchanged configs do not restart services.

## Runtime isolation

- Xray runs as `socksdeck-xray`; sing-box runs as `socksdeck-sing-box`.
- Each service has its own root-owned configuration directory and systemd sandbox.
- The protocol helper is a separate root-owned socket-activated service, accessible only to the API group.
- The helper accepts only two typed operations: `apply-xray-vless` and `apply-singbox-shadowsocks`. It does not accept arbitrary JSON configuration, shell commands, paths, ports, or service names.
- The helper validates generated configs with `xray run -test` and `sing-box check` before activation and rolls back the prior config if service activation fails.
- Client credentials are protected using ASP.NET Core Data Protection before database storage. Runtime cannot directly SELECT the protected credential column. A NOLOGIN BYPASSRLS function-owner role exposes only the encrypted active-client snapshot to the API reconciler.
- The API decrypts credentials only in memory to build the typed config request; the engine config files are readable by their dedicated service accounts.

## Ports and firewall

| Protocol | Port | Transport |
|---|---:|---|
| Xray VLESS + REALITY | 8443 | TCP |
| sing-box Shadowsocks 2022 | 8388 | TCP and UDP |

The installer preflights these ports but never changes host or provider firewall rules. Operators must explicitly permit the ports before distributing links.

## Current limits

This slice adds the first advanced protocol pair, not full 3x-ui parity. VMess, Trojan, Hysteria2, TUIC, WireGuard, subscriptions/QR, traffic accounting, per-user quotas and IP limits remain future work. CI helper and PostgreSQL tests are added, but no real VPS or external client interoperability test has been performed yet.

## Sources

- Xray-core releases: https://github.com/XTLS/Xray-core/releases
- Xray REALITY configuration: https://github.com/XTLS/Xray-core
- sing-box releases: https://github.com/SagerNet/sing-box/releases
- sing-box Shadowsocks inbound: https://sing-box.sagernet.org/configuration/inbound/shadowsocks/
