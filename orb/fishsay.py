#!/usr/bin/env python3
"""Speak text with a Fish Audio voice model; fall back to the local Mac voice on any error.
Usage: fishsay.py <text> <voice-id> <fallback-cmd-json>
API key: ~/.claude/orb/fish.key (one line, never printed). Errors go to ~/.claude/orb/fish.log"""
import json, os, subprocess, sys, time, urllib.request

D = os.path.expanduser("~/.claude/orb")
text, voice_id, fallback = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
out = os.path.join(D, "last-reply.mp3")

def log(msg):
    with open(os.path.join(D, "fish.log"), "a") as f:
        f.write(time.strftime("%Y-%m-%dT%H:%M:%S ") + msg + "\n")

try:
    key = open(os.path.join(D, "fish.key")).read().strip()
    t0 = time.time()
    req = urllib.request.Request(
        "https://api.fish.audio/v1/tts",
        data=json.dumps({"text": text, "reference_id": voice_id, "format": "mp3",
                         "latency": "balanced"}).encode(),
        headers={"Authorization": "Bearer " + key, "Content-Type": "application/json", "model": "s1"},
        method="POST")
    with urllib.request.urlopen(req, timeout=25) as r:
        audio = r.read()
    if len(audio) < 1000:
        raise RuntimeError("tiny response: %r" % audio[:200])
    open(out, "wb").write(audio)
    log("ok %.2fs %d chars" % (time.time() - t0, len(text)))
    subprocess.run(["afplay", out])
except Exception as e:
    detail = ""
    if hasattr(e, "read"):
        try: detail = e.read()[:300].decode("utf-8", "replace")
        except Exception: pass
    log("fallback: %s %s" % (e, detail))
    subprocess.run(fallback)
