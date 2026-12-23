-- Run once as a PostgreSQL administrator while connected to the dedicated SocksDeck database.
-- The schema privilege changes below affect the CURRENT database.
-- This creates role boundaries only. Set the LOGIN password separately using
-- a secret manager or an interactive psql \\password command; never commit it.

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
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_identity_resolver') THEN
        CREATE ROLE socksdeck_identity_resolver NOLOGIN BYPASSRLS;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_agent_enroller') THEN
        CREATE ROLE socksdeck_agent_enroller NOLOGIN BYPASSRLS;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_agent_authenticator') THEN
        CREATE ROLE socksdeck_agent_authenticator NOLOGIN BYPASSRLS;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_local_authenticator') THEN
        CREATE ROLE socksdeck_local_authenticator NOLOGIN BYPASSRLS;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_proxy_configurator') THEN
        CREATE ROLE socksdeck_proxy_configurator NOLOGIN BYPASSRLS;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_protocol_configurator') THEN
        CREATE ROLE socksdeck_protocol_configurator NOLOGIN BYPASSRLS;
    END IF;
END
$$;

REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE, CREATE ON SCHEMA public TO socksdeck_migrator;

ALTER ROLE socksdeck_migrator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
ALTER ROLE socksdeck_runtime NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
ALTER ROLE socksdeck_api LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;

ALTER ROLE socksdeck_identity_resolver NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
ALTER ROLE socksdeck_agent_enroller NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
ALTER ROLE socksdeck_agent_authenticator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
ALTER ROLE socksdeck_local_authenticator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
ALTER ROLE socksdeck_proxy_configurator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
ALTER ROLE socksdeck_protocol_configurator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
GRANT socksdeck_runtime TO socksdeck_api;
GRANT socksdeck_identity_resolver TO socksdeck_migrator;
GRANT socksdeck_agent_enroller TO socksdeck_migrator;
GRANT socksdeck_agent_authenticator TO socksdeck_migrator;
GRANT socksdeck_local_authenticator TO socksdeck_migrator;
GRANT socksdeck_proxy_configurator TO socksdeck_migrator;
GRANT socksdeck_protocol_configurator TO socksdeck_migrator;

-- The database administrator must separately:
-- 1. Create the dedicated SocksDeck database.
-- 2. Grant CONNECT on that database to socksdeck_runtime.
-- 3. Set the socksdeck_api login password via a secret manager / psql \\password.
-- 4. Run migrations as socksdeck_migrator; it receives USAGE/CREATE on public and owns the created objects.
-- 5. Apply 002_runtime_role_grants.sql after migration 001.
-- 6. Keep socksdeck_identity_resolver NOLOGIN and never grant it to socksdeck_api.
--    Its BYPASSRLS capability is restricted to the two SECURITY DEFINER resolver functions;
--    it has only SELECT on tenant/membership tables and INSERT+SELECT on external identities.
-- 7. Apply migrations 003–009 as socksdeck_migrator (or a DBA with equivalent owner-transfer rights).
-- 8. Keep resolver/enroller/authenticator/local-authenticator and proxy-configurator roles NOLOGIN and never grant them to socksdeck_api.
--    The local-authenticator role owns only the one-time owner-bootstrap function and receives
--    only the table privileges required by that function. Agent roles retain their narrow scopes.
