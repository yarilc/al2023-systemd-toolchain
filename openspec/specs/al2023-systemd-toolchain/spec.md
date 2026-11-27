# al2023-systemd-toolchain Specification

## Purpose

Provides an Amazon Linux 2023 target that can run systemd and support end-to-end service tests in a sandbox session.

## Requirements

### Requirement: Build an Amazon Linux 2023 systemd image
The project SHALL provide `build.sh` (Linux/WSL2) and `build.ps1` (Windows via `podman machine ssh`) to build `localhost/al2023-systemd:1.0.0` from the digest-pinned AL2023 base and locked repo with `--secret id=build-ca` and `/sbin/init` as default command. `build.sh` SHALL enforce local rootless Podman and support `--ca-bundle`, `--recipe-dir`, and `--no-register-hint`; `build.ps1` SHALL support `-Machine` and `-RecipeDir`; `.gitattributes` and `.containerignore` SHALL preserve LF and secrets.

#### Scenario: Build on native Linux or standalone WSL2
- **WHEN** an operator runs `./build.sh` on a native Linux host or standalone WSL2 distribution with local rootless Podman and access to public ECR and the Amazon Linux 2023 RPM repository (including behind a TLS-intercepting proxy trusted via the system CA bundle or `--ca-bundle`)
- **THEN** the local rootless engine has `localhost/al2023-systemd:1.0.0` with Amazon Linux 2023 and systemd installed, `/sbin/init` as its default command, and no build CA bundle baked into the image

#### Scenario: Refuse unsupported Linux/WSL2 engine configuration
- **WHEN** `./build.sh` is invoked as root, against a rootful Podman engine, with `CONTAINER_CONNECTION` set, or with a non-`unix://` `CONTAINER_HOST`
- **THEN** it exits nonzero before building and states the engine requirement

#### Scenario: Build on Windows Podman Machine
- **WHEN** an operator invokes `.\build.ps1` in PowerShell with the target rootless Podman Machine running on a local Windows drive and access to public ECR and the Amazon Linux 2023 RPM repository
- **THEN** `build.ps1` runs `build.sh` inside that machine using the machine's CA bundle, builds `localhost/al2023-systemd:1.0.0` in the machine's rootless engine, and writes the recipe to the Windows recipe directory

### Requirement: Generate a recipe for the built image
After build and ID inspection succeed, `build.sh` SHALL atomically write a schema 2 image-only recipe (`al2023-systemd`, `default: false`) outside the kit binding the full `sha256:` ID to `localhost/al2023-systemd:1.0.0`, defaulting to `${XDG_CONFIG_HOME:-~/.config}/al2023-systemd-toolchain` (or `%LOCALAPPDATA%\al2023-systemd-toolchain` via `build.ps1`). Both scripts SHALL refuse directories inside the kit and print the registration command unless suppressed.

#### Scenario: Build and generate the recipe
- **WHEN** the image build and inspection succeed on Linux, standalone WSL2, or Windows Podman Machine
- **THEN** the recipe `al2023-systemd-1.0.0.json` records the image's full `sha256:` ID outside the kit and the command shows how to register it with any sandbox wrapper

#### Scenario: Recipe directory inside the kit
- **WHEN** an operator selects a recipe directory equal to or inside the kit directory
- **THEN** the script exits nonzero before building and explains that recipes must stay outside session-writable workspaces

#### Scenario: Build or inspection fails
- **WHEN** the image build or inspection fails
- **THEN** the command exits nonzero, identifies the failed step, publishes no recipe for that attempt, and prints no registration command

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

### Requirement: Verify systemd in a nested container
The project SHALL provide an offline smoke test (`tests/smoke-systemd.sh`) that checks systemd as PID 1, observes a boot state of `running` or `degraded`, runs a transient unit and verifies its output in the journal. The test SHALL use the rootless session engine, remove the container it creates, and emit platform-neutral diagnostics that apply across native Linux, standalone WSL2, and Windows Podman Machine sessions.

#### Scenario: Pass the systemd smoke test
- **WHEN** a developer runs the smoke test with the image registered and the session engine eligible for nested systemd
- **THEN** the test confirms boot, unit and journal checks and exits successfully after removing the container

#### Scenario: Fail a systemd smoke test
- **WHEN** the image is missing, the test cannot start the container, or a check fails or exceeds its deadline
- **THEN** the test exits nonzero, identifies the failed step with a platform-neutral diagnostic (pointing to `README.md` when the image is missing), and removes any test container it created
