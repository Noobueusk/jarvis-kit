#!/usr/bin/env python3
"""Add or remove the Jarvis hooks in ~/.claude/settings.json without touching anything else.
   hooks.py add | remove     (a backup is written next to settings.json first)"""
import json, os, shutil, sys, time
P = os.path.expanduser("~/.claude/settings.json")
STOP = ("pkill -x say; pkill -x jvoice; pkill -f orb/fishsay.py; pkill -f orb/kokorosay.py; "
        "printf '{\"stop\":1}' | nc -U -w1 ~/.claude/orb/kokoro.sock >/dev/null 2>&1; pkill -f orb/last-reply; exit 0")
WANT = {
    "UserPromptSubmit": [(None, ["~/.claude/orb/killhook.py", "~/.claude/orb/orb.sh working"]), (None, [STOP]), (None, ["~/.claude/orb/turn.py"])],
    "PreToolUse": [("*", ["~/.claude/orb/killhook.py", "~/.claude/orb/orb.sh tool"])],
    "Notification": [(None, ["~/.claude/orb/orb.sh waiting"])],
    "Stop": [(None, ["~/.claude/orb/orb.sh idle"]), (None, ["~/.claude/orb/speak.py"])],
    "SessionEnd": [(None, ["~/.claude/orb/orb.sh idle"])],
}
def ours(cmd): return "~/.claude/orb/" in cmd or "orb/kokorosay.py" in cmd

mode = sys.argv[1] if len(sys.argv) > 1 else "add"
cfg = {}
if os.path.exists(P):
    with open(P) as f: cfg = json.load(f)
    shutil.copy(P, P + ".bak-jarvis-" + time.strftime("%Y%m%d%H%M%S"))
hooks = cfg.setdefault("hooks", {})
# always strip our old entries first, so running add twice never duplicates
for ev in list(hooks):
    groups = []
    for g in hooks[ev]:
        g["hooks"] = [h for h in g.get("hooks", []) if not ours(h.get("command", ""))]
        if g["hooks"]: groups.append(g)
    if groups: hooks[ev] = groups
    else: del hooks[ev]
if mode == "add":
    for ev, groups in WANT.items():
        for matcher, cmds in groups:
            g = {"hooks": [{"type": "command", "command": c} for c in cmds]}
            if matcher: g = {"matcher": matcher, **g}
            hooks.setdefault(ev, []).append(g)
if not hooks: cfg.pop("hooks", None)
os.makedirs(os.path.dirname(P), exist_ok=True)
with open(P, "w") as f: json.dump(cfg, f, indent=2)
print(("Added" if mode == "add" else "Removed") + " Jarvis hooks in " + P)
