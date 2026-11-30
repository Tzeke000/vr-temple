extends Node3D
## THE DJ LAPTOP (stage2-1105 S5, Zeke 11-05): a laptop on the deck + a floating screen that MIRRORS THE DJ'S REAL PC SCREEN.
## ★ LOCAL-ONLY, BY CONSTRUCTION: the picture is captured and drawn only on this player's own client. Nothing in here talks
##   to the network — no RPCs, no Net calls, no sockets, no files — it reads the shared mix state (DJ.mixer.dj) only to know
##   whether *I* am the DJ. Other players see a dark laptop lid. (mp/laptopmp: every datagram the client sends while it runs
##   is inspected; unit/dj_laptop_unit: this file holds no network/file API at all.)
## OFF until the DJ turns it on (the button on the laptop: desktop E or a VR press). Turns itself off when someone else
## takes the decks. Capture: DisplayServer.screen_get_image (Windows + Linux X11; macOS needs the screen-recording
## permission; Wayland gives nothing ⇒ "not available here") at CAP_FPS, downscaled to CAP_W, ON A WORKER THREAD (the grab
## is ~35 ms at 1600×1200 on X11 — a VR frame is 8 ms); the main thread only uploads the finished picture. In VR (PCVR) the same picture: the desktop the headset game runs on.
## env IRIS_LAPTOP_SOURCE=test: a synthetic noise picture instead of the screen (headless bots have no screen; the leak test).
const CAP_FPS := 4.0
const CAP_W := 640                     ## (960 wide cost the main thread 3.5–3.9 ms per upload; 640 ≈ half)
const AT := Vector3(1.48, 1.42, -1.0)        ## its stand, past the shelf's end on the DJ's left (stage_mixer SHELF_AT/SHELF)
const PANEL_AT := Vector3(1.25, 2.0, -0.35)  ## the floating screen: up + to the left of the DJ's view of the crowd
const PANEL_W := 0.9
const DJ_HEAD := Vector3(0.0, 1.65, -1.5)    ## where the DJ's head is (mixer-local: behind the shelf, facing +Z)

var on := false
var frames := 0
var last_ms := 0.0               ## (tests/perf) the last grab's cost ON THE WORKER thread
var worst_ms := 0.0
var main_ms := 0.0               ## (tests/perf) the main thread's cost per frame shown (the texture upload)
var worst_main_ms := 0.0
var _task := -1
var _ready_img: Image
var source := ""                 ## "screen" | "test" | "" (none yet)
var why_off := ""                ## why the last turn-on was refused / failed
var _tex: ImageTexture
var _img: Image
var _t := 0.0
var _scr_mat: StandardMaterial3D
var _panel: MeshInstance3D
var _lab: Label3D
var _lid_lab: Label3D
var _test_seed := 0

func _ready() -> void:
	add_to_group("dj_laptop")
	position = AT
	var stand := MeshInstance3D.new(); var sm := BoxMesh.new(); sm.size = Vector3(0.4, 1.4, 0.3); stand.mesh = sm
	stand.position = Vector3(0, -0.7, 0); stand.material_override = _mat(Color(0.06, 0.06, 0.08)); add_child(stand); Solid.box(stand)
	var base := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.34, 0.018, 0.24); base.mesh = bm
	base.position = Vector3(0, 0.009, 0); base.material_override = _mat(Color(0.55, 0.56, 0.6), 0.6); add_child(base); Solid.decor(base)
	# the lid: hinged at the base's crowd-side edge, opened toward the DJ (the DJ stands at −Z, faces +Z)
	var lid := Node3D.new(); lid.position = Vector3(0, 0.018, 0.12); lid.rotation.x = deg_to_rad(15.0); add_child(lid)
	var back := MeshInstance3D.new(); var lm := BoxMesh.new(); lm.size = Vector3(0.34, 0.22, 0.008); back.mesh = lm
	back.position = Vector3(0, 0.11, 0.004); back.material_override = _mat(Color(0.55, 0.56, 0.6), 0.6); lid.add_child(back); Solid.decor(back)
	var scr := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(0.31, 0.19); scr.mesh = qm
	scr.position = Vector3(0, 0.11, -0.001); scr.rotation.y = PI; lid.add_child(scr); Solid.decor(scr)
	_scr_mat = StandardMaterial3D.new(); _scr_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; _scr_mat.albedo_color = Color(0.02, 0.02, 0.03)
	scr.material_override = _scr_mat; scr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lid_lab = Label3D.new(); _lid_lab.pixel_size = 0.0006; _lid_lab.font_size = 24; _lid_lab.outline_size = 6; TextBoard.mounted(_lid_lab, lid)
	_lid_lab.position = Vector3(0, 0.11, -0.003); _lid_lab.rotation.y = PI; lid.add_child(_lid_lab)
	# the floating screen (only drawn while on)
	_panel = MeshInstance3D.new(); var pq := QuadMesh.new(); pq.size = Vector2(PANEL_W, PANEL_W * 9.0 / 16.0); _panel.mesh = pq
	_panel.position = PANEL_AT - AT; _panel.material_override = _scr_mat; _panel.visible = false
	_panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(_panel); Solid.decor(_panel)
	# its face (+Z, a quad's front) toward the DJ's head — in the LOCAL frame (look_at_from_position is global: it threw the
	# screen off to the world origin)
	_panel.transform = Transform3D(Basis.looking_at(DJ_HEAD - PANEL_AT, Vector3.UP, true), PANEL_AT - AT)
	# the button
	var b := Node3D.new(); b.set_script(load("res://scripts/press_button.gd"))
	b.cap_r = 0.02; b.bare = true; b.color = Color(0.3, 0.9, 1.0); b.position = Vector3(0.0, 0.018 - 0.055, -0.09)
	b.set_meta("label", "LAPTOP"); add_child(b); b.pressed.connect(toggle)
	_lab = Label3D.new(); _lab.pixel_size = 0.0005; _lab.font_size = 24; _lab.outline_size = 6; TextBoard.board(_lab)
	_lab.position = Vector3(0, 0.07, -0.16); _lab.rotation.y = PI; add_child(_lab)
	_refresh()

func _mat(c: Color, metal := 0.2) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.45; m.metallic = metal; return m

## may I turn it on? Only the DJ (or anyone while the decks are free) — it's always MY screen on MY client either way
func may_use() -> bool:
	var dj := int(DJ.mixer.get("dj", 0))
	return dj == 0 or multiplayer.multiplayer_peer == null or dj == multiplayer.get_unique_id()

func toggle() -> void:
	set_on(not on)

func set_on(v: bool) -> bool:
	why_off = ""
	if v and not may_use():
		why_off = "only the DJ"; _refresh(); return false
	if v and not _can_capture():
		why_off = "screen capture isn't available on this system"; _refresh(); return false
	on = v; _t = 0.0
	if not on:
		_img = null; _ready_img = null; _scr_mat.albedo_texture = null; _scr_mat.albedo_color = Color(0.02, 0.02, 0.03)   # forget the picture
	_refresh()
	return true

func _can_capture() -> bool:
	if OS.get_environment("IRIS_LAPTOP_SOURCE") == "test": return true
	return DisplayServer.get_name() != "headless" and DisplayServer.has_feature(DisplayServer.FEATURE_SCREEN_CAPTURE)

func _refresh() -> void:
	_panel.visible = on
	_lab.text = ("LAPTOP: MY SCREEN ON (only you see it)" if on else "LAPTOP: OFF — press to mirror your PC screen") + (("\n" + why_off) if why_off != "" else "")
	_lid_lab.text = "" if on else "(private)"

func _process(delta: float) -> void:
	if not on: return
	if not may_use():
		set_on(false); why_off = "someone else is DJing"; _refresh(); return
	if _ready_img:                                    # a grab finished on the worker: upload it (main thread, ~1 ms)
		var img: Image = _ready_img; _ready_img = null
		var t0 := Time.get_ticks_usec()
		if _tex and _img and _img.get_size() == img.get_size(): _tex.update(img)
		else: _tex = ImageTexture.create_from_image(img)
		_img = img; frames += 1
		_scr_mat.albedo_texture = _tex; _scr_mat.albedo_color = Color.WHITE
		main_ms = (Time.get_ticks_usec() - t0) / 1000.0; worst_main_ms = maxf(worst_main_ms, main_ms)
	_t -= delta
	if _t > 0.0 or _task >= 0: return
	_t = 1.0 / CAP_FPS
	_task = WorkerThreadPool.add_task(_grab_task)     # the grab (XGetImage / BitBlt) + downscale: ~35 ms at 1600×1200 — OFF the main thread

func _grab_task() -> void:
	var t0 := Time.get_ticks_usec()
	var img := _grab()
	if img != null and not img.is_empty():
		if img.get_width() > CAP_W: img.resize(CAP_W, maxi(1, int(img.get_height() * float(CAP_W) / img.get_width())), Image.INTERPOLATE_BILINEAR)
		if img.get_format() != Image.FORMAT_RGB8: img.convert(Image.FORMAT_RGB8)
	last_ms = (Time.get_ticks_usec() - t0) / 1000.0; worst_ms = maxf(worst_ms, last_ms)
	_done.call_deferred(img)

func _done(img: Image) -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if on and img != null and not img.is_empty(): _ready_img = img

func _grab() -> Image:
	if OS.get_environment("IRIS_LAPTOP_SOURCE") == "test":
		source = "test"; _test_seed += 1
		var rng := RandomNumberGenerator.new(); rng.seed = 0x1A9709 + _test_seed
		var bytes := PackedByteArray(); bytes.resize(320 * 180 * 3)
		for i in bytes.size(): bytes[i] = rng.randi() & 0xFF
		return Image.create_from_data(320, 180, false, Image.FORMAT_RGB8, bytes)
	source = "screen"
	return DisplayServer.screen_get_image(DisplayServer.window_get_current_screen())

## (tests) the state + a sample of the picture's bytes (the leak test searches every outgoing datagram for them)
func describe() -> Dictionary:
	var d := {"on": on, "frames": frames, "source": source, "why_off": why_off, "may_use": may_use(), "panel_visible": _panel.visible, "panel_at": [snappedf(_panel.global_position.x, 0.01), snappedf(_panel.global_position.y, 0.01), snappedf(_panel.global_position.z, 0.01)],
		"panel_faces_dj": _panel.global_basis.z.dot((get_parent().to_global(DJ_HEAD) - _panel.global_position).normalized()) > 0.9 if is_inside_tree() and get_parent() is Node3D else false,
		"last_ms": snappedf(last_ms, 0.01), "worst_ms": snappedf(worst_ms, 0.01), "main_ms": snappedf(main_ms, 0.01), "worst_main_ms": snappedf(worst_main_ms, 0.01), "size": [_img.get_width(), _img.get_height()] if _img else []}
	if _img:
		var data := _img.get_data(); var rows := []
		var stride := _img.get_width() * 3
		for r in [10, 60, 120]:
			if (r + 1) * stride <= data.size(): rows.append(data.slice(r * stride, r * stride + 48).hex_encode())
		d["sample_rows"] = rows
	return d
