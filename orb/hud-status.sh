#!/bin/sh
# Live status for the full-screen HUD, as one line of JSON.
d="$HOME/.claude/orb"; c="$d/voice.conf"
g() { sed -n "s/^$1=//p" "$c" | head -1; }
f() { [ -e "$1" ] && echo true || echo false; }
p() { pgrep -f "$1" >/dev/null && echo true || echo false; }
[ "$(cat "$d/wallpaper-mode" 2>/dev/null)" = dark ] && wpd=true || wpd=false
load=$(sysctl -n vm.loadavg | awk '{print $2}'); ncpu=$(sysctl -n hw.ncpu)
cpu=$(awk -v l="$load" -v n="$ncpu" 'BEGIN{v=l/n*100; if(v>100)v=100; printf "%d", v}')
mem=$(memory_pressure 2>/dev/null | awk -F': ' '/free percentage/{gsub("%","",$2); print 100-$2}')
bat=$(pmset -g batt | grep -o '[0-9]*%' | head -1 | tr -d %); chg=$(pmset -g batt | grep -q 'AC Power' && echo true || echo false)
up=$(uptime | sed 's/.*up \([^,]*\),.*/\1/' | xargs)
printf '{"muted":%s,"speak":"%s","show":"%s","kvoice":"%s","kfx":"%s","engine":"%s","orbHidden":%s,"orbPinned":%s,"bot":%s,"inCall":%s,"discordSetup":%s,"kokoro":%s,"darkWp":%s,"cpu":%s,"mem":%s,"bat":"%s","charging":%s,"uptime":"%s","killed":%s,"persona":%s}\n' \
  "$(f "$d/voice-off")" "$(g speak)" "$(g show)" "$(g kokoro_voice)" "$(g kokoro_effects)" "$(g engine)" \
  "$(f "$d/orb-hidden")" "$(f "$d/orb-always")" "$(p orb/discord/bot.py)" "$(f "$d/discord/in-call")" "$(f "$d/discord/config.json")" \
  "$(p orb/kokoro/kserver.py)" "$wpd" "${cpu:-0}" "${mem:-0}" "${bat:-}" "$chg" "$up" "$(f "$d/killed")" \
  "$(grep -qi jarvis "$HOME/.claude/CLAUDE.md" "$d/../CLAUDE.md" 2>/dev/null && echo true || echo false)"
