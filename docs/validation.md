# Validation record

## align-lease-kits-docs-and-specs (2026-12-31)

Maintenance change on branch `align-lease-kits-docs-and-specs`: it aligns the shared machine lease helper, its comments, the README and the test environment of this kit with `hull`, after the rename from `hull-core`. The image, the recipe, the build scripts' behavior and `VERSION` (`1.1.0`) do not change.

### Environment

- Linux `aarch64`, Python 3.11.2, OpenSpec 2.4.1, rootless Podman without network for the test containers.
- Host unit tests ran in a fresh private `0700` directory under the workspace `.scratch/<topic>/`, with `TMPDIR`, `HULL_TEST_TMPDIR`, `AL2023_TOOLCHAIN_TEST_TMPDIR` and `HULL_REFERENCE_DIR=<workspace>/hull`.
- PowerShell tests ran offline in `localhost/powershell:1.1.0` (PowerShell 7.6.11, non-root user, read-only kit, private tmpfs); PSScriptAnalyzer 1.25.0 ran through `hull/tools/powershell.sh`.
- The suites ran from prepared scripts that each wrote their own log; every result below was read from those logs.

### Changes

- `tools/machine_lease.py`: the docstring names `hull` and its guide template `docs/templates/macos.md.tmpl` (section "Machine lease for host tools"), and says that the three kits carry the same file. No code line changed.
- `build.sh` and `build.ps1`: three comments name `hull` and its templates instead of `hull-core`'s `docs/macos.md`.
- `README.md`: the Linux lead names Homebrew `podman` and `podman.exe` with the `hull` Podman Machine; `--no-mirror` is described for `build.ps1` and the macOS build; the macOS prerequisites and CA advice name `--hull-setup` only; the Windows test block names `tests\build_ps1_tests.ps1` for both commands.
- `tests/smoke-dnf-mirror.sh`: reads the kit version from `VERSION` and refuses a kit without one, instead of holding `1.1.0`; two new tests in `SmokeScriptTests` cover both.
- `CHANGELOG.md`: a `### Changed` and three `### Fixed` bullets under `## [Unreleased]`.
- `docs/validation.md`: this section, and the older sections reordered and closed (see below).

### Verification

| Check | Result |
| --- | --- |
| Task 1.1: baseline on `main`, before any edit | Host suite (`python3 -B -m unittest discover -s tests -v`): `Ran 58 tests`, `FAILED (failures=4, errors=3)`. The 7 failing cases are the known `aarch64` default-architecture ones: `test_aarch64_mirror_only_and_architecture_validation`, `test_atomic_reinstall_replaces_both_files`, `test_xdg_config_home_and_special_chars_quoting`, `SandboxCrossValidationTests.test_installed_files_pass_sandbox_container_validation_and_split_cdn_routing` and the three errors `test_custom_mirror_name_default_preserves_al2023_cdn_layout_and_artifact_bases`, `test_full_build_writes_recipe_and_mirror_in_0700_dir_with_separate_hints` and `test_mirror_only_installs_mirror_without_podman`. `tests/build_ps1_tests.ps1`: `Summary: 16 passed, 3 failed` (the 3 known cases). Inventory exit 0 with empty lists; `parity.py check block` aligned; `legacy-names.py` printed nothing; the packaging dry run listed 11 files and `sha256sum -c` reported `OK`. |
| Task 2.1: helper docstring | `git diff main -- tools/machine_lease.py` changes only docstring lines (7-9 and 20-22); the longest line has 118 characters; `test_machine_lease.py`: `Ran 20 tests`, `OK`. Digest `2b9739c31b8d82965240c5b1689dc0cf7c8fd4074402e80e9ed9d58fc36db764`. |
| Task 2.2: comments | `bash -n build.sh` exit 0; PSScriptAnalyzer at warning level on `build.ps1` (through `hull/tools/powershell.sh`): exit 0, no output; `grep` for `hull-core/` and `hull-core docs` in `build.sh` and `build.ps1` printed nothing. |
| Task 3.1: README | `ReadmeTests`: `Ran 3 tests`, `OK`; `grep -n "Desktop" README.md` printed nothing; the macOS section names no `--hull-install`; Markdown check of `README.md` (relative links, anchors, GFM table rows): `problems 0`. |
| Task 4.1 red: mirror smoke version tests | `SmokeScriptTests` on the unchanged script: `Ran 9 tests`, `FAILED (failures=3)`. The script still asked for `1.1.0` and ignored a missing `VERSION`. |
| Task 4.2 green: `tests/smoke-dnf-mirror.sh` | `SmokeScriptTests`: `Ran 9 tests`, `OK`, the two new tests included; `grep -n "1\.1\.0" tests/smoke-dnf-mirror.sh` printed nothing; `bash -n tests/smoke-dnf-mirror.sh` exit 0. |
| Task 5.1: changelog | `package_kit.py --check-version` printed `al2023-systemd-toolchain 1.1.0`; `--extract-notes 1.1.0` matched the notes at the baseline; the diff of `CHANGELOG.md` touches `## [Unreleased]` only. |
| Task 5.2: this record | Sections 2 to 5 restructured as the design says; against the old file, only the heading `## Release v1.1.0 candidate (2026-12-21)` differs, and no other line is lost. Markdown check: `problems 0`. |
| Task 6.1: host suites again | `Ran 60 tests` (58 and the two new ones), `FAILED (failures=4, errors=3)`: the same 7 known cases as the baseline and no other; `tests/build_ps1_tests.ps1`: `Summary: 16 passed, 3 failed`, the same 3 cases. The private temporary directory was empty afterwards. |
| Task 6.2: ShellCheck and PSScriptAnalyzer | `bash ../hull/tools/shellcheck.sh .` with the pinned ShellCheck 0.12.0 image: exit 0, no finding. The image was not in the session engine at the start, so it was pulled by its digest for this run; it runs as `linux/amd64` under emulation on this `aarch64` host. A probe script with deliberate faults, run through the same image at warning level, reported SC2045, SC2115 and SC2164 and exited 1, so the exit 0 above is a real result. `bash ../hull/tools/powershell.sh .` (PSScriptAnalyzer 1.25.0 at warning level): exit 0, no output. |
| Task 6.3: packaging | `package_kit.py --check-tag v1.1.0` printed `al2023-systemd-toolchain v1.1.0`, exit 0; the packaging dry run listed 11 files, exit 0, and `sha256sum -c SHA256SUMS` reported `OK` for the `.tar.gz` and the `.zip`. |
| Task 6.3: names, parity and inventory | `python3 -I ../hull/tools/legacy-names.py .` exit 0, no output. `python3 -I tools/parity.py check block` from `hull`: exit 0, `block: aligned` and `claude: aligned`. `python3 -I tools/update-check.py inventory` from `hull`: exit 0, with empty "Inventory gaps" and "Copies that differ" lists, as at the baseline. |
| Task 6.3: text and OpenSpec | `git diff --check main` exit 0; `openspec validate align-lease-kits-docs-and-specs --strict`: `Change 'align-lease-kits-docs-and-specs' is valid`; `openspec validate --all --strict`: 0 failed, with 0 errors and 0 warnings. |
| Task 6.3: scope | `git diff --exit-code main -- VERSION .github/ tests/test_reference_copy.py AGENTS.md CLAUDE.md Containerfile mirrors/ release.json release-smoke.json` exit 0: `VERSION` stays `1.1.0`, and the `kit-ref-9` copies, `AGENTS.md`, `CLAUDE.md` and the image inputs are untouched. |
| Task 6.4: helper identity | `cmp` of `tools/machine_lease.py` against `docgen-toolchain` and `powershell-toolchain`, each on its unit branch, reported no difference, and `sha256sum` printed `2b9739c31b8d82965240c5b1689dc0cf7c8fd4074402e80e9ed9d58fc36db764` for all three copies. The longest line has 118 characters. |
| Task 6.5: privacy checks | `python3 -I -B .github/scripts/privacy.py staged`: exit 0 before the implementation commit `5479644e5fcc` and before the commit that adds this row; `python3 -I .github/scripts/privacy.py check --ref HEAD`: exit 0 on the implementation commit and on the final commit of the branch. |
| Record privacy check | This section contains no workstation path, personal detail or model name; the Markdown check passed on it. |

### Unavailable in this session

- **Hosted CI on `x86_64`:** nothing was pushed. The 7 Python cases and the 3 PowerShell cases above fail only for this host's default architecture; hosted CI runs them on `x86_64` after the branch is pushed.
- **markdownlint:** markdownlint is not installed in this session; the relative-link, anchor and GFM table-cell check replaced it and found no problem.
- **Live image builds and Hull session smoke tests:** no live build and no live Hull session with a registered kit is available in this session. The new `VERSION` lookup of `tests/smoke-dnf-mirror.sh` is covered by tests with a fake `podman`, not by a live DNF mirror run.
- **Windows PowerShell 5.1, the Windows read-only attribute and a live build in a Podman Machine:** these checks need a Windows host with Windows PowerShell 5.1, or a Podman Machine on Windows or macOS; the Linux run covers only the non-Windows paths.

### Follow-up

- The verifier checks the branch. The archiver syncs the delta into `openspec/specs/`, archives the change and merges it locally; nothing is pushed until the maintainer asks. Hosted CI then runs the `x86_64` cases.
- Run the Windows, macOS and live-session checks listed above after closure.

## kit-ref-9 adoption and hull rename (2026-12-30)

Maintenance update on branch `adopt-kit-ref-9-and-sync-hull-rename` (edit commit `f51f527`, merged into `main` as `7287aca` on 2026-12-30). It follows the monorepo's rename from `hull-core` to `hull`. `kit-ref-7` and `kit-ref-8` came before it, and this record holds no section for them either.

### Changes

- Propagated `kit-ref-9` (`hull` commit `ca79dca2`) to `.github/scripts/package_kit.py`, `.github/workflows/ci.yml`, `.github/workflows/release.yml` and `tests/test_reference_copy.py`.
- Synced the `AGENTS.md` family workspace block.
- Updated the sibling `hull` lookups and README links, and made the tests assemble `hull-core` in temporary storage for the monorepo cross-validation tests.

`git show --stat f51f527` lists 8 files, 110 insertions, 46 deletions: `.github/scripts/package_kit.py`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `AGENTS.md`, `README.md`, `tests/test_build_sh.py`, `tests/test_machine_lease.py`, `tests/test_reference_copy.py`.

### Verification

This record holds no check results of the adoption. The commit message of `f51f527` summarizes the checks that ran then:

- `tests/test_reference_copy.py`: `Ran 2 tests`, OK, 0 skips.
- Unit suite: `Ran 58 tests`, `FAILED (failures=4, errors=3)`; `ReadmeTests` and `ReferenceCrossValidationTests` (4 of 4) passed, and the 7 remaining failures and errors were the known `aarch64` default-architecture cases.
- `package_kit.py --check-version` and `git diff --check main`: exit 0.

### Follow-up

- `hull`'s shared memory records the eleven toolchain kits pushed at `kit-ref-9`. This record holds no hosted CI result for that push.

## align-image-and-openspec-kits-scripts-docs-and-specs (2026-12-27)

### Environment

- Linux `aarch64`, Python 3.11.2, OpenSpec 2.4.1, rootless Podman without network for the test containers.
- Host unit tests ran in a fresh private `0700` directory under the workspace `.scratch/<topic>/`, with `TMPDIR`, `HULL_TEST_TMPDIR`, `AL2023_TOOLCHAIN_TEST_TMPDIR` and `HULL_REFERENCE_DIR=<workspace>/hull-core`.
- PowerShell tests ran offline in `localhost/powershell:1.1.0` (PowerShell 7.6.11, non-root user, read-only kit, private tmpfs); PSScriptAnalyzer 1.25.0 ran through `hull-core/tools/powershell.sh`.

### Changes

- `build.sh` and `build.ps1`: the wrapper list named `hull-opal` and the seven wrappers in README order.
- `README.md`: the Windows CA lead-in offers host CA trust in `--hull-install` / `--hull-setup` first and the manual commands name `hull`; the Windows and macOS recreation notes describe the lost local image, the unrestorable recipe and the surviving `al2023` mirror profile.
- `CHANGELOG.md`: three `### Fixed` entries under `## [Unreleased]`.
- `tests/test_build_sh.py` and `tests/build_ps1_tests.ps1`: wrapper-list assertions and the `ReadmeTests` recreation test.
- `docs/validation.md`: this record.

### Verification

| Check | Result |
| --- | --- |
| Task 1.1 baseline on `main` | `tests/test_build_sh.py`: `Ran 33 tests`, `FAILED (failures=4, errors=3)`; `test_machine_lease.py`: `20` OK; `test_reference_copy.py`: `2` OK; `test_release.py`: `2` OK; PowerShell: `Summary: 16 passed, 3 failed`. Known `aarch64` default-arch failures/errors, identical after the edits: errors `test_custom_mirror_name_default_preserves_al2023_cdn_layout_and_artifact_bases`, `test_full_build_writes_recipe_and_mirror_in_0700_dir_with_separate_hints`, `test_mirror_only_installs_mirror_without_podman`; failures `test_aarch64_mirror_only_and_architecture_validation`, `test_atomic_reinstall_replaces_both_files`, `test_xdg_config_home_and_special_chars_quoting`, `test_installed_files_pass_sandbox_container_validation_and_split_cdn_routing`; PowerShell failures `Custom -RecipeDir with spaces and apostrophe quotes properly`, `Atomic reinstall replaces stale mirror file cleanly`, `Custom -MirrorName, -MirrorDefault, and -NoRegisterHint preserve al2023-cdn layout and artifact_bases`. |
| Task 2.1 red: wrapper-list Python assertions | `tests/test_build_sh.py`: `Ran 33 tests`, `FAILED (failures=6, errors=3)`; the two new assertions failed on the old list in `test_macos_darwin_delegates_build_via_podman_machine_ssh` and `test_macos_mirror_only_does_not_call_podman`, alongside the same known cases. |
| Task 2.2 red: wrapper-list PowerShell assertions | `Summary: 14 passed, 5 failed`; `aarch64 and arm64 MirrorOnly install exact aarch64 mirror profile` and `Stopped hull machine is started for the build and stopped after` failed with `registration hint does not name all seven Hull wrappers`, alongside the same three known cases. |
| Task 2.3 green: wrapper list in both scripts | `tests/test_build_sh.py`: `Ran 33 tests`, `FAILED (failures=4, errors=3)` (the same known cases only); PowerShell: `Summary: 16 passed, 3 failed` (the same known cases only); `grep -c hull-opal` reported 1 in each script; `bash -n build.sh` exit 0; PSScriptAnalyzer 1.25.0 exit 0 with 0 findings. |
| Task 3.1 red: README reconstruction test | `tests/test_build_sh.py`: `Ran 34 tests`, `FAILED (failures=12, errors=3)`; the 8 new README assertions failed and no new non-README failure appeared. |
| Task 3.2 green: README edits | `tests/test_build_sh.py`: `Ran 34 tests`, `FAILED (failures=4, errors=3)` (the same 7 known cases only); Markdown check on `README.md`: `checked 1 files; problems 0`. |
| Task 4.1: changelog and release metadata | `package_kit.py --check-version` printed `al2023-systemd-toolchain 1.1.0`; `--extract-notes 1.1.0` matched the unchanged `1.1.0` notes; `test_release.py`: `Ran 2 tests`, `OK`; `git diff main -- CHANGELOG.md` adds only the `### Fixed` entries between `## [Unreleased]` and `## [1.1.0]`. |
| Task 5.1: full checks on the branch | Host suite: `tests/test_build_sh.py` `Ran 34 tests`, `FAILED (failures=4, errors=3)` (same known 7 cases); `test_machine_lease.py` `20` OK; `test_reference_copy.py` `2` OK; `test_release.py` `2` OK; temp directory empty. PowerShell: `Summary: 16 passed, 3 failed` (same known 3 cases); PSScriptAnalyzer 0 findings; `bash -n build.sh` exit 0. |
| Task 5.2: `package_kit.py` checks and dry run | `--check-version` printed `al2023-systemd-toolchain 1.1.0`; `--check-tag v1.1.0` printed `al2023-systemd-toolchain v1.1.0`; `--extract-notes 1.1.0` matched the unchanged notes; dry run printed `Packaged al2023-systemd-toolchain-v1.1.0.tar.gz and al2023-systemd-toolchain-v1.1.0.zip (11 files)`; `sha256sum -c SHA256SUMS` reported both `OK`. Dry-run digests: tar `509a72e3bdc0927ca162c25fb1963d7b8e4f7fc515cc1d98bacbfaa5e6907c66`, zip `977ade822c393f5fb0fa4b5b1745ca3f1cba6580fb1cda5b81c0efe131a79ceb`. |
| Task 5.3: scope | `git diff --exit-code main -- VERSION Containerfile mirrors/ tools/machine_lease.py .github/ release.json release-smoke.json tests/smoke-dnf-mirror.sh tests/smoke-systemd.sh` exited 0; `git diff --stat main` lists only `build.sh`, `build.ps1`, `README.md`, `CHANGELOG.md`, `docs/validation.md`, `tests/test_build_sh.py`, `tests/build_ps1_tests.ps1` and the change directory. |
| Task 5.4: text and inventory checks | `git diff --check main` exit 0; CRLF/BOM scan on changed files reported 0 problems; Markdown check on `README.md`, `CHANGELOG.md`, `AGENTS.md` and `docs/validation.md`: `checked 4 files; problems 0`; `legacy-names.py` exit 0 with no output; `update-check.py inventory --repo al2023-systemd-toolchain` exit 0 with empty `Inventory gaps` and `Copies that differ`. |
| Task 5.5: OpenSpec validation and archive simulation | `openspec validate align-image-and-openspec-kits-scripts-docs-and-specs --strict`: valid, exit 0; `openspec validate --all --strict`: `Totals: 2 passed, 0 failed (2 items)`, 0 errors and 0 warnings; scratch archive applied `+ 5 added, ~ 1 modified`; post-archive `openspec validate --all --strict`: `Totals: 1 passed, 0 failed (1 items)`, 0 errors and 0 warnings. |
| Record privacy check | The new validation record contains no workstation path, personal detail or model name; the Markdown check passed on it. |
| Task 5.7: privacy checks | `python3 -I .github/scripts/privacy.py staged` exit 0 before each commit; `python3 -I .github/scripts/privacy.py check --ref refs/heads/align-image-and-openspec-kits-scripts-docs-and-specs` exit 0 on implementation commit `d3d4b3eb1d5d7090803dbd8b632b2246ac196369` and on the final record commit. |

### Unavailable in this session

- **ShellCheck image:** the pinned image `docker.io/koalaman/shellcheck@sha256:f619045892a01fc24fca1f0e496db18fc4f8db6f71bd691d3042ad33bfac6514` is not present in the session engine (`podman image exists` exited 1); `bash -n build.sh` passed instead.
- **markdownlint:** markdownlint is not installed in this session; the relative-link, anchor and GFM table-cell check replaced it and found no problem.
- **Live image builds and Hull session smoke tests:** no live image build or live Hull session with a registered kit is available in this session; the images, recipes and smoke scripts were not changed.
- **Windows PowerShell 5.1, the Windows read-only attribute and a Podman Machine recreation:** these checks need a Windows host, Windows PowerShell 5.1 and a recreated Podman Machine on Windows or macOS; the Linux run covers only the non-Windows paths.

### Follow-up

Done since this section was written: the change was archived (`c84907a`) and the branch was merged locally into `main` (`59c1e25`) on 2026-12-27, and `main` was pushed with `kit-ref-9` (see "kit-ref-9 adoption and hull rename"). The bullets below were open when this section was written.

- Merge the branch locally into `main`; push only when the user asks, then confirm hosted CI `verify` on `x86_64`.
- Archive the change after review, and verify `openspec validate --all --strict` on the archived result.

## Release v1.1.0 (2026-12-21)

Release candidate preparation on branch `prepare-v1.1.0` (edit commit
`f6f0610`). The previous pin refresh on `main` (`01b73ddbc431`) passed hosted
GitHub Actions `ci.yml` (`verify`, run `50848474617`, attempt 1), including
the `x86_64` host unit tests and `build_ps1_tests.ps1`.

### Changes

- Bumped `VERSION` from `1.0.0` to `1.1.0`, promoted `## [Unreleased]` in
  `CHANGELOG.md` to `## [1.1.0] - 2026-12-21` with pinned components, and
  updated `README.md`, `build.sh`, `build.ps1`, `tests/smoke-dnf-mirror.sh`,
  `tests/test_build_sh.py`, and `tests/build_ps1_tests.ps1` to `1.1.0`.
- Updated `openspec/specs/al2023-systemd-toolchain/spec.md` in place at lines
  10, 14, 30, 33, 37, and 132 (`localhost/al2023-systemd:1.0.0` /
  `al2023-systemd-1.0.0.json` -> `1.1.0`).
- Left `release-smoke.json` unchanged pending operator smoke runs on `x86_64`
  and `aarch64` against the merged candidate commit.

### Verification

Unit tests and metadata/packaging checks ran in a `Gemini Hydrogen` subagent
from a prepared script with its own scratch directory and log; every result
was verified directly against the log.

| Check | Result |
| --- | --- |
| `package_kit.py --check-version`, `--check-tag v1.1.0`, `--extract-notes 1.1.0`, `--report-smoke` | Pass (`al2023-systemd-toolchain 1.1.0`, `v1.1.0`; `--report-smoke` notes `release-smoke.json` does not yet record `1.1.0`) |
| Reproducible packaging dry-run (`v1.1.0` x2 + `sha256sum -c` + `cmp SHA256SUMS`, 11 files) | Pass |
| `test_machine_lease.py` (20), `test_reference_copy.py` (2), `test_release.py` (2, including `test_build_sh_version_matches`) | Pass |
| `test_build_sh.py` | 26 passed; 7 known `aarch64`-host default-arch cases (covered by `x86_64` hosted CI) |
| `hull-core/tools/shellcheck.sh` (ShellCheck 0.12.0, warning level) | Pass: 0 findings |
| PSScriptAnalyzer 1.25.0 (warning/error) on `build.ps1` and `tests/build_ps1_tests.ps1` | Pass: 0 findings |
| `tests/build_ps1_tests.ps1` (PowerShell 7.6.11 on Linux `aarch64`) | 16 passed; 3 known `aarch64`-host default-arch failures (covered by `x86_64` hosted CI) |
| `openspec validate --all --strict`, `legacy-names.py`, CRLF check, `git diff --check`, `privacy.py` | Pass |

### Publication

Facts of `hull`'s record "Kit release v1.1.0 (2026-12-21)" in `docs/validation/archive/hull-core.md`:

- **Candidate:** `fd1c25c8ff1e`, the commit that the operator smoke ran on.
- **Tagged commit:** `45bf3277d362`, the merge of `release-smoke.json`, the only file changed after the candidate.
- **Smoke:** on 2026-12-21 the operator confirmed every required offline smoke test and optional mirror smoke test of the ten updated toolchains, this kit included, on `x86_64` (Windows 11 with WSL, Podman Machine) and `aarch64` (Apple Silicon macOS, Podman Machine) under Hull `v1.2.0`.
- **Hosted CI:** `ci.yml` on the tagged commit, run `50903428822` (`verify`, attempt 1).
- **Release:** `release.yml` run `50904299416` (attempt 1) published [v1.1.0](https://github.com/yarilc/al2023-systemd-toolchain/releases/tag/v1.1.0) with 11 files.
- **Published assets:** the session checked the asset names, the tag, the release notes, the checksums and a byte-identical rebuild on 2026-12-21; the operator then verified the attestation signatures with `tools/verify-published-release.py --kit v1.1.0` for all ten kits.

### Follow-up

Done on 2026-12-21: the operator smoke runs, the `release-smoke.json` record, the push, hosted CI and the `v1.1.0` tag (see "Publication"). The bullets below were open when this section was written.

- Merged locally into `main`, awaiting push and hosted CI `verify` on the
  candidate commit.
- Operator smoke runs on `x86_64` and `aarch64` (`tests/smoke-systemd.sh`
  against `localhost/al2023-systemd:1.1.0` under Hull `v1.2.0`), then record
  only `release-smoke.json`, push, verify CI, and tag `v1.1.0`.

## Kit pin refresh (2026-12-21)

Maintenance update on branch `refresh-kit-pins` (edit commit `03f2356`),
applying the admitted upstream pin refresh from the family-wide
"Kit update check (2026-12-21)" in `hull-core` `docs/validation.md`.
Removed the superseded OpenSpec plan `openspec/changes/refresh-al2023-image-and-mirror`,
dropping its requirement rewordings per `define-two-cycle-process`.

### Environment

- Hull session on Linux `aarch64` (Debian 12 runtime image), Python 3.11.2,
  OpenSpec 2.3.0, and a TCP Podman service with live egress enabled for the
  refresh and build checks.
- PowerShell checks ran offline in `localhost/powershell:1.0.0` (PowerShell
  7.6.11 LTS, PSScriptAnalyzer 1.25.0).
- ShellCheck 0.12.0 ran offline via `hull-core/tools/shellcheck.sh`
  (`docker.io/koalaman/shellcheck@sha256:f619045892a01fc24fca1f0e496db18fc4f8db6f71bd691d3042ad33bfac6514`,
  `linux/amd64` under emulation).

### Admission

Check time: `2026-12-21T16:19Z` (36-hour threshold: `2026-12-20T04:19Z`).

| Input | Previous pin | Releases after the pin (publication time, source) | Excluded (condition, source read) | Decision | Pending (candidate at) |
| --- | --- | --- | --- | --- | --- |
| `public.ecr.aws/amazonlinux/amazonlinux:2023` | `2023.12.20261210` (`sha256:1c4790c50f55`) | `2023.12.20261217.0` (`fac8d9a44a3e`, 12-16T22:55Z), `2023.12.20261218.1` (`9285a494aa14`, 12-18T08:03Z), `2023.12.20261219.0` / `2023` (`9e9af0f76012`, amd64 `4ea1189994f9` 12-19T06:03:06Z, arm64 `0ed99536881b` 12-19T06:03:23Z; Public ECR config `created`) | none; ALAS2023 feed read through `ALAS2023-2026-3671` (12-19T19:14Z) | admit `2023.12.20261219` (`sha256:9e9af0f7601231ecd771b27e649d6a6e857f3b527d269950c648cc5eaf4cfa1f`) | none |
| AL2023 core RPM mirror revision (`mirrors/al2023.{x86_64,aarch64}.json`) | `2023.12.20261210` (GUID `f88b55b6ebc7`) | `2023.12.20261219` (GUID `1440aede5294`, `mirror.list` `Last-Modified` 12-19T19:14Z–19:15Z, `repomd.xml` 12-19T06:09:55Z `x86_64` / 06:09:53Z `aarch64`, revision `1797650564`) | none; both architectures resolve to the same GUID matching `rpm -q --qf '%{VERSION}' system-release` = `2023.12.20261219` | admit GUID `1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76` (`2023.12.20261219-{x86_64,aarch64}`) | none |

### Main spec lines updated in place

`openspec/specs/al2023-systemd-toolchain/spec.md` (version and GUID updates
only; requirement wording preserved):

- Line 37: `al2023-mirror-2023.12.20261210-<arch>.json` -> `2023.12.20261219-<arch>.json`.
- Line 41: `corporate-al2023-mirror-2023.12.20261210-<arch>.json` -> `2023.12.20261219-<arch>.json`.
- Line 45: `al2023-mirror-2023.12.20261210-aarch64.json` -> `2023.12.20261219-aarch64.json`.
- Line 104: locked mirror GUID `f88b55b6ebc7…` -> `1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76`.
- Line 118: locked mirror GUID `f88b55b6ebc7…` -> `1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76`.
- Line 122: `revision: "2023.12.20261210-x86_64"` and locked release -> `2023.12.20261219-x86_64` / `2023.12.20261219`.
- Line 126: `revision: "2023.12.20261210-aarch64"` and locked release -> `2023.12.20261219-aarch64` / `2023.12.20261219`.

### Verification

Unit tests ran in a `Gemini Hydrogen` subagent from a prepared script with its
own scratch directory and log; the report was verified directly against the
log.

| Check | Result |
| --- | --- |
| `python3 -B -m unittest discover -v -s tests -p test_machine_lease.py` | Pass: 20 tests, OK |
| `python3 -B -m unittest discover -v -s tests -p test_reference_copy.py` | Pass: 2 tests, OK |
| `python3 -B -m unittest discover -v -s tests -p test_release.py` | Pass: 2 tests, OK |
| `python3 -B -m unittest discover -v -s tests -p test_build_sh.py` | 26 passed; 7 known `aarch64`-host cases failed/errored (4 fail, 3 error expecting default `x86_64` mirror filename when `--arch` is omitted, matching `kit-ref-6`) |
| `bash build.sh --mirror-only --arch x86_64` and `--arch aarch64` | Pass: installed `al2023-mirror-2023.12.20261219-{x86_64,aarch64}.json` |
| `podman build` (`aarch64`) + `rpm -q --qf '%{VERSION}' system-release` + `bash tests/smoke-systemd.sh` | Pass: installed `systemd 252.23-16.amzn2023` (35 packages) under `--releasever=2023.12.20261219`; `PRETTY=Amazon Linux 2023.12.20261219`; `systemd boot state: running`; `Amazon Linux 2023 systemd smoke test passed.` |
| `hull-core/tools/shellcheck.sh` (ShellCheck 0.12.0, warning level) | Pass: 0 findings |
| PSScriptAnalyzer 1.25.0 (warning/error) on `build.ps1` and `tests/build_ps1_tests.ps1` | Pass: 0 findings |
| `tests/build_ps1_tests.ps1` (PowerShell 7.6.11 on Linux `aarch64`) | 16 passed; 3 known `aarch64`-host failures (lines 155, 165, 223 omit `-Arch x86_64` and assert `-x86_64.json`) |
| `openspec validate --all --strict` | Pass: 1 passed, 0 failed |
| Reproducible packaging dry-run (`package_kit.py` twice + `sha256sum -c` + `cmp SHA256SUMS`), `--check-version`, `--check-tag` | Pass |
| `legacy-names.py`, CRLF check, `git diff --cached --check`, `privacy.py identity`, `privacy.py staged` | Pass |

### Unavailable in this session

- **`x86_64` host unit tests and `x86_64` image build/smoke:** the session is
  `aarch64`. Hosted GitHub Actions `verify` on `ubuntu-24.04` covers `x86_64`
  host unit tests and `build_ps1_tests.ps1`.
- **Windows PowerShell 5.1 and host `--hull-toolchain add` / `--hull-mirror add`:**
  no Windows host or host wrapper CLI in the session.

### Follow-up

Done since this section was written: the refresh shipped in `v1.1.0` (see "Release v1.1.0"). The bullets below were open when this section was written.

- Merged locally into `main`, awaiting push by the user and confirmation of
  hosted CI `verify` on the pushed commit.
- Candidate `v1.1.0` packaging and operator smokes on `x86_64` and `aarch64`
  when the user starts the next kit release.
