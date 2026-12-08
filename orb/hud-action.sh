#!/bin/sh
# Actions from the full-screen HUD.  Usage: hud-action.sh <action> [value]
d="$HOME/.claude/orb"; c="$d/voice.conf"
setconf() { grep -q "^$1=" "$c" && sed -i '' "s|^$1=.*|$1=$2|" "$c" || echo "$1=$2" >> "$c"; }
case "$1" in
  mute)      if [ "$2" = on ]; then touch "$d/voice-off"; else rm -f "$d/voice-off"; fi ;;
  speak)     case "$2" in voice-only|always) setconf speak "$2";; esac ;;
  show)      case "$2" in orb-only|always) setconf show "$2";; esac ;;
  kvoice)    case "$2" in am_michael|am_fenrir|am_puck|bm_george|bm_lewis|bm_daniel|bm_fable) setconf kokoro_voice "$2";; esac ;;
  kfx)       case "$2" in on|off) setconf kokoro_effects "$2";; esac ;;
  testvoice)
    v=$(sed -n 's/^kokoro_voice=//p' "$c"); s=$(sed -n 's/^kokoro_speed=//p' "$c"); fx=$(sed -n 's/^kokoro_effects=//p' "$c")
    p=$(sed -n 's/^pitch=//p' "$c"); sh=$(sed -n 's/^shimmer=//p' "$c"); r=$(sed -n 's/^room=//p' "$c")
    "$d/kokoro/venv/bin/python" "$d/kokorosay.py" "All systems online, sir. This is my current voice." "${v:-am_michael}" "${s:-1.05}" "${fx:-on}" "${p:-0}" "${sh:-0}" "${r:-0}" Daniel >/dev/null 2>&1 & ;;
  stopvoice) pkill -f orb/kokorosay.py; pkill -x say; pkill -f orb/last-reply ;;
  orb)       if [ "$2" = hide ]; then touch "$d/orb-hidden"; else rm -f "$d/orb-hidden"; touch "$d/orb-always"; fi ;;
  orbpin)    if [ "$2" = on ]; then touch "$d/orb-always"; else rm -f "$d/orb-always"; fi ;;
  leavecall) touch "$d/discord/leave-call" ;;
  botrestart) pkill -f orb/discord/bot.py; rm -f "$d/discord/in-call"; sleep 1; sh "$d/discord/run.sh" >/dev/null 2>&1 & ;;
  botstop)   pkill -f orb/discord/bot.py; rm -f "$d/discord/in-call" ;;
  wallpaper)                                   # dark = Jarvis filming wallpaper, anything else = put yours back
    if [ "$2" = dark ]; then
      img="$d/hud/jarvis-dark-wallpaper.png"
      [ "$(cat "$d/wallpaper-mode" 2>/dev/null)" = dark ] || "$d/bin/setwp" > "$d/wallpaper-before.txt"
      "$d/bin/setwp" "$img" && echo dark > "$d/wallpaper-mode"
    else
      f=$(head -1 "$d/wallpaper-before.txt" 2>/dev/null)
      [ -f "$f" ] && "$d/bin/setwp" "$f" && echo normal > "$d/wallpaper-mode"
    fi ;;
  textme)    [ -n "$2" ] && "$d/textme.sh" "$2" ;;
  github)    open "https://github.com/Noobueusk/jarvis-kit" ;;
  claude)    open -a Claude ;;
  folder)    open "$d" ;;
  voiceconf) open -t "$c" ;;
esac
exit 0
