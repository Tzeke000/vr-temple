extends RefCounted
## CO-OP GRAB, STEP 2 (coopgrab-1103; research/coop_grab_design_2026-11-03.md §3.2): the force each HAND puts on a prop that
## two or more players hold. The server is the one integrator; every hand is a force-limited input applied AT ITS GRIP POINT,
## so hands at both ends of a plank turn it, and forces add up against the weight (four people lift what one can't).
## Pure math (no engine state, no autoloads) — props.gd runs it every server tick, harness/probes/coop_drive_ab.gd A/Bs it
## against N Generic6DOF anchors (the hand joint's way) on the same scenes.
##   · per hand: a STABLE PD (Tan, Liu & Turk 2011, "Stable Proportional-Derivative Controllers") — the acceleration an
##     IMPLICIT spring-damper step would give, so a stiff gain at the 90 Hz tick can't overshoot into a buzz the way an explicit
##     k·x − c·v does (ω·dt ≈ 1 at 15 Hz). Mass share m_i = min(m/N, the body's effective mass at that grip along the error):
##     a light end of a long thing gets the gain IT can take — the hands on a plank's ends don't over-turn it between them
##   · gravity: a feed-forward m/N·g per hand (applied at its grip), then |F_i| ≤ that hand's strength — the LIFT FIRST: the
##     catch-up gets only what's left of the strength (a tug pulling sideways doesn't drop the thing, probe scene "tug": the
##     box sank 0.33 m when one limit_length clipped both). Gravity acts once on the body: it lifts only if Σ strength ≥ m·g
##   · wrist: an angular stable PD toward the hand's orientation, the inertia shared 1/N, ≤ strength × WRIST_M. With the grips
##     SPREAD (≥ SPREAD_M apart) the spread sets pitch + yaw — two people at a plank's ends tilt it by lifting one end, not by
##     twisting their wrists (probe "tilt": full wrists held a 29° tilt to 4°) — so the wrists only hold the ROLL about the
##     line between the grips
##   · guards: Σ|F|/m ≤ MAX_ACC; a limp hand (stale pose) pushes nothing
const HZ := 10.0                ## linear catch-up (the probe's pick: see coop_drive_ab.gd's RESULT table in the commit)
const ZETA := 1.0
const ROT_HZ := 6.0
const WRIST_M := 0.12           ## = prop.gd's: torque limit = force limit × this lever
const MAX_ACC := 60.0           ## m/s²: all the hands together never accelerate it harder than this
const SPREAD_M := 0.15          ## grips at least this far apart ⇒ the wrists hold only the roll about the line between them

## the implicit-step acceleration for a point at offset x, velocity v (both relative to its target)
static func spd(x: Vector3, v: Vector3, w: float, z: float, dt: float) -> Vector3:
	return (-w * w * x - (dt * w * w + 2.0 * z * w) * v) / (1.0 + dt * dt * w * w + 2.0 * z * w * dt)

## the body's effective mass at offset r from its centre of mass, pushed along n
static func eff_mass(m: float, inv_i: Basis, r: Vector3, n: Vector3) -> float:
	var rn := r.cross(n)
	return 1.0 / (1.0 / m + (inv_i * rn).dot(rn))

static func rotvec(b: Basis) -> Vector3:
	var q := b.get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var s := Vector3(q.x, q.y, q.z)
	var sl := s.length()
	if sl < 1e-7: return Vector3.ZERO
	return s / sl * (2.0 * atan2(sl, q.w))

## grips: [{gl: Transform3D (the hand in the prop's frame, fixed at the grab), H: Transform3D (the hand now, world),
##          vh: Vector3, wh: Vector3 (the hand's velocities), sn: float (N, this hand's strength), limp: bool,
##          lift: float (optional, default 1 — 0 = no weight feed-forward: props.gd's lift gate, a thing too heavy for these hands)}]
## → [[F_i (world, applied at p_i)], [p_i (world grip points)], [τ_i], [strain_i 0..1]]
static func drive(m: float, xf: Transform3D, com: Vector3, v: Vector3, w: Vector3, inv_i: Basis, grav: Vector3, grips: Array, dt: float,
		hz := HZ, rot_hz := ROT_HZ) -> Array:
	var n := float(maxi(grips.size(), 1))
	var wl := TAU * hz; var wr := TAU * rot_hz
	var I: Basis = inv_i.inverse() if absf(inv_i.determinant()) > 1e-12 else Basis()
	var fs := []; var ps := []; var ts := []; var ss := []
	var fsum := Vector3.ZERO
	var axis := Vector3.ZERO                                     # the grips' spread (the two farthest apart), for the wrists
	if grips.size() >= 2:
		var best := 0.0
		for i in grips.size():
			for j in range(i + 1, grips.size()):
				var d: Vector3 = xf * (grips[j].gl as Transform3D).origin - xf * (grips[i].gl as Transform3D).origin
				if d.length() > best: best = d.length(); axis = d
		axis = axis.normalized() if best >= SPREAD_M else Vector3.ZERO
	for g in grips:
		var gl: Transform3D = g.gl; var H: Transform3D = g.H
		var gp: Vector3 = xf * gl.origin                         # where this hand's grip is on the prop now
		ps.append(gp)
		if g.get("limp", false) or float(g.sn) <= 0.0:
			fs.append(Vector3.ZERO); ts.append(Vector3.ZERO); ss.append(0.0); continue
		var r: Vector3 = gp - com
		var x: Vector3 = gp - H.origin
		var lifts := float(g.get("lift", 1.0))
		if lifts <= 0.0 and x.y < 0.0: x.y = 0.0               # too heavy for these hands: they don't pull it UP toward them (that
		# only turned it on the floor, and after a drop it floated back up 18 cm — mp/coop4 CO7); sideways, down and braking stay
		var vrel: Vector3 = v + w.cross(r) - (g.vh as Vector3)
		var ff: Vector3 = -(m / n) * grav * lifts
		var pd: Vector3 = _pd(m / n, m, inv_i, r, spd(x, vrel, wl, ZETA, dt), x, vrel)
		var sn: float = g.sn
		var raw := (ff + pd).length()
		var f: Vector3 = _cap_after(ff, pd, sn)
		if lifts <= 0.0:                                        # too heavy: BRAKING first (a drop is lowered), the pull gets what's left
			var br: Vector3 = _pd(m / n, m, inv_i, r, spd(Vector3.ZERO, vrel, wl, ZETA, dt), x, vrel)
			f = _cap_after(br, pd - br, sn)
		# wrist: toward the hand's orientation (hand × grip⁻¹ = where the hand wants the prop's basis)
		var want: Basis = H.basis.orthonormalized() * gl.basis.orthonormalized().inverse()
		var werr: Vector3 = rotvec(xf.basis.orthonormalized() * want.inverse())       # how far the prop is turned PAST it
		var wrel: Vector3 = w - (g.wh as Vector3)
		if axis != Vector3.ZERO: werr = axis * werr.dot(axis); wrel = axis * wrel.dot(axis)    # the spread sets the rest
		var alpha: Vector3 = spd(werr, wrel, wr, ZETA, dt)
		var tau: Vector3 = (I * alpha) / n
		var tmax: float = sn * WRIST_M
		var traw := tau.length()
		tau = tau.limit_length(tmax)
		fs.append(f); ts.append(tau)
		ss.append(clampf(maxf(raw / maxf(sn, 1.0), traw / maxf(tmax, 0.01)), 0.0, 1.0))
		fsum += f
	var a := fsum.length() / maxf(m, 0.01)
	if a > MAX_ACC:                                              # all hands together: no harder than MAX_ACC
		var k := MAX_ACC / a
		for i in fs.size(): fs[i] = (fs[i] as Vector3) * k
	return [fs, ps, ts, ss]

## the mass share times the stable-PD acceleration `a`: min(share, the SMALLEST effective mass at this grip — the one across
## the radius from the centre of mass, where a push turns the body). It used to be the effective mass along the error's own
## direction: a SQUEEZE (hands closer together than their grips — the error mostly along the radius, where the effective mass
## is the whole m) then got share m/N, and so did the small part of the error that TURNS it — ~3× the gain the rotation takes:
## a 12 kg box gripped 0.3 m apart and squeezed 5 cm spun at 17–20 rad/s (mp/tug, step 3). One scalar keeps F ∥ the error
## (a per-part mass made a pure tug LIFT the probe box 0.13 m); the price: catch-up ALONG the radius is softer (a tug saturates
## anyway; lift / tilt / swing are across it and unchanged).
static func _pd(share: float, m: float, inv_i: Basis, r: Vector3, a: Vector3, x: Vector3, v: Vector3) -> Vector3:
	if r.length() < 0.02:                                        # at the centre of mass: no lever
		var d0: Vector3 = x.normalized() if x.length() > 1e-4 else (v.normalized() if v.length() > 1e-4 else Vector3.UP)
		return minf(share, eff_mass(m, inv_i, r, d0)) * a
	var rh := r.normalized()
	var e1: Vector3 = (rh.cross(Vector3.UP) if absf(rh.dot(Vector3.UP)) < 0.9 else rh.cross(Vector3.RIGHT)).normalized()
	var e2: Vector3 = rh.cross(e1)
	var mi := share
	for n in [e1, e2, (e1 + e2).normalized(), (e1 - e2).normalized()]: mi = minf(mi, eff_mass(m, inv_i, r, n))
	return mi * a

## ff + s·pd with the largest s in [0, 1] that keeps |·| ≤ cap (ff itself clipped to cap first): the lift has priority
static func _cap_after(ff: Vector3, pd: Vector3, cap: float) -> Vector3:
	if (ff + pd).length() <= cap: return ff + pd
	if ff.length() >= cap: return ff.limit_length(cap)
	var a := pd.dot(pd); var b := 2.0 * ff.dot(pd); var c := ff.dot(ff) - cap * cap
	if a < 1e-12: return ff
	var s := (-b + sqrt(maxf(b * b - 4.0 * a * c, 0.0))) / (2.0 * a)
	return ff + pd * clampf(s, 0.0, 1.0)
