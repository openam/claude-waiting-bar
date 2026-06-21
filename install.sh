#!/usr/bin/env bash
# Symlink the SwiftBar plugin into SwiftBar's plugin folder and make scripts
# executable. Safe to re-run.
set -euo pipefail

REPO="$HOME/Developer/claude-waiting-bar"
PLUGIN="claude-waiting.5s.sh"

chmod +x "$REPO/$PLUGIN" "$REPO/waiting.sh"

# Find SwiftBar's configured plugin folder; default + set one if unset.
PDIR="$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null || true)"
if [ -z "$PDIR" ]; then
  PDIR="$HOME/Library/Application Support/SwiftBar/Plugins"
  defaults write com.ameba.SwiftBar PluginDirectory "$PDIR"
  echo "Set SwiftBar plugin folder -> $PDIR"
fi
mkdir -p "$PDIR"

ln -sf "$REPO/$PLUGIN" "$PDIR/$PLUGIN"
echo "Linked $PLUGIN -> $PDIR/$PLUGIN"

echo
echo "Done. Launch/refresh SwiftBar:"
echo "  open -a SwiftBar"
echo "  (or SwiftBar menu -> Refresh All)"
