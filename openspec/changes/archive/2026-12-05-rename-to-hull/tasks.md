# Tasks

## 1. Rename

- [x] 1.1 Apply the design's rules to the current-state files, generate the spec deltas, and edit the Purpose sections that name old identifiers. Verify with `openspec validate rename-to-hull --strict` and `openspec validate --specs`.

## 2. Verify

- [x] 2.1 Run `python3 -m unittest discover -s tests -v` with `HULL_REFERENCE_DIR=../hull-core` and compare it with the same run on `main` (the old variable names). Run `python3 -I ../hull-core/tools/legacy-names.py .`, which may report only main specs awaiting the deltas before the sync, and `git diff --check`. Record the results in this change's design.

## Follow-up after closure

- Session smoke tests with a hull launcher on native Linux or WSL, Windows and Apple Silicon, as the README describes.

## Workflow follow-up

- Synchronize the deltas, then archive, commit and merge.
