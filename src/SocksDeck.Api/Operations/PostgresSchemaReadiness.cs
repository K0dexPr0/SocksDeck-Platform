using System.Data.Common;

namespace SocksDeck.Api.Operations;

/// <summary>Fail-closed readiness check for the required schema and tenant resolver role boundary.</summary>
public static class PostgresSchemaReadiness
{
    private const string ReadinessSql = """
        SELECT
            to_regclass('public.socksdeck_operation_approvals') IS NOT NULL
            AND to_regclass('public.socksdeck_operation_audit') IS NOT NULL
            AND to_regclass('public.socksdeck_tenants') IS NOT NULL
            AND to_regclass('public.socksdeck_tenant_memberships') IS NOT NULL
            AND to_regclass('public.socksdeck_external_identities') IS NOT NULL
            AND to_regclass('public.socksdeck_nodes') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_constraint
                 WHERE conname = 'ck_socksdeck_nodes_telemetry_snapshot'
                   AND conrelid = to_regclass('public.socksdeck_nodes')
            )
            AND to_regclass('public.socksdeck_local_auth_bootstrap') IS NOT NULL
            AND to_regclass('public.socksdeck_local_accounts') IS NOT NULL
            AND to_regclass('public.socksdeck_user_quotas') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_class
                 WHERE oid = to_regclass('public.socksdeck_user_quotas')
                   AND relrowsecurity AND relforcerowsecurity
            )
            AND EXISTS (
                SELECT 1 FROM pg_policies
                 WHERE schemaname = 'public' AND tablename = 'socksdeck_user_quotas'
                   AND policyname = 'socksdeck_user_quotas_tenant_scope'
            )
            AND to_regclass('public.vw_dashboard_user_quotas') IS NOT NULL
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_user_quotas', 'max_connections', 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_user_quotas', 'max_connections', 'UPDATE')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_user_quotas', 'user_id', 'INSERT')
            AND NOT has_column_privilege('socksdeck_runtime', 'public.socksdeck_user_quotas', 'quota_id', 'UPDATE')
            AND to_regclass('public.socksdeck_host_service_audit') IS NOT NULL
            AND to_regclass('public.socksdeck_proxy_users') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_class
                 WHERE oid = to_regclass('public.socksdeck_proxy_users')
                   AND relrowsecurity AND relforcerowsecurity
            )
            AND EXISTS (
                SELECT 1 FROM pg_policies
                 WHERE schemaname = 'public' AND tablename = 'socksdeck_proxy_users'
                   AND policyname = 'socksdeck_proxy_users_tenant_scope'
            )
            AND to_regprocedure('public.socksdeck_proxy_auth_snapshot()') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname = 'socksdeck_proxy_auth_snapshot'
                   AND p.pronamespace = 'public'::regnamespace
                   AND p.prosecdef
                   AND r.rolname = 'socksdeck_proxy_configurator'
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_proxy_configurator'
                   AND rolbypassrls AND NOT rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND NOT pg_has_role('socksdeck_runtime', 'socksdeck_proxy_configurator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_proxy_configurator', 'MEMBER')
            AND NOT has_schema_privilege('socksdeck_proxy_configurator', 'public', 'CREATE')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_proxy_auth_snapshot()'), 'EXECUTE')
            AND has_table_privilege('socksdeck_proxy_configurator',
                to_regclass('public.socksdeck_proxy_users'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_runtime',
                to_regclass('public.socksdeck_proxy_users'), 'SELECT')
            AND has_column_privilege('socksdeck_runtime',
                'public.socksdeck_proxy_users', 'display_username', 'SELECT')
            AND NOT has_column_privilege('socksdeck_runtime',
                'public.socksdeck_proxy_users', 'password_hash', 'SELECT')
            AND has_column_privilege('socksdeck_runtime',
                'public.socksdeck_proxy_users', 'password_hash', 'INSERT')
            AND has_column_privilege('socksdeck_runtime',
                'public.socksdeck_proxy_users', 'password_hash', 'UPDATE')
            AND to_regclass('public.socksdeck_protocol_clients') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_class
                 WHERE oid = to_regclass('public.socksdeck_protocol_clients')
                   AND relrowsecurity AND relforcerowsecurity
            )
            AND EXISTS (
                SELECT 1 FROM pg_policies
                 WHERE schemaname = 'public' AND tablename = 'socksdeck_protocol_clients'
                   AND policyname = 'socksdeck_protocol_clients_tenant_scope'
            )
            AND to_regprocedure('public.socksdeck_protocol_config_snapshot()') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname = 'socksdeck_protocol_config_snapshot'
                   AND p.pronamespace = 'public'::regnamespace
                   AND p.prosecdef
                   AND r.rolname = 'socksdeck_protocol_configurator'
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_protocol_configurator'
                   AND rolbypassrls AND NOT rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND NOT pg_has_role('socksdeck_runtime', 'socksdeck_protocol_configurator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_protocol_configurator', 'MEMBER')
            AND NOT has_schema_privilege('socksdeck_protocol_configurator', 'public', 'CREATE')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_protocol_config_snapshot()'), 'EXECUTE')
            AND to_regprocedure('public.socksdeck_get_protocol_client_credential(uuid)') IS NOT NULL
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_get_protocol_client_credential(uuid)'), 'EXECUTE')
            AND EXISTS (
                SELECT 1 FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname = 'socksdeck_get_protocol_client_credential'
                   AND p.pronamespace = 'public'::regnamespace
                   AND p.prosecdef
                   AND r.rolname = 'socksdeck_protocol_configurator'
            )
            AND has_table_privilege('socksdeck_protocol_configurator',
                to_regclass('public.socksdeck_protocol_clients'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_runtime',
                to_regclass('public.socksdeck_protocol_clients'), 'SELECT')
            AND has_column_privilege('socksdeck_runtime',
                'public.socksdeck_protocol_clients', 'display_name', 'SELECT')
            AND NOT has_column_privilege('socksdeck_runtime',
                'public.socksdeck_protocol_clients', 'credential_protected', 'SELECT')
            AND has_column_privilege('socksdeck_runtime',
                'public.socksdeck_protocol_clients', 'credential_protected', 'INSERT')
            AND has_column_privilege('socksdeck_runtime',
                'public.socksdeck_protocol_clients', 'credential_protected', 'UPDATE')
            AND to_regclass('public.socksdeck_node_enrollment_tokens') IS NOT NULL
            AND to_regclass('public.socksdeck_tenant_audit') IS NOT NULL
            AND to_regclass('public.ux_socksdeck_node_enrollment_active_name') IS NOT NULL
            AND to_regclass('public.ux_socksdeck_nodes_agent_key_fingerprint') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_constraint
                 WHERE conname = 'ck_socksdeck_node_agent_key_pair'
                   AND conrelid = to_regclass('public.socksdeck_nodes')
            )
            AND EXISTS (
                SELECT 1 FROM pg_class
                 WHERE oid = to_regclass('public.socksdeck_nodes')
                   AND relrowsecurity AND relforcerowsecurity
            )
            AND EXISTS (
                SELECT 1 FROM pg_class
                 WHERE oid = to_regclass('public.socksdeck_node_enrollment_tokens')
                   AND relrowsecurity AND relforcerowsecurity
            )
            AND EXISTS (
                SELECT 1 FROM pg_policies
                 WHERE schemaname = 'public' AND tablename = 'socksdeck_nodes'
                   AND policyname = 'socksdeck_node_tenant_scope'
            )
            AND EXISTS (
                SELECT 1 FROM pg_policies
                 WHERE schemaname = 'public' AND tablename = 'socksdeck_node_enrollment_tokens'
                   AND policyname = 'socksdeck_node_enrollment_tenant_scope'
            )
            AND EXISTS (
                SELECT 1 FROM pg_class
                 WHERE oid = to_regclass('public.socksdeck_tenant_audit')
                   AND relrowsecurity AND relforcerowsecurity
            )
            AND EXISTS (
                SELECT 1 FROM pg_policies
                 WHERE schemaname = 'public' AND tablename = 'socksdeck_tenant_audit'
                   AND policyname = 'socksdeck_tenant_audit_scope'
            )
            AND has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_tenant_audit'), 'SELECT')
            AND has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_tenant_audit'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_tenant_audit'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_tenant_audit'), 'DELETE')
            AND has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_nodes'), 'SELECT')
            AND has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_node_enrollment_tokens'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_nodes'), 'DELETE')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_node_enrollment_tokens'), 'DELETE')
            AND NOT has_table_privilege('socksdeck_identity_resolver', to_regclass('public.socksdeck_nodes'), 'SELECT')
            AND to_regprocedure('public.socksdeck_resolve_external_identity(character varying, character varying)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_list_active_memberships(character varying, character varying)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_bootstrap_local_owner(uuid, uuid, character varying, character varying, character varying, character varying)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_get_local_account_for_login(character varying)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_validate_local_session(uuid, character varying, character varying, uuid)') IS NOT NULL
            AND has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_host_service_audit'), 'INSERT')
            AND has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_host_service_audit'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_host_service_audit'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_host_service_audit'), 'DELETE')
            AND to_regprocedure('public.socksdeck_enroll_agent_node(bytea, character varying, character varying, character varying, character varying, bytea, character varying)') IS NOT NULL
            AND (
                SELECT count(*) = 2
                  FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname IN ('socksdeck_resolve_external_identity', 'socksdeck_list_active_memberships')
                   AND p.prosecdef
                   AND p.pronamespace = 'public'::regnamespace
                   AND r.rolname = 'socksdeck_identity_resolver'
            )
            AND NOT EXISTS (
                SELECT 1
                  FROM pg_proc AS p
                  JOIN pg_namespace AS n ON n.oid = p.pronamespace
                 WHERE n.nspname = 'public'
                   AND p.prosecdef
                   AND NOT EXISTS (
                       SELECT 1
                         FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS setting(value)
                        WHERE setting.value = 'search_path=pg_catalog, public, pg_temp'
                   )
            )
            AND NOT EXISTS (
                SELECT 1
                  FROM pg_namespace AS ns
                  CROSS JOIN LATERAL aclexplode(COALESCE(ns.nspacl, acldefault('n', ns.nspowner))) AS acl
                 WHERE ns.nspname = 'public'
                   AND acl.grantee = 0
                   AND acl.privilege_type = 'CREATE'
            )
            AND NOT EXISTS (
                SELECT 1
                  FROM pg_roles AS r
                 WHERE NOT r.rolsuper
                   AND r.rolname LIKE 'socksdeck!_%' ESCAPE '!'
                   AND r.rolname <> 'socksdeck_migrator'
                   AND has_schema_privilege(r.rolname, 'public', 'CREATE')
            )
            AND NOT has_schema_privilege('socksdeck_identity_resolver', 'public', 'CREATE')
            AND NOT has_schema_privilege('socksdeck_agent_enroller', 'public', 'CREATE')
            AND NOT has_schema_privilege('socksdeck_runtime', 'public', 'CREATE')
            AND NOT has_schema_privilege('socksdeck_api', 'public', 'CREATE')
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_identity_resolver'
                   AND rolbypassrls
                   AND NOT rolcanlogin
                   AND NOT rolsuper
                   AND NOT rolcreatedb
                   AND NOT rolcreaterole
                   AND NOT rolreplication
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_api'
                   AND rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_migrator'
                   AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
                   AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_runtime'
                   AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND has_schema_privilege('socksdeck_migrator', 'public', 'CREATE')
            AND pg_has_role('socksdeck_migrator', 'socksdeck_identity_resolver', 'MEMBER')
            AND pg_has_role('socksdeck_migrator', 'socksdeck_agent_enroller', 'MEMBER')
            AND pg_has_role('socksdeck_migrator', 'socksdeck_agent_authenticator', 'MEMBER')
            AND pg_has_role('socksdeck_migrator', 'socksdeck_local_authenticator', 'MEMBER')
            AND pg_has_role('socksdeck_migrator', 'socksdeck_proxy_configurator', 'MEMBER')
            AND pg_has_role('socksdeck_migrator', 'socksdeck_protocol_configurator', 'MEMBER')
            AND NOT EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_runtime' AND rolbypassrls
            )
            AND NOT EXISTS (
                SELECT 1
                  FROM pg_class AS c
                  JOIN pg_namespace AS n ON n.oid = c.relnamespace
                  JOIN pg_roles AS r ON r.oid = c.relowner
                 WHERE n.nspname = 'public'
                   AND r.rolname IN ('socksdeck_api', 'socksdeck_runtime')
                   AND c.relkind IN ('r', 'p', 'S', 'v', 'm', 'f')
            )
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_migrator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_identity_resolver', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_agent_enroller', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_agent_authenticator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_local_authenticator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_proxy_configurator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_protocol_configurator', 'MEMBER')
            AND NOT EXISTS (
                SELECT 1
                  FROM pg_roles AS r
                 WHERE r.rolname IN (
                     'pg_read_all_data', 'pg_write_all_data', 'pg_read_server_files',
                     'pg_write_server_files', 'pg_execute_server_program', 'pg_signal_backend',
                     'pg_monitor', 'pg_checkpoint', 'pg_create_subscription',
                     'pg_database_owner', 'pg_use_reserved_connections', 'pg_maintain'
                 )
                   AND pg_has_role('socksdeck_api', r.rolname, 'MEMBER')
            )
            AND NOT pg_has_role('socksdeck_runtime', 'socksdeck_identity_resolver', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_identity_resolver', 'MEMBER')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_external_identities'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_identity_resolver', to_regclass('public.socksdeck_tenants'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_identity_resolver', to_regclass('public.socksdeck_tenants'), 'DELETE')
            AND NOT has_table_privilege('socksdeck_identity_resolver', to_regclass('public.socksdeck_tenant_memberships'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_identity_resolver', to_regclass('public.socksdeck_tenant_memberships'), 'DELETE')
            AND NOT has_table_privilege('socksdeck_identity_resolver', to_regclass('public.socksdeck_external_identities'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_identity_resolver', to_regclass('public.socksdeck_external_identities'), 'DELETE')
            AND EXISTS (
                SELECT 1 FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname = 'socksdeck_enroll_agent_node'
                   AND p.pronamespace = 'public'::regnamespace
                   AND p.prosecdef
                   AND r.rolname = 'socksdeck_agent_enroller'
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_agent_enroller'
                   AND rolbypassrls AND NOT rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND NOT pg_has_role('socksdeck_runtime', 'socksdeck_agent_enroller', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_agent_enroller', 'MEMBER')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_enroll_agent_node(bytea, character varying, character varying, character varying, character varying, bytea, character varying)'),
                'EXECUTE')
            AND has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_node_enrollment_tokens'), 'SELECT')
            AND has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_node_enrollment_tokens'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_node_enrollment_tokens'), 'DELETE')
            AND NOT has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_nodes'), 'SELECT')
            AND has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_nodes'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_nodes'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_nodes'), 'DELETE')
            AND has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_tenant_audit'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_tenant_audit'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_tenant_audit'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_agent_enroller', to_regclass('public.socksdeck_tenant_audit'), 'DELETE')
            AND to_regclass('public.socksdeck_agent_request_nonces') IS NOT NULL
            AND to_regclass('public.ix_socksdeck_agent_request_nonces_expiry') IS NOT NULL
            AND to_regprocedure('public.socksdeck_get_agent_identity(uuid)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_record_agent_heartbeat(uuid, bytea)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_record_agent_telemetry(uuid, bytea, jsonb)') IS NOT NULL
            AND (
                SELECT count(*) = 3
                  FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname IN ('socksdeck_get_agent_identity', 'socksdeck_record_agent_heartbeat', 'socksdeck_record_agent_telemetry')
                   AND p.prosecdef
                   AND p.pronamespace = 'public'::regnamespace
                   AND r.rolname = 'socksdeck_agent_authenticator'
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_agent_authenticator'
                   AND rolbypassrls AND NOT rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND NOT pg_has_role('socksdeck_runtime', 'socksdeck_agent_authenticator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_agent_authenticator', 'MEMBER')
            AND NOT has_schema_privilege('socksdeck_agent_authenticator', 'public', 'CREATE')
            AND NOT has_schema_privilege('socksdeck_local_authenticator', 'public', 'CREATE')
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_local_authenticator'
                   AND rolbypassrls AND NOT rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND NOT pg_has_role('socksdeck_runtime', 'socksdeck_local_authenticator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_local_authenticator', 'MEMBER')
            AND (
                SELECT count(*) = 3
                  FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname IN ('socksdeck_bootstrap_local_owner', 'socksdeck_get_local_account_for_login', 'socksdeck_validate_local_session')
                   AND p.prosecdef
                   AND p.pronamespace = 'public'::regnamespace
                   AND r.rolname = 'socksdeck_local_authenticator'
            )
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_bootstrap_local_owner(uuid, uuid, character varying, character varying, character varying, character varying)'), 'EXECUTE')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_get_local_account_for_login(character varying)'), 'EXECUTE')
            AND has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_local_auth_bootstrap'), 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'account_id', 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'access_failed_count', 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'lockout_end_at', 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'password_hash', 'UPDATE')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'security_stamp', 'UPDATE')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_local_accounts'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_local_accounts'), 'INSERT')
            AND NOT has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'password_hash', 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'email_normalized', 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'is_enabled', 'SELECT')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'is_enabled', 'UPDATE')
            AND has_column_privilege('socksdeck_runtime', 'public.socksdeck_local_accounts', 'tenant_id', 'SELECT')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_validate_local_session(uuid, character varying, character varying, uuid)'), 'EXECUTE')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_get_agent_identity(uuid)'), 'EXECUTE')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_record_agent_heartbeat(uuid, bytea)'), 'EXECUTE')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_record_agent_telemetry(uuid, bytea, jsonb)'), 'EXECUTE')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_agent_request_nonces'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_agent_request_nonces'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_agent_request_nonces'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_runtime', to_regclass('public.socksdeck_agent_request_nonces'), 'DELETE')
            AND has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_nodes'), 'SELECT')
            AND has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_nodes'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_nodes'), 'DELETE')
            AND has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_agent_request_nonces'), 'SELECT')
            AND has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_agent_request_nonces'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_agent_request_nonces'), 'UPDATE')
            AND has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_agent_request_nonces'), 'DELETE')
            AND NOT has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_node_enrollment_tokens'), 'SELECT')
            AND has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_tenant_audit'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_tenant_audit'), 'SELECT')
            AND NOT has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_tenant_audit'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_agent_authenticator', to_regclass('public.socksdeck_tenant_audit'), 'DELETE')
            AND to_regclass('public.socksdeck_agent_commands') IS NOT NULL
            AND to_regclass('public.ux_socksdeck_nodes_tenant_node') IS NOT NULL
            AND to_regclass('public.ix_socksdeck_agent_commands_node_queue') IS NOT NULL
            AND EXISTS (
                SELECT 1 FROM pg_class
                 WHERE oid = to_regclass('public.socksdeck_agent_commands')
                   AND relrowsecurity AND relforcerowsecurity
            )
            AND EXISTS (
                SELECT 1 FROM pg_policies
                 WHERE schemaname = 'public' AND tablename = 'socksdeck_agent_commands'
                   AND policyname = 'socksdeck_agent_command_tenant_scope'
            )
            AND to_regprocedure('public.socksdeck_claim_agent_command(uuid, bytea)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_record_agent_command_result(uuid, bytea, uuid, bytea, character varying, character varying, jsonb)') IS NOT NULL
            AND (
                SELECT count(*) = 2
                  FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname IN ('socksdeck_claim_agent_command', 'socksdeck_record_agent_command_result')
                   AND p.prosecdef
                   AND p.pronamespace = 'public'::regnamespace
                   AND r.rolname = 'socksdeck_agent_authenticator'
            )
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_claim_agent_command(uuid, bytea)'), 'EXECUTE')
            AND has_function_privilege('socksdeck_runtime',
                to_regprocedure('public.socksdeck_record_agent_command_result(uuid, bytea, uuid, bytea, character varying, character varying, jsonb)'), 'EXECUTE')
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_agent_authenticator'
                   AND rolbypassrls AND NOT rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
            )
            AND NOT pg_has_role('socksdeck_runtime', 'socksdeck_agent_authenticator', 'MEMBER')
            AND NOT pg_has_role('socksdeck_api', 'socksdeck_agent_authenticator', 'MEMBER')
            AND NOT has_schema_privilege('socksdeck_agent_authenticator', 'public', 'CREATE')
            AND has_table_privilege('socksdeck_agent_authenticator',
                to_regclass('public.socksdeck_agent_commands'), 'SELECT')
            AND has_table_privilege('socksdeck_agent_authenticator',
                to_regclass('public.socksdeck_agent_commands'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_agent_authenticator',
                to_regclass('public.socksdeck_agent_commands'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_agent_authenticator',
                to_regclass('public.socksdeck_agent_commands'), 'DELETE')
            AND has_table_privilege('socksdeck_runtime',
                to_regclass('public.socksdeck_agent_commands'), 'SELECT')
            AND has_table_privilege('socksdeck_runtime',
                to_regclass('public.socksdeck_agent_commands'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_runtime',
                to_regclass('public.socksdeck_agent_commands'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_runtime',
                to_regclass('public.socksdeck_agent_commands'), 'DELETE')
            AND has_table_privilege('socksdeck_api',
                to_regclass('public.socksdeck_agent_commands'), 'SELECT')
            AND has_table_privilege('socksdeck_api',
                to_regclass('public.socksdeck_agent_commands'), 'INSERT')
            AND NOT has_table_privilege('socksdeck_api',
                to_regclass('public.socksdeck_agent_commands'), 'UPDATE')
            AND NOT has_table_privilege('socksdeck_api',
                to_regclass('public.socksdeck_agent_commands'), 'DELETE');
        """;

    public static async Task<bool> IsReadyAsync(
        DbConnection connection, CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(connection);
        await using var command = connection.CreateCommand();
        command.CommandText = ReadinessSql;
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }
}
