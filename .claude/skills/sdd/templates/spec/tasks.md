

# Tasks <spec_name>

<!-- One section per task. Every requirement in spec.md must be covered by at least one task and every task must cover at least one requirement.
     Every task lists at least `argus`; `talos` is added only when the task does at least one of these:
     (1) creates or changes an entry point; (2) touches authentication, authorization, session or token code; (3) handles secrets or credentials; (4) handles sensitive data or PII; (5) adds or changes a dependency; (6) passes external input to a shell command, SQL, a filesystem path, a template or a deserializer. -->

### T-01 <short title>
- Covers: REQ-01
- Acceptance: <verifiable criteria: tests, commands or observable behavior, including public interfaces to test for behavior changes>
- Depends on: none
- Reviewers: argus
- Status: todo


### Status
Valid `Status` values and who sets them:

- `todo`: pending. (odin)
- `in-progress`: TELCHAR is working on it. (telchar)
- `blocked`: TELCHAR has a question for ODIN and is waiting for an answer. (telchar)
- `in-review`: implemented; waiting for all `Reviewers`. (telchar)
- `changes-requested`: a reviewer asked for corrections, or ODIN reopened the task after the integration review; goes back to `in-progress` when TELCHAR picks them up. (odin / orchestrator)
- `done`: the latest verdict of each assigned reviewer is REVIEW_OK in status.md. (orchestrator, or odin when a judgment is needed)

Flow: `todo → in-progress → blocked → in-review → changes-requested → done`.
Reopening: if the integration review (HEIMDALL and TALOS) requests changes, ODIN can move a `done` task back to `changes-requested` and adds a line below its `Status`, one per reopening, which is never removed:
`- Reopened: <YYYY-MM-DD HH:MM> by <heimdall | talos>: <one-line summary of the finding>`
Available reviewers: `argus`, `talos` (or others added later).
