extends RefCounted
## POWER REGISTRY (powersfw-1110, Zeke 11-10: "the framework for all of the elements that will eventually be there, and
## then if we want other powers besides elements, the framework for that as well"; list: VR-241).
## Every power is DATA: res://data/powers/<id>.json, menu order in res://data/powers/index.json. powers.gd builds its
## LIST from here, so web + flight are registry entries too (their behaviour still lives in web_sling.gd / flight.gd /
## power_web_vr.gd — the registry only names them). Shape borrowed from Unreal GAS (ability = data + tags, effects
## separate) and Blade & Sorcery's per-spell JSON with a shared charge class (research/powers_framework_2026-11-10.md).
##
## A definition:
##   id, name, desc ("Desktop: …\nVR: …", what the menu shows), category (element | mobility | utility),
##   element (tag or ""), status (live = real behaviour | stub = placeholder cast only), proposal (true = Iris's idea,
##   NOT in Zeke's spec yet), slot (main — ONE main power at a time | addon — stacks on top of whichever main power is
##   picked; flight is the only one, Zeke 11-10: "everyone only has one power at a time except flight"), tags, color [r,g,b],
##   charge_s (hold time before a 1-hand cast is ready), tiers {"1"|"2"|"4": {charge_s}} (hand-count tiers; 3 hands use
##   tier 2 — fire spec), coop_merge + merge_dist_m, casts [{gesture, effect}], immunities (DECLARED while equipped —
##   nothing enforces them until a damage system exists), conflicts, notes.

const DIR := "res://data/powers/"
const CATEGORIES := ["element", "mobility", "utility"]
const STATUSES := ["live", "stub"]
const STUB_SUFFIX := " (coming soon)"   ## (u7a) how a placeholder (status stub) is named in the menus (was " (preview)")
## (u7a) words a LIVE power's desc may not use (they describe a placeholder) — validate() + unit/powerlabels7a_unit
const STUB_WORDS := ["PREVIEW", "framework only", "placeholder", "(building)", ", building)"]
const TIER_KEYS := ["1", "2", "4"]
const GESTURES := ["trigger_hold_release", "tentacle_wall_grip"]   ## (7A) + the water tentacle cast (power_web_vr _water_tentacles)
const SLOTS := ["main", "addon"]
const EFFECTS := ["placeholder_puff", "water_tentacle"]

static var _defs := {}            ## id -> Dictionary
static var _order: Array = []     ## ids in menu order
static var _errors: Array = []    ## what the last load refused (tests read this)
static var _loaded := false

static func load_all(force := false) -> void:
	if _loaded and not force: return
	_loaded = true; _defs = {}; _order = []; _errors = []
	var idx = _read_json(DIR + "index.json")
	if not idx is Dictionary or not idx.get("order") is Array:
		_errors.append("index.json missing or has no order"); return
	for id in idx.order:
		var d = _read_json(DIR + str(id) + ".json")
		if not d is Dictionary: _errors.append("%s: missing or not an object" % id); continue
		var why := validate(d, str(id))
		if why != "": _errors.append("%s: %s" % [id, why]); continue
		_defs[str(id)] = _normalise(d); _order.append(str(id))

static func _read_json(path: String):
	if not FileAccess.file_exists(path): return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

## "" = a good definition, else why not
static func validate(d: Dictionary, file_id := "") -> String:
	for k in ["id", "name", "desc", "category", "status", "slot"]:
		if not d.has(k) or not d[k] is String: return "needs %s (string)" % k
	if file_id != "" and d.id != file_id: return "id %s doesn't match its file" % d.id
	if d.id == "" or d.id.length() > 24 or not d.id.is_valid_identifier(): return "bad id"
	if not d.category in CATEGORIES: return "unknown category %s" % d.category
	if not d.status in STATUSES: return "unknown status %s" % d.status
	if not d.slot in SLOTS: return "slot must be main (one main power at a time) or addon (stacks: flight)"
	if d.slot == "addon" and d.status != "live": return "an addon must be live (no preview addons)"
	if d.status == "live":
		for w in STUB_WORDS:
			if str(d.desc).findn(w) >= 0: return "a LIVE power's desc says '%s' (that describes a placeholder)" % w
	if str(d.desc).split("\n").size() != 2: return "desc must be 'Desktop: …\\nVR: …'"
	if d.category == "element" and str(d.get("element", "")) == "": return "an element needs its element tag"
	var tiers = d.get("tiers", {})
	if not tiers is Dictionary: return "tiers must be an object"
	for k in tiers:
		if not k in TIER_KEYS: return "tier %s (only 1 / 2 / 4)" % k
		if not tiers[k] is Dictionary or float(tiers[k].get("charge_s", -1)) <= 0.0: return "tier %s needs charge_s > 0" % k
	if d.status == "stub":
		if not tiers.has("1"): return "a stub needs tier 1"
		var casts = d.get("casts", [])
		if not casts is Array or casts.is_empty(): return "a stub needs a cast"
		for c in casts:
			if not c is Dictionary or not str(c.get("gesture")) in GESTURES or not str(c.get("effect")) in EFFECTS: return "bad cast %s" % str(c)
		var col = d.get("color")
		if not col is Array or col.size() != 3: return "a stub needs color [r,g,b]"
	if bool(d.get("coop_merge", false)) and float(d.get("merge_dist_m", 0.0)) <= 0.0: return "coop_merge needs merge_dist_m"
	return ""

static func _normalise(d: Dictionary) -> Dictionary:
	var o := d.duplicate(true)
	for k in ["tags", "immunities", "conflicts", "casts"]: if not o.get(k) is Array: o[k] = []
	if not o.get("tiers") is Dictionary: o["tiers"] = {}
	o["proposal"] = bool(o.get("proposal", false)); o["coop_merge"] = bool(o.get("coop_merge", false))
	return o

static func ids() -> Array:
	load_all(); return _order.duplicate()

static func has(id: String) -> bool:
	load_all(); return _defs.has(id)

static func def(id: String) -> Dictionary:
	load_all(); return _defs.get(id, {})

static func errors() -> Array:
	load_all(); return _errors.duplicate()

## powers.gd's LIST shape: {"" : No power, id: {name, desc}, …} in menu order (web + flight first, as before)
static func as_list() -> Dictionary:
	load_all()
	var o := {"": {"name": "No power", "desc": "Just you."}}
	for id in _order: o[id] = {"name": _defs[id].name + (STUB_SUFFIX if _defs[id].status == "stub" else ""), "desc": _defs[id].desc}
	return o

## (flystack-1110) an ADD-ON power (slot addon) stacks on the one main power instead of replacing it — flight
static func is_addon(id: String) -> bool:
	return str(def(id).get("slot", "")) == "addon"

## the ids that are a MAIN pick (one at a time), in menu order
static func mains() -> Array:
	load_all(); return _order.filter(func(id): return _defs[id].slot == "main")

## the ADD-ON ids (flight), in menu order
static func addons() -> Array:
	load_all(); return _order.filter(func(id): return _defs[id].slot == "addon")

## the PREVIEW powers (status stub = a placeholder puff only), in menu order
static func previews() -> Array:
	load_all(); return _order.filter(func(id): return _defs[id].status == "stub")

## (u7a-ui-1115, Zeke 11-15 22:48) what the WRIST's More ▸ cycles: the PLAYABLE element powers (status live, slot main —
## fire, water, earth today). It used to cycle previews() — the stubs — which (a) offered the placeholders (Zeke landed on
## "Light" cycling blind) and (b) kept fire/earth/water marked "stub" so the wrist would still list them, which made the
## menus call real powers "preview — not yet". Web has its own wrist button; placeholders stay in Settings ▸ Powers,
## labelled STUB_SUFFIX. A new element goes live by flipping its status — the wrist picks it up from here.
static func wrist_cycle() -> Array:
	load_all(); return _order.filter(func(id): return _defs[id].status == "live" and _defs[id].slot == "main" and _defs[id].category == "element")

## does this power cast with the shared charge/release plumbing (power_cast.gd)?
static func casts(id: String) -> bool:
	return not def(id).get("casts", []).is_empty()

## hold time for a tier (hands joined: 1, 2, 3 → tier 2, 4+ → tier 4), falling back to the nearest lower tier it has
static func charge_s(id: String, hands := 1) -> float:
	var d := def(id)
	var t: Dictionary = d.get("tiers", {})
	for k in ["4", "2", "1"]:
		if int(k) <= tier_for(hands) and t.has(k): return float(t[k].charge_s)
	return float(d.get("charge_s", 1.5))

## fire spec: 4 hands = the 4 tier, 3 hands keep the 2 tier, 2 = 2, 1 = 1
static func tier_for(hands: int) -> int:
	if hands >= 4: return 4
	if hands >= 2: return 2
	return 1 if hands >= 1 else 0

## the best tier a power actually HAS for this many hands (a power without a 2/4 tier stays at 1)
static func tier_of(id: String, hands: int) -> int:
	var t: Dictionary = def(id).get("tiers", {})
	for k in [4, 2, 1]:
		if k <= tier_for(hands) and t.has(str(k)): return k
	return 0
