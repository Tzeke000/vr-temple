extends Node3D
## LUMEN — the temple. An open stone temple you stand in, the iris-eye hovering over a central dais,
## a dusk sky and fireflies. Works in the headset (OpenXR) or as a flat preview/window on a monitor.
## Stage 2+ (grab physics, avatars, full-body, multiplayer) builds on this.

const FarLayer := preload("res://scripts/far_layer.gd")   ## (xrfix-1104) far_scenery(): the cities never render in a mirror
const AVATAR_PATH := "res://assets/iris_eye_body.glb"
const EYE_HEIGHT := 1.6
const AVATAR_SIZE := 1.1
## Temple ×4 wide (Zeke 10-23: "the latter" = 4× the width, ~16× the floor): 56 m across.
const COLUMN_COUNT := 32
const RING_RADIUS := 28.0
const COL_H := 9.0
const YARD_R := 110.0
const RenderDiet := preload("res://scripts/render_diet.gd")
const ShadowQ := preload("res://scripts/shadow_quality.gd")   ## (shadows-1110) Settings ▸ Graphics ▸ Shadows
const DayNight := preload("res://scripts/daynight.gd")   ## (waterhaze-1107) its day-sky shader
const SPAWN := TempleSite.AT + Vector3(0, 0, 9.0)          # facing the dais (-Z)   (tmove9d-1127: every temple-area spot = TempleSite.AT + its old place)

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
var temple_holos: Array = []   ## (skyguide-temple-1115) holo_places.spawn("temple", …): the sky guide kiosk

func _ready() -> void:
	var _bp: Node = null
	if OS.get_environment("IRIS_BOOT_PROBE") != "":      # (client-1031) boot / first-view hitch probe — tests only
		_bp = Node.new(); _bp.set_script(load("res://scripts/boot_probe.gd")); _bp.name = "BootProbe"; _bp.set("w", self)
		_bp.build_begin_ms = Time.get_ticks_msec()
		get_tree().root.add_child.call_deferred(_bp)
	_bt = Time.get_ticks_msec(); _yielded = _bt
	# (lod-1109, VR-234) every code mesh gets LODs, every small thing a far range — now and as things spawn (lod_kit.gd)
	if Net.arg("server") == "": load("res://scripts/lod_kit.gd").watch(self)
	get_tree().node_added.connect(_tag_late)          # (DK-96) every solid built later names a material too (Surfaces.tag_late)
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
	load("res://scripts/armory.gd").prefetch()          # (armory-1111, headless only) the armory's models load on workers during the build
	_build_sky_and_light()
	await _bstep("sky", 0.03)
	_build_temple()
	await _bstep("temple", 0.12)
	_build_motes()
	_avatar = null                               # my eye now walks around as ME (rig_iris)
	var crystal := Node3D.new(); crystal.set_script(load("res://scripts/energy_crystal.gd")); crystal.name = "EnergyCrystal"
	crystal.position = TempleSite.AT + Vector3(0, 2.8, 0); add_child(crystal)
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
	moon.shadow_enabled = true; _shadow_setup(moon); ShadowQ.add_light(moon); add_child(moon); daynight.moon = moon
	add_child(daynight)
	var pg := Node.new(); pg.set_script(load("res://scripts/phys_guard.gd")); pg.name = "PhysGuard"; add_child(pg)   # (gfhang-1123, DK-GF-14) every peer: no body stays NaN > 1 tick
	if Net.arg("server") != "":                    # (misc8d-1121, DK-D8-54) the server's physics black box (scripts/phys_blackbox.gd)
		var bb := Node.new(); bb.set_script(load("res://scripts/phys_blackbox.gd")); bb.name = "PhysBlackBox"; add_child(bb)
	_place_pedestal()
	_build_playground()
	_build_easel()
	_build_torches()
	await _bstep("yard", 0.25)
	var aroom := Node3D.new(); aroom.set_script(load("res://scripts/avatar_room.gd")); aroom.name = "AvatarRoom"
	aroom.position = AVATAR_ROOM_POS
	aroom.rotation.y = atan2(-(AVATAR_ROOM_POS - TempleSite.AT).x, -(AVATAR_ROOM_POS - TempleSite.AT).z)   # doorway faces the temple
	add_child(aroom)
	_build_overgrowth()          # (avatars9d) after the avatar room: the grass keeps out of its footprint, which grows with the avatars
	await _bstep("avatar room", 0.30)
	var barr := Node3D.new(); barr.set_script(load("res://scripts/barracks_room.gd")); barr.name = "BarracksRoom"
	barr.position = BARRACKS_POS
	barr.rotation.y = atan2(-(BARRACKS_POS - TempleSite.AT).x, -(BARRACKS_POS - TempleSite.AT).z)     # entry wall faces the temple
	add_child(barr)
	await _bstep("barracks", 0.35)
	var city := Node3D.new(); city.set_script(load("res://scripts/city.gd")); city.name = "City"   # POWERS 10-25: the skyline
	city.position = CITY_POS                                         # course to web-swing through (north, past the yard)
	add_child(city)
	_build_temple_avenue()
	# (stage-1105 S2) LUMEN TOWER: the new tallest tower, the EDM stage's roof. It joins the City's towers BEFORE the big city's
	# deferred build reads them (the flying cars fly round it; describe's tallest; the skyline stand-in)
	if OS.get_environment("IRIS_NO_BIG_CITY") != "1":
		var tw := Node3D.new(); tw.set_script(load("res://scripts/stage_tower.gd")); city.add_child(tw)
		city.towers.append(tw.tower_entry())      # (tower2-1105: v2 — 1,035 m, near Lumen's middle, its own LOD)
	# (spleef-1105) THE SPLEEF ARENA on the east canyon tower's roof (spleef_arena.gd): BEFORE the big city's deferred build
	# reads the towers (its entry's "pent" makes the flying cars fly over the arena)
	var spl := Node3D.new(); spl.set_script(load("res://scripts/spleef_arena.gd"))
	if OS.get_environment("IRIS_NO_SPLEEF") != "1" and spl.setup(city): city.add_child(spl); Net.spleef.register_arena(spl)   # (IRIS_NO_SPLEEF=1: A/B without it)
	else: spl.free()
	FarLayer.far_scenery(city)                                         # (xrfix-1104) the skyline: eyes yes, mirrors no
	_city2()
	await _bstep("city", 0.55)
	var phys := Node3D.new(); phys.set_script(load("res://scripts/physics_stage.gd")); phys.name = "PhysicsPlayground"
	phys.position = TempleSite.AT + Vector3(12.0, 0, 6.0)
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
	train.position = TRAINING_POS                       # Zeke's Meshy weapons + dummy (10-24 round 2): the armory's front-left (armory-1108)
	train.rotation.y = atan2(SPAWN.x - TRAINING_POS.x, SPAWN.z - TRAINING_POS.z)
	add_child(train)
	await _bstep("training", 0.87)
	var play := Node3D.new(); play.set_script(load("res://scripts/play_corner.gd")); play.name = "PlayCorner"
	play.transform = phys.transform * Transform3D(Basis(), Vector3(9.6, 0, 0.4))   # past the crash-test dummy's end of the playground
	add_child(play)
	await _bstep("play corner", 0.89)
	var decor := Node3D.new(); decor.set_script(load("res://scripts/temple_decor.gd")); decor.name = "TempleDecor"
	decor.position = TempleSite.AT; add_child(decor)    # Zeke's Meshy round 3: braziers, hanging lanterns, fountain + benches
	if OS.get_environment("IRIS_NO_EARTH_TEMPLE") != "1":   # (earthE6-1114) THE EARTH MINI TEMPLE: a kiosk + demo + try-it pad per move (earth_temple.gd)
		var et := Node3D.new(); et.set_script(load("res://scripts/earth_temple.gd")); add_child(et)
	if OS.get_environment("IRIS_NO_WATER_TEMPLE") != "1":   # (water9-1114) THE WATER MINI TEMPLE: a kiosk + demo + controller diagram + try-it pad per water/ice move (water_temple.gd)
		var wt := Node3D.new(); wt.set_script(load("res://scripts/water_temple.gd")); wt.name = "WaterTemple"; add_child(wt)
	if OS.get_environment("IRIS_NO_FIRE_TEMPLE") != "1":   # (f7a-firetemple-1116, list: 7A) THE FIRE MINI TEMPLE: kiosk + demo + controller diagram + try-it pad per fire cast, wall bullseyes (fire_temple.gd)
		var ft := Node3D.new(); ft.set_script(load("res://scripts/fire_temple.gd")); ft.name = "FireTemple"; add_child(ft)
	if OS.get_environment("IRIS_NO_STATUES") != "1":   # (statues8d-1121, DK-8D-1) a stone TEACHING STATUE per move inside each temple court (teaching_statues.gd)
		for tn in ["EarthTemple", "WaterTemple", "FireTemple"]:
			var tpl := get_node_or_null(tn) as Node3D
			if tpl != null: load("res://scripts/teaching_statues.gd").attach(tpl)
	await _bstep("decor", 0.92)
	var armory := Node3D.new(); armory.set_script(load("res://scripts/armory.gd")); armory.name = "Armory"
	armory.position = ARMORY_POS                        # three racks in a U around the arm, open toward the spawn (armory.gd)
	add_child(armory)
	var arm := Node3D.new(); arm.set_script(load("res://scripts/robot_arm.gd")); arm.name = "RobotArm"
	arm.position = ROBOT_AT; arm.rotation.y = atan2(SPAWN.x - ROBOT_AT.x, SPAWN.z - ROBOT_AT.z) - PI * 0.5   # reaches toward the spawn side
	add_child(arm)
	await _bstep("robot arm", 0.94)
	var mirror := Node3D.new(); mirror.set_script(load("res://scripts/mirror.gd")); mirror.name = "Mirror"
	mirror.position = TempleSite.AT + Vector3(-3.4, 0, 11.6)          # just behind-left of the spawn
	mirror.rotation.y = atan2(SPAWN.x - mirror.position.x, SPAWN.z + 0.3 - mirror.position.z)    # glass faces the spawn
	add_child(mirror)
	# (skyguide-temple-1115, Zeke 11-15: "let's just have it in the temple") data-placed holograms with anchor "temple"
	# (data/holo_content.json): the SKY GUIDE kiosk beside the spawn — which moons are up, where + when the others rise
	temple_holos = load("res://scripts/holo_places.gd").spawn("temple", self, TempleSite.AT)
	for nid in ["spar", "master"]: load("res://scripts/npc.gd").spawn(self, nid)   # (npc9d4, Zeke 11-27 01:5x) the two NPCs live in THE TEMPLE (npc.gd SPOTS)
	await _bstep("mirror", 0.96)
	if _preview != "":
		_build_preview_camera()              # headless still render
	elif Net.arg("server") != "":
		_start_dedicated_server()            # headless host on iris-home: no local player (opens its port once fully_built)
	elif Net.arg("bot") != "":
		_spawn_iris()                        # me, as a player, driven over the local control socket (opened once fully_built)
		Voice.start(true)                    # my voice = my TTS fed into the Opus stream (no mic)
		_join_when_fully_built()             # (armwait-1111) not awaited: "[net] online" now means the whole world is in
	elif _load:
		_tag_surfaces_async()
		_load.release_view()
		_spawn_player()
		PhysicsServer3D.set_active(true)
		_load.world_built()
		var guard := Node.new(); guard.set_script(load("res://scripts/client_guard.gd")); add_child(guard)   # crash/memory/auto quality
		if get_tree().root.get_node_or_null("XrExit") == null:   # (exitcrash-1106) desktop too: a close skips the engine teardown that
			var ex := Node.new(); ex.set_script(load("res://scripts/xr_exit.gd")); get_tree().root.add_child.call_deferred(ex)   # corrupts the heap
		Voice.start()
		_open_setup()
		_join_after_big_city()                         # (bootchunks-1106) not awaited: the rest of _ready runs on as before
	else:
		_spawn_player()                      # desktop or VR rig, same interface
		Voice.start()
		_open_setup()
		_auto_join()
	if DisplayServer.get_name() != "headless":
		print("[perf] render diet: %d small/indoor casters cast no sun shadow, %d temple pieces got a draw range" % [RenderDiet.world(self), RenderDiet.temple_ranges(self)])
		# (shadows-1110) mid-sized casters (furniture, crates…) cast a sun shadow only near the camera (Shadows setting)
		var sq := Node.new(); sq.set_script(ShadowQ); sq.name = "ShadowQuality"; add_child(sq)
		print("[shadows] %d mid-sized casters tracked (level %s)" % [ShadowQ.track_world(self), ShadowQ.level])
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
var _lp := OS.get_environment("IRIS_LOADPROF") == "1"     ## (loadfast-1113, DK-121) the launch->world profile's extra lines
func _bstep(what: String, f: float) -> void:
	var now := Time.get_ticks_msec()
	build_steps[what] = now - _bt; _bt = now
	print_verbose("[build] step %s %d ms" % [what, build_steps[what]])
	if _lp: print("[loadprof] step %s %d ms (t %.2f s)" % [what, build_steps[what], now / 1000.0])   # (loadfast-1113) IRIS_LOADPROF=1 only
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

func _tag_late(n: Node) -> void:
	if n is StaticBody3D: Surfaces.tag_late.call_deferred(n)

## Picks desktop vs VR (CLI flag > IRIS_MODE env > auto-detect) and spawns that rig.
## Both rigs expose the same interface, so everything else in the world is rig-agnostic.
func _spawn_player() -> void:
	var picked := LaunchMode.pick()
	print("[launch] ", picked[1])
	if get_node_or_null("/root/Updater"): get_node("/root/Updater").confirm_boot()   # (updater-1107) the new release reached the menu: drop its rollback backup
	if picked[0] == LaunchMode.VR:
		var rig := XROrigin3D.new()
		rig.set_script(load("res://scripts/rig_xr.gd"))
		var rng := RandomNumberGenerator.new(); rng.randomize()
		var a := rng.randf_range(-1.0, 1.0)
		rig.position = SPAWN + Vector3(sin(a) * 1.2, 0, (1.0 - cos(a)) * 0.6)   # facing the dais   · tp-guard: spawn (the VR rig placed before it enters the tree)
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
	r.position = TempleSite.AT + Vector3(0, 0, 2.0)     # by the dais, where the eye always floated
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
const PEDESTAL_POS := TempleSite.AT + Vector3(2.2, 0, 7.6)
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
	var tower = get_tree().get_first_node_in_group("lumen_tower")    # (stage-1105 S2) the stage lives on LUMEN TOWER's roof now
	if tower: return tower.stage_xform()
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
	await until_fully_built()            # (armwait-1111) a joiner's first snapshot has every prop (the armory's weapons too)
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
	# (bp-world-1116) the wizard can END before _auto_join starts waiting for it (the cover is capped at 20 s, the big city
	# may still be building on a slow PC: a quick Skip/close released it with nobody listening) — setup_open stayed true and
	# the join then awaited a setup_released that never came again: a friend's first launch silently OFFLINE for good.
	Settings.setup_released.connect(func(): setup_open = false, CONNECT_ONE_SHOT)
	while _load and is_instance_valid(_load) and _load.state != "done": await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	if is_instance_valid(player): player.open_setup()
	else: setup_open = false

## (bootchunks-1106) a player's big city builds in frames under the cover after world_built (city.gd): join once it's in, as
## when it was built inside the world build — every message about a city node (cars, cranes, sky lanes) finds it
func _join_after_big_city() -> void:
	var city := get_node_or_null("City")
	# (bp-world-1116) CAPPED, as until_fully_built is for bots/the server: city.big_ready() waited on big_done with no way
	# out — a spread build that dies (a script error aborts the coroutine; a model that never loads) left big_pending true
	# for good and the player sat in the world silently OFFLINE (the cover lifts at its own cap)
	var t0 := Time.get_ticks_msec()
	while is_instance_valid(city) and bool(city.get("big_pending")) and Time.get_ticks_msec() - t0 < BIG_JOIN_CAP_S * 1000.0:
		await get_tree().process_frame
	if is_instance_valid(city) and bool(city.get("big_pending")):
		print("[world] the big city is still not built after %d s — joining anyway" % int(BIG_JOIN_CAP_S))
	_auto_join()
const BIG_JOIN_CAP_S := 90.0

## (armwait-1111) THE WORLD IS FULLY BUILT: the builds that finish AFTER the world build are in too — the armory's weapons
## (armory-1111: built over frames, ~6 s headless) and a spread big city. Until then a bot, the server or a test sees props
## appear mid-test and every frame does build work (the 11-11 regress: lanes L2 + settle red on main). The bot's control
## socket (rig_iris.gd — what every offline suite waits for), the bot's join ("[net] online" — what mp/up.sh waits for) and
## the dedicated server's port all open only after this. A build that never finishes (a model that won't load) is waited
## for at most cap_s, loudly.
var fully_built_ms := 0
func fully_built() -> bool:
	var a := get_node_or_null("Armory")
	if a and a.has_method("all_built") and not a.all_built(): return false
	var city := get_node_or_null("City")
	if city and bool(city.get("big_pending")): return false
	return true

func until_fully_built(cap_s := 90.0) -> void:
	var t0 := Time.get_ticks_msec()
	while not fully_built() and Time.get_ticks_msec() - t0 < cap_s * 1000.0:
		await get_tree().process_frame
	if fully_built_ms == 0:
		fully_built_ms = Time.get_ticks_msec()
		var ok := fully_built()
		print("[world] fully built%s (waited %.1f s)" % ["" if ok else " — NOT: gave up after %d s, going on anyway" % int(cap_s), (fully_built_ms - t0) / 1000.0])

func _join_when_fully_built() -> void:
	await until_fully_built()
	_auto_join()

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
	FarLayer.far_scenery(ds)                                           # (xrfix-1104) the real cities: never in a mirror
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
	# (waterhaze-1107) the HDRI through a sky shader that blends it into a CLEAR DAY SKY as the sun climbs (daynight.gd sets
	# `day` 0 → 1 from 4° to 20° of sun): the sunset panorama brightened up WAS the day sky — a pale lavender-white wash
	# under the 0.008 fog (city1 sheet 11-07). Dusk and night (day = 0) are the panorama exactly as before.
	if ResourceLoader.exists("res://textures/sky/sunset.hdr"):
		var pano := ShaderMaterial.new(); pano.shader = DayNight.sky_shader()
		pano.set_shader_parameter("pano", load("res://textures/sky/sunset.hdr"))
		pano.set_shader_parameter("energy", 0.75)
		_sky_mat = pano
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
	_shadow_setup(sun)
	ShadowQ.add_light(sun)                         # (shadows-1110) its distance follows the Shadows setting
	add_child(sun)

## (perf-1105, the 8 ms plan step 2) the sun's + moon's shadow maps: 2 splits out to SHADOW_M instead of the default 4 / 100 m.
## A caster inside all 4 splits was drawn 5× (once per split + the colour pass); at the temple the shadow passes were
## 565 of 932 draws and 1.25 M of 1.68 M prims (xr/renderbudget, perf-1105). Past 60 m a sun shadow in VR is a few pixels.
const SHADOW_M := 60.0
static func _shadow_setup(l: DirectionalLight3D) -> void:
	l.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	l.directional_shadow_max_distance = SHADOW_M
	l.directional_shadow_split_1 = 0.25                # 0–15 m sharp (hands, the table), 15–60 m the rest
	l.directional_shadow_blend_splits = false
	l.directional_shadow_fade_start = 0.85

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
	base.position = TempleSite.AT + Vector3(0, -0.2, 0)
	base.material_override = PBR.mat("sandstone", 2.5, Color(0.86, 0.82, 0.78))
	add_child(base)
	_add_static_body(base, cyl)

	# open paved courtyard around the temple (room for set pieces; nobody walks off the edge)
	var yard := MeshInstance3D.new()
	var ym := CylinderMesh.new(); ym.top_radius = YARD_R; ym.bottom_radius = YARD_R; ym.height = 0.2; ym.radial_segments = 96
	yard.mesh = ym
	yard.position = TempleSite.AT + Vector3(0, -0.12, 0)
	var ymat := PBR.mat("monastery", 3.0, Color(0.82, 0.8, 0.78))
	yard.material_override = ymat
	add_child(yard)
	var ysb := StaticBody3D.new(); var ycs := CollisionShape3D.new()
	var ysh := CylinderShape3D.new(); ysh.radius = YARD_R; ysh.height = 0.2
	ycs.shape = ysh; ysb.add_child(ycs); ysb.position = yard.position
	add_child(ysb)

	# the temple ring echoes a little (stone columns + roof band); big indoor halls get HallReverb
	Voice.make_reverb_zone(self, "TempleReverb", Vector3(RING_RADIUS * 2.0, COL_H + 2.0, RING_RADIUS * 2.0), TempleSite.AT + Vector3(0, (COL_H + 2.0) * 0.5, 0), 0.5)

	# a few concentric step rings up to the dais
	for i in range(3):
		var step := MeshInstance3D.new()
		var sc := CylinderMesh.new()
		sc.top_radius = 4.4 - i * 1.0; sc.bottom_radius = 4.8 - i * 1.0; sc.height = 0.18; sc.radial_segments = 64
		step.mesh = sc
		step.position = TempleSite.AT + Vector3(0, i * 0.18, 0)
		step.material_override = PBR.mat("sandstone", 2.5, Color(0.86, 0.82, 0.78))
		add_child(step)

	# dais top (where the iris hovers)
	var dais := MeshInstance3D.new()
	var dc := CylinderMesh.new(); dc.top_radius = 1.8; dc.bottom_radius = 1.8; dc.height = 0.12; dc.radial_segments = 48
	dais.mesh = dc
	dais.position = TempleSite.AT + Vector3(0, 0.54, 0)
	var dm := PBR.mat("marble", 1.2)
	dais.material_override = dm
	add_child(dais)
	# ONE invisible gentle cone (≈22°) over steps + dais: solid, but you WALK up it (desktop and VR —
	# XR Tools' body has no step-up, so stairs-as-ramp is the robust way). Visible steps sit on it.
	var ramp := CylinderMesh.new(); ramp.top_radius = 1.8; ramp.bottom_radius = 4.8; ramp.height = 0.6
	var rb := StaticBody3D.new(); var rcs := CollisionShape3D.new()
	rcs.shape = ramp.create_convex_shape(); rb.add_child(rcs); rb.position = TempleSite.AT + Vector3(0, 0.3, 0)
	rb.name = "DaisRamp"
	add_child(rb)

	# ring of columns with simple capitals + a connecting architrave
	for i in range(COLUMN_COUNT):
		var a := TAU * i / COLUMN_COUNT
		var pos := Vector3(cos(a) * RING_RADIUS, 0, sin(a) * RING_RADIUS)
		_column(TempleSite.AT + pos)
	# architrave ring (a thin torus-like band on top)
	var band := MeshInstance3D.new()
	var tm := TorusMesh.new(); tm.inner_radius = RING_RADIUS - 0.8; tm.outer_radius = RING_RADIUS + 0.8; tm.rings = 96
	band.mesh = tm
	band.position = TempleSite.AT + Vector3(0, COL_H + 0.5, 0)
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

## fireflies over the temple floor. (perf-1105) ONE MultiMesh of low-poly spheres, no shadow: they were 320 MeshInstances of
## the default SphereMesh (64 × 32 segments ≈ 4 k tris each), every one a sun-shadow caster in all 4 splits — the biggest
## single owner of the temple's draws (xr/renderbudget attribution: ~700 shadow draws + 2.4 M shadow prims at the spawn).
## Same seed, same places, same look (a 2.2 cm glow is ~1 px in the headset at 2 m: 12 × 6 segments are plenty).
## (lod-1109, VR-234, Zeke 11-09 "yes go for it") each mote is now a 20-triangle ICOSAHEDRON (was a 12 × 6 SphereMesh = 168
## tris ⇒ 320 × 168 = 53,760 tris always at LOD0 — a MultiMesh's LOD is picked from its whole AABB, which surrounds the player):
## 6,400 tris. (The 8-tri octahedron, 2,560, was tried first: it reads as a diamond up close.) Same material/emission/colour/
## places, no motion (they never moved). The vertex radius (ico 1.1456 ×, oct 1.347 × the sphere's 0.022 m) keeps the MEAN
## projected area (Cauchy: surface/4 = π·r²), so on average a mote covers the pixels the sphere did; smooth radial normals.
const MOTE_R := 0.022
const MOTE_R_OCT := 0.022 * 1.347
const MOTE_SHAPE := "ico"                        ## "ico" (20 tris) | "oct" (8 tris); IRIS_MOTE_SHAPE overrides (A/B). ICO chosen:
                                                 ## stills at 0.35 m / 1.2 m — the octahedron reads as a DIAMOND, the icosahedron
                                                 ## as a round ball like the old sphere (harness run/lod/motes/sheets)

const MOTE_R_ICO := 0.022 * 1.1456              ## (same mean projected area: 20 faces, 5√3·a²/4 with a = R/0.9511)

## shape "oct" (8 tris) or "ico" (20 tris, the 12-vertex icosahedron — rounder up close). Faces = every vertex triple whose
## three edges are all the shortest edge; any face not wound clockwise-from-outside (Godot's front face) is flipped.
static func mote_mesh(shape := "oct") -> ArrayMesh:
	var dirs: Array = []
	if shape == "ico":
		var ph := (1.0 + sqrt(5.0)) * 0.5
		for a in [-1.0, 1.0]:
			for b in [-ph, ph]: dirs.append_array([Vector3(0, a, b), Vector3(a, b, 0), Vector3(b, 0, a)])
	else:
		dirs = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	var r := MOTE_R_ICO if shape == "ico" else MOTE_R_OCT
	var v := PackedVector3Array(); var n := PackedVector3Array(); var ix := PackedInt32Array()
	for d in dirs: v.append((d as Vector3).normalized() * r); n.append((d as Vector3).normalized())
	var e := INF
	for i in v.size():
		for j in range(i + 1, v.size()): e = minf(e, v[i].distance_to(v[j]))
	var edge := func(i: int, j: int) -> bool: return v[i].distance_to(v[j]) < e * 1.01
	for i in v.size():
		for j in range(i + 1, v.size()):
			if not edge.call(i, j): continue
			for k in range(j + 1, v.size()):
				if not (edge.call(i, k) and edge.call(j, k)): continue
				var t := [i, j, k]
				if (v[j] - v[i]).cross(v[k] - v[i]).dot(v[i] + v[j] + v[k]) > 0.0: t = [i, k, j]   # Godot's front face: clockwise seen from outside
				ix.append_array(PackedInt32Array(t))
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n; arr[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _build_motes() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var mote_mat := _mat(Color(1, 0.85, 0.45), 0.5, Color(1, 0.8, 0.4), 6.0)
	var s: Mesh = mote_mesh(MOTE_SHAPE if OS.get_environment("IRIS_MOTE_SHAPE") == "" else OS.get_environment("IRIS_MOTE_SHAPE"))
	if OS.get_environment("IRIS_OLD_MOTES") == "1":     # (lod-1109) A/B: the old sphere
		var sp := SphereMesh.new(); sp.radius = MOTE_R; sp.height = MOTE_R * 2.0; sp.radial_segments = 12; sp.rings = 6; s = sp
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = s; mm.instance_count = 320
	for i in range(320):
		var r := rng.randf_range(1.0, RING_RADIUS)
		var th := rng.randf_range(0, TAU)
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(cos(th) * r, rng.randf_range(0.5, COL_H * 0.9), sin(th) * r)))
	var m := MultiMeshInstance3D.new(); m.name = "Motes"; m.multimesh = mm; m.material_override = mote_mat; m.position = TempleSite.AT
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	Solid.decor(m)                      # fireflies: you walk through light

func _build_avatar() -> Node3D:
	var scene: PackedScene = load(AVATAR_PATH)
	var holder := Node3D.new()
	add_child(holder)
	holder.position = TempleSite.AT + Vector3(0, 2.6, 0)   # hovering over the dais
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
	cam.position = TempleSite.AT + Vector3(0, EYE_HEIGHT + 0.2, 4.2)
	cam.look_at(TempleSite.AT + Vector3(0, EYE_HEIGHT, 0))
	cam.current = true

## OUT-OF-WORLD RESCUE (Zeke 10-29: "I flung myself with the Spider-Man powers and fell into the abyss under the world —
## if you fall off the map you should get teleported back to the temple"). Below RESCUE_Y (or a NaN position) the LOCAL
## player is dropped back on safe ground: webs cut, flight off, velocity zeroed. Each peer rescues itself (it owns its body).
## WHERE: the last spot you stood on in the same destination (holes-1105, below) — the temple spawn only from the temple.
const RESCUE_Y := -25.0
var rescues := 0                     ## (tests) how many times the local player was rescued

func _player_pos() -> Vector3:
	if player == null: return Vector3.ZERO
	var b = player.get("body") if player.get("body") != null else player
	return (b as Node3D).global_position if b is Node3D else Vector3.ZERO

## (holes-1105, Zeke 11-04: fell through the world in New York and woke up at the temple) the rescue lands you back where
## you last STOOD in the destination you fell in — a real city, the Row Line, Lumen, the temple — not always the temple.
## Every SAFE_EVERY s, standing still-or-walking on a FIXED floor (a StaticBody, not the train / wheel / a prop) that holds
## all round your feet (5 rays: centre + 4 at SAFE_PROBE_R — never the lip of the hole you're about to fall into), the spot
## goes on a short list. The rescue takes the newest spot in the fall's destination that isn't on a teleport pad and isn't
## the spot a rescue just used (falling again from there inside RESCUE_LOOP_S ⇒ an older one); none ⇒ the destination's
## arrival spot (beside its pad, the nearest platform, Lumen's gate), and the temple spawn for the temple.
const SAFE_EVERY := 0.25
const SAFE_KEEP := 32
const SAFE_SPACING := 1.0
const SAFE_PROBE_R := 0.45
const RESCUE_LOOP_S := 10.0
var safe_spots: Array = []           ## [{p: Vector3, dest: String}] newest last
var _safe_t := 0.0
var _last_rescue := {"t": -100.0, "p": Vector3.INF}

func dest_at(p: Vector3) -> String:
	var d := get_node_or_null("Destinations")
	return d.dest_at(p) if d and d.has_method("dest_at") else "temple"

func _track_safe(delta: float) -> void:
	_safe_t -= delta
	if _safe_t > 0.0: return
	_safe_t = SAFE_EVERY
	var b = player.get("body") if player.get("body") != null else player
	if not (b is CharacterBody3D): return
	var grounded: bool = bool(b.get("on_ground")) if b.get("on_ground") != null else (b as CharacterBody3D).is_on_floor()
	if not grounded: return
	var feet: Vector3 = (b as Node3D).global_position
	var spot = _floor_holds(feet)
	if spot == null: return
	if not safe_spots.is_empty() and (safe_spots.back().p as Vector3).distance_to(spot) < SAFE_SPACING: return
	safe_spots.append({"p": spot, "dest": dest_at(spot)})
	if safe_spots.size() > SAFE_KEEP: safe_spots.pop_front()

## the floor under `feet` if it's fixed and holds all round them (→ the spot to stand on), else null
func _floor_holds(feet: Vector3) -> Variant:
	var space := get_world_3d().direct_space_state
	var top := -INF
	for o in [Vector3.ZERO, Vector3(SAFE_PROBE_R, 0, 0), Vector3(-SAFE_PROBE_R, 0, 0), Vector3(0, 0, SAFE_PROBE_R), Vector3(0, 0, -SAFE_PROBE_R)]:
		var q := PhysicsRayQueryParameters3D.create(feet + o + Vector3(0, 0.5, 0), feet + o + Vector3(0, -0.6, 0), Layers.WORLD)
		var h := space.intersect_ray(q)
		if h.is_empty() or not (h.collider is StaticBody3D) or h.collider is AnimatableBody3D or (h.normal as Vector3).y < 0.7: return null
		if o == Vector3.ZERO: top = h.position.y
	return Vector3(feet.x, top + 0.05, feet.z)

## where a fall at `p` lands (the rescue + tests)
func rescue_target(p: Vector3) -> Vector3:
	var dest := dest_at(p) if p.is_finite() else (str(safe_spots.back().dest) if not safe_spots.is_empty() else "temple")
	var d := get_node_or_null("Destinations")
	var looping := Time.get_ticks_msec() / 1000.0 - float(_last_rescue.t) < RESCUE_LOOP_S
	for i in range(safe_spots.size() - 1, -1, -1):
		var s: Dictionary = safe_spots[i]
		if s.dest != dest: continue
		if looping and (s.p as Vector3).distance_to(_last_rescue.p) < 3.0: continue
		if d and d.has_method("on_a_pad") and d.on_a_pad(s.p): continue
		if _near_gate(s.p): continue
		if _floor_holds(s.p) == null: continue                    # (it's gone: a hidden city, a summoned stage's spot…)
		return s.p
	var fb = d.safe_fallback(dest, p) if d and d.has_method("safe_fallback") else null
	return fb if fb != null else SPAWN + Vector3(0, 0.05, 0)

## (regfix-1105) true if `p` is in or right beside a City gate's trigger (city.gd _gate: 2.6 × 0.8 m) — walking up to the LUMEN
## gate leaves your last stood spot ~0.6 m in front of it, and a rescue there sent you through it to the city (powers RS1)
func _near_gate(p: Vector3) -> bool:
	var c := get_node_or_null("City")
	if c == null or c.get("gate_nodes") == null: return false
	for g in c.gate_nodes:
		if not is_instance_valid(g): continue
		var l: Vector3 = (g as Node3D).global_transform.affine_inverse() * p
		if absf(l.x) < 1.3 + 1.0 and absf(l.z) < 0.4 + 1.5 and l.y > -2.0 and l.y < 5.0: return true
	return false

## (bugs8d-1121 DK-D8-53 ★ THE WORLD-WIDE BACKSTOP — Zeke skated into a building corner at ~18 m/s and ended up in the subway
## under the street, ~4 m down: ABOVE RESCUE_Y, so nothing caught it.) A FAST move of the local body (> TUNNEL_V m/s between two
## frames, no teleport in between) whose chest path crosses the FRONT face of a fixed world surface (a StaticBody, not a moving
## platform / the train / skate ice) went THROUGH it — no legal move does that (move_and_slide stops at faces; the CCD-less
## kinematic paths — skating, flight, flings — are what tunnel). The body is put back on the near side of that face, velocity
## killed. Slow moves are never checked (walking / mantling / leaning can't tunnel and must never be second-guessed).
## Guard: unit/skate_corner_unit (TG*).
const TUNNEL_V := 8.0
const TUNNEL_CHEST := 0.9
var tunnels := 0                     ## (tests) how many tunnels were caught
var _tun_prev := Vector3.INF
var _tun_tp := -1

## the fixed WORLD face the chest path a → b crosses from its front side ({} = none): skate ice, moving bodies, back faces skipped
static func tunnel_hit(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, exclude: Array[RID] = []) -> Dictionary:
	if space == null or not a.is_finite() or not b.is_finite(): return {}
	var ex: Array[RID] = exclude.duplicate()
	for _i in 6:
		var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD); q.exclude = ex; q.hit_back_faces = false
		var h := space.intersect_ray(q)
		if h.is_empty(): return {}
		var o = h.collider
		if o is StaticBody3D and not (o is AnimatableBody3D) and not (o as Node).has_meta("ice_skate"): return h
		ex.append(h.rid)
	return {}

func _tunnel_guard(delta: float) -> void:
	var b = player.get("body") if player.get("body") != null else player
	if not (b is CharacterBody3D) or not (b as Node3D).is_inside_tree():
		_tun_prev = Vector3.INF; return
	var body := b as CharacterBody3D
	var chest := body.global_position + body.global_basis.y.normalized() * TUNNEL_CHEST
	var tp := int(Teleport.count)
	var prev := _tun_prev
	_tun_prev = chest
	if tp != _tun_tp or not prev.is_finite() or not chest.is_finite():
		_tun_tp = tp; return
	var d := chest - prev
	if d.length() <= TUNNEL_V * maxf(delta, 1.0 / 240.0) or d.length() > 60.0: return
	# a fast-MOVING body only (velocity says so): a scripted placement that skipped Teleport (a seat, a ride) leaves it still
	if body.velocity.length() < TUNNEL_V * 0.5: return
	var h := tunnel_hit(body.get_world_3d().direct_space_state, prev, chest, [body.get_rid()])
	if h.is_empty(): return
	var r: float = float(body.get("player_radius")) if body.get("player_radius") != null else 0.25
	var off := chest - body.global_position
	var back := (h.position as Vector3) - d.normalized() * (r + 0.1) - off
	body.global_position = back
	body.velocity = Vector3.ZERO
	_tun_prev = back + off
	tunnels += 1
	print("[tunnel] %.1f m/s through %s at %s -> held at %s" % [d.length() / maxf(delta, 1e-4), str((h.collider as Node).name), str(h.position), str(back)])

## (9HF-12) the local body past the map's edge (a web fling, a bike, flight) is held at it: the outward speed goes, the rest stays
var edge_holds := 0                  ## (tests)
func _edge_guard() -> void:
	var b = player.get("body") if player.get("body") != null else player
	if not (b is CharacterBody3D) or not (b as Node3D).is_inside_tree(): return
	var body := b as CharacterBody3D
	var q := edge_hold(body.global_position)
	if q == body.global_position: return
	var out := Vector3(body.global_position.x - q.x, 0, body.global_position.z - q.z).normalized()
	body.global_position = q
	body.velocity -= out * maxf(body.velocity.dot(out), 0.0)
	var w = player.get("_web")
	if w and w.has_method("release_all"): w.release_all(Vector3.ZERO)
	edge_holds += 1

func rescue_player() -> void:
	if player == null: return
	var at := rescue_target(_player_pos())
	_last_rescue = {"t": Time.get_ticks_msec() / 1000.0, "p": at}
	var to := Transform3D(Basis(Vector3.UP, 0.0), at)
	# (telesafe-1106) THE teleport: webs cut, flight off, velocity zeroed; the server lets the claim through while its copy of me
	# is falling out of the world and `at` is a place it saw me stand (Net._tp_claim_ok "rescue")
	if player.get("body") == null and not ("_pos" in player):
		var w = player.get("_web")
		if w and w.has_method("release_all"): w.release_all(Vector3.ZERO)
	Teleport.go(player, at, Vector3.INF, "rescue", {"stop_fly": true, "keep_basis": true})
	rescues += 1
	print("[rescue] fell out of the world -> back at %s in %s" % [to.origin, dest_at(to.origin)])

func _process(delta: float) -> void:
	# (night-1103) a player's world builds across frames (client-load-1102: _ready awaits the cover, then yields between
	# steps), so this ran from the FIRST frame — the REFILL pedestal was placed into an empty world before the sky/temple
	# (and with physics off). Nothing here until the build is done.
	if is_instance_valid(_load) and not _load.built: return
	_t += delta
	var _pp := _player_pos()
	if player and (_pp.y < RESCUE_Y or not _pp.is_finite()): rescue_player()
	elif player: _tunnel_guard(delta); _edge_guard(); _track_safe(delta)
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
const TABLE_POS := TempleSite.AT + Vector3(-6.5, 0, 7.5)
const LOUNGE_POS := TempleSite.AT + Vector3(-16.5, 0, 13.5)   # (kitdrip2-1109) the lounge set: the open south-west floor inside the ring
const CHESS_POS := TempleSite.AT + Vector3(5.5, 0, 12.0)
const RANGE_POS := TempleSite.AT + Vector3(-9.0, 0, -2.0)
const WATER_POS := TempleSite.AT + Vector3(-9.5, 0, 10.8)
const SLIME_POS := TempleSite.AT + Vector3(-8.0, 0, 13.4)
const PA_POS := TempleSite.AT + Vector3(4.0, 0, 7.6)
const JOINTS_POS := TempleSite.AT + Vector3(13.0, 0, -4.0)
const ARMORY_POS := TempleSite.AT + Vector3(0.0, 0, -21.0)      # THE ARMORY (armory-1108, Zeke 11-06: weapons gathered at the BACK of the temple)
const ROBOT_AT := ARMORY_POS                      # Zeke's Meshy robot arm (round 3) — in the MIDDLE of the armory (Zeke 11-06 22:12)
const TRAINING_POS := TempleSite.AT + Vector3(-4.5, 0, -14.5)  # training corner (dagger, mace, shield, wing-chun dummy, laser mount) — 10-24 round 2;
                                               # (armory-1108) moved from (−17.5, −7.5) to just in front of the armory's medieval wing
const RELICS_POS := TempleSite.AT + Vector3(-11.0, 0, -12.0)  # Zeke's Meshy props: gyroscope, chest, sword, flask, torches, energy cell (10-24)
const FIELDS_POS := TempleSite.AT + Vector3(18.0, 0, -12.0)   # moon zone / fan / magnet (physics pass 7)    # hinges & levers (physics pass 6), beside the physics playground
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
	c0.z = fz.call(c0.y) - 0.0125 - 0.026                               # its back face just in front of the legs' plane — (propguard-1112) 26 mm, not 6: its corners were INSIDE two legs (PS1; at 16 still 10 mm in)
	cv.transform = Transform3D(Basis(Vector3.RIGHT, lean), at + c0)
	cv.name = "Canvas"
	add_child(cv); Props.register(cv)

## (hitch2-1111, VR-226) "process" / "physics" are Performance monitors = ONE frame's sample taken every 5 s — they can't
## show a hitch between samples (11-11 the 3060 post-cover question was read off them). Each line now also carries the
## WINDOW's worst frame (wall time between frames), how many frames went over 50 ms, and whether the loading cover was up.
func _perfstats() -> void:
	while true:
		var t_end := Time.get_ticks_msec() + 5000
		var last := Time.get_ticks_usec()
		var worst := 0.0; var hitches := 0
		var up0 := LoadGate._cover_up()
		while Time.get_ticks_msec() < t_end:
			await get_tree().process_frame
			var now := Time.get_ticks_usec(); var ms := (now - last) / 1000.0; last = now
			worst = maxf(worst, ms); if ms > 50.0: hitches += 1
		var up1 := LoadGate._cover_up()
		var cov: String = ("up" if up1 else "lifted") if up0 else "off"     # lifted = came off DURING this window
		print("[perf] fps %.0f  process %.2f ms  physics %.2f ms  nodes %d  active bodies %d  pairs %d  frame max %.0f ms  hitches>50 %d  cover %s" % [Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
			Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS), worst, hitches, cov])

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
	# (props-1105, Zeke 11-04: it broke "like spiky hair") how a wine bottle really breaks (shards.gd cut_opts): the thick NECK
	# (above the shoulder, 70 % up) and the BASE ring with its punt (bottom 6 %) come off as chunks, the thin wall shatters
	# into curved shards — unless the hit lands on the neck/base itself. The wine inside isn't glass: not cut into shards.
	bottle.set_meta("frac_keep", [[0.70, 1.01], [-0.01, 0.06]]); bottle.set_meta("frac_skip", ["wine_red"])
	# (10-26, Zeke: "cups, mugs, glasses, beakers, plates, fruits …") REAL things on the table — CC0 models (props/ASSET_SOURCES.md),
	# real empty masses, materials from materials.json (+ materials_extra.json for food: an apple FLOATS, density 840)
	var real := func(id: String, glb: String, mat: String, kg: float, at: Vector3, collider := ""):
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = id; p.model_path = glb; p.material_name = mat; p.mass_kg = kg; p.model_collider = collider
		p.set("mass_why", "the real object's empty mass (10-26 table: a real plate/fruit/bowl/beaker, not a solid of the CC0 model's drawn size)")
		p.position = at
		add_child(p); Props.register(p)
	real.call("t_plate", "res://props/dinner_plate/dinner_plate.glb", "porcelain", 0.55, t + Vector3(0.36, 0.002, -0.17))
	# (propguard-1112) the fruit lies IN the plate, side by side in its flat centre (the plate's dish is flat to r 3.5 cm, its top
	# 5.8 mm above its foot = 7.8 mm above the table here): at (0.32, 0.009) / (0.42, 0.012) they sat 2-4 mm INSIDE the plate's
	# sloping dish, so the guard shoved the PLATE 20 cm away at every boot (propsettle PS1 + PS2 t_plate)
	real.call("t_apple", "res://props/apple/apple.glb", "apple_fruit", 0.18, t + Vector3(0.36 - 0.037, 0.0115, -0.17))
	real.call("t_orange", "res://props/orange/orange.glb", "orange_fruit", 0.14, t + Vector3(0.36 + 0.039, 0.0115, -0.17))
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
	# (kitdrip-1109, Zeke 11-09 "one chair you could copy-paste over a couch") TWO OFFICE CHAIRS pulled up to the table's +Z side,
	# facing it — the first data-driven FURNITURE (data/furniture.json row "chair_office" → scripts/furniture.gd): 10 kg, a
	# seat at 0.44 m, simple box colliders; grab one and drag it, sit on it, knock it over. Own ids (f_*): the p-counter is untouched.
	for k in 2:
		var ch: RigidBody3D = load("res://scripts/furniture.gd").make("chair_office", "f_chair_%d" % k)
		if ch == null: continue
		ch.transform = Transform3D(Basis(Vector3.UP, PI + (0.25 if k == 0 else -0.2)), TABLE_POS + Vector3(-0.45 + 0.9 * k, 0.01, 0.9))   # (propguard-1112) 0.9 apart: at 0.8 their turned 0.7 m bases overlapped by ~4 cm (PS1)
		add_child(ch); Props.register(ch)
	# (kitdrip2-1109, Zeke 11-09 "we will use it where and when it's needed") A SMALL LOUNGE in the temple's open SOUTH-WEST floor
	# (LOUNGE_POS — empty in a top-down still, off the spawn→dais path, past the playground table): the teal 3-seater and two
	# armchairs in a U open toward the dais, so whoever sits there watches the temple centre / the stage. Real masses: the couch
	# (62 kg) and the leather armchair (57 kg) are two-hand lifts, the victorian (20 kg) one-hand (real weights, weights_1109). Own ids (f_lounge_*): the p-counter is untouched.
	var FU = load("res://scripts/furniture.gd")
	var lf := Vector3(TempleSite.AT.x - LOUNGE_POS.x, 0, TempleSite.AT.z - LOUNGE_POS.z).normalized()          # facing the temple centre
	var lr := Vector3(-lf.z, 0, lf.x)
	var face := func(d: Vector3) -> Basis: return Basis(Vector3.UP, atan2(d.x, d.z))   # a piece's front (+Z) along d
	FU.spawn(self, "couch_teal_lowpoly", Transform3D(face.call(lf), LOUNGE_POS - lf * 1.4 + Vector3(0, 0.01, 0)), "f_lounge_couch")
	FU.spawn(self, "chair_leather_armchair", Transform3D(face.call((lf * 0.35 - lr).normalized()), LOUNGE_POS + lr * 1.75 + lf * 0.2 + Vector3(0, 0.01, 0)), "f_lounge_arm_0")
	FU.spawn(self, "chair_victorian_armchair", Transform3D(face.call((lf * 0.35 + lr).normalized()), LOUNGE_POS - lr * 1.6 + lf * 0.2 + Vector3(0, 0.01, 0)), "f_lounge_arm_1")

## ---------- torches + overgrowth (Zeke 10-22: "torches for lighting… overgrown grass in areas") ----------
const GALLERY_POS := TempleSite.AT + Vector3(0, -0.02, 33.0)   # just outside the ring behind the spawn, doorway facing the temple
const AVATAR_ROOM_POS := TempleSite.AT + Vector3(-40.0, -0.02, 4.0)
const CITY_POS := Vector3(0.0, 0.0, -190.0)             # the city (city.gd): north of the yard; its gate stands at (0,0,-44)
const BARRACKS_POS := TempleSite.AT + Vector3(40.0, -0.02, 4.0)        # Zeke's barracks room (east, mirror of the avatar room)   # own building outside the ring (west), door toward the temple
const EarthTempleS := preload("res://scripts/earth_temple.gd")   # (earthE6-1114) its footprint keeps the yard grass out
const WaterTempleS := preload("res://scripts/water_temple.gd")   # (water9-1114) its footprint keeps the yard grass out
const FireTempleS := preload("res://scripts/fire_temple.gd")   # (f7a-firetemple-1116) its footprint keeps the yard grass out
const TempleGymS := preload("res://scripts/temple_gym.gd")   # (temples8d-1121) the 3 practice gyms behind the courts: no grass in them
## (tmove9d-1127, DK-127) TEMPLE AVENUE: Lumen's central avenue (city.gd, x ≈ 0) runs on south from the city's edge to the
## moved temple's yard — the one walk / ride link (Zeke 11-27: "nothing crazy"). One asphalt slab + one box collider, its top
## 2 cm under the yard's and the city's so it never z-fights where it tucks under them.
const CityS := preload("res://scripts/city.gd")
const AVENUE_TOP := -0.04
func _build_temple_avenue() -> void:
	var z0 := CITY_POS.z + CityS.LUMEN_GROUND.end.y                 # Lumen's south edge (world z)
	var z1 := TempleSite.AT.z - YARD_R + 0.5                        # 0.5 m under the yard: no gap at the slab's corners
	var size := Vector3(CityS.AVENUE_HALF * 2.0, 0.2, z1 - z0)
	var mi := MeshInstance3D.new(); mi.name = "TempleAvenue"; var bm := BoxMesh.new(); bm.size = size; mi.mesh = bm
	mi.position = Vector3(0, AVENUE_TOP - 0.1, (z0 + z1) * 0.5); mi.material_override = _mat(Color(0.16, 0.16, 0.17), 0.95)
	var sb := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size; cs.shape = bs
	sb.add_child(cs); sb.set_meta("surface", "asphalt"); mi.add_child(sb)
	add_child(mi)

## (fix9d3-1128) THE PLAYABLE AREA: world x/z rects a dropped prop may rest in (props.gd out-of-bounds; outside every one, or under
## its KILL_Y, it comes home). The temple square (±250 m, the old KILL_R), Lumen's ground, Temple Avenue's strip between them
## (+2 m each side for a tumble off the kerb). Since the move the avenue was in none: a prop dropped on it went home every 0.5 s.
static func play_areas() -> Array[Rect2]:
	var lumen := Rect2(CityS.LUMEN_GROUND.position + Vector2(CITY_POS.x, CITY_POS.z), CityS.LUMEN_GROUND.size)
	var ah := CityS.AVENUE_HALF + 2.0
	return [Rect2(TempleSite.AT.x - 250.0, TempleSite.AT.z - 250.0, 500.0, 500.0), lumen,
		Rect2(-ah, lumen.end.y, 2.0 * ah, TempleSite.AT.z - YARD_R - lumen.end.y)]
static func in_play(o: Vector3) -> bool:
	return play_areas().any(func(r: Rect2) -> bool: return r.has_point(Vector2(o.x, o.z)))

## (9HF-12, Zeke 11-28 22:30 / 22:38 / 22:42: Bee web-flung OFF THE MAP, a bike "went off the side of the map") THE MAP EDGE: a point
## outside every play area → the nearest point 0.5 m inside one (same height); inside, or further out than EDGE_FAR (another place —
## the Row Line, a train 2 km out — never an escape) → p itself. Callers hold bodies in the temple / Lumen land (dest_at) with it.
const EDGE_FAR := 150.0
static func edge_clamp(p: Vector3) -> Vector3:
	if not p.is_finite() or in_play(p): return p
	var best := p; var bd := INF
	for r in play_areas():
		var q := Vector2(clampf(p.x, r.position.x + 0.5, r.end.x - 0.5), clampf(p.z, r.position.y + 0.5, r.end.y - 0.5))
		var d := q.distance_to(Vector2(p.x, p.z))
		if d < bd: bd = d; best = Vector3(q.x, p.y, q.y)
	return best if bd <= EDGE_FAR else p
## held at the edge? (the local body + the bikes) — only in the temple / Lumen land: a city / the Row Line have their own ground
func edge_hold(p: Vector3) -> Vector3:
	var q := edge_clamp(p)
	return q if q == p or dest_at(p) in ["temple", "city"] else p

func _in_gallery(p: Vector3) -> bool:
	return abs(p.x - GALLERY_POS.x) < 3.6 and p.z > GALLERY_POS.z - 0.6 and p.z < GALLERY_POS.z + 5.6

func _build_torches() -> void:
	for i in COLUMN_COUNT:
		if i % 4 != 0: continue                                   # every 4th column (8 torches)
		var a := TAU * i / COLUMN_COUNT
		var pos := Vector3(cos(a), 0, sin(a)) * (RING_RADIUS - 0.78) + Vector3(0, 2.4, 0)
		var t := Node3D.new(); t.set_script(load("res://scripts/torch.gd")); t.seed = i
		t.position = TempleSite.AT + pos
		t.rotation.y = atan2(-pos.x, -pos.z)                      # flame leans toward the temple centre
		add_child(t)

func _build_overgrowth() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 2026
	var pts := PackedVector3Array()
	# the open courtyard: thicker the farther from the temple (nature taking the open ground back)
	for i in 6500:
		var r := RING_RADIUS + 3.4 + 40.0 * sqrt(rng.randf()); var a := rng.randf() * TAU
		var gp := TempleSite.AT + Vector3(cos(a) * r, -0.02, sin(a) * r)
		if not _in_gallery(gp) and not EarthTempleS.contains(gp) and not WaterTempleS.contains(gp) and not FireTempleS.contains(gp) and not TempleGymS.in_any(gp) and Vector2(gp.x - AVATAR_ROOM_POS.x, gp.z - AVATAR_ROOM_POS.z).length() > 14.0 and not $AvatarRoom.covers(gp, 1.0) \
			and Vector2(gp.x - BARRACKS_POS.x, gp.z - BARRACKS_POS.z).length() > 4.5: pts.append(gp)
	# creeping in at the platform rim
	for i in 900:
		var r := rng.randf_range(RING_RADIUS + 1.2, RING_RADIUS + 2.4); var a := rng.randf() * TAU
		pts.append(TempleSite.AT + Vector3(cos(a) * r, 0.0, sin(a) * r))
	# tufts at the column bases
	for c in COLUMN_COUNT:
		var ca := TAU * c / COLUMN_COUNT
		var cp := TempleSite.AT + Vector3(cos(ca), 0, sin(ca)) * RING_RADIUS
		for k in 10:
			var a := rng.randf() * TAU; var r := rng.randf_range(1.0, 1.6)
			pts.append(cp + Vector3(cos(a) * r, 0.0, sin(a) * r))
	var g := MultiMeshInstance3D.new(); g.set_script(load("res://scripts/grass.gd")); g.name = "Overgrowth"
	add_child(g)
	g.setup(pts)
