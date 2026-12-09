# Main and feature branch workflow

Status: In Review
Branch: codex/main-branch-workflow

Scope: adopt the user-requested single main integration branch, with development
on short-lived feature branches and accepted PRs merged back into main.

Acceptance: AGENTS.md, README and development workflow consistently name main;
retain issue branches, draft PRs, relevant verification, squash preference and
explicit acceptance before merge. Correct the stale no-remote assertion and update
existing backlog instructions/links. Preserve historical notes and existing work.

Verification: documentation consistency, local links and git diff --check.
Prose-only change; no application build required.

The portable-core architecture commit remains on codex/portable-core-guidance
for separate review; the new branch policy resolves its recorded PR-target blocker.

Follow-up: the user accepted the agent workflow recommendations. Added guidance
for isolated concurrent worktrees, an early repeatable check entry point and macOS
PR CI, final-diff/acceptance review, runtime evidence and lightweight administration.
This change documents requirements; it does not implement CI or branch protection.

Follow-up: added user-approved drawing/document safeguards and an inventory of
available verification commands and missing tooling to AGENTS.md. Guidance covers
coordinate transforms, original/derived geometry, bounded memory/preview queues,
untrusted file validation, portable-core tests, and separate artistic acceptance.
