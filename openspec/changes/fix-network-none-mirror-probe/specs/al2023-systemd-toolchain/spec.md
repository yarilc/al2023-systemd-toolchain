## MODIFIED Requirements

### Requirement: Verify Amazon Linux 2023 DNF through the dependency mirror
The project SHALL provide an LF-encoded mirror smoke test (`tests/smoke-dnf-mirror.sh`) for `mirror` or `provider` sessions with `al2023` active. It SHALL derive the split-CDN path from `mirrors/al2023.<arch>.json` (`x86_64` or `aarch64`), verify `repomd.xml` availability, install a package (default `tree`) inside a disposable `al2023-systemd` container using `dnf` with `gpgcheck=1` and `RPM-GPG-KEY-amazon-linux-2023`, verify `--network=none` isolation, and remove its containers on exit.

#### Scenario: Mirror DNF smoke test installs a signed RPM through the split CDN
- **WHEN** a developer runs `bash tests/smoke-dnf-mirror.sh [image] [package]` on `x86_64` or `aarch64` in a `mirror` or `provider` session with `localhost/al2023-systemd:1.0.0` and an active `al2023` mirror profile
- **THEN** it verifies the architecture-matched split-CDN `repomd.xml` on `127.0.0.1:18081`, installs the package with `gpgcheck=1`, `RPM-GPG-KEY-amazon-linux-2023` and `skip_if_unavailable=False`, confirms `--network=none` isolation, exits `0`, and removes its containers

#### Scenario: Mirror DNF smoke test reports missing image or inactive mirror
- **WHEN** the image is unavailable or the local mirror does not serve the AL2023 split-CDN `repomd.xml`
- **THEN** `tests/smoke-dnf-mirror.sh` exits nonzero with a diagnostic pointing to `README.md` (mentioning `--mirror-default` and `.hull-mirrors.json`) and leaves no container behind

#### Scenario: Unreachable repository does not pass for a reached mirror
- **WHEN** the `--network=none` probe runs against an image whose `dnf.conf` sets `skip_if_unavailable=True`
- **THEN** the probe passes `--setopt=m-al2023.skip_if_unavailable=False`, so `dnf` exits nonzero when the repository is unreachable
- **AND** the smoke test counts isolation as verified only when `dnf` fails with a connection error

#### Scenario: Container with --network=none reaches the mirror
- **WHEN** `dnf makecache` succeeds in the `--network=none` container
- **THEN** the smoke test exits nonzero stating that the container reached the local mirror, and removes its containers

#### Scenario: Isolation probe fails for another reason
- **WHEN** the `--network=none` probe fails without a connection error, for example because the container cannot start or the probe times out
- **THEN** the smoke test exits nonzero naming the probe and showing the last lines of its output, does not report isolation as verified, and removes its containers
