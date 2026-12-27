## ADDED Requirements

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

## MODIFIED Requirements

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
