# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The shared release files (`.github/scripts/`, `.github/workflows/` and
  `tests/test_reference_copy.py`) moved from `kit-ref-6` to `kit-ref-9`, which
  follows the monorepo's rename from `hull-core` to `hull`.

### Fixed

- The registration hints of `build.sh` and `build.ps1` name every Hull
  wrapper, `hull-opal` included, in the order of `README.md`.
- `README.md` says that recreating the Windows or macOS Podman Machine
  removes the locally built image, which `--hull-toolchain restore` cannot
  bring back: build again and add the printed recipe. The `al2023` mirror
  profile stays on the host and is not added again.
- The Windows host CA commands in `README.md` name the dedicated `hull`
  Podman Machine.
- The docstring of `tools/machine_lease.py` and the comments of `build.sh` and
  `build.ps1` name `hull` and its guide template `docs/templates/macos.md.tmpl`
  (section "Machine lease for host tools") instead of `hull-core`'s
  `docs/macos.md`. The helper stays identical in `al2023-systemd-toolchain`,
  `docgen-toolchain` and `powershell-toolchain`.
- `README.md` follows the `hull` platform guides: the macOS prerequisites name
  `--hull-setup` only, since `--hull-install` exists only in the Windows shim;
  the platform leads name Homebrew `podman` on macOS and `podman.exe` with WSL
  on Windows instead of Podman Desktop; the macOS CA advice says that host CA
  trust in `--hull-setup` imports the macOS CAs into `hull`; `--no-mirror`
  names both scripts that use it; the Windows host-test commands use
  `tests\build_ps1_tests.ps1`.
- `tests/smoke-dnf-mirror.sh` takes its default image and the recipe name in
  its missing-image message from the kit's `VERSION` instead of a fixed
  `1.1.0`, and stops when `VERSION` is missing or empty.

## [1.1.0] - 2026-12-21

### Changed

- Updated the pinned Amazon Linux 2023 base image from `2023.12.20261210` (`sha256:1c4790c50f55...`) to `2023.12.20261219` (`sha256:9e9af0f7601231ecd771b27e649d6a6e857f3b527d269950c648cc5eaf4cfa1f`), and the companion RPM mirror profiles from GUID `f88b55b6ebc7...` to `1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76` (`2023.12.20261219-x86_64` and `2023.12.20261219-aarch64`).
- The README installs, upgrades and rolls back the kit from its verified GitHub Release, extracted under `~/kits/` or `C:\Kits\`, instead of a clone of `main`. Cloning, smoke tests and host unit tests moved to the section "Maintainers: working from a clone".
- When the kit has no `tests/` directory to register from, `build.sh` and `build.ps1` now tell the operator to move the kit into a subdirectory such as `~/kits/` or `C:\Kits\`, instead of cloning it again.
- The release packaging (hull-core `kit-ref-4`) refuses a README whose release archive names or download paths name another version than `VERSION`, or that names no archive of `VERSION`.

### Pinned components

- Amazon Linux `2023.12.20261219` systemd image (`public.ecr.aws/amazonlinux/amazonlinux@sha256:9e9af0f7601231ecd771b27e649d6a6e857f3b527d269950c648cc5eaf4cfa1f`)
- Amazon Linux 2023 DNF mirror profiles locked to GUID `1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76` (`2023.12.20261219-x86_64` and `2023.12.20261219-aarch64`)

## [1.0.0] - 2026-12-11

### Added

First stable release. Pinned components:

- Amazon Linux 2023.12.20261210 systemd image (digest-pinned base)
- Amazon Linux 2023 DNF mirror profiles for the same release

### Fixed

- On Windows, `build.ps1` publishes each toolchain recipe with the read-only attribute, so `--hull-toolchain add` accepts it under default DrvFS permissions; a rebuild replaces a read-only recipe.

### Release process

- Published as a GitHub Release with reproducible source archives, `SHA256SUMS` and build provenance attestations, gated by kit CI and the operator smoke record `release-smoke.json` (x86_64 and aarch64).
