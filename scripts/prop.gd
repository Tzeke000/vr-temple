extends "res://addons/godot-xr-tools/objects/pickable.gd"
## A real physics object (Jolt): grab with either hand (XR Tools; second hand = two-handed grab),
## throw, stack, knock over. Mass comes from VOLUME × material DENSITY (the BONELAB way), so a cup
## is light and a stone block is heavy — and heavy things feel heavy in the hand (collision hands
## carry held weight). Multiplayer ownership is handled by the Props autoload.

const DENSITY := {"wood": 600.0, "stone": 2400.0, "metal": 7800.0, "glass": 2500.0,
	"ceramic": 2000.0, "plastic": 950.0, "rubber": 1100.0, "foam": 30.0, "bouncy": 1100.0}
const FRICTION := {"wood": 0.6, "stone": 0.7, "metal": 0.4, "glass": 0.3, "ceramic": 0.5,
	"plastic": 0.45, "rubber": 0.95, "foam": 0.8, "bouncy": 0.9}
const BOUNCE := {"rubber": 0.75, "foam": 0.2, "plastic": 0.45, "bouncy": 0.93, "metal": 0.15, "stone": 0.08}

var prop_id := ""
var material_name := "wood"         ## any id or alias in res://data/materials.json (193 real materials — Materials.gd)
var finish := "smooth"              ## polished | smooth | matte | rough | sandblasted | wet | oily | icy (friction, bounce, look)
const Materials = preload("res://scripts/materials.gd")

## the material's real numbers when the database knows it (Zeke 10-26: the engine + real material data do the work);
## the old 9-entry tables stay only as a fallback for names the database doesn't have
static func dens_of(m: String, dflt := 1000.0) -> float:
	return Materials.density(m, float(DENSITY.get(m, dflt))) if Materials.has(m) else float(DENSITY.get(m, dflt))
static func fric_of(m: String, fin := "smooth") -> float:
	return Materials.friction(m, fin) if Materials.has(m) else float(FRICTION.get(m, 0.6))
func _phys_mat() -> PhysicsMaterial:
	if Materials.has(material_name): return Materials.physics_material(material_name, finish).duplicate()
	var pm := PhysicsMaterial.new(); pm.friction = FRICTION.get(material_name, 0.6); pm.bounce = BOUNCE.get(material_name, 0.05)
	return pm
## the coarse family older systems speak (impact sounds, rolling tables, break limits): "metal", "glass", "wood" …
func family() -> String:
	return Materials.family(material_name) if Materials.has(material_name) else material_name
var shape_kind := "box"                  # box | sphere | cylinder
var size := Vector3(0.2, 0.2, 0.2)       # box: full extents; sphere: x = radius; cylinder: x = radius, y = height
var color := Color(0.6, 0.45, 0.3)
var hollow := 0.0                        # 0 = solid; else the fraction of the solid volume that's material (mug ~0.35, ball shell ~0.07)
var parts: Array = []                    # BUILT pieces (Build): [{k, s:Vector3, c:Color, m, o:Transform3D, h: hollow frac}] glued into one body
var model_path := ""                     # a 3D MODEL as a prop (physics pass 8): its meshes drawn, its convex hull(s) collide
var model_scale := 1.0
var open_shell := false                  # an open shell (helmet, bucket, bowl): floods in water — only its material displaces
var fixed := false                       # BUILT pieces: anchored in place (can't be grabbed until unfixed)
var jointed := false                     # on a hinge/joint (door, lever, seesaw, swing): the joint carries its weight —
                                         # you swing it, you don't lift it (no lift limit, no gravity compensation)
var model_part := ""                     # MODEL PARTS (10-24, Zeke's Meshy props): keep only this named node of the model (+ its
                                         # COL_<part>_* pieces) — e.g. one ring of the gyroscope, the chest's lid
## (bugpass-1104, shapes S7b) contact reports kept on AT REST for a collider of several convex pieces. Godot's Jolt turns
## manifold reduction ON for a body that reports nothing (jolt_body_3d.cpp: mUseManifoldReduction = !reports_contacts());
## for a compound it then keeps ≤ 4 of the pieces' contacts, and which 4 depends on the pose: the dinner plate set down
## turned 5–30/90/135° came to rest TILTED 2.9° with its foot 2.8 mm into the table (bare Jolt, probes/s7b_yaw.gd), 0°/45°/
## 180° flat. In game Impacts switched reports on while it moved and off once slow ⇒ reduction flipped with them ⇒ it
## rocked rim to rim for 10 s+. With reports on it rests flat at every yaw (≤ 0.1 mm, ≤ 0.08°). Only flat dishes
## (_decide_rest_reports), and only while touching something (impacts.gd _rest_reports); everything else keeps 0.
var rest_reports := 0
var mass_kg := 0.0                       # > 0: the real-world mass (a model's hull-volume estimate is only a guess)
var com_local := Vector3.INF             # finite: a custom centre of mass (a sword balances just in front of its guard)
var mass_model: Array = []               # (10-27) the REAL mass distribution of a composite thing, in my frame — rods
                                         # {"from", "to", "kg", "taper" (tip density share lost, 0..1), "w" (half-width)}
                                         # and points {"at", "kg", "w"}: sets mass, centre of mass AND inertia (a steel blade
                                         # far from the hand + an iron pommel), instead of uniform density over the hulls
var docked := false                      # seated in a SOCKET (socket.gd): frozen in place on every peer until someone grabs it
var vis_model := "":                     ## (10-26) a MODEL drawn in place of the primitive/part meshes (physics unchanged)
	set(v):
		vis_model = v
		if is_inside_tree() and v != "": _apply_vis.call_deferred()   # (set after it was added: still applies)
var vis_xform := Transform3D()            ## where that model sits in my frame
var vis_fit := false                      ## scale the model to my primitive's size (a cylinder: Ø = 2·size.x, height size.y)
var vis_tint := false                     ## paint the model my colour (+ my material's look)
var model_collider := ""                 # a model drawn as-is but colliding as a PRIMITIVE: "sphere" (a beach ball) | "box" (a die:
                                         # Jolt's convex radius = its bevel) — also gives it the primitive's air drag / Magnus / rolling
var bounce := -1.0                       # ≥ 0: restitution override (a shield 0, a beach ball 0.8)
var inflated := 0.0                      # > 0: an INFLATED shell's enclosed air volume (m³) — that air (ρV) and the outside air it
                                         # shoves aside (added mass ½ρV) move with it: inertia vs drag only (its WEIGHT is the shell:
                                         # the enclosed air's weight is cancelled by its buoyancy) — a beach ball (10-31)
var air_cd := -1.0                       # > 0: drag coefficient override (a football flies nose-first: ~0.2, not a box's 1.05)
var axis_damp := Vector3.ZERO            # per-LOCAL-axis angular damping, 1/s (a football: spin about its long axis lasts, wobble dies)
# sync state (Props)
var owner_peer := 1
var desktop_held := false
var dock_carrier: Node = null            ## (socket.gd, 10-27) docked + carried rigidly by a moving socket: ignore network playback
var _net_target: Transform3D
var _has_net_target := false

func _ready() -> void:
	super._ready()
	if vis_model != "": _apply_vis.call_deferred()       # (after whichever builder below made the meshes)
	second_hand_grab = SecondHandGrab.SECOND          # two-handed grabs
	release_mode = ReleaseMode.UNFROZEN
	collision_layer = Layers.PROPS
	collision_mask = Layers.PROP_MASK
	# XR Tools captured its "original" layers in @onready BEFORE this ran (= the RigidBody defaults 1/1) and restores
	# them on every drop ⇒ VR could grab each prop only ONCE (bug sweep 10-23). Make them the real ones.
	original_collision_layer = collision_layer; original_collision_mask = collision_mask
	picked_up_layer = Layers.HELD
	continuous_cd = true                              # thrown things don't tunnel through walls
	can_sleep = true
	if model_path != "":
		_build_model(); return
	if not parts.is_empty():
		_build_parts()
		if not mass_model.is_empty(): _apply_mass_model()      # (a steel axe head on a wooden handle: not one density)
		return
	var mi := MeshInstance3D.new()
	var cs := CollisionShape3D.new()
	var vol := 0.0
	match shape_kind:
		"sphere":
			var m := SphereMesh.new(); m.radius = size.x; m.height = size.x * 2.0
			var s := SphereShape3D.new(); s.radius = size.x
			mi.mesh = m; cs.shape = s; vol = 4.0 / 3.0 * PI * pow(size.x, 3)
		"cylinder":
			var m := CylinderMesh.new(); m.top_radius = size.x; m.bottom_radius = size.x; m.height = size.y
			cs.shape = cyl_shape(size.x, size.y); cs.set_meta("cyl_rh", Vector2(size.x, size.y))
			mi.mesh = m; vol = PI * size.x * size.x * size.y
		_:
			var m := BoxMesh.new(); m.size = size
			var s := BoxShape3D.new(); s.size = size
			mi.mesh = m; cs.shape = s; vol = size.x * size.y * size.z
	_small_margin(cs.shape, size if shape_kind != "sphere" else Vector3(size.x, 0, 0), shape_kind)
	if hollow > 0.0: vol *= hollow
	mass = max(vol * dens_of(material_name), 0.02)
	_hollow_inertia()
	_roll_r = size.x
	match shape_kind:
		"sphere": _air_area = PI * size.x * size.x; _air_cd = 0.47
		"cylinder": _air_area = (PI * size.x * size.x + 2.0 * size.x * size.y) * 0.5; _air_cd = 0.8
		_: _air_area = (size.x * size.y + size.y * size.z + size.x * size.z) / 3.0; _air_cd = 1.05
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; linear_damp = 0.0      # real air drag replaces the flat 10 %/s
	if shape_kind == "sphere": _roll_mu = float(Impacts.ROLL.get(family(), 0.006))
	elif shape_kind == "cylinder": _roll_mu = float(Impacts.ROLL_CYL.get(family(), Impacts.ROLL_CYL_DEFAULT))
	physics_material_override = _phys_mat()
	var mat := StandardMaterial3D.new(); mat.albedo_color = color
	if Materials.has(material_name):                    # the LOOK from the same data: roughness by finish, metal, clear glass
		var vm: StandardMaterial3D = Materials.visual(material_name, finish)
		mat.roughness = vm.roughness; mat.metallic = vm.metallic
		if vm.metallic > 0.5 and color == Color.WHITE: mat.albedo_color = vm.albedo_color   # bare metal: its measured colour
		if vm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.albedo_color.a = vm.albedo_color.a
	else:
		mat.roughness = 0.2 if family() in ["metal", "glass", "ceramic"] else 0.75
		mat.metallic = 0.85 if family() == "metal" else 0.0
	if family() == "glass" and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.albedo_color.a = 0.45
	mi.material_override = mat
	mi.visibility_range_end = 50.0; mi.visibility_range_end_margin = 5.0   # performance (research §5): small things vanish far off
	add_child(mi); add_child(cs)
	Solid.decor(mi)      # the rigid body itself is the solid thing
	picked_up.connect(func(_p): Props.local_grabbed(self))
	dropped.connect(func(_p): Props.local_dropped(self))
	grabbed.connect(func(_p, _by): _weigh_grab.call_deferred())

## VR grab vs your strength (Zeke 10-29 RULE: "too heavy to lift ≠ can't grab — you can still GRAB it, it just doesn't
## move"). The grab always holds: the hold is FORCE-LIMITED (_phys_hold, Strength.max_force), so past your strength gravity
## wins — the thing stays on the floor, your hand stays ON it (the BONELAB ghost shows your real hand) and you can still
## drag it. It only slips out the way any hold does: your hand pulled SLIP_M away from it. This used to DROP it at once
## (past two hands) or after 0.8 s without a second hand — a grab that was refused. Now it just tells you why it won't lift.
func _weigh_grab() -> void:
	var pl = Net.world.player if Net.world else null
	if pl == null or pl.get("rig_kind") != "vr" or not is_picked_up() or jointed: return
	# (the RIGID comfort hold — physics_hold off — is a kinematic carry with no force limit: there a too-heavy thing still has
	# to be refused, or it would float up in your hand)
	if mass > Strength.capacity(pl, 2) * 1.3:
		if not phys_hold: drop()
		pl.show_notice("%.0f kg — too heavy to lift%s" % [mass, ". You can drag it." if phys_hold else ""]); return
	if mass > Strength.capacity(pl, 1) * 1.3:
		await get_tree().create_timer(0.8).timeout
		if is_picked_up() and not (_grab_driver and _grab_driver.secondary):
			if not phys_hold: drop()
			pl.show_notice("%.0f kg — use both hands%s" % [mass, " to lift it" if phys_hold else ""])

## Godot calls this for every AWAKE body each physics step (whoever woke it: a hit, a grab, a reset, a script) —
## the cheapest reliable way to tell the impact system "watch me" (sleeping_state_changed misses script wake-ups).
var _watched := false
## ROPES (field test 10-26 P1 "the swing and the punching bag are rigid rods"): one-sided distance constraints — a rope PULLS
## (never pushes): taut it stops the attach point going further than `len` from its anchor (an inelastic impulse at the point,
## so the body also swings/twists correctly), slack it does nothing — punch a bag UP and it rises and falls back, a swing seat
## pushed up goes slack. [{anchor: Vector3 world, local: Vector3 body-frame attach point, len: float}]
var ropes: Array = []
func _ropes(st: PhysicsDirectBodyState3D) -> void:
	var dt: float = st.step
	for r in ropes:
		var xf: Transform3D = st.transform
		var p: Vector3 = xf * (r.local as Vector3)
		var d: Vector3 = p - (r.anchor as Vector3)
		var dist := d.length()
		if dist <= float(r.len) - 0.004 or dist < 1e-6: continue    # (act from just BEFORE taut, so a resting load isn't let
		                                                            #  free-fall one tick each time it settles a hair short)
		var n := d / dist
		var com: Vector3 = xf.origin + st.center_of_mass
		var rr: Vector3 = p - com
		var vp: Vector3 = st.linear_velocity + st.angular_velocity.cross(rr)
		var vn := vp.dot(n) + st.total_gravity.dot(n) * dt        # (+ this tick's gravity: else a hanging load creeps 1 g·dt
		                                                          #  per tick and never sleeps — measured 0.109 m/s 'at rest')
		# pull back what's already over (Baumgarte, soft) — but only beyond a 3 mm slop: correcting every last bit each tick made
		# a hanging bag jitter forever (measured 0.11 m/s 'at rest'); within the slop it just stops the outward motion
		var over := dist - float(r.len) - 0.003
		var bias: float = 0.2 * maxf(over, 0.0) / dt
		var target := -bias
		if vn <= target: continue
		var rxn := rr.cross(n)
		var k: float = st.inverse_mass + rxn.dot(st.inverse_inertia_tensor * rxn)
		if k <= 1e-9: continue
		var j: float = -(vn - target) / k
		st.apply_impulse(n * j, p - xf.origin)          # (Godot: offset from the body ORIGIN, global)

func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	if not _watched: _watched = true; Impacts.wake(self)
	if not ropes.is_empty() and not freeze: _ropes(st)
	if axis_damp != Vector3.ZERO and not freeze and st.angular_velocity.length() > 0.05:
		var bb := st.transform.basis.orthonormalized()
		var wl: Vector3 = bb.inverse() * st.angular_velocity
		var k := (Vector3.ONE - axis_damp * st.step).clamp(Vector3.ZERO, Vector3.ONE)
		st.angular_velocity = bb * (wl * k)
	if _roll_mu > 0.0 and not freeze and not phys_hold and not desktop_held: _resist(st)
	if not freeze and not phys_hold and not desktop_held and _air_area > 0.0: _air(st)

## AIR (research real_physics §2, applied 10-24): REAL quadratic drag F = −½ρ·Cd·A·|v|v instead of Godot's flat 10 %/s
## "damping" (which slowed a thrown brick as much as a beach ball). Exact one-step solution for dv/dt = −c·v² — it can
## never reverse a throw. Balls also get MAGNUS lift ½ρ·A·C_L·|v|²·(ω⊥×v)^ — throw with spin and it curves — with the
## measured baseball fit C_L = 1.12·S/(0.583 + 2.333·S), S = r|ω⊥|/|v| (Nathan; formula only, the code is GPL).
const RHO_AIR := 1.225
var _air_area := -1.0
var _air_cd := 1.0
func _air(st: PhysicsDirectBodyState3D) -> void:
	var v: Vector3 = st.linear_velocity
	var spd: float = v.length()
	if spd < 0.3: return
	var c: float = 0.5 * RHO_AIR * _air_cd * _air_area / max(mass + 1.5 * RHO_AIR * inflated, 0.01)
	var new_spd: float = spd / (1.0 + c * spd * st.step)
	st.linear_velocity = v + v / spd * (new_spd - spd)
	if shape_kind == "sphere" and parts.is_empty():
		var w: Vector3 = st.angular_velocity
		if w.length() > 0.5:
			var w_perp: Vector3 = w - v * (w.dot(v) / (spd * spd))
			var S: float = size.x * w_perp.length() / spd
			var cl: float = 1.12 * S / (0.583 + 2.333 * S)
			st.apply_central_force(0.5 * RHO_AIR * _air_area * cl * spd * spd * w_perp.cross(v).normalized())

## ROLLING RESISTANCE + SPIN FRICTION at the VELOCITY level (bug pass 2): Jolt has neither, and a resisting TORQUE
## doesn't work at low speed under Jolt's contact friction (a steel ball levelled off at 0.09 m/s and rolled forever).
## Bullet's way (research real_physics §1d): each step take Δω = I⁻¹·(μr·N·r)·dt out of the rolling spin — clamped so it
## can only STOP the spin, never reverse it — and likewise torsional friction μs·N·a out of spin about the contact
## normal. Contact friction then carries the slower spin into slower travel, and a stopped thing truly stops + sleeps.
var _roll_mu := -1.0
var _roll_r := 0.05
var _roll_prev := Vector3.ZERO ## last tick's rolling spin (a reversal = rocking, not rolling)
var _rock_t := 0.0
const ROCK_HOLD := 0.3
const SPIN_PATCH := 0.012

func _resist(st: PhysicsDirectBodyState3D) -> void:
	var w: Vector3 = st.angular_velocity
	var v: Vector3 = st.linear_velocity
	var sp: float = v.length()
	if sp < 0.008 and w.length() * _roll_r < 0.006: return      # (at rest / jitter: never write — a velocity write keeps it awake; Jolt sleeps it below 0.03)
	# what's under me: a short ray (contact reports are off for slow props)
	var com: Vector3 = st.transform.origin + st.center_of_mass             # (center_of_mass = global offset from the origin)
	var q := PhysicsRayQueryParameters3D.create(com, com + Vector3(0, -(_roll_r + 0.03), 0))
	q.collision_mask = Layers.WORLD | Layers.PROPS
	q.exclude = [get_rid()]
	var hit := st.get_space_state().intersect_ray(q)
	if hit.is_empty(): return                                   # in the air: no rolling loss
	var n: Vector3 = hit.normal
	var dt: float = st.step
	var g: float = st.total_gravity.length()                     # (the moon zone is 1.62, not 9.81)
	var mu: float = _roll_mu * Surfaces.roll_mult(hit.collider)  # what I roll ON matters: stone ×1, grass ×5, carpet ×3.5, ice ×0.3
	var base := Vector3.ZERO                                     # brake relative to what I roll ON (a tray, the seesaw)
	if hit.collider is RigidBody3D: base = (hit.collider as RigidBody3D).linear_velocity
	v -= base; sp = v.length()
	var w_spin := n * w.dot(n)
	var w_roll := w - w_spin
	# ROLLING, NOT ROCKING (bug pass 1, 10-27 — mp/claim C2): a mug knocked onto its side CHATTERED forever (~7 Hz,
	# |ω| up to 2.4 rad/s for 9 s+, 7 of 12 random drops; 0 of 12 with this brake off). It rocks between its body and its
	# HANDLE; each tick this brake cut 10–30 % of the velocity (the low-speed floor below), Jolt's WARM-STARTED contact
	# impulses — sized for the uncut velocity — then overshot, the rock reversed, the brake cut again: a limit cycle.
	# A rocking mug never counted as still, so a claimed cup was never handed back. Rolling resistance is a property of
	# sustained ROLLING (Bullet applies it as solver rows at a rolling contact; Jolt/PhysX have none and leave rocking to
	# the contacts + restitution); a body whose roll REVERSED in the last ROCK_HOLD s is rocking — leave it to Jolt.
	if w_roll.dot(_roll_prev) < 0.0: _rock_t = ROCK_HOLD
	_roll_prev = w_roll
	if _rock_t > 0.0:
		_rock_t -= dt; return
	# ROLLING: shrink travel AND roll-spin by the SAME factor (decel ≈ μr·g·5/7). Taking spin out alone made the ball
	# slip on Jolt's cached contact, whose friction put the energy right back (a steel ball held 0.09 m/s forever —
	# measured with torques, spin writes, angular AND linear damping); a consistent rolling state has no slip to fight.
	# ENGINE QUIRK (reproduced in a bare Godot 4.7.2/Jolt project, 10-24): with Jolt's body-pair CONTACT CACHE on (default,
	# 1 mm), a gentle resisting push can't slow a rolling ball below ~0.09 m/s (= 1 mm per 90 Hz tick) — it holds that
	# speed forever; cache off, or a ~5× stronger resistance, and it stops. So below 0.2 m/s the decel has a floor of
	# 0.35 m/s² — a real ball also "settles" quickly at the end of a roll (surface grit) — and it comes to rest.
	var k := 1.0
	if sp > 1e-4:
		var a: float = mu * g * 0.7
		if sp < 0.2: a = max(a, 0.35 * g / Strength.G)
		k = max(0.0, 1.0 - a * dt / sp)
		if sp < 0.01: k = 0.0                                   # the last crawl: stop, so Jolt can sleep it
	# SPIN about the contact normal (a top, a coin): torsional friction
	var ws_len: float = w_spin.length()
	if ws_len > 1e-4:
		var fr: float = physics_material_override.friction if physics_material_override else 0.6
		var cut: float = fr * g * SPIN_PATCH * dt / max(_roll_r * _roll_r * 0.4, 1e-5)   # Δω ≈ μ·g·a·dt / (I/m)
		w_spin = Vector3.ZERO if cut >= ws_len else w_spin * (1.0 - cut / ws_len)
	st.linear_velocity = base + v * k
	st.angular_velocity = w_roll * k + w_spin

## PRECISE GRABS (10-27, Zeke+Vale spec §4 P2 "chess pieces have inaccurate collider/grab precision"): XR Tools picks, among
## everything within the hand's 12 cm grab sphere, the object whose ORIGIN is nearest — a chess piece's origin is its base,
## so a hand at a tall piece's head could take the short neighbour, and a hand 10 cm off the board took whatever piece was
## nearest. Now (1) the nearest SURFACE wins (my real colliders: box / sphere / cylinder / capsule exact, hulls by their box),
## and (2) a SMALL thing (under SMALL_M across) has to be within SMALL_GRAB_R of your hand to be taken at all — you close
## your fingers ON a chess piece, not near it. Bigger things keep XR Tools' reach.
const SMALL_M := 0.12
const SMALL_GRAB_R := 0.045
var _ext_cache := Vector3.ZERO
func can_pick_up(by: Node3D) -> bool:
	if not super.can_pick_up(by): return false
	if is_picked_up() or not (by is XRToolsFunctionPickup): return true            # (second hands: XR Tools' rules)
	var area = by.get("_object_in_grab_area")
	if not (area is Array and (area as Array).has(self)): return true                # a RANGED grab (pointing from afar): unchanged
	var at: Vector3 = by.global_position
	var mine := float(_area_dists(by).get(self, grab_dist(at)))
	if _ext_cache == Vector3.ZERO: _ext_cache = _extent_sizes()
	if _ext_cache.z < SMALL_M and mine > SMALL_GRAB_R: return false
	if area.size() > 1:
		var dd := _area_dists(by)
		for o in dd:
			if o == self or not is_instance_valid(o) or o.get("enabled") == false or o.is_picked_up(): continue
			if float(dd[o]) < mine - 0.004: return false                          # someone's surface is clearly nearer the hand
	return true

## every grab-area object's surface distance, ONCE per physics frame per hand (XR Tools asks can_pick_up of each object every
## frame — comparing each against all the others would be n² shape tests a frame on a chess board)
static var _gd_frame := -1
static var _gd_by: Object = null
static var _gd := {}
static func _area_dists(by: Node3D) -> Dictionary:
	var fr := Engine.get_physics_frames()
	if fr != _gd_frame or _gd_by != by:
		_gd_frame = fr; _gd_by = by; _gd = {}
		var at := by.global_position
		for o in by.get("_object_in_grab_area"):
			if is_instance_valid(o) and o.has_method("grab_dist"): _gd[o] = o.grab_dist(at)
	return _gd

## distance from a world point to my nearest collider surface (≤ 0 inside)
var _shape_bb := {}
func grab_dist(p: Vector3) -> float:
	var best := INF
	for cs in get_children():
		if not (cs is CollisionShape3D) or cs.disabled or cs.shape == null: continue
		var l: Vector3 = (cs as CollisionShape3D).global_transform.affine_inverse() * p
		var sh: Shape3D = cs.shape; var d := INF
		if sh is SphereShape3D: d = l.length() - (sh as SphereShape3D).radius
		elif sh is CylinderShape3D or cs.has_meta("cyl_rh"):
			var rh: Vector2 = cs.get_meta("cyl_rh") if cs.has_meta("cyl_rh") else Vector2((sh as CylinderShape3D).radius, (sh as CylinderShape3D).height)
			var rr: float = Vector2(l.x, l.z).length() - rh.x; var yy: float = absf(l.y) - rh.y * 0.5
			d = Vector2(maxf(rr, 0.0), maxf(yy, 0.0)).length() + minf(maxf(rr, yy), 0.0)
		elif sh is CapsuleShape3D:
			var cp := sh as CapsuleShape3D; var hl: float = maxf(cp.height * 0.5 - cp.radius, 0.0)
			d = Vector3(l.x, l.y - clampf(l.y, -hl, hl), l.z).length() - cp.radius
		else:
			if not _shape_bb.has(sh): _shape_bb[sh] = sh.get_debug_mesh().get_aabb() if not (sh is BoxShape3D) else AABB(-(sh as BoxShape3D).size * 0.5, (sh as BoxShape3D).size)
			var bb: AABB = _shape_bb[sh]
			var q := Vector3(maxf(bb.position.x - l.x, l.x - bb.end.x), maxf(bb.position.y - l.y, l.y - bb.end.y), maxf(bb.position.z - l.z, l.z - bb.end.z))
			d = Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)
		best = minf(best, d)
	return best

## MASS MODEL (10-27, Zeke+Vale spec §3/§7 P1 "the sword is too light"): Jolt gives a model prop the inertia of UNIFORM density
## over its collision hulls — the sword's fat crossguard hull took mass it hasn't got and the thin blade too little, so it
## swung like a stick light at the tip. A real sword is a steel blade (most of the mass, out past the hand) balanced by
## a pommel: authored parts give the true centre of mass and inertia tensor (principal moments along my local axes).
static func mass_props(model: Array) -> Dictionary:
	var pts := []                                                   # [pos, kg, w] point masses (rods sliced into 24)
	for e in model:
		if e.has("from"):
			var a: Vector3 = e.from; var b: Vector3 = e.to; var tp: float = float(e.get("taper", 0.0))
			var wsum := 0.0; var sl := []
			for i in 24:
				var f := (i + 0.5) / 24.0
				var dens: float = 1.0 - tp * f
				sl.append([a.lerp(b, f), dens]); wsum += dens
			for q in sl: pts.append([q[0], float(e.kg) * q[1] / wsum, float(e.get("w", 0.0))])
		else:
			pts.append([e.at, float(e.kg), float(e.get("w", 0.0))])
	var m := 0.0; var c := Vector3.ZERO
	for q in pts: m += q[1]; c += (q[0] as Vector3) * q[1]
	c /= maxf(m, 1e-6)
	var I := Vector3.ZERO
	for q in pts:
		var r: Vector3 = (q[0] as Vector3) - c; var k: float = q[1]; var w: float = q[2]
		var own: float = k * w * w / 3.0                             # a slice's own width (blade/guard/pommel breadth)
		I += Vector3(k * (r.y * r.y + r.z * r.z) + own, k * (r.x * r.x + r.z * r.z) + own, k * (r.x * r.x + r.y * r.y) + own)
	return {"kg": m, "com": c, "inertia": I}

func _apply_mass_model() -> void:
	var mp := mass_props(mass_model)
	mass = float(mp.kg)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = mp.com; com_local = mp.com
	inertia = mp.inertia

## HANDLE GRIPS (10-27, spec §7 P1 "sword poorly aligned in grip; the dagger should default to its hilt"): a grip with
## "axis" (the handle's direction in my frame, pointing OUT OF THE THUMB SIDE — toward a blade) and optionally "edge" (the
## direction the true edge faces) turns me so the handle lies IN the fist: along the OpenXR GRIP pose's −Z ("the ray through
## the tube formed by your non-thumb fingers, little finger → thumb", OpenXR 1.0 §6.3.2), the edge toward the knuckles
## (grip ±Y: the palm normal is grip X). Forward or reverse grip / edge sign = whichever is nearer how you took it. "len"
## lets the hand sit anywhere along the handle (B&S Handle length). Without a tracked grip pose (bots, tests, desktop)
## it falls back to the old rule: slide onto the grip, keep the wrist angle.
static func axis_grip_basis(obj: Basis, axis_l: Vector3, fist_w: Vector3, edge_l := Vector3.ZERO, knuckle_w := Vector3.ZERO) -> Basis:
	var b := obj.orthonormalized()
	var a_now: Vector3 = (b * axis_l).normalized(); var f := fist_w.normalized()
	var target := f if a_now.dot(f) >= 0.0 else -f
	if a_now.dot(target) < 0.99999:
		var ax := a_now.cross(target)
		b = (Basis(ax.normalized(), a_now.angle_to(target)) if ax.length() > 1e-6 else Basis(_perp(a_now), PI)) * b
	if edge_l != Vector3.ZERO and knuckle_w != Vector3.ZERO:          # roll about the handle: the edge to the knuckles
		var e_now: Vector3 = (b * edge_l).normalized()
		var k := (knuckle_w - target * knuckle_w.dot(target)).normalized()
		if e_now.dot(k) < 0.0: k = -k
		var e_p := (e_now - target * e_now.dot(target)).normalized()
		var roll := e_p.signed_angle_to(k, target)
		b = Basis(target, roll) * b
	return b

static func _perp(v: Vector3) -> Vector3:
	return v.cross(Vector3.UP).normalized() if absf(v.dot(Vector3.UP)) < 0.9 else v.cross(Vector3.RIGHT).normalized()

## the grabbing hand's GRIP pose (XRController3D pose "grip" on the rig), or null when it isn't tracked
static func grip_pose_of(grabber: Node) -> Node3D:
	var n: Node = grabber
	var ctl: XRController3D = null
	while n != null:
		if n is XRController3D and ctl == null: ctl = n
		if n is XROrigin3D: break
		n = n.get_parent()
	if n == null or ctl == null: return null
	var g = n.get("grip_l" if ctl.tracker == "left_hand" else "grip_r")
	if g is XRController3D and is_instance_valid(g) and (g as XRController3D).get_has_tracking_data(): return g
	return null

## the same throw-speed cap for VR as desktop (crossplay fairness): no 40 m/s flicks
const MAX_THROW := 16.0
const THROW_STROKE_M := 0.7       # how far an arm pushes a throw: v ≤ √(2·F·stroke/m) — heavy things can't be flicked
## GRIP POINTS + HAND SHAPES (gap list #14). An object can name where it's MEANT to be held — a mug's handle, the bow's
## riser, a door's handle, the lever's bar: a hand that closes within GRIP_REACH of one SLIDES ONTO it (position only — the
## wrist keeps the angle you grabbed at, so nothing twists out of your hand; built without a headset, so no guessed
## orientations), and the fingers take that grip's shape. Anything else is held where you grab it, fingers shaped by the
## object's size (a ball = rounded, a cup = wrapped, a thin card = pinched). The shape drives my avatar's finger curl,
## which every other player sees too (curl rides the pose packet).
const GRIP_REACH := 0.10
var grips: Array = []                    ## [{"at": Vector3 (local), "curl": Vector2(grip fingers, index), "reach": m (opt.)}]
var _dyn_points := {}                    ## grabber -> the XRToolsGrabPoint we move onto the chosen grip
var _held_grip := {}                     ## grabber -> the grip dictionary it's on

func _get_grab_point(grabber: Node3D, current: XRToolsGrabPoint) -> XRToolsGrabPoint:
	var base := super._get_grab_point(grabber, current)
	if base != null or grips.is_empty() or grabber == null: return base
	var best = null; var bd := INF
	for g in grips:
		var d := (global_transform * (g.at as Vector3)).distance_to(grabber.global_position)
		if d < float(g.get("reach", GRIP_REACH)) and d < bd: bd = d; best = g
	if best == null: return null
	var pt = _dyn_points.get(grabber)
	if pt == null or not is_instance_valid(pt):
		pt = XRToolsGrabPoint.new(); pt.name = "Grip_%d" % _dyn_points.size(); add_child(pt); _dyn_points[grabber] = pt
	var rel := global_transform.affine_inverse() * grabber.global_transform
	var at_l: Vector3 = best.at
	if best.has("axis") and float(best.get("len", 0.0)) > 0.0:           # anywhere along the handle
		var ax_l: Vector3 = (best.axis as Vector3).normalized(); var hl: float = float(best.len) * 0.5
		at_l = at_l + ax_l * clampf((rel.origin - at_l).dot(ax_l), -hl, hl)
	pt.transform = Transform3D(rel.basis, at_l)             # slide onto the grip, keep the wrist angle
	var gp: Node3D = grip_pose_of(grabber) if best.has("axis") else null
	if gp:                                                  # the handle goes IN the fist (see HANDLE GRIPS)
		var gb: Basis = gp.global_basis.orthonormalized()
		var want := axis_grip_basis(global_basis, best.axis, -gb.z, best.get("edge", Vector3.ZERO), gb.y)
		# …and the handle runs through the FIST (the grip pose's origin), not the grabber (it rides the aim pose, ahead of it)
		pt.transform = Transform3D(want.inverse() * grabber.global_basis.orthonormalized(), at_l + want.inverse() * (grabber.global_position - gp.global_position))
	_held_grip[grabber] = best
	return pt

## (tests, 10-27) where a hand closing at world point `at` would hold me: a grip point? how far from that grip's centre?
func grip_probe(atv) -> Dictionary:
	var at := atv as Vector3 if atv is Vector3 else Vector3(float(atv[0]), float(atv[1]), float(atv[2]))
	var fake := Node3D.new(); get_tree().root.add_child(fake); fake.global_position = at
	var pt = _get_grab_point(fake, null)
	var out := {"point": pt != null}
	if pt:
		var g: Dictionary = _held_grip.get(fake, {})
		out["at_grip_m"] = snappedf((global_transform * (pt.transform.origin as Vector3)).distance_to(global_transform * (g.get("at", Vector3.ZERO) as Vector3)), 0.001)
		out["hand_to_point_m"] = snappedf(at.distance_to(global_transform * (pt.transform.origin as Vector3)), 0.001)
	_held_grip.erase(fake); fake.queue_free()
	return out

## finger curl (grip fingers, index) for a hand holding this
func hand_curl(by) -> Vector2:
	if _held_grip.has(by): return _held_grip[by].get("curl", Vector2(0.85, 0.8))
	var e := _extent_sizes()                                   # sorted smallest → largest, full sizes in metres
	match shape_kind:
		"sphere":
			if size.x < 0.03: return Vector2(0.35, 0.8)          # a marble: pinched
			if size.x < 0.09: return Vector2(0.55, 0.5)          # a ball in the hand: rounded
			return Vector2(0.3, 0.3)                             # a big ball: open palm
		"cylinder":
			return Vector2(0.85, 0.75) if size.x <= 0.05 else Vector2(0.45, 0.4)   # a cup/can wraps; a jar is held open
	if e.x < 0.03: return Vector2(0.3, 0.85)                     # thin: pinched flat
	if e.x <= 0.1: return Vector2(0.75, 0.65)                    # hand-sized: gripped
	return Vector2(0.35, 0.3)                                    # big: open hold

func _extent_sizes() -> Vector3:
	var v := size if shape_kind == "box" else Vector3(size.x * 2.0, size.y if shape_kind == "cylinder" else size.x * 2.0, size.x * 2.0)
	if not parts.is_empty() or model_path != "":
		var bb := AABB(); var first := true
		for cs in get_children():
			if cs is CollisionShape3D and cs.shape:
				var a: AABB = cs.transform * cs.shape.get_debug_mesh().get_aabb()
				bb = a if first else bb.merge(a); first = false
		if not first: v = bb.size
	var arr := [v.x, v.y, v.z]; arr.sort()
	return Vector3(arr[0], arr[1], arr[2])

func let_go(by: Node3D, p_linear_velocity: Vector3, p_angular_velocity: Vector3) -> void:
	_held_grip.erase(by)
	var cap := MAX_THROW
	if phys_hold and _grab_driver and not _grab_driver.secondary:              # the LAST hand lets go = the throw
		var pl = _holder()
		var hands := 2 if _hold_hands >= 2 else 1
		cap = min(cap, sqrt(2.0 * Strength.max_force(pl, hands) * THROW_STROKE_M / max(mass, 0.02)) if pl else MAX_THROW)
		# (field test 10-26 P1 "a wrist flick flings heavy things implausibly far"): the release velocity came from the
		# CONTROLLER's motion — but under the physical hold a heavy thing can't follow a fast flick (force/torque limited by
		# your strength), so it leaves with what IT was actually doing. Light things (≪ your strength) follow the hand
		# closely, so they keep the crisp hand estimate. The engine's own result decides, by mass.
		var capk: float = Strength.capacity(pl, hands) if pl else 20.0
		var k := clampf(1.0 - mass / maxf(0.5 * capk, 0.1), 0.0, 1.0)         # 1 = trust the hand, 0 = trust the object
		p_linear_velocity = linear_velocity.lerp(p_linear_velocity, k)
		p_angular_velocity = angular_velocity.lerp(p_angular_velocity, k)
	super.let_go(by, p_linear_velocity.limit_length(cap), p_angular_velocity.limit_length(30.0))
	if by is XRToolsFunctionPickup:                             # a grace window so a released thing doesn't burst out of the palm
		var hand: Node = by.get_parent()
		get_tree().create_timer(0.2).timeout.connect(func(): if is_instance_valid(self) and not _held_by_hand(hand): _except_hand(hand, false))
	Impacts.forget(prop_id)                                         # the throw's velocity change isn't a hit (sweep 5 #1)
	if not is_picked_up() and phys_hold:
		phys_hold = false; can_sleep = true; hold_gap = 0.0; strain = 0.0
	if not is_picked_up(): _hj_free(); _hj_release()                 # no hand left ⇒ no hand joint (before the throw's first tick)

func _except_hand(hand, on: bool) -> void:
	if not (hand is PhysicsBody3D) or not is_instance_valid(hand): return
	if on and not _except_hands.has(hand):
		add_collision_exception_with(hand); _except_hands.append(hand)
	elif not on and _except_hands.has(hand):
		remove_collision_exception_with(hand); _except_hands.erase(hand)

func _held_by_hand(hand) -> bool:
	if not is_picked_up() or _grab_driver == null: return false
	for g in [_grab_driver.primary, _grab_driver.secondary]:
		if g and is_instance_valid(g) and g.by and g.by.get_parent() == hand: return true
	return false

## ── PHYSICS HOLD (Zeke 10-23 "work on the physics engine"; research vr_game_best_practices §2.3) ──────────────
## XR Tools holds things KINEMATICALLY: its grab driver teleports the body onto the hand every tick, so a held
## sword passes through tables and walls and a 15 kg block weighs nothing. Blade & Sorcery / BONELAB keep it a
## REAL body pulled toward the hand by a spring + damper with a strength limit. Here the driver still works out
## where the hand(s) want it (both hands blended, ranged-grab lerp) but no longer moves it; every tick the body
## gets the force + torque that would bring the GRIP to the hand — capped by YOUR strength (Strength.max_force,
## one or two hands) and a wrist-torque limit. So held things:
##   · stop on tables and walls, push other props, clink against other people's hands
##   · lag and sag when heavy, droop when long and held by one end (gravity acts about the grip)
##   · can't be thrown faster than your arms could push that mass
##   · slip out of your grip if dragged far from your hand (stuck behind a wall)
## Off-switch: Comfort ▸ Physical holding (falls back to XR Tools' rigid hold).
## + HELD + MY_HANDS (field test P0 10-26: "two held objects phase through each other; hands phase through held objects"):
## a held thing now meets other held things and my OTHER hand; only the hand(s) holding it are excepted (_hand_exceptions)
const HOLD_MASK := Layers.WORLD | Layers.PROPS | Layers.REMOTE_HAND | Layers.HELD | Layers.MY_HANDS
var _except_hands: Array = []        ## collision hands I ignore while they hold me (+ 0.2 s after letting go)
const FOLLOW := 30.0              # 1/s grip catch-up while not force-limited (~33 ms)
const FOLLOW_ROT := 24.0
const WRIST_M := 0.12             # torque limit = force limit × this lever (wrist + forearm)
const JUMP_M := 0.25              # the target moved this far in ONE tick ⇒ the player teleported / snap-turned: carry it rigidly
const SLIP_M := 0.6               # grip this far from the hand for SLIP_S ⇒ it slips out
const SLIP_S := 0.5
const JOINT_GAIN := 0.35
var phys_hold := false
var hold_gap := 0.0               ## metres between hand and grip (rig_xr shows the hand on the object + a ghost)
var strain := 0.0                 ## 0..1 how hard you're straining (force/torque at the limit) — haptics
var _hold_hands := 1
var _hold_prev := Transform3D()
var _hold_has_prev := false
var _slip_t := 0.0
var _rig_prev := Transform3D()
var _rig_prev_ok := false
var _hold_dv := Vector3.ZERO      ## the velocity change my hold spring gave it this tick (not a hit)
var _net_lv := Vector3.ZERO       ## last velocities from the network (kept OFF the frozen body — a kinematic body's
var _net_av := Vector3.ZERO       ##   velocity becomes a conveyor-belt surface velocity in Jolt; bug sweep 3 #5)

func pick_up(by: Node3D) -> void:
	if jointed and by.get("picked_up_ranged") == true: return     # a ranged grab of a hinged thing pulls at its HINGE (#4)
	var was_held := is_picked_up()
	super.pick_up(by)
	set_physics_process(true)
	if was_held and _grab_driver and _grab_driver.secondary and not jointed:
		# the second hand AIMS (lift one end of a plank, point a staff) instead of averaging positions (sweep 5 #3)
		_grab_driver.secondary.drive_position = 0.0; _grab_driver.secondary.drive_angle = 0.0; _grab_driver.secondary.drive_aim = 1.0
	if is_picked_up() and not bool(Settings.get_value("comfort", "physics_hold")) and not jointed:
		collision_layer = Layers.RIGID_HELD                     # rigid (comfort-off) hold: a kinematic ghost, plows nothing — but the other hand can still grab it
	if is_picked_up() and not phys_hold and by is XRToolsFunctionPickup \
			and (bool(Settings.get_value("comfort", "physics_hold")) or jointed):    # a hinged thing is ALWAYS physical (#4)
		phys_hold = true
		freeze = false; collision_mask = HOLD_MASK; can_sleep = false
		continuous_cd = true                                    # (10-26) a swung/pressed held thing must not tunnel
		_grab_driver.remote_path = NodePath()                  # the driver computes the target; we move the body
	if phys_hold and by is XRToolsFunctionPickup:
		_except_hand(by.get_parent(), true)                    # the hand holding me never fights me
		# XR Tools copies the held thing's colliders onto the hand so the hand+object stop at walls as one rigid
		# lump. The real body does that now — the copies would block the hand at the controller pose instead
		_strip_copies.call_deferred(by)

func _strip_copies(by) -> void:
	if is_instance_valid(by) and by.has_method("_remove_copied_collisions") and by.get("picked_up_object") == self:
		by._remove_copied_collisions()
		_hold_has_prev = false; _rig_prev_ok = false; _slip_t = 0.0; hold_gap = 0.0; strain = 0.0; _hj_free()

func _holder():
	return Net.world.player if Net.world else null

## where THIS hand should appear: on the object at its grip (hand = object × grab)
func hand_pose_for(by: Node3D) -> Transform3D:
	if not _grab_driver: return Transform3D()
	var g = _grab_driver.get_grab(by)
	return global_transform * g.transform if g else Transform3D()

func _hold_step(delta: float) -> void:
	var d := _grab_driver
	if d == null or not is_instance_valid(d.primary) or delta <= 0.0: return
	if freeze: freeze = false                                   # nothing else may re-freeze a held body
	var T: Transform3D = d.global_transform
	for g in [d.primary, d.secondary]:
		if g and is_instance_valid(g) and g.collision_hand: g.collision_hand.set_held_weight(0.0)   # weight lives HERE now
	# the PLAYER teleported / snap-turned: carry it along rigidly (no flinging, no lag). Judged from the rig's own jump
	# (not the target's — a fast swing of a long thing, or letting go with one hand, isn't a teleport: sweep 5 #10), and
	# never for a hinged prop: carrying a door 0.8 m off its frame on a snap turn tore it from the hinge (#2)
	var rig = d.primary.controller.get_parent() if d.primary.controller else null     # the XROrigin that moves on teleport/snap turn
	if rig is XROrigin3D:
		var rxf: Transform3D = rig.global_transform
		if _hold_has_prev and _rig_prev_ok:
			var dr := rxf * _rig_prev.affine_inverse()
			if dr.origin.length() > JUMP_M or abs(_rotvec(dr.basis.orthonormalized()).length()) > 0.15:
				_rig_prev = rxf
				_hold_prev = T
				if not jointed:
					global_transform = dr * global_transform
					linear_velocity = dr.basis * linear_velocity; angular_velocity = dr.basis * angular_velocity
					_hj_free()                                      # the anchor would MoveKinematic across the jump: a fling
				return
		_rig_prev = rxf; _rig_prev_ok = true
	var tv := Vector3.ZERO; var tw := Vector3.ZERO
	if _hold_has_prev:
		tv = (T.origin - _hold_prev.origin) / delta
		tw = _rotvec(T.basis.orthonormalized() * _hold_prev.basis.orthonormalized().inverse()) / delta
	_hold_prev = T; _hold_has_prev = true
	var st := PhysicsServer3D.body_get_direct_state(get_rid())
	if st == null: return
	var grav: Vector3 = st.total_gravity if not jointed else Vector3.ZERO    # a hinged thing hangs on its joint
	var pl = _holder()
	_hold_hands = 2 if d.secondary else 1
	var fmax: float = Strength.max_force(pl, _hold_hands) if pl else 300.0
	var tmax: float = fmax * WRIST_M
	# grip point(s) in the object's frame (hand = object × grab ⇒ the hand sits at grab.origin)
	var lp: Vector3 = d.primary.transform.origin
	if d.secondary and is_instance_valid(d.secondary): lp = (lp + d.secondary.transform.origin) * 0.5
	var grip_now: Vector3 = global_transform * lp
	var grip_want: Vector3 = T * lp
	var com: Vector3 = global_position + st.center_of_mass
	if hand_joint and not jointed:
		_hj_rig = rig as Node3D if rig is XROrigin3D else null
		_hj_step(st, T, lp, grip_now, grip_want, com, grav, fmax, tmax, delta, pl); return
	# ── linear: bring the grip to the hand (force at the centre of mass; rotation handled below)
	var err := grip_want - grip_now
	hold_gap = err.length()
	var v_grip := linear_velocity + angular_velocity.cross(grip_now - com)
	var f := mass * ((tv + err * FOLLOW - v_grip) / delta - grav)
	if jointed: f *= JOINT_GAIN      # on a hinge the effective mass at the grip is ~⅓–½ of m: full gain overshoots + buzzes (#4)
	var f_used := f.limit_length(fmax)
	if jointed: apply_force(f_used, grip_now - global_position)   # on a hinge the LEVER ARM matters (bug sweep 3 #3)
	else: apply_central_force(f_used)
	_hold_dv = f_used / max(mass, 0.01) * delta                     # Impacts subtracts my own hold push (#12)
	# ── angular: wrist torque toward the hand's orientation, fighting gravity's torque ABOUT THE GRIP
	var werr := _rotvec(T.basis.orthonormalized() * global_basis.orthonormalized().inverse())
	var alpha := (tw + werr * FOLLOW_ROT - angular_velocity) / delta
	var inv_i: Basis = st.inverse_inertia_tensor
	var tau := Vector3.ZERO
	if abs(inv_i.determinant()) > 1e-12: tau = inv_i.inverse() * alpha
	# what gravity does to a thing held at the grip — but only as much of it as the hand actually carries: the central force
	# above stands in for a lift AT THE GRIP, and past your strength (f clipped to fmax) you only lift k of the weight. The
	# full torque on a 139 kg boulder gripped 0.3 m off its centre was ~400 N·m from nowhere: it rocked ±0.4 m/s while held
	# on the floor and rolled off when let go (xr/heavy K4)
	var k_lift: float = f_used.length() / f.length() if f.length() > 1e-6 else 1.0
	var tau_g := (com - grip_now).cross(mass * grav) * k_lift
	var tau_used := (tau - tau_g).limit_length(tmax)
	if jointed: tau_used = Vector3.ZERO; tau_g = Vector3.ZERO; tau = Vector3.ZERO   # a door turns on its hinge, not with your wrist
	apply_torque(tau_used + tau_g)
	var sat: float = max(f.length() / max(fmax, 1.0), (tau - tau_g).length() / max(tmax, 0.01))
	strain = clamp((sat - 0.85) / 0.15, 0.0, 1.0)
	if jointed: strain *= clamp((hold_gap - 0.03) / 0.05, 0.0, 1.0)   # pressing a door into its hinge isn't strain; being left behind is
	# dragged too far (wedged behind a wall, too heavy to follow): it slips out of your grip
	_slip_t = _slip_t + delta if hold_gap > SLIP_M else 0.0
	if _slip_t > SLIP_S:
		_slip_t = 0.0
		drop()
		if pl and pl.has_method("show_notice"): pl.show_notice("it slipped out of your grip")

## ── THE HAND JOINT (handjoint-1102, Zeke OK 11-01; known_flakes xr/hold H2) ──────────────────────────────────────────
## The force + torque above is EXPLICIT: worked out from this tick's error and applied as a push. Two light held things
## squeezed together (both hands at one point) fought the contact solver tick against tick — a period-2 tumble (ω ±30–44
## rad/s), single-tick overlaps up to 48–87 mm; no gain/solver setting fixed it (harness/probes/heldpair_squeeze.gd).
## Hurricane VR / BONELAB hold with a SOLVER joint instead: here a collisionless KINEMATIC anchor follows where the hand
## wants my centre of mass and a Generic6DOF joint ties me to it with springs on all six axes. Under Jolt a spring is a
## position motor — a soft constraint solved IMPLICITLY with the contacts, so the wall/other can and the hand settle together.
##   · k = m ω², c = 2ζ m ω (angular: the inertia about each axis) ⇒ every mass gets the same 15 Hz, critically damped catch-up
##   · the joint's point is my CENTRE OF MASS, like the old law's central force; gravity is lifted there and its torque about
##     the GRIP added explicitly (droop), the wrist feeding forward against it — so a thing held by its end still droops by
##     the wrist limit, and a heavy thing held off-centre isn't pulled round by a lever the old law never had (a 9 kg crate
##     gripped 24 cm off its centre needed 44 N·m of wrist just to be swung: it twisted and left at 60 % of main's speed)
##   · strength: Jolt's springs have no force cap reachable from Godot (spring max-force isn't bound), so when the force the
##     spring is about to apply (+ the lift) passes Strength.max_force, this tick's spring gains and lift are scaled down to it
##     — the same limit_length as the old law: heavy things lag, sag, can't be flung, slip out
##   · the anchor is placed ONE TICK AHEAD (springs act on the start-of-step error: without a lead a held thing trailed a tick),
##     dead-reckoned from the hand's velocity between REAL pose changes: a pose arrives per render frame (sim headset 20 fps,
##     a 72 Hz headset skips every 4th 90 Hz tick) — a per-tick difference made the lead jump 2× and then pull back, braking
##     a heavy thing two ticks in three (a 9 kg crate left a 3.5 m/s swing at 2.4 m/s; main 4.0)
## Off-switch: IRIS_HAND_JOINT=0 (the explicit law above). Hinged things (jointed) keep the explicit law (their own gains).
static var hand_joint := OS.get_environment("IRIS_HAND_JOINT") != "0"
static var _hj_debug := OS.get_environment("IRIS_HJ_DEBUG") != ""   ## per-tick [hj] line: gap, speed, anchor speed, λ force/torque
static var hj_press_d := float(OS.get_environment("IRIS_HJ_PRESS_D")) if OS.get_environment("IRIS_HJ_PRESS_D") != "" else 0.01
const HJ_PRESS_HOLD_S := 0.25             ## …for this long after the last contact (a slip that breaks it for a tick doesn't unwind me)
var _hj_touch_t := 1.0
const HJ_CAUGHT_M := 0.05
var _hj_caught := false                   ## the grip has been at the hand since this joint was built (not a summon / catch-up)
const HJ_HZ := 15.0
const HJ_ZETA := 1.0
var _hj_anchor := RID()
var _hj_joint := RID()
var _hj_lp := Vector3.ZERO                ## the grip (my frame) when built — a 2nd hand / hand-off moves it ⇒ rebuild (no lead jump)
var _hj_cl := Vector3.ZERO                ## my centre of mass (my frame) the joint was built on
var _hj_aim := Transform3D()              ## the target at its last real change (a new hand pose) …
var _hj_aim_t := 0.0                      ## … and when (s, my own hold clock)
var _hj_t := 0.0
var _hj_v := Vector3.ZERO                 ## the target's velocity between its last two changes (linear, angular) — the lead
var _hj_w := Vector3.ZERO
var _hj_dtc := 0.0                        ## the interval between the last two pose changes (≈ a render frame)
const HJ_LEAD_MAX := 0.1                  ## never dead-reckon further than this past the last real pose (s; ~1 sim render frame)
var _hj_set := Transform3D()              ## where the anchor was sent last tick (= where it starts this step)
## (bugpass4 11-02) THE LEAD IS DEAD-RECKONED IN MY RIG'S FRAME. On a moving platform (Zeke on the boat) the rig moves EVERY tick
## while the hand's own pose changes once per render frame: in world space the target then stepped every tick AND jumped on a
## pose — the "velocity since the last change" mixed 1-tick and 1-frame intervals and the lead spiked (xr/bow2 B4, main: a
## two-hand bow on a sailing raft jittered 4.1 mm/tick² against the hand, the hand itself 1.4). Now: the hand's want in the rig's
## frame is extrapolated exactly as before, and the rig's own motion this tick is carried one tick ahead separately.
## …and the RIG'S OWN MOTION goes into me directly (first branch run: the lead change alone left B4 at 4.0 mm — the raft carries
## the PlayerBody unevenly, 1.4 mm/tick² of the hand's own world jerk, which a sprung anchor can only chase a tick late): each tick
## my velocity gets the change in the rig's carrying velocity at my centre of mass (+ its spin change) — I'm carried in the rig's
## frame like the hands are, the joint only does the hand-relative part. Capped by the strength limit (a heavy thing still has to
## be accelerated by your arms). On a still floor dR = identity ⇒ nothing changes.
static var hj_rig_frame := OS.get_environment("IRIS_HJ_RIG") != "0"   ## IRIS_HJ_RIG=0 ⇒ the handjoint-1102 world-frame lead, no carry
var _hj_rig: Node3D = null
var _hj_mover_t := 0.0                    ## > 0 ⇒ my holder stands on a moving floor (its ground node isn't static / moves) — 0.5 s grace
var _hj_on_mover := false
var _hj_R := Transform3D()                ## the rig's transform at my last hold tick …
var _hj_R_fr := -10                       ## … on this physics frame
var _hj_dR_prev := Transform3D()          ## the rig's motion over the previous tick (what my velocity already carries)
var _hj_dR_ok := false
var _hj_s := Vector2(-1, -1)             ## spring scales last set (linear, angular — the strength limit)

func _hj_free() -> void:
	if _hj_joint.is_valid(): PhysicsServer3D.free_rid(_hj_joint)
	if _hj_anchor.is_valid(): PhysicsServer3D.free_rid(_hj_anchor)
	_hj_joint = RID(); _hj_anchor = RID(); _hj_s = Vector2(-1, -1)

## (night-1103) the last hand let go: forget the moving-floor state — a throw from the raft left _hj_mover_t up to 0.5 s, so
## the NEXT grab (on solid ground) ran in the rig frame with the rig's carry fed into it (what 154feac gated off), and with no
## XR rig (_hj_rig null) read _hj_rig.global_transform on a null every tick until the timer ran out
func _hj_release() -> void:
	_hj_mover_t = 0.0; _hj_on_mover = false; _hj_dR_ok = false; _hj_R_fr = -10

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE: _hj_free()

func _hj_build(lp: Vector3, cl: Vector3, com: Vector3) -> void:
	_hj_free()
	var ps := PhysicsServer3D
	var here := Transform3D(global_basis.orthonormalized(), com)        # built where I AM (no jerk at the grab)
	_hj_anchor = ps.body_create(); ps.body_set_mode(_hj_anchor, PhysicsServer3D.BODY_MODE_KINEMATIC)
	ps.body_set_collision_layer(_hj_anchor, 0); ps.body_set_collision_mask(_hj_anchor, 0)
	ps.body_set_state(_hj_anchor, PhysicsServer3D.BODY_STATE_TRANSFORM, here)   # before the space: placed, not moved there
	ps.body_set_space(_hj_anchor, get_world_3d().space)
	_hj_joint = ps.joint_create()
	ps.joint_make_generic_6dof(_hj_joint, _hj_anchor, Transform3D(), get_rid(), Transform3D(Basis(), cl))
	for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
		ps.generic_6dof_joint_set_flag(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, false)
		ps.generic_6dof_joint_set_flag(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, false)
		ps.generic_6dof_joint_set_flag(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_SPRING, true)
		ps.generic_6dof_joint_set_flag(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING, true)
	_hj_lp = lp; _hj_cl = cl; _hj_set = here; _hj_s = Vector2(-1, -1); _hj_caught = false

## the spring gains × s (1 = full; < 1 = strength-limited this tick: x linear, y angular). Only touched when s moves
## (a stiffness/damping change doesn't rebuild the Jolt constraint; a limit change would)
func _hj_gains(s: Vector2, ia: Vector3) -> void:
	if _hj_s.x >= 0.0 and absf(s.x - _hj_s.x) < 0.01 * maxf(_hj_s.x, 0.01) and absf(s.y - _hj_s.y) < 0.01 * maxf(_hj_s.y, 0.01): return
	_hj_s = s
	var ps := PhysicsServer3D; var w := TAU * HJ_HZ; var m := maxf(mass, 0.01)
	for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_STIFFNESS, s.x * m * w * w)
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_DAMPING, s.x * 2.0 * HJ_ZETA * m * w)
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_STIFFNESS, s.y * ia[ax] * w * w)
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_DAMPING, s.y * 2.0 * HJ_ZETA * ia[ax] * w)

func _hj_step(st: PhysicsDirectBodyState3D, T: Transform3D, lp: Vector3, grip_now: Vector3, grip_want: Vector3, com: Vector3,
		grav: Vector3, fmax: float, tmax: float, delta: float, pl) -> void:
	var ps := PhysicsServer3D
	var bi := global_basis.orthonormalized()
	var cl: Vector3 = bi.inverse() * (com - global_position)
	# …only while I'm carried by a MOVING FLOOR (the boat, a raft, a train): the first branch put every hold in the rig frame and
	# xr/throw T1 (a light can left at ×0.13 of a 5 m/s swing) went from 1/7 on main to 5/15 — on solid ground the rig still
	# shuffles a little and the carry fed that into the throw. On a static floor this is exactly the handjoint-1102 world frame.
	var on_mover := false
	if hj_rig_frame and _hj_rig and is_instance_valid(_hj_rig):
		var pb = _hj_rig.get("body")
		if pb is Node and is_instance_valid(pb):
			var gn = pb.get("ground_node"); var gv = pb.get("ground_velocity")
			# (AnimatableBody3D IS a StaticBody3D in Godot 4 — the animated platforms are exactly the ones that move)
			if (gn is PhysicsBody3D and (gn is AnimatableBody3D or not (gn is StaticBody3D))) or (gv is Vector3 and (gv as Vector3).length() > 0.02): _hj_mover_t = 0.5
	_hj_mover_t -= delta
	on_mover = _hj_mover_t > 0.0 and _hj_rig != null and is_instance_valid(_hj_rig)
	var R: Transform3D = _hj_rig.global_transform if on_mover else Transform3D()
	if on_mover != _hj_on_mover:                                     # frame switch: the old aim/velocity mean nothing in the new one
		_hj_on_mover = on_mover; _hj_aim = R.affine_inverse() * Transform3D(T.basis.orthonormalized(), T * (global_basis.orthonormalized().inverse() * (com - global_position)))
		_hj_aim_t = _hj_t + delta; _hj_v = Vector3.ZERO; _hj_w = Vector3.ZERO; _hj_R_fr = -10
	var aim := R.affine_inverse() * Transform3D(T.basis.orthonormalized(), T * cl)   # where the hand wants my centre of mass — RIG frame
	_hj_t += delta
	var fr := Engine.get_physics_frames()
	var dR := Transform3D(); var dR_ok := false
	if _hj_R_fr == fr - 1:
		dR = R * _hj_R.affine_inverse()                              # the rig's motion over this tick (a platform, walking)
		dR_ok = dR.origin.length() <= JUMP_M and _rotvec(dR.basis.orthonormalized()).length() <= 0.15
	_hj_R = R; _hj_R_fr = fr
	var rebuilt := false
	if not _hj_joint.is_valid() or _hj_lp.distance_to(lp) > 0.001 or _hj_cl.distance_to(cl) > 0.001:
		_hj_build(lp, cl, com)                                       # (no lead until the hand's velocity is known again)
		_hj_aim = aim; _hj_aim_t = _hj_t; _hj_v = Vector3.ZERO; _hj_w = Vector3.ZERO; _hj_dtc = 0.0
		rebuilt = true
	if dR_ok and _hj_dR_ok and not rebuilt:                          # carried with the rig: its velocity CHANGE at my COM, this tick
		var dv := ((dR * com - com) - (_hj_dR_prev * com - com)) / delta
		var dw := (_rotvec(dR.basis.orthonormalized()) - _rotvec(_hj_dR_prev.basis.orthonormalized())) / delta
		var cap := fmax * delta / maxf(mass, 0.01)                   # what your arms could add in a tick
		if dv.length() > cap: dv = dv.normalized() * cap
		st.linear_velocity += dv; st.angular_velocity += dw
	_hj_dR_prev = dR; _hj_dR_ok = dR_ok                             # (only CHANGES are added: whatever I carried before stays)
	if not aim.is_equal_approx(_hj_aim) and _hj_aim_t < _hj_t:      # a new hand pose: its velocity since the last one
		var dtc := _hj_t - _hj_aim_t
		_hj_v = (aim.origin - _hj_aim.origin) / dtc if dtc <= 0.1 else Vector3.ZERO     # (from rest: no lead on the first)
		_hj_w = _rotvec((aim.basis * _hj_aim.basis.inverse()).orthonormalized()) / dtc if dtc <= 0.1 else Vector3.ZERO
		_hj_aim = aim; _hj_aim_t = _hj_t; _hj_dtc = dtc
	# where the hand will be at the END of this step — but a pose that stays put past ~1.5 of its usual interval means the
	# hand STOPPED: no lead (dead-reckoning on after a grab's one-tick jump left the anchor 0.8 m off a still hand: the crate
	# was pulled away and slipped out)
	var since := _hj_t - _hj_aim_t
	if since > 1.5 * _hj_dtc + 0.5 * delta: _hj_v = Vector3.ZERO; _hj_w = Vector3.ZERO
	var h := minf(since + delta, HJ_LEAD_MAX)
	var lead := Transform3D((Basis(_hj_w.normalized(), _hj_w.length() * h) if _hj_w.length() > 1e-6 else Basis()) * aim.basis,
		aim.origin + _hj_v * h)
	lead = R * lead                                                  # back to world (the rig has already moved this tick)
	# PRESSED, NOT WOUND UP (bugpass3 11-02, xr/hold H2): while I touch something the anchor stays within HJ_PRESS_D of me —
	# but only once the hand has CAUGHT me (grip within HJ_CAUGHT_M since the joint was built): a quiver draw pulls an arrow
	# out of the range rack 13 m away, still touching its neighbours — clamped, it never came (xr/quiver Q4, 0/3)
	if hj_press_d > 0.0:
		if not Impacts.reporting(self): Impacts.set_reporting(self, true); max_contacts_reported = 8   # (Impacts turns it on only while I move)
		if (grip_want - grip_now).length() < HJ_CAUGHT_M: _hj_caught = true
		_hj_touch_t = 0.0 if st.get_contact_count() > 0 else _hj_touch_t + delta
		if _hj_caught and _hj_touch_t < HJ_PRESS_HOLD_S and (lead.origin - com).length() > hj_press_d:
			# …and only while the hold is NOT strength-limited (λ = 1): a heavy thing is already capped by Strength.max_force — clamped
			# too, the 139 kg boulder held on the floor rocked (xr/heavy K3b 0.068 m/s, K4 moved 0.054 m: 2 fails in 6, main 0/3)
			var w0 := TAU * HJ_HZ; var a0 := 2.0 * HJ_ZETA * w0 * delta + w0 * w0 * delta * delta
			var f0 := maxf(mass, 0.01) * w0 * w0 * (lead.origin - com) / (1.0 + a0)    # the spring wound to the hand's target, + the lift
			if (f0 - maxf(mass, 0.01) * grav).length() <= fmax:
				lead.origin = com + (lead.origin - com).normalized() * hj_press_d
	var from := _hj_set; _hj_set = lead
	ps.body_set_state(_hj_anchor, PhysicsServer3D.BODY_STATE_TRANSFORM, lead)
	# what the springs are about to do this step (start-of-step error, anchor's velocity over the step) — for the strength cap.
	# Jolt solves a spring IMPLICITLY: over a step it delivers the explicit k·x + c·v divided by (1 + c·dt/m + k·dt²/m) =
	# (1 + a) — at 15 Hz / 90 Hz a ≈ 3.2, so ¼ of the explicit figure (capping on the explicit one over-throttled heavy
	# things). λ = the old law's limit_length fraction of (spring + lift); the gains that make the implicit spring deliver
	# λ of its full force: s / (1 + s·a) = λ / (1 + a)  ⇒  s = λ / (1 + a·(1 − λ))
	var w := TAU * HJ_HZ; var m := maxf(mass, 0.01)
	var a_imp := 2.0 * HJ_ZETA * w * delta + w * w * delta * delta
	var f_s := m * (w * w * (from.origin - com) + 2.0 * HJ_ZETA * w * ((lead.origin - from.origin) / delta - linear_velocity)) / (1.0 + a_imp)
	var ff := -m * grav                                              # the lift
	var f_want := f_s + ff
	var lam_f := minf(1.0, fmax / maxf(f_want.length(), 1e-6))
	var il: Basis = bi.inverse() * st.inverse_inertia_tensor.inverse() * bi      # inertia in my frame (the joint's axes)
	var ia := Vector3(maxf(il.x.x, 1e-7), maxf(il.y.y, 1e-7), maxf(il.z.z, 1e-7))
	var werr := _rotvec(from.basis * bi.inverse())
	var w_anc := _rotvec(lead.basis * from.basis.inverse()) / delta
	var tau_s := bi * (ia * (bi.inverse() * (w * w * werr + 2.0 * HJ_ZETA * w * (w_anc - angular_velocity)))) / (1.0 + a_imp)
	# gravity's torque about the GRIP for the part of the weight the hand carries (the old law's tau_g × k_lift), and the
	# wrist feeding forward against it within its limit
	var tau_g := (com - grip_now).cross(m * grav) * lam_f
	var tau_want := tau_s - tau_g
	var lam_t := minf(1.0, tmax / maxf(tau_want.length(), 1e-6))
	_hj_gains(Vector2(lam_f / (1.0 + a_imp * (1.0 - lam_f)), lam_t / (1.0 + a_imp * (1.0 - lam_t))), ia)
	apply_central_force(ff * lam_f)
	apply_torque(tau_g - tau_g * lam_t)
	_hold_dv = f_want * lam_f / m * delta                           # Impacts subtracts my own hold push (#12)
	hold_gap = (grip_want - grip_now).length()
	if _hj_debug:
		print("[hj] f%d %s gap %.3f v %.2f anchor_v %.2f |f| %.0f/%.0f N λf %.3f λt %.3f contacts %d" % [Engine.get_physics_frames(), prop_id, hold_gap,
			linear_velocity.length(), (lead.origin - from.origin).length() / delta, f_want.length(), fmax, lam_f, lam_t, st.get_contact_count()])
	var sat: float = max(f_want.length() / max(fmax, 1.0), tau_want.length() / max(tmax, 0.01))
	strain = clamp((sat - 0.85) / 0.15, 0.0, 1.0)
	_slip_t = _slip_t + delta if hold_gap > SLIP_M else 0.0
	if _slip_t > SLIP_S:
		_slip_t = 0.0
		drop()
		if pl and pl.has_method("show_notice"): pl.show_notice("it slipped out of your grip")

## rotation (basis) → rotation vector (axis × angle, shortest way)
static func _rotvec(b: Basis) -> Vector3:
	var q := b.get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var s := Vector3(q.x, q.y, q.z)
	var sl := s.length()
	if sl < 1e-7: return Vector3.ZERO
	return s / sl * (2.0 * atan2(sl, q.w))

## A built piece: one rigid body, one mesh + collider per part, mass + centre of mass from the parts.
func _build_parts() -> void:
	var total := 0.0; var com := Vector3.ZERO
	var fr := 0.0; var bo := 0.0
	for pt in parts:
		var mi := MeshInstance3D.new(); var cs := CollisionShape3D.new()
		var sz: Vector3 = pt.s; var vol := 0.0
		match str(pt.k):
			"ball":
				var m := SphereMesh.new(); m.radius = sz.x; m.height = sz.x * 2.0
				var sh := SphereShape3D.new(); sh.radius = sz.x; mi.mesh = m; cs.shape = sh; vol = 4.0 / 3.0 * PI * pow(sz.x, 3)
			"cylinder":
				var m := CylinderMesh.new(); m.top_radius = sz.x; m.bottom_radius = sz.x; m.height = sz.y
				cs.shape = cyl_shape(sz.x, sz.y); cs.set_meta("cyl_rh", Vector2(sz.x, sz.y)); mi.mesh = m; vol = PI * sz.x * sz.x * sz.y
			_:
				var m := BoxMesh.new(); m.size = sz
				var sh := BoxShape3D.new(); sh.size = sz; mi.mesh = m; cs.shape = sh; vol = sz.x * sz.y * sz.z
		_small_margin(cs.shape, sz, str(pt.k))
		var mname := str(pt.m)
		var mat: StandardMaterial3D = Build.piece_mat(mname, pt.c)
		if pt.has("tex") and ResourceLoader.exists("res://textures/%s/diff.jpg" % pt.tex):   # (10-26) a real PBR texture
			mat = PBR.mat_local(str(pt.tex), 0.3, (pt.c as Color).lightened(0.25))
		mi.material_override = mat
		mi.visibility_range_end = 80.0; mi.visibility_range_end_margin = 8.0
		mi.transform = pt.o; cs.transform = pt.o
		add_child(mi); add_child(cs); Solid.decor(mi)
		var kg: float = vol * dens_of(mname, 800.0) * float(pt.get("h", 1.0))   # h: fraction that's material (a mug's thin wall)
		total += kg; com += pt.o.origin * kg
		var ppm: PhysicsMaterial = Materials.physics_material(mname) if Materials.has(mname) else null
		fr += fric_of(mname) * kg; bo += ((ppm.bounce * (-1.0 if ppm.absorbent else 1.0)) if ppm else float(BOUNCE.get(mname, 0.05))) * kg
	mass = max(total, 0.02)
	var rr := 0.0
	for pt in parts: if str(pt.k) in ["cylinder", "ball"]: rr = max(rr, (pt.s as Vector3).x)
	if rr > 0.0 and not str(prop_id).begins_with("b"): _roll_mu = 0.03; _roll_r = rr   # a carved piece on its side wobbles to a stop (not built pieces: #11)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = com / max(total, 0.0001)
	var pm := PhysicsMaterial.new(); pm.friction = fr / max(total, 0.0001); var bavg: float = bo / max(total, 0.0001)
	pm.absorbent = bavg < 0.0; pm.bounce = absf(bavg)
	physics_material_override = pm
	material_name = str(parts[0].m)
	enabled = not fixed
	picked_up.connect(func(_p): Props.local_grabbed(self))
	dropped.connect(func(_p): Props.local_dropped(self))
	grabbed.connect(func(_p, _by): _weigh_grab.call_deferred())

## REAL INERTIA FOR HOLLOW THINGS (physics pass 8): Jolt computes inertia from the collision shape as if it were
## SOLID. A hollow ball (shell) has I = ⅔·m·r² vs a solid ball's ⅖·m·r², so on a slope it accelerates slower
## (a = g·sinθ / (1 + I/mr²): 5/7 g·sinθ solid vs 3/5 g·sinθ hollow) — the classic race. Mugs/cans/glasses are
## thin-walled tubes: about their axis I = m·r² (vs ½·m·r² solid), across it ≈ m·(r²/2 + h²/12).
func _hollow_inertia() -> void:
	if hollow <= 0.0 or hollow > 0.6: return             # mostly-solid: Jolt's solid estimate is right
	match shape_kind:
		"sphere":
			inertia = Vector3.ONE * (2.0 / 3.0 * mass * size.x * size.x)
		"cylinder":
			var r: float = size.x; var h: float = size.y
			var across: float = mass * (r * r / 2.0 + h * h / 12.0)
			inertia = Vector3(across, mass * r * r, across)

## A MODEL PROP (gap #8 "only box/sphere/cylinder props — no way to turn a model into a physics prop"): the model
## is drawn as-is; each mesh gets a simplified CONVEX HULL collider (scale baked into the hull points — Jolt dislikes
## scaled shapes); mass = material density × the hulls' volume estimate (× hollow for shells like a helmet).
## COLLISION PROXIES (10-24): a model may carry its own simplified collision as meshes named COL_* (built in Blender: a
## sword = blade/guard/grip slabs, a gyroscope ring = convex chunks of the band) — then ONLY those become hulls (and are
## removed from view); otherwise every visual mesh gets one hull as before.
func _build_model() -> void:
	var ps: PackedScene = load(model_path)
	var inst: Node3D = ps.instantiate()
	inst.scale = Vector3.ONE * model_scale
	if model_part != "":
		var keep: Node3D = inst.get_node_or_null(NodePath(model_part))
		for c in inst.get_children():
			if c.name != model_part and not str(c.name).begins_with("COL_%s_" % model_part): inst.remove_child(c); c.free()
		if keep and keep.transform != Transform3D():                 # the part's own origin (a lid's hinge line) = my origin
			var back := keep.transform.affine_inverse()
			for c in inst.get_children(): c.transform = back * c.transform
	add_child(inst)
	var vol := 0.0
	var inv := global_transform.affine_inverse()
	var box := AABB(); var first := true
	var all_mi := inst.find_children("*", "MeshInstance3D", true, false)
	var proxies := all_mi.filter(func(m): return str(m.name).begins_with("COL_"))
	if has_model_hulls(model_path) and model_collider == "":          # decomposed: the real shape supersedes hand-made proxies
		for px in proxies: px.get_parent().remove_child(px); px.queue_free()
		all_mi = all_mi.filter(func(m): return not (m in proxies)); proxies = []
	for mi in all_mi:
		Solid.decor(mi)
		if mi.mesh == null: continue
		if model_collider != "" or (not proxies.is_empty() and not (mi in proxies)):
			var vb: AABB = (inv * mi.global_transform) * mi.mesh.get_aabb()
			box = vb if first else box.merge(vb); first = false
			continue
		var xf: Transform3D = inv * mi.global_transform
		var sc := xf.basis.get_scale()
		# COLLIDER = THE SHAPE (Zeke 10-26): the model's offline convex decomposition (tools/decompose_models.gd) when it
		# exists — a mug's hollow + handle hole, a bowl's dish — else one closed hull per mesh as before
		var pieces: Array = model_hulls(model_path, str(inst.get_path_to(mi)))
		if pieces.is_empty():
			var h1 := mi.mesh.create_convex_shape(true, true) as ConvexPolygonShape3D
			if h1 == null: continue
			pieces = [h1.points]
		if pieces.size() >= 2: _compound_rest()
		for hp in pieces:
			var pts: PackedVector3Array = (hp as PackedVector3Array).duplicate()
			for i in pts.size(): pts[i] = pts[i] * sc
			var hull := ConvexPolygonShape3D.new(); hull.points = pts; hull.margin = 0.002
			var cs := CollisionShape3D.new(); cs.shape = hull
			cs.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
			add_child(cs)
		var ab: AABB = mi.mesh.get_aabb()
		vol += ab.size.x * sc.x * ab.size.y * sc.y * ab.size.z * sc.z * 0.55     # a hull fills ~half its box
		var bb: AABB = xf * ab                                                    # its box in my frame
		if proxies.is_empty(): box = bb if first else box.merge(bb); first = false
		if mi in proxies: mi.get_parent().remove_child(mi); mi.queue_free()       # a proxy is collision only
	if model_collider != "":
		for mi in proxies: mi.get_parent().remove_child(mi); mi.queue_free()
	shape_kind = "box"; size = box.size if not first else size              # (buoyancy / wind / sound radius read size; bug sweep 3)
	if model_collider == "sphere":                                     # the ball's centre is my origin (a valve may stick out)
		var r: float = max(box.size.x, box.size.z) * 0.5
		var ss := SphereShape3D.new(); ss.radius = r
		var cs := CollisionShape3D.new(); cs.shape = ss; add_child(cs)
		shape_kind = "sphere"; size = Vector3(r, 0, 0); vol = 4.0 / 3.0 * PI * pow(r, 3)
	elif model_collider == "box":
		var bs := BoxShape3D.new(); bs.size = box.size; bs.margin = min(box.size.x, min(box.size.y, box.size.z)) * 0.1
		var cs := CollisionShape3D.new(); cs.shape = bs; cs.position = box.get_center(); add_child(cs)
		vol = box.size.x * box.size.y * box.size.z
	if hollow > 0.0: vol *= hollow
	mass = max(vol * dens_of(material_name), 0.05)
	if mass_kg > 0.0: mass = mass_kg
	if com_local.is_finite():
		center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = com_local
	if not mass_model.is_empty(): _apply_mass_model()
	if model_collider == "sphere": _hollow_inertia()
	if model_collider != "" or air_cd > 0.0: _aero()          # (other models keep no drag: an AABB is a poor drag area for a blade)
	var pm := _phys_mat()
	if bounce >= 0.0: pm.bounce = bounce; pm.absorbent = false
	physics_material_override = pm
	picked_up.connect(func(_p): Props.local_grabbed(self))
	dropped.connect(func(_p): Props.local_dropped(self))
	grabbed.connect(func(_p, _by): _weigh_grab.call_deferred())

## a model prop's air drag (+ Magnus and rolling for a sphere) — the same rules as a primitive of its shape
func _aero() -> void:
	match shape_kind:
		"sphere": _air_area = PI * size.x * size.x; _air_cd = 0.47
		_: _air_area = (size.x * size.y + size.y * size.z + size.x * size.z) / 3.0; _air_cd = 1.05
	if air_cd > 0.0: _air_cd = air_cd
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; linear_damp = 0.0
	if shape_kind == "sphere":
		_roll_mu = float(Impacts.ROLL.get(material_name, 0.006)); _roll_r = size.x

## Jolt rounds every convex shape by its margin (default 0.04 m): a 1.2 cm chess-piece base became a rocking
## puck and every piece stood 15–36° crooked (10-23). Small shapes get a margin that fits them.
## CYLINDERS ARE PRISM HULLS (bug pass 2 #1): in this Jolt build a DYNAMIC CylinderShape3D does not hold a sustained
## side-on push against another curved collider — measured in a bare Jolt project (no game code): two 10.3 cm cans
## driven together by the hold law sink 9.6 cm into each other and swap sides; even a constant 1 N does it (8.5 cm);
## a dynamic cylinder pushed into a STATIC cylinder sinks 3.5 cm. The same pair as convex 32-gon prisms: 2–3 mm. (Box,
## sphere and hull partners are fine; Jolt reports ONE contact point per tick, alternating between the two rims, instead
## of a line.) So a cylinder prop collides as a 32-sided prism (its faces sit ≤ 0.5 % of r inside the circle — 0.25 mm
## on a can) and keeps its exact cylinder for grab distance (meta cyl_rh). Shared per size.
const CYL_SIDES := 32
static var _cyl_cache := {}
static func cyl_shape(r: float, h: float) -> Shape3D:
	var key := "%.5f|%.5f" % [r, h]
	if _cyl_cache.has(key): return _cyl_cache[key]
	if OS.get_environment("IRIS_CYL_SHAPE") == "1":          # A/B: the old Jolt cylinder (vr.sh tests with this env)
		var cy := CylinderShape3D.new(); cy.radius = r; cy.height = h; _cyl_cache[key] = cy; return cy
	var pts := PackedVector3Array()
	for i in CYL_SIDES:
		var a := TAU * (i + 0.5) / CYL_SIDES
		var rv := r / cos(PI / CYL_SIDES) * 0.5 + r * 0.5             # vertices just outside, faces just inside: mean ≈ r
		pts.append(Vector3(cos(a) * rv, h * 0.5, sin(a) * rv)); pts.append(Vector3(cos(a) * rv, -h * 0.5, sin(a) * rv))
	var sh := ConvexPolygonShape3D.new(); sh.points = pts
	_cyl_cache[key] = sh
	return sh

static func _small_margin(sh: Shape3D, sz: Vector3, kind: String) -> void:
	var smallest: float
	match kind:
		"ball", "sphere": smallest = sz.x * 2.0
		"cylinder": smallest = min(sz.x * 2.0, sz.y)
		_: smallest = min(sz.x, min(sz.y, sz.z))
	if smallest < 0.4: sh.margin = clamp(smallest * 0.05, 0.0005, 0.01)

## forget the network playback (teleport / respawn / new owner): snap to `xf` (or stay put) and follow fresh states
func net_reset(xf = null) -> void:
	_pb.clear(); _play_t = -1.0
	if xf is Transform3D:
		global_transform = xf; _net_target = xf; _has_net_target = true
	else:
		_has_net_target = false

## Network follow (non-owners): SNAPSHOT INTERPOLATION like the players (research §4.1) — the owner's states
## carry its clock; I play them back 100 ms behind its newest, so a thrown thing flies at true speed instead
## of rubber-banding after each packet. Old exp-smoothing stays as the fallback (no timestamps).
const NET_DELAY := 0.15          # 3 × the 20 Hz send interval: survives two lost packets in a row (Fiedler)
var _pb := []                     ## [[t, xf], …]
var _play_t := -1.0
var net_rx := 0                    ## states received (tests: does every prop get its turn?)
var follow_moved := false          ## the network playback moved me this tick (Impacts only looks at followed copies that moved)
func net_set(xf: Transform3D, lv: Vector3, av: Vector3, t := -1.0) -> void:
	net_rx += 1
	_net_target = xf; _has_net_target = true
	_net_lv = lv; _net_av = av
	if not freeze: linear_velocity = lv; angular_velocity = av
	set_physics_process(true)
	if t < 0.0: _pb.clear(); return
	if not _pb.is_empty() and t <= _pb.back()[0]:
		if t < _pb.back()[0] - 0.25: _pb.clear()         # a new owner with a different clock
		else: return
	# Hermite moves the body ORIGIN: use the origin's velocity (lv is the centre of mass's — hinged props differ)
	# it was RESTING (no states for a while) and now moves: re-time the rest sample to one send interval ago, so playback
	# glides off from rest instead of popping, stalling, and reading as a heavy hit (bug sweep 4 #5)
	if not _pb.is_empty() and t - float(_pb.back()[0]) > 0.3 and (_pb.back()[2] as Vector3).length() < 0.05:
		_pb.back()[0] = t - 0.05                                 # (only from REST — a starved/stalled mover must not pop; sweep 5 #5)
	var com_l: Vector3 = center_of_mass if center_of_mass_mode == RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM else Vector3.ZERO
	_pb.append([t, xf, lv - av.cross(xf.basis * com_l)])
	while _pb.size() > 16: _pb.pop_front()

func _physics_process(delta: float) -> void:
	if phys_hold:
		if is_picked_up(): _hold_step(delta); return
		phys_hold = false; can_sleep = true; hold_gap = 0.0; strain = 0.0; _hj_free()
	if docked and dock_carrier != null and is_instance_valid(dock_carrier) and not is_picked_up():
		_pb.clear(); _play_t = -1.0; return                   # a seat carries me (socket.gd): the network pose would trail it
	if not (_has_net_target and owner_peer != Props.me and not is_picked_up()):
		_play_t = -1.0
		if not is_picked_up(): set_physics_process(false)        # nothing to do until a state arrives / it's grabbed (perf, #6)
		return
	if _pb.size() >= 2:
		var newest: float = _pb.back()[0]
		var target: float = newest - NET_DELAY
		if _play_t < 0.0 or abs(target - _play_t) > 0.25: _play_t = target
		else: _play_t += delta * (0.5 if _play_t > newest - NET_DELAY * 0.3 else 1.0) + (target - _play_t) * clamp(delta * 2.0, 0.0, 0.2)
		_play_t = min(_play_t, newest)
		while _pb.size() > 2 and _pb[1][0] <= _play_t: _pb.pop_front()
		var a: Array = _pb[0]; var b: Array = _pb[1]
		if _play_t >= newest and (b[1] as Transform3D).is_equal_approx(global_transform):
			_net_lv = Vector3.ZERO; _net_av = Vector3.ZERO           # at rest here: a later claim mustn't inherit an old velocity (#10)
			set_physics_process(false); return                     # settled on the newest state: stop rewriting it every tick
		var span: float = max(b[0] - a[0], 0.001)
		var f: float = clamp((_play_t - a[0]) / span, 0.0, 1.0)
		var xa: Transform3D = a[1]; var xb: Transform3D = b[1]
		# HERMITE position with the sent velocities (a thrown thing arcs between packets, not in straight segments);
		# rotation slerps. Falls back to linear if the velocities disagree wildly with the motion (teleport/bounce).
		var pos := xa.origin.lerp(xb.origin, f)
		var va: Vector3 = a[2]; var vb: Vector3 = b[2]
		if span < 0.3 and (va.length() + vb.length()) * span < 3.0 * max(xa.origin.distance_to(xb.origin), 0.05):
			var f2 := f * f; var f3 := f2 * f
			pos = xa.origin * (2 * f3 - 3 * f2 + 1) + va * span * (f3 - 2 * f2 + f) + xb.origin * (-2 * f3 + 3 * f2) + vb * span * (f3 - f2)
		global_transform = Transform3D(xa.basis.orthonormalized().slerp(xb.basis.orthonormalized(), f), pos)
		if not follow_moved: follow_moved = true; if not _watched: _watched = true; Impacts.wake(self)
		return
	var k := 1.0 - exp(-18.0 * delta)
	if global_transform.origin.distance_squared_to(_net_target.origin) > 1e-8 or not global_transform.basis.is_equal_approx(_net_target.basis):
		global_transform = global_transform.interpolate_with(_net_target, k)
		if not follow_moved: follow_moved = true; if not _watched: _watched = true; Impacts.wake(self)
	else:
		set_physics_process(false)


## (10-26, field test "a mug is a cylinder + boxes; beakers look closed") a real MODEL as the look — the colliders, mass and
## liquid volume stay exactly as built; only the meshes swap (props/<name>/<name>.glb, CC0 — props/ASSET_SOURCES.md)
func _apply_vis() -> void:
	if vis_model == "" or not ResourceLoader.exists(vis_model) or get_node_or_null("Look"): return
	for c in get_children():
		if c is MeshInstance3D: (c as MeshInstance3D).visible = false
	var inst: Node3D = (load(vis_model) as PackedScene).instantiate()
	inst.name = "Look"
	if vis_fit and shape_kind == "cylinder":
		var box := AABB(); var first := true
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var bb: AABB = (mi as Node3D).transform * (mi as MeshInstance3D).get_aabb()
			box = bb if first else box.merge(bb); first = false
		if not first and box.size.y > 1e-4:
			var sxz: float = 2.0 * size.x / maxf(box.size.x, box.size.z)
			inst.scale = Vector3(sxz, size.y / box.size.y, sxz)
			inst.position = Vector3(0, -size.y * 0.5 - box.position.y * inst.scale.y, 0)
	else:
		inst.transform = vis_xform
	if vis_tint:
		var m: StandardMaterial3D = (Materials.visual(material_name, finish, color) if Materials.has(material_name) else StandardMaterial3D.new()).duplicate()
		m.albedo_color = color
		for mi in inst.find_children("*", "MeshInstance3D", true, false): (mi as MeshInstance3D).material_override = m
	for mi in inst.find_children("*", "MeshInstance3D", true, false): Solid.decor(mi)
	add_child(inst)
	# COLLIDER = THE SHAPE (Zeke 10-26: "a cup shouldn't have a cylinder collider"): the drawn model's convex pieces replace
	# the primitive stand-in (the primitive still sets mass/size/liquid geometry; only what TOUCHES changes)
	var swapped := false
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var pieces: Array = model_hulls(vis_model, str(inst.get_path_to(mi)))
		if pieces.is_empty(): continue
		if pieces.size() >= 2: _compound_rest()
		if not swapped:
			for c in get_children(): if c is CollisionShape3D: remove_child(c); c.queue_free()
			swapped = true
		var T: Transform3D = inst.transform * _rel(inst, mi)
		for hp in pieces:
			var pts := PackedVector3Array()
			for q in (hp as PackedVector3Array): pts.append(T * q)
			var hull := ConvexPolygonShape3D.new(); hull.points = pts; hull.margin = 0.002
			var cs := CollisionShape3D.new(); cs.shape = hull; add_child(cs)

var _multi_piece := false
func _compound_rest() -> void:
	if _multi_piece: return
	_multi_piece = true
	_decide_rest_reports.call_deferred()             # (once the build has set `size`)
## only a FLAT DISH (collider height < ¼ of its footprint: the plate 2.5 × 27 cm) keeps them — measured: the plate needs it,
## the bowl rests within 0.7 mm either way, and a thin-walled pint glass with reduction OFF while slow pops (a bounce that
## came back faster than it went in, then it tipped off the table: breaktest B1 broke 3/3)
func _decide_rest_reports() -> void:
	if size.y >= 0.25 * minf(size.x, size.z): return
	rest_reports = 8
	if max_contacts_reported < rest_reports: max_contacts_reported = rest_reports

## ---------- COLLIDER = THE SHAPE: offline convex pieces per model (<glb>.hulls.json by tools/decompose_models.gd) ----------
static var _hull_cache := {}
## the convex pieces (mesh-local points) of one mesh in a model; [] when the model wasn't decomposed
static func model_hulls(glb: String, mesh_path: String) -> Array:
	if glb == "": return []
	if not _hull_cache.has(glb):
		var d := {}
		var f := FileAccess.open(glb + ".hulls.json", FileAccess.READ)
		if f:
			var j = JSON.parse_string(f.get_as_text())
			if j is Dictionary and j.get("meshes") is Dictionary:
				for k in j.meshes:
					var arr := []
					for h in j.meshes[k].get("hulls", []):
						var pv := PackedVector3Array()
						for i in range(0, (h as Array).size() - 2, 3): pv.append(Vector3(h[i], h[i + 1], h[i + 2]))
						if pv.size() >= 4: arr.append(_min_thick(pv, thick_axes_mode(glb)))
					d[k] = arr
		_hull_cache[glb] = d
	return _hull_cache[glb].get(mesh_path, [])

## a convex piece thinner than MIN_THICK along an axis is grown to MIN_THICK about its centre on that axis: a 4 mm dagger-blade
## piece let a 25 m/s stab tunnel the 8 cm board (Jolt's CCD scales with the piece's inner radius). 1 cm is invisible at hand
## scale and the usual game-physics floor for collider thickness.
## (bug pass 6, measured) ONLY for fast THIN things — the blades and the arrow (THIN_GUARD) — and along the piece's OWN principal
## axes (PCA), not the world's. Why: (1) the one tunnel ever measured was a blade; with the floor OFF the 25 m/s dagger stab
## (training D3) and every pierce check (stone/metal never let a blade in, 8 tries) still pass — Jolt CCD (continuous_cd on
## every prop) + pierce.gd's tip sweep catch it now. (2) On a vessel the floor is pure fat: a 3 mm beaker wall grown to 12 mm
## stands 4.5 mm proud of BOTH faces (exposed-surface fat beaker 0.027 off → 0.072 world-axis → 0.201 own-axis). (3) World
## axes were simply wrong: a blade piece tilted 45° in its model isn't < 12 mm along any world axis, so it stayed 4 mm, while a
## small tilted piece got stretched in its own plane. IRIS_MIN_THICK_MODE=aabb|obb|off (every model) for A/B tests.
const MIN_THICK := 0.012
const THIN_GUARD := ["res://props/dagger/dagger.glb", "res://props/sword/sword.glb", "res://props/arrow/arrow.glb"]
static var _thick_mode := ""
static func thick_mode() -> String:
	if _thick_mode == "": _thick_mode = OS.get_environment("IRIS_MIN_THICK_MODE") if OS.get_environment("IRIS_MIN_THICK_MODE") != "" else "blades"
	return _thick_mode
## does this model's pieces get the MIN_THICK floor, and along which axes
static func thick_axes_mode(glb: String) -> String:
	var m := thick_mode()
	if m == "blades": return "obb" if glb in THIN_GUARD else "off"
	return m
static func _min_thick(pv: PackedVector3Array, mode := "obb") -> PackedVector3Array:
	if mode == "off": return pv
	var axes: Array = [Vector3.RIGHT, Vector3.UP, Vector3.BACK] if mode == "aabb" else principal_axes(pv)
	var mid0 := Vector3.ZERO
	for q in pv: mid0 += q
	mid0 /= pv.size()
	for a in axes:
		var ax: Vector3 = a
		var lo := INF; var hi := -INF
		for q in pv:
			var t := (q - mid0).dot(ax); lo = minf(lo, t); hi = maxf(hi, t)
		var ext := hi - lo
		if ext >= MIN_THICK: continue
		var mid := (hi + lo) * 0.5
		var k := MIN_THICK / maxf(ext, 0.0005)
		for i in pv.size():
			var q := pv[i]
			var t := (q - mid0).dot(ax) - mid
			var nt: float = (MIN_THICK * 0.5 if i % 2 == 0 else -MIN_THICK * 0.5) if ext < 0.0005 else t * k
			pv[i] = q + ax * (nt - t)
	return pv

## orthonormal principal axes of a point set (Jacobi on the 3×3 covariance) — the thinnest direction of a slab-like piece
static func principal_axes(pv: PackedVector3Array) -> Array:
	var c := Vector3.ZERO
	for q in pv: c += q
	c /= pv.size()
	var m := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	for q in pv:
		var d := q - c
		for r in 3:
			for s in 3: m[r][s] += d[r] * d[s]
	var v := [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
	for _sweep in 24:
		var off: float = absf(m[0][1]) + absf(m[0][2]) + absf(m[1][2])
		if off < 1e-18: break
		for pq in [[0, 1], [0, 2], [1, 2]]:
			var P: int = pq[0]; var Q: int = pq[1]
			if absf(m[P][Q]) < 1e-20: continue
			var th: float = 0.5 * atan2(2.0 * m[P][Q], m[Q][Q] - m[P][P])
			var cs := cos(th); var sn := sin(th)
			for k in 3:   # m ← Jᵀ m J (rotate rows/cols P,Q)
				var mkp: float = m[k][P]; var mkq: float = m[k][Q]
				m[k][P] = cs * mkp - sn * mkq; m[k][Q] = sn * mkp + cs * mkq
			for k in 3:
				var mpk: float = m[P][k]; var mqk: float = m[Q][k]
				m[P][k] = cs * mpk - sn * mqk; m[Q][k] = sn * mpk + cs * mqk
			for k in 3:
				var vkp: float = v[k][P]; var vkq: float = v[k][Q]
				v[k][P] = cs * vkp - sn * vkq; v[k][Q] = sn * vkp + cs * vkq
	return [Vector3(v[0][0], v[1][0], v[2][0]).normalized(), Vector3(v[0][1], v[1][1], v[2][1]).normalized(), Vector3(v[0][2], v[1][2], v[2][2]).normalized()]

static func has_model_hulls(glb: String) -> bool:
	model_hulls(glb, "")
	return not (_hull_cache.get(glb, {}) as Dictionary).is_empty()

## n's transform in a's frame (parent walk — works before the scene is in the tree)
static func _rel(a: Node, n: Node) -> Transform3D:
	var t := Transform3D()
	while n != a and n != null:
		if n is Node3D: t = (n as Node3D).transform * t
		n = n.get_parent()
	return t
