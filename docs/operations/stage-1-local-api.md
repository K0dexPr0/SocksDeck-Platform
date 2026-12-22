# Stage 1 local API prototype

## Run locally

Requires the .NET 10 SDK.

```bash
dotnet build SocksDeck.sln --configuration Release
dotnet run --project src/SocksDeck.Api/SocksDeck.Api.csproj
```

The prototype binds only to `127.0.0.1:5080`. Verify from the same machine:

```bash
curl -i http://127.0.0.1:5080/health/live
```

Expected: HTTP 200 with a small JSON liveness response.

## Security boundary

This is a development scaffold, not a production API. It has no authentication, authorization, persistence, tenant model, agent channel or proxy provisioning. Do not place it behind a public reverse proxy, expose it through a firewall, or run it as a public service.

The loopback binding is a safety guard, not a substitute for production security controls. No VPS, DNS, firewall, Caddy, TLS certificate or legacy BAT changes are part of this prototype.
