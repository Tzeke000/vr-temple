extends Node3D
## FLYING-CAR LAMPS + EMERGENCY (flycarsfx-1110, VR-230 — Zeke 11-10: "for the cars no need to glow but yes add tail lights and
## head lights and siren sounds and flashes for when they are in an emergency call"). Research + sources:
## research/flycar_emergency_2026-11-10.md. A child of Zeke's POLICE / FIRE RESCUE car body (city_skylanes._dress, clients only).
##   LAMPS    head-lamps (warm white, at the nose = −Z) + RED tail lamps (at the rear) + a 2-section roof LIGHTBAR, as small
##            SEPARATE boxes placed on the hull (positions ray-cast on the built .glb, LAMPS below) — Meshy's one texture can't
##            tell the fire car's tail lamps from its red paint. ONE MeshInstance per car (all lamps in one mesh, a channel per
##            vertex in UV.x, the level per channel an INSTANCE uniform): one draw (+ depth), no shadows. No body glow added.
##   CALL     city_skylanes.on_call(k, t) — a pure function of the shared car clock (every peer agrees, nothing is sent).
##            On a call: the lightbar flashes (police red | blue, fire red | white — NFPA 1900: white is allowed in every
##            zone but the rear; the bar sits on the front cab roof), ONE OmniLight throws a STEADY glow of the colours (no shadow, never flashes), and the
##            SIREN plays (police: electronic wail/wail/yelp; fire: mechanical "Q" wind-up + coast-down; make_sirens.py).
##   ★ PHOTOSENSITIVITY (WCAG 2.3.1, the stage's StrobeComfort setting — Settings ▸ Comfort ▸ Stage strobes):
##            full   → 2.0 Hz alternating, 50 % on (SAE J595: 60–120 flashes/min per lamp, 40–60 % on-time) = 2 flashes/s
##            gentle → 1.5 Hz SOFT (a sine, never fully dark) = 1.5 flashes/s; the OmniLight steady in every mode
##            off    → the bar STEADY on (no flashing at all), no OmniLight
##            Every flashing output (each bar half, the OmniLight) also goes through StrobeComfort.Governor with the cap ON in
##            EVERY mode (5 transitions / 1.1 s ⇒ < 2.5 flashes/s by construction): real lightbars flash faster; in VR the
##            cap wins. harness unit/flycar_fx_unit meters each mode with StrobeComfort.max_flashes_per_s and FAILS above.
##   SIREN    bus "Siren" → SFX (the player's SFX volume applies), a COMPRESSOR SIDECHAINED ON "Voice" ducks it under speech;
##            our own distance curve (Godot's max_distance is a cut, not a fade — acoustics.gd): ≤ SIREN_NEAR_DB at ≤ 10 m (6 dB
##            UNDER a friend's voice at 3 m), −6 dB per doubling, gone at HEAR_M (~6 blocks). Doppler ON (the car moves in
##            physics steps). Only while on a call AND within HEAR_M of this client's listener.
const Comfort := preload("res://scripts/strobe_comfort.gd")

## model → lamps (car-local, m; nose −Z). head/tail = the RIGHT lamp (mirrored to −x), [centre, size]; bar = [centre, half
## width]; colours of the bar's left/right halves. Centres = ray hits on the built .glb (flycarsfx-1110, trimesh), the box
## pushed half its depth out of the surface so it never z-fights.
const LAMPS := {
	"police": {"head": [Vector3(0.55, 0.35, -1.88), Vector3(0.24, 0.08, 0.04)],
		"tail": [Vector3(0.42, 0.93, 2.25), Vector3(0.2, 0.06, 0.1)],   # a strip on each thruster pod's top-rear edge (the ring centres read as thruster cores)
		"bar": [Vector3(0.0, 1.17, -0.2), 0.42], "bar_c": [Color(1.0, 0.04, 0.03), Color(0.08, 0.25, 1.0)], "siren": "police"},
	"firefighter": {"head": [Vector3(1.0, 1.2, -3.11), Vector3(0.32, 0.14, 0.04)],
		"tail": [Vector3(1.4, 1.2, 2.98), Vector3(0.24, 0.2, 0.04)],
		"bar": [Vector3(0.0, 2.36, -2.3), 0.55], "bar_c": [Color(1.0, 0.04, 0.03), Color(1.0, 0.95, 0.9)], "siren": "fire"},
}
## (d7c-vert-1115, Zeke 11-15: "the police flying car — it's already made, just add a SERIAL NUMBER") a hull serial on both
## flanks of the POLICE car, aviation-style (a registration in block capitals on the fuselage side): the patrol car flying the
## Skyway wears SERIAL_PATROL, the one parked in the HQ's AIR UNIT hangar SERIAL_HANGAR. SERIAL_AT = [x (the flank: trimesh rays
## on police.glb, x 0.81–0.82 m at y 0.55–0.7, z −0.6…0.6), y, z (behind the AIR UNIT emblem at z −0.45)], car-local, nose −Z.
const SERIAL_PATROL := "LPD-AU 01"
const SERIAL_HANGAR := "LPD-AU 02"
const SERIAL_AT := Vector3(0.83, 0.66, 0.45)
const SERIAL_H := 0.13                          ## m — the letters' cap height (the 9 letters run ≈ 1 m along the flank: z −0.05…0.95)
const SERIAL_INK := Color(0.92, 0.95, 1.0)
## two flat Label3Ds (one a flank, reading nose-ward on each side: −Z is "ahead" for a viewer at ±X), decor, ranged → [right, left]
static func serial_labels(parent: Node3D, text: String, vis := 60.0) -> Array:
	var out := []
	for sx: float in [1.0, -1.0]:
		var lb := TextBoard.mounted(Label3D.new(), parent); lb.name = "Serial" + ("R" if sx > 0.0 else "L"); lb.text = text   # (int7d-1117) printed ON the hull: textui W2
		lb.font_size = 64; lb.pixel_size = SERIAL_H / 46.0; lb.outline_size = 6; lb.outline_modulate = Color(0.02, 0.04, 0.12)
		lb.modulate = SERIAL_INK; lb.double_sided = false; lb.shaded = false
		lb.position = SERIAL_AT * Vector3(sx, 1, 1); lb.rotation = Vector3(0, sx * PI * 0.5, 0)
		lb.visibility_range_end = vis; lb.visibility_range_end_margin = 4.0
		lb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lb.set_meta("serial", text)
		parent.add_child(lb); out.append(lb)
	return out

const HEAD_C := Color(1.0, 0.9, 0.75)          ## warm white
const TAIL_C := Color(1.0, 0.03, 0.02)
const BAR_H := 0.10                            ## m — the bar's height / depth
const BAR_D := 0.20
const FULL_HZ := 2.0                           ## SAE J595 upper bound (120 / min) — already under WCAG's 3
const GENTLE_HZ := 1.5
const DUTY := 0.5
const LOW := 0.0                               ## full: the "off" half is dark (a dim 0.06 still read as lit red at night)
const GENTLE_LOW := 0.3                        ## gentle never goes fully dark: a softer swing
const OMNI_RANGE := 9.0
const OMNI_ENERGY := 1.2
const VIS := 300.0                             ## m — the lamps draw as far as the car does (city_skylanes.VIS)
const HEAR_M := 220.0                          ## m — the siren's audible edge (~6 Lumen blocks of 37.5 m)
const FADE0 := 150.0                           ## m — it fades to silence from here to HEAR_M
const SIREN_NEAR_DB := -6.0                    ## dB at ≤ 10 m (a friend's voice at 3 m plays at 0 dB: acoustics.gd)
const SIREN_REF_M := 10.0
const BUS := "Siren"

var model := ""
var k := -1                                    ## the car's index in city_skylanes
var sky: Node                                  ## city_skylanes (on_call, clock)
var lamps: MeshInstance3D
var omni: OmniLight3D
var siren: AudioStreamPlayer3D
var calling := false
var last_lv := Vector4.ZERO                    ## (tests / stills) the levels last applied: head, tail, bar L, bar R
var _gov := [Comfort.Governor.new(), Comfort.Governor.new(), Comfort.Governor.new()]   ## bar L, bar R, omni
var _mode := "full"
var _mode_t := -1.0

static var _mat: ShaderMaterial
const _SHADER := """shader_type spatial;
render_mode shadows_disabled, cull_back;
global uniform float city_lights;
instance uniform vec4 lv = vec4(1.0, 1.0, 0.0, 0.0);   // head, tail, bar left, bar right (0..1)
varying float ch;
void vertex() {
	int c = int(UV.x + 0.5);
	ch = c == 0 ? lv.x : (c == 1 ? lv.y : (c == 2 ? lv.z : lv.w));
}
void fragment() {
	ALBEDO = COLOR.rgb * 0.06; ROUGHNESS = 0.15; METALLIC = 0.0;   // the lens, unlit (dark: the call light above must not light it up)
	EMISSION = COLOR.rgb * ch * mix(2.5, 4.0, city_lights);
}
"""

static func material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new(); sh.code = _SHADER
		_mat = ShaderMaterial.new(); _mat.shader = sh
	return _mat

## ---- calls (city_skylanes.on_call delegates here: pure + testable without the city) ----
## A service car is ON A CALL in some CALL_SLOT-long slots of the shared car clock: a pure function of (car, clock), so every
## peer agrees and nothing is sent. Tests + stills: force_call[k] = true/false, or IRIS_FLYCAR_CALL=all|none.
const CALL_SLOT := 120.0            ## s — a call lasts one slot
const CALL_PCT := 35                ## % of slots a service car is on a call
static var force_call := {}         ## car index → bool (tests, stills)
static func call_at(k: int, model_name: String, t: float, env := "") -> bool:
	if not LAMPS.has(model_name): return false
	if force_call.has(k): return bool(force_call[k])
	if env == "all": return true
	if env == "none": return false
	var slot := floori((t + 41.0 * k) / CALL_SLOT)
	return absi(hash(Vector2i(slot, k))) % 100 < CALL_PCT

## ---- the pure patterns (tests meter these) ----
## the bar's two halves (left, right) 0..1 at clock time t, comfort mode m, on a call (before the governor)
static func bar_levels(m: String, t: float) -> Vector2:
	match m:
		"off": return Vector2(0.8, 0.8)                                       # steady: no flash at all
		"gentle":
			var hz := minf(GENTLE_HZ, Comfort.GENTLE_MAX_HZ)
			var a := 0.5 - 0.5 * cos(fmod(t * hz, 1.0) * TAU)
			return Vector2(lerpf(GENTLE_LOW, 1.0, a), lerpf(GENTLE_LOW, 1.0, 1.0 - a))
	var on := fmod(t * FULL_HZ, 1.0) < DUTY
	return Vector2(1.0 if on else LOW, LOW if on else 1.0)

## the OmniLight: [energy 0..1, colour mix 0 = the left colour … 1 = the right]. It is the one output that can light a
## WHOLE WALL (a large field), so it NEVER flashes, in any mode: a steady glow of the two colours mixed (full 0.6, gentle 0.4),
## none when strobes are off. Only the small bar flashes (WCAG 2.3.1's general-flash limit is about large areas; the red-flash
## rule is about saturated red changes — a steady wall keeps both out of reach).
static func omni_level(m: String, _t: float) -> Vector2:
	match m:
		"off": return Vector2(0.0, 0.5)
		"gentle": return Vector2(0.4, 0.5)
	return Vector2(0.6, 0.5)

## relative luminance of the omni's light (what the WCAG meter sees on a wall it lights)
static func omni_lum(model_name: String, m: String, t: float) -> float:
	var o := omni_level(m, t)
	var cs: Array = LAMPS[model_name].bar_c
	var c: Color = (cs[0] as Color).lerp(cs[1], o.y)
	return o.x * (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b)

## the siren's level (game dB) at d metres
static func siren_db(d: float) -> float:
	if d >= HEAR_M: return -80.0
	var db := SIREN_NEAR_DB - 20.0 * log(maxf(d, SIREN_REF_M) / SIREN_REF_M) / log(10.0)
	if d > FADE0: db += linear_to_db(maxf(1.0 - (d - FADE0) / (HEAR_M - FADE0), 0.0001))
	return maxf(db, -80.0)

## the Siren bus: → SFX, a compressor keyed on Voice (speech > SFX — a siren never drowns a friend talking)
static func ensure_bus() -> int:
	var i := AudioServer.get_bus_index(BUS)
	if i != -1: return i
	AudioServer.add_bus()                  # appended LAST: processed before the buses it sends to (Godot mixes high → low)
	i = AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, BUS)
	AudioServer.set_bus_send(i, "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master")
	var c := AudioEffectCompressor.new()
	c.sidechain = "Voice"                  # vrgame-audio-voice §6: duck 6–10 dB under voice, fast attack, ~0.5 s release
	c.threshold = -30.0; c.ratio = 8.0; c.attack_us = 2000.0; c.release_ms = 500.0; c.gain = 0.0
	AudioServer.add_bus_effect(i, c)
	return i

## ---- the node ----
func setup(model_name: String, car_k: int, skylanes: Node) -> void:
	model = model_name; k = car_k; sky = skylanes; name = "FX"
	var spec: Dictionary = LAMPS[model]
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [1.0, -1.0]:
		_box(st, spec.head[0] * Vector3(sx, 1, 1) + Vector3(0, 0, -0.5 * spec.head[1].z), spec.head[1], HEAD_C, 0)
		_box(st, spec.tail[0] * Vector3(sx, 1, 1) + Vector3(0, 0, 0.5 * spec.tail[1].z), spec.tail[1], TAIL_C, 1)
	var bc: Vector3 = spec.bar[0]; var hw: float = spec.bar[1]
	_box(st, bc + Vector3(-hw * 0.5, BAR_H * 0.5, 0), Vector3(hw * 0.96, BAR_H, BAR_D), spec.bar_c[0], 2)   # left half
	_box(st, bc + Vector3(hw * 0.5, BAR_H * 0.5, 0), Vector3(hw * 0.96, BAR_H, BAR_D), spec.bar_c[1], 3)    # right half
	lamps = MeshInstance3D.new(); lamps.name = "Lamps"; lamps.mesh = st.commit()
	lamps.material_override = material()
	lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamps.visibility_range_end = VIS; lamps.visibility_range_end_margin = 10.0
	add_child(lamps); Solid.decor(lamps)                 # no collider by design (the collision audit skips decor)
	_apply(Vector4(1, 1, 0, 0))
	if model == "police": serial_labels(self, SERIAL_PATROL, 60.0)   # (d7c-vert-1115) its hull serial

## an axis box (centre c, size s) in one colour, its channel in UV.x
static func _box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color, chan: int) -> void:
	var h := s * 0.5
	var faces := [[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT], [Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT],
		[Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT]]
	for f in faces:
		var n: Vector3 = f[0]; var u: Vector3 = f[1]; var v: Vector3 = f[2]
		var o := c + n * h; var du := u * h; var dv := v * h
		var q := [o - du - dv, o - du + dv, o + du + dv, o + du - dv]
		# wind so the face's front is n (Godot: clockwise front faces)
		if (q[1] - q[0]).cross(q[2] - q[0]).dot(n) > 0.0: q.reverse()
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_color(col); st.set_uv(Vector2(chan, 0)); st.set_normal(n); st.add_vertex(q[i])   # flat (generate_normals smoothed the corners)

func _apply(lv: Vector4) -> void:
	last_lv = lv
	lamps.set_instance_shader_parameter("lv", lv)

func _process(_d: float) -> void:
	if sky == null or not is_instance_valid(sky): return
	var t: float = sky.hold_t if float(sky.hold_t) >= 0.0 else sky.clock_now()
	var real := Time.get_ticks_msec() * 0.001
	if real - _mode_t > 0.5 or _mode_t < 0.0: _mode = Comfort.mode(); _mode_t = real
	var on: bool = sky.on_call(k, t)
	if on != calling: calling = on; _set_call(on)
	if not on:
		if last_lv.z != 0.0 or last_lv.w != 0.0 or last_lv.x != 1.0: _apply(Vector4(1, 1, 0, 0))
		return
	var b := bar_levels(_mode, t)
	# the governor runs on REAL time (what the eye sees): the client's car clock runs 0.75–1.35× the wall (city_skylanes
	# _clock), which would speed a 2 Hz pattern to 2.7 Hz — the governor holds the cap whatever the clock does
	var l: float = _gov[0].step(b.x, real, true); var r: float = _gov[1].step(b.y, real, true)
	_apply(Vector4(1, 1, l, r))
	_omni(t, real)
	_siren_level()

## (tests) what the screen gets: the pattern at car-clock t through this car's governors at real time `real`
func levels_at(t: float, real: float, m: String) -> Vector3:
	var b := bar_levels(m, t)
	return Vector3(_gov[0].step(b.x, real, true), _gov[1].step(b.y, real, true), _gov[2].step(omni_level(m, t).x, real, true))

func _set_call(on: bool) -> void:
	if on:
		if omni == null:
			omni = OmniLight3D.new(); omni.name = "CallLight"; omni.shadow_enabled = false
			omni.omni_range = OMNI_RANGE; omni.light_specular = 0.2
			omni.distance_fade_enabled = true; omni.distance_fade_begin = 90.0; omni.distance_fade_length = 20.0
			omni.position = (LAMPS[model].bar[0] as Vector3) + Vector3(0, 0.9, 0)
			add_child(omni)
		if siren == null and DisplayServer.get_name() != "headless":
			_make_siren()
	if omni: omni.visible = on
	if siren and not on: siren.stop()
	if not on:
		for g in _gov: g.ext = -1.0; g.dir = 0; g.trans.clear()

func _omni(t: float, real: float) -> void:
	if omni == null: return
	var o := omni_level(_mode, t)
	var e: float = _gov[2].step(o.x, real, true)
	omni.visible = e > 0.01
	var cs: Array = LAMPS[model].bar_c
	omni.light_color = (cs[0] as Color).lerp(cs[1], o.y)
	omni.light_energy = OMNI_ENERGY * e

func _make_siren() -> void:
	var p := "res://props/flycars/siren_%s.ogg" % LAMPS[model].siren
	if not ResourceLoader.exists(p): return
	var s = load(p)
	if s is AudioStreamOggVorbis: (s as AudioStreamOggVorbis).loop = true
	siren = AudioStreamPlayer3D.new(); siren.name = "Siren"; siren.stream = s
	ensure_bus(); siren.bus = BUS
	siren.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED   # our own curve (siren_db)
	siren.max_distance = 0.0; siren.max_db = 0.0; siren.attenuation_filter_db = 0.0; siren.volume_db = -80.0
	siren.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP   # the car moves in physics steps
	siren.panning_strength = 1.0
	siren.position = LAMPS[model].bar[0]
	add_child(siren)

func _siren_level() -> void:
	if siren == null: return
	var cam := get_viewport().get_camera_3d()
	var d := cam.global_position.distance_to(siren.global_position) if cam else INF
	var db := siren_db(d)
	if db <= -79.0:
		if siren.playing: siren.stop()
		return
	siren.volume_db = db
	if not siren.playing:
		# Doppler needs the LISTENER tracked too (Camera3D.doppler_tracking): only players that opt in (this one) shift
		if cam and cam.doppler_tracking == Camera3D.DOPPLER_TRACKING_DISABLED: cam.doppler_tracking = Camera3D.DOPPLER_TRACKING_IDLE_STEP
		# every car starts its loop where the shared clock says (two players hear the same part of the cycle)
		var len := siren.stream.get_length() if siren.stream else 0.0
		siren.play(fmod(sky.clock_now(), len) if len > 0.0 else 0.0)
