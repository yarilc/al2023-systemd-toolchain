# Validation record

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

- Merge the branch locally into `main`; push only when the user asks, then confirm hosted CI `verify` on `x86_64`.
- Archive the change after review, and verify `openspec validate --all --strict` on the archived result.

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

- Merged locally into `main`, awaiting push by the user and confirmation of
  hosted CI `verify` on the pushed commit.
- Candidate `v1.1.0` packaging and operator smokes on `x86_64` and `aarch64`
  when the user starts the next kit release.

## Release v1.1.0 candidate (2026-12-21)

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

### Follow-up

- Merged locally into `main`, awaiting push and hosted CI `verify` on the
  candidate commit.
- Operator smoke runs on `x86_64` and `aarch64` (`tests/smoke-systemd.sh`
  against `localhost/al2023-systemd:1.1.0` under Hull `v1.2.0`), then record
  only `release-smoke.json`, push, verify CI, and tag `v1.1.0`.
