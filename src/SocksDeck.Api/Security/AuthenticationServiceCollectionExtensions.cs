using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Identity;
using Microsoft.IdentityModel.Tokens;

namespace SocksDeck.Api.Security;

public sealed record AuthenticationConfigurationStatus(bool Configured);

public static class SocksDeckAuthenticationExtensions
{
    public const string AuthorityKey = "SocksDeck:Authentication:Authority";
    public const string AudienceKey = "SocksDeck:Authentication:Audience";
    public const string PolicyName = "SocksDeckAuthenticated";
    public const string PlatformHostReadPolicyName = "SocksDeckPlatformHostRead";
    public const string PlatformHostReadClaim = "socksdeck:platform:host.read";
    public const string SelectorScheme = "SocksDeckSelector";
    public const string LocalCookieScheme = "SocksDeckLocalCookie";
    public const string LocalCookieName = "__Host-SocksDeck.Session";
    public const string CsrfCookieName = "__Host-SocksDeck.Csrf";
    public const string CsrfHeaderName = "X-SocksDeck-CSRF";

    private static readonly string[] AllowedAlgorithms =
    [
        SecurityAlgorithms.RsaSha256,
        SecurityAlgorithms.EcdsaSha256,
        SecurityAlgorithms.RsaSsaPssSha256
    ];

    public static IServiceCollection AddSocksDeckAuthentication(
        this IServiceCollection services, IConfiguration configuration)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(configuration);

        var authority = configuration[AuthorityKey];
        var audience = configuration[AudienceKey];
        var hasAuthority = !string.IsNullOrWhiteSpace(authority);
        var hasAudience = !string.IsNullOrWhiteSpace(audience);
        if (hasAuthority != hasAudience)
            throw new InvalidOperationException(
                "OIDC authentication requires both SocksDeck:Authentication:Authority and Audience.");

        Uri? authorityUri = null;
        if (hasAuthority &&
            (!Uri.TryCreate(authority, UriKind.Absolute, out authorityUri) ||
             authorityUri.Scheme != Uri.UriSchemeHttps ||
             string.IsNullOrWhiteSpace(authorityUri.Host) ||
             !string.IsNullOrEmpty(authorityUri.UserInfo) ||
             !string.IsNullOrEmpty(authorityUri.Query) ||
             !string.IsNullOrEmpty(authorityUri.Fragment)))
            throw new InvalidOperationException("OIDC Authority must be a clean absolute HTTPS issuer URL.");

        if (hasAudience && (audience!.Length > 256 || audience.Any(char.IsControl)))
            throw new InvalidOperationException("OIDC Audience is invalid.");

        var localAuthenticationConfigured = !string.IsNullOrWhiteSpace(
            configuration[PostgresPersistenceServiceCollectionExtensions.ConnectionStringConfigurationKey]);
        var configured = hasAuthority || localAuthenticationConfigured;

        if (!configured)
        {
            services.AddSingleton(new AuthenticationConfigurationStatus(false));
            services.AddAuthorization(options => AddPolicies(options));
            return services;
        }

        services.AddAntiforgery(options =>
        {
            options.HeaderName = CsrfHeaderName;
            options.Cookie.Name = CsrfCookieName;
            options.Cookie.HttpOnly = true;
            options.Cookie.SecurePolicy = CookieSecurePolicy.Always;
            options.Cookie.SameSite = SameSiteMode.Strict;
            options.Cookie.Path = "/";
            options.Cookie.IsEssential = true;
        });

        services.AddAuthentication(options =>
            {
                options.DefaultAuthenticateScheme = SelectorScheme;
                options.DefaultChallengeScheme = SelectorScheme;
                options.DefaultForbidScheme = SelectorScheme;
                options.DefaultSignInScheme = LocalCookieScheme;
                options.DefaultSignOutScheme = LocalCookieScheme;
            })
            .AddPolicyScheme(SelectorScheme, "Select local cookie or OIDC bearer", options =>
            {
                options.ForwardDefaultSelector = context =>
                {
                    var authorization = context.Request.Headers.Authorization.ToString();
                    if (hasAuthority &&
                        authorization.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
                        return JwtBearerDefaults.AuthenticationScheme;
                    return localAuthenticationConfigured
                        ? LocalCookieScheme
                        : JwtBearerDefaults.AuthenticationScheme;
                };
            });

        if (localAuthenticationConfigured)
        {
            services.AddCookie(LocalCookieScheme, options =>
            {
                options.Cookie.Name = LocalCookieName;
                options.Cookie.HttpOnly = true;
                options.Cookie.SecurePolicy = CookieSecurePolicy.Always;
                options.Cookie.SameSite = SameSiteMode.Strict;
                options.Cookie.Path = "/";
                options.Cookie.IsEssential = true;
                options.ExpireTimeSpan = TimeSpan.FromHours(8);
                options.SlidingExpiration = true;
                options.Events = new CookieAuthenticationEvents
                {
                    OnRedirectToLogin = context =>
                    {
                        context.Response.StatusCode = StatusCodes.Status401Unauthorized;
                        return Task.CompletedTask;
                    },
                    OnRedirectToAccessDenied = context =>
                    {
                        context.Response.StatusCode = StatusCodes.Status403Forbidden;
                        return Task.CompletedTask;
                    },
                    OnValidatePrincipal = async context =>
                    {
                        var subject = context.Principal?.FindFirst("sub")?.Value;
                        var stamp = context.Principal?.FindFirst("socksdeck:security_stamp")?.Value;
                        var auth = context.HttpContext.RequestServices
                            .GetRequiredService<LocalAuthenticationService>();
                        if (subject is null || stamp is null ||
                            !await auth.ValidateSessionAsync(subject, stamp, context.HttpContext.RequestAborted))
                            context.RejectPrincipal();
                    }
                };
            });
        }

        if (hasAuthority)
        {
            services.AddJwtBearer(JwtBearerDefaults.AuthenticationScheme, options =>
            {
                options.Authority = authorityUri!.AbsoluteUri.TrimEnd('/');
                options.Audience = audience;
                options.RequireHttpsMetadata = true;
                options.MapInboundClaims = false;
                options.SaveToken = false;
                options.IncludeErrorDetails = false;
                options.BackchannelTimeout = TimeSpan.FromSeconds(10);
                options.TokenValidationParameters = new TokenValidationParameters
                {
                    ValidateIssuer = true,
                    ValidateAudience = true,
                    ValidateLifetime = true,
                    ValidateIssuerSigningKey = true,
                    RequireSignedTokens = true,
                    RequireExpirationTime = true,
                    ClockSkew = TimeSpan.FromSeconds(60),
                    ValidAlgorithms = AllowedAlgorithms
                };
                options.Events = new JwtBearerEvents
                {
                    OnTokenValidated = context =>
                    {
                        if (string.IsNullOrWhiteSpace(context.Principal?.FindFirst("sub")?.Value))
                            context.Fail("The validated token must contain a subject claim.");
                        return Task.CompletedTask;
                    }
                };
            });
        }

        services.AddAuthorization(options => AddPolicies(options));
        services.AddSingleton(new AuthenticationConfigurationStatus(true));
        return services;
    }

    private static void AddPolicies(AuthorizationOptions options)
    {
        options.AddPolicy(PolicyName, policy =>
            policy.RequireAuthenticatedUser().RequireClaim("sub"));
        options.AddPolicy(PlatformHostReadPolicyName, policy =>
            policy.RequireAuthenticatedUser()
                .RequireClaim("sub")
                .RequireClaim(PlatformHostReadClaim, "true"));
    }
}
