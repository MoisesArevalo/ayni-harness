# SDD Harness

A template for running **Spec Driven Development (SDD)** with Claude Code subagents. ODIN turns a spec into a plan and tasks, TELCHAR implements them, and independent reviewers check the result. Every step is recorded in an append-only log, and hooks restrict what each agent may write.

Install it in a repo with one command (see [Installation](#installation)), run `/sdd init`, fill in the generated `AGENTS.md` and `docs/ARCHITECTURE.md`, and run `/sdd <feature>`.

## How it works

```
spec.md        ──► plan.md + tasks.md ──► MIMIR       ──► approvals ──► TELCHAR  ──► reviewers ──► HEIMDALL + TALOS ──► PR
user + THOTH       ODIN                   consistency     3 boxes       per task     per task      integration
or Jira/Linear
```

1. **Spec.** Written by you and THOTH, or imported from a ticket. Requirements have ids (`REQ-01`...) and verifiable acceptance criteria.
2. **Plan and tasks.** ODIN derives `plan.md` and `tasks.md` following `AGENTS.md`. When an architecture decision is needed, ODIN or you can consult ATHENA (Architect / Planner), which returns a design proposal saved in `specs/<name>/arch/ARCH-NN.md`. ODIN decides what goes into the plan; a proposal you asked for is applied only if you accept it, and it returns to the step where you asked (spec or plan).
3. **Consistency review.** `mimir` compares spec, plan and tasks and reports gaps and contradictions.
4. **Approval.** You approve the plan, and ODIN then ticks `mimir`, `odin` and `user` in `plan.md#Approvers` in a single run. The plan is executable only with all three ticked. A material change to spec, plan or tasks afterwards resets all three.
5. **Implementation.** The orchestrator makes sure the work happens on a feature branch (it creates `feat/<name>` if you are on the base branch) and records the base in the log (`FLOW_STARTED`). TELCHAR takes tasks in dependency order, a single commit per task, and commits code only. Corrections are amended into that commit; a new one is made only when the task's commit is no longer the last one (e.g. a task reopened by the integration review) or is already on a remote. The orchestrator commits `specs/<name>/`, and only that folder, at three moments: when you approve the plan (`docs(sdd): spec and plan for <name>`), when a task is closed (`docs(sdd): close T-xx of <name>`) and at the end if anything is left (`docs(sdd): final log for <name>`). It never pushes, and reviewers exclude `specs/` from their diffs.
6. **Review.** The orchestrator first runs the test, lint, type-check and build commands from `AGENTS.md` once on the task's commit (`VERIFIED`). A red commit goes straight back to TELCHAR (`VERIFY_FAILED`) and no reviewer runs on it; reviewers receive the result instead of rerunning the suite. Each task's assigned `Reviewers` then review it in full and approve or request changes. After a fix (amended into the task's commit), only the reviewers that asked for changes re-review, and only the fix diff (`DELTA` mode); max 3 cycles, then ODIN escalates to you. A task is `done` when the latest verdict of **each** of its reviewers is `REVIEW_OK`. The orchestrator closes clean tasks itself, reading only the log; ODIN is consulted only when a reviewer approved with a medium-or-higher observation. Within a session the orchestrator continues the same agent (`SendMessage`) for answers, corrections and `DELTA` re-reviews, so it keeps its context instead of starting cold.

7. **Integration review.** After all tasks are `done`, two reviewers look at the complete PR diff in parallel: HEIMDALL (cross-task behavior, compatibility, integration tests; it also runs `/code-review` on the diff and confirms each finding before reporting it) and TALOS in `INTEGRATION` mode (security of the whole feature, with the detailed auth/authz review). The diff is taken against the local base branch, which the flow assumes is up to date with the remote; every HEIMDALL verdict carries a warning saying so. A PR needs both approvals for the same base and head: `READY_FOR_PR` from HEIMDALL and `REVIEW_OK` with `auth=none` from TALOS. They are recorded in the log, so resuming the flow does not repeat them, and they stay valid when later commits only touch `specs/`. If either requests changes, ODIN reopens the affected tasks, even `done` ones, with a `Reopened:` note naming who raised the finding, and they go through step 6 again (max 3 integration rounds of the pair). A PR still requires your authorization.

**Lite mode** (`/sdd <name> --lite`, or when you accept the orchestrator's offer) is for small changes of at most 2 tasks without architecture decisions. ODIN writes spec, plan and tasks in one run (`LITE` mode), MIMIR and ATHENA are skipped (ODIN does the coverage checks and ticks `mimir - skipped (lite)`), and with a single task HEIMDALL is skipped too, while TALOS still reviews the whole feature unless it already reviewed that task. Your plan approval, the auth/authz rules and the per-task review stay the same.

**Auth/authz is always your decision**, and agents ask for it only when it is missing. Your decision exists in three forms: the **Auth policy** in `AGENTS.md`, which you write once and applies to every feature; a feature decision in the spec's `## Auth decision`, quoting you verbatim with its date; and your approval of the plan, which covers its "Entry points and auth" table.

An **entry point** is an interface through which a caller outside the process can reach the code: HTTP, RPC or GraphQL routes and WebSocket endpoints, listeners and their bind address, docs/OpenAPI endpoints, webhooks, queue or event consumers, and CLI options that open a listener. The arguments, stdin, files and environment variables of a local process are inputs: they raise no auth question, but their validation is reviewed. A feature without entry points says so, and you confirm it when approving the plan.

An entry point that follows the policy as written raises no question; you see it in the plan table with the line it follows. These cases always come to you when no decision covers them:

| | Case |
|---|---|
| A | Access without authentication, or weaker than the policy or a recorded decision |
| B | A change to roles or permissions |
| C | An entry point in the diff that is not in the approved plan table |
| D | A type of entry point the policy does not cover |

Auth/authz is still reviewed on every task: by TALOS in detail when it is a reviewer of the task (ARGUS then only checks that every entry point in the diff is in the plan), otherwise by ARGUS. Code that does not enforce what you decided goes back to TELCHAR as `CHANGES_REQUESTED`; a finding that needs a decision is logged as `ESCALATED` and comes to you. No agent can accept "no auth by design", "local tool" or "non-goal". Recording a decision resets the approvals only when it changes the requirements, the tasks or the plan's approach.

### Who talks to whom

Claude Code subagents cannot call each other or ask you questions. The **main session is the orchestrator**: it launches each agent, reads the `## RESULT` block the agent ends with, and routes it (a `QUESTION` from TELCHAR goes to ODIN; a `CLARIFICATION_REQUESTED` from ODIN becomes a question to you). The `status` of a `RESULT` is always the event of the last line the agent logged in that run, so `status.md` and the live flow use the same words, and `to:` is always `orchestrator`. The `/sdd` skill (`.claude/skills/sdd/SKILL.md`) contains this routing logic.

```
## RESULT
status: REVIEW_OK | CHANGES_REQUESTED | ESCALATED | BLOCKED
to: orchestrator
auth/authz: ...
details: ...
```

That is ARGUS's and TALOS's block. The values per agent:

| Agent | `status` |
|---|---|
| ARGUS, TALOS | `REVIEW_OK`, `CHANGES_REQUESTED`, `ESCALATED`, `BLOCKED` |
| HEIMDALL | `READY_FOR_PR`, `INTEGRATION_CHANGES_REQUESTED`, `ESCALATED`, `BLOCKED` |
| MIMIR | `APPROVED`, `CHANGES_REQUESTED` |
| ATHENA | `ARCH_PROPOSED`, `ARCH_BLOCKED`, `CLARIFICATION_REQUESTED` |
| TELCHAR | `READY_FOR_REVIEW`, `QUESTION`, `BLOCKED` |
| ODIN | `SPEC_DRAFTED`, `PLAN_DRAFTED`, `ARCH_REQUESTED`, `CLARIFICATION_REQUESTED`, `APPROVED`, `CHANGES_REQUESTED`, `ANSWERED`, `DONE`, `TASK_REOPENED`, `PLAN_RESET`, plus an `approvals: intact \| reset` line |

## Agents

| Agent | Model | Role | Tools |
|---|---|---|---|
| Odin (leader) (`odin`) | opus, high effort | Writes/imports the spec as THOTH (Spec Writer, `DRAFT_SPEC`), derives plan and tasks, or all three at once in lite mode, manages Approvers, answers TELCHAR’s questions (escalates to you if it cannot), judges task closures with open observations | Read, Grep, Glob, Write/Edit (only `specs/`), Bash (log append only) |
| Athena (architect and planner) (`athena`) | opus, inherited effort | Consulted by ODIN or by you while planning: proposes approach, alternatives and trade-offs, affected components, risks and a task split, checked against `ARCHITECTURE.md`. Raises as questions for you the auth/authz decisions that are missing. Modifies nothing; ODIN decides | Read, Grep, Glob, Bash (non-mutating, plus a scratch directory) |
| Mimir (spec reviewer) (`mimir`) | sonnet, inherited effort | Reports requirements without a task, tasks without a requirement, contradictions and unverifiable criteria. Modifies nothing | Read, Grep, Glob, Bash (log append only) |
| Telchar (developer) (`telchar`) | sonnet, inherited effort | Implements tasks and fixes using the preloaded `mattpocock-skills:tdd` skill, asks ODIN instead of assuming, sets task status, commits | Read, Edit, Write, Grep, Glob, Bash (denylist), Skill |
| Argus (code reviewer) (`argus`) | opus, inherited effort | Checks tasks against spec/plan/`ARCHITECTURE.md`/`AGENTS.md`, uses the orchestrator's test/lint/build result for the commit (runs targeted tests itself), checks the tests are meaningful, and reviews auth/authz on every task (delegates the detail to `talos` when it is also a reviewer) | Read, Grep, Glob, Bash (non-mutating, plus a scratch directory) |
| Talos (security reviewer) (`talos`) | opus, inherited effort | Auth/authz of every entry point, secrets, least privilege, outdated dependencies, injection and other gaps, on the tasks that list it and once over the whole feature before the PR; requests fixes or escalates missing auth decisions | Read, Grep, Glob, Bash (non-mutating, plus a scratch directory) |
| Heimdall (integration reviewer) (`heimdall`) | opus, high effort | Reviews the full PR diff for cross-task regressions, compatibility and integration coverage, in parallel with TALOS; runs `/code-review` on the diff and reports the findings it confirms; checks that every entry point is in the plan | Read, Grep, Glob, Bash (non-mutating, plus a scratch directory), Skill (for `/code-review`) |

Agent definitions live in `.claude/agents/`. You can add more reviewers: list them in a task's `Reviewers:` field and a task is not `done` until each one approves. A new reviewer must include the "Authentication and authorization (mandatory on every review)" section (copy it from `argus.md`), the `FULL`/`DELTA` modes, the `auth/authz:` line in its `RESULT`, the four `status` values of ARGUS with `to: orchestrator`, and the fields `head=<sha> obs=<none|low|medium|high> auth=<none|open>` at the start of the notes of its verdict line: the orchestrator closes a task by reading them.

Every task lists at least `argus`. `talos` is added only when the task does at least one of these: (1) creates or changes an entry point; (2) touches authentication, authorization, session or token code; (3) handles secrets or credentials; (4) handles sensitive data or PII; (5) adds or changes a dependency; (6) passes external input to a shell command, SQL, a filesystem path, a template or a deserializer. You can define additional cases in `AGENTS.md` (section 2.5).

TELCHAR requires the enabled `mattpocock-skills` Claude Code plugin. Its `tdd` skill is loaded at every agent startup. Install the plugin with `/plugin install mattpocock-skills@claude-plugins-official` if it is missing.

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
3. Fill in the `TODO`s in `AGENTS.md` (test/lint/build commands, git policy, security rules, ...) and `docs/ARCHITECTURE.md` (`/sdd init` can propose values from the repo). Pay special attention to the **Auth policy** in section 2.4: who may call each type of entry point and how, which routes are public, bind addresses, roles. It is your standing decision, so features that follow it raise no auth questions. A line left as `TODO` is asked the first time a feature needs it, and the orchestrator offers to save your answer there. Agents never edit it on their own. The agents depend on them: anything undefined is asked to ODIN, not assumed.
4. Start a feature: `/sdd my-feature`, or `/sdd PROJ-123` to import a Jira/Linear ticket. This creates `specs/my-feature/` from the templates.
5. Approve the plan when asked. Nothing is implemented before you do.

## File formats

**`spec.md#Auth decision`** (mandatory; until it is complete ODIN does not plan and the plan cannot be approved)
```
## Auth decision
- Entry point: POST /reports
  - Follows Auth policy: "HTTP/RPC routes: session cookie via requireSession; role member or above"
- Entry point: GET /status
  - Needs a decision: case A, not in the policy's public list
  - User decision, quoted verbatim: > "Make it public, it only returns the version." (2026-12-03 18:40)
```
A feature that creates or changes no entry point has this instead; ODIN adds the second line when you approve the plan:
```
## Auth decision
- Entry points: none. Reads a title from the arguments or stdin and writes a slug to stdout.
- User confirmation, quoted verbatim: > "Approved." (2026-12-03 18:40)
```
`plan.md` has an "Entry points and auth" table that maps each entry point to the policy line or decision it follows.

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
States: `todo → in-progress → blocked → in-review → changes-requested → done`. TELCHAR sets `in-progress`, `blocked` and `in-review`; the orchestrator (or ODIN, when a judgment is needed) sets `done`. When the integration review requests changes, ODIN reopens a task (`done` → `changes-requested`) and adds `- Reopened: <timestamp> by <heimdall | talos>: <finding>` below its `Status`.

**`status.md`**, append-only log: `YYYY-MM-DD HH:MM | agent | T-xx | EVENT | notes`

Events: `FLOW_STARTED` (logged by the orchestrator: base branch and SHA, feature branch), `VERIFIED`/`VERIFY_FAILED` (the orchestrator's test/lint/build run on a commit, with `head=<sha>`), `SPEC_DRAFTED`, `PLAN_DRAFTED`, `ARCH_REQUESTED` (ODIN or you asked ATHENA; records the `ARCH-NN` id, requester and mode), `ARCH_PROPOSED` (ATHENA returned a proposal, saved as `specs/<name>/arch/ARCH-NN.md`), `ARCH_BLOCKED` (ATHENA lacks context), `ARCH_ACCEPTED`/`ARCH_DISCARDED` (your decision on a proposal you asked for), `CLARIFICATION_REQUESTED`, `APPROVED`, `PLAN_RESET`, `ANSWERED`, `TASK_STARTED`, `QUESTION`, `BLOCKED`, `READY_FOR_REVIEW`, `REVIEW_OK`, `CHANGES_REQUESTED`, `ESCALATED` (an auth/authz finding that needs a user decision and has none recorded), `DONE` (logged by the orchestrator, or by ODIN), `LITE_MODE` (`on`/`off`, logged by the orchestrator with your answer), `TASK_REOPENED` (ODIN reopened a task after the integration review), `INTEGRATION_CHANGES_REQUESTED` (HEIMDALL requested changes), `READY_FOR_PR` (HEIMDALL approved a specific base and head).

Legacy events, found only in older logs: `VULNS_FOUND` (read as `CHANGES_REQUESTED`) and `SPEC_REVIEWED` (ignored).

The verdict lines of ARGUS and TALOS start their notes with `head=<sha> obs=<none|low|medium|high> auth=<none|open>`: the commit reviewed, the highest severity left open, and whether an auth/authz finding is waiting for your decision. When TALOS reviews the whole feature, the task is `-` and `base=<sha>` comes first.

Agents write it only with:
```
echo "$(date '+%Y-%m-%d %H:%M') | argus | T-01 | REVIEW_OK | head=abc1234 obs=none auth=none all criteria met" >> specs/my-feature/status.md
```

## Permissions

Each agent declares `PreToolUse` hooks in its frontmatter; they apply only while that agent runs.

| Guard | Profile | Effect |
|---|---|---|
| `guard-bash.sh` | `append-only` (odin, mimir) | Only the `echo ... >> specs/<name>/status.md` form. The text may contain `$(date '+%Y-%m-%d %H:%M')` and nothing else that expands (no `$`, backticks, quotes or backslashes) |
| | `verify` (athena, argus, talos, heimdall) | The log echo, or non-mutating commands. Blocks redirections, `rm`/`mv`/`cp`/`tee`, `sed -i`, git mutations, dependency installs, `sudo`, `curl \| sh`. Exception: redirections, `mkdir`, `cp` (as destination), `sed -i`, `tee` and `rm` are allowed when every path they write is a literal path under `/tmp/sdd-review/`, the reviewers' scratch directory |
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
