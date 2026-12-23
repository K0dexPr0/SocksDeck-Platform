# Customer release distribution and artifact verification

**Status:** Design proposal; not provisioned or enabled.  
**Applies to:** SocksDeck VPS bootstrap, ADM updater, Linux/Windows agent packages.  
**Source repository:** K0dexPr0/SocksDeck-Platform is publicly readable. GitHub Releases are the current planned artifact origin; no stable release is published yet.

## Problem

The VPS bootstrap has been updated on the development branch to download public GitHub Releases anonymously; it no longer requires GitHub CLI or customer credentials. The ADM updater also downloads public releases anonymously. However, neither path currently verifies an independent publisher signature. A SHA-256 file downloaded from the same release origin detects accidental corruption but does not independently authenticate the publisher.

Do not distribute a maintainer PAT, GitHub session, SSH key or shared account to beta testers. Public source visibility does not remove the need for signed release metadata, clean installation rehearsals or compatibility controls.

## Recommended beta architecture

Use signed GitHub Releases as the customer artifact channel. The existing public source repository can host those releases; a separate public artifact-only repository (proposed name: SocksDeck-Releases) remains an optional separation-of-concerns choice, not a confidentiality requirement. Keep signing keys outside either repository.

The public repository contains only:
- Six versioned platform packages (Linux control plane x64/ARM64, Linux agent x64/ARM64, Windows agent x64/ARM64).
- A machine-readable release manifest.
- A detached Ed25519 signature for the exact manifest bytes.
- Human-readable release notes and compatibility notices.

This is the lowest-operations beta option: anonymous HTTPS downloads work without customer credentials and GitHub provides asset hosting. A dedicated object-storage/CDN origin remains a later option if rate limits, regional availability, retention or commercial delivery requirements justify it.

The source repository is already public. No separate SocksDeck-Releases repository has been created or provisioned; its name remains a proposal.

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

The bootstrap and ADM updater also validate the complete tar member list before extraction. They reject absolute/traversal paths, duplicate or empty entries, symbolic/hard links, special files, more than 100,000 entries, and more than 1 GiB compressed download or more than 8 GiB of declared uncompressed content. The repository includes a separately testable Python validator for regression coverage, but it is not shipped or executed from the downloaded package. Bootstrap and updater perform their own inline pre-extraction checks in the trusted installer code; no release-supplied script is executed during archive validation. These checks constrain extraction but do not authenticate the publisher.

## Key custody and rotation

- Generate the Ed25519 signing key outside the source repository and outside customer VPS instances.
- On Windows, generate a maintainer key pair with `pwsh -File tools/release/New-ReleaseSigningKey.ps1 -OutputDirectory E:\SocksDeckSigning`. The script requires OpenSSL, prompts for an encrypted private-key passphrase, restricts the private-key ACL to the current Windows identity, and refuses output directories inside the repository.
- Share only `socksdeck-release-ed25519-public.pub` and its SHA-256 fingerprint for pinning. Never upload or paste the private `.pem` file or its passphrase.
- The local release builder accepts `-SigningKeyPath` and signs the generated `SHA256SUMS.txt` using Ed25519, then verifies the signature locally and exports the public key/fingerprint. This prepares a detached signature but does **not** make the current bootstrap/updater trust it yet; client-side pinned-key verification remains a release blocker.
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

The development-branch bootstrap and ADM updater now require the detached Ed25519 signature of `SHA256SUMS.txt` and verify the downloaded public-key file against a pinned SHA-256 fingerprint before trusting the artifact hash. The fingerprint remains an explicit placeholder in this branch, so both clients fail closed until the maintainer generates a production key pair and supplies the public-key file/fingerprint for pinning.

### ADM updater

Use the same signed manifest and trust key as the bootstrap. The updater currently uses public GitHub Releases and SHA-256 only; implement signature verification before treating a downloaded package as publisher-authenticated. Preserve the existing exclusive lock, exact PostgreSQL-cluster selection, database backup, transactional migration ledger, unique staging directory, interrupted-swap recovery and readiness rollback.

### Agent updates

The same manifest can later identify signed agent packages and minimum/maximum compatible agent versions. Agent self-update remains disabled until a separately reviewed, least-privilege update mechanism exists.

## Alternatives considered

| Option | Advantages | Disadvantages | Assessment |
|---|---|---|---|
| Separate public GitHub Releases repository | Fastest beta path; anonymous downloads; source stays private; familiar release workflow | GitHub hosting/rate limits; separate repo governance | **Recommended for beta** |
| Private object storage/CDN with signed URLs | Full control over retention, access, regions and billing | Requires provisioning, credentials, monitoring and operational ownership | Better when distribution scale justifies it |
| Public source repository with unsigned releases | Simplifies anonymous downloads | A same-origin checksum does not authenticate the publisher | Current interim state; not sufficient for external beta |
| Share maintainer PAT or GitHub CLI login | No implementation work | Credential leakage, account coupling and unacceptable customer access | Rejected |

## Release gate

The release builder can create local packages and SHA-256 checksums, and can optionally create and locally verify a detached Ed25519 signature. Its `-CreateGitHubRelease` publication path remains fail-closed. The manual GitHub Actions workflow also has its stable-publish job explicitly disabled; its package jobs may still produce test artifacts, but they cannot create a GitHub Release. Client-side signature verification is implemented, but the production public-key fingerprint is not yet pinned. Re-enable publication only after the maintainer key is generated, the public key/fingerprint are pinned in both clients, and clean release/install/update rehearsals pass.

External beta distribution remains **blocked** until all of the following are true:
- The artifact-only origin exists and its ownership/access model is approved.
- The Ed25519 public key is pinned in both bootstrap and updater; private-key custody is documented.
- Signature verification and artifact allowlisting are implemented and tested.
- The public release is verified by downloading it from a clean, unauthenticated environment.
- Install, update, migration failure, application rollback and interrupted-swap recovery pass on disposable supported VPS images.
- The six packages pass native OS/architecture checks.

Until then, public source access and anonymous downloads are available, but external beta distribution remains blocked. No customer should be asked to authenticate to GitHub or receive maintainer credentials.
