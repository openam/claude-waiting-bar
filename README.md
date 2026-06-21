# claude-waiting-bar

A macOS menu-bar tracker (via [SwiftBar](https://github.com/swiftbar/SwiftBar)) for
repos where **Claude Code is waiting on you** — permission prompts and end-of-turn
"your move" moments — so a missed notification banner doesn't mean a forgotten repo.

The menu bar shows a bell with a count; the dropdown lists each waiting repo and how
long it's been waiting. Clicking a repo focuses its editor window and clears it.

```
🔔 2
────────────────
geld — 12m        → click: focus window + clear
bike-crash-detector — 3m
────────────────
Clear all
```

## How it works

Claude Code hooks (in `~/.claude/settings.json`) call `waiting.sh`:

| Hook               | Action                                   |
|--------------------|------------------------------------------|
| `Stop`             | `waiting.sh add "$CLAUDE_PROJECT_DIR"`   |
| `Notification`     | `waiting.sh add "$CLAUDE_PROJECT_DIR"`   |
| `UserPromptSubmit` | `waiting.sh clear "$CLAUDE_PROJECT_DIR"` |

State lives in `~/.claude/waiting.json` (`{ "/path": { "name", "since" } }`).
The list is keyed to `CLAUDE_PROJECT_DIR` (the session's *launch* directory), so it
stays stable no matter what subdirectory Claude `cd`s into. The SwiftBar plugin
`claude-waiting.5s.sh` polls that file every 5s.

## Install

```bash
brew install --cask swiftbar      # if not already installed
./install.sh                      # symlinks the plugin into SwiftBar's folder
open -a SwiftBar
```

Then add the three hooks above to `~/.claude/settings.json` (already wired if you set
this up with Claude Code).

## Config

| Env var                  | Default                          |
|--------------------------|----------------------------------|
| `CLAUDE_WAITING_STATE`   | `~/.claude/waiting.json`         |
| `CLAUDE_WAITING_EDITOR`  | `/usr/local/bin/code-insiders`   |

Change the poll interval by renaming the plugin (e.g. `claude-waiting.3s.sh`).
