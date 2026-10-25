extends Node
## WEB BALLS + GLUE (Zeke 10-25: "double-tapping grip makes you shoot BALLS OF WEB that can STICK THINGS TOGETHER for
## about 2 MINUTES — objects together, or to a wall or the ground … the web needs a STRENGTH — I might need more than
## about 12 webs to stick a CAR to a building"). Lives at /root/Net/Powers/WebGlue (powers.gd makes it) — same path on
## every peer for the RPCs.
##
## A BALL is a wad of web (≈ 50 g) thrown from the hand at BALL_SPEED (+ your own velocity), falling under gravity. It
## splats where it lands: a BLOB stuck to that thing (prop or static world). A blob is STICKY — it glues its thing to the
## first OTHER thing touching it (within BLOB_R: a crate on the floor, two crates side by side, a mug thrown at a blob on a
## wall). Each blob lasts GLUE_LIFE (≈ 2 min: full strength to FADE_AT, then weaker, then it dissolves to nothing).
## A BOND is a Jolt Generic6DOFJoint3D at the blob with every axis FREE but SPRUNG (linear K_LIN N/m, twist K_ANG
## N·m/rad): Jolt solves springs implicitly (stable at any stiffness — an explicit force-spring was unstable on small props
## at 90 Hz and sagged 23 cm, measured), contacts stay on (a car glued to a wall still leans on it), and because a spring's
## force IS k·x the glue knows EXACTLY what it carries — Godot's joints can't report their force, and the glue needs a
## breaking strength:
##   · each blob breaks when k·|x|/S + k_θ·|θ|/T > 1 (S = BLOB_STRENGTH, T = S × BLOB_LEVER) — one blob per pair per step
##     (the glue PEELS: once one lets go the rest carry more). Blobs on a pair act in PARALLEL and share the load the way
##     real glue spots do — by geometry (a car's weight hangs mostly off its TOP blobs; the wall carries the bottom).
## Strength numbers + the derivation → research/web_strength_visuals_2026-10-25.md (+ the measured car table in vr_iris.md).
## MULTIPLAYER: the SERVER owns every ball + blob (it simulates the props they glue — glued props stay server-owned and
## can't be claimed, props.gd asks is_glued()). A client's ball: shown at once on its own screen (prediction), sent up
## (_ball_up: power + origin checked), the server throws the real one and tells everyone else (_ball_down, for the look).
## Blobs: _blob_add / _blob_bond / _blob_gone to everyone; late joiners get all of them (send_all_to).

const WebLook := preload("res://scripts/web_look.gd")
const BALL_SPEED := 26.0          ## m/s from the hand
const BALL_KG := 0.05
const BALL_LIFE := 4.0            ## s in the air at most
const BLOB_R := 0.08              ## m — how far a blob reaches to grab the next thing (≈ a fist-sized splat)
const GLUE_LIFE := 120.0          ## s — Zeke: "about 2 minutes"
const FADE_AT := 110.0            ## s — full strength until here, then weaker to nothing at GLUE_LIFE
const BLOB_STRENGTH := 1550.0     ## N — one blob (≈ 1.4 mm² of dragline silk at 1.1 GPa); calibrated so a 1300 kg car hung on a wall by its roof seam needs 12 (measured: 1300 N → 14)
const BLOB_LEVER := 0.06          ## m — its twist strength = S × this (a 6 cm splat)
const STRETCH_AT_S := 0.02        ## m — a blob stretches this much at its full strength (K_LIN = S / this)
const TWIST_AT_T := 0.05          ## rad — …and twists this much at its full twist strength
const K_LIN := BLOB_STRENGTH / STRETCH_AT_S
const K_ANG := BLOB_STRENGTH * BLOB_LEVER / TWIST_AT_T
const GLUE_ZETA := 0.8
const MAX_BLOBS := 240
const ORIGIN_SLACK := 3.0         ## server: a ball may start this far from where it last saw the thrower's hand

var blobs := {}                   ## id -> {id, a, a_local, n_local, b, b_local, rel0 (Basis), t, life, mi}
var balls: Array = []             ## {id, p, v, t, shooter, real (authoritative?), mi}
var stats := {"balls": 0, "blobs": 0, "bonds": 0, "breaks": 0, "dissolved": 0, "max_util": 0.0, "events": []}
var _next := 1
var _headless := DisplayServer.get_name() == "headless"
var time_scale_test := 1.0        ## tests: blob lifetime runs this many × faster (never set in play)

func _auth() -> bool: return not Net.online() or Net.is_server

# ---------------------------------------------------------------- balls
## the local player throws a ball (VR double-tap grip / desktop middle mouse). shooter_body = my own body (excluded).
func fire_ball(origin: Vector3, vel: Vector3, shooter_body: Node = null) -> void:
	if not origin.is_finite() or not vel.is_finite(): return
	vel = vel.limit_length(BALL_SPEED + 45.0)
	if _auth():
		_spawn_ball(origin, vel, Net.powers.my_key(), true, shooter_body)
	else:
		_spawn_ball(origin, vel, multiplayer.get_unique_id(), false, shooter_body)     # what I see right away
		_ball_up.rpc_id(1, origin, vel)

func _spawn_ball(origin: Vector3, vel: Vector3, shooter: int, real: bool, shooter_body: Node = null) -> void:
	var b := {"id": _next, "p": origin, "v": vel, "t": 0.0, "shooter": shooter, "real": real, "mi": null, "ex": []}
	_next += 1
	if shooter_body is CollisionObject3D: b.ex = [(shooter_body as CollisionObject3D).get_rid()]
	if not _headless: b.mi = WebLook.make_ball(self); b.mi.global_position = origin
	balls.append(b)
	if real: stats.balls += 1

@rpc("any_peer", "reliable")
func _ball_up(origin: Vector3, vel: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "web") or not origin.is_finite() or not vel.is_finite(): return
	if Net.powers.power_of(id) != "web": return
	var r = Net._remotes.get(id)
	if r == null: return
	var hp: Vector3 = r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position
	if hp.distance_to(origin) > ORIGIN_SLACK + 2.0: return                     # (head ↔ hand ≤ ~1 m, + latency)
	vel = vel.limit_length(BALL_SPEED + 45.0)
	_spawn_ball(origin, vel, id, true, r.body if r.get("body") is CollisionObject3D else null)
	for other in Net.names.keys(): if other != id: _ball_down.rpc_id(other, origin, vel)

@rpc("authority", "reliable")
func _ball_down(origin: Vector3, vel: Vector3) -> void:
	_spawn_ball(origin, vel, 0, false)

func _step_balls(dt: float) -> void:
	if balls.is_empty(): return
	var space := get_viewport().world_3d.direct_space_state if is_inside_tree() else null
	if space == null: return
	var g := Vector3(0, -Strength.G, 0)
	for i in range(balls.size() - 1, -1, -1):
		var b: Dictionary = balls[i]
		b.t = float(b.t) + dt
		var p0: Vector3 = b.p
		b.v = (b.v as Vector3) + g * dt
		var p1: Vector3 = p0 + (b.v as Vector3) * dt
		var q := PhysicsRayQueryParameters3D.create(p0, p1, Layers.WORLD | Layers.PROPS | Layers.HELD)
		q.exclude = b.ex
		var hit := {}
		for _k in 4:
			hit = space.intersect_ray(q)
			if hit.is_empty() or not _is_person(hit.collider): break
			var ex: Array[RID] = q.exclude.duplicate(); ex.append(hit.collider.get_rid()); q.exclude = ex; hit = {}   # (fly past people)
		if not hit.is_empty():
			if b.real: _splat(hit.collider, hit.position, hit.normal, b.v)
			_free_ball(i); continue
		b.p = p1
		if b.mi: b.mi.global_position = p1
		if float(b.t) > BALL_LIFE: _free_ball(i)

func _free_ball(i: int) -> void:
	var b: Dictionary = balls[i]
	if b.mi and is_instance_valid(b.mi): b.mi.queue_free()
	balls.remove_at(i)

# ---------------------------------------------------------------- blobs
## the authority: a ball landed on `col` at `at` (surface normal `n`)
func _splat(col: Object, at: Vector3, n: Vector3, v: Vector3) -> void:
	if col == null or _is_person(col) or not _glueable(col): return
	var a: Node3D = col
	if a is RigidBody3D and "prop_id" in a:
		if Net.online() and a.owner_peer != 1: Props.take_back(a)          # (thrown / held by a client: the server takes it)
		if not a.freeze: a.apply_impulse(v * BALL_KG, at - a.global_position)
	add_blob(a, at, n)

## a blob on `a` at world point `at` (normal n) — tests call this directly. → the blob id
func add_blob(a: Node3D, at: Vector3, n: Vector3, life := GLUE_LIFE) -> int:
	if blobs.size() >= MAX_BLOBS:                                         # the oldest one dissolves
		var oldest := -1; var ot := -1.0
		for id in blobs: if float(blobs[id].t) > ot: ot = float(blobs[id].t); oldest = id
		_remove(oldest, "max")
	var id := _next; _next += 1
	var inv := a.global_transform.affine_inverse()
	var bl := {"id": id, "a": a, "a_local": inv * at, "n_local": (inv.basis * n).normalized(), "b": null, "b_local": Vector3.ZERO,
		"rel0": Basis(), "t": GLUE_LIFE - life, "life": GLUE_LIFE, "mi": null, "joint": null}
	blobs[id] = bl
	stats.blobs += 1
	_show(bl)
	if Net.online() and Net.is_server: _blob_add.rpc(id, _ref(a), bl.a_local, bl.n_local, life)
	_try_bond(bl)
	return id

func _try_bond(bl: Dictionary) -> bool:
	if bl.b != null or not is_inside_tree(): return false
	var a: Node3D = bl.a
	if not is_instance_valid(a): return false
	var at: Vector3 = a.global_transform * (bl.a_local as Vector3)
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = BLOB_R
	q.shape = sp; q.transform = Transform3D(Basis(), at); q.collision_mask = Layers.WORLD | Layers.PROPS
	if a is CollisionObject3D: q.exclude = [(a as CollisionObject3D).get_rid()]
	var best: Node3D = null; var best_d := INF
	for r in get_viewport().world_3d.direct_space_state.intersect_shape(q, 8):
		var c = r.collider
		if c == null or c == a or _is_person(c) or not _glueable(c): continue
		if _static_like(a) and _static_like(c): continue                    # wall to wall: nothing to hold
		if c is RigidBody3D and "prop_id" in c and Net.online() and c.owner_peer != 1: continue   # a client is holding it
		var d: float = (c as Node3D).global_position.distance_to(at) if c is RigidBody3D else 0.5   # props first
		if d < best_d: best_d = d; best = c
	if best == null: return false
	_bond(bl, best)
	return true

func _bond(bl: Dictionary, b: Node3D) -> void:
	var a: Node3D = bl.a
	var at: Vector3 = a.global_transform * (bl.a_local as Vector3)
	bl.b = b
	bl.b_local = b.global_transform.affine_inverse() * at
	bl.rel0 = a.global_basis.orthonormalized().inverse() * b.global_basis.orthonormalized()
	stats.bonds += 1
	for body in [a, b]:
		if body is RigidBody3D and "prop_id" in body:
			body.sleeping = false
			if Net.online() and Net.is_server and body.owner_peer != 1: Props.take_back(body)
	bl.joint = _make_joint(a, b, at)
	stats.events.append({"ev": "bond", "id": bl.id, "a": _ref(a), "b": _ref(b)})
	if Net.online() and Net.is_server: _blob_bond.rpc(bl.id, _ref(b), bl.b_local)

func _make_joint(a: Node3D, b: Node3D, at: Vector3) -> Generic6DOFJoint3D:
	var j := Generic6DOFJoint3D.new(); j.name = "Glue"
	add_child(j)
	j.global_transform = Transform3D(Basis(), at)
	j.exclude_nodes_from_collision = false                    # still touching: a glued car still leans on the wall
	var ma: float = a.mass if a is RigidBody3D else 1e6
	var mb: float = b.mass if b is RigidBody3D and _dyn(b) else 1e6
	var m: float = min(ma, mb)
	var i_ap: float = m * 0.02                                # (a rough inertia for the twist damping)
	for ax in ["x", "y", "z"]:
		j.set("linear_limit_%s/enabled" % ax, false)
		j.set("linear_spring_%s/enabled" % ax, true)
		j.set("linear_spring_%s/stiffness" % ax, K_LIN)
		j.set("linear_spring_%s/damping" % ax, 2.0 * GLUE_ZETA * sqrt(K_LIN * m))
		j.set("linear_spring_%s/equilibrium_point" % ax, 0.0)
		j.set("angular_limit_%s/enabled" % ax, false)
		j.set("angular_spring_%s/enabled" % ax, true)
		j.set("angular_spring_%s/stiffness" % ax, K_ANG)
		j.set("angular_spring_%s/damping" % ax, 2.0 * GLUE_ZETA * sqrt(K_ANG * i_ap))
		j.set("angular_spring_%s/equilibrium_point" % ax, 0.0)
	j.node_a = j.get_path_to(a)
	j.node_b = j.get_path_to(b) if b is PhysicsBody3D else NodePath("")
	return j

func _remove(id: int, why: String) -> void:
	var bl = blobs.get(id)
	if bl == null: return
	blobs.erase(id)
	if bl.mi and is_instance_valid(bl.mi): bl.mi.queue_free()
	if bl.get("joint") != null and is_instance_valid(bl.joint): bl.joint.queue_free()
	if why == "break": stats.breaks += 1
	elif why == "life": stats.dissolved += 1
	stats.events.append({"ev": why, "id": id, "t": snappedf(float(bl.t), 0.01)})
	for body in [bl.a, bl.b]:                                             # let go: it falls / moves on at once
		if body is RigidBody3D and is_instance_valid(body): body.sleeping = false
	if Net.online() and Net.is_server: _blob_gone.rpc(id, why)

## is this prop held by web glue right now? (props.gd: glued props stay server-owned)
func is_glued(p: Node) -> bool:
	for id in blobs:
		var bl = blobs[id]
		if bl.b != null and (bl.a == p or bl.b == p): return true
	return false

func glue_count(p: Node, other: Node = null) -> int:
	var n := 0
	for id in blobs:
		var bl = blobs[id]
		if bl.b != null and (bl.a == p or bl.b == p) and (other == null or bl.a == other or bl.b == other): n += 1
	return n

static func _is_person(c) -> bool:
	var n: Node = c as Node
	for _i in 6:
		if n == null: return false
		if n.has_method("push_pose") or n.is_in_group("remote_hand") or n.get("rig_kind") != null: return true
		n = n.get_parent()
	return false

static func _glueable(c) -> bool:
	return c is StaticBody3D or (c is RigidBody3D and "prop_id" in c) or c is CSGShape3D

static func _static_like(c) -> bool:
	if c is StaticBody3D or c is CSGShape3D: return true
	return c is RigidBody3D and (c.get("fixed") == true or c.get("docked") == true)

# ---------------------------------------------------------------- the glue's physics (authority only)
func _physics_process(delta: float) -> void:
	_step_balls(delta)
	if blobs.is_empty(): return
	var auth := _auth()
	var by_pair := {}
	for id in blobs.keys():
		var bl = blobs.get(id)
		if bl == null: continue
		bl.t = float(bl.t) + delta * time_scale_test
		if not is_instance_valid(bl.a) or (bl.b != null and not is_instance_valid(bl.b)) or bl.a.get_meta("broken", false) or (bl.b != null and bl.b.get_meta("broken", false)):
			if auth: _remove(id, "gone")
			else: _drop_visual(id)
			continue
		if auth and float(bl.t) >= GLUE_LIFE: _remove(id, "life"); continue
		_place(bl)
		if not auth: continue
		if bl.b == null: _try_bond(bl); continue
		var key := "%d|%d" % [bl.a.get_instance_id(), bl.b.get_instance_id()]
		if not by_pair.has(key): by_pair[key] = []
		by_pair[key].append(bl)
	if not auth: return
	for key in by_pair: _pair_check(by_pair[key])

func _strength_k(bl) -> float:
	var t: float = bl.t
	return 1.0 if t < FADE_AT else clamp((GLUE_LIFE - t) / (GLUE_LIFE - FADE_AT), 0.0, 1.0)

## the glue's load from each blob's own spring stretch (+ twist): the most overloaded blob of a pair may let go this step
func _pair_check(list: Array) -> void:
	var a: Node3D = list[0].a; var b: Node3D = list[0].b
	var worst = null; var worst_u := 1.0
	for bl in list:
		var pa: Vector3 = a.global_transform * (bl.a_local as Vector3)
		var pb: Vector3 = b.global_transform * (bl.b_local as Vector3)
		var e := b.global_basis.orthonormalized() * (a.global_basis.orthonormalized() * (bl.rel0 as Basis)).inverse()
		var ang := e.get_rotation_quaternion().get_angle()
		if ang > PI: ang = TAU - ang
		var s: float = BLOB_STRENGTH * _strength_k(bl)
		var f: float = K_LIN * (pb - pa).length(); var tq: float = K_ANG * ang
		var u: float = f / max(s, 1e-3) + tq / max(s * BLOB_LEVER, 1e-3)
		bl["util"] = u; bl["force"] = f
		stats.max_util = max(stats.max_util, u)
		if u > worst_u: worst_u = u; worst = bl
	if worst != null: _remove(worst.id, "break")

static func _inv_i_max(m: Basis) -> float:                       # Gershgorin bound on the largest eigenvalue (conservative)
	return max(abs(m.x.x) + abs(m.y.x) + abs(m.z.x), max(abs(m.x.y) + abs(m.y.y) + abs(m.z.y), abs(m.x.z) + abs(m.y.z) + abs(m.z.z)))

static func _dyn(n: Node3D) -> RigidBody3D:
	if n is RigidBody3D and not (n as RigidBody3D).freeze and n.get("fixed") != true and n.get("docked") != true: return n
	return null

# ---------------------------------------------------------------- looks (everyone)
func _show(bl: Dictionary) -> void:
	if _headless or bl.mi != null: return
	bl.mi = WebLook.make_blob(self)
	bl.mi.top_level = true
	_place(bl)

func _place(bl: Dictionary) -> void:
	if bl.mi == null or not is_instance_valid(bl.a): return
	var xf: Transform3D = bl.a.global_transform
	bl.mi.global_transform = Transform3D(WebLook.basis_z(xf.basis * (bl.n_local as Vector3)), xf * (bl.a_local as Vector3))
	var left: float = float(bl.life) - float(bl.t)
	bl.mi.set_instance_shader_parameter("fade", clamp(left / (GLUE_LIFE - FADE_AT), 0.0, 1.0))

func _drop_visual(id: int) -> void:
	var bl = blobs.get(id)
	if bl == null: return
	if bl.mi and is_instance_valid(bl.mi): bl.mi.queue_free()
	blobs.erase(id)

# ---------------------------------------------------------------- network (server → everyone)
func _ref(n: Node) -> String:
	if n is RigidBody3D and "prop_id" in n: return "p:" + str(n.prop_id)
	if Net.world and Net.world.is_ancestor_of(n): return "w:" + str(Net.world.get_path_to(n))
	return ""

func _deref(r: String) -> Node3D:
	if r.begins_with("p:"): return Props._props.get(r.substr(2)) as Node3D
	if r.begins_with("w:") and Net.world: return Net.world.get_node_or_null(NodePath(r.substr(2))) as Node3D
	return null

@rpc("authority", "reliable")
func _blob_add(id: int, a_ref: String, a_local: Vector3, n_local: Vector3, life_left: float) -> void:
	var a := _deref(a_ref)
	if a == null: return
	var bl := {"id": id, "a": a, "a_local": a_local, "n_local": n_local, "b": null, "b_local": Vector3.ZERO, "rel0": Basis(),
		"t": GLUE_LIFE - life_left, "life": GLUE_LIFE, "mi": null, "joint": null}
	blobs[id] = bl
	_show(bl)

@rpc("authority", "reliable")
func _blob_bond(id: int, b_ref: String, b_local: Vector3) -> void:
	var bl = blobs.get(id)
	if bl == null: return
	bl.b = _deref(b_ref); bl.b_local = b_local
	stats.bonds += 1

@rpc("authority", "reliable")
func _blob_gone(id: int, why: String) -> void:
	if why == "break": stats.breaks += 1
	_drop_visual(id)

func send_all_to(peer: int) -> void:
	for id in blobs:
		var bl = blobs[id]
		var ar := _ref(bl.a)
		if ar == "": continue
		_blob_add.rpc_id(peer, id, ar, bl.a_local, bl.n_local, float(bl.life) - float(bl.t))
		if bl.b != null: _blob_bond.rpc_id(peer, id, _ref(bl.b), bl.b_local)

## for tests / bots: every blob as plain data
func describe() -> Array:
	var out := []
	for id in blobs:
		var bl = blobs[id]
		out.append({"id": id, "a": _ref(bl.a) if is_instance_valid(bl.a) else "", "b": _ref(bl.b) if bl.b != null and is_instance_valid(bl.b) else "",
			"left": snappedf(float(bl.life) - float(bl.t), 0.1), "util": snappedf(float(bl.get("util", 0.0)), 0.01)})
	return out
