# DrawingBotMac

## Purpose and boundaries

This is an experimental native macOS drawing studio, separate from DrawingBotV4.
Use SwiftUI for app structure and controls, AppKit when useful for the drawing
surface, and Rust for plotting and geometry hot paths. Store projects locally.
Do not introduce an API server, PostgreSQL, Docker runtime, Python installation
requirement, or AI model dependency without a demonstrated product need.
DrawingBotV4 remains a reference implementation; its web architecture instructions
do not govern this repository. Separation is accepted; replacing V4 is not.

## First vertical slice

Open an image, run one existing Rust method off the UI thread, preview actual
stroke geometry, cancel, export SVG, and save/reopen an accepted result. Test
representative large drawings early. Keep artistic acceptance separate from
technical readiness. See docs/PROTOTYPE_PLAN.md.

## Engineering defaults

- Preserve user workflows, plotting semantics, and export behavior rather than
  translating legacy JavaFX or web implementation patterns literally. Ship thin
  end-to-end slices before attempting full parity.
- Define typed engine/project contracts before implementation. Expose PFM settings
  as metadata/schema where practical rather than hardcoded UI-only forms.
- Keep generators independent and use explicit typed contracts with physical units,
  pen assignments, generator versions, seeds, and stroke provenance.
- Batch geometry across the Rust/Swift boundary; define ownership, errors,
  progress delivery, and cooperative cancellation before expanding integration.
- Use a replaceable drawing surface; avoid one SwiftUI view per stroke.
- Keep source images and guidance immutable/reversible. Save accepted geometry;
  reopening must not silently regenerate a drawing with a different engine.
- Use atomic document saves, explicit format versions, and focused round-trip tests.
- Begin regional styling with non-overlapping regions and explicit ordering.
- Measure before introducing GPU code. AI assistance remains optional.
- Verify Swift with `swift build` and Rust changes with Cargo on macOS. Run focused
  behavioral tests for integration and persistence as those features arrive.
- Document setup and usage here; no machine-specific source paths in application code.
- Review third-party licenses before copying or distributing source/assets.

## Source reference and Git workflow

Use a sibling DrawingBotV4 checkout for initial Rust reuse via a relative Cargo
path dependency when the bridge is introduced; allow a configurable checkout path
in tooling. Record its commit and working-tree state for comparisons. Never
silently alter the reference checkout or discard its local changes. Do not extract
a separate shared-engine repository until actual reuse warrants it.

## Development workflow

Follow docs/DEVELOPMENT_WORKFLOW.md, adapted from DrawingBotV4's AGENTS.md and
README.md. This is the required issue-driven, branch-first workflow:

- Inspect the issue and acceptance target before implementation whenever practical.
- Start from current `master`; update from `origin/master` when a remote exists.
- Create `codex/issue-<number>-<short-slug>` before implementation. Reuse an existing
  matching issue branch; sync stale branches with current master without losing work.
- Keep one issue per branch/PR unless explicitly approved otherwise. Make small,
  meaningful commits and update the issue at major milestones.
- Track Todo → In Progress → In Review → Done; mark Done after accepted work merges.
- Run relevant macOS Swift/Rust checks and behavioral verification before a PR.
- Open a draft PR targeting `master` after checks pass, unless asked for an earlier
  draft. Reference the issue in the title where practical, include `Closes #<number>`
  when appropriate, and report verification and material limitations in the body.
- Prefer squash merge. Never merge without explicit user acceptance or instruction;
  normal CLI command authorization does not waive this acceptance gate.
- Avoid unrelated changes, direct feature work on master, duplicate issue branches,
  and one giant commit when useful working checkpoints are practical.

Until a GitHub remote exists, use `codex/<short-slug>` branches from local master,
record scope/acceptance and progress locally, and commit verified work for review.
Do not invent issue numbers or claim a PR was created. See the local-only process
in docs/DEVELOPMENT_WORKFLOW.md. Do not publish a remote without user direction.

Routine non-destructive `gh` issue, label, repository, and PR workflow commands are
approved by default; do not repeatedly ask for permission. Merge still requires
explicit acceptance. Do not infer permission for destructive operations or remote
publication from routine command approval.

## Shared knowledge vault

Use `/Users/mlutze/dev/m-mind` as the secondary knowledge folder. Read its
AGENTS.md explicitly before use. Search wiki/index.md and relevant maintained
pages and cited sources before significant design decisions. This prototype uses
project identifier `drawingbot-mac`; its migration context is `drawingbot-v4`.
Record significant accepted/proposed decisions distinctly, link related pages,
update the index, and append the activity log. Never modify immutable sources.
Record significant decisions under wiki/analyses/drawingbot-mac-<decision-slug>.md
with context, alternatives, decision, rationale, consequences, status, and evidence.
Use the project slug in filenames and tags; preserve superseded decisions and link
to replacements. Keep DrawingBotMac primary and m-mind secondary; explicitly read
the vault instructions rather than assuming they are loaded automatically.
Keep implementation setup here and link it from the vault.
