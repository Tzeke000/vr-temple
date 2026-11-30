extends SceneTree
## (attach9b-1124, DK-9B attachments) STILL: a rail SCOPE attachment (scope4 = the ACOG-class 3.5x, scope_long = the Mark-4-class 8x)
## clamped on the M16A4's receiver rail by the game's own fit rule, seen from the shooter's eye (8 cm behind its eyepiece, on its axis,
## the scope LIVE) in a lit range with a RED MARKER at the bore's point 50 m out (the zero) — the crosshair must sit on the marker.
## Prints the marker's angle off the scope camera's axis (mrad). Needs a GPU:
##   xvfb-run -a godot --path <project> --rendering-method mobile -s tools/attach9b/scope_eye_still.gd -- KIND OUT.png
func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd"); var GS = load("res://scripts/gun_sight.gd")
	var a := OS.get_cmdline_user_args()
	var kind: String = a[0] if a.size() > 0 else "scope4"
	var out: String = a[1] if a.size() > 1 else "/tmp/scope_eye.png"
	get_root().size = Vector2i(900, 700)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_SKY
	var sky := Sky.new(); sky.sky_material = ProceduralSkyMaterial.new(); e.sky = sky; e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.environment = e; get_root().add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, 30, 0); get_root().add_child(sun)
	var ground := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(400, 400); ground.mesh = pm
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.35, 0.45, 0.3); ground.material_override = gm; ground.position.y = -1.6; get_root().add_child(ground)
	var g := RigidBody3D.new(); g.set_script(FA); g.configure("still_m16", "m16a4"); g.freeze = true; g.collision_layer = 0; g.collision_mask = 0
	get_root().add_child(g)
	for i in 3: await process_frame
	var p := RigidBody3D.new(); p.set_script(GS); p.configure("still_" + kind, kind); p.freeze = true; p.collision_layer = 0; p.collision_mask = 0
	get_root().add_child(p); await process_frame
	var r = g.rail
	var ds: Array = p.rail_detents(r)
	if ds.is_empty(): print("NOFIT ", kind); quit(1); return
	var z: float = float(ds[ds.size() / 2])
	var seat: Transform3D = g.rail_seat(r, z)
	p.global_transform = g.global_transform * seat; r.seated = p; p.docked = true
	var muzzle_g: Vector3 = g.global_transform.affine_inverse() * g.muzzle_world()
	p.mount(g, seat, muzzle_g)
	var fold: bool = FA.fold_needed(g.L, z, float((p.K.body[1] as Vector3).z)); g._fold_rear(fold)   # what _on_sight_docked does: the rear leaf lies flat
	# the zero: the bore's point 50 m out (the reticle must cover it) — a red board there, a backstop behind
	var zp: Vector3 = g.muzzle_world() + g.bore_dir() * GS.ZERO_M
	var mk := MeshInstance3D.new(); var sm := BoxMesh.new(); sm.size = Vector3(0.12, 0.12, 0.02); mk.mesh = sm
	var mm := StandardMaterial3D.new(); mm.albedo_color = Color(1, 0.05, 0.05); mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mk.material_override = mm
	get_root().add_child(mk); mk.global_position = zp
	var bk := MeshInstance3D.new(); var bb := BoxMesh.new(); bb.size = Vector3(2.0, 2.0, 0.05); bk.mesh = bb
	var bm := StandardMaterial3D.new(); bm.albedo_color = Color(0.92, 0.9, 0.82); bk.material_override = bm
	get_root().add_child(bk); bk.global_position = zp + g.bore_dir() * 0.1
	for i in 6:
		var q := MeshInstance3D.new(); var qb := BoxMesh.new(); qb.size = Vector3(1.5, 4, 1.5); q.mesh = qb
		var qm := StandardMaterial3D.new(); qm.albedo_color = Color.from_hsv(i / 6.0, 0.8, 0.9); q.material_override = qm
		get_root().add_child(q); q.global_position = zp + Vector3((i - 2.5) * 3.0, 0.4, -15.0 - i * 4.0)
	var K: Dictionary = p.K
	var eye_w: Vector3 = p.global_transform * ((K.lens as Vector3) + Vector3(0, 0, 0.08))
	var eye := Transform3D(p.global_basis, eye_w)
	p.scope_head = func(): return eye
	var cam := Camera3D.new(); cam.fov = 38.0; cam.near = 0.01; get_root().add_child(cam); cam.global_transform = eye; cam.current = true
	for i in 40: await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(out)
	var sc: Transform3D = p.scope_cam_xf()
	var off: float = (-sc.basis.z).angle_to((zp - sc.origin).normalized())
	print("STILL leaf_folded=%s %s %s zoom %.1f scope_r %.4f renders %d live %d  zero-marker off the scope axis %.3f mrad" % [str(fold), kind, out, float(K.zoom), float(K.scope_r), p.scope_renders, p.scope_live_frames, off * 1000.0])
	quit(0)
