extends RefCounted
## THE BIG CITY'S MOVING THINGS (Zeke 10-29 headset). Every mover runs off the WALL CLOCK (Time.get_unix_time_from_system,
## NTP-synced on every machine) so every peer — and the server's colliders — see the same crane / wheel / train phase with
## no network traffic. Kinematic parts are AnimatableBody3D: webs stick to them and RIDE them (web_sling._follow_anchors,
## w.avel). Meshes are merged once (one draw call per part); colliders are a few boxes per part.
##   Crane        the OPERATOR LOOP: lower the empty hook at A → hook on → hoist → slew RIGHT (clockwise from above) →
##                lower at B onto the tower's top slab → unhook → hoist → slew back → repeat (Zeke: "pick up a load → hoist
##                it → lift → rotate right → lower and drop it → bring the hook back → repeat")
##   SlewJib      a REACTIVE crane's jib: a RigidBody3D on a vertical HingeJoint3D (the slewing ring) with a heavy inertia,
##                breakaway (static) + kinetic Coulomb friction and an operator who eases it home — a hard swing on its web
##                turns it a few degrees and it coasts with its momentum; a weak pull or a hang doesn't move it
##   Wheel        the giant ferris wheel: the rim + spokes turn (one kinematic body), 16 gondolas stay level
##   Train        the CIRCULAR LINE: 4 cars at 15 m/s round the loop (viaduct + the subway under West Boulevard)
const K := preload("res://scripts/city_kit.gd")
# ====================================================================== THE MOVING TOWER CRANE (operator loop)
class Crane extends Node3D:
	const K := preload("res://scripts/city_kit.gd")
	const YELLOW := Color(0.95, 0.72, 0.08)
	var top_y := 128.0                   ## slewing ring height (local to this node's parent: City-local)
	var theta_a := 0.0                   ## rad: the jib's heading over the pick-up (direction = Basis(UP, θ) · +X)
	var turn := deg_to_rad(110.0)        ## the slew RIGHT from A to B (θ decreases = clockwise seen from above)
	var r_a := 50.0; var r_b := 34.0     ## trolley radius over A / over B
	var ground_a := 0.0                  ## where the load rests at A (its bottom)
	var ground_b := 86.75                ## …and at B (the top slab)
	var hook_hi := 114.0                 ## the hook's parked height (the load clears the tower top)
	## (rest5b-1114, DK-128 — Zeke 11-13: "one crane in this entire build actually moves … get a couple others") the SAME crane,
	## SHORTENED, on the half-built towers' roofs (construction_site.gd movers): the jib / counter-jib / bundle lengths + its
	## visibility range + shadow are parameters; the defaults ARE the big city's original crane, unchanged
	var jib_len := 62.0
	var counter_len := 22.0
	var load_len := 7.0
	var vis := 480.0
	var shadow := true
	var col := YELLOW                    ## the lattice + hook colour (a site's crane colour)
	const LOAD_H := 1.1                  ## the bundle's height; it hangs SLING m under the hook point
	const SLING := 2.4
	## phases: [name, seconds]
	const PHASES := [["lower_a", 12.0], ["hook_on", 2.0], ["hoist", 14.0], ["slew_right", 16.0], ["lower_b", 5.0],
		["unhook", 2.0], ["hoist_empty", 4.0], ["slew_back", 14.0]]
	var period := 0.0
	var jib: AnimatableBody3D
	var hook: AnimatableBody3D
	var load_body: AnimatableBody3D
	var trolley: MeshInstance3D
	var cables: Array = []               ## 2 hoist ropes + 4 slings (decor boxes, stretched)
	var last := {}

	func build() -> void:
		name = "MovingCrane"
		process_physics_priority = -50          # move BEFORE the players' rigs step their webs (a web anchor then rides this step's pose)
		for p in PHASES: period += float(p[1])
		jib = Movers_kin(self, "CraneJib")
		var L := []
		K.lattice(L, 1.5, jib_len, 1.0, 2.2, 3.0, 0.22, col)                    # the jib
		K.lattice(L, -counter_len, -1.5, 1.1, 1.2, 3.0, 0.22, col)              # the counter-jib
		for zz in [-1.6, 1.6]: L.append(K.bm(Vector3(0, 0, zz), Vector3(0, 9.5, 0), 0.35, col))   # the cat head (A-frame)
		L.append(K.bm(Vector3(0, 9.5, 0), Vector3(round(jib_len * 0.71), 2.2, 0), 0.08, Color(0.2, 0.2, 0.2)))   # pendant ties
		L.append(K.bm(Vector3(0, 9.5, 0), Vector3(-counter_len + 1.0, 1.2, 0), 0.08, Color(0.2, 0.2, 0.2)))
		L.append(K.bx(Vector3(-counter_len + 3.0, -1.6, 0), Vector3(4.0, 3.2, 3.4), Color(0.55, 0.55, 0.53)))   # counterweights
		L.append(K.bx(Vector3(2.2, -1.7, 2.1), Vector3(2.6, 2.6, 2.4), Color(0.9, 0.9, 0.88)))        # the operator's cab
		L.append(K.bx(Vector3(3.55, -1.4, 2.1), Vector3(0.1, 1.6, 2.0), Color(0.08, 0.12, 0.16)))
		L.append(K.bx(Vector3(0, -0.6, 0), Vector3(3.4, 1.2, 3.4), Color(0.3, 0.3, 0.3)))             # the slewing ring
		K.mesh_node(jib, L, "steel", shadow, vis)
		K.body_box(jib, Vector3((1.5 + jib_len) * 0.5, 1.0, 0), Vector3(jib_len - 1.5, 2.4, 2.3))
		K.body_box(jib, Vector3((-1.5 - counter_len) * 0.5, 0.5, 0), Vector3(counter_len - 1.5, 1.4, 2.4))
		K.body_box(jib, Vector3(-counter_len + 3.0, -1.6, 0), Vector3(4.0, 3.2, 3.4))
		K.body_box(jib, Vector3(0, 4.8, 0), Vector3(0.8, 9.6, 3.6))
		K.body_box(jib, Vector3(2.2, -1.7, 2.1), Vector3(2.6, 2.6, 2.4))
		trolley = K.mesh_node(self, [K.bx(Vector3.ZERO, Vector3(2.4, 0.7, 2.4), Color(0.25, 0.25, 0.27))], "steel", false, vis)
		hook = Movers_kin(self, "CraneHook")
		K.mesh_node(hook, [K.bx(Vector3(0, 0.3, 0), Vector3(1.1, 1.3, 0.7), col), K.bx(Vector3(0, -0.6, 0), Vector3(0.25, 0.7, 0.25), Color(0.15, 0.15, 0.15)),
			K.bx(Vector3(0, -0.95, 0.15), Vector3(0.25, 0.2, 0.55), Color(0.15, 0.15, 0.15))], "steel", shadow, vis)
		K.body_box(hook, Vector3(0, 0.1, 0), Vector3(1.1, 1.7, 0.7))
		load_body = Movers_kin(self, "CraneLoad")
		var ld := []
		for i in 3:
			for j in 2:
				var zc := -0.5 + i * 0.5; var yc := -LOAD_H * 0.5 + 0.275 + j * 0.55
				ld.append(K.bx(Vector3(0, yc, zc), Vector3(load_len, 0.5, 0.12), Color(0.45, 0.2, 0.12)))          # I-beam web
				ld.append(K.bx(Vector3(0, yc + 0.22, zc), Vector3(load_len, 0.06, 0.38), Color(0.45, 0.2, 0.12)))  # flanges
				ld.append(K.bx(Vector3(0, yc - 0.22, zc), Vector3(load_len, 0.06, 0.38), Color(0.45, 0.2, 0.12)))
		K.mesh_node(load_body, ld, "steel", shadow, vis)
		K.body_box(load_body, Vector3.ZERO, Vector3(load_len, LOAD_H, 1.5))
		for i in 6:
			var c: MeshInstance3D = K.mesh_node(self, [K.bx(Vector3.ZERO, Vector3.ONE, Color(0.12, 0.12, 0.12))], "steel", false, minf(260.0, vis))
			cables.append(c)
		_apply(state(K.now()), true)

	static func Movers_kin(p: Node3D, nm: String) -> AnimatableBody3D:
		var b := AnimatableBody3D.new(); b.name = nm; b.sync_to_physics = true
		b.collision_layer = Layers.WORLD; b.collision_mask = 0
		b.set_meta("surface", "metal"); b.set_meta("city", true); b.set_meta("mover", true)
		p.add_child(b)
		return b

	## the operator's loop at clock t → {phase, u (0..1 in it), theta, radius, hook_y, carrying, load: Vector3 (load centre, crane-local)}
	func state(t: float) -> Dictionary:
		var tc := fposmod(t, period)
		var i := 0
		while i < PHASES.size() - 1 and tc >= float(PHASES[i][1]): tc -= float(PHASES[i][1]); i += 1
		var ph: String = PHASES[i][0]; var u: float = K.smooth(tc / float(PHASES[i][1]))
		var hook_a := ground_a + LOAD_H + SLING; var hook_b := ground_b + LOAD_H + SLING
		var th := theta_a; var r := r_a; var hy := hook_hi; var carry := false
		match ph:
			"lower_a": hy = lerp(hook_hi, hook_a, u)
			"hook_on": hy = hook_a
			"hoist": hy = lerp(hook_a, hook_hi, u); carry = true
			"slew_right": th = theta_a - turn * u; r = lerp(r_a, r_b, u); carry = true
			"lower_b": th = theta_a - turn; r = r_b; hy = lerp(hook_hi, hook_b, u); carry = true
			"unhook": th = theta_a - turn; r = r_b; hy = hook_b
			"hoist_empty": th = theta_a - turn; r = r_b; hy = lerp(hook_b, hook_hi, u)
			"slew_back": th = theta_a - turn * (1.0 - u); r = lerp(r_b, r_a, u)
		var dir := Basis(Vector3.UP, th) * Vector3.RIGHT
		var hook_p := Vector3(0, hy - top_y, 0) + dir * r
		var at_a := Vector3(0, ground_a + LOAD_H * 0.5 - top_y, 0) + (Basis(Vector3.UP, theta_a) * Vector3.RIGHT) * r_a
		var at_b := Vector3(0, ground_b + LOAD_H * 0.5 - top_y, 0) + (Basis(Vector3.UP, theta_a - turn) * Vector3.RIGHT) * r_b
		var ld: Vector3
		if carry: ld = hook_p - Vector3(0, SLING + LOAD_H * 0.5, 0)
		elif ph in ["unhook", "hoist_empty", "slew_back"]: ld = at_b                     # left on the top slab
		else: ld = at_a                                                                    # (a fresh bundle waits at the yard)
		return {"phase": ph, "u": u, "theta": th, "radius": r, "hook": hook_p, "carrying": carry, "load": ld, "at_a": at_a, "at_b": at_b}

	var _tick := 0
	func _physics_process(_d: float) -> void:
		_tick += 1
		if not K.frozen and _tick % K.mover_every(self) == 0: _apply(state(K.now()))

	func _apply(s: Dictionary, snap := false) -> void:
		last = s
		var th: float = s.theta
		K.kin_move(jib, Transform3D(Basis(Vector3.UP, th), Vector3.ZERO))
		var dir := Basis(Vector3.UP, th) * Vector3.RIGHT
		var tro := dir * float(s.radius) + Vector3(0, -0.35, 0)
		trolley.transform = Transform3D(Basis(Vector3.UP, th), tro)
		var hp: Vector3 = s.hook
		K.kin_move(hook, Transform3D(Basis(Vector3.UP, th), hp))
		var lb := Basis(Vector3.UP, th + PI * 0.5)                                     # carried: across the jib
		if s.phase in ["unhook", "hoist_empty", "slew_back"]: lb = Basis(Vector3.UP, theta_a - turn + PI * 0.5)   # set down at B
		elif not s.carrying: lb = Basis(Vector3.UP, theta_a + PI * 0.5)                                         # waiting at A
		var lxf := Transform3D(lb, s.load)
		K.kin_move(load_body, lxf)
		if snap: jib.sync_to_physics = true
		_rope(cables[0], tro + Basis(Vector3.UP, th) * Vector3(0, 0, -0.3), hp + Vector3(0, 0.9, 0) + Basis(Vector3.UP, th) * Vector3(0, 0, -0.3))
		_rope(cables[1], tro + Basis(Vector3.UP, th) * Vector3(0, 0, 0.3), hp + Vector3(0, 0.9, 0) + Basis(Vector3.UP, th) * Vector3(0, 0, 0.3))
		var on: bool = s.carrying or s.phase == "hook_on"
		for k in 4:
			var cn: Vector3 = lxf * Vector3((load_len * 0.5 - 0.3) * (-1.0 if k < 2 else 1.0), LOAD_H * 0.5, -0.6 if k % 2 == 0 else 0.6)
			cables[2 + k].visible = on
			if on: _rope(cables[2 + k], hp + Vector3(0, -0.9, 0), cn)

	static func _rope(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
		var d := b - a; var L := d.length()
		if L < 0.01: mi.visible = false; return
		var y := d / L
		var x := (Vector3.FORWARD if abs(y.z) < 0.9 else Vector3.RIGHT).cross(y).normalized(); var z := x.cross(y)
		mi.transform = Transform3D(Basis(x * 0.06, y * L, z * 0.06), (a + b) * 0.5)

	## (tests) where the hook is now, world
	func hook_world() -> Vector3: return hook.global_position

# ====================================================================== A REACTIVE CRANE (a real slewing joint)
class SlewJib extends RigidBody3D:
	const K := preload("res://scripts/city_kit.gd")
	var inertia_axis := 1.2e6            ## kg·m² about the mast (the jib + counter-jib + counterweight)
	var t_static := 20000.0              ## N·m the slewing brake holds before it gives
	var t_kinetic := 7000.0              ## N·m of drag once it turns
	var limit := deg_to_rad(40.0)
	var home := 0.0                      ## rad (the heading it was built at)
	var stuck := true
	var last_kick := -100.0
	var kicks := 0
	var max_w := 0.0

	func setup(pivot_world: Vector3) -> void:
		mass = 16000.0
		center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = Vector3.ZERO     # balanced on the mast
		inertia = Vector3(inertia_axis * 0.5, inertia_axis, inertia_axis * 0.5)
		gravity_scale = 0.0; can_sleep = true; linear_damp = 0.0; angular_damp = 0.0
		collision_layer = Layers.WORLD; collision_mask = 0        # nothing scans… it's only ever moved by webs (Jolt one-way: props
		                                                          # and hands see it as immovable; its own mast never touches it)
		set_meta("slew_axis", Vector3.UP); set_meta("slew_pivot", pivot_world); set_meta("slew_inertia", inertia_axis)
		set_meta("surface", "metal"); set_meta("city", true); set_meta("mover", true)
		home = yaw()

	func yaw() -> float:
		var x := global_basis.x; return atan2(-x.z, x.x)

	func web_kick(_dw: float) -> void:
		last_kick = Time.get_ticks_msec() / 1000.0; kicks += 1

	func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
		var w := st.angular_velocity.y
		var dt := st.step
		var cap_s := t_static * dt / inertia_axis; var cap_k := t_kinetic * dt / inertia_axis
		if stuck:
			if abs(w) <= cap_s: w = 0.0
			else: w -= sign(w) * cap_k; stuck = false
		else:
			if abs(w) <= cap_k: w = 0.0; stuck = true
			else: w -= sign(w) * cap_k
		var x := st.transform.basis.x; var th := atan2(-x.z, x.x); var off := wrapf(th - home, -PI, PI)
		if abs(off) >= limit and sign(w) == sign(off): w = 0.0; stuck = true                         # the slewing stops
		var idle := Time.get_ticks_msec() / 1000.0 - last_kick
		if stuck and idle > 8.0 and abs(off) > deg_to_rad(0.3):                                    # the operator eases it home
			w = -sign(off) * min(0.02, abs(off) / dt)
		max_w = max(max_w, abs(w))
		st.angular_velocity = PhysSafe.vel(Vector3(0, w, 0), "city_movers.gd:_integrate_forces"); st.linear_velocity = Vector3.ZERO

## a reactive crane: a static mast (the caller builds it in the district kit) + this jib. `at` = mast top (City-local).
## (DK-62 rb) `far` (a city_kit Kit in the same frame as `parent`) + `near` > 0: the jib's own mesh (it slews, so it can't be
## batched) draws + casts only within `near` m; beyond it a REST-POSE stand-in of the same boxes joins `far`'s add_far batch of
## the cell `far_at` (one draw a cell for every jib in it, no shadow, out to the kit's 400 m) — the slewed jib eases home anyway
static func reactive_crane(parent: Node3D, nm: String, at: Vector3, heading: float, jib_len: float, col: Color, far = null, near := 0.0, far_at := Vector3.ZERO) -> SlewJib:
	var root := Node3D.new(); root.name = nm; root.position = at; parent.add_child(root)
	var base := StaticBody3D.new(); base.name = "SlewRing"; base.collision_layer = Layers.WORLD; base.collision_mask = 0
	root.add_child(base)
	K.body_box(base, Vector3(0, -0.6, 0), Vector3(3.0, 1.0, 3.0))
	var jib := SlewJib.new(); jib.name = "Jib"
	jib.rotation.y = heading
	var L := []
	K.lattice(L, 1.5, jib_len, 0.9, 2.0, 3.0, 0.2, col)
	K.lattice(L, -14.0, -1.5, 1.0, 1.1, 3.0, 0.2, col)
	for zz in [-1.4, 1.4]: L.append(K.bm(Vector3(0, 0, zz), Vector3(0, 7.5, 0), 0.3, col))
	L.append(K.bm(Vector3(0, 7.5, 0), Vector3(jib_len * 0.7, 2.0, 0), 0.07, Color(0.2, 0.2, 0.2)))
	L.append(K.bm(Vector3(0, 7.5, 0), Vector3(-13.5, 1.1, 0), 0.07, Color(0.2, 0.2, 0.2)))
	L.append(K.bx(Vector3(-12.0, -1.4, 0), Vector3(3.5, 2.8, 3.0), Color(0.55, 0.55, 0.53)))
	L.append(K.bx(Vector3(2.0, -1.5, 1.9), Vector3(2.3, 2.3, 2.2), Color(0.9, 0.9, 0.88)))
	L.append(K.bx(Vector3(0, -0.5, 0), Vector3(3.0, 1.0, 3.0), Color(0.3, 0.3, 0.3)))
	L.append(K.bx(Vector3(jib_len - 3.0, -1.2, 0), Vector3(1.0, 1.4, 0.7), Color(0.95, 0.72, 0.08)))      # its parked hook
	if far != null and near > 0.0:
		K.mesh_node(jib, L, "steel", true, near)
		var rest := Transform3D(Basis(Vector3.UP, heading), at)
		for it in L: far.add_far("box", "steel", rest * (it[0] as Transform3D), it[1], near, far_at)
	else: K.mesh_node(jib, L)
	root.add_child(jib)
	K.body_box(jib, Vector3((jib_len + 1.5) * 0.5, 0.9, 0), Vector3(jib_len - 1.5, 2.2, 2.0))
	K.body_box(jib, Vector3(-7.75, 0.4, 0), Vector3(12.5, 1.3, 2.2))
	K.body_box(jib, Vector3(-12.0, -1.4, 0), Vector3(3.5, 2.8, 3.0))
	K.body_box(jib, Vector3(0, 3.8, 0), Vector3(0.7, 7.6, 3.2))
	jib.setup(root.global_position)
	var hj := HingeJoint3D.new(); hj.name = "Slewing"
	hj.rotation = Vector3(-PI * 0.5, 0, 0)                   # the hinge axis (its local Z) → world UP: the slewing ring
	root.add_child(hj)
	hj.node_a = hj.get_path_to(base); hj.node_b = hj.get_path_to(jib)
	hj.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	hj.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -jib.limit - 0.05); hj.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, jib.limit + 0.05)
	return jib

# ====================================================================== THE FERRIS WHEEL
class Wheel extends Node3D:
	const K := preload("res://scripts/city_kit.gd")
	var R := 44.0
	var gondolas := 16
	var period := 180.0                  ## s per turn (rim speed ≈ 1.5 m/s)
	var rim: AnimatableBody3D
	var cabs: Array = []
	var cab_mm: MultiMesh
	var angle := 0.0

	func build() -> void:
		name = "FerrisWheel"
		process_physics_priority = -50
		rim = Crane.Movers_kin(self, "WheelRim")
		var L := []
		var seg := 48
		var white := Color(0.92, 0.92, 0.95); var red := Color(0.85, 0.15, 0.2)
		for side in [-3.0, 3.0]:
			for i in seg:
				var a0 := TAU * i / seg; var a1 := TAU * (i + 1) / seg
				var p0 := Vector3(cos(a0) * R, sin(a0) * R, side); var p1 := Vector3(cos(a1) * R, sin(a1) * R, side)
				L.append(K.bm(p0, p1, 0.7, red))
				var q0 := p0 * Vector3(0.93, 0.93, 1); var q1 := p1 * Vector3(0.93, 0.93, 1)
				L.append(K.bm(q0, q1, 0.4, white))
				if i % 2 == 0: L.append(K.bm(p0, q0, 0.3, white))
			for i in gondolas:
				var a := TAU * i / gondolas
				L.append(K.bm(Vector3(0, 0, side * 0.5), Vector3(cos(a) * R, sin(a) * R, side), 0.35, white))
		for i in gondolas:
			var a := TAU * (i + 0.5) / gondolas
			L.append(K.bm(Vector3(cos(a) * R, sin(a) * R, -3.0), Vector3(cos(a) * R, sin(a) * R, 3.0), 0.4, white))
		L.append(K.bx(Vector3.ZERO, Vector3(4.0, 4.0, 8.0), Color(0.4, 0.4, 0.42)))
		K.mesh_node(rim, L)
		# rim + spoke colliders (webs catch on them): one box per rim segment, both rings, + the spokes
		for side in [-3.0, 3.0]:
			for i in 24:
				var a0 := TAU * i / 24.0; var a1 := TAU * (i + 1) / 24.0
				var p0 := Vector3(cos(a0) * R, sin(a0) * R, side); var p1 := Vector3(cos(a1) * R, sin(a1) * R, side)
				var it: Array = K.bm(p0, p1, 0.8, red)
				K.body_box(rim, (it[0] as Transform3D).origin, Vector3(0.8, 0.8, p0.distance_to(p1)), (it[0] as Transform3D).basis.orthonormalized())
			for i in gondolas:
				var a := TAU * i / gondolas
				var it: Array = K.bm(Vector3(0, 0, side * 0.5), Vector3(cos(a) * R, sin(a) * R, side), 0.4, white)
				K.body_box(rim, (it[0] as Transform3D).origin, Vector3(0.45, 0.45, R), (it[0] as Transform3D).basis.orthonormalized())
		K.body_box(rim, Vector3.ZERO, Vector3(4.0, 4.0, 8.0))
		var cl := [Color(0.95, 0.3, 0.35), Color(0.3, 0.6, 0.95), Color(0.98, 0.8, 0.25), Color(0.35, 0.85, 0.5)]
		# the 16 cabins: ONE MultiMesh (one draw call) moved with their bodies
		var cab_mesh := K.boxes_mesh([K.bx(Vector3(0, -2.6, 0), Vector3(3.0, 2.6, 3.4), Color.WHITE), K.bx(Vector3(0, -2.3, 0), Vector3(3.05, 1.1, 3.0), Color(0.08, 0.1, 0.12)),
			K.bx(Vector3(0, -1.0, 0), Vector3(0.25, 1.6, 0.25), white), K.bx(Vector3(0, -1.2, 0), Vector3(3.2, 0.25, 3.6), white)])
		cab_mm = MultiMesh.new(); cab_mm.transform_format = MultiMesh.TRANSFORM_3D; cab_mm.use_colors = true; cab_mm.mesh = cab_mesh
		cab_mm.instance_count = gondolas
		var cmi := MultiMeshInstance3D.new(); cmi.multimesh = cab_mm; cmi.material_override = K.mat("steel")
		cmi.visibility_range_end = 480.0; cmi.visibility_range_end_margin = 40.0
		add_child(cmi); Solid.decor(cmi)
		for i in gondolas:
			var g := Crane.Movers_kin(self, "Gondola%d" % i)
			K.body_box(g, Vector3(0, -2.6, 0), Vector3(3.0, 2.6, 3.4))
			cab_mm.set_instance_color(i, cl[i % 4])
			cabs.append(g)
		cmi.custom_aabb = AABB(Vector3(-R - 4, -R - 6, -3), Vector3(2 * R + 8, 2 * R + 10, 6))
		_apply(K.now())

	var _tick := 0
	func _physics_process(_d: float) -> void:
		_tick += 1
		if not K.frozen and _tick % K.mover_every(self) == 0: _apply(K.now())

	func _apply(t: float) -> void:
		angle = -TAU * fposmod(t, period) / period
		K.kin_move(rim, Transform3D(Basis(Vector3(0, 0, 1), angle), Vector3.ZERO))
		for i in cabs.size():
			var a := angle + TAU * i / gondolas
			var cx := Transform3D(Basis(), Vector3(cos(a) * R, sin(a) * R, 0))
			K.kin_move(cabs[i], cx); cab_mm.set_instance_transform(i, cx)

# ====================================================================== THE TRAIN (circular line)
class Train extends Node3D:
	const K := preload("res://scripts/city_kit.gd")
	var pts := PackedVector3Array()      ## the loop's centre line at the rail-top height, ~1 m apart (closed)
	var acc := PackedFloat32Array()      ## cumulative length at each point
	var length := 0.0
	var speed := 15.0                    ## m/s
	var cars := 4
	const CAR_L := 15.0
	const GAP := 1.0
	var bodies: Array = []
	var s_head := 0.0

	func build(path: PackedVector3Array) -> void:
		name = "Train"
		process_physics_priority = -50
		pts = path
		acc.resize(pts.size() + 1); acc[0] = 0.0
		for i in pts.size(): acc[i + 1] = acc[i] + pts[i].distance_to(pts[(i + 1) % pts.size()])
		length = acc[pts.size()]
		for k in cars:
			var b := Crane.Movers_kin(self, "TrainCar%d" % k)
			var body_c := Color(0.82, 0.84, 0.86) if k % 2 == 0 else Color(0.78, 0.8, 0.83)
			var L := [K.bx(Vector3(0, 1.95, 0), Vector3(3.0, 3.1, CAR_L), body_c), K.bx(Vector3(0, 2.25, 0), Vector3(3.04, 1.1, CAR_L - 1.6), Color(0.06, 0.08, 0.1)),
				K.bx(Vector3(0, 1.25, 0), Vector3(3.06, 0.22, CAR_L), Color(0.9, 0.2, 0.15)), K.bx(Vector3(0, 0.3, 0), Vector3(2.4, 0.6, CAR_L - 2.0), Color(0.15, 0.15, 0.16)),
				K.bx(Vector3(0, 3.6, 0), Vector3(2.6, 0.25, CAR_L - 1.0), Color(0.6, 0.62, 0.64))]
			if k == 0: L.append(K.bx(Vector3(0, 2.3, -CAR_L * 0.5 - 0.05), Vector3(2.4, 1.0, 0.1), Color(0.06, 0.08, 0.1)))
			K.mesh_node(b, L)
			var lights := [K.bx(Vector3(0, 2.95, 0), Vector3(3.08, 0.12, CAR_L - 1.6), Color(0.95, 0.85, 0.6))]
			if k == 0: lights.append(K.bx(Vector3(0, 0.9, -CAR_L * 0.5 - 0.05), Vector3(2.0, 0.25, 0.1), Color(1.0, 0.95, 0.8)))
			K.mesh_node(b, lights, "neon", false)
			K.body_box(b, Vector3(0, 1.95, 0), Vector3(3.0, 3.3, CAR_L))
			bodies.append(b)
		_apply(K.now())

	## the line at distance s (wraps): position + unit tangent
	func at(s: float) -> Array:
		s = fposmod(s, length)
		var lo := 0; var hi := pts.size()
		while hi - lo > 1:
			var m := (lo + hi) >> 1
			if acc[m] <= s: lo = m
			else: hi = m
		var a := pts[lo]; var b := pts[(lo + 1) % pts.size()]
		var seg: float = acc[lo + 1] - acc[lo]
		var f: float = (s - acc[lo]) / max(seg, 1e-4)
		return [a.lerp(b, f), (b - a).normalized()]

	var _tick := 0
	func _physics_process(_d: float) -> void:
		_tick += 1
		if not K.frozen and _tick % K.mover_every(_nearest()) == 0: _apply(K.now())

	## the car nearest the camera decides the train's update rate (the loop spans a kilometre)
	func _nearest() -> Node3D:
		var cam := get_viewport().get_camera_3d()
		if cam == null or bodies.is_empty(): return self
		var best: Node3D = bodies[0]
		for b in bodies: if (b as Node3D).global_position.distance_squared_to(cam.global_position) < best.global_position.distance_squared_to(cam.global_position): best = b
		return best

	func _apply(t: float) -> void:
		s_head = fposmod(t * speed, length)
		for k in bodies.size():
			var sc := s_head - k * (CAR_L + GAP) - CAR_L * 0.5
			var f: Vector3 = at(sc + CAR_L * 0.4)[0]; var r: Vector3 = at(sc - CAR_L * 0.4)[0]
			var fwd := (f - r).normalized()
			var c := (f + r) * 0.5
			var x := Vector3.UP.cross(-fwd).normalized(); var y := (-fwd).cross(x).normalized()
			K.kin_move(bodies[k], Transform3D(Basis(x, y, -fwd), c))    # car −Z = forward
