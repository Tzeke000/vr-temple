class_name SonicCells
## AURELION POWER CELLS (props-1108, VR-223; Zeke 11-08) — DATA, not code: data/sonic/cells.json is the ONE table:
##  · cells: SIZE (small/medium/large/xl), ENERGY in small-cell units (small = 1), model, mass, collider, glow hoops
##  · docks: one charger per size — seats ONLY its size, charges what sits in it (charge_s per charge)
##  · guns: which sizes the bay ACCEPTS + the COST a shot (in charges); adapters: extra sizes a gun's bay takes when one is
##    attached (the hook for Zeke's later adapters — none exist yet)
## The game counts CHARGES = energy × charges_per_unit (10): a small cell = 10 SONIC-1 shots. Zeke's models drop in by path.
const PATH := "res://data/sonic/cells.json"
const BANDS := 10                       ## glow hoops on every cell: lit = ceil(charges / capacity × 10)
## (armorymove-1109, VR-231, Zeke 11-08) THE ONE place that knows where the working SONIC-1 station lives: in THE ARMORY
## (armory.gd builds it on every peer at this path ⇒ it carries the gun RPCs). Every caller resolves it through station().
const STATION_PATH := "Armory/SonicStation"
static var _d := {}

static func _load() -> void:
	if not _d.is_empty(): return
	var f := FileAccess.open(PATH, FileAccess.READ)
	var j = JSON.parse_string(f.get_as_text()) if f else null
	_d = j if j is Dictionary else {"charges_per_unit": 10, "default": "small", "cells": {"small": {"size": "small", "energy": 1,
		"model": "", "kg": 0.8, "radius": 0.05, "height": 0.14}}, "docks": {}, "guns": {}, "adapters": {}}

## the working SONIC-1 station under `world` (Net.world), or null (not built / IRIS_NO_SONIC=1)
static func station(world: Node) -> Node:
	return world.get_node_or_null(STATION_PATH) if world else null

static func default_kind() -> String:
	_load(); return str(_d.get("default", "small"))
static func kinds() -> Array:
	_load(); return (_d.cells as Dictionary).keys()
static func has(kind: String) -> bool:
	_load(); return (_d.cells as Dictionary).has(kind)
## the entry for a kind (unknown ⇒ the default kind's)
static func spec(kind: String) -> Dictionary:
	_load()
	var c: Dictionary = _d.cells
	return c.get(kind, c.get(default_kind(), {}))
static func size_of(kind: String) -> String: return str(spec(kind).get("size", kind))
static func per_unit() -> int:
	_load(); return int(_d.get("charges_per_unit", 10))
## a cell's ENERGY in small-cell units (data) and in CHARGES (what the game counts)
static func energy(kind: String) -> float: return float(spec(kind).get("energy", 1))
static func capacity(kind: String) -> int: return maxi(int(round(energy(kind) * per_unit())), 1)

## a DOCK's entry (by size)
static func dock(size: String) -> Dictionary:
	_load(); return (_d.get("docks", {}) as Dictionary).get(size, {})
static func dock_sizes() -> Array:
	_load(); return (_d.get("docks", {}) as Dictionary).keys()

## a GUN's entry: {"accepts": [sizes], "cost": charges a shot}
static func gun(gid: String) -> Dictionary:
	_load(); return (_d.get("guns", {}) as Dictionary).get(gid, {"accepts": ["small"], "cost": 1})
static func cost(gid: String) -> int: return maxi(int(gun(gid).get("cost", 1)), 1)
## the sizes a gun's bay seats: its own + those its attached ADAPTERS add
static func accepted(gid: String, adapters: Array = []) -> Array:
	var out: Array = (gun(gid).get("accepts", ["small"]) as Array).duplicate()
	var ad: Dictionary = _d.get("adapters", {})
	for a in adapters:
		var e: Dictionary = ad.get(str(a), {})
		var fo: Array = e.get("for", [])
		if fo.is_empty() or gid in fo:
			for s in e.get("adds", []): if not (s in out): out.append(s)
	return out
## does this gun's bay SEAT a cell of this kind?
static func fits(gid: String, kind: String, adapters: Array = []) -> bool:
	return has(kind) and size_of(kind) in accepted(gid, adapters)
## the kind a gun's holster hands out: the loaded kind if it fits, else the first kind of an accepted size
static func holster_kind(gid: String, loaded: String, adapters: Array = []) -> String:
	if fits(gid, loaded, adapters): return loaded
	for k in kinds(): if fits(gid, str(k), adapters): return str(k)
	return default_kind()

## how many of the BANDS hoops glow for n charges of a cell of this kind
static func lit(kind: String, n: int) -> int:
	return 0 if n <= 0 else clampi(ceili(float(n) * BANDS / float(capacity(kind))), 1, BANDS)

## the glow hoops (+ the kind's model unless hoops_only) under one Node3D at the cell's centre → [node, hoop materials]
static func build_visual(kind: String, hoops_only := false, band_override := {}) -> Array:
	var s := spec(kind)
	var root := Node3D.new(); root.name = "CellLook"
	var path := str(s.get("model", ""))
	if not hoops_only and path == "" and s.has("style"):     # (gfenergy-1124) a GUN cell (the client's ghost while the server answers)
		root.add_child(build_casing(s))
	elif not hoops_only and path != "" and ResourceLoader.exists(path):
		var inst: Node3D = (load(path) as PackedScene).instantiate()
		root.add_child(inst)
		for mi in inst.find_children("*", "MeshInstance3D", true, false): mi.add_to_group("decor")
	var mats := []
	var b: Dictionary = band_override if not band_override.is_empty() else s
	var hh := float(s.get("height", 0.14)) * 0.3; var rr := float(s.get("radius", 0.05)) * 1.05   # (gfenergy-1124) no band_* ⇒ sized from the cell
	var y0 := float(b.get("band_y0", -hh)); var y1 := float(b.get("band_y1", hh)); var r := float(b.get("band_r", rr))
	if DisplayServer.get_name() != "headless":
		var tm := CylinderMesh.new(); tm.top_radius = r; tm.bottom_radius = r; tm.height = clampf((y1 - y0) / 30.0, 0.003, 0.006)
		tm.radial_segments = 20; tm.rings = 1; tm.cap_top = false; tm.cap_bottom = false
		for i in BANDS:
			var bm := MeshInstance3D.new(); bm.mesh = tm; bm.position = Vector3(0, y0 + (y1 - y0) * i / float(BANDS - 1), 0)
			var m := StandardMaterial3D.new(); m.emission_enabled = true; m.emission = Color(0.3, 0.9, 1.0)
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.cull_mode = BaseMaterial3D.CULL_DISABLED
			bm.material_override = m; bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(bm); bm.add_to_group("decor"); mats.append(m)
	return [root, mats]

## (Zeke 11-08) the GLASS WINDOW + ENERGY CORE: the model's "EnergyGlass" surface becomes clear glass, and an emissive core
## inside fills to the charge. Returns [node, core MeshInstance3D, core material] (core null when the model has no glass).
static func build_cell(kind: String) -> Array:
	var s := spec(kind)
	var root := Node3D.new(); root.name = "CellLook"
	var path := str(s.get("model", ""))
	var found_glass := false
	if path == "" and s.has("style"):                  # (gfenergy-1124) a GUN cell: a procedural casing sized to its gun
		root.add_child(build_casing(s)); found_glass = true
	elif path != "" and ResourceLoader.exists(path):
		var inst: Node3D = (load(path) as PackedScene).instantiate()
		root.add_child(inst)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			mi.add_to_group("decor")
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # a 0.1–0.4 m cell: its shadow isn't worth
			var m: Mesh = (mi as MeshInstance3D).mesh                                              #   2 shadow draws (renderbudget RB3)
			if m == null: continue
			for i in m.get_surface_count():
				var sm := m.surface_get_material(i)
				if sm and str(sm.resource_name).begins_with("EnergyGlass"):
					(mi as MeshInstance3D).set_surface_override_material(i, glass_mat()); found_glass = true
	if not s.has("core_r"): return [root, null, null]
	var core := MeshInstance3D.new(); core.name = "Core"
	var cm := CylinderMesh.new(); cm.top_radius = float(s.core_r); cm.bottom_radius = float(s.core_r); cm.height = 1.0
	cm.radial_segments = 16; cm.rings = 1; core.mesh = cm
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.35, 0.9, 1.0); mat.emission_enabled = true; mat.emission = Color(0.35, 0.9, 1.0)
	core.material_override = mat; core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(core); core.add_to_group("decor")
	core.set_meta("y0", float(s.core_y0)); core.set_meta("y1", float(s.core_y1)); core.set_meta("glass", found_glass)
	return [root, core, mat]

## (gfenergy-1124, DK-GF-11, Zeke VR 11-23 22:22: "a gigantic charge thing", "looks like you just put this together") a GUN CELL's
## casing from its data 'style' (cells.json): two gunmetal end caps (a contact nub on top), thin ACCENT rings where the caps meet the
## window, `ribs` slim spines across the window, and the clear GLASS sleeve the core drains behind. ONE opaque mesh (vertex colours)
## + the glass = 2 draws (+ the core) — the same as a model cell (renderbudget). Origin = the cell's centre, axis = +Y.
static var _casing_mat: StandardMaterial3D
static func build_casing(s: Dictionary) -> Node3D:
	var st: Dictionary = s.get("style", {})
	var r := float(s.get("radius", 0.016)); var h := float(s.get("height", 0.085)); var cap := float(st.get("cap", h * 0.17))
	var ca: Array = st.get("casing", [0.1, 0.1, 0.12]); var ac: Array = st.get("accent", [0.3, 0.78, 0.92])
	var casing := Color(float(ca[0]), float(ca[1]), float(ca[2])); var accent := Color(float(ac[0]), float(ac[1]), float(ac[2]))
	var steel := casing.lerp(Color(0.55, 0.57, 0.6), 0.55)
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y0 := -h * 0.5; var y1 := h * 0.5
	_tube(stl, r, r, y0, y0 + cap, casing, true, true)                       # bottom cap
	_tube(stl, r, r, y1 - cap, y1, casing, true, true)                       # top cap
	_tube(stl, r * 0.97, r * 0.97, y0 - h * 0.025, y0, steel, true, false)   # the base plate (a hair narrower)
	_tube(stl, r * 0.42, r * 0.42, y1, y1 + h * 0.05, steel, false, true)   # the contact nub
	var ring := maxf(h * 0.022, 0.0015)
	_tube(stl, r * 1.04, r * 1.04, y0 + cap - ring, y0 + cap, accent, true, true)   # accent rings at the window's ends
	_tube(stl, r * 1.04, r * 1.04, y1 - cap, y1 - cap + ring, accent, true, true)
	var ribs := int(st.get("ribs", 2)); var rw := r * 0.32
	for k in ribs:                                                           # slim spines across the window (it reads as a cased cell)
		var a := TAU * (float(k) / float(maxi(ribs, 1))) + PI * 0.5
		var c := Vector3(cos(a), 0, sin(a)) * (r * 0.93)
		_box(stl, c, Vector3(cos(a), 0, sin(a)), Vector3(rw, y1 - y0 - 2.0 * cap, r * 0.16), y0 + cap, casing)
	if _casing_mat == null:
		_casing_mat = StandardMaterial3D.new(); _casing_mat.resource_name = "GunCellCasing"
		_casing_mat.vertex_color_use_as_albedo = true; _casing_mat.cull_mode = BaseMaterial3D.CULL_DISABLED; _casing_mat.metallic = 0.75; _casing_mat.roughness = 0.38
	var body := MeshInstance3D.new(); body.name = "Casing"; body.mesh = stl.commit(); body.material_override = _casing_mat
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; body.add_to_group("decor")
	var glass := MeshInstance3D.new(); glass.name = "EnergyGlass"
	var gm := CylinderMesh.new(); gm.top_radius = r * 0.94; gm.bottom_radius = r * 0.94; gm.height = h - 2.0 * cap; gm.radial_segments = 20; gm.rings = 1
	gm.cap_top = false; gm.cap_bottom = false; glass.mesh = gm; glass.material_override = glass_mat()
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; glass.add_to_group("decor")
	var n := Node3D.new(); n.name = "GunCell"; n.add_child(body); n.add_child(glass)
	return n

## a capped tube (y from a to b) into the surface tool, flat vertex colour
static func _tube(stl: SurfaceTool, r0: float, r1: float, a: float, b: float, col: Color, cap_lo: bool, cap_hi: bool) -> void:
	var seg := 20
	for i in seg:
		var t0 := TAU * i / seg; var t1 := TAU * (i + 1) / seg
		var p0 := Vector3(cos(t0), 0, sin(t0)); var p1 := Vector3(cos(t1), 0, sin(t1))
		var q := [p0 * r0 + Vector3(0, a, 0), p1 * r0 + Vector3(0, a, 0), p1 * r1 + Vector3(0, b, 0), p0 * r1 + Vector3(0, b, 0)]
		var nn := [p0, p1, p1, p0]
		for k in [0, 2, 1, 0, 3, 2]: stl.set_color(col); stl.set_normal(nn[k]); stl.add_vertex(q[k])
		if cap_lo: for v in [Vector3(0, a, 0), p0 * r0 + Vector3(0, a, 0), p1 * r0 + Vector3(0, a, 0)]: stl.set_color(col); stl.set_normal(Vector3.DOWN); stl.add_vertex(v)
		if cap_hi: for v in [Vector3(0, b, 0), p1 * r1 + Vector3(0, b, 0), p0 * r1 + Vector3(0, b, 0)]: stl.set_color(col); stl.set_normal(Vector3.UP); stl.add_vertex(v)

## a box (size: across, along Y, radial depth) centred on `c` in XZ, facing out along `out`, its bottom at y = y_lo
static func _box(stl: SurfaceTool, c: Vector3, out: Vector3, sz: Vector3, y_lo: float, col: Color) -> void:
	var side := Vector3.UP.cross(out).normalized()
	var o := c + Vector3(0, y_lo + sz.y * 0.5, 0)
	var ax := [side * sz.x * 0.5, Vector3.UP * sz.y * 0.5, out * sz.z * 0.5]
	var corners := []
	for i in 8: corners.append(o + ax[0] * (1 if i & 1 else -1) + ax[1] * (1 if i & 2 else -1) + ax[2] * (1 if i & 4 else -1))
	var fn := [-ax[0], ax[0], -ax[1], ax[1], -ax[2], ax[2]]
	var fi := 0
	for quad in [[0, 2, 6, 4], [1, 5, 7, 3], [0, 4, 5, 1], [2, 3, 7, 6], [0, 1, 3, 2], [4, 6, 7, 5]]:
		var nrm: Vector3 = (fn[fi] as Vector3).normalized(); fi += 1
		for k in [0, 1, 2, 0, 2, 3]: stl.set_color(col); stl.set_normal(nrm); stl.add_vertex(corners[quad[k]])

static var _glass: StandardMaterial3D
static func glass_mat() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new(); _glass.resource_name = "CellGlass"
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _glass.albedo_color = Color(0.55, 0.85, 1.0, 0.18)
		_glass.roughness = 0.05; _glass.metallic = 0.0; _glass.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		_glass.rim_enabled = true; _glass.rim = 0.4; _glass.cull_mode = BaseMaterial3D.CULL_BACK
	return _glass

## the core for a charge fraction f (0..1): its height from the bottom of the window; `pulse` 0..1 = charging (a breathing glow),
## full = steady bright, empty = gone
static func paint_core(core: MeshInstance3D, mat: StandardMaterial3D, f: float, pulse: float) -> void:
	if core == null: return
	var y0: float = core.get_meta("y0"); var y1: float = core.get_meta("y1")
	f = clampf(f, 0.0, 1.0)
	core.visible = f > 0.001
	var h := maxf((y1 - y0) * f, 0.001)
	core.scale = Vector3(1, h, 1); core.position = Vector3(0, y0 + h * 0.5, 0)
	var e := 1.6 + 1.4 * f
	if pulse > 0.0: e *= 0.55 + 0.45 * pulse
	mat.emission_energy_multiplier = e

## light the hoops for n charges (bottom up)
static func paint(mats: Array, kind: String, n: int) -> void:
	var k := lit(kind, n)
	for i in mats.size():
		var m: StandardMaterial3D = mats[i]
		m.albedo_color = Color(0.3, 0.9, 1.0) if i < k else Color(0.05, 0.06, 0.07)
		m.emission_energy_multiplier = 2.0 if i < k else 0.0
