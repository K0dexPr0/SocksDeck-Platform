# Customer release distribution and artifact verification

**Status:** Design proposal; not provisioned or enabled.  
**Applies to:** SocksDeck VPS bootstrap, ADM updater, Linux/Windows agent packages.  
**Source repository:** K0dexPr0/SocksDeck-Platform remains private.

## Problem

The current bootstrap authenticates to the private source repository with GitHub CLI, while the updater downloads GitHub Releases anonymously. Neither path is suitable for external beta customers while the source repository is private. A SHA-256 file downloaded from the same release origin detects accidental corruption but does not independently authenticate the publisher.

Do not distribute a maintainer PAT, GitHub session, SSH key or shared account to beta testers. Do not make the source repository public as a shortcut.

## Recommended beta architecture

Use a **separate public artifact-only GitHub repository** (proposed name: SocksDeck-Releases) for customer-facing release assets. Keep all source, issues, development branches and internal CI details in the existing private repository.

The public repository contains only:
- Six versioned platform packages (Linux control plane x64/ARM64, Linux agent x64/ARM64, Windows agent x64/ARM64).
- A machine-readable release manifest.
- A detached Ed25519 signature for the exact manifest bytes.
- Human-readable release notes and compatibility notices.

This is the lowest-operations beta option: anonymous HTTPS downloads work without customer credentials, GitHub provides asset hosting, and the source repository remains private. A dedicated object-storage/CDN origin remains a later option if rate limits, regional availability, retention or commercial delivery requirements justify it.

**No repository has been created, made public or provisioned.** The proposed name is not a confirmed resource.

## Signed manifest contract

The release manifest is the single authoritative index. It must be generated after all packages have been built and hashed. Sign the exact byte sequence of the manifest; clients must verify the detached signature before parsing or trusting any manifest field.

Required manifest fields:
- schemaVersion: manifest format version.
- product: SocksDeck.
- releaseVersion: strict vMAJOR.MINOR.PATCH.
- channel: stable or beta.
- sourceCommit: exact source commit used to build the packages.
- publishedAt: UTC timestamp.
- minimumUpdaterVersion: minimum ADM updater that can safely consume this release.
- databaseSchema: minimum, maximum and target schema version.
- artifacts: entries keyed by OS, architecture and component, each containing exact filename, byte size, SHA-256 and relative download path.

Client validation order:
1. Download only the manifest and detached signature from the configured release origin.
2. Verify the signature using a pinned Ed25519 public key before parsing the manifest.
3. Validate manifest schema, product, channel, semantic version and compatibility bounds.
4. Require the expected artifact key for the local OS/architecture; reject unknown or duplicate entries.
5. Require the asset path to be relative and under the approved release origin. Reject alternate hosts, user-info, query strings and path traversal.
6. Download the selected asset and verify both its exact byte size and SHA-256 from the authenticated manifest.
7. Only then extract to a private staging directory and run the existing package-content/preflight checks.

The detached signature must cover the manifest containing the artifact hashes. A separately downloaded checksum file is not a substitute for this signature.

## Key custody and rotation

- Generate the Ed25519 signing key outside the source repository and outside customer VPS instances.
- Keep the private key offline or in a dedicated signing device/service with access limited to release maintainers. Never put it in Git, a release asset, the VPS, the agent package or a shared environment file.
- Pin the public key in the bootstrap/updater trust configuration. Do not download the verification key from the same untrusted artifact location as the manifest.
- Assign a stable keyId to each public key and include it in the signed manifest envelope or signed manifest fields.
- Rotate keys through an explicit trust update signed by the currently trusted key. Support a documented overlap window where old and new keys are both accepted. Emergency revocation requires a separately communicated trusted update.
- The release builder may prepare unsigned packages and hashes locally; signing is a separate, explicit maintainer action. No GitHub Actions dependency is required.

## Publication sequence

1. Build from a clean, fetched, reviewed source commit on the release branch.
2. Run all platform tests and the disposable-VPS install/update/rollback acceptance gates.
3. Generate all six packages and record their byte sizes and SHA-256 values.
4. Create the manifest with the exact source commit and database compatibility range.
5. Sign the manifest using the offline/controlled Ed25519 private key.
6. Upload all packages, release notes, manifest and signature to the artifact-only repository.
7. Verify the published signature and download every asset back from the public origin; compare byte size and SHA-256.
8. Mark the release stable only after the published assets pass the same verification used by the client bootstrap and updater.

Upload the signature last. A client must never infer that a release is complete from the existence of a tag or a package alone; a valid signed manifest is the release commit point.

## Integration plan

### Bootstrap

Replace the private-repository gh auth requirement with anonymous HTTPS retrieval from the configured public artifact origin. The bootstrap must pin the Ed25519 public key, verify the manifest signature, select the matching control-plane package, verify size/hash, validate archive contents and only then invoke the privileged installer.

### ADM updater

Use the same signed manifest and trust key as the bootstrap. Do not call the private source repository or accept a checksum file as publisher authentication. Preserve the existing exclusive lock, exact PostgreSQL-cluster selection, database backup, transactional migration ledger, unique staging directory, interrupted-swap recovery and readiness rollback.

### Agent updates

The same manifest can later identify signed agent packages and minimum/maximum compatible agent versions. Agent self-update remains disabled until a separately reviewed, least-privilege update mechanism exists.

## Alternatives considered

| Option | Advantages | Disadvantages | Assessment |
|---|---|---|---|
| Separate public GitHub Releases repository | Fastest beta path; anonymous downloads; source stays private; familiar release workflow | GitHub hosting/rate limits; separate repo governance | **Recommended for beta** |
| Private object storage/CDN with signed URLs | Full control over retention, access, regions and billing | Requires provisioning, credentials, monitoring and operational ownership | Better when distribution scale justifies it |
| Make the source repository public | Simplifies downloads | Exposes source/history/issues and changes the project's privacy posture | Rejected |
| Share maintainer PAT or GitHub CLI login | No implementation work | Credential leakage, account coupling and unacceptable customer access | Rejected |

## Release gate

External beta distribution remains **blocked** until all of the following are true:
- The artifact-only origin exists and its ownership/access model is approved.
- The Ed25519 public key is pinned in both bootstrap and updater; private-key custody is documented.
- Signature verification and artifact allowlisting are implemented and tested.
- The public release is verified by downloading it from a clean, unauthenticated environment.
- Install, update, migration failure, application rollback and interrupted-swap recovery pass on disposable supported VPS images.
- The six packages pass native OS/architecture checks.

Until then, the existing private-repository bootstrap is maintainer-only. No customer should be asked to authenticate to the source repository.
