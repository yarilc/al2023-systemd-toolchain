# Proposal

## Why

AWS has published a newer versioned AL2023 base and signed repository content with package security updates. The kit consumes that pair across both build and runtime.

## What Changes

- Move the Amazon Linux 2023 image and RPM snapshot from base digest `1c4790c50f55` and mirror revision `2023.12.20261210` to the newest jointly admitted AL2023 release with matching base and mirror, initially `2023.12.20261217` (`fac8d9a44a3e` and mirror GUID `044a9bcb4cf0`), subject to the update admission policy.
- Update the base and repository inputs of `Containerfile`, both `mirrors/al2023.*.json` profiles, revision-dependent build expectations and current kit docs.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `al2023-systemd-toolchain` — Derive the installed repository profiles from the admitted base and mirror release pair.

## Impact

- Affected repository — `al2023-systemd-toolchain`. The systemd image and the architecture-matched split CDN profiles currently share a fixed AL2023 release. Operators can install only a mirror through either platform script.
- Build and install the produced kit from a release candidate archive on both architectures and record the architecture-specific smoke in the kit release procedure.
