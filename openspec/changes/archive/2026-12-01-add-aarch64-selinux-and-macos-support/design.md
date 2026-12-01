# Design: Add `aarch64`, SELinux Build-CA Staging, and macOS Model B Support

## Upstream Verification (2026-12-01)

- `Containerfile` base image `public.ecr.aws/amazonlinux/amazonlinux@sha256:5c38fd85b00ce8c094315d9b71f671f880052314a22bd25f1a027821bf61d9d7` (`2023.12.20261120.0`) is already a multi-arch OCI manifest list containing:
  - `linux/amd64`: `sha256:b14db410c8ceff43376b548bc3a059ac2b5031fc7b80f051b5642fd871579cf9`
  - `linux/arm64/v8`: `sha256:59a389710751e60661df2675cc1dced337e430c9970f9fe0b701b3f303f7e329`
- AL2023 `2023.12.20261120` `aarch64` mirror verified directly via `mirror.list` and HTTP 200 on `repodata/repomd.xml`:
  - `base_url`: `https://cdn.amazonlinux.com/al2023/core/guids/ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062/aarch64/`
  - `artifact_bases`: `[{"base_url": "https://cdn.amazonlinux.com/al2023/blobstore/"}]`

## Key Design Decisions

1. **Dual-arch mirror profiles (`mirrors/al2023.{x86_64,aarch64}.json`)**:
   - Move `mirrors/al2023.json` -> `mirrors/al2023.x86_64.json` and add `mirrors/al2023.aarch64.json`.
   - `build.sh` and `build.ps1` auto-detect host architecture (normalizing `amd64`/`x64` -> `x86_64`, `arm64` -> `aarch64`) and accept `--arch`/`-Arch`.
   - Under `--mirror-only`/`-MirrorOnly`, any available architecture may be selected without touching Podman.
   - During a full image build on Linux or macOS, `--arch` must match the native host architecture so the built image and installed mirror profile cannot silently disagree.

2. **SELinux-safe build CA staging (`sandbox-ref-48` parity)**:
   - On Linux builds, `build.sh` queries `podman info --format '{{.Host.Security.SELinuxEnabled}}'`, accepting only exact `true` or `false`.
   - Every Linux build stages the selected CA bundle into a newly created private `0700` temporary directory (`umask 077; mktemp -d`) as `0400` `build-ca.pem` via `cat >` (creating a new inode that inherits the directory's SELinux label and never mutating the operator's host file).
   - When `SELinuxEnabled=true`, `build.sh` labels the empty new stage directory with `chcon -t container_file_t -l s0 -- "$build_ca_stage"` unless `stat -c '%C'` already reports `container_file_t:s0` or `findmnt -n -o OPTIONS -T` reports a fixed `context=` mount option.
   - Traps on `EXIT`, `INT`, `TERM`, `HUP` guarantee cleanup of `$build_ca_stage` on success, failure, or signal.

3. **macOS (`Darwin`) native terminal delegation (Model B)**:
   - When `uname -s` is `Darwin` and `--mirror-only` is not set, `build.sh` validates options, paths, and `trusted()` permissions on the Mac, inspects `--machine` (default `${SANDBOX_CONTAINER_MACOS_MACHINE:-podman-machine-default}`) with `CONTAINER_HOST`/`CONTAINER_CONNECTION`/`DOCKER_HOST` unset to confirm `State == "running"` and `Rootful == False`, delegates `bash <kit>/build.sh --arch <arch> --recipe-dir <dir> --no-mirror --no-register-hint [--ca-bundle <file>]` via `podman machine ssh`, verifies the newly written recipe JSON and image ID, atomically writes the mirror profile on macOS (unless `--no-mirror`), and prints native macOS terminal registration commands.
   - On Linux, `--machine` is rejected cleanly so flags are never silently ignored.
   - `build.sh` remains compatible with macOS `/bin/bash` 3.2 (no Bash 4+ syntax).
