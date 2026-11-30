extends RefCounted
## EARTH POSE RECOGNIZER (6C step E0, earthE0-1114, list: none) — pure logic: no nodes, no physics, no input reading.
## Feed it the head + both hands every tick; it returns the moves that fired. ONE data source (data/poses/earth.json)
## drives this matcher, the green practice ghost hands (target_world) and later the kiosk demos.
## Spec: research/rumble_re_2026-11-14.md §1.2–1.4 (RUMBLE's own numbers; learn + rewrite — our code, our format).
##
## THE MATCH (per pose, per tick, no velocity term, no buttons):
##   frame  = the floor point under the head, turned by the head's YAW only (x right, y up, z forward)
##   target = JSON (x/S, y/H, z/S) × the player's calibrated S (arm span) and H (standing head height)
##   a hand matches when |hand − target| ≤ r (metres, NEVER scaled) AND its finger direction AND its thumb direction are each
##   within cone_deg of the target's; the head matches when its height is within the head r; a pose = head + both hands.
##   'mirrored' = the whole pose reflected left↔right (the left target becomes the right hand's, x negated).
## SETS (a move = a sequence of poses): structures = base → finish within window_s (1.0 s, Wall 1.25 s); a completed set
##   starts its cooldown and must see its last pose LEFT before it progresses again (leave the pose to repeat); when any
##   set completes every other set drops back to step 0; sets are checked in the JSON's fixed order and at most ONE move
##   fires per tick (the first in the order — that is why Dash fires on the way into Ball, as in RUMBLE).
##
## Deliberate deviations (each is a flag/constant here so a headset test can flip it):
##   · ORIGIN: RUMBLE measures from its body's feet, which sat ~5 cm behind the head in every recording. LUMEN's body is
##     under the head, so the targets are RE-ANCHORED: the recorded head x/z is subtracted from the hand targets (hands
##     land where RUMBLE's land relative to the HEAD), and the head test is its HEIGHT only.
##   · dash_guard (default OFF = RUMBLE): suppress Dash while a structure set has its base pose armed (kit doc's fix for
##     the Dash-into-Ball misfire).
##   · on a window timeout the set drops to step 0 but keeps "must leave" (holding Base for > 1 s = strike it again) [inf].

const POSES_PATH := "res://data/poses/earth.json"
const AXES_PATH := "res://data/poses/hand_axes.json"

var def := {}                    ## the parsed earth.json
var axes := {}                   ## the parsed hand_axes.json
var H := 1.62                    ## calibrated standing head height (m above the floor)
var S := 1.42                    ## calibrated arm span (T-pose, hand to hand, m)
var dash_guard := true           ## (7A e7a-earth-1115) ON: Zeke could never fire Ball — Dash is earlier in the order and its pose
                                 ## is struck on the way into Ball's, and a completed Dash resets the armed Ball (reset_others).
## (7A, Zeke 11-15 21:38-21:47 "having trouble", "copies the demo exactly and it still won't fire", disc "intermittent")
## LUMEN tolerance layer over RUMBLE's recorded poses (the JSON stays RUMBLE's numbers; the gen tool would overwrite edits):
const TOL_R_SCALE := 1.25        ## every match radius × this
const TOL_CONE_ADD := 8.0        ## every finger/thumb cone + this many degrees
const WINDOW_SCALE := 1.5        ## every base → finish window × this (1.0 s → 1.5 s; Wall 1.25 → 1.875)
## (tf7c-1116) DWELL: a set listed here fires only once its FIRST pose has matched for this long without a break. MEASURED
## (earth_temple_unit T3, the demos copied as a mirror at 90 Hz): with TOL_R_SCALE × TOL_CONE_ADD together, Stomp's widened zone
## lies ON the hands' path rest ↔ Hold and Disc → rest — it matched 0.01–0.08 s in passing and FIRED (a stray Stomp slammed the
## rock you were about to Hold / had just thrown; either loosening alone was clean). A struck Stomp is held far longer (the demo:
## 1.16 s). Only Stomp crosses another move's path; every other set keeps RUMBLE's instant match. [tune in a headset]
const DWELL_S := {"stomp": 0.12}
## (firegest-1121) HOLD-REFRESH: set ids whose base → finish window counts from the LAST tick the struck BASE was still held, not
## from when it was first struck. Zeke 11-21 (fire catch, "could not catch a single one"): the spec says be IN BASE before the
## fireball arrives — and holding Base > window_s (1.5 s) while you wait silently disarmed the set (the must-leave branch skipped the
## window check while Base was held, then the timeout fired the moment the hands moved on). Empty = RUMBLE's rule (earth keeps it);
## fire_casts' bend_rec turns it on for the catch's set. The server re-check is unaffected: it replays the LAST Base snapshot.
var hold_refresh := {}
var dwell_on := true             ## the CLIENT's feel filter; the server's re-check (earth_casts _srec) replays ONE snapshot per step
                                 ## and turns it off — it checks the pose was REAL, the dwell already ran where the hands were
const MIRROR_ALL := true         ## every set except the deliberately one-sided Holds accepts the mirrored pose ("the ball was left-
                                 ## hand only") — a "normal"-only step is treated as "any"
var order: Array = []
var state := {}                  ## set id → {idx, prev_t, must_leave: [pose, mirrored] or [], cool_until, mir}
var _cos := {}                   ## pose id → {left, right} cos(cone)
var last_frame := {}             ## the last tick's local readings (practice readout / diagnose)

static func load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var v = JSON.parse_string(f.get_as_text())
	return v if v is Dictionary else {}

func _init(poses: Dictionary = {}, hand_axes: Dictionary = {}) -> void:
	def = poses if not poses.is_empty() else load_json(POSES_PATH)
	axes = hand_axes if not hand_axes.is_empty() else load_json(AXES_PATH)
	order = def.get("order", [])
	for pid in def.get("poses", {}):
		var p: Dictionary = def.poses[pid]
		_cos[pid] = {"left": cos(deg_to_rad(minf(float(p.left.cone_deg) + TOL_CONE_ADD, 89.0))),
			"right": cos(deg_to_rad(minf(float(p.right.cone_deg) + TOL_CONE_ADD, 89.0)))}
	reset()

func reset() -> void:
	for sid in order: state[sid] = {"idx": 0, "prev_t": -1e9, "must_leave": [], "cool_until": -1e9, "mir": false, "dwell_t": -1.0}

## (d7a-calibcast-1115) after a pause (calibration): every set whose FIRST pose matches this read must see it left before it
## can start — a pose held through the pause never fires the instant it ends (the same leave-to-repeat rule tick_read uses)
func hold_off(rd: Dictionary) -> void:
	for sid in order:
		var seq: Array = def.sets[sid].seq
		var m := _step_match(rd, seq[0])
		if not m.is_empty(): state[sid].must_leave = [seq[0].pose, m[0]]

## calibration: H = standing headset height above the floor, S = T-pose span (hand to hand)
func calibrate(head_height: float, arm_span: float) -> void:
	H = maxf(head_height, 0.5); S = maxf(arm_span, 0.3)

## a T-pose sample → S (hands' horizontal distance) + H (head height above floor_y)
func calibrate_tpose(head: Transform3D, left: Transform3D, right: Transform3D, floor_y := 0.0) -> void:
	var d := right.origin - left.origin; d.y = 0.0
	calibrate(head.origin.y - floor_y, d.length())

# ---------------------------------------------------------------- frame + hand directions
static func _v3(a) -> Vector3: return Vector3(float(a[0]), float(a[1]), float(a[2]))

## body-frame basis (world): columns right / up / forward(-Z in Godot terms is "forward"; here z = forward)
static func yaw_frame(head: Transform3D) -> Dictionary:
	var fwd := -head.basis.z; fwd.y = 0.0
	if fwd.length() < 0.2:                           # looking straight up/down: the top of the head points the way you face
		var alt := head.basis.y * (1.0 if head.basis.z.y > 0.0 else -1.0); alt.y = 0.0
		if alt.length() > 1e-4: fwd = alt
	fwd = fwd.normalized() if fwd.length() > 1e-6 else Vector3.FORWARD
	return {"right": fwd.cross(Vector3.UP).normalized(), "up": Vector3.UP, "fwd": fwd}

static func to_local(f: Dictionary, v: Vector3) -> Vector3:
	return Vector3(v.dot(f.right), v.dot(f.up), v.dot(f.fwd))

static func to_world(f: Dictionary, v: Vector3) -> Vector3:
	return f.right * v.x + f.up * v.y + f.fwd * v.z

## the hand's (fingers, thumb) unit vectors in WORLD space via the one axis block
func hand_dirs(xf: Transform3D, side: String) -> Array:
	var b := xf.basis.orthonormalized()
	var off: Array = axes.get("offset_deg", {}).get(side, [0, 0, 0])
	if off.size() == 3 and (float(off[0]) != 0.0 or float(off[1]) != 0.0 or float(off[2]) != 0.0):
		b = b * Basis.from_euler(Vector3(deg_to_rad(float(off[0])), deg_to_rad(float(off[1])), deg_to_rad(float(off[2]))))
	var fa: Vector3 = _v3(axes.get("fingers", [0, 0, -1])); var ta: Vector3 = _v3(axes.get("thumb", [0, 1, 0]))
	return [(b * fa).normalized(), (b * ta).normalized()]

## the inverse: a controller basis whose finger/thumb axes point along (fingers, thumb) — the ghost hands use it
func basis_for(fingers: Vector3, thumb: Vector3, side: String) -> Basis:
	var fa: Vector3 = _v3(axes.get("fingers", [0, 0, -1])).normalized(); var ta: Vector3 = _v3(axes.get("thumb", [0, 1, 0])).normalized()
	var f := fingers.normalized(); var t := (thumb - f * thumb.dot(f)).normalized()
	var ta_o := (ta - fa * ta.dot(fa)).normalized()
	var src := Basis(fa, ta_o, fa.cross(ta_o)); var dst := Basis(f, t, f.cross(t))
	var b := dst * src.inverse()
	var off: Array = axes.get("offset_deg", {}).get(side, [0, 0, 0])
	if off.size() == 3: b = b * Basis.from_euler(Vector3(deg_to_rad(float(off[0])), deg_to_rad(float(off[1])), deg_to_rad(float(off[2])))).inverse()
	return b.orthonormalized()

## THE HEADSET AXIS CHECK (hand_axes.json headset_checked=false): while the player HOLDS pose `pid` as the ghost shows it,
## the offset_deg (euler XYZ, the hand's own frame) that would make this controller read exactly the target directions.
## Average it over Base + Parry (both hands, a few seconds each), write it to hand_axes.json, flip headset_checked.
func suggest_offset(pid: String, mirrored: bool, side: String, head: Transform3D, hand: Transform3D) -> Vector3:
	var f := yaw_frame(head); var t := target_hand(pid, side, mirrored)
	var fa: Vector3 = _v3(axes.get("fingers", [0, 0, -1])).normalized(); var ta: Vector3 = _v3(axes.get("thumb", [0, 1, 0])).normalized()
	var ta_o := (ta - fa * ta.dot(fa)).normalized()
	var fw: Vector3 = to_world(f, t.fingers); var tw: Vector3 = to_world(f, t.thumb)
	tw = (tw - fw * tw.dot(fw)).normalized()
	var want := Basis(fw, tw, fw.cross(tw)) * Basis(fa, ta_o, fa.cross(ta_o)).inverse()   # controller basis with NO offset
	var o := hand.basis.orthonormalized().inverse() * want       # hand.basis * o = want
	var e := o.get_euler()
	return Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z))

# ---------------------------------------------------------------- targets
## one hand's target in the LOCAL frame for the player's `side`, scaled + re-anchored (+ mirrored)
func target_hand(pid: String, side: String, mirrored: bool) -> Dictionary:
	var p: Dictionary = def.poses[pid]
	var src_side := side if not mirrored else ("right" if side == "left" else "left")
	var h: Dictionary = p[src_side]
	var hp: Array = p.head.pos
	var pos := Vector3(float(h.pos[0]) * S - float(hp[0]) * H, float(h.pos[1]) * H, float(h.pos[2]) * S - float(hp[2]) * H)
	var fi := _v3(h.fingers); var th := _v3(h.thumb)
	if mirrored: pos.x = -pos.x; fi.x = -fi.x; th.x = -th.x
	return {"pos": pos, "fingers": fi.normalized(), "thumb": th.normalized(), "r": float(h.r) * TOL_R_SCALE, "cos": float(_cos[pid][src_side]),
		"cone_deg": float(h.cone_deg) + TOL_CONE_ADD}

func target_head_y(pid: String) -> float: return float(def.poses[pid].head.pos[1]) * H

## world transforms of the target pose for the ghost hands: {left: Transform3D, right: Transform3D, head: Vector3}
func target_world(pid: String, mirrored: bool, head: Transform3D, floor_y := 0.0) -> Dictionary:
	var f := yaw_frame(head); var o := Vector3(head.origin.x, floor_y, head.origin.z)
	var out := {"head": o + Vector3.UP * target_head_y(pid)}
	for side in ["left", "right"]:
		var t := target_hand(pid, side, mirrored)
		out[side] = Transform3D(basis_for(to_world(f, t.fingers), to_world(f, t.thumb), side), o + to_world(f, t.pos))
	return out

# ---------------------------------------------------------------- the match
## local readings of one tick: {head_y, left: {pos, fingers, thumb}, right: {…}}
func read(head: Transform3D, left: Transform3D, right: Transform3D, floor_y := 0.0) -> Dictionary:
	var f := yaw_frame(head); var o := Vector3(head.origin.x, floor_y, head.origin.z)
	var r := {"head_y": head.origin.y - floor_y}
	var xs := {"left": left, "right": right}
	for side in xs:
		var x: Transform3D = xs[side]
		var d := hand_dirs(x, side)
		r[side] = {"pos": to_local(f, x.origin - o), "fingers": to_local(f, d[0]), "thumb": to_local(f, d[1])}
	return r

## every condition of one pose, for the practice panel: {ok, head:{ok, err_m}, left/right:{ok, pos_ok, err_m, fing_ok, fing_deg, thumb_ok, thumb_deg}}
func diagnose(rd: Dictionary, pid: String, mirrored: bool) -> Dictionary:
	var p: Dictionary = def.poses[pid]
	var herr := absf(float(rd.head_y) - target_head_y(pid))
	var out := {"head": {"ok": herr <= float(p.head.r), "err_m": herr}}
	var all_ok: bool = out.head.ok
	for side in ["left", "right"]:
		var t := target_hand(pid, side, mirrored); var h: Dictionary = rd[side]
		var e: float = (h.pos as Vector3).distance_to(t.pos)
		var fd: float = (h.fingers as Vector3).dot(t.fingers); var td: float = (h.thumb as Vector3).dot(t.thumb)
		var c := {"pos_ok": e <= t.r, "err_m": e, "fing_ok": fd >= t.cos, "fing_deg": rad_to_deg(acos(clampf(fd, -1, 1))),
			"thumb_ok": td >= t.cos, "thumb_deg": rad_to_deg(acos(clampf(td, -1, 1)))}
		c.ok = c.pos_ok and c.fing_ok and c.thumb_ok
		out[side] = c; all_ok = all_ok and c.ok
	out.ok = all_ok
	return out

func matches(rd: Dictionary, pid: String, mirrored: bool) -> bool:
	var p: Dictionary = def.poses[pid]
	if absf(float(rd.head_y) - target_head_y(pid)) > float(p.head.r): return false
	for side in ["left", "right"]:
		var t := target_hand(pid, side, mirrored); var h: Dictionary = rd[side]
		if (h.pos as Vector3).distance_squared_to(t.pos) > t.r * t.r: return false
		if (h.fingers as Vector3).dot(t.fingers) < t.cos or (h.thumb as Vector3).dot(t.thumb) < t.cos: return false
	return true

## (7A tentacles, t7a-tentacles-1115) ONE hand of pose `pid` on its own (no head, the other hand ignored): the water
## tentacle cast is the Wall gesture done with the right, the left OR both hands [Zeke 22:25]. r_k loosens the radius only.
func hand_matches(rd: Dictionary, pid: String, side: String, r_k := 1.0) -> bool:
	if not def.get("poses", {}).has(pid) or not rd.has(side): return false
	var t := target_hand(pid, side, false); var h: Dictionary = rd[side]
	var r: float = float(t.r) * r_k
	if (h.pos as Vector3).distance_squared_to(t.pos) > r * r: return false
	return (h.fingers as Vector3).dot(t.fingers) >= float(t.cos) and (h.thumb as Vector3).dot(t.thumb) >= float(t.cos)

## does step `step` of a set match: → [] no, [mirrored] yes
func _step_match(rd: Dictionary, step: Dictionary, sid := "") -> Array:
	var m := step_mode(sid, step)
	if m != "mirrored" and matches(rd, step.pose, false): return [false]
	if m != "normal" and matches(rd, step.pose, true): return [true]
	return []

## (7A) the match mode a step really uses: MIRROR_ALL turns "normal" into "any" for every set but the one-sided Holds
func step_mode(sid: String, step: Dictionary) -> String:
	var m := str(step.get("match", "any"))
	if MIRROR_ALL and m == "normal" and not sid.begins_with("hold_"): return "any"
	return m

## (7A) a set's base → finish window with the LUMEN scale (0 stays 0 = a one-pose set)
func window_of(sid: String) -> float:
	return float(def.get("sets", {}).get(sid, {}).get("window_s", 0.0)) * WINDOW_SCALE

## (7A) is this pose still held, loosely (k × the radius, + extra degrees of cone)? The KEEP test for Hold/Flick/Dash: a held rock
## stays held while the hands stay roughly in the pose and is THROWN the moment they leave it (Zeke 22:04 throw-release).
func matches_loose(rd: Dictionary, pid: String, mirrored: bool, k := 1.8, extra_deg := 25.0, only_side := "") -> bool:
	var p: Dictionary = def.poses[pid]
	if absf(float(rd.head_y) - target_head_y(pid)) > float(p.head.r) * k: return false
	for side in (["left", "right"] if only_side == "" else [only_side]):
		var t := target_hand(pid, side, mirrored); var h: Dictionary = rd[side]
		var rr: float = float(t.r) * k
		if (h.pos as Vector3).distance_squared_to(t.pos) > rr * rr: return false
		if extra_deg >= 180.0: continue                                  # place only
		var c := cos(deg_to_rad(minf(float(t.cone_deg) + extra_deg, 120.0)))
		if (h.fingers as Vector3).dot(t.fingers) < c: return false
	return true

# ---------------------------------------------------------------- the sets
## one tick: returns the fired moves (0 or 1): [{move, kind, mirrored, lead, grounded_only, t}]
func tick(now: float, head: Transform3D, left: Transform3D, right: Transform3D, floor_y := 0.0) -> Array:
	return tick_read(now, read(head, left, right, floor_y))

func tick_read(now: float, rd: Dictionary) -> Array:
	last_frame = rd
	var fired := []
	var structure_armed := false
	if dash_guard:
		for sid in order:
			if str(def.sets[sid].get("kind", "")) == "structure" and int(state[sid].idx) > 0: structure_armed = true
	for sid in order:
		var s: Dictionary = def.sets[sid]; var st: Dictionary = state[sid]
		var seq: Array = s.seq
		# leave-to-repeat: the pose that last advanced this set must stop matching first (checked every tick, cooldown or not)
		if not st.must_leave.is_empty():
			if matches(rd, st.must_leave[0], st.must_leave[1]):
				if int(st.idx) == 1 and hold_refresh.has(sid) and fired.is_empty(): st.prev_t = now   # (firegest-1121) Base still held
				continue
			st.must_leave = []
		if not fired.is_empty(): continue                      # one move per tick: the first in the order won
		if now < float(st.cool_until): continue
		var win := window_of(sid)
		if int(st.idx) > 0 and win > 0.0 and now - float(st.prev_t) > win: st.idx = 0
		if dash_guard and sid == "dash" and structure_armed: continue
		var m := _step_match(rd, seq[int(st.idx)], sid)
		if dwell_on and DWELL_S.has(sid) and int(st.idx) == 0:                # (tf7c) held, not passed through
			if m.is_empty(): st.dwell_t = -1.0
			else:
				if float(st.get("dwell_t", -1.0)) < 0.0: st.dwell_t = now
				if now - float(st.dwell_t) < float(DWELL_S[sid]) - 1e-6: continue
				st.dwell_t = -1.0
		if m.is_empty(): continue
		var mir: bool = m[0]
		st.must_leave = [seq[int(st.idx)].pose, mir]
		st.prev_t = now
		if int(st.idx) == 0 or step_mode(sid, seq[int(st.idx)]) != "normal": st.mir = mir
		st.idx = int(st.idx) + 1
		if int(st.idx) >= seq.size():
			st.idx = 0; st.cool_until = now + float(s.get("cooldown_s", 0.0))
			fired.append({"move": sid, "kind": str(s.get("kind", "modifier")), "mirrored": st.mir, "lead": "left" if st.mir else "right",
				"grounded_only": bool(s.get("grounded_only", false)), "t": now})
			if bool(def.get("reset_others_on_complete", true)):
				for o in order:
					if o != sid: state[o].idx = 0
	return fired

## progress per set for the practice panel: {set id: {idx, of, cooling}}
func progress(now: float) -> Dictionary:
	var out := {}
	for sid in order:
		out[sid] = {"idx": int(state[sid].idx), "of": (def.sets[sid].seq as Array).size(), "cooling": now < float(state[sid].cool_until)}
	return out
