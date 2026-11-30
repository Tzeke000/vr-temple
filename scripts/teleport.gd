class_name Teleport
## THE ONE TELEPORT (telesafe-1106, Zeke 11-06: "every teleport must be exempt AUTOMATICALLY — like a little plug-in into whatever
## teleport thing you make, so you don't have to do it manually every time").
##
## WHAT IS A TELEPORT: an INSTANT move of the local player — a city gate, a hub pad (Destinations), a Spleef round placement, the
## out-of-world rescue, sitting down / standing up, Iris's follow 'teleport-with', the headset re-anchor, the VR comfort teleport.
## WHAT IS NOT (Zeke 11-06 12:3x: "you're just moving from one place to another fast. It's still measured. It's not instant"):
## Lumen Tower's elevator and the Spleef lift are RIDES (tower_elevator.gd, lift_ride.gd) — continuous motion every physics tick,
## inside the server's head-travel budget, never through this file.
##
## HOW: every teleport calls Teleport.go() (or Teleport.move() for a rig-origin shift). go() moves the body (desktop
## CharacterBody3D / VR XR Tools PlayerBody / my bot's eye / any Node3D) AND tells the server where the head is about to land and
## why (Net.tp_claim → Net.tp_up). The server checks the claim (Net._tp_claim_ok: a pass it already granted, a registered landing
## spot, a rescue back to a place it saw you stand while its copy of you falls out of the world, Iris beside a player) and grants
## the head-travel pass, so the pose check (Net._head_ok) takes the hop at once — no 0.75 s "implausible hop" wait. USING THE API
## IS THE EXEMPTION: nothing to add to a list. A forged claim (no matching reason) is refused ("tp_refused") and the hop goes
## through the ordinary check, so the API is no free pass.
## VR: XR Tools' own PlayerBody.teleport (the comfort-teleport arc, mantling) emits player_teleported; rig_xr hooks it to
## Teleport.claim_vr, so even a teleport XR Tools does by itself is claimed (small steps < CLAIM_MIN_M are left to the budget).
##
## SERVER-ORDERED hops (Destinations' teleport_go, Spleef placements, a seat) call Teleport.grant(id, feet, reason) on the server
## before telling the client; the client then lands through go() as usual (its claim finds the pass already there).
##
## SOURCES: every fixed teleport in the world registers itself as it builds (register(): a name, a kind, where it lands, a `ride`
## Callable that triggers it for the local player exactly as walking into it would). The landing spot becomes a teleport spot the
## server lets a claimed hop onto; the list is what mp/teleports rides one by one (rig_iris ctl "teleports").
##
## THE GUARD (scripts/teleport_guard_test.gd, harness unit/teleport_guard_unit): a direct write to the player's position outside
## this file and the per-frame locomotion allowlist fails the unit run with "use Teleport.go".

const CLAIM_MIN_M := 2.0             ## a VR XR-Tools teleport shorter than this is just a step (the travel budget covers it)

## every teleport REASON the game uses (the fixed sources below carry theirs as a prefix: "gate …", "hub …"); mp/teleports rides each
const KINDS := {"gate": "a city gate (registered source)", "hub": "a Destinations pad (server-ordered, registered source)",
	"spleef place": "Spleef round start / out → spectators (server-ordered)", "rescue": "fell out of the world",
	"follow": "Iris's follow teleport-with (her bot)", "sit": "sitting down", "stand": "standing up",
	"reanchor": "VR headset re-anchor", "vr_teleport": "XR Tools' comfort-teleport arc / mantle", "test tower": "rig_iris ctl tower lift (test only)",
	"unstuck": "wrist menu ▸ Spawn — back to the temple spawn (server-ordered, b3s 11-07)",
	"admin": "a host (Iris's bot) moved a player to the spawn / to them (server-ordered, b3s 11-07)",
	"downed": "0 HP: after DOWN_S the server sends the player back to the temple spawn with full HP (server-ordered, u7a 11-15)"}

## name -> {kind, to (feet), face, ride: Callable, from (where it's triggered, or INF)}
static var sources := {}
static var count := 0                ## (tests) local teleports done through go()/move()
static var last := {}                ## (tests) the last one: {reason, from, to, t}
static var log_n := {}               ## (tests) reason -> count
static var _in_go := false           ## go() itself is teleporting the VR body: don't claim twice

## register a teleport source (every peer, as the world builds — the server too, so it knows the landing spot)
## spot = the landing is a fixed spot the server lets a claim onto (false for server-ordered sources: the server grants those)
## (integ3-1106) EXIT: `sources` holds ride lambdas that capture their node (city gates, hub pads). Left in a static var they
## are destroyed at GDScript teardown, after their script instances — glibc `corrupted size vs. prev_size` aborts (or a futex
## hang) on quit: bee 6/6 under load from the telesafe merge, 0/6 before it. Net (an autoload, so it leaves the tree only at
## shutdown) calls this from _exit_tree. Safe to call any time; the world re-registers as it builds.
static func reset() -> void:
	sources.clear(); last.clear(); log_n.clear(); _in_go = false

static func register(name: String, kind: String, to_feet: Vector3, ride: Callable = Callable(), from := Vector3.INF, face := Vector3.INF, spot := true) -> void:
	if not to_feet.is_finite(): return
	sources[name] = {"kind": kind, "to": to_feet, "face": face, "ride": ride, "from": from}
	if spot: Net.add_tp_spot(to_feet, from)

## (server) a hop the server itself orders / knows about. Valid GRANT_S: the client may build a whole city before it moves (Destinations
## .go awaits ensure_async) — the pass is for that one place the server itself chose, so a long life gives nothing away.
const GRANT_S := 90.0
static func grant(id: int, to_feet: Vector3, reason: String) -> void:
	if Net.is_server and id > 1: Net.head_pass(id, to_feet + Vector3(0, 1.5, 0), reason, GRANT_S)

## the head height over the feet for `me` right now (a giant's head is higher)
static func _head_off(me) -> float:
	if me != null and me.has_method("get_pose") and not ("_pos" in me):
		var h: Vector3 = me.get_pose()["head"].origin
		var feet: Vector3 = feet_of(me)
		if h.is_finite() and feet.is_finite() and h.y - feet.y > 0.2 and h.y - feet.y < 10.0: return h.y - feet.y
	return 1.5

## the local player's feet (desktop body / VR PlayerBody / my bot's eye − 1.5 m)
static func feet_of(me) -> Vector3:
	if me == null or not is_instance_valid(me): return Vector3.INF
	if "_pos" in me and "_target" in me: return (me._pos as Vector3) - Vector3(0, 1.5, 0)
	var b = me.get("body") if me.get("body") is Node3D else me
	return (b as Node3D).global_position if b is Node3D else Vector3.INF

## THE teleport: put the local player `me` with its feet at `at`, facing `face_to` (INF = keep the yaw), and tell the server.
## opts: {"eye": Vector3 (my bot: put the eye exactly here), "stop_fly": bool, "keep_basis": bool}
static func go(me, at: Vector3, face_to: Vector3, reason: String, opts := {}) -> void:
	if me == null or not is_instance_valid(me) or not at.is_finite(): return
	var from := feet_of(me)
	var head_up := _head_off(me)
	var yaw := NAN
	if face_to.is_finite():
		var f := face_to - at; f.y = 0
		if f.length() > 0.01: yaw = atan2(-f.x, -f.z)
	var head_at := at + Vector3(0, head_up, 0)
	if "_pos" in me and "_target" in me:                     # my bot (rig_iris): an eye that floats over the floor
		var p: Vector3 = opts.get("eye", at + Vector3(0, 1.5, 0))
		if me.has_method("teleported"): me.teleported(p - (me._pos as Vector3))   # (my hands come along — a pose sent before
		me._pos = p; me._target = p                                                #  they next move would put them 70 m back)
		me.global_position = p - Vector3(0, float(me.get("HOVER")) if me.get("HOVER") != null else 0.0, 0)
		if me.get("_knock_v") != null: me._knock_v = Vector3.ZERO
		if me.get("_puppet") is Array: me._puppet.clear()      # (a teleport ends any scripted motion — e.g. a test fall)
		head_at = p
	elif me is CharacterBody3D:                              # the desktop body
		me.velocity = Vector3.ZERO
		if me.get("_web") and me._web.any(): me._web.release_all(Vector3.ZERO)
		var fl = me.get("_fly")
		if fl != null and opts.get("stop_fly", false): fl.flying = false
		me.global_position = at
		if not is_nan(yaw) and "_yaw" in me: me._yaw = yaw; me._apply_look()
	elif me.get("body") != null and me.body.has_method("teleport"):   # the VR rig (XR Tools PlayerBody under the origin)
		var pw = me.find_child("PowerWebVR", true, false)
		if pw and pw.has_method("drop_all"): pw.drop_all()
		if pw and opts.get("stop_fly", false) and pw.get("fly") != null: pw.fly.flying = false
		me.body.velocity = Vector3.ZERO
		var bs: Basis = me.body.global_basis if opts.get("keep_basis", false) or is_nan(yaw) else Basis(Vector3.UP, yaw)
		_in_go = true
		me.body.teleport(Transform3D(bs, at))
		_in_go = false
	elif me is Node3D:
		(me as Node3D).global_position = at
	_note(reason, from, at)
	Net.tp_claim(head_at, reason)

## a teleport that shifts a node of the rig (the VR origin while seated, the desktop body onto / off a seat) to `to`; the head
## lands at `head_at` (INF = `to` + the current head height). The caller owns the rest of the state (collision, enabled flags).
static func move(node: Node3D, to: Vector3, reason: String, me = null, head_at := Vector3.INF) -> void:
	if node == null or not to.is_finite(): return
	var from := node.global_position
	node.global_position = to
	if not head_at.is_finite():
		head_at = to + Vector3(0, _head_off(me) if me != null else 1.5, 0)
	_note(reason, from, to)
	Net.tp_claim(head_at, reason)

## (rig_xr: PlayerBody.player_teleported) XR Tools moved the VR body by itself — the comfort teleport arc, a mantle step, the
## headset re-anchor. Claim it like any other teleport (go() itself sets _in_go: no double claim).
static func claim_vr(rig, delta: Transform3D) -> void:
	if _in_go or rig == null or delta.origin.length() < CLAIM_MIN_M: return
	var b = rig.get("body")
	if not (b is Node3D): return
	var at: Vector3 = (b as Node3D).global_position
	_note("vr_teleport", at - delta.origin, at)
	Net.tp_claim(at + Vector3(0, _head_off(rig), 0), "vr_teleport")

static func _note(reason: String, from: Vector3, to: Vector3) -> void:
	count += 1
	log_n[reason] = int(log_n.get(reason, 0)) + 1
	last = {"reason": reason, "from": from, "to": to, "t": Time.get_ticks_msec() / 1000.0}

## (tests / rig_iris ctl "teleports") the registry as plain data
static func describe() -> Dictionary:
	var out := {}
	for n in sources:
		var s: Dictionary = sources[n]
		out[n] = {"kind": s.kind, "to": [s.to.x, s.to.y, s.to.z], "from": [s.from.x, s.from.y, s.from.z] if (s.from as Vector3).is_finite() else null,
			"ride": (s.ride as Callable).is_valid()}
	return {"sources": out, "count": count, "by_reason": log_n, "last": {"reason": last.get("reason", ""),
		"to": [last.to.x, last.to.y, last.to.z] if last.has("to") else null}}

## (tests) trigger a registered source for the local player, exactly as walking into it would
static func ride(name: String) -> bool:
	var s = sources.get(name)
	if s == null or not (s.ride as Callable).is_valid(): return false
	(s.ride as Callable).call()
	return true
