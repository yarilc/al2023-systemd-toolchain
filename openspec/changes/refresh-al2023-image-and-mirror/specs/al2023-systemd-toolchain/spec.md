# Spec Delta

## MODIFIED Requirements

### Requirement: Generate a recipe for the built image
After build and ID inspection succeed, `build.sh` SHALL atomically write a schema 2 recipe (`al2023-systemd`, `default: false`, `registries: ["al2023"]`, notes under 300 chars citing `--hull-mirror add <file>`) binding the `sha256:` ID to `localhost/al2023-systemd:1.0.0`, plus the architecture-matched mirror profile (unless `--no-mirror`) in a `0700` `trusted()` dir outside the kit. `--mirror-only`/`-MirrorOnly` SHALL install only the mirror profile without Podman.

#### Scenario: Build and generate the recipe
- **WHEN** the image build and inspection succeed on Linux, standalone WSL2, macOS Podman Machine, or Windows Podman Machine
- **THEN** `al2023-systemd-1.0.0.json` records the full `sha256:` ID and `registries: ["al2023"]`, `al2023-mirror-<release>-<arch>.json` is an exact LF copy of `mirrors/al2023.<arch>.json` (in a `0700` dir on Unix), and no temporary files remain

#### Scenario: Custom mirror name, default flag, and mirror-only install
- **WHEN** an operator passes `--mirror-name corporate-al2023 --mirror-default --mirror-only` (or PowerShell equivalents, optionally with `--arch aarch64` / `-Arch arm64`)
- **THEN** `corporate-al2023-mirror-<release>-<arch>.json` is written atomically (LF, UTF-8 without BOM) with `"name": "corporate-al2023"`, `"default": true`, `layout: "al2023-cdn"`, and the `blobstore` `artifact_bases` preserved without invoking Podman, while invalid mirror names fail before writing anything

#### Scenario: Select aarch64 mirror profile or reject unsupported architecture
- **WHEN** an operator requests `--arch aarch64` or `--arch arm64` under `--mirror-only` (or requests an unsupported architecture like `--arch riscv64`, or requests a non-native `--arch` during a full image build)
- **THEN** `--mirror-only` installs `al2023-mirror-<release>-aarch64.json`, while unsupported or mismatched build architectures exit nonzero before building or writing anything

#### Scenario: Recipe directory inside the kit
- **WHEN** an operator selects a recipe directory equal to or inside the kit directory
- **THEN** the script exits nonzero before building and explains that recipes must stay outside session-writable workspaces

#### Scenario: Untrusted ancestor directory or symlink refused on Unix
- **WHEN** `./build.sh` writes a mirror profile to a directory under a group/world-writable ancestor (such as `/tmp` or `0775` parent) or a symlink directory
- **THEN** it exits nonzero before building or writing any file with an actionable permissions diagnostic

#### Scenario: Build or inspection fails
- **WHEN** the image build or inspection fails
- **THEN** the command exits nonzero, identifies the failed step, publishes no recipe or mirror profile for that attempt, and prints no registration command

### Requirement: Publish a companion Amazon Linux 2023 RPM mirror profile
The project SHALL ship `mirrors/al2023.x86_64.json` and `mirrors/al2023.aarch64.json`, each conforming to mirror schema 1 with `name: "al2023"`, `default: false`, and one `core` RPM upstream using `layout: "al2023-cdn"` locked to the official core GUID for the image's admitted AL2023 release and target architecture plus `artifact_bases` at `https://cdn.amazonlinux.com/al2023/blobstore/`. Neither SHALL declare LAN `addresses` or credentials.

#### Scenario: Inspect the bundled Amazon Linux 2023 mirror profile
- **WHEN** an operator or test loads `mirrors/al2023.x86_64.json`
- **THEN** it validates under sandbox mirror policy with `default: false`, `revision: "<release>-x86_64"`, `layout: "al2023-cdn"`, the locked `<release>` `x86_64` core URL for the admitted image release in `Containerfile`, and the `blobstore` artifact base

#### Scenario: Inspect the bundled aarch64 Amazon Linux 2023 mirror profile
- **WHEN** an operator or test loads `mirrors/al2023.aarch64.json`
- **THEN** it validates under sandbox mirror policy with `default: false`, `revision: "<release>-aarch64"`, `layout: "al2023-cdn"`, the locked `<release>` `aarch64` core URL for the admitted image release in `Containerfile`, and the `blobstore` artifact base
