# Tasks

## 1. Upstream admission

- [ ] 1.1 Recheck the Amazon Linux 2023 image and RPM snapshot under the family admission policy and record the result in `docs/validation.md`. Recheck both architectures, the official ECR versioned image and both AWS `mirror.list` endpoints plus `repomd.xml`. The December 17 mirror-list became 36 hours old at about 03:23 UTC on December 19. The December 18 mirror appeared later and requires a matching admitted image before displacing the paired release. Verify that the entry contains the sources, timestamps, version or digest, and the decision. When the input is held, defer the pin change until a candidate is admitted.

## 2. Pin update and session verification

- [ ] 2.1 Update the base and repository inputs of `Containerfile`, both `mirrors/al2023.*.json` profiles, revision-dependent build expectations and current kit docs. Inspect the input diff and confirm that each changed source, version and digest matches the evidence from task 1.1. Compare the resulting code and records with the delta spec scenarios.
- [ ] 2.2 Run kit host tests, exercise `--mirror-only` for both architectures, check fixture and package manifests, and run `tests/smoke-systemd.sh` plus `tests/smoke-dnf-mirror.sh` in session-capable environments. Verify the kit's current docs and changelog reflect the selected input. Apply the existing kit release and smoke procedure at release time. Verify `git diff --check` and that the dated validation entry records the decision, previous and selected pin, supported checks, and reasons for any unavailable checks.

## Follow-up after closure

- Build and install the produced kit from a release candidate archive on both architectures and record the architecture-specific smoke in the kit release procedure.
