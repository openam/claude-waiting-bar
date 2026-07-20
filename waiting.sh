#!/usr/bin/env bash
# claude-waiting-bar: track Claude Code sessions that are waiting on you.
#
# State is keyed by session_id (stable + unique per session) rather than by
# path, so 'add' and 'clear' always agree -- even in multi-root sessions where
# CLAUDE_PROJECT_DIR flips between roots from one hook to the next.
#
# Usage:
#   waiting.sh add <sid> <name> <path>   record a waiting session
#   waiting.sh clear <sid>               remove a session by id
#   waiting.sh hook-clear                read hook JSON on stdin, clear its session
#   waiting.sh open <sid>                focus the session's editor window, then clear
#   waiting.sh resolve <dir>             print the editor target for <dir> (folder or .code-workspace)
#   waiting.sh clearall                  empty the list
#
# State lives in $CLAUDE_WAITING_STATE (default ~/.claude/waiting.json):
#   { "<sid>": { "name": "repo", "since": <epoch>, "path": "/abs/path" }, ... }
set -euo pipefail

STATE="${CLAUDE_WAITING_STATE:-$HOME/.claude/waiting.json}"
CODE_BIN="${CLAUDE_WAITING_EDITOR:-/opt/homebrew/bin/code}"
NOTIFIER="$(command -v terminal-notifier || echo /opt/homebrew/bin/terminal-notifier)"

cmd="${1:-}"

# Only hook-clear needs the JSON payload on stdin; read it before detaching.
# (Reading stdin for the arg-based commands could block on an open pipe.)
INPUT=""
if [ "$cmd" = "hook-clear" ]; then
  INPUT="$(cat 2>/dev/null || true)"
fi
# Detach stdin so no child process (notably terminal-notifier, which treats
# piped stdin as the message body) inherits the hook payload and re-emits it as
# a stray notification banner.
exec </dev/null

ensure_state() { [ -f "$STATE" ] || printf '{}' > "$STATE"; }

# Resolve what to hand the editor for a recorded dir. Opening a bare folder that
# belongs to an already-open VS Code *.code-workspace spawns a SECOND window:
# VS Code treats a folder window and a workspace window as different identities.
# Opening the workspace file instead focuses the existing window (it dedupes by
# workspace). So when the dir is really a root of some multi-root workspace, we
# want to hand the editor that workspace file, not the folder.
#
# Only rewrite for code-family editors -- handing a .code-workspace to something
# else would just open it as a JSON file. Resolution order:
#   1. CLAUDE_WAITING_WORKSPACE env override (a session naming its own workspace)
#   2. a nearby .worktrees/*.code-workspace that lists this dir as a folder root
#      (multi-root worktree layouts where the workspace lives OUTSIDE the dir --
#      e.g. geld's start-ticket, whose workspace sits in a sibling tree)
#   3. a *.code-workspace sitting directly in the dir (simple single-root case)
#   4. the dir itself (unchanged behaviour)
resolve_target() {
  local dir="$1" ws
  [ -d "$dir" ] || { printf '%s' "$dir"; return; }
  case "$(basename "$CODE_BIN")" in
    code|code-insiders|cursor|codium|vscodium) ;;
    *) printf '%s' "$dir"; return ;;
  esac

  if [ -n "${CLAUDE_WAITING_WORKSPACE:-}" ] && [ -f "$CLAUDE_WAITING_WORKSPACE" ]; then
    printf '%s' "$CLAUDE_WAITING_WORKSPACE"; return
  fi

  # Ascend from the dir; at each level scan any .worktrees/*.code-workspace and
  # return the first whose folder roots (resolved relative to the workspace file)
  # include this dir. The membership check means we never open the wrong one.
  ws="$(DIR="$dir" /usr/bin/env python3 - <<'PY'
import os, json, glob
proj = os.path.realpath(os.environ["DIR"])
def folders_of(ws):
    try:
        with open(ws) as f: data = json.load(f)
    except Exception: return []
    base = os.path.dirname(ws)
    return [os.path.realpath(os.path.join(base, fo["path"]))
            for fo in (data.get("folders") or []) if fo.get("path")]
d, prev, depth = proj, None, 0
while d != prev and depth < 8:
    wt = os.path.join(d, ".worktrees")
    if os.path.isdir(wt):
        for c in sorted(glob.glob(os.path.join(wt, "*.code-workspace")) +
                        glob.glob(os.path.join(wt, "*", "*.code-workspace"))):
            if proj in folders_of(c):
                print(c); raise SystemExit
    prev, d, depth = d, os.path.dirname(d), depth + 1
PY
)"
  [ -n "$ws" ] && [ -f "$ws" ] && { printf '%s' "$ws"; return; }

  ws="$dir/$(basename "$dir").code-workspace"
  [ -f "$ws" ] && { printf '%s' "$ws"; return; }
  ws="$(find "$dir" -maxdepth 1 -name '*.code-workspace' -print -quit 2>/dev/null)"
  [ -n "$ws" ] && printf '%s' "$ws" || printf '%s' "$dir"
}

# Remove the delivered banner for a session from Notification Center. Matches
# the -group set in notify.sh ("claude-<sid>"). Best-effort.
remove_banner() {
  [ -n "${1:-}" ] || return 0
  [ -x "$NOTIFIER" ] || return 0
  "$NOTIFIER" -remove "claude-$1" >/dev/null 2>&1 || true
}

# Extract session_id from the hook JSON payload (best-effort).
sid_from_input() {
  printf '%s' "$INPUT" | /usr/bin/env python3 -c "import sys,json
try: print(json.load(sys.stdin).get('session_id',''))
except Exception: print('')" 2>/dev/null
}

# Look up an entry's stored path (for 'open').
path_for() {
  STATE="$STATE" SID="$1" /usr/bin/env python3 -c "import os,json
try:
    d=json.load(open(os.environ['STATE']))
    print((d.get(os.environ['SID']) or {}).get('path',''))
except Exception: print('')" 2>/dev/null
}

write_json() {
  # $1=op; for 'add' also $2=sid $3=name $4=path. Atomic write.
  STATE="$STATE" SID="${2:-}" NAME="${3:-}" PATHV="${4:-}" NOW="$(date +%s)" \
    /usr/bin/env python3 - "$1" <<'PY'
import json, os, sys, tempfile
state = os.environ["STATE"]
sid = os.environ.get("SID", "")
name = os.environ.get("NAME", "")
pathv = os.environ.get("PATHV", "")
now = int(os.environ["NOW"])
try:
    with open(state) as f:
        data = json.load(f)
    if not isinstance(data, dict):
        data = {}
except Exception:
    data = {}

op = sys.argv[1]
if op == "add" and sid:
    prev = data.get(sid) or {}
    # First-seen name/path/since win, so the row label and age stay stable even
    # if CLAUDE_PROJECT_DIR points at a different root on a later hook.
    data[sid] = {
        "name": prev.get("name") or name or sid,
        "since": prev.get("since", now),
        "path": prev.get("path") or pathv,
    }
elif op == "clear" and sid:
    data.pop(sid, None)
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
    sid="${2:-}"; name="${3:-}"; pathv="${4:-}"
    [ -n "$sid" ] || exit 0
    ensure_state
    write_json add "$sid" "$name" "$pathv"
    ;;
  clear)
    sid="${2:-}"
    [ -n "$sid" ] || exit 0
    ensure_state
    write_json clear "$sid"
    remove_banner "$sid"
    ;;
  hook-clear)
    sid="$(sid_from_input)"
    [ -n "$sid" ] || exit 0
    ensure_state
    write_json clear "$sid"
    remove_banner "$sid"
    ;;
  open)
    sid="${2:-}"
    [ -n "$sid" ] || exit 0
    ensure_state
    target="$(path_for "$sid")"
    [ -n "$target" ] && "$CODE_BIN" "$(resolve_target "$target")" >/dev/null 2>&1 || true
    write_json clear "$sid"
    remove_banner "$sid"
    ;;
  resolve)
    # Print what the editor should open for a dir (workspace file or the dir).
    # Used by notify.sh so the banner-click target matches the SwiftBar row.
    printf '%s\n' "$(resolve_target "${2:-}")"
    ;;
  clearall)
    ensure_state
    # Dismiss every tracked session's banner before wiping state.
    while IFS= read -r s; do remove_banner "$s"; done < <(
      STATE="$STATE" /usr/bin/env python3 -c "import os,json
try:
    d=json.load(open(os.environ['STATE']))
    [print(k) for k in (d if isinstance(d,dict) else {})]
except Exception: pass" 2>/dev/null
    )
    write_json clearall
    ;;
  *)
    echo "usage: waiting.sh {add <sid> <name> <path>|clear <sid>|hook-clear|open <sid>|resolve <dir>|clearall}" >&2
    exit 1
    ;;
esac
