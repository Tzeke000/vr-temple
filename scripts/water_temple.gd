extends "res://scripts/power_temple.gd"
## THE WATER MINI TEMPLE (6C water W9, water9-1114, list: none — Zeke 11-13: "a MINI TEMPLE per power around the big temple;
## a kiosk explains EVERY move; gesture moves get a shown demo"). The SAME station module as the earth temple (power_temple.gd,
## extracted from earthE6): a plinth + hologram board, a stone figure whose green ghost hands loop the move (a MIRROR: copy it),
## and a try-it pad — stamped once per move from ONE data file, data/temples/water.json (12 stations: pool add, draw, scoop +
## throw, punch shot, dump, jet, icicle, ice ball, co-op mega (two figures), blizzard, pillar, skating).
##
## Water moves are BUTTON-AND-MOTION moves, so each station also has a CONTROLLER DIAGRAM on its plinth: a left + right
## controller whose trigger / grip / upper face button (Y / B) / stick light up IN TIME with the figure. The press timeline is
## written as expressions over the code's OWN constants (InputArbiter.ORDER_WIN_S, TAP_MAX_S, DT_GAP_S, CHORD_S,
## WaterPower.GEN_HOLD_S, ICE_CHARGE_S …): change a constant and the demo, the diagram and the board's numbers all follow.
## unit/water_temple_unit drives the REAL InputArbiter with every station's own presses and the move's arbiter event must
## come out (trig_then_grip for a jet, double_tap_hold for ice, the B+Y chord for skating, …) — the hint can't drift.
##
## The try-it pad: standing on it watches MY rig's water_events (power_web_vr) for that station's move (pillar: a new pillar in
## ice_streams) — a clean cast flashes the pad + a haptic click. Nothing networked.
##
## Site: SITE in the yard's SOUTH-WEST, outside the colonnade (the earth temple's mirror across the gallery), gate facing the
## big temple. nettest watertemple proves it clear (no collider / visible mesh / grass of anyone else in the footprint; a swept
## + a REAL walk to every pad). IRIS_NO_WATER_TEMPLE=1 leaves it out (A/B).

const InputArbiter := preload("res://scripts/input_arbiter.gd")
const WaterPower := preload("res://scripts/water_power.gd")
const DATA := "res://data/temples/water.json"
const SITE := TempleSite.AT + Vector3(-34.0, 0.0, 30.0)
## (statues9c-1127, Zeke 11-27 "if they don't fit, make the temple a little bigger") the court's inner size: 2 m DEEPER than MIN.
## (statwall9d-1127) with the statues against the walls MIN would fit all 5 too, but only with 3 on the back wall beside the
## doorways; at +2 m all 5 stand on the side walls' open front stretches (teaching_statues_unit S6/S6b/S6d)
const COURT_W := MIN_W
const COURT_D := MIN_D + 2.0
## is a world point inside this court (+ margin)? — world.gd keeps the yard's scatter out
static func contains(p: Vector3, margin := 1.0) -> bool: return contains_at(SITE, p, margin, COURT_W, COURT_D)
const EARTH_SITE := TempleSite.AT + Vector3(34.0, 0.0, 30.0)  ## earthE6's earth_temple.SITE (not on this branch): the two courts must never overlap
const DIAG_M := 7.0                           ## the controller diagrams' buttons are drawn within this
const DIAG_SCALE := 1.8                       ## the diagram is a 1.8× model (stills 1: life-size read as specks from the pad)
const TINTS := {"water": Color(0.35, 0.7, 1.0), "ice": Color(0.7, 0.95, 1.0), "movement": Color(0.4, 1.0, 0.85)}
const PRESS_ON := Color(0.35, 1.0, 0.5)
const PRESS_OFF := Color(0.16, 0.2, 0.24)

var def := {}
var _diag_on: StandardMaterial3D
var _diag_off: StandardMaterial3D
const TentPowerT := preload("res://scripts/tentacle_power.gd")   ## (8B DK-D8-52) the water whip's numbers (its board text)
var _pad_last_tent = null                     ## (8B DK-D8-52) the newest rig tent_event already seen (a "tent:" station)
var _pad_last = null                          ## the newest rig water_event already seen (the list is a 200-long ring: track by identity)
var _pad_pillars := {}

## the constants a station's expressions may name — read from the code, never copied
static func constants() -> Dictionary:
	return {"ORDER_WIN_S": InputArbiter.ORDER_WIN_S, "CHORD_S": InputArbiter.CHORD_S, "TAP_MAX_S": InputArbiter.TAP_MAX_S,
		"DT_GAP_S": InputArbiter.DT_GAP_S, "DT_HOLD_S": InputArbiter.DT_HOLD_S, "TRIG_RELEASE_HOLD_S": InputArbiter.TRIG_RELEASE_HOLD_S,
		"GEN_HOLD_S": WaterPower.GEN_HOLD_S, "DRAW_RANGE_M": WaterPower.DRAW_RANGE_M, "SCOOP_U": WaterPower.SCOOP_U,
		"DUMP_SYNC_S": WaterPower.DUMP_SYNC_S, "ICE_1": float(WaterPower.ICE_CHARGE_S[1]), "ICE_2": float(WaterPower.ICE_CHARGE_S[2]),
		"ICE_4": float(WaterPower.ICE_CHARGE_S[4]), "DISMISS_S": TentPowerT.DISMISS_S}   # (8B DK-D8-52) the whip station

static func load_def(path := DATA) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}

## evaluate an expression over constants() + extra vars (K0, K1, …). Pushes an error + returns NAN on a bad one (tests catch it)
static func ev(expr, extra := {}) -> float:
	if expr is float or expr is int: return float(expr)
	var vars := constants(); vars.merge(extra)
	var e := Expression.new()
	if e.parse(str(expr), PackedStringArray(vars.keys())) != OK: push_error("water_temple: bad expression '%s'" % expr); return NAN
	var v = e.execute(vars.values(), null, false)
	if e.has_execute_failed() or not (v is float or v is int): push_error("water_temple: can't evaluate '%s'" % expr); return NAN
	return float(v)

## '%NAME%' in board text → that constant's value (so the words carry the code's numbers)
static func fill(txt: String) -> String:
	var c := constants()
	for k in c: txt = txt.replace("%" + k + "%", ("%.2f" % c[k]).rstrip("0").rstrip("."))
	return txt

## a station's key holds → seconds, and the key start times K0..Kn
static func key_times(st_def: Dictionary) -> Dictionary:
	var holds := []; var starts := {}; var t := 0.0
	for i in (st_def.keys as Array).size():
		starts["K%d" % i] = t
		var h := ev(st_def.keys[i].hold); holds.append(h); t += h + MOVE_T
	return {"holds": holds, "K": starts, "length": t}

## the press timeline: [{hand: "l"|"r", btn, t0, t1}] in seconds of the loop
static func press_times(st_def: Dictionary) -> Array:
	var K: Dictionary = key_times(st_def).K
	var out := []
	for p in st_def.get("presses", []):
		var t0 := ev(p.at, K); out.append({"hand": str(p.hand), "btn": str(p.btn), "t0": t0, "t1": t0 + ev(p["for"], K)})
	return out

## is a button of a hand held at loop time t?
static func held(presses: Array, hand: String, btn: String, t: float) -> bool:
	for p in presses:
		if p.hand == hand and p.btn == btn and t >= float(p.t0) and t < float(p.t1): return true
	return false

## a hand pose [x, y, z, palm] in the VISITOR's frame → a hand Transform3D (visitor frame). Hand-local: −Y = palm, −Z = fingers.
static func palm_axes(palm: String, side: String) -> Array:
	var inward := Vector3(-1, 0, 0) if side == "r" else Vector3(1, 0, 0)
	match palm:
		"up": return [Vector3.UP, Vector3(0, 0, 1)]
		"down", "fist": return [Vector3.DOWN, Vector3(0, 0, 1)]
		"fwd": return [Vector3(0, 0, 1), Vector3.UP]
		"floor": return [Vector3(0, -1, 0.6).normalized(), Vector3(0, 0.6, 1).normalized()]
		"in": return [inward, Vector3(0, 0, 1)]
		_: return [inward, Vector3.DOWN]                                 # "side": arms hanging
static func hand_xf(h: Array, side: String) -> Transform3D:
	var ax := palm_axes(str(h[3]), side)
	var y: Vector3 = -(ax[0] as Vector3); var z: Vector3 = -(ax[1] as Vector3)
	return Transform3D(Basis(y.cross(z).normalized(), y, z).orthonormalized(), Vector3(float(h[0]), float(h[1]), float(h[2])))

## visitor frame → the figure's feet frame, as a MIRROR: the figure faces you (its −Z toward you), so your right (+x) is its
## −x, your forward (+z, toward it) is its +z… reaching toward you (−z of its frame is toward you ⇒ visitor z → −z)
const MIRROR := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
static func to_figure(t: Transform3D) -> Transform3D:
	return Transform3D(MIRROR * t.basis, MIRROR * t.origin)

# ---------------------------------------------------------------- (7A §4, list: 7A) THE REAL POOL
## Zeke 20:51/20:52: "is that blue circle in the middle it? I don't know" · "an actual puddle … object water" — the court's blue
## inlay ring was PAINT. Now the court's centre holds a real ROUND POOL: a stone curb + a water surface that IS open water
## (fountain_water.gd → group water_body, Water.surface_at): draws from it never run dry (draw_open = an infinite source),
## props float in it, a stream joins it, my bot lists it by name (rig_iris water_near). The painted ring is hidden.
const FountainWater := preload("res://scripts/fountain_water.gd")
const PoolFx := preload("res://scripts/water_fx.gd")
const POOL_R := 2.2                    ## the water's radius (inside the curb)
const CURB_W := 0.35
const CURB_H := 0.18                   ## a step-over curb (the court stays walkable — pad walks may cross it); the surface 5 cm under its top
const POOL_AT := Vector3(0, 0, 0.5)    ## = the old ring's centre
var pool_body: Node3D = null

func _ready() -> void:
	super()
	var ring := get_node_or_null("WaterRing")
	if ring: (ring as Node3D).visible = false
	_build_pool()
	gym = TempleGym.attach(self, "water")   # (temples8d-1121, DK-8D-3) the practice gym behind the court: pools on every level

const TempleGym := preload("res://scripts/temple_gym.gd")
var gym: Node3D = null                     ## (temples8d-1121) the practice gym (temple_gym.gd)
var fountain: Node3D = null             ## (fb8b-cross DK-D8-49) the freezing fountain (temple_fountain.gd)
func _build_pool() -> void:
	var stone := PBR.mat("sandstone", 1.5, Color(0.7, 0.62, 0.52))
	var parts := []
	var segs := 20
	for i in segs:                                                # the curb: 20 blocks round the rim (merged, one collider each)
		var a := TAU * (i + 0.5) / segs
		var c := Vector3(cos(a), 0, sin(a)) * (POOL_R + CURB_W * 0.5)
		var len := TAU * (POOL_R + CURB_W) / segs + 0.02
		parts.append([Vector3(CURB_W, CURB_H, len), POOL_AT + c + Vector3(0, CURB_H * 0.5, 0), Basis(Vector3.UP, -a)])
	_merge_boxes("PoolCurb", parts, stone, true)
	var fw := Node3D.new(); fw.set_script(FountainWater); fw.name = "WaterTemplePool"
	fw.set_meta("label", "water temple pool (infinite water source)")
	fw.radius = POOL_R
	add_child(fw)
	fw.position = POOL_AT + Vector3(0, CURB_H - 0.05 - FountainWater.LEVEL, 0)   # the surface 5 cm under the curb top
	var water := MeshInstance3D.new(); water.name = "PoolWater"; Solid.non_solid(water, "the pool's water (you wade/reach in; its curb + bed are the colliders)")
	var cm := CylinderMesh.new(); cm.top_radius = POOL_R; cm.bottom_radius = POOL_R; cm.height = CURB_H - 0.05; cm.radial_segments = 40
	water.mesh = cm; water.material_override = PoolFx.pool_surface_material()   # (lk7a) deep, drifting, fresnel — not a flat tint
	water.position = POOL_AT + Vector3(0, (CURB_H - 0.05) * 0.5, 0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	pool_body = fw
	# (fb8b-cross-1120, DK-D8-49) the CENTREPIECE: a freezing fountain rising out of the pool (the pool itself stays liquid)
	var ff := Node3D.new(); ff.set_script(load("res://scripts/temple_fountain.gd")); ff.name = "FreezingFountain"
	add_child(ff); ff.position = POOL_AT + Vector3(0, 0.02, 0)
	fountain = ff

# ---------------------------------------------------------------- the power_temple contract
func board_text(st: Dictionary) -> String:
	return "%s\n%s · %s\n\nHOW: %s\n%s\nTry it: stand on the pad." % [str(st.name).to_upper(), str(st.kind).capitalize(), st.desc, how_text(st), note_text(st)]   # (deskearth8f) desktop: the desk line

func element() -> Dictionary:
	def = load_def()
	return {"id": "water", "title": str(def.get("title", "WATER TEMPLE")), "site": SITE, "gym": true, "min_w": COURT_W, "min_d": COURT_D, "kinds": def.get("kinds", []), "sections": def.get("sections", []),   # (fb8b-cross DK-D8-48)
		"tints": TINTS, "ring_color": Color(0.2, 0.45, 0.75), "sign_color": Color(0.75, 0.92, 1.0), "welcome_color": Color(0.9, 0.97, 1.0),
		"board_width": 640.0, "board_align": HORIZONTAL_ALIGNMENT_CENTER,   # (centred: kiosktext's LEFT-anchor/frame fix isn't on this base)
		"welcome": "WATER + ICE — every move, shown and practised\n\nEach stone figure loops one move: copy it like a MIRROR.\n" +
			"The controllers on each plinth light up the buttons IN TIME with the figure (left / right = YOUR hands).\n" +
			"Stand on a pad to practise (VR, with the Water power on): it flashes when you do the move."}

func station_defs() -> Array:
	var out := []
	for s in def.get("stations", []):
		var d: Dictionary = (s as Dictionary).duplicate(true)
		d.desc = fill(str(d.get("desc", ""))); d.how = fill(str(d.get("how", "")))
		if d.has("desk"): d.desk = fill(str(d.desk))                    # (deskearth8f) the desktop line: the same %CONST%s
		d.name = str(d.get("name", str(d.move).capitalize())); d.figures = int(d.get("figures", 1))
		d.src = s
		d.board_note = "Below: YOUR left + right controllers — lit = pressed, in time with the figure."
		out.append(d)
	return out

func station_keys(st: Dictionary) -> Array:
	var kt := key_times(st.src)
	st.presses = press_times(st.src)
	var keys := []
	for i in (st.src.keys as Array).size():
		var k: Dictionary = st.src.keys[i]
		var figs := []
		var src_figs: Array = k.figs if k.has("figs") else [{"l": k.l, "r": k.r}]
		for f in src_figs:
			# the figure's mesh LEFT hand mirrors the visitor's RIGHT
			figs.append({"left": to_figure(hand_xf(f.r, "r")), "right": to_figure(hand_xf(f.l, "l"))})
		keys.append({"hold": kt.holds[i], "figs": figs})
	return keys

var _btn_parts := []                     ## (solid9-1123) the diagram buttons, court-local [size, Transform3D]
var _ctrl_parts := []                    ## (rb8d-1121) every station's controller bodies, court-local [size, Transform3D]
## (rb8d-1121) after every station: the controller bodies of the whole court as one merged mesh (1 draw)
func _stations_built() -> void:
	if _ctrl_parts.is_empty(): return
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in _ctrl_parts:
		var bm := BoxMesh.new(); bm.size = p[0]; stl.append_from(bm, 0, p[1])
	var body := MeshInstance3D.new(); body.mesh = stl.commit(); body.name = "Controllers"; body.visibility_range_end = VIS_M + maxf(W, D) * 0.5
	var bmat := StandardMaterial3D.new(); bmat.albedo_color = Color(0.08, 0.09, 0.1); body.material_override = bmat
	add_child(body)
	add_child(Solid.boxes(_ctrl_parts + _btn_parts, "ControllersBody"))   # (solid9-1123, DK-9-S) the diagrams are SOLID as drawn

## the controller diagram on the plinth's top (seen from the pad: L on the left, R on the right) + the pool for pool moves
func _station_extra(st: Dictionary) -> void:
	if _diag_on == null:
		_diag_on = StandardMaterial3D.new(); _diag_on.albedo_color = PRESS_ON; _diag_on.emission_enabled = true; _diag_on.emission = PRESS_ON; _diag_on.emission_energy_multiplier = 2.0
		_diag_off = StandardMaterial3D.new(); _diag_off.albedo_color = PRESS_OFF; _diag_off.roughness = 0.6
	var xf: Transform3D = st.xf
	var bx := KIOSK_X - (0.35 if int(st.figures) > 1 else 0.0)
	var top := xf * Vector3(bx, KIOSK.y + 0.005, KIOSK_IN + 0.02)      # plinth top, court-local
	var tilt := xf.basis * Basis(Vector3.RIGHT, deg_to_rad(-20.0))     # leaned toward whoever stands on the pad
	var root := Node3D.new(); root.name = "Diagram_" + str(st.move)
	var dsb: Basis = tilt.scaled(Vector3.ONE * DIAG_SCALE)
	top += Vector3.UP * Solid.rest_lift([[Vector3(0.075, 0.03, 0.15), Vector3(-0.2, 0.015, 0.0)], [Vector3(0.075, 0.03, 0.15), Vector3(0.2, 0.015, 0.0)]], dsb)   # (fix9a3-1124) the lean's near edge sat 4.6 cm INSIDE the plinth: rest it ON the top
	root.transform = Transform3D(dsb, top); add_child(root)
	st.diag = {}
	var bodies := []
	for hand in ["l", "r"]:
		var cx := -0.2 if hand == "l" else 0.2
		bodies.append([Vector3(0.075, 0.03, 0.15), Vector3(cx, 0.015, 0.0)])            # the controller's body (lying, nose away from you)
		var parts := {"trigger": [Vector3(0.035, 0.02, 0.03), Vector3(cx, 0.045, -0.07)],
			"grip": [Vector3(0.022, 0.025, 0.07), Vector3(cx + (0.05 if hand == "l" else -0.05), 0.02, 0.02)],
			"face": [Vector3(0.026, 0.02, 0.026), Vector3(cx + (-0.018 if hand == "l" else 0.018), 0.04, 0.035)],
			"stick": [Vector3(0.022, 0.03, 0.022), Vector3(cx + (0.018 if hand == "l" else -0.018), 0.045, -0.015)]}
		for btn in parts:
			var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = parts[btn][0]; mi.mesh = b
			mi.position = parts[btn][1]; mi.material_override = _diag_off; mi.name = "%s_%s" % [hand, btn]
			mi.visibility_range_end = DIAG_M; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi); st.diag["%s_%s" % [hand, btn]] = mi
			_btn_parts.append([parts[btn][0], root.transform * Transform3D(Basis(), parts[btn][1])])   # (solid9-1123) solid as drawn
	# (rb8d-1121, DK-8D-3) the controller BODIES of every station = ONE court mesh ("Controllers", built in _stations_built):
	# they never move or change, and were 1 draw per station (own material each) out to VIS_M
	for p in bodies: _ctrl_parts.append([p[0], root.transform * Transform3D(Basis(), p[1])])
	# (no L/R letters on the controllers: flat on a plinth they read as streaks from the pad — stills r2/r3; the board says it)
	if bool(st.src.get("pool", false)):                               # the floating pool in front of the figure's chest
		var pool := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.11; sm.height = 0.22; sm.radial_segments = 16; sm.rings = 8
		pool.mesh = sm; pool.name = "Pool_" + str(st.move)
		var head: Transform3D = st.fig_heads[0]
		var feet := Transform3D(head.basis, head.origin - head.basis.y * FIG_H)
		pool.position = feet * (MIRROR * Vector3(0.0, 1.13, 0.33))
		var pm := StandardMaterial3D.new(); pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; pm.albedo_color = Color(0.25, 0.55, 1.0, 0.45)
		pm.roughness = 0.05; pm.metallic_specular = 0.8; pool.material_override = pm; pool.visibility_range_end = DEMO_M
		pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(pool)

## the diagram lights the buttons the demo's presses hold at time t
func _demo_tick(st: Dictionary, t: float) -> void:
	if not st.has("diag"): return
	for k in st.diag:
		var parts := str(k).split("_")
		var on := held(st.presses, parts[0], parts[1], t)
		var mi: MeshInstance3D = st.diag[k]
		var want: Material = _diag_on if on else _diag_off
		if mi.material_override != want: mi.material_override = want
		if parts[1] == "stick": mi.rotation.x = -0.45 if on else 0.0   # the stick pushed forward

## which buttons are lit right now (tests / stills)
func lit(st: Dictionary) -> Array:
	var out := []
	for k in st.get("diag", {}): if (st.diag[k] as MeshInstance3D).material_override == _diag_on: out.append(k)
	out.sort()
	return out

# ---------------------------------------------------------------- the try-it pad: watch MY rig's water events
func _rig_pv(rig: Node) -> Node:
	if rig == null: return null
	var pv := rig.get_node_or_null("PowerWebVR")
	return pv if pv != null else rig.find_child("PowerWebVR", true, false)

func _pad_enter(st: Dictionary, rig: Node) -> void:
	var pv := _rig_pv(rig)
	_pad_last = (pv.water_events as Array).back() if pv != null and pv.get("water_events") is Array and not (pv.water_events as Array).is_empty() else null
	_pad_pillars = _pillars().duplicate()
	_pad_last_tent = (pv.tent_events as Array).back() if pv != null and pv.get("tent_events") is Array and not (pv.tent_events as Array).is_empty() else null

func _pad_leave(_st: Dictionary) -> void:
	_pad_last = null; _pad_pillars = {}; _pad_last_tent = null

func _pillars() -> Dictionary:
	var ist = Net.powers.get("ice_streams") if Net and Net.get("powers") else null
	return ist.pillars if ist != null and ist.get("pillars") is Dictionary else {}

func _pad_poll(st: Dictionary, rig: Node) -> void:
	var want: Array = st.src.get("ev", [])
	if want.has("pillar:new"):
		var now := _pillars()
		for pid in now:
			if not _pad_pillars.has(pid): _pad_pillars[pid] = true; pad_success(str(st.move))
		return
	var pv := _rig_pv(rig)
	if want.any(func(w): return str(w).begins_with("tent:")):             # (8B DK-D8-52) the WATER WHIP: the rig's tentacle events
		if pv == null or not (pv.get("tent_events") is Array) or (pv.tent_events as Array).is_empty(): return
		var tev: Array = pv.tent_events
		var f0 := 0
		if _pad_last_tent != null:
			f0 = tev.size()
			for i in range(tev.size() - 1, -1, -1):
				if is_same(tev[i], _pad_last_tent): f0 = i + 1; break
			if f0 == tev.size() and not is_same(tev.back(), _pad_last_tent): f0 = 0
		for i in range(f0, tev.size()):
			if want.has("tent:" + str(tev[i].get("ev", ""))): pad_success(str(st.move))
		_pad_last_tent = tev.back()
		return
	if pv == null or not (pv.get("water_events") is Array): return
	var evs: Array = pv.water_events
	if evs.is_empty(): return
	var from := 0
	if _pad_last != null:
		from = evs.size()
		for i in range(evs.size() - 1, -1, -1):
			if is_same(evs[i], _pad_last): from = i + 1; break
		if from == evs.size() and not is_same(evs.back(), _pad_last): from = 0   # ours scrolled out of the ring: all of it is new
	for i in range(from, evs.size()):
		if want.has(str(evs[i].get("ev", ""))): pad_success(str(st.move))
	_pad_last = evs.back()

## (fb8b-cross-1120, DK-D8-49; moved here from water_temple_test by fix9cmain so the statues keep off it) the visitor's way to a court-local point: through the open middle — or, with the freezing
## fountain standing in the pool there, to the front of the pool and ROUND it on a ring outside the curb (≤ 20° chords), then
## straight out to the point. → court-local waypoints (the first = where the gate leg ends)
func walk_to(to: Vector3) -> Array:
	if fountain == null: return [Vector3.ZERO, to]
	var pc: Vector3 = POOL_AT
	var rr: float = POOL_R + CURB_W + 0.75
	var a0 := 0.0
	var a1 := atan2(to.x - pc.x, to.z - pc.z)
	var n := maxi(int(ceil(absf(a1 - a0) / deg_to_rad(20.0))), 1)
	var out := []
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		out.append(pc + Vector3(sin(a), 0, cos(a)) * rr)
	out.append(to)
	return out
