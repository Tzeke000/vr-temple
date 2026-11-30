extends "res://scripts/socket.gd"
const RidEx := preload("res://scripts/kit/rid_exceptions.gd")   ## (gfenergy-1124) RID-level exceptions that outlive their body
## MAGWELL (guns6b-1114) — a gun's magazine socket, BONELAB's plug-and-socket (grab_snap_and_bow_2026-11-13.md §A.2.3.1):
##  · only a magazine of my PLATFORM fits (its meta "plug_tag" = "mag_" + platform = my tag);
##  · a held magazine brought to the bottom of the grip, on the magwell line, and pushed in past INSERT_M LEAVES THE HAND
##    (BONELAB force-detaches it) — then socket.gd seats it with a short glide and it is DOCKED on every peer;
##  · it seats in the EXACT pose (dock_local, in the gun's frame) — a magazine has a front and a back, unlike an energy cell;
##  · the gun's eject (or a hand pulling it out) releases it.
var dock_local := Transform3D()      ## the seated magazine's pose in the gun's frame
var plug_at := Vector3.ZERO          ## the magazine's plug point (its frame)
const INSERT_M := 0.03               ## [§A.2.3.1 0.03 m distance gate] pushed this close ⇒ out of the hand, seat it
## (guns8d-1121, DK-8D-0, Zeke VR 11-21: "mags go in crooked … there's only ONE place it can go") BONELAB AmmoSocket (spec
## bonelab_gun_system_2026-11-21.md §4): the insert gate also needs the mag within minSwingAngle 45° of the well axis (past it: REFUSED,
## the mag bumps the gun — no collision exception either), and an accepted insert SEATS IN THE SAME TICK: docked at once (was: dropped,
## then maybe snapped by the base socket's let-go test — speed ≤ 3, tip ≤ 7 cm — else it lay tilted INSIDE the grip, undocked), gliding
## to the EXACT seat (dock_local, never "shortest arc from where it was") at BONELAB's 1.25 m/s + 360 °/s, in the GUN's frame.
const SWING_DEG := 45.0
const SEAT_MPS := 1.25
const SEAT_DPS := 360.0
var force_detaches := 0              ## (tests)
var refused_angle := 0               ## (tests) inserts refused past SWING_DEG

func _ready() -> void:
	super._ready()
	snap_r = 0.07; pull_n = 6.0; glide_s = 0.06; max_speed = 3.0     # (g7a: 0.07 ⊇ the 3 cm × 5 cm insert gate; the GUIDE does the catching)
	glide_live = true

func live_seat(_p) -> Transform3D: return get_parent().global_transform * dock_local

## the angle (deg) between a plug's direction and my well axis (straight in = 0)
func plug_angle(p, pl) -> float:
	var dir_w: Vector3 = (p.global_basis * (pl.dir as Vector3)).normalized()
	return rad_to_deg(dir_w.angle_to(-global_basis.y.normalized()))

## (guns8d) the base socket's plug filter is 60° (dot ≥ 0.5): a magwell takes only ≤ SWING_DEG — the let-go snap too
func plug_of(p) -> Array:
	var b: Array = super.plug_of(p)
	if b[1] != null and plug_angle(p, b[1]) > SWING_DEG and p != seated: return [INF, null]
	return b

## within the swing gate: the mag's plug ≤ SWING_DEG off the well axis
func swing_ok(p) -> bool:
	for pl in p.get_meta("plugs", []):
		if plug_angle(p, pl) <= SWING_DEG: return true
	return false

func seat_pose(_p, _pl) -> Transform3D:
	return get_parent().global_transform * dock_local

var _ex := {}                         ## mag rid -> true: collision exception with my gun (it must slide INTO the grip)
func _physics_process(delta: float) -> void:
	# a magazine near the well (or seated) passes through the gun's grip box: a collision exception while it's close
	var gun = get_parent()
	if gun is RigidBody3D:
		for p in _cands:
			if not is_instance_valid(p): continue
			# (gfammo-1123, DK-GF-3) only a mag IN A HAND (or seated, or just ejected and still sliding out) passes into the grip: a LOOSE
			# mag near the well (dropped, thrown, lying under it) bumps the gun like any object — it used to fall INTO the grip and seat
			var close: bool = p.global_position.distance_to(global_position) < 0.22
			var near: bool = p == seated or (close and _rearm.has(p.prop_id)) or (close and (_held(p) or p.freeze) and swing_ok(p))   # (guns8d) > 45°: it BUMPS the gun
			var rid: RID = p.get_rid()
			if near and not _ex.has(rid): RidEx.add(_ex, gun.get_rid(), p)                # (gfenergy-1124) one rule, dead RIDs purged
			elif not near and _ex.has(rid): RidEx.drop(_ex, gun.get_rid(), rid)
		if not _ex.is_empty(): RidEx.purge(_ex, gun.get_rid())                         # (gfenergy-1124) a drawn mag that was FREED while excepted
	if seated == null:
		for p in _cands:
			if not is_instance_valid(p) or not _held(p) or not _mine(p) or _rearm.has(p.prop_id): continue
			var pb: Array = super.plug_of(p)                  # (the 60° base filter: past 45° it is COUNTED as refused below)
			if pb[1] == null: continue
			# (g7a-1115) BONELAB's insert gate: pushed to within INSERT_M of the seat ALONG the well, laterally < 5 cm (was: 3 cm radius)
			var m: Array = plug_miss(p.global_transform * (pb[1].at as Vector3), global_position, -global_basis.y)
			if m[1] < INSERT_M and m[0] < INSERT_LAT_M:
				if plug_angle(p, pb[1]) > SWING_DEG: refused_angle += 1; continue
				_out_of_hand(p); _seat_now(p); break
	super._physics_process(delta)

## ═══ (gfammo-1123, DK-GF-3; Zeke VR 11-23 22:12–22:17: loose + EMPTY mags seated themselves, one FLEW across into the gun) ═══
## Zeke's rule: a mag appears in a gun ONLY on a gun/world reset — otherwise ONLY by hand (spec bonelab_gun_system §4: BONELAB's
## AmmoSocket guide + insert act only on a mag IN the hand; a free one bumps). The base socket's let-go snap (any free prop ≤ 7 cm,
## ≤ 3 m/s) caught dropped / thrown / lying mags. A magwell's let-go snap now takes only a mag PLACED on its seat by code (the boot
## seat armory._seat_mag, the lost-mag return, world_reset): plug within PLACED_M of the seat, seat-aligned, at rest.
## Guard: harness unit/gfammo_unit.gd L1–L4.
const PLACED_M := 0.012
const PLACED_BASIS := 0.03
func _letgo_ok(p, d: float, _pl) -> bool:
	if d > PLACED_M or p.linear_velocity.length() > 0.05: return false
	return ((live_seat(p).basis.orthonormalized()) * Vector3.UP - p.global_basis.orthonormalized() * Vector3.UP).length() < PLACED_BASIS

## ═══ (gfammo-1123, DK-GF-1; Zeke VR 11-23 22:33 Deagle: "rack, no fire; rack, no fire; the 3rd rack fires … says EMPTY while 3 rounds
## still fired") ═══ ROOT CAUSE (mp/gfammomp trace, server [gunammo] lines): a HAND-inserted mag is simulated by its inserter; the
## SERVER only recognised it geometrically (≤ 1.2 cm on its lagged copies), then socket._hold_seated's "a player owns it ⇒ they took
## it out" undocked it the NEXT tick (the inserter still owns the mag it just let go of) — docked/undocked every 11 ms. A rack on an
## undocked tick fed nothing (and ejected a chambered round = a LOST round); its _gun_down then told the holder mag_in=false, 0 rounds
## (the counter said EMPTY). Now: (1) the holder TELLS the server "this mag is in this gun" (firearms.gd _mag_seat_up, reliable — so
## it lands BEFORE the rack) and the server seats it by that message; (2) a remote-simulated seated mag comes out only when a player
## HOLDS it (the server's co-op holders table), or its inserter's owner id changed, or the holder said "out" — never just because the
## inserter still owns it. Guard: harness mp/gfammomp Q1–Q5 (+ unit/gfammo_unit.gd S1–S3).
var _seat_owner := {}                ## seated mag → its owner when it went in (non-co-op fallback: a CHANGE = someone else grabbed it)
var _seat_t := {}                    ## seated mag → when it went in (s, ticks clock — the co-op holders' "since" clock)
## a player's hand on it: another player's, or its inserter's NEW grab (a hold that began after the seat). The inserter's OWN hand row
## from before the seat is stale (mp/gfammomp: his release reached the server a tick after his seat word ⇒ one flip); his pull-out by
## hand sends the "out" word anyway (firearm._on_mag_undocked).
func _remote_took_out(p) -> bool:
	var ins := int(_seat_owner.get(p, p.owner_peer)); var t0 := float(_seat_t.get(p, 0.0))
	if Props.get("coop") == true:
		if Net.online() and Net.is_server:
			var hs: Dictionary = Props.holders.get(str(p.prop_id), {})
			for k in hs:
				var row: Dictionary = hs[k]
				if int(row.get("peer", 0)) != ins or float(row.get("since", 0.0)) > t0 + 0.05: return true
			return false
		for r in Props.holders.get(str(p.prop_id), []):
			if int(r[0]) != ins: return true
		return false
	return p.owner_peer != ins and p.owner_peer != 1 and p.owner_peer != Props.my_id()

## server: the holder says `p` is seated in me (its own hand insert) → I seat it as a follower (carried rigidly with my gun) → seated
func remote_seat(p) -> bool:
	if seated == p: return true
	if seated != null and is_instance_valid(seated): return false            # something else is in: the holder's view is stale
	_rearm.erase(p.prop_id)
	if not (_cands as Array).has(p): _cands.append(p)
	var gun = get_parent()
	if gun is RigidBody3D:
		RidEx.add(_ex, gun.get_rid(), p)   # (fix9b: gfammo's raw line stored `true` → RidEx.purge read it as a dead instance and dropped the seat exception every tick)
	p.global_transform = live_seat(p)                                       # (the follower copy jumps onto my seat: what the holder sees)
	_dock(p, false)
	return true

## (guns8d-1121) insert = seat: dock now, glide to the exact seat at BONELAB speed (≥ 1 tick)
func _seat_now(p) -> void:
	_rearm.erase(p.prop_id)
	_from = p.global_transform; _to = live_seat(p)
	_from_rel = global_transform.affine_inverse() * _from
	var ang: float = rad_to_deg(_from.basis.orthonormalized().get_rotation_quaternion().angle_to(_to.basis.orthonormalized().get_rotation_quaternion()))
	glide_s = maxf(maxf(_from.origin.distance_to(_to.origin) / SEAT_MPS, ang / SEAT_DPS), 1.0 / 90.0)
	_glide = 0.0
	_dock(p, true)

## BONELAB: pushed home, the magazine is taken out of the hand
func _out_of_hand(p) -> void:
	force_detaches += 1
	if p.is_picked_up(): p.drop()
	if p.get("desktop_held") == true: p.set_meta("force_drop", true)       # a bot / desktop hand (rig_iris lets go next tick)
	p.linear_velocity = PhysSafe.vel(get_parent().linear_velocity if get_parent() is RigidBody3D else Vector3.ZERO, "magwell.gd:_out_of_hand")

## ═══ (g7a-1115, held-gun PERF) THE SEATED MAGAZINE IS FOLDED INTO THE GUN ═══
## research/bonelab_bullets_guns_2026-11-15.md §3.7: the pistol's seated mag was its OWN body (own colliders), frozen kinematic and
## moved every frame by the dock's RemoteTransform3D, sitting INSIDE the grip where the holding HAND is — a second compound glued to
## the held one (SONIC-1, which doesn't hitch, has none). BONELAB packs a seated mag into the gun (MarrowEntity.Pack: no rigidbody
## while seated). Ours: while seated the mag is on RIGID_HELD with mask 0 (no contact pairs, no hand fight — but a hand's GRAB area still sees
## it, so it can be pulled out by hand; it still draws and rides along), and the GUN gets one box "SeatedMag" where it sits (it still hits the world as part of the gun). Undock = restore.
var folded := {}                      ## mag → [layer, mask]
var fold_box: CollisionShape3D = null
var fold_extra: Array = []          ## (colfit) the seated mag's other boxes (one per fitted box)
func _dock(p, simulate: bool) -> void:
	_seat_owner[p] = int(p.owner_peer); _seat_t[p] = Time.get_ticks_msec() / 1000.0
	super._dock(p, simulate)
	_fold(p, true)

func _undock(p, rearm: bool) -> void:
	_seat_owner.erase(p); _seat_t.erase(p)
	_fold(p, false)
	super._undock(p, rearm)

func _fold(p, on: bool) -> void:
	if not is_instance_valid(p): return
	var gun = get_parent()
	if p.has_method("set_seated"): p.set_seated(on)                  # (colfit C3) the mag-base palm grip while seated (firearm_mag)
	if on and not folded.has(p):
		folded[p] = [p.collision_layer, p.collision_mask]
		p.collision_layer = Layers.RIGID_HELD; p.collision_mask = 0     # RIGID_HELD: the hand's GRAB area still sees it (pull it out by hand), nothing collides
		if gun is RigidBody3D and fold_box == null:
			# (colfit-1123, DK-8E C1) ONE box per box of the mag (its fitted shape — firearm.fit_colliders), never their merged AABB: a
			# curved AK/MP5 mag in one box hung 1–7 cm of invisible collider off the seated gun. Guard: harness unit/colfit_unit.gd K6.
			var rows: Array = []
			for cs in p.get_children():
				if cs is CollisionShape3D and not (cs as CollisionShape3D).disabled and (cs as CollisionShape3D).shape is BoxShape3D:
					rows.append([((cs as CollisionShape3D).shape as BoxShape3D).size, (cs as CollisionShape3D).transform])
			if rows.is_empty(): rows = [[Vector3(0.024, 0.1, 0.036), Transform3D()]]   # (no boxes: a pistol-mag sized block)
			for i in rows.size():
				var fb := CollisionShape3D.new(); fb.name = "SeatedMag" if i == 0 else "SeatedMag_%d" % i
				fb.set_meta("covered_by", p)                       # (tf7a-1116) propfit F3: this box is the MAG's mesh, not the gun's
				var sh := BoxShape3D.new(); sh.size = rows[i][0]; sh.margin = 0.002; fb.shape = sh
				fb.transform = dock_local * (rows[i][1] as Transform3D)
				gun.add_child(fb)
				if i == 0: fold_box = fb
				else: fold_extra.append(fb)
			# (proxy8e-1123) a skinned gun: the rows above are the mag's COARSE boxes (its rigid body) — they go on the gun body; the mag's
			# FINE leaves (its skin) go on the gun's hand skin, so a hand still meets the seated mag's drawn shape (colfit K6 on the skin)
			var gs = gun.get("hand_skin"); var ms = p.get("hand_skin")
			if gs != null and is_instance_valid(gs):
				var fine: Array = []
				for cs in HandSkin.hand_shapes(p) if ms != null and is_instance_valid(ms) else []:
					fine.append([(cs as CollisionShape3D).shape, dock_local * (cs as CollisionShape3D).transform])
				if fine.is_empty():
					for r in rows:
						var sh2 := BoxShape3D.new(); sh2.size = r[0]; sh2.margin = 0.002; fine.append([sh2, dock_local * (r[1] as Transform3D)])
				gs.set_tag("SeatedMag", fine)
	elif not on and folded.has(p):
		var lm: Array = folded[p]; folded.erase(p)
		if _held(p):                                   # pulled out by a hand: the pickup already set ITS layer (HELD / RIGID_HELD) and the
			if p.collision_mask == 0: p.collision_mask = int(lm[1])   # physical hold its HOLD_MASK — only undo a mask still at my 0
		else:                                          # ejected / released: back exactly as it was before it seated
			p.collision_layer = int(lm[0]); p.collision_mask = int(lm[1])
		if fold_box and is_instance_valid(fold_box): fold_box.queue_free()
		for fb in fold_extra:
			if is_instance_valid(fb): fb.queue_free()
		fold_box = null; fold_extra.clear()
		var gs = gun.get("hand_skin") if gun != null else null
		if gs != null and is_instance_valid(gs): gs.set_tag("SeatedMag", [])   # (proxy8e) the seated mag's fine leaves leave the gun's skin too

## the gun lets it go (eject / the server said so)
func release(p) -> void:
	if seated == p: _undock(p, true)
