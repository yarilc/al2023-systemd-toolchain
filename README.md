# al2023-systemd-toolchain

An Amazon Linux 2023 image (`localhost/al2023-systemd:1.0.0`) for end-to-end
tests of systemd services in a sandbox session.

The build starts from the pinned Amazon Linux 2023.12.20261120 base image on
public ECR, installs `systemd` from the matching locked Amazon Linux 2023
repository, confines the build CA bundle to a Podman build secret, and
configures `/sbin/init` as the default command.

## Operators

An operator builds the image on the host and registers the generated recipe in
the shared sandbox toolchain library. Every sandbox wrapper
(`sandbox-container`, `claude-container`, `codex-container`,
`opencode-container`, `pi-container`, or `antigravity-container`) shares that
library.

**Keep this kit and the generated recipe files outside every sandbox workspace.**
The build runs on the host with network access, and the sandbox refuses recipe
files inside a session's writable mounts.

### Linux and WSL

Use this workflow on a native Linux host or inside a standalone WSL2 Linux
distribution (for example Ubuntu in WSL2) that runs its own rootless Podman
engine and Linux sandbox wrapper. If you run the sandbox from Windows
PowerShell with Podman Desktop's WSL-backed Podman Machine instead, follow
[Windows (Podman Machine)](#windows-podman-machine).

Prerequisites:
- rootless Podman running as your own non-root user:
  ```bash
  podman info --format '{{.Host.Security.Rootless}}'          # must print: true
  podman info --format '{{.Host.CgroupVersion}} {{.Host.CgroupManager}}'  # expect: v2 systemd
  ```
- cgroup v2 with the `systemd` cgroup manager for nested systemd containers (on
  standalone WSL2, ensure `[boot]` has `systemd=true` in `/etc/wsl.conf`); if
  the host is ineligible, session launch announces `systemd containers and
  explicit limits for nested containers are unavailable`;
- on standalone WSL2, keep the kit checkout, recipe directory, and test
  workspaces on the native WSL2 Linux filesystem (`~/...`, `~/.config/...`)
  rather than under `/mnt/c` (`drvfs`) for Unix permissions, performance, and
  LF line endings;
- a configured sandbox wrapper (`--container-setup`) with an engine image that
  supports nested systemd cgroup delegation;
- network access to public ECR and the Amazon Linux 2023 RPM repository during
  the build only.

On a network that re-signs TLS, `build.sh` trusts the host system CA bundle by
default, or the bundle you pass with `--ca-bundle`:

```bash
./build.sh                                  # or: ./build.sh --ca-bundle /path/to/corporate-ca.pem
```

`build.sh` refuses root, a rootful engine, `CONTAINER_CONNECTION`, and any
`CONTAINER_HOST` that is not a local `unix://` socket. It builds
`localhost/al2023-systemd:1.0.0`, inspects its exact image ID, and writes
`al2023-systemd-1.0.0.json` to
`${XDG_CONFIG_HOME:-~/.config}/al2023-systemd-toolchain` (choose another
directory outside the kit with `--recipe-dir DIR`), then prints the recipe path
and the registration command. Run that command as printed, with any sandbox
wrapper in place of `sandbox-container`. For a kit cloned in
`~/kits/al2023-systemd-toolchain` it reads:

```bash
cd /home/me/kits/al2023-systemd-toolchain && sandbox-container --container-toolchain add /home/me/.config/al2023-systemd-toolchain/al2023-systemd-1.0.0.json
```

Do not run it from `~`: `--container-toolchain add` refuses a recipe inside the
directory it runs from (or inside that directory's parent, when setup saved the
worktree scope), and the recipe directory is inside your home directory. The
printed command enters the kit directory instead, or the kit's `tests`
directory when the kit sits directly in your home directory.

Registration copies the exact image ID into the shared library and checks the
Amazon Linux 2023 release and systemd offline. Sessions that already have a
container engine can use the image immediately; if a session started before the
library held any images, open a new session.

Managing the toolchain:

```bash
sandbox-container --container-toolchain list
sandbox-container --container-toolchain verify al2023-systemd
sandbox-container --container-toolchain remove al2023-systemd
```

Close running sessions that have a container engine before replacing or
removing an image toolchain. After registering a new version, you can remove an
old image from host Podman storage with
`podman rmi localhost/al2023-systemd:<old version>`.

### Windows (Podman Machine)

Use this workflow from Windows PowerShell when the sandbox runs in Podman
Desktop's WSL-backed Podman Machine. If you run rootless Podman and a Linux
sandbox wrapper natively inside a standalone WSL2 Linux distribution instead,
follow [Linux and WSL](#linux-and-wsl).

Prerequisites:
- a running rootless Podman Machine with the WSL provider and a configured
  sandbox wrapper (`--container-setup`);
- Windows PowerShell 5.1 or PowerShell 7 allowing local scripts (for example
  `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`);
- this checkout and the recipe directory on a local Windows drive letter;
- network access to public ECR and the Amazon Linux 2023 RPM repository from
  the machine during the build.

On a network that re-signs TLS, import Windows root certificates into the
Podman Machine once while it is stopped:

```powershell
podman machine stop
podman machine set --import-native-ca
podman machine start
```

From PowerShell in this checkout on a local Windows drive, run `build.ps1`:

```powershell
podman machine list
.\build.ps1
```

`build.ps1` runs `build.sh` inside the Podman Machine via `podman machine ssh`
against the machine's rootless engine and CA bundle. It defaults to
`-Machine podman-machine-default` and writes `al2023-systemd-1.0.0.json` under
`%LOCALAPPDATA%\al2023-systemd-toolchain` (override with `-RecipeDir`), then
prints the recipe path and the registration commands. Run both lines as
printed, with any sandbox wrapper (for example `sandbox-container` or
`codex-container`). For a kit cloned in `C:\Kits\al2023-systemd-toolchain`
they read:

```powershell
Set-Location -LiteralPath 'C:\Kits\al2023-systemd-toolchain'
sandbox-container --container-toolchain add 'C:\Users\me\AppData\Local\al2023-systemd-toolchain\al2023-systemd-1.0.0.json'
```

Do not run them from your home folder, which contains `%LOCALAPPDATA%`: the wrappers refuse a recipe inside the directory they run
from. The printed commands enter the kit folder instead, or the kit's `tests`
folder when the kit sits directly in your home folder.

Listing, verifying, upgrading, and removing work the same way from PowerShell
(`list`, `verify al2023-systemd`, `remove al2023-systemd`). If you recreate the
Podman Machine, its images and toolchain library are removed: rerun
`--container-setup`, then `.\build.ps1` and `--container-toolchain add`.

## Verify systemd in the session

Start a sandbox session from this checkout (for example `sandbox-container`,
`claude-container`, or `codex-container`), check the image reference under
`al2023-systemd` in `/toolchains/toolchains.md`, and run the offline smoke
test:

```bash
# On the host (Linux, WSL2, or PowerShell), from this checkout:
sandbox-container

# Inside the sandbox session:
grep -A6 '^## al2023-systemd' /toolchains/toolchains.md
image=localhost/al2023-systemd:1.0.0
bash tests/smoke-systemd.sh "$image"
```

You can also run the smoke test non-interactively with
`sandbox-container -c 'bash tests/smoke-systemd.sh localhost/al2023-systemd:1.0.0'`.

The test starts the image with its default command, verifies that systemd is
PID 1, waits for `running` or `degraded`, checks that a transient unit becomes
active and writes to the journal, and removes its container on exit.

For end-to-end service tests, start a disposable target without network access
and wait for systemd to finish booting:

```bash
image=localhost/al2023-systemd:1.0.0
target=$(podman run --detach --rm --pull=never --network=none --systemd=always "$image")
podman exec "$target" timeout 120 sh -c '
    until systemctl is-system-running 2>/dev/null | grep -qxE "running|degraded"; do
        sleep 1
    done
'
# Run the service tests with podman exec "$target" ...
podman stop "$target"
```
