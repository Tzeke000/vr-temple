extends Node3D
## SLIME TRAY: a low table with a runny green slime and a pink putty (slime.gd) + RESET (Net action slime_reset).
const TOP := 0.7
const HOMES := {"slime_runny": Vector3(-0.22, TOP + 0.01, 0.0), "slime_putty": Vector3(0.22, TOP + 0.01, 0.0)}

func _ready() -> void:
	var wood := PBR.mat("wood", 1.0, Color(0.42, 0.32, 0.26))
	var top := MeshInstance3D.new(); var tm := BoxMesh.new(); tm.size = Vector3(1.0, 0.05, 0.6)
	top.mesh = tm; top.position = Vector3(0, TOP - 0.025, 0); top.material_override = wood; add_child(top); Solid.box(top)
	for x in [-0.44, 0.44]:
		for z in [-0.24, 0.24]:
			var leg := MeshInstance3D.new(); var lm := BoxMesh.new(); lm.size = Vector3(0.05, TOP - 0.05, 0.05)
			leg.mesh = lm; leg.position = Vector3(x, (TOP - 0.05) * 0.5, z); leg.material_override = wood; add_child(leg); Solid.box(leg)
	var rim := StandardMaterial3D.new(); rim.albedo_color = Color(0.2, 0.22, 0.25); rim.roughness = 0.4
	for spec in [[Vector3(0.96, 0.03, 0.02), Vector3(0, TOP + 0.015, 0.28)], [Vector3(0.96, 0.03, 0.02), Vector3(0, TOP + 0.015, -0.28)],
			[Vector3(0.02, 0.03, 0.56), Vector3(0.48, TOP + 0.015, 0)], [Vector3(0.02, 0.03, 0.56), Vector3(-0.48, TOP + 0.015, 0)]]:
		var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = spec[0]; mi.mesh = b; mi.position = spec[1]
		mi.material_override = rim; add_child(mi); Solid.box(mi)
	for id in HOMES: Slimes.spawn(self, id, "runny" if id.ends_with("runny") else "putty", to_global(HOMES[id]))
	var ped := Node3D.new(); ped.set_script(load("res://scripts/pedestal.gd"))
	ped.label = "RESET\nSLIME"; ped.action = "slime_reset"; ped.position = Vector3(0.75, 0, 0.35); add_child(ped)
	var sign_ := Label3D.new(); sign_.text = "SLIME — grab it, squish it, pull it apart\ngreen = runny · pink = putty"; TextBoard.board(sign_)
	sign_.pixel_size = 0.0018; sign_.font_size = 38; sign_.outline_size = 8; sign_.position = Vector3(0, 1.35, -0.3)
	sign_.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(sign_)

func reset() -> void:                 # authority
	_reset_local()
	if Net.online() and Net.is_server: Slimes.reset_rpc()

func _reset_local() -> void:
	Slimes.reset_all(self, HOMES)
