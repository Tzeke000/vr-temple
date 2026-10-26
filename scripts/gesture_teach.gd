extends Node
## TEACH-BY-SHOWING GESTURES (Zeke 10-26: "you should be in the world and record gestures — I say 'hey Iris, can you make
## such-and-such happen when I do this', make the motion, and you'll understand"). Lives on MY in-world body (rig_iris):
## I already receive everyone's head + hands + finger gesture ids over the network, so I can LEARN a motion by watching it
## and SPOT it again later — no extra networking, nothing on his PC.
##  · learn(who, name, action, secs): a short countdown, then I record that person's motion (both hands relative to their
##    head, in their head's yaw frame — so it works facing any way, anywhere) + their gesture ids at 30 Hz → a template.
##    Saved in user://gesture_templates.json (on the server: survives restarts).
##  · every 0.2 s, each person's last ~1.3× template length of motion is compared to each template with DTW (dynamic time
##    warping — same shape at a different speed still matches); mean hand-path error (m) + a gesture-id mismatch penalty.
##    Below MATCH_M → a 'gesture_seen' event AND a line in state/vr_temple/heard.jsonl marked attending, so it WAKES me like
##    hearing my name does — I then do the action he asked for. 3 s cooldown per person + template.

const HZ := 30.0
const BUF_S := 6.0
const MATCH_M := 0.09               ## mean per-sample hand error (m) that counts as the same motion
const COOLDOWN_S := 3.0
const SAVE := "user://gesture_templates.json"

var rig: Node                        ## rig_iris
var templates := {}                  ## name -> {action, who, n, samples:[[lx,ly,lz,rx,ry,rz,gl,gr]…]}
var recording := {}                  ## {who, name, action, until, samples}
var _buf := {}                       ## peer id -> Array of samples
var _acc := 0.0
var _match_acc := 0.0
var _cool := {}
var heard_path := ""

func _ready() -> void:
	var f := FileAccess.open(SAVE, FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary: templates = d
	var env := OS.get_environment("IRIS_HEARD_PATH")
	heard_path = env if env != "" else "/home/iris/IRIS/state/vr_temple/heard.jsonl"

func _save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(templates))

func _who_name(id: int) -> String:
	var r = Net._remotes.get(id)
	return str(r.display_name) if r and "display_name" in r else str(Net.names.get(id, "?"))

func _sample(r) -> Array:
	var h: Transform3D = r._head.global_transform
	var f := -h.basis.z; f.y = 0
	var yaw := atan2(-f.x, -f.z) if f.length() > 0.05 else 0.0
	var inv := Transform3D(Basis(Vector3.UP, yaw), h.origin).affine_inverse()
	var l: Vector3 = inv * (r._hands[0] as Node3D).global_position
	var rr: Vector3 = inv * (r._hands[1] as Node3D).global_position
	var g: Array = r.get("gest") if r.get("gest") != null else [0, 0]
	return [l.x, l.y, l.z, rr.x, rr.y, rr.z, int(g[0]), int(g[1])]

## start learning: who = a display name ("" = the nearest person); after `delay` s, record `secs` s
func learn(who: String, gname: String, action: String, secs := 2.5, delay := 1.5) -> Dictionary:
	var id := _find(who)
	if id == 0: return {"ok": false, "error": "I can't see %s" % (who if who != "" else "anyone")}
	recording = {"id": id, "who": _who_name(id), "name": gname, "action": action, "start": Time.get_ticks_msec() / 1000.0 + delay,
		"until": Time.get_ticks_msec() / 1000.0 + delay + secs, "samples": []}
	return {"ok": true, "watching": recording.who, "starts_in_s": delay, "secs": secs}

func forget(gname: String) -> Dictionary:
	var had := templates.has(gname); templates.erase(gname); _save()
	return {"ok": had}

func list() -> Dictionary:
	var out := {}
	for k in templates: out[k] = {"action": templates[k].action, "who": templates[k].who, "frames": templates[k].samples.size()}
	return out

func _find(who: String) -> int:
	var best := 0; var bd := INF
	var me: Vector3 = rig.global_position if rig is Node3D else Vector3.ZERO
	for id in Net._remotes:
		var r = Net._remotes[id]
		if who != "" and _who_name(id).to_lower() != who.to_lower(): continue
		var d: float = (r._head as Node3D).global_position.distance_to(me)
		if d < bd: bd = d; best = id
	return best

func _physics_process(delta: float) -> void:
	_acc += delta
	if _acc < 1.0 / HZ: return
	_acc = 0.0
	var now := Time.get_ticks_msec() / 1000.0
	for id in Net._remotes:
		var r = Net._remotes[id]
		if r == null or not is_instance_valid(r) or r._hands.size() < 2: continue
		var s := _sample(r)
		var b: Array = _buf.get(id, [])
		b.append(s)
		while b.size() > int(BUF_S * HZ): b.pop_front()
		_buf[id] = b
		if not recording.is_empty() and int(recording.id) == id and now >= float(recording.start):
			recording.samples.append(s)
	if not recording.is_empty() and now >= float(recording.until):
		if recording.samples.size() >= 10:
			templates[recording.name] = {"action": recording.action, "who": recording.who, "samples": recording.samples}
			_save()
			rig._events.append({"type": "gesture_learned", "name": recording.name, "who": recording.who, "frames": recording.samples.size(),
				"t": Time.get_unix_time_from_system()})
			_buf[int(recording.id)] = []                         # (the motion I just learned mustn't 'match' itself)
			_cool["%s|%s" % [int(recording.id), recording.name]] = now + COOLDOWN_S
		recording = {}
	_match_acc += 1.0 / HZ
	if _match_acc >= 0.2 and recording.is_empty():
		_match_acc = 0.0
		_match(now)

static func _d(a: Array, b: Array) -> float:
	var dl := Vector3(a[0] - b[0], a[1] - b[1], a[2] - b[2]).length()
	var dr := Vector3(a[3] - b[3], a[4] - b[4], a[5] - b[5]).length()
	var gp := (0.06 if int(a[6]) != int(b[6]) else 0.0) + (0.06 if int(a[7]) != int(b[7]) else 0.0)
	return 0.5 * (dl + dr) + gp

## DTW with BOTH ends anchored: the motion must have JUST finished, and fit the whole template (open-ended DTW let the whole
## template squeeze onto the tail of a wave and fire twice — measured 10-26). Band = ±max(4, 25 % of n).
static func dtw(tmpl: Array, seq: Array) -> float:
	var n := tmpl.size(); var m := seq.size()
	if n < 2 or m < 2: return INF
	var INFV := 1e9
	var band := maxi(4, int(0.25 * maxi(n, m))) + absi(n - m)
	var prev := PackedFloat32Array(); prev.resize(m + 1)
	var cur := PackedFloat32Array(); cur.resize(m + 1)
	for j in m + 1: prev[j] = INFV
	prev[0] = 0.0
	for i in range(1, n + 1):
		for j in m + 1: cur[j] = INFV
		var jc := int(float(i) * m / n)
		for j in range(maxi(1, jc - band), mini(m, jc + band) + 1):
			var c := _d(tmpl[i - 1], seq[j - 1])
			cur[j] = c + minf(prev[j - 1], minf(prev[j], cur[j - 1]))
		for j in m + 1: prev[j] = cur[j]
	return prev[m] / maxf(n, m)

func _match(now: float) -> void:
	for id in _buf:
		var b: Array = _buf[id]
		for gname in templates:
			var t: Dictionary = templates[gname]
			var n: int = t.samples.size()
			if b.size() < int(n * 0.75): continue
			var key := "%s|%s" % [id, gname]
			if now < float(_cool.get(key, 0.0)): continue
			var score := INF                                   # the performance just ENDED, at 0.75–1.25× the taught speed
			for k in [0.75, 1.0, 1.25]:
				var m := int(n * k)
				if b.size() >= m: score = minf(score, dtw(t.samples, b.slice(b.size() - m)))
			if score <= MATCH_M:
				_cool[key] = now + COOLDOWN_S
				_buf[id] = []                                # (one performance, one match)
				var who := _who_name(id)
				rig._events.append({"type": "gesture_seen", "name": gname, "who": who, "action": t.action, "score": snappedf(score, 0.001),
					"t": Time.get_unix_time_from_system()})
				_wake_me(who, gname, str(t.action))
				break

## a line in my VR hearing log, marked attending, so my body host wakes me with it (like hearing my name)
func _wake_me(who: String, gname: String, action: String) -> void:
	if heard_path == "" or not DirAccess.dir_exists_absolute(heard_path.get_base_dir()): return
	var f := FileAccess.open(heard_path, FileAccess.READ_WRITE)
	if f == null: f = FileAccess.open(heard_path, FileAccess.WRITE)
	if f == null: return
	f.seek_end()
	var ts := Time.get_datetime_string_from_system(false, true)
	f.store_line(JSON.stringify({"t_start": ts, "t_end": ts, "speaker": who, "kind": "gesture",
		"text": "(did the gesture '%s' — you were asked: %s)" % [gname, action], "addressed": true, "attending": true}))
