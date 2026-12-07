#!/bin/sh
# Start the Jarvis Discord bot if it is configured and not already running (called by the orb).
d="$HOME/.claude/orb"
[ -f "$d/discord/config.json" ] && [ -x "$d/discord/venv/bin/python" ] && [ ! -f "$d/killed" ] || exit 0
# keep the Mac awake while on power so Jarvis stays reachable from Discord (screen may still sleep)
orb=$(pgrep -x ClaudeOrb | head -1); [ -n "$orb" ] && ! pgrep -f "caffeinate -s -w" >/dev/null && nohup caffeinate -s -w "$orb" >/dev/null 2>&1 &
pgrep -f "orb/discord/bot.py" >/dev/null && exit 0
nohup "$d/discord/venv/bin/python" "$d/discord/bot.py" >>"$d/discord/bot.log" 2>&1 &
