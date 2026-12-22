# Stage 2D — Xray-core and sing-box engine installation

## Engine versions and verified artifacts

The standalone installer pins and verifies these upstream releases:

| Engine | Version | amd64 | arm64 |
|---|---|---|---|
| Xray-core | 26.12.22 | `Xray-linux-64.zip` | `Xray-linux-arm64-v8a.zip` |
| sing-box | 1.14.10 | `sing-box-1.14.10-linux-amd64.tar.gz` | `sing-box-1.14.10-linux-arm64.tar.gz` |

The installer verifies each downloaded archive against the SHA-256 digest recorded for the corresponding official GitHub release asset before extracting or installing the executable. It verifies the installed executable version after extraction.

## Runtime isolation

- Xray runs as `socksdeck-xray`, with configuration under `/etc/socksdeck-xray` and logs under `/var/log/socksdeck-xray`.
- sing-box runs as `socksdeck-sing-box`, with configuration under `/etc/socksdeck-sing-box` and logs under `/var/log/socksdeck-sing-box`.
- Both systemd units use non-root service identities, no ambient capabilities, `NoNewPrivileges`, filesystem protection, and a configuration existence guard.
- Neither engine is enabled or started before a valid protocol configuration is generated.
- The host service allowlist includes only the dedicated SocksDeck unit names, not arbitrary unit names.

## Reserved listener ports

- Xray VLESS/REALITY: TCP 8443.
- sing-box Shadowsocks: TCP/UDP 8388.

The installer checks these ports before making system changes and does not alter host or provider firewall rules.

## Current implementation boundary

This stage installs the engine binaries and isolated service units. It does not yet create VLESS/REALITY or Shadowsocks client records, generate share links, or expose protocol-specific lifecycle endpoints. Those belong to the protocol configuration and tenant-client management stage; an installed binary alone is not advertised as a usable proxy.

## Sources

- Xray-core official releases: https://github.com/XTLS/Xray-core/releases
- sing-box official releases: https://github.com/SagerNet/sing-box/releases
