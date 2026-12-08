#!/usr/bin/env python3
"""Claude Code Stop hook: read Claude's final reply out loud with macOS `say`.
Settings: ~/.claude/orb/voice.conf  (voice=Daniel, rate=190, max_chars=900)
Mute: create ~/.claude/orb/voice-off   (delete it to unmute)"""
import json, os, re, subprocess, sys

D = os.path.expanduser("~/.claude/orb")
if os.path.exists(os.path.join(D, "killed")):
    sys.exit(0)

conf = {"voice": "Daniel", "rate": "190", "max_chars": "900", "speak": "voice-only"}
try:
    for line in open(os.path.join(D, "voice.conf")):
        if "=" in line and not line.strip().startswith("#"):
            k, v = line.split("=", 1); conf[k.strip()] = v.strip()
except OSError:
    pass


# pick the first installed voice from a comma-separated list
try:
    installed = subprocess.run(["say", "-v", "?"], capture_output=True, text=True).stdout
    names = {re.split(r"\s{2,}", l.strip())[0] for l in installed.splitlines() if l.strip()}
    wanted = [v.strip() for v in conf["voice"].split(",") if v.strip()]
    conf["voice"] = next((v for v in wanted if v in names), wanted[-1] if wanted else "Daniel")
except Exception:
    conf["voice"] = conf["voice"].split(",")[-1].strip() or "Daniel"

try:
    data = json.load(sys.stdin)
except Exception:
    data = {}

def final_reply_from_transcript(path):
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except OSError:
        return ""
    entries = []
    for l in lines:
        try: entries.append(json.loads(l))
        except Exception: pass
    # find the last real user prompt (not a tool result)
    start = 0
    for i, e in enumerate(entries):
        if e.get("type") != "user": continue
        c = (e.get("message") or {}).get("content")
        if isinstance(c, str) or (isinstance(c, list) and any(b.get("type") == "text" for b in c if isinstance(b, dict))):
            start = i
    final = []
    for e in entries[start + 1:]:
        if e.get("type") != "assistant": continue
        for b in (e.get("message") or {}).get("content") or []:
            if not isinstance(b, dict): continue
            if b.get("type") == "tool_use": final = []
            elif b.get("type") == "text" and b.get("text", "").strip(): final.append(b["text"])
    return "\n".join(final)

text = data.get("last_assistant_message") or ""
if not isinstance(text, str) or not text.strip():
    text = final_reply_from_transcript(data.get("transcript_path", ""))
# show the reply on the orb when the message was sent from the orb (⌘J / ⌘T)
# reply to a Discord message: hand it to the bot's outbox (it DMs the owner)
dturn = os.path.join(D, "discord-turn")
if os.path.exists(dturn):
    os.remove(dturn)
    if text.strip():
        import time as _t
        ob = os.path.join(D, "discord-outbox"); os.makedirs(ob, exist_ok=True)
        tmp = os.path.join(ob, ".tmp")
        open(tmp, "w", encoding="utf-8").write(text.strip())
        dv = os.path.join(D, "discord-voice-turn")
        ext = ".voice.txt" if os.path.exists(dv) else ".txt"
        if os.path.exists(dv): os.remove(dv)
        os.replace(tmp, os.path.join(ob, "reply-%d%s" % (_t.time() * 1000, ext)))

# (show=always in voice.conf: show every reply on the orb, wherever it was sent from)
orbturn = os.path.join(D, "orb-turn")
from_orb = os.path.exists(orbturn)
if from_orb: os.remove(orbturn)
if text.strip():                                     # the full-screen HUD shows every reply
    _h = os.path.join(D, "hud-reply.tmp")
    open(_h, "w", encoding="utf-8").write(text.strip()[:4000])
    os.replace(_h, os.path.join(D, "hud-reply.txt"))
if from_orb or conf.get("show", "orb-only") == "always":
    if text.strip():
        r = re.sub(r"```[a-z]*\n?", "", text)
        r = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", r)
        r = re.sub(r"[*`]", "", r)
        r = re.sub(r"^\s*#+\s*", "", r, flags=re.M)
        r = re.sub(r"^(\s*)[-*]\s+", r"\1• ", r, flags=re.M)
        tmp = os.path.join(D, "reply.tmp")
        open(tmp, "w", encoding="utf-8").write(r.strip()[:4000])
        os.replace(tmp, os.path.join(D, "reply.txt"))

if not text.strip():
    sys.exit(0)

if os.path.exists(os.path.join(D, "voice-off")):
    sys.exit(0)

# speak=voice-only: talk only when the message came from a ⌘J voice command
turn = os.path.join(D, "voice-turn")
if conf.get("speak", "voice-only") == "voice-only":
    if not os.path.exists(turn):
        sys.exit(0)
    os.remove(turn)

# speak a short summary, not the whole reply (voice.conf: spoken=summary|full)
try:
    sys.path.insert(0, D); from summary import spoken
    text = spoken(text, "on screen")
except Exception:
    pass

# make markdown speakable
t = re.sub(r"```.*?```", " (code shown on screen) ", text, flags=re.S)
t = re.sub(r"`([^`]*)`", r"\1", t)
t = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", t)          # [label](url) -> label
t = re.sub(r"https?://\S+", "the link", t)
t = re.sub(r"^\s*\|?[-:| ]+\|[-:| ]*$", "", t, flags=re.M)  # table rules
t = t.replace("|", ", ")
t = re.sub(r"^\s*#+\s*", "", t, flags=re.M)
t = re.sub(r"^\s*[-*•]\s+", "", t, flags=re.M)
t = re.sub(r"[*_~>#]", "", t)
t = t.replace("→", " to ").replace("&", " and ")
t = re.sub(r"[\U0001F300-\U0001FAFF☀-➿]", "", t)
t = re.sub(r"\n{2,}", ". ", t)
t = re.sub(r"\s+", " ", t).strip()

limit = int(conf.get("max_chars", "900") or 900)
if len(t) > limit:
    cut = t[:limit]
    cut = cut[: max(cut.rfind(". "), cut.rfind("? "), cut.rfind("! ")) + 1] or cut
    t = cut + " The rest is on screen."

for proc in ("say", "jvoice"):
    subprocess.run(["pkill", "-x", proc], stderr=subprocess.DEVNULL)
for pat in ("orb/fishsay.py", "orb/kokorosay.py", "orb/last-reply"):
    subprocess.run(["pkill", "-f", pat], stderr=subprocess.DEVNULL)
fx = conf.get("effects", "on").lower() != "off" and os.access(os.path.join(D, "bin", "jvoice"), os.X_OK)
if fx:
    # render with `say`, then play through the AI-voice effects
    out = os.path.join(D, "last-reply.aiff")
    script = ('say -v "$1" -r "$2" -o "$3" -- "$4" && "$5" "$3" "$6" "$7" "$8"')
    cmd = ["/bin/sh", "-c", script, "sh", conf["voice"], conf["rate"], out, t,
           os.path.join(D, "bin", "jvoice"), conf.get("pitch", "-150"),
           conf.get("shimmer", "22"), conf.get("room", "12")]
else:
    cmd = ["say", "-v", conf["voice"], "-r", conf["rate"], t]
# engine=fish: use the Fish Audio voice model, with the local voice as fallback
fish_id = conf.get("fish_voice", "").strip()
if conf.get("engine", "local") == "fish" and fish_id and os.path.exists(os.path.join(D, "fish.key")):
    cmd = [sys.executable, os.path.join(D, "fishsay.py"), t, fish_id, json.dumps(cmd)]
# engine=kokoro: natural neural voice on this Mac, Mac voice as fallback
if conf.get("engine", "local") == "kokoro" and os.path.exists(os.path.join(D, "kokoro", "ksay.py")):
    cmd = [sys.executable, os.path.join(D, "kokorosay.py"), t, conf.get("kokoro_voice", "am_michael"),
           conf.get("kokoro_speed", "1.0"), conf.get("kokoro_effects", "off"),
           conf.get("pitch", "-60"), conf.get("shimmer", "4"), conf.get("room", "8"), json.dumps(cmd)]
subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                 stderr=subprocess.DEVNULL, start_new_session=True)
