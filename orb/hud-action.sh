#!/bin/sh
# Actions from the full-screen HUD.  Usage: hud-action.sh <action> [value]
d="$HOME/.claude/orb"; c="$d/voice.conf"
setconf() { grep -q "^$1=" "$c" && sed -i '' "s|^$1=.*|$1=$2|" "$c" || echo "$1=$2" >> "$c"; }
case "$1" in
  mute)      if [ "$2" = on ]; then touch "$d/voice-off"; else rm -f "$d/voice-off"; fi ;;
  speak)     case "$2" in voice-only|always) setconf speak "$2";; esac ;;
  show)      case "$2" in orb-only|always) setconf show "$2";; esac ;;
  kvoice)    case "$2" in am_michael|am_fenrir|am_puck|bm_george|bm_lewis|bm_daniel|bm_fable) setconf kokoro_voice "$2";; esac ;;
  spoken)    case "$2" in summary|full) setconf spoken "$2";; esac ;;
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
  say)       [ -f "$d/voice-off" ] || [ -f "$d/killed" ] || [ -z "$2" ] && exit 0
    if [ "$(sed -n 's/^engine=//p' "$c")" = kokoro ] && [ -x "$d/kokoro/venv/bin/python" ]; then
      v=$(sed -n 's/^kokoro_voice=//p' "$c"); s=$(sed -n 's/^kokoro_speed=//p' "$c"); fx=$(sed -n 's/^kokoro_effects=//p' "$c")
      p=$(sed -n 's/^pitch=//p' "$c"); sh=$(sed -n 's/^shimmer=//p' "$c"); r=$(sed -n 's/^room=//p' "$c")
      "$d/kokoro/venv/bin/python" "$d/kokorosay.py" "$2" "${v:-am_michael}" "${s:-1.05}" "${fx:-on}" "${p:-0}" "${sh:-0}" "${r:-0}" Daniel >/dev/null 2>&1 &
    else say "$2" & fi ;;
  theme)     case "$2" in jarvis|ironman|stealth|ultron) printf %s "$2" > "$d/hud-theme";; esac ;;
  weather)   f="$d/weather.txt"                       # cached for 25 min; wttr.in guesses your city from your IP
    if [ "$2" = force ] || [ ! -f "$f" ] || [ -n "$(find "$f" -mmin +25 2>/dev/null)" ]; then
      ( w=$(curl -fsS -m 8 "https://wttr.in/?format=%C|%t|%f|%h|%l" 2>/dev/null) && case "$w" in *"|"*) printf %s "$w" > "$f";; esac ) &
    fi ;;
  wake|gestures|presence) if [ "$2" = on ]; then touch "$d/$1-on"; else rm -f "$d/$1-on"; fi ;;
  startup)   la="$HOME/Library/LaunchAgents/local.claude.orb.login.plist"
    if [ "$2" = on ]; then
      mkdir -p "$HOME/Library/LaunchAgents"; touch "$d/startup-on"
      cat > "$la" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.claude.orb.login</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-g</string><string>$d/ClaudeOrb.app</string><string>--args</string><string>--login</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
PL
    else rm -f "$d/startup-on" "$la"; fi ;;
  briefing)  case "$2" in on|off) setconf briefing "$2";; esac ;;
  btime)     echo "$2" | grep -Eq '^([01][0-9]|2[0-3]):[0-5][0-9]$' && setconf briefing_time "$2" ;;
  music)     case "$2" in playpause) cmd=playpause;; next) cmd="next track";; previous) cmd="previous track";; *) exit 0;; esac
    osascript -e "if application \"Spotify\" is running then
      tell application \"Spotify\" to $cmd
    else if application \"Music\" is running then
      tell application \"Music\" to $cmd
    end if" >/dev/null 2>&1 ;;
  routine)
    dockhide() { osascript -e "tell application \"System Events\" to set autohide of dock preferences to $1" >/dev/null 2>&1 \
                 || { defaults write com.apple.dock autohide -bool "$1"; killall Dock; }; }
    case "$2" in
      filming) [ -f "$d/dock-before" ] || defaults read com.apple.dock autohide > "$d/dock-before" 2>/dev/null || echo 0 > "$d/dock-before"
               "$0" wallpaper dark; dockhide true ;;
      work|normal) "$0" wallpaper normal
               if [ -f "$d/dock-before" ]; then [ "$(cat "$d/dock-before")" = 1 ] && dockhide true || dockhide false; rm -f "$d/dock-before"; fi
               if [ "$2" = work ]; then apps=$(sed -n 's/^work_apps=//p' "$c"); [ -n "$apps" ] || apps=Claude
                 echo "$apps" | tr ',' '\n' | while read -r a; do [ -n "$a" ] && open -a "$a" 2>/dev/null; done; fi ;;
    esac ;;
  protocol)  sfx="$d/hud/sfx"
    case "$2" in
      party)    afplay "$sfx/party.wav" & ;;
      lockdown) afplay "$sfx/alarm.wav" & ( sleep 7; pmset displaysleepnow ) & ;;
      stealth)  afplay "$sfx/powerdown.wav" & ( sleep 4; touch "$d/voice-off" ) & ;;
      reset)    rm -f "$d/voice-off"; afplay "$sfx/powerup.wav" & "$0" wallpaper normal ;;
      ultron)   afplay "$sfx/glitch.wav" & ;;
      *)        afplay "$sfx/powerup.wav" & ;;
    esac ;;
  textme)    [ -n "$2" ] && "$d/textme.sh" "$2" ;;
  github)    open "https://github.com/Noobueusk/jarvis-kit" ;;
  claude)    open -a Claude ;;
  folder)    open "$d" ;;
  voiceconf) open -t "$c" ;;
  cleanup)                                     # clears app caches + logs only (they rebuild themselves); never touches your files
    vol=/System/Volumes/Data; [ -d "$vol" ] || vol=/
    b=$(df -k "$vol" | awk 'NR==2{print $4}')
    find "$HOME/Library/Caches" "$HOME/Library/Logs" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
    a=$(df -k "$vol" | awk 'NR==2{print $4}'); freed=$(( (a - b) * 1024 )); [ "$freed" -lt 0 ] && freed=0
    echo "$(date +%Y-%m-%d)|$freed" > "$d/cleanup-last"; echo 0 > "$d/caches-size"
    mb=$(( freed / 1048576 ))
    if [ "$mb" -ge 1024 ]; then amt="$(( mb / 1024 )).$(( mb % 1024 * 10 / 1024 )) gigabytes"; else amt="$mb megabytes"; fi
    [ "$2" = auto ] && msg="Monthly maintenance complete, sir. I cleared $amt of caches." || msg="Cleanup complete, sir. $amt reclaimed."
    sh "$0" say "$msg" ;;
  awake)                                       # keep the Mac awake: on = until turned off, <minutes> = timer, off = allow sleep
    if [ -f "$d/awake" ]; then kill "$(cut -d' ' -f1 "$d/awake")" 2>/dev/null; rm -f "$d/awake"; fi
    case "$2" in
      off) ;;
      on|"") nohup /usr/bin/caffeinate -dims >/dev/null 2>&1 & echo "$! 0" > "$d/awake" ;;
      *[!0-9]*) ;;
      *) nohup /usr/bin/caffeinate -dims -t $(( $2 * 60 )) >/dev/null 2>&1 & echo "$! $(( $(date +%s) + $2 * 60 ))" > "$d/awake" ;;
    esac ;;
  selftest)  /usr/bin/python3 "$d/selftest.py" --speak > "$d/selftest-last.txt" 2>&1 ;;
  autoclean) if [ "$2" = on ]; then touch "$d/autoclean-on"; else rm -f "$d/autoclean-on"; fi ;;
esac
exit 0
