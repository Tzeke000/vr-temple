extends Node3D
## Another player as seen by everyone else: a head (with a glowing visor so you can tell which way
## they face), a torso that hangs under the head and follows its yaw, two hands, and a nameplate.
## Driven by Net (set_target ~20 Hz) and smoothed every frame so 20 Hz looks continuous.

var display_name := "guest"
var _head: Node3D
var _torso: Node3D
var _hands: Array[Node3D] = []
var _tgt := [Transform3D(), Transform3D(), Transform3D()]
var _has_target := false
var _tag: Label3D
var _body: AnimatableBody3D        ## makes them solid: you bump into other people, not through them
var _body_shape: CapsuleShape3D
var hand_bodies: Array[AnimatableBody3D] = []   ## solid hands (layer REMOTE_HAND) — high-fives connect
var hand_vel := [Vector3.ZERO, Vector3.ZERO]
var _prev_hand := [Vector3.ZERO, Vector3.ZERO]
var voice: AudioStreamPlayer3D     ## their voice lands here once voice chat exists (Voice bus)
const SMOOTH := 14.0     # higher = snappier

func _ready() -> void:
	var skin := _mat(Color(0.82, 0.78, 0.92))
	_head = Node3D.new(); add_child(_head)
	var hm := MeshInstance3D.new(); var s := SphereMesh.new(); s.radius = 0.12; s.height = 0.26
	hm.mesh = s; hm.material_override = skin; _head.add_child(hm)
	var visor := MeshInstance3D.new(); var vb := BoxMesh.new(); vb.size = Vector3(0.17, 0.05, 0.03)
	visor.mesh = vb; visor.position = Vector3(0, 0.02, -0.11)
	visor.material_override = _mat(Color(0.2, 0.9, 1.0), Color(0.2, 0.9, 1.0), 2.5)
	_head.add_child(visor)
	voice = AudioStreamPlayer3D.new(); voice.bus = "Voice"; _head.add_child(voice)
	var tag := Label3D.new()
	_tag = tag
	tag.text = display_name
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true; tag.fixed_size = false
	tag.pixel_size = 0.0018; tag.font_size = 64; tag.outline_size = 12
	tag.position = Vector3(0, 0.32, 0)
	_head.add_child(tag)
	_torso = MeshInstance3D.new()
	var cap := CapsuleMesh.new(); cap.radius = 0.17; cap.height = 0.7
	(_torso as MeshInstance3D).mesh = cap; (_torso as MeshInstance3D).material_override = skin
	add_child(_torso)
	for i in 2:
		var h := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = Vector3(0.07, 0.04, 0.12)
		h.mesh = b; h.material_override = skin
		add_child(h); _hands.append(h)
	_body = AnimatableBody3D.new()
	var cs := CollisionShape3D.new(); _body_shape = CapsuleShape3D.new()
	_body_shape.radius = 0.25; _body_shape.height = 1.7
	cs.shape = _body_shape; _body.add_child(cs)
	_body.top_level = true
	add_child(_body)
	for i in 2:
		var hb := AnimatableBody3D.new(); hb.top_level = true; hb.sync_to_physics = false
		hb.collision_layer = Layers.REMOTE_HAND; hb.collision_mask = 0
		hb.add_to_group("remote_hand"); hb.set_meta("avatar", self); hb.set_meta("index", i)
		var hcs := CollisionShape3D.new(); var hbs := BoxShape3D.new(); hbs.size = Vector3(0.09, 0.05, 0.15)
		hcs.shape = hbs; hb.add_child(hcs)
		add_child(hb); hand_bodies.append(hb)
	for m in find_children("*", "MeshInstance3D", true, false): Solid.decor(m)   # covered by the capsule / hand bodies
	visible = false

func set_muted(on: bool) -> void:
	if voice: voice.volume_db = -80.0 if on else 0.0
	if _tag: _tag.text = display_name + ("  (muted)" if on else "")

func set_target(h: Transform3D, l: Transform3D, r: Transform3D) -> void:
	_tgt = [h, l, r]
	if not _has_target:
		_has_target = true
		visible = true
		_head.global_transform = h; _hands[0].global_transform = l; _hands[1].global_transform = r

func _process(delta: float) -> void:
	if not _has_target: return
	var k := 1.0 - exp(-SMOOTH * delta)
	_head.global_transform = _head.global_transform.interpolate_with(_tgt[0], k)
	_hands[0].global_transform = _hands[0].global_transform.interpolate_with(_tgt[1], k)
	_hands[1].global_transform = _hands[1].global_transform.interpolate_with(_tgt[2], k)
	for i in 2:
		hand_bodies[i].global_transform = _hands[i].global_transform
		var hp: Vector3 = _hands[i].global_position
		if delta > 0.0: hand_vel[i] = hand_vel[i].lerp((hp - _prev_hand[i]) / delta, 0.5)
		_prev_hand[i] = hp
	# torso: hangs under the head, upright, turned with the head's yaw only
	var fwd := -_head.global_transform.basis.z; fwd.y = 0
	var yaw := atan2(-fwd.x, -fwd.z) if fwd.length() > 0.01 else 0.0
	_torso.global_transform = Transform3D(Basis(Vector3.UP, yaw), _head.global_position + Vector3(0, -0.55, 0))
	# body capsule: floor to just above the head (follows crouching), standing under the head
	var hp := _head.global_position
	var floor_y := hp.y - 1.7 if hp.y > 1.9 else 0.0
	var h: float = clamp(hp.y - floor_y + 0.15, 0.6, 2.3)
	if abs(_body_shape.height - h) > 0.05: _body_shape.height = h
	_body.global_position = Vector3(hp.x, floor_y + h * 0.5, hp.z)

func _mat(c: Color, emit := Color.BLACK, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.5
	if e > 0.0:
		m.emission_enabled = true; m.emission = emit; m.emission_energy_multiplier = e
	return m
