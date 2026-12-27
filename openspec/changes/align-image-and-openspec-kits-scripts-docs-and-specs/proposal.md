# Proposal

## Why

The audit of the image and OpenSpec kits against hull-core found operator-facing drift in this kit. The registration hint of `build.sh` and `build.ps1` omits `hull-opal` and lists the wrappers in another order than `README.md`. The Windows host CA commands in `README.md` (lines 217-219) stop, change and start the default Podman machine instead of `hull`. The Windows and macOS recreation notes (lines 288-291 and 348-350) say that the mirror library is removed and tell operators to register both files again, although the `al2023` mirror profile stays on the host and the lost part is the locally built image. The spec still names a `hull-ref-1+` wrapper, lists smoke tests among operator steps, and lacks requirements that hull-core sets for every kit. Fixing this before the next patch release keeps the kit's text in line with the wrappers that `1.1.0` operators run.

## What Changes

- `build.sh` (`WRAPPERS`, line 43) and `build.ps1` (`$Wrappers`, line 66) name `hull-core, hull-amber, hull-cobalt, hull-jade, hull-opal, hull-quartz or hull-slate`, the order of `README.md`, instead of `hull-core, hull-amber, hull-jade, hull-slate, hull-quartz or hull-cobalt`. Python and PowerShell host tests check the printed hint of each script.
- `README.md`:
  - the Windows host CA lead-in offers host CA trust in `--hull-install` / `--hull-setup` first, and the three manual commands name `hull` (lines 212-220);
  - the Windows (line 288) and macOS (line 348) recreation notes say that the locally built image and the toolchain library inside the machine are lost, that `--hull-toolchain restore` cannot bring back a toolchain whose image was built there, and that the operator reruns `--hull-setup` and the build and adds the printed recipe, while the `al2023` mirror profile stays on the host and is not added again.
- `CHANGELOG.md`: a `### Fixed` list under `## [Unreleased]`.
- `docs/validation.md`: a new record of this change.
- Spec: "Registration hint names every Hull wrapper", "Operators install the kit from verified releases", "A kit outside a subdirectory stops with relocation guidance", "Windows recipes are published read-only", "README describes Podman Machine recreation and the hull machine" are added; "Register and use the image offline" is modified.
- Nothing changes in `VERSION` (`1.1.0`), the `## [1.1.0]` and earlier sections of `CHANGELOG.md`, `Containerfile`, `mirrors/`, `tools/machine_lease.py`, `.github/`, `release.json`, `release-smoke.json` and `tests/smoke-*.sh`. The image, recipe and archive contents stay the same apart from the corrected text.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `al2023-systemd-toolchain`: adds "Registration hint names every Hull wrapper", "Operators install the kit from verified releases", "A kit outside a subdirectory stops with relocation guidance", "Windows recipes are published read-only", "README describes Podman Machine recreation and the hull machine". "Register and use the image offline" drops `hull-ref-1+` from the text and the macOS scenario, replaces "both smoke tests" with `--hull-toolchain verify` / `--hull-mirror verify`, and turns the macOS recreation item into the rebuild after recreation.

## Impact

- Files: `build.sh`, `build.ps1`, `README.md`, `CHANGELOG.md`, `docs/validation.md`, `tests/test_build_sh.py` and `tests/build_ps1_tests.ps1`.
- Operators: the printed hint and `README.md` name every wrapper and the `hull` machine, and the recovery after a Podman Machine recreation matches what hull-core does. Registered toolchains need no action.
- Maintainers: the host tests fail when a script's wrapper list or the corrected README text drifts.
- No change to dependencies, pinned inputs, the release workflow or the kit version.
