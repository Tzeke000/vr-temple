extends Node3D
## A real push-button. VR: press it with any part of your hand (fingertip, palm, fist) — every
## hand carries a "hand_presser" capsule, and the cap is physically pushed down by however far
## that capsule sinks into it, springing back when you let go. It only fires when pushed from
## ABOVE (a hand that sweeps in from the side doesn't count) and past ~75% of its travel.
## Desktop: walk up, look at it, press E (desktop_press). Emits `pressed`.

signal pressed

@export var color := Color(0.9, 0.06, 0.05)
var cap_r := 0.07
var bare := false                # no housing: a flush cap on something that already has its own look (the DJ controller's pads)
const CAP_H := 0.04
const TRAVEL := 0.025
const REST_Y := 0.045            # cap centre at rest (housing top is 0.03)
const FIRE_AT := 0.75
const RELEASE_AT := 0.3
const COOLDOWN := 0.8

var _cap: MeshInstance3D
var _cap_mat: StandardMaterial3D
var _depress := 0.0
var _latched := false
var _cool := 0.0
var _armed := {}                 # presser -> true once it entered the cap column from above
var _anim := 0.0                 # desktop press animation timer

func _ready() -> void:
	add_to_group("pressable")
	var housing := MeshInstance3D.new()
	var hc := CylinderMesh.new(); hc.top_radius = cap_r + 0.025; hc.bottom_radius = cap_r + 0.03; hc.height = 0.03
	housing.mesh = hc; housing.position.y = 0.015
	var hm := StandardMaterial3D.new(); hm.albedo_color = Color(0.12, 0.12, 0.13); hm.metallic = 0.7; hm.roughness = 0.35
	housing.material_override = hm
	housing.visible = not bare
	add_child(housing)
	Solid.decor(housing)            # sits on the pedestal top, which is already solid
	_cap = MeshInstance3D.new()
	var cc := CylinderMesh.new(); cc.top_radius = cap_r - 0.004; cc.bottom_radius = cap_r; cc.height = CAP_H
	_cap.mesh = cc; _cap.position.y = REST_Y
	_cap_mat = StandardMaterial3D.new(); _cap_mat.albedo_color = color; _cap_mat.roughness = 0.25
	_cap_mat.emission_enabled = true; _cap_mat.emission = color; _cap_mat.emission_energy_multiplier = 0.4
	_cap.material_override = _cap_mat
	add_child(_cap)
	Solid.decor(_cap)               # must NOT be solid: your hand has to sink into it

func desktop_press() -> void:
	if _cool > 0.0: return
	_anim = 0.25
	_fire(null)

func _physics_process(delta: float) -> void:
	_cool = max(_cool - delta, 0.0)
	var target := 0.0
	var who: Node = null
	var top_rest := REST_Y + CAP_H * 0.5
	for p in get_tree().get_nodes_in_group("hand_presser"):
		var seg: Array = p.get_segment()
		var r: float = p.radius
		var lowest := INF
		for i in 7:
			var g: Vector3 = (seg[0] as Vector3).lerp(seg[1], i / 6.0)
			var l := to_local(g)
			if Vector2(l.x, l.z).length() < cap_r + r * 0.6:
				lowest = min(lowest, l.y - r)
		if lowest == INF:
			_armed.erase(p); continue                      # left the column: disarm
		if lowest > top_rest + 0.004:
			_armed[p] = true                               # hovering above: armed
		if _armed.get(p, false):
			var d: float = clamp(top_rest - lowest, 0.0, TRAVEL)
			if d > target: target = d; who = p
	if _anim > 0.0:
		_anim -= delta
		target = max(target, TRAVEL * sin(PI * clamp(1.0 - _anim / 0.25, 0.0, 1.0)))
	# pushed = follow the hand instantly; released = spring back
	_depress = target if target > _depress else lerp(_depress, target, 1.0 - exp(-25.0 * delta))
	_cap.position.y = REST_Y - _depress
	_cap_mat.emission_energy_multiplier = 0.4 + 3.0 * (_depress / TRAVEL)
	if not _latched and _depress >= TRAVEL * FIRE_AT and _cool <= 0.0 and who != null:
		_fire(who)
	elif _latched and _depress <= TRAVEL * RELEASE_AT:
		_latched = false

func _fire(who: Node) -> void:
	_latched = who != null
	_cool = COOLDOWN
	if who and who.has_method("buzz"): who.buzz()
	pressed.emit()
