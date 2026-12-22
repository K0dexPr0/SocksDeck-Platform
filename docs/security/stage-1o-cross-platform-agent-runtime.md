# Stage 1O — cross-platform agent runtime

## Scope

SocksDeck.Agent is a .NET 10 console agent for Windows and Linux. This stage implements:

- One-time enrollment using the existing 256-bit enrollment token.
- Local ECDSA P-256 key generation and secure private-key persistence.
- Signed, replay-protected heartbeat requests matching the API's canonical protocol.
- 30-second heartbeat interval with bounded exponential retry and jitter.
- Stop-on-401 behavior for disabled, revoked or invalid node identities.
- Local status and recovery commands for the case where enrollment succeeded but the HTTP response was lost.

The agent currently performs heartbeats only. It does not poll commands, execute shell commands, configure proxy protocols, change firewall rules, install packages or control OS services.

## Commands

- SocksDeck.Agent enroll https://control.example.com node-name
  - Prompts for the one-time enrollment token without echoing it in an interactive terminal. For redirected stdin, reads one line.
  - The token is never accepted as a command-line argument.
  - Creates the P-256 key locally, stores it before the enrollment request, and sends only the public SPKI to the control plane.
- SocksDeck.Agent recover https://control.example.com node-id [node-name]
  - Rebuilds local state using the existing private key if the server consumed the enrollment token but the response was lost. The node ID is visible in the control panel.
- SocksDeck.Agent status
- SocksDeck.Agent run
  - Runs in the foreground until Ctrl+C. The Windows service and Linux systemd installers are a later stage.

The control-plane URL must be an HTTPS origin with no path, query or fragment. The agent disables HTTP redirects and uses the platform's normal TLS certificate validation.

## Private-key storage

### Windows

- Data directory: %ProgramData%/SocksDeck/Agent
- Private key: PKCS#8 encrypted with Windows DPAPI machine scope.
- DACL: SYSTEM and Administrators have full control; Local Service has read access.
- Run enrollment elevated so the data directory and ACL can be created. The future Windows service will run as Local Service.

### Linux

- Data directory: /var/lib/socksdeck-agent
- Directory mode: 0700.
- Private key and agent state mode: 0600.
- Run enrollment as the dedicated service account that will run the agent. The future installer must create that account and make it the owner of the data directory before enrollment.

The agent refuses symbolic links and insecure Linux file permissions. Key writes use a temporary file, flush-to-disk and atomic rename. Private-key buffers are cleared after import/storage where possible.

## Heartbeat protocol

The agent signs the exact UTF-8 canonical message defined in Stage 1L using ECDSA P-256 and SHA-256. Each request has a fresh 192-bit nonce and Unix timestamp. The API verifies the registered public key, enforces the ±60-second clock window, rejects replayed nonces and updates node state.

- Normal interval: 30 seconds with small jitter.
- Network errors, HTTP 429 and HTTP 5xx: retry with exponential backoff from 5 to 60 seconds.
- HTTP 401/403: stop; the node may be disabled or revoked.
- Redirects: not followed.
- No inbound port is opened on the managed device.

## Validation boundary

CI builds and tests the agent on Windows and Ubuntu x64. ARM64 is recognized in enrollment metadata but is not yet part of the validated build matrix. No production agent has been installed, and no VPS, firewall, DNS, proxy listener or BAT changes are part of this stage.
