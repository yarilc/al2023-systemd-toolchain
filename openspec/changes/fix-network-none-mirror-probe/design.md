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
