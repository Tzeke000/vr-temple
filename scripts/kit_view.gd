extends "res://scripts/city2_view.gd"
## THE MODULAR KIT test scene (scenes/kit_test.tscn): road puzzle pieces snapped into a small layout (+ the three skins),
## a block of BUILDING PREFABS along it (real buildings picked to fit each lot), the prefab catalogue, the trees — stills
## for Iris to look at + render cost + the kit's checks (printed "KIT <name> PASS|FAIL …"):
##   godot --path . res://scenes/kit_test.tscn -- [--shots=DIR] [--perf=FILE.json] [--day] [--checks]
const RoadKitS := preload("res://scripts/kit/road_kit.gd")
const Prefab := preload("res://scripts/kit/building_prefab.gd")
const TreeKitS := preload("res://scripts/kit/tree_kit.gd")
var V := {}
var lay
var results := {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_env()
	for we in find_children("*", "WorldEnvironment", true, false):        # (a kit sheet shows pieces, not the game's dusk haze)
		we.environment.fog_density = float(args.get("fog", "0.0025"))
	cam = Camera3D.new(); cam.fov = 75.0; cam.far = 2000.0; add_child(cam); cam.current = true
	city = Node3D.new(); city.name = "Kit"; add_child(city)
	var t0 := Time.get_ticks_msec()
	var ground := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(1400, 1400); ground.mesh = pm
	ground.position = Vector3(0, -0.05, 0); ground.material_override = _std(Color(0.3, 0.33, 0.25)); city.add_child(ground)
	# ---- the layout: an avenue (4-lane) N–S through a 4-way junction; east a taper down to a 2-lane street + a corner; west a T
	lay = RoadKitS.Layout.new()
	var a0: int = lay.add("straight_4")
	var cw: int = lay.attach(a0, 0, "crosswalk_4", 1)
	var x: int = lay.attach(cw, 0, "cross_4", 2)
	var n1: int = lay.attach(x, 0, "straight_4", 1)
	var n2: int = lay.attach(n1, 0, "straight_4", 1)
	var tp: int = lay.attach(x, 1, "taper_2_4", 1)
	var e1: int = lay.attach(tp, 0, "straight_2", 0)
	var e2: int = lay.attach(e1, 1, "crosswalk_2", 0)
	var cn: int = lay.attach(e2, 1, "corner_2", 0)
	var e3: int = lay.attach(cn, 1, "straight_2", 0)
	lay.attach(e3, 1, "straight_2", 0)
	var w1: int = lay.attach(x, 3, "straight_4", 0)
	var tee: int = lay.attach(w1, 1, "tee_4", 1)
	lay.attach(tee, 0, "straight_4", 1); lay.attach(tee, 2, "straight_4", 0)
	var s1: int = lay.attach(a0, 1, "straight_4", 0)
	lay.attach(s1, 1, "straight_4", 0)
	results["KIT1 a 2-lane end refused on a 4-lane socket"] = lay.attach(n2, 0, "straight_2", 1) == -1
	results["KIT2 the layout snaps clean (no socket touches a wrong one): %s" % str(lay.check())] = lay.check().is_empty()
	lay.build(city, args.get("skin", "nyc"))
	var xc: Vector3 = lay.parts[x].xf.origin
	# ---- the three skins, side by side (a junction + its arms each)
	for k in RoadKitS.SKINS.size():
		var L = RoadKitS.Layout.new()
		var j: int = L.add("cross_2", Transform3D(Basis(), Vector3(-220.0 + k * 45.0, 0, 120)))
		for s in 4: L.attach(j, s, "crosswalk_2", 0)
		var r: Node3D = L.build(city, RoadKitS.SKINS.keys()[k])
		var lb := Label3D.new(); lb.text = RoadKitS.SKINS.keys()[k]; lb.font_size = 160; lb.pixel_size = 0.02; TextBoard.board(lb)
		lb.position = Vector3(-220.0 + k * 45.0, 6, 104); lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED; city.add_child(lb)
	# ---- every piece on its own, labelled (the puzzle set), in a row south of everything
	var P = RoadKitS.Layout.new()
	for k in RoadKitS.TYPES.size():
		var at := Vector3(-300.0 + k * 50.0, 0, 260.0)
		P.add(RoadKitS.TYPES[k], Transform3D(Basis(), at))
		var pl := Label3D.new(); pl.text = RoadKitS.TYPES[k]; pl.font_size = 140; pl.pixel_size = 0.02; pl.outline_size = 16; TextBoard.board(pl)
		pl.position = at + Vector3(0, 5, -22); pl.billboard = BaseMaterial3D.BILLBOARD_ENABLED; city.add_child(pl)   # tp-guard: not-player (a label)
	P.build(city, args.get("skin", "nyc"))
	# ---- a block of prefabs along the avenue (east + west), one builder for all of them
	var c2 := Node3D.new(); c2.set_script(load("res://scripts/city2.gd")); city.add_child(c2); c2.begin(int(args.get("seed", "1031")))
	var T4 := RoadKitS.total("4") * 0.5
	var row := [["commercial", 22, 25], ["residential", 18, 40], ["office", 30, 120], ["residential", 14, 18], ["commercial", 24, 60],
		["civic", 28, 30], ["residential", 12, 12], ["industrial", 26, 15], ["office", 26, 75]]
	var fits := []
	for side in [1.0, -1.0]:
		var z := 30.0 if side > 0 else 26.0
		for i in row.size():
			var r: Array = row[(i + (0 if side > 0 else 4)) % row.size()]
			var lot := Vector2(float(r[1]), 24.0)
			var party := []
			if i > 0: party.append("right" if side > 0 else "left")
			if i < row.size() - 1: party.append("left" if side > 0 else "right")
			var b := Prefab.pick(r[0], lot, float(r[2]), i * 7 + (0 if side > 0 else 100), {"party": party})
			if b.is_empty(): continue
			var at := Vector2(side * (T4 + 12.5), z - lot.x * 0.5)
			while absf(at.y - xc.z) < T4 + lot.x * 0.5 + 1.0:        # (skip the junction + the cross street)
				z -= 2.0; at = Vector2(side * (T4 + 12.5), z - lot.x * 0.5)
			var placed := Prefab.place(b, at, -PI * 0.5 * side)
			c2.gen.build(placed); fits.append([b, placed, lot, float(r[2]), r[0]])
			z -= lot.x
	# ---- the prefab catalogue: every type × 3 seeds on a 30 × 30 lot, at its typical height
	var H := {"office": 90.0, "residential": 30.0, "commercial": 22.0, "industrial": 14.0, "civic": 26.0, "house": 9.0}
	var k := 0
	for kind in Prefab.KINDS:
		for sd in 3:
			var lot := Vector2(24.0, 24.0)
			var b := Prefab.pick(kind, lot, H[kind], sd)
			if b.is_empty(): continue
			c2.gen.build(Prefab.place(b, Vector2(200.0 + (k % 6) * 34.0, -120.0 + (k / 6) * 34.0), 0.0)); k += 1
	c2.finish()
	var kinds := {}
	for e in Prefab.catalogue(): kinds[e.kind] = kinds.get(e.kind, 0) + 1
	results["KIT3 the catalogue: %d real buildings, %s" % [Prefab.catalogue().size(), str(kinds)]] = kinds.size() >= 4
	# determinism + fit
	var b1 := Prefab.pick("residential", Vector2(18, 24), 30.0, 7); var b2 := Prefab.pick("residential", Vector2(18, 24), 30.0, 7)
	results["KIT4 same (kind, lot, height, seed) → the same building"] = JSON.stringify(b1) == JSON.stringify(b2)
	var worst := 0.0
	for f in fits:
		var lo := Vector2(INF, INF); var hi := -lo
		for p in f[0].p: lo = lo.min(Vector2(p[0], p[1])); hi = hi.max(Vector2(p[0], p[1]))
		worst = maxf(worst, maxf(absf((hi - lo).x - f[2].x), absf((hi - lo).y - f[2].y)))
	results["KIT5 every prefab fills its lot (worst %.2f m off)" % worst] = worst < 0.05
	# ---- trees (tree_kit.gd: real CC0/CC-BY models with LODs + impostors, or the procedural fallback)
	var tk = TreeKitS.new(); city.add_child(tk)
	var pts := []
	for s in [1.0, -1.0]:
		for i in 14: pts.append(Vector3(s * (RoadKitS.width("4") * 0.5 + 1.2), RoadKitS.KERB, 40.0 - i * 9.0))
	for i in 10: pts.append(Vector3(xc.x + 30.0 + i * 8.0, RoadKitS.KERB, xc.z + RoadKitS.width("2") * 0.5 + 1.2))
	tk.plant(pts, 1031)
	for i in TreeKitS.species().size():
		tk.plant_one(i, Vector3(-120.0 + i * 14.0, 0.0, 60.0))
	print("KIT build %d ms" % (Time.get_ticks_msec() - t0))
	V = {
		"avenue_street": [Vector3(RoadKitS.width("4") * 0.5 + 2.0, 1.7, 40), Vector3(4, 10, -60)],
		"junction": [xc + Vector3(22, 16, 22), xc],
		"taper_corner": [xc + Vector3(60, 30, 40), xc + Vector3(75, 0, -10)],
		"prefab_row": [Vector3(-6, 8, 50), Vector3(30, 25, -20)],
		"skins": [Vector3(-175, 40, 165), Vector3(-175, 0, 118)],
		"catalogue": [Vector3(285, 55, 15), Vector3(285, 15, -95)],
		"trees": [Vector3(-100, 4, 85), Vector3(-90, 4, 60)],
		"overview": [Vector3(110, 120, 120), Vector3(10, 0, -40)],
		"pieces_a": [Vector3(-175, 75, 320), Vector3(-175, 0, 255)],
		"pieces_b": [Vector3(-25, 75, 320), Vector3(-25, 0, 255)],
		"pieces_c": [Vector3(165, 60, 310), Vector3(165, 0, 255)],
	}
	_place(V.avenue_street)
	if args.has("checks"): _checks.call_deferred()
	elif args.has("shots") or args.has("perf"): _probe.call_deferred()

func vantage_table() -> Dictionary: return V

## colliders vs the kit's numbers: roadway at 0, sidewalk at KERB, a prefab's roof at its height
func _checks() -> void:
	for i in 4: await get_tree().physics_frame
	var ss := get_world_3d().direct_space_state
	var hit := func(p: Vector3):
		var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 400, 0), p - Vector3(0, 5, 0)); var r := ss.intersect_ray(q)
		return r.position.y if r else -99.0
	var W := RoadKitS.width("4") * 0.5
	var ok_road := 0; var ok_walk := 0; var n := 0
	for i in lay.parts.size():
		var p: Dictionary = lay.parts[i]
		if not str(p.type).begins_with("straight_4"): continue
		n += 1
		if n == 1: print("KIT probe road ", hit.call(p.xf * Vector3(W * 0.5, 0, 1.0)), " walk ", hit.call(p.xf * Vector3(W + 2.0, 0, 1.0)), " at ", p.xf.origin)
		if absf(hit.call(p.xf * Vector3(W * 0.5, 0, 1.0))) < 0.01: ok_road += 1
		else: print("KIT probe miss road ", hit.call(p.xf * Vector3(W * 0.5, 0, 1.0)), " part ", i, " at ", p.xf * Vector3(W * 0.5, 0, 1.0))
		if absf(hit.call(p.xf * Vector3(W + 2.0, 0, 1.0)) - RoadKitS.KERB) < 0.01: ok_walk += 1
	results["KIT6 roadway colliders at 0 (%d/%d) + sidewalk at +0.15 (%d/%d)" % [ok_road, n, ok_walk, n]] = ok_road == n and ok_walk == n and n > 0
	for k in results: print("KIT %s %s" % ["PASS" if results[k] else "FAIL", k])
	if args.has("shots") or args.has("perf"): _probe()
	else: get_tree().quit()

func _std(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.95; return m
