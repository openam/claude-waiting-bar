#!/usr/bin/env bash
# claude-waiting-bar: track repos where Claude Code is waiting on you.
#
# Usage:
#   waiting.sh add   <path>   record a repo as "waiting" (preserves first-seen time)
#   waiting.sh clear <path>   remove a repo from the waiting list
#   waiting.sh open  <path>   focus the repo's editor window, then clear it
#   waiting.sh clearall       empty the waiting list
#
# State lives in $CLAUDE_WAITING_STATE (default ~/.claude/waiting.json):
#   { "/abs/path": { "name": "repo", "since": <epoch> }, ... }
set -euo pipefail

# Hooks pipe their JSON payload to us on stdin, which we never read. Detach it so
# no child process (notably terminal-notifier, which reads stdin as the message
# body when none is given) inherits and re-emits it as a stray notification.
exec </dev/null

STATE="${CLAUDE_WAITING_STATE:-$HOME/.claude/waiting.json}"
CODE_BIN="${CLAUDE_WAITING_EDITOR:-/usr/local/bin/code-insiders}"
NOTIFIER="$(command -v terminal-notifier || echo /opt/homebrew/bin/terminal-notifier)"

cmd="${1:-}"
path="${2:-}"

ensure_state() { [ -f "$STATE" ] || printf '{}' > "$STATE"; }

# Pull the delivered "waiting on you" banner for a repo out of Notification
# Center. Matches the -group set in notify.sh ("claude-<name>"). Best-effort.
remove_banner() {
  [ -n "${1:-}" ] || return 0
  [ -x "$NOTIFIER" ] || return 0
  "$NOTIFIER" -remove "claude-$1" >/dev/null 2>&1 || true
}

# basename of a path, matching the python normalization used in write_json.
repo_name() {
  local p="${1%/}"
  [ -n "$p" ] && basename "$p" || printf ''
}

write_json() {
  # reads current state, runs the given python snippet (which mutates `data`),
  # then writes it back atomically.
  STATE="$STATE" P="$path" NOW="$(date +%s)" /usr/bin/env python3 - "$1" <<'PY'
import json, os, sys, tempfile
state = os.environ["STATE"]
p = os.environ.get("P", "")
now = int(os.environ["NOW"])
try:
    with open(state) as f:
        data = json.load(f)
    if not isinstance(data, dict):
        data = {}
except Exception:
    data = {}

op = sys.argv[1]
if op == "add" and p:
    prev = data.get(p) or {}
    since = prev.get("since", now)
    name = os.path.basename(p.rstrip("/")) or p
    data[p] = {"name": name, "since": since}
elif op == "clear" and p:
    data.pop(p, None)
elif op == "clearall":
    data = {}

d = os.path.dirname(state) or "."
fd, tmp = tempfile.mkstemp(dir=d)
with os.fdopen(fd, "w") as f:
    json.dump(data, f)
os.replace(tmp, state)
PY
}

case "$cmd" in
  add)
    [ -n "$path" ] || exit 0
    ensure_state
    write_json add
    ;;
  clear)
    [ -n "$path" ] || exit 0
    ensure_state
    write_json clear
    remove_banner "$(repo_name "$path")"
    ;;
  clearall)
    ensure_state
    # Dismiss every tracked repo's banner before wiping state.
    while IFS= read -r n; do remove_banner "$n"; done < <(
      STATE="$STATE" /usr/bin/env python3 - <<'PY'
import json, os
try:
    with open(os.environ["STATE"]) as f:
        data = json.load(f)
    for v in (data.values() if isinstance(data, dict) else []):
        n = (v or {}).get("name") if isinstance(v, dict) else None
        if n:
            print(n)
except Exception:
    pass
PY
    )
    write_json clearall
    ;;
  open)
    [ -n "$path" ] || exit 0
    "$CODE_BIN" "$path" >/dev/null 2>&1 || true
    ensure_state
    write_json clear
    remove_banner "$(repo_name "$path")"
    ;;
  *)
    echo "usage: waiting.sh {add|clear|open <path>|clearall}" >&2
    exit 1
    ;;
esac
