using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Identity;
using Microsoft.IdentityModel.Tokens;
using System.Security.Claims;

namespace SocksDeck.Api.Security;

public sealed record AuthenticationConfigurationStatus(bool Configured);

public static class SocksDeckAuthenticationExtensions
{
    public const string AuthorityKey = "SocksDeck:Authentication:Authority";
    public const string AudienceKey = "SocksDeck:Authentication:Audience";
    public const string AllowHttpKey = "SocksDeck:Security:AllowHttp";
    public const string SecureSessionCookieName = "__Host-SocksDeck.Session";
    public const string HttpSessionCookieName = "SocksDeck.Session";
    public const string PolicyName = "SocksDeckAuthenticated";
    public const string PlatformHostReadPolicyName = "SocksDeckPlatformHostRead";
    public const string PlatformHostReadClaim = "socksdeck:platform:host.read";
    public const string PlatformHostServicesReadClaim = "socksdeck:platform:host.services.read";
    public const string PlatformHostServicesManageClaim = "socksdeck:platform:host.services.manage";
    public const string PolicyScheme = "SocksDeck";
    public const string LocalCookieScheme = "SocksDeck.LocalCookie";
    public const string BearerScheme = JwtBearerDefaults.AuthenticationScheme;
    public const string LocalAccountIdClaim = "socksdeck:local:account_id";
    public const string LocalSecurityStampClaim = "socksdeck:local:security_stamp";
    public const string LocalSessionStartedClaim = "socksdeck:local:session_started";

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
        var localAuthEnabled = !string.IsNullOrWhiteSpace(
            configuration["SocksDeck:Database:ConnectionString"]);
        var allowHttpCookie = string.Equals(
            configuration[AllowHttpKey]?.Trim(), "true", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(configuration[AllowHttpKey]?.Trim(), "1", StringComparison.Ordinal);

        if (hasAuthority != hasAudience)
            throw new InvalidOperationException(
                "OIDC authentication requires both SocksDeck:Authentication:Authority and Audience.");

        Uri? authorityUri = null;
        if (hasAuthority &&
            (!Uri.TryCreate(authority, UriKind.Absolute, out authorityUri) ||
             authorityUri.Scheme != Uri.UriSchemeHttps ||
             string.IsNullOrWhiteSpace(authorityUri.Host)))
            throw new InvalidOperationException("OIDC Authority must be an absolute HTTPS issuer URL.");

        if (hasAudience && (audience!.Length > 256 || audience.Any(char.IsControl)))
            throw new InvalidOperationException("OIDC Audience is invalid.");

        if (!hasAuthority && !localAuthEnabled)
        {
            services.AddSingleton(new AuthenticationConfigurationStatus(false));
            services.AddAuthorization();
            return services;
        }

        services.AddAuthentication(options =>
            {
                options.DefaultScheme = PolicyScheme;
                options.DefaultAuthenticateScheme = PolicyScheme;
                options.DefaultChallengeScheme = PolicyScheme;
                options.DefaultForbidScheme = PolicyScheme;
            })
            .AddPolicyScheme(PolicyScheme, "SocksDeck authentication selector", options =>
            {
                options.ForwardDefaultSelector = context =>
                {
                    var hasBearer = hasAuthority &&
                        context.Request.Headers.Authorization.ToString()
                            .StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase);
                    return hasBearer ? BearerScheme : LocalCookieScheme;
                };
            })
            .AddCookie(LocalCookieScheme, options =>
            {
                options.Cookie.Name = allowHttpCookie ? HttpSessionCookieName : SecureSessionCookieName;
                options.Cookie.Path = "/";
                options.Cookie.Domain = null;
                options.Cookie.HttpOnly = true;
                options.Cookie.SecurePolicy = allowHttpCookie
                    ? CookieSecurePolicy.SameAsRequest
                    : CookieSecurePolicy.Always;
                options.Cookie.SameSite = SameSiteMode.Strict;
                options.SlidingExpiration = true;
                options.ExpireTimeSpan = TimeSpan.FromHours(8);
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
                        var accountId = context.Principal?.FindFirst(LocalAccountIdClaim)?.Value;
                        var subject = context.Principal?.FindFirst("sub")?.Value;
                        var stamp = context.Principal?.FindFirst(LocalSecurityStampClaim)?.Value;
                        var issuer = context.Principal?.FindFirst("iss")?.Value;
                        var sessionStarted = context.Principal?.FindFirst(LocalSessionStartedClaim)?.Value;
                        if (string.IsNullOrWhiteSpace(accountId) ||
                            string.IsNullOrWhiteSpace(subject) ||
                            string.IsNullOrWhiteSpace(stamp) ||
                            string.IsNullOrWhiteSpace(issuer) ||
                            !long.TryParse(sessionStarted, out var startedAt) ||
                            startedAt > DateTimeOffset.UtcNow.AddMinutes(1).ToUnixTimeSeconds() ||
                            startedAt < DateTimeOffset.UtcNow.AddHours(-24).ToUnixTimeSeconds() ||
                            !Guid.TryParse(accountId, out _) ||
                            !string.Equals(accountId, subject, StringComparison.Ordinal))
                        {
                            context.RejectPrincipal();
                            await context.HttpContext.SignOutAsync(LocalCookieScheme);
                            return;
                        }

                        try
                        {
                            var localAuth = context.HttpContext.RequestServices
                                .GetRequiredService<LocalAuthenticationService>();
                            if (!await localAuth.ValidateSessionAsync(issuer, subject, stamp,
                                context.HttpContext.RequestAborted))
                            {
                                context.RejectPrincipal();
                                await context.HttpContext.SignOutAsync(LocalCookieScheme);
                            }
                        }
                        catch
                        {
                            // Fail closed if the database cannot validate a local session.
                            context.RejectPrincipal();
                            await context.HttpContext.SignOutAsync(LocalCookieScheme);
                        }
                    }
                };
            });

        if (hasAuthority)
        {
            services.AddAuthentication().AddJwtBearer(BearerScheme, options =>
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

        services.AddAuthorization(options =>
        {
            options.AddPolicy(PolicyName, policy =>
                policy.RequireAuthenticatedUser().RequireClaim("sub"));
            options.AddPolicy(PlatformHostReadPolicyName, policy =>
                policy.RequireAuthenticatedUser()
                    .RequireClaim("sub")
                    .RequireClaim(PlatformHostReadClaim, "true"));
            options.AddPolicy("SocksDeckPlatformHostServicesRead", policy =>
                policy.RequireAuthenticatedUser()
                    .RequireClaim("sub")
                    .RequireClaim(PlatformHostServicesReadClaim, "true"));
            options.AddPolicy("SocksDeckPlatformHostServicesManage", policy =>
                policy.RequireAuthenticatedUser()
                    .RequireClaim("sub")
                    .RequireClaim(PlatformHostServicesManageClaim, "true"));
        });
        services.AddSingleton(new AuthenticationConfigurationStatus(true));
        return services;
    }
}
