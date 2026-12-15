
## Plan <spec_name> 


### Description
<!-- Technical approach aligned with docs/ARCHITECTURE.md: affected components, decisions and their reason. -->

### Entry points and auth
<!-- One row per entry point the plan creates or changes (HTTP/RPC/GraphQL route, WebSocket endpoint, listener and its
     bind address, docs/OpenAPI endpoint, webhook, queue or event consumer, CLI option that opens a listener).
     Second column: the quoted line of the Auth policy in AGENTS.md, or the user's decision in spec.md#Auth decision.
     An entry point covered by neither is an open question for the user, not a decision for ODIN.
     With no entry points, write "Entry points: none" in place of the rows.
     The user's approval of the plan covers this table.
     Every task that creates or changes an entry point lists talos. -->
| Entry point | Policy line or user decision it follows | How the implementation complies | Task |
|---|---|---|---|

### Risks
<!-- Risks, assumptions and external dependencies. -->


## Approvers
<!-- Executable only with all three boxes ticked. Replace <timestamp> when ticking.
     mimir: its approval is recorded as APPROVED in status.md; ODIN ticks its box citing that entry.
       In lite mode MIMIR does not run: ODIN writes `[x]  mimir - skipped (lite) <timestamp>`.
     user: only after the user's explicit approval.
     If spec, plan or tasks change materially afterwards, all boxes are unticked. Recording an auth decision
     (its entry in the spec and its row above) is not a material change by itself. -->
- [ ]  mimir - <timestamp>
- [ ]  odin - <timestamp>
- [ ]  user - <timestamp>
