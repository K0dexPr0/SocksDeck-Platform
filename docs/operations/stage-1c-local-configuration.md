# Stage 1C — Local configuration and persistence

## Configuration contract

- Current schema: version 1.
- Linux default path: `/etc/socksdeck/config.json`.
- Windows default path: `%ProgramData%/SocksDeck/config.json`.
- Required fields: `schemaVersion`, `instanceId` and absolute `dataDirectory`.
- The configuration contains no passwords, API keys, tokens, private keys or customer credentials.

## Validation and migration

- Unknown schema versions are rejected; they are never silently overwritten.
- Schema version 0 is migrated in memory to version 1. A missing instance ID is generated during migration.
- A migration is not persisted just by reading the file. An explicit save writes the current schema.
- Relative paths, empty instance IDs and malformed JSON are rejected.

## Persistence guarantees

- Writes use a temporary file in the same directory, flush data to disk and then replace the target.
- Before replacing an existing configuration, the previous bytes are atomically written to `config.json.bak`.
- Linux configuration directories are restricted to owner rwx/group rx (0750); configuration and backup files are owner rw/group r (0640).
- Windows files inherit ACLs from the ProgramData directory. The production installer must create that directory with access limited to Administrators and the dedicated SocksDeck service identity.
- Temporary files are cleaned up after successful or failed writes.

## Safety boundary

This change introduces a local configuration store only. It does not enable a public API, add authentication, install services, modify firewall/DNS, start proxy engines or connect to the contracted VPS. Configuration writes occur only when an explicit caller invokes `SaveAsync`.

## Tests

The cross-platform CI test suite covers save/load round trips, backup preservation, atomic replacement cleanup, schema-zero migration, rejection of unknown schemas and invalid paths, and Linux file permissions.
