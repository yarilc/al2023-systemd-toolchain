# Tasks

## 1. Build and register the image

- [x] 1.1 Add `Containerfile` with a versioned public ECR base and a verified OCI digest. Install systemd from the release locked by the base and configure the init command and stop signal. Check that the digest matches the selected ECR release and that the built image reports AL2023 and the installed systemd RPM when the build is available.
- [x] 1.2 Add `build.ps1` and restrict the build context to the image inputs. Generate the image-only recipe from the built ID in the operator's output directory. Check the PowerShell command flow, the recipe with the sandbox parser and the output behavior when build or inspection fails.
- [x] 1.3 Document selecting the wrapper's Podman Machine, building, and registering the generated recipe from PowerShell. Verify that the documented path and registration command match the script output.

## 2. Run systemd in a nested container

- [x] 2.1 Add `tests/smoke-systemd.sh` for the registered local image reference. Verify Bash syntax, the missing-image diagnostic and cleanup on a failed check with the session's available tools.
- [x] 2.2 Document running the smoke test from the session and using the registered image for end-to-end service tests. Check the example against the local image reference, Podman options and cleanup used by the smoke test.

## 3. Validate on Windows Podman Machine

- [x] 3.1 Check that the recipe generated on the working machine imports the built image, and that the current session sees the image in the shared library. Run the offline smoke test there and record boot, transient unit, journal and cleanup results. Record the reason for each check unavailable in the session.

Validated on 2026-11-27 in the Windows Podman Machine development session.
Rootless Podman 6.2.0 on WSL2 exposed the registered
`localhost/al2023-systemd:1.0.0` image. The ID in the library recipe matched the
session image (`5062931c961e`, linux/amd64). The offline recipe check passed with
`system-release-2023.12.20261120-0.amzn2023` and
`systemd-252.23-15.amzn2023`. The default command started systemd as PID 1,
boot reached `running`, the transient unit became active, and its expected
output appeared in the journal. The session engine had no remaining smoke
test containers.

The session checks also covered Podman's build and inspect ID agreement, the
sandbox recipe parser, the shell script's missing-image diagnostic and
cleanup after a simulated unit failure. The PowerShell build and inspect
failure paths were reviewed statically in the session because it has no
PowerShell executable.
