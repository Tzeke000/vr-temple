extends Node3D
## EARTH PRACTICE MODE (6C step E0, earthE0-1114, list: none): GREEN GHOST HANDS show the target pose of the move you're
## practising, drawn from the SAME data the recognizer matches against (data/poses/earth.json via pose_recognizer.gd), plus
## a small panel that names the condition that failed (position / fingers / thumb / head height) — RUMBLE's "pose ghost",
## our own build. Placeholder visuals: a palm slab, a finger bar, a thumb nub per hand (green = that hand matches, amber = not).
## Pure client-side; nothing networked. Later the kiosks (E6) reuse ghost_pose() for their demos.
##
## Use: var p = load("res://scripts/earth_practice.gd").new(); p.rig = <rig_xr>; add_child(p); p.set_move("disc")
##      (rig_xr gives camera / palm_l / palm_r; without a rig, call feed(now, head, left, right, floor_y) yourself — tests do).
## Calibration: calibrate(H, S) or calibrate_tpose(...). Until then H = the highest head height seen in the first 2 s
## (standing) and S = 0.875 × H (the RUMBLE recordings' span/head-height ratio is 0.87–0.89) — a T-pose step is E0's TODO.

signal move_fired(ev: Dictionary)

const GREEN := Color(0.25, 1.0, 0.45, 0.45)
const AMBER := Color(1.0, 0.7, 0.2, 0.45)
const SPAN_PER_H := 0.875
const HINT_DROP := 0.45                  ## (7A) the hint panel sits this far BELOW the ghost hands' midpoint (was 0.35 above)
const HINT_HOLD_S := 1.2                 ## (7A) the panel's text holds at least this long (was: every tick)
var _hint_t := -1e9

var rec = null                       ## pose_recognizer.gd instance
var rig: Node = null
var move := "disc"
var mirrored := false                ## practise the mirrored side
var ghosts := {}                     ## side → Node3D
var _mats := {}
var panel: Label3D
var calibrated := false
var _auto_h := 0.0
var _auto_t := 0.0
var last_diag := {}
var fired: Array = []                ## every move fired while practising (newest last)

func _init() -> void:
	rec = load("res://scripts/pose_recognizer.gd").new()

func _ready() -> void:
	for side in ["left", "right"]:
		ghosts[side] = _make_hand(side)
		add_child(ghosts[side])
	panel = Label3D.new(); panel.name = "PracticePanel"; panel.pixel_size = 0.0015; panel.font_size = 32
	TextBoard.board(panel, Color(0.3, 1.0, 0.5), true)       # DK-54: no bare floating words — a hologram backing, drawn on top like its words
	panel.billboard = BaseMaterial3D.BILLBOARD_ENABLED; panel.no_depth_test = true; panel.modulate = Color(0.85, 1.0, 0.9)
	add_child(panel)
	set_move(move)

func calibrate(h: float, s: float) -> void:
	rec.calibrate(h, s); calibrated = true

func calibrate_tpose(head: Transform3D, left: Transform3D, right: Transform3D, floor_y := 0.0) -> void:
	rec.calibrate_tpose(head, left, right, floor_y); calibrated = true

func set_move(m: String, mir := false) -> void:
	if not rec.def.sets.has(m): return
	move = m; mirrored = mir; rec.reset()

## which pose the ghost shows now: the next step of the practised set
func current_pose() -> Array:
	var seq: Array = rec.def.sets[move].seq
	var step: Dictionary = seq[int(rec.state[move].idx)]
	var mir := mirrored
	if str(step.match) == "normal": mir = false
	elif str(step.match) == "mirrored": mir = true
	if move == "sprint": mir = int(rec.state[move].idx) == 1
	return [str(step.pose), mir]

## the ghost transforms for a pose (kiosk demos call this directly)
func ghost_pose(pid: String, mir: bool, head: Transform3D, floor_y := 0.0) -> Dictionary:
	return rec.target_world(pid, mir, head, floor_y)

func _physics_process(_dt: float) -> void:
	if rig == null or not is_instance_valid(rig): return
	var cam = rig.get("camera"); var pl = rig.get("palm_l"); var pr = rig.get("palm_r")
	if cam == null or pl == null or pr == null: return
	feed(Time.get_ticks_msec() / 1000.0, cam.global_transform, pl.global_transform, pr.global_transform, (rig as Node3D).global_position.y)

func feed(now: float, head: Transform3D, left: Transform3D, right: Transform3D, floor_y := 0.0) -> Array:
	if not calibrated:
		_auto_h = maxf(_auto_h, head.origin.y - floor_y)
		if _auto_t == 0.0: _auto_t = now
		rec.calibrate(_auto_h, _auto_h * SPAN_PER_H)
		if now - _auto_t > 2.0: calibrated = true
	var cp := current_pose()
	var rd: Dictionary = rec.read(head, left, right, floor_y)
	last_diag = rec.diagnose(rd, cp[0], cp[1])
	var evs: Array = rec.tick_read(now, rd)
	for e in evs: fired.append(e); move_fired.emit(e)
	_show(head, floor_y, now)
	return evs

## (tf7b-1116) `now` = feed's clock (the game passes the wall clock, tests their own): the text hold reads THAT, not the wall
## clock behind the caller's back — a test feeding 10.0 … 11.25 read the 10.0 text forever (earth_pose_unit U10e/U10g)
func _show(head: Transform3D, floor_y: float, now: float) -> void:
	var cp := current_pose()
	var g := ghost_pose(cp[0], cp[1], head, floor_y)
	for side in ["left", "right"]:
		(ghosts[side] as Node3D).global_transform = g[side]
		(_mats[side] as StandardMaterial3D).albedo_color = GREEN if last_diag.get(side, {}).get("ok", false) else AMBER
	# (7A, Zeke 21:3x: the hint sat in his face and flickered) LOWER: under the hands (≥ 0.45 m over the floor), and LONGER: the
	# text changes at most every HINT_HOLD_S, and a failing line stays up HINT_HOLD_S after the hands move on
	var mid: Vector3 = (g.left.origin + g.right.origin) * 0.5
	panel.global_position = Vector3(mid.x, maxf(mid.y - HINT_DROP, floor_y + 0.45), mid.z)
	var txt := panel_text()
	if txt != panel.text and now - _hint_t >= HINT_HOLD_S:
		_hint_t = now; panel.text = txt; TextBoard.refit(panel)   # re-fit NOW (the backing's own check is ~4×/s: a stale board in between — earth_temple_unit T7)

## the failed-condition panel ("Disc · step 2/2 base→disc · L fingers 52° (max 41)")
func panel_text() -> String:
	var cp := current_pose()
	var seq: Array = rec.def.sets[move].seq
	var lines := ["%s%s · step %d/%d: %s" % [move.capitalize(), " (mirrored)" if cp[1] else "", int(rec.state[move].idx) + 1, seq.size(), cp[0]]]
	if last_diag.is_empty(): return lines[0]
	if not last_diag.head.ok: lines.append("head height off by %d cm (stand straight)" % int(last_diag.head.err_m * 100.0))
	for side in ["left", "right"]:
		var d: Dictionary = last_diag[side]; var t: Dictionary = rec.target_hand(cp[0], side, cp[1])
		var bad := []
		if not d.pos_ok: bad.append("%d cm off (max %d)" % [int(d.err_m * 100.0), int(t.r * 100.0)])
		if not d.fing_ok: bad.append("fingers %d° (max %d)" % [int(d.fing_deg), int(t.cone_deg)])
		if not d.thumb_ok: bad.append("thumb %d° (max %d)" % [int(d.thumb_deg), int(t.cone_deg)])
		lines.append(("L " if side == "left" else "R ") + ("✓" if bad.is_empty() else ", ".join(bad)))
	if not fired.is_empty(): lines.append("last: " + str(fired[-1].move))
	var ec = Net.powers.get("earth") if Net.get("powers") != null else null          # (7A) the server's last NO, in words
	if ec != null and not (ec.last_refusal as Dictionary).is_empty() and Time.get_ticks_msec() / 1000.0 - float(ec.last_refusal.t) < 4.0:
		lines.append("✗ " + str(ec.last_refusal.say))
	return "\n".join(lines)

func _make_hand(side: String) -> Node3D:
	var m := ghost_material(AMBER)
	_mats[side] = m
	return ghost_hand(rec, side, m)

## (earthE6-1114) THE ghost material + THE ghost hand shape, shared with the earth mini temple's kiosk demos (one look)
static func ghost_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c; m.no_depth_test = false; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## a ghost hand for `side`: palm slab + finger bar + thumb nub, oriented by the pose data's hand axes (r = a pose_recognizer).
## merged = ONE mesh (1 draw: the kiosks show 34 of them), else three boxes (practice mode).
static func ghost_hand(r, side: String, m: Material, merged := false) -> Node3D:
	var root := Node3D.new(); root.name = "Ghost_" + side
	var fa: Vector3 = r._v3(r.axes.get("fingers", [0, 0, -1])); var ta: Vector3 = r._v3(r.axes.get("thumb", [0, 1, 0]))
	# palm slab: long along the fingers, wide along the thumb, thin through the palm
	var bas := Basis(ta.cross(-fa).normalized(), ta, -fa)          # local Y = thumb side, −Z = fingers
	var parts := [[Vector3(0.025, 0.085, 0.10), Vector3.ZERO], [Vector3(0.02, 0.07, 0.09), fa * 0.095],
		[Vector3(0.02, 0.025, 0.06), ta * 0.055 + fa * 0.02]]
	if merged:
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p in parts:
			var b := BoxMesh.new(); b.size = p[0]; st.append_from(b, 0, Transform3D(bas, p[1]))
		var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = m; mi.name = "Hand"
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		return root
	for p in parts:
		var bx := _box(p[0], m); bx.transform = Transform3D(bas, p[1]); root.add_child(bx)
	return root

static func _box(size: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; b.material = m; mi.mesh = b
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
