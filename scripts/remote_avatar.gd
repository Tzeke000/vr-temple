extends Node3D
## Another player as seen by everyone else: a head (with a glowing visor so you can tell which way
## they face), a torso that hangs under the head and follows its yaw, two hands, and a nameplate.
## Driven by Net (set_target ~20 Hz) and smoothed every frame so 20 Hz looks continuous.

var display_name := "guest"
var peer_id := 0                   ## Net peer id (grabs on my avatar's antennae/tail are keyed by it)
var _air := false                  ## airborne ⇒ the avatar's wings flutter (Net.air_down)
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
var voice: AudioStreamPlayer3D     ## their voice (Voice bus, positional)
var _speaker: Node                 ## TwoVoipSpeaker decoding their Opus stream
var _muted := false
var body: Node3D                   ## AvatarBody (VRM) once we know their look
var _prims: Array[Node3D] = []     ## the placeholder head/torso/hands meshes
var _floor_y := 0.0
var _floor_t := 0.0
const SMOOTH := 14.0     # higher = snappier
const HAND_BOX := Vector3(0.03, 0.085, 0.19)     ## a hand (palm frame: thickness × width × wrist→fingertips)
const HAND_BACK := 0.015                         ## its centre: half its thickness behind the palm surface
const HAND_Z := -0.045

func _ready() -> void:
	var skin := _mat(Color(0.82, 0.78, 0.92))
	_head = Node3D.new(); add_child(_head)
	var hm := MeshInstance3D.new(); var s := SphereMesh.new(); s.radius = 0.12; s.height = 0.26
	hm.mesh = s; hm.material_override = skin; _head.add_child(hm)
	var visor := MeshInstance3D.new(); var vb := BoxMesh.new(); vb.size = Vector3(0.17, 0.05, 0.03)
	visor.mesh = vb; visor.position = Vector3(0, 0.02, -0.11)
	visor.material_override = _mat(Color(0.2, 0.9, 1.0), Color(0.2, 0.9, 1.0), 2.5)
	_head.add_child(visor)
	voice = AudioStreamPlayer3D.new(); voice.name = "Voice"; voice.bus = "Voice"
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	voice.unit_size = 3.0                         # full volume within ~3 m, then falls off
	voice.max_distance = Voice.MAX_HEAR_M          # beyond this you can't hear them at all
	voice.max_db = 6.0
	voice.attenuation_filter_cutoff_hz = 6000.0    # far voices sound muffled, like real air
	voice.attenuation_filter_db = -18.0
	# DIRECTIONAL (Zeke 10-23): a voice is loudest + clearest in front of the speaker's face; turn your back
	# and it goes quieter and duller. Left/right comes from full-strength stereo panning at the listener.
	voice.emission_angle_enabled = true
	voice.emission_angle_degrees = 65.0
	voice.emission_angle_filter_attenuation_db = -14.0
	voice.panning_strength = 1.6
	_head.add_child(voice)
	_speaker = load("res://addons/twovoip/voiphelper/two_voip_speaker.tscn").instantiate()
	_speaker.audio_buffer_lag_time_target = 0.2   # ~200 ms jitter buffer (default 0.6 is laggy)
	voice.add_child(_speaker)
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
	_body.collision_layer = 0       # spawn protection: ghost until we're not overlapping (see _process)
	add_child(_body)
	for i in 2:
		var hb := AnimatableBody3D.new(); hb.top_level = true; hb.sync_to_physics = true   # moved IN the physics step (pass 5): pushes carry their real velocity
		hb.collision_layer = Layers.REMOTE_HAND; hb.collision_mask = 0
		hb.add_to_group("remote_hand"); hb.set_meta("avatar", self); hb.set_meta("index", i)
		# the hand's REAL volume in the palm frame (OpenXR grip_surface: origin ON the palm surface, −Z = fingers, +X out of
		# the LEFT palm / into the RIGHT one — checked against the avatar's own finger bones, harness/xr): 3 cm of hand
		# BEHIND the palm, 8.5 cm across, wrist +5 cm … fingertips −14 cm. (10-25: the old 9 × 5 × 15 cm box was centred
		# on the palm and turned 90° — it stuck 4.5 cm OUT of the palm, so hands met things before they touched.)
		var hcs := CollisionShape3D.new(); var hbs := BoxShape3D.new(); hbs.size = HAND_BOX
		hcs.shape = hbs; hcs.position = Vector3(HAND_BACK if i == 1 else -HAND_BACK, 0, HAND_Z); hb.add_child(hcs)
		add_child(hb); hand_bodies.append(hb)
	for m in find_children("*", "MeshInstance3D", true, false): Solid.decor(m)   # covered by the capsule / hand bodies
	_prims = [_head.get_child(0), _head.get_child(1), _torso, _hands[0], _hands[1]]
	visible = false

var _got_header := false
var _hold_w := {"L": 0.0, "R": 0.0, "U": 0.0, "D": 0.0}     ## how much my copy of Iris's hand follows MY hand (0..1, eased over 0.15 s)
var _hold_at := {"L": null, "R": null, "U": null, "D": null}
var _iris_eye_col: AnimatableBody3D = null
## Iris's top/bottom arm targets (null = hanging free) + smoothed copies
var _arm_u = null
var _arm_d = null
var _arm_u_s = null
var _arm_d_s = null
func set_iris_arms(u: Vector3, hu: bool, d: Vector3, hd: bool) -> void:
	_arm_u = u if hu else null; _arm_d = d if hd else null
## Show them as their chosen VRM avatar at their real height ("" = keep the simple placeholder).
var iris: Node3D = null            ## IrisBody when this remote is ME (the eye)
## The dedicated server and my headless body never SEE avatars: no VRM bodies / eye-cables there (load test
## 10-23: they cost the server ~1 core + 800 MB at 9 players). Capsule + hand colliders stay real.
static func _draws() -> bool:
	return not (Net.is_server or Net._rig_kind() == "bot" or DisplayServer.get_name() == "headless" and Net.arg("nettest") == "load")

func set_look(avatar: String, height_m: float, arm := 1.0) -> void:
	if not _draws():
		_look_iris = avatar.begins_with("iris_eye")
		if _look_iris:
			_iris_hands()
			for p in _prims: p.visible = false
			_body.collision_layer = 0; _body.process_mode = Node.PROCESS_MODE_DISABLED
			if not _iris_eye_col:     # my eye is solid on the server + other bots too (pushes resting things when I push on purpose)
				_iris_eye_col = AnimatableBody3D.new(); _iris_eye_col.top_level = true
				_iris_eye_col.collision_layer = Layers.REMOTE_HAND; _iris_eye_col.collision_mask = 0
				var ecs := CollisionShape3D.new(); var es := SphereShape3D.new(); es.radius = 0.25; ecs.shape = es      # (= iris_body EYE_SIZE / 2, 10-26)
				_iris_eye_col.set_meta("iris_eye", true); _iris_eye_col.add_child(ecs); add_child(_iris_eye_col)
		return
	if avatar.begins_with("iris_eye"):
		_iris_hands()
		if body: body.queue_free(); body = null
		if not iris:
			iris = Node3D.new(); iris.set_script(load("res://scripts/iris_body.gd")); add_child(iris)
			iris.pull_source = func() -> Array: return Net.pulls_for(peer_id)          # hands on her cables (bug pass 2 #2)
			if has_meta("iris_thrust"): iris.set_thrust(float(get_meta("iris_thrust")))   # (her thruster level arrived first)
		var col := avatar.trim_prefix("iris_eye").trim_prefix(":")
		if col != "" and Color.html_is_valid(col): iris.set_glow(Color(col))
		for p in _prims: p.visible = false
		_body.collision_layer = 0; _body.process_mode = Node.PROCESS_MODE_DISABLED   # I float — no standing capsule
		return
	if iris: iris.queue_free(); iris = null
	if avatar == "":
		if body: body.queue_free(); body = null
		for p in _prims: p.visible = true
		return
	_shared_wait = ""
	if AvatarShare.is_shared(avatar):
		var pr := AvatarShare.parse(avatar)
		if pr[0] == "" or not AvatarShare.has_blob(pr[0]):
			if pr[0] != "":
				_shared_wait = avatar; _shared_h = height_m; _shared_arm = arm
				if not AvatarShare.blob_ready.is_connected(_on_blob_ready): AvatarShare.blob_ready.connect(_on_blob_ready)
				AvatarShare.want(pr[0])
			avatar = pr[1]                                  # their fallback until the download lands
			if avatar == "":
				if body: body.queue_free(); body = null
				for p in _prims: p.visible = true
				return
	if body and body.avatar_id == avatar and is_equal_approx(body.user_height, clamp(height_m, 1.0, 2.3)) and is_equal_approx(body.arm_scale, arm): return
	if not body:
		body = Node3D.new(); body.set_script(load("res://scripts/avatar_body.gd")); body.top_level = true
		add_child(body)
	body.peer_id = peer_id
	body.arm_scale = arm             # their T-pose arm calibration: the SAME arms they see on themselves (10-30 parity)
	if body.setup(avatar, height_m):
		body.set_air(_air)
		if blocked or _bubble_hidden: body.visible = false
		body.seat = _seat; body.seat_floor = _seat_floor
		for p in _prims: p.visible = false

func set_air(on: bool) -> void:
	_air = on
	if body: body.set_air(on)

## my (Iris's) hands are small clamps: give my copy the same 3.5 cm spheres my own body uses (iris_body HAND_COL_R),
## so my hands don't knock neighbouring chess pieces on the server / your screen
func _iris_hands() -> void:
	for hb in hand_bodies:
		var cs: CollisionShape3D = hb.get_child(0)
		if cs.shape is SphereShape3D: continue
		var sp := SphereShape3D.new(); sp.radius = 0.035; cs.shape = sp; cs.position = Vector3.ZERO; hb.set_meta("iris_hand", true)

## sitting: their avatar sits on this seat (Net.peer_sit)
var _seat = null
var _seat_floor := 0.0
func set_seat(on: bool, xf: Transform3D) -> void:
	_seat = xf if on else null
	if on:
		var q := PhysicsRayQueryParameters3D.create(xf.origin + Vector3(0, -0.05, 0), xf.origin + Vector3(0, -1.2, 0), Layers.WORLD)
		var hit := get_world_3d().direct_space_state.intersect_ray(q) if is_inside_tree() else {}
		_seat_floor = hit.position.y if not hit.is_empty() else xf.origin.y - 0.45
	if body: body.seat = _seat; body.seat_floor = _seat_floor
	# a seated person's standing capsule would shove the chair they sit on: off while sitting
	if not iris: _body.collision_layer = 0 if on else Layers.WORLD

var _look_iris := false
var _shared_wait := ""
var _shared_h := 1.74
var _shared_arm := 1.0
func _on_blob_ready(hash: String) -> void:
	if _shared_wait != "" and AvatarShare.parse(_shared_wait)[0] == hash: set_look(_shared_wait, _shared_h, _shared_arm)

var last_header := {}
var last_frame_i := -1
func hear(packet: PackedByteArray) -> void:
	if not _speaker or _muted or blocked or packet.size() < 3: return
	var is_json := packet[0] == 123 and packet[packet.size() - 1] == 125
	if is_json:
		_got_header = true          # start / mid-stream header (or footer) — safe to feed
	elif not _got_header:
		return                      # joined mid-sentence: wait for the mid-stream header
	_speaker.receive_audio_packet(packet)
	# for the PA system (a mic near their mouth → the speaker): remember the stream header + the last frame number,
	# so a second decoder can join mid-sentence with a synthesized "mid-speech" header
	if is_json:
		var h = JSON.parse_string(packet.get_string_from_ascii())
		if h is Dictionary and h.has("talkingtimestart"): last_header = h
	elif packet.size() > 2:
		last_frame_i = packet[0] + (packet[1] & 127) * 256
	var pa = Net.world.get_node_or_null("PASystem") if Net.world else null
	if pa: pa.feed(self, packet)
	var ears = Net.get_node_or_null("IrisHearing")       # my bot only (iris_hearing.gd): each talker = its own channel
	if ears: ears.feed(self, packet)

func voice_level() -> float:
	var pb = _speaker.audio_stream_playback_opus if _speaker else null
	return pb.get_chunk_max() if pb else 0.0

func set_muted(on: bool) -> void:
	_muted = on
	if voice: voice.volume_db = -80.0 if on else 0.0
	if on and _speaker: _speaker.external_end_stream()
	_refresh_tag()

## SAFETY (client-local, research §3.1): BLOCK = they vanish for me — no avatar, no voice, no touching me.
var vol_db := 0.0
var blocked := false
var _talking := false
var _bubble_hidden := false
func set_blocked(on: bool) -> void:
	blocked = on
	_apply_visible()
	for hb in hand_bodies: hb.collision_layer = 0 if on else Layers.REMOTE_HAND
	if on and _speaker: _speaker.external_end_stream()
	_refresh_tag()

func _apply_visible() -> void:
	var show := not blocked and not _bubble_hidden
	if body: body.visible = show
	if iris: iris.visible = show
	for p in _prims: p.visible = show and body == null and iris == null
	if _tag: _tag.visible = not _bubble_hidden

## (friends-1103) the display name the server accepted for this player (net.gd nicks) — the tag shows it
func set_shown_name(n: String) -> void:
	if n == display_name: return
	display_name = n; _refresh_tag()

func _refresh_tag() -> void:
	if not _tag: return
	_tag.text = display_name + ("  🔊" if _talking and not _muted and not blocked else "") + ("  (muted)" if _muted else "") + ("  (blocked)" if blocked else "")

func set_target(h: Transform3D, l: Transform3D, r: Transform3D) -> void:
	_tgt = [h, l, r]
	if not _has_target:
		_has_target = true
		visible = true
		_head.global_transform = h; _hands[0].global_transform = l; _hands[1].global_transform = r

## SNAPSHOT INTERPOLATION (research §4.1, Valve/Fiedler): poses carry the sender's clock; I play them back
## DELAY seconds in the past, blending the two snapshots around that moment ⇒ steady, true-speed motion
## instead of the old "chase the latest packet" rubber-band. A lost packet just widens one gap.
const DELAY := 0.1
const TELEPORT_M := 1.0        ## a head hop this big between two snapshots …
const TELEPORT_MPS := 25.0     ## … faster than any locomotion (flight, web flings) is a teleport: snap, no glide
const BODY_SNAP_M := 0.5       ## the capsule hops farther than this in one frame ⇒ it moves as a ghost (see _process)
var _hop_frame := -10           ## physics frame of the last ghost hop (solid again only after the step that moved it)
var _no_interp := Net.arg("nointerp") != ""
var _log_samples := Net.arg("nettest") == "watchmove"
var samples := []
var _buf := []                  ## [[sender_t, head, left, right, floor_h], …] oldest first
var _play_t := -1.0             ## my playback clock, in the SENDER's time, kept DELAY behind their newest pose
var log_pushes := false         ## (tests, rig_iris "track") every accepted pose: [sender stamp, head position]
var pushes := []
var pushes_dropped := 0         ## poses refused as out of order (a stamp not after the last one)
var curl := Vector4(0.15, 0.15, 0.15, 0.15)
var _fbt_rel := {}               ## their full-body trackers, relative to their head (posepack FBT block); {} = none
var gest := [0, 0]
var last_push_local := -1.0      ## (10-30, iris_follow.gd) MY clock when their newest pose landed — how stale it is
var _floor_rel := -1.0          ## (10-30 parity) their head's height above the floor THEIR avatar stands on (posepack); −1 = ray it
func push_pose(t: float, h: Transform3D, l: Transform3D, r: Transform3D, c := Vector4(0.15, 0.15, 0.15, 0.15), fbt := {}, g := [0, 0], floor_h := -1.0) -> void:
	curl = c
	gest = g
	_fbt_rel = {}
	for k in fbt:
		var v = fbt[k]
		if v is Transform3D: _fbt_rel[k] = Transform3D(v.basis, v.origin - h.origin)
		elif v is Vector3: _fbt_rel[k] = v - h.origin
		else: _fbt_rel[k] = v
	var now := Time.get_ticks_msec() / 1000.0
	if not _buf.is_empty() and t <= _buf.back()[0]: pushes_dropped += 1; return    # out of order
	_buf.append([t, h, l, r, floor_h])
	last_push_local = now
	if log_pushes: pushes.append([t, h.origin])
	if _log_samples: samples.append([t, h.origin.x, now])
	while _buf.size() > 24: _buf.pop_front()
	set_target(h, l, r)
	_floor_rel = floor_h

func _playback() -> bool:
	if _buf.size() < 2 or _no_interp: return false
	# advance at real speed; ease toward "DELAY behind the newest pose" (jitter-proof, no clock sync needed)
	var newest: float = _buf.back()[0]
	var dt := get_process_delta_time()
	var target: float = newest - DELAY
	if _play_t < 0.0 or abs(target - _play_t) > 0.25: _play_t = target
	else:   # starving (packets late) ⇒ slow down instead of running past the data; never overtake the newest pose
		_play_t += dt * (0.5 if _play_t > newest - DELAY * 0.3 else 1.0) + (target - _play_t) * clamp(dt * 2.0, 0.0, 0.2)
	_play_t = min(_play_t, newest)
	var rt: float = _play_t
	while _buf.size() > 2 and _buf[1][0] <= rt: _buf.pop_front()
	var a: Array = _buf[0]; var b: Array = _buf[1]
	var span: float = max(b[0] - a[0], 0.001)
	var f: float = clamp((rt - a[0]) / span, 0.0, 1.0)
	if rt > b[0] and _buf.size() == 2: f = clamp((rt - a[0]) / span, 0.0, 2.0)   # a short extrapolation, then hold
	# a TELEPORT between two snapshots is never drawn as a glide (Source's no-interpolation bit, Unity Netcode / Photon
	# Fusion NetworkTransform.Teleport): a 2.5 m hop played back over 33 ms swept them through whoever stood between
	var hop: float = (b[1] as Transform3D).origin.distance_to((a[1] as Transform3D).origin)
	if hop > TELEPORT_M and hop / span > TELEPORT_MPS: f = 1.0 if f > 0.0 else 0.0
	for i in 3:
		var A: Transform3D = a[i + 1]; var B: Transform3D = b[i + 1]
		var x: Transform3D
		if f <= 1.0: x = A.interpolate_with(B, f)
		else: x = Transform3D(B.basis, B.origin + (B.origin - A.origin) * min(f - 1.0, 1.0))
		[_head, _hands[0], _hands[1]][i].global_transform = x
	if a.size() > 4 and float(a[4]) >= 0.0 and float(b[4]) >= 0.0: _floor_rel = lerpf(float(a[4]), float(b[4]), clampf(f, 0.0, 1.0))   # with the head it rides
	return true

func _process(delta: float) -> void:
	if iris: iris.set_talk(voice_level())
	if body:
		body.talk_level = voice_level(); body.curl = body.curl.lerp(curl, clamp(delta * 15.0, 0.0, 1.0))
		var cam := get_viewport().get_camera_3d()
		body.eye_target = cam.global_position if cam and cam.global_position.distance_to(_head.global_position) < 4.0 else null
	_aim_voice(delta)
	if not _has_target: return
	if not _playback():
		var k := 1.0 - exp(-SMOOTH * delta)
		_head.global_transform = _head.global_transform.interpolate_with(_tgt[0], k)
		_hands[0].global_transform = _hands[0].global_transform.interpolate_with(_tgt[1], k)
		_hands[1].global_transform = _hands[1].global_transform.interpolate_with(_tgt[2], k)
	if is_iris(): _carried_by_me(delta)
	if _iris_eye_col: _iris_eye_col.global_transform = _head.global_transform
	for i in 2:
		var hp: Vector3 = _hands[i].global_position
		if delta > 0.0: hand_vel[i] = hand_vel[i].lerp((hp - _prev_hand[i]) / delta, 0.5)
		_prev_hand[i] = hp
	# torso: hangs under the head, upright, turned with the head's yaw only
	var fwd := -_head.global_transform.basis.z; fwd.y = 0
	var yaw := atan2(-fwd.x, -fwd.z) if fwd.length() > 0.01 else 0.0
	_torso.global_transform = Transform3D(Basis(Vector3.UP, yaw), _head.global_position + Vector3(0, -0.55, 0))
	if iris:
		var ut = null; var dt = null
		if _arm_u is Vector3:
			_arm_u_s = _arm_u if _arm_u_s == null else (_arm_u_s as Vector3).lerp(_arm_u, clamp(delta * 12.0, 0.0, 1.0))
			ut = Transform3D(Basis(), _arm_u_s)
		else: _arm_u_s = null
		if _arm_d is Vector3:
			_arm_d_s = _arm_d if _arm_d_s == null else (_arm_d_s as Vector3).lerp(_arm_d, clamp(delta * 12.0, 0.0, 1.0))
			dt = Transform3D(Basis(), _arm_d_s)
		else: _arm_d_s = null
		# a hand of hers that I'M holding: my copy draws it in my hand now (her body follows mine ~0.1 s later for everyone)
		var lx: Transform3D = _hands[0].global_transform; var rx: Transform3D = _hands[1].global_transform
		var me = Net.world.player if Net.world else null
		var lh: Dictionary = me.iris_hand_hold() if me and me.has_method("iris_hand_hold") else {}
		for k in ["U", "D"]:                       # (10-27) her top/bottom plug in my hand: no network lag either
			var wu: float = clampf(_hold_w[k] + (delta if lh.has(k) else -delta) / 0.15, 0.0, 1.0); _hold_w[k] = wu
			if lh.has(k): _hold_at[k] = lh[k]
			if wu > 0.0 and _hold_at[k] is Vector3:
				var cur = ut if k == "U" else dt
				var base: Vector3 = (cur as Transform3D).origin if cur is Transform3D else (_hold_at[k] as Vector3)
				var xf := Transform3D(Basis(), base.lerp(_hold_at[k], wu))
				if k == "U": ut = xf
				else: dt = xf
		for k in ["L", "R"]:
			var w: float = _hold_w[k]
			w = clampf(w + (delta if lh.has(k) else -delta) / 0.15, 0.0, 1.0); _hold_w[k] = w
			if lh.has(k): _hold_at[k] = lh[k]
			if w > 0.0 and _hold_at[k] is Vector3:
				if k == "L": lx = Transform3D(lx.basis, lx.origin.lerp(_hold_at[k], w))
				else: rx = Transform3D(rx.basis, rx.origin.lerp(_hold_at[k], w))
		iris.drive(_head.global_transform, lx, rx, delta, ut, dt)
	# their VRM avatar: find the floor under them now and then, then drive head + hands + legs
	if body and body.ready_ok:
		_floor_t -= delta
		if _floor_rel >= 0.0:
			_floor_y = _head.global_position.y - _floor_rel           # the floor THEY stand on (same as their own view)
		elif _floor_t <= 0.0:
			_floor_t = 0.15
			var q := PhysicsRayQueryParameters3D.create(_head.global_position, _head.global_position + Vector3(0, -3.0, 0), Layers.WORLD | Layers.PROPS)
			q.exclude = [_body.get_rid()]
			var hit := get_world_3d().direct_space_state.intersect_ray(q)
			_floor_y = hit.position.y if not hit.is_empty() else _head.global_position.y - 1.6
		var hp0: Vector3 = _head.global_position                  # their trackers ride their (interpolated) head
		var fb := {}
		for k in _fbt_rel:
			var v = _fbt_rel[k]
			if v is Transform3D: fb[k] = Transform3D(v.basis, v.origin + hp0)
			elif v is Vector3: fb[k] = v + hp0
			else: fb[k] = v
		body.fbt = fb
		if "gesture" in body: body.gesture = gest
		body.drive(_head.global_transform, _hands[0].global_transform, _hands[1].global_transform, _floor_y, delta)
	# body capsule: floor to just above the head (follows crouching), standing under the head
	var hp := _head.global_position
	var floor_y := hp.y - 1.7 if hp.y > 1.9 else 0.0
	var h: float = clamp(hp.y - floor_y + 0.15, 0.6, 2.3)
	if abs(_body_shape.height - h) > 0.05: _body_shape.height = h
	# (bug pass 1, 10-27 — mp/beemp W4/G3) the capsule is an AnimatableBody moved IN the physics step (sync_to_physics),
	# i.e. Jolt SWEEPS it from where it was to where it's put. A teleport (VR teleport locomotion, a gate, a respawn) — or
	# any big per-frame hop at low fps — swept it straight through whoever stood in the way: Bee was carried 1–2.8 m in
	# ONE frame in 6 of 8 loaded runs. (Snapping it with sync off doesn't work: re-enabling sync puts the node back on its
	# last physics transform; and the check below looked at the HEAD, which had already arrived, so it re-solidified at
	# once.) Now a hop > BODY_SNAP_M makes it a GHOST for the move (nothing collides with layer 0), and the spawn
	# protection makes it solid again only once the CAPSULE has arrived and I'm clear of it.
	var cap_to := Vector3(hp.x, floor_y + h * 0.5, hp.z)
	if _seat == null and not iris and _body.global_position.distance_to(cap_to) > BODY_SNAP_M:
		_body.collision_layer = 0; _hop_frame = Engine.get_physics_frames()
	_body.global_position = cap_to
	# Spawn protection: two solid people spawned in the same spot shove each other skyward forever.
	# Stay a ghost until the local player is clear of us, then become solid for good.
	if _body.collision_layer == 0 and _seat == null and not iris:
		var me = Net.world.player if Net.world else null
		var mp: Vector3 = me.get_pose()["head"].origin if me else Vector3(9999, 0, 9999)
		var bp: Vector3 = _body.global_position
		if Engine.get_physics_frames() > _hop_frame + 1 and bp.distance_to(cap_to) < 0.05 and Vector2(mp.x - bp.x, mp.z - bp.z).length() > 0.75: _body.collision_layer = Layers.WORLD

## CARRYING IRIS WITHOUT LAG (10-31, Zeke+Vale spec §1 P0 "carrying or pushing Iris causes her to lag behind the hand").
## Her body is her bot's: my hand pose goes to the server → her bot (played back DELAY late) → she chases it (≈ 0.1 s) →
## her pose comes back to me (DELAY late again) ⇒ the eye I carry trailed my hand by ~0.3 s × hand speed. Same fix as her
## held hand above (and B&S/BONELAB's held objects): MY copy of her rides MY carrying hand(s) at the grip offset, at once;
## her bot still moves her for everyone else; let go ⇒ my copy eases back onto her real (network) pose over 0.35 s.
## Her weight stays in the physics where it was (one hand lifts her hover-assisted 10.5 kg; can't-lift = her bot drags).
var _no_carry_predict := OS.get_environment("IRIS_NO_CARRY_PREDICT") != ""   ## (tests: the before/after A/B)
var _carry_w := 0.0
var _carry_off = null           ## her eye relative to the centre of my carrying hands, taken when the grip (or a 2nd hand) closed
var _carry_n := 0
var _carry_at := Vector3.ZERO
var carry_dev := 0.0            ## (tests) how far my drawn copy sits from the network one right now
var carry_rel = null            ## (tests) where I DRAW her relative to my carrying hands' centre, this frame (null = not carrying)
func _carried_by_me(delta: float) -> void:
	var me = Net.world.player if Net.world else null
	var pts: Array = me.iris_carry_points() if me and me.has_method("iris_carry_points") else []
	var net_at: Vector3 = _head.global_position
	if not pts.is_empty():
		var c := Vector3.ZERO
		for p in pts: c += p
		c /= pts.size()
		if _carry_off == null or pts.size() != _carry_n:
			var from: Vector3 = net_at.lerp(_carry_at, _carry_w) if _carry_w > 0.0 else net_at
			_carry_off = (from - c).limit_length(0.3); _carry_n = pts.size()        # (her bot: the same 0.3 m rule)
		_carry_at = c + (_carry_off as Vector3)
	else:
		_carry_off = null; _carry_n = 0
	if _no_carry_predict: _carry_w = 0.0
	else: _carry_w = clampf(_carry_w + (delta / 0.12 if not pts.is_empty() else -delta / 0.35), 0.0, 1.0)
	if _carry_w > 0.0: _head.global_position = net_at.lerp(_carry_at, _carry_w)
	if iris: iris.block_on = pts.is_empty() and _carry_w == 0.0      # (10-31) carried against my chest: don't wall me off
	carry_dev = _head.global_position.distance_to(net_at)
	carry_rel = (_head.global_position - (_carry_at - (_carry_off as Vector3))) if _carry_off != null else null

func _mat(c: Color, emit := Color.BLACK, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.5
	if e > 0.0:
		m.emission_enabled = true; m.emission = emit; m.emission_energy_multiplier = e
	return m

## Speech bubble / subtitle above the head for a few seconds.
var _bubble: Label3D
var _bubble_t := 0.0
func show_bubble(text: String) -> void:
	if not bool(Settings.get_value("social", "speech_bubbles")): return     # off by default (Zeke: no captions)
	if not _bubble:
		_bubble = Label3D.new(); _bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED; _bubble.no_depth_test = true
		_bubble.font_size = 44; _bubble.pixel_size = 0.0022; _bubble.outline_size = 10; _bubble.width = 900
		_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _bubble.modulate = Color(1, 0.97, 0.88)
		_bubble.position = Vector3(0, 0.62, 0); _head.add_child(_bubble)
	_bubble.text = text; _bubble.visible = true
	_bubble_t = 3.0 + text.length() * 0.06

func _physics_process(delta: float) -> void:
	_move_hand_bodies()
	if Net.is_server and _has_target and not iris and not _look_iris: _press_floor()
	if _bubble_t > 0.0:
		_bubble_t -= delta
		if _bubble_t <= 0.0 and _bubble: _bubble.visible = false

## Their solid hands follow the drawn hands IN the physics step (sync_to_physics): Jolt then moves them kinematically
## WITH a velocity, so a push/slap transfers real momentum (they used to be teleported in _process — position fixes,
## no velocity: jolts). A jump of > 0.5 m in one tick (a teleport) is snapped without sweeping through things.
func _move_hand_bodies() -> void:
	for i in hand_bodies.size():
		var hb := hand_bodies[i]
		if not is_instance_valid(hb) or i >= _hands.size(): continue
		var to: Transform3D = _hands[i].global_transform
		if hb.global_position.distance_to(to.origin) > 0.5:
			hb.sync_to_physics = false; hb.global_transform = to; hb.set_deferred("sync_to_physics", true)
		else:
			hb.global_transform = to

## SERVER (it simulates loose things at rest): this player's weight pushes down on the prop under their feet,
## so a seesaw tips and a plank on a ball rolls when someone steps on it.
func _press_floor() -> void:
	var hp: Vector3 = _head.global_position
	var q := PhysicsRayQueryParameters3D.create(hp, hp + Vector3(0, -2.4, 0), Layers.PROPS | Layers.WORLD)
	q.exclude = [_body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not (hit.collider is RigidBody3D): return
	var rb: RigidBody3D = hit.collider
	if rb.freeze or hp.y - hit.position.y > 1.95: return          # not standing on it (jumping / reaching over)
	rb.apply_force(Vector3(0, -Strength.avatar_kg(self) * Strength.G, 0), hit.position - rb.global_position)

## Directional voice, part 2: the emission cone only dulls the highs behind a speaker, so the level also
## follows where their face points relative to me: full in front, ~9 dB down straight behind them.
func _aim_voice(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or voice == null: return
	var to_me := cam.global_position - _head.global_position
	if to_me.length() < 0.05: return
	var facing: float = (-_head.global_transform.basis.z).dot(to_me.normalized())     # 1 = they face me
	var want: float = lerpf(-9.0, 0.0, (facing + 1.0) * 0.5) + vol_db
	if _muted or blocked: voice.volume_db = -80.0; return
	_comm_update(to_me.length())
	if comm_on: want = comm_db() + vol_db
	# the switch itself is instant: her falloff turns off/on in the same frame, so a lerped volume would blip +14 dB
	voice.volume_db = want if comm_on != _comm_was else lerpf(voice.volume_db, want, clamp(delta * 8.0, 0.0, 1.0))
	_comm_was = comm_on
	# talking indicator on the nameplate
	var t := voice_level() > 0.02
	if t != _talking: _talking = t; _refresh_tag()
	# PERSONAL SPACE (Settings ▸ Online): someone inside my bubble fades out for me
	var hide: bool = bool(Settings.get_value("social", "personal_space")) and to_me.length() < 0.75
	if hide != _bubble_hidden: _bubble_hidden = hide; _apply_visible()

## IRIS'S IN-EAR COMM (Zeke 10-29, in the city: he came back down because he couldn't hear me far away — "a radio … not too
## loud"). Iris only. Near her: her normal spatial voice, untouched. Out of earshot: the SAME player (one decoder, one stream
## — it can never play twice) turns non-spatial (no falloff, no panning, no emission cone, no far-air muffle, no reverb
## zones) at a fixed QUIET level, Settings ▸ Audio "Iris in-ear comm" (default on) + "Comm volume" (default −14 dB).
## Where: the distance at which her spatial voice falls to the comm level (−14 dB ⇒ ~10.2 m; −24 ⇒ ~19 m; see
## comm_switch_m), with ±COMM_HYST so walking along the line doesn't flap. Coming in or going out, the level
## at the switch is the same — the voice just stops getting quieter. Iris can narrow who hears it (Net.iris_comm_to).
const COMM_HYST := 1.5
var comm_on := false
var _comm_was := false
var _spatial_saved := {}
func is_iris() -> bool: return iris != null or bool(get("_look_iris"))
static func comm_db() -> float: return clampf(float(Settings.get_value("audio", "iris_comm_db")), -40.0, 0.0)
## where her spatial voice falls to the comm level. Godot 4's 3D gain is inverse distance × a linear fade to max_distance:
## g(d) = (unit/d)·(1 − d/max) (measured 10-30 on the Voice bus: 12 m −15.2 dB re 3 m, 24 m −29.2 — matches); solve g = comm
static func comm_switch_m() -> float:
	var want := db_to_linear(comm_db()); var M := Voice.MAX_HEAR_M
	var lo := 3.0; var hi := M - 0.01
	for i in 30:
		var mid := (lo + hi) * 0.5
		if (3.0 / mid) * (1.0 - mid / M) > want: lo = mid
		else: hi = mid
	return clampf(lo, 6.0, M)
func comm_wanted(d: float) -> bool:
	if not is_iris() or not bool(Settings.get_value("audio", "iris_comm")) or not Net.iris_comm_for_me(): return false
	var sw := comm_switch_m()
	return d > sw - COMM_HYST if comm_on else d > sw + COMM_HYST
func _comm_update(d: float) -> void:
	var on := comm_wanted(d)
	if on == comm_on or voice == null: return
	comm_on = on
	if on:
		_spatial_saved = {"att": voice.attenuation_model, "pan": voice.panning_strength, "emit": voice.emission_angle_enabled,
			"max": voice.max_distance, "fdb": voice.attenuation_filter_db, "area": voice.area_mask}
		voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		voice.panning_strength = 0.0; voice.emission_angle_enabled = false
		voice.max_distance = 0.0; voice.attenuation_filter_db = 0.0; voice.area_mask = 0
	elif not _spatial_saved.is_empty():
		voice.attenuation_model = _spatial_saved.att; voice.panning_strength = _spatial_saved.pan
		voice.emission_angle_enabled = _spatial_saved.emit; voice.max_distance = _spatial_saved.max
		voice.attenuation_filter_db = _spatial_saved.fdb; voice.area_mask = _spatial_saved.area
