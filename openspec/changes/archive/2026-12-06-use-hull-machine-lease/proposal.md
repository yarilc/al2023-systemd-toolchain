# Proposal

## Why

On macOS and Windows the kit builds `localhost/al2023-systemd:1.0.0` in `podman-machine-default`, but every `hull-ref-1` wrapper looks for local images in the rootless engine of its dedicated `hull` machine. The wrappers start `hull` only for a session and stop it when the last session ends.

On 2026-12-06, on Windows:
1. `.\build.ps1` first failed because `podman-machine-default` was stopped.
2. Once that machine was started, the build succeeded there.
3. `hull-amber --hull-toolchain add` then failed with "The host engine has no local image", and the image never reached the session.

The kit predates the dedicated machine: hull-core moved to it on 2026-12-04.

## What Changes

- **Default machine:** `build.sh` (macOS) and `build.ps1` (Windows) build in the dedicated `hull` machine. On macOS the order is `--machine`, then `HULL_CORE_MACOS_MACHINE`, then `hull`; on Windows it is `-Machine`, then `HULL_CORE_WINDOWS_MACHINE`, then `hull`.
- **Machine lease:** both scripts join the `hull` machine lease that hull-core documents as a host-tool contract (`document-machine-lease-contract`), exactly as the wrappers do:
  - they refuse when another Podman machine is running, without stopping it;
  - they refuse a missing machine and point to `--hull-setup`;
  - they start the machine when it is stopped, and build in it;
  - on success, failure or interrupt, they leave the lease and stop the machine when no other lease is held.

  A stopped machine is no longer an error. A wrapper session open during the build keeps the machine running, and the build keeps it running for the sessions.
- **macOS lease helper:** a small standard-library Python helper, `tools/machine_lease.py`, holds the macOS lease around `podman machine ssh`. The Windows lease is in `build.ps1`.
- **README:** the macOS and Windows sections describe:
  - the `hull` machine created by the wrappers' setup;
  - that `podman-machine-default` must be stopped;
  - the automatic start and stop;
  - the two machine starts, one for the build and one for the registration command;
  - rebuilding an image that was built in another machine.

  The leftover "`hull-ref-1+` / `hull-ref-1+`" and "`hull-ref-1+` recommended" texts from the rename are reduced to a single `hull-ref-1+` requirement.
- **Unchanged:** the Linux and standalone WSL2 build and `--mirror-only` / `-MirrorOnly` use no machine and no lease.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `al2023-systemd-toolchain`:
  - the macOS and Windows build requirement selects `hull` by default;
  - a new requirement adds the machine lease around the build;
  - the README requirement covers the dedicated machine and loses the duplicated version text.

## Impact

- **Code:** `build.sh`, `build.ps1`, and the new `tools/machine_lease.py`. `tools` is added to `.containerignore`, so it stays out of the image build context.
- **Tests:**
  - `tests/test_build_sh.py`: the macOS delegation under a lease, plus a cross-check against hull-core's `launcher/macos/machine.py` through `HULL_REFERENCE_DIR`;
  - `tests/build_ps1_tests.ps1`: a fake `podman.exe` for the Windows lease;
  - the README expectations.
- **Documentation:** `README.md`.
- **Dependency:** the lease contract of hull-core (`document-machine-lease-contract`). It describes the layout `hull-ref-1` already ships, so the kit works with every `hull-ref-1+` wrapper.
- **Operators:** an image built earlier in `podman-machine-default` must be built again in `hull`. The recipe is rewritten with the new image ID, and the mirror profile does not change.
