extends RefCounted
## ONE CATCH SYSTEM for every element's ball (powers8d-1121, DK-8D-0 — Zeke in VR 11-21 20:19–20:33: "they are all the exact same
## movements … the exact same technical system", the only difference = element gating: water users catch water, fire users fire).
## Fire (fire_casts.gd) and water (water_casts.gd) both call THIS for: which incoming ball a move takes (lag-compensated), the
## armed catch's ETA, the return/backwash direction (ALONG THE PUNCH, Zeke 20:33), the return boost, the no-despawn-while-held
## rule, the remote-ball latency lead, and the success FEEDBACK (flash + sound + haptic buzz, Zeke 20:25/20:29).
## Pure maths + two tiny engine reads (ENet RTT, the rig's haptics); no nodes of its own.
const PowerFx := preload("res://scripts/power_fx.gd")

# ---------------------------------------------------------------- latency (Zeke 20:33: the drawn ball ~1–1.2 m BEHIND the real one)
const LEAD_MAX_S := 0.25               ## never extrapolate a remote ball further than this (a stalled link must not fling looks)
const REWIND_MAX_S := 0.3              ## the server never rewinds a catch check further back than this
const REWIND_PAD_S := 0.05             ## + the catcher's own frame / recogniser latency
static var test_lead_s := -1.0         ## tests: ≥ 0 = the client's one-way lead (a fake RTT/2)
static var test_rtt := {}              ## tests: peer id -> RTT seconds (the server's view)

## the ENet round trip to `peer` (seconds) as THIS process sees it; 0 when unknown / offline
static func rtt_s(peer: int) -> float:
	if test_rtt.has(peer): return float(test_rtt[peer])
	var mp = Engine.get_main_loop().root.multiplayer if Engine.get_main_loop() is SceneTree else null
	if mp == null or not (mp.multiplayer_peer is ENetMultiplayerPeer): return 0.0
	var pp = (mp.multiplayer_peer as ENetMultiplayerPeer).get_peer(peer)
	if pp == null: return 0.0
	return clampf(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 1000.0, 0.0, 1.0)

## CLIENT: how far (seconds) the server's ball is AHEAD of a spawn/redirect message that just arrived = one-way latency
## (RTT/2). A remote ball is drawn advanced by this, so it sits where the SERVER's ball is now (earth's rocks only ever
## extrapolated from the arrival time — this is the missing transit). 0 on the server / offline.
## + ONE physics tick: measured (mp/powers8dmp, 60 ms one-way, settled link) the led ball still sat one tick (~0.11–0.14 m at
## 12 m/s) behind the server's — the server's ball has already taken its first step when the client's first step happens.
static func lead_s() -> float:
	if test_lead_s >= 0.0: return minf(test_lead_s, LEAD_MAX_S)
	if not Net.online() or Net.is_server: return 0.0
	# (fix9a5-1124) the +1 physics tick is REAL — restored. projsync-1122 dropped it because mp/projsyncmp read every kind ~0.11–0.19 m
	# AHEAD, but that suite stamped the CLIENT frame-true and the SERVER at its answer time (a tick after its ball stepped) ⇒ the
	# server sample was extrapolated a tick short ⇒ a one-tick "ahead" bias. With BOTH sides frame-true (mp7a_test _pw_prev) and
	# no tick: fire −0.116 / water −0.082 / ice −0.100 m BEHIND at 10 m/s (= one 90 Hz tick); powers8dmp D2 went red on main.
	return minf(rtt_s(1) * 0.5 + 1.0 / float(maxi(Engine.physics_ticks_per_second, 1)), LEAD_MAX_S)

## (projsync-1122, DK-9 — measured mp/projsyncmp RENDER=1: a RENDERING client's physics clock ran at 0.62× wall time (fps ~26 with
## stalls), so a remote ball advanced per physics tick fell ~1.2 m BEHIND the server's in the catch window — Zeke's "about a meter"
## — while a headless client was within 0.1 m.) CLIENT, a REMOTE ball / parcel / ice ball that flies on its own: advance it by the
## WALL-CLOCK time since its last advance, not by the physics delta — the server's ball keeps flying in real time whatever this
## peer's frame rate does. The server (auth) keeps its physics delta (it IS the truth). Only the drawn copy changes.
const WALL_DT_MAX := 0.25              ## a longer gap (a stall / a hidden window) is advanced at most this per tick (no 5 m leap)
static var _wall_off = null            ## A/B (mp/projsyncmp): env IRIS_WALL_DT=0 ⇒ the old physics-delta advance (stamps still kept)
static func wall_dt(b: Dictionary, delta: float, auth: bool) -> float:
	if auth: return delta
	var now := Time.get_ticks_usec() / 1e6
	var last: float = float(b.get("w_last", now - delta))
	b["w_last"] = now
	if _wall_off == null: _wall_off = OS.get_environment("IRIS_WALL_DT") == "0"
	if _wall_off: return delta
	return clampf(now - last, 0.0, WALL_DT_MAX)

## SERVER: how far back a catcher's move should look — they reacted to a ball drawn at the server's position (lead) but their
## move then took one more one-way trip to arrive ⇒ the ball has moved RTT/2 further; + a pad for their frame. 0 offline.
static func rewind_s(catcher: int) -> float:
	if not test_rtt.has(catcher) and (not Net.online() or catcher == Net.powers.my_key()): return 0.0
	return minf(rtt_s(catcher) * 0.5 + REWIND_PAD_S, REWIND_MAX_S)

## distance from `head` to the stretch a ball covered over the last `rewind` seconds ([pos − vel·rewind, pos]) — a catch /
## parry check against WHERE THE CATCHER SAW IT, not only where the server has it now (lag compensation)
static func seg_dist(head: Vector3, pos: Vector3, vel: Vector3, rewind: float) -> float:
	if rewind <= 0.0 or not vel.is_finite() or vel.length() < 1e-4: return pos.distance_to(head)
	var a := pos - vel * rewind
	var ab := pos - a
	var u := clampf((head - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return (a + ab * u).distance_to(head)

## THE PICK, every element: the nearest incoming ball within r of the head (lag-compensated), not the mover's own, not held,
## and ok for `can` (the element's own tier/kind rule). items = {key: {pos, vel, held?}}; owner_key = the field naming the
## thrower ("id" fire, "owner" water). → [key, distance] or [-1, INF]
static func pick(items: Dictionary, me: int, head: Vector3, r: float, owner_key: String, rewind := 0.0, can := Callable()) -> Array:
	var best = -1; var bd := INF
	for k in items:
		var b: Dictionary = items[k]
		if b.has("held") or int(b.get(owner_key, -1)) == me or b.get("pred", false): continue
		if typeof(k) == TYPE_INT and int(k) < 0: continue
		if can.is_valid() and not bool(can.call(b)): continue
		var d := seg_dist(head, b.get("pos", Vector3.INF), b.get("vel", Vector3.ZERO), rewind)
		if d <= r and d < bd: best = k; bd = d
	return [best, bd]

## ARMED: the soonest incoming ball (same filters) that reaches `r` of the head within `arm_s` → [key, eta] or [-1, INF]
static func pick_armed(items: Dictionary, me: int, head: Vector3, r: float, arm_s: float, owner_key: String, can := Callable()) -> Array:
	var best = -1; var be := INF
	for k in items:
		var b: Dictionary = items[k]
		if b.has("held") or int(b.get(owner_key, -1)) == me or b.get("pred", false): continue
		if typeof(k) == TYPE_INT and int(k) < 0: continue
		if can.is_valid() and not bool(can.call(b)): continue
		var e := eta(b.get("pos", Vector3.INF), b.get("vel", Vector3.ZERO), head, r)
		if e <= arm_s and e < be: best = k; be = e
	return [best, be]

## seconds until a ball at p moving v (straight) comes within r of head; INF if it never does (passes wide / flies away)
static func eta(p: Vector3, v: Vector3, head: Vector3, r: float) -> float:
	if not p.is_finite() or not v.is_finite(): return INF
	var rel := p - head
	if rel.length() <= r: return 0.0
	var a := v.dot(v)
	if a < 1e-6: return INF
	var b := 2.0 * rel.dot(v)
	var c := rel.dot(rel) - r * r
	var disc := b * b - 4.0 * a * c
	if disc < 0.0: return INF
	var t0 := (-b - sqrt(disc)) / (2.0 * a)
	return t0 if t0 >= 0.0 else INF

# ---------------------------------------------------------------- return / backwash: ALONG THE PUNCH (Zeke 20:32–33 decision)
const PUNCH_MAX_OFF_DEG := 75.0        ## a "punch" further than this off where the head looks is not trusted (look instead)
static var _rec = null
## the direction + start point of a RETURN. earth's Straight is ONE snapshot (one hand fully extended, fingers forward): the
## PUNCHING hand = the one reaching furthest out along the look; the ball flies along that fist's FINGER axis (the recogniser's
## own hand_dirs — what the pose matches on), from just in front of it. A multi-step move whose hand clearly travelled uses
## the travel instead. Nothing usable ⇒ where the head looks (the old rule). steps = [[dt, head, left, right, floor_y], …]
## → {dir, from (INF = keep the ball's spot), hand}
static func punch(steps: Array) -> Dictionary:
	var last: Array = steps.back()
	var head: Transform3D = last[1]
	var look := -head.basis.z
	if look.length() < 0.5: look = Vector3.FORWARD
	look = look.normalized()
	var out := {"dir": look, "from": Vector3.INF, "hand": -1}
	var hands: Array = [last[2] as Transform3D, last[3] as Transform3D]
	var hand := 0 if (hands[0].origin - head.origin).dot(look) >= (hands[1].origin - head.origin).dot(look) else 1
	# (projsync-1122, DK-9 — Zeke VR 11-22 22:31–22:35: returns "keep going to the LEFT", the punch lands "UP and to the LEFT, not
	# where my fist is when it's aimed at the last second"; fire AND water). The old rule aimed a multi-step move along the fist's
	# TRAVEL since the move began (a punch at something in front of your face is a cross: the fist travels forward AND inward + up)
	# and started the ball 0.25 m along it. Every test sent ONE snapshot (→ the finger-axis branch), so the travel branch every
	# real player hits was never tested. NOW: only the FINAL pose counts — the punching fist's finger axis (the recogniser's own
	# hand_dirs: what the Straight is matched on), the ball leaving just in front of that fist. [headset check owed: Zeke]
	if _rec == null: _rec = load("res://scripts/pose_recognizer.gd").new()
	var dir := aim_calibrated(head, (_rec.hand_dirs(hands[hand], "left" if hand == 0 else "right")[0] as Vector3).normalized(), hand)
	if not dir.is_finite() or dir.dot(look) < cos(deg_to_rad(PUNCH_MAX_OFF_DEG)): return out
	out.dir = dir; out.from = (hands[hand] as Transform3D).origin + dir * PUNCH_FROM_M; out.hand = hand
	return out

## (projsync-1122) THE TEMPLATE'S OWN AIM, taken out. The recogniser's STRAIGHT (RUMBLE's pose) holds the lead fist's finger axis
## 6.4° INWARD + 2.8° UP of the look (it converges ~0.75 m in front of the face — RUMBLE never aims by the fist, it flies along
## the look yaw). Aiming by that axis = Zeke's "up and to the LEFT" on every right-hand return. So the axis is measured relative to
## the textbook pose: a textbook Straight flies exactly where I look, a fist turned 10° right of the textbook flies 10° right.
static var _aim_off := {}              ## hand -> Vector2(yaw, pitch) radians of the template's finger axis in the head's yaw frame
static func template_aim_off(hand: int) -> Vector2:
	if _aim_off.has(hand): return _aim_off[hand]
	if _rec == null: _rec = load("res://scripts/pose_recognizer.gd").new()
	var hd := Transform3D(Basis(), Vector3(0, _rec.target_head_y("straight"), 0))
	var off := Vector2.ZERO
	for mir in [false, true]:
		var w: Dictionary = _rec.target_world("straight", mir, hd, 0.0)
		var hs: Array = [w.left as Transform3D, w.right as Transform3D]
		var lead := 0 if (hs[0].origin - hd.origin).dot(Vector3.FORWARD) >= (hs[1].origin - hd.origin).dot(Vector3.FORWARD) else 1
		if lead != hand: continue
		var d: Vector3 = (_rec.hand_dirs(hs[lead], "left" if lead == 0 else "right")[0] as Vector3).normalized()
		off = Vector2(atan2(d.x, -d.z), asin(clampf(d.y, -1.0, 1.0)))
	_aim_off[hand] = off
	return off
## dir (a fist's finger axis, world) → the same axis with the template's offset removed, in the head's yaw frame
static func aim_calibrated(head: Transform3D, dir: Vector3, hand: int) -> Vector3:
	if not dir.is_finite() or dir.length() < 1e-4: return dir
	var fwd := -head.basis.z; fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 1e-4 else Vector3.FORWARD
	var right := fwd.cross(Vector3.UP).normalized()
	var off := template_aim_off(hand)
	var yaw := atan2(dir.dot(right), dir.dot(fwd)) - off.x
	var pitch := clampf(asin(clampf(dir.y, -1.0, 1.0)) - off.y, -PI * 0.49, PI * 0.49)
	return (fwd * cos(yaw) * cos(pitch) + right * sin(yaw) * cos(pitch) + Vector3.UP * sin(pitch)).normalized()

const PUNCH_FROM_M := 0.12             ## the ball leaves just in front of the fist (was 0.25 m along the travel = visibly off the fist)

const RETURN_BOOST := 1.25             ## [Zeke 20:26 "a little extra power boost"] a returned / backwashed ball × this …
const BOOST_WINDOW_S := 3.0            ## … ONLY if the return / backwash / hold-throw comes within this of the catch/hold start
                                       ## (BASE, base_t) — Zeke Discord 11-21 ~22:5x. Later = normal power. Fire + water share it.
## is a release at `now` of a ball taken at `base_t` boosted? (the one gate for fire's return/throw + water's wash/throw)
static func boosted(base_t: float, now: float) -> bool: return now - base_t <= BOOST_WINDOW_S + 1e-6

# ---------------------------------------------------------------- held: never despawns (Zeke 20:29)
## a held / controlled ball is in someone's possession: no time limit, no range limit while held — it ends only if its holder
## leaves / loses the power / lets go. Its lifetime + travel restart on release (the callers zero t + travel).
const HOLD_LIMIT := false

# ---------------------------------------------------------------- FEEDBACK (Zeke 20:25: "I don't know if I'm actually parrying")
## every successful catch / control / parry / backwash / return: a FLASH where it happened, the element's SOUND, and — on the
## mover's own client — a haptic BUZZ in both hands. Called on EVERY peer by the element's broadcast (headless: logged only).
const FLASH := {"fire": Color(1.0, 0.6, 0.15), "water": Color(0.35, 0.7, 1.0), "earth": Color(0.6, 0.45, 0.3), "ice": Color(0.75, 0.9, 1.0)}
const BUZZ := {"catch": ["knock", 0.9], "hold": ["knock", 0.9], "parry": ["hit_buzz", 0.8], "return": ["hit_buzz", 1.0], "wash": ["hit_buzz", 1.0]}
static var fb_log: Array = []          ## tests: {ev, element, actor, at, buzz}
## (projsync-1122, DK-9 — Zeke VR 11-22 22:35:03 "the catch-success effect spawns NOWHERE NEAR where the ball was when I caught it")
## WHERE A CATCH / HOLD / CONTROL / PARRY / RETURN / WASH FLASH GOES: at the MOVER'S HAND — the hand nearest the ball — not the
## ball's server position (a catch fires as the ball crosses CATCH_R 1.75 m of the head; the server's ball then sits up to ~1.75 m
## out while the player sees the effect of THEIR hand's move). hands = the mover's hand positions ([] = unknown ⇒ the ball's spot);
## a hand farther than FX_HAND_MAX_M from the ball (a stale / missing pose) keeps the ball's spot. Every element calls this.
const FX_HAND_MAX_M := 2.6
static func fx_at(ball_at: Vector3, hands: Array) -> Vector3:
	var best := ball_at; var bd := INF
	for h in hands:
		if not (h is Vector3) or not (h as Vector3).is_finite(): continue
		var d := (h as Vector3).distance_to(ball_at)
		if d < bd: bd = d; best = h
	return best if bd <= FX_HAND_MAX_M else ball_at

static func feedback(ctx: Node, ev: String, element: String, at: Vector3, actor: int) -> void:
	var mine: bool = Net.powers != null and actor == int(Net.powers.my_key())
	fb_log.append({"ev": ev, "element": element, "actor": actor, "at": at, "buzz": mine}); if fb_log.size() > 64: fb_log.pop_front()
	if mine:
		var bz: Array = BUZZ.get(ev, ["knock", 0.8])
		Haptics.play("L", str(bz[0]), float(bz[1])); Haptics.play("R", str(bz[0]), float(bz[1]))
	if DisplayServer.get_name() == "headless" or ctx == null or not ctx.is_inside_tree() or not at.is_finite(): return
	var w: Node = Net.world if Net.world and Net.world.is_inside_tree() else ctx
	PowerFx.puff(w, at, FLASH.get(element, Color.WHITE), 2 if ev in ["parry", "return", "wash"] else 1)
