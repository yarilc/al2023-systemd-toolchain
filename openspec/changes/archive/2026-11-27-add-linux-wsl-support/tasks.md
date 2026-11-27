# Tasks

## 1. Add build-time CA secret support and Linux/WSL2 `build.sh`

- [x] 1.1 Update `Containerfile` to mount `--mount=type=secret,id=build-ca,required=true` in the `RUN` step and direct `dnf` to verify HTTPS with `/run/secrets/build-ca` (confining the CA bundle strictly to the build step). Add `.gitattributes` enforcing LF line endings on `Containerfile` and `*.sh`, and replace `.containerignore` with a deny-list excluding `.git`, `.agents`, `.claude`, `openspec`, `tests`, `*.md`, `build.sh`, and `build.ps1` so `--secret id=build-ca` works over local `unix://` Podman connections. Verify `Containerfile` directives and `.gitattributes`/`.containerignore` rules.
- [x] 1.2 Add `build.sh` implementing the operator CLI (`--recipe-dir DIR`, `--ca-bundle FILE`, `--no-register-hint`, `-h|--help`), refusing recipe directories inside the kit, refusing root, rootful Podman, `CONTAINER_CONNECTION`, and non-`unix://` `CONTAINER_HOST`, auto-detecting or loading `--ca-bundle`, building `localhost/al2023-systemd:1.0.0` with `--secret id=build-ca`, inspecting and validating the `sha256:` image ID, atomically writing `al2023-systemd-1.0.0.json` (UTF-8 without BOM, schema 2) to `${XDG_CONFIG_HOME:-$HOME/.config}/al2023-systemd-toolchain` by default, and printing the registration command naming all shared wrappers unless `--no-register-hint` is passed. Verify with `bash -n build.sh`, `shellcheck build.sh` (if installed), and fake-`podman` tests covering success, `--recipe-dir`, `--ca-bundle`, `--no-register-hint`, recipe-dir-in-kit refusal, rootful refusal, remote-engine refusal, failed build (no recipe written), and sandbox recipe schema validation.

## 2. Align `build.ps1` with `build.sh` via `podman machine ssh`

- [x] 2.1 Refactor `build.ps1` to replace `-Connection` with `-Machine` (default `podman-machine-default`) and add `-RecipeDir` (default `%LOCALAPPDATA%\al2023-systemd-toolchain`), refuse a recipe directory inside the kit or paths not on a local Windows drive letter, verify the machine state is `running`, run `build.sh --recipe-dir <machineRecipeDir> --no-register-hint` inside the machine via `podman.exe machine ssh`, detect failure via exit status and updated recipe write time, and print the Windows registration command naming all shared wrappers. Verify PowerShell syntax/logic (via `pwsh` / PSScriptAnalyzer if available, or static review against `docgen-toolchain/build.ps1`) and confirm no duplicate recipe JSON remains in `build.ps1`.

## 3. Update documentation and smoke-test diagnostics

- [x] 3.1 Update `README.md` with `## Operators` (`### Linux and WSL` and `### Windows (Podman Machine)`) and `## Verify systemd in the session`, covering prerequisites (rootless Podman, CA bundle / `--ca-bundle` / `podman machine set --import-native-ca`, cgroup v2 with `systemd` manager, `systemd=true` in `/etc/wsl.conf` on WSL2, keeping kit and recipes on the native WSL2 Linux filesystem outside workspaces), all `build.sh` and `build.ps1` options (noting `-Machine` and `-RecipeDir`), library management (`add`, `list`, `verify`, `remove`, upgrades while sessions are closed, Podman Machine recreation), and end-to-end session smoke tests. Verify every documented flag, default path, and command matches `build.sh`, `build.ps1`, and `tests/smoke-systemd.sh`.
- [x] 3.2 Update `tests/smoke-systemd.sh` so the missing-image error message is platform-neutral and points to `README.md` instead of Windows PowerShell only. Verify with `bash -n tests/smoke-systemd.sh` and a missing-image diagnostic check.

## 4. End-to-end validation on Linux, WSL2, and Windows

- [x] 4.1 Verify in-session readiness and offline checks: confirm `al2023-systemd` in `/toolchains/toolchains.md`, confirm the offline recipe check passes, confirm `amazonlinux` repo inherits `sslcacert='/run/secrets/build-ca'` in AL2023 `dnf` 4.14.0, confirm `./build.sh` refuses the session's remote `CONTAINER_HOST`, run `bash tests/smoke-systemd.sh localhost/al2023-systemd:1.0.0`, and confirm clean container removal.

Verified on 2026-11-27 in the offline sandbox session:
- Confirmed `al2023-systemd 1.0.0` in `/toolchains/toolchains.md` and passed the offline recipe check (`systemd 252 (252.23-15.amzn2023)`).
- Confirmed directly in AL2023 `dnf` 4.14.0 (`localhost/al2023-systemd:1.0.0`) that `amazonlinux` repo inherits `sslcacert='/run/secrets/build-ca'` from `[main]` (`--setopt=sslcacert=/run/secrets/build-ca`).
- Confirmed `./build.sh` refuses the session's `CONTAINER_HOST=tcp://127.0.0.1:2375` with exit code 1 before invoking Podman, and passed all 9 fake-`podman` unit checks plus `sandbox-container/setup/toolchains.py` `validate_recipe`.
- Ran `bash tests/smoke-systemd.sh localhost/al2023-systemd:1.0.0`: `systemd boot state: running`, `al2023-systemd-smoke.service` active with journal verified, `Amazon Linux 2023 systemd smoke test passed.`, no remaining containers.

## Workflow follow-up

- On a native Linux host and/or standalone WSL2 Linux distribution with rootless Podman and network access, follow `README.md` to run `./build.sh`, verify `dnf` succeeds using `--secret id=build-ca` and no build CA certificate exists in the built image layers, register the generated recipe from `~` with `--container-toolchain add`, and rerun `bash tests/smoke-systemd.sh localhost/al2023-systemd:1.0.0` in a sandbox session.
- On a Windows host with a running Podman Machine, run `.\build.ps1` (and `.\build.ps1 -RecipeDir ...`) to verify the refactored PowerShell delegation (`-Machine`, `-RecipeDir`) end to end.
