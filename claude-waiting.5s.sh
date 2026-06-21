#!/usr/bin/env bash
# <bitbar.title>Claude Waiting</bitbar.title>
# <bitbar.version>v1.0</bitbar.version>
# <bitbar.author>michael</bitbar.author>
# <bitbar.desc>Menu-bar tracker for repos where Claude Code is waiting on you.</bitbar.desc>
# <bitbar.dependencies>python3</bitbar.dependencies>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
#
# Reads ~/.claude/waiting.json and renders the menu bar. Refreshes every 5s
# (the ".5s." in the filename). Clicking a repo focuses its editor window.

REPO="$HOME/Developer/claude-waiting-bar"
export STATE="${CLAUDE_WAITING_STATE:-$HOME/.claude/waiting.json}"
export HELPER="$REPO/waiting.sh"

[ -f "$STATE" ] || printf '{}' > "$STATE"

/usr/bin/env python3 - <<'PY'
import json, os, time

state = os.environ["STATE"]
helper = os.environ["HELPER"]

try:
    with open(state) as f:
        data = json.load(f)
    if not isinstance(data, dict):
        data = {}
except Exception:
    data = {}

items = sorted(data.items(), key=lambda kv: kv[1].get("since", 0))
n = len(items)

def age(since):
    d = int(time.time()) - int(since)
    if d < 60:    return f"{d}s"
    if d < 3600:  return f"{d // 60}m"
    if d < 86400: return f"{d // 3600}h"
    return f"{d // 86400}d"

# --- menu bar title ---
if n == 0:
    print("| sfimage=bell.slash")          # idle: muted bell
else:
    print(f"{n} | sfimage=bell.badge.fill") # waiting: bell with count

print("---")

if n == 0:
    print("Nothing waiting | color=#9aa0a6")
else:
    for p, meta in items:
        name = meta.get("name") or os.path.basename(p)
        label = f"{name} — {age(meta.get('since', 0))}"
        print(f'{label} | bash="{helper}" param1=open param2="{p}" '
              f'terminal=false refresh=true sfimage=folder')
    print("---")
    print(f'Clear all | bash="{helper}" param1=clearall terminal=false refresh=true')

print("---")
print("Refresh | refresh=true sfimage=arrow.clockwise")
PY
