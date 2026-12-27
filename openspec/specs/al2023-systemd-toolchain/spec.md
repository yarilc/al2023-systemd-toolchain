# al2023-systemd-toolchain Specification

## Purpose

Provides a reproducible dual-architecture (`x86_64` and `aarch64`) Amazon Linux 2023 target that can run systemd and support end-to-end service tests in a sandbox session, paired with companion split-CDN RPM mirror profiles.

## Requirements

### Requirement: Build an Amazon Linux 2023 systemd image
`build.sh` (Linux, WSL2, macOS) and `build.ps1` (Windows) SHALL build `localhost/al2023-systemd:1.1.0` from the multi-arch AL2023 base with `--secret id=build-ca` and `/sbin/init`. On Linux, `build.sh` SHALL enforce local rootless Podman and stage the CA bundle (`0400`) in a private temporary directory labeled for SELinux when enabled. macOS and Windows builds SHALL delegate via `podman machine ssh`. Both SHALL accept `--arch`/`-Arch` and `--machine`/`-Machine`.

#### Scenario: Build on native Linux or standalone WSL2
- **WHEN** an operator runs `./build.sh` on a native Linux host (`x86_64` or `aarch64`) or standalone WSL2 distribution with local rootless Podman and access to public ECR and the Amazon Linux 2023 RPM repository (including behind a TLS-intercepting proxy trusted via the system CA bundle or `--ca-bundle`)
- **THEN** the local rootless engine has `localhost/al2023-systemd:1.1.0` with Amazon Linux 2023 and systemd installed, `/sbin/init` as its default command, and no build CA bundle or `mirrors/` directory baked into the image

#### Scenario: Stage build CA bundle safely for SELinux-enforcing builds
- **WHEN** `./build.sh` builds on Linux with Podman reporting `SELinuxEnabled=true` (or `false`) and a system or custom `--ca-bundle`
- **THEN** it stages the CA bundle bytes into a private `0700` temporary directory as `0400` `build-ca.pem` (labeling the new directory `container_file_t:s0` via `chcon` on SELinux-enforcing engines unless already accessible or on a fixed-context mount), passes only the staged copy to `podman build --secret id=build-ca,src=...`, never modifies the operator's file, and removes the temporary directory on exit or failure

#### Scenario: Refuse unsupported Linux/WSL2 engine configuration
- **WHEN** `./build.sh` is invoked on Linux as root, against a rootful Podman engine, with an unverifiable `SELinuxEnabled` response, with `--machine`, with `CONTAINER_CONNECTION` set, or with a non-`unix://` `CONTAINER_HOST`
- **THEN** it exits nonzero before building and states the engine requirement

#### Scenario: Build on Apple Silicon macOS Podman Machine
- **WHEN** an operator runs `./build.sh` from a native macOS terminal (`Darwin`, `arm64`) with the dedicated rootless machine that a wrapper's setup created and shared checkout/output paths
- **THEN** `build.sh` validates inputs locally, runs `build.sh --arch aarch64 --recipe-dir ... --no-mirror --no-register-hint` inside the selected machine (default `hull`) via `podman machine ssh` under the machine lease, writes the `aarch64` mirror profile on macOS (unless `--no-mirror`), and prints native macOS terminal registration commands

#### Scenario: Build on Windows Podman Machine
- **WHEN** an operator invokes `.\build.ps1` in PowerShell from a local Windows drive with the dedicated rootless machine that a wrapper's setup created and access to public ECR and the Amazon Linux 2023 RPM repository
- **THEN** `build.ps1` runs `build.sh --arch <arch> --no-mirror --no-register-hint` inside the selected machine (default `hull`) under the machine lease, using the machine's CA bundle, builds `localhost/al2023-systemd:1.1.0` in the machine's rootless engine, and writes both the recipe and the architecture-matched mirror profile to the Windows output directory

### Requirement: Generate a recipe for the built image
After build and ID inspection succeed, `build.sh` SHALL atomically write a schema 2 recipe (`al2023-systemd`, `default: false`, `registries: ["al2023"]`, notes under 300 chars citing `--hull-mirror add <file>`) binding the `sha256:` ID to `localhost/al2023-systemd:1.1.0`, plus the architecture-matched mirror profile (unless `--no-mirror`) in a `0700` `trusted()` dir outside the kit. `--mirror-only`/`-MirrorOnly` SHALL install only the mirror profile without Podman.

#### Scenario: Build and generate the recipe
- **WHEN** the image build and inspection succeed on Linux, standalone WSL2, macOS Podman Machine, or Windows Podman Machine
- **THEN** `al2023-systemd-1.1.0.json` records the full `sha256:` ID and `registries: ["al2023"]`, `al2023-mirror-2023.12.20261219-<arch>.json` is an exact LF copy of `mirrors/al2023.<arch>.json` (in a `0700` dir on Unix), and no temporary files remain

#### Scenario: Custom mirror name, default flag, and mirror-only install
- **WHEN** an operator passes `--mirror-name corporate-al2023 --mirror-default --mirror-only` (or PowerShell equivalents, optionally with `--arch aarch64` / `-Arch arm64`)
- **THEN** `corporate-al2023-mirror-2023.12.20261219-<arch>.json` is written atomically (LF, UTF-8 without BOM) with `"name": "corporate-al2023"`, `"default": true`, `layout: "al2023-cdn"`, and the `blobstore` `artifact_bases` preserved without invoking Podman, while invalid mirror names fail before writing anything

#### Scenario: Select aarch64 mirror profile or reject unsupported architecture
- **WHEN** an operator requests `--arch aarch64` or `--arch arm64` under `--mirror-only` (or requests an unsupported architecture like `--arch riscv64`, or requests a non-native `--arch` during a full image build)
- **THEN** `--mirror-only` installs `al2023-mirror-2023.12.20261219-aarch64.json`, while unsupported or mismatched build architectures exit nonzero before building or writing anything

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
Unless `--no-register-hint`/`-NoRegisterHint` is given, `build.sh` and `build.ps1` SHALL print the installed file paths and separate shell-quoted registration blocks from the kit directory (or `tests/` when the kit's parent contains the output directory): `--hull-toolchain add` for `al2023-systemd` (unless `--mirror-only`/`-MirrorOnly`), and separately optional `--hull-mirror add` and `verify` commands (unless `--no-mirror`). Neither script SHALL mutate sandbox libraries.

#### Scenario: Printed command on Linux or WSL
- **WHEN** `./build.sh` finishes with the kit at `~/kits/al2023-systemd-toolchain` and the default recipe directory
- **THEN** it prints `cd <kit> && hull-core --hull-toolchain add <recipe>` followed separately by `cd <kit> && hull-core --hull-mirror add <mirror>` and `hull-core --hull-mirror verify al2023`, with absolute quoted paths that pass wrapper location checks regardless of worktree scope

#### Scenario: Kit cloned directly in the home directory
- **WHEN** the kit's parent directory contains the output directory, for example the kit at `~/al2023-systemd-toolchain` or `C:\Users\me\al2023-systemd-toolchain` with the default recipe directory
- **THEN** every printed registration command enters the kit's `tests` directory, and running them passes the wrappers' writable-mount checks whether or not setup saved the worktree scope

#### Scenario: Printed command on Windows
- **WHEN** `.\build.ps1` finishes
- **THEN** it prints PowerShell commands using `Set-Location -LiteralPath '<registration directory>'` and single-quoted Windows paths (with apostrophes doubled and no machine path) for `al2023-systemd`, and separately for optional `--hull-mirror add` and `verify`

#### Scenario: Registration hint suppressed or install failed
- **WHEN** `build.sh` runs with `--no-register-hint`, `build.ps1` runs with `-NoRegisterHint`, or either script fails
- **THEN** it prints no registration command

### Requirement: Register and use the image offline
The recipe SHALL copy the local image into the shared toolchain library and verify AL2023 and systemd offline. `README.md` SHALL cover native Linux (`x86_64` and `aarch64`), WSL2, Windows, and macOS Apple Silicon (Model B): prerequisites, the dedicated `hull` machine, `--arch`/`--machine`, SELinux CA staging, optional mirror registration and explicit activation, split-CDN `dnf` `gpgcheck=1`, `/toolchains/toolchains.md`, and `--hull-toolchain verify`/`--hull-mirror verify`.

#### Scenario: Register for a running session
- **WHEN** an operator registers the recipe on the Linux/WSL2 host or Podman Machine hosting a session that already has a container engine
- **THEN** the offline recipe check succeeds and the session can launch the registered image under the documented local reference without pulling it

#### Scenario: Follow the README on Linux or WSL2
- **WHEN** an operator on native Linux or a standalone WSL2 distribution follows the README
- **THEN** they can build with `./build.sh`, register the recipe and optional mirror profile with the commands it prints, verify the entry in `/toolchains/toolchains.md`, and check the installation with `hull-core --hull-toolchain verify al2023-systemd` and `hull-core --hull-mirror verify al2023`

#### Scenario: Follow the README on Apple Silicon macOS
- **WHEN** an operator reads the macOS section of `README.md`
- **THEN** it documents running `./build.sh` and the printed sandbox wrapper commands directly from a native macOS terminal with any configured sandbox wrapper, without manual `podman machine ssh`, `$HOME` shared paths, host CA trust behind proxies, and the rebuild after Podman Machine recreation

#### Scenario: README explains the dedicated machine
- **WHEN** an operator reads the macOS or Windows section of `README.md`
- **THEN** it states that the build runs in the `hull` machine that the wrappers' setup creates, that the build starts and stops it like a wrapper session, and that it refuses while another machine such as `podman-machine-default` runs
- **AND** it states that an image built in another machine must be built again in `hull` before `--hull-toolchain add`

#### Scenario: README registration commands pass the location check
- **WHEN** an operator copies a registration example from the README on Linux, WSL, Windows, or macOS
- **THEN** the example does not change to the home directory before `add`, and states that the commands printed by the build are the ones to run

#### Scenario: Operator configures DNF through the AL2023 split-CDN mirror
- **WHEN** an operator reads the mirror section of the README
- **THEN** it explains that `al2023-systemd` is image-only (`default: false`) so `al2023` must be activated via `--mirror-default` or `.hull-mirrors.json`, and provides verified split-CDN `dnf` `gpgcheck=1` commands targeting `http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76/<arch>/` (`x86_64` and `aarch64`) with `RPM-GPG-KEY-amazon-linux-2023`

### Requirement: Verify systemd in a nested container
The project SHALL provide an offline smoke test (`tests/smoke-systemd.sh`) that checks systemd as PID 1, observes a boot state of `running` or `degraded`, runs a transient unit and verifies its output in the journal. The test SHALL use the rootless session engine, remove the container it creates, and emit platform-neutral diagnostics that apply across native Linux, standalone WSL2, and Windows Podman Machine sessions.

#### Scenario: Pass the systemd smoke test
- **WHEN** a developer runs the smoke test with the image registered and the session engine eligible for nested systemd
- **THEN** the test confirms boot, unit and journal checks and exits successfully after removing the container

#### Scenario: Fail a systemd smoke test
- **WHEN** the image is missing, the test cannot start the container, or a check fails or exceeds its deadline
- **THEN** the test exits nonzero, identifies the failed step with a platform-neutral diagnostic (pointing to `README.md` when the image is missing), and removes any test container it created

### Requirement: Publish a companion Amazon Linux 2023 RPM mirror profile
The project SHALL ship `mirrors/al2023.x86_64.json` and `mirrors/al2023.aarch64.json`, each conforming to mirror schema 1 with `name: "al2023"`, `default: false`, and one `core` RPM upstream using `layout: "al2023-cdn"` locked to GUID `1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76` for `<arch>/` plus `artifact_bases` at `https://cdn.amazonlinux.com/al2023/blobstore/`. Neither SHALL declare LAN `addresses` or credentials.

#### Scenario: Inspect the bundled Amazon Linux 2023 mirror profile
- **WHEN** an operator or test loads `mirrors/al2023.x86_64.json`
- **THEN** it validates under sandbox mirror policy with `default: false`, `revision: "2023.12.20261219-x86_64"`, `layout: "al2023-cdn"`, the locked `2023.12.20261219` `x86_64` core URL matching `Containerfile`, and the `blobstore` artifact base

#### Scenario: Inspect the bundled aarch64 Amazon Linux 2023 mirror profile
- **WHEN** an operator or test loads `mirrors/al2023.aarch64.json`
- **THEN** it validates under sandbox mirror policy with `default: false`, `revision: "2023.12.20261219-aarch64"`, `layout: "al2023-cdn"`, the locked `2023.12.20261219` `aarch64` core URL matching `Containerfile`, and the `blobstore` artifact base

### Requirement: Verify Amazon Linux 2023 DNF through the dependency mirror
The project SHALL provide an LF-encoded mirror smoke test (`tests/smoke-dnf-mirror.sh`) for `mirror` or `provider` sessions with `al2023` active. It SHALL derive the split-CDN path from `mirrors/al2023.<arch>.json` (`x86_64` or `aarch64`), verify `repomd.xml` availability, install a package (default `tree`) inside a disposable `al2023-systemd` container using `dnf` with `gpgcheck=1` and `RPM-GPG-KEY-amazon-linux-2023`, verify `--network=none` isolation, and remove its containers on exit.

#### Scenario: Mirror DNF smoke test installs a signed RPM through the split CDN
- **WHEN** a developer runs `bash tests/smoke-dnf-mirror.sh [image] [package]` on `x86_64` or `aarch64` in a `mirror` or `provider` session with `localhost/al2023-systemd:1.1.0` and an active `al2023` mirror profile
- **THEN** it verifies the architecture-matched split-CDN `repomd.xml` on `127.0.0.1:18081`, installs the package with `gpgcheck=1`, `RPM-GPG-KEY-amazon-linux-2023` and `skip_if_unavailable=False`, confirms `--network=none` isolation, exits `0`, and removes its containers

#### Scenario: Mirror DNF smoke test reports missing image or inactive mirror
- **WHEN** the image is unavailable or the local mirror does not serve the AL2023 split-CDN `repomd.xml`
- **THEN** `tests/smoke-dnf-mirror.sh` exits nonzero with a diagnostic pointing to `README.md` (mentioning `--mirror-default` and `.hull-mirrors.json`) and leaves no container behind

#### Scenario: Unreachable repository does not pass for a reached mirror
- **WHEN** the `--network=none` probe runs against an image whose `dnf.conf` sets `skip_if_unavailable=True`
- **THEN** the probe passes `--setopt=m-al2023.skip_if_unavailable=False`, so `dnf` exits nonzero when the repository is unreachable
- **AND** the smoke test counts isolation as verified only when `dnf` fails with a connection error

#### Scenario: Container with --network=none reaches the mirror
- **WHEN** `dnf makecache` succeeds in the `--network=none` container
- **THEN** the smoke test exits nonzero stating that the container reached the local mirror, and removes its containers

#### Scenario: Isolation probe fails for another reason
- **WHEN** the `--network=none` probe fails without a connection error, for example because the container cannot start or the probe times out
- **THEN** the smoke test exits nonzero naming the probe and showing the last lines of its output, does not report isolation as verified, and removes its containers

### Requirement: Build in the hull machine under the machine lease
On macOS and Windows the build SHALL run in the dedicated `hull` machine unless `--machine`/`-Machine` or `HULL_CORE_MACOS_MACHINE`/`HULL_CORE_WINDOWS_MACHINE` names another. It SHALL join that machine's lease as hull-core documents it for host tools: start the machine when stopped, hold a session lock for the whole build, and on exit stop the machine when no other session lock is held. `--mirror-only`/`-MirrorOnly` SHALL use no machine.

#### Scenario: Stopped machine started and stopped around the build
- **WHEN** an operator runs `./build.sh` on macOS or `.\build.ps1` on Windows while `hull` exists and is stopped, no other Podman machine runs, and no wrapper session is open
- **THEN** the script starts `hull`, builds in it, writes the recipe and the mirror profile, stops `hull` before it exits, and prints the registration commands

#### Scenario: Open wrapper session shares the machine
- **WHEN** a wrapper session holds the lease of `hull` while the build runs
- **THEN** the script does not start `hull` again and does not stop it on exit, and the session keeps running

#### Scenario: Last wrapper session ends during the build
- **WHEN** the last wrapper session exits while the build runs in `hull`
- **THEN** `hull` keeps running until the build ends, and the script stops it on exit

#### Scenario: Build fails or is interrupted
- **WHEN** the build in the machine fails, or the operator interrupts the script after it joined the lease
- **THEN** the script releases its session lock, stops `hull` when no other session lock is held, exits nonzero and prints no registration command

#### Scenario: Another Podman machine is running
- **WHEN** another Podman machine such as `podman-machine-default` is running or starting
- **THEN** the script exits nonzero before starting `hull` or building, names the running machine, asks to stop it, and leaves it running

#### Scenario: Dedicated machine missing or rootful
- **WHEN** the selected machine does not exist, or its engine is rootful
- **THEN** the script exits nonzero before starting it or building, asking to run a wrapper's `--hull-setup` for a missing machine, or stating that the wrappers need a rootless machine

#### Scenario: Machine named by option or variable
- **WHEN** an operator passes `--machine dev` or sets `HULL_CORE_MACOS_MACHINE=dev` on macOS, or passes `-Machine dev` or sets `HULL_CORE_WINDOWS_MACHINE=dev` on Windows
- **THEN** the build runs in `dev` under the lease of `dev`, and the option takes precedence over the variable

#### Scenario: Stopping the machine fails
- **WHEN** the build succeeded and stopping the machine on exit fails
- **THEN** the script reports a warning naming the machine and keeps the build's exit status and registration commands

#### Scenario: Mirror-only install uses no machine
- **WHEN** an operator runs `--mirror-only` or `-MirrorOnly`
- **THEN** the script runs no Podman command and creates no lease file

### Requirement: Registration hint names every Hull wrapper
The registration hints, for the toolchain and for the mirror profile, that `build.sh` and `build.ps1` print SHALL name every Hull wrapper in the order of `README.md`: `hull-core`, `hull-amber`, `hull-cobalt`, `hull-jade`, `hull-opal`, `hull-quartz` or `hull-slate`. The host unit tests of both scripts SHALL check the printed list.

#### Scenario: Printed wrapper list
- **WHEN** `./build.sh` or `.\build.ps1` succeeds and prints its registration commands
- **THEN** the text before the commands names the seven wrappers in that order, `hull-opal` included

#### Scenario: Wrapper missing from a script
- **WHEN** the list in either script omits or reorders a wrapper
- **THEN** a host unit test of that script fails

### Requirement: Operators install the kit from verified releases
`README.md` SHALL install the kit on every platform from its GitHub Release: download, checksum, `gh attestation verify`, extraction under `~/kits/` or `C:\Kits\`, then the build script and its printed commands. Upgrades and rollback SHALL use releases. Operator sections SHALL check an installation with `--hull-toolchain verify al2023-systemd` and `--hull-mirror verify al2023`; smoke tests and host unit tests SHALL appear only in the maintainer section, which starts from a clone.

#### Scenario: First installation on Linux, WSL2 or macOS
- **WHEN** an operator follows the Linux and WSL2 or the macOS section for kit version `X.Y.Z`
- **THEN** the steps download `al2023-systemd-toolchain-vX.Y.Z.tar.gz` and `SHA256SUMS` from the kit's GitHub Release, verify the archive's checksum and its attestation, extract it under `~/kits/`, and run `./build.sh` and the printed commands from `~/kits/al2023-systemd-toolchain-vX.Y.Z/`

#### Scenario: First installation on Windows
- **WHEN** an operator follows the Windows section for kit version `X.Y.Z`
- **THEN** the steps download `al2023-systemd-toolchain-vX.Y.Z.zip` and `SHA256SUMS`, compare the archive's SHA-256 in PowerShell, verify its attestation, extract it under `C:\Kits\`, unblock the extracted scripts, and run `.\build.ps1` and the printed commands from `C:\Kits\al2023-systemd-toolchain-vX.Y.Z\`

#### Scenario: Upgrade and rollback
- **WHEN** an operator reads the README's upgrade instructions
- **THEN** they install the new release next to the previous one, build it and register its printed recipe, and keep the previous directory until rollback is no longer needed
- **AND** rollback registers the previous version's recipe again

#### Scenario: Operator steps use only archive files
- **WHEN** an operator follows any operator section of the README from an extracted archive
- **THEN** every file and command it uses is in the archive or installed by the wrappers, and the installation is checked with `hull-core --hull-toolchain verify al2023-systemd` and `hull-core --hull-mirror verify al2023`
- **AND** `git clone`, `git pull`, `tests/` and the host unit tests appear only in the maintainer section

### Requirement: A kit outside a subdirectory stops with relocation guidance
When `build.sh` or `build.ps1` would register from the kit's `tests/` directory and that directory is missing, as in a release archive extracted directly in the home directory, the script SHALL stop before writing any file. Its message SHALL name the missing directory and tell the operator to move the kit into a subdirectory such as `~/kits/` (`build.sh`) or `C:\Kits\` (`build.ps1`).

#### Scenario: Archive extracted in the home directory
- **WHEN** an operator runs `./build.sh` from `~/al2023-systemd-toolchain-v1.1.0`, extracted from the release archive, with the default recipe directory
- **THEN** the script exits non-zero, writes no file, and tells the operator to move the kit into a subdirectory such as `~/kits/`

#### Scenario: Archive extracted in the Windows user profile
- **WHEN** an operator runs `.\build.ps1` from `C:\Users\me\al2023-systemd-toolchain-v1.1.0` with the default recipe directory under `%LOCALAPPDATA%`
- **THEN** the script exits non-zero, writes no file, and tells the operator to move the kit into a subdirectory such as `C:\Kits\`

#### Scenario: Archive extracted under a kit directory
- **WHEN** the operator extracts the same archive under `~/kits/` or `C:\Kits\` and runs the build script
- **THEN** the script writes its files and prints registration commands that enter the kit directory

### Requirement: Windows recipes are published read-only
On Windows, `build.ps1` SHALL leave the toolchain recipe that it publishes with the Windows read-only attribute before it reports success, so that `--hull-toolchain add` accepts the recipe under default DrvFS permissions without manual changes.

#### Scenario: First build
- **WHEN** an operator runs `.\build.ps1` on Windows and no recipe exists
- **THEN** the build succeeds and the published recipe has the read-only attribute
- **AND** the printed `--hull-toolchain add` command registers it without a permission error

#### Scenario: Rebuild over a read-only recipe
- **WHEN** the operator reruns `.\build.ps1` and the recipe from an earlier build is read-only
- **THEN** the build replaces the recipe and the new recipe has the read-only attribute

#### Scenario: Failed rebuild
- **WHEN** the build cannot replace an existing read-only recipe, or the build fails
- **THEN** the build exits nonzero, prints no registration command, and the existing recipe keeps its read-only attribute

#### Scenario: Attribute cannot be set
- **WHEN** the build cannot set the read-only attribute on the published recipe
- **THEN** the build exits nonzero with a diagnostic that names the recipe and prints no registration command

### Requirement: README describes Podman Machine recreation and the hull machine
The Windows and macOS sections of `README.md` SHALL state that recreating the Podman Machine removes the locally built image and the toolchain library inside it, that `--hull-toolchain restore` cannot bring back a toolchain whose image was built there, and that the operator reruns `--hull-setup` and the build, then adds the printed recipe. They SHALL state that the `al2023` mirror profile stays on the host and is not added again. The Windows host CA commands SHALL name the `hull` machine.

#### Scenario: Podman Machine recreated on Windows
- **WHEN** an operator reads the Windows section after recreating the Podman Machine
- **THEN** it says that the `al2023` mirror profile stays in `%USERPROFILE%\.config\hull\shared\mirrors\`, and that `--hull-setup`, `.\build.ps1` and the printed `--hull-toolchain add` command bring `al2023-systemd` back

#### Scenario: Podman Machine recreated on macOS
- **WHEN** an operator reads the macOS section after recreating the Podman Machine
- **THEN** it says that the `al2023` mirror profile stays in `~/.config/hull/shared/mirrors/`, and that `--hull-setup`, `./build.sh` and the printed `--hull-toolchain add` command bring `al2023-systemd` back

#### Scenario: Host CA import on Windows
- **WHEN** an operator on a network that re-signs TLS reads the Windows section of `README.md`
- **THEN** it offers host CA trust in `--hull-install` / `--hull-setup`, or `podman machine stop hull`, `podman machine set hull --import-native-ca` and `podman machine start hull` while no sandbox session runs
- **AND** no `podman machine stop`, `set` or `start` command in the README omits the machine name
