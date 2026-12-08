#!/usr/bin/env python3
"""Jarvis self-test: checks every part and says what's broken.

  selftest.py            print the full report
  selftest.py --speak    also say the one-line summary out loud
  selftest.py --line     print only the one-line summary
"""
import json, os, socket, subprocess, sys, time

D = os.path.expanduser("~/.claude/orb")
results = []          # (name, ok, detail)


def check(name):
    def wrap(fn):
        try:
            ok, detail = fn()
        except Exception as e:
            ok, detail = False, "check crashed: %s" % e
        results.append((name, ok, detail))
        return fn
    return wrap


def run(*a, t=5):
    try:
        return subprocess.run(a, capture_output=True, text=True, timeout=t).stdout
    except Exception:
        return ""


procs = run("ps", "-axo", "command")


def sock_alive(path):
    if not os.path.exists(path):
        return False
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(1)
    try:
        s.connect(path); return True
    except OSError:
        return False
    finally:
        s.close()


@check("Desktop orb")
def _():
    up = "ClaudeOrb.app/Contents/MacOS/ClaudeOrb" in procs
    return up, "running" if up else "not running. Run ~/.claude/orb/build.sh or log out and back in"


@check("Claude app")
def _():
    up = "/Claude.app/Contents/MacOS/Claude" in procs
    return up, "open" if up else "not open, so typed and spoken commands can't reach Claude"


@check("Hooks")
def _():
    try:
        h = json.load(open(os.path.expanduser("~/.claude/settings.json"))).get("hooks", {})
    except Exception:
        return False, "~/.claude/settings.json missing or unreadable"
    need = {"UserPromptSubmit": "orb.sh", "Stop": "speak.py", "PreToolUse": "orb.sh"}
    miss = [k for k, v in need.items() if v not in json.dumps(h.get(k, []))]
    return not miss, "installed" if not miss else "missing: " + ", ".join(miss) + ". Run install.sh again"


@check("Voice (Kokoro)")
def _():
    if not os.path.exists(os.path.join(D, "kokoro/venv/bin/python")):
        return None, "not installed (optional), so the Mac's built-in voice is used"
    if "orb/kokoro/kserver.py" in procs or sock_alive(os.path.join(D, "kokoro.sock")):
        return True, "server live"
    return True, "installed, starts on the next reply"


@check("Speech recognition (Whisper)")
def _():
    if not os.path.isdir(os.path.join(D, "whisper/venv")):
        return None, "not installed (optional), so Apple's recogniser is used. Run ~/.claude/orb/whisper/install-whisper.sh"
    models = [m for m in os.listdir(os.path.join(D, "whisper")) if m.startswith("model-")]
    if not models:
        return False, "model missing. Run install-whisper.sh again"
    live = "orb/whisper/wserver.py" in procs
    return True, "%s ready%s" % (models[0][6:], ", server live" if live else ", starts on demand")


@check("Discord bot")
def _():
    if not os.path.exists(os.path.join(D, "discord/config.json")):
        return None, "not set up (optional)"
    if "orb/discord/bot.py" not in procs:
        return False, "stopped. Say restart the bot, or run ~/.claude/orb/discord/run.sh"
    try:
        last = [l for l in open(os.path.join(D, "discord/bot.log")).read().splitlines() if "online as" in l][-1]
        return True, "online since " + last[11:16]
    except Exception:
        return True, "running"


@check("Message delivery")
def _():
    try:
        lines = open(os.path.join(D, "send.log")).read().splitlines()[-40:]
    except OSError:
        return None, "nothing sent yet"
    sent = [l for l in lines if " sent in " in l or "FAILED" in l or "background session" in l]
    if not sent:
        return None, "nothing sent recently"
    last = sent[-1]
    try:
        age = time.time() - __import__("calendar").timegm(time.strptime(last[:19], "%Y-%m-%dT%H:%M:%S"))
    except ValueError:
        age = 0
    if "FAILED" in last and age > 900:
        return None, "last try failed %d min ago (lid closed?); fine if it's open now" % (age // 60)
    if "FAILED" in last:
        return False, "the last message couldn't be typed into Claude. Is the Claude window open?"
    return True, "last message delivered"


@check("Quick replies (Haiku)")
def _():
    sys.path.insert(0, os.path.join(D, "discord"))
    import quick
    if not os.path.exists(os.path.join(D, "discord/config.json")):
        return None, "only used by the Discord bot (not set up)"
    if not quick._binary():
        return False, "Claude Code tool not found, so stock lines are used"
    if "--quick" not in sys.argv:
        return True, "ready"
    t = time.time(); line = quick.ack("self test")
    return line not in quick.STOCK, "answered in %.1fs" % (time.time() - t)


@check("Storage")
def _():
    st = os.statvfs("/System/Volumes/Data")
    free, total = st.f_bavail * st.f_frsize, st.f_blocks * st.f_frsize
    low = free < 20e9 or free / total < 0.10
    return not low, "%.0f GB free" % (free / 1e9) + (". Say clean up storage" if low else "")


@check("Killswitch")
def _():
    on = os.path.exists(os.path.join(D, "killed"))
    return not on, "ENGAGED. Run /launch to bring Jarvis back" if on else "off"


bad = [r for r in results if r[1] is False]
if bad:
    line = "Sir, %d of %d systems need attention: %s." % (len(bad), len(results), ", ".join(r[0] for r in bad))
else:
    line = "All systems operational, sir."

if "--line" in sys.argv:
    print(line)
else:
    for name, ok, detail in results:
        print("%s %-30s %s" % ("✅" if ok else "⚪" if ok is None else "❌", name, detail))
    print("\n" + line)
if "--speak" in sys.argv:
    subprocess.Popen([os.path.join(D, "hud-action.sh"), "say", line + (" " + bad[0][2] + "." if bad else "")])
