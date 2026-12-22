-- Run once as a PostgreSQL administrator during database provisioning.
-- This creates role boundaries only. Set the LOGIN password separately using
-- a secret manager or an interactive psql \password command; never commit it.

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_migrator') THEN
        CREATE ROLE socksdeck_migrator NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_runtime') THEN
        CREATE ROLE socksdeck_runtime NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_api') THEN
        CREATE ROLE socksdeck_api LOGIN;
    END IF;
END
$$;

GRANT socksdeck_runtime TO socksdeck_api;

-- The database administrator must separately:
-- 1. Create the dedicated SocksDeck database.
-- 2. Grant CONNECT on that database to socksdeck_runtime.
-- 3. Set the socksdeck_api login password via a secret manager / psql \password.
-- 4. Run migrations as socksdeck_migrator (not as the API login).
-- 5. Ensure the migration owner owns the created objects.
-- 6. Apply 002_runtime_role_grants.sql after migration 001.
