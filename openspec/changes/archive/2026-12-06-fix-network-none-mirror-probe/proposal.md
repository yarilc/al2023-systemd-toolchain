# Proposal

## Why

`tests/smoke-dnf-mirror.sh` fails on a working installation. On 2026-12-06, in a session on the `hull` machine with `al2023` active, it installed `tree` through the mirror. It then reported "Container with --network=none unexpectedly reached the local mirror".

The isolation holds: the container has only `lo`, and `dnf` fails with `Curl error (7): Could not connect to server`. However, Amazon Linux 2023's `/etc/dnf/dnf.conf` sets `skip_if_unavailable=True`. `dnf makecache` therefore skips the unreachable repository and exits 0, and the test counts any exit 0 as a reached mirror. With `--setopt=m-al2023.skip_if_unavailable=False` the same probe exits 1.

The probe has the opposite weakness as well: it accepts any failure as isolation, so a container that could not even start would pass.

## What Changes

- **Isolation probe:** the `--network=none` probe of `tests/smoke-dnf-mirror.sh` passes `--setopt=m-al2023.skip_if_unavailable=False`. It counts isolation as verified only when `dnf` fails with a connection error. Any other failure stops the test with a diagnostic that shows `dnf`'s last lines. An exit 0 still reports a reached mirror.
- **Install step:** the smoke test's install passes the same option, so an unreachable mirror is reported as such instead of as a missing package.
- **README:** the `dnf` example with `--network=host` passes the same option, for the same reason.
- **Unit tests:** the fake-podman unit tests cover the three probe outcomes (connection error, success, other failure) and check that both `dnf` calls pass the option. The smoke cases this change touches serve both architecture paths, so they also run on `aarch64` hosts.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `al2023-systemd-toolchain`: the requirement "Verify Amazon Linux 2023 DNF through the dependency mirror" defines how the `--network=none` probe decides that isolation holds.

## Impact

- **Files:** `tests/smoke-dnf-mirror.sh`, `tests/test_build_sh.py` and `README.md`.
- **Unchanged:** the image, the recipe, the mirror profiles and the build scripts.
- **Operators:** the smoke test passes on working installations. Rerun `bash tests/smoke-dnf-mirror.sh` in a `mirror` or `provider` session with `al2023` active.
- **Related:** `rocky9-systemd-toolchain` gets the same hardening in its own change, `harden-network-none-mirror-probe`. Rocky Linux 9's `dnf.conf` sets `skip_if_unavailable=False`, so its probe works today, but it relies on that default and accepts any failure.
