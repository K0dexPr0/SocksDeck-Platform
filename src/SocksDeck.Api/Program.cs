using Npgsql;
using SocksDeck.Api.Inventory;
using SocksDeck.Api.Operations;
using SocksDeck.Api.Security;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:5080");
builder.Services.AddSingleton<HostInventoryService>();
builder.Services.AddSocksDeckPostgresPersistence(builder.Configuration);
builder.Services.AddSocksDeckAuthentication(builder.Configuration);

var app = builder.Build();
var authentication = app.Services.GetRequiredService<AuthenticationConfigurationStatus>();

if (authentication.Configured)
{
    app.UseAuthentication();
    app.UseAuthorization();
}

app.MapGet("/health/live", () => Results.Ok(new
{
    status = "ok",
    service = "socksdeck-control-api",
    stage = "1-foundation"
})).WithName("Liveness").WithTags("Health").AllowAnonymous();

app.MapGet("/health/ready", async Task<IResult> (IServiceProvider services, CancellationToken cancellationToken) =>
{
    var status = services.GetRequiredService<PostgresPersistenceStatus>();
    if (!status.Configured)
        return Results.Json(new { status = "not_ready", reason = "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable);

    try
    {
        var dataSource = services.GetRequiredService<NpgsqlDataSource>();
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = "SELECT 1;";
        await command.ExecuteScalarAsync(cancellationToken);
        return Results.Ok(new { status = "ready", database = "reachable" });
    }
    catch (Exception) when (!cancellationToken.IsCancellationRequested)
    {
        return Results.Json(new { status = "not_ready", reason = "database_unavailable" },
            statusCode: StatusCodes.Status503ServiceUnavailable);
    }
}).WithName("Readiness").WithTags("Health").AllowAnonymous();

if (authentication.Configured)
{
    app.MapGet("/api/v1/host/inventory", async (HostInventoryService inventory, CancellationToken cancellationToken) =>
        Results.Ok(await inventory.CollectAsync(cancellationToken)))
        .WithName("GetHostInventory").WithTags("Host")
        .RequireAuthorization(AuthenticationServiceCollectionExtensions.PlatformHostReadPolicyName);
}
else
{
    app.MapGet("/api/v1/host/inventory", () =>
        Results.Json(new { status = "unavailable", reason = "authentication_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .WithName("GetHostInventoryUnavailable").WithTags("Host").AllowAnonymous();
}

app.Run();

public partial class Program { }
