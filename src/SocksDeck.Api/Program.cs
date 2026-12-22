using SocksDeck.Api.Inventory;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:5080");
builder.Services.AddSingleton<HostInventoryService>();

var app = builder.Build();

app.MapGet("/health/live", () => Results.Ok(new
{
    status = "ok",
    service = "socksdeck-control-api",
    stage = "1-foundation"
})).WithName("Liveness").WithTags("Health");

app.MapGet("/api/v1/host/inventory", async (HostInventoryService inventory, CancellationToken cancellationToken) =>
    Results.Ok(await inventory.CollectAsync(cancellationToken)))
    .WithName("GetHostInventory").WithTags("Host");

app.Run();

public partial class Program { }
