"""Makes the demo's soundtrack: a small chiptune loop and 8-bit sound effects, all synthesized here.

Usage: python3 demo-audio.py cues.txt out.wav [cries]
cues.txt has one "seconds name" per line, written by `pokepop record-demo`. Without a cries folder the cries are made-up
chirps. With one, its <number>.wav files are used instead; they stay outside the repository.
"""
import os
import sys
import wave
import zlib

import numpy as np

RATE = 44100


def tone(freq, dur, shape="square", duty=0.5, vol=1.0, slide=None, vibrato=0.0):
    n = int(dur * RATE)
    t = np.arange(n) / RATE
    f = np.full(n, float(freq)) if slide is None else np.linspace(freq, slide, n)
    if vibrato:
        f = f * (1 + vibrato * np.sin(2 * np.pi * 28 * t))
    phase = np.cumsum(f) / RATE % 1.0
    if shape == "square":
        w = np.where(phase < duty, 1.0, -1.0)
    elif shape == "triangle":
        w = 4 * np.abs(phase - 0.5) - 1
    else:
        w = np.sin(2 * np.pi * phase)
    return w * vol


def env(x, attack=0.005, release=0.05):
    n = len(x)
    e = np.ones(n)
    a, r = min(n, int(attack * RATE)), min(n, int(release * RATE))
    if a:
        e[:a] = np.linspace(0, 1, a)
    if r:
        e[n - r:] *= np.linspace(1, 0, r)
    return x * e


def noise(dur, vol=1.0, decay=30.0):
    n = int(dur * RATE)
    rng = np.random.default_rng(n)
    return rng.uniform(-1, 1, n) * np.exp(-np.arange(n) / RATE * decay) * vol


def seq(notes, step, **kw):
    """Notes in semitones above C4 (None is a rest), each `step` seconds long."""
    out = []
    for s in notes:
        if s is None:
            out.append(np.zeros(int(step * RATE)))
        else:
            out.append(env(tone(midi(s), step, **kw), release=step * 0.4))
    return np.concatenate(out)


def midi(semitones_above_c4):
    return 261.63 * 2 ** (semitones_above_c4 / 12)


def music(length):
    """An upbeat loop: I-vi-IV-V in C at 150 bpm."""
    beat = 60 / 150
    eighth = beat / 2
    lead_bars = [
        [12, 16, 19, 16, 21, 19, 16, 14],
        [9, 12, 16, 12, 14, 12, 9, 7],
        [5, 9, 12, 9, 14, 12, 9, 12],
        [7, 11, 14, 11, 19, None, 17, 14],
    ]
    roots = [0, -3, -7, -5]
    bar = []
    for lead, root in zip(lead_bars, roots):
        l = seq(lead, eighth, duty=0.25, vol=0.33)
        b = seq([root - 12, root, root - 12, root] * 2, eighth, shape="triangle", vol=0.6)
        drums = np.zeros(len(l))
        for i in range(8):
            at = int(i * eighth * RATE)
            hit = noise(0.04, 0.18, 90) if i % 2 else env(tone(120, 0.09, "sine", slide=45, vol=0.8))
            if i in (2, 6):
                hit = noise(0.12, 0.35, 28)
            drums[at:at + len(hit)] += hit
        bar.append(l + b + drums)
    loop = np.concatenate(bar)
    reps = int(np.ceil(length * RATE / len(loop))) + 1
    return np.tile(loop, reps)[: int(length * RATE)] * 0.42


CRIES = None


def recorded(pid):
    path = os.path.join(CRIES, f"{int(pid)}.wav") if CRIES else ""
    if not os.path.exists(path):
        return None
    with wave.open(path) as w:
        x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(float) / 32768
    x = x[: int(1.1 * RATE)]
    return env(x / max(1e-9, np.abs(x).max()) * 0.7, attack=0.002, release=0.15)


def cry(pid):
    """A two- or three-part chirp, its pitch picked from the Pokémon's number."""
    real = recorded(pid)
    if real is not None:
        return real
    h = zlib.crc32(pid.encode())
    base = {"0025": 1250, "0004": 820, "0005": 620}.get(pid, 600 + h % 700)
    parts = [(1.0, 1.25, 0.09), (1.3, 1.0, 0.11), (1.15, 0.7, 0.2)] if pid == "0025" else \
            [(1.0, 1.35, 0.11), (1.2, 0.75, 0.22)]
    out = []
    for a, b, d in parts:
        out.append(env(tone(base * a, d, duty=0.25 + (h % 3) * 0.1, slide=base * b, vibrato=0.03, vol=0.55), release=0.04))
        out.append(np.zeros(int(0.025 * RATE)))
    return np.concatenate(out)


def effect(name):
    if name.startswith("cry:"):
        return cry(name[4:])
    if name == "type":
        return noise(0.012, 0.12, 300)
    if name == "click":
        return env(tone(1400, 0.025, duty=0.5, vol=0.35), release=0.01)
    if name == "alert":
        return np.concatenate([seq([28], 0.08, duty=0.5, vol=0.4), np.zeros(int(0.05 * RATE)), seq([28], 0.14, duty=0.5, vol=0.4)])
    if name == "allow":
        return seq([24, 28, 31, 36], 0.07, duty=0.25, vol=0.45)
    if name == "open":
        return env(tone(midi(19), 0.12, duty=0.25, slide=midi(24), vol=0.4))
    if name == "fanfare":
        return np.concatenate([seq([12, 16, 19], 0.09, duty=0.25, vol=0.5), seq([24], 0.18, duty=0.25, vol=0.5),
                               seq([19], 0.09, duty=0.25, vol=0.5), seq([24], 0.4, duty=0.25, vol=0.5)])
    if name == "zap":
        return env(tone(500, 0.12, duty=0.125, slide=1600, vol=0.28), release=0.04)
    if name == "sparkle":
        return seq([24, 28, 31, 36, 40], 0.045, duty=0.125, vol=0.3)
    if name == "done":
        return seq([31, 36], 0.07, duty=0.25, vol=0.4)
    if name == "pop":
        return env(tone(900, 0.07, "sine", slide=260, vol=0.6), release=0.02)
    if name == "evolve":
        rise = seq([n for n in range(12, 36)] + [n for n in range(24, 40)], 0.075, duty=0.25, vol=0.32)
        trem = 0.75 + 0.25 * np.sin(2 * np.pi * 9 * np.arange(len(rise)) / RATE)
        end = seq([36], 0.5, duty=0.5, vol=0.45) + seq([40], 0.5, duty=0.25, vol=0.3)
        return np.concatenate([rise * trem, end])
    if name == "levelup":
        return seq([24, 28, 31, 36, 31, 36], 0.06, duty=0.25, vol=0.45)
    if name == "tick":
        return env(tone(1700, 0.03, "triangle", vol=0.45), release=0.015)
    return np.zeros(1)


def main(cues_path, out_path):
    cues = []
    for row in open(cues_path):
        if row.strip():
            t, name = row.split(maxsplit=1)
            cues.append((float(t), name.strip()))
    length = max(t for t, n in cues if n == "end") + 0.5
    mix = np.zeros(int(length * RATE))
    for t, name in cues:
        if name == "end":
            continue
        clip = music(length - t) if name == "music" else effect(name)
        at = int(t * RATE)
        clip = clip[: len(mix) - at]
        mix[at:at + len(clip)] += clip * (1.0 if name == "music" else 0.8)
    # Fade the last second, and keep a little headroom.
    fade = int(1.0 * RATE)
    mix[-fade:] *= np.linspace(1, 0, fade)
    mix = mix / max(1e-9, np.abs(mix).max()) * 0.85
    pcm = (np.repeat(mix[:, None], 2, axis=1) * 32767).astype("<i2")
    with wave.open(out_path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())


if __name__ == "__main__":
    CRIES = sys.argv[3] if len(sys.argv) > 3 else None
    main(sys.argv[1], sys.argv[2])
