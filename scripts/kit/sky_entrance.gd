extends RefCounted
## THE SKY ENTRANCE (skydoor-1111, list DK-69 — Zeke 11-11: "The parking spots for cars … need doors so the people who get out
## of the flying cars can actually enter the building from there. … build an entrance like that that's 1 story that you can
## just put in a building, and make like 5–10 different kinds."): ONE STOREY (the kit's FH = 4.2 m) that drops into any facade
## at any floor —
##   a recessed VESTIBULE (the portal on the facade plane, the door line REC m in), REAL DOORS that open as you come near
##   (entrance_door.gd: slide / swing / revolve), a lit threshold, a sign, and a small FOYER behind the doors (lobby floor,
##   two elevator doors with a ▼ lamp — "this way down") — walkable + solid all round: floor, ceiling, side walls, back wall,
##   the door wall either side of the opening, the portal's pilasters.
## FRAME: origin = the bottom centre of the opening ON the facade plane, +Z = OUT (toward the deck / street), the building's
##   inside = −Z; the module fills x ±W/2, y 0…FH, z −DEPTH…0 (+ the portal's 0.3 m lip outward). Its floor top is FLOOR_LIFT
##   above y 0 (no z-fight with a deck/lot flush at y 0; a 2 cm step).
##   The HOST must leave that box open (cut()): building_kit.gd does it for its own towers (spec.entrances) — the storey is a
##   notched prism + a split collider; any other host gets the box to cut.
## KINDS (KINDS below): 10 — glass curtain · stone arch · metal + neon · wood + warm light · holo-glass (AURELION: its panels are holo_board boxes) · art-deco ·
##   industrial · minimal white · garden / green wall · luxury gold. Each its own door type + materials, ALL from the kit's
##   batched parts (boxes / cylinders through city_kit: one draw per mesh × material per cell, shared by every module in a cell),
##   no shadow casting on any of its parts, visibility ranges 220 m (detail) / 400 m (the portal + sign). The door's moving
##   leaves are ONE merged mesh per leaf (entrance_door.gd).
const Kit := preload("res://scripts/city_kit.gd")
const Door := preload("res://scripts/kit/entrance_door.gd")
const TextBoard := preload("res://scripts/ui/text_board.gd")
const HoloBoard := preload("res://scripts/holo_board.gd")   ## the ONE hologram template (Zeke 11-06: every holo sign is a holo_board box)
const FH := 4.2
const W := 7.6                    ## m — the module's width along the facade (the hole in the host)
const DEPTH := 7.0                ## m — how far it reaches into the building
const REC := 1.8                  ## m — the door line's recess behind the facade plane (the vestibule)
const DW := 2.6                   ## m — the door opening (slide / swing); a revolve drum is DRUM_R
const DH := 2.9
const DRUM_R := 1.5
const T := 0.3                    ## wall / slab thickness
const FLOOR_LIFT := 0.02
const VIS := 400.0                ## (= building_kit VIS_DETAIL: ONE detail class — every distinct range is its own batch)
const VIS_FAR := 400.0
## (rbsky-1112) the DOOR's own moving meshes draw only this near (they were 220 m: 2 draws a door — 22 from the gallery
## skywalk); past it the door's SHUT pose draws from the kit's shared batches (city_kit.add_far: one draw per material for every
## door in the cell). A door further than this is a few pixels and reads shut either way.
const DOOR_NEAR := 80.0
const KINDS := {
	"glass": {"label": "GLASS CURTAIN", "door": "slide", "frame": Color(0.13, 0.14, 0.17), "frame_mat": "steel",
		"wall": Color(0.55, 0.8, 0.92, 0.3), "wall_mat": "bk_glass", "floor": Color(0.2, 0.21, 0.23), "floor_mat": "steel",
		"inlay": Color(0.32, 0.34, 0.37), "leaf": Color(0.6, 0.85, 0.95, 0.26), "leaf_mat": "bk_glass", "accent": Color(0.3, 0.95, 1.0)},
	"stone_arch": {"label": "STONE ARCH", "door": "swing", "frame": Color(0.74, 0.71, 0.65), "frame_mat": "concrete",
		"wall": Color(0.66, 0.63, 0.57), "wall_mat": "concrete", "floor": Color(0.58, 0.56, 0.52), "floor_mat": "concrete",
		"inlay": Color(0.42, 0.36, 0.3), "leaf": Color(0.3, 0.2, 0.12), "leaf_mat": "concrete", "accent": Color(1.0, 0.8, 0.5)},
	"neon_metal": {"label": "METAL + NEON", "door": "slide", "frame": Color(0.2, 0.21, 0.24), "frame_mat": "steel",
		"wall": Color(0.26, 0.27, 0.3), "wall_mat": "steel", "floor": Color(0.12, 0.12, 0.14), "floor_mat": "steel",
		"inlay": Color(0.18, 0.08, 0.16), "leaf": Color(0.4, 0.42, 0.46), "leaf_mat": "steel", "accent": Color(1.0, 0.3, 0.75)},
	"wood": {"label": "WOOD + WARM LIGHT", "door": "swing", "frame": Color(0.36, 0.22, 0.12), "frame_mat": "concrete",
		"wall": Color(0.5, 0.33, 0.19), "wall_mat": "concrete", "floor": Color(0.42, 0.28, 0.16), "floor_mat": "concrete",
		"inlay": Color(0.3, 0.19, 0.1), "leaf": Color(0.45, 0.28, 0.14), "leaf_mat": "concrete", "accent": Color(1.0, 0.72, 0.4)},
	"hologlass": {"label": "HOLO-GLASS", "door": "slide", "frame": Color(0.1, 0.11, 0.14), "frame_mat": "steel",
		"wall": Color(0.4, 0.9, 1.0, 0.22), "wall_mat": "bk_glass", "floor": Color(0.08, 0.09, 0.11), "floor_mat": "steel",
		"inlay": Color(0.1, 0.3, 0.36), "leaf": Color(0.45, 0.95, 1.0, 0.3), "leaf_mat": "bk_glass", "accent": Color(0.3, 0.95, 1.0), "holo": true},
	"deco": {"label": "ART DECO", "door": "revolve", "frame": Color(0.08, 0.08, 0.09), "frame_mat": "steel",
		"wall": Color(0.1, 0.1, 0.11), "wall_mat": "steel", "floor": Color(0.85, 0.83, 0.78), "floor_mat": "concrete",
		"inlay": Color(0.08, 0.08, 0.09), "leaf": Color(0.7, 0.86, 0.95, 0.3), "leaf_mat": "bk_glass", "accent": Color(1.0, 0.78, 0.35), "gold": Color(0.78, 0.6, 0.25)},
	"industrial": {"label": "INDUSTRIAL", "door": "slide", "frame": Color(0.3, 0.3, 0.3), "frame_mat": "steel",
		"wall": Color(0.45, 0.44, 0.42), "wall_mat": "concrete", "floor": Color(0.36, 0.36, 0.35), "floor_mat": "concrete",
		"inlay": Color(0.28, 0.28, 0.27), "leaf": Color(0.38, 0.4, 0.43), "leaf_mat": "steel", "accent": Color(1.0, 0.62, 0.1)},
	"minimal": {"label": "MINIMAL WHITE", "door": "slide", "frame": Color(0.92, 0.92, 0.9), "frame_mat": "concrete",
		"wall": Color(0.95, 0.95, 0.93), "wall_mat": "concrete", "floor": Color(0.88, 0.88, 0.86), "floor_mat": "concrete",
		"inlay": Color(0.8, 0.8, 0.78), "leaf": Color(0.85, 0.92, 0.95, 0.25), "leaf_mat": "bk_glass", "accent": Color(0.95, 0.97, 1.0)},
	"garden": {"label": "GARDEN", "door": "swing", "frame": Color(0.3, 0.27, 0.22), "frame_mat": "concrete",
		"wall": Color(0.2, 0.4, 0.18), "wall_mat": "concrete", "floor": Color(0.55, 0.52, 0.45), "floor_mat": "concrete",
		"inlay": Color(0.3, 0.42, 0.24), "leaf": Color(0.7, 0.9, 0.8, 0.28), "leaf_mat": "bk_glass", "accent": Color(1.0, 0.86, 0.6), "green": true},
	"luxury": {"label": "LUXURY", "door": "revolve", "frame": Color(0.06, 0.06, 0.07), "frame_mat": "steel",
		"wall": Color(0.07, 0.07, 0.08), "wall_mat": "steel", "floor": Color(0.12, 0.11, 0.11), "floor_mat": "steel",
		"inlay": Color(0.7, 0.55, 0.25), "leaf": Color(0.8, 0.9, 0.95, 0.3), "leaf_mat": "bk_glass", "accent": Color(1.0, 0.82, 0.5), "gold": Color(0.85, 0.66, 0.28)},
}

static func kinds() -> Array: return KINDS.keys()

static var _k                     ## the kit + frame build() is placing into (static: _b / _extras read them)
static var _x := Transform3D()

## one batched box of the module (module frame), no shadow; solid ⇒ + a box collider on the kit's body
static func _b(c: Vector3, s: Vector3, col: Color, material: String, solid: bool, vis := VIS, rot := Basis()) -> void:
	_k._add("box", material, _x * Transform3D(rot * Basis.from_scale(s), c), col, false, vis)
	if solid:
		var b := BoxShape3D.new(); b.size = s
		_k._shape(b, _x * Transform3D(rot, c))

## a kind by name, or by an int seed (seed → one of the 10, deterministic)
static func kind_of(k) -> String:
	if typeof(k) == TYPE_STRING and KINDS.has(k): return k
	if typeof(k) == TYPE_INT: return KINDS.keys()[posmod(int(k), KINDS.size())]
	return "glass"

## the box the HOST must leave open for a module at xf (kit space): {xf (centre), size} — the module's own walls close it
static func cut(xf: Transform3D) -> Dictionary:
	return {"xf": xf * Transform3D(Basis(), Vector3(0, FH * 0.5, -DEPTH * 0.5)), "size": Vector3(W, FH, DEPTH)}

## BUILD one module into city_kit `k` at xf (kit space; see the frame above). kind = a KINDS key or a seed; label = the sign's
## words ("" = the kind's). → info {kind, door_type, at, normal, floor_y, door (the Door node), door_at, cut, foyer (a point
## inside), shapes, pieces, sign}
static func build(k, xf: Transform3D, kind = "glass", label := "") -> Dictionary:
	var kn := kind_of(kind)
	var K: Dictionary = KINDS[kn]
	var p0: int = k.pieces; var s0: int = k.shapes
	var fr: Color = K.frame; var acc: Color = K.accent
	_k = k; _x = xf
	var hw := W * 0.5
	var zi := -DEPTH
	# ---- the SHELL: floor, ceiling, side walls, back wall (all solid)
	_b(Vector3(0, FLOOR_LIFT - 0.16, -DEPTH * 0.5 + 0.15), Vector3(W, 0.32, DEPTH + 0.3), K.floor, K.floor_mat, true, VIS_FAR)
	_b(Vector3(0, FH - T * 0.5, -DEPTH * 0.5), Vector3(W, T, DEPTH), fr, K.frame_mat, true)
	for sx in [-1.0, 1.0]:
		_b(Vector3(sx * (hw - T * 0.5), FH * 0.5, -DEPTH * 0.5), Vector3(T, FH, DEPTH), K.wall if K.wall_mat != "bk_glass" else fr, K.wall_mat if K.wall_mat != "bk_glass" else K.frame_mat, true)
	_b(Vector3(0, FH * 0.5, zi + T * 0.5), Vector3(W, FH, T), fr, K.frame_mat, true)
	# ---- the PORTAL on the facade plane: pilasters + a header (solid), a lit soffit over the vestibule, the threshold strip
	var ph := 0.55
	for sx in [-1.0, 1.0]: _b(Vector3(sx * (hw - 0.25), FH * 0.5, 0.1), Vector3(0.5, FH, 0.4), fr, K.frame_mat, true, VIS_FAR)
	_b(Vector3(0, FH - ph * 0.5, 0.1), Vector3(W, ph, 0.4), fr, K.frame_mat, true, VIS_FAR)
	_b(Vector3(0, FH - ph - 0.03, 0.05), Vector3(W - 1.0, 0.06, 0.12), acc, "neon", false, VIS_FAR)          # the header's lit lip
	_b(Vector3(0, FH - T - 0.03, -REC * 0.5), Vector3(W - 1.2, 0.04, REC - 0.4), acc, "neon", false)       # vestibule soffit
	_b(Vector3(0, FLOOR_LIFT + 0.01, -0.12), Vector3(W - 1.2, 0.02, 0.12), acc, "neon", false, VIS_FAR)    # the threshold
	_b(Vector3(0, FLOOR_LIFT + 0.01, -REC + 0.35), Vector3(DW + 0.6, 0.02, 0.08), acc, "neon", false)       # at the door line
	# ---- the DOOR WALL at z −REC: panels either side of the opening + a transom (solid), jamb trims
	var open_w: float = DRUM_R * 2.0 + 0.3 if K.door == "revolve" else DW
	var pw := (W - 2.0 * T - open_w) * 0.5
	var wall_col: Color = K.wall; var wall_mat: String = K.wall_mat
	for sx in [-1.0, 1.0]:
		_b(Vector3(sx * (open_w * 0.5 + pw * 0.5), (FH - T) * 0.5, -REC), Vector3(pw, FH - T, 0.16), wall_col, wall_mat, true)
		_b(Vector3(sx * (open_w * 0.5 + 0.06), DH * 0.5, -REC + 0.02), Vector3(0.12, DH, 0.24), fr, K.frame_mat, false)
	_b(Vector3(0, DH + (FH - T - DH) * 0.5, -REC), Vector3(open_w, FH - T - DH, 0.16), wall_col, wall_mat, true)
	_b(Vector3(0, DH + 0.06, -REC + 0.04), Vector3(open_w + 0.24, 0.12, 0.26), fr, K.frame_mat, false)
	# ---- the FOYER: a lobby-floor inlay, two ELEVATORS on the back wall (doors, lit frames, a ▼ lamp — "this way down")
	_b(Vector3(0, FLOOR_LIFT + 0.005, (zi - REC) * 0.5 + 0.2), Vector3(W - 2.4, 0.01, -zi - REC - 1.6), K.inlay, K.floor_mat, false)
	for ex in [-1.7, 1.7]:
		var ez := zi + T + 0.04
		for lx in [-0.42, 0.42]: _b(Vector3(ex + lx, 1.2, ez), Vector3(0.8, 2.4, 0.06), Color(0.55, 0.57, 0.6), "steel", false)
		_b(Vector3(ex, 2.47, ez), Vector3(1.9, 0.08, 0.1), acc, "neon", false)
		for jx in [-0.91, 0.91]: _b(Vector3(ex + jx, 1.24, ez), Vector3(0.08, 2.5, 0.1), acc, "neon", false)
		_b(Vector3(ex, 2.8, ez), Vector3(0.22, 0.12, 0.06), Color(1.0, 0.25, 0.15), "neon", false, VIS, Basis(Vector3.BACK, PI * 0.25))   # ▼ (a turned square)
		_b(Vector3(ex + 1.05, 1.15, ez), Vector3(0.12, 0.24, 0.05), Color(0.9, 0.95, 1.0), "neon", false)                               # call button
	_b(Vector3(0, FH - T - 0.03, (zi - REC) * 0.5), Vector3(W - 2.0, 0.04, 0.3), Color(1.0, 0.95, 0.85), "neon", false)                   # foyer light
	# ---- the KIND's own touches
	_extras(K, kn, open_w)
	# ---- the SIGN: a lit bar on the portal header + its words (Label3D on the one hologram backing)
	var sign_at: Vector3 = xf * Vector3(0, FH - ph * 0.5, 0.32)
	var lb := Label3D.new(); lb.name = "EntranceSign"; TextBoard.board(lb)
	lb.text = label if label != "" else str(K.label)
	lb.font_size = 40; lb.outline_size = 8; lb.pixel_size = 0.0075; lb.modulate = acc.lightened(0.2)
	lb.visibility_range_end = 90.0
	lb.transform = Transform3D(xf.basis, sign_at)
	k.root.add_child(lb)
	# ---- the DOOR (moving parts: its own node under the kit root, in the door line's frame)
	var dxf := xf * Transform3D(Basis(), Vector3(0, FLOOR_LIFT, -REC + 0.12))
	var door := Door.new()
	var leaf_items: Array = []; var frame_items: Array = []
	var lc: Color = K.leaf
	match K.door:
		"revolve":
			for a in 4:                                        # four wings + the hub; the drum's curved glass = two arcs of panels
				var bs := Basis(Vector3.UP, PI * 0.25 + a * PI * 0.5)
				leaf_items.append(Kit.bx(bs * Vector3(0, DH * 0.5, DRUM_R * 0.5 - 0.05), Vector3(0.05, DH - 0.1, DRUM_R - 0.15), lc, bs))
			leaf_items.append(Kit.bx(Vector3(0, DH * 0.5, 0), Vector3(0.16, DH, 0.16), fr))
			for side in [-1.0, 1.0]:
				for j in 5:
					var a: float = (0.0 if side > 0.0 else PI) + (float(j) - 2.0) * 0.26     # the drum's glass arcs on its ±x sides (open front + back)
					var bs := Basis(Vector3.UP, a)
					frame_items.append(Kit.bx(bs * Vector3(DRUM_R, DH * 0.5, 0), Vector3(0.06, DH, 0.42), Color(0.6, 0.8, 0.9), bs))
			frame_items.append(Kit.bx(Vector3(0, DH + 0.06, 0), Vector3(DRUM_R * 2.0 + 0.2, 0.12, DRUM_R * 2.0 + 0.2), fr))
			frame_items.append(Kit.bx(Vector3(0, 0.01, 0), Vector3(DRUM_R * 2.0, 0.02, DRUM_R * 2.0), fr))
		_:
			var lw := DW * 0.5
			leaf_items.append(Kit.bx(Vector3(0, DH * 0.5, 0), Vector3(lw - 0.04, DH - 0.04, 0.06), lc))
			leaf_items.append(Kit.bx(Vector3(0, DH - 0.06, 0), Vector3(lw - 0.04, 0.08, 0.09), fr))               # top rail
			leaf_items.append(Kit.bx(Vector3(0, 0.06, 0), Vector3(lw - 0.04, 0.1, 0.09), fr))                    # kick plate
			leaf_items.append(Kit.bx(Vector3(0, 1.05, 0.06), Vector3(0.05, 0.7, 0.05), K.get("gold", acc)))       # pull handle
	door.setup(K.door, open_w if K.door == "revolve" else DW, DH, K.leaf_mat, leaf_items, frame_items, DOOR_NEAR)
	door.transform = dxf
	# the far stand-in: the leaves where entrance_door.gd puts them SHUT (slide + swing: the leaf's centre at ±DW/4; the revolve's
	# wings at spin 0 and its drum frame as built), batched with every other door's
	if K.door == "revolve":
		for it in leaf_items: k.add_far("box", K.leaf_mat, dxf * (it[0] as Transform3D), it[1], DOOR_NEAR)
		for it in frame_items: k.add_far("box", "steel", dxf * (it[0] as Transform3D), it[1], DOOR_NEAR)
	else:
		for side in [-1.0, 1.0]:
			var sh := Transform3D(Basis(), Vector3(side * DW * 0.25, 0, 0))
			for it in leaf_items: k.add_far("box", K.leaf_mat, dxf * sh * (it[0] as Transform3D), it[1], DOOR_NEAR)
	if K.door == "revolve":                                    # the drum's solid sides: the wall panels already close x beyond it;
		pass                                                   # the drum itself is open both ways (the block shuts it while still)
	k.root.add_child(door)
	return {"kind": kn, "door_type": K.door, "at": xf.origin, "normal": (xf.basis * Vector3.BACK).normalized(),
		"floor_y": xf.origin.y + FLOOR_LIFT, "door": door, "door_at": dxf.origin, "cut": cut(xf), "xf": xf,
		"foyer": xf * Vector3(0, FLOOR_LIFT, (zi - REC) * 0.5), "shapes": k.shapes - s0, "pieces": k.pieces - p0, "sign": lb}

## each kind's own detail (all batched boxes / cylinders, no shadows)
static func _extras(K: Dictionary, kn: String, open_w: float) -> void:
	var hw := W * 0.5
	var acc: Color = K.accent
	match kn:
		"glass":                                               # vertical glass fins across the portal, a cyan reveal
			for i in 6: _b(Vector3(-hw + 0.9 + i * (W - 1.8) / 5.0, FH * 0.5 - 0.3, 0.2), Vector3(0.05, FH - 1.0, 0.36), Color(0.6, 0.85, 0.95, 0.35), "bk_glass", false)
		"stone_arch":                                          # a stepped round arch over the opening (voussoirs) + a keystone lamp
			for i in 7:
				var a := PI * float(i) / 6.0
				var r := 2.2
				_b(Vector3(cos(a) * r, 1.4 + sin(a) * r * 0.62, 0.32), Vector3(0.62, 0.42, 0.3), Color(0.8, 0.77, 0.7), "concrete", false, VIS_FAR, Basis(Vector3.BACK, a - PI * 0.5))
			_b(Vector3(0, 2.86, 0.48), Vector3(0.3, 0.3, 0.06), acc, "neon", false)
			for sx in [-1.0, 1.0]: _b(Vector3(sx * (hw - 1.0), 2.2, 0.35), Vector3(0.18, 0.4, 0.18), acc, "neon", false)    # sconces
		"neon_metal":                                          # a pink neon outline round the portal + diagonal ribs
			for sx in [-1.0, 1.0]: _b(Vector3(sx * (hw - 0.52), (FH - 0.6) * 0.5, 0.32), Vector3(0.06, FH - 0.6, 0.06), acc, "neon", false, VIS_FAR)
			_b(Vector3(0, FH - 0.6, 0.32), Vector3(W - 1.04, 0.06, 0.06), acc, "neon", false, VIS_FAR)
			for i in 4: _b(Vector3(-hw + 1.3 + i * 0.5, 2.0, 0.25), Vector3(0.12, 3.0, 0.12), Color(0.3, 0.31, 0.34), "steel", false, VIS, Basis(Vector3.BACK, 0.4))
		"wood":                                                # vertical slats on both cheeks + warm wall washers
			for sx in [-1.0, 1.0]:
				for i in 4: _b(Vector3(sx * (hw - 0.75 - i * 0.22), 1.75, 0.18), Vector3(0.1, 3.3, 0.12), Color(0.55, 0.36, 0.2), "concrete", false)
				_b(Vector3(sx * (hw - T - 0.04), FH - T - 0.2, -REC - 2.0), Vector3(0.05, 0.08, 2.4), acc, "neon", false)
		"hologlass":                                           # AURELION holo-glass: holo panels on the transom + cheeks, cyan edge lines
			var hc := HoloBoard.color(acc, HoloBoard.slot("SKY LOBBY", "ELEVATORS ▼ STREET"))
			# (flicker3-1113, DK-116) its top face lay ON the vestibule soffit's lit underside (FH − T − 0.05): z-fight (zfight Z1) —
			# now 6 mm under it
			_b(Vector3(0, DH + (FH - T - DH) * 0.5 - 0.003, -REC + 0.25), Vector3(open_w - 0.1, FH - T - DH - 0.1 - 0.006, 0.2), hc, "holobox", false)
			for sx in [-1.0, 1.0]:
				_b(Vector3(sx * (hw - 1.1), 1.6, 0.45), Vector3(1.0, 2.6, 0.2), HoloBoard.color(acc, HoloBoard.slot("AURELION", "SKY ENTRANCE")), "holobox", false)
				_b(Vector3(sx * (hw - 0.52), FH * 0.5, 0.31), Vector3(0.04, FH, 0.04), acc, "neon", false, VIS_FAR)
		"deco":                                                # a stepped (ziggurat) gold crown on the header + gold pinstripes + sunburst
			for i in 3: _b(Vector3(0, FH + 0.15 + i * 0.3, 0.12), Vector3(W * (0.8 - i * 0.22), 0.3, 0.36), K.gold, "steel", false, VIS_FAR)
			for sx in [-1.0, 1.0]:
				for j in 3: _b(Vector3(sx * (hw - 0.62 - j * 0.16), FH * 0.5, 0.31), Vector3(0.04, FH - 0.6, 0.03), K.gold, "steel", false)
			for i in 7:
				var a := PI * (0.15 + 0.7 * float(i) / 6.0)
				_b(Vector3(cos(a) * 0.9, DH + 0.15 + sin(a) * 0.45, -REC + 0.12), Vector3(0.04, 0.6, 0.02), acc, "neon", false, VIS, Basis(Vector3.BACK, a - PI * 0.5))
		"industrial":                                          # hazard chevrons on the threshold, an amber beacon, exposed I-beam header
			for i in 10:
				_b(Vector3(-hw + 0.9 + i * 0.64, FLOOR_LIFT + 0.012, -0.5), Vector3(0.3, 0.012, 0.5), Color(0.95, 0.75, 0.05) if i % 2 == 0 else Color(0.06, 0.06, 0.06), "concrete", false)
			_b(Vector3(0, FH - 0.2, 0.34), Vector3(W, 0.12, 0.2), Color(0.35, 0.33, 0.3), "steel", false, VIS_FAR)
			for sx in [-1.0, 1.0]:
				_b(Vector3(sx * (hw - 0.25), FH - 0.75, 0.4), Vector3(0.22, 0.22, 0.22), acc, "neon", false, VIS_FAR)          # beacons
		"minimal":                                             # a single white light line round the opening, nothing else
			_b(Vector3(0, DH + 0.2, -REC + 0.1), Vector3(open_w + 0.6, 0.03, 0.03), acc, "neon", false)
		"garden":                                              # green walls on the vestibule cheeks + planters with shrubs by the door
			for sx in [-1.0, 1.0]:
				_b(Vector3(sx * (hw - T - 0.06), 2.0, -REC * 0.5), Vector3(0.1, 3.4, REC - 0.2), Color(0.18, 0.42, 0.16), "concrete", false)
				_b(Vector3(sx * (hw - 1.0), 0.3, -REC + 0.6), Vector3(0.9, 0.6, 0.7), Color(0.3, 0.27, 0.22), "concrete", true)
				_b(Vector3(sx * (hw - 1.0), 0.85, -REC + 0.6), Vector3(0.8, 0.6, 0.6), Color(0.22, 0.5, 0.2), "concrete", false)
				_b(Vector3(sx * (hw - T - 0.06), 1.8, -REC - 2.6), Vector3(0.1, 3.0, 3.2), Color(0.2, 0.45, 0.17), "concrete", false)
		"luxury":                                              # gold frames on black glass, gold pinstripe floor border, a canopy lip
			for sx in [-1.0, 1.0]: _b(Vector3(sx * (hw - 0.52), FH * 0.5, 0.31), Vector3(0.06, FH, 0.06), K.gold, "steel", false, VIS_FAR)
			_b(Vector3(0, FH + 0.08, 0.5), Vector3(W + 0.4, 0.16, 1.2), K.gold, "steel", true, VIS_FAR)     # (solid: a 10 m² flat top)
			_b(Vector3(0, FH - 0.02, 0.5), Vector3(W - 0.2, 0.04, 1.0), acc, "neon", false, VIS_FAR)
			for sx in [-1.0, 1.0]: _b(Vector3(sx * (hw - 1.3), FLOOR_LIFT + 0.006, (-DEPTH - REC) * 0.5 + 0.2), Vector3(0.06, 0.012, DEPTH - REC - 1.6), K.gold, "steel", false)
