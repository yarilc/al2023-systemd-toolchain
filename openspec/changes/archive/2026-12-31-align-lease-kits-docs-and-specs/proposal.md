# Proposal

## Why

This kit, `docgen-toolchain` and `powershell-toolchain` carry the same `tools/machine_lease.py`. Its docstring points at `hull-core`'s `docs/macos.md`, but that monorepo was renamed and the guide is now the `hull` template `docs/templates/macos.md.tmpl`. It also names two kits instead of three. The rest of the kit lags behind `hull` too:

- `README.md` lists the Windows-only `--hull-install` among the macOS prerequisites, and describes "Podman Desktop" where the `hull` guides use Homebrew `podman` on macOS and `podman.exe` with WSL on Windows.
- The macOS CA advice repeats a step that setup already performs.
- The `--no-mirror` option is said to be used only by `build.ps1`, although `build.sh` on macOS passes it too.
- The main spec and two build comments still name `hull-core`.
- `tests/smoke-dnf-mirror.sh` hardcodes the kit version.
- `docs/validation.md` still calls the published `v1.1.0` a candidate, and leaves out the `kit-ref-9` adoption.

## What Changes

- **`tools/machine_lease.py`:** the docstring names `hull` and `docs/templates/macos.md.tmpl`, and the three kits that carry the file. The file stays byte-identical in the three kits, and its code does not change.
- **Main spec "Build in the hull machine under the machine lease":** it says that `hull` documents the lease.
- **Comments:** the comments of `build.sh` (`check_trusted_dir`, the macOS lease) and of `build.ps1` (`Get-LeaseFolder`) name `hull` and its files.
- **`README.md`:**
  - The macOS prerequisites keep `--hull-setup` only.
  - The platform leads follow the `hull` guides.
  - The macOS CA advice says that host CA trust in `--hull-setup` imports the macOS CAs into `hull`.
  - `--no-mirror` names both users.
  - The Windows host-test commands use `tests\build_ps1_tests.ps1`, and a blank line precedes `### Releasing`.
- **`tests/smoke-dnf-mirror.sh`:** the default image and the refusal message take the version from the kit's `VERSION`.
- **`CHANGELOG.md`:** `## [Unreleased]` records `kit-ref-9` and these fixes.
- **`docs/validation.md`:**
  - The `v1.1.0` section records the publication, and the earlier follow-ups are closed.
  - A section records the `kit-ref-9` adoption, and another this change's checks.
  - The sections run newest first.
- **Not changed:** `VERSION` (`1.1.0`), the `kit-ref-9` copies (`.github/scripts/package_kit.py`, `.github/scripts/privacy.py`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `tests/test_reference_copy.py`), `AGENTS.md`, `CLAUDE.md`, the image and the mirror profiles.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `al2023-systemd-toolchain`: "Build in the hull machine under the machine lease" names `hull`, not `hull-core`, as the documenter of the host-tool lease.

## Impact

- Code: comments in `build.sh` and `build.ps1`; the docstring of `tools/machine_lease.py`; the version lookup of `tests/smoke-dnf-mirror.sh`. Build behavior, recipes, mirror profiles and the image do not change.
- Docs: `README.md`, `CHANGELOG.md`, `docs/validation.md`, and the main spec through the delta.
- The two sibling kits change `tools/machine_lease.py` in the same way, in their own change of the same name.
- No new dependency, no release, no pin change: `hull`'s `tools/update-check.py inventory` must still report no gap.
