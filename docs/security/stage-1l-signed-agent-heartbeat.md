# Stage 1L — signed agent heartbeat and replay protection

## Protocol

`POST /api/v1/agent/heartbeat` is authenticated by the P-256 public key registered during one-time enrollment. It has no request body.

Required headers:

- `X-SocksDeck-Node-Id`: canonical UUID (`D` format).
- `X-SocksDeck-Timestamp`: Unix seconds, decimal digits only.
- `X-SocksDeck-Nonce`: canonical Base64URL encoding of 16–32 random bytes.
- `X-SocksDeck-Signature`: canonical Base64URL encoding of an ECDSA P-256 DER signature.

The agent signs this exact UTF-8 message:

```text
SocksDeck-Agent-v1
{nodeId:D}
POST
/api/v1/agent/heartbeat
{timestamp}
{nonce}

```

The final newline is part of the signed message. Timestamp skew is limited to ±60 seconds. Signature verification uses SHA-256 and the exact registered P-256 SubjectPublicKeyInfo. The request is bound to the node ID, method and route.

## Replay protection and state

- The API reads the registered public key through a narrow SECURITY DEFINER function.
- The signature is verified in the API process; the agent private key never leaves the node.
- A second SECURITY DEFINER function locks the node row, removes expired nonce records for that node, inserts the SHA-256 nonce digest under a unique `(node_id, nonce_sha256)` key and updates the heartbeat atomically.
- Replayed nonces fail. A valid first heartbeat transitions `pending` or `offline` to `online`; `disabled` and `revoked` nodes cannot authenticate.
- The database stores only nonce digests, never raw nonce values.
- The API runtime receives EXECUTE on the two functions, not direct access to the nonce table and not BYPASSRLS.

## Response

- `204` — accepted heartbeat.
- `401` — invalid identity, stale timestamp, malformed/replayed nonce or invalid signature.
- `503` — database unavailable.

No command channel, configuration delivery, service execution, proxy management or tenant data access is enabled by a heartbeat.

## Transport and deployment boundary

The API remains bound to loopback. The reverse proxy must enforce HTTPS before this endpoint is exposed. Heartbeat requests are limited to 300 per minute per observed remote IP. Until trusted forwarded-header configuration is installed, the observed address will usually be the reverse proxy itself, so multiple agents may share one rate-limit bucket. Trusted forwarded-header configuration and production ingress are a separate deployment stage; never trust arbitrary `X-Forwarded-For` or `X-Forwarded-Proto` values. No VPS, firewall, DNS or public listener changes are part of this stage.
