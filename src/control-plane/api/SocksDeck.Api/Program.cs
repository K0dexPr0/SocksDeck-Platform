var builder = WebApplication.CreateBuilder(args);

// Stage 1 is a local, non-production prototype. Never expose this API publicly
// until authentication, authorization, TLS ingress and security tests are implemented.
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
