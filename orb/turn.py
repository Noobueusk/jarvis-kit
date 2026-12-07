#!/usr/bin/env python3
"""UserPromptSubmit hook: decide whether this turn came from a ⌘J voice command.
If the orb just tagged a spoken message, mark the turn as a voice turn."""
import json, os, sys, time
D = os.path.expanduser("~/.claude/orb")
pending, turn = os.path.join(D, "voice-pending"), os.path.join(D, "voice-turn")
orbturn = os.path.join(D, "orb-turn")
try: prompt = (json.load(sys.stdin).get("prompt") or "").strip()
except Exception: prompt = ""
voice = False
from_orb = False
try:
    said = open(pending, encoding="utf-8").read().strip()
    fresh = time.time() - os.path.getmtime(pending) < 30
    voice = fresh and (said == prompt or said in prompt or not prompt)
    from_orb = voice or (fresh and said.startswith("\x01typed"))
    os.remove(pending)
except OSError:
    pass
if voice:
    open(turn, "w").close()
else:
    try: os.remove(turn)
    except OSError: pass
# orb-turn: message came from the orb (⌘J or ⌘T), so show the reply on the orb
if from_orb:
    open(orbturn, "w").close()
else:
    try: os.remove(orbturn)
    except OSError: pass
# warm the Kokoro voice up while Claude is still thinking
if voice and not os.path.exists(os.path.join(D, "kokoro.sock")) and os.path.exists(os.path.join(D, "kokoro", "kserver.py")):
    import subprocess
    subprocess.Popen([os.path.join(D, "kokoro/venv/bin/python"), os.path.join(D, "kokoro/kserver.py")],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
