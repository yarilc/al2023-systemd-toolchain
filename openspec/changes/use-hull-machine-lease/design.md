# Design

## Context

See proposal.md for the motivation.

**Today's macOS flow in `build.sh`:**
1. Inspect the machine (`--machine`, then `HULL_CORE_MACOS_MACHINE`, then `podman-machine-default`).
2. Refuse it unless it is running and rootless.
3. Run the guest `build.sh` through `podman machine ssh`.
4. Check the rewritten recipe and write the mirror profile.

**Today's Windows flow in `build.ps1`:** the same, with `-Machine` (default `podman-machine-default`) and `podman.exe`. It checks only the state; the guest `build.sh` refuses a rootful engine.

**The lease the kit must join:** `hull-core` change `document-machine-lease-contract`, design D2. Each wrapper:
1. Serializes transitions on `lifecycle.lock` in a per-machine lease directory.
2. Refuses another running or starting machine and a missing machine.
3. Holds its own session lock in `sessions/` while it uses the machine.
4. Starts the machine when it is stopped.
5. On exit, stops the machine when no session lock is live.
6. Runs `podman machine` commands with standard input closed and without `CONTAINER_HOST`, `CONTAINER_CONNECTION` and `DOCKER_HOST`.

**Platform layouts:**
- macOS: `~/.local/state/hull/machines/<machine>/`, held with `flock`.
- Windows: `%LOCALAPPDATA%\hull\machines\<machine>\`, held with `FileStream` and `FileShare.None`; session files are also `DeleteOnClose`.

**Testing baseline:** the kit's Python tests run on Linux, where `uname` is faked to `Darwin` for the macOS flow. With `HULL_REFERENCE_DIR`, they cross-validate against a `hull-core` checkout. `tests/build_ps1_tests.ps1` has no fake `podman.exe` yet. On an aarch64 session host the suite already has failures that are unrelated to this change (the 2026-12-05 record): HTTP 403 from the mirror stub, and the build cases that expect the `x86_64` profile.

## Goals / Non-Goals

**Goals:**
- The build on macOS and Windows reaches the engine where the wrappers look for local images.
- The build behaves like a wrapper session toward the `hull` machine:
  - it never stops the machine under a session;
  - it is never stopped by a session's exit;
  - it leaves the machine stopped when nothing uses it.

**Non-Goals:**
- No registration from the kit: it still only prints the wrapper commands.
- No change to the Linux and standalone WSL2 build, nor to `--mirror-only`.
- No copy of an image already built in another machine. The operator builds again.

## Decisions

### D1. Machine selection

**macOS:** `--machine`, then `HULL_CORE_MACOS_MACHINE`, then `hull`.

**Windows:** `-Machine`, then `HULL_CORE_WINDOWS_MACHINE`, then `hull`. The variable is new in `build.ps1`, for symmetry with `build.sh`.

**Validation:** names match the wrappers' pattern `^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$` on both platforms.

**Why the `HULL_CORE_` variables:** all wrappers share one machine per name, and the kit already prints `hull-core` commands. Reading every wrapper's `<P>_MACOS_MACHINE` would make the selection depend on the order of the variables. An operator who renamed the machine for one wrapper only passes `--machine`/`-Machine`.

### D2. macOS lease in `tools/machine_lease.py`

The helper uses only the standard library, runs on Python 3.9 or later (the Command Line Tools Python on macOS), and is called as `python3 -I "$kit/tools/machine_lease.py" --machine <name> -- podman machine ssh <name> <guest command>`.

**Join**, in one process:
1. Create the lease directory and `sessions/` with mode `0700`. Refuse a symlink, a directory not owned by the user or open to group and others, and an ancestor that is group- or world-writable or owned by another user than the caller or root. These are the wrappers' checks.
2. Open `lifecycle.lock` as a private regular file and take an exclusive blocking `flock`.
3. Read `podman machine list --format json`, stripping a trailing `*` from names. Refuse another entry whose `Running` or `Starting` is true, and refuse a missing machine.
4. Read `podman machine inspect <name>`. Refuse `Rootful` other than `false`.
5. Create `sessions/<pid>-<uuid4 hex>.lock` (`O_CREAT|O_EXCL|O_CLOEXEC`, `0600`) and lock it with `LOCK_EX|LOCK_NB`.
6. Run `podman machine start <name>` when the machine is not running. Accept "already running".
7. Release the lifecycle lock.

**Run:** start the command with standard input from `/dev/null` and inherited output, and wait for it.

**Leave**, always:
1. Take the lifecycle lock.
2. Remove and unlock the own session file.
3. Probe the other files in `sessions/`. A file that `flock` can lock is stale and is removed; a file that cannot be locked is live.
4. Run `podman machine stop <name>` when none is live. Accept "already stopped" and "not running"; any other failure is a warning.
5. Release the lifecycle lock.

**Exit status:** the command's status. Join refusals exit with 1 before any start.

**Signals:**
- `SIGINT` reaches the whole foreground group: the build stops, and the helper leaves in its `finally`.
- `SIGTERM` and `SIGHUP` sent only to the helper are forwarded to the command; the helper waits for it, then leaves.

All `podman` calls run with standard input closed and without `CONTAINER_HOST`, `CONTAINER_CONNECTION` and `DOCKER_HOST`.

**Alternatives considered:**
- An inline heredoc stage in `build.sh`: it cannot be imported by the tests or by the cross-validation.
- A `flock` held by `bash` on an inherited descriptor: macOS has no `flock(1)`, and holding a lock through a descriptor that bash inherits is easy to break silently.

`build.sh` keeps the input validation, the recipe check and the mirror write. It drops its own `podman machine inspect` step, which the helper replaces. `.containerignore` gains `tools` so the helper stays out of the image build context.

### D3. Windows lease inside `build.ps1`

`build.ps1` defines `Enter-HullMachineLease` and `Exit-HullMachineLease`, which mirror the shim's `Enter-MachineSession` and `Exit-MachineSession`:

- **Paths:** the lease folder is `%LOCALAPPDATA%\hull\machines\<machine>\sessions`, created with `CreateDirectory`. A missing `LOCALAPPDATA` is an error. The script refuses a reparse point on the path and, on Windows, a folder owned by another account than the user or Administrators.
- **Lifecycle lock:** `FileStream` with `OpenOrCreate`, `ReadWrite` and `FileShare.None`, tried 100 times 100 ms apart.
- **`podman.exe` probes:** run through `System.Diagnostics.Process` with standard input closed and output captured, after removing `CONTAINER_HOST`, `CONTAINER_CONNECTION` and `DOCKER_HOST`. They are `machine list --format json`, `machine inspect`, `machine start` and `machine stop`.
- **Session lock:** `CreateNew`, `ReadWrite`, `FileShare.None`, buffer 1, `DeleteOnClose`.
- **Run:** the existing `podman.exe machine ssh` build runs inside `try { } finally { Exit-HullMachineLease }`. PowerShell runs `finally` on Ctrl+C. When the console window is closed, Windows releases the handle and deletes the file.

The code stays within Windows PowerShell 5.1 syntax.

**Alternative considered:** a separate `.ps1` helper. Rejected: `build.ps1` is a single self-contained script today, which operators run directly and the tests run as a child process.

### D4. Stop when no lease is live, whoever started the machine

Both wrappers stop the machine when the last lease leaves, even when the operator started it by hand. The kit does the same, so that `hull` is off whenever nothing uses it.

### D5. Two starts per installation

The operator's flow is `build`, which starts and stops `hull`, then the printed `--hull-toolchain add`, which starts and stops it again.

**Alternative considered:** run the registration inside the build's lease. Rejected: the kit never changes the wrappers' libraries and leaves the choice of wrapper to the operator.

### D6. Tests

- **`tests/test_machine_lease.py`** (new). It imports the helper and runs it with a stateful fake `podman` on `PATH` and a private temporary `HOME`, using real `flock`. Cases:
  - stopped machine: started, then stopped;
  - foreign lease held by a child process: no stop;
  - stale lease file: removed, then stop;
  - another running or starting machine (including a `*` name): refused;
  - missing or rootful machine: refused;
  - failing command: leave and status kept;
  - `SIGTERM`: forwarded, then leave;
  - stop failure: warning only;
  - unsafe directory modes: refused.
- **Cross-validation** with `HULL_REFERENCE_DIR`, skipped without a checkout. It imports `hull-core`'s `launcher/macos/machine.py` and checks that:
  - its `lock_root(home, name)` is the helper's directory;
  - its `has_other_live_sessions` reports the helper's lease as live while the command runs;
  - the helper does not stop the machine while a `machine_session` of `hull-core` is open.
- **`tests/test_build_sh.py`:**
  - the macOS case covers the default `hull`, the `HULL_CORE_MACOS_MACHINE` and `--machine` precedence, and the start and stop of a stopped machine;
  - `--mirror-only` makes no `podman` call;
  - the README expectations change: one `hull-ref-1+`, the `hull` machine, and no `podman-machine-default` default.
- **`tests/build_ps1_tests.ps1`:** a fake `podman.exe` on `PATH` records its calls and answers `machine list`, `inspect`, `start`, `stop` and `ssh` from a state file. Cases:
  - stopped machine: started and stopped;
  - foreign session file held open: no stop;
  - another machine running: refused;
  - missing or rootful machine: refused;
  - `-Machine` versus `HULL_CORE_WINDOWS_MACHINE`;
  - failed ssh: leave;
  - `-MirrorOnly`: no call.

## Risks / Trade-offs

- **[Risk]** The kit copies the protocol, and `hull-core` could change the layout. → **Mitigation:** hull-core's requirements make the layout a contract, and the cross-validation fails against a changed reference checkout.
- **[Risk]** A build interrupted by closing the terminal or console leaves `hull` running. → **Mitigation:** the lock is released by the operating system, and the next wrapper or build to leave stops the machine. The README says so.
- **[Risk]** A wrapper launch waits while the helper starts the machine under the lifecycle lock. → **Mitigation:** the wrappers do the same, and the helper holds the lock only for the transition, never during the build.
- **[Trade-off]** The Windows lease and the PowerShell tests cannot run in a Linux session without PowerShell. They are verified on the operator's Windows host after closure.

## Migration Plan

Operators who built the image in `podman-machine-default`:
1. Stop that machine.
2. Run the build again; it now uses `hull`.
3. Run the printed `--hull-toolchain add`.

The old image can then be removed from `podman-machine-default`, or that machine deleted when it has no other use. The mirror profile is unchanged and stays registered.

## Verification record

The checks ran on 2026-12-06 in a Claude Code session on Linux aarch64 `7.2.11-300.fc45.aarch64`, Python 3.11.2, npm absent from `PATH` and private workspace scratch storage. Independent Haiku subagents ran the suites and the Python 3.9 check, and each report was checked against its log.

| Check | Result |
| --- | --- |
| `python3 -m unittest discover -s tests -v` with `AL2023_TOOLCHAIN_TEST_TMPDIR` and `HULL_REFERENCE_DIR=../hull-core`, branch `da8e21a` | 50 tests: 6 failures and 3 errors. |
| Same suite on `main` (`c40200b`, exported) | 27 tests: the same 6 failures and 3 errors. These are the failures of the 2026-12-05 record: the build and mirror-only cases expect the `x86_64` profile on this aarch64 host, and the mirror smoke cases get HTTP 403 from the local mirror stub. The 23 new tests all pass, among them the 20 of `tests/test_machine_lease.py`, including the 4 cross-validation cases against `hull-core`'s `launcher/macos/machine.py`, and the 4 macOS cases of `tests/test_build_sh.py`. |
| `python3 -m py_compile` of `tools/machine_lease.py` under Python 3.9.25, Rocky Linux 9 image `21dfb2320b56` (`rockylinux@sha256:6e04b867…`), and `--help` there | Passed. The file is identical to docgen-toolchain's copy (SHA-256 `7d79a13bfd42c0d55ff3f54323ee5274a436f3a560b482e2570ea41abf241da1`). |
| `bash -n build.sh` | Passed. |
| `pwsh -NoProfile -File tests/build_ps1_tests.ps1` | Unavailable in the session: no PowerShell, and the pinned PowerShell image of `hull-core` cannot be built (the PowerShell Gallery answered HTTP 502). The Windows lease and its 8 new cases run on the operator's hosts after closure. |
| ShellCheck | Unavailable in the session: no `shellcheck` binary or image. |
| `python3 -I ../hull-core/tools/legacy-names.py .`, `openspec validate use-hull-machine-lease --strict`, `git diff --check main` | Passed. |
