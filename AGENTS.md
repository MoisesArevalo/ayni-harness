# AGENTS.md

> **Template.** This file travels with the SDD harness. In each repo where it is used, complete the
> "Repo definitions" section (the `TODO`s). The agents read this file before acting; anything not
> defined here they will ask the leader about instead of assuming.

## 1. SDD flow (fixed part of the harness)

Agents in `.claude/agents/`: `leader` (opus), `spec-reviewer` (sonnet), `developer` (sonnet),
`reviewer` (opus), `security-reviewer` (opus). The main session orchestrates them with `/sdd`; the
subagents do not call each other or talk to the user: each one ends with a `## RESULT` block.

```
spec.md  ->  plan.md + tasks.md  ->  spec-reviewer  ->  approvals  ->  developer  ->  reviewers  ->  done
```

- `spec.md`: written by the user and the leader, or imported from a ticket (Jira/Linear). Requirements with ids
  (`REQ-01`...) and **verifiable** acceptance criteria.
- `plan.md` and `tasks.md`: derived by the leader. A plan is executable only when `plan.md#Approvers` has
  `spec-reviewer`, `leader` and `user` ticked. If spec/plan/tasks change afterwards, the approvals are reset.
- `tasks.md`, per task: `Covers` (requirements), `Acceptance` (verifiable), `Depends on`, `Reviewers`, `Status`.
- States: `todo -> in-progress -> blocked -> in-review -> changes-requested -> done`.
  `done` only if **all** assigned `Reviewers` approved (reviewer and/or security-reviewer or others).
- Correction loop: maximum 3 cycles per task; then the leader escalates to the user.
- The developer never edits spec/plan/docs: it asks the leader for the change.
- Log `specs/{name}/status.md`, append-only: `YYYY-MM-DD HH:MM | agent | T-xx | EVENT | notes`.
  Written only with `echo "..." >> specs/{name}/status.md` (the hooks in `.claude/hooks/` block anything else).
- The hooks are a best-effort barrier, not a sandbox. They require `jq`.

## 2. Repo definitions (complete in each project)

What this file is expected to contain. The agents depend on it.

### 2.1 Commands (mandatory: run by developer and reviewer)
- TODO Install dependencies:
- TODO Tests (all):
- TODO Tests for one file/case:
- TODO Lint / format:
- TODO Type-check:
- TODO Build:
- TODO Dependency audit (e.g. `npm audit`, `pip-audit`):
- TODO Secret scan, if any (e.g. `gitleaks`):

### 2.2 Git
- Commits: **Conventional Commits** by default (`feat|fix|docs|refactor|test|chore(scope): summary`). TODO adjust if the repo uses another convention.
- One commit per completed task, including the task id (e.g. `feat(auth): add token refresh (T-03)`).
- TODO Branch convention (e.g. `feat/<name>`).
- TODO PR/merge policy and who does `push` (default: only the user; agents never `push`).

### 2.3 Code and quality
- TODO Language(s), version and package manager.
- TODO Style and folder structure.
- TODO Test strategy (unit/integration, minimum coverage, TDD yes/no, where they live).
- TODO Error handling and logging.

### 2.4 Security
- TODO Secrets management (where they live, never in the repo) and files that must not be committed.
- TODO Dependency policy (minimum versions, licenses, who approves new ones).
- TODO Sensitive data/PII and how it is handled.
- TODO Permissions and environments (which credentials the agents may use, if any).

### 2.5 Process
- TODO Definition of "done" in addition to the flow's.
- TODO How tickets (Jira/Linear) are referenced in specs and commits.
- TODO Rules for deciding which tasks require `security-reviewer`.
- TODO Reference documents (besides `docs/ARCHITECTURE.md`).
