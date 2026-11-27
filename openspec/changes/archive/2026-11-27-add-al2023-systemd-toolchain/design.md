# Design

## Context

AWS publishes a standard Amazon Linux 2023 container with `dnf` and a separate minimal image. AWS lists systemd for the AMI and omits it from the container package lists. The sandbox already supports importing local images by full ID and running systemd in nested containers on an eligible engine. The prior AL2023 lab run established the engine behavior with a different test image. See [AWS package inventories](https://docs.aws.amazon.com/linux/al2023/ug/al2023-container-ami.html) and [the proposal](proposal.md).

## Goals / Non-Goals

- Make the base image and RPM repository release explicit in version control.
- Pair each generated recipe with the exact artifact built on the machine and use the existing session engine for the offline test.

## Decisions

1. **Image inputs.** Use the standard `public.ecr.aws/amazonlinux/amazonlinux` image. Record the AL2023 release reported by the base and its OCI digest in `Containerfile`. Install `systemd` with `dnf` using that exact release. Configure `CMD ["/sbin/init"]` and the systemd stop signal `SIGRTMIN+3`. The RPM install uses the Podman Machine's network and normal repository verification. Record the base release and the resulting systemd package version in the validation evidence. [AL2023 base image](https://docs.aws.amazon.com/linux/al2023/ug/base-container.html) · [AL2023 versioned repositories](https://docs.aws.amazon.com/linux/al2023/ug/deterministic-upgrades.html)

2. **Build on the wrapper's machine.** Use one PowerShell entry point, `build.ps1`, and the native Podman client configured for the same machine as `codex-container`. Check that the connected engine is Linux and rootless before building. Start with `localhost/al2023-systemd:1.0.0`. Use the Podman client to transmit the build context and limit that context to the image inputs. This keeps Windows paths in PowerShell.

3. **Generate the recipe from the built ID.** Capture the build's image ID and inspect it on the same connection. Write the schema 2 image-only recipe with `default: false` and the local `sha256:` ID plus the versioned image name. Generate UTF-8 JSON without a byte order mark in an operator-controlled directory, defaulting to `%LOCALAPPDATA%\al2023-systemd-toolchain`. Publish the recipe only after build and inspection succeed. Print the explicit `codex-container --container-toolchain add <recipe>` command. The recipe's check uses `--network=none --pull=never` and verifies `ID=amzn`, `VERSION_ID=2023`, executable `/sbin/init` and `systemctl --version`.

4. **Test the registered image.** Follow the Rocky 9 smoke test sequence from the working session. Accept the local reference shown in `/toolchains/toolchains.md` and start the registered image in systemd mode with `--network=none --pull=never`. Verify PID 1, a bounded boot wait, a transient unit and the expected journal entry. Remove the test's container on success and on failure.

## Risks / Trade-offs

- **Build engine and wrapper use different stores** → Document selecting the wrapper's rootless machine and validate import of the exact built ID on that machine.
- **Registry or RPM access is unavailable from the machine** → Report the failed build step. The build publishes a recipe only after the image exists locally.
- **Systemd behavior differs in the new image** → Validate the actual AL2023 image in the current Windows Podman Machine session, including unit execution and cleanup.
