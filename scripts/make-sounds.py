#!/usr/bin/env python3
"""Bobi's sounds, made from scratch: every WAV in Bobi/Resources/sounds comes out of this file.

No samples, no third-party recordings: sine and triangle oscillators, pitch glides, a little FM
for the bells, filtered noise for breaths and whooshes, and a short echo. The family is "bubbly":
Bobi's signature is two bubbles, "bo-bi".

    python3 scripts/make-sounds.py            # writes Bobi/Resources/sounds/*.wav
    python3 scripts/make-sounds.py --play pop # writes, then plays one (afplay)

48 kHz, 16-bit, stereo, like the files the app always loaded. Lengths stay close to the old
ones: some animations end with their sound.
"""
import math
import random
import struct
import subprocess
import sys
import wave
from pathlib import Path

SR = 48_000
OUT = Path(__file__).resolve().parent.parent / "Bobi" / "Resources" / "sounds"
TAU = 2 * math.pi
random.seed(7)  # the noise is the same every run: the files only change when this script does


# ── building blocks ────────────────────────────────────────────────────────────

def silence(dur):
    return [0.0] * int(dur * SR)


def note(f0, dur, f1=None, wave_="sine", attack=0.005, decay=None, vol=1.0, vibrato=0.0, vib_rate=6.0, curve=1.0):
    """One voice: a pitch that glides from f0 to f1 (exponentially), an attack, then an
    exponential decay (decay = time to fall to ~5 %; default: the whole note)."""
    n = int(dur * SR)
    f1 = f1 or f0
    decay = decay or dur
    out, phase = [], 0.0
    for i in range(n):
        t = i / SR
        x = (t / dur) ** curve if dur > 0 else 0
        f = f0 * (f1 / f0) ** x
        if vibrato:
            f *= 1 + vibrato * math.sin(TAU * vib_rate * t)
        phase += TAU * f / SR
        if wave_ == "sine":
            s = math.sin(phase)
        elif wave_ == "tri":
            s = 2 / math.pi * math.asin(math.sin(phase))
        else:  # soft square: a sine pushed through tanh
            s = math.tanh(3 * math.sin(phase))
        env = min(1.0, t / attack) if attack > 0 else 1.0
        env *= math.exp(-3.0 * t / decay)
        out.append(s * env * vol)
    return out


def bubble(f0, f1, dur, vol=1.0):
    """The bubble: a sine glide upward with a fast decay (what a drop in water sounds like)."""
    return note(f0, dur, f1, attack=0.002, decay=dur * 0.9, vol=vol, curve=0.6)


def bell(f, dur, vol=1.0, ratio=2.0, index=1.8):
    """A soft bell: two-operator FM, the brightness dying faster than the tone."""
    n = int(dur * SR)
    out = []
    for i in range(n):
        t = i / SR
        mod = index * math.exp(-6 * t / dur) * math.sin(TAU * f * ratio * t)
        s = math.sin(TAU * f * t + mod)
        env = min(1.0, t / 0.003) * math.exp(-4.0 * t / dur)
        out.append(s * env * vol)
    return out


def noise(dur, cutoff=0.2, vol=1.0, attack=0.005, decay=None, sweep=None):
    """Filtered noise (one-pole low-pass). `sweep` = (from, to) cutoff for whooshes."""
    n = int(dur * SR)
    decay = decay or dur
    out, y = [], 0.0
    for i in range(n):
        t = i / SR
        c = cutoff if not sweep else sweep[0] + (sweep[1] - sweep[0]) * (t / dur)
        y += c * (random.uniform(-1, 1) - y)
        env = min(1.0, t / attack) * math.exp(-3.0 * t / decay)
        out.append(y * env * vol * 2.5)
    return out


def mix(*parts):
    """Lay voices on one timeline: mix((start_s, samples), …)."""
    end = max(int(s * SR) + len(p) for s, p in parts)
    out = [0.0] * end
    for s, p in parts:
        o = int(s * SR)
        for i, v in enumerate(p):
            out[o + i] += v
    return out


def echo(x, delay=0.09, feedback=0.28, wet=0.35, tail=0.25):
    d = int(delay * SR)
    out = x + [0.0] * int(tail * SR)
    buf = out[:]
    for i in range(d, len(buf)):
        buf[i] += buf[i - d] * feedback
    return [a * (1 - wet) + b * wet for a, b in zip(out, buf)]


def fit(x, dur):
    """Exactly `dur` seconds, with a 10 ms fade at the end so nothing clicks."""
    n = int(dur * SR)
    x = (x + [0.0] * n)[:n]
    fade = int(0.010 * SR)
    for i in range(fade):
        x[n - fade + i] *= 1 - i / fade
    return x


def write(name, x, peak=0.82):
    m = max(1e-9, max(abs(v) for v in x))
    g = peak / m
    path = OUT / f"{name}.wav"
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        for v in x:
            s = max(-32767, min(32767, int(v * g * 32767)))
            frames += struct.pack("<hh", s, s)
        w.writeframes(bytes(frames))
    return path


# Notes (Hz)
C5, D5, E5, F5, G5, A5, B5 = 523.25, 587.33, 659.25, 698.46, 783.99, 880.0, 987.77
C6, D6, E6, G6, A6 = 1046.5, 1174.66, 1318.51, 1567.98, 1760.0
C4, D4, E4, G4, A4 = 261.63, 293.66, 329.63, 392.0, 440.0


# ── the sounds ─────────────────────────────────────────────────────────────────

def bobi(at=0.0, low=E5, high=A5, vol=1.0):
    """Bobi's signature: two bubbles, "bo-bi"."""
    return [(at, bubble(low * 0.8, low, 0.12, vol)), (at + 0.11, bubble(high * 0.8, high * 1.05, 0.14, vol))]


SOUNDS = {
    # tiny interface sounds
    "blip": (0.10, lambda: bubble(900, 1500, 0.09, 0.8)),
    "hover": (0.084, lambda: bubble(1400, 1800, 0.07, 0.35)),
    "tick": (0.072, lambda: note(2100, 0.05, 1900, attack=0.001, decay=0.02, vol=0.7)),
    "pop": (0.38, lambda: echo(mix((0, bubble(380, 1250, 0.09)), (0.07, bell(C6 * 1.5, 0.22, 0.25))), tail=0.12)),
    "wink": (0.21, lambda: mix((0, bubble(1200, 2000, 0.07, 0.8)), (0.08, note(2600, 0.05, attack=0.001, decay=0.02, vol=0.4)))),

    # the island opening and closing
    "open": (0.50, lambda: echo(mix((0, bubble(C5 * .8, C5, .12)), (0.09, bubble(E5 * .8, E5, .12)), (0.18, bubble(G5 * .8, G5 * 1.02, .16))))),
    "close": (0.43, lambda: echo(mix((0, bubble(G5, G5 * .85, .13)), (0.12, bubble(C5, C5 * .82, .16, .9))))),
    "peek": (0.45, lambda: echo(mix(*bobi(0, E5, A5, .8)))),

    # hello
    "greet": (0.75, lambda: echo(mix(*bobi(0, E5, A5), (0.28, bell(E6, 0.4, 0.45)), (0.36, bell(A6, 0.35, 0.3))))),
    "greeting": (4.17, lambda: greeting()),

    # an agent needs you, or answered
    "approval": (0.88, lambda: echo(mix((0, bell(A5, 0.5, 0.9)), (0.2, bell(E6, 0.6, 0.8))), delay=0.12)),
    "approve": (0.60, lambda: echo(mix((0, bubble(C5 * .9, E5, .14)), (0.12, bell(G5, .35, .7)), (0.2, bell(C6, .35, .5))))),
    "question": (0.70, lambda: echo(mix((0, bubble(D5 * .8, D5, .13)), (0.13, note(G5, .35, B5 * 1.06, vol=.9, decay=.3, curve=.8))))),
    "error": (0.84, lambda: echo(mix((0, note(E4, .3, D4, wave_="tri", decay=.28)),
                                      (0.24, note(D4 * .94, .45, C4 * .9, wave_="tri", decay=.4, vibrato=.012, vib_rate=9))), tail=.1)),
    "finish": (1.16, lambda: echo(mix((0, bell(C5, .5, .8)), (.1, bell(E5, .5, .8)), (.2, bell(G5, .55, .8)), (.32, bell(C6, .75, .9)),
                                       (.32, bubble(C6, C6 * 1.3, .12, .3))), tail=.3)),
    "proud": (0.86, lambda: echo(mix((0, note(G4, .14, wave_="tri", decay=.13)), (.12, note(C5, .14, wave_="tri", decay=.13)),
                                      (.24, note(E5, .5, wave_="tri", decay=.5, vibrato=.01)), (.24, bell(C6, .5, .35))))),
    "love": (0.79, lambda: echo(mix((0, note(G5, .45, C6, decay=.45, vibrato=.012, vib_rate=7, curve=.5)),
                                     (.3, bell(E6, .35, .35)), (.42, bell(G6, .3, .25))))),

    # moods
    "annoyed": (0.59, lambda: mix((0, noise(.12, .08, .25, decay=.1)), (.03, note(A4, .4, E4, wave_="tri", decay=.35, curve=.7)))),
    "dizzy": (0.98, lambda: echo(note(A5, .85, D5, decay=.8, vibrato=.06, vib_rate=7, vol=.9))),
    "slap": (0.60, lambda: mix((0, noise(.18, .45, 1.0, attack=.001, decay=.08)), (0, note(140, .25, 80, decay=.12, vol=.9)))),
    "gulp": (0.75, lambda: mix((0, note(330, .22, 180, decay=.2, curve=.5)), (.2, bubble(200, 520, .16, .9)), (.42, bubble(700, 1300, .08, .4)))),
    "yawn": (0.73, lambda: mix((0, note(E4, .7, A4, decay=.7, curve=.4, vibrato=.008)), (0, noise(.65, .05, .18, attack=.15, decay=.6)))),
    "sleep": (0.45, lambda: echo(note(G4, .4, E4, decay=.4, vibrato=.03, vib_rate=4, vol=.6))),
    "think": (0.44, lambda: mix((0, note(1300, .04, attack=.001, decay=.02, vol=.5)), (.12, note(1100, .04, attack=.001, decay=.02, vol=.5)),
                                (.2, bubble(500, 700, .2, .45)))),
    "work": (0.38, lambda: mix((0, note(900, .05, attack=.001, decay=.03, vol=.6)), (.11, note(1000, .05, attack=.001, decay=.03, vol=.6)),
                               (.22, bubble(800, 1200, .12, .6)))),
    "search": (0.46, lambda: mix((0, bubble(700, 1000, .08, .6)), (.1, bubble(900, 1300, .08, .6)), (.2, bubble(1100, 1700, .1, .7)))),
    "rate": (0.67, lambda: mix((0, note(A4, .22, wave_="tri", decay=.2, vol=.8)), (.3, note(A4, .3, G4, wave_="tri", decay=.28, vol=.8)))),

    # files and messages
    "send": (0.48, lambda: mix((0, noise(.4, 0, .7, attack=.05, decay=.3, sweep=(.02, .5))), (.18, bubble(600, 1400, .14, .6)))),
    "attach": (0.90, lambda: echo(mix((0, note(2400, .03, attack=.001, decay=.015, vol=.6)), (.06, bubble(350, 1100, .12)),
                                       (.2, bell(E6, .4, .4))))),
}


def greeting():
    """About four seconds, while Bobi rises out of the notch and waves: a little bubbly tune."""
    melody = [(0.00, E5), (0.18, G5), (0.36, A5), (0.62, G5), (0.80, E5), (1.05, A5), (1.30, C6),
              (1.70, B5), (1.88, A5), (2.06, G5), (2.40, A5), (2.70, E6)]
    parts = [(t, bubble(f * 0.82, f, 0.16, 0.8)) for t, f in melody]
    parts += [(t, bell(f, 0.45, 0.35)) for t, f in [(0.36, A5), (1.30, C6), (2.70, E6)]]
    # a soft pad underneath: two slow triangles
    parts += [(0.0, note(C4, 3.4, wave_="tri", attack=0.4, decay=3.6, vol=0.18)),
              (0.0, note(G4, 3.4, wave_="tri", attack=0.6, decay=3.6, vol=0.12))]
    parts += [(3.0, bobi(0, E5, A5, 0.9)[0][1]), (3.11, bobi(0, E5, A5, 0.9)[1][1])]
    return echo(mix(*parts), delay=0.14, feedback=0.3, tail=0.3)


# The small interface sounds stay quiet next to the alerts.
PEAK = {"hover": 0.30, "tick": 0.45, "blip": 0.60, "wink": 0.60, "think": 0.60, "work": 0.60,
        "search": 0.65, "sleep": 0.55, "yawn": 0.65}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (dur, make) in SOUNDS.items():
        write(name, fit(make(), dur), peak=PEAK.get(name, 0.82))
    print(f"{len(SOUNDS)} sounds written to {OUT}")
    if "--play" in sys.argv:
        name = sys.argv[sys.argv.index("--play") + 1]
        subprocess.run(["afplay", str(OUT / f"{name}.wav")])


if __name__ == "__main__":
    main()
