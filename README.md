# claude-waiting-bar

A macOS menu-bar tracker (via [SwiftBar](https://github.com/swiftbar/SwiftBar)) for
repos where **Claude Code is waiting on you** — permission prompts and end-of-turn
"your move" moments — so a missed notification banner doesn't mean a forgotten repo.

The menu bar shows a bell with a count; the dropdown lists each waiting repo and how
long it's been waiting. Clicking a repo focuses its editor window and clears it.

Resuming a session (or clicking the row / "Clear all") also pulls the matching
`terminal-notifier` banner back out of Notification Center via `-remove`, keyed by
the `claude-<session_id>` group, so stale "waiting on you" banners don't pile up.

Clicking a row (or the banner) opens the enclosing **`.code-workspace`** when the
recorded dir is a folder root of one — not the bare folder — so an already-open
workspace window is _focused_ rather than a second folder instance spawned
alongside it. See [Opening the right window](#opening-the-right-window).

```
🔔 2
────────────────
geld — 12m        → click: focus window + clear
bike-crash-detector — 3m
────────────────
Clear all
```

## How it works

Claude Code hooks (in `~/.claude/settings.json`):

| Hook               | Action                                                                        |
| ------------------ | ----------------------------------------------------------------------------- |
| `Stop`             | `notify.sh` (voice + banner + `waiting.sh add`)                               |
| `Notification`     | `notify.sh` (voice + banner + `waiting.sh add`)                               |
| `UserPromptSubmit` | `waiting.sh hook-clear` (clears the row **and** dismisses the banner)         |
| `SessionEnd`       | `waiting.sh hook-clear` (clears a waiting session you close without resuming) |

State lives in `~/.claude/waiting.json`, keyed by **`session_id`**:
`{ "<sid>": { "name", "since", "path" } }`. The SwiftBar plugin
`claude-waiting.5s.sh` polls that file every 5s.

`session_id` (from the hook payload) is the key — not the path — because a
multi-root session (primary dir + `--add-dir`/additional dirs) sets
`CLAUDE_PROJECT_DIR` to _whichever root the current activity touches_, so it can
differ between the `add` hook and the `clear` hook. Keying on the stable
`session_id` makes `add`/`clear` always agree; `hook-clear` reads the payload on
stdin to recover it. First-seen `name`/`path`/`since` win, so the row label and
age stay stable across the session.

### Background-agent guard

`notify.sh` reads the hook JSON on stdin and, **for `Stop` events only**, suppresses
the alert when the turn ended merely because Claude is waiting on a _background agent_
(which auto-resumes) rather than on you. Otherwise you'd get a false "waiting on you"
every time Claude launched an async agent.

`pending-agents.py` decides this by parsing the transcript (`transcript_path` from the
payload): a background agent prints `agentId: <id>` when launched and gets a
`<task-id><id></task-id>` task-notification when it finishes (any status). If a
launched id has no matching task-id, an agent is still running → suppress. The real
"waiting on you" alert fires on the later turn when Claude actually yields.

Everything **fails open**: unreadable transcript, missing stdin, or a parse error all
fall through to notifying — it never silently swallows a genuine alert. `Notification`
events (permission prompts) always alert; the guard never applies to them.

A one-line decision trail is appended to `~/.claude/notify.log` (event / decision /
repo) for debugging.

### Opening the right window

VS Code treats a **folder** window and a **`.code-workspace`** window as different
identities, so opening the folder Claude ran in spawns a _second_ window even when
that folder is already open as part of a workspace. This bites multi-root worktree
setups (e.g. geld's `/start-ticket`), where the workspace file lives in a sibling
tree and lists the worktree as one of its `folders`.

`waiting.sh resolve <dir>` (used by both the row click and the banner) decides the
editor target for a recorded dir, for VS Code-family editors only:

1. `CLAUDE_WAITING_WORKSPACE` env override, if set to an existing file — a session
   can name its own workspace explicitly.
2. A nearby **`.worktrees/*.code-workspace`** whose `folders[]` (resolved relative
   to the workspace file) include the dir. It ascends up to 8 levels and verifies
   folder membership, so it never opens the wrong workspace.
3. A `*.code-workspace` sitting directly in the dir (simple single-root case).
4. The dir itself — unchanged behaviour for plain repos.

Non-`code` editors always get the bare dir (a `.code-workspace` would open as JSON).

## Install

```bash
brew install --cask swiftbar      # if not already installed
brew install terminal-notifier    # banners + banner dismissal
./install.sh                      # symlinks the plugin into SwiftBar's folder
open -a SwiftBar
```

Also requires `python3` (used by every script). It ships with the Xcode Command Line
Tools — run `xcode-select --install` if you don't already have them.

Then add the four hooks above to `~/.claude/settings.json` (already wired if you set
this up with Claude Code).

## Config

| Env var                    | Default                                                          |
| -------------------------- | ---------------------------------------------------------------- |
| `CLAUDE_WAITING_STATE`     | `~/.claude/waiting.json`                                         |
| `CLAUDE_WAITING_EDITOR`    | `/opt/homebrew/bin/code` (VS Code; set this for another editor)  |
| `CLAUDE_WAITING_WORKSPACE` | unset (abs path to a `.code-workspace` to force the open target) |
| `CLAUDE_WAITING_LOG`       | `~/.claude/notify.log`                                           |
| `CLAUDE_WAITING_DRYRUN`    | unset (`1` = print decision, don't fire)                         |

Change the poll interval by renaming the plugin (e.g. `claude-waiting.3s.sh`).

### Where to set these overrides

These scripts run in two contexts, and **neither sources your interactive shell**
(`~/.zshrc` / `~/.zprofile`), so exporting a var there or aliasing the editor binary
won't take effect. Set the override in the matching place instead:

- **Hooks** (`notify.sh`, `waiting.sh hook-clear`) inherit the environment of the
  `claude` process. Set vars in the `env` block of `~/.claude/settings.json`:

  ```json
  { "env": { "CLAUDE_WAITING_EDITOR": "/opt/homebrew/bin/code" } }
  ```

- **SwiftBar** (the plugin and its click actions) inherits the GUI/launchd
  environment, not the `env` block above. Either run
  `launchctl setenv CLAUDE_WAITING_EDITOR /opt/homebrew/bin/code` and relaunch
  SwiftBar, or just edit the default at the top of the scripts.

Because the two contexts read from different sources, the absolute-path default
baked into the scripts is what reliably applies to both;
`CLAUDE_WAITING_EDITOR` is the per-context escape hatch.
