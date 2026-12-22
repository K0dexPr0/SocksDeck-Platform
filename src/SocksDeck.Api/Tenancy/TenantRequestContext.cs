using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Tenancy;

/// <summary>Request-scoped tenant context populated only by TenantContextMiddleware.</summary>
public sealed class TenantRequestContext
{
    private TenantDatabaseSession? _session;

    public bool IsResolved => _session is not null;

    public TenantMembership Membership =>
        _session?.Membership ?? throw new InvalidOperationException("Tenant context has not been resolved for this request.");

    public TenantDatabaseSession DatabaseSession =>
        _session ?? throw new InvalidOperationException("Tenant database session is not available for this request.");

    internal void Set(TenantDatabaseSession session)
    {
        ArgumentNullException.ThrowIfNull(session);
        if (_session is not null)
            throw new InvalidOperationException("Tenant context has already been initialized for this request.");
        _session = session;
    }

    internal void Clear() => _session = null;
}
