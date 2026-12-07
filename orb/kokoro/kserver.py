#!/usr/bin/env python3
"""Warm Kokoro voice server for Jarvis.

Keeps the model loaded so replies start fast, and speaks sentence by sentence:
the first sentence plays while the next ones are still being generated.

Socket: ~/.claude/orb/kokoro.sock, one JSON request per connection:
  {"text": ..., "voice": ..., "speed": ..., "fx": "on"|"off", "pitch": ..., "shimmer": ..., "room": ...}
  {"stop": 1}   stop speaking now
A new text request interrupts whatever is being said. Exits after 60 idle minutes.
"""
import ctypes, json, os, queue, re, socket, subprocess, threading, time

# A process started from a hook runs at background priority (slow efficiency cores).
# Ask macOS for user-initiated priority on every thread that does voice work.
_libc = ctypes.CDLL("/usr/lib/libSystem.dylib")
def fast_qos():
    try: _libc.pthread_set_qos_class_self_np(0x19, 0)   # QOS_CLASS_USER_INITIATED
    except Exception: pass
fast_qos()

import soundfile as sf
from kokoro_onnx import Kokoro

D = os.path.expanduser("~/.claude/orb")
K = os.path.join(D, "kokoro")
SOCK = os.path.join(D, "kokoro.sock")
IDLE_EXIT = 60 * 60

kok = Kokoro(os.path.join(K, "kokoro-v1.0.onnx"), os.path.join(K, "voices-v1.0.bin"))
for _w in ("Ready.", "Systems are online, sir, and all is well."):   # warm up
    kok.create(_w, voice="am_michael", speed=1.0, lang="en-gb")

gen = 0                      # bumps on every new request / stop; stale work is dropped
lock = threading.Lock()
play_q: "queue.Queue[tuple[int, str, dict]]" = queue.Queue()
current = None               # running player process
last_used = time.time()

def log(m):
    with open(os.path.join(D, "kokoro.log"), "a") as f:
        f.write(time.strftime("%Y-%m-%dT%H:%M:%S ") + m + "\n")

def stop_playback():
    global gen, current
    with lock:
        gen += 1
        p = current
    if p and p.poll() is None:
        p.terminate()

def sentences(text):
    parts = re.split(r"(?<=[.!?…])\s+|\n+", text.strip())
    # keep the first chunk short (split a long opener at a comma) so speech starts sooner
    if parts and len(parts[0]) > 70 and "," in parts[0][15:]:
        head, tail = parts[0].split(",", 1) if parts[0].index(",") >= 15 else (parts[0][:parts[0].index(",", 15)], parts[0][parts[0].index(",", 15) + 1:])
        parts = [head + ",", tail.strip()] + parts[1:]
    out, buf = [], ""
    for s in parts:                     # merge very short bits so the voice doesn't sound choppy
        s = s.strip()
        if not s: continue
        buf = (buf + " " + s).strip()
        if len(buf) >= (1 if not out else 40): out.append(buf); buf = ""
    if buf: out.append(buf)
    return out

def render(my_gen, req):
    fast_qos()
    t0 = time.time(); first = True
    for i, s in enumerate(sentences(req["text"])):
        if my_gen != gen: return
        samples, rate = kok.create(s, voice=req.get("voice", "am_michael"),
                                   speed=float(req.get("speed", 1.0)), lang="en-gb")
        path = os.path.join(D, f"last-reply-{my_gen}-{i}.wav")
        sf.write(path, samples, rate)
        if first:
            log("first audio in %.2fs (%s)" % (time.time() - t0, req.get("voice"))); first = False
        play_q.put((my_gen, path, req))

def player():
    global current
    while True:
        g, path, req = play_q.get()
        if g == gen:
            if req.get("fx") == "on" and os.access(os.path.join(D, "bin/jvoice"), os.X_OK):
                cmd = [os.path.join(D, "bin/jvoice"), path, str(req.get("pitch", -60)),
                       str(req.get("shimmer", 0)), str(req.get("room", 0))]
            else:
                cmd = ["afplay", path]
            with lock:
                current = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            current.wait()
        try: os.remove(path)
        except OSError: pass

def idle_watch():
    while True:
        time.sleep(60)
        if time.time() - last_used > IDLE_EXIT and play_q.empty():
            log("idle exit"); os._exit(0)

threading.Thread(target=player, daemon=True).start()
threading.Thread(target=idle_watch, daemon=True).start()

# Kokoro renders ~4x slower off the main thread on macOS, so the socket is served
# from a helper thread and all rendering happens here on the main thread.
render_q: "queue.Queue[tuple]" = queue.Queue()

def render_file(req, conn):
    """{"render_to": path, "text": ...}: write the whole reply to a WAV (for Discord), no playback."""
    try:
        out = os.path.realpath(req["render_to"])
        tmp = os.path.realpath(__import__("tempfile").gettempdir())
        if not (out.startswith(tmp + os.sep) and out.endswith(".wav")):     # only temp .wav files, never anywhere else
            raise ValueError("render_to outside the temp folder: %s" % out)
        samples, rate = kok.create(req["text"], voice=req.get("voice", "am_michael"),
                                   speed=float(req.get("speed", 1.0)), lang="en-gb")
        sf.write(out, samples, rate)
        conn.sendall(b"done")
    except Exception as e:
        log("render_to error: %s" % e)
        try: conn.sendall(b"error")
        except OSError: pass
    finally:
        conn.close()

def serve():
  global last_used
  try: os.remove(SOCK)
  except OSError: pass
  srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
  srv.bind(SOCK); os.chmod(SOCK, 0o600); srv.listen(4)
  log("server ready")
  while True:
      conn, _ = srv.accept()
      try:
          data = b""
          conn.settimeout(2)
          while True:
              chunk = conn.recv(65536)
              if not chunk: break
              data += chunk
              if data.rstrip().endswith(b"}"): break
          req = json.loads(data or b"{}")
          last_used = time.time()
          if req.get("render_to") and req.get("text"):
              render_q.put((None, req, conn)); conn = None   # main thread answers when the file is ready
              continue
          stop_playback()
          if req.get("text"):
              render_q.put((gen, req, None))
          conn.sendall(b"ok")
      except Exception as e:
          log("request error: %s" % e)
      finally:
          if conn: conn.close()

threading.Thread(target=serve, daemon=True).start()
while True:
    g, req, conn = render_q.get()
    if conn is not None:
        render_file(req, conn); continue
    while not render_q.empty():          # only the newest spoken request matters
        nxt = render_q.get()
        if nxt[2] is not None: render_file(nxt[1], nxt[2])
        else: g, req, conn = nxt
    if g == gen:
        render(g, req)
