extends RefCounted
## REAL FRAGMENTS (field test 10-26 P0: "breakables leave only COSMETIC shards → pickable, web-able fragments"; research
## water_fracture_cutting §3). A broken thing becomes N real RIGID pieces that split ITS volume and ITS mass:
##  · cells: the object's own box split by jittered random planes (a cheap Voronoi), each shrunk 8 % and its corners jittered
##    so the pieces look broken, built as CONVEX HULLS (good, stable Jolt colliders)
##  · mass = the object's mass × the piece's share of the volume (so a heavy pot gives heavy shards)
##  · velocity = the object's own velocity at the break + a small burst away from the impact (0.4–1.4 m/s) — NOT the old
##    v·0.3 + ±15 rad/s spin; siblings ignore each other for 0.3 s so they don't explode apart from overlap at spawn
##  · layer PROPS ⇒ hands grab them (XR Tools pickable), they knock things, they float/sink by density, magnets take steel ones
##  · local to each client (seeded so everyone sees the same burst); a budget of BUDGET live pieces, oldest go first; they
##    sleep and disappear after LIFE_S (pieces you're holding stay until you let go)
## Counts by family: glass 12, ceramic 9, stone 6, wood 5, other 6.

const BUDGET := 40
const _PP = preload("res://scripts/perf_probe.gd")
const LIFE_S := 60.0
const PICKABLE := preload("res://addons/godot-xr-tools/objects/pickable.gd")
static var _live: Array = []

static func count_for(fam: String) -> int:
	return {"glass": 12, "ceramic": 9, "stone": 6, "wood": 5}.get(fam, 6)

## the object's local box (AABB of its meshes in its own frame)
static func _local_box(p: Node3D) -> AABB:
	# (10-29, Zeke: "every time you break one of these glasses it spawns GIGANTIC glass cubes") — the box took EVERY mesh under
	# the prop, hidden stand-ins and big attached effects included (a pour stream / ripple disc on the water-bar glasses), so
	# the cells were metres wide. Now: VISIBLE meshes only, clipped to the prop's own COLLISION box (+10 %).
	var box := AABB(); var first := true
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree(): continue
		var xf: Transform3D = p.global_transform.affine_inverse() * m.global_transform
		var bb: AABB = xf * m.get_aabb()
		box = bb if first else box.merge(bb); first = false
	var cbox := AABB(); var cfirst := true
	for c in p.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape != null:
			var sa := _shape_aabb((c as CollisionShape3D).shape)
			if sa.size == Vector3.ZERO: continue
			var cb: AABB = (c as Node3D).transform * sa
			cbox = cb if cfirst else cbox.merge(cb); cfirst = false
	if not cfirst:
		var lim := cbox.grow(maxf(cbox.size.length() * 0.05, 0.005))
		box = lim if first else (box.intersection(lim) if box.intersects(lim) else lim)
	if first and cfirst: box = AABB(Vector3(-0.05, -0.05, -0.05), Vector3(0.1, 0.1, 0.1))
	return box

## a collision shape's own-frame box. (10-31 puddle lag) A hull's box straight from its points — get_debug_mesh() BUILT a mesh
## for each of a glass's convex pieces the first time it broke (5–25 ms in the break's frame); same box (a hull's extremes
## are its points)
static func _shape_aabb(sh: Shape3D) -> AABB:
	var pts := PackedVector3Array()
	if sh is ConvexPolygonShape3D: pts = (sh as ConvexPolygonShape3D).points
	elif sh is ConcavePolygonShape3D: pts = (sh as ConcavePolygonShape3D).get_faces()
	else:
		var dm := sh.get_debug_mesh()
		return dm.get_aabb() if dm != null else AABB()
	if pts.is_empty(): return AABB()
	var bb := AABB(pts[0], Vector3.ZERO)
	for q in pts: bb = bb.expand(q)
	return bb

## split a box into n cells by random planes along its longest axis (seeded)
static func _cells(box: AABB, n: int, rng: RandomNumberGenerator) -> Array:
	var cells := [box]
	while cells.size() < n:
		var big := 0
		for i in cells.size(): if (cells[i] as AABB).get_volume() > (cells[big] as AABB).get_volume(): big = i
		var c: AABB = cells[big]
		var ax := 0
		if c.size.y > c.size[ax]: ax = 1
		if c.size.z > c.size[ax]: ax = 2
		var cut := rng.randf_range(0.35, 0.65)
		var a := c; var b := c
		a.size[ax] = c.size[ax] * cut
		b.position[ax] = c.position[ax] + a.size[ax]; b.size[ax] = c.size[ax] - a.size[ax]
		cells.remove_at(big); cells.append(a); cells.append(b)
	return cells

## ── SHAPE-TRUE FRACTURE (10-31, Zeke 10-29: "the pieces don't look like the ORIGINAL object — a broken cup's shards should be
## curved pieces of THAT cup … a MUG → curved pieces + the HANDLE splits … take whatever the object is and break THAT — make
## RANDOM CRACKS across it and the cracks define the pieces"; "the pieces are different colours of blue" — spec §4 P1
## "material- and geometry-specific fracture meshes"). The object's OWN surface is cut into Voronoi cells: n seeds in its
## box (half of them clustered round the impact — real glass shatters finer where it's hit), every triangle of the visible
## model goes to its nearest seed, so a cell's piece is a patch of the real shell — curved glass from a glass, a rim wedge
## from a plate, the handle (or half of it) from a mug — drawn with the object's own materials (its exact colour + gloss),
## colliding as the convex hull of that patch, weighing its share of the surface. Cracks run along triangle edges (a jagged
## line, like a real crack front). No model mesh (a primitive prop) ⇒ the old box cells. ~1–9 k triangles: a few ms.
const MESH_MIN_TRIS := 3
static var _surf_cache := {}         ## prop instance id -> its surfaces (prop-local; props don't change shape — read once, not every break)
static func _model_surfaces(p: Node3D) -> Array:
	var key := p.get_instance_id()
	if _surf_cache.has(key): return _surf_cache[key]
	var out := _read_surfaces(p)
	if _surf_cache.size() > 64: _surf_cache.clear()
	_surf_cache[key] = out
	return out

static func _read_surfaces(p: Node3D) -> Array:
	var out := []
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.visible or m.top_level or m.mesh is PrimitiveMesh: continue
		var skip := false
		var n: Node = m.get_parent()
		while n != null and n != p:                           # a liquid / pour stream / effect under the prop isn't the object;
			if n.has_method("capacity") or (n is Node3D and ((n as Node3D).top_level or not (n as Node3D).visible)): skip = true; break
			n = n.get_parent()                                # (visible BELOW the prop: Breaks hides the prop itself first)
		if skip: continue
		# (fracture2-1105) the mesh in the prop's frame from the LOCAL transforms down the tree, not inv(global) × global:
		# exact wherever the prop stands, so every client reads the same numbers (the pre-fractured sets must match)
		var xf := Transform3D()
		var nn: Node = m
		while nn != null and nn != p:
			if nn is Node3D: xf = (nn as Node3D).transform * xf
			nn = nn.get_parent()
		for si in m.mesh.get_surface_count():
			if m.mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES: continue
			var a := m.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var lv := PackedVector3Array(); lv.resize(vs.size())
			for i in vs.size(): lv[i] = xf * vs[i]
			var ln := PackedVector3Array()
			if a[Mesh.ARRAY_NORMAL] != null:
				var ns: PackedVector3Array = a[Mesh.ARRAY_NORMAL]; ln.resize(ns.size())
				for i in ns.size(): ln[i] = (xf.basis * ns[i]).normalized()
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vs.size()))
			var S := {"v": lv, "n": ln, "uv": a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array(), "i": idx, "mat": m.get_active_material(si)}
			_subdivide(S, MAX_EDGE)
			out.append(S)
	return out

## (props-1105) no triangle longer than this: a lathed wine bottle's wall is ONE triangle from base to shoulder (14.6 cm) —
## it crossed a dozen cells, so every break clipped it a dozen ways (most of the cut's time), and the crack lines on it
## could only be straight across the whole wall. Long edges are split at their midpoints once, when the surface is first
## read (cached per prop) — the shape is unchanged, the mesh just gets fine enough to crack (real-time fracture pipelines
## tessellate the render mesh to the fracture scale for the same reason)
const MAX_EDGE := 1.0                ## (off: splitting every long edge tripled the cut's fragments — see LONG_R instead)
const LONG_R := 0.02                 ## a triangle reaching further than this from its centre is clipped by every cell near it
static func _subdivide(S: Dictionary, max_e: float) -> void:
	var V: PackedVector3Array = S.v; var N: PackedVector3Array = S.n; var U: PackedVector2Array = S.uv; var I: PackedInt32Array = S.i
	var hasN := N.size() == V.size(); var hasU := U.size() == V.size()
	var m2 := max_e * max_e
	var mid := {}                                                  # edge (lo << 32 | hi) → its midpoint vertex: neighbours share it
	var todo := I; var done := PackedInt32Array()
	for _pass in 12:
		var nxt := PackedInt32Array()
		for t in range(0, todo.size() - 2, 3):
			var c := [todo[t], todo[t + 1], todo[t + 2]]
			var l := [V[c[0]].distance_squared_to(V[c[1]]), V[c[1]].distance_squared_to(V[c[2]]), V[c[2]].distance_squared_to(V[c[0]])]
			var e := 0
			if l[1] > l[e]: e = 1
			if l[2] > l[e]: e = 2
			if l[e] <= m2: done.append_array(PackedInt32Array(c)); continue
			var a: int = c[e]; var b: int = c[(e + 1) % 3]; var o: int = c[(e + 2) % 3]
			var key: int = (mini(a, b) << 32) | maxi(a, b)
			var mv: int = mid.get(key, -1)
			if mv < 0:
				mv = V.size(); mid[key] = mv
				V.append((V[a] + V[b]) * 0.5)
				if hasN: N.append((N[a] + N[b]).normalized())
				if hasU: U.append((U[a] + U[b]) * 0.5)
			nxt.append_array(PackedInt32Array([a, mv, o, mv, b, o]))   # (winding kept)
		todo = nxt
		if todo.is_empty(): break
	done.append_array(todo)
	S.v = V; S.n = N if hasN else S.n; S.uv = U if hasU else S.uv; S.i = done

## the pieces of the object's own surface: [{surfs: [{mat, v, n, uv}], centre, area, pts}] in the prop's local frame
static func mesh_pieces(p: Node3D, n: int, at_local: Vector3, rng: RandomNumberGenerator) -> Array:
	var surfs := _model_surfaces(p)
	if surfs.is_empty(): return []
	var box := _local_box(p)
	var seeds := _seeds(box, n, at_local, rng)
	var cas := []
	for si in surfs.size(): cas.append(_centroids(p, si, surfs[si]))   # [centroids, areas] — cached per prop (it breaks again after respawn)
	return _cut(surfs, cas, seeds, cut_opts(p, surfs, box, at_local))

## (props-1105) per-object fracture hints, read on the main thread (the cut itself stays pure data):
##  · keep: y ranges (prop frame) that stay ONE piece unless the hit lands in them — meta frac_keep = [[lo, hi], …] as
##    fractions of the object's height. A wine bottle's thick NECK and its BASE (the punt) survive a fall as chunks while the
##    thin wall shatters — that's how bottles break (the neck + base are the thickest glass)
##  · skip: surfaces that aren't the object — meta frac_skip = material-name parts (the WINE inside a wine bottle)
##  · th: wall thickness for the crack faces (glass 3 mm, ceramic 5 mm; meta frac_th overrides)
static func cut_opts(p: Node3D, surfs: Array, box: AABB, at_local: Vector3) -> Dictionary:
	var o := {"keep": [], "skip": {}, "th": float(p.get_meta("frac_th", 0.003 if str(p.get("material_name")).begins_with("glass") else 0.005))}
	for r in p.get_meta("frac_keep", []):
		var lo: float = box.position.y + float(r[0]) * box.size.y; var hi: float = box.position.y + float(r[1]) * box.size.y
		if at_local.y < lo - 0.01 or at_local.y > hi + 0.01: o.keep.append([lo, hi])      # hit IN it ⇒ it shatters too
	var sk: Array = p.get_meta("frac_skip", [])
	for si in surfs.size():
		var m = surfs[si].mat
		var nm := str(m.resource_name) if m != null else ""
		for part in sk: if nm.contains(str(part)): o.skip[si] = true
	return o

## n Voronoi seeds in the box, 2/3 of them clustered round the hit (rng order = the old inline code: same seed, same burst)
static func _seeds(box: AABB, n: int, at_local: Vector3, rng: RandomNumberGenerator) -> PackedVector3Array:
	var seeds := PackedVector3Array()
	var hit := at_local.clamp(box.position, box.end)
	for k in n:
		var sp: Vector3
		if k < (n * 2) / 3: sp = hit + Vector3(rng.randfn(0, 0.15), rng.randfn(0, 0.15), rng.randfn(0, 0.15)) * box.size
		else: sp = box.position + Vector3(rng.randf(), rng.randf(), rng.randf()) * box.size
		seeds.append(sp.clamp(box.position, box.end))
	return seeds

## the cut itself — pure data in, data out (no nodes, no rng), so it can run on a worker thread. A null in `cas` is computed
## here (and left in `cas` for the caller to cache).
## (props-1105, Zeke 11-04: the wine bottle breaks "like SPIKY HAIR", some mug pieces "not really right") It used to give
## every WHOLE triangle to the seed nearest its centre — but a lathed bottle's wall is ONE triangle from base to shoulder
## (14.6 cm × 7 mm), the mug's 6.8 cm: the pieces were those strips. And a Voronoi cell of a hollow thing can hold the
## FRONT and the BACK wall (one "piece" across the bottle). Now, the way real-time fracture clips the render mesh by the
## cells (Müller, Chentanez & Kim 2013, "Real Time Dynamic Fracture with Volumetric Approximate Convex Decompositions";
## Blender Cell Fracture / Houdini Voronoi Fracture: cells → islands → inside faces):
##  · a triangle whose 3 corners share a seed goes whole; one across a boundary is CLIPPED by the cell planes (the bisector
##    of two seeds), so cracks are straight cuts through the glass wherever they fall, whatever the tessellation
##  · each cell's patch is split into connected ISLANDS (welded, + walls < 6 mm apart join: a mug's inside and outside skin
##    stay one shard); slivers under 4 % of a piece's area join their nearest island
##  · every crack edge gets its CRACK FACE: a strip the wall's thickness deep, so a shard has a broken edge, not a paper rim
##  · opt.keep ranges stay one piece each, opt.skip surfaces aren't cut at all
static func _cut(surfs: Array, cas: Array, seeds: PackedVector3Array, opt := {}) -> Array:
	var n := seeds.size()
	var keep: Array = opt.get("keep", []); var skip: Dictionary = opt.get("skip", {}); var th: float = float(opt.get("th", 0.004))
	var sq := PackedFloat32Array(); sq.resize(n)
	for k in n: sq[k] = seeds[k].length_squared()
	# global numbering: source triangles of every surface (toff), source vertices (voff); fragments after the triangles
	var toff := PackedInt32Array(); var voff := PackedInt32Array(); var NT := 0; var NV := 0
	for si in surfs.size():
		if cas[si] == null: cas[si] = _centroids_of(surfs[si])
		toff.append(NT); voff.append(NV)
		NT += (surfs[si].i as PackedInt32Array).size() / 3; NV += (surfs[si].v as PackedVector3Array).size()
	var tcell := PackedInt32Array(); tcell.resize(NT); tcell.fill(-1)    # whole triangle → its cell (−1: cut, or skipped)
	var near := PackedInt32Array(); near.resize(NV)
	var fv := []; var fn := []; var fu := []; var fm := []; var fs := []                  # fragments: 3 entries a triangle
	var fsi := PackedInt32Array(); var fcl := PackedInt32Array(); var ftt := PackedInt32Array()
	for si in surfs.size():
		if skip.has(si): continue
		var S: Dictionary = surfs[si]
		var CT: PackedVector3Array = (cas[si] as Array)[0]
		var V: PackedVector3Array = S.v; var N: PackedVector3Array = S.n; var UV: PackedVector2Array = S.uv; var I: PackedInt32Array = S.i
		var hasN := N.size() == V.size(); var hasU := UV.size() == V.size()
		var vo := voff[si]; var to := toff[si]
		var SM := PackedInt32Array(); SM.resize(V.size())
		for vi in V.size(): SM[vi] = vo + vi
		for vi in V.size():
			var x: Vector3 = V[vi]; var best := 0; var bd := INF
			for k in n:
				var d := x.distance_squared_to(seeds[k])
				if d < bd: bd = d; best = k
			near[vo + vi] = best
		for t in range(0, I.size() - 2, 3):
			var ia := I[t]; var ib := I[t + 1]; var ic := I[t + 2]
			var ctr: Vector3 = CT[t / 3]
			var whole := -1
			for r in keep.size():
				if ctr.y >= float(keep[r][0]) and ctr.y <= float(keep[r][1]): whole = n + r; break
			if whole < 0:
				var ka := near[vo + ia]
				if ka == near[vo + ib] and ka == near[vo + ic]: whole = ka
			if whole >= 0: tcell[to + t / 3] = whole; continue
			# across a cell boundary: clip it by each candidate cell (a point of the triangle in cell k is ≤ dn + 2R from k)
			var cands := PackedInt32Array()
			var vk := [near[vo + ia], near[vo + ib], near[vo + ic]]
			var gt := to + t / 3
			# a small triangle: the cells that own its corners split it (exact between them; a cell crossing it without
			# owning a corner would be a sliver ≤ its size). A LONG one (a lathed bottle wall, 14.6 cm) can be crossed by
			# the hit's small cells that own none of its corners ⇒ every cell that can reach it clips it (exact)
			var R := maxf(V[ia].distance_to(ctr), maxf(V[ib].distance_to(ctr), V[ic].distance_to(ctr)))
			var small := R <= LONG_R
			if small and (vk[0] == vk[1] or vk[1] == vk[2] or vk[0] == vk[2]):
				var k0: int = vk[0]; var k1: int = vk[1] if vk[1] != vk[0] else vk[2]
				_split2(V, N, UV, hasN, hasU, ia, ib, ic, SM, seeds[k1] - seeds[k0], (sq[k1] - sq[k0]) * 0.5, k0, k1, si, gt, fv, fn, fu, fm, fs, fsi, fcl, ftt)
				continue
			if small:
				for k in vk: cands.append(k)
			else:
				var dn := INF
				for k in n: dn = minf(dn, ctr.distance_to(seeds[k]))
				for k in n:
					if ctr.distance_to(seeds[k]) > dn + 2.0 * R + 1e-6: continue
					var out_k := false                           # wholly nearer one of its corners' seeds than k ⇒ not in k
					for j in vk:
						if j == k: continue
						var pn0: Vector3 = seeds[j] - seeds[k]; var pd0: float = (sq[j] - sq[k]) * 0.5
						if V[ia].dot(pn0) > pd0 and V[ib].dot(pn0) > pd0 and V[ic].dot(pn0) > pd0: out_k = true; break
					if not out_k: cands.append(k)
				if cands.size() == 2:
					var c0 := cands[0]; var c1 := cands[1]
					_split2(V, N, UV, hasN, hasU, ia, ib, ic, SM, seeds[c1] - seeds[c0], (sq[c1] - sq[c0]) * 0.5, c0, c1, si, gt, fv, fn, fu, fm, fs, fsi, fcl, ftt)
					continue
			var src := [vo + ia, vo + ib, vo + ic]                  # (global source vertex ids)
			for k in cands:
				var P := [V[ia], V[ib], V[ic]]
				var PN := [N[ia], N[ib], N[ic]] if hasN else []
				var PU := [UV[ia], UV[ib], UV[ic]] if hasU else []
				var PM := [0, 0, 0]
				var PS := src.duplicate()
				for j in cands:                                   # (only the cells that reach it can bound it: a point's nearest
					if j == k: continue                           #   seed is one of them, so the other planes are implied)
					var pn: Vector3 = seeds[j] - seeds[k]; var pd: float = (sq[j] - sq[k]) * 0.5
					var out_ := false
					for q in P:
						if (q as Vector3).dot(pn) > pd: out_ = true; break
					if not out_: continue
					var r2 := _clip(P, PN, PU, PM, PS, pn, pd, 1 << j)
					P = r2[0]; PN = r2[1]; PU = r2[2]; PM = r2[3]; PS = r2[4]
					if P.size() < 3: break
				if P.size() < 3: continue
				for q in range(1, P.size() - 1):               # fan
					for w in [0, q, q + 1]:
						fv.append(P[w]); fm.append(PM[w]); fs.append(PS[w])
						if hasN: fn.append(PN[w])
						if hasU: fu.append(PU[w])
					fsi.append(si); fcl.append(k); ftt.append(gt)
	var F := {"v": fv, "n": fn, "u": fu, "m": fm, "s": fs, "si": fsi, "cell": fcl, "t": ftt}
	return _islands(surfs, cas, F, tcell, toff, voff, NT, NV, opt, th)

## a triangle across ONE cell plane (cells k0 | k1): the lone corner's side is one triangle, the other side two — emitted
## straight into the fragment lists, winding kept (the cut points carry the other cell's plane bit)
static func _split2(V: PackedVector3Array, N: PackedVector3Array, UV: PackedVector2Array, hasN: bool, hasU: bool, ia: int, ib: int, ic: int, SM: PackedInt32Array,
		pn: Vector3, pd: float, k0: int, k1: int, si: int, gt: int, fv: Array, fn: Array, fu: Array, fm: Array, fs: Array,
		fsi: PackedInt32Array, fcl: PackedInt32Array, ftt: PackedInt32Array) -> void:
	var id := [ia, ib, ic]
	var dd := [V[ia].dot(pn) - pd, V[ib].dot(pn) - pd, V[ic].dot(pn) - pd]
	var sd := [dd[0] <= 0.0, dd[1] <= 0.0, dd[2] <= 0.0]
	if sd[0] == sd[1] and sd[1] == sd[2]:                          # (a tie on the plane: it's all on one side)
		for vv in [ia, ib, ic]:
			fv.append(V[vv]); fm.append(0); fs.append(SM[vv])
			if hasN: fn.append(N[vv])
			if hasU: fu.append(UV[vv])
		fsi.append(si); fcl.append(k0 if sd[0] else k1); ftt.append(gt)
		return
	var i := 0                                                     # the lone corner
	if sd[0] == sd[1]: i = 2
	elif sd[0] == sd[2]: i = 1
	var j := (i + 1) % 3; var k := (i + 2) % 3
	var vi: int = id[i]; var vj: int = id[j]; var vk2: int = id[k]
	var tij: float = dd[i] / (dd[i] - dd[j]); var tki: float = dd[k] / (dd[k] - dd[i])
	var pij := V[vi].lerp(V[vj], tij); var pki := V[vk2].lerp(V[vi], tki)
	var nij := Vector3.ZERO; var nki := Vector3.ZERO; var uij := Vector2.ZERO; var uki := Vector2.ZERO
	if hasN: nij = N[vi].lerp(N[vj], tij).normalized(); nki = N[vk2].lerp(N[vi], tki).normalized()
	if hasU: uij = UV[vi].lerp(UV[vj], tij); uki = UV[vk2].lerp(UV[vi], tki)
	var ci := k0 if sd[i] else k1; var co := k1 if sd[i] else k0  # the lone corner's cell, the other's
	var bi := 1 << co; var bo := 1 << ci                           # a cut point's mask: the plane to the OTHER cell
	# three triangles, appended straight (no temporaries): (i, pij, pki) | (pij, j, k) (pij, k, pki)
	fv.append(V[vi]); fv.append(pij); fv.append(pki)
	fv.append(pij); fv.append(V[vj]); fv.append(V[vk2])
	fv.append(pij); fv.append(V[vk2]); fv.append(pki)
	fm.append(0); fm.append(bi); fm.append(bi); fm.append(bo); fm.append(0); fm.append(0); fm.append(bo); fm.append(0); fm.append(bo)
	fs.append(SM[vi]); fs.append(-1); fs.append(-1); fs.append(-1); fs.append(SM[vj]); fs.append(SM[vk2]); fs.append(-1); fs.append(SM[vk2]); fs.append(-1)
	if hasN:
		fn.append(N[vi]); fn.append(nij); fn.append(nki); fn.append(nij); fn.append(N[vj]); fn.append(N[vk2]); fn.append(nij); fn.append(N[vk2]); fn.append(nki)
	if hasU:
		fu.append(UV[vi]); fu.append(uij); fu.append(uki); fu.append(uij); fu.append(UV[vj]); fu.append(UV[vk2]); fu.append(uij); fu.append(UV[vk2]); fu.append(uki)
	fsi.append(si); fsi.append(si); fsi.append(si)
	fcl.append(ci); fcl.append(co); fcl.append(co)
	ftt.append(gt); ftt.append(gt); ftt.append(gt)

## Sutherland–Hodgman: keep the part of polygon P with x·pn ≤ pd; new vertices lie on the plane (mask bit `bit`)
static func _clip(P: Array, PN: Array, PU: Array, PM: Array, PS: Array, pn: Vector3, pd: float, bit: int) -> Array:
	var oP := []; var oN := []; var oU := []; var oM := []; var oS := []
	var hasN := not PN.is_empty(); var hasU := not PU.is_empty()
	var m := P.size()
	for i in m:
		var a: Vector3 = P[i]; var b: Vector3 = P[(i + 1) % m]
		var da := a.dot(pn) - pd; var db := b.dot(pn) - pd
		if da <= 0.0:
			oP.append(a); oM.append(PM[i]); oS.append(PS[i])
			if hasN: oN.append(PN[i])
			if hasU: oU.append(PU[i])
		if (da <= 0.0) != (db <= 0.0):
			var t := da / (da - db)
			oP.append(a.lerp(b, t)); oM.append(((PM[i] as int) & (PM[(i + 1) % m] as int)) | bit); oS.append(-1)
			if hasN: oN.append((PN[i] as Vector3).lerp(PN[(i + 1) % m], t).normalized())
			if hasU: oU.append((PU[i] as Vector2).lerp(PU[(i + 1) % m], t))
	return [oP, oN, oU, oM, oS]

const ISLAND_CUT := 0.00005        ## m: two cut vertices this close are the same point (made from either side of an edge)
const ISLAND_NEAR := 0.006         ## m: two skins this close are one wall (a mug's inside + outside)
const ISLAND_MIN := 0.04           ## of the cell's area: smaller islands join a neighbour they touch…
const SPECK_A := 0.00004           ## m² (0.4 cm²): …and if they touch none, only a speck smaller than this joins its nearest
## every cell → its connected ISLANDS → pieces. Elements = whole source triangles (by global index) + the cut fragments.
## Joined when they share a source vertex (a vertex belongs to exactly ONE cell — its nearest seed — so one owner map
## serves every cell), a cut vertex (same point), or sit on two skins < 6 mm apart (the prop's skin map, cached)
static func _islands(surfs: Array, cas: Array, F: Dictionary, tcell: PackedInt32Array, toff: PackedInt32Array, voff: PackedInt32Array, NT: int, NV: int, opt: Dictionary, th: float) -> Array:
	var fc: PackedInt32Array = F.cell; var ft: PackedInt32Array = F.t; var fsi: PackedInt32Array = F.si
	var FV: Array = F.v; var FS: Array = F.s
	var NF := fc.size()
	var NE := NT + NF
	var par := PackedInt32Array(); par.resize(NE)
	for i in NE: par[i] = i
	var ecell := PackedInt32Array(); ecell.resize(NE)
	var ar := PackedFloat32Array(); ar.resize(NE)
	var ct := PackedVector3Array(); ct.resize(NE)
	var O := PackedInt32Array(); O.resize(NV); O.fill(-1)
	# whole triangles
	for si in surfs.size():
		var I: PackedInt32Array = surfs[si].i; var CT: PackedVector3Array = cas[si][0]; var AR: PackedFloat32Array = cas[si][1]
		var to := toff[si]; var vo := voff[si]
		for tl in range(I.size() / 3):
			var g := to + tl
			var cl := tcell[g]
			ecell[g] = cl
			if cl < 0: continue
			ar[g] = AR[tl]; ct[g] = CT[tl]
			for q in 3:
				var sv := vo + I[tl * 3 + q]
				var o := O[sv]
				if o < 0: O[sv] = g; continue
				if ecell[o] != cl: continue                       # (a keep region's edge: the vertex's other side is another cell)
				var ra := g; while par[ra] != ra: ra = par[ra]
				var rb := o; while par[rb] != rb: rb = par[rb]
				if ra != rb: par[ra] = rb
	# fragments
	var cut := {}
	for f in NF:
		var e := NT + f; var b := f * 3
		ecell[e] = fc[f]
		var a: Vector3 = FV[b]; var e1: Vector3 = FV[b + 1] - a; var e2: Vector3 = FV[b + 2] - a
		ar[e] = e1.cross(e2).length() * 0.5; ct[e] = a + (e1 + e2) / 3.0
		for q in 3:
			var sv: int = FS[b + q]
			var o := -1
			if sv >= 0:
				o = O[sv]
				if o < 0: O[sv] = e; continue
				if ecell[o] != fc[f]: continue
			else:                                                 # a cut vertex: shared with the NEIGHBOUR cell too ⇒ per cell
				var x: Vector3 = FV[b + q]
				if not cut.has(fc[f]): cut[fc[f]] = {}
				var cd: Dictionary = cut[fc[f]]
				var key := _hkey(floori(x.x / ISLAND_CUT), floori(x.y / ISLAND_CUT), floori(x.z / ISLAND_CUT))
				var o2 = cd.get(key)
				if o2 == null: cd[key] = e; continue
				o = o2
			var ra := e; while par[ra] != ra: ra = par[ra]
			var rb := o; while par[rb] != rb: rb = par[rb]
			if ra != rb: par[ra] = rb
	# the near skin: two elements of one cell whose centres share a 6 mm grid cell (a mug's inside + outside skins)
	var grids := []
	for k in 64: grids.append(null)
	for e in NE:
		var cl := ecell[e]
		if cl < 0: continue
		if grids[cl] == null: grids[cl] = {}
		var gd: Dictionary = grids[cl]
		var c: Vector3 = ct[e]
		var kn := _hkey(floori(c.x / ISLAND_NEAR), floori(c.y / ISLAND_NEAR), floori(c.z / ISLAND_NEAR))
		var o3 = gd.get(kn)
		if o3 == null: gd[kn] = e; continue
		var ra := e; while par[ra] != ra: ra = par[ra]
		var rb: int = o3; while par[rb] != rb: rb = par[rb]
		if ra != rb: par[ra] = rb
	# groups per cell
	var gi := PackedInt32Array(); gi.resize(NE); gi.fill(-1)
	var gt := []; var ga := PackedFloat32Array(); var gc := PackedVector3Array(); var gcell := PackedInt32Array()
	for e in NE:
		if ecell[e] < 0: continue
		var r := e; while par[r] != r: r = par[r]
		par[e] = r
		var g := gi[r]
		if g < 0: g = gt.size(); gi[r] = g; gt.append(PackedInt32Array()); ga.append(0.0); gc.append(Vector3.ZERO); gcell.append(ecell[e])
		var lst: PackedInt32Array = gt[g]; lst.append(e); gt[g] = lst
		ga[g] += ar[e]; gc[g] += ct[e] * ar[e]
	# per cell: islands under ISLAND_MIN of the cell's area join their nearest island of the same cell
	var cell_a := {}
	for g in gt.size(): cell_a[gcell[g]] = float(cell_a.get(gcell[g], 0.0)) + ga[g]
	var order := range(gt.size()); order.sort_custom(func(x, y): return ga[x] > ga[y])
	var gbig := PackedInt32Array(); gbig.resize(gt.size()); gbig.fill(-1)   # island → its big piece
	var big := []                                                 # [elements, area, centre·area, cell]
	for g in order:
		var cg := gc[g] / maxf(ga[g], 1e-12)
		var keep_it := ga[g] >= ISLAND_MIN * float(cell_a[gcell[g]])
		var bj := -1; var bd := INF
		if not keep_it:                                           # a small island joins a big one it TOUCHES (an element
			var gd: Dictionary = grids[gcell[g]]                  #   of it in a 6 mm cell next to one of theirs); if it
			for e in gt[g]:                                       #   touches none it is its own (small) shard — unless
				var c: Vector3 = ct[e]                            #   it's a speck
				var kx := floori(c.x / ISLAND_NEAR); var ky := floori(c.y / ISLAND_NEAR); var kz := floori(c.z / ISLAND_NEAR)
				for dx in 3:
					for dy in 3:
						for dz in 3:
							var o = gd.get(_hkey(kx + dx - 1, ky + dy - 1, kz + dz - 1))
							if o == null: continue
							var j := gbig[gi[par[o]]]
							if j < 0: continue
							var d := (big[j][2] / big[j][1] as Vector3).distance_to(cg)
							if d < bd: bd = d; bj = j
			if bj < 0 and ga[g] < SPECK_A:
				for j in big.size():
					if big[j][3] != gcell[g]: continue
					var d := (big[j][2] / big[j][1] as Vector3).distance_to(cg)
					if d < bd: bd = d; bj = j
		if keep_it or bj < 0: gbig[g] = big.size(); big.append([gt[g], ga[g], gc[g], gcell[g], 0]); continue
		gbig[g] = bj
		var lst2: PackedInt32Array = big[bj][0]; lst2.append_array(gt[g]); big[bj][0] = lst2; big[bj][1] += ga[g]; big[bj][2] += gc[g]; big[bj][4] += 1
	var out := []
	for B in big:
		if (B[0] as PackedInt32Array).size() < MESH_MIN_TRIS or float(B[1]) <= 0.0: continue
		var bp := _build_piece(surfs, F, toff, NT, B[0], B[2] / B[1], B[1], th)
		bp.joined = B[4]                                              # (islands merged into it: only those can be two patches)
		out.append(bp)
	return out

static func _hkey(x: int, y: int, z: int) -> int:       # (an int key: cheaper than a Vector3i; ±2^20 cells a side)
	return ((x + 1048576) << 42) | ((y + 1048576) << 21) | (z + 1048576)

## an island (+ its crack faces) → {surfs: [{mat, v, n, uv}], centre, area, pts} with vertices about its centre
static func _build_piece(surfs: Array, F: Dictionary, toff: PackedInt32Array, NT: int, idx: PackedInt32Array, c: Vector3, area: float, th: float) -> Dictionary:
	var bys := {}
	var fsi: PackedInt32Array = F.si
	for e in idx:
		var si := -1
		if e >= NT: si = fsi[e - NT]
		else:
			si = toff.size() - 1
			while toff[si] > e: si -= 1
		if not bys.has(si): bys[si] = PackedInt32Array()
		var l: PackedInt32Array = bys[si]; l.append(e); bys[si] = l
	var FV: Array = F.v; var FN: Array = F.n; var FU: Array = F.u; var FM: Array = F.m
	var built := []; var pts := PackedVector3Array()
	for si in bys:
		var S: Dictionary = surfs[si]
		var V: PackedVector3Array = S.v; var N: PackedVector3Array = S.n; var U: PackedVector2Array = S.uv; var I: PackedInt32Array = S.i
		var hasN := N.size() == V.size(); var hasU := U.size() == V.size()
		var to := toff[si]
		var ov := PackedVector3Array(); var on := PackedVector3Array(); var ouv := PackedVector2Array()
		for e in bys[si]:
			if e < NT:
				var b: int = (e - to) * 3
				for q in 3:
					var vi := I[b + q]
					ov.append(V[vi] - c)
					if hasN: on.append(N[vi])
					if hasU: ouv.append(U[vi])
				continue
			var b2: int = (e - NT) * 3
			for q in 3:
				ov.append(FV[b2 + q] - c)
				if hasN: on.append(FN[b2 + q])
				if hasU: ouv.append(FU[b2 + q])
			# crack faces: an edge whose two ends lie on the same cell plane was made by the cut ⇒ a strip th deep, inward
			for q in 3:
				var e0: int = b2 + q; var e1: int = b2 + (q + 1) % 3
				if (int(FM[e0]) & int(FM[e1])) == 0: continue
				var p0: Vector3 = FV[b2]; var p1: Vector3 = FV[b2 + 1]; var p2: Vector3 = FV[b2 + 2]
				var fn := (p1 - p0).cross(p2 - p0).normalized()
				var n0: Vector3 = FN[e0] if hasN else fn; var n1: Vector3 = FN[e1] if hasN else fn
				var a0: Vector3 = FV[e0] - c; var a1: Vector3 = FV[e1] - c
				var i0 := a0 - n0 * th; var i1 := a1 - n1 * th
				var sn := (a1 - a0).cross(n0).normalized()          # the strip faces out of the shard, along the surface
				if sn.dot((a0 + a1) * 0.5 - ((p0 + p1 + p2) / 3.0 - c)) < 0.0: sn = -sn
				for w in [a0, i0, a1, a1, i0, i1]:
					ov.append(w)
					if hasN: on.append(sn)
				if hasU:
					var u0: Vector2 = FU[e0]; var u1: Vector2 = FU[e1]
					for u in [u0, u0, u1, u1, u0, u1]: ouv.append(u)
		built.append({"mat": S.mat, "si": si, "v": ov, "n": on if on.size() == ov.size() else PackedVector3Array(), "uv": ouv if ouv.size() == ov.size() else PackedVector2Array()})
		var stride: int = maxi(1, ov.size() / 96)
		for j in range(0, ov.size(), stride): pts.append(ov[j])
	return {"surfs": built, "centre": c, "area": area, "pts": pts}

static var _ctr_cache := {}          ## "prop instance id:surface" -> [centroids, areas] (prop-local; props don't change shape)
static func _ctr_key(p: Node, si: int, S: Dictionary) -> String:
	return "%d:%d:%d" % [p.get_instance_id(), si, (S.i as PackedInt32Array).size()]

static func _centroids(p: Node, si: int, S: Dictionary) -> Array:
	var key := _ctr_key(p, si, S)
	if _ctr_cache.has(key): return _ctr_cache[key]
	_cache_ctr(key, _centroids_of(S))
	return _ctr_cache[key]

static func _cache_ctr(key: String, ca: Array) -> void:
	if _ctr_cache.size() > 256: _ctr_cache.clear()
	_ctr_cache[key] = ca

static func _centroids_of(S: Dictionary) -> Array:
	var V: PackedVector3Array = S.v; var I: PackedInt32Array = S.i
	var CT := PackedVector3Array(); var AR := PackedFloat32Array()
	CT.resize(I.size() / 3); AR.resize(I.size() / 3)
	for t in range(0, I.size() - 2, 3):
		var a: Vector3 = V[I[t]]; var b: Vector3 = V[I[t + 1]]; var c: Vector3 = V[I[t + 2]]
		CT[t / 3] = (a + b + c) / 3.0; AR[t / 3] = (b - a).cross(c - a).length() * 0.5
	return [CT, AR]

static var _two_sided := {}          ## a model material -> its CULL_DISABLED copy
static func _piece_mesh(P: Dictionary) -> ArrayMesh:
	var am := ArrayMesh.new()
	for S in P.surfs:
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = S.v
		if (S.n as PackedVector3Array).size() > 0: arr[Mesh.ARRAY_NORMAL] = S.n
		if (S.uv as PackedVector2Array).size() > 0: arr[Mesh.ARRAY_TEX_UV] = S.uv
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mt = S.mat
		if mt is BaseMaterial3D:                               # a shell piece is seen from inside too (one two-sided copy per
			if not _two_sided.has(mt):                         #   material, shared by every piece of every break — it was a copy each)
				if _two_sided.size() > 64: _two_sided.clear()
				var d := (mt as BaseMaterial3D).duplicate(); (d as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED; _two_sided[mt] = d
			mt = _two_sided[mt]
		if mt: am.surface_set_material(am.get_surface_count() - 1, mt)
	return am

static var last_mode := ""          ## (tests) "mesh" | "box" — how the last break was cut
static var last_ms := 0.0           ## (tests) how long cutting it took
## (bugpass2, tests) the same cut on THIS THREAD'S CPU clock (Linux /proc/thread-self/schedstat, ns on-CPU): wall time also
## counts the time the OS ran other processes instead — a loaded box made unit/fracture_unit F8 fail with no slower code
## (the kernel brings that sum up to date at scheduler events: a reading can lag ≤ 1 tick, ~4 ms)
static var measure_cpu := false
static var last_cpu_ms := -1.0

static func _thread_cpu_ns() -> int:
	var f := FileAccess.open("/proc/thread-self/schedstat", FileAccess.READ)
	return int(f.get_line().get_slice(" ", 0)) if f else -1

static func spawn(p: RigidBody3D, at: Vector3, v: Vector3, seed: int, fam: String, look: Material, hl := Vector3.INF) -> Array:
	var pre = spawn_pre(p, at, v, seed, hl)                        # (fracture2-1105) pre-fractured: on THIS frame
	if pre != null: return pre
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var c0 := _thread_cpu_ns() if measure_cpu else -1
	var t0 := Time.get_ticks_usec()
	var mp := mesh_pieces(p, count_for(fam), p.to_local(at), rng)
	if not mp.is_empty():
		last_mode = "mesh"; last_ms = (Time.get_ticks_usec() - t0) / 1000.0
		if c0 > 0: var c1 := _thread_cpu_ns(); last_cpu_ms = (c1 - c0) / 1e6 if c1 > 0 else -1.0
		return _spawn_pieces(p, at, v, rng, mp)
	last_mode = "box"
	var box := _local_box(p)
	var n := count_for(fam)
	var cells := _cells(box, n, rng)
	var total_v := 0.0
	for c in cells: total_v += (c as AABB).get_volume()
	var root: Node = p.get_parent()
	var xf: Transform3D = p.global_transform
	var made: Array = []
	for c in cells:
		var cell: AABB = c
		var pts := PackedVector3Array()
		var ctr := cell.get_center()
		for i in 8:                                              # the 8 corners, shrunk + jittered ⇒ a broken chunk
			var corner := cell.get_endpoint(i)
			var j := Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.25, 0.25), rng.randf_range(-0.25, 0.25)) * cell.size
			pts.append(ctr + (corner - ctr) * 0.92 + j * 0.3 - ctr)
		for i in 2:                                              # + a couple of points poking out of the faces
			pts.append(Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * cell.size * 0.9)
		var hull := ConvexPolygonShape3D.new(); hull.points = pts; hull.margin = 0.001
		var b := RigidBody3D.new(); b.set_script(PICKABLE)
		var cs := CollisionShape3D.new(); cs.shape = hull; b.add_child(cs)
		var mi := MeshInstance3D.new(); mi.mesh = hull.get_debug_mesh(); mi.material_override = look; b.add_child(mi)
		var share: float = cell.get_volume() / maxf(total_v, 1e-9)
		b.mass = maxf(p.mass * share, 0.003)
		b.physics_material_override = p.physics_material_override
		b.collision_layer = Layers.PROPS
		b.collision_mask = Layers.PROP_MASK
		b.continuous_cd = true
		b.set_meta("shard_of", str(p.get("prop_id")))
		b.set_meta("born", Time.get_ticks_msec())
		root.add_child(b)
		b.global_transform = Transform3D(xf.basis.orthonormalized(), xf * ctr)
		var away: Vector3 = (b.global_position - at)
		away = away.normalized() if away.length() > 1e-3 else Vector3.UP
		b.linear_velocity = PhysSafe.vel(v + away * rng.randf_range(0.4, 1.4), "shards.gd:spawn")
		b.angular_velocity = PhysSafe.vel(Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)), "shards.gd:spawn")
		made.append(b)
	# siblings start overlapping-free for 0.3 s (no depenetration "explosions"), then collide normally
	for i in made.size():
		for j in range(i + 1, made.size()): (made[i] as RigidBody3D).add_collision_exception_with(made[j])
	var tree := p.get_tree()
	tree.create_timer(0.3).timeout.connect(func():
		for i in made.size():
			for j in range(i + 1, made.size()):
				if is_instance_valid(made[i]) and is_instance_valid(made[j]): (made[i] as RigidBody3D).remove_collision_exception_with(made[j]))
	for b in made:
		_live.append(b)
		tree.create_timer(LIFE_S).timeout.connect(func(): _retire(b))
	while _live.size() > BUDGET: _retire(_live[0])
	return made

## (10-31, Zeke 10-29 "a full glass thrown + broken = SO MUCH lag") the SAME break with the cut on a WORKER THREAD: the Voronoi
## cut was 15–45 ms on the main thread in the break's frame (perf probe, harness puddlelag.py). The meshes are read and the
## seeds drawn here (same seed ⇒ same burst on every peer, same pieces as spawn()); the pieces appear when the cut is done
## (a frame or two later — the glass vanishes + its smash plays at once). `done` gets the pieces, like spawn() returns them.
static var pending := 0             ## (tests) cuts still running
static func spawn_async(p: RigidBody3D, at: Vector3, v: Vector3, seed: int, fam: String, look: Material, done: Callable, hl := Vector3.INF) -> void:
	var pre = spawn_pre(p, at, v, seed, hl)                        # (fracture2-1105) pre-fractured: on THIS frame, no worker
	if pre != null: done.call(pre); return
	prewarm(p, true)                                               # (not ready yet: this break cuts late; the next one won't)
	var surfs := _model_surfaces(p)
	if surfs.is_empty(): done.call(spawn(p, at, v, seed, fam, look)); return
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var box := _local_box(p)
	var seeds := _seeds(box, count_for(fam), p.to_local(at), rng)
	var opt := cut_opts(p, surfs, box, p.to_local(at))
	var keys := []; var cas := []
	for si in surfs.size():
		keys.append(_ctr_key(p, si, surfs[si])); cas.append(_ctr_cache.get(keys[si]))
	var job := {"out": [], "us": 0}
	var task := WorkerThreadPool.add_task(func():
		var t0 := Time.get_ticks_usec(); job.out = _cut(surfs, cas, seeds, opt); job.us = Time.get_ticks_usec() - t0)
	var xf: Transform3D = p.global_transform
	var tree := p.get_tree()
	pending += 1
	var h := {}
	h.f = func():
		if not WorkerThreadPool.is_task_completed(task): return
		WorkerThreadPool.wait_for_task_completion(task)
		tree.process_frame.disconnect(h.f)
		pending -= 1
		for si in keys.size(): if not _ctr_cache.has(keys[si]): _cache_ctr(keys[si], cas[si])
		last_mode = "mesh"; last_ms = job.us / 1000.0
		if not is_instance_valid(p): done.call([]); return
		if (job.out as Array).is_empty(): done.call(spawn(p, at, v, seed, fam, look)); return   # (too few triangles: spawn() falls back to box cells)
		var tb := Time.get_ticks_usec()
		var made := _spawn_pieces(p, at, v, rng, job.out, xf)
		_PP.add("shards.bodies", Time.get_ticks_usec() - tb)
		done.call(made)
	tree.process_frame.connect(h.f)

static func _spawn_pieces(p: RigidBody3D, at: Vector3, v: Vector3, rng: RandomNumberGenerator, mp: Array, xf_at := Transform3D()) -> Array:
	var total_a := 0.0
	for P in mp: total_a += float(P.area)
	var root: Node = p.get_parent()
	var xf: Transform3D = p.global_transform if xf_at == Transform3D() else xf_at
	var made: Array = []
	for P in mp:
		var hull := ConvexPolygonShape3D.new(); hull.points = P.pts; hull.margin = 0.001
		var b := RigidBody3D.new(); b.set_script(PICKABLE)
		var cs := CollisionShape3D.new(); cs.shape = hull; b.add_child(cs)
		var mi := MeshInstance3D.new(); mi.mesh = _piece_mesh(P); b.add_child(mi)
		b.mass = maxf(p.mass * float(P.area) / maxf(total_a, 1e-9), 0.003)
		b.physics_material_override = p.physics_material_override
		b.collision_layer = Layers.PROPS
		b.collision_mask = Layers.PROP_MASK
		b.continuous_cd = true
		b.set_meta("shard_of", str(p.get("prop_id")))
		b.set_meta("born", Time.get_ticks_msec())
		b.set_meta("shard_area", float(P.area))
		root.add_child(b)
		b.global_transform = Transform3D(xf.basis.orthonormalized(), xf * (P.centre as Vector3))
		var away: Vector3 = (b.global_position - at)
		away = away.normalized() if away.length() > 1e-3 else Vector3.UP
		b.linear_velocity = PhysSafe.vel(v + away * rng.randf_range(0.4, 1.4), "shards.gd:_spawn_pieces")
		b.angular_velocity = PhysSafe.vel(Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)), "shards.gd:_spawn_pieces")
		made.append(b)
	return _settle_and_budget(p, made)

static func _settle_and_budget(p: Node, made: Array) -> Array:
	for i in made.size():
		for j in range(i + 1, made.size()): (made[i] as RigidBody3D).add_collision_exception_with(made[j])
	var tree := p.get_tree()
	tree.create_timer(0.3).timeout.connect(func():
		for i in made.size():
			for j in range(i + 1, made.size()):
				if is_instance_valid(made[i]) and is_instance_valid(made[j]): (made[i] as RigidBody3D).remove_collision_exception_with(made[j]))
	for b in made:
		_live.append(b)
		tree.create_timer(LIFE_S).timeout.connect(func(): _retire(b))
	while _live.size() > BUDGET: _retire(_live[0])
	return made

static func _retire(b) -> void:
	_live.erase(b)
	if not is_instance_valid(b): return
	if b.has_method("is_picked_up") and b.is_picked_up():           # held: it stays until let go
		b.dropped.connect(func(_x): if is_instance_valid(b): b.queue_free(), CONNECT_ONE_SHOT); return
	b.queue_free()

# ──────────────────────────────────────────────────────────────── PRE-FRACTURE (fracture2-1105)
## Zeke 11-05: "research how fast said materials actually break then get it as close to real life as possible". A crack
## runs through soda-lime glass at ~1,500 m/s (ceramics: hundreds to a few thousand m/s) — a 30 cm bottle is in pieces in
## < 1 ms, so in real life the shards exist ON THE FRAME OF THE HIT. The shape-true cut above takes 31–36 ms (mug, glass,
## plate) to ~85 ms (bottle) on a worker, so the pieces appeared 3–8 frames after the prop vanished. Shipped engines
## PRE-FRACTURE (Unreal Chaos Geometry Collections: the cut is baked, a field at the hit only releases the pieces). Here:
##  · each breakable MODEL (signature: its surfaces + fracture hints, shared by every prop drawn with it) gets K shard SETS,
##    each the full shape-true cut (_cut: clipped cracks, islands, crack faces, keep/skip hints) for an impact at one ANCHOR
##    point on its outer surface — computed on a worker at idle, one set at a time (prewarm); their meshes + convex hulls
##    are built on the main thread in PRE_SLICE_US slices, never in a break's frame
##  · a lathe-symmetric model (glass, bottle, plate, flask) needs anchors only along its PROFILE (height × radius): the set
##    is ROTATED about its axis to the hit's azimuth, so the pattern is centred on the hit wherever it lands
##  · at the break: the anchor nearest the hit (same keep regions — a neck hit uses a set where the neck shatters), one of
##    the two nearest picked by the server's seed ⇒ every client picks the SAME set (the hit point travels in the break
##    RPC in the prop's own frame); bodies + shared mesh/hull resources only (spawn_pre)
##  · glass gets a RADIAL + CONCENTRIC seed pattern round the impact (a star of wedges, rings crowding toward the hit —
##    NIST glass-fracture primer; Vandenberghe et al., PRL 110 174302); ceramic keeps the clustered random pattern (fewer,
##    bigger, irregular pieces)
## Not ready yet (a break in the first seconds of a boot): the old worker cut, a few frames late, and that model is
## moved to the front of the queue.
const PRE_K_SYM := 10               ## sets for a lathe-symmetric model (anchors along the profile; rotated to the hit)
const PRE_K := 24                   ## sets for any other model (anchors over the outer surface; 16 left 45° gaps round a mug)
const PRE_SLICE_US := 1500          ## main-thread µs per frame for turning finished sets into meshes + hulls
static var _pre := {}               ## signature -> record (see _pre_record)
static var _pre_sig := {}           ## prop instance id -> signature
static var _pre_q: Array = []       ## signatures waiting for the worker (front = next)
static var _pre_task := -1          ## the running worker task
static var _pre_job = null          ## {rec, k, out}
static var _pre_pump_on := false
static var _pre_tree: SceneTree = null
static var last_main_us := 0        ## (tests) main-thread µs of the last spawn_pre (thread CPU when measure_cpu)
static var last_main_wall_us := 0   ## (tests) the same on the wall clock (the thread-CPU clock moves in ~4 ms scheduler ticks)
static var last_pre := {}           ## (tests) {k, ang, sym} of the last pre-fractured break
static var pre_worker_us := 0       ## (tests/report) worker µs spent building sets
static var pre_main_us := 0         ## (tests/report) main-thread µs spent building meshes + hulls for sets
static var pre_pump_max_us := 0     ## (tests) the longest single frame of the idle builder
static var pre_gate_us := 0         ## (report) worker µs spent judging sets (spikes, split pieces)
static var pre_tries := 0           ## (report) cuts made, re-rolls included
static var pre_piece_max_us := 0    ## (tests) the longest single piece build (mesh + hull)
static var pre_pump_log = null      ## (tests) an Array ⇒ every builder frame's µs is appended
static var _pre_piece_est := 300

## the model's identity for sharing sets: every surface's sizes + vertex sum + material name, and the fracture hints
static func _signature(p: Node3D, surfs: Array) -> String:
	# (no float sums: a rounding bit apart on two machines would seed different sets — the model + its fit + counts)
	var parts := PackedStringArray([str(p.get("model_path")), str(p.get("vis_model")), str(p.get("vis_fit")), str(p.get("size")), str(p.get("vis_xform")), str(p.get("shape_kind"))])
	for S in surfs:
		var V: PackedVector3Array = S.v
		var m = S.mat
		parts.append("%d/%d/%s" % [V.size(), (S.i as PackedInt32Array).size(), str(m.resource_name) if m != null else "-"])
	parts.append(str(p.get_meta("frac_keep", []))); parts.append(str(p.get_meta("frac_skip", []))); parts.append(str(p.get_meta("frac_th", -1.0)))
	parts.append(str(p.get("material_name"))); parts.append(_fam_of(p))
	return "|".join(parts)

static func _fam_of(p) -> String:
	if p != null and p.has_method("family"): return str(p.family())
	return str(p.get("material_name")) if p != null else ""

## is it ready? (tests, Breaks)
static func pre_ready(p: Node3D) -> bool:
	var sg = _pre_sig.get(p.get_instance_id())
	return sg != null and _pre.has(sg) and int(_pre[sg].ready) >= int(_pre[sg].K)

## queue p's model for pre-fracture (idempotent; `urgent` = to the front). Main thread; reads the surfaces once per prop.
static func prewarm(p: RigidBody3D, urgent := false) -> void:
	if p == null or not is_instance_valid(p) or not p.is_inside_tree(): return
	var key := p.get_instance_id()
	var sg = _pre_sig.get(key)
	if sg == null:
		var tr := Time.get_ticks_usec()
		var surfs := _model_surfaces(p)
		_PP.add("shards.pre_read", Time.get_ticks_usec() - tr)
		if surfs.is_empty():
			_surf_cache.erase(key)                                   # (model not there yet: read again next time)
			return
		sg = _signature(p, surfs)
		_pre_sig[key] = sg
		_draw_q.append(p)                                          # its shard look gets drawn once at idle (pipelines)
		if not _pre.has(sg): _pre[sg] = _pre_record(p, surfs, sg); _pre[sg].mats = _prop_mats(p)
	var rec: Dictionary = _pre[sg]
	if not rec.queued and int(rec.ready) < int(rec.K):
		rec.queued = true
		if urgent: _pre_q.push_front(sg)
		else: _pre_q.append(sg)
	elif urgent and _pre_q.has(sg): _pre_q.erase(sg); _pre_q.push_front(sg)
	_pre_tree = p.get_tree()
	if not _pre_pump_on and _pre_tree != null:
		_pre_pump_on = true; _pre_tree.process_frame.connect(_pre_pump)

static func _pre_record(p: RigidBody3D, surfs: Array, sg: String) -> Dictionary:
	var box := _local_box(p)
	var fam := _fam_of(p)
	var keep_rel: Array = p.get_meta("frac_keep", [])
	var keep := []
	for r in keep_rel: keep.append([box.position.y + float(r[0]) * box.size.y, box.position.y + float(r[1]) * box.size.y])
	var o := cut_opts(p, surfs, box, Vector3(INF, INF, INF))       # (skip + th; keep comes per anchor)
	return {"sig": sg, "surfs": surfs, "box": box, "fam": fam, "n": count_for(fam), "keep": keep, "skip": o.skip, "th": o.th,
		"glass": fam == "glass", "cas": [], "sym": false, "axis": box.get_center(), "anchors": PackedVector3Array(), "K": PRE_K, "sets": [], "ready": 0,
		"queued": false, "next": 0, "build": [], "verts": 0}

## which keep ranges a point sits in, as a key: the hit's and the anchor's must match ("01": in the 2nd range only)
static func _keep_key(keep: Array, y: float) -> String:
	var k := ""
	for r in keep: k += "1" if (y >= float(r[0]) - 0.01 and y <= float(r[1]) + 0.01) else "0"
	return k

## the main-thread pump: start the next worker set, collect a finished one, build meshes + hulls in a slice
static func _pre_pump() -> void:
	var t0 := Time.get_ticks_usec()
	if _pre_task >= 0 and WorkerThreadPool.is_task_completed(_pre_task):
		WorkerThreadPool.wait_for_task_completion(_pre_task); _pre_task = -1
		var job: Dictionary = _pre_job; _pre_job = null
		var rec: Dictionary = job.rec
		pre_worker_us += int(job.us)
		if job.k < 0:                                              # the record's setup: centroids, symmetry, anchors
			rec.cas = job.cas; rec.sym = job.sym; rec.axis = job.axis; rec.anchors = job.anchors; rec.K = job.anchors.size()
			rec.sets.resize(rec.K); rec.next = 0
		else:
			rec.build.append([job.k, job.out, 0, [], null])
	if _pre_task < 0:
		while not _pre_q.is_empty():
			var rec2: Dictionary = _pre[_pre_q[0]]
			if rec2.cas.is_empty() and rec2.next == 0:
				_pre_job = {"rec": rec2, "k": -1, "us": 0}; rec2.next = -1
				var jb: Dictionary = _pre_job
				_pre_task = WorkerThreadPool.add_task(func(): _pre_setup_job(jb), false, "prefracture setup")
				break
			if rec2.next < 0: break                                  # (setup still running elsewhere — can't be, one task at a time)
			if rec2.next >= int(rec2.K):
				rec2.queued = false; _pre_q.pop_front(); continue
			var k: int = rec2.next; rec2.next += 1
			_pre_job = {"rec": rec2, "k": k, "us": 0, "out": []}
			var jb2: Dictionary = _pre_job
			_pre_task = WorkerThreadPool.add_task(func(): _pre_cut_job(jb2), false, "prefracture set")
			break
	# meshes + hulls for finished sets, inside the slice
	for sg in _pre:
		var rec3: Dictionary = _pre[sg]
		while not rec3.build.is_empty() and Time.get_ticks_usec() - t0 + _pre_piece_est < PRE_SLICE_US:
			var b: Array = rec3.build[0]
			var pieces: Array = b[1]
			if b[2] < pieces.size():
				var tb := Time.get_ticks_usec()
				if b[4] == null:                                   # step 1: the mesh (or the same piece another set already has)
					var B = _pre_mesh(pieces[b[2]], rec3)
					if B.has("hull"): (b[3] as Array).append(B); b[2] += 1
					else: b[4] = B; _pre_mesh_step(B, pieces[b[2]], rec3)
				elif int(b[4].ns) < (pieces[b[2]].surfs as Array).size():   # …a surface a step
					_pre_mesh_step(b[4], pieces[b[2]], rec3)
				else:                                              # step 2 (next frame if need be): its hull
					(b[3] as Array).append(_pre_hull(b[4], pieces[b[2]], rec3)); b[4] = null; b[2] += 1
				var dt := Time.get_ticks_usec() - tb
				pre_main_us += dt; pre_piece_max_us = maxi(pre_piece_max_us, dt)
				_pre_piece_est = mini(int(_pre_piece_est * 0.8 + dt * 0.2), 600)   # (a running estimate: don't start one that won't fit)
				continue
			var tot := 0.0
			for P in b[3]: tot += float(P.area)
			rec3.sets[b[0]] = {"pieces": b[3], "area": tot}
			rec3.ready += 1
			rec3.build.pop_front()
			pre_budget(rec3)                                       # (7A perf) the cache stays under its vertex budget
	_pre_draw_step()
	pre_pump_max_us = maxi(pre_pump_max_us, Time.get_ticks_usec() - t0)
	if pre_pump_log != null: (pre_pump_log as Array).append(Time.get_ticks_usec() - t0)
	_PP.add("shards.pre_pump", Time.get_ticks_usec() - t0)
	if _pre_task < 0 and _pre_q.is_empty() and _draw_q.is_empty() and _draw_node == null:
		var busy := false
		for sg2 in _pre: if not (_pre[sg2].build as Array).is_empty(): busy = true; break
		if not busy and _pre_pump_on and _pre_tree != null:
			_pre_pump_on = false; _pre_tree.process_frame.disconnect(_pre_pump)

## PIPELINE PREWARM (fracture2-1105): the first break of a prop used to compile its shard pipelines IN the break (the
## stress bot: +22 stalling compiles over 11 breaks — on main too). Once a prop's model has a set, one piece of each of its
## surfaces is drawn with the prop's own two-sided materials for DRAW_S, 1 cm big, 0.6 m in front of the camera (as fire_fx
## prewarms its fire looks) — then it goes
const DRAW_S := 0.5
static var _draw_q: Array = []
static var _touch_vp: SubViewport = null
static func _touch_root() -> Node:
	if _touch_vp != null and is_instance_valid(_touch_vp): return _touch_vp
	if _pre_tree == null or _pre_tree.root == null: return null
	_touch_vp = SubViewport.new(); _touch_vp.name = "ShardHullWorld"; _touch_vp.own_world_3d = true
	_touch_vp.size = Vector2i(2, 2); _touch_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_pre_tree.root.add_child(_touch_vp)
	return _touch_vp
static var _draw_node: Node3D = null
static var _draw_t := 0
static var draws_done := 0          ## (tests) props whose shard look was drawn
static var _draw_off := OS.get_environment("IRIS_SHARD_DRAW") == "0"   ## (A/B) skip the look prewarm
static func _pre_draw_step() -> void:
	if _draw_node != null:
		if not is_instance_valid(_draw_node): _draw_node = null; LoadGate.draw_end(); return
		var cam := _draw_node.get_viewport().get_camera_3d() if _draw_node.is_inside_tree() else null
		if cam: _draw_node.global_transform = FxWarm.warm_xform(cam, FxWarm.TINY); _draw_node.visible = true    # (prewarmfix-1125) ~1 px (was 5 %: a 1.5 cm shard set in view)
		if Time.get_ticks_msec() - _draw_t > int(DRAW_S * 1000.0): _draw_node.queue_free(); _draw_node = null; draws_done += 1; LoadGate.draw_end()
		return
	while not _draw_q.is_empty():
		var p = _draw_q[0]
		if not is_instance_valid(p) or not p.is_inside_tree(): _draw_q.pop_front(); continue
		var sg = _pre_sig.get(p.get_instance_id())
		if sg == null or not _pre.has(sg): _draw_q.pop_front(); continue
		var rec: Dictionary = _pre[sg]
		var S0 = null
		for S in rec.sets: if S != null: S0 = S; break
		if S0 == null: return                                     # (no set yet: wait)
		if DisplayServer.get_name() == "headless" or _draw_off: _draw_q.pop_front(); draws_done += 1; continue
		if not LoadGate.draws_allowed(): return                   # (bootlock-1106) never beside a threaded mesh load: wait
		_draw_q.pop_front()
		var mats := _prop_mats(p)
		var nd := Node3D.new(); nd.top_level = true; nd.name = "ShardPrewarm"
		var seen := {}
		for B in S0.pieces:
			var sis: PackedInt32Array = B.si
			var fresh := false
			for x in sis: if not seen.has(x): fresh = true
			if not fresh: continue
			var mi := MeshInstance3D.new(); mi.mesh = B.mesh; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for i in sis.size():
				seen[sis[i]] = true
				if sis[i] < mats.size() and mats[sis[i]] != null: mi.set_surface_override_material(i, mats[sis[i]])
			nd.add_child(mi)
		# (prewarmfix-1125) placed + layered BEFORE it enters the tree: never a frame at the world origin, never in a mirror
		var cam0: Camera3D = p.get_viewport().get_camera_3d()
		if cam0: nd.transform = FxWarm.warm_xform(cam0, FxWarm.TINY)
		else: nd.visible = false
		FxWarm.pin(nd, FxWarm.warm_layer(cam0))
		p.get_tree().root.add_child(nd)
		_draw_node = nd; _draw_t = Time.get_ticks_msec(); LoadGate.draw_begin()
		return

## a finished piece → shared resources: the mesh (no materials: each prop draws it with ITS material, e.g. a tinted mug)
## and the convex hull. A piece every set shares (a bottle's whole NECK + cork, its base ring: kept regions don't depend
## on the seeds) is built once and reused — it was most of the cache's vertices
static func _pre_piece(P: Dictionary, rec: Dictionary) -> Dictionary:
	var B := _pre_mesh(P, rec)
	if B.has("hull"): return B
	while int(B.ns) < (P.surfs as Array).size(): _pre_mesh_step(B, P, rec)
	return _pre_hull(B, P, rec)

static func _piece_key(P: Dictionary) -> String:
	var nv := 0
	for S in P.surfs: nv += (S.v as PackedVector3Array).size()
	return "%s|%.8f|%d" % [str((P.centre as Vector3).snappedf(1e-6)), float(P.area), nv]

static func _pre_mesh(P: Dictionary, rec: Dictionary) -> Dictionary:
	if not rec.has("same"): rec.same = {}
	var key := _piece_key(P)
	if rec.same.has(key): return rec.same[key]
	return {"mesh": ArrayMesh.new(), "si": PackedInt32Array(), "centre": P.centre, "area": P.area, "key": key, "ns": 0}

## one more surface of a piece's mesh (a bottle neck + cork is 12 k vertices in 3 surfaces: one a step keeps a slice small)
static func _pre_mesh_step(B: Dictionary, P: Dictionary, rec: Dictionary) -> void:
	var S: Dictionary = P.surfs[int(B.ns)]
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = S.v
	if (S.n as PackedVector3Array).size() > 0: arr[Mesh.ARRAY_NORMAL] = S.n
	if (S.uv as PackedVector2Array).size() > 0: arr[Mesh.ARRAY_TEX_UV] = S.uv
	(B.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	# the surface carries the model's own (two-sided) material: a surface WITHOUT one had the renderer precompile default-
	# material pipelines for every shard surface — a backlog that made later new meshes (30 fresh crates) compile
	# stalling at their first draw (fire_stress: +4, none with the cache off). Props draw it with their own as an override
	var mt = rec.mats[int(S.si)] if rec.has("mats") and int(S.si) < (rec.mats as Array).size() else null
	if mt != null: (B.mesh as ArrayMesh).surface_set_material((B.mesh as ArrayMesh).get_surface_count() - 1, mt)
	var sis: PackedInt32Array = B.si; sis.append(int(S.si)); B.si = sis
	rec.verts += (S.v as PackedVector3Array).size()
	B.ns = int(B.ns) + 1

const HULL_PTS := 64                ## a shard's collider: ≤ this many of its points (its shape, not its tessellation)
static func _pre_hull(B: Dictionary, P: Dictionary, rec: Dictionary) -> Dictionary:
	var pts: PackedVector3Array = P.pts
	if pts.size() > HULL_PTS:
		var q := PackedVector3Array(); var st: float = float(pts.size()) / HULL_PTS
		for i in HULL_PTS: q.append(pts[int(i * st)])
		pts = q
	var hull := ConvexPolygonShape3D.new(); hull.points = pts; hull.margin = 0.001
	# Jolt builds a convex hull the first time a body uses it (~0.25 ms a piece — 3–5 ms for a whole set, in the BREAK's
	# frame, measured). Use it once at idle on a body that touches nothing, in a WORLD OF ITS OWN (a disabled SubViewport):
	# added to the game's own tree it made fresh meshes elsewhere compile stalling (fire_stress's 30 new crates: +4, none
	# without it); a bare server body never got the hull built
	var tr := _touch_root()
	if tr != null:
		var sb := StaticBody3D.new(); sb.collision_layer = 0; sb.collision_mask = 0
		var cs := CollisionShape3D.new(); cs.shape = hull; sb.add_child(cs)
		tr.add_child(sb); tr.remove_child(sb); sb.free()
	B.hull = hull
	rec.same[B.key] = B
	return B

## worker: per-surface centroids, the symmetry test, the anchors
static func _pre_setup_job(job: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	var rec: Dictionary = job.rec
	var surfs: Array = rec.surfs
	var cas := []
	for S in surfs: cas.append(_centroids_of(S))
	# the turning AXIS: the centre of the model's own vertices' box (the prop box is clipped to its collision shape, which
	# can sit mm off the axis — a hollow cylinder's compound — and then no glass read as a lathe)
	var vb := AABB(); var first := true
	for si in surfs.size():
		if rec.skip.has(si): continue
		for x in (surfs[si].v as PackedVector3Array):
			if first: vb = AABB(x, Vector3.ZERO); first = false
			else: vb = vb.expand(x)
	var c: Vector3 = (rec.box as AABB).get_center()
	if not first: c = Vector3(vb.get_center().x, c.y, vb.get_center().z)
	var sym := _is_lathe(surfs, rec.skip, c)
	job.cas = cas; job.sym = sym; job.axis = c
	job.anchors = _anchors(surfs, cas, rec.skip, c, sym, PRE_K_SYM if sym else PRE_K)
	job.us = Time.get_ticks_usec() - t0

## worker: the k-th set = the shape-true cut for an impact at anchor k (its own fixed seed: the same on every machine)
static func _pre_cut_job(job: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	var rec: Dictionary = job.rec
	var k: int = job.k
	var at: Vector3 = rec.anchors[k]
	var rng := RandomNumberGenerator.new(); rng.seed = hash(rec.sig) ^ (k * 7919 + 17)
	var seeds := _seeds_radial(rec.box, rec.n, at, rng, rec.sym, rec.axis) if rec.glass else _seeds(rec.box, rec.n, at, rng)
	var keep := []
	for r in rec.keep:
		if at.y < float(r[0]) - 0.01 or at.y > float(r[1]) + 0.01: keep.append(r)
	# a baked set can be CHOSEN (engines art-direct their pre-fractures): a set with a spiky piece (longest side > SLIM_MAX ×
	# the next) is cut again with fresh seeds — up to PRE_TRIES, the least spiky kept
	var best: Array = []; var best_sl := INF
	for attempt in PRE_TRIES:
		if attempt > 0: seeds = _seeds_radial(rec.box, rec.n, at, rng, rec.sym, rec.axis) if rec.glass else _seeds(rec.box, rec.n, at, rng)
		var cas: Array = (rec.cas as Array).duplicate()
		var out := _cut(rec.surfs, cas, seeds, {"keep": keep, "skip": rec.skip, "th": rec.th})
		var tg := Time.get_ticks_usec()
		var sl := _worst_slim(out) + 10.0 * _split_pieces(out)        # (a piece in two patches is worse than any spike)
		pre_gate_us += Time.get_ticks_usec() - tg; pre_tries += 1
		if sl < best_sl: best_sl = sl; best = out
		if sl <= SLIM_MAX: break
	job.out = best
	job.us = Time.get_ticks_usec() - t0

const PRE_TRIES := 4
const SLIM_MAX := 2.6
## the spikiest piece of a cut: longest ÷ next side of its box
static func _worst_slim(pieces: Array) -> float:
	var w := 0.0
	for P in pieces:
		var bb := AABB(); var first := true
		for S in P.surfs:
			for x in (S.v as PackedVector3Array):
				if first: bb = AABB(x, Vector3.ZERO); first = false
				else: bb = bb.expand(x)
		var e := [bb.size.x, bb.size.y, bb.size.z]; e.sort()
		w = maxf(w, float(e[2]) / maxf(float(e[1]), 1e-4))
	return w

## how many pieces of a cut are really TWO patches (a mug's front + back wall in one shard): its vertices in 6 mm cells,
## joined along triangles and between neighbouring cells; a second component of ≥ 5 % of the cells counts (= the test's
## fracture_unit F12 check, so a baked set that would fail it is cut again)
static func _split_pieces(pieces: Array) -> int:
	var bad := 0
	for P in pieces:
		if int(P.get("joined", 1)) == 0: continue                 # one connected island ⇒ one patch (the island's own joins are tighter)
		var idx := {}; var par := PackedInt32Array()
		var tri_ids := []
		for S in P.surfs:
			var V: PackedVector3Array = S.v
			var ids := PackedInt32Array(); ids.resize(V.size())
			for i in V.size():
				var k := _hkey(floori(V[i].x / 0.006), floori(V[i].y / 0.006), floori(V[i].z / 0.006))
				var j = idx.get(k)
				if j == null: j = par.size(); idx[k] = j; par.append(j)
				ids[i] = j
			tri_ids.append(ids)
		for ids in tri_ids:
			for t in range(0, (ids as PackedInt32Array).size() - 2, 3):
				for q in [1, 2]:
					var a := int(ids[t]); while par[a] != a: a = par[a]
					var b := int(ids[t + q]); while par[b] != b: b = par[b]
					if a != b: par[a] = b
		# triangles first; only if that leaves 2+ big components, join neighbouring cells — walking just the cells outside the
		# biggest one (the fast path: most shards are one triangle-connected patch)
		var comps := _big_comps(idx, par)
		if comps > 1:
			var sz0 := {}; var top := -1; var topn := 0
			for k in idx:
				var r0 := int(idx[k]); while par[r0] != r0: r0 = par[r0]
				sz0[r0] = int(sz0.get(r0, 0)) + 1
				if int(sz0[r0]) > topn: topn = int(sz0[r0]); top = r0
			for k in idx:
				var a0 := int(idx[k]); while par[a0] != a0: a0 = par[a0]
				if a0 == top: continue
				var kx: int = (k >> 42) - 1048576; var ky: int = ((k >> 21) & 0x1FFFFF) - 1048576; var kz: int = (k & 0x1FFFFF) - 1048576
				for dx in 3:
					for dy in 3:
						for dz in 3:
							var nb = idx.get(_hkey(kx + dx - 1, ky + dy - 1, kz + dz - 1))
							if nb == null: continue
							var a := int(idx[k]); while par[a] != a: a = par[a]
							var b := int(nb); while par[b] != b: b = par[b]
							if a != b: par[a] = b
			comps = _big_comps(idx, par)
		if comps > 1: bad += 1
	return bad

static func _big_comps(idx: Dictionary, par: PackedInt32Array) -> int:
	var sz := {}
	for k in idx:
		var r := int(idx[k]); while par[r] != r: r = par[r]
		sz[r] = int(sz.get(r, 0)) + 1
	var comps := 0
	for r in sz: if int(sz[r]) * 20 >= idx.size(): comps += 1
	return comps

## a lathe (turned) shape about the prop's vertical axis? Every 45° sector of it holds the same (height, radius) profile
## (2 mm bins; ≥ 85 % of the union in every sector). A mug's handle, a label stuck on one side ⇒ no.
static func _is_lathe(surfs: Array, skip: Dictionary, c: Vector3) -> bool:
	var sec := []
	for s in 8: sec.append({})
	var uni := {}
	for si in surfs.size():
		if skip.has(si): continue
		var V: PackedVector3Array = surfs[si].v
		for x in V:
			var dx := x.x - c.x; var dz := x.z - c.z
			var r := sqrt(dx * dx + dz * dz)
			if r < 0.004: continue
			var s := int(floor((atan2(dz, dx) + PI) / TAU * 8.0)) % 8
			var key := Vector2i(floori(x.y / 0.002), floori(r / 0.002))
			sec[s][key] = true; uni[key] = true
	if uni.size() < 8: return false
	for s in 8:
		var d: Dictionary = sec[s]
		var hit := 0
		for key in uni:
			var kk: Vector2i = key
			var found := false
			for dy in [-1, 0, 1]:
				for dr in [-1, 0, 1]:
					if d.has(kk + Vector2i(dy, dr)): found = true; break
				if found: break
			if found: hit += 1
		if hit < 0.85 * uni.size(): return false
	return true

## K impact anchors spread over the OUTER surface (farthest-point sampling of outward-facing triangle centres; a lathe:
## over its profile, all at azimuth 0 = +X from the axis)
static func _anchors(surfs: Array, cas: Array, skip: Dictionary, c: Vector3, sym: bool, K: int) -> PackedVector3Array:
	var cand := PackedVector3Array(); var cand_all := PackedVector3Array()
	var total := 0
	for si in surfs.size():
		if not skip.has(si): total += (surfs[si].i as PackedInt32Array).size() / 3
	var step: int = maxi(1, total / 3000)
	var j := 0
	for si in surfs.size():
		if skip.has(si): continue
		var S: Dictionary = surfs[si]; var V: PackedVector3Array = S.v; var I: PackedInt32Array = S.i
		var CT: PackedVector3Array = cas[si][0]
		for t in CT.size():
			j += 1
			if j % step != 0: continue
			var x: Vector3 = CT[t]
			var fn := (V[I[t * 3 + 1]] - V[I[t * 3]]).cross(V[I[t * 3 + 2]] - V[I[t * 3]])
			var q := x
			if sym: q = Vector3(c.x + Vector2(x.x - c.x, x.z - c.z).length(), x.y, c.z)
			cand_all.append(q)
			var out_dir := (x - c)
			if sym: out_dir.y = 0.0
			if fn.dot(out_dir) > 0.0: cand.append(q)                  # facing out (the side a hit lands on)
	if cand.size() < K: cand = cand_all
	var out := PackedVector3Array()
	if cand.is_empty(): return out
	var dmin := PackedFloat32Array(); dmin.resize(cand.size()); dmin.fill(INF)
	var first := 0                                                     # start: the outermost candidate at mid-height
	var bs := -INF
	for i in cand.size():
		var sc := Vector2(cand[i].x - c.x, cand[i].z - c.z).length() - absf(cand[i].y - c.y) * 0.5
		if sc > bs: bs = sc; first = i
	var cur := first
	for k in mini(K, cand.size()):
		out.append(cand[cur])
		var far := -1.0; var nxt := 0
		for i in cand.size():
			dmin[i] = minf(dmin[i], cand[i].distance_squared_to(cand[cur]))
			if dmin[i] > far: far = dmin[i]; nxt = i
		cur = nxt
	return out

## glass: a RADIAL + CONCENTRIC pattern round the impact — one seed AT the hit (the crushed centre), a star of 5 round
## it, a second ring of 4 between them (the concentric crack), the rest far out (the big far-side pieces). Jittered.
static func _seeds_radial(box: AABB, n: int, at: Vector3, rng: RandomNumberGenerator, sym: bool, axis: Vector3) -> PackedVector3Array:
	var c := Vector3(axis.x, box.get_center().y, axis.z)
	var hit := at.clamp(box.position, box.end)
	var nrm := hit - c
	if sym: nrm.y = 0.0
	if nrm.length() < 1e-4: nrm = Vector3.RIGHT
	nrm = nrm.normalized()
	var t1 := nrm.cross(Vector3.UP)
	if t1.length() < 0.1: t1 = nrm.cross(Vector3.RIGHT)
	t1 = t1.normalized(); var t2 := nrm.cross(t1).normalized()
	var s := pow(maxf(box.size.x * box.size.y * box.size.z, 1e-7), 1.0 / 3.0)
	var r1 := 0.2 * s; var r2 := 0.5 * s
	var n1 := mini(5, n - 1); var n2 := mini(4, n - 1 - n1); var nf := n - 1 - n1 - n2
	var seeds := PackedVector3Array()
	seeds.append(hit)
	var a0 := rng.randf() * TAU
	for i in n1:
		var a := a0 + TAU * (i + rng.randf_range(-0.15, 0.15)) / n1
		seeds.append((hit + (t1 * cos(a) + t2 * sin(a)) * r1 * rng.randf_range(0.8, 1.2)).clamp(box.position, box.end))
	for i in n2:
		var a := a0 + TAU * (i + 0.5 + rng.randf_range(-0.15, 0.15)) / n2
		seeds.append((hit + (t1 * cos(a) + t2 * sin(a)) * r2 * rng.randf_range(0.85, 1.15)).clamp(box.position, box.end))
	for i in nf:
		seeds.append(box.position + Vector3(rng.randf(), rng.randf(), rng.randf()) * box.size)
	return seeds

## THE HIT FRAME: pick a ready set for this hit and spawn it (bodies only; mesh + hull resources are shared). null ⇒ no
## ready set (caller cuts the old way). `hl` = the hit in the prop's frame (sent in the break RPC; INF ⇒ from `at`).
static func spawn_pre(p: RigidBody3D, at: Vector3, v: Vector3, seed: int, hl := Vector3.INF) -> Variant:
	var c0 := _thread_cpu_ns() if measure_cpu else -1
	var t0 := Time.get_ticks_usec()
	var sg = _pre_sig.get(p.get_instance_id())
	if sg == null or not _pre.has(sg): return null
	var rec: Dictionary = _pre[sg]
	if int(rec.ready) == 0: return null
	var h: Vector3 = hl if hl.is_finite() else p.to_local(at)
	var c: Vector3 = rec.axis                                          # (the turning axis / the model's centre)
	var ang := 0.0
	var q := h
	var d2 := Vector2(h.x - c.x, h.z - c.z)
	if rec.sym:
		if d2.length() > 0.002: ang = atan2(d2.y, d2.x)
		else: ang = float(posmod(seed, 3600)) / 3600.0 * TAU
		q = Vector3(c.x + d2.length(), h.y, c.z)
	# the anchor nearest the RAY from the centre through the hit (the hit point may be where that ray leaves the prop's BOX —
	# past the real surface of a round thing — or on the surface itself: the ray passes the true spot either way)
	var qd := (q - c).normalized() if (q - c).length() > 0.002 else Vector3.ZERO
	var kk := _keep_key(rec.keep, h.y)
	var best := []                                                     # [distance to the ray, k]
	for k in int(rec.K):
		if rec.sets[k] == null: continue
		var A: Vector3 = rec.anchors[k]
		if _keep_key(rec.keep, A.y) != kk: continue
		var ac := A - c
		best.append([(ac - qd * maxf(ac.dot(qd), 0.0)).length() if qd != Vector3.ZERO else 0.0, k])
	if best.is_empty(): return null
	best.sort_custom(func(x, y): return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]))
	var ncand := 1
	if qd == Vector3.ZERO: ncand = mini(best.size(), 4)                # (no hit point: any of a few)
	elif best.size() > 1 and float(best[1][0]) <= float(best[0][0]) * 1.5 + 0.005: ncand = 2   # (two about as near: the seed picks)
	var k_: int = best[posmod(seed, ncand)][1]
	var S: Dictionary = rec.sets[k_]
	var rot := Basis(Vector3.UP, -ang)                                 # (+X at azimuth 0 → the hit's azimuth)
	var tl := Transform3D(rot, c - rot * c)
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var made := _spawn_built(p, at, v, rng, S, tl)
	last_mode = "pre"; last_ms = 0.0
	last_pre = {"k": k_, "ang": ang, "sym": rec.sym, "anchor": rec.anchors[k_], "hit": h}
	last_main_us = Time.get_ticks_usec() - t0
	last_main_wall_us = last_main_us
	if c0 > 0:
		var c1 := _thread_cpu_ns()
		if c1 > 0: last_main_us = int((c1 - c0) / 1000)
	return made

## the prop's own materials as shards draw them (two-sided: a shell piece is seen from inside too) — one copy per material
static func _prop_mats(p: Node3D) -> Array:
	var mats := []
	for S in _model_surfaces(p):
		var mt = S.mat
		if mt is BaseMaterial3D:
			if not _two_sided.has(mt):
				if _two_sided.size() > 64: _two_sided.clear()
				var dd := (mt as BaseMaterial3D).duplicate(); (dd as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED; _two_sided[mt] = dd
			mt = _two_sided[mt]
		mats.append(mt)
	return mats

static func _spawn_built(p: RigidBody3D, at: Vector3, v: Vector3, rng: RandomNumberGenerator, S: Dictionary, tl: Transform3D) -> Array:
	var mats := _prop_mats(p)
	var root: Node = p.get_parent()
	var xf: Transform3D = p.global_transform * tl
	var bas := xf.basis.orthonormalized()
	# (set the LOCAL transform before entering the tree — one transform push, not two — so in the parent's frame: a prop
	# can live under a moved node, e.g. the relic flask under Relics; its shards appeared 17 m off before this)
	var pinv: Transform3D = (root as Node3D).global_transform.affine_inverse() if root is Node3D else Transform3D()
	var total_a: float = maxf(float(S.area), 1e-9)
	var pid := str(p.get("prop_id")); var born := Time.get_ticks_msec()
	var made: Array = []
	for P in S.pieces:
		var b := RigidBody3D.new(); b.set_script(PICKABLE)
		var cs := CollisionShape3D.new(); cs.shape = P.hull; b.add_child(cs)
		var mi := MeshInstance3D.new(); mi.mesh = P.mesh; b.add_child(mi)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (a few-cm shard: no shadow pass, no shadow pipeline)
		var sis: PackedInt32Array = P.si
		for i in sis.size():
			if sis[i] < mats.size() and mats[sis[i]] != null: mi.set_surface_override_material(i, mats[sis[i]])
		b.mass = maxf(p.mass * float(P.area) / total_a, 0.003)
		b.physics_material_override = p.physics_material_override
		b.collision_layer = Layers.PROPS
		b.collision_mask = Layers.PROP_MASK
		b.continuous_cd = true
		b.set_meta("shard_of", pid)
		b.set_meta("born", born)
		b.set_meta("shard_area", float(P.area))
		b.transform = pinv * Transform3D(bas, xf * (P.centre as Vector3))
		root.add_child(b)
		var away: Vector3 = (b.global_position - at)
		away = away.normalized() if away.length() > 1e-3 else Vector3.UP
		b.linear_velocity = PhysSafe.vel(v + away * rng.randf_range(0.4, 1.4), "shards.gd:_spawn_built")
		b.angular_velocity = PhysSafe.vel(Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)), "shards.gd:_spawn_built")
		made.append(b)
	return _settle_and_budget(p, made)

## where a hit from local-ish direction `dir_world` (from the prop's centre toward the contact) lands on the prop: the
## exit point of that ray from its box centre through its local box (a bottle hit on the side → its wall, on the end → the
## end), in the prop's frame. Cheap (a cached box per prop): it runs on whoever judged the hit, server included.
static var _box_cache := {}
static func hit_local(p: Node3D, dir_world: Vector3) -> Vector3:
	if dir_world.length() < 1e-6: return Vector3.INF
	var key := p.get_instance_id()
	var box: AABB
	if _box_cache.has(key): box = _box_cache[key]
	else:
		box = _local_box(p)
		if _box_cache.size() > 256: _box_cache.clear()
		_box_cache[key] = box
	var d := (p.global_transform.basis.inverse() * dir_world).normalized()
	var hs := box.size * 0.5
	var t := INF
	for i in 3:
		if absf(d[i]) > 1e-6: t = minf(t, hs[i] / absf(d[i]))
	if not is_finite(t): return Vector3.INF
	return box.get_center() + d * t

## (tests) build p's sets right now, on this thread — no waiting for idle frames
static func prewarm_now(p: RigidBody3D) -> void:
	prewarm(p)
	var sg = _pre_sig.get(p.get_instance_id())
	if sg == null: return
	var rec: Dictionary = _pre[sg]
	if int(rec.ready) >= int(rec.K) and not rec.cas.is_empty(): return
	_pre_q.erase(sg); rec.queued = false
	if rec.cas.is_empty():
		var j0 := {"rec": rec, "k": -1, "us": 0}; _pre_setup_job(j0)
		rec.cas = j0.cas; rec.sym = j0.sym; rec.axis = j0.axis; rec.anchors = j0.anchors; rec.K = j0.anchors.size(); rec.sets.resize(rec.K)
		pre_worker_us += int(j0.us)
	for k in int(rec.K):
		if rec.sets[k] != null: continue
		var j1 := {"rec": rec, "k": k, "us": 0, "out": []}; _pre_cut_job(j1)
		pre_worker_us += int(j1.us)
		var built := []; var tot := 0.0
		var tb := Time.get_ticks_usec()
		for P in j1.out: var B := _pre_piece(P, rec); built.append(B); tot += float(B.area)
		pre_main_us += Time.get_ticks_usec() - tb
		rec.sets[k] = {"pieces": built, "area": tot}; rec.ready += 1
	rec.next = rec.K; rec.build = []

## (7A perf, p7a-perf-1115) THE PREFRACTURE CACHE HAS A BUDGET. Every breakable prop's model gets PRE_K (24) ready-cut sets,
## each a full copy of the model's triangles in shard meshes — uploaded to the GPU — and the builder works through EVERY
## breakable prop in the world at idle, one after another, for as long as the session runs; nothing was ever let go. On the
## tower (12 GB) a session's free VRAM fell 4.6 → 1.7 GB over ~1 h (Zeke 11-15) — this cache is one of the things that grows
## like that (MemTrace's pre_verts column will say how much). Over PRE_VERT_BUDGET the record whose nearest prop is FARTHEST
## from the camera gives its sets back (its centroids/anchors stay: a re-cut needs only the cut jobs); Breaks re-asks for it
## when a player comes within PRE_NEAR_M again. A break of an evicted model = the old late cut (6–28 ms, still correct).
## IRIS_PRE_VERT_BUDGET=<n> overrides (0 = no budget: the old behaviour, for A/B). Guard: unit/session_leak_unit SL7–SL9.
const PRE_VERT_BUDGET := 2000000     ## ≈ 60 MB of shard vertex buffers (~30 B a vertex: position + normal + uv) — [tune] on the tower
const PRE_NEAR_M := 15.0             ## an evicted model's prop this near the camera is cut again
static var pre_budget_verts := int(OS.get_environment("IRIS_PRE_VERT_BUDGET")) if OS.get_environment("IRIS_PRE_VERT_BUDGET") != "" else PRE_VERT_BUDGET
static var pre_evictions := 0        ## (tests/report)
static var pre_cam_at := Vector3.INF ## (tests) where "the camera" is for eviction (INF = the live camera)

static func pre_total_verts() -> int:
	var v := 0
	for sg in _pre: v += int(_pre[sg].verts)
	return v

## evict far records until the cache is under budget (`keep` = the record just built: never its own victim)
static func pre_budget(keep: Dictionary = {}) -> void:
	if pre_budget_verts <= 0: return
	var tot := pre_total_verts()
	if tot <= pre_budget_verts: return
	var cam := _pre_cam()
	var near := {}                                                 # sg -> the nearest live instance's distance to the camera
	for iid in _pre_sig:
		var o = instance_from_id(int(iid))
		if o == null or not is_instance_valid(o) or not (o is Node3D) or not (o as Node3D).is_inside_tree(): continue
		var d := (o as Node3D).global_position.distance_to(cam) if cam.is_finite() else 0.0
		var sg = _pre_sig[iid]
		near[sg] = minf(float(near.get(sg, INF)), d)
	while tot > pre_budget_verts:
		var worst = null; var wd := -1.0
		for sg in _pre:
			var r: Dictionary = _pre[sg]
			if is_same(r, keep) or int(r.verts) <= 0 or not (r.build as Array).is_empty() or bool(r.queued): continue
			if _pre_job != null and is_same((_pre_job as Dictionary).get("rec"), r): continue
			var d := float(near.get(sg, INF))                        # (no live prop of it at all: the best victim)
			if d <= PRE_NEAR_M: continue                             # (never one in reach — it would be cut again at once: thrash)
			if d > wd: wd = d; worst = sg
		if worst == null: return
		tot -= int(_pre[worst].verts)
		_pre_evict(_pre[worst])

static func _pre_evict(rec: Dictionary) -> void:
	var sets: Array = []; sets.resize(int(rec.K))
	rec.sets = sets; rec.ready = 0; rec.verts = 0; rec.same = {}; rec.build = []
	rec.next = 0
	rec.queued = false; rec.evicted = true
	pre_evictions += 1

static func _pre_cam() -> Vector3:
	if pre_cam_at != Vector3.INF: return pre_cam_at
	if _pre_tree == null or _pre_tree.root == null: return Vector3.INF
	var c := _pre_tree.root.get_viewport().get_camera_3d()
	return c.global_position if c else Vector3.INF

## (Breaks) an evicted model's prop near the camera: cut its sets again
static func pre_wanted_again(p: Node3D) -> bool:
	var sg = _pre_sig.get(p.get_instance_id())
	if sg == null or not _pre.has(sg): return false
	var r: Dictionary = _pre[sg]
	if not bool(r.get("evicted", false)) or bool(r.queued) or int(r.ready) > 0: return false
	var cam := _pre_cam()
	return cam.is_finite() and p.global_position.distance_to(cam) <= PRE_NEAR_M

## (tests/report) what the cache holds: models, sets, vertices
static func pre_stats() -> Dictionary:
	var models := 0; var sets := 0; var verts := 0; var pieces := 0; var syms := 0
	var per := []
	for sg in _pre:
		per.append([str(sg).get_slice("|", 0).get_file() + str(sg).get_slice("|", 1).get_file(), _pre[sg].sym, int(_pre[sg].ready), str((_pre[sg].box as AABB).get_center().snappedf(0.0001))])
		models += 1; sets += int(_pre[sg].ready); verts += int(_pre[sg].verts)
		if _pre[sg].sym: syms += 1
		for S in _pre[sg].sets: if S != null: pieces += (S.pieces as Array).size()
	return {"models": models, "sets": sets, "pieces": pieces, "verts": verts, "lathe": syms, "worker_ms": pre_worker_us / 1000.0, "main_ms": pre_main_us / 1000.0, "queued": _pre_q.size(), "gate_ms": pre_gate_us / 1000.0, "cuts": pre_tries, "per": per, "draws_pending": _draw_q.size() + (1 if _draw_node != null else 0), "draws_done": draws_done, "budget": pre_budget_verts, "evictions": pre_evictions}
