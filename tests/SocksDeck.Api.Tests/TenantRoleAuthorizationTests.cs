using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Authorization.Infrastructure;
using Microsoft.Extensions.DependencyInjection;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Tests;

internal static class TenantRoleAuthorizationTests
{
    public static void Run()
    {
        Check(TenantRolePolicyEvaluator.IsAllowed("owner", TenantPermission.Read), "owner can read");
        Check(TenantRolePolicyEvaluator.IsAllowed("owner", TenantPermission.Operate), "owner can operate");
        Check(TenantRolePolicyEvaluator.IsAllowed("owner", TenantPermission.Manage), "owner can manage");
        Check(TenantRolePolicyEvaluator.IsAllowed("admin", TenantPermission.Manage), "admin can manage tenant resources");
        Check(TenantRolePolicyEvaluator.IsAllowed("operator", TenantPermission.Operate), "operator can operate");
        Check(!TenantRolePolicyEvaluator.IsAllowed("operator", TenantPermission.Manage), "operator cannot manage tenant membership");
        Check(TenantRolePolicyEvaluator.IsAllowed("viewer", TenantPermission.Read), "viewer can read");
        Check(!TenantRolePolicyEvaluator.IsAllowed("viewer", TenantPermission.Operate), "viewer cannot operate");
        Check(!TenantRolePolicyEvaluator.IsAllowed("unknown", TenantPermission.Read), "unknown roles are denied");
        Check(!TenantRolePolicyEvaluator.IsAllowed("Owner", TenantPermission.Manage), "role matching is exact and case-sensitive");

        var services = new ServiceCollection();
        services.AddLogging();
        services.AddSocksDeckTenantAuthorization();
        using var provider = services.BuildServiceProvider();
        var options = provider.GetRequiredService<Microsoft.Extensions.Options.IOptions<AuthorizationOptions>>().Value;
        Check(HasRequirement(options.GetPolicy(TenantAuthorizationServiceCollectionExtensions.ReadPolicyName), TenantPermission.Read),
            "read policy requires database-backed read role");
        Check(HasRequirement(options.GetPolicy(TenantAuthorizationServiceCollectionExtensions.OperatePolicyName), TenantPermission.Operate),
            "operate policy requires database-backed operator role");
        Check(HasRequirement(options.GetPolicy(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName), TenantPermission.Manage),
            "manage policy requires database-backed owner/admin role");

        Console.WriteLine("Tenant role authorization tests passed (owner/admin/operator/viewer least-privilege matrix).");
    }

    private static bool HasRequirement(AuthorizationPolicy? policy, TenantPermission permission) =>
        policy?.Requirements.OfType<TenantRoleRequirement>().Any(item => item.Permission == permission) == true;

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"Tenant role authorization test failed: {description}.");
    }
}
