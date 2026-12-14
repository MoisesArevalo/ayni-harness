---
name: sdd
description: Orchestrates the Spec Driven Development flow with the subagents odin, athena, mimir, telchar, argus, talos and heimdall. Use it when the user wants to start or continue a feature with SDD (e.g. "/sdd feature-name" or "/sdd PROJ-123"), or to prepare a repo for SDD with "/sdd init" (creates AGENTS.md and docs/ARCHITECTURE.md if missing).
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
- `/sdd <name> --lite` → same, in **lite mode** (see "Lite mode"). Also offer lite mode yourself when the user's idea looks like a small change (one or two tasks, no architecture decision); use it only if the user says yes.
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
5. **Feature branch (new feature, or a resumed one without a `FLOW_STARTED` entry).** The feature's commits must never land on the PR base branch: HEIMDALL reviews `git diff <base>...<head>`, which is empty if they do.
   - Find the base branch: the user's request, else the PR policy in `AGENTS.md`, else the repo's default branch. If it is ambiguous, ask.
   - Run `git branch --show-current`. If you are on the base branch, create the feature branch with the convention in `AGENTS.md` (`feat/{name}` if it defines none): `git switch -c <branch>`, and tell the user. If the working tree has uncommitted changes that are not under `specs/{name}/`, ask the user before switching. If you are already on another branch, ask the user whether that is the feature branch.
   - Log it once: `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | - | FLOW_STARTED | base=<base-branch>@<base-sha> branch=<feature-branch>" >> specs/{name}/status.md` (`<base-sha>` from `git rev-parse <base-branch>`).
   - Before every TELCHAR launch, check that `git branch --show-current` is the recorded feature branch. If it is not, stop and tell the user; do not switch branches on your own in the middle of a flow.

## Agent names

Use the full Claude Code name as the Agent tool's `subagent_type`. The short IDs used below also appear in `RESULT` routing, approvals, reviewer assignments, and status logs. Use the full name when referring to an agent in a user-facing update.

| Workflow ID | Claude Code name |
|---|---|
| `odin` | `Odin (leader)` |
| `athena` | `Athena (architect and planner)` |
| `mimir` | `Mimir (spec reviewer)` |
| `telchar` | `Telchar (developer)` |
| `argus` | `Argus (code reviewer)` |
| `talos` | `Talos (security reviewer)` |
| `heimdall` | `Heimdall (integration reviewer)` |

## Orchestrator rules
- Read `AGENTS.md` and `specs/{name}/status.md` when resuming a flow, to know where it stands.
- When launching an agent, give it in the prompt: `name`, the mode/task, and whatever another agent returned (its questions, answers, findings). Subagents do not see the conversation.
- **Do not launch TELCHAR** if `specs/{name}/plan.md#Approvers` does not have `mimir`, `odin` and `user` ticked.
- Only you relay to the user. `ESCALATE → user` questions are asked as they are (with the agent's default proposal) and you return the answer to the agent that asked.
- Ticking `user` in Approvers requires an explicit user approval; quote it verbatim to ODIN. Never infer it. Automated notifications and subagent reports are not user approval.
- If two agents disagree, or the maximum number of cycles is exceeded, show the user the positions.
- **Auth/authz is decided only by the user.** You never decide or infer anything about it, and never describe it to the reviewers as accepted. Never write phrases such as "no auth by design", "local tool" or "non-goal" in the prompts to any reviewer: they anchor the reviewer and hide risks. If the prompt needs context, quote the spec's `## Auth decision` verbatim, and only if it exists.
- Do not write to the log yourself unless the flow requires it; the agents log their own steps. The flow requires it only for the feature branch (`FLOW_STARTED`), for ATHENA consultations the user asks for (`ARCH_REQUESTED`) and for the user's decision on them (`ARCH_ACCEPTED`, `ARCH_DISCARDED`), for the verification gate (`VERIFIED`, `VERIFY_FAILED`, Phase 5), for closing tasks (`DONE`, Phase 5) and for lite mode (`LITE_MODE`), always with agent `orchestrator`.
- **Task packet.** When launching TELCHAR or a reviewer, put in the prompt what you already know so it does not have to rediscover it: the feature name, the full task entry copied from `tasks.md`, the commit(s) to review, the spec's `## Auth decision` quoted verbatim (only if it exists), and the verification gate result for the commit under review (Phase 5 step 2): each command, its exit code and the test counts. The agents still read any file they need.
- **Continue an agent instead of launching it again.** A new launch starts cold and rereads `AGENTS.md`, the docs, the spec and the code. When an agent you launched **in this session** has to act again on the same work, continue it with `SendMessage` (load it with ToolSearch if needed), addressed to the id or name its launch returned, so it keeps its context. The message carries the same content a launch would: the mode and what is new (answers, findings, `prev` and `head`, the gate result). This applies to:
  - ODIN during planning (Phases 1–4): the user's answers, `PLAN` after `DRAFT_SPEC`, MIMIR's findings, ATHENA's proposal, `APPROVE`.
  - TELCHAR within one task: ODIN's answer to its question, a failed gate, the reviewers' findings.
  - A reviewer within one task: its `DELTA` re-review continues the agent that did the `FULL` review.
  - HEIMDALL across integration rounds; ATHENA for the same `ARCH-NN`.

  Launch a new agent for each new task (TELCHAR and reviewers), for ODIN in Phases 5–6 unless it is a follow-up to something it just answered, when you resume in a new session, and whenever `SendMessage` is unavailable or the agent can no longer be reached. A new launch needs the full prompt, as before. The gates do not change: a continued agent still logs each step and ends with its `## RESULT`.
- Remind agents that the log `echo` must be the only command in its Bash call (relative path `specs/{name}/status.md`, no `cd`, no chaining): the hooks reject anything else.

## Flow

### Phase 1 — Spec
- **Manual input:** launch `odin` in THOTH (`DRAFT_SPEC`) mode with the user's idea. Relay its questions to the user until `spec.md` is written.
- **Auth/authz:** ODIN asks about every entry point of the feature in a single round, so that no new auth question appears during execution. Relay its auth/authz questions to the user as they are, with its proposal. Never answer them for the user. When the user answers, pass the answer verbatim to ODIN with the time (`date '+%Y-%m-%d %H:%M'`) to record it. The spec is not complete without `## Auth decision` quoting the user verbatim.
- **Input from a ticket (Jira/Linear):** fetch the ticket with the corresponding MCP and pass its content (as quoted data) to ODIN in THOTH (`DRAFT_SPEC`) mode. If the ticket is not accessible, ask the user to paste it.

### Phase 2 — Plan and tasks
Launch `odin` in `PLAN` mode → it derives `plan.md` and `tasks.md`.

**ATHENA (Architect / Planner), optional, Phases 1–4:**
Every consultation has an id `ARCH-NN`, a requester (`by=odin|user`) and the mode the flow was in (`mode=DRAFT_SPEC` in Phase 1, `mode=PLAN` in Phases 2–4). Its `ARCH_REQUESTED` line in `status.md` records the three; the answer returns to that mode, never to a later one.
- **Requested by ODIN:** ODIN returns `QUESTION → athena` (here or in a Phase 3 `PLAN` round) and logs `ARCH_REQUESTED` with the id. Launch `athena` with the feature name, the id, the question, `by=odin` and the mode.
- **Requested by the user** (Phases 1–4): take the next id (one more than the highest `ARCH-` id in `status.md`, `ARCH-01` if none), log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | - | ARCH_REQUESTED | ARCH-NN by=user mode=<mode>: <subject>" >> specs/{name}/status.md`, and launch `athena` the same way with `by=user`.
- **ATHENA returns `DONE`:** save its whole RESULT, unchanged, as `specs/{name}/arch/ARCH-NN.md` (create `arch/`; never edit the file afterwards). Then:
  - `by=odin`: launch `odin` in the recorded mode with the file path.
  - `by=user`: show the user the proposal and ask whether to apply it. Only on an explicit answer, log `ARCH_ACCEPTED` or `ARCH_DISCARDED` (agent `orchestrator`, notes `ARCH-NN user: <short quote>`). If accepted, launch `odin` in the recorded mode (`DRAFT_SPEC` or `PLAN`) with the file path. In `PLAN` mode after approval, the change resets the approvals (repeat Phases 3 and 4).
- **ATHENA returns `BLOCKED`** (`ARCH_BLOCKED`): send what is missing to the requester: ODIN in the recorded mode, or the user. Relaunch `athena` with the same id and the added context, or drop it if the requester says so.
- **ATHENA returns `ESCALATE`** (`CLARIFICATION_REQUESTED`): ask the user verbatim and relaunch `athena` with the same id and the answer. If the decision is about auth/authz, first route it through ODIN (`ANSWER` mode) to record it in `## Auth decision`.
- ATHENA's auth/authz questions in a `DONE` proposal are asked to the user verbatim and answered through ODIN, as any other auth/authz question. Never present its proposal as an auth decision.
- One consultation per question. If ODIN asks ATHENA about the same subject more than twice, show the user both positions.

### Phase 3 — Consistency review
Skipped in lite mode (see "Lite mode"). Otherwise, launch `mimir`. If it returns `CHANGES_REQUESTED`, pass the findings to ODIN (`PLAN` mode) and repeat. Maximum 3 rounds; then escalate to the user.

### Phase 4 — Approval (one ODIN launch)
1. Verify with Read that `status.md` has an `APPROVED` entry from mimir after the last `PLAN_DRAFTED` (in lite mode: that the latest `LITE_MODE` entry is `on`), and that `spec.md#Auth decision` contains the user's verbatim quote with its date for each entry point (the template's heading and comment alone do not count). If either is missing, go back to the phase that produces it.
2. Present the plan to the user (summary, tasks, risks) and show that auth decision in it so the user confirms it explicitly.
3. If they approve explicitly, get the time with `date '+%Y-%m-%d %H:%M'` and launch `odin` **once** in `APPROVE` mode with the user's quote and the time. ODIN ticks `mimir`, `odin` and `user` in that run. If ODIN does not approve its own box, it ticks nothing and returns its reasons: show them to the user and go back to Phase 2.
4. Verify with Read that all three boxes are `[x]`. Only then move on.

### Phase 5 — Execution (for each task, respecting `Depends on`)
1. Launch `telchar` with the task. Process its RESULT:
   - `QUESTION → odin`: launch `odin` in `ANSWER` mode with the question. If ODIN returns `ESCALATE → user`, ask the user and return the answer to ODIN and then to TELCHAR (continue the same TELCHAR with the answer).
   - `READY_FOR_REVIEW`: go to 2.
2. **Verification gate (you, once per commit).** Before any reviewer runs, after the first `READY_FOR_REVIEW` and after every fix:
   - Check that `git rev-parse HEAD` is the commit TELCHAR reported and that `git status --porcelain` shows nothing outside `specs/`. If not, send it back to TELCHAR.
   - Run the test, lint, type-check and build commands defined in `AGENTS.md` (section 2.1), one at a time, and keep each exit code and the tail of its output. Do not fix anything yourself.
   - **All pass:** log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | T-xx | VERIFIED | head=<sha> tests <passed>/<total>, lint ok, build ok" >> specs/{name}/status.md` and put the result in the task packet. The reviewers rely on it and do not rerun the full suite.
   - **Any fails:** log `VERIFY_FAILED` the same way (`head=<sha> <command> failed`) and send TELCHAR the failing command and its output as corrections. No reviewer runs on a red commit. A failed gate counts as one of the task's 3 cycles.
   - **A command is not defined in `AGENTS.md`:** skip it, name it as `not run` in the log notes and the packet, and tell the user. If none is defined, there is no gate: say so in the packet, and ARGUS runs what it can itself.
3. **Full review.** Launch the agents in the task's `Reviewers:` in parallel, in `FULL` mode, with the task packet (see "Orchestrator rules").
4. **Corrections and delta review.** If any returns `CHANGES_REQUESTED`/`VULNS_FOUND`: send `telchar` all the findings (continue the same agent). It fixes them in a new commit (never an amend) and logs a new `READY_FOR_REVIEW`. Run the gate (step 2) on the new commit. Then continue **only** the reviewers whose latest verdict for the task asked for changes, in `DELTA` mode, with their own previous findings, the commit they last reviewed (`prev`) and the new one (`head`). They review `git diff <prev>..<head>` and check each finding, not the whole task again. A reviewer that already approved keeps its `REVIEW_OK`, with two exceptions where you also continue it in `DELTA` mode: the fix touches files outside the task's original commit (`git diff --name-only <prev>..<head>`), or the fix creates or changes an entry point (then `talos`, if listed, always re-reviews). **Maximum 3 cycles per task**; after that launch `odin` to escalate to the user.
5. **Close (you, not ODIN).** Read `status.md`. Close the task yourself when all of these hold:
   - for **each** reviewer in `Reviewers:`, its latest verdict entry for the task (`REVIEW_OK`, `CHANGES_REQUESTED`, `VULNS_FOUND` or `ESCALATED`) is `REVIEW_OK`;
   - there is no auth/authz `ESCALATED` entry for the task without a later user decision in `## Auth decision`;
   - no reviewer's RESULT for the current head reported an auth/authz observation or a medium-or-higher observation.

   Then set that task's `Status:` line in `tasks.md` to `done` with Edit (only that line) and log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | T-xx | DONE | all reviewers REVIEW_OK" >> specs/{name}/status.md`.
   If a reviewer approved with a medium-or-higher observation that is not about auth, launch `odin` in `CLOSE` mode: ODIN decides whether to close, request fixes or escalate. Auth/authz observations always go to the user (step 6). When resuming a flow without the reviewers' RESULTs in front of you and in doubt, launch `odin` in `CLOSE` mode.
6. **Auth/authz:** if any reviewer returns `ESCALATE` or an auth/authz finding, or ODIN escalates an auth/authz question, ask the user verbatim and return the answer to ODIN (`ANSWER` mode, with the time) to record it in `## Auth decision`. If that resets the approvals, repeat Phases 3 and 4 before continuing. Then relaunch, in `DELTA` mode, the reviewers that escalated or reported the finding, with the recorded decision quoted verbatim; if TELCHAR had to change code for it, also run step 4 for the fix. Meanwhile, do not close the task or move to the next one, and do not treat "low" as closed.

### Phase 6 — Integration review before the PR
**Lite mode with a single task:** skip this phase. The task's reviewers already reviewed the whole feature diff. Go to Phase 7 and say in the summary that the integration review was skipped because there was only one task.

1. Once all tasks are `done`, take the PR base branch from the `FLOW_STARTED` entry in `status.md`, unless the user names another one (without that entry: from the user's request, the repository's PR policy or the default branch; if it is ambiguous, ask). Check that the current branch is not the base. Use the **local** base branch: the flow assumes it is up to date with the remote, so do not fetch. Resolve the base and feature head to commit SHAs (`git rev-parse <base-branch>`, `git rev-parse HEAD`). Use the same comparison the PR will show, `git diff <base-sha>...<head-sha>`.
2. Check the latest `heimdall` entry for that base and head pair in `status.md`. Reuse it only if it is `READY_FOR_PR`; any other verdict for the pair means its findings or blocker must be resolved first and the pair reviewed again. If the pair has no entry, launch `heimdall` with the feature name, the base branch name, both SHAs and the verification gate result for that head (the `VERIFIED` entry whose `head=` is that SHA; if there is none, run the gate of Phase 5 step 2 on the head first, logging it with task `-`). HEIMDALL reviews the whole diff at this phase. Keep it out of task-level `Reviewers:` lists.
3. Show the user HEIMDALL's `warning:` line verbatim on every verdict (the review compared against the local base).
4. Process its RESULT:
   - `APPROVED` (`READY_FOR_PR` in the log): go to Phase 7.
   - `CHANGES_REQUESTED` (`INTEGRATION_CHANGES_REQUESTED`): launch `odin` in `INTEGRATION` mode with the findings and the time. ODIN reopens the affected tasks (`changes-requested` plus a `Reopened:` line) or adds new ones. If it reset the approvals, repeat Phases 3 and 4. Run each reopened or new task through Phase 5 (TELCHAR, its `Reviewers:`, close). A reopened task is reviewed by all its `Reviewers:` in `DELTA` mode, with HEIMDALL's findings for it, `prev` = the task's last reviewed commit and `head` = the fix; a new task gets a `FULL` review. Then come back to step 1 with the new head.
   - `ESCALATE` (auth/authz): ask the user verbatim and return the answer to ODIN (`ANSWER` mode, with the time) to record it in `## Auth decision`. If that resets the approvals, repeat Phases 3 and 4. Send HEIMDALL's remaining findings, and any fix the decision requires, to ODIN in `INTEGRATION` mode as above. Then launch `heimdall` again, even if the pair did not change.
   - `BLOCKED`: resolve the blocker or tell the user what prevents a verdict; retry once it is resolved.
5. **Maximum 3 integration rounds** (`INTEGRATION_CHANGES_REQUESTED` entries from heimdall for the feature); after that ODIN escalates to the user with the history of findings.
6. Before opening the PR, verify that the latest heimdall entry for the intended base and head is `READY_FOR_PR`. If the diff or the target changes after it, review the new comparison.

### Phase 7 — Wrap-up
Summarize for the user: tasks, commits, the integration verdict, open observations in `status.md`, and explicitly the auth/authz decision in force (quoting `## Auth decision`) plus any open auth observation. Do not `push` or open a PR unless the user asks. Open the PR only after Phase 6 approves its comparison.

## Lite mode
For small changes: at most **2 tasks** and no architecture decision. It cuts the number of agent launches. It does **not** relax the user's plan approval, the auth/authz rules or the per-task review.

- **Turning it on:** only with the user's explicit yes (or `--lite`). Log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | - | LITE_MODE | on user: <short quote>" >> specs/{name}/status.md`. The latest `LITE_MODE` entry is the one in force.
- **Phases 1–2 in one run:** launch `odin` in `LITE` mode instead of `DRAFT_SPEC` + `PLAN`. It asks all its questions (including auth/authz for every entry point) in one `ESCALATE → user` round, then writes `spec.md`, `plan.md` and `tasks.md` in the same run. Relay its questions and answers as in Phase 1.
- **No ATHENA, no MIMIR:** Phase 3 is skipped. In Phase 4, ODIN does MIMIR's coverage checks itself and ticks the box as `[x] mimir - skipped (lite) <timestamp>`.
- **Review:** each task gets its reviewers as usual (`argus`, plus `talos` when the rules require it), in `FULL` and then `DELTA` mode.
- **Integration:** with a single task, Phase 6 is skipped; with two, HEIMDALL runs as usual.
- **Leaving lite mode:** if ODIN says the feature does not fit (more than 2 tasks, or an architecture decision is needed), or the user asks, show the user ODIN's reasons. On their yes, log `LITE_MODE | off user: <short quote>` and continue in the full flow from Phase 3: `spec.md`, `plan.md` and `tasks.md` stay, and MIMIR reviews them.

## Resuming a flow
If the latest `LITE_MODE` entry in `status.md` is `on`, apply "Lite mode" while resuming.

Check the feature branch first ("Starting a feature", step 5): with a `FLOW_STARTED` entry, the current branch must be the one it records; without one, do that step now. Agents from an earlier session cannot be continued: launch new ones with the full prompt.

Read `status.md` and `tasks.md`: the last entry per task indicates the next step (e.g. `READY_FOR_REVIEW` without a later `VERIFIED` for that commit → run the verification gate (Phase 5 step 2); `VERIFY_FAILED` without a later `READY_FOR_REVIEW` → launch `telchar` with the failing command; `VERIFIED` without a later verdict from each reviewer that must review it → launch those reviewers (`FULL` for the first `READY_FOR_REVIEW`, `DELTA` after corrections); all reviewers' latest verdict is `REVIEW_OK` and the task is not `done` → close it (Phase 5 step 5); `QUESTION` without `ANSWERED` → launch odin; auth/authz `ESCALATED` without a later user decision in `## Auth decision` → ask the user). A task with `Status: changes-requested` and a `Reopened:` line goes back to Phase 5.

During planning, for each `ARCH-NN` take its latest entry (the `ARCH_REQUESTED` line gives `by` and `mode`):
- `ARCH_REQUESTED` → launch `athena` with that id.
- `ARCH_BLOCKED` → send what is missing to the requester (ODIN in the recorded mode, or the user).
- `CLARIFICATION_REQUESTED` from athena → ask the user and relaunch `athena` with the answer.
- `ARCH_PROPOSED`, `by=odin`, and no later `SPEC_DRAFTED`/`PLAN_DRAFTED` from odin citing the id → launch `odin` in the recorded mode with `specs/{name}/arch/ARCH-NN.md`.
- `ARCH_PROPOSED`, `by=user` → show the user `specs/{name}/arch/ARCH-NN.md` and ask again whether to apply it. Never send it to ODIN without that answer.
- `ARCH_ACCEPTED` and no later `SPEC_DRAFTED`/`PLAN_DRAFTED` from odin citing the id → launch `odin` in the recorded mode with the file.
- `ARCH_DISCARDED` → nothing to do.
If an `ARCH_PROPOSED` has no file in `specs/{name}/arch/` (the session ended before it was saved), relaunch `athena` with the same id.

Then check the integration review (entries with task `-` from heimdall):
- Lite mode with a single task, and the task `done` → Phase 7.
- All tasks `done` and no `READY_FOR_PR` for the current base and head → Phase 6 (launch `heimdall`).
- Latest heimdall entry is `INTEGRATION_CHANGES_REQUESTED` with no `TASK_REOPENED`/`PLAN_RESET` from odin after it → launch `odin` in `INTEGRATION` mode with those findings.
- Latest heimdall entry is `ESCALATED` without a later user decision in `## Auth decision` → ask the user.
- `READY_FOR_PR` for the current base and head → Phase 7.

## Log and permissions
- `status.md` format (append-only): `YYYY-MM-DD HH:MM | agent | T-xx | EVENT | notes`. Agents write it with `echo "..." >> specs/{name}/status.md`; the hooks in `.claude/hooks/` block any other write to that file.
- The hooks are a best-effort barrier, not a sandbox. If an agent reports `BLOCKED by guard-...`, do not bypass it: check whether it really should have done that.
