extends RefCounted
## SFX DUCKING (d7b-rest-1115, 7B combat kit, list: none). Zeke VR 11-14 23:14: "the fire is kind of LOUD when I'm flying
## around" — he kept missing my voice ⇒ ducking UNDER SPEECH is the priority; loud gun / power sounds duck the music.
## ONE place for the mix rules (vrgame-audio-voice §6: duck 6–10 dB under voice, fast attack, ~0.5 s release), built as
## Godot SIDECHAIN COMPRESSORS (the same tool flycar_fx's siren uses — no per-frame script, no volume tweening):
##   bus layout (Godot mixes the HIGHEST index first, so a key bus must sit ABOVE the bus it ducks):
##     Master ← Music ← (DJMix / stage buses)        Music: a compressor keyed on Voice (speech) + one keyed on Loud
##            ← SFX   ← Loud (guns, fire, sonic)     SFX:   a compressor keyed on Voice — every sound effect, the loud ones
##            ← Voice                                        INCLUDED (they send through SFX), goes under a voice
##   speech is NEVER ducked (Voice carries friends, Iris, the PA, the megaphone).
##   Loud sends INTO SFX, so the player's SFX volume slider still sets it, and the speech duck covers it too.
## Numbers — ⚠ Godot's compressor is NOT the textbook curve: its detector is 2.0814 × linear_to_db(peak / threshold)
## (audio_effect_compressor.cpp), so reduction = 2.0814 × (key peak dB − threshold) × (1 − 1/ratio). MEASURED in sfx_duck_unit
## M1/M2/M4 (11-15: the textbook curve predicted 12 dB, the mix ducked 24). reduction_db() below is Godot's curve.
##   VOICE_DUCK  threshold −20 dB, ratio 2: a voice peaking −14…−10 dBFS takes SFX/Music down 6…10 dB, a whisper (−30) nothing
##   LOUD_DUCK   threshold −16 dB, ratio 2: a gunshot / fire burst peaking −8…−4 dBFS dips the music 8…12 dB, 0.35 s release
##   (⚠ flycar_fx's siren compressor (−30, 8:1) was tuned on the textbook curve: under a −14 dBFS voice it ducks ~29 dB, not
##   6–10 — and the siren also sits under the SFX duck now. Flagged, not changed here: flycar_fx_unit FX6 pins it.)
## The bus names are a contract: firearm.gd / fire_sfx.gd / sonic_* play on SfxDuck.loud_bus().
const LOUD := "Loud"
const VOICE_DUCK := {"threshold": -20.0, "ratio": 2.0, "attack_us": 2000.0, "release_ms": 450.0}
const LOUD_DUCK := {"threshold": -16.0, "ratio": 2.0, "attack_us": 1000.0, "release_ms": 350.0}

## the bus a LOUD effect should play on (Loud if the layout has it, else SFX, else Master — headless / tools)
static func loud_bus() -> StringName:
	if AudioServer.get_bus_index(LOUD) >= 0: return LOUD
	return &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"

## build the Loud bus + the four ducks. Idempotent (safe to call again after a bus layout change). → {loud, ducks}
static func ensure() -> Dictionary:
	if AudioServer.get_bus_index("SFX") < 0 or AudioServer.get_bus_index("Voice") < 0: return {"loud": -1, "ducks": 0}
	var li := AudioServer.get_bus_index(LOUD)
	if li < 0:
		AudioServer.add_bus()                                  # appended LAST ⇒ mixed before every bus it keys
		li = AudioServer.bus_count - 1
		AudioServer.set_bus_name(li, LOUD)
	AudioServer.set_bus_send(li, "SFX")
	var n := 0
	n += _duck("SFX", "Voice", VOICE_DUCK)
	if AudioServer.get_bus_index("Music") >= 0:
		n += _duck("Music", "Voice", VOICE_DUCK)
		n += _duck("Music", LOUD, LOUD_DUCK)
	return {"loud": li, "ducks": n}

## one sidechain compressor on `bus` keyed on `key` (added once; an existing one is re-tuned) → 1 if present after the call
static func _duck(bus: String, key: String, p: Dictionary) -> int:
	var bi := AudioServer.get_bus_index(bus)
	if bi < 0 or AudioServer.get_bus_index(key) < 0: return 0
	var c: AudioEffectCompressor = null
	for k in AudioServer.get_bus_effect_count(bi):
		var ef := AudioServer.get_bus_effect(bi, k)
		if ef is AudioEffectCompressor and str((ef as AudioEffectCompressor).sidechain) == key: c = ef
	if c == null:
		c = AudioEffectCompressor.new(); c.sidechain = key
		AudioServer.add_bus_effect(bi, c)
	c.threshold = float(p.threshold); c.ratio = float(p.ratio); c.attack_us = float(p.attack_us); c.release_ms = float(p.release_ms); c.gain = 0.0
	return 1

## a LISTENING effect (an analyzer / capture that drives visuals — the DJ's LED wall, the beat lights) goes FIRST on its bus,
## before any duck: lights must follow the MUSIC, not dip every time someone talks or a gun fires. → its index (0).
static func add_pre_duck(bus: String, effect: AudioEffect) -> int:
	var bi := AudioServer.get_bus_index(bus)
	if bi < 0: return -1
	AudioServer.add_bus_effect(bi, effect, 0)
	return 0

## the steady-state reduction a Godot compressor with these params applies for a key PEAKING at `key_db` (dBFS) — Godot's own
## curve (the 2.0814 detector factor), checked against a measured mix in sfx_duck_unit M4
const GODOT_DET_K := 2.08136898
static func reduction_db(p: Dictionary, key_db: float) -> float:
	if key_db <= float(p.threshold): return 0.0
	return GODOT_DET_K * (key_db - float(p.threshold)) * (1.0 - 1.0 / float(p.ratio))

## (tests / debug) every duck present: [{bus, key, threshold, ratio}]
static func describe() -> Array:
	var out := []
	for b in ["SFX", "Music"]:
		var bi := AudioServer.get_bus_index(b)
		if bi < 0: continue
		for k in AudioServer.get_bus_effect_count(bi):
			var ef := AudioServer.get_bus_effect(bi, k)
			if ef is AudioEffectCompressor and str((ef as AudioEffectCompressor).sidechain) != "":
				out.append({"bus": b, "key": str((ef as AudioEffectCompressor).sidechain), "threshold": (ef as AudioEffectCompressor).threshold, "ratio": (ef as AudioEffectCompressor).ratio})
	return out
