class_name PhysSafe
## PHYSICS SOURCE CHECK (nanguard-1124, DK-GF-14 follow-up; BONELAB PhysHand.ApplyForce → IsNanV3 style, spec
## profiles/vr_temple/specs/bonelab_nan_guard_2026-11-24.md §2 N1–N8). EVERY force / torque / impulse / velocity write in scripts/
## goes through here (class guard: harness unit/physsafe_guard_unit.gd). On a non-finite value — or a non-finite INPUT it was built
## from (pass them in `also`) — the push is replaced with NOTHING for this one tick (velocity writes: zero), and the site is named:
##   [physsafe] site=prop.gd:_hold_drive kind=force value=(nan, nan, nan) ×N
## at most once per site per LOG_EVERY_S. Why at the source: Jolt accepts apply_central_force(NaN) silently, the body still READS
## finite until the next step integrates it, so phys_guard's pre-step sweep can't see it — after ONE step the body and every joint
## partner are NaN (blnan probe). And our caps don't stop it: limit_length(NaN) = NaN, limit_length(INF) = NaN, clampf(NaN) = NaN,
## maxf(NaN, ε) = ε (HIDES it). So check BEFORE/AFTER those, never rely on them.
## `b` is untyped on purpose: RigidBody3D and PhysicsDirectBodyState3D (_integrate_forces `st`) share these method names.
const LOG_EVERY_S := 2.0
static var hits := 0                   ## (tests) non-finite values stopped
static var _last := {}                 ## site → [last log time s, suppressed count]
static var log_lines: Array[String] = []   ## (tests) the last few lines printed
const LOG_KEEP := 16

## every input finite? (Vector3 / float / Transform3D / Basis / Quaternion / null = ignored)
static func ok(also: Array) -> bool:
	for a in also:
		match typeof(a):
			TYPE_VECTOR3, TYPE_TRANSFORM3D, TYPE_BASIS, TYPE_QUATERNION, TYPE_VECTOR2:
				if not a.is_finite(): return false
			TYPE_FLOAT:
				if not is_finite(a): return false
	return true

static func _bad(site: String, kind: String, value) -> void:
	hits += 1
	var now := Time.get_ticks_msec() / 1000.0
	var l: Array = _last.get(site, [-1e9, 0])
	if now - float(l[0]) < LOG_EVERY_S:
		l[1] = int(l[1]) + 1; _last[site] = l; return
	var line := "[physsafe] site=%s kind=%s value=%s — applied nothing this tick%s" % [site, kind, str(value),
		(" (×%d more since the last line)" % int(l[1])) if int(l[1]) > 0 else ""]
	print(line)
	log_lines.append(line)
	if log_lines.size() > LOG_KEEP: log_lines.remove_at(0)
	_last[site] = [now, 0]

## an INPUT check (BONELAB PhysHand.SetHand N4: a NaN target leaves the hand where it is): true if every value is finite, else
## false + the rate-limited line. Use it where a hand/anchor TARGET enters a hold, BEFORE it is stored (prev-pose / velocity
## history would carry the NaN into the next ticks) or written into a kinematic anchor (a joint drags its partner NaN with no force call)
static func good(values: Array, site: String, kind := "target") -> bool:
	if ok(values): return true
	_bad(site, kind, values[0] if values.size() == 1 else values)
	return false

## a velocity (or velocity change) to write: itself if it and every `also` input are finite, else ZERO (+ the log line)
static func vel(v: Vector3, site: String, also: Array = []) -> Vector3:
	if v.is_finite() and (also.is_empty() or ok(also)): return v
	_bad(site, "velocity", v)
	return Vector3.ZERO

## a scalar factor (e.g. `angular_velocity *= k`): itself if finite, else 1.0 (no change)
static func factor(k: float, site: String) -> float:
	if is_finite(k): return k
	_bad(site, "factor", k)
	return 1.0

static func force(b, f: Vector3, site: String, also: Array = []) -> void:
	if not (f.is_finite() and (also.is_empty() or ok(also))): _bad(site, "force", f); return
	b.apply_central_force(f)

static func force_at(b, f: Vector3, r: Vector3, site: String, also: Array = []) -> void:
	if not ((f + r).is_finite() and (also.is_empty() or ok(also))): _bad(site, "force", [f, r]); return
	b.apply_force(f, r)

static func torque(b, t: Vector3, site: String, also: Array = []) -> void:
	if not (t.is_finite() and (also.is_empty() or ok(also))): _bad(site, "torque", t); return
	b.apply_torque(t)

static func impulse(b, j: Vector3, site: String, also: Array = []) -> void:
	if not (j.is_finite() and (also.is_empty() or ok(also))): _bad(site, "impulse", j); return
	b.apply_central_impulse(j)

static func impulse_at(b, j: Vector3, r: Vector3, site: String, also: Array = []) -> void:
	if not ((j + r).is_finite() and (also.is_empty() or ok(also))): _bad(site, "impulse", [j, r]); return
	b.apply_impulse(j, r)

static func torque_impulse(b, j: Vector3, site: String, also: Array = []) -> void:
	if not (j.is_finite() and (also.is_empty() or ok(also))): _bad(site, "torque_impulse", j); return
	b.apply_torque_impulse(j)

## SoftBody3D: an impulse on ONE point (cloth) — apply_impulse(point_index, impulse)
static func point_impulse(b, i: int, j: Vector3, site: String, also: Array = []) -> void:
	if not (j.is_finite() and (also.is_empty() or ok(also))): _bad(site, "impulse", j); return
	b.apply_impulse(i, j)
