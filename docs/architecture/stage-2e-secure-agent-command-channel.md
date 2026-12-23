# Stage 2E — secure remote agent command channel

**Status:** Stage 2E.1–2E.3 implementation in progress; not production-enabled. Server queue, signed Linux/Windows agent polling, durable result outbox and initial tenant dashboard command UX are present; PostgreSQL concurrency and full end-to-end validation remain outstanding.
**Parent:** Stage 2D, branch stage-2d-xray-singbox-engines.

## Goal

Turn enrolled Linux and Windows agents into remotely manageable nodes without exposing inbound ports on customer networks and without introducing a remote shell. The agent initiates every connection to the control plane. Proxy traffic continues to flow directly through the selected node.

This stage is the bridge between the standalone VPS ADM and the multi-node SocksDeck Cloud control plane.

## Non-goals

- No arbitrary shell, PowerShell, command-line, script, file-path or raw systemd/SCM access.
- No automatic firewall, DNS, routing or package-manager changes.
- No proxy credential or private-key retrieval through generic commands.
- No customer-facing billing or traffic quota claims.
- No requirement for SignalR or an inbound listener on a managed Windows device.

## Transport and identity

1. Reuse the enrolled node UUID and P-256 key established by the existing one-time enrollment flow.
2. Agents poll over HTTPS using outbound requests only. Initial polling interval: 15 seconds with bounded jitter; exponential backoff on network/server errors. Heartbeats are also sent every 15 seconds.
3. Each request is signed over a canonical method, exact path, timestamp, nonce, node UUID and body SHA-256. Reject stale timestamps, malformed signatures, unknown nodes, revoked nodes and replayed nonces.
4. Responses are bound to the authenticated node. A node must never be able to request work for another node or tenant.
5. Do not follow redirects, accept caller-provided proxy settings, or disable TLS certificate validation.

## Command envelope

Every command is a versioned, typed JSON envelope with:
- globally unique command ID and idempotency key;
- target node ID and tenant-bound server-side authorization context;
- operation type from a compile-time allowlist;
- typed, schema-validated arguments (no executable strings);
- creation time, not-before time and short expiry;
- monotonically increasing node command sequence;
- requested actor ID and audit correlation ID.

The agent rejects unknown schema versions, operation names, fields, target IDs, expired commands, duplicate IDs with different payload hashes, invalid sequence numbers and oversized payloads. Before execution, the agent independently recomputes the canonical SHA-256 from command ID, enrolled node ID, sequence, operation and the empty typed-arguments object, then compares hashes in constant time. A mismatch fails closed before any operation runs. Maximum command body: 16 KiB. Initial command lease: 60 seconds. A command is never silently re-targeted.

## Initial operation allowlist

Stage 2E implementation is deliberately read-only first:
- host.services.list — bounded service names and states through the platform-native API.
- host.health.get — OS, uptime, resource and agent health summary.
- agent.version.get — installed agent version and supported capability list.

The first mutating operations are deferred to a separately reviewed stage. When added, they must use typed service identifiers mapped to a root-owned Linux allowlist or a Windows Service Control Manager allowlist; they must not accept raw unit names or arbitrary executable arguments from the API.

## Result and delivery semantics

- Agent acknowledges receipt before execution and reports accepted, rejected, running, succeeded or failed with a bounded machine-readable error code.
- Delivery is at-least-once; execution is idempotent by command ID and payload hash. The agent persists a small bounded journal so restarts do not repeat completed work.
- The API records command creation, dispatch, acknowledgement and terminal result as append-only audit events.
- A missing acknowledgement is unknown, not failed. The panel must display this distinction.
- Commands that expire before execution are marked expired; an agent must not execute them later.
- Results are size-limited and must not include secrets, environment variables, process command lines or arbitrary file contents.

## Persistence and tenant isolation

Use tenant-scoped command and result tables with forced row-level security. API runtime access is constrained to the active tenant transaction. The agent-facing endpoints use narrowly scoped SECURITY DEFINER functions owned by a dedicated NOLOGIN role; runtime roles receive EXECUTE only, not direct table access.

Command claim must be atomic: a node can claim only its own pending, unexpired command, and a command cannot be concurrently leased to two agents. Nonces, sequence numbers, payload hashes and lease expiry are checked transactionally. Revocation blocks new claims immediately.

## Agent execution boundary

- Linux: read-only inventory through fixed platform APIs or fixed absolute executables with argument arrays, bounded output, timeout and no shell.
- Windows: use native .NET / Windows service APIs; do not invoke PowerShell or cmd.exe.
- Agent service identities remain least-privileged. Read-only inventory must work without LocalSystem/root.
- The API does not gain root or administrator privileges. Any future privileged mutation must cross a separate typed local helper boundary and be independently audited.
- No command may modify proxy listeners or credentials in this stage.

## Dashboard behavior

For each node show connection status and last heartbeat; operating system, architecture, agent version and reported capabilities; command queue state and last result; and a bounded, read-only service inventory.

The UI must distinguish online, offline, pending, revoked, unknown and telemetry staleness. A node being online does not mean a command has completed.

## Stage 2E.1 implementation snapshot

The current branch adds the first end-to-end read-only agent command slice:

- Migration 014 creates a tenant-scoped command queue with a composite tenant/node foreign key, forced RLS, per-node idempotency keys, bounded typed operations, command expiry and leases.
- `POST /api/v1/tenant/nodes/{nodeId}/commands` queues allowlisted read-only operations for tenant members with Operate permission; the server assigns the command ID, sequence, payload hash and five-minute expiry, and writes an audit event.
- Atomic node-bound claim uses the existing enrolled P-256 key identity, the shared replay-protected nonce store, a single-node lock and `SKIP LOCKED` queue selection.
- Claim is single-flight per node: while any earlier command has an unexpired lease in `leased`, `accepted` or `running`, later sequence numbers are not dispatched. A lost poll response therefore cannot cause the agent to skip an active command and execute a later one; the original lease is reclaimable after expiry.
- Expired leases can be reclaimed before command expiry; expired commands become terminal and cannot be claimed.
- Result transitions are constrained to forward-only states and bound to node ID, command ID and the stored command payload hash.
- `GET /api/v1/agent/commands/next` and `POST /api/v1/agent/commands/result` require canonical P-256 signatures, 60-second clock skew, unique nonces and strict body binding.
- `GET /api/v1/tenant/nodes/{nodeId}/commands` exposes only the active tenant's bounded command history; the panel can enqueue health, service inventory and version queries and refreshes results automatically.
- Terminal result retries are idempotent when the original database commit succeeded but its HTTP acknowledgement was lost.
- Result payloads are capped at 8 KiB and restricted to a small field allowlist. Unknown JSON fields are rejected.
- The standalone installer preflight now requires migration 014; its dry-run plan advertises migrations 001–014.

The Linux/Windows agent now polls the signed command endpoint every 15 seconds, executes only the three fixed read-only operations, and persists result payloads in a durable outbox until the API acknowledges them.

Permanent result-delivery rejections are quarantined in the same bounded journal as dead-letter entries. The original result payload, HTTP status and quarantine timestamp remain persisted, while the entry is excluded from active delivery so it cannot block later results. The secure state store also rejects persisted state/outbox files larger than 4 MiB before reading them into memory; the 256-entry and per-result bounds fit within this limit. HTTP 408, 425, 429 and 5xx responses, plus network failures and timeouts, remain eligible for persisted exponential retry (15 seconds up to five minutes); valid `Retry-After` hints are honored but capped at five minutes. Each heartbeat selects the first due active result rather than blindly retrying the oldest delayed entry, so one backoff timer does not block other eligible results. HTTP 401/403 still stop the agent. A stale-lease 409 is retained as a dead letter rather than silently discarded. Dead letters count toward the 256-entry hard limit, so the agent fails closed rather than deleting unacknowledged evidence when the journal is full. The agent also checks total journal capacity, including quarantined entries, before polling; a journal full of dead letters therefore stops new command polling and prevents unjournaled command execution. A redelivered command already present in dead-letter state is never executed again. Linux inventory uses fixed systemd arguments without a shell; Windows inventory uses the read-only Service Control Manager API. The Windows service account can write only the dedicated result journal; private-key and enrollment-state files remain read-only to that account. The tenant dashboard now queues these queries and displays recent command state/results. PostgreSQL concurrency tests, end-to-end failure/restart tests and live Linux/Windows validation remain outstanding. Do not enable it on a production VPS or merge it until all acceptance gates pass.

## Acceptance gates

1. Unit tests for canonical signatures, body binding, timestamp windows, nonce replay, command schema, expiry, sequence and idempotency.
2. PostgreSQL integration tests for tenant isolation, atomic claims, concurrent pollers, revocation and append-only audit.
3. Agent tests on Linux and Windows for read-only inventory, timeout, cancellation, malformed command rejection and restart recovery.
4. Contract tests proving no shell/PowerShell invocation, no arbitrary paths and no caller-selected executable arguments.
5. End-to-end tests with disconnected nodes, duplicate delivery, lost acknowledgement, control-plane restart and stale leases.
6. Security review before enabling any mutating operation.
7. CI may be unavailable temporarily; equivalent local test evidence must be attached to the PR. No merge based on static inspection alone.

## Rollout sequence

- 2E.1: command envelope, database contracts, signed poll/ack/result endpoints and audit.
- 2E.2: agent polling, durable journal and read-only health/service inventory on Linux and Windows.
- 2E.3: initial dashboard command history, status and read-only query controls delivered; per-node capability presentation and richer result detail remain follow-up work.
- 2E.4: security review and controlled alpha validation.
- Later stage: explicitly allowlisted service lifecycle operations with confirmation, preflight, backup where relevant, health check and rollback.

## Compatibility

The existing SocksDeck BAT remains untouched. This stage manages registered agents through the new typed protocol; BAT migration or bridging is a separate compatibility task with regression tests.


## PostgreSQL API/runtime role boundary

The API login must remain a normal LOGIN role with neither SUPERUSER nor BYPASSRLS, CREATEDB, CREATEROLE or REPLICATION. It inherits only the NOLOGIN `socksdeck_runtime` role. The runtime role must also remain NOLOGIN and non-superuser, non-BYPASSRLS, non-CREATEDB, non-CREATEROLE and non-REPLICATION. The migration owner is NOLOGIN and non-administrative; each dedicated helper role is NOLOGIN with BYPASSRLS but has no superuser/database/role-creation/replication capability. Neither role may own public-schema tables, views, materialized views, foreign tables or sequences. The API login must never be a member of the migration owner or any BYPASSRLS helper role (identity resolver, agent enroller/authenticator, local authenticator, proxy configurator or protocol configurator).

The database readiness query now fails closed if any of those boundaries drift. PostgreSQL integration coverage checks the role attributes, memberships and ownership; it also temporarily applies BYPASSRLS and an authenticator-role membership to the API login and verifies readiness rejects each escalation before restoring the intended role configuration. These integration checks are committed but still require execution against a real PostgreSQL instance.


## SECURITY DEFINER temporary-schema hardening

All 14 distinct SECURITY DEFINER functions across migrations 003, 004, 007–010 and 012–014 now pin `search_path` to `pg_catalog, public, pg_temp`. There are 15 CREATE/OR REPLACE definitions across migration history because migration 004 replaces the resolver function created in 003. The forward migration 015 applies the same configuration to already-installed databases. Explicitly placing `pg_temp` last prevents a caller-created temporary relation from shadowing an unqualified application table reference inside a privileged function. The application schema remains non-writable by API/runtime and helper roles; the migration owner is the only role that receives schema CREATE during controlled migrations.

Readiness now rejects any public SECURITY DEFINER function whose stored function configuration does not contain that exact pinned search path. PostgreSQL integration tests inspect all such functions and temporarily create an unsafe SECURITY DEFINER test function to confirm readiness fails closed, then drop it and confirm readiness recovers. These database tests are committed but not yet executed against PostgreSQL.


The PostgreSQL integration harness also seeds two isolated tenants and verifies that the API role sees only the selected tenant's command history. It attempts to enqueue a command against a valid node belonging to the other tenant and requires PostgreSQL RLS to reject the insert; a savepoint keeps the test transaction usable after the expected rejection. This test is committed but not yet executed against PostgreSQL.
