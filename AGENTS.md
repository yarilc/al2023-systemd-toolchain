# Repository Guidelines

This repository is a Hull toolchain kit. Its `README.md` describes how to build
and release it.

## Family workspace

<!-- family-workspace:start -->
The Hull repositories are developed as sibling checkouts in one workspace:
`hull-core` (the reference), the six wrappers and the eleven toolchain kits. The
workspace root is not a Git repository: nothing kept there is versioned or
safe from cleanup.

- Family-wide OpenSpec changes and specs live in `hull-core/openspec/`, even
  when a change touches every wrapper or kit. The root `openspec/` only points
  there.
- Artifacts with historical or shared value that cannot be a spec or change of
  `hull-core` go to `hull-core/openspec/workspace-history/`, through a
  `hull-core` commit.
- Shared agent memory lives in `hull-core/openspec/workspace-history/memory/`.
  Read its `README.md` when a session starts. Record there, through a
  `hull-core` commit, what later sessions need and no repository records.
  Agents keep no harness-private memory. Keep every instruction and note
  for agents in `AGENTS.md` or in the shared memory.
- Pinned upstream inputs (agent CLIs, images, kit components, locked
  packages, GitHub Actions) change only to a release that the update
  admission policy admits: see "Updating pinned upstream inputs" in
  `hull-core/docs/propagation.md`.
- Session scratch (logs, check scripts, test temporary directories, disposable
  clones) goes under `.scratch/<topic>/` in the workspace root, never in a
  repository or in a new directory at the root, and is removed once its
  results are recorded.
- An agent that delegates checks to subagents gives each one a prepared script
  with its own scratch directory and log, and checks every report against its
  log.
- Write documentation in English, and talk with the user in Italian.
- On a pushing clone, explicitly enable the reviewed privacy hooks with
  `python3 -I .github/scripts/privacy.py hooks install`. If hooks are absent
  or use a custom path, run `python3 -I .github/scripts/privacy.py check --ref <ref>`
  for every proposed branch and tag. See `hull-core/docs/propagation.md` for
  activation, updates and manual integration.
- Commit and merge locally; push only when the user asks.
<!-- family-workspace:end -->
