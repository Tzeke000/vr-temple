extends SceneTree
## (b9rails2-1124, Zeke 09:0x) STILL: the railgun's eyepiece seen from the shooter's eye (8 cm behind it, on its axis, the scope LIVE) in a
## lit range — does the zoomed picture fill the whole green ring? Needs a GPU:
##   xvfb-run -a godot --path <project> --rendering-method mobile -s tools/b9rails2/rg_eye_still.gd -- OUT.png [scope_r override]
func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd")
	var a := OS.get_cmdline_user_args()
	var out: String = a[0] if a.size() > 0 else "/tmp/rg_eye.png"
	get_root().size = Vector2i(900, 700)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_SKY
	var sky := Sky.new(); sky.sky_material = ProceduralSkyMaterial.new(); e.sky = sky; e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.environment = e; get_root().add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, 30, 0); get_root().add_child(sun)
	var ground := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(400, 400); ground.mesh = pm
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.35, 0.45, 0.3); ground.material_override = gm; ground.position.y = -1.6; get_root().add_child(ground)
	for i in 8:
		var p := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(1.5, 4, 1.5); p.mesh = bm
		var m := StandardMaterial3D.new(); m.albedo_color = Color.from_hsv(i / 8.0, 0.8, 0.9); p.material_override = m
		p.position = Vector3((i - 3.5) * 3.0, 0.4, -60.0 - i * 5.0); get_root().add_child(p)
	var g := RigidBody3D.new(); g.set_script(FA); g.configure("still_rg", "railgun"); g.freeze = true
	if a.size() > 1:                                   # a scope_r override (the BEFORE still): on this gun's own copy, before _ready builds the lens
		var Lc: Dictionary = (g.L as Dictionary).duplicate(true); Lc["scope_r"] = float(a[1]); g.L = Lc
	get_root().add_child(g)
	for i in 5: await process_frame
	var L: Dictionary = g.L
	var eye_l: Vector3 = (L.scope_eye as Vector3) + Vector3(0, 0, 0.08)
	var eye := Transform3D(g.global_basis, g.global_transform * eye_l)
	g.head_source = func(): return eye
	var cam := Camera3D.new(); cam.fov = 38.0; cam.near = 0.01; get_root().add_child(cam); cam.global_transform = eye; cam.current = true
	for i in 40: await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(out)
	print("STILL ", out, " scope_r ", L.scope_r, " renders ", g.scope_renders)
	quit(0)
