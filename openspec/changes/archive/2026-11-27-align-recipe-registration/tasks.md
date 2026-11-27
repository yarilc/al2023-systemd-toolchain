# Tasks

The commands below use a new scratch directory `S=/mnt/d/Workspace/sandboxes/.scratch/al2023-recipe`, a copy of the kit inside `S`, and a fake `podman` in `$S/bin`. The fake answers `info` with `true`, accepts `build`, and prints a 64-hex ID for `image inspect`. They read `sandbox-container/setup/toolchains.py` from the sibling checkout without changing it.

## 1. Linux and WSL: build.sh hint

- [x] 1.1 In `build.sh`, compute the registration directory before building (D1), and replace the `cd ~ && …` hint with the D2 form plus the explanatory line. Verify with `bash -n build.sh`, then, with `HOME=$S/home`, `PATH=$S/bin:$PATH` and `--ca-bundle` on a dummy file:
  - from a kit copy at `$S/home/kits/al2023-systemd-toolchain`, the output contains `cd <kit> && sandbox-container --container-toolchain add <recipe>`;
  - from a copy at `$S/home/al2023-systemd-toolchain`, the output enters `<kit>/tests`;
  - the recipe is at `$S/home/.config/al2023-systemd-toolchain/al2023-systemd-1.0.0.json`;
  - `--no-register-hint` prints no `add`.
- [x] 1.2 Update the README's `### Linux and WSL` registration step: run the printed command, without `cd ~`, with one sentence on why. Verify with `grep -n 'cd ~' README.md` (no match) and by checking that the example's paths match `build.sh`.

## 2. Windows: build.ps1 hint

- [x] 2.1 In `build.ps1`, compute the registration directory with `Test-Inside` (D1) before running the machine build. Replace `Set-Location $env:USERPROFILE` with the D2 lines. `pwsh` is not available in the working session. Verify statically instead:
  - the hint lines match the spec's form;
  - apostrophes are doubled in both paths;
  - the D1 rule reads the same as in `build.sh`;
  - no machine path is printed.
- [x] 2.2 Update the README's `### Windows (Podman Machine)` registration step to the printed lines, without `Set-Location $env:USERPROFILE`. Verify with `grep -n 'USERPROFILE' README.md` (no match).

## 3. Integration check against the wrappers' location rule

- [x] 3.1 For both runs of 1.1, check the printed command against the wrappers' location rule. Verify with a `python3 -I` snippet that loads the sibling `sandbox-container/setup/toolchains.py`:
  - parse the printed directory and recipe;
  - call `check_recipe_location` from that directory with `saved_worktree_scope` patched to `False` and then `True`: every call is accepted;
  - call it from `$S/home`: it refuses the recipe, which is the old form;
  - `validate_recipe` accepts the written recipe.
- [x] 3.2 Record the results, the commands, and what could not run in the session in this file, under a note after the tasks: `build.ps1`, PSScriptAnalyzer, `shellcheck`, a real build and `add`. Then remove `$S`. Verify that `openspec validate align-recipe-registration --strict` passes and `git status` shows only the intended files.

## Verification record

Recorded on 2026-11-27, in the claude-container session started from Windows (Podman machine, WSL2 backend), with `S=/mnt/d/Workspace/sandboxes/.scratch/al2023-recipe`, a fake `podman` in `$S/bin` (`info` prints `true`, `build` exits 0, `image` prints `sha256:` and 64 hex digits) and `--ca-bundle $S/ca.pem`.

**1.1, `build.sh`.** `bash -n build.sh` passed. With `env -i PATH="$S/bin:$PATH" HOME="$S/home"`:
- **kit at `$S/home/kits/al2023-systemd-toolchain`:** the script printed `cd <kit> && sandbox-container --container-toolchain add <recipe>`;
- **kit at `$S/home/al2023-systemd-toolchain`:** it printed `cd <kit>/tests && …`;
- the recipe was `$S/home/.config/al2023-systemd-toolchain/al2023-systemd-1.0.0.json`, with the fake image ID;
- `--no-register-hint` printed no `add`.

**3.1, location check.** `$S/check/location_check.py` ran `build.sh`, parsed the printed line with `shlex`, and loaded `sandbox-container/setup/toolchains.py` from the sibling checkout. In both layouts:
- `check_recipe_location` accepted the recipe from the printed directory, with the worktree scope `False` and `True`;
- from `$S/home`, the old README form, it refused the recipe;
- `validate_recipe` accepted the written recipe.

**1.2 and 2.2, README.** `grep -n 'cd ~' README.md` and `grep -n 'USERPROFILE' README.md` find nothing.

**2.1, `build.ps1`.** Checked statically:
- `$recipe` and the registration directory are computed before the machine checks, with `Test-Inside`, by the same rule as `build.sh`;
- exactly one printed line contains `--container-toolchain add`;
- both paths have apostrophes doubled, and no machine path is printed;
- the file is still ASCII.

**Not run in the session:**
- `build.ps1`: no `pwsh`, and the engine has no PowerShell image;
- PSScriptAnalyzer and `shellcheck`: not installed;
- a real build: no network;
- a real `--container-toolchain add`: it runs on the host.

These are listed under the follow-up below.

**Found, outside this change.** `build.sh` and `tests/smoke-systemd.sh` are stored in git as `100644`, so `./build.sh` in the README fails with "Permission denied" on a Linux clone. Reported to the user, not fixed here.

## Follow-up after closure

- On Windows, in Windows PowerShell 5.1 and in PowerShell 7, run `.\build.ps1` and the two printed lines, from a kit in `C:\Kits\` and from one in `C:\Users\<me>\`. Check that `add` accepts the recipe both times.
- Run PSScriptAnalyzer at warning level on `build.ps1`, and `shellcheck build.sh`, on a host that has them.
- On a native Linux host or a standalone WSL2 distribution, run `./build.sh` and the printed command, then the session smoke test in `README.md`.
- A defect found there opens a new change.
