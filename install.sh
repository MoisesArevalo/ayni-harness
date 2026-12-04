#!/usr/bin/env bash
# Installer for the Ayni SDD harness (Claude Code subagents + hooks + /sdd skill).
#
#   curl -fsSL https://raw.githubusercontent.com/MoisesArevalo/ayni-harness/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/MoisesArevalo/ayni-harness/main/install.sh | bash -s -- --version v0.1.0
#
# Installs into <project>/.claude/ only the files owned by the harness (agents, hooks, skills/sdd).
# Project files (AGENTS.md, docs/ARCHITECTURE.md) are created only if missing; specs/ is never touched.
# Running it again updates the harness. See --help.
#
# The whole script is inside main(), called on the last line, so a truncated download runs nothing.

set -euo pipefail

REPO="${SDD_HARNESS_REPO:-MoisesArevalo/ayni-harness}"
MANIFEST_NAME=".sdd-harness"
TMP_DIR=""
ENGINE_PATHS=(".claude/agents" ".claude/hooks" ".claude/skills/sdd")
HARNESS_AGENTS=(leader spec-reviewer developer reviewer security-reviewer)

c_red=""; c_yel=""; c_grn=""; c_dim=""; c_off=""
if [ -t 1 ]; then c_red=$'\e[31m'; c_yel=$'\e[33m'; c_grn=$'\e[32m'; c_dim=$'\e[2m'; c_off=$'\e[0m'; fi
info() { printf '%s\n' "$*"; }
ok()   { printf '%s✔%s %s\n' "$c_grn" "$c_off" "$*"; }
warn() { printf '%s!%s %s\n' "$c_yel" "$c_off" "$*" >&2; }
die()  { printf '%s✘ %s%s\n' "$c_red" "$*" "$c_off" >&2; exit 1; }

usage() {
  cat <<USAGE
Usage: install.sh [options]

Options:
  --version <ref>   Tag, branch or commit to install (default: \$SDD_HARNESS_VERSION or "main").
  --dir <path>      Project to install into (default: git root of the current dir, else the current dir).
  --source <path>   Install from a local copy of the harness instead of downloading it.
  --sha256 <hex>    Verify the downloaded tarball against this SHA-256 before extracting.
  --no-init         Do not create AGENTS.md / docs/ARCHITECTURE.md (run /sdd init later).
  --force           Overwrite .claude/ files with the same name that were not installed by the harness.
  --dry-run         Show what would change without writing anything.
  --uninstall       Remove the files installed by the harness (leaves AGENTS.md, docs/ and specs/).
  -h, --help        Show this help.

Environment:
  SDD_HARNESS_VERSION  Default for --version.
  SDD_HARNESS_REPO     owner/repo to download from (default: $REPO).
  GITHUB_TOKEN         Used to download from a private repository.
USAGE
}

need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required. $2"; }

# --- download ---------------------------------------------------------------
fetch() { # url dest [auth]
  local url="$1" dest="$2"
  if command -v curl >/dev/null 2>&1; then
    if [ -n "${GITHUB_TOKEN:-}" ]; then
      curl -fsSL --retry 2 -H "Authorization: Bearer $GITHUB_TOKEN" -o "$dest" "$url"
    else
      curl -fsSL --retry 2 -o "$dest" "$url"
    fi
  elif command -v wget >/dev/null 2>&1; then
    if [ -n "${GITHUB_TOKEN:-}" ]; then
      wget -q --header="Authorization: Bearer $GITHUB_TOKEN" -O "$dest" "$url"
    else
      wget -q -O "$dest" "$url"
    fi
  else
    die "curl or wget is required to download the harness."
  fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}'
  else die "sha256sum or shasum is required for --sha256."; fi
}

download_source() { # ref sha tmp -> prints source dir
  local ref="$1" sha="$2" tmp="$3" url tarball="$3/harness.tar.gz"
  [[ "$ref" =~ ^[A-Za-z0-9._/-]+$ ]] || die "invalid --version '$ref'."
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    url="https://api.github.com/repos/$REPO/tarball/$ref"
  else
    url="https://github.com/$REPO/archive/$ref.tar.gz"
  fi
  info "${c_dim}Downloading $REPO@$ref ...${c_off}" >&2
  fetch "$url" "$tarball" || die "could not download $url (wrong version, private repo without GITHUB_TOKEN, or no network)."
  if [ -n "$sha" ]; then
    local got; got="$(sha256_of "$tarball")"
    [ "$got" = "$sha" ] || die "SHA-256 mismatch: expected $sha, got $got."
    ok "SHA-256 verified" >&2
  fi
  mkdir -p "$tmp/src"
  tar -xzf "$tarball" -C "$tmp/src" --strip-components=1 --no-same-owner
  printf '%s\n' "$tmp/src"
}

# --- helpers ----------------------------------------------------------------
engine_files() { # src -> relative paths of every file the harness owns
  local src="$1" p
  for p in "${ENGINE_PATHS[@]}"; do
    [ -d "$src/$p" ] || continue
    (cd "$src" && find "$p" -type f ! -name '.DS_Store' | LC_ALL=C sort)
  done
}

manifest_files() { # manifest -> installed relative paths
  [ -f "$1" ] && grep -v '^#' "$1" | sed '/^$/d' || true
}

run() { if [ "$DRY_RUN" = 1 ]; then info "  ${c_dim}would: $*${c_off}"; else "$@"; fi; }

# --- actions ----------------------------------------------------------------
do_uninstall() {
  local manifest="$TARGET/.claude/$MANIFEST_NAME" f n=0
  [ -f "$manifest" ] || die "no harness installation found in $TARGET (missing .claude/$MANIFEST_NAME)."
  while IFS= read -r f; do
    case "$f" in .claude/*) ;; *) continue ;; esac
    [[ "$f" == *..* ]] && continue
    if [ -f "$TARGET/$f" ]; then run rm -f -- "$TARGET/$f"; n=$((n+1)); fi
  done < <(manifest_files "$manifest")
  run rm -f -- "$manifest"
  if [ "$DRY_RUN" = 0 ]; then
    find "$TARGET/.claude/skills/sdd" "$TARGET/.claude/hooks" "$TARGET/.claude/agents" -type d -empty -delete 2>/dev/null || true
    rmdir "$TARGET/.claude/skills" "$TARGET/.claude" 2>/dev/null || true
  fi
  ok "Removed $n harness files. AGENTS.md, docs/ and specs/ were left untouched."
}

do_install() {
  local src="$1" version="$2" manifest="$TARGET/.claude/$MANIFEST_NAME"
  local files=() old=() f a conflicts=() added=0 updated=0 same=0 removed=0

  [ -f "$src/.claude/skills/sdd/SKILL.md" ] || die "$src does not look like the SDD harness (no .claude/skills/sdd/SKILL.md)."
  mapfile -t files < <(engine_files "$src")
  [ "${#files[@]}" -gt 0 ] || die "no harness files found in $src."
  mapfile -t old < <(manifest_files "$manifest")

  # Files with the harness's names that the harness did not install: refuse unless --force.
  if [ ! -f "$manifest" ]; then
    for f in "${files[@]}"; do
      if [ -e "$TARGET/$f" ] && ! cmp -s "$src/$f" "$TARGET/$f"; then conflicts+=("$f"); fi
    done
    if [ "${#conflicts[@]}" -gt 0 ] && [ "$FORCE" = 0 ]; then
      warn "These files already exist in $TARGET and were not installed by the harness:"
      printf '    %s\n' "${conflicts[@]}" >&2
      die "re-run with --force to overwrite them (back them up first)."
    fi
  fi

  if [ -f "$manifest" ]; then
    info "Updating the SDD harness in $TARGET ($(sed -n 's/^# version: //p' "$manifest") -> $version)"
  else
    info "Installing the SDD harness ($version) into $TARGET"
  fi

  for f in "${files[@]}"; do
    if [ -e "$TARGET/$f" ]; then
      if cmp -s "$src/$f" "$TARGET/$f"; then same=$((same+1)); continue; fi
      updated=$((updated+1)); info "  ~ $f"
    else
      added=$((added+1)); info "  + $f"
    fi
    run mkdir -p "$(dirname "$TARGET/$f")"
    run cp "$src/$f" "$TARGET/$f"
  done

  # Files from a previous version that no longer exist in this one.
  for a in "${old[@]}"; do
    case "$a" in .claude/*) ;; *) continue ;; esac
    [[ "$a" == *..* ]] && continue
    if ! printf '%s\n' "${files[@]}" | grep -qxF -- "$a" && [ -f "$TARGET/$a" ]; then
      removed=$((removed+1)); info "  - $a"; run rm -f -- "$TARGET/$a"
    fi
  done

  run find "$TARGET/.claude/hooks" -type f -name '*.sh' -exec chmod +x {} +

  if [ "$DRY_RUN" = 0 ]; then
    { echo "# Installed by the SDD harness installer. Do not edit; used for updates and --uninstall."
      echo "# repo: $REPO"
      echo "# version: $version"
      echo "# date: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
      printf '%s\n' "${files[@]}"; } > "$manifest"
  fi
  ok "Harness files: $added added, $updated updated, $removed removed, $same unchanged."

  # Project files: only if missing (same rule as /sdd init).
  local tpl="$src/.claude/skills/sdd/templates/project"
  if [ "$NO_INIT" = 0 ] && [ ! -f "$tpl/AGENTS.md" ]; then
    warn "this harness version has no project templates; AGENTS.md and docs/ARCHITECTURE.md were not created."
  elif [ "$NO_INIT" = 0 ]; then
    if [ -e "$TARGET/AGENTS.md" ]; then
      info "  = AGENTS.md exists, left untouched"
      grep -q 'SDD flow' "$TARGET/AGENTS.md" || warn "AGENTS.md has no SDD flow section; run /sdd init to append it."
    else
      info "  + AGENTS.md"; run cp "$tpl/AGENTS.md" "$TARGET/AGENTS.md"
    fi
    if [ -e "$TARGET/docs/ARCHITECTURE.md" ]; then
      info "  = docs/ARCHITECTURE.md exists, left untouched"
    else
      info "  + docs/ARCHITECTURE.md"; run mkdir -p "$TARGET/docs"; run cp "$tpl/ARCHITECTURE.md" "$TARGET/docs/ARCHITECTURE.md"
    fi
  fi

  # Smoke-test the guards in the target.
  if [ "$DRY_RUN" = 0 ] && [ -f "$TARGET/.claude/hooks/tests/test-guards.sh" ]; then
    local out
    if out="$(bash "$TARGET/.claude/hooks/tests/test-guards.sh" 2>&1)"; then
      ok "Hook tests: $(printf '%s\n' "$out" | tail -1)"
    else
      printf '%s\n' "$out" | tail -15 >&2
      warn "Hook tests failed: the guards may not protect this machine. Check the requirements above."
    fi
  fi
}

main() {
  local version="${SDD_HARNESS_VERSION:-main}" dir="" source="" sha="" uninstall=0
  DRY_RUN=0; FORCE=0; NO_INIT=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) version="${2:?--version needs a value}"; shift 2 ;;
      --dir)     dir="${2:?--dir needs a value}"; shift 2 ;;
      --source)  source="${2:?--source needs a value}"; shift 2 ;;
      --sha256)  sha="$(printf '%s' "${2:?--sha256 needs a value}" | tr 'A-F' 'a-f')"; shift 2 ;;
      --no-init) NO_INIT=1; shift ;;
      --force)   FORCE=1; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --uninstall) uninstall=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; die "unknown option '$1'." ;;
    esac
  done

  if [ -z "$dir" ]; then
    dir="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  fi
  [ -d "$dir" ] || die "directory not found: $dir"
  TARGET="$(cd "$dir" && pwd -P)"
  [ "$TARGET" != "/" ] && [ "$TARGET" != "$HOME" ] || die "refusing to install into $TARGET; pass --dir <project>."
  git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1 || warn "$TARGET is not a git repository."

  if [ "$uninstall" = 1 ]; then do_uninstall; return; fi

  # Requirements of the hooks. Without jq the guards fail OPEN (they allow everything), so it is mandatory.
  need jq "The hooks depend on it; without it they allow every command. Install it (apt install jq / brew install jq)."
  need tar ""
  realpath -m / >/dev/null 2>&1 || die "'realpath -m' (GNU coreutils) is required by guard-write.sh. On macOS: brew install coreutils."

  local src label
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf -- "${TMP_DIR:-/nonexistent}"' EXIT
  if [ -n "$source" ]; then
    [ -d "$source" ] || die "--source not found: $source"
    src="$(cd "$source" && pwd -P)"
    label="local:$src"
    [ "$src" != "$TARGET" ] || die "--source and the target are the same directory."
  else
    src="$(download_source "$version" "$sha" "$TMP_DIR")"
    label="$version"
  fi

  do_install "$src" "$label"

  [ "$DRY_RUN" = 1 ] && { info "Dry run: nothing was written."; return; }
  cat <<NEXT

Next steps (in Claude Code, from $TARGET):
  1. /sdd init           check requirements and list the TODOs to fill in
  2. Complete AGENTS.md and docs/ARCHITECTURE.md
  3. /sdd <feature>      start a feature (creates specs/<feature>/)
Commit .claude/ (including .claude/$MANIFEST_NAME) so the whole team uses the same harness.
NEXT
}

main "$@"
