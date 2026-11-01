extends SceneTree
## writes each district's return-pad spot ("pad": [x, y, z], city-local) into data/city2/<id>.json — destinations.gd's
## open_spot(), computed once offline so the teleport authority never builds a city just to know where you land.
##   godot --headless --path <project> -s res://tools/city2/add_pad.gd -- midtown_nyc dubai_downtown …
func _initialize() -> void:
	var D = load("res://scripts/destinations.gd")
	for id in OS.get_cmdline_user_args():
		var path := "res://data/city2/%s.json" % id
		var txt := FileAccess.get_file_as_string(path)
		var d: Dictionary = JSON.parse_string(txt)
		d.erase("pad")
		var p: Vector3 = D.open_spot(d)
		var pad := "[%.2f, %.3f, %.2f]" % [p.x, p.y, p.z]
		# (appended as the last key by text: the rest of the file stays byte-identical)
		var i := txt.rfind("}")
		var body := txt.substr(0, i).rstrip(" \n")
		var re := RegEx.create_from_string(',\\s*"pad":\\s*\\[[^\\]]*\\]$')
		body = re.sub(body, "")
		var f := FileAccess.open(path, FileAccess.WRITE); f.store_string(body + ', "pad": ' + pad + "}" + txt.substr(i + 1)); f.close()
		print("PAD %s %s" % [id, pad])
	quit()
