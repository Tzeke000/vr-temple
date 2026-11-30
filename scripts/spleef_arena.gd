extends Node3D
## THE SPLEEF ARENA (spleef-1105, Zeke Q10 "a Lumen rooftop", Q15 "a real fall into a visible pit") — the BUILD + the floor's
## look; the rules live in spleef_rules.gd, the round authority in spleef.gd (Net/Spleef). A child of the City (City-local
## frame), on the roof of the east canyon-wall skyscraper over Lumen Avenue (TOWER_WANT — not the EDM stage's Lumen Tower,
## not a flying-car pad roof). Arena frame: origin = the roof's centre, +y up.
##   THE PIT     16 × 16 m, PIT_D deep: solid walls round it from the roof up to the floor; a soft FOAM pad on its bottom.
##               You can see it through the gaps the moment a tile goes — and you really fall into it.
##   THE FLOOR   MAX_SIDE² tiles of 1 m, 0.25 m thick, ONE MultiMesh (one draw); each tile its own StaticBody3D (measured:
##               probes/spleef_colliders.gd — per-tile beat 4×4 chunks on break cost) carrying meta "spleef_tile" = its index.
##               A round uses the centred side × side square for its player count; the rest of the pit stays open.
##   THE DECK    a 2 m walkway round the pit at floor height (spectators, the lobby), a waist rail at the pit edge, a parapet
##               at the roof edge (nobody falls off the tower), the JOIN pad + the mode buttons (south), the leaderboard (north),
##               the shovel rack + the snowball bin (east)
##   LIFT PADS   step on the glowing pad on the avenue sidewalk by the tower → the deck; the deck's pad → back down
## spleef2-1105 (Zeke 11-05): STACKED FLOORS — MAX_FLOORS layers GAP apart over the pit (floor 0 = the bottom one, at the deck);
##   a round uses floors 0..n−1, everyone starts on the top one; break through and you FALL to the next; only under floor 0
##   is the pit. The stack stands in an INVISIBLE shaft (collision walls, no mesh) with glowing corner posts + an edge outline
##   per floor, so the deck and the street see every layer. One MultiMesh PER FLOOR (unused floors hidden: 0 draws).
## THE WAITING AREA at street level by the tower's avenue face: the RULE BOARD (on the facade), 5 rule buttons (mode, hits,
##   floor material, power, floors), 8 READY pads (stand on one = ready), the shovel rack. Everyone ready (min 2) ⇒ a
##   countdown there, then the ready players are sent up to the top floor.
## Debris: a broken tile becomes real fragments (shards.gd: same seeded burst on every client, never networked) that fall
## into the pit and fade.
const Rules := preload("res://scripts/spleef_rules.gd")
const Shards := preload("res://scripts/shards.gd")
const TOWER_WANT := Vector2(18.75, -22.0)   ## City-local x/z of the canyon-wall tower (city.gd BLOCK_X[2], BLOCK_Z[2])
const PIT_D := 5.0
const PAD_T := 0.3                          ## the foam pad on the pit's bottom
const FLOOR_Y := PAD_T + PIT_D              ## floor TOP (arena frame)
const HALF := Rules.MAX_SIDE * 0.5          ## the pit's inner half-width
const DECK_W := 2.0
const RAIL_H := 1.05
const PARAPET_H := 1.25
const SHAFT_TOP := FLOOR_Y + (Rules.MAX_FLOORS - 1) * Rules.GAP + 3.0   ## the invisible shaft walls reach this high
const READY_R := 0.42
const N_READY := 8
const SPECTATE := [Vector3(-5.0, FLOOR_Y, HALF + 1.1), Vector3(5.0, FLOOR_Y, HALF + 1.1), Vector3(-5.0, FLOOR_Y, -HALF - 1.1),
	Vector3(5.0, FLOOR_Y, -HALF - 1.1), Vector3(-HALF - 1.1, FLOOR_Y, -4.0), Vector3(-HALF - 1.1, FLOOR_Y, 4.0),
	Vector3(HALF + 1.1, FLOOR_Y, -6.0), Vector3(HALF + 1.1, FLOOR_Y, 6.0)]   ## out ⇒ you respawn on one of these (looking in)
const LIFT_ROOF := Vector3(-HALF - 1.0, FLOOR_Y, -1.5)  ## the deck's pad (west deck, toward the avenue)
const LIFT_R := 0.8
const N_SHOVELS := 8
const VIS_END := 450.0

var tower := {}                  ## the city.gd tower entry under me
var street_pad := Vector3.ZERO   ## arena frame: the street lift pad (on the sidewalk by the tower's avenue face)
var lobby_at := Vector3.ZERO     ## arena frame: the waiting area's centre (street level, by the avenue face)
var holo_places: Array = []      ## (holo2-1107) the kiosk + ad built here (holo_places.gd)
var lobby_box := AABB()          ## arena frame: who's inside counts as "in the lobby" (the ready gate waits for them)
var ready_pads: Array = []       ## arena frame centres of the READY pads
var rack_at := Vector3.ZERO      ## arena frame: the shovel rack (waiting area)
var tiles: Array = []            ## [StaticBody3D] per tile (N_TILES = floors × 256)
var _shapes: Array = []          ## [CollisionShape3D] per tile
## (deployfix-1106) ONE MultiMesh for the WHOLE stack (instance i = tile i; floors are contiguous: floor_of(i) = i / PER_FLOOR),
## so the shown floors are its first `floors_shown × PER_FLOOR` instances (visible_instance_count). Was one MultiMesh per floor:
## between rounds all 10 floors show ⇒ 10 draws from the deck, the avenue and the street (xr/renderbudget RB2: spleef_deck
## 179 / spleef_top 181 > 170) for one draw's worth of identical boxes. A tile change still uploads only its dirty region.
var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _ready_mm: MultiMesh
var floors_shown := Rules.MAX_FLOORS
var build_ms := 0.0              ## (tests) how long the floors' bodies took to build
var _state := PackedByteArray()  ## what is DRAWN: 0 whole, 1 cracked, 2 gone, 3 not in play
var material := "snow"
var buttons := {}                ## kind -> press_button node
var board: Label3D               ## the leaderboard
var status_lbl: Label3D          ## the round's state + the announcer's last line
var mode_lbl: Label3D
var shovels: Array = []
var rules_lbl: Label3D           ## the waiting area's rule board (on the facade)
var _lift_cool := 0.0
var debris_made := 0             ## (tests) fragments spawned so far on this peer

static func pick_tower(towers: Array) -> Dictionary:
	var best := {}; var bd := INF
	for t in towers:
		if t.has("district"): continue
		var d := Vector2(t.c.x, t.c.z).distance_to(TOWER_WANT)
		if d < bd: bd = d; best = t
	return best if bd < 4.0 else {}

func setup(city: Node3D) -> bool:
	tower = pick_tower(city.towers)
	if tower.is_empty(): push_warning("[spleef] no canyon tower at %s — no arena" % TOWER_WANT); return false
	var s: Vector3 = tower.s
	position = Vector3(tower.c.x, s.y, tower.c.z)
	tower["pent"] = FLOOR_Y + PARAPET_H + 1.0         # the flying cars' planner flies over the arena, not through it
	tower["spleef"] = true
	street_pad = Vector3(-s.x * 0.5 - 0.9, -s.y + 0.1, 3.0)    # the avenue face (−x), ON the sidewalk (its top is 0.10 m up)
	var face := -s.x * 0.5; var gy := -s.y + 0.1
	lobby_at = Vector3(face - 2.5, gy, -5.0)
	lobby_box = AABB(Vector3(face - 7.0, gy - 1.0, -12.0), Vector3(7.5, 4.5, 14.0))
	ready_pads.clear()
	for k in N_READY: ready_pads.append(Vector3(face - 2.2 - (k / 4) * 1.2, gy, -9.4 + (k % 4) * 1.2))
	rack_at = Vector3(face - 0.35, gy, -1.2)
	name = "SpleefArena"; add_to_group("spleef_arena")
	return true

func _ready() -> void:
	_build_structure()
	_build_floor()
	_build_deck_things()
	_build_lobby()
	_build_tools()
	set_floor(PackedByteArray(), "snow", Rules.MAX_SIDE, Rules.MAX_FLOORS, 1)
	_tp_spots.call_deferred()

# ---------------------------------------------------------------- the structure (few draws: one mesh per material)
func _mat(c: Color, rough := 0.85, emit := 0.0, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = Color(c, alpha); m.roughness = rough
	if emit > 0.0: m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = emit
	if alpha < 1.0: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _boxes(nm: String, boxes: Array, m: Material, solid := true, surface := "stone", shadow := true) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sb: StaticBody3D = null
	if solid:
		sb = StaticBody3D.new(); sb.name = nm + "Body"; sb.set_meta("surface", surface); add_child(sb)
	for b in boxes:
		var at: Vector3 = b[0]; var sz: Vector3 = b[1]
		var bm := BoxMesh.new(); bm.size = sz
		st.append_from(bm, 0, Transform3D(Basis(), at))
		if sb:
			var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = sz; cs.shape = bs; cs.position = at; sb.add_child(cs)
	st.generate_normals()
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = st.commit(); mi.material_override = m
	mi.visibility_range_end = VIS_END
	if not shadow: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); Solid.decor(mi)
	return mi

func _build_structure() -> void:
	var o := HALF + DECK_W                                  # the deck's outer half-width
	var wt := DECK_W                                        # the walls ARE the deck (solid from the roof up)
	var walls := [[Vector3(0, FLOOR_Y * 0.5, HALF + wt * 0.5), Vector3(o * 2.0, FLOOR_Y, wt)],
		[Vector3(0, FLOOR_Y * 0.5, -HALF - wt * 0.5), Vector3(o * 2.0, FLOOR_Y, wt)],
		[Vector3(HALF + wt * 0.5, FLOOR_Y * 0.5, 0), Vector3(wt, FLOOR_Y, HALF * 2.0)],
		[Vector3(-HALF - wt * 0.5, FLOOR_Y * 0.5, 0), Vector3(wt, FLOOR_Y, HALF * 2.0)]]
	_boxes("SpleefWalls", walls, _mat(Color(0.22, 0.23, 0.27), 0.8))
	_boxes("SpleefFoam", [[Vector3(0, PAD_T * 0.5, 0), Vector3(HALF * 2.0, PAD_T, HALF * 2.0)]], _mat(Color(0.85, 0.25, 0.55), 1.0), true, "foam", false)
	var rails := []                                          # the roof-edge parapet (solid)
	for sgn in [-1.0, 1.0]:
		rails.append([Vector3(0, FLOOR_Y + PARAPET_H * 0.5, sgn * (o - 0.1)), Vector3(o * 2.0, PARAPET_H, 0.2)])
		rails.append([Vector3(sgn * (o - 0.1), FLOOR_Y + PARAPET_H * 0.5, 0), Vector3(0.2, PARAPET_H, o * 2.0)])
	_boxes("SpleefRails", rails, _mat(Color(0.3, 0.95, 1.0), 0.4, 1.6), true, "metal", false)
	# THE SHAFT: invisible walls round the stack from the deck up (nobody walks off a floor or onto one from the deck), and
	# what you SEE of it: 4 glowing corner posts + a thin edge bar round every floor (one mesh, no collision)
	var sh := SHAFT_TOP - FLOOR_Y + 0.3
	var wall := StaticBody3D.new(); wall.name = "SpleefShaft"; wall.set_meta("surface", "glass"); add_child(wall)
	for b in [[Vector3(0, 0, HALF + 0.1), Vector3(HALF * 2.0 + 0.4, sh, 0.2)], [Vector3(0, 0, -HALF - 0.1), Vector3(HALF * 2.0 + 0.4, sh, 0.2)],
			[Vector3(HALF + 0.1, 0, 0), Vector3(0.2, sh, HALF * 2.0)], [Vector3(-HALF - 0.1, 0, 0), Vector3(0.2, sh, HALF * 2.0)]]:
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = b[1]; cs.shape = bs
		cs.position = b[0] + Vector3(0, FLOOR_Y - 0.3 + sh * 0.5, 0); wall.add_child(cs)
	var frame := []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			frame.append([Vector3(sx * (HALF + 0.1), (FLOOR_Y + SHAFT_TOP) * 0.5, sz * (HALF + 0.1)), Vector3(0.12, SHAFT_TOP - FLOOR_Y, 0.12)])
	for f in Rules.MAX_FLOORS:
		var y := FLOOR_Y + f * Rules.GAP + 0.06
		for sgn in [-1.0, 1.0]:
			frame.append([Vector3(0, y, sgn * (HALF + 0.1)), Vector3(HALF * 2.0 + 0.2, 0.05, 0.05)])
			frame.append([Vector3(sgn * (HALF + 0.1), y, 0), Vector3(0.05, 0.05, HALF * 2.0)])
	_boxes("SpleefFrame", frame, _mat(Color(0.3, 0.95, 1.0), 0.4, 1.6), false, "metal", false)

# ---------------------------------------------------------------- the floor
func _build_floor() -> void:
	var t0 := Time.get_ticks_usec()
	var n := Rules.N_TILES
	var bm := BoxMesh.new(); bm.size = Vector3(Rules.TILE - 0.03, Rules.THICK, Rules.TILE - 0.03)
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.roughness = 0.35
	_mm = MultiMesh.new(); _mm.transform_format = MultiMesh.TRANSFORM_3D; _mm.use_colors = true; _mm.mesh = bm   # ONE draw, the whole stack
	_mm.instance_count = Rules.MAX_FLOORS * Rules.PER_FLOOR
	_mmi = MultiMeshInstance3D.new(); _mmi.name = "SpleefTiles"; _mmi.multimesh = _mm
	_mmi.material_override = m; _mmi.visibility_range_end = VIS_END
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (the pit under it is lit; no extra shadow pass)
	add_child(_mmi); Solid.decor(_mmi)
	_state.resize(n); _state.fill(255)
	for i in n:
		var sb := StaticBody3D.new(); sb.name = "Tile%d" % i
		sb.set_meta("spleef_tile", i); sb.set_meta("surface", "snow")
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(Rules.TILE, Rules.THICK, Rules.TILE); cs.shape = bs
		sb.add_child(cs); sb.position = Rules.centre(i) + Vector3(0, FLOOR_Y - Rules.THICK * 0.5, 0)
		tiles.append(sb); _shapes.append(cs)                # (in the tree only while its floor is SOLID — set_floor / _solid_tile)
	_in_tree.resize(n); _in_tree.fill(0)
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	print("[spleef] %d floors × %d tiles built in %.1f ms" % [Rules.MAX_FLOORS, Rules.PER_FLOOR, build_ms])

## the whole stack's state (authority's packed bytes, or empty = all whole) for a side × side round of `mat` on `floors`.
## `solid` = how many floors (from the bottom) have their per-tile BODIES in the scene tree (−1 = all `floors`): spleef.gd
## passes the round's floors in play / winner, and 1 between rounds. A floor that SHOWS above those stands on ONE slab body
## (the whole 16 × 16 m floor, no "spleef_tile" meta: nothing to break between rounds) — still solid, never a hole (holes H2).
## (r4land-1106) all 2,560 tile bodies sat in the physics space round the clock: ~1.2 ms on EVERY physics tick anywhere in
## the world (xr/r4perf at the avenue: 24–26 vs 20–22 ms of physics per frame), which in the 3-steps-a-frame VR sim slowed
## game time itself (xr/run R4). A disabled shape doesn't help (measured) — the body has to leave the tree.
var _in_tree := PackedByteArray()  ## per tile: 1 = its body is in the scene tree
func set_floor(state: PackedByteArray, mat: String, side: int, floors := Rules.MAX_FLOORS, solid := -1) -> void:
	material = mat if Rules.MATERIALS.has(mat) else "snow"
	var n := Rules.N_TILES
	var shown := 0
	if solid < 0: solid = floors
	for i in n:
		_solid_tile(i, Rules.floor_of(i) < solid)
		var s := 0 if state.is_empty() or i >= state.size() else int(state[i])
		if state.is_empty() and not Rules.in_play(i, side, floors): s = 3
		if s <= 2: shown = maxi(shown, Rules.floor_of(i) + 1)
		tiles[i].set_meta("surface", Rules.MATERIALS[material].mat if material != "wood" else "wood")
		set_tile(i, s, false)
	floors_shown = shown
	_mm.visible_instance_count = -1 if shown >= Rules.MAX_FLOORS else shown * Rules.PER_FLOOR   # floors above the last shown: not drawn
	_mmi.visible = shown > 0
	for f in Rules.MAX_FLOORS: _slab(f, f >= solid and f < shown)

var _slabs: Array = []             ## per floor: its one-body stand-in between rounds (null until first needed)
func _slab(f: int, on: bool) -> void:
	if _slabs.is_empty(): _slabs.resize(Rules.MAX_FLOORS)
	var b: StaticBody3D = _slabs[f]
	if b == null:
		if not on: return
		b = StaticBody3D.new(); b.name = "SpleefSlab%d" % f
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new()
		bs.size = Vector3(Rules.MAX_SIDE * Rules.TILE, Rules.THICK, Rules.MAX_SIDE * Rules.TILE); cs.shape = bs; b.add_child(cs)
		b.position = Vector3(0, f * Rules.GAP + FLOOR_Y - Rules.THICK * 0.5, 0); _slabs[f] = b
	b.set_meta("surface", Rules.MATERIALS[material].mat if material != "wood" else "wood")
	if on and not b.is_inside_tree(): add_child(b)
	elif not on and b.is_inside_tree(): remove_child(b)

func _solid_tile(i: int, on: bool) -> void:
	if (_in_tree[i] == 1) == on: return
	_in_tree[i] = 1 if on else 0
	if on: add_child(tiles[i])
	else: remove_child(tiles[i])

func solid_tiles() -> int:                 ## (tests) tile bodies in the scene tree right now
	var c := 0
	for b in _in_tree: c += b
	return c

func solid_slabs() -> int:                 ## (tests) floor slabs in the scene tree right now
	var c := 0
	for b in _slabs:
		if b != null and b.is_inside_tree(): c += 1
	return c

func _exit_tree() -> void:                 ## the bodies out of the tree are mine to free
	for i in _in_tree.size():
		if _in_tree[i] == 0 and is_instance_valid(tiles[i]): tiles[i].free()
	for b in _slabs:
		if b != null and is_instance_valid(b) and not b.is_inside_tree(): b.free()

## one tile's state change (0 whole, 1 cracked, 2 gone, 3 not in play); fx = the break burst
func set_tile(i: int, s: int, fx := true) -> void:
	if i < 0 or i >= _state.size(): return
	var was := int(_state[i])
	_state[i] = s
	var on := s <= 1
	(_shapes[i] as CollisionShape3D).set_deferred("disabled", not on)
	var c := Rules.centre(i) + Vector3(0, FLOOR_Y - Rules.THICK * 0.5, 0)
	_mm.set_instance_transform(i, Transform3D(Basis() if on else Basis().scaled(Vector3.ONE * 0.0001), c))
	var md: Dictionary = Rules.MATERIALS[material]
	var col: Color = md.col if s == 0 else md.crack
	if s == 0 and Rules.floor_of(i) % 2 == 1: col = col.darkened(0.12)   # alternate floors a shade apart: you can tell them apart
	_mm.set_instance_color(i, col)
	if fx and s == 2 and was <= 1: _debris(i)

func tile_state(i: int) -> int:
	return int(_state[i]) if i >= 0 and i < _state.size() else 3

func _debris(i: int) -> void:
	if DisplayServer.get_name() == "headless": return
	var c := to_global(Rules.centre(i) + Vector3(0, FLOOR_Y - Rules.THICK * 0.5, 0))
	var tmp := RigidBody3D.new(); tmp.mass = 6.0 if material != "wood" else 9.0
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(Rules.TILE - 0.03, Rules.THICK, Rules.TILE - 0.03); mi.mesh = bm
	tmp.add_child(mi)
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = bm.size; cs.shape = bs; tmp.add_child(cs)
	tmp.freeze = true; tmp.collision_layer = 0; tmp.collision_mask = 0
	add_child(tmp); tmp.global_position = c
	var mat := StandardMaterial3D.new(); mat.albedo_color = Rules.MATERIALS[material].col; mat.roughness = 0.4
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fam: String = {"snow": "other", "ice": "glass", "glass": "glass", "wood": "wood"}[material]
	Shards.spawn_async(tmp, c + Vector3(0, 0.1, 0), Vector3(0, -1.0, 0), 1105 + i, fam, mat, func(made: Array):
		debris_made += made.size()
		if is_instance_valid(tmp): tmp.queue_free())

# ---------------------------------------------------------------- the deck: join pad, buttons, boards, lift pads
func _label(txt: String, at: Vector3, yaw: float, px := 64, w := 900) -> Label3D:
	var l := Label3D.new(); l.text = txt; l.font_size = px; l.pixel_size = 0.004; l.width = w; TextBoard.board(l)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.position = at; l.rotation.y = yaw
	l.modulate = Color(0.85, 0.97, 1.0); l.outline_size = 10; l.visibility_range_end = 120.0
	add_child(l); return l

func _disc(at: Vector3, r: float, col: Color) -> void:
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = r; cm.bottom_radius = r; cm.height = 0.04; mi.mesh = cm
	mi.material_override = _mat(col, 0.4, 2.0); mi.position = at + Vector3(0, 0.02, 0); mi.visibility_range_end = 200.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); Solid.decor(mi)

func _build_deck_things() -> void:
	status_lbl = _label("SPLEEF", Vector3(0, FLOOR_Y + 3.2, HALF + DECK_W - 0.25), PI, 96, 1500)
	mode_lbl = _label("", Vector3(0, FLOOR_Y + 1.9, HALF + DECK_W - 0.25), PI, 52, 1500)
	board = _label("LEADERBOARD", Vector3(0, FLOOR_Y + 2.6, -HALF - DECK_W + 0.25), 0.0, 56, 900)
	_disc(LIFT_ROOF, LIFT_R, Color(1.0, 0.4, 0.9))
	_disc(street_pad, LIFT_R, Color(1.0, 0.4, 0.9))
	# (d7c-small-1115, Zeke VR 11-14 23:07: "I can't read it without leaning way back") the lift signs stood OVER their pads
	# (2.2 m straight up from the street one): now at EYE LEVEL BESIDE each pad, facing whoever stands on it / walks up —
	# the street one on the tower's facade behind the pad, the roof one on the deck beside it. Guard: pad_signs() +
	# harness spleefkiosk KP1 (no sign over a pad's footprint, every sign 1.3–1.9 m over its pad)
	pad_sign_street = _label("↑ SPLEEF — ride up to the roof", street_pad + Vector3(0.84, SIGN_Y, 0), -PI * 0.5, 44, 700)
	pad_sign_roof = _label("↓ STREET — ride down", LIFT_ROOF + Vector3(0, SIGN_Y, -(LIFT_R + 0.45)), 0.0, 44, 600)

const SIGN_Y := 1.6                       ## (d7c-small-1115) a lift sign's centre over its pad: eye level
var pad_sign_street: Label3D
var pad_sign_roof: Label3D
## (tests) [pad centre, sign centre] for both lift pads (arena frame)
func pad_signs() -> Array:
	return [[street_pad, pad_sign_street.position if pad_sign_street else Vector3.INF], [LIFT_ROOF, pad_sign_roof.position if pad_sign_roof else Vector3.INF]]

## THE WAITING AREA (street level, the avenue face): the rule board on the facade, 5 rule buttons on plinths, 8 READY pads
## (ONE MultiMesh: green = someone's ready on it), the shovel rack
const RULE_KINDS := ["tool", "hits", "material", "power", "floors"]
func _build_lobby() -> void:
	var face: float = -float(tower.s.x) * 0.5 if not tower.is_empty() else lobby_at.x + 2.5
	var gy := lobby_at.y
	rules_lbl = _label("SPLEEF — WAITING AREA", Vector3(face - 0.06, gy + 3.4, -6.0), -PI * 0.5, 60, 1700)
	rules_lbl.visibility_range_end = 90.0
	var PB = load("res://scripts/press_button.gd")
	var plinths := []
	for k in RULE_KINDS.size():
		var b: Node3D = Node3D.new(); b.set_script(PB)
		b.color = Color(0.3, 0.8, 1.0)
		b.position = Vector3(face - 0.55, gy + 0.95, -9.6 + k * 1.1)
		add_child(b)
		plinths.append([Vector3(b.position.x, gy + 0.46, b.position.z), Vector3(0.3, 0.92, 0.3)])
		var kind: String = RULE_KINDS[k]
		b.pressed.connect(func(): Net.spleef.press(kind))
		buttons[kind] = b
	_boxes("SpleefLobbyPlinths", plinths, _mat(Color(0.18, 0.19, 0.22))).visibility_range_end = 120.0
	var row := _label("MODE   HITS   FLOOR  POWER  FLOORS", Vector3(face - 0.25, gy + 1.3, -7.4), -PI * 0.5, 34, 1400)
	row.autowrap_mode = TextServer.AUTOWRAP_OFF
	_ready_mm = MultiMesh.new(); _ready_mm.transform_format = MultiMesh.TRANSFORM_3D; _ready_mm.use_colors = true
	var cm := CylinderMesh.new(); cm.top_radius = READY_R; cm.bottom_radius = READY_R; cm.height = 0.04; _ready_mm.mesh = cm
	_ready_mm.instance_count = ready_pads.size()
	for k in ready_pads.size():
		_ready_mm.set_instance_transform(k, Transform3D(Basis(), ready_pads[k] + Vector3(0, 0.02, 0)))
		_ready_mm.set_instance_color(k, Color(0.35, 0.4, 0.45))
	var rmi := MultiMeshInstance3D.new(); rmi.name = "SpleefReadyPads"; rmi.multimesh = _ready_mm
	var rm := StandardMaterial3D.new(); rm.vertex_color_use_as_albedo = true; rm.emission_enabled = true; rm.emission = Color(0.2, 0.9, 0.4)
	rm.emission_energy_multiplier = 0.4; rmi.material_override = rm; rmi.visibility_range_end = 150.0
	rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rmi); Solid.decor(rmi)
	_label("READY — stand on a pad", ready_pads[1].lerp(ready_pads[6], 0.5) + Vector3(0, 0.3, 0), -PI * 0.5, 40, 900).rotation_degrees.x = -60.0
	# (holo2-1107) the RULES KIOSK + the street's hologram ad by the waiting area (data/holo_content.json, anchor "spleef")
	holo_places = load("res://scripts/holo_places.gd").spawn("spleef", self, lobby_at)
	for n in holo_places:                                   # (spleef-1109) the kiosk's PLAY SOLO button (status board) → the rules
		if n.has_signal("action"): n.action.connect(func(id: String): if Net.spleef: Net.spleef.press(id))

## which READY pad a point is on (-1 = none) — arena frame
func ready_pad_at(l: Vector3) -> int:
	for k in ready_pads.size():
		var p: Vector3 = ready_pads[k]
		if Vector2(l.x - p.x, l.z - p.z).length() < READY_R + 0.08 and l.y > p.y - 0.4 and l.y < p.y + 2.4: return k
	return -1

func show_ready(on: Array) -> void:
	if _ready_mm == null: return
	for k in ready_pads.size(): _ready_mm.set_instance_color(k, Color(0.2, 1.0, 0.4) if k in on else Color(0.35, 0.4, 0.45))

func lift_check(delta: float) -> void:                   # (the local player only — like the stage tower's lift pads)
	_lift_cool = maxf(0.0, _lift_cool - delta)
	if _lift_cool > 0.0: return
	var me = Net.world.player if Net.world else null
	if me == null or not me is Node3D: return
	var p: Vector3 = to_local(_feet_of(me))
	var cy = get_parent()
	# (telesafe-1106) the lift is a RIDE (lift_ride.gd), not a teleport: up the face, over the parapet, onto the deck — measured motion
	if Vector2(p.x - street_pad.x, p.z - street_pad.z).length() < LIFT_R and absf(p.y - street_pad.y) < 2.0:
		_lift_cool = 1.5; LiftRide.request(LIFT_UP)
	elif Vector2(p.x - LIFT_ROOF.x, p.z - LIFT_ROOF.z).length() < LIFT_R and absf(p.y - FLOOR_Y) < 2.0:
		_lift_cool = 1.5; LiftRide.request(LIFT_DOWN)

func _feet_of(me) -> Vector3:
	if me.has_method("get_pose"):
		var h: Vector3 = me.get_pose()["head"].origin
		return h - Vector3(0, 1.5 if not "_pos" in me else 0.3, 0)
	return me.global_position

## send the LOCAL player to `at` (world) facing `face` — city.gd's send_player (webs dropped, velocity zeroed), or my bot
## (telesafe-1106) the lift's two rides (every peer — the server checks a request against the same path). The path: from the pad
## straight up the face (0.9 m off it) to RIDE_CLEAR over the deck, across over the parapet, down onto the deck beside the pad
## (along the DECK: the floor beside it may be open pit); and back. (Was: two teleport spots, netsafe-1106.)
const LIFT_UP := "spleef lift up"
const LIFT_DOWN := "spleef lift down"
const RIDE_CLEAR := 3.5
func _tp_spots() -> void:
	if not is_inside_tree(): return
	var s0 := street_pad + Vector3(0, 0.05, 0)
	var roof := LIFT_ROOF + Vector3(0, 0.05, 1.6)
	var top := FLOOR_Y + RIDE_CLEAR
	var up := [s0, Vector3(s0.x, top, s0.z), Vector3(roof.x, top, roof.z), roof]
	LiftRide.register(LIFT_UP, up.map(func(q): return to_global(q)), LIFT_R + 0.4)
	var r0 := LIFT_ROOF + Vector3(0, 0.05, 0)
	var street := street_pad + Vector3(-1.6, 0.05, 0)
	var down := [r0, Vector3(r0.x, top, r0.z), Vector3(street.x, top, street.z), street]
	LiftRide.register(LIFT_DOWN, down.map(func(q): return to_global(q)), LIFT_R + 0.4)

func _send(me, at: Vector3, face: Vector3, _cy, reason := "spleef") -> void:
	Teleport.go(me, at, face, reason, {"eye": at + Vector3(0, 0.3, 0)})   # (telesafe-1106) THE teleport (my bot's eye sits 0.3 m up here)

func _physics_process(delta: float) -> void:
	lift_check(delta)

# ---------------------------------------------------------------- the tools (props on every peer, same ids)
const SHOVEL_GLB := "res://props/spleef_shovel/spleef_shovel.glb"
const SHOVEL_S := 1.0 / 77.1016         ## the model is 77.1 units long, blade tip to D-handle top → 1.00 m
## (shovelgrip-1109) THE BLADE IN THE SHOVEL'S OWN FRAME (measured from the model's vertices in the prop frame, 11-09) — for the
## future damage system (Zeke 11-09: flat = blunt, edge = slicing, tip = small piercing). Nothing reads these for damage yet.
##   TIP   the point, local −Y: y = −0.50, 8.8 cm wide there (a pointed spade) → piercing
##   EDGES the blade's two long sides, local ±X: x = ±0.113, y −0.20 … −0.44 → slicing
##   FACE  the flat, normal local ±Z: the DIG face (concave, the scoop side) faces +Z, the back (convex, shaft side) −Z → blunt
##   the blade spans y −0.20 … −0.50 (the parts' blade box: y −0.36 ± 0.135); the shaft is local +Y up to the D-handle (y 0.50)
const SHOVEL_TIP := Vector3(0, -0.50, 0)
const SHOVEL_EDGE_X := 0.113
const SHOVEL_BLADE_Y := Vector2(-0.50, -0.20)
const SHOVEL_FACE := Vector3(0, 0, 1)
func _build_tools() -> void:
	var PR = load("res://scripts/prop.gd")
	var RACK_AT: Vector3 = rack_at
	for k in N_SHOVELS:
		var p: RigidBody3D = RigidBody3D.new(); p.set_script(PR)
		p.prop_id = "spleef_shovel_%d" % k
		# (spleef-1109, Iris 11-09: a real model) the D-handle spade "Dirty Shovel" (tediuminteractive, CC BY — props/spleef_shovel/
		# ASSETS.md) is what you SEE, 1.00 m long; what COLLIDES is three parts matched to it: the blade (0.21 × 0.27 m, its
		# lower 0.30 m), the shaft (Ø 3.6 cm) and the D-handle (0.11 m wide, the top 0.15 m)
		p.parts = [{"k": "box", "s": Vector3(0.2, 0.27, 0.012), "c": Color(0.62, 0.64, 0.68), "m": "steel", "o": Transform3D(Basis(), Vector3(0, -0.36, -0.012))},
			{"k": "cylinder", "s": Vector3(0.018, 0.6, 0.018), "c": Color(0.55, 0.38, 0.22), "m": "oak", "o": Transform3D(Basis(), Vector3(0, 0.07, 0.0))},
			{"k": "box", "s": Vector3(0.11, 0.13, 0.03), "c": Color(0.55, 0.38, 0.22), "m": "oak", "o": Transform3D(Basis(), Vector3(0, 0.43, 0.0))}]
		p.vis_model = SHOVEL_GLB
		p.vis_xform = Transform3D(Basis.from_scale(Vector3.ONE * SHOVEL_S), Vector3(0, 0.82 * SHOVEL_S, -0.7 * SHOVEL_S))
		p.set_meta("spleef_tool", "shovel")
		# (spleef-1109, Zeke 11-06 + 11-08: "the shovels react really weird, not like a shovel … slip around in the hand … STILL
		# BROKEN") the parts alone gave UNIFORM density: a 20 × 26 × 1.2 cm SOLID steel plate = 4.9 kg on a 0.6 kg shaft — a
		# 5.5 kg shovel with its centre of mass IN the blade, held by the shaft ~0.4–1 m away (a 20–50 N·m pull on the hold).
		# A real garden spade is ~1.6–2 kg (a 1–2 mm pressed-steel blade on an ash handle) — the server already judges hits
		# with 1.6 kg (spleef.gd). Now: the real mass distribution (prop.gd mass_model: shaft 0.7 + D-handle 0.15 + blade
		# 0.75 kg) ⇒ 1.6 kg, balanced on the shaft just above the blade; and HANDLE GRIPS (prop.gd: the shaft lies IN the fist)
		# — like the armory's weapons.
		p.mass_model = [{"from": Vector3(0, -0.22, 0), "to": Vector3(0, 0.37, 0), "kg": 0.7, "w": 0.018},
			{"at": Vector3(0, 0.44, 0), "kg": 0.15, "w": 0.05},
			{"from": Vector3(0, -0.22, 0), "to": Vector3(0, -0.5, 0), "kg": 0.75, "taper": 0.3, "w": 0.1}]
		# TWO GRIPS: the shaft (a hand slides on anywhere along it, the shaft IN the fist) + the D-handle's crossbar.
		# (shovelgrip-1109, Zeke 11-09 "make sure that it's faced correctly where it's actually going to do damage") the shaft
		# grip is FIXED: the blade (SHOVEL_TIP) always leaves by the thumb side — out along the stick, so a stab drives the
		# tip into the tile — and the dig face (SHOVEL_FACE) toward the knuckles. It was the nearest-sign rule: taken
		# handle-first (off the rack, or placed in the palm by the sim) the blade came out BACKWARDS, at the holder's thigh
		# (measured: shovel +Y = world −Z with the hand facing −Z, xr/xr_shovel S5)
		p.grips = [{"at": Vector3(0, 0.07, 0), "curl": Vector2(0.95, 0.85), "axis": Vector3(0, -1, 0), "edge": SHOVEL_FACE, "len": 0.55, "reach": 0.32, "fixed": true},
			{"at": Vector3(0, 0.475, 0), "curl": Vector2(0.95, 0.85), "axis": Vector3(1, 0, 0), "len": 0.07, "reach": 0.12}]
		p.continuous_cd = true                                  # (a fast stab into a 25 cm tile: no tunnelling)
		# lying ACROSS the rack's top (handle along −x, toward the avenue; the blade flat): props spawned standing in it fell over
		p.transform = Transform3D(Basis(Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, -1, 0)).orthonormalized(), RACK_AT + Vector3(-0.3, 0.96, -1.4 + k * 0.4))
		_tool_holder().add_child(p); Props.register(p); shovels.append(p)
	# the rack (solid). (spleef2-1105: no snowball bin — snowballs are INFINITE: VR pulls them from a hip pocket, desktop
	# reloads; they're light local projectiles, spleef_snowball.gd, not props)
	_boxes("SpleefRack", [[RACK_AT + Vector3(0, 0.45, 0), Vector3(0.5, 0.9, 3.4)]], _mat(Color(0.35, 0.3, 0.26)), true, "wood")

## (spleef-1109b) the tools' parent: a sibling of the arena under the City, at the arena's transform, marked "lod_self". The
## City's Lumen LOD (city.gd _build_lod/_lod_apply) hides every City child but props + lod_self ones once you're out of Lumen —
## a shovel that was the ARENA's child vanished from the hand of anyone who carried it out (it kept its physics; measured in
## xr/xr_shovel with the probe's pose "vis": hidden_by /root/World/City/SpleefArena). Props stay drawn, like City-level props.
var _tools_node: Node3D = null
func _tool_holder() -> Node3D:
	if _tools_node: return _tools_node
	var par := get_parent() as Node3D
	if par == null: _tools_node = self; return self              # (not in a City: as before)
	_tools_node = Node3D.new(); _tools_node.name = "SpleefTools"; _tools_node.set_meta("lod_self", true)
	_tools_node.transform = transform
	par.add_child(_tools_node)
	return _tools_node

func tool_props() -> Array:
	return shovels

## a tile's centre (world), its top
func tile_world(i: int) -> Vector3:
	return to_global(Rules.centre(i) + Vector3(0, FLOOR_Y, 0))

func spectate_spot(k: int) -> Vector3:
	return to_global(SPECTATE[k % SPECTATE.size()])

func floor_top_world() -> float:           ## the BOTTOM floor's top (under it: the pit = out)
	return to_global(Vector3(0, FLOOR_Y, 0)).y

func floor_top_of(f: int) -> float:
	return to_global(Vector3(0, FLOOR_Y + f * Rules.GAP, 0)).y

func show_text(status: String, mode: String, board_txt: String, rules_txt := "") -> void:
	if rules_lbl and rules_txt != "": rules_lbl.text = rules_txt
	if status_lbl: status_lbl.text = status
	if mode_lbl: mode_lbl.text = mode
	if board and board_txt != "": board.text = board_txt
