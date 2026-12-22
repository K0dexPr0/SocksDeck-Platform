# ADR 0002: Security baseline acceptance and clean-room implementation

- **Status:** Accepted by project owner
- **Date:** 2026-12-22
- **Applies to:** SocksDeck Platform, including VPS core and future Cloud components

## Context

The Stage 0 architecture and security review identified controls that must be treated as design constraints, not optional hardening. The owner explicitly authorized adoption of the documented security model and clean-room implementation policy.

## Decision

The project adopts the following requirements as mandatory engineering constraints:

1. **Clean-room implementation:** do not copy or redistribute source from `Kodex-DLC-ADM` or `kodexdev` unless the applicable license and third-party rights have been reviewed and provide clear permission. Reimplement required capabilities from independently written specifications and tests.
2. **Preserve the BAT:** retain the archived BAT unchanged as a compatibility artifact. Work on replacements separately and require regression evidence before migration.
3. **Default deny:** no public proxy listener is enabled by default. Listener exposure requires explicit authentication, ACLs, limits, bind-address policy and negative security tests.
4. **Tenant isolation:** tenant context is derived from the authenticated identity and enforced server-side for every resource, query, background operation and agent command.
5. **Least privilege:** administrative functions use explicit roles and narrowly scoped permissions.
6. **No arbitrary remote shell:** the control plane and agents expose only typed, versioned, allowlisted operations. No general-purpose shell or command-string endpoint is permitted.
7. **Agent identity:** each agent receives a unique revocable identity. Enrollment, rotation, expiry, replay defense and revocation must be designed and tested before remote agent control is enabled.
8. **Secret handling:** secrets must not be committed, logged, returned in diagnostics or placed in query strings. Production secret storage and key rotation must be selected before production secrets are stored.
9. **Safe configuration changes:** validate candidate configuration, preserve a last-known-good backup, apply atomically where possible, health-check and roll back on failure.
10. **Web protections:** authentication, authorization, secure sessions, CSRF protections where applicable, input validation, rate limits and audit events are required before Cloud beta.
11. **No premature billing:** usage-based billing remains disabled until attribution is validated for each supported engine and version.
12. **No production exposure by implication:** repository work and non-production prototypes do not authorize public deployment, firewall changes, DNS changes or VPS modifications.

## Consequences

- Stage 1 may proceed with a non-production VPS-core foundation.
- Features remain explicitly marked as planned, experimental or implemented.
- The legacy projects remain reference material only until licensing and provenance are resolved.
- Security acceptance tests are release gates, not post-launch tasks.
- The 1-GB VPS remains an unvalidated target for combined control-plane and data-plane workloads.

## Acceptance record

The project owner approved the documented security model and clean-room implementation policy in the project conversation on 2026-12-22.

This ADR records that authorization; it does not claim that the controls have already been implemented or independently verified.
