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
const SEND_HZ := 20.0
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
		b.contact_monitor = true; b.max_contacts_reported = 4
		b.body_entered.connect(_touched.bind(b))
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
	_sim = not Net.online() or Net.is_server
	_set_sim(_sim)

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
	for n in bodies:
		var b: RigidBody3D = bodies[n]
		b.transform = _rest[n]; b.linear_velocity = Vector3.ZERO; b.angular_velocity = Vector3.ZERO; b.sleeping = false
	_mount.call_deferred()
	if Net.online() and Net.is_server: _poses_down.rpc(_pack(), true)

func _pack() -> Array:
	var out := []
	for n in bodies: out.append(bodies[n].global_transform)
	return out

func _physics_process(delta: float) -> void:
	var sim_now: bool = not Net.online() or Net.is_server
	if sim_now != _sim: _sim = sim_now; _set_sim(_sim)
	if _sim:
		if not Net.online(): return
		_send_t += delta
		if _send_t < 1.0 / SEND_HZ: return
		_send_t = 0.0
		var awake := false
		for n in bodies: if not bodies[n].sleeping: awake = true; break
		if awake or _tail > 0:
			_tail = 3 if awake else _tail - 1
			_poses_down.rpc(_pack(), false)
		return
	# follower: glide to the latest poses
	if _targets.is_empty(): return
	var k := 1.0 - exp(-14.0 * delta)
	for n in _targets:
		var b: RigidBody3D = bodies[n]
		b.global_transform = b.global_transform.interpolate_with(_targets[n], k)
var _tail := 0

@rpc("authority", "unreliable_ordered")
func _poses_down(poses: Array, snap: bool) -> void:
	if _sim or poses.size() != bodies.size(): return
	var i := 0
	for n in bodies:
		var xf = poses[i]; i += 1
		if not (xf is Transform3D): return
		_targets[n] = xf
		if snap: bodies[n].global_transform = xf

## a late joiner: where it is right now
func send_to(peer: int) -> void:
	_poses_down.rpc_id(peer, _pack(), true)

func state() -> Dictionary:
	var h: Vector3 = bodies.head.global_position; var p: Vector3 = bodies.pelvis.global_position
	return {"mounted": mounted, "head_y": snappedf(h.y, 0.01), "pelvis": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)],
		"standing": h.y > global_position.y + 1.4, "awake": bodies.values().filter(func(b): return not b.sleeping).size()}
