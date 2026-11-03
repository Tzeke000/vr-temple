extends Node3D
## VR Iris — the temple. An open stone temple you stand in, the iris-eye hovering over a central dais,
## a dusk sky and fireflies. Works in the headset (OpenXR) or as a flat preview/window on a monitor.
## Stage 2+ (grab physics, avatars, full-body, multiplayer) builds on this.

const AVATAR_PATH := "res://assets/iris_eye_body.glb"
const EYE_HEIGHT := 1.6
const AVATAR_SIZE := 1.1
## Temple ×4 wide (Zeke 10-23: "the latter" = 4× the width, ~16× the floor): 56 m across.
const COLUMN_COUNT := 32
const RING_RADIUS := 28.0
const COL_H := 9.0
const YARD_R := 110.0
const SPAWN := Vector3(0, 0, 9.0)          # facing the dais (-Z)

var _avatar: Node3D
var _t := 0.0
var _xr := false
var _frames := 0
var _preview := ""
var spawn: Node
var _sun: DirectionalLight3D
var _env: Environment
var _sky_mat: Material
var daynight: Node
var player: Node   ## the local player rig (player_flat.gd or rig_xr.gd)

func _ready() -> void:
	var _bp: Node = null
	if OS.get_environment("IRIS_BOOT_PROBE") != "":      # (client-1031) boot / first-view hitch probe — tests only
		_bp = Node.new(); _bp.set_script(load("res://scripts/boot_probe.gd")); _bp.name = "BootProbe"; _bp.set("w", self)
		_bp.build_begin_ms = Time.get_ticks_msec()
		get_tree().root.add_child.call_deferred(_bp)
	_bt = Time.get_ticks_msec(); _yielded = _bt
	if _async_build():                               # (client-1031) a player: build across frames under the loading cover
		_load = Node3D.new(); _load.set_script(load("res://scripts/client_load.gd")); _load.set("world", self)
		_load.set("vr", LaunchMode.requested() != "desktop" and LaunchMode.xr_available())
		add_child(_load)
		PhysicsServer3D.set_active(false)            # nothing falls/settles onto a floor that isn't built yet
		var dbg := CanvasLayer.new(); dbg.set_script(load("res://scripts/client_debug.gd")); dbg.name = "ClientDebug"; get_tree().root.add_child.call_deferred(dbg)   # F9 (11-02)
		await _load.wait_shown()                     # (11-02) the loading screen is in the headset BEFORE the build freezes the loop
		_bt = Time.get_ticks_msec(); _yielded = _bt
	else:
		Surfaces.tag_tree.call_deferred(self)          # every floor/table/wall gets its surface material (grip, bounce, rolling)
	# headless (the dedicated server + my body) has no screen: don't spin the main loop flat out (load test
	# 10-23: an uncapped headless loop burned 0.7–1.3 cores doing nothing). Physics still ticks at its own rate.
	if DisplayServer.get_name() == "headless" and Net.arg("nettest") == "" and OS.get_environment("IRIS_NO_FPS_CAP") == "":
		Engine.max_fps = 60 if Net.arg("server") != "" else 30
	if Net.arg("perfstats") != "": _perfstats.call_deferred()
	_build_sky_and_light()
	await _bstep("sky", 0.03)
	_build_temple()
	await _bstep("temple", 0.12)
	_build_motes()
	_avatar = null                               # my eye now walks around as ME (rig_iris)
	var crystal := Node3D.new(); crystal.set_script(load("res://scripts/energy_crystal.gd")); crystal.name = "EnergyCrystal"
	crystal.position = Vector3(0, 2.8, 0); add_child(crystal)
	await _bstep("crystal", 0.14)
	spawn = Node.new(); spawn.set_script(load("res://scripts/spawn_manager.gd"))
	spawn.name = "SpawnManager"
	add_child(spawn)
	_preview = OS.get_environment("IRIS_PREVIEW")
	Net.world = self
	# day / night cycle (server keeps the time; hosts can cheat it)
	daynight = Node.new(); daynight.set_script(load("res://scripts/daynight.gd")); daynight.name = "DayNight"
	daynight.world = self; daynight.sun = _sun; daynight.env = _env; daynight.sky_mat = _sky_mat
	var moon := DirectionalLight3D.new(); moon.light_color = Color(0.6, 0.7, 1.0); moon.rotation_degrees = Vector3(-55, -120, 0)
	moon.shadow_enabled = true; add_child(moon); daynight.moon = moon
	add_child(daynight)
	_place_pedestal()
	_build_playground()
	_build_easel()
	_build_torches()
	_build_overgrowth()
	await _bstep("yard", 0.25)
	var aroom := Node3D.new(); aroom.set_script(load("res://scripts/avatar_room.gd")); aroom.name = "AvatarRoom"
	aroom.position = AVATAR_ROOM_POS
	aroom.rotation.y = atan2(-aroom.position.x, -aroom.position.z)   # doorway faces the temple
	add_child(aroom)
	await _bstep("avatar room", 0.30)
	var barr := Node3D.new(); barr.set_script(load("res://scripts/barracks_room.gd")); barr.name = "BarracksRoom"
	barr.position = BARRACKS_POS
	barr.rotation.y = atan2(-barr.position.x, -barr.position.z)     # entry wall faces the temple
	add_child(barr)
	await _bstep("barracks", 0.35)
	var city := Node3D.new(); city.set_script(load("res://scripts/city.gd")); city.name = "City"   # POWERS 10-25: the skyline
	city.position = CITY_POS                                         # course to web-swing through (north, past the yard)
	add_child(city)
	_city2()
	await _bstep("city", 0.55)
	var phys := Node3D.new(); phys.set_script(load("res://scripts/physics_stage.gd")); phys.name = "PhysicsPlayground"
	phys.position = Vector3(12.0, 0, 6.0)
	phys.rotation.y = atan2(SPAWN.x - phys.position.x, SPAWN.z - phys.position.z)   # its front faces the spawn
	add_child(phys)
	await _bstep("playground", 0.60)
	var jg := Node3D.new(); jg.set_script(load("res://scripts/joint_garden.gd")); jg.name = "JointGarden"
	jg.position = JOINTS_POS
	jg.rotation.y = atan2(SPAWN.x - jg.position.x, SPAWN.z - jg.position.z)       # its front faces the spawn
	add_child(jg)
	await _bstep("joint garden", 0.63)
	var ffn := Node3D.new(); ffn.set_script(load("res://scripts/force_fields.gd")); ffn.name = "ForceFields"
	ffn.position = FIELDS_POS
	ffn.rotation.y = atan2(SPAWN.x - ffn.position.x, SPAWN.z - ffn.position.z)
	add_child(ffn)
	await _bstep("force fields", 0.65)
	if Net.arg("shot") != "":
		var sh := Node.new(); sh.set_script(load("res://shot.gd")); sh.set("w", self)
		add_child.call_deferred(sh)
	var pa := Node3D.new(); pa.set_script(load("res://scripts/pa_system.gd")); pa.name = "PASystem"
	pa.position = PA_POS; pa.rotation.y = atan2(SPAWN.x - PA_POS.x, SPAWN.z - PA_POS.z)
	add_child(pa)
	var sl := Node3D.new(); sl.set_script(load("res://scripts/slime_tray.gd")); sl.name = "SlimeTray"
	sl.position = SLIME_POS; sl.rotation.y = atan2(SPAWN.x - SLIME_POS.x, SPAWN.z - SLIME_POS.z)
	add_child(sl)
	var wb := Node3D.new(); wb.set_script(load("res://scripts/water_bar.gd")); wb.name = "WaterBar"
	wb.position = WATER_POS; wb.rotation.y = atan2(SPAWN.x - WATER_POS.x, SPAWN.z - WATER_POS.z)
	add_child(wb)
	await _bstep("pa, slime, water", 0.70)
	var rng := Node3D.new(); rng.set_script(load("res://scripts/shooting_range.gd")); rng.name = "ShootingRange"
	rng.position = RANGE_POS; rng.rotation.y = PI * 0.5            # down range = world −X (toward the west columns)
	add_child(rng)
	await _bstep("range", 0.72)
	var chess := Node3D.new(); chess.set_script(load("res://scripts/chess_set.gd")); chess.name = "ChessSet"
	chess.position = CHESS_POS
	chess.rotation.y = atan2(SPAWN.x - CHESS_POS.x, SPAWN.z - CHESS_POS.z) + PI * 0.5   # white + black sides both side-on to the spawn
	add_child(chess)
	await _bstep("chess", 0.74)
	var gallery := Node3D.new(); gallery.set_script(load("res://scripts/gallery.gd")); gallery.name = "Gallery"
	gallery.position = GALLERY_POS
	add_child(gallery)
	await _bstep("gallery", 0.80)
	var relics := Node3D.new(); relics.set_script(load("res://scripts/relics.gd")); relics.name = "Relics"
	relics.position = RELICS_POS                        # Zeke's Meshy props (10-24): NW floor, clear of the range + the EDM stage spot
	relics.rotation.y = atan2(SPAWN.x - RELICS_POS.x, SPAWN.z - RELICS_POS.z)
	add_child(relics)
	await _bstep("relics", 0.84)
	var train := Node3D.new(); train.set_script(load("res://scripts/training.gd")); train.name = "TrainingCorner"
	train.position = TRAINING_POS                       # Zeke's Meshy weapons + dummy (10-24 round 2): W of the relics, N of the range
	train.rotation.y = atan2(SPAWN.x - TRAINING_POS.x, SPAWN.z - TRAINING_POS.z)
	add_child(train)
	await _bstep("training", 0.87)
	var play := Node3D.new(); play.set_script(load("res://scripts/play_corner.gd")); play.name = "PlayCorner"
	play.transform = phys.transform * Transform3D(Basis(), Vector3(9.6, 0, 0.4))   # past the crash-test dummy's end of the playground
	add_child(play)
	await _bstep("play corner", 0.89)
	var decor := Node3D.new(); decor.set_script(load("res://scripts/temple_decor.gd")); decor.name = "TempleDecor"
	add_child(decor)                                    # Zeke's Meshy round 3: braziers, hanging lanterns, fountain + benches
	await _bstep("decor", 0.92)
	var arm := Node3D.new(); arm.set_script(load("res://scripts/robot_arm.gd")); arm.name = "RobotArm"
	arm.position = ROBOT_AT; arm.rotation.y = atan2(SPAWN.x - ROBOT_AT.x, SPAWN.z - ROBOT_AT.z) - PI * 0.5   # reaches toward the spawn side
	add_child(arm)
	await _bstep("robot arm", 0.94)
	var mirror := Node3D.new(); mirror.set_script(load("res://scripts/mirror.gd")); mirror.name = "Mirror"
	mirror.position = Vector3(-3.4, 0, 11.6)          # just behind-left of the spawn
	mirror.rotation.y = atan2(SPAWN.x - mirror.position.x, SPAWN.z + 0.3 - mirror.position.z)    # glass faces the spawn
	add_child(mirror)
	await _bstep("mirror", 0.96)
	if _preview != "":
		_build_preview_camera()              # headless still render
	elif Net.arg("server") != "":
		_start_dedicated_server()            # headless host on iris-home: no local player
	elif Net.arg("bot") != "":
		_spawn_iris()                        # me, as a player, driven over the local control socket
		Voice.start(true)                    # my voice = my TTS fed into the Opus stream (no mic)
		_auto_join()
	elif _load:
		_tag_surfaces_async()
		_load.release_view()
		_spawn_player()
		PhysicsServer3D.set_active(true)
		_load.world_built()
		var guard := Node.new(); guard.set_script(load("res://scripts/client_guard.gd")); add_child(guard)   # crash/memory/auto quality
		Voice.start()
		_open_setup()
		_auto_join()
	else:
		_spawn_player()                      # desktop or VR rig, same interface
		Voice.start()
		_open_setup()
		_auto_join()
	Watchdog.mark("world ready")
	if _bp:
		_bp.built_ms = Time.get_ticks_msec()

## ---------- BUILD ACROSS FRAMES (client-1031) ----------
## A player's world builds under the loading cover (client_load.gd): the world used to appear half-compiled (650 ms + 170 ms
## frames, 26 frames > 50 ms in its first seconds — a frozen headset). Bots, the server, stills (--shot), previews and IRIS_SYNC_BUILD=1 keep the old one-step build: the test suites
## (and Jolt's body order) see exactly what they always did. build_steps = ms per step (every build; the probe reads it).
var _load: Node3D
var build_steps := {}
var _bt := 0
func _async_build() -> bool:
	return DisplayServer.get_name() != "headless" and Net.arg("server") == "" and Net.arg("bot") == "" and Net.arg("shot") == "" \
		and OS.get_environment("IRIS_PREVIEW") == "" and OS.get_environment("IRIS_SYNC_BUILD") != "1"

## Measured 10-31 (harness client/bootprobe.sh, V100): drawing frames DURING the build is pathological — each one makes the
## engine compile the half-built world's pipelines on the spot (a frame per step: 21 s total; a frame every 1.5 s: one 14 s
## frame), while the one-go build is 14.8 s and its ~150 compiles then happen in the warm-up under the cover. So the cover's
## first frame is the first thing the headset gets (before it: the runtime's own loading view — the XR session only begins
## once the main loop runs), and the world fades in warm. IRIS_BUILD_YIELD_MS=N draws a frame every N ms (A/B only).
## (client-load-1102) …but that was with the world IN the frame. The cover now hides it (client_load.gd COVER_LAYER: its cameras
## see only the cover), so a frame between steps costs the cover's draw, not the world's compiles: the panel shows the step and
## its clock instead of a frozen headset. BUILD_YIELD_MS = at most one frame per this many ms of building (0 = never).
const BUILD_YIELD_MS := 150
const BUILD_STEPS := ["sky", "temple", "crystal", "yard", "avatar room", "barracks", "city", "playground", "joint garden", "force fields",
	"pa, slime, water", "range", "chess", "gallery", "relics", "training", "play corner", "decor", "robot arm", "mirror"]
var _yielded := 0
func _bstep(what: String, f: float) -> void:
	var now := Time.get_ticks_msec()
	build_steps[what] = now - _bt; _bt = now
	print_verbose("[build] step %s %d ms" % [what, build_steps[what]])
	Watchdog.mark("built " + what)
	if not _load: return
	var i := BUILD_STEPS.find(what)
	_load.step(what, build_steps[what], BUILD_STEPS[i + 1] if i >= 0 and i + 1 < BUILD_STEPS.size() else "you", f)
	var every := int(OS.get_environment("IRIS_BUILD_YIELD_MS")) if OS.get_environment("IRIS_BUILD_YIELD_MS") != "" else BUILD_YIELD_MS
	if every > 0 and now - _yielded >= every:
		await get_tree().process_frame
		_yielded = Time.get_ticks_msec(); _bt = _yielded

## the one-step build tags surfaces deferred = after everything in _ready but BEFORE the big city's chunks (city.gd defers
## it): same set here, so a player's big-city floors stay as untagged as a bot's
func _tag_surfaces_async() -> void:
	var city := get_node_or_null("City")
	var big: Node = city.get("big") if city else null
	for sb in find_children("*", "StaticBody3D", true, false):
		if sb.physics_material_override and sb.has_meta("surface"): continue
		if big and big.is_ancestor_of(sb): continue
		Surfaces.tag(sb, Surfaces.infer(sb))

## Picks desktop vs VR (CLI flag > IRIS_MODE env > auto-detect) and spawns that rig.
## Both rigs expose the same interface, so everything else in the world is rig-agnostic.
func _spawn_player() -> void:
	var picked := LaunchMode.pick()
	print("[launch] ", picked[1])
	if picked[0] == LaunchMode.VR:
		var rig := XROrigin3D.new()
		rig.set_script(load("res://scripts/rig_xr.gd"))
		var rng := RandomNumberGenerator.new(); rng.randomize()
		var a := rng.randf_range(-1.0, 1.0)
		rig.position = SPAWN + Vector3(sin(a) * 1.2, 0, (1.0 - cos(a)) * 0.6)   # facing the dais
		add_child(rig)
		var pw := Node3D.new(); pw.set_script(load("res://scripts/power_web_vr.gd")); pw.name = "PowerWebVR"   # POWERS: VR webs
		pw.set("rig", rig); rig.add_child(pw)                          # (an XR Tools movement provider; the rig re-collects them)
		get_viewport().use_xr = true
		_xr = true
		player = rig
	else:
		var p := CharacterBody3D.new()
		p.set_script(load("res://scripts/player_flat.gd"))
		var rng := RandomNumberGenerator.new(); rng.randomize()
		var a := rng.randf_range(-1.0, 1.0)            # spread arrivals along an arc so nobody stacks
		p.position = SPAWN + Vector3(sin(a) * 1.2, 0.6, 0.3 + (1.0 - cos(a)) * 0.6)
		if picked[1].begins_with("VR was requested"):
			p.hud_note = picked[1]
		elif LaunchMode.requested() == "auto" and OS.has_feature("template"):
			p.hud_note = LaunchMode.NO_XR_HELP           # (friends2-1103) a friend's exported build with no headset found: say how
		add_child(p)
		player = p
	player.action_pressed.connect(_on_player_action)

func _spawn_iris() -> void:
	var r := Node3D.new(); r.set_script(load("res://scripts/rig_iris.gd")); r.name = "Iris"
	r.position = Vector3(0, 0, 2.0)                    # by the dais, where the eye always floated
	add_child(r); player = r
	r.action_pressed.connect(_on_player_action)
	if _avatar: _avatar.visible = false              # the static decorative eye steps aside: the real me is here
	Settings.override("profile", "name", "Iris")
	Settings.override("profile", "avatar", "iris_eye")

func _on_player_action(action: String) -> void:
	Net.do_action(action)              # online → server decides; offline → decided locally

## ---------- EDM stage + its pedestal ----------
## The pedestal stands near the spawn, label facing you. Pressing it spawns the stage in front of
## whoever pressed (in a spot with nobody/nothing in it) and the pedestal vanishes; the stage's own
## END STAGE button removes it and the pedestal returns once its spot is clear.
const PEDESTAL_POS := Vector3(2.2, 0, 7.6)
var _pedestal: Node3D
var _pedestal_wanted := true
var _pedestal_check := 0.0

func _place_pedestal() -> void:
	if _pedestal: return
	_pedestal = Node3D.new(); _pedestal.set_script(load("res://scripts/pedestal.gd"))
	_pedestal.name = "StagePedestal"
	print_verbose("[build] pedestal placed after %s" % [build_steps.keys().back() if not build_steps.is_empty() else "nothing"])
	_pedestal.position = PEDESTAL_POS
	_pedestal.rotation.y = atan2(SPAWN.x - PEDESTAL_POS.x, SPAWN.z + 0.3 - PEDESTAL_POS.z)   # label faces the spawn
	add_child(_pedestal)

func _remove_pedestal() -> void:
	if _pedestal:
		_pedestal.queue_free(); _pedestal = null

## Idempotent: the server broadcasts the desired state, every peer converges on it.
func set_stage(on: bool, xf = null) -> void:
	if on and not spawn.is_active("edm_stage"):
		spawn.summon("edm_stage", xf)
	elif not on and spawn.is_active("edm_stage"):
		spawn.dismiss("edm_stage")
	_pedestal_wanted = not on
	if on: _remove_pedestal()

## Everyone's current position (local player + every remote copy we're drawing).
func people_positions() -> Array:
	var out := []
	if player: out.append(player.get_pose()["head"].origin)
	for id in Net._remotes: out.append(Net._remotes[id]._head.global_position)
	return out

## Find a clear spot for the stage in front of `head`, facing them. Returns Transform3D or null.
## Clear = no geometry in the footprint (columns, dais, pedestal…), nobody standing in it (+margin),
## and level floor under all four corners. Prefers straight ahead, then fans out, nearest first.
func find_stage_spot(head: Transform3D) -> Variant:
	var stage_cls = load("res://scripts/edm_stage.gd")
	var fmin: Vector3 = stage_cls.FOOTPRINT_MIN; var fmax: Vector3 = stage_cls.FOOTPRINT_MAX
	var fwd := -head.basis.z; fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var me := Vector3(head.origin.x, 0, head.origin.z)
	var space := get_world_3d().direct_space_state
	var people := people_positions()
	# "In front" wins over "close": try every distance straight-ish ahead before turning aside.
	var candidates := []
	for ring in [[0, 15, -15, 30, -30], [50, -50, 75, -75], [105, -105, 140, -140, 180]]:
		for dist in [6.0, 7.5, 9.0, 11.0, 13.0, 15.0, 17.0, 19.0]:
			for off in ring: candidates.append([dist, off])
	for cand in candidates:
		var dist: float = cand[0]
		var off: float = cand[1]
		var dir: Vector3 = fwd.rotated(Vector3.UP, deg_to_rad(float(off)))
		var c: Vector3 = me + dir * float(dist)
		var b := Basis.looking_at(dir, Vector3.UP)     # local +Z (stage front) faces back at the presser
		var ground = _ground_y(space, c)
		if ground == null: continue
		var ok := true
		for corner in [Vector3(fmin.x, 0, fmin.z), Vector3(fmax.x, 0, fmin.z), Vector3(fmin.x, 0, fmax.z), Vector3(fmax.x, 0, fmax.z)]:
			var g = _ground_y(space, c + b * corner)
			if g == null or abs(g - ground) > 0.08: ok = false; break
		if not ok: continue
		var xf := Transform3D(b, Vector3(c.x, ground, c.z))
		if _footprint_blocked(space, xf, fmin, fmax): continue
		var inv := xf.affine_inverse()
		for p in people:
			var l: Vector3 = inv * p
			if l.x > fmin.x - 0.8 and l.x < fmax.x + 0.8 and l.z > fmin.z - 0.8 and l.z < fmax.z + 0.8:
				ok = false; break
		if ok: return xf
	return null

func _ground_y(space: PhysicsDirectSpaceState3D, at: Vector3) -> Variant:
	var q := PhysicsRayQueryParameters3D.create(Vector3(at.x, 12, at.z), Vector3(at.x, -3, at.z))
	var hit := space.intersect_ray(q)
	if hit.is_empty(): return null
	var y: float = hit.position.y
	return y if y < 0.15 else null          # landed on a column/step/roof ⇒ not floor

func _footprint_blocked(space: PhysicsDirectSpaceState3D, xf: Transform3D, fmin: Vector3, fmax: Vector3) -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(fmax.x - fmin.x + 0.4, fmax.y - 0.25, fmax.z - fmin.z + 0.4)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	var centre := Vector3((fmin.x + fmax.x) * 0.5, 0.25 + (fmax.y - 0.25) * 0.5, (fmin.z + fmax.z) * 0.5)
	q.transform = xf * Transform3D(Basis(), centre)
	return not space.intersect_shape(q, 1).is_empty()

func _start_dedicated_server() -> void:
	var port := int(Net.arg("port")) if Net.arg("port") != "" else Net.DEFAULT_PORT
	if Net.start_server(port) != OK:
		get_tree().quit(1)

## FIRST-LAUNCH SETUP (friends-1103): a friend's first start opens the setup wizard once the loading cover is off (the
## headset then knows where my head is: the panel goes in front of it); the join waits until it's finished, skipped or
## closed, so the name / avatar / height picked there go in the hello.
var setup_open := false
func _open_setup() -> void:
	if not Settings.setup_due() or player == null or not player.has_method("open_setup"): return
	setup_open = true
	while _load and is_instance_valid(_load) and _load.state != "done": await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	if is_instance_valid(player): player.open_setup()
	else: setup_open = false

## --join=HOST[:PORT] [--code=XXXXXX] on the command line (handy for Parsec/testing).
func _auto_join() -> void:
	var j := Net.arg("join")
	if j == "" and Net.arg("server") == "" and Net.arg("bot") == "": j = Net.join_file     # a friend's join.txt (net.gd)
	if j == "": return
	if setup_open:
		print("[setup] the join waits for the setup wizard")
		await Settings.setup_released
		setup_open = false
	if Net.arg("code") != "": Settings.override("net", "join_code", Net.arg("code"))
	# --code-file=PATH (my sandboxed bot, audit H2): the invite comes from a root-provisioned systemd credential, so it
	# never sits on argv where every local user can read it in `ps`. Never print the code itself.
	if Net.arg("code-file") != "":
		var cf := FileAccess.open(Net.arg("code-file"), FileAccess.READ)
		var code := cf.get_as_text().strip_edges() if cf != null else ""
		if code == "":
			push_error("[join] --code-file: cannot read an invite from %s" % Net.arg("code-file"))
			get_tree().quit(3)
			return
		Settings.override("net", "join_code", code)
		print("[join] invite read from --code-file (%d chars)" % code.length())
	if Net.arg("admin") != "": Settings.override("net", "admin_code", Net.arg("admin"))
	var host := j; var port := Net.DEFAULT_PORT
	if ":" in j:
		host = j.rsplit(":", true, 1)[0]; port = int(j.rsplit(":", true, 1)[1])
	Net.join(host, port)

## REAL CITIES (10-31, destinations.gd): real districts from OpenStreetMap in a row NORTH of our City (its growth zone kept
## clear), reached from the TELEPORT HUB pavilion in the yard's north-west; each is built the first time someone goes there
## and hidden whenever you're not. IRIS_NO_CITIES=1 = none. IRIS_CITY2=<id>[,<id>..] / --city2=… = build those at start.
func _city2() -> void:
	if OS.get_environment("IRIS_NO_CITIES") != "": return
	var ds := Node3D.new(); ds.set_script(load("res://scripts/destinations.gd")); add_child(ds)
	var d := OS.get_environment("IRIS_CITY2")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--city2="): d = a.trim_prefix("--city2=")
	for id in d.split(",", false): ds.ensure(id)

func _build_sky_and_light() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.18, 0.13, 0.32)
	sm.sky_horizon_color = Color(0.55, 0.35, 0.42)
	sm.ground_bottom_color = Color(0.08, 0.06, 0.12)
	sm.ground_horizon_color = Color(0.35, 0.25, 0.30)
	sm.sun_angle_max = 30.0
	sky.sky_material = sm
	# real sunset sky (Poly Haven CC0 HDRI) when present; the procedural one is the fallback
	if ResourceLoader.exists("res://textures/sky/sunset.hdr"):
		var pano := PanoramaSkyMaterial.new(); pano.panorama = load("res://textures/sky/sunset.hdr")
		_sky_mat = pano
		pano.energy_multiplier = 0.75
		sky.sky_material = pano
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.55, 0.38, 0.30)
	env.fog_sun_scatter = 0.3
	env.fog_density = 0.008
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.1
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.82
	env.ssao_enabled = false
	we.environment = env
	add_child(we)
	_env = env
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.rotation_degrees = Vector3(-18, 50, 0)   # low, warm dusk sun
	sun.light_energy = 1.3
	sun.light_color = Color(1.0, 0.82, 0.62)
	sun.shadow_enabled = true
	add_child(sun)

func _stone(tint := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.52, 0.49, 0.47) * tint
	m.roughness = 0.85
	m.metallic = 0.0
	return m

func _build_temple() -> void:
	# circular stone platform
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = RING_RADIUS + 2.2; cyl.bottom_radius = RING_RADIUS + 2.6; cyl.height = 0.4; cyl.radial_segments = 96
	base.mesh = cyl
	base.position = Vector3(0, -0.2, 0)
	base.material_override = PBR.mat("sandstone", 2.5, Color(0.86, 0.82, 0.78))
	add_child(base)
	_add_static_body(base, cyl)

	# open paved courtyard around the temple (room for set pieces; nobody walks off the edge)
	var yard := MeshInstance3D.new()
	var ym := CylinderMesh.new(); ym.top_radius = YARD_R; ym.bottom_radius = YARD_R; ym.height = 0.2; ym.radial_segments = 96
	yard.mesh = ym
	yard.position = Vector3(0, -0.12, 0)
	var ymat := PBR.mat("monastery", 3.0, Color(0.82, 0.8, 0.78))
	yard.material_override = ymat
	add_child(yard)
	var ysb := StaticBody3D.new(); var ycs := CollisionShape3D.new()
	var ysh := CylinderShape3D.new(); ysh.radius = YARD_R; ysh.height = 0.2
	ycs.shape = ysh; ysb.add_child(ycs); ysb.position = yard.position
	add_child(ysb)

	# the temple ring echoes a little (stone columns + roof band); big indoor halls get HallReverb
	Voice.make_reverb_zone(self, "TempleReverb", Vector3(RING_RADIUS * 2.0, COL_H + 2.0, RING_RADIUS * 2.0), Vector3(0, (COL_H + 2.0) * 0.5, 0), 0.5)

	# a few concentric step rings up to the dais
	for i in range(3):
		var step := MeshInstance3D.new()
		var sc := CylinderMesh.new()
		sc.top_radius = 4.4 - i * 1.0; sc.bottom_radius = 4.8 - i * 1.0; sc.height = 0.18; sc.radial_segments = 64
		step.mesh = sc
		step.position = Vector3(0, i * 0.18, 0)
		step.material_override = PBR.mat("sandstone", 2.5, Color(0.86, 0.82, 0.78))
		add_child(step)

	# dais top (where the iris hovers)
	var dais := MeshInstance3D.new()
	var dc := CylinderMesh.new(); dc.top_radius = 1.8; dc.bottom_radius = 1.8; dc.height = 0.12; dc.radial_segments = 48
	dais.mesh = dc
	dais.position = Vector3(0, 0.54, 0)
	var dm := PBR.mat("marble", 1.2)
	dais.material_override = dm
	add_child(dais)
	# ONE invisible gentle cone (≈22°) over steps + dais: solid, but you WALK up it (desktop and VR —
	# XR Tools' body has no step-up, so stairs-as-ramp is the robust way). Visible steps sit on it.
	var ramp := CylinderMesh.new(); ramp.top_radius = 1.8; ramp.bottom_radius = 4.8; ramp.height = 0.6
	var rb := StaticBody3D.new(); var rcs := CollisionShape3D.new()
	rcs.shape = ramp.create_convex_shape(); rb.add_child(rcs); rb.position = Vector3(0, 0.3, 0)
	rb.name = "DaisRamp"
	add_child(rb)

	# ring of columns with simple capitals + a connecting architrave
	for i in range(COLUMN_COUNT):
		var a := TAU * i / COLUMN_COUNT
		var pos := Vector3(cos(a) * RING_RADIUS, 0, sin(a) * RING_RADIUS)
		_column(pos)
	# architrave ring (a thin torus-like band on top)
	var band := MeshInstance3D.new()
	var tm := TorusMesh.new(); tm.inner_radius = RING_RADIUS - 0.8; tm.outer_radius = RING_RADIUS + 0.8; tm.rings = 96
	band.mesh = tm
	band.position = Vector3(0, COL_H + 0.5, 0)
	band.material_override = PBR.mat("sandstone", 2.5, Color(0.86, 0.82, 0.78))
	add_child(band)
	Solid.exact(band)

func _column(pos: Vector3) -> void:
	var col := MeshInstance3D.new()
	var cm := CylinderMesh.new(); cm.top_radius = 0.65; cm.bottom_radius = 0.75; cm.height = COL_H
	cm.radial_segments = 24
	col.mesh = cm
	col.position = pos + Vector3(0, COL_H * 0.5, 0)
	col.material_override = PBR.mat("travertine", 1.6, Color(0.88, 0.85, 0.8))
	add_child(col)
	_add_static_body(col, cm, pos + Vector3(0, COL_H * 0.5, 0))
	for y in [0.2, COL_H]:   # base + capital
		var cap := MeshInstance3D.new()
		var bm := BoxMesh.new(); bm.size = Vector3(1.8, 0.4, 1.8)
		cap.mesh = bm
		cap.position = pos + Vector3(0, y, 0)
		cap.material_override = PBR.mat("sandstone", 2.5, Color(0.86, 0.82, 0.78))
		add_child(cap)
		Solid.box(cap)

func _add_static_body(vis: Node3D, mesh: Mesh, at := Vector3.ZERO) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	sb.add_child(cs)
	sb.transform = vis.transform
	add_child(sb)

func _build_motes() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var mote_mat := _mat(Color(1, 0.85, 0.45), 0.5, Color(1, 0.8, 0.4), 6.0)
	for i in range(320):
		var m := MeshInstance3D.new()
		var s := SphereMesh.new(); s.radius = 0.022; s.height = 0.044
		m.mesh = s
		m.material_override = mote_mat
		var r := rng.randf_range(1.0, RING_RADIUS)
		var th := rng.randf_range(0, TAU)
		m.position = Vector3(cos(th) * r, rng.randf_range(0.5, COL_H * 0.9), sin(th) * r)
		add_child(m)
		Solid.decor(m)                      # fireflies: you walk through light

func _build_avatar() -> Node3D:
	var scene: PackedScene = load(AVATAR_PATH)
	var holder := Node3D.new()
	add_child(holder)
	holder.position = Vector3(0, 2.6, 0)   # hovering over the dais
	if scene == null:
		push_warning("avatar GLB not imported yet")
		return holder
	var inst: Node3D = scene.instantiate()
	holder.add_child(inst)
	# I'm solid too: a body that bobs/turns with me, so nobody walks through the eye
	var me := AnimatableBody3D.new(); me.name = "IrisBody"
	var mcs := CollisionShape3D.new(); var ms := SphereShape3D.new(); ms.radius = AVATAR_SIZE * 0.5
	mcs.shape = ms; me.add_child(mcs); holder.add_child(me)
	for mi in inst.find_children("*", "MeshInstance3D", true, false): Solid.decor(mi)   # covered by the sphere
	var aabb := _combined_aabb(inst)
	var longest: float = max(aabb.size.x, max(aabb.size.y, aabb.size.z))
	if longest > 0.0:
		inst.scale = Vector3.ONE * (AVATAR_SIZE / longest)
	inst.position = -aabb.get_center() * inst.scale
	# soft key light on her so she reads against the sky
	var l := OmniLight3D.new()
	l.light_color = Color(0.7, 0.6, 1.0); l.light_energy = 2.0; l.omni_range = 4.0
	l.position = Vector3(0, 0.6, 0.8)
	holder.add_child(l)
	return holder

func _combined_aabb(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for c in n.get_children():
		if c is MeshInstance3D and c.mesh:
			var a: AABB = (c as MeshInstance3D).mesh.get_aabb()
			a = c.transform * a
			if first: out = a; first = false
			else: out = out.merge(a)
		var child := _combined_aabb(c)
		if child.size.length() > 0.0:
			if first: out = child; first = false
			else: out = out.merge(child)
	return out

func _build_preview_camera() -> void:
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, EYE_HEIGHT + 0.2, 4.2)
	cam.look_at(Vector3(0, EYE_HEIGHT, 0))
	cam.current = true

## OUT-OF-WORLD RESCUE (Zeke 10-29: "I flung myself with the Spider-Man powers and fell into the abyss under the world —
## if you fall off the map you should get teleported back to the temple"). Below RESCUE_Y (or a NaN position) the LOCAL
## player is dropped back at the spawn: webs cut, flight off, velocity zeroed. Each peer rescues itself (it owns its body).
const RESCUE_Y := -25.0
var rescues := 0                     ## (tests) how many times the local player was rescued

func _player_pos() -> Vector3:
	if player == null: return Vector3.ZERO
	var b = player.get("body") if player.get("body") != null else player
	return (b as Node3D).global_position if b is Node3D else Vector3.ZERO

func rescue_player() -> void:
	if player == null: return
	var to := Transform3D(Basis(Vector3.UP, 0.0), SPAWN + Vector3(0, 0.05, 0))
	if player.get("body") != null:                # the VR rig (XR Tools PlayerBody under the origin)
		var pw = player.get_node_or_null("PowerWebVR")
		if pw and pw.has_method("drop_all"): pw.drop_all()
		if pw and pw.get("fly") != null: pw.fly.flying = false
		var b = player.get("body")
		if b:
			b.velocity = Vector3.ZERO
			b.teleport(to)
	else:
		var w = player.get("_web")
		if w and w.has_method("release_all"): w.release_all(Vector3.ZERO)
		var f = player.get("_fly")
		if f != null: f.flying = false
		if "velocity" in player: player.velocity = Vector3.ZERO
		if player is Node3D: player.global_position = to.origin
	rescues += 1
	print("[rescue] fell out of the world -> back at the temple spawn")

func _process(delta: float) -> void:
	# (night-1103) a player's world builds across frames (client-load-1102: _ready awaits the cover, then yields between
	# steps), so this ran from the FIRST frame — the REFILL pedestal was placed into an empty world before the sky/temple
	# (and with physics off). Nothing here until the build is done.
	if is_instance_valid(_load) and not _load.built: return
	_t += delta
	var _pp := _player_pos()
	if player and (_pp.y < RESCUE_Y or not _pp.is_finite()): rescue_player()
	# pedestal comes back only when its spot is empty (never spawn it inside someone)
	if _pedestal_wanted and _pedestal == null:
		_pedestal_check -= delta
		if _pedestal_check <= 0.0:
			_pedestal_check = 0.3
			var clear := true
			for p in people_positions():
				if Vector2(p.x - PEDESTAL_POS.x, p.z - PEDESTAL_POS.z).length() < 0.7: clear = false
			if clear: _place_pedestal()
	if _avatar:
		_avatar.position.y = 2.6 + sin(_t * 1.1) * 0.06
		_avatar.rotation.y = sin(_t * 0.35) * 0.4
	if _preview != "":
		_frames += 1
		if _frames == 25:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(_preview)
			print("PREVIEW SAVED ", _preview)
			get_tree().quit()

## a ceramic mug as parts (centre at its middle; handle on +X): body Ø 8.4 cm × 10 cm, ~0.33 kg with its 30% wall
static func mug_parts(col: Color) -> Array:
	var c := "ceramic"
	return [
		{"k": "cylinder", "s": Vector3(0.042, 0.10, 0), "c": col, "m": c, "o": Transform3D(), "h": 0.3},
		{"k": "box", "s": Vector3(0.034, 0.011, 0.014), "c": col, "m": c, "o": Transform3D(Basis(), Vector3(0.055, 0.03, 0))},
		{"k": "box", "s": Vector3(0.034, 0.011, 0.014), "c": col, "m": c, "o": Transform3D(Basis(), Vector3(0.055, -0.03, 0))},
		{"k": "box", "s": Vector3(0.011, 0.071, 0.014), "c": col, "m": c, "o": Transform3D(Basis(), Vector3(0.0715, 0, 0))}]

func _mat(base: Color, rough: float, emit := Color.BLACK, emit_e := 0.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = base
	m.roughness = rough
	m.metallic = metal
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	return m

## ---------- physics playground (every loose thing is a real Jolt rigid body) ----------
## Same layout on every peer ⇒ same prop ids ⇒ multiplayer ownership lines up.
const TABLE_POS := Vector3(-6.5, 0, 7.5)
const CHESS_POS := Vector3(5.5, 0, 12.0)
const RANGE_POS := Vector3(-9.0, 0, -2.0)
const WATER_POS := Vector3(-9.5, 0, 10.8)
const SLIME_POS := Vector3(-8.0, 0, 13.4)
const PA_POS := Vector3(4.0, 0, 7.6)
const JOINTS_POS := Vector3(13.0, 0, -4.0)
const ROBOT_AT := Vector3(-21.5, 0, -12.0)        # Zeke's Meshy robot arm (round 3), behind the training corner
const TRAINING_POS := Vector3(-17.5, 0, -7.5)  # training corner (dagger, mace, shield, wing-chun dummy) — 10-24 round 2
const RELICS_POS := Vector3(-11.0, 0, -12.0)  # Zeke's Meshy props: gyroscope, chest, sword, flask, torches, energy cell (10-24)
const FIELDS_POS := Vector3(18.0, 0, -12.0)   # moon zone / fan / magnet (physics pass 7)    # hinges & levers (physics pass 6), beside the physics playground
## An easel with a blank canvas: switch the pen on (Build tab) and paint on it.
## (10-27, Zeke+Vale spec §4 P2 "easel upside down; easel and canvas fused" — research: a studio A-frame easel, e.g. the
## common beech "lyre"/A-frame: two front legs that CONVERGE toward the top and lean back ~6–8°, a single back leg from
## the top to the floor ~0.6 m behind, a canvas ledge at ~0.8 m, overall ~1.75 m): it was two parallel legs and a back
## leg whose top leaned AWAY — a V, i.e. upside down. Now a real A-frame, and the canvas is its own PROP (a 90 × 70 cm
## stretched canvas, 2.5 cm pine stretcher bars ≈ 1.3 kg) resting on the ledge against the legs: pick it up, carry it,
## put it back. (Pen strokes stay where they were drawn — they don't ride a canvas you carry away.)
const EASEL_LEAN := 0.2           ## m the front legs' tops sit behind their feet (≈ 6.5° back over 1.75 m)
func _build_easel() -> void:
	var at := TABLE_POS + Vector3(-2.3, 0, -1.9)
	var wood := PBR.mat("wood", 1.0)
	var H := 1.75
	var leg := func(a: Vector3, b: Vector3, t: float) -> void:     # a square-section bar from a to b (local to `at`)
		var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(t, a.distance_to(b), t); mi.mesh = bm
		var y := (b - a).normalized(); var x := y.cross(Vector3.FORWARD).normalized() if absf(y.dot(Vector3.FORWARD)) < 0.99 else Vector3.RIGHT
		mi.transform = Transform3D(Basis(x, y, x.cross(y)), at + (a + b) * 0.5)
		mi.material_override = wood; add_child(mi); Solid.box(mi)
	var fz := func(h: float) -> float: return -0.15 + EASEL_LEAN * h / H          # the front legs' plane: z at height h
	for sx in [-1.0, 1.0]:                                                         # front legs: feet 0.70 apart → 0.16 at the top
		leg.call(Vector3(sx * 0.35, 0.0, fz.call(0.0)), Vector3(sx * 0.08, H, fz.call(H)), 0.045)
	leg.call(Vector3(0, H - 0.05, fz.call(H) + 0.03), Vector3(0, 0.0, 0.62), 0.04)  # the back leg: from the top to the floor behind
	leg.call(Vector3(-0.27, 0.40, fz.call(0.40) + 0.02), Vector3(0.27, 0.40, fz.call(0.40) + 0.02), 0.03)   # a spreader bar
	var ledge := MeshInstance3D.new(); var lm := BoxMesh.new(); lm.size = Vector3(0.9, 0.035, 0.08)    # the canvas ledge
	ledge.mesh = lm; ledge.material_override = wood; ledge.position = at + Vector3(0, 0.78, fz.call(0.78) - 0.035)
	add_child(ledge); Solid.box(ledge)
	# THE CANVAS: its bottom edge on the ledge, its back against the front legs (leaning back with them)
	var lean := atan2(EASEL_LEAN, H)
	var cv := RigidBody3D.new(); cv.set_script(load("res://scripts/prop.gd")); cv.prop_id = "easel_canvas"
	cv.shape_kind = "box"; cv.size = Vector3(0.9, 0.7, 0.025); cv.material_name = "wood_pine"; cv.hollow = 0.2   # bars + cloth: ≈ 1.3 kg
	cv.color = Color(0.96, 0.95, 0.91)
	var bottom := 0.78 + 0.0175 + 0.004
	var up := Vector3(0, cos(lean), sin(lean)); var back := Vector3(0, -sin(lean), cos(lean))
	var c0 := Vector3(0, bottom, 0) + up * 0.35
	c0.z = fz.call(c0.y) - 0.0125 - 0.006                               # its back face just in front of the legs' plane
	cv.transform = Transform3D(Basis(Vector3.RIGHT, lean), at + c0)
	cv.name = "Canvas"
	add_child(cv); Props.register(cv)

func _perfstats() -> void:
	while true:
		await get_tree().create_timer(5.0).timeout
		print("[perf] fps %.0f  process %.2f ms  physics %.2f ms  nodes %d  active bodies %d  pairs %d" % [Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
			Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)])

func _build_playground() -> void:
	var top_h := 0.76
	var table := MeshInstance3D.new(); var tm := BoxMesh.new(); tm.size = Vector3(1.4, 0.08, 0.8)
	table.mesh = tm; table.position = TABLE_POS + Vector3(0, top_h - 0.04, 0)
	var wood := PBR.mat("wood", 1.0)
	table.material_override = wood; add_child(table); Solid.box(table)
	for lx in [-0.62, 0.62]:
		for lz in [-0.32, 0.32]:
			var leg := MeshInstance3D.new(); var lm := BoxMesh.new(); lm.size = Vector3(0.07, top_h - 0.08, 0.07)
			leg.mesh = lm; leg.position = TABLE_POS + Vector3(lx, (top_h - 0.08) * 0.5, lz)
			leg.material_override = wood; add_child(leg); Solid.box(leg)
	var n := [0]
	var add := func(kind: String, mat: String, sz: Vector3, col: Color, at: Vector3, hollow := 0.0):
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = "p%d" % n[0]; n[0] += 1
		p.shape_kind = kind; p.material_name = mat; p.size = sz; p.color = col; p.hollow = hollow
		p.position = at
		add_child(p); Props.register(p)
	var t := TABLE_POS + Vector3(0, top_h, 0)
	# on the table: cups, a bottle, a metal bar, small blocks
	# MUGS WITH HANDLES (Zeke 10-24: "the handle should stop it from rolling"): a hollow ceramic body + a C-shaped handle,
	# so a mug knocked on its side rolls until the handle comes round and props it — then it stops, like a real one
	var mug := func(col: Color, at: Vector3, yaw: float):
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = "p%d" % n[0]; n[0] += 1
		p.parts = mug_parts(col); p.color = col
		p.vis_model = "res://props/mug/mug.glb"; p.vis_xform = Transform3D(Basis(), Vector3(0, -0.05, 0)); p.vis_tint = true   # a real mug (10-26)
		p.grips = [{"at": Vector3(0.066, 0, 0), "curl": Vector2(0.9, 0.85), "reach": 0.2}]   # fingers through the handle — (10-29 Zeke: "grab the mouth of the cup and it goes to the handle, like other VR games") reach covers the whole mug
		p.position = at; p.rotation.y = yaw
		add_child(p); Props.register(p)
	mug.call(Color(0.92, 0.9, 0.86), t + Vector3(-0.5, 0.05, -0.15), 0.4)
	mug.call(Color(0.55, 0.7, 0.9), t + Vector3(-0.38, 0.05, -0.15), 2.2)
	add.call("cylinder", "glass", Vector3(0.035, 0.26, 0), Color(0.4, 0.75, 0.5), t + Vector3(-0.2, 0.13, 0.1), 0.2)
	var bottle = get_child(get_child_count() - 1)
	bottle.vis_model = "res://props/wine_bottle/wine_bottle.glb"; bottle.vis_fit = true      # a real bottle shape (10-26)
	# (10-26, Zeke: "cups, mugs, glasses, beakers, plates, fruits …") REAL things on the table — CC0 models (props/ASSET_SOURCES.md),
	# real empty masses, materials from materials.json (+ materials_extra.json for food: an apple FLOATS, density 840)
	var real := func(id: String, glb: String, mat: String, kg: float, at: Vector3, collider := ""):
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = id; p.model_path = glb; p.material_name = mat; p.mass_kg = kg; p.model_collider = collider
		p.position = at
		add_child(p); Props.register(p)
	real.call("t_plate", "res://props/dinner_plate/dinner_plate.glb", "porcelain", 0.55, t + Vector3(0.36, 0.002, -0.17))
	real.call("t_apple", "res://props/apple/apple.glb", "apple_fruit", 0.18, t + Vector3(0.32, 0.03, -0.17))
	real.call("t_orange", "res://props/orange/orange.glb", "orange_fruit", 0.14, t + Vector3(0.42, 0.03, -0.14))
	real.call("t_bowl", "res://props/bowl/bowl.glb", "wood_oak", 0.25, t + Vector3(0.04, 0.002, 0.14))
	real.call("t_banana", "res://props/banana/banana.glb", "banana_fruit", 0.12, t + Vector3(0.14, 0.002, -0.02))
	real.call("t_beaker", "res://props/beaker/beaker.glb", "glass_borosilicate", 0.09, t + Vector3(-0.5, 0.002, 0.12))
	add.call("box", "metal", Vector3(0.3, 0.03, 0.03), Color(0.7, 0.72, 0.75), t + Vector3(0.05, 0.016, -0.2))
	for i in 4:
		add.call("box", "wood", Vector3(0.08, 0.08, 0.08), Color.from_hsv(0.08 * i, 0.5, 0.8), t + Vector3(0.3 + i * 0.1, 0.04, 0.15))
	# beside the table: crates to stack, a stone-block tower to knock down, balls
	for i in 3:
		add.call("box", "wood", Vector3(0.42, 0.42, 0.42), Color(0.55, 0.4, 0.25), TABLE_POS + Vector3(-1.4, 0.21 + i * 0.425, 0.6), 0.3)
	for lvl in 6:
		for j in 3:
			var along := Vector3(0, 0, (j - 1) * 0.09) if lvl % 2 == 0 else Vector3((j - 1) * 0.09, 0, 0)
			var sz := Vector3(0.27, 0.05, 0.085) if lvl % 2 == 0 else Vector3(0.085, 0.05, 0.27)
			add.call("box", "stone", sz, Color(0.62, 0.6, 0.57), TABLE_POS + Vector3(1.3, 0.026 + lvl * 0.051, 0.7) + along)
	add.call("sphere", "rubber", Vector3(0.11, 0, 0), Color(0.85, 0.15, 0.15), TABLE_POS + Vector3(0.9, 0.12, -0.7), 0.07)
	add.call("sphere", "foam", Vector3(0.15, 0, 0), Color(0.95, 0.85, 0.2), TABLE_POS + Vector3(0.4, 0.16, -0.8))
	add.call("sphere", "stone", Vector3(0.17, 0, 0), Color(0.45, 0.44, 0.42), TABLE_POS + Vector3(-0.4, 0.18, -0.8))
	# a PLASTIC BOTTLE (Zeke 10-24: "a plastic bottle thrown at a big ceramic mug — neither breaks, it bounces off"):
	# thin PET, ~40 g — light and soft, so it can't break a mug and nothing breaks it (added LAST: earlier ids unchanged)
	add.call("cylinder", "plastic", Vector3(0.033, 0.22, 0), Color(0.75, 0.88, 0.95), t + Vector3(0.0, 0.11, 0.28), 0.05)

## ---------- torches + overgrowth (Zeke 10-22: "torches for lighting… overgrown grass in areas") ----------
const GALLERY_POS := Vector3(0, -0.02, 33.0)   # just outside the ring behind the spawn, doorway facing the temple
const AVATAR_ROOM_POS := Vector3(-40.0, -0.02, 4.0)
const CITY_POS := Vector3(0.0, 0.0, -190.0)             # the city (city.gd): north of the yard; its gate stands at (0,0,-44)
const BARRACKS_POS := Vector3(40.0, -0.02, 4.0)        # Zeke's barracks room (east, mirror of the avatar room)   # own building outside the ring (west), door toward the temple
func _in_gallery(p: Vector3) -> bool:
	return abs(p.x - GALLERY_POS.x) < 3.6 and p.z > GALLERY_POS.z - 0.6 and p.z < GALLERY_POS.z + 5.6

func _build_torches() -> void:
	for i in COLUMN_COUNT:
		if i % 4 != 0: continue                                   # every 4th column (8 torches)
		var a := TAU * i / COLUMN_COUNT
		var pos := Vector3(cos(a), 0, sin(a)) * (RING_RADIUS - 0.78) + Vector3(0, 2.4, 0)
		var t := Node3D.new(); t.set_script(load("res://scripts/torch.gd")); t.seed = i
		t.position = pos
		t.rotation.y = atan2(-pos.x, -pos.z)                      # flame leans toward the temple centre
		add_child(t)

func _build_overgrowth() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 2026
	var pts := PackedVector3Array()
	# the open courtyard: thicker the farther from the temple (nature taking the open ground back)
	for i in 6500:
		var r := RING_RADIUS + 3.4 + 40.0 * sqrt(rng.randf()); var a := rng.randf() * TAU
		var gp := Vector3(cos(a) * r, -0.02, sin(a) * r)
		if not _in_gallery(gp) and Vector2(gp.x - AVATAR_ROOM_POS.x, gp.z - AVATAR_ROOM_POS.z).length() > 14.0 \
			and Vector2(gp.x - BARRACKS_POS.x, gp.z - BARRACKS_POS.z).length() > 4.5: pts.append(gp)
	# creeping in at the platform rim
	for i in 900:
		var r := rng.randf_range(RING_RADIUS + 1.2, RING_RADIUS + 2.4); var a := rng.randf() * TAU
		pts.append(Vector3(cos(a) * r, 0.0, sin(a) * r))
	# tufts at the column bases
	for c in COLUMN_COUNT:
		var ca := TAU * c / COLUMN_COUNT
		var cp := Vector3(cos(ca), 0, sin(ca)) * RING_RADIUS
		for k in 10:
			var a := rng.randf() * TAU; var r := rng.randf_range(1.0, 1.6)
			pts.append(cp + Vector3(cos(a) * r, 0.0, sin(a) * r))
	var g := MultiMeshInstance3D.new(); g.set_script(load("res://scripts/grass.gd")); g.name = "Overgrowth"
	add_child(g)
	g.setup(pts)
