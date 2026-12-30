#!/usr/bin/env python3
"""Validate release metadata and package deterministic toolchain kit archives.

Shared by every Hull toolchain kit through the kit-ref-N reference copy in
the hull monorepo (toolchain-kit/.github/). The payload is every file tracked at HEAD
minus fixed exclusions; release.json may add exclusions, keep excluded files,
and lists the offline smoke tests an operator confirms in release-smoke.json.
"""
import argparse
import gzip
import hashlib
import html
import importlib.util
import io
import json
import os
from pathlib import Path
import posixpath
import re
import stat
import subprocess
import sys
import tempfile
import tarfile
import time
from urllib.parse import quote, unquote, urlsplit, urlunsplit
import zipfile

VERSION_RE = re.compile(r'^[0-9]+\.[0-9]+\.[0-9]+([+-][A-Za-z0-9.-]+)?$')
TAG_RE = re.compile(r'^v([0-9]+\.[0-9]+\.[0-9]+(?:[+-][A-Za-z0-9.-]+)?)$')
NAME_RE = re.compile(r'[a-z][a-z0-9-]*')
EXCLUDED_PREFIXES = ('tests/', 'openspec/', '.github/', 'tools/', '.claude/')
EXCLUDED_FILES = ('.gitignore', '.gitattributes', 'release.json', 'release-smoke.json')
REQUIRED_FILES = ('README.md', 'LICENSE', 'CHANGELOG.md', 'VERSION')
BUILD_SCRIPTS = ('build.sh', 'build.ps1')
SMOKE_RECORD = 'release-smoke.json'
ARCHITECTURES = ('x86_64', 'aarch64')
GITHUB_REMOTE = re.compile(r'(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([^?#]+)')
GITHUB_REPOSITORY = re.compile(r'[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*')
GIT_COMMIT = re.compile(r'[a-f0-9]{40}')
MARKDOWN_ESCAPE = re.compile(r'\\([\x21-\x2f\x3a-\x40\x5b-\x60\x7b-\x7e])')
FENCE = re.compile(r'^ {0,3}([~]{3,}|[\x60]{3,})(.*)$')
HEADING = re.compile(r'^ {0,3}#{1,6}(?:[ \t]+(.*)|$)', re.MULTILINE)
# Recognize the inline syntax used in the guides. Consume code spans first
# so Markdown examples inside them are not treated as navigable links.
MARKDOWN_TOKEN = re.compile(
    r'(?<![\\\x60])(?P<ticks>\x60+)(?!\x60)(?:(?!\n[ \t]*\n).)*?(?<!\x60)(?P=ticks)(?!\x60)'
    r'|(?<!\\)!?\[(?P<label>(?:\\[^\n]|[^\[\]\\\n]|\[[^\[\]\n]*\])*)\]\([ \t]*'
    r'(?:<(?P<angle>[^<>\n]*)>|(?P<bare>(?:\\[^\n]|[^ \t\n()\\]|\((?:\\[^\n]|[^()\n\\])*\))*))'
    r'''(?:[ \t]+(?:"(?:\\[^\n]|[^"\\\n])*"|'(?:\\[^\n]|[^'\\\n])*'|\([^)\n]*\)))?[ \t]*\)''',
    re.DOTALL,
)
DEFAULT_EPOCH = 1700000000
SEMVER = r'[0-9]+\.[0-9]+\.[0-9]+(?:[+-][A-Za-z0-9.-]+)?'


class PackagingError(Exception):
    """Raised when release metadata or archive inputs fail validation."""


def load_privacy():
    path = Path(__file__).with_name('privacy.py')
    spec = importlib.util.spec_from_file_location('release_privacy', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


privacy = load_privacy()


def enforce_privacy(check, *args):
    try:
        check(*args)
    except privacy.PrivacyError as error:
        raise PackagingError(f'publication privacy: {error}') from None


def read_text_lf(path):
    """Read a required UTF-8 file and refuse missing files or CR bytes."""
    location = privacy.safe_location(path.name)
    if not path.is_file():
        raise PackagingError(f'missing required file: {location}')
    raw = path.read_bytes()
    if b'\r' in raw:
        raise PackagingError(f'CRLF line endings found in {location}; use LF')
    try:
        return raw.decode('utf-8')
    except UnicodeDecodeError:
        raise PackagingError(f'invalid UTF-8 in {location}') from None


def read_version(root):
    """Return the validated semantic version string from root/VERSION."""
    text = read_text_lf(root / 'VERSION')
    version = text[:-1] if text.endswith('\n') else text
    if not version or '\n' in version or not VERSION_RE.fullmatch(version):
        raise PackagingError('VERSION must contain a single semantic version line (X.Y.Z)')
    return version


def string_list(value, what):
    if not isinstance(value, list) or not all(isinstance(item, str) and item for item in value):
        raise PackagingError(f'release.json: {what} must be a list of non-empty strings')
    return value


def read_config(root):
    """Return the validated kit release configuration from release.json."""
    path = root / 'release.json'
    try:
        data = json.loads(read_text_lf(path))
    except json.JSONDecodeError as error:
        raise PackagingError(f'invalid JSON in {path}: {error}') from None
    if not isinstance(data, dict):
        raise PackagingError('release.json must hold a JSON object')
    unknown = set(data) - {'name', 'include', 'exclude', 'smoke', 'unit'}
    if unknown:
        raise PackagingError(f'release.json: unknown keys: {", ".join(sorted(unknown))}')
    name = data.get('name')
    if not isinstance(name, str) or not NAME_RE.fullmatch(name):
        raise PackagingError('release.json: name must be a lowercase kit name')
    smoke = string_list(data.get('smoke'), 'smoke')
    if not smoke:
        raise PackagingError('release.json: smoke must list at least one offline smoke test')
    return {'name': name,
            'include': string_list(data.get('include', []), 'include'),
            'exclude': string_list(data.get('exclude', []), 'exclude'),
            'smoke': smoke,
            'unit': string_list(data['unit'], 'unit') if 'unit' in data else None}


def check_readme_release(root, name, version):
    """Refuse a README whose release archive names or download paths are not VERSION.

    A kit archive name is <name>-v<semver>.tar.gz or .zip, and a download path is
    /<name>/releases/download/v<semver>/. The patterns require digits, so X.Y.Z
    placeholders and other projects' releases do not match. The README must name
    at least one archive of VERSION, so that it installs the release it ships in.
    """
    text = read_text_lf(root / 'README.md')
    kit = re.escape(name)
    archive = re.compile(rf'(?<![A-Za-z0-9_.-]){kit}-v({SEMVER})\.(?:tar\.gz|zip)(?![A-Za-z0-9_-])')
    download = re.compile(rf'/{kit}/releases/download/v({SEMVER})/')
    named = set()
    stale = []
    for pattern in (archive, download):
        for match in pattern.finditer(text):
            if match[1] == version:
                named.add(pattern)
            elif match[0] not in stale:
                stale.append(match[0])
    if stale:
        raise PackagingError(f'README.md names another release than VERSION {version}: {", ".join(stale)}; '
                             'update its release names and download paths')
    if archive not in named:
        raise PackagingError(f'README.md names no release archive of VERSION {version} '
                             f'({name}-v{version}.tar.gz or .zip); document the installation from the release')


def unit_tests(root, config):
    """Return the host unit test files CI runs: release.json unit, or every tests/test_*.py."""
    tracked = [item for item in git_required(root, 'ls-files', '-z', '--', 'tests').split('\0') if item]
    if config['unit'] is None:
        found = [rel for rel in tracked if posixpath.dirname(rel) == 'tests'
                 and re.fullmatch(r'test_[A-Za-z0-9_]+\.py', posixpath.basename(rel))]
    else:
        found = list(config['unit'])
        for rel in found:
            if rel not in tracked or not rel.endswith('.py'):
                raise PackagingError(f'release.json: unit test {rel!r} is not a tracked Python file under tests/')
    if not found:
        raise PackagingError('no host unit tests found')
    return sorted(found)


def extract_changelog_section(root, version):
    """Extract the CHANGELOG.md section body for the given version."""
    text = read_text_lf(root / 'CHANGELOG.md')
    header_re = re.compile(rf'^## \[{re.escape(version)}\](?:\s+-\s+.*)?$')
    lines = text.splitlines()
    start = next((idx + 1 for idx, line in enumerate(lines) if header_re.fullmatch(line.strip())), None)
    if start is None:
        raise PackagingError(f'CHANGELOG.md is missing a "## [{version}]" section')
    body = []
    for line in lines[start:]:
        if line.startswith('## ['):
            break
        body.append(line)
    while body and not body[0].strip():
        body.pop(0)
    while body and not body[-1].strip():
        body.pop()
    if not body:
        raise PackagingError(f'CHANGELOG.md section "## [{version}]" is empty')
    return '\n'.join(body) + '\n'


def check_tag(root, tag):
    version = read_version(root)
    match = TAG_RE.fullmatch(tag or '')
    if not match or match.group(1) != version:
        raise PackagingError(f'tag {tag!r} does not match VERSION {version!r}')
    extract_changelog_section(root, version)
    return version


def build_release_notes(root, version):
    notes = extract_changelog_section(root, version)
    enforce_privacy(privacy.require_document, notes.encode('utf-8'), 'release-notes.md')
    return notes


def markdown_without_fences(markdown):
    """Mask fenced examples while retaining offsets into the original document."""
    lines = []
    fence = ''
    for line in markdown.splitlines(keepends=True):
        body = line.rstrip('\n')
        marker = FENCE.match(body)
        if fence:
            if marker and marker[1].startswith(fence) and not marker[2].strip():
                fence = ''
        elif marker:
            fence = marker[1]
        else:
            lines.append(line)
            continue
        lines.append(' ' * len(body) + line[len(body):])
    return ''.join(lines)


def local_links(document, markdown):
    """Yield the spans and normalized targets of inline local Markdown links."""
    for match in MARKDOWN_TOKEN.finditer(markdown_without_fences(markdown)):
        if match['ticks']:
            continue
        group = 'angle' if match['angle'] is not None else 'bare'
        destination = match[group]
        try:
            parts = urlsplit(html.unescape(MARKDOWN_ESCAPE.sub(r'\1', destination)))
            if parts.scheme or parts.netloc:
                continue
            path = unquote(parts.path, errors='strict')
        except ValueError as error:
            raise PackagingError(f'{document}: invalid link {destination!r}: {error}') from None
        if not path:
            target = document
        else:
            target = posixpath.normpath(posixpath.join(posixpath.dirname(document), path))
        if target == '..' or target.startswith(('../', '/')):
            raise PackagingError(f'{document}: link {destination!r} escapes the archive root')
        if '\\' in path or re.search(r'[\x00-\x1f\x7f]', path):
            raise PackagingError(f'{document}: link {destination!r} has an invalid archive path')
        yield match.span(group), destination, parts, target


def markdown_headings(markdown):
    """Return unique anchors for the ATX headings used in the release guides."""
    anchors = set()
    for match in HEADING.finditer(markdown_without_fences(markdown)):
        title = re.sub(r'[ \t]+#+[ \t]*$', '', (match[1] or '').strip())
        title = MARKDOWN_TOKEN.sub(lambda token: token['label'] if token['label'] is not None else token[0], title)
        title = html.unescape(re.sub(r'</?[A-Za-z][^>]*>', '', title))
        slug = re.sub(r'[^\w \t-]', '', title.lower()).replace(' ', '-').replace('\t', '-')
        anchor = slug
        suffix = 1
        while anchor in anchors:
            anchor = f'{slug}-{suffix}'
            suffix += 1
        anchors.add(anchor)
    return anchors


def git_output(root, *args):
    """Read local Git metadata without contacting the source repository."""
    try:
        result = subprocess.run(['git', *args], cwd=root, capture_output=True, encoding='utf-8',
                                env={**os.environ, 'GIT_ALLOW_PROTOCOL': ''})
    except FileNotFoundError:
        return None
    return result.stdout.rstrip('\n') if result.returncode == 0 else None


def git_required(root, *args):
    output = git_output(root, *args)
    if output is None:
        raise PackagingError(f'git {" ".join(args)} failed in {root}')
    return output


def matches(path, patterns):
    """True when path equals a pattern or lies under a pattern ending in '/'."""
    return any(path == pattern or (pattern.endswith('/') and path.startswith(pattern)) for pattern in patterns)


def collect_release_files(root, config):
    """Return the sorted payload: tracked files minus exclusions, plus includes."""
    tracked = [item for item in git_required(root, 'ls-files', '-z').split('\0') if item]
    if not tracked:
        raise PackagingError('no tracked files; package a Git checkout of the kit')
    tracked_set = set(tracked)
    for pattern in config['include']:
        if not any(matches(path, [pattern]) for path in tracked):
            raise PackagingError(f'release.json: include {pattern!r} matches no tracked file')
    files = []
    for rel in tracked:
        if privacy.repository_record(rel):
            continue
        excluded = rel.startswith(EXCLUDED_PREFIXES) or rel in EXCLUDED_FILES or matches(rel, config['exclude'])
        if excluded and not (matches(rel, config['include']) and rel not in EXCLUDED_FILES):
            continue
        files.append(rel)
    check_build_references(root, tracked, files)
    for required in REQUIRED_FILES:
        if required not in tracked_set or required not in files:
            raise PackagingError(f'missing release payload file: {required}')
    for rel in files:
        enforce_privacy(privacy.require_payload_path, rel)
        full = root / rel
        if full.is_symlink() or not full.is_file():
            raise PackagingError(f'release payload entry is not a regular file: {rel}')
        raw = full.read_bytes()
        if b'\0' not in raw and b'\r' in raw:
            raise PackagingError(f'CRLF line endings found in release file: {rel}')
    return sorted(files)


def references(text, rel):
    """Whether a build script text names the tracked file rel.

    A reference is the path with / or \\ separators, or the last directory
    component and the file name as quoted strings (Join-Path 'tools' 'x.py',
    kit / 'tools'), or the file name after a separator.
    """
    if rel in text or rel.replace('/', '\\') in text:
        return True
    directory, _, name = rel.rpartition('/')
    if not directory:
        return False
    parent = re.escape(directory.rsplit('/', 1)[-1])
    quoted_dir = re.search(rf'[\'"]{parent}[\'"]', text)
    named = re.search(rf'(?:[\'"]|[/\\]){re.escape(name)}[\'"]', text)
    return bool(quoted_dir and named)


def check_build_references(root, tracked, files):
    """Refuse a payload that leaves out a tracked file the build scripts reference."""
    payload = set(files)
    scripts = [rel for rel in BUILD_SCRIPTS if rel in payload]
    text = '\n'.join((root / rel).read_text(encoding='utf-8', errors='replace') for rel in scripts)
    forbidden = [rel for rel in tracked if privacy.repository_record(rel) and references(text, rel)]
    if forbidden:
        paths = ', '.join(map(privacy.safe_location, sorted(forbidden)))
        raise PackagingError(f'build scripts reference forbidden repository records: {paths}. '
                             'Separate the build input from the repository record.')
    missing = [rel for rel in tracked if rel not in payload and rel not in EXCLUDED_FILES and references(text, rel)]
    if missing:
        paths = ', '.join(map(privacy.safe_location, sorted(missing)))
        raise PackagingError('build scripts reference files left out of the release payload '
                             f'(keep them with release.json include): {paths}')


class SourceLinks:
    """Resolve links to tracked files outside the payload at the source commit."""

    def __init__(self, root, repository):
        self.root = root
        self.revision = git_required(root, 'rev-parse', 'HEAD')
        self.repository = repository
        workspace = os.environ.get('GITHUB_WORKSPACE')
        if not self.repository and workspace and Path(workspace).resolve() == root:
            self.repository = os.environ.get('GITHUB_REPOSITORY')
        if not self.repository:
            origin = GITHUB_REMOTE.fullmatch(git_output(root, 'remote', 'get-url', 'origin') or '')
            if origin:
                self.repository = origin[1].rstrip('/').removesuffix('.git')
        if not GITHUB_REPOSITORY.fullmatch(self.repository or ''):
            raise PackagingError('a GitHub source repository is required (use --source-repository OWNER/REPO)')
        self.headings = {}

    def url(self, parts, target):
        kind = git_output(self.root, 'cat-file', '-t', f'{self.revision}:{target}')
        if kind not in ('blob', 'tree'):
            raise PackagingError(f'target is missing at source revision {self.revision}')
        if parts.path.endswith('/') and kind != 'tree':
            raise PackagingError('a trailing slash requires a directory target')
        if parts.fragment and kind == 'blob' and target.endswith('.md'):
            if target not in self.headings:
                self.headings[target] = markdown_headings(git_required(self.root, 'show', f'{self.revision}:{target}'))
            if unquote(parts.fragment) not in self.headings[target]:
                raise PackagingError(f'heading is missing at source revision {self.revision}')
        return urlunsplit(('https', 'github.com', f'/{self.repository}/{kind}/{self.revision}/{quote(target)}',
                           parts.query, parts.fragment))


def render_documentation(root, files, source_repository):
    """Rewrite links to files outside the payload into commit-pinned GitHub URLs."""
    source = None
    documents = {}
    payload = set(files)
    directories = {posixpath.dirname(path) for path in files}
    for document in files:
        if not document.endswith('.md'):
            continue
        markdown = read_text_lf(root / document)
        enforce_privacy(privacy.require_document, markdown.encode('utf-8'), document)
        chunks = []
        cursor = 0
        for (start, end), destination, parts, target in local_links(document, markdown):
            if target in payload or target in directories or target == '.':
                continue
            try:
                if source is None:
                    source = SourceLinks(root, source_repository)
                url = source.url(parts, target)
            except PackagingError as error:
                raise PackagingError(f'{document}: link {destination!r}: {error}') from None
            chunks.extend((markdown[cursor:start], url))
            cursor = end
        chunks.append(markdown[cursor:])
        documents[document] = ''.join(chunks).encode('utf-8')
    return documents


def _file_mode(path, rel):
    if rel.endswith('.sh') or (path.stat().st_mode & 0o111):
        return 0o755
    return 0o644


def _sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as handle:
        for chunk in iter(lambda: handle.read(65536), b''):
            digest.update(chunk)
    return digest.hexdigest()


def check_archive_documents(archive, members, read, stem, files):
    """Validate path and heading targets against the members of this archive."""
    enforce_privacy(privacy.check_archive_members, members, read, stem)
    prefix = stem + '/'
    if sorted(members) != [prefix + path for path in files]:
        raise PackagingError(f'{archive}: archive members differ from the release payload')
    directories = {'.'}
    documents = {}
    for member in files:
        parent = posixpath.dirname(member)
        while parent and parent not in directories:
            directories.add(parent)
            parent = posixpath.dirname(parent)
        if member.endswith('.md'):
            documents[member] = read(prefix + member).decode('utf-8')
    paths = set(files)
    headings = {}
    for document, markdown in documents.items():
        for _, destination, parts, target in local_links(document, markdown):
            if target not in directories and (target not in paths or parts.path.endswith('/')):
                raise PackagingError(f'{archive}: {document}: link {destination!r} has no archive target')
            if parts.fragment and target in documents:
                if target not in headings:
                    headings[target] = markdown_headings(documents[target])
                if unquote(parts.fragment) not in headings[target]:
                    raise PackagingError(f'{archive}: {document}: link {destination!r} has no archive heading')
    return documents


def write_archives(root, output_dir, stem, files, documents, epoch):
    """Write both formats using the same prepared documentation."""
    zip_time = time.gmtime(epoch)[:6]
    tar_path = output_dir / f'{stem}.tar.gz'
    zip_path = output_dir / f'{stem}.zip'

    with tar_path.open('wb') as raw_out:
        with gzip.GzipFile(filename='', mode='wb', fileobj=raw_out, mtime=0) as gz_out:
            with tarfile.open(fileobj=gz_out, mode='w', format=tarfile.PAX_FORMAT) as tar:
                for rel in files:
                    src = root / rel
                    data = documents[rel] if rel in documents else src.read_bytes()
                    info = tarfile.TarInfo(name=f'{stem}/{rel}')
                    info.size = len(data)
                    info.mode = _file_mode(src, rel)
                    info.mtime = epoch
                    info.uid = 0
                    info.gid = 0
                    info.uname = ''
                    info.gname = ''
                    tar.addfile(info, io.BytesIO(data))

    with zipfile.ZipFile(zip_path, 'w', compression=zipfile.ZIP_DEFLATED) as zf:
        for rel in files:
            src = root / rel
            data = documents[rel] if rel in documents else src.read_bytes()
            info = zipfile.ZipInfo(filename=f'{stem}/{rel}', date_time=zip_time)
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | _file_mode(src, rel)) << 16
            zf.writestr(info, data)

    with tarfile.open(tar_path, 'r:gz') as tar:
        def read_member(name):
            member = tar.getmember(name)
            if not member.isfile():
                raise OSError('Expected a regular tar member')
            with tar.extractfile(member) as item:
                return item.read()

        tar_documents = check_archive_documents(tar_path.name, tar.getnames(), read_member, stem, files)
    with zipfile.ZipFile(zip_path) as zf:
        def read_member(name):
            member = zf.getinfo(name)
            if not stat.S_ISREG(member.external_attr >> 16):
                raise OSError('Expected a regular ZIP member')
            return zf.read(member)

        zip_documents = check_archive_documents(zip_path.name, zf.namelist(), read_member, stem, files)
    if tar_documents != zip_documents:
        raise PackagingError('documentation differs between the tar and ZIP archives')
    return tar_path, zip_path


def package_release(root, output_dir, *, tag=None, source_date_epoch=None, source_repository=None):
    """Create deterministic .tar.gz, .zip, and SHA256SUMS in output_dir."""
    root = Path(root).resolve()
    output_dir = Path(output_dir).resolve()
    version = read_version(root)
    if tag is not None:
        check_tag(root, tag)
    config = read_config(root)
    check_readme_release(root, config['name'], version)
    build_release_notes(root, version)
    files = collect_release_files(root, config)
    epoch_raw = source_date_epoch if source_date_epoch is not None else os.environ.get('SOURCE_DATE_EPOCH')
    try:
        epoch = int(epoch_raw) if epoch_raw is not None else DEFAULT_EPOCH
    except ValueError:
        raise PackagingError(f'SOURCE_DATE_EPOCH is not an integer: {epoch_raw!r}') from None
    if epoch < 315532800:
        raise PackagingError('SOURCE_DATE_EPOCH must be 1980-01-01 or later for ZIP archives')
    stem = f'{config["name"]}-v{version}'
    documents = render_documentation(root, files, source_repository)
    output_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.package-', dir=output_dir) as temporary:
        staging = Path(temporary)
        tar_path, zip_path = write_archives(root, staging, stem, files, documents, epoch)
        checksums = staging / 'SHA256SUMS'
        lines = [f'{_sha256_file(artifact)}  {artifact.name}\n' for artifact in (tar_path, zip_path)]
        checksums.write_text(''.join(lines), encoding='utf-8')
        for artifact in (tar_path, zip_path, checksums):
            artifact.replace(output_dir / artifact.name)
    return {'name': config['name'], 'version': version, 'files': files,
            'tarball': output_dir / tar_path.name, 'zipfile': output_dir / zip_path.name,
            'checksums': output_dir / checksums.name}


def check_smoke(root, tag):
    """Validate release-smoke.json for tag against HEAD; return the accepted runs."""
    version = check_tag(root, tag)
    config = read_config(root)
    path = root / SMOKE_RECORD
    try:
        data = json.loads(read_text_lf(path))
    except json.JSONDecodeError as error:
        raise PackagingError(f'invalid JSON in {SMOKE_RECORD}: {error}') from None
    if not isinstance(data, dict) or data.get('version') != version:
        raise PackagingError(f'{SMOKE_RECORD} does not record version {version}')
    runs = data.get('runs')
    if not isinstance(runs, list):
        raise PackagingError(f'{SMOKE_RECORD}: runs must be a list')
    head = git_required(root, 'rev-parse', 'HEAD')
    accepted = {}
    problems = []
    for arch in ARCHITECTURES:
        reasons = []
        for run in runs:
            if not isinstance(run, dict) or run.get('arch') != arch:
                continue
            commit = run.get('commit')
            tests = run.get('tests')
            missing = [key for key in ('date', 'operator') if not isinstance(run.get(key), str) or not run[key].strip()]
            if missing:
                reasons.append(f'run without {", ".join(missing)}')
                continue
            if not isinstance(commit, str) or not GIT_COMMIT.fullmatch(commit):
                reasons.append('run without a full commit ID')
                continue
            if not isinstance(tests, dict):
                reasons.append(f'run at {commit[:12]} without a tests object')
                continue
            failed = [test for test in config['smoke'] if tests.get(test) != 'pass']
            if failed:
                tests_missing = ', '.join(map(privacy.safe_location, failed))
                reasons.append(f'run at {commit[:12]} lacks a pass for {tests_missing}')
                continue
            if subprocess.run(['git', 'merge-base', '--is-ancestor', commit, head], cwd=root,
                              capture_output=True).returncode != 0:
                reasons.append(f'run at {commit[:12]} is not an ancestor of HEAD')
                continue
            changed = [item for item in git_required(root, 'diff', '--name-only', '-z', commit, head).split('\0') if item]
            others = [item for item in changed if item != SMOKE_RECORD]
            if others:
                paths = ', '.join(map(privacy.safe_location, others[:5]))
                reasons.append(f'run at {commit[:12]} predates changes to {paths}')
                continue
            accepted[arch] = run
            break
        if arch not in accepted:
            problems.append(f'{arch}: ' + ('; '.join(reasons) if reasons else 'no run recorded'))
    if problems:
        raise PackagingError(f'{SMOKE_RECORD} does not confirm {tag}: ' + ' | '.join(problems))
    return accepted


def main(argv=None):
    parser = argparse.ArgumentParser(description='Validate and package toolchain kit release archives.')
    parser.add_argument('--root', default=str(Path(__file__).resolve().parents[2]), help='kit repository root')
    parser.add_argument('--check-version', action='store_true', help='validate VERSION, release.json and the release named in README.md')
    parser.add_argument('--check-tag', metavar='TAG',
                        help='validate that TAG equals v<VERSION> and CHANGELOG.md has a section for it')
    parser.add_argument('--check-smoke', metavar='TAG',
                        help='validate that release-smoke.json confirms the offline smoke tests for TAG')
    parser.add_argument('--report-smoke', action='store_true',
                        help='report whether release-smoke.json confirms v<VERSION>; never fails on a missing record')
    parser.add_argument('--unit-tests', action='store_true', help='print the host unit test files CI runs')
    parser.add_argument('--extract-notes', metavar='VERSION', help='print the CHANGELOG.md section for VERSION')
    parser.add_argument('--output-dir', metavar='DIR', help='build release archives and SHA256SUMS in DIR')
    parser.add_argument('--tag', metavar='TAG', help='release tag to cross-check during --output-dir packaging')
    parser.add_argument('--source-repository', metavar='OWNER/REPO',
                        help='GitHub source repository for links to files outside the payload')
    args = parser.parse_args(argv)
    root = Path(args.root).resolve()
    try:
        if args.check_version:
            name, version = read_config(root)['name'], read_version(root)
            check_readme_release(root, name, version)
            print(f'{name} {version}')
            return 0
        if args.unit_tests:
            print('\n'.join(unit_tests(root, read_config(root))))
            return 0
        if args.check_tag:
            check_tag(root, args.check_tag)
            print(f'{read_config(root)["name"]} {args.check_tag}')
            return 0
        if args.check_smoke:
            for arch, run in check_smoke(root, args.check_smoke).items():
                print(f'{arch}: confirmed at {run["commit"]}')
            return 0
        if args.report_smoke:
            tag = f'v{read_version(root)}'
            try:
                check_smoke(root, tag)
                print(f'{SMOKE_RECORD} confirms {tag}')
            except PackagingError as error:
                print(f'note: {error}')
            return 0
        if args.extract_notes:
            sys.stdout.write(build_release_notes(root, args.extract_notes))
            return 0
        if args.output_dir:
            result = package_release(root, args.output_dir, tag=args.tag, source_repository=args.source_repository)
            print(f"Packaged {result['tarball'].name} and {result['zipfile'].name} ({len(result['files'])} files)")
            return 0
        parser.print_help(sys.stderr)
        return 2
    except PackagingError as error:
        print(f'package_kit: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
