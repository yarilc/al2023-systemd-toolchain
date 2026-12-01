# al2023-systemd-toolchain Specification

## Purpose

Provides a reproducible dual-architecture (`x86_64` and `aarch64`) Amazon Linux 2023 target that can run systemd and support end-to-end service tests in a sandbox session, paired with companion split-CDN RPM mirror profiles.

## Requirements

### Requirement: Build an Amazon Linux 2023 systemd image
`build.sh` (Linux, WSL2, macOS) and `build.ps1` (Windows) SHALL build `localhost/al2023-systemd:1.0.0` from the multi-arch AL2023 base with `--secret id=build-ca` and `/sbin/init`. On Linux, `build.sh` SHALL enforce local rootless Podman and stage the CA bundle (`0400`) in a private temporary directory labeled for SELinux when enabled. macOS and Windows builds SHALL delegate via `podman machine ssh`. Both SHALL accept `--arch`/`-Arch` and `--machine`/`-Machine`.

#### Scenario: Build on native Linux or standalone WSL2
- **WHEN** an operator runs `./build.sh` on a native Linux host (`x86_64` or `aarch64`) or standalone WSL2 distribution with local rootless Podman and access to public ECR and the Amazon Linux 2023 RPM repository (including behind a TLS-intercepting proxy trusted via the system CA bundle or `--ca-bundle`)
- **THEN** the local rootless engine has `localhost/al2023-systemd:1.0.0` with Amazon Linux 2023 and systemd installed, `/sbin/init` as its default command, and no build CA bundle or `mirrors/` directory baked into the image

#### Scenario: Stage build CA bundle safely for SELinux-enforcing builds
- **WHEN** `./build.sh` builds on Linux with Podman reporting `SELinuxEnabled=true` (or `false`) and a system or custom `--ca-bundle`
- **THEN** it stages the CA bundle bytes into a private `0700` temporary directory as `0400` `build-ca.pem` (labeling the new directory `container_file_t:s0` via `chcon` on SELinux-enforcing engines unless already accessible or on a fixed-context mount), passes only the staged copy to `podman build --secret id=build-ca,src=...`, never modifies the operator's file, and removes the temporary directory on exit or failure

#### Scenario: Refuse unsupported Linux/WSL2 engine configuration
- **WHEN** `./build.sh` is invoked on Linux as root, against a rootful Podman engine, with an unverifiable `SELinuxEnabled` response, with `--machine`, with `CONTAINER_CONNECTION` set, or with a non-`unix://` `CONTAINER_HOST`
- **THEN** it exits nonzero before building and states the engine requirement

#### Scenario: Build on Apple Silicon macOS Podman Machine
- **WHEN** an operator runs `./build.sh` from a native macOS terminal (`Darwin`, `arm64`) with a running rootless Podman Machine and shared checkout/output paths
- **THEN** `build.sh` validates inputs locally, inspects the selected machine (`--machine` or `SANDBOX_CONTAINER_MACOS_MACHINE`, default `podman-machine-default`), runs `build.sh --arch aarch64 --recipe-dir ... --no-mirror --no-register-hint` inside the machine via `podman machine ssh`, writes the `aarch64` mirror profile on macOS (unless `--no-mirror`), and prints native macOS terminal registration commands

#### Scenario: Build on Windows Podman Machine
- **WHEN** an operator invokes `.\build.ps1` in PowerShell with the target rootless Podman Machine running on a local Windows drive and access to public ECR and the Amazon Linux 2023 RPM repository
- **THEN** `build.ps1` runs `build.sh --arch <arch> --no-mirror --no-register-hint` inside that machine using the machine's CA bundle, builds `localhost/al2023-systemd:1.0.0` in the machine's rootless engine, and writes both the recipe and the architecture-matched mirror profile to the Windows output directory

### Requirement: Generate a recipe for the built image
After build and ID inspection succeed, `build.sh` SHALL atomically write a schema 2 recipe (`al2023-systemd`, `default: false`, `registries: ["al2023"]`, notes under 300 chars citing `--container-mirror add <file>`) binding the `sha256:` ID to `localhost/al2023-systemd:1.0.0`, plus the architecture-matched mirror profile (unless `--no-mirror`) in a `0700` `trusted()` dir outside the kit. `--mirror-only`/`-MirrorOnly` SHALL install only the mirror profile without Podman.

#### Scenario: Build and generate the recipe
- **WHEN** the image build and inspection succeed on Linux, standalone WSL2, macOS Podman Machine, or Windows Podman Machine
- **THEN** `al2023-systemd-1.0.0.json` records the full `sha256:` ID and `registries: ["al2023"]`, `al2023-mirror-2023.12.20261120-<arch>.json` is an exact LF copy of `mirrors/al2023.<arch>.json` (in a `0700` dir on Unix), and no temporary files remain

#### Scenario: Custom mirror name, default flag, and mirror-only install
- **WHEN** an operator passes `--mirror-name corporate-al2023 --mirror-default --mirror-only` (or PowerShell equivalents, optionally with `--arch aarch64` / `-Arch arm64`)
- **THEN** `corporate-al2023-mirror-2023.12.20261120-<arch>.json` is written atomically (LF, UTF-8 without BOM) with `"name": "corporate-al2023"`, `"default": true`, `layout: "al2023-cdn"`, and the `blobstore` `artifact_bases` preserved without invoking Podman, while invalid mirror names fail before writing anything

#### Scenario: Select aarch64 mirror profile or reject unsupported architecture
- **WHEN** an operator requests `--arch aarch64` or `--arch arm64` under `--mirror-only` (or requests an unsupported architecture like `--arch riscv64`, or requests a non-native `--arch` during a full image build)
- **THEN** `--mirror-only` installs `al2023-mirror-2023.12.20261120-aarch64.json`, while unsupported or mismatched build architectures exit nonzero before building or writing anything

#### Scenario: Recipe directory inside the kit
- **WHEN** an operator selects a recipe directory equal to or inside the kit directory
- **THEN** the script exits nonzero before building and explains that recipes must stay outside session-writable workspaces

#### Scenario: Untrusted ancestor directory or symlink refused on Unix
- **WHEN** `./build.sh` writes a mirror profile to a directory under a group/world-writable ancestor (such as `/tmp` or `0775` parent) or a symlink directory
- **THEN** it exits nonzero before building or writing any file with an actionable permissions diagnostic

#### Scenario: Build or inspection fails
- **WHEN** the image build or inspection fails
- **THEN** the command exits nonzero, identifies the failed step, publishes no recipe or mirror profile for that attempt, and prints no registration command

### Requirement: Print a registration command that the wrappers accept
Unless `--no-register-hint`/`-NoRegisterHint` is given, `build.sh` and `build.ps1` SHALL print the installed file paths and separate shell-quoted registration blocks from the kit directory (or `tests/` when the kit's parent contains the output directory): `--container-toolchain add` for `al2023-systemd` (unless `--mirror-only`/`-MirrorOnly`), and separately optional `--container-mirror add` and `verify` commands (unless `--no-mirror`). Neither script SHALL mutate sandbox libraries.

#### Scenario: Printed command on Linux or WSL
- **WHEN** `./build.sh` finishes with the kit at `~/kits/al2023-systemd-toolchain` and the default recipe directory
- **THEN** it prints `cd <kit> && sandbox-container --container-toolchain add <recipe>` followed separately by `cd <kit> && sandbox-container --container-mirror add <mirror>` and `sandbox-container --container-mirror verify al2023`, with absolute quoted paths that pass wrapper location checks regardless of worktree scope

#### Scenario: Kit cloned directly in the home directory
- **WHEN** the kit's parent directory contains the output directory, for example the kit at `~/al2023-systemd-toolchain` or `C:\Users\me\al2023-systemd-toolchain` with the default recipe directory
- **THEN** every printed registration command enters the kit's `tests` directory, and running them passes the wrappers' writable-mount checks whether or not setup saved the worktree scope

#### Scenario: Printed command on Windows
- **WHEN** `.\build.ps1` finishes
- **THEN** it prints PowerShell commands using `Set-Location -LiteralPath '<registration directory>'` and single-quoted Windows paths (with apostrophes doubled and no machine path) for `al2023-systemd`, and separately for optional `--container-mirror add` and `verify`

#### Scenario: Registration hint suppressed or install failed
- **WHEN** `build.sh` runs with `--no-register-hint`, `build.ps1` runs with `-NoRegisterHint`, or either script fails
- **THEN** it prints no registration command

### Requirement: Register and use the image offline
The recipe SHALL copy the local image into the shared toolchain library and verify AL2023 and systemd offline. `README.md` SHALL cover native Linux (`x86_64` and `aarch64`), WSL2, Windows, and macOS Apple Silicon (Model B, `sandbox-ref-47+` / `sandbox-ref-48+`): prerequisites, `--arch`/`--machine`, SELinux CA staging, optional mirror registration, explicit mirror activation, split-CDN `dnf` `gpgcheck=1`, `/toolchains/toolchains.md`, and both smoke tests.

#### Scenario: Register for a running session
- **WHEN** an operator registers the recipe on the Linux/WSL2 host or Podman Machine hosting a session that already has a container engine
- **THEN** the offline recipe check succeeds and the session can launch the registered image under the documented local reference without pulling it

#### Scenario: Follow the README on Linux or WSL2
- **WHEN** an operator on native Linux or a standalone WSL2 distribution follows the README
- **THEN** they can build with `./build.sh`, register the recipe and optional mirror profile with the commands it prints, verify the entry in `/toolchains/toolchains.md`, and execute `tests/smoke-systemd.sh` in a sandbox session

#### Scenario: Follow the README on Apple Silicon macOS
- **WHEN** an operator reads the macOS section of `README.md`
- **THEN** it documents running `./build.sh` and the printed sandbox wrapper commands directly from a native macOS terminal (`sandbox-ref-47+` / `sandbox-ref-48+`) without manual `podman machine ssh`, `$HOME` shared paths, host CA trust behind proxies, and Podman Machine recreation

#### Scenario: README registration commands pass the location check
- **WHEN** an operator copies a registration example from the README on Linux, WSL, Windows, or macOS
- **THEN** the example does not change to the home directory before `add`, and states that the commands printed by the build are the ones to run

#### Scenario: Operator configures DNF through the AL2023 split-CDN mirror
- **WHEN** an operator reads the mirror section of the README
- **THEN** it explains that `al2023-systemd` is image-only (`default: false`) so `al2023` must be activated via `--mirror-default` or `.sandbox-mirrors.json`, and provides verified split-CDN `dnf` `gpgcheck=1` commands targeting `http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062/<arch>/` (`x86_64` and `aarch64`) with `RPM-GPG-KEY-amazon-linux-2023`

### Requirement: Verify systemd in a nested container
The project SHALL provide an offline smoke test (`tests/smoke-systemd.sh`) that checks systemd as PID 1, observes a boot state of `running` or `degraded`, runs a transient unit and verifies its output in the journal. The test SHALL use the rootless session engine, remove the container it creates, and emit platform-neutral diagnostics that apply across native Linux, standalone WSL2, and Windows Podman Machine sessions.

#### Scenario: Pass the systemd smoke test
- **WHEN** a developer runs the smoke test with the image registered and the session engine eligible for nested systemd
- **THEN** the test confirms boot, unit and journal checks and exits successfully after removing the container

#### Scenario: Fail a systemd smoke test
- **WHEN** the image is missing, the test cannot start the container, or a check fails or exceeds its deadline
- **THEN** the test exits nonzero, identifies the failed step with a platform-neutral diagnostic (pointing to `README.md` when the image is missing), and removes any test container it created

### Requirement: Publish a companion Amazon Linux 2023 RPM mirror profile
The project SHALL ship `mirrors/al2023.x86_64.json` and `mirrors/al2023.aarch64.json`, each conforming to mirror schema 1 with `name: "al2023"`, `default: false`, and one `core` RPM upstream using `layout: "al2023-cdn"` locked to GUID `ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062` for `<arch>/` plus `artifact_bases` at `https://cdn.amazonlinux.com/al2023/blobstore/`. Neither SHALL declare LAN `addresses` or credentials.

#### Scenario: Inspect the bundled Amazon Linux 2023 mirror profile
- **WHEN** an operator or test loads `mirrors/al2023.x86_64.json`
- **THEN** it validates under sandbox mirror policy with `default: false`, `revision: "2023.12.20261120-x86_64"`, `layout: "al2023-cdn"`, the locked `2023.12.20261120` `x86_64` core URL matching `Containerfile`, and the `blobstore` artifact base

#### Scenario: Inspect the bundled aarch64 Amazon Linux 2023 mirror profile
- **WHEN** an operator or test loads `mirrors/al2023.aarch64.json`
- **THEN** it validates under sandbox mirror policy with `default: false`, `revision: "2023.12.20261120-aarch64"`, `layout: "al2023-cdn"`, the locked `2023.12.20261120` `aarch64` core URL matching `Containerfile`, and the `blobstore` artifact base

### Requirement: Verify Amazon Linux 2023 DNF through the dependency mirror
The project SHALL provide an LF-encoded mirror smoke test (`tests/smoke-dnf-mirror.sh`) for `mirror` or `provider` sessions with `al2023` active. It SHALL derive the split-CDN path from `mirrors/al2023.<arch>.json` (`x86_64` or `aarch64`), verify `repomd.xml` availability, install a package (default `tree`) inside a disposable `al2023-systemd` container using `dnf` with `gpgcheck=1` and `RPM-GPG-KEY-amazon-linux-2023`, verify `--network=none` isolation, and remove its containers on exit.

#### Scenario: Mirror DNF smoke test installs a signed RPM through the split CDN
- **WHEN** a developer runs `bash tests/smoke-dnf-mirror.sh [image] [package]` on `x86_64` or `aarch64` in a `mirror` or `provider` session with `localhost/al2023-systemd:1.0.0` and an active `al2023` mirror profile
- **THEN** it verifies the architecture-matched split-CDN `repomd.xml` on `127.0.0.1:18081`, installs the package with `gpgcheck=1` and `RPM-GPG-KEY-amazon-linux-2023`, confirms `--network=none` isolation, exits `0`, and removes its containers

#### Scenario: Mirror DNF smoke test reports missing image or inactive mirror
- **WHEN** the image is unavailable or the local mirror does not serve the AL2023 split-CDN `repomd.xml`
- **THEN** `tests/smoke-dnf-mirror.sh` exits nonzero with a diagnostic pointing to `README.md` (mentioning `--mirror-default` and `.sandbox-mirrors.json`) and leaves no container behind
