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

STATE="${CLAUDE_WAITING_STATE:-$HOME/.claude/waiting.json}"
CODE_BIN="${CLAUDE_WAITING_EDITOR:-/usr/local/bin/code-insiders}"

cmd="${1:-}"
path="${2:-}"

ensure_state() { [ -f "$STATE" ] || printf '{}' > "$STATE"; }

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
    ;;
  clearall)
    ensure_state
    write_json clearall
    ;;
  open)
    [ -n "$path" ] || exit 0
    "$CODE_BIN" "$path" >/dev/null 2>&1 || true
    ensure_state
    write_json clear
    ;;
  *)
    echo "usage: waiting.sh {add|clear|open <path>|clearall}" >&2
    exit 1
    ;;
esac
