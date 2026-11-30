extends RefCounted
## SHARED CHARGE-UP + RELEASE (powersfw-1110, list: VR-241) — the plumbing every registry power with a cast uses
## (power_registry.gd: casts [{gesture: trigger_hold_release}]). Pure logic: no nodes, no input reading, so a unit suite
## drives it with numbers. The VR rig (power_web_vr.gd) feeds it each hand's trigger value; the cast it returns goes to
## the SERVER (powers.gd cast()), which re-checks it.
##
## Per hand (fire spec 11-09: "formation starts immediately … about 1.5 s"; "release before ready: fizzles, cannot be
## thrown"; "the 1.5 s is a readiness gate, not a delay before anything appears"):
##   IDLE --trigger ≥ PRESS--> FORMING (progress 0→1 over charge_s, visible from the first frame)
##   FORMING --held charge_s--> READY (held as long as you like)
##   FORMING --trigger ≤ RELEASE--> IDLE  + event "fizzle"
##   READY   --trigger ≤ RELEASE--> IDLE  + event "cast" (tier = hands joined when it was released)
## Chatter: PRESS / RELEASE hysteresis (a trigger wobbling between them changes nothing) + a release has to last
## RELEASE_HOLD_S before it counts (one noisy dip never fizzles a charge).

const PRESS := 0.75
const RELEASE := 0.35
const RELEASE_HOLD_S := 0.05

var power := ""                          ## the power these hands charge (registry id); change it = everything drops
var hands := [{}, {}]                    ## per hand: {state, t, low_t, tier}
var _reg = preload("res://scripts/power_registry.gd")

func _init(p := "") -> void:
	set_power(p)

func set_power(p: String) -> void:
	power = p
	for i in hands.size(): hands[i] = {"state": "IDLE", "t": 0.0, "tt": 0.0, "got": [], "low_t": 0.0, "tier": 1}

func state(i: int) -> String: return str(hands[i].state)

## may this hand join (or stay in) a merge? READY, or still FORMING toward a merged tier it already joined — without the
## second half a pair flip-flops every frame: merged → tier 2 re-gates to FORMING → not ready → unmerged → tier 1 → READY …
func merge_ready(i: int) -> bool:
	var h: Dictionary = hands[i]
	return h.state == "READY" or (h.state == "FORMING" and int(h.tier) > 1)

## 0..1 formation progress (what a visual would grow with)
func progress(i: int) -> float:
	var h: Dictionary = hands[i]
	if h.state == "READY": return 1.0
	if h.state != "FORMING": return 0.0
	return clampf(float(h.tt) / maxf(_reg.charge_s(power, int(h.tier)), 0.001), 0.0, 1.0)

## advance hand i by dt with its trigger value (0..1). joined = hands merged with this one (1 alone, 2, 3, 4 — see
## group_hands). TIER CLOCK (fire-1112, spec "two hand mega: 3 s from valid MERGE START"; "four hand: 5.5 s from four
## hands together — do not add the 3 s"): each tier keeps its own clock tt that restarts when the hand moves UP to a tier
## it hasn't reached; a ball is never ready for a tier whose own hold it hasn't met. Moving DOWN to a tier this hand
## already reached (4 → 2, or apart → 1) = READY at once; a 3rd hand keeps tier 2 and its clock (spec).
## held_s = the whole hold since trigger-down. Returns "" or an event {ev: fizzle|cast|ready|start, hand, tier, held_s}.
## accrue=false PAUSES the tier clock (fire, Zeke 11-12: a mega charges ONLY while every hand on it holds its trigger —
## a merged pair with one hand resting stands still, keeping what it earned).
## rate (fb8a-1118 §1, fire DRAWING from a fire source) multiplies the tier clock — 1 = the normal charge.
func tick(i: int, dt: float, trigger: float, joined := 1, accrue := true, rate := 1.0) -> Dictionary:
	var h: Dictionary = hands[i]
	if power == "" or not _reg.casts(power):
		if h.state != "IDLE": set_power(power)
		return {}
	var tier: int = maxi(_reg.tier_of(power, joined), 1)
	match str(h.state):
		"IDLE":
			if trigger >= PRESS:
				h.state = "FORMING"; h.t = 0.0; h.tt = 0.0; h.got = []; h.low_t = 0.0; h.tier = tier
				return {"ev": "start", "hand": i, "tier": tier, "held_s": 0.0}
		"FORMING", "READY":
			if trigger <= RELEASE:
				h.low_t = float(h.low_t) + dt
				if float(h.low_t) < RELEASE_HOLD_S: return {}
				var ev := "cast" if h.state == "READY" else "fizzle"
				var out := {"ev": ev, "hand": i, "tier": int(h.tier), "held_s": float(h.t)}
				h.state = "IDLE"; h.t = 0.0; h.tt = 0.0; h.got = []; h.low_t = 0.0
				return out
			h.low_t = 0.0
			h.t = float(h.t) + dt
			if accrue: h.tt = float(h.tt) + dt * maxf(rate, 1.0)
			if tier != int(h.tier):
				var up: bool = tier > int(h.tier)
				h.tier = tier
				if tier in h.got: h.state = "READY"                       # back down to a tier it already earned
				elif up: h.state = "FORMING"; h.tt = 0.0                   # up-tier: earn it, from the merge start
			if h.state == "FORMING" and float(h.tt) >= _reg.charge_s(power, int(h.tier)):
				h.state = "READY"
				if not (int(h.tier) in h.got): h.got.append(int(h.tier))
				return {"ev": "ready", "hand": i, "tier": int(h.tier), "held_s": float(h.t)}
	return {}

## undo a "cast" event: the hand's ball is still there, READY at that tier (fire, Zeke 11-12: a READY ball let go without a
## throwing motion STAYS in the palm). Feed it trigger 1.0 while it rests or the next tick casts it again.
func restore(i: int, ev: Dictionary) -> void:
	var tier := maxi(int(ev.get("tier", 1)), 1)
	var got := [1] if tier == 1 else [1, tier]
	hands[i] = {"state": "READY", "t": float(ev.get("held_s", 0.0)), "tt": 0.0, "got": got, "low_t": 0.0, "tier": tier}

## drop ONE hand's charge now, nothing is cast (fire: the trigger let go while jetting / fisting)
func drop(i: int) -> void:
	hands[i] = {"state": "IDLE", "t": 0.0, "tt": 0.0, "got": [], "low_t": 0.0, "tier": 1}

## drop everything (a power switch, the menu opened) — held charges just end, nothing is cast
func cancel_all() -> void:
	set_power(power)

## which charging hands merge (co-op aware: keys can be "peer:hand"). hands = [{key, pos: Vector3, ready: bool}].
## Ready palms within dist of each other join one group (chained); a group holds at most 4 hands. DETERMINISTIC: keys
## are sorted first and pairs are visited in that order, so the same input always gives the same groups and two casts
## never trade hands back and forth (spec: "use a deterministic pairing rule … don't let competing casts steal hands").
## Returns groups of keys, each sorted; singles are groups of 1.
static func group_hands(hs: Array, dist: float) -> Array:
	var items := hs.duplicate()
	items.sort_custom(func(a, b): return str(a.key) < str(b.key))
	var group_of := {}                       ## key -> group index
	var groups: Array = []
	for i in items.size():
		var a: Dictionary = items[i]
		if not bool(a.get("ready", false)): continue
		for j in range(i + 1, items.size()):
			var b: Dictionary = items[j]
			if not bool(b.get("ready", false)): continue
			if (a.pos as Vector3).distance_to(b.pos) > dist: continue
			var ga = group_of.get(a.key); var gb = group_of.get(b.key)
			if ga == null and gb == null:
				groups.append([a.key, b.key]); group_of[a.key] = groups.size() - 1; group_of[b.key] = groups.size() - 1
			elif ga != null and gb == null and groups[ga].size() < 4:
				groups[ga].append(b.key); group_of[b.key] = ga
			elif gb != null and ga == null and groups[gb].size() < 4:
				groups[gb].append(a.key); group_of[a.key] = gb
			# both already grouped (or a full group): keep them where they are — first pairing wins
	for it in items: if not group_of.has(it.key): groups.append([it.key])
	for g in groups: g.sort()
	groups.sort_custom(func(a, b): return str(a[0]) < str(b[0]))
	return groups
