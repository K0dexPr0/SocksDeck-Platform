using System.Data.Common;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Tenancy;

/// <summary>
/// Resolves and holds a transaction-scoped tenant session for /api/v1/tenant requests.
/// It runs after authentication and before authorization so role policies use DB-backed membership.
/// </summary>
public sealed class TenantContextMiddleware(RequestDelegate next)
{
    public const string TenantHeaderName = "X-SocksDeck-Tenant";
    private const string TenantPath = "/api/v1/tenant";

    public async Task InvokeAsync(
        HttpContext context,
        TenantMembershipResolver resolver,
        TenantRequestContext tenantContext)
    {
        if (!context.Request.Path.StartsWithSegments(TenantPath))
        {
            await next(context);
            return;
        }

        if (context.User.Identity?.IsAuthenticated != true)
        {
            await WriteErrorAsync(context, StatusCodes.Status401Unauthorized, "authentication_required");
            return;
        }

        var issuer = context.User.FindFirst("iss")?.Value;
        var subject = context.User.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
        {
            await WriteErrorAsync(context, StatusCodes.Status401Unauthorized, "validated_identity_claims_required");
            return;
        }

        var requestedTenant = context.Request.Headers[TenantHeaderName].ToString();
        if (!Guid.TryParseExact(requestedTenant, "D", out var tenantId) || tenantId == Guid.Empty)
        {
            await WriteErrorAsync(context, StatusCodes.Status400BadRequest, "valid_tenant_selection_required");
            return;
        }

        TenantDatabaseSession session;
        try
        {
            session = await resolver.OpenTenantSessionAsync(
                issuer, subject, tenantId, context.RequestAborted);
        }
        catch (UnauthorizedAccessException)
        {
            await WriteErrorAsync(context, StatusCodes.Status403Forbidden, "active_tenant_membership_required");
            return;
        }
        catch (ArgumentException)
        {
            await WriteErrorAsync(context, StatusCodes.Status401Unauthorized, "validated_identity_claims_required");
            return;
        }
        catch (DbException)
        {
            await WriteErrorAsync(context, StatusCodes.Status503ServiceUnavailable, "tenant_context_unavailable");
            return;
        }
        catch (TimeoutException)
        {
            await WriteErrorAsync(context, StatusCodes.Status503ServiceUnavailable, "tenant_context_unavailable");
            return;
        }

        await using (session)
        {
            tenantContext.Set(session);
            try
            {
                await next(context);
            }
            finally
            {
                tenantContext.Clear();
            }
        }
    }

    private static async Task WriteErrorAsync(HttpContext context, int statusCode, string code)
    {
        context.Response.StatusCode = statusCode;
        await context.Response.WriteAsJsonAsync(new { error = code }, context.RequestAborted);
    }
}
