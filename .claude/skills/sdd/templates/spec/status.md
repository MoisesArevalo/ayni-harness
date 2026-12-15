## History
<!-- Append-only log. Not edited: each agent appends its line with
     echo "$(date '+%Y-%m-%d %H:%M') | agent | T-xx | EVENT | notes" >> specs/{name}/status.md
     Format: YYYY-MM-DD HH:MM | agent | T-xx (or -) | EVENT | notes
     An agent's RESULT status is the event of the last line it appended in that run.
     Verdict lines of argus and talos start their notes with: head=<sha> obs=<none|low|medium|high> auth=<none|open>
     (talos adds base=<sha> first when it reviews the whole feature, with task -).
     Events: FLOW_STARTED, VERIFIED, VERIFY_FAILED, SPEC_DRAFTED, PLAN_DRAFTED, ARCH_REQUESTED, ARCH_PROPOSED, ARCH_BLOCKED,
             ARCH_ACCEPTED, ARCH_DISCARDED, CLARIFICATION_REQUESTED, APPROVED, PLAN_RESET, ANSWERED,
             TASK_STARTED, QUESTION, BLOCKED, READY_FOR_REVIEW, REVIEW_OK, CHANGES_REQUESTED, ESCALATED, DONE, TASK_REOPENED,
             INTEGRATION_CHANGES_REQUESTED, READY_FOR_PR, LITE_MODE
     Legacy, only in older logs: VULNS_FOUND (read as CHANGES_REQUESTED), SPEC_REVIEWED (ignored) -->
