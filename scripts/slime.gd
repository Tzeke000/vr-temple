extends Node3D
## SLIME (Zeke 10-23: "low viscosity and high viscosity slime — put your hands in it, play with it, stretch it until it
## forms apart"). Research §2: NOT a Jolt soft body (no tearing, can't be synced) — a cloud of particles held together
## by SHAPE MATCHING (Müller 2005): every step the best rigid fit of the rest shape is found and each particle is pulled
## toward its spot on it by `stiff`. Runny slime: a weak pull + velocity smoothing (it slumps and spreads). Putty: a
## strong pull + PLASTICITY (stretch it and it stays stretched). Grab it (closed hand) and nearby particles stick to
## your hand; push it (open hand) and it gets out of the way; pull two hands apart far enough and it TEARS in two.
## OWNER (whoever touched it last) simulates + streams particles 20 Hz; everyone else follows. Splits are broadcast.

const N := 20
const PR := 0.02                     # particle collision radius
const G := Vector3(0, -9.80665, 0)
var blob_id := ""
var kind := "runny"                  # runny | putty
var color := Color(0.35, 1.0, 0.45, 0.8)
var x := PackedVector3Array()
var v := PackedVector3Array()
var q := PackedVector3Array()        # rest shape (centred)
var owner_peer := 1
var handles := {}                    # handle id -> {"pos": Vector3, "idx": PackedInt32Array, "off": PackedVector3Array}
var _rot := Quaternion.IDENTITY
var _awake := 2.0                    # seconds of simulation left (wakes on touch / grab / fall)
var _mm: MultiMeshInstance3D
var _net_target := PackedVector3Array()
var _send_t := 0.0
var _born := 0                       # how many times I've split (child ids)

func setup(id: String, k: String, center: Vector3, pts := PackedVector3Array()) -> void:
	blob_id = id; kind = k
	color = Color(0.35, 1.0, 0.45, 0.75) if k == "runny" else Color(1.0, 0.45, 0.75, 0.85)
	if pts.is_empty():
		var rng := RandomNumberGenerator.new(); rng.seed = hash(id)
		for i in N:                                  # a squashed ball of particles
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			if d.length() > 1.0: d = d.normalized()
			pts.append(center + Vector3(d.x * 0.07, d.y * 0.035 + 0.04, d.z * 0.07))
	x = pts.duplicate()
	v = PackedVector3Array(); v.resize(x.size())
	_reset_rest()
	_net_target = x.duplicate()

func _reset_rest() -> void:
	var c := _centroid(x)
	q = PackedVector3Array()
	for p in x: q.append(p - c)
	_rot = Quaternion.IDENTITY

func _ready() -> void:
	add_to_group("slime")
	if DisplayServer.get_name() == "headless": return
	_mm = MultiMeshInstance3D.new(); var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	var sm := SphereMesh.new(); sm.radius = PR * 1.7; sm.height = PR * 3.4; sm.radial_segments = 12; sm.rings = 6
	mm.mesh = sm; mm.instance_count = 0; _mm.multimesh = mm; _mm.top_level = true
	var m := StandardMaterial3D.new(); m.albedo_color = color; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.08; m.metallic_specular = 0.9; m.rim_enabled = true; m.rim = 0.6; m.emission_enabled = true
	m.emission = color.darkened(0.6); m.emission_energy_multiplier = 0.4
	_mm.material_override = m; _mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(_mm)

func centroid() -> Vector3:
	return _centroid(x)

static func _centroid(pts: PackedVector3Array) -> Vector3:
	var c := Vector3.ZERO
	for p in pts: c += p
	return c / max(pts.size(), 1)

func is_mine() -> bool:
	return not Net.online() or owner_peer == Props.my_id() or (Net.is_server and owner_peer == 1)

## ---------- hands ----------
## a closed hand at `pos`: the particles within reach stick to it (returns how many)
func grab(hid: String, pos: Vector3) -> int:
	var idx := PackedInt32Array(); var off := PackedVector3Array()
	for i in x.size():
		if x[i].distance_to(pos) < 0.065: idx.append(i); off.append(x[i] - pos)
	if idx.is_empty(): return 0
	handles[hid] = {"pos": pos, "idx": idx, "off": off}
	_awake = 3.0
	Slimes.take(self)
	return idx.size()

func move_handle(hid: String, pos: Vector3) -> void:
	if handles.has(hid): handles[hid].pos = pos; _awake = 3.0

func release(hid: String) -> void:
	handles.erase(hid); _awake = 3.0

func near(pos: Vector3, r := 0.09) -> bool:
	for p in x: if p.distance_to(pos) < r: return true
	return false

## ---------- simulation (owner only) ----------
func _physics_process(delta: float) -> void:
	if is_mine():
		if _awake > 0.0 or not handles.is_empty(): _step(delta)
		_send_t += delta
		if Net.online() and _send_t > 0.05 and (_awake > 0.0 or not handles.is_empty()):
			_send_t = 0.0; Slimes.stream(self)
	else:
		for i in min(x.size(), _net_target.size()): x[i] = x[i].lerp(_net_target[i], 0.35)
	_draw()

func _step(dt: float) -> void:
	var stiff := 0.12 if kind == "runny" else 0.45
	var space := get_world_3d().direct_space_state
	var n := x.size()
	var pred := PackedVector3Array(); pred.resize(n)
	var pinned := {}
	for hid in handles:
		var h: Dictionary = handles[hid]
		for k in h.idx.size(): pinned[h.idx[k]] = h.pos + h.off[k]
	for i in n:
		v[i] += G * dt
		pred[i] = pinned[i] if pinned.has(i) else x[i] + v[i] * dt
	# shape matching: best rotation of the rest shape (Müller 2016 rotation extraction), pull toward the goal
	var c := _centroid(pred)
	var ax := Vector3.ZERO; var ay := Vector3.ZERO; var az := Vector3.ZERO
	for i in n:
		var p := pred[i] - c
		ax += p * q[i].x; ay += p * q[i].y; az += p * q[i].z
	for it in 6:
		var R := Basis(_rot)
		var om: Vector3 = (R.x.cross(ax) + R.y.cross(ay) + R.z.cross(az)) / (abs(R.x.dot(ax) + R.y.dot(ay) + R.z.dot(az)) + 1e-9)
		var w: float = om.length()
		if w < 1e-7: break
		_rot = (Quaternion(om / w, w) * _rot).normalized()
	var Rb := Basis(_rot)
	for i in n:
		if pinned.has(i): continue
		var goal := Rb * q[i] + c
		pred[i] += (goal - pred[i]) * stiff
	# PLASTICITY (putty): wherever it's been stretched a lot, that becomes its new shape
	if kind == "putty":
		var inv := Rb.inverse()
		for i in n:
			var cur := inv * (pred[i] - c)
			if cur.distance_to(q[i]) > 0.02: q[i] = q[i].lerp(cur, 0.04)
		# keep the rest shape CENTRED (Müller assumes Σq = 0): plasticity moved single q[i] and never re-centred, so the
		# goal pulled the whole blob by stiff·R·mean(q) EVERY tick — torn pieces crept/circled and never slept
		# (Zeke+Vale P0 10-26; diagnosis research/water_fracture_cutting_2026-10-26.md §3.4)
		var mq := Vector3.ZERO
		for i in n: mq += q[i]
		mq /= n
		for i in n: q[i] -= mq
	# open hands push it aside (anyone's hand on this peer, and mine)
	for rh in get_tree().get_nodes_in_group("remote_hand"):
		var hp: Vector3 = rh.global_position
		if hp.distance_to(c) > 0.4: continue
		for i in n:
			if pinned.has(i): continue
			var d := pred[i] - hp
			if d.length() < 0.055: pred[i] = hp + d.normalized() * 0.055; _awake = 2.0
	# the world: don't go through floors / tables / props
	var moving := false
	for i in n:
		var qq := PhysicsRayQueryParameters3D.create(x[i] + Vector3(0, PR, 0), pred[i] - Vector3(0, PR, 0), Layers.WORLD | Layers.PROPS)
		var h := space.intersect_ray(qq)
		if not h.is_empty() and not pinned.has(i):
			var nrm: Vector3 = h.normal
			pred[i] = h.position + nrm * PR + Vector3(0, PR, 0) * 0.0
			if nrm.y > 0.7 and pred[i].y < h.position.y + PR: pred[i].y = h.position.y + PR   # floors only: on a table EDGE this lifted the particle (side hits injected up/sideways speed)
		var nv := (pred[i] - x[i]) / dt
		if not h.is_empty(): nv *= 0.6                               # sticky friction on contact
		v[i] = nv * 0.985
		if nv.length() > 0.03: moving = true
		x[i] = pred[i]
	if kind == "runny":                                              # runny: velocities smooth toward the blob's mean (XSPH)
		var mv := Vector3.ZERO
		for i in n: mv += v[i]
		mv /= n
		for i in n: v[i] = v[i].lerp(mv, 0.1)
	_awake = (_awake - dt) if not moving and handles.is_empty() else max(_awake, 1.0)
	if _awake <= 0.0: Slimes.settled(self)
	if handles.size() >= 2: _maybe_tear()

## two hands pulling far enough apart ⇒ it comes apart in two
func _maybe_tear() -> void:
	var hs := handles.values()
	var a: Vector3 = hs[0].pos; var b: Vector3 = hs[1].pos
	var dir := (b - a); if dir.length() < 1e-3: return
	dir = dir.normalized()
	var mid := (a + b) * 0.5
	var ga := PackedInt32Array(); var gb := PackedInt32Array()
	for i in x.size(): (gb if (x[i] - mid).dot(dir) > 0.0 else ga).append(i)
	if ga.size() < 4 or gb.size() < 4: return
	var ca := Vector3.ZERO; for i in ga: ca += x[i]
	var cb := Vector3.ZERO; for i in gb: cb += x[i]
	var gap: float = (cb / gb.size()).distance_to(ca / ga.size())
	var limit := 0.16 if kind == "runny" else 0.28
	if gap > limit:
		var mask := PackedByteArray(); mask.resize(x.size())
		for i in gb: mask[i] = 1
		_born += 1
		Slimes.split(self, mask, blob_id + "." + str(_born))

func _draw() -> void:
	if _mm == null: return
	var mm := _mm.multimesh
	if mm.instance_count != x.size(): mm.instance_count = x.size()
	for i in x.size(): mm.set_instance_transform(i, Transform3D(Basis(), x[i]))
