extends RefCounted
## BOT SIGHT (b7a_botsight-1116, 7A §8 — Zeke 11-15 22:35/22:36 in VR: "look at what I'm holding in my left hand" and Iris
## couldn't: her state had no held items per person and props_near was empty). What Iris's bot (rig_iris.gd _state) reads
## about THINGS: a name + a stable id + a one-line description for every prop, who holds it (per hand), and every live
## power cast/effect per owner. Pure functions over what this peer ALREADY has (Props._props, the replicated co-op
## holders, the powers' world-side modules) — NO new network traffic.
##
## WHY props_near was empty on the night (read from the code, the trigger itself not reproduced): _state kept a prop only
## within PROP_NEAR_OLD_M = 4 m of my EYE (people: 25 m) — following Zeke at the default 3 m with my eye floating above, his
## hands sat at ~3–4.5 m, so the thing in his hand fell out (and anything across a room never showed). Now: props within
## SIGHT (PROP_SIGHT_M, line of sight) + ANYTHING held by a person I can see, top-N by distance.
const PROP_NEAR_OLD_M := 4.0           ## (the old cut — the unit's before/after)
const PROP_SIGHT_M := 15.0             ## props I list (line of sight; people stay SIGHT_M)
const PROPS_MAX := 20                  ## top-N props by distance (= the old cap: every prop the old 4 m list showed is still in;
                                       ## held-by-a-visible-person ones always kept)
const CASTS_MAX := 6                   ## live casts listed per owner
const DESC_MAX := 64                   ## chars
const HANDS := ["L", "R", "U", "D"]    ## co-op grab_key hand index → name (U/D = my cable arms)
const HAND_NEAR_M := 0.35              ## no co-op holder record: an owned prop this close to one of its owner's hands = held

## a short readable name: the prop's label (armory/training set one), else its id without the room prefix / copy number
static func name_of(p) -> String:
	if p.has_meta("label"): return str(p.get_meta("label")).to_lower()
	var s := str(p.prop_id)
	for pre in ["armory_", "train_", "range_", "pa_", "spleef_", "chess_", "ff_", "float_"]:
		if s.begins_with(pre): s = s.substr(pre.length()); break
	var parts := s.split("_", false)
	if parts.size() > 1 and parts[parts.size() - 1].is_valid_int(): parts.remove_at(parts.size() - 1)
	var n := " ".join(parts)
	if n == "" or (n.begins_with("p") and n.substr(1).is_valid_int()):        # world.gd's anonymous "p12" crates
		var mp := str(p.get("model_path")) if p.get("model_path") != null else ""
		n = mp.get_file().get_basename().replace("_", " ") if mp != "" else str(p.get("shape_kind")) if p.get("shape_kind") != null else "thing"
	return n

## gun | bow | arrow | melee | shield | ammo | power-item | prop
static func kind_of(p) -> String:
	if p.has_meta("sight_kind"): return str(p.get_meta("sight_kind"))
	var sc = p.get_script()
	var path: String = sc.resource_path if sc != null else ""
	var f := path.get_file()
	if f in ["firearm.gd", "laser_gun.gd", "sonic_gun.gd"]: return "gun"
	if f in ["firearm_mag.gd", "firearm_shell.gd"] or p.has_meta("sonic_cell"): return "ammo"
	if p.is_in_group("bow"): return "bow"
	if p.is_in_group("arrow_item"): return "arrow"
	if p.has_meta("power_item"): return "power-item"
	var b := str(p.get_meta("blunt", ""))
	if b == "gun": return "gun"
	if b == "shield": return "shield"
	if p.has_meta("melee") or b in ["blade", "haft", "mace"]: return "melee"
	return "prop"

## one line: the prop's own description (armory maker line) else material · mass (+ docked/fixed)
static func desc_of(p) -> String:
	var d := ""
	if p.has_meta("desc"): d = str(p.get_meta("desc"))
	else:
		d = "%s, %.1f kg" % [str(p.material_name).replace("_", " "), float(p.mass)]
	if p.get("docked") == true: d += ", on its rack"
	elif p.get("fixed") == true: d += ", fixed"
	return d.substr(0, DESC_MAX)

static func describe(p) -> Dictionary:
	return {"id": str(p.prop_id), "name": name_of(p), "kind": kind_of(p), "desc": desc_of(p)}

## the compact form for a HAND: {id, name, kind, desc}
static func held_row(p) -> Dictionary:
	return describe(p)

## who holds what, from what I already have: prop id -> [[peer, hand_name], …]. Co-op on (the default): the server's holder
## records (Props.holders — every client gets them, remote_avatar.gd draws hands from them). Co-op off: a prop owned by a
## peer whose hand is within HAND_NEAR_M of it (my best guess; labelled by the caller).
static func holders_map(props: Dictionary, coop: bool, holders: Dictionary, hands_of: Dictionary) -> Dictionary:
	var out := {}
	if coop:
		for pid in holders:
			for r in holder_rows(holders[pid]):
				var hi := int(r[1])
				if not out.has(pid): out[pid] = []
				out[pid].append([int(r[0]), HANDS[hi] if hi >= 0 and hi < HANDS.size() else str(hi)])
		return out
	for pid in props:
		var p = props[pid]
		var who := int(p.owner_peer)
		if not hands_of.has(who): continue
		var hs: Array = hands_of[who]
		for i in hs.size():
			if (hs[i] as Vector3).distance_to(p.global_position) < HAND_NEAR_M:
				out[pid] = [[who, HANDS[i]]]; break
	return out

## per person: {L: row|null, R: row|null}
static func held_of(peer: int, props: Dictionary, hmap: Dictionary) -> Dictionary:
	var out := {"L": null, "R": null}
	for pid in hmap:
		for h in hmap[pid]:
			if int(h[0]) == peer and (h[1] == "L" or h[1] == "R") and props.has(pid): out[h[1]] = held_row(props[pid])
	return out

## a shared cast's members are "peer:hand" keys
static func _member(mem, id: int) -> bool:
	for m in mem: if str(m).split(":")[0] == str(id): return true
	return false

## holder records as [[peer, hand], …]: a client's latest holders_down rows [[peer, hand, grip], …], or the SERVER's {key: grip}
## (key = peer·COOP_HANDS + hand) — so a local/offline world with co-op on reads right too
static func holder_rows(h) -> Array:
	var out := []
	if h is Dictionary:
		for k in h: out.append([int(k) / 4, int(k) % 4])
	elif h is Array:
		for r in h: out.append([int(r[0]), int(r[1])])
	return out

static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]

## every LIVE power cast/effect owned by `id`, as {id, what, at?, hand?} — from the world-side modules on THIS peer
## (water tentacles FIRST — per hand: out / holding / anchored / flowing back + tip; then earth rocks, fire balls + flames,
## ice balls/icicles + pillars + blizzard, skate trail, water parcels + pool, webs, loose strands, shared casts). Capped at CASTS_MAX, newest kinds first in a fixed order.
static func casts_of(pw, id: int, my_key := -1) -> Array:
	var out := []
	if pw == null: return out
	var hn := func(h) -> String: return "L" if int(h) == 0 else "R"
	var earth = pw.get("earth")
	if earth != null:
		for rid in earth.rocks:
			var r: Dictionary = earth.rocks[rid]
			if int(r.get("owner", -1)) != id: continue
			var at = r.get("pos")
			var b = r.get("body"); var lk = r.get("look")
			if b is Node3D and is_instance_valid(b): at = (b as Node3D).global_position
			elif lk is Node3D and is_instance_valid(lk): at = (lk as Node3D).global_position
			var k := str(r.get("kind", "rock"))
			out.append({"id": "rock:%s" % str(rid), "what": "earth " + k + (" (shield)" if k == "wall" else ""), "at": _v(at) if at is Vector3 else null})
	var fire = pw.get("fire")
	if fire != null:
		for bid in fire.balls:
			var f: Dictionary = fire.balls[bid]
			if int(f.get("id", -1)) == id: out.append({"id": "fireball:%s" % str(bid), "what": "fireball (tier %s)" % str(f.get("tier", 1)), "at": _v(f.pos) if f.get("pos") is Vector3 else null})
		for key in fire.flames:
			var f: Dictionary = fire.flames[key]
			if int(f.get("id", -1)) == id: out.append({"id": "flame:%s" % str(key), "what": "flame %s" % str(f.get("mode", "")), "hand": hn.call(f.get("hand", 0))})
		for cid in fire.coops:
			if _member(fire.coops[cid].get("members", []), id): out.append({"id": "firecoop:%s" % str(cid), "what": "shared fire cast (tier %s)" % str(fire.coops[cid].get("tier", 1))})
	var ice = pw.get("ice")
	if ice != null:
		for iid in ice.ices:
			var c: Dictionary = ice.ices[iid]
			if int(c.get("id", -1)) == id: out.append({"id": "ice:%s" % str(iid), "what": "ice %s" % str(c.get("tier", "")), "at": _v(c.pos) if c.get("pos") is Vector3 else null})
		for cid in ice.coops:
			if _member(ice.coops[cid].get("members", []), id): out.append({"id": "icecoop:%s" % str(cid), "what": "shared mega ice ball (tier %s)" % str(ice.coops[cid].get("tier", 1))})
	var ist = pw.get("ice_streams")
	if ist != null:
		for pid in ist.pillars:
			var c: Dictionary = ist.pillars[pid]
			if int(c.get("owner", -1)) == id: out.append({"id": "icepillar:%s" % str(pid), "what": "ice pillar", "at": _v(c.base) if c.get("base") is Vector3 else null})
		if ist.seen.has(id) and not (ist.seen[id].get("list", []) as Array).is_empty(): out.append({"id": "blizzard:%d" % id, "what": "blizzard (%d streams)" % (ist.seen[id].list as Array).size()})
	var sk = pw.get("skate")
	if sk != null:
		for ck in sk.chains:
			if int(sk.chains[ck].get("owner", -1)) == id: out.append({"id": "skate:%s" % str(ck), "what": "ice skating trail"})
	var wa = pw.get("water")
	if wa != null:
		for k in wa.parcels:
			var c: Dictionary = wa.parcels[k]
			if int(c.get("owner", -1)) == id: out.append({"id": "water:%s" % str(k), "what": "water %s" % str(c.get("kind", "shot")), "at": _v(c.pos) if c.get("pos") is Vector3 else null})
		var u := float(wa.pools.get(id, 0.0))
		if u > 0.0: out.append({"id": "pool:%d" % id, "what": "water pool %.1f u" % u})
	# (bm7a, audit W6) WATER TENTACLES (water_tentacles.gd): per hand — out / holding a prop / anchored / flowing back, + the tip
	var trows := []                                       # (listed FIRST: they last, and CASTS_MAX would cut them behind water shots)
	var wt = pw.get("tentacles")
	if wt != null and wt.get("tents") is Dictionary:
		var me_k: int = int(pw.my_key()) if pw.has_method("my_key") else my_key
		for tk in wt.tents:
			var e: Dictionary = wt.tents[tk]
			if int(e.get("id", -1)) != id or bool(e.get("gone", false)): continue
			var h := int(e.get("hand", 0))
			var modes := ["out", "holding", "anchored", "flowing back"]
			var md := clampi(int(e.get("mode", 0)), 0, modes.size() - 1)
			var tip = null
			var ch = e.get("ch")
			if ch is Dictionary and ch.get("p") is PackedVector3Array and not (ch.p as PackedVector3Array).is_empty(): tip = (ch.p as PackedVector3Array)[(ch.p as PackedVector3Array).size() - 1]
			elif e.get("tip_t") is Vector3: tip = e.tip_t
			var row := {"id": "tentacle:%s" % str(tk), "what": "water tentacle (%s)" % modes[md], "hand": hn.call(h), "state": modes[md], "at": _v(tip) if tip is Vector3 else null}
			if id == me_k and h >= 0 and h < 2:                # my own: what the tip holds / where it's anchored (only the owner knows)
				var hd = wt.hold[h] if wt.get("hold") is Array else null
				if hd is Dictionary and is_instance_valid(hd.get("prop")): row["holding"] = str(hd.prop.get("prop_id"))
				var an = wt.anchor[h] if wt.get("anchor") is Array else null
				if an is Dictionary and an.get("at") is Vector3: row["anchored_at"] = _v(an.at)
			trows.append(row)
	out = trows + out
	if pw.has_method("webs_of"):
		for w in pw.webs_of(id): out.append({"id": "web:%d:%s" % [id, hn.call(w[0])], "what": "web line", "hand": hn.call(w[0]), "at": _v(w[1]) if w[1] is Vector3 else null})
	var st = pw.get("strands")
	if st != null:
		for sid in st.loose:
			if int(st.loose[sid].get("owner", -1)) == id: out.append({"id": "strand:%s" % str(sid), "what": "loose web strand"})
	if out.size() > CASTS_MAX: out = out.slice(0, CASTS_MAX) + [{"more": out.size() - CASTS_MAX}]
	return out

## props I list: within PROP_SIGHT_M and seen (see_fn(at) -> bool), plus anything a VISIBLE person holds wherever it is;
## nearest first, PROPS_MAX. rows: {id, name, kind? (absent = "prop"), desc? (absent = just material + kg), dist_m, at, material, kg, held_by_peer, held_by?: [name, hand] | [[name, hand], …],
## holders? (co-op raw [[peer, hand]]), arrow_on? (a bow)}
static func props_rows(props: Dictionary, me: Vector3, see_fn: Callable, hmap: Dictionary, names: Dictionary, visible_peers: Array, raw_holders = null) -> Array:
	var rows := []
	for pid in props:
		var p = props[pid]
		if not is_instance_valid(p): continue
		var at: Vector3 = p.global_position
		var d: float = at.distance_to(me)
		var held_vis := false
		var hb := []
		for h in hmap.get(pid, []):
			hb.append([str(names.get(int(h[0]), "peer %d" % int(h[0]))), h[1]])
			if int(h[0]) in visible_peers: held_vis = true
		if not held_vis and (d > PROP_SIGHT_M or not (d < 0.8 or see_fn.call(at))): continue
		var row := describe(p)
		row["dist_m"] = snappedf(d, 0.01); row["at"] = [snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)]
		row["material"] = p.material_name; row["kg"] = snappedf(p.mass, 0.01); row["held_by_peer"] = p.owner_peer   # (the old fields: harness tests read them; held_by_peer = the SIMULATING peer)
		if row.kind == "prop": row.erase("kind")                        # (size) the default kind is implied
		if not p.has_meta("desc") and p.get("docked") != true and p.get("fixed") != true: row.erase("desc")   # (size) = material + kg, already here
		if p.is_in_group("bow") and p.get("_nocked") != null: row["arrow_on"] = p._nocked.visible
		if raw_holders != null: row["holders"] = holder_rows(raw_holders.get(pid, []))
		if not hb.is_empty(): row["held_by"] = hb if hb.size() > 1 else hb[0]
		row["_k"] = d - (1000.0 if held_vis else 0.0)       # held by someone I see: always in, first
		rows.append(row)
	rows.sort_custom(func(a, b): return a._k < b._k)
	rows = rows.slice(0, PROPS_MAX)
	rows.sort_custom(func(a, b): return a.dist_m < b.dist_m)
	for r in rows: r.erase("_k")
	return rows
