extends Node
## WEB BALLS + GLUE (Zeke 10-25: "double-tapping grip makes you shoot BALLS OF WEB that can STICK THINGS TOGETHER for
## about 2 MINUTES — objects together, or to a wall or the ground … the web needs a STRENGTH — I might need more than
## about 12 webs to stick a CAR to a building"). Lives at /root/Net/Powers/WebGlue (powers.gd makes it) — same path on
## every peer for the RPCs.
##
## A BALL is a wad of web (≈ 50 g) thrown from the hand (+ your own velocity) in a straight line (spec below). It
## splats where it lands: a BLOB stuck to that thing (prop or static world). A blob is STICKY — it glues its thing to the
## first OTHER thing touching it (within its reach, size_radius_m: a crate on the floor, two crates side by side, a mug thrown at a blob on a
## wall). Each blob lasts GLUE_LIFE (≈ 2 min: full strength to FADE_AT, then weaker, then it dissolves to nothing).
## A BOND is a Jolt Generic6DOFJoint3D at the blob with every axis FREE but SPRUNG (linear K_LIN N/m, twist K_ANG
## N·m/rad): Jolt solves springs implicitly (stable at any stiffness — an explicit force-spring was unstable on small props
## at 90 Hz and sagged 23 cm, measured), contacts stay on (a car glued to a wall still leans on it), and because a spring's
## force IS k·x the glue knows EXACTLY what it carries — Godot's joints can't report their force, and the glue needs a
## breaking strength:
##   · each blob breaks when k·|x|/S + k_θ·|θ|/T > 1 (S = BLOB_STRENGTH, T = S × BLOB_LEVER) — one blob per pair per step
##     (the glue PEELS: once one lets go the rest carry more). Blobs on a pair act in PARALLEL and share the load the way
##     real glue spots do — by geometry (a car's weight hangs mostly off its TOP blobs; the wall carries the bottom).
## SPEC 10-25 (Zeke + Vale §5): a ball flies WRIST-FORWARD with NO gravity drop and NO aim assist; an invisible aim ray
## only picks its SPEED (distance / ball_arrive_s, clamped) so far shots arrive as fast as near ones; it INHERITS your
## velocity (swing drift ⇒ aiming takes skill); its impact impulse is CAPPED separately. Two MATERIALS per hand: STICKY
## (strong adhesion, stiff) and ELASTIC (weaker adhesion, ~6× the stretch). Three SIZES: normal / large / extra-large =
## more material ⇒ more contact LINKS spread over a bigger patch (more total capacity, not stronger chemistry). A torn
## bond leaves RESIDUE on both sides (residue_s). Numbers: web_tuning.gd. Hands of UNPOWERED players stick to sticky
## blobs (sticky_near(); power_web_vr peels them) — powered players never get glued.
## Strength numbers + the derivation → research/web_strength_visuals_2026-10-25.md (+ the measured car table in vr_iris.md).
## MULTIPLAYER: the SERVER owns every ball + blob (it simulates the props they glue — glued props stay server-owned and
## can't be claimed, props.gd asks is_glued()). A client's ball: shown at once on its own screen (prediction), sent up
## (_ball_up: power + origin checked), the server throws the real one and tells everyone else (_ball_down, for the look).
## Blobs: _blob_add / _blob_bond / _blob_gone to everyone; late joiners get all of them (send_all_to).

const WebLook := preload("res://scripts/web_look.gd")
const WebTuning := preload("res://scripts/web_tuning.gd")
var T = WebTuning.get_tuning()
var GLUE_LIFE: float:
	get: return float(T.glue_life_s)
var FADE_AT: float:
	get: return float(T.glue_life_s) - float(T.glue_fade_s)
var BLOB_STRENGTH: float:
	get: return float(T.blob_strength_n)
const BLOB_LEVER := 0.06          ## m — its twist strength = S × this (a 6 cm splat)
const TWIST_AT_T := 0.05          ## rad — …and twists this much at its full twist strength
const GLUE_ZETA := 0.8
const MAX_BLOBS := 240
## (DK-60, Zeke VR 11-08: "lag after shooting MANY webs") — every web ball that sticks is a PATCH (1 / 3 / 9 blobs for
## normal / large / XL); one player keeps at most this many patches: the next one dissolves their OLDEST patch whole (no
## half-patches). 48 ≫ the ~12 webs that hold a car to a building, so building is never cut short by it.
const MAX_PATCHES_PER_PLAYER := 48
## (DK-60) a blob on a wall/the ground that hasn't found anything to glue looks for one (a sphere query) every tick while
## FRESH, then every BOND_RETRY_TICKS ticks (staggered by id). Only props can bond to a static blob (wall ↔ wall holds
## nothing), so its query asks for props only. Measured: --nettest=webmany W3.
const BOND_FRESH_S := 0.5
const BOND_RETRY_TICKS := 3          ## (a mug bouncing off the wall stays within a blob's 8 cm reach ~4 ticks: 3 still catches it)
var _tick := 0
var _busy := {}                       ## ids visited EVERY tick
var _idle_b := [{}, {}, {}]           ## IDLE ids (see _physics_process), bucket id % BOND_RETRY_TICKS — one bucket a tick
func _forget(id: int) -> void:
	blobs.erase(id); _busy.erase(id); _idle_b[id % BOND_RETRY_TICKS].erase(id)
const ORIGIN_SLACK := 3.0         ## server: a ball may start this far from where it last saw the thrower's hand

var blobs := {}                   ## id -> {id, a, a_local, n_local, b, b_local, rel0 (Basis), t, life, mi}
var balls: Array = []             ## {id, p, v, t, shooter, real (authoritative?), mi}
var stats := {"balls": 0, "blobs": 0, "bonds": 0, "breaks": 0, "dissolved": 0, "max_util": 0.0, "events": []}
var _next := 1
var _headless := DisplayServer.get_name() == "headless"
var time_scale_test := 1.0        ## tests: blob lifetime runs this many × faster (never set in play)

func _auth() -> bool: return not Net.online() or Net.is_server

# ---------------------------------------------------------------- balls
## the local player throws a ball (VR double-tap grip / desktop middle mouse): from `origin` along `dir` (wrist-forward),
## + my own velocity. size 0/1/2 = normal/large/XL, mat "sticky"|"elastic". shooter_body = my own body (excluded).
func fire_ball(origin: Vector3, dir: Vector3, player_vel := Vector3.ZERO, shooter_body: Node = null, size := 0, mat := "sticky") -> Vector3:
	if not origin.is_finite() or not dir.is_finite() or dir.length() < 0.01: return Vector3.ZERO
	dir = dir.normalized()
	var vel := dir * aim_speed(origin, dir, shooter_body) + player_vel
	vel = vel.limit_length(float(T.ball_max_mps) + 45.0)
	size = clampi(size, 0, 2); if mat != "elastic": mat = "sticky"
	if _auth():
		_spawn_ball(origin, vel, Net.powers.my_key(), true, shooter_body, size, mat)
	else:
		_spawn_ball(origin, vel, multiplayer.get_unique_id(), false, shooter_body, size, mat)     # what I see right away
		_ball_up.rpc_id(1, origin, vel, size, mat)
	return vel

## the INVISIBLE AIM RAY: only the launch SPEED comes from it (distance / arrive time, clamped) — never the direction
func aim_speed(origin: Vector3, dir: Vector3, shooter_body: Node = null) -> float:
	var far: float = float(T.ball_max_mps) * float(T.ball_arrive_s)
	var d := far
	if is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * far, Layers.WORLD | Layers.PROPS)
		if shooter_body is CollisionObject3D: q.exclude = [(shooter_body as CollisionObject3D).get_rid()]
		var h := get_viewport().world_3d.direct_space_state.intersect_ray(q)
		if not h.is_empty(): d = origin.distance_to(h.position)
	return clamp(d / float(T.ball_arrive_s), float(T.ball_min_mps), float(T.ball_max_mps))

func _spawn_ball(origin: Vector3, vel: Vector3, shooter: int, real: bool, shooter_body: Node = null, size := 0, mat := "sticky") -> void:
	var b := {"id": _next, "p": origin, "v": vel, "t": 0.0, "shooter": shooter, "real": real, "mi": null, "ex": [], "size": size, "mat": mat}
	_next += 1
	if shooter_body is CollisionObject3D: b.ex = [(shooter_body as CollisionObject3D).get_rid()]
	if not _headless:
		b.mi = WebLook.make_ball(self); b.mi.global_position = origin
		b.mi.scale = Vector3.ONE * (pow(float(T.size_material[size]), 1.0 / 3.0) if size < 2 else 2.6)   # (XL = a balled-up NET)
		b.mi.set_instance_shader_parameter("elastic", 1.0 if mat == "elastic" else 0.0)
	balls.append(b)
	if real: stats.balls += 1
	stats.events.append({"ev": "ball", "v": [snappedf(vel.x, 0.01), snappedf(vel.y, 0.01), snappedf(vel.z, 0.01)], "size": size, "mat": mat, "real": real})

@rpc("any_peer", "reliable")
func _ball_up(origin: Vector3, vel: Vector3, size: int, mat: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "web") or not origin.is_finite() or not vel.is_finite(): return
	if Net.powers.power_of(id) != "web": return
	var r = Net._remotes.get(id)
	if r == null: return
	var hp: Vector3 = r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position
	if hp.distance_to(origin) > ORIGIN_SLACK + 2.0: return                     # (head ↔ hand ≤ ~1 m, + latency)
	vel = vel.limit_length(float(T.ball_max_mps) + 45.0)
	size = clampi(size, 0, 2); if mat != "elastic": mat = "sticky"
	_spawn_ball(origin, vel, id, true, r.body if r.get("body") is CollisionObject3D else null, size, mat)
	for other in Net.names.keys(): if other != id: _ball_down.rpc_id(other, origin, vel, size, mat)

@rpc("authority", "reliable")
func _ball_down(origin: Vector3, vel: Vector3, size: int, mat := "sticky") -> void:
	_spawn_ball(origin, vel, 0, false, null, size, mat)

func _step_balls(dt: float) -> void:
	if balls.is_empty(): return
	var space := get_viewport().world_3d.direct_space_state if is_inside_tree() else null
	if space == null: return
	for i in range(balls.size() - 1, -1, -1):        # NO gravity drop in flight (spec §5)
		var b: Dictionary = balls[i]
		b.t = float(b.t) + dt
		var p0: Vector3 = b.p
		var p1: Vector3 = p0 + (b.v as Vector3) * dt
		var q := PhysicsRayQueryParameters3D.create(p0, p1, Layers.WORLD | Layers.PROPS | Layers.HELD)
		q.exclude = b.ex
		# (9HF-19) FROM INSIDE: an NPC running AT the ball swallows the next segment's start (Spar at 3.6 m/s: the ray ended 7 mm
		# short of his capsule, the next one began inside it ⇒ no hit, the ball flew through — web_npc_unit G1). Only an NPC may take
		# a start-inside hit; anything else the ball starts inside is skipped as before (webglue S5: a far shot starts inside city geometry).
		q.hit_from_inside = true
		var hit := {}
		for _k in 4:
			hit = space.intersect_ray(q)
			if hit.is_empty() or not (_is_person(hit.collider) or (hit.normal == Vector3.ZERO and _npc(hit.collider) == null)): break
			var ex: Array[RID] = q.exclude.duplicate(); ex.append(hit.collider.get_rid()); q.exclude = ex; hit = {}   # (fly past people)
		if not hit.is_empty():
			var hn: Vector3 = hit.normal if hit.normal != Vector3.ZERO else -(b.v as Vector3).normalized()
			if b.real: _splat(hit.collider, hit.position, hn, b.v, int(b.size), str(b.mat), int(b.shooter))
			_free_ball(i); continue
		b.p = p1
		if b.mi: b.mi.global_position = p1
		if float(b.t) > float(T.ball_life_s): _free_ball(i)

func _free_ball(i: int) -> void:
	var b: Dictionary = balls[i]
	if b.mi and is_instance_valid(b.mi): b.mi.queue_free()
	balls.remove_at(i)

# ---------------------------------------------------------------- blobs
## the authority: a ball landed on `col` at `at` (surface normal `n`): it spreads into a PATCH — `links` adhesive contact
## points over its footprint (a larger ball = more links over a bigger area), each a sticky blob of its share of the material
func _splat(col: Object, at: Vector3, n: Vector3, v: Vector3, size := 0, mat := "sticky", owner := -1) -> void:
	if col == null or _is_person(col) or not _glueable(col): return
	if owner >= 0: _cap_owner(owner, MAX_PATCHES_PER_PLAYER - 1)
	var a: Node3D = _npc(col) if _npc(col) else col                    # (9HF-19) a hit on an NPC's hand sticks to the NPC
	var material: float = float(T.size_material[size])
	if a is RigidBody3D and "prop_id" in a:
		if Net.online() and a.owner_peer != 1: Props.glue_take(a)          # (thrown / held by a client: the server takes it — co-op on:
		                                                                   #  held, every hand stays on it, Props step 6 R4)
		var imp: Vector3 = (v * float(T.ball_kg) * material).limit_length(float(T.impact_cap_ns) * min(material, 3.0))   # capped: a far shot can't hit like a truck
		if not a.freeze: PhysSafe.impulse_at(a, imp, at - a.global_position, "web_glue.gd:_splat")
		stats.last_impact = imp.length()
	var links: int = int(T.size_links[size])
	var r: float = float(T.size_radius_m[size])
	var patch := _next
	var each: float = float(T.blob_strength_n) * material / links * (float(T.elastic_strength) if mat == "elastic" else 1.0)
	add_blob(a, at, n, -1.0, mat, size, true, each, patch, owner)
	if links > 1 and is_inside_tree():
		var x := n.cross(Vector3.UP); if x.length() < 0.1: x = n.cross(Vector3.RIGHT)
		x = x.normalized(); var y := n.cross(x)
		var space := get_viewport().world_3d.direct_space_state
		for k in links - 1:
			var ang := TAU * k / (links - 1)
			var ring := 0.6 if (size < 2 or k % 2 == 1) else 0.25          # the XL NET (10-29): an inner + an outer ring of links
			var p := at + (x * cos(ang) + y * sin(ang)) * r * ring
			var q := PhysicsRayQueryParameters3D.create(p + n * 0.1, p - n * 0.15, Layers.WORLD | Layers.PROPS)   # the patch lies ON what's there
			var h := space.intersect_ray(q)
			if h.is_empty() or _is_person(h.collider) or not _glueable(h.collider): continue
			add_blob(h.collider, h.position, h.normal, -1.0, mat, size, false, each, patch, owner)

## a blob on `a` at world point `at` (normal n) — tests call this directly. → the blob id
func add_blob(a: Node3D, at: Vector3, n: Vector3, life := -1.0, mat := "sticky", size := 0, show := true, strength := -1.0, patch := -1, owner := -1) -> int:
	if life < 0.0: life = GLUE_LIFE
	if blobs.size() >= MAX_BLOBS:                                         # the oldest one dissolves
		var oldest := -1; var ot := -1.0
		for id in blobs: if float(blobs[id].t) > ot: ot = float(blobs[id].t); oldest = id
		_remove(oldest, "max")
	var id := _next; _next += 1
	var inv := a.global_transform.affine_inverse()
	if strength < 0.0: strength = float(T.blob_strength_n) * (float(T.elastic_strength) if mat == "elastic" else 1.0)
	var bl := {"id": id, "a": a, "a_local": inv * at, "n_local": (inv.basis * n).normalized(), "b": null, "b_local": Vector3.ZERO,
		"rel0": Basis(), "t": GLUE_LIFE - life, "life": GLUE_LIFE, "mi": null, "joint": null, "mat": mat, "size": size, "show": show,
		"strength": strength, "stretch": float(T.elastic_stretch_m) if mat == "elastic" else float(T.sticky_stretch_m),
		"r": float(T.size_radius_m[size]) if show else float(T.size_radius_m[0]), "patch": patch if patch >= 0 else id, "residue": false, "owner": owner, "born": Engine.get_physics_frames()}
	blobs[id] = bl; _busy[id] = true
	stats.blobs += 1
	_show(bl)
	if Net.online() and Net.is_server: _blob_add.rpc(id, _ref(a), bl.a_local, bl.n_local, life, mat, size, show)
	_try_bond(bl)
	return id

## (DK-60) keep `owner`'s web-ball patches to `keep`: dissolve their OLDEST patches whole (residue blobs of theirs go too)
func _cap_owner(owner: int, keep: int) -> void:
	var age := {}                                                         # patch -> its oldest blob's age
	for id in blobs:
		var bl = blobs[id]
		if int(bl.get("owner", -1)) != owner: continue
		var pt: int = int(bl.patch)
		age[pt] = maxf(float(age.get(pt, -INF)), float(bl.t))
	if age.size() <= keep: return
	var order := age.keys()
	order.sort_custom(func(x, y): return float(age[x]) > float(age[y]) or (float(age[x]) == float(age[y]) and int(x) < int(y)))
	var drop := {}
	for k in age.size() - keep: drop[order[k]] = true
	for id in blobs.keys():
		var bl = blobs.get(id)
		if bl != null and int(bl.get("owner", -1)) == owner and drop.has(int(bl.patch)): _remove(id, "max")
	stats.capped = int(stats.get("capped", 0)) + drop.size()

var _queries := {}                ## (DK-60) radius -> a reused sphere query (was a new shape + params per blob per tick)
func _bond_query(r: float) -> PhysicsShapeQueryParameters3D:
	var q: PhysicsShapeQueryParameters3D = _queries.get(r)
	if q == null:
		q = PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = r; q.shape = sp
		_queries[r] = q
	return q

func _try_bond(bl: Dictionary) -> bool:
	if bl.b != null or not is_inside_tree(): return false
	var a: Node3D = bl.a
	if not is_instance_valid(a): return false
	var at: Vector3 = a.global_transform * (bl.a_local as Vector3)
	if bl.residue or _npc(a): return false                              # (9HF-19) a web ON an NPC holds it by itself (holds())
	var q := _bond_query(float(bl.r)); q.transform = Transform3D(Basis(), at)
	q.collision_mask = Layers.PROPS if _static_like(a) else (Layers.WORLD | Layers.PROPS)   # (DK-60) static ↔ static is skipped below anyway
	q.exclude = [(a as CollisionObject3D).get_rid()] if a is CollisionObject3D else []   # (the query is reused: always reset)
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
			if Net.online() and Net.is_server and body.owner_peer != 1: Props.glue_take(body)
	if not (_npc(a) or _npc(b)):                                        # (9HF-19) an NPC is a kinematic capsule: holds() stops it, no joint
		bl.joint = _make_joint(a, b, at, float(bl.strength) / float(bl.stretch), float(bl.strength) * BLOB_LEVER / TWIST_AT_T)
	stats.events.append({"ev": "bond", "id": bl.id, "a": _ref(a), "b": _ref(b)})
	if Net.online() and Net.is_server: _blob_bond.rpc(bl.id, _ref(b), bl.b_local)

func _make_joint(a: Node3D, b: Node3D, at: Vector3, K_LIN: float, K_ANG: float) -> Generic6DOFJoint3D:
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
	_forget(id)
	if why == "break": _residue(bl)
	if bl.mi and is_instance_valid(bl.mi): bl.mi.queue_free()
	if bl.get("joint") != null and is_instance_valid(bl.joint): bl.joint.queue_free()
	if why == "break": stats.breaks += 1
	elif why == "life": stats.dissolved += 1
	stats.events.append({"ev": why, "id": id, "t": snappedf(float(bl.t), 0.01)})
	for body in [bl.a, bl.b]:                                             # let go: it falls / moves on at once
		if is_instance_valid(body) and body is RigidBody3D: body.sleeping = false
	if Net.online() and Net.is_server: _blob_gone.rpc(id, why)

## a torn bond leaves residue on BOTH sides for residue_s (not sticky: torn glue doesn't re-grab) — spec §5
func _residue(bl: Dictionary) -> void:
	if not is_inside_tree(): return
	var a: Node3D = bl.a; var b = bl.b
	if not is_instance_valid(a): return
	var at: Vector3 = a.global_transform * (bl.a_local as Vector3)
	var n: Vector3 = a.global_basis * (bl.n_local as Vector3)
	for side in [[a, at, n], [b, at, -n]]:
		if side[0] == null or not is_instance_valid(side[0]): continue
		var rid := _next; _next += 1
		var body: Node3D = side[0]
		var inv := body.global_transform.affine_inverse()
		var rb := {"id": rid, "a": body, "a_local": inv * (side[1] as Vector3), "n_local": (inv.basis * (side[2] as Vector3)).normalized(), "b": null,
			"b_local": Vector3.ZERO, "rel0": Basis(), "t": GLUE_LIFE - float(T.residue_s), "life": GLUE_LIFE, "mi": null, "joint": null,
			"mat": bl.mat, "size": 0, "show": bool(bl.show), "strength": 0.0, "stretch": 1.0, "r": 0.0, "patch": bl.patch, "residue": true,
			"owner": int(bl.get("owner", -1)), "born": Engine.get_physics_frames()}
		blobs[rid] = rb; _busy[rid] = true
		_show(rb)
		if rb.mi: rb.mi.scale = Vector3(0.7, 0.7, 0.4)
		stats.residues = int(stats.get("residues", 0)) + 1

## a STICKY (not residue) blob within r of p → its world point, else Vector3.INF (unpowered hands stick to these)
func sticky_near(p: Vector3, r: float) -> Vector3:
	for id in blobs:
		var bl = blobs[id]
		if bl.residue or bl.mat != "sticky" or not is_instance_valid(bl.a): continue
		var at: Vector3 = bl.a.global_transform * (bl.a_local as Vector3)
		if at.distance_to(p) < r + float(bl.r) * 0.5: return at
	return Vector3.INF

## is this prop held by web glue right now? (props.gd: glued props stay server-owned)
func is_glued(p: Node) -> bool:
	for id in blobs:
		var bl = blobs[id]
		if bl.b != null and not bl.residue and (bl.a == p or bl.b == p): return true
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
	return c is StaticBody3D or (c is RigidBody3D and "prop_id" in c) or c is CSGShape3D or _npc(c) != null

## (9HF-19, Zeke 11-28 "web glue vs NPCs — check it holds them") the NPC a body belongs to (its capsule or a hand), else null
static func _npc(c) -> Node:
	if not (c is Node) or not (c as Node).is_inside_tree(): return null
	if (c as Node).is_in_group("npc"): return c
	if not (c as Node).has_meta("npc"): return null                       # its hands + ragdoll parts carry its key (damage.target_key)
	for n in (c as Node).get_tree().get_nodes_in_group("npc"): if n.get_meta("npc", "") == c.get_meta("npc"): return n
	return null

const NPC_PULL_N := 900.0          ## [inf] what a person straining against the glue pulls (~1.2× body weight): one sticky ball (1550 N) holds an NPC
## server: is NPC n held — the live sticky strength ON it or bonded TO it (a floor/wall patch it walked into) ≥ NPC_PULL_N
func holds(n: Node) -> bool:
	var s := 0.0
	for id in blobs:
		var bl = blobs[id]
		if not bl.residue and (bl.a == n or bl.b == n): s += float(bl.strength) * _strength_k(bl)
	return s >= NPC_PULL_N

static func _static_like(c) -> bool:
	if c is StaticBody3D or c is CSGShape3D: return true
	return c is RigidBody3D and (c.get("fixed") == true or c.get("docked") == true)

# ---------------------------------------------------------------- the glue's physics (authority only)
func _physics_process(delta: float) -> void:
	_step_balls(delta)
	_tick += 1
	if blobs.is_empty(): return
	var auth := _auth()
	var by_pair := {}
	var now_f: int = Engine.get_physics_frames()
	# (DK-60) an IDLE blob — on a wall/the ground, glued to nothing, past its first BOND_FRESH_S, not yet fading — is visited
	# every BOND_RETRY_TICKS ticks (its bucket) with the time it missed; the rest every tick. Walking every blob every tick
	# was the webs' biggest line once the strands were cheap (~11 µs a blob a tick; --nettest=webmany W3)
	var bucket: Dictionary = _idle_b[_tick % BOND_RETRY_TICKS]
	for id in _busy.keys() + bucket.keys():
		var bl = blobs.get(id)
		if bl == null: _forget(id); continue
		var step: float = delta * float(clampi(now_f - int(bl.get("seen", now_f - 1)), 1, BOND_RETRY_TICKS))
		bl["seen"] = now_f
		bl.t = float(bl.t) + step * time_scale_test
		if not is_instance_valid(bl.a) or (bl.b != null and not is_instance_valid(bl.b)) or bl.a.get_meta("broken", false) or (bl.b != null and bl.b.get_meta("broken", false)):
			if auth: _remove(id, "gone")
			else: _drop_visual(id)
			continue
		if auth and float(bl.t) >= GLUE_LIFE: _remove(id, "life"); continue
		_place(bl)
		if not auth: continue
		if bl.b == null:
			if bl.residue: continue
			var age_s: float = float(now_f - int(bl.get("born", 0))) / float(Engine.physics_ticks_per_second)
			if _try_bond(bl): _set_idle(id, false); continue
			_set_idle(id, age_s > BOND_FRESH_S and _static_like(bl.a) and float(bl.t) < FADE_AT)
			continue
		_set_idle(id, false)
		var key := "%d|%d" % [bl.a.get_instance_id(), bl.b.get_instance_id()]
		if not by_pair.has(key): by_pair[key] = []
		by_pair[key].append(bl)
	if not auth: return
	for key in by_pair: _pair_check(by_pair[key])

func _set_idle(id: int, on: bool) -> void:
	var bk: Dictionary = _idle_b[id % BOND_RETRY_TICKS]
	if on == bk.has(id): return
	if on: bk[id] = true; _busy.erase(id)
	else: bk.erase(id); _busy[id] = true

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
		var s: float = float(bl.strength) * _strength_k(bl)
		var k_lin: float = float(bl.strength) / float(bl.stretch); var k_ang: float = float(bl.strength) * BLOB_LEVER / TWIST_AT_T
		var f: float = k_lin * (pb - pa).length(); var tq: float = k_ang * ang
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
	if _headless or bl.mi != null or not bl.get("show", true): return
	bl.mi = WebLook.make_blob(self)
	bl.mi.top_level = true
	if int(bl.get("size", 0)) > 0: bl.mi.scale = Vector3.ONE * (float(T.size_radius_m[int(bl.size)]) / float(T.size_radius_m[0]))
	bl.mi.set_instance_shader_parameter("elastic", 1.0 if str(bl.get("mat", "sticky")) == "elastic" else 0.0)   # (10-29 looks)
	bl.mi.set_instance_shader_parameter("net", 1.0 if int(bl.get("size", 0)) == 2 else 0.0)
	_place(bl)

func _place(bl: Dictionary) -> void:
	if bl.mi == null or not is_instance_valid(bl.a): return
	var left: float = float(bl.life) - float(bl.t)
	# (DK-60) a blob on a wall/the ground doesn't move and its fade is flat until the last GLUE_LIFE − FADE_AT s: place it once
	var still: bool = _static_like(bl.a) and not bl.residue and left > GLUE_LIFE - FADE_AT
	if still and bl.get("placed", false): return
	bl["placed"] = still
	var xf: Transform3D = bl.a.global_transform
	var sc: Vector3 = bl.mi.scale
	bl.mi.global_transform = Transform3D(WebLook.basis_z(xf.basis * (bl.n_local as Vector3)).scaled(sc), xf * (bl.a_local as Vector3))
	bl.mi.set_instance_shader_parameter("fade", clamp(left / (float(T.residue_s) if bl.residue else (GLUE_LIFE - FADE_AT)), 0.0, 1.0) * (0.6 if bl.residue else 1.0))

func _drop_visual(id: int) -> void:
	var bl = blobs.get(id)
	if bl == null: return
	if bl.mi and is_instance_valid(bl.mi): bl.mi.queue_free()
	_forget(id)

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
func _blob_add(id: int, a_ref: String, a_local: Vector3, n_local: Vector3, life_left: float, mat: String, size: int, show: bool) -> void:
	var a := _deref(a_ref)
	if OS.get_environment("GLUE_DEBUG") != "": print("[gluedbg] blob_add %d %s found %s (now %d)" % [id, a_ref, a != null, blobs.size()])
	if a == null: return
	var bl := {"id": id, "a": a, "a_local": a_local, "n_local": n_local, "b": null, "b_local": Vector3.ZERO, "rel0": Basis(),
		"t": GLUE_LIFE - life_left, "life": GLUE_LIFE, "mi": null, "joint": null, "mat": mat, "size": size, "show": show, "strength": 0.0,
		"stretch": 1.0, "r": 0.0, "patch": id, "residue": false}
	blobs[id] = bl; _busy[id] = true
	_show(bl)

@rpc("authority", "reliable")
func _blob_bond(id: int, b_ref: String, b_local: Vector3) -> void:
	var bl = blobs.get(id)
	if bl == null: return
	bl.b = _deref(b_ref); bl.b_local = b_local
	if OS.get_environment("GLUE_DEBUG") != "": print("[gluedbg] blob_bond %d %s found %s" % [id, b_ref, bl.b != null])
	stats.bonds += 1

@rpc("authority", "reliable")
func _blob_gone(id: int, why: String) -> void:
	if why == "break":
		stats.breaks += 1
		var bl = blobs.get(id)
		if bl != null: _residue(bl)
	_drop_visual(id)

func send_all_to(peer: int) -> void:
	for id in blobs:
		var bl = blobs[id]
		var ar := _ref(bl.a)
		if ar == "": continue
		if bl.residue: continue
		_blob_add.rpc_id(peer, id, ar, bl.a_local, bl.n_local, float(bl.life) - float(bl.t), str(bl.mat), int(bl.size), bool(bl.show))
		if bl.b != null: _blob_bond.rpc_id(peer, id, _ref(bl.b), bl.b_local)

## for tests / bots: every blob as plain data
func describe() -> Array:
	var out := []
	for id in blobs:
		var bl = blobs[id]
		out.append({"id": id, "a": _ref(bl.a) if is_instance_valid(bl.a) else "", "b": _ref(bl.b) if bl.b != null and is_instance_valid(bl.b) else "",
			"left": snappedf(float(bl.life) - float(bl.t), 0.1), "util": snappedf(float(bl.get("util", 0.0)), 0.01), "mat": str(bl.get("mat", "")),
			"size": int(bl.get("size", 0)), "patch": int(bl.get("patch", id)), "residue": bool(bl.get("residue", false))})
	return out
