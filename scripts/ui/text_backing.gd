extends Node3D
## (textui-1109, DK-54) the hologram backing behind a TextBoard.board()ed Label3D. It is a DATA node (no draw of its own):
## it holds the backing's size/offset/tint/billboard/range and keeps ONE instance in a TextBatch MultiMesh up to date
## (textui2-1109: one quad per label cost ≈ +12 draws at temple_centre_n — batched, a whole cell of boards = 1 draw).
## Syncs itself to its label when it enters the tree (the label's text / billboard / draw range / colour are usually set
## AFTER board() is called), follows the label's transform + visibility by notification (zero cost while still), and
## re-fits when the text or draw range changes — checked ~4× a second, a compare.
## `on_top` (the HUD hint, drawn through walls, rides the head every frame) is NOT batched: it draws its own quad child.
var _last := "\u0001"
var _last_range := -1.0
var _acc := 0.0
var tint_auto := true
var tint := Color(0.3, 0.9, 1.0)
var on_top := false
var size := Vector2.ZERO               ## the backing quad's size, in the label's local units
var offset := Vector3.ZERO             ## the quad's centre in the label's local units (z < 0 = behind the words)
var billboard := 0                     ## the label's billboard mode (0 off, 1 on, 2 fixed-Y)
var range_end := 0.0                   ## the label's draw range (0 = unlimited) — the backing hides exactly with its words
var quad: MeshInstance3D               ## on_top only: the backing's own quad
var batch = null                       ## TextBatch.Batch this backing is drawn in (null = not drawn right now)
var slot := -1

func _ready() -> void:
	set_notify_transform(true)
	sync_now()

func sync_now() -> void:
	var l := get_parent() as Label3D
	if l == null: return
	if tint_auto: tint = TextBoard.tint_for(l.modulate)
	billboard = int(l.billboard)
	range_end = l.visibility_range_end
	_last_range = range_end
	_last = l.text
	TextBoard.refit(l)

## called by TextBoard.refit() once size/offset are set: push the new shape to wherever this backing is drawn
func shape_changed() -> void:
	if on_top:
		if quad == null:
			quad = MeshInstance3D.new(); quad.name = "Quad"; quad.mesh = QuadMesh.new()
			quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(quad)
		(quad.mesh as QuadMesh).size = size
		(quad.mesh as QuadMesh).center_offset = offset
		quad.material_override = TextBoard.material_for(tint, billboard, true)
		quad.visibility_range_end = range_end
		quad.visible = drawn_wanted()
		return
	_update_batch()

func drawn_wanted() -> bool:
	var l := get_parent() as Label3D
	return l != null and is_inside_tree() and is_visible_in_tree() and l.text.strip_edges() != "" and size.x > 0.0

func _update_batch() -> void:
	if on_top: return
	if not drawn_wanted():
		if batch != null: TextBatch.remove(self)
		return
	TextBatch.place(self)

func _notification(what: int) -> void:
	if on_top: return
	match what:
		NOTIFICATION_TRANSFORM_CHANGED:
			if batch != null: TextBatch.moved(self)
		NOTIFICATION_VISIBILITY_CHANGED:
			_update_batch()
		NOTIFICATION_EXIT_TREE:
			if batch != null: TextBatch.remove(self)

func _process(dt: float) -> void:
	_acc += dt
	if _acc < 0.25: return
	_acc = 0.0
	var l := get_parent() as Label3D
	if l == null: return
	if l.text != _last or l.visibility_range_end != _last_range or int(l.billboard) != billboard:
		sync_now()
