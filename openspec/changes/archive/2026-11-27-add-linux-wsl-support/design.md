# Design

## Context

`al2023-systemd-toolchain` builds `localhost/al2023-systemd:1.0.0` from a digest-pinned Amazon Linux 2023 base on public ECR and installs `systemd` from the matching locked AL2023 release repository. Today the repository has only `build.ps1` (which calls `podman.exe --connection` directly from Windows), no `build.sh`, no `.gitattributes`, an allow-list `.containerignore`, and no build-time CA secret for `dnf` in `Containerfile`. See [proposal.md](proposal.md) for motivation and [specs/al2023-systemd-toolchain/spec.md](specs/al2023-systemd-toolchain/spec.md) for updated requirements.

## Goals / Non-Goals

**Goals:**
- Align `al2023-systemd-toolchain` with the same operator build contract used by `docgen-toolchain` and `ubuntu-24.04-systemd-toolchain`: one `build.sh` for Linux and standalone WSL2, and `build.ps1` running `build.sh` inside the Windows Podman Machine via `podman machine ssh`.
- Support TLS-intercepting corporate proxies during `dnf install systemd` by confining the CA bundle to the `build-ca` build secret (never persisting it in any image layer).
- Provide complete Linux, standalone WSL2, and Windows Podman Machine documentation, lifecycle guidance, and platform-neutral smoke-test diagnostics.

**Non-Goals:**
- Changing the pinned Amazon Linux 2023 base digest (`2023.12.20261120`) or the runtime behavior of the resulting systemd image.
- Supporting remote Windows Podman connections over arbitrary non-machine connections from `build.ps1` (replaced by `-Machine` against the sandbox's Podman Machine, matching the sibling toolchains).

## Decisions

1. **Confine the build CA bundle to the `dnf` step in `Containerfile`.**
   - Update `Containerfile`'s `RUN` instruction to use `--mount=type=secret,id=build-ca,required=true`.
   - Pass the mounted secret to `dnf` via `--setopt=sslcacert=/run/secrets/build-ca` (and `SSL_CERT_FILE=/run/secrets/build-ca` / `CURL_CA_BUNDLE=/run/secrets/build-ca` in the same `RUN` command so both `librepo` and `libcurl` honor it regardless of repo file overrides; verify during the real build that `dnf` succeeds and that no build CA certificate exists in any saved image layer).
   - *Alternative considered*: Installing the CA into `/etc/pki/ca-trust/source/anchors/` and running `update-ca-trust`. Rejected because modifying system trust inside the image risks leaking the host CA into the built image unless carefully reverted, whereas reading `/run/secrets/build-ca` directly leaves the image filesystem completely clean.

2. **Add standalone `build.sh` matching `docgen-toolchain/build.sh` and `ubuntu-24.04-systemd-toolchain/build.sh`.**
   - Interface: `./build.sh [--recipe-dir DIR] [--ca-bundle FILE] [--no-register-hint] [-h|--help]`.
   - Default recipe directory: `${XDG_CONFIG_HOME:-$HOME/.config}/al2023-systemd-toolchain`, writing `al2023-systemd-1.0.0.json`.
   - Engine & path guards before building:
     - Resolve `recipe_dir=$(realpath -m -- "$recipe_dir")` and refuse if equal to or inside `$kit`.
     - Require `podman`, refuse `CONTAINER_CONNECTION`, refuse non-`unix://` `CONTAINER_HOST`, refuse `id -u == 0`, verify `podman info --format '{{.Host.Security.Rootless}}'` equals `true`.
     - Auto-detect CA bundle (`/etc/ssl/certs/ca-certificates.crt`, `/etc/pki/tls/certs/ca-bundle.crt`) or use `--ca-bundle FILE`, checking readability.
   - Build `localhost/al2023-systemd:1.0.0` with `--secret "id=build-ca,src=$ca_bundle"`, inspect exact ID via `podman image inspect --format '{{.Id}}' "$image"`, validate `^(sha256:)?[0-9a-f]{64}$`, and normalize to `sha256:<hex>`.
   - Atomically stage and write the schema 2 JSON recipe (`mktemp`, `chmod 0644`, `mv -f`, UTF-8 without BOM) directly from `build.sh` so no extra host tool (`jq`/Python) is needed inside the Podman Machine.
   - Print the absolute recipe path and `sandbox-container --container-toolchain add <quoted-recipe>` (naming all shared wrappers), unless `--no-register-hint` is set.

3. **Align `build.ps1` via `podman machine ssh` (BREAKING flag change).**
   - Replace `-Connection` with `-Machine` (default `podman-machine-default`) and add `-RecipeDir` (default `%LOCALAPPDATA%\al2023-systemd-toolchain`).
   - Validate kit and `-RecipeDir` are outside each other and on local Windows drive letters, inspect that `$Machine` is `running`, run `podman.exe machine ssh $Machine "bash '<machineKit>/build.sh' --recipe-dir '<machineRecipeDir>' --no-register-hint"`, confirm both exit status and updated recipe mtime, and print the Windows registration command naming all shared wrappers.
   - *Alternative considered*: Keeping `build.ps1` using `podman.exe --connection` directly. Rejected because remote Windows builds cannot access the Podman Machine's native CA bundle (`/etc/pki/tls/certs/ca-bundle.crt` imported via `podman machine set --import-native-ca`), duplicate recipe serialization in PowerShell, and diverge from `docgen-toolchain` and `ubuntu-24.04-systemd-toolchain`.

4. **Deny-list `.containerignore` and LF `.gitattributes`.**
   - Replace the allow-list `.containerignore` (`**` / `!Containerfile`) with a deny-list (`.git`, `.agents`, `.claude`, `openspec`, `tests`, `*.md`, `build.sh`, `build.ps1`) so `--secret id=build-ca` works over local `unix://` Podman connections.
   - Add `.gitattributes` enforcing `Containerfile text eol=lf` and `*.sh text eol=lf` so Windows checkouts keep `build.sh` and `tests/smoke-systemd.sh` executable inside Linux/WSL/Podman Machine.

5. **Documentation and smoke-test updates.**
   - Update `README.md` with `## Operators` (`### Linux and WSL`, `### Windows (Podman Machine)`) and `## Verify systemd in the session`, covering rootless Podman, CA trust (`--ca-bundle` / `podman machine set --import-native-ca`), nested systemd prerequisites (cgroup v2, `systemd` manager, `systemd=true` in `/etc/wsl.conf`, native WSL2 Linux FS vs `/mnt/c`), `--container-toolchain add|list|verify|remove` with any shared wrapper, and end-to-end session smoke tests.
   - Make `tests/smoke-systemd.sh` line 33 platform-neutral (pointing to `README.md` without `"from Windows PowerShell"`).

## Risks / Trade-offs

- **Breaking PowerShell parameter change (`-Connection` -> `-Machine`)** -> Document clearly in `README.md` and `proposal.md`; both defaults target `podman-machine-default`, so operators running `.\build.ps1` with no flags are unaffected.
- **AL2023 `dnf` repo TLS configuration with `--setopt=sslcacert`** -> Verify during implementation on a real Linux/WSL2 host that `dnf` uses `/run/secrets/build-ca` (testing both normal build and that no CA file is present in `podman save` / image layers) and re-smoke-test `build.ps1` on Windows Podman Machine when available.
- **Local Windows drive constraint in `build.ps1`** -> Same constraint already required by `sandbox-container`, `docgen-toolchain`, and `ubuntu-24.04-systemd-toolchain`; `build.ps1` fails fast with a clear message before building.

## Migration Plan

- Operators on Windows who previously ran `.\build.ps1 -Connection <name>` switch to `.\build.ps1 -Machine <name>` and ensure the checkout and recipe directory reside on a local Windows drive.
- Operators on Windows behind a corporate TLS-intercepting proxy import Windows root certificates into the Podman Machine once (`podman machine set --import-native-ca`), matching `docgen-toolchain` and `ubuntu-24.04-systemd-toolchain`.
- Operators on Linux and standalone WSL2 run `./build.sh` directly from a checkout outside session workspaces.
