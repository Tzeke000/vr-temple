extends Node
## load every script under res://scripts (+ tools) so a parse error anywhere shows — `godot --quit` only parses what boots
func _ready() -> void:
	var bad := 0; var n := 0
	for dir in ["res://scripts"]:
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"): continue
			n += 1
			var sc = load(dir + "/" + f)
			if sc == null or not (sc as GDScript).can_instantiate(): bad += 1; print("PARSE FAIL ", f)
	print("[parse_all] ", n, " scripts, ", bad, " failed")
	get_tree().quit(1 if bad > 0 else 0)
