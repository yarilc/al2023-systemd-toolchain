## ADDED Requirements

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

## MODIFIED Requirements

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
- **WHEN** an operator runs `./build.sh` from a native macOS terminal (`Darwin`, `arm64`) with the dedicated rootless machine that a wrapper's setup created and shared checkout/output paths
- **THEN** `build.sh` validates inputs locally, runs `build.sh --arch aarch64 --recipe-dir ... --no-mirror --no-register-hint` inside the selected machine (default `hull`) via `podman machine ssh` under the machine lease, writes the `aarch64` mirror profile on macOS (unless `--no-mirror`), and prints native macOS terminal registration commands

#### Scenario: Build on Windows Podman Machine
- **WHEN** an operator invokes `.\build.ps1` in PowerShell from a local Windows drive with the dedicated rootless machine that a wrapper's setup created and access to public ECR and the Amazon Linux 2023 RPM repository
- **THEN** `build.ps1` runs `build.sh --arch <arch> --no-mirror --no-register-hint` inside the selected machine (default `hull`) under the machine lease, using the machine's CA bundle, builds `localhost/al2023-systemd:1.0.0` in the machine's rootless engine, and writes both the recipe and the architecture-matched mirror profile to the Windows output directory

### Requirement: Register and use the image offline
The recipe SHALL copy the local image into the shared toolchain library and verify AL2023 and systemd offline. `README.md` SHALL cover native Linux (`x86_64` and `aarch64`), WSL2, Windows, and macOS Apple Silicon (Model B, `hull-ref-1+`): prerequisites, the dedicated `hull` machine, `--arch`/`--machine`, SELinux CA staging, optional mirror registration, explicit mirror activation, split-CDN `dnf` `gpgcheck=1`, `/toolchains/toolchains.md`, and both smoke tests.

#### Scenario: Register for a running session
- **WHEN** an operator registers the recipe on the Linux/WSL2 host or Podman Machine hosting a session that already has a container engine
- **THEN** the offline recipe check succeeds and the session can launch the registered image under the documented local reference without pulling it

#### Scenario: Follow the README on Linux or WSL2
- **WHEN** an operator on native Linux or a standalone WSL2 distribution follows the README
- **THEN** they can build with `./build.sh`, register the recipe and optional mirror profile with the commands it prints, verify the entry in `/toolchains/toolchains.md`, and execute `tests/smoke-systemd.sh` in a sandbox session

#### Scenario: Follow the README on Apple Silicon macOS
- **WHEN** an operator reads the macOS section of `README.md`
- **THEN** it documents running `./build.sh` and the printed sandbox wrapper commands directly from a native macOS terminal with a `hull-ref-1+` wrapper, without manual `podman machine ssh`, `$HOME` shared paths, host CA trust behind proxies, and Podman Machine recreation

#### Scenario: README explains the dedicated machine
- **WHEN** an operator reads the macOS or Windows section of `README.md`
- **THEN** it states that the build runs in the `hull` machine that the wrappers' setup creates, that the build starts and stops it like a wrapper session, and that it refuses while another machine such as `podman-machine-default` runs
- **AND** it states that an image built in another machine must be built again in `hull` before `--hull-toolchain add`

#### Scenario: README registration commands pass the location check
- **WHEN** an operator copies a registration example from the README on Linux, WSL, Windows, or macOS
- **THEN** the example does not change to the home directory before `add`, and states that the commands printed by the build are the ones to run

#### Scenario: Operator configures DNF through the AL2023 split-CDN mirror
- **WHEN** an operator reads the mirror section of the README
- **THEN** it explains that `al2023-systemd` is image-only (`default: false`) so `al2023` must be activated via `--mirror-default` or `.hull-mirrors.json`, and provides verified split-CDN `dnf` `gpgcheck=1` commands targeting `http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062/<arch>/` (`x86_64` and `aarch64`) with `RPM-GPG-KEY-amazon-linux-2023`
