extends "res://scripts/power_temple.gd"
## THE FIRE MINI TEMPLE (7A firetemple, f7a-firetemple-1116, list: 7A — Zeke 11-15 20:46 in VR: "there should be a little FIRE
## temple" like the earth + water ones). The SAME station module (power_temple.gd): a plinth + hologram board, a stone figure
## whose green ghost hands loop the move (a MIRROR: copy it), a try-it pad — stamped once per move from ONE data file,
## data/temples/fire.json (7 stations = the fire casts that SHIPPED: fireball, rest + snuff, mega (2 hands), co-op mega (two
## figures), flame jet, burning fist, jet flight — read from fire_power.gd / power_web_vr.gd _fire_casts, not fire.json's desc).
##
## Fire moves are BUTTON-AND-MOTION moves like water's, so each plinth carries the same CONTROLLER DIAGRAM (trigger / grip /
## upper face B·Y / lower face A·X / stick light up IN TIME with the figure). The timeline is written as expressions over the
## code's OWN numbers: CHARGE_1/2/4 = PowerRegistry.charge_s("fire", hands) (data/powers/fire.json tiers), FirePower's
## THROW_MIN_MPS / DISMISS_* / MERGE_DIST_M / JET_REACH / FLY_MAX_SPEED / RANGE_M — change one and the demo, the diagram and
## the board's numbers follow. unit/fire_temple_unit drives the REAL FirePower state machine with every station's presses.
## The pose → hand / mirror / press-timeline helpers are water_temple.gd's statics (one implementation, not a copy).
##
## The try-it pad watches MY rig's fire_events (power_web_vr): a station's 'ev' ('throw@2' = a tier-2 throw only) flashes the
## pad + a haptic click. FIRE-PROOF PRACTICE TARGETS: stone bullseyes set INTO the back wall (decor discs on the wall's own
## face — no collider, no prop, so nothing in Fire's registry: fire.gd only ever burns Props with a fire family). The wall
## behind stops every ball; a burst whose centre lands on a target lights it up + counts (FireCasts.log, read-only).
## Two torches (torch.gd, the ring's own wall torch: its flame + flickering light) flank the gate, facing out.
##
## Site: SITE in the yard's NORTH-EAST, outside the colonnade (the hub pavilion's mirror across the City gate road; earth SE,
## water SW), gate facing the big temple. nettest firetemple proves it clear (no collider / visible mesh / grass of anyone
## else in the footprint, never on the earth / water courts or the hub; a swept + a REAL walk to every pad).
## IRIS_NO_FIRE_TEMPLE=1 leaves it out (A/B).

const WT := preload("res://scripts/water_temple.gd")     ## the shared statics: palm_axes, hand_xf, to_figure, held, MIRROR
const FirePower := preload("res://scripts/fire_power.gd")
const PowerCast := preload("res://scripts/power_cast.gd")
const PowerRegistry := preload("res://scripts/power_registry.gd")
const DATA := "res://data/temples/fire.json"
const TempleGym := preload("res://scripts/temple_gym.gd")
var gym: Node3D = null                                    ## (temples8d-1121) the practice gym (temple_gym.gd)
const SITE := TempleSite.AT + Vector3(34.0, 0.0, -30.0)
const EARTH_SITE := TempleSite.AT + Vector3(34.0, 0.0, 30.0)              ## earth_temple.SITE
const WATER_SITE := TempleSite.AT + Vector3(-34.0, 0.0, 30.0)             ## water_temple.SITE
const HUB_SITE := TempleSite.AT + Vector3(-36.0, 0.0, -34.0)              ## destinations.HUB_POS (r 7.5)
const CITY_GATE := TempleSite.AT + Vector3(0.0, 0.0, -44.0)               ## city.TEMPLE_GATE
const DIAG_M := 7.0
const DIAG_SCALE := 1.8
const TINTS := {"fireball": Color(1.0, 0.55, 0.18), "flame": Color(1.0, 0.32, 0.12), "movement": Color(1.0, 0.82, 0.35)}
const PRESS_ON := Color(1.0, 0.6, 0.2)
const PRESS_OFF := Color(0.2, 0.17, 0.15)
const TARGET_X := [-6.0, 6.0]                             ## back-wall bullseyes: court-local x (the back station sits at x 0)
const TARGET_Y := 1.45
const TARGET_R := 0.55
const TARGET_HIT_M := 1.1                                 ## a burst centre within this of a bullseye's centre = a hit
const TORCH_Y := 2.2

var def := {}
var targets: Array = []                                   ## [{node, mat, col, at (world), hits}]
var target_hits := 0
var _diag_on: StandardMaterial3D
var _diag_off: StandardMaterial3D
var _pad_last = null                                      ## the newest rig fire_event already seen (a 200-ring: by identity)
var _log_last = null                                      ## the newest FireCasts.log entry already seen (targets)

## the numbers a station's expressions may name — read from the code / the power's data, never copied
static func constants() -> Dictionary:
	return {"CHARGE_1": PowerRegistry.charge_s("fire", 1), "CHARGE_2": PowerRegistry.charge_s("fire", 2),
		"CHARGE_4": PowerRegistry.charge_s("fire", 4), "THROW_MIN_MPS": FirePower.THROW_MIN_MPS,
		"DISMISS_HOLD_S": FirePower.DISMISS_HOLD_S, "DISMISS_DROP_M": FirePower.DISMISS_DROP_M,
		"MERGE_DIST_M": FirePower.MERGE_DIST_M, "MERGE_CM": roundf(FirePower.MERGE_DIST_M * 100.0),
		"JET_REACH_1": FirePower.jet_reach(1), "JET_REACH_4": FirePower.jet_reach(4), "FLY_MAX_SPEED": FirePower.FLY_MAX_SPEED, "RANGE_M": roundf(FirePower.RANGE_M),
		"RELEASE_HOLD_S": PowerCast.RELEASE_HOLD_S, "MOVE_T": MOVE_T}

static func load_def(path := DATA) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}

## evaluate an expression over constants() + extra vars (K0, K1, …). push_error + NAN on a bad one (tests catch it)
static func ev(expr, extra := {}) -> float:
	if expr is float or expr is int: return float(expr)
	var vars := constants(); vars.merge(extra)
	var e := Expression.new()
	if e.parse(str(expr), PackedStringArray(vars.keys())) != OK: push_error("fire_temple: bad expression '%s'" % expr); return NAN
	var v = e.execute(vars.values(), null, false)
	if e.has_execute_failed() or not (v is float or v is int): push_error("fire_temple: can't evaluate '%s'" % expr); return NAN
	return float(v)

static func fill(txt: String) -> String:
	var c := constants()
	for k in c: txt = txt.replace("%" + k + "%", ("%.2f" % c[k]).rstrip("0").rstrip("."))
	return txt

static func key_times(st_def: Dictionary) -> Dictionary:
	var holds := []; var starts := {}; var t := 0.0
	for i in (st_def.keys as Array).size():
		starts["K%d" % i] = t
		var h := ev(st_def.keys[i].hold); holds.append(h); t += h + MOVE_T
	return {"holds": holds, "K": starts, "length": t}

static func press_times(st_def: Dictionary) -> Array:
	var K: Dictionary = key_times(st_def).K
	var out := []
	for p in st_def.get("presses", []):
		var t0 := ev(p.at, K); out.append({"hand": str(p.hand), "btn": str(p.btn), "t0": t0, "t1": t0 + ev(p["for"], K)})
	return out

## does a rig fire_event match a station's 'ev' spec ("name" or "name@tier")? jet_flight counts only its on:true
static func ev_matches(spec: String, e: Dictionary) -> bool:
	var parts := spec.split("@")
	if str(e.get("ev", "")) != parts[0]: return false
	if parts.size() > 1 and int(e.get("tier", -1)) != int(parts[1]): return false
	if e.has("on") and not bool(e.on): return false
	return true

## is a world point inside the footprint (+ margin)? (world.gd keeps the yard's grass out of it)
static func contains(p: Vector3, margin := 1.0) -> bool:
	return contains_at(SITE, p, margin)

func _ready() -> void:
	name = "FireTemple"
	super()
	_build_targets()
	_build_torches()
	gym = TempleGym.attach(self, "fire")   # (temples8d-1121, DK-8D-3 + D8-51) the practice gym behind the court: torches + the great flame

# ---------------------------------------------------------------- the power_temple contract
func board_text(st: Dictionary) -> String:
	return "%s\n%s · %s\n\nHOW: %s\n%s\nTry it: stand on the pad." % [str(st.name).to_upper(), str(st.kind).capitalize(), st.desc, how_text(st), note_text(st)]   # (deskearth8f) desktop: the desk line

func element() -> Dictionary:
	def = load_def()
	return {"id": "fire", "title": str(def.get("title", "FIRE TEMPLE")), "site": SITE, "gym": true, "kinds": def.get("kinds", []), "sections": def.get("sections", []),   # (fb8b-cross DK-D8-48)
		"tints": TINTS, "ring_color": Color(0.62, 0.22, 0.08), "sign_color": Color(1.0, 0.72, 0.4), "welcome_color": Color(1.0, 0.93, 0.85),
		"board_width": 640.0, "board_align": HORIZONTAL_ALIGNMENT_CENTER,
		"welcome": "FIRE — every move, shown and practised\n\nEach stone figure loops one move: copy it like a MIRROR.\n" +
			"The controllers on each plinth light up the buttons IN TIME with the figure (left / right = YOUR hands).\n" +
			"Stand on a pad to practise (VR, with the Fire power on): it flashes when you do the move.\n" +
			"Throw at the bullseyes on the back wall — the stone can't burn."}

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
			figs.append({"left": WT.to_figure(WT.hand_xf(f.r, "r")), "right": WT.to_figure(WT.hand_xf(f.l, "l"))})   # the figure's LEFT mirrors YOUR right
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

## the controller diagram on the plinth top (water's layout + the LOWER face button: A/X = jump in jet flight)
func _station_extra(st: Dictionary) -> void:
	if _diag_on == null:
		_diag_on = StandardMaterial3D.new(); _diag_on.albedo_color = PRESS_ON; _diag_on.emission_enabled = true; _diag_on.emission = PRESS_ON; _diag_on.emission_energy_multiplier = 2.0
		_diag_off = StandardMaterial3D.new(); _diag_off.albedo_color = PRESS_OFF; _diag_off.roughness = 0.6
	var xf: Transform3D = st.xf
	var bx := KIOSK_X - (0.35 if int(st.figures) > 1 else 0.0)
	var top := xf * Vector3(bx, KIOSK.y + 0.005, KIOSK_IN + 0.02)
	var tilt := xf.basis * Basis(Vector3.RIGHT, deg_to_rad(-20.0))
	var root := Node3D.new(); root.name = "Diagram_" + str(st.move)
	var dsb: Basis = tilt.scaled(Vector3.ONE * DIAG_SCALE)
	top += Vector3.UP * Solid.rest_lift([[Vector3(0.075, 0.03, 0.15), Vector3(-0.2, 0.015, 0.0)], [Vector3(0.075, 0.03, 0.15), Vector3(0.2, 0.015, 0.0)]], dsb)   # (fix9a3-1124) the lean's near edge sat 4.6 cm INSIDE the plinth: rest it ON the top
	root.transform = Transform3D(dsb, top); add_child(root)
	st.diag = {}
	var bodies := []
	for hand in ["l", "r"]:
		var cx := -0.2 if hand == "l" else 0.2
		var inw := 1.0 if hand == "l" else -1.0
		bodies.append([Vector3(0.075, 0.03, 0.15), Vector3(cx, 0.015, 0.0)])
		var parts := {"trigger": [Vector3(0.035, 0.02, 0.03), Vector3(cx, 0.045, -0.07)],
			"grip": [Vector3(0.022, 0.025, 0.07), Vector3(cx + 0.05 * inw, 0.02, 0.02)],
			"face": [Vector3(0.026, 0.02, 0.026), Vector3(cx - 0.018 * inw, 0.04, 0.035)],
			"low": [Vector3(0.026, 0.02, 0.026), Vector3(cx - 0.018 * inw, 0.04, 0.066)],
			"stick": [Vector3(0.022, 0.03, 0.022), Vector3(cx + 0.018 * inw, 0.045, -0.015)]}
		for btn in parts:
			var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = parts[btn][0]; mi.mesh = b
			mi.position = parts[btn][1]; mi.material_override = _diag_off; mi.name = "%s_%s" % [hand, btn]
			mi.visibility_range_end = DIAG_M; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi); st.diag["%s_%s" % [hand, btn]] = mi
			_btn_parts.append([parts[btn][0], root.transform * Transform3D(Basis(), parts[btn][1])])   # (solid9-1123) solid as drawn
	# (rb8d-1121, DK-8D-3) the controller BODIES of every station = ONE court mesh ("Controllers", built in _stations_built):
	# they never move or change, and were 1 draw per station (own material each) out to VIS_M
	for p in bodies: _ctrl_parts.append([p[0], root.transform * Transform3D(Basis(), p[1])])

func _demo_tick(st: Dictionary, t: float) -> void:
	if not st.has("diag"): return
	for k in st.diag:
		var parts := str(k).split("_")
		var on := WT.held(st.presses, parts[0], parts[1], t)
		var mi: MeshInstance3D = st.diag[k]
		var want: Material = _diag_on if on else _diag_off
		if mi.material_override != want: mi.material_override = want
		if parts[1] == "stick": mi.rotation.x = -0.45 if on else 0.0

## which buttons are lit right now (tests / stills)
func lit(st: Dictionary) -> Array:
	var out := []
	for k in st.get("diag", {}): if (st.diag[k] as MeshInstance3D).material_override == _diag_on: out.append(k)
	out.sort()
	return out

# ---------------------------------------------------------------- dressing: the bullseyes + the gate torches
var _bull_st: SurfaceTool
## a bullseye set into the BACK wall's inner face (court-local), facing into the court: three rings on one disc, decor only
func _build_targets() -> void:
	var face_z := -D * 0.5 + 0.004                       # 4 mm proud of the wall's inner face (no z-fight, no gap you can see)
	for x in TARGET_X:
		var root := Node3D.new(); root.name = "Target_%d" % targets.size()
		root.position = Vector3(x, TARGET_Y, face_z); add_child(root)
		var rings := [[TARGET_R, Color(0.85, 0.8, 0.72)], [TARGET_R * 0.68, Color(0.62, 0.2, 0.08)], [TARGET_R * 0.36, Color(0.85, 0.8, 0.72)], [TARGET_R * 0.14, Color(0.62, 0.2, 0.08)]]
		# (rb8d-1121, DK-8D-3) the rings of EVERY bullseye = ONE vertex-coloured mesh ("CourtBullseyes", 1 draw; was 4 meshes
		# with their own materials per target = 8 draws in the fire gate's view). The target node stays (hits, the hit flash).
		for i in rings.size():
			var cm := CylinderMesh.new()
			cm.top_radius = rings[i][0]; cm.bottom_radius = rings[i][0]; cm.height = 0.004; cm.radial_segments = 32
			var arr := cm.get_mesh_arrays()
			var cols := PackedColorArray(); cols.resize((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()); cols.fill(rings[i][1])
			arr[Mesh.ARRAY_COLOR] = cols
			var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			if _bull_st == null: _bull_st = SurfaceTool.new(); _bull_st.begin(Mesh.PRIMITIVE_TRIANGLES)
			_bull_st.append_from(am, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), root.position + Vector3(0, 0, 0.002 + 0.003 * i)))
		targets.append({"node": root, "rings": [], "at": root.position, "hits": 0})
	if _bull_st != null:
		var mi := MeshInstance3D.new(); mi.mesh = _bull_st.commit(); mi.name = "CourtBullseyes"; _bull_st = null
		var m := PBR.mat("sandstone", 0.6, Color.WHITE).duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true; mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS_M + 10.0
		Solid.decor(mi); add_child(mi)

## two of the ring's wall torches on the gate pillars' OUTER faces (flame + flickering light), facing away from the court
func _build_torches() -> void:
	var hd := D * 0.5 + WALL_T * 0.5
	for sx in [-1.0, 1.0]:
		var t := Node3D.new(); t.set_script(load("res://scripts/torch.gd")); t.seed = 70 + int(sx)
		t.name = "GateTorch_%s" % ("L" if sx < 0 else "R")
		t.position = Vector3(sx * (GATE_W * 0.5 + 0.45), TORCH_Y, hd + 0.45 + 0.06)   # the bracket (12 cm deep) flush on the pillar
		add_child(t)

## (tests) the target a world point hits, or -1
func target_at(p: Vector3) -> int:
	for i in targets.size():
		if p.distance_to(to_global(targets[i].at)) <= TARGET_HIT_M: return i
	return -1

func target_hit(i: int) -> void:
	targets[i].hits = int(targets[i].hits) + 1; target_hits += 1
	var tg: Dictionary = targets[i]
	var flash := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = TARGET_R * 1.05; cm.bottom_radius = TARGET_R * 1.05
	cm.height = 0.004; cm.radial_segments = 32; flash.mesh = cm; flash.rotation.x = PI * 0.5; flash.position = Vector3(0, 0, 0.016)
	var m := ghost_material(Color(1.0, 0.75, 0.3, 0.75))   # the ghost hands' exact variant (already drawn: no first-hit pipeline compile)
	flash.material_override = m; flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Solid.decor(flash); (tg.node as Node3D).add_child(flash)
	if is_inside_tree():
		var tw := create_tween(); tw.tween_property(m, "albedo_color:a", 0.0, 0.6); tw.tween_callback(flash.queue_free)

## a FireCasts burst at world point p (tests call it directly; live: _process reads FireCasts.log)
func burst_at(p: Vector3) -> int:
	var i := target_at(p)
	if i >= 0: target_hit(i)
	return i

func _process(dt: float) -> void:
	super(dt)
	var fc = Net.powers.get("fire") if Net and Net.get("powers") else null
	if fc == null or not (fc.get("log") is Array): return
	var lg: Array = fc.log
	if lg.is_empty() or is_same(lg.back(), _log_last): return
	var me := _local_player()
	if me == null or (me as Node3D).global_position.distance_to(global_position) > VIS_M: _log_last = lg.back(); return
	var from := 0
	if _log_last != null:
		from = lg.size()
		for i in range(lg.size() - 1, -1, -1):
			if is_same(lg[i], _log_last): from = i + 1; break
		if from == lg.size(): from = 0
	for i in range(from, lg.size()):
		var e: Dictionary = lg[i]
		if str(e.get("ev", "")) == "burst" and e.get("at") is Vector3: burst_at(e.at)
	_log_last = lg.back()

# ---------------------------------------------------------------- the try-it pad: watch MY rig's fire events
func _rig_pv(rig: Node) -> Node:
	if rig == null: return null
	var pv := rig.get_node_or_null("PowerWebVR")
	return pv if pv != null else rig.find_child("PowerWebVR", true, false)

func _pad_enter(_st: Dictionary, rig: Node) -> void:
	var pv := _rig_pv(rig)
	_pad_last = (pv.fire_events as Array).back() if pv != null and pv.get("fire_events") is Array and not (pv.fire_events as Array).is_empty() else null

func _pad_leave(_st: Dictionary) -> void:
	_pad_last = null

## new rig fire_events since the last poll → a pad success per matching one (tests call it with a plain list)
func pad_events(st: Dictionary, evs: Array) -> void:
	var want: Array = st.src.get("ev", [])
	if evs.is_empty(): return
	var from := 0
	if _pad_last != null:
		from = evs.size()
		for i in range(evs.size() - 1, -1, -1):
			if is_same(evs[i], _pad_last): from = i + 1; break
		if from == evs.size() and not is_same(evs.back(), _pad_last): from = 0   # ours scrolled out of the ring: all of it is new
	for i in range(from, evs.size()):
		for spec in want:
			if ev_matches(str(spec), evs[i]): pad_success(str(st.move)); break
	_pad_last = evs.back()

func _pad_poll(st: Dictionary, rig: Node) -> void:
	var pv := _rig_pv(rig)
	if pv == null or not (pv.get("fire_events") is Array): return
	pad_events(st, pv.fire_events)

func describe() -> Dictionary:
	var d := super()
	d.targets = targets.map(func(t): return t.hits)
	return d
