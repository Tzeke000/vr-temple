extends Node3D
## LUMEN TOWER's EXPRESS CAR (tower2-1105) — the body of the elevator: the car (a moving room: glass back wall onto the spine's
## glass, glass upper side walls, bronze handrail, lit ceiling, marble floor), its centre-opening doors, the landing doors at the
## lobby + the roof, the HALL CALL buttons, the CAR's button panel (real press_button.gd buttons: a fingertip in VR, E on
## desktop — L and R lit + in service, the other floors present but dark/disabled, ◀▶ open, ▶◀ close), the floor display (floor,
## altitude, SPEED — the flex), the arrival chime and the hall lanterns. Everything it does comes from the Lift autoload's
## server-owned state (lift_net.gd / tower_lift.gd); this node only draws it, moves the car and carries the people inside.
## RIDING: the car is a kinematic body on BODY_BLOCK (locomotion bodies stand on it) moved by teleport every physics tick
## BEFORE the players (priority −50) on a tick-stepped clock eased onto the server's (a loaded client's bunched physics steps
## never jerk it). My desktop body inside is carried by exactly the car's step (the engine's platform carry is off for it —
## the city_skylanes lesson); my bot likewise; and (b2gate-1106) my VR body too, through PlayerBody.teleport — XR Tools' ground
## tracking dropped it through the floor (Zeke, deploy 1).
const Rules := preload("res://scripts/tower_lift.gd")
const Kit := preload("res://scripts/city_kit.gd")   ## (rbnorth-1110) boxes_mesh for the far proxy
const CX := 10.25                    ## the car's centre (tower-local x); doors face −X (into the lobby / onto the roof)
const IN := Vector3(3.7, 3.0, 3.6)   ## interior (x deep, y tall, z wide)
const DOOR_W := 1.5                  ## the opening
const DOOR_H := 2.5
const DOOR_X := 8.4                  ## the car door line (tower-local x)
const LAND_X := 8.1                  ## the landing doors' line (in the lobby's east wall / the roof house)
const CLK_TAU := 1.0
const CLK_RATE := Vector2(0.8, 1.25)

var tower: Node3D
var car: AnimatableBody3D
var ys: Array = []                   ## floor heights [lobby, roof] (tower-local)
var buttons := {}                    ## name -> press_button node ("go1", "go0", "open", "close", "call0", "call1", "f120" …)
var display: Label3D
var hall_displays: Array = []
var car_y := 0.0
var car_v := 0.0
var riders := 0                      ## (tests) is my body/bot riding now (1/0)
var max_jump := 0.0                  ## (tests) the largest per-tick car step seen (m)
var max_carry_err := 0.0             ## (tests) |my feet − the car floor| worst while riding
var chimes := 0
var _doors: Array = []               ## [car L, car R]
var _landing: Array = []             ## [[L, R] per floor]
var _lanterns: Array = []
var _ct := -1.0
var _crate := 1.0
var _chime: AudioStreamPlayer3D

func setup(t: Node3D) -> void:
	tower = t
	ys = [t.LOBBY_Y, t.ROOF_Y]
	process_physics_priority = -50
	car_y = ys[0]
	_build_car()
	for f in 2: _build_landing(f)
	Lift.changed.connect(_on_lift)
	add_to_group("elevator_stops")     # (DK-138) the hole audit's H4 walks every door threshold of every stop

# ---------------------------------------------------------------- (DK-138) THE DOOR THRESHOLDS, for the hole audit (H4)
## Zeke 11-13 13:28 in VR: at the TOP stop there was NO floor under the doorway ("I can see straight through the tower") — the
## roof deck stopped at the spine (x 8.0), the car's floor starts at x 8.30. The hole audit's 1 m grid never sampled that 0.3 m
## strip, and its "open air" cells pass when ANY floor lies below (the lobby 855 m down). So every elevator offers, per stop,
## the strip you WALK across stepping out — from inside the car to past the landing — in its own space; the audit parks the car
## at each stop with every door open and samples it every few cm (a floor collider AND a visible surface at the floor's level).
## {name, xf (elevator → world), y (floor top, local), x_in (car side), x_out (landing side), car_edge (the car floor starts
##  here: inside it the floor is the car's, outside it the landing's), half_w (the opening's half width along z)}
func audit_stops() -> Array:
	var out := []
	var edge := CX - (IN.x + 0.2) * 0.5
	for f in ys.size():
		out.append({"name": "lumen_tower car — %s stop" % ["lobby", "roof"][f], "floor": f, "xf": global_transform, "y": float(ys[f]),
			"x_in": DOOR_X + 0.6, "x_out": LAND_X - 1.2, "car_edge": edge, "half_w": DOOR_W * 0.5 - 0.05})
	return out

## park the car at stop f with its doors + that landing's doors OPEN (the audit's pose); audit_release() hands it back to Lift
func audit_park(f: int) -> void:
	set_physics_process(false)
	car_y = ys[f]; car.position = Vector3(CX, car_y, 0)
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		(_doors[i] as Node3D).position.z = s * DOOR_W * 0.75
		for g in 2: (_landing[g][i] as Node3D).position.z = s * (DOOR_W * 0.75 if g == f else DOOR_W * 0.25)

func audit_release() -> void:
	set_physics_process(true)

# ---------------------------------------------------------------- building
func _m(c: Color, rough: float, metal: float, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal
	if emit > 0.0: m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = emit
	return m

## (deployfix-1106) while the car is built its own pieces (they never move apart) are batched per material and merged into
## one mesh each at the end — 23 boxes → 8 draws within the car's 160 m (xr/renderbudget RB2 lumen_north_street, 94 m off)
var _car_geo := {}               ## Material -> [[centre, size]] (only while _build_car runs)
## (aurspacefix-1107) TRIM only up close: a piece (or a whole merged material) that is thinner than TRIM_W in both of its two
## smaller dimensions — the bronze rails + standoffs, the display + button plates (they face into the car), the doors'
## bronze strips, the hall lantern — is drawn ≤ TRIM_VIS m (a 5 cm rail at 40 m is ~1 px in the headset); the car's glass
## box, lit ceiling, wood band, floor, roof and the door leaves keep the car's 160 m (you watch the car ride the spine).
## North street (94 m off, across Aurelion's cleared plaza since aurspace-1107) drew all of it: renderbudget RB2.
const TRIM_W := 0.5
const TRIM_VIS := 40.0
const CAR_VIS := 160.0

static func _vis_for(sizes: Array) -> float:
	for sz in sizes:
		var d := [absf(sz.x), absf(sz.y), absf(sz.z)]; d.sort()
		if d[1] >= TRIM_W: return CAR_VIS
	return TRIM_VIS
var _batching := false

func _piece(parent: Node3D, c: Vector3, s: Vector3, mat: Material, solid: bool, body: CollisionObject3D = null) -> MeshInstance3D:
	if _batching and parent == car:
		if not _car_geo.has(mat): _car_geo[mat] = []
		_car_geo[mat].append([c, s])
		if solid and body:
			var bcs := CollisionShape3D.new(); var bbs := BoxShape3D.new(); bbs.size = s; bcs.shape = bbs; bcs.position = c; body.add_child(bcs)
		return null
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = s; mi.mesh = bm; mi.position = c; mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = _vis_for([s])
	parent.add_child(mi); Solid.decor(mi)
	if solid and body:
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = s; cs.shape = bs
		cs.position = (body as Node3D).to_local(parent.to_global(c)) if parent != body else c
		body.add_child(cs)
	return mi

func _build_car() -> void:
	car = AnimatableBody3D.new(); car.name = "Car"; car.sync_to_physics = false
	car.collision_layer = Layers.BODY_BLOCK; car.collision_mask = 0
	car.set_meta("surface", "metal"); car.set_meta("lift_car", true)
	car.position = Vector3(CX, car_y, 0)
	add_child(car)
	var hx := IN.x * 0.5; var hz := IN.z * 0.5
	_batching = true
	var steel := _m(Color(0.62, 0.6, 0.57), 0.18, 1.0)
	var bronze := _m(Color(0.6, 0.42, 0.24), 0.22, 1.0)
	var wood := _m(Color(0.22, 0.12, 0.06), 0.35, 0.0)
	var glass := StandardMaterial3D.new(); glass.albedo_color = Color(0.7, 0.85, 0.95, 0.12); glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.03; glass.metallic = 0.3; glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	# (flicker3-1113, DK-116 — Zeke 11-12 23:10 riding up: "the ground OF THE ELEVATOR" flickers) the lobby's marble is drawn
	# from the WORLD position (incl. y): on the car its veins slid across the floor as it rose — at 45 m/s ≈ 13 vein bands a
	# second past every point. The car's copy draws in its OWN space (object_space): the floor holds still under your feet.
	var floor_m: Material = (tower._mats["marble"] as Material).duplicate()
	if floor_m is ShaderMaterial: (floor_m as ShaderMaterial).set_shader_parameter("object_space", true)
	_piece(car, Vector3(0, -0.1, 0), Vector3(IN.x + 0.2, 0.2, IN.z + 0.2), floor_m, true, car)
	_piece(car, Vector3(0, IN.y + 0.1, 0), Vector3(IN.x + 0.2, 0.2, IN.z + 0.2), steel, true, car)
	_piece(car, Vector3(0.0, IN.y - 0.02, 0), Vector3(IN.x - 0.6, 0.03, IN.z - 0.6), _m(Color(1.0, 0.93, 0.8), 0.5, 0.0, 2.2), false)   # the lit ceiling
	# back wall (+X): floor-to-ceiling glass onto the spine's glass (the city), a bronze frame
	_piece(car, Vector3(hx + 0.05, IN.y * 0.5, 0), Vector3(0.06, IN.y, IN.z), glass, true, car)
	_piece(car, Vector3(hx + 0.02, 0.05, 0), Vector3(0.08, 0.1, IN.z), bronze, false)
	# side walls (±Z): wood panels to 1.1 m, glass above (the floors rushing past)
	for s in [-1.0, 1.0]:
		_piece(car, Vector3(0, IN.y * 0.5, s * (hz + 0.05)), Vector3(IN.x, IN.y, 0.06), glass, true, car)
		_piece(car, Vector3(0, 0.55, s * (hz + 0.02)), Vector3(IN.x, 1.1, 0.04), wood, false)
		# the handrail: a bronze tube on standoffs
		_piece(car, Vector3(0, 0.95, s * (hz - 0.07)), Vector3(IN.x - 0.4, 0.05, 0.05), bronze, false)
		for k in [-1.0, 0.0, 1.0]: _piece(car, Vector3(k * (hx - 0.4), 0.95, s * (hz - 0.03)), Vector3(0.03, 0.03, 0.08), bronze, false)
	_piece(car, Vector3(hx - 0.07, 0.95, 0), Vector3(0.05, 0.05, IN.z - 0.4), bronze, false)
	# the front (door) wall: brushed steel either side of the opening + a header
	var pw := (IN.z - DOOR_W) * 0.5
	for s in [-1.0, 1.0]:
		_piece(car, Vector3(-hx - 0.05, IN.y * 0.5, s * (DOOR_W * 0.5 + pw * 0.5)), Vector3(0.1, IN.y, pw), steel, true, car)
	_piece(car, Vector3(-hx - 0.05, (DOOR_H + IN.y) * 0.5, 0), Vector3(0.1, IN.y - DOOR_H, DOOR_W), steel, true, car)
	# the doors (each an own kinematic body, moved with the car)
	for s in [-1.0, 1.0]:
		var d := AnimatableBody3D.new(); d.sync_to_physics = false; d.collision_layer = Layers.BODY_BLOCK; d.collision_mask = 0
		d.position = Vector3(-hx - 0.14, DOOR_H * 0.5, s * DOOR_W * 0.25); car.add_child(d)
		_piece(d, Vector3.ZERO, Vector3(0.05, DOOR_H, DOOR_W * 0.5 + 0.02), steel, true, d)
		_piece(d, Vector3(0.03, 0.0, -s * DOOR_W * 0.22), Vector3(0.01, DOOR_H - 0.3, 0.02), bronze, false)
		_doors.append(d)
	# the floor display over the door (inside, facing +X)
	display = Label3D.new(); display.font_size = 40; display.pixel_size = 0.0035; display.outline_size = 6; TextBoard.mounted(display, car)
	display.modulate = Color(0.55, 1.0, 1.0); display.position = Vector3(-hx + 0.02, DOOR_H + 0.25, 0); display.rotation.y = PI * 0.5
	display.visibility_range_end = 30.0; car.add_child(display)
	_piece(car, Vector3(-hx + 0.005, DOOR_H + 0.25, 0), Vector3(0.01, 0.4, 1.3), _m(Color(0.02, 0.02, 0.03), 0.3, 0.2), false)
	# the button panel (front wall, right of the door from inside): a brushed plate + real buttons
	# (smallfix-1109 DK-56a, Zeke 11-08 21:26 "the buttons COVER the numbers") each number used to sit 4.5 cm beside its button's
	# centre — UNDER the 5.2 cm housing — and 1.2 cm off the wall behind a 6.5 cm cap: hidden from the rider. Now the real panels'
	# rule (ADA 407.4.7.1: the floor designation immediately to the LEFT of its button): each label stands to the rider's left of
	# its button, PANEL_GAP clear of the housing, flat on the plate; columns + rows spaced so nothing touches (unit/tower_fixes E3)
	var pz := DOOR_W * 0.5 + pw * 0.5
	var rows := [["go1", "R", true], ["f200", "200", false], ["f180", "180", false], ["f160", "160", false], ["f140", "140", false],
		["f120", "120", false], ["f100", "100", false], ["f80", "80", false], ["f60", "60", false], ["f40", "40", false],
		["f20", "20", false], ["go0", "L", true], ["open", "◀▶", true], ["close", "▶◀", true]]
	var lw := 0.0
	for r in rows: lw = maxf(lw, label_w(String(r[1])))
	var cw := lw + PANEL_GAP + 2.0 * HOUSING_R                        # one column: label + gap + button
	var pwid := 2.0 * cw + 0.05 + 0.04                                # two columns, 5 cm between, 2 cm margins
	var rows_n := (rows.size() + 1) / 2
	var ptop := 1.7; var pbot := ptop - (rows_n - 1) * PANEL_ROW
	_piece(car, Vector3(-hx + 0.01, (ptop + pbot) * 0.5 + 0.05, pz), Vector3(0.02, ptop - pbot + 0.4, pwid), _m(Color(0.75, 0.73, 0.7), 0.15, 1.0), false)
	var brand := Label3D.new(); brand.text = tower.COMPANY_NAME; brand.font_size = 24; brand.pixel_size = 0.0025; brand.outline_size = 0; TextBoard.mounted(brand, car)
	brand.modulate = Color(0.2, 0.2, 0.22); brand.position = Vector3(-hx + 0.025, ptop + 0.13, pz); brand.rotation.y = PI * 0.5; brand.visibility_range_end = 12.0; car.add_child(brand)
	# rider faces −X: their LEFT is +Z. Column 0 = the right one (as before: R top right), each button at its column's right
	# end, its label left of it
	var z_right := pz - pwid * 0.5 + 0.02
	for i in rows.size():
		var col := i % 2; var row := i / 2
		var bz := z_right + HOUSING_R + col * (cw + 0.05)
		var at := Vector3(-hx + 0.02, ptop - row * PANEL_ROW, bz)
		_button(car, String(rows[i][0]), String(rows[i][1]), at, Basis(Vector3(0, 0, 1), -PI * 0.5), bool(rows[i][2]))
	_batching = false
	for mat in _car_geo:
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); var bm := BoxMesh.new()
		for b in _car_geo[mat]:
			bm.size = b[1]; st.append_from(bm, 0, Transform3D(Basis(), b[0]))
		var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = mat; mi.name = "CarMesh"
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = _vis_for(_car_geo[mat].map(func(b): return b[1]))
		if mi.visibility_range_end > CAR_NEAR: mi.visibility_range_end = CAR_NEAR; mi.visibility_range_end_margin = 5.0
		car.add_child(mi); Solid.decor(mi)
	_car_geo.clear()
	for d in _doors:
		for c in d.get_children():
			if c is GeometryInstance3D and (c as GeometryInstance3D).visibility_range_end > CAR_NEAR:
				(c as GeometryInstance3D).visibility_range_end = CAR_NEAR; (c as GeometryInstance3D).visibility_range_end_margin = 5.0
	_build_far(steel.albedo_color, floor_m, wood.albedo_color)
	riders = 0

## (rbnorth-1110, renderbudget RB2 lumen_north_street: the car stands at the lobby 97 m off and drew 8) past CAR_NEAR the car
## is ONE vertex-coloured mesh — floor, roof, the lit ceiling, the wood band, the steel front wall + its doors (closed / open:
## two proxies, one shown, swapped with the doors), no glass (12 % alpha: nothing at that range) and no trim (≤ 40 m anyway)
const CAR_NEAR := 70.0
var far_closed: MeshInstance3D
var far_open: MeshInstance3D
func _build_far(steel_c: Color, floor_m: Material, wood_c: Color) -> void:
	var hx := IN.x * 0.5; var hz := IN.z * 0.5; var pw := (IN.z - DOOR_W) * 0.5
	var marble_c: Color = (floor_m as BaseMaterial3D).albedo_color if floor_m is BaseMaterial3D else Color(0.85, 0.83, 0.8)
	var common := [
		Kit.bx(Vector3(0, -0.1, 0), Vector3(IN.x + 0.2, 0.2, IN.z + 0.2), marble_c),
		Kit.bx(Vector3(0, IN.y + 0.1, 0), Vector3(IN.x + 0.2, 0.2, IN.z + 0.2), steel_c),
		Kit.bx(Vector3(0.0, IN.y - 0.02, 0), Vector3(IN.x - 0.6, 0.03, IN.z - 0.6), Color(1.0, 0.93, 0.8)),
		Kit.bx(Vector3(-hx - 0.05, (DOOR_H + IN.y) * 0.5, 0), Vector3(0.1, IN.y - DOOR_H, DOOR_W), steel_c)]
	for s in [-1.0, 1.0]:
		common.append(Kit.bx(Vector3(0, 0.55, s * (hz + 0.02)), Vector3(IN.x, 1.1, 0.04), wood_c))
		common.append(Kit.bx(Vector3(-hx - 0.05, IN.y * 0.5, s * (DOOR_W * 0.5 + pw * 0.5)), Vector3(0.1, IN.y, pw), steel_c))
	var closed := common.duplicate()
	for s in [-1.0, 1.0]: closed.append(Kit.bx(Vector3(-hx - 0.14, DOOR_H * 0.5, s * DOOR_W * 0.25), Vector3(0.05, DOOR_H, DOOR_W * 0.5 + 0.02), steel_c))
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.roughness = 0.3; m.metallic = 0.5
	var out := []
	for list in [closed, common]:
		var mi := MeshInstance3D.new(); mi.mesh = Kit.boxes_mesh(list); mi.material_override = m
		mi.name = "CarFar"; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_begin = CAR_NEAR; mi.visibility_range_begin_margin = 5.0; mi.visibility_range_end = CAR_VIS; mi.visibility_range_end_margin = 20.0
		car.add_child(mi); Solid.decor(mi); out.append(mi)
	far_closed = out[0]; far_open = out[1]; far_open.name = "CarFarOpen"; far_open.visible = false

const CAP_R := 0.022
const HOUSING_R := CAP_R + 0.03          ## press_button.gd's housing: cap_r + 0.03
const PANEL_GAP := 0.015                 ## (smallfix-1109) a label's edge ↔ its button's housing
const PANEL_ROW := 0.125                 ## row pitch (the housings are 10.4 cm across)
const LABEL_FS := 22
const LABEL_PX := 0.0022
## a button label's width (m) — the font the Label3D will draw with
static func label_w(text: String) -> float:
	return ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, LABEL_FS).x * LABEL_PX + 2.0 * 4 * LABEL_PX

## a real push-button on a wall: `basis` turns its local +Y (the press direction's opposite) to face out of the wall
## (smallfix-1109) its label stands to the LEFT of it as seen facing the wall (n = out of the wall; left = n × UP … for n = +X
## that is +Z), PANEL_GAP clear of the housing, 4 mm off the wall (flat on the plate, not floating in front of the cap)
func _button(parent: Node3D, id: String, text: String, at: Vector3, b: Basis, live: bool) -> void:
	var btn := Node3D.new(); btn.set_script(load("res://scripts/press_button.gd"))
	btn.set("cap_r", CAP_R); btn.set("color", Color(0.85, 0.95, 1.0) if live else Color(0.25, 0.25, 0.27))
	btn.name = "Btn_" + id; btn.transform = Transform3D(b, at); parent.add_child(btn)
	btn.set_meta("lift_id", id); btn.set_meta("live", live)
	btn.pressed.connect(func(): _pressed(id))
	var n: Vector3 = b * Vector3.UP                                   # out of the wall
	var l := Label3D.new(); l.text = text; l.font_size = LABEL_FS; l.pixel_size = LABEL_PX; l.outline_size = 4; TextBoard.mounted(l, parent)
	l.modulate = Color(0.9, 0.97, 1.0) if live else Color(0.45, 0.45, 0.5)
	var left := Vector3(n.z, 0, -n.x).normalized() * -1.0                 # facing the wall (looking along −n), my left
	l.position = at + n * 0.004 + left * (HOUSING_R + PANEL_GAP + label_w(text) * 0.5)
	l.set_meta("lift_label", id)
	l.rotation.y = atan2(n.x, n.z); l.visibility_range_end = 10.0; parent.add_child(l)
	buttons[id] = btn

func _pressed(id: String) -> void:
	if not buttons.has(id) or not bool(buttons[id].get_meta("live")): return     # (dark floors: not in service yet)
	Lift.press(id)

func _build_landing(f: int) -> void:
	var y: float = ys[f]
	var steel := _m(Color(0.62, 0.6, 0.57), 0.18, 1.0)
	var pair := []
	for s in [-1.0, 1.0]:
		var d := AnimatableBody3D.new(); d.sync_to_physics = false; d.collision_layer = Layers.WORLD | Layers.BODY_BLOCK; d.collision_mask = 0
		d.position = Vector3(LAND_X, y + DOOR_H * 0.5, s * DOOR_W * 0.25); add_child(d)
		_piece(d, Vector3.ZERO, Vector3(0.06, DOOR_H, DOOR_W * 0.5 + 0.02), steel, true, d)
		pair.append(d)
	_landing.append(pair)
	# the hall call button (outside, right of the door) + the hall lantern + a display (where the car is)
	_button(self, "call%d" % f, "▲▼" if f == 0 else "▼", Vector3(LAND_X - 0.14, y + 1.1, 1.25), Basis(Vector3(0, 0, 1), PI * 0.5), true)
	# (smallfix-1109) the plate reaches under the label too (left of the button, seen from the lobby/roof: −Z)
	var pw2 := 2.0 * HOUSING_R + PANEL_GAP + label_w("▲▼" if f == 0 else "▼") + 0.04
	var plate := _piece(self, Vector3(LAND_X - 0.12, y + 1.1, 1.25 + HOUSING_R + 0.02 - pw2 * 0.5), Vector3(0.02, 0.22, pw2), _m(Color(0.6, 0.42, 0.24), 0.22, 1.0), false)
	plate.visibility_range_end = 60.0
	var lan := _piece(self, Vector3(LAND_X - 0.13, y + DOOR_H + 0.2, 0), Vector3(0.02, 0.12, 0.9), _m(Color(0.3, 0.95, 1.0), 0.5, 0.0, 0.2), false)
	_lanterns.append(lan)
	var hd := Label3D.new(); hd.font_size = 36; hd.pixel_size = 0.004; hd.outline_size = 6; hd.modulate = Color(0.55, 1.0, 1.0); TextBoard.board(hd)
	hd.position = Vector3(LAND_X - 0.14, y + DOOR_H + 0.55, 0); hd.rotation.y = -PI * 0.5; hd.visibility_range_end = 40.0; add_child(hd)
	hall_displays.append(hd)

# ---------------------------------------------------------------- every tick
func _clock(dt: float) -> float:
	var now: float = Lift.now()
	if _ct < 0.0 or absf(now - _ct) > 1.0: _ct = now; _crate = 1.0; return _ct
	if Lift.authority(): _ct = now; return _ct
	_crate = clampf(lerpf(_crate, 1.0 + (now - _ct) / CLK_TAU, minf(1.0, dt * 2.0)), CLK_RATE.x, CLK_RATE.y)
	_ct += dt * _crate
	return _ct

func _physics_process(dt: float) -> void:
	var t := _clock(dt)
	var st: Dictionary = Lift.state
	var y := Rules.car_y(st, t, ys)
	var dy := y - car_y
	max_jump = maxf(max_jump, absf(dy)) if st.moving else max_jump
	car_v = Rules.car_v(st, t, ys)
	var was := car_y
	car_y = y
	car.position = Vector3(CX, y, 0)
	_carry(was, dy)
	_tell_ride(dt)
	# the doors: the car's always; a landing's only while the car stands at it
	var fr := Rules.door_frac(st, t)
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		(_doors[i] as Node3D).position.z = s * (DOOR_W * 0.25 + fr * DOOR_W * 0.5)
	if far_closed and far_closed.visible != (fr < 0.5): far_closed.visible = fr < 0.5; far_open.visible = fr >= 0.5
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		for f in 2:
			var here: bool = not st.moving and int(st.floor) == f
			(_landing[f][i] as Node3D).position.z = s * (DOOR_W * 0.25 + (fr if here else 0.0) * DOOR_W * 0.5)
	for f in 2:
		var lit: bool = not st.moving and int(st.floor) == f and fr > 0.0
		(_lanterns[f].material_override as StandardMaterial3D).emission_energy_multiplier = 3.0 if lit else 0.2
	_lit_buttons(st)
	_displays(st)

## my desktop body / my bot inside the car: carried by exactly the car's step (and kept on its floor while it rides)
const RIDE_K := 15                   ## Net.send_ride id for "the Lumen Tower car" (the flying cars use 0 … 7)
var _ride_told := -1
var _ride_tell := 0.0
func _tell_ride(dt: float) -> void:
	_ride_tell -= dt
	var k := RIDE_K if riders > 0 else -1
	if Net.online() and not Net.is_server and (k != _ride_told or (k >= 0 and _ride_tell <= 0.0)):
		_ride_tell = 2.0; _ride_told = k; Net.send_ride(k)

## (remote_avatar.gd, ride_k == RIDE_K) the car's world transform at wall-clock time `wall` (the pose stamps' clock), and now
func car_world(_k: int, wall: float) -> Transform3D:
	var now_w := clock_now()
	if absf(wall - now_w) < 0.002: return car.global_transform
	var y := Rules.car_y(Lift.state, Lift.now() - (now_w - wall), ys)
	return global_transform * Transform3D(Basis.IDENTITY, Vector3(CX, y, 0))
func floor_y_global() -> float:
	return car.global_position.y

func clock_now() -> float:
	return Time.get_unix_time_from_system() + float(load("res://scripts/city_kit.gd").t_add)

func _carry(was: float, dy: float) -> void:
	riders = 0
	var me = Net.world.player if Net.world else null
	if me == null or not is_instance_valid(me): return
	var cb = me if me is CharacterBody3D else (me.get("body") if me.get("body") is CharacterBody3D else null)
	var bot: bool = cb == null and "_pos" in me
	var feet: Vector3
	if cb: feet = (cb as Node3D).global_position
	elif bot: feet = me._pos - Vector3(0, 1.5, 0)
	else: return
	var l := to_local(feet)
	var inside := absf(l.x - CX) < IN.x * 0.5 + 0.05 and absf(l.z) < IN.z * 0.5 and l.y > was - 0.6 and l.y < was + IN.y
	if not inside: return
	riders = 1
	if cb:
		if cb == me: (cb as CharacterBody3D).platform_floor_layers &= ~Layers.BODY_BLOCK
		# (b2gate-1106) my desktop body AND MY VR BODY are carried by exactly the car's step (and kept on its floor while it rides).
		# Zeke 11-06 deploy 1, in the headset: pressed R, "the car went up and I fell through the floor". The VR body used to
		# be left to XR Tools' ground tracking, which can't carry it here: the car moves by teleport BEFORE the bodies step
		# (0.75 m a tick at 45 m/s cruise, its floor is 0.2 m thick), so the floor is already up through my legs when the
		# PlayerBody looks for its ground; and going down the car out-accelerates gravity (~12 m/s² on the ramps).
		var vr: bool = cb != me and cb.has_method("teleport")
		if (cb == me or vr) and absf(dy) > 0.0:
			var p := (cb as Node3D).global_position
			var y_to := p.y + dy
			if Lift.state.moving and (cb as CharacterBody3D).velocity.y <= 0.5 and l.y - was < 0.4:
				y_to = to_global(Vector3(0, car_y + 0.001, 0)).y; (cb as CharacterBody3D).velocity.y = 0.0
			# VR: through XR Tools' own body move (the origin, hands + poke body follow; < 2 m a tick: never claimed)
			if vr: cb.teleport(Transform3D((cb as Node3D).global_basis, Vector3(p.x, y_to, p.z)))   # tp-guard: ride (the elevator car)
			else: (cb as Node3D).global_position.y = y_to   # tp-guard: ride (the elevator car)
			# VR: its ground tracking would add the car's step a second time next tick (the floor point it saw moved by dy)
			if vr and cb.get("_previous_ground_node") == car: cb._previous_ground_global.y += dy
		max_carry_err = maxf(max_carry_err, absf(to_local((cb as Node3D).global_position).y - car_y)) if Lift.state.moving else max_carry_err
	else:
		me._pos.y += dy; me._target.y += dy   # tp-guard: ride (the elevator car)
		if Lift.state.moving: me._pos.y = to_global(Vector3(0, car_y + 1.5, 0)).y; me._target.y = me._pos.y   # tp-guard: ride (the elevator car)
		max_carry_err = maxf(max_carry_err, absf(to_local(me._pos).y - 1.5 - car_y)) if Lift.state.moving else max_carry_err

## someone in the doorway (the light curtain): between the landing door and a step inside the car, at that floor
func doorway_blocked(f: int) -> bool:
	var y: float = ys[f]
	var pts := []
	var me = Net.world.player if Net.world else null
	if me != null and is_instance_valid(me) and not (Net.online() and Net.is_server):
		if "_pos" in me: pts.append(me._pos - Vector3(0, 1.2, 0))
		elif me.has_method("get_pose"): pts.append((me.get_pose()["head"] as Transform3D).origin - Vector3(0, 1.2, 0))
	for id in Net._remotes:
		var r = Net._remotes[id]
		if is_instance_valid(r) and r.get("_head"): pts.append((r._head as Node3D).global_position - Vector3(0, 1.2, 0))
	for p in pts:
		var l := to_local(p)
		if l.x > LAND_X - 0.45 and l.x < DOOR_X + 0.45 and absf(l.z) < DOOR_W * 0.5 + 0.05 and l.y > y - 0.6 and l.y < y + DOOR_H: return true
	return false

func _lit_buttons(st: Dictionary) -> void:
	for id in buttons:
		var b = buttons[id]
		if not bool(b.get_meta("live")): continue
		var on := false
		if id == "go%d" % int(st.want) or (st.moving and id == "go%d" % int(st.to)): on = true
		if id == "call%d" % int(st.want): on = true
		var m: StandardMaterial3D = b.get("_cap_mat")
		if m: m.emission_energy_multiplier = 3.0 if on else 0.4

func _displays(st: Dictionary) -> void:
	var alt := car_y
	var fl := "L" if alt < 6.0 else ("R" if alt > ys[1] - 3.0 else str(int(alt / 4.2) + 1))
	var arrow := "▲" if car_v > 0.05 else ("▼" if car_v < -0.05 else " ")
	var spd := absf(car_v)
	display.text = "%s %s   %d m\n%.1f m/s · %d km/h" % [arrow, fl, int(round(alt)), spd, int(round(spd * 3.6))]
	for hd in hall_displays: hd.text = "%s %s" % [arrow, fl]

func _on_lift(ev: Array) -> void:
	if "chime" in ev:
		chimes += 1
		if DisplayServer.get_name() != "headless": _play_chime()

## the arrival chime: a soft two-note "ding-dong" (synthesised once: no asset)
func _play_chime() -> void:
	if _chime == null:
		_chime = AudioStreamPlayer3D.new(); _chime.unit_size = 4.0; _chime.max_distance = 30.0; _chime.volume_db = -6.0
		var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = 22050
		var n := int(22050 * 1.6); var data := PackedByteArray(); data.resize(n * 2)
		for i in n:
			var t := float(i) / 22050.0
			var f := 1318.5 if t < 0.55 else 1046.5
			var t2 := t if t < 0.55 else t - 0.55
			var v := sin(TAU * f * t) * 0.6 + sin(TAU * f * 2.0 * t) * 0.15
			v *= exp(-t2 * 3.2) * minf(1.0, t2 * 400.0)
			data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
		w.data = data; _chime.stream = w; car.add_child(_chime)
	_chime.position = Vector3(-1.5, 2.8, 0)
	_chime.play()

func describe() -> Dictionary:
	var _rk := []; var rel := []                                 # (tests) every remote's head over MY car's floor, this same frame
	for id in Net._remotes:
		var r = Net._remotes[id]
		if is_instance_valid(r) and r.get("_head"): rel.append(snappedf(float(r.elev_rel), 0.01)); _rk.append([int(r.ride_k), snappedf(float(r._floor_rel), 0.01), r._buf.size()])
	return {"remote_rides": _rk, "remote_heads_over_floor": rel, "car_y": snappedf(car_y, 0.01), "car_v": snappedf(car_v, 0.01), "riders": riders, "max_jump": snappedf(max_jump, 0.001),
		"max_carry_err": snappedf(max_carry_err, 0.001), "chimes": chimes, "display": display.text if display else "",
		"door": Rules.door_frac(Lift.state, Lift.now()), "state": Lift.describe(), "ys": ys, "ride_s": Rules.RIDE_S,
		"cruise": snappedf(Rules.cruise(float(ys[1]) - float(ys[0])), 0.01), "buttons": buttons.keys().map(func(k): return [k, bool(buttons[k].get_meta("live"))])}
