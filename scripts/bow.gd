extends "res://scripts/prop.gd"
## A BOW (Zeke 10-23: "a person could use a bow and arrow and have to aim like in Blade & Sorcery").
## A real prop (pick it up like anything). BLADE & SORCERY-STYLE (Zeke 10-23; research bs_archery_2026-10-23 — numbers
## from Valve's Longbow, BSD-3):
##  · VR: hold the bow in one hand; hold a real ARROW (arrow_item.gd — the rack, or reach behind your shoulder) in the
##    other; bring its back end within SNAP_M of the string ⇒ it CLICKS on (keep gripping — that hand now holds the
##    string). Pull back (≤ DRAW_MAX): the arrow lies on the line from your string hand through the arrow rest, that's
##    your aim. Let go ⇒ it flies at V_MAX·(draw/DRAW_MAX)^0.8. Let go under MIN_DRAW ⇒ the arrow STAYS on the string
##    (grip the string again to draw). Buzz every cm, a stop at full draw, a 4-pulse twang on the bow hand.
##  · Desktop: hold the bow (E), hold LEFT CLICK to draw (full in ~1.2 s), release to shoot where you look.
## Bow local frame: grip at the origin, limbs along ±Y, arrows fly along −Z, the string sits on +Z.

const V_MAX := 55.0
const DRAW_MAX := 0.55
const MIN_DRAW := 0.08
const SNAP_M := 0.08
const ARROW_LEN := 0.78
const TIP_Y := 0.62
const STRING_Z := 0.09
var drawing_hand: Node3D = null        # VR: the palm holding the string
var loaded := false                    # an arrow is on the string
var held_by_test := false              # (headless tests stand in for a hand)
var _last_cm := 0
var desk_draw := -1.0                  # desktop: 0..1 while drawing, −1 = not
var _string: MeshInstance3D
var _im: ImmediateMesh
var _nocked: Node3D

func _init() -> void:
	material_name = "wood"
	var wood := Color(0.45, 0.28, 0.15)
	parts = [
		{"k": "box", "s": Vector3(0.035, 0.22, 0.04), "c": wood, "m": "wood", "o": Transform3D()},                                   # riser / grip
		{"k": "box", "s": Vector3(0.025, 0.46, 0.018), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.RIGHT, 0.22), Vector3(0, 0.33, 0.045))},
		{"k": "box", "s": Vector3(0.025, 0.46, 0.018), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.RIGHT, -0.22), Vector3(0, -0.33, 0.045))},
	]

func _ready() -> void:
	super._ready()
	grips = [{"at": Vector3.ZERO, "curl": Vector2(0.95, 0.85), "reach": 0.25}]   # grab it anywhere near the middle → hand on the riser (B&S)
	second_hand_grab = SecondHandGrab.IGNORE          # your other hand draws the STRING, it doesn't grab the bow
	add_to_group("bow")
	_im = ImmediateMesh.new()
	_string = MeshInstance3D.new(); _string.mesh = _im
	var sm := StandardMaterial3D.new(); sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; sm.albedo_color = Color(0.95, 0.93, 0.85)
	_string.material_override = sm; add_child(_string); Solid.decor(_string)
	_nocked = Node3D.new(); add_child(_nocked); _nocked.visible = false
	var shaft := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.004; cm.bottom_radius = 0.004; cm.height = ARROW_LEN
	shaft.mesh = cm; shaft.rotation_degrees = Vector3(90, 0, 0); shaft.position = Vector3(0, 0, -ARROW_LEN * 0.5)
	var am := StandardMaterial3D.new(); am.albedo_color = Color(0.55, 0.4, 0.25); shaft.material_override = am
	_nocked.add_child(shaft); Solid.decor(shaft)
	_draw_string(Vector3(0, 0, STRING_Z))

func _draw_string(nock_local: Vector3) -> void:
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	_im.surface_add_vertex(Vector3(0, TIP_Y, STRING_Z * 0.6)); _im.surface_add_vertex(nock_local); _im.surface_add_vertex(Vector3(0, -TIP_Y, STRING_Z * 0.6))
	_im.surface_end()

func nock_world() -> Vector3:
	return global_transform * Vector3(0, 0, STRING_Z)

func _held() -> bool:
	return is_picked_up() or desktop_held or held_by_test

## VR: an ARROW held in the other hand, its nock end at the string ⇒ it clicks on; that hand now holds the string
func try_nock_item(item: Node, hand: Node3D) -> bool:
	if not _held() or loaded or drawing_hand != null: return false
	if item.nock_point().distance_to(nock_world()) > SNAP_M: return false
	if item.forward().dot(-global_transform.basis.z) < 0.5: return false     # pointing the right way (toward the target)
	item.return_home()                                    # the real one goes back to the rack; the bow shows its own
	loaded = true; drawing_hand = hand; _last_cm = 0
	_nocked.visible = true
	Haptics.pulse("L", 0.3, 0.03); Haptics.pulse("R", 0.3, 0.03)
	return true

## VR: grip the string again (an arrow is already on it)
func try_draw(palm: Node3D) -> bool:
	if not _held() or not loaded or drawing_hand != null: return false
	if palm.global_position.distance_to(nock_world()) > 0.14: return false
	drawing_hand = palm
	Haptics.pulse("L", 0.2, 0.02); Haptics.pulse("R", 0.2, 0.02)
	return true

func vr_release() -> void:
	if drawing_hand == null: return
	var d := _vr_draw()
	var aim := _vr_aim()
	drawing_hand = null; _draw_string(Vector3(0, 0, STRING_Z))
	if d < MIN_DRAW:                                     # barely drawn: the arrow stays on the string
		_nocked.transform = Transform3D(Basis(), Vector3(0, 0, STRING_Z)); return
	loaded = false; _nocked.visible = false
	_fire(global_transform * Vector3(0, 0.02, -0.1), aim * speed_for(d))
	for k in 4:                                          # the twang: a fading 4-pulse on the bow hand
		get_tree().create_timer(0.05 * k).timeout.connect(func(): Haptics.pulse("L", 0.9 - k * 0.22, 0.03))
	Haptics.pulse("R", 0.3, 0.02)

static func speed_for(d: float) -> float:
	return V_MAX * pow(clamp(d / DRAW_MAX, 0.0, 1.0), 0.8)

func _vr_draw() -> float:
	var h := to_local(drawing_hand.global_position)
	return clamp(h.z - STRING_Z, 0.0, DRAW_MAX)        # the string stops at DRAW_MAX even if your hand goes on

func _vr_aim() -> Vector3:
	return (global_transform * Vector3(0, 0.02, 0) - drawing_hand.global_position).normalized()

## DESKTOP
func desktop_draw_start() -> void:
	desk_draw = 0.0; _desk_t = 0.0; _nocked.visible = true

func desktop_fire(from: Vector3, dir: Vector3) -> void:
	if desk_draw < 0.0: return
	var d := desk_draw
	desk_draw = -1.0; _nocked.visible = false; _draw_string(Vector3(0, 0, STRING_Z))
	if d * DRAW_MAX >= MIN_DRAW: _fire(from + dir * 0.4, dir * speed_for(d * DRAW_MAX))

## ── what everyone ELSE sees: the owner reports [arrow on?, draw] ~12 Hz (+3 trailing "off"s); a remote copy
## shows it and clears itself if the reports stop (an unreliable final packet can't leave a ghost arrow).
var _net_t := 0.0
var _net_tail := 0
var _remote_seen := 0.0
func _net_report(delta: float) -> void:
	if not Net.online() or owner_peer != Props.my_id(): return
	var on := loaded or desk_draw >= 0.0
	if on: _net_tail = 3
	elif _net_tail <= 0: return
	_net_t += delta
	if _net_t < 1.0 / 12.0: return
	_net_t = 0.0
	if not on: _net_tail -= 1
	var d: float = _last_d if drawing_hand != null else (desk_draw * DRAW_MAX if desk_draw >= 0.0 else 0.0)
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	if rg: rg.bow_state(prop_id, on, d)

func show_remote(on: bool, d: float) -> void:
	_remote_seen = 1.5 if on else 0.0
	var nock := Vector3(0, 0, STRING_Z + (d if on else 0.0))
	_draw_string(nock)
	_nocked.visible = on; _nocked.transform = Transform3D(Basis(), nock)

func _process(delta: float) -> void:
	_net_report(delta)
	if _remote_seen > 0.0:
		_remote_seen -= delta
		if _remote_seen <= 0.0: show_remote(false, 0.0)
	if drawing_hand != null:
		if not _held(): drawing_hand = null; loaded = false; _nocked.visible = false; return
		var d := _vr_draw()
		var cm := int(d * 100.0)
		if cm != _last_cm:                                 # a tick every centimetre, stronger as it bends
			_last_cm = cm; Haptics.pulse("R", 0.1 + 0.4 * d / DRAW_MAX, 0.012); Haptics.pulse("L", 0.05 + 0.3 * d / DRAW_MAX, 0.012)
			if d >= DRAW_MAX - 0.001: Haptics.pulse("R", 0.6, 0.04)
		var nock := Vector3(0, 0, STRING_Z + d)
		_draw_string(nock)
		_nocked.visible = true
		_nocked.global_transform = Transform3D(Basis.looking_at(_vr_aim(), Vector3.UP), global_transform * nock)
		_last_d = d
	elif desk_draw >= 0.0 and not desktop_held and not is_picked_up():
		desk_draw = -1.0; _nocked.visible = false; _draw_string(Vector3(0, 0, STRING_Z))   # dropped mid-draw
	elif desk_draw >= 0.0:
		_desk_t += delta
		desk_draw = 1.0 - exp(-_desk_t / 0.45)                       # full draw ≈ 1.2 s
		var nock := Vector3(0, 0, STRING_Z + desk_draw * DRAW_MAX)
		_draw_string(nock)
		_nocked.transform = Transform3D(Basis(), nock)
var _desk_t := 0.0
var _last_d := 0.0

func _fire(from: Vector3, v: Vector3) -> void:
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	var ex: Array[RID] = [get_rid()]                  # fire_arrow wants Array[RID] — an untyped literal made EVERY shot fail
	if rg: rg.fire_arrow(from, v, ex)
