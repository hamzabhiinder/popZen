"""Generates the PopZen sound effects as 16-bit mono WAV files.

Run from the popzen folder:  python tools/gen_sounds.py
Output: assets/sounds/*.wav  (pure synthesis, no third-party audio, no licence issues)
"""
import math
import os
import random
import struct
import wave

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")
os.makedirs(OUT, exist_ok=True)
random.seed(7)


def write(name, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = 0.9 / peak if peak > 0.9 else 1.0
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(
            struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767))
            for s in samples))


def lowpass(xs, a):
    out, y = [], 0.0
    for x in xs:
        y += a * (x - y)
        out.append(y)
    return out


def pop(freq, dur=0.16):
    """Bubbly 'bloop': sine with a fast downward pitch glide + tiny click."""
    n = int(SR * dur)
    out, phase = [], 0.0
    for i in range(n):
        t = i / SR
        f = freq * (1 + 0.9 * math.exp(-t * 60))  # glide from ~1.9x down to freq
        phase += 2 * math.pi * f / SR
        env = math.exp(-t * 28)
        s = math.sin(phase) * env
        s += 0.25 * math.sin(phase * 2) * math.exp(-t * 45)
        if i < 60:  # click
            s += (random.random() * 2 - 1) * 0.35 * (1 - i / 60)
        out.append(s)
    return out


def squish(dur=0.28, base=180):
    """Wet slime squelch: noise through a falling low-pass + bubbly blips."""
    n = int(SR * dur)
    noise = [random.random() * 2 - 1 for _ in range(n)]
    out = []
    y = 0.0
    for i in range(n):
        t = i / SR
        a = 0.35 * math.exp(-t * 9) + 0.04
        y += a * (noise[i] - y)
        env = math.sin(math.pi * min(1, t / dur)) ** 0.6 * math.exp(-t * 6)
        out.append(y * env * 3.0)
    # low body thump
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = base * (1 - 0.35 * t / dur)
        phase += 2 * math.pi * f / SR
        out[i] += 0.5 * math.sin(phase) * math.exp(-t * 14)
    # a couple of little bubbles
    for _ in range(3):
        start = int(random.uniform(0.02, 0.6) * n)
        f0 = random.uniform(500, 1100)
        ph = 0.0
        for k in range(int(SR * 0.05)):
            if start + k >= n:
                break
            t = k / SR
            ph += 2 * math.pi * f0 * (1 + 3 * t) / SR
            out[start + k] += 0.22 * math.sin(ph) * math.exp(-t * 70)
    return out


def snap(dur=0.18):
    """Slime release 'plop'."""
    n = int(SR * dur)
    out, ph = [], 0.0
    for i in range(n):
        t = i / SR
        ph += 2 * math.pi * (140 + 520 * math.exp(-t * 38)) / SR
        out.append(math.sin(ph) * math.exp(-t * 20))
    return out


def chime(notes, step=0.07, tail=0.5):
    n = int(SR * (step * len(notes) + tail))
    out = [0.0] * n
    for k, f in enumerate(notes):
        start = int(k * step * SR)
        for i in range(int(SR * tail)):
            if start + i >= n:
                break
            t = i / SR
            env = math.exp(-t * 7)
            out[start + i] += env * (
                math.sin(2 * math.pi * f * t)
                + 0.3 * math.sin(2 * math.pi * f * 2 * t)
                + 0.1 * math.sin(2 * math.pi * f * 3.01 * t)) * 0.4
    return out


# C major pentatonic across two octaves: C5 D5 E5 G5 A5 C6 D6 E6 G6 A6
PENTA = [523.25, 587.33, 659.25, 783.99, 880.0,
         1046.5, 1174.66, 1318.51, 1567.98, 1760.0]
for i, f in enumerate(PENTA):
    write(f"pop_{i}", pop(f))

for i in range(3):
    write(f"squish_{i}", squish(0.24 + 0.05 * i, 150 + 40 * i))

write("snap", snap())
write("clear", chime([523.25, 659.25, 783.99, 1046.5, 1318.51, 1567.98], 0.08, 0.7))
write("unlock", chime([880.0, 1174.66, 1567.98, 2093.0], 0.06, 0.6))
def sand(dur):
    """Granular sand: lots of tiny clicks with a soft overall envelope."""
    n = int(SR * dur)
    out = [0.0] * n
    for _ in range(int(dur * 3200)):
        start = random.randrange(0, n - 40)
        f = random.uniform(1500, 6000)
        amp = random.uniform(0.2, 1.0)
        for k in range(36):
            t = k / SR
            out[start + k] += amp * math.sin(2 * math.pi * f * t) * math.exp(-t * 3500)
    for i in range(n):
        t = i / SR
        out[i] *= math.sin(math.pi * min(1.0, t / dur)) ** 0.7
    return lowpass(out, 0.55)


def slice_sound(dur=0.24):
    """'Shhk' of a blade: bright noise that fades fast."""
    n = int(SR * dur)
    noise = [random.random() * 2 - 1 for _ in range(n)]
    lp = lowpass(noise, 0.12)
    out = []
    for i in range(n):
        t = i / SR
        hp = noise[i] - lp[i]
        env = min(1.0, t / 0.006) * math.exp(-t * 16)
        out.append(hp * env)
    return out


def thud(dur=0.16):
    n = int(SR * dur)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        ph += 2 * math.pi * (55 + 40 * math.exp(-t * 30)) / SR
        s = math.sin(ph) * math.exp(-t * 24)
        if i < 40:
            s += (random.random() * 2 - 1) * 0.3 * (1 - i / 40)
        out.append(s)
    return out


def crumb(dur=0.2):
    n = int(SR * dur)
    out = [0.0] * n
    for _ in range(7):
        start = int(random.uniform(0, 0.6) * n)
        f = random.uniform(900, 2800)
        for k in range(int(SR * 0.025)):
            if start + k >= n:
                break
            t = k / SR
            out[start + k] += 0.5 * math.sin(2 * math.pi * f * t) * math.exp(-t * 220)
    return out


for i, d in enumerate((0.14, 0.18, 0.22)):
    write(f"sand_{i}", sand(d))
write("slice", slice_sound())
write("thud", thud())
write("crumb", crumb())

print("wrote", len(os.listdir(OUT)), "files to", os.path.abspath(OUT))
