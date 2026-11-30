extends Node3D
## REAL CITIES + THE TELEPORT HUB (Zeke 10-31: "add real cities next to our City — side by side, ALL NORTH of it, not
## surrounding it, so our City can keep growing — and a room near the temple that teleports you to the middle of each
## city and back"). World.gd adds one of these as "Destinations".
##
## WORLD LAYOUT (world coords, +X east, −Z north; the temple is at the origin):
##   temple + yard           r ≤ 75 m round the origin
##   LUMEN (our own city)    city.gd + city_big.gd: x −335…335, z −68…−1128 today (river-1112: ground +360 m south)
##   RESERVED for its growth GROWTH_ZONE: x −1500…1500, z −68…−1500 — nothing real goes in here, ever
##   REAL CITIES             one SLOT each, side by side along X on the row z = ROW_Z (−2000): slot k's centre at
##                           x = SLOT_X[k]; a slot is SLOT_W (1000 m) square — a district's data is ≤ 800 m, so neighbours
##                           keep ≥ 200 m of empty ground between them (and the fog hides one from the next). The row's
##                           south edge (z −1500) = the growth zone's north edge: a slot never reaches into it.
##   The far corner (slot ±2000, the row's north edge −2500, + an 830 m Burj) = 3.3 km < PosePack.MAX_RANGE (3600).
##
## STREAMING (render cost when you're not there = 0): a client builds a city the first time it's needed (a teleport there,
## or walking/flying into its slot) — city2.gd builds Midtown in ~0.9 s — and from then on HIDES it (visible off +
## PROCESS_MODE_DISABLED, which takes its StaticBody out of the physics space) whenever the local player is more than
## SHOW_MARGIN outside its slot. The dedicated server builds every city at start (props + rescue need the colliders;
## headless = no render cost).
##
## TELEPORT (multiplayer-safe): a pad never moves you by itself. Stepping on one asks the AUTHORITY (Net.teleport_request:
## the server online, this game offline); the server checks the destination is real, that ITS copy of your head is on a
## pad, your cooldown, that you're not sitting — then picks the free-est arrival spot round the destination pad (never on
## top of someone: the personal-space rule) and sends ONLY YOU there (Net.teleport_go). Nobody can move anyone else.
const City2 := preload("res://scripts/city2.gd")
const Subway := preload("res://scripts/subway.gd")
const TreeKit := preload("res://scripts/kit/tree_kit.gd")
const ROW_Z := -2000.0
const SLOT_W := 1000.0
const SLOT_X := [0.0, -1000.0, 1000.0, -2000.0, 2000.0]
const GROWTH_ZONE := Rect2(-1500.0, -1500.0, 3000.0, 1432.0)     ## x, z, w, d — reserved for our City (z −1500…−68)
const PREBUILD_M := 250.0                  ## a client starts building a city (over frames) this far outside its slot
const SHOW_MARGIN := 350.0                 ## hidden past this far outside the slot (the fog has everything by ~450 m)
const HUB_LOCAL := Vector3(-36.0, 0.0, -34.0)   ## temple frame (tmove9d-1127)
const HUB_POS := TempleSite.AT + HUB_LOCAL ## the hub pavilion: the temple yard's north-west, between the avatar room + the City gate
const HUB_R := 7.5
const PAD_R := 1.0                         ## a pad's trigger radius
const PAD_CHECK_R := 2.5                   ## the server's tolerance: its (interpolated) copy of your head within this of a pad
const COOLDOWN_S := 3.0
const ARRIVE_R := 3.2                      ## arrival spots: a ring this far round the destination pad (off the pad: no bounce)
const ARRIVE_N := 8
const PERSONAL_M := 1.2                    ## an arrival spot this close to someone is "taken"
const CITY_FAR := 1200.0                   ## (cities4: 1000 → 1200 so the Burj's top, ~900 m off from the pad, is inside it)
## THINNER FOG in the real cities (Zeke 11-01 "yes": the skylines — the 828 m Burj — were washed out by Lumen's 0.008/m,
## 91 % gone at 300 m). In a real city's slot the density drops to CITY_FOG: 0.0022/m leaves 52 % at 300 m, 17 % at 800 m.
## Fog never culled anything (Godot draws what's in range, fogged or not), so the cost is only the longer shell range on
## tall-tower cells (city2.gd SHELL_RANGE_TALL) — measured in VR cityperf (research/cities4_1101/perf/).
const CITY_FOG := 0.0022
const UNDER_Y := -3.0                      ## feet below this in a real city's slot = in the subway: the city above is hidden                   ## the camera's far plane while you're IN a real city (see _physics_process)
const HUB_RANGE := 300.0                   ## the hub's + pads' draw distance (labels: half of it) — not drawn from Lumen's streets
## the real cities: id = the data file (data/city2/<id>.json), slot = index in SLOT_X. Add a city = one line here.
const CITIES := [
	{"id": "midtown_nyc", "label": "NEW YORK\nMidtown", "slot": 0, "col": Color(1.0, 0.72, 0.25)},
	{"id": "dubai_downtown", "label": "DUBAI\nDowntown", "slot": 1, "col": Color(1.0, 0.85, 0.55)},
	{"id": "shinjuku_tokyo", "label": "TOKYO\nShinjuku", "slot": 2, "col": Color(1.0, 0.4, 0.55)},
	{"id": "loop_chicago", "label": "CHICAGO\nThe Loop", "slot": 3, "col": Color(0.35, 0.8, 1.0)},
	# (cities4) a REAL interstate interchange from OSM (highway.gd, data/highway/): its own destination in the row
	{"id": "nj_turnpike_15e", "label": "INTERSTATE\nNJ Turnpike 15E", "slot": 4, "col": Color(0.3, 0.85, 0.45), "kind": "highway"},
]
const Highway := preload("res://scripts/highway.gd")

var cities := {}                          ## id -> {def, pos (slot centre), node (City2 or null), pad (world feet), shown}
var _cool := {}                           ## peer id -> last teleport (s)
var _local_cool := 0.0
var _check_t := 0.0
var load_ms := {}                         ## id -> build ms (measured on this machine)
var _far_saved := -1.0                    ## the camera's own far plane while CITY_FAR is on (-1 = off)
var _fog_saved := -1.0                    ## the world's own fog density while CITY_FOG is on (-1 = off)
var _split_saved := -1                    ## the sun's own shadow mode while the city one is on (-1 = off)
var line: Node3D                          ## the Row Line (subway.gd): stations under each city + the train between them
var underground := false

func _ready() -> void:
	name = "Destinations"
	for c in CITIES:
		if not FileAccess.file_exists(_data_path(c)): continue
		var p := Vector3(SLOT_X[c.slot], 0.0, ROW_Z)
		cities[c.id] = {"def": c, "pos": p, "node": null, "pad": p + _pad_of(c), "shown": false, "building": false}
	_build_hub()
	_build_line()
	if DisplayServer.get_name() != "headless":             # the cities' trees load on threads + their shaders/pipelines compile
		City2.warm()                                         # now (+ a tiny warm-up district 3 s in), not inside the first hop
		get_tree().create_timer(3.0).timeout.connect(func(): City2.warm(self))
	if Net.arg("server") != "" or Net.arg("buildall") != "":
		for id in cities: ensure(id)

## every pad in the world: id -> {at (world feet), to (destination id)}. Hub pads go to cities; each city's pad goes home.
func pad_list() -> Dictionary:
	var out := {}
	var ids := hub_dests()
	for i in ids.size(): out["hub:" + ids[i]] = {"at": _hub_pad_at(i, ids.size()), "to": ids[i]}
	for id in cities:
		out[id + ":hub"] = {"at": cities[id].pad, "to": "hub"}     # (a city not built yet: its pad = the slot centre)
	for L in (sky_lifts() if SKY_TELEPORT else []):          # (lobby5b-1114, DK-112) the skywalk towers' public lifts (d7c-vert: rides now)
		out["sky:%s:up" % L.id] = {"at": _big_g(L.ground_pad), "to": "sky_" + L.id}
		out["sky:%s:down" % L.id] = {"at": _big_g(L.sky_pad), "to": "skyg_" + L.id}
	if line:                                                # the Row Line: street lift → platform; platform → street / hub
		for i in line.stations.size():
			var st: Dictionary = line.stations[i]
			out[st.city + ":sub"] = {"at": st.lift + Vector3(0, line.ground_y(i), 0), "to": "sub_" + st.city}
			for pp in line.platform_pads(i): out["sub_%s:%s" % [st.city, pp.get("key", pp.to)]] = {"at": pp.at, "to": pp.to}
	return out

## the hub's pads, in order: our own City first, then each real city
func hub_dests() -> Array:
	var ids := ["city"]
	ids.append_array(cities.keys())
	return ids

func dest_label(id: String) -> String:
	if id == "hub": return "the teleport hub"
	if id.begins_with("sky_") and _sky_lift(id) != null: return "the sky lobby — %d m up" % roundi(float(_sky_lift(id).y))
	if id.begins_with("skyg_"): return "street level"
	if id == "city": return "Lumen"
	if id.begins_with("sub_") and line and line.station_index(id.substr(4)) >= 0:
		return "the subway — " + str(line.stations[line.station_index(id.substr(4))].name)
	return str(cities[id].def.label).replace("\n", " — ") if cities.has(id) else id

## the destination pad's world position (arrivals ring round it)
func dest_pad(id: String) -> Variant:
	if id == "hub":                                        # the front of the pavilion (toward the temple), off the city pads
		var f := atan2(-HUB_LOCAL.x, -HUB_LOCAL.z)
		return HUB_POS + Vector3(sin(f), 0.0, cos(f)) * 4.0 + Vector3(0, 0.12, 0)
	if id == "city":
		var cy = get_parent().get_node_or_null("City")
		return cy.to_global(cy.ARRIVE_LOCAL) if cy else null
	if cities.has(id): return cities[id].pad
	if id.begins_with("sky"):
		var L = _sky_lift(id)
		if L != null: return _big_g(L.sky_pad if id.begins_with("sky_") else L.ground_pad)
	if id.begins_with("sub_") and line and line.station_index(id.substr(4)) >= 0: return line.platform_spot(line.station_index(id.substr(4)))
	return null

# ---------------------------------------------------------------- streaming
## the district's return-pad spot (city-local) from its JSON's last key ("pad": tools/city2/add_pad.gd) — read off the
## file's tail, not by parsing 0.4 MB at boot
static func _data_path(c: Dictionary) -> String:
	return ("res://data/highway/%s.json" if c.get("kind", "") == "highway" else "res://data/city2/%s.json") % c.id

static func _pad_of(c: Dictionary) -> Vector3:
	if c.get("kind", "") == "highway":                      # (98 kB: parsed; "pad": [x, z] on the grass — osm_highway.py)
		var hp: Array = JSON.parse_string(FileAccess.get_file_as_string(_data_path(c))).get("pad", [0, 0])
		return Vector3(hp[0], 0.0, hp[1])
	var f := FileAccess.open(_data_path(c), FileAccess.READ)
	if f == null: return Vector3.ZERO
	f.seek(maxi(0, f.get_length() - 200))
	var m := RegEx.create_from_string('"pad":\\s*\\[([-0-9.]+),\\s*([-0-9.]+),\\s*([-0-9.]+)\\]').search(f.get_buffer(200).get_string_from_utf8())
	return Vector3(float(m.get_string(1)), float(m.get_string(2)), float(m.get_string(3))) if m else Vector3.ZERO

## build a city NOW (if not yet) — synchronous, ~1 s for Midtown (the server at start; tests); then it's kept and only
## hidden/shown. A client uses ensure_async (a frozen headset otherwise).
func ensure(id: String) -> bool:
	if not cities.has(id): return false
	var c: Dictionary = cities[id]
	if c.node != null: return true
	if c.building: return false                          # (an async build is under way: ensure_async waits for it)
	var t0 := Time.get_ticks_msec()
	var n := _new_city(c)
	if not n.build(id):
		n.queue_free(); return false
	_adopt(id, n, Time.get_ticks_msec() - t0)
	return true

signal _built(id: String)

## the same over frames (city2.gd build_async: ≤ 4 ms of building a frame, hidden until done) — a client's arrival + walk-in.
## cities4 11-01: Midtown's arrival was a 0.9 s frozen frame; the hitch probe (city2_test --hitch) measures ≤ ~30 ms now.
func ensure_async(id: String) -> bool:
	if not cities.has(id): return false
	var c: Dictionary = cities[id]
	if c.node != null: return true
	if c.building:
		while c.building: await _built
		return c.node != null
	c.building = true
	var t0 := Time.get_ticks_msec()
	var n := _new_city(c)
	var smooth: bool = n.has_method("build_async") and DisplayServer.get_name() != "headless"   # (a headless bot draws no frames to keep
	var ok: bool = await n.build_async(id) if smooth else n.build(id)                         #  smooth: at its ~30 fps the async build took 8 s)
	c.building = false
	if not ok: n.queue_free(); _built.emit(id); return false
	_adopt(id, n, Time.get_ticks_msec() - t0)
	_built.emit(id)
	return true

func _new_city(c: Dictionary) -> Node3D:
	var n := Node3D.new(); n.set_script(Highway if c.def.get("kind", "") == "highway" else City2); add_child(n)
	n.position = c.pos
	return n

func _adopt(id: String, n: Node3D, ms: int) -> void:
	var c: Dictionary = cities[id]
	n.name = "City_" + id
	c.node = n
	c.pad = c.pos + (n.pad_spot() if n.has_method("pad_spot") else open_spot(n.data))
	_city_pad(n, c)
	load_ms[id] = ms
	print("[dest] built %s in %d ms (%d buildings) pad %s" % [id, ms, n.data.buildings.size(), JSON.stringify([c.pad.x, c.pad.y, c.pad.z])])
	c.shown = true

func _physics_process(delta: float) -> void:
	_check_t -= delta
	if _check_t > 0.0: return
	_check_t = 0.5
	if SKY_TELEPORT and not _sky_pads_built and not sky_lifts().is_empty(): _build_sky_pads()
	if Net.arg("server") != "": return                     # the server keeps every city live (no render cost headless)
	var me = Net.world.player if Net.world else null
	if me == null: return
	var at := _feet(me)
	var inside := false
	underground = at.y < UNDER_Y and not (line and line.near_opening(at))   # (in a street stair's shaft / mouth you see the sky)
	for id in cities:
		var c: Dictionary = cities[id]
		var d := _slot_dist(at, c.pos)
		if d == 0.0: inside = true
		if c.node == null:
			if d < PREBUILD_M and not c.building: ensure_async(id)   # walking/flying toward it: build it on the way (over frames)
			continue
		var show := d < SHOW_MARGIN and not underground     # (in the subway: the street level above isn't drawn at all)
		if show != c.shown:
			c.shown = show
			c.node.visible = show
			c.node.process_mode = Node.PROCESS_MODE_INHERIT if show else Node.PROCESS_MODE_DISABLED
	_city_far(inside)

## IN a real city, Lumen + the temple (1.5–2.3 km south) still went through the renderer under the fog: the overview
## looking back south drew 1737 calls / 2.0 M tris (VR cityperf 11-01) for pixels the fog (0.008/m: 0.03 % left at
## 1 km) had already erased. A 1 km far plane culls them; the sky + fog colour still draw. Restored on the way out.
func _city_far(inside: bool) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	if inside:
		if cam.far != CITY_FAR: _far_saved = cam.far; cam.far = CITY_FAR
	elif _far_saved > 0.0:
		cam.far = _far_saved; _far_saved = -1.0
	# THE STREETS' RENDER COST (cities4 11-01: Midtown's side street 266k tris in VR > the City's 235k). In a real city:
	#  · occlusion culling on (city2.gd: an occluder prism per building) — the blocks behind the street wall drop out;
	#  · the sun's shadows in 2 splits instead of 4 — every shell/cornice within 100 m was drawn into 4 shadow maps.
	#  Desktop probe, the side street: 178k → 171k (occlusion) → 141k prims (+ 2 splits), draws 359 → 236.
	var lumen = get_parent().get_node_or_null("City") if get_parent() else null      # (perf-1105) Lumen's own occluders
	get_viewport().use_occlusion_culling = inside or (lumen != null and lumen.get("full_shown") == true and lumen.get("skyline") != null)
	# (DK-62 rb, river-1112: nyc_subway_platform ~91 → 107 draws — Lumen's skyline stand-in drew through the ground) IN THE
	# SUBWAY nothing above ground is drawn: far_layer.gd's ground rule (undercull-1112) — the eyes stop drawing every
	# above-ground layer while they're down in the Row Line, Lumen's stand-in included; no per-object toggle here.
	var sun = get_parent().get("_sun") if get_parent() else null
	if sun is DirectionalLight3D:
		if inside and _split_saved < 0:
			_split_saved = sun.directional_shadow_mode; sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		elif not inside and _split_saved >= 0:
			sun.directional_shadow_mode = _split_saved; _split_saved = -1
	var w := get_viewport().find_world_3d()
	var env: Environment = w.environment if w else null           # (world.gd's WorldEnvironment registers it on the World3D)
	if env == null: return
	Subway.underground_env(env, inside and underground)
	var dn = get_parent().get("daynight") if get_parent() else null   # (waterhaze-1107) daynight.gd owns the density now (day haze)
	if inside and not underground:
		if dn and "fog_base" in dn:
			if dn.fog_base != CITY_FOG: _fog_saved = dn.fog_base; dn.fog_base = CITY_FOG
		elif env.fog_density != CITY_FOG: _fog_saved = env.fog_density; env.fog_density = CITY_FOG
	elif _fog_saved > 0.0:
		if dn and "fog_base" in dn: dn.fog_base = _fog_saved
		else: env.fog_density = _fog_saved
		_fog_saved = -1.0

static func _feet(pl) -> Vector3:                       ## (weigh_scale.gd's feet_of: a VR rig's PlayerBody, else the node)
	var b = pl.get("body")
	if b is Node3D and is_instance_valid(b): return (b as Node3D).global_position
	return (pl as Node3D).global_position

## how far `p` is outside a slot (0 inside), horizontally
static func _slot_dist(p: Vector3, centre: Vector3) -> float:
	var dx: float = max(abs(p.x - centre.x) - SLOT_W * 0.5, 0.0)
	var dz: float = max(abs(p.z - centre.z) - SLOT_W * 0.5, 0.0)
	return Vector2(dx, dz).length()

## (holes-1105) WHICH DESTINATION a spot belongs to, by x/z only (a fall reaches the rescue depth straight under where it
## started): a real city's slot (its subway station + platforms included) → its id · the Row Line's tunnels between the
## slots → "line" · Lumen + its growth zone → "city" · everything else (the temple, its yard, the hub) → "temple"
func dest_at(p: Vector3) -> String:
	for id in cities:
		if _slot_dist(p, cities[id].pos) == 0.0: return id
	if absf(p.z - ROW_Z) <= SLOT_W * 0.5 and absf(p.x) <= absf(float(SLOT_X.max())) + SLOT_W * 0.5: return "line"
	if GROWTH_ZONE.has_point(Vector2(p.x, p.z)): return "city"
	return "temple"

## where a rescue lands when you never stood anywhere in that destination: beside its arrival pad (ARRIVE_R off it — on
## the pad you'd be teleported again), the nearest Row Line platform, Lumen's gate; null = the temple spawn
func safe_fallback(dest: String, near: Vector3) -> Variant:
	if cities.has(dest): return cities[dest].pad + Vector3(0, 0.1, ARRIVE_R)
	if dest == "city": return dest_pad("city")
	if dest == "line" and line and not line.stations.is_empty():
		var best := Vector3.ZERO; var bd := INF
		for i in line.stations.size():
			var s: Vector3 = line.platform_spot(i)
			if s.distance_to(near) < bd: bd = s.distance_to(near); best = s
		return best + Vector3(0, 0.1, 0)
	return null

## true if `p` stands on (or right beside) a teleport pad — never land a rescue there
func on_a_pad(p: Vector3) -> bool:
	for k in _pads_cache():
		var at: Vector3 = _pad_cache[k]
		if Vector2(p.x - at.x, p.z - at.z).length() < PAD_R + 0.6 and absf(p.y - at.y) < 2.5: return true
	return false

var _pad_cache := {}
var _pad_cache_n := -1
func _pads_cache() -> Dictionary:
	var built := 0
	for id in cities: if cities[id].node != null: built += 1
	built += 1000 * sky_lifts().size()                      # (DK-112: the sky lifts appear when the big city is built)
	if built != _pad_cache_n:                               # (a city's pad moves to its real spot when it's built)
		_pad_cache_n = built; _pad_cache.clear()
		var pl := pad_list()
		for k in pl: _pad_cache[k] = pl[k].at
	return _pad_cache

## city-local: the open ground nearest the district's centre — ≥ 6 m from every footprint (room for the pad + arrivals).
## Stored in the district JSON as "pad" (cities4: the authority picks an arrival spot WITHOUT building the city first —
## tools/city2/add_pad.gd writes it; computed here only if missing)
static func open_spot(d: Dictionary) -> Vector3:
	if d.has("pad"): return Vector3(d.pad[0], d.pad[1], d.pad[2])
	var rings := []
	for b in d.buildings:
		var r := PackedVector2Array()
		for q in b.p: r.append(Vector2(q[0], q[1]))
		rings.append(r)
	for k in 400:                                          # a square spiral of 4 m steps out from the centre
		var p := _spiral(k) * 4.0
		var ok := true
		for r in rings:
			if Geometry2D.is_point_in_polygon(p, r) or _ring_dist(p, r) < 6.0: ok = false; break
		if ok: return Vector3(p.x, _ground_y(d, p), p.y)
	return Vector3.ZERO

## the walking surface at a city-local x/z: a sidewalk block / park (KERB + the grass's 1 cm) or the roadway (0)
static func _ground_y(d: Dictionary, p: Vector2) -> float:
	for blk in d.get("blocks", []):
		if City2._in_block(blk, p): return City2.KERB + 0.01
	return 0.0

static func _spiral(k: int) -> Vector2:
	if k == 0: return Vector2.ZERO
	var r := int(ceil((sqrt(k + 1.0) - 1.0) / 2.0)); var t := 2 * r + 1; var m := t * t; t -= 1
	if k >= m - t: return Vector2(r - (m - k), -r)
	m -= t
	if k >= m - t: return Vector2(-r, -r + (m - k))
	m -= t
	if k >= m - t: return Vector2(-r + (m - k), r)
	return Vector2(r, r - (m - k - t))

static func _ring_dist(p: Vector2, r: PackedVector2Array) -> float:
	var best := INF
	for i in r.size():
		best = min(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, r[i], r[(i + 1) % r.size()])))
	return best

# ---------------------------------------------------------------- the Row Line (subway.gd)
func _build_line() -> void:
	var slot_of := {}
	for id in cities: slot_of[id] = cities[id].pos
	var n := Node3D.new(); n.set_script(Subway); add_child(n)
	var t0 := Time.get_ticks_msec()
	if not n.build(slot_of): n.queue_free(); return
	line = n
	print("[dest] row line: %d stations, %.0f m, period %.0f s, built in %d ms" % [line.stations.size(), line.length, line.period, Time.get_ticks_msec() - t0])
	for i in line.stations.size():
		var st: Dictionary = line.stations[i]
		var col: Color = cities[st.city].def.col if cities.has(st.city) else Color.WHITE
		_pad(self, st.lift + Vector3(0, line.ground_y(i) + 0.02, 0), "sub_" + st.city, "SUBWAY ↓\nRow Line", col, str(st.name))
		for pp in line.platform_pads(i):
			_pad(self, pp.at + Vector3(0, 0.02, 0), pp.to, pp.label, Color(0.6, 0.85, 1.0) if pp.to == "hub" else col, "")

# ---------------------------------------------------------------- teleport (authority side: Net calls these)
## the AUTHORITY's decision. `head` = its own copy of the requester's head (the server's remote, or my own offline),
## `others` = everyone else's head (arrival spots avoid them), `sitting`. Returns {ok, at, face, why}.
func decide(sender: int, to: String, head: Vector3, others: Array, sitting: bool) -> Dictionary:
	var now := Time.get_ticks_msec() / 1000.0
	if dest_pad(to) == null: return {"ok": false, "why": "there's no such place"}
	if sitting: return {"ok": false, "why": "stand up first"}
	if now - float(_cool.get(sender, -99.0)) < COOLDOWN_S: return {"ok": false, "why": "teleport is cooling down"}
	var on_pad := false
	for pid in pad_list().values():
		var a: Vector3 = pid.at
		if pid.to == to and Vector2(head.x - a.x, head.z - a.z).length() < PAD_CHECK_R and head.y - a.y < 4.0 and head.y - a.y > -1.0:
			on_pad = true
	if not on_pad: return {"ok": false, "why": "step onto that city's pad first"}
	# (the arrival pad is known from the data — no build here: offline, this game IS the authority, and a synchronous build
	#  froze it; the client builds over frames in go() before it moves. The server built every city at start.)
	var pad: Vector3 = dest_pad(to)
	var best := Vector3.ZERO; var best_free := -1.0
	var spots := []
	if to.begins_with("sub_"): spots = line.arrive_spots(line.station_index(to.substr(4)))   # (along the platform, never across the track)
	elif to.begins_with("sky"):                             # (DK-112) out of the cab: in front of the core / on the street
		var L = _sky_lift(to)
		for sp in (L.sky_spots if to.begins_with("sky_") else L.ground_spots): spots.append(_big_g(sp))
	else:
		for i in ARRIVE_N:
			var a := TAU * (i + 0.5) / ARRIVE_N
			spots.append(pad + Vector3(sin(a), 0.0, cos(a)) * ARRIVE_R)
	for s in spots:
		var free := INF
		for o in others: free = min(free, Vector2(o.x - s.x, o.z - s.z).length())
		if free > best_free + 0.01: best_free = free; best = s
		if free >= PERSONAL_M * 3.0: break                 # the first clearly free spot (spot 0 faces the pad from the south)
	_cool[sender] = now
	return {"ok": true, "at": best, "face": pad, "why": ""}

## the CLIENT side: the authority said go. Load the place first (behind the notice), then move me.
func go(to: String, at: Vector3, face: Vector3) -> void:
	for id in cities:
		if _slot_dist(at, cities[id].pos) == 0.0:                # (the slot you land in — not its neighbours 1 km off)
			if cities[id].node == null: _say("Loading %s…" % dest_label(id))
			# (bp-world-1116) a build that FAILED left node null: the old code went on to `node.visible` = a script error
			# mid-teleport (the player stuck on the pad, no notice). Stay put and say so instead.
			var built: bool = await ensure_async(id)            # (over frames: the headset keeps drawing the hub meanwhile)
			if not built or cities[id].node == null:
				_say("Couldn't load %s" % dest_label(id)); return
			if not cities[id].shown:
				cities[id].shown = true; cities[id].node.visible = true; cities[id].node.process_mode = Node.PROCESS_MODE_INHERIT
	_local_cool = Time.get_ticks_msec() / 1000.0
	var me = Net.world.player if Net.world else null
	if me == null: return
	var f := face - at; f.y = 0
	var yaw := atan2(-f.x, -f.z) if f.length() > 0.01 else 0.0
	Teleport.go(me, at, face, "hub " + to)                   # (telesafe-1106) THE teleport (the server granted the pass first)
	_say("→ " + dest_label(to))
	print("[dest] arrived %s at %s (yaw %.2f)" % [to, at, yaw])

func _say(t: String) -> void:
	var me = Net.world.player if Net.world else null
	if me and me.has_method("show_notice"): me.show_notice(t)

# ---------------------------------------------------------------- the hub pavilion + the pads
func _hub_pad_at(i: int, n: int) -> Vector3:
	# an arc across the back half of the pavilion (the open front faces the temple)
	var face := atan2(-HUB_LOCAL.x, -HUB_LOCAL.z)               # yaw toward the temple
	var spread := PI * 0.9
	var a := face + PI + (0.0 if n <= 1 else (float(i) / (n - 1) - 0.5) * spread)
	return HUB_POS + Vector3(sin(a), 0.0, cos(a)) * 4.6 + Vector3(0, 0.12, 0)

func _build_hub() -> void:
	var hub := Node3D.new(); hub.name = "TeleportHub"; add_child(hub); hub.position = HUB_POS
	var stone := _mat(Color(0.58, 0.55, 0.52), 0.85)
	var floor_mi := MeshInstance3D.new(); var cyl := CylinderMesh.new(); cyl.top_radius = HUB_R; cyl.bottom_radius = HUB_R + 0.15
	cyl.height = 0.12; cyl.radial_segments = 32; floor_mi.mesh = cyl; floor_mi.position = Vector3(0, 0.06, 0)
	floor_mi.material_override = stone; hub.add_child(floor_mi); Solid.exact(floor_mi)
	var face := atan2(-HUB_LOCAL.x, -HUB_LOCAL.z)
	for k in 10:                                              # pillars round the back 3/4 + a ring beam: a room you can see into
		var a := face + PI * 0.3 + k * (PI * 1.4 / 9.0)
		var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = Vector3(0.45, 3.6, 0.45); mi.mesh = b
		mi.position = Vector3(sin(a), 0, cos(a)) * (HUB_R - 0.35) + Vector3(0, 1.92, 0); mi.rotation.y = a
		mi.material_override = stone; hub.add_child(mi); Solid.box(mi)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = HUB_R - 0.7; tm.outer_radius = HUB_R; tm.rings = 32
	ring.mesh = tm; ring.position = Vector3(0, 3.85, 0); ring.scale = Vector3(1, 0.5, 1); ring.material_override = stone
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; hub.add_child(ring)
	var rsb := StaticBody3D.new(); var rcs := CollisionShape3D.new()      # (holes-1105: the ring beam on the pillars was decor —
	var rsh := ConcavePolygonShape3D.new()                                #  a web-swinger landed on a 4 m stone ring and fell through)
	rsh.set_faces(Transform3D(Basis.from_scale(ring.scale), Vector3.ZERO) * tm.get_faces())
	rcs.shape = rsh; rsb.add_child(rcs); rsb.position = ring.position; hub.add_child(rsb)
	var title := _label("TELEPORT HUB", 72, Color(0.85, 0.92, 1.0)); title.position = Vector3(0, 4.6, 0)
	title.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; hub.add_child(title)
	var ids := hub_dests()
	for i in ids.size():
		var col: Color = Color(0.6, 1.0, 0.7) if ids[i] == "city" else cities[ids[i]].def.col
		var lab: String = "LUMEN\nour city" if ids[i] == "city" else str(cities[ids[i]].def.label)
		_pad(self, _hub_pad_at(i, ids.size()), ids[i], lab, col, "" if ids[i] == "city" else "real map · OpenStreetMap")
	_pad(self, dest_pad("hub"), "", "← back to a city:\nstep on its pad", Color(0.5, 0.5, 0.55), "", false)
	_ranged(hub)

## a draw distance on every mesh + label under n (the hub's ~20 draws were drawn from all over Lumen)
static func _ranged(n: Node) -> void:
	var all: Array = n.find_children("*", "GeometryInstance3D", true, false)
	if n is GeometryInstance3D: all.append(n)
	for g in all:
		(g as GeometryInstance3D).visibility_range_end = HUB_RANGE * (0.5 if g is Label3D else 1.0)
		(g as GeometryInstance3D).visibility_range_end_margin = 10.0

func _city_pad(n: Node3D, c: Dictionary) -> void:
	_pad(self, c.pad + Vector3(0, 0.02, 0), "hub", "TELEPORT HUB\n(the temple)", Color(0.6, 0.85, 1.0), "")
	var cr := _label(str(n.data.get("credit", "")), 28, Color(0.9, 0.9, 0.9)); cr.position = c.pad + Vector3(0, 2.9, 0)
	cr.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(cr); _ranged(cr)

## a glowing disc: walking onto it asks the authority to send me to `to` ("" = a sign only)
func _pad(parent: Node3D, at: Vector3, to: String, text: String, col: Color, sub: String, live := true) -> void:
	var g := Node3D.new(); parent.add_child(g); g.global_position = at; g.name = "Pad_" + (to if to != "" else "sign")
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = PAD_R; cm.bottom_radius = PAD_R + 0.08
	cm.height = 0.06; cm.radial_segments = 24; mi.mesh = cm; mi.position = Vector3(0, 0.03, 0)
	var m := StandardMaterial3D.new(); m.albedo_color = col.darkened(0.4); m.emission_enabled = live; m.emission = col
	m.emission_energy_multiplier = 1.6; mi.material_override = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(mi); Solid.decor(mi)
	var lb := _label(text, 44, col.lightened(0.3)); lb.position = Vector3(0, 2.15, 0); lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	g.add_child(lb)
	if sub != "":
		var sl := _label(sub, 22, Color(0.8, 0.8, 0.8)); sl.position = Vector3(0, 1.6, 0); sl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		g.add_child(sl)
	_ranged(g)
	if to == "" or not live: return
	var ar := Area3D.new(); ar.collision_layer = 0; ar.collision_mask = Layers.PLAYER_BODY
	var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = PAD_R; sh.height = 2.0; cs.shape = sh
	cs.position = Vector3(0, 1.0, 0); ar.add_child(cs); g.add_child(ar)
	ar.body_entered.connect(func(b): _on_pad(b, to))
	# (telesafe-1106) a teleport SOURCE (server-ordered: the server grants the pass in _teleport_decide, so no landing spot)
	var land = dest_pad(to)
	Teleport.register("pad %s→%s" % [_where(at), to], "hub", land if land is Vector3 else at, func(): Net.teleport_request(to), at, Vector3.INF, false)

func _where(p: Vector3) -> String:
	var d := dest_at(p) if has_method("dest_at") else ""
	return (d if d != "" else "hub") + "@%d,%d" % [roundi(p.x), roundi(p.z)]

func _on_pad(b: Node, to: String) -> void:
	var me = Net.world.player if Net.world else null
	if me == null or not (b == me or (me.get("body") != null and b == me.get("body"))): return
	if Time.get_ticks_msec() / 1000.0 - _local_cool < 1.5: return     # (just arrived next to this pad's twin)
	Net.teleport_request(to)

func _label(t: String, size: int, col: Color) -> Label3D:
	var lb := Label3D.new(); lb.text = t; lb.pixel_size = 0.008; lb.font_size = size; lb.outline_size = 10; lb.modulate = col; TextBoard.board(lb)
	return lb

func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; return m

# ---------------------------------------------------------------- (lobby5b-1114, DK-112) THE SKYWALK TOWERS' PUBLIC LIFTS
## city_big.gd cuts a street-lift alcove + a sky lobby (its lift core) into every tower a skywalk meets and lists them in
## big.sky_lifts; each is TWO pads of this hub's kind: the street cab → "sky_<id>" (up), the sky cab → "skyg_<id>" (down).
## Same rules as every pad (the server checks you're IN the cab, cooldown, not sitting; grants the hop; sends only you).
var _sky_pads_built := false
## (d7c-vert-1115, Zeke 11-14 VR: "Street · Public Lift · Ground Floor acts like a TELEPORT" → a real elevator ride) the public lifts
## are LiftRides in a closed cabin now (city_big.gd _sky_lift_rides): no hub pads for them. IRIS_SKY_TELEPORT=1: the old pads (A/B)
var SKY_TELEPORT := OS.get_environment("IRIS_SKY_TELEPORT") == "1"
const SKY_LIFT_COL := Color(0.45, 0.95, 1.0)
const SKY_PAD_RANGE := 40.0               ## a lift pad + its words are drawn this close (labels 60 % of it)
func _big() -> Node3D:
	var cy = get_parent().get_node_or_null("City") if get_parent() else null
	var b = cy.get("big") if cy else null
	return b if b is Node3D and b.get("built") == true else null

func sky_lifts() -> Array:
	var b := _big()
	return b.sky_lifts if b != null and b.get("sky_lifts") is Array else []

func _sky_lift(dest: String) -> Variant:
	var id := dest.trim_prefix("skyg_").trim_prefix("sky_")
	for L in sky_lifts(): if L.id == id: return L
	return null

func _big_g(p: Vector3) -> Vector3:
	var b := _big()
	return b.to_global(p) if b != null and b.is_inside_tree() else p

func _build_sky_pads() -> void:
	_sky_pads_built = true
	for L in sky_lifts():
		_pad(self, _big_g(L.ground_pad) + Vector3(0, 0.02, 0), "sky_" + L.id, "SKY LOBBY  %d m" % roundi(float(L.y)), SKY_LIFT_COL, "public lift · skywalk")
		_pad(self, _big_g(L.sky_pad) + Vector3(0, 0.02, 0), "skyg_" + L.id, "STREET", SKY_LIFT_COL, "public lift · ground floor")
		for to in ["sky_" + L.id, "skyg_" + L.id]:           # (renderbudget: 14 pads round the skyline — drawn only up close)
			var g := get_node_or_null("Pad_" + to)
			if g == null: continue
			for gi in g.find_children("*", "GeometryInstance3D", true, false):
				(gi as GeometryInstance3D).visibility_range_end = SKY_PAD_RANGE * (0.6 if gi is Label3D else 1.0)
				(gi as GeometryInstance3D).visibility_range_end_margin = 4.0
	print("[dest] sky lifts: %d (pads %d)" % [sky_lifts().size(), sky_lifts().size() * 2])

## for tests: the layout + the streaming state
func describe() -> Dictionary:
	var d := {"growth_zone": [GROWTH_ZONE.position.x, GROWTH_ZONE.position.y, GROWTH_ZONE.end.x, GROWTH_ZONE.end.y],
		"hub": [HUB_POS.x, HUB_POS.y, HUB_POS.z], "cities": {}, "pads": {}}
	for id in cities:
		var c: Dictionary = cities[id]
		d.cities[id] = {"pos": [c.pos.x, c.pos.z], "built": c.node != null, "shown": c.shown, "pad": [c.pad.x, c.pad.y, c.pad.z],
			"load_ms": load_ms.get(id, -1), "tallest": _tallest(c.node) if c.node else 0.0}
	var pl := pad_list()
	for k in pl: d.pads[k] = [pl[k].at.x, pl[k].at.y, pl[k].at.z, pl[k].to]
	return d

static func _tallest(n) -> float:
	var t := 0.0
	for b in n.data.buildings: t = max(t, float(b.h))
	return t
