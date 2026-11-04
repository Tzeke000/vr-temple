extends Node3D
## CRASH-TEST DUMMY — a RAGDOLL (gap list: ragdolls). Ten rigid parts with human-ish masses (pelvis 10, chest 15, head
## 4.5, thighs 7, shins 4, upper arms 2, forearms 1.5 kg — every neighbour within the ~10:1 ratio Jolt's solver needs,
## research §1.3) joined like a body: cone-twist joints at the neck, spine, shoulders and hips (limited swing + twist),
## hinges at the elbows and knees (they only bend one way). Godot-Jolt supports these limits; their soft-limit params
## only warn, so none are set.
## MULTIPLAYER: one simulation — the server's (offline: mine). It streams every part's pose ~20 Hz while the dummy
## moves; everyone else shows frozen copies gliding to those poses. Players reach it through the server's copies of
## their hands and thrown things (both are real colliders there), arrows stick in it, the laser knocks it.
## It STANDS on a post (pelvis welded to it — a ragdoll has no muscles: unsupported it's a heap). Hit it hard enough
## (any part past BREAK_V) and the weld snaps: it goes down as a real ragdoll. STAND UP (button) re-mounts it.
## (10-27, Zeke+Vale spec §7 P1 "the humanoid dummy LAGS on punches"): the server simulated it and the puncher's hand only
## reached the server's copy — a round trip + the 20 Hz stream + a glide later it moved. Now the dummy is CLAIMED like a
## prop (props.gd collision ownership): a player whose hand comes near it simulates it HERE (optimistically, before the
## fist lands) and streams the poses up; the server relays them and takes it back once it's been still a moment.
## (spec §7 P1 "arms flail too freely; legs oscillate much longer than arms"): passive JOINT DAMPING — a relative angular
## velocity torque at every joint, scaled by the child limb's inertia about the joint so every limb rings down on the same
## time constant (a relaxed human limb is near critically damped, Winters "Biomechanics and Motor Control" ch.10 passive
## joint viscosity; B&S ragdoll parts likewise carry per-part drag). Arms and legs now settle together in about a second.
## (spec §7 P1 "arms/hands/face/neck cannot be grabbed"): grab(key, part, at) / move_handle / release — a hand pulls the
## part at the grabbed point through a force-limited spring (your arm's strength, Strength.gd), so you can lead it by the
## wrist or the head and the rest of the body follows through its joints (B&S HandleRagdoll: a limited joint on the part).

const PARTS := {   # name: [shape, size (box x,y,z | capsule r,len | sphere r), local rest position, kg]
	"pelvis": ["box", Vector3(0.30, 0.18, 0.18), Vector3(0, 0.98, 0), 10.0],
	"chest":  ["box", Vector3(0.36, 0.34, 0.20), Vector3(0, 1.26, 0), 15.0],
	"head":   ["sphere", Vector3(0.11, 0, 0), Vector3(0, 1.60, 0), 4.5],
	"thigh_l": ["capsule", Vector3(0.065, 0.42, 0), Vector3(-0.1, 0.70, 0), 7.0],
	"thigh_r": ["capsule", Vector3(0.065, 0.42, 0), Vector3(0.1, 0.70, 0), 7.0],
	"shin_l": ["capsule", Vector3(0.05, 0.42, 0), Vector3(-0.1, 0.27, 0), 4.0],
	"shin_r": ["capsule", Vector3(0.05, 0.42, 0), Vector3(0.1, 0.27, 0), 4.0],
	"arm_l":  ["capsule", Vector3(0.045, 0.28, 0), Vector3(-0.25, 1.28, 0), 2.0],
	"arm_r":  ["capsule", Vector3(0.045, 0.28, 0), Vector3(0.25, 1.28, 0), 2.0],
	"fore_l": ["capsule", Vector3(0.04, 0.26, 0), Vector3(-0.25, 1.0, 0), 1.5],
	"fore_r": ["capsule", Vector3(0.04, 0.26, 0), Vector3(0.25, 1.0, 0), 1.5]}
const JOINTS := [   # [a, b, kind, anchor (local), swing°, twist°]   cone = ball-and-socket with limits; hinge axis = X
	["chest", "pelvis", "cone", Vector3(0, 1.10, 0), 25.0, 20.0],
	["chest", "head", "cone", Vector3(0, 1.47, 0), 40.0, 50.0],
	["chest", "arm_l", "cone", Vector3(-0.22, 1.42, 0), 80.0, 40.0],
	["chest", "arm_r", "cone", Vector3(0.22, 1.42, 0), 80.0, 40.0],
	["arm_l", "fore_l", "hinge", Vector3(-0.25, 1.14, 0), 0.0, 140.0],
	["arm_r", "fore_r", "hinge", Vector3(0.25, 1.14, 0), 0.0, 140.0],
	["pelvis", "thigh_l", "cone", Vector3(-0.1, 0.91, 0), 60.0, 20.0],
	["pelvis", "thigh_r", "cone", Vector3(0.1, 0.91, 0), 60.0, 20.0],
	["thigh_l", "shin_l", "hinge", Vector3(-0.1, 0.49, 0), 0.0, 130.0],
	["thigh_r", "shin_r", "hinge", Vector3(0.1, 0.49, 0), 0.0, 130.0]]
const SEND_HZ := 30.0
const DAMP_TAU := 0.20      ## s: every joint's passive damping time constant (relative ω decays ~e^(−t/τ))
const DAMP_STEP := 0.5      ## stability cap: one tick of damping may remove at most this share of a part's own spin
const CLAIM_R := 0.35       ## m: my hand this close to a part's surface ⇒ I simulate the dummy (before the punch lands)
const KEEP_R := 0.7         ## …and keep it until my hands are this far away and it's been still STILL_S
const STILL_S := 1.0
const GRAB_R := 0.07        ## m: palm this close to a part's surface grabs it
const GRAB_HZ := 5.0        ## the hand-spring's natural frequency (≈ how quickly a led limb catches up)
const GRAB_FMAX := 200.0    ## N cap when no player strength is known (≈ Strength one hand at 80 kg)
var sim_peer := 1           ## who simulates it: 1 = the server (or offline me); a player id while they're at it
var _claim_t := -10.0       ## when I last asked for it (no re-asking for CLAIM_RETRY s)
const CLAIM_RETRY := 1.0
var _still_t := 0.0
var handles := {}           ## key -> {"part": name, "local": Vector3 (in the part), "target": Vector3, "fmax": N}
var _damp_c := {}           ## joint index -> damping coefficient (N·m·s/rad)
var claims := 0             ## (tests) how many times I took it over
const BREAK_J := 11.0       ## N·s of a single hit ⇒ knocked off its post (a hard punch ≈ 2 kg of arm at 6 m/s)
var mounted := true
var _post: StaticBody3D
var _weld: Generic6DOFJoint3D
var bodies := {}            ## name -> RigidBody3D
var _targets := {}          ## name -> Transform3D (followers)
var _send_t := 0.0
var _rest := {}             ## name -> local rest Transform3D
var _sim := true            ## do I simulate it (server / offline)?

func _ready() -> void:
	add_to_group("ragdoll")
	var skin := StandardMaterial3D.new(); skin.albedo_color = Color(0.95, 0.75, 0.15); skin.roughness = 0.6
	var dark := StandardMaterial3D.new(); dark.albedo_color = Color(0.15, 0.15, 0.17); dark.roughness = 0.7
	for n in PARTS:
		var d: Array = PARTS[n]
		var b := RigidBody3D.new(); b.name = "Dummy_" + n
		var cs := CollisionShape3D.new(); var mi := MeshInstance3D.new()
		match d[0]:
			"box":
				var sh := BoxShape3D.new(); sh.size = d[1]; cs.shape = sh
				var bm := BoxMesh.new(); bm.size = d[1]; mi.mesh = bm
			"sphere":
				var sp := SphereShape3D.new(); sp.radius = d[1].x; cs.shape = sp
				var sm := SphereMesh.new(); sm.radius = d[1].x; sm.height = d[1].x * 2.0; mi.mesh = sm
			_:
				var cp := CapsuleShape3D.new(); cp.radius = d[1].x; cp.height = d[1].y; cs.shape = cp
				var cm := CapsuleMesh.new(); cm.radius = d[1].x; cm.height = d[1].y; mi.mesh = cm
		mi.material_override = dark if n in ["pelvis"] else skin
		b.add_child(cs); b.add_child(mi); Solid.decor(mi)
		b.mass = d[3]
		b.collision_layer = Layers.PROPS
		b.collision_mask = Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.MY_HANDS | Layers.REMOTE_HAND
		b.continuous_cd = true
		b.angular_damp = 0.8
		var pm := PhysicsMaterial.new(); pm.friction = 0.8; pm.bounce = 0.05; b.physics_material_override = pm
		b.set_meta("ragdoll", true); b.set_meta("material", "rubber")
		b.max_contacts_reported = 4                               # (bootspam-1104) no contact_monitor: _touch_step() below
		add_child(b)
		_rest[n] = Transform3D(Basis(), d[2])
		b.transform = _rest[n]
		bodies[n] = b
	for j in JOINTS: _join(j)
	# chest bands (a crash-test dummy look)
	var mark := StandardMaterial3D.new(); mark.albedo_color = Color(0.1, 0.1, 0.1)
	var stripe := MeshInstance3D.new(); var smh := BoxMesh.new(); smh.size = Vector3(0.37, 0.04, 0.21); stripe.mesh = smh
	stripe.material_override = mark; stripe.position = Vector3(0, 0.05, 0); bodies.chest.add_child(stripe); Solid.decor(stripe)
	# the stand: a post behind the pelvis, the pelvis welded to it
	var post_m := StandardMaterial3D.new(); post_m.albedo_color = Color(0.3, 0.3, 0.32); post_m.metallic = 0.6
	var pm2 := MeshInstance3D.new(); var pbm := BoxMesh.new(); pbm.size = Vector3(0.06, 1.0, 0.06); pm2.mesh = pbm
	pm2.material_override = post_m; pm2.position = Vector3(0, 0.5, -0.2); add_child(pm2)
	_post = Solid.box(pm2)
	var base := MeshInstance3D.new(); var bbm := BoxMesh.new(); bbm.size = Vector3(0.5, 0.04, 0.5); base.mesh = bbm
	base.material_override = post_m; base.position = Vector3(0, 0.02, -0.1); add_child(base); Solid.box(base)
	_mount()
	_sim = _i_sim()
	_set_sim(_sim)

func _i_sim() -> bool:
	if not Net.online(): return true
	return sim_peer == multiplayer.get_unique_id()

func _mount() -> void:
	if _weld and is_instance_valid(_weld): _weld.queue_free()
	_weld = Generic6DOFJoint3D.new()                             # all six axes locked = welded
	_weld.transform = Transform3D(Basis(), PARTS.pelvis[2] + Vector3(0, 0, -0.12))
	add_child(_weld); _weld.node_a = _weld.get_path_to(_post); _weld.node_b = _weld.get_path_to(bodies.pelvis)
	mounted = true

## HITS are judged from what hit it (the joints spread a blow through the welded body, so no part's own speed tells
## you how hard it was): a thrown/held prop = its mass × speed, a player's hand = its speed × ~2 kg of arm, an arrow
## (arrow.gd calls hit()). Only the simulator (server/offline) judges; a hard enough hit knocks it off its post.
func _touched(other: Node, part: RigidBody3D) -> void:
	if not _sim or other == null or other.has_meta("ragdoll"): return
	var j := 0.0
	if "prop_id" in other:
		var v: Vector3 = other.linear_velocity if not other.freeze else Impacts._prev_v.get(other.prop_id, Vector3.ZERO)
		j = other.mass * v.length()
	elif other.is_in_group("remote_hand") and other.has_meta("avatar"):
		var av = other.get_meta("avatar")
		j = 2.0 * (av.hand_vel[int(other.get_meta("index"))] as Vector3).length()
		part.apply_central_impulse((av.hand_vel[int(other.get_meta("index"))] as Vector3) * 0.6)   # the punch lands
	hit(j, part.global_position)

func hit(impulse: float, at: Vector3) -> void:
	if not _sim: return
	if impulse > 1.0: Impacts.play(at, "rubber", clamp(impulse / 3.0, 0.6, 6.0), 4.0, 0.3)
	if mounted and impulse >= BREAK_J: _knock_off()

func _knock_off() -> void:
	if _weld and is_instance_valid(_weld): _weld.queue_free()
	_weld = null; mounted = false

func _join(j: Array) -> void:
	var a: RigidBody3D = bodies[j[0]]; var b: RigidBody3D = bodies[j[1]]
	a.add_collision_exception_with(b)
	var at: Vector3 = j[3]
	if j[2] == "hinge":
		var h := HingeJoint3D.new()
		h.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), at)          # axis (local Z) along X: bends forward/back
		add_child(h); h.node_a = h.get_path_to(a); h.node_b = h.get_path_to(b)
		h.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		# knees fold BACK, elbows fold FORWARD (10-27: both used the knee's range, so the forearm bent backwards — measured:
		# a forward lift of the forearm stalled 8 cm short, a backward one reached; the knee bent back as it should)
		if str(j[1]).begins_with("fore"):
			h.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-2.0)); h.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(float(j[5])))
		else:
			h.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-float(j[5]))); h.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(2.0))
	else:
		var c := ConeTwistJoint3D.new()
		c.transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5), at)    # twist axis (local X) along the limb (−Y)
		add_child(c); c.node_a = c.get_path_to(a); c.node_b = c.get_path_to(b)
		c.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(float(j[4])))
		c.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(float(j[5])))

func _set_sim(on: bool) -> void:
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		b.freeze = not on

## back on its feet (server / offline; everyone else follows the stream)
func stand_up() -> void:
	if Net.online() and Net.is_server and sim_peer != 1:
		sim_peer = 1; _sim = true; _set_sim(true); _owner_down.rpc(1, _pack(), mounted)   # whoever had it: the server resets it
	handles.clear()
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		b.transform = _rest[n]; b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO; b.sleeping = false
	_mount.call_deferred()
	if Net.online() and Net.is_server: _poses_down.rpc(_pack(), true, true)

func _pack() -> Array:
	var out := []
	for n in bodies: out.append(bodies[n].global_transform)
	return out

## = body_entered with contact_monitor on (bootspam-1104): a body this part wasn't touching last tick → _touched, once
## per touch, on every peer (_touched itself only judges on the simulator) — contact_monitor's engine bookkeeping logged
## "tree_entered … callable: ''" on every touch that ended in the release builds (impacts.gd reporting(), godot#95512)
var _touching := {}
func _touch_step() -> void:
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		var now: Array = Impacts.touching(b)
		var was: Array = _touching.get(n, [])
		for o in now: if not was.has(o): _touched(o, b)
		_touching[n] = now

func _physics_process(delta: float) -> void:
	_touch_step()
	if Net.online() and Net.is_server and sim_peer != 1 and not Net.names.has(sim_peer):
		sim_peer = 1; _owner_down.rpc(1, _pack(), mounted)                # the player who had it left: it's mine again
	var sim_now: bool = _i_sim()
	if sim_now != _sim: _sim = sim_now; _set_sim(_sim)
	if Net.online() and not Net.is_server: _claim_check(delta)
	if _sim:
		if damping: _joint_damping()
		_handles_step(delta)
		if not Net.online(): return
		_send_t += delta
		if _send_t < 1.0 / SEND_HZ: return
		_send_t = 0.0
		var awake := false
		for n in bodies: if not bodies[n].sleeping: awake = true; break
		if awake or _tail > 0:
			_tail = 3 if awake else _tail - 1
			if Net.is_server: _poses_down.rpc(_pack(), false, mounted)
			else: _poses_up.rpc_id(1, _pack(), mounted)
		return
	# follower: glide to the latest poses
	if _targets.is_empty(): return
	var k := 1.0 - exp(-20.0 * delta)
	for n in _targets:
		var b: RigidBody3D = bodies[n]
		b.global_transform = b.global_transform.interpolate_with(_targets[n], k)
var _tail := 0

@rpc("authority", "unreliable_ordered")
func _poses_down(poses: Array, snap: bool, mnt := true) -> void:
	if _sim or poses.size() != bodies.size(): return
	_take_poses(poses, snap, mnt)

func _take_poses(poses: Array, snap: bool, mnt: bool) -> void:
	var i := 0
	for n in bodies:
		var xf = poses[i]; i += 1
		if not (xf is Transform3D) or not Net._xf_ok(xf): return
		_targets[n] = xf
		if snap: bodies[n].global_transform = xf
	if mnt != mounted:
		if mnt: _mount()
		else: _knock_off()

## the player simulating it streams its poses up; the server's copy follows them and passes them on
@rpc("any_peer", "unreliable_ordered")
func _poses_up(poses: Array, mnt: bool) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if who != sim_peer or poses.size() != bodies.size() or not Net._rate_ok(who, "ragdoll"): return
	_take_poses(poses, false, mnt)
	for other in Net.names.keys(): if other != who: _poses_down.rpc_id(other, poses, false, mnt)

## CLAIM (client): my hand is near it and someone else simulates it ⇒ simulate it HERE now (optimistic, like props.gd
## claim_now) and ask the server; it confirms, or tells me who has it and I go back to following.
func _claim_check(delta: float) -> void:
	var me := multiplayer.get_unique_id()
	var hands := _my_hands()
	var near := INF
	var pel: Vector3 = bodies.pelvis.global_position
	for h in hands: if (h as Vector3).distance_squared_to(pel) < 9.0: near = minf(near, _dist_to_body(h))   # (3 m cull: cheap when far)
	if sim_peer == me:
		_still_t = _still_t + delta if (near > KEEP_R and handles.is_empty() and _all_still()) else 0.0
		if _still_t > STILL_S:                                       # done with it: back to the server, exactly as it lies
			_still_t = 0.0; sim_peer = 1; _give_up.rpc_id(1, _pack(), mounted)
		return
	if near > CLAIM_R or Time.get_ticks_msec() / 1000.0 - _claim_t < CLAIM_RETRY: return
	if sim_peer != 1: return                                          # another player is at it: theirs (no stealing)
	_claim_t = Time.get_ticks_msec() / 1000.0
	sim_peer = me; claims += 1; _still_t = 0.0
	for n in _targets: bodies[n].global_transform = _targets[n]       # start from the newest pose, not mid-glide
	_claim_up.rpc_id(1)

@rpc("any_peer", "reliable")
func _claim_up() -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "claim"): _owner_down.rpc_id(who, sim_peer, _pack(), mounted); return
	if sim_peer == 1 or sim_peer == who or not Net.names.has(sim_peer):
		sim_peer = who
		_owner_down.rpc(who, _pack(), mounted)
	else:
		_owner_down.rpc_id(who, sim_peer, _pack(), mounted)          # refused: someone else has it — follow from here

@rpc("any_peer", "reliable")
func _give_up(poses: Array, mnt: bool) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if who != sim_peer or poses.size() != bodies.size(): return
	_take_poses(poses, true, mnt)
	sim_peer = 1
	for n in bodies: bodies[n].linear_velocity = Vector3.ZERO; bodies[n].angular_velocity = Vector3.ZERO
	_owner_down.rpc(1, poses, mnt)

@rpc("authority", "reliable")
func _owner_down(peer: int, poses: Array, mnt: bool) -> void:
	var me := multiplayer.get_unique_id()
	if peer == me and sim_peer == me: return                         # confirmed: I already simulate it from here
	sim_peer = peer
	if poses.size() == bodies.size(): _take_poses(poses, peer != me, mnt)

func _my_hands() -> Array:
	var out := []
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("get_pose"):
		var ps: Dictionary = pl.get_pose()
		for k in ["left", "right"]: if ps.get(k) is Transform3D: out.append((ps[k] as Transform3D).origin)
	return out

func _all_still() -> bool:
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		if b.linear_velocity.length() > 0.05 or b.angular_velocity.length() > 0.15: return false
	return true

## distance from a world point to the dummy's nearest surface (any part)
func _dist_to_body(p: Vector3) -> float:
	var best := INF
	for n in bodies: best = minf(best, part_dist(n, p))
	return best

## distance from a world point to one part's surface (its real collider: box / sphere / capsule)
func part_dist(n: String, p: Vector3) -> float:
	var d: Array = PARTS[n]
	var l: Vector3 = (bodies[n] as Node3D).global_transform.affine_inverse() * p
	match d[0]:
		"box":
			var h: Vector3 = (d[1] as Vector3) * 0.5
			var q := Vector3(absf(l.x) - h.x, absf(l.y) - h.y, absf(l.z) - h.z)
			return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)
		"sphere":
			return l.length() - d[1].x
		_:
			var hl: float = maxf(d[1].y * 0.5 - d[1].x, 0.0)
			return Vector3(l.x, l.y - clampf(l.y, -hl, hl), l.z).length() - d[1].x

## the part a hand at `p` closes on ("" = none within `r` of its surface)
func part_near(pv, r := GRAB_R) -> String:
	var p := _vec(pv)
	var best := ""; var bd := r
	for n in bodies:
		var dd := part_dist(n, p)
		if dd < bd: bd = dd; best = n
	return best

# ---------- grabbing a limb (hands: rig_xr / rig_iris; key = "vr:0" …) ----------
func grab(key: String, part: String, atv, fmax := GRAB_FMAX) -> bool:
	if not bodies.has(part): return false
	var at := _vec(atv)
	var b: RigidBody3D = bodies[part]
	var l: Vector3 = b.global_transform.affine_inverse() * at
	if part_dist(part, at) > 0.0: l = b.global_transform.affine_inverse() * _surface_point(part, at)   # hold its SKIN, not the air
	handles[key] = {"part": part, "local": l, "target": at, "fmax": fmax}
	_still_t = 0.0
	return true

func move_handle(key: String, to) -> void:
	if handles.has(key): handles[key].target = _vec(to)

## (the control socket hands me JSON arrays)
static func _vec(v) -> Vector3:
	return v if v is Vector3 else Vector3(float(v[0]), float(v[1]), float(v[2]))

func release(key: String) -> void:
	handles.erase(key)

func _surface_point(n: String, p: Vector3) -> Vector3:
	var c: Vector3 = (bodies[n] as Node3D).global_position
	var dd := part_dist(n, p)
	return p + (c - p).normalized() * maxf(dd, 0.0)

## a hand holds a part at a point: a critically-damped spring toward the hand, capped at the arm's force (on the simulator)
func _handles_step(_delta: float) -> void:
	var w := TAU * GRAB_HZ
	for key in handles:
		var h: Dictionary = handles[key]
		var b: RigidBody3D = bodies[h.part]
		var at: Vector3 = b.global_transform * (h.local as Vector3)
		var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
		if st == null: continue
		var v_pt: Vector3 = b.linear_velocity + b.angular_velocity.cross(at - (b.global_position + st.center_of_mass))
		var m_eff: float = maxf(b.mass, 1.0) * 2.0                       # the limb drags its neighbours: ~2× its own mass
		var f: Vector3 = (((h.target as Vector3) - at) * w * w - v_pt * 2.0 * w) * m_eff
		b.sleeping = false
		b.apply_force(f.limit_length(float(h.fmax)), at - b.global_position)

## PASSIVE JOINT DAMPING: τ = −c·(ω_child − ω_parent), c = I(everything beyond the joint, about the joint) / DAMP_TAU —
## the WHOLE distal chain (a hip carries thigh + shin), so a long heavy leg is damped as hard, relative to its inertia,
## as a light arm (with the child part alone the leg still rang ~4 s)
func _joint_damping() -> void:
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for ji in JOINTS.size():
		var j: Array = JOINTS[ji]
		var a: RigidBody3D = bodies[j[0]]; var b: RigidBody3D = bodies[j[1]]
		if a.sleeping and b.sleeping: continue
		if not _damp_c.has(ji): _damp_c[ji] = _chain_inertia(ji) / DAMP_TAU
		var rel: Vector3 = b.angular_velocity - a.angular_velocity
		if rel.length_squared() < 1e-6: continue
		var c: float = _damp_c[ji]
		# A limb SWINGS about its joint: damp that as a force on the child's centre against its swing speed (+ the
		# reaction on the parent at the joint). A pure torque spins a light upper arm about its own centre first and
		# had to be clamped so hard (explicit integration overshoot) that the legs still rang ~4 s.
		var anchor: Vector3 = b.global_transform * (_anchor_b(ji))
		var r: Vector3 = b.global_position - anchor
		var r2: float = maxf(r.length_squared(), 1e-4)
		var m_lim: float = b.mass if (mounted and a == bodies.pelvis) else minf(a.mass, b.mass)
		var c_lin: float = minf(c / r2, DAMP_STEP * m_lim / dt)
		var f: Vector3 = -rel.cross(r) * c_lin
		b.apply_central_force(f); a.apply_force(-f, anchor - a.global_position)
		# twist about the limb's own axis: a small torque (its inertia about that axis is tiny — clamp it)
		var ax: Vector3 = r / sqrt(r2)
		var tw: float = rel.dot(ax)
		var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
		if st and absf(tw) > 1e-3:
			var inv_i: float = ax.dot(st.inverse_inertia_tensor * ax)
			var c_tw: float = minf(c, DAMP_STEP / maxf(inv_i * dt, 1e-6))
			b.apply_torque(-ax * tw * c_tw); a.apply_torque(ax * tw * c_tw)

## joint `ji`'s anchor in the child body's frame (from the rest pose)
var _anchors := {}
func _anchor_b(ji: int) -> Vector3:
	if not _anchors.has(ji): _anchors[ji] = (_rest[JOINTS[ji][1]] as Transform3D).affine_inverse() * (JOINTS[ji][3] as Vector3)
	return _anchors[ji]

## the moment of inertia, about joint `ji`'s anchor, of every part on the far side of it from the pelvis (rest pose)
func _chain_inertia(ji: int) -> float:
	var j: Array = JOINTS[ji]
	var depth := {"pelvis": 0}; var frontier := ["pelvis"]
	while not frontier.is_empty():
		var n: String = frontier.pop_front()
		for jj in JOINTS:
			for k in 2:
				var o: String = jj[1 - k]
				if jj[k] == n and not depth.has(o): depth[o] = depth[n] + 1; frontier.append(o)
	var child: String = j[0] if int(depth.get(j[0], 0)) > int(depth.get(j[1], 0)) else j[1]
	var parent: String = j[1] if child == j[0] else j[0]
	var seen := {parent: true, child: true}; var stack := [child]; var total := 0.0
	while not stack.is_empty():
		var n: String = stack.pop_back()
		total += _limb_inertia(n, j[3])
		for jj in JOINTS:
			for k in 2:
				var o: String = jj[1 - k]
				if jj[k] == n and not seen.has(o): seen[o] = true; stack.append(o)
	return total

## one part's moment of inertia about a point (its own tensor's largest axis + m·d² — parallel axes)
func _limb_inertia(n: String, anchor: Vector3) -> float:
	var d: Array = PARTS[n]
	var m: float = d[3]
	var own := 0.0
	match d[0]:
		"box":
			var sz: Vector3 = d[1]
			own = m * (sz.y * sz.y + maxf(sz.x, sz.z) * maxf(sz.x, sz.z)) / 12.0
		"sphere": own = 0.4 * m * d[1].x * d[1].x
		_: own = m * (3.0 * d[1].x * d[1].x + d[1].y * d[1].y) / 12.0
	var r: float = (d[2] as Vector3).distance_to(anchor)
	return own + m * r * r

## (tests) every part's world position
func parts_at() -> Dictionary:
	var out := {}
	for n in bodies:
		var g: Vector3 = bodies[n].global_position
		out[n] = [snappedf(g.x, 0.001), snappedf(g.y, 0.001), snappedf(g.z, 0.001)]
	return out

## (tests, bug pass 5) the hinge bend of a lower limb part ("fore_l", "shin_r", ...) relative to its upper part, in degrees:
## + = its far end swung toward the dummy's FRONT (an elbow folding the anatomical way), − = toward its back (a knee).
## Measured from the two bodies' orientations, about the hinge axis (local X; every rest basis is identity).
func bend(lower: String) -> float:
	for j in JOINTS:
		if j[1] == lower and j[2] == "hinge":
			var a: RigidBody3D = bodies[j[0]]; var b: RigidBody3D = bodies[j[1]]
			var q := Quaternion((a.global_basis.orthonormalized().inverse() * b.global_basis.orthonormalized()))
			var tw := 2.0 * atan2(q.x, q.w)                      # twist about a's X: +θ swings −Y (down) toward −Z (the back)
			return snappedf(-rad_to_deg(wrapf(tw, -PI, PI)), 0.1)
	return NAN

## (tests) A/B the joint damping
var damping := true
func set_damping(on: bool) -> bool:
	damping = on; return damping

## (tests) how much each limb is still moving: part -> |ω| (rad/s)
func motion() -> Dictionary:
	var out := {}
	for n in bodies: out[n] = snappedf(bodies[n].angular_velocity.length(), 0.001)
	return out

## a late joiner: where it is right now
func send_to(peer: int) -> void:
	_owner_down.rpc_id(peer, sim_peer, _pack(), mounted)

func state() -> Dictionary:
	var h: Vector3 = bodies.head.global_position; var p: Vector3 = bodies.pelvis.global_position
	return {"damp_c": _damp_c.values().map(func(x): return snappedf(x, 0.01)), "mounted": mounted, "head_y": snappedf(h.y, 0.01), "pelvis": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)],
		"standing": h.y > global_position.y + 1.4, "awake": bodies.values().filter(func(b): return not b.sleeping).size(),
		"sim_peer": sim_peer, "sim_here": _sim, "claims": claims, "handles": handles.keys(), "parts": parts_at(), "me": multiplayer.get_unique_id() if Net.online() else 1}
