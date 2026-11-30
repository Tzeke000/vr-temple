extends SceneTree
func _init():
	var a := OS.get_cmdline_user_args()
	for n in ["l1","l2","l3"]:
		var svg := FileAccess.get_file_as_string("%s/%s.svg" % [a[0], n])
		var img := Image.new()
		img.load_svg_from_string(svg, 2048.0 / 160.0)
		img.save_png("%s/%s.png" % [a[0], n])
	quit()
