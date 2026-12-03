# SDD Harness

A template for running **Spec Driven Development (SDD)** with Claude Code subagents. A leader turns a spec into a plan and tasks, a developer implements them, and independent reviewers check the result. Every step is recorded in an append-only log, and hooks restrict what each agent may write.

Copy `.claude/` into a repo, run `/sdd init`, fill in the generated `AGENTS.md` and `docs/ARCHITECTURE.md`, and run `/sdd <feature>`.

## How it works

```
spec.md ──► plan.md + tasks.md ──► spec-reviewer ──► approvals ──► developer ──► reviewers ──► done
 (user + leader,                    (consistency)    (3 boxes)     (per task)    (per task)
  or a Jira/Linear ticket)
```

1. **Spec.** Written by you and the leader, or imported from a ticket. Requirements have ids (`REQ-01`...) and verifiable acceptance criteria.
2. **Plan and tasks.** The leader derives `plan.md` and `tasks.md` following `AGENTS.md`.
3. **Consistency review.** `spec-reviewer` compares spec, plan and tasks and reports gaps and contradictions.
4. **Approval.** The plan is executable only when `plan.md#Approvers` has `spec-reviewer`, `leader` and `user` ticked. Changing spec, plan or tasks afterwards resets all three.
5. **Implementation.** The developer takes tasks in dependency order, one commit per task.
6. **Review.** Each task's assigned `Reviewers` approve or request changes (max 3 cycles, then the leader escalates to you). A task is `done` only when **all** its reviewers approved.

### Who talks to whom

Claude Code subagents cannot call each other or ask you questions. The **main session is the orchestrator**: it launches each agent, reads the `## RESULT` block the agent ends with, and routes it (a developer `QUESTION` goes to the leader; a leader `ESCALATE` becomes a question to you). The `/sdd` skill (`.claude/skills/sdd/SKILL.md`) contains this routing logic.

```
## RESULT
status: DONE | QUESTION | ESCALATE | CHANGES_REQUESTED | APPROVED
to: leader | user | developer | reviewer | security-reviewer | orchestrator
details: ...
```

## Agents

| Agent | Model | Role | Tools |
|---|---|---|---|
| `leader` | opus | Writes/imports the spec, derives plan and tasks, manages Approvers, answers developer questions (escalates to you if it cannot), closes tasks | Read, Grep, Glob, Write/Edit (only `specs/`), Bash (log append only) |
| `spec-reviewer` | sonnet | Reports requirements without a task, tasks without a requirement, contradictions and unverifiable criteria. Modifies nothing | Read, Grep, Glob, Bash (log append only) |
| `developer` | sonnet | Implements tasks, asks the leader instead of assuming, sets task status, commits | Read, Edit, Write, Grep, Glob, Bash (denylist) |
| `reviewer` | opus | Checks tasks against spec/plan/`ARCHITECTURE.md`/`AGENTS.md`, runs tests, lint and build, and checks the tests are meaningful | Read, Grep, Glob, Bash (non-mutating) |
| `security-reviewer` | opus | Secrets, least privilege, outdated dependencies, injection and other gaps; requests fixes from the developer | Read, Grep, Glob, Bash (non-mutating) |

Agent definitions live in `.claude/agents/`. You can add more reviewers: list them in a task's `Reviewers:` field and a task is not `done` until each one approves.

## Repository layout

```
.claude/
  agents/                      # the five subagents
  skills/sdd/SKILL.md          # orchestration (/sdd, /sdd init)
  skills/sdd/templates/
    project/AGENTS.md          # flow conventions + checklist of what each repo must define
    project/ARCHITECTURE.md    # architecture template (leader plans from it, reviewer checks against it)
    spec/                      # spec.md plan.md tasks.md status.md, copied per feature
  hooks/guard-bash.sh          # Bash permission guard (profiles: append-only | verify | developer)
  hooks/guard-write.sh         # Write/Edit permission guard (profiles: leader | developer)
  hooks/tests/test-guards.sh   # smoke tests for the hooks
```

## Getting started

1. Copy `.claude/` into your repo (merge it if the repo already has one). Requires `jq`.
2. Run `/sdd init`. It creates `AGENTS.md` and `docs/ARCHITECTURE.md` from the templates only if they do not exist, checks `jq` and the hooks, and lists the pending `TODO`s. It never overwrites and does not create `specs/`.
3. Fill in the `TODO`s in `AGENTS.md` (test/lint/build commands, git policy, security rules, ...) and `docs/ARCHITECTURE.md` (`/sdd init` can propose values from the repo). The agents depend on them: anything undefined is asked to the leader, not assumed.
4. Start a feature: `/sdd my-feature`, or `/sdd PROJ-123` to import a Jira/Linear ticket. This creates `specs/my-feature/` from the templates.
5. Approve the plan when asked. Nothing is implemented before you do.

## File formats

**`plan.md#Approvers`**
```
- [x]  spec-reviewer - 2026-12-02 22:15
- [x]  leader - 2026-12-02 22:15
- [ ]  user - <timestamp>
```
`spec-reviewer` does not edit files: it records `APPROVED` in `status.md` and the leader ticks its box citing that entry. The `user` box is ticked only after your explicit approval.

**`tasks.md`**, per task
```
### T-01 Short title
- Covers: REQ-01, REQ-02
- Acceptance: verifiable criteria
- Depends on: none
- Reviewers: reviewer, security-reviewer
- Status: todo
```
States: `todo → in-progress → blocked → in-review → changes-requested → done`. The developer sets `in-progress`, `blocked` and `in-review`; the leader sets `done`.

**`status.md`**, append-only log: `YYYY-MM-DD HH:MM | agent | T-xx | EVENT | notes`

Events: `SPEC_DRAFTED`, `PLAN_DRAFTED`, `CLARIFICATION_REQUESTED`, `SPEC_REVIEWED`, `APPROVED`, `PLAN_RESET`, `ANSWERED`, `TASK_STARTED`, `QUESTION`, `BLOCKED`, `READY_FOR_REVIEW`, `REVIEW_OK`, `CHANGES_REQUESTED`, `VULNS_FOUND`, `DONE`.

Agents write it only with:
```
echo "$(date '+%Y-%m-%d %H:%M') | reviewer | T-01 | REVIEW_OK | tests 24/24" >> specs/my-feature/status.md
```

## Permissions

Each agent declares `PreToolUse` hooks in its frontmatter; they apply only while that agent runs.

| Guard | Profile | Effect |
|---|---|---|
| `guard-bash.sh` | `append-only` (leader, spec-reviewer) | Only the `echo ... >> specs/<name>/status.md` form. The text may contain `$(date '+%Y-%m-%d %H:%M')` and nothing else that expands (no `$`, backticks, quotes or backslashes) |
| | `verify` (reviewer, security-reviewer) | The log echo, or non-mutating commands. Blocks redirections, `rm`/`mv`/`cp`/`tee`, `sed -i`, git mutations, dependency installs, `sudo`, `curl \| sh` |
| | `developer` | Broad Bash with a denylist: recursive/forced `rm`, `sudo`, `git push`, destructive git, `--no-verify`, `--force`, dependency installs (ask the leader), piping downloads to a shell, redirecting outside the project |
| `guard-write.sh` | `leader` | Write/Edit only under `specs/` |
| | `developer` | Code and `specs/*/tasks.md` only; blocks `spec.md`, `plan.md`, `docs/`, `AGENTS.md`, `.claude/` |
| both | all | `status.md` can never be edited with Edit/Write, only appended with the echo form |

A blocked call exits with code 2 and a message explaining what is allowed. The log `echo` must be the **only** command in its Bash call: a leading `cd`, an absolute path or two chained echoes are rejected.

To loosen or tighten a role, edit its `tools:` and `hooks:` in `.claude/agents/<name>.md`, or the guard scripts.

Run the hook tests with:
```
bash .claude/hooks/tests/test-guards.sh
```

## Limitations

- **The hooks are a best-effort barrier, not a sandbox.** They pattern-match commands; a determined agent could find a gap. Use OS-level isolation if you need a real boundary.
- The leader has no Jira/Linear access of its own: the orchestrator fetches the ticket and passes it in.
- Agents cannot read `status.md` through Bash (only the log echo is allowed there); they use the Read tool.
- Specs live in `specs/<name>/` at the project root, since the hooks match that relative path.
- The harness was exercised end to end by hand up to the review of a second task (including spec-review loops, resets of the approvals and escalations). The `/sdd` skill itself has not been invoked yet, and Python 3.8 compatibility of that run was checked only by parsing.
