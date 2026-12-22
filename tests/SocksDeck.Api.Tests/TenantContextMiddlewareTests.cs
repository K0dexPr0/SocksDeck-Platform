using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Tests;

internal static class TenantContextMiddlewareTests
{
    public static async Task RunAsync(
        TenantMembershipResolver resolver, Guid authorizedTenantId, Guid otherTenantId, string viewerSubject)
    {
        var requestContext = new TenantRequestContext();
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddSocksDeckTenantAuthorization();
        services.AddSingleton(requestContext);
        using var provider = services.BuildServiceProvider();
        using var scope = provider.CreateScope();
        var authorization = scope.ServiceProvider.GetRequiredService<IAuthorizationService>();
        var noTenantPrincipal = CreateContext("user-alpha", null).User;
        var noContextAuthorization = await authorization.AuthorizeAsync(noTenantPrincipal, null,
            TenantAuthorizationServiceCollectionExtensions.ManagePolicyName);
        Check(!noContextAuthorization.Succeeded,
            "authenticated identity without a resolved tenant context is denied by role policies");

        var nextCalled = false;
        var middleware = new TenantContextMiddleware(async httpContext =>
        {
            nextCalled = true;
            if (httpContext.Request.Path.StartsWithSegments("/api/v1/tenant"))
            {
                Check(requestContext.IsResolved, "tenant context exists before endpoint authorization and execution");
                Check(requestContext.Membership.TenantId == authorizedTenantId,
                    "middleware binds the database-verified tenant membership");

                var read = await authorization.AuthorizeAsync(httpContext.User, null,
                    TenantAuthorizationServiceCollectionExtensions.ReadPolicyName);
                Check(read.Succeeded, "active tenant member can pass the database-backed read policy");

                var subject = httpContext.User.FindFirst("sub")?.Value;
                var operate = await authorization.AuthorizeAsync(httpContext.User, null,
                    TenantAuthorizationServiceCollectionExtensions.OperatePolicyName);
                var manage = await authorization.AuthorizeAsync(httpContext.User, null,
                    TenantAuthorizationServiceCollectionExtensions.ManagePolicyName);

                if (subject == viewerSubject)
                {
                    Check(!operate.Succeeded && !manage.Succeeded,
                        "viewer is denied operate and manage policies despite being authenticated");
                }
                else
                {
                    Check(operate.Succeeded && manage.Succeeded,
                        "owner passes operate and manage policies");
                }
            }
            else
            {
                Check(!requestContext.IsResolved, "non-tenant endpoints do not receive tenant context");
            }
        });

        var authorized = CreateContext("user-alpha", authorizedTenantId);
        await middleware.InvokeAsync(authorized, resolver, requestContext);
        Check(nextCalled && authorized.Response.StatusCode == StatusCodes.Status200OK,
            "authorized tenant request reaches the endpoint");
        Check(!requestContext.IsResolved, "request-scoped tenant context is cleared after endpoint completion");

        nextCalled = false;
        var viewer = CreateContext(viewerSubject, authorizedTenantId);
        await middleware.InvokeAsync(viewer, resolver, requestContext);
        Check(nextCalled && viewer.Response.StatusCode == StatusCodes.Status200OK,
            "viewer can enter a read-protected tenant endpoint");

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
        Console.WriteLine("Tenant context middleware tests passed (401/400/403, DB-backed RBAC, context order and cleanup).");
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
