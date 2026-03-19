#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CLAUDE_SETTINGS="$HOME/.claude/settings.json"

echo "=== Claude Notify - Install ==="
echo ""

# Detect environment
IS_MAC=false
if [ "$(uname)" = "Darwin" ]; then
  IS_MAC=true
fi

# Determine which hooks to install
if [ "$IS_MAC" = true ]; then
  USE_TMUX=false
  if command -v tmux &>/dev/null && [ -n "$TMUX" ]; then
    USE_TMUX=true
  else
    read -r -p "Do you use tmux? (y/N) " tmux_answer
    case "$tmux_answer" in [yY]*) USE_TMUX=true ;; esac
  fi
  if [ "$USE_TMUX" = true ]; then
    HOOKS_FILE="$SCRIPT_DIR/hooks/local-mac-tmux.json"
  else
    HOOKS_FILE="$SCRIPT_DIR/hooks/local-mac.json"
  fi
else
  HOOKS_FILE="$SCRIPT_DIR/hooks/ssh-devbox.json"
fi

# 1. Make scripts executable
chmod +x "$SCRIPT_DIR/server/claude-notify-server.py" 2>/dev/null || true
chmod +x "$SCRIPT_DIR/server/switch-cursor-window.sh" 2>/dev/null || true
chmod +x "$SCRIPT_DIR/server/switch-tmux-pane.sh" 2>/dev/null || true

# 2. Install terminal-notifier (macOS only)
if [ "$IS_MAC" = true ] && ! command -v terminal-notifier &>/dev/null; then
  echo "[1/3] Installing terminal-notifier..."
  if command -v brew &>/dev/null; then
    brew install terminal-notifier
  else
    echo "  Error: Homebrew not found. Install terminal-notifier manually:"
    echo "    /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
    echo "    brew install terminal-notifier"
    exit 1
  fi
else
  echo "[1/3] terminal-notifier: $([ "$IS_MAC" = true ] && echo "already installed" || echo "not needed (Linux)")"
fi

# 3. Install notify server (macOS only)
if [ "$IS_MAC" = true ]; then
  echo "[2/3] Installing notification server..."

  PLIST_SRC="$SCRIPT_DIR/server/com.claude.notify-server.plist"
  PLIST_DST="$HOME/Library/LaunchAgents/com.claude.notify-server.plist"

  sed "s|NOTIFY_SERVER_PATH|$SCRIPT_DIR/server|g" "$PLIST_SRC" > "$PLIST_DST"

  launchctl unload "$PLIST_DST" 2>/dev/null || true
  launchctl load "$PLIST_DST"
  echo "  Notify server started (port 19418)"
else
  echo "[2/3] Skipping notify server (macOS only)"
fi

# 4. Merge hooks into ~/.claude/settings.json
echo "[3/3] Installing Claude Code hooks..."

mkdir -p "$HOME/.claude"

if [ ! -f "$CLAUDE_SETTINGS" ]; then
  # No settings file — create one with just the hooks
  cp "$HOOKS_FILE" "$CLAUDE_SETTINGS"
  echo "  Created $CLAUDE_SETTINGS with notification hooks"
else
  # Settings file exists — merge hooks using Python (available on macOS and most Linux)
  python3 -c "
import json, sys

settings_path = '$CLAUDE_SETTINGS'
hooks_path = '$HOOKS_FILE'

with open(settings_path) as f:
    settings = json.load(f)

with open(hooks_path) as f:
    new_hooks = json.load(f)['hooks']

# Check if hooks already installed
existing = settings.get('hooks', {})
already_installed = False
for key in ['Stop', 'Notification']:
    for group in existing.get(key, []):
        for hook in group.get('hooks', []):
            if 'localhost:19418' in hook.get('command', ''):
                already_installed = True
                break

if already_installed:
    print('  Hooks already installed, skipping')
    sys.exit(0)

# Merge: append our hooks to existing hook arrays
if 'hooks' not in settings:
    settings['hooks'] = {}

for key, value in new_hooks.items():
    if key in settings['hooks']:
        settings['hooks'][key].extend(value)
    else:
        settings['hooks'][key] = value

with open(settings_path, 'w') as f:
    json.dump(settings, f, indent=2)

print('  Merged notification hooks into $CLAUDE_SETTINGS')
" || {
    echo "  Error: Failed to merge hooks. Add them manually from $HOOKS_FILE"
  }
fi

echo ""
echo "=== Done! ==="
echo ""

if [ "$IS_MAC" = true ]; then
  # Quick test
  sleep 1
  printf '{"message":"claude-notify installed","sound":"Pop","folder":"test","ssh":false}' \
    | curl -s -m 2 -X POST -H 'Content-type: application/json' -d @- http://localhost:19418 || true
  echo "You should see a test notification now."
  echo ""
  echo "For SSH devbox notifications, see: https://github.com/heygen-com/claude-notify#ssh-devbox-setup"
else
  echo "Hooks installed. Make sure your Mac has the notify server running"
  echo "and a persistent SSH tunnel. See: https://github.com/heygen-com/claude-notify#ssh-devbox-setup"
fi
