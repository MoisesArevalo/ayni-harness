
## Plan <spec_name> 


### Description
<!-- Technical approach aligned with docs/ARCHITECTURE.md: affected components, decisions and their reason. -->

### Entry points and auth
<!-- One row per entry point the plan creates or changes. Every row must comply with spec.md#Auth decision;
     an entry point not covered there is an open question for the user (ESCALATE), not a decision for ODIN.
     Every task that creates or changes an entry point lists talos. -->
| Entry point | Auth decision it follows | How the implementation complies | Task |
|---|---|---|---|

### Risks
<!-- Risks, assumptions and external dependencies. -->


## Approvers
<!-- Executable only with all three boxes ticked. Replace <timestamp> when ticking.
     mimir: its approval is recorded as APPROVED in status.md; ODIN ticks its box citing that entry.
       In lite mode MIMIR does not run: ODIN writes `[x]  mimir - skipped (lite) <timestamp>`.
     user: only after the user's explicit approval.
     If spec, plan or tasks change afterwards, all boxes are unticked. -->
- [ ]  mimir - <timestamp>
- [ ]  odin - <timestamp>
- [ ]  user - <timestamp>
