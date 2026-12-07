#!/usr/bin/env python3
"""Speak with Kokoro through the warm server (fast); fall back to a one-shot
render, then to the Mac voice, on any error.
Usage: kokorosay.py <text> <voice> <speed> <effects:on|off> <pitch> <shimmer> <room> <fallback-cmd-json>"""
import json, os, socket, subprocess, sys, time
D = os.path.expanduser("~/.claude/orb")
SOCK = os.path.join(D, "kokoro.sock")
text, voice, speed, fx, pitch, shimmer, room, fallback = sys.argv[1:9]

def log(m):
    with open(os.path.join(D, "kokoro.log"), "a") as f: f.write(time.strftime("%Y-%m-%dT%H:%M:%S ") + m + "\n")

def send(req):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.settimeout(3)
    s.connect(SOCK); s.sendall(json.dumps(req).encode()); ok = s.recv(16); s.close()
    return ok == b"ok"

def start_server():
    subprocess.Popen([os.path.join(D, "kokoro/venv/bin/python"), os.path.join(D, "kokoro/kserver.py")],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)

req = {"text": text, "voice": voice, "speed": speed, "fx": fx, "pitch": pitch, "shimmer": shimmer, "room": room}
sent = False
try:
    sent = send(req)
except OSError:
    start_server()
    for _ in range(40):                       # wait up to ~8 s for a cold start
        time.sleep(0.2)
        try:
            sent = send(req)
            break
        except OSError:
            pass
if not sent:
    log("server path failed; one-shot render")
    out = os.path.join(D, "last-reply.wav")
    try:
        r = subprocess.run([os.path.join(D, "kokoro/venv/bin/python"), os.path.join(D, "kokoro/ksay.py"),
                            text, voice, speed, out], capture_output=True, text=True, timeout=60)
        if r.returncode != 0: raise RuntimeError(r.stderr[-300:])
        if fx == "on": subprocess.run([os.path.join(D, "bin/jvoice"), out, pitch, shimmer, room])
        else: subprocess.run(["afplay", out])
    except Exception as e:
        log("fallback to Mac voice: %s" % e)
        subprocess.run(json.loads(fallback))
