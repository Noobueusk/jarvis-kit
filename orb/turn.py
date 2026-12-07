#!/usr/bin/env python3
"""UserPromptSubmit hook: decide whether this turn came from a ⌘J voice command.
If the orb just tagged a spoken message, mark the turn as a voice turn."""
import json, os, sys, time
D = os.path.expanduser("~/.claude/orb")
pending, turn = os.path.join(D, "voice-pending"), os.path.join(D, "voice-turn")
orbturn = os.path.join(D, "orb-turn")
try: prompt = (json.load(sys.stdin).get("prompt") or "").strip()
except Exception: prompt = ""
# "/remove reply": hide the orb's yellow reply box (handled here, never sent to Claude)
if prompt.lower().strip(" .") in ("/remove reply", "/remove-reply", "/hide reply"):
    open(os.path.join(D, "hide-reply"), "w").close()
    print(json.dumps({"decision": "block", "reason": "Reply box hidden."}))
    sys.exit(0)
voice = False
from_orb = False
discord = False
discord_voice = False
try:
    said = open(pending, encoding="utf-8").read().strip()
    fresh = time.time() - os.path.getmtime(pending) < 30
    voice = fresh and (said == prompt or said in prompt or not prompt)
    from_orb = fresh and said.startswith("\x01typed-cmdt")      # only ⌘T replies pop up on the orb
    discord = fresh and said.startswith("\x01discord")
    discord_voice = fresh and said.startswith("\x01discord-voice")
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

# discord-turn: message came from the Jarvis Discord bot, so the reply goes back to Discord
dturn = os.path.join(D, "discord-turn")
if discord:
    open(dturn, "w").close()
else:
    try: os.remove(dturn)
    except OSError: pass
dvturn = os.path.join(D, "discord-voice-turn")
if discord_voice:
    open(dvturn, "w").close()
else:
    try: os.remove(dvturn)
    except OSError: pass
