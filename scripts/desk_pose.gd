class_name DeskPose
extends RefCounted
## THE DESKTOP POSE PLAYER (deskcore8f-1122, DEPLOY 8F, list DK-8F-D; spec desktop_8f_2026-11-22.md §3 "How poses are produced",
## [Zeke Q3 default]). A desktop player's earth sets and counters (catch / return / parry / hold) are NOT a keyed server path: the
## desktop's procedural hands really PLAY the move's pose from data/poses/earth.json (the recogniser's own targets,
## pose_recognizer.target_world, at the player's own head + calibration) over ~POSE_S, and the snapshots it really struck are what
## the handler sends — the SAME earth_casts.cast(move, steps) / fire_casts.bend / water_casts.bend_water the VR rig uses. No server
## change; the streamed hands (player_flat.get_pose) show the move, so VR players see the telegraph the server demands.
##
## Use (D3 desk_earth / D2 counters):
##   bend.pose.play_set("disc", func(steps): Net.powers.earth.cast("disc", steps))      # a set from earth.json (base → finish)
##   bend.pose.play([["base", false, 0.0], ["ball", false, 0.2]], done)                  # any keys: [pose id, mirrored, t]
## player_flat.get_pose() asks hands(head, floor_y, rest_l, rest_r) every frame ({} = idle: the normal arms).

## [Zeke Q3 default] base → finish time of a desktop pose (inside every set's window_s × 1.5). A later "keyed casts" answer
## replaces this file's use, not the server.
const POSE_S := 0.2
const HOLD_S := 0.12                     ## the finish pose stays this long after its snapshot (the eye reads it)
const LEAD_S := 0.06                     ## the first key's blend-in from the rest arms

const Rec := preload("res://scripts/pose_recognizer.gd")
var rec                                  ## a pose_recognizer (the pose table + the calibration the snapshots are made with)
var keys: Array = []                     ## [[pid, mirrored, t], …] playing (t from the start, LEAD_S added)
var t := -1.0                            ## < 0 = idle
var snaps: Array = []                    ## [[t, head, l, r, floor_y], …] struck so far
var _done := Callable()
var _move := ""

func _init() -> void:
	rec = Rec.new()
	rec.calibrate(1.62, 1.42)

## the desktop's calibration: H = its real head height over its floor (the camera), S from the default body's span ratio
func calibrate_from_head(head: Transform3D, floor_y: float, span_ratio := 1.42 / 1.62) -> Vector2:
	var H := maxf(head.origin.y - floor_y, 0.5) / maxf(float(rec.def.poses["base"].head.pos[1]), 0.5)
	rec.calibrate(H, H * span_ratio)
	return Vector2(rec.H, rec.S)

func playing() -> bool: return t >= 0.0
func move() -> String: return _move

## the keys of an earth.json SET: its seq poses, base at 0, the finish at POSE_S (a one-pose set: just the finish).
## mirrored: a step that must be mirrored is; "any" plays the normal pose unless `mirror` (a left-handed cast) is asked.
func set_keys(sid: String, mirror := false) -> Array:
	var seq: Array = rec.def.sets[sid].seq
	var out := []
	for i in seq.size():
		var m: String = rec.step_mode(sid, seq[i])
		var mir := m == "mirrored" or (m == "any" and mirror)
		out.append([str(seq[i].pose), mir, 0.0 if seq.size() == 1 else POSE_S * float(i) / float(seq.size() - 1)])
	return out

func play_set(sid: String, done: Callable, mirror := false) -> bool:
	if not rec.def.get("sets", {}).has(sid): return false
	_move = sid
	return play(set_keys(sid, mirror), done)

## start playing (a new play replaces one in progress — the old one's snapshots are dropped, nothing was sent)
func play(k: Array, done: Callable) -> bool:
	if k.is_empty(): return false
	keys = []
	for e in k: keys.append([e[0], e[1], float(e[2]) + LEAD_S])
	snaps = []; t = 0.0; _done = done
	return true

func stop() -> void:
	t = -1.0; keys = []; snaps = []; _move = ""

## advance; strike a snapshot (the exact target of that key at THIS head) when a key's time is reached; at the last key: done(steps)
## with steps = [[dt ≤ 0 (base first), head, l, r, floor_y], …] — the earth_casts.cast format.
func tick(delta: float, head: Transform3D, floor_y: float) -> void:
	if t < 0.0: return
	t += delta
	while snaps.size() < keys.size() and t >= float(keys[snaps.size()][2]):
		var k: Array = keys[snaps.size()]
		var w: Dictionary = rec.target_world(str(k[0]), bool(k[1]), head, floor_y)
		snaps.append([float(k[2]), head, w.left, w.right, floor_y])
		if snaps.size() == keys.size():
			var last := float(snaps.back()[0])
			var steps := []
			for s in snaps: steps.append([float(s[0]) - last, s[1], s[2], s[3], s[4]])
			if _done.is_valid(): _done.call(steps)
	if snaps.size() == keys.size() and t >= float(keys.back()[2]) + HOLD_S: stop()

## the hands right now ({} = idle). Between keys the hands blend (position lerp, rotation slerp); before the first key they come
## from the rest arms the rig gives.
func hands(head: Transform3D, floor_y: float, rest_l: Transform3D, rest_r: Transform3D) -> Dictionary:
	if t < 0.0 or keys.is_empty(): return {}
	var prev := {"left": rest_l, "right": rest_r}; var pt := 0.0
	for k in keys:
		var w: Dictionary = rec.target_world(str(k[0]), bool(k[1]), head, floor_y)
		var kt := float(k[2])
		if t <= kt:
			var f := 1.0 if kt <= pt else clampf((t - pt) / (kt - pt), 0.0, 1.0)
			return {"left": (prev.left as Transform3D).interpolate_with(w.left, f), "right": (prev.right as Transform3D).interpolate_with(w.right, f)}
		prev = w; pt = kt
	return {"left": prev.left, "right": prev.right}
