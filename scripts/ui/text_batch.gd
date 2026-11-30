class_name TextBatch
extends RefCounted
## (textui2-1109, DK-54) BATCHED hologram backings: every TextBoard.board()ed world label's backing is ONE instance in a
## MultiMesh — one MultiMeshInstance3D per (viewport, CELL m cube CENTRED on the origin — 2048 m: the temple + Lumen are ONE batch. Measured 11-09: 96 m cells
## cut lumen_north_street −13 draws but NOT temple_centre_n, whose visible backings sit in a dozen different cells; the quads
## are a few hundred vertices, so culling them coarsely costs nothing — each one still drops past its own range in the shader), so a whole station's boards cost ONE draw, not one per
## label (the per-label quads were ≈ +12 colour draws at RB2 temple_centre_n). The look is the same shader as the single
## quad; the per-label differences ride the instance data:
##   transform = the label's global transform (scale included)        COLOR.rgb = the tint, COLOR.a = draw range (m, 0 = ∞)
##   CUSTOM    = (size.x + 1000 × billboard, size.y, offset.x, offset.y) — the quad is a unit quad; offset.z = −TextBoard.DEPTH
## The shader billboards each instance about its own origin (as the label does) and drops it past its range (measured from
## the head, MAIN_CAM — same for both eyes), so each backing hides exactly with its words; the cell's MultiMeshInstance3D also
## gets a culling box = its members' extent and a visibility range = max(member's distance to that box's centre + its range)
## (none if any member is unlimited) so a
## far cell isn't drawn at all. Moving labels update their instance by NOTIFICATION_TRANSFORM_CHANGED (still ones: zero cost);
## a label that moves into another cell changes batch.
const CELL := 2048.0
const FarLayer := preload("res://scripts/far_layer.gd")   ## (undercull-1112) a batch is above OR below ground, never both
const BILLBOARD_STRIDE := 1000.0

class Batch:
	var mmi: MultiMeshInstance3D
	var members: Array = []           ## backing nodes, index = instance slot
	var data: Array = []              ## CPU mirror per slot: [transform, colour, custom] (headless can't read the RS back; growing reuses it)
	var key: String
	var cell: Vector3i
	var reach := 0.0                  ## the largest backing half-extent (m, scaled) — for the custom AABB
	var box := AABB()                 ## the members' origins (grow-only); the culling box = this grown by `reach`
	var has_box := false

static var _batches := {}             ## key → Batch
static var _mat: ShaderMaterial

static func cell_of(p: Vector3) -> Vector3i:
	var q := p / CELL + Vector3(0.5, 0.5, 0.5)            # cells centred on the origin (the temple), not cornered at it
	return Vector3i(floori(q.x), floori(q.y), floori(q.z))

## the batch a backing is drawn in (null if not drawn) — for tests / audits
static func mmi_of(b: Node3D) -> MultiMeshInstance3D:
	var bt = b.get("batch")
	return bt.mmi if bt != null else null

## put / keep the backing's instance in the right batch with its current shape
static func place(b: Node3D) -> void:
	var vp := b.get_viewport()
	if vp == null: return
	var xf := b.global_transform
	var c := cell_of(xf.origin)
	# (undercull-1112) the ground is a wall: a 2 km cell held the temple + Lumen's backings AND those down in the Row Line, so
	# one draw went through the ground both ways. Below-ground backings batch apart (VIS_UNDER), the rest are VIS_GROUND.
	var under := FarLayer.below(xf.origin)
	var key := "%d|%d,%d,%d%s" % [vp.get_instance_id(), c.x, c.y, c.z, "|u" if under else ""]
	var cur = b.get("batch")
	if cur != null and (cur as Batch).key != key: remove(b); cur = null
	if cur == null:
		var bt: Batch = _batches.get(key)
		if bt == null or not is_instance_valid(bt.mmi):
			bt = _new_batch(vp, key, c); _batches[key] = bt
			bt.mmi.layers = FarLayer.VIS_UNDER if under else FarLayer.VIS_GROUND
			if under: bt.mmi.name += "_under"
		bt.members.append(b); bt.data.append([Transform3D(), Color(), Color()])
		b.set("batch", bt); b.set("slot", bt.members.size() - 1)
		_grow(bt)
	_write(b)

static func moved(b: Node3D) -> void:
	var bt: Batch = b.get("batch")
	if bt == null: return
	if cell_of(b.global_transform.origin) != bt.cell: place(b); return
	bt.data[int(b.get("slot"))][0] = b.global_transform
	_fit(bt, b.global_transform.origin)
	bt.mmi.multimesh.set_instance_transform(int(b.get("slot")), b.global_transform)

static func remove(b: Node3D) -> void:
	var bt: Batch = b.get("batch")
	if bt == null: return
	var i: int = b.get("slot")
	var last: int = bt.members.size() - 1
	if i >= 0 and i <= last:
		if i != last:
			var m: Node3D = bt.members[last]
			bt.members[i] = m; m.set("slot", i)
			if is_instance_valid(bt.mmi): _write(m)
		bt.members.pop_back(); bt.data.pop_back()
	if is_instance_valid(bt.mmi): bt.mmi.multimesh.visible_instance_count = bt.members.size()
	b.set("batch", null); b.set("slot", -1)

static func _write(b: Node3D) -> void:
	var bt: Batch = b.get("batch")
	var i: int = b.get("slot")
	var mm := bt.mmi.multimesh
	var sz: Vector2 = b.get("size"); var off: Vector3 = b.get("offset")
	var t: Color = b.get("tint")
	var col := Color(t.r, t.g, t.b, maxf(float(b.get("range_end")), 0.0))
	var cus := Color(sz.x + BILLBOARD_STRIDE * int(b.get("billboard")), sz.y, off.x, off.y)
	bt.data[i] = [b.global_transform, col, cus]
	mm.set_instance_transform(i, b.global_transform)
	mm.set_instance_color(i, col)
	mm.set_instance_custom_data(i, cus)
	var gs := b.global_transform.basis.get_scale()
	var ext := (Vector2(sz.x, sz.y) * 0.5 + Vector2(absf(off.x), absf(off.y))).length() * maxf(gs.x, maxf(gs.y, gs.z))
	bt.reach = maxf(bt.reach, ext)          # (grow-only)
	_fit(bt, b.global_transform.origin, true)

## grow the culling box to hold `p` and re-derive the draw range: Godot measures a visibility range from the camera to the
## AABB's CENTRE, so the batch's range = max over members of (|member − centre| + its own range); none if any is unlimited
static func _fit(bt: Batch, p: Vector3, force := false) -> void:
	if bt.has_box and bt.box.has_point(p) and not force: return
	if not bt.has_box: bt.box = AABB(p, Vector3.ZERO); bt.has_box = true
	else: bt.box = bt.box.expand(p)
	bt.mmi.custom_aabb = bt.box.grow(bt.reach + 0.05)
	_ranges(bt)

static func _grow(bt: Batch) -> void:
	var mm := bt.mmi.multimesh
	var n := bt.members.size()
	if n > mm.instance_count:
		# instance_count resets the buffer: refill it from the CPU mirror
		mm.instance_count = maxi(8, mm.instance_count * 2)
		for j in bt.data.size():
			mm.set_instance_transform(j, bt.data[j][0]); mm.set_instance_color(j, bt.data[j][1]); mm.set_instance_custom_data(j, bt.data[j][2])
	mm.visible_instance_count = n

static func _ranges(bt: Batch) -> void:
	var c := bt.box.get_center(); var far := 0.0
	for j in bt.data.size():
		var r: float = (bt.data[j][1] as Color).a
		if r <= 0.0: bt.mmi.visibility_range_end = 0.0; return          # a member with no range ⇒ the batch has none
		far = maxf(far, (bt.data[j][0] as Transform3D).origin.distance_to(c) + r)
	bt.mmi.visibility_range_end = far + bt.reach

static func _new_batch(vp: Viewport, key: String, c: Vector3i) -> Batch:
	var bt := Batch.new(); bt.key = key; bt.cell = c
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true
	var q := QuadMesh.new(); q.size = Vector2.ONE
	mm.mesh = q
	mm.instance_count = 8; mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new(); mi.name = "TextBacking_%d_%d_%d" % [c.x, c.y, c.z]
	mi.multimesh = mm; mi.material_override = material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	bt.mmi = mi
	mi.custom_aabb = AABB(Vector3(c) * CELL, Vector3.ONE * 0.01)
	vp.add_child.call_deferred(mi)        # the viewport may be busy adding the very tree that's being built
	return bt

## what this backing's instance holds right now (CPU mirror of the MultiMesh): {xf, color, custom, drawn} — {} if not drawn
static func instance_of(b: Node3D) -> Dictionary:
	var bt = b.get("batch")
	if bt == null or not is_instance_valid((bt as Batch).mmi): return {}
	var i: int = b.get("slot")
	if i < 0 or i >= (bt as Batch).members.size() or (bt as Batch).members[i] != b: return {}
	var d: Array = (bt as Batch).data[i]
	return {"xf": d[0], "color": d[1], "custom": d[2], "count": (bt as Batch).members.size(), "visible_count": (bt as Batch).mmi.multimesh.visible_instance_count}

## every live batch (tests): [{mmi, n}]
static func batches() -> Array:
	var out := []
	for k in _batches:
		var bt: Batch = _batches[k]
		if is_instance_valid(bt.mmi): out.append({"mmi": bt.mmi, "n": bt.members.size()})
	return out

static func material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new(); sh.code = TextBoard.BATCH_SHADER
		_mat = ShaderMaterial.new(); _mat.shader = sh; _mat.render_priority = 1
	return _mat
