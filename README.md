# al2023-systemd-toolchain

An Amazon Linux 2023 image (`localhost/al2023-systemd:1.1.0`) for end-to-end
tests of systemd services in a sandbox session, paired with its companion
Amazon Linux 2023 split-CDN RPM dependency mirror profile.

The build starts from the pinned Amazon Linux 2023.12.20261219 base image on
public ECR, installs `systemd` from the matching locked Amazon Linux 2023
repository, confines the build CA bundle to a Podman build secret, and
configures `/sbin/init` as the default command.

## What this kit provides

- `Containerfile` and `build.sh` / `build.ps1`: build native `localhost/al2023-systemd:1.1.0` (`x86_64` or `aarch64`) from the multi-arch Amazon Linux `2023.12.20261219` OCI index and generate the schema 2 image-only toolchain recipe `al2023-systemd-1.1.0.json` (`default: false`, `registries: ["al2023"]`) bound to the exact `sha256:` image ID.
- `mirrors/al2023.x86_64.json` (`revision: "2023.12.20261219-x86_64"`) and `mirrors/al2023.aarch64.json` (`revision: "2023.12.20261219-aarch64"`): schema 1 public split-CDN RPM mirror profiles (`name: "al2023"`, `default: false`, `layout: "al2023-cdn"`) locked to the matching `2023.12.20261219` metadata GUID on `https://cdn.amazonlinux.com/al2023/core/guids/1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76/<arch>/` and RPM blobs on `https://cdn.amazonlinux.com/al2023/blobstore/`, with no LAN exceptions or credentials.

## Architecture status

| Target Linux architecture | Base OCI image | Mirror profile | Status |
| --- | --- | --- | --- |
| `x86_64` (`amd64`) | Multi-arch `amazonlinux@sha256:9e9af0f7...` | `mirrors/al2023.x86_64.json` | Reviewed and pinned (`2023.12.20261219-x86_64`) |
| `aarch64` (`arm64`) | Multi-arch `amazonlinux@sha256:9e9af0f7...` | `mirrors/al2023.aarch64.json` | Reviewed and pinned (`2023.12.20261219-aarch64`) |

`build.sh` and `build.ps1` auto-detect the host architecture (normalizing `amd64`/`x64` to `x86_64` and `arm64` to `aarch64`) and accept `--arch` / `-Arch`. Full builds require the native architecture; `--mirror-only` / `-MirrorOnly` can install any reviewed architecture's mirror profile without Podman.

## Operators

An operator builds the image on the host and registers the generated recipe in
the shared sandbox toolchain library, and optionally registers the companion
mirror profile in the shared sandbox dependency mirror library. Every sandbox
wrapper (`hull-core`, `hull-amber`, `hull-cobalt`,
`hull-jade`, `hull-opal`, `hull-quartz`, or `hull-slate`) shares both
libraries. Neither `build.sh` nor `build.ps1` mutates those libraries: run the
commands printed by the script as shown.

**Keep this kit and the generated recipe and mirror files outside every sandbox
workspace.** The build runs on the host with network access, and the wrappers
refuse recipe and mirror files inside a session's writable mounts.

**On macOS and Windows the image must be built in the wrappers' `hull`
machine.** The wrappers run in a dedicated rootless Podman Machine named
`hull`, and `--hull-toolchain add` looks for the local image in that machine's
engine. An image built in another machine, such as `podman-machine-default`,
is not visible there, and `add` stops with `The host engine has no local image
sha256:...`. To fix it:

1. Stop the other machine.
2. Run the build again; it now builds in `hull` and rewrites the recipe with the new image ID.
3. Run the printed `add` again.

The mirror profile does not change and stays registered.

The wrappers start `hull` for a session and stop it when the last session ends.
The build joins the same machine lease, as hull describes it for host tools
in [docs/templates/macos.md.tmpl](https://github.com/yarilc/hull/blob/main/docs/templates/macos.md.tmpl)
and [docs/templates/windows.md.tmpl](https://github.com/yarilc/hull/blob/main/docs/templates/windows.md.tmpl)
(section "Machine lease for host tools"):
- it refuses while another Podman Machine runs, and never stops that machine;
- it refuses a missing or rootful `hull`;
- it starts `hull` when it is stopped, and stops it again when the build ends and no wrapper session or other tool uses it;
- a wrapper session open during the build shares the machine, and keeps it running if the build ends first.

The printed `--hull-toolchain add` then starts and stops `hull` again on its
own. If you close the terminal or console during a build, `hull` may stay
running until the next wrapper session or build ends.

### Releases

Install the kit from its [GitHub Releases](https://github.com/yarilc/al2023-systemd-toolchain/releases), not from a clone: `main` can hold changes that no release has smoke-tested yet. Each release publishes the kit in two formats, `al2023-systemd-toolchain-vX.Y.Z.tar.gz` and `al2023-systemd-toolchain-vX.Y.Z.zip`, with `SHA256SUMS` and a build provenance attestation for each archive. The archive holds everything the operator steps below use; tests, planning files and CI configuration stay in the repository.

The steps below install version `1.1.0`, the version of this README. Before you run the archive's files, verify both:
- **Checksum:** detects a damaged or incomplete download.
- **Attestation:** `gh attestation verify` checks, with the [GitHub CLI](https://cli.github.com/), that the archive was built by this repository's release workflow. If you cannot install the GitHub CLI, the checksum alone still detects a damaged download, but it does not prove where the archive came from.

Each archive extracts into its own versioned directory, such as `al2023-systemd-toolchain-v1.1.0/`. Extract it under a kit directory such as `~/kits/` or `C:\Kits\`, never directly in your home directory: `build.sh` and `build.ps1` stop there and ask you to move the kit into a subdirectory.

### Linux and WSL

Use this workflow on a native Linux host (`x86_64` or `aarch64`) or inside a
standalone WSL2 Linux distribution (for example Ubuntu in WSL2) that runs its
own rootless Podman engine and Linux sandbox wrapper. On Apple Silicon macOS,
where the sandbox runs in the `hull` Podman Machine of Homebrew `podman`, follow
[macOS (Apple Silicon Podman Machine)](#macos-apple-silicon-podman-machine).
If you run the sandbox from Windows PowerShell, with `podman.exe` and its
WSL-backed `hull` Podman Machine, follow [Windows (Podman Machine)](#windows-podman-machine).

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
- on standalone WSL2, keep the kit, recipe directory, and test
  workspaces on the native WSL2 Linux filesystem (`~/...`, `~/.config/...`)
  rather than under `/mnt/c` (`drvfs`) for Unix permissions, performance, and
  LF line endings;
- private `0700` directory ancestors for the output directory (not writable by
  group or others, as required by `--hull-mirror add` `trusted()` checks;
  if an ancestor such as `~/.config` or an earlier `~/.config/al2023-systemd-toolchain`
  is `0775`, fix it with `chmod 700 ~/.config` or `chmod 700 ~/.config/al2023-systemd-toolchain`);
- a configured sandbox wrapper (`--hull-setup`) with an engine image that
  supports nested systemd cgroup delegation;
- Python 3, which `build.sh` and the sandbox wrappers need on the host;
- network access to public ECR and `cdn.amazonlinux.com` during the build and
  optional mirror verification (behind a TLS-intercepting proxy, trust the host
  CA bundle in `--hull-setup` and pass `--ca-bundle` if needed).

#### Install from a release

Download the release into `~/kits`, verify it and extract it:

```bash
mkdir -p ~/kits && cd ~/kits
curl -fLO https://github.com/yarilc/al2023-systemd-toolchain/releases/download/v1.1.0/al2023-systemd-toolchain-v1.1.0.tar.gz
curl -fLO https://github.com/yarilc/al2023-systemd-toolchain/releases/download/v1.1.0/SHA256SUMS
grep ' al2023-systemd-toolchain-v1.1.0.tar.gz$' SHA256SUMS | sha256sum -c -
gh attestation verify al2023-systemd-toolchain-v1.1.0.tar.gz --repo yarilc/al2023-systemd-toolchain \
  --signer-workflow yarilc/al2023-systemd-toolchain/.github/workflows/release.yml
tar -xzf al2023-systemd-toolchain-v1.1.0.tar.gz
```

On a network that re-signs TLS, `build.sh` trusts the host system CA bundle by
default, or the bundle you pass with `--ca-bundle`. For every Linux build,
`build.sh` stages a `0400` copy of the CA bundle inside a newly created private
`0700` temporary directory (labeled `container_file_t:s0` on SELinux-enforcing
hosts) and removes it immediately after `podman build`, so custom CA bundles
under `$HOME` work on SELinux-enforcing hosts without modifying or relabeling
your file. Build from the extracted directory:

```bash
cd ~/kits/al2023-systemd-toolchain-v1.1.0
./build.sh                                  # or: ./build.sh --ca-bundle /path/to/corporate-ca.pem
```

`build.sh` refuses root, a rootful engine, an unverifiable SELinux state,
`--machine` on Linux, `CONTAINER_CONNECTION`, and any `CONTAINER_HOST` that is
not a local `unix://` socket. It creates
`${XDG_CONFIG_HOME:-~/.config}/al2023-systemd-toolchain` with mode `0700`
(override with `--recipe-dir DIR` outside the kit), builds
`localhost/al2023-systemd:1.1.0`, inspects its exact image ID, and atomically
writes both `al2023-systemd-1.1.0.json` and
`al2023-mirror-2023.12.20261219-<arch>.json`. Useful options:
- `--arch x86_64|aarch64`: override architecture auto-detection (`amd64`/`x64` and `arm64` are normalized; full builds require matching host architecture);
- `--machine NAME`: select the Podman Machine on macOS (default: `$HULL_CORE_MACOS_MACHINE` or `hull`, the wrappers' machine; macOS only);
- `--recipe-dir DIR`: write into a private directory outside the kit;
- `--ca-bundle FILE`: custom CA bundle for the build;
- `--mirror-name NAME`: install the mirror profile under a custom name (default `al2023`);
- `--mirror-default`: set `"default": true` on the installed mirror profile (default `false`);
- `--mirror-only`: install or customize only the AL2023 mirror profile without running Podman or rebuilding the image;
- `--no-mirror`: build and write only `al2023-systemd-1.1.0.json` (used inside the Podman Machine by `build.ps1`, and by `build.sh` on macOS);
- `--no-register-hint`: omit installed paths and registration commands.

Run the exact commands printed by `./build.sh` with any sandbox wrapper in place
of `hull-core`. For the kit extracted in `~/kits/al2023-systemd-toolchain-v1.1.0`
it prints two separate registration blocks:

```bash
# 1. Register the Amazon Linux 2023 systemd image toolchain:
cd /home/me/kits/al2023-systemd-toolchain-v1.1.0 && hull-core --hull-toolchain add /home/me/.config/al2023-systemd-toolchain/al2023-systemd-1.1.0.json

# 2. Optionally register and verify the Amazon Linux 2023 RPM mirror profile (for mirror or provider mode):
cd /home/me/kits/al2023-systemd-toolchain-v1.1.0 && hull-core --hull-mirror add /home/me/.config/al2023-systemd-toolchain/al2023-mirror-2023.12.20261219-x86_64.json
hull-core --hull-mirror verify al2023
```

Do not run these commands from `~`: both `--hull-toolchain add` and
`--hull-mirror add` refuse files inside the directory they run from (or
inside that directory's parent, when setup saved the worktree scope), and the
output directory sits inside your home directory. The printed commands enter
the kit directory instead.

Toolchain registration copies the exact image ID into the shared library and
checks the Amazon Linux 2023 release and systemd offline. Sessions that already
have a container engine can use the image immediately; if a session started
before the library held any images, open a new session.

Managing the toolchain and optional mirror profile:

```bash
hull-core --hull-toolchain list
hull-core --hull-toolchain verify al2023-systemd
hull-core --hull-toolchain remove al2023-systemd

hull-core --hull-mirror list
hull-core --hull-mirror verify al2023
hull-core --hull-mirror remove al2023
```

Close running sessions that have a container engine before replacing or
removing an image toolchain. After registering a new version, you can remove an
old image from host Podman storage with
`podman rmi localhost/al2023-systemd:<old version>`.

### Windows (Podman Machine)

Use this workflow from Windows PowerShell when the sandbox runs in the
WSL-backed `hull` Podman Machine of `podman.exe`. If you run rootless Podman
and a Linux sandbox wrapper natively inside a standalone WSL2 Linux
distribution instead, follow [Linux and WSL](#linux-and-wsl).

Prerequisites:
- the dedicated rootless `hull` Podman Machine (WSL provider) that a hull
  wrapper's `--hull-install` or `--hull-setup` creates; it may be stopped,
  but `podman-machine-default` and any other machine must be stopped;
- Windows PowerShell 5.1 or PowerShell 7 allowing local scripts (for example
  `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`);
- the kit and the recipe directory on a local Windows drive letter;
- network access to public ECR and `cdn.amazonlinux.com` from the machine
  during the build and optional mirror verification.

On a network that re-signs TLS, enable host CA trust in `--hull-install` /
`--hull-setup`, which imports the Windows root certificates into the `hull`
machine with Podman 6.0+, or import them once by hand while no sandbox session
is running:

```powershell
podman machine stop hull
podman machine set hull --import-native-ca
podman machine start hull
```

#### Install from a release

From PowerShell, download the release into `C:\Kits`, compare the archive with its `SHA256SUMS` line, verify its attestation and extract it:

```powershell
New-Item -ItemType Directory -Force -Path C:\Kits | Out-Null
Set-Location -LiteralPath C:\Kits
Invoke-WebRequest -UseBasicParsing -OutFile al2023-systemd-toolchain-v1.1.0.zip -Uri https://github.com/yarilc/al2023-systemd-toolchain/releases/download/v1.1.0/al2023-systemd-toolchain-v1.1.0.zip
Invoke-WebRequest -UseBasicParsing -OutFile SHA256SUMS -Uri https://github.com/yarilc/al2023-systemd-toolchain/releases/download/v1.1.0/SHA256SUMS
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath al2023-systemd-toolchain-v1.1.0.zip).Hash.ToLowerInvariant()
if (-not (Get-Content -LiteralPath SHA256SUMS | Where-Object { $_ -eq "$hash  al2023-systemd-toolchain-v1.1.0.zip" })) { throw 'al2023-systemd-toolchain-v1.1.0.zip does not match SHA256SUMS' }
gh attestation verify al2023-systemd-toolchain-v1.1.0.zip --repo yarilc/al2023-systemd-toolchain --signer-workflow yarilc/al2023-systemd-toolchain/.github/workflows/release.yml
Expand-Archive -LiteralPath al2023-systemd-toolchain-v1.1.0.zip -DestinationPath C:\Kits
```

If you downloaded the archive with a browser instead, Windows marks the extracted scripts as downloaded from the internet and `RemoteSigned` refuses to run them. After verifying the archive, unblock them once:

```powershell
Get-ChildItem -LiteralPath C:\Kits\al2023-systemd-toolchain-v1.1.0 -Recurse | Unblock-File
```

Then, from PowerShell in the extracted directory, run `build.ps1`:

```powershell
Set-Location -LiteralPath C:\Kits\al2023-systemd-toolchain-v1.1.0
podman machine list
.\build.ps1
```

`build.ps1` validates options on Windows, joins the machine lease of `hull`
(starting it when it is stopped), runs
`build.sh --arch <arch> --no-mirror --no-register-hint` inside the Podman
Machine via `podman machine ssh` against the machine's rootless engine and CA
bundle, leaves the lease (stopping `hull` when nothing else uses it), and then atomically writes `al2023-mirror-2023.12.20261219-<arch>.json`
(LF, UTF-8 without BOM) natively on Windows under
`%LOCALAPPDATA%\al2023-systemd-toolchain`. Supported parameters: `-Arch`
(`x86_64` or `aarch64`), `-Machine` (default `$env:HULL_CORE_WINDOWS_MACHINE`
or `hull`),
`-RecipeDir` (on a drive letter outside the kit), `-MirrorName` (default
`al2023`), `-MirrorDefault`, `-MirrorOnly` (writes only the mirror profile on
Windows without invoking Podman Machine), and `-NoRegisterHint`.

On Windows the build sets the read-only attribute on each toolchain recipe it publishes, because the sandbox sees DrvFS files without it as group- and world-writable and refuses them; run the printed `--hull-toolchain add` command as is, without changing attributes or permissions. A rebuild replaces a read-only recipe and leaves the new one read-only; if the build fails, an existing recipe keeps its attribute.

Run the exact commands printed by `.\build.ps1` with any sandbox wrapper (for
example `hull-core` or `hull-jade`). For the kit extracted in
`C:\Kits\al2023-systemd-toolchain-v1.1.0` it prints two separate registration blocks:

```powershell
# 1. Register the Amazon Linux 2023 systemd image toolchain:
Set-Location -LiteralPath 'C:\Kits\al2023-systemd-toolchain-v1.1.0'
hull-core --hull-toolchain add 'C:\Users\me\AppData\Local\al2023-systemd-toolchain\al2023-systemd-1.1.0.json'

# 2. Optionally register and verify the Amazon Linux 2023 RPM mirror profile (for mirror or provider mode):
Set-Location -LiteralPath 'C:\Kits\al2023-systemd-toolchain-v1.1.0'
hull-core --hull-mirror add 'C:\Users\me\AppData\Local\al2023-systemd-toolchain\al2023-mirror-2023.12.20261219-x86_64.json'
hull-core --hull-mirror verify 'al2023'
```

Do not run them from your home folder, which contains `%LOCALAPPDATA%`: the
wrappers refuse files inside the directory they run from. The printed commands
enter the kit folder instead.

Listing, verifying, upgrading, and removing work the same way from PowerShell
(`--hull-toolchain list`, `verify al2023-systemd`, `remove al2023-systemd`,
and `--hull-mirror list`, `verify al2023`, `remove al2023`).

If you recreate the Podman Machine, the locally built image and the toolchain
library inside it are removed, and `--hull-toolchain restore` cannot bring back
a toolchain whose image was built in the machine. Rerun `--hull-setup`, then
`.\build.ps1`, and run the printed `--hull-toolchain add` command. Your
`al2023` mirror profile stays on the host in
`%USERPROFILE%\.config\hull\shared\mirrors\` and survives the recreation: you
do not add it again.

### macOS (Apple Silicon Podman Machine)

Use this workflow from a native macOS terminal (`zsh` or `bash`) on Apple
Silicon (`arm64` / `aarch64`) with a managed sandbox command.

Prerequisites:
- the dedicated rootless `hull` Podman Machine that a hull wrapper's
  `--hull-setup` creates, with an engine image that supports nested systemd
  cgroup delegation; `hull` may be stopped, but `podman-machine-default` and
  any other machine must be stopped;
- Python 3 on macOS (also required by the sandbox wrapper);
- keep the kit and `--recipe-dir` under a host path shared with the
  Podman Machine at the same absolute path (such as
  `~/kits/al2023-systemd-toolchain-v1.1.0` and the default
  `~/.config/al2023-systemd-toolchain`, or an explicitly shared `--volume`),
  outside every sandbox workspace;
- network access to public ECR and `cdn.amazonlinux.com` from the Podman
  Machine during the build and optional mirror verification (behind a
  TLS-intercepting proxy, enable host CA trust in `--hull-setup`, which
  imports the macOS CAs into `hull`, or pass `--ca-bundle` on a shared path).

#### Install from a release

From a native macOS terminal, download the release into `~/kits`, verify it and extract it (macOS uses `shasum -a 256` for the checksum):

```bash
mkdir -p ~/kits && cd ~/kits
curl -fLO https://github.com/yarilc/al2023-systemd-toolchain/releases/download/v1.1.0/al2023-systemd-toolchain-v1.1.0.tar.gz
curl -fLO https://github.com/yarilc/al2023-systemd-toolchain/releases/download/v1.1.0/SHA256SUMS
grep ' al2023-systemd-toolchain-v1.1.0.tar.gz$' SHA256SUMS | shasum -a 256 -c -
gh attestation verify al2023-systemd-toolchain-v1.1.0.tar.gz --repo yarilc/al2023-systemd-toolchain \
  --signer-workflow yarilc/al2023-systemd-toolchain/.github/workflows/release.yml
tar -xzf al2023-systemd-toolchain-v1.1.0.tar.gz
```

Then build from the extracted directory:

```bash
cd ~/kits/al2023-systemd-toolchain-v1.1.0
./build.sh
```

`build.sh` automatically detects `Darwin` (`arm64` -> `aarch64`), joins the
machine lease of the selected rootless Podman Machine (`--machine`, defaulting
to `$HULL_CORE_MACOS_MACHINE` or `hull`) with `tools/machine_lease.py`,
starting it when it is stopped, delegates the native `aarch64` build inside
the machine automatically (with SELinux-safe CA staging), stops the machine
again when no wrapper session uses it, writes `al2023-systemd-1.1.0.json` and
`al2023-mirror-2023.12.20261219-aarch64.json` under
`~/.config/al2023-systemd-toolchain` (mode `0700`), and prints the exact
commands to run directly from your macOS terminal — no manual
`podman machine ssh` is required. Run the printed `--hull-toolchain add`
command (and optionally `--hull-mirror add` and `verify`) with any
configured sandbox wrapper (`hull-core`, `hull-amber`,
`hull-jade`, etc.), never from `~`.

If you recreate the Podman Machine, the locally built image and the toolchain
library inside it are removed, and `--hull-toolchain restore` cannot bring back
a toolchain whose image was built in the machine. Rerun `--hull-setup`, then
`./build.sh`, and run the printed `--hull-toolchain add` command. Your `al2023`
mirror profile stays on the Mac in `~/.config/hull/shared/mirrors/` and
survives the recreation: you do not add it again.

## Verify systemd in the session (offline)

Check the registered image from the host with any wrapper:

```bash
hull-core --hull-toolchain verify al2023-systemd
```

Then start a sandbox session from a project directory (for example with
`hull-core`, `hull-amber`, or `hull-jade`) and check the image reference under
`al2023-systemd` in `/toolchains/toolchains.md`:

```bash
grep -A8 '^## al2023-systemd' /toolchains/toolchains.md
```

For end-to-end service tests, start a disposable target without network access
and wait for systemd to finish booting:

```bash
image=localhost/al2023-systemd:1.1.0
target=$(podman run --detach --rm --pull=never --network=none --systemd=always "$image")
podman exec "$target" timeout 120 sh -c '
    until systemctl is-system-running 2>/dev/null | grep -qxE "running|degraded"; do
        sleep 1
    done
'
# Run the service tests with podman exec "$target" ...
podman stop "$target"
```

## Upgrading and rolling back

- **Upgrading:** install the new release next to the current one, as in your
  platform's section, for example into `~/kits/al2023-systemd-toolchain-vX.Y.Z/` or
  `C:\Kits\al2023-systemd-toolchain-vX.Y.Z\`. Run its `./build.sh` or `.\build.ps1` and the
  printed commands: the new toolchain version replaces `al2023-systemd`, and a
  new mirror profile revision replaces `al2023`. Close running sessions that
  have a container engine before replacing an image toolchain. Keep the
  previous directory until you no longer need to roll back, then delete it with
  its archive.
- **Rolling back:** register the previous version's recipe again. If you
  removed its image from Podman, run the build again in the previous version's
  directory, then its printed commands.

## Use DNF through the Amazon Linux 2023 split-CDN dependency mirror

Amazon Linux 2023 uses a split CDN layout (`layout: "al2023-cdn"`): repository
metadata is served from the release-locked GUID path while RPM package files are
referenced by relative `../../../../../blobstore/<sha256>/<pkg>.rpm` paths under
`https://cdn.amazonlinux.com/al2023/blobstore/`. In `mirror` or `provider` sessions, the sandbox dependency mirror serves both
halves under:

- `x86_64`:
  ```text
  http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76/x86_64/
  ```
- `aarch64`:
  ```text
  http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76/aarch64/
  ```

**Explicit mirror activation.** Because `al2023-systemd` is an image-only
toolchain (`default: false`), its `registries: ["al2023"]` metadata documents
the companion profile in `/toolchains/toolchains.md` but does not auto-select
the profile at session startup. Activate `al2023` using either:

1. Default profile installation: run `./build.sh --mirror-only --mirror-default`
   (or `.\build.ps1 -MirrorOnly -MirrorDefault`) and register the resulting
   profile with `--hull-mirror add`, OR
2. Per-workspace selection: create `.hull-mirrors.json` in your workspace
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
image=localhost/al2023-systemd:1.1.0
repo='http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76/x86_64/'
target=$(podman run --detach --rm --pull=never --network=host \
    --entrypoint /bin/sh "$image" -c 'sleep 300')
podman exec "$target" dnf -y --disablerepo='*' \
    --repofrompath="m-al2023,$repo" \
    --enablerepo=m-al2023 \
    --setopt=m-al2023.skip_if_unavailable=False \
    --setopt=m-al2023.gpgcheck=1 \
    --setopt=m-al2023.gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-amazon-linux-2023 \
    install tree
podman stop "$target"
```

Amazon Linux 2023's `/etc/dnf/dnf.conf` sets `skip_if_unavailable=True`:
without `--setopt=m-al2023.skip_if_unavailable=False`, `dnf` skips an
unreachable mirror and reports only that the package is missing. You can use
the same `dnf` flags inside a `Containerfile` built with
`podman build --pull=never --network=host`.

## Maintainers: working from a clone

Kit maintainers work from a clone of `main`, which can hold unreleased changes:

```bash
git clone https://github.com/yarilc/al2023-systemd-toolchain.git ~/kits/al2023-systemd-toolchain
cd ~/kits/al2023-systemd-toolchain
```

Update the clone with `git pull`. Build and register from the clone as an operator does from a release. If the kit is cloned directly inside `~` (`~/al2023-systemd-toolchain`), the printed commands enter the kit's `tests` directory so that `add` passes the location check even with worktree scope enabled.

### Session smoke tests

Start a sandbox session from the clone and run the offline smoke test:

```bash
# On the host (Linux, WSL2, or PowerShell), from the clone:
hull-core

# Inside the sandbox session:
grep -A8 '^## al2023-systemd' /toolchains/toolchains.md
image=localhost/al2023-systemd:1.1.0
bash tests/smoke-systemd.sh "$image"
```

You can also run the smoke test non-interactively with
`hull-core -c 'bash tests/smoke-systemd.sh localhost/al2023-systemd:1.1.0'`.

The offline smoke test starts the image with `--network=none` and its default
command, verifies that systemd is PID 1, waits for `running` or `degraded`,
checks that a transient unit becomes active and writes to the journal, and
removes its container on exit.


### DNF mirror smoke test

With `localhost/al2023-systemd:1.1.0` registered and `al2023` active in a
`mirror` or `provider` session, run the mirror smoke test (defaults to
`localhost/al2023-systemd:1.1.0` and package `tree`; pass `[image] [package]`
to override, or set `AL2023_MIRROR_PROFILE` when registered under a custom
name):

```bash
bash tests/smoke-dnf-mirror.sh
# Or non-interactively from the host:
hull-core -c 'bash tests/smoke-dnf-mirror.sh'
```

`tests/smoke-dnf-mirror.sh` derives the split-CDN path from the
architecture-matched `mirrors/al2023.<arch>.json`, verifies rootless Podman and
image presence, probes the local mirror `repomd.xml`, installs the package with
`gpgcheck=1` and `RPM-GPG-KEY-amazon-linux-2023` inside a disposable container,
verifies `--network=none` cannot reach the mirror, and removes its containers
on exit.

### Host unit tests

Run the installer and schema test suites on the host (no network or live Podman
build required):

- Linux, WSL2, or macOS (use a private `0700` temporary directory for `trusted()` tests; set `HULL_REFERENCE_DIR` to also cross-validate against `hull`):
  ```bash
  AL2023_TOOLCHAIN_TEST_TMPDIR="$HOME/.cache" \
      HULL_REFERENCE_DIR=../hull \
      python3 -m unittest discover -s tests -v
  ```
- Windows PowerShell 5.1 or PowerShell 7:
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File tests\build_ps1_tests.ps1
  pwsh -NoProfile -File tests\build_ps1_tests.ps1
  ```

  The machine lease cases of `tests\build_ps1_tests.ps1` need PowerShell 7 on
  Linux or macOS (`pwsh -NoProfile -File tests/build_ps1_tests.ps1`), where a
  script can stand in for `podman.exe`; on Windows they are skipped.

### Releasing

A release bumps `VERSION` and updates this README's release names, download paths and printed examples to the new version in the same commit: the release packaging refuses a README that names another version.

Before a version is tagged, an operator runs the offline smoke tests
(`tests/smoke-systemd.sh`) in Hull sessions on x86_64 and on aarch64 and records both runs in
`release-smoke.json`, committing only that file on the tested commit. The
release workflow publishes nothing unless that record confirms the tagged
version on both architectures with no other change since the tested commit.
Mirror smoke tests are manual checks outside this gate. The shared release
files come from hull; see its `docs/propagation.md`, section "Toolchain
kits".
