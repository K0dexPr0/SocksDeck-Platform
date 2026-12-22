# Stage 1K — agent enrollment and public-key binding

## Enrollment endpoint

`POST /api/v1/agent/enroll` is intentionally unauthenticated at the HTTP layer because the one-time enrollment token is the bootstrap credential. It is rate-limited to 5 attempts per minute per observed remote IP and the request body is limited to 16 KiB.

Request:

```json
{
  "token": "<one-time Base64URL token>",
  "nodeName": "edge-03",
  "platform": "linux",
  "architecture": "x64",
  "agentVersion": "1.0.0",
  "publicKeySpki": "<Base64 DER SubjectPublicKeyInfo>"
}
```

The agent must generate an ECDSA P-256 key pair locally and retain the private key. The server accepts only a valid P-256 public key encoded as DER SubjectPublicKeyInfo (SPKI). It stores the SPKI bytes and SHA-256 fingerprint; the private key is never sent.

## Atomic database enrollment

Migration 007 adds the public-key columns and a unique fingerprint index. The API invokes the SECURITY DEFINER function `socksdeck_enroll_agent_node`, owned by a dedicated `socksdeck_agent_enroller` role:

- `NOLOGIN BYPASSRLS`, never granted to the API or runtime role.
- SELECT/UPDATE only on enrollment-token rows.
- INSERT only on node and tenant-audit rows.
- No node UPDATE/DELETE or audit UPDATE/DELETE privileges.
- The function consumes the matching, unexpired, unrevoked token; creates the pending node; and appends a tenant audit event in one database statement/transaction.
- If node-name or key-fingerprint uniqueness fails, PostgreSQL rolls back token consumption and node/audit creation together.
- The runtime role receives EXECUTE on the function, not BYPASSRLS.

The function verifies token hash, node name, platform, architecture, agent version, public-key length and fingerprint format. The API validates the actual P-256 SPKI and calculates its SHA-256 fingerprint before calling the function.

## Response and errors

Success returns only the node ID and `pending` status. It does not return a tenant ID, token, or any reusable credential. Responses use `Cache-Control: no-store`.

- 400 — malformed token, metadata or public key.
- 401 — token invalid, expired, revoked, mismatched or already consumed.
- 409 — node name or public-key fingerprint already registered.
- 429 — enrollment rate limit reached.
- 503 — database/enrollment function unavailable.

The request token must not be written to logs, traces, proxy access logs, URLs or telemetry. Configure ingress/body logging to redact or disable request-body capture for this route.

## Important deployment caveat

The API remains bound to `127.0.0.1:5080`; no public listener, firewall or VPS change was made. When a reverse proxy is introduced, configure trusted forwarded headers before relying on client IP rate-limit partitioning. Until then, a reverse proxy may make all clients appear to share one IP bucket. Do not trust arbitrary `X-Forwarded-For` values.

## What this stage does not do

A newly enrolled node remains `pending`. This stage does not authenticate subsequent agent requests, prove possession of the private key after enrollment, issue heartbeats, set nodes online, poll commands, synchronize configuration, configure proxy engines or execute shell/system commands. Those require a separate signed agent protocol and replay protection.
