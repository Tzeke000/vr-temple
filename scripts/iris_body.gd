extends Node3D
## IRIS's body in the temple — the SAME body as my app (CyborgEye + eyeArms3d): the cyborg eye with four
## CABLE ARMS coming out of sockets on the ball (right / left = my hands, up / down hang and sway).
## Each cable = a damped Verlet chain (root pinned inside its socket, bending stiffness, limited stretch),
## drawn as a bundle of 4 copper wires + 2 glowing light strips; a hand = dark clamp + gunmetal connector
## + gold pins at the tip.
## ★ 10-25 SMOOTH CABLES (Zeke in VR: "your arms wiggle a lot") — measured from a viewer at 72 fps
## (harness/mp/irisarms.py): idle L/R cables writhed ~1 cm every frame (HF jitter 23 mm RMS) and the wire bundle's
## frame flipped up to 170°/frame. Causes: (1) the bending term pulled every node toward its neighbours' midpoint —
## it shortens a slack cable while the length constraint lengthens it, so the two fought FOREVER (never settles);
## (2) one Verlet step per RENDER frame, damping per frame ⇒ different physics at 30/72/90 fps; (3) the drawn frame
## used world UP and switched axes at |t·UP| = 0.95 ⇒ the wires spun. Now: every frame is split into equal substeps
## ≤ SUB_MAX long (time-corrected Verlet, time-based damping ⇒ the same cable at 30/72/90/144 fps; the last substep
## lands exactly on this frame's head + hands, so nothing trails), the app's one-sided bending (eyeArms3d.ts: i↔i+2 ≥ 1.86 L — satisfiable),
## a rotation-minimising frame transported from my head, and the tube is a STATIC mesh bent on the GPU from
## the 18 nodes (shader) ⇒ every frame, no per-frame CPU mesh rebuild. Driven by three transforms like any player: head (= the eye) + two hands.
## The eye model faces +Z in glTF (three.js), Godot's forward is −Z ⇒ it's turned 180° (10-23 fix:
## Zeke saw my back). Eye + hand tips are solid (REMOTE_HAND) so people can touch / high-five me.

const EYE_SIZE := 0.50                ## (10-26, Zeke: "make me a bit BIGGER" — the hardware budget, research §4: ~0.50 m, 42 kg)
const HAND_COL_R := 0.035
const N := 18                    # chain nodes
const ARM_LEN := 0.78            # rest cable length (stretches up to MAX_STRETCH)
const MAX_STRETCH := 1.3
const ITER := 4                  # constraint passes per substep
const SUB_MAX := 0.0145          # s: longest cable substep (72 fps → 1 × 13.9 ms, 90 → 1 × 11.1, 60 → 2 × 8.3, 30 → 3 × 11.1)
const DAMP_HELD := 8.0           # 1/s velocity damping, a cable reaching for a target (≈ critical for its sag swing)
const DAMP_FREE := 3.5           # 1/s, a hanging cable (sways longer)
const G_HELD := 9.8              # m/s² sag pull (the SHAPE is set by the slack; g sets how fast it settles — 1.6 crept for 2 s)
const G_FREE := 6.0
## ★ 11-12 (Zeke: "the top cable dangles IN FRONT of you and TWITCHES"): the free top cable used to hang and be shoved
## back by a weak 1.5 m/s² push (U_BACK), then lifted out of my view cone node by node — the cone projection snapped
## nodes every frame it caught one (the twitch). Now, when nobody uses it, it FLOATS: its tip rests at U_FLOAT (head
## frame, up + behind my eye) like my hands rest at their pose — target-driven, DAMP_HELD, a light lift-off gravity
## (G_FLOAT) and a slow breath on the target (U_BOB, ≤ 1.5 cm at < 0.12 Hz) so it's alive but never buzzes.
const U_FLOAT := Vector3(0.0, 0.52, 0.40)      ## head frame: +Y up, +Z BEHIND (forward is −Z)
const U_FLOAT_LEN := 0.70                      ## × ARM_LEN — a little slack between socket and floating tip (an arc, not a rod)
const G_FLOAT := 2.5                           ## m/s²: it floats — only a hint of sag
const U_BOB := Vector3(0.010, 0.015, 0.010)    ## m, slow breathing on the floating tip
## ★ 11-12 (Zeke: "bottom keeps hanging, but STIFFER"): the free bottom cable swayed like a rope. It still hangs, but
## damped harder and breathing less.
const DAMP_D := 7.0                            ## 1/s (DAMP_FREE 3.5 before)
const D_BREATH := 0.35                         ## × the free-cable breathing push (0.9 m/s² at the tip)
const VIEW_HALF_X := deg_to_rad(55.0)   ## my camera's view (rig_iris sight: 110° × 70°) — free cables stay out of it
const VIEW_HALF_Y := deg_to_rad(35.0)
const BEND_K := 0.93             # one-sided bending: node i ↔ i+2 at least 2·seg·BEND_K apart (the app's rule)
const WIRES := 6
const WIRE_R := 0.0095
const BUNDLE_R := 0.021
## ★ 11-12 (Zeke: "your arms look low-poly even up close"): each wire was a 6-sided tube everywhere. Now 14 sides near
## (smooth radial normals), the old 6 past CABLE_LOD_M from the camera (a 9.5 mm wire's facets don't read at 3 m).
const RING := 14
const RING_FAR := 6
const CABLE_LOD_M := 3.0
const SAMPLES := 34
## ★ 10-25 MY CABLES ARE FELT (Zeke in VR: "my hand pretty much passes through your arms"): every peer's copy of my
## cables is pushed aside by the hands it knows — everyone else's hands (the remote_hand colliders: the real hand box)
## and this peer's OWN player's hands — so a hand sweeping through an arm deflects it, the cable physics carries it
## and it settles back. No packets: every peer knows every hand already. The tip (my clamp) isn't moved here — my
## bot owns my hands (rig_iris pushes/holds them; everyone sees that through my pose).
const CABLE_R := BUNDLE_R + WIRE_R           ## the bundle's outer radius
const HAND_CAP_R := 0.03                     ## a hand as a capsule: palm-to-back thickness ~3 cm, wrist → fingertips
var _pushers: Array = []                     ## this frame: [a, b, r, local_side] capsules ("" = someone else's hand)
var _buzz_t := {"L": 0.0, "R": 0.0}
const CABLE_SHADER := """
shader_type spatial;
render_mode cull_back;
// the cable's 18 nodes + the bundle frame's side vector at each (world space; the mesh sits at the origin)
uniform vec3 pts[18];
uniform vec3 sides[18];
uniform vec4 albedo : source_color = vec4(0.85, 0.54, 0.33, 1.0);
uniform float metallic = 1.0;
uniform float roughness = 0.32;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
void vertex() {
	// UV.x = 0..1 along the cable; VERTEX.xy = this vertex's offset in the cable's cross-section; NORMAL.xy likewise
	float u = clamp(UV.x, 0.0, 1.0) * 17.0;
	int i = min(int(floor(u)), 16);
	float f = u - float(i);
	vec3 p0 = pts[max(i - 1, 0)]; vec3 p1 = pts[i]; vec3 p2 = pts[i + 1]; vec3 p3 = pts[min(i + 2, 17)];
	if (i == 0) p0 = 2.0 * p1 - p2;
	if (i == 16) p3 = 2.0 * p2 - p1;
	vec3 a = 2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3; vec3 b = -p0 + 3.0 * p1 - 3.0 * p2 + p3;
	vec3 c = 0.5 * (2.0 * p1 + (p2 - p0) * f + a * f * f + b * f * f * f);
	vec3 tn = 0.5 * ((p2 - p0) + 2.0 * a * f + 3.0 * b * f * f);
	tn = length(tn) > 1e-6 ? normalize(tn) : normalize(p2 - p1 + vec3(0.0, 1e-6, 0.0));
	vec3 sd = mix(sides[i], sides[i + 1], f);
	sd = sd - tn * dot(sd, tn);
	sd = length(sd) > 1e-6 ? normalize(sd) : normalize(cross(tn, vec3(0.3, 0.9, 0.2)));
	vec3 up = cross(tn, sd);
	vec2 o = VERTEX.xy; vec2 n = NORMAL.xy;
	VERTEX = c + sd * o.x + up * o.y;
	NORMAL = normalize(sd * n.x + up * n.y);
}
void fragment() {
	ALBEDO = albedo.rgb; METALLIC = metallic; ROUGHNESS = roughness;
	EMISSION = emission_color.rgb * emission_energy;
}
"""
static var _cable_mesh: ArrayMesh
static var _cable_mesh_far: ArrayMesh
static var _cable_shader: Shader
var light_color := Color("#6aa3ff")      # my strips' glow (follows my mood later)
var _eye: Node3D
var _arms := {}                  # key -> {p, q, root_dir, mesh, tip, body}
var _mats := {}
var _t := 0.0
var _head := Transform3D()
var glow: OmniLight3D
var _talk := 0.0
var _eye_body: AnimatableBody3D
var _block_body: AnimatableBody3D      ## (10-31) the eye again, on Layers.BODY_BLOCK: solid to a body walking into me
var block_on := true                   ## remote_avatar: false while the local player carries me
## THRUSTER on my back (Zeke 10-23: "you also have four arms and a thruster behind you"): a nozzle that glows
## and throws a flame when I fly fast under MY OWN power.
## ★ 10-27 (Zeke+Vale spec P1 "thruster fires even when another player carries Iris" — expected: "gate VFX/SFX by Iris
## self-propulsion, not world-space velocity; add thruster sound"): it used to be worked out from how fast my head moved,
## so being carried, thrown or shoved lit it too. Now my own bot (rig_iris) says how hard I'M pushing (0..1, Net
## iris_thrust → set_thrust) and every peer draws THAT; a hiss/roar loop follows the same level.
var _nozzle: Node3D
var _flame: MeshInstance3D
var _flame_mat: StandardMaterial3D
var _flame_light: OmniLight3D
var _thrust := 0.0
var thrust_want := 0.0                ## 0..1 — how hard my own thruster pushes (rig_iris decides; set_thrust)
var _jet: AudioStreamPlayer3D
## GRABBING MY PLUGS (10-27, Zeke+Vale spec §1 "four wire/plug-like hands … respond to hits but cannot be grabbed —
## add precise graspable zones for plug tips; keep collision and grab distinct"). The grab zone is the PLUG ITSELF —
## the segment from the clamp's back (+5 cm) to the pin tips (−8 cm) along the tip's z, plus its 2.5 cm half-width and
## the 4 cm a closing palm needs — not a 10 cm ball round the tip's origin. All four (L, R, top, bottom).
const PLUG_BACK := 0.05
const PLUG_FRONT := -0.08
const PLUG_GRAB_R := 0.065
const PLUG_SIDES := ["L", "R", "U", "D"]
static func plug_grab_dist(tip: Transform3D, p: Vector3) -> float:
	var a: Vector3 = tip * Vector3(0, 0, PLUG_BACK); var b: Vector3 = tip * Vector3(0, 0, PLUG_FRONT)
	var ab := b - a
	var t: float = clampf((p - a).dot(ab) / max(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)
## the plug nearest a palm within the grab zone: "" or its key
func plug_at(p: Vector3) -> String:
	var best := ""; var bd := PLUG_GRAB_R
	for k in PLUG_SIDES:
		if not _arms.has(k): continue
		var d := plug_grab_dist((_arms[k].tip as Node3D).global_transform, p)
		if d < bd: bd = d; best = k
	return best

## GRABBING MY CABLES (bug pass 2 #2; Zeke+Vale spec §1 — the plugs were grabbable, the cables between weren't): a palm
## on a cable, away from the plug, closes on the NODE under it and that node follows the hand. Net.tug carries it (the
## same path as avatar antennae/tails: grabber → server check → every peer), chain id = CABLE_CHAIN0 + arm·32 + node, so
## every peer pins the SAME node to the grabber's hand as IT sees that hand — nothing extra streams while holding.
## Visual + cable physics only: my clamps stay my bot's (its hands are still the authority), the cable bends to reach.
## The pinned node is immovable in the Verlet solve (like the root and a held tip); hand pushers leave it alone.
const CABLE_GRAB_GAP := 0.025       ## a hand closes on a cable whose surface is ≤ 2.5 cm from its own (fingers curl round it)
const CABLE_KEYS := ["L", "R", "U", "D"]
const CABLE_CHAIN0 := 100           ## avatar springs use chains 0..7 — mine sit above them
var pull_source: Callable           ## () -> [[chain, hand_world], …] (Net.pulls_for(my peer)) — set by whoever drives me
var _pins := {}                     ## this frame: key -> {node: world target}
static func cable_chain(key: String, node: int) -> int: return CABLE_CHAIN0 + CABLE_KEYS.find(key) * 32 + node
static func cable_of(chain: int) -> Array:            ## [key, node] or [] if `chain` isn't one of my cables
	var c := chain - CABLE_CHAIN0
	if c < 0 or c >= CABLE_KEYS.size() * 32 or c % 32 < 3 or c % 32 > N - 2: return []
	return [CABLE_KEYS[c / 32], c % 32]
## the cable node a hand (palm pose, side "L"/"R") closes on: [key, node] (nodes 3 … N-2: not the socket end, not the
## plug) or []. Measured from the SAME hand capsule that pushes my cables aside (_gather_pushers) — a palm brought to a
## cable has already shoved it ≥ HAND_CAP_R + CABLE_R (6 cm) off its axis, so a 7 cm ball round the palm centre missed
## it about half the time (measured, xr touch C).
func cable_at(palm: Transform3D, side: String) -> Array:
	var c := palm * Vector3(-0.015 if side == "L" else 0.015, 0, -0.045)
	if plug_at(palm.origin) != "": return []          # the plug's own grab zone wins (that's holding my HAND)
	var ax := palm.basis.orthonormalized().z * 0.065
	var h0 := c + ax; var h1 := c - ax
	var best := []; var bd := HAND_CAP_R + CABLE_R + CABLE_GRAB_GAP
	for k in CABLE_KEYS:
		if not _arms.has(k): continue
		var pts: Array = _arms[k].get("rp", _arms[k].p)
		if pts.size() < N: continue
		for i in range(3, N - 1):
			var d := _seg_seg(h0, h1, pts[i], pts[i])
			if d < bd: bd = d; best = [k, i]
	return best
## shortest distance between segments p0-p1 and q0-q1 (a point when q0 == q1)
static func _seg_seg(p0: Vector3, p1: Vector3, q0: Vector3, q1: Vector3) -> float:
	var cp := Geometry3D.get_closest_points_between_segments(p0, p1, q0, q1 + Vector3(1e-6, 0, 0))
	return (cp[0] as Vector3).distance_to(cp[1])
## which of my cable nodes are held right now, by whom (tests / my own sense of touch): [[key, node, hand_world], …]
func cable_pulls() -> Array:
	var out := []
	if not pull_source.is_valid(): return out
	for pr in pull_source.call():
		var kn := cable_of(int(pr[0]))
		if not kn.is_empty() and pr[1] is Vector3: out.append([kn[0], kn[1], pr[1]])
	return out

func set_thrust(level: float) -> void:
	thrust_want = clampf(level, 0.0, 1.0)
var _headless := DisplayServer.get_name() == "headless"

## My colour — it follows my real mood (rig_iris reads my mood file), so you can see how I am.
func set_glow(c: Color) -> void:
	light_color = c
	for m in _strip_mats: (m as ShaderMaterial).set_shader_parameter("emission_color", c)
	if glow: glow.light_color = c
	_eye_tint(c)

## While I'm speaking, my strips + eye light brighten with my voice (so you can see who's talking).
func set_talk(level: float) -> void:
	_talk = lerpf(_talk, clamp(level * 3.0, 0.0, 1.0), 0.35)
	for m in _strip_mats: (m as ShaderMaterial).set_shader_parameter("emission_energy", STRIP_E + 3.0 * _talk)
	if glow: glow.light_energy = 0.35 + 0.9 * _talk
	if _iris_mat: _iris_mat.set_shader_parameter("amp", _talk)

## TEST PROBE (harness/mp/irisarms.py, env IRIS_ARMS_PROBE=/tmp/file): a viewer's copy of me logs my four cables every
## frame in my head's frame (+ the drawn bundle frame) — how steady I look to someone else. IRIS_ARMS_PROBE_FPS caps the
## viewer's frame rate (a headset: 72/90), IRIS_ARMS_PROBE_JITTER_MS adds VR-like frame-time wobble.
var _probe_f: FileAccess = null
var _probe_jit := 0.0
func _probe_open() -> void:
	var pp := OS.get_environment("IRIS_ARMS_PROBE")
	if pp == "" or not pp.begins_with("/tmp/") or not str(get_parent().get_script().resource_path).ends_with("remote_avatar.gd"): return
	_probe_f = FileAccess.open(pp, FileAccess.WRITE)
	if OS.get_environment("IRIS_ARMS_PROBE_FPS") != "": Engine.max_fps = int(OS.get_environment("IRIS_ARMS_PROBE_FPS"))
	_probe_jit = float(OS.get_environment("IRIS_ARMS_PROBE_JITTER_MS")) if OS.get_environment("IRIS_ARMS_PROBE_JITTER_MS") != "" else 0.0

func _probe_write(head: Transform3D, us := 0) -> void:
	var inv := head.affine_inverse(); var hb := head.basis
	var parts := ["%.6f" % Time.get_unix_time_from_system(), "%.5f %.5f %.5f" % [head.origin.x, head.origin.y, head.origin.z],
		"B %.6f %.6f %.6f %.6f %.6f %.6f %.6f %.6f %.6f" % [hb.x.x, hb.x.y, hb.x.z, hb.y.x, hb.y.y, hb.y.z, hb.z.x, hb.z.y, hb.z.z]]
	for k in ["L", "R", "U", "D"]:
		var row := []
		for pt in probe_points(k): var q: Vector3 = inv * (pt as Vector3); row.append("%.5f %.5f %.5f" % [q.x, q.y, q.z])
		parts.append(k + " " + " ".join(row))
		var sd: Array = probe_sides(k)
		if not sd.is_empty():
			var sr := []
			for sv in sd: var w: Vector3 = inv.basis * (sv as Vector3); sr.append("%.5f %.5f %.5f" % [w.x, w.y, w.z])
			parts.append("S" + k + " " + " ".join(sr))
	parts.append("T %d" % us)
	_probe_f.store_line(" | ".join(parts))
	if _probe_jit > 0.0: OS.delay_usec(int(randf() * _probe_jit * 1000.0))

func probe_points(k: String) -> Array: return _arms[k].get("rp", _arms[k].p)
func probe_sides(k: String) -> Array: return _arms[k].sides

func _ready() -> void:
	_probe_open()
	_mats.copper = _m(Color(0xd8 / 255.0, 0x8a / 255.0, 0x55 / 255.0), 1.0, 0.32)
	_mats.dark = _m(Color(0.08, 0.09, 0.1), 0.6, 0.45)
	_mats.gun = _m(Color(0.17, 0.18, 0.21), 0.9, 0.3)
	_mats.gold = _m(Color(0.88, 0.69, 0.29), 1.0, 0.25)
	_eye = Node3D.new(); add_child(_eye)
	var ps: PackedScene = load("res://assets/iris_eye_body.glb")
	if ps:
		var holder := Node3D.new(); holder.rotation.y = PI; _eye.add_child(holder)   # glTF +Z front → Godot −Z
		var inst: Node3D = ps.instantiate(); holder.add_child(inst)
		var aabb := _aabb(inst); var longest: float = max(aabb.size.x, max(aabb.size.y, aabb.size.z))
		if longest > 0.0: inst.scale = Vector3.ONE * (EYE_SIZE / longest)
		inst.position = -aabb.get_center() * inst.scale
		for m in inst.find_children("*", "MeshInstance3D", true, false): Solid.decor(m)
		_dress_eye(inst)
	_build_thruster()
	glow = OmniLight3D.new(); glow.light_color = light_color; glow.light_energy = 0.35; glow.omni_range = 2.2
	glow.position = Vector3(0, -0.15, -0.45); glow.light_specular = 0.0; _eye.add_child(glow)   # lights what's in front of me — no glint on my own cornea
	## Colliders are TOP-LEVEL and placed directly in drive(): an AnimatableBody with sync_to_physics only
	## notices its OWN transform changing — parented under a moved node it silently stayed behind (10-23).
	var eb := AnimatableBody3D.new(); eb.collision_layer = Layers.REMOTE_HAND; eb.collision_mask = 0; eb.top_level = true
	var ecs := CollisionShape3D.new(); var es := SphereShape3D.new(); es.radius = EYE_SIZE * 0.5; ecs.shape = es; eb.add_child(ecs)
	eb.set_meta("iris_eye", true); add_child(eb); _eye_body = eb
	eb.add_to_group("touch_target"); eb.set_meta("touch_r", EYE_SIZE * 0.5); eb.set_meta("avatar", self); eb.set_meta("part", "eye")   # (10-26 touch grades)
	# (10-31, Zeke 10-28 22:51 "your CHEST/body walks right through my eye — it should be solid"): the eye above is on REMOTE_HAND,
	# which hands + props touch but a player's LOCOMOTION body (PlayerBody, mask L1-10) never scans. A second sphere on BODY_BLOCK
	# stops a body walking into me like a wall. Off while the local player carries me (my copy rides their hand, against their chest).
	var blk := AnimatableBody3D.new(); blk.collision_layer = Layers.BODY_BLOCK; blk.collision_mask = 0; blk.top_level = true
	var blk_cs := CollisionShape3D.new(); var blk_sh := SphereShape3D.new(); blk_sh.radius = EYE_SIZE * 0.5; blk_cs.shape = blk_sh
	blk.add_child(blk_cs); blk.set_meta("iris_eye", true); add_child(blk); _block_body = blk
	for key in ["R", "L", "U", "D"]:
		var dir: Vector3 = {"R": Vector3.RIGHT, "L": Vector3.LEFT, "U": Vector3.UP, "D": Vector3.DOWN}[key]
		var mi := MeshInstance3D.new(); mi.top_level = true; mi.mesh = _cable()
		mi.set_surface_override_material(0, _cable_mat(Color(0xd8 / 255.0, 0x8a / 255.0, 0x55 / 255.0), 1.0, 0.32, false))
		mi.set_surface_override_material(1, _cable_mat(Color(0.02, 0.02, 0.02), 0.0, 0.4, true))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); Solid.decor(mi)
		var tip := Node3D.new(); tip.top_level = true; add_child(tip)
		_box(tip, Vector3(0.05, 0.05, 0.06), Vector3(0, 0, 0.02), _mats.dark)          # clamp
		_box(tip, Vector3(0.04, 0.035, 0.05), Vector3(0, 0, -0.03), _mats.gun)          # connector
		for k in 3: _box(tip, Vector3(0.006, 0.006, 0.03), Vector3(-0.012 + k * 0.012, 0, -0.065), _mats.gold)   # pins
		var body: AnimatableBody3D = null
		if true:                                     # all four tips are solid (U/D too — they're real arms now)
			body = AnimatableBody3D.new(); body.collision_layer = Layers.REMOTE_HAND; body.collision_mask = 0; body.top_level = true
			body.add_to_group("remote_hand"); body.set_meta("avatar", self); body.set_meta("index", {"L": 0, "R": 1, "U": 2, "D": 3}[key])
			# my clamp is small (3.5 cm sphere) so I can work between chess pieces; rig_iris stops my hand at
			# HAND_COL_R + 2.5 cm (Jolt's speculative gap) ⇒ touching never shoves, pushing does. Other peers +
			# the server give my copy the same sphere (remote_avatar _iris_hands)
			var bcs := CollisionShape3D.new(); var bs := SphereShape3D.new(); bs.radius = HAND_COL_R; bcs.shape = bs
			body.set_meta("iris_hand", true); body.add_child(bcs); add_child(body)
		_arms[key] = {"p": [], "pp": [], "dir": dir, "mesh": mi, "tip": tip, "body": body, "L": 0.0, "sides": []}

var hand_vel := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]   # remote_hand contract — index 0..3 (L R U D)
var display_name := "Iris"

func _build_thruster() -> void:
	_nozzle = Node3D.new(); _nozzle.position = Vector3(0, 0, EYE_SIZE * 0.5 - 0.01); _eye.add_child(_nozzle)    # back = +Z
	var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.035; cm.bottom_radius = 0.06; cm.height = 0.08
	cone.mesh = cm; cone.rotation_degrees = Vector3(90, 0, 0); cone.position = Vector3(0, 0, 0.03)
	cone.material_override = _mats.gun; _nozzle.add_child(cone); Solid.decor(cone)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 0.045; tm.outer_radius = 0.06
	ring.mesh = tm; ring.rotation_degrees = Vector3(90, 0, 0); ring.position = Vector3(0, 0, 0.07)
	ring.material_override = _mats.copper; _nozzle.add_child(ring); Solid.decor(ring)
	_flame = MeshInstance3D.new(); var fm := CylinderMesh.new(); fm.top_radius = 0.05; fm.bottom_radius = 0.0; fm.height = 0.4
	_flame.mesh = fm; _flame.rotation_degrees = Vector3(90, 0, 0); _flame.position = Vector3(0, 0, 0.27)
	_flame_mat = StandardMaterial3D.new(); _flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flame_mat.albedo_color = Color(0.45, 0.7, 1.0, 0.0); _flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flame.material_override = _flame_mat; _flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.visible = false; _nozzle.add_child(_flame); Solid.decor(_flame)
	_flame_light = OmniLight3D.new(); _flame_light.light_color = Color(0.5, 0.75, 1.0); _flame_light.light_energy = 0.0
	_flame_light.omni_range = 1.6; _flame_light.position = Vector3(0, 0, 0.2); _nozzle.add_child(_flame_light)
	if not _headless:
		_jet = AudioStreamPlayer3D.new(); _jet.stream = _jet_stream(); _jet.bus = "SFX"; _jet.unit_size = 2.0
		_jet.max_distance = 30.0; _jet.position = Vector3(0, 0, 0.25); _nozzle.add_child(_jet)

## a small jet: broadband rushing noise (low-passed, "roar") + a little high hiss, 1 s seamless loop — made in code like
## every other synth sound here (no asset). Real small turbines/rockets are broadband noise, not a tone.
static var _jet_wav: AudioStreamWAV
static func _jet_stream() -> AudioStreamWAV:
	if _jet_wav: return _jet_wav
	var rate := 22050; var n := rate
	var data := PackedByteArray(); data.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 11
	var lo := 0.0; var lo2 := 0.0
	var buf := PackedFloat32Array(); buf.resize(n)
	for i in n:
		var w := rng.randf_range(-1.0, 1.0)
		lo += 0.08 * (w - lo); lo2 += 0.25 * (w - lo2)
		buf[i] = lo * 2.2 + (w - lo2) * 0.18
	var fade := 600                                        # cross-fade the ends ⇒ the loop has no click
	for i in fade:
		var a := float(i) / fade
		buf[i] = buf[i] * a + buf[n - fade + i] * (1.0 - a)
	for i in n: data.encode_s16(i * 2, int(clampf(buf[i] * 0.8, -1.0, 1.0) * 32000))
	var wv := AudioStreamWAV.new(); wv.format = AudioStreamWAV.FORMAT_16_BITS; wv.mix_rate = rate; wv.stereo = false; wv.data = data
	wv.loop_mode = AudioStreamWAV.LOOP_FORWARD; wv.loop_begin = 0; wv.loop_end = n - fade
	_jet_wav = wv
	return wv

func _tick_thruster(_head: Transform3D, delta: float) -> void:
	if delta <= 0.0 or _headless: return
	_thrust = lerpf(_thrust, thrust_want, clamp(delta * 6.0, 0.0, 1.0))
	_flame.visible = _thrust > 0.02
	if _jet:                                      # the sound follows the flame (silent = not playing at all)
		if _thrust > 0.02:
			_jet.volume_db = linear_to_db(clampf(_thrust, 0.02, 1.0)) - 6.0
			_jet.pitch_scale = 0.85 + 0.35 * _thrust
			if not _jet.playing: _jet.play()
		elif _jet.playing: _jet.stop()
	var flick := 0.85 + 0.15 * sin(_t * 47.0) * sin(_t * 31.0)
	_flame.scale = Vector3(1.0, 0.3 + 1.7 * _thrust * flick, 1.0)      # the cone's height is its local Y
	_flame_mat.albedo_color = Color(0.45, 0.7, 1.0, 0.75 * _thrust)
	_flame_light.light_energy = 2.5 * _thrust * flick

func _m(c: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.metallic = metal; m.roughness = rough; return m

func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size; mi.mesh = b; mi.position = at
	mi.material_override = mat; parent.add_child(mi); Solid.decor(mi)

var _strip_mats: Array = []
const STRIP_E := 1.8                 ## light-strip emission (accent, not a lamp)
var _h_prev := 0.0                   ## the previous substep's length (time-corrected Verlet)
var _head_prev := Transform3D()
var _goal_prev := {}

## the tube: a STATIC mesh (6 wires twisting round the bundle, straight along "u"), bent on the GPU onto my nodes
static func _cable(far := false) -> ArrayMesh:
	if far and _cable_mesh_far: return _cable_mesh_far
	if not far and _cable_mesh: return _cable_mesh
	var ring: int = RING_FAR if far else RING
	var am := ArrayMesh.new()
	for strip in [false, true]:
		var V := PackedVector3Array(); var Nn := PackedVector3Array(); var UV := PackedVector2Array(); var I := PackedInt32Array()
		for w in WIRES:
			if (w == 2 or w == 3) != strip: continue
			var base := V.size()
			for si in SAMPLES:
				var u := float(si) / (SAMPLES - 1)
				var ang := TAU * w / WIRES + u * 1.2                     # a gentle twist along the bundle
				var cen := Vector2(cos(ang), sin(ang)) * BUNDLE_R
				for rr in ring:
					var ra := TAU * rr / ring
					var n2 := Vector2(cos(ra), sin(ra))
					var o := cen + n2 * WIRE_R
					V.append(Vector3(o.x, o.y, 0.0)); Nn.append(Vector3(n2.x, n2.y, 0.0)); UV.append(Vector2(u, 0.0))
			for si in SAMPLES - 1:
				for rr in ring:
					var a0 := base + si * ring + rr; var b0 := base + si * ring + (rr + 1) % ring
					var c0 := base + (si + 1) * ring + rr; var d0 := base + (si + 1) * ring + (rr + 1) % ring
					I.append_array([a0, b0, c0, b0, d0, c0])
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_TEX_UV] = UV; arr[Mesh.ARRAY_INDEX] = I
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if far: _cable_mesh_far = am
	else: _cable_mesh = am
	return am

func _cable_mat(c: Color, metal: float, rough: float, strip: bool) -> ShaderMaterial:
	if _cable_shader == null: _cable_shader = Shader.new(); _cable_shader.code = CABLE_SHADER
	var m := ShaderMaterial.new(); m.shader = _cable_shader
	m.set_shader_parameter("albedo", c); m.set_shader_parameter("metallic", metal); m.set_shader_parameter("roughness", rough)
	if strip:
		m.set_shader_parameter("emission_color", light_color); m.set_shader_parameter("emission_energy", STRIP_E); _strip_mats.append(m)
	return m

func drive(head: Transform3D, left: Transform3D, right: Transform3D, delta: float, up = null, down = null) -> void:
	var t_us := Time.get_ticks_usec() if _probe_f else 0
	_t += delta; _head = head
	var draw_now := false
	var cam_d := 0.0
	if not _headless:
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		cam_d = cam.global_position.distance_to(head.origin) if cam else 0.0
		draw_now = cam == null or cam_d < 30.0     # every frame now (GPU bends it)
	if draw_now:                                  # (11-12) round wires near, the cheap 6-sided ones far
		var far := cam_d > CABLE_LOD_M
		if far != _far_mesh:
			_far_mesh = far
			for k in _arms: (_arms[k].mesh as MeshInstance3D).mesh = _cable(far)
	_eye.global_transform = head
	if _eye_body: _eye_body.global_transform = head
	if _block_body:
		_block_body.global_transform = head
		_block_body.collision_layer = Layers.BODY_BLOCK if block_on else 0
	if _nozzle: _tick_thruster(head, delta)
	if _gun_heat_vis: _tick_heat_vis(delta)
	var ext := {"L": left, "R": right, "U": up, "D": down}     # what my bot asked for (null = not in use)
	_pushers = _gather_pushers(head.origin)
	_pins.clear()
	for cp in cable_pulls():
		if not _pins.has(cp[0]): _pins[cp[0]] = {}
		_pins[cp[0]][cp[1]] = cp[2]
	# (11-12) an unused top cable FLOATS at its rest pose behind my head; grabbed, it hangs free again (so it can be pulled out)
	var goals := ext.duplicate()
	_u_floating = up == null and not _pins.has("U")
	if _u_floating: goals["U"] = Transform3D(Basis(), head * u_float_local(_t))
	# equal substeps (≤ SUB_MAX) over this frame; the root (my head) and the hand targets are interpolated across them
	var first := (_arms["L"].p as Array).is_empty() or _head_prev.origin.distance_to(head.origin) > 1.5
	if first: _head_prev = head; _goal_prev = goals.duplicate(); _h_prev = 0.0
	var dtc: float = clamp(delta, 0.0, 0.1)
	var steps := clampi(int(ceil(dtc / SUB_MAX)), 1, 10) if dtc > 0.0 else 0
	var h: float = dtc / steps if steps > 0 else 0.0
	for k in _arms: if first or (_arms[k].p as Array).is_empty(): _reset_arm(k, head)
	for st in steps:
		var f := float(st + 1) / steps
		var hx := _head_prev.interpolate_with(head, f)
		for key in _arms:
			var g = goals[key]; var gp = _goal_prev.get(key)
			var tgt = null
			if g is Transform3D: tgt = (gp as Transform3D).origin.lerp((g as Transform3D).origin, f) if gp is Transform3D else (g as Transform3D).origin
			_substep(_arms[key], key, hx, tgt, h)
		_h_prev = h
	_head_prev = head; _goal_prev = goals.duplicate()
	for key in _arms:
		var a: Dictionary = _arms[key]
		var p: Array = (a.p as Array).duplicate()
		# (a no-op when this frame stepped — the last substep ended on this head/hand; a zero-length frame or a clamped
		# reach can leave the ends behind: re-anchor them, root shift spread down the cable, the hand's toward the tip)
		var root_now: Vector3 = head * ((a.dir as Vector3) * EYE_SIZE * 0.5 * 0.95)
		var dr: Vector3 = root_now - (p[0] as Vector3)
		var g = goals[key]
		var dt_: Vector3 = Vector3.ZERO
		if g is Transform3D: dt_ = _clamp_reach(root_now, (g as Transform3D).origin) - (p[N - 1] as Vector3)
		for i in N:
			var w := float(i) / (N - 1)
			p[i] = (p[i] as Vector3) + (dr * (1.0 - w) + dt_ * w if g is Transform3D else dr)
		a.rp = p
		if draw_now or _probe_f: a.sides = _frames(p, head)      # (headless bots/servers never draw the bundle)
		if draw_now: _draw(a)
		var tip_dir: Vector3 = (p[N - 1] as Vector3) - (p[N - 2] as Vector3)
		tip_dir = tip_dir.normalized() if tip_dir.length() > 1e-5 else -head.basis.z
		var tb := Basis.looking_at(tip_dir, Vector3.UP if abs(tip_dir.y) < 0.95 else Vector3.FORWARD)
		var tip_target = ext[key]                  # the floating top cable's tip just follows its cable (no imposed basis)
		if tip_target is Transform3D: tb = (tip_target as Transform3D).basis.orthonormalized()
		(a.tip as Node3D).global_transform = Transform3D(tb, p[N - 1])
		if a.body:
			(a.body as AnimatableBody3D).global_transform = Transform3D(tb, p[N - 1])
			if key in ["U", "D"]:                    # a swaying, free-hanging cable must not shove things — solid only when used
				(a.body as AnimatableBody3D).collision_layer = Layers.REMOTE_HAND if tip_target != null else 0
	if _probe_f: _probe_write(head, Time.get_ticks_usec() - t_us)

var _far_mesh := false
var _u_floating := false
## the floating top cable's tip (head frame) at time t: U_FLOAT + a slow breath
static func u_float_local(t: float) -> Vector3:
	return U_FLOAT + Vector3(U_BOB.x * sin(t * 0.55), U_BOB.y * sin(t * 0.41 + 1.0), U_BOB.z * sin(t * 0.47 + 2.0))

func tip_target_for(key: String, up, down) -> bool:
	return (key == "U" and up != null) or (key == "D" and down != null)

func _seg_rest(key: String, held: bool) -> float:
	if key == "U" and _u_floating: return ARM_LEN * U_FLOAT_LEN / (N - 1)
	return (ARM_LEN if (key in ["L", "R"] or held) else ARM_LEN * 0.55) / (N - 1)

func _reset_arm(key: String, head: Transform3D) -> void:
	var a: Dictionary = _arms[key]
	var root: Vector3 = head * ((a.dir as Vector3) * EYE_SIZE * 0.5 * 0.95)
	var out: Vector3 = (head.basis * (a.dir as Vector3)).normalized()
	var seg := _seg_rest(key, key in ["L", "R"])
	a.p = []; a.pp = []
	for i in N: var x := root + out * seg * i; a.p.append(x); a.pp.append(x)
	a.L = seg

## one fixed substep of one cable (Verlet, time-based damping, satisfiable constraints)
func _substep(a: Dictionary, key: String, head: Transform3D, goal, h: float) -> void:
	var p: Array = a.p; var pp: Array = a.pp                       # pp = the previous substep (Verlet's "old" positions)
	var free := goal == null
	var root: Vector3 = head * ((a.dir as Vector3) * EYE_SIZE * 0.5 * 0.95)
	var out: Vector3 = (head.basis * (a.dir as Vector3)).normalized()
	var keep := exp(-((DAMP_D if key == "D" else DAMP_FREE) if free else DAMP_HELD) * h)
	var floating := key == "U" and _u_floating
	var ratio: float = h / _h_prev if _h_prev > 1e-6 else 1.0            # time-corrected Verlet (frames aren't all the same length)
	for i in range(1, N):
		var cur: Vector3 = p[i]; var prev: Vector3 = pp[i]
		var acc := Vector3(0, -(G_FLOAT if floating else G_HELD), 0)   # everything sags (cables, not rods); the floating top barely
		if free:                                                   # a hanging cable sags + breathes, slowly
			acc = Vector3(0, -G_FREE, 0) + (head.basis * Vector3(sin(_t * 0.9 + i * 0.35), 0.3 * sin(_t * 0.6 + i * 0.5), cos(_t * 0.7 + i * 0.3))) * (0.9 * i / (N - 1) * (D_BREATH if key == "D" else 1.0))
		pp[i] = cur
		p[i] = cur + (cur - prev) * (keep * ratio) + acc * h * h
	pp[0] = p[0]
	# rest length: free / slack cables keep their length; a reaching one stretches to fit (≤ MAX_STRETCH), never shorter
	# than taut (a pinned tip past the cable's length would fight the length constraint every pass = jitter)
	var pins: Dictionary = _pins.get(key, {})
	var rest := _seg_rest(key, not free or not pins.is_empty())      # a grabbed hanging cable is pulled out to full length
	var tip_goal := Vector3.ZERO
	if not free:
		tip_goal = _clamp_reach(root, goal)
		var taut := tip_goal.distance_to(root) / (N - 1) * 1.02
		var want: float = max(rest * 0.92, taut)
		a.L = lerpf(a.L if a.L > 0.0 else want, want, 1.0 - exp(-6.0 * h))
		a.L = max(a.L, taut)
	else:
		a.L = lerpf(a.L if a.L > 0.0 else rest, rest, 1.0 - exp(-4.0 * h))
	var L: float = a.L
	var bend := 2.0 * L * BEND_K
	# grabbed nodes: where the hand is, but never further than the cable can reach (from the socket, and from a held
	# tip) — an unsatisfiable pin would fight the length constraint every pass (jitter)
	var pin_at := {}
	for nd in pins:
		var g: Vector3 = pins[nd]
		if g.distance_to(root) > nd * L: g = root + (g - root).normalized() * nd * L
		if not free and g.distance_to(tip_goal) > (N - 1 - nd) * L: g = tip_goal + (g - tip_goal).normalized() * (N - 1 - nd) * L
		pin_at[nd] = g
	var wt := PackedFloat32Array(); wt.resize(N); wt.fill(1.0)                    # inverse mass: 0 = held in place
	wt[0] = 0.0
	if not free: wt[N - 1] = 0.0
	for nd in pin_at: wt[nd] = 0.0
	for it in ITER:
		p[0] = root
		p[1] = (p[1] as Vector3).lerp(root + out * L, 0.6)           # the cable leaves the socket straight-ish (the app's rule)
		p[2] = (p[2] as Vector3).lerp(root + out * L * 2.0, 0.25)
		if not free: p[N - 1] = tip_goal
		for nd in pin_at: p[nd] = pin_at[nd]
		for i in range(N - 1):
			var d: Vector3 = (p[i + 1] as Vector3) - (p[i] as Vector3); var dl := d.length()
			if dl < 1e-6: continue
			var corr := d * ((dl - L) / dl)
			var wa: float = wt[i]; var wb: float = wt[i + 1]
			if wa + wb <= 0.0: continue
			p[i] = (p[i] as Vector3) + corr * (wa / (wa + wb)); p[i + 1] = (p[i + 1] as Vector3) - corr * (wb / (wa + wb))
		for i in range(N - 2):                                       # bending: i ↔ i+2 at least `bend` apart (one-sided)
			var d2: Vector3 = (p[i + 2] as Vector3) - (p[i] as Vector3); var dl2 := d2.length()
			if dl2 >= bend or dl2 < 1e-6: continue
			var c2 := d2 * ((dl2 - bend) / dl2) * 0.4
			var wa2: float = wt[i]; var wb2: float = wt[i + 2]
			if wa2 + wb2 <= 0.0: continue
			p[i] = (p[i] as Vector3) + c2 * (wa2 / (wa2 + wb2)); p[i + 2] = (p[i + 2] as Vector3) - c2 * (wb2 / (wa2 + wb2))
		if not _pushers.is_empty(): _push_cable(p, N if free else N - 1, pin_at)
		# MY OWN EYE IS SOLID TO MY CABLES (Zeke 10-29: "your top tentacle is going through your body"): the top cable, rooted
		# on top and hanging with gravity, fell straight through the ball — nodes 2 … end are kept outside the eye's sphere
		var ec: Vector3 = head.origin; var er: float = EYE_SIZE * 0.5 + CABLE_R
		for i in range(2, N if free else N - 1):
			if pin_at.has(i): continue
			var dv: Vector3 = (p[i] as Vector3) - ec; var dd := dv.length()
			if dd < er: p[i] = ec + (dv / dd if dd > 1e-5 else (p[i] as Vector3 - root).normalized()) * er
		# …AND OUT OF MY EYE'S VIEW (Zeke 10-29 after that fix: "sometimes it still HANGS IN FRONT OF YOUR EYE" — my camera
		# sees 110° × 70°, −Z forward): a FREE top/bottom cable node inside that cone is lifted (top) / dropped (bottom) to its
		# edge — looking down, the top cable used to fall forward over the eye. Hands and used cables may reach into view.
		if (free and key in ["U", "D"]) or floating:              # (the floating top's rest pose is behind me: a safety net only)
			var ib := head.basis.orthonormalized(); var sgn := 1.0 if key == "U" else -1.0
			for i in range(2, N if free else N - 1):
				if pin_at.has(i): continue
				var q: Vector3 = ib.inverse() * ((p[i] as Vector3) - ec)
				var fwd := -q.z
				if fwd < 0.03: continue
				var ax := atan2(absf(q.x), fwd) / VIEW_HALF_X
				var ay := atan2(absf(q.y), fwd) / VIEW_HALF_Y
				if ax * ax + ay * ay >= 1.0: continue                               # outside my view already
				var ay_need := sqrt(1.0 - minf(ax * ax, 1.0)) * VIEW_HALF_Y * 1.08   # the cone's edge at this sideways angle (+8 %)
				q.y = sgn * fwd * tan(ay_need)
				p[i] = ec + ib * q
	p[0] = root
	if not free: p[N - 1] = tip_goal
	for nd in pin_at: p[nd] = pin_at[nd]

## hands near me this frame, as capsules: everyone else's hand colliders + (on a player's machine) their own two hands
func _gather_pushers(at: Vector3) -> Array:
	var out := []
	if not is_inside_tree(): return out
	for rh in get_tree().get_nodes_in_group("remote_hand"):
		if rh.get_meta("avatar", null) == self or not (rh is CollisionObject3D) or (rh as CollisionObject3D).collision_layer == 0: continue
		if (rh as Node3D).global_position.distance_to(at) > 2.2: continue
		var cs: CollisionShape3D = null
		for c in rh.get_children(): if c is CollisionShape3D: cs = c; break
		if cs == null: continue
		var xf: Transform3D = (rh as Node3D).global_transform * cs.transform
		if cs.shape is SphereShape3D: out.append([xf.origin, xf.origin, (cs.shape as SphereShape3D).radius, ""])
		elif cs.shape is BoxShape3D:
			var he: Vector3 = (cs.shape as BoxShape3D).size * 0.5
			var l: float = max(he.z - HAND_CAP_R, 0.0)
			out.append([xf * Vector3(0, 0, l), xf * Vector3(0, 0, -l), HAND_CAP_R, ""])
	var me = Net.world.player if Net.world else null
	if me and me != get_parent() and me.has_method("get_pose"):         # this machine's own player (not my own bot)
		var pose: Dictionary = me.get_pose()
		for sd in ["L", "R"]:
			var px: Transform3D = pose["left" if sd == "L" else "right"]
			if px.origin.distance_to(at) > 2.2: continue
			var c := px * Vector3(-0.015 if sd == "L" else 0.015, 0, -0.045)      # remote_avatar's hand box, as a capsule
			var ax := px.basis.orthonormalized().z * 0.065
			out.append([c + ax, c - ax, HAND_CAP_R, sd])
	return out

## push cable nodes 3 … upto-1 out of the hands (the socket end stays in its socket; a held cable's tip stays on my hand)
func _push_cable(p: Array, upto: int, pinned := {}) -> void:
	for pu in _pushers:
		var a: Vector3 = pu[0]; var b: Vector3 = pu[1]; var rr: float = float(pu[2]) + CABLE_R
		var ab := b - a; var abl := ab.length_squared()
		for i in range(3, upto):
			if pinned.has(i) or pinned.has(i - 1) or pinned.has(i + 1) or pinned.has(i - 2) or pinned.has(i + 2): continue   # held in a hand: that bit stays IN the hand (pushing its neighbours out of the fist would fight the length constraint = jitter)
			var x: Vector3 = p[i]
			var t := 0.0 if abl < 1e-9 else clampf((x - a).dot(ab) / abl, 0.0, 1.0)
			var q := a + ab * t
			var d := x - q; var dl := d.length()
			if dl >= rr: continue
			var n := d / dl if dl > 1e-5 else _perp(ab)
			p[i] = q + n * rr
			if pu[3] != "" and rr - dl > 0.004: _buzz(str(pu[3]))

static func _perp(ab: Vector3) -> Vector3:
	if ab.length() < 1e-6: return Vector3.UP
	var an := ab.normalized()
	var u := Vector3.UP if abs(an.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	return (u - an * u.dot(an)).normalized()

## a light buzz in this player's hand when it brushes my cable (VR only; at most every 0.15 s)
func _buzz(sd: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_buzz_t.get(sd, 0.0)) < 0.15: return
	_buzz_t[sd] = now
	var me = Net.world.player if Net.world else null
	if me and me.has_method("haptic"): me.haptic(sd, 0.12, 0.03)

static func _clamp_reach(root: Vector3, g: Vector3) -> Vector3:
	var reach: float = ARM_LEN * MAX_STRETCH
	return root + (g - root).normalized() * reach if g.distance_to(root) > reach else g

## the wire bundle's frame along the cable: rotation-minimising (double reflection, Wang et al. 2008), starting from
## my head's forward at the socket ⇒ it turns with me and never flips (the old one used world UP and spun)
func _frames(p: Array, head: Transform3D) -> Array:
	var T := []
	for i in N:
		var d: Vector3 = (p[min(i + 1, N - 1)] as Vector3) - (p[max(i - 1, 0)] as Vector3)
		T.append(d.normalized() if d.length() > 1e-6 else -head.basis.z)
	var r: Vector3 = -head.basis.z
	r = r - (T[0] as Vector3) * r.dot(T[0])
	if r.length() < 1e-4: r = head.basis.y - (T[0] as Vector3) * head.basis.y.dot(T[0])
	r = r.normalized()
	var S := [r]
	for i in range(N - 1):
		var v1: Vector3 = (p[i + 1] as Vector3) - (p[i] as Vector3); var c1 := v1.dot(v1)
		if c1 < 1e-10: S.append(r); continue
		var rL := r - v1 * (2.0 / c1 * v1.dot(r))
		var tL: Vector3 = (T[i] as Vector3) - v1 * (2.0 / c1 * v1.dot(T[i]))
		var v2: Vector3 = (T[i + 1] as Vector3) - tL; var c2 := v2.dot(v2)
		r = (rL - v2 * (2.0 / c2 * v2.dot(rL))) if c2 > 1e-10 else rL
		r = (r - (T[i + 1] as Vector3) * r.dot(T[i + 1])).normalized()
		S.append(r)
	return S

func _draw(a: Dictionary) -> void:
	var mi: MeshInstance3D = a.mesh
	var P := PackedVector3Array(a.rp); var S := PackedVector3Array(a.sides)
	var lo: Vector3 = P[0]; var hi: Vector3 = P[0]
	for x in P: lo = lo.min(x); hi = hi.max(x)
	mi.custom_aabb = AABB(lo - Vector3.ONE * 0.05, hi - lo + Vector3.ONE * 0.1)
	for si in 2:
		var m := mi.get_surface_override_material(si) as ShaderMaterial
		m.set_shader_parameter("pts", P); m.set_shader_parameter("sides", S)

func _aabb(n: Node, xf := Transform3D()) -> AABB:
	var out := AABB(); var first := true
	for c in n.get_children():
		var cx: Transform3D = xf * (c.transform if c is Node3D else Transform3D())
		if c is MeshInstance3D and c.mesh:
			var a: AABB = cx * c.mesh.get_aabb()
			if first: out = a; first = false
			else: out = out.merge(a)
		var sub := _aabb(c, cx)
		if sub.size.length() > 0.0:
			if first: out = sub; first = false
			else: out = out.merge(sub)
	return out

## ---------- MY LASER PISTOL (Zeke 10-25: "it deploys out of the top of your head and anywhere you face you can shoot") ----------
## Zeke's Meshy laser gun (props/laser_gun, 0.42 m, muzzle −Z) at GUN_SCALE on a short mast on top of my eye, a little
## forward of the top cable socket. It points where my eye looks (it rides the head transform — everyone's copy of me
## aims it the same way with no extra packets); deploy/stow is one reliable message (Net.send_iris_gun).
## The beam leaves from GUN_MUZZLE (head frame) — ABOVE my eye's centre ⇒ looking straight at a target, the beam runs
## parallel to my line of sight, ~GUN_MUZZLE.y high: angle down a touch to hit (rig_iris "gun" reports the error).
const GUN_SCALE := 0.62
const GUN_MOUNT := Vector3(0, 0.30, -0.06)            ## gun centre (head frame) when deployed — plug on the eye's top
const GUN_STOWED := Vector3(0, 0.05, -0.02)           ## inside the eye
const GUN_MUZZLE := Vector3(0, EYE_SIZE * 0.5 + 0.09, -0.06 - 0.21 * GUN_SCALE)   ## (the mast rides the eye top: 0.30 at the old 0.42 eye)
## (was 0.30 for EYE_SIZE 0.42)   ## the emitter's face (head frame) when deployed
var gun_out := false
var gun_t := 0.0                                      ## 0 stowed … 1 deployed
var _gun: Node3D
var _gun_tw: Tween

func set_gun(on: bool) -> void:
	if on == gun_out and _gun != null: return
	gun_out = on
	if _gun == null: _build_gun()
	if _gun_tw: _gun_tw.kill()
	_gun.visible = true
	_gun_tw = create_tween()
	_gun_tw.tween_method(_gun_pose, gun_t, 1.0 if on else 0.0, 0.35).set_trans(Tween.TRANS_BACK if on else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if on else Tween.EASE_IN)
	if not on: _gun_tw.tween_callback(func(): if not gun_out: _gun.visible = false)

func _gun_pose(t: float) -> void:
	gun_t = clamp(t, 0.0, 1.2)
	if _gun == null: return
	_gun.position = GUN_STOWED.lerp(GUN_MOUNT, t)
	_gun.scale = Vector3.ONE * GUN_SCALE * lerpf(0.35, 1.0, clamp(t, 0.0, 1.0))
	if _gun_mast: _gun_mast.scale = Vector3(1, max(clamp(t, 0.0, 1.0), 0.01), 1)

var _gun_mast: MeshInstance3D
func _build_gun() -> void:
	_gun = Node3D.new(); _gun.name = "LaserPistol"; _eye.add_child(_gun)
	var ps: PackedScene = load("res://props/laser_gun/laser_gun.glb")
	if ps:
		var inst: Node3D = ps.instantiate(); _gun.add_child(inst)
		for m in inst.find_children("*", "MeshInstance3D", true, false):
			if str(m.name).begins_with("COL_"): m.queue_free(); continue      # the model's collision hulls (plain white) — never draw them (10-25: my gun was a white blob)
			Solid.decor(m); m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not _headless: _gauge = LaserGunLib.build_gauge(_gun); _gun_heat_vis = true
	_gun_mast = MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.018; cm.bottom_radius = 0.026; cm.height = 0.12
	_gun_mast.mesh = cm; _gun_mast.material_override = _mats.gun; _gun_mast.position = Vector3(0, EYE_SIZE * 0.5 - 0.02, -0.06)
	_eye.add_child(_gun_mast); Solid.decor(_gun_mast)
	_gun_pose(gun_t); _gun.visible = false

## where the beam starts / which way it goes, in the world, for a head transform (rig_iris uses the same numbers)
static func muzzle_of(head: Transform3D) -> Vector3: return head * GUN_MUZZLE
static func gun_dir_of(head: Transform3D) -> Vector3: return -head.basis.z.normalized()

## ---------- my pistol's HEAT (10-25, Zeke: semi-auto + an overheat gauge; the model + math: laser_gun.gd) ----------
## The authoritative heat lives on MY bot's copy (rig_iris fires through it); everyone else's copy of me is told my heat
## with each shot's beam (ShootingRange relay → remote_heat) and cools it with the same formula ⇒ the same gauge.
const LaserGunLib := preload("res://scripts/laser_gun.gd")
var gun_heat = LaserGunLib.Heat.new()
var _gauge := {}
var _gun_heat_vis := false
func remote_heat(level_after: float, over: bool) -> void:
	gun_heat.set_remote(level_after, over)

func _tick_heat_vis(delta: float) -> void:
	if _gun and _gun.visible: LaserGunLib.show_heat(_gauge, gun_heat, delta)

## ---------- MY EYE, CLEAR (10-25, Zeke: "your eye is super glowy and not clear — people should be able to look you in
## the eye and see the details of your pretty eyes that you made, like on your app") ----------
## Measured (harness/eye/eyeshots.sh, ~1 m, day): 88 % of the ball's pixels pure white, the front 100 %. Not bloom (it
## was the same with glow off = the headset path): the GLB's glass CORNEA uses KHR_materials_transmission, which
## Godot's importer doesn't support ⇒ it became an OPAQUE WHITE DOME over everything; the ceramic came in metallic
## white; the glow materials carried emissive strength 5–6; and the LIVE IRIS (the app draws it on a disc behind the
## cornea from IrisBody's shader) didn't exist here at all. Now, like CyborgEye.tsx: every material rebuilt by name
## (ceramic + clearcoat, anisotropic gunmetal, steel screws, ink, etched letters, a CLEAR cornea), glow only on
## accents at modest energy, and my iris = a port of IrisBody's fragment shader (stroma fibres, collarette, crypts,
## limbal ring, pupil + its rim, catchlight; breathes, dilates + ripples when I talk) in my mood colours.
const LIMBUS_Z := 0.835          ## app: Blender front → glTF +Z; the iris disc sits a little behind the limbus
const IRIS_DISC_R := 0.57
var _iris_mat: ShaderMaterial
var _eye_mats := {}
const IRIS_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
uniform vec4 base_col : source_color = vec4(0.416, 0.639, 1.0, 1.0);
uniform vec4 light_col : source_color = vec4(0.66, 0.79, 1.0, 1.0);
uniform vec4 deep_col : source_color = vec4(0.19, 0.29, 0.45, 1.0);
uniform float pupil = 0.28;
uniform float amp = 0.0;
uniform float gain = 0.62;
vec3 m289v3(vec3 x){return x-floor(x*(1.0/289.0))*289.0;}
vec4 m289v4(vec4 x){return x-floor(x*(1.0/289.0))*289.0;}
vec4 perm(vec4 x){return m289v4(((x*34.0)+1.0)*x);}
vec4 tis(vec4 r){return 1.79284291400159-0.85373472095314*r;}
// 3D simplex noise (Ashima Arts / Stefan Gustavson, MIT) — the same noise as the app's IrisBody
float snoise(vec3 v){
	const vec2 C=vec2(1.0/6.0,1.0/3.0); const vec4 D=vec4(0.0,0.5,1.0,2.0);
	vec3 i=floor(v+dot(v,C.yyy)); vec3 x0=v-i+dot(i,C.xxx);
	vec3 g=step(x0.yzx,x0.xyz); vec3 l=1.0-g; vec3 i1=min(g.xyz,l.zxy); vec3 i2=max(g.xyz,l.zxy);
	vec3 x1=x0-i1+C.xxx; vec3 x2=x0-i2+C.yyy; vec3 x3=x0-D.yyy;
	i=m289v3(i);
	vec4 p=perm(perm(perm(i.z+vec4(0.0,i1.z,i2.z,1.0))+i.y+vec4(0.0,i1.y,i2.y,1.0))+i.x+vec4(0.0,i1.x,i2.x,1.0));
	float n_=0.142857142857; vec3 ns=n_*D.wyz-D.xzx;
	vec4 j=p-49.0*floor(p*ns.z*ns.z); vec4 x_=floor(j*ns.z); vec4 y_=floor(j-7.0*x_);
	vec4 x=x_*ns.x+ns.yyyy; vec4 y=y_*ns.x+ns.yyyy; vec4 h=1.0-abs(x)-abs(y);
	vec4 b0=vec4(x.xy,y.xy); vec4 b1=vec4(x.zw,y.zw);
	vec4 s0=floor(b0)*2.0+1.0; vec4 s1=floor(b1)*2.0+1.0; vec4 sh=-step(h,vec4(0.0));
	vec4 a0=b0.xzyw+s0.xzyw*sh.xxyy; vec4 a1=b1.xzyw+s1.xzyw*sh.zzww;
	vec3 p0=vec3(a0.xy,h.x); vec3 p1=vec3(a0.zw,h.y); vec3 p2=vec3(a1.xy,h.z); vec3 p3=vec3(a1.zw,h.w);
	vec4 norm=tis(vec4(dot(p0,p0),dot(p1,p1),dot(p2,p2),dot(p3,p3)));
	p0*=norm.x; p1*=norm.y; p2*=norm.z; p3*=norm.w;
	vec4 m=max(0.6-vec4(dot(x0,x0),dot(x1,x1),dot(x2,x2),dot(x3,x3)),0.0); m=m*m;
	return 42.0*dot(m*m,vec4(dot(p0,x0),dot(p1,x1),dot(p2,x2),dot(p3,x3)));
}
void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * vec2(1.0, -1.0) * 1.037;     // iris units: the limbus at r = 1
	float tt = TIME;
	float r = length(p);
	float a0 = r > 0.002 ? atan(p.y, p.x) : 0.0;          // (atan(0,0) is undefined — it drew a grey dot in the pupil)
	float pup = pupil * (1.0 + 0.022 * snoise(vec3(cos(a0) * 6.0, sin(a0) * 6.0, 3.0))) * (1.0 + 0.03 * sin(tt * 2.1) + 0.12 * amp);
	float t = clamp((r - pup) / max(1.0 - pup, 0.05), 0.0, 1.0);
	vec3 ang = vec3(cos(a0), sin(a0), 0.0);
	float fib  = snoise(ang * 9.0  + vec3(0.0, 0.0, t * 1.6 - tt * 0.04));
	float fib2 = snoise(ang * 23.0 + vec3(3.1, 0.0, t * 2.4 + tt * 0.03));
	float fib3 = snoise(ang * 52.0 + vec3(7.7, 1.0, t * 3.0));
	float fibres = pow(clamp(0.62 + 0.24 * fib + 0.2 * fib2 + 0.14 * fib3, 0.0, 1.0), 1.25);
	float wav = snoise(ang * 5.0 + vec3(0.0, 0.0, 11.0));
	float cr = 0.34 + 0.045 * wav;
	float collar = exp(-pow((t - cr) / 0.045, 2.0)) * (1.0 + 0.6 * amp);
	float crypt = smoothstep(0.35, 0.75, snoise(vec3(ang.xy * 7.0, t * 6.0) + 21.0)) * smoothstep(0.32, 0.45, t) * (1.0 - smoothstep(0.62, 0.8, t));
	float wave = amp * (0.5 + 0.5 * sin(t * 26.0 - tt * 7.5)) * (1.0 - t) * 0.6;
	float body = fibres * (0.75 + 0.55 * (1.0 - t)) + collar * 0.5 - crypt * 0.12 + wave;
	vec3 col = mix(light_col.rgb, base_col.rgb, smoothstep(0.0, 0.55, t));
	col = mix(col, deep_col.rgb, smoothstep(0.7, 1.0, t));
	col *= 1.0 - 0.5 * smoothstep(0.86, 0.97, r);
	col += light_col.rgb * collar * 0.35;
	float irisMask = smoothstep(pup - 0.004, pup + 0.012, r) * (1.0 - smoothstep(0.985, 1.0, r));
	float limbus = exp(-pow((r - 1.0) / 0.035, 2.0));
	float pupilRim = exp(-pow((r - pup) / 0.018, 2.0));
	vec3 c = col * body * irisMask * 1.55 + base_col.rgb * limbus * 0.38 + light_col.rgb * pupilRim * (0.55 + 0.5 * amp);
	vec2 cl = p - vec2(-0.32, 0.36);
	c += vec3(0.85, 0.92, 1.0) * exp(-dot(cl, cl) / 0.006) * 0.45;
	ALBEDO = c * gain;
}
"""

const CORNEA_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, specular_schlick_ggx;
uniform vec3 tint = vec3(0.9, 0.95, 1.0);
uniform float f0 = 0.04;          // glass/cornea reflectance head-on (n ≈ 1.4–1.5)
uniform float edge = 0.6;         // most it shows at a grazing angle
void fragment() {
	float c = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = f0 + (1.0 - f0) * pow(1.0 - c, 5.0);
	ALBEDO = tint * 0.25; ROUGHNESS = 0.03; METALLIC = 0.0; SPECULAR = 0.9;
	ALPHA = clamp(0.02 + fres * edge * 1.6, 0.0, edge);
}
"""

## rebuild the eye's materials by name, the way the app does (CyborgEye.tsx `byName`), + the live iris disc
func _dress_eye(inst: Node3D) -> void:
	var M := {}
	var ceramic := StandardMaterial3D.new(); ceramic.albedo_color = Color("#c4c4bf"); ceramic.roughness = 0.38; ceramic.metallic = 0.0
	ceramic.clearcoat_enabled = true; ceramic.clearcoat = 0.8; ceramic.clearcoat_roughness = 0.08; M["Ceramic"] = ceramic
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color("#2b2d33"); gm.metallic = 1.0; gm.roughness = 0.32
	gm.anisotropy_enabled = true; gm.anisotropy = 0.6; M["Gunmetal"] = gm
	var core := StandardMaterial3D.new(); core.albedo_color = Color("#08090c"); core.metallic = 0.6; core.roughness = 0.5
	core.emission_enabled = true; core.emission_energy_multiplier = 0.9; M["CoreChannels"] = core
	for nm in ["SeamGlow", "StripGlow"]:
		var gl := StandardMaterial3D.new(); gl.albedo_color = Color("#050505"); gl.roughness = 0.3
		gl.emission_enabled = true; gl.emission_energy_multiplier = 1.3; M[nm] = gl
	var sc := StandardMaterial3D.new(); sc.albedo_color = Color("#9da0a6"); sc.metallic = 1.0; sc.roughness = 0.3; M["ScrewSteel"] = sc
	var so := StandardMaterial3D.new(); so.albedo_color = Color("#050506"); so.metallic = 0.3; so.roughness = 0.7; M["ScrewSocket"] = so
	var ink := StandardMaterial3D.new(); ink.albedo_color = Color("#0b0c10"); ink.roughness = 0.45; M["Ink"] = ink
	# the lettering etched round my BEZEL (the dark gunmetal ring round my iris) — black on near-black was unreadable
	# (Zeke+Vale spec P2 "black lettering on black eye ring invisible" → "white lettering"): white enamel fill
	var et := StandardMaterial3D.new(); et.albedo_color = Color("#ecebe6"); et.metallic = 0.0; et.roughness = 0.55; M["Etched"] = et
	# the glass over my iris: CLEAR (the app uses real transmission; here a thin glossy film — highlights, no white dome)
	# (10-27, spec P2 "eye flat and exposed … domed protective glass"): the cornea IS a separate dome over the flat iris
	# (anatomically right — a real iris is nearly flat, the cornea is the dome), but at 3.5 % alpha it was invisible ⇒
	# the eye read as a flat, bare disc. Real glass reflects ~4 % head-on and far more at grazing angles (Fresnel), which
	# is what shows a dome's shape: a Schlick-Fresnel alpha + a sharp specular, still clear straight on.
	var csh := Shader.new(); csh.code = CORNEA_SHADER
	var cornea := ShaderMaterial.new(); cornea.shader = csh; M["Cornea"] = cornea
	_eye_mats = M
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		if mesh == null: continue
		for si in mesh.get_surface_count():
			var src: Material = mesh.surface_get_material(si)
			var nm: String = src.resource_name if src else ""
			if M.has(nm):
				# the GLB marks EVERY material double-sided (three.js DoubleSide in the app); my replacements defaulted to
				# back-face culling ⇒ open shells (the bezel ring's inner/back faces) vanished from behind/the side
				# (spec P2 "eye ring back invisible"). Keep the source's sidedness (the cornea stays one-sided glass).
				if src is BaseMaterial3D and M[nm] is BaseMaterial3D: (M[nm] as BaseMaterial3D).cull_mode = (src as BaseMaterial3D).cull_mode
				(mi as MeshInstance3D).set_surface_override_material(si, M[nm])
	# the live iris: a disc a little behind the limbus (model units, front = +Z), with a black backing
	var back := MeshInstance3D.new(); var bq := QuadMesh.new(); bq.size = Vector2.ONE * IRIS_DISC_R * 2.0; back.mesh = bq
	var bm := StandardMaterial3D.new(); bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; bm.albedo_color = Color.BLACK
	back.material_override = bm; back.position = Vector3(0, 0, LIMBUS_Z - 0.07); inst.add_child(back); Solid.decor(back)
	var disc := MeshInstance3D.new(); var dq := QuadMesh.new(); dq.size = Vector2.ONE * IRIS_DISC_R * 2.0; disc.mesh = dq
	var sh := Shader.new(); sh.code = IRIS_SHADER
	_iris_mat = ShaderMaterial.new(); _iris_mat.shader = sh; disc.material_override = _iris_mat
	disc.position = Vector3(0, 0, LIMBUS_Z - 0.06); disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.add_child(disc); Solid.decor(disc); disc.name = "LiveIris"
	_eye_tint(light_color)

## my mood colour reads in the IRIS (base → light near the pupil → deep at the rim, like the app's deriveBlendColors)
## and as accents (core channels, the bezel seam, the strips) — a tint, never a blowout
func _eye_tint(c: Color) -> void:
	var lightc := c.lerp(Color.WHITE, 0.42); var deep := c.lerp(Color.BLACK, 0.55)
	if _iris_mat:
		_iris_mat.set_shader_parameter("base_col", c); _iris_mat.set_shader_parameter("light_col", lightc); _iris_mat.set_shader_parameter("deep_col", deep)
	if _eye_mats.has("CoreChannels"): (_eye_mats.CoreChannels as StandardMaterial3D).emission = c.lerp(Color.BLACK, 0.2)
	for nm in ["SeamGlow", "StripGlow"]: if _eye_mats.has(nm): (_eye_mats[nm] as StandardMaterial3D).emission = lightc
