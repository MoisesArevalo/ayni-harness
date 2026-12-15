#!/usr/bin/env bash
# PreToolUse guard for the Bash tool. Usage: guard-bash.sh <profile>
#   append-only : only the status.md log line is allowed (ODIN, MIMIR)
#   verify      : log line OR non-mutating commands, plus writes under /tmp/sdd-review/ (ATHENA, ARGUS, TALOS, HEIMDALL)
#   developer   : broad Bash with a denylist of dangerous commands
# Exit 2 = block (stderr is shown to the agent). Best-effort guard, not a sandbox.
set -u
profile="${1:-append-only}"
input="$(cat)"
cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"
[ -z "$cmd" ] && exit 0

deny() { echo "BLOCKED by guard-bash ($profile): $1" >&2; exit 2; }

DATE_EXPR="\$(date '+%Y-%m-%d %H:%M')"
STATUS_RE='^echo "(.*)" >> specs/([A-Za-z0-9._-]+)/status\.md$'

# True only for: echo "<text>" >> specs/<name>/status.md
# <text> may contain the exact $(date '+%Y-%m-%d %H:%M') and nothing else that expands.
is_status_append() {
  local c="$1" msg name
  [[ "$c" =~ $STATUS_RE ]] || return 1
  msg="${BASH_REMATCH[1]}"
  name="${BASH_REMATCH[2]}"
  [[ "$name" != "." && "$name" != ".." ]] || return 1
  msg="${msg/"$DATE_EXPR"/}"
  [[ "$msg" != *'$'* && "$msg" != *'`'* && "$msg" != *'"'* && "$msg" != *'\'* ]] || return 1
  [[ "$msg" != *$'\n'* && "$msg" != *$'\r'* ]] || return 1
  return 0
}

# word-boundary match of a command name anywhere in a (possibly compound) command line
has_cmd() { [[ "$cmd" =~ (^|[\;\&\|\(\`[:space:]])$1([[:space:]]|$) ]]; }

# Redirections to files (ignoring harmless /dev/null and fd duplication)
has_redirect() {
  local c="$cmd"
  c="${c//2>&1/}"; c="${c//1>&2/}"; c="${c//>&2/}"
  c="${c//&>\/dev\/null/}"; c="${c//2>\/dev\/null/}"; c="${c//>\/dev\/null/}"
  [[ "$c" == *'>'* ]]
}

# Redirection whose target is outside the project (absolute, ~ or ../), ignoring /dev/null
redirects_outside() {
  local c="$cmd"
  c="${c//&>\/dev\/null/}"; c="${c//2>\/dev\/null/}"; c="${c//>\/dev\/null/}"
  [[ "$c" =~ \>\>?[[:space:]]*(/|~|\.\./) ]]
}

mutates() {
  has_redirect && return 0
  local w
  for w in rm cp tee; do has_cmd "$w" && return 0; done
  [[ "$cmd" =~ sed[[:space:]]+(-[a-zA-Z]*i|--in-place) ]] && return 0
  mutates_anywhere
}

# Mutations that no profile exception covers, whatever their target
mutates_anywhere() {
  local w
  for w in mv dd chmod chown ln truncate sudo su mkfs eval; do has_cmd "$w" && return 0; done
  [[ "$cmd" =~ git[[:space:]]+(add|commit|push|pull|reset|checkout|switch|clean|restore|rebase|merge|stash|rm|mv|apply|cherry-pick|am|tag|branch) ]] && return 0
  [[ "$cmd" =~ audit[[:space:]]+fix ]] && return 0
  installs_deps && return 0
  pipes_to_shell && return 0
  return 1
}

installs_deps() {
  [[ "$cmd" =~ (^|[\;\&\|\(\`[:space:]])(npm|pnpm|yarn|pip|pip3|uv|poetry|cargo|gem|apt|apt-get|brew|go|composer|bundle)[[:space:]]+(install|add|i|get|remove|uninstall|update|upgrade)([[:space:]]|$) ]]
}

pipes_to_shell() {
  [[ "$cmd" =~ (curl|wget)[^\|]*\|[[:space:]]*(sudo[[:space:]]+)?(ba|z|da)?sh([[:space:]]|$) ]]
}

# --- verify profile: writes confined to the reviewers' scratch directory ---

# Literal path under /tmp/sdd-review/: no "..", ~, variables, globs or braces, and no symlink leading out of it.
is_scratch_path() {
  local p="$1" base real
  [[ "$p" =~ ^/tmp/sdd-review/[A-Za-z0-9._/@%+,=:-]*$ && "$p" != *..* ]] || return 1
  base="$(realpath -m -- /tmp)/sdd-review"
  real="$(realpath -m -- "$p")" || return 1
  [[ "$real/" == "$base"/* ]]
}

# One simple command (its words, redirections already removed): true if everything it writes is scratch.
segment_is_safe() {
  local name="$1" t last="" n=0 in_place=0 has_script=0 skip=0
  shift
  case "$name" in
    mkdir|rm|tee)
      for t in "$@"; do
        case "$name $t" in
          "mkdir -p"|"mkdir -v"|"mkdir -pv"|"mkdir -vp"|"tee -a") continue ;;
        esac
        [[ "$name" == rm && "$t" =~ ^-[rRfv]+$ ]] && continue
        is_scratch_path "$t" || return 1
        n=$((n+1))
      done
      [ "$n" -ge 1 ]; return ;;
    cp)
      # Other options are rejected: -t moves the destination, -l and -s link back to the repo.
      for t in "$@"; do
        [[ "$t" =~ ^-[rRafpvnTLPH]+$ ]] && continue
        [[ "$t" == -* ]] && return 1
        last="$t"; n=$((n+1))
      done
      [ "$n" -ge 2 ] && is_scratch_path "$last"; return ;;
    sed)
      for t in "$@"; do [[ "$t" =~ ^-[a-zA-Z]*i || "$t" == --in-place* ]] && in_place=1; done
      if [ "$in_place" -eq 1 ]; then
        for t in "$@"; do [ "$t" = -e ] && has_script=1; done
        for t in "$@"; do
          if [ "$skip" -eq 1 ]; then skip=0; continue; fi
          [ "$t" = -e ] && { skip=1; continue; }
          [[ "$t" =~ ^-[nErsuz]+$ || "$t" =~ ^-[nErsuz]*i[A-Za-z0-9._]*$ || "$t" == --in-place ]] && continue
          [[ "$t" == -* ]] && return 1
          [ "$has_script" -eq 0 ] && { has_script=1; continue; }
          is_scratch_path "$t" || return 1
          n=$((n+1))
        done
        [ "$n" -ge 1 ]; return
      fi ;;
  esac
  # Any other command: no write command or redirection hidden in its arguments (bash -c, xargs, find -exec, do ...).
  [[ "$name" =~ (^|[/\;\&\|\(\`[:space:]])(rm|cp|tee|mkdir|sed)([[:space:]]|$) && "$name" != sed ]] && return 1
  for t in "$@"; do
    [[ "$t" == *'>'* ]] && return 1
    [[ "$t" =~ (^|[/\;\&\|\(\`[:space:]])(rm|cp|tee|mkdir|sed)([[:space:]]|$) ]] && return 1
  done
  return 0
}

# Splits $cmd into simple commands and checks every write target. Anything it cannot classify
# (command or process substitution, subshells, heredocs, unquoted backslashes...) returns 1 = block.
writes_only_scratch() {
  mutates_anywhere && return 1
  local c="$cmd" len=${#cmd} i=0 ch two word="" have=0 quoted=0 target=0 q
  local -a words=()
  end_word() {
    [ "$have" -eq 1 ] || return 0
    if [ "$target" -eq 1 ]; then
      [ "$word" = /dev/null ] || is_scratch_path "$word" || return 1
      target=0
    else
      words+=("$word")
    fi
    word=""; have=0; quoted=0
  }
  end_segment() {
    end_word || return 1
    [ "$target" -eq 0 ] || return 1
    if [ "${#words[@]}" -gt 0 ]; then segment_is_safe "${words[@]}" || return 1; fi
    words=()
  }
  while [ "$i" -lt "$len" ]; do
    ch="${c:i:1}"; two="${c:i:2}"
    case "$ch" in
      "'")
        q="${c:i+1}"
        [[ "$q" == *"'"* ]] || return 1
        q="${q%%\'*}"
        word+="$q"; have=1; quoted=1; i=$((i+${#q}+2)); continue ;;
      '"')
        have=1; quoted=1; i=$((i+1))
        while :; do
          [ "$i" -lt "$len" ] || return 1
          ch="${c:i:1}"
          case "$ch" in
            '"') break ;;
            '`') return 1 ;;
            '$') [ "${c:i+1:1}" = '(' ] && return 1; word+="$ch" ;;
            \\) word+="${c:i:2}"; i=$((i+1)) ;;
            *) word+="$ch" ;;
          esac
          i=$((i+1))
        done ;;
      '`'|'('|')'|\\) return 1 ;;
      '$')
        case "${c:i+1:1}" in '('|"'"|'"') return 1 ;; esac
        word+="$ch"; have=1 ;;
      ' '|$'\t') end_word || return 1 ;;
      $'\n'|';'|'|') end_segment || return 1; [ "$two" = '|&' ] && i=$((i+1)) ;;
      '<')
        case "$two" in '<<'|'<('|'<>'|'<&') return 1 ;; esac
        end_word || return 1 ;;
      '&'|'>')
        if [ "$ch" = '&' ]; then
          if [ "$two" != '&>' ]; then end_segment || return 1; i=$((i+1)); continue; fi
          end_word || return 1
          i=$((i+1))
        elif [ "$have" -eq 1 ] && [ "$quoted" -eq 0 ] && [[ "$word" =~ ^[0-9]+$ ]] && [ "$target" -eq 0 ]; then
          word=""; have=0   # file-descriptor number of the redirection, as in 2>
        else
          end_word || return 1
        fi
        [ "$target" -eq 0 ] || return 1
        # i is at the '>'
        if [[ "${c:i}" =~ ^\>\&([0-9]+|-)([[:space:]\;\|\&]|$) ]]; then
          i=$((i+2+${#BASH_REMATCH[1]})); continue
        fi
        case "${c:i+1:1}" in '>'|'|'|'&') i=$((i+1)) ;; '(') return 1 ;; esac
        target=1 ;;
      *) word+="$ch"; have=1 ;;
    esac
    i=$((i+1))
  done
  end_segment
}

case "$profile" in
  append-only)
    is_status_append "$cmd" && exit 0
    deny "only this is allowed: echo \"\$(date '+%Y-%m-%d %H:%M') | <agent> | <T-xx> | <EVENT> | <notes>\" >> specs/<name>/status.md (no quotes, backticks, \$ or backslashes in the notes)."
    ;;
  verify)
    is_status_append "$cmd" && exit 0
    if [[ "$cmd" == *status.md* ]]; then
      deny "status.md can only be appended with the exact echo ... >> specs/<name>/status.md form."
    fi
    if mutates || has_cmd mkdir; then
      writes_only_scratch || deny "this role is read/verify only: no installs, git mutations or destructive commands, and no file writes or redirections except to literal paths under /tmp/sdd-review/ (with >, mkdir, cp, sed -i, tee or rm). Run tests/lint/build/audits, or log with the status.md echo form."
    fi
    exit 0
    ;;
  developer)
    is_status_append "$cmd" && exit 0
    if [[ "$cmd" == *status.md* ]]; then
      deny "status.md can only be appended with the exact echo ... >> specs/<name>/status.md form."
    fi
    [[ "$cmd" =~ (^|[\;\&\|\(\`[:space:]])rm[[:space:]]+(-[a-zA-Z]*[rRf]|--recursive|--force) ]] && deny "recursive/forced rm is not allowed."
    has_cmd sudo && deny "sudo is not allowed."
    has_cmd su && deny "su is not allowed."
    [[ "$cmd" =~ git[[:space:]]+push ]] && deny "git push is not allowed; the user pushes."
    [[ "$cmd" =~ git[[:space:]]+(reset[[:space:]]+--hard|clean|filter-branch|rebase|branch[[:space:]]+-D) ]] && deny "destructive git operation is not allowed."
    [[ "$cmd" == *--no-verify* ]] && deny "--no-verify is not allowed."
    [[ "$cmd" =~ --force ]] && deny "--force flags are not allowed."
    pipes_to_shell && deny "piping downloads to a shell is not allowed."
    redirects_outside && deny "redirecting output outside the project is not allowed."
    installs_deps && deny "installing/updating dependencies requires asking ODIN first (return QUESTION)."
    if [[ "$cmd" =~ (specs/[^[:space:]]*(spec|plan|tasks)\.md|docs/|AGENTS\.md|\.claude/) ]] && mutates; then
      deny "TELCHAR cannot modify spec.md, plan.md, tasks.md, docs/, AGENTS.md or .claude/ through Bash. Change a task's Status line with the Edit tool; ask ODIN for anything else."
    fi
    exit 0
    ;;
  *)
    deny "unknown guard profile '$profile'."
    ;;
esac
