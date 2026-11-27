# Design

## Context

- **What the wrappers refuse.** `--container-toolchain add` refuses a recipe file in three places (`setup/toolchains.py`, `check_recipe_location`, in all six wrappers since `sandbox-ref-29`):
  - inside the directory it runs from;
  - inside that directory's parent, when setup saved the worktree scope;
  - inside a wrapper state directory.
- **Windows.** The Windows entry runs `add` from the PowerShell location translated to its drive mount.
- **Measured 2026-11-27.** With the current directory set to the home directory, the check refuses a recipe under `~/.config/`. On Windows, `%LOCALAPPDATA%` is under `USERPROFILE`.
- **State directories.** None of the six wrappers' state directories contains `~/.config/al2023-systemd-toolchain`.
- **Today's hints.** `build.sh` prints `cd ~ && sandbox-container --container-toolchain add %q`. `build.ps1` prints `Set-Location $env:USERPROFILE` before the `add` line.

## Goals / Non-Goals

**Goals:**
- The printed command passes the location check in every documented layout, with or without the worktree scope, using the same rule and form as the docgen, rocky9 and ubuntu kits.

**Non-Goals:**
- Changing the build, the recipe, the default directories, or the wrappers' check.

## Decisions

### D1. Registration directory: the kit, or the kit's `tests`

The rule follows from the check in Context:
- **The kit (K):** the build refuses a recipe directory inside K, so K is accepted without the worktree scope. With the scope, the check looks at K's parent. That is still accepted unless the parent contains the recipe, as with a kit cloned directly in `~` or `C:\Users\me`.
- **The fallback, `K/tests`:** its parent is K, so it is accepted in both cases. `tests` is tracked in the kit.

The scripts compute the directory before building. If the fallback is needed and `tests` is missing, they stop before building.

*Alternatives:*
- `cd ~`: refused with the default directories.
- Always `K/tests`: correct, but odd for the usual layout.
- Relaxing the wrappers: needs a reference change and a release, and installed releases would still refuse.

### D2. Printed form

- **`build.sh`:** `cd %q && sandbox-container --container-toolchain add %q`.
- **`build.ps1`:** `Set-Location -LiteralPath '<dir>'`, then `sandbox-container --container-toolchain add '<recipe>'`, with apostrophes doubled. Windows PowerShell 5.1 has no `&&`.

Both add one line: the command runs from the kit because the wrappers refuse a recipe inside the directory they run from. The containment test in `build.ps1` reuses its `Test-Inside`. In `build.sh` it is the same prefix comparison already used for the kit check, on paths resolved with `realpath -m`.

## Risks / Trade-offs

- [`build.ps1` cannot run in the working session] → the change touches only its final message and reuses `Test-Inside`. The Windows run is listed under follow-up after closure.
- [A custom `--recipe-dir` inside a project or a wrapper state directory] → the scripts cannot know those. The README keeps saying to keep recipes outside them.
