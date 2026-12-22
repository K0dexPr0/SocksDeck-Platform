using Npgsql;
using SocksDeck.Api.Inventory;
using SocksDeck.Api.Operations;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:5080");
builder.Services.AddSingleton<HostInventoryService>();
builder.Services.AddSocksDeckPostgresPersistence(builder.Configuration);

var app = builder.Build();

app.MapGet("/health/live", () => Results.Ok(new
{
    status = "ok",
    service = "socksdeck-control-api",
    stage = "1-foundation"
})).WithName("Liveness").WithTags("Health");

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
    catch
    {
        return Results.Json(new { status = "not_ready", reason = "database_unavailable" },
            statusCode: StatusCodes.Status503ServiceUnavailable);
    }
}).WithName("Readiness").WithTags("Health");

app.MapGet("/api/v1/host/inventory", async (HostInventoryService inventory, CancellationToken cancellationToken) =>
    Results.Ok(await inventory.CollectAsync(cancellationToken)))
    .WithName("GetHostInventory").WithTags("Host");

app.Run();

public partial class Program { }
