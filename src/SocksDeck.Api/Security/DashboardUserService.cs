using System.Data.Common;
using Microsoft.AspNetCore.Identity;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Security;

public sealed record DashboardUser(
    Guid AccountId,
    string Email,
    bool IsEnabled,
    int MaxConnections,
    long DataQuotaBytes,
    long UsedBytes,
    DateTimeOffset QuotaUpdatedAt,
    DateTimeOffset CreatedAt);

public sealed record DashboardQuotaUpdateRequest(int MaxConnections, long DataQuotaBytes);

public sealed record DashboardPasswordUpdateRequest(string NewPassword);

/// <summary>
/// Dashboard user and quota management — uses raw ADO.NET via TenantDatabaseSession.
/// </summary>
public sealed class DashboardUserService
{
    private readonly IPasswordHasher<LocalPasswordSubject> _passwordHasher;

    public DashboardUserService(IPasswordHasher<LocalPasswordSubject> passwordHasher)
    {
        _passwordHasher = passwordHasher;
    }

    public async Task<IReadOnlyList<DashboardUser>> ListAsync(
        TenantDatabaseSession session, CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = @"
            SELECT 
                a.account_id,
                a.email_normalized,
                a.is_enabled,
                COALESCE(q.max_connections, 10) AS max_connections,
                COALESCE(q.data_quota_bytes, 0) AS data_quota_bytes,
                COALESCE(q.used_bytes, 0) AS used_bytes,
                q.updated_at,
                a.created_at
            FROM public.vw_dashboard_user_quotas a;
            ";
        var result = new List<DashboardUser>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            result.Add(new DashboardUser(
                reader.GetGuid(0),
                reader.GetString(1),
                reader.GetBoolean(2),
                reader.GetInt32(3),
                reader.IsDBNull(4) ? 0L : reader.GetInt64(4),
                reader.IsDBNull(5) ? 0L : reader.GetInt64(5),
                reader.IsDBNull(6) ? DateTimeOffset.UtcNow : reader.GetFieldValue<DateTimeOffset>(6),
                reader.GetFieldValue<DateTimeOffset>(7)));
        }
        return result;
    }

    public async Task UpdateQuotaAsync(
        TenantDatabaseSession session, Guid userId, DashboardQuotaUpdateRequest request,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = @"
            INSERT INTO public.socksdeck_user_quotas (tenant_id, user_id, max_connections, data_quota_bytes, used_bytes, updated_at)
            VALUES (@tenant_id, @user_id, @max_connections, @data_quota_bytes, 0, now())
            ON CONFLICT (tenant_id, user_id) 
            DO UPDATE SET max_connections = @max_connections,
                          data_quota_bytes = @data_quota_bytes,
                          updated_at = now();
            ";
        Add(command, "tenant_id", session.Membership.TenantId);
        Add(command, "user_id", userId);
        Add(command, "max_connections", request.MaxConnections);
        Add(command, "data_quota_bytes", request.DataQuotaBytes);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task ResetPasswordAsync(
        TenantDatabaseSession session, Guid userId, DashboardPasswordUpdateRequest request,
        CancellationToken cancellationToken = default)
    {
        var passwordHash = _passwordHasher.HashPassword(
            new LocalPasswordSubject(userId),
            request.NewPassword);

        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = @"
            UPDATE public.socksdeck_local_accounts
               SET password_hash = @password_hash,
                   security_stamp = @security_stamp,
                   updated_at = now()
             WHERE account_id = @user_id
               AND tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid;
            ";
        Add(command, "password_hash", passwordHash);
        Add(command, "security_stamp", Guid.NewGuid().ToString("N"));
        Add(command, "user_id", userId);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
