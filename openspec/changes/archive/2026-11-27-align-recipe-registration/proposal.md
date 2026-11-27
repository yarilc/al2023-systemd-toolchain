# Proposal

## Why

`build.sh` and `build.ps1` already write the recipe to the expected directories (`~/.config/al2023-systemd-toolchain/` and `%LOCALAPPDATA%\al2023-systemd-toolchain\`). The registration command they print, however, starts from the home directory: `cd ~ && …` on Linux and `Set-Location $env:USERPROFILE` on Windows. The README does the same. Every sandbox wrapper refuses a recipe inside the directory that `add` runs from, and both recipe directories are inside the home directory. The printed command therefore always fails. The same fix lands in docgen, rocky9 and ubuntu, in changes of the same name.

## What Changes

- **`build.sh`** prints `cd <registration directory> && sandbox-container --container-toolchain add <recipe>`, both paths absolute and quoted, followed by one line explaining why the command does not run from `~`.
- **`build.ps1`** prints `Set-Location -LiteralPath '<registration directory>'` and `sandbox-container --container-toolchain add '<recipe>'` on two lines.
- **Registration directory.** It is the kit directory, or the kit's `tests` directory when the kit's parent directory contains the recipe, for example a kit cloned directly in the home directory. The command then passes the wrappers' check whether or not setup saved the worktree scope.
- **README:** the Linux and Windows registration examples follow the printed command and drop `cd ~` and `Set-Location $env:USERPROFILE`.
- **Unchanged:** the build, the recipe content and the default recipe directories.

## Capabilities

### New Capabilities

### Modified Capabilities

- `al2023-systemd-toolchain`: the printed registration command must pass the wrappers' recipe-location check, and the README must document it.

## Impact

- `build.sh`, `build.ps1`: the final message only.
- `README.md`: the registration steps in `### Linux and WSL` and `### Windows (Podman Machine)`.
- No wrapper change: the wrappers' recipe-location check (`setup/toolchains.py`, `check_recipe_location`) stays as it is.
- Verification: in the working session, `build.sh` runs against a fake `podman`. `build.ps1` cannot run: there is no `pwsh` and no PowerShell image. Its Windows run is a follow-up after closure.
