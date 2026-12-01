#!/usr/bin/env bash
# Build localhost/al2023-systemd:<version> with the operator's rootless Podman
# engine (directly on Linux/WSL2, or inside the running Podman Machine on
# macOS), then write its sandbox toolchain recipe and companion Amazon Linux
# 2023 split-CDN RPM mirror profile outside the kit (README.md, Operators).
#
# Usage: ./build.sh [OPTIONS]
#
#   --arch ARCH          target Linux architecture: x86_64 or aarch64
#                        (default: host architecture; amd64/x64/arm64 normalized;
#                        full builds require the native architecture)
#   --machine NAME       Podman Machine name on macOS
#                        (default: $SANDBOX_CONTAINER_MACOS_MACHINE or
#                        podman-machine-default; macOS only)
#   --recipe-dir DIR     where to write al2023-systemd-<version>.json and the
#                        mirror profile
#                        (default: ${XDG_CONFIG_HOME:-$HOME/.config}/al2023-systemd-toolchain)
#   --ca-bundle FILE     CA bundle that verifies the build's downloads
#                        (default: the system bundle on Linux, or the Podman
#                        Machine's system bundle on macOS)
#   --mirror-name NAME   installed mirror profile name (default: al2023)
#   --mirror-default     set "default": true on the installed mirror profile
#                        (default: false)
#   --mirror-only        install only the AL2023 mirror profile without running
#                        Podman or rebuilding the image
#   --no-mirror          build and write only al2023-systemd-<version>.json
#                        (build.ps1 and macOS delegation use this inside the machine)
#   --no-register-hint   omit installed paths and registration commands
#   -h, --help           show this help text
#
# Building the image needs network access to public ECR and the Amazon Linux
# 2023 RPM repository; --mirror-only needs neither Podman nor network access.
# The script never changes the sandbox toolchain or mirror libraries: it prints
# separate commands to register al2023-systemd and optionally the mirror profile.
set -Eeuo pipefail

TOOL='al2023-systemd'
VERSION='1.0.0'
IMAGE="localhost/$TOOL:$VERSION"
CA_CANDIDATES=(/etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt)
CONTAINER_FILE_TYPE='container_file_t'
WRAPPERS='sandbox-container, claude-container, codex-container, opencode-container, pi-container or antigravity-container'

die() { printf 'build.sh: %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,/^[^#]/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"
}

kit=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
default_config_root=${XDG_CONFIG_HOME:-${HOME:+$HOME/.config}}
recipe_dir=${default_config_root:+$default_config_root/al2023-systemd-toolchain}
arch=''
machine=''
machine_set=false
ca_bundle=''
mirror_name='al2023'
mirror_name_set=false
mirror_default=false
mirror_only=false
no_mirror=false
register_hint=true

while (($#)); do
    case "$1" in
        --arch) (($# >= 2)) || die '--arch needs an architecture (x86_64 or aarch64)'; arch=$2; shift 2 ;;
        --machine) (($# >= 2)) || die '--machine needs a Podman Machine name'; machine=$2; machine_set=true; shift 2 ;;
        --recipe-dir) (($# >= 2)) || die '--recipe-dir needs a directory'; recipe_dir=$2; shift 2 ;;
        --ca-bundle) (($# >= 2)) || die '--ca-bundle needs a file'; ca_bundle=$2; shift 2 ;;
        --mirror-name) (($# >= 2)) || die '--mirror-name needs a profile name'; mirror_name=$2; mirror_name_set=true; shift 2 ;;
        --mirror-default) mirror_default=true; shift ;;
        --mirror-only) mirror_only=true; shift ;;
        --no-mirror) no_mirror=true; shift ;;
        --no-register-hint) register_hint=false; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1 (see ./build.sh --help)" ;;
    esac
done

[[ -n "$recipe_dir" ]] || die 'cannot determine default recipe directory (HOME and XDG_CONFIG_HOME are unset); pass --recipe-dir DIR'

if [[ "$mirror_only" == true && "$no_mirror" == true ]]; then
    die '--mirror-only and --no-mirror cannot be combined'
fi
if [[ "$no_mirror" == true && ( "$mirror_name_set" == true || "$mirror_default" == true ) ]]; then
    die '--no-mirror cannot be combined with --mirror-name or --mirror-default'
fi

if [[ "$(id -u)" == 0 ]]; then
    die 'run build.sh as your own user: the sandbox needs a rootless engine, and root builds into the rootful one and writes to its own configuration directory'
fi

command -v python3 >/dev/null || die 'python3 is not installed; the sandbox wrappers need it on this host too'

host_os=$(uname -s)
host_arch=$(uname -m)

if [[ "$host_os" != 'Darwin' ]]; then
    if [[ "$machine_set" == true ]]; then
        die '--machine is only supported on macOS (Podman Machine)'
    fi
else
    machine=${machine:-${SANDBOX_CONTAINER_MACOS_MACHINE:-podman-machine-default}}
    if [[ ! "$machine" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$ ]]; then
        die "invalid --machine name: $machine"
    fi
fi

run_python_stage() {
    local mode=$1
    local image_id=${2:-}
    python3 -I - \
        "$mode" \
        "$kit" \
        "$recipe_dir" \
        "$TOOL" \
        "$VERSION" \
        "$IMAGE" \
        "$image_id" \
        "$host_arch" \
        "$arch" \
        "$mirror_name" \
        "$mirror_default" \
        "$mirror_only" \
        "$no_mirror" \
        "$register_hint" \
        "$WRAPPERS" <<'PY'
import json
import os
from pathlib import Path
import re
import shlex
import stat
import sys
import tempfile

(
    mode,
    kit_arg,
    recipe_dir_arg,
    tool,
    version,
    image_ref,
    image_id,
    host_arch_arg,
    arch_arg,
    mirror_name,
    mirror_default_arg,
    mirror_only_arg,
    no_mirror_arg,
    register_hint_arg,
    wrappers,
) = sys.argv[1:]

mirror_default = mirror_default_arg == 'true'
mirror_only = mirror_only_arg == 'true'
no_mirror = no_mirror_arg == 'true'
register_hint = register_hint_arg == 'true'

DEFAULT_MIRROR_NAME = 'al2023'
ARCH_MAP = {
    'x86_64': 'x86_64',
    'amd64': 'x86_64',
    'x64': 'x86_64',
    'aarch64': 'aarch64',
    'arm64': 'aarch64',
}
NAME_RE = re.compile(r'[a-z0-9][a-z0-9._-]{0,63}')
VERSION_RE = re.compile(r'[A-Za-z0-9][A-Za-z0-9._+-]{0,63}')
MAX_PROFILE_BYTES = 65536


def die(message):
    print(f'build.sh: {message}', file=sys.stderr)
    sys.exit(1)


def is_same_or_inside(path, root):
    return path == root or root in path.parents


def check_target_not_symlink(target):
    resolved = target.resolve(strict=False)
    for candidate in (target, resolved):
        if os.path.lexists(candidate):
            linfo = os.lstat(candidate)
            if stat.S_ISLNK(linfo.st_mode):
                die(f'recipe directory {target} must not be a symlink; choose a real directory')
            info = os.stat(candidate)
            if not stat.S_ISDIR(info.st_mode):
                die(f'recipe directory {target} exists and is not a directory')


def check_trusted_dir(target):
    """Mirror sandbox-container/setup/common.py:trusted() before building or writing files."""
    uid = os.getuid()
    resolved = target.resolve(strict=False)
    for candidate in (target, *target.parents, resolved, *resolved.parents):
        if os.path.lexists(candidate):
            linfo = os.lstat(candidate)
            if stat.S_ISLNK(linfo.st_mode):
                if linfo.st_uid not in (0, uid):
                    die(f'unsafe symlink in recipe directory path: {candidate}')
                if not candidate.exists():
                    die(f'broken symlink in recipe directory path: {candidate}')
            info = os.stat(candidate)
            if candidate == target or candidate == resolved:
                if stat.S_ISLNK(linfo.st_mode):
                    die(f'recipe directory {target} must not be a symlink; choose a real private directory')
                if not stat.S_ISDIR(info.st_mode):
                    die(f'recipe directory {target} exists and is not a directory')
                if info.st_uid != uid:
                    die(f'recipe directory {target} is not owned by your user; choose another --recipe-dir')
            elif info.st_uid not in (0, uid):
                die(f'unsafe ancestor directory {candidate}: not owned by your user or root; choose another --recipe-dir')
            if info.st_mode & 0o022:
                die(f'unsafe directory permissions on {candidate} ({oct(stat.S_IMODE(info.st_mode))}): '
                    'sandbox --container-mirror requires ancestors not writable by group or others '
                    f'(fix with chmod 700 {shlex.quote(str(candidate))} or pass --recipe-dir)')


def write_atomic(directory, filename, data):
    fd, tmp_path = tempfile.mkstemp(prefix=f'.{filename}.', dir=str(directory))
    try:
        with os.fdopen(fd, 'wb') as handle:
            handle.write(data)
        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, str(directory / filename))
    except BaseException:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


if '\n' in recipe_dir_arg or '\r' in recipe_dir_arg:
    die('recipe directory path must not contain newlines')

kit = Path(kit_arg).resolve(strict=True)
if not recipe_dir_arg.startswith('/'):
    recipe_dir_abs = Path(os.path.abspath(recipe_dir_arg))
else:
    recipe_dir_abs = Path(os.path.normpath(recipe_dir_arg))
recipe_dir_resolved = recipe_dir_abs.resolve(strict=False)

# Installed files must stay outside the kit: the sandbox refuses inputs inside
# a session's writable mounts, and the kit must not become a workspace.
if is_same_or_inside(recipe_dir_abs, kit) or is_same_or_inside(recipe_dir_resolved, kit):
    die(f'the recipe directory {recipe_dir_abs} is inside the kit; the sandbox refuses recipes inside '
        "a session's writable mounts, so choose a directory outside it (--recipe-dir)")

# Discover supported architectures from the reviewed mirror profiles.
mirrors_dir = kit / 'mirrors'
available_arches = sorted(
    path.name[len(f'{DEFAULT_MIRROR_NAME}.'):-len('.json')]
    for path in mirrors_dir.glob(f'{DEFAULT_MIRROR_NAME}.*.json')
    if path.is_file()
)
if not available_arches:
    die(f'no reviewed {DEFAULT_MIRROR_NAME} mirror profile found under {mirrors_dir}')

host_arch = ARCH_MAP.get(host_arch_arg.lower())
raw_arch = arch_arg or host_arch_arg
selected_arch = ARCH_MAP.get(raw_arch.lower())
if selected_arch is None:
    die(f'unsupported architecture {raw_arch!r}; use one of: {", ".join(available_arches)}')
if selected_arch not in available_arches:
    die(f'no reviewed Amazon Linux 2023 mirror profile for architecture {selected_arch}; '
        f'available: {", ".join(available_arches)} (see README.md)')
if not mirror_only and arch_arg and host_arch is not None and selected_arch != host_arch:
    die(f'--arch {selected_arch} does not match host architecture {host_arch}; '
        "omit --arch to build natively or use --mirror-only to install another architecture's mirror profile")

# Determine registration directory before building or writing.
register_dir = kit
kit_parent = kit.parent
if kit_parent == Path('/') or is_same_or_inside(recipe_dir_abs, kit_parent) or is_same_or_inside(recipe_dir_resolved, kit_parent):
    register_dir = kit / 'tests'
    if not register_dir.is_dir():
        die(f'the kit has no tests directory ({register_dir}); clone the kit again')

source_mirror = mirrors_dir / f'{DEFAULT_MIRROR_NAME}.{selected_arch}.json'
try:
    mirror_raw_bytes = source_mirror.read_bytes()
    mirror_obj = json.loads(mirror_raw_bytes.decode('utf-8'))
except (OSError, UnicodeDecodeError, ValueError) as error:
    die(f'cannot read {source_mirror}: {error}')
if not isinstance(mirror_obj, dict) or mirror_obj.get('name') != DEFAULT_MIRROR_NAME:
    die(f'{source_mirror} does not name the mirror profile {DEFAULT_MIRROR_NAME}')
mirror_revision = mirror_obj.get('revision')
if not isinstance(mirror_revision, str) or not VERSION_RE.fullmatch(mirror_revision):
    die(f'{source_mirror} has no usable revision: {mirror_revision!r}')
upstreams = mirror_obj.get('upstreams')
if not isinstance(upstreams, list) or not upstreams:
    die(f'{source_mirror} defines no upstreams')
default_mirror_filename = f'{DEFAULT_MIRROR_NAME}-mirror-{mirror_revision}.json'

mirror_bytes = None
mirror_filename = None
if not no_mirror:
    if not NAME_RE.fullmatch(mirror_name):
        die(f'invalid --mirror-name {mirror_name!r}: must match [a-z0-9][a-z0-9._-]{{0,63}}')

    if mirror_name == DEFAULT_MIRROR_NAME and not mirror_default:
        mirror_bytes = mirror_raw_bytes
    else:
        updated_mirror = dict(mirror_obj)
        updated_mirror['name'] = mirror_name
        updated_mirror['default'] = mirror_default
        mirror_bytes = (json.dumps(updated_mirror, indent=2) + '\n').encode('utf-8')
    if len(mirror_bytes) > MAX_PROFILE_BYTES:
        die('mirror profile exceeds the 64 KiB sandbox limit')
    mirror_filename = f'{mirror_name}-mirror-{mirror_revision}.json'

    check_trusted_dir(recipe_dir_abs)
else:
    check_target_not_symlink(recipe_dir_abs)

if mode == 'preflight':
    print(selected_arch)
    print(recipe_dir_abs)
    sys.exit(0)

# Create output directory privately (0700) when installing a mirror profile so
# sandbox --container-mirror add trusted() checks succeed.
if not no_mirror:
    old_umask = os.umask(0o077)
    try:
        recipe_dir_abs.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(recipe_dir_abs, 0o700)
    finally:
        os.umask(old_umask)
else:
    recipe_dir_abs.mkdir(parents=True, exist_ok=True)

recipe_filename = f'{tool}-{version}.json'
recipe_path = None
if mode == 'write-macos':
    recipe_path = recipe_dir_abs / recipe_filename
elif not mirror_only:
    recipe_obj = {
        'schema': 2,
        'name': tool,
        'version': version,
        'default': False,
        'images': [
            {
                'local': image_id,
                'name': image_ref,
            }
        ],
        'registries': [DEFAULT_MIRROR_NAME],
        'check': [
            'podman',
            'run',
            '--rm',
            '--network=none',
            '--pull=never',
            '--entrypoint',
            '/bin/sh',
            image_ref,
            '-ec',
            '. /etc/os-release && test "$ID" = amzn && test "$VERSION_ID" = 2023 && test -x /sbin/init && systemctl --version',
        ],
        'notes': [
            'Amazon Linux 2023 systemd target for end-to-end service tests.',
            'Start the registered image with podman run --detach --systemd=always --network=none --pull=never IMAGE.',
            f'In mirror or provider mode, enable Amazon Linux 2023 DNF downloads with --container-mirror add <file> (for example {default_mirror_filename} from al2023-systemd-toolchain) and select it via default or .sandbox-mirrors.json.',
        ],
    }
    recipe_bytes = (json.dumps(recipe_obj, indent=2) + '\n').encode('utf-8')
    write_atomic(recipe_dir_abs, recipe_filename, recipe_bytes)
    recipe_path = recipe_dir_abs / recipe_filename

mirror_path = None
if not no_mirror:
    write_atomic(recipe_dir_abs, mirror_filename, mirror_bytes)
    mirror_path = recipe_dir_abs / mirror_filename

image_hex = image_id[7:] if image_id.startswith('sha256:') else image_id
if mirror_only:
    print(f'\nInstalled the {mirror_name} Amazon Linux 2023 RPM mirror profile ({selected_arch}; skipped image build: --mirror-only).')
elif no_mirror:
    print(f'\nBuilt {image_ref} ({selected_arch}; image ID {image_hex}).')
else:
    print(f'\nBuilt {image_ref} ({selected_arch}; image ID {image_hex})')
    print(f'and installed the {mirror_name} Amazon Linux 2023 RPM mirror profile.')

if register_hint:
    if recipe_path is not None:
        print(f'Recipe ({tool}): {recipe_path}')
    if mirror_path is not None:
        print(f'Mirror profile: {mirror_path}')
    if recipe_path is not None:
        print(f'\nRegister the toolchain with any sandbox wrapper ({wrappers}), for example:\n')
        print(f'  cd {shlex.quote(str(register_dir))} && sandbox-container --container-toolchain add {shlex.quote(str(recipe_path))}')
    if mirror_path is not None:
        if recipe_path is not None:
            print('\nOptionally register and verify the Amazon Linux 2023 RPM mirror profile (for mirror or provider mode):\n')
        else:
            print(f'\nRegister and verify the Amazon Linux 2023 RPM mirror profile with any sandbox wrapper ({wrappers}), for example:\n')
        print(f'  cd {shlex.quote(str(register_dir))} && sandbox-container --container-mirror add {shlex.quote(str(mirror_path))}')
        print(f'  sandbox-container --container-mirror verify {shlex.quote(mirror_name)}')
        if not mirror_default:
            print(f'\nNote: {tool} is image-only (default: false), so activate {mirror_name} with --mirror-default '
                  f'or workspace .sandbox-mirrors.json ({{"profiles": [{json.dumps(mirror_name)}]}}).')
    print('\nRun registration commands as printed, not from ~: the wrappers refuse files inside the directory they run from.')
    if recipe_path is not None:
        print('Close running sessions that have a container engine before replacing an installed image toolchain.')
PY
}

if [[ "$mirror_only" == true ]]; then
    run_python_stage write ''
    exit 0
fi

# Validate architecture, recipe directory, mirror profile, and trusted() ancestors before building.
preflight_out=$(run_python_stage preflight '')
selected_arch=${preflight_out%%$'\n'*}
recipe_dir_abs=${preflight_out#*$'\n'}

if [[ "$host_os" == 'Darwin' ]]; then
    ca_bundle_abs=''
    if [[ -n "$ca_bundle" ]]; then
        [[ -f "$ca_bundle" && -r "$ca_bundle" ]] || die "cannot read the CA bundle $ca_bundle"
        ca_bundle_abs=$(python3 -I -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$ca_bundle")
    fi

    command -v podman >/dev/null || die 'podman is not installed; install Podman Desktop and create a rootless Podman Machine (README.md)'
    machine_json=$(env -u CONTAINER_HOST -u CONTAINER_CONNECTION -u DOCKER_HOST podman machine inspect "$machine" 2>/dev/null) \
        || die "cannot inspect Podman Machine $machine; start a rootless machine with podman machine start and retry"
    python3 -I - "$machine" "$machine_json" <<'PY' || exit 1
import json
import sys

name, raw = sys.argv[1], sys.argv[2]
try:
    data = json.loads(raw)
except ValueError:
    print(f'build.sh: Podman returned invalid metadata for machine {name}', file=sys.stderr)
    sys.exit(1)
if not isinstance(data, list) or not data or not isinstance(data[0], dict):
    print(f'build.sh: Podman returned unexpected metadata for machine {name}', file=sys.stderr)
    sys.exit(1)
entry = data[0]
state = entry.get('State') or 'missing'
if state != 'running':
    print(f'build.sh: Podman Machine {name} is {state}; start it with podman machine start {name}', file=sys.stderr)
    sys.exit(1)
if entry.get('Rootful') is not False:
    print(f'build.sh: Podman Machine {name} must use rootless Podman', file=sys.stderr)
    sys.exit(1)
PY

    recipe_target="$recipe_dir_abs/$TOOL-$VERSION.json"
    before_sig=$(python3 -I - "$recipe_target" <<'PY'
import os, sys
p = sys.argv[1]
if os.path.isfile(p):
    st = os.stat(p)
    print(f'{st.st_ino}:{st.st_mtime_ns}')
PY
)
    guest_cmd=$(python3 -I - "$kit/build.sh" "$selected_arch" "$recipe_dir_abs" "$ca_bundle_abs" <<'PY'
import shlex, sys
script_path, arch_val, out_dir, ca_val = sys.argv[1:]
args = ['bash', script_path, '--arch', arch_val, '--recipe-dir', out_dir, '--no-mirror', '--no-register-hint']
if ca_val:
    args.extend(['--ca-bundle', ca_val])
print(shlex.join(args))
PY
)
    printf 'Running build.sh in the Podman Machine %s...\n' "$machine"
    if ! env -u CONTAINER_HOST -u CONTAINER_CONNECTION -u DOCKER_HOST podman machine ssh "$machine" "$guest_cmd"; then
        die "the build in Podman Machine $machine failed; ensure $kit and $recipe_dir_abs are shared with the machine (see README.md)"
    fi

    image_id=$(python3 -I - "$recipe_target" "$before_sig" "$TOOL" <<'PY'
import json, os, re, sys
p, before, tool = sys.argv[1:]
if not os.path.isfile(p):
    print(f'build.sh: build finished in Podman Machine, but {p} was not written (ensure the path is shared with the machine)', file=sys.stderr)
    sys.exit(1)
st = os.stat(p)
after = f'{st.st_ino}:{st.st_mtime_ns}'
if after == before:
    print(f'build.sh: build finished in Podman Machine, but {p} was not updated', file=sys.stderr)
    sys.exit(1)
try:
    obj = json.loads(open(p, encoding='utf-8').read())
    local_id = obj['images'][0]['local']
except Exception as exc:
    print(f'build.sh: cannot verify generated recipe {p}: {exc}', file=sys.stderr)
    sys.exit(1)
if obj.get('name') != tool or not isinstance(local_id, str) or not re.fullmatch(r'sha256:[0-9a-f]{64}', local_id):
    print(f'build.sh: generated recipe {p} has an invalid image ID', file=sys.stderr)
    sys.exit(1)
print(local_id)
PY
) || exit 1

    run_python_stage write-macos "$image_id"
    exit 0
fi

# On Linux/WSL2 (including inside a Podman Machine guest), the image must land
# in the storage where the sandbox's toolchain command looks for local images:
# the operator's own rootless engine on this host.
command -v podman >/dev/null || die 'podman is not installed; install rootless Podman first (README.md)'
if [[ -n "${CONTAINER_CONNECTION:-}" ]]; then
    die "CONTAINER_CONNECTION selects the remote connection $CONTAINER_CONNECTION; the sandbox uses the local" \
        'rootless engine, so unset it'
fi
if [[ -n "${CONTAINER_HOST:-}" && "${CONTAINER_HOST}" != unix://* ]]; then
    die "CONTAINER_HOST names the remote engine $CONTAINER_HOST; the sandbox uses the local rootless engine," \
        'so unset it or use a unix:// socket on this host'
fi
rootless=$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null) \
    || die 'podman info failed; check that rootless Podman works (podman info)'
[[ "$rootless" == true ]] || die 'the Podman engine is rootful; the sandbox needs a rootless engine'

selinux_raw=$(podman info --format '{{.Host.Security.SELinuxEnabled}}' 2>/dev/null) \
    || die 'podman info failed while checking SELinux state'
case "$selinux_raw" in
    true) selinux_enabled=1 ;;
    false) selinux_enabled=0 ;;
    *) die "podman info reported an unverifiable SELinux state: ${selinux_raw:-<empty>}" ;;
esac

if [[ -z "$ca_bundle" ]]; then
    for candidate in "${CA_CANDIDATES[@]}"; do
        if [[ -f "$candidate" ]]; then
            ca_bundle=$candidate
            break
        fi
    done
    [[ -n "$ca_bundle" ]] || die "no CA bundle found in ${CA_CANDIDATES[*]}; pass --ca-bundle FILE"
fi
[[ -f "$ca_bundle" && -r "$ca_bundle" ]] || die "cannot read the CA bundle $ca_bundle"

container_accessible() {
    local context options
    context=$(stat -c '%C' -- "$1" 2>/dev/null) || context=''
    [[ "$context" =~ ^[^:]+:[^:]+:$CONTAINER_FILE_TYPE:s0$ ]] && return 0
    command -v findmnt >/dev/null || return 1
    options=$(findmnt -n -o OPTIONS -T "$1" 2>/dev/null) || return 1
    [[ "$options" != *$'\n'* && ",$options," == *,context=* ]]
}

label_new_directory() {
    container_accessible "$1" && return 0
    chcon -t "$CONTAINER_FILE_TYPE" -l s0 -- "$1" \
        || die "cannot give the new build CA stage directory the container label on this SELinux host: $1"
}

build_ca_stage=''
cleanup_build_ca() {
    if [[ -n "$build_ca_stage" && -d "$build_ca_stage" ]]; then
        rm -rf -- "$build_ca_stage"
    fi
}
trap cleanup_build_ca EXIT
trap 'cleanup_build_ca; exit 130' INT
trap 'cleanup_build_ca; exit 143' TERM
trap 'cleanup_build_ca; exit 129' HUP

build_ca_stage=$(umask 077; mktemp -d) \
    || die 'cannot create a private build CA stage directory'
if (( selinux_enabled )); then
    label_new_directory "$build_ca_stage"
fi
staged_ca="$build_ca_stage/build-ca.pem"
(umask 077; cat -- "$ca_bundle" >"$staged_ca" && chmod 0400 -- "$staged_ca") \
    || die "cannot stage the CA bundle: $ca_bundle"

printf 'Building %s (%s) from the locked Amazon Linux 2023 repository...\n' "$IMAGE" "$selected_arch"
podman build \
    --secret "id=build-ca,src=$staged_ca" \
    --tag "$IMAGE" \
    --file "$kit/Containerfile" \
    "$kit"

cleanup_build_ca
build_ca_stage=''

raw_id=$(podman image inspect --format '{{.Id}}' "$IMAGE") || die "cannot inspect $IMAGE after the build"
[[ "$raw_id" =~ ^(sha256:)?[0-9a-f]{64}$ ]] || die "Podman did not return a full image ID for $IMAGE: $raw_id"
image_id="sha256:${raw_id#sha256:}"

run_python_stage write "$image_id"
