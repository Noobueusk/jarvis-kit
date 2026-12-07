#!/bin/sh
# Send an iMessage to the number in voice.conf (imessage_to=).  Usage: textme.sh "message"
to=$(sed -n 's/^imessage_to=//p' "$HOME/.claude/orb/voice.conf" | tr -d ' ')
[ -n "$to" ] && [ -n "$1" ] || { echo "usage: textme.sh \"message\" (and set imessage_to= in voice.conf)"; exit 1; }
osascript - "$to" "$1" <<'AS'
on run argv
  tell application "Messages"
    set svc to 1st account whose service type = iMessage
    send (item 2 of argv) to participant (item 1 of argv) of svc
  end tell
end run
AS
