# Design

## Context

See `proposal.md` for the motivation. The base is `main` at `cfd0578` with `VERSION` `1.1.0`.

Current state:

- The Windows host CA commands in `README.md` (lines 217-219) stop, change and start the default Podman machine instead of `hull`. The Windows and macOS recreation notes (lines 288-291 and 348-350) say that the mirror library is removed and tell operators to register both files again, although the `al2023` mirror profile stays on the host and the lost part is the locally built image.
- The README already installs the kit from verified releases, upgrades and rolls back through releases, and checks an installation with `--hull-toolchain verify`. Both build scripts already refuse a kit without `tests/` when they would register from it (`build.sh` line 282, `build.ps1` line 628), and host tests cover that refusal.

hull-core sources that this design follows:

- `openspec/specs/toolchain-releases/spec.md`: "Operators install kits from verified releases" (line 186) and "A kit outside a subdirectory stops with relocation guidance" (line 227).
- `openspec/specs/toolchain-kit-windows-recipes/spec.md`: "Windows recipes are published read-only" (line 9).
- `docs/toolchains.md` line 24 and "Local images on macOS and Windows" (line 107): saved recipes, `restore`, and local images that must be rebuilt.
- `docs/windows.md` lines 33, 35, 151 and 166, and `docs/macos.md` lines 39 and 41: host locations of mirror profiles and recipe snapshots, and host CA trust in setup.

Check environment:

- Session: Linux `aarch64` (Debian 12 runtime image), Python 3.11.2, OpenSpec 2.4.1, a rootless Podman service without network for the test containers.
- Host unit tests: every file that `.github/scripts/package_kit.py --unit-tests` lists, each with `python3 -B -m unittest discover -v -s <dir> -p <file>`, with `TMPDIR`, `HULL_TEST_TMPDIR` and `AL2023_TOOLCHAIN_TEST_TMPDIR` on one private `0700` directory on the workspace disk and `HULL_REFERENCE_DIR` set to the absolute path of `<workspace>/hull-core`. The directory holds no leftover entry afterwards.
- PowerShell tests: `pwsh -NoProfile -NonInteractive -File tests/build_ps1_tests.ps1` in `localhost/powershell:1.1.0` (PowerShell 7.6.11), offline, as a non-root user, with the kit mounted read-only and `HOME`, `TMPDIR`, `AL2023_TOOLCHAIN_TEST_TMPDIR` and `HULL_TEST_TMPDIR` on a private tmpfs.
- PSScriptAnalyzer 1.25.0: `HULL_POWERSHELL_IMAGE=localhost/powershell:1.1.0 bash <workspace>/hull-core/tools/powershell.sh <kit>`.
- Markdown check: every relative link and anchor resolves, and every GFM table row has as many cells as its header (GFM splits cells at every unescaped `|`, also inside code spans).
- Unavailable here: the ShellCheck image, markdownlint, live image builds and Hull session smoke tests, Windows PowerShell 5.1, the Windows read-only attribute and a Podman Machine recreation.

## Goals / Non-Goals

**Goals:**

- Every operator-facing wrapper list and Windows Podman Machine command of this kit matches hull-core, with a host test that fails when it drifts.
- The spec states the release, relocation, read-only and README behavior that hull-core expects of every kit, without `hull-ref-1+`.

**Non-Goals:**

- No new release: `VERSION` stays `1.1.0` and released `CHANGELOG.md` sections stay as they are.
- No change to the image, recipes, pinned inputs, packaging, release workflow or `.github/` reference copies.
- No new Windows-only test infrastructure.

## Decisions

### D1. One wrapper list per script, checked in the printed hint

`build.sh` keeps `WRAPPERS` (line 43) and `build.ps1` keeps `$Wrappers` (line 66), now `hull-core, hull-amber, hull-cobalt, hull-jade, hull-opal, hull-quartz or hull-slate`. `build.sh` prints the toolchain hint at line 397 and the mirror-only hint at line 403; `build.ps1` prints them at lines 711 and 719. A full build prints the mirror commands under "Optionally register and verify", without a wrapper list. Each test suite holds its own copy of the list and asserts it in the printed text, so a script that drifts fails its own suite.

Alternatives: a shared wrapper file would add a new packaged input to the release archive and to the archive file count that `package_kit.py` checks; reading the list from `README.md` in the tests would let the README and both scripts drift together.

### D2. Failing tests first

Every group adds its assertions before the edit and runs them on the unedited code, then makes the edit and runs them again. S2 shows that every new assertion fails on `main`; S3 shows that it passes with the edits, while the known session failures stay the same set.

### D3. Host CA trust: setup first, then commands that name `hull`

hull-core `docs/windows.md` line 151 makes host CA trust a choice of `--hull-install` / `--hull-setup`: with Podman 6.0+ it configures `--import-native-ca` on `hull` before starting it and stores the choice in `machine.json`. The README keeps that as the first route and names `hull` in the manual `stop`, `set` and `start` commands, which are run while no sandbox session is running because stopping `hull` ends every session.

Alternative: drop the manual commands. Rejected: operators who declined host CA trust at setup, or who need it only for a build, still need a route that does not rerun setup.

### D4. Recreation: rebuild the image, keep the mirror profile

hull-core `docs/toolchains.md` (line 24, and "Local images on macOS and Windows" at line 107) says that `restore` cannot bring back a recipe whose image was built in the machine; `docs/windows.md` lines 33 and 166 and `docs/macos.md` line 39 put mirror profiles on the host. The README therefore tells operators to rerun `--hull-setup`, build again and run the printed `--hull-toolchain add`, and says that the `al2023` mirror profile survives and is not added again.

Alternative: point operators to `--hull-toolchain restore`. Rejected: `restore` reports this recipe as unrestorable, because its image lived only in the machine.

### D5. Spec deltas follow hull-core and the README

The ADDED requirements ("Registration hint names every Hull wrapper", "Operators install the kit from verified releases", "A kit outside a subdirectory stops with relocation guidance", "Windows recipes are published read-only", "README describes Podman Machine recreation and the hull machine") restate hull-core's `toolchain-releases` requirements "Operators install kits from verified releases" (line 186) and "A kit outside a subdirectory stops with relocation guidance" (line 227), `toolchain-kit-windows-recipes` "Windows recipes are published read-only" (line 9) for this kit, plus the kit-specific README behavior. The MODIFIED requirements copy the main block with every scenario and change only:
- "Register and use the image offline" drops `hull-ref-1+` from the text and the macOS scenario, replaces "both smoke tests" with `--hull-toolchain verify` / `--hull-mirror verify`, and turns the macOS recreation item into the rebuild after recreation.

Operator requirements check an installation with `--hull-toolchain verify` and `--hull-mirror verify`; smoke tests that need a clone stay in the maintainer section. Every requirement text stays at or under 500 characters, which `openspec validate --strict` checks.

### D6. Read-only Windows recipes: specify what the code already does

`build.ps1` publishes the recipe through `Write-RecipeReadOnly` and `Restore-RecipeReadOnly` (lines 465 and 477) on Windows only. The added requirement takes hull-core's four scenarios unchanged. No Linux test can observe the Windows attribute, and hull-core `docs/validation.md` line 10372 ("Read-only Windows recipes in the toolchain kits") records the Windows evidence. This change adds no read-only test case; the validation record lists the Windows run as unavailable.

### D7. Validation record

A new section of `docs/validation.md` follows the layout of the earlier records: environment, changes, a verification table, unavailable checks and follow-up. It names the reference checkout as `<workspace>/hull-core`, gives no workstation path and names no AI model, and records each unavailable check with its reason.

## Spikes

The spike cloned the kit at `cfd0578` three times into a private scratch directory: base, red (test edits only) and spike (all edits). Each tree ran the checks of "Check environment"; a separate run checked each report against its log.

S1-S3. Host tests on the three trees:

| Check | Base `main` | Red (tests only) | Spike (all edits) |
| --- | --- | --- | --- |
| `tests/test_build_sh.py` | 33 run: 4 failures, 3 errors (the known `aarch64` cases) | 34 run: 14 failures, 3 errors: the 7 known cases, the two hint assertions and 8 failures of the new README test | 34 run: 4 failures, 3 errors: the same 7 known cases |
| `test_machine_lease.py`, `test_reference_copy.py`, `test_release.py` | 20, 2 and 2: OK | 20, 2 and 2: OK | 20, 2 and 2: OK |
| `tests/build_ps1_tests.ps1` | 16 passed, 3 failed (the known `aarch64` cases) | 14 passed, 5 failed: the 3 known cases and the two hint assertions | 16 passed, 3 failed: the same 3 known cases |

Known session failures on `main`: `test_build_sh.py` errors in `test_custom_mirror_name_default_preserves_al2023_cdn_layout_and_artifact_bases`, `test_full_build_writes_recipe_and_mirror_in_0700_dir_with_separate_hints` and `test_mirror_only_installs_mirror_without_podman`, and fails in `test_aarch64_mirror_only_and_architecture_validation`, `test_atomic_reinstall_replaces_both_files`, `test_xdg_config_home_and_special_chars_quoting` and `SandboxCrossValidationTests.test_installed_files_pass_sandbox_container_validation_and_split_cdn_routing`; `build_ps1_tests.ps1` fails in 'Custom -RecipeDir with spaces and apostrophe quotes properly', 'Atomic reinstall replaces stale mirror file cleanly' and 'Custom -MirrorName, -MirrorDefault, and -NoRegisterHint preserve al2023-cdn layout and artifact_bases'. These cases omit `--arch` or `-Arch` and expect `x86_64` files, as the earlier records of this kit note.

S4. On the spike: `bash -n build.sh` passes; `package_kit.py --check-version`, `--check-tag v1.1.0`, `--extract-notes 1.1.0` and `--tag v1.1.0 --output-dir <scratch>` pass, and `sha256sum -c` accepts both archives (11 files); `git diff --check main` passes; the changed files have no CRLF and no BOM; PSScriptAnalyzer reports 0 findings; the Markdown check (relative links, anchors, GFM cell counts) reports no error in `README.md`, `CHANGELOG.md`, `AGENTS.md` and `docs/validation.md`; `legacy-names.py` reports nothing; `update-check.py inventory --repo al2023-systemd-toolchain` on the spike workspace reports no gap and no copy that differs.

S5. The full-build hint lists no wrappers for the mirror ("Optionally register and verify ..."), so the mirror hint with the list is checked in the mirror-only cases: a first spike that asserted it after a full build failed in both suites and was moved.

S6. The spec deltas of this change pass `openspec validate align-image-and-openspec-kits-scripts-docs-and-specs --strict` and `openspec validate --all --strict`; archiving a copy of `openspec/` with `openspec archive align-image-and-openspec-kits-scripts-docs-and-specs --yes` and validating it again reports 0 errors and 0 warnings.

## Risks / Trade-offs

- [The session is `aarch64`, and known failures can hide a regression in the same cases] → Compare failing test names with the S1 list; any new name is a regression. Hosted CI on `x86_64` stays the reference.
- [Windows-only behavior (read-only attribute, PowerShell 5.1, Podman Machine recreation) cannot run here] → The validation record lists it as unavailable; the README text follows hull-core's documented behavior.
- [A manual `podman machine set hull --import-native-ca` is not stored in `machine.json`, so a later `--hull-setup` applies its own stored choice] → The README offers setup first; the manual route is for a session-free one-off import.
- [The full-build hint assertions sit in macOS-fixture tests rather than the Linux full-build test] → The Linux full-build tests fail on `aarch64` for other reasons; the macOS fixture runs the same printing code path of `build.sh`.

## Migration Plan

Nothing to migrate. The next patch release carries the corrected text; operators who registered `1.1.0` need no action. Rollback is a revert of the merge commit.

## Open Questions

- A Windows-only PowerShell case for the read-only attribute, like the one in `openspec-toolchain`, would give the operator's Windows run a direct check. It can be added later without changing this plan.

## Appendix: spike text

The spike edits of the documentation, as `git diff -U1 main`. The tests in `tasks.md` check this text; the implementation may reword it only together with those tests.

````diff
--- a/CHANGELOG.md
+++ b/CHANGELOG.md
@@ -9,2 +9,13 @@ and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0

+### Fixed
+
+- The registration hints of `build.sh` and `build.ps1` name every Hull
+  wrapper, `hull-opal` included, in the order of `README.md`.
+- `README.md` says that recreating the Windows or macOS Podman Machine
+  removes the locally built image, which `--hull-toolchain restore` cannot
+  bring back: build again and add the printed recipe. The `al2023` mirror
+  profile stays on the host and is not added again.
+- The Windows host CA commands in `README.md` name the dedicated `hull`
+  Podman Machine.
+
 ## [1.1.0] - 2026-12-21
--- a/README.md
+++ b/README.md
@@ -212,9 +212,11 @@ Prerequisites:

-On a network that re-signs TLS, import Windows root certificates into the
-Podman Machine once while it is stopped:
+On a network that re-signs TLS, enable host CA trust in `--hull-install` /
+`--hull-setup`, which imports the Windows root certificates into the `hull`
+machine with Podman 6.0+, or import them once by hand while no sandbox session
+is running:

 ```powershell
-podman machine stop
-podman machine set --import-native-ca
-podman machine start
+podman machine stop hull
+podman machine set hull --import-native-ca
+podman machine start hull
 ```
@@ -286,6 +288,11 @@ Listing, verifying, upgrading, and removing work the same way from PowerShell
 (`--hull-toolchain list`, `verify al2023-systemd`, `remove al2023-systemd`,
-and `--hull-mirror list`, `verify al2023`, `remove al2023`). If you
-recreate the Podman Machine, its images and toolchain/mirror libraries are
-removed: rerun `--hull-setup`, then `.\build.ps1` and register both files
-again.
+and `--hull-mirror list`, `verify al2023`, `remove al2023`).
+
+If you recreate the Podman Machine, the locally built image and the toolchain
+library inside it are removed, and `--hull-toolchain restore` cannot bring back
+a toolchain whose image was built in the machine. Rerun `--hull-setup`, then
+`.\build.ps1`, and run the printed `--hull-toolchain add` command. Your
+`al2023` mirror profile stays on the host in
+`%USERPROFILE%\.config\hull\shared\mirrors\` and survives the recreation: you
+do not add it again.

@@ -347,5 +354,8 @@ configured sandbox wrapper (`hull-core`, `hull-amber`,

-If you recreate the Podman Machine, its images and toolchain/mirror libraries
-are removed: rerun `--hull-install` / `--hull-setup`, then rerun
-`./build.sh` and register `al2023-systemd` and (optionally) `al2023` again.
+If you recreate the Podman Machine, the locally built image and the toolchain
+library inside it are removed, and `--hull-toolchain restore` cannot bring back
+a toolchain whose image was built in the machine. Rerun `--hull-setup`, then
+`./build.sh`, and run the printed `--hull-toolchain add` command. Your `al2023`
+mirror profile stays on the Mac in `~/.config/hull/shared/mirrors/` and
+survives the recreation: you do not add it again.

````
