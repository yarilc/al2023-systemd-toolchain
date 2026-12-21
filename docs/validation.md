# Validation record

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
