#!/usr/bin/env python3
"""SIRENS for Zeke's police + fire-rescue flying cars (flycarsfx-1110, VR-230) — SYNTHESISED here, so no licence to clear
(our own work, CC0 like the rest of our generated SFX). Research + sources: research/flycar_emergency_2026-11-10.md.

  police  an ELECTRONIC siren the way SAE J1849 / CCR Title 13 / GSA K-spec define it (NIJ report 181622, tables 5–6):
          a SQUARE WAVE whose fundamental sweeps 650 → 1500 Hz (J1849: min 650, max 2000, range ≥ 850 Hz)
            WAIL  12 cycles/min (J1849 10–30)   — 2 cycles, 5 s each (rise 2.2 s, fall 2.8 s)
            YELP  200 cycles/min (J1849 150–250) — 10 cycles of 0.3 s
          the loop = wail, wail, yelp (13 s): officers switch to yelp approaching a junction.
          The square wave is band-limited (odd harmonics below Nyquist) and coloured like a horn driver (rolls off past
          ~4 kHz — a real siren speaker can't reproduce 10 kHz edges; it also keeps the headset from fizzing).
  fire    a MECHANICAL "Q"-style siren (a motor-driven rotor chopping air through a stator — pitch = rotor speed × ports):
          wind-up 250 → 1050 Hz over ~3.5 s, a short hold, a long COAST-DOWN back to 250 Hz (the Q2B's clutch is designed
          for "a longer coast-down"); every harmonic (a chopped air column, not a pure square) + an air-rush noise that
          grows with speed, and the level rises with speed (quiet growl at the bottom, a scream at the top). 9.5 s loop.
Both loops start + end on the same pitch and a whole number of cycles (seamless loop). RMS −20 dBFS (≈ speech), peak ≤ −1.

  python3 tools/flycars/make_sirens.py OUT_DIR      → OUT_DIR/siren_police.{wav,ogg}, OUT_DIR/siren_fire.{wav,ogg}
"""
import os, subprocess, sys, wave
import numpy as np

SR = 32000
RMS_DBFS = -20.0                                        # both files' RMS (≈ speech recordings)


def ease_in_out(x):
    return 0.5 - 0.5 * np.cos(np.pi * np.clip(x, 0.0, 1.0))


def police_freq():
    lo, hi = 650.0, 1500.0
    parts = []
    for _ in range(2):                                  # WAIL: 12 cpm (5 s): rise 2.2 s (ease-out), fall 2.8 s
        r = np.arange(int(2.2 * SR)) / (2.2 * SR)
        f = np.arange(int(2.8 * SR)) / (2.8 * SR)
        parts += [lo + (hi - lo) * (1.0 - (1.0 - r) ** 2), hi - (hi - lo) * ease_in_out(f)]
    n = int(0.3 * SR)                                   # YELP: 200 cpm, 10 cycles (triangle-ish: fast rise, fast fall)
    y = np.arange(n) / n
    cyc = np.where(y < 0.45, lo + (hi - lo) * np.clip(y / 0.45, 0, 1) ** 0.8, hi - (hi - lo) * np.clip((y - 0.45) / 0.55, 0, 1) ** 1.2)
    parts += [cyc] * 10
    return np.concatenate(parts)


def fire_freq():
    lo, hi = 250.0, 1050.0
    up = np.arange(int(3.5 * SR)) / SR                  # the motor spins the rotor up: exponential approach
    f_up = lo + (hi - lo) * (1.0 - np.exp(-up / 1.1)) / (1.0 - np.exp(-3.5 / 1.1))
    hold = np.full(int(1.0 * SR), hi)
    dn = np.arange(int(5.0 * SR)) / SR                  # brake off, it COASTS (slower decay than the wind-up)
    f_dn = lo + (hi - lo) * (np.exp(-dn / 1.6) - np.exp(-5.0 / 1.6)) / (1.0 - np.exp(-5.0 / 1.6))
    return np.concatenate([f_up, hold, f_dn])


def whole_cycles(f):
    """scale the pitch track a hair so the loop holds a whole number of cycles (the loop seam lands on phase 0)"""
    cyc = f.sum() / SR
    return f * (round(cyc) / cyc)


def horn(fk):
    """a horn driver's response: flat 500 Hz–3 kHz, gentle roll-off above (−12 dB/oct past 4 kHz)"""
    return 1.0 / (1.0 + (fk / 4000.0) ** 2)


def synth(f, odd_only, tilt, noise_amt, level_track):
    f = whole_cycles(f)
    ph = np.cumsum(f) / SR                              # cycles
    out = np.zeros_like(f)
    for k in range(1, 40):
        if odd_only and k % 2 == 0: continue
        fk = f * k
        g = np.where(fk < SR * 0.45, horn(fk), 0.0) / (k ** tilt)
        out += g * np.sin(2 * np.pi * k * ph)
    if noise_amt > 0:                                   # air rush: white noise, smoothed (one-pole), scaled by speed
        rng = np.random.default_rng(1110)
        n = rng.standard_normal(f.size)
        a = 0.35; y = np.empty_like(n); acc = 0.0
        for i in range(n.size): acc += a * (n[i] - acc); y[i] = acc
        out += noise_amt * y * (f / f.max())
    out *= level_track(f)
    # 8 ms fade-free seam check: the loop starts + ends at the same pitch and phase 0 → no click
    # LOUDNESS: both to RMS_DBFS (speech-recording level), so the in-game volume curve (flycar_fx.siren_db: ≤ −6 dB at
    # 10 m) puts a siren UNDER a voice at 3 m — a square wave at −3 dBFS peak is −4 dB RMS, ~16 dB hotter than speech
    out = out / np.sqrt(np.mean(out ** 2)) * 10 ** (RMS_DBFS / 20)
    return out / max(1.0, np.abs(out).max() / 10 ** (-1 / 20))         # true peak ≤ −1 dBFS (never hit here)


def write(path_base, x):
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2")
    with wave.open(path_base + ".wav", "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", path_base + ".wav", "-c:a", "libvorbis", "-q:a", "4",
                    path_base + ".ogg"], check=True, stdin=subprocess.DEVNULL)


def main(out):
    os.makedirs(out, exist_ok=True)
    pol = synth(police_freq(), odd_only=True, tilt=1.0, noise_amt=0.0, level_track=lambda f: np.ones_like(f))
    fire = synth(fire_freq(), odd_only=False, tilt=1.3, noise_amt=0.25,
                 level_track=lambda f: 0.35 + 0.65 * (f - f.min()) / (f.max() - f.min()))
    write(os.path.join(out, "siren_police"), pol)
    write(os.path.join(out, "siren_fire"), fire)
    for n, x in (("police", pol), ("fire", fire)):
        print(f"siren_{n}: {x.size / SR:.2f} s, peak {20 * np.log10(np.abs(x).max()):.1f} dBFS, rms {20 * np.log10(np.sqrt(np.mean(x ** 2))):.1f}, "
              f"seam step {abs(x[0] - x[-1]):.4f}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "props/flycars")
