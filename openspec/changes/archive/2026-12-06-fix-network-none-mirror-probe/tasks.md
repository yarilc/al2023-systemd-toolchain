# Tasks

## 1. Smoke test

- [x] 1.1 In `tests/smoke-dnf-mirror.sh`, add `--setopt=m-al2023.skip_if_unavailable=False` to the install and to the `--network=none` probe. Classify the probe's outcome as design D2 describes, and keep the cleanup trap behavior. Verify with `bash -n tests/smoke-dnf-mirror.sh`.
- [x] 1.2 In `tests/test_build_sh.py`, update `make_smoke_podman` and the smoke cases as design D3 describes:
  - the three probe outcomes;
  - the option in both `dnf` calls;
  - the mock mirror serving both architecture paths.

  Verify that `python3 -m unittest discover -s tests -p test_build_sh.py -k smoke -v` passes on this `aarch64` host.
- [x] 1.3 Run the probe of design D2 live in the session against `localhost/al2023-systemd:1.0.0`: the hardened command must exit nonzero with a connection error, and the classification must report isolation. Record the output.

## 2. README

- [x] 2.1 Add `--setopt=m-al2023.skip_if_unavailable=False` and its explanation to the README's `dnf` example (design D4). Verify that the README test in `tests/test_build_sh.py` passes and that `grep -c "skip_if_unavailable=False" README.md` counts the example.

## 3. Verification

- [x] 3.1 Run `AL2023_TOOLCHAIN_TEST_TMPDIR=<private dir> HULL_REFERENCE_DIR=../hull-core python3 -m unittest discover -s tests -v` and compare it with `main` on the same host. Also run `python3 -I ../hull-core/tools/legacy-names.py .`, `openspec validate fix-network-none-mirror-probe --strict` and `git diff --check`. Record the results in a "Verification record" section of this design.

## Follow-up after closure

- In a `mirror` or `provider` session with `al2023` active, `bash tests/smoke-dnf-mirror.sh` passes, ending with "Amazon Linux 2023 DNF mirror smoke test passed (tree via al2023)." on Apple Silicon and on Windows.

## Workflow follow-up

- Archive the change after review, then commit and merge.
