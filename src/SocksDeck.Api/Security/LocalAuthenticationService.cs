using System.Data.Common;
using System.Net.Mail;
using System.Security.Claims;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Identity;
using Npgsql;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Security;

public sealed record LocalPasswordSubject(Guid AccountId);
public sealed record LocalAuthenticatedIdentity(
    Guid AccountId, string Issuer, string Subject, Guid SecurityStamp);
public sealed record LocalOwnerBootstrapResult(Guid InstallationId, Guid AccountId, string Issuer, Guid SecurityStamp);
public sealed record LocalOwnerContext(Guid TenantId, string Issuer, string Subject);

public static partial class LocalAuthenticationInputValidator
{
    private static readonly Regex TenantSlugPattern = new(
        "^[a-z0-9]([a-z0-9-]{1,61}[a-z0-9])$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    public static bool TryNormalizeEmail(string? value, out string normalized)
    {
        normalized = string.Empty;
        if (string.IsNullOrWhiteSpace(value) || value.Length > 320 ||
            value.Any(char.IsControl) || value.Any(char.IsWhiteSpace))
            return false;

        try
        {
            var address = new MailAddress(value.Trim());
            if (!string.Equals(address.Address, value.Trim(), StringComparison.Ordinal) ||
                address.Address.Count(character => character == '@') != 1)
                return false;

            normalized = address.Address.ToLowerInvariant();
            return normalized.Length is >= 3 and <= 320;
        }
        catch (FormatException)
        {
            return false;
        }
    }

    public static bool IsPasswordAcceptable(string? password) =>
        !string.IsNullOrEmpty(password) &&
        password.Length is >= 12 and <= 128 &&
        !password.Any(char.IsControl);

    public static bool IsTenantSlugAcceptable(string? slug) =>
        !string.IsNullOrWhiteSpace(slug) &&
        slug.Length is >= 3 and <= 63 &&
        TenantSlugPattern.IsMatch(slug);

    public static bool IsTenantDisplayNameAcceptable(string? value) =>
        !string.IsNullOrWhiteSpace(value) &&
        value.Trim().Length is >= 1 and <= 160 &&
        !value.Any(char.IsControl);
}

/// <summary>
/// Local password authentication for a standalone SocksDeck installation.
/// It returns the same issuer/subject identity contract consumed by the existing
/// tenant membership resolver; it never creates tenant claims from client input.
/// </summary>
public sealed class LocalAuthenticationService(
    ISocksDeckDbConnectionFactory connections,
    IPasswordHasher<LocalPasswordSubject> passwordHasher)
{
    private const int MaximumFailedAttempts = 5;
    private static readonly TimeSpan LockoutDuration = TimeSpan.FromMinutes(15);
    private readonly string _dummyHash = passwordHasher.HashPassword(
        new LocalPasswordSubject(Guid.Empty), "SocksDeck dummy password timing value");

    public async Task<bool> IsBootstrapAvailableAsync(CancellationToken cancellationToken = default)
    {
        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT owner_account_id IS NULL
              FROM socksdeck_local_auth_bootstrap
             WHERE singleton = TRUE;
            """;
        var result = await command.ExecuteScalarAsync(cancellationToken);
        return result is true;
    }

    public async Task<LocalOwnerBootstrapResult> BootstrapOwnerAsync(
        string email, string password, string tenantSlug, string tenantDisplayName,
        CancellationToken cancellationToken = default)
    {
        if (!LocalAuthenticationInputValidator.TryNormalizeEmail(email, out var normalizedEmail))
            throw new ArgumentException("A valid email address is required.", nameof(email));
        if (!LocalAuthenticationInputValidator.IsPasswordAcceptable(password))
            throw new ArgumentException("The initial password must contain 12–128 characters.", nameof(password));
        if (!LocalAuthenticationInputValidator.IsTenantSlugAcceptable(tenantSlug))
            throw new ArgumentException("The tenant slug is invalid.", nameof(tenantSlug));
        if (!LocalAuthenticationInputValidator.IsTenantDisplayNameAcceptable(tenantDisplayName))
            throw new ArgumentException("The tenant display name is invalid.", nameof(tenantDisplayName));

        var accountId = Guid.NewGuid();
        var identityId = Guid.NewGuid();
        var passwordHash = passwordHasher.HashPassword(
            new LocalPasswordSubject(accountId), password);

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT installation_id, account_id, issuer
              FROM socksdeck_bootstrap_local_owner(
                @account_id, @identity_id, @email, @password_hash, @tenant_slug, @tenant_name);
            """;
        Add(command, "account_id", accountId);
        Add(command, "identity_id", identityId);
        Add(command, "email", normalizedEmail);
        Add(command, "password_hash", passwordHash);
        Add(command, "tenant_slug", tenantSlug);
        Add(command, "tenant_name", tenantDisplayName);

        try
        {
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                throw new InvalidOperationException("Local owner bootstrap did not return its installation identity.");

            var installationId = reader.GetGuid(0);
            var createdAccountId = reader.GetGuid(1);
            var createdIssuer = reader.GetString(2);
            await reader.DisposeAsync();

            await using var stampCommand = connection.CreateCommand();
            Add(stampCommand, "account_id", createdAccountId);
            stampCommand.CommandText = """
                SELECT security_stamp
                  FROM socksdeck_local_accounts
                 WHERE account_id = @account_id;
                """;
            var stamp = await stampCommand.ExecuteScalarAsync(cancellationToken);
            if (stamp is not Guid securityStamp || securityStamp == Guid.Empty)
                throw new InvalidOperationException("The new local account security stamp could not be loaded.");

            return new LocalOwnerBootstrapResult(
                installationId, createdAccountId, createdIssuer, securityStamp);
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.ObjectNotInPrerequisiteState)
        {
            throw new LocalOwnerBootstrapCompletedException();
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            throw new LocalOwnerBootstrapConflictException();
        }
    }

    public async Task<LocalAuthenticatedIdentity?> AuthenticateAsync(
        string? email, string? password, CancellationToken cancellationToken = default)
    {
        if (!LocalAuthenticationInputValidator.TryNormalizeEmail(email, out var normalizedEmail) ||
            string.IsNullOrEmpty(password) || password.Length > 1024)
        {
            _ = passwordHasher.VerifyHashedPassword(
                new LocalPasswordSubject(Guid.Empty), _dummyHash, password ?? string.Empty);
            return null;
        }

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = """
            SELECT account_id, password_hash, security_stamp, is_enabled,
                   lockout_end_at, issuer, subject
              FROM socksdeck_get_local_account_for_login(@email);
            """;
        Add(command, "email", normalizedEmail);

        Guid accountId;
        string storedHash;
        Guid securityStamp;
        bool enabled;
        DateTimeOffset? lockoutEnd;
        string issuer;
        string subject;

        await using (var reader = await command.ExecuteReaderAsync(cancellationToken))
        {
            if (!await reader.ReadAsync(cancellationToken))
            {
                _ = passwordHasher.VerifyHashedPassword(
                    new LocalPasswordSubject(Guid.Empty), _dummyHash, password);
                await transaction.CommitAsync(cancellationToken);
                return null;
            }

            accountId = reader.GetGuid(0);
            storedHash = reader.GetString(1);
            securityStamp = reader.GetGuid(2);
            enabled = reader.GetBoolean(3);
            lockoutEnd = reader.IsDBNull(4) ? null : reader.GetFieldValue<DateTimeOffset>(4);
            issuer = reader.GetString(5);
            subject = reader.GetString(6);
        }

        if (!enabled || (lockoutEnd.HasValue && lockoutEnd.Value > DateTimeOffset.UtcNow))
        {
            _ = passwordHasher.VerifyHashedPassword(
                new LocalPasswordSubject(accountId), storedHash, password);
            await transaction.CommitAsync(cancellationToken);
            return null;
        }

        var verification = passwordHasher.VerifyHashedPassword(
            new LocalPasswordSubject(accountId), storedHash, password);
        if (verification == PasswordVerificationResult.Failed)
        {
            await using var failed = connection.CreateCommand();
            failed.Transaction = transaction;
            failed.CommandText = """
                UPDATE socksdeck_local_accounts
                   SET access_failed_count = CASE
                         WHEN lockout_end_at IS NOT NULL AND lockout_end_at <= now() THEN 1
                         ELSE LEAST(access_failed_count + 1, 1000000)
                       END,
                       lockout_end_at = CASE
                         WHEN CASE
                           WHEN lockout_end_at IS NOT NULL AND lockout_end_at <= now() THEN 1
                           ELSE access_failed_count + 1
                         END >= @maximum_attempts
                         THEN now() + @lockout_duration
                         ELSE NULL
                       END,
                       updated_at = now()
                 WHERE account_id = @account_id;
                """;
            Add(failed, "maximum_attempts", MaximumFailedAttempts);
            Add(failed, "lockout_duration", LockoutDuration);
            Add(failed, "account_id", accountId);
            await failed.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return null;
        }

        await using var success = connection.CreateCommand();
        success.Transaction = transaction;
        success.CommandText = """
            UPDATE socksdeck_local_accounts
               SET password_hash = @password_hash,
                   access_failed_count = 0,
                   lockout_end_at = NULL,
                   last_login_at = now(),
                   updated_at = now()
             WHERE account_id = @account_id;
            """;
        var updatedHash = verification == PasswordVerificationResult.SuccessRehashNeeded
            ? passwordHasher.HashPassword(new LocalPasswordSubject(accountId), password)
            : storedHash;
        Add(success, "password_hash", updatedHash);
        Add(success, "account_id", accountId);
        await success.ExecuteNonQueryAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);

        return new LocalAuthenticatedIdentity(accountId, issuer, subject, securityStamp);
    }

    public async Task<LocalOwnerContext?> GetLocalOwnerContextAsync(
        CancellationToken cancellationToken = default)
    {
        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT tenant_id, issuer, subject
              FROM socksdeck_get_local_owner_context();
            """;
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return null;

        return new LocalOwnerContext(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2));
    }

    public async Task<bool> ValidateSessionAsync(
        string subject, string securityStamp, CancellationToken cancellationToken = default)
    {
        if (!Guid.TryParse(subject, out var accountId) ||
            !Guid.TryParse(securityStamp, out var stamp))
            return false;

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT EXISTS (
                SELECT 1
                  FROM socksdeck_local_accounts
                 WHERE account_id = @account_id
                   AND security_stamp = @security_stamp
                   AND is_enabled = TRUE
            );
            """;
        Add(command, "account_id", accountId);
        Add(command, "security_stamp", stamp);
        return await command.ExecuteScalarAsync(cancellationToken) is true;
    }

    public async Task RevokeAllSessionsAsync(
        Guid accountId, CancellationToken cancellationToken = default)
    {
        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            UPDATE socksdeck_local_accounts
               SET security_stamp = gen_random_uuid(),
                   access_failed_count = 0,
                   lockout_end_at = NULL,
                   updated_at = now()
             WHERE account_id = @account_id;
            """;
        Add(command, "account_id", accountId);
        if (await command.ExecuteNonQueryAsync(cancellationToken) != 1)
            throw new InvalidOperationException("The local account does not exist.");
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}

public sealed class LocalOwnerBootstrapCompletedException()
    : Exception("The local owner bootstrap has already been completed.");

public sealed class LocalOwnerBootstrapConflictException()
    : Exception("The local owner bootstrap conflicts with an existing account or tenant.");
