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
            AND to_regprocedure('public.socksdeck_resolve_external_identity(character varying, character varying)') IS NOT NULL
            AND to_regprocedure('public.socksdeck_list_active_memberships(character varying, character varying)') IS NOT NULL
            AND (
                SELECT count(*) = 2
                  FROM pg_proc AS p
                  JOIN pg_roles AS r ON r.oid = p.proowner
                 WHERE p.proname IN ('socksdeck_resolve_external_identity', 'socksdeck_list_active_memberships')
                   AND p.prosecdef
                   AND r.rolname = 'socksdeck_identity_resolver'
            )
            AND EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_identity_resolver'
                   AND rolbypassrls
                   AND NOT rolcanlogin
            )
            AND NOT EXISTS (
                SELECT 1 FROM pg_roles
                 WHERE rolname = 'socksdeck_runtime' AND rolbypassrls
            )
            AND NOT EXISTS (
                SELECT 1
                  FROM pg_auth_members AS membership
                  JOIN pg_roles AS granted_role ON granted_role.oid = membership.roleid
                  JOIN pg_roles AS member_role ON member_role.oid = membership.member
                 WHERE granted_role.rolname = 'socksdeck_identity_resolver'
                   AND member_role.rolname = 'socksdeck_runtime'
            );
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
