# SDD Harness

A template for running **Spec Driven Development (SDD)** with Claude Code subagents. ODIN turns a spec into a plan and tasks, TELCHAR implements them, and independent reviewers check the result. Every step is recorded in an append-only log, and hooks restrict what each agent may write.

Install it in a repo with one command (see [Installation](#installation)), run `/sdd init`, fill in the generated `AGENTS.md` and `docs/ARCHITECTURE.md`, and run `/sdd <feature>`.

## How it works

```
spec.md        ──► plan.md + tasks.md ──► MIMIR       ──► approvals ──► TELCHAR  ──► reviewers ──► HEIMDALL    ──► PR
user + THOTH       ODIN                   consistency     3 boxes       per task     per task      integration
or Jira/Linear
```

1. **Spec.** Written by you and THOTH, or imported from a ticket. Requirements have ids (`REQ-01`...) and verifiable acceptance criteria.
2. **Plan and tasks.** ODIN derives `plan.md` and `tasks.md` following `AGENTS.md`. When an architecture decision is needed, ODIN or you can consult ATHENA (Architect / Planner), which returns a design proposal saved in `specs/<name>/arch/ARCH-NN.md`. ODIN decides what goes into the plan; a proposal you asked for is applied only if you accept it, and it returns to the step where you asked (spec or plan).
3. **Consistency review.** `mimir` compares spec, plan and tasks and reports gaps and contradictions.
4. **Approval.** You approve the plan, and ODIN then ticks `mimir`, `odin` and `user` in `plan.md#Approvers` in a single run. The plan is executable only with all three ticked. Changing spec, plan or tasks afterwards resets all three.
5. **Implementation.** The orchestrator makes sure the work happens on a feature branch (it creates `feat/<name>` if you are on the base branch) and records the base in the log (`FLOW_STARTED`). TELCHAR takes tasks in dependency order, one commit per task.
6. **Review.** The orchestrator first runs the test, lint, type-check and build commands from `AGENTS.md` once on the task's commit (`VERIFIED`). A red commit goes straight back to TELCHAR (`VERIFY_FAILED`) and no reviewer runs on it; reviewers receive the result instead of rerunning the suite. Each task's assigned `Reviewers` then review it in full and approve or request changes. After a fix (a new commit, never an amend), only the reviewers that asked for changes re-review, and only the fix diff (`DELTA` mode); max 3 cycles, then ODIN escalates to you. A task is `done` when the latest verdict of **each** of its reviewers is `REVIEW_OK`. The orchestrator closes clean tasks itself; ODIN is consulted only when a reviewer approved with a medium-or-higher observation. Within a session the orchestrator continues the same agent (`SendMessage`) for answers, corrections and `DELTA` re-reviews, so it keeps its context instead of starting cold.

7. **Integration review.** After all tasks are `done`, HEIMDALL reviews the complete PR diff against the local base branch, which the flow assumes is up to date with the remote; every verdict carries a warning saying so. Approval (`READY_FOR_PR`) is recorded for the reviewed base and head, so resuming the flow does not repeat the same review. If it requests changes (`INTEGRATION_CHANGES_REQUESTED`), ODIN reopens the affected tasks, even `done` ones, with a `Reopened:` note, and they go through step 6 again (max 3 integration rounds). A PR still requires your authorization.

**Lite mode** (`/sdd <name> --lite`, or when you accept the orchestrator's offer) is for small changes of at most 2 tasks without architecture decisions. ODIN writes spec, plan and tasks in one run (`LITE` mode), MIMIR and ATHENA are skipped (ODIN does the coverage checks and ticks `mimir - skipped (lite)`), and with a single task the integration review is skipped too. Your plan approval, the auth/authz rules and the per-task review stay the same.

**Auth/authz is always your decision.** Auth/authz is reviewed on every task: by TALOS in detail when it is a reviewer of the task (ARGUS then only checks that every entry point in the diff is in the plan), otherwise by ARGUS. ODIN asks about every entry point in a single round while drafting the spec, and may answer a later question itself only when `## Auth decision` already quotes you for that same entry point and exposure. No agent can accept "no auth by design", "local tool" or "non-goal": the only valid decision is your answer, quoted verbatim with its date in the spec's `## Auth decision`. A finding without it is logged as `ESCALATED` and comes to you; changing that decision resets the approvals.

### Who talks to whom

Claude Code subagents cannot call each other or ask you questions. The **main session is the orchestrator**: it launches each agent, reads the `## RESULT` block the agent ends with, and routes it (a `QUESTION` from TELCHAR goes to ODIN; an `ESCALATE` from ODIN becomes a question to you). The `/sdd` skill (`.claude/skills/sdd/SKILL.md`) contains this routing logic.

```
## RESULT
status: DONE | QUESTION | ESCALATE | CHANGES_REQUESTED | APPROVED
to: odin | user | telchar | argus | talos | orchestrator
details: ...
```

## Agents

| Agent | Model | Role | Tools |
|---|---|---|---|
| Odin (leader) (`odin`) | opus | Writes/imports the spec as THOTH (Spec Writer, `DRAFT_SPEC`), derives plan and tasks, or all three at once in lite mode, manages Approvers, answers TELCHAR’s questions (escalates to you if it cannot), judges task closures with open observations | Read, Grep, Glob, Write/Edit (only `specs/`), Bash (log append only) |
| Athena (architect and planner) (`athena`) | opus | Consulted by ODIN or by you while planning: proposes approach, alternatives and trade-offs, affected components, risks and a task split, checked against `ARCHITECTURE.md`. Raises auth/authz as questions for you. Modifies nothing; ODIN decides | Read, Grep, Glob, Bash (non-mutating) |
| Mimir (spec reviewer) (`mimir`) | sonnet | Reports requirements without a task, tasks without a requirement, contradictions and unverifiable criteria. Modifies nothing | Read, Grep, Glob, Bash (log append only) |
| Telchar (developer) (`telchar`) | sonnet | Implements tasks, asks ODIN instead of assuming, sets task status, commits | Read, Edit, Write, Grep, Glob, Bash (denylist) |
| Argus (code reviewer) (`argus`) | opus | Checks tasks against spec/plan/`ARCHITECTURE.md`/`AGENTS.md`, uses the orchestrator's test/lint/build result for the commit (runs targeted tests itself), checks the tests are meaningful, and reviews auth/authz on every task (delegates the detail to `talos` when it is also a reviewer) | Read, Grep, Glob, Bash (non-mutating) |
| Talos (security reviewer) (`talos`) | opus | Auth/authz of every entry point, secrets, least privilege, outdated dependencies, injection and other gaps; requests fixes from TELCHAR or escalates auth decisions | Read, Grep, Glob, Bash (non-mutating) |
| Heimdall (integration reviewer) (`heimdall`) | opus | Reviews the full PR diff for cross-task regressions, compatibility and integration coverage | Read, Grep, Glob, Bash (non-mutating) |

Agent definitions live in `.claude/agents/`. You can add more reviewers: list them in a task's `Reviewers:` field and a task is not `done` until each one approves. A new reviewer must include the "Authentication and authorization (mandatory on every review)" section (copy it from `argus.md`), the `FULL`/`DELTA` modes and the `auth/authz:` line in its `RESULT`.

Every task lists at least `argus`; tasks that create or change an entry point also list `talos`.

## Repository layout

```
install.sh                     # installer (curl ... | bash), not copied into projects
.claude/
  agents/                      # the seven subagents
  skills/sdd/SKILL.md          # orchestration (/sdd, /sdd init)
  skills/sdd/templates/
    project/AGENTS.md          # flow conventions + checklist of what each repo must define
    project/ARCHITECTURE.md    # architecture template (ODIN plans from it, ARGUS checks against it)
    spec/                      # spec.md plan.md tasks.md status.md, copied per feature
  hooks/guard-bash.sh          # Bash permission guard (profiles: append-only | verify | developer)
  hooks/guard-write.sh         # Write/Edit permission guard (profiles: leader | developer)
  hooks/tests/test-guards.sh   # smoke tests for the hooks
```

## Installation

From the root of the project where you want to use the harness:

```bash
curl -fsSL https://raw.githubusercontent.com/MoisesArevalo/ayni-harness/main/install.sh | bash
```

Pin a version (recommended, so every project and teammate gets the same harness):

```bash
curl -fsSL https://raw.githubusercontent.com/MoisesArevalo/ayni-harness/main/install.sh | bash -s -- --version v0.1.0
```

If you prefer to read the script before running it:

```bash
curl -fsSL https://raw.githubusercontent.com/MoisesArevalo/ayni-harness/main/install.sh -o install.sh
less install.sh
bash install.sh --version v0.1.0
```

**What it does**

- Copies into `.claude/` only the files the harness owns: `agents/` (the seven subagents), `hooks/` and `skills/sdd/` (including the templates). Other files in `.claude/` (your settings, other agents or skills) are not touched.
- Creates `AGENTS.md` and `docs/ARCHITECTURE.md` from the templates **only if they do not exist** (same rule as `/sdd init`). It never creates or touches `specs/`.
- Writes `.claude/.sdd-harness`, a manifest with the installed version and files, used for updates and uninstalling. Commit it together with `.claude/`.
- Runs the hook tests at the end.
- If a file with the same name as a harness file already exists and was not installed by the harness (e.g. your own `.claude/agents/argus.md`), it stops and lists it. Use `--force` to overwrite.

**Requirements:** `bash`, `curl` or `wget`, `tar`, `jq` and GNU `realpath` (on macOS: `brew install jq coreutils`). The installer refuses to continue without `jq`: the hooks parse their input with it, and without it they would let every command through.

**Options**

| Option | Effect |
|---|---|
| `--version <ref>` | Tag, branch or commit to install. Default: `$SDD_HARNESS_VERSION` or `main` |
| `--dir <path>` | Project to install into. Default: the git root of the current directory |
| `--sha256 <hex>` | Verify the downloaded tarball before extracting it |
| `--source <path>` | Install from a local clone instead of downloading (useful while developing the harness) |
| `--no-init` | Do not create `AGENTS.md` / `docs/ARCHITECTURE.md` |
| `--force` | Overwrite `.claude/` files with the same name that the harness did not install |
| `--dry-run` | Show what would change without writing anything |
| `--uninstall` | Remove the harness files listed in the manifest. `AGENTS.md`, `docs/` and `specs/` stay |

**Update:** run the same command again with the new `--version`. It updates the changed files, removes the ones a newer version no longer ships, and never touches `AGENTS.md`, `docs/` or `specs/`.

**Private fork:** set `GITHUB_TOKEN` (with read access to the repo) and `SDD_HARNESS_REPO=owner/repo`. Download the script itself with the same token, e.g. `gh api repos/owner/repo/contents/install.sh -H "Accept: application/vnd.github.raw" | bash`.

**Verifying a release:** compute the tarball's checksum once and pass it with `--sha256`:

```bash
curl -fsSL https://github.com/MoisesArevalo/ayni-harness/archive/v0.1.0.tar.gz | sha256sum
```

## Getting started

1. Install the harness (see [Installation](#installation)).
2. Run `/sdd init`. It creates `AGENTS.md` and `docs/ARCHITECTURE.md` from the templates only if they do not exist, checks `jq` and the hooks, and lists the pending `TODO`s. It never overwrites and does not create `specs/`.
3. Fill in the `TODO`s in `AGENTS.md` (test/lint/build commands, git policy, security rules, ...) and `docs/ARCHITECTURE.md` (`/sdd init` can propose values from the repo). The agents depend on them: anything undefined is asked to ODIN, not assumed.
4. Start a feature: `/sdd my-feature`, or `/sdd PROJ-123` to import a Jira/Linear ticket. This creates `specs/my-feature/` from the templates.
5. Approve the plan when asked. Nothing is implemented before you do.

## File formats

**`spec.md#Auth decision`** (mandatory; without it ODIN does not plan and the plan cannot be approved)
```
## Auth decision
- Entry point: POST /run
- Who can call it: any process that reaches the port
- Authentication required: API key in header
- Unauthenticated caller could: trigger paid LLM calls
- Bind-address policy: 127.0.0.1 by default; --host requires the API key
- User decision, quoted verbatim: > "Require an API key, even locally." (2026-12-03 18:40)
```
`plan.md` has an "Entry points and auth" table that maps each entry point to that decision.

**`plan.md#Approvers`**
```
- [x]  mimir - 2026-12-02 22:15
- [x]  odin - 2026-12-02 22:15
- [ ]  user - <timestamp>
```
`mimir` does not edit files: it records `APPROVED` in `status.md` and ODIN ticks its box citing that entry. In lite mode the box reads `[x]  mimir - skipped (lite) <timestamp>`. The `user` box is ticked only after your explicit approval.

**`tasks.md`**, per task
```
### T-01 Short title
- Covers: REQ-01, REQ-02
- Acceptance: verifiable criteria
- Depends on: none
- Reviewers: argus, talos
- Status: todo
```
States: `todo → in-progress → blocked → in-review → changes-requested → done`. TELCHAR sets `in-progress`, `blocked` and `in-review`; the orchestrator (or ODIN, when a judgment is needed) sets `done`. When the integration review requests changes, ODIN reopens a task (`done` → `changes-requested`) and adds `- Reopened: <timestamp> by heimdall: <finding>` below its `Status`.

**`status.md`**, append-only log: `YYYY-MM-DD HH:MM | agent | T-xx | EVENT | notes`

Events: `FLOW_STARTED` (logged by the orchestrator: base branch and SHA, feature branch), `VERIFIED`/`VERIFY_FAILED` (the orchestrator's test/lint/build run on a commit, with `head=<sha>`), `SPEC_DRAFTED`, `PLAN_DRAFTED`, `ARCH_REQUESTED` (ODIN or you asked ATHENA; records the `ARCH-NN` id, requester and mode), `ARCH_PROPOSED` (ATHENA returned a proposal, saved as `specs/<name>/arch/ARCH-NN.md`), `ARCH_BLOCKED` (ATHENA lacks context), `ARCH_ACCEPTED`/`ARCH_DISCARDED` (your decision on a proposal you asked for), `CLARIFICATION_REQUESTED`, `SPEC_REVIEWED`, `APPROVED`, `PLAN_RESET`, `ANSWERED`, `TASK_STARTED`, `QUESTION`, `BLOCKED`, `READY_FOR_REVIEW`, `REVIEW_OK`, `CHANGES_REQUESTED`, `VULNS_FOUND`, `ESCALATED` (auth/authz finding without a recorded user decision), `DONE` (logged by the orchestrator, or by ODIN), `LITE_MODE` (`on`/`off`, logged by the orchestrator with your answer), `TASK_REOPENED` (ODIN reopened a task after the integration review), `INTEGRATION_CHANGES_REQUESTED` (HEIMDALL requested changes), `READY_FOR_PR` (HEIMDALL approved a specific base and head).

Agents write it only with:
```
echo "$(date '+%Y-%m-%d %H:%M') | argus | T-01 | REVIEW_OK | tests 24/24" >> specs/my-feature/status.md
```

## Permissions

Each agent declares `PreToolUse` hooks in its frontmatter; they apply only while that agent runs.

| Guard | Profile | Effect |
|---|---|---|
| `guard-bash.sh` | `append-only` (odin, mimir) | Only the `echo ... >> specs/<name>/status.md` form. The text may contain `$(date '+%Y-%m-%d %H:%M')` and nothing else that expands (no `$`, backticks, quotes or backslashes) |
| | `verify` (athena, argus, talos, heimdall) | The log echo, or non-mutating commands. Blocks redirections, `rm`/`mv`/`cp`/`tee`, `sed -i`, git mutations, dependency installs, `sudo`, `curl \| sh` |
| | `developer` | Broad Bash with a denylist: recursive/forced `rm`, `sudo`, `git push`, destructive git, `--no-verify`, `--force`, dependency installs (ask ODIN), piping downloads to a shell, redirecting outside the project |
| `guard-write.sh` | `leader` | Write/Edit only under `specs/` |
| | `developer` | Code, plus `specs/*/tasks.md` only to change a task's `- Status:` line to `in-progress`, `blocked` or `in-review` (Edit only; any other changed line is rejected); blocks `spec.md`, `plan.md`, `docs/`, `AGENTS.md`, `.claude/` |
| both | all | `status.md` can never be edited with Edit/Write, only appended with the echo form |

A blocked call exits with code 2 and a message explaining what is allowed. The log `echo` must be the **only** command in its Bash call: a leading `cd`, an absolute path or two chained echoes are rejected.

To loosen or tighten a role, edit its `tools:` and `hooks:` in `.claude/agents/<name>.md`, or the guard scripts.

Run the hook tests with:
```
bash .claude/hooks/tests/test-guards.sh
```

## Limitations

- **The hooks are a best-effort barrier, not a sandbox.** They pattern-match commands; a determined agent could find a gap. Use OS-level isolation if you need a real boundary.
- ODIN has no Jira/Linear access of its own: the orchestrator fetches the ticket and passes it in.
- Agents cannot read `status.md` through Bash (only the log echo is allowed there); they use the Read tool.
- Specs live in `specs/<name>/` at the project root, since the hooks match that relative path.
- The harness was exercised end to end by hand up to the review of a second task (including spec-review loops, resets of the approvals and escalations). The `/sdd` skill itself has not been invoked yet, and Python 3.8 compatibility of that run was checked only by parsing.
