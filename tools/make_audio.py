#!/usr/bin/env python3
"""Synthesise the game's music and sound effects.

Run from the project root:

    python3 -I tools/make_audio.py

Writes 16-bit mono 44.1 kHz WAVs:

  * `audio/sfx/meow.wav`            -- death. The loudest thing in the game.
  * `audio/sfx/cronch.wav`          -- eating a fish
  * `audio/sfx/heart.wav`           -- picking up a heart
  * `audio/sfx/jump.wav`            -- every jump, so it is short and quiet
  * `audio/sfx/level_complete.wav`  -- the last pickup in a level
  * `audio/sfx/click.wav`           -- any button
  * `audio/music/menu.wav`          -- title, leaderboard, account screens (loops)
  * `audio/music/level.wav`         -- every level (loops)

Everything is generated from the code below: no samples, no recordings, nothing
downloaded. That is the point -- there is no third-party licence to check,
because there is no third party. Noise is seeded, so re-running writes
byte-identical files and they do not churn in git.

The music files carry a RIFF `smpl` chunk with a loop point at the very end.
Godot's WAV importer reads it ("Loop Mode: Detect From WAV", the default), so
the loop survives a reimport without anyone touching the import settings.
Anything that rings past the end of a loop (an echo, a release) is wrapped back
onto its start, so the seam is inaudible.

Oscillators are band-limited wavetables, built additively with no harmonic above
Nyquist. A naive square wave aliases into a metallic hiss at these pitches.
"""

from __future__ import annotations

import struct
from functools import lru_cache
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SR = 44100
TABLE_SIZE = 4096


# --- Output -------------------------------------------------------------------


def write_wav(path: Path, samples: np.ndarray, loop: bool = False) -> None:
    """Write mono 16-bit PCM, with a forward loop over the whole file if asked."""
    pcm = (np.clip(samples, -1.0, 1.0) * 32767).round().astype("<i2").tobytes()
    body = struct.pack("<4sIHHIIHH", b"fmt ", 16, 1, 1, SR, SR * 2, 2, 16)
    body += struct.pack("<4sI", b"data", len(pcm)) + pcm
    if loop:
        frames = len(samples)
        smpl = struct.pack("<9I", 0, 0, round(1e9 / SR), 60, 0, 0, 0, 1, 0)
        # cue id, type 0 = forward, start, end (inclusive), fraction, 0 = forever
        smpl += struct.pack("<6I", 0, 0, 0, frames - 1, 0, 0)
        body += struct.pack("<4sI", b"smpl", len(smpl)) + smpl
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(struct.pack("<4sI4s", b"RIFF", 4 + len(body), b"WAVE") + body)
    peak = float(np.max(np.abs(samples)))
    print(f"wrote {path.relative_to(ROOT)}: {len(samples) / SR:.2f}s, "
          f"peak {20 * np.log10(max(peak, 1e-9)):.1f} dBFS{', loops' if loop else ''}")


def normalize(x: np.ndarray, peak_db: float) -> np.ndarray:
    peak = np.max(np.abs(x))
    return x if peak == 0 else x * (10 ** (peak_db / 20) / peak)


# --- Building blocks ----------------------------------------------------------


def seconds(n: float) -> int:
    return int(round(n * SR))


def note_freq(name: str) -> float:
    """'A4' -> 440.0, 'G#5', 'Bb3'."""
    steps = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
    semis = steps[name[0]]
    rest = name[1:]
    if rest.startswith("#"):
        semis, rest = semis + 1, rest[1:]
    elif rest.startswith("b"):
        semis, rest = semis - 1, rest[1:]
    midi = 12 * (int(rest) + 1) + semis
    return 440.0 * 2 ** ((midi - 69) / 12)


@lru_cache(maxsize=None)
def wavetable(shape: str, kmax: int) -> np.ndarray:
    """One period of a band-limited waveform with harmonics 1..kmax."""
    ph = np.arange(TABLE_SIZE) / TABLE_SIZE
    out = np.zeros(TABLE_SIZE)
    for k in range(1, kmax + 1):
        if shape == "tri":
            if k % 2:
                out += (-1) ** ((k - 1) // 2) / k**2 * np.sin(2 * np.pi * k * ph)
        elif shape == "sine":
            if k == 1:
                out += np.sin(2 * np.pi * ph)
        else:  # "pulse25", "pulse12", "pulse50"
            duty = {"pulse50": 0.5, "pulse25": 0.25, "pulse12": 0.125}[shape]
            out += np.sin(np.pi * k * duty) / k * np.cos(2 * np.pi * k * ph - np.pi * k * duty)
    out -= out.mean()
    return out / np.max(np.abs(out))


def osc(shape: str, freq, n: int) -> np.ndarray:
    """Oscillator at a fixed frequency, or following an array of frequencies."""
    freq = np.broadcast_to(np.asarray(freq, dtype=float), (n,))
    kmax = max(1, int(0.45 * SR / float(np.max(freq))))
    table = wavetable(shape, kmax)
    phase = (np.cumsum(freq) / SR) % 1.0 * TABLE_SIZE
    i = phase.astype(int)
    frac = phase - i
    return table[i] * (1 - frac) + table[(i + 1) % TABLE_SIZE] * frac


def envelope(n: int, attack: float, release: float) -> np.ndarray:
    """Linear attack, hold, then a release that ends at exactly zero."""
    env = np.ones(n)
    a = min(n, seconds(attack))
    r = min(n - a, seconds(release))
    if a:
        env[:a] = np.linspace(0, 1, a, endpoint=False)
    if r:
        env[n - r:] = np.linspace(1, 0, r)
    return env


def decay(n: int, rate: float) -> np.ndarray:
    return np.exp(-np.arange(n) / SR * rate)


def filtered(x: np.ndarray, low: float | None = None, high: float | None = None,
             order: int = 2) -> np.ndarray:
    """Butterworth-shaped high-pass at `low` and/or low-pass at `high`, via FFT."""
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR) + 1e-9
    gain = np.ones_like(f)
    if low:
        gain *= 1 / np.sqrt(1 + (low / f) ** (2 * order))
    if high:
        gain *= 1 / np.sqrt(1 + (f / high) ** (2 * order))
    return np.fft.irfft(spec * gain, len(x))


# --- Sound effects ------------------------------------------------------------


def meow() -> np.ndarray:
    """An "m-i-a-ow": harmonics shaped by three moving vocal-tract resonances.

    Each harmonic of the voice is weighted by how close it sits to the current
    formants, so the vowel can glide from a closed "m" through "i" and "a" to a
    rounded "ow" -- which is the whole difference between a meow and a beep. A
    cat's tract is shorter than ours, so the formants sit higher than a human
    voice's would.
    """
    dur = 0.95
    n = seconds(dur)
    t = np.arange(n) / SR
    u = t / dur
    f0 = np.interp(u, [0, 0.12, 0.35, 0.7, 1.0], [470, 640, 790, 630, 420])
    f0 = f0 * (1 + 0.025 * np.sin(2 * np.pi * 6.5 * t) * np.clip((u - 0.25) / 0.2, 0, 1))
    phase = 2 * np.pi * np.cumsum(f0) / SR

    keys = [0, 0.08, 0.2, 0.45, 0.75, 1.0]
    f1 = np.interp(u, keys, [350, 520, 900, 1250, 900, 600])
    f2 = np.interp(u, keys, [1100, 2600, 2400, 1900, 1500, 1200])
    f3 = np.interp(u, keys, [2800, 3800, 3600, 3200, 3000, 2900])

    def resonance(f, centre, width):
        return 1 / (1 + ((f - centre) / (width / 2)) ** 2)

    voice = np.zeros(n)
    for k in range(1, int(0.45 * SR / f0.min()) + 1):
        fk = k * f0
        weight = (resonance(fk, f1, 220) + 0.75 * resonance(fk, f2, 320)
                  + 0.35 * resonance(fk, f3, 500)) / k**0.5
        voice += weight * (fk < 0.45 * SR) * np.sin(k * phase)

    breath = filtered(np.random.default_rng(1).standard_normal(n), 1500, 6000)
    amp = np.interp(u, [0, 0.06, 0.16, 0.7, 0.9, 1.0], [0, 0.45, 1, 0.9, 0.4, 0]) ** 1.5
    out = (voice / np.max(np.abs(voice)) + 0.06 * breath / np.max(np.abs(breath))) * amp
    # Driven a little into a soft clip: louder without being harsh, since this
    # is the sound that has to cut through everything.
    return normalize(np.tanh(2.2 * out), -0.5)


def cronch() -> np.ndarray:
    """Two bites: a low chomp thump with a spray of crunchy noise grains."""
    rng = np.random.default_rng(2)
    n = seconds(0.34)
    out = np.zeros(n)
    for start, strength in [(0.0, 1.0), (0.14, 0.8)]:
        s = seconds(start)
        m = seconds(0.08)
        t = np.arange(m) / SR
        freq = 60 + 170 * np.exp(-t * 35)
        out[s:s + m] += strength * 0.8 * osc("sine", freq, m) * decay(m, 40)

        grains = np.zeros(n)
        for _ in range(28):
            at = s + seconds(rng.uniform(0.0, 0.1))
            g = seconds(rng.uniform(0.002, 0.007))
            if at + g < n:
                grains[at:at + g] += rng.uniform(0.4, 1.0) * decay(g, 900)
        noise = rng.standard_normal(n) * grains * strength
        out += 0.9 * filtered(noise, 1200, 7000)
    return normalize(out * envelope(n, 0.001, 0.04), -1.0)


def heart() -> np.ndarray:
    """A three-note sparkle on bell-like partials."""
    n = seconds(0.55)
    out = np.zeros(n)
    for i, name in enumerate(["E6", "G#6", "B6"]):
        s = seconds(0.06 * i)
        m = n - s
        f = note_freq(name)
        tone = sum(a * osc("sine", f * r, m) * decay(m, d)
                   for r, a, d in [(1.0, 1.0, 9), (2.0, 0.35, 14), (3.01, 0.15, 22)])
        # A few ms of attack: a partial that starts at full level clicks.
        out[s:] += tone * envelope(m, 0.003, 0) * (0.7 + 0.15 * i)
    return normalize(out * envelope(n, 0.002, 0.05), -1.0)


def jump() -> np.ndarray:
    """A short rising blip. Heard constantly, so it stays small."""
    n = seconds(0.12)
    t = np.arange(n) / SR
    freq = 280 * (2 ** (t / 0.09))
    tone = osc("pulse25", np.minimum(freq, 620), n)
    return normalize(filtered(tone, high=5000) * envelope(n, 0.002, 0.06) * decay(n, 12), -1.0)


def level_complete() -> np.ndarray:
    """C-E-G-C up, then a held chord: a small fanfare."""
    n = seconds(1.4)
    out = np.zeros(n)
    step = 0.11
    for i, name in enumerate(["C5", "E5", "G5"]):
        s, m = seconds(step * i), seconds(step * 0.9)
        out[s:s + m] += 0.6 * osc("pulse25", note_freq(name), m) * envelope(m, 0.004, 0.03)
    s = seconds(step * 3)
    m = n - s
    t = np.arange(m) / SR
    for name, a in [("C6", 0.5), ("E6", 0.3), ("G6", 0.25)]:
        vib = note_freq(name) * (1 + 0.006 * np.sin(2 * np.pi * 5.5 * t))
        out[s:] += a * osc("pulse25", vib, m) * decay(m, 2.4)
    bass = [("C3", 0.0, 0.33), ("C3", 0.33, 1.07)]
    for name, at, length in bass:
        bs, bm = seconds(at), seconds(length)
        out[bs:bs + bm] += 0.5 * osc("tri", note_freq(name), bm) * envelope(bm, 0.005, 0.2)
    return normalize(filtered(out, high=7000) * envelope(n, 0.001, 0.25), -1.0)


def click() -> np.ndarray:
    n = seconds(0.035)
    noise = filtered(np.random.default_rng(3).standard_normal(n), 2500) * decay(n, 320)
    tick = osc("sine", 1700, n) * decay(n, 160)
    return normalize((0.5 * noise + tick) * envelope(n, 0.0005, 0.01), -1.0)


# --- Music --------------------------------------------------------------------

CHORDS = {
    "Am": ("A", "C", "E"), "F": ("F", "A", "C"), "C": ("C", "E", "G"),
    "G": ("G", "B", "D"), "E": ("E", "G#", "B"), "Em": ("E", "G", "B"),
}
BASS_ROOT = {"Am": "A2", "F": "F2", "C": "C3", "G": "G2", "E": "E2", "Em": "E2"}


def chord_notes(chord: str, octave: int) -> list[float]:
    """Root position, ascending from the root in `octave`, plus the octave."""
    names = CHORDS[chord]
    base = note_freq(f"{names[0]}{octave}")
    out = []
    for name in names:
        f = note_freq(f"{name}{octave}")
        out.append(f * 2 if f < base else f)
    return out + [base * 2]


class Track:
    """Notes placed on a 16th-note grid, mixed into a loop of fixed length."""

    def __init__(self, bpm: float, bars: int):
        self.step = 60 / bpm / 4
        self.length = seconds(self.step * 16 * bars)
        self.buf = np.zeros(self.length + seconds(3))  # room for tails

    def place(self, at_step: float, sound: np.ndarray, gain: float = 1.0) -> None:
        s = seconds(at_step * self.step)
        self.buf[s:s + len(sound)] += gain * sound[: len(self.buf) - s]

    def note(self, at_step: float, steps: float, shape: str, freq: float, gain: float,
             gate: float = 0.85, attack: float = 0.005, release: float = 0.04,
             vibrato: float = 0.0) -> None:
        n = seconds(steps * self.step * gate) + seconds(release)
        t = np.arange(n) / SR
        f = freq * (1 + vibrato * np.sin(2 * np.pi * 5.5 * t) * np.clip(t / 0.25, 0, 1))
        self.place(at_step, osc(shape, f, n) * envelope(n, attack, release), gain)

    def melody(self, line: list[tuple[str, int]], shape: str, gain: float, **kw) -> None:
        at = 0
        for name, steps in line:
            if name != "r":
                self.note(at, steps, shape, note_freq(name), gain, **kw)
            at += steps

    def echo(self, delay_steps: float, feedback: float, repeats: int = 3) -> None:
        d = seconds(delay_steps * self.step)
        dry = self.buf.copy()
        for i in range(1, repeats + 1):
            self.buf[d * i:] += dry[: len(dry) - d * i] * feedback**i

    def render(self, peak_db: float) -> np.ndarray:
        loop = self.buf[: self.length].copy()
        tail = self.buf[self.length:]
        # Whatever rings past the end belongs at the start of the next pass.
        for i in range(0, len(tail), self.length):
            chunk = tail[i:i + self.length]
            loop[: len(chunk)] += chunk
        return normalize(loop, peak_db)


def drum_kick() -> np.ndarray:
    n = seconds(0.18)
    t = np.arange(n) / SR
    return osc("sine", 45 + 110 * np.exp(-t * 30), n) * decay(n, 22)


def drum_snare(rng: np.random.Generator) -> np.ndarray:
    n = seconds(0.14)
    body = osc("sine", 190, n) * decay(n, 40)
    return 0.4 * body + filtered(rng.standard_normal(n), 1000, 7000) * decay(n, 28)


def drum_hat(rng: np.random.Generator) -> np.ndarray:
    n = seconds(0.04)
    return filtered(rng.standard_normal(n), 7000) * decay(n, 110)


LEVEL_CHORDS = ["Am", "F", "C", "G", "Am", "F", "G", "E",
                "F", "G", "Em", "Am", "F", "G", "E", "E"]

LEVEL_LEAD = [
    ("A4", 4), ("C5", 2), ("E5", 2), ("A5", 4), ("G5", 2), ("E5", 2),
    ("F5", 4), ("E5", 2), ("C5", 2), ("A4", 4), ("C5", 4),
    ("E5", 4), ("G5", 2), ("E5", 2), ("C5", 4), ("D5", 2), ("E5", 2),
    ("D5", 6), ("B4", 2), ("G4", 4), ("B4", 4),
    ("A4", 4), ("C5", 2), ("E5", 2), ("A5", 4), ("B5", 2), ("C6", 2),
    ("A5", 4), ("F5", 2), ("A5", 2), ("C6", 4), ("A5", 4),
    ("G5", 4), ("F5", 2), ("E5", 2), ("D5", 4), ("B4", 4),
    ("G#4", 4), ("B4", 4), ("E5", 4), ("G#5", 4),
    ("C6", 2), ("A5", 2), ("F5", 2), ("A5", 2), ("C6", 4), ("A5", 4),
    ("B5", 2), ("G5", 2), ("D5", 2), ("G5", 2), ("B5", 4), ("G5", 4),
    ("E5", 2), ("G5", 2), ("B5", 2), ("G5", 2), ("E6", 4), ("B5", 4),
    ("A5", 6), ("E5", 2), ("C5", 4), ("E5", 4),
    ("F5", 4), ("A5", 2), ("C6", 2), ("A5", 4), ("F5", 4),
    ("G5", 4), ("B5", 2), ("D6", 2), ("B5", 4), ("G5", 4),
    ("G#5", 4), ("E5", 2), ("G#5", 2), ("B5", 4), ("E6", 4),
    ("D6", 4), ("B5", 2), ("G#5", 2), ("E5", 4), ("r", 4),
]


def level_music() -> np.ndarray:
    """140 bpm in A minor: driving bass, a busy arpeggio, a lead, and drums."""
    rng = np.random.default_rng(4)
    tr = Track(bpm=140, bars=len(LEVEL_CHORDS))
    kick, hats, snares = drum_kick(), [drum_hat(rng) for _ in range(8)], [
        drum_snare(rng) for _ in range(4)]
    for bar, chord in enumerate(LEVEL_CHORDS):
        b = bar * 16
        root = note_freq(BASS_ROOT[chord])
        for e in range(8):
            f = root * (2 if e % 2 else 1)
            tr.note(b + 2 * e, 2, "tri", f, 0.55, gate=0.8, release=0.02)
        arp = chord_notes(chord, 4)
        for s in range(16):
            tr.note(b + s, 1, "pulse12", arp[s % 4], 0.07, gate=0.6, release=0.02)
        for s in (0, 8, 10 if bar % 2 else 8):
            tr.place(b + s, kick, 0.7)
        for s in (4, 12):
            tr.place(b + s, snares[(bar + s) % 4], 0.32)
        for s in range(0, 16, 2):
            tr.place(b + s, hats[(bar * 8 + s) % 8], 0.06 if s % 4 else 0.035)
    tr.melody(LEVEL_LEAD, "pulse25", 0.22, gate=0.85, vibrato=0.004)
    return tr.render(-3.0)


MENU_CHORDS = ["C", "Am", "F", "G", "C", "Am", "F", "G"]

MENU_LEAD = [
    ("E5", 8), ("G5", 4), ("E5", 4),
    ("C5", 8), ("A4", 8),
    ("A4", 4), ("C5", 4), ("F5", 8),
    ("E5", 4), ("D5", 4), ("B4", 8),
    ("E5", 8), ("G5", 4), ("C6", 4),
    ("B5", 8), ("A5", 8),
    ("F5", 4), ("A5", 4), ("G5", 4), ("F5", 4),
    ("D5", 8), ("r", 8),
]


def menu_music() -> np.ndarray:
    """92 bpm, C major, no drums: a soft lead over an echoing arpeggio."""
    arps = Track(bpm=92, bars=len(MENU_CHORDS))
    for bar, chord in enumerate(MENU_CHORDS):
        tones = chord_notes(chord, 4)
        for e, i in enumerate([0, 2, 1, 3, 2, 1, 3, 2]):
            arps.note(bar * 16 + 2 * e, 2, "pulse12", tones[i], 0.09, gate=0.5, release=0.06)
    arps.echo(delay_steps=3, feedback=0.35)

    tr = Track(bpm=92, bars=len(MENU_CHORDS))
    tr.buf += arps.buf
    for bar, chord in enumerate(MENU_CHORDS):
        root = note_freq(BASS_ROOT[chord])
        for half in (0, 8):
            tr.note(bar * 16 + half, 8, "tri", root, 0.45, gate=0.92, attack=0.01, release=0.15)
    tr.melody(MENU_LEAD, "tri", 0.4, gate=0.92, attack=0.02, release=0.12, vibrato=0.006)
    return tr.render(-3.0)


def main() -> None:
    sfx = ROOT / "audio" / "sfx"
    music = ROOT / "audio" / "music"
    write_wav(sfx / "meow.wav", meow())
    write_wav(sfx / "cronch.wav", cronch())
    write_wav(sfx / "heart.wav", heart())
    write_wav(sfx / "jump.wav", jump())
    write_wav(sfx / "level_complete.wav", level_complete())
    write_wav(sfx / "click.wav", click())
    write_wav(music / "menu.wav", menu_music(), loop=True)
    write_wav(music / "level.wav", level_music(), loop=True)


if __name__ == "__main__":
    main()
