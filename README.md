# al2023-systemd-toolchain

An Amazon Linux 2023 image for end-to-end tests of systemd services in a sandbox session.

## Build and register on Windows

Use a running rootless Windows Podman Machine with the sandbox wrapper configured. The build pulls the pinned Amazon Linux 2023 base from public ECR and installs systemd from the matching Amazon Linux repository. The machine needs access to both sources during the build.

From PowerShell, list the Podman connections and use the same rootless connection as the wrapper.

```powershell
podman system connection list
.\build.ps1
```

The script uses the default Podman connection. If the wrapper uses a different machine, pass its rootless connection name. For example, use `.\build.ps1 -Connection podman-machine-default` when that connection is the wrapper's machine.

The script builds `localhost/al2023-systemd:1.0.0`, inspects its image ID and writes `al2023-systemd-1.0.0.json` under `%LOCALAPPDATA%\al2023-systemd-toolchain`. Keep the recipe outside every workspace writable by a session. Run the registration command printed by the script from outside the workspace. For Codex the command is shown below.

```powershell
Set-Location $env:USERPROFILE
$recipe = Join-Path $env:LOCALAPPDATA 'al2023-systemd-toolchain\al2023-systemd-1.0.0.json'
codex-container --container-toolchain add $recipe
```

Registration copies the exact image ID into the shared toolchain library and checks the installed Amazon Linux release and systemd offline. Sessions that already have a container engine can use the new image immediately. If a session started before the library held any images, open a new session.

## Verify systemd in the session

Use the image reference listed under `al2023-systemd` in `/toolchains/toolchains.md`. From this checkout in the sandbox session, run the smoke test.

```bash
image=localhost/al2023-systemd:1.0.0
bash tests/smoke-systemd.sh "$image"
```

The test starts the image with its default command, verifies that systemd is PID 1, waits for `running` or `degraded`, and checks that a transient unit becomes active and writes to the journal. It removes its container on exit.

For end-to-end tests that manage services, start a disposable target without network access and wait for systemd to finish booting before running commands in it.

```bash
target=$(podman run --detach --rm --pull=never --network=none --systemd=always "$image")
podman exec "$target" timeout 120 sh -c '
    until systemctl is-system-running 2>/dev/null | grep -qxE "running|degraded"; do
        sleep 1
    done
'
# Run the service tests with podman exec "$target" ...
podman stop "$target"
```
