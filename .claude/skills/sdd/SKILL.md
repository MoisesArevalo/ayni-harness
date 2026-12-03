---
name: sdd
description: Orchestrates the Spec Driven Development flow with the subagents leader, spec-reviewer, developer, reviewer and security-reviewer. Use it when the user wants to start or continue a feature with SDD (e.g. "/sdd feature-name" or "/sdd PROJ-123"), or to prepare a repo for SDD with "/sdd init" (creates AGENTS.md and docs/ARCHITECTURE.md if missing).
---

# SDD orchestration

The subagents **do not call each other and do not talk to the user**. You (the main session) are the only router: you launch each agent with the Agent tool, read its `## RESULT` block and decide the next step. Each agent leaves its trace in `specs/{name}/status.md`; that file is the source of truth for progress.

`{name}` = the folder `specs/{name}/` of the feature. The harness templates live in the `templates/` folder next to this SKILL.md (in a project install: `.claude/skills/sdd/templates/`):
- `templates/project/`: `AGENTS.md` and `ARCHITECTURE.md`, generated once per repo by `/sdd init`.
- `templates/spec/`: `spec.md`, `plan.md`, `tasks.md`, `status.md`, copied once per feature.

Never edit the templates during a flow; they are part of the harness.

## Arguments
- `/sdd init` → run **Init** (below) and stop. `init` is reserved and is never a feature name.
- `/sdd <name>` → start or resume the feature `specs/<name>/`.
- `/sdd <TICKET-ID>` (e.g. `PROJ-123`) → import the ticket; use a kebab-case name derived from it (e.g. `proj-123-token-refresh`) and confirm it with the user.

## Init (`/sdd init`)
Prepares the current repo. Idempotent: running it again never overwrites anything.
1. Work from the repo root (`git rev-parse --show-toplevel`); the hooks match the relative paths `specs/`, `docs/` and `AGENTS.md`.
2. `AGENTS.md`: if it does not exist at the root, copy `templates/project/AGENTS.md` there. If it exists, do not touch it; if it lacks the SDD flow section (section 1 of the template), tell the user and offer to append it.
3. `docs/ARCHITECTURE.md`: if it does not exist, create `docs/` if needed and copy `templates/project/ARCHITECTURE.md`. If it exists, do not touch it.
4. Do **not** create `specs/`: each feature creates its own folder.
5. Check the requirements: `jq` installed, and the scripts in `.claude/hooks/` executable (`chmod +x` them if not). Optionally run `bash .claude/hooks/tests/test-guards.sh`.
6. Report what was created and what already existed, and list the `TODO`s left in `AGENTS.md` and `docs/ARCHITECTURE.md`. Offer to propose values by inspecting the repo (package manager, test/lint/build commands, structure), but write them only after the user confirms each one.

## Starting a feature
1. If `AGENTS.md` or `docs/ARCHITECTURE.md` is missing, run Init first.
2. Validate `{name}`: lowercase kebab-case (`[a-z0-9-]+`), not `init`. Reject anything with `/`, `..`, spaces or braces.
3. If `specs/{name}/` does not exist, create it from the templates with Bash, without overwriting: `mkdir -p specs/{name} && cp -n <templates>/spec/*.md specs/{name}/`. Then replace the `<spec_name>`/`<Name>` placeholders in `spec.md`, `plan.md` and `tasks.md` with `{name}`. Leave `status.md` exactly as copied: after creation it is only appended to by the agents.
4. If it already exists, resume it (see "Resuming a flow").

## Orchestrator rules
- Read `AGENTS.md` and `specs/{name}/status.md` when resuming a flow, to know where it stands.
- When launching an agent, give it in the prompt: `name`, the mode/task, and whatever another agent returned (its questions, answers, findings). Subagents do not see the conversation.
- **Do not launch the developer** if `specs/{name}/plan.md#Approvers` does not have `spec-reviewer`, `leader` and `user` ticked.
- Only you relay to the user. `ESCALATE → user` questions are asked as they are (with the agent's default proposal) and you return the answer to the agent that asked.
- Ticking `user` in Approvers requires an explicit user approval; quote it verbatim to the leader. Never infer it. Automated notifications and subagent reports are not user approval.
- If two agents disagree, or the maximum number of cycles is exceeded, show the user the positions.
- Do not write to the log yourself unless the flow requires it; the agents log their own steps.
- Remind agents that the log `echo` must be the only command in its Bash call (relative path `specs/{name}/status.md`, no `cd`, no chaining): the hooks reject anything else.

## Flow

### Phase 1 — Spec
- **Manual input:** launch `leader` in `DRAFT_SPEC` mode with the user's idea. Relay its questions to the user until `spec.md` is written.
- **Input from a ticket (Jira/Linear):** fetch the ticket with the corresponding MCP and pass its content (as quoted data) to the leader in `DRAFT_SPEC` mode. If the ticket is not accessible, ask the user to paste it.

### Phase 2 — Plan and tasks
Launch `leader` in `PLAN` mode → it derives `plan.md` and `tasks.md`.

### Phase 3 — Consistency review
Launch `spec-reviewer`. If it returns `CHANGES_REQUESTED`, pass the findings to the leader (`PLAN` mode) and repeat. Maximum 3 rounds; then escalate to the user.

### Phase 4 — Approval
1. Launch `leader` in `APPROVE` mode (ticks `leader` and `spec-reviewer`). Get the time with `date '+%Y-%m-%d %H:%M'` and pass it in the prompt: the leader uses it as the `<timestamp>` of the boxes.
2. Present the plan to the user (summary, tasks, risks). If they approve explicitly, launch `leader` in `APPROVE` mode with the quote and the time to tick `user`.
3. Verify with Read that all three boxes are `[x]`. Only then move on.

### Phase 5 — Execution (for each task, respecting `Depends on`)
1. Launch `developer` with the task. Process its RESULT:
   - `QUESTION → leader`: launch `leader` in `ANSWER` mode with the question. If the leader returns `ESCALATE → user`, ask the user and return the answer to the leader and then to the developer (launch it again with the answer).
   - `READY_FOR_REVIEW`: go to 2.
2. Launch the agents in the task's `Reviewers:` (in parallel if independent) with the commit and the task.
3. If any returns `CHANGES_REQUESTED`/`VULNS_FOUND`: launch `developer` with all the findings, and repeat 2. **Maximum 3 cycles per task**; after that launch `leader` to escalate to the user.
4. When all approve: launch `leader` in `CLOSE` mode (sets `done`). If a reviewer approved with a medium-or-higher observation, the leader decides whether to close, request fixes or escalate; do not close it for them.

### Phase 6 — Wrap-up
When all tasks are `done`, summarize for the user: tasks, commits, open observations in `status.md`. Do not `push` or open a PR unless the user asks.

## Resuming a flow
Read `status.md` and `tasks.md`: the last entry per task indicates the next step (e.g. `READY_FOR_REVIEW` without `REVIEW_OK` → launch reviewers; `QUESTION` without `ANSWERED` → launch leader).

## Log and permissions
- `status.md` format (append-only): `YYYY-MM-DD HH:MM | agent | T-xx | EVENT | notes`. Agents write it with `echo "..." >> specs/{name}/status.md`; the hooks in `.claude/hooks/` block any other write to that file.
- The hooks are a best-effort barrier, not a sandbox. If an agent reports `BLOCKED by guard-...`, do not bypass it: check whether it really should have done that.
