extends Node3D
const _PERF = preload("res://scripts/perf_stats.gd")
const WindSources := preload("res://scripts/wind_sources.gd")
## FORCE FIELDS — PHYSICS PASS 7 (gap #9: "no gravity zones, fans, wind, magnets"). Local +Z faces the visitors.
##  · MOON ZONE — a glowing column where gravity is the Moon's (1.62 m/s², 1/6 g). Jolt does this natively: an Area3D
##    that REPLACES gravity (Area3D.gravity_space_override). Thrown things float in slow arcs; a dropped ball takes
##    ~2.5× as long to land. Desktop players jump moon-high in it too (player_flat asks gravity_at()).
##  · FAN — a big fan with a lever: lever DOWN = off, UP = blowing. Wind along the fan's axis, fading with distance;
##    each prop feels aerodynamic drag F = ½ρ·Cd·A·(w − v)|w − v| (ρ 1.2 kg/m³, Cd ≈ 1, A = its cross-section), so a
##    light foam ball hovers in it while a crate barely notices. The lever is a synced jointed prop — everyone reads
##    the same lever, so everyone's fan agrees with no extra networking.
##  · MAGNETS (10-26, real dipoles — Zeke+Vale: "attracts the steel ball; repelling magnets desired"): the horseshoe and two
##    BAR MAGNETS (N red / S blue) are magnetic dipoles. Bar ↔ bar and bar ↔ horseshoe feel the exact dipole–dipole force
##    F = 3μ0/(4πr⁵)[(m1·r)m2 + (m2·r)m1 + (m1·m2)r − 5(m1·r)(m2·r)r/r²] and TORQUE τ = m2 × B1 — so like poles REPEL, unlike
##    attract, and a free magnet turns to line up. FERROMAGNETIC props (materials.json: steel, iron, nickel, cobalt — not
##    brass, aluminium or 304 stainless) are pulled by an INDUCED dipole: F ∝ V·m²/r⁷ — a strong grab up close, almost
##    nothing past a hand's width (real magnets are short-ranged). Distances softened by 3 cm so contact can't explode.
## Forces go only on props THIS peer simulates (not frozen): the server at rest, the holder/thrower otherwise.

const MOON_AT := Vector3(-3.0, 0, 0)
const MOON_R := 1.6
const MOON_H := 4.0
const MOON_G := 1.62
const FAN_AT := Vector3(0.6, 0, -0.4)       # the fan blows along local +Z, tilted up 45° so light things lift
const FAN_LEN := 5.0
const FLAG_AT := Vector3(0.15, 0, 0.75)     # the pole: its flag sits in the jet's core ~1.4 m out (≈10 m/s there)
var flag: SoftBody3D
const FAN_R := 0.75
const WIND := 16.0                           # m/s at the blades — a big blower (9 m/s couldn't lift a 0.22 kg foam ball: ½ρCdA·v² ≈ 1.3 N < its 2.1 N weight)
const MAG_AT := Vector3(4.2, 0, 0)
const MAG_R := 2.5
var fan_lever: RigidBody3D
var _blades: Node3D
var _fan_dir := Vector3.ZERO
var fan_on := false
var _was_on := false
var _mag_tip := Vector3.ZERO
static var _self: Node3D

func _ready() -> void:
	_self = self
	add_to_group("force_fields")
	var stone := PBR.mat("sandstone", 2.0, Color(0.8, 0.77, 0.74))
	var sign := Label3D.new(); sign.text = "FORCE FIELDS"; sign.font_size = 80; sign.pixel_size = 0.005; TextBoard.board(sign)
	sign.outline_size = 14; sign.modulate = Color(0.85, 0.75, 1.0); sign.position = Vector3(0.6, 4.6, -1.4)
	add_child(sign)
	_moon()
	_fan(stone)
	_flag()
	_swatches()
	_magnet(stone)

func _label(text: String, at: Vector3) -> void:
	var l := Label3D.new(); l.text = text; l.font_size = 34; l.pixel_size = 0.0025; l.outline_size = 8; TextBoard.board(l)
	l.position = at; l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(l)

func _block(size: Vector3, at: Vector3, m: Material) -> StaticBody3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m
	add_child(mi)
	return Solid.box(mi)

# ---------- MOON ZONE ----------
func _moon() -> void:
	var a := Area3D.new(); a.name = "MoonZone"
	a.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	a.gravity = MOON_G; a.gravity_direction = Vector3.DOWN
	# (10-27, Zeke+Vale spec §6 "moon gravity affects thrown objects but not player jump height"): the zone only SCANNED
	# props, so the VR PlayerBody (L20) never entered it. Jolt gives a CharacterBody3D the area's gravity in its direct
	# state's total_gravity (bare probe 10-27: 9.81 → 1.62 inside), which is exactly what XR Tools' PlayerBody reads every
	# step — so the jump (same take-off speed) goes 9.81/1.62 ≈ 6× higher and the boundary is the area's own edge.
	a.collision_layer = 0; a.collision_mask = Layers.PROPS | Layers.HELD | Layers.PLAYER_BODY
	var cs := CollisionShape3D.new(); var cy := CylinderShape3D.new(); cy.radius = MOON_R; cy.height = MOON_H
	cs.shape = cy; a.add_child(cs); a.position = MOON_AT + Vector3(0, MOON_H * 0.5, 0)
	add_child(a)
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = MOON_R; cm.bottom_radius = MOON_R; cm.height = MOON_H
	cm.cap_top = false; cm.cap_bottom = false; mi.mesh = cm
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.55, 0.65, 1.0, 0.12); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true; m.emission = Color(0.4, 0.5, 1.0); m.emission_energy_multiplier = 0.6; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m; mi.position = a.position; add_child(mi)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = MOON_R - 0.04; tm.outer_radius = MOON_R + 0.04
	ring.mesh = tm; ring.position = MOON_AT + Vector3(0, 0.02, 0); ring.material_override = m; add_child(ring)
	_label("MOON GRAVITY\n1/6 g — jump, throw, drop", MOON_AT + Vector3(0, MOON_H + 0.3, 0))

## gravity (m/s², magnitude) at a point — the desktop player's own physics uses this
static func gravity_at(p: Vector3, normal_g: float) -> float:
	if _self == null or not is_instance_valid(_self): return normal_g
	var l: Vector3 = _self.to_local(p) - MOON_AT
	if Vector2(l.x, l.z).length() < MOON_R and l.y > -0.2 and l.y < MOON_H: return MOON_G
	return normal_g

# ---------- FAN ----------
func _fan(stone: Material) -> void:
	_block(Vector3(0.25, 1.1, 0.25), FAN_AT + Vector3(0, 0.55, 0), stone)
	var housing := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = FAN_R; tm.outer_radius = FAN_R + 0.08
	housing.mesh = tm
	var metal := StandardMaterial3D.new(); metal.albedo_color = Color(0.6, 0.62, 0.66); metal.metallic = 0.8; metal.roughness = 0.35
	housing.material_override = metal
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(45.0))                 # torus lies in XZ: turn it to face +Z, tipped up 45°
	housing.transform = Transform3D(tilt, FAN_AT + Vector3(0, 1.1 + FAN_R, 0)); add_child(housing)
	_fan_dir = (tilt * Vector3.UP).normalized()                         # the axis the wind blows along (local)
	_blades = Node3D.new(); _blades.transform = housing.transform; add_child(_blades)
	for k in 4:
		var bl := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.16, 0.02, FAN_R * 0.95)
		bl.mesh = bm; bl.material_override = metal
		bl.transform = Transform3D(Basis(Vector3.UP, TAU * k / 4.0) * Basis(Vector3.FORWARD, 0.35), Basis(Vector3.UP, TAU * k / 4.0) * Vector3(0, 0, FAN_R * 0.48))
		_blades.add_child(bl)
	# its lever (synced, jointed): pull it UP/toward you = ON
	var base := _block(Vector3(0.24, 0.45, 0.24), FAN_AT + Vector3(-1.1, 0.225, 0.6), stone)
	fan_lever = RigidBody3D.new(); fan_lever.set_script(load("res://scripts/prop.gd"))
	fan_lever.prop_id = "ff_fan_lever"; fan_lever.jointed = true
	fan_lever.parts = [{"k": "box", "s": Vector3(0.04, 0.5, 0.04), "c": Color(0.72, 0.74, 0.78), "m": "metal", "o": Transform3D(Basis(), Vector3(0, 0.25, 0))},
		{"k": "ball", "s": Vector3(0.045, 0, 0), "c": Color(0.2, 0.8, 0.3), "m": "plastic", "o": Transform3D(Basis(), Vector3(0, 0.52, 0))}]
	fan_lever.transform = Transform3D(Basis(), FAN_AT + Vector3(-1.1, 0.47, 0.6))
	fan_lever.angular_damp = 2.0
	add_child(fan_lever); Props.register(fan_lever)
	fan_lever.set("mass_why", "a hollow lever"); fan_lever.mass = 1.5                                         # a hollow lever (a solid steel bar would be 6.5 kg)
	var j := HingeJoint3D.new()
	j.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), FAN_AT + Vector3(-1.1, 0.47, 0.6))   # axis (local Z) along +X
	add_child(j); j.node_a = j.get_path_to(base); j.node_b = j.get_path_to(fan_lever)
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-35.0)); j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(35.0))
	# (hinge limits count from the pose at creation — so it was built upright; NOW tip it back to OFF)
	fan_lever.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-34.0)), FAN_AT + Vector3(-1.1, 0.47, 0.6))
	fan_lever.set_meta("home", fan_lever.global_transform)
	_label("FAN\nlever toward you = ON", FAN_AT + Vector3(-1.1, 1.25, 0.6))

## the fan jet's wind (m/s, a vector) at a point — the same jet that pushes props; cloth reads it (cloth.gd extra_wind)
func wind_at(pos: Vector3) -> Vector3:
	if not fan_on or _fan_dir == Vector3.ZERO: return Vector3.ZERO
	var fan_o: Vector3 = to_global(FAN_AT + Vector3(0, 1.1 + FAN_R, 0))
	var fan_d: Vector3 = (global_transform.basis * _fan_dir).normalized()
	return WindSources.cone_at(fan_o, fan_d, WIND, FAN_LEN, FAN_R, 0.15, pos)    # (fire5a) ONE wind model: fans + flame jets

## CLOTH: a flag on a pole standing in the fan's jet — limp in the breeze, streaming when the fan is on
func _flag() -> void:
	var pole := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.025; cm.bottom_radius = 0.03; cm.height = 3.1
	pole.mesh = cm; pole.position = FLAG_AT + Vector3(0, 1.55, 0)
	var steel := StandardMaterial3D.new(); steel.albedo_color = Color(0.7, 0.72, 0.75); steel.metallic = 0.7; steel.roughness = 0.4
	pole.material_override = steel; add_child(pole)
	# (bug pass 4, research §4.1 #1) the pole is SOLID now: it was a mesh only, so the sheet folded round its pin line swept
	# straight through it — and Jolt's solver kept it circling there forever (bare repro: angular momentum held constant
	# for 30 s at damping 0.5). A cylinder collider + the 0.4 damping backstop is the one combination that settled fully.
	var pole_body := StaticBody3D.new(); pole_body.name = "FlagPole"; pole_body.collision_layer = Layers.WORLD; pole_body.collision_mask = 0
	var pcs := CollisionShape3D.new(); var pcy := CylinderShape3D.new(); pcy.radius = 0.02; pcy.height = 3.1   # (1 cm clear of the pin line, like the research repro)
	pcs.shape = pcy; pole_body.add_child(pcs); pole_body.position = FLAG_AT + Vector3(0, 1.55, 0); pole_body.set_meta("material", "steel_mild")
	add_child(pole_body)
	flag = SoftBody3D.new(); flag.set_script(load("res://scripts/cloth.gd")); flag.name = "Flag"
	flag.cloth_size = Vector2(0.6, 0.9); flag.cells = Vector2i(6, 9); flag.pin_edge = "top"    # a top-pinned sheet turned 90°: its
	flag.rotation.z = PI * 0.5                                  # pinned edge runs up the pole (a left-pinned sheet trips Jolt: see cloth.gd)
	flag.color = Color(0.12, 0.35, 0.75); flag.trim = Color(0.95, 0.95, 0.95); flag.wind = Vector3(0.8, 0, 0.4); flag.gust = 0.7
	flag.textile = "flag"; flag.backstop = 0.4                  # 150 g/m² flag nylon (was 250); the pole-flag solver backstop
	# (bug pass 4, measured in the lab — research §4.1's collider + 0.3–0.5 backstop alone did NOT stop it in game: after a
	# breeze the flag orbited its pole at 0.16 m/s, angular momentum constant for 30 s) cloth.gd's POLE + ENERGY GUARDS take
	# the solver's spin / energy gains back out, and an ~9 cm grid (6×9 cuts; 8×12 and 7×10 kept a 2–4 mm/s stir that
	# never let Jolt sleep it, 3 of 3 runs; 6×9 slept within ~1 s, 3 of 3) — the research's 7.5–10 cm band for a medium cloth
	flag.pole_guard = true; flag.energy_guard = true
	# (10-27 spec §6 "flags cannot be grabbed or struck"): it flew 2.45–3.05 m up — above any hand (a 1.74 m adult reaches
	# ~2.2 m). Now 1.85–2.45 m: its lower edge is in reach, and it's still inside the fan's jet (~7–8 m/s there, wind_at)
	flag.position = FLAG_AT + Vector3(0.45 + 0.03, 2.15, 0)
	flag.extra_wind = wind_at
	add_child(flag)

## TEXTILE SWATCHES (bug pass 4, Zeke 10-28): the three researched fabrics side by side on one rail, out of the fan's jet,
## at hand height — slap / hold / let go of each and feel the difference (cloth.gd TEXTILES; only σ differs):
## DENIM 400 g/m² (heavy: swings long, falls straight) · POPLIN 104 g/m² (a shirt) · CHIFFON 26 g/m² (floats, stops at once)
const SWATCH_AT := Vector3(1.7, 0, 1.25)
func _swatches() -> void:
	var rail := MeshInstance3D.new(); var rm := CylinderMesh.new(); rm.top_radius = 0.012; rm.bottom_radius = 0.012; rm.height = 1.5
	rail.mesh = rm; rail.rotation.z = PI * 0.5; rail.position = SWATCH_AT + Vector3(0, 2.0, 0)
	var wood := StandardMaterial3D.new(); wood.albedo_color = Color(0.45, 0.3, 0.18); wood.roughness = 0.8
	rail.material_override = wood; add_child(rail)
	for sx in [-0.72, 0.72]:
		var post := MeshInstance3D.new(); var pm := CylinderMesh.new(); pm.top_radius = 0.02; pm.bottom_radius = 0.025; pm.height = 2.0
		post.mesh = pm; post.position = SWATCH_AT + Vector3(sx, 1.0, 0); post.material_override = wood; add_child(post)
	var kinds := [["denim", Color(0.16, 0.24, 0.42), Color(0.75, 0.55, 0.25)], ["poplin", Color(0.92, 0.9, 0.84), Color(0.4, 0.55, 0.8)],
		["chiffon", Color(0.85, 0.45, 0.62), Color(0.98, 0.85, 0.9)]]
	for k in 3:
		var sw := SoftBody3D.new(); sw.set_script(load("res://scripts/cloth.gd")); sw.name = "Swatch_" + kinds[k][0]
		sw.textile = kinds[k][0]; sw.cloth_size = Vector2(0.36, 0.55); sw.cells = Vector2i(3, 5); sw.emblem = false
		sw.color = kinds[k][1]; sw.trim = kinds[k][2]; sw.wind = Vector3(0.5, 0, 0.3); sw.gust = 0.5
		sw.position = SWATCH_AT + Vector3((k - 1) * 0.46, 2.0 - 0.01 - 0.275, 0)
		add_child(sw)
	_label("TEXTILES\ndenim · poplin · chiffon", SWATCH_AT + Vector3(0, 2.35, 0))

func fan_lever_deg() -> float:
	if fan_lever == null: return 0.0
	var up: Vector3 = (global_transform.basis.inverse() * fan_lever.global_transform.basis).y
	return rad_to_deg(atan2(up.z, up.y))

# ---------- MAGNET ----------
func _magnet(stone: Material) -> void:
	_block(Vector3(0.3, 1.0, 0.3), MAG_AT + Vector3(0, 0.5, 0), stone)
	var red := StandardMaterial3D.new(); red.albedo_color = Color(0.85, 0.12, 0.12); red.roughness = 0.4
	var steel := StandardMaterial3D.new(); steel.albedo_color = Color(0.8, 0.82, 0.86); steel.metallic = 0.9; steel.roughness = 0.25
	var top := MAG_AT + Vector3(0, 1.0, 0)
	_block(Vector3(0.5, 0.14, 0.14), top + Vector3(0, 0.07, 0), red)
	for sx in [-0.18, 0.18]:
		_block(Vector3(0.14, 0.36, 0.14), top + Vector3(sx, 0.32, 0.0), red)
		_block(Vector3(0.14, 0.08, 0.14), top + Vector3(sx, 0.54, 0.0), steel)
	_mag_tip = top + Vector3(0, 0.55, 0.0)
	_label("MAGNETS\nevery magnet pulls every magnet · N–S attract, like poles repel · steel sticks", MAG_AT + Vector3(0, 2.0, 0))
	# two BAR MAGNETS on a little table beside it: N half red, S half blue (moment along their local +X, the red end)
	_block(Vector3(0.6, 0.8, 0.4), MAG_AT + Vector3(0.75, 0.4, 0.15), stone)
	for k in 2:
		var b := RigidBody3D.new(); b.set_script(load("res://scripts/prop.gd"))
		b.prop_id = "mag_bar_a" if k == 0 else "mag_bar_b"
		b.parts = [{"k": "box", "s": Vector3(0.05, 0.03, 0.03), "c": Color(0.85, 0.12, 0.12), "m": "steel_mild", "o": Transform3D(Basis(), Vector3(0.025, 0, 0))},
			{"k": "box", "s": Vector3(0.05, 0.03, 0.03), "c": Color(0.15, 0.3, 0.85), "m": "steel_mild", "o": Transform3D(Basis(), Vector3(-0.025, 0, 0))}]
		b.position = MAG_AT + Vector3(0.6 + 0.3 * k, 0.83, 0.15)
		b.set_meta("magnet", {"q": BAR_Q, "half": BAR_POLE})              # (10-29) universal-magnet tag (N at local +X)
		add_child(b); Props.register(b)

# ---------- the forces ----------
func _physics_process(delta: float) -> void:
	var _t0 := Time.get_ticks_usec()
	_physics_process_body(delta)
	_PERF.add("fields", Time.get_ticks_usec() - _t0)

func _physics_process_body(delta: float) -> void:
	# the fan's state = its lever (every peer reads the same synced lever)
	var a := fan_lever_deg()
	if not fan_on and a > 22.0: fan_on = true
	elif fan_on and a < -22.0: fan_on = false
	if _blades: _blades.rotate_object_local(Vector3.UP, (18.0 if fan_on else 0.0) * delta)
	var fan_o: Vector3 = to_global(FAN_AT + Vector3(0, 1.1 + FAN_R, 0))
	var fan_d: Vector3 = (global_transform.basis * _fan_dir).normalized()
	var mag: Vector3 = to_global(_mag_tip)
	# only AWAKE props can be pushed around — the impact system already keeps that set (Impacts._active); a sleeping prop
	# resting in the jet when the fan switches ON gets woken once (it then stays awake while the wind pushes it)
	if fan_on and not _was_on:
		for id in Props._props:
			var q = Props._props[id]
			if is_instance_valid(q) and not q.freeze and q.global_position.distance_squared_to(fan_o) < (FAN_LEN + 1.0) * (FAN_LEN + 1.0):
				q.sleeping = false; Impacts.wake(q)
	_was_on = fan_on
	var c: Vector3 = global_position
	for p in Impacts._active.values():
		if not is_instance_valid(p) or p.freeze or p.get_meta("broken", false): continue
		var pos: Vector3 = p.global_position
		if pos.distance_squared_to(c) > 100.0: continue
		if fan_on:
			# (fire5a) the jet's wind from the ONE model (WindSources.cone_at), drag along the jet's axis: ½·ρ·Cd·A·v|v|, ρ 1.2, Cd 1
			var w: float = WindSources.cone_at(fan_o, fan_d, WIND, FAN_LEN, FAN_R, 0.15, pos).dot(fan_d)
			if w > 0.0:
				var vrel: float = w - p.linear_velocity.dot(fan_d)
				var f: float = WindSources.RHO_CD_HALF * WindSources.cross_section(p) * vrel * abs(vrel)
				if abs(f) > 1e-4: PhysSafe.force(p, fan_d * f, "force_fields.gd:_physics_process_body")
		_magnetism(p, pos)

static func _cross_section(p) -> float: return WindSources.cross_section(p)

func state() -> Dictionary:
	var v3 := func(v: Vector3) -> Array: return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]
	return {"fan_on": fan_on, "fan_lever_deg": snappedf(fan_lever_deg(), 0.1), "moon": v3.call(to_global(MOON_AT)),
		"fan_o": v3.call(to_global(FAN_AT + Vector3(0, 1.1 + FAN_R, 0))), "fan_d": v3.call((global_transform.basis * _fan_dir).normalized()),
		"mag": v3.call(to_global(_mag_tip)), "lever": v3.call(fan_lever.global_position), "z": v3.call(global_transform.basis.z), "x": v3.call(global_transform.basis.x)}


# ---------- MAGNETS (real magnetic poles, 10-26) ----------
## GILBERT model: every magnet is a pair of POLES (charge ±q A·m at its two ends); a pole at r feels F = μ0·q1·q2/(4π r²)
## along the line — like REPEL, unlike ATTRACT — and since forces act at the ends, a free magnet also TURNS to line up. This
## is right up close (where the far-field dipole formula fails), which is where magnets matter. A ferromagnetic object
## (materials.json: steel, iron, nickel, cobalt) is pulled by the field gradient: F = (χV/2μ0)·∇|B|² (χ ≈ 3, a soft-iron
## sphere's demag-limited susceptibility) — always toward stronger field, strong only very close, as real magnets are.
const MU0 := 1.25663706e-6
const SOFT := 0.02                       ## m — pole distances softened (no singular snap at contact; 10-29: 1.2 → 2 cm, the snap-then-burst)
const BAR_Q := 700.0                     ## A·m — a 10 × 3 × 3 cm NEODYMIUM bar (10-29 Zeke "super weak": ferrite 270 → NdFeB, Br 1.2 T)
const BAR_POLE := 0.045                  ## m from the bar's centre to each pole
const HORSE_Q := 2600.0                  ## A·m — the station's big horseshoe (pole tips 36 cm apart) — 10-29: strong enough to reach the bars
const CHI := 3.0
const F_CAP := 60.0                      ## N — the most any magnet pair pushes/pulls (keeps Jolt stable)

## every pole this peer knows: [{pos, q, body}] (body = the prop it's on, or null for the fixed horseshoe)
## UNIVERSAL MAGNETS (Zeke 10-29: "one universal magnet thing — every magnet reacts to every other magnet, each with a
## north and south end"): ANY prop carrying meta "magnet" = {"q": A·m, "half": m} is a bar dipole along its local +X
## (N at +X). The bars are just the first two; anything built later with that meta joins in automatically.
func _poles() -> Array:
	var out := []
	var tip := to_global(_mag_tip)
	var sx := global_basis.x.normalized() * 0.18
	out.append({"pos": tip + sx, "q": HORSE_Q, "body": null, "piece": _mag_tip + Vector3(0.18, -0.01, 0.0)})
	out.append({"pos": tip - sx, "q": -HORSE_Q, "body": null, "piece": _mag_tip + Vector3(-0.18, -0.01, 0.0)})
	for id in Props._props:
		var b = Props._props[id]
		if not is_instance_valid(b) or not b.has_meta("magnet") or b.get_meta("broken", false): continue
		var mg: Dictionary = b.get_meta("magnet")
		var ax: Vector3 = b.global_basis.x.normalized() * float(mg.get("half", BAR_POLE))
		var q := float(mg.get("q", BAR_Q))
		out.append({"pos": b.global_position + ax, "q": q, "body": b})        # N
		out.append({"pos": b.global_position - ax, "q": -q, "body": b})       # S
	return out

static func _pole_F(q1: float, p1: Vector3, q2: float, p2: Vector3) -> Vector3:   # force on pole 2 from pole 1
	var r := p2 - p1
	var d2 := r.length_squared() + SOFT * SOFT
	return MU0 / (4.0 * PI) * q1 * q2 / d2 * r / sqrt(d2)

func _Bmag2(at: Vector3, skip) -> float:
	var B := Vector3.ZERO
	for pl in _poles_cache:
		if pl.body == skip and skip != null: continue
		var r: Vector3 = at - (pl.pos as Vector3)
		var d2 := r.length_squared() + SOFT * SOFT
		B += MU0 / (4.0 * PI) * float(pl.q) / d2 * r / sqrt(d2)
	return B.length_squared()

const PIECE_HALF := Vector3(0.07, 0.04, 0.07)   ## the horseshoe's steel pole pieces (the 0.14 × 0.08 × 0.14 tips in _magnet)
const PIECE_TOUCH := 0.02                        ## m — a pole this close to a pole piece's surface is touching it
func _piece_gap(at: Vector3, piece_local: Vector3) -> float:   ## distance from a point to a pole piece's surface (0 inside)
	var q: Vector3 = (to_local(at) - piece_local).abs() - PIECE_HALF
	return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length()

const CONTACT_LIN_K := 12.0             ## 1/s — contact damping on the closing speed (10-29 "snap then bust apart")
const CONTACT_ANG_K := 0.02             ## N·m·s/kg — on the relative spin
## (q7a-props-1115) the contact damping of a magnet touching another one: −k·m·(v − v_partner). Static: it is the magnet
## system's ONLY velocity-dependent force, and it is zero for two magnets moving together (a stuck pair falls at g).
## Returns [force, torque].
static func contact_damp(v: Vector3, w: Vector3, v_partner: Vector3, w_partner: Vector3, mass: float) -> Array:
	return [-(v - v_partner) * mass * CONTACT_LIN_K, -(w - w_partner) * mass * CONTACT_ANG_K]
static func partner_vel(b) -> Vector3:
	return (b as RigidBody3D).linear_velocity if b is RigidBody3D and is_instance_valid(b) and not (b as RigidBody3D).freeze else Vector3.ZERO
static func partner_ang(b) -> Vector3:
	return (b as RigidBody3D).angular_velocity if b is RigidBody3D and is_instance_valid(b) and not (b as RigidBody3D).freeze else Vector3.ZERO

var _poles_cache := []
var _poles_frame := -1
func _magnetism(p, pos: Vector3) -> void:
	if _poles_frame != Engine.get_physics_frames():
		_poles_frame = Engine.get_physics_frames(); _poles_cache = _poles()
	if p.get("jointed"): return
	if p.has_meta("magnet"):
		# each of MY poles feels every OTHER magnet's poles; applied AT the pole ⇒ force + torque
		var closest := INF
		var partner = null                   # (q7a-props-1115) the body whose pole is closest (null = the fixed horseshoe)
		for mine in _poles_cache:
			if mine.body != p: continue
			var f := Vector3.ZERO
			for other in _poles_cache:
				if other.body == p: continue
				var dd: float = (other.pos as Vector3).distance_to(mine.pos)
				if dd > 2.0: continue
				if dd < closest: closest = dd; partner = other.body
				# (flakes-1111) the horseshoe's pole sits INSIDE its 14 × 8 × 14 cm steel pole piece (7 cm from the side faces) —
				# a bar stuck to the piece's SIDE never got within 4 cm of the pole point, so it was never damped and rocked
				# −44° ↔ −89° for good (magnets M4, 1 drop in 6). Touching the piece counts as contact: my pole within 2 cm
				# of its surface (a bar side-on 1.5 cm, end-on 0.5 cm; on top the old 4 cm already fired at ~1 cm above it)
				if other.has("piece"):
					var pg := 0.04 * _piece_gap(mine.pos as Vector3, other.piece as Vector3) / PIECE_TOUCH
					if pg < closest: closest = pg; partner = null
				f += _pole_F(other.q, other.pos, mine.q, mine.pos)
			if f.length() > 1e-4: PhysSafe.force_at(p, f.limit_length(F_CAP), (mine.pos as Vector3) - p.global_position, "force_fields.gd:_magnetism")
		# (10-29 "they snap together and then bust apart") two magnets at contact: damp the closing speed + spin so the snap
		# SETTLES instead of rebounding off the solver's penetration push
		# (q7a-props-1115, 7A #8 Zeke: "after throwing the big magnet the two small ones sink SLOWLY to the floor") the damping
		# was on the ABSOLUTE velocity — a stuck pair falling together is still "in contact", so −12·m·v was an air drag with a
		# terminal speed of g/12 ≈ 0.8 m/s: they floated down. Contact damping must only resist RELATIVE motion (the snap), never
		# the pair's shared fall: v_rel = mine − the partner's (the fixed horseshoe = 0). BONELAB/Jolt carry no velocity damping
		# on a free body (rigidbody drag 0.12 on guns/mags, bonelab_prop_collision §1.2) — a falling pair falls at g.
		if closest < 0.04:
			var f := contact_damp(p.linear_velocity, p.angular_velocity, partner_vel(partner), partner_ang(partner), p.mass)
			PhysSafe.force(p, f[0], "force_fields.gd:_magnetism")
			PhysSafe.torque(p, f[1], "force_fields.gd:_magnetism")
		return
	if not (p.has_method("family") and p.Materials.ferromagnetic(p.material_name)): return
	var near := false
	for pl in _poles_cache: if (pl.pos as Vector3).distance_to(pos) < 0.6: near = true
	if not near: return
	var vol: float = p.mass / maxf(p.dens_of(p.material_name), 1.0)
	var h := 0.005
	var g := Vector3((_Bmag2(pos + Vector3(h, 0, 0), null) - _Bmag2(pos - Vector3(h, 0, 0), null)),
		(_Bmag2(pos + Vector3(0, h, 0), null) - _Bmag2(pos - Vector3(0, h, 0), null)),
		(_Bmag2(pos + Vector3(0, 0, h), null) - _Bmag2(pos - Vector3(0, 0, h), null))) / (2.0 * h)
	var f2: Vector3 = (CHI * vol / (2.0 * MU0) * g).limit_length(F_CAP)
	if f2.length() > 1e-4: PhysSafe.force(p, f2, "force_fields.gd:_magnetism")
