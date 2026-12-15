# SDD harness: six decisions to apply

- Date: 2026-12-14
- Decided by: the repo owner, after a real lite-mode run of `/sdd` on a toy feature.
- Audience: the agent that applies these changes. You have not seen that run or the conversation; everything you need is here and in the repo.
- Branch: work on `perf/sdd-continue-and-gate` (commit `4b79b16` or later). Do not commit or push unless the owner asks.

## What you are changing

This repo is a harness for Spec Driven Development with Claude Code subagents. The files that matter:

| Path | What it is |
|---|---|
| `.claude/skills/sdd/SKILL.md` | The orchestrator's instructions (the main session routes all agents) |
| `.claude/agents/{odin,athena,mimir,telchar,argus,talos,heimdall}.md` | The seven subagents |
| `.claude/hooks/guard-bash.sh`, `guard-write.sh` | Permission guards, run as `PreToolUse` hooks per agent |
| `.claude/hooks/tests/test-guards.sh` | Tests for the guards (104 pass today) |
| `.claude/skills/sdd/templates/` | Templates copied into each project and each feature |
| `README.md` | User documentation; it repeats most rules and must stay in step |

Apply the six decisions in this order: D1, D6, D2, D3, D5, D4. D6 rewrites the auth/authz sections that D1 touches, so do it right after D1. D5 builds on D1, D6 and D3. D4 goes last because it rewrites the status words in every agent file and throughout `SKILL.md`, including sentences the others edit first; D5 and D6 are written with D4's vocabulary already.

## Rules for the whole change

- The decisions are settled. Do not reopen them. Where this document leaves a detail to you, it says so; anything else that is unclear is a question for the owner, not a choice for you.
- Auth/authz stays the user's decision in every case, and it is still reviewed on every task. D6 changes when the user is asked, not who decides. Outside what D6 states, none of the existing wording about "no auth by design", loopback or minimum severity is to be removed or softened.
- The section "Authentication and authorization (mandatory on every review)" appears in `argus.md`, `talos.md` and `heimdall.md`. Keep the shared bullets word-for-word identical wherever they remain after your edits (D5 reduces HEIMDALL's copy to the delegated form).
- Every rule you change in an agent or in `SKILL.md` also changes wherever the README and the templates state it. Search before you finish: `grep -rn -i "entry point\|ESCALATE\|VULNS_FOUND\|talos" .claude README.md`.
- Do not edit a feature's files under `specs/` in any project; this change is to the harness only.
- Finish by running `bash .claude/hooks/tests/test-guards.sh`. It must end with `failed=0`.

---

## D1. An entry point is a trust boundary

### Decision

An **entry point** is an interface through which a caller outside the process can reach the code:

- HTTP, RPC or GraphQL routes, and WebSocket endpoints
- listeners and their bind address (`--host`)
- docs/OpenAPI endpoints
- webhooks
- queue or event consumers
- CLI options that open a listener

Code that runs with more privilege than its caller (setuid binaries, sudo rules, a service used by less-privileged users) is **not** an entry point for this flow; the owner decided this explicitly. It raises no auth question by itself, and TALOS still reviews it under least privilege when the task is assigned to it.

The command-line arguments, stdin, files and environment variables of a local process are **inputs**, not entry points. They get no auth question. They are still reviewed for validation (injection, path traversal, unsafe deserialization) as part of the normal review.

A feature with no entry points says so explicitly, and the user confirms it when approving the plan.

TALOS is assigned to a task only when the task does at least one of these:

1. creates or changes an entry point
2. touches authentication, authorization, session or token code
3. handles secrets or credentials
4. handles sensitive data or PII
5. adds or changes a dependency
6. passes external input to a shell command, SQL, a filesystem path, a template or a deserializer

Every task still lists `argus`, and ARGUS still does the auth/authz check on every task.

### Why

In the trial run the feature was a 39-line bash script that turns a title into a slug. Because the current definition includes "files, environment variables", ODIN treated `argv` and stdin as two entry points, asked the user two auth questions about them, and assigned TALOS. None of that found anything. The same definition makes almost every task qualify, so the rule stops separating risky tasks from ordinary ones.

### What to change

- **Definition.** Replace the parenthesised list `(HTTP routes, CLI options that open a listener, bind address/--host, docs/OpenAPI endpoints, files, environment variables)` with the list above, and add the sentence about inputs once per file. It appears in `argus.md:36`, `talos.md:36`, `heimdall.md:23`, `athena.md:33`, `odin.md` (modes `DRAFT_SPEC` and `PLAN`) and the comment in `templates/spec/spec.md:33-34`.
- **No entry points.** In `odin.md` (`DRAFT_SPEC` and `LITE`): when the feature creates or changes no entry point, ODIN asks no auth question and writes this in `## Auth decision`:

  ```
  - Entry points: none. <one line saying what the feature reads and writes>
  ```

  In `APPROVE` mode ODIN adds the user's approval under it, using the quote and time the orchestrator passes:

  ```
  - User confirmation, quoted verbatim: > "..."  (YYYY-MM-DD HH:MM)
  ```

  State in `odin.md` that adding this line during `APPROVE` is not a material change and does not reset the approvals.
- **Preconditions.** D6 redefines what makes `## Auth decision` complete; the `Entry points: none` statement is one of the complete forms. Three places check it: `odin.md` `PLAN` ("do not draft the plan"), `odin.md` `APPROVE` ("never tick it if the spec lacks..."), and `SKILL.md` Phase 4 step 1. In Phase 4 step 2 the orchestrator shows the user that statement, so the approval covers it.
- **Reviewers.** In the shared auth section: when the spec declares no entry points and the diff adds none, the `auth/authz:` line says so and there is no finding. When the diff creates an entry point that `## Auth decision` does not cover, the reviewer escalates exactly as today.
- **TALOS assignment.** Replace the assignment sentence in `odin.md:50` with the six cases. Update the matching statements: `mimir.md:24` ("tasks in sensitive areas without `talos`"), the lite coverage check in `odin.md` `APPROVE`, `templates/spec/tasks.md:6`, `templates/spec/plan.md:11`, `templates/project/AGENTS.md:38` and `:79`, and `README.md:53`.
- **Template default.** `templates/spec/tasks.md:12` and the example in `odin.md:47` show `Reviewers: argus, talos`. Change both to `Reviewers: argus`, so that TALOS is added on purpose. The README example at `README.md:162` may keep both reviewers, since it shows a task with an entry point.

### Done when

- No file under `.claude/` or `README.md` lists files or environment variables as entry points.
- `odin.md` describes the `Entry points: none` path from spec to approval, and the three preconditions accept it.
- The six TALOS cases read the same in `odin.md`, `mimir.md`, the templates and the README.

---

## D6. Ask the user about auth/authz only when a decision is missing

### Decision

Only the user decides auth/authz, and every task is still reviewed for it. What changes: a decision the user has already made is applied without asking again.

**A user decision exists in one of three forms.**

1. The project's **Auth policy**: a section of `AGENTS.md` that the user writes or confirms once. It is a standing decision for every feature.
2. A **feature decision** in `spec.md#Auth decision`, quoting the user verbatim with the date. It is used for the cases below that must be escalated.
3. The **plan approval**, which covers the plan's "Entry points and auth" table.

**Each entry point is classified.** ODIN does it while drafting the spec; the reviewers check it against the code.

- **Follows the policy.** The policy covers that type of entry point and the feature applies it as written. No question is asked. ODIN records it in `## Auth decision`, quoting the policy line it follows, and in the plan table. The user sees it when approving the plan.
- **Needs a decision.** These four cases always go to the user, and only these:

  | | Case | Examples |
  |---|---|---|
  | A | Access without authentication, or weaker than the policy or a recorded decision | a public route that the policy does not list as public; binding outside loopback; dropping a check the policy requires |
  | B | A change to the permission model | a new role or permission; changing who can do what on existing data or actions |
  | C | An unplanned entry point | a reviewer finds in the diff an entry point that is not in the approved plan table |
  | D | A type the policy does not cover | the repo's first webhook or queue consumer; a policy line left empty; no policy at all |

Everything else is resolved by the agents applying the policy and the recorded decisions.

**Reviewer findings are split three ways.**

| Finding | What it is | Verdict |
|---|---|---|
| Implementation defect | The code does not enforce what the policy, a recorded decision or the plan table says: a missing middleware, a check that can be bypassed, the wrong role tested | `CHANGES_REQUESTED`, blocking, to TELCHAR. The user is not asked: the decision exists and the code is wrong |
| Needs a decision | One of the cases A to D, with no decision that covers it | `ESCALATED`, to the user |
| Hardening note | A low-severity suggestion that goes beyond what was decided | An observation in the log (`obs=low`). It does not block and is not escalated |

**Recording a decision does not reset the approvals by itself.** They are reset only when the decision forces a change to the requirements, the tasks or the plan's approach. Adding the decision to `## Auth decision` and its row to the plan table is not a material change.

**What does not change.** An agent never decides auth/authz and never classifies unauthenticated access as acceptable on its own. "No auth by design", "local tool" or "non-goal" written by an agent or taken from the brief is not a decision. Binding to loopback is not authentication. The minimum severities stay, and now set the severity of an implementation defect.

### Why

The clause was written so that auth could never be skipped, and it works: but it asks far more than it needs to. ODIN must ask about every entry point of every feature and obtain a quote for each one. Any reviewer finding about auth, of any severity, stops the task and goes to the user, even when the user already decided and the code simply fails to do it. Each answer then resets the three approvals, which repeats the consistency review and the plan approval. In the trial run this produced two auth questions for a script with no network interface.

A question the user has already answered is noise, and enough noise teaches the user to approve without reading. Asking only when a decision is missing keeps the questions that matter visible.

### What to change

- **`templates/project/AGENTS.md`, section 2.4.** Replace the last TODO (authentication mechanisms, "context only") with a section the agents treat as the user's standing decision:

  ```
  ### Auth policy (decided by the repo owner; agents apply it and never edit it)
  - HTTP/RPC routes: TODO who may call them and through which mechanism
  - Routes that are public (no authentication): TODO list, or "none"
  - Listeners and bind address: TODO
  - Webhooks: TODO
  - Queue and event consumers: TODO
  - Docs/OpenAPI endpoints: TODO
  - Roles and permissions: TODO
  - Decided by: TODO name and date
  ```

  A line that is missing or still `TODO` means that type is not covered (case D). Rewrite the auth bullet of section 1 (line 34) to describe D6.
- **`SKILL.md`, Init.** List the Auth policy among the `TODO`s. Step 6 already says values are written only after the user confirms each one; for this section say it again explicitly, because a policy guessed by an agent would be an agent deciding auth.
- **No policy yet.** When ODIN needs a decision and the policy is empty, its questions for case D ask for the policy itself, not for one answer per entry point. After the user answers, the orchestrator offers to save the answer as the project's Auth policy and writes it to `AGENTS.md` only on the user's yes. ODIN cannot write that file.
- **`odin.md`.**
  - `DRAFT_SPEC` and `LITE`: read the Auth policy, classify every entry point, and ask only about cases A, B and D, all in one round. Replace the instruction to ask about every entry point.
  - `## Auth decision` is complete when every entry point of the feature has one of these, or the section says `Entry points: none` (D1):

    ```
    - Entry point: POST /reports
      - Follows Auth policy: "HTTP/RPC routes: session cookie via requireSession; role member or above"
    - Entry point: GET /status
      - Needs a decision: case A, not in the policy's public list
      - User decision, quoted verbatim: > "..."  (YYYY-MM-DD HH:MM)
    ```

    This replaces "the user's verbatim quote for each entry point" in the `PLAN` and `APPROVE` preconditions.
  - `ANSWER`: ODIN answers an auth question itself when the policy or a recorded decision covers it, quoting the line. It escalates only cases A to D. Replace the paragraph that sends every auth question to the user with one narrow exception.
  - `APPROVE`: replace "Any change to `## Auth decision`, or to how an entry point authenticates or is exposed, is always a material change" with the reset rule above.
  - `CLOSE`: a task stays open only while a needs-a-decision finding has no recorded decision (`ESCALATED`, or `auth=open` after D4). Remove "of any severity": hardening notes do not keep a task open.
- **`argus.md` and `talos.md`, the shared auth section.** Keep the bullets on inspecting each entry point, loopback, the phrases that never count and the minimum severities. Replace the two bullets that say a decision counts only with a user quote and that any finding without one is escalated. Use this text in both files:

  > - A user decision exists in three forms: the Auth policy in `AGENTS.md`, an entry in `spec.md#Auth decision` quoting the user with its date, and the approved "Entry points and auth" table in `plan.md`. Text written by an agent that quotes none of them does not count.
  > - Classify each auth/authz finding. **Implementation defect:** the code does not enforce what the policy, a recorded decision or the plan table says. It is a blocking finding for TELCHAR; do not escalate it. **Needs a decision:** access without authentication or weaker than what was decided; a change to roles or permissions; an entry point in the diff that is not in the plan table; a type of entry point the policy does not cover. If no decision covers it, do not approve: escalate it. **Hardening note:** a low-severity suggestion beyond what was decided. Report it as an observation; it does not block.
  > - You never accept or decide an auth/authz trade-off, and you never treat a missing decision as an implementation detail.

  ARGUS's delegated form (when TALOS is a reviewer) and its check that every entry point is in the plan table stay as they are; a missing one is case C.
- **`heimdall.md`.** D5 already reduces its auth section to the delegated form. A missing entry point is case C.
- **`athena.md`.** It lists open questions for the user only for cases A to D; for the rest it says which policy line the proposal follows.
- **`SKILL.md`.**
  - Orchestrator rules: keep "auth/authz is decided only by the user" and the ban on anchoring phrases. Add that the orchestrator may quote the Auth policy and recorded decisions verbatim to an agent, and nothing else about auth.
  - Phase 1: ODIN's auth questions cover only cases A, B and D.
  - Phase 4 step 1: the completeness check as defined above. Step 2: show the plan's entry-point table, marking which rows follow the policy and which carry a decision of the user. The approval covers the table; do not ask a second question to confirm it.
  - Phase 5 step 5: a task is not closed while a needs-a-decision finding is open. Step 6: only `ESCALATED` findings go to the user; an auth implementation defect follows step 4 like any other finding. After the user answers, ODIN records the decision and the approvals are reset only under the rule above.
  - Phase 6, Phase 7 and "Resuming a flow": the same split. Phase 7 reports the decisions in force: the policy lines used and the user's quoted decisions.
- **`templates/spec/spec.md` and `templates/spec/plan.md`.** The `## Auth decision` comment describes the two entry forms and no longer says that any later change resets the approvals. The plan table's second column becomes "Policy line or user decision it follows".
- **`README.md`.** Rewrite the paragraph "Auth/authz is always your decision" (line 26) and the `spec.md#Auth decision` example under "File formats" (lines 136-146); describe the Auth policy in "Getting started" step 3.

### Done when

- A feature whose entry points all follow the Auth policy goes from idea to PR without an auth question, and its plan table shows every entry point with the policy line it follows.
- Each of the cases A to D, followed through `odin.md`, the reviewers and `SKILL.md`, ends in a question to the user, and nothing else about auth does.
- A reviewer that finds a missing check on an entry point whose auth was decided returns `CHANGES_REQUESTED`, and the flow sends it to TELCHAR.
- `grep -rn "whatever its severity\|of any severity\|always a material change" .claude README.md` returns nothing.
- No agent file lets an agent write or accept an auth decision; the three sentences under "What does not change" are still present in the reviewers' section.

---

## D2. Reviewers get a scratch directory

### Decision

Agents on the `verify` guard profile (ATHENA, ARGUS, TALOS, HEIMDALL) may write under one directory and nowhere else:

```
/tmp/sdd-review/
```

Inside it they may redirect output, and use `mkdir`, `cp` (as destination), `sed -i`, `tee` and `rm`. The repo stays read-only for them, and everything else the profile blocks today stays blocked: `mv`, `ln`, `chmod`, `chown`, git mutations, dependency installs, `sudo`, `eval`, piping a download to a shell.

### Why

In the trial run ARGUS could not capture stdout and stderr separately, and could not make a copy of the tool with one line broken to prove that the tests fail when the behaviour is wrong. It had to argue both points from reading the code. Checking that tests are meaningful is ARGUS's main job, and the guard was blocking the direct way to do it.

### What to change

- **`guard-bash.sh`, `verify` profile.** A command that would count as mutating is allowed when every write target is under `/tmp/sdd-review/`:
  - redirections (`>`, `>>`, `2>`, `&>`): the target is `/dev/null`, a file-descriptor duplication, or a path starting with `/tmp/sdd-review/`
  - `mkdir`, `rm`, `tee`, `sed -i`: every path argument starts with `/tmp/sdd-review/`
  - `cp`: the last argument starts with `/tmp/sdd-review/`; sources may be repo paths
  - a target containing `..`, `~`, a variable or a command substitution is rejected
  - the `status.md` rule is unchanged: only the exact log `echo` form may touch it

  How you parse the command is yours to decide. The guard is a best-effort pattern matcher, so when a command is too complex to classify, block it.
- **`test-guards.sh`.** Add cases for the `verify` profile. At least these must hold:

  | Command | Expected |
  |---|---|
  | `bash tools/x.sh > /tmp/sdd-review/demo/out.txt 2> /tmp/sdd-review/demo/err.txt` | allow |
  | `mkdir -p /tmp/sdd-review/demo/argus` | allow |
  | `cp -r tools /tmp/sdd-review/demo/argus/` | allow |
  | `sed -i 's/a/b/' /tmp/sdd-review/demo/argus/tools/x.sh` | allow |
  | `rm -r /tmp/sdd-review/demo/argus` | allow |
  | `bash tools/x.sh > out.txt` | block |
  | `cp /tmp/sdd-review/demo/x.sh tools/x.sh` | block |
  | `sed -i 's/a/b/' tools/x.sh` | block |
  | `rm -r /tmp/sdd-review/../other` | block |
  | `echo x > /tmp/sdd-review/../../etc/x` | block |
  | `mv tools/x.sh /tmp/sdd-review/demo/` | block |
  | `echo x > /tmp/other/file` | block |

  Keep the `append-only` profile (ODIN, MIMIR) unchanged and add one case showing it still blocks a redirect into `/tmp/sdd-review/`.
- **`argus.md`.** In the Tests step, say that it can use `/tmp/sdd-review/{name}/argus/` to capture output and to run the tests against a mutated copy, and that it removes that directory when it finishes. The intro sentence "You do not modify code or documents" stays true and should say that the scratch directory is the one exception.
- **`talos.md`, `heimdall.md`, `athena.md`.** One sentence each: the same directory, with their own subfolder (`/tmp/sdd-review/{name}/<agent>/`), is available for command output. Separate subfolders matter because ARGUS and TALOS run in parallel.
- **`README.md`.** Update the `verify` row of the permissions table (line 183).

### Done when

- The table above passes in `test-guards.sh`, and the earlier 104 cases still pass.
- A reviewer can follow its own instructions to capture stderr on its own and to run a mutated copy, without any write landing in the repo.

---

## D3. The orchestrator commits `specs/` at milestones

### Decision

The orchestrator commits `specs/{name}/`, and only that path, at three moments:

| When | Commit message |
|---|---|
| The plan is approved (Phase 4, after verifying the three boxes) | `docs(sdd): spec and plan for {name}` |
| A task is closed (Phase 5, after logging `DONE`) | `docs(sdd): close T-xx of {name}` |
| Wrap-up (Phase 7), if `specs/{name}/` has uncommitted changes | `docs(sdd): final log for {name}` |

TELCHAR never stages or commits anything under `specs/`. The verification gate and HEIMDALL ignore `specs/`. A `READY_FOR_PR` verdict stays valid when the only changes since the reviewed head are under `specs/`.

### Why

The flow never said who commits the spec, plan, tasks and log. In the trial run the orchestrator had to tell TELCHAR to leave `specs/` out, and those files were never committed, so the record of the feature existed only in the working tree. Committing at milestones keeps that record in the PR and lets a flow be resumed from another machine. Having the orchestrator do it keeps TELCHAR's commits to code only, which is what the reviewers diff.

### What to change

- **`SKILL.md`.** Add the three commits at the steps named in the table. Use a commit limited to the path, for example `git add specs/{name} && git commit -m "<message>" -- specs/{name}`. Add an orchestrator rule: these are the only commits it makes, always on the feature branch, and it never pushes.
- **Approval resets.** When a material change resets the approvals, the changed files are committed at the next approval with the same message as the first row. Say this in Phase 4.
- **Reviewer diffs.** Wherever the skill or a reviewer runs a diff over a commit range, exclude the folder: `git diff <prev>..<head> -- . ':(exclude)specs'`. This covers the `DELTA` range in Phase 5 step 4 and in `argus.md` and `talos.md`, and the whole-feature diff in `heimdall.md` and Phase 6 step 1.
- **Verification gate (Phase 5 step 2).** It already allows changes under `specs/`. It also checks that `HEAD` is the commit TELCHAR reported; that still holds, because the `docs(sdd)` commits are made only at approval and after a task is closed, never between `READY_FOR_REVIEW` and the reviews. State that ordering in the step.
- **`READY_FOR_PR` reuse (Phase 6 steps 2 and 6, and "Resuming a flow").** Today the verdict is tied to an exact base and head pair. Change the check: a `READY_FOR_PR` for `base=<b> head=<h>` is still in force when the base is unchanged and `git diff --quiet <h> HEAD -- . ':(exclude)specs'` succeeds.
- **`telchar.md`.** Stage only the files of the task, never `specs/`, and do not use `git add -A` or `git add .`.
- **`templates/project/AGENTS.md` section 2.2 and `README.md`.** Describe the three commits and who makes them.

### Done when

- Following `SKILL.md` literally, a one-task feature ends with a clean working tree and `specs/{name}/` committed.
- The wrap-up commit made after HEIMDALL approved does not force a new integration review.
- No reviewer instruction would show changes under `specs/` in a diff it is asked to review.

---

## D5. TALOS reviews the whole feature once, next to HEIMDALL

### Decision

Before a PR, TALOS reviews the complete feature diff once, in a new `INTEGRATION` mode, in parallel with HEIMDALL. A feature is ready for a PR only when both approve the same diff.

- **Scope.** TALOS applies its whole checklist to the combined diff: auth/authz of every entry point, secrets, least privilege, validation, session and token handling, dependencies. HEIMDALL keeps cross-task behaviour, compatibility and integration tests.
- **Auth/authz.** TALOS does the detailed auth/authz review of the combined diff. HEIMDALL only checks that every entry point in the diff is in the plan's "Entry points and auth" table, as ARGUS does on a task that also lists TALOS.
- **Findings.** They are routed like HEIMDALL's: ODIN, in `INTEGRATION` mode, reopens the task each finding belongs to or adds a new one.
- **Rounds.** The limit stays at 3 integration rounds. A round is one pass of the pair; it counts when either reviewer asked for changes.
- **Lite mode with one task.** Phase 6 is still skipped for HEIMDALL. TALOS runs in `INTEGRATION` mode unless it already reviewed that task as one of its `Reviewers:`.

### Why

D1 assigns TALOS to far fewer tasks. That is the point of D1, but it means a feature could reach a PR without any security review of code that looked harmless task by task. One pass over the whole diff closes that gap for the cost of a single launch, and it sees interactions between tasks that a per-task review cannot.

### What to change

- **`talos.md`.**
  - Add `INTEGRATION` to the modes. Input: the feature name, the base branch, the base and head SHAs and the verification result for the head. It reviews `git diff <base-sha>...<head-sha> -- . ':(exclude)specs'` (see D3) and may use its scratch directory (see D2).
  - The check "confirm your role is in the task's `Reviewers:`" applies to `FULL` and `DELTA` only.
  - Each finding names the task whose code it involves (`T-xx`), or says that no existing task covers it, as HEIMDALL does.
  - It logs one line with task `-`, with the same three verdicts as a task review and these fields first:

    ```
    echo "$(date '+%Y-%m-%d %H:%M') | talos | - | REVIEW_OK | base=<base-sha> head=<head-sha> obs=low auth=none no blocking findings" >> specs/{name}/status.md
    ```

  - After fixes it is continued in `INTEGRATION` mode with its previous findings and the new head, and reviews the range since the head it last reviewed, plus each earlier finding.
- **`heimdall.md`.** Replace its full auth/authz section with the delegated form `argus.md` uses when TALOS is a reviewer: list the entry points of the diff, confirm each is in the plan table, and escalate one that is missing. Its `auth/authz:` line says the detailed review is TALOS's.
- **`SKILL.md`, Phase 6.**
  - Step 2: launch `heimdall` and `talos` (`INTEGRATION`) in parallel with the same base, head and verification result. A verdict is reused only per reviewer: launch again just the one that has no approving entry for the pair.
  - Step 4: process both results together. If either asks for changes, send all findings of both to ODIN in `INTEGRATION` mode in one launch. If either escalates auth/authz, follow the existing escalation path.
  - After the fixes, continue both for the new head: the one that asked for changes, to check its findings, and the other because the diff changed.
  - Steps 5 and 6: the round limit as defined above, and the PR precondition becomes: the latest `heimdall` entry is `READY_FOR_PR` **and** the latest `talos` entry with task `-` is `REVIEW_OK` with `auth=none`, both for the intended base and head (with the `specs/`-only allowance from D3).
  - The lite paragraph at the top of Phase 6, the "Lite mode" section and Phase 7's summary: state the one-task rule above, and report both verdicts.
- **`SKILL.md`, "Resuming a flow".** The integration checks read both reviewers' task `-` entries.
- **`odin.md`, `INTEGRATION` mode.** Findings may come from HEIMDALL or TALOS. The `Reopened:` line and the `TASK_REOPENED` notes name the one that raised the finding (`by heimdall` or `by talos`). The round count includes TALOS's `CHANGES_REQUESTED` entries with task `-`; two entries for the same head are one round.
- **Reopened tasks.** A task reopened by a TALOS finding is re-reviewed by its own `Reviewers:` in `DELTA` mode, as today. If the task does not list TALOS, the next `INTEGRATION` pass is where TALOS checks the fix; do not add TALOS to the task's `Reviewers:`, since that would be a material change.
- **`templates/spec/tasks.md`, `templates/project/AGENTS.md`, `README.md`.** The reopening text says "by heimdall or talos"; the flow description, the integration step, the agents table and the lite paragraph describe the pair.

### Done when

- Following `SKILL.md` literally, no feature can reach Phase 7 without a `talos` verdict that covers its whole diff, except a one-task lite feature whose task TALOS already reviewed.
- `heimdall.md` no longer carries the full auth/authz section, and `argus.md` and `talos.md` still share theirs word for word.
- The PR precondition names both reviewers in Phase 6, in "Resuming a flow" and in the README.

---

## D4. One vocabulary for the log and the RESULT, for every agent

### Decision

An agent's `## RESULT` `status` is the event of the last line it appended to `status.md` in that run. One word has one meaning in both places, for all seven agents. `to:` is always `orchestrator`, since only the orchestrator routes.

| Agent | `status` values (each is also the log event) | Replaces in the `RESULT` |
|---|---|---|
| ARGUS, TALOS | `REVIEW_OK`, `CHANGES_REQUESTED`, `ESCALATED`, `BLOCKED` | `APPROVED`, `CHANGES_REQUESTED`, `ESCALATE` |
| HEIMDALL | `READY_FOR_PR`, `INTEGRATION_CHANGES_REQUESTED`, `ESCALATED`, `BLOCKED` | `APPROVED`, `CHANGES_REQUESTED`, `ESCALATE`, `BLOCKED` |
| MIMIR | `APPROVED`, `CHANGES_REQUESTED` | unchanged |
| ATHENA | `ARCH_PROPOSED`, `ARCH_BLOCKED`, `CLARIFICATION_REQUESTED` | `DONE`, `BLOCKED`, `ESCALATE` |
| TELCHAR | `READY_FOR_REVIEW`, `QUESTION`, `BLOCKED` | `DONE`, `QUESTION`, `ESCALATE` |
| ODIN | `SPEC_DRAFTED`, `PLAN_DRAFTED`, `ARCH_REQUESTED`, `CLARIFICATION_REQUESTED`, `APPROVED`, `CHANGES_REQUESTED`, `ANSWERED`, `DONE`, `TASK_REOPENED`, `PLAN_RESET` | `DONE`, `QUESTION`, `ESCALATE`, `CHANGES_REQUESTED`, `APPROVED` |

Five details follow from the rule:

- **ARGUS and TALOS** keep `ESCALATED` for one meaning only: an auth/authz finding with no recorded user decision. A reviewer launched for a task that does not list it in `Reviewers:` gives no verdict and returns `BLOCKED`.
- **TALOS** no longer writes `VULNS_FOUND`; it uses `CHANGES_REQUESTED`.
- **MIMIR** appends one line per run, `APPROVED` or `CHANGES_REQUESTED`, with the counts in the notes. It no longer writes `SPEC_REVIEWED`.
- **ODIN** logs `CHANGES_REQUESTED` in the two cases that had a `RESULT` but no event: when it withholds its approval in `APPROVE` mode (task `-`), and when it asks TELCHAR for fixes in `CLOSE` mode (task `T-xx`).
- **ODIN's `RESULT`** gains a line, `approvals: intact | reset`, in every mode. A run can answer a question and also reset the approvals, and one status word cannot say both.

The verdict line that ARGUS and TALOS write in `status.md` starts its notes with three fields:

```
head=<sha> obs=<none|low|medium|high> auth=<none|open> <free text>
```

- `obs` is the highest severity among the findings and observations the reviewer leaves open.
- `auth=open` means there is an auth/authz finding that needs a user decision (the four cases of D6) and has none recorded. An implementation defect or a hardening note does not set it.

### Why

Two vocabularies were in use. ARGUS logged `REVIEW_OK` but returned `status: APPROVED`; TALOS logged `VULNS_FOUND` but returned `status: CHANGES_REQUESTED`; HEIMDALL, ATHENA, TELCHAR and ODIN have the same kind of mismatch. `SKILL.md` routes on both sets of words, which invites mistakes, and a flow resumed from the log sees different words from the ones the live flow used. The reviewers also returned `to: odin`, although the orchestrator has closed clean tasks itself for some time.

The `obs` and `auth` fields solve a second problem. The orchestrator may close a task only if no reviewer reported a medium-or-higher observation, but that fact was only in the reviewer's reply. After resuming in a new session it is gone, and the orchestrator has to launch ODIN to be safe.

### What to change

- **Every agent file, closing block.** Replace the `status:` line with the agent's row of the table and the `to:` line with `to: orchestrator`. ARGUS and TALOS become:

  ```
  ## RESULT
  status: REVIEW_OK | CHANGES_REQUESTED | ESCALATED | BLOCKED
  to: orchestrator
  auth/authz: <unchanged>
  details: <unchanged>
  ```

  ODIN becomes:

  ```
  ## RESULT
  status: <the event of the last log line of this run>
  approvals: intact | reset
  to: orchestrator
  details: <unchanged>
  ```

- **Every agent file, body.** The old words are also used in running text, as in `RESULT: ESCALATE → user` or `QUESTION → odin`. Rewrite each with the new status and no arrow. The mapping:

  | Old phrase | New status | Agent |
  |---|---|---|
  | `ESCALATE → user` | `CLARIFICATION_REQUESTED` | ODIN, ATHENA |
  | `QUESTION → athena` | `ARCH_REQUESTED` | ODIN |
  | `CHANGES_REQUESTED → orchestrator`, `CHANGES_REQUESTED → telchar` | `CHANGES_REQUESTED` | ODIN |
  | `DONE → orchestrator` (`INTEGRATION` mode) | `TASK_REOPENED`, or `PLAN_RESET` when a new task reset the approvals | ODIN |
  | `QUESTION → odin` | `QUESTION` | TELCHAR |
  | `ESCALATE → odin` (approvals missing, dependencies not done) | `BLOCKED` | TELCHAR |
  | `ESCALATE → odin` (auth/authz finding) | `ESCALATED` | ARGUS, TALOS, HEIMDALL |
  | `ESCALATE → odin` (the reviewer is not in the task's `Reviewers:`) | `BLOCKED` | ARGUS, TALOS |

  When a run appends more than one line, the order decides the status. Say so where it matters: in ODIN's `LITE` mode `SPEC_DRAFTED` comes before `PLAN_DRAFTED`; in `ANSWER` mode a `PLAN_RESET` comes before `ANSWERED`; in `INTEGRATION` mode the `TASK_REOPENED` lines come before a `PLAN_RESET`.
- **`argus.md` and `talos.md`, log examples.** They carry the fields, for instance:

  ```
  echo "$(date '+%Y-%m-%d %H:%M') | argus | T-xx | REVIEW_OK | head=abc1234 obs=low auth=none all criteria met; 1 note on naming" >> specs/{name}/status.md
  ```

  The guards already accept `=` in the notes; add one such line to `test-guards.sh` as an allowed case.
- **`mimir.md`.** One log line per run; the counts in the notes must match the report, as today.
- **`SKILL.md`.** It routes on these words throughout; update every phase and "Resuming a flow" to the new statuses. In particular:
  - Phases 1 and 2 and the lite section: ODIN's questions arrive as `CLARIFICATION_REQUESTED`, its ATHENA consultations as `ARCH_REQUESTED`. The ATHENA bullets use `ARCH_PROPOSED`, `ARCH_BLOCKED` and `CLARIFICATION_REQUESTED` in place of `DONE`, `BLOCKED` and `ESCALATE`.
  - Phase 5 step 1: TELCHAR returns `READY_FOR_REVIEW`, `QUESTION` or `BLOCKED`. `BLOCKED` is new as a routed status: show the user what TELCHAR reports is missing.
  - Phase 5 steps 3 and 4: a reviewer's `BLOCKED` means the orchestrator launched the wrong reviewer; it does not count as a verdict.
  - Phase 5 step 5, third condition, becomes: each reviewer's latest verdict line has `obs=none` or `obs=low`, and `auth=none`. With `obs=medium` or `obs=high` on a `REVIEW_OK`, launch ODIN in `CLOSE` mode. With `auth=open`, go to step 6. A verdict line without the fields (an older log) goes to ODIN in `CLOSE` mode.
  - Phase 6 step 4: HEIMDALL's four statuses, without the parenthesised log names that are now the same word.
  - Wherever the skill says "if that resets the approvals", the orchestrator reads `approvals: reset` in ODIN's `RESULT`.
  - "Resuming a flow" uses the same close rule and no longer needs the sentence about not having the reviewers' RESULTs in front of you.
- **Legacy events.** `VULNS_FOUND` and `SPEC_REVIEWED` are no longer written, but older logs contain them. Wherever a list of events is read (`SKILL.md` step 5 and the resume section, `odin.md` `CLOSE` and `APPROVE`, `telchar.md` Corrections), keep them marked as legacy: `VULNS_FOUND` is read as `CHANGES_REQUESTED`, and `SPEC_REVIEWED` is ignored.
- **`templates/spec/status.md`, `templates/project/AGENTS.md`, `README.md`.** Describe the rule and the fields, mark the two legacy events in the event lists, and fix the README's sample `RESULT` block (lines 33-36), the routing paragraph above it (line 30) and the sentence telling authors of new reviewers what to copy (line 51).

### Done when

- For each agent file, the words on its `status:` line are exactly the events its Log section says it writes.
- `grep -rn "ESCALATE →\|QUESTION →\|DONE →\|CHANGES_REQUESTED →" .claude README.md` returns nothing.
- `grep -rn "VULNS_FOUND\|SPEC_REVIEWED" .claude README.md` returns only lines that mark them as legacy.
- `grep -n "^to:" .claude/agents/*.md` shows `to: orchestrator` seven times.
- The close condition in `SKILL.md` can be evaluated from `status.md` alone.

---

## What the trial run did not cover

The run was lite mode with one task, and the implementation passed on the first review. These paths have never run for real, so take extra care that your edits leave them coherent: a failed verification gate (`VERIFY_FAILED`), the correction cycle, `DELTA` reviews, an auth/authz escalation raised by a reviewer, MIMIR, HEIMDALL and the full (non-lite) flow.

## Report back

When you finish, report: the files changed per decision, the final line of `test-guards.sh`, any place where the repo did not match what this document describes, and any detail you had to settle yourself.
