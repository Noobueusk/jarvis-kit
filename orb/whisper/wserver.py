#!/usr/bin/env python3
"""Local Whisper speech-to-text for Jarvis (faster-whisper, runs only on this Mac).
Listens on ~/.claude/orb/whisper.sock: send a WAV path + newline, get back JSON {"text": ...}.
Quits after 20 idle minutes to free memory; wclient.py starts it again on demand."""
import json, os, socket, sys, time, threading
D = os.path.expanduser("~/.claude/orb"); W = os.path.join(D, "whisper"); SOCK = os.path.join(D, "whisper.sock")
from faster_whisper import WhisperModel
model_dir = next((os.path.join(W, m) for m in ("model-small.en", "model-base.en") if os.path.isdir(os.path.join(W, m))), None)
if not model_dir: sys.exit("no Whisper model in " + W)
model = WhisperModel(model_dir, device="cpu", compute_type="int8", cpu_threads=4)
# words you say to Jarvis a lot, so Whisper prefers them over sound-alikes
PROMPT = ("Jarvis, push it to GitHub. Update GitHub. Open the HUD. Discord, Claude, killswitch, protocol, "
          "Ultron theme, system status, clean up storage, keep awake, wallpaper, TikTok, briefing.")
import wave, numpy as np
def load(path):
    """16-bit WAV -> 16 kHz mono float32 (the bot always writes 16 kHz mono)."""
    with wave.open(path) as w:
        sr, ch, n = w.getframerate(), w.getnchannels(), w.getnframes()
        a = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float32) / 32768.0
    if ch > 1: a = a.reshape(-1, ch).mean(axis=1)
    if sr != 16000 and len(a): a = np.interp(np.arange(0, len(a), sr / 16000.0), np.arange(len(a)), a).astype(np.float32)
    return a
def transcribe(path):
    name = path
    segs, _ = model.transcribe(load(path), language="en", beam_size=5, vad_filter=True, initial_prompt=PROMPT,
                               condition_on_previous_text=False)
    # Whisper invents text on noise ("Thank you. Bye."): keep only confident speech
    segs = list(segs)
    sys.stderr.write("%s %s: %s\n" % (time.strftime("%H:%M:%S"), os.path.basename(name),
                     [(round(s.no_speech_prob, 2), round(s.avg_logprob, 2), s.text.strip()) for s in segs])); sys.stderr.flush()
    keep = [s.text.strip() for s in segs if s.avg_logprob > -1.1 and s.no_speech_prob < 0.6]
    text = " ".join(keep).strip()
    junk = {"thank you", "thanks for watching", "bye", "you", "thank you bye", "thanks", "thank you for watching",
            "i dont know what im talking about thank you bye"}
    return "" if "".join(ch for ch in text.lower() if ch.isalnum() or ch == " ").strip() in junk else text
last = time.time()
def idle_exit():
    while True:
        time.sleep(30)
        if time.time() - last > 1200:
            try: os.remove(SOCK)
            except OSError: pass
            os._exit(0)
threading.Thread(target=idle_exit, daemon=True).start()
try: os.remove(SOCK)
except OSError: pass
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); srv.bind(SOCK); os.chmod(SOCK, 0o600); srv.listen(4)
while True:
    c, _ = srv.accept()
    try:
        path = c.makefile().readline().strip(); last = time.time()
        t0 = time.time(); text = transcribe(path) if os.path.isfile(path) else ""
        c.sendall((json.dumps({"text": text, "secs": round(time.time() - t0, 2)}) + "\n").encode())
    except Exception as e:
        try: c.sendall((json.dumps({"error": repr(e)}) + "\n").encode())
        except OSError: pass
    finally:
        c.close(); last = time.time()
