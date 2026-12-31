#!/usr/bin/env bash
# Smoke test for Amazon Linux 2023 split-CDN DNF installs through the local
# sandbox dependency mirror (mirror or provider mode with the al2023 profile active).
#
# Usage: bash tests/smoke-dnf-mirror.sh [image] [package]
#   image:   local AL2023 image ref (default: localhost/al2023-systemd:<VERSION>,
#            with <VERSION> read from the kit's VERSION file)
#   package: RPM package to install with gpgcheck=1 (default: tree)
#
# Optional environment overrides:
#   AL2023_MIRROR_PROFILE  mirror profile name (default: al2023)
#   AL2023_MIRROR_BASE     mirror base URL (default: http://127.0.0.1:18081/mirror)
set -euo pipefail

fail() {
    printf 'al2023-dnf mirror smoke test: %s\n' "$*" >&2
    exit 1
}

project_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
version=''
if [[ -r "$project_root/VERSION" ]]; then
    version=$(tr -d '[:space:]' < "$project_root/VERSION")
fi
[[ -n "$version" ]] || fail "Could not read the kit version from $project_root/VERSION."

image="localhost/al2023-systemd:$version"
pkg='tree'
case $# in
    0) ;;
    1)
        if [[ "$1" == localhost/al2023-systemd:* ]]; then
            image=$1
        else
            pkg=$1
        fi
        ;;
    2)
        image=$1
        pkg=$2
        ;;
    *)
        fail 'usage: bash tests/smoke-dnf-mirror.sh [localhost/al2023-systemd:<version>] [package]'
        ;;
esac

if [[ "$image" != localhost/al2023-systemd:* ]]; then
    fail "invalid image reference: $image (expected localhost/al2023-systemd:<version>)"
fi

if [[ ! "$pkg" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]]; then
    fail "invalid package name: $pkg"
fi

profile=${AL2023_MIRROR_PROFILE:-al2023}
if [[ ! "$profile" =~ ^[a-z0-9][a-z0-9._-]{0,63}$ ]]; then
    fail "invalid AL2023_MIRROR_PROFILE: $profile"
fi

command -v python3 >/dev/null || fail 'python3 is required.'
command -v podman >/dev/null || fail 'podman is required; run this test inside a sandbox session with a container engine.'

arch_raw=$(uname -m)
case "$arch_raw" in
    x86_64|amd64) arch='x86_64' ;;
    aarch64|arm64) arch='aarch64' ;;
    *) arch='x86_64' ;;
esac
mirror_file=$project_root/mirrors/al2023.$arch.json
[[ -f "$mirror_file" ]] || mirror_file=$project_root/mirrors/al2023.x86_64.json
[[ -f "$mirror_file" ]] || fail "Could not find an AL2023 mirror profile under $project_root/mirrors."

al2023_path=$(python3 -I - "$mirror_file" <<'PY'
import json
import sys
from urllib.parse import urlsplit

data = json.load(open(sys.argv[1], encoding='utf-8'))
path = urlsplit(data['upstreams'][0]['base_url']).path.lstrip('/')
if not path.endswith('/'):
    path += '/'
print(path)
PY
) || fail "Could not derive the AL2023 split-CDN repository path from $mirror_file."

mirror_base=${AL2023_MIRROR_BASE:-http://127.0.0.1:18081/mirror}
mirror_base=${mirror_base%/}
repo_url="${mirror_base}/${profile}/core/${al2023_path}"
repomd_url="${repo_url}repodata/repomd.xml"

rootless=$(timeout 15 podman info --format '{{.Host.Security.Rootless}}') \
    || fail 'Could not query the session Podman engine.'
[[ "$rootless" == true ]] || fail 'Run this test in a sandbox session with a rootless Podman engine.'

if ! timeout 15 podman image exists "$image"; then
    fail "Image $image is unavailable in this session. Build and register al2023-systemd-${version}.json with --hull-toolchain add on the host (see README.md)."
fi

if ! probe_err=$(python3 -I - "$repomd_url" <<'PY' 2>&1
import http.client
import sys
from urllib.parse import urlsplit

url = sys.argv[1]
parts = urlsplit(url)
if parts.scheme != 'http' or not parts.hostname:
    sys.exit(f'unsupported mirror URL: {url}')
port = parts.port or 80
path = parts.path or '/'
if parts.query:
    path = f'{path}?{parts.query}'
try:
    conn = http.client.HTTPConnection(parts.hostname, port, timeout=15)
    conn.request('GET', path)
    resp = conn.getresponse()
    body = resp.read(262144)
    conn.close()
except OSError as exc:
    sys.exit(f'could not reach {url}: {exc}')
if resp.status != 200 or b'repomd' not in body:
    sys.exit(f'{url} returned HTTP {resp.status} without repomd metadata')
PY
); then
    fail "Local Amazon Linux 2023 mirror is not serving ${repomd_url} (${probe_err}). Run in a mirror or provider session and activate ${profile} with --mirror-default or workspace .hull-mirrors.json (see README.md)."
fi

token=$(python3 -I -c 'import uuid; print(uuid.uuid4())')
container_name="al2023-dnf-mirror-smoke-$token"
netnone_name="al2023-dnf-netnone-smoke-$token"
container_id=''

cleanup() {
    local status=$?
    if ! timeout 30 podman rm --force --ignore --time 5 "${container_id:-$container_name}" "$netnone_name" >/dev/null 2>&1; then
        printf 'al2023-dnf mirror smoke test: could not remove smoke container(s)\n' >&2
        if (( status == 0 )); then
            status=1
        fi
    fi
    if (( status == 0 )); then
        printf 'Amazon Linux 2023 DNF mirror smoke test passed (%s via %s).\n' "$pkg" "$profile"
    fi
    exit "$status"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

container_id=$(timeout 60 podman create --name "$container_name" --pull=never --network=host \
    --entrypoint /bin/sh "$image" -c 'sleep 300') \
    || fail 'Could not create the Amazon Linux 2023 mirror smoke container.'
timeout 60 podman start "$container_id" >/dev/null \
    || fail 'Could not start the Amazon Linux 2023 mirror smoke container.'

# Amazon Linux 2023's dnf.conf sets skip_if_unavailable=True: without the
# per-repository override, dnf skips an unreachable mirror and exits 0.
timeout 180 podman exec "$container_id" dnf -y --disablerepo='*' \
    --repofrompath="m-al2023,${repo_url}" \
    --enablerepo=m-al2023 \
    --setopt=m-al2023.skip_if_unavailable=False \
    --setopt=m-al2023.gpgcheck=1 \
    --setopt=m-al2023.gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-amazon-linux-2023 \
    install -- "$pkg" \
    || fail "DNF gpgcheck=1 install of $pkg failed through $repo_url."

timeout 30 podman exec "$container_id" rpm -q -- "$pkg" >/dev/null \
    || fail "Package $pkg was not installed inside the disposable container."

# Isolation holds only when dnf could not connect: exit 0 means the container
# reached the mirror, and any other failure proves nothing about isolation.
netnone_status=0
netnone_out=$(timeout 60 podman run --rm --name "$netnone_name" --pull=never --network=none \
    --entrypoint dnf "$image" -y --disablerepo='*' \
    --repofrompath="m-al2023,${repo_url}" \
    --enablerepo=m-al2023 \
    --setopt=m-al2023.skip_if_unavailable=False \
    --setopt=m-al2023.gpgcheck=1 \
    --setopt=m-al2023.gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-amazon-linux-2023 \
    makecache 2>&1) || netnone_status=$?
if (( netnone_status == 0 )); then
    fail "Container with --network=none unexpectedly reached the local mirror ($repo_url)."
fi
if ! grep -qE "Curl error \(7\)|Could not connect|Couldn't connect|Failed to connect" <<<"$netnone_out"; then
    fail "The --network=none isolation probe failed without a connection error (status $netnone_status): $(tail -n 5 <<<"$netnone_out")"
fi
