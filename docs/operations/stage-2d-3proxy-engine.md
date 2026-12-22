# Stage 2D — First proxy engine: 3proxy

## Delivered scope

The standalone VPS installer now installs the signed 3proxy package from the upstream 3proxy APT repository. It disables the package's vendor service and installs a dedicated SocksDeck systemd unit that runs as the unprivileged `socksdeck-proxy` account.

The engine is installed without opening a listener. An administrator creates one or more inbounds and client credentials in the SocksDeck panel before traffic is accepted.

## Supported proxy listeners

- Authenticated SOCKS5 TCP
- Authenticated HTTP CONNECT

Listeners bind to a configured IPv4 or IPv6 address and a unique TCP port in the unprivileged range 1024–65535. The default bind address should be `0.0.0.0` when the VPS uses a public IPv4 address or provider NAT.

The installer does not open firewall ports. The operator must allow each chosen proxy port in the provider firewall and host firewall. PostgreSQL and the API remain loopback-only.

## Client authentication and quotas

- Usernames are restricted to 3–64 letters, digits, dots, underscores, and hyphens.
- Client passwords must contain 12–128 non-control characters.
- The API invokes upstream `3proxy_crypt` without a shell and stores only the salted `CR:$3$` password hash.
- The generated 3proxy configuration contains password hashes, never cleartext client passwords.
- SOCKS5 uses the username/password method; HTTP CONNECT requires proxy authentication.
- Optional daily traffic quota is enforced by 3proxy's native `countall` counter.
- Optional expiry is enforced by the standalone API reconciliation worker, which removes expired clients from the active configuration within approximately one minute.

Client and inbound changes are tenant-scoped and audited. The UI never returns stored password hashes.

## Privilege and file boundaries

- 3proxy runs as `socksdeck-proxy`, without root or network capabilities.
- The engine reads `/etc/socksdeck-proxy/3proxy.cfg`; the file is root-owned and readable only by the proxy group.
- The root Hostd broker writes that fixed config path atomically after validating typed listener/client data. It accepts no arbitrary file path or raw config text.
- Traffic counters and logs are stored under `/var/lib/socksdeck-proxy` and `/var/log/socksdeck-proxy`.
- The API never executes `systemctl` directly. Hostd applies the configuration and controls only the allowlisted `3proxy.service`.

## Validation

- Hostd self-tests validate the generated authentication, SOCKS5/HTTP CONNECT directives, quota directives, and config-injection boundaries.
- A Linux integration test installs the signed upstream package, generates a salted hash with `3proxy_crypt`, starts the generated config, and verifies valid and invalid SOCKS5 and HTTP CONNECT credentials against a local test target.
- These tests are included in CI; no successful run is claimed until GitHub Actions completes the jobs.

## Current limitations

- The panel currently manages listener definitions, client credentials, enable/disable, daily quota, and expiry.
- Traffic counters and logs are persisted by 3proxy, but per-client usage charts, byte totals, subscriptions, QR codes, and automated billing are not yet surfaced in the panel.
- UDP ASSOCIATE is not enabled in the first SOCKS5 slice.
- Xray-core and sing-box are subsequent protocol-engine stages.
