extends Node
## WATER TENTACLES — the world side (7A NEW, t7a-tentacles-1115, list: 7A). /root/Net/Powers/WaterTentacles.
## Numbers + the pure maths (hand machine, verlet chain, slap, drive): tentacle_power.gd. The rig: power_web_vr.gd
## `_water_tentacles` (the gesture, the swing through its private WebSling, the input hand-off).
##
## AUTHORITY: the SERVER (offline: me) decides which tentacles exist. They are FREE (Zeke 11-15 23:4x: "no pool water") —
## no ledger, nothing booked; the flow back into the pool on a dismiss is a LOOK. A client only ASKS:
##   _tent_up(hand, on)                     reliable ("cast" rate): on = make one (has water, not already out), off = dismiss
## the server tells EVERYONE: _tent_down(id, hand, on) (off ⇒ gone: it flows back into the pool). Late joiners: send_all_to.
## A tentacle never outlives its power (the server's 0.5 s sweep ends it) nor its player (peer_gone).
## THE SHAPE (compact): the owner simulates the real chain (collisions, the tip grab, the slap) and streams 15 Hz
##   _shape_up(hand, mid, tip, mode)        unreliable_ordered ("tent" rate) → the server checks reach → _shape_down to the rest
## Every observer runs its OWN copy of the chain (root = the owner's hand off the pose stream) with the mid + tip nodes sprung
## toward the streamed points — it flows the same everywhere for 2 points/packet, never 12.
## DAMAGE: a slap is the owner's claim through damage.gd report_hit(kind "whip"): the server checks it (reach from the
## caster's head, the per-kind cap) like a punch. A prop in the tip is CLAIMED (props.gd claim_now: I simulate + stream it).
## LOOKS (clients only): a tapered water tube through the chain with the pool's blob shader, rebuilt each render frame into
## ONE indexed ArrayMesh surface per tentacle (8C: was an ImmediateMesh, 1.16 ms/frame/whip); it grows out of the palm, and on a dismiss shrinks back in + a draw stream flows to the pool.
const T := preload("res://scripts/tentacle_power.gd")
const W := preload("res://scripts/water_power.gd")
const FX := preload("res://scripts/water_fx.gd")
const BlobShader := preload("res://scripts/water_blob.gdshader")
const WebSling := preload("res://scripts/web_sling.gd")   ## is_person: the tip never ANCHORS to a person (their body is on WORLD)
const TINT := Color(0.28, 0.62, 1.0, 0.6)
const SWEEP_S := 0.5                   ## server: the power / owner sweep
const SIDES := 8                       ## the tube's sides
const SUBDIV := 3                      ## Catmull-Rom samples per chain segment
## (8C water8c-1121, Zeke VR 11-21 "flowing-water sounds") a whip is running water: a quiet stream loop at its middle, louder as
## it moves (its tip speed). One voice per whip, a child of its tube (gone with it). CC-BY 3.0 "Stream Sounds" by kurt (ASSETS.md).
const FLOW_SFX := "res://assets/sfx/soundpass/water_powers/water_whip_flow_loop.ogg"
## (kick8c-1121, Zeke 11-21: SOFT, QUIET water sounds) was −24 / −11 dB at the hand (a rush right in your ear) — now a trickle that
## swells gently; GUARD water8c_flow_unit S4
const FLOW_DB_REST := -28.0            ## [tune] a whip held still: a trickle you hear up close
const FLOW_DB_FAST := -18.0            ## [tune] … at FLOW_FAST_MPS tip speed and up: a gentle running stream
const FLOW_UNIT_M := 1.5               ## [tune] full level within this (m)
const FLOW_MAX_M := 12.0               ## [tune] gone past this
const FLOW_LOWPASS_HZ := 3000.0        ## [tune] soft: the hiss rolled off
const FLOW_FAST_MPS := 8.0

var tents := {}                        ## everyone: "id:hand" -> {id, hand, ch, mode, mid_t, tip_t, t_rx, gone, mi, im, drips}
var server_k := {}                     ## server: "id:hand" -> when it was granted (the server's list of live tentacles)
var log: Array = []                    ## tests
var stats := {"asked": 0, "granted": 0, "refused": 0, "returned": 0, "shapes_tx": 0, "shapes_rx": 0,
	"slaps": 0, "prop_slaps": 0, "grabs": 0, "anchors": 0, "flings": 0, "leash_drops": 0, "made": 0, "freed": 0}
var hold := [null, null]               ## mine: {prop, local} — the prop the tip holds (local = grab point in the prop's frame)
var anchor := [null, null]             ## mine: {at, body} — the world point the tip holds (the rig swings from it)
var _slap_cd := {}                     ## mine: target key -> the time it was last slapped (SLAP_CD_S)
var _send_t := [0.0, 0.0]
var _sweep_t := 0.0
var _asked := [0.0, 0.0]               ## mine: when I last asked (a reply resets it; a lost one times out)
var _headless := DisplayServer.get_name() == "headless"
var test_exclude: Array[RID] = []      ## (tests) bodies the tip must not touch (the rig passes my own)
var step_others := DisplayServer.get_name() != "headless"   ## observers' chains are LOOKS: a dedicated server never steps them (tests may)

## the tube's look (blob shader on an indexed position+normal ArrayMesh — a different vertex format from the pool's sphere = its own pipeline) is
## drawn ONCE under the loading cover (fx_warm.gd, fire's fix5a rule: the first cast must not hitch)
func _ready() -> void:
	FxWarm.register("water_tentacles", _warm_node)

func _warm_node() -> Node3D:
	var im := new_tube_mesh()
	var pts := PackedVector3Array()
	for i in 4: pts.append(Vector3(0, 0, -0.001 * float(i)))
	build_tube(im, pts, 0.05)
	var mi := MeshInstance3D.new(); mi.name = "WaterTentaclePrewarm"; mi.mesh = im; mi.material_override = tube_material()
	mi.scale = Vector3.ONE * 0.002
	return mi

func _auth() -> bool: return not Net.online() or Net.is_server

## sounds go through the water's own voice pool (water_casts.sfx: placeholder picks, a dedicated server plays nothing)
func _sfx(key: String, at: Vector3) -> void:
	var wc = _wc()
	if wc and wc.has_method("sfx"): wc.sfx(key, at)

const CRACK_GAP_S := 0.35              ## one crack sound per whip stroke (every peer hears its OWN copy's crack — no net needed)
## every peer, after each step of any chain: the crack (its tip just went past the slap speed) + the tip's drips
func _after_step(e: Dictionary) -> void:
	var sp: float = (e.ch.tip_v as Vector3).length()
	var now := _now()
	if sp >= T.SLAP_MIN_MPS and float(e.get("crack_w", 0.0)) < T.SLAP_MIN_MPS and now - float(e.get("crack_t", -9.0)) > CRACK_GAP_S:
		e.crack_t = now; _sfx("tent_crack", T.tip(e.ch))
	e.crack_w = sp
	var dr = e.get("drips")
	if dr != null and is_instance_valid(dr):
		(dr as GPUParticles3D).global_position = T.tip(e.ch)
		(dr as GPUParticles3D).emitting = sp > 2.5 and not bool(e.gone)
func _now() -> float: return Time.get_ticks_msec() / 1000.0
func _me() -> int: return Net.powers.my_key()
func _wc(): return Net.powers.water if Net.powers else null
static func key_of(id: int, hand: int) -> String: return "%d:%d" % [id, hand]

func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 200: log.pop_front()

## do I have a tentacle on this hand (the server's word)?
func mine(hand: int) -> bool:
	var e = tents.get(key_of(_me(), hand))
	return e != null and not bool(e.gone)
func mine_any() -> bool: return mine(0) or mine(1)
func my_chain(hand: int):
	var e = tents.get(key_of(_me(), hand))
	return e.ch if e != null else null
func pending(hand: int) -> bool: return _asked[hand] > 0.0 and _now() - float(_asked[hand]) < 2.0

# ---------------------------------------------------------------- client: asking
func ask(hand: int, on: bool) -> void:
	if hand < 0 or hand > 1: return
	stats.asked += 1; _asked[hand] = _now()
	_clog({"ev": "ask", "hand": hand, "on": on})
	if _auth(): _server_tent(_me(), hand, on)
	else: _tent_up.rpc_id(1, hand, on)

# ---------------------------------------------------------------- server
@rpc("any_peer", "reliable")
func _tent_up(hand: int, on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_tent(id, hand, on)

## "" = yes, else why not (tests read it)
func refusal(id: int, hand: int, on: bool) -> String:
	if hand < 0 or hand > 1: return "bad hand"
	if Net.online() and not Net.names.has(id): return "unknown sender"
	var has: String = Net.powers.mine() if (not Net.online() or id == _me()) else Net.powers.power_of(id)
	if on and has != "water": return "doesn't have water"
	var key := key_of(id, hand)
	if on and server_k.has(key): return "already out"
	if not on and not server_k.has(key): return "none out"
	return ""                                          # [spec Zeke 23:4x] FREE: no pool water needed, none taken

func _server_tent(id: int, hand: int, on: bool) -> void:
	var why := refusal(id, hand, on)
	if why == "" and on:
		server_k[key_of(id, hand)] = _now()
		stats.granted += 1; _clog({"ev": "granted", "id": id, "hand": hand})
		_send(id, hand, true)
		return
	if why == "" and not on: _return(id, hand, "dismiss"); return
	stats.refused += 1; _clog({"ev": "refused", "id": id, "hand": hand, "on": on, "why": why})
	_say_refused(id, "tentacle", why)
	if on and hand >= 0 and hand <= 1: _send_to(id, id, hand, false)   # (the asker stops waiting; a BAD hand gets no echo — water8c)

## it goes (a dismiss, a power switch, the player left): everyone sees it flow back into the pool (looks only — it was free)
func _return(id: int, hand: int, why: String) -> void:
	var key := key_of(id, hand)
	if not server_k.has(key): return
	server_k.erase(key)
	stats.returned += 1; _clog({"ev": "returned", "id": id, "hand": hand, "why": why})
	_send(id, hand, false)

func _send(id: int, hand: int, on: bool) -> void:
	_apply(id, hand, on)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != _me(): _tent_down.rpc_id(other, id, hand, on)

func _send_to(peer: int, id: int, hand: int, on: bool) -> void:
	if not Net.online() or peer == _me(): _apply(id, hand, on)
	else: _tent_down.rpc_id(peer, id, hand, on)

@rpc("authority", "reliable")
func _tent_down(id: int, hand: int, on: bool) -> void:
	if Net.is_server: return
	_apply(id, hand, on)

## everyone: the server's word on one tentacle
func _apply(id: int, hand: int, on: bool) -> void:
	if hand < 0 or hand > 1: return                           # (water8c-1121) never index _asked/hold/anchor with a bad hand
	var key := key_of(id, hand)
	if id == _me(): _asked[hand] = 0.0
	var e = tents.get(key)
	if not on:
		if e == null: return
		if not bool(e.gone):
			e.gone = true; e.gone_t = _now()
			_clog({"ev": "gone", "id": id, "hand": hand})
			if id == _me(): _let_go(hand, false)
		return
	if e == null or bool(e.gone):
		if e != null and is_instance_valid(e.get("mi")): (e.mi as Node).queue_free()
		if e != null and is_instance_valid(e.get("drips")): (e.drips as Node).queue_free()
		tents[key] = {"id": id, "hand": hand, "ch": null, "mode": 0, "mid_t": null, "tip_t": null, "t_rx": -1.0,
			"gone": false, "gone_t": -1.0, "mi": null, "im": null, "drips": null, "t0": _now()}
		_clog({"ev": "made", "id": id, "hand": hand})

func send_all_to(peer: int) -> void:
	for key in server_k:
		var e = tents.get(key)
		if e != null and not bool(e.gone): _tent_down.rpc_id(peer, int(e.id), int(e.hand), true)

## a player left (Powers.peer_gone)
func peer_gone(id: int) -> void:
	if _auth():
		for h in 2: _return(id, h, "left")
	for h in 2:
		var e = tents.get(key_of(id, h))
		if e != null:
			if is_instance_valid(e.get("mi")): (e.mi as Node).queue_free()
			if is_instance_valid(e.get("drips")): (e.drips as Node).queue_free()
			tents.erase(key_of(id, h))

## server: no tentacle outlives its power (a switch, a freeze-cut is the rig's own call); a vanished owner's comes back
func _sweep() -> void:
	for key in server_k.keys():
		var id := int(str(key).get_slice(":", 0)); var h := int(str(key).get_slice(":", 1))
		var has: String = Net.powers.mine() if (not Net.online() or id == _me()) else Net.powers.power_of(id)
		if has != "water": _return(id, h, "power")

var _ref_said := {}                    ## server: "id:kind:why" -> msec it was last printed (once per 5 s — the mp suite greps it)
func _say_refused(id: int, kind: String, why: String) -> void:
	var k := "%d:%s:%s" % [id, kind, why]; var now := Time.get_ticks_msec()
	if now - int(_ref_said.get(k, -100000)) < 5000: return
	_ref_said[k] = now
	if _ref_said.size() > 64: _ref_said.clear(); _ref_said[k] = now
	print("[tent] %s from %d refused: %s" % [kind, id, why])

# ---------------------------------------------------------------- the shape stream
@rpc("any_peer", "unreliable_ordered")
func _shape_up(hand: int, mid_at: Vector3, tip_at: Vector3, mode: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "tent"): return
	if hand < 0 or hand > 1 or not server_k.has(key_of(id, hand)): return
	var wc = _wc()
	var hp = wc._head_of(id) if wc else null
	if hp == null or not T.shape_ok(hp, mid_at, tip_at, mode): _clog({"ev": "shape_refused", "id": id}); _say_refused(id, "shape", "out of reach / bad numbers"); return
	_shape_rx(id, hand, mid_at, tip_at, mode)
	for other in Net.names.keys(): if other != id and other != _me(): _shape_down.rpc_id(other, id, hand, mid_at, tip_at, mode)

@rpc("authority", "unreliable_ordered")
func _shape_down(id: int, hand: int, mid_at: Vector3, tip_at: Vector3, mode: int) -> void:
	if Net.is_server: return
	_shape_rx(id, hand, mid_at, tip_at, mode)

func _shape_rx(id: int, hand: int, mid_at: Vector3, tip_at: Vector3, mode: int) -> void:
	var e = tents.get(key_of(id, hand))
	if e == null or id == _me(): return
	e.mid_t = mid_at; e.tip_t = tip_at; e.mode = mode; e.t_rx = _now()
	stats.shapes_rx += 1

func _stream_mine(hand: int, e: Dictionary) -> void:
	if not Net.online() or Net.is_server or e.ch == null: return
	var now := _now()
	if now - float(_send_t[hand]) < T.SHAPE_SEND_S: return
	_send_t[hand] = now
	_shape_up.rpc_id(1, hand, T.mid(e.ch), _drawn_tip(hand, e), int(e.mode))
	stats.shapes_tx += 1

# ---------------------------------------------------------------- MY chain (the rig calls this every physics tick)
## root/dir per hand (the palm + the hand's aim), trig per hand (the TIP GRAB button), g = gravity, exclude = my own bodies.
## → events [{ev: grab|anchor|fling|unanchor|drop|slap, hand, …}] (the rig buzzes + swings on them)
func step_mine(dt: float, roots: Array, dirs: Array, trig: Array, g: Vector3, exclude: Array[RID] = []) -> Array:
	var out := []
	var space := _space()
	for h in 2:
		var e = tents.get(key_of(_me(), h))
		if e == null: continue
		var root: Vector3 = roots[h]; var dir: Vector3 = dirs[h]
		e.root = root; e.dir = dir                                # (the retract follows my hand: _physics_process reads these)
		if e.ch == null: e.ch = T.chain_new(root, dir, 0.0); _sfx("tent_cast", root)
		if bool(e.gone): continue                                 # (retracting: _physics_process shrinks it into the palm)
		T.grow_step(e.ch, 1.0, dt, T.GROW_S)
		var pin = (anchor[h].at as Vector3) if anchor[h] != null else null
		T.chain_step(e.ch, root, dir, dt, g, pin)
		if space and pin == null: _collide(e.ch, space, exclude)
		_after_step(e)
		# the held prop: driven to the tip (critically damped), dropped past the leash
		if hold[h] != null:
			var hp = hold[h].prop
			if not is_instance_valid(hp) or (hp as Node).get("owner_peer") != null and Net.online() and int(hp.owner_peer) != _me() and not Props._pending_req.has(hp.prop_id):
				hold[h] = null; out.append({"ev": "drop", "hand": h, "why": "lost"})
			else:
				var gp: Vector3 = (hp as Node3D).global_transform * (hold[h].local as Vector3)
				if T.leash_broken(gp, T.tip(e.ch)):
					stats.leash_drops += 1; out.append({"ev": "drop", "hand": h, "why": "leash"}); _drop_prop(h, Vector3.ZERO)
				else:
					var rb := hp as RigidBody3D
					rb.sleeping = false
					rb.linear_velocity = PhysSafe.vel(T.drive_vel(gp, rb.linear_velocity, T.tip(e.ch), e.ch.tip_v, rb.mass), "water_tentacles.gd:step_mine")
					rb.angular_velocity *= 0.9                     # [demigod grabbedObjectAngularDrag] a held mug doesn't spin up
		# the trigger: held ⇒ the tip latches onto the FIRST thing it touches; let go ⇒ fling / let go of the world
		var tg: bool = bool(trig[h])
		if tg and hold[h] == null and anchor[h] == null and space and float(e.ch.grow) > 0.95:
			var ev := _try_grab(h, e, space, exclude)
			if not ev.is_empty(): out.append(ev)
		elif not tg and (hold[h] != null or anchor[h] != null):
			out.append(_let_go(h, true))
		e.mode = 1 if hold[h] != null else (2 if anchor[h] != null else 0)
		# the slap
		if space and anchor[h] == null: out.append_array(_slap(h, e, space, exclude))
		_stream_mine(h, e)
	return out.filter(func(x): return not (x as Dictionary).is_empty())

func _ex(exclude: Array[RID]) -> Array[RID]:
	var o: Array[RID] = exclude.duplicate(); o.append_array(test_exclude); return o

func _space() -> PhysicsDirectSpaceState3D:
	var vp := get_viewport() if is_inside_tree() else null
	return vp.world_3d.direct_space_state if vp and vp.world_3d else null

## THE CHAIN vs THE WORLD (8C water8c-1121, Zeke VR 11-21: "after whipping the floor the tip got STUCK UNDER THE GROUND").
## ROOT CAUSE (unit/water8c_whip_unit F1-F3): the only test was a ray last-tick → now per node from COLLIDE_FROM (4). A node
## the solver (distance passes / the bend, which also shifts q) or the un-collided base (nodes 2-3: a crouched slam) put UNDER
## the floor was never brought back: its next sweep starts under the floor — inside a slab (no hit from inside) or below a
## board, where the ray hits the UNDERSIDE and re-pins the node beneath it every tick (one whip freed itself, one didn't).
## THE CLASS FIX — two passes, from node 2:
##   1. the sweep (last tick → now): a node moving into a surface rests on it (its into-surface velocity is dropped)
##   2. LINE OF SIGHT from the palm: walking out from the palm, every node must be visible from the one before it — a surface
##      can never sit between two neighbours, so no node can ever be on the far side of one (lifted straight out onto it, or
##      onto the hit point if that's still hidden) and the chain can never stay stuck.
## (a pinned tip — the swing — skips this: step_mine only collides a free chain)
const _NO_SWEEP := 1e-5
var _rq: PhysicsRayQueryParameters3D = null
func _ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, ex: Array[RID]) -> Dictionary:
	if _rq == null: _rq = PhysicsRayQueryParameters3D.new(); _rq.collision_mask = Layers.WORLD
	_rq.from = a; _rq.to = b; _rq.exclude = ex
	return space.intersect_ray(_rq)

func _collide(ch: Dictionary, space: PhysicsDirectSpaceState3D, exclude: Array[RID]) -> void:
	var p: PackedVector3Array = ch.p; var q: PackedVector3Array = ch.q
	var n := p.size()
	var hits := []
	var ex := _ex(exclude)
	var free_at: Vector3 = p[0]                                   # the last point known to be in the open (the palm to start)
	for i in range(1, n):
		var hit_i := false
		if i >= T.COLLIDE_FROM and (p[i] - q[i]).length() >= _NO_SWEEP:          # 1. the sweep
			var hit := _ray(space, q[i], p[i], ex)
			if not hit.is_empty():
				var nn: Vector3 = hit.normal
				p[i] = (hit.position as Vector3) + nn * T.NODE_R
				var v: Vector3 = p[i] - q[i]; var vn := v.dot(nn)
				if vn < 0.0: q[i] += nn * vn                          # (rests: no velocity into the surface)
				hits.append({"i": i, "at": hit.position, "normal": nn, "collider": hit.collider}); hit_i = true
		var los := _ray(space, free_at, p[i], ex)                     # 2. line of sight from the open side
		if not los.is_empty():
			var nn: Vector3 = los.normal; var hp: Vector3 = los.position
			if i < T.COLLIDE_FROM: free_at = hp + nn * T.NODE_R; continue   # (the palm's own aim node is the hand's: never moved)
			var v_old: Vector3 = p[i] - q[i]
			var out: Vector3 = p[i] + nn * ((hp - p[i]).dot(nn) + T.NODE_R)   # straight out onto the surface …
			if not _ray(space, free_at, out, ex).is_empty(): out = hp + nn * T.NODE_R   # … or the hit point if that's hidden too
			p[i] = out
			q[i] = out - (v_old - nn * v_old.dot(nn))                 # keep the slide along it, never a launch off it
			if not hit_i: hits.append({"i": i, "at": hp, "normal": nn, "collider": los.collider})
		free_at = p[i]
	ch.p = p; ch.q = q
	ch.contact = hits

## the tip touches something: a loose prop ⇒ hold it · the world (a static surface) ⇒ an anchor (swing)
func _try_grab(h: int, e: Dictionary, space: PhysicsDirectSpaceState3D, exclude: Array[RID]) -> Dictionary:
	var at: Vector3 = T.tip(e.ch)
	var sq := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new(); sph.radius = T.TIP_R
	sq.shape = sph; sq.transform = Transform3D(Basis(), at)
	sq.collision_mask = Layers.PROPS | Layers.HELD; sq.exclude = _ex(exclude)
	for r in space.intersect_shape(sq, 8):
		var c = r.collider
		if c is RigidBody3D and "prop_id" in c and not (c.get("fixed") == true) and (c as RigidBody3D).mass <= T.GRAB_MAX_KG:
			if c.has_method("is_picked_up") and c.is_picked_up(): continue      # someone's hand has it
			var local: Vector3 = (c as Node3D).global_transform.affine_inverse() * at
			hold[h] = {"prop": c, "local": local}
			# OWNERSHIP, not a hand hold: props.gd's local_grabbed in CO-OP mode registers a server hand-hold that pulls the prop to
			# my HAND (it would fight the tentacle). A claim makes me its simulator (server: near_enough via what I own, not glued,
			# not held by anyone, not too heavy for one player) — the same path a thrown thing's contact uses.
			if Net.online() and not Net.is_server and int(c.owner_peer) != _me(): Props.claim_now(c)
			stats.grabs += 1; _clog({"ev": "grab", "hand": h, "prop": str(c.prop_id)})
			return {"ev": "grab", "hand": h, "prop": str(c.prop_id)}
	# the world: a contact the sweep found at the tip, or a static body within the tip radius
	var wa = null; var wb = null
	for c in e.ch.contact:
		if int(c.i) >= (e.ch.p as PackedVector3Array).size() - 2 and not WebSling.is_person(c.collider): wa = c.at; wb = c.collider; break
	if wa == null:
		sq.collision_mask = Layers.WORLD
		var rs := space.intersect_shape(sq, 4)
		for r in rs:
			if (r.collider is StaticBody3D or r.collider is CSGShape3D) and not WebSling.is_person(r.collider): wa = at; wb = r.collider; break
	if wa != null:
		anchor[h] = {"at": wa, "body": wb}
		stats.anchors += 1; _clog({"ev": "anchor", "hand": h, "at": wa})
		return {"ev": "anchor", "hand": h, "at": wa, "body": wb}
	return {}

## let go of what the tip holds. fling = the trigger came up (a prop flies at the tip's speed)
func _let_go(h: int, fling: bool) -> Dictionary:
	if hold[h] != null:
		var e = tents.get(key_of(_me(), h))
		var v: Vector3 = T.fling_vel(e.ch.tip_v) if fling and e != null and e.ch != null else Vector3.ZERO
		_drop_prop(h, v)
		if fling: stats.flings += 1
		return {"ev": "fling" if fling else "drop", "hand": h, "v": snappedf(v.length(), 0.01)}
	if anchor[h] != null:
		anchor[h] = null
		return {"ev": "unanchor", "hand": h}
	return {}

func _drop_prop(h: int, v: Vector3) -> void:
	var hp = hold[h].prop if hold[h] != null else null
	hold[h] = null
	if hp == null or not is_instance_valid(hp): return
	if v != Vector3.ZERO: (hp as RigidBody3D).linear_velocity = PhysSafe.vel(v, "water_tentacles.gd:_drop_prop")     # (I still simulate it: it flies on my copy, then settles back to the server)
	_clog({"ev": "fling" if v != Vector3.ZERO else "drop", "hand": h, "v": snappedf(v.length(), 0.01)})

## the tip (or the node before it) moving ≥ SLAP_MIN_MPS into a player / the dummy / a loose prop
func _slap(h: int, e: Dictionary, space: PhysicsDirectSpaceState3D, exclude: Array[RID]) -> Array:
	var ch: Dictionary = e.ch
	var tv: Vector3 = ch.tip_v
	if tv.length() < T.SLAP_MIN_MPS: return []
	var out := []
	var sq := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new(); sph.radius = T.TIP_R
	sq.shape = sph; sq.transform = Transform3D(Basis(), T.tip(ch))
	sq.collision_mask = Layers.WORLD | Layers.REMOTE_HAND | Layers.PROPS; sq.exclude = _ex(exclude)
	var now := _now()
	for r in space.intersect_shape(sq, 8):
		var c = r.collider
		if hold[h] != null and c == hold[h].prop: continue
		var key: String = Net.damage.target_key(c) if Net.damage else ""
		if key != "" and key != Net.damage.player_key(_me()):
			if now - float(_slap_cd.get(key, -1e9)) < T.SLAP_CD_S: continue
			_slap_cd[key] = now
			var dmg := T.slap_damage(tv.length())
			if dmg > 0.0:
				Net.damage.report_hit(key, dmg, "whip", T.tip(ch), "tent:%d" % h)
				stats.slaps += 1; _clog({"ev": "slap", "hand": h, "target": key, "dmg": snappedf(dmg, 0.01), "v": snappedf(tv.length(), 0.01)})
				_sfx("tent_slap", T.tip(ch))
				out.append({"ev": "slap", "hand": h, "target": key, "dmg": dmg})
		elif c is RigidBody3D and "prop_id" in c and not (c.has_method("is_picked_up") and c.is_picked_up()):
			var pk := "prop:" + str(c.prop_id)
			if now - float(_slap_cd.get(pk, -1e9)) < T.SLAP_CD_S: continue
			_slap_cd[pk] = now
			if Net.online() and not Net.is_server and int(c.owner_peer) != _me(): Props.claim_now(c)   # I hit it: I simulate it
			PhysSafe.impulse_at((c as RigidBody3D), T.slap_impulse(tv), T.tip(ch) - (c as Node3D).global_position, "water_tentacles.gd:_slap")
			stats.prop_slaps += 1; out.append({"ev": "slap", "hand": h, "target": pk, "dmg": 0.0})
			_sfx("tent_slap", T.tip(ch))
	if _slap_cd.size() > 64: _slap_cd.clear()
	return out

## the tip as DRAWN: on the held prop's grab point when holding (the free tip leads it a little)
func _drawn_tip(h: int, e: Dictionary) -> Vector3:
	if e.id == _me() and hold[h] != null and is_instance_valid(hold[h].prop):
		return (hold[h].prop as Node3D).global_transform * (hold[h].local as Vector3)
	return T.tip(e.ch)

# ---------------------------------------------------------------- everyone: others' chains + the looks
func _physics_process(delta: float) -> void:
	if _auth():
		_sweep_t += delta
		if _sweep_t >= SWEEP_S: _sweep_t = 0.0; _sweep()
	if tents.is_empty(): return
	var g := Vector3(0, -9.8, 0)
	for key in tents.keys():
		var e: Dictionary = tents[key]
		if int(e.id) == _me():
			if bool(e.gone):                                        # it flows back into my palm (rig or not), then to the pool
				if e.ch == null: _free(key); continue
				e.mode = 3
				var p0: Vector3 = e.get("root", (e.ch.p as PackedVector3Array)[0])
				var d0: Vector3 = e.get("dir", (e.ch.p as PackedVector3Array)[1] - (e.ch.p as PackedVector3Array)[0])
				T.grow_step(e.ch, 0.0, delta, T.RETRACT_S)
				T.chain_step(e.ch, p0, d0, delta, g)
				if float(e.ch.grow) <= 0.0: _free(key)
			continue
		if not step_others:
			if bool(e.gone): _free(key)                             # (nothing to draw: gone at once — never a leak in `tents`)
			continue
		var hx = _remote_hand(int(e.id), int(e.hand))
		if hx == null: continue
		var root: Vector3 = (hx as Transform3D).origin; var dir: Vector3 = -(hx as Transform3D).basis.z
		if e.ch == null: e.ch = T.chain_new(root, dir, 0.0); _sfx("tent_cast", root)
		T.grow_step(e.ch, 0.0 if bool(e.gone) else 1.0, delta, T.RETRACT_S if bool(e.gone) else T.GROW_S)
		var soft := {}
		if e.tip_t != null and _now() - float(e.t_rx) < T.SHAPE_TTL_S and not bool(e.gone):
			soft[T.NODES / 2] = e.mid_t; soft[T.NODES - 1] = e.tip_t
		var pin = e.tip_t if int(e.mode) == 2 and soft.size() > 0 else null      # anchored: the tip stays on the wall for everyone
		T.chain_step(e.ch, root, dir, delta, g, pin, soft, T.SOFT_K)
		if pin == null: collide_other(e)                         # (8C) my copy of THEIR whip never hangs through the floor either
		_after_step(e)
		if bool(e.gone) and float(e.ch.grow) <= 0.0: _free(key)

## (8C water8c-1121, the class: NO whip anywhere is ever drawn under a floor) an observer's copy of someone else's free whip gets
## the same two collision passes as the owner's (its streamed mid + tip are on top already; the nodes between hung free).
## The owner's own body is excluded (a remote body is a StaticBody3D on WORLD — its palm is inside it).
func collide_other(e: Dictionary) -> void:
	var sp := _space()
	if sp == null or e.get("ch") == null or bool(e.get("gone", false)): return
	var wc = _wc()
	var ex: Array[RID] = wc._owner_rids(int(e.id)) if wc and wc.has_method("_owner_rids") and int(e.id) != _me() else ([] as Array[RID])
	_collide(e.ch, sp, ex)

func _remote_hand(id: int, hand: int):
	if not Net.online(): return null
	var r = Net._remotes.get(id)
	if r == null or not is_instance_valid(r) or r._buf.is_empty(): return null
	return r._buf.back()[2 + hand]

func _free(key: String) -> void:
	var e = tents.get(key)
	if e == null: return
	if is_instance_valid(e.get("mi")): (e.mi as Node).queue_free()
	if is_instance_valid(e.get("drips")): (e.drips as Node).queue_free()
	if e.ch != null: _sfx("tent_back", (e.ch.p as PackedVector3Array)[0])
	# the water visibly flows back: hand → the owner's pool
	if not _headless and e.ch != null and is_inside_tree():
		var wc = _wc()
		var fr = wc._pool_frame(int(e.id)) if wc else null
		if fr != null:
			var to: Vector3 = W.pool_centre_view(fr[0], fr[1], float(wc.pools.get(int(e.id), 0.0)))
			FX.draw_stream(self, (e.ch.p as PackedVector3Array)[0], to, 0.5, 8)
	tents.erase(key); stats.freed += 1

## (7A rule, as the jets: "the held look stays LOCKED to the hand") the rig gives my palms every RENDER frame; the drawn chain
## is shifted so its base sits on the live palm, fading to no shift at the tip (the tip keeps its physics — no jump)
var _live_roots := [null, null]
var _live_f := -1
func set_live_roots(ats: Array) -> void: _live_roots = ats.duplicate(); _live_f = Engine.get_process_frames()

static func shift_to_root(pts: PackedVector3Array, live: Vector3) -> PackedVector3Array:
	var n := pts.size()
	if n < 2 or not live.is_finite(): return pts
	var d: Vector3 = live - pts[0]
	if d.length() > 0.5: return pts                                 # (a teleport frame: never stretch the drawn chain)
	for i in n: pts[i] += d * (1.0 - float(i) / float(n - 1))
	return pts

func _process(_delta: float) -> void:
	if _headless or tents.is_empty(): return
	var fresh: bool = Engine.get_process_frames() - _live_f <= 1
	for key in tents:
		var e: Dictionary = tents[key]
		if e.ch == null: continue
		if e.mi == null or not is_instance_valid(e.mi): _make_look(e)
		var pts: PackedVector3Array = (e.ch.p as PackedVector3Array).duplicate()
		if int(e.id) == _me():
			pts[pts.size() - 1] = _drawn_tip(int(e.hand), e)
			if fresh and _live_roots[int(e.hand)] != null and not bool(e.gone): pts = shift_to_root(pts, _live_roots[int(e.hand)])
		build_tube(e.im, pts, float(e.ch.grow))
		var fs = e.get("flow_sfx")
		if fs != null and is_instance_valid(fs):                      # (8C) the flowing sound follows the whip's middle + its speed
			var sp: float = (e.ch.tip_v as Vector3).length()
			var lv := clampf(sp / FLOW_FAST_MPS, 0.0, 1.0) * clampf(float(e.ch.grow), 0.0, 1.0)
			(fs as AudioStreamPlayer3D).global_position = pts[pts.size() / 2]
			(fs as AudioStreamPlayer3D).volume_db = lerpf((fs as AudioStreamPlayer3D).volume_db, lerpf(FLOW_DB_REST, FLOW_DB_FAST, lv), 0.2)

func _make_look(e: Dictionary) -> void:
	var im := new_tube_mesh()
	var mi := MeshInstance3D.new(); mi.mesh = im; mi.name = "Tentacle"
	mi.material_override = tube_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true; add_child(mi)
	mi.extra_cull_margin = 4.0                                   # (the mesh is in world space: the AABB moves with the hand)
	# drips off the tip while it moves (world-space particles: a whip leaves a trail of drops) — water_fx's own spray, ≤ 16
	var dr: GPUParticles3D = FX._spray("TentacleDrips", "drop", 16, 0.6, Vector2(0.2, 1.0), 60.0, 0.025, Vector3(0, -9.8, 0), 0.8)
	dr.emitting = false; dr.top_level = true; add_child(dr)
	e.mi = mi; e.im = im; e.drips = dr; stats.made += 1; FX.looks_made += 1
	e.flow_sfx = _flow_voice(mi)

static var _flow_st = null
func _flow_voice(parent: Node) -> AudioStreamPlayer3D:
	if _flow_st == null and ResourceLoader.exists(FLOW_SFX):
		_flow_st = load(FLOW_SFX)
		if _flow_st is AudioStreamOggVorbis: (_flow_st as AudioStreamOggVorbis).loop = true
	if _flow_st == null: return null
	var p := AudioStreamPlayer3D.new(); p.name = "FlowSound"; p.stream = _flow_st
	p.volume_db = FLOW_DB_REST; p.unit_size = FLOW_UNIT_M; p.max_distance = FLOW_MAX_M; p.attenuation_filter_cutoff_hz = FLOW_LOWPASS_HZ   # (kick8c-1121) soft + quiet
	parent.add_child(p); p.play()
	return p

static var _tube_mat: ShaderMaterial = null
static func tube_material() -> ShaderMaterial:
	if _tube_mat == null:
		_tube_mat = ShaderMaterial.new(); _tube_mat.shader = BlobShader
		_tube_mat.set_shader_parameter("tint", TINT); _tube_mat.set_shader_parameter("wobble", 0.35)
		_tube_mat.set_shader_parameter("amp", 0.2); _tube_mat.set_shader_parameter("flow_speed", 1.8)   # (lk7a) true-size tube: small, fast flow
	return _tube_mat

## the smooth chain the tube runs through: Catmull-Rom, SUBDIV samples per segment (+ the tip)
static func smooth(pts: PackedVector3Array, sub := SUBDIV) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := pts.size()
	if n < 2: return pts
	for i in n - 1:
		var p0: Vector3 = pts[maxi(i - 1, 0)]; var p1: Vector3 = pts[i]; var p2: Vector3 = pts[i + 1]; var p3: Vector3 = pts[mini(i + 2, n - 1)]
		for s in sub:
			var t := float(s) / float(sub)
			var t2 := t * t; var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(pts[n - 1])
	return out

## one tapered tube (world space) through pts, radius scaled by grow (a growing tentacle is thin) + a rounded tip.
## (8C water8c-1121, Zeke VR 11-21 "lag while the water whip is out") MEASURED base: 1.16 ms of GDScript per whip per RENDER
## frame (an ImmediateMesh, 1608 un-indexed vertices = 3216 per-vertex API calls) ⇒ two whips = 2.3 ms of the 11.1 ms frame.
## Now ONE INDEXED surface (rings × SIDES + the apex = 273 vertices; the index list is built once per ring count), the
## ring's cos/sin from a table, everything in packed arrays → one add_surface_from_arrays. Same shape, same normals, same
## winding (unit/water8c_whipperf_unit P1-P4, unit/water_tentacle_unit L1-L2).
static var _cs := PackedFloat32Array()
static var _sn := PackedFloat32Array()
static var _idx_cache := {}                                         ## ring count -> PackedInt32Array (static: 34 rings in play)
static func _tube_indices(n: int) -> PackedInt32Array:
	var got = _idx_cache.get(n)
	if got != null: return got
	var ix := PackedInt32Array()
	for i in n - 1:
		for s in SIDES:
			var a0 := i * SIDES + s; var a1 := i * SIDES + (s + 1) % SIDES
			var b0 := a0 + SIDES; var b1 := a1 + SIDES
			ix.append_array([a0, b0, a1, a1, b0, b1])                # (the ImmediateMesh's winding: front = clockwise from outside)
	var apex := n * SIDES
	for s in SIDES: ix.append_array([(n - 1) * SIDES + s, apex, (n - 1) * SIDES + (s + 1) % SIDES])
	_idx_cache[n] = ix
	return ix

static func new_tube_mesh() -> ArrayMesh: return ArrayMesh.new()

static func build_tube(am: ArrayMesh, pts: PackedVector3Array, grow := 1.0) -> int:
	am.clear_surfaces()
	var c := smooth(pts)
	var n := c.size()
	if n < 2 or (c[n - 1] - c[0]).length() < 0.01 and grow < 0.05: return 0
	if _cs.size() != SIDES:
		_cs.resize(SIDES); _sn.resize(SIDES)
		for s in SIDES: _cs[s] = cos(TAU * float(s) / float(SIDES)); _sn[s] = sin(TAU * float(s) / float(SIDES))
	var vs := PackedVector3Array(); vs.resize(n * SIDES + 1)
	var ns := PackedVector3Array(); ns.resize(n * SIDES + 1)
	var ref := Vector3.UP
	var gk := clampf(0.4 + 0.6 * grow, 0.0, 1.0)
	var inv := 1.0 / float(n - 1)
	var k := 0
	for i in n:
		var tg: Vector3 = (c[mini(i + 1, n - 1)] - c[maxi(i - 1, 0)])
		tg = tg.normalized() if tg.length() > 1e-6 else Vector3.FORWARD
		var nx := ref - tg * ref.dot(tg)                         # parallel transport: the ring never twists
		if nx.length() < 1e-4: nx = tg.cross(Vector3.RIGHT)
		nx = nx.normalized(); ref = nx
		var bx := tg.cross(nx).normalized()
		var r := T.radius_at(float(i) * inv) * gk
		var ci: Vector3 = c[i]
		for s in SIDES:
			var nv: Vector3 = nx * _cs[s] + bx * _sn[s]
			ns[k] = nv; vs[k] = ci + nv * r; k += 1
	# the rounded tip: a small cone cap past the last ring
	var tdir: Vector3 = (c[n - 1] - c[n - 2]).normalized() if (c[n - 1] - c[n - 2]).length() > 1e-6 else Vector3.FORWARD
	vs[k] = c[n - 1] + tdir * T.TIP_BULB * clampf(grow, 0.2, 1.0); ns[k] = tdir
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_NORMAL] = ns; arr[Mesh.ARRAY_INDEX] = _tube_indices(n)
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return (n - 1) * SIDES * 2 + SIDES
