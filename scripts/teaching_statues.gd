extends Node3D
## TEACHING STATUES (8D DK-8D-1, statues8d-1121, list: DK-8D-1 — Zeke 11-21 08:05 "one statue per move of EVERY power except
## the web power, in the temples, ACTING THE MOVE OUT", "make it for 8D"). One stone statue per move — a whole figure WITH ARMS
## (two-bone IK shoulder → elbow → wrist) whose stone hands loop the real gesture, so a player learns it by copying, like a
## mirror. Each statue stands on a low pedestal with a small stone PLAQUE: the move's name + its input.
## (statfix8d-1121, Zeke 11-22 "the model for the statues shouldn't change") THE FIGURE IS THE COURT STATIONS' OWN: power_temple's
## stone figure (figure_parts: legs, hips, torso, neck, head — NO arms, its marble), built by the SAME figure_mesh(), whose
## GREEN GHOST HANDS (the temple's own make_hand meshes) loop the move. A press lights the ghost hand in the button's colour.
##
## ONE SOURCE OF TRUTH — nothing here invents a pose:
##   · every move a temple already teaches: the statue bakes that temple's OWN demo keys (temple.station_keys → key_world, the
##     exact transforms its ghost hands play): earth = pose_recognizer targets of data/poses/earth.json; fire / water / ice =
##     data/temples/{fire,water}.json evaluated over the powers' own constants. Change a move there and the statue follows.
##   · the BENDING moves that have no temple station (they are earth gestures meaning something else per element):
##     fire_bend.MOVE_OF_SET (catch = Ball, return = Straight, parry = Parry) and water_bend.MOVE_OF_SET (backwash = Base → Ball
##     → Straight, water parry, hold left / right) — posed from earth.json through the same recogniser + earth_temple.demo_keys.
##   · the water FOUR-FIST whole punch (water_bend.four_fist: two players' whole punches together) = two statues playing the
##     water temple's own "dump" keys side by side.
## Guards (harness unit/teaching_statues_unit): every move of every gesture table has a statue; every recogniser statue's own
## hands, copied as a mirror, FIRE its move (and nothing else); every button statue's hands sit on its temple's demo; every
## statue's figure + hands ARE the court stations' model (S4); plaques fit; nothing overlaps.
##
## SELF-CONTAINED: this node is a CHILD of a temple (attach(temple)); it never edits the temple. Where the row stands is the
## PLACEMENT table (court-local, sized off the temple's own W / D) — the 8D temple enlargement (temples8d) re-anchors by
## editing that table / anchor() only. Cost per temple: 1 pedestal mesh (no shadow) + 1 figure mesh + 2 ghost-hand MultiMeshes
## (left / right, the press tint rides the instance colour), plaques (1 mesh + 1 label each, ≤ 18 m); the hands animate only
## within DEMO_M of the local player.

const Rec := preload("res://scripts/pose_recognizer.gd")
const ETS := preload("res://scripts/earth_temple.gd")
const PT := preload("res://scripts/power_temple.gd")
const FB := preload("res://scripts/fire_bend.gd")
const WB := preload("res://scripts/water_bend.gd")
const Practice := preload("res://scripts/earth_practice.gd")

const FIG_H := PT.FIG_H                  ## the head (headset) height the demo keys are made for — statue-local, feet at 0
const MOVE_T := PT.MOVE_T                ## the glide between two keys (the temples' own)
const PED_H := 0.10                      ## the pedestal under the feet (the statue's feet frame sits on its top)
const PED_R := 0.36
const DEMO_M := 14.0
const VIS_M := 30.0
const PLAQUE := Vector3(0.72, 0.44, 0.05)
## (temple9-1123, DK-9-T, Zeke VR 11-22 23:49 "the nameplate is aiming at the crotch, I have to look under it") the plaque is a
## LECTERN at EYE LEVEL beside the figure (never in front of its hands), upright, facing the reader: centre PLAQUE_AT statue-local
const PLAQUE_AT := Vector3(0.85, 1.45, -0.1)
const PLAQUE_POST := 0.08                ## the lectern's post (stone, solid)
## (temple9-1123) Zeke 22:15:35 + 22:15:50 "stand in the CIRCLE in front of a statue … the green guides … the way ALL the statues
## should teach": every statue gets the courts' try-it circle in front of it (statue-local, the visitor's side −Z)
const PAD_AT := Vector3(0.0, 0.0, -1.35)
const PAD_R := 0.5
const STONE := Color(0.93, 0.9, 0.84)        ## the pedestal's stone (the FIGURE is power_temple.figure_material())
const GLOW := {"trigger": Color(1.0, 0.62, 0.2), "grip": Color(0.3, 0.8, 1.0), "face": Color(0.85, 0.45, 1.0),
	"low": Color(0.85, 0.45, 1.0), "stick": Color(0.45, 1.0, 0.5)}

## PLACEMENT (court-local: the temple node's frame, gate = local +Z, the court W × D round the origin). (statwall9d-1127, Zeke
## VR 11-27 15:39 "why did we put the helper statues NOT against the wall with the rest of them?") the statues stand AGAINST the
## walls like the stations: `in` m in from a side wall (front corner → back) or the back wall (middle → doorway), facing into the
## court, in the gaps keep_out() leaves between the station pads, walks, doorways and the WelcomeStand. spacing m per slot.
const PLACEMENT := {"in": 1.1, "corner": 0.5, "spacing": 1.9}   # corner: the first slot's edge this far from the front wall
const WALK_R := 0.3                      ## a walker's radius: the capsule FT4/WT4 sweep from the court centre to each pad
const PAIR_W := 1.75                     ## a co-op pair's slot width, in slots
const PAIR_DX := 0.95                    ## the four-fist pair: feet this far apart (the temples' co-op pairs keep THEIR spacing)

var temple: Node3D = null
var element := ""
var entries: Array = []                  ## [{move, covers, name, how, conv, rec_sets, presses, figs: [{keys, xf}], slot, t, …}]
var demo_on := true                      ## (tests) false ⇒ posed only by pose_at()
var hand_mm := {}                        ## side → MultiMeshInstance3D (one instance per figure: the temple's own ghost hand mesh)
var hand_conv := "ghost"                 ## the frame the temple's hand mesh is made in: "ctrl" (earth's practice hand) | "ghost"
var _hand_off := {}                      ## side → the mesh's transform inside the temple's hand node
var _rec = null                          ## the recogniser the bending statues are posed with (H/S = the figure's)
var in_gym := false                      ## (int8dw-1121) true = the rows stand on the gym's teaching rows (else the court columns)
## (temple9-1123, DK-9-T, Zeke VR 11-22 22:11 + 22:14:34 "the statues inside the gym are NOT needed — already in the temple, and
## better in the temple") ONE place per move: a move a court STATION teaches (circle + green guide + board) gets NO statue; only
## the moves no station has (the bending moves, the four-fist pair) stand here, inside the TEMPLE court (never in the gym).
## Tests may flip these to the old behaviour.
var with_stations := false
var use_gym := false

## add the statues to a BUILT temple (after its _ready: its stations exist). Returns the node.
static func attach(t: Node3D) -> Node3D:
	var n: Node3D = load("res://scripts/teaching_statues.gd").new()
	n.name = "TeachingStatues"
	n.temple = t
	t.add_child(n)
	return n

func _ready() -> void:
	if temple == null: temple = get_parent() as Node3D
	element = str((temple.get("_el") as Dictionary).get("id", "")) if temple.get("_el") is Dictionary else ""
	_rec = Rec.new(); _rec.calibrate(FIG_H, FIG_H * Practice.SPAN_PER_H)
	entries = move_table()
	_place()
	_build()
	for e in entries: pose_at(e, 0.0)

# ---------------------------------------------------------------- THE MOVE TABLE (from the code, never typed here)
## the gesture moves of an element that have no temple station: [{move, covers, sets, name, how}] — from the bend tables
## (deskearth8f-1122, 8F) the DESKTOP line per bend move (desk_counter.gd's keys; %action% = the player's own key, PT.how_text)
## (mmb8f-1122) every %action% of a power move fills as its CHORD (Keybinds.fill: "MMB+Q") — the power key is held for all of them
const DESK := {"catch": "Hold %bend_catch% as an enemy fireball comes in = catch it.",
	"return": "%bend_strike% with a caught ball = send it back where you look (bonus inside 3 s).",
	"parry": "%bend_parry% as an enemy fireball arrives = it sputters out.",
	"fhold_l": "%bend_catch% as a fireball comes in, then hold %bend_left% = it rides your LEFT hand; let go = throw it where you look.",
	"fhold_r": "%bend_catch% as a fireball comes in, then hold %bend_right% = it rides your RIGHT hand; let go = throw it where you look.",
	"backwash": "Hold %bend_catch% as an enemy water shot comes in = catch it; then %bend_strike% = send it back.",
	"wparry": "%bend_parry% as an enemy water shot arrives = it splashes down.",
	"hold_l": "%bend_catch% as a water shot comes in, then hold %bend_left% = it rides your LEFT hand; let go = throw it.",
	"hold_r": "%bend_catch% as a water shot comes in, then hold %bend_right% = it rides your RIGHT hand; let go = throw it."}
static func bend_moves(el: String, def: Dictionary) -> Array:
	var out := []
	var how := func(sid: String) -> String:
		return "Earth's %s gesture: %s" % [str(def.sets[sid].get("name", sid)).to_upper(), str(def.sets[sid].get("how", ""))]
	match el:
		"fire":
			for sid in FB.MOVE_OF_SET:
				var mv: String = FB.MOVE_OF_SET[sid]
				out.append({"move": "bend_" + mv, "covers": [mv], "sets": [sid], "name": "Fire " + mv.capitalize(), "desk": str(DESK.get(mv, "")),
					"how": how.call(sid) + {"catch": " As an enemy fireball comes in.", "return": " With a caught ball: it flies where you look.",
						"parry": " As an enemy fireball comes in: it sputters out."}.get(mv, "")})
		"water":
			var back := ""; var wash := ""
			for sid in WB.MOVE_OF_SET:
				if WB.MOVE_OF_SET[sid] == "back": back = sid
				if WB.MOVE_OF_SET[sid] == "wash": wash = sid
			if back != "" and wash != "":
				out.append({"move": "bend_backwash", "covers": ["back", "wash"], "sets": [back, wash], "name": "Water Backwash", "desk": str(DESK.backwash),
					"how": "BASE, then Earth's %s gesture to catch an enemy water shot, then %s to send it back (x%.2f inside %.0f s)." % [
						str(def.sets[back].get("name", back)).to_upper(), str(def.sets[wash].get("name", wash)).to_upper(), WB.BACKWASH_K, WB.BACKWASH_S]})
			for sid in WB.MOVE_OF_SET:
				var mv: String = WB.MOVE_OF_SET[sid]
				if mv == "back" or mv == "wash": continue
				var nm: String = {"wparry": "Water Parry", "hold_l": "Water Hold (left)", "hold_r": "Water Hold (right)"}.get(mv, "Water " + mv.capitalize())
				out.append({"move": "bend_" + mv, "covers": [mv], "sets": [sid], "name": nm, "desk": str(DESK.get(mv, "")),
					"how": how.call(sid) + {"wparry": " As an enemy water shot comes in.", "hold_l": " Catches and holds an incoming shot; move fast to throw it.",
						"hold_r": " Catches and holds an incoming shot; move fast to throw it."}.get(mv, "")})
	return out

## every statue of this temple: its stations (baked from the temple's own demo) + the bending moves + the four-fist pair
func move_table() -> Array:
	var out := []
	var conv := "ctrl" if element == "earth" else "ghost"
	var st_entries := []                       # (temple9) every station's entry: shown only with_stations, the four-fist pair reads dump's
	for st in temple.get("stations"):
		var e := {"move": str(st.move), "covers": [str(st.move)], "name": str(st.name), "how": PT.how_text(st), "conv": conv,   # (deskearth8f) desktop: its desk line
			"rec_sets": [str(st.move)] if element == "earth" and str(st.move) != ETS.BASE_STATION else [],
			"presses": st.get("presses", []), "figs": [], "station": st}
		var heads: Array = st.fig_heads
		var feet := []
		for fi in heads.size():
			var hw: Transform3D = temple.global_transform * (heads[fi] as Transform3D)
			feet.append(Transform3D(hw.basis, hw.origin - hw.basis.y * FIG_H))
		for fi in heads.size():
			var inv: Transform3D = (feet[fi] as Transform3D).affine_inverse()
			var keys := []
			for k in st.keys:
				var w: Dictionary = temple.key_world(st, k, fi)
				keys.append({"hold": float(temple.key_hold(k)), "left": inv * (w.left as Transform3D), "right": inv * (w.right as Transform3D)})
			e.figs.append({"keys": keys, "rel": (feet[0] as Transform3D).affine_inverse() * (feet[fi] as Transform3D)})
		st_entries.append(e)
		if with_stations: out.append(e)
	var def: Dictionary = _rec.def
	for b in bend_moves(element, def):
		out.append({"move": b.move, "covers": b.covers, "name": b.name, "how": PT.how_text(b), "conv": "ctrl", "rec_sets": b.sets,   # (deskearth8f)
			"presses": [], "figs": [{"keys": rec_keys(b.sets), "rel": Transform3D()}]})
	if element == "water":
		for e in st_entries:
			if e.move != "dump": continue
			out.append({"move": "four_fist", "covers": ["four_fist"], "name": "Four-fist whole punch",
				"how": "Two players side by side: both do the WHOLE PUNCH within %.1f s of each other (x%.2f damage)." % [WB.FOUR_FIST_SYNC_S, WB.FOUR_FIST_K],
				"conv": "ghost", "rec_sets": [], "presses": e.presses, "coop": true,
				"figs": [{"keys": e.figs[0].keys, "rel": Transform3D()}, {"keys": e.figs[0].keys, "rel": Transform3D(Basis(), Vector3(PAIR_DX, 0, 0))}]})
			break
	return out

## (keys stay in the temple's own hand frame and are interpolated there — exactly the ghost's path through a 180° palm turn)
## a temple-ghost hand transform → the statue's hand frame H (−Z = fingers, +Y = thumb side — the recogniser's controller frame).
## power_temple's ghost: −Z fingers, +Y back of the hand, thumb at +X (right) / −X (left).
static func to_h(x: Transform3D, side: String, conv: String) -> Transform3D:
	if conv == "ctrl": return x
	var sx := 1.0 if side == "right" else -1.0
	var z := x.basis.z.normalized(); var y := (x.basis.x * sx).normalized()
	return Transform3D(Basis(y.cross(z).normalized(), y, z), x.origin)

## the inverse of to_h: the statue's hand frame H → power_temple's ghost-hand frame
static func from_h(x: Transform3D, side: String) -> Transform3D:
	var sx := 1.0 if side == "right" else -1.0
	var z := x.basis.z.normalized(); var gx := (x.basis.y * sx).normalized()
	return Transform3D(Basis(gx, z.cross(gx).normalized(), z), x.origin)

## the keys of a run of earth sets (bending): rest → each set's steps (MIRRORED: the statue is your mirror) → rest
func rec_keys(sets: Array) -> Array:
	var head := Transform3D(Basis(), Vector3(0, FIG_H, 0))
	var et = ETS.new()                                    # never in the tree: only its rest pose (its own recogniser)
	var raw := []
	for i in sets.size():
		var ks: Array = ETS.demo_keys(_rec.def, sets[i])
		for j in ks.size():
			if str(ks[j][0]) == "rest" and (i > 0 and j == 0): continue
			raw.append(ks[j])
	var keys := []
	for k in raw:
		var w: Dictionary = et.rest_world(head, 0.0) if str(k[0]) == "rest" else _rec.target_world(str(k[0]), bool(k[1]), head, 0.0)
		keys.append({"hold": float(k[2]), "left": w.left, "right": w.right, "pose": str(k[0])})
	et.free()
	return keys

static func loop_len(keys: Array) -> float:
	var t := 0.0
	for k in keys: t += float(k.hold) + MOVE_T
	return t

## figure-local hands at time t of the loop (smoothstep between keys — the temples' own timing)
static func hands_at(keys: Array, t: float) -> Dictionary:
	if keys.is_empty(): return {}
	t = fposmod(t, loop_len(keys))
	var acc := 0.0
	for i in keys.size():
		var a: Dictionary = keys[i]; var b: Dictionary = keys[(i + 1) % keys.size()]
		if t < acc + float(a.hold): return {"left": a.left, "right": a.right}
		acc += float(a.hold)
		if t < acc + MOVE_T:
			var u := smoothstep(0.0, 1.0, (t - acc) / MOVE_T)
			return {"left": (a.left as Transform3D).interpolate_with(b.left, u), "right": (a.right as Transform3D).interpolate_with(b.right, u)}
		acc += MOVE_T
	return {"left": keys[0].left, "right": keys[0].right}

# ---------------------------------------------------------------- placement
## a keep-out [from, to, clearance]: the figures + lectern (pedestal axis → lectern centre) stay that far from it; a POINT (an object:
## pad, figure, ring, welcome stand) keeps the try-it circle that far too (it must stay walkable — S6, TG11)
static func _clear(s: Transform3D, half: float, k: Array) -> bool:
	var flat := Vector3(1, 0, 1)
	var q := Geometry3D.get_closest_points_between_segments((s * Vector3(-half, 0, 0)) * flat, (s * Vector3(half + PLAQUE_AT.x, 0, PLAQUE_AT.z)) * flat, k[0], k[1])
	return q[0].distance_to(q[1]) >= k[2] and (k[0] != k[1] or ((s * PAD_AT) * flat).distance_to(k[0]) >= k[2])

## every statue's slot (court-local feet frame of figure 0; its −Z, the visitor's side, faces into the court): along each wall
## rail [start, direction, facing], the clear slot (figures + lectern out of every keep_out() entry) nearest the rail's start,
## the side walls' (the empty stretch toward the gate) before the back wall's
## (fix9cmain-1127: slots skip the walk lines; widest first: a pair needs the longest clear stretch)
static func slots_for(widths: Array, w: float, d: float, keep := []) -> Array:
	var sp: float = PLACEMENT.spacing; var inn: float = PLACEMENT.in
	var zf: float = d * 0.5 - PLACEMENT.corner
	var rails := [[Vector3(-w * 0.5 + inn, PED_H, zf), Vector3.FORWARD, Basis(Vector3.UP, -PI * 0.5)],   # left wall, faces +X
		[Vector3(w * 0.5 - inn, PED_H, zf), Vector3.FORWARD, Basis(Vector3.UP, PI * 0.5)],               # right wall, faces −X
		[Vector3(0, PED_H, -d * 0.5 + inn), Vector3.LEFT, Basis(Vector3.UP, PI)],                            # back wall, faces +Z
		[Vector3(0, PED_H, -d * 0.5 + inn), Vector3.RIGHT, Basis(Vector3.UP, PI)]]
	var used := [0.0, 0.0, 0.0, 0.0]                         # metres filled along each rail
	var out := []; out.resize(widths.size())
	var order := range(widths.size()); order.sort_custom(func(i, j): return float(widths[i]) > float(widths[j]))
	for i in order:
		var wi: float = widths[i]; var ww := wi * sp
		var half := (PAIR_DX * 0.5) if wi > 1.0 else 0.0
		var best := []                                         # [rail, slot, u]: the clear slot nearest its rail's start
		for c in rails.size():
			var u: float = used[c]
			while u + ww <= (d - 2.0 * PLACEMENT.corner if c < 2 else w * 0.5 - inn):
				var s := Transform3D(rails[c][2], rails[c][0] + rails[c][1] * (u + ww * 0.5))
				if keep.all(func(k): return _clear(s, half, k)):
					if best.is_empty() or u + (50.0 if c > 1 else 0.0) < float(best[2]) + (50.0 if best[0] > 1 else 0.0): best = [c, s, u]   # side walls first
					break
				u += 0.1
		if best.is_empty(): best = [0, Transform3D(rails[0][2], rails[0][0]), used[0]]   # no room: S6 reports the overlap
		out[i] = best[1]
		used[best[0]] = float(best[2]) + ww
	return out

## (int8dw-1121, Zeke 11-21: "bigger so that you can actually PRACTICE in the temple" — the statues stand INSIDE the gym you
## practise in) the slots on the gym's reserved TEACHING ROWS, GYM-LOCAL: row 0 on TempleGym.TEACH_ROW (x −12…+12 at z 14.8,
## along the front wall's inside), row 1 on TEACH_ROW2_Z in front of it, shifted half a slot so it shows between row 0's
## statues. Every statue faces INTO the gym (−Z, the plaque on that side). The moves are split evenly over as few rows as fit
## (18 = 9 + 9, never 17 + 1) and run in the table's order left → right AS SEEN from inside (looking +Z: +X is on the left).
## Returns [] when the table can't fit (the caller falls back to the court columns).
static func gym_slots(widths: Array, sp: float) -> Array:
	var TG = load("res://scripts/temple_gym.gd")
	var a: Vector3 = TG.TEACH_ROW[0]; var b: Vector3 = TG.TEACH_ROW[1]
	var row_z: Array = [a.z, TG.TEACH_ROW2_Z]
	var cap := (b.x - a.x) - sp * 0.5                     # usable width of a row (row 1's half-slot shift must still fit)
	var total := 0.0
	for w in widths: total += float(w) * sp
	var n_rows := maxi(1, ceili(total / cap - 1e-6))
	if n_rows > row_z.size(): return []
	var per := total / n_rows
	var rows := []; var cur := []; var acc := 0.0
	for i in widths.size():
		var w := float(widths[i]) * sp
		if not cur.is_empty() and rows.size() < n_rows - 1 and acc + w * 0.5 > per: rows.append(cur); cur = []; acc = 0.0
		cur.append(i); acc += w
	rows.append(cur)
	var out := []; out.resize(widths.size())
	for r in rows.size():
		var rw := 0.0
		for i in rows[r]: rw += float(widths[i]) * sp
		if rw > cap + 1e-3: return []
		var x := (a.x + b.x) * 0.5 + rw * 0.5 + (sp * 0.5 if r % 2 == 1 else 0.0)   # the viewer's left end (+X)
		for i in rows[r]:
			var w := float(widths[i]) * sp
			out[i] = Transform3D(Basis(), Vector3(x - w * 0.5, PED_H, float(row_z[r])))
			x -= w
	return out

## where a statue may not stand (court-local [from, to, clearance from a pedestal's axis]): every walk a visitor takes from the
## court's middle (to each station's pad, out through each back doorway: a walker's WALK_R + PED_R) and each station's pad + figure (1.3 m, S6)
func keep_out() -> Array:
	var welcome := Vector3(PT.WELCOME_X, 0, float(temple.get("D")) * 0.5 + PT.WALL_T * 0.5 - PT.WELCOME_IN - 0.25) if temple.get("D") != null else Vector3(0, 0, 99)
	var out := [[Vector3(0, 0, 0.5), Vector3(0, 0, 0.5), 3.0], [welcome, welcome, 1.0]]; var wr := WALK_R + PED_R + 0.015   # the ring/pool (S6), the welcome stand
	for st in (temple.get("stations") if temple.get("stations") != null else []):
		var fig: Vector3 = (st.xf as Transform3D) * Vector3(PT.FIG_X, 0, PT.FIG_IN)
		var r: Array = temple.walk_to(st.pad) if temple.has_method("walk_to") else [Vector3.ZERO, st.pad]
		for k in r.size() - 1: out.append([r[k], r[k + 1], wr])
		var kio: Vector3 = (st.xf as Transform3D) * Vector3(PT.KIOSK_X, 0, PT.KIOSK_IN)   # the station's plinth + board (a statue against the wall can reach it)
		out.append_array([[st.pad, st.pad, 1.3], [fig, fig, 1.3], [kio, kio, 0.9]])
	if temple.has_method("back_walk"):
		for sx in [-1.0, 1.0]:
			var r: Array = [Vector3.ZERO] + temple.back_walk(sx)
			for k in r.size() - 1: out.append([r[k], r[k + 1], wr])
	return out

func _place() -> void:
	var widths := entries.map(func(e): return PAIR_W if (e.figs as Array).size() > 1 else 1.0)
	var slots := []
	in_gym = false
	var gym = temple.get("gym")
	if use_gym and gym is Node3D and is_instance_valid(gym) and (gym as Node3D).get_parent() == temple:   # (int8dw-1121) inside the practice gym (off since temple9)
		var gs := gym_slots(widths, float(PLACEMENT.spacing))
		if not gs.is_empty():
			var gx: Transform3D = transform.affine_inverse() * (gym as Node3D).transform   # gym-local → this node's frame
			slots = gs.map(func(s): return gx * (s as Transform3D))
			in_gym = true
	if slots.is_empty(): slots = slots_for(widths, float(temple.get("W")), float(temple.get("D")), keep_out())
	for i in entries.size():
		var e: Dictionary = entries[i]
		var s: Transform3D = slots[mini(i, slots.size() - 1)]
		if (e.figs as Array).size() > 1:                    # a pair: centre the two figures on the slot
			var mid: Vector3 = ((e.figs[1].rel as Transform3D).origin) * 0.5
			s = s * Transform3D(Basis(), -mid)
		e.slot = s; e.t = 0.0
		for f in e.figs: f.xf = s * (f.rel as Transform3D)

# ---------------------------------------------------------------- build
func stone() -> StandardMaterial3D: return PBR.mat("travertine", 0.9, STONE)   ## the pedestal (a pale carved stone)

## a statue's pedestal (statue-local, its top at y 0): [mesh, xf]
static func pedestal_part() -> Array:
	var ped := CylinderMesh.new(); ped.top_radius = PED_R; ped.bottom_radius = PED_R + 0.03; ped.height = PED_H; ped.radial_segments = 20
	return [ped, Transform3D(Basis(), Vector3(0, -PED_H * 0.5, 0))]

## a figure's feet frame → power_temple's figure (statue-local: feet at the origin, facing −Z — as a station figure faces its pad)
static func figure_parts_at(fx: Transform3D) -> Array:
	return PT.figure_parts(fx.origin, fx.basis)

var _figs: Array = []                    ## every figure: {e, fi} (instance order of the hand MultiMeshes)
var figure_node: MeshInstance3D = null   ## (tests) the figures' mesh — PT.figure_mesh(), the court stations' own
func _build() -> void:
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ped: Array = pedestal_part()
	var figs := []
	var sb := StaticBody3D.new(); sb.name = "StatueBodies"
	for e in entries:
		for fi in (e.figs as Array).size():
			var f: Dictionary = e.figs[fi]
			f.gi = _figs.size()
			_figs.append({"e": e, "fi": fi})
			stl.append_from(ped[0], 0, (f.xf as Transform3D) * (ped[1] as Transform3D))
			figs.append_array(figure_parts_at(f.xf))
			# (solid9-1123, DK-9-S) solid AS DRAWN: the pedestal's own cylinder + the figure's boxes (PT.figure_shapes) — was one
			# 0.44 × 0.36 box head-to-pedestal, up to ~20 cm proud of the figure (GUARD solid_audit S2)
			var fx: Transform3D = f.xf
			var pc := CollisionShape3D.new(); var cy := CylinderShape3D.new(); cy.radius = PED_R + 0.015; cy.height = PED_H; pc.shape = cy
			pc.transform = fx * (ped[1] as Transform3D); sb.add_child(pc)
			for cs in PT.figure_shapes(fx.origin, fx.basis): sb.add_child(cs)
		_plaque(e)
		_build_diag(e)
		# (temple9-1123) the lectern's post: plaque bottom → floor (stone, in the pedestal mesh + a collider)
		var px := plaque_xf(e); var post_h := PLAQUE_AT.y - PLAQUE.y * 0.5
		var pm := BoxMesh.new(); pm.size = Vector3(PLAQUE_POST, post_h, PLAQUE_POST)
		var pxf := Transform3D(px.basis, px.origin + px.basis.y * (-PLAQUE.y * 0.5 - post_h * 0.5) + px.basis.z * (PLAQUE.z * 0.5 + PLAQUE_POST * 0.5))
		stl.append_from(pm, 0, pxf)
		var pcs := CollisionShape3D.new(); var pbs := BoxShape3D.new(); pbs.size = pm.size; pcs.shape = pbs; pcs.transform = pxf; sb.add_child(pcs)
		var pps := CollisionShape3D.new(); var ppb := BoxShape3D.new(); ppb.size = PLAQUE; pps.shape = ppb; pps.transform = px; sb.add_child(pps)
	MeshTangents.gen(stl, "teaching_statues.pedestals")
	var body := MeshInstance3D.new(); body.mesh = stl.commit(); body.material_override = stone(); body.name = "StatuePedestals"
	body.visibility_range_end = VIS_M + 10.0; body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # 10 cm discs
	add_child(body); add_child(sb)
	figure_node = MeshInstance3D.new(); figure_node.mesh = PT.figure_mesh(figs); figure_node.material_override = PT.figure_material()
	figure_node.name = "StatueFigures"; figure_node.visibility_range_end = VIS_M + 10.0
	add_child(figure_node)
	_build_pads()
	# the ghost hands: the TEMPLE's own hand (make_hand — earth's practice hand / power_temple.ghost_hand), batched per side
	hand_conv = "ctrl" if element == "earth" else "ghost"
	var hm: StandardMaterial3D = PT.ghost_material(Color.WHITE); hm.vertex_color_use_as_albedo = true
	hm.vertex_color_is_srgb = true      # the instance colour is GHOST as authored (sRGB) — else the hands read paler than the stations'
	for side in ["left", "right"]:
		var h: Node3D = temple.make_hand(side) if temple.has_method("make_hand") else PT.ghost_hand(side, hm)
		var g: MeshInstance3D = PT._hand_geoms(h)[0]
		_hand_off[side] = h.global_transform.affine_inverse() * g.global_transform if h.is_inside_tree() else _rel(h, g)
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = g.mesh
		mm.instance_count = _figs.size()
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = hm; mi.name = "StatueHands_" + side
		mi.visibility_range_end = VIS_M; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); hand_mm[side] = mi
		Solid.non_solid(mi, "the statues' GHOST practice hands (light: you put your own hand INTO the pose)")
		h.free()

## g's transform inside h (out of the tree)
static func _rel(h: Node3D, g: Node3D) -> Transform3D:
	var x := Transform3D()
	var n: Node = g
	while n != null and n != h:
		x = (n as Node3D).transform * x; n = n.get_parent()
	return x

## the plaque at the pedestal's front: a small tilted stone slab with the name + the input printed on it
func _plaque(e: Dictionary) -> void:
	var xf := plaque_xf(e)
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = PLAQUE; mi.mesh = b; mi.transform = xf
	mi.material_override = PBR.mat("sandstone", 0.8, Color(0.62, 0.55, 0.47)); mi.name = "Plaque_" + str(e.move)
	mi.visibility_range_end = VIS_M * 0.6; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
	Solid.box(mi)                                                   # (solid9-1123, DK-9-S) the plaque slab is SOLID as drawn
	var l := Label3D.new(); l.name = "PlaqueText_" + str(e.move)
	l.text = "%s\n%s" % [str(e.name).to_upper(), str(e.how)]
	l.font_size = 26; l.pixel_size = 0.0011; l.outline_size = 0; l.modulate = Color(0.16, 0.12, 0.09)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.width = (PLAQUE.x - 0.06) / l.pixel_size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.double_sided = false; l.shaded = true
	l.position = Vector3(0, 0, -PLAQUE.z * 0.5 - 0.002); l.rotation.y = PI     # on the face toward the visitor (−Z), reading the right way
	l.visibility_range_end = VIS_M * 0.6
	TextBoard.mounted(l, mi); TextBoard.screen(l, mi, Rect2(-PLAQUE.x * 0.5 + 0.02, -PLAQUE.y * 0.5 + 0.02, PLAQUE.x - 0.04, PLAQUE.y - 0.04))
	mi.add_child(l)
	TextBoard.fit(l)
	e.plaque = mi; e.label = l

## (temple9-1123) the statue's frame for its lectern + circle: a pair's is centred between its two figures
static func centre_xf(e: Dictionary) -> Transform3D:
	var s: Transform3D = e.slot
	if (e.figs as Array).size() > 1: s = s * Transform3D(Basis(), ((e.figs[1].rel as Transform3D).origin) * 0.5)
	return s

## (temple9-1123) the eye-level lectern beside the figure (a pair's past its second figure), upright, facing the reader (−Z)
static func plaque_xf(e: Dictionary) -> Transform3D:
	var dx := (((e.figs[1].rel as Transform3D).origin).x * 0.5) if (e.figs as Array).size() > 1 else 0.0
	return centre_xf(e) * Transform3D(Basis(), Vector3(PLAQUE_AT.x + dx, PLAQUE_AT.y - PED_H, PLAQUE_AT.z))

## (temple9-1123) the try-it circle in front of the statue (court-local)
static func pad_xf(e: Dictionary) -> Transform3D:
	return centre_xf(e) * Transform3D(Basis(), Vector3(PAD_AT.x, -PED_H + 0.004, PAD_AT.z))

# ---------------------------------------------------------------- pose (keys → the ghost hands)
## a hand in the statue's H frame → the transform its ghost-hand INSTANCE draws at (this node's frame)
func hand_draw_xf(hx: Transform3D, side: String) -> Transform3D:
	var f := hx if hand_conv == "ctrl" else from_h(hx, side)
	return f * (_hand_off.get(side, Transform3D()) as Transform3D)

## pose every figure of entry e at loop time t. Returns per figure {left, right (hand H frames, THIS node's frame), lit}
func pose_at(e: Dictionary, t: float) -> Array:
	var out := []
	for fi in (e.figs as Array).size():
		var f: Dictionary = e.figs[fi]
		var xf: Transform3D = f.xf
		var h := hands_at(f.keys, t)
		var res := {"lit": {}}
		var gi := int(f.get("gi", -1)) if not hand_mm.is_empty() else -1
		for side in ["left", "right"]:
			var hx: Transform3D = xf * to_h(h[side] as Transform3D, side, str(e.conv))   # interpolated in the temple's OWN hand frame
			res[side] = hx
			var lit := pressing(e, side, t)
			res.lit[side] = lit
			if gi >= 0:
				PT.mm_xf(hand_mm[side], gi, hand_draw_xf(hx, side) if str(e.conv) == "ctrl" or hand_conv == "ctrl"
					else xf * (h[side] as Transform3D) * (_hand_off.get(side, Transform3D()) as Transform3D))   # a ghost key on a ghost hand: exactly the demo's
				PT.mm_col(hand_mm[side], gi, hand_color(lit))
		out.append(res)
	_diag_tick(e, t)
	return out

# ---------------------------------------------------------------- (temple9-1123) the CONTROLLER on every button statue
## Zeke VR 11-22 22:16:28 "for moves that need BUTTONS the guide should look more like a CONTROLLER": a statue whose move presses
## buttons carries the courts' controller diagram (two controllers, the visitor's L / R — the statue is a mirror) on its lectern
## post under the plaque; the pressed button lights in its glow colour IN TIME with the figure (pressing()).
const DIAG_PARTS := {"trigger": [Vector3(0.035, 0.02, 0.03), Vector3(0, 0.045, -0.07)], "grip": [Vector3(0.022, 0.025, 0.07), Vector3(0.05, 0.02, 0.02)],
	"face": [Vector3(0.026, 0.02, 0.026), Vector3(-0.018, 0.04, 0.035)], "low": [Vector3(0.026, 0.02, 0.026), Vector3(-0.018, 0.04, 0.0)],
	"stick": [Vector3(0.022, 0.03, 0.022), Vector3(0.018, 0.045, -0.015)]}
const DIAG_SCALE := 2.0
static var _diag_off: StandardMaterial3D
static func diag_lit_material(btn: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); var c: Color = GLOW.get(btn, Color.WHITE)
	m.albedo_color = c; m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = 2.0
	return m
func _build_diag(e: Dictionary) -> void:
	if (e.get("presses", []) as Array).is_empty(): return
	if _diag_off == null: _diag_off = StandardMaterial3D.new(); _diag_off.albedo_color = Color(0.2, 0.2, 0.22); _diag_off.roughness = 0.6
	var px := plaque_xf(e)
	var root := Node3D.new(); root.name = "Controller_" + str(e.move)
	# under the plaque, leaned back toward the reader (−Z), facing them: the visitor's left controller on THEIR left
	root.transform = Transform3D(px.basis * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-60.0)) * Basis.from_scale(Vector3.ONE * DIAG_SCALE),
		px.origin + px.basis * Vector3(0, -PLAQUE.y * 0.5 - 0.16, -0.06))
	add_child(root)
	e.diag = {}
	for hand in ["l", "r"]:
		var cx := -0.12 if hand == "l" else 0.12; var mx := -1.0 if hand == "l" else 1.0
		var body := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.075, 0.03, 0.15); body.mesh = bm
		body.position = Vector3(cx, 0.015, 0); body.material_override = _diag_off; body.name = hand + "_body"; root.add_child(body)
		for btn in DIAG_PARTS:
			var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = DIAG_PARTS[btn][0]; mi.mesh = b
			var at: Vector3 = DIAG_PARTS[btn][1]; mi.position = Vector3(cx + at.x * mx, at.y, at.z)
			mi.material_override = _diag_off; mi.name = "%s_%s" % [hand, btn]; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = VIS_M * 0.6; root.add_child(mi); e.diag["%s_%s" % [hand, btn]] = mi
	for c in root.get_children(): Solid.decor(c)
	e.diag_root = root

## light the diagram's buttons pressed at loop time t (the visitor's hand: a statue's LEFT hand = your RIGHT controller)
func _diag_tick(e: Dictionary, t: float) -> void:
	if not e.has("diag"): return
	var lit := {}
	for side in ["left", "right"]:
		var b := pressing(e, side, t)
		if b != "": lit["%s_%s" % ["r" if side == "left" else "l", b]] = b
	for k in e.diag:
		var mi: MeshInstance3D = e.diag[k]
		if lit.has(k):
			if mi.material_override == _diag_off: mi.material_override = diag_lit_material(str(lit[k]))
		elif mi.material_override != _diag_off: mi.material_override = _diag_off

## the ghost hand's colour: the temples' ghost green, or the pressed button's colour while it is held
static func hand_color(lit: String) -> Color:
	return PT.GHOST if lit == "" else Color(GLOW.get(lit, Color.WHITE), 0.8)

## the button the figure's `side` hand presses at t ("" = none). The figure is a MIRROR: its left hand is YOUR right.
static func pressing(e: Dictionary, side: String, t: float) -> String:
	var pr: Array = e.get("presses", [])
	if pr.is_empty(): return ""
	t = fposmod(t, loop_len(e.figs[0].keys))
	var hand := "r" if side == "left" else "l"
	for p in pr:
		if str(p.hand) == hand and t >= float(p.t0) and t < float(p.t1): return str(p.btn)
	return ""

func entry(move: String) -> Dictionary:
	for e in entries: if e.move == move: return e
	return {}

## every move this temple's statues teach (the union of their covers)
func covered() -> Array:
	var out := []
	for e in entries: for c in e.covers: if not out.has(c): out.append(c)
	return out

# ---------------------------------------------------------------- (temple9-1123) the try-it circles
var pads_node: MeshInstance3D = null      ## (tests) every statue's circle, one mesh (1 draw)
var pad_glow: MeshInstance3D = null       ## the disc that lights the circle I stand in
var pad_move := ""                        ## the statue whose circle the local player stands in ("" = none)
func _build_pads() -> void:
	if entries.is_empty(): return
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in entries:
		var tm := TorusMesh.new(); tm.inner_radius = PAD_R - 0.06; tm.outer_radius = PAD_R; tm.rings = 32; tm.ring_segments = 6
		var xf := pad_xf(e)
		stl.append_from(tm, 0, Transform3D(xf.basis.scaled(Vector3(1.0, 0.15, 1.0)), xf.origin))
		e.pad = xf.origin
	pads_node = MeshInstance3D.new(); pads_node.mesh = stl.commit(); pads_node.name = "StatuePads"
	pads_node.material_override = PT.ghost_material(PT.GHOST); pads_node.visibility_range_end = VIS_M
	pads_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; Solid.decor(pads_node); add_child(pads_node)
	pad_glow = MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = PAD_R - 0.06; cm.bottom_radius = PAD_R - 0.06
	cm.height = 0.004; cm.radial_segments = 32; pad_glow.mesh = cm; pad_glow.name = "StatuePadGlow"
	pad_glow.material_override = PT.ghost_material(Color(PT.GHOST.r, PT.GHOST.g, PT.GHOST.b, 0.3)); pad_glow.visible = false
	pad_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; Solid.decor(pad_glow); add_child(pad_glow)

## which statue's circle a point (this node's frame) stands in, or "" — the statue whose demo you're copying
func pad_at(local: Vector3) -> String:
	for e in entries:
		if not e.has("pad"): continue
		var d: Vector3 = local - (e.pad as Vector3)
		if Vector2(d.x, d.z).length() <= PAD_R and absf(d.y) < 1.0: return str(e.move)
	return ""

func pad_step(local: Vector3) -> String:
	var mv := pad_at(local)
	if mv != pad_move:
		pad_move = mv
		if pad_glow != null:
			pad_glow.visible = mv != ""
			if mv != "": pad_glow.position = entry(mv).pad + Vector3(0, 0.002, 0)
		if mv != "": entry(mv).t = 0.0                          # stepping in starts the demo from its first key
	return mv

# ---------------------------------------------------------------- live: animate near me
func _process(dt: float) -> void:
	if not demo_on: return
	var me := _local_player()
	if me == null: return
	var p := (me as Node3D).global_position
	pad_step(to_local(p))
	for e in entries:
		if p.distance_to(to_global((e.slot as Transform3D).origin)) > DEMO_M: continue
		e.t = float(e.t) + dt
		pose_at(e, e.t)

func _local_player() -> Node:
	var w = Net.world if Net else null
	var pl = w.get("player") if w else null
	return pl if pl is Node3D and is_instance_valid(pl) else null

func describe() -> Dictionary:
	return {"element": element, "statues": entries.map(func(e): return e.move), "covers": covered()}
