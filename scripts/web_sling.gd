extends Node
## (no class_name: new global classes need an editor re-import — users preload this file as WebSling)
## WEB SLINGING (Zeke 10-25: "Spider-Man web slinging + its physics") — the rig-agnostic core. One per local player
## (desktop player_flat.gd or VR power_web_vr.gd own one). Two webs (hand 0 = left, 1 = right).
## research → /data/projects/vr_iris/research/superpowers_websling_2026-10-25.md
##
## THE ROPE IS A ONE-SIDED DISTANCE CONSTRAINT on the body's swing point (≈ chest): slack below its length, never
## longer. Each physics step, after gravity + air control:
##   predict p' = p + v·dt; if |p' − anchor| > L: project p' back onto the sphere of radius L, v = (proj − p)/dt, then
##   restore the speed the swing had along the arc (the outward radial part is lost — the rope catching is the only
##   inelastic moment; position projection alone bleeds energy every step). ⇒ a real pendulum: momentum kept, rope exact.
## On the way in: ATTACH_SHORTEN makes the rope a touch shorter than the shot distance ⇒ a small pull on attach (feels
## like the web "grabs"). Reel in/out changes L. Release keeps every bit of velocity + a small fling (RELEASE_*).
## AIM ASSIST: a direct ray first, then rings of rays in a cone, scored toward HIGH points AHEAD (swinging needs an
## anchor above you); never a person (others' bodies are on the WORLD layer) and never a loose prop.

signal attached(hand: int, anchor: Vector3)
signal detached(hand: int)

const RANGE := 55.0               ## m — a shot reaches this far (and the aim assist looks this far)
const MIN_LEN := 1.5
const ATTACH_SHORTEN := 0.94      ## the rope eases to 94 % of the distance it stuck at ⇒ a gentle tug, not a yank…
const MAX_ATTACH_PULL := 2.0      ## m — …never more than 2 m shorter (a long web would launch you)…
const TUG_SPEED := 3.0            ## m/s — …taken in at this rate
const MAX_PULL_IN := 12.0         ## m/s — the most the rope ever pulls you inward in one step (no spikes)
const REEL_SPEED := 9.0           ## m/s reel in (desktop Shift / wheel / VR grip); out is the same
const ZIP_SPEED := 20.0           ## m/s — VR "yank" gesture / desktop double-reel: a quick pull toward the anchor
const SWING_G := 1.15             ## gravity × while a web holds you (a touch heavier = snappier arcs; research §numbers)
const AIR_ACCEL := 4.5            ## m/s² steering (pump) along your input while swinging
const DRAG := 0.004               ## /s air drag on the swing (almost none — momentum is the fun; the cap stops runaway pumping)
const MAX_SPEED := 42.0           ## m/s hard cap
const RELEASE_BOOST := 0.10       ## + this × speed along your travel on release (max 3 m/s)…
const RELEASE_UP := 1.8           ## …and a little hop up (only when you're not already rising fast)
const ASSIST_RINGS := [4.0, 8.0, 13.0, 19.0]      ## cone search (degrees off the aim) when the direct ray misses
const ASSIST_PER_RING := 10
const CLEAR_M := 1.0              ## ground clearance: the bottom of the arc keeps your feet ≥ this off the ground…
const CLEAR_REEL := 12.0          ## …by easing the rope shorter (≤ 12 m/s, never a snap — Spider-Man 2 / Insomniac)
const SWING_H := 1.2              ## the swing point sits this far above the feet (rigs pass it in)
const WALL_PUSH := 1.5            ## m/s² off the wall the web is on, above 8 m/s (Insomniac: keeps you over the street)
const PULL_SPEED := 14.0          ## comfort "pull" mode: no pendulum — the web reels you to it (Far From Home's easy mode)

var webs := [null, null]          ## per hand: {anchor: Vector3, len: float, reel: float, body: Node (what it's on), local: Vector3}
var stats := {"max_stretch": 0.0, "steps_taut": 0, "shots": 0, "assisted": 0}   ## tests read these
var rig: Node                     ## the player rig (for excludes)
var exclude: Array[RID] = []
var pull_mode := false            ## Settings comfort/web_mode == "pull"
var _ground_y := 0.0
var _ground_t := 0
var _lines: Array = [null, null]
var _headless := DisplayServer.get_name() == "headless"

func any() -> bool: return webs[0] != null or webs[1] != null
func is_on(hand: int) -> bool: return webs[hand] != null
func anchor(hand: int): return webs[hand]["anchor"] if webs[hand] != null else null
func rope_len(hand: int) -> float: return float(webs[hand]["len"]) if webs[hand] != null else 0.0

## Find where a web shot from `origin` toward `dir` would stick. → {pos, assisted, collider} or {}
func find_anchor(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, body_pos := Vector3.INF, vel := Vector3.ZERO) -> Dictionary:
	dir = dir.normalized()
	var direct := _ray(space, origin, dir)
	if not direct.is_empty(): return {"pos": direct.position, "assisted": false, "collider": direct.collider, "normal": direct.normal}
	var ref := body_pos if body_pos.is_finite() else origin
	var side := dir.cross(Vector3.UP); if side.length() < 0.01: side = dir.cross(Vector3.RIGHT)
	side = side.normalized(); var upish := side.cross(dir).normalized()
	var best := {}; var best_s := -INF
	for deg in ASSIST_RINGS:
		var a := deg_to_rad(deg)
		for k in ASSIST_PER_RING:
			var t := TAU * k / ASSIST_PER_RING
			var d := (dir * cos(a) + (side * cos(t) + upish * sin(t)) * sin(a)).normalized()
			var h := _ray(space, origin, d)
			if h.is_empty(): continue
			var p: Vector3 = h.position
			var above: float = p.y - ref.y
			if above < 0.0: continue                          # an ASSISTED web never goes below you (research §5.2)
			# prefer: close to where you aimed, ABOVE you (a pendulum needs it), ahead of where you're going, 15–40 m away
			var dist := ref.distance_to(p)
			var ahead: float = (p - ref).normalized().dot(vel.normalized()) if vel.length() > 2.0 else 0.0
			var s: float = -deg * 0.12 + clamp(above, 0.0, 25.0) * 0.08 + ahead * 0.6 + (0.0 if dist > 6.0 else -1.0) + (0.0 if dist < 42.0 else -0.4)
			if s > best_s: best_s = s; best = {"pos": p, "assisted": true, "collider": h.collider, "normal": h.normal}
		if not best.is_empty() and best_s > -1.0: break        # a good one on an inner ring: don't look wider
	return best

func _ray(space: PhysicsDirectSpaceState3D, origin: Vector3, d: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(origin, origin + d * RANGE, Layers.WORLD)
	q.exclude = exclude; q.hit_back_faces = false
	for _i in 4:                                              # skip people (their bodies are WORLD) — look past them
		var h := space.intersect_ray(q)
		if h.is_empty(): return {}
		if not is_person(h.collider): return h
		var ex: Array[RID] = q.exclude.duplicate(); ex.append(h.collider.get_rid()); q.exclude = ex
	return {}

static func is_person(c) -> bool:
	var n: Node = c as Node
	for _i in 6:
		if n == null: return false
		if n.has_method("push_pose") or n.is_in_group("remote_hand") or n.get("rig_kind") != null: return true
		n = n.get_parent()
	return false

## shoot hand's web from `origin` along `dir`. body_pos = the swing point (chest). → the anchor dict, or {} (missed)
func shoot(hand: int, space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, body_pos: Vector3, vel := Vector3.ZERO) -> Dictionary:
	var hit := find_anchor(space, origin, dir, body_pos, vel)
	stats.shots += 1
	if hit.is_empty(): return {}
	if hit.assisted: stats.assisted += 1
	var d: float = body_pos.distance_to(hit.pos)
	var L: float = max(MIN_LEN, d)
	var tug: float = d - max(MIN_LEN, max(d * ATTACH_SHORTEN, d - MAX_ATTACH_PULL))
	var col: Node3D = hit.collider as Node3D
	webs[hand] = {"anchor": hit.pos, "len": L, "tug": tug, "reel": 0.0, "body": col, "local": col.global_transform.affine_inverse() * hit.pos if col else hit.pos,
		"normal": hit.get("normal", Vector3.ZERO)}
	attached.emit(hand, hit.pos)
	return hit

## let go: keeps the momentum, adds the fling when it was the LAST web holding you. Returns the new velocity.
func release(hand: int, v: Vector3) -> Vector3:
	if webs[hand] == null: return v
	webs[hand] = null
	detached.emit(hand)
	if any() or v.length() < 4.0: return v
	var fwd := v.normalized()
	v += fwd * min(v.length() * RELEASE_BOOST, 3.0)
	if v.y < 6.0: v.y += RELEASE_UP
	return v.limit_length(MAX_SPEED)

func release_all(v: Vector3) -> Vector3:
	for h in 2:
		if webs[h] != null: v = release(h, v)
	return v

## reel: rate −1 (out) … +1 (in); zip = a one-off quick pull (VR yank)
func set_reel(hand: int, rate: float) -> void:
	if webs[hand] != null: webs[hand]["reel"] = clamp(rate, -1.0, 1.0)

func zip(hand: int, p: Vector3, v: Vector3) -> Vector3:
	if webs[hand] == null: return v
	var to: Vector3 = webs[hand]["anchor"] - p
	if to.length() < 1.0: return v
	webs[hand]["len"] = max(MIN_LEN, float(webs[hand]["len"]) - 2.5)
	return (v + to.normalized() * ZIP_SPEED * 0.5).limit_length(MAX_SPEED)

## One physics step while any web is on. p = the swing point now (chest), v = velocity, g = gravity vector,
## steer = desired horizontal direction × [0..1] (stick / WASD). Returns the new velocity (move with it this step).
func step(p: Vector3, v: Vector3, dt: float, g: Vector3, steer: Vector3, on_floor: bool) -> Vector3:
	if dt <= 0.0: return v
	_follow_anchors()
	v += g * (SWING_G if not on_floor else 1.0) * dt
	if steer.length() > 0.01 and not on_floor: v += steer.limit_length(1.0) * AIR_ACCEL * dt
	v *= 1.0 - DRAG * dt
	var spd := v.length()
	_ground_t -= 1
	if _ground_t <= 0 and rig and rig.is_inside_tree():               # what's under me (6× a second is plenty)
		_ground_t = 15
		var q := PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 120.0, Layers.WORLD); q.exclude = exclude
		var gh := (rig as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
		_ground_y = gh.position.y if not gh.is_empty() else -INF
	for h in 2:
		var w = webs[h]
		if w == null: continue
		var r: float = float(w["reel"])
		if float(w["tug"]) > 0.0:                                    # the attach tug, eased in
			var dl: float = min(float(w["tug"]), TUG_SPEED * dt)
			w["tug"] = float(w["tug"]) - dl; w["len"] = max(MIN_LEN, float(w["len"]) - dl)
		if pull_mode: w["len"] = max(MIN_LEN, float(w["len"]) - PULL_SPEED * dt)
		elif r != 0.0:
			w["len"] = clamp(float(w["len"]) - r * REEL_SPEED * dt, MIN_LEN, RANGE * 1.05)
		# ground clearance: if the bottom of this arc would put my feet under CLEAR_M, ease the rope in
		var a: Vector3 = w["anchor"]
		var low_ok: float = _ground_y + SWING_H + CLEAR_M
		if not on_floor and a.y - float(w["len"]) < low_ok and a.y > low_ok + MIN_LEN and v.y < 0.0:
			w["len"] = max(a.y - low_ok, float(w["len"]) - CLEAR_REEL * dt)
		# off the wall: a web on a building face pushes you gently out over the street at speed
		# never shorten faster than the rope can pull me in this step (else it would sit stretched)
		w["len"] = max(float(w["len"]), p.distance_to(a) - MAX_PULL_IN * dt * 0.9)
		var nrm: Vector3 = w.get("normal", Vector3.ZERO); nrm.y = 0.0
		if spd > 8.0 and nrm.length() > 0.7 and not on_floor: v += nrm.normalized() * WALL_PUSH * dt
	for _it in 2:                                          # two webs: a couple of passes settle both
		for h in 2:
			if webs[h] != null: v = _constrain(p, v, webs[h]["anchor"], float(webs[h]["len"]), dt)
	return v.limit_length(MAX_SPEED)

func _constrain(p: Vector3, v: Vector3, a: Vector3, L: float, dt: float) -> Vector3:
	var r := p - a; var d := r.length()
	if d < 0.001: return v
	var n := r / d
	var stretch := d - L
	if stretch > stats.max_stretch: stats.max_stretch = stretch
	var p2 := p + v * dt
	var r2 := p2 - a; var d2 := r2.length()
	if d2 <= L: return v                                    # slack: the rope does nothing
	stats.steps_taut += 1
	var keep_t := (v - n * v.dot(n)).length()               # the swing's speed along the arc (survives the rope)
	var proj := a + r2 / d2 * L                             # where the rope lets me be
	var vn := (proj - p) / dt
	var vn_r := vn.dot(n); var vn_t := vn - n * vn_r
	if keep_t > 0.5 and vn_t.length() > 0.001: vn_t = vn_t.normalized() * keep_t     # projection bleeds speed: give it back
	vn_r = max(vn_r, -MAX_PULL_IN)                          # inward pull (stretched / reeling) never spikes
	return vn_t + n * vn_r

## webs on something that moves (a door, a lift): the anchor rides it
func _follow_anchors() -> void:
	for h in 2:
		var w = webs[h]
		if w == null: continue
		var b = w["body"]
		if b != null and is_instance_valid(b) and not (b is StaticBody3D):
			w["anchor"] = (b as Node3D).global_transform * (w["local"] as Vector3)
		elif b != null and not is_instance_valid(b):
			webs[h] = null; detached.emit(h)                # what it was stuck to is gone

## ---------- looks: a thin white line from the hand to the anchor (the local player's own webs) ----------
func draw(hand_pos: Array) -> void:
	for h in 2:
		if webs[h] != null and h < hand_pos.size():
			if _lines[h] == null: _lines[h] = make_line(self)
			place_line(_lines[h], hand_pos[h], webs[h]["anchor"])
		elif _lines[h] != null: _lines[h].visible = false

static var _web_mat: StandardMaterial3D
static func make_line(parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.top_level = true
	var cm := CylinderMesh.new(); cm.top_radius = 0.02; cm.bottom_radius = 0.02; cm.height = 1.0; cm.radial_segments = 6; cm.rings = 1
	mi.mesh = cm
	if _web_mat == null:
		_web_mat = StandardMaterial3D.new(); _web_mat.albedo_color = Color(0.93, 0.95, 1.0)
		_web_mat.emission_enabled = true; _web_mat.emission = Color(0.75, 0.82, 1.0); _web_mat.emission_energy_multiplier = 0.6
		_web_mat.roughness = 0.6
	mi.material_override = _web_mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Solid.decor(mi); parent.add_child(mi)
	return mi

static func place_line(mi: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var L := from.distance_to(to)
	if L < 0.01: mi.visible = false; return
	var dir := (to - from) / L
	var up := Vector3.UP if abs(dir.y) < 0.99 else Vector3.RIGHT
	var x := dir.cross(up).normalized(); var z := x.cross(dir).normalized()
	mi.global_transform = Transform3D(Basis(x, dir * L, z), (from + to) * 0.5)
	mi.visible = true
