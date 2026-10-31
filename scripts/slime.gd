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

## THE LOOK (10-27, Zeke+Vale spec §6 "green runny slime appears as linked spheres rather than cohesive dripping viscous
## material"): the particles stay the simulation; what you SEE is one smooth implicit surface over them — a METABALL
## field, the standard way to skin particle fluids (Blinn 1982 "blobby molecules"; Müller et al. 2003 SPH surfaces).
## Each particle is a sphere SDF and they're joined with a polynomial SMOOTH MINIMUM (Quílez, "smooth minimum"), so
## neighbours melt into one glossy body and a stretched blob draws a thinning, necking strand between the pulled parts
## instead of a row of beads. Rendered by sphere-tracing that field inside a box round the blob (one draw call; the
## fragment writes DEPTH so it sorts against the world and your hands). VR-correct: the ray starts at EYE_OFFSET, so
## each eye traces its own ray (Godot multiview: VERTEX is in the centre view's space).
const MAX_BALLS := 24
const BALL_R := PR * 1.7                 ## each particle's skin radius (the old sphere size)
const BLEND := {"runny": 0.035, "putty": 0.022}   ## smooth-union radius: runny melts together more, putty keeps more form
const SLIME_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_front, specular_schlick_ggx;
uniform vec4 balls[24];
uniform int count = 0;
uniform float blend = 0.03;
uniform vec4 tint : source_color = vec4(0.35, 1.0, 0.45, 0.8);
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
float field(vec3 p) {                                   // world space
	float d = 1e3;
	int n = min(count, 24);
	for (int i = 0; i < n; i++) d = smin(d, length(p - balls[i].xyz) - balls[i].w, blend);
	return d;
}
void fragment() {
	vec3 rv = VERTEX - EYE_OFFSET;                       // view space: this eye → the box's far face
	float t_end = length(rv);
	vec3 ro = (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz;
	vec3 rd = normalize((INV_VIEW_MATRIX * vec4(rv / t_end, 0.0)).xyz);
	float t = 0.0; bool hit = false;
	for (int s = 0; s < 64; s++) {
		float d = field(ro + rd * t);
		if (d < 0.0004 + 0.0008 * t) { hit = true; break; }
		t += d;
		if (t > t_end) break;
	}
	if (!hit) discard;
	vec3 p = ro + rd * t;
	const vec2 e = vec2(0.0015, -0.0015);
	vec3 nw = normalize(e.xyy * field(p + e.xyy) + e.yyx * field(p + e.yyx) + e.yxy * field(p + e.yxy) + e.xxx * field(p + e.xxx));
	vec3 nrm = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	NORMAL = nrm;
	vec4 clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(p, 1.0));
	DEPTH = clip.z / clip.w;
	vec3 rdv = normalize(rv);
	float fres = pow(1.0 - clamp(dot(nrm, -rdv), 0.0, 1.0), 3.0);
	ALBEDO = tint.rgb * (0.75 + 0.25 * fres);
	ALPHA = clamp(tint.a + 0.25 * fres, 0.0, 1.0);    // thin edges read denser, like a real gel
	ROUGHNESS = 0.06;
	SPECULAR = 0.7;
	RIM = 0.35; RIM_TINT = 0.6;
	EMISSION = tint.rgb * 0.12;
}
"""
static var _slime_shader: Shader
var _skin: MeshInstance3D
var _skin_mat: ShaderMaterial

func _ready() -> void:
	add_to_group("slime")
	if DisplayServer.get_name() == "headless": return
	if _slime_shader == null: _slime_shader = Shader.new(); _slime_shader.code = SLIME_SHADER
	_skin = MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3.ONE; _skin.mesh = bm; _skin.top_level = true
	_skin_mat = ShaderMaterial.new(); _skin_mat.shader = _slime_shader
	_skin_mat.set_shader_parameter("tint", color); _skin_mat.set_shader_parameter("blend", float(BLEND.get(kind, 0.03)))
	_skin.material_override = _skin_mat; _skin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skin.extra_cull_margin = 0.1; add_child(_skin)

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
		# (10-31, Zeke 10-28 23:55 "it TELEPORTS BACK to an earlier spot … keeps snapping back to where it landed once";
		# spec §6 P0 putty "pieces move toward old held position"): _net_target — what a NON-owner glides toward — was
		# only written while I wasn't simulating it, so after I carried a blob and it settled + went back to the server,
		# my copy glided back to wherever it was before I grabbed it (the server doesn't stream a blob at rest). While I
		# simulate it, the target is where it IS: a hand-back leaves it there until fresh network state says otherwise.
		_net_target = x.duplicate()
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
	if _skin == null: return
	var n: int = min(x.size(), MAX_BALLS)
	if n == 0: _skin.visible = false; return
	_skin.visible = true
	var lo := x[0]; var hi := x[0]
	var vb := PackedVector4Array(); vb.resize(MAX_BALLS)
	for i in n:
		lo = lo.min(x[i]); hi = hi.max(x[i])
		vb[i] = Vector4(x[i].x, x[i].y, x[i].z, BALL_R)
	var pad := Vector3.ONE * (BALL_R + float(BLEND.get(kind, 0.03)) + 0.01)
	lo -= pad; hi += pad
	_skin.global_transform = Transform3D(Basis.from_scale(hi - lo), (lo + hi) * 0.5)   # the box the field lives in
	_skin_mat.set_shader_parameter("balls", vb); _skin_mat.set_shader_parameter("count", n)
