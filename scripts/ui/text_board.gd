class_name TextBoard
extends RefCounted
## NO BARE FLOATING WORDS (textui-1109, DK-54 — Zeke 11-08 21:23/21:25: "the label text just FLOATS off the case" · "the
## EXPRESS · SKY DECK label is just WORDS FLOATING ⇒ GENERALISE: no bare floating text anywhere in the world — every label
## sits on a hologram board/kiosk or a physical sign").
##
## Every world Label3D goes through ONE of three calls right where it is made:
##   TextBoard.board(label)            → a HOLOGRAM BACKING behind the words: a dark tinted light-panel with a glowing edge frame
##                                       + fine scan lines (the holo_board look: unshaded, object-space lines so both eyes see
##                                       the same, no fog, no shadows), sized to the text + a margin, a child of the label so it
##                                       moves/billboards/hides with it. Text that CHANGES (displays, scores) re-fits on refit().
##   TextBoard.mounted(label, surface) → the words are printed ON a real thing (a laptop screen, a button cap, the chess board's
##                                       rim, a kiosk face): `surface` is that thing; the audit checks the words really sit on it.
##   TextBoard.exempt(label, kind)     → not world text at all; `kind` must be one of EXEMPT (each justified below).
## audit(root) walks a built tree and returns every Label3D that is none of these (or whose board/surface doesn't cover it).

## the only reasons a Label3D may float without a board — each one is NOT a sign in the world:
const EXEMPT := {
	"hud": "attached to the player's own camera/hand (a HUD/hint, not in the world — DK-53's HintText rules apply)",
	"nameplate": "a player's name / speech bubble over their head: follows a moving person, billboarded, standard MP practice",
	"debug": "developer overlay (F9 / physics debug), off for players",
	"loading": "the loading screen before the world exists (nothing to mount it on)",
	"measure": "a throwaway label built only to MEASURE text (text_size / pads) and freed at once — never in the world (rg7a-1116)",
}
const MARGIN := 0.2           ## the clear gap between the words and the glowing FRAME, as a fraction of the line height (each side)
## (kiosktext-1114) the glowing edge FRAME is drawn INSIDE the board: FRAME of the board's width on the left/right, half that of its
## height top/bottom (the shader's smoothstep(0, FRAME, min(e.x, e.y * 2))). The words must sit inside the frame, not under it —
## the earth temple kiosks' first letters and line ends ran under a ~3.7 cm glow with only a 5 mm margin and read as "off the
## board". refit() pads past the frame; check() fails any label whose drawn words leave the INNER (clear) rect. Guard: textui TU-FIT
## + the whole built world (--nettest=textfit).
const FRAME := 0.035
const DEPTH := 0.006          ## the backing sits this far BEHIND the words (m, in the label's own space ÷ its scale)

static var _mat: ShaderMaterial
static var _mat_top: ShaderMaterial

## `tint` = the board's light colour (default: from the words' own colour); `on_top` = drawn through walls (only for a HUD
## hint whose words are no_depth_test too). Call it right after Label3D.new() — the backing syncs to the label's final text,
## billboard and draw range when it enters the tree, and re-fits itself when the text changes.
static func board(l: Label3D, tint := Color(0, 0, 0, 0), on_top := false) -> Label3D:
	var b := Node3D.new(); b.name = "HoloBacking"
	b.set_script(BACKING)
	b.set("on_top", on_top)
	if tint.a > 0.0: b.set("tint", tint); b.set("tint_auto", false)
	l.add_child(b)
	l.set_meta("text_board", b)
	l.render_priority = maxi(l.render_priority, 2)        # the words always draw over their own backing
	l.outline_render_priority = maxi(l.outline_render_priority, 1)
	b.call("sync_now")
	return l

const BACKING := preload("res://scripts/ui/text_backing.gd")

## the board's light colour from the words' colour: the same hue, fully saturated-ish and bright (white words → cyan)
static func tint_for(c: Color) -> Color:
	if c.s < 0.15: return Color(0.3, 0.9, 1.0)
	return Color.from_hsv(c.h, clampf(c.s * 1.4, 0.5, 0.9), 1.0)

## re-size the backing to the label's current text (call after changing the text of a board()ed label; cheap)
static func refit(l: Label3D) -> void:
	var b: Node3D = l.get_meta("text_board", null)
	if b == null or not is_instance_valid(b): return
	var sz := text_size(l)
	var pad := pads(l, sz)
	var off := _anchor_offset(l, sz)
	b.set("size", Vector2(maxf(sz.x, 0.01) + pad.x * 2.0, maxf(sz.y, 0.01) + pad.y * 2.0))
	b.set("offset", Vector3(off.x, off.y, -DEPTH))     # in the quad, so a billboard pivots like the label
	b.call("shape_changed")

## the text block's size in the label's local metres (width, height), from the font's real metrics — works headless
static func text_size(l: Label3D) -> Vector2:
	var f: Font = l.font if l.font else ThemeDB.fallback_font
	var w := l.width if l.autowrap_mode != TextServer.AUTOWRAP_OFF and l.width > 0.0 else -1.0
	var txt := drawn_text(l.text)
	var s: Vector2
	if w > 0.0: s = f.get_multiline_string_size(txt, l.horizontal_alignment, w, l.font_size)
	else: s = f.get_multiline_string_size(txt, l.horizontal_alignment, -1, l.font_size)
	if w > 0.0: s.x = minf(s.x, w)
	return s * l.pixel_size

## (kiosktext-1114) the lines Label3D really draws: it draws NO blank lines (measured, get_aabb(): "A\n\nB" is 2 lines tall, wrap
## or not) — counting them made every paragraph-spaced board taller than its words and sat the words high on it
static func drawn_text(t: String) -> String:
	var keep := PackedStringArray()
	for ln in t.split("\n"): if ln.strip_edges() != "": keep.append(ln)
	return "\n".join(keep)

## the board's padding (each side, label-local metres) so the words clear the glowing frame by MARGIN of a line (+ the outline)
static func pads(l: Label3D, sz: Vector2) -> Vector2:
	var g := l.font_size * l.pixel_size * MARGIN + l.outline_size * l.pixel_size * 0.5
	return Vector2((FRAME * sz.x + g) / (1.0 - 2.0 * FRAME), (FRAME * 0.5 * sz.y + g) / (1.0 - FRAME))

## the box (label-local, z = 0) of the words Label3D really DRAWS: its own get_aabb() — except a BILLBOARDED label, whose AABB
## Godot pads to a cube so it can turn (measured: "8" → ±0.5 m square, the city rings failed on it), so that one is the font
## maths (text_size + the anchor, which TU-ALIGN/TU-FIT prove equal get_aabb() for every alignment) — empty until it has text
static func words_box(l: Label3D) -> AABB:
	if l.billboard == BaseMaterial3D.BILLBOARD_DISABLED: return l.get_aabb()
	if not l.is_inside_tree() or l.get_aabb().size.x <= 0.0: return AABB()
	var sz := text_size(l); var c := _anchor_offset(l, sz)
	return AABB(Vector3(c.x - sz.x * 0.5, c.y - sz.y * 0.5, 0.0), Vector3(sz.x, sz.y, 0.0))

## the board's INNER rect (inside the frame) in the label's local plane: [lo, hi]
static func inner_rect(b: Node3D) -> Array:
	var bs: Vector2 = b.get("size"); var bo: Vector3 = b.get("offset")
	var half := Vector2(bs.x * (1.0 - 2.0 * FRAME), bs.y * (1.0 - FRAME)) * 0.5
	return [Vector2(bo.x, bo.y) - half, Vector2(bo.x, bo.y) + half]

## where the text block's CENTRE is relative to the label origin (Label3D anchors by its alignment settings)
static func _anchor_offset(l: Label3D, sz: Vector2) -> Vector2:
	var x := 0.0; var y := 0.0
	# (earthE6-1114) Label3D puts a LEFT block's left edge AT the origin and a RIGHT block's right edge at it — wrap width or not
	# (measured: get_aabb() x ∈ [0, w] / [−w, 0]); this used to centre the wrap box, so a left-aligned wrapped board sat half a
	# board left of its words (the earth temple's kiosks: text spilled off the right edge). Guard: textui_unit TU-ALIGN.
	match l.horizontal_alignment:
		HORIZONTAL_ALIGNMENT_LEFT: x = sz.x * 0.5
		HORIZONTAL_ALIGNMENT_RIGHT: x = -sz.x * 0.5
	match l.vertical_alignment:
		VERTICAL_ALIGNMENT_TOP: y = -sz.y * 0.5
		VERTICAL_ALIGNMENT_BOTTOM: y = sz.y * 0.5
	return Vector2(x + l.offset.x * l.pixel_size, y + l.offset.y * l.pixel_size)

static func mounted(l: Label3D, surface: Node3D) -> Label3D:
	l.set_meta("text_surface", surface)
	return l

static func exempt(l: Label3D, kind: String) -> Label3D:
	assert(EXEMPT.has(kind), "TextBoard.exempt: unknown kind " + kind)
	l.set_meta("text_exempt", kind)
	return l

# ---------------------------------------------------------------- (DK-135) THE WORDS FIT THEIR SURFACE
## Zeke 11-13 13:10 (Aurelion lobby, the glass-case kiosk): the words "come off of the screen" — and check() PASSED: for a
## mounted() label it only asked whether the label's ORIGIN sat inside the surface's box (5 cm slack), never whether the
## WORDS' block did. A 1.6 m title centred on a 1.0 m hologram panel passed. Now:
##   screen(label, mesh, rect)  → the exact face the words are printed on (+ the usable rect in that mesh's local x/y; default:
##                                the mesh's own box face) — the kiosk panel, a button cap, a sign plate
##   overflow(label)            → "" or how far the words' block (font metrics: the same fallback font on every client and
##                                headless — the project sets no custom font) sticks out past its screen / surface
##   fit(label)                 → shrinks the words (pixel_size; an autowrap label keeps its width in METRES so it re-wraps)
##                                until they fit, down to FIT_MIN of their designed size — call it after every text change
## check() now fails a mounted label whose words overflow, so audit() / the textfit nettest catch it world-wide.
const FIT_MIN := 0.45
const FIT_TOL := 0.004        ## m of overflow allowed (a glyph's side bearing)

static func screen(l: Label3D, mesh: Node3D, rect := Rect2()) -> Label3D:
	l.set_meta("text_screen", mesh)
	if rect.has_area(): l.set_meta("text_rect", rect)
	return l

## the words' block on the label's own plane (metres, label-local x/y)
static func text_rect_local(l: Label3D) -> Rect2:
	var sz := text_size(l); var off := _anchor_offset(l, sz)
	return Rect2(off - sz * 0.5, sz)

static func _xf_up(n: Node3D) -> Transform3D:
	var xf := n.transform; var p := n.get_parent()
	while p is Node3D:
		xf = (p as Node3D).transform * xf; p = p.get_parent()
	return xf

## where the words' block corners land in the frame of `s` (works in or out of the tree: walks the Node3D chain)
static func _corners_in(l: Label3D, s: Node3D) -> Array:
	var rel := _xf_up(s).affine_inverse() * _xf_up(l)
	var r := text_rect_local(l)
	var out := []
	for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]: out.append(rel * Vector3(c.x, c.y, 0.0))
	return out

## the visual box of everything under `s`, in s's own frame (labels + lights left out)
static func _local_aabb(s: Node3D) -> AABB:
	var out := AABB(); var first := true
	var inv := _xf_up(s).affine_inverse()
	var stack: Array = [s]
	while not stack.is_empty():
		var c = stack.pop_back()
		if c is VisualInstance3D and not (c is Label3D) and not (c is Light3D) and (c as Node3D).visible:
			var a: AABB = (inv * _xf_up(c)) * (c as VisualInstance3D).get_aabb()
			if a.size != Vector3.ZERO:
				out = a if first else out.merge(a); first = false
		for k in c.get_children(): stack.append(k)
	return out

## "" = the words sit inside their screen / surface; else by how much they overflow (and which side)
static func overflow(l: Label3D) -> String:
	if l.text.strip_edges() == "" or l.billboard != BaseMaterial3D.BILLBOARD_DISABLED: return ""
	var scr = l.get_meta("text_screen", null)
	if scr is Node3D and is_instance_valid(scr):
		var sr: Rect2
		if l.has_meta("text_rect"): sr = l.get_meta("text_rect")
		else:
			var a := _local_aabb(scr as Node3D)
			if a.size == Vector3.ZERO: return ""
			sr = Rect2(a.position.x, a.position.y, a.size.x, a.size.y)
		var worst := 0.0
		for p in _corners_in(l, scr as Node3D):
			worst = maxf(worst, maxf(maxf(sr.position.x - p.x, p.x - sr.end.x), maxf(sr.position.y - p.y, p.y - sr.end.y)))
		return "" if worst <= FIT_TOL else "words overflow their screen '%s' by %.3f m (block %s on a %s face)" % [(scr as Node3D).name, worst, text_size(l), sr.size]
	var s = l.get_meta("text_surface", null)
	if not (s is Node3D) or not is_instance_valid(s): return ""
	var box := _local_aabb(s as Node3D)
	if box.size == Vector3.ZERO: return ""
	var g := box.grow(0.02); var worst2 := 0.0
	for p in _corners_in(l, s as Node3D):
		if not g.has_point(p):
			var d := Vector3(maxf(g.position.x - p.x, p.x - g.end.x), maxf(g.position.y - p.y, p.y - g.end.y), maxf(g.position.z - p.z, p.z - g.end.z))
			worst2 = maxf(worst2, maxf(d.x, maxf(d.y, d.z)))
	return "" if worst2 <= FIT_TOL else "words overflow their surface '%s' by %.3f m (block %s)" % [(s as Node3D).name, worst2, text_size(l)]

## shrink the words until they fit their screen/surface (≥ FIT_MIN of the designed size); true = they fit
static func fit(l: Label3D) -> bool:
	if not l.has_meta("fit_px0"): l.set_meta("fit_px0", l.pixel_size); l.set_meta("fit_w0", l.width * l.pixel_size)
	var px0: float = l.get_meta("fit_px0"); var wm: float = l.get_meta("fit_w0")
	var k := 1.0
	while true:
		l.pixel_size = px0 * k
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF and wm > 0.0: l.width = wm / l.pixel_size
		if overflow(l) == "": return true
		if k <= FIT_MIN: return false
		k = maxf(FIT_MIN, k * 0.94)
	return false

## "" = fine; else why this label is bare floating text
static func check(l: Label3D) -> String:
	if l.has_meta("text_exempt"):
		return "" if EXEMPT.has(str(l.get_meta("text_exempt"))) else "unknown exempt kind '%s'" % l.get_meta("text_exempt")
	if l.has_meta("text_board"):
		var b = l.get_meta("text_board")
		if not (b is Node3D) or not is_instance_valid(b) or b.get_parent() != l or b.get_script() != BACKING: return "board missing"
		if l.text.strip_edges() == "": return ""
		var bs: Vector2 = b.get("size")
		var sz := text_size(l)
		if bs.x + 1e-4 < sz.x or bs.y + 1e-4 < sz.y:
			return "board %s smaller than its text %s (refit() after a text change?)" % [bs, sz]
		if l.is_inside_tree() and l.is_visible_in_tree() and not drawn(l): return "board not drawn"
		# (earthE6-1114) WHERE the board is, not just how big: it must cover the words Label3D really draws (its own AABB — any
		# alignment/offset the anchor maths gets wrong shows up here; a left-aligned board once sat half a board off its words)
		# (kiosktext-1114) …and INSIDE its frame: the glyphs (+ their outline) must stay in the board's clear inner rect — text under
		# the glowing edge reads as running off the board. 1 mm slack (was 2 cm on the whole board, which passed the kiosks)
		var la := words_box(l)
		if l.is_inside_tree() and la.size.x > 0.0:
			var ol := l.outline_size * l.pixel_size * 0.5
			var r := inner_rect(b); var lo: Vector2 = r[0]; var hi: Vector2 = r[1]
			var tol := 0.001
			if la.position.x - ol < lo.x - tol or la.end.x + ol > hi.x + tol or la.position.y - ol < lo.y - tol or la.end.y + ol > hi.y + tol:
				return "words overflow their board's frame: x %.3f..%.3f y %.3f..%.3f vs the clear inside x %.3f..%.3f y %.3f..%.3f (under/over the frame)" % [la.position.x - ol, la.end.x + ol, la.position.y - ol, la.end.y + ol, lo.x, hi.x, lo.y, hi.y]
		return ""
	if l.has_meta("text_surface"):
		var s = l.get_meta("text_surface")
		if not (s is Node3D) or not is_instance_valid(s): return "surface missing"
		if not l.is_inside_tree() or not (s as Node3D).is_inside_tree(): return ""       # geometry check needs a tree
		var box := _world_aabb(s as Node3D)
		if box.size == Vector3.ZERO: return "surface '%s' has no geometry" % (s as Node3D).name
		if not box.grow(0.05).has_point(l.global_position):
			return "words %s not on their surface '%s' %s" % [l.global_position, (s as Node3D).name, box]
		return overflow(l)                               # (DK-135) the WORDS on it, not just the label's origin
	return "bare floating text"

## is the label's backing actually drawn right now (an instance in a TextBatch MultiMesh at the label, or its own quad)?
static func drawn(l: Label3D) -> bool:
	var b: Node3D = l.get_meta("text_board", null)
	if b == null or not is_instance_valid(b): return false
	if b.get("on_top"):
		var q: MeshInstance3D = b.get("quad")
		return q != null and q.visible
	var d := TextBatch.instance_of(b)
	return not d.is_empty() and int(d["count"]) == int(d["visible_count"]) \
		and (d["xf"] as Transform3D).origin.distance_to(l.global_position) < 1e-3

## the merged world AABB of every visual under (and including) `n`
static func _world_aabb(n: Node3D) -> AABB:
	var out := AABB(); var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var c = stack.pop_back()
		if c is VisualInstance3D and not (c is Label3D) and not (c is Light3D):
			var a: AABB = (c as VisualInstance3D).global_transform * (c as VisualInstance3D).get_aabb()
			if a.size != Vector3.ZERO:
				out = a if first else out.merge(a); first = false
		for k in c.get_children(): stack.append(k)
	return out

## every Label3D under root that is bare floating text → [{path, text, why}]
static func audit(root: Node) -> Array:
	var bad := []
	var stack: Array = [root]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is Label3D:
			var why := check(n)
			if why != "": bad.append({"path": str(n.get_path()) if n.is_inside_tree() else n.name, "text": (n as Label3D).text.left(40), "why": why})
		for c in n.get_children(): stack.append(c)
	return bad

## ONE material per (tint, billboard mode, on-top) — shared by every backing that looks the same (fewer pipeline/state changes)
static var _shared := {}
static func material_for(tint: Color, billboard: int, on_top: bool) -> ShaderMaterial:
	var key := "%s|%d|%d" % [tint.to_html(false), billboard, int(on_top)]
	if not _shared.has(key):
		var m := material(on_top).duplicate() as ShaderMaterial
		m.set_shader_parameter("tint", tint); m.set_shader_parameter("billboard", billboard)
		_shared[key] = m
	return _shared[key]

static func material(on_top := false) -> ShaderMaterial:
	if on_top:
		if _mat_top == null:
			var sh2 := Shader.new(); sh2.code = SHADER.replace("fog_disabled;", "fog_disabled, depth_test_disabled;").replace("depth_draw_always", "depth_draw_never")   # (the HUD hint: as before)
			_mat_top = ShaderMaterial.new(); _mat_top.shader = sh2; _mat_top.render_priority = 1
		return _mat_top
	if _mat == null:
		var sh := Shader.new(); sh.code = SHADER
		_mat = ShaderMaterial.new(); _mat.shader = sh
		_mat.render_priority = 1
	return _mat

## object-space (UV) only: no SCREEN_UV / FRAGCOORD / world position (per-eye differences in VR — holo2 H1)
const _FRAG := """
void fragment() {
	vec2 uv = UV;
	vec2 e = min(uv, 1.0 - uv);
	float edge = 1.0 - smoothstep(0.0, 0.035, min(e.x, e.y * 2.0));
	float scan = 0.5 + 0.5 * sin(uv.y * 160.0);
	float sweep = smoothstep(0.08, 0.0, abs(fract(TIME * 0.18) - uv.y));
	// a DEEP panel (the words need ≥ 4.5:1 over a white noon floor — holofix-1107's lesson: solid panel, contrasting words)
	vec3 panel = vec3(0.012, 0.014, 0.02) + v_tint * 0.05;
	vec3 c = panel + v_tint * (0.015 * scan + 0.06 * sweep) + v_tint * edge * 1.2;
	ALBEDO = c;
	ALPHA = clamp(0.93 + edge * 0.07, 0.0, 1.0);
}
"""
## billboard about the instance's own origin, keeping its scale (mode 1 = full, 2 = fixed-Y) — like the Label3D does
const _BB := """
mat4 billboard_it(int mode, mat4 model, mat4 cam_inv, mat4 view) {
	vec3 sc = vec3(length(model[0].xyz), length(model[1].xyz), length(model[2].xyz));
	mat4 bb;
	if (mode == 1) bb = mat4(cam_inv[0], cam_inv[1], cam_inv[2], model[3]);
	else bb = mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), cam_inv[2].xyz)), 0.0), vec4(0.0, 1.0, 0.0, 0.0),
			vec4(normalize(cross(cam_inv[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), model[3]);
	bb = bb * mat4(vec4(sc.x, 0.0, 0.0, 0.0), vec4(0.0, sc.y, 0.0, 0.0), vec4(0.0, 0.0, sc.z, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	return view * bb;
}
"""
## (textui2-1109) the panels WRITE depth (they're ≈ 93 % opaque): many share one MultiMesh draw in buffer order, so without it a
## far panel drawn later painted over a near one, and far words showed through a near panel (the HUD hint keeps depth_draw_never)
## the single quad (the on_top HUD hint): tint + billboard are uniforms, the quad mesh carries size/offset
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(0.3, 0.9, 1.0, 1.0);
uniform int billboard = 0;                        // the label's BaseMaterial3D.BillboardMode: 0 off, 1 on, 2 fixed-Y
varying vec3 v_tint;
""" + _BB + """
void vertex() {
	v_tint = tint.rgb;
	if (billboard != 0) {
		MODELVIEW_MATRIX = billboard_it(billboard, MODEL_MATRIX, MAIN_CAM_INV_VIEW_MATRIX, VIEW_MATRIX);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}
""" + _FRAG
## the BATCHED backings (TextBatch): one unit quad per instance; per-label data in the instance (see text_batch.gd)
const BATCH_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
varying vec3 v_tint;
""" + _BB + """
void vertex() {
	v_tint = COLOR.rgb;
	vec4 cd = INSTANCE_CUSTOM;
	int mode = int(floor((cd.x + 0.5) / 1000.0));
	float sx = cd.x - float(mode) * 1000.0;
	VERTEX = vec3(VERTEX.x * sx + cd.z, VERTEX.y * cd.y + cd.w, -0.006);
	float rg = COLOR.a;                              // the label's draw range (0 = none), measured from the head (both eyes alike)
	if (rg > 0.0 && distance(MODEL_MATRIX[3].xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz) > rg) VERTEX = vec3(0.0);
	if (mode != 0) {
		MODELVIEW_MATRIX = billboard_it(mode, MODEL_MATRIX, MAIN_CAM_INV_VIEW_MATRIX, VIEW_MATRIX);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}
""" + _FRAG
