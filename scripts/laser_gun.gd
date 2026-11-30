extends "res://scripts/prop.gd"
## COMPACT ROBOT LASER (Zeke's Meshy model, 10-24 round 3) — and the LASER PHYSICS + HEAT for every copy of it (the
## grabbable prop here, and my own pistol on top of my eye: iris_body.gd / rig_iris.gd use the static parts below).
## Pull the TRIGGER while holding it (VR: your trigger = XR Tools' action; desktop: left click): SEMI-AUTO — one shot per
## pull. (fix9cguns, Zeke 11-12 + 11-26) it hangs on the armory's FUTURISTIC rack: AURELION's first prototype, beside the LP-1.
##
## ═══ THE BEAM (Zeke 10-25: "the physics for it as a beam, the drop it would have, and how long it can go without
## dissipating") ═══
## · It is LIGHT. 70 m at c = 3×10⁸ m/s takes 0.23 µs — one VR frame (11–14 ms) is ~4000 km of light travel — so the
##   shot is HITSCAN: it is everywhere along its path in the same instant. A slow visible "bolt" would be fiction.
## · DROP = ZERO. Light falls like anything else only over its flight time: Δy = ½·g·t² = ½·9.81·(2.3×10⁻⁷ s)² ≈
##   2.6×10⁻¹³ m over the whole 70 m — a thousandth of an atom. No gravity term anywhere in the shot.
## · What a real beam DOES do: it SPREADS (divergence) and the air SCATTERS it (attenuation):
##     spot radius   w(d) = W0 + THETA·d          W0 = 2.5 mm at the emitter, THETA = 1.0 mrad half-angle (handheld optics)
##     energy left   E(d) = exp(−ALPHA·d)          ALPHA = 0.02 /m (Beer–Lambert; the temple's dusty air — real clear air
##                                                  is ~10⁻⁵/m, exaggerated so you can SEE it fade)
##   A target bigger than the spot (the range plates: r ≈ 15 cm vs w(70 m) = 7.3 cm) catches the whole spot, so the
##   energy delivered is E(d)·min(1, (r_target / w)²). Its brightness along the path is the same E(d).
## · It STOPS EXISTING at MAX_RANGE = ln(1/E_CUT)/ALPHA = ln 4 / 0.02 = 69.3 m: below E_CUT = 25 % the pulse can't
##   burn or knock anything and its glow is lost in the air — the drawn beam fades to nothing there, no hit beyond it.
##   E: 10 m 0.82 · 25 m 0.61 · 50 m 0.37 · 69 m 0.25 → gone.
##
## ═══ HEAT (Zeke 10-25: "semi-auto … an overheat gauge … about 18 shots if you were spamming … about 10 seconds to
## cool down if it overheats … how many shots per second without overheating, how much each shot raises it, how the
## laser should cool") ═══ — heat H in % (0 cold … 100 overheated)
## · MAX_RATE 5 shots/s (MIN_INTERVAL 0.2 s): semi-auto, a trigger pull faster than that is ignored.
## · Each shot adds HEAT_PER_SHOT h = 100 / 17.5 = 5.714 % ⇒ 17 shots = 97.1 %, the 18th = 102.9 % ⇒ OVERHEAT on 18.
## · Cooling is NEWTON'S LAW (a finned emitter sheds heat in proportion to how hot it is above the air):
##     dH/dt = −K·H, K = 0.6204 /s, starting COOL_DELAY = 0.3 s after a shot (the heat needs that long to soak from the
##     emitter into the fins). Spamming (≥ 3.4 shots/s, every gap < 0.3 s) therefore gets NO cooling in between ⇒ exactly
##     18 shots at 5/s, at 4/s, at 3.4/s — "about 18 if you spam", whatever your trigger finger does.
## · SUSTAINABLE: at a steady gap T the heat after each shot settles at H* = h / (1 − e^(−K·(T − 0.3))); it never
##   reaches 100 while T > 0.3 + ln(1/(1 − h/100))/K = 0.3 + 0.0588/0.6204 = 0.395 s ⇒ ≤ 2.53 shots/s forever
##   (2.5/s levels off at 95 %). 3/s overheats on shot 22, 2.6/s on 43; 2/s levels at 49 %. 97 % → 5 %: ~5 s.
## · OVERHEATED (H ≥ 100): the shot that did it still goes out, then the gun LOCKS and VENTS (steam + hiss, red gauge):
##   forced air, a constant 10 %/s ⇒ exactly VENT_S = 10 s back to 0 % and ready.
## Everyone sees the gauge: each shot's beam carries the shooter's heat (ShootingRange beam relay) and every copy of
## the gun then cools with the same formula on its own clock.
const MUZZLE := Vector3(0, 0, -0.21)           ## the emitter's face, in my frame (build meta: muzzle along −Z)
const W0 := 0.0025
const THETA := 0.001
const ALPHA := 0.02
const E_CUT := 0.25
const MAX_RANGE := 69.3                        ## = ln(1/E_CUT) / ALPHA
const MAX_RATE := 5.0
const MIN_INTERVAL := 0.2                      ## = 1 / MAX_RATE
const HEAT_PER_SHOT := 100.0 / 17.5
const COOL_DELAY := 0.3
const COOL_K := 0.6204
const VENT_S := 10.0
const BEAM_COLOR := Color(0.35, 0.85, 1.0)

## (fix9cguns) the block under the body = the pistol grip (was training.gd's; the gun hangs on the armory's FUTURISTIC rack now)
const GRIPS := [{"at": Vector3(0, -0.077, 0.033), "curl": Vector2(0.95, 0.85), "reach": 0.14, "pose": "pistol"}]
static func energy_at(d: float) -> float: return exp(-ALPHA * d) if d <= MAX_RANGE else 0.0
static func spot_radius(d: float) -> float: return W0 + THETA * d
## energy a target of radius r actually catches at distance d (the spot may be bigger than it)
static func delivered(d: float, r_target := 0.15) -> float:
	var w := spot_radius(d)
	return energy_at(d) * min(1.0, (r_target / w) * (r_target / w))

## ---------- HEAT: one gun's heat, closed form from its last event (no per-frame ticking needed: bots, servers, every
## copy agree from the same three numbers) ----------
class Heat:
	var h0 := 0.0              ## heat right after the last shot (%)
	var t0 := -1e9             ## when (s, this machine's clock)
	var vent_until := -1e9     ## overheated: locked + venting until then
	var last_shot := -1e9
	func now() -> float: return Time.get_ticks_msec() / 1000.0
	func level(t := -1.0) -> float:
		if t < 0.0: t = now()
		if t < vent_until: return 100.0 * (vent_until - t) / VENT_S
		if vent_until > t0: return 0.0                         # vented clean since the last shot
		var dt := t - t0 - COOL_DELAY
		return h0 if dt <= 0.0 else h0 * exp(-COOL_K * dt)
	func overheated(t := -1.0) -> bool:
		return (t if t >= 0.0 else now()) < vent_until
	func vent_left(t := -1.0) -> float:
		return max(vent_until - (t if t >= 0.0 else now()), 0.0)
	## can a trigger pull fire now? "" = yes, else why not
	func blocked(t := -1.0) -> String:
		if t < 0.0: t = now()
		if t < vent_until: return "overheated — venting, %.1f s left" % (vent_until - t)
		if t - last_shot < MIN_INTERVAL - 0.002: return "semi-auto: %.2f s between shots (max %.0f/s)" % [MIN_INTERVAL, MAX_RATE]
		return ""
	## a shot went out: add its heat; returns true if THIS shot overheated the gun
	func shot(t := -1.0) -> bool:
		if t < 0.0: t = now()
		h0 = level(t) + HEAT_PER_SHOT; t0 = t; last_shot = t
		if h0 >= 100.0:
			h0 = 100.0; vent_until = t + VENT_S
			return true
		return false
	## a remote copy: the shooter told us its heat right after a shot
	func set_remote(level_after: float, over: bool) -> void:
		var t := now()
		h0 = clamp(level_after, 0.0, 100.0); t0 = t; last_shot = t
		vent_until = t + VENT_S if over else -1e9
	func report(t := -1.0) -> Dictionary:
		if t < 0.0: t = now()
		var r := {"heat_pct": snappedf(level(t), 0.1), "overheated": overheated(t)}
		if overheated(t): r["vent_s_left"] = snappedf(vent_left(t), 0.01)
		else:
			r["shots_before_overheat"] = int(ceil((100.0 - level(t)) / HEAT_PER_SHOT - 1e-6))
			r["ready_in_s"] = snappedf(max(MIN_INTERVAL - (t - last_shot), 0.0), 0.01)
		return r

## ---------- THE GAUGE (on the gun, seen by everyone): 10 segments along the top, cyan → amber → red; the emitter
## ring glows from dull to red-hot; overheated = the segments flash red, steam pours from the vents, it hisses ----------
const GAUGE_SEGS := 10
static func build_gauge(parent: Node3D) -> Dictionary:
	var g := {"segs": [], "t": 0.0}
	var root := Node3D.new(); root.name = "HeatGauge"; parent.add_child(root)
	var back := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.022, 0.006, 0.142); back.mesh = bm
	var dm := StandardMaterial3D.new(); dm.albedo_color = Color(0.03, 0.03, 0.035); dm.roughness = 0.5; back.material_override = dm
	back.position = Vector3(0, 0.041, 0.035); root.add_child(back); back.add_to_group("decor")
	for i in GAUGE_SEGS:
		var s := MeshInstance3D.new(); var sm := BoxMesh.new(); sm.size = Vector3(0.016, 0.004, 0.0105); s.mesh = sm
		var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = Color(0.05, 0.06, 0.07)
		s.material_override = m; s.position = Vector3(0, 0.045, 0.098 - i * 0.0138)       # segment 0 at the back
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(s); s.add_to_group("decor")
		g.segs.append(m)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.016; tm.outer_radius = 0.024; ring.mesh = tm
	ring.rotation_degrees = Vector3(90, 0, 0); ring.position = MUZZLE + Vector3(0, 0, 0.012)
	var rm := StandardMaterial3D.new(); rm.albedo_color = Color(0.12, 0.12, 0.13); rm.metallic = 0.9; rm.roughness = 0.35
	rm.emission_enabled = true; rm.emission = Color(1.0, 0.25, 0.05); rm.emission_energy_multiplier = 0.0
	ring.material_override = rm; root.add_child(ring); ring.add_to_group("decor"); g.ring = rm
	# (integ5-1108, renderbudget temple_centre_n) 12 cm-sized draws: only read up close — drawn within 6 m (the armory's LABEL_RANGE)
	for gm in root.get_children():
		if gm is GeometryInstance3D: (gm as GeometryInstance3D).visibility_range_end = 6.0; (gm as GeometryInstance3D).visibility_range_end_margin = 0.5
	if DisplayServer.get_name() != "headless":
		var st := GPUParticles3D.new(); st.amount = 40; st.lifetime = 1.1; st.emitting = false; st.local_coords = false
		var pm := ParticleProcessMaterial.new(); pm.direction = Vector3(0, 1, 0); pm.spread = 25.0
		pm.initial_velocity_min = 0.25; pm.initial_velocity_max = 0.6; pm.gravity = Vector3(0, 0.35, 0); pm.damping_min = 0.4; pm.damping_max = 0.8
		pm.scale_min = 0.6; pm.scale_max = 1.6
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX; pm.emission_box_extents = Vector3(0.03, 0.01, 0.08)
		var cr := Gradient.new(); cr.set_color(0, Color(0.9, 0.92, 0.95, 0.55)); cr.set_color(1, Color(0.8, 0.82, 0.85, 0.0))
		var ct := GradientTexture1D.new(); ct.gradient = cr; pm.color_ramp = ct
		var sc := Curve.new(); sc.add_point(Vector2(0, 0.4)); sc.add_point(Vector2(1, 1.6)); var sct := CurveTexture.new(); sct.curve = sc; pm.scale_curve = sct
		st.process_material = pm
		var q := QuadMesh.new(); q.size = Vector2(0.05, 0.05)
		var qm := StandardMaterial3D.new(); qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qm.vertex_color_use_as_albedo = true; qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; qm.albedo_texture = _puff_tex()
		q.material = qm; st.draw_pass_1 = q
		st.position = Vector3(0, 0.03, 0.02); root.add_child(st); st.add_to_group("decor"); g.steam = st
		var hiss := AudioStreamPlayer3D.new(); hiss.stream = _hiss_stream(); hiss.unit_size = 1.2; hiss.max_distance = 14.0
		hiss.volume_db = -14.0; hiss.bus = "Master"; root.add_child(hiss); g.hiss = hiss
	return g

## update the gauge from a Heat (call every frame you draw it)
static func show_heat(g: Dictionary, heat: Heat, delta: float) -> void:
	if g.is_empty(): return
	g.t = float(g.t) + delta
	var lv := heat.level(); var over := heat.overheated()
	var lit := lv / 100.0 * GAUGE_SEGS
	for i in GAUGE_SEGS:
		var m: StandardMaterial3D = g.segs[i]
		var on: float = clamp(lit - i, 0.0, 1.0)
		var c := heat_color(float(i + 1) / GAUGE_SEGS)
		if over: c = Color(1.0, 0.1, 0.05) * (0.55 + 0.45 * (0.5 + 0.5 * sin(float(g.t) * 12.0)))
		m.albedo_color = Color(0.05, 0.06, 0.07).lerp(c, on)
	var rm: StandardMaterial3D = g.ring
	var hot: float = clamp((lv - 30.0) / 70.0, 0.0, 1.0)
	rm.emission = Color(1.0, 0.35 + 0.25 * (1.0 - hot), 0.08); rm.emission_energy_multiplier = 1.6 * hot * hot
	if g.has("steam"):
		var st: GPUParticles3D = g.steam
		if over != st.emitting: st.emitting = over
		var hp: AudioStreamPlayer3D = g.hiss
		if over and not hp.playing: hp.play()
		if hp.playing: hp.volume_db = lerpf(-30.0, -12.0, clamp(heat.vent_left() / VENT_S, 0.0, 1.0))
		if not over and hp.playing: hp.stop()

static func heat_color(f: float) -> Color:
	if f < 0.6: return Color(0.25, 0.85, 1.0)
	if f < 0.85: return Color(1.0, 0.62, 0.12)
	return Color(1.0, 0.16, 0.06)

static var _puff: Texture2D
static func _puff_tex() -> Texture2D:
	if _puff: return _puff
	var gr := Gradient.new(); gr.set_color(0, Color(1, 1, 1, 1)); gr.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new(); gt.gradient = gr; gt.fill = GradientTexture2D.FILL_RADIAL; gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 32; gt.height = 32; _puff = gt
	return gt

## the vent's hiss: 1.5 s of band-limited noise, looped (made once, no asset)
static var _hiss: AudioStreamWAV
static func _hiss_stream() -> AudioStreamWAV:
	if _hiss: return _hiss
	var rate := 22050; var n := int(rate * 1.5)
	var data := PackedByteArray(); data.resize(n * 2)
	var lp := 0.0; var hp_prev := 0.0; var rng := RandomNumberGenerator.new(); rng.seed = 7
	for i in n:
		var x := rng.randf_range(-1.0, 1.0)
		lp += (x - lp) * 0.55                         # gentle low-pass (no harsh fizz) …
		var y := lp - hp_prev; hp_prev += (lp - hp_prev) * 0.06   # … and high-pass (no rumble) ⇒ steam
		var env := 0.75 + 0.25 * sin(TAU * i / n * 3.0)
		data.encode_s16(i * 2, int(clamp(y * env * 0.6, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false; w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD; w.loop_begin = 0; w.loop_end = n
	_hiss = w
	return w

## ---------- THE BEAM everyone sees: a thin white-hot core + a coloured glow, both FADING along the path with E(d) and
## widening with the spot (×6 so it reads — a real 1 mrad beam is invisible side-on); it lasts BEAM_LIFE (the pulse is
## instant; that's the afterglow of the air it lit) and ends where it hit — or fades out at MAX_RANGE ----------
const BEAM_LIFE := 0.14
const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform float len = 10.0;
uniform float start_d = 0.0;     // how far from the muzzle this beam starts (0)
uniform float r0 = 0.004;
uniform float spread = 0.006;    // drawn radius growth per metre (THETA × 6)
uniform float alpha_k = 0.02;
uniform float e_cut = 0.25;
uniform float fade = 1.0;        // 1 → 0 over the beam's life
uniform float soft = 0.0;        // 0 core, 1 glow (soft edges)
uniform vec4 col : source_color = vec4(0.35, 0.85, 1.0, 1.0);
varying float vd;
void vertex() {
	float s = VERTEX.y + 0.5;    // 0 at the muzzle end … 1 at the far end (the mesh is a unit cylinder, scaled to len)
	vd = start_d + s * len;
	float r = r0 + spread * vd;
	VERTEX.xz *= r;
}
void fragment() {
	float e = exp(-alpha_k * vd);
	float gone = smoothstep(e_cut, e_cut + 0.08, e);           // fades to nothing as the energy runs out
	float edge = 1.0;
	if (soft > 0.5) edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.6);
	float a = e * gone * fade * edge;
	ALBEDO = col.rgb * a;
	ALPHA = a;
}
"""
static var _beam_shader: Shader
static var _beam_mesh: CylinderMesh

class BeamFx extends Node3D:
	var t := 0.0
	var mats: Array = []
	var flash: OmniLight3D
	func _process(delta: float) -> void:
		if OS.get_environment("SHOT_BEAM_HOLD") != "": return          # (screenshots: keep the beam up for the picture)
		t += delta
		var f: float = clamp(1.0 - t / BEAM_LIFE, 0.0, 1.0)
		f = f * f
		for m in mats: (m as ShaderMaterial).set_shader_parameter("fade", f)
		if flash: flash.light_energy = 2.2 * f
		if t >= BEAM_LIFE: queue_free()

## ═══ SOUND (10-27, Zeke+Vale spec §7 P2 "the laser gun lacks laser sound"; "spatial fire/impact SFX appropriate to target
## range") ═══ A real pulse laser is near-silent in flight — what you hear is the GUN (its capacitor bank dumping: a sharp
## falling chirp, the classic "pew") and the TARGET (laser ablation: the surface flash-vaporises with a sharp crack —
## photoacoustic snap, louder the more energy arrives). So: a falling chirp AT THE MUZZLE (3D, carries ~40 m), and a
## crack AT THE HIT whose level follows the energy that got there, E(d)·min(1,(r/w)²) — a near hit cracks loud, a 60 m hit
## is a tick, past MAX_RANGE nothing. Both synthesized once (no asset), spatial, on the SFX bus.
static var _pew: AudioStreamWAV
static var _crack: AudioStreamWAV
static func _pew_stream() -> AudioStreamWAV:
	if _pew: return _pew
	var rate := 22050; var n := int(rate * 0.2)
	var data := PackedByteArray(); data.resize(n * 2)
	var ph := 0.0
	for i in n:
		var t := float(i) / rate
		var f := 2400.0 * exp(-t * 12.0) + 380.0                      # a fast falling sweep 2.8 kHz → 0.4 kHz
		ph += TAU * f / rate
		var env := minf(t / 0.004, 1.0) * exp(-t * 16.0)
		var y := sin(ph) * 0.7 + sin(ph * 2.01) * 0.2                  # (a little second harmonic: electronic, not a sine)
		data.encode_s16(i * 2, int(clampf(y * env, -1.0, 1.0) * 32000.0))
	_pew = AudioStreamWAV.new(); _pew.format = AudioStreamWAV.FORMAT_16_BITS; _pew.mix_rate = rate; _pew.data = data
	return _pew
static func _crack_stream() -> AudioStreamWAV:
	if _crack: return _crack
	var rate := 22050; var n := int(rate * 0.12)
	var data := PackedByteArray(); data.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 11; var prev := 0.0
	for i in n:
		var t := float(i) / rate
		var x := rng.randf_range(-1.0, 1.0); var y := x - prev * 0.85; prev = x       # bright (high-passed) noise
		data.encode_s16(i * 2, int(clampf(y * exp(-t * 45.0) * 0.8, -1.0, 1.0) * 32000.0))
	_crack = AudioStreamWAV.new(); _crack.format = AudioStreamWAV.FORMAT_16_BITS; _crack.mix_rate = rate; _crack.data = data
	return _crack

## the shot's two sounds (works headless too: tests read them). Returns [muzzle player, hit player or null].
## (fix9cguns, list: Deploy 9C) the muzzle sound is the synthesized CHIRP again (_pew_stream) — Zeke 11-12: "my favorite … like a loud
## chirping bird"; 7B (2d430ab3) had swapped in a real recording and he asked for it back 11-26. Pinned: harness laser_keep_unit.
static func shot_sfx(parent: Node, from: Vector3, to: Vector3, hit: bool) -> Array:
	if parent == null or not parent.is_inside_tree(): return []
	var out := []
	var pew := AudioStreamPlayer3D.new(); pew.name = "LaserPew"; pew.stream = _pew_stream(); pew.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	pew.unit_size = 3.0; pew.max_distance = 40.0; pew.volume_db = -4.0; pew.pitch_scale = randf_range(0.96, 1.04)
	pew.top_level = true; parent.add_child(pew); pew.global_position = from; pew.play(); out.append(pew)
	parent.get_tree().create_timer(0.4).timeout.connect(pew.queue_free)
	var hp: AudioStreamPlayer3D = null
	var L := from.distance_to(to)
	var e: float = delivered(L) if hit else 0.0
	if hit and e > 0.0:
		hp = AudioStreamPlayer3D.new(); hp.name = "LaserCrack"; hp.stream = _crack_stream(); hp.bus = pew.bus
		hp.unit_size = 2.0; hp.max_distance = 30.0; hp.volume_db = linear_to_db(e) - 2.0     # the energy that arrived sets the crack
		hp.top_level = true; parent.add_child(hp); hp.global_position = to; hp.play()
		parent.get_tree().create_timer(0.4).timeout.connect(hp.queue_free)
	out.append(hp)
	return out

## draw one shot: from the muzzle to where it ended (`hit`: it struck something there — a spark burst + a flash)
static func beam_fx(parent: Node, from: Vector3, to: Vector3, hit: bool, col := BEAM_COLOR) -> void:
	if DisplayServer.get_name() == "headless" or parent == null: return             # (servers + bots: nobody listens)
	shot_sfx(parent, from, to, hit)
	var L := from.distance_to(to)
	if L < 0.01: return
	if _beam_shader == null:
		_beam_shader = Shader.new(); _beam_shader.code = BEAM_SHADER
		_beam_mesh = CylinderMesh.new(); _beam_mesh.top_radius = 1.0; _beam_mesh.bottom_radius = 1.0; _beam_mesh.height = 1.0
		_beam_mesh.radial_segments = 10; _beam_mesh.rings = 12; _beam_mesh.cap_top = false; _beam_mesh.cap_bottom = false
	var fx := BeamFx.new(); fx.top_level = true; parent.add_child(fx)
	var dir := (to - from) / L
	var up := Vector3.UP if abs(dir.y) < 0.99 else Vector3.RIGHT
	var x := dir.cross(up).normalized(); var z := x.cross(dir).normalized()
	fx.global_transform = Transform3D(Basis(x, dir * L, z), (from + to) * 0.5)
	for layer in [[0.0018, THETA * 2.0, Color(0.85, 0.97, 1.0), 0.0], [0.007, THETA * 6.0, col, 1.0]]:
		var mi := MeshInstance3D.new(); mi.mesh = _beam_mesh; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new(); m.shader = _beam_shader
		m.set_shader_parameter("len", L); m.set_shader_parameter("r0", layer[0]); m.set_shader_parameter("spread", layer[1])
		m.set_shader_parameter("col", layer[2]); m.set_shader_parameter("soft", layer[3]); m.set_shader_parameter("alpha_k", ALPHA)
		m.set_shader_parameter("e_cut", E_CUT)
		mi.material_override = m; fx.add_child(mi); fx.mats.append(m)
	if hit:
		var e := energy_at(L)
		var fl := OmniLight3D.new(); fl.light_color = col; fl.omni_range = 1.2 + 1.5 * e; fl.shadow_enabled = false
		fl.top_level = true; fx.add_child(fl); fl.global_position = to - dir * 0.05; fx.flash = fl
		_sparks(parent, to - dir * 0.02, -dir, e, col)

static func _sparks(parent: Node, at: Vector3, normal: Vector3, e: float, col: Color) -> void:
	var p := GPUParticles3D.new(); p.amount = int(8 + 18 * e); p.lifetime = 0.4; p.one_shot = true; p.explosiveness = 0.95; p.local_coords = false
	var pm := ParticleProcessMaterial.new(); pm.direction = normal; pm.spread = 70.0
	pm.initial_velocity_min = 0.8 * e + 0.3; pm.initial_velocity_max = 2.6 * e + 0.6; pm.gravity = Vector3(0, -6.0, 0); pm.scale_min = 0.5; pm.scale_max = 1.0
	var g := Gradient.new(); g.set_color(0, Color(1.0, 1.0, 1.0, 1.0)); g.set_color(1, Color(col.r, col.g, col.b, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.02, 0.02)
	var qm := StandardMaterial3D.new(); qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; qm.vertex_color_use_as_albedo = true; qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.albedo_texture = _puff_tex(); q.material = qm; p.draw_pass_1 = q
	parent.add_child(p); p.global_position = at; p.emitting = true
	p.get_tree().create_timer(1.0).timeout.connect(p.queue_free)

## ═══ the grabbable prop ═══
var shots := 0                                 ## (tests)
var last_shot := {}
var heat := Heat.new()
var _gauge := {}
var _flash: OmniLight3D

func _ready() -> void:
	super._ready()
	set_meta("weapon", true)                     # (co-op step 6 R2) co-holdable; taking it from its first holder needs 2× force
	set_meta("blunt", "gun")                     # (damage6a-1114) a pistol-whip club (damage.gd BLUNT)
	action_pressed.connect(func(_p): use())
	_flash = OmniLight3D.new(); _flash.light_color = BEAM_COLOR; _flash.omni_range = 2.5; _flash.light_energy = 0.0
	_flash.shadow_enabled = false; _flash.position = MUZZLE + Vector3(0, 0, -0.03); add_child(_flash)
	_gauge = build_gauge(self)

## pull the trigger (semi-auto: one shot per pull)
func use() -> void:
	if heat.blocked() != "": return
	var from: Vector3 = global_transform * MUZZLE
	var dir: Vector3 = -global_basis.z.normalized()
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	if rg == null: return
	var ex: Array[RID] = [get_rid()]
	var over := heat.shot()
	last_shot = rg.laser_shot(from, from + dir * MAX_RANGE, ex, "prop:" + prop_id, heat.level(), over)
	last_shot.merge(heat.report())
	shots += 1
	_flash.light_energy = 2.5
	if is_picked_up():
		var c = get_picked_up_by_controller()
		if c: Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", 0.5 if not over else 1.0, 0.05 if not over else 0.3)

## someone else fired this gun (their copy told everyone its heat)
func remote_heat(level_after: float, over: bool) -> void:
	heat.set_remote(level_after, over)
	_flash.light_energy = 2.5

func _process(delta: float) -> void:
	_flash.light_energy = max(_flash.light_energy - delta * 20.0, 0.0)
	show_heat(_gauge, heat, delta)
