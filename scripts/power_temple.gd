extends Node3D
## A POWER MINI TEMPLE — the ELEMENT-NEUTRAL court (6C water W9, water9-1114, list: none). Extracted from earthE6's
## earth_temple.gd (earthE6-1114 / kiosktext-1114, NOT on this branch's base) so every power's mini temple is the SAME module:
## one court (walls + columns + gate as one repeated bay, a paving slab, an inlay ring), and ONE station module stamped once per
## move along the inside of three walls — a stone plinth with a hologram text board, a stone figure whose GREEN GHOST HANDS loop
## the move, and a glowing "try it" pad. Subclasses say WHAT the stations are; this file says how a station is built + laid out.
##
## LAND NOTE: earth_temple.gd (earthE6) still carries its own copy of this code. When both land, earth_temple.gd should become
## `extends "res://scripts/power_temple.gd"` keeping only its recognizer demo (key_world / rest_world) + earth_practice pads —
## the layout() / _build_court() / _build_station() / pad / merge code below is earthE6's, byte-for-byte where it could be.
##
## Subclass contract (override):
##   element() -> {id, title, welcome, ring_color, ring_mat, kinds: [order], tints: {kind: Color}, site: Vector3,
##                 sign_color, welcome_color, board_width, board_align (HORIZONTAL_ALIGNMENT_*)}
## Per station the base keeps st.hands / st.fig_head = figure 0's (earth's API), st.figs_hands / st.fig_heads = every figure's.
##   station_defs() -> [{move, kind, name, desc, how, figures (1|2), …}]   (one per move — the data file's order)
##   station_keys(st) -> [key, …]   any shape; the base reads it only through key_hold(k) + key_world(st, k, fi)
##   key_hold(k) -> s  (default k.hold) · key_world(st, k, fi) -> {left, right} WORLD (default: k.figs[fi] figure-local × feet)
##   make_hand(side) -> Node3D  (default: ghost_hand()) · board_text(st) -> String
##   _station_extra(st)      — anything more on one station (water: the controller diagram)
##   _stations_built()       — once after every station (merge what _station_extra collected into ONE court draw)
##   _demo_tick(st, t)       — per-frame extras while a demo runs (water: animated presses)
##   _pad_enter(st, rig) / _pad_leave(st) / _pad_poll(st, rig) — what the try-it pad does
## NOTHING here is networked: every peer builds the same static court; demos animate only within DEMO_M of the local player.

const SPACING := 2.6                     ## m between stations along a wall
const WALL_H := 2.4
const WALL_T := 0.4
const GATE_W := 8.0                      ## the open entrance in the front wall (local +Z, toward the big temple)
const GATE_H := 3.6
const MIN_W := 21.0                      ## court inner width (x) / depth (z) at 17 moves; more moves ⇒ longer walls
const MIN_D := 19.5
const KIOSK := Vector3(0.9, 1.05, 0.35)  ## the stone plinth (w, h, d)
const KIOSK_IN := 0.45
const KIOSK_X := -0.7                    ## the plinth + its board sit LEFT of the figure (seen from the pad): the figure never hides the words
const FIG_IN := 1.0                      ## the stone figure's feet, in from the wall
const FIG_X := 0.25
const FIG2_DX := 0.75                    ## a 2-figure station (co-op): the 2nd figure stands this far right of the 1st
const PAD_IN := 2.75                     ## the try-it pad centre, in from the wall (1.6 m in front of the figure)
const CORNER_GAP := 1.8
const PAD_R := 0.5
const PAD_LEAVE := 0.85
const FIG_H := 1.62
const BOARD_Y := 1.62
const DEMO_M := 12.0
const VIS_M := 28.0
const WELCOME_X := -2.8
const WELCOME_IN := 2.4
const MOVE_T := 0.35                     ## between two keys (smoothstep — slow in, slow out)
const PAD_WORDS := "STAND HERE\nTO PRACTISE"   ## (7A W3, Zeke 21:49 "the pads aren't obvious") lies on every pad's floor
const PAD_GLOW_A := Vector2(0.10, 0.32)  ## the pad's inner glow alpha: it breathes between these while you're near and off it
const PAD_GLOW_HZ := 0.6
const GHOST := Color(0.25, 1.0, 0.45, 0.45)   ## = earth_practice.GREEN (one ghost look across the temples)

var stations: Array = []
var W := MIN_W
var D := MIN_D
var pad_move := ""                       ## the station whose pad the local player stands on ("" = none)
var pad_hits := {}                       ## move → clean casts on its pad this visit
var demo_on := true                      ## (tests) false ⇒ demos are posed only by pose_demo_at()
var auto_pads := true                    ## (tests) false ⇒ the pads are driven only by pad_step()
var _poll := 0.0
var _mat_hand: StandardMaterial3D
var _el := {}

# ---------------------------------------------------------------- the subclass contract (defaults)
func element() -> Dictionary: return {}
func station_defs() -> Array: return []
func station_keys(_st: Dictionary) -> Array: return []
func key_hold(k) -> float: return float(k.hold)
func make_hand(side: String) -> Node3D: return ghost_hand(side, _mat_hand)
func board_text(st: Dictionary) -> String:
	return "%s\n%s · %s\n\nHOW: %s\n\nTry it: stand on the pad." % [str(st.name).to_upper(), str(st.kind).capitalize(), st.desc, how_text(st)]

## (deskearth8f-1122, 8F, list DK-8F-D; spec desktop_8f §6 "Teaching") the HOW line for THIS client's rig: a DESKTOP visitor
## reads the station's `desk` line with their OWN keys (Keybinds.fill: %bend_left% → "Left click"), a VR visitor the `how`.
## Boards are built per client, so each player reads their own. The figure still demos the VR pose — the desktop hands play it too.
static func how_text(st: Dictionary) -> String:
	if is_desktop() and str(st.get("desk", "")) != "": return Keybinds.fill(str(st.desk))
	return str(st.get("how", ""))
## the line under the HOW (fire / water: "YOUR controllers below") — a desktop visitor has no controllers
static func note_text(st: Dictionary) -> String:
	if is_desktop() and str(st.get("desk", "")) != "": return "The figure shows the VR move; your keys make your hands do the same."
	return str(st.get("board_note", ""))
static var test_rig_kind := ""                  ## (tests) "desktop" / "vr" overrides the local rig
static func is_desktop() -> bool:
	if test_rig_kind != "": return test_rig_kind == "desktop"
	var ml = Engine.get_main_loop()
	var net = ml.root.get_node_or_null("Net") if ml is SceneTree else null
	return net != null and net.has_method("_rig_kind") and str(net._rig_kind()) == "desktop"
func _station_extra(_st: Dictionary) -> void: pass
func _stations_built() -> void: pass     ## (rb8d-1121) once, after every station: merge per-station extras into court batches
func _demo_tick(_st: Dictionary, _t: float) -> void: pass
func _pad_enter(_st: Dictionary, _rig: Node) -> void: pass
func _pad_leave(_st: Dictionary) -> void: pass
func _pad_poll(_st: Dictionary, _rig: Node) -> void: pass

# ---------------------------------------------------------------- layout (earthE6's, unchanged)
## the station slots for n moves (court-local, facing INTO the court): left wall (front → back), back wall (left → right),
## right wall (back → front). Returns {w, d, slots: [Transform3D]} — the court grows if n outgrows 17.
static func layout(n: int, min_w := MIN_W, min_d := MIN_D) -> Dictionary:
	var side := int(ceil(n * 5.0 / 17.0))
	var back := n - 2 * side
	var w := maxf(min_w, back * SPACING + 2.4)
	var d := maxf(min_d, PAD_IN + CORNER_GAP + (side - 1) * SPACING + 3.0)
	var slots := []
	var z0 := -d * 0.5 + PAD_IN + CORNER_GAP
	for i in side:
		var z := z0 + (side - 1 - i) * SPACING
		slots.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-w * 0.5, 0, z)))
	for i in back:
		var x := (i - (back - 1) * 0.5) * SPACING
		slots.append(Transform3D(Basis(), Vector3(x, 0, -d * 0.5)))
	for i in side:
		var z := z0 + i * SPACING
		slots.append(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(w * 0.5, 0, z)))
	return {"w": w, "d": d, "slots": slots}

## a court's world transform: at `site`, its gate (local +Z) facing the big temple's centre (the origin)
static func site_xf_at(site: Vector3) -> Transform3D:
	var l := TempleSite.local(site)   # (tmove9d-1127) the gate faces the BIG temple's centre, wherever it stands
	return Transform3D(Basis(Vector3.UP, atan2(-l.x, -l.z)), site)

## is a world point inside a court at `site` (its min size w × d + margin)?
static func contains_at(site: Vector3, p: Vector3, margin := 1.0, w := MIN_W, d := MIN_D) -> bool:
	var l := site_xf_at(site).affine_inverse() * p
	return absf(l.x) < w * 0.5 + WALL_T + margin and absf(l.z) < d * 0.5 + WALL_T + margin

## the stations' kind order: the element's kinds first (in order), anything unknown last
static func order_by_kind(defs: Array, kinds: Array) -> Array:
	var out := []
	for k in kinds:
		for d in defs: if str(d.get("kind", "")) == k: out.append(d)
	for d in defs: if not out.has(d): out.append(d)
	return out

## (fb8b-cross-1120, DK-D8-48) SECTIONS — like the earth temple, in TEACHING order: element() may give
## sections: [{id, name}, …] (each station's data names its "section"): the stations go round the walls section by section
## (basics → modifying → special), each section's name on the wall above its first station. The section COOP_SECTION (the
## two-player moves) gets its OWN little area: the front wall's inside, either side of the gate (coop_slots), never the walls.
## No sections (earth) ⇒ exactly the old kind order + layout.
const COOP_SECTION := "coop"
const SECTION_Y := WALL_H + 0.42         ## a section's name over the wall, this high
const COOP_X0 := GATE_W * 0.5 + 1.25     ## the co-op area starts this far right of the court's centre line (past the gate column)

static func order_by_section(defs: Array, sections: Array) -> Array:
	var out := []
	for sc in sections:
		for d in defs: if str(d.get("section", "")) == str(sc.id): out.append(d)
	for d in defs: if not out.has(d): out.append(d)
	return out

## the co-op area's slots (court-local): the FRONT wall's inside, facing back into the court — right of the gate first, then
## left of it (past the welcome stand). n ≤ 4 at the minimum court width.
static func coop_slots(n: int, w: float, d: float) -> Array:
	var out := []
	var xs := []
	var x := COOP_X0 + 0.9
	while x <= w * 0.5 - 1.6 and xs.size() < n: xs.append(x); x += SPACING + FIG2_DX
	x = -(COOP_X0 + 0.9 + 1.4)
	while x >= -w * 0.5 + 1.6 and xs.size() < n: xs.append(x); x -= SPACING + FIG2_DX
	for xi in xs: out.append(Transform3D(Basis(Vector3.UP, PI), Vector3(float(xi), 0, d * 0.5)))
	return out

# ---------------------------------------------------------------- build
func _ready() -> void:
	_el = element()
	transform = site_xf_at(_el.site)
	_mat_hand = ghost_material(GHOST)
	var sections: Array = _el.get("sections", [])
	var defs := order_by_kind(station_defs(), _el.get("kinds", []))
	if not sections.is_empty(): defs = order_by_section(defs, sections)
	var coop_defs := defs.filter(func(d): return str(d.get("section", "")) == COOP_SECTION) if not sections.is_empty() else []
	var wall_defs := defs.filter(func(d): return not coop_defs.has(d))
	var mw: float = _el.get("min_w", MIN_W); var md: float = _el.get("min_d", MIN_D)   # (statues9c) a court may be bigger than MIN (water)
	var lay := layout(wall_defs.size(), mw, md)
	W = lay.w; D = lay.d
	var cslots := coop_slots(coop_defs.size(), W, D)
	if cslots.size() < coop_defs.size():                                  # no room in front: they go round the walls after all
		wall_defs.append_array(coop_defs.slice(cslots.size())); coop_defs = coop_defs.slice(0, cslots.size())
		lay = layout(wall_defs.size(), mw, md); W = lay.w; D = lay.d; cslots = coop_slots(coop_defs.size(), W, D)
	defs = wall_defs + coop_defs
	var slots: Array = (lay.slots as Array) + cslots
	_back_extent = 0.0                                     # (temple9) the back-wall stations' |x| reach (plinth + figure), for the doorways
	for sl in lay.slots:
		var o: Vector3 = (sl as Transform3D).origin
		if absf(o.z + D * 0.5) < 0.01: _back_extent = maxf(_back_extent, absf(o.x) + absf(KIOSK_X) + KIOSK.x * 0.5 + 0.35)
	_build_court()
	var plinths := []; var figs := []
	for i in defs.size():
		var st: Dictionary = (defs[i] as Dictionary).duplicate(true)
		st.xf = slots[i]; st.t = 0.0
		st.keys = station_keys(st)
		_build_station(st, plinths, figs)
		stations.append(st)
	_build_pad_batches()
	_build_hand_batches()
	_stations_built()
	if not sections.is_empty(): _section_signs(sections)
	_merge_into_walls("Plinths", plinths)
	var fm := MeshInstance3D.new(); fm.mesh = figure_mesh(figs); fm.material_override = figure_material(); fm.name = "Figures"
	add_child(fm)
	for st in stations: pose_demo_at(st, 0.0)

## each section's name on the wall over its FIRST station (the co-op area's over its first front slot)
var section_signs := {}                  ## section id -> Label3D (tests)
func _section_signs(sections: Array) -> void:
	for sc in sections:
		for st in stations:
			if str(st.get("section", "")) != str(sc.id): continue
			var xf: Transform3D = st.xf
			var lb := _label(str(sc.get("name", sc.id)), 64, 0.0035, xf * Vector3(0.0, SECTION_Y, 0.05),
				_el.get("sign_color", Color(0.75, 0.92, 1.0)), 0.0, Color(), xf.basis)
			lb.name = "Section_" + str(sc.id); lb.visibility_range_end = VIS_M * 1.5
			section_signs[str(sc.id)] = lb
			break

func _build_court() -> void:
	# (temple9-1123, DK-9-T) the element's own materials (element_mats.gd: earth dirt/stone matte, fire skyrite metal, water sea-glass)
	var em: Dictionary = load("res://scripts/element_mats.gd").mats(str(_el.get("id", "")))
	var wall_m: Material = em.wall
	var floor_m: Material = em.floor
	var fl := _block(Vector3(W + 2.0 * WALL_T, 0.02, D + 2.0 * WALL_T), Vector3(0, -0.01, 0), floor_m, "Floor")
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 3.0; cm.bottom_radius = 3.0; cm.height = 0.01
	cm.radial_segments = 48; ring.mesh = cm; ring.position = Vector3(0, 0.005, 0.5); ring.name = str(_el.get("id", "power")).capitalize() + "Ring"
	ring.material_override = _el.get("ring_mat", PBR.mat("travertine", 1.5, _el.get("ring_color", Color(0.5, 0.5, 0.5))))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Solid.decor(ring); add_child(ring)
	var parts := []
	var hw := W * 0.5 + WALL_T * 0.5; var hd := D * 0.5 + WALL_T * 0.5
	if merged_gym():
		# (temple9-1123, DK-9-T, Zeke VR 11-22 22:11 "the temple and the gym … need to be ONE COMBINED thing") the back wall keeps
		# its middle (the back stations stand against it) and opens a DOORWAY at each back corner into the walled passage to the
		# gym (temple_gym.gd builds the passage + opens its own front wall onto it)
		var d0: float = back_door_x()[0]; var d1: float = back_door_x()[1]
		parts.append([Vector3(2.0 * d0, WALL_H, WALL_T), Vector3(0, WALL_H * 0.5, -hd)])
		for sx in [-1.0, 1.0]:
			var ow: float = hw + WALL_T * 0.5 - d1
			parts.append([Vector3(ow, WALL_H, WALL_T), Vector3(sx * (d1 + ow * 0.5), WALL_H * 0.5, -hd)])
	else:
		parts.append([Vector3(W + 2.0 * WALL_T, WALL_H, WALL_T), Vector3(0, WALL_H * 0.5, -hd)])
	parts.append([Vector3(WALL_T, WALL_H, D), Vector3(-hw, WALL_H * 0.5, 0)])
	parts.append([Vector3(WALL_T, WALL_H, D), Vector3(hw, WALL_H * 0.5, 0)])
	var stub := (W + 2.0 * WALL_T - GATE_W) * 0.5 - 0.6
	for sx in [-1.0, 1.0]:
		parts.append([Vector3(stub, WALL_H, WALL_T), Vector3(sx * (GATE_W * 0.5 + 0.6 + stub * 0.5), WALL_H * 0.5, hd)])
		parts.append([Vector3(0.9, GATE_H, 0.9), Vector3(sx * (GATE_W * 0.5 + 0.45), GATE_H * 0.5, hd)])
	parts.append([Vector3(GATE_W + 1.8, 0.55, 0.9), Vector3(0, GATE_H + 0.275, hd)])
	for cx in [-1.0, 1.0]:
		for cz in [-1.0, 1.0]:
			parts.append([Vector3(0.7, WALL_H + 0.5, 0.7), Vector3(cx * hw, (WALL_H + 0.5) * 0.5, cz * hd)])
	_merge_boxes("Walls", parts, wall_m, true)
	var sign := _label(str(_el.get("title", "TEMPLE")), 96, 0.004, Vector3(0, GATE_H + 0.28, hd + 0.47), _el.get("sign_color", Color(0.75, 0.92, 1.0)), 0.0, Color(), Basis(), get_node("Walls"))
	sign.name = "GateSign"
	var tints: Dictionary = _el.get("tints", {})
	var hello := _label(str(_el.get("welcome", "")), 30, 0.0012, Vector3(WELCOME_X, 1.75, hd - WELCOME_IN), _el.get("welcome_color", Color(0.9, 0.97, 1.0)), 820.0,
		tints.values()[0] if not tints.is_empty() else Color(0.3, 0.9, 1.0))
	_block(Vector3(1.1, 1.05, 0.35), Vector3(WELCOME_X, 0.525, hd - WELCOME_IN - 0.25), wall_m, "WelcomeStand")
	hello.name = "WelcomeBoard"

## (temple9-1123) does this court open onto its gym (one combined temple)? the element says so, IRIS_NO_TEMPLE_GYM=1 keeps it shut
func merged_gym() -> bool:
	return bool(_el.get("gym", false)) and OS.get_environment("IRIS_NO_TEMPLE_GYM") != "1"
const DOOR_W := 2.0                      ## (temple9) each back-corner doorway's width (at most) …
const DOOR_MIN := 1.1                    ## … never narrower than this (a body + elbows)
const DOOR_IN := 0.15                    ## its outer edge this far in from the side wall's inner face
var _back_extent := 0.0
## the back doorways' |x| span [inner edge, outer edge] (court-local; one each side) — clear of every back-wall station
## the visitor's way from the court's middle to a court-local point (court-local waypoints; the water temple walks ROUND its fountain)
func walk_to(to: Vector3) -> Array: return [Vector3.ZERO, to]

## the walk from the court's middle out through the back doorway on side sx (court-local): TG12 sweeps it on to the gym, statues keep off it
func back_walk(sx: float) -> Array:
	var dx: float = (back_door_x()[0] + back_door_x()[1]) * 0.5
	return [Vector3(0, 0, -3.5), Vector3(sx * (dx - 2.25), 0, -D * 0.5 + 3.4), Vector3(sx * dx, 0, -D * 0.5 + 2.2), Vector3(sx * dx, 0, -D * 0.5 - 1.0)]

func back_door_x() -> Array:
	var x1 := W * 0.5 - DOOR_IN
	return [maxf(x1 - DOOR_W, minf(_back_extent + 0.2, x1 - DOOR_MIN)), x1]

## a stone figure (legs, hips, torso, neck, head — no arms: the ghost hands ARE its hands) at f0 facing basis fb
static func figure_parts(f0: Vector3, fb: Basis) -> Array:
	return [[Vector3(0.3, 0.86, 0.18), f0 + Vector3(0, 0.43, 0), fb], [Vector3(0.36, 0.56, 0.2), f0 + Vector3(0, 1.14, 0), fb],
		[Vector3(0.1, 0.1, 0.1), f0 + Vector3(0, 1.45, 0), fb], [Vector3(0.2, 0.24, 0.22), f0 + Vector3(0, FIG_H - 0.04, 0), fb]]

## (statfix8d-1121, DK-8D-1, Zeke 11-22 "the model for the statues shouldn't change") THE ONE FIGURE BUILDER: every court
## station's figures AND every teaching statue (teaching_statues.gd) are this mesh of figure_parts() in this material —
## unit/teaching_statues_unit S4 holds a statue figure vertex-for-vertex to a court figure
static func figure_material() -> Material: return PBR.mat("marble", 1.0, Color(0.72, 0.68, 0.62))
static func figure_mesh(parts: Array) -> ArrayMesh:          ## parts = figure_parts(…) of every figure, appended
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		var b := BoxMesh.new(); b.size = p[0]
		stl.append_from(b, 0, Transform3D(p[2] if p.size() > 2 else Basis(), p[1]))
	MeshTangents.gen(stl, "power_temple.figure_mesh")
	return stl.commit()

## (solid9-1123, DK-9-S) THE FIGURE'S COLLIDERS = its drawn parts: one box per figure_parts() box (legs, torso, neck, head), in
## the same frames — the old single 0.4 × FIG_H box stood ~5–20 cm proud of the legs/neck/head (a hand stopped in thin air round
## every station figure + teaching statue). Shared by both (one builder ⇒ they can't drift). GUARD: solid_audit S2.
static func figure_shapes(f0: Vector3, fb: Basis) -> Array:
	var out := []
	for p in figure_parts(f0, fb):
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = p[0]; cs.shape = bs
		cs.transform = Transform3D(p[2] if p.size() > 2 else Basis(), p[1]); out.append(cs)
	return out

## the station's figure origins (court-local feet) — 1 or 2 (a co-op move: two figures side by side, facing each other a little)
static func figure_feet(xf: Transform3D, n: int) -> Array:
	if n <= 1: return [xf * Vector3(FIG_X, 0, FIG_IN)]
	return [xf * Vector3(FIG_X - FIG2_DX * 0.5, 0, FIG_IN), xf * Vector3(FIG_X + FIG2_DX * 0.5, 0, FIG_IN)]

func _build_station(st: Dictionary, plinths: Array, figs: Array) -> void:
	var xf: Transform3D = st.xf
	var col: Color = (_el.get("tints", {}) as Dictionary).get(st.kind, Color.WHITE)
	plinths.append([KIOSK, xf * Vector3(KIOSK_X - (0.35 if int(st.get("figures", 1)) > 1 else 0.0), KIOSK.y * 0.5, KIOSK_IN), xf.basis])
	var fb := xf.basis * Basis(Vector3.UP, PI)
	st.fig_heads = []
	var feet := figure_feet(xf, int(st.get("figures", 1)))
	for f0 in feet:
		figs.append_array(figure_parts(f0, fb))
		st.fig_heads.append(Transform3D(fb, f0 + Vector3(0, FIG_H, 0)))
	st.fig_head = st.fig_heads[0]
	st.floor_y = 0.0
	var bx := KIOSK_X - (0.35 if feet.size() > 1 else 0.0)
	var lb := _label(board_text(st), 30, 0.0014, xf * Vector3(bx, BOARD_Y, KIOSK_IN - 0.05), Color(0.95, 1.0, 0.95), float(_el.get("board_width", 760.0)), col, xf.basis)
	lb.name = "Board_" + str(st.move); lb.visibility_range_end = VIS_M
	st.board = lb
	st.figs_hands = []                                                # per figure: {left, right}; st.hands = figure 0's
	for fi in feet.size():
		var hs := {}
		for side in ["left", "right"]:
			var h := make_hand(side)
			h.name = ("Demo_%s_%s" % [st.move, side]) if fi == 0 else ("Demo_%s_%d_%s" % [st.move, fi, side])
			if h is GeometryInstance3D: (h as GeometryInstance3D).visibility_range_end = VIS_M
			for c in h.get_children(): if c is GeometryInstance3D: (c as GeometryInstance3D).visibility_range_end = VIS_M
			add_child(h); hs[side] = h
		st.figs_hands.append(hs)
	st.hands = st.figs_hands[0]
	# (rb8d-1121, DK-8D-3) the pad ring + its glow are INSTANCES of the court's two pad MultiMeshes (1 draw each for every
	# station, was 2 per station — 34 of the earth gate's draws); per-station look rides the instance colour (pad_tint/_glow_a)
	st.pad_i = stations.size()
	st.pad_col = col.darkened(0.2); st.pad_glow_col = Color(col.r, col.g, col.b, PAD_GLOW_A.y)
	st.pad_xf = Transform3D(xf.basis, xf * Vector3(0, 0.0, PAD_IN))
	_pad_marks(st, xf, col)
	st.pad = xf * Vector3(0, 0.0, PAD_IN)
	var sb := StaticBody3D.new(); sb.name = "FigureBody_" + str(st.move)
	for f0 in feet:
		for cs in figure_shapes(f0, fb): sb.add_child(cs)              # (solid9-1123) the drawn boxes, not one bounding box
	add_child(sb)
	_station_extra(st)

# ---------------------------------------------------------------- the ghost hand (one merged mesh = 1 draw)
static func ghost_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## a ghost hand: palm slab + finger bar + thumb nub. Hand-local frame: −Z = fingers, +Y = the BACK of the hand (palm faces −Y),
## +X = the thumb side for a RIGHT hand (−X for a left). One merged mesh (1 draw).
static func ghost_hand(side: String, m: Material) -> MeshInstance3D:
	var sx := 1.0 if side == "right" else -1.0
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in [[Vector3(0.085, 0.025, 0.10), Vector3.ZERO], [Vector3(0.07, 0.02, 0.09), Vector3(0, 0, -0.095)],
			[Vector3(0.025, 0.02, 0.06), Vector3(sx * 0.055, 0, -0.02)]]:
		var b := BoxMesh.new(); b.size = p[0]; stl.append_from(b, 0, Transform3D(Basis(), p[1]))
	var mi := MeshInstance3D.new(); mi.mesh = stl.commit(); mi.material_override = m; mi.name = "Ghost_" + side
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

# ---------------------------------------------------------------- the demo (keys → ghost hands)
## a loop's length: every key's hold + a MOVE_T glide to the next (dict keys {hold}; subclasses with other shapes: loop_length)
static func keys_length(keys: Array) -> float:
	var t := 0.0
	for k in keys: t += float(k.hold) + MOVE_T
	return t
func loop_length(keys: Array) -> float:
	var t := 0.0
	for k in keys: t += key_hold(k) + MOVE_T
	return t

## figure fi's hands for key k, WORLD (default: dict keys with figure-local {left, right} per figure in k.figs)
func key_world(st: Dictionary, k, fi: int) -> Dictionary:
	var head: Transform3D = global_transform * (st.fig_heads[fi] as Transform3D)
	var feet := Transform3D(head.basis, head.origin - head.basis.y * FIG_H)
	var hs: Dictionary = k.figs[fi]
	return {"left": feet * (hs.left as Transform3D), "right": feet * (hs.right as Transform3D)}

## pose every figure of a station at time t of its loop (smoothstep between keys). Returns [{left, right} per figure] (world).
func pose_demo_all(st: Dictionary, t: float) -> Array:
	var keys: Array = st.keys
	var out := []
	if keys.is_empty(): return out
	t = fposmod(t, loop_length(keys))
	for fi in (st.figs_hands as Array).size():
		var hands := {}
		var acc := 0.0
		for i in keys.size():
			var a = keys[i]; var b = keys[(i + 1) % keys.size()]
			if t < acc + key_hold(a): hands = key_world(st, a, fi); break
			acc += key_hold(a)
			if t < acc + MOVE_T:
				var u := smoothstep(0.0, 1.0, (t - acc) / MOVE_T)
				var wa := key_world(st, a, fi); var wb := key_world(st, b, fi)
				for side in ["left", "right"]: hands[side] = (wa[side] as Transform3D).interpolate_with(wb[side], u)
				break
			acc += MOVE_T
		for side in ["left", "right"]:
			if hands.has(side): (st.figs_hands[fi][side] as Node3D).global_transform = hands[side]
		out.append(hands)
	sync_hands(st)
	_demo_tick(st, t)
	return out

## figure 0's hands at t (earth's API)
func pose_demo_at(st: Dictionary, t: float) -> Dictionary:
	var all := pose_demo_all(st, t)
	return all[0] if not all.is_empty() else {}

## (7A W3) every pad says what it is: a glowing disc inside the ring + PAD_WORDS lying on the floor, readable as you walk up
## to the figure (text "up" points at the wall). Both are decor (no collision); the words hide while you stand on the pad.
func _pad_marks(st: Dictionary, xf: Transform3D, _col: Color) -> void:
	# the words' SURFACE: a per-pad anchor carrying the glow disc's exact shape as a geometry-only stand-in (drawn by the
	# PadGlows MultiMesh, not by this node — layers 0 = in no camera's cull mask, so it costs no draw) so TextBoard's
	# mounted() audit still checks the words against THIS pad's disc, not the whole court's batch
	var glow := MeshInstance3D.new(); glow.mesh = _glow_mesh(); glow.layers = 0
	glow.position = xf * Vector3(0, 0.004, PAD_IN); glow.name = "PadGlow_" + str(st.move)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Solid.decor(glow); add_child(glow)
	st.pad_glow = glow
	var w := Label3D.new(); w.name = "PadWords_" + str(st.move); w.text = PAD_WORDS
	w.font_size = 40; w.pixel_size = 0.0028; w.outline_size = 8; w.outline_modulate = Color(0, 0, 0, 0.8)
	w.modulate = Color(1, 1, 1, 0.95); w.double_sided = false; w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w.shaded = false; w.no_depth_test = false; w.visibility_range_end = VIS_M
	w.transform = Transform3D(xf.basis * Basis(Vector3.RIGHT, -PI * 0.5), xf * Vector3(0, 0.012, PAD_IN))   # flat, face up
	add_child(w)
	# (t7a-tests-1116) the words are PRINTED ON the glow disc they lie on — mounted, not bare (textfit X1 caught 37 bare pad labels)
	TextBoard.mounted(w, glow)
	st.pad_words = w
	w.layers = 0             # (rb8d-1121) this Label3D is the words' place + state (tests, textfit); the PadWords batch draws them

## the pads' look this frame: words hidden on the pad I stand on; the glow breathes on pads near me (steady when far: no work)
func _pad_marks_tick(st: Dictionary, close: bool) -> void:
	if st.get("pad_words") is Label3D:
		var show := pad_move != str(st.move)
		if (st.pad_words as Label3D).visible != show: (st.pad_words as Label3D).visible = show; sync_words(st)
	if not close: return
	var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * TAU * PAD_GLOW_HZ)
	var on := pad_move == str(st.move)
	pad_glow_alpha(st, PAD_GLOW_A.y if on else lerpf(PAD_GLOW_A.x, PAD_GLOW_A.y, k))

# ---------------------------------------------------------------- the pads, batched (rb8d-1121, DK-8D-3)
## every station's pad ring = ONE MultiMesh draw ("Pads"), every glow disc = ONE ("PadGlows"). The per-station colour (kind tint,
## the success flash) and the glow's breathing alpha are the instance colours. Built once after the stations.
var pads_mm: MultiMeshInstance3D
var glows_mm: MultiMeshInstance3D
static var _glow_m: CylinderMesh
static func _glow_mesh() -> CylinderMesh:
	if _glow_m == null:
		_glow_m = CylinderMesh.new(); _glow_m.top_radius = PAD_R - 0.06; _glow_m.bottom_radius = PAD_R - 0.06
		_glow_m.height = 0.004; _glow_m.radial_segments = 32; _glow_m.rings = 1
	return _glow_m

func _build_pad_batches() -> void:
	var tm := TorusMesh.new(); tm.inner_radius = PAD_R - 0.06; tm.outer_radius = PAD_R; tm.rings = 32; tm.ring_segments = 6
	var pm := StandardMaterial3D.new(); pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; pm.vertex_color_use_as_albedo = true
	var gm := StandardMaterial3D.new(); gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; gm.vertex_color_use_as_albedo = true
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.vertex_color_is_srgb = true; gm.vertex_color_is_srgb = true      # the instance colours are the old albedo_colors (sRGB)
	pads_mm = _pad_batch("Pads", tm, pm, Basis.from_scale(Vector3(1, 0.08, 1)), 0.006, "pad_col")
	glows_mm = _pad_batch("PadGlows", _glow_mesh(), gm, Basis(), 0.004, "pad_glow_col")
	for st in stations: st.pad_node = pads_mm
	_build_word_batches()

## (rb8d-1121) EVERY pad's floor words are the same PAD_WORDS: ONE TextMesh drawn per pad by a MultiMesh ("PadWords") + its dark
## drop-shadow copy just under it ("PadWordsShade", the Label3D's black outline's job: contrast on the glowing disc) — 2 draws for
## the court, was 2 per pad (text + outline). The per-pad Label3D stays (layers 0) as the words' place + visibility; the
## instance follows it (sync_words), zero-scale while I stand on that pad.
var words_mm: MultiMeshInstance3D
var words_shade_mm: MultiMeshInstance3D
func _build_word_batches() -> void:
	var w0 = stations[0].get("pad_words") if not stations.is_empty() else null
	if not (w0 is Label3D): return
	var tm := TextMesh.new(); tm.text = (w0 as Label3D).text; tm.font_size = (w0 as Label3D).font_size
	tm.pixel_size = (w0 as Label3D).pixel_size; tm.depth = 0.0; tm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tm.vertical_alignment = (w0 as Label3D).vertical_alignment; tm.curve_step = 1.0
	var fm := StandardMaterial3D.new(); fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; fm.albedo_color = (w0 as Label3D).modulate
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; fm.render_priority = 2
	var sm := StandardMaterial3D.new(); sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; sm.albedo_color = (w0 as Label3D).outline_modulate
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; sm.render_priority = 1
	words_mm = _word_batch("PadWords", tm, fm)
	words_shade_mm = _word_batch("PadWordsShade", tm, sm)
	for st in stations: sync_words(st)

func _word_batch(nm: String, tm: TextMesh, m: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = tm; mm.instance_count = stations.size()
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = m; mi.name = nm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS_M + maxf(W, D) * 0.5
	Solid.decor(mi); add_child(mi)
	return mi

## a pad's drawn words = its Label3D now (court-local; zero scale while hidden). The shade lies 3 mm under the words.
func sync_words(st: Dictionary) -> void:
	if words_mm == null or not (st.get("pad_words") is Label3D): return
	var w: Label3D = st.pad_words
	var xf := w.transform if w.visible else Transform3D(Basis.from_scale(Vector3.ZERO), w.position)
	mm_xf(words_mm, int(st.pad_i), xf)
	var d: float = w.outline_size * w.pixel_size * 0.35                 # a drop shadow ≈ the outline's width, down-right in the words' plane
	mm_xf(words_shade_mm, int(st.pad_i), Transform3D(xf.basis, xf.origin + xf.basis * Vector3(d, -d, 0.0) - Vector3(0, 0.003, 0)))

func _pad_batch(nm: String, mesh: Mesh, m: Material, scl: Basis, y: float, col_key: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = mesh
	mm.instance_count = stations.size()
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = m; mi.name = nm
	for st in stations:
		var pxf: Transform3D = st.pad_xf
		mm_xf(mi, int(st.pad_i), Transform3D(pxf.basis * scl, pxf.origin + Vector3(0, y, 0)))
		mm_col(mi, int(st.pad_i), st[col_key])
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS_M + maxf(W, D) * 0.5
	Solid.decor(mi); add_child(mi)
	return mi

# ---------------------------------------------------------------- the ghost hands, batched (rb8d-1121, DK-8D-3)
## every demo hand of the court = an instance of ONE MultiMesh per hand-mesh shape (left / right; earth's hand is a Node3D with
## a "Hand" child): 2 draws for the whole court, was 2 per figure (36 of the earth gate's draws — the gate stands within
## DEMO_M of most pads, so they all showed). The per-station hand NODES stay exactly as they were (their transform IS the
## pose; tests + subclasses read them); their own geometry only stops drawing (layers 0) and its instance follows it —
## sync_hands(st) after every pose / show / hide. A hidden hand's instance is a zero-scale transform.
var hand_batches := {}                   ## shape key → MultiMeshInstance3D
static func _hand_geoms(h: Node3D) -> Array:
	var out := []
	var stack: Array = [h]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null: out.append(n)
		for c in n.get_children(): stack.append(c)
	return out

func _build_hand_batches() -> void:
	var groups := {}                     # key → [MeshInstance3D …]
	for st in stations:
		st.hand_slots = []
		for hs in st.figs_hands:
			for side in ["left", "right"]:
				var h: Node3D = hs[side]
				for g in _hand_geoms(h): groups.get_or_add(side + "|" + str(h.get_path_to(g)), []).append(g)
	var box := AABB(Vector3(-W * 0.5 - 1.0, -1.0, -D * 0.5 - 1.0), Vector3(W + 2.0, WALL_H + 2.0, D + 2.0))   # court-local
	for key in groups:
		var gs: Array = groups[key]
		var g0: MeshInstance3D = gs[0]
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = g0.mesh
		mm.instance_count = gs.size(); mm.custom_aabb = box
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.name = "DemoHands_" + str(key).replace("|", "_").replace("/", "_").replace(".", "")
		mi.material_override = g0.material_override if g0.material_override != null else g0.get_active_material(0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS_M + maxf(W, D) * 0.5
		Solid.decor(mi); add_child(mi)
		hand_batches[key] = mi
		for i in gs.size():
			var g: MeshInstance3D = gs[i]
			g.layers = 0                   # the node keeps its pose; its instance draws it
			g.set_meta("hand_slot", [mi, i])
	for st in stations:
		for hs in st.figs_hands:
			for side in ["left", "right"]:
				for g in _hand_geoms(hs[side]): (st.hand_slots as Array).append(g)
		sync_hands(st)

## this station's hand instances = its hand nodes now (zero scale when hidden)
func sync_hands(st: Dictionary) -> void:
	if not st.has("hand_slots") or not is_inside_tree(): return
	var inv := global_transform.affine_inverse()
	for g in st.hand_slots:
		var sl: Array = (g as Node).get_meta("hand_slot")
		var xf := inv * (g as Node3D).global_transform if (g as Node3D).is_visible_in_tree() else Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
		mm_xf(sl[0], int(sl[1]), xf)

## (tests) a hand node's drawn instance transform, court-local (Transform3D() if unbatched)
func hand_instance_xf(g: Node3D) -> Transform3D:
	for d in _hand_geoms(g):
		var sl: Array = d.get_meta("hand_slot", [])
		if not sl.is_empty(): return mm_xf_of(sl[0], int(sl[1]))
	return Transform3D()

## a pad ring's colour now (the kind tint, or the success flash)
func pad_tint(st: Dictionary, c: Color) -> void:
	if pads_mm != null: mm_col(pads_mm, int(st.pad_i), c)
func pad_color(st: Dictionary) -> Color:
	return mm_col_of(pads_mm, int(st.pad_i)) if pads_mm != null else Color()
## a glow disc's alpha now (its breathing)
func pad_glow_alpha(st: Dictionary, a: float) -> void:
	if glows_mm == null: return
	var c: Color = st.pad_glow_col; c.a = a
	mm_col(glows_mm, int(st.pad_i), c)
func pad_glow_color(st: Dictionary) -> Color:
	return mm_col_of(glows_mm, int(st.pad_i)) if glows_mm != null else Color()

## a batch instance's transform / colour, with a CPU MIRROR (as TextBatch: a headless RenderingServer can't read a MultiMesh back,
## so tests + pad_color() read the mirror; the MultiMesh gets the same value)
static func mm_xf(mi: MultiMeshInstance3D, i: int, xf: Transform3D) -> void:
	mi.multimesh.set_instance_transform(i, xf)
	var a: Array = mi.get_meta("xf", []); if a.size() < mi.multimesh.instance_count: a.resize(mi.multimesh.instance_count)
	a[i] = xf; mi.set_meta("xf", a)
static func mm_col(mi: MultiMeshInstance3D, i: int, c: Color) -> void:
	mi.multimesh.set_instance_color(i, c)
	var a: Array = mi.get_meta("col", []); if a.size() < mi.multimesh.instance_count: a.resize(mi.multimesh.instance_count)
	a[i] = c; mi.set_meta("col", a)
static func mm_xf_of(mi: MultiMeshInstance3D, i: int) -> Transform3D:
	var a: Array = mi.get_meta("xf", [])
	return a[i] if i < a.size() and a[i] is Transform3D else Transform3D()
static func mm_col_of(mi: MultiMeshInstance3D, i: int) -> Color:
	var a: Array = mi.get_meta("col", [])
	return a[i] if i < a.size() and a[i] is Color else Color()
## the green success flash on a station's pad (0.4 s), then back to its kind tint
func pad_flash(st: Dictionary) -> void:
	pad_tint(st, Color(0.6, 1.0, 0.6))
	if is_inside_tree():
		get_tree().create_timer(0.4).timeout.connect(func(): if is_instance_valid(pads_mm): pad_tint(st, st.pad_col))

# ---------------------------------------------------------------- live: demos near me + the pads
func _process(dt: float) -> void:
	var me := _local_player()
	_poll -= dt
	for st in stations:
		var close := me != null and (me as Node3D).global_position.distance_to(to_global(st.pad)) < DEMO_M
		var shown := close or not demo_on
		var flip := false
		for hs in st.figs_hands:
			for side in ["left", "right"]:
				if (hs[side] as Node3D).visible != shown: (hs[side] as Node3D).visible = shown; flip = true
		_pad_marks_tick(st, close)
		if close and demo_on:
			st.t += dt; pose_demo_at(st, st.t)              # (poses + syncs this station's hand instances)
		elif flip: sync_hands(st)
	if _poll <= 0.0 and auto_pads:
		_poll = 0.1
		if me != null: pad_step((me as Node3D).global_position, me)
		elif pad_move != "": stop_pad()

func _local_player() -> Node:
	var w = Net.world if Net else null
	var p = w.get("player") if w else null
	return p if p is Node3D and is_instance_valid(p) else null

func station(move: String) -> Dictionary:
	for st in stations: if st.move == move: return st
	return {}

func pad_at(p: Vector3, r := PAD_R) -> Dictionary:
	for st in stations:
		var c := to_global(st.pad)
		if Vector2(p.x - c.x, p.z - c.z).length() < r and absf(p.y - c.y) < 1.2: return st
	return {}

## one pad check for a player at world point p (tests pass rig = null)
func pad_step(p: Vector3, rig: Node) -> void:
	if pad_move != "":
		var cur := station(pad_move)
		var c := to_global(cur.pad)
		if Vector2(p.x - c.x, p.z - c.z).length() < PAD_LEAVE:
			_pad_poll(cur, rig); return
		stop_pad()
	var st := pad_at(p)
	if st.is_empty(): return
	pad_move = str(st.move)
	_pad_enter(st, rig)

func stop_pad() -> void:
	if pad_move == "": return
	var st := station(pad_move)
	pad_move = ""
	if not st.is_empty(): _pad_leave(st)

## a clean cast on the current pad: count it, flash the pad, click
func pad_success(move: String) -> void:
	pad_hits[move] = int(pad_hits.get(move, 0)) + 1
	Haptics.click()
	var st := station(move)
	if st.is_empty(): return
	pad_flash(st)

# ---------------------------------------------------------------- build helpers (earthE6's)
func _label(txt: String, fs: int, px: float, at: Vector3, c: Color, width: float, tint := Color(0.3, 0.9, 1.0), basis := Basis(), mount: Node3D = null) -> Label3D:
	var l := Label3D.new(); if mount: TextBoard.mounted(l, mount)
	if mount == null: TextBoard.board(l, tint)
	l.text = txt; l.font_size = fs; l.pixel_size = px; l.position = at; l.modulate = c
	# (rb8d-1121, DK-8D-3) words on a HOLO BOARD get no outline: a 70 % black outline on the board's dark panel adds nothing you
	# can see, and an outline is a 2nd draw per label (17 boards = 17 draws at the earth gate). Mounted words (the gate sign on
	# the sandstone) keep theirs.
	l.outline_size = 0 if mount == null else 6; l.outline_modulate = Color(0, 0, 0, 0.7); l.double_sided = false
	if width > 0.0: l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.width = width
	l.horizontal_alignment = int(_el.get("board_align", HORIZONTAL_ALIGNMENT_CENTER)) if width > 0.0 else HORIZONTAL_ALIGNMENT_CENTER
	l.basis = basis
	add_child(l)
	return l

func _block(size: Vector3, at: Vector3, m: Material, nm: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b; mi.position = at
	mi.material_override = m; mi.name = nm; add_child(mi); Solid.box(mi)
	return mi

func _merge_boxes(nm: String, parts: Array, m: Material, solid: bool) -> MeshInstance3D:
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sb: StaticBody3D = null
	if solid: sb = StaticBody3D.new(); sb.name = nm + "Body"
	for p in parts:
		var b := BoxMesh.new(); b.size = p[0]
		var bas: Basis = p[2] if p.size() > 2 else Basis()
		stl.append_from(b, 0, Transform3D(bas, p[1]))
		if solid:
			var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = p[0]; cs.shape = sh
			cs.transform = Transform3D(bas, p[1]); sb.add_child(cs)
	MeshTangents.gen(stl, "power_temple._merge_boxes:" + nm)
	var mi := MeshInstance3D.new(); mi.mesh = stl.commit(); mi.material_override = m; mi.name = nm
	add_child(mi)
	if sb: mi.add_child(sb)
	return mi

## (rb8d-1121, DK-8D-3) the plinths are the walls' stone: their boxes join the Walls mesh (one draw + one shadow caster for both,
## was 2 + 2 cascades — the earth gate's RB3 shadow ceiling); their colliders stay their own body ("PlinthsBody")
func _merge_into_walls(nm: String, parts: Array) -> void:
	var walls: MeshInstance3D = get_node("Walls")
	var stl := SurfaceTool.new(); stl.create_from(walls.mesh, 0)
	var sb := StaticBody3D.new(); sb.name = nm + "Body"
	for p in parts:
		var b := BoxMesh.new(); b.size = p[0]
		var bas: Basis = p[2] if p.size() > 2 else Basis()
		stl.append_from(b, 0, Transform3D(bas, p[1]))
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = p[0]; cs.shape = sh
		cs.transform = Transform3D(bas, p[1]); sb.add_child(cs)
	MeshTangents.gen(stl, "power_temple._merge_into_walls:" + nm)
	walls.mesh = stl.commit()
	walls.add_child(sb)

func _merge(nm: String, parts: Array, m: Material) -> MeshInstance3D:
	return _merge_boxes(nm, parts, m, true)

func describe() -> Dictionary:
	return {"at": [global_position.x, global_position.y, global_position.z], "w": W, "d": D,
		"stations": stations.map(func(s): return s.move), "pad": pad_move, "hits": pad_hits,
		"sections": stations.map(func(s): return str(s.get("section", "")))}
