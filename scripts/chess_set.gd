extends Node3D
## VR CHESS (Zeke 10-23: "chess in VR so I can actually pick up the pieces and place them on a tile, or if I really
## wanted to I could just pick up a piece and throw it across the room — but we would both be able to play it").
## · 32 real wooden pieces (prop.gd compound parts: physical, grabbable, throwable, synced like every prop)
## · let go of a piece gently over the board ⇒ it SNAPS upright onto the square under it (if that square is free);
##   throw it (≥ SNAP_MAX_SPEED) and it just flies — physics wins
## · the board READS ITSELF: every peer works out which piece stands on which square from the synced positions and
##   logs the moves ("♘ g1→f3", "♙ e4×d5") — no new network messages; no rule checking (like a real board)
## · RESET pedestal (Net action "chess_reset") puts every piece home (authority: server / offline)
## · Iris plays via rig_iris {"cmd":"chess","op":"board"|"move","from":"e7","to":"e5"}
## White sits on local +Z (rank 1), files a→h along +X. Square = SQ metres.

const RIM_TEXT_UP := 0.003          ## (flicker3-1113, DK-116) the rim letters float 3 mm over the board (1 mm z-fought: zfight Z1)
const SQ := 0.065
const TABLE_H := 0.72
const BOARD_T := 0.03
const SNAP_MAX_SPEED := 1.4       # faster than this when it lands = thrown, no snap
const IVORY := Color(0.93, 0.88, 0.76)
const EBONY := Color(0.13, 0.1, 0.09)
const GLYPH := {"wK": "♔", "wQ": "♕", "wR": "♖", "wB": "♗", "wN": "♘", "wP": "♙",
	"bK": "♚", "bQ": "♛", "bR": "♜", "bB": "♝", "bN": "♞", "bP": "♟"}
var pieces := {}                  # prop_id -> {"kind": "wN", "home": "g1"}
var _by_id := {}                  # prop_id -> node
var _occ := {}                    # square -> prop_id (last settled reading)
var _pending := {}
var _pending_t := 0.0
var moves: Array = []             # ["♘ g1→f3", …]
var _log: Label3D
var _turn: Label3D
var _scan_t := 0.0

func top_y() -> float:
	return TABLE_H + BOARD_T

func square_local(sq: String) -> Vector3:
	var f := sq.unicode_at(0) - "a".unicode_at(0); var r := int(sq.substr(1)) - 1
	return Vector3((f - 3.5) * SQ, top_y(), (3.5 - r) * SQ)

func square_world(sq: String) -> Vector3:
	return to_global(square_local(sq))

## which square a world point is over ("" = off the board)
func square_at(world: Vector3) -> String:
	var l := to_local(world)
	var f := int(floor(l.x / SQ + 4.0)); var r := int(floor(4.0 - l.z / SQ))
	if f < 0 or f > 7 or r < 0 or r > 7: return ""
	return char("a".unicode_at(0) + f) + str(r + 1)

func _ready() -> void:
	_build_table()
	_build_pieces()
	var ped := Node3D.new(); ped.set_script(load("res://scripts/pedestal.gd"))
	ped.label = "RESET\nCHESS"; ped.action = "chess_reset"; ped.position = Vector3(0.75, 0, 0.55)
	add_child(ped)
	_log = Label3D.new(); _log.pixel_size = 0.0016; _log.font_size = 40; _log.outline_size = 8; TextBoard.board(_log)
	_log.position = Vector3(0, top_y() + 0.75, -0.55); _log.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_log.modulate = Color(1, 0.96, 0.85); add_child(_log)
	_turn = Label3D.new(); _turn.pixel_size = 0.002; _turn.font_size = 48; _turn.outline_size = 10; TextBoard.board(_turn)
	_turn.position = Vector3(0, top_y() + 0.95, -0.55); _turn.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(_turn)
	_occ = _read_board(); _refresh_labels()

func _box(size: Vector3, at: Vector3, mat: Material, solid := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b
	mi.position = at; mi.material_override = mat; add_child(mi)
	if solid: Solid.box(mi)
	else: Solid.decor(mi)
	return mi

func _mat(c: Color, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; return m

func _build_table() -> void:
	var wood := PBR.mat("wood", 1.0, Color(0.55, 0.38, 0.26))
	_box(Vector3(0.9, 0.05, 0.9), Vector3(0, TABLE_H - 0.025, 0), wood)
	for x in [-0.38, 0.38]:
		for z in [-0.38, 0.38]:
			_box(Vector3(0.06, TABLE_H - 0.05, 0.06), Vector3(x, (TABLE_H - 0.05) * 0.5, z), wood)
	# board: a dark frame + 64 inlaid squares (decor — the frame's box is the solid top)
	_box(Vector3(SQ * 8 + 0.06, BOARD_T, SQ * 8 + 0.06), Vector3(0, TABLE_H + BOARD_T * 0.5, 0), _mat(Color(0.22, 0.14, 0.09), 0.5))
	var light := _mat(Color(0.85, 0.76, 0.6), 0.45); var dark := _mat(Color(0.36, 0.22, 0.13), 0.45)
	for f in 8:
		for r in 8:
			var sq := char("a".unicode_at(0) + f) + str(r + 1)
			_box(Vector3(SQ, 0.002, SQ), square_local(sq) + Vector3(0, 0.001 - 0.0005, 0), dark if (f + r) % 2 == 0 else light, false)
	# coordinates along the white edge + left edge
	for i in 8:
		for side in [1.0, -1.0]:
			var fl := Label3D.new(); fl.text = char("a".unicode_at(0) + i); fl.pixel_size = 0.0008; fl.font_size = 32; TextBoard.mounted(fl, self)
			fl.rotation_degrees = Vector3(-90, 0 if side > 0 else 180, 0); fl.modulate = Color(0.9, 0.85, 0.7)
			fl.position = Vector3((i - 3.5) * SQ, top_y() + RIM_TEXT_UP, side * (SQ * 4 + 0.017)); add_child(fl)
			var rl := Label3D.new(); rl.text = str(i + 1); rl.pixel_size = 0.0008; rl.font_size = 32; TextBoard.mounted(rl, self)
			rl.rotation_degrees = Vector3(-90, 0 if side > 0 else 180, 0); rl.modulate = Color(0.9, 0.85, 0.7)
			rl.position = Vector3(-side * (SQ * 4 + 0.017), top_y() + RIM_TEXT_UP, (3.5 - i) * SQ); add_child(rl)

## piece shapes as compound parts (k = cylinder | ball | box, s = size, o = offset). Origin at the base.
func _shape(kind: String) -> Array:
	var p := [_cyl(0.024, 0.012, 0.006), _cyl(0.019, 0.006, 0.014)]
	match kind:
		"P": p += [_cyl(0.011, 0.024, 0.029), _ball(0.0125, 0.047)]
		"R": p += [_cyl(0.016, 0.040, 0.037), _cyl(0.020, 0.012, 0.062)]
		"N":
			p += [_cyl(0.015, 0.022, 0.028)]
			p.append({"k": "box", "s": Vector3(0.018, 0.038, 0.026), "o": Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0, 0.054, 0.002))})
			p.append({"k": "box", "s": Vector3(0.016, 0.016, 0.034), "o": Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(0, 0.07, -0.012))})
		"B": p += [_cyl(0.012, 0.040, 0.037), _ball(0.0145, 0.064), _ball(0.0045, 0.081)]
		"Q": p += [_cyl(0.015, 0.052, 0.043), _cyl(0.020, 0.008, 0.072), _ball(0.009, 0.082)]
		"K": p += [_cyl(0.016, 0.058, 0.046), _cyl(0.020, 0.008, 0.078),
			{"k": "box", "s": Vector3(0.006, 0.024, 0.006), "o": Transform3D(Basis(), Vector3(0, 0.094, 0))},
			{"k": "box", "s": Vector3(0.018, 0.006, 0.006), "o": Transform3D(Basis(), Vector3(0, 0.097, 0))}]
	return p

func _cyl(r: float, h: float, y: float) -> Dictionary:
	return {"k": "cylinder", "s": Vector3(r, h, 0), "o": Transform3D(Basis(), Vector3(0, y, 0))}

func _ball(r: float, y: float) -> Dictionary:
	return {"k": "ball", "s": Vector3(r, 0, 0), "o": Transform3D(Basis(), Vector3(0, y, 0))}

func _home_layout() -> Dictionary:
	var out := {}
	var back := ["R", "N", "B", "Q", "K", "B", "N", "R"]
	for f in 8:
		var fl := char("a".unicode_at(0) + f)
		out[fl + "1"] = "w" + back[f]; out[fl + "2"] = "wP"
		out[fl + "8"] = "b" + back[f]; out[fl + "7"] = "bP"
	return out

func _build_pieces() -> void:
	var layout := _home_layout()
	var keys := layout.keys(); keys.sort()                  # same build order on every peer ⇒ ids line up
	for sq in keys:
		var kind: String = layout[sq]
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = "chess_" + sq                           # named by its HOME square
		var col := IVORY if kind[0] == "w" else EBONY
		var parts := []
		for pt in _shape(kind.substr(1)): parts.append({"k": pt.k, "s": pt.s, "c": col, "m": "wood", "o": pt.o})
		p.parts = parts
		p.set_meta("chess", kind)
		p.transform = _home_xf(sq, kind)
		add_child(p); Props.register(p)
		pieces[p.prop_id] = {"kind": kind, "home": sq}; _by_id[p.prop_id] = p

func _home_xf(sq: String, kind: String) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, 0.0 if kind[0] == "w" else PI), square_local(sq) + Vector3(0, 0.002, 0))

## where a captured piece goes: a row beside the board on the side nearest `from` (on the table, upright)
func graveyard_spot(from: Vector3) -> Vector3:
	var side: float = 1.0 if to_local(from).x >= 0.0 else -1.0
	var n := 0
	for id in _by_id:
		var l := to_local(_by_id[id].global_position)
		if abs(l.x - side * 0.37) < 0.04 and abs(l.y - TABLE_H) < 0.06: n += 1
	return to_global(Vector3(side * 0.37, TABLE_H, -0.33 + (n % 12) * 0.055))

## AUTHORITY (server / offline): everything home
@rpc("authority", "reliable")
func _cleared() -> void:
	moves.clear(); _occ = _home_by_square(); _pending = {}; _refresh_labels()

func reset() -> void:
	if Net.online() and Net.is_server: _cleared.rpc()
	for id in pieces:
		var p = _by_id[id]
		Props.take_back(p)
		p.transform = _home_xf(pieces[id].home, pieces[id].kind)
		p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.sleeping = false
		Props.snap(p)                                              # followers jump there (no glide, no phantom clatter)
	moves.clear(); _occ = _home_by_square(); _pending = {}; _refresh_labels()

func _home_by_square() -> Dictionary:
	var out := {}
	for id in pieces: out[pieces[id].home] = id
	return out

## The peer that let go of a piece (it owns it) asks: snap? A gentle release over a free square = yes.
func on_drop(p: Node) -> void:
	await get_tree().create_timer(0.3).timeout
	if not is_instance_valid(p) or p.is_picked_up() or p.get("desktop_held"): return
	if p.linear_velocity.length() > SNAP_MAX_SPEED: return
	var sq := square_at(p.global_position)
	if sq == "": return
	var l := to_local(p.global_position)
	if l.y < top_y() - 0.03 or l.y > top_y() + 0.3: return
	for id in _by_id:
		var o = _by_id[id]
		if o != p and square_at(o.global_position) == sq and abs(to_local(o.global_position).y - top_y()) < 0.05: return   # taken
	var kind: String = p.get_meta("chess")
	# keep the facing the player gave it, snapped to the nearest quarter turn; stand it up
	var fwd: Vector3 = (global_transform.basis.inverse() * p.global_transform.basis.z)
	var yaw: float = snappedf(atan2(fwd.x, fwd.z), PI * 0.5)
	p.global_transform = global_transform * Transform3D(Basis(Vector3.UP, yaw), square_local(sq) + Vector3(0, 0.002, 0))
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.sleeping = false
	print("[chess] %s snapped to %s" % [kind, sq])

## ---------- reading the board (every peer, from synced positions) ----------
func _read_board() -> Dictionary:
	var out := {}
	for id in _by_id:
		var p = _by_id[id]
		var l := to_local(p.global_position)
		if abs(l.y - top_y()) > 0.04: continue                    # in the air / knocked over off the surface
		var up: Vector3 = p.global_transform.basis.y
		if up.dot(global_transform.basis.y) < 0.8: continue        # lying on its side: not "on" a square
		var sq := square_at(p.global_position)
		if sq != "": out[sq] = id
	return out

func board() -> Dictionary:
	var out := {}
	for sq in _occ: out[sq] = pieces[_occ[sq]].kind
	return out

func _physics_process(delta: float) -> void:
	_scan_t -= delta
	if _scan_t > 0.0: return
	_scan_t = 0.25
	for id in _by_id:                                               # wait while anything ON the board is held or moving
		var p = _by_id[id]                                          # (a captured piece rolling off on the table doesn't count)
		if square_at(p.global_position) == "" and not (p.is_picked_up() or p.get("desktop_held")): continue
		if p.is_picked_up() or p.get("desktop_held") or p.linear_velocity.length() > 0.05: _pending_t = 0.0; return
	var now := _read_board()
	if now == _occ: _pending_t = 0.0; return
	if now != _pending: _pending = now; _pending_t = 0.0; return
	_pending_t += 0.25
	if _pending_t < 0.5: return
	_log_move(_occ, now); _occ = now; _refresh_labels()

func _log_move(a: Dictionary, b: Dictionary) -> void:
	var left := {}; var arrived := {}
	for sq in a: if not b.has(sq) or b[sq] != a[sq]: left[a[sq]] = sq
	for sq in b: if not a.has(sq) or a[sq] != b[sq]: arrived[b[sq]] = sq
	var text := ""
	for id in arrived:
		var k: String = pieces[id].kind
		if left.has(id):
			var cap: bool = a.has(arrived[id])                     # someone else stood there before
			if not cap and not moves.is_empty() and (moves.back() as String).ends_with("taken off " + arrived[id]):
				moves.pop_back(); cap = true                       # the captured piece was lifted off first
			text = "%s %s%s%s" % [GLYPH[k], left[id], "×" if cap else "→", arrived[id]]
		else:
			text = "%s placed on %s" % [GLYPH[k], arrived[id]]
		break
	if text == "":
		for id in left: text = "%s taken off %s" % [GLYPH[pieces[id].kind], left[id]]; break
	if text == "": return
	moves.append(text)
	if moves.size() > 200: moves = moves.slice(-200)
	print("[chess] ", text)

func _refresh_labels() -> void:
	_log.text = "\n".join(moves.slice(-6)) if not moves.is_empty() else "Chess — pick a piece up and set it on a square"
	var last := moves.back() as String if not moves.is_empty() else ""
	var white_moved := last != "" and GLYPH.values().slice(0, 6).has(last.substr(0, 1))
	_turn.text = "" if last == "" else ("Black to move" if white_moved else "White to move")

## (tests, 10-27 spec §4 "precise small-piece grab"): which piece a REAL XR Tools pickup at `at` would take — its own
## closest-grab choice over the pieces in its 12 cm grab sphere (prop.gd can_pick_up decides who's eligible)
func pick_probe(atv) -> String:
	var at := Vector3(float(atv[0]), float(atv[1]), float(atv[2])) if not (atv is Vector3) else atv as Vector3
	var pk = preload("res://scripts/prop.gd").stand_in_pickup()   # (fix9a-1124) a real-sized hand, not XR Tools' 0.3 m default
	pk.ranged_enable = false; add_child(pk); pk.global_position = at
	pk._object_in_grab_area.clear()
	for id in _by_id:
		var p = _by_id[id]
		if p.grab_dist(at) < pk.grab_distance: pk._object_in_grab_area.append(p)
	var o = pk._get_closest_grab()
	var out: String = o.prop_id if o else ""
	pk.queue_free()
	return out
