extends SceneTree
## (b9rails2-1124, DK-9-2) MEASURE every gun's RAILS on its own model: ray profiles along the gun (1 mm steps) on each face (top / under /
## left / right); a Picatinny-style rail shows as a run of >= 3 slot DIPS (0.7-6 mm deep, 2.5-8 mm wide) at an 8-13 mm pitch.
## Prints one RAIL line per run: gun face z_front z_rear top(height off the face's ray origin axis) pitch slot0 slots. Read-only.
##   godot --headless --path <project> -s tools/b9rails2/rail_scan.gd [gun …]
func tris(path: String) -> TriangleMesh:
	var faces := PackedVector3Array()
	var ps = load(path)
	if ps == null: return null
	var root: Node3D = ps.instantiate()
	var stack: Array = [[root, Transform3D()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var n: Node = it[0]; var xf: Transform3D = it[1]
		for c in n.get_children():
			var cx: Transform3D = xf * (c as Node3D).transform if c is Node3D else xf
			if c is MeshInstance3D and (c as MeshInstance3D).mesh:
				for v in (c as MeshInstance3D).mesh.get_faces(): faces.append(cx * v)
			stack.append([c, cx])
	root.free()
	var tm := TriangleMesh.new()
	return tm if tm.create_from_faces(faces) else null

## profile: h[i] = how far OUT the surface is along `out` at z (−INF = air)
func profile(tm: TriangleMesh, out: Vector3, lat: Vector3, l: float, z0: float, z1: float) -> Array:
	var h: Array = []
	var z := z0
	while z <= z1:
		var o: Vector3 = out * 0.4 + lat * l + Vector3(0, 0, z)
		var r: Dictionary = tm.intersect_ray(o, -out)
		h.append(-INF if r.is_empty() else (r.position as Vector3).dot(out))
		z += 0.001
	return h

func runs(h: Array, z0: float) -> Array:
	var out: Array = []
	var n := h.size()
	var dips: Array = []                        # [centre z, depth, top]
	var i := 0
	while i < n:
		if h[i] == -INF: i += 1; continue
		# local top = max over ±6 mm
		var top := -INF
		for j in range(maxi(0, i - 6), mini(n, i + 7)): top = maxf(top, h[j])
		if top - h[i] >= 0.0007:
			var j := i
			while j < n and h[j] != -INF and top - h[j] >= 0.0007: j += 1
			var w := j - i
			if w >= 2 and w <= 8:
				var mn := INF
				for k in range(i, j): mn = minf(mn, h[k])
				if top - mn <= 0.006: dips.append([z0 + (i + j - 1) * 0.0005, top - mn, top])
			i = j
		else: i += 1
	var cur: Array = []
	for d in dips:
		if not cur.is_empty():
			var gap: float = d[0] - cur[-1][0]
			if gap < 0.008 or gap > 0.013 or absf(d[2] - cur[-1][2]) > 0.002:
				if cur.size() >= 3: out.append(cur)
				cur = []
		cur.append(d)
	if cur.size() >= 3: out.append(cur)
	return out

func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd")
	var want: Array = []
	for a in OS.get_cmdline_user_args(): want.append(a)
	for gid in FA.LAYOUT:
		if not want.is_empty() and not (gid in want): continue
		var L: Dictionary = FA.LAYOUT[gid]
		var tm := tris(str(L.glb))
		if tm == null: print("NOMODEL ", gid); continue
		var mz: float = (L.muzzle as Vector3).z
		var by: float = (L.muzzle as Vector3).y
		var z0 := mz - 0.02; var z1 := 0.45
		var xs: Array = [0.0, -0.004, 0.004, -0.008, 0.008]
		var faces := {"top": [Vector3.UP, Vector3.RIGHT, xs], "under": [Vector3.DOWN, Vector3.RIGHT, xs],
			"left": [Vector3.LEFT, Vector3.UP, []], "right": [Vector3.RIGHT, Vector3.UP, []]}
		for yy in range(-30, 31): faces.left[2].append(by + yy * 0.004); faces.right[2].append(by + yy * 0.004)
		var found := 0
		for f in faces:
			var best := {}
			for l in faces[f][2]:
				for r in runs(profile(tm, faces[f][0], faces[f][1], l, z0, z1), z0):
					var zf: float = r[0][0]; var zr: float = r[-1][0]
					var key := snappedf(zf, 0.01)
					if not best.has(key) or (best[key][0] as Array).size() < r.size(): best[key] = [r, l]
			for key in best:
				var r: Array = best[key][0]; var l: float = best[key][1]
				var pitch: float = (float(r[-1][0]) - float(r[0][0])) / (r.size() - 1)
				print("RAIL %s %s lat %.4f z %.4f..%.4f top %.4f pitch %.5f slot0 %.4f slots %d depth %.4f" % [gid, f, l, r[0][0], r[-1][0], r[0][2], pitch, r[0][0], r.size(), r[0][1]])
				found += 1
		if found == 0: print("NORAIL ", gid)
	quit(0)
