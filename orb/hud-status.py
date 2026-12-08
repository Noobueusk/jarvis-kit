#!/usr/bin/env python3
"""Live status for the full-screen HUD, printed as one line of JSON (run every 2 s by the orb app)."""
import json, os, re, subprocess, time
D = os.path.expanduser("~/.claude/orb")
def f(n): return os.path.exists(os.path.join(D, n))
def run(*a, t=3):
    try: return subprocess.run(a, capture_output=True, text=True, timeout=t).stdout
    except Exception: return ""
def read(n, default=""):
    try: return open(os.path.join(D, n), encoding="utf-8").read().strip()
    except OSError: return default
conf = {}
for line in read("voice.conf").splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        k, v = line.split("=", 1); conf[k.strip()] = v.strip()
procs = run("ps", "-axo", "command")
ncpu = int(run("sysctl", "-n", "hw.ncpu") or 1)
load = float((run("sysctl", "-n", "vm.loadavg").split() or ["{", "0"])[1])
m = re.search(r"free percentage: (\d+)%", run("memory_pressure"))
batt = run("pmset", "-g", "batt")
bm = re.search(r"(\d+)%", batt)
up = re.search(r"up (.*?),\s+\d+ user", run("uptime"))
# weather cache: condition|temp|feels|humidity|location (refreshed by hud-action.sh weather)
w = read("weather.txt").split("|")
weather = {"cond": w[0], "temp": w[1].replace("+", ""), "feels": w[2].replace("+", ""), "hum": w[3], "loc": w[4].split(",")[0]} if len(w) >= 5 else None
if not f("weather.txt") or time.time() - os.path.getmtime(os.path.join(D, "weather.txt")) > 1500:
    subprocess.Popen(["/bin/sh", os.path.join(D, "hud-action.sh"), "weather"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try: cal = json.load(open(os.path.join(D, "calendar.json")))
except Exception: cal = {"granted": False, "events": []}
music = None
if "Spotify.app" in procs or "Music.app/Contents/MacOS/Music" in procs:
    out = run("osascript", "-e", '''
if application "Spotify" is running then
  tell application "Spotify" to if player state is not stopped then return "Spotify|" & (player state as text) & "|" & name of current track & "|" & artist of current track
end if
if application "Music" is running then
  tell application "Music" to if player state is not stopped then return "Music|" & (player state as text) & "|" & name of current track & "|" & artist of current track
end if
return ""''').strip().split("|")
    if len(out) >= 4: music = {"app": out[0], "state": out[1], "title": out[2], "artist": "|".join(out[3:])}
print(json.dumps({
    "muted": f("voice-off"), "speak": conf.get("speak", "voice-only"), "show": conf.get("show", "orb-only"),
    "kvoice": conf.get("kokoro_voice", ""), "kfx": conf.get("kokoro_effects", "on"), "engine": conf.get("engine", "local"),
    "orbHidden": f("orb-hidden"), "orbPinned": f("orb-always"),
    "bot": "orb/discord/bot.py" in procs, "inCall": f("discord/in-call"), "discordSetup": f("discord/config.json"),
    "kokoro": "orb/kokoro/kserver.py" in procs, "darkWp": read("wallpaper-mode") == "dark",
    "cpu": min(100, int(load / ncpu * 100)), "mem": 100 - int(m.group(1)) if m else 0,
    "bat": bm.group(1) if bm else "", "charging": "AC Power" in batt, "uptime": up.group(1).strip() if up else "",
    "killed": f("killed"), "persona": "jarvis" in (read("../CLAUDE.md").lower()),
    "theme": read("hud-theme", "jarvis") or "jarvis",
    "wake": f("wake-on"), "gestures": f("gestures-on"), "presence": f("presence-on"), "startup": f("startup-on"),
    "briefing": conf.get("briefing", "off") == "on", "btime": conf.get("briefing_time", "07:30"),
    "workApps": conf.get("work_apps", "Claude"),
    "weather": weather, "cal": cal, "music": music,
}))
