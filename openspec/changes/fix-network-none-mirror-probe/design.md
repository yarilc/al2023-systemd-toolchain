# Design

## Context

See proposal.md for the motivation. Spike, run on 2026-12-06 in a Claude Code session on the `hull` machine (Apple Silicon, Linux aarch64), with `localhost/al2023-systemd:1.0.0` (`b059966b9bb9`) from the shared toolchain library:

| Command (`podman run --rm --pull=never --network=none --entrypoint …`) | Result |
| --- | --- |
| `cat /etc/dnf/dnf.conf` | `[main]` sets `skip_if_unavailable=True` |
| `dnf -y --disablerepo='*' --repofrompath="m-al2023,<repo>" --enablerepo=m-al2023 --setopt=m-al2023.gpgcheck=1 --setopt=m-al2023.gpgkey=… makecache` | `Curl error (7): Could not connect to server … [Failed to connect to 127.0.0.1:18081 after 0 ms: Could not connect to server]`, then `Ignoring repositories: m-al2023` and `Metadata cache created.`; exit **0** |
| The same with `--setopt=m-al2023.skip_if_unavailable=False` | The same curl error, then `Error: Failed to download metadata for repo 'm-al2023'`; exit **1** |
| `cat /proc/net/dev` | Only `lo` |

The smoke test runs the probe as `if timeout 60 podman run … makecache >/dev/null 2>&1; then fail …; fi`.

The fake-podman unit tests answer `run` with a bare exit status. The mock mirror serves only the `x86_64` path, so on an `aarch64` host the default smoke cases fail before they reach the probe (the 2026-12-05 and 2026-12-06 records).

## Goals / Non-Goals

**Goals:**
- The probe reports isolation only when `dnf` could not connect.
- The probe reports a reached mirror only when `dnf` succeeded with the repository enabled.
- Every other outcome is a test failure with a useful diagnostic.

**Non-Goals:**
- No other isolation check, such as a raw socket probe. `dnf` against the real mirror URL is what operators care about.
- No change to the image, whose `dnf.conf` is Amazon Linux's default.
- No change to the unrelated `x86_64` expectations of the build cases on `aarch64` hosts.

## Decisions

### D1. Disable `skip_if_unavailable` for the probe's repository

Both `dnf` calls of the smoke test pass `--setopt=m-al2023.skip_if_unavailable=False`, the per-repository form, as the existing per-repository `gpgcheck` and `gpgkey` options do. A per-repository setting overrides `[main]`.

- **Probe:** `dnf` now exits nonzero when the repository is unreachable.
- **Install:** an unreachable mirror is reported as a metadata download error instead of `No match for argument`.

**Alternative considered:** the global `--setopt=skip_if_unavailable=False`. It has the same effect here, because the commands enable only `m-al2023`, but the per-repository form states the intent where the repository is defined.

### D2. Classify the probe's outcome

The probe captures `dnf`'s combined output and status: `status=0; out=$(timeout 60 podman run … 2>&1) || status=$?`.

- **Status 0:** the existing failure, "Container with --network=none unexpectedly reached the local mirror".
- **Nonzero status with a connection error:** isolation is verified. A connection error is `Curl error (7)`, `Could not connect`, `Couldn't connect` or `Failed to connect`, the texts libcurl and librepo print for a refused or unroutable connection. Amazon Linux 2023 prints `Could not connect`, and Rocky Linux 9 prints `Couldn't connect` (rocky9-systemd-toolchain, `harden-network-none-mirror-probe`).
- **Any other nonzero status:** "The --network=none isolation probe failed without a connection error (status N)", followed by the last 5 lines of the output.

**Alternative considered:** match only `Curl error (7)`. Rejected: an unroutable address in another engine setup gives a different curl code, while the message still says it could not connect.

### D3. Unit tests

`make_smoke_podman` replaces `netnone_succeeds` with `netnone`, one of:
- `isolated`: exit 1 with the spike's curl error;
- `reached`: exit 0;
- `other`: exit 125 with `Error: localhost/al2023-systemd:1.0.0: image not known`.

The cases check that:
- `isolated` passes;
- `reached` and `other` fail with their messages and still remove the containers;
- the install (`exec`) and the probe (`run`) both pass `--setopt=m-al2023.skip_if_unavailable=False`.

The mock mirror of these cases serves the `x86_64` and `aarch64` paths, so they pass on both kinds of host.

### D4. README example

The `dnf` example with `--network=host` in "Use DNF through the Amazon Linux 2023 split-CDN dependency mirror" passes `--setopt=m-al2023.skip_if_unavailable=False`. A sentence explains that Amazon Linux 2023 otherwise skips an unreachable repository and only reports the missing package.

## Risks / Trade-offs

- **[Risk]** A future `dnf` or `librepo` prints a different connection error and the probe reports "failed without a connection error". → **Mitigation:** the test fails loudly, never passing silently. The diagnostic shows the new text, so the patterns can be extended.
- **[Trade-off]** The probe still needs the real image and a session engine. The unit tests cover the classification with a fake engine; the live check runs in the session and on the operator's hosts.

## Verification record

The checks ran on 2026-12-06 in a Claude Code session on the `hull` machine (Linux aarch64 `7.2.11-300.fc45.aarch64`, Python 3.11.2), with npm absent from `PATH` and private workspace scratch storage. An independent Haiku subagent ran the suites; its report was checked against the logs.

| Check | Result |
| --- | --- |
| `python3 -m unittest discover -s tests -v` with `AL2023_TOOLCHAIN_TEST_TMPDIR` and `HULL_REFERENCE_DIR=../hull-core`, branch `605ed4d` | 51 tests: 4 failures and 3 errors. |
| Same suite on `main` (`1067be6`, exported) | 50 tests: 6 failures and 3 errors. The 7 failures common to both are the build and mirror-only cases that expect the `x86_64` profile on this `aarch64` host (the 2026-12-05 record). The 2 failures only on `main` are the smoke cases that this change makes independent of the architecture; they pass on the branch. The new case `test_smoke_dnf_mirror_fails_when_network_none_probe_fails_without_connection_error` passes. No test fails only on the branch. |
| Live probe: the exact probe block of `tests/smoke-dnf-mirror.sh`, run against `localhost/al2023-systemd:1.0.0` with `--network=none` | `dnf` exited 1 with `Curl error (7): Could not connect to server … [Failed to connect to 127.0.0.1:18081 after 0 ms: Could not connect to server]`; the classification reported isolation. The same block without `--setopt=m-al2023.skip_if_unavailable=False` reproduced the false "unexpectedly reached the local mirror". |
| `bash -n tests/smoke-dnf-mirror.sh`, `python3 -I ../hull-core/tools/legacy-names.py .`, `openspec validate fix-network-none-mirror-probe --strict`, `git diff --check main` | Passed. |
| ShellCheck | Unavailable in the session: no `shellcheck` binary or image. |
