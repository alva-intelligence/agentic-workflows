#!/usr/bin/env bash
# update-check.sh — Auto-update agentic-workflows instructions
# Usage: bash .agentic-workflows/scripts/update-check.sh [--bootstrap]
#
# Runs at session start to check for updates to the agentic-workflows
# instruction set. Downloads only changed files by SHA-256 comparison.

set -euo pipefail

# ── Color output ─────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

info()    { printf "${BLUE}[info]${RESET}  %s\n" "$*"; }
ok()      { printf "${GREEN}[ok]${RESET}    %s\n" "$*"; }
warn()    { printf "${YELLOW}[warn]${RESET}  %s\n" "$*"; }
err()     { printf "${RED}[err]${RESET}   %s\n" "$*"; }
header()  { printf "\n${BOLD}${CYAN}── %s ──${RESET}\n" "$*"; }

# ── Constants ────────────────────────────────────────────────────────────────
CURL_TIMEOUT=5
BOOTSTRAP=false
CHECK_ONLY=false
BRANCH_OVERRIDE=""

# ── Parse flags ──────────────────────────────────────────────────────────────
for arg in "$@"; do
  case "$arg" in
    --bootstrap) BOOTSTRAP=true ;;
    --check-only) CHECK_ONLY=true ;;
    --branch=*) BRANCH_OVERRIDE="${arg#--branch=}" ;;
    --help|-h)
      echo "Usage: bash update-check.sh [--bootstrap] [--check-only] [--branch=<branch>]"
      echo "  --check-only       Silent. Fetch remote VERSION only, write .agentic-workflows/.update-status"
      echo "  --bootstrap        First-time setup: download all files"
      echo "  --branch=<branch>  Use a specific branch (default: main, or AW_BRANCH env var)"
      exit 0
      ;;
    *)
      err "Unknown argument: $arg"
      exit 1
      ;;
  esac
done

# ── Resolve branch ──────────────────────────────────────────────────────────
# Priority: --branch flag > AW_BRANCH env var > persisted .branch file > "main"
if [[ -n "$BRANCH_OVERRIDE" ]]; then
  BRANCH="$BRANCH_OVERRIDE"
elif [[ -n "${AW_BRANCH:-}" ]]; then
  BRANCH="$AW_BRANCH"
else
  BRANCH="main"
fi
REPO_URL_BASE="https://raw.githubusercontent.com/alva-intelligence/agentic-workflows/$BRANCH"

# ── Find workspace root ─────────────────────────────────────────────────────
# The workspace root is a plain folder (not a git repo) holding the service
# repos (web/, api/, ...). Walk up from the current directory to the first
# folder with a workspace marker (AGENTS.md, .workflow-state.json,
# .agentic-workflows) that is not a git checkout. A service repo carries its
# own AGENTS.md (frnd-web even commits a .workflow-state.json), and treating
# it as the root overwrote that AGENTS.md with the generated one. Once a
# service repo was passed, only an installed workspace (.agentic-workflows/)
# counts: a hand-written AGENTS.md higher up is someone's own file.
# A workspace kept in git (a mono-repo, or a root someone ran `git init` in)
# is still the root when it is installed (.agentic-workflows/) and no
# workspace sits above it; only a first bootstrap inside a repo is refused.
# AW_WORKSPACE_ROOT names the root explicitly.
find_workspace_root() {
  if [[ -n "${AW_WORKSPACE_ROOT:-}" ]]; then
    if (cd "$AW_WORKSPACE_ROOT" 2>/dev/null && pwd); then
      return 0
    fi
    err "AW_WORKSPACE_ROOT=$AW_WORKSPACE_ROOT is not a directory." >&2
    return 1
  fi
  local dir="$PWD" skipped="" installed_repo=""
  while [[ "$dir" != "/" ]]; do
    if [[ -e "$dir/.git" ]] || [[ -e "$dir/.jj" ]]; then
      # A repo (or a leftover jj workspace) that looks like a root is a
      # service repo: keep walking.
      if { [[ -f "$dir/AGENTS.md" ]] || [[ -f "$dir/.workflow-state.json" ]] || [[ -d "$dir/.agentic-workflows" ]]; }; then
        skipped="${skipped:-$dir}"
      fi
      # The highest installed repo: the root if no workspace is found above.
      [[ -d "$dir/.agentic-workflows" ]] && installed_repo="$dir"
    elif [[ -d "$dir/.agentic-workflows" ]] || { [[ -z "$skipped" ]] && { [[ -f "$dir/AGENTS.md" ]] || [[ -f "$dir/.workflow-state.json" ]] || [[ -d "$dir/.agentic-workflows" ]]; }; }; then
      echo "$dir"
      return 0
    fi
    dir="$(dirname "$dir")"
  done
  if [[ -n "$installed_repo" ]]; then
    echo "$installed_repo"
    return 0
  fi
  if [[ -n "$skipped" ]]; then
    # Never install into a service repo, nor into a folder above it that is
    # not a workspace.
    err "$skipped is a git repository, not the workspace root (it has its own AGENTS.md)." >&2
    err "Run from the workspace root: the plain folder that holds web/, api/, ..." >&2
    err "No workspace yet? Bootstrap in a new empty folder and clone the repos into it." >&2
    err "A workspace kept in git: set AW_WORKSPACE_ROOT to its path." >&2
    return 1
  fi
  # Nothing found: the current directory (bootstrap scenario).
  echo "$PWD"
  return 0
}

WORKSPACE_ROOT="$(find_workspace_root)" || exit 1
[[ -n "$WORKSPACE_ROOT" ]] || exit 1
CACHE_DIR="$WORKSPACE_ROOT/.agentic-workflows"
VERSION_FILE="$CACHE_DIR/.version"
BRANCH_FILE="$CACHE_DIR/.branch"
SCRIPTS_DIR="$CACHE_DIR/scripts"

# Read persisted branch if no override was given
if [[ -z "$BRANCH_OVERRIDE" ]] && [[ -z "${AW_BRANCH:-}" ]] && [[ -f "$BRANCH_FILE" ]]; then
  BRANCH=$(cat "$BRANCH_FILE" | tr -d '[:space:]')
  REPO_URL_BASE="https://raw.githubusercontent.com/alva-intelligence/agentic-workflows/$BRANCH"
fi

STATUS_FILE="$CACHE_DIR/.update-status"

write_status() { # $1 = remote version. line1 text, line2 epoch (read by session-gate.sh without forks)
  local local_v="" tmp="$STATUS_FILE.$$" msg
  [[ -f "$VERSION_FILE" ]] && local_v=$(tr -d '[:space:]' < "$VERSION_FILE")
  if [[ -n "$local_v" && "$local_v" == "$1" ]]; then msg="current v$1"
  else msg="update available: v${local_v:-none} → v$1"; fi
  printf '%s\n%s\n' "$msg" "$(date +%s)" > "$tmp"
  mv "$tmp" "$STATUS_FILE"
}

if [[ "$CHECK_ONLY" == true ]]; then
  mkdir -p "$CACHE_DIR"
  rv=$(curl -fsSL --connect-timeout 2 --max-time 2 "$REPO_URL_BASE/VERSION" 2>/dev/null | tr -d '[:space:]') || rv=""
  if [[ "$rv" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then write_status "$rv"
  else printf 'unknown (offline)\n%s\n' "$(date +%s)" > "$STATUS_FILE"; fi
  exit 0
fi

header "agentic-workflows update check"
info "Workspace: $WORKSPACE_ROOT"
info "Cache dir: $CACHE_DIR"
info "Branch: $BRANCH"

# ── Ensure cache directory exists ────────────────────────────────────────────
mkdir -p "$CACHE_DIR"

compute_sha256() {
  local file="$1"
  if [[ -f "$file" ]]; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    echo ""
  fi
}

CATALOG_FILE="$CACHE_DIR/workflow/model-catalog.json"
CATALOG_MARKER="$CACHE_DIR/.model-catalog-reviewed"

catalog_review_notice() {
  [[ -f "$CATALOG_FILE" ]] || return 0
  local digest reviewed=""
  digest=$(compute_sha256 "$CATALOG_FILE" 2>/dev/null) || return 0
  [[ -n "$digest" ]] || return 0
  if [[ -f "$CATALOG_MARKER" ]]; then
    reviewed=$(tr -d '[:space:]' < "$CATALOG_MARKER" 2>/dev/null || true)
  fi
  [[ "$reviewed" != "$digest" ]] || return 0
  header "Model catalog review pending (advisory)"
  info "Catalog: ${CATALOG_FILE#"$WORKSPACE_ROOT"/}"
  info "Digest: $digest"
  info "Review recommendations and available models/effort per AGENTS.md; preserve user choices."
  info "Only after that content is reviewed, record its digest in ${CATALOG_MARKER#"$WORKSPACE_ROOT"/}."
}

# ── Fetch remote manifest ───────────────────────────────────────────────────
fetch_remote() {
  local url="$1"
  local output
  if output=$(curl -fsSL --connect-timeout "$CURL_TIMEOUT" --max-time "$CURL_TIMEOUT" "$url" 2>/dev/null); then
    echo "$output"
    return 0
  else
    return 1
  fi
}

header "Checking for updates"

if [[ "$BOOTSTRAP" == false && -f "$VERSION_FILE" ]]; then
  quick=$(curl -fsSL --connect-timeout 2 --max-time 2 "$REPO_URL_BASE/VERSION" 2>/dev/null | tr -d '[:space:]') || quick=""
  if [[ -n "$quick" && "$quick" == "$(tr -d '[:space:]' < "$VERSION_FILE")" ]]; then
    write_status "$quick"
    [[ -f "$SCRIPTS_DIR/install-hooks.sh" ]] && AW_WORKSPACE_ROOT="$WORKSPACE_ROOT" bash "$SCRIPTS_DIR/install-hooks.sh" >/dev/null 2>&1
    ok "Already up-to-date (v$quick)."
    catalog_review_notice
    exit 0
  fi
fi

REMOTE_MANIFEST=""
if ! REMOTE_MANIFEST=$(fetch_remote "$REPO_URL_BASE/manifest.json"); then
  warn "Could not reach remote (offline or timeout). Skipping update check."
  if [[ "$BOOTSTRAP" == true ]] && [[ ! -f "$VERSION_FILE" ]]; then
    err "Bootstrap requested but cannot reach remote. Please check your network."
    exit 1
  fi
  ok "Using cached version."
  catalog_review_notice
  exit 0
fi

# ── Parse remote version ────────────────────────────────────────────────────
# Extract version from JSON without jq (portable)
extract_json_string() {
  local json="$1"
  local key="$2"
  echo "$json" | grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -1 | sed 's/.*"'"$key"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/'
}

REMOTE_VERSION=$(extract_json_string "$REMOTE_MANIFEST" "version")

if [[ -z "$REMOTE_VERSION" ]]; then
  err "Could not parse remote version from manifest."
  exit 1
fi

info "Remote version: $REMOTE_VERSION"
write_status "$REMOTE_VERSION"

# ── Read local version ───────────────────────────────────────────────────────
LOCAL_VERSION=""
if [[ -f "$VERSION_FILE" ]]; then
  LOCAL_VERSION=$(cat "$VERSION_FILE" | tr -d '[:space:]')
  info "Local version:  $LOCAL_VERSION"
else
  info "Local version:  (none — first run)"
fi

# ── Compare versions ────────────────────────────────────────────────────────
if [[ "$LOCAL_VERSION" == "$REMOTE_VERSION" ]] && [[ "$BOOTSTRAP" == false ]]; then
  ok "Already up-to-date (v$LOCAL_VERSION)."
  catalog_review_notice
  exit 0
fi

if [[ "$BOOTSTRAP" == true ]]; then
  header "Bootstrap: downloading all files"
elif [[ -z "$LOCAL_VERSION" ]]; then
  header "First run: downloading all files"
else
  header "Update available: v$LOCAL_VERSION → v$REMOTE_VERSION"
fi

# ── Build file list from remote manifest ─────────────────────────────────────
# Extract file entries: repo_path, sha256, install_to
# We parse the manifest line-by-line for portability (no jq dependency)

declare -a FILE_REPO_PATHS=()
declare -a FILE_SHA256S=()
declare -a FILE_INSTALL_TOS=()

current_repo_path=""
current_sha256=""
current_install_to=""

while IFS= read -r line; do
  # Match a file key like "agents/fragments/session-protocol.md": {
  if [[ "$line" =~ ^[[:space:]]*\"([^\"]+)\"[[:space:]]*:[[:space:]]*\{ ]]; then
    candidate="${BASH_REMATCH[1]}"
    # Skip top-level keys (version, updated, files)
    if [[ "$candidate" != "version" ]] && [[ "$candidate" != "updated" ]] && [[ "$candidate" != "files" ]]; then
      current_repo_path="$candidate"
      current_sha256=""
      current_install_to=""
    fi
  fi

  # Match sha256
  if [[ -n "$current_repo_path" ]] && [[ "$line" =~ \"sha256\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
    current_sha256="${BASH_REMATCH[1]}"
  fi

  # Match install_to
  if [[ -n "$current_repo_path" ]] && [[ "$line" =~ \"install_to\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
    current_install_to="${BASH_REMATCH[1]}"
  fi

  # When we hit a closing brace and have all three fields, record the entry
  if [[ -n "$current_repo_path" ]] && [[ -n "$current_sha256" ]] && [[ -n "$current_install_to" ]]; then
    FILE_REPO_PATHS+=("$current_repo_path")
    FILE_SHA256S+=("$current_sha256")
    FILE_INSTALL_TOS+=("$current_install_to")
    current_repo_path=""
    current_sha256=""
    current_install_to=""
  fi
done <<< "$REMOTE_MANIFEST"

TOTAL_FILES=${#FILE_REPO_PATHS[@]}
info "Manifest contains $TOTAL_FILES files."

# ── Local manifest snapshot + prune removed files ───────────────────────────
# The local snapshot records what THIS workspace has installed. Files whose
# manifest key vanished (upstream deletion) are deleted here — otherwise dead
# agent files / skills linger forever and older workflows keep firing.
LOCAL_MANIFEST="$CACHE_DIR/manifest.json"
PRUNED_COUNT=0
NEW_KEYSET_FILE="/tmp/aw-new-keys.$$"
OLD_KEYS_FILE="/tmp/aw-old-keys.$$"
trap 'rm -f "$NEW_KEYSET_FILE" "$OLD_KEYS_FILE"' EXIT

collect_keys() { # $1 = manifest text, $2 = output keys file — prints key+install_to lines
  local manifest_text="$1" out="$2" current_repo_path="" current_install_to=""
  while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*\"([^\"]+)\"[[:space:]]*:[[:space:]]*\{ ]]; then
      local candidate="${BASH_REMATCH[1]}"
      if [[ "$candidate" != "version" ]] && [[ "$candidate" != "updated" ]] && [[ "$candidate" != "files" ]]; then
        current_repo_path="$candidate"
        current_install_to=""
      fi
    fi
    if [[ -n "$current_repo_path" ]] && [[ "$line" =~ \"install_to\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
      current_install_to="${BASH_REMATCH[1]}"
    fi
    if [[ -n "$current_repo_path" ]] && [[ -n "$current_install_to" ]]; then
      printf '%s\t%s\n' "$current_repo_path" "$current_install_to" >> "$out"
      current_repo_path=""
      current_install_to=""
    fi
  done <<< "$manifest_text"
}

collect_keys "$REMOTE_MANIFEST" "$NEW_KEYSET_FILE"

if [[ -f "$LOCAL_MANIFEST" ]]; then
  OLD_KEYS_FILE="/tmp/aw-old-keys.$$"
  collect_keys "$(cat "$LOCAL_MANIFEST")" "$OLD_KEYS_FILE"
  header "Pruning files removed upstream"
  while IFS=$'\t' read -r repo_path install_to; do
    if ! cut -f1 "$NEW_KEYSET_FILE" | grep -Fxq -- "$repo_path"; then
      local_target="$WORKSPACE_ROOT/$install_to"
      if [[ -f "$local_target" && ! -L "$local_target" ]]; then
        rm -f "$local_target"
        PRUNED_COUNT=$(( PRUNED_COUNT + 1 ))
        printf "  ${RED}-${RESET} %s\n" "$install_to"
        # Clean now-empty parent dirs up to the known install roots
        local_dirname="$(dirname "$local_target")"
        for _ in 1 2 3; do
          [ "$local_dirname" = "$WORKSPACE_ROOT" ] && break
          [ "$local_dirname" = "$CACHE_DIR" ] && break
          rmdir "$local_dirname" 2>/dev/null || break
          local_dirname="$(dirname "$local_dirname")"
        done
      fi
    fi
  done < "$OLD_KEYS_FILE"
  if [[ $PRUNED_COUNT -eq 0 ]]; then ok "Nothing to prune."; fi
else
  # Older installs ran an update script that never saved a snapshot. Recover by
  # cleaning exactly the paths the CURRENT manifest no longer distributes —
  # idempotent, so in-flight or crashed upgrades converge on the next run.
  legacy_cleaned=0
  clean_legacy_dir() { # $1 = marker grep for NEW_KEYSET_FILE install_to, $2 = dir
    if cut -f2 "$NEW_KEYSET_FILE" | grep -q -- "$1"; then return 0; fi
    if [[ -d "$2" ]]; then
      rm -rf "$2"
      legacy_cleaned=$(( legacy_cleaned + 1 ))
      printf "  ${RED}-${RESET} %s\n" "$2"
      local parent; parent="$(dirname "$2")"
      for _ in 1 2 3; do
        [ "$parent" = "$WORKSPACE_ROOT" ] && break
        [ "$parent" = "$CACHE_DIR" ] && break
        rmdir "$parent" 2>/dev/null || break
        parent="$(dirname "$parent")"
      done
    fi
  }
  clean_legacy_file() { # $1 = exact install_to, $2 = file
    if [[ -f "$2" ]]; then
      rm -f "$2"
      legacy_cleaned=$(( legacy_cleaned + 1 ))
      printf "  ${RED}-${RESET} %s\n" "$1"
    fi
  }
  if [[ "$BOOTSTRAP" == false ]] && [[ -f "$VERSION_FILE" ]]; then
    header "Legacy install detected (no manifest snapshot) — cleaning removed files"
    clean_legacy_dir '^\.agentic-workflows/agents/' "$WORKSPACE_ROOT/.agentic-workflows/agents"
    clean_legacy_dir '^\.agents/skills/jj-workflow' "$WORKSPACE_ROOT/.agents/skills/jj-workflow"
    clean_legacy_file '.agents/skills/workflow/references/agent-teams.md' "$WORKSPACE_ROOT/.agents/skills/workflow/references/agent-teams.md"
    if [[ $legacy_cleaned -gt 0 ]]; then
      info "Cleaned $legacy_cleaned legacy item(s)."
      info "User state (settings permissions, .workflow-state fields) may still need the one-time"
      info "cleanup — run /workflow-update; future updates prune themselves via the snapshot."
    else
      ok "No legacy leftovers found."
    fi
  fi
fi

# ── Download changed files ───────────────────────────────────────────
UPDATED_COUNT=0
SKIPPED_COUNT=0
FAILED_COUNT=0
FRAGMENTS_CHANGED=false
declare -a UPDATED_FILES=()

for i in $(seq 0 $(( TOTAL_FILES - 1 ))); do
  repo_path="${FILE_REPO_PATHS[$i]}"
  remote_sha="${FILE_SHA256S[$i]}"
  install_to="${FILE_INSTALL_TOS[$i]}"

  # Resolve install path relative to workspace root
  local_path="$WORKSPACE_ROOT/$install_to"

  # Compute local hash if file exists
  local_sha=""
  if [[ -f "$local_path" ]]; then
    local_sha=$(compute_sha256 "$local_path")
  fi

  # Skip if hashes match (and remote sha is not PLACEHOLDER)
  if [[ "$remote_sha" != "PLACEHOLDER" ]] && [[ "$local_sha" == "$remote_sha" ]]; then
    SKIPPED_COUNT=$(( SKIPPED_COUNT + 1 ))
    continue
  fi

  # If remote sha is PLACEHOLDER, we always download (dev/initial setup)
  # Download the file
  download_url="$REPO_URL_BASE/$repo_path"
  local_dir="$(dirname "$local_path")"
  mkdir -p "$local_dir"

  if file_content=$(fetch_remote "$download_url"); then
    printf '%s\n' "$file_content" > "$local_path.tmp-update"
    mv -f "$local_path.tmp-update" "$local_path"
    rm -f "$local_path.tmp-update" 2>/dev/null || true
    UPDATED_COUNT=$(( UPDATED_COUNT + 1 ))
    UPDATED_FILES+=("$install_to")
    printf "  ${GREEN}+${RESET} %s\n" "$install_to"

    # Check if a regen input was updated (fragments, template, or generator itself)
    if [[ "$install_to" == *"fragments/"* ]] || [[ "$install_to" == *"AGENTS.md.template"* ]] || [[ "$install_to" == *"scripts/generate-agents.sh"* ]]; then
      FRAGMENTS_CHANGED=true
    fi
  else
    FAILED_COUNT=$(( FAILED_COUNT + 1 ))
    printf "  ${RED}!${RESET} %s (download failed)\n" "$install_to"
  fi
done

# ── Re-generate AGENTS.md if regen inputs changed (or AGENTS.md missing) ────
REGEN_REQUIRED=false
if [[ "$FRAGMENTS_CHANGED" == true ]] || [[ ! -f "$WORKSPACE_ROOT/AGENTS.md" ]]; then
  REGEN_REQUIRED=true
fi

REGEN_OK=true
if [[ "$REGEN_REQUIRED" == true ]]; then
  header "Regenerating AGENTS.md"
  GENERATE_SCRIPT="$WORKSPACE_ROOT/.agentic-workflows/scripts/generate-agents.sh"
  if [[ -f "$GENERATE_SCRIPT" ]]; then
    # Same root as this run, whatever directory it was started from.
    if AW_WORKSPACE_ROOT="$WORKSPACE_ROOT" bash "$GENERATE_SCRIPT"; then
      ok "AGENTS.md regenerated."
    else
      err "AGENTS.md generation failed (generate-agents.sh returned non-zero)."
      REGEN_OK=false
    fi
  else
    err "generate-agents.sh not found at $GENERATE_SCRIPT — cannot rebuild AGENTS.md."
    REGEN_OK=false
  fi
fi

# ── Create symlinks for tool compatibility ───────────────────────────────────
# .agentic-workflows/agents/<tool>/ is the source for each tool's agents (when
# the release still ships agent files). .agents/ only contains skills/.
header "Setting up tool compatibility symlinks"

# Retire agent symlinks when agent files are no longer distributed (post-prune)
teardown_agents_symlink() { # $1 = agent dir name, $2 = tool home dir
  local src="$WORKSPACE_ROOT/.agentic-workflows/agents/$1" home="$WORKSPACE_ROOT/$2" link="$WORKSPACE_ROOT/$2/agents"
  if [[ ! -d "$src" ]] && [[ -L "$link" ]]; then
    rm "$link"
    printf "  ${GREEN}-${RESET} removed stale %s/agents symlink (agent files no longer distributed)\n" "$2"
  fi
}
teardown_agents_symlink claude-code .claude
teardown_agents_symlink cursor .cursor
teardown_agents_symlink opencode .opencode
teardown_agents_symlink amp .amp

# Claude Code: .claude/agents/ → .agentic-workflows/agents/claude-code/
if [[ -d "$WORKSPACE_ROOT/.agentic-workflows/agents/claude-code" && -n "$(ls -A "$WORKSPACE_ROOT/.agentic-workflows/agents/claude-code" 2>/dev/null)" ]]; then
  mkdir -p "$WORKSPACE_ROOT/.claude"
  if [[ ! -e "$WORKSPACE_ROOT/.claude/agents" ]]; then
    ln -s "../.agentic-workflows/agents/claude-code" "$WORKSPACE_ROOT/.claude/agents"
    ok "Symlinked .claude/agents/ → .agentic-workflows/agents/claude-code/"
  fi
fi
if [[ -d "$WORKSPACE_ROOT/.agents/skills" ]]; then
  mkdir -p "$WORKSPACE_ROOT/.claude"
  if [[ ! -e "$WORKSPACE_ROOT/.claude/skills" ]]; then
    ln -s "../.agents/skills" "$WORKSPACE_ROOT/.claude/skills"
    ok "Symlinked .claude/skills/ → .agents/skills/"
  fi
fi

# Cursor: .cursor/agents/ → .agentic-workflows/agents/cursor/ (Cursor-specific .mdc format)
if [[ -d "$WORKSPACE_ROOT/.agentic-workflows/agents/cursor" && -n "$(ls -A "$WORKSPACE_ROOT/.agentic-workflows/agents/cursor" 2>/dev/null)" ]]; then
  mkdir -p "$WORKSPACE_ROOT/.cursor"
  if [[ ! -e "$WORKSPACE_ROOT/.cursor/agents" ]]; then
    ln -s "../.agentic-workflows/agents/cursor" "$WORKSPACE_ROOT/.cursor/agents"
    ok "Symlinked .cursor/agents/ → .agentic-workflows/agents/cursor/"
  fi
fi
if [[ -d "$WORKSPACE_ROOT/.agents/skills" ]]; then
  mkdir -p "$WORKSPACE_ROOT/.cursor"
  if [[ ! -e "$WORKSPACE_ROOT/.cursor/skills" ]]; then
    ln -s "../.agents/skills" "$WORKSPACE_ROOT/.cursor/skills"
    ok "Symlinked .cursor/skills/ → .agents/skills/"
  fi
fi

# OpenCode: .opencode/agents/ → .agentic-workflows/agents/opencode/ (OpenCode-specific format, no model field)
if [[ -d "$WORKSPACE_ROOT/.agentic-workflows/agents/opencode" && -n "$(ls -A "$WORKSPACE_ROOT/.agentic-workflows/agents/opencode" 2>/dev/null)" ]]; then
  mkdir -p "$WORKSPACE_ROOT/.opencode"
  if [[ ! -e "$WORKSPACE_ROOT/.opencode/agents" ]]; then
    ln -s "../.agentic-workflows/agents/opencode" "$WORKSPACE_ROOT/.opencode/agents"
    ok "Symlinked .opencode/agents/ → .agentic-workflows/agents/opencode/"
  fi
fi
if [[ -d "$WORKSPACE_ROOT/.agents/skills" ]]; then
  mkdir -p "$WORKSPACE_ROOT/.opencode"
  if [[ ! -e "$WORKSPACE_ROOT/.opencode/skills" ]]; then
    ln -s "../.agents/skills" "$WORKSPACE_ROOT/.opencode/skills"
    ok "Symlinked .opencode/skills/ → .agents/skills/"
  fi
fi

# Amp: .amp/agents/ → .agentic-workflows/agents/amp/ (Amp reads AGENTS.md + .agents/skills/ natively, so no skills symlink needed)
if [[ -d "$WORKSPACE_ROOT/.agentic-workflows/agents/amp" && -n "$(ls -A "$WORKSPACE_ROOT/.agentic-workflows/agents/amp" 2>/dev/null)" ]]; then
  mkdir -p "$WORKSPACE_ROOT/.amp"
  if [[ ! -e "$WORKSPACE_ROOT/.amp/agents" ]]; then
    ln -s "../.agentic-workflows/agents/amp" "$WORKSPACE_ROOT/.amp/agents"
    ok "Symlinked .amp/agents/ → .agentic-workflows/agents/amp/"
  fi
fi

# CLAUDE.md symlink to AGENTS.md (Claude Code reads CLAUDE.md)
if [[ -f "$WORKSPACE_ROOT/AGENTS.md" ]] && [[ ! -e "$WORKSPACE_ROOT/CLAUDE.md" ]]; then
  ln -s "AGENTS.md" "$WORKSPACE_ROOT/CLAUDE.md"
  ok "Symlinked CLAUDE.md → AGENTS.md"
fi

# ── Update local version and branch ─────────────────────────────────────────
# Gate the .version write on successful regen — otherwise next run would see
# matching versions and skip updating, leaving AGENTS.md stale against fragments.
# A commit SHA is a frozen point, not something to track: persisting it would pin the workspace
# to that commit forever. Branch names still persist (--branch=agentic keeps tracking agentic).
if [[ "$BRANCH" =~ ^[0-9a-f]{7,40}$ ]]; then
  warn "Branch '$BRANCH' looks like a commit SHA: one-off run, not saved to .branch (next run tracks '$(tr -d '[:space:]' < "$BRANCH_FILE" 2>/dev/null || echo main)')."
else
  echo "$BRANCH" > "$BRANCH_FILE"
fi

# Persist this cycle's manifest as the next run's prune baseline
printf '%s\n' "$REMOTE_MANIFEST" > "$LOCAL_MANIFEST"

if [[ "$REGEN_OK" == true ]] && [[ $FAILED_COUNT -eq 0 ]]; then
  echo "$REMOTE_VERSION" > "$VERSION_FILE"
  write_status "$REMOTE_VERSION"
else
  warn "Not bumping .version (regen_ok=$REGEN_OK, failed_downloads=$FAILED_COUNT) — will retry next session."
fi

# ── Summary ──────────────────────────────────────────────────────────────────
header "Update summary"
ok "Version: v$REMOTE_VERSION"
if [[ $UPDATED_COUNT -gt 0 ]]; then
  info "Updated: $UPDATED_COUNT file(s)"
  for f in "${UPDATED_FILES[@]}"; do
    printf "         %s\n" "$f"
  done
fi
if [[ $SKIPPED_COUNT -gt 0 ]]; then
  info "Unchanged: $SKIPPED_COUNT file(s)"
fi
if [[ $PRUNED_COUNT -gt 0 ]]; then
  info "Pruned: $PRUNED_COUNT removed file(s)"
fi
if [[ $FAILED_COUNT -gt 0 ]]; then
  warn "Failed: $FAILED_COUNT file(s)"
fi
header "Installing session-gate hooks"
if [[ -f "$SCRIPTS_DIR/install-hooks.sh" ]]; then
  AW_WORKSPACE_ROOT="$WORKSPACE_ROOT" bash "$SCRIPTS_DIR/install-hooks.sh" && ok "Session-gate hooks installed (Codex users: trust them once in /hooks)." || warn "install-hooks.sh failed; see skills/onboard/SKILL.md Step 9."
fi

echo ""
ok "Done."

# Pending-review reminder only — the updater never acknowledges the review.
catalog_review_notice

# ── Next steps (shown after bootstrap or first run) ─────────────────────────
if [[ "$BOOTSTRAP" == true ]] || [[ -z "$LOCAL_VERSION" ]]; then
  # Check if this is a fresh workspace (no service dirs)
  has_services=false
  for dir in api web ai-service data-service data-pipeline desktop hocuspocus; do
    if [[ -d "$WORKSPACE_ROOT/$dir" ]]; then
      has_services=true
      break
    fi
  done

  if [[ "$has_services" == false ]]; then
    header "What's next"
    echo ""
    echo "  This is a fresh workspace. The agent should now ask you"
    echo "  if you'd like to start onboarding to set up your"
    echo "  development environment."
    echo ""
    echo "  Onboarding covers:"
    echo "    - Cloning service repositories"
    echo "    - Installing dependencies"
    echo "    - Setting up .env files and database"
    echo "    - Configuring your editor and MCPs"
    echo ""
    echo "  If using slash commands later: /onboard"
    echo "  (may require a session restart for discovery)"
    echo ""
  else
    header "What's next"
    echo ""
    echo "  1. Start a feature workflow:"
    echo ""
    echo "     /workflow start <feature-slug>"
    echo ""
    echo "  2. Or check available commands:"
    echo ""
    echo "     /workflow status    — show current state"
    echo "     /workflow list      — list all features"
    echo "     /workflow resume    — pick up someone else's feature"
    echo ""
  fi
  printf "  ${BOLD}IMPORTANT:${RESET} Read AGENTS.md now to load the full session protocol.\n"
  echo ""
fi
