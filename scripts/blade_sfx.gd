extends RefCounted
## BLADE SOUNDS PER MATERIAL (bug pass 3, Zeke 10-28) — what a blade SOUNDS and FEELS like as it meets each material.
## pierce.gd calls BladeSfx.hit(...) at every bite / cut / drawing slide / pull-out / glance; this picks the sound category,
## its loudness + pitch from the impact speed, plays it (on every peer: Props relays it), and pulses the holding hand(s).
## Research: research/blade_sounds_ice_moon_2026-10-28.md.
##
##  · CATEGORY = <material sound>_<phase>. Phases: stab (a POINT going in), slice (an EDGE biting, or a drawing cut sliding
##    while it's in), pull (coming out), and — for things a blade can NEVER enter (stone, metal, glass, ceramic, ice, tile) —
##    clang (a square knock) or scrape (a glancing skid). Valve's surface-property rule picks between them: the HARD sound only
##    when the hit is fast AND square (hardVelocityThreshold), else the scrape (Source surfaceproperties, GMod wiki).
##  · INTENSITY like Blade & Sorcery's FxModifierCollision: speed mapped over velocityRange 1 → 12 m/s onto 0..1 (BasSDK);
##    volume follows √intensity (−22 dB … 0 dB); pitch is linked to intensity like B&S's pitchEffectLink — a THRUST rises a
##    little with intensity, a STRIKE (clang) falls (a sound mod's account of the base game) — plus ±4 % random pitch and a
##    heavier blade sounding lower. Repeats of one category from one sharp part wait ≥ MIN_GAP (B&S minDelay is 0.5 s for
##    collisions; a drawing cut needs a faster texture, so slices repeat every 0.2 s while the edge keeps moving). One blade =
##    one voice per category: its point and both edges often see the same contact.
##  · HAPTICS (VR, the hand(s) holding it — Haptics.pulse, scaled by Settings ▸ Comfort): a stab = a firm thump, a slice = a
##    light tick, a scrape = a longer buzz, a clang = a sharp jolt, a pull = a soft tick. B&S drives haptics from an
##    intensity curve too (FxModuleHaptic.hapticIntensityCurve).
## Sounds: CC0 only (Kenney + OpenGameArt) — assets/sfx/blade/SOURCES.md lists every file's source + licence.

const DIR := "res://assets/sfx/blade/"
const V_MIN := 1.0                 ## B&S velocityRange (1, 12) m/s
const V_MAX := 12.0
const CLANG_V := 1.5               ## a hard glance knocks (clang) only if its into-the-surface speed is ≥ this …
const CLANG_SQUARE := 0.6          ## … and the hit is square enough (v_n ≥ 0.6·|v|); otherwise it skids (scrape)
const MIN_GAP := {"slice": 0.2, "scrape": 0.25}
const MIN_GAP_DEFAULT := 0.12

## material key (pierce.gd's MATS keys, or a materials.json family) → [sound material, pitch ×, volume dB]
const SOUND_OF := {
	"wood": ["wood", 1.0, 0.0], "wood_pine": ["wood", 1.05, 0.0], "wood_oak": ["wood", 0.92, 0.0],
	"plastic": ["wood", 1.35, -4.0],                         # a hard tick: the wood thunk pitched up, quieter
	"leather": ["leather", 1.0, 0.0],
	"flesh": ["flesh", 1.0, 0.0], "skin": ["flesh", 1.05, 0.0], "gel": ["flesh", 1.1, -2.0],
	"rubber": ["rubber", 1.0, 0.0], "bouncy": ["rubber", 1.1, 0.0], "elastomer": ["rubber", 1.0, 0.0],
	"fabric": ["cloth", 1.0, 0.0], "cloth": ["cloth", 1.0, 0.0], "carpet": ["cloth", 0.85, -2.0], "foam": ["cloth", 0.8, -6.0],
	"grass": ["cloth", 0.9, -6.0], "sand": ["cloth", 0.7, -4.0],
	"stone": ["stone", 1.0, 0.0], "marble": ["stone", 1.1, 0.0], "tile": ["stone", 1.2, -1.0],
	"ceramic": ["stone", 1.35, -2.0], "glass": ["stone", 1.5, -3.0], "ice": ["stone", 1.25, -2.0],
	"metal": ["metal", 1.0, 0.0]}
## the materials a blade can never enter (their phases are clang / scrape)
const HARD := ["stone", "metal"]
const CATS := ["wood_stab", "wood_slice", "wood_pull", "leather_stab", "leather_slice", "leather_pull", "flesh_stab", "flesh_slice",
	"flesh_pull", "rubber_stab", "rubber_slice", "rubber_pull", "cloth_stab", "cloth_slice", "cloth_pull", "stone_clang", "stone_scrape",
	"metal_clang", "metal_scrape"]
const CAT_DB := {"stone_scrape": -4.0, "metal_scrape": -5.0, "cloth_stab": -3.0, "cloth_pull": -6.0, "wood_pull": -4.0,
	"leather_pull": -3.0, "flesh_pull": -4.0, "rubber_pull": -5.0, "metal_clang": -1.0}
## haptic [amp at 0, amp at 1, seconds, freq Hz (0 = runtime default)]
const FEEL := {"stab": [0.35, 0.95, 0.06, 0.0], "slice": [0.2, 0.5, 0.035, 320.0], "pull": [0.15, 0.35, 0.03, 0.0],
	"clang": [0.5, 1.0, 0.05, 0.0], "scrape": [0.18, 0.5, 0.14, 160.0]}

static var heard: Array = []       ## the last blade sounds (tests): [{cat, mat, I, db, pitch, src, phase, haptic}]
static var count := 0
static var _streams := {}          ## cat → [AudioStream]
static var _last := {}             ## "<node id>:<cat>" → msec

## the sound material for a material key: "wood" / "leather" / "flesh" / "rubber" / "cloth" / "stone" / "metal"
static func sound_mat(key: String) -> Array:
	if SOUND_OF.has(key): return SOUND_OF[key]
	var fam := str(load("res://scripts/materials.gd").family(key))
	return SOUND_OF.get(fam, ["stone", 1.0, 0.0])

## which category a blade event makes. phase = "stab" | "slice" | "pull" | "glance"; v_n = speed INTO the surface,
## v_t = speed along it. A soft-material glance (not enough to go in) → "" (the ordinary impact sound covers it).
static func category(key: String, phase: String, v_n: float, v_t: float) -> String:
	var sm: String = sound_mat(key)[0]
	if sm in HARD:
		if phase == "pull" or phase == "slice" or phase == "stab": return sm + "_scrape"   # (can't be in — defensive)
		var v := sqrt(v_n * v_n + v_t * v_t)
		return sm + ("_clang" if v_n >= CLANG_V and v_n >= CLANG_SQUARE * v else "_scrape")
	if phase == "glance": return ""
	return sm + "_" + phase

static func intensity(v: float) -> float:
	return clampf((v - V_MIN) / (V_MAX - V_MIN), 0.0, 1.0)

static func _load_cat(cat: String) -> Array:
	if _streams.has(cat): return _streams[cat]
	var arr := []
	for k in 8:
		var p := DIR + "%s_%02d.ogg" % [cat, k]
		if ResourceLoader.exists(p): arr.append(load(p))
	_streams[cat] = arr
	return arr

## every category has at least one sound that loads (tests)
static func check_all() -> Dictionary:
	var out := {}
	for c in CATS: out[c] = _load_cat(c).size()
	return out

## a blade event from pierce.gd: the sharp part `src` (its node), the material key, phase, speeds, where, blade mass,
## the hands holding it. Picks, logs, plays (locally + relayed), and pulses the holding hand(s).
static func hit(src: Node, key: String, phase: String, v_n: float, v_t: float, at: Vector3, kg: float, hands: Array) -> String:
	var cat := category(key, phase, v_n, v_t)
	if cat == "": return ""
	var owner_node: Node = src.get_parent() if src.get_parent() else src       # per BLADE: its point + two edges see one contact
	var tag := "%d:%s" % [owner_node.get_instance_id(), cat]
	var now := Time.get_ticks_msec()
	var kind := cat.get_slice("_", 1)
	if now - int(_last.get(tag, -100000)) < int(1000.0 * float(MIN_GAP.get(kind, MIN_GAP_DEFAULT))): return ""
	_last[tag] = now
	if _last.size() > 200: _last.clear()
	var sm: Array = sound_mat(key)
	var speed := v_n if kind == "clang" else maxf(v_n, v_t)      # a knock: how hard INTO it; the rest: how fast it moves
	var I := intensity(speed)
	var db: float = lerpf(-22.0, 0.0, sqrt(I)) + float(sm[2]) + float(CAT_DB.get(cat, 0.0))
	var link := (0.94 + 0.12 * I) if kind in ["stab", "slice", "pull", "scrape"] else (1.06 - 0.14 * I)   # thrust rises, strike falls
	var pitch: float = clampf(float(sm[1]) * link * pow(0.4 / clampf(kg, 0.1, 5.0), 0.08) * randf_range(0.96, 1.04), 0.5, 2.0)
	var fl: Array = FEEL.get(kind, FEEL.stab)
	var amp := lerpf(float(fl[0]), float(fl[1]), I)
	for side in hands: Haptics.pulse(side, amp, float(fl[2]), float(fl[3]))
	heard.append({"cat": cat, "mat": key, "phase": phase, "I": snappedf(I, 0.01), "db": snappedf(db, 0.1), "pitch": snappedf(pitch, 0.01),
		"vn": snappedf(v_n, 0.01), "vt": snappedf(v_t, 0.01), "src": str(src.name), "haptic": snappedf(amp, 0.01) if not hands.is_empty() else 0.0, "hands": hands})
	if heard.size() > 30: heard.pop_front()
	count += 1
	play_local(cat, at, db, pitch)
	Props.blade_sfx_send(cat, at, db, pitch)
	return cat

## play one category at a point (here, or relayed from the peer that simulates the blade)
static func play_local(cat: String, at: Vector3, db: float, pitch: float) -> void:
	var imp = Impacts
	if imp == null or not imp._audio: return
	var vp: Viewport = imp.get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam and cam.global_position.distance_to(at) > imp.HEAR_M: return
	var arr := _load_cat(cat)
	if arr.is_empty(): return
	var p: AudioStreamPlayer3D = imp._player()
	p.stream = arr[randi() % arr.size()]
	p.global_position = at
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()

## the hands holding a blade: "L"/"R" for each XR controller with a grip on it (VR); offline tests: test_hands → "R"/"L"
static func holding_sides(blade: Node) -> Array:
	var out := []
	if "_held_grip" in blade:
		for g in (blade._held_grip as Dictionary).keys():
			var n = g
			while n != null and not (n is XRController3D): n = n.get_parent()
			if n: out.append("L" if str((n as XRController3D).tracker).begins_with("left") else "R")
	if out.is_empty():
		var th := int(blade.get_meta("test_hands", 0))
		if th >= 1: out.append("R")
		if th >= 2: out.append("L")
	return out
