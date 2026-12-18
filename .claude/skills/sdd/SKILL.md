---
name: sdd
description: Orchestrates the Spec Driven Development flow with the subagents odin, athena, mimir, telchar, argus, talos and heimdall. Use it when the user wants to start or continue a feature with SDD (e.g. "/sdd feature-name" or "/sdd PROJ-123"), or to prepare a repo for SDD with "/sdd init" (creates AGENTS.md and docs/ARCHITECTURE.md if missing).
---

# SDD orchestration

The subagents **do not call each other and do not talk to the user**. You (the main session) are the only router: you launch each agent with the Agent tool, read its `## RESULT` block and decide the next step. Each agent leaves its trace in `specs/{name}/status.md`; that file is the source of truth for progress. A `RESULT`'s `status` is the event of the last line the agent logged in that run, so the same words route a live flow and a resumed one. ODIN's `RESULT` also carries `approvals: intact | reset`: whenever a step below says the approvals were reset, that is the line to read.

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
2. `AGENTS.md`: if it does not exist at the root, copy `templates/project/AGENTS.md` there. If it exists, do not touch it; if it lacks the SDD flow section (section 1 of the template), tell the user and offer to append it. Do the same if it lacks the Auth policy (section 2.4 of the template).
3. `docs/ARCHITECTURE.md`: if it does not exist, create `docs/` if needed and copy `templates/project/ARCHITECTURE.md`. If it exists, do not touch it.
4. Do **not** create `specs/`: each feature creates its own folder.
5. Check the requirements: `jq` installed, and the scripts in `.claude/hooks/` executable (`chmod +x` them if not). Optionally run `bash .claude/hooks/tests/test-guards.sh`.
6. Report what was created and what already existed, and list the `TODO`s left in `AGENTS.md` (the Auth policy among them) and `docs/ARCHITECTURE.md`. Offer to propose values by inspecting the repo (package manager, test/lint/build commands, structure), but write them only after the user confirms each one. This holds above all for the Auth policy: write each of its lines only with the user's explicit confirmation of that line, because a policy guessed by an agent would be an agent deciding auth. Leave the rest as `TODO`.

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
- Only you relay to the user. `CLARIFICATION_REQUESTED` questions are asked as they are (with the agent's default proposal) and you return the answer to the agent that asked.
- Ticking `user` in Approvers requires an explicit user approval; quote it verbatim to ODIN. Never infer it. Automated notifications and subagent reports are not user approval.
- If two agents disagree, or the maximum number of cycles is exceeded, show the user the positions.
- **Auth/authz is decided only by the user.** You never decide or infer anything about it, and never describe it to the reviewers as accepted. Never write phrases such as "no auth by design", "local tool" or "non-goal" in the prompts to any reviewer: they anchor the reviewer and hide risks. If the prompt needs context, you may quote the Auth policy in `AGENTS.md` and the recorded decisions (`## Auth decision`, the plan's "Entry points and auth" table) verbatim, and say nothing else about auth.
- Do not write to the log yourself unless the flow requires it; the agents log their own steps. The flow requires it only for the feature branch (`FLOW_STARTED`), for ATHENA consultations the user asks for (`ARCH_REQUESTED`) and for the user's decision on them (`ARCH_ACCEPTED`, `ARCH_DISCARDED`), for the verification gate (`VERIFIED`, `VERIFY_FAILED`, Phase 5), for closing tasks (`DONE`, Phase 5) and for lite mode (`LITE_MODE`), always with agent `orchestrator`.
- **Commits of `specs/`.** You commit the feature's folder, and only that path, at three moments: `git add specs/{name} && git commit -m "<message>" -- specs/{name}`.

  | When | Message |
  |---|---|
  | The plan is approved (Phase 4) | `docs(sdd): spec and plan for {name}` |
  | A task is closed (Phase 5) | `docs(sdd): close T-xx of {name}` |
  | Wrap-up (Phase 7), if `specs/{name}/` has uncommitted changes | `docs(sdd): final log for {name}` |

  These are the only commits you make, always on the feature branch, and you never push. TELCHAR commits code only, so every diff given to a reviewer excludes the folder: `-- . ':(exclude)specs'`.
- **One commit per task.** TELCHAR delivers each task as a single code commit and amends it with the corrections. It adds a new commit only when the task's commit is no longer `HEAD` (a reopened task, or your `specs/` commit on top) or is already on a remote. Never ask it for intermediate commits. An amended commit leaves its old hash valid in this clone, so `git diff <prev>..<head>` still shows just the fix; if `<prev>` no longer exists (`git cat-file -e <prev>` fails, e.g. in another clone), launch that review in `FULL` mode.
- **Same code.** Your commits move `HEAD` without changing the code. A result recorded for commit `<h>` (a `VERIFIED` entry or an integration verdict) is still in force for `HEAD` when `git diff --quiet <h> HEAD -- . ':(exclude)specs'` succeeds.
- **Task packet.** When launching TELCHAR or a reviewer, put in the prompt what you already know so it does not have to rediscover it: the feature name, the full task entry copied from `tasks.md`, the commit(s) to review, the spec's `## Auth decision` quoted verbatim (only if it exists), and the verification gate result for the commit under review (Phase 5 step 2): each command, its exit code and the test counts. The agents still read any file they need.
- **Continue an agent instead of launching it again.** A new launch starts cold and rereads `AGENTS.md`, the docs, the spec and the code. When an agent you launched **in this session** has to act again on the same work, continue it with `SendMessage` (load it with ToolSearch if needed), addressed to the id or name its launch returned, so it keeps its context. The message carries the same content a launch would: the mode and what is new (answers, findings, `prev` and `head`, the gate result). This applies to:
  - ODIN during planning (Phases 1–4): the user's answers, `PLAN` after `DRAFT_SPEC`, MIMIR's findings, ATHENA's proposal, `APPROVE`.
  - TELCHAR within one task: ODIN's answer to its question, a failed gate, the reviewers' findings.
  - A reviewer within one task: its `DELTA` re-review continues the agent that did the `FULL` review.
  - HEIMDALL, and TALOS in `INTEGRATION` mode, across integration rounds (TALOS's is a new launch the first time, not a continuation of a task review); ATHENA for the same `ARCH-NN`.

  Launch a new agent for each new task (TELCHAR and reviewers), for ODIN in Phases 5–6 unless it is a follow-up to something it just answered, when you resume in a new session, and whenever `SendMessage` is unavailable or the agent can no longer be reached. A new launch needs the full prompt, as before. The gates do not change: a continued agent still logs each step and ends with its `## RESULT`.
- Remind agents that the log `echo` must be the only command in its Bash call (relative path `specs/{name}/status.md`, no `cd`, no chaining): the hooks reject anything else.

## Flow

### Phase 1 — Spec
- **Manual input:** launch `odin` in THOTH (`DRAFT_SPEC`) mode with the user's idea. Relay its questions to the user until `spec.md` is written.
- **Auth/authz:** ODIN classifies every entry point against the Auth policy in `AGENTS.md` and asks, in a single round, only about those that need a decision: access without authentication or weaker than the policy (case A), a change to the permission model (B), or a type the policy does not cover (D). Relay those questions to the user as they are, with its proposal. Never answer them for the user. When the user answers, pass the answer verbatim to ODIN with the time (`date '+%Y-%m-%d %H:%M'`) to record it. The spec is not complete until `## Auth decision` is (Phase 4 step 1).
- **Saving a policy answer:** in case D ODIN asks for the policy itself. When the user answers during Phases 1–4, offer to save the answer as the project's Auth policy. Only on their yes, write it to section 2.4 of `AGENTS.md` (ODIN cannot), with `Decided by:` and the date as the user confirms them, and tell ODIN whether it was saved. `AGENTS.md` is then an uncommitted change outside `specs/`: ask the user to commit it before Phase 5, because the verification gate needs a clean tree.
- **Input from a ticket (Jira/Linear):** fetch the ticket with the corresponding MCP and pass its content (as quoted data) to ODIN in THOTH (`DRAFT_SPEC`) mode. If the ticket is not accessible, ask the user to paste it.

### Phase 2 — Plan and tasks
Launch `odin` in `PLAN` mode → it derives `plan.md` and `tasks.md` and returns `PLAN_DRAFTED`. `CLARIFICATION_REQUESTED` carries questions for the user; `ARCH_REQUESTED`, a consultation for ATHENA.

**ATHENA (Architect / Planner), optional, Phases 1–4:**
Every consultation has an id `ARCH-NN`, a requester (`by=odin|user`) and the mode the flow was in (`mode=DRAFT_SPEC` in Phase 1, `mode=PLAN` in Phases 2–4). Its `ARCH_REQUESTED` line in `status.md` records the three; the answer returns to that mode, never to a later one.
- **Requested by ODIN:** ODIN returns `ARCH_REQUESTED` with the id (here or in a Phase 3 `PLAN` round). Launch `athena` with the feature name, the id, the question, `by=odin` and the mode.
- **Requested by the user** (Phases 1–4): take the next id (one more than the highest `ARCH-` id in `status.md`, `ARCH-01` if none), log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | - | ARCH_REQUESTED | ARCH-NN by=user mode=<mode>: <subject>" >> specs/{name}/status.md`, and launch `athena` the same way with `by=user`.
- **ATHENA returns `ARCH_PROPOSED`:** save its whole RESULT, unchanged, as `specs/{name}/arch/ARCH-NN.md` (create `arch/`; never edit the file afterwards). Then:
  - `by=odin`: launch `odin` in the recorded mode with the file path.
  - `by=user`: show the user the proposal and ask whether to apply it. Only on an explicit answer, log `ARCH_ACCEPTED` or `ARCH_DISCARDED` (agent `orchestrator`, notes `ARCH-NN user: <short quote>`). If accepted, launch `odin` in the recorded mode (`DRAFT_SPEC` or `PLAN`) with the file path. In `PLAN` mode after approval, the change resets the approvals (repeat Phases 3 and 4).
- **ATHENA returns `ARCH_BLOCKED`:** send what is missing to the requester: ODIN in the recorded mode, or the user. Relaunch `athena` with the same id and the added context, or drop it if the requester says so.
- **ATHENA returns `CLARIFICATION_REQUESTED`:** ask the user verbatim and relaunch `athena` with the same id and the answer. If the decision is about auth/authz, first route it through ODIN (`ANSWER` mode) to record it in `## Auth decision`.
- ATHENA's open auth/authz questions in a proposal are asked to the user verbatim and answered through ODIN, as any other auth/authz question. Never present its proposal as an auth decision.
- One consultation per question. If ODIN asks ATHENA about the same subject more than twice, show the user both positions.

### Phase 3 — Consistency review
Skipped in lite mode (see "Lite mode"). Otherwise, launch `mimir`. If it returns `CHANGES_REQUESTED`, pass the findings to ODIN (`PLAN` mode) and repeat. Maximum 3 rounds; then escalate to the user.

### Phase 4 — Approval (one ODIN launch)
1. Verify with Read that `status.md` has an `APPROVED` entry from mimir after the last `PLAN_DRAFTED` or `PLAN_RESET` (in lite mode: that the latest `LITE_MODE` entry is `on`), and that `spec.md#Auth decision` is complete. It is complete when it says `Entry points: none`, or when every entry point has either a `Follows Auth policy` line whose quote is in `AGENTS.md`, or the user's verbatim quote with its date (the template's heading and comment alone do not count). If something is missing, go back to the phase that produces it.
2. Present the plan to the user (summary, tasks, risks) with its "Entry points and auth" table, marking which rows follow the policy and which carry a decision of the user. If the spec says `Entry points: none`, show that statement instead. The approval covers the table or the statement; do not ask a second question to confirm it.
3. If they approve explicitly, get the time with `date '+%Y-%m-%d %H:%M'` and launch `odin` **once** in `APPROVE` mode with the user's quote and the time. ODIN ticks `mimir`, `odin` and `user` in that run and returns `APPROVED`. If it returns `CHANGES_REQUESTED`, it ticked nothing: show its reasons to the user and go back to Phase 2.
4. Verify with Read that all three boxes are `[x]`. Only then commit `specs/{name}/` (`docs(sdd): spec and plan for {name}`) and move on.

If a material change resets the approvals later, repeat Phases 3 and 4; the changed files are committed at the next approval with that same message.

### Phase 5 — Execution (for each task, respecting `Depends on`)
1. Note the current `HEAD` as the task's `<start>` and launch `telchar` with the task. Process its RESULT:
   - `QUESTION`: launch `odin` in `ANSWER` mode with the question. If ODIN returns `CLARIFICATION_REQUESTED`, ask the user and return the answer to ODIN. Once ODIN returns `ANSWERED`, continue the same TELCHAR with the answer (after Phases 3 and 4 if the approvals were reset).
   - `BLOCKED`: approvals or dependencies are missing. Show the user what TELCHAR reports is missing and go back to the step that produces it.
   - `READY_FOR_REVIEW`: go to 2.
2. **Verification gate (you, once per commit).** Before any reviewer runs, after the first `READY_FOR_REVIEW` and after every fix:
   - Check that `git rev-parse HEAD` is the commit TELCHAR reported and that `git status --porcelain` shows nothing outside `specs/`. If not, send it back to TELCHAR. `HEAD` is TELCHAR's commit because your own commits are made only at the approval and after a task is closed, never between `READY_FOR_REVIEW` and the reviews.
   - Check that the task is one commit: on its first `READY_FOR_REVIEW`, and after an amend, `git rev-list --count <start>..HEAD -- . ':(exclude)specs'` is `1`. If it is more, send it back to TELCHAR to join them (`git reset --soft <start>` and a single commit) before any review; this does not count as a cycle. A correction that had to be a new commit adds exactly one.
   - Run the test, lint, type-check and build commands defined in `AGENTS.md` (section 2.1), one at a time, and keep each exit code and the tail of its output. Do not fix anything yourself.
   - **All pass:** log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | T-xx | VERIFIED | head=<sha> tests <passed>/<total>, lint ok, build ok" >> specs/{name}/status.md` and put the result in the task packet. The reviewers rely on it and do not rerun the full suite.
   - **Any fails:** log `VERIFY_FAILED` the same way (`head=<sha> <command> failed`) and send TELCHAR the failing command and its output as corrections. No reviewer runs on a red commit. A failed gate counts as one of the task's 3 cycles.
   - **A command is not defined in `AGENTS.md`:** skip it, name it as `not run` in the log notes and the packet, and tell the user. If none is defined, there is no gate: say so in the packet, and ARGUS runs what it can itself.
3. **Full review.** Launch the agents in the task's `Reviewers:` in parallel, in `FULL` mode, with the task packet (see "Orchestrator rules"). Here and in step 4, a reviewer's `BLOCKED` means you launched one that the task does not list: it is not a verdict and does not count as a cycle. Launch the right ones.
4. **Corrections and delta review.** If any returns `CHANGES_REQUESTED`: send `telchar` all the findings (continue the same agent). It amends the task's commit with the fixes (see "One commit per task") and logs a new `READY_FOR_REVIEW` with the new hash. Run the gate (step 2) on it. Then continue **only** the reviewers whose latest verdict for the task asked for changes, in `DELTA` mode, with their own previous findings, the commit they last reviewed (`prev`) and the new one (`head`). They review `git diff <prev>..<head> -- . ':(exclude)specs'` and check each finding, not the whole task again. A reviewer that already approved keeps its `REVIEW_OK`, with two exceptions where you also continue it in `DELTA` mode: the fix touches files outside the ones the task had changed (`git diff --name-only <prev>..<head> -- . ':(exclude)specs'`), or the fix creates or changes an entry point (then `talos`, if listed, always re-reviews). **Maximum 3 cycles per task**; after that launch `odin` to escalate to the user.
5. **Close (you, not ODIN).** Read `status.md`. Close the task yourself when all of these hold:
   - for **each** reviewer in `Reviewers:`, its latest verdict entry for the task (`REVIEW_OK`, `CHANGES_REQUESTED` or `ESCALATED`; the legacy `VULNS_FOUND` reads as `CHANGES_REQUESTED`) is `REVIEW_OK`;
   - every `ESCALATED` entry for the task has a later `ANSWERED` from odin whose notes start with `auth decision recorded` or `per Auth`;
   - each reviewer's latest verdict line has `obs=none` or `obs=low`, and `auth=none`.

   Then set that task's `Status:` line in `tasks.md` to `done` with Edit (only that line) and log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | T-xx | DONE | all reviewers REVIEW_OK" >> specs/{name}/status.md`.
   Otherwise:
   - `REVIEW_OK` with `obs=medium` or `obs=high`, or a verdict line without the fields (an older log): launch `odin` in `CLOSE` mode. `DONE` closes the task. `CHANGES_REQUESTED` sends its fixes to TELCHAR as in step 4, and the reviewers that reported the observation are the ones that re-review in `DELTA` mode. `CLARIFICATION_REQUESTED` goes to the user.
   - `auth=open`: go to step 6.

   Once the task is `done`, whoever closed it, commit `specs/{name}/` (`docs(sdd): close T-xx of {name}`).
6. **Auth/authz:** only a finding that needs a decision goes to the user: a reviewer's `ESCALATED`, or an auth/authz question that ODIN returns as `CLARIFICATION_REQUESTED`. An auth/authz implementation defect arrives as `CHANGES_REQUESTED` and follows step 4 like any other finding: the decision exists and the code is wrong.
   - Ask the user verbatim and return the answer to ODIN (`ANSWER` mode, with the time) to record it in `## Auth decision` and the plan table. Recording it does not reset the approvals by itself; if ODIN reports `approvals: reset`, repeat Phases 3 and 4 before continuing.
   - If the decision requires a code change, or the reviewers left other findings, run step 4 for the fix.
   - Continue, in `DELTA` mode, the reviewers that escalated, with the recorded decision quoted verbatim.
   - Meanwhile, do not close the task or move to the next one, and do not treat "low" as closed.

### Phase 6 — Integration review before the PR
Two reviewers look at the complete feature diff in parallel: HEIMDALL (cross-task behavior, compatibility, integration tests, plus a `/code-review` run on the diff) and TALOS in `INTEGRATION` mode (security, with the detailed auth/authz review). The feature is ready for a PR only when both approve the same diff. Keep HEIMDALL out of task-level `Reviewers:` lists.

**Lite mode with a single task:** HEIMDALL is skipped, because the task's reviewers already reviewed the whole feature diff. TALOS still runs this phase alone, unless it already reviewed that task as one of its `Reviewers:`; in that case skip the phase. If the findings add a second task, HEIMDALL runs too. Say in the summary what was skipped and why.

1. Once all tasks are `done`, take the PR base branch from the `FLOW_STARTED` entry in `status.md`, unless the user names another one (without that entry: from the user's request, the repository's PR policy or the default branch; if it is ambiguous, ask). Check that the current branch is not the base. Use the **local** base branch: the flow assumes it is up to date with the remote, so do not fetch. Resolve the base and feature head to commit SHAs (`git rev-parse <base-branch>`, `git rev-parse HEAD`). The comparison is the one the PR will show, without the flow's own files: `git diff <base-sha>...<head-sha> -- . ':(exclude)specs'`.
2. Check each reviewer's latest entry with task `-` in `status.md`. An approval (`READY_FOR_PR` from heimdall; `REVIEW_OK` with `auth=none` from talos) for `base=<b> head=<h>` is in force when `<b>` is still the base SHA and `<h>` is the same code as `HEAD` (see "Orchestrator rules"). Reuse it per reviewer, and launch only the ones without an approval in force. Any other verdict for this code means its findings or blocker must be resolved first and the comparison reviewed again.
   Launch them in parallel with the same input: the feature name, the base branch name, both SHAs and the verification result for the head (the latest `VERIFIED` entry whose `head=` is the same code as `HEAD`; if there is none, run the gate of Phase 5 step 2 on the head first, logging it with task `-`).
3. Show the user HEIMDALL's `warning:` line verbatim on every verdict (the review compared against the local base). When TALOS runs alone, give that warning yourself.
4. Wait for both and process their results together:
   - **Either returns `ESCALATED`** (auth/authz): ask the user verbatim and return the answer to ODIN (`ANSWER` mode, with the time) to record it in `## Auth decision`. If the approvals were reset, repeat Phases 3 and 4. Send the remaining findings of both reviewers, and any fix the decision requires, to ODIN as in the next point. If no code has to change, continue the reviewer that escalated with the recorded decision, even though the head is the same.
   - **Either asks for changes** (`INTEGRATION_CHANGES_REQUESTED` from heimdall, `CHANGES_REQUESTED` from talos): launch `odin` in `INTEGRATION` mode **once**, with all the findings of both and the time. ODIN reopens the affected tasks (`changes-requested` plus a `Reopened:` line) or adds new ones. If it returns `CLARIFICATION_REQUESTED`, ask the user. If the approvals were reset, repeat Phases 3 and 4. Run each reopened or new task through Phase 5 (TELCHAR, its `Reviewers:`, close). A reopened task is reviewed by all its `Reviewers:` in `DELTA` mode, with the findings for it, `prev` = the task's last reviewed commit and `head` = the fix; a new task gets a `FULL` review. A task reopened by TALOS that does not list `talos` keeps its `Reviewers:` as they are: TALOS checks the fix in the next pass. Then come back to step 1 with the new head and continue **both** reviewers: the one that asked for changes, to check its findings, and the other because the diff changed.
   - **Either returns `BLOCKED`:** resolve the blocker or tell the user what prevents a verdict; retry that reviewer once it is resolved.
   - **Both approve** (`READY_FOR_PR` and `REVIEW_OK` with `auth=none`): go to Phase 7.
5. **Maximum 3 integration rounds.** A round is one pass of the pair, and it counts when either reviewer asked for changes: the `INTEGRATION_CHANGES_REQUESTED` entries from heimdall and the `CHANGES_REQUESTED` entries from talos with task `-` that share the same `head=` are one round. After that ODIN escalates to the user with the history of findings.
6. **PR precondition.** The latest `heimdall` entry is `READY_FOR_PR` **and** the latest `talos` entry with task `-` is `REVIEW_OK` with `auth=none`, both in force for the intended base and head (step 2). In lite mode with a single task, only TALOS's entry is required: the one with task `-`, or the one for the task if `talos` is in its `Reviewers:`. If the code or the target changes afterwards, review the new comparison; commits that only touch `specs/` do not require it.

### Phase 7 — Wrap-up
1. If `specs/{name}/` has uncommitted changes, commit them (`docs(sdd): final log for {name}`). The integration verdicts stay in force.
2. Summarize for the user: tasks, commits, both integration verdicts (HEIMDALL's and TALOS's, or which one was skipped and why), open observations in `status.md`, and explicitly the auth/authz decisions in force: the Auth policy lines the feature follows and the user's quoted decisions, or the `Entry points: none` statement.
3. Do not `push` or open a PR unless the user asks. Open the PR only when the precondition of Phase 6 step 6 holds.

## Lite mode
For small changes: at most **2 tasks** and no architecture decision. It cuts the number of agent launches. It does **not** relax the user's plan approval, the auth/authz rules or the per-task review.

- **Turning it on:** only with the user's explicit yes (or `--lite`). Log `echo "$(date '+%Y-%m-%d %H:%M') | orchestrator | - | LITE_MODE | on user: <short quote>" >> specs/{name}/status.md`. The latest `LITE_MODE` entry is the one in force.
- **Phases 1–2 in one run:** launch `odin` in `LITE` mode instead of `DRAFT_SPEC` + `PLAN`. It asks all its questions (including auth/authz for the entry points that need a decision) in one `CLARIFICATION_REQUESTED` round, then writes `spec.md`, `plan.md` and `tasks.md` in the same run and returns `PLAN_DRAFTED`. Relay its questions and answers as in Phase 1.
- **No ATHENA, no MIMIR:** Phase 3 is skipped. In Phase 4, ODIN does MIMIR's coverage checks itself and ticks the box as `[x] mimir - skipped (lite) <timestamp>`.
- **Review:** each task gets its reviewers as usual (`argus`, plus `talos` when the task meets one of its cases), in `FULL` and then `DELTA` mode.
- **Integration:** with a single task, HEIMDALL is skipped and TALOS reviews the feature in `INTEGRATION` mode, unless it already reviewed that task as one of its `Reviewers:`. With two tasks, both run as usual.
- **Leaving lite mode:** if ODIN says the feature does not fit (more than 2 tasks, or an architecture decision is needed), or the user asks, show the user ODIN's reasons. On their yes, log `LITE_MODE | off user: <short quote>` and continue in the full flow from Phase 3: `spec.md`, `plan.md` and `tasks.md` stay, and MIMIR reviews them.

## Resuming a flow
If the latest `LITE_MODE` entry in `status.md` is `on`, apply "Lite mode" while resuming.

Check the feature branch first ("Starting a feature", step 5): with a `FLOW_STARTED` entry, the current branch must be the one it records; without one, do that step now. Agents from an earlier session cannot be continued: launch new ones with the full prompt.

Read `status.md` and `tasks.md`. Older logs contain two legacy events: read `VULNS_FOUND` as `CHANGES_REQUESTED`, and ignore `SPEC_REVIEWED` (legacy too). The last entry per task indicates the next step; a reviewer's `BLOCKED` is not a verdict and is skipped:
- `READY_FOR_REVIEW` without a later `VERIFIED` for that commit → run the verification gate (Phase 5 step 2).
- `VERIFY_FAILED` without a later `READY_FOR_REVIEW` → launch `telchar` with the failing command.
- `VERIFIED` without a later verdict from each reviewer that must review it → launch those reviewers (`FULL` for the first `READY_FOR_REVIEW`, `DELTA` after corrections).
- `CHANGES_REQUESTED` (from a reviewer, or from odin in `CLOSE` mode) without a later `READY_FOR_REVIEW` → launch `telchar` with the findings; if the log notes are not enough to fix them, launch that reviewer again first.
- All reviewers' latest verdict is `REVIEW_OK` and the task is not `done` → apply the close rule (Phase 5 step 5), which reads only `status.md`.
- `QUESTION` without `ANSWERED` → launch `odin`.
- `BLOCKED` from telchar → show the user what is missing.
- `ESCALATED` without a later auth `ANSWERED` from odin → ask the user (Phase 5 step 6). With that `ANSWERED` but no later verdict from the reviewer that escalated → launch it in `DELTA` mode with the recorded decision.
- `Status: changes-requested` with a `Reopened:` line → back to Phase 5.

If all three boxes are ticked, or a task is `done`, and `specs/{name}/` was not committed afterwards, make that commit now (see "Orchestrator rules").

During planning, for each `ARCH-NN` take its latest entry (the `ARCH_REQUESTED` line gives `by` and `mode`):
- `ARCH_REQUESTED` → launch `athena` with that id.
- `ARCH_BLOCKED` → send what is missing to the requester (ODIN in the recorded mode, or the user).
- `CLARIFICATION_REQUESTED` from athena → ask the user and relaunch `athena` with the answer.
- `ARCH_PROPOSED`, `by=odin`, and no later `SPEC_DRAFTED`/`PLAN_DRAFTED` from odin citing the id → launch `odin` in the recorded mode with `specs/{name}/arch/ARCH-NN.md`.
- `ARCH_PROPOSED`, `by=user` → show the user `specs/{name}/arch/ARCH-NN.md` and ask again whether to apply it. Never send it to ODIN without that answer.
- `ARCH_ACCEPTED` and no later `SPEC_DRAFTED`/`PLAN_DRAFTED` from odin citing the id → launch `odin` in the recorded mode with the file.
- `ARCH_DISCARDED` → nothing to do.
If an `ARCH_PROPOSED` has no file in `specs/{name}/arch/` (the session ended before it was saved), relaunch `athena` with the same id.

Then check the integration review (the latest entries with task `-` from heimdall and from talos, and whether each is in force: Phase 6 step 2):
- Lite mode with a single task, the task `done` and `talos` in its `Reviewers:` → Phase 7. If `talos` is not in its `Reviewers:`, the points below apply to TALOS's entry alone.
- All tasks `done` and either reviewer without an approval in force for the current base and head → Phase 6 (launch the ones that lack it).
- `INTEGRATION_CHANGES_REQUESTED` from heimdall, or `CHANGES_REQUESTED` from talos with task `-`, with no later `TASK_REOPENED`/`PLAN_RESET` from odin → launch `odin` in `INTEGRATION` mode with the findings of both.
- `ESCALATED` from either without a later auth `ANSWERED` from odin → ask the user.
- `READY_FOR_PR` from heimdall **and** `REVIEW_OK` with `auth=none` from talos, both in force → Phase 7.

## Log and permissions
- `status.md` format (append-only): `YYYY-MM-DD HH:MM | agent | T-xx | EVENT | notes`. Agents write it with `echo "..." >> specs/{name}/status.md`; the hooks in `.claude/hooks/` block any other write to that file.
- The hooks are a best-effort barrier, not a sandbox. If an agent reports `BLOCKED by guard-...`, do not bypass it: check whether it really should have done that.
