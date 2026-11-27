#!/usr/bin/env bash
set -euo pipefail

fail() {
    printf 'al2023-systemd smoke test: %s\n' "$*" >&2
    exit 1
}

cleanup() {
    local status=$?
    if ! timeout 30 podman rm --force --ignore --time 5 "${container_id:-$container_name}" >/dev/null; then
        printf 'al2023-systemd smoke test: could not remove %s\n' "$container_name" >&2
        if (( status == 0 )); then
            status=1
        fi
    fi
    if (( status == 0 )); then
        printf 'Amazon Linux 2023 systemd smoke test passed.\n'
    fi
    exit "$status"
}

if [[ $# -ne 1 || $1 != localhost/al2023-systemd:* ]]; then
    fail "Usage: bash tests/smoke-systemd.sh localhost/al2023-systemd:<version>"
fi
image=$1

rootless=$(timeout 15 podman info --format '{{.Host.Security.Rootless}}') \
    || fail "Could not query the session Podman engine."
[[ "$rootless" == true ]] || fail "Run this test in a sandbox session with a rootless Podman engine."

if ! timeout 15 podman image exists "$image"; then
    fail "Image $image is unavailable in this session. Build and register the AL2023 toolchain from Windows PowerShell (see README.md)."
fi

read -r token < /proc/sys/kernel/random/uuid
container_name="al2023-systemd-smoke-$token"
container_id=
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

container_id=$(timeout 60 podman create --name "$container_name" --pull=never --network=none \
    --systemd=always "$image") || fail "Could not create the systemd container."
timeout 60 podman start "$container_id" >/dev/null || fail "Could not start the systemd container."

timeout 130 podman exec "$container_id" timeout 120 /bin/sh -c '
    while :; do
        state=$(systemctl is-system-running 2>/dev/null)
        case "$state" in
            running|degraded)
                printf "systemd boot state: %s\n" "$state"
                exit 0
                ;;
        esac
        sleep 1
    done
' || {
    timeout 10 podman exec "$container_id" systemctl is-system-running >&2 || true
    fail "Could not verify that systemd reached running or degraded within 120 seconds."
}

timeout 30 podman exec "$container_id" /bin/sh -ec '
    [ "$(cat /proc/1/comm)" = systemd ] || [ "$(basename "$(readlink /proc/1/exe)")" = systemd ]
' || fail "Could not verify that systemd is PID 1."

unit=al2023-systemd-smoke
message='al2023-systemd-smoke journal entry'
timeout 30 podman exec "$container_id" systemd-run --unit="$unit" --property=Type=oneshot \
    --property=RemainAfterExit=yes /usr/bin/echo "$message" || fail "Could not start the transient unit."
timeout 30 podman exec "$container_id" systemctl is-active --quiet "$unit" \
    || fail "The transient unit did not become active."
timeout 20 podman exec "$container_id" timeout 10 /bin/sh -c '
    until journalctl --unit "$1" --no-pager --output=cat | grep -Fxq -- "$2"; do
        sleep 1
    done
' sh "$unit" "$message" || fail "The expected unit output did not appear in the journal."
