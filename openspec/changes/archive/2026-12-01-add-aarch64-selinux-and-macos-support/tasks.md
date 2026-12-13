# Tasks

## 1. Dual-Arch Mirror Profiles & Smoke Script
- [x] 1.1 Create `mirrors/al2023.x86_64.json` and `mirrors/al2023.aarch64.json` (schema 1, `layout: "al2023-cdn"`, LF, UTF-8 without BOM) and remove `mirrors/al2023.json`.
- [x] 1.2 Update `tests/smoke-dnf-mirror.sh` to select `mirrors/al2023.<arch>.json` from `uname -m`.

## 2. Installers (`build.sh` & `build.ps1`)
- [x] 2.1 Update `build.sh` with `--arch`, `--machine` (macOS `Darwin` Podman Machine delegation), SELinux-safe CA bundle staging (`SELinuxEnabled`, `container_accessible`, `chcon -t container_file_t -l s0`, `0400` `build-ca.pem`, trap cleanup), and architecture-matched recipe notes.
- [x] 2.2 Update `build.ps1` with `-Arch` auto-detection/normalization, `mirrors\al2023.<arch>.json`, passing `--arch` to `build.sh` in the Podman Machine, and rejecting unsupported architectures before invoking Podman.

## 3. Documentation & Tests
- [x] 3.1 Update `README.md` with architecture status table, `--arch`/`-Arch`/`--machine`, SELinux CA staging behavior, dual-arch split-CDN URLs, and macOS Apple Silicon Podman Machine (Model B, `sandbox-ref-47+` / `sandbox-ref-48+`) section.
- [x] 3.2 Update `tests/test_build_sh.py` (SELinux CA staging & cleanup tests, macOS `Darwin` delegation tests, dual-arch `--arch` / `sandbox-container` split-CDN routing tests, `aarch64` smoke test, `README.md` checks) and `tests/build_ps1_tests.ps1`.

## 4. Verification
- [x] 4.1 Validate OpenSpec change strictly (`openspec validate add-aarch64-selinux-and-macos-support --strict`).
- [x] 4.2 Run `tests/test_build_sh.py` in `localhost/docgen:1.0.0` with `SANDBOX_CONTAINER_DIR=/sandbox`, run ShellCheck 0.11.0 on `build.sh`, `tests/smoke-systemd.sh`, and `tests/smoke-dnf-mirror.sh`, and run `git diff --check`.
- [x] 4.3 Follow-up after closure: run `tests/build_ps1_tests.ps1` on Windows PowerShell 5.1/7 and run live `./build.sh`, `tests/smoke-systemd.sh`, and `tests/smoke-dnf-mirror.sh` on a real Apple Silicon macOS Podman Machine (`Enforcing` SELinux). (closed 2026-12-13: superseded by the v1.0.0 release smoke runs on macOS Apple Silicon and Windows 11 x86_64)
