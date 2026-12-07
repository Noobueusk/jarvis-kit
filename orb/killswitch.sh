#!/bin/sh
# Jarvis killswitch.  killswitch.sh kill  -> orb, voice and ⌘J/⌘T hotkeys shut down until launch
#                     killswitch.sh launch -> bring everything back
d="$HOME/.claude/orb"
case "$1" in
  kill)
    touch "$d/killed"
    pkill -x ClaudeOrb; pkill -x say; pkill -x jvoice
    pkill -f orb/fishsay.py; pkill -f orb/kokorosay.py; pkill -f orb/kokoro/; pkill -f orb/last-reply; pkill -f orb/discord/bot.py
    echo "KILLSWITCH ENGAGED: orb, voice and hotkeys are off. Send /launch to restore." ;;
  launch)
    rm -f "$d/killed"
    printf idle > "$d/state"
    pgrep -qx ClaudeOrb || open -g "$d/ClaudeOrb.app"
    echo "JARVIS ONLINE: orb, voice and hotkeys restored." ;;
  *) [ -f "$d/killed" ] && echo killed || echo online ;;
esac
exit 0
