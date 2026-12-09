
# Tasks <spec_name>

<!-- One section per task. Every requirement in spec.md must be covered by at least one task and every task must cover at least one requirement.
     Every task lists at least `argus`; tasks that create or change an entry point also list `talos`. -->

### T-01 <short title>
- Covers: REQ-01
- Acceptance: <verifiable criteria: tests, commands or observable behavior>
- Depends on: none
- Reviewers: argus, talos
- Status: todo

### Status
Valid `Status` values and who sets them:

- `todo`: pending. (odin)
- `in-progress`: TELCHAR is working on it. (telchar)
- `blocked`: TELCHAR has a question for ODIN and is waiting for an answer. (telchar)
- `in-review`: implemented; waiting for all `Reviewers`. (telchar)
- `changes-requested`: a reviewer asked for corrections; goes back to `in-progress` when TELCHAR picks them up. (odin / orchestrator)
- `done`: all assigned `Reviewers` approved (REVIEW_OK in status.md). (odin)

Flow: `todo → in-progress → blocked → in-review → changes-requested → done`.
Available reviewers: `argus`, `talos` (or others added later).
