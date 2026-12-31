# Design

## Context

See `proposal.md` for the motivation. This change is one of three of the same name, in `al2023-systemd-toolchain`, `docgen-toolchain` and `powershell-toolchain`, which together carry out one unit. Every finding was checked against `main` at `7287aca`. The line numbers below are those of that commit; the implementer finds each passage by its text.

| Finding | Evidence |
| --- | --- |
| Shared lease helper | `tools/machine_lease.py` is byte-identical in the three kits (`cmp`). Its docstring, lines 7-9, says "which hull-core documents for host tools in docs/macos.md ("Machine lease for host tools")". Lines 20-22 name only `al2023-systemd-toolchain` and `docgen-toolchain`. The section lives in `hull`'s `docs/templates/macos.md.tmpl`, line 53, which renders as every product's `docs/macos.md` |
| Spec | `openspec/specs/al2023-systemd-toolchain/spec.md:153`: "as hull-core documents it for host tools" |
| Comments | `build.sh:196` names `hull-core/setup/common.py:trusted()`, which is now `hull`'s `setup/common.py:221`. `build.sh:452` and `build.ps1:148` name `hull-core docs/macos.md` and `docs/windows.md` |
| `--hull-install` on macOS | `README.md:307`. `--hull-install` exists only in `hull`'s Windows shim (`launcher/windows/core.ps1`); the macOS guide never names it |
| Podman Desktop | `README.md:82-83` and `199-200`. `hull`'s macOS guide recommends Homebrew `podman` over the desktop installer (`docs/templates/macos.md.tmpl:9-13`). The Windows guide needs `podman.exe` on `PATH` and WSL (`docs/templates/windows.md.tmpl:9`) |
| macOS CA advice | `README.md:316-318` asks to import the CA and to enable host CA trust in `--hull-setup`. Setup itself applies `--import-native-ca` when the operator opts in (`macos.md.tmpl:22`, `99`) |
| `--no-mirror` | `README.md:153` says `build.ps1` uses it. `build.sh:445` passes it to the guest build on macOS too |
| Windows test command | `README.md:532-535`: the Windows block uses `tests\build_ps1_tests.ps1` with `powershell` and `tests/build_ps1_tests.ps1` with `pwsh`. `README.md:539-540`: no blank line before `### Releasing` |
| Smoke version | `tests/smoke-dnf-mirror.sh:6`, `19` and `89` hardcode `1.1.0`. `tests/smoke.sh` of `powershell-toolchain` reads the kit's `VERSION` instead |
| Release status | `docs/validation.md:127-169`, "Release v1.1.0 candidate (2026-12-21)", ends awaiting push, smoke runs and tag. `hull`'s `docs/validation/archive/hull-core.md`, section "Kit release v1.1.0 (2026-12-21)", records the publication: candidate `fd1c25c8ff1e`, tagged commit `45bf3277d362`, CI run `50903428822`, release run `50904299416`, 11 files |
| Section order | "Kit pin refresh (2026-12-21)" comes before the later "Release v1.1.0 candidate (2026-12-21)", whose text names the pin refresh as the previous step |
| `kit-ref-9` | `f51f527` (merged in `7287aca`, 2026-12-30) adopted `kit-ref-9` and synced `AGENTS.md`. Neither `docs/validation.md` nor `CHANGELOG.md` records it, nor `kit-ref-7` (`78d722c`) and `kit-ref-8` (`7053ab8`). `hull`'s shared memory (`openspec/workspace-history/memory/status.md`) records the kits pushed at `kit-ref-9` |
| Inventory | `python3 -I ../hull/tools/update-check.py inventory` exits 0 with empty "Inventory gaps" and "Copies that differ". The kit version in `tests/smoke-dnf-mirror.sh` is no inventory input |

## Goals / Non-Goals

**Goals:**

- Keep `tools/machine_lease.py` byte-identical across the three kits, with a docstring that names `hull` and all three kits.
- Make the README, comments, spec and records match `hull` and the kit's own scripts.
- Keep every current check green: the host suites, the PowerShell tests, packaging, inventory, legacy names and the family block parity.

**Non-Goals:**

- Changing build behavior, the image, the mirror profiles or any pin.
- Bumping `VERSION`, or editing the `kit-ref-9` copies, `AGENTS.md` or `CLAUDE.md`.
- Renaming `HULL_CORE_MACOS_MACHINE`, `HULL_CORE_WINDOWS_MACHINE` or the `hull-core` wrapper: they are current names of the reference product.
- Rewriting the history in older records beyond closing their status lines.

## Decisions

### D1. One docstring for the shared helper

Lines 7-9 and 20-22 of `tools/machine_lease.py` become the following, in all three kits:

```text
it when the last session ends. A host tool that needs the machine outside a
session joins the same lease, which hull documents for host tools in the
"Machine lease for host tools" section of docs/templates/macos.md.tmpl, the
docs/macos.md of every product:
```

```text
library. The al2023-systemd-toolchain, docgen-toolchain and powershell-toolchain
kits carry the same file.
```

Every line stays under 120 characters, and the code is untouched, so the `docgen` ruff check and the lease tests see no difference. Alternative, rejected: link a GitHub URL. A URL in a docstring rots with branch names, whereas the template path is what the README already cites.

### D2. Comments name current files

- **`build.sh:196`:** "Mirror hull/setup/common.py:trusted() before building or writing files."
- **`build.sh:452`:** "(hull docs/templates/macos.md.tmpl, "Machine lease for host tools")".
- **`build.ps1:148`:** "(hull docs/templates/windows.md.tmpl, "Machine lease for host tools")".

### D3. README follows the hull platform guides

- **Lead of "Linux and WSL":** "On Apple Silicon macOS, where the sandbox runs in the `hull` Podman Machine of Homebrew `podman`, follow …". Then: "If you run the sandbox from Windows PowerShell, with `podman.exe` and its WSL-backed `hull` Podman Machine, follow …".
- **Lead of the Windows section:** "when the sandbox runs in the WSL-backed `hull` Podman Machine of `podman.exe`".
- **macOS prerequisites:** "that a hull wrapper's `--hull-setup` creates".
- **macOS CA advice:** "behind a TLS-intercepting proxy, enable host CA trust in `--hull-setup`, which imports the macOS CAs into `hull`, or pass `--ca-bundle` on a shared path".
- **`--no-mirror`:** "(used inside the Podman Machine by `build.ps1`, and by `build.sh` on macOS)".
- **Windows test block:**
  - both Windows commands use `tests\build_ps1_tests.ps1`;
  - the note on the machine lease cases names `pwsh -NoProfile -File tests/build_ps1_tests.ps1` on Linux or macOS;
  - a blank line precedes `### Releasing`.

`ReadmeTests` in `tests/test_build_sh.py` checks fixed strings such as `tests\\build_ps1_tests.ps1`, `--no-mirror` and `docs/templates/macos.md.tmpl`. Each one stays in the README.

### D4. The DNF mirror smoke test reads `VERSION`

`tests/smoke-dnf-mirror.sh` already finds the kit directory from its own path (`project_root`, line 55), for `mirrors/`. That lookup moves before the argument defaults at line 19. The script then reads `$project_root/VERSION` with whitespace removed, as `tests/smoke.sh` of `powershell-toolchain` does, and fails with a message naming `VERSION` when the file is missing or empty. It then uses the version in three places:

- the default image `localhost/al2023-systemd:<version>`;
- the recipe name in the missing-image refusal;
- the usage comment, which says `<VERSION>`.

A new test in the smoke test class of `tests/test_build_sh.py` copies the script and `mirrors/` into a temporary kit whose `VERSION` holds `9.9.9`. It expects the fake engine to see `image exists localhost/al2023-systemd:9.9.9`. A second test runs the copy without `VERSION` and expects the failure. The script still runs only from a clone, so the release payload does not change.

### D5. Records and changelog

The record and the changelog are the same in the three kits.

`docs/validation.md` runs newest first:

1. `## align-lease-kits-docs-and-specs (<date>)`: this change's environment, changes, verification, unavailable checks and follow-up.
2. `## kit-ref-9 adoption and hull rename (2026-12-30)`. It names the adoption commit and its merge, and the files it changed (from `git show --stat`). It notes that `kit-ref-7` and `kit-ref-8` came before it, that `hull`'s shared memory records the kits pushed at `kit-ref-9`, and that this repository holds no check results of that adoption.
3. `## align-image-and-openspec-kits-scripts-docs-and-specs (2026-12-27)`: unchanged, except that its follow-up says that the branch was merged, archived and pushed with `kit-ref-9`.
4. `## Release v1.1.0 (2026-12-21)`. This is the former candidate section, moved above the pin refresh. Its history stays, and a `### Publication` list gives the facts of the `hull` record. Its follow-up says that the operator smoke runs, the push and the tag are done.
5. `## Kit pin refresh (2026-12-21)`: its follow-up says that the refresh shipped in `v1.1.0`.

No document links to these headings, so the rename breaks no anchor.

`CHANGELOG.md` keeps `## [1.1.0]` as it is. Under `## [Unreleased]` it gets two kinds of bullets:

- `### Changed`: the shared release files moved from `kit-ref-6` to `kit-ref-9`, which follows the monorepo's rename from `hull-core` to `hull`.
- `### Fixed`: the bullets of this change.

### D6. Test environment

The host suites run with these settings:

- a new private `0700` directory under the workspace `.scratch/<topic>/`, as `TMPDIR`, `HULL_TEST_TMPDIR` and `AL2023_TOOLCHAIN_TEST_TMPDIR`;
- `HULL_REFERENCE_DIR` set to the absolute path of the sibling `hull` checkout.

On an `aarch64` host, seven `tests/test_build_sh.py` cases and three PowerShell cases fail for the host's default architecture, as the 2026-12-27 record lists. Hosted CI covers them on `x86_64`. A run passes when its failures are exactly those known cases.

## Risks / Trade-offs

- [The helper drifts between the kits] → The three changes use the text of D1. The last task of each runs `cmp` and `sha256sum` across the three copies.
- [A README edit drops a string that `ReadmeTests` needs] → Run `tests/test_build_sh.py` after the README edits, and compare its failures with the known `aarch64` list.
- [The VERSION lookup breaks the smoke test inside a session] → The script reads `VERSION` from the clone it runs from, which the README requires. The new tests cover a missing file.
- [The inventory reports a gap] → Run `update-check.py inventory` after the edits. It must exit 0 with empty gap and copy lists.
