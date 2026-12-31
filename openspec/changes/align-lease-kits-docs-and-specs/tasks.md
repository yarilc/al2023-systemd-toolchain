# Tasks

Work on the branch `align-lease-kits-docs-and-specs`. The same unit changes `docgen-toolchain` and `powershell-toolchain` through their own changes of this name. Leave these alone:

- `VERSION` (`1.1.0`);
- the `kit-ref-9` copies (`.github/scripts/package_kit.py`, `.github/scripts/privacy.py`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `tests/test_reference_copy.py`);
- `AGENTS.md`, `CLAUDE.md`, `Containerfile`, `mirrors/`, `release.json` and `release-smoke.json`.

Run tests with the environment of design D6, and compare failures with the known `aarch64` cases. Line numbers name passages on `main` at `7287aca`; find each passage by its text.

## 1. Baseline

- [x] 1.1 On `main`, run the host suites (`python3 -B -m unittest discover -s tests -v`) and `tests/build_ps1_tests.ps1` in the PowerShell image of `hull`'s `tools/powershell.sh`, with the environment of design D6. Record each result. Verify that the failures are exactly the known `aarch64` cases of the 2026-12-27 record, and that `python3 -I ../hull/tools/update-check.py inventory` exits 0 with empty "Inventory gaps" and "Copies that differ".

## 2. Shared helper, spec wording and comments

- [x] 2.1 Replace lines 7-9 and 20-22 of `tools/machine_lease.py` with the text of design D1, and nothing else. Verify:
  - `git diff main -- tools/machine_lease.py` changes only docstring lines;
  - no line is longer than 120 characters;
  - `python3 -B -m unittest discover -s tests -p test_machine_lease.py -v` passes.
- [x] 2.2 Change the comments at `build.sh:196`, `build.sh:452` and `build.ps1:148` as design D2 says. Verify that `bash -n build.sh` exits 0, that PSScriptAnalyzer at warning level reports nothing for `build.ps1`, and that `grep -n "hull-core/\|hull-core docs" build.sh build.ps1` prints nothing.

## 3. README

- [x] 3.1 Make the `README.md` edits of design D3. Verify that `python3 -B -m unittest discover -s tests -p test_build_sh.py -k ReadmeTests -v` passes, and that `grep -n "Desktop" README.md` prints nothing (the phrase can wrap across lines). Verify that the macOS section names no `--hull-install`, and that a Markdown check of `README.md` (relative links, anchors, GFM table rows) reports no problem.

## 4. Mirror smoke version

- [x] 4.1 Red: add the two tests of design D4 to `SmokeScriptTests` in `tests/test_build_sh.py`. Verify that both fail on the unchanged script: it still asks for `1.1.0`, and it ignores a missing `VERSION`.
- [x] 4.2 Green: change `tests/smoke-dnf-mirror.sh` as design D4 says. Verify:
  - `SmokeScriptTests` passes, the two new tests included;
  - `grep -n "1\.1\.0" tests/smoke-dnf-mirror.sh` prints nothing;
  - `bash -n tests/smoke-dnf-mirror.sh` exits 0.

## 5. Records

- [x] 5.1 Add the `### Changed` and `### Fixed` bullets of design D5 under `## [Unreleased]` in `CHANGELOG.md`. Verify that `python3 -I -B .github/scripts/package_kit.py --check-version` prints `al2023-systemd-toolchain 1.1.0`, and that `--extract-notes 1.1.0` prints the unchanged `1.1.0` notes. Verify that `git diff main -- CHANGELOG.md` touches only `## [Unreleased]`.
- [x] 5.2 Restructure `docs/validation.md` as design D5 says: sections 2 to 5 now, and section 1 in task 6.4. Take the publication facts from `hull`'s `docs/validation/archive/hull-core.md`, section "Kit release v1.1.0 (2026-12-21)". Take the `kit-ref-9` facts from `git show --stat f51f527` and the merge `7287aca`. Verify that the `## ` headings run newest first, that no history line of the older sections is lost (compare `git diff main -- docs/validation.md`), and that the Markdown check passes.

## 6. Integration

- [x] 6.1 Run the host suites and `tests/build_ps1_tests.ps1` again, with the environment of design D6. Verify that the failures are exactly the known `aarch64` cases, and that the temporary directory is empty afterwards.
- [x] 6.2 Run `bash ../hull/tools/shellcheck.sh .` and `bash ../hull/tools/powershell.sh .` where their pinned images are present. Verify 0 findings, or record the check as unavailable with the reason and run `bash -n build.sh tests/*.sh` instead.
- [x] 6.3 Run these checks, and verify that each exits 0:
  - `python3 -I -B .github/scripts/package_kit.py --check-tag "v$(cat VERSION)"`, then the packaging dry run with `sha256sum -c SHA256SUMS`;
  - `python3 -I ../hull/tools/legacy-names.py .`, which prints nothing;
  - `python3 -I ../hull/tools/parity.py check block` (from `hull`), which reports this kit aligned;
  - `python3 -I ../hull/tools/update-check.py inventory`, with empty "Inventory gaps" and "Copies that differ";
  - `git diff --check main`;
  - `openspec validate align-lease-kits-docs-and-specs --strict` and `openspec validate --all --strict`, with 0 errors and 0 warnings;
  - `git diff --exit-code main -- VERSION .github/ tests/test_reference_copy.py AGENTS.md CLAUDE.md Containerfile mirrors/ release.json release-smoke.json`.
- [x] 6.4 Run `cmp` and `sha256sum` on `tools/machine_lease.py` of this kit, `../docgen-toolchain` and `../powershell-toolchain`, each on its unit branch. Verify that the three files are identical. Then write section 1 of `docs/validation.md` (design D5): every check of groups 1 to 6 with its result, the red and green runs of tasks 4.1 and 4.2, the helper digest, and each unavailable check with its reason. Write no workstation path, personal detail or model name.
- [ ] 6.5 Before each commit, run `python3 -I -B .github/scripts/privacy.py staged`. After the last commit, run `python3 -I .github/scripts/privacy.py check --ref HEAD`. Verify that both exit 0, and record the results.

## Workflow follow-up

- The verifier checks the branch. The archiver syncs the delta into `openspec/specs/`, archives the change and merges with `--no-ff` locally. Nothing is pushed until the user asks; hosted CI then runs the `x86_64` cases.
- Checks that need a Windows host with Windows PowerShell 5.1, a live build in a Podman Machine on macOS or Windows, or a live Hull session for the DNF mirror smoke test run after closure.
