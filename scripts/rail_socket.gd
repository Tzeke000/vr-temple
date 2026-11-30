extends "res://scripts/socket.gd"
const RidEx := preload("res://scripts/kit/rid_exceptions.gd")   ## (gfenergy-1124) RID-level exceptions that outlive their body
## RAIL SOCKET (s7b-1116, list 7B — Zeke 11-16 "download sights for guns that we can use on guns") — a gun's top PICATINNY RAIL.
## A gun sight (gun_sight.gd) clamps on it, BONELAB-style (the mag socket's cousin: socket.gd does the dock / freeze / carry on every
## peer, the magwell's collision fold is copied here):
##  · I am a node ON the rail's top line (gun frame: x 0, y = rail top), with the gun's basis: −Z = the muzzle way.
##  · The rail's CLEAR SPAN [z_front, z_rear] (gun frame, z_front < z_rear) is the stretch with nothing standing above the rail (no iron
##    sight, no slide). A sight fits where its WHOLE BODY (gun_sight.gd KINDS body z-extent) lies inside it — so a mounted sight can
##    never overlap the gun's irons / slide (GUARD: harness unit/s7b_sights_unit.gd R*).
##  · DETENTS: the sight's origin (the bottom of its clamp, centred under its optical axis) may sit at a MIL-STD-1913 slot every
##    SLOT_M (10 mm) inside its fit range. Let go within snap_r of the rail ⇒ it snaps to the NEAREST detent.
##  · SLIDE: held near the rail its hold target is bent ONTO the rail line (gun_sight.gd _hold_target → rail_guide): move your hand
##    along the gun and it slides; let go and it clicks into the nearest slot. Pull it > GUIDE_LAT_M off the line ⇒ it's off.
##  · A sight ON the rail is folded into the gun (no contact pairs: it must not shove the held gun), like a seated magazine.
const SLOT_M := 0.01                 ## Picatinny slot pitch (MIL-STD-1913: 0.394 in = 10.0 mm)
const GUIDE_LAT_M := 0.06            ## held this close to the rail line (laterally) ⇒ the hand's target is bent onto the rail
const RAIL_DEG := 35.0              ## …and turned within this of the rail's axis + up
const SNAP_M := 0.05                 ## let go with the clamp this close to a detent ⇒ it clicks on
var z_front := -0.3                  ## the clear span in the GUN frame (I sit at y_top; my local z = the gun's z)
var z_rear := -0.1
var y_top := 0.13
var fit = null                       ## (b9rails2-1124) the BAKED mesh fit {kind: [detent z…]} (kit/rail_fit.gd, data/firearms/rail_fit.json); null = not baked
var slot := "top"                    ## (b9rails-1123) which face of the gun: top | left | right | under (gun_sight.gd KINDS "slots" say what fits)
var pitch := SLOT_M                  ## (m16model-1124) the slot pitch MEASURED on the gun's model (LAYOUT rail "pitch"; a low-poly rail may not be 10.0 mm)
var slot0 := NAN                     ## (m16model-1124) a measured slot CENTRE (LAYOUT rail "slot0"): detents = the model's slots. NAN = legacy 10 mm steps
var spans: Array = []                ## the clear stretches [[zf, zr], …] (gun frame) — one unless something stands ON the rail between

func _ready() -> void:
	super._ready()
	tag = "sight_rail"; snap_r = SNAP_M; pull_n = 4.0; glide_s = 0.08; max_speed = 3.0
	# (b9rails-1123) GLIDE IN THE GUN'S FRAME (socket.gd glide_live, guns8d's magwell fix): the 0.08 s snap glide used to land on the WORLD
	# seat of the insert tick — on a held gun that moved during the glide the attachment locked on CROOKED and OFF the rail (b9rails M2,
	# same frame: 2.2° + 3 mm on a bot-held M16A4; every 7B sight clamped onto a moving gun had it too). Now it lands on the detent where
	# the rail IS at the end of the glide. GUARD: unit/b9rails_unit G3 (every gun-mounted socket glides live) + b9rails.py M2.
	glide_live = true

## ═══ pure (unit-tested) ═══
## the origin z positions a sight whose body spans [s_zmin, s_zmax] (sight frame, along its own z) may sit at on a span [zf, zr]
## (both in the rail frame) — every slot inside the fit range, front to back. [] = it doesn't fit.
## (m16model-1124) slot0 (finite) = the rail's MEASURED slot phase: then the detents are ONLY the model's own slot centres
## slot0 + k·step inside the fit range (the clamp's cross-bolt sits IN a slot you can see) — no extra rear-end stop. NAN = the 7B rule.
static func detents(zf: float, zr: float, s_zmin: float, s_zmax: float, step := SLOT_M, slot0 := NAN) -> Array:
	var lo := zf - s_zmin; var hi := zr - s_zmax
	if hi < lo - 1e-6: return []
	var out: Array = []
	if not is_nan(slot0):
		var zk := slot0 + ceilf((lo - slot0) / step - 1e-6) * step
		while zk <= hi + 1e-6: out.append(snappedf(zk, 1e-5)); zk += step
		return out
	var z := lo
	while z <= hi + 1e-6: out.append(snappedf(z, 1e-5)); z += step
	if absf(float(out[-1]) - hi) > 1e-4: out.append(snappedf(hi, 1e-5))   # the rear end is a position too
	return out

## detents over several clear spans (front to back)
static func detents_spans(sp: Array, s_zmin: float, s_zmax: float, step := SLOT_M, slot0 := NAN) -> Array:
	var out: Array = []
	for s in sp: out.append_array(detents(float(s[0]), float(s[1]), s_zmin, s_zmax, step, slot0))
	return out

static func nearest(ds: Array, z: float) -> float:
	var best := INF; var bz := 0.0
	for d in ds:
		if absf(float(d) - z) < best: best = absf(float(d) - z); bz = float(d)
	return bz

## is a sight at local pose `l` (in the RAIL frame) lined up with the rail: its −Z within RAIL_DEG of mine and its +Y within it of up
static func aligned(l: Basis, deg := RAIL_DEG) -> bool:
	var c := cos(deg_to_rad(deg))
	return (-l.z).normalized().dot(Vector3.FORWARD) >= c and l.y.normalized().dot(Vector3.UP) >= c

## THE RAIL GUIDE (the slide): `T` = where the hand wants the sight (world), `R` = the rail's global transform, `ds` = the sight's
## detents. Near the rail and lined up ⇒ [the target ON the rail line (its z clamped to the fit range, the rail's basis), weight 1];
## else [T, 0]. (A weight, not a blend: on the rail it IS on the rail — a clamp doesn't wobble half on.)
static func rail_guide(T: Transform3D, R: Transform3D, ds: Array) -> Array:
	if ds.is_empty(): return [T, 0.0]
	var l: Transform3D = R.affine_inverse() * T
	var lat := Vector2(l.origin.x, l.origin.y).length()
	if lat > GUIDE_LAT_M or not aligned(l.basis): return [T, 0.0]
	var lo: float = ds[0]; var hi: float = ds[-1]
	if l.origin.z < lo - GUIDE_LAT_M or l.origin.z > hi + GUIDE_LAT_M: return [T, 0.0]
	var z := clampf(l.origin.z, lo, hi)
	var zn := nearest(ds, z)
	if absf(z - zn) > SLOT_M: z = zn                       # in a gap between spans (something stands on the rail there): stay at its edge
	return [R * Transform3D(Basis(), Vector3(0, 0, z)), 1.0]

## ═══ socket.gd hooks ═══
func _ds(p) -> Array:
	return p.call("rail_detents", self) if p.has_method("rail_detents") else []

## the sight's clamp ↔ the nearest detent: [distance, {at, dir, z}] ([INF, null] = it doesn't fit / not lined up)
func plug_of(p) -> Array:
	if p.get("docked") == true and p != seated: return [INF, null]       # (b9rails2) already clamped on another socket (a long rail's twin)
	var l: Transform3D = global_transform.affine_inverse() * p.global_transform
	if off_span(l.origin) > 0.3: return [INF, null]                      # far away: no detent work (this runs every tick per sight)
	var ds := _ds(p)
	if ds.is_empty(): return [INF, null]
	if not aligned(l.basis): return [INF, null]
	var z := nearest(ds, l.origin.z)
	return [l.origin.distance_to(Vector3(0, 0, z)), {"at": Vector3.ZERO, "dir": Vector3.DOWN, "z": z}]

func seat_pose(_p, pl) -> Transform3D:
	return global_transform * Transform3D(Basis(), Vector3(0, 0, float(pl.z)))

## (b9rails) the glide's target NOW: the docking detent (its rail-frame z, fixed at the insert tick) where the rail is this tick
var _seat_z := 0.0
func live_seat(_p) -> Transform3D: return global_transform * Transform3D(Basis(), Vector3(0, 0, _seat_z))

## grabbed off the rail it may click straight back on when let go near it (no re-arm: the guide keeps a held sight ON the rail)
func _undock(p, _rearm: bool) -> void:
	_fold(p, false)
	super._undock(p, false)

## how far a point (rail frame) is from my clear span: off the line + past either end
func off_span(l: Vector3) -> float:
	return Vector2(l.x, l.y).length() + maxf(0.0, maxf(z_front - l.z, l.z - z_rear))

## the rail-frame z a sight docking NOW will sit at (mid-glide: where the glide ends — socket.gd sets _to before _dock)
func dock_z(p) -> float:
	var at: Vector3 = _to.origin if _glide >= 0.0 else (p as Node3D).global_position
	return (global_transform.affine_inverse() * at).z

## where the seated sight's origin sits along the rail (rail frame z; NAN = empty)
func seated_z() -> float:
	if seated == null or not is_instance_valid(seated): return NAN
	return (global_transform.affine_inverse() * (seated as Node3D).global_position).z

func accepts(p) -> bool: return not _ds(p).is_empty()

## ═══ the fold (magwell.gd's: a sight on the rail must not shove the gun / the hand holding it) + a collision exception while near ═══
var folded := {}
var _ex := {}
func _dock(p, simulate: bool) -> void:
	if _glide >= 0.0:                                                   # a snap (socket.gd set _from/_to this tick): glide in MY frame
		_seat_z = (global_transform.affine_inverse() * _to).origin.z
		_from_rel = global_transform.affine_inverse() * _from
	super._dock(p, simulate)
	_fold(p, true)

func _fold(p, on: bool) -> void:
	if not is_instance_valid(p): return
	if on and not folded.has(p):
		folded[p] = [p.collision_layer, p.collision_mask]
		var K = p.get("K")                                              # a hand's grab area still sees it (take it off by hand) — except a
		p.collision_layer = 0 if K is Dictionary and str(K.get("type", "")) == "grip" else Layers.RIGID_HELD   # FOREGRIP (fix9cguns): grabbing it = the gun's support grip
		p.collision_mask = 0
	elif not on and folded.has(p):
		var lm: Array = folded[p]; folded.erase(p)
		if _held(p):
			if p.collision_mask == 0: p.collision_mask = int(lm[1])
		else: p.collision_layer = int(lm[0]); p.collision_mask = int(lm[1])

## ═══ (armsleep-1125, Deploy 9B) IDLE COST: a rail looked at EVERY sight_rail prop EVERY tick (plug_of + the exception loop, an
## affine_inverse each) ⇒ rails × attachments work while nothing moves: 13 rails × 25 attachments = 1.07 ms per physics tick in a
## settled armory (main: 3 × 4 = 0.06 ms). Rule (the broadphase's own): a pair where BOTH sides are at rest has the same relative pose
## as last tick ⇒ last tick's outcome (snap / re-arm / exception) still holds ⇒ skip it. At rest = the rail's world transform is
## bit-identical to last tick (a racked or sleeping gun; a holstered or held gun moves ⇒ full scan) AND the prop is asleep, not held,
## not frozen (a frozen one is clamped somewhere: always looked at). One candidate scan + one live list per tick for ALL rails.
## GUARD: harness unit/armsleep_unit.gd (S2 idle rail cost, S3 a let-go next to a racked gun still snaps).
static var _sc_all: Array = []           ## every sight_rail prop (rescanned once a second, shared by every rail)
static var _sc_t := -1.0
static var _sc_frame := -1
static var _sc_live: Array = []          ## …the ones NOT at rest this tick
var _last_xf := Transform3D()
var _still := false
var live_pairs := 0                      ## (tests) candidates I looked at this tick
static func _shared_cands(delta: float) -> void:
	var f := Engine.get_physics_frames()
	if f == _sc_frame: return
	_sc_frame = f
	_sc_t -= delta
	if _sc_t <= 0.0:
		_sc_t = 1.0
		_sc_all = Props._props.values().filter(func(q): return is_instance_valid(q) and str(q.get_meta("plug_tag", "")) == "sight_rail")
	_sc_live = []
	for q in _sc_all:
		if not is_instance_valid(q): continue
		if not q.sleeping or q.freeze or _held(q): _sc_live.append(q)

func _tick_cands() -> Array:
	var l: Array = _sc_live if _still else _sc_all
	live_pairs = l.size()
	return l

func _physics_process(delta: float) -> void:
	_shared_cands(delta)
	_cands = _sc_all; _scan_t = 1.0                                    # (socket.gd's own per-socket scan is the shared one now)
	var xf := global_transform
	_still = xf == _last_xf
	_last_xf = xf
	var gun = get_parent()
	if gun is RigidBody3D:
		var inv := xf.affine_inverse()
		for p in _tick_cands():
			if not is_instance_valid(p): continue
			var near: bool = p == seated or off_span(inv * p.global_position) < 0.25
			var rid: RID = p.get_rid()
			if near and not _ex.has(rid): RidEx.add(_ex, gun.get_rid(), p)                # (gfenergy-1124) one rule, dead RIDs purged
			elif not near and _ex.has(rid): RidEx.drop(_ex, gun.get_rid(), rid)
		if not _ex.is_empty(): RidEx.purge(_ex, gun.get_rid())                         # (gfenergy-1124) a drawn mag that was FREED while excepted
	super._physics_process(delta)

func state() -> Dictionary:
	var s := super.state()
	s["z"] = snappedf(seated_z(), 0.0001) if seated != null else null
	s["span"] = [z_front, z_rear]
	return s
