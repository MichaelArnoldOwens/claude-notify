# How claude-notify Works — Full Technical Breakdown

## The Problem

You have multiple Claude Code sessions running simultaneously (local Mac + SSH devbox), and you need to know when any of them finishes or needs input — even when you're in a different app or different Cursor window.

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                      Your Mac                           │
│                                                         │
│  ┌──────────────┐    ┌──────────────────┐               │
│  │ Local Claude  │───>│ Hook: printf |   │               │
│  │ Code session  │    │ curl localhost   │               │
│  └──────────────┘    │ :19418           │               │
│                      └────────┬─────────┘               │
│                               │                         │
│                               ▼                         │
│                      ┌──────────────────┐               │
│                      │  Notify Server   │               │
│                      │  (Python, :19418)│               │
│                      └────────┬─────────┘               │
│                               │                         │
│                               ▼                         │
│                      ┌──────────────────┐               │
│                      │terminal-notifier │──> macOS      │
│                      │  -sound Pop      │    banner     │
│                      │  -execute switch │               │
│                      └──────────────────┘               │
│                               │                         │
│                          click banner                   │
│                               │                         │
│                               ▼                         │
│                      ┌──────────────────┐               │
│                      │switch-cursor-    │──> AppleScript│
│                      │window.sh         │    AXRaise    │
│                      └──────────────────┘               │
└─────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────┐
│                     SSH Devbox                          │
│                                                         │
│  ┌──────────────┐    ┌──────────────────┐               │
│  │ Devbox Claude │───>│ Hook: curl       │               │
│  │ Code session  │    │ localhost:19418  │               │
│  └──────────────┘    └────────┬─────────┘               │
│                               │                         │
│                     localhost:19418                      │
│                     (reverse tunnel)                     │
└───────────────────────┬─────────────────────────────────┘
                        │
              SSH tunnel (launchd)
              ssh -N -R 19418:localhost:19418
                        │
                        ▼
                  Mac localhost:19418
                  (same notify server)
```

## Layer 1: Claude Code Hooks

Claude Code has a hook system in `~/.claude/settings.json`. Two events:
- **Stop** — fires when Claude finishes responding
- **Notification** — fires when Claude needs user input

Each hook runs a shell command. Our hook does:

```bash
printf '{"message":"Claude Code finished (%s)","sound":"Pop","folder":"%s","ssh":false}' \
  "$(basename "$PWD")" "$(basename "$PWD")" \
  | curl -s -m 2 -X POST -H 'Content-type: application/json' -d @- http://localhost:19418
```

Why `printf | curl` instead of inline JSON? Because the hook command lives inside a JSON string in `settings.json`. Nesting JSON-with-quotes inside JSON-with-quotes is a quoting nightmare. `printf` generates the JSON cleanly, pipes it to `curl` via `-d @-` (read body from stdin).

The `&) &` wrapper runs everything in the background so it doesn't block Claude Code.

## Layer 2: Notify Server

A 40-line Python HTTP server on port 19418. Receives the POST, extracts fields, calls `terminal-notifier`:

```python
subprocess.Popen([
    "terminal-notifier",
    "-title", "Claude Code",
    "-message", msg,          # "Claude Code finished (code2)"
    "-sound", sound,          # "Pop"
    "-execute", f'{SWITCH_SCRIPT} "{folder}" {"ssh" if is_ssh else "local"}',
])
```

Key flags:
- `-sound Pop` — plays the macOS Pop sound
- `-execute <command>` — runs a shell command when the user clicks the notification banner

Why a server instead of calling `terminal-notifier` directly from the hook? Two reasons:
1. **SSH devbox can't run `terminal-notifier`** — it's macOS-only. The server runs on the Mac, reachable via tunnel.
2. **Unified code path** — both local and SSH hooks POST to the same server. One place to configure notification behavior.

The server runs via **launchd** (`com.claude.notify-server.plist`) so it auto-starts on login and restarts if it crashes.

## Layer 3: SSH Reverse Tunnel

Cursor's SSH client ignores `RemoteForward` in `~/.ssh/config` ([confirmed bug](https://forum.cursor.com/t/ports-forwarding-is-not-working/102081/3)). So we run a persistent tunnel separately:

```bash
ssh -N -R 19418:localhost:19418 devbox
```

- `-N` — no remote command, just the tunnel
- `-R 19418:localhost:19418` — remote port 19418 forwards to Mac's localhost:19418

This means when the devbox runs `curl localhost:19418`, the traffic tunnels through SSH to the Mac's notify server.

This also runs via **launchd** with `KeepAlive` and `ServerAliveInterval=30` so it reconnects automatically if the connection drops.

## Layer 4: Window Switching (the hardest part)

When you click the notification banner, `terminal-notifier`'s `-execute` flag runs `switch-cursor-window.sh`. This script uses AppleScript to find and raise the correct Cursor window.

**The problem:** When you have multiple Cursor windows, how do you raise the right one?

### What we tried and failed

| Approach | Why it failed |
|----------|---------------|
| `open -a Cursor` | Brings Cursor to front but raises the LAST ACTIVE window, not the target |
| `-activate` flag | Same — activates the app, not a specific window |
| VS Code `focusWindow` command | Can't do OS-level window raising. Only gives internal focus, doesn't change z-order |
| VS Code webview Notification API | Creates a visible panel tab that disrupts the UI |
| Workspace-path matching via extension | Extension can identify the right window but can't raise it at the OS level |
| `osascript display notification` | Requires "Script Editor" notification permissions that most users don't have enabled |

### What works

AppleScript `AXRaise` — the only way to raise a specific window of an already-active app on macOS:

```applescript
tell application "System Events" to tell process "Cursor"
  set frontmost to true           -- bring Cursor to front (needed from other apps)
  repeat with w in windows
    if name of w contains "code2" and name of w does not contain "[SSH" then
      perform action "AXRaise" of w  -- raise THIS specific window
      return
    end if
  end repeat
end tell
```

### The collision problem

Local window `code2` and SSH window `code2 [SSH: devbox]` both contain "code2". If you search for just "code2", AppleScript finds the first match (wrong window).

**The fix:** Local/SSH-aware matching:
- Local notifications: match folder name AND `does not contain "[SSH"`
- SSH notifications: match folder name AND `contains "[SSH"`

The `ssh` boolean in the POST body controls which branch the script takes.

## Layer 5: Sound

`terminal-notifier`'s `-sound Pop` plays the macOS Pop sound. We initially had BOTH `afplay` in the hook AND `-sound` in terminal-notifier, causing double sounds. Removed `afplay`, kept terminal-notifier as the single sound source.

## Why port 19418?

Initially used 8765 (common). Changed to 19418 (obscure) to avoid collisions with other dev tools. The number is arbitrary.

## Failure modes

Everything is designed to fail silently:
- **Tunnel down:** devbox curl times out in 2s (`-m 2`), `|| true` suppresses errors
- **Server down:** curl fails, no notification, Claude Code continues unblocked
- **Wrong window title:** AppleScript finds no match, falls back to just bringing Cursor to front
- **No terminal-notifier:** install.sh skips the server setup
