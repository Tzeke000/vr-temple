extends Node3D
## CLOTH LAB (bug pass 4, OFFLINE TESTS ONLY — rig_iris "cloth_lab"): spawns test sheets of any textile far above the
## world (each with its own floor), slaps / holds / blows on them and RECORDS every physics tick — so the research doc's
## acceptance tests (§4.3 T1–T5, §T.8 X1–X4) are measured in the real game's cloth.gd, not assumed.
##   spawn   {name, textile, size, cells, pin: top|none|corners|pole, at, rot (deg), wind [m/s] (a steady blower), backstop}
##   rec     {name, secs}  start recording a cloth (a lab sheet OR any world cloth by node name) → rec_get {name} later
##   slap    {name, v, dir|"normal", rows: "hem"|"all"|"fly"}  a velocity kick (hem = the free edge farthest from the pins)
##   still   {name, on}    the breeze + blower off / back
##   grab    {name, at, move} / release {name}   a hand-style grip (cloth.grab) — its handle moved by `move`
##   corners {name, gap}   move a corners-pinned sheet's two attachments to `gap` metres apart (about their middle)
##   clear
const LAB := Vector3(0.0, 30.0, 0.0)          ## (near the origin: Jolt re-centres a soft body every step in float32 — 60–150 m out
                                              ##  that rounding wandered "pinned" points 0.3–2.7 mm; the world cloths sit within ~20 m)
var _rec := {}                           ## name -> recorder Dictionary
var _tweens: Array = []

func find_cloth(nm: String) -> SoftBody3D:
	var n := get_node_or_null(NodePath(nm))
	if n is SoftBody3D: return n
	for c in get_tree().root.find_children(nm, "SoftBody3D", true, false): return c
	return null

func op(r: Dictionary) -> Dictionary:
	match str(r.get("op", "")):
		"spawn": return _spawn(r)
		"rec":
			var cl := find_cloth(str(r.get("name", "")))
			if cl == null: return {"ok": false, "error": "no cloth"}
			_rec[cl.name] = _new_rec(cl, float(r.get("secs", 10.0)), int(r.get("every", 1)))
			return {"ok": true}
		"rec_get":
			var rc = _rec.get(str(r.get("name", "")))
			if rc == null: return {"ok": false, "error": "no recording"}
			return {"ok": true, "done": rc.done, "t": rc.t, "data": rc.data if rc.done else {}}
		"slap": return _slap(r)
		"still":
			var cl := find_cloth(str(r.get("name", "")))
			if cl == null: return {"ok": false}
			if bool(r.get("on", true)) and not cl.has_meta("_wind0"):
				cl.set_meta("_wind0", [cl.wind, cl.gust, cl.extra_wind]); cl.wind = Vector3.ZERO; cl.gust = 0.0; cl.extra_wind = Callable()
			elif not bool(r.get("on", true)) and cl.has_meta("_wind0"):
				var w0: Array = cl.get_meta("_wind0"); cl.wind = w0[0]; cl.gust = w0[1]; cl.extra_wind = w0[2]; cl.remove_meta("_wind0")
			return {"ok": true}
		"grab":
			var cl := find_cloth(str(r.get("name", "")))
			if cl == null: return {"ok": false}
			var at := _v(r.get("at", [0, 0, 0]))
			var n: int = cl.grab("lab", at)
			if r.has("move"): cl.move_handle("lab", at + _v(r.move))
			return {"ok": true, "held": n}
		"release":
			var cl := find_cloth(str(r.get("name", "")))
			if cl: cl.release("lab")
			return {"ok": cl != null}
		"corners":
			var cl := find_cloth(str(r.get("name", "")))
			if cl == null or cl.corners.size() != 2: return {"ok": false}
			var a: Node3D = cl.corners[0]; var b: Node3D = cl.corners[1]
			var mid := (a.global_position + b.global_position) * 0.5; var ax := (b.global_position - a.global_position).normalized()
			var g := float(r.get("gap", 0.6))
			_tweens.append({"a": a, "b": b, "a0": a.global_position, "b0": b.global_position, "a1": mid - ax * g * 0.5, "b1": mid + ax * g * 0.5,
				"t": 0.0, "secs": maxf(float(r.get("secs", 1.0)), 0.011)})          # (slid in over `secs`, not teleported)
			return {"ok": true}
		"points":                                                  # every point, relative to the sheet's spawn point
			var cl := find_cloth(str(r.get("name", "")))
			if cl == null: return {"ok": false}
			var o: Vector3 = cl.get_meta("lab_at", Vector3.ZERO)
			var out := []
			for i in cl._n: out.append(_a(cl.get_point_transform(i) - o))
			return {"ok": true, "points": out}
		"set":                                                      # (bug pass 6) A/B one cloth.gd property on a live sheet
			var cl := find_cloth(str(r.get("name", "")))
			if cl == null or not (str(r.get("prop", "")) in cl): return {"ok": false}
			cl.set(str(r.prop), r.get("value")); cl.wake()
			return {"ok": true, "now": cl.get(str(r.prop))}
		"cost_reset":                                               # (T8) restart the all-cloth cost mean
			var C = load("res://scripts/cloth.gd"); C.cost_sum_us = 0; C.cost_ticks = 0
			return {"ok": true}
		"clear":
			for c in get_children(): c.free()
			_rec.clear(); _tweens.clear()
			return {"ok": true}
	return {"ok": false, "error": "unknown op"}

func _spawn(r: Dictionary) -> Dictionary:
	var nm := str(r.get("name", "Lab"))
	var old := get_node_or_null(NodePath(nm))
	if old: old.free()
	var at := LAB + _v(r.get("at", [0, 0, 0]))
	var pin := str(r.get("pin", "top"))
	var holder := Node3D.new(); holder.name = nm + "_rig"; add_child(holder)
	if bool(r.get("floor", true)):                                 # its own floor 1.5 m under the spawn point
		var fl := StaticBody3D.new(); fl.collision_layer = Layers.WORLD; fl.collision_mask = 0
		var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(3, 0.2, 3); cs.shape = bx; fl.add_child(cs)
		fl.position = at - Vector3(0, float(r.get("floor_below", 1.5)) + 0.1, 0); holder.add_child(fl)
	var cl := SoftBody3D.new(); cl.set_script(load("res://scripts/cloth.gd")); cl.name = nm
	var sz := _v2(r.get("size", [0.6, 0.9])); cl.cloth_size = sz
	var ce: Array = r.get("cells", [8, 12]); cl.cells = Vector2i(int(ce[0]), int(ce[1]))
	cl.textile = str(r.get("textile", "poplin"))
	cl.pin_edge = "top" if pin == "pole" else pin
	cl.backstop = float(r.get("backstop", 0.4 if pin == "pole" else 0.1))
	cl.wind = _v(r.get("breeze", [0, 0, 0])); cl.gust = float(r.get("gust", 0.0))
	var wv := _v(r.get("wind", [0, 0, 0]))
	if wv.length() > 0.0: cl.extra_wind = func(_p: Vector3) -> Vector3: return wv
	cl.emblem = false
	if r.has("air"): cl.air = bool(r.air)
	cl.pole_guard = bool(r.get("guard", pin == "pole")); cl.energy_guard = bool(r.get("eguard", pin == "pole"))
	if r.has("stiff"): cl.set_meta("stiff_override", float(r.stiff))   # (experiments only)
	if pin == "pole":                                              # the fan flag's exact rig: top-pinned sheet turned 90°, its
		cl.rotation.z = PI * 0.5                                   # pinned edge 3 cm from a solid pole's axis
	if pin == "pole" and bool(r.get("pole", true)):
		var pb := StaticBody3D.new(); pb.collision_layer = Layers.WORLD; pb.collision_mask = 0
		var ps := CollisionShape3D.new(); var cy := CylinderShape3D.new(); cy.radius = 0.02; cy.height = sz.x + 1.0; ps.shape = cy
		pb.add_child(ps); pb.position = at + Vector3(-sz.y * 0.5 - 0.03, 0, 0); holder.add_child(pb)
	if pin != "pole": cl.rotation_degrees = _v(r.get("rot", [0, 0, 0]))
	cl.position = at; cl.set_meta("lab_at", at)
	add_child(cl)
	return {"ok": true, "points": cl._n, "mass": cl.total_mass, "pins": cl._edge_pins.size(), "late_pin": cl.late_pin}

## a velocity kick on part of the sheet: hem = the free points in the third farthest from the pins (or all / fly-weighted)
func _slap(r: Dictionary) -> Dictionary:
	var cl := find_cloth(str(r.get("name", "")))
	if cl == null or cl._n == 0: return {"ok": false}
	var pc := _pin_centre(cl)
	var far := 0.0
	for i in cl._free: far = maxf(far, cl.get_point_transform(i).distance_to(pc))
	var dir: Vector3
	if str(r.get("dir", "normal")) == "normal": dir = _normal(cl)
	else: dir = _v(r.dir).normalized()
	var v := float(r.get("v", 1.0)); var rows := str(r.get("rows", "hem"))
	var mp: float = cl.total_mass / float(cl._n); var n := 0
	for i in cl._free:
		if cl._pinned[i]: continue
		var d: float = cl.get_point_transform(i).distance_to(pc) / maxf(far, 1e-3)
		var s := 1.0
		match rows:
			"hem": if d < 0.67: continue
			"fly": s = d                                           # a yaw kick: speed ∝ distance from the pole (the repro's KICK)
		cl.push(i, dir * v * s * mp); n += 1
	cl.wake()
	return {"ok": true, "kicked": n, "dir": _a(dir)}

func _pin_centre(cl) -> Vector3:
	if cl._edge_pins.is_empty(): return cl._anchor
	var c := Vector3.ZERO
	for i in cl._edge_pins: c += cl.get_point_transform(i)
	return c / float(cl._edge_pins.size())

func _normal(cl) -> Vector3:             ## the sheet's mean face normal (area-weighted over its grid cells)
	var n := Vector3.ZERO
	for i in cl._n:
		var j: int = i * 4
		var a: Vector3 = cl.get_point_transform(cl._nb[j + 1]) - cl.get_point_transform(cl._nb[j])
		var b: Vector3 = cl.get_point_transform(cl._nb[j + 3]) - cl.get_point_transform(cl._nb[j + 2])
		var c := a.cross(b)
		if n.dot(c) < 0.0: c = -c
		n += c
	return n.normalized() if n.length() > 1e-6 else Vector3(0, 0, 1)

func _new_rec(cl, secs: float, every: int) -> Dictionary:
	var pc := _pin_centre(cl)
	var corner := -1; var fd := -1.0; var centre := -1; var cd := INF
	for i in cl._free:                                             # the fly corner = the free point farthest from the pins;
		var p: Vector3 = cl.get_point_transform(i)               # the centre point = nearest the sheet's middle
		if p.distance_to(pc) > fd: fd = p.distance_to(pc); corner = i
		if p.distance_to(cl._anchor) < cd: cd = p.distance_to(cl._anchor); centre = i
	var prev := PackedVector3Array(); prev.resize(cl._n)
	for i in cl._n: prev[i] = cl.get_point_transform(i)
	return {"cl": cl, "secs": secs, "every": maxi(1, every), "t": 0.0, "k": 0, "done": false, "prev": prev, "corner": corner, "centre": centre,
		"data": {"t": [], "mean_v": [], "max_v": [], "lz": [], "yaw": [], "angle": [], "corner": [], "centre_y": [], "pin_drift": [],
			"damp": [], "quiet": [], "own_v": [], "e_rm": [], "g_rm": [], "imp": [],
			"points": cl._n, "mass": cl.total_mass, "textile": cl.textile, "pins": cl._edge_pins.size(), "late_pin": cl.late_pin}}

func _physics_process(delta: float) -> void:
	for tw in _tweens:
		tw.t = minf(float(tw.t) + delta, float(tw.secs)); var u: float = smoothstep(0.0, 1.0, float(tw.t) / float(tw.secs))
		if is_instance_valid(tw.a): (tw.a as Node3D).global_position = (tw.a0 as Vector3).lerp(tw.a1, u)
		if is_instance_valid(tw.b): (tw.b as Node3D).global_position = (tw.b0 as Vector3).lerp(tw.b1, u)
	_tweens = _tweens.filter(func(tw): return float(tw.t) < float(tw.secs))
	for nm in _rec.keys():
		var rc: Dictionary = _rec[nm]
		if rc.done: continue
		var cl = rc.cl
		if not is_instance_valid(cl): rc.done = true; continue
		rc.t = float(rc.t) + delta; rc.k = int(rc.k) + 1
		var pc := _pin_centre(cl)
		var prev: PackedVector3Array = rc.prev
		var sp := 0.0; var mx := 0.0; var lz := 0.0; var cen := Vector3.ZERO; var nf := 0
		for i in cl._free:
			if cl._pinned[i]: continue
			var p: Vector3 = cl.get_point_transform(i); var v: Vector3 = (p - prev[i]) / delta
			sp += v.length(); mx = maxf(mx, v.length()); cen += p; nf += 1
			var q := p - pc; lz += q.z * v.x - q.x * v.z                # angular momentum about a vertical axis through the pins (per unit mass)
		for i in cl._n: prev[i] = cl.get_point_transform(i)
		if int(rc.k) % int(rc.every) == 0:
			var D: Dictionary = rc.data
			cen /= float(maxi(1, nf))
			var off := cen - pc
			D.t.append(snappedf(float(rc.t), 0.0001)); D.mean_v.append(sp / float(maxi(1, nf))); D.max_v.append(mx); D.lz.append(lz / float(maxi(1, nf)))
			D.yaw.append(rad_to_deg(atan2(off.z, off.x)))
			D.angle.append(rad_to_deg(atan2(Vector2(off.x, off.z).length(), -off.y)))   # streaming angle: free centroid vs straight down
			D.corner.append(_a(prev[int(rc.corner)])); D.centre_y.append(prev[int(rc.centre)].y)
			D.pin_drift.append(cl.pin_drift())
			# (bug pass 6) the sheet's own view: Jolt damping, at-rest flag, its interval speed, what the guards took out,
			# impulses applied since the last sample
			D.damp.append(cl.damping_coefficient); D.quiet.append(1 if cl._quiet else 0); D.own_v.append(cl.mean_speed)
			D.e_rm.append(cl.energy_removed); D.g_rm.append(cl.guard_removed); D.imp.append(cl.impulses); cl.impulses = 0
		if float(rc.t) >= float(rc.secs): rc.done = true

static func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() == 3 else Vector3.ZERO
static func _v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1])) if a is Array and a.size() == 2 else Vector2(0.6, 0.9)
static func _a(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
