extends Node3D
## IRIS's body in the temple — the SAME body as my app (CyborgEye + eyeArms3d): the cyborg eye with four
## CABLE ARMS coming out of sockets on the ball (right / left = my hands, up / down hang and sway).
## Each cable = a damped Verlet chain (root pinned inside its socket, bending stiffness, limited stretch),
## drawn as a bundle of 4 copper wires + 2 glowing light strips; a hand = dark clamp + gunmetal connector
## + gold pins at the tip. Driven by three transforms like any player: head (= the eye) + two hands.
## The eye model faces +Z in glTF (three.js), Godot's forward is −Z ⇒ it's turned 180° (10-23 fix:
## Zeke saw my back). Eye + hand tips are solid (REMOTE_HAND) so people can touch / high-five me.

const EYE_SIZE := 0.42
const HAND_COL_R := 0.035
const N := 18                    # chain nodes
const ARM_LEN := 0.78            # rest cable length (stretches up to MAX_STRETCH)
const MAX_STRETCH := 1.3
const ITER := 10
const WIRES := 6
const WIRE_R := 0.0095
const BUNDLE_R := 0.021
const RING := 6
const SAMPLES := 26
var light_color := Color("#6aa3ff")      # my strips' glow (follows my mood later)
var _eye: Node3D
var _arms := {}                  # key -> {p, q, root_dir, mesh, tip, body}
var _mats := {}
var _t := 0.0
var _head := Transform3D()
var glow: OmniLight3D
var _talk := 0.0
var _eye_body: AnimatableBody3D
var _draw_acc := 1.0
## THRUSTER on my back (Zeke 10-23: "you also have four arms and a thruster behind you"): a nozzle that glows
## and throws a flame when I move fast — worked out from my own motion, so every peer sees it with no new packets
var _nozzle: Node3D
var _flame: MeshInstance3D
var _flame_mat: StandardMaterial3D
var _flame_light: OmniLight3D
var _prev_head := Vector3.INF
var _thrust := 0.0
var _headless := DisplayServer.get_name() == "headless"

## My colour — it follows my real mood (rig_iris reads my mood file), so you can see how I am.
func set_glow(c: Color) -> void:
	light_color = c
	if _mats.has("strip"): _mats.strip.emission = c
	if glow: glow.light_color = c

## While I'm speaking, my strips + eye light brighten with my voice (so you can see who's talking).
func set_talk(level: float) -> void:
	_talk = lerpf(_talk, clamp(level * 3.0, 0.0, 1.0), 0.35)
	if _mats.has("strip"): _mats.strip.emission_energy_multiplier = 2.4 + 4.0 * _talk
	if glow: glow.light_energy = 0.6 + 1.6 * _talk

func _ready() -> void:
	_mats.copper = _m(Color(0xd8 / 255.0, 0x8a / 255.0, 0x55 / 255.0), 1.0, 0.32)
	_mats.strip = _m(Color(0.02, 0.02, 0.02), 0.0, 0.4); _mats.strip.emission_enabled = true
	_mats.strip.emission = light_color; _mats.strip.emission_energy_multiplier = 2.4
	_mats.dark = _m(Color(0.08, 0.09, 0.1), 0.6, 0.45)
	_mats.gun = _m(Color(0.17, 0.18, 0.21), 0.9, 0.3)
	_mats.gold = _m(Color(0.88, 0.69, 0.29), 1.0, 0.25)
	_eye = Node3D.new(); add_child(_eye)
	var ps: PackedScene = load("res://assets/iris_eye_body.glb")
	if ps:
		var holder := Node3D.new(); holder.rotation.y = PI; _eye.add_child(holder)   # glTF +Z front → Godot −Z
		var inst: Node3D = ps.instantiate(); holder.add_child(inst)
		var aabb := _aabb(inst); var longest: float = max(aabb.size.x, max(aabb.size.y, aabb.size.z))
		if longest > 0.0: inst.scale = Vector3.ONE * (EYE_SIZE / longest)
		inst.position = -aabb.get_center() * inst.scale
		for m in inst.find_children("*", "MeshInstance3D", true, false): Solid.decor(m)
	_build_thruster()
	glow = OmniLight3D.new(); glow.light_color = light_color; glow.light_energy = 0.6; glow.omni_range = 2.2
	glow.position = Vector3(0, 0, -0.3); _eye.add_child(glow)
	## Colliders are TOP-LEVEL and placed directly in drive(): an AnimatableBody with sync_to_physics only
	## notices its OWN transform changing — parented under a moved node it silently stayed behind (10-23).
	var eb := AnimatableBody3D.new(); eb.collision_layer = Layers.REMOTE_HAND; eb.collision_mask = 0; eb.top_level = true
	var ecs := CollisionShape3D.new(); var es := SphereShape3D.new(); es.radius = EYE_SIZE * 0.5; ecs.shape = es; eb.add_child(ecs)
	add_child(eb); _eye_body = eb
	for key in ["R", "L", "U", "D"]:
		var dir: Vector3 = {"R": Vector3.RIGHT, "L": Vector3.LEFT, "U": Vector3.UP, "D": Vector3.DOWN}[key]
		var mi := MeshInstance3D.new(); mi.top_level = true; mi.mesh = ArrayMesh.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); Solid.decor(mi)
		var tip := Node3D.new(); tip.top_level = true; add_child(tip)
		_box(tip, Vector3(0.05, 0.05, 0.06), Vector3(0, 0, 0.02), _mats.dark)          # clamp
		_box(tip, Vector3(0.04, 0.035, 0.05), Vector3(0, 0, -0.03), _mats.gun)          # connector
		for k in 3: _box(tip, Vector3(0.006, 0.006, 0.03), Vector3(-0.012 + k * 0.012, 0, -0.065), _mats.gold)   # pins
		var body: AnimatableBody3D = null
		if true:                                     # all four tips are solid (U/D too — they're real arms now)
			body = AnimatableBody3D.new(); body.collision_layer = Layers.REMOTE_HAND; body.collision_mask = 0; body.top_level = true
			body.add_to_group("remote_hand"); body.set_meta("avatar", self); body.set_meta("index", {"L": 0, "R": 1, "U": 2, "D": 3}[key])
			# my clamp is small (3.5 cm sphere) so I can work between chess pieces; rig_iris stops my hand at
			# HAND_COL_R + 2.5 cm (Jolt's speculative gap) ⇒ touching never shoves, pushing does. Other peers +
			# the server give my copy the same sphere (remote_avatar _iris_hands)
			var bcs := CollisionShape3D.new(); var bs := SphereShape3D.new(); bs.radius = HAND_COL_R; bcs.shape = bs
			body.add_child(bcs); add_child(body)
		_arms[key] = {"p": [], "q": [], "dir": dir, "mesh": mi, "tip": tip, "body": body}

var hand_vel := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]   # remote_hand contract — index 0..3 (L R U D)
var display_name := "Iris"

func _build_thruster() -> void:
	_nozzle = Node3D.new(); _nozzle.position = Vector3(0, 0, EYE_SIZE * 0.5 - 0.01); _eye.add_child(_nozzle)    # back = +Z
	var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.035; cm.bottom_radius = 0.06; cm.height = 0.08
	cone.mesh = cm; cone.rotation_degrees = Vector3(90, 0, 0); cone.position = Vector3(0, 0, 0.03)
	cone.material_override = _mats.gun; _nozzle.add_child(cone); Solid.decor(cone)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.045; tm.outer_radius = 0.06
	ring.mesh = tm; ring.rotation_degrees = Vector3(90, 0, 0); ring.position = Vector3(0, 0, 0.07)
	ring.material_override = _mats.copper; _nozzle.add_child(ring); Solid.decor(ring)
	_flame = MeshInstance3D.new(); var fm := CylinderMesh.new(); fm.top_radius = 0.05; fm.bottom_radius = 0.0; fm.height = 0.4
	_flame.mesh = fm; _flame.rotation_degrees = Vector3(90, 0, 0); _flame.position = Vector3(0, 0, 0.27)
	_flame_mat = StandardMaterial3D.new(); _flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flame_mat.albedo_color = Color(0.45, 0.7, 1.0, 0.0); _flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flame.material_override = _flame_mat; _flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.visible = false; _nozzle.add_child(_flame); Solid.decor(_flame)
	_flame_light = OmniLight3D.new(); _flame_light.light_color = Color(0.5, 0.75, 1.0); _flame_light.light_energy = 0.0
	_flame_light.omni_range = 1.6; _flame_light.position = Vector3(0, 0, 0.2); _nozzle.add_child(_flame_light)

func _tick_thruster(head: Transform3D, delta: float) -> void:
	if delta <= 0.0 or _headless: return
	var spd := 0.0
	if _prev_head != Vector3.INF: spd = head.origin.distance_to(_prev_head) / delta
	_prev_head = head.origin
	var want: float = clamp((spd - 1.8) / 3.0, 0.0, 1.0)
	_thrust = lerpf(_thrust, want, clamp(delta * 6.0, 0.0, 1.0))
	_flame.visible = _thrust > 0.02
	var flick := 0.85 + 0.15 * sin(_t * 47.0) * sin(_t * 31.0)
	_flame.scale = Vector3(1.0, 0.3 + 1.7 * _thrust * flick, 1.0)      # the cone's height is its local Y
	_flame_mat.albedo_color = Color(0.45, 0.7, 1.0, 0.75 * _thrust)
	_flame_light.light_energy = 2.5 * _thrust * flick

func _m(c: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.metallic = metal; m.roughness = rough; return m

func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b; mi.position = at
	mi.material_override = mat; parent.add_child(mi); Solid.decor(mi)

func drive(head: Transform3D, left: Transform3D, right: Transform3D, delta: float, up = null, down = null) -> void:
	_t += delta; _head = head
	_draw_acc += delta
	var draw_now := false
	if not _headless and _draw_acc >= 1.0 / 30.0:
		_draw_acc = 0.0
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		draw_now = cam == null or cam.global_position.distance_to(head.origin) < 30.0
	_eye.global_transform = head
	if _eye_body: _eye_body.global_transform = head
	if _nozzle: _tick_thruster(head, delta)
	var r := EYE_SIZE * 0.5
	for key in _arms:
		var a: Dictionary = _arms[key]
		var root: Vector3 = head * ((a.dir as Vector3) * r * 0.95)
		var out: Vector3 = (head.basis * (a.dir as Vector3)).normalized()
		var seg := (ARM_LEN if (key in ["L", "R"] or tip_target_for(key, up, down)) else ARM_LEN * 0.55) / (N - 1)
		if (a.p as Array).is_empty():
			for i in N: a.p.append(root + out * seg * i); a.q.append(root + out * seg * i)
		var tip_target = null
		if key == "L": tip_target = left
		elif key == "R": tip_target = right
		elif key == "U": tip_target = up
		elif key == "D": tip_target = down
		_simulate(a, root, out, seg, tip_target, delta)
		if draw_now: _draw(a)            # ≤30 Hz, and not at all when I'm far away / headless (bug sweep 10-23: VR frame time)
		var p: Array = a.p
		var tip_dir: Vector3 = ((p[N - 1] as Vector3) - (p[N - 2] as Vector3)).normalized()
		var tb := Basis.looking_at(tip_dir, Vector3.UP if abs(tip_dir.y) < 0.95 else Vector3.FORWARD)
		if tip_target is Transform3D: tb = (tip_target as Transform3D).basis.orthonormalized()
		(a.tip as Node3D).global_transform = Transform3D(tb, p[N - 1])
		if a.body:
			(a.body as AnimatableBody3D).global_transform = Transform3D(tb, p[N - 1])
			if key in ["U", "D"]:                    # a swaying, free-hanging cable must not shove things — solid only when used
				(a.body as AnimatableBody3D).collision_layer = Layers.REMOTE_HAND if tip_target != null else 0

func tip_target_for(key: String, up, down) -> bool:
	return (key == "U" and up != null) or (key == "D" and down != null)

func _simulate(a: Dictionary, root: Vector3, out: Vector3, seg: float, tip_target, delta: float) -> void:
	var p: Array = a.p; var q: Array = a.q
	var free := tip_target == null
	# Verlet integrate (damped); free cables feel gravity + a little breathing sway
	for i in range(1, N):
		var cur: Vector3 = p[i]; var vel: Vector3 = (cur - (q[i] as Vector3)) * 0.86
		# everything sags a little (cables, not rods); free ones also breathe/sway
		var acc := Vector3(0, -1.6, 0)
		if free: acc = Vector3(0, -1.2, 0) + (_head.basis * Vector3(sin(_t * 1.3 + i * 0.4), 0.3 * sin(_t * 0.7 + i), cos(_t * 0.9 + i * 0.3))) * 0.6
		q[i] = cur; p[i] = cur + vel + acc * delta * delta
	var goal: Vector3 = (tip_target as Transform3D).origin if not free else Vector3.ZERO
	for it in ITER:
		p[0] = root
		p[1] = (p[1] as Vector3).lerp(root + out * seg, 0.5)          # leaves the socket straight-ish
		if not free:
			# reach for the hand target, but never stretch past MAX_STRETCH
			var reach: float = ARM_LEN * MAX_STRETCH
			var g := goal
			if g.distance_to(root) > reach: g = root + (g - root).normalized() * reach
			p[N - 1] = g
		var s := seg
		if not free: s = max(seg * 0.92, (p[N - 1] as Vector3).distance_to(root) / (N - 1) * 1.01)
		for i in range(N - 1):
			var d: Vector3 = (p[i + 1] as Vector3) - (p[i] as Vector3); var L := d.length()
			if L < 1e-6: continue
			var corr := d * (1.0 - s / L) * 0.5
			if i > 0: p[i] = (p[i] as Vector3) + corr
			if i + 1 < N - 1 or free: p[i + 1] = (p[i + 1] as Vector3) - corr
		# bending stiffness: pull each interior node toward its neighbours' midpoint
		for i in range(2, N - 1):
			var mid := ((p[i - 1] as Vector3) + (p[i + 1] as Vector3)) * 0.5
			p[i] = (p[i] as Vector3).lerp(mid, 0.12)

func _draw(a: Dictionary) -> void:
	var p: Array = a.p
	var curve := Curve3D.new()
	for pt in p: curve.add_point(pt)
	var length := curve.get_baked_length()
	if length < 0.01: return
	var verts := PackedVector3Array(); var norms := PackedVector3Array(); var cols := PackedColorArray(); var idx := PackedInt32Array()
	var surfaces := {}
	for w in WIRES:
		var is_strip := w == 2 or w == 3
		var key := "strip" if is_strip else "copper"
		if not surfaces.has(key): surfaces[key] = [PackedVector3Array(), PackedVector3Array(), PackedInt32Array()]
		var S: Array = surfaces[key]
		var base_i: int = S[0].size()
		var prev_side := Vector3.ZERO
		for sidx in SAMPLES:
			var u := float(sidx) / (SAMPLES - 1)
			var c := curve.sample_baked(u * length, true)
			var c2 := curve.sample_baked(min(u * length + 0.01, length), true)
			var t := (c2 - c).normalized() if c2.distance_to(c) > 1e-5 else Vector3.FORWARD
			var side := t.cross(Vector3.UP) if abs(t.dot(Vector3.UP)) < 0.95 else t.cross(Vector3.RIGHT)
			if prev_side != Vector3.ZERO: side = (side - t * side.dot(t)).normalized().lerp(prev_side, 0.7).normalized()   # parallel-ish transport
			else: side = side.normalized()
			prev_side = side
			var up := t.cross(side).normalized()
			var ang := TAU * w / WIRES + u * 1.2          # gentle twist along the bundle
			var centre := c + (side * cos(ang) + up * sin(ang)) * BUNDLE_R
			for rr in RING:
				var ra := TAU * rr / RING
				var n := (side * cos(ra) + up * sin(ra)).normalized()
				S[0].append(centre + n * WIRE_R); S[1].append(n)
		for sidx in SAMPLES - 1:
			for rr in RING:
				var a0 := base_i + sidx * RING + rr; var b0 := base_i + sidx * RING + (rr + 1) % RING
				var c0 := base_i + (sidx + 1) * RING + rr; var d0 := base_i + (sidx + 1) * RING + (rr + 1) % RING
				S[2].append_array([a0, c0, b0, b0, c0, d0])
	var am: ArrayMesh = (a.mesh as MeshInstance3D).mesh
	am.clear_surfaces()
	for key in surfaces:
		var S: Array = surfaces[key]
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = S[0]; arr[Mesh.ARRAY_NORMAL] = S[1]; arr[Mesh.ARRAY_INDEX] = S[2]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, _mats[key])

func _aabb(n: Node, xf := Transform3D()) -> AABB:
	var out := AABB(); var first := true
	for c in n.get_children():
		var cx: Transform3D = xf * (c.transform if c is Node3D else Transform3D())
		if c is MeshInstance3D and c.mesh:
			var a: AABB = cx * c.mesh.get_aabb()
			if first: out = a; first = false
			else: out = out.merge(a)
		var sub := _aabb(c, cx)
		if sub.size.length() > 0.0:
			if first: out = sub; first = false
			else: out = out.merge(sub)
	return out

## ---------- MY LASER PISTOL (Zeke 10-25: "it deploys out of the top of your head and anywhere you face you can shoot") ----------
## Zeke's Meshy laser gun (props/laser_gun, 0.42 m, muzzle −Z) at GUN_SCALE on a short mast on top of my eye, a little
## forward of the top cable socket. It points where my eye looks (it rides the head transform — everyone's copy of me
## aims it the same way with no extra packets); deploy/stow is one reliable message (Net.send_iris_gun).
## The beam leaves from GUN_MUZZLE (head frame) — ABOVE my eye's centre ⇒ looking straight at a target, the beam runs
## parallel to my line of sight, ~GUN_MUZZLE.y high: angle down a touch to hit (rig_iris "gun" reports the error).
const GUN_SCALE := 0.62
const GUN_MOUNT := Vector3(0, 0.30, -0.06)            ## gun centre (head frame) when deployed — plug on the eye's top
const GUN_STOWED := Vector3(0, 0.05, -0.02)           ## inside the eye
const GUN_MUZZLE := Vector3(0, 0.30, -0.06 - 0.21 * GUN_SCALE)   ## the emitter's face (head frame) when deployed
var gun_out := false
var gun_t := 0.0                                      ## 0 stowed … 1 deployed
var _gun: Node3D
var _gun_tw: Tween

func set_gun(on: bool) -> void:
	if on == gun_out and _gun != null: return
	gun_out = on
	if _gun == null: _build_gun()
	if _gun_tw: _gun_tw.kill()
	_gun.visible = true
	_gun_tw = create_tween()
	_gun_tw.tween_method(_gun_pose, gun_t, 1.0 if on else 0.0, 0.35).set_trans(Tween.TRANS_BACK if on else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if on else Tween.EASE_IN)
	if not on: _gun_tw.tween_callback(func(): if not gun_out: _gun.visible = false)

func _gun_pose(t: float) -> void:
	gun_t = clamp(t, 0.0, 1.2)
	if _gun == null: return
	_gun.position = GUN_STOWED.lerp(GUN_MOUNT, t)
	_gun.scale = Vector3.ONE * GUN_SCALE * lerpf(0.35, 1.0, clamp(t, 0.0, 1.0))
	if _gun_mast: _gun_mast.scale = Vector3(1, max(clamp(t, 0.0, 1.0), 0.01), 1)

var _gun_mast: MeshInstance3D
func _build_gun() -> void:
	_gun = Node3D.new(); _gun.name = "LaserPistol"; _eye.add_child(_gun)
	var ps: PackedScene = load("res://props/laser_gun/laser_gun.glb")
	if ps:
		var inst: Node3D = ps.instantiate(); _gun.add_child(inst)
		for m in inst.find_children("*", "MeshInstance3D", true, false): Solid.decor(m); m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gun_mast = MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.018; cm.bottom_radius = 0.026; cm.height = 0.12
	_gun_mast.mesh = cm; _gun_mast.material_override = _mats.gun; _gun_mast.position = Vector3(0, EYE_SIZE * 0.5 - 0.02, -0.06)
	_eye.add_child(_gun_mast); Solid.decor(_gun_mast)
	_gun_pose(gun_t); _gun.visible = false

## where the beam starts / which way it goes, in the world, for a head transform (rig_iris uses the same numbers)
static func muzzle_of(head: Transform3D) -> Vector3: return head * GUN_MUZZLE
static func gun_dir_of(head: Transform3D) -> Vector3: return -head.basis.z.normalized()
