#!/usr/bin/env bash
# PreToolUse guard for Write/Edit tools. Usage: guard-write.sh <profile>
#   leader    : may only write under specs/
#   developer : code + the Status line of specs/*/tasks.md (no spec.md, plan.md, docs/, AGENTS.md, .claude/)
# In every profile status.md is log-only: it can only be appended via the echo form (see guard-bash.sh).
# Exit 2 = block (stderr is shown to the agent). Best-effort guard, not a sandbox.
set -u
profile="${1:-developer}"
input="$(cat)"
fp="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")"
[ -z "$fp" ] && exit 0

deny() { echo "BLOCKED by guard-write ($profile): $1" >&2; exit 2; }

root="${CLAUDE_PROJECT_DIR:-$PWD}"
root="$(realpath -m -- "$root")"
abs="$(realpath -m -- "$fp")"
case "$abs" in
  "$root"/*) rel="${abs#"$root"/}" ;;
  *) deny "path '$fp' is outside the project." ;;
esac

[[ "$rel" =~ ^specs/[^/]+/status\.md$ ]] && deny "status.md is log-only. Append with: echo \"\$(date '+%Y-%m-%d %H:%M') | <agent> | <T-xx> | <EVENT> | <notes>\" >> specs/<name>/status.md"

# True only for an Edit/MultiEdit whose old and new text have the same lines except for
# "- Status: <value>" lines, and whose new value is one TELCHAR may set.
status_only_edit() {
  jq -e '
    def ok(o; n):
      (o | split("\n")) as $a | (n | split("\n")) as $b
      | ($a | length) == ($b | length)
        and ([range(0; $a | length) | select($a[.] != $b[.])] as $d
             | ($d | length) >= 1
               and all($d[]; ($a[.] | test("^\\s*- Status: [a-z-]+\\s*$"))
                         and ($b[.] | test("^\\s*- Status: (in-progress|blocked|in-review)\\s*$"))));
    .tool_input as $t
    | ($t.replace_all // false) != true
      and (if ($t.edits | type) == "array" then
             ($t.edits | length) > 0
             and all($t.edits[]; (.replace_all // false) != true and ok(.old_string // ""; .new_string // ""))
           elif ($t.old_string | type) == "string" and ($t.new_string | type) == "string" then
             ok($t.old_string; $t.new_string)
           else false end)
  ' <<<"$input" >/dev/null 2>&1
}

case "$profile" in
  leader)
    [[ "$rel" == specs/* ]] || deny "ODIN can only write under specs/ (tried '$rel')."
    ;;
  developer)
    if [[ "$rel" =~ ^specs/[^/]+/tasks\.md$ ]]; then
      status_only_edit || deny "in tasks.md TELCHAR may only change a task's '- Status:' line, to in-progress, blocked or in-review. Use Edit (no Write, no replace_all); every other line of old_string must stay identical in new_string. Ask ODIN for any other change."
      exit 0
    fi
    [[ "$rel" == specs/* ]] && deny "TELCHAR may only edit specs/<name>/tasks.md (Status field). Ask ODIN to change '$rel'."
    [[ "$rel" == docs/* || "$rel" == AGENTS.md || "$rel" == .claude/* ]] && deny "TELCHAR cannot modify '$rel'. Ask ODIN."
    ;;
  *)
    deny "unknown guard profile '$profile'."
    ;;
esac
exit 0
