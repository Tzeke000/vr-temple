# vr.sh: no-bot
# VOICE MIC UNIT SUITE (Zeke 10-25 "my game mic cuts out" fix): runs the game's offline mic selftest
# (project scripts/voice_selftest.gd via --voiceselftest) on a headless desktop client, then decodes the Opus it wrote
# with the SAME decoder my ears use (vr_hear.py → PyAV libopus) and measures the pitch.
#   R  48 k / 44.1 k capture, encoder told the right vs wrong input rate → 440 Hz only when told the device's rate
#   G  voice gate A/B on natural speech at Zeke's measured levels (−35 / −41 dBFS): coverage, fragments, 1 sentence = 1 line
#   P  pause mid-line → footer at once, stale ring dropped on resume     X  which headset states pause the mic
#   I  Godot's stuck-"active" input quirk + the off→on restart          D  the [voice-diag] line is flushed to the log
# Also proves vr_hear.py's decoder (it decoded PyAV's packed-stereo output as mono = an octave down until 10-25).
# Speech: a natural recording (my voice reference, local only — never committed) cut into single sentences.
import os, subprocess, sys, struct, re
try: import av, scipy                     # vr.sh runs suites with the system python3; the decoder lives in my V100 venv
except ImportError: os.execv("/home/iris/venvs/iris-v100/bin/python", ["/home/iris/venvs/iris-v100/bin/python", os.path.abspath(__file__)])
import numpy as np
sys.path.insert(0, "/home/iris/IRIS/scripts/vr")
P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = "/home/iris/.local/bin/godot"
T = "/tmp/vtest"; OUT = T + "/out"; WAVS = T + "/wavs"
REF = "/home/iris/IRIS/state/voice_refs/refA_32s.wav"
os.makedirs(WAVS, exist_ok=True)
cuts = {"s1": (0.3, 5.0), "s3": (9.8, 14.7), "all": (0.0, 99.0)}     # s3 has a 0.56 s pause mid-sentence
for k, (a, b) in cuts.items():
    p = f"{WAVS}/{k}.wav"
    if not os.path.exists(p):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", REF, "-ss", str(a), "-to", str(b), "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le", p], check=True)
for f in os.listdir(OUT) if os.path.isdir(OUT) else []: os.remove(os.path.join(OUT, f))
env = dict(os.environ, XDG_DATA_HOME=T + "/xdg")
r = subprocess.run(["timeout", "240", G, "--headless", "--path", P, "--", "--desktop", "--voiceselftest=" + OUT, "--voice-diag=2",
                    f"--voiceselftest-wavs=1:{WAVS}/s1.wav,1:{WAVS}/s3.wav,{WAVS}/all.wav"], env=env, capture_output=True, text=True, errors="replace")
open(T + "/selftest.log", "w").write(r.stdout + r.stderr)
for l in r.stdout.splitlines():
    if l.startswith("[vst]") or l.startswith("PASS") or l.startswith("FAIL") or "SCRIPT ERROR" in l: print(l)
if "[vst] done" not in r.stdout: print("FAIL selftest did not finish (see /tmp/vtest/selftest.log)")

# R: decode + pitch
from vr_hear import decode_opus
def pitch(path):
    raw = open(path, "rb").read(); n = 0; i = 0
    while i + 6 <= len(raw):
        fi, ln = struct.unpack_from("<IH", raw, i); i += 6 + ln; n += 1
    x = decode_opus(__import__("pathlib").Path(path), {"opus": {"rate": 48000, "frame_size": 960}, "frames": n})   # → 16 kHz
    x = x[3200:-1600]                                           # skip the codec's start-up
    spec = np.abs(np.fft.rfft(x * np.hanning(x.size)))
    return np.argmax(spec) * 16000.0 / x.size, x.size / 16000.0
for dev in (48000, 44100):
    for told in (48000, 44100):
        p = f"{OUT}/rate_dev{dev}_told{told}.opus"
        if not os.path.exists(p): print("FAIL R missing", p); continue
        hz, secs = pitch(p)
        want = 440.0 * told / dev                      # told 44.1 k for 48 k audio ⇒ stretched ⇒ lower
        print(f"[R] captured {dev} Hz, encoder told {told} Hz → decoded {hz:.1f} Hz over {secs:.2f} s (expect {want:.0f})")
        if dev == told: print(("PASS " if abs(hz - 440) < 3 else "FAIL ") + f"R told the device's rate ({dev}) → 440 Hz")
        else: print(("PASS " if abs(hz - want) < 4 else "FAIL ") + f"R told the WRONG rate ({told} for a {dev} device) → pitch shifts to {want:.0f} Hz (why the encoder must use the device rate)")
