# claude-notify

macOS notification system for Claude Code. Shows banner notifications with sound when Claude Code finishes or needs input, with click-to-switch to the correct Cursor window.

## Repo Structure

```
server/
  claude-notify-server.py       Python HTTP server (port 19418) → terminal-notifier
  switch-cursor-window.sh       AppleScript to find and raise specific Cursor window
  com.claude.notify-server.plist  launchd plist for auto-starting the server
  com.claude.ssh-tunnel.plist     launchd plist for persistent SSH reverse tunnel
hooks/
  local-mac.json                Hook templates for local Mac Claude Code
  ssh-devbox.json               Hook templates for SSH devbox Claude Code
install.sh                      Setup script
```

## Architecture

### Local Mac
```
Claude Code hook → printf JSON | curl localhost:19418 → notify server → terminal-notifier → macOS banner
Click banner → switch-cursor-window.sh → AppleScript AXRaise → correct Cursor window raised
```

### SSH Devbox
```
Claude Code hook → curl localhost:19418 → SSH reverse tunnel → Mac notify server → terminal-notifier → macOS banner
Click banner → switch-cursor-window.sh → AppleScript AXRaise → correct Cursor window raised
```

## Key Design Decisions

- **Port 19418**: Uncommon port to avoid collisions
- **terminal-notifier over osascript**: osascript's "Script Editor" needs notification permissions that are hard to enable. terminal-notifier works out of the box
- **AppleScript AXRaise for window switching**: VS Code's `workbench.action.focusWindow` can't raise windows at the OS level. AppleScript is the only reliable way to raise a specific window of the same app
- **Local/SSH-aware window matching**: Search by folder name AND presence/absence of "[SSH" in window title to avoid collisions between local and SSH windows with the same folder name
- **Persistent SSH tunnel via launchd**: Cursor's SSH client doesn't support RemoteForward. A separate always-on tunnel is needed
- **`|| true` on devbox hooks**: Fails silently if tunnel is down
- **`-m 2` timeout on curl**: Prevents hooks from blocking Claude Code
- **printf | curl** (local hooks): Avoids shell quoting nightmares with JSON in JSON

## POST API

```
POST http://localhost:19418
Content-Type: application/json

{
  "message": "Claude Code finished (code2)",  // notification body
  "sound": "Pop",                              // macOS sound name
  "folder": "code2",                           // folder name for window matching
  "ssh": false                                 // true = match window with [SSH, false = match without
}
```

## What Doesn't Work (things we tried)

- **VS Code extension notifications**: Only show inside Cursor, not when in other apps
- **VS Code extension `focusWindow`**: Can't raise windows at OS level, only gives internal focus
- **VS Code webview Notification API**: Creates visible panel that disrupts the UI layout
- **osascript `display notification`**: Requires "Script Editor" notification permissions that most users don't have enabled
- **`-activate` flag on terminal-notifier**: Brings Cursor to front but raises the LAST ACTIVE window, not the target window
- **`open -a Cursor`**: Same as -activate, raises last active window
- **Workspace-path matching via extension**: Extension can match workspace path uniquely but can't do OS-level window raising
- **Cursor SSH RemoteForward**: Cursor's SSH client ignores RemoteForward in ~/.ssh/config
