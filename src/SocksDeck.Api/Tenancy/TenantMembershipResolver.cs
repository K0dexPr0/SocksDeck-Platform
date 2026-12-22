using System.Data.Common;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tenancy;

/// <summary>An active tenant membership returned only for a validated external identity.</summary>
public sealed record TenantMembership(Guid TenantId, string Slug, string DisplayName, string Role);

/// <summary>
/// Resolves tenant membership using the exact validated OIDC issuer/subject pair.
/// A client-provided tenant ID is only a selector; it is never treated as authorization.
/// </summary>
public sealed class TenantMembershipResolver(ISocksDeckDbConnectionFactory connections)
{
    public async Task<IReadOnlyList<TenantMembership>> ListActiveAsync(
        string issuer, string subject, CancellationToken cancellationToken = default)
    {
        ValidateExternalIdentity(issuer, subject);
        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT tenant_id, slug, display_name, role
              FROM socksdeck_list_active_memberships(@issuer, @subject);
            """;
        Add(command, "issuer", issuer);
        Add(command, "subject", subject);
        return await ReadMembershipsAsync(command, cancellationToken);
    }

    public async Task<Guid> ResolveIdentityIdAsync(
        TenantDatabaseSession session, string issuer, string subject,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(session);
        ValidateExternalIdentity(issuer, subject);
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = "SELECT socksdeck_resolve_external_identity(@issuer, @subject);";
        Add(command, "issuer", issuer);
        Add(command, "subject", subject);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        return result is Guid identityId
            ? identityId
            : throw new InvalidOperationException("The validated external identity could not be resolved.");
    }

    public async Task<TenantDatabaseSession> OpenTenantSessionAsync(
        string issuer, string subject, Guid selectedTenantId,
        CancellationToken cancellationToken = default)
    {
        ValidateExternalIdentity(issuer, subject);
        if (selectedTenantId == Guid.Empty)
            throw new ArgumentException("A valid tenant selection is required.", nameof(selectedTenantId));

        var connection = await connections.OpenConnectionAsync(cancellationToken);
        DbTransaction? transaction = null;
        try
        {
            transaction = await connection.BeginTransactionAsync(cancellationToken);
            await using var command = connection.CreateCommand();
            command.Transaction = transaction;
            command.CommandText = """
                SELECT tenant_id, slug, display_name, role
                  FROM socksdeck_list_active_memberships(@issuer, @subject);
                """;
            Add(command, "issuer", issuer);
            Add(command, "subject", subject);
            var memberships = await ReadMembershipsAsync(command, cancellationToken);
            var selected = memberships.SingleOrDefault(item => item.TenantId == selectedTenantId);
            if (selected is null)
                throw new UnauthorizedAccessException("The authenticated identity has no active membership in the selected tenant.");

            await using var contextCommand = connection.CreateCommand();
            contextCommand.Transaction = transaction;
            contextCommand.CommandText = "SELECT set_config('socksdeck.tenant_id', @tenant_id, true);";
            Add(contextCommand, "tenant_id", selectedTenantId.ToString("D"));
            await contextCommand.ExecuteScalarAsync(cancellationToken);

            return new TenantDatabaseSession(connection, transaction, selected);
        }
        catch
        {
            try
            {
                if (transaction is not null)
                    await transaction.RollbackAsync(CancellationToken.None);
            }
            catch
            {
                // Preserve the setup failure; disposal below still closes the connection.
            }
            finally
            {
                try
                {
                    if (transaction is not null)
                        await transaction.DisposeAsync();
                }
                finally
                {
                    await connection.DisposeAsync();
                }
            }
            throw;
        }
    }

    private static async Task<IReadOnlyList<TenantMembership>> ReadMembershipsAsync(
        DbCommand command, CancellationToken cancellationToken)
    {
        var results = new List<TenantMembership>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new TenantMembership(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3)));
        }
        return results;
    }

    private static void ValidateExternalIdentity(string issuer, string subject)
    {
        if (string.IsNullOrWhiteSpace(issuer) || issuer.Length > 512 || issuer.Any(char.IsControl))
            throw new ArgumentException("A valid OIDC issuer claim is required.", nameof(issuer));
        if (string.IsNullOrWhiteSpace(subject) || subject.Length > 512 || subject.Any(char.IsControl))
            throw new ArgumentException("A valid OIDC subject claim is required.", nameof(subject));
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}

/// <summary>
/// Owns one transaction with transaction-local tenant context. Disposing without
/// explicit CommitAsync always rolls back, preventing context or writes leaking
/// through pooled connections.
/// </summary>
public sealed class TenantDatabaseSession : IAsyncDisposable
{
    private readonly DbConnection _connection;
    private readonly DbTransaction _transaction;
    private bool _completed;

    internal TenantDatabaseSession(
        DbConnection connection, DbTransaction transaction, TenantMembership membership)
    {
        _connection = connection;
        _transaction = transaction;
        Membership = membership;
    }

    public TenantMembership Membership { get; }
    public DbConnection Connection => _connection;
    public DbTransaction Transaction => _transaction;

    public async Task CommitAsync(CancellationToken cancellationToken = default)
    {
        if (_completed) throw new InvalidOperationException("The tenant database session is already completed.");
        await _transaction.CommitAsync(cancellationToken);
        _completed = true;
    }

    public async Task RollbackAsync(CancellationToken cancellationToken = default)
    {
        if (_completed) return;
        await _transaction.RollbackAsync(cancellationToken);
        _completed = true;
    }

    public async ValueTask DisposeAsync()
    {
        try
        {
            if (!_completed)
                await _transaction.RollbackAsync(CancellationToken.None);
        }
        finally
        {
            await _transaction.DisposeAsync();
            await _connection.DisposeAsync();
            _completed = true;
        }
    }
}
