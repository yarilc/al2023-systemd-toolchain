# Tasks

## 1. macOS lease helper

- [x] 1.1 Add `tools/machine_lease.py`: standard library only, Python 3.9 syntax, with the join, run, leave, signal and exit-status behavior of design D2 and the `--machine <name> -- <command...>` interface. Messages are prefixed `build.sh:`. Verify that `python3 -I tools/machine_lease.py --help` exits 0.
- [x] 1.2 Add `tests/test_machine_lease.py` with a stateful fake `podman` on `PATH` and a private `HOME` under `AL2023_TOOLCHAIN_TEST_TMPDIR`, covering the cases of design D6. Verify that `python3 -m unittest tests.test_machine_lease -v` passes.
- [x] 1.3 Add the cross-validation to `tests/test_machine_lease.py`. With `HULL_REFERENCE_DIR` (or the sibling `../hull-core`), import `launcher/macos/machine.py` and check its `lock_root`, its `has_other_live_sessions` during a helper run, and that the helper does not stop the machine while a `machine_session` of `hull-core` is open; skip without a checkout. Verify that the cases pass with `HULL_REFERENCE_DIR=../hull-core`.
- [x] 1.4 Add `tools` to `.containerignore` next to `tests`, and verify that the file lists `tools`, `tests`, `openspec`, `build.sh` and `build.ps1`.

## 2. macOS build through the lease

- [x] 2.1 In `build.sh`:
  - default the macOS machine to `${HULL_CORE_MACOS_MACHINE:-hull}`, and update the usage comment;
  - replace the inline `podman machine inspect` stage with the helper around `podman machine ssh`, so a stopped `hull` is started and stopped;
  - keep the recipe check and the mirror write after a successful run;
  - make `--mirror-only` call no `podman` command.

  Verify with `bash -n build.sh`.
- [x] 2.2 Update `tests/test_build_sh.py` for the macOS flow:
  - the default `hull`;
  - `HULL_CORE_MACOS_MACHINE=dev`, with `--machine` taking precedence;
  - a stopped machine started and then stopped;
  - another running machine refused before `ssh`;
  - `--mirror-only` without `podman` calls.

  Verify that `python3 -m unittest tests.test_build_sh -v` shows no new failures compared with `main` on the same host.

## 3. Windows build through the lease

- [x] 3.1 In `build.ps1`:
  - default `-Machine` to `$env:HULL_CORE_WINDOWS_MACHINE` or `hull`, validating the name pattern, and update the help text;
  - add `Enter-HullMachineLease` and `Exit-HullMachineLease`, plus a `podman.exe` probe with standard input closed and the three connection variables removed, as in design D3;
  - run the existing `machine ssh` build inside `try`/`finally`;
  - replace the "is stopped; start it" refusal with the lease.

  Verify that the script parses with Windows PowerShell 5.1 syntax only: no ternary, no null-coalescing and no pipeline-chain operators, checked with `grep`.
- [x] 3.2 Add to `tests/build_ps1_tests.ps1` a fake `podman.exe` backed by a state file, with the cases of design D6. Run `pwsh -NoProfile -File tests/build_ps1_tests.ps1` when PowerShell is available; otherwise record it in the verification record as unavailable in the session.

## 4. README

- [x] 4.1 Update the README:
  - **macOS and Windows sections:** prerequisites (the `hull` machine from a wrapper's setup; `podman-machine-default` stopped), and that the build starts and stops `hull` like a wrapper session, with an open session sharing it;
  - **Options:** the `--machine`/`-Machine` defaults and the `HULL_CORE_MACOS_MACHINE`/`HULL_CORE_WINDOWS_MACHINE` variables;
  - **Flow:** the two starts of build and registration, and an interrupted build;
  - **Migration:** rebuilding an image that was built in another machine (design, Migration Plan);
  - **Rename residue:** the duplicated `hull-ref-1+` texts reduced to one requirement.

  Update the README expectations in `tests/test_build_sh.py`, and verify that `grep -n "podman-machine-default" README.md` shows only the "stop it" guidance.

## 5. Verification

- [x] 5.1 Run the following in the session, with private workspace scratch and npm absent from `PATH`, and compare each with `main` on the same host:
  - `AL2023_TOOLCHAIN_TEST_TMPDIR=<private dir> HULL_REFERENCE_DIR=../hull-core python3 -m unittest discover -s tests -v`;
  - `python3 -m py_compile tools/machine_lease.py` under Python 3.9 in the Rocky Linux 9 image;
  - `bash -n build.sh`;
  - `python3 -I ../hull-core/tools/legacy-names.py .`;
  - `openspec validate use-hull-machine-lease --strict`;
  - `git diff --check`.

  Record the results in a "Verification record" section of this change's `design.md`, including the checks that were unavailable in the session (PowerShell, ShellCheck) with their reasons.

## Follow-up after closure

- On Windows, with `podman-machine-default` stopped and `hull` stopped:
  1. Run `.\build.ps1`: it starts `hull`, builds and stops it.
  2. Run the printed `--hull-toolchain add` with any `hull-*` wrapper.
  3. In a session with `al2023` active, run `bash tests/smoke-dnf-mirror.sh` and `bash tests/smoke-systemd.sh`.
- On Windows, `tests/build_ps1_tests.ps1` with Windows PowerShell 5.1 and PowerShell 7.
- On Apple Silicon macOS, the same build, registration and smoke flow with `./build.sh`, including a build while a wrapper session is open.

## Workflow follow-up

- Apply after `hull-core`'s `document-machine-lease-contract`, whose guides the README links.
- Archive the change after review, then commit and merge.
