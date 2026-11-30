extends Node
## (scenes/hub_test.tscn) THE TELEPORT HUB + a city's return pad, in the REAL game world (offline desktop, no ports): stills for Iris to look at.
##   DISPLAY=:84 godot --path . --rendering-driver vulkan --resolution 1280x720 res://scenes/hub_test.tscn -- --desktop OUTDIR
## → OUTDIR/<shot>.png (then city2_sheet.py OUTDIR OUTDIR/sheet.jpg)
var out := ""
var cam: Camera3D
var n := 0

var w: Node

func _ready() -> void:
	for a in OS.get_cmdline_user_args(): if not a.begins_with("--"): out = a
	w = load("res://scenes/main.tscn").instantiate(); add_child(w)
	_go.call_deferred()

func _go() -> void:
	for i in 90: await get_tree().process_frame
	var ds = w.get_node_or_null("Destinations")
	if ds == null: print("HUB no Destinations"); get_tree().quit(1); return
	var dn = w.get_node_or_null("DayNight")
	if dn and dn.has_method("set_hour"): dn.set_hour(13.0)
	ds.ensure("midtown_nyc")
	var H: Vector3 = ds.HUB_POS
	var f := atan2(-TempleSite.local(H).x, -TempleSite.local(H).z)
	var front := Vector3(sin(f), 0, cos(f))
	var pad: Vector3 = ds.cities.midtown_nyc.pad
	cam = Camera3D.new(); cam.fov = 75.0; w.add_child(cam); cam.current = true
	var shots := {
		"hub_from_yard": [H + front * 16.0 + Vector3(0, 1.7, 0), H + Vector3(0, 1.8, 0)],
		"hub_overhead": [H + front * 10.0 + Vector3(4, 18, 0), H],
		"hub_inside": [H + front * 3.5 + Vector3(0, 1.7, 0), H - front * 4.0 + Vector3(0, 1.6, 0)],
		"yard_context": [TempleSite.AT + Vector3(0, 30, 25), H + Vector3(0, 0, -10)],
		"midtown_pad": [pad + Vector3(7, 1.7, 7), pad + Vector3(0, 1.4, 0)],
		"midtown_pad_up": [pad + Vector3(4, 1.7, 9), pad + Vector3(-10, 60, -60)],
	}
	for k in shots:
		var p: Array = shots[k]
		if p[0].z < -1000.0 and not ds.cities.midtown_nyc.shown or p[0].z < -1000.0 and ds._far_saved < 0.0:
			ds.go("midtown_nyc", pad + Vector3(3, 0, 0), pad)          # (the player goes: the city shows + the far plane)
			for i in 60: await get_tree().physics_frame
			cam.current = true
		cam.global_position = p[0]; cam.look_at(p[1], Vector3.UP)
		for i in 40: await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(out.path_join(k + ".png")); print("HUB shot ", k)
	get_tree().quit()
