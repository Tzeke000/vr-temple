extends Node3D
## THE CITY (Zeke 10-25: "a mini city with tall skyscrapers / an obstacle course" to web-swing through). North of the
## temple yard: walk out the north side of the courtyard (the ground runs on), or step through the CITY GATE in the north
## yard. Built for VR frame rates: ALL the towers are ONE MultiMesh (one draw call + one shadow pass) with a window
## shader (lit windows from world position — no textures), collision = one StaticBody with a box per tower.
## Local frame: +Z toward the temple. A central AVENUE (x ≈ 0) runs −Z between two walls of skyscrapers (the swing
## canyon) with SKY BRIDGES over it (anchors straight overhead); cross streets every block. The near row is low so the
## skyline steps up from the temple. Everything stays inside the net's pose limit (PosePack.MAX_RANGE) — asserted below.
## THE BIG CITY (Zeke 10-29: "about 8× bigger", varied shapes, cranes, a train) grows round this core: city_big.gd.
## THE COURSE: glowing rings down the avenue then east along a cross street. Fly through ring 1 to start the clock,
## the rings in order (the next one glows), the last one stops it. Each player times themself; best times on the board.

const BLOCK_X := [-56.25, -18.75, 18.75, 56.25]
const BLOCK_Z := [52.0, 15.0, -22.0, -59.0]
const BLOCK_HALF := 12.0
const AVENUE_HALF := 6.75
const STREET_Z := [33.5, -3.5, -40.5]                   ## cross-street centres between the rows
const SKY_BRIDGES := [[28.0, 34.0], [-16.0, 40.0], [-52.0, 30.0]]    ## [z, height] over the avenue
const RINGS := [Vector3(0, 2.6, 70), Vector3(2, 12, 45), Vector3(-3, 19, 24), Vector3(3, 9, 4), Vector3(0, 22, -12),
	Vector3(-3, 13, -30), Vector3(0, 9, -40.5), Vector3(16, 16, -40.5), Vector3(37.5, 11, -40.5), Vector3(60, 15, -40.5)]
const RING_R := 3.0
const GATE_LOCAL := Vector3(-14, 0, 78)                 ## the gate home (city plaza, by the yard edge)
const ARRIVE_LOCAL := Vector3(0, 0, 74)                 ## where the temple's gate drops you (facing the avenue)
const TEMPLE_GATE := Vector3(0, 0, -44)                 ## world: the gate in the north yard
const TEMPLE_ARRIVE := Vector3(0, 0, -38)               ## world: where coming home drops you (facing the temple)
const SEED := 1025

var towers: Array = []                                  ## [{c: Vector3 (world centre of the base), s: Vector3 size}]
var rings: Array = []                                   ## [{node, mat, area}]
var _next := 0
var _t0 := -1.0
var best := {}                                          ## name -> seconds (local, user://course.cfg)
var last_time := -1.0
var _board: Label3D
var _clock: Label3D
var _mats := {}

func _ready() -> void:
	_mats.ground = _mat(Color(0.16, 0.16, 0.17), 0.95)
	_mats.walk = _mat(Color(0.42, 0.41, 0.4), 0.9)
	_mats.line = _mat(Color(0.85, 0.78, 0.4), 0.7)
	_mats.bridge = _mat(Color(0.3, 0.32, 0.36), 0.5, 0.4)
	_ground()
	_build_towers()
	_downtown()
	_big_city.call_deferred()
	_sky_bridges()
	_course()
	_gates()
	_load_best()
	_refresh_board()
	_car.call_deferred()

func _mat(c: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal; return m

func _box(size: Vector3, at: Vector3, m: Material, solid := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b
	mi.position = at; mi.material_override = m; add_child(mi)
	if solid: Solid.box(mi)
	else: Solid.decor(mi)
	return mi

# ---------------------------------------------------------------- ground: asphalt + sidewalk blocks + lane marks
func _ground() -> void:
	# 2 cm under the yard's top so the overlap at the courtyard edge never z-fights; walking across is seamless
	# (runs on under the courtyard's curved edge so there's never a gap between the two)
	var g := _box(Vector3(176, 0.2, 200), Vector3(0, -0.14, 22.0), _mats.ground)
	(g.get_child(0) as StaticBody3D).set_meta("surface", "stone")
	# sidewalks round every block: ONE MultiMesh (one draw call) + one body with a box each
	var walk := MultiMesh.new(); walk.transform_format = MultiMesh.TRANSFORM_3D; walk.mesh = BoxMesh.new()
	walk.instance_count = BLOCK_X.size() * BLOCK_Z.size()
	var wsb := StaticBody3D.new(); wsb.name = "Sidewalks"; wsb.set_meta("surface", "stone"); add_child(wsb)
	var wsz := Vector3(BLOCK_HALF * 2 + 1.5, 0.14, BLOCK_HALF * 2 + 1.5); var k := 0
	for bx in BLOCK_X:
		for bz in BLOCK_Z:
			walk.set_instance_transform(k, Transform3D(Basis.from_scale(wsz), Vector3(bx, 0.03, bz))); k += 1
			var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = wsz; cs.shape = bs; cs.position = Vector3(bx, 0.03, bz); wsb.add_child(cs)
	var wmi := MultiMeshInstance3D.new(); wmi.multimesh = walk; wmi.material_override = _mats.walk; add_child(wmi); Solid.decor(wmi)
	_box(Vector3(0.25, 0.012, 150), Vector3(0, -0.033, 0), _mats.line, false)        # the avenue's centre line
	for sz in STREET_Z: _box(Vector3(150, 0.012, 0.25), Vector3(0, -0.033, sz), _mats.line, false)

# ---------------------------------------------------------------- the towers (one MultiMesh)
func _build_towers() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = SEED
	for bx in BLOCK_X:
		for bz in BLOCK_Z:
			var inner: bool = abs(bx) < 30.0                     # the two columns lining the avenue
			var near: bool = bz > 40.0                           # the first row (toward the temple) stays low
			if inner and not near:                               # canyon walls: one full-block skyscraper each
				_tower(rng, Vector3(bx, 0, bz), Vector2(BLOCK_HALF * 2, BLOCK_HALF * 2) - Vector2(rng.randf_range(0, 3), rng.randf_range(0, 3)), rng.randf_range(52.0, 88.0))
				continue
			var lots := [[-6.0, -6.0], [6.0, -6.0], [-6.0, 6.0], [6.0, 6.0]]
			if rng.randf() < 0.35:                               # sometimes one wide tower
				_tower(rng, Vector3(bx, 0, bz), Vector2(rng.randf_range(16, 22), rng.randf_range(16, 22)), rng.randf_range(14, 26) if near else rng.randf_range(24, 44))
				continue
			for l in lots:
				if rng.randf() < 0.15: continue                  # an empty lot here and there
				var h: float = rng.randf_range(8, 18) if near else rng.randf_range(14, 40)
				_tower(rng, Vector3(bx + l[0], 0, bz + l[1]), Vector2(rng.randf_range(8, 10.5), rng.randf_range(8, 10.5)), h)
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	mm.mesh = BoxMesh.new(); mm.instance_count = towers.size()
	var sb := StaticBody3D.new(); sb.name = "Towers"; sb.set_meta("surface", "stone"); sb.set_meta("city", true); add_child(sb)
	for i in towers.size():
		var t: Dictionary = towers[i]
		var c: Vector3 = t.c + Vector3(0, t.s.y * 0.5, 0)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(t.s), c))
		mm.set_instance_color(i, t.col)
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = t.s; cs.shape = bs; cs.position = c; sb.add_child(cs)
	var mmi := MultiMeshInstance3D.new(); mmi.name = "TowerMeshes"; mmi.multimesh = mm
	mmi.material_override = _window_material(); add_child(mmi); Solid.decor(mmi)

## DOWNTOWN (10-29): slim skyscrapers + narrow alleys + tunnels east of the grid (city_downtown.gd); its towers join
## `towers` (aim assist, the pose-limit check) after the main MultiMesh is built
var downtown: Node3D
func _downtown() -> void:
	downtown = Node3D.new(); downtown.set_script(load("res://scripts/city_downtown.gd")); add_child(downtown)
	downtown.build(_window_material())
	towers.append_array(downtown.towers)

## THE BIG CITY (10-29): every district round the core (city_big.gd); its towers join `towers` too. Built (deferred)
## AFTER the rest of the world: its ~40 bodies made first shifted every later prop's Jolt body id → the solver's contact
## order → the table glasses settled 2 cm apart and fullbreak's slam hit a neighbour (10-29 regress, A/B 7/10 vs 10/10)
var big: Node3D
func _big_city() -> void:
	if OS.get_environment("IRIS_NO_BIG_CITY") == "1": return        # (A/B perf: the old city alone)
	big = Node3D.new(); big.set_script(load("res://scripts/city_big.gd")); add_child(big)
	await big.build()
	towers.append_array(big.towers)

func _tower(rng: RandomNumberGenerator, at: Vector3, foot: Vector2, h: float) -> void:
	var tint := rng.randf_range(0.0, 1.0)
	var col := Color(0.48, 0.5, 0.55).lerp(Color(0.62, 0.55, 0.47), tint) * rng.randf_range(0.8, 1.1)
	towers.append({"c": at, "s": Vector3(foot.x, h, foot.y), "col": col})

## windows from world position: 3.6 m floors, 3 m bays; some lit warm (a city at dusk). Roofs are plain.
func _window_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
global uniform float city_lights;   // 0 noon … 1 night (daynight.gd)
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec3 base = COLOR.rgb;
	float side = step(abs(wnrm.y), 0.5);
	float u = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;
	float fy = fract(wpos.y / 3.6);
	float fx = fract(u / 3.0);
	float win = side * step(0.28, fy) * step(fy, 0.86) * step(0.14, fx) * step(fx, 0.86) * step(3.2, wpos.y);
	float face = abs(wnrm.x) > 0.5 ? sign(wnrm.x) * 37.0 : sign(wnrm.z) * 71.0;   // per face, never per pixel (interpolated normals wobble)
	vec2 id = vec2(floor(u / 3.0) + face, floor(wpos.y / 3.6));
	float r = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 glass = vec3(0.07, 0.09, 0.13);
	ALBEDO = mix(base * (side > 0.5 ? 1.0 : 0.55), glass, win);
	ROUGHNESS = mix(0.85, 0.12, win);
	METALLIC = win * 0.4;
	EMISSION = win * step(mix(0.9, 0.62, city_lights), r) * vec3(1.0, 0.78, 0.48) * 0.9 * mix(0.15, 1.0, city_lights);
}
"""
	var m := ShaderMaterial.new(); m.shader = sh
	return m

# ---------------------------------------------------------------- sky bridges over the avenue (anchor overhead)
func _sky_bridges() -> void:
	for b in SKY_BRIDGES:
		var z: float = b[0]; var h: float = b[1]
		var span := AVENUE_HALF * 2.0 + 4.0                     # into the towers on both sides
		var mi := _box(Vector3(span, 2.4, 3.2), Vector3(0, h, z), _mats.bridge)
		(mi.get_child(0) as StaticBody3D).set_meta("surface", "metal")
		for sx in [-1.0, 1.0]:                                  # glass strip along each side (decor)
			var gl := _box(Vector3(span - 0.4, 1.0, 0.05), Vector3(0, h + 0.2, z + sx * 1.62), _window_glow(), false)
			gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

var _glow_m: StandardMaterial3D
func _window_glow() -> StandardMaterial3D:
	if _glow_m == null:
		_glow_m = _mat(Color(0.1, 0.12, 0.16), 0.1, 0.4); _glow_m.emission_enabled = true
		_glow_m.emission = Color(0.55, 0.75, 1.0); _glow_m.emission_energy_multiplier = 0.6
	return _glow_m

# ---------------------------------------------------------------- the course
func _course() -> void:
	for i in RINGS.size():
		var at: Vector3 = RINGS[i]
		var nxt: Vector3 = RINGS[i + 1] if i + 1 < RINGS.size() else at + (at - RINGS[i - 1])
		var fwd := (nxt - at).normalized()
		var basis := Basis.looking_at(fwd, Vector3.UP)          # ring faces along the course (−Z = forward)
		var holder := Node3D.new(); holder.transform = Transform3D(basis, at); holder.name = "Ring%d" % i; add_child(holder)
		var tor := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = RING_R - 0.18; tm.outer_radius = RING_R + 0.18
		tm.rings = 32; tm.ring_segments = 8; tor.mesh = tm; tor.rotation_degrees = Vector3(90, 0, 0)
		var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.4, 0.5, 0.7); tor.material_override = m; tor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(tor); Solid.decor(tor)
		var num := Label3D.new(); num.text = "START" if i == 0 else ("FINISH" if i == RINGS.size() - 1 else str(i)); num.pixel_size = 0.01
		num.font_size = 64; num.outline_size = 12; num.position = Vector3(0, RING_R + 0.9, 0); num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		holder.add_child(num)
		var ar := Area3D.new(); ar.collision_layer = 0; ar.collision_mask = Layers.PLAYER_BODY
		var cs := CollisionShape3D.new(); var cyl := CylinderShape3D.new(); cyl.radius = RING_R; cyl.height = 1.6
		cs.shape = cyl; cs.rotation_degrees = Vector3(90, 0, 0); ar.add_child(cs); holder.add_child(ar)
		var idx := i
		ar.body_entered.connect(func(b): _through(idx, b))
		rings.append({"node": holder, "mat": m, "area": ar})
	_board = Label3D.new(); _board.pixel_size = 0.006; _board.font_size = 64; _board.outline_size = 12
	_board.position = Vector3(8, 6, 76); _board.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(_board)
	_clock = Label3D.new(); _clock.pixel_size = 0.0035; _clock.font_size = 72; _clock.outline_size = 14   # (10-29 Zeke: "the timer is big in the MIDDLE of my screen — put it top-middle, out of the way") ~8° tall
	_clock.modulate = Color(1, 0.9, 0.5); _clock.visible = false; _clock.no_depth_test = true
	add_child(_clock)
	_light_rings()

func _light_rings() -> void:
	for i in rings.size():
		var m: StandardMaterial3D = rings[i].mat
		if i == _next: m.albedo_color = Color(1.0, 0.75, 0.2)          # the one to go for
		elif i < _next: m.albedo_color = Color(0.3, 0.9, 0.5)          # done
		else: m.albedo_color = Color(0.35, 0.45, 0.7)

## the LOCAL player's body went through ring i (each client times itself)
func _through(i: int, b: Node) -> void:
	if not _is_me(b): return
	course_pass(i)

func course_pass(i: int) -> void:
	if i == 0:
		_next = 1; _t0 = Time.get_ticks_msec() / 1000.0; _light_rings(); _say("GO! Ring 1 of %d" % (rings.size() - 1)); return
	if _t0 < 0.0 or i != _next: return
	_next += 1
	if _next >= rings.size():
		last_time = Time.get_ticks_msec() / 1000.0 - _t0; _t0 = -1.0; _next = 0
		var who := _me_name()
		var pb := float(best.get(who, INF))
		if last_time < pb: best[who] = last_time; _save_best()
		_say("FINISH  %.2f s%s" % [last_time, "  — your best!" if last_time < pb else "  (best %.2f)" % pb])
		_refresh_board()
	else: _say("Ring %d of %d" % [_next - 1, rings.size() - 1])
	_light_rings()

func _is_me(b: Node) -> bool:
	var me = Net.world.player if Net.world else null
	if me == null: return false
	return b == me or (me.get("body") != null and b == me.get("body"))

func _me_name() -> String:
	var me = Net.world.player if Net.world else null
	return str(me.display_name) if me and "display_name" in me else "me"

func _say(t: String) -> void:
	var me = Net.world.player if Net.world else null
	if me and me.has_method("show_notice"): me.show_notice(t)
	print("[course] ", t)

func _process(_delta: float) -> void:
	if _t0 < 0.0: _clock.visible = false; return
	var me = Net.world.player if Net.world else null
	if me == null: return
	var head: Transform3D = me.get_pose()["head"]
	_clock.visible = true
	_clock.global_transform = Transform3D(head.basis, head * Vector3(0, 0.62, -1.6))      # top-middle of the view (~21° up)
	_clock.text = "%.1f" % (Time.get_ticks_msec() / 1000.0 - _t0)

func _refresh_board() -> void:
	var lines := ["SKYLINE COURSE", "through the rings in order", ""]
	var ns := best.keys(); ns.sort_custom(func(a, b): return float(best[a]) < float(best[b]))
	for n in ns.slice(0, 5): lines.append("%s  %.2f s" % [n, best[n]])
	if ns.is_empty(): lines.append("(no times yet)")
	_board.text = "\n".join(lines)

func _load_best() -> void:
	var c := ConfigFile.new()
	if c.load("user://course.cfg") == OK: best = c.get_value("course", "best", {})

func _save_best() -> void:
	var c := ConfigFile.new(); c.set_value("course", "best", best); c.save("user://course.cfg")

# ---------------------------------------------------------------- gates (temple ⇄ city)
func _gates() -> void:
	_gate(to_global(GATE_LOCAL), "TEMPLE", Transform3D(Basis(Vector3.UP, 0.0), TEMPLE_ARRIVE), Vector3(0, 0, 9.0))
	_gate(TEMPLE_GATE, "LUMEN", Transform3D(Basis(Vector3.UP, 0.0), to_global(ARRIVE_LOCAL)), to_global(Vector3(0, 0, -40)))   # (our city = LUMEN, Zeke 10-31)

## a glowing arch at world `at`; walking into it sends the local player to `dest` facing `face_to`
func _gate(at: Vector3, label: String, dest: Transform3D, face_to: Vector3) -> void:
	var g := Node3D.new(); g.top_level = true; add_child(g); g.global_position = at
	g.name = "Gate" + label.capitalize()
	var stone := _mat(Color(0.55, 0.52, 0.5), 0.85)
	for sx in [-1.6, 1.6]: _gbox(g, Vector3(0.5, 4.2, 0.6), Vector3(sx, 2.1, 0), stone)
	_gbox(g, Vector3(3.7, 0.5, 0.6), Vector3(0, 4.45, 0), stone)
	var veil := MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(2.7, 3.9); veil.mesh = q; veil.position = Vector3(0, 1.98, 0)
	var vm := StandardMaterial3D.new(); vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; vm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vm.albedo_color = Color(0.45, 0.65, 1.0, 0.35); vm.cull_mode = BaseMaterial3D.CULL_DISABLED; veil.material_override = vm
	veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; g.add_child(veil); Solid.decor(veil)
	var lb := Label3D.new(); lb.text = label; lb.pixel_size = 0.008; lb.font_size = 64; lb.outline_size = 12
	lb.position = Vector3(0, 5.2, 0); lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; g.add_child(lb)
	var ar := Area3D.new(); ar.collision_layer = 0; ar.collision_mask = Layers.PLAYER_BODY
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(2.6, 3.6, 0.8); cs.shape = bs; cs.position = Vector3(0, 1.8, 0)
	ar.add_child(cs); g.add_child(ar)
	ar.body_entered.connect(func(b): if _is_me(b): send_player(dest.origin, face_to))

func _gbox(parent: Node3D, size: Vector3, at: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b; mi.position = at; mi.material_override = m
	parent.add_child(mi); Solid.box(mi)

## put the local player at `at` (feet), facing `face_to` — desktop body or VR origin (XR Tools teleport)
func send_player(at: Vector3, face_to: Vector3) -> void:
	var me = Net.world.player if Net.world else null
	if me == null: return
	var f := face_to - at; f.y = 0
	var yaw := atan2(-f.x, -f.z)
	if me is CharacterBody3D:
		me.velocity = Vector3.ZERO
		if me.get("_web") and me._web.any(): me._web.release_all(Vector3.ZERO)
		me.global_position = at
		if "_yaw" in me: me._yaw = yaw; me._apply_look()
	elif me.get("body") != null and me.body.has_method("teleport"):
		var pw = me.find_child("PowerWebVR", true, false)
		if pw: pw.drop_all()
		me.body.velocity = Vector3.ZERO
		me.body.teleport(Transform3D(Basis(Vector3.UP, yaw), at))
	_say("→ " + ("the city" if at.z < -60.0 else "the temple"))

## for tests: the towers + key spots in world coordinates
func describe() -> Dictionary:
	var tall := 0.0; var far := 0.0
	for t in towers:
		tall = max(tall, t.s.y)
		for cx in [-0.5, 0.5]:
			for cz in [-0.5, 0.5]:
				far = max(far, (to_global(t.c) + Vector3(t.s.x * cx, t.s.y + 25.0, t.s.z * cz)).length())
	return {"towers": towers.size(), "tallest_m": snappedf(tall, 0.1), "farthest_reach_m": snappedf(far, 0.1),
		"rings": rings.size(), "next_ring": _next, "running": _t0 >= 0.0, "last_time": last_time}

# ---------------------------------------------------------------- THE CAR (web glue strength test, Zeke 10-25: "I might need
# more than about 12 webs to stick a CAR to a building"). Kenney's CC0 sedan as a real 1300 kg prop, parked against the
# east canyon tower. A kiosk on the avenue: LIFT CAR = a hoist holds it 2.5 m up against the wall for HOIST_S — web it to
# the wall (shoot the seam between car and wall) before it lets go; RESET CAR = back to its spot, glue gone.
# The hoist is a PD force on the car (it stays a normal server-simulated prop: everyone sees it via the prop stream).
const CAR_ID := "city_car"
const CAR_KG := 1300.0                      ## a mid-size sedan's kerb mass (~1.2–1.5 t)
const CAR_SCALE := 1.6                      ## Kenney's toy sedan → 2.4 × 1.84 × 4.1 m
const CAR_GAP := 0.01                       ## m between the car's side and the wall (the glue bridges it; 10-31: the real 1.34 m sedan pries off a 3 cm gap — 1 cm holds)
const HOIST_UP := 2.5
const HOIST_S := 12.0
var car: RigidBody3D
var car_home := Transform3D()
var wall_x := 0.0                           ## local x of the tower face the car parks against
var _hoist_t := -1.0
var _hoist_to := Transform3D()

func _car() -> void:
	if not ResourceLoader.exists("res://props/car_sedan/sedan.glb"): return
	var tw = null
	for t in towers:
		if abs(t.c.x - 18.75) < 0.5 and abs(t.c.z - 15.0) < 0.5: tw = t
	if tw == null: return
	wall_x = tw.c.x - tw.s.x * 0.5
	car = RigidBody3D.new(); car.set_script(load("res://scripts/prop.gd"))
	car.prop_id = CAR_ID; car.model_path = "res://props/car_sedan/sedan.glb"; car.model_scale = CAR_SCALE
	car.material_name = "metal"; car.mass_kg = CAR_KG; car.model_collider = "box"
	car.name = "CityCar"
	car.position = Vector3(wall_x - CAR_GAP - 1.2 * CAR_SCALE * 0.5 / 0.75 * 0.75, 0.02, 15.0 + 4.0)   # (body half-width 0.75 × scale)
	add_child(car)
	for c in car.get_children():                                  # a car's edges are nearly square (prop.gd bevels a box by 10 %
		if c is CollisionShape3D and c.shape is BoxShape3D: c.shape.margin = 0.04   # of its smallest side = 18 cm: glue couldn't reach the seam)
	# the box collider is the model's AABB: put its side exactly CAR_GAP off the wall
	var ab := _car_aabb()
	car.position.x += (wall_x - CAR_GAP) - (car.position.x + ab.end.x)
	car.position.y += -ab.position.y + 0.01
	car_home = car.global_transform
	Props.register(car)
	_car_kiosk()

func _car_aabb() -> AABB:
	for c in car.get_children():
		if c is CollisionShape3D and c.shape is BoxShape3D: return AABB(c.position - c.shape.size * 0.5, c.shape.size)
	return AABB(Vector3(-1.2, 0, -2.0), Vector3(2.4, 1.84, 4.1))

func _car_kiosk() -> void:
	var at := Vector3(wall_x - 4.2, 0, 15.0 + 8.0)
	var post := _box(Vector3(0.3, 1.0, 0.3), at + Vector3(0, 0.5, 0), _mats.bridge)
	post.name = "CarKiosk"
	for k in 2:
		var b := Node3D.new(); b.set_script(load("res://scripts/press_button.gd"))
		b.color = Color(0.95, 0.75, 0.1) if k == 0 else Color(0.3, 0.6, 1.0)
		b.position = at + Vector3(-0.07 if k == 0 else 0.07, 1.0, 0) + Vector3(0, 0, 0)
		b.cap_r = 0.05
		add_child(b)
		var act := "car_hoist" if k == 0 else "car_reset"
		b.pressed.connect(func(): Net.do_action(act))
	var lb := Label3D.new(); lb.text = "LIFT CAR  ·  RESET\nlift = held up against the wall %d s:\nweb the seam (balls: grip twice) before it drops" % int(HOIST_S)
	lb.font_size = 40; lb.pixel_size = 0.004; lb.outline_size = 8; lb.position = at + Vector3(0, 1.45, 0)
	lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(lb)

## (authority: Net._server_do) hold the car up against the wall for HOIST_S
func car_hoist() -> void:
	if car == null: return
	Props.take_back(car)
	_hoist_to = Transform3D(car_home.basis, car_home.origin + Vector3(0, HOIST_UP, 0))
	_hoist_t = 0.0
	car.sleeping = false

func car_reset() -> void:
	if car == null: return
	_hoist_t = -1.0
	var g = Net.powers.glue if Net.powers else null
	if g: for id in g.blobs.keys(): if g.blobs.has(id) and (g.blobs[id].a == car or g.blobs[id].b == car): g._remove(id, "reset")
	Props.take_back(car)
	car.global_transform = car_home; car.linear_velocity = Vector3.ZERO; car.angular_velocity = Vector3.ZERO
	Props.snap(car)

func hoisting() -> bool: return _hoist_t >= 0.0

func _physics_process(delta: float) -> void:
	if _hoist_t < 0.0 or car == null or not is_instance_valid(car): return
	_hoist_t += delta
	if _hoist_t > HOIST_S or car.freeze: _hoist_t = -1.0; return
	var st := PhysicsServer3D.body_get_direct_state(car.get_rid())
	var w := TAU * 1.2; var z := 0.9
	var x: Vector3 = _hoist_to.origin - car.global_position
	var f: Vector3 = (x * w * w - st.linear_velocity * 2.0 * z * w + Vector3(0, Strength.G, 0)) * car.mass
	car.apply_central_force(f)
	var q := (_hoist_to.basis.orthonormalized() * car.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := q.get_angle(); var axis := q.get_axis() if ang > 1e-5 else Vector3.ZERO
	if ang > PI: ang -= TAU
	var i_inv: Basis = st.inverse_inertia_tensor
	var tq: Vector3 = (axis * ang * w * w - st.angular_velocity * 2.0 * z * w)
	car.apply_torque(i_inv.inverse() * tq)

