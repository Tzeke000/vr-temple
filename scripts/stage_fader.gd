extends Node3D
## A FADER on the stage mixer (stage-1105 S4): a cap in a slot along my local X. In VR a fingertip (group "hand_presser")
## that touches the cap GRABS it and the cap follows the finger along the slot until the finger lifts out — a real fader
## pushed with a fingertip. Emits `moved(value)` at most MOVE_HZ while dragged + once on release. set_value() for ▲ ▼
## presses (desktop E / VR) and for the server's state.
signal moved(v: float)
const MOVE_HZ := 8.0                 ## under the server's "ctrl" budget (12/s)
var length := 0.2
var lo := 0.0
var hi := 1.0
var color := Color.WHITE
var value := 0.0
var dragging := false
var _cap: MeshInstance3D
var _who = null
var _send_t := 0.0
var _pending := false

func _ready() -> void:
	var slot := MeshInstance3D.new(); var sb := BoxMesh.new(); sb.size = Vector3(length + 0.02, 0.006, 0.012); slot.mesh = sb
	var sm := StandardMaterial3D.new(); sm.albedo_color = Color(0.02, 0.02, 0.02); slot.material_override = sm
	slot.position.y = 0.003; add_child(slot); Solid.decor(slot)
	_cap = MeshInstance3D.new(); var cb := BoxMesh.new(); cb.size = Vector3(0.018, 0.022, 0.03); _cap.mesh = cb
	var cm := StandardMaterial3D.new(); cm.albedo_color = color; cm.emission_enabled = true; cm.emission = color; cm.emission_energy_multiplier = 0.5
	_cap.material_override = cm; _cap.position.y = 0.014; add_child(_cap); Solid.decor(_cap)
	set_value(value, false)

func frac() -> float:
	return clampf((value - lo) / maxf(hi - lo, 1e-6), 0.0, 1.0)

func set_value(v: float, emit := true) -> void:
	value = clampf(v, lo, hi)
	if _cap: _cap.position.x = (frac() - 0.5) * length
	if emit: moved.emit(value)

func _physics_process(delta: float) -> void:
	_send_t += delta
	var best = null; var best_x := 0.0
	for p in get_tree().get_nodes_in_group("hand_presser"):
		if not p.has_method("get_segment"): continue
		var seg: Array = p.get_segment(); var r: float = p.radius
		for k in 5:
			var l := to_local((seg[0] as Vector3).lerp(seg[1], k / 4.0))
			var in_slot: bool = absf(l.x) < length * 0.5 + 0.02 and absf(l.z) < 0.03 and l.y < 0.05 + r and l.y > -0.02
			if not in_slot: continue
			var near_cap: bool = absf(l.x - _cap.position.x) < 0.02 + r
			if p == _who or (not dragging and near_cap): best = p; best_x = l.x; break
		if best != null: break
	if best != null:
		if not dragging and p_buzz(best): pass
		dragging = true; _who = best
		var nv := lerpf(lo, hi, clampf(best_x / length + 0.5, 0.0, 1.0))
		if absf(nv - value) > (hi - lo) * 0.002:
			set_value(nv, false); _pending = true
		if _pending and _send_t >= 1.0 / MOVE_HZ:
			_send_t = 0.0; _pending = false; moved.emit(value)
	elif dragging:
		dragging = false; _who = null
		moved.emit(value); _pending = false

func p_buzz(p) -> bool:
	if p.has_method("buzz"): p.buzz()
	return true
