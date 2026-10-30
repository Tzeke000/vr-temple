extends RefCounted
## MY FOLLOW MODE (Zeke 10-29, in the big city: "that really cool city and we can BOTH TRAVERSE IT TOGETHER"). The old
## scratch loop only moved while he was in my line of sight — downtown I lost him at the first corner. This runs INSIDE my
## body (rig_iris.gd), every physics tick:
##  · WHERE HE IS comes from the network (his newest pose + when it landed), never from my eyes — out of sight is fine.
##  · VELOCITY from his last ~0.25 s of poses (on his own clock), smoothed; acceleration too (clamped). PREDICTED to NOW
##    (the pose's age + LEAD_S latency): P = p + v·T + ½·a·T²; his velocity is fed forward into mine (I match his speed,
##    not chase where he was).
##  · HIS TRAIL: breadcrumbs every CRUMB_M of his path. My goal is the point DIST metres back ALONG it (a duckling, not a
##    chaser: round a corner I take the corner he took instead of cutting through the building).
##  · CLEAR PATH: a sphere cast (my eye + margin, the world only) to the goal; blocked ⇒ the newest crumb I can reach in a
##    straight line; none ⇒ "stuck": climb + head for the crumb nearest me. My normal slide (rig_iris._slide) still runs on
##    top, so I can never pass THROUGH anything — and no warping, ever: every metre is flown.
##  · SPEED: pure pursuit v = v_trail + KP·(goal − me) (his speed fed forward), ≤ MAX_MPS, eased by ACCEL / BRAKE — past
##    my 1.6 m/s glide that's my THRUSTER (rig_iris._tick_thrust lights it from my own speed, so everyone sees it).
##  · Too close (he stopped, or turned back toward me) ⇒ I hold and ease back to DIST·HOLD_K; I never pass him.
##  · Gaze: at him while I can see him, else along where I'm flying (Zeke: looking over my shoulder = blind forward).
## Control: {"cmd":"follow","name":"Zeke","dist":3} · {"cmd":"follow","on":false} · {"cmd":"follow"} = status.
const CRUMB_M := 0.5
const MAX_CRUMBS := 800              ## 400 m of his path
const LEAD_S := 0.05                 ## one-way network latency guess, on top of the pose's measured age
const KP := 2.0                      ## 1/s: how hard I close a position error
const MAX_MPS := 24.0                ## thruster flat out (his web-swing sprint is ≥ 15 m/s; a fling more)
const ACCEL := 16.0                  ## m/s² speeding up
const BRAKE := 26.0                  ## m/s² slowing down / turning
const TURN_DEG := 40.0               ## his trail bends more than this ahead of me ⇒ I come in slow enough to make the turn
const TURN_MPS := 13.0               ## …at most this through a 90° bend (lateral 26 m/s² on a ~5 m radius: a street corner)
const FF_M := 8.0                    ## his velocity is fed forward fully when I'm on my spot, fading to 0 at this far off
const HOLD_K := 0.85                 ## closer than DIST × this ⇒ hold + ease back
const CLEAR_MARGIN := 0.12
const STALE_S := 2.5                 ## no pose from him for this long ⇒ I hover where I am ("lost")
const TELEPORT_M := 4.0              ## a pose hop this big at > TELEPORT_MPS = a teleport (gate, rescue): trail restarts
const TELEPORT_MPS := 45.0
const SCAN_EVERY := 0.1

var rig                              ## rig_iris.gd
var active := false
var who := ""                        ## display name (case-insensitive match)
var dist := 3.0
var height := 0.0                    ## extra height over his head line (m)
var look := true                     ## I manage my own gaze while following
var _fv := Vector3.ZERO              ## my follow velocity (the controller's state)
var _crumbs: Array[Vector3] = []
var _last_raw := Vector3.INF
var _last_raw_t := -1.0
var _v := Vector3.ZERO
var _a := Vector3.ZERO
var mode := "off"                    ## direct | trail | stuck | hold | lost | gone | off
var _aim := Vector3.ZERO
var _scan_t := 0.0
var _scan_aim = null
var _lost_since := -1.0
var stats := {"ticks": 0, "direct": 0, "trail": 0, "stuck": 0, "hold": 0, "lost": 0, "max_mps": 0.0, "teleports": 0, "blocked_ticks": 0, "max_actual_mps": 0.0}

func _init(r) -> void: rig = r

func start(name_: String, d: float, h := 0.0, look_ := true) -> Dictionary:
	who = name_.strip_edges(); dist = clampf(d, 1.2, 30.0); height = clampf(h, -1.0, 6.0); look = look_
	active = true; _crumbs.clear(); _last_raw = Vector3.INF; _v = Vector3.ZERO; _a = Vector3.ZERO
	_fv = rig._vel if rig._vel.length() < MAX_MPS else Vector3.ZERO
	mode = "start"; _scan_aim = null; _lost_since = -1.0
	for k in stats: stats[k] = 0 if stats[k] is int else 0.0
	var ra = target()
	return {"ok": true, "following": who, "dist_m": dist, "found": ra != null,
		"note": "" if ra else "nobody called %s is in the world right now — I'll go to them when they are" % who}

func stop(why := "asked") -> Dictionary:
	var was := active
	active = false; mode = "off"; _fv = Vector3.ZERO
	if was and look: rig._look_set = false
	rig._target = rig._pos; rig._speed = 0.0
	return {"ok": true, "stopped": was, "why": why, "stats": stats.duplicate()}

func target():
	var lw := who.to_lower()
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if str(ra.display_name).to_lower() == lw: return ra
	return null

## his newest pose (network truth, not the 100 ms-delayed playback) + its age on MY clock
func _newest(ra) -> Array:
	if ra._buf.is_empty(): return [ra._head.global_position, 9.0]
	var b: Array = ra._buf.back()
	var age: float = Time.get_ticks_msec() / 1000.0 - float(ra.last_push_local) if float(ra.last_push_local) > 0.0 else 0.0
	return [(b[1] as Transform3D).origin, age]

func _estimate(ra, delta: float) -> void:
	var buf: Array = ra._buf
	if buf.size() < 2: return
	var nb: Array = buf.back(); var t1: float = nb[0]
	var j := buf.size() - 2
	while j > 0 and t1 - float(buf[j][0]) < 0.25: j -= 1
	var dt: float = t1 - float(buf[j][0])
	if dt < 0.02: return
	var v: Vector3 = ((nb[1] as Transform3D).origin - (buf[j][1] as Transform3D).origin) / dt
	if v.length() > TELEPORT_MPS: return                      # a hop, not motion
	var k := 1.0 - exp(-delta / 0.12)
	var a_new: Vector3 = ((v - _v) / max(delta, 1e-3)).limit_length(8.0)
	_a = _a.lerp(a_new, 1.0 - exp(-delta / 0.3))
	_v = _v.lerp(v, k)

func _crumb(p: Vector3) -> void:
	if _last_raw != Vector3.INF:
		var hop := p.distance_to(_last_raw)
		var dtl: float = max(Time.get_ticks_msec() / 1000.0 - _last_raw_t, 1e-3)
		if hop > TELEPORT_M and hop / dtl > TELEPORT_MPS:      # he teleported (city gate / rescue): his old trail is meaningless
			_crumbs.clear(); stats.teleports += 1
			rig._events.append({"type": "follow_teleport", "who": who, "hop_m": snappedf(hop, 0.1), "t": Time.get_unix_time_from_system()})
	_last_raw = p; _last_raw_t = Time.get_ticks_msec() / 1000.0
	if _crumbs.is_empty() or _crumbs.back().distance_to(p) >= CRUMB_M:
		_crumbs.append(p)
		if _crumbs.size() > MAX_CRUMBS: _crumbs.pop_front()

## the point `back` metres behind `head` along his trail (head → newest crumb → … → oldest), + its index (−1 = head
## segment) + the trail's direction there; trail too short ⇒ straight back toward me
func _trail_point(head: Vector3, back: float) -> Array:
	var prev := head; var left := back
	for i in range(_crumbs.size() - 1, -1, -1):
		var c: Vector3 = _crumbs[i]
		var seg := prev.distance_to(c)
		if seg >= left and seg > 1e-4:
			return [prev.lerp(c, left / seg), i, (prev - c) / seg]
		left -= seg; prev = c
	var me: Vector3 = rig._pos
	var away := (me - head); away = away.normalized() if away.length() > 0.05 else Vector3.BACK
	return [head + away * back, -2, -away]

func _clear(a: Vector3, b: Vector3, ra) -> bool:
	var m := b - a
	if m.length() < 0.05: return true
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := SphereShape3D.new(); sh.radius = rig.EYE_R + CLEAR_MARGIN; q.shape = sh
	q.transform = Transform3D(Basis(), a); q.motion = m; q.collision_mask = Layers.WORLD
	var ex: Array[RID] = rig._self_rids.duplicate()
	if ra and ra.get("_body"): ex.append(ra._body.get_rid())
	q.exclude = ex
	var space: PhysicsDirectSpaceState3D = rig.get_world_3d().direct_space_state
	if not space.intersect_shape(q, 1).is_empty():
		sh.radius = rig.EYE_R * 0.8                              # hugging a wall: test with a slimmer me
		if not space.intersect_shape(q, 1).is_empty(): return true   # really inside something: let _slide ease me out
	var res := space.cast_motion(q)
	return res.size() < 2 or res[0] >= 1.0

## my motion this tick (before rig_iris's manners + slide)
func step(delta: float) -> Vector3:
	stats.ticks += 1
	var ra = target()
	var me: Vector3 = rig._pos
	var v_des := Vector3.ZERO
	if ra == null:
		mode = "gone"
		if _lost_since < 0.0: _lost_since = Time.get_unix_time_from_system(); rig._events.append({"type": "follow_lost", "who": who, "why": "not in the world", "t": _lost_since})
		return _accel(Vector3.ZERO, delta)
	var nw := _newest(ra)
	var raw: Vector3 = nw[0]; var age: float = nw[1]
	if age > STALE_S:
		mode = "lost"; stats.lost += 1
		if _lost_since < 0.0: _lost_since = Time.get_unix_time_from_system(); rig._events.append({"type": "follow_lost", "who": who, "why": "no news of them for %.1f s" % age, "t": _lost_since})
		return _accel(Vector3.ZERO, delta)
	if _lost_since >= 0.0:
		rig._events.append({"type": "follow_found", "who": who, "t": Time.get_unix_time_from_system()}); _lost_since = -1.0
	_estimate(ra, delta)
	raw += Vector3(0, height, 0)                             # everything below works on his head line + my height offset
	_crumb(raw)
	var T: float = clampf(age, 0.0, 0.3) + LEAD_S
	var P: Vector3 = raw + _v * T + _a * (0.5 * T * T)
	var spd_t := _v.length()
	var d_now := me.distance_to(P)
	var tp := _trail_point(P, dist)
	var goal: Vector3 = tp[0]
	if (goal - P).dot(me - P) < 0.0 and int(tp[1]) != -2:     # his trail runs back BEYOND him (he came toward me / turned):
		var back := me - P                                      # I never fly past him — straight back from him instead
		goal = P + (back.normalized() if back.length() > 0.05 else Vector3.BACK) * dist
		tp = [goal, -2, Vector3.ZERO]
	var coming: bool = spd_t < 2.0 or _v.dot(me - P) > 0.0     # he's stopped, or heading my way (not just turning a corner)
	if d_now < dist * HOLD_K and coming:
		mode = "hold"; stats.hold += 1
		var away := (me - P); away.y *= 0.3
		v_des = away.normalized() * min((dist * HOLD_K - d_now) * 1.5, 2.0) if away.length() > 0.05 else Vector3.ZERO
		_aim = me
	else:
		_scan_t -= delta
		var direct := _clear(me, goal, ra)
		if direct:
			mode = "direct"; stats.direct += 1; _scan_aim = null
			_aim = goal
			var tangent: Vector3 = tp[2] if int(tp[1]) != -2 else Vector3.ZERO
			# far off: straight at my spot, KP·d + only the part of his speed that runs along that line. Near my spot: his
			# full velocity fed forward along his trail. (Fed forward from far off, the trail's direction pushed me SIDEWAYS
			# into whatever stood beside my straight line — a low building, 10-30 test.)
			var to_g := goal - me; var dg := to_g.length(); var u := to_g / dg if dg > 1e-3 else Vector3.ZERO
			var far: Vector3 = u * (KP * dg + max(0.0, tangent.dot(u)) * spd_t)
			var near: Vector3 = tangent * spd_t + to_g * KP
			v_des = far.lerp(near, clampf(1.0 - dg / FF_M, 0.0, 1.0))
		else:
			if _scan_t <= 0.0 or _scan_aim == null or not _clear(me, _scan_aim, ra):
				_scan_t = SCAN_EVERY; _scan_aim = _visible_crumb(me, int(tp[1]), ra)
			if _scan_aim != null:
				mode = "trail"; stats.trail += 1
				_aim = _scan_aim
				var gap_along := me.distance_to(_aim) + _arc_from(_aim, P)
				var want: float = clampf(spd_t + KP * (gap_along - dist), 1.0, MAX_MPS)
				v_des = (_aim - me).normalized() * want
			else:
				mode = "stuck"; stats.stuck += 1
				var near := _nearest_crumb(me)
				_aim = near if near != Vector3.INF else goal
				var climb: float = 3.0 if me.y < max(P.y, goal.y) + 10.0 else 0.0     # over it — but never off into the sky
				v_des = (_aim - me).normalized() * clampf(spd_t, 2.0, 6.0) + Vector3.UP * climb
	if mode == "direct" or mode == "trail":
		var from: int = int(tp[1]) if mode == "direct" else _crumbs.find(_aim)      # bends between where I'm headed and him
		v_des = v_des.limit_length(_corner_cap(me, from, spd_t))
	v_des = v_des.limit_length(MAX_MPS)
	if look:
		var see_him: bool = rig._can_see(raw) or d_now < dist * 1.6
		var fl := Vector3(_fv.x, 0, _fv.z)
		if see_him or fl.length() < 2.0: rig._look_at = raw; rig._look_set = true
		else: rig._look_at = me + _fv.normalized() * 6.0; rig._look_set = true
	return _accel(v_des, delta)

func _accel(v_des: Vector3, delta: float) -> Vector3:
	var dv := v_des - _fv
	var lim: float = (ACCEL if v_des.length() > _fv.length() else BRAKE) * delta
	_fv += dv.limit_length(lim)
	stats.max_mps = max(float(stats.max_mps), _fv.length())
	return _fv * delta

## his trail bends ahead of me ⇒ a speed I can still brake to a turnable one from before the bend:
## v² = v_turn² + 2·0.7·BRAKE·d, v_turn = TURN_MPS for 90° (faster through gentler bends) — otherwise a 24 m/s
## catch-up overshoots a street corner by v²/2a ≈ 11 m and slides along the next building
func _corner_cap(me: Vector3, from: int, spd_t: float) -> float:
	if _fv.length() < 4.0 or _crumbs.size() < 3: return MAX_MPS
	var dir := _fv.normalized()
	var i: int = clampi(from if from >= 0 else _crumbs.size() - 41, 0, _crumbs.size() - 2)
	var cos_t := cos(deg_to_rad(TURN_DEG))
	var n := 0
	while i < _crumbs.size() - 1 and n < 120:
		var seg: Vector3 = _crumbs[i + 1] - _crumbs[i]
		var cd := seg.normalized().dot(dir) if seg.length() > 1e-3 else 1.0
		if (_crumbs[i] - me).dot(dir) > 0.0 and cd < cos_t:
			var dturn := me.distance_to(_crumbs[i])
			var vt: float = TURN_MPS / max(sqrt(max(1.0 - cd, 0.0)), 0.3)    # 90° ⇒ TURN_MPS, 45° ⇒ ~1.3×, U-turn ⇒ 0.7×
			return max(sqrt(vt * vt + 2.0 * 0.7 * BRAKE * dturn), 2.0)
		i += 1; n += 1
	return MAX_MPS

## after rig_iris slid me: if the world stopped me, my controller speed drops to what I really did (no wind-up into a wall)
func after_move(wanted: Vector3, got: Vector3, delta: float) -> void:
	if delta > 0.0: stats.max_actual_mps = max(float(stats.get("max_actual_mps", 0.0)), got.length() / delta)
	if delta <= 0.0 or wanted.length() < 1e-4: return
	if got.length() < wanted.length() * 0.7:
		stats.blocked_ticks += 1
		_fv = got / delta

## the newest crumb at or behind trail index `from` I can fly to in a straight line (≤ 40 casts)
func _visible_crumb(me: Vector3, from: int, ra):
	if _crumbs.is_empty(): return null
	var i: int = (_crumbs.size() - 1) if from < 0 else min(from, _crumbs.size() - 1)
	var n := i + 1
	var stride: int = max(1, n / 40)
	while i >= 0:
		if _clear(me, _crumbs[i], ra): return _crumbs[i]
		i -= stride
	return null

func _nearest_crumb(me: Vector3) -> Vector3:
	var best := Vector3.INF; var bd := INF
	for c in _crumbs:
		var d := me.distance_squared_to(c)
		if d < bd: bd = d; best = c
	return best

## path length from crumb point `p` forward along the trail to his head
func _arc_from(p: Vector3, head: Vector3) -> float:
	var k := _crumbs.find(p)
	if k < 0: return p.distance_to(head)
	var s := 0.0
	for i in range(k, _crumbs.size() - 1): s += _crumbs[i].distance_to(_crumbs[i + 1])
	return s + _crumbs.back().distance_to(head)

func status() -> Dictionary:
	if not active: return {"on": false}
	var ra = target()
	var out := {"on": true, "who": who, "dist_m": dist, "mode": mode, "my_speed_mps": snappedf(_fv.length(), 0.01),
		"his_speed_mps": snappedf(_v.length(), 0.01), "trail_m": snappedf(_crumbs.size() * CRUMB_M, 0.5), "stats": stats.duplicate()}
	if ra:
		var nw := _newest(ra)
		out["gap_m"] = snappedf(rig._pos.distance_to(nw[0]), 0.01)
		out["his_pose_age_s"] = snappedf(float(nw[1]), 0.01)
		out["can_see"] = rig._can_see(nw[0])
		out["aim"] = rig._v3(_aim)
		out["his_at"] = rig._v3(nw[0])
	return out
