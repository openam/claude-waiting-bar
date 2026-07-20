#!/usr/bin/env bash
# Unified Claude Code hook handler for Stop and Notification events.
#
# Reads the hook JSON on stdin. Announces "waiting on you in <repo>" (voice +
# banner) and records the repo in the SwiftBar tracker -- EXCEPT when the only
# reason the turn ended is that Claude is waiting on a background agent, which
# auto-resumes. In that case it stays silent (the real "waiting on you" alert
# fires on the later turn when Claude actually yields to you).
#
# The background-agent guard applies only to Stop events. Notification events
# (permission prompts, etc.) always alert -- those genuinely need you now.
#
# Wire up in ~/.claude/settings.json: Stop and Notification each run this with
# no args. Set CLAUDE_WAITING_DRYRUN=1 to print the decision instead of firing.
set -uo pipefail

REPO="$HOME/Developer/claude-waiting-bar"
SAY="/usr/bin/say"
NOTIFIER="$(command -v terminal-notifier || echo /opt/homebrew/bin/terminal-notifier)"
CODE_BIN="${CLAUDE_WAITING_EDITOR:-/opt/homebrew/bin/code}"
LOG="${CLAUDE_WAITING_LOG:-$HOME/.claude/notify.log}"

INPUT="$(cat 2>/dev/null || true)"

# Pull fields from the hook payload (best-effort; everything is fail-open).
read_field() {
  printf '%s' "$INPUT" | /usr/bin/env python3 -c "import sys,json
try: print(json.load(sys.stdin).get('$1',''))
except Exception: print('')" 2>/dev/null
}
EVENT="$(read_field hook_event_name)"
TRANSCRIPT="$(read_field transcript_path)"
SID="$(read_field session_id)"

PROJ="${CLAUDE_PROJECT_DIR:-$PWD}"
NAME="$(basename "$PROJ")"

# What to hand the editor on a banner click. Delegate to waiting.sh so the
# banner target matches the SwiftBar row exactly (opens the enclosing
# .code-workspace when PROJ is a root of one, so an already-open workspace
# window is focused instead of spawning a second folder window).
OPEN_TARGET="$("$REPO/waiting.sh" resolve "$PROJ" 2>/dev/null || true)"
[ -n "$OPEN_TARGET" ] || OPEN_TARGET="$PROJ"

decision="notify"
# Guard: only for Stop, only when we can actually read the transcript.
if [ "$EVENT" = "Stop" ] && [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ]; then
  if /usr/bin/env python3 "$REPO/pending-agents.py" "$TRANSCRIPT"; then
    decision="suppress"  # background agent still running
  fi
fi

printf '%s\tevent=%s\tdecision=%s\trepo=%s\ttranscript=%s\n' \
  "$(date '+%Y-%m-%d %H:%M:%S')" "${EVENT:-?}" "$decision" "$NAME" \
  "${TRANSCRIPT:+yes}" >> "$LOG" 2>/dev/null || true

[ "$decision" = "suppress" ] && exit 0

if [ "${CLAUDE_WAITING_DRYRUN:-0}" = "1" ]; then
  echo "WOULD NOTIFY: $NAME (event=${EVENT:-?})"
  exit 0
fi

# Group/track by session_id so dismissal on resume is reliable even when
# CLAUDE_PROJECT_DIR points at a different root on a later hook. Fall back to the
# repo name if session_id is somehow absent.
GROUP="claude-${SID:-$NAME}"
"$SAY" "waiting on you in $NAME" || true
"$NOTIFIER" -title "Claude Code" -message "waiting on you in $NAME" \
  -group "$GROUP" -execute "$CODE_BIN '$OPEN_TARGET'" >/dev/null 2>&1 || true
"$REPO/waiting.sh" add "${SID:-$NAME}" "$NAME" "$PROJ" || true
