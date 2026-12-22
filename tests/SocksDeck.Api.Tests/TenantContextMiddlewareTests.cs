using System.Security.Claims;
using Microsoft.AspNetCore.Http;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Tests;

internal static class TenantContextMiddlewareTests
{
    public static async Task RunAsync(
        TenantMembershipResolver resolver, Guid authorizedTenantId, Guid otherTenantId)
    {
        var requestContext = new TenantRequestContext();
        var nextCalled = false;
        var middleware = new TenantContextMiddleware(httpContext =>
        {
            nextCalled = true;
            if (httpContext.Request.Path.StartsWithSegments("/api/v1/tenant"))
            {
                Check(requestContext.IsResolved, "tenant context exists before endpoint authorization and execution");
                Check(requestContext.Membership.TenantId == authorizedTenantId,
                    "middleware binds the database-verified tenant membership");
            }
            else
            {
                Check(!requestContext.IsResolved, "non-tenant endpoints do not receive tenant context");
            }
            return Task.CompletedTask;
        });

        var authorized = CreateContext("user-alpha", authorizedTenantId);
        await middleware.InvokeAsync(authorized, resolver, requestContext);
        Check(nextCalled && authorized.Response.StatusCode == StatusCodes.Status200OK,
            "authorized tenant request reaches the endpoint");
        Check(!requestContext.IsResolved, "request-scoped tenant context is cleared after endpoint completion");

        nextCalled = false;
        var crossTenant = CreateContext("user-alpha", otherTenantId);
        await middleware.InvokeAsync(crossTenant, resolver, requestContext);
        Check(!nextCalled && crossTenant.Response.StatusCode == StatusCodes.Status403Forbidden,
            "tenant UUID guessing is rejected before endpoint execution");

        nextCalled = false;
        var missingSelection = CreateContext("user-alpha", null);
        await middleware.InvokeAsync(missingSelection, resolver, requestContext);
        Check(!nextCalled && missingSelection.Response.StatusCode == StatusCodes.Status400BadRequest,
            "missing tenant selection is rejected");

        nextCalled = false;
        var unauthenticated = new DefaultHttpContext();
        unauthenticated.Request.Path = "/api/v1/tenant/context";
        await middleware.InvokeAsync(unauthenticated, resolver, requestContext);
        Check(!nextCalled && unauthenticated.Response.StatusCode == StatusCodes.Status401Unauthorized,
            "unauthenticated tenant requests are rejected");

        nextCalled = false;
        var unrelatedPath = new DefaultHttpContext();
        unrelatedPath.Request.Path = "/health/live";
        await middleware.InvokeAsync(unrelatedPath, resolver, requestContext);
        Check(nextCalled && unrelatedPath.Response.StatusCode == StatusCodes.Status200OK,
            "non-tenant endpoints bypass tenant resolution");
        Console.WriteLine("Tenant context middleware tests passed (401/400/403 handling, pre-authorization context and cleanup).");
    }

    private static DefaultHttpContext CreateContext(string subject, Guid? tenantId)
    {
        var context = new DefaultHttpContext();
        context.Request.Path = "/api/v1/tenant/context";
        if (tenantId.HasValue)
            context.Request.Headers[TenantContextMiddleware.TenantHeaderName] = tenantId.Value.ToString("D");
        context.User = new ClaimsPrincipal(new ClaimsIdentity(
        [
            new Claim("iss", "https://id.example.test/"),
            new Claim("sub", subject)
        ], "integration-test"));
        return context;
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"Tenant context middleware test failed: {description}.");
    }
}
