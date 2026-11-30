extends "res://addons/godot-xr-tools/objects/pickable.gd"
## A real physics object (Jolt): grab with either hand (XR Tools; second hand = two-handed grab),
## throw, stack, knock over. Mass comes from VOLUME × material DENSITY (the BONELAB way), so a cup
## is light and a stone block is heavy — and heavy things feel heavy in the hand (collision hands
## carry held weight). Multiplayer ownership is handled by the Props autoload.

## (DK-96) no per-prop material tables: density, friction, bounce come ONLY from the material registry (Materials). A name it
## doesn't know is a bug (harness/materials.py M1) — it warns and behaves as stone.

var prop_id := ""
var material_name := "wood"         ## any id or alias in res://data/materials.json (193 real materials — Materials.gd)
var finish := "smooth"              ## polished | smooth | matte | rough | sandblasted | wet | oily | icy (friction, bounce, look)
const Materials = preload("res://scripts/materials.gd")
const _HullCheck = preload("res://scripts/hull_check.gd")   ## (hullfix-1113) never build a hull Jolt cannot

## the material's real numbers when the database knows it (Zeke 10-26: the engine + real material data do the work);
## the old 9-entry tables stay only as a fallback for names the database doesn't have
static func dens_of(m: String, dflt := 1000.0) -> float:
	if not Materials.has(m): push_warning("prop: material '%s' is not in the registry" % m); return dflt
	return Materials.density(m, dflt)
static func fric_of(m: String, fin := "smooth") -> float:
	return Materials.friction(m if Materials.has(m) else "stone", fin)
func _phys_mat() -> PhysicsMaterial:
	if not Materials.has(material_name): push_warning("prop %s: material '%s' is not in the registry — stone" % [prop_id, material_name])
	return Materials.physics_material(material_name if Materials.has(material_name) else "stone", finish).duplicate()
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
## (DK-96, Zeke 11-12: "the SIZE decides the WEIGHT") a mass that is NOT density × size must say WHY (hollow, a liquid inside, a
## published real-world mass of a hollow machine …) — harness/materials.py M4 fails an undeclared one. Same for a friction/bounce
## that is not the material's own (material_why): two things of the same material behave the same unless one says why not.
var mass_why := ""
var material_why := ""
var com_local := Vector3.INF             # finite: a custom centre of mass (a sword balances just in front of its guard)
var mass_model: Array = []               # (10-27) the REAL mass distribution of a composite thing, in my frame — rods
                                         # {"from", "to", "kg", "taper" (tip density share lost, 0..1), "w" (half-width)}
                                         # and points {"at", "kg", "w"}: sets mass, centre of mass AND inertia (a steel blade
                                         # far from the hand + an iron pommel), instead of uniform density over the hulls
var share := "any"                     ## (coopgrab-1103) may OTHER players' hands join a hold: any | coop_only | none (IRIS_COOP_GRAB)
var docked := false                      # seated in a SOCKET (socket.gd): frozen in place on every peer until someone grabs it
var vis_model := "":                     ## (10-26) a MODEL drawn in place of the primitive/part meshes (physics unchanged)
	set(v):
		vis_model = v
		if is_inside_tree() and v != "": _apply_vis.call_deferred()   # (set after it was added: still applies)
var vis_xform := Transform3D()            ## where that model sits in my frame
var vis_fit := false                      ## scale the model to my primitive's size (a cylinder: Ø = 2·size.x, height size.y)
var vis_tint := false                     ## paint the model my colour (+ my material's look)
## (g7a-1115, held-item PERF — research/bonelab_bullets_guns_2026-11-15.md §3.6/§3.7: SONIC-1 = 1 hull doesn't hitch; the 6B guns =
## 7–10 auto hulls each, the bow 44 + arrow 6, do) model_collider "boxes" = ONE oriented box per visible mesh piece (≥ 3 % of the
## biggest; BOX_SKIP never: the hidden cartridge, hammer, trigger) — BONELAB's 1911 is 4 boxes; "prims" = model_prims, authored
## capsules/boxes [{"cap": [from, to], "r": r} | {"box": size, "at": centre}] in my frame (B&S: bow 7 capsules, arrow 3).
const BOX_SKIP := ["Round", "Hammer", "Trigger", "MagEmpty"]
var model_prims: Array = []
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
	set_meta("rule_kg", vol * dens_of(material_name))          # (DK-96) density × its size (× its declared shell fraction)
	_hollow_inertia()
	_roll_r = size.x
	match shape_kind:
		"sphere": _air_area = PI * size.x * size.x; _air_cd = 0.47
		"cylinder": _air_area = (PI * size.x * size.x + 2.0 * size.x * size.y) * 0.5; _air_cd = 0.8
		_: _air_area = (size.x * size.y + size.y * size.z + size.x * size.z) / 3.0; _air_cd = 1.05
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; linear_damp = 0.0      # real air drag replaces the flat 10 %/s
	if shape_kind == "sphere": _roll_mu = Materials.roll_mu(material_name)      # (DK-96: the registry's "roll")
	elif shape_kind == "cylinder": _roll_mu = Materials.roll_cyl(material_name)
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
	picked_up.connect(func(_p): Props.on_picked_up(self))
	grabbed.connect(func(_p, by): Props.on_hand_grabbed(self, by))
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
	if Props.coop and Props.others_on(prop_id): return              # (coopgrab step 4) a shared lift: the server's sum says (_lift_note)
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
		PhysSafe.impulse_at(st, n * j, p - xf.origin, "prop.gd:_ropes")          # (Godot: offset from the body ORIGIN, global)

func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	if not _watched: _watched = true; Impacts.wake(self)
	if not ropes.is_empty() and not freeze: _ropes(st)
	if axis_damp != Vector3.ZERO and not freeze and st.angular_velocity.length() > 0.05:
		var bb := st.transform.basis.orthonormalized()
		var wl: Vector3 = bb.inverse() * st.angular_velocity
		var k := (Vector3.ONE - axis_damp * st.step).clamp(Vector3.ZERO, Vector3.ONE)
		st.angular_velocity = PhysSafe.vel(bb * (wl * k), "prop.gd:_integrate_forces")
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
	st.linear_velocity = PhysSafe.vel(v + v / spd * (new_spd - spd), "prop.gd:_air")
	if shape_kind == "sphere" and parts.is_empty():
		var w: Vector3 = st.angular_velocity
		if w.length() > 0.5:
			var w_perp: Vector3 = w - v * (w.dot(v) / (spd * spd))
			var S: float = size.x * w_perp.length() / spd
			var cl: float = 1.12 * S / (0.583 + 2.333 * S)
			PhysSafe.force(st, 0.5 * RHO_AIR * _air_area * cl * spd * spd * w_perp.cross(v).normalized(), "prop.gd:_air")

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
	st.linear_velocity = PhysSafe.vel(base + v * k, "prop.gd:_resist")
	st.angular_velocity = PhysSafe.vel(w_roll * k + w_spin, "prop.gd:_resist")

## PRECISE GRABS (10-27, Zeke+Vale spec §4 P2 "chess pieces have inaccurate collider/grab precision"): XR Tools picks, among
## everything within the hand's 12 cm grab sphere, the object whose ORIGIN is nearest — a chess piece's origin is its base,
## so a hand at a tall piece's head could take the short neighbour, and a hand 10 cm off the board took whatever piece was
## nearest. Now (1) the nearest SURFACE wins (my real colliders: box / sphere / cylinder / capsule exact, hulls by their box),
## and (2) a SMALL thing (under SMALL_M across) has to be within SMALL_GRAB_R of your hand to be taken at all — you close
## your fingers ON a chess piece, not near it. Bigger things keep XR Tools' reach.
const SMALL_M := 0.12
const SMALL_GRAB_R := 0.045
## (q7a-props-1115, list: 7A — Zeke VR test 11-15 #7: "the fan lever moved while my hand was 6–7 inches away") a HINGED body
## (jointed: levers, lids, doors, the dummy post) is taken only with the PALM within JOINT_GRAB_R of its collider surface.
## Why: the palm grab sphere is 12 cm (rig_xr PALM_GRAB_M) and a grab of a hinged thing makes it PHYSICAL (pick_up: phys_hold)
## — the hold drives the BODY to the hand, so a lever grabbed 12 cm off swung 12+ cm to meet the palm: it moved with the hand
## that far away. In BONELAB the grab is the other way round: the hand's 1–2 cm grip triggers are found by a 9 cm hover sphere,
## then the HAND travels onto the grip (a joint on the physics hand; bonelab_bullets_guns §11 + bonelab_hands_blunt §A.2), so an
## anchored lever never comes to you. A body that cannot come to the hand must be touched. 5 cm = a closing hand's fingers
## still wrap a 4 cm bar (an adult palm is 3 cm thick, fingers 9.5 cm: rig_xr PALM_BOX / hand_presser FINGER_M). Scales with
## the hand (grab_distance carries the tracking scale). Loose props keep the 12 cm reach (they DO come to the hand).
const JOINT_GRAB_R := 0.05
var _ext_cache := Vector3.ZERO
func can_pick_up(by: Node3D) -> bool:
	if not super.can_pick_up(by): return false
	# (u7a-ui-1115) a zone a SECOND hand may not take the prop by (the potion's cork: that hand pinches the cork instead)
	if is_picked_up() and has_meta("no_second_within") and by is Node3D:
		var z: Dictionary = get_meta("no_second_within")
		if (by as Node3D).global_position.distance_to(global_transform * (z.get("at", Vector3.ZERO) as Vector3)) <= float(z.get("r", 0.0)): return false
	var by_tip := false                                                            # (hands8c-1121) the FINGERS are on the grip, not the palm
	if grip_only and by is XRToolsFunctionPickup and not (second_free and is_picked_up()):   # (g7a-1115) GRAB ONLY AT A GRIP — the class
		var ga = by.get("_object_in_grab_area")
		if ga is Array and (ga as Array).has(self):
			var gi := grip_index_for(by)                                   # (hands8c-1121) palm OR fingers on a grip
			var nears := _near_grips(by.global_position)
			if gi >= 0 and not nears.has(gi) and marks_grip(grips[gi]): nears.append(gi)   # a fingertip-only grip still shows its (bright) marker — a FREE grab never does (guns8e4 G1)
			for mi_ in nears: _grip_marker(mi_, mi_ == gi, by.global_position)   # every near grip dim, the one taken bright
			if gi < 0: grip_refusals += 1; return false
			by_tip = _last_by_tip
	if is_picked_up() or not (by is XRToolsFunctionPickup): return true            # (second hands: XR Tools' rules)
	var area = by.get("_object_in_grab_area")
	if not (area is Array and (area as Array).has(self)): return true                # a RANGED grab (pointing from afar): unchanged
	var at: Vector3 = by.global_position
	var mine := float(_area_dists(by).get(self, grab_dist(at)))
	if _ext_cache == Vector3.ZERO: _ext_cache = _extent_sizes()
	# (gfgrab-1123, DK-GF-2) the grab sphere now reaches the fingertip (grab_sphere_r): past the old PALM sphere only a FINGER on me takes me;
	# and a small thing the palm isn't on is taken when a finger is ON it (was: refused — the finger only pushed it away)
	var gd = by.get("grab_distance")
	var far := gd != null and mine > float(gd)
	var small := _ext_cache.z < SMALL_M and mine > SMALL_GRAB_R
	if (far or small) and not by_tip:
		by_tip = finger_touches(by)                  # (a grip-only item: its grip already passed — palm or finger; the finger must be ON it)
		if not by_tip: return false   # (a grip the fingers are ON: the fingers closed on it)
	if jointed and mine > joint_grab_r(by): return false
	if area.size() > 1 and not by_tip:                                            # (guns9d) my FINGERS are on me: a neighbour nearer the palm doesn't veto it
		var dd := _area_dists(by)
		for o in dd:
			if o == self or not is_instance_valid(o) or o.get("enabled") == false or o.is_picked_up(): continue
			if float(dd[o]) < mine - 0.004: return false                          # someone's surface is clearly nearer the hand
	return true

## (q7a-props-1115) the palm-to-surface distance a hinged body is taken from, × this hand's scale (rig_xr: grab_distance =
## PALM_GRAB_M × the tracking scale)
static func joint_grab_r(by) -> float:
	var gd = by.get("grab_distance") if by != null else null
	return JOINT_GRAB_R * (float(gd) / 0.12 if gd != null and float(gd) > 0.0 else 1.0)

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
## (proxy8e-1123) a skinned gun/mag (hand_skin.gd): its fine, what-you-see colliders ride on the skin; the rigid body keeps coarse boxes
var hand_skin: Node3D = null
func grab_dist(p: Vector3) -> float:
	var best := INF
	var src: Node = hand_skin if hand_skin != null and is_instance_valid(hand_skin) else self   # (proxy8e) what a HAND meets
	var gt := global_transform                                       # (the skin's shapes are in MY frame; a parked skin isn't on me)
	for cs in src.get_children():
		if not (cs is CollisionShape3D) or cs.disabled or cs.shape == null: continue
		var l: Vector3 = (gt * (cs as CollisionShape3D).transform).affine_inverse() * p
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
	if mass_why == "": mass_why = "mass model: the real distribution of a composite thing (steel blade/head + wooden or wrapped grip)"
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
## (shovelgrip-1109) "fixed": true = NO reverse grip — "axis" always leaves by the THUMB side (grip −Z) and "edge" always
## faces the knuckles (grip +Y), whatever way it lay when you took it. A tool that only works one way round (the spleef
## spade: blade out along the stick, its dig face toward the knuckles) — the nearest-sign rule put the blade BACK at the
## holder's own thigh when it was taken handle-first (Zeke 11-09: "the blade by the knee").
static func axis_grip_basis(obj: Basis, axis_l: Vector3, fist_w: Vector3, edge_l := Vector3.ZERO, knuckle_w := Vector3.ZERO, fixed := false) -> Basis:
	var b := obj.orthonormalized()
	var a_now: Vector3 = (b * axis_l).normalized(); var f := fist_w.normalized()
	var target := f if (fixed or a_now.dot(f) >= 0.0) else -f
	if a_now.dot(target) < 0.99999:
		var ax := a_now.cross(target)
		b = (Basis(ax.normalized(), a_now.angle_to(target)) if ax.length() > 1e-6 else Basis(_perp(a_now), PI)) * b
	if edge_l != Vector3.ZERO and knuckle_w != Vector3.ZERO:          # roll about the handle: the edge to the knuckles
		var e_now: Vector3 = (b * edge_l).normalized()
		var k := (knuckle_w - target * knuckle_w.dot(target)).normalized()
		if e_now.dot(k) < 0.0 and not fixed: k = -k
		var e_p := (e_now - target * e_now.dot(target)).normalized()
		var roll := e_p.signed_angle_to(k, target)
		b = Basis(target, roll) * b
	return b

## (revgrip-1122) THE snap a grip with an "axis" applies, as one pure function of (my basis, the grip, the grabbing hand's GRIP pose basis)
## — _get_grab_point calls exactly this, so the headless guards (unit/revgrip_unit.gd) drive the production rule (headless has no tracked
## grip pose, so the live path only ran in xr/). A grip with no "edge" keeps the wrist's ROLL about its axis (a barrel/fore-end grip).
static func grip_snap_basis(obj: Basis, g: Dictionary, grip_b: Basis) -> Basis:
	var gb := grip_b.orthonormalized()
	return axis_grip_basis(obj, g.axis, -gb.z, g.get("edge", Vector3.ZERO), gb.y, bool(g.get("fixed", false)))

static func _perp(v: Vector3) -> Vector3:
	return v.cross(Vector3.UP).normalized() if absf(v.dot(Vector3.UP)) < 0.9 else v.cross(Vector3.RIGHT).normalized()

## ── PALM SEAT (7A, h7a-hands-1115; B&S HandPose gripLocalPosition — the handle lies IN the palm, research 7a §1.2/§1.7 item 3) ──
## A grip with "palm_off" (m: the handle's axis off the palm SURFACE, ≈ its radius + 3 mm — armory.melee_grips) is seated on the
## tracked PALM pose (rig palm_l/palm_r: origin ON the palm, fingers along −Z, the palm FACES +X on the left / −X on the right),
## PALM_SEAT_FWD toward the fingers (the haft crosses the palm at the finger roots, not the palm's centre) — instead of the
## controller's grip-pose centre, which sits inside the controller handle, ~3 cm off the palm [inf: runtime-dependent], so the drawn
## fingers (hold pose "handle", wrapped to a ~3.5 cm haft) closed IN FRONT of the haft = "the handle sits behind my fingers".
## → the world seat point, or null (no palm_off / no tracked palm ⇒ the grip-pose path, unchanged). A/B: IRIS_PALM_SEAT=0.
const PALM_SEAT_FWD := 0.02
static var palm_seat_on := OS.get_environment("IRIS_PALM_SEAT") != "0"
static func palm_seat(grabber: Node, g: Dictionary):
	if not palm_seat_on or not g.has("palm_off"): return null
	var n: Node = grabber; var ctl: XRController3D = null
	while n != null:
		if n is XRController3D and ctl == null: ctl = n
		if n is XROrigin3D: break
		n = n.get_parent()
	if n == null or ctl == null: return null
	var left := ctl.tracker == "left_hand"
	if n.has_method("palm_valid") and not n.palm_valid(0 if left else 1): return null
	var pp = n.get("palm_l" if left else "palm_r")
	if not (pp is Node3D) or not is_instance_valid(pp): return null
	return palm_seat_point((pp as Node3D).global_transform, left, float(g.palm_off))
## pure: the seat point for a palm pose
static func palm_seat_point(palm: Transform3D, left: bool, palm_off: float) -> Vector3:
	return palm * Vector3((1.0 if left else -1.0) * palm_off, 0.0, -PALM_SEAT_FWD)

## (dh-hold-1117) the grabber's pose with its XRToolsCollisionHand AT that hand's target (where the hand goes once nothing blocks
## it) — the grabber itself when it has no collision hand / no target (bots, desktop, tests). Rigid: pickup ∘ hand offset kept.
static func grabber_home(grabber: Node3D) -> Transform3D:
	var n: Node = grabber
	while n != null and not (n is XRToolsCollisionHand):
		if n is XROrigin3D: return grabber.global_transform
		n = n.get_parent()
	if n == null: return grabber.global_transform
	var t = n.get("_target")
	if not (t is Node3D) or not is_instance_valid(t) or not (t as Node3D).is_inside_tree(): return grabber.global_transform
	return (t as Node3D).global_transform * ((n as Node3D).global_transform.affine_inverse() * grabber.global_transform)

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

## ═══ GRAB ONLY AT THE GRIPS — the CLASS (g7a-1115, list 7A §2; was SONIC-1's own rule, sonic_gun.gd DK-49) ═══
## Zeke 11-15 on SONIC-1's snap: "that is what the other pistol should have had". BONELAB (research/bonelab_bullets_guns_2026-11-15.md
## §3.1): a gun's grab targets are tiny trigger spheres (1–2 cm) at authored grips — "grab the frame anywhere" does not exist for a gun,
## so you can't take it by the muzzle and fire it backwards. `grip_only` = a hand (a FunctionPickup closing in its grab sphere) takes me
## ONLY within a grip's reach, measured at the PALM (the pickup rides the palm since 10-30), and the grip it takes is the best SCORE:
## distance, × SMALL_HANDLE_W for a small handle (slide, charging knob, bolt, pump: "small": true or "slide": true) so the little handle
## beats the frame grip when the palm is on it (BONELAB scores distance × aim; a slide grip is a 1 cm sphere the frame grip can't shadow).
## Ranged grabs (pointing) and desktop/bot holds are not hand closes: unchanged.
## WHITE GRIP MARKER (Zeke 11-15: "the white thing that pops up" in BONELAB): while a hand is near one of my grips (≤ MARK_NEAR × its
## reach) a small white dot shows on it — every near grip dim, the one a close would take bright. One per grip, built on first need.
const SMALL_HANDLE_W := 0.6
const MARK_NEAR := 1.8
var grip_only := false
var second_free := false                     ## grip_only for the FIRST hand only: a second hand may hold anywhere (the bow's limbs)
var grip_refusals := 0                       ## (tests) hand closes on me away from every grip (not taken)
var marker_shows := 0                        ## (tests) frames a grip marker was shown
var marks_seen: Array = []                   ## (tests, guns8e4 G1) grip indices a marker was shown for (first 64)

## (w12-1116, list 7A) a grip two hands may share: a LINE handle ("axis" + "len" > 0 — a haft/hilt you hold anywhere along, B&S
## Handle.axisLength; h7a's AutoFront puts both hands on ONE such grip). A point grip (a pistol grip, a slide) stays one hand's.
static func shared_grip(g: Dictionary) -> bool: return g.has("axis") and float(g.get("len", 0.0)) > 0.0 and not bool(g.get("solo", false))   # (gripsB) "solo": one hand (BONELAB AK/UMP/pumps)

## where a hand at local point `l` would sit on grip g (a "len" handle: anywhere along it)
static func _grip_point_l(g: Dictionary, l: Vector3) -> Vector3:
	var at_l: Vector3 = g.get("at_now", g.at)               # (gfgrab-1123, DK-GF-5) a grip on a MOVING part: where the part is now (firearm.gd)
	if g.has("axis") and float(g.get("len", 0.0)) > 0.0:
		var ax_l: Vector3 = (g.axis as Vector3).normalized(); var hl: float = float(g.len) * 0.5
		at_l = at_l + ax_l * clampf((l - at_l).dot(ax_l), -hl, hl)
	return at_l

## ═══ (guns8d-1121, DK-8D-0 item 2) GRIP VOLUMES + FALLBACK GRIPS — BONELAB (spec bonelab_gun_system_2026-11-21.md §1): a gun's grab
## targets are trigger VOLUMES (spheres, capsules along long parts r 1–3 cm) covering its whole graspable surface, the stock/barrel ones at
## priority 2–3 (they win only when nothing better is near). Ours: a grip may carry "r" (its volume's radius round its point / "len"
## segment: distances are measured to the volume's SURFACE) and "fallback": true (considered only when no other grip is reachable —
## palm or fingers). Zeke 11-21: "fingertips only work on the pistol" — the long guns' surface lay > 3 cm from every grip POINT.
static func _grip_r(g: Dictionary) -> float: return float(g.get("r", 0.0))

## the grip (index into grips) a hand at world point `at` would take, -1 = none (in reach, best score); a fallback grip only when no other is
func grip_index_at(at: Vector3) -> int:
	var gi := _grip_index_at(at, false)
	return gi if gi >= 0 or not grip_only else _grip_index_at(at, true)

func _grip_index_at(at: Vector3, fb: bool, fist_w := Vector3.ZERO, rk := 1.0) -> int:
	var best := -1; var bs := INF
	var xf := global_transform if is_inside_tree() else transform
	var l := xf.affine_inverse() * at
	var fist_l := (xf.basis.inverse() * fist_w) if fist_w != Vector3.ZERO else Vector3.ZERO
	for i in grips.size():
		var g: Dictionary = grips[i]
		if bool(g.get("fallback", false)) != fb: continue
		if grip_only:                                                   # a grip another hand already holds isn't free; a support-only
			if g.get("second_only", false) and not is_picked_up(): continue   # grip (a pistol's cupping hand) only takes a SECOND hand
			var taken := false
			for h in _held_grip:
				if is_instance_valid(h) and _held_grip[h] == g and h.get("picked_up_object") == self: taken = true
			if taken and not shared_grip(g): continue                       # (w12) a LINE handle (len) takes both hands (B&S axisLength)
		var d := (xf * (_grip_point_l(g, l) if grip_only else (g.at as Vector3))).distance_to(at)   # (others: the old centre reach, unchanged)
		if grip_only: d = grip_d(g, l)                                  # (guns8d) to the grip VOLUME's surface / (gripsB) a seated line's real surface
		if d >= float(g.get("reach", GRIP_REACH)) * rk: continue          # (gfgrab-1123) × the hand's size (hand_k): a bigger hand reaches further
		if grip_only and not roll_accepts(g, l): continue                  # (gripsB B2) outside the grip's roll window
		var sc := grip_score(g, d, grip_dot(g, fist_l)) if grip_only else d * (SMALL_HANDLE_W if (g.get("small", false) or g.get("slide", false)) else 1.0)
		if sc < bs: bs = sc; best = i
	return best

## ═══ (gripsB-1123, DK-8E B2/B3 — Zeke 01:5x chose BONELAB's way: an AUTHORED grip + pose for every holdable part, the free grab only a
## last resort; study profiles/vr_temple/specs/bonelab_gun_hands_study_2026-11-23.md §4/§10) ═══ GRIP CHOICE IS A SCORE WITH ORIENTATION IN IT.
## BONELAB Hand.UpdateHovering (lower wins): priority × (1 + (1 − dot)²) × (1 + (d / ¼ arm)²) behind hard reach + roll gates. Ours scored
## distance only (× 0.6 for a small handle), so a charging knob 7 cm away beat the fore-end whenever the palm happened to be nearer it.
## ONE score for my own palm grab, the fingertip grab and the remote copy (grip_at_local) — one source of truth (8D lesson). Grip-only items
## (guns, mags, bow, arrows) only; other props keep the old distance rule.
##  · pri: a grip's "pri", else working grips 1.0, small handles/slides SMALL_PRI (wins exact ties, never across centimetres), fallback/free 3.0
##  · dot: the hand's FIST axis (grip pose −Z) vs the grip "axis": |dot| on a grip that takes either way round (axis_grip_basis' nearest
##    sign), signed on a "fixed" one; 1 when the hand isn't tracked (bots, desktop, the remote copy — they only know where the palm is)
##  · ROLL WINDOW (B2, BONELAB CylinderGrip rotationLimit + buffer / + pose twist): "roll": {"ref": the side of the line the palm sits on
##    (my frame), "acc": deg, "held": deg}. A palm further than ROLL_MIN_R off the line is accepted only within `acc` of `ref`; while held
##    the palm's side is clamped to ±`held`. No reversed-hand rule is added (Zeke 11-23: reversed fore-end grips are NOT a BONELAB thing).
## Guards: harness unit/gripsB_unit.gd.
const QUARTER_ARM := 0.15
const SMALL_PRI := 1.0                  ## (BONELAB: every working grip 1.0; 0.95 let a knob 3 cm away beat a palm dead on the MP5 fore-end, guns8e4 A2)
const ROLL_MIN_R := 0.012
static func grip_pri(g: Dictionary) -> float:
	if g.has("pri"): return float(g.pri)
	if is_free_grip(g) or bool(g.get("fallback", false)): return 3.0
	return SMALL_PRI if (g.get("small", false) or g.get("slide", false)) else 1.0
static func grip_score(g: Dictionary, d: float, dot := 1.0) -> float:
	var o := 1.0 - clampf(dot, 0.0, 1.0)
	return grip_pri(g) * (1.0 + o * o) * (1.0 + (d / QUARTER_ARM) * (d / QUARTER_ARM))
## the orientation term's dot for a hand whose fist axis is fist_l (my frame; ZERO = unknown ⇒ 1)
static func grip_dot(g: Dictionary, fist_l: Vector3) -> float:
	if fist_l == Vector3.ZERO or not g.has("axis") or (g.axis as Vector3) == Vector3.ZERO: return 1.0
	var dd := (g.axis as Vector3).normalized().dot(fist_l.normalized())
	return dd if bool(g.get("fixed", false)) else absf(dd)
## the grabbing hand's fist axis (world; the OpenXR grip pose −Z), ZERO when untracked
static func hand_fist_w(by: Node3D) -> Vector3:
	var gp: Node3D = grip_pose_of(by) if by != null else null
	return -(gp.global_basis.orthonormalized().z) if gp else Vector3.ZERO
## the palm's side of grip g's line for a palm at local point l (perpendicular to the axis), ZERO when on the line
static func _roll_side(g: Dictionary, l: Vector3) -> Vector3:
	var rad: Vector3 = l - _grip_point_l(g, l)
	if g.has("axis"):
		var ax: Vector3 = (g.axis as Vector3).normalized(); rad -= ax * rad.dot(ax)
	return rad
static func _roll_ref(g: Dictionary) -> Vector3:
	var ref: Vector3 = (g.roll as Dictionary).get("ref", Vector3.DOWN) if g.has("roll") else Vector3.DOWN
	if g.has("axis"):
		var ax: Vector3 = (g.axis as Vector3).normalized(); ref -= ax * ref.dot(ax)
	return ref.normalized()
## B2 accept gate: a palm at local l may take g (no "roll" = any side)
static func roll_accepts(g: Dictionary, l: Vector3) -> bool:
	if not g.has("roll"): return true
	var rad := _roll_side(g, l)
	if rad.length() < ROLL_MIN_R: return true
	return rad.angle_to(_roll_ref(g)) <= deg_to_rad(float((g.roll as Dictionary).get("acc", 180.0))) + 1e-4
## B2 held clamp: the palm side `side_l` (local, ⊥ axis) turned into ±held of ref about the axis
## (merge with revgrip-1122, Iris 02:5x: "a barrel grip's roll stays the WRIST's") a grip with no "edge" (every barrel/fore-end/pump grip
## since revgrip) is never turned by the held clamp — its window only gates WHICH side may grab; the palm seats where the wrist is.
static func roll_clamp(g: Dictionary, side_l: Vector3) -> Vector3:
	if not g.has("roll") or side_l.length() < 1e-6 or not g.has("edge"): return side_l
	var ax: Vector3 = (g.axis as Vector3).normalized() if g.has("axis") else Vector3.FORWARD
	var ref := _roll_ref(g); var held := deg_to_rad(float((g.roll as Dictionary).get("held", 180.0)))
	var phi := ref.signed_angle_to(side_l.normalized(), ax)
	return ref.rotated(ax, clampf(phi, -held, held)) * side_l.length()

## ═══ (gripsB-1123, DK-8E B1) A LINE GRIP SEATED ON THE SURFACE: "seat": "surface" on a line grip (axis + len, its "at" ON the part's
## centre line) puts the PALM on the part's collider surface + SEAT_GAP on whatever side of the line the palm is (clamped by the roll
## window) — BONELAB's fore-end = a cylinder on the bore axis with the hand at the pose radius. Ours had the fore-end as a POINT ~8 cm under
## the MP5's bore, run through the FIST centre (Zeke 11-22: the support hand hovered under the handguard). The radius is MEASURED from my
## colliders along the palm's direction (seat_dist_l), so a box handguard seats the palm on its bottom AND on its side.
const SEAT_GAP := 0.003
## from local point p along local dir: the distance to where the ray leaves my colliders (0 = p already outside). Boxes exact, other shapes
## by their bounding box (the fitted gun colliders are boxes).
func seat_dist_l(p: Vector3, dir: Vector3) -> float:
	var ivs := []
	for e in hand_shape_xfs():
		var c := e[0] as CollisionShape3D
		var inv := (e[1] as Transform3D).affine_inverse()
		var o: Vector3 = inv * p; var dv: Vector3 = inv.basis * dir
		var bb: AABB = AABB(-(c.shape as BoxShape3D).size * 0.5, (c.shape as BoxShape3D).size) if c.shape is BoxShape3D else c.shape.get_debug_mesh().get_aabb()
		var t0 := -INF; var t1 := INF; var ok := true
		for k in 3:
			if absf(dv[k]) < 1e-9:
				if o[k] < bb.position[k] or o[k] > bb.end[k]: ok = false; break
			else:
				var a := (bb.position[k] - o[k]) / dv[k]; var b := (bb.end[k] - o[k]) / dv[k]
				t0 = maxf(t0, minf(a, b)); t1 = minf(t1, maxf(a, b))
		if ok and t1 > maxf(t0, 0.0): ivs.append(Vector2(t0, t1))
	var t := 0.0; var grew := true
	while grew:
		grew = false
		for iv in ivs:
			if iv.x <= t + 1e-4 and iv.y > t + 1e-6: t = iv.y; grew = true
	return t
## a node's transform in MY frame (no tree needed)
## (proxy8e-1123) the colliders a HAND meets, each with its transform in MY frame: a skinned gun's skin leaves (hand_skin.gd — the skin is
## TOP-LEVEL, so its leaves' .transform IS my frame and its own pose may be parked elsewhere), else every enabled collider under me.
## Every hand-facing collider read goes through here (seat_dist_l, surface_point, pickup_surface.surface_dist). Guard: proxy8e_unit S10.
func hand_shape_xfs() -> Array:
	var out := []
	if hand_skin != null and is_instance_valid(hand_skin):
		for c in hand_skin.get_children():
			if c is CollisionShape3D and not (c as CollisionShape3D).disabled and (c as CollisionShape3D).shape != null: out.append([c, (c as CollisionShape3D).transform])
		return out
	for cs in find_children("*", "CollisionShape3D", true, false):
		if (cs as CollisionShape3D).disabled or (cs as CollisionShape3D).shape == null: continue
		out.append([cs, _local_xf(cs)])
	return out

func _local_xf(n: Node3D) -> Transform3D:
	var x := Transform3D.IDENTITY; var c: Node = n
	while c != null and c != self:
		if c is Node3D: x = (c as Node3D).transform * x
		c = c.get_parent()
	return x
## (gripsB B1, MEASURED 03:3x) seat on what the player SEES: the fitted box colliders hang BELOW the drawn handguard where one box spans an
## L-shape (scratch/gripsB/mesh_ray.txt: MP5 collider bottom 0.097 vs drawn 0.135–0.165 = the palm 4–7 cm under it — Zeke's hover; AK 2.5–4.5,
## Henry/GL ~2 cm; railgun stock 8.6). A seated grip's radius per side is read off the VISIBLE mesh once per gun type (rays from outside onto
## the triangles near the line: SEAT_ANG angles × SEAT_ZS spots), the held gun ignores its holding hand's collisions (_except_hand), so the
## palm may rest inside an overhanging box. No mesh hit ⇒ the colliders (seat_dist_l).
const SEAT_ANG := 24
const SEAT_ZS := 17
static var _seat_prof := {}                  ## "<type>#<grip>" -> PackedFloat32Array (SEAT_ZS × SEAT_ANG radii, -1 = no hit) — the per-frame REACH
static var _seat_tris := {}                  ## "<type>#<grip>" -> the drawn triangles near the line (my frame) — the exact SEAT at grab time
func _seat_key(g: Dictionary) -> String:
	var t = get("gun_id")
	return "%s#%s#%s" % [str(t) if t != null and str(t) != "" else str(get_instance_id()), str(g.at), str(g.get("len", 0.0))]
static func _seat_basis(g: Dictionary) -> Array:
	var ax: Vector3 = (g.axis as Vector3).normalized()
	var u: Vector3 = _roll_ref(g)
	if absf(u.dot(ax)) > 0.99 or u.length() < 0.5: u = _perp(ax)
	return [ax, u, ax.cross(u).normalized()]
func _seat_profile(g: Dictionary) -> PackedFloat32Array:
	var key := _seat_key(g)
	if _seat_prof.has(key): return _seat_prof[key]
	var B := _seat_basis(g); var ax: Vector3 = B[0]; var u: Vector3 = B[1]; var v: Vector3 = B[2]
	var hl: float = float(g.get("len", 0.0)) * 0.5; var at: Vector3 = g.at
	var me_inv := (global_transform if is_inside_tree() else transform).affine_inverse()
	var tris := []
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = (mi as MeshInstance3D).mesh
		if m == null or str(mi.name).begins_with("GripMark") or str(mi.name).begins_with("Round") or not (mi as MeshInstance3D).visible: continue
		var xf: Transform3D = (me_inv * (mi as Node3D).global_transform) if is_inside_tree() else _local_xf(mi)
		for si in m.get_surface_count():
			var arr: Array = m.surface_get_arrays(si); var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var idx = arr[Mesh.ARRAY_INDEX]
			var ix: bool = idx != null and (idx as PackedInt32Array).size() > 0
			var cnt: int = ((idx as PackedInt32Array).size() if ix else vv.size()) / 3
			for ti in cnt:
				var a: Vector3 = xf * vv[idx[ti * 3] if ix else ti * 3]; var b: Vector3 = xf * vv[idx[ti * 3 + 1] if ix else ti * 3 + 1]; var c: Vector3 = xf * vv[idx[ti * 3 + 2] if ix else ti * 3 + 2]
				var za := (a - at).dot(ax); var zb := (b - at).dot(ax); var zc := (c - at).dot(ax)
				if maxf(za, maxf(zb, zc)) < -hl - 0.01 or minf(za, minf(zb, zc)) > hl + 0.01: continue
				var ra := (a - at - ax * za).length(); var rb := (b - at - ax * zb).length(); var rc := (c - at - ax * zc).length()
				if minf(ra, minf(rb, rc)) > 0.2: continue
				tris.append([a, b, c])
	_seat_tris[key] = tris
	var out := PackedFloat32Array(); out.resize(SEAT_ZS * SEAT_ANG)
	for zi in SEAT_ZS:
		var on: Vector3 = at + ax * (lerpf(-hl, hl, float(zi) / float(SEAT_ZS - 1)) if SEAT_ZS > 1 else 0.0)
		for k in SEAT_ANG:
			var ang := TAU * float(k) / float(SEAT_ANG)
			var d: Vector3 = u * cos(ang) + v * sin(ang)
			var o: Vector3 = on + d * 0.3; var best := -1.0
			for t in tris:
				var h: Variant = Geometry3D.ray_intersects_triangle(o, -d, t[0], t[1], t[2])
				if h != null:
					var r: float = ((h as Vector3) - on).dot(d)
					if r > best: best = r
			out[zi * SEAT_ANG + k] = best
	_seat_prof[key] = out
	return out
## the EXACT seat radius (grab time): one ray from outside onto the drawn triangles near the line; no hit ⇒ the profile/colliders
func seat_r_exact(g: Dictionary, on: Vector3, dir: Vector3) -> float:
	if not g.has("axis") or float(g.get("len", 0.0)) <= 0.0: return seat_dist_l(on, dir)
	_seat_profile(g)
	var tris: Array = _seat_tris.get(_seat_key(g), [])
	var o: Vector3 = on + dir * 0.3; var best := -1.0
	for t in tris:
		var h: Variant = Geometry3D.ray_intersects_triangle(o, -dir, t[0], t[1], t[2])
		if h != null: best = maxf(best, ((h as Vector3) - on).dot(dir))
	return best if best >= 0.0 else seat_r(g, on, dir)
## the seat radius of seated grip g at line point `on` toward dir (⊥ axis, local): the drawn mesh's (sampled profile), else the colliders'
func seat_r(g: Dictionary, on: Vector3, dir: Vector3) -> float:
	if not g.has("axis") or float(g.get("len", 0.0)) <= 0.0: return seat_dist_l(on, dir)
	var prof := _seat_profile(g)
	var B := _seat_basis(g); var ax: Vector3 = B[0]
	var hl: float = float(g.len) * 0.5
	var zf := clampf(((on - (g.at as Vector3)).dot(ax) + hl) / maxf(2.0 * hl, 1e-6), 0.0, 1.0) * float(SEAT_ZS - 1)
	var z0 := clampi(int(floor(zf)), 0, SEAT_ZS - 1); var z1 := mini(z0 + 1, SEAT_ZS - 1); var wz: float = zf - float(z0)
	var ang: float = fposmod(atan2(dir.dot(B[2]), dir.dot(B[1])), TAU) / TAU * float(SEAT_ANG)
	var k0 := int(floor(ang)) % SEAT_ANG; var k1 := (k0 + 1) % SEAT_ANG; var w: float = ang - floor(ang)
	var rs := []                                            # the 4 (z, angle) samples round the point; a missing one (-1) drops out
	var ws := []
	for c in [[z0, k0, (1.0 - wz) * (1.0 - w)], [z0, k1, (1.0 - wz) * w], [z1, k0, wz * (1.0 - w)], [z1, k1, wz * w]]:
		var r: float = prof[int(c[0]) * SEAT_ANG + int(c[1])]
		if r >= 0.0: rs.append(r); ws.append(float(c[2]) + 1e-6)
	if rs.is_empty(): return seat_dist_l(on, dir)
	var sr := 0.0                                           # the LARGEST of the bracketing samples: ridges/rails/vents between samples never
	for r in rs: sr = maxf(sr, float(r))                    # swallow the palm (bilinear left it 2–7 mm inside the AR's vented handguard)
	return sr

## (gripsB) a palm at local l → its distance to grip g's SURFACE: a seated line ⇒ my real collider surface toward the palm (seat_dist_l),
## else the grip volume's "r" (guns8d). The same in all 3 pickers.
## A seated line's surface is measured RADIALLY (⊥ its axis) — a palm past the line's END is that far off axially too: a ray toward it ran
## inside the receiver for 20 cm and a hand 15–25 cm away "touched" the fore-end (hands8c F1–F3, guns8e4 A3 caught it).
func grip_d(g: Dictionary, l: Vector3) -> float:
	var on: Vector3 = _grip_point_l(g, l)
	var d := on.distance_to(l)
	if str(g.get("seat", "")) == "surface" and d > 1e-5 and g.has("axis"):
		var ax: Vector3 = (g.axis as Vector3).normalized(); var v: Vector3 = l - on
		var ax_over := absf(v.dot(ax)); var rad: Vector3 = v - ax * v.dot(ax)
		var rl := rad.length()
		var cap := _grip_r(g) * 1.5 if _grip_r(g) > 0.0 else INF          # reach is to a TUBE round the line: from above, the MP5's sights/receiver
		var dr := maxf(rl - minf(seat_r(g, on, rad / rl), cap), 0.0) if rl > 1e-5 else 0.0   # stack 12 cm over it (guns8d G4: grabbed from 14 cm)
		return sqrt(dr * dr + ax_over * ax_over * LINE_END_K * LINE_END_K)   # (colfit) PAST an end counts LINE_END_K× (BONELAB's capped line + reach gate)
	return maxf(d - _grip_r(g), 0.0)
## (colfit-1123, xr/rifle P2 red on gripsB: the AR/AK left hand ON the charging knob took the FORE-END line 7 cm behind its rear end —
## gripsB's line reach (8 cm) counted that overshoot like a radial gap, and B3's direction term then preferred the bore-aligned fore-end:
## 75/200 random fists ON the AR knob, 76/200 on the AK). BONELAB: a CylinderGrip's target is the closest point on its CAPPED line and the
## reach gate is to that point — a hand past the end is past the handguard. Guard: harness unit/colfit_unit.gd KN1.
const LINE_END_K := 2.0

## where the PALM goes (local) on seated line grip g for a palm at local point palm_l (its side of the line clamped by the roll window)
func seat_point_l(g: Dictionary, palm_l: Vector3) -> Vector3:
	var on: Vector3 = _grip_point_l(g, palm_l)
	var sd := roll_clamp(g, _roll_side(g, palm_l))
	if sd.length() < 1e-6: sd = _roll_ref(g)
	sd = sd.normalized()
	return on + sd * (seat_r_exact(g, on, sd) + SEAT_GAP)

## ═══ FINGERTIPS COUNT (hands8c-1121, Zeke 11-21: "on guns you must jam the palm onto the grip — if a fingertip reaches the grip
## point / circle you should be able to take and hold it") ═══ BONELAB (research/scratch_regrip_bonelab.md §2.1): the grip search is ONE
## sphere, r 9 cm, centred 0.8 r = 7.2 cm AHEAD of the palm along the fingers — the volume a hand grabs with is palm + FINGERS, reaching
## ~16 cm out, while a grip still has its own reach gate (slide/support ≤ 15 cm from the handle point). Ours measured ONLY the palm (each
## grip's 5–9 cm "reach" sphere round the palm), so a grip the fingers were already on (~9.5 cm out) was refused. Now, for a grip-only
## item (guns, mags, bow, arrows — the white-marker items), a grip the palm can't reach is taken when the FINGER SEGMENT (palm centre →
## open fingertip, hand_presser.FINGER_M × the hand scale, or the drawn finger's reach) passes within TIP_GRAB_R of it, the palm-reach
## grips always win first (nothing a palm grab took before changes), and only with a CLEAR line palm → grip (no world solid between:
## no grabbing through a wall/table). Nothing beyond the fingertip (+ TIP_GRAB_R) grabs. Bots/desktop (no tracked hand): palm only.
## A/B: IRIS_TIP_GRAB=0. Guard: harness unit/hands8c_unit.gd F1–F6.
const FINGER_TIP_M := 0.095              ## palm centre → open fingertip (hand_presser.FINGER_M; field-tuned 10-26)
const TOUCH_R := 0.02                    ## (fix9d1) a finger ON a collider: hand_presser.FINGER_R 1.6 cm + 4 mm (the HandSkin sits ~1.5 cm proud of the mesh)
const TIP_GRAB_R := 0.03                 ## the finger (r 1.6 cm) touching a grip point (BONELAB grip targets: 1–2 cm spheres)
static var tip_grab_on := OS.get_environment("IRIS_TIP_GRAB") != "0"
var _last_by_tip := false                ## the last grip_index_for found the grip by the fingers
var tip_grabs := 0                       ## (tests) grabs whose grip the fingers took (the palm out of reach)

## [palm, fingertip] (world) of a hand that grabs with its fingers — a rig FunctionPickup riding the tracked palm (fingers along −Z), or
## [] (bots / desktop / anything else: palm only)
static func finger_segment(by: Node3D) -> Array:
	if not tip_grab_on or by == null or not (by is XRToolsFunctionPickup) or not by.is_inside_tree(): return []
	var n: Node = by; var rig_ok := false
	while n != null:
		if n is XROrigin3D: rig_ok = true; break
		n = n.get_parent()
	if not rig_ok: return []
	var gd = by.get("grab_distance")
	var sc: float = float(gd) / 0.12 if gd != null and float(gd) > 0.0 else 1.0
	var reach: float = FINGER_TIP_M * sc
	var fb = by.get_parent().get_node_or_null("FingerBox") if by.get_parent() else null
	if fb != null and fb.get("reach") != null and float(fb.reach) > 0.0:
		reach = clampf(float(fb.reach), 0.07 * sc, FingerBox.REACH_MAX * sc)   # the drawn finger — (gfgrab-1123) the WHOLE finger: was ≤ the 12 cm grab
		# sphere, while the finger SLAB that pushes props runs to the drawn tip (big-handed avatars 16–21 cm) ⇒ "fingers push it but can't grab it"
	var xf: Transform3D = by.global_transform.orthonormalized()
	return [xf.origin, xf.origin + (-xf.basis.z) * reach]

## ═══ FINGERS GRAB WHAT THEY TOUCH (gfgrab-1123, DK-GF-2 — Zeke VR 11-23 22:46: "how can my FINGERS affect the object (push it) when I
## CAN'T GRAB it?"; shells, 40 mm rounds, the speed loader, crossbow bolts off the floor) ═══ spec bonelab_gun_system_2026-11-21.md §1: BONELAB's
## grab search is ONE sphere (r 9 cm, 7.2 cm ahead of the palm) — the fingers are inside the grab volume by construction; "there is no separate
## palm-vs-fingertip rule". Ours had three gaps, each measured (harness unit/gfgrab_unit.gd): (1) the grab segment stopped at the 12 cm grab
## sphere while the finger SLAB (finger_box.gd) runs to the drawn tip; (2) XR Tools only offers objects inside that 12 cm sphere (rig_xr now
## grows the sphere to the finger: grab_sphere_r); (3) a non-grip item (any loose prop) only ever counted the PALM (SMALL_GRAB_R 4.5 cm from
## the palm for a small one). Now a finger within tip_r of an item's real collider surface, with a clear line from the palm, counts as a
## grab of it — for every prop; nothing the palm took before changes (the palm rules run first). A/B: IRIS_TIP_GRAB=0.
## the finger's grab radius on this hand: TIP_GRAB_R × the hand's size — the larger of its tracking scale (grab_distance ÷ 12 cm) and its
## DRAWN finger vs a human 9.5 cm (a big-handed avatar's fingers are bigger: Zeke 22:14 "my hand is too big for the model")
static func hand_k(by) -> float:
	if by == null: return 1.0
	var gd = by.get("grab_distance")
	var k: float = float(gd) / 0.12 if gd != null and float(gd) > 0.0 else 1.0
	var p = by.get_parent() if by is Node else null
	var fb = (p as Node).get_node_or_null("FingerBox") if p is Node else null
	if fb != null and fb.get("reach") != null and float(fb.reach) > 0.0: k = maxf(k, float(fb.reach) / FINGER_TIP_M)
	return clampf(k, 1.0, 2.5)
## the finger's SIDEWAYS grab radius: × the tracking scale, and only × √ of the drawn-finger ratio (a long drawn finger reaches further — the
## segment runs its whole length — but isn't proportionally WIDER: × the full ratio took a shell 6 cm beside the finger, xr/fingergrab F4)
static func tip_r(by) -> float:
	return TIP_GRAB_R * zone_k(by)
## grab-ZONE scale (finger radius + palm grip reach): the tracking scale, or √ of the drawn-hand ratio — a 2.2× drawn hand got 15 cm palm
## zones at the full ratio (xr/fingergrab F4)
## ═══ (fix9a-1124) A STAND-IN HAND IS A REAL-SIZED HAND ═══ zone_k / hand_k / tip_r / joint_grab_r read a hand's TRACKING SCALE as
## grab_distance ÷ REAL_HAND_GRAB_M (rig_xr sets PALM_GRAB_M × scale). XR Tools' FunctionPickup defaults to 0.3 m ⇒ every test / probe
## stand-in pickup (rig_iris holdtest / pickprobe / two-hand lift, chess pick_probe) was read as a ×2.5 GIANT once gfgrab-1123 scaled
## the palm grip zones by it: armory AR8's second hand took the cannon from 2.5× its real reach (hold gap 0.107 m, int9a-1123).
## EVERY stand-in pickup comes from here. Guard: harness unit/gfgrab_unit.gd G3 (size + a lint: no other function_pickup.tscn instance).
const REAL_HAND_GRAB_M := 0.12        ## = rig_xr.PALM_GRAB_M (a ×1 hand's palm grab sphere) — G3 checks they agree
static func stand_in_pickup() -> Node3D:
	var pk = load("res://addons/godot-xr-tools/functions/function_pickup.tscn").instantiate()
	pk.ranged_enable = false
	pk.grab_distance = REAL_HAND_GRAB_M
	return pk
static func zone_k(by) -> float:
	var gd = by.get("grab_distance") if by != null else null
	var ts: float = float(gd) / 0.12 if gd != null and float(gd) > 0.0 else 1.0
	return maxf(maxf(ts, 1.0), sqrt(hand_k(by)))
## the radius XR Tools' grab sphere must have so every object a finger touches is OFFERED (rig_xr sets it each tick): palm sphere ∪ finger + tip_r
static func grab_sphere_r(by: Node3D) -> float:
	var gd = by.get("grab_distance")
	var r: float = float(gd) if gd != null else 0.12
	var seg := finger_segment(by)
	if not seg.is_empty(): r = maxf(r, (seg[0] as Vector3).distance_to(seg[1]) + tip_r(by))
	return r
## does a finger of `by` touch my real collider surface (≤ tip_r) with a clear line from the palm? (9 samples palm → tip, the back third skipped:
## that's the palm's own job)
var last_touch_d := INF                  ## (tests) the nearest finger sample's surface distance at the last finger_touches
func finger_touches(by: Node3D, r := -1.0) -> bool:
	last_touch_d = INF
	var seg := finger_segment(by)
	if seg.is_empty(): return false
	if r < 0.0: r = tip_r(by)
	var a: Vector3 = seg[0]; var b: Vector3 = seg[1]
	for k in 9:
		var p: Vector3 = a.lerp(b, 0.33 + 0.67 * float(k) / 8.0)
		var d := grab_dist(p)
		if d < last_touch_d: last_touch_d = d
		var sp = surface_point(p)                                    # (fix9d1) clear to the GUN, not just to the finger (guns8d G5: a wall
		if d <= r and _line_clear(a, sp if sp is Vector3 else p): return true   # between finger and gun passed: 81c99db9 made this the grab)
	return false

## the grip a hand would take: grip_index_at(palm), else (grip-only items) the nearest grip the FINGERS reach with a clear line to it
func grip_index_for(by: Node3D, count := false) -> int:
	var at: Vector3 = by.global_position
	_last_by_tip = false
	if not grip_only: return grip_index_at(at)
	var seg := finger_segment(by)
	var fist_w := hand_fist_w(by)                                # (gripsB B3) the hand's orientation enters the score (ZERO = untracked)
	for fb in [false, true]:                                     # (guns8d) the authored grips (palm, then fingers) before any fallback volume
		var gi := _grip_index_at(at, fb, fist_w, zone_k(by) if not seg.is_empty() else 1.0)   # (gfgrab-1123, DK-GF-6: "grab zones scale with the hand")
		if gi >= 0 and not _line_clear(at, global_transform * _grip_point_l(grips[gi], global_transform.affine_inverse() * at)): gi = -1   # (guns8d) never through a wall (a support grip's 14 cm palm reach went through one)
		var gp_i := gi
		if seg.is_empty():
			if gi >= 0: return gi
			continue
		gi = _grip_index_tip(seg[0], seg[1], tip_r(by), fb, fist_w)
		if gi >= 0 and not _line_clear(seg[0], global_transform * _grip_point_l(grips[gi], global_transform.affine_inverse() * seg[0])): gi = -1
		# (gripsB B3) palm vs fingers = BONELAB's ONE candidate list: the better PRIORITY wins (the fingers on the pistol grip beat a palm
		# resting on the pri-2 stock); equal priority ⇒ the palm, as before (hands8c: nothing a palm grab took changes)
		if gp_i >= 0 and (gi < 0 or grip_pri(grips[gp_i]) <= grip_pri(grips[gi])): return gp_i
		if gi >= 0:
			if count: tip_grabs += 1
			_last_by_tip = true
			return gi
	# (guns9d-1127, Zeke VR 11-27 "fingertip grab only fixed on some guns") the mesh-sampled cover capsules leave holes (5–28 % of a racked
	# gun's room side: M16, railgun, cannon, GL worst) — a finger ON my real collider takes my best FREE grip (BONELAB: one grab sphere,
	# the fingers are in it). Free grips only (no pose snap from afar); items without them unchanged. Guard: harness unit/guns9d_unit.gd T1.
	if not seg.is_empty() and finger_touches(by, TOUCH_R * zone_k(by)):   # (fix9d1) ON the collider = the finger's own radius, not a grip point's 3 cm (guns8d G4)
		var gf := _grip_index_tip(seg[0], seg[1], INF, true, fist_w)
		# (xbow9hf-1128, 9HF-27, Zeke VR 11-28 "grabbing the BACK of the crossbow's stock does nothing — it took the knife") the CLASS: only
		# guns had free cover grips; the crossbow, bow, SONIC-1, laser and melee had none ⇒ a finger ON them took nothing. Any grip-only
		# item: the hand takes what its fingers are ON (BONELAB GenericGrip — the palm lands on my surface there). Guard: guns9d_unit T1.
		if gf < 0 or not is_free_grip(grips[gf]): gf = _touch_grip()
		if count: tip_grabs += 1
		_last_by_tip = true
		return gf
	return -1

## the generic FREE grip (reach 0: never taken by a palm's distance, only by a finger ON my collider above) — added once, on first touch
const TOUCH_GRIP := {"at": Vector3.ZERO, "reach": 0.0, "curl": Vector2(0.85, 0.8), "pose": "open", "fallback": true, "free": true, "touch": true}
func _touch_grip() -> int:
	for i in grips.size(): if grips[i].get("touch", false): return i
	grips.append(TOUCH_GRIP.duplicate()); return grips.size() - 1

## pure-ish: the grip (index) whose point lies within r of the finger segment a→b (world), best = nearest (small handles × SMALL_HANDLE_W),
## same free/second-only rules as grip_index_at; -1 = none
func grip_index_tip(a: Vector3, b: Vector3, r: float) -> int:
	var gi := _grip_index_tip(a, b, r, false)
	return gi if gi >= 0 else _grip_index_tip(a, b, r, true)

func _grip_index_tip(a: Vector3, b: Vector3, r: float, fb: bool, fist_w := Vector3.ZERO) -> int:
	var best := -1; var bs := INF
	var xf := global_transform if is_inside_tree() else transform
	var fist_l := (xf.basis.inverse() * fist_w) if fist_w != Vector3.ZERO else Vector3.ZERO
	for i in grips.size():
		var g: Dictionary = grips[i]
		if bool(g.get("fallback", false)) != fb: continue
		if g.get("second_only", false) and not is_picked_up(): continue
		var taken := false
		for h in _held_grip:
			if is_instance_valid(h) and _held_grip[h] == g and h.get("picked_up_object") == self: taken = true
		if taken and not shared_grip(g): continue
		var p: Vector3 = xf * _grip_point_l(g, xf.affine_inverse() * ((a + b) * 0.5))
		var ab := b - a; var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		if float(g.get("len", 0.0)) > 0.0:                         # (guns8d) a LINE grip: its point nearest the finger SEGMENT (2 passes)
			p = xf * _grip_point_l(g, xf.affine_inverse() * (a + ab * t))
			t = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
			p = xf * _grip_point_l(g, xf.affine_inverse() * (a + ab * t))
		var d := maxf(p.distance_to(a + ab * t) - (0.0 if g.get("slide", false) else _grip_r(g)), 0.0) if str(g.get("seat", "")) != "surface" else grip_d(g, xf.affine_inverse() * (a + ab * t))
		if d >= r: continue
		if not roll_accepts(g, xf.affine_inverse() * a): continue        # (gripsB B2) the PALM's side of the line
		var sc := grip_score(g, d, grip_dot(g, fist_l))
		if sc < bs: bs = sc; best = i
	return best

## no world solid (WORLD layer: walls, floors, tables) between the palm and a grip point — the fingers can't reach through it
func _line_clear(a: Vector3, b: Vector3) -> bool:
	if not is_inside_tree(): return true
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD, [get_rid()])
	q.hit_from_inside = false
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## every grip whose marker should show for a hand at `at` (≤ MARK_NEAR × its reach; a second-hand-only grip once I'm held)
func _near_grips(at: Vector3) -> Array:
	var out := []
	var l := global_transform.affine_inverse() * at
	for i in grips.size():
		var g: Dictionary = grips[i]
		if g.get("second_only", false) and not is_picked_up(): continue
		if not marks_grip(g): continue                             # (guns8d/guns8e4 G1) only a hold with its OWN pose draws a dot
		if (global_transform * _grip_point_l(g, l)).distance_to(at) < float(g.get("reach", GRIP_REACH)) * MARK_NEAR: out.append(i)
	return out

## ═══ (guns8e4-1122, DK-8E G1 — Zeke VR 11-22 22:56/23:04: "white balls ONLY mark spots with a DEDICATED HAND POSE … everywhere else
## = free grab with NO white ball"; the service pistol showed "so many circles I don't know what I'll grab") ═══ Root cause: 8D's cover
## volumes (fallback, mesh-derived, dozens per gun) drew no dots by NEAR-ness, but the grip a hand would TAKE always lit its dot
## (can_pick_up: `nears.append(gi)`), so a fingertip sliding over a gun lit a bright ball wherever it touched — on every gun, worst on
## the small pistol (every spot of it in a fingertip's reach). The rule (one place): a grip draws a marker iff it is an AUTHORED hold
## with a pose — never a fallback/cover/free grip. Guard: harness unit/guns8e4_unit.gd W1–W3 (every gun: markers ≤ authored pose holds;
## a fingertip anywhere on a gun lights nothing that isn't one).
## ═══ (guns8e4-1122, DK-8E G2 — Zeke VR 11-22 22:54/22:55: "grab the gun ANYWHERE … the hand grips the gun's actual surface wherever it
## touches", BONELAB-style; the white-ball holds stay for the dedicated poses) ═══ BONELAB (research/grab_snap_and_bow_2026-11-13.md §A.1,
## SLZ.Marrow GenericGrip): a "grab it anywhere" grip has NO authored target — the hand takes the closest point of the item's collider from
## the palm, raycasts along the palm onto the surface, and the grip point is where the palm LANDS; the item keeps the angle it had to the
## hand (no snap into a pose — the open-hand radius-1.0 pose conforms). Ours: a FREE grip (8D's mesh-derived cover volumes, "free": true)
## still decides WHETHER a fingertip/palm may grab there (the volumes + the line check), but the hold is generic: the palm goes onto my
## nearest collider surface (surface_point), the wrist angle is kept, and no fist/axis snap runs (that snap — a cover capsule was posed as a
## "rifle_fore" fore-end along the bore — rotated the gun into the fist wherever you touched it). Guard: harness unit/guns8e4_unit.gd F1–F3.
const FREE_PALM_OFF := 0.004             ## the palm surface rests 4 mm off the item's surface (no start-of-hold overlap kick)
var free_grabs := 0                      ## (tests) grabs that took a free grip
## −1 the left hand, +1 the right, 0 not a tracked controller hand (revgrip-1122's test hook needs it; it came with guns8e5's parked
## palm-flat, which stays OFF this branch — only this helper is restored)
static func hand_side(grabber: Node) -> int:
	var n: Node = grabber
	while n != null:
		if n is XRController3D:
			var tr := str((n as XRController3D).tracker)
			return -1 if tr == "left_hand" else (1 if tr == "right_hand" else 0)
		if n is XROrigin3D: return 0
		n = n.get_parent()
	return 0
static func is_free_grip(g: Dictionary) -> bool:
	return bool(g.get("free", false)) or bool(g.get("cover", false))

## the nearest point (world) on my enabled colliders' SURFACE to world point p (boxes/spheres/capsules/cylinders exact; other shapes by their
## box) — null when I have no collider
func surface_point(p: Vector3):
	var best = null; var bd := INF
	for e in hand_shape_xfs():                                            # (proxy8e) what a hand meets, in my frame
		var c := e[0] as CollisionShape3D
		var xf: Transform3D = global_transform * (e[1] as Transform3D)
		var l: Vector3 = xf.affine_inverse() * p
		var sh: Shape3D = c.shape; var q: Vector3
		if sh is SphereShape3D:
			q = l.normalized() * (sh as SphereShape3D).radius if l.length() > 1e-6 else Vector3(0, (sh as SphereShape3D).radius, 0)
		elif sh is CapsuleShape3D:
			var cp := sh as CapsuleShape3D; var hl: float = maxf(cp.height * 0.5 - cp.radius, 0.0)
			var a := Vector3(0, clampf(l.y, -hl, hl), 0); var d := l - a
			q = a + (d.normalized() if d.length() > 1e-6 else Vector3.RIGHT) * cp.radius
		elif sh is CylinderShape3D:
			var cy := sh as CylinderShape3D; var hh: float = cy.height * 0.5
			var r2 := Vector2(l.x, l.z); var rl := r2.length()
			if rl < cy.radius and absf(l.y) < hh:                          # inside: out through the side or a cap, whichever is nearer
				if cy.radius - rl < hh - absf(l.y): q = Vector3(l.x, l.y, l.z) if rl < 1e-6 else Vector3(r2.x / rl * cy.radius, l.y, r2.y / rl * cy.radius)
				else: q = Vector3(l.x, hh if l.y >= 0.0 else -hh, l.z)
			else:
				var rc := r2.limit_length(cy.radius); q = Vector3(rc.x, clampf(l.y, -hh, hh), rc.y)
		else:
			var bb: AABB = AABB(-(sh as BoxShape3D).size * 0.5, (sh as BoxShape3D).size) if sh is BoxShape3D else sh.get_debug_mesh().get_aabb()
			q = Vector3(clampf(l.x, bb.position.x, bb.end.x), clampf(l.y, bb.position.y, bb.end.y), clampf(l.z, bb.position.z, bb.end.z))
			if bb.has_point(l):                                         # inside: out through the nearest face
				var dn := [l.x - bb.position.x, bb.end.x - l.x, l.y - bb.position.y, bb.end.y - l.y, l.z - bb.position.z, bb.end.z - l.z]
				var k := 0
				for i in 6: if float(dn[i]) < float(dn[k]): k = i
				match k:
					0: q.x = bb.position.x
					1: q.x = bb.end.x
					2: q.y = bb.position.y
					3: q.y = bb.end.y
					4: q.z = bb.position.z
					5: q.z = bb.end.z
		var w: Vector3 = xf * q
		var d2 := w.distance_squared_to(p)
		if d2 < bd: bd = d2; best = w
	return best

static func marks_grip(g: Dictionary) -> bool:
	return not bool(g.get("fallback", false)) and not bool(g.get("free", false)) and not bool(g.get("cover", false))

var _marks := {}                             ## grip index -> its marker (MeshInstance3D, grip_marker.gd)
func _grip_marker(i: int, takes: bool, hand: Vector3) -> void:
	if i < 0 or i >= grips.size(): return
	if not marks_grip(grips[i]): return                                # (guns8e4 G1) the class rule, whoever calls
	marker_shows += 1
	if marks_seen.size() < 64: marks_seen.append(i)
	if DisplayServer.get_name() == "headless": return
	var m = _marks.get(i)
	if m == null or not is_instance_valid(m):
		m = MeshInstance3D.new(); m.set_script(load("res://scripts/grip_marker.gd")); m.name = "GripMark_%d" % i; add_child(m); _marks[i] = m
	m.position = _grip_point_l(grips[i], global_transform.affine_inverse() * hand)
	m.show_for(takes)

func _get_grab_point(grabber: Node3D, current: XRToolsGrabPoint) -> XRToolsGrabPoint:
	var base := super._get_grab_point(grabber, current)
	if base != null or grips.is_empty() or grabber == null: return base
	var bi := grip_index_for(grabber, true)              # (hands8c-1121) the palm, or for a grip-only item the fingers too
	if bi < 0: return null
	var best = grips[bi]
	if best.has("orients"): best = _pick_orient(best, grabber)
	var pt = _dyn_points.get(grabber)
	if pt == null or not is_instance_valid(pt):
		pt = XRToolsGrabPoint.new(); pt.name = "Grip_%d" % _dyn_points.size(); add_child(pt); _dyn_points[grabber] = pt
	# (dh-hold-1117) the grabber where it WILL be: its collision hand at its target (the palm). A hand closing on a handle it was
	# pushing into is BLOCKED by it until the hold's exception lands — the pickup rode ~3 cm off the palm and the grab baked that
	# offset in, so the handle settled 1.8–3 cm off the palm seat (xr/dual_hold7a D4, MEASURED: pickup→seat 12.6 mm at the grab vs
	# the designed 26.6, seat miss 30 mm; unblocked grabs 0) = "the handle sits behind my fingers". Unblocked = unchanged.
	var gx: Transform3D = grabber_home(grabber)
	var rel := global_transform.affine_inverse() * gx
	var free := is_free_grip(best)                          # (guns8e4 G2) a FREE grab: held where the hand touches, no pose snap
	var gp: Node3D = grip_pose_of(grabber) if best.has("axis") and not free and not best.has("hold_out") else null
	var seat = palm_seat(grabber, best) if gp else null     # (7A) a melee grip: the handle lies IN THE PALM (PALM SEAT below)
	var at_l: Vector3 = best.get("at_now", best.at)         # (gfgrab-1123) a grip riding its moving part
	if best.has("axis") and float(best.get("len", 0.0)) > 0.0:           # anywhere along the handle
		var ax_l: Vector3 = (best.axis as Vector3).normalized(); var hl: float = float(best.len) * 0.5
		# (7A) WHERE along it: where my palm is (seat), not the grabber — it rides ahead of the fist, ~along the handle, so the
		# dagger's hilt was taken several cm toward the blade ("sits in the thumb"); unchanged for grips without palm_off
		var along: Vector3 = (global_transform.affine_inverse() * (seat as Vector3)) if seat is Vector3 else rel.origin
		at_l = at_l + ax_l * clampf((along - at_l).dot(ax_l), -hl, hl)
	if free:                                                # (guns8e4 G2) BONELAB GenericGrip: the palm lands on MY REAL SURFACE under it
		var sp = surface_point(gx.origin)
		if sp is Vector3:
			var nrm: Vector3 = gx.origin - (sp as Vector3)
			at_l = global_transform.affine_inverse() * ((sp as Vector3) + (nrm.normalized() * FREE_PALM_OFF if nrm.length() > 1e-4 else Vector3.ZERO))
		pt.transform = Transform3D(rel.basis, at_l)
		_held_grip[grabber] = best; free_grabs += 1
		return pt
	var seated := str(best.get("seat", "")) == "surface"    # (gripsB B1) a LINE grip seated on the part's real surface
	if seated and not gp:                                   # bots/desktop/untracked: the palm (the pickup rides it) onto the surface
		at_l = seat_point_l(best, rel.origin)
	elif _grip_r(best) > 0.0:                               # (guns8d) a grip VOLUME: the hand sits on its SURFACE (toward the hand), not its core
		var rad: Vector3 = rel.origin - at_l
		if best.has("axis"): rad -= (best.axis as Vector3).normalized() * rad.dot((best.axis as Vector3).normalized())
		if rad.length() > 1e-4: at_l += rad.normalized() * minf(_grip_r(best), rad.length())
	pt.transform = Transform3D(rel.basis, at_l)             # slide onto the grip, keep the wrist angle
	if best.has("hold_out"):                                # (gfgrab-1123) a SMALL item is held OUT IN THE FINGERS, visible — not in the palm
		var hrel := Transform3D(par_basis(best, rel.basis), rel.origin) if bool(best.get("par", false)) else rel   # (gfpolish-1124) ALONG the fingers
		pt.transform = Transform3D(hrel.basis, hold_out_origin_l(best, hrel, hand_side(grabber), hand_k(grabber)))
		_held_grip[grabber] = best
		return pt
	if gp:                                                  # the handle goes IN the fist (see HANDLE GRIPS)
		var gb: Basis = gp.global_basis.orthonormalized()
		var want := grip_snap_basis(global_basis, best, gb)
		var sd := hand_side(grabber)                                  # (tests, revgrip-1122) the DRAWN palm normal in my frame, per hand
		if sd != 0: last_snap["L" if sd < 0 else "R"] = {"palm": (want.inverse() * gb) * (Vector3.RIGHT if sd < 0 else Vector3.LEFT), "real": global_basis.orthonormalized().inverse() * gb * (Vector3.RIGHT if sd < 0 else Vector3.LEFT), "pose": str(best.get("pose", ""))}
		# …and the handle runs through the FIST (the grip pose's origin), not the grabber (it rides the aim pose, ahead of it)
		# (7A) — or, for a grip with palm_off, through the PALM SEAT
		var thru: Vector3 = seat if seat is Vector3 else gp.global_position
		if seated:                                          # (gripsB B1/B2) the line lies the part's radius off the PALM, on the palm's side
			var pn := palm_frame(grabber, gb)                   # [palm point, palm normal (toward the part)] world
			var ax_l: Vector3 = (best.axis as Vector3).normalized()
			var side_l: Vector3 = want.inverse() * (-(pn[1] as Vector3)); side_l -= ax_l * side_l.dot(ax_l)
			if best.has("roll") and side_l.length() > 1e-4:     # B2 held clamp: turn the gun about its line so the palm stays in ±held
				var cl := roll_clamp(best, side_l)
				var beta := side_l.signed_angle_to(cl, ax_l)
				want = Basis((want * ax_l).normalized(), -beta) * want
				side_l = cl
			var sdir: Vector3 = side_l.normalized() if side_l.length() > 1e-4 else _roll_ref(best)
			var on_l: Vector3 = _grip_point_l(best, at_l)
			thru = (pn[0] as Vector3) + (pn[1] as Vector3) * (seat_r_exact(best, on_l, sdir) + SEAT_GAP)
		pt.transform = Transform3D(want.inverse() * gx.basis.orthonormalized(), at_l + want.inverse() * (gx.origin - thru))
	_held_grip[grabber] = best
	return pt

## ═══ SMALL ITEMS HELD IN THE FINGERS (gfgrab-1123, DK-GF-2/9 — Zeke VR 11-23 21:41: "once held the shell sits INSIDE the palm so I can't
## see it") ═══ spec bonelab_gun_hands_study_2026-11-23.md §1 row "Loose shotgun shell": a CylinderGrip along the round, pose GlockSlidePar
## (fingers ALONG the item, handle offset 7.2 cm out along the fingers), ignoreFlipOnZ (no 180° flip — the round keeps the way it lay).
## Ours: a grip with "hold_out": [along the fingers, out of the palm] (m, × the hand's size) puts that spot of the hand — not the palm
## centre — on the item's grip line where it is nearest, and keeps the wrist angle (no snap, no flip). Guard: harness unit/gfgrab_unit.gd H1.
## the grabber's origin (my frame) for a hold_out grip, given the grabber's pose rel in my frame and its side (−1 left, +1 right)
static func hold_out_origin_l(g: Dictionary, rel: Transform3D, side: int, k := 1.0) -> Vector3:
	var ho: Vector2 = g.hold_out
	var par := bool(g.get("par", false))
	var out_m: float = maxf(ho.y, float(g.get("r", 0.0)) + 0.004) if par else ho.y   # (gfpolish) a fat round (40 mm) sits on the palm, not in it
	var pd := 1.0 if side < 0 else -1.0                      # finger_box.gd: the palm faces +X on the LEFT hand, −X on the right
	var off: Vector3 = rel.basis.orthonormalized() * (Vector3(pd * out_m, 0.0, -ho.x) * k)   # hand frame: fingers −Z, out of the palm pd·X
	var spot: Vector3 = rel.origin + off
	if par: return (g.get("at_now", g.at) as Vector3) - off  # (gfpolish) GlockSlidePar: the round's CENTRE on the spot (its handle, §3.2)
	var on: Vector3 = _grip_point_l(g, spot)
	return on + (rel.origin - spot)

## (gfpolish-1124, DK-GF-9) BONELAB GlockSlidePar (hands study §3.2: primaryAxis = the finger line) + ignoreFlipOnZ (§1, the 12G shell):
## the grabber's basis (my frame) turned the SHORT way so its finger line (−Z) runs along my grip axis — the nearer end forward, never
## flipped — keeping the rest of the wrist angle (the roll about the fingers is the player's).
static func par_basis(g: Dictionary, b: Basis) -> Basis:
	var hb := b.orthonormalized()
	var f: Vector3 = hb * Vector3(0, 0, -1)
	var a: Vector3 = (g.get("axis", Vector3.UP) as Vector3).normalized()
	if f.dot(a) < 0.0: a = -a
	var c: Vector3 = f.cross(a)
	if c.length() < 1e-6: return hb
	return Basis(c.normalized(), f.angle_to(a)) * hb

## (gripsB B1) the grabbing hand's PALM: [point, normal pointing out of the palm toward what it holds] (world) — the rig's tracked palm
## pose when valid, else the grip pose (palm normal = grip ±X: +X on the left hand, −X on the right, OpenXR §6.3.2) at its origin
static func palm_frame(grabber: Node, gb: Basis) -> Array:
	var n: Node = grabber; var ctl: XRController3D = null
	while n != null:
		if n is XRController3D and ctl == null: ctl = n
		if n is XROrigin3D: break
		n = n.get_parent()
	var left := ctl != null and ctl.tracker == "left_hand"
	if n != null and ctl != null and (not n.has_method("palm_valid") or n.palm_valid(0 if left else 1)):
		var pp = n.get("palm_l" if left else "palm_r")
		if pp is Node3D and is_instance_valid(pp):
			var pb: Basis = (pp as Node3D).global_basis.orthonormalized()
			return [(pp as Node3D).global_position, pb.x * (1.0 if left else -1.0)]
	return [(grabber as Node3D).global_position, gb.x * (1.0 if left else -1.0)]

## (g7a-1115, B&S Handle.orientations — research/bas_bow_rea_2026-11-15.md G1) a grip may carry "orients": a list of AUTHORED hand
## poses, each {"axis" (→ grip −Z, through the fist toward the thumb), "edge" (→ grip +Y — NOT the knuckles: for a thumb-up fist
## OpenXR's grip +Y points BACK toward the wrist/archer; the knuckles are −Y — vrbugs-1121, the backwards bow), "at" (opt.)}. The one needing
## the LEAST turn from how I lie in the hand now wins (B&S GetNearestOrientation: max dot(fwd) + dot(up) vs the hand pose); the grip
## then snaps EXACTLY to it ("fixed": no reverse). Without a tracked grip pose (bots/tests/desktop) the first orient is used.
var last_orient := -1                        ## (tests) the orient index the last grab took
var last_snap := {}                          ## (tests, revgrip-1122) "L"/"R" → {palm, real: palm normals in MY frame (drawn vs the tracked wrist), pose}
func _pick_orient(g: Dictionary, grabber: Node3D) -> Dictionary:
	var os: Array = g.orients
	var gp: Node3D = grip_pose_of(grabber)
	var k := 0
	if gp and os.size() > 1:
		var gb: Basis = gp.global_basis.orthonormalized(); var bd := -INF
		for i in os.size():
			var o: Dictionary = os[i]
			var sc: float = (global_basis * (o.axis as Vector3)).normalized().dot(-gb.z) + (global_basis * (o.edge as Vector3)).normalized().dot(gb.y)
			if sc > bd: bd = sc; k = i
	last_orient = k
	var out := g.duplicate()
	out.erase("orients")
	out["axis"] = os[k].axis; out["edge"] = os[k].edge; out["fixed"] = true; out["orient"] = k
	if (os[k] as Dictionary).has("at"): out["at"] = os[k].at
	return out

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

## (holdposes-1114, DK-48) THE HAND POSE (hold_poses.gd grip type) for a hand holding this: the held grip's "pose", a declared
## grip = a handle, else by my shape. "" = not held by `by`.
func hold_pose(by) -> String:
	return HoldPoses.for_grip(_held_grip.get(by, {}), shape_kind, size, _extent_sizes())

## …the same for a hand I only know by where it is (a REMOTE player's hand: Props.holders gives its palm in my frame) — the grip
## it would slide onto (nearest within reach, as _get_grab_point picks), else my shape
func hold_pose_at(local_at: Vector3, second_hand := false) -> String:
	return HoldPoses.for_grip(grip_at_local(local_at, second_hand), shape_kind, size, _extent_sizes())

## (hp8d-1121, DK-8D-0) the grip a hand at `local_at` (my frame) takes, by the SAME rules my own avatar's pickup uses (grip_index_for /
## _grip_index_at): the AUTHORED grips first, a "fallback" cover volume (guns8d 506e70b) only when no authored grip is in reach; distances
## to a grip VOLUME's surface (its "r"); small handles × SMALL_HANDLE_W. Before this the remote path took the plain NEAREST grip point —
## once every gun carried dozens of mesh-derived cover capsules (pose rifle_fore) that was usually a cover one: a player holding an AK by
## its charging handle (handle_small) or a pistol by its grip was drawn with a fore-grip hand on everyone else's screen (holdposes HP2).
## Then the old remote slack (reach + 5 cm, the remote palm is the server's copy) in the same tier order. {} = none (shape pose).
func grip_at_local(local_at: Vector3, second_hand := false) -> Dictionary:
	for slack in [0.0, 0.05]:
		for fb in [false, true]:
			var best := {}; var bs := INF
			for g in grips:
				if bool(g.get("fallback", false)) != fb: continue
				# (rg7a-1116) the same rule as grip_index_at: under grip_only a SECOND-hand-only grip (the pistol's cupping hand, 81ddd12) is
				# never the first hand's — my avatar showed "pistol" for a one-hand hold by the cup while other players computed "handle"
				# (holdposes HP2). The caller says whether this hand is a second one (the same holder's OTHER hand holds this prop too).
				if grip_only and g.get("second_only", false) and not second_hand: continue
				var d := _grip_point_l(g, local_at).distance_to(local_at)
				if grip_only: d = grip_d(g, local_at)
				if d >= float(g.get("reach", GRIP_REACH)) + slack: continue
				if grip_only and not roll_accepts(g, local_at): continue       # (gripsB B2) the same roll window as my own pickup
				var sc := grip_score(g, d) if grip_only else d * (SMALL_HANDLE_W if (g.get("small", false) or g.get("slide", false)) else 1.0)
				if sc < bs: bs = sc; best = g
			if not best.is_empty(): return best
	return {}

var _ext_key_cache = null                    ## (holdposes-1114) [child count, size, extents] — get_debug_mesh() BUILDS a mesh; poses ask every frame
func _extent_sizes() -> Vector3:
	var key := [get_child_count(), size, shape_kind]
	if _ext_key_cache is Array and _ext_key_cache[0] == key: return _ext_key_cache[1]
	var e := _extent_sizes_now()
	_ext_key_cache = [key, e]
	return e

func _extent_sizes_now() -> Vector3:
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
	if Props.coop and _grab_driver and _grab_driver.get_grab(by): Props.local_released(self, Props.hand_of(by))   # (coopgrab) per hand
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
	if not is_picked_up(): _hj_free(); _hj_release(); _load_reset()                 # no hand left ⇒ no hand joint (before the throw's first tick)

func _except_hand(hand, on: bool) -> void:
	if not (hand is PhysicsBody3D) or not is_instance_valid(hand): return
	# (proxy8e) a skinned body: my own hands are PERMANENTLY excepted from the coarse rigid (HandSkin.register_hand) — never lift that;
	# the hand's grace / hold exception goes on the SKIN, which is what that hand meets
	var skin: PhysicsBody3D = hand_skin as PhysicsBody3D if hand_skin != null and is_instance_valid(hand_skin) else null
	var keep: bool = skin != null and HandSkin.is_hand(hand)
	if on and not _except_hands.has(hand):
		if not keep: add_collision_exception_with(hand)
		if skin: skin.add_collision_exception_with(hand)
		_except_hands.append(hand)
	elif not on and _except_hands.has(hand):
		if not keep: remove_collision_exception_with(hand)
		if skin: skin.remove_collision_exception_with(hand)
		_except_hands.erase(hand)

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
var _coop_eps := Vector3.ZERO     ## (coop step 5) my own hands' predicted pull, drawn on top of the stream (Props.coop_eps)
var _rigid_paused := false        ## (coop step 6 R5) my rigid comfort carry is paused while someone else integrates it
var _hold_hands := 1
var _hold_prev := Transform3D()
var _hold_has_prev := false
var _slip_t := 0.0
var _rig_prev := Transform3D()
var _rig_prev_ok := false
var hold_nan_ticks := 0          ## (nanguard-1124, tests) hold ticks skipped because the hand target / anchor was non-finite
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

## where the hand(s) want me this tick (my transform). A prop may bend it — the SONIC-1's recoil flips this target about its
## grip (the wrist yielding), so the hold carries the gun up and back down instead of fighting the kick (sonic-1110, DK-49)
func _hold_target(T: Transform3D) -> Transform3D:
	return T

func _hold_step(delta: float) -> void:
	var d := _grab_driver
	if d == null or not is_instance_valid(d.primary) or delta <= 0.0: return
	if freeze: freeze = false                                   # nothing else may re-freeze a held body
	var T: Transform3D = _hold_target(d.global_transform)
	# (nanguard-1124, BONELAB PhysHand.SetHand/ApplyForce N1/N4) a non-finite HAND TARGET pushes NOTHING this tick: no force, no torque,
	# the joint anchor stays where it last was (holding the prop there), and the previous-pose history is NOT overwritten — otherwise
	# one NaN controller pose poisons tv/tw and the anchor lead for the next ticks, the prop goes NaN, phys_guard parks it 3× and
	# quarantines it while held. Next tick computes fresh. Logged by PhysSafe ([physsafe] site=prop.gd:_hold_step)
	if not PhysSafe.good([T], "prop.gd:_hold_step"): hold_nan_ticks += 1; return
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
					linear_velocity = PhysSafe.vel(dr.basis * linear_velocity, "prop.gd:_hold_step"); angular_velocity = PhysSafe.vel(dr.basis * angular_velocity, "prop.gd:_hold_step")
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
	# (carry-1105) HEAVY = LAG: the catch-up rates × Strength.lag_k (1 for light things, the profile's lag_min at your lift) —
	# BONELAB / Blade & Sorcery: a heavy thing trails your hand. Stronger hands (78 kg two-handed now) would otherwise make a
	# 40 kg crate follow as crisply as a can; the force limit still adds its own lag on top. Not on a hinge (its own gains).
	_load_step(delta)
	_lag_k = Strength.lag_k(pl, hold_load_kg(), _hold_hands) if pl and not jointed else 1.0
	# (finish6a-1114, 6A item 4, B&S jointForceMultipliers) THE HOLDER'S MULTIPLIER STACK (HandPhys.jf_*): spring × M, damper ×
	# max(1, M/2), force cap × M — position and rotation each their own M. Empty stack = (1, 1) = no change
	var jm := _jf_apply(pl)
	fmax *= jm.x; tmax *= jm.y
	# grip point(s) in the object's frame (hand = object × grab ⇒ the hand sits at grab.origin)
	var lp: Vector3 = d.primary.transform.origin
	# (body6a-1114, item 3, B&S) THE SUPPORT HAND: on a two-hand hold the DOMINANT hand (its grip up agrees best with my up)
	# drives me alone — position + rotation, its own pose, no aim — and the other hand is a POSITION-ONLY spring at its own
	# grip (_sh_step: no torque target; it turns me only through its lever). ×2 stiffness and ×2 cap with two hands
	var sup_on: bool = HandPhys.supporthand and not own_two_hand and d.secondary != null and is_instance_valid(d.secondary) and not jointed and hand_joint \
		and d.primary.get("by") is Node3D and d.secondary.get("by") is Node3D
	var sup = null
	if sup_on:
		var g := [d.primary, d.secondary]
		_af_opposed = false
		var af := _autofront(g)                                          # (7A) both hands on ONE axis handle: B&S AutoFront
		if af >= 0: _sh_dom = af
		else:
			var u0: float = (g[0].by as Node3D).global_basis.y.normalized().dot(global_basis.y.normalized())
			var u1: float = (g[1].by as Node3D).global_basis.y.normalized().dot(global_basis.y.normalized())
			if _sh_dom == 0 and u1 > u0 + SH_SWAP: _sh_dom = 1             # (hysteresis: two near-equal hands never flip-flop)
			elif _sh_dom == 1 and u0 > u1 + SH_SWAP: _sh_dom = 0
		var dom = g[_sh_dom]; sup = g[1 - _sh_dom]
		T = _hold_target((dom.by as Node3D).global_transform * dom.transform.affine_inverse())
		lp = dom.transform.origin
		if not PhysSafe.good([T, (sup.by as Node3D).global_position], "prop.gd:_hold_step support"): hold_nan_ticks += 1; return
	elif d.secondary and is_instance_valid(d.secondary): lp = (lp + d.secondary.transform.origin) * 0.5
	var grip_now: Vector3 = global_transform * lp
	var grip_want: Vector3 = T * lp
	var com: Vector3 = global_position + st.center_of_mass
	if hand_joint and not jointed:
		_hj_rig = rig as Node3D if rig is XROrigin3D else null
		# the two hands SHARE the two-hand limit (each half — B&S's "×2 cap with two hands" is per hand on top of one hand's): the
		# main joint lifts with its half (+ the feed-forward), the support spring adds its half only as it winds up — so a crate
		# past your two-hand lift still stays down (xr/strength), and nothing gets stronger by holding it with two hands
		_af_rot_k = AF_OPPOSED_ROT if (sup_on and _af_opposed and autofront_opposed_on) else 1.0   # (7A W7) B&S opposed palms: rotation × 0.1
		_hj_step(st, T, lp, grip_now, grip_want, com, grav, fmax * (0.5 if sup_on else 1.0), tmax, delta, pl)
		if sup_on and _hj_joint.is_valid() and is_picked_up(): _sh_step(sup.transform.origin, (sup.by as Node3D).global_position, fmax * 0.5, delta, pl)
		else: _sh_free(); _sh_dom = 0
		if carry_trace != "" and (carry_trace == "1" or carry_trace == prop_id) and is_picked_up(): _carry_trace_line(st, delta, fmax, lp, sup_on)
		return
	# ── linear: bring the grip to the hand (force at the centre of mass; rotation handled below)
	var err := grip_want - grip_now
	hold_gap = err.length()
	var v_grip := linear_velocity + angular_velocity.cross(grip_now - com)
	var f := mass * ((tv + err * FOLLOW * _lag_k - v_grip) / delta * _lag_k - grav)
	if jointed: f *= JOINT_GAIN      # on a hinge the effective mass at the grip is ~⅓–½ of m: full gain overshoots + buzzes (#4)
	var f_used := f.limit_length(fmax)
	if jointed: PhysSafe.force_at(self, f_used, grip_now - global_position, "prop.gd:_hold_step")   # on a hinge the LEVER ARM matters (bug sweep 3 #3)
	else: PhysSafe.force(self, f_used, "prop.gd:_hold_step")
	_hold_dv = f_used / max(mass, 0.01) * delta                     # Impacts subtracts my own hold push (#12)
	# ── angular: wrist torque toward the hand's orientation, fighting gravity's torque ABOUT THE GRIP
	var werr := _rotvec(T.basis.orthonormalized() * global_basis.orthonormalized().inverse())
	var alpha := (tw + werr * FOLLOW_ROT * _lag_k - angular_velocity) / delta * _lag_k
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
	PhysSafe.torque(self, tau_used + tau_g, "prop.gd:_hold_step")
	var sat: float = max(f.length() / max(fmax, 1.0), (tau - tau_g).length() / max(tmax, 0.01))
	strain = clamp((sat - 0.85) / 0.15, 0.0, 1.0)
	if jointed: strain *= clamp((hold_gap - 0.03) / 0.05, 0.0, 1.0)   # pressing a door into its hinge isn't strain; being left behind is
	if not jointed and _endure_tick(st, delta): return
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
## (holdlead-1109, xr/shovel S2) THE LEAD IS A HAND'S, NOT A GLITCH'S. The lead's velocity came from the last two poses
## alone: when steps BUNCH (a scripted stab under load, a tracking snap after occlusion) one tick can carry 0.2–0.3 m ⇒ 13–31
## m/s, and the lead put the anchor 0.2–0.7 m past a hand that had already stopped — the 15 Hz spring flung the shovel 27–43 cm
## below the controller. Two plausibility gates, both a real hand never reaches:
##  • the lead's SPEED may rise by at most HJ_ACC_MAX × the pose interval (a hand can't go 0 → 25 m/s in 11 ms = 230 g);
##    slowing down / stopping is never gated (a hand that hits something stops dead)
##  • its speed ≤ HJ_V_MAX — above an elite pitcher's hand at release (ball ~40 m/s, the hand ~8–12 m/s slower), well above
##    our throw cap MAX_THROW 16. Throws don't use the lead (let_go takes the controller's own velocity history)
##  • and it never reckons further ahead than ONE pose interval (h ≤ the last interval): at a steady cadence h never exceeds
##    it, so this only bites when the next pose is LATE — then the hand has more likely stopped than kept going
## IRIS_HJ_LEADCAP=0 ⇒ the old law (A/B)
static var hj_leadcap := OS.get_environment("IRIS_HJ_LEADCAP") != "0"
const HJ_ACC_MAX := 600.0                 ## m/s² (≈ 61 g): the lead's speed may rise this fast at most
const HJ_V_MAX := 30.0                    ## m/s
## (Iris 11-09) the lead never reckons past the SLOWEST real headset cadence (45 Hz): at 72–120 Hz this never binds; a slow
## sim render (24 Hz under load) no longer flings a held prop a whole 42 ms past a hand that stopped between poses (S2)
const HJ_H_MAX := 1.0 / 45.0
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
var _hj_zl_set := -1.0
var _hj_hz_set := -1.0                    ## the joint frequency those gains were set for (HJ_HZ × _lag_k)
var _jm := Vector2.ONE                     ## (finish6a-1114) this tick's joint-force multipliers (position, rotation) — HandPhys.jf_mult
var _hj_wl := 1.0                          ## …as the LINEAR spring's ω factor (√M)
var _hj_wa := 1.0                          ## …the ANGULAR spring's ω factor
var _hj_za := HJ_ZETA                      ## …the angular damping ratio (HJ_ZETA × max(1, M/2)/√M)
var _hj_jf_set := Vector3(-1, -1, -1)      ## (the gains cache)
var _hj_zl_load := HJ_ZETA                 ## the linear damping ratio from the load alone (body6a); _hj_zl = this × _hj_zl_jf
var _hj_zl_jf := 1.0
var _hj_zl := HJ_ZETA                      ## (body6a-1114) this tick's LINEAR damping ratio = HJ_ZETA × HandPhys.damp_mult(per-hand load)
var _load_h := [0.0, 0.0]                 ## (body6a-1114, BONELAB additionalMass) the smoothed load (kg) on [primary, secondary] hand
var _load_sec_on := false                 ## the secondary's slot is live (a 2nd hand joined: it ramps up from 0, the 1st ramps down)
var _endure_kg := 0.0                     ## (body6a-1114) the smoothed carried kg Strength.exert sees (contacts step; this doesn't)
var hold_dir_k := 1.0                     ## (body6a-1114) this tick's directional fit of the hold force (1 = inside the muscle box; tests)
var _lag_k := 1.0                         ## (carry-1105) this tick's heavy-lag factor (Strength.lag_k): × the catch-up rates / the joint Hz

## (carry-1105) ENDURANCE: this hold's carried weight (its weight minus what the floor/table under it holds up) goes on my
## budget (Strength.exert); spent ⇒ it drops out of my hands. `st` null = a rigid comfort carry (it's all in my hands). → dropped
func _endure_tick(st, delta: float) -> bool:
	var pl = _holder()
	if pl == null or not is_instance_valid(pl): return false
	var kg: float = mass if st == null else Strength.carried_kg(self, st, delta)
	if st != null:                                               # (body6a-1114) contacts step tick to tick: low-pass it
		_endure_kg = HandPhys.smooth_load(_endure_kg, kg, delta); kg = minf(_endure_kg, hold_load_kg() if HandPhys.loadsmooth else mass)
	if st != null and not Impacts.reporting(self): Impacts.set_reporting(self, true); max_contacts_reported = maxi(max_contacts_reported, 8)
	if Strength.exert(pl, kg, delta) > 0.0: return false
	drop()
	if pl.has_method("show_notice"): pl.show_notice("your arms gave out — %.0f kg is too much to hold any longer. Rest a moment." % mass)
	return true

## (body6a-1114, item 5) the smoothed per-hand load: the target is mass / hands; a 2nd hand's slot ramps up from 0 while the
## 1st ramps down, so their sum (what the hold's lag sees) stays at the mass instead of stepping. Damping follows the per-hand load
func _load_step(delta: float) -> void:
	var two := _hold_hands >= 2
	if two and not _load_sec_on: _load_sec_on = true; _load_h[1] = 0.0
	if not two and _load_sec_on: _load_sec_on = false; _load_h[0] = _load_h[0] + _load_h[1]; _load_h[1] = 0.0
	var tgt := HandPhys.hand_load(mass, _hold_hands)
	_load_h[0] = HandPhys.smooth_load(_load_h[0], tgt, delta)
	if two: _load_h[1] = HandPhys.smooth_load(_load_h[1], tgt, delta)
	_hj_zl_load = HJ_ZETA * HandPhys.damp_mult(maxf(_load_h[0], _load_h[1]))
	_hj_zl = _hj_zl_load * _hj_zl_jf
## (finish6a-1114, 6A item 4) the holder's joint-force multiplier stack → this tick's gains: linear/angular ω × √M, damping
## ratios × max(1, M/2)/√M (B&S: spring × M, damper × max(1, M/2)). → (M_pos, M_rot): the caller scales its force/torque caps
func _jf_apply(pl) -> Vector2:
	_jm = HandPhys.jf_mult(pl)
	var jl := HandPhys.jf_wz(_jm.x); var ja := HandPhys.jf_wz(_jm.y)
	_hj_wl = jl.x; _hj_wa = ja.x; _hj_zl_jf = jl.y; _hj_zl = _hj_zl_load * jl.y; _hj_za = HJ_ZETA * ja.y
	return _jm
## the smoothed total carried by the hands on me (kg) — what lag + endurance see
func hold_load_kg() -> float:
	return (_load_h[0] + _load_h[1]) if HandPhys.loadsmooth else mass
## the holder's facing (yaw) for the shoulder frame: the headset camera, else the player body's −Z, else world −Z
func _hold_facing(pl) -> Vector3:
	var cam = _hj_rig.get("camera") if _hj_rig and is_instance_valid(_hj_rig) else null
	if cam is Node3D and is_instance_valid(cam): return -(cam as Node3D).global_basis.z
	if pl is Node3D and is_instance_valid(pl): return -(pl as Node3D).global_basis.z
	return Vector3.FORWARD
## hands off: the load is gone (the next grab ramps up again from 0)
func _load_reset() -> void:
	_load_h = [0.0, 0.0]; _load_sec_on = false; _endure_kg = 0.0; _hj_zl_load = HJ_ZETA; _hj_zl = HJ_ZETA * _hj_zl_jf

## ── the SUPPORT HAND's joint (body6a-1114, item 3): a kinematic anchor at the support hand + a Generic6DOF with LINEAR springs
## only (rotation free) at its grip point on me. Same 15 Hz × lag catch-up on my mass as the main joint, its own force cap
## (half the two-hand limit, directional like the main one). IRIS_SUPPORTHAND=0 ⇒ the XR Tools aim (the second hand AIMS)
const SH_SWAP := 0.25                     ## the other hand must agree with my up by this much more to become dominant
## ── (7A, h7a-hands-1115) B&S TwoHandedMode AutoFront (Handle.RefreshJointDrive — research 7a §1.4, §1.7 item 4): BOTH hands on the
## same AXIS handle (an axe / mace haft, a spear): palms the same way (dot of the grip ups > 0) ⇒ the hand further toward the HEAD
## (+axis: armory axes point toward the blade/head) leads — it steers, the other is the support spring; palms opposed (a staff held
## over- + underhand) ⇒ the RIGHT hand leads (no handedness setting yet; B&S: the player's dominant hand, rotation × 0.1 — the
## × 0.1 is built below: AF_OPPOSED_ROT, 7A W7). Swaps only past AF_SWAP_M along the haft (no flip-flop). → the leading index into g, or −1 = not one
## shared axis handle (the up-alignment rule above decides). A/B: IRIS_AUTOFRONT=0.
const AF_SWAP_M := 0.02
static var autofront_on := OS.get_environment("IRIS_AUTOFRONT") != "0"
func _autofront(g: Array) -> int:
	if not autofront_on: return -1
	var g0 = _held_grip.get(g[0].by, {}); var g1 = _held_grip.get(g[1].by, {})
	if not (g0 is Dictionary and g1 is Dictionary) or not (g0 as Dictionary).has("axis") or g0.get("at") != g1.get("at") or g0.get("axis") != g1.get("axis"): return -1
	var ax: Vector3 = (g0.axis as Vector3).normalized()
	var a0: float = (g[0].transform.origin as Vector3).dot(ax); var a1: float = (g[1].transform.origin as Vector3).dot(ax)
	var b0: Node3D = g[0].by; var b1: Node3D = g[1].by
	if palms_opposed(b0.global_basis.y, b1.global_basis.y):                 # palms opposed: the right hand
		_af_opposed = true                                                  # (7A W7) … and it steers at AF_OPPOSED_ROT (B&S × 0.1)
		var r0: bool = _is_right_hand(b0)
		return 0 if r0 else 1
	return autofront_pick(a0, a1, _sh_dom)
## ── (7A W7, w7_handlook_1116) B&S OPPOSED PALMS × 0.1 (Handle.RefreshJointDrive, research 7a §1.4: "palms opposed ⇒ the player's
## dominant hand leads with rotation × 0.1"): a staff / spear / axe haft held over- + underhand is steered by the LEVER between the two
## hands, not by one wrist — the leader's angular spring (stiffness AND damping: _hj_gains s.y) drops to 0.1 ×; the support hand stays
## position-only (it already has no rotation drive). Palms the same way (AutoFront) keep the full wrist. A/B: IRIS_AF_OPPOSED=0.
const AF_OPPOSED_ROT := 0.1
static var autofront_opposed_on := OS.get_environment("IRIS_AF_OPPOSED") != "0"
var _af_opposed := false                  ## (7A W7) the last _autofront saw the two palms opposed on one shared axis handle
var _af_rot_k := 1.0                      ## (7A W7) × on the hand joint's angular gains this tick (AF_OPPOSED_ROT while opposed)
## pure: are two grip ups (the grip pose's +Y = the knuckle side) opposed? B&S: dot(up₁, up₂) < 0
static func palms_opposed(up0: Vector3, up1: Vector3) -> bool:
	return up0.normalized().dot(up1.normalized()) < 0.0
## pure: the leader's angular-gain factor for a two-hand hold on one axis handle
static func opposed_rot_k(two_hand_same_handle: bool, up0: Vector3, up1: Vector3) -> float:
	return AF_OPPOSED_ROT if (autofront_opposed_on and two_hand_same_handle and palms_opposed(up0, up1)) else 1.0
## pure: who leads from the two hands' positions along the axis (+ = toward the head), with hysteresis
static func autofront_pick(a0: float, a1: float, cur: int) -> int:
	if cur == 0 and a1 > a0 + AF_SWAP_M: return 1
	if cur == 1 and a0 > a1 + AF_SWAP_M: return 0
	if cur != 0 and cur != 1: return 0 if a0 >= a1 else 1
	return cur
static func _is_right_hand(by: Node) -> bool:
	var n: Node = by
	while n != null:
		if n is XRController3D: return (n as XRController3D).tracker != "left_hand"
		n = n.get_parent()
	return true
var _sh_dom := 0                          ## 0 = the driver's primary grab is dominant, 1 = its secondary
## (int6b-1114) a prop that runs its OWN two-hand hold opts out of the support-hand rule: the GUNS (firearm.gd) — BONELAB's
## VirtualController (the gun on the line between the hands via the grab driver's aim), the pump hand that aims, and a slide /
## charging-knob / bolt hand that must NOT pull the gun toward it (the support spring would drag the gun back with a racking
## hand and eat the stroke). 6A's B&S support hand stays for everything else (blades, staffs, planks, crates).
var own_two_hand := false
var _sh_anchor := RID()
var _sh_joint := RID()
var _sh_lp := Vector3(INF, INF, INF)
var _sh_s := -1.0
var _sh_z := -1.0
var _sh_want := Vector3(INF, INF, INF)
var sh_k := 1.0                           ## this tick's support-spring fit (1 = under its cap; tests)
var _sh_f := Vector3.ZERO                 ## (fu-1115) the support spring's force on me, last tick (its full k·x: what it delivers held near-still)
func _sh_free() -> void:
	if _sh_joint.is_valid(): PhysicsServer3D.free_rid(_sh_joint)
	if _sh_anchor.is_valid(): PhysicsServer3D.free_rid(_sh_anchor)
	_sh_f = Vector3.ZERO
	_sh_joint = RID(); _sh_anchor = RID(); _sh_s = -1.0; _sh_lp = Vector3(INF, INF, INF); _sh_want = Vector3(INF, INF, INF)
func _sh_step(lps: Vector3, want: Vector3, fcap: float, delta: float, pl) -> void:
	if not PhysSafe.good([lps, want], "prop.gd:_sh_step"): hold_nan_ticks += 1; return   # (nanguard-1124) the support anchor stays put
	var ps := PhysicsServer3D
	if not _sh_joint.is_valid() or _sh_lp.distance_to(lps) > 0.001:
		_sh_free()
		var here := Transform3D(Basis(), global_transform * lps)
		_sh_anchor = ps.body_create(); ps.body_set_mode(_sh_anchor, PhysicsServer3D.BODY_MODE_KINEMATIC)
		ps.body_set_collision_layer(_sh_anchor, 0); ps.body_set_collision_mask(_sh_anchor, 0)
		ps.body_set_state(_sh_anchor, PhysicsServer3D.BODY_STATE_TRANSFORM, here)
		ps.body_set_space(_sh_anchor, get_world_3d().space)
		_sh_joint = ps.joint_create()
		ps.joint_make_generic_6dof(_sh_joint, _sh_anchor, Transform3D(), get_rid(), Transform3D(Basis(), lps))
		for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
			ps.generic_6dof_joint_set_flag(_sh_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(_sh_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(_sh_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_SPRING, true)
			ps.generic_6dof_joint_set_flag(_sh_joint, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING, false)
		_sh_lp = lps
	ps.body_set_state(_sh_anchor, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), want))
	var w := TAU * HJ_HZ * _lag_k * _hj_wl; var m := maxf(mass, 0.01)    # (finish6a: × the multiplier stack's √M)
	# the cap is judged on the FULL spring force k·x, not the free-body k·x/(1 + a): pinned against the floor (a crate held down
	# by its weight) Jolt's implicit spring delivers all of k·x — judged on ÷(1 + a) the support hand lifted ~4× its share and
	# a crate at 1.15× your two-hand lift came up 0.32 m (unit/body6a_unit K2). Free in the air that makes it a softer helper
	var gp := global_transform * lps
	var v_pt := linear_velocity + angular_velocity.cross(gp - (global_position + global_basis * center_of_mass))
	var v_anc := (want - _sh_want) / delta if _sh_want.is_finite() else Vector3.ZERO
	_sh_want = want
	var f2 := m * (w * w * (want - gp) + 2.0 * _hj_zl * w * (v_anc - v_pt))     # spring + its damper (the damper pulls too)
	var k := minf(1.0, fcap / maxf(f2.length(), 1e-6))
	if HandPhys.dirstr: k = HandPhys.muscle_fit(f2, HandPhys.muscle_basis(_hold_facing(pl)), fcap)
	sh_k = k
	_sh_f = f2 * k
	var sc := k
	var kk := sc * m * w * w                                          # (the cache: the stiffness itself — lag/load move w and ζ too)
	if _sh_s >= 0.0 and absf(kk - _sh_s) < 0.01 * maxf(_sh_s, 0.01) and absf(_hj_zl - _sh_z) < 0.01: return
	_sh_s = kk; _sh_z = _hj_zl
	for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
		ps.generic_6dof_joint_set_param(_sh_joint, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_STIFFNESS, sc * m * w * w)
		ps.generic_6dof_joint_set_param(_sh_joint, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_DAMPING, sc * 2.0 * _hj_zl * m * w)

## ── (carrylift-1123, DK-9-S) THE CARRY TRACE: IRIS_CARRY_TRACE=<prop_id> (or 1 = every held prop) ⇒ one [carry] line per hold tick with
## the force balance on me: gravity, the main joint's spring (delivered free-body ÷(1+a) AND pinned k·x estimates) + its explicit part,
## the support spring (delivered), every contact (who, normal, upward N), the grips vs my centre, tilt. Diagnostics only.
static var carry_trace := OS.get_environment("IRIS_CARRY_TRACE")
var _ct := {}
func _carry_trace_line(st: PhysicsDirectBodyState3D, delta: float, fmax: float, lp: Vector3, sup_on: bool) -> void:
	if _ct.is_empty() or delta <= 0.0: return
	var com: Vector3 = global_position + st.center_of_mass
	var m := maxf(mass, 0.01)
	var fs: Vector3 = _ct["f_s"]; var a_l: float = _ct["a_l"]; var sx: float = _ct["s_x"]
	var main_free: Vector3 = fs * sx                           # what the implicit spring gives a FREE body (f_s is already ÷(1+a) unless pinned)
	var main_pin: Vector3 = fs * (1.0 if bool(_ct["pinned"]) else 1.0 + a_l) * sx   # …and a body that can't move (pressed on the floor / at equilibrium)
	var sup_pin := _sh_f if _sh_joint.is_valid() else Vector3.ZERO
	var cs := ""; var up_floor := 0.0; var up_hand := 0.0; var up_other := 0.0
	for i in st.get_contact_count():
		var o = st.get_contact_collider_object(i)
		var lay: int = (o as CollisionObject3D).collision_layer if o is CollisionObject3D else 0
		var imp: Vector3 = st.get_contact_impulse(i) / delta
		var who := "hand" if (lay & (Layers.MY_HANDS | Layers.REMOTE_HAND | Layers.OWN_ARMS)) != 0 else ("floor" if st.get_contact_local_normal(i).y > 0.6 else "other")
		if who == "hand": up_hand += imp.y
		elif who == "floor": up_floor += imp.y
		else: up_other += imp.y
		if i < 6: cs += " %s:%s n%s F%s p%s" % [who, (o as Node).name if o is Node else "?", str(st.get_contact_local_normal(i).snapped(Vector3.ONE * 0.01)),
			str(imp.snapped(Vector3.ONE)), str((st.get_contact_local_position(i) - com).snapped(Vector3.ONE * 0.01))]
	var tilt := rad_to_deg(acos(clampf(global_basis.orthonormalized().y.y, -1.0, 1.0)))
	print("[carry] f%d %s m%.1f y%.4f vy%.3f tilt%.2f w%s fmax%.0f λf%.3f λt%.3f pin%s | G%.0f ff.y%.0f fout.y%.0f main_free.y%.0f main_pin.y%.0f sup_pin.y%.0f sh_k%.3f | up floor%.0f hand%.0f other%.0f | lk%.2f yield%.2f shtau%s | lp%s sup_lp%s grip-com%s anc-com%s sup_want-gp%s n%d%s" % [
		Engine.get_physics_frames(), prop_id, m, com.y, linear_velocity.y, tilt, str(angular_velocity.snapped(Vector3.ONE * 0.01)), fmax,
		float(_ct["lam_f"]), float(_ct["lam_t"]), str(_ct["pinned"]), m * st.total_gravity.y, (_ct["ff"] as Vector3).y, (_ct["f_out"] as Vector3).y,
		main_free.y, main_pin.y, sup_pin.y, sh_k, up_floor, up_hand, up_other, _hj_lk, hj_yield, str(hj_sh_tau.snapped(Vector3.ONE)),
		str(lp.snapped(Vector3.ONE * 0.001)), str(_sh_lp.snapped(Vector3.ONE * 0.001)) if _sh_joint.is_valid() else "-",
		str((_ct["grip"] as Vector3).snapped(Vector3.ONE * 0.001)), str((_ct["anc"] as Vector3).snapped(Vector3.ONE * 0.001)),
		str((_sh_want - global_transform * _sh_lp).snapped(Vector3.ONE * 0.001)) if _sh_joint.is_valid() else "-", st.get_contact_count(), cs])

func _hj_free() -> void:
	_sh_free()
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
	_hj_lp = lp; _hj_cl = cl; _hj_set = here; _hj_s = Vector2(-1, -1); _hj_caught = false; _hj_lk = 0.0; _hj_pivot_ok = false

## the spring gains × s (1 = full; < 1 = strength-limited this tick: x linear, y angular). Only touched when s moves
## (a stiffness/damping change doesn't rebuild the Jolt constraint; a limit change would)
func _hj_gains(s: Vector2, ia: Vector3) -> void:
	if _hj_s.x >= 0.0 and absf(s.x - _hj_s.x) < 0.01 * maxf(_hj_s.x, 0.01) and absf(s.y - _hj_s.y) < 0.01 * maxf(_hj_s.y, 0.01) \
			and absf(HJ_HZ * _lag_k - _hj_hz_set) < 0.01 * HJ_HZ and absf(_hj_zl - _hj_zl_set) < 0.01 \
			and _hj_jf_set.is_equal_approx(Vector3(_hj_wl, _hj_wa, _hj_za)): return
	_hj_s = s; _hj_hz_set = HJ_HZ * _lag_k; _hj_zl_set = _hj_zl; _hj_jf_set = Vector3(_hj_wl, _hj_wa, _hj_za)
	var ps := PhysicsServer3D; var w0 := TAU * HJ_HZ * _lag_k; var m := maxf(mass, 0.01)
	var w := w0 * _hj_wl; var wa := w0 * _hj_wa                    # (finish6a) the multiplier stack: linear / angular ω
	for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_STIFFNESS, s.x * m * w * w)
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_DAMPING, s.x * 2.0 * _hj_zl * m * w)
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_STIFFNESS, s.y * ia[ax] * wa * wa)
		ps.generic_6dof_joint_set_param(_hj_joint, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_DAMPING, s.y * 2.0 * _hj_za * ia[ax] * wa)

func _hj_step(st: PhysicsDirectBodyState3D, T: Transform3D, lp: Vector3, grip_now: Vector3, grip_want: Vector3, com: Vector3,
		grav: Vector3, fmax: float, tmax: float, delta: float, pl) -> void:
	if not PhysSafe.good([T, grip_now, grip_want, com], "prop.gd:_hj_step"): hold_nan_ticks += 1; return   # (nanguard-1124) before _hj_aim/_hj_v store it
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
		st.linear_velocity += PhysSafe.vel(dv, "prop.gd:_hj_step"); st.angular_velocity += PhysSafe.vel(dw, "prop.gd:_hj_step")
	_hj_dR_prev = dR; _hj_dR_ok = dR_ok                             # (only CHANGES are added: whatever I carried before stays)
	if not aim.is_equal_approx(_hj_aim) and _hj_aim_t < _hj_t:      # a new hand pose: its velocity since the last one
		var dtc := _hj_t - _hj_aim_t
		var v_prev := _hj_v
		_hj_v = (aim.origin - _hj_aim.origin) / dtc if dtc <= 0.1 else Vector3.ZERO     # (from rest: no lead on the first)
		if hj_leadcap and _hj_v.length() > v_prev.length():             # speeding up: no faster than a hand can (see HJ_ACC_MAX)
			_hj_v = _hj_v.limit_length(minf(v_prev.length() + HJ_ACC_MAX * dtc, HJ_V_MAX))
		_hj_w = _rotvec((aim.basis * _hj_aim.basis.inverse()).orthonormalized()) / dtc if dtc <= 0.1 else Vector3.ZERO
		_hj_aim = aim; _hj_aim_t = _hj_t; _hj_dtc = dtc
	# where the hand will be at the END of this step — but a pose that stays put past ~1.5 of its usual interval means the
	# hand STOPPED: no lead (dead-reckoning on after a grab's one-tick jump left the anchor 0.8 m off a still hand: the crate
	# was pulled away and slipped out)
	var since := _hj_t - _hj_aim_t
	if since > 1.5 * _hj_dtc + 0.5 * delta: _hj_v = Vector3.ZERO; _hj_w = Vector3.ZERO
	var h := minf(since + delta, HJ_LEAD_MAX)
	if hj_leadcap and _hj_dtc > 0.0: h = minf(h, minf(maxf(_hj_dtc, delta), maxf(HJ_H_MAX, delta)))   # ≤ one pose interval, ≤ 1/45 s
	var lead := Transform3D((Basis(_hj_w.normalized(), _hj_w.length() * h) if _hj_w.length() > 1e-6 else Basis()) * aim.basis,
		aim.origin + _hj_v * h)
	lead = R * lead                                                  # back to world (the rig has already moved this tick)
	# (DK-126 END-LIFT) while engaged, the hand holds the GRIP where it is and the rest PIVOTS: my centre's target is where the
	# grip target puts it IN MY CURRENT POSE (not the hand's), and the wrist follows the pivot instead of fighting it — a couch
	# end held at the hand, its far end on the floor, tilts about the far feet (the old target put the CENTRE at the hand's
	# height: the end overshot 2×). Smoothed on/off (_hj_lk) so a lever flicker never steps the anchor.
	if hj_end_lift and _hj_lk > 0.0:
		var cur := global_basis.orthonormalized()
		var grip_tgt := lead.origin + lead.basis * (lp - cl)
		lead.origin = lead.origin.lerp(grip_tgt - cur * (lp - cl), _hj_lk)
		# the wrist lets go of the PIVOT and the SWING but keeps the ROLL about the line from the grounded contacts to the grip
		# (coop_drive's spread rule): fully free, a tall armchair held at one top end toppled sideways round that line (52–65°,
		# couch_end E9); a 2 % pull back to the hand's yaw had crept the far feet round the grip (E4) ⇒ engaged = exactly this
		var want := cur
		var la := grip_now - _hj_pivot
		if _hj_pivot_ok and la.length() > 0.1:
			var ax := la.normalized()
			var werr := _rotvec((lead.basis.orthonormalized() * cur.inverse()).orthonormalized())   # cur → the hand's pose
			var roll := werr.dot(ax)
			if absf(roll) > 1e-5: want = Basis(ax, roll) * cur
		lead.basis = lead.basis.orthonormalized().slerp(want.orthonormalized(), smoothstep(0.0, 0.6, _hj_lk))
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
			var w0 := TAU * HJ_HZ * _lag_k * _hj_wl; var a0 := 2.0 * _hj_zl * w0 * delta + w0 * w0 * delta * delta
			var f0 := maxf(mass, 0.01) * w0 * w0 * (lead.origin - com) / (1.0 + a0)    # the spring wound to the hand's target, + the lift
			if (f0 - maxf(mass, 0.01) * grav).length() <= fmax:
				lead.origin = com + (lead.origin - com).normalized() * hj_press_d
	# (nanguard-1124) last line before the hand's KINEMATIC ANCHOR moves: a joint drags its partner NaN with no force call at all
	if not PhysSafe.good([lead, com], "prop.gd:_hj_step anchor"): hold_nan_ticks += 1; return
	var from := _hj_set; _hj_set = lead
	ps.body_set_state(_hj_anchor, PhysicsServer3D.BODY_STATE_TRANSFORM, lead)
	# what the springs are about to do this step (start-of-step error, anchor's velocity over the step) — for the strength cap.
	# Jolt solves a spring IMPLICITLY: over a step it delivers the explicit k·x + c·v divided by (1 + c·dt/m + k·dt²/m) =
	# (1 + a) — at 15 Hz / 90 Hz a ≈ 3.2, so ¼ of the explicit figure (capping on the explicit one over-throttled heavy
	# things). λ = the old law's limit_length fraction of (spring + lift); the gains that make the implicit spring deliver
	# λ of its full force: s / (1 + s·a) = λ / (1 + a)  ⇒  s = λ / (1 + a·(1 − λ))
	var w := TAU * HJ_HZ * _lag_k * _hj_wl; var m := maxf(mass, 0.01)   # (finish6a: × the multiplier stack's √M — linear)
	var wa := TAU * HJ_HZ * _lag_k * _hj_wa                            # (… and angular)
	var a_imp := 2.0 * _hj_za * wa * delta + wa * wa * delta * delta  # (angular)
	var a_l := 2.0 * _hj_zl * w * delta + w * w * delta * delta        # (linear: the load's extra damping, body6a-1114)
	var f_s := m * (w * w * (from.origin - com) + 2.0 * _hj_zl * w * ((lead.origin - from.origin) / delta - linear_velocity)) / (1.0 + a_l)
	var ff := -m * grav                                              # the lift
	# (DK-126 END-LIFT) the floor carries my far end: the hand's spring (at the grip, via the lever) carries only the end's share —
	# a full-weight feed-forward at my centre would heave the whole thing (and flip the spring to pulling DOWN, unhooking the lever)
	if hj_end_lift: ff *= 1.0 - _hj_lk
	# (fix6alive-1115, PINNED CAP) resting on a SURFACE (pressed down on it by my own weight) I can't move away from the spring, so
	# Jolt's implicit spring delivers its FULL k·x, not the free-body k·x/(1 + a) the cap assumed: just over your lift the
	# spring then added up to (1 + a)/(1 + a(1 − λ)) ≈ 3× its share and the strength rule LEAKED — live 6A: an 85 kg crate
	# (1.09× the two-hand lift) came up 5–7 cm (xr/carry X2), one hand at 1.05× lifted 0.35 m (unit body6a K3). The support
	# hand had the same leak, fixed in 11d1c62 the same way. Supported ⇒ cap on the full spring and give the spring exactly λ of
	# it; in the air (nothing under me) the free-body law is unchanged. ON by default since carrylift-1123: IRIS_HJ_PINCAP=0 = off (unit: 1.09× 0.034 → 0.024 m).
	# (fix6alive-1115, unit trace) not only on a floor: HOVERING at the hand (v ≈ 0, gap 4 mm) the spring is in EQUILIBRIUM and
	# delivers k·x too — one hand at 1.05× its lift was held up in the air at λ 0.88 (|f| 341 N vs a 301 N cap). So the cap
	# always judges the full spring; λ = 1 (under your strength) is unchanged
	var pinned := hj_pin_cap
	hj_pinned = pinned
	if pinned: f_s *= 1.0 + a_l
	var f_want := f_s + ff
	var lam_f := minf(1.0, fmax / maxf(f_want.length(), 1e-6))
	var f_out := ff * lam_f                                          # the explicit part (the lift, or the directional remainder)
	if HandPhys.dirstr:
		# (body6a-1114, BONELAB muscles) DIRECTIONAL STRENGTH: fmax is the LIFT; push/pull ≈ 3.8–4×, press down 1.33×, side 1×, each
		# component clamped in the holder's shoulder frame. The spring keeps its direction (one gain: the largest k that fits the
		# box); the explicit force carries the rest of the per-component clamp, so a shove keeps its lift and vice versa
		var mb := HandPhys.muscle_basis(_hold_facing(pl))
		var f_c := HandPhys.muscle_clamp(f_want, mb, fmax)
		lam_f = HandPhys.muscle_fit(f_want, mb, fmax)
		f_out = f_c - f_s * lam_f
	if hj_end_lift and _hj_lk > 0.0:
		# (int6a merge, couch_end E4) while a surface carries my far end, the END-LIFT law owns the hold: blend back to the plain
		# lift cap by _hj_lk. The muscle clamp's 4× push/pull remainder acts at my CENTRE (f_out), so with an end on the floor it
		# dragged the grounded end along (E4: far edge 0.43 m vs 0.01 m on 5B; IRIS_DIRSTR=0 passed). Free holds: unchanged.
		var lam_plain := minf(1.0, fmax / maxf(f_want.length(), 1e-6))
		lam_f = lerpf(lam_f, lam_plain, _hj_lk); f_out = f_out.lerp(ff * lam_plain, _hj_lk)
	hold_dir_k = lam_f
	var il: Basis = bi.inverse() * st.inverse_inertia_tensor.inverse() * bi      # inertia in my frame (the joint's axes)
	var ia := Vector3(maxf(il.x.x, 1e-7), maxf(il.y.y, 1e-7), maxf(il.z.z, 1e-7))
	var werr := _rotvec(from.basis * bi.inverse())
	var w_anc := _rotvec(lead.basis * from.basis.inverse()) / delta
	var tau_s := bi * (ia * (bi.inverse() * (wa * wa * werr + 2.0 * _hj_za * wa * (w_anc - angular_velocity)))) / (1.0 + a_imp)
	# gravity's torque about the GRIP for the part of the weight the hand carries (the old law's tau_g × k_lift), and the
	# wrist feeding forward against it within its limit
	var tau_g := (com - grip_now).cross(m * grav) * lam_f
	var tau_want := tau_s - tau_g
	var yk := _hj_setdown_k(st, grav, fmax, delta)
	# (carrylift-1123) …the wrist yields to the floor only while the hand GUIDES me down, not while it PULLS UP above my grip: a heavy crate
	# held at two points ~7 cm off its centre (xr/carry X2, 85 kg) with the hands raised 0.35 m — the floor carrying ~58 % ⇒ the wrist
	# yielded to 0.45× (41 N·m), less than the 53 N·m roll of the off-centre pull, and the crate rocked onto an edge (16.9°, centre +5.1 cm;
	# IRIS_HJ_SETDOWN=0: 3.0°, +1.1 cm). A set-down never has the hand ABOVE the grip. Blend: full wrist by HJ_YIELD_LIFT_HI of lift-gap
	# (carrylift-1123, xr/strength A/B) ONLY for two hands AROUND my centre: one hand at one side of a box is an END-lift (DK-126) and its
	# yield is part of that law — the full wrist there made the one-hand ×1.15 tip stronger (xr/strength 61/7; this gate off: 67/1)
	if hj_yield_lift and yk < 1.0 and grav.length() > 1e-3 and hands_bracket(grip_now, com, -grav.normalized()):
		var lg := (grip_want - grip_now).dot(-grav.normalized())
		yk = lerpf(yk, 1.0, smoothstep(HJ_YIELD_LIFT_LO, HJ_YIELD_LIFT_HI, lg))
		# …and while the hands STRAIN to lift it (the strength cap binds, the demand points up): a thing over your lift sitting on the floor
		# with your hands at its middle is no set-down either — the feed-forward makes it near-weightless and a yielded wrist let the
		# grips' 7 cm offset roll it 12–20° BEFORE the raise (unit carrylift_unit, the return phase). A set-down of something you can carry
		# isn't strength-capped (λ = 1): unchanged
		if f_want.dot(-grav.normalized()) > 0.0: yk = lerpf(yk, 1.0, clampf((1.0 - lam_f) / HJ_YIELD_SAT, 0.0, 1.0))
		hj_yield = yk
	var lam_t: float
	if yk < 1.0:
		# SET-DOWN: the floor holds part of a HEAVY thing ⇒ the wrist guides instead of locking. Pressed on the floor the body
		# can't move away from the spring, so the implicit spring delivers its full k·θ (not the free-body ÷(1 + a)): the cap is
		# judged on that, at the yielded wrist limit
		lam_t = minf(1.0, tmax * yk / maxf((tau_s * (1.0 + a_imp) - tau_g).length(), 1e-6))
	else:
		lam_t = minf(1.0, tmax / maxf(tau_want.length(), 1e-6))
	_hj_gains(Vector2(lam_f if pinned else lam_f / (1.0 + a_l * (1.0 - lam_f)), lam_t / (1.0 + a_imp * (1.0 - lam_t)) * _af_rot_k), ia)
	PhysSafe.force(self, f_out, "prop.gd:_hj_step")
	PhysSafe.torque(self, tau_g - tau_g * lam_t, "prop.gd:_hj_step")
	# (DK-126 END-LIFT, rest5b-1114) the spring's share of the pull acts AT THE GRIP while something else carries part of me
	# (int6a merge: the WHOLE applied pull is f_s·λ + f_out — = (f_s + ff)·λ without body6a's directional strength, the
	# per-component muscle clamp's output with it)
	var f_applied := f_s * lam_f + f_out
	# (fix6alive2-1115, X2) TWO HANDS = TWO LEVERS: my joint pulls at my CENTRE (its anchor sits there, 11-02) but it stands for
	# the DOMINANT hand at its grip, while the support spring pulls at ITS grip. Uncompensated, a symmetric two-hand lift was one
	# force at the centre + one 0.25 m out: a torque that tipped an 85 kg crate (1.05–1.09× the two-hand lift) onto its edge and
	# its centre came up 4–8 cm (xr/carry X2, unit body6a K3; centred grips: 0.000 m) — the wrist cap was spending itself on a
	# lever a real hand never has. A real hand pulls WHERE IT HOLDS (BONELAB: each hand's joint is at its grip, research
	# bonelab_bas_physics_internals §2.5): with the support joint live, my delivered pull gets its lever (grip − centre) × f.
	# Delivered = the pinned/equilibrium law (s·k·x + the explicit part): what the spring gives a held, near-still thing.
	# IRIS_SH_LEVER=0 = off (A/B)
	# (fu-1115, xr/furniture FU1/FU2) …but ONLY the part of my pull that MIRRORS the support hand's: the main joint also carries
	# the whole lift feed-forward (−m·g, at my centre, where it belongs — the wrist law already charges its lever about the grip).
	# Levered whole, a 47 kg couch held at its back (grips ~0.7 m apart, well under the two-hand lift, the support spring nearly
	# slack) got the FULL weight's lever at one end: ~300 N·m of roll against an 88 N·m wrist ⇒ the couch twisted up and was
	# FLUNG 1.2 m out of both hands (FU2), and a one-hand lift leaked. The dominant hand pulls at its grip as much as the support
	# hand pulls at its own (its last-tick delivered k·x, ≤ my delivered pull); the rest stays at my centre. Symmetric grips ⇒
	# the two levers cancel exactly (the X2 tip), a slack support spring ⇒ no lever at all (the couch)
	if hj_sh_lever and _sh_joint.is_valid() and not (hj_end_lift and _hj_lk > 0.0):
		var s_x := lam_f if pinned else lam_f / (1.0 + a_l * (1.0 - lam_f))
		var f_del := f_s * (1.0 if pinned else 1.0 + a_l) * s_x + f_out
		# …and only while the STRENGTH CAP binds (λ_f < 1, ramped over 1 → 0.95): that's where the X2 tip lived (pinned over the
		# lift, the support spring delivering its full k·x). Under your lift the main joint carries the load at my centre and the
		# support spring only trims — Jolt's implicit spring then delivers k·x/(1 + a), so mirroring k·x over-levered ~4× and a
		# couch lifted clear in two hands at its mid-height rolled 17–31° (no lever: 0.6°; unit probe fu-1115)
		var mk := clampf((1.0 - lam_f) / 0.05, 0.0, 1.0) if hj_sh_mirror else 1.0
		hj_sh_tau = (grip_now - com).cross(_sh_f.limit_length(f_del.length()) * mk if hj_sh_mirror else f_del)
		PhysSafe.torque(self, hj_sh_tau, "prop.gd:_hj_step")
	else: hj_sh_tau = Vector3.ZERO
	if hj_end_lift:
		PhysSafe.torque(self, _hj_end_lever(st, grip_now, com, f_s * lam_f, grav, delta, f_applied, fmax), "prop.gd:_hj_step")
		_hj_lk = move_toward(_hj_lk, hj_lever, delta * (HJ_LIFT_ON if hj_lever > _hj_lk else HJ_LIFT_OFF))
	_hold_dv = f_applied / m * delta                                # Impacts subtracts my own hold push (#12)
	hold_gap = (grip_want - grip_now).length()
	_ct = {"f_s": f_s, "ff": ff, "f_out": f_out, "lam_f": lam_f, "lam_t": lam_t, "pinned": pinned, "a_l": a_l,
		"s_x": lam_f if pinned else lam_f / (1.0 + a_l * (1.0 - lam_f)), "anc": lead.origin - com, "grip": grip_now - com, "want": grip_want - grip_now}
	if _hj_debug:
		print("[hj] f%d %s gap %.3f v %.2f anchor_v %.2f |f| %.0f/%.0f N λf %.3f λt %.3f contacts %d lead_v %.2f dtc %.4f since %.4f h %.4f ahead %.3f aim_y %.3f" % [Engine.get_physics_frames(), prop_id, hold_gap,
			linear_velocity.length(), (lead.origin - from.origin).length() / delta, f_want.length(), fmax, lam_f, lam_t, st.get_contact_count(),
			_hj_v.length(), _hj_dtc, since, h, (lead.origin - (R * aim).origin).length(), (R * aim).origin.y])
		print("[hjt] f%d %s tau_g %.0f tau_s %.0f tmax %.0f grip-com %s tilt %.1f w %s anc-com %s" % [Engine.get_physics_frames(), prop_id, tau_g.length(), tau_s.length(), tmax,
			str((grip_now - com).snapped(Vector3.ONE * 0.001)), rad_to_deg(acos(clampf(global_basis.orthonormalized().y.y, -1.0, 1.0))),
			str(angular_velocity.snapped(Vector3.ONE * 0.01)), str((lead.origin - com).snapped(Vector3.ONE * 0.001))])
	var sat: float = max(f_want.length() / max(fmax, 1.0), tau_want.length() / max(tmax, 0.01))
	strain = clamp((sat - 0.85) / 0.15, 0.0, 1.0)
	if _endure_tick(st, delta): return
	_slip_t = _slip_t + delta if hold_gap > SLIP_M else 0.0
	if _slip_t > SLIP_S:
		_slip_t = 0.0
		drop()
		if pl and pl.has_method("show_notice"): pl.show_notice("it slipped out of your grip")

## ── END-LIFT = FORCE AT THE GRIP, PIVOT ON WHAT'S GROUNDED (rest5b-1114, DK-126 — Zeke 11-13 in VR: both hands lift ONE end of
## the couch, it swings round its grounded end like a radius, the far legs stay planted and drag only past friction; CLASS rule:
## every grabbable thing, not a couch special case) ──
## The hand joint's spring pulls at my CENTRE OF MASS (its anchor sits there by design, 11-02). In free hand that's fine — the
## wrist law above adds gravity's lever about the grip. But with my far end on the floor the spring winds up (the floor holds my
## far end back, the grip lags the hand), λ_f collapses onto the spring and the whole hand force went in at the centre: a 47 kg
## couch end needing 231 N did NOT rise under 314 N of hand (massrule-1113, measured). A real hand pulls where it holds: the
## spring's delivered share f·λ gets its lever about my centre, (grip − com) × f — the same as moving that force to the grip
## (BONELAB's grip joint IS at the grip, research/bonelab_bas_physics_internals_2026-11-13 §2.5) — and Jolt's contacts make
## the grounded end the pivot and its friction the drag.
## Engaged only while a surface carries part of my weight (the contact impulses' upward share, ≥ HJ_LIFT_SUP_LO … full by
## HJ_LIFT_SUP_HI) AND the hand carries some of it UP (the spring's upward pull ≥ ~10 % of my weight; a set-down — hand easing down —
## keeps the setdown-1111 law exactly: the lever would pin a crate's edge against its pivot, massrule's D1 fail). In the air /
## light things resting nowhere: exactly as before. IRIS_HJ_END_LIFT=0 = off (A/B).
static var hj_end_lift := OS.get_environment("IRIS_HJ_END_LIFT") != "0"
## (fix6alive-1115) the PINNED CAP (see _hj_step): a held thing resting on a surface caps its spring on the FULL k·x. IRIS_HJ_PINCAP=1 = on (default off)
## (carrylift-1123) ON BY DEFAULT now: xr/carry X2's force trace (IRIS_CARRY_TRACE) caught an 85 kg crate (1.09× the 765 N two-hand cap)
## HOVERING 6 cm up with zero floor impulse — both springs at their free-body caps (≈ 768 N delivered) PLUS the main joint's explicit lift
## λ·m·g (≈ 66 N) on top = 834 N, its whole weight. Judged on the full spring the delivered total is ≤ the cap (unit carrylift_unit C2).
## IRIS_HJ_PINCAP=0 = the old free-body judgement (A/B)
static var hj_pin_cap := OS.get_environment("IRIS_HJ_PINCAP") != "0"
## (fix6alive2-1115, X2) TWO HANDS = TWO LEVERS (see _hj_step): with the support joint live, my joint's pull gets the dominant grip's lever
static var hj_sh_lever := OS.get_environment("IRIS_SH_LEVER") != "0"
var hj_sh_tau := Vector3.ZERO             ## (tests) this tick's dominant-grip lever torque
## (fu-1115) the dominant lever carries only the support hand's mirror (see _hj_step); IRIS_SH_MIRROR=0 = the whole pull (f5a4c50)
static var hj_sh_mirror := OS.get_environment("IRIS_SH_MIRROR") != "0"
var hj_pinned := false                    ## (tests) this tick the pinned cap applied
## something UNDER me carries me: a contact below my centre of mass whose normal points up (a floor, a table — not a hand on a side)
func _hj_supported(st: PhysicsDirectBodyState3D, com: Vector3) -> bool:
	if max_contacts_reported < 4:
		if not Impacts.reporting(self): Impacts.set_reporting(self, true)
		max_contacts_reported = 8
	for i in st.get_contact_count():
		var n := st.get_contact_local_normal(i)
		if absf(n.y) < 0.6: continue
		if st.get_contact_local_position(i).y > com.y - 0.02: continue
		var o = st.get_contact_collider_object(i)
		if o is CollisionObject3D and ((o as CollisionObject3D).collision_layer & (Layers.MY_HANDS | Layers.REMOTE_HAND | Layers.OWN_ARMS)) != 0: continue
		return true
	return false
static var hj_lever_h := float(OS.get_environment("IRIS_HJ_LEVER_H")) if OS.get_environment("IRIS_HJ_LEVER_H") != "" else 0.5   ## the SIDEWAYS pull's share at the grip: 0.5 = the arc swing's geometry (couch_end E4: yaw 19.8° for 19.7°, far edge 1 mm; 1.0 over-yawed 29°, 0 slid 13 cm)
const HJ_LIFT_SUP_LO := 0.05              ## supported share of my weight where the grip lever starts …
const HJ_LIFT_SUP_HI := 0.2               ## … and is full
const HJ_LIFT_ARM := 0.1                  ## the centre's lever from the pivot ≥ this × the grip's (a real fulcrum, not a ball)
var hj_lever := 0.0                       ## this tick's end-lift factor (0 = off … 1 = the full grip lever; tests / debug)
var _hj_lk := 0.0                         ## …smoothed: how far the anchor's target has moved to "grip at the hand, pose free"
var _hj_pivot := Vector3.ZERO             ## the floor contacts farthest from the grip (world) — the end-lift's pivot
var _hj_pivot_ok := false
const HJ_LIFT_ON := 6.0                   ## /s the smoothed factor rises …
const HJ_LIFT_OFF := 2.0                  ## … and falls
func _hj_end_lever(st: PhysicsDirectBodyState3D, grip_now: Vector3, com: Vector3, f_hand: Vector3, grav: Vector3, delta: float, f_all := Vector3.ZERO, fmax := INF) -> Vector3:
	hj_lever = 0.0
	var gl := grav.length()
	if st.get_contact_count() == 0 or gl < 1e-3 or delta <= 0.0: return Vector3.ZERO
	var up := -grav / gl
	# engaged by the hand's WHOLE upward pull (spring + the weight feed-forward): strong hands lift through the feed-forward
	# and the spring alone never pulled up — the real 47 kg couch with two hands then rose 2× the hand (couch_end E9)
	var lift := maxf(f_all.dot(up), f_hand.dot(up))               # N the hand carries UP (holding an end = its share)
	var on := _hj_lk > 0.5                                         # (hysteresis) engaged: a thing tilted to its BALANCE point bears
	var mg := maxf(mass, 0.01) * gl                                # ~nothing on the hand — it stays on while the hand isn't pressing
	if (lift <= 0.0 and not on) or lift < -0.15 * mg: return Vector3.ZERO   # down hard (a set-down: the old law). The wardrobe, E6
	var support := 0.0
	var floor_pts := []
	for i in st.get_contact_count():                               # FLOOR-like contacts only (normal within 60° of up): a wall's
		if absf(st.get_contact_local_normal(i).dot(up)) >= 0.5:    # friction holding a pressed crate up isn't ground (setdown D7)
			support += st.get_contact_impulse(i).dot(up)
			floor_pts.append(st.get_contact_local_position(i))     # (global position)
	# the PIVOT = the floor contacts FARTHEST from the grip (within 15 cm of the farthest): the fulcrum once the near side comes
	# up. (The average of all of them sat under the centre of a thing resting flat: no lever ⇒ the gate never opened before the
	# old law had heaved it — the 80 kg wardrobe, E6.) A ball's one contact is under its centre either way.
	var far_d := -1.0
	for q in floor_pts:
		var h: Vector3 = q - grip_now; h -= up * h.dot(up); far_d = maxf(far_d, h.length())
	var pv := Vector3.ZERO; var pn := 0
	for q in floor_pts:
		var h: Vector3 = q - grip_now; h -= up * h.dot(up)
		if h.length() >= far_d - 0.15: pv += q; pn += 1
	if pn > 0: _hj_pivot = pv / pn; _hj_pivot_ok = true
	var sup := maxf(support, 0.0) / delta / gl / maxf(mass, 0.01)
	# (carrylift-1123) TWO HANDS AROUND MY CENTRE = A WHOLE LIFT, NOT AN END-LIFT: the end-lift law assumes a GROUNDED far end beyond my
	# centre. Both hands on opposite faces of a crate (xr/carry X2) have no such end — but the law engaged anyway (the floor held most of
	# the weight while the hands came back to the crate's middle), moved only the main spring's share out to the DOMINANT grip and shut
	# the support hand's mirror lever off: an unbalanced torque that levered an 85 kg crate (over the two-hand lift) onto one edge and
	# up to 105° (centre +17 cm) — the strength rule was never broken, the crate was TIPPED. Gate: the two grips' centroid lies over my
	# centre (horizontally, within max(HJ_BRACKET_M, HJ_BRACKET_K × the hands' spread)) ⇒ no end-lift. A couch held at its back corners
	# (centroid 0.42 m behind its centre) or lifted at one end by both hands is unchanged. IRIS_HJ_BRACKET=0 = off (A/B)
	if hj_bracket and hands_bracket(grip_now, com, up): return Vector3.ZERO
	# THE END'S LIFT GATE (coop_drive / props.gd's, per end): a FULCRUM behind my centre — the centre's lever from the pivot along
	# the grip's direction ≥ HJ_LIFT_ARM of the grip's (a ball's contact is under its centre: pulled at its side it only ROLLED,
	# xr/heavy K3b 0.075 m/s, mp/coop4's lesson) — and that END's load m·g·arm/reach within the hands (a 136 kg sectional's end,
	# 667 N, under ONE hand's 314 N: no turning it either). Shut ⇒ the old law, exactly.
	if not _hj_pivot_ok: return Vector3.ZERO
	var dg := grip_now - _hj_pivot; dg -= up * dg.dot(up)
	var reach := dg.length()
	if reach < 0.1: return Vector3.ZERO
	var dc := com - _hj_pivot; dc -= up * dc.dot(up)
	var arm := dc.dot(dg / reach)
	# (hysteresis: engaging needs the fulcrum; once ON it stays through a BALANCE point — an 80 kg wardrobe tilted up by its top
	# corner reaches its centre-over-the-edge at ~32°: shutting there fell back to the old law and heaved it off the floor, E6)
	var arm_min := -0.5 * reach if _hj_lk > 0.5 else HJ_LIFT_ARM * reach
	if arm < arm_min or maxf(mass, 0.01) * gl * maxf(arm, 0.0) / reach > fmax: return Vector3.ZERO
	hj_lever = smoothstep(HJ_LIFT_SUP_LO * (0.0 if on else 1.0), HJ_LIFT_SUP_HI, sup + (HJ_LIFT_SUP_HI if on else 0.0)) * (1.0 if on else smoothstep(0.0, 0.1 * mg, lift))
	if hj_lever <= 0.0: return Vector3.ZERO
	var fv := f_hand.dot(up)                                       # the spring's lift → its lever in full …
	var f_h := f_hand - up * fv                                    # … the sideways part: only a share of it at the grip (HJ_LEVER_H)
	return (grip_now - com).cross(up * fv + f_h * hj_lever_h) * hj_lever

static var hj_bracket := OS.get_environment("IRIS_HJ_BRACKET") != "0"
const HJ_BRACKET_M := 0.1                 ## the grips' centroid within this of my centre (horizontally) …
const HJ_BRACKET_K := 0.2                 ## … or within this × the hands' spread ⇒ both hands hold me AROUND my centre
## (carrylift-1123) both hands hold me around my centre (the support joint is live and the two grips' centroid sits over my centre of
## mass) — a whole lift: nothing of me is "the far end" for the end-lift law
func hands_bracket(grip_now: Vector3, com: Vector3, up := Vector3.UP) -> bool:
	if not _sh_joint.is_valid() or not _sh_lp.is_finite(): return false
	var sg: Vector3 = global_transform * _sh_lp
	var ab := sg - grip_now; ab -= up * ab.dot(up)
	var off := (grip_now + sg) * 0.5 - com; off -= up * off.dot(up)
	return off.length() <= maxf(HJ_BRACKET_M, HJ_BRACKET_K * ab.length())

## ── HEAVY SET-DOWN = PHYSICS (setdown-1111, list VR-249; Zeke 11-10 "when not in the test it should settle based off physics") ──
## A heavy crate grabbed at an angle and lowered onto its edge stayed at that angle: the hand joint's angular spring is 15 Hz on
## the crate's own inertia (tens of kN·m/rad) and its strength cap was judged on the FREE-body response — against the floor it was
## a rigid lock (tipcrate-1110: 33° → 27° in 3 s). The physics-hand rigs this follows drive the hold with a FORCE-/TORQUE-LIMITED
## PD drive, not a lock (HurricaneVR docs "PD strength": max force/torque per hand; Skydance, Walking Dead S&S, UE tech blog
## 2020-04-24: grip PID strength scaled by the held thing's moment of inertia) — so a contact torque past the limit turns the
## held thing. BONELAB / Blade & Sorcery / H3VR feel the same way in play, but their internals aren't public (searched 11-11: no
## source). Here: while the floor/a surface CARRIES part of a heavy thing's weight (Strength.carried_kg —
## upward support only: pressing it into a wall doesn't loosen your wrist), the wrist torque limit falls with that share, down to
## HJ_SETDOWN_MIN of it — the hand guides, the contact turns it. The position grip is untouched (lift it and it comes with you),
## light things (< HJ_HEAVY_LO of your lift) are exactly as before (rigid in the hand), released = no drive at all (_hj_free).
## IRIS_HJ_SETDOWN=0 ⇒ the old rigid wrist (A/B).
static var hj_setdown := OS.get_environment("IRIS_HJ_SETDOWN") != "0"
const HJ_HEAVY_LO := 0.3                  ## weight / your lift (the hold's fmax) below this = light: no yield
const HJ_HEAVY_HI := 0.6                  ## … at/above this = fully heavy
const HJ_SETDOWN_MIN := 0.1               ## the wrist limit × this when the floor carries ALL of a fully heavy thing
var hj_yield := 1.0                       ## this tick's wrist factor (1 = full; read by tests / debug)
## (carrylift-1123) the hand pulling UP this far above my grip ⇒ not a set-down: the wrist stays full (IRIS_HJ_YIELD_LIFT=0 = off)
static var hj_yield_lift := OS.get_environment("IRIS_HJ_YIELD_LIFT") != "0"
const HJ_YIELD_LIFT_LO := 0.02            ## m — below this lift-gap the set-down yield is untouched …
const HJ_YIELD_LIFT_HI := 0.06            ## … at/above it the wrist is full
const HJ_YIELD_SAT := 0.1                 ## (1 − λ_f) at which a strength-capped upward hold has its full wrist
func _hj_setdown_k(st: PhysicsDirectBodyState3D, grav: Vector3, fmax: float, delta: float) -> float:
	hj_yield = 1.0
	if not hj_setdown or st.get_contact_count() == 0 or fmax <= 0.0: return 1.0
	var hv := clampf((mass * grav.length() / fmax - HJ_HEAVY_LO) / (HJ_HEAVY_HI - HJ_HEAVY_LO), 0.0, 1.0)
	if hv <= 0.0: return 1.0
	# the share of my weight a surface holds up — Strength.carried_kg's sum, inline (no autoload needed: headless units)
	var gl := grav.length()
	if gl < 1e-3 or delta <= 0.0: return 1.0
	var support := 0.0
	for i in st.get_contact_count(): support += st.get_contact_impulse(i).dot(-grav / gl)
	var sup := maxf(support, 0.0) / delta / gl / maxf(mass, 0.01)
	hj_yield = 1.0 - hv * clampf(sup, 0.0, 1.0) * (1.0 - HJ_SETDOWN_MIN)
	return hj_yield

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
			"prism":                                             # (props-1105) a convex outline in the part's XZ (pt.pts),
				var poly := PackedVector2Array(pt.pts)           #   pt.s.y tall: a boat's POINTED bow floor (a box left two
				mi.mesh = prism_mesh(poly, sz.y)                 #   triangle holes where the hull tapers — Zeke 10-29/11-04)
				var sh := ConvexPolygonShape3D.new(); var cp := PackedVector3Array()
				for q in poly: cp.append(Vector3(q.x, -sz.y * 0.5, q.y)); cp.append(Vector3(q.x, sz.y * 0.5, q.y))
				sh.points = cp; cs.shape = sh if _HullCheck.ok(cp) else _hull_fallback(cp, "%s part prism" % prop_id); vol = prism_area(poly) * sz.y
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
		fr += fric_of(mname) * kg; bo += ((ppm.bounce * (-1.0 if ppm.absorbent else 1.0)) if ppm else 0.05) * kg
	mass = max(total, 0.02)
	set_meta("rule_kg", total)                                  # (DK-96) what the rule (each part's density × volume) gives — the audit compares
	if mass_kg > 0.0: mass = mass_kg                             # (11-04) a real-world mass wins here too (the city kart); centre of mass stays the parts'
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
	picked_up.connect(func(_p): Props.on_picked_up(self))
	grabbed.connect(func(_p, by): Props.on_hand_grabbed(self, by))
	dropped.connect(func(_p): Props.local_dropped(self))
	grabbed.connect(func(_p, _by): _weigh_grab.call_deferred())

## (props-1105) a part "prism": the convex outline `poly` (x, z) extruded h tall about y = 0 — top, bottom and sides, outward
## faces (Godot's front faces wind clockwise as seen: each triangle is checked against its outward normal), planar UVs
static func prism_area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size(): a += poly[i].cross(poly[(i + 1) % poly.size()])
	return absf(a) * 0.5

static func prism_mesh(poly: PackedVector2Array, h: float) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := func(a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
		if (c - a).cross(b - a).dot(n) < 0.0: var t := b; b = c; c = t; var tu := ub; ub = uc; uc = tu
		for v in [[a, ua], [b, ub], [c, uc]]: st.set_normal(n); st.set_uv(v[1]); st.add_vertex(v[0])
	var ctr := Vector2.ZERO
	for q in poly: ctr += q
	ctr /= maxf(poly.size(), 1)
	var y0 := -h * 0.5; var y1 := h * 0.5
	for i in poly.size():
		var a: Vector2 = poly[i]; var b: Vector2 = poly[(i + 1) % poly.size()]
		tri.call(Vector3(ctr.x, y1, ctr.y), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), Vector3.UP, ctr * 4.0, a * 4.0, b * 4.0)
		tri.call(Vector3(ctr.x, y0, ctr.y), Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3.DOWN, ctr * 4.0, a * 4.0, b * 4.0)
		var e := b - a; var out := Vector3(e.y, 0, -e.x).normalized()
		if out.dot(Vector3(a.x - ctr.x, 0, a.y - ctr.y)) < 0.0: out = -out
		var L := e.length() * 4.0
		tri.call(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), out, Vector2(0, 0), Vector2(L, 0), Vector2(L, h * 4.0))
		tri.call(Vector3(a.x, y0, a.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), out, Vector2(0, 0), Vector2(L, h * 4.0), Vector2(0, h * 4.0))
	return st.commit()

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
	var box_min_vol := 0.0
	if model_collider == "boxes":                                       # (g7a) the smallest piece worth a box: 3 % of the biggest
		for mi in all_mi:
			if mi.mesh == null or str(mi.name) in BOX_SKIP: continue
			if not proxies.is_empty() and not (mi in proxies): continue   # (rx7a) only the pieces that GET a box set the floor
			var sz: Vector3 = mi.mesh.get_aabb().size * (inv * mi.global_transform).basis.get_scale()
			box_min_vol = maxf(box_min_vol, sz.x * sz.y * sz.z * 0.03)
	for mi in all_mi:
		Solid.decor(mi)
		if mi.mesh == null: continue
		if model_collider == "boxes":                                   # (g7a-1115) ONE oriented BOX per mesh piece (BONELAB guns: 4–10 boxes)
			var bxf: Transform3D = inv * mi.global_transform; var bab: AABB = mi.mesh.get_aabb(); var bsc := bxf.basis.get_scale()
			var vb2: AABB = bxf * bab
			box = vb2 if first else box.merge(vb2); first = false
			var bsz: Vector3 = bab.size * bsc
			if str(mi.name) in BOX_SKIP or bsz.x * bsz.y * bsz.z < box_min_vol: continue
			# (rx7a-1116) COL_ PROXIES SUPERSEDE THE DRAWN MESHES here too, as in the hull path: the AR (COL_fore/receiver/stock + one
			# Frame mesh) also got a box round its WHOLE Frame (6.4 x 24.9 x 85 cm) — the charging knob lay inside it, so a free hand
			# stopped 5.65 cm short of a 5 cm-reach knob (xr/rifle P2; MEASURED: hull era 4.95 cm). Guard: g7a_guns_unit GA4.
			if not proxies.is_empty() and not (mi in proxies): continue
			var bsh := BoxShape3D.new(); bsh.size = Vector3(maxf(bsz.x, 0.01), maxf(bsz.y, 0.01), maxf(bsz.z, 0.01)); bsh.margin = 0.002
			var bcs := CollisionShape3D.new(); bcs.name = "Box_" + str(mi.name); bcs.shape = bsh
			bcs.transform = Transform3D(bxf.basis.orthonormalized(), bxf * bab.get_center())
			add_child(bcs); vol += bsz.x * bsz.y * bsz.z * 0.55
			continue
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
			var cs := CollisionShape3D.new(); cs.shape = hull if _HullCheck.ok(pts) else _hull_fallback(pts, "%s model piece" % prop_id)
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
	elif model_collider == "prims":                                    # (g7a-1115) AUTHORED primitives (B&S bow 7 capsules, arrow 3)
		vol = 0.0
		for pr in model_prims:
			var cs := CollisionShape3D.new()
			if pr.has("cap"):
				var a: Vector3 = pr.cap[0]; var b: Vector3 = pr.cap[1]; var r: float = float(pr.r)
				var cp := CapsuleShape3D.new(); cp.radius = r; cp.height = a.distance_to(b) + 2.0 * r; cs.shape = cp
				var y := (b - a).normalized(); var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
				cs.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
				vol += PI * r * r * a.distance_to(b)
			else:
				var bx := BoxShape3D.new(); bx.size = pr.box; cs.shape = bx; cs.position = pr.get("at", Vector3.ZERO)
				vol += (pr.box as Vector3).x * (pr.box as Vector3).y * (pr.box as Vector3).z
			add_child(cs)
	if hollow > 0.0: vol *= hollow
	mass = max(vol * dens_of(material_name), 0.05)
	if mass_kg > 0.0: mass = mass_kg
	if com_local.is_finite():
		center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = com_local
	if not mass_model.is_empty(): _apply_mass_model()
	if model_collider == "sphere": _hollow_inertia()
	if model_collider in ["sphere", "box"] or air_cd > 0.0: _aero()          # (g7a: not "boxes"/"prims" — those are held models, not balls/dice) (other models keep no drag: an AABB is a poor drag area for a blade)
	var pm := _phys_mat()
	if bounce >= 0.0: pm.bounce = bounce; pm.absorbent = false
	physics_material_override = pm
	picked_up.connect(func(_p): Props.on_picked_up(self))
	grabbed.connect(func(_p, by): Props.on_hand_grabbed(self, by))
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
		_roll_mu = Materials.roll_mu(material_name); _roll_r = size.x     # (DK-96: was keyed by the raw name — "rubber_natural" got 0.006)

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

## (hullfix-1113) a hull Jolt can't build (HullCheck.ok false: < 3 points, collinear, collapsed to a point) would leave the piece
## with NO collision ("jolt_shape is null") — it becomes a small box over the points' bounds instead (≥ 2 mm a side), loudly
static func _hull_fallback(pts: PackedVector3Array, what: String) -> ConvexPolygonShape3D:
	push_warning("[hull] ✗ %s: %s — its bounds' box instead" % [what, _HullCheck.why(pts)])
	var lo := Vector3.ZERO; var hi := Vector3.ZERO
	if not pts.is_empty():
		lo = pts[0]; hi = pts[0]
		for q in pts: lo = lo.min(q); hi = hi.max(q)
	var c := (lo + hi) * 0.5; var e := ((hi - lo) * 0.5).max(Vector3.ONE * 0.001)
	var box := PackedVector3Array()
	for k in 8: box.append(c + Vector3(e.x if k & 1 else -e.x, e.y if k & 2 else -e.y, e.z if k & 4 else -e.z))
	var sh := ConvexPolygonShape3D.new(); sh.points = box; sh.margin = 0.0005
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
	if not freeze: linear_velocity = PhysSafe.vel(lv, "prop.gd:net_set"); angular_velocity = PhysSafe.vel(av, "prop.gd:net_set")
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
	var cf: bool = Props.coop and Props.coop_follower(self)        # (coopgrab) held here, integrated elsewhere: follow the stream
	if cf and is_picked_up():
		if not freeze: freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; freeze = true
		_hj_free()                                                  # (step 5: hold_gap from the drawn grip below, strain from the stream)
		# (step 6 R5, Zeke 11-04) the RIGID comfort hold (physics holding off: XR Tools carries it at the hand, no force limit) never
		# drives a shared copy: the server's force-limited grip moves it, my copy follows the stream; the rigid carry is back when
		# it's mine alone again (below)
		if not phys_hold and _grab_driver and not _grab_driver.remote_path.is_empty():
			_rigid_paused = true; _grab_driver.remote_path = NodePath()
	elif _rigid_paused:
		_rigid_paused = false
		if is_picked_up() and not phys_hold and _grab_driver: _grab_driver.remote_path = _grab_driver.get_path_to(self)
	if phys_hold:
		if is_picked_up() and not cf: _hold_step(delta); return
		if not is_picked_up(): phys_hold = false; can_sleep = true; hold_gap = 0.0; strain = 0.0; _hj_free()
	if is_picked_up() and not phys_hold and not cf and not jointed and _endure_tick(null, delta): return   # (carry-1105) rigid carry tires too
	if docked and dock_carrier != null and is_instance_valid(dock_carrier) and not is_picked_up():
		_pb.clear(); _play_t = -1.0; return                   # a seat carries me (socket.gd): the network pose would trail it
	if not (_has_net_target and owner_peer != Props.me and (not is_picked_up() or cf)):
		_play_t = -1.0
		if not is_picked_up(): set_physics_process(false)        # nothing to do until a state arrives / it's grabbed (perf, #6)
		return
	var ch: bool = cf and Props.i_hold(prop_id)                    # (coop step 5) a HOLDER of a shared hold (cf alone = it has holders)
	if not ch: _coop_eps = Vector3.ZERO
	if _pb.size() >= 2:
		var nd: float = Props.COOP_HOLD_DELAY if ch else NET_DELAY     # (coop step 5) a holder plays the 45 Hz stream closer
		var newest: float = _pb.back()[0]
		var target: float = newest - nd
		if _play_t < 0.0 or abs(target - _play_t) > 0.25: _play_t = target
		else: _play_t += delta * (0.5 if _play_t > newest - nd * 0.3 else 1.0) + (target - _play_t) * clamp(delta * 2.0, 0.0, 0.2)
		_play_t = min(_play_t, newest + (Props.COOP_HOLD_EXTRAP if ch else 0.0))
		while _pb.size() > 2 and _pb[1][0] <= _play_t: _pb.pop_front()
		var a: Array = _pb[0]; var b: Array = _pb[1]
		if not ch and _play_t >= newest and (b[1] as Transform3D).is_equal_approx(global_transform):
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
		if ch:
			if _play_t > b[0]: pos = xb.origin + vb * (_play_t - b[0])      # a late packet: ride its velocity a little, don't stall
			pos += Props.coop_eps(self, delta)
		global_transform = Transform3D(xa.basis.orthonormalized().slerp(xb.basis.orthonormalized(), f), pos)
		if ch: hold_gap = Props.coop_hold_gap(self)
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
	# (spleef-1109c) the model's meshes get the SAME draw distance as the part meshes they replace (80 m): without it every
	# vis_model prop drew from any distance — once the spleef shovels left the Lumen LOD (00d0c95) the NYC subway vantages
	# went 92 > 90 draws (RB2). A held prop is always < 2 m from the camera, so this never hides what's in a hand.
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		Solid.decor(mi)
		(mi as MeshInstance3D).visibility_range_end = 80.0; (mi as MeshInstance3D).visibility_range_end_margin = 8.0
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
			var cs := CollisionShape3D.new(); cs.shape = hull if _HullCheck.ok(pts) else _hull_fallback(pts, "%s vis piece" % prop_id); add_child(cs)
	if swapped and vis_fit and shape_kind == "cylinder": _round_base()

## (propguard-1112, Zeke 11-12 "no object on a knife edge") a model fitted over a flat-bottomed CYLINDER stands on a round base —
## but the offline decomposition's hull can keep only a few points down there: the wine bottle's base was a TRIANGLE (3 points,
## r 3.1 cm) and it tipped over at 4° (propsettle PS4/PS5/PS6: fell 4/8 drops, fell when nudged 5°). Its lowest hull gets a
## 16-point ring at the radius the hull already has at its lowest point: the same footprint, a real base (≈ 16° for the bottle).
## (propguard3-1112) ONLY where the base IS a knife edge: the ring also widened the water bar's pint glasses' base (same
## fitted-cylinder path) and moved their auto centre of mass — fullbreak F4's flat throw stopped breaking (margin was 4 %).
## Gate = the measured base: every hull point within 3 mm of the lowest, its 2-D hull, the axis's distance d to that hull's
## nearest edge, tip ≈ atan(d / height of the origin above the base). Ring only when that is < 5° (the bottle's triangle);
## a real round base (the glasses) is left exactly as decomposed. IRIS_ROUND_BASE=off|all forces it for A/B; =log prints.
func _round_base() -> void:
	var mode := OS.get_environment("IRIS_ROUND_BASE")
	if mode == "off": return
	var low: ConvexPolygonShape3D = null; var miny := INF
	for c in get_children():
		if c is CollisionShape3D and c.shape is ConvexPolygonShape3D:
			for q in (c.shape as ConvexPolygonShape3D).points:
				if q.y < miny: miny = q.y; low = c.shape
	if low == null: return
	var base := PackedVector2Array()
	for c in get_children():
		if c is CollisionShape3D and c.shape is ConvexPolygonShape3D:
			for q in (c.shape as ConvexPolygonShape3D).points:
				if q.y < miny + 0.003: base.append(Vector2(q.x, q.z))
	var tip := base_tip_deg(base, -miny)
	var r := 0.0
	for q in low.points:
		if q.y < miny + 0.003: r = maxf(r, Vector2(q.x, q.z).length())
	if mode == "log": print("round_base %s base_pts=%d tip≈%.1f° r=%.4f" % [name, base.size(), tip, r])
	if tip >= 5.0 and mode != "all": return
	if r < 0.005: return
	var pts := low.points
	for k in 16: pts.append(Vector3(cos(TAU * k / 16.0) * r, miny, sin(TAU * k / 16.0) * r))
	if not _HullCheck.solid(pts): return   # (hullfix-1113) never hand Jolt a hull it can't build — keep the decomposed one
	low.points = pts

## the tip angle (degrees) of a body standing on the 2-D base points `base` (xz, origin = the axis) with its centre `h` above
## them: atan(distance from the axis to the nearest edge of the base's convex hull / h); 0 if the axis is outside the hull.
static func base_tip_deg(base: PackedVector2Array, h: float) -> float:
	if h <= 1e-4: return 90.0
	var hull := Geometry2D.convex_hull(base)
	if hull.size() < 4: return 0.0                                          # convex_hull closes the loop: < 3 distinct points = no area
	var d := INF
	for i in hull.size() - 1:
		var a: Vector2 = hull[i]; var b: Vector2 = hull[i + 1]
		var e := b - a
		if e.length() < 1e-6: continue
		var cr := e.x * (-a.y) - e.y * (-a.x)                                # side of the axis (0,0) relative to edge a→b
		d = minf(d, absf(cr) / e.length())
	if Geometry2D.is_point_in_polygon(Vector2.ZERO, hull) == false: return 0.0
	return rad_to_deg(atan2(d, h))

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
