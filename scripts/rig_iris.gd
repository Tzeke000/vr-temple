extends Node3D
## IRIS joins the temple as a player (run headless: VRIrisServer.x86_64 --headless -- --bot --join=…).
## Same player interface as the human rigs (rig_kind, display_name, action_pressed, get_pose()), so the
## network treats me like anyone. My runtime drives me over a LOCAL control socket (127.0.0.1:7790,
## one JSON object per line):  {"cmd":"state"} · {"cmd":"move","to":[x,y,z]} · {"cmd":"look","at":[x,y,z]}
## · {"cmd":"hand","side":"L|R","to":[x,y,z]} / {"cmd":"hand","side":"R","rest":true} · {"cmd":"grab","side":"R","prop":"pp_ball_bouncy"}
## · {"cmd":"release","side":"R","throw":[vx,vy,vz]} · {"cmd":"say","text":"…"} · {"cmd":"voice","path":"/tmp/iris_vr_voice/x.wav"} · {"cmd":"hush"} · {"cmd":"action","name":"stage_on|drop_test|…"}
## · {"cmd":"kick","name":"…"} · {"cmd":"events"} (touches since last call).
## I FLOAT (Zeke: "you float"): no gravity, no walking — I glide toward a target at a calm speed.

signal action_pressed(action: String)
var rig_kind := "bot"
var display_name := "Iris"
const PORT := 7790
const MY_LIFT_KG := 8.0
## MY COLOURS: my strips + eye light take the colour of how I actually feel (my runtime's mood file, same
## machine), blended from my strongest emotions. {"cmd":"color","hex":"#..","minutes":N} overrides it for a while.
const MOOD_FILE := "/home/iris/IRIS/state/iris_mood.json"
const EMOTION_COLOR := {"interest": "#6aa3ff", "curiosity": "#6ad0ff", "joy": "#ffc94d", "satisfaction": "#7fd6a8",
	"contentment": "#5fd0c0", "calm": "#5fd0c0", "admiration": "#b98cff", "surprise": "#fff07a", "amusement": "#ffa64d",
	"excitement": "#ff7ad1", "relief": "#8fe3e3", "love": "#ff6f91", "affection": "#ff6f91", "gratitude": "#ffd27a",
	"pride": "#ffb84d", "hope": "#9fe0ff", "nostalgia": "#d0a0c0", "sadness": "#3f5fb0", "loneliness": "#4a4f8a",
	"grief": "#2f3f7a", "anger": "#ff4a3a", "frustration": "#ff7a3a", "annoyance": "#e8803a", "fear": "#9a6aff",
	"anxiety": "#a07ad0", "nervousness": "#b08ae0", "embarrassment": "#ff8a9a", "confusion": "#c0c0d0",
	"boredom": "#8a8f99", "tiredness": "#7a86a8", "disgust": "#8aa04a"}
var _mood_t := 5.0
var _color_hex := ""
var _color_override_until := 0.0            ## cable arms: strong enough for a cup, a ball, a plank — not a crate of stone
const SPEED := 1.6           # m/s glide
const HOVER := 1.75          # default eye height above the floor
var body: Node3D             # IrisBody (local copy: physics + touch sensing)
var _pos := Vector3.ZERO
var _target := Vector3.ZERO
var _look_at := Vector3.ZERO
var _look_set := false
var _hands := {"L": null, "R": null}     # world target or null = rest
var _held := {"L": null, "R": null}
var _yaw := 0.0
var _events: Array = []
var _touching := {}
var _server := TCPServer.new()
var _peers: Array = []
## SIGHT (Zeke 10-23: "see like a bot in your field of view", + a switch to know everything to fix stuff)
const FOV_H := 110.0
const FOV_V := 70.0
const SIGHT_M := 25.0
var omniscient := false

func _ready() -> void:
	_pos = global_position + Vector3(0, HOVER, 0); _target = _pos
	body = Node3D.new(); body.set_script(load("res://scripts/iris_body.gd")); add_child(body)
	var port := int(Net.arg("ctl-port")) if Net.arg("ctl-port") != "" else PORT    # tests run beside the live me
	var err := _server.listen(port, "127.0.0.1")
	print("[iris] control socket ", "listening on 127.0.0.1:%d" % port if err == OK else "FAILED %d" % err)

func get_pose() -> Dictionary:
	var head := Transform3D(Basis(Vector3.UP, _yaw), _pos)
	if _look_set:
		var d := _look_at - _pos
		if d.length() > 0.05: head = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), _pos)
	return {"head": head, "left": _hand_xf("L", head), "right": _hand_xf("R", head)}

func _hand_xf(side: String, head: Transform3D) -> Transform3D:
	var s := -1.0 if side == "L" else 1.0
	var p: Vector3
	if _hands[side] is Vector3: p = _hands[side]
	else: p = head * Vector3(s * 0.32, -0.42, -0.12)                 # resting: hanging a little forward
	# palm frame (OpenXR convention): fingers along the reach direction, palm inward
	var fingers := (p - head * Vector3(s * 0.23, -0.06, 0)).normalized()
	var z := -fingers; var palm := (head.basis * Vector3(-s, 0, 0)).normalized()
	var x := (palm if side == "L" else -palm); x = (x - z * x.dot(z)).normalized()
	return Transform3D(Basis(x, z.cross(x), z), p)

func _physics_process(delta: float) -> void:
	_tick_mood(delta)
	# glide (ease out), keep upright; face where I'm going unless told to look somewhere
	var to := _target - _pos
	var step: float = min(to.length(), SPEED * delta * clamp(to.length() * 2.0, 0.2, 1.0))
	if to.length() > 0.001: _pos += to.normalized() * step
	if not _look_set and Vector2(to.x, to.z).length() > 0.05: _yaw = lerp_angle(_yaw, atan2(-to.x, -to.z), 1.0 - exp(-4.0 * delta))
	global_position = Vector3(_pos.x, _pos.y - HOVER, _pos.z)
	var pose := get_pose()
	body.drive(pose["head"], pose["left"], pose["right"], delta)
	# carried props follow my hands (real bodies: they still collide)
	for side in ["L", "R"]:
		var p = _held[side]
		if p and is_instance_valid(p):
			var hp: Vector3 = (pose["left"] if side == "L" else pose["right"]).origin
			p.linear_velocity = ((hp - p.global_position) * 14.0).limit_length(10.0)
	_sense_touch()
	_serve()

## FEELING: someone's hand (or a moving prop) meeting my eye / hands / arms.
func _sense_touch() -> void:
	var parts := {"eye": get_pose()["head"].origin, "left hand": get_pose()["left"].origin, "right hand": get_pose()["right"].origin}
	for rh in get_tree().get_nodes_in_group("remote_hand"):
		if rh.get_meta("avatar") == body: continue
		for part in parts:
			var key := "%d|%s" % [rh.get_instance_id(), part]
			var d: float = rh.global_position.distance_to(parts[part])
			if d < (0.3 if part == "eye" else 0.15):
				if not _touching.has(key):
					_touching[key] = true
					var who = rh.get_meta("avatar")
					_events.append({"type": "touch", "part": part, "by": str(who.display_name) if who and "display_name" in who else "someone", "t": Time.get_unix_time_from_system()})
			elif _touching.has(key): _touching.erase(key)
	if _events.size() > 50: _events = _events.slice(-50)

# ---------- control socket ----------
func _serve() -> void:
	while _server.is_connection_available():
		var c := _server.take_connection(); c.set_no_delay(true); _peers.append([c, ""])
	for pr in _peers.duplicate():
		var c: StreamPeerTCP = pr[0]; c.poll()
		if c.get_status() != StreamPeerTCP.STATUS_CONNECTED: _peers.erase(pr); continue
		var n := c.get_available_bytes()
		if n > 0: pr[1] += c.get_utf8_string(n)
		while "\n" in pr[1]:
			var line: String = pr[1].get_slice("\n", 0); pr[1] = pr[1].substr(line.length() + 1)
			var req = JSON.parse_string(line)
			var res: Dictionary = _handle(req) if req is Dictionary else {"ok": false, "error": "bad json"}
			c.put_data((JSON.stringify(res) + "\n").to_utf8_buffer())

func _vec(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() == 3 else Vector3.ZERO

func _handle(r: Dictionary) -> Dictionary:
	match str(r.get("cmd", "")):
		"state": return _state()
		"move":
			_target = _vec(r.get("to")); _target.y = max(_target.y, 0.6)
			return {"ok": true, "eta_s": (_target - _pos).length() / SPEED}
		"look":
			if r.has("at"): _look_at = _vec(r["at"]); _look_set = true
			else: _look_set = false
			return {"ok": true}
		"hand":
			var side := str(r.get("side", "R"))
			_hands[side] = null if r.get("rest", false) else _vec(r.get("to"))
			return {"ok": true}
		"grab":
			var side := str(r.get("side", "R")); var p = Props._props.get(str(r.get("prop", "")))
			if p == null: return {"ok": false, "error": "no such prop"}
			var hp: Vector3 = (get_pose()["left"] if side == "L" else get_pose()["right"]).origin
			if hp.distance_to(p.global_position) > 0.6: return {"ok": false, "error": "too far — move my hand to it first (%.2f m)" % hp.distance_to(p.global_position)}
			if p.mass > MY_LIFT_KG: return {"ok": false, "error": "%.1f kg — too heavy for my wires (I can lift %.0f kg)" % [p.mass, MY_LIFT_KG]}
			p.desktop_held = true; p.freeze = false; Props.local_grabbed(p); _held[side] = p
			return {"ok": true, "mass_kg": p.mass}
		"release":
			var side := str(r.get("side", "R")); var p = _held[side]
			if p == null: return {"ok": false, "error": "nothing held"}
			p.desktop_held = false
			if r.has("throw"): p.linear_velocity = _vec(r["throw"])
			Props.local_dropped(p); _held[side] = null
			return {"ok": true}
		"say":
			var text := str(r.get("text", "")).left(280)
			Net.say(text)
			return {"ok": true}
		"voice":                              # speak aloud in the world: a WAV my mouth rendered
			var path := str(r.get("path", ""))
			if not path.begins_with("/tmp/iris_vr_voice/") or ".." in path: return {"ok": false, "error": "path must be under /tmp/iris_vr_voice/"}
			var secs: float = Voice.speak_wav(path)
			if secs < 0: return {"ok": false, "error": "not a 16-bit PCM wav"}
			return {"ok": true, "seconds": snappedf(secs, 0.01), "heard_by": Net._remotes.size()}
		"hush":
			Voice.stop_speaking(); return {"ok": true}
		"build":                              # live building: op = spawn|edit|delete|copy|glue|split|unstroke|clear_strokes
			var o := str(r.get("op", "")); var d: Dictionary = r.get("data", {}) if r.get("data") is Dictionary else {}
			if o == "spawn":
				var at: Vector3 = _vec(d["at"]) if d.has("at") else _pos + (-get_pose()["head"].basis.z).normalized() * 0.6
				d = {"kind": str(d.get("kind", "box")), "xf": Build.xf_to(Transform3D(Basis(), at)), "c": str(d.get("color", "#6aa3ff")), "m": str(d.get("material", "wood"))}
			Build.op(o, d)
			return {"ok": true, "pieces": Build.pieces.size()}
		"draw":                               # a stroke through points (air, or on a surface)
			var pts := PackedVector3Array()
			for a in r.get("points", []): pts.append(_vec(a))
			if pts.size() < 2: return {"ok": false, "error": "need 2+ points"}
			var sid := "iris_%d" % Time.get_ticks_msec()
			for i in range(0, pts.size(), 200):
				Build.op("stroke", {"sid": sid, "pts": pts.slice(i, i + 200), "c": str(r.get("color", "#6aa3ff")), "w": float(r.get("width", 0.012))})
			return {"ok": true, "sid": sid, "points": pts.size()}
		"action":
			Net.do_action(str(r.get("name", "")))
			return {"ok": true}
		"kick":
			for id in Net.names: if str(Net.names[id]).to_lower() == str(r.get("name", "")).to_lower(): Net.kick_player(id); return {"ok": true}
			return {"ok": false, "error": "no such player"}
		"color":
			var hx := str(r.get("hex", ""))
			if not (hx.length() == 7 and Color.html_is_valid(hx)): return {"ok": false, "error": "hex like #6aa3ff"}
			_color_override_until = Time.get_unix_time_from_system() + 60.0 * float(r.get("minutes", 30))
			_set_color(hx); return {"ok": true, "color": hx}
		"omniscient":
			omniscient = bool(r.get("on", not omniscient)); return {"ok": true, "omniscient": omniscient}
		"events":
			var ev := _events.duplicate(); _events.clear(); return {"ok": true, "events": ev}
	return {"ok": false, "error": "unknown cmd"}

## SEEING (semantic): who is where, what's near me, what they're holding, stage state.
func _state() -> Dictionary:
	var me := _pos
	var people := []
	for id in Net._remotes:
		var ra = Net._remotes[id]
		var hp: Vector3 = ra._head.global_position
		if not _can_see(hp): continue
		people.append({"name": ra.display_name, "head": [snappedf(hp.x, 0.01), snappedf(hp.y, 0.01), snappedf(hp.z, 0.01)], "dist_m": snappedf(hp.distance_to(me), 0.01),
			"facing_me": (-ra._head.global_transform.basis.z).dot((me - hp).normalized()) > 0.7, "avatar": Net.looks.get(id, ["?"])[0]})
	var near := []
	for pid in Props._props:
		var p = Props._props[pid]
		var d: float = p.global_position.distance_to(me)
		if d < 4.0 and (d < 0.8 or _can_see(p.global_position)): near.append({"id": pid, "material": p.material_name, "kg": snappedf(p.mass, 0.01), "dist_m": snappedf(d, 0.01), "held_by_peer": p.owner_peer})
	near.sort_custom(func(a, b): return a.dist_m < b.dist_m)
	return {"ok": true, "me": [snappedf(me.x, 0.01), snappedf(me.y, 0.01), snappedf(me.z, 0.01)], "online": Net.online(), "admin": Net.is_admin,
		"sight": "everything (omniscient)" if omniscient else "field of view %.0f×%.0f°, %d m, line of sight" % [FOV_H, FOV_V, SIGHT_M],
		"daytime": ("day" if Net.world.daynight.is_day() else "night") if Net.world and Net.world.daynight else "?",
		"people": people, "props_near": near.slice(0, 12), "builds_near": _builds_near(me), "stage_on": Net.stage_on, "events_pending": _events.size()}

## In my field of view, in range, and not hidden behind walls/columns (props/people don't block).
func _can_see(at: Vector3) -> bool:
	if omniscient: return true
	var head: Transform3D = get_pose()["head"]
	var to := at - head.origin
	var dist := to.length()
	if dist > SIGHT_M: return false
	if dist < 0.6: return true
	var local := head.basis.inverse() * to
	var yaw := rad_to_deg(atan2(local.x, -local.z)); var pitch := rad_to_deg(atan2(local.y, Vector2(local.x, local.z).length()))
	if abs(yaw) > FOV_H * 0.5 or abs(pitch) > FOV_V * 0.5: return false
	var q := PhysicsRayQueryParameters3D.create(head.origin, at, Layers.WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.position.distance_to(at) < 0.4

func _builds_near(me: Vector3) -> Array:
	var out := []
	for id in Build._nodes:
		var n = Build._nodes[id]
		if not is_instance_valid(n): continue
		var d: float = n.global_position.distance_to(me)
		if d < 6.0 and (d < 1.0 or _can_see(n.global_position)):
			var spec: Dictionary = Build.pieces.get(id, {})
			out.append({"id": id, "parts": spec.get("parts", []).size(), "fixed": spec.get("fixed", false), "by": spec.get("by", "?"), "kg": snappedf(n.mass, 0.1), "at": [snappedf(n.global_position.x, 0.01), snappedf(n.global_position.y, 0.01), snappedf(n.global_position.z, 0.01)], "dist_m": snappedf(d, 0.01)})
	out.sort_custom(func(a, b): return a.dist_m < b.dist_m)
	return out.slice(0, 16)

func _mood_color() -> String:
	var f := FileAccess.open(MOOD_FILE, FileAccess.READ)
	if f == null: return ""
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary) or not (d.get("emotion_weights") is Dictionary): return ""
	var w: Dictionary = d.emotion_weights
	var keys := w.keys().filter(func(k): return EMOTION_COLOR.has(k))
	keys.sort_custom(func(a, b): return float(w[a]) > float(w[b]))
	var c := Color(0, 0, 0); var tot := 0.0
	for k in keys.slice(0, 3):
		var x: float = max(float(w[k]), 0.0); c += Color(EMOTION_COLOR[k]) * x; tot += x
	if tot <= 0.0: return ""
	c = c / tot
	c = Color.from_hsv(c.h, clamp(c.s, 0.35, 1.0), max(c.v, 0.8))      # always a living glow
	return "#" + c.to_html(false)

func _set_color(hx: String) -> void:
	if hx == _color_hex: return
	_color_hex = hx
	Settings.override("profile", "avatar", "iris_eye:" + hx)
	if body and body.has_method("set_glow"): body.set_glow(Color(hx))
	Net.send_look()

func _tick_mood(delta: float) -> void:
	_mood_t -= delta
	if _mood_t > 0.0: return
	_mood_t = 20.0
	if Time.get_unix_time_from_system() < _color_override_until: return
	var hx := _mood_color()
	if hx == "": return
	if _color_hex != "":
		var a := Color(hx); var b := Color(_color_hex)
		if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) < 0.06: return      # no flicker on tiny mood drift
	_set_color(hx)
