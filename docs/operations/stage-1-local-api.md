# Stage 1 local API prototype

## Purpose

This API is an early development scaffold for the future SocksDeck VPS Administration Manager. It is intentionally limited to local development; it is not the final deployment topology and is not yet the installed remote management service.

## Run locally

Requires the .NET 10 SDK.

```bash
dotnet build SocksDeck.sln --configuration Release
dotnet run --project src/SocksDeck.Api/SocksDeck.Api.csproj
```

The prototype binds only to 127.0.0.1:5080. Verify from the same machine:

```bash
curl -i http://127.0.0.1:5080/health/live
```

Expected: HTTP 200 with a small JSON liveness response.

## Product direction

The intended product is installed on a management VPS and accessed remotely through a secured HTTPS web panel. It will administer the local VPS and, as multi-node support is implemented, additional Linux VPS servers and Windows devices. Proxy engines and client traffic run on their assigned data-plane nodes; the central management service is not a mandatory traffic relay.

The loopback-only binding is a temporary development safeguard. A production installer and remote HTTPS ingress will be designed and security-tested in later stages.

## Current security boundary

This scaffold has no authentication, authorization, persistence, tenant model, agent channel or proxy provisioning. Do not place it behind a public reverse proxy, expose it through a firewall, or run it as a public service.

No VPS, DNS, firewall, Caddy, TLS certificate or legacy BAT changes are part of this local prototype.
