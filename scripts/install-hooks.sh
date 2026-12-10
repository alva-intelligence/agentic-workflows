#!/usr/bin/env bash
# Idempotently install session-gate hooks for every harness into the workspace. Safe to re-run.
# Usage: AW_WORKSPACE_ROOT=<ws> bash install-hooks.sh   (called by update-check.sh, every run)
set -uo pipefail
ws="${AW_WORKSPACE_ROOT:-$PWD}"
ref="$ws/.agents/skills/onboard/references"
[ -f "$ws/.agentic-workflows/scripts/session-gate.sh" ] && [ -d "$ref" ] || exit 0
chmod +x "$ws"/.agentic-workflows/scripts/*.sh 2>/dev/null
command -v jq >/dev/null || { echo "install-hooks: jq missing, Claude/Codex hooks NOT installed" >&2; rc=1; }
rc=${rc:-0}
new=0

merge() { # $1 = target json, $2 = template json (already path-resolved). Keeps user hooks; replaces only our own.
  local f="$1" real tmp
  [ -f "$f" ] || echo '{}' > "$f"
  real="$(readlink "$f" 2>/dev/null || true)"; [ -n "$real" ] && case "$real" in /*) f="$real";; *) f="$(dirname "$f")/$real";; esac
  grep -q "session-gate.sh" "$f" 2>/dev/null || new=1
  tmp="$(mktemp)"
  if jq -e --slurpfile t "$2" '
      def clean: map(.hooks |= map(select((.command // "")|contains("session-gate.sh")|not))) | map(select((.hooks|length) > 0));
      .hooks = ((.hooks // {}) as $h | ($t[0].hooks) as $n
        | reduce ($n|keys[]) as $k ($h; .[$k] = ((.[$k] // []) | clean) + $n[$k]))' "$f" > "$tmp" 2>/dev/null; then
    cat "$tmp" > "$f"
  else
    echo "install-hooks: cannot merge into $f (invalid JSON/JSONC?). Left untouched; add the hooks by hand." >&2; rc=1
  fi
  rm -f "$tmp"
}

if command -v jq >/dev/null; then
  [ -f "$ref/claude-settings.json" ] && { mkdir -p "$ws/.claude"; merge "$ws/.claude/settings.json" "$ref/claude-settings.json"; }
  if [ -f "$ref/codex-hooks.json" ]; then
    mkdir -p "$ws/.codex"; t="$(mktemp)"; sed "s#__WS__#$ws#g" "$ref/codex-hooks.json" > "$t"
    [ -f "$ws/.codex/hooks.json" ] || echo '{"hooks":{}}' > "$ws/.codex/hooks.json"
    merge "$ws/.codex/hooks.json" "$t"; rm -f "$t"
  fi
fi

if [ -f "$ref/pi-session-gate.ts" ]; then
  mkdir -p "$ws/.pi/extensions"
  cmp -s "$ref/pi-session-gate.ts" "$ws/.pi/extensions/frndos-session-gate.ts" || { cp "$ref/pi-session-gate.ts" "$ws/.pi/extensions/frndos-session-gate.ts"; new=1; }
fi

# Git backstop for hookless harnesses: per service repo (.git dir or worktree file), only when no hooksPath is set
for d in "$ws"/*/; do
  [ -e "$d/.git" ] || continue
  [ -z "$(git -C "$d" config --get core.hooksPath 2>/dev/null || true)" ] || continue
  hk="$(git -C "$d" rev-parse --git-path hooks/pre-commit 2>/dev/null)" || continue
  case "$hk" in /*) ;; *) hk="$d/$hk";; esac
  if [ ! -e "$hk" ] || grep -q "frndos-session-gate" "$hk"; then
    mkdir -p "$(dirname "$hk")"
    printf '#!/usr/bin/env bash\n# frndos-session-gate\nexec bash "%s/.agentic-workflows/scripts/git-gate.sh"\n' "$ws" > "$hk"; chmod +x "$hk"
  fi
done
[ "$new" = 1 ] && echo "install-hooks: session-gate hooks installed/updated. RESTART open sessions (pi, Claude Code, Codex) to load them; Codex users: trust them once in /hooks."
exit $rc
