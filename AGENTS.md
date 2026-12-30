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

## Drawing and document safeguards

- Keep authoritative geometry independent of screen pixels. Define image, physical
  paper, and viewport coordinate spaces and explicit transforms between them.
  Test orientation, margins, scaling, and coordinate round trips.
- Preserve accepted original geometry. Clipping, simplification, sorting, and
  stroke reversal create separate derived results with recorded operations;
  never silently overwrite the original or change export/plotting semantics.
- Bound image decoding, geometry batches, queued preview/progress updates, and
  retained results. Define backpressure and cancellation cleanup. Measure large
  inputs and repeated run/cancel cycles for memory growth, not only single runs.
- Treat images and project files as untrusted input. Validate format versions,
  sizes/counts, finite numeric values, and geometry references before allocation
  or use. Confine package paths to the document, including symlink resolution;
  reject malformed data without damaging an existing valid project.
- Keep portable Rust behavior testable without SwiftUI/AppKit or a running Mac UI.
  Add Windows/Linux core CI when portable Rust code arrives, alongside macOS
  integration checks; do not claim portability until those platforms are verified.
- Passing engineering checks and receiving merge approval do not establish
  artistic acceptance. Record user visual judgment separately; use physical plots
  when required by the artistic evaluation gate.

## Current verification commands

Run from the repository root and report actual results:

- `swift build` — build the current Swift executable shell.
- `swift run DrawingBotMac` — launch for manual native UI checks; launching alone
  does not verify interactions or drawing behavior.
- `git diff --check` — check uncommitted diff whitespace. For committed PR changes,
  use `git diff --check origin/main...HEAD` after fetching the base.
- Check local documentation links and consistency for prose-only changes; an
  application rebuild is not required for documentation alone.

The [native capability benchmark](docs/NATIVE_BENCHMARKS.md) documents the separate
`scripts/measure-reference.sh` command for producing and measuring V4 fixtures.

- `scripts/check.sh` — run shell syntax checks, build the Swift app, and check
  source image decoding, orientation, Sketch Lines input validation,
  preview fixture loading, and job lifecycle.
- `scripts/check-preview-fixture.sh /path/to/fixture-output` — also load and
  validate both measured large-drawing fixtures.
- `scripts/measure-preview.sh /path/to/drawing.geometry.json /path/to/new-output`
  — capture a release navigation replay with Instruments. See the
  [benchmark procedure](docs/NATIVE_BENCHMARKS.md) for the trace summary.

- `scripts/measure-capability.sh /path/to/source.jpg /path/to/new-output`
  — capture linked release generation, cancellation, export, and reopen with
  Instruments. See the [full-slice evidence](docs/NATIVE_CAPABILITY_EVIDENCE.md).
- `scripts/check.sh /path/to/Mountain.jpg --compare` — also run Rust formatting,
  Clippy, adapter unit tests, and both Swift-linked probes with the sibling
  checkout available. See [bridge setup](docs/RUST_BRIDGE_AUDIT.md).

- `scripts/run-engine.sh` — build and launch the engine-enabled app with the
  authorized sibling checkout and Cargo available.
- `scripts/check-generation.sh` — focused lifecycle checks. With
  `DRAWINGBOT_ENGINE_ARCHIVE` set to the built native archive, pass the Mountain
  and Parrot images to measure repeated actual job cancellations.

- `scripts/check-svg.sh [geometry.json ...]` — test the independent Rust SVG
  core and Swift-linked XML, physical dimensions, endpoint and pen order checks.
  Pass measured fixture geometry paths for representative large export checks.

- `scripts/run-project.sh` — launch with the portable project core and no
  reference generator dependency.
- `scripts/check-project.sh [source.jpg ...]` — validate v1 persistence,
  round trips and failure paths. Provide `DRAWINGBOT_ENGINE_ARCHIVE` for
  representative generated-drawing round trips.

Automated checks cover the preview fixture reader, generation controller, SVG export and project persistence. App presentation timing is a separate check. The private V4 source dependency requires an authorized checkout for bridge
checks. Keep this inventory current when adding verification tooling.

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
- Use `main` as the sole long-lived integration branch; do not introduce a
  separate develop or release integration branch. Develop changes on short-lived
  feature branches and merge reviewed work back into `main`.
- Start from current `main`; update from `origin/main` when a remote exists.
- Create `codex/issue-<number>-<short-slug>` before implementation. Reuse an existing
  matching issue branch; sync stale branches with current main without losing work.
- Keep one issue per branch/PR unless explicitly approved otherwise. Make small,
  meaningful commits and update the issue at major milestones.
- Track Todo → In Progress → In Review → Done; mark Done after accepted work merges.
- Run relevant macOS Swift/Rust checks and behavioral verification before a PR.
- Open a draft PR targeting `main` after checks pass, unless asked for an earlier
  draft. Reference the issue in the title where practical, include `Closes #<number>`
  when appropriate, and report verification and material limitations in the body.
- Prefer squash merge. Never merge without explicit user acceptance or instruction;
  normal CLI command authorization does not waive this acceptance gate.
- Avoid unrelated changes, direct feature work on main, duplicate issue branches,
  and one giant commit when useful working checkpoints are practical.

### Agent execution and verification

Use a clear task → isolated feature branch → implement and verify → review
against acceptance criteria → user acceptance → merge to `main` loop.

- Keep tasks and PRs small and reviewable, with concrete acceptance criteria.
  Use issues for meaningful implementation; scoped maintenance may be issue-free.
  Post useful milestone updates rather than routine command logs.
- Use a separate Git worktree and feature branch for each concurrent task/chat.
  Never switch branches in another active task's working directory. Isolate build
  outputs and runtime state when needed; parallel agents are optional.
- Establish a documented, repeatable check entry point early. Run the formatting,
  builds, and focused behavioral tests relevant to the change; add coverage for
  contracts and regressions as behavior arrives. Avoid tests that only restate code.
- Establish macOS PR CI early and require applicable automated checks before merge.
  Keep local and CI check commands aligned. Until CI/required-check enforcement is
  implemented, report that gap and local evidence explicitly; written policy is
  not evidence that automation exists or passed.
- Review the final diff against acceptance criteria and architecture boundaries
  after implementation. Fix findings and rerun affected checks. An additional
  agent review may help but does not replace behavioral evidence or user acceptance.
- For UI, integration, persistence, and performance work, verify the relevant
  running-app behavior and representative data, not just compilation. Record
  commands, outcomes, and material limitations in the PR; distinguish untested
  behavior from verified results and technical readiness from artistic approval.
- Keep AGENTS.md concise and actionable; place detailed procedures in
  docs/DEVELOPMENT_WORKFLOW.md and enforce critical checks through automation
  where practical. Scale process to risk without adding approval stops for
  routine authorized work. Explicit user acceptance remains required for merge.

Until a GitHub remote exists, use `codex/<short-slug>` branches from local main,
record scope/acceptance and progress locally, and commit verified work for review.
Do not invent issue numbers or claim a PR was created. See the local-only process
in docs/DEVELOPMENT_WORKFLOW.md. Do not publish a remote without user direction.

Routine non-destructive `gh` issue, label, repository, and PR workflow commands are
approved by default; do not repeatedly ask for permission. Merge still requires
explicit acceptance. Do not infer permission for destructive operations or remote
publication from routine command approval.

## Shared knowledge vault: m-mind

Use `/Users/mlutze/dev/m-mind` as this project's persistent knowledge vault.
The project identifier is `drawingbot-mac`; `drawingbot-v4` is its migration
context. All `wiki/` paths below are relative to the vault, not this repository.
Keep DrawingBotMac as the primary project folder and attach m-mind as a secondary
folder for vault access. Do not assume secondary-folder instructions load automatically.

Before using the vault:

- Explicitly read `/Users/mlutze/dev/m-mind/AGENTS.md` and follow its rules for
  every vault change.
- Search `/Users/mlutze/dev/m-mind/wiki/index.md` first, then read relevant
  maintained pages and their cited sources.
- Consult existing DrawingBot native redesign and project-separation decisions
  before significant design choices; distinguish accepted decisions from proposals.

During project work:

- Consult relevant vault knowledge before significant design decisions.
- Record significant agreed decisions under
  `wiki/analyses/drawingbot-mac-<decision-slug>.md`.
- Include context, alternatives, decision, rationale, consequences, status, and
  supporting evidence. Clearly label proposed decisions and unresolved questions.
- Save durable project knowledge in the appropriate wiki section, with
  `drawingbot-mac` in filenames and tags; link related DrawingBotV4 knowledge.
- Link related pages, update `wiki/index.md`, and append an activity entry to
  `wiki/log.md` for vault maintenance, substantial queries, and decision updates.
- Preserve superseded decisions and link to replacements rather than deleting history.
- Keep implementation-specific setup and usage documentation in DrawingBotMac;
  link it from the vault instead of maintaining duplicate copies.
- Never modify immutable vault sources during normal maintenance.
