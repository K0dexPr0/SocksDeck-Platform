# SocksDeck VPS ADM updates

## Installed commands

The standalone VPS installer installs two root-owned commands:

- `sudo socksdeck-adm` — interactive ADM menu.
- `sudo socksdeck-update` — update the control-plane API and web panel from the latest stable GitHub Release.

The ADM menu includes status, update, logs and restart operations. Updating the ADM replaces the API and its `wwwroot` panel assets together, so the browser panel is served by the same release as the backend.

## Release contract

A stable release is published from a version tag (`vX.Y.Z`) after the local release builder has packaged the control plane and agents and the release acceptance checks have passed. It must contain:

- `SocksDeck-ControlPlane-linux-x64.tar.gz`
- `SocksDeck-ControlPlane-linux-arm64.tar.gz`
- `SocksDeck-Agent-linux-x64.tar.gz` and `SocksDeck-Agent-linux-arm64.tar.gz`
- `SocksDeck-Agent-win-x64.zip` and `SocksDeck-Agent-win-arm64.zip`
- `SHA256SUMS.txt` (covers the control-plane and all agent bundles)

The updater chooses the package for the host architecture and verifies its SHA-256 checksum before extracting it. This checksum detects corruption but is not an independent publisher signature: the metadata, package and checksum currently come from the same GitHub release origin. The private repository path is maintainer-only; external beta distribution remains blocked until an independently verifiable signed artifact channel is provisioned. It rejects draft/prerelease releases and incomplete packages.

## Update transaction

1. Acquire an exclusive update lock.
2. Download release metadata and package over HTTPS.
3. Verify the release asset checksum.
4. Validate API binary, panel assets and database migration directory.
5. Resolve the PostgreSQL host, database and port from the installed API connection string, require the expected local `socksdeck` database, and select exactly one online cluster on that configured port before backing it up.
6. Inventory the packaged migrations and reject a missing installed baseline or any gap in the forward migration sequence before changing PostgreSQL.
7. Reconcile the local schema marker with a restricted database-side migration ledger and reject gaps in its recorded version sequence. Each newer migration and its ledger insert commit in the same PostgreSQL transaction; only then is the local schema marker atomically checkpointed. If PostgreSQL proves a migration committed but the local marker lagged, the updater repairs the local marker from the ledger instead of replaying the migration. A local marker ahead of the database ledger fails closed.
8. Stop the API, stage the new package in a unique temporary directory and switch the installation directory.
9. Restart the API and require `/health/ready` to pass.
10. If activation or readiness fails, restore the previous application directory and restart it. The updater traps INT/TERM and attempts restoration on exit; on the next invocation it also detects a stale rollback directory. If the active directory is missing, it restores the previous installation; if the active directory exists but fails readiness, it restores the previous one and preserves the failed candidate; if the active directory is healthy, it preserves the stale previous directory in the recovery backup. Multiple stale rollback directories require manual recovery. This covers recoverable process interruption, not power loss or `SIGKILL` at every possible filesystem boundary.

The updater-managed `public.socksdeck_updater_migrations` table is owned by `socksdeck_migrator`; public and runtime/API/authenticator roles receive no access. It records the installed baseline on first updater use and records every later migration in the same transaction as that migration. The updater does not overwrite `/etc/socksdeck/control-plane.env`, PostgreSQL data, Data Protection keys, Caddy configuration, proxy credentials, or node/engine configuration. Database migrations are forward-only; each new migration must be backward-compatible with the immediately preceding application release. If a later migration fails, earlier committed migrations remain applied and the schema marker records the last successful migration. If application activation/readiness fails, the previous application binary is restored but the database is not downgraded; compatibility of that previous release with the forward-migrated schema is therefore a mandatory release gate. A database dump is retained in `/var/backups/socksdeck` for manual recovery.

## Version state

- Installed release tag: `/var/lib/socksdeck-updater/current-version`.
- Applied schema version: `/var/lib/socksdeck-updater/schema-version`.
- Application and database backups: `/var/backups/socksdeck`.

Older installations without a schema marker are treated as schema version `013`, matching the Stage 2D standalone installer. New installations apply migrations through 015, one atomic PostgreSQL transaction per migration, and initialize the marker at `015`. Existing installations at 014 receive migration 015 on their next update.

## Operational checks

Before promoting a tag:

- Run shell syntax and installer contract tests.
- Verify both Linux architecture packages.
- Confirm the release contains both packages and the checksum manifest.
- Test update success on a disposable VPS.
- Test failed download, invalid checksum, failed migration, failed service start and failed health-check rollback.
- Confirm the panel static assets and API report the same release version.

Do not publish a stable tag until the local package build, platform test suites, a clean installation and an update/rollback rehearsal have passed. The updater intentionally has no "update from arbitrary branch/commit" mode; production servers consume stable, checksummed releases only.
