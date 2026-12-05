# Proposal

## Why

The workspace change `rename-to-hull` renames the launcher family to hull. `hull-core` released the renamed components as `hull-ref-1`, and the five wrappers adopted it. This toolchain is used through those launchers and finds the reference checkout next to it. It must follow the new names to keep working. The repository keeps its name.

## What Changes

- **BREAKING** Name the reference `hull-core`: the sibling checkout `../hull-core`, `HULL_REFERENCE_DIR` and `HULL_REFERENCE_CHECKOUT` for its location (they replace `SANDBOX_CONTAINER_DIR` and `SANDBOX_CHECKOUT`), and the `hull-*` wrapper names.
- **BREAKING** Use the hull session and host names:
  - `HULL_*` variables such as `HULL_TOOLCHAINS_MOUNT`;
  - `/opt/hull-egress` client files;
  - `.hull-mirrors.json`, `hull-toolchains` and `hull-mirrors`;
  - `--hull-*` options;
  - the `hull` Podman Machine and `~/.config/hull`.
- Require `hull-ref-1` or later wherever the docs named a minimum release from before the rename.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

The renamed names in 5 requirements of `al2023-systemd-toolchain`.

## Impact

Build scripts, smoke scripts, README, tests and specs. Recipes and mirror profiles that operators registered under the old names are not migrated; they are registered again with a hull launcher.
