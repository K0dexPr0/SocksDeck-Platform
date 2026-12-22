# Stage 1S — installer port preflight

## Purpose

Inspect requested TCP listeners and UDP endpoints before installation. This stage is read-only: it does not reserve ports, stop services, alter firewall rules or change listeners.

## Invocation

Linux:

`sh deploy/installer/linux/check-ports.sh tcp:443 tcp:8443 tcp:1080 udp:51820`

Windows:

`powershell -File deploy/installer/windows/Test-PortAvailability.ps1 -Ports tcp:443,tcp:8443,udp:51820`

Only explicitly supplied ports are inspected. The installer must obtain the actual port plan from its selected deployment profile; this stage deliberately does not hardcode a product-wide port list.

## Result semantics

- `available`: no matching TCP listener or UDP endpoint was found at inspection time.
- `in_use`: an existing listener/endpoint occupies the requested protocol and port.
- `port_preflight_passed`: all requested ports appeared available.
- `port_conflict`: at least one requested port is already occupied.
- Inventory failures and malformed/duplicate port specifications fail closed.

A passed check is not a reservation. Another process can claim a port after inspection and before installation. The eventual installer must re-check immediately before applying changes and treat bind failures as transactional errors.

## Scope and limitations

- TCP inspection considers listening sockets; UDP inspection considers bound endpoints.
- The scripts do not identify or terminate owning processes, infer whether an existing listener belongs to SocksDeck, or change firewall policy.
- Linux requires `ss` from iproute2. Missing inventory tooling is an error, not a clean result.
- Windows uses `Get-NetTCPConnection` and `Get-NetUDPEndpoint`.
- This stage does not yet validate firewall reachability, external routing, DNS, TLS certificates, reverse-proxy routing, or conflicts on remote nodes.
- Port availability is checked on the machine where the script runs; it does not prove a remote VPS port is available.

## Safety

No service is stopped or restarted. No firewall, DNS, proxy configuration, contracted VPS, or legacy SocksDeck BAT is modified.
