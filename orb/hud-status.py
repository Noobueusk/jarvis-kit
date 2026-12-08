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
# ---- vitals: CPU, thermal, network, storage
cpu = 0.0
for x in run("ps", "-A", "-o", "%cpu").split()[1:]:
    try: cpu += float(x.replace(",", "."))
    except ValueError: pass
cpu = min(100, int(cpu / ncpu))
thermal = read("thermal", "nominal") or "nominal"          # written by the orb app (ProcessInfo.thermalState)
rx = tx = 0
for line in run("netstat", "-ib").splitlines():
    c = line.split()
    if len(c) >= 10 and c[0].startswith("en") and c[2].startswith("<Link"):
        try: rx += int(c[6]); tx += int(c[9])
        except ValueError: pass
now = time.time(); down = up_ = 0
try:
    t0, r0, x0 = map(float, read("net-prev").split())
    if 0 < now - t0 < 30 and rx >= r0 and tx >= x0: down, up_ = int((rx - r0) / (now - t0)), int((tx - x0) / (now - t0))
except ValueError: pass
try: open(os.path.join(D, "net-prev"), "w").write(f"{now} {rx} {tx}")
except OSError: pass
st = os.statvfs("/System/Volumes/Data" if os.path.isdir("/System/Volumes/Data") else "/")
dtotal, dfree = st.f_blocks * st.f_frsize, st.f_bavail * st.f_frsize
lowdisk = dfree < 20e9 or dfree / dtotal < 0.10
cs = os.path.join(D, "caches-size")                         # reclaimable cache size, refreshed every 30 min in the background
if not os.path.exists(cs) or now - os.path.getmtime(cs) > 1800:
    subprocess.Popen(["/bin/sh", "-c", 'du -sk "$HOME/Library/Caches" "$HOME/Library/Logs" 2>/dev/null | awk \'{s+=$1} END {print s*1024}\' > "$HOME/.claude/orb/caches-size"'],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try: caches = int(read("caches-size", "0") or 0)
except ValueError: caches = 0
lastclean = read("cleanup-last")
awake, awakeUntil = False, 0                                # keep-awake (caffeinate started by hud-action.sh awake)
try:
    pid, until = map(int, read("awake").split())
    awake = "caffeinate" in run("ps", "-p", str(pid), "-o", "comm="); awakeUntil = until if awake else 0
except ValueError: pass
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
    "muted": f("voice-off"), "speak": conf.get("speak", "voice-only"), "spoken": conf.get("spoken", "summary"), "show": conf.get("show", "orb-only"),
    "kvoice": conf.get("kokoro_voice", ""), "kfx": conf.get("kokoro_effects", "on"), "engine": conf.get("engine", "local"),
    "orbHidden": f("orb-hidden"), "orbPinned": f("orb-always"),
    "bot": "orb/discord/bot.py" in procs, "inCall": f("discord/in-call"), "discordSetup": f("discord/config.json"),
    "kokoro": "orb/kokoro/kserver.py" in procs, "darkWp": read("wallpaper-mode") == "dark",
    "cpu": cpu, "thermal": thermal, "netDown": down, "netUp": up_,
    "diskTotal": dtotal, "diskFree": dfree, "lowDisk": lowdisk, "caches": caches, "lastClean": lastclean, "autoclean": f("autoclean-on"), "awake": awake, "awakeUntil": awakeUntil, "lidAwake": "SleepDisabled\t\t1" in run("pmset", "-g"), "mem": 100 - int(m.group(1)) if m else 0,
    "bat": bm.group(1) if bm else "", "charging": "AC Power" in batt, "uptime": up.group(1).strip() if up else "",
    "killed": f("killed"), "persona": "jarvis" in (read("../CLAUDE.md").lower()),
    "theme": read("hud-theme", "jarvis") or "jarvis",
    "wake": f("wake-on"), "gestures": f("gestures-on"), "presence": f("presence-on"), "startup": f("startup-on"),
    "briefing": conf.get("briefing", "off") == "on", "btime": conf.get("briefing_time", "07:30"),
    "workApps": conf.get("work_apps", "Claude"),
    "weather": weather, "cal": cal, "music": music,
}))
