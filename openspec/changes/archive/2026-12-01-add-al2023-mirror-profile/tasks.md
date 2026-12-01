# Tasks

## 1. Repository Hygiene and Companion Split-CDN Mirror Profile

- [x] 1.1 Update `.gitignore` (LF, ignoring `__pycache__/` and `*.pyc` alongside `.agents` and `.claude`), `.gitattributes` (enforcing LF for `Containerfile`, `*.sh`, `*.json`, `*.py`, `*.ps1`, `*.md`), and `.containerignore` (excluding `mirrors` from the build context); verify `git check-attr` and LF encoding.
- [x] 1.2 Add `mirrors/al2023.json` (schema 1, `name: "al2023"`, `revision: "2023.12.20261120-x86_64"`, `default: false`, single `core` RPM upstream with `layout: "al2023-cdn"`, locked `2023.12.20261120` GUID `ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062`, and `artifact_bases` `https://cdn.amazonlinux.com/al2023/blobstore/`); verify byte parity with `sandbox-container/setup/mirror-catalog/al2023.json`, release-version parity with `Containerfile`, and clean validation against `sandbox-container/setup/mirrors.py`.

## 2. Unix Builder/Installer (`build.sh`) and Unit Tests

- [x] 2.1 Upgrade `build.sh` to replace GNU-only `realpath -m` with `python3 -I`, add `--mirror-name` (default `al2023`), `--mirror-default`, `--mirror-only`, and `--no-mirror` while preserving `--recipe-dir`, `--ca-bundle`, `--no-register-hint`, and engine checks, validate paths/mirror/trusted `0700` ancestors before building, emit `"registries": ["al2023"]` and a mirror note (`<= 300` chars) in `al2023-systemd-1.0.0.json`, write both recipe and `<mirror-name>-mirror-2023.12.20261120-x86_64.json` atomically in a `0700` dir, and print separate `--container-toolchain add` and optional `--container-mirror add`/`verify` hints (entering `tests/` when the kit's parent contains the output dir); verify syntax with `bash -n build.sh`.
- [x] 2.2 Add `tests/test_build_sh.py` covering `mirrors/al2023.json` and `Containerfile` release lock parity, mock-Podman full build (`al2023-systemd-1.0.0.json` + exact `al2023-mirror-2023.12.20261120-x86_64.json` in `0700` dir, no temp files), `--mirror-only` (without Podman), `--no-mirror` (Windows bridge), custom `--mirror-name` and `--mirror-default` preserving `layout: "al2023-cdn"` and `artifact_bases`, conflicting/invalid flags, engine and build/inspect failures, root/inside-kit/untrusted-ancestor/symlink refusals, home-directory `tests/` hint switching, `--no-register-hint`, and real cross-validation against `sandbox-container/setup/toolchains.py` and `setup/mirrors.py`; verify all tests pass with zero skips on Python 3.12 (`localhost/docgen:1.0.0`) and Rocky Linux 9 Python 3.9 (`c7307cfbcff9`) on a private `0700` tmpfs.

## 3. Windows Builder/Installer (`build.ps1`) and PowerShell Test Suite

- [x] 3.1 Upgrade `build.ps1` (Windows PowerShell 5.1 and 7 compatible, `Set-StrictMode -Version 3`, approved PSScriptAnalyzer singular verbs/nouns) to add `-MirrorName` (default `al2023`), `-MirrorDefault`, `-MirrorOnly`, and `-NoRegisterHint` while preserving `-Machine`, `-RecipeDir`, drive-letter checks, and `podman machine ssh` (passing `--no-mirror --no-register-hint`), write `<mirror-name>-mirror-2023.12.20261120-x86_64.json` atomically on Windows (LF UTF-8 without BOM, preserving `layout: "al2023-cdn"` and `artifact_bases`), and print separate `Set-Location -LiteralPath` hints; add `tests/build_ps1_tests.ps1` covering `-MirrorOnly` positive/reinstall/customization/quoting/home-dir/`-NoRegisterHint` cases and negative validation cases, and verify LF/no-BOM and static PS 5.1 + PSScriptAnalyzer audit.

## 4. Split-CDN Mirror Smoke Test and Operator Documentation

- [x] 4.1 Implement executable LF-encoded `tests/smoke-dnf-mirror.sh` (deriving the split-CDN repo path from `mirrors/al2023.json`, verifying rootless Podman, `localhost/al2023-systemd:1.0.0` or custom `[image]`, local mirror `repomd.xml`, disposable container `dnf` `gpgcheck=1` install with `RPM-GPG-KEY-amazon-linux-2023` for default `tree` or custom `[package]`, `--network=none` isolation negative check, and container cleanup trap) without altering `tests/smoke-systemd.sh`; verify with `bash -n` and targeted mock-Podman/HTTP tests in `tests/test_build_sh.py`.
- [x] 4.2 Update `README.md` to document the companion Amazon Linux 2023 split-CDN RPM mirror profile, `0700` Unix prerequisite, `--mirror-only`/`-MirrorOnly`, separate optional `--container-mirror add`/`verify`/`remove` commands (never from `~`), explicit mirror activation (`--mirror-default` or `.sandbox-mirrors.json`) for image-only `al2023-systemd`, verified split-CDN `dnf` `gpgcheck=1` commands with `RPM-GPG-KEY-amazon-linux-2023`, `tests/smoke-dnf-mirror.sh`, and host unit test suites; verify all documented details via `ReadmeTests` in `tests/test_build_sh.py`.

## 5. Cross-Integration and Repository Hygiene Verification

- [x] 5.1 Run end-to-end verification across the kit: confirm LF line endings and absence of UTF-8 BOM on all files, `0755` permissions on `build.sh`, `tests/smoke-systemd.sh`, and `tests/smoke-dnf-mirror.sh`, clean `git diff --check`, clean `python3 -m py_compile tests/test_build_sh.py`, passing `tests/test_build_sh.py` on both Python 3.12 and Rocky Linux 9 Python 3.9, and `openspec validate add-al2023-mirror-profile --strict` passing with 0 errors and 0 warnings.

## Workflow follow-up

- On a Windows host (PowerShell 5.1 and PowerShell 7), run `.\tests\build_ps1_tests.ps1` and `sandbox-container/tools/powershell.sh ../al2023-systemd-toolchain`.
- On a real sandbox host (`sandbox-ref-38+`), build and register `al2023-systemd` and `al2023-mirror-2023.12.20261120-x86_64.json` and run `bash tests/smoke-systemd.sh localhost/al2023-systemd:1.0.0` (offline session) and `bash tests/smoke-dnf-mirror.sh` (mirror session).
- Archive the change with `/openspec-archive-change` after implementation and review complete.
