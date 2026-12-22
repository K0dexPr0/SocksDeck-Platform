using Microsoft.AspNetCore.Authorization;

namespace SocksDeck.Api.Tenancy;

public enum TenantPermission
{
    Read,
    Operate,
    Manage
}

public sealed record TenantRoleRequirement(TenantPermission Permission) : IAuthorizationRequirement;

public sealed class TenantRoleAuthorizationHandler(TenantRequestContext tenantContext)
    : AuthorizationHandler<TenantRoleRequirement>
{
    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context, TenantRoleRequirement requirement)
    {
        if (context.User.Identity?.IsAuthenticated == true &&
            tenantContext.IsResolved &&
            TenantRolePolicyEvaluator.IsAllowed(tenantContext.Membership.Role, requirement.Permission))
        {
            context.Succeed(requirement);
        }

        return Task.CompletedTask;
    }
}

public static class TenantRolePolicyEvaluator
{
    public static bool IsAllowed(string role, TenantPermission permission) =>
        permission switch
        {
            TenantPermission.Read => role is "owner" or "admin" or "operator" or "viewer",
            TenantPermission.Operate => role is "owner" or "admin" or "operator",
            TenantPermission.Manage => role is "owner" or "admin",
            _ => false
        };
}

public static class TenantAuthorizationServiceCollectionExtensions
{
    public const string ReadPolicyName = "SocksDeckTenantRead";
    public const string OperatePolicyName = "SocksDeckTenantOperate";
    public const string ManagePolicyName = "SocksDeckTenantManage";

    public static IServiceCollection AddSocksDeckTenantAuthorization(this IServiceCollection services)
    {
        services.AddScoped<TenantRequestContext>();
        services.AddScoped<IAuthorizationHandler, TenantRoleAuthorizationHandler>();
        services.AddAuthorization(options =>
        {
            options.AddPolicy(ReadPolicyName, policy =>
                policy.RequireAuthenticatedUser().RequireClaim("sub")
                    .AddRequirements(new TenantRoleRequirement(TenantPermission.Read)));
            options.AddPolicy(OperatePolicyName, policy =>
                policy.RequireAuthenticatedUser().RequireClaim("sub")
                    .AddRequirements(new TenantRoleRequirement(TenantPermission.Operate)));
            options.AddPolicy(ManagePolicyName, policy =>
                policy.RequireAuthenticatedUser().RequireClaim("sub")
                    .AddRequirements(new TenantRoleRequirement(TenantPermission.Manage)));
        });
        return services;
    }
}
