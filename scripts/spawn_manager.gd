extends Node
## "Iris makes things appear." Summon/dismiss whole set pieces at runtime. A dismissed piece is
## queue_free'd (truly gone, not hidden). In multiplayer this is the node a MultiplayerSpawner will
## replicate; for now it's local + driven by a key (flat test) or my control later.

const PIECES := {
	"edm_stage": {"scene": "res://scripts/edm_stage.gd", "pos": TempleSite.AT + Vector3(0, 0, -14)},
}

var _active := {}   # name -> Node

func toggle(piece_name: String) -> bool:
	if _active.has(piece_name):
		dismiss(piece_name)
		return false
	summon(piece_name)
	return true

func summon(piece_name: String, xf = null) -> void:
	if _active.has(piece_name) or not PIECES.has(piece_name):
		return
	var def = PIECES[piece_name]
	var n := Node3D.new()
	n.set_script(load(def.scene))
	if xf is Transform3D: n.transform = xf
	else: n.position = def.pos
	get_parent().add_child(n)
	_active[piece_name] = n
	print("SUMMON ", piece_name, " at ", n.position)

func dismiss(piece_name: String) -> void:
	if not _active.has(piece_name):
		return
	_active[piece_name].queue_free()
	_active.erase(piece_name)
	print("DISMISS ", piece_name, " (freed)")

func is_active(piece_name: String) -> bool:
	return _active.has(piece_name)
