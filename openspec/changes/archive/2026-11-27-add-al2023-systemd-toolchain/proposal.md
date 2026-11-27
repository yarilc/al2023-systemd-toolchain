# Proposal

## Why

End-to-end tests for Amazon Linux 2023 services need a target that runs systemd as PID 1 in the sandbox. The Amazon Linux 2023 base container needs systemd installed before it can serve as that target.

## What Changes

- Build a versioned Amazon Linux 2023 init image on the rootless Windows Podman Machine from a digest-pinned official base.
- Generate an image-only `al2023-systemd` recipe for the image built on that machine and document registration through the shared toolchain library.
- Provide an offline smoke test for boot, transient unit execution and journal output in the session's nested Podman engine.

## Capabilities

### New Capabilities

- `al2023-systemd-toolchain`: Builds and registers an Amazon Linux 2023 systemd target and verifies that it can run service tests in the sandbox session.

### Modified Capabilities

## Impact

The build needs access to the official base registry and the Amazon Linux RPM repositories from the Podman Machine. The recipe uses the existing `--container-toolchain add` command. The image runs offline in the development session on Windows Podman Machine for tests of systemd services.
