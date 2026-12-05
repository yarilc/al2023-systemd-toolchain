# Design

## Context

See the workspace change `rename-to-hull` (decisions D3, D6 and D7) and `hull-core`'s change of the same name (D1). `hull-ref-1` is `e4a84058fdcea5df4059d3fb49b1bbb5c6efb9dd`.

## Goals / Non-Goals

**Goals:** this toolchain works with the hull launchers and names no pre-rename product, prefix, option, path or tag in its current-state files.

**Non-Goals:**

- Renaming the repository.
- Renaming internal identifiers, such as the `find_sandbox_container` or `Test-SandboxPath` helpers and the test class names.
- Rewriting archived changes.

## Decisions

- **Scripted rename.** The `hull-core` D1 map is applied to the current-state files outside `openspec/`, after three toolchain rules:
  - `SANDBOX_CONTAINER_DIR` becomes `HULL_REFERENCE_DIR`, not `HULL_CORE_DIR`, which would sit in the reference's own prefix;
  - `SANDBOX_CHECKOUT` becomes `HULL_REFERENCE_CHECKOUT`;
  - any `sandbox-ref-N` becomes `hull-ref-1`, because the toolchain now needs the renamed paths and variables, which first shipped there.

  The old wrapper image names cited in docs take the wrapper's hull name.
- **Spec deltas.** The renamed requirements are MODIFIED blocks. No requirement needs a new name. No Purpose section names an old identifier.

## Risks / Trade-offs

- [Session limits] → This session cannot open `AF_UNIX` sockets, reach registries or build images. Unit tests run on the host and are compared with `main`, and session smoke tests move to the follow-up.

## Verification record

The checks ran on 2026-12-05 in a Claude Code session on Linux aarch64 with an independent Haiku subagent, npm absent from `PATH` and private workspace scratch storage. The report was checked against the logs.

| Check | Result |
| --- | --- |
| `python3 -m unittest discover -s tests -v` with `HULL_REFERENCE_DIR=../hull-core` | 27 tests: 6 failures and 3 errors. The mirror smoke cases get HTTP 403 from the local mirror stub. The build cases, and the cross-validation against `hull-core` that now runs, stop with `FileNotFoundError` for the generated `x86_64` mirror profile on this aarch64 host. |
| Same suite on `main` (`1ba4dc0`, exported, old variable names) | 27 tests: the same failures and errors, except the cross-validation, which was skipped because no reference checkout sits beside the export. The extra failure has the same cause as the errors that `main` already shows. |
| `python3 -I ../hull-core/tools/legacy-names.py .` | Before the sync, it reported only the main spec lines that the deltas rename. After the sync it passed (exit 0). |
| `openspec validate rename-to-hull --strict`, `openspec validate --specs`, `git diff --check` | Passed. |
