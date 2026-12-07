#!/usr/bin/env python3
"""Kokoro TTS: ksay.py <text> <voice> <speed> <out.wav>  (British English)."""
import os, sys, time
import soundfile as sf
from kokoro_onnx import Kokoro
D = os.path.dirname(os.path.abspath(__file__))
text, voice, speed, out = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]
t0 = time.time()
k = Kokoro(os.path.join(D, "kokoro-v1.0.onnx"), os.path.join(D, "voices-v1.0.bin"))
samples, rate = k.create(text, voice=voice, speed=speed, lang="en-gb")
sf.write(out, samples, rate)
print("%.2fs" % (time.time() - t0), file=sys.stderr)
