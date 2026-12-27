# Tasks

## 1. Baseline

- [ ] 1.1 Create branch `align-image-and-openspec-kits-scripts-docs-and-specs` from `main` at `cfd0578`, run the checks of design "Check environment" on it, and verify that the results match the "Base `main`" column of design S1-S3 and the known session failures by name.

## 2. Registration hint names every Hull wrapper

- [ ] 2.1 Add the Python assertions: `tests/test_build_sh.py`: a `WRAPPERS` constant after `MAINTAINERS`; the toolchain hint "Register the toolchain with any sandbox wrapper (...)" in `test_macos_darwin_delegates_build_via_podman_machine_ssh`, and the mirror-only hint "mirror profile with any sandbox wrapper (...)" in `test_macos_mirror_only_does_not_call_podman`. Both tests use the macOS fixture, which fixes the architecture, so they pass on `x86_64` and `aarch64` hosts. Run the file and verify that the new assertions fail on the old list.
- [ ] 2.2 Add the PowerShell assertions: `tests/build_ps1_tests.ps1`: `$expectedWrappers` after `$buildScript`; the toolchain hint in 'Stopped hull machine is started for the build and stopped after', and the mirror-only hint "Register and verify the Amazon Linux 2023 RPM mirror profile from PowerShell with any sandbox wrapper (...)" in 'aarch64 and arm64 MirrorOnly install exact aarch64 mirror profile', which passes `-Arch`. Run `tests/build_ps1_tests.ps1` and verify that they fail with "registration hint does not name all seven Hull wrappers".
- [ ] 2.3 Set `WRAPPERS` in `build.sh` (line 43) and `$Wrappers` in `build.ps1` (line 66) to `hull-core, hull-amber, hull-cobalt, hull-jade, hull-opal, hull-quartz or hull-slate`; verify that 2.1 and 2.2 pass, that `bash -n build.sh` passes and that PSScriptAnalyzer 1.25.0 reports 0 findings on `build.ps1` and `tests/build_ps1_tests.ps1`.

## 3. README matches hull-core

- [ ] 3.1 Add the README test: `ReadmeTests.test_readme_names_the_hull_machine_and_describes_recreation` in `tests/test_build_sh.py`: the Windows section holds the three `hull` commands, `%USERPROFILE%\.config\hull\shared\mirrors\` and "`--hull-toolchain restore` cannot bring back"; the macOS section holds `~/.config/hull/shared/mirrors/` and the same phrase; `README.md` no longer says "images and toolchain/mirror libraries" and has no `podman machine stop`, `set` or `start` without `hull`. Run it and verify that it fails on the current `README.md`.
- [ ] 3.2 Edit `README.md` as in the design appendix: the Windows host CA lead-in offers host CA trust in `--hull-install` / `--hull-setup` first, and the three manual commands name `hull` (lines 212-220); the Windows (line 288) and macOS (line 348) recreation notes say that the locally built image and the toolchain library inside the machine are lost, that `--hull-toolchain restore` cannot bring back a toolchain whose image was built there, and that the operator reruns `--hull-setup` and the build and adds the printed recipe, while the `al2023` mirror profile stays on the host and is not added again. Verify that 3.1 passes and that the Markdown check reports no broken link, anchor or table row in `README.md`.

## 4. Changelog

- [ ] 4.1 Add `### Fixed` under `## [Unreleased]` in `CHANGELOG.md` with the entries of the design appendix; verify that `package_kit.py --check-version` prints `al2023-systemd-toolchain 1.1.0`, that `--extract-notes 1.1.0` prints the unchanged `1.1.0` notes, and that `test_release.py` passes.

## 5. Integration checks and validation record

- [ ] 5.1 Run every check of design "Check environment" on the branch; verify the "Spike (all edits)" column of design S1-S3: the known session failures are the same names as in 1.1, and no other test fails.
- [ ] 5.2 Run `package_kit.py --check-version`, `--check-tag v1.1.0`, `--extract-notes 1.1.0` and `--tag v1.1.0 --output-dir <scratch>`, then `sha256sum -c SHA256SUMS` in the output directory; verify both archives pass and hold 11 files.
- [ ] 5.3 Verify the scope: `git diff --exit-code main -- VERSION Containerfile mirrors/ tools/machine_lease.py .github/ release.json release-smoke.json tests/smoke-dnf-mirror.sh tests/smoke-systemd.sh` exits 0, and `git diff --stat main` lists only the files of `proposal.md` "Impact" and this change directory.
- [ ] 5.4 Run `git diff --check main`, a CRLF and BOM check on `git diff --name-only main`, the Markdown check on `README.md`, `CHANGELOG.md`, `AGENTS.md` and `docs/validation.md`, `python3 -I <workspace>/hull-core/tools/legacy-names.py <kit>`, and `python3 -I tools/update-check.py inventory --repo al2023-systemd-toolchain` from hull-core; verify that each reports no finding.
- [ ] 5.5 Run `openspec validate align-image-and-openspec-kits-scripts-docs-and-specs --strict`, `openspec validate --all --strict`, and on a copy of `openspec/` `openspec archive align-image-and-openspec-kits-scripts-docs-and-specs --yes` followed by `openspec validate --all --strict`; verify 0 errors and 0 warnings each time.
- [ ] 5.6 Add a validation record for this change to `docs/validation.md` (design D7) with the environment, the changes, every check of this group and of groups 1-4 with its result, the unavailable checks of design "Check environment" with their reasons, and the follow-up. Verify that it names no workstation path and no AI model, and that the Markdown check passes.
- [ ] 5.7 Before each commit run `python3 -I .github/scripts/privacy.py staged`, and before handing over run `python3 -I .github/scripts/privacy.py check --ref align-image-and-openspec-kits-scripts-docs-and-specs`; verify that both pass.

## Requirement coverage

- "Registration hint names every Hull wrapper": tasks 2.1-2.3.
- "Operators install the kit from verified releases": existing README sections; 3.2 and the MODIFIED requirements keep smoke tests that need a clone out of the operator steps; 5.1.
- "A kit outside a subdirectory stops with relocation guidance": existing behavior and host tests; 5.1.
- "Windows recipes are published read-only": existing behavior (design D6); Windows run unavailable, recorded in 5.6.
- "README describes Podman Machine recreation and the hull machine": tasks 3.1-3.2.
- "Register and use the image offline" (modified): tasks 3.2 and 5.5.

## Workflow follow-up

- Merge the branch locally into `main`; push only when the user asks, then confirm hosted CI `verify` on `x86_64`.
- Archive the change after review, and verify `openspec validate --all --strict` on the archived result.
