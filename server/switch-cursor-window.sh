#!/bin/bash
# Usage: switch-cursor-window.sh <folder_name> <local|ssh>
# Finds and raises the correct Cursor window using AppleScript.
# For SSH windows: matches folder name AND "[SSH" in title
# For local windows: matches folder name but NOT "[SSH" in title
FOLDER="${1:-}"
MODE="${2:-local}"

if [ -z "$FOLDER" ]; then
  open -a Cursor
  exit 0
fi

if [ "$MODE" = "ssh" ]; then
  # Match window containing folder name AND [SSH
  osascript \
    -e 'tell application "System Events" to tell process "Cursor"' \
    -e 'set frontmost to true' \
    -e 'repeat with w in windows' \
    -e "if name of w contains \"$FOLDER\" and name of w contains \"[SSH\" then" \
    -e 'perform action "AXRaise" of w' \
    -e 'return' \
    -e 'end if' \
    -e 'end repeat' \
    -e 'end tell'
else
  # Match window containing folder name but NOT [SSH
  osascript \
    -e 'tell application "System Events" to tell process "Cursor"' \
    -e 'set frontmost to true' \
    -e 'repeat with w in windows' \
    -e "if name of w contains \"$FOLDER\" and name of w does not contain \"[SSH\" then" \
    -e 'perform action "AXRaise" of w' \
    -e 'return' \
    -e 'end if' \
    -e 'end repeat' \
    -e 'end tell'
fi
