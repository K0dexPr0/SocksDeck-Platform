# Stage 1C — Read-only VPS host inventory

## Purpose

Stage 1C adds a local, read-only inventory endpoint to the ASP.NET Core development API. It is a foundation for the installed VPS Administration Manager, not a production management endpoint.

## Endpoint

- `GET /api/v1/host/inventory`
- Development bind: `http://127.0.0.1:5080`
- No authentication is implemented yet. Keep the API loopback-only; do not expose it through a firewall, reverse proxy, tunnel or public interface.

The response includes hostname, operating-system name and Linux distribution identifiers, architecture, logical CPU count, available memory information, ready disk volumes, network-interface names/types/status/link speed, and systemd availability with a bounded list of running service units.

IP addresses, MAC addresses, environment variables, credentials, private keys, application configuration and service environment values are deliberately excluded.

## Safety properties

- No host configuration is changed and no service is started, stopped, enabled, disabled or modified.
- No firewall, DNS, certificate, package or proxy-engine changes are made.
- No shell is used. The optional systemd query invokes a fixed systemctl executable with fixed arguments through ProcessStartInfo.ArgumentList.
- The systemd query has a three-second timeout and a bounded result count.
- Unsupported or inaccessible fields are reported as unavailable rather than guessed.

## Validation

A dedicated API inventory test project runs on Linux and Windows in GitHub Actions. It checks stable response invariants without requiring privileged access.

## Remaining limitations

This is a best-effort diagnostic snapshot. It does not yet provide persistent inventory history, process-level monitoring, firewall inspection, service control, remote agents or tenant-aware authorization. Those capabilities belong to later stages and require separate security reviews.
