extends Node3D
## THE PREMIUM HOLOGRAM KIOSK (holo2-1107, Zeke 11-07 13:3x: "the HoloBoard idea but it must look HIGH-CLASS, not grungy;
## LIVE buttons; first use = the SPLEEF RULES"). Our own build (no Sketchfab mesh):
##   · the BODY: a slim tapered oval column in white ceramic (clearcoat) on a graphite foot, a brushed-gold trim ring, a
##     sloped reading top with a light-bar emitter — solid (Solid.box): you bump into it like any street furniture
##   · the HOLOGRAM PANEL floating over it, tilted back 12° toward the reader: see-through light (holo_fx.gd mix mode, so
##     it reads in daylight), a title, the page body, "page n / N", and a row of LIVE BUTTONS (one per page + ◀ ▶)
##   · BUTTONS take the SAME input as the wrist / big menus: the VR LASER + trigger (XR Tools pointer_event on the UI
##     layer, like point_button.gd), DESKTOP look + click (player_flat → point_press), and a real FINGERTIP POKE — the
##     wrist menu's rule: the tip must come from in FRONT of the button (armed) and push PRESS_DEPTH past its face
##     (one press per approach, a cooldown), so brushing past it sideways does nothing
##   · CONTENT is data: data/holo_content.json "kiosk_pages"[content] = {title, tint, pages: [{tab, title, body}]} — a new
##     kiosk with other content is a JSON entry, no code (holo_places.gd builds them from the "kiosks" list)
## Cost: 4 body draws (1 casts a shadow: the body; rb7d-1117) + 1 panel + 1 button MultiMesh-free set (≤ 5 small boxes) + labels; no shadows from the light parts;
## drawn ≤ VIS m; the fingertip check runs only while the local player is within POKE_M.
signal page_changed(i: int)
signal action(id: String)                ## (spleef-1109) a LIVE ACTION button on the status board ("solo" …) — the owner acts
## THE LIVE STATUS BOARD (spleef-1109, Zeke 11-08 in the headset: "all spleef setting changes / status messages should show ON
## THE HOLOGRAM KIOSK for EVERYBODY to see" — he couldn't read the personal yellow corner text). Content with "live": true gets
## a dark, OPAQUE board over the hologram: big white words, short lines (set_live), + the content's "actions" as buttons on
## it (same laser / click / fingertip rules as the page buttons). Everyone in the world sees the same board (the owner sets it
## from synced state on every peer).
const LIVE := Vector2(1.1, 0.46)         ## m — the status board
const LIVE_GAP := 0.05                   ## over the hologram panel's top edge
const LIVE_PX := 0.0013                  ## × font 40 ≈ 5.2 cm lines: readable across the waiting area
const LIVE_LINES := 5
const HoloFx := preload("res://scripts/holo_fx.gd")
const SkyGuide := preload("res://scripts/sky_guide.gd")
const SKY_EVERY := 1.0                   ## s between the sky guide's live-board refreshes
var _sky := false
var _sky_t := 0.0
const CONTENT := "res://data/holo_content.json"
const PANEL := Vector2(1.0, 0.64)        ## m — the hologram panel
const PANEL_Y := 1.58                    ## its centre over the floor
const PANEL_TILT := deg_to_rad(12.0)
const PANEL_Z := 0.03                    ## over the kiosk's FRONT edge: in reach of a hand without leaning over the column
const EMIT_Z := -0.06                    ## the emitter bar on the sloped top
const BTN := Vector2(0.27, 0.075)
const BTN_Y := -0.255                    ## the button row (panel-local)
const PRESS_DEPTH := 0.01                ## fingertip this far past a button's face = pressed
const COOLDOWN := 0.35
const POKE_M := 2.5
const VIS := 90.0
var content_id := "spleef_rules"
var data: Dictionary = {}
var page := 0
var panel: Node3D
var title_lbl: Label3D
var body_lbl: Label3D
var page_lbl: Label3D
var buttons: Array = []                  ## [{id, pos: Vector2 (panel-local), node, mesh}]
var presses: Array = []                  ## (tests) every press: [id, how]
var test_tips: Array = []                ## (tests) fingertip points (world) used instead of the local player's
var tint := Color(0.37, 0.88, 1.0)
var live_board: Node3D                   ## (spleef-1109) the status board (null unless the content is "live")
var live_lbl: Label3D
var live_text := ""
var _armed := {}
var _cool := 0.0
var _m_btn: ShaderMaterial
var _m_btn_on: ShaderMaterial

static var _content := {}
static func content() -> Dictionary:
	if _content.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string(CONTENT))
		_content = j if j is Dictionary else {"kiosk_pages": {}}
	return _content

func setup(cfg: Dictionary) -> Node3D:
	content_id = str(cfg.get("content", content_id))
	name = "HoloKiosk_" + str(cfg.get("id", content_id))
	return self

func _ready() -> void:
	data = (content().get("kiosk_pages", {}) as Dictionary).get(content_id, {"title": content_id, "pages": [{"tab": "INFO", "title": content_id, "body": ""}]})
	if str(data.get("source", "")) == "sky":                 # (d7c-small-1115) the SKY GUIDE: its pages come from the sky maths
		data = data.duplicate(); data["pages"] = SkyGuide.pages(); _sky = true
	if data.has("tint"): tint = Color(str(data.tint))
	add_to_group("holo_kiosk")
	_body()
	_panel()
	if bool(data.get("live", false)): _live()
	set_page(0)

# ---------------------------------------------------------------- the physical kiosk (clean, premium)
func _pbr(c: Color, rough: float, metal: float, coat := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal
	if coat: m.clearcoat_enabled = true; m.clearcoat = 0.6; m.clearcoat_roughness = 0.1
	return m

func _merge(nm: String, parts: Array, m: Material, shadow := true) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts: st.append_from(p[0], 0, p[1])
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = st.commit(); mi.material_override = m
	mi.visibility_range_end = VIS
	if not shadow: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _body() -> void:
	var oval := Basis.from_scale(Vector3(1.55, 1.0, 1.0))
	var col := CylinderMesh.new(); col.top_radius = 0.15; col.bottom_radius = 0.24; col.height = 0.98; col.radial_segments = 40
	var top := BoxMesh.new(); top.size = Vector3(0.66, 0.045, 0.36)
	var tilt := Basis(Vector3.RIGHT, PANEL_TILT)
	var white := _merge("KioskBody", [[col, Transform3D(oval, Vector3(0, 0.53, 0))], [top, Transform3D(tilt, Vector3(0, 1.04, 0.0))]],
		_pbr(Color(0.9, 0.9, 0.92), 0.22, 0.0, true))
	Solid.box(white)
	var foot := CylinderMesh.new(); foot.top_radius = 0.33; foot.bottom_radius = 0.36; foot.height = 0.04; foot.radial_segments = 40
	# (rb7d-1117) the 4 cm foot disc + the two thin gold rings cast NO shadow (one on the floor under itself, rings hugging the
	# column: nothing to see) — they were 2 of the kiosk's 3 shadow draws (xr/renderbudget temple_fire 359 → 362 > 360, the
	# sky guide kiosk 6 m behind the camera inside the sun's shadow range); the body keeps its shadow
	_merge("KioskFoot", [[foot, Transform3D(oval, Vector3(0, 0.02, 0))]], _pbr(Color(0.05, 0.055, 0.06), 0.35, 0.6), false)
	Solid.decor(get_node("KioskFoot"))
	var ring := TorusMesh.new(); ring.inner_radius = 0.235; ring.outer_radius = 0.255; ring.rings = 40
	var ring2 := TorusMesh.new(); ring2.inner_radius = 0.148; ring2.outer_radius = 0.162; ring2.rings = 40
	_merge("KioskGold", [[ring, Transform3D(oval, Vector3(0, 0.07, 0))], [ring2, Transform3D(oval, Vector3(0, 1.005, 0))]],
		_pbr(Color(1.0, 0.8, 0.45), 0.28, 1.0), false)
	Solid.decor(get_node("KioskGold"))
	var bar := BoxMesh.new(); bar.size = Vector3(0.52, 0.012, 0.035)
	var lm := StandardMaterial3D.new(); lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; lm.albedo_color = tint
	_merge("KioskEmitter", [[bar, Transform3D(tilt, Vector3(0, 1.07, EMIT_Z))]], lm, false)
	Solid.decor(get_node("KioskEmitter"))
	# the projection: a faint additive fan of light from the emitter up to the panel's lower edge
	var fan := ArrayMesh.new(); var a := []; a.resize(Mesh.ARRAY_MAX)
	var y0 := 1.075; var y1 := PANEL_Y - PANEL.y * 0.5 * cos(PANEL_TILT)
	var z1 := PANEL_Z + PANEL.y * 0.5 * sin(PANEL_TILT)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.26, y0, EMIT_Z), Vector3(0.26, y0, EMIT_Z), Vector3(PANEL.x * 0.5, y1, z1), Vector3(-PANEL.x * 0.5, y1, z1)])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	fan.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var fmi := MeshInstance3D.new(); fmi.name = "KioskBeam"; fmi.mesh = fan
	fmi.material_override = HoloFx.material(tint, true, 0.5, 30.0, 0.0, 0.05)
	fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; fmi.visibility_range_end = VIS
	add_child(fmi); Solid.decor(fmi)

# ---------------------------------------------------------------- the hologram panel + its live buttons
func _panel() -> void:
	panel = Node3D.new(); panel.name = "HoloPanel"; panel.position = Vector3(0, PANEL_Y, PANEL_Z)
	panel.basis = Basis(Vector3.RIGHT, -PANEL_TILT); add_child(panel)
	var pm := BoxMesh.new(); pm.size = Vector3(PANEL.x, PANEL.y, 0.012)
	var pmi := MeshInstance3D.new(); pmi.name = "PanelLight"; pmi.mesh = pm
	pmi.material_override = HoloFx.material(tint, false, 0.21, 40.0, 1.3, 0.16)
	pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; pmi.visibility_range_end = VIS
	panel.add_child(pmi); Solid.decor(pmi)
	title_lbl = _label(48, 0.0019, Vector3(0, 0.255, 0.012), Color(1, 1, 1))
	page_lbl = _label(22, 0.0012, Vector3(0.43, 0.27, 0.012), Color(1, 1, 1, 0.7)); page_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	page_lbl.position.x = 0.46
	body_lbl = _label(30, 0.0011, Vector3(0, 0.0, 0.012), Color(0.92, 0.98, 1.0))      # ~3.3 cm capitals: readable at arm's length
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; body_lbl.width = PANEL.x * 0.92 / 0.0011
	body_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; body_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER   # (d7c-small-1115, Zeke 11-14 23:08 "not centered")
	# (DK-135, Zeke 11-13 13:10 "the words come off of the screen": the title "AURELION · DEFENSE DIVISION" was 1.6 m on this
	# 1.0 m panel) every label is printed on the PANEL's face, in its own band; set_page/set_live fit() them after each change
	var many: bool = (data.get("pages", []) as Array).size() > 1
	var hx := PANEL.x * 0.5 - 0.02; var hy := PANEL.y * 0.5 - 0.015
	TextBoard.screen(title_lbl, pmi, Rect2(-hx, 0.2, (hx + 0.3) if many else 2.0 * hx, hy - 0.2))
	TextBoard.screen(page_lbl, pmi, Rect2(0.3, 0.2, hx - 0.3, hy - 0.2))
	TextBoard.screen(body_lbl, pmi, Rect2(-hx, (BTN_Y + BTN.y * 0.5 + 0.01) if many else -hy, 2.0 * hx, 0.2 - ((BTN_Y + BTN.y * 0.5 + 0.01) if many else -hy)))
	_m_btn = HoloFx.material(tint, false, 0.4, 60.0, 0.9, 0.18)
	_m_btn_on = HoloFx.material(tint.lerp(Color.WHITE, 0.45), false, 0.4, 60.0, 1.2, 0.55)
	var pages: Array = data.get("pages", [])
	var n := pages.size()
	# (smallfix-1109) ONE page = nothing to switch: no ◀ / tab / ▶ buttons and no "1 / 1" — 7 fewer draws (the glass case's
	# kiosk is in xr/renderbudget's lumen_tower_gallery view: +11 draws with them, over its ceiling)
	if n <= 1:
		page_lbl.visible = false
		return
	var ids := ["prev"]
	for i in n: ids.append("page:%d" % i)
	ids.append("next")
	var w_small := 0.09
	var bw := minf(BTN.x, (PANEL.x * 1.06 - w_small * 2.0 - 0.02 * (n + 1)) / maxf(1, n))   # (spleef-1109) 4+ tabs still fit the panel
	var total := w_small * 2.0 + bw * n + 0.02 * (n + 1)
	var x := -total * 0.5
	for id in ids:
		var w := w_small if id in ["prev", "next"] else bw
		var txt := "◀" if id == "prev" else ("▶" if id == "next" else str(pages[int(id.substr(5))].get("tab", "PAGE")))
		_button(id, Vector2(x + w * 0.5, BTN_Y), Vector2(w, BTN.y), txt, null, 26 if w >= 0.25 or id in ["prev", "next"] else 22)
		x += w + 0.02

func _label(fs: int, px: float, at: Vector3, c: Color) -> Label3D:
	var l := Label3D.new(); l.font_size = fs; l.pixel_size = px; l.position = at; l.modulate = c; TextBoard.mounted(l, self)
	l.outline_size = 0; l.double_sided = false; l.render_priority = 3; l.visibility_range_end = VIS * 0.6
	l.shaded = false
	panel.add_child(l)
	return l

func _button(id: String, pos: Vector2, size: Vector2, txt: String, parent: Node3D = null, fs := 26) -> void:
	if parent == null: parent = panel
	var sb := StaticBody3D.new(); sb.name = "Btn_" + id.replace(":", "_")
	sb.set_script(load("res://scripts/holo_kiosk_button.gd"))
	sb.set("kiosk", self); sb.set("id", id)
	sb.collision_layer = Layers.UI; sb.collision_mask = 0
	sb.position = Vector3(pos.x, pos.y, 0.008)
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(size.x, size.y, 0.03); cs.shape = bs; sb.add_child(cs)
	var bm := BoxMesh.new(); bm.size = Vector3(size.x, size.y, 0.008)
	var mi := MeshInstance3D.new(); mi.mesh = bm; mi.material_override = _m_btn
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS * 0.6
	sb.add_child(mi); Solid.decor(mi)
	var l := Label3D.new(); l.text = txt; l.font_size = fs; l.pixel_size = 0.0011; l.position = Vector3(0, 0, 0.007); TextBoard.mounted(l, self)
	l.render_priority = 4; l.shaded = false; l.outline_size = 0; l.visibility_range_end = VIS * 0.6; sb.add_child(l)
	parent.add_child(sb)
	TextBoard.screen(l, mi); TextBoard.fit(l)            # (DK-135) the cap's words fit the cap
	buttons.append({"id": id, "pos": pos, "size": size, "node": sb, "mesh": mi, "parent": parent})

## (spleef-1109) the LIVE STATUS BOARD: an opaque near-black plate over the hologram (high contrast in daylight, unlike the
## see-through panel), white text, a tint rim; the content's "actions" are buttons along its bottom edge
func _live() -> void:
	live_board = Node3D.new(); live_board.name = "LiveBoard"
	var top_y := PANEL_Y + PANEL.y * 0.5 * cos(PANEL_TILT)
	live_board.position = Vector3(0, top_y + LIVE_GAP + LIVE.y * 0.5 * cos(PANEL_TILT), PANEL_Z - (PANEL.y * 0.5 + LIVE_GAP + LIVE.y * 0.5) * sin(PANEL_TILT))
	live_board.basis = Basis(Vector3.RIGHT, -PANEL_TILT); add_child(live_board)
	var bm := BoxMesh.new(); bm.size = Vector3(LIVE.x, LIVE.y, 0.01)
	var plate := MeshInstance3D.new(); plate.name = "LivePlate"; plate.mesh = bm
	var pm := StandardMaterial3D.new(); pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; pm.albedo_color = Color(0.02, 0.03, 0.045)
	pm.emission_enabled = false; plate.material_override = pm
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; plate.visibility_range_end = VIS
	live_board.add_child(plate); Solid.decor(plate)
	live_lbl = Label3D.new(); live_lbl.name = "LiveText"; live_lbl.font_size = 40; live_lbl.pixel_size = LIVE_PX; TextBoard.mounted(live_lbl, self)
	live_lbl.position = Vector3(0, 0.035, 0.007); live_lbl.modulate = Color(1, 1, 1); live_lbl.outline_size = 0
	live_lbl.shaded = false; live_lbl.double_sided = false; live_lbl.render_priority = 3; live_lbl.visibility_range_end = VIS
	live_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; live_lbl.width = LIVE.x * 0.94 / LIVE_PX
	live_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; live_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	live_lbl.text = str(data.get("live_idle", ""))
	live_board.add_child(live_lbl)
	# its band: above the action buttons' top edge (−LIVE.y/2 + 0.05 + 0.035) to 1 cm under the plate's top — 5 lines of
	# 40 × LIVE_PX (holo2 H3b: ≥ 5 cm glyphs) fill it exactly as designed, so fit() only acts on an over-long line
	var lb := -LIVE.y * 0.5 + 0.085
	TextBoard.screen(live_lbl, plate, Rect2(-LIVE.x * 0.48, lb, LIVE.x * 0.96, LIVE.y * 0.5 - 0.01 - lb))
	TextBoard.fit(live_lbl)
	_action_strip()

## (d7c-small-1115, Zeke VR 11-14 23:06 "PLAY SOLO is so tall I can't tap it" + 23:09 "I should be able to choose the rules
## from this kiosk") the content's ACTIONS live on a CONTROL STRIP just under the hologram panel — chest height (~1.1–1.25 m)
## instead of the status board's bottom edge (~1.96 m). Tilted like the panel, in front of the column's sloped top. Actions
## carry a "row" (0 = the upper row, the default; 1 = the lower one); a row's buttons share its width (≤ the panel's).
const STRIP_GAP := 0.015                 ## under the panel's lower edge
const STRIP_ROW := 0.075                 ## row height
const STRIP_ROW_GAP := 0.02
func _action_strip() -> void:
	var acts: Array = data.get("actions", [])
	if acts.is_empty(): return
	var strip := Node3D.new(); strip.name = "ActionStrip"
	strip.position = panel.position; strip.basis = panel.basis; add_child(strip)
	var rows := {}
	for a in acts: (rows.get_or_add(int(a.get("row", 0)), []) as Array).append(a)
	var keys := rows.keys(); keys.sort()
	for ri in keys.size():
		var row: Array = rows[keys[ri]]
		var y := -PANEL.y * 0.5 - STRIP_GAP - STRIP_ROW * 0.5 - ri * (STRIP_ROW + STRIP_ROW_GAP)
		var gap := 0.02
		var w := minf(0.34, (PANEL.x - gap * (row.size() - 1)) / row.size())
		var x := -(w * row.size() + gap * (row.size() - 1)) * 0.5
		for a in row:
			_button("act:" + str(a.get("id", "")), Vector2(x + w * 0.5, y), Vector2(w, STRIP_ROW), str(a.get("label", "")), strip, 30 if w >= 0.25 else 24)
			x += w + gap

## (spleef-1109) the status board's words — short lines, the first is the headline (≤ LIVE_LINES kept)
func set_live(lines: Array) -> void:
	if live_lbl == null: return
	var keep := lines.filter(func(l): return str(l).strip_edges() != "").slice(0, LIVE_LINES)
	var t := "\n".join(keep.map(func(l): return str(l)))
	if t == live_text: return
	live_text = t; live_lbl.text = t
	TextBoard.fit(live_lbl)

func page_count() -> int: return (data.get("pages", []) as Array).size()

func set_page(i: int) -> void:
	var n := page_count()
	if n == 0: return
	page = posmod(i, n)
	var pg: Dictionary = data.pages[page]
	title_lbl.text = "%s  ·  %s" % [str(data.get("title", "")), str(pg.get("title", ""))]
	body_lbl.text = str(pg.get("body", ""))
	page_lbl.text = "%d / %d" % [page + 1, n]
	for l in [title_lbl, body_lbl, page_lbl]: TextBoard.fit(l)     # (DK-135) every page's words fit their band of the panel
	for b in buttons:
		(b.mesh as MeshInstance3D).material_override = _m_btn_on if b.id == "page:%d" % page else _m_btn
	page_changed.emit(page)

## (d7c-small-1115) the day phase the sky guide reads: the world's (server-synced) daynight, else test_phase
var test_phase := -1.0
func sky_phase() -> float:
	if test_phase >= 0.0: return test_phase
	var net = get_node_or_null("/root/Net")
	var w = net.get("world") if net else null
	var dn = w.get("daynight") if w else null
	return float(dn.phase) if dn and dn.get("phase") != null else 0.0

## a button fired (laser / click / fingertip — `how` says which; the tests read `presses`)
func press(id: String, how := "laser") -> void:
	presses.append([id, how])
	if id == "prev": set_page(page - 1)
	elif id == "next": set_page(page + 1)
	elif id.begins_with("page:"): set_page(int(id.substr(5)))
	elif id.begins_with("act:"): action.emit(id.substr(4))

# ---------------------------------------------------------------- the fingertip poke (the wrist menu's rule)
func _tips() -> Array:
	if not test_tips.is_empty(): return test_tips
	var me = Net.world.player if Net.world else null
	if me == null or not (me is Node3D) or (me as Node3D).global_position.distance_to(global_position) > POKE_M: return []
	var out := []
	var ob = me.get("own_body")
	if not me.has_method("_palm_pose"): return []                    # (desktop: look + click, no fingertips)
	for h in 2:
		# the palm-pose fingertip (9.5 cm out along the fingers — what hand_presser + the wrist menu's poke use: it follows MY
		# real hand); my avatar's index tip instead only while the two agree (≤ 4 cm) — at full stretch the arm's IK can't
		# follow the controller and the drawn finger lags behind the real one (xr/kiosk K1: 7 cm short at arm's length)
		var ptip: Vector3 = me._palm_pose(h) * Vector3(0, 0, -0.095)
		var tip: Vector3 = ptip
		if ob and ob.get("ready_ok") and ob.visible:
			var it = ob.index_tip[h]
			if it is Vector3 and (it as Vector3).distance_to(ptip) < 0.04: tip = it
		out.append(tip)
	for hp in get_tree().get_nodes_in_group("held_presser"):        # (guns8d-1121) a held gun's muzzle pokes like a fingertip (held_presser.gd)
		out.append((hp.get_segment() as Array)[1])
	return out

func _process(dt: float) -> void:
	_cool = maxf(0.0, _cool - dt)
	if _sky:
		_sky_t -= dt
		if _sky_t <= 0.0: _sky_t = SKY_EVERY; set_live(SkyGuide.lines(sky_phase()))
	var tips := _tips()
	if tips.is_empty():
		if not _armed.is_empty(): _armed.clear()
		return
	poke_step(tips)

## one fingertip frame (tests call it directly with world points)
func poke_step(tips: Array) -> void:
	for ti in tips.size():
		var lps := {}
		for b in buttons:
			var par: Node3D = b.get("parent", panel)
			if not lps.has(par): lps[par] = par.to_local(tips[ti])
			var lp: Vector3 = lps[par]
			var key := "%d:%s" % [ti, b.id]
			var p: Vector2 = b.pos; var s: Vector2 = b.size
			var inside := absf(lp.x - p.x) < s.x * 0.5 and absf(lp.y - p.y) < s.y * 0.5
			var z := lp.z - 0.012                     # the button's face
			if not inside or z < -0.06 or z > 0.10: _armed.erase(key); continue
			if z > PRESS_DEPTH * 0.5: _armed[key] = true
			elif z <= -PRESS_DEPTH and _armed.get(key, false) and _cool <= 0.0:
				_armed.erase(key); _cool = COOLDOWN
				Haptics.click()
				press(str(b.id), "finger")

## (tests) a button's face centre in world space
func button_world(id: String) -> Vector3:
	for b in buttons:
		if b.id == id: return (b.get("parent", panel) as Node3D).to_global(Vector3(b.pos.x, b.pos.y, 0.012))
	return Vector3.ZERO

func describe() -> Dictionary:
	return {"content": content_id, "page": page, "pages": page_count(), "buttons": buttons.map(func(b): return b.id),
		"title": title_lbl.text if title_lbl else "", "presses": presses.size(), "live": live_text, "at": [global_position.x, global_position.y, global_position.z]}
