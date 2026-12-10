#!/usr/bin/env bash
# Hard session-start gate for frndOS workspaces. Called by harness hooks.
#
#   session-gate.sh start   SessionStart hook (startup|resume|clear|compact): re-arm gate, print context + nonce
#   session-gate.sh tool    PreToolUse hook: exit 2 until the session acked
#   session-gate.sh ack <n> no-op; the tool hook records the ack when <n> matches the session nonce
#
# Gate is per SESSION. A session whose start hook never ran (opened inside a service dir or worktree)
# is never armed and everything is allowed, by design. An armed session is gated wherever it works.
# Hot path (acked session) is pure bash builtins: no fork.
set -u

mode="${1:-}"
[ "$mode" = ack ] && { echo ok; exit 0; }

IFS= read -r -d '' input || true
jstr() { [[ $input =~ \"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]] && REPLY="${BASH_REMATCH[1]}" || REPLY=""; }

jstr session_id; sid="$REPLY"
[ -n "$sid" ] || exit 0
[[ "$sid" =~ ^[A-Za-z0-9._-]+$ ]] || exit 0
dir="${TMPDIR:-/tmp}/agentic-gate-$UID"
ack_f="$dir/$sid.ack"; nonce_f="$dir/$sid.nonce"

if [ "$mode" = tool ]; then
  [ -f "$ack_f" ] && exit 0
  [ -f "$nonce_f" ] || exit 0
fi

jstr cwd; cwd="$REPLY"
root="${cwd:-${CLAUDE_PROJECT_DIR:-$PWD}}"
while [ -n "$root" ] && [ ! -f "$root/.agentic-workflows/VERSION" ]; do root="${root%/*}"; done
if [ ! -f "$root/.agentic-workflows/VERSION" ]; then
  # cwd outside any workspace (e.g. worktree). Armed session keeps its stored root; never-armed session is skipped.
  root=""
  [ -f "$nonce_f" ] && { read -r _; read -r root; } < "$nonce_f"
  [ -n "$root" ] || exit 0
fi

status_f="$root/.agentic-workflows/.update-status"
TTL=3600

update_line() { # local read only; refresh in background when stale. status file: line1 text, line2 epoch
  local line="" at=0 now
  if [ -f "$status_f" ]; then { read -r line; read -r at; } < "$status_f"; fi
  [[ "$at" =~ ^[0-9]+$ ]] || at=0
  echo "update-status: ${line:-unknown (no check yet)}"
  now=$(date +%s)
  if [ $((now - at)) -gt "$TTL" ] && [ -f "$root/.agentic-workflows/scripts/update-check.sh" ]; then
    AW_WORKSPACE_ROOT="$root" nohup bash "$root/.agentic-workflows/scripts/update-check.sh" --check-only >/dev/null 2>&1 </dev/null &
  fi
}

READONLY_TOOLS='^(Read|Grep|Glob|LS|read|grep|find|ls|ffgrep|fffind|ask_user_question|AskUserQuestion|todo|TodoWrite|TaskList|TaskGet|read_ide|ffgrep_ide|fffind_ide|ask_user_question_ide|todo_ide|get_goal|get_goal_ide)$'

case "$mode" in
start)
  if ! { mkdir -m 700 -p "$dir" 2>/dev/null; [ -d "$dir" ] && [ -O "$dir" ] && [ ! -L "$dir" ]; }; then
    echo "GATE ERROR: cannot create a safe gate dir ($dir). Session is NOT gated. Tell the user."; exit 0
  fi
  find "$dir" -type f -mtime +7 -delete 2>/dev/null
  rm -f "$ack_f" "$nonce_f"
  nonce="$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
  if ! ( umask 077; set -C; printf '%s\n%s\n' "$nonce" "$root" > "$nonce_f" ) 2>/dev/null; then
    echo "GATE ERROR: cannot write nonce. Session is NOT gated. Tell the user."; exit 0
  fi
  echo "== frndOS SESSION GATE (enforced by hook) =="
  echo "Edit, Write, MCP and mutating Bash are BLOCKED until you complete the Session Start Protocol in AGENTS.md (Steps 0-4)"
  echo "and then run exactly:  bash \"$root/.agentic-workflows/scripts/session-gate.sh\" ack $nonce"
  echo "Gate re-arms after every compaction, resume and clear."
  update_line
  echo "If update-status says 'update available' or 'unknown': RUN it yourself, do not ask the user: bash \"$root/.agentic-workflows/scripts/update-check.sh\" (then sync branches per Step 1) before ack. If 'current': skip Step 1 (no network)."
  state="$root/.workflow-state.json"
  if [ -f "$state" ]; then
    echo "-- workflow state --"
    jq -r '.active_feature as $a | "active_feature: \($a // "none")",
      (if $a then .features[$a] | "phase: \(.phase) / \(.phase_status)\nscope_approved: \(.scope_approved // false)\nimplementation_approved: \(.implementation_approved // false)\nautomation: \(.automation // {})\ndelivery: \(.delivery // "null")\nbranch: \(.branch // "none")\nagent_state: \(.agent_state // "null")" else empty end)' "$state" 2>/dev/null \
      || echo "(.workflow-state.json unreadable: fix before work)"
  else
    echo "-- no .workflow-state.json: no active feature --"
  fi
  ;;
tool)
  jstr tool_name; tool="$REPLY"
  case "$tool" in
    Bash|bash|shell|exec_command)
      cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // .tool_input.cmd // empty | if type=="array" then join(" ") else . end' 2>/dev/null)"
      c="$cmd"
      [[ "$c" =~ ^(/bin/)?(ba|z)?sh[[:space:]]+-l?c[[:space:]]+(.*)$ ]] && c="${BASH_REMATCH[3]}"
      c="${c#[\'\"]}"; c="${c%[\'\"]}"
      read -r want < "$nonce_f" 2>/dev/null
      if [ -n "${want:-}" ] && [[ "$c" =~ ^(bash[[:space:]]+)?[\'\"]?([^\'\"]*/)session-gate\.sh[\'\"]?[[:space:]]+ack[[:space:]]+([0-9a-f]{8})$ ]] \
         && [ "${BASH_REMATCH[3]}" = "$want" ] && [ "${BASH_REMATCH[2]}" = "$root/.agentic-workflows/scripts/" ]; then
        : > "$ack_f"; exit 0
      fi
      # read-only protocol commands only: no chaining/redirection/substitution, no option that writes or execs,
      # nothing touching the gate dir.
      meta='[;&|`<>]|\$\('
      if ! [[ "$c" =~ $meta ]] && ! [[ "$c" == *$'\n'* ]] && ! [[ "$c" =~ agentic-gate|--output|-o[[:space:]=]|--upload-pack|--receive-pack|--ext-diff|--textconv|--exec|-c[[:space:]] ]]; then
        if [[ "$c" =~ ^git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?(status|log|diff|rev-parse|rev-list|show-ref)([[:space:]]|$) ]]; then exit 0; fi
      fi
      # update-check at its exact installed path (absolute, or relative when cwd is the workspace root),
      # optionally followed by 2>&1 and | tail/head -N, which is how agents habitually run it.
      u="$cmd"; sfx='2>&1'
      [[ "$u" =~ ^(.*[^[:space:]])[[:space:]]*\|[[:space:]]*(tail|head)[[:space:]]+-[0-9]+[[:space:]]*$ ]] && u="${BASH_REMATCH[1]}"
      u="${u%"${u##*[![:space:]]}"}"; u="${u%"$sfx"}"; u="${u%"${u##*[![:space:]]}"}"
      if ! [[ "$u" =~ $meta ]] && ! [[ "$u" == *$'\n'* ]]; then
        uc="$root/.agentic-workflows/scripts/update-check.sh"; rel=".agentic-workflows/scripts/update-check.sh"
        case "$u" in "bash $uc"|"bash \"$uc\""|"bash '$uc'") exit 0;; esac
        [ "$cwd" = "$root" ] && case "$u" in "bash $rel"|"bash ./$rel") exit 0;; esac
      fi
      ;;
    *)
      [[ "$tool" =~ $READONLY_TOOLS ]] && exit 0
      ;;
  esac
  line=""; [ -f "$status_f" ] && read -r line < "$status_f"
  read -r want < "$nonce_f" 2>/dev/null
  echo "update-status: ${line:-unknown}" >&2
  echo "BLOCKED: session gate not acknowledged (tool: ${tool:-?}). Do the Session Start Protocol (AGENTS.md Steps 0-4), then ack with exactly: bash \"$root/.agentic-workflows/scripts/session-gate.sh\" ack ${want:-<nonce from the gate message>}." >&2
  exit 2
  ;;
*) echo "usage: session-gate.sh start|tool|ack <nonce>" >&2; exit 64 ;;
esac
