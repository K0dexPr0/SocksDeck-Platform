# Stage 1W — authenticated node telemetry

## Purpose

The installed agent now reports a bounded host snapshot to the control plane every five minutes. The existing signed heartbeat remains independent and continues every 30 seconds. A telemetry delivery failure does not stop heartbeat delivery; a 401/403 authentication rejection stops the agent.

## Collected fields

- Hostname, operating-system description and Linux distribution/version where available.
- CPU logical-processor count and normalized architecture.
- Physical memory total and available values.
- Up to 8 fixed disks/volumes with mount point, filesystem, total bytes and available bytes.
- Network-interface count only; no interface IP or MAC addresses.
- On Linux systemd hosts, up to 40 running service-unit names. Windows reports systemd as not applicable.

The agent does not collect process command lines, environment variables, credentials, file contents, public IP addresses or arbitrary host data. Collection is read-only and does not invoke a shell.

## Request authentication

Telemetry uses a distinct v2 canonical request signature. The ECDSA P-256 signature binds the node UUID, HTTP method, exact endpoint, timestamp, 192-bit random nonce and SHA-256 hash of the exact request-body bytes. The API verifies the registered public key, a 60-second clock-skew window and the body hash before calling the database function.

The endpoint accepts JSON only, rejects content encoding and limits the request body to 16 KiB. Behind the local Caddy reverse proxy, forwarded client metadata is trusted only from loopback addresses so IP-based rate limiting uses the actual client address rather than the proxy address. Snapshot timestamps must be no older than ten minutes and no more than one minute in the future. The database function atomically records the nonce for replay protection and updates telemetry only for an enrolled node whose status permits authentication.

## Tenant isolation and storage

The latest snapshot is stored on the node registry row and remains protected by the existing forced tenant RLS policy. The API runtime has EXECUTE access to a narrowly scoped SECURITY DEFINER function; it does not receive BYPASSRLS or direct access to the agent replay-nonce table. The authenticator role owns the signed identity, heartbeat and telemetry functions.

Only the latest snapshot is retained; this stage does not create a historical metrics/time-series store. The dashboard displays CPU, RAM, primary-disk usage, OS and collection time for each node.

## Explicit non-goals

- No remote shell or arbitrary command execution.
- No service start/stop/restart.
- No firewall, DNS, proxy or package changes.
- No process-level monitoring or traffic accounting.
- No Windows Service inventory yet; Windows service management will be introduced through a separate allowlisted operation protocol.

Telemetry is a monitoring foundation, not proof that the node can already be administered remotely.
