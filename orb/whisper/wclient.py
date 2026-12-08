#!/usr/bin/env python3
"""Usage: wclient.py <file.wav>  -> prints the transcript (starts the Whisper server if needed)."""
import json, os, socket, subprocess, sys, time
D = os.path.expanduser("~/.claude/orb"); W = os.path.join(D, "whisper"); SOCK = os.path.join(D, "whisper.sock")
def ask():
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.settimeout(60); s.connect(SOCK)
    s.sendall((os.path.abspath(sys.argv[1]) + "\n").encode())
    return json.loads(s.makefile().readline())
try: r = ask()
except OSError:
    subprocess.Popen([os.path.join(W, "venv", "bin", "python"), os.path.join(W, "wserver.py")], stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=open(os.path.join(W, "server.log"), "a"), start_new_session=True)
    for _ in range(120):
        time.sleep(0.25)
        if os.path.exists(SOCK):
            try: r = ask(); break
            except OSError: pass
    else: sys.exit(1)
if r.get("error"): print(r["error"], file=sys.stderr); sys.exit(1)
print(r.get("text", ""))
