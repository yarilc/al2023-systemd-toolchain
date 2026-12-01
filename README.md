# al2023-systemd-toolchain

An Amazon Linux 2023 image (`localhost/al2023-systemd:1.0.0`) for end-to-end
tests of systemd services in a sandbox session, paired with its companion
Amazon Linux 2023 split-CDN RPM dependency mirror profile.

The build starts from the pinned Amazon Linux 2023.12.20261120 base image on
public ECR, installs `systemd` from the matching locked Amazon Linux 2023
repository, confines the build CA bundle to a Podman build secret, and
configures `/sbin/init` as the default command.

## What this kit provides

- `Containerfile` and `build.sh` / `build.ps1`: build `localhost/al2023-systemd:1.0.0` and generate the schema 2 image-only toolchain recipe `al2023-systemd-1.0.0.json` (`default: false`, `registries: ["al2023"]`) bound to the exact `sha256:` image ID.
- `mirrors/al2023.json`: schema 1 public split-CDN RPM mirror profile (`name: "al2023"`, `revision: "2023.12.20261120-x86_64"`, `default: false`, `layout: "al2023-cdn"`) locked to the matching `2023.12.20261120` metadata GUID on `https://cdn.amazonlinux.com/al2023/core/guids/ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062/x86_64/` and RPM blobs on `https://cdn.amazonlinux.com/al2023/blobstore/`, with no LAN exceptions or credentials.

## Operators

An operator builds the image on the host and registers the generated recipe in
the shared sandbox toolchain library, and optionally registers the companion
mirror profile in the shared sandbox dependency mirror library. Every sandbox
wrapper (`sandbox-container`, `claude-container`, `codex-container`,
`opencode-container`, `pi-container`, or `antigravity-container`) shares both
libraries. Neither `build.sh` nor `build.ps1` mutates those libraries: run the
commands printed by the script as shown.

**Keep this kit and the generated recipe and mirror files outside every sandbox
workspace.** The build runs on the host with network access, and the wrappers
refuse recipe and mirror files inside a session's writable mounts.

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
- private `0700` directory ancestors for the output directory (not writable by
  group or others, as required by `--container-mirror add` `trusted()` checks;
  if an ancestor such as `~/.config` or an earlier `~/.config/al2023-systemd-toolchain`
  is `0775`, fix it with `chmod 700 ~/.config` or `chmod 700 ~/.config/al2023-systemd-toolchain`);
- a configured sandbox wrapper (`--container-setup`) with an engine image that
  supports nested systemd cgroup delegation;
- Python 3, which `build.sh` and the sandbox wrappers need on the host;
- network access to public ECR and `cdn.amazonlinux.com` during the build and
  optional mirror verification (behind a TLS-intercepting proxy, trust the host
  CA bundle in `--container-setup` and pass `--ca-bundle` if needed).

On a network that re-signs TLS, `build.sh` trusts the host system CA bundle by
default, or the bundle you pass with `--ca-bundle`:

```bash
./build.sh                                  # or: ./build.sh --ca-bundle /path/to/corporate-ca.pem
```

`build.sh` refuses root, a rootful engine, `CONTAINER_CONNECTION`, and any
`CONTAINER_HOST` that is not a local `unix://` socket. It creates
`${XDG_CONFIG_HOME:-~/.config}/al2023-systemd-toolchain` with mode `0700`
(override with `--recipe-dir DIR` outside the kit), builds
`localhost/al2023-systemd:1.0.0`, inspects its exact image ID, and atomically
writes both `al2023-systemd-1.0.0.json` and
`al2023-mirror-2023.12.20261120-x86_64.json`. Useful options:
- `--recipe-dir DIR`: write into a private directory outside the kit;
- `--ca-bundle FILE`: custom CA bundle for the build;
- `--mirror-name NAME`: install the mirror profile under a custom name (default `al2023`);
- `--mirror-default`: set `"default": true` on the installed mirror profile (default `false`);
- `--mirror-only`: install or customize only the AL2023 mirror profile without running Podman or rebuilding the image;
- `--no-mirror`: build and write only `al2023-systemd-1.0.0.json` (used by `build.ps1` inside Podman Machine);
- `--no-register-hint`: omit installed paths and registration commands.

Run the exact commands printed by `./build.sh` with any sandbox wrapper in place
of `sandbox-container`. For a kit cloned in `~/kits/al2023-systemd-toolchain`
it prints two separate registration blocks:

```bash
# 1. Register the Amazon Linux 2023 systemd image toolchain:
cd /home/me/kits/al2023-systemd-toolchain && sandbox-container --container-toolchain add /home/me/.config/al2023-systemd-toolchain/al2023-systemd-1.0.0.json

# 2. Optionally register and verify the Amazon Linux 2023 RPM mirror profile (for mirror or provider mode):
cd /home/me/kits/al2023-systemd-toolchain && sandbox-container --container-mirror add /home/me/.config/al2023-systemd-toolchain/al2023-mirror-2023.12.20261120-x86_64.json
sandbox-container --container-mirror verify al2023
```

Do not run these commands from `~`: both `--container-toolchain add` and
`--container-mirror add` refuse files inside the directory they run from (or
inside that directory's parent, when setup saved the worktree scope), and the
output directory sits inside your home directory. The printed commands enter
the kit directory instead, or the kit's `tests` directory when the kit sits
directly in your home directory.

Toolchain registration copies the exact image ID into the shared library and
checks the Amazon Linux 2023 release and systemd offline. Sessions that already
have a container engine can use the image immediately; if a session started
before the library held any images, open a new session.

Managing the toolchain and optional mirror profile:

```bash
sandbox-container --container-toolchain list
sandbox-container --container-toolchain verify al2023-systemd
sandbox-container --container-toolchain remove al2023-systemd

sandbox-container --container-mirror list
sandbox-container --container-mirror verify al2023
sandbox-container --container-mirror remove al2023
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
- network access to public ECR and `cdn.amazonlinux.com` from the machine
  during the build and optional mirror verification.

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

`build.ps1` validates options on Windows, runs
`build.sh --no-mirror --no-register-hint` inside the Podman Machine via
`podman machine ssh` against the machine's rootless engine and CA bundle, and
then atomically writes `al2023-mirror-2023.12.20261120-x86_64.json` (LF, UTF-8
without BOM) natively on Windows under `%LOCALAPPDATA%\al2023-systemd-toolchain`.
Supported parameters: `-Machine` (default `podman-machine-default`),
`-RecipeDir` (on a drive letter outside the kit), `-MirrorName` (default
`al2023`), `-MirrorDefault`, `-MirrorOnly` (writes only the mirror profile on
Windows without invoking Podman Machine), and `-NoRegisterHint`.

Run the exact commands printed by `.\build.ps1` with any sandbox wrapper (for
example `sandbox-container` or `codex-container`). For a kit cloned in
`C:\Kits\al2023-systemd-toolchain` it prints two separate registration blocks:

```powershell
# 1. Register the Amazon Linux 2023 systemd image toolchain:
Set-Location -LiteralPath 'C:\Kits\al2023-systemd-toolchain'
sandbox-container --container-toolchain add 'C:\Users\me\AppData\Local\al2023-systemd-toolchain\al2023-systemd-1.0.0.json'

# 2. Optionally register and verify the Amazon Linux 2023 RPM mirror profile (for mirror or provider mode):
Set-Location -LiteralPath 'C:\Kits\al2023-systemd-toolchain'
sandbox-container --container-mirror add 'C:\Users\me\AppData\Local\al2023-systemd-toolchain\al2023-mirror-2023.12.20261120-x86_64.json'
sandbox-container --container-mirror verify 'al2023'
```

Do not run them from your home folder, which contains `%LOCALAPPDATA%`: the
wrappers refuse files inside the directory they run from. The printed commands
enter the kit folder instead, or the kit's `tests` folder when the kit sits
directly in your home folder.

Listing, verifying, upgrading, and removing work the same way from PowerShell
(`--container-toolchain list`, `verify al2023-systemd`, `remove al2023-systemd`,
and `--container-mirror list`, `verify al2023`, `remove al2023`). If you
recreate the Podman Machine, its images and toolchain/mirror libraries are
removed: rerun `--container-setup`, then `.\build.ps1` and register both files
again.

## Verify systemd in the session (offline)

Start a sandbox session from this checkout (for example `sandbox-container`,
`claude-container`, or `codex-container`), check the image reference under
`al2023-systemd` in `/toolchains/toolchains.md`, and run the offline smoke
test:

```bash
# On the host (Linux, WSL2, or PowerShell), from this checkout:
sandbox-container

# Inside the sandbox session:
grep -A8 '^## al2023-systemd' /toolchains/toolchains.md
image=localhost/al2023-systemd:1.0.0
bash tests/smoke-systemd.sh "$image"
```

You can also run the smoke test non-interactively with
`sandbox-container -c 'bash tests/smoke-systemd.sh localhost/al2023-systemd:1.0.0'`.

The offline smoke test starts the image with `--network=none` and its default
command, verifies that systemd is PID 1, waits for `running` or `degraded`,
checks that a transient unit becomes active and writes to the journal, and
removes its container on exit.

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

## Use DNF through the Amazon Linux 2023 split-CDN dependency mirror

Amazon Linux 2023 uses a split CDN layout (`layout: "al2023-cdn"`): repository
metadata is served from the release-locked GUID path while RPM package files are
referenced by relative `../../../../../blobstore/<sha256>/<pkg>.rpm` paths under
`https://cdn.amazonlinux.com/al2023/blobstore/`. In `mirror` or `provider`
sessions, the sandbox dependency mirror serves both halves under:

```text
http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062/x86_64/
```

**Explicit mirror activation.** Because `al2023-systemd` is an image-only
toolchain (`default: false`), its `registries: ["al2023"]` metadata documents
the companion profile in `/toolchains/toolchains.md` but does not auto-select
the profile at session startup. Activate `al2023` using either:

1. Default profile installation: run `./build.sh --mirror-only --mirror-default`
   (or `.\build.ps1 -MirrorOnly -MirrorDefault`) and register the resulting
   profile with `--container-mirror add`, OR
2. Per-workspace selection: create `.sandbox-mirrors.json` in your workspace
   root before launching the session:
   ```json
   {"profiles": ["al2023"]}
   ```

Inside a `mirror` or `provider` session with `al2023` active, containers
started with `--network=host` can install signed Amazon Linux 2023 RPMs with
`gpgcheck=1` and the image's bundled Amazon Linux 2023 GPG key, while
containers started with `--network=none` remain completely isolated from
`127.0.0.1:18081`:

```bash
image=localhost/al2023-systemd:1.0.0
repo='http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062/x86_64/'
target=$(podman run --detach --rm --pull=never --network=host \
    --entrypoint /bin/sh "$image" -c 'sleep 300')
podman exec "$target" dnf -y --disablerepo='*' \
    --repofrompath="m-al2023,$repo" \
    --enablerepo=m-al2023 \
    --setopt=m-al2023.gpgcheck=1 \
    --setopt=m-al2023.gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-amazon-linux-2023 \
    install tree
podman stop "$target"
```

You can use the same `dnf` flags inside a `Containerfile` built with
`podman build --pull=never --network=host`.

### Verify DNF through the mirror in a session

With `localhost/al2023-systemd:1.0.0` registered and `al2023` active in a
`mirror` or `provider` session, run the mirror smoke test (defaults to
`localhost/al2023-systemd:1.0.0` and package `tree`; pass `[image] [package]`
to override, or set `AL2023_MIRROR_PROFILE` when registered under a custom
name):

```bash
bash tests/smoke-dnf-mirror.sh
# Or non-interactively from the host:
sandbox-container -c 'bash tests/smoke-dnf-mirror.sh'
```

`tests/smoke-dnf-mirror.sh` derives the split-CDN path from
`mirrors/al2023.json`, verifies rootless Podman and image presence, probes the
local mirror `repomd.xml`, installs the package with `gpgcheck=1` and
`RPM-GPG-KEY-amazon-linux-2023` inside a disposable container, verifies
`--network=none` cannot reach the mirror, and removes its containers on exit.

## Host unit tests

Run the installer and schema test suites on the host (no network or live Podman
build required):

- Linux, WSL2, or macOS (use a private `0700` temporary directory for `trusted()` tests; set `SANDBOX_CONTAINER_DIR` to also cross-validate against `sandbox-container`):
  ```bash
  AL2023_TOOLCHAIN_TEST_TMPDIR="$HOME/.cache" \
      SANDBOX_CONTAINER_DIR=../sandbox-container \
      python3 -m unittest discover -s tests -v
  ```
- Windows PowerShell 5.1 or PowerShell 7:
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File tests\build_ps1_tests.ps1
  pwsh -NoProfile -File tests/build_ps1_tests.ps1
  ```
