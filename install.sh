#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== Claude Notify - Install ==="
echo ""

# Detect environment
IS_MAC=false
IS_SSH_HOST=false
if [ "$(uname)" = "Darwin" ]; then
  IS_MAC=true
fi

# 1. Make scripts executable
chmod +x "$SCRIPT_DIR/server/claude-notify-server.py" 2>/dev/null || true
chmod +x "$SCRIPT_DIR/server/switch-cursor-window.sh" 2>/dev/null || true

# 2. Install notify server (macOS only)
if [ "$IS_MAC" = true ] && command -v terminal-notifier &>/dev/null; then
  echo "[1/2] Installing notification server..."

  PLIST_SRC="$SCRIPT_DIR/server/com.claude.notify-server.plist"
  PLIST_DST="$HOME/Library/LaunchAgents/com.claude.notify-server.plist"

  sed "s|NOTIFY_SERVER_PATH|$SCRIPT_DIR/server|g" "$PLIST_SRC" > "$PLIST_DST"

  launchctl unload "$PLIST_DST" 2>/dev/null || true
  launchctl load "$PLIST_DST"
  echo "  Notify server installed and started (port 19418)"

elif [ "$IS_MAC" = true ]; then
  echo "[1/2] Skipping notify server (install terminal-notifier first: brew install terminal-notifier)"
else
  echo "[1/2] Skipping notify server (macOS only)"
fi

# 3. Show hook instructions
echo "[2/2] Claude Code hooks..."
if [ "$IS_MAC" = true ]; then
  echo ""
  echo "  Add the hooks from hooks/local-mac.json to your ~/.claude/settings.json"
  echo "  (merge into the existing 'hooks' section)"
  echo ""
  echo "  For SSH devbox notifications, also:"
  echo "    a. Set up a persistent SSH tunnel:"
  echo "       Edit server/com.claude.ssh-tunnel.plist — replace SSH_HOST_PLACEHOLDER with your SSH host alias"
  echo "       cp server/com.claude.ssh-tunnel.plist ~/Library/LaunchAgents/"
  echo "       launchctl load ~/Library/LaunchAgents/com.claude.ssh-tunnel.plist"
  echo "    b. On the devbox: clone this repo and add hooks from hooks/ssh-devbox.json"
else
  echo ""
  echo "  Add the hooks from hooks/ssh-devbox.json to your ~/.claude/settings.json"
  echo "  (merge into the existing 'hooks' section)"
  echo "  The Mac running the notify server needs a persistent SSH tunnel to this machine."
fi

echo ""
echo "=== Done! ==="
echo ""
echo "Test: curl -s -X POST -H 'Content-type: application/json' -d '{\"message\":\"Test\",\"sound\":\"Pop\",\"folder\":\"test\",\"ssh\":false}' http://localhost:19418"
