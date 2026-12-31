## MODIFIED Requirements

### Requirement: Build in the hull machine under the machine lease
On macOS and Windows the build SHALL run in the dedicated `hull` machine unless `--machine`/`-Machine` or `HULL_CORE_MACOS_MACHINE`/`HULL_CORE_WINDOWS_MACHINE` names another. It SHALL join that machine's lease as `hull` documents it for host tools: start the machine when stopped, hold a session lock for the whole build, and on exit stop the machine when no other session lock is held. `--mirror-only`/`-MirrorOnly` SHALL use no machine.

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
