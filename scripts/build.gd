extends Node
## Build — autoload. LIVE BUILDING without rebuilding the game (Zeke 10-23: "build a chair together and
## texture it, change colours … paint or draw in the air or on a canvas").
##
##  PIECES — real physics objects (prop.gd, Jolt): spawn a box / plank / beam / panel / cylinder / ball,
##           grab + place it, recolour, change material (mass follows: wood is light, stone heavy), resize,
##           FIX it in place, GLUE touching pieces into one object (a chair = seat + legs + back, carried as
##           one thing), split it again, copy, delete.
##  STROKES  — a pen: draw in the air, or ON any surface (the stroke hugs the wall / canvas / table).
##  The SERVER is the authority: every change is a request it validates (rate, size, count caps), applies,
##  broadcasts, and SAVES to user://builds.json ⇒ what we build is still there next time.
##  Offline (no server) the same ops apply locally, unsaved.

const CHANNEL := 2                       # same channel as Props ⇒ a piece always exists before its first state
const SAVE_PATH := "user://builds.json"
const MAX_PIECES := 400
const MAX_PARTS := 32
const MAX_STROKES := 3000
const MAX_STROKE_PTS := 1500
const MIN_SIZE := 0.01
const MAX_SIZE := 4.0
const SHAPES := {"box": ["box", Vector3(0.3, 0.3, 0.3)], "plank": ["box", Vector3(0.6, 0.03, 0.2)],
	"beam": ["box", Vector3(0.05, 0.6, 0.05)], "panel": ["box", Vector3(0.6, 0.6, 0.02)],
	"cylinder": ["cylinder", Vector3(0.04, 0.5, 0.0)], "ball": ["ball", Vector3(0.1, 0.0, 0.0)]}
const MATERIALS := ["wood", "stone", "marble", "metal", "plastic", "glass", "rubber", "foam"]
const PALETTE := ["#d23c3c", "#e8873a", "#f2d24b", "#4caf50", "#2e9bd6", "#3a4fd6", "#9b4fd6", "#f0f0f0", "#7a7a7a", "#1a1a1a", "#8b5a2b", "#e6b8a2"]
const TEX := {"wood": "wood", "stone": "sandstone", "marble": "marble"}

signal changed()                          ## pieces/strokes/selection changed (UI refresh)

var pieces := {}                          ## id -> spec {id, parts:[{k,s,c,m,o}], xf, fixed, by}
var strokes := {}                         ## sid -> {pts: PackedVector3Array, c: Color, w: float, by: String}
var _nodes := {}                          ## id -> prop node
var _stroke_mi := {}                      ## sid -> MeshInstance3D
var _next := 1
var _root: Node3D
var _dirty := false
var _save_t := 0.0
var _loaded := false
# local tool state
var selected: Node = null
var color := Color("#d23c3c")
var material := "wood"
var pen := false
var pen_width := 0.012
var drawing := false
var _sid := ""
var _pending := PackedVector3Array()
var _last_pt := Vector3.INF
var _flush_t := 0.0
var _stroke_n := 0
var _mats := {}

# ---------------------------------------------------------------- helpers
static func xf_to(a: Transform3D) -> Array:
	return [a.basis.x.x, a.basis.x.y, a.basis.x.z, a.basis.y.x, a.basis.y.y, a.basis.y.z, a.basis.z.x, a.basis.z.y, a.basis.z.z, a.origin.x, a.origin.y, a.origin.z]

static func xf_from(v) -> Transform3D:
	if not (v is Array) or v.size() != 12: return Transform3D()
	for x in v:
		if not (x is float or x is int) or not is_finite(float(x)): return Transform3D()
	var t := Transform3D(Basis(Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5]), Vector3(v[6], v[7], v[8])), Vector3(v[9], v[10], v[11]))
	t.basis = t.basis.orthonormalized()
	return t

static func _v3(v, fallback := Vector3.ZERO) -> Vector3:
	if v is Vector3: return v
	if v is Array and v.size() == 3: return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return fallback

static func _col(v, fallback := Color.WHITE) -> Color:
	if v is Color: return v
	var s := str(v)
	return Color.html(s) if Color.html_is_valid(s) else fallback

func piece_mat(mname: String, c: Color) -> StandardMaterial3D:
	var key := mname + "|" + c.to_html()
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new(); m.albedo_color = c
	if TEX.has(mname):
		var base := "res://textures/%s/" % TEX[mname]
		if ResourceLoader.exists(base + "diff.jpg"):
			m.albedo_texture = load(base + "diff.jpg")
			if ResourceLoader.exists(base + "nor.jpg"): m.normal_enabled = true; m.normal_texture = load(base + "nor.jpg")
			m.uv1_triplanar = true; m.uv1_scale = Vector3.ONE * 2.0          # object space: texture moves WITH the piece
	m.roughness = {"metal": 0.3, "glass": 0.05, "plastic": 0.45, "marble": 0.25, "rubber": 0.9, "foam": 1.0}.get(mname, 0.8)
	m.metallic = 0.9 if mname == "metal" else 0.0
	if mname == "glass": m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.albedo_color.a = 0.4
	_mats[key] = m
	return m

func _world() -> Node3D:
	if _root and is_instance_valid(_root): return _root
	var w = Net.world
	if w == null: return null
	_root = Node3D.new(); _root.name = "Builds"; w.add_child(_root)
	return _root

func _me_name() -> String:
	return str(Settings.get_value("profile", "name"))

func _online() -> bool:
	return Net.online() and not Net.is_server

## ---------------------------------------------------------------- client API (UI, rigs, me)
## All local actions go through here: online ⇒ ask the server; offline ⇒ just do it.
func op(name_: String, data: Dictionary) -> void:
	if name_ in ["spawn", "glue", "split", "copy", "delete"] or (name_ == "edit" and data.has("fixed")): Haptics.build()
	if Net.is_server: _server_op(name_, data, 1, "server"); return
	if _online(): request.rpc_id(1, name_, data)
	else: _server_op(name_, data, 0, _me_name())

func spawn(kind: String, at: Transform3D) -> void:
	op("spawn", {"kind": kind, "xf": xf_to(at), "c": color.to_html(), "m": material})

func select(p: Node) -> void:
	selected = p if (p and is_instance_valid(p) and str(p.get("prop_id")).begins_with("b")) else null
	changed.emit()

func selected_id() -> String:
	return str(selected.prop_id) if selected and is_instance_valid(selected) else ""

func select_nearest(to: Vector3, within := 1.5) -> bool:
	var best: Node = null; var bd := within
	for id in _nodes:
		var n = _nodes[id]
		if not is_instance_valid(n): continue
		var d: float = n.global_position.distance_to(to)
		if d < bd: bd = d; best = n
	select(best)
	return best != null

## nearest OTHER piece to the selected one (for glue)
func nearest_to_selected() -> String:
	var a := selected_id()
	if a == "": return ""
	var best := ""; var bd := 1.2
	for id in _nodes:
		if id == a or not is_instance_valid(_nodes[id]): continue
		var d: float = _nodes[id].global_position.distance_to(selected.global_position)
		if d < bd: bd = d; best = id
	return best

# pen ------------------------------------------------------------
func pen_down() -> void:
	drawing = true; _stroke_n += 1
	_sid = "%d_%d_%d" % [multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0, Time.get_ticks_msec(), _stroke_n]
	_pending = PackedVector3Array(); _last_pt = Vector3.INF

func pen_move(p: Vector3) -> void:
	if not drawing or not p.is_finite(): return
	if _last_pt != Vector3.INF and p.distance_to(_last_pt) < 0.006: return
	_last_pt = p; _pending.append(p)
	_local_stroke_preview(p)

func pen_up() -> void:
	if not drawing: return
	_flush_pen(); drawing = false

func _flush_pen() -> void:
	if _pending.is_empty(): return
	op("stroke", {"sid": _sid, "pts": _pending, "c": color.to_html(), "w": pen_width})
	_pending = PackedVector3Array()

func _local_stroke_preview(p: Vector3) -> void:
	# draw my own stroke immediately (the server's echo replaces it with the same data)
	if not strokes.has(_sid): strokes[_sid] = {"pts": PackedVector3Array(), "c": color, "w": pen_width, "by": _me_name(), "local": true}
	strokes[_sid].pts.append(p)
	_redraw_stroke(_sid)

## ---------------------------------------------------------------- server
@rpc("any_peer", "reliable", "call_remote", CHANNEL)
func request(name_: String, data: Dictionary) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who): return
	if not Net._rate_ok(who, "stroke" if name_ == "stroke" else "action"): return
	_server_op(name_, data, who, str(Net.names[who]))

## (audit L1) every piece records its creator ("by" = their temple name); only they — or a host — may change, delete,
## split or glue it. Copying is fine (the copy is yours). Pieces saved before "by" existed are anyone's.
func may_change(id: String, by: String, is_admin: bool) -> bool:
	var owner_ := str(pieces[id].get("by", "")) if pieces.has(id) else ""
	return is_admin or owner_ == "" or owner_ == by

func _refuse_not_yours(who: int, id: String) -> void:
	print("[build] refused: %s isn't %d's (by %s)" % [id, who, pieces[id].get("by", "?")])
	_tell(who, "That's %s's build — only they (or a host) can change it" % str(pieces[id].get("by", "someone")))

func _server_op(name_: String, d: Dictionary, who: int, by: String) -> void:
	_ensure_loaded()
	var is_admin: bool = who <= 1 or Net.admins.has(who)
	for k in ["id", "a", "b"]:                      # edit / delete / split / glue (both halves) — not spawn, copy, strokes
		var pid := str(d.get(k, ""))
		if name_ in ["edit", "delete", "split", "glue"] and pieces.has(pid) and not may_change(pid, by, is_admin):
			return _refuse_not_yours(who, pid)
	match name_:
		"spawn":
			if pieces.size() >= MAX_PIECES: return _tell(who, "build limit reached (%d pieces)" % MAX_PIECES)
			var kind := str(d.get("kind", "box"))
			if not SHAPES.has(kind): return
			var xf := xf_from(d.get("xf"))
			if TempleSite.local(xf.origin).length() > 250.0: return   # (tmove9d-1127) build near the temple
			var spec := {"id": _new_id(), "xf": xf_to(xf), "fixed": false, "by": by,
				"parts": [{"k": SHAPES[kind][0], "s": _clamp_size(SHAPES[kind][1]), "c": _col(d.get("c"), Color("#d23c3c")).to_html(), "m": _mat(d.get("m")), "o": xf_to(Transform3D())}]}
			_commit("put", spec)
		"edit":
			var id := str(d.get("id", ""))
			if not pieces.has(id): return
			var spec: Dictionary = pieces[id].duplicate(true)
			spec.xf = xf_to(_node_xf(id))
			if d.has("c"): for p in spec.parts: p.c = _col(d.c, _col(p.c)).to_html()
			if d.has("m"): for p in spec.parts: p.m = _mat(d.m)
			if d.has("fixed"): spec.fixed = bool(d.fixed)
			if d.has("scale"):
				var k: Vector3 = _v3(d.scale, Vector3.ONE).clamp(Vector3.ONE * 0.25, Vector3.ONE * 4.0)
				for p in spec.parts:
					var o := xf_from(p.o); o.origin *= k
					p.o = xf_to(o)
					var sz := _v3(p.s)
					if p.k == "box": sz = _scale_box(sz, o.basis, k)
					elif p.k == "cylinder": sz = Vector3(sz.x * (k.x + k.z) * 0.5, sz.y * k.y, 0)
					else: sz = Vector3(sz.x * (k.x + k.y + k.z) / 3.0, 0, 0)
					p.s = _clamp_size(sz)
			_commit("put", spec)
		"delete":
			var id := str(d.get("id", ""))
			if not pieces.has(id): return
			_commit("del", {"id": id})
		"copy":
			var id := str(d.get("id", ""))
			if not pieces.has(id) or pieces.size() >= MAX_PIECES: return
			var spec: Dictionary = pieces[id].duplicate(true)
			var xf := _node_xf(id); xf.origin += Vector3(0.25, 0.15, 0.0)
			spec.id = _new_id(); spec.xf = xf_to(xf); spec.fixed = false; spec.by = by
			_commit("put", spec)
		"glue":
			var a := str(d.get("a", "")); var b := str(d.get("b", ""))
			if a == b or not pieces.has(a) or not pieces.has(b): return
			var xa := _node_xf(a); var xb := _node_xf(b)
			if xa.origin.distance_to(xb.origin) > 1.5: return _tell(who, "too far apart to glue")
			var sa: Dictionary = pieces[a].duplicate(true)
			if sa.parts.size() + pieces[b].parts.size() > MAX_PARTS: return _tell(who, "too many parts in one object")
			for p in pieces[b].parts:
				var q: Dictionary = p.duplicate(true)
				q.o = xf_to(xa.affine_inverse() * xb * xf_from(p.o))
				sa.parts.append(q)
			sa.xf = xf_to(xa)
			_commit("del", {"id": b})
			_commit("put", sa)
		"split":
			var id := str(d.get("id", ""))
			if not pieces.has(id) or pieces[id].parts.size() < 2: return
			var x := _node_xf(id); var spec: Dictionary = pieces[id]
			_commit("del", {"id": id})
			for p in spec.parts:
				if pieces.size() >= MAX_PIECES: break
				var q: Dictionary = p.duplicate(true); var at := x * xf_from(p.o); q.o = xf_to(Transform3D())
				_commit("put", {"id": _new_id(), "xf": xf_to(at), "fixed": spec.fixed, "by": by, "parts": [q]})
		"stroke":
			var sid := str(d.get("sid", "")).left(48)
			var pts = d.get("pts")
			if sid == "" or not (pts is PackedVector3Array) or pts.size() > 200: return
			for p in pts:
				if not p.is_finite() or TempleSite.local(p).length() > 250.0: return
			if strokes.has(sid):
				if strokes[sid].by != by and not strokes[sid].get("local", false): return
				if strokes[sid].pts.size() + pts.size() > MAX_STROKE_PTS: return
			elif strokes.size() >= MAX_STROKES: return _tell(who, "drawing limit reached")
			_commit("stroke", {"sid": sid, "pts": pts, "c": _col(d.get("c"), Color.WHITE).to_html(), "w": clamp(float(d.get("w", 0.012)), 0.002, 0.08), "by": by})
		"unstroke":                                   # undo my last stroke
			var last := ""
			for sid in strokes:
				if strokes[sid].by == by: last = sid
			if last != "": _commit("unstroke", {"sid": last})
		"clear_strokes":                              # mine; admins: everyone's with all=true
			var all_: bool = bool(d.get("all", false)) and is_admin
			for sid in strokes.keys():
				if all_ or strokes[sid].by == by: _commit("unstroke", {"sid": sid})

func _tell(who: int, text: String) -> void:
	if who > 1: Net.tell.rpc_id(who, text)
	elif who == 0 and Net.world and Net.world.player and Net.world.player.has_method("show_notice"): Net.world.player.show_notice(text)

func _new_id() -> String:
	while pieces.has("b%d" % _next): _next += 1
	_next += 1
	return "b%d" % (_next - 1)

func _mat(v) -> String:
	return str(v) if str(v) in MATERIALS else "wood"

static func _clamp_size(v: Vector3) -> Array:
	return [clamp(v.x, MIN_SIZE, MAX_SIZE), clamp(v.y, 0.0 if v.y == 0.0 else MIN_SIZE, MAX_SIZE), clamp(v.z, 0.0 if v.z == 0.0 else MIN_SIZE, MAX_SIZE)]

## scale a box part's size by a scale given in the PIECE frame (the part may be rotated inside it)
static func _scale_box(sz: Vector3, b: Basis, k: Vector3) -> Vector3:
	var out := Vector3.ZERO
	for i in 3:
		var axis: Vector3 = b[i].normalized()
		var f: float = (Vector3(abs(axis.x), abs(axis.y), abs(axis.z)) * k).dot(Vector3.ONE) / max(abs(axis.x) + abs(axis.y) + abs(axis.z), 0.0001)
		out[i] = sz[i] * f
	return out

func _node_xf(id: String) -> Transform3D:
	var n = _nodes.get(id)
	return n.global_transform if n and is_instance_valid(n) else xf_from(pieces[id].xf)

## apply on the server, broadcast to every client
func _commit(kind: String, data: Dictionary) -> void:
	_apply(kind, data)
	_dirty = true
	if Net.is_server: down.rpc(kind, data)

@rpc("authority", "reliable", "call_remote", CHANNEL)
func down(kind: String, data: Dictionary) -> void:
	_apply(kind, data)

func _apply(kind: String, data: Dictionary) -> void:
	match kind:
		"put":
			var id := str(data.id)
			_free_node(id)
			pieces[id] = data
			_make_node(data)
		"del":
			_free_node(str(data.id)); pieces.erase(str(data.id))
		"stroke":
			var sid := str(data.sid)
			if strokes.has(sid) and strokes[sid].get("local", false):
				return                             # my own stroke echoing back: already drawn as I made it
			if not strokes.has(sid):
				strokes[sid] = {"pts": PackedVector3Array(), "c": _col(data.c), "w": float(data.w), "by": str(data.by)}
			strokes[sid].pts.append_array(data.pts)
			_redraw_stroke(sid)
		"unstroke":
			var sid := str(data.sid)
			strokes.erase(sid)
			if _stroke_mi.has(sid): _stroke_mi[sid].queue_free(); _stroke_mi.erase(sid)
	changed.emit()

func _free_node(id: String) -> void:
	var n = _nodes.get(id)
	if n and is_instance_valid(n):
		if selected == n: selected = null
		if n.is_picked_up(): n.drop()
		var pl = Net.world.player if Net.world else null
		if pl and pl.has_method("release_prop"): pl.release_prop(n)      # (was `_held == n` — a Dictionary on my bot body ⇒ crash ⇒ ghost duplicate)
		Props.unregister(id)
		n.queue_free()
	_nodes.erase(id)

func _make_node(spec: Dictionary) -> void:
	var root := _world()
	if root == null: return
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = str(spec.id); p.name = "Piece_" + str(spec.id)
	p.fixed = bool(spec.get("fixed", false))
	var parts := []
	for q in spec.parts:
		parts.append({"k": str(q.k), "s": _v3(q.s, Vector3(0.1, 0.1, 0.1)), "c": _col(q.c), "m": _mat(q.m), "o": xf_from(q.o)})
	p.parts = parts
	root.add_child(p)
	p.global_transform = xf_from(spec.xf)
	Props.register(p)
	_nodes[str(spec.id)] = p

## a stroke = a thin tube through its points
func _redraw_stroke(sid: String) -> void:
	var root := _world()
	if root == null or not strokes.has(sid): return
	var s: Dictionary = strokes[sid]
	var mi: MeshInstance3D = _stroke_mi.get(sid)
	if mi == null or not is_instance_valid(mi):
		mi = MeshInstance3D.new(); mi.name = "Stroke"; root.add_child(mi); _stroke_mi[sid] = mi
		var m := StandardMaterial3D.new(); m.albedo_color = s.c; m.roughness = 0.6
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 70.0; mi.visibility_range_end_margin = 8.0
	var pts: PackedVector3Array = s.pts
	if pts.size() < 2:
		var sm := SphereMesh.new(); sm.radius = s.w * 0.5; sm.height = s.w; mi.mesh = sm
		mi.position = pts[0] if pts.size() == 1 else Vector3.ZERO
		return
	mi.position = Vector3.ZERO
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = s.w * 0.5; const SIDES := 6
	var prev_ring := []
	var up := Vector3.UP
	for i in pts.size():
		var t: Vector3 = (pts[min(i + 1, pts.size() - 1)] - pts[max(i - 1, 0)]).normalized()
		if t.length() < 0.5: t = Vector3.FORWARD
		if abs(t.dot(up)) > 0.95: up = Vector3.RIGHT
		var n1 := t.cross(up).normalized(); var n2 := t.cross(n1).normalized()
		var ring := []
		for k in SIDES:
			var a := TAU * k / SIDES
			ring.append([pts[i] + (n1 * cos(a) + n2 * sin(a)) * r, (n1 * cos(a) + n2 * sin(a))])
		if not prev_ring.is_empty():
			for k in SIDES:
				var k2 := (k + 1) % SIDES
				for v in [prev_ring[k], ring[k], ring[k2], prev_ring[k], ring[k2], prev_ring[k2]]:
					st.set_normal(v[1]); st.add_vertex(v[0])
		prev_ring = ring
	mi.mesh = st.commit()

## ---------------------------------------------------------------- late joiners + persistence
func send_all_to(peer: int) -> void:
	_ensure_loaded()
	var ps := []
	for id in pieces:
		var spec: Dictionary = pieces[id].duplicate(true); spec.xf = xf_to(_node_xf(id)); ps.append(spec)
	var ss := []
	for sid in strokes: ss.append({"sid": sid, "pts": strokes[sid].pts, "c": strokes[sid].c.to_html(), "w": strokes[sid].w, "by": strokes[sid].by})
	everything.rpc_id(peer, ps, ss)

@rpc("authority", "reliable", "call_remote", CHANNEL)
func everything(ps: Array, ss: Array) -> void:
	for id in _nodes.keys(): _free_node(id)
	for sid in _stroke_mi: if is_instance_valid(_stroke_mi[sid]): _stroke_mi[sid].queue_free()
	pieces.clear(); strokes.clear(); _stroke_mi.clear()
	for spec in ps: _apply("put", spec)
	for s in ss: _apply("stroke", s)

func _ensure_loaded() -> void:
	if _loaded or not Net.is_server: return
	_loaded = true
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null: return
	var d = JSON.parse_string(f.get_as_text())
	if not d is Dictionary: return
	var was := _v3(d.get("temple_at"))                                  # (fix9d1) where the temple stood when this was saved (none = the origin)
	for spec in d.get("pieces", []):
		if not (spec is Dictionary and spec.has("id") and spec.has("parts")): continue
		var xf := xf_from(spec.xf); xf.origin = TempleSite.carry(xf.origin, was); spec.xf = xf_to(xf)
		_apply("put", spec)
	for s in d.get("strokes", []):
		if not s is Dictionary: continue
		var pts := PackedVector3Array()
		for p in s.get("pts", []): pts.append(TempleSite.carry(_v3(p), was))
		_apply("stroke", {"sid": str(s.sid), "pts": pts, "c": str(s.c), "w": float(s.w), "by": str(s.by)})
	_next = int(d.get("next", _next))
	print("[build] loaded %d pieces, %d strokes" % [pieces.size(), strokes.size()])

func _save() -> void:
	var ps := []
	for id in pieces:
		var spec: Dictionary = pieces[id].duplicate(true); spec.xf = xf_to(_node_xf(id)); ps.append(spec)
	var ss := []
	for sid in strokes:
		var arr := []
		for p in strokes[sid].pts: arr.append([snappedf(p.x, 0.0005), snappedf(p.y, 0.0005), snappedf(p.z, 0.0005)])
		ss.append({"sid": sid, "pts": arr, "c": strokes[sid].c.to_html(), "w": strokes[sid].w, "by": strokes[sid].by})
	var f := FileAccess.open(SAVE_PATH + ".tmp", FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify({"pieces": ps, "strokes": ss, "next": _next, "temple_at": [TempleSite.AT.x, TempleSite.AT.y, TempleSite.AT.z]})); f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(SAVE_PATH + ".tmp"), ProjectSettings.globalize_path(SAVE_PATH))

func _process(delta: float) -> void:
	if drawing:
		_flush_t += delta
		if _flush_t > 0.12: _flush_t = 0.0; _flush_pen()
	if Net.is_server:
		_ensure_loaded()
		_save_t += delta
		# moved pieces count as changes too: save every 20 s while anything exists, 2 s after an op
		if (_dirty and _save_t > 2.0) or (_save_t > 20.0 and not pieces.is_empty()):
			_save_t = 0.0; _dirty = false; _save()
