"""Host unit tests for al2023-systemd-toolchain mirror profile and build.sh."""

import atexit
import http.server
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import unittest

ROOT = Path(__file__).resolve().parents[1]
KIT = 'al2023-systemd-toolchain'
VERSION = (ROOT / 'VERSION').read_text(encoding='utf-8').strip()
MAINTAINERS = '\n## Maintainers: working from a clone\n'
# The Hull wrappers that the registration hint of both build scripts names.
WRAPPERS = 'hull-core, hull-amber, hull-cobalt, hull-jade, hull-opal, hull-quartz or hull-slate'
BUILD_SH = ROOT / 'build.sh'
CONTAINERFILE = ROOT / 'Containerfile'
MIRROR_PROFILE = ROOT / 'mirrors/al2023.x86_64.json'
MIRROR_ARM64_PROFILE = ROOT / 'mirrors/al2023.aarch64.json'
AL2023_RELEASE = '2023.12.20261219'
AL2023_GUID = '1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76'
AL2023_CORE_URL = f'https://cdn.amazonlinux.com/al2023/core/guids/{AL2023_GUID}/x86_64/'
AL2023_ARM64_CORE_URL = f'https://cdn.amazonlinux.com/al2023/core/guids/{AL2023_GUID}/aarch64/'
AL2023_BLOBSTORE_URL = 'https://cdn.amazonlinux.com/al2023/blobstore/'
SAMPLE_IMAGE_HEX = 'a' * 64
SAMPLE_IMAGE_ID = f'sha256:{SAMPLE_IMAGE_HEX}'


def path_is_trusted(path):
    """Return True when path and every existing ancestor satisfy sandbox trusted()."""
    uid = os.getuid()
    resolved = path.resolve(strict=False)
    for candidate in (path, *path.parents, resolved, *resolved.parents):
        if not os.path.lexists(candidate):
            continue
        info = os.stat(candidate)
        if info.st_uid not in (0, uid) or (info.st_mode & 0o022):
            return False
    return True


def trusted_temp_root():
    """Find a writable directory with trusted ancestors, or return None."""
    candidates = []
    for var in ('AL2023_TOOLCHAIN_TEST_TMPDIR', 'HULL_TEST_TMPDIR'):
        value = os.environ.get(var, '').strip()
        if value:
            candidates.append(Path(value))
    home = Path.home()
    candidates.extend([home / '.cache', home, Path(tempfile.gettempdir())])
    for candidate in candidates:
        try:
            candidate.mkdir(mode=0o700, parents=True, exist_ok=True)
        except OSError:
            continue
        if candidate.is_dir() and os.access(candidate, os.W_OK | os.X_OK) and path_is_trusted(candidate):
            return candidate
    return None


_ASSEMBLED_REFERENCES = {}


def _resolve_reference_tree(checkout):
    """Return an assembled hull-core tree when checkout is the hull monorepo."""
    if (checkout / 'agent' / 'profile.json').is_file():
        return checkout
    if not (
        (checkout / 'tools' / 'assemble.py').is_file()
        and (checkout / 'products' / 'hull-core' / 'agent' / 'profile.json').is_file()
    ):
        return checkout
    key = str(checkout.resolve())
    cached = _ASSEMBLED_REFERENCES.get(key)
    if cached is not None and (cached / 'agent' / 'profile.json').is_file():
        return cached
    dest = Path(tempfile.mkdtemp(prefix='hull-ref-'))
    os.chmod(dest, 0o700)
    atexit.register(shutil.rmtree, dest, True)
    subprocess.run(
        [sys.executable, '-I', str(checkout / 'tools' / 'assemble.py'), 'build', 'hull-core', '--output', str(dest)],
        check=True,
        capture_output=True,
        text=True,
    )
    tree = dest / 'hull-core'
    _ASSEMBLED_REFERENCES[key] = tree
    return tree


def find_sandbox_container():
    """Locate sibling hull checkout for real cross-validation, if present."""
    override = os.environ.get('HULL_REFERENCE_DIR', '').strip()
    candidates = [Path(override)] if override else []
    candidates.append(ROOT.parent / 'hull')
    for candidate in candidates:
        if (candidate / 'setup/toolchains.py').is_file() and (candidate / 'setup/mirrors.py').is_file():
            return _resolve_reference_tree(candidate)
    return None


def make_fake_podman(
    work,
    *,
    rootless='true',
    selinux='false',
    build_rc=0,
    inspect_id=SAMPLE_IMAGE_ID,
    inspect_rc=0,
    capture_secret=False,
):
    """Create a mock podman binary and dummy CA bundle inside work."""
    fake_bin = work / 'fake-bin'
    fake_bin.mkdir(mode=0o700, exist_ok=True)
    log_file = work / 'podman.log'
    secret_log = work / 'secret-check.json'
    for f in (log_file, secret_log):
        if f.exists():
            f.unlink()
    podman = fake_bin / 'podman'
    secret_snippet = ''
    if capture_secret:
        secret_snippet = (
            '    for arg in "$@"; do\n'
            '      case "$arg" in\n'
            '        id=build-ca,src=*)\n'
            '          src=${arg#id=build-ca,src=}\n'
            f'          python3 -c "import json, os, stat, sys; p = sys.argv[1]; d = os.path.dirname(p); '
            f'open(sys.argv[2], \'w\', encoding=\'utf-8\').write(json.dumps({{\'src\': p, \'dir\': d, '
            f'\'file_mode\': stat.S_IMODE(os.stat(p).st_mode), \'dir_mode\': stat.S_IMODE(os.stat(d).st_mode), '
            f'\'bytes\': open(p, \'rb\').read().decode(\'utf-8\')}}))" "$src" {str(secret_log)!r}\n'
            '          ;;\n'
            '      esac\n'
            '    done\n'
        )
    podman.write_text(
        '#!/usr/bin/env bash\n'
        'set -euo pipefail\n'
        f'printf "%s\\n" "$*" >> {str(log_file)!r}\n'
        'case "${1:-}" in\n'
        '  info)\n'
        '    case "$*" in\n'
        f'      *SELinuxEnabled*) echo {selinux!r}; exit 0 ;;\n'
        f'      *) echo {rootless!r}; exit 0 ;;\n'
        '    esac\n'
        '    ;;\n'
        '  build)\n'
        f'{secret_snippet}'
        f'    exit {build_rc}\n'
        '    ;;\n'
        f'  image) echo {inspect_id!r}; exit {inspect_rc} ;;\n'
        'esac\n'
        'exit 1\n',
        encoding='utf-8',
    )
    os.chmod(podman, 0o755)
    ca_file = work / 'ca.pem'
    ca_file.write_text('-----BEGIN CERTIFICATE-----\ntest\n-----END CERTIFICATE-----\n', encoding='utf-8')
    return fake_bin, log_file, ca_file


class ContainerfileAndMirrorTests(unittest.TestCase):
    def test_al2023_mirror_profiles_are_reviewed_split_cdn_schema_1(self):
        for path, arch, core_url in (
            (MIRROR_PROFILE, 'x86_64', AL2023_CORE_URL),
            (MIRROR_ARM64_PROFILE, 'aarch64', AL2023_ARM64_CORE_URL),
        ):
            with self.subTest(mirror=path.name):
                profile = json.loads(path.read_text(encoding='utf-8'))
                self.assertEqual(profile, {
                    'schema': 1,
                    'name': 'al2023',
                    'revision': f'{AL2023_RELEASE}-{arch}',
                    'default': False,
                    'upstreams': [
                        {
                            'id': 'core',
                            'ecosystem': 'rpm',
                            'base_url': core_url,
                            'layout': 'al2023-cdn',
                            'artifact_bases': [
                                {'base_url': AL2023_BLOBSTORE_URL},
                            ],
                        }
                    ],
                })
                self.assertNotIn('addresses', profile)

    def test_mirror_revision_matches_containerfile_release_lock_and_containerignore(self):
        cf_text = CONTAINERFILE.read_text(encoding='utf-8')
        rel_match = re.search(r'--releasever=([0-9.]+)', cf_text)
        sys_match = re.search(r"system-release\)\"\s*=\s*([0-9.]+)", cf_text)
        self.assertIsNotNone(rel_match)
        self.assertIsNotNone(sys_match)
        self.assertEqual(rel_match.group(1), sys_match.group(1))
        for mirror_path in (MIRROR_PROFILE, MIRROR_ARM64_PROFILE):
            profile = json.loads(mirror_path.read_text(encoding='utf-8'))
            self.assertTrue(profile['revision'].startswith(rel_match.group(1) + '-'))

        ignore_lines = [line.strip() for line in (ROOT / '.containerignore').read_text(encoding='utf-8').splitlines()]
        self.assertIn('mirrors', ignore_lines)

    def test_repo_text_files_use_lf_and_no_bom(self):
        patterns = ('.gitignore', '.gitattributes', '.containerignore', 'Containerfile',
                    'build.sh', 'build.ps1', 'README.md', 'mirrors/*.json',
                    'tests/*.py', 'tests/*.sh', 'tests/*.ps1')
        checked = 0
        for pattern in patterns:
            for path in sorted(ROOT.glob(pattern)):
                if not path.is_file():
                    continue
                checked += 1
                raw = path.read_bytes()
                self.assertNotIn(b'\r', raw, f'CRLF found in {path.relative_to(ROOT)}')
                self.assertFalse(raw.startswith(b'\xef\xbb\xbf'), f'UTF-8 BOM found in {path.relative_to(ROOT)}')
        self.assertGreaterEqual(checked, 7)


class BuildShTests(unittest.TestCase):
    def setUp(self):
        self.trusted_root = trusted_temp_root()
        if self.trusted_root is not None:
            self.tmp = tempfile.TemporaryDirectory(prefix='al2023-tc-test-', dir=str(self.trusted_root))
            self.addCleanup(self.tmp.cleanup)
            self.work = Path(self.tmp.name)
            os.chmod(self.work, 0o700)
        else:
            self.work = None

    def require_trusted_work(self):
        if self.work is None:
            self.skipTest('No private trusted temp root found; set AL2023_TOOLCHAIN_TEST_TMPDIR to a 0700 directory')
        return self.work

    def run_build(self, *args, script=BUILD_SH, env=None, cwd=None):
        run_env = dict(os.environ) if env is None else dict(env)
        return subprocess.run(
            ['bash', str(script), *args],
            cwd=str(cwd or script.parent),
            env=run_env,
            capture_output=True,
            text=True,
            timeout=30,
        )

    def base_env(self, home, fake_bin=None):
        path = os.environ.get('PATH', '/usr/bin:/bin')
        if fake_bin is not None:
            path = f'{fake_bin}:{path}'
        return {'PATH': path, 'HOME': str(home)}

    def test_help_exits_zero(self):
        result = self.run_build('--help')
        self.assertEqual(result.returncode, 0, result.stderr)
        for flag in ('--arch', '--machine', '--recipe-dir', '--ca-bundle', '--mirror-name',
                     '--mirror-default', '--mirror-only', '--no-mirror', '--no-register-hint'):
            self.assertIn(flag, result.stdout)

    def test_full_build_writes_recipe_and_mirror_in_0700_dir_with_separate_hints(self):
        work = self.require_trusted_work()
        home = work / 'home'
        home.mkdir(mode=0o700)
        fake_bin, log_file, ca_file = make_fake_podman(work, capture_secret=True)

        result = self.run_build('--ca-bundle', str(ca_file), env=self.base_env(home, fake_bin))
        self.assertEqual(result.returncode, 0, result.stderr)

        out_dir = home / '.config/al2023-systemd-toolchain'
        recipe_out = out_dir / 'al2023-systemd-1.1.0.json'
        mirror_out = out_dir / f'al2023-mirror-{AL2023_RELEASE}-x86_64.json'
        self.assertTrue(out_dir.is_dir())
        self.assertEqual(stat.S_IMODE(out_dir.stat().st_mode), 0o700)
        self.assertEqual(mirror_out.read_bytes(), MIRROR_PROFILE.read_bytes())
        self.assertEqual(
            sorted(p.name for p in out_dir.iterdir()),
            [f'al2023-mirror-{AL2023_RELEASE}-x86_64.json', 'al2023-systemd-1.1.0.json'],
        )

        recipe = json.loads(recipe_out.read_text(encoding='utf-8'))
        self.assertEqual(recipe['schema'], 2)
        self.assertEqual(recipe['name'], 'al2023-systemd')
        self.assertEqual(recipe['version'], '1.1.0')
        self.assertIs(recipe['default'], False)
        self.assertEqual(recipe['images'], [{'local': SAMPLE_IMAGE_ID, 'name': 'localhost/al2023-systemd:1.1.0'}])
        self.assertEqual(recipe['registries'], ['al2023'])
        self.assertTrue(all(0 < len(note) <= 300 for note in recipe['notes']))
        self.assertTrue(any('--hull-mirror add <file>' in note for note in recipe['notes']))

        calls = log_file.read_text(encoding='utf-8')
        self.assertNotIn(f'--secret id=build-ca,src={ca_file}', calls)
        self.assertIn('--secret id=build-ca,src=', calls)
        self.assertIn('/build-ca.pem', calls)
        self.assertIn('--tag localhost/al2023-systemd:1.1.0', calls)

        secret_info = json.loads((work / 'secret-check.json').read_text(encoding='utf-8'))
        self.assertEqual(secret_info['bytes'], ca_file.read_text(encoding='utf-8'))
        self.assertEqual(secret_info['file_mode'], 0o400)
        self.assertEqual(secret_info['dir_mode'], 0o700)
        self.assertFalse(Path(secret_info['dir']).exists(), 'CA stage dir was not cleaned up')

        tc_idx = result.stdout.find('--hull-toolchain add ' + str(recipe_out))
        mirror_idx = result.stdout.find('--hull-mirror add ' + str(mirror_out))
        self.assertGreater(tc_idx, -1)
        self.assertGreater(mirror_idx, tc_idx)
        self.assertIn('hull-core --hull-mirror verify al2023', result.stdout)
        self.assertIn('.hull-mirrors.json', result.stdout)

    def test_selinux_enforcing_labels_build_ca_stage_and_cleans_up_on_failure(self):
        work = self.require_trusted_work()
        out_dir = work / 'selinux-out'
        fake_bin, log_file, ca_file = make_fake_podman(work, selinux='true', capture_secret=True)
        chcon_log = work / 'chcon.log'

        # Case 1: unlabeled stage directory -> chcon called before podman build
        (fake_bin / 'stat').write_text('#!/bin/sh\necho "unconfined_u:object_r:user_tmp_t:s0"\n', encoding='utf-8')
        (fake_bin / 'findmnt').write_text('#!/bin/sh\necho "rw,relatime"\n', encoding='utf-8')
        (fake_bin / 'chcon').write_text(
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> {str(chcon_log)!r}\nexit 0\n', encoding='utf-8'
        )
        for tool in ('stat', 'findmnt', 'chcon'):
            os.chmod(fake_bin / tool, 0o755)

        res = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), '--no-register-hint',
                             env=self.base_env(work, fake_bin))
        self.assertEqual(res.returncode, 0, res.stderr)
        secret_info = json.loads((work / 'secret-check.json').read_text(encoding='utf-8'))
        chcon_calls = chcon_log.read_text(encoding='utf-8')
        self.assertIn(f'-t container_file_t -l s0 -- {secret_info["dir"]}', chcon_calls)
        self.assertFalse(Path(secret_info['dir']).exists())

        # Case 2: fixed context= mount -> chcon skipped
        chcon_log.unlink()
        (fake_bin / 'findmnt').write_text(
            '#!/bin/sh\necho "rw,context=system_u:object_r:container_file_t:s0"\n', encoding='utf-8'
        )
        res_ctx = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), '--no-register-hint',
                                 env=self.base_env(work, fake_bin))
        self.assertEqual(res_ctx.returncode, 0, res_ctx.stderr)
        self.assertFalse(chcon_log.exists(), 'chcon should not run on fixed-context mount')

        # Case 3: chcon failure aborts before podman build and cleans up stage dir
        log_file.unlink()
        (fake_bin / 'findmnt').write_text('#!/bin/sh\necho "rw,relatime"\n', encoding='utf-8')
        (fake_bin / 'chcon').write_text(
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> {str(chcon_log)!r}\nexit 1\n', encoding='utf-8'
        )
        res_fail = self.run_build('--recipe-dir', str(work / 'selinux-fail'), '--ca-bundle', str(ca_file),
                                  env=self.base_env(work, fake_bin))
        self.assertNotEqual(res_fail.returncode, 0)
        self.assertIn('container label', res_fail.stderr)
        self.assertNotIn('build ', log_file.read_text(encoding='utf-8'))
        failed_stage = chcon_log.read_text(encoding='utf-8').strip().split()[-1]
        self.assertFalse(Path(failed_stage).exists(), 'failed stage dir not cleaned up')

        # Case 4: unverifiable SELinux state fails before building
        fake_bin_bad, log_bad, ca_bad = make_fake_podman(work, selinux='maybe')
        res_bad = self.run_build('--recipe-dir', str(work / 'selinux-bad'), '--ca-bundle', str(ca_bad),
                                 env=self.base_env(work, fake_bin_bad))
        self.assertNotEqual(res_bad.returncode, 0)
        self.assertIn('SELinux', res_bad.stderr)
        self.assertNotIn('build ', log_bad.read_text(encoding='utf-8'))

    def test_aarch64_mirror_only_and_architecture_validation(self):
        work = self.require_trusted_work()
        for requested in ('aarch64', 'arm64'):
            with self.subTest(arch=requested):
                out_dir = work / f'arm-{requested}'
                res = self.run_build('--mirror-only', '--arch', requested, '--recipe-dir', str(out_dir),
                                     env=self.base_env(work))
                self.assertEqual(res.returncode, 0, res.stderr)
                mirror_out = out_dir / f'al2023-mirror-{AL2023_RELEASE}-aarch64.json'
                self.assertEqual(mirror_out.read_bytes(), MIRROR_ARM64_PROFILE.read_bytes())
                self.assertIn('(aarch64;', res.stdout)

        # Unsupported arch rejected before writing
        bad_dir = work / 'bad-arch'
        res_bad = self.run_build('--mirror-only', '--arch', 'riscv64', '--recipe-dir', str(bad_dir),
                                 env=self.base_env(work))
        self.assertNotEqual(res_bad.returncode, 0)
        self.assertIn('aarch64', res_bad.stderr)
        self.assertIn('x86_64', res_bad.stderr)
        self.assertFalse(bad_dir.exists())

        # Non-native --arch rejected on full build before invoking Podman
        fake_bin, log_file, ca_file = make_fake_podman(work)
        mismatch_dir = work / 'mismatch-arch'
        res_mis = self.run_build('--arch', 'aarch64', '--recipe-dir', str(mismatch_dir),
                                 '--ca-bundle', str(ca_file), env=self.base_env(work, fake_bin))
        self.assertNotEqual(res_mis.returncode, 0)
        self.assertIn('does not match host architecture', res_mis.stderr)
        self.assertFalse(log_file.exists())

        # --machine rejected on Linux
        res_mach = self.run_build('--machine', 'custom-vm', '--mirror-only', '--recipe-dir', str(bad_dir),
                                  env=self.base_env(work))
        self.assertNotEqual(res_mach.returncode, 0)
        self.assertIn('macOS', res_mach.stderr)

    def mac_fixture(self, work, machines):
        """Fake Darwin uname and a stateful fake podman (machine list/inspect/start/stop/ssh)."""
        home = work / 'mac-home'
        home.mkdir(mode=0o700)
        fake_bin = work / 'mac-bin'
        fake_bin.mkdir(mode=0o700)
        fake_uname = fake_bin / 'uname'
        fake_uname.write_text(
            '#!/bin/sh\n'
            'if [ "${1:-}" = "-s" ]; then echo Darwin; else echo arm64; fi\n',
            encoding='utf-8',
        )
        os.chmod(fake_uname, 0o755)
        state = work / 'mac-state.json'
        state.write_text(json.dumps({'machines': machines}), encoding='utf-8')
        log = work / 'mac-podman.log'
        recipe = json.dumps({
            'schema': 2, 'name': 'al2023-systemd', 'version': '1.1.0', 'default': False,
            'images': [{'local': SAMPLE_IMAGE_ID, 'name': 'localhost/al2023-systemd:1.1.0'}],
            'registries': ['al2023'], 'check': ['true'], 'notes': ['n'],
        })
        fake_podman = fake_bin / 'podman'
        fake_podman.write_text(
            '#!/usr/bin/env python3\n'
            'import json, os, shlex, sys\n'
            f'STATE, LOG, RECIPE = {str(state)!r}, {str(log)!r}, {recipe!r}\n'
            'args = sys.argv[1:]\n'
            'with open(LOG, "a") as f:\n'
            '    f.write(" ".join(args) + "\\n")\n'
            'if any(n in os.environ for n in ("CONTAINER_HOST", "CONTAINER_CONNECTION", "DOCKER_HOST")):\n'
            '    sys.exit(9)\n'
            'data = json.load(open(STATE))\n'
            'machines = data["machines"]\n'
            'def save():\n'
            '    json.dump(data, open(STATE, "w"))\n'
            'if args[:2] == ["machine", "list"]:\n'
            '    print(json.dumps([{"Name": m["Name"], "Running": m["Running"]} for m in machines]))\n'
            '    sys.exit(0)\n'
            'match = [m for m in machines if m["Name"] == args[2]]\n'
            'if not match:\n'
            '    sys.exit(125)\n'
            'if args[:2] == ["machine", "inspect"]:\n'
            '    print(json.dumps([{"Name": args[2], "Rootful": False}]))\n'
            'elif args[:2] == ["machine", "start"]:\n'
            '    match[0]["Running"] = True; save()\n'
            'elif args[:2] == ["machine", "stop"]:\n'
            '    match[0]["Running"] = False; save()\n'
            'elif args[:2] == ["machine", "ssh"]:\n'
            '    if not match[0]["Running"]:\n'
            '        sys.exit(125)\n'
            '    words = shlex.split(args[3])\n'
            '    out = words[words.index("--recipe-dir") + 1]\n'
            '    os.makedirs(out, exist_ok=True)\n'
            '    open(os.path.join(out, "al2023-systemd-1.1.0.json"), "w").write(RECIPE + "\\n")\n'
            'else:\n'
            '    sys.exit(99)\n',
            encoding='utf-8',
        )
        os.chmod(fake_podman, 0o755)
        return home, fake_bin, state, log

    def test_macos_darwin_delegates_build_via_podman_machine_ssh(self):
        work = self.require_trusted_work()
        home, fake_bin, state, log = self.mac_fixture(work, [{'Name': 'hull', 'Running': False}])
        out_dir = work / 'mac-out'

        env = self.base_env(home, fake_bin)
        env['CONTAINER_HOST'] = 'tcp://127.0.0.1:9999'
        res = self.run_build('--recipe-dir', str(out_dir), env=env)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn(f'Register the toolchain with any sandbox wrapper ({WRAPPERS})', res.stdout)

        calls = log.read_text(encoding='utf-8').splitlines()
        self.assertEqual([' '.join(c.split()[:3]) for c in calls],
                         ['machine list --format', 'machine inspect hull', 'machine start hull',
                          'machine ssh hull', 'machine stop hull'])
        ssh = [c for c in calls if c.startswith('machine ssh hull bash ')][0]
        self.assertIn('--arch aarch64', ssh)
        self.assertIn('--no-mirror --no-register-hint', ssh)
        self.assertFalse(json.loads(state.read_text())['machines'][0]['Running'])
        self.assertEqual(
            (out_dir / f'al2023-mirror-{AL2023_RELEASE}-aarch64.json').read_bytes(),
            MIRROR_ARM64_PROFILE.read_bytes(),
        )
        self.assertIn('--hull-toolchain add ' + str(out_dir / 'al2023-systemd-1.1.0.json'), res.stdout)
        self.assertIn('--hull-mirror add ' + str(out_dir / f'al2023-mirror-{AL2023_RELEASE}-aarch64.json'), res.stdout)
        sessions = home / '.local/state/hull/machines/hull/sessions'
        self.assertEqual(list(sessions.glob('*.lock')), [])

    def test_macos_machine_variable_and_option_precedence(self):
        work = self.require_trusted_work()
        home, fake_bin, _, log = self.mac_fixture(
            work, [{'Name': 'dev', 'Running': True}, {'Name': 'other', 'Running': False}])
        env = self.base_env(home, fake_bin)
        env['HULL_CORE_MACOS_MACHINE'] = 'dev'
        res = self.run_build('--recipe-dir', str(work / 'out-dev'), env=env)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn('machine ssh dev bash ', log.read_text(encoding='utf-8'))
        log.write_text('', encoding='utf-8')
        # The first build left no lease, so it stopped dev; --machine wins over the variable.
        res = self.run_build('--machine', 'other', '--recipe-dir', str(work / 'out-other'), env=env)
        self.assertEqual(res.returncode, 0, res.stderr)
        calls = log.read_text(encoding='utf-8')
        self.assertIn('machine ssh other bash ', calls)
        self.assertNotIn('machine ssh dev', calls)

    def test_macos_refuses_another_running_machine_before_ssh(self):
        work = self.require_trusted_work()
        home, fake_bin, state, log = self.mac_fixture(
            work, [{'Name': 'hull', 'Running': False}, {'Name': 'podman-machine-default', 'Running': True}])
        env = self.base_env(home, fake_bin)
        refused_dir = work / 'mac-refused'
        res = self.run_build('--recipe-dir', str(refused_dir), env=env)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn('another Podman Machine (podman-machine-default) is running', res.stderr)
        self.assertIn('podman machine stop podman-machine-default', res.stderr)
        calls = log.read_text(encoding='utf-8')
        self.assertNotIn('machine start', calls)
        self.assertNotIn('machine ssh', calls)
        self.assertNotIn('machine stop', calls)
        self.assertTrue(json.loads(state.read_text())['machines'][1]['Running'])
        self.assertFalse(refused_dir.exists())

    def test_macos_mirror_only_does_not_call_podman(self):
        work = self.require_trusted_work()
        home, fake_bin, _, _ = self.mac_fixture(work, [{'Name': 'hull', 'Running': False}])
        fake_podman = fake_bin / 'podman'
        env = self.base_env(home, fake_bin)
        fake_podman.write_text('#!/bin/sh\nexit 99\n', encoding='utf-8')
        mo_dir = work / 'mac-mirror-only'
        res_mo = self.run_build('--mirror-only', '--recipe-dir', str(mo_dir), env=env)
        self.assertEqual(res_mo.returncode, 0, res_mo.stderr)
        self.assertIn(f'Register and verify the Amazon Linux 2023 RPM mirror profile with any sandbox wrapper ({WRAPPERS})', res_mo.stdout)
        self.assertEqual(
            (mo_dir / f'al2023-mirror-{AL2023_RELEASE}-aarch64.json').read_bytes(),
            MIRROR_ARM64_PROFILE.read_bytes(),
        )

    def test_mirror_only_installs_mirror_without_podman(self):
        work = self.require_trusted_work()
        home = work / 'home'
        home.mkdir(mode=0o700)
        # Ensure podman is unavailable by shadowing it with an executable that fails if called.
        fake_bin = work / 'no-podman-bin'
        fake_bin.mkdir(mode=0o700)
        bad_podman = fake_bin / 'podman'
        bad_podman.write_text('#!/bin/sh\necho "podman should not be called" >&2\nexit 99\n', encoding='utf-8')
        os.chmod(bad_podman, 0o755)

        result = self.run_build('--mirror-only', env=self.base_env(home, fake_bin))
        self.assertEqual(result.returncode, 0, result.stderr)

        out_dir = home / '.config/al2023-systemd-toolchain'
        mirror_out = out_dir / f'al2023-mirror-{AL2023_RELEASE}-x86_64.json'
        self.assertEqual(stat.S_IMODE(out_dir.stat().st_mode), 0o700)
        self.assertEqual(mirror_out.read_bytes(), MIRROR_PROFILE.read_bytes())
        self.assertEqual([p.name for p in out_dir.iterdir()], [mirror_out.name])
        self.assertNotIn('--hull-toolchain add', result.stdout)
        self.assertIn('--hull-mirror add ' + str(mirror_out), result.stdout)
        self.assertIn('hull-core --hull-mirror verify al2023', result.stdout)

    def test_no_mirror_bridge_writes_only_recipe_and_tolerates_drvfs_style_parent(self):
        work = self.require_trusted_work()
        fake_bin, _, ca_file = make_fake_podman(work)
        gw_parent = work / 'drvfs-sim'
        gw_parent.mkdir(mode=0o700)
        os.chmod(gw_parent, 0o775)
        out_dir = gw_parent / 'out'

        result = self.run_build(
            '--recipe-dir', str(out_dir),
            '--ca-bundle', str(ca_file),
            '--no-mirror',
            '--no-register-hint',
            env=self.base_env(work, fake_bin),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([p.name for p in out_dir.iterdir()], ['al2023-systemd-1.1.0.json'])
        self.assertNotIn('--hull-toolchain add', result.stdout)
        self.assertNotIn('--hull-mirror add', result.stdout)

        # --no-mirror still refuses a symlink target directory.
        link_dir = work / 'link-out'
        link_dir.symlink_to(out_dir)
        sym = self.run_build('--recipe-dir', str(link_dir), '--ca-bundle', str(ca_file),
                             '--no-mirror', env=self.base_env(work, fake_bin))
        self.assertNotEqual(sym.returncode, 0)
        self.assertIn('symlink', sym.stderr)

    def test_xdg_config_home_and_special_chars_quoting(self):
        work = self.require_trusted_work()
        home = work / 'home'
        xdg = work / 'xdg'
        home.mkdir(mode=0o700)
        xdg.mkdir(mode=0o700)
        env = self.base_env(home)
        env['XDG_CONFIG_HOME'] = str(xdg)
        res = self.run_build('--mirror-only', env=env)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertTrue((xdg / f'al2023-systemd-toolchain/al2023-mirror-{AL2023_RELEASE}-x86_64.json').is_file())

        spaced = work / "operator's al2023 dir"
        res2 = self.run_build('--mirror-only', '--recipe-dir', str(spaced), env=env)
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertIn(f"operator'\"'\"'s al2023 dir/al2023-mirror-{AL2023_RELEASE}-x86_64.json", res2.stdout)

    def test_atomic_reinstall_replaces_both_files(self):
        work = self.require_trusted_work()
        fake_bin, _, ca_file = make_fake_podman(work)
        out_dir = work / 'out'
        out_dir.mkdir(mode=0o700)
        for name in ('al2023-systemd-1.1.0.json', f'al2023-mirror-{AL2023_RELEASE}-x86_64.json'):
            (out_dir / name).write_text('{"stale": true}\n', encoding='utf-8')
        result = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file),
                                env=self.base_env(work, fake_bin))
        self.assertEqual(result.returncode, 0, result.stderr)
        recipe = json.loads((out_dir / 'al2023-systemd-1.1.0.json').read_text(encoding='utf-8'))
        self.assertEqual(recipe['name'], 'al2023-systemd')
        self.assertEqual((out_dir / f'al2023-mirror-{AL2023_RELEASE}-x86_64.json').read_bytes(),
                         MIRROR_PROFILE.read_bytes())
        self.assertEqual(len(list(out_dir.iterdir())), 2)

    def test_custom_mirror_name_default_preserves_al2023_cdn_layout_and_artifact_bases(self):
        work = self.require_trusted_work()
        out_dir = work / 'custom-mirror'
        result = self.run_build(
            '--mirror-only',
            '--recipe-dir', str(out_dir),
            '--mirror-name', 'corporate-al2023',
            '--mirror-default',
            '--no-register-hint',
            env=self.base_env(work),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        mirror_out = out_dir / f'corporate-al2023-mirror-{AL2023_RELEASE}-x86_64.json'
        raw = mirror_out.read_bytes()
        self.assertNotIn(b'\r', raw)
        self.assertFalse(raw.startswith(b'\xef\xbb\xbf'))
        data = json.loads(raw.decode('utf-8'))
        self.assertEqual(data, {
            'schema': 1,
            'name': 'corporate-al2023',
            'revision': f'{AL2023_RELEASE}-x86_64',
            'default': True,
            'upstreams': [{
                'id': 'core',
                'ecosystem': 'rpm',
                'base_url': AL2023_CORE_URL,
                'layout': 'al2023-cdn',
                'artifact_bases': [{'base_url': AL2023_BLOBSTORE_URL}],
            }],
        })
        self.assertNotIn('--hull-mirror add', result.stdout)

        with_hint = self.run_build(
            '--mirror-only',
            '--recipe-dir', str(out_dir),
            '--mirror-name', 'corporate-al2023',
            '--mirror-default',
            env=self.base_env(work),
        )
        self.assertEqual(with_hint.returncode, 0, with_hint.stderr)
        self.assertIn('hull-core --hull-mirror verify corporate-al2023', with_hint.stdout)
        self.assertNotIn('.hull-mirrors.json', with_hint.stdout)

    def test_rejects_conflicting_and_invalid_flags_before_building(self):
        work = self.require_trusted_work()
        out_dir = work / 'bad-flags'
        for argv in (
            ('--mirror-only', '--no-mirror'),
            ('--no-mirror', '--mirror-default'),
            ('--no-mirror', '--mirror-name', 'corporate-al2023'),
            ('--unknown-flag',),
        ):
            with self.subTest(argv=argv):
                res = self.run_build('--recipe-dir', str(out_dir), *argv, env=self.base_env(work))
                self.assertNotEqual(res.returncode, 0)
                self.assertFalse(out_dir.exists())

        for bad in ('BadName', '', '../escape', 'my al2023'):
            with self.subTest(bad=bad):
                res = self.run_build('--mirror-only', '--recipe-dir', str(out_dir),
                                     '--mirror-name', bad, env=self.base_env(work))
                self.assertNotEqual(res.returncode, 0)
                self.assertFalse(out_dir.exists())

        no_home = self.run_build('--mirror-only', env={'PATH': os.environ.get('PATH', '/usr/bin:/bin')})
        self.assertNotEqual(no_home.returncode, 0)
        self.assertIn('--recipe-dir', no_home.stderr)

    def test_refuses_unsupported_engine_and_root_before_building(self):
        work = self.require_trusted_work()
        out_dir = work / 'engine-out'

        # Root user refused
        fake_bin, log_file, ca_file = make_fake_podman(work)
        fake_id = fake_bin / 'id'
        fake_id.write_text('#!/bin/sh\necho 0\n', encoding='utf-8')
        os.chmod(fake_id, 0o755)
        res_root = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file),
                                  env=self.base_env(work, fake_bin))
        self.assertNotEqual(res_root.returncode, 0)
        self.assertIn('root', res_root.stderr.lower())
        self.assertFalse(out_dir.exists())
        fake_id.unlink()

        # CONTAINER_CONNECTION set
        env_conn = self.base_env(work, fake_bin)
        env_conn['CONTAINER_CONNECTION'] = 'remote-box'
        res_conn = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), env=env_conn)
        self.assertNotEqual(res_conn.returncode, 0)
        self.assertIn('CONTAINER_CONNECTION', res_conn.stderr)
        self.assertFalse(log_file.exists())

        # Non-unix CONTAINER_HOST
        env_host = self.base_env(work, fake_bin)
        env_host['CONTAINER_HOST'] = 'tcp://127.0.0.1:8888'
        res_host = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), env=env_host)
        self.assertNotEqual(res_host.returncode, 0)
        self.assertIn('CONTAINER_HOST', res_host.stderr)
        self.assertFalse(log_file.exists())

        # Rootful Podman engine
        fake_bin_rf, log_rf, ca_rf = make_fake_podman(work, rootless='false')
        res_rf = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_rf),
                                env=self.base_env(work, fake_bin_rf))
        self.assertNotEqual(res_rf.returncode, 0)
        self.assertIn('rootful', res_rf.stderr.lower())
        self.assertNotIn('build ', log_rf.read_text(encoding='utf-8'))
        self.assertFalse(out_dir.exists())

        # Local unix:// CONTAINER_HOST is accepted
        fake_bin_ok, _, ca_ok = make_fake_podman(work)
        env_unix = self.base_env(work, fake_bin_ok)
        env_unix['CONTAINER_HOST'] = 'unix:///run/user/1000/podman/podman.sock'
        res_unix = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_ok),
                                  '--no-register-hint', env=env_unix)
        self.assertEqual(res_unix.returncode, 0, res_unix.stderr)
        self.assertTrue((out_dir / 'al2023-systemd-1.1.0.json').is_file())

    def test_build_or_inspect_failure_publishes_nothing(self):
        work = self.require_trusted_work()
        out_build = work / 'fail-build'
        fake_bin, _, ca_file = make_fake_podman(work, build_rc=1)
        res_b = self.run_build('--recipe-dir', str(out_build), '--ca-bundle', str(ca_file),
                               env=self.base_env(work, fake_bin))
        self.assertNotEqual(res_b.returncode, 0)
        self.assertFalse(out_build.exists())
        self.assertNotIn('--hull-toolchain add', res_b.stdout)

        out_insp = work / 'fail-inspect'
        fake_bin2, _, ca_file2 = make_fake_podman(work, inspect_id='short-id')
        res_i = self.run_build('--recipe-dir', str(out_insp), '--ca-bundle', str(ca_file2),
                               env=self.base_env(work, fake_bin2))
        self.assertNotEqual(res_i.returncode, 0)
        self.assertIn('image ID', res_i.stderr)
        self.assertFalse(out_insp.exists())
        self.assertNotIn('--hull-toolchain add', res_i.stdout)

    def test_refuses_recipe_dir_inside_kit(self):
        for target in (ROOT, ROOT / 'nested-recipes'):
            with self.subTest(target=target):
                result = self.run_build('--mirror-only', '--recipe-dir', str(target))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('inside the kit', result.stderr)

    def test_refuses_untrusted_ancestor_and_symlink_before_building(self):
        result = self.run_build('--mirror-only', '--recipe-dir', '/tmp/al2023-toolchain-untrusted-test')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('unsafe directory permissions', result.stderr)

        work = self.require_trusted_work()
        fake_bin, log_file, ca_file = make_fake_podman(work)
        gw = work / 'gw-parent'
        gw.mkdir(mode=0o700)
        os.chmod(gw, 0o775)
        target = gw / 'out'
        result = self.run_build('--recipe-dir', str(target), '--ca-bundle', str(ca_file),
                                env=self.base_env(work, fake_bin))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('chmod 700', result.stderr)
        self.assertFalse(target.exists())
        self.assertFalse(log_file.exists())

        real_dir = work / 'real-out'
        real_dir.mkdir(mode=0o700)
        link_dir = work / 'link-out'
        link_dir.symlink_to(real_dir)
        result = self.run_build('--mirror-only', '--recipe-dir', str(link_dir), env=self.base_env(work))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('symlink', result.stderr)

    def test_kit_cloned_in_home_uses_tests_as_register_dir(self):
        work = self.require_trusted_work()
        home = work / 'home'
        home.mkdir(mode=0o700)
        fake_bin, _, ca_file = make_fake_podman(work)
        kit_copy = home / 'al2023-systemd-toolchain'
        (kit_copy / 'mirrors').mkdir(parents=True)
        (kit_copy / 'tests').mkdir(parents=True)
        shutil.copy2(BUILD_SH, kit_copy / 'build.sh')
        shutil.copy2(CONTAINERFILE, kit_copy / 'Containerfile')
        shutil.copy2(MIRROR_PROFILE, kit_copy / 'mirrors/al2023.x86_64.json')
        shutil.copy2(MIRROR_ARM64_PROFILE, kit_copy / 'mirrors/al2023.aarch64.json')

        result = self.run_build('--ca-bundle', str(ca_file),
                                script=kit_copy / 'build.sh', env=self.base_env(home, fake_bin))
        self.assertEqual(result.returncode, 0, result.stderr)
        expected_cd = f'cd {kit_copy / "tests"} && '
        self.assertIn(expected_cd + 'hull-core --hull-toolchain add', result.stdout)
        self.assertIn(expected_cd + 'hull-core --hull-mirror add', result.stdout)

    def test_kit_in_home_without_tests_directory_is_refused(self):
        work = self.require_trusted_work()
        home = work / 'home'
        home.mkdir(mode=0o700)
        fake_bin, _, ca_file = make_fake_podman(work)
        kit_copy = home / f'{KIT}-v{VERSION}'
        (kit_copy / 'mirrors').mkdir(parents=True)
        shutil.copy2(BUILD_SH, kit_copy / 'build.sh')
        shutil.copy2(CONTAINERFILE, kit_copy / 'Containerfile')
        shutil.copy2(MIRROR_PROFILE, kit_copy / 'mirrors/al2023.x86_64.json')
        shutil.copy2(MIRROR_ARM64_PROFILE, kit_copy / 'mirrors/al2023.aarch64.json')

        result = self.run_build('--ca-bundle', str(ca_file),
                                script=kit_copy / 'build.sh', env=self.base_env(home, fake_bin))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(f'the kit has no tests directory ({kit_copy / "tests"}); move the kit into a subdirectory '
                      'such as ~/kits/ and run the build again', result.stderr)
        self.assertEqual(sorted(path.name for path in home.iterdir()), [kit_copy.name])


class SandboxCrossValidationTests(unittest.TestCase):
    def test_installed_files_pass_sandbox_container_validation_and_split_cdn_routing(self):
        sandbox_root = find_sandbox_container()
        if sandbox_root is None:
            self.skipTest('Sibling hull checkout not found; set HULL_REFERENCE_DIR to cross-validate')
        trusted_root = trusted_temp_root()
        if trusted_root is None:
            self.skipTest('No private trusted temp root found; set AL2023_TOOLCHAIN_TEST_TMPDIR to a 0700 directory')

        with tempfile.TemporaryDirectory(prefix='al2023-tc-xval-', dir=str(trusted_root)) as raw_tmp:
            work = Path(raw_tmp)
            os.chmod(work, 0o700)
            home = work / 'home'
            home.mkdir(mode=0o700)
            xdg_data = work / 'xdg-data'
            xdg_data.mkdir(mode=0o700)
            fake_bin, _, ca_file = make_fake_podman(work)

            kit_copy = home / 'al2023-systemd-toolchain'
            (kit_copy / 'mirrors').mkdir(parents=True)
            (kit_copy / 'tests').mkdir(parents=True)
            shutil.copy2(BUILD_SH, kit_copy / 'build.sh')
            shutil.copy2(CONTAINERFILE, kit_copy / 'Containerfile')
            shutil.copy2(MIRROR_PROFILE, kit_copy / 'mirrors/al2023.x86_64.json')
            shutil.copy2(MIRROR_ARM64_PROFILE, kit_copy / 'mirrors/al2023.aarch64.json')

            env = {
                'PATH': f"{fake_bin}:{os.environ.get('PATH', '/usr/bin:/bin')}",
                'HOME': str(home),
                'XDG_DATA_HOME': str(xdg_data),
            }
            res = subprocess.run(
                ['bash', str(kit_copy / 'build.sh'), '--ca-bundle', str(ca_file)],
                cwd=str(kit_copy),
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(res.returncode, 0, res.stderr)

            arm_res = subprocess.run(
                ['bash', str(kit_copy / 'build.sh'), '--mirror-only', '--arch', 'aarch64',
                 '--mirror-name', 'al2023-arm64', '--no-register-hint'],
                cwd=str(kit_copy),
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(arm_res.returncode, 0, arm_res.stderr)

            custom_res = subprocess.run(
                ['bash', str(kit_copy / 'build.sh'), '--mirror-only',
                 '--mirror-name', 'corporate-al2023', '--mirror-default', '--no-register-hint'],
                cwd=str(kit_copy),
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(custom_res.returncode, 0, custom_res.stderr)

            out_dir = home / '.config/al2023-systemd-toolchain'
            recipe_out = out_dir / 'al2023-systemd-1.1.0.json'
            mirror_out = out_dir / f'al2023-mirror-{AL2023_RELEASE}-x86_64.json'
            arm_mirror_out = out_dir / f'al2023-arm64-mirror-{AL2023_RELEASE}-aarch64.json'
            custom_mirror_out = out_dir / f'corporate-al2023-mirror-{AL2023_RELEASE}-x86_64.json'

            ws_default = work / 'ws-default'
            ws_default.mkdir(mode=0o700)
            ws_selected = work / 'ws-selected'
            ws_selected.mkdir(mode=0o700)
            (ws_selected / '.hull-mirrors.json').write_text('{"profiles": ["al2023"]}\n', encoding='utf-8')

            checker = """
import os, sys
from pathlib import Path

sandbox = Path(sys.argv[1])
recipe_path = Path(sys.argv[2])
mirror_path = Path(sys.argv[3])
arm_mirror_path = Path(sys.argv[4])
custom_mirror_path = Path(sys.argv[5])
ws_default = Path(sys.argv[6])
ws_selected = Path(sys.argv[7])
client_dir = Path(sys.argv[8])
guid = sys.argv[9]

sys.path.insert(0, str(sandbox / 'setup'))
sys.path.insert(0, str(sandbox / 'network'))

import toolchains
import mirrors
import mirror
import mirror_settings

toolchains.check_recipe_location(recipe_path, os.environ)
recipe = toolchains.load_recipe(recipe_path)
assert recipe['name'] == 'al2023-systemd'
assert recipe['version'] == '1.1.0'
assert recipe['default'] is False
assert recipe['registries'] == ['al2023']

assert mirrors.main(['add', str(mirror_path)], env=os.environ) == 0
assert mirrors.main(['add', str(arm_mirror_path)], env=os.environ) == 0
assert mirrors.main(['add', str(custom_mirror_path)], env=os.environ) == 0

lib = mirrors.library_path(os.environ)
installed = mirrors.installed_profiles(lib)
assert set(installed) == {'al2023', 'al2023-arm64', 'corporate-al2023'}, installed
assert installed['al2023']['default'] is False
assert installed['al2023-arm64']['default'] is False
assert installed['al2023-arm64']['revision'].endswith('-aarch64')
assert installed['corporate-al2023']['default'] is True
assert installed['al2023']['upstreams'][0]['layout'] == 'al2023-cdn'
assert installed['al2023-arm64']['upstreams'][0]['layout'] == 'al2023-cdn'
assert installed['corporate-al2023']['upstreams'][0]['layout'] == 'al2023-cdn'

snap_default = mirrors.selection_snapshot(ws_default, [ws_default], [], os.environ)
assert set(snap_default['profiles']) == {'corporate-al2023'}, snap_default

snap_selected = mirrors.selection_snapshot(ws_selected, [ws_selected], [], os.environ)
assert set(snap_selected['profiles']) == {'corporate-al2023', 'al2023'}, snap_selected

# Verify split-CDN routing for both x86_64 and aarch64 metadata and blobstore RPM artifacts.
meta_route = mirror.route(f'/mirror/al2023/core/al2023/core/guids/{guid}/x86_64/repodata/repomd.xml', installed)
assert meta_route.url == f'https://cdn.amazonlinux.com/al2023/core/guids/{guid}/x86_64/repodata/repomd.xml', meta_route.url
arm_meta_route = mirror.route(f'/mirror/al2023-arm64/core/al2023/core/guids/{guid}/aarch64/repodata/repomd.xml', installed)
assert arm_meta_route.url == f'https://cdn.amazonlinux.com/al2023/core/guids/{guid}/aarch64/repodata/repomd.xml', arm_meta_route.url
blob_route = mirror.route('/mirror/al2023/core/al2023/blobstore/' + 'b' * 64 + '/tree-1.8.0-1.amzn2023.x86_64.rpm', installed)
assert blob_route.url == 'https://cdn.amazonlinux.com/al2023/blobstore/' + 'b' * 64 + '/tree-1.8.0-1.amzn2023.x86_64.rpm', blob_route.url
arm_blob_route = mirror.route('/mirror/al2023-arm64/core/al2023/blobstore/' + 'c' * 64 + '/tree-1.8.0-1.amzn2023.aarch64.rpm', installed)
assert arm_blob_route.url == 'https://cdn.amazonlinux.com/al2023/blobstore/' + 'c' * 64 + '/tree-1.8.0-1.amzn2023.aarch64.rpm', arm_blob_route.url

rpm_env = mirror_settings.settings(client_dir, {'al2023': installed['al2023']})
assert rpm_env == {}, rpm_env
"""
            xval = subprocess.run(
                [sys.executable, '-I', '-c', checker,
                 str(sandbox_root), str(recipe_out), str(mirror_out),
                 str(arm_mirror_out), str(custom_mirror_out), str(ws_default),
                 str(ws_selected), str(work / 'client'), AL2023_GUID],
                cwd=str(kit_copy / 'tests'),
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(xval.returncode, 0, xval.stdout + '\n' + xval.stderr)


class SmokeScriptTests(unittest.TestCase):
    def setUp(self):
        root = trusted_temp_root()
        self.tmp = tempfile.TemporaryDirectory(prefix='al2023-tc-smoke-', dir=str(root) if root is not None else None)
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)

    def start_mock_mirror(self, allowed_paths):
        seen_paths = []

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                seen_paths.append(self.path)
                if self.path in allowed_paths:
                    body = b'<?xml version="1.0" encoding="UTF-8"?><repomd></repomd>\n'
                    self.send_response(200)
                    self.send_header('Content-Type', 'application/xml')
                    self.send_header('Content-Length', str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                else:
                    body = b'forbidden\n'
                    self.send_response(403)
                    self.send_header('Content-Length', str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)

            def log_message(self, format, *args):
                pass

        server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return server.server_address[1], seen_paths

    def repomd_paths(self, profile):
        """The split-CDN repomd.xml paths of both architectures, so the cases run on any host."""
        return {
            f'/mirror/{profile}/core/al2023/core/guids/{AL2023_GUID}/{arch}/repodata/repomd.xml'
            for arch in ('x86_64', 'aarch64')
        }

    def make_smoke_podman(self, *, image_exists=True, netnone='isolated'):
        """A fake session engine; netnone is the --network=none probe outcome: isolated, reached or other."""
        fake_bin = self.work / 'smoke-bin'
        fake_bin.mkdir(exist_ok=True)
        log_file = self.work / 'smoke-podman.log'
        if log_file.exists():
            log_file.unlink()
        fake_podman = fake_bin / 'podman'
        fake_podman.write_text(
            '#!/usr/bin/env bash\n'
            'set -euo pipefail\n'
            f'printf "%s\\n" "$*" >> {str(log_file)!r}\n'
            'case "${1:-}" in\n'
            '  info) echo "true"; exit 0 ;;\n'
            f'  image) exit {0 if image_exists else 1} ;;\n'
            '  create) echo "cid-al2023-123"; exit 0 ;;\n'
            '  start) exit 0 ;;\n'
            '  exec) exit 0 ;;\n'
            '  run)\n'
            f'    case {netnone!r} in\n'
            '      reached) exit 0 ;;\n'
            '      isolated)\n'
            '        echo "  - Curl error (7): Could not connect to server for http://127.0.0.1:18081/mirror/ '
            '[Failed to connect to 127.0.0.1:18081 after 0 ms: Could not connect to server]"\n'
            '        echo "Error: Failed to download metadata for repo \'m-al2023\'" >&2\n'
            '        exit 1 ;;\n'
            '      *) echo "Error: localhost/al2023-systemd:1.1.0: image not known" >&2; exit 125 ;;\n'
            '    esac\n'
            '    ;;\n'
            '  rm) exit 0 ;;\n'
            'esac\n'
            'exit 1\n',
            encoding='utf-8',
        )
        os.chmod(fake_podman, 0o755)
        return fake_bin, log_file

    def make_smoke_kit(self, version):
        """A kit with the smoke script and the mirror profiles, and a VERSION file unless version is None."""
        kit = self.work / 'smoke-kit'
        (kit / 'tests').mkdir(parents=True, exist_ok=True)
        (kit / 'mirrors').mkdir(exist_ok=True)
        (kit / 'tests/smoke-dnf-mirror.sh').write_bytes((ROOT / 'tests/smoke-dnf-mirror.sh').read_bytes())
        for profile in (MIRROR_PROFILE, MIRROR_ARM64_PROFILE):
            (kit / 'mirrors' / profile.name).write_bytes(profile.read_bytes())
        if version is not None:
            (kit / 'VERSION').write_text(version, encoding='utf-8')
        return kit

    def run_smoke(self, *args, fake_bin, extra_env=None, kit=ROOT):
        env = {'PATH': f"{fake_bin}:{os.environ.get('PATH', '/usr/bin:/bin')}"}
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ['bash', str(kit / 'tests/smoke-dnf-mirror.sh'), *args],
            cwd=str(kit),
            env=env,
            capture_output=True,
            text=True,
            timeout=30,
        )

    def test_smoke_dnf_mirror_passes_default_and_custom_args_and_cleans_up(self):
        port, seen = self.start_mock_mirror(self.repomd_paths('al2023') | self.repomd_paths('corporate-al2023'))
        fake_bin, log_file = self.make_smoke_podman(image_exists=True, netnone='isolated')
        base_url = f'http://127.0.0.1:{port}/mirror'

        res = self.run_smoke(fake_bin=fake_bin, extra_env={'AL2023_MIRROR_BASE': base_url})
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn('Amazon Linux 2023 DNF mirror smoke test passed (tree via al2023).', res.stdout)
        self.assertTrue(self.repomd_paths('al2023') & set(seen), seen)
        calls = log_file.read_text(encoding='utf-8')
        install = [line for line in calls.splitlines() if line.startswith('exec ') and 'install -- tree' in line]
        probe = [line for line in calls.splitlines() if line.startswith('run ') and '--network=none' in line]
        self.assertEqual(len(install), 1, calls)
        self.assertEqual(len(probe), 1, calls)
        for line in install + probe:
            self.assertIn('--setopt=m-al2023.skip_if_unavailable=False', line)
        self.assertIn('image exists localhost/al2023-systemd:1.1.0', calls)
        self.assertIn('--setopt=m-al2023.gpgcheck=1', calls)
        self.assertIn('file:///etc/pki/rpm-gpg/RPM-GPG-KEY-amazon-linux-2023', calls)
        self.assertIn('install -- tree', calls)
        self.assertIn('rpm -q -- tree', calls)
        self.assertIn('--network=none', calls)
        self.assertIn('rm --force --ignore --time 5 cid-al2023-123', calls)

        res_custom = self.run_smoke(
            'localhost/al2023-systemd:1.1.0', 'jq',
            fake_bin=fake_bin,
            extra_env={'AL2023_MIRROR_BASE': base_url, 'AL2023_MIRROR_PROFILE': 'corporate-al2023'},
        )
        self.assertEqual(res_custom.returncode, 0, res_custom.stderr)
        self.assertIn('Amazon Linux 2023 DNF mirror smoke test passed (jq via corporate-al2023).', res_custom.stdout)
        self.assertTrue(self.repomd_paths('corporate-al2023') & set(seen), seen)

    def test_smoke_dnf_mirror_selects_aarch64_path_on_arm64(self):
        arm_repomd = f'/mirror/al2023/core/al2023/core/guids/{AL2023_GUID}/aarch64/repodata/repomd.xml'
        port, seen = self.start_mock_mirror({arm_repomd})
        fake_bin, _ = self.make_smoke_podman(image_exists=True, netnone='isolated')
        fake_uname = fake_bin / 'uname'
        fake_uname.write_text('#!/bin/sh\necho aarch64\n', encoding='utf-8')
        os.chmod(fake_uname, 0o755)
        res = self.run_smoke(fake_bin=fake_bin, extra_env={'AL2023_MIRROR_BASE': f'http://127.0.0.1:{port}/mirror'})
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn(arm_repomd, seen)

    def test_smoke_dnf_mirror_reports_missing_image_without_creating_container(self):
        fake_bin, log_file = self.make_smoke_podman(image_exists=False)
        res = self.run_smoke(fake_bin=fake_bin)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn('README.md', res.stderr)
        self.assertIn('--hull-toolchain add', res.stderr)
        self.assertNotIn('create ', log_file.read_text(encoding='utf-8'))

    def test_smoke_dnf_mirror_reports_inactive_mirror_without_creating_container(self):
        port, _ = self.start_mock_mirror(set())
        fake_bin, log_file = self.make_smoke_podman(image_exists=True)
        res = self.run_smoke(
            fake_bin=fake_bin,
            extra_env={'AL2023_MIRROR_BASE': f'http://127.0.0.1:{port}/mirror'},
        )
        self.assertNotEqual(res.returncode, 0)
        self.assertIn('README.md', res.stderr)
        self.assertIn('--mirror-default', res.stderr)
        self.assertIn('.hull-mirrors.json', res.stderr)
        self.assertNotIn('create ', log_file.read_text(encoding='utf-8'))

    def test_smoke_dnf_mirror_fails_when_network_none_reaches_mirror_and_still_cleans_up(self):
        port, _ = self.start_mock_mirror(self.repomd_paths('al2023'))
        fake_bin, log_file = self.make_smoke_podman(image_exists=True, netnone='reached')
        res = self.run_smoke(
            fake_bin=fake_bin,
            extra_env={'AL2023_MIRROR_BASE': f'http://127.0.0.1:{port}/mirror'},
        )
        self.assertNotEqual(res.returncode, 0)
        self.assertIn('Container with --network=none unexpectedly reached the local mirror', res.stderr)
        self.assertNotIn('smoke test passed', res.stdout)
        self.assertIn('rm --force --ignore --time 5 cid-al2023-123', log_file.read_text(encoding='utf-8'))

    def test_smoke_dnf_mirror_fails_when_network_none_probe_fails_without_connection_error(self):
        port, _ = self.start_mock_mirror(self.repomd_paths('al2023'))
        fake_bin, log_file = self.make_smoke_podman(image_exists=True, netnone='other')
        res = self.run_smoke(
            fake_bin=fake_bin,
            extra_env={'AL2023_MIRROR_BASE': f'http://127.0.0.1:{port}/mirror'},
        )
        self.assertNotEqual(res.returncode, 0)
        self.assertIn('isolation probe failed without a connection error (status 125)', res.stderr)
        self.assertIn('image not known', res.stderr)
        self.assertNotIn('smoke test passed', res.stdout)
        self.assertIn('rm --force --ignore --time 5 cid-al2023-123', log_file.read_text(encoding='utf-8'))

    def test_smoke_dnf_mirror_defaults_to_the_kit_version(self):
        kit = self.make_smoke_kit('9.9.9\n')
        fake_bin, log_file = self.make_smoke_podman(image_exists=False)
        res = self.run_smoke(fake_bin=fake_bin, kit=kit)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn('image exists localhost/al2023-systemd:9.9.9', log_file.read_text(encoding='utf-8'))
        self.assertIn('al2023-systemd-9.9.9.json', res.stderr)
        self.assertNotIn(VERSION, res.stderr)

    def test_smoke_dnf_mirror_refuses_a_kit_without_a_version(self):
        fake_bin, log_file = self.make_smoke_podman(image_exists=True)
        kit = self.make_smoke_kit(None)
        for content in (None, '\n'):
            with self.subTest(version_file='missing' if content is None else 'empty'):
                if content is not None:
                    (kit / 'VERSION').write_text(content, encoding='utf-8')
                res = self.run_smoke(fake_bin=fake_bin, kit=kit)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn('VERSION', res.stderr)
                self.assertFalse(log_file.exists())

    def test_smoke_dnf_mirror_rejects_invalid_args_before_podman(self):
        fake_bin, log_file = self.make_smoke_podman(image_exists=True)
        bad_pkg = self.run_smoke('-bad', fake_bin=fake_bin)
        self.assertNotEqual(bad_pkg.returncode, 0)
        self.assertIn('invalid package', bad_pkg.stderr)
        self.assertFalse(log_file.exists())

        bad_img = self.run_smoke('docker.io/evil:1', 'tree', fake_bin=fake_bin)
        self.assertNotEqual(bad_img.returncode, 0)
        self.assertIn('invalid image', bad_img.stderr)
        self.assertFalse(log_file.exists())

        bad_prof = self.run_smoke(fake_bin=fake_bin, extra_env={'AL2023_MIRROR_PROFILE': 'BadProfile'})
        self.assertNotEqual(bad_prof.returncode, 0)
        self.assertIn('AL2023_MIRROR_PROFILE', bad_prof.stderr)
        self.assertFalse(log_file.exists())


class ReadmeTests(unittest.TestCase):
    def test_readme_covers_platforms_split_cdn_mirror_activation_dnf_and_tests(self):
        text = (ROOT / 'README.md').read_text(encoding='utf-8')
        expected_repo = f'http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/{AL2023_GUID}/x86_64/'
        expected_arm64_repo = f'http://127.0.0.1:18081/mirror/al2023/core/al2023/core/guids/{AL2023_GUID}/aarch64/'
        for expected in (
            'Linux and WSL',
            'Windows (Podman Machine)',
            'macOS (Apple Silicon Podman Machine)',
            'Containerfile',
            'mirrors/al2023.x86_64.json',
            'mirrors/al2023.aarch64.json',
            f'al2023-mirror-{AL2023_RELEASE}-x86_64.json',
            f'al2023-mirror-{AL2023_RELEASE}-aarch64.json',
            'hull-opal',
            '`hull`',
            'tools/machine_lease.py',
            'HULL_CORE_MACOS_MACHINE',
            'HULL_CORE_WINDOWS_MACHINE',
            'docs/templates/macos.md.tmpl',
            'docs/templates/windows.md.tmpl',
            'Machine lease for host tools',
            'The host engine has no local image',
            'container_file_t:s0',
            'podman machine ssh',
            './build.sh',
            '.\\build.ps1',
            '--arch',
            '--machine',
            '--recipe-dir',
            '--ca-bundle',
            '--mirror-name',
            '--mirror-default',
            '--mirror-only',
            '--no-mirror',
            '--no-register-hint',
            '-Arch',
            '-Machine',
            '-RecipeDir',
            '-MirrorName',
            '-MirrorDefault',
            '-MirrorOnly',
            '-NoRegisterHint',
            '0700',
            'chmod 700',
            '--hull-toolchain add',
            '--hull-toolchain verify al2023-systemd',
            '--hull-toolchain remove al2023-systemd',
            '--hull-mirror add',
            '--hull-mirror verify al2023',
            '--hull-mirror remove al2023',
            '.hull-mirrors.json',
            'layout: "al2023-cdn"',
            AL2023_BLOBSTORE_URL,
            expected_repo,
            expected_arm64_repo,
            'gpgcheck=1',
            'RPM-GPG-KEY-amazon-linux-2023',
            '--setopt=m-al2023.skip_if_unavailable=False',
            '/toolchains/toolchains.md',
            'tests/smoke-systemd.sh',
            'tests/smoke-dnf-mirror.sh',
            'tests\\build_ps1_tests.ps1',
            'AL2023_TOOLCHAIN_TEST_TMPDIR',
            'cdn.amazonlinux.com',
            'localhost/al2023-systemd:1.1.0',
        ):
            with self.subTest(expected=expected):
                self.assertIn(expected, text)
        self.assertNotIn('hull-ref-', text)
        self.assertNotIn('cd ~ &&', text)
        self.assertNotIn('cd "$HOME" &&', text)
        # The wrappers' hull machine is the default; podman-machine-default is only named to be stopped.
        self.assertNotIn('or `podman-machine-default`', text)
        self.assertNotIn('default `podman-machine-default`', text)


    def test_readme_names_the_hull_machine_and_describes_recreation(self):
        text = (ROOT / 'README.md').read_text(encoding='utf-8')
        def section(heading):
            start = text.index(heading + '\n')
            match = re.search(r'^(?:##|###) ', text[start + len(heading) + 1:], re.M)
            end = start + len(heading) + 1 + match.start() if match else len(text)
            return text[start:end]
        windows = section('### Windows (Podman Machine)')
        macos = section('### macOS (Apple Silicon Podman Machine)')
        for expected in ('podman machine stop hull',
                         'podman machine set hull --import-native-ca',
                         'podman machine start hull',
                         '%USERPROFILE%\\.config\\hull\\shared\\mirrors\\',
                         '`--hull-toolchain restore` cannot bring back'):
            with self.subTest(section='Windows', expected=expected):
                self.assertIn(expected, windows)
        for expected in ('~/.config/hull/shared/mirrors/',
                         '`--hull-toolchain restore` cannot bring back'):
            with self.subTest(section='macOS', expected=expected):
                self.assertIn(expected, macos)
        with self.subTest(section='README'):
            self.assertNotIn('images and toolchain/mirror libraries', text)
            self.assertNotRegex(text, r'podman machine (?:stop|start|set)(?! hull\b)')

    def test_readme_installs_the_release_of_version(self):
        text = (ROOT / 'README.md').read_text(encoding='utf-8')
        operator, heading, maintainers = text.partition(MAINTAINERS)
        self.assertTrue(heading, 'missing maintainer section')
        for repo_only in ('git clone', 'git pull', 'tests/', 'tests\\', 'unittest', 'this checkout'):
            with self.subTest(repo_only=repo_only):
                self.assertNotIn(repo_only, operator)
        self.assertIn(f'git clone https://github.com/yarilc/{KIT}.git', maintainers)
        self.assertIn('git pull', maintainers)
        download = f'https://github.com/yarilc/{KIT}/releases/download/v{VERSION}/'
        attestation = f'--signer-workflow yarilc/{KIT}/.github/workflows/release.yml'
        sections = {
            '### Linux and WSL': (f'{download}{KIT}-v{VERSION}.tar.gz', f"grep ' {KIT}-v{VERSION}.tar.gz$' SHA256SUMS | sha256sum -c -",
                                   f'tar -xzf {KIT}-v{VERSION}.tar.gz', f'cd ~/kits/{KIT}-v{VERSION}'),
            '### Windows (Podman Machine)': (f'{download}{KIT}-v{VERSION}.zip', 'Get-FileHash', 'Unblock-File',
                                             f'Expand-Archive -LiteralPath {KIT}-v{VERSION}.zip -DestinationPath C:\\Kits',
                                             f'Set-Location -LiteralPath C:\\Kits\\{KIT}-v{VERSION}'),
            '### macOS (Apple Silicon Podman Machine)': (f'{download}{KIT}-v{VERSION}.tar.gz',
                                                         f"grep ' {KIT}-v{VERSION}.tar.gz$' SHA256SUMS | shasum -a 256 -c -",
                                                         f'cd ~/kits/{KIT}-v{VERSION}'),
        }
        headings = list(sections)
        for index, title in enumerate(headings):
            start = operator.index(title + '\n')
            end = operator.index('\n## ', start)
            if index + 1 < len(headings):
                end = min(end, operator.index(headings[index + 1] + '\n'))
            section = operator[start:end]
            for expected in ('#### Install from a release', f'{download}SHA256SUMS', 'gh attestation verify',
                             attestation, *sections[title]):
                with self.subTest(section=title, expected=expected):
                    self.assertIn(expected, section)
        for expected in (f'cd /home/me/kits/{KIT}-v{VERSION} && hull-core --hull-toolchain add',
                         f"Set-Location -LiteralPath 'C:\\Kits\\{KIT}-v{VERSION}'",
                         'does not prove where the archive came from', '## Upgrading and rolling back',
                         'hull-core --hull-toolchain verify al2023-systemd'):
            with self.subTest(expected=expected):
                self.assertIn(expected, operator)


if __name__ == '__main__':
    unittest.main()
