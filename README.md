# claude-notify

macOS notification system for Claude Code. Get notified when Claude Code finishes or needs input — even when you're in another app or another Cursor window.

**Features:**
- macOS banner notification visible from any app
- Pop sound alert
- Click the banner to switch to the correct Cursor window
- Works with multiple local Cursor windows
- Works with SSH devbox via reverse tunnel

## Quick Start (Local Mac)

### Prerequisites

```bash
brew install terminal-notifier
```

### Install

```bash
git clone git@github.com:heygen-com/claude-notify.git ~/claude-notify
chmod +x ~/claude-notify/install.sh
~/claude-notify/install.sh
```

### Add hooks to Claude Code

Copy the hooks from `hooks/local-mac.json` into your `~/.claude/settings.json`. If you already have a `hooks` section, merge them.

### Test

```bash
curl -s -X POST -H 'Content-type: application/json' \
  -d '{"message":"Test notification","sound":"Pop","folder":"test","ssh":false}' \
  http://localhost:19418
```

You should see a macOS banner notification. Click it to bring Cursor to front.

---

## tmux Setup

If you run Claude Code inside tmux, clicking the notification banner will switch to the correct tmux pane and raise your terminal app.

### How it works

When a hook fires, the command captures two pieces of state from the running pane:

- **Socket path** — from `$TMUX` (set automatically by tmux), e.g. `/private/tmp/tmux-501/default`
- **Pane target** — from `tmux display-message -p '#{session_name}:#{window_index}.#{pane_index}'`, e.g. `main:1.2`

These are sent to the notify server. When you click the banner, `switch-tmux-pane.sh` runs:
1. `tmux -S <socket> switch-client -t <target>` — switches to the exact pane
2. AppleScript activates the terminal app (iTerm2, Terminal, Alacritty, or kitty)

### Install

Run the standard installer — it will detect tmux or ask whether you use it:

```bash
~/claude-notify/install.sh
```

To install the tmux hooks manually, copy `hooks/local-mac-tmux.json` into `~/.claude/settings.json` instead of `hooks/local-mac.json`.

### Test

From inside a tmux session:

```bash
SOCK=$(printf '%s' "$TMUX" | cut -d, -f1)
TARGET=$(tmux display-message -p '#{session_name}:#{window_index}.#{pane_index}')
curl -s -X POST -H 'Content-type: application/json' \
  -d "{\"message\":\"test\",\"sound\":\"Pop\",\"tmux_socket\":\"$SOCK\",\"tmux_target\":\"$TARGET\"}" \
  http://localhost:19418
```

Click the banner — it should switch to the current pane and raise your terminal app.

### Limitations

- The terminal app is raised by process name, not by window. If you have multiple terminal windows open, macOS will raise the most-recently-used one. This is the same limitation as the Cursor switcher when zero windows match.
- Clicking the banner only works from **outside** your terminal app (macOS limitation — notification clicks cannot raise a specific window of the already-focused app).

---

## SSH Devbox Setup

This lets Claude Code running on your SSH devbox send notifications to your Mac.

### How it works

```
Devbox CC hook → curl localhost:19418 → SSH reverse tunnel → Mac notify server → macOS banner
```

### Step 1: Persistent SSH tunnel (on your Mac)

Cursor's SSH client doesn't support `RemoteForward`, so we need a persistent tunnel.

1. Edit `server/com.claude.ssh-tunnel.plist` — replace `SSH_HOST_PLACEHOLDER` with your SSH config host alias (e.g., `devbox`)
2. Install it:

```bash
cp ~/claude-notify/server/com.claude.ssh-tunnel.plist ~/Library/LaunchAgents/
launchctl load ~/Library/LaunchAgents/com.claude.ssh-tunnel.plist
```

### Step 2: Install on devbox

```bash
git clone git@github.com:heygen-com/claude-notify.git ~/claude-notify
```

### Step 3: Devbox Claude Code hooks

Copy the hooks from `hooks/ssh-devbox.json` into `~/.claude/settings.json` on the devbox.

Key differences from local hooks:
- `"ssh": true` — tells the Mac to search for a window with "[SSH" in the title
- `|| true` — fails silently if the tunnel is down
- No sound playback (sound is handled by the Mac-side notify server)

### Step 4: Test from devbox

```bash
curl -s -m 2 -X POST -H 'Content-type: application/json' \
  -d '{"message":"Test from devbox","sound":"Pop","folder":"code2","ssh":true}' \
  http://localhost:19418
```

---

## Window Switching

Clicking the notification banner raises the correct Cursor window:

- **Local notifications**: Finds the window whose title contains the folder name but NOT "[SSH"
- **SSH notifications**: Finds the window whose title contains the folder name AND "[SSH"

This prevents collisions when you have both a local `code2` window and an SSH `code2 [SSH: devbox]` window.

### Banner duration

By default, macOS banners auto-dismiss after ~5 seconds. To make them **stay until you click/dismiss**:

**System Settings → Notifications → terminal-notifier → change "Banners" to "Alerts"**

### Unique window titles

For best results, give each Cursor window a unique name. If you use git worktrees with the `task` command, workspace files are named after the branch (e.g., `wenjun-feature-login.code-workspace` → window title includes "wenjun-feature-login").

### Quick manual switching

Bind a key to switch between Cursor windows:

```json
{ "key": "alt+`", "command": "workbench.action.switchWindow" }
```

---

## Troubleshooting

**No macOS banner:**
- `terminal-notifier` installed? → `brew install terminal-notifier`
- System Settings → Notifications → terminal-notifier → Banners enabled?
- Server running? → `lsof -iTCP:19418 -sTCP:LISTEN`
- Server logs: `cat /tmp/claude-notify-server.log`

**No banner from devbox:**
- Tunnel running? On devbox: `ss -tlnp | grep 19418`
- Tunnel logs on Mac: `cat /tmp/claude-ssh-tunnel.log`
- Restart tunnel: `launchctl unload ~/Library/LaunchAgents/com.claude.ssh-tunnel.plist && launchctl load ~/Library/LaunchAgents/com.claude.ssh-tunnel.plist`

**Banner click doesn't switch window:**
- Window title must contain the folder name
- Check: the folder name comes from `basename "$PWD"` where Claude Code runs
- For SSH: window title must also contain "[SSH"
- **Important:** Workspace files MUST be named after the branch slug (e.g., `wenjun-my-feature.code-workspace`, NOT `task.code-workspace`). If all workspace files are named `task.code-workspace`, every window has the same title and the switcher can't distinguish them. If you use the `task` CLI, make sure `cmd_open` creates `$(slug "$branch").code-workspace`. Rename any old `task.code-workspace` files in existing worktrees.
- Banner click only works from **outside Cursor** (Slack, Chrome, etc.). Within Cursor, use `Alt+`` to switch windows — this is a macOS limitation where notification clicks can't raise a specific window of the already-focused app.

**Two sounds playing:**
- Remove `afplay` from hooks if present — let `terminal-notifier` handle sound via `"sound":"Pop"`

---

## Uninstall

```bash
# Stop services
launchctl unload ~/Library/LaunchAgents/com.claude.notify-server.plist
launchctl unload ~/Library/LaunchAgents/com.claude.ssh-tunnel.plist

# Remove plists
rm ~/Library/LaunchAgents/com.claude.notify-server.plist
rm ~/Library/LaunchAgents/com.claude.ssh-tunnel.plist

# Remove hooks from ~/.claude/settings.json (manually)

# Remove repo
rm -rf ~/claude-notify
```
