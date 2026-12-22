var builder = WebApplication.CreateBuilder(args);

// Stage 1 prototype only. Keep the API loopback-bound until authentication,
// authorization, TLS ingress, tenant isolation and security tests are complete.
builder.WebHost.UseUrls("http://127.0.0.1:5080");

var app = builder.Build();

app.MapGet("/health/live", () => Results.Ok(new
{
    status = "ok",
    service = "socksdeck-control-api",
    stage = "1-foundation"
}))
.WithName("Liveness")
.WithTags("Health");

app.Run();

public partial class Program { }
