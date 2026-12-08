"""Generate the HUD protocol sound effects (synthesised, no samples): hud/sfx/*.wav"""
import os, numpy as np, wave
SR = 44100
OUT = os.path.expanduser("~/.claude/orb/hud/sfx")
def save(name, x):
    x = x / (np.max(np.abs(x)) + 1e-9) * 0.8
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x * 32767).astype(np.int16).tobytes())
def t(sec): return np.linspace(0, sec, int(SR * sec), endpoint=False)
def env(n, a=0.02, r=0.3):
    e = np.ones(n); ai, ri = int(SR * a), int(SR * r); e[:ai] = np.linspace(0, 1, ai); e[-ri:] *= np.linspace(1, 0, ri); return e
# power-up: rising chord sweep with shimmer
x = t(2.2); f = 110 * 2 ** (x / 1.1)
pu = sum(np.sin(2 * np.pi * np.cumsum(f * k) / SR) / k for k in (1, 1.5, 2, 3)) * env(len(x), .05, .6)
pu += 0.3 * np.sin(2 * np.pi * 1760 * x) * np.exp(-((x - 1.9) ** 2) / .02)
save("powerup.wav", pu)
# power-down: the reverse, darker
save("powerdown.wav", (sum(np.sin(2 * np.pi * np.cumsum(440 * 2 ** (-x / 0.9) * k) / SR) / k for k in (1, 2, 3)) * env(len(x), .02, .8)))
# alarm: two-tone klaxon
x = t(3.0); tone = np.where((x * 2.5) % 1 < .5, 660, 880)
save("alarm.wav", np.sign(np.sin(2 * np.pi * np.cumsum(tone) / SR)) * 0.5 * env(len(x), .01, .3))
# glitch: bit-crushed noise bursts and a falling drone
x = t(2.0); rng = np.random.default_rng(7)
g = np.repeat(rng.uniform(-1, 1, len(x) // 40 + 1), 40)[:len(x)] * (rng.uniform(size=len(x) // 2205 + 1) > .5).repeat(2205)[:len(x)]
g = g * .5 + np.sin(2 * np.pi * np.cumsum(220 * 2 ** (-x)) / SR) * env(len(x), .01, .5)
save("glitch.wav", g)
# party: bouncy arpeggio over a four-on-the-floor kick
x = t(4.0); out = np.zeros(len(x))
for i, n in enumerate([0, 4, 7, 12, 7, 4] * 4):
    s = int(i * SR * 4 / 24); seg = t(.16); fr = 440 * 2 ** (n / 12)
    out[s:s + len(seg)] += np.sign(np.sin(2 * np.pi * fr * seg)) * .25 * np.exp(-seg * 12)
for b in range(8):
    s = int(b * SR * .5); seg = t(.25); out[s:s + len(seg)] += np.sin(2 * np.pi * 150 * np.exp(-seg * 20) * seg * 4) * np.exp(-seg * 14)
save("party.wav", out * env(len(x), .01, .4))
print("ok", sorted(os.listdir(OUT)))
