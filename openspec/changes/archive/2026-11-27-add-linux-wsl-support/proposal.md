# Proposal

## Why

Operators need to build, register, and test `al2023-systemd-toolchain` on native Linux hosts and inside standalone WSL2 Linux distributions in addition to Windows Podman Machine. Currently the repository ships only `build.ps1` for Windows PowerShell, lacks a Linux/WSL build script and build-time CA bundle support for `dnf`, and documents only Windows registration.

## What Changes

- Add a standalone `build.sh` operator script for Linux and standalone WSL2 matching the `docgen-toolchain` contract (`--recipe-dir DIR`, `--ca-bundle FILE`, `--no-register-hint`), enforcing local rootless Podman (rejecting root, rootful engines, `CONTAINER_CONNECTION`, and non-`unix://` `CONTAINER_HOST`), building `localhost/al2023-systemd:1.0.0` with the `build-ca` secret, writing the schema 2 recipe outside the kit (default `${XDG_CONFIG_HOME:-~/.config}/al2023-systemd-toolchain/al2023-systemd-1.0.0.json`), and printing the registration command for any sandbox wrapper.
- Update `Containerfile` to mount `--secret id=build-ca` and confine the build CA bundle to the `dnf` installation step so builds succeed behind TLS-intercepting corporate proxies without baking the CA into any image layer.
- **BREAKING**: Align `build.ps1` with `docgen-toolchain` and `ubuntu-24.04-systemd-toolchain` by executing `build.sh` inside the running Podman Machine via `podman machine ssh`, replacing `-Connection` with `-Machine` (default `podman-machine-default`) and adding `-RecipeDir` (default `%LOCALAPPDATA%\al2023-systemd-toolchain`).
- Switch `.containerignore` to a deny-list (preserving the `build-ca` secret over local `unix://` sockets) and add `.gitattributes` to enforce LF line endings on `Containerfile` and `*.sh`.
- Update `README.md` with complete Linux, standalone WSL2, and Windows Podman Machine build, registration, library management (`list`, `verify`, `remove`), nested systemd prerequisites, and end-to-end session smoke-test instructions, and make `tests/smoke-systemd.sh` diagnostics platform-neutral.

## Capabilities

### New Capabilities

### Modified Capabilities

- `al2023-systemd-toolchain`: Broaden build, CA handling, recipe generation, registration, and documentation requirements to support native Linux and standalone WSL2 hosts via `build.sh` and align Windows Podman Machine builds via `build.ps1`.

## Impact

- `build.sh` (new), `build.ps1` (breaking flag change: `-Connection` replaced by `-Machine`, adds `-RecipeDir`), `Containerfile` (adds `build-ca` mount secret for `dnf`).
- `.containerignore` and `.gitattributes` (new).
- `README.md` and `tests/smoke-systemd.sh`: full Linux, WSL2, and Windows operator and testing documentation.
- Windows operators who previously passed `-Connection` to `build.ps1` must switch to `-Machine` and keep the checkout and recipe directory on a local Windows drive letter.
