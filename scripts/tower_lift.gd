extends RefCounted
## LUMEN TOWER's EXPRESS ELEVATOR — the PURE rules (tower2-1105, Zeke 11-05: "a fancy elevator … for now it only goes Lobby ↔
## Roof … doors open/close like a real one (timing, chime, re-open if blocked) … server-authoritative car, everyone inside rides
## together … keep it real, but this world is a bit more advanced, so ~20–30 s").
## The SERVER owns one state dictionary (lift_net.gd steps it and sends it on every change); every peer derives the car's height,
## speed and the doors' opening from that state + the server clock, so nothing streams while it rides.
##
## RIDE PROFILE — ONE constant sets it: RIDE_S (the lobby → roof time). The velocity ramps with a raised cosine over RAMP_S at each
## end (acceleration = a sine: it starts and ends at zero, so there's no step in acceleration — the "jerk-limited" S-curve of a real
## traction lift), cruising at V = D / (RIDE_S − RAMP_S) in between. For the roof at 854.9 m that is 45.0 m/s cruise (162 km/h —
## ~2.2× the record Shanghai Tower car's 20.5 m/s). Peak acceleration = V·π / (2·RAMP_S) ≈ 11.8 m/s².
## ⚠ Honest physics: a REAL lift keeps acceleration ≈ 1–1.5 m/s²; at 1.5 m/s² the shortest possible 855 m trip is 2·√(D/a) ≈ 48 s.
## ~25 s over 855 m NEEDS ≥ 4·D/T² ≈ 5.5 m/s² (a bang-bang profile) whatever the shape — so "~25 s" and "real accel" can't both hold;
## Zeke's stated number (~25 s) wins and the "more advanced world" carries the rest. In VR it's a moving floor (no felt g), so the
## only comfort lever is visual: smooth start/stop (no step in acceleration), no camera shake, nothing snaps.
const RIDE_S := 25.0                 ## ★ THE ride time, lobby ↔ roof (s) — change this one number to retune the ride
const RAMP_S := 6.0                  ## s of speeding up (and of slowing down) at each end
const OPEN_S := 1.6                  ## s doors take to open (a real high-speed car: ~1.5–2 s)
const CLOSE_S := 2.4                 ## s to close (closing is slower than opening — the kinetic-energy limit on doors)
const HOLD_S := 5.0                  ## s doors stay open after a stop / a call (dwell), then close by themselves
const HURRY_S := 1.2                 ## s doors stay open at least, when someone presses a floor (or ⟩|⟨) inside
const FLOORS := ["L", "R"]           ## the two stops in service: 0 = the lobby, 1 = the roof

## a fresh state: parked at the lobby, doors shut
static func new_state() -> Dictionary:
	return {"floor": 0, "to": 0, "t0": 0.0, "moving": false, "door": "closed", "dt0": 0.0, "f0": 0.0, "want": -1,
		"hold": HOLD_S, "chime": 0, "rev": 0}

## cruise speed (m/s) for a run of d metres
static func cruise(d: float) -> float:
	return d / (RIDE_S - RAMP_S)

## distance covered t s into a run of d metres (0 … d) — raised-cosine ramps, constant cruise
static func dist(d: float, t: float) -> float:
	var v := cruise(d)
	t = clampf(t, 0.0, RIDE_S)
	var s_ramp := v * RAMP_S * 0.5
	if t < RAMP_S: return v * 0.5 * (t - RAMP_S / PI * sin(PI * t / RAMP_S))
	if t <= RIDE_S - RAMP_S: return s_ramp + v * (t - RAMP_S)
	return d - dist(d, RIDE_S - t)

static func speed(d: float, t: float) -> float:
	var v := cruise(d)
	if t <= 0.0 or t >= RIDE_S: return 0.0
	if t < RAMP_S: return v * 0.5 * (1.0 - cos(PI * t / RAMP_S))
	if t > RIDE_S - RAMP_S: return speed(d, RIDE_S - t)
	return v

static func accel(d: float, t: float) -> float:
	var v := cruise(d)
	if t <= 0.0 or t >= RIDE_S: return 0.0
	if t < RAMP_S: return v * 0.5 * PI / RAMP_S * sin(PI * t / RAMP_S)
	if t > RIDE_S - RAMP_S: return -accel(d, RIDE_S - t)
	return 0.0

## the car's floor height now (ys = [lobby y, roof y])
static func car_y(st: Dictionary, now: float, ys: Array) -> float:
	if not st.moving: return float(ys[int(st.floor)])
	var a: float = ys[int(st.floor)]; var b: float = ys[int(st.to)]
	return a + signf(b - a) * dist(absf(b - a), now - float(st.t0))

## signed vertical speed now (m/s)
static func car_v(st: Dictionary, now: float, ys: Array) -> float:
	if not st.moving: return 0.0
	var a: float = ys[int(st.floor)]; var b: float = ys[int(st.to)]
	return signf(b - a) * speed(absf(b - a), now - float(st.t0))

## how open the doors are, 0 (shut) … 1 (open)
static func door_frac(st: Dictionary, now: float) -> float:
	var e := now - float(st.dt0)
	match String(st.door):
		"opening": return clampf(float(st.f0) + e / OPEN_S, 0.0, 1.0)
		"open": return 1.0
		"closing": return clampf(float(st.f0) - e / CLOSE_S, 0.0, 1.0)
	return 0.0

static func _door(st: Dictionary, phase: String, now: float) -> void:
	st.f0 = door_frac(st, now); st.door = phase; st.dt0 = now

## a button: "call0"/"call1" (the hall call button at the lobby / the roof), "go0"/"go1" (the car's L / R), "open", "close".
## Returns true if it did something (the button lights / a chime).
static func press(st: Dictionary, what: String, now: float) -> bool:
	var f := -1
	if what.begins_with("call") or what.begins_with("go"): f = int(what.right(1))
	if f < 0 and not (what in ["open", "close"]): return false
	if f >= FLOORS.size(): return false
	match what:
		"open":
			if st.moving: return false
			if st.door in ["closing", "closed"]: _door(st, "opening", now); st.hold = HOLD_S; st.rev += 1; return true
			if st.door == "open": st.dt0 = now; st.rev += 1; return true          # holds them open longer
			return false
		"close":
			if st.door == "open": st.hold = minf(float(st.hold), HURRY_S); st.rev += 1; return true
			return false
	if what.begins_with("call"):
		if not st.moving and int(st.floor) == f:                                  # the car is here: open up
			if st.door in ["closing", "closed"]: _door(st, "opening", now); st.hold = HOLD_S; st.rev += 1; return true
			if st.door == "open": st.dt0 = now; st.rev += 1; return true
			return false
		if st.moving and int(st.to) == f: return false                             # already coming
		st.want = f; st.rev += 1; return true
	# a floor button inside the car
	if not st.moving and int(st.floor) == f:
		return press(st, "open", now)
	if st.moving: return false                                                     # (express: one stop per trip)
	st.want = f; st.rev += 1
	if st.door == "open": st.hold = minf(float(st.hold), HURRY_S)
	return true

## one server step. blocked = someone stands in the doorway (the light curtain). Returns the events this step:
## ["chime"] (the arrival chime), ["depart"], ["reopen"]…; st.rev bumps on every change (send it).
static func step(st: Dictionary, now: float, blocked: bool) -> Array:
	var ev := []
	if st.moving and now - float(st.t0) >= RIDE_S:
		st.moving = false; st.floor = st.to; st.want = -1 if int(st.want) == int(st.to) else st.want
		_door(st, "opening", now); st.f0 = 0.0; st.hold = HOLD_S; st.chime = int(st.chime) + 1
		ev.append("arrive"); ev.append("chime")
	match String(st.door):
		"opening":
			if door_frac(st, now) >= 1.0: st.door = "open"; st.dt0 = now; ev.append("open")
		"open":
			if now - float(st.dt0) >= float(st.hold) and not blocked: _door(st, "closing", now); ev.append("closing")
		"closing":
			if blocked: _door(st, "opening", now); st.hold = HOLD_S; ev.append("reopen")
			elif door_frac(st, now) <= 0.0: st.door = "closed"; st.dt0 = now; st.f0 = 0.0; ev.append("closed")
		"closed":
			if not st.moving and int(st.want) >= 0:
				if int(st.want) != int(st.floor):
					st.to = st.want; st.want = -1; st.moving = true; st.t0 = now; ev.append("depart")
				else:
					st.want = -1; _door(st, "opening", now); st.hold = HOLD_S; ev.append("opening")
	if not ev.is_empty(): st.rev = int(st.rev) + 1
	return ev
