# Stage 1 local API prototype

## Run

Requires the .NET 10 SDK.

```bash
dotnet build SocksDeck.slnx
dotnet run --project src/control-plane/api/SocksDeck.Api/SocksDeck.Api.csproj
```

The API binds explicitly to `127.0.0.1:5080`. Verify locally:

```bash
curl -i http://127.0.0.1:5080/health/live
```

Expected: HTTP 200 and a small JSON liveness response.

## Security boundary

This is a development scaffold, not a production API. It has no authentication, authorization, persistence, tenant model, agent channel or proxy provisioning. It must not be placed behind a public reverse proxy or exposed through a firewall. The explicit loopback binding is a safety guard, not a substitute for production security controls.

Do not change VPS services, DNS, firewall rules or the existing SocksDeck BAT as part of this prototype.
