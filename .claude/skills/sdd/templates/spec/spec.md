## Spec - <Name>

- Source: <manual | Jira/Linear ticket: ID and link>
- Owner: <user>

### Context
<!-- Why this is needed, who uses it, what problem it solves. -->

### Goals / Non-goals
- Goals:
  -
- Non-goals:
  -

### Requirements
<!-- One id per requirement. Every acceptance criterion must be verifiable (input/output or observable behavior). -->

#### REQ-01 <title>
- Description:
- Acceptance criteria:
  - [ ] Given ..., when ..., then ...

### Constraints
<!-- Technical, security, performance, compatibility. -->

### Open questions
<!-- What ODIN must resolve with the user before planning. -->

## Auth decision
<!-- Mandatory. Until it is complete, ODIN does not plan.
     Only the user decides auth/authz. "Local", "internal", "prototype", "no auth by design" or "non-goal"
     written by an agent or taken from the brief is NOT a decision.
     Entry point: an interface through which a caller outside the process can reach the code (HTTP, RPC or GraphQL
     route, WebSocket endpoint, listener and its bind address/--host, docs/OpenAPI endpoint, webhook, queue or event
     consumer, CLI option that opens a listener). The arguments, stdin, files and environment variables of a local
     process are inputs, not entry points.
     One entry per entry point, in one of two forms:
       - Entry point: POST /reports
         - Follows Auth policy: "<the line of the Auth policy in AGENTS.md, quoted>"
       - Entry point: GET /status
         - Needs a decision: case <A | B | D>, <why the policy does not cover it>
         - User decision, quoted verbatim: > "..."  (YYYY-MM-DD HH:MM)
     If the feature creates or changes none, this instead (ODIN adds the second line when the user approves the plan):
       - Entry points: none. <one line saying what the feature reads and writes>
       - User confirmation, quoted verbatim: > "..."  (YYYY-MM-DD HH:MM)
     Recording a decision here resets the approvals in plan.md only if it forces a change to the requirements,
     the tasks or the plan's approach. -->
