# Spec Delta

## ADDED Requirements

### Requirement: Print a registration command that the wrappers accept
The registration command printed by `build.sh` and `build.ps1` SHALL change to a registration directory and then run `sandbox-container --container-toolchain add <absolute recipe path>`. The directory SHALL be the kit directory, or the kit's `tests` directory when the kit's parent directory contains the recipe. Paths SHALL be quoted for the target shell.

#### Scenario: Printed command on Linux or WSL
- **WHEN** `./build.sh` finishes with the kit at `~/kits/al2023-systemd-toolchain` and the default recipe directory
- **THEN** it prints `cd <kit> && sandbox-container --container-toolchain add <recipe>` with both paths absolute, and running that command passes the wrappers' recipe-location check, whether or not setup saved the worktree scope

#### Scenario: Kit cloned directly in the home directory
- **WHEN** the kit's parent directory contains the recipe, for example the kit at `~/al2023-systemd-toolchain` or `C:\Users\me\al2023-systemd-toolchain` with the default recipe directory
- **THEN** the printed command enters the kit's `tests` directory, and running it passes the wrappers' recipe-location check whether or not setup saved the worktree scope

#### Scenario: Printed command on Windows
- **WHEN** `.\build.ps1` finishes
- **THEN** it prints `Set-Location -LiteralPath '<registration directory>'` and `sandbox-container --container-toolchain add '<recipe>'` on two lines, with Windows paths and apostrophes doubled, and no machine path

## MODIFIED Requirements

### Requirement: Register and use the image offline
The recipe SHALL copy the local image into the shared toolchain library and verify Amazon Linux 2023 and systemd offline. The README SHALL cover native Linux, standalone WSL2, and Windows Podman Machine: host and nested systemd prerequisites (`cgroup v2` `systemd` manager, `systemd=true` in `/etc/wsl.conf`, CA setup, native WSL2 filesystem), building, registering with any shared wrapper, library management (`list`, `verify`, `remove`), `/toolchains/toolchains.md` discovery, and session tests.

#### Scenario: Register for a running session
- **WHEN** an operator registers the recipe on the Linux/WSL2 host or Podman Machine hosting a session that already has a container engine
- **THEN** the offline recipe check succeeds and the session can launch the registered image under the documented local reference without pulling it

#### Scenario: Follow the README on Linux or WSL2
- **WHEN** an operator on native Linux or a standalone WSL2 distribution follows the README
- **THEN** they can build with `./build.sh`, register the recipe with the command it prints, verify the entry in `/toolchains/toolchains.md`, and execute `tests/smoke-systemd.sh` in a sandbox session

#### Scenario: README registration commands pass the location check
- **WHEN** an operator copies a registration example from the README on Linux, WSL or Windows
- **THEN** the example does not change to the home directory before `add`, and states that the command printed by the build is the one to run
