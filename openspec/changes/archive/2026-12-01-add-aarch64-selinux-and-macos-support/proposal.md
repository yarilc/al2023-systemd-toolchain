# Change Proposal: Add `aarch64`, SELinux Build-CA Staging, and macOS Model B Support

## Why

`al2023-systemd-toolchain` already starts `Containerfile` from a multi-arch Amazon Linux `2023.12.20261120.0` OCI manifest list (`linux/amd64` and `linux/arm64/v8`), but:
1. It only ships an `x86_64` mirror profile (`mirrors/al2023.json`), with no `--arch`/`-Arch` selector and `tests/smoke-dnf-mirror.sh` hardcoding `mirrors/al2023.json`.
2. `build.sh` passes the operator's `--ca-bundle` (or system bundle) directly to `podman build --secret id=build-ca,src=...`, which is denied by confined `container_t` builds on SELinux-enforcing hosts (such as Fedora CoreOS Podman Machine or Rocky/Fedora hosts) when the CA bundle sits under `$HOME` (`user_home_t` / `default_t`).
3. `build.sh` cannot run from a native Apple Silicon macOS terminal (`Darwin`) against Podman Desktop's Linux Podman Machine (Model B, `sandbox-ref-47+` / `sandbox-ref-48+`), and `README.md` lacks macOS documentation.

## What Changes

- Publish dual-architecture split-CDN mirror profiles `mirrors/al2023.x86_64.json` (`revision: "2023.12.20261120-x86_64"`) and `mirrors/al2023.aarch64.json` (`revision: "2023.12.20261120-aarch64"`, verified against AL2023 `mirror.list` and HTTP 200 `repomd.xml`), removing single-arch `mirrors/al2023.json`.
- Update `build.sh`:
  - Stage the build CA bundle into a private `0700` temporary directory (`build-ca.pem`, mode `0400`, cleaned up on exit/signals) and label the newly created stage directory with `chcon -t container_file_t -l s0` when Podman reports `SELinuxEnabled=true` (skipping fixed-context `context=` mounts and failing cleanly if `SELinuxEnabled` is unverifiable or `chcon` fails), never modifying the operator's CA file.
  - Add `--arch` (`x86_64` or `aarch64`, auto-detected and normalized; full builds require matching host architecture while `--mirror-only` allows any available architecture) and architecture-matched mirror note in the generated recipe.
  - Add native macOS (`Darwin`) Podman Machine support (`--machine`, default `${SANDBOX_CONTAINER_MACOS_MACHINE:-podman-machine-default}`): preflight locally on macOS, verify the machine is running and rootless via `podman machine inspect`, delegate `build.sh --arch ... --recipe-dir ... --no-mirror --no-register-hint` inside the machine via `podman machine ssh`, write the mirror profile natively on macOS, and print native macOS Model B registration hints.
- Update `build.ps1` to accept `-Arch`, load `mirrors\al2023.<arch>.json`, pass `--arch` to `build.sh` inside the Podman Machine, and reject unsupported architectures before invoking Podman.
- Update `tests/smoke-dnf-mirror.sh` to select `mirrors/al2023.<arch>.json` from `uname -m`.
- Update `README.md`, `tests/test_build_sh.py` (including SELinux staging tests, macOS `Darwin` delegation tests, dual-arch `sandbox-container` split-CDN cross-validation, and `aarch64` smoke tests), and `tests/build_ps1_tests.ps1`.

## Impact

- Zero changes to `Containerfile` (base OCI digest already supports `linux/amd64` and `linux/arm64/v8`).
- Backward compatible on `x86_64` Linux, WSL2, and Windows; adds full native support on `aarch64` Linux, Apple Silicon macOS (Model B), and SELinux-enforcing hosts.
