# NPC voice barks + robot servos (npc9d4, 2026-11-27)
Generated on the server by harness `tools/npc_barks.py` (Piper TTS + ffmpeg). No third-party audio.
- `spar/*.ogg` — Piper voice **en_US-kathleen-low** (dataset github.com/rhasspy/dataset-voice-kathleen, **CC0**), robot filter (70 Hz ring mod + bitcrush + echo).
- `master/*.ogg` — Piper voice **en_US-joe-medium** (huggingface.co/rhasspy/piper-voices en/en_US/joe/medium, dataset github.com/OHF-Voice/voice-datasets, **CC0**).
- `robot/servo_*.ogg` — synthesized (ffmpeg aevalsrc swept buzz + hiss), ours, CC0.
Hit sounds and footsteps reuse Kenney's CC0 packs (assets/sfx/impact, assets/sfx/footsteps).

Files — `spar/` and `master/`: greet_0..2, hurt_0..2, angry_0..2, taunt_0..2, scared_0..2, death_0..2 · `robot/`: servo_0..2
