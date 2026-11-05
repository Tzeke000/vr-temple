@tool
extends EditorPlugin
## (srvexport-1104) registers strip_textures_export.gd — editor-only, never loaded by the game.

var _exp: EditorExportPlugin

func _enter_tree() -> void:
	_exp = preload("res://addons/server_export/strip_textures_export.gd").new()
	add_export_plugin(_exp)

func _exit_tree() -> void:
	remove_export_plugin(_exp)
	_exp = null
