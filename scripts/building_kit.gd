extends RefCounted
## THE MODULAR BUILDING KIT ("puzzle pieces" — Zeke 11-07 18:5x, docket CITY MASTER PLAN): ONE building style made well —
## Aurelion's family (dark curtain walls with interior-mapped lit rooms, bronze/steel trim, lit sky-bands, glass lobbies) —
## cut into STACKABLE SECTIONS, so the city is assembled from parts instead of each tower being built from scratch.
##
##   SHAFT      a 1-storey and a 10-storey section of ONE prism mesh per footprint (the instance scales it in Y), so any floor
##              count stacks seamlessly: floors → 10s + 1s (23 = 2×10 + 3×1), the 1s on top. Every 10-storey section ends in
##              a lit SKY BAND (a mechanical floor — Burj/Shanghai style) so the stacking reads from the street.
##              FOOTPRINTS square · rect · chamfer (octagon) · round (rounded rectangle); FACADES curtain (glass + mullions) ·
##              banded (stone spandrels + ribbon glass) · ledge (curtain + pilasters + a projecting ledge every 5 floors)
##   BASE       lobby (tall glass lobby) · valet (PORTE-COCHÈRE: a drive-in loop under a canopy on PILLARS) · arcade (a
##              colonnade of lit shops) — interchangeable; every base OWNS its lot, incl. the street frontage's WIDE
##              FINLAND-STYLE SIDEWALK (11-07 rule: as wide as the road — a two-way hoverboard lane with a dashed divider + a
##              walking zone), so every placement gets it automatically
##   DOOR       (kitdrip-1109, Zeke 11-09 "download doors from Sketchfab") the LOBBY base's entrance = the kit's standard sci-fi
##              door (props/kit/scifi_door, CC-BY — props/kit/ASSETS.md): ONE model batched through city_kit (material "model":
##              its own textures, one draw per cell for every door), a simple box collider, CLOSED + static (cosmetic — the
##              lobby is a solid glass block, there's no interior to walk into yet). The valet base inherits it (it builds the
##              lobby first). info.doors = [{at, w, h, d, normal}] (tower frame applied)
##   PARTS      (kitdrip2-1109) sci-fi model pieces any builder can place with part(id, bottom-centre, yaw): PARTS = {id: glb +
##              box}, each batched like the door (material "model", one draw per cell per part) + ONE box collider. Example
##              placements — hypotheses for Zeke's eye, chosen inside the K4 draw budget (each model is +1 draw on its tower;
##              valet × holo-pad had none to spare): a lit PILLAR either side of the LOBBY base's door (the door stood alone in
##              the glass — the pillars frame the entrance from the street; the valet's own canopy pillars already do), a pair
##              of WALL PANELS as the roof GARDEN's back wall (behind the planters: a sci-fi terrace, seen from the sky lanes),
##              the arched WINDOW band on the TERRACE penthouse's front, upper storey (its lounge looks out over the deck).
##              info.parts = [{id, at, yaw, normal}] (tower frame applied)
##   ROOF       crown (stepped lit crown + spire + beacon) · holopad (flying-car deck, a clear 7 m pad) · garden · antenna ·
##              terrace (a penthouse set back behind a glass balustrade)
##   SETBACKS   {floor, inset}: the tower steps in as it rises; each step is a terrace slab + lit soffit + glass balustrade
##   SKYWALKS   attach points (+ a portal on the face) at chosen floors; skywalk() spans two facing points with a glass bridge
##
## API:  var bk := BuildingKit.new(kit)              (kit = a city_kit.gd instance: every piece is BATCHED through it — MultiMesh
##       var info := bk.build(spec, at, face)         per mesh × material × cell; colliders = simple shapes on ONE body)
##       spec = {footprint, floors, facade, base, roof, setbacks: [{floor, inset}], skywalk_floors: [n], seed, tint}
##       face = quarter turns (0: street frontage toward +Z). Deterministic: same spec + seed ⇒ same tower.
##       info = {pieces: [{kind, tier, y0, y1, w, d}], base_h, top_y, tiers, attach: [{floor, at, normal, side}], lot, sidewalk,
##               pads, occluders, spec}
## Floors count from the GROUND (storey 0 = the street): a base takes BASE_STOREYS of them, the shaft the rest — so a
## skywalk at floor n sits at y = n·FH whatever the base, and two towers' floor lines always agree (the facade shader draws
## floors from WORLD height too).
const Kit := preload("res://scripts/city_kit.gd")
const HoloBoard := preload("res://scripts/holo_board.gd")
const SkyEntrance := preload("res://scripts/kit/sky_entrance.gd")   ## (skydoor-1111) the 1-storey sky entrance module   ## every sign = the ONE hologram template (Zeke 11-06 22:56)
const FH := 4.2                         ## storey height (= Aurelion's)
const ROAD_W := 12.0                    ## Lumen's street (37.5 m grid − the 25.5 m block square) — the sidewalk matches it
const WALK_W := 7.0                     ## the walking zone (building side)
const LANE_W := 2.5                     ## each direction of the two-way hoverboard lane (road side)
const SIDEWALK_W := WALK_W + LANE_W * 2.0   ## = ROAD_W (Finland rule)
const BASE_STOREYS := {"lobby": 3, "valet": 3, "arcade": 2}
const FOOTPRINTS := {"square": [24.0, 24.0, 0.0, 0.0], "rect": [32.0, 20.0, 0.0, 0.0], "chamfer": [26.0, 26.0, 5.0, 0.0],
	"round": [24.0, 24.0, 0.0, 7.0]}    ## [w (x), d (z), chamfer, corner radius]
const FACADES := {"curtain": 1.0, "banded": 0.625, "ledge": 0.375}   ## → the instance colour's ALPHA (the shader's variant)
const BASES := ["lobby", "valet", "arcade"]
const FRONT_MIN := {"lobby": 6.0, "valet": 18.0, "arcade": 5.0}   ## the plaza in front of the facade (spec "front" may ask for more)
const ROOFS := ["crown", "holopad", "garden", "antenna", "terrace"]
const FRAME := {"curtain": Color(0.12, 0.13, 0.16), "banded": Color(0.8, 0.78, 0.74), "ledge": Color(0.42, 0.36, 0.27)}
const BRONZE := Color(0.52, 0.38, 0.22, 0.0)
const GRAPHITE := Color(0.14, 0.145, 0.16, 0.0)
const STONE := Color(0.72, 0.7, 0.66, 0.0)
const PAVE := Color(0.5, 0.49, 0.47, 0.0)
const LANE := Color(0.16, 0.2, 0.26, 0.0)      ## the hoverboard lane's surface (blue-grey)
const PAINT := Color(0.92, 0.92, 0.88, 0.0)
const CYAN := Color(0.3, 0.95, 1.0)
const WARM := Color(1.0, 0.82, 0.55)
const PINK := Color(1.0, 0.3, 0.75)
const RED := Color(1.0, 0.15, 0.1)
const GREEN := Color(0.22, 0.42, 0.2, 0.0)
const PAD_R := 7.0                     ## the holo-pad's landing circle (Aurelion's helipads: 6) — kept clear above
const VIS_DETAIL := 400.0              ## ONE detail class per tower (city_kit quantises 220/400/district: each class = its own batch — the draw budget, K4)
const VIS_MID := 400.0
const OCC_MIN_H := 60.0                ## towers taller than this get occluders
const DOOR_GLB := "res://props/kit/scifi_door/scifi_door.glb"
const DOOR_SIZE := Vector3(4.2, 3.153, 0.968)   ## the door model's box (origin = bottom centre, depth centred, front +Z)
## (kitdrip2-1109) the kit's model parts: glb + its box (origin = bottom centre, depth centred, front +Z) — props/kit/ASSETS.md
const PARTS := {
	"scifi_pillar": {"glb": "res://props/kit/scifi_pillar/scifi_pillar.glb", "size": Vector3(2.544, 4.202, 1.400)},
	"scifi_wall_panel": {"glb": "res://props/kit/scifi_wall_panel/scifi_wall_panel.glb", "size": Vector3(5.620, 4.320, 1.827)},
	"scifi_window_strip": {"glb": "res://props/kit/scifi_window_strip/scifi_window_strip.glb", "size": Vector3(5.418, 1.527, 1.714)},
}

var kit
var _xf := Transform3D()               ## the tower's placement (rotation + origin) — every piece goes through it
var _rng := RandomNumberGenerator.new()
var _pieces: Array = []
var _doors: Array = []
var _parts: Array = []
var _entr: Array = []                 ## (skydoor-1111) the entrance modules build() placed (sky_entrance.gd infos)
var _civic := ""                      ## (d7c-hall-1115) "police" = the Police HQ: its arcade bays are police bays, never shops
var _cards: Array = []                ## the holo cards build() put on this tower's base (tests: no shop card on a civic building)

func _init(k) -> void:
	kit = k
	_ensure_materials()

# ---------------------------------------------------------------- pure data (tests)
## floors → the shaft's sections, bottom → top: every 10 first, then the 1s (23 → [10, 10, 1, 1, 1])
static func decompose(floors: int) -> Array:
	var out: Array = []
	for i in floors / 10: out.append(10)
	for i in floors % 10: out.append(1)
	return out

static func base_h(base: String) -> float: return float(BASE_STOREYS.get(base, 3)) * FH

static func defaults(spec: Dictionary) -> Dictionary:
	var s := {"footprint": "square", "floors": 23, "facade": "curtain", "base": "lobby", "roof": "crown", "setbacks": [],
		"skywalk_floors": [], "seed": 0, "tint": Color(-1, 0, 0)}
	for k in spec: s[k] = spec[k]
	return s

## the tiers: [{f0, f1 (shaft storeys, from the ground), inset, w, d, ch, rad}] — each setback starts a new one
static func tiers_of(spec: Dictionary) -> Array:
	var s := defaults(spec)
	var fp: Array = FOOTPRINTS[s.footprint]
	var b0: int = BASE_STOREYS[s.base]
	var top: int = b0 + int(s.floors)
	var sb: Array = s.setbacks.duplicate()
	sb.sort_custom(func(a, b): return int(a.floor) < int(b.floor))
	var out: Array = []
	var f := b0; var inset := 0.0
	for st in sb:
		var at := clampi(int(st.floor), f + 1, top - 1)
		if at <= f or at >= top: continue
		out.append(_tier(fp, f, at, inset))
		f = at; inset += float(st.inset)
	out.append(_tier(fp, f, top, inset))
	return out

static func _tier(fp: Array, f0: int, f1: int, inset: float) -> Dictionary:
	var w: float = fp[0] - inset * 2.0; var d: float = fp[1] - inset * 2.0
	var k := minf(w / fp[0], d / fp[1])
	return {"f0": f0, "f1": f1, "inset": inset, "w": w, "d": d, "ch": fp[2] * k, "rad": fp[3] * k}

## the footprint's outline (x, z), counter-clockwise seen from above (+Y), starting mid-way along the −Z edge
static func ring(w: float, d: float, ch: float, rad: float) -> PackedVector2Array:
	var hw := w * 0.5; var hd := d * 0.5
	var pts := PackedVector2Array()
	if rad > 0.01:
		var n := 6
		var cs := [Vector2(hw - rad, -hd + rad), Vector2(hw - rad, hd - rad), Vector2(-hw + rad, hd - rad), Vector2(-hw + rad, -hd + rad)]
		var a0 := [-PI * 0.5, 0.0, PI * 0.5, PI]
		pts.append(Vector2(0, -hd))
		for c in 4:
			for i in n + 1:
				var a: float = a0[c] + PI * 0.5 * float(i) / n
				pts.append(cs[c] + Vector2(cos(a), sin(a)) * rad)
	elif ch > 0.01:
		pts.append_array([Vector2(0, -hd), Vector2(hw - ch, -hd), Vector2(hw, -hd + ch), Vector2(hw, hd - ch), Vector2(hw - ch, hd),
			Vector2(-hw + ch, hd), Vector2(-hw, hd - ch), Vector2(-hw, -hd + ch), Vector2(-hw + ch, -hd)])
	else:
		pts.append_array([Vector2(0, -hd), Vector2(hw, -hd), Vector2(hw, hd), Vector2(-hw, hd), Vector2(-hw, -hd)])
	return pts

## the shaft prism for one tier's outline: unit HEIGHT (y 0 … 1 — the instance scales it), exact x/z; UV.x = the perimeter
## coordinate (m: the facade shader's window bays), smooth normals round a rounded corner, flat at a real corner; a top cap
static func prism(w: float, d: float, ch: float, rad: float) -> ArrayMesh:
	var key := "bk_prism_%.2f_%.2f_%.2f_%.2f" % [w, d, ch, rad]
	if Kit._meshes.has(key): return Kit._meshes[key]
	var r := ring(w, d, ch, rad)
	var n := r.size()
	var en: Array = []                       # the edge i → i+1 outward normal
	for i in n:
		var e: Vector2 = r[(i + 1) % n] - r[i]
		en.append(Vector2(e.y, -e.x).normalized())
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u := 0.0
	for i in n:
		var a: Vector2 = r[i]; var b: Vector2 = r[(i + 1) % n]
		var L := a.distance_to(b)
		var na: Vector2 = en[i]; var nb: Vector2 = en[i]
		var prev: Vector2 = en[(i - 1 + n) % n]; var nxt: Vector2 = en[(i + 1) % n]
		if rad > 0.01 and prev.dot(en[i]) > 0.8: na = (prev + en[i]).normalized()      # on an arc: smooth
		if rad > 0.01 and nxt.dot(en[i]) > 0.8: nb = (nxt + en[i]).normalized()
		var out := Vector3(en[i].x, 0, en[i].y)
		var v := [[Vector3(a.x, 0, a.y), na, u, 0.0], [Vector3(b.x, 0, b.y), nb, u + L, 0.0], [Vector3(a.x, 1, a.y), na, u, 1.0], [Vector3(b.x, 1, b.y), nb, u + L, 1.0]]
		for tri in [[v[0], v[2], v[1]], [v[1], v[2], v[3]]]:
			var g: Vector3 = (tri[1][0] - tri[0][0]).cross(tri[2][0] - tri[0][0])
			if g.dot(out) > 0.0: tri = [tri[0], tri[2], tri[1]]       # Godot front faces wind CLOCKWISE from outside
			for p in tri:
				st.set_normal(Vector3(p[1].x, 0, p[1].y)); st.set_uv(Vector2(p[2], p[3])); st.add_vertex(p[0])
		u += L
	for i in n:                              # the top cap (a fan from the centre)
		var a: Vector2 = r[i]; var b: Vector2 = r[(i + 1) % n]
		var tri := [Vector3(0, 1, 0), Vector3(a.x, 1, a.y), Vector3(b.x, 1, b.y)]
		var g: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
		if g.y > 0.0: tri = [tri[0], tri[2], tri[1]]
		for p in tri: st.set_normal(Vector3.UP); st.set_uv(Vector2(p.x, p.z)); st.add_vertex(p)
	# (aurfix-1114, Zeke in VR 11-14 22:42 under the POLICE HQ: "I can see straight through the building, no roof anywhere") the
	# BOTTOM cap: a tier standing over an arcade / a recessed base showed its open underside — the walls cull from inside and
	# the top cap faces away, so you saw the sky through the whole tower. A fan facing DOWN (structure_overlap_unit SO8: every
	# kit prism is watertight)
	for i in n:
		var a: Vector2 = r[i]; var b: Vector2 = r[(i + 1) % n]
		var tri := [Vector3(0, 0, 0), Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y)]
		var g: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
		if g.y < 0.0: tri = [tri[0], tri[2], tri[1]]
		for p in tri: st.set_normal(Vector3.DOWN); st.set_uv(Vector2(p.x, p.z)); st.add_vertex(p)
	var m := st.commit()
	Kit._meshes[key] = m
	return m

# ---------------------------------------------------------------- materials (shared, static: one each for every kit tower)
static func _ensure_materials() -> void:
	if Kit._mats.has("bk_facade"): return
	Kit._mats["bk_facade"] = _facade()
	var g := StandardMaterial3D.new(); g.vertex_color_use_as_albedo = true; g.albedo_color = Color(1, 1, 1, 1)
	g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; g.roughness = 0.04; g.metallic = 0.55; g.metallic_specular = 0.8
	g.cull_mode = BaseMaterial3D.CULL_DISABLED
	Kit._mats["bk_glass"] = g

## Aurelion's curtain wall, for any outline: window bays along the prism's PERIMETER coordinate (UV.x), floors from WORLD
## height (every kit tower's floors line up with each other and with Aurelion's), an interior-mapped room behind each pane
## (lit or not by the city's night: city_lights), mullions + spandrels. Instance colour: rgb = the frame, a = the variant.
static func _facade() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
global uniform float city_lights;
varying vec3 wpos;
varying vec3 wnrm;
varying float pu;
varying flat float seed;   // (flicker-1112) FLAT: interpolated, seed's float error × 113 × the hash's 43758 = a lit/unlit
                           //  pick per PIXEL that changes as the camera moves (the city's window flicker, measured)
const float FH = 4.2;
const float RDEPTH = 5.0;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	pu = UV.x;
	seed = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(12.9898, 78.233))) * 43758.5453);
}
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
WIN_AA_HERE
void fragment() {
	float st = COLOR.a; vec3 fr = COLOR.rgb;
	float side = step(abs(wnrm.y), 0.5);
	float BW = st > 0.8 ? 1.5 : (st > 0.5 ? 1.8 : 1.5);
	vec2 cf = vec2(pu / BW, wpos.y / FH);
	vec2 cell = floor(cf); vec2 f = fract(cf);
	// (flicker-1112) anti-aliased panes (city_kit.gd WIN_AA): box-filtered pulses, sub-pixel cells at their averages
	float RATE = win_rate(SCREEN_UV, int(VIEW_INDEX));
	vec2 fwc = fwidth(cf) / RATE; float far = win_far(fwc.x, fwc.y);
	float gx; float gy; float pil = 0.0;
	if (st > 0.8) { gx = win_pulse(cf.x, 0.05, 0.95, fwc.x); gy = win_pulse(cf.y, 0.18, 0.97, fwc.y); }
	else if (st > 0.5) { gx = win_pulse(cf.x, 0.03, 0.97, fwc.x); gy = win_pulse(cf.y, 0.44, 0.95, fwc.y); }
	else { gx = win_pulse(cf.x, 0.07, 0.93, fwc.x); gy = win_pulse(cf.y, 0.16, 0.97, fwc.y); pil = mix(step(mod(cell.x, 4.0), 0.5), 0.25, far); }
	float glass = side * gx * gy * (1.0 - pil);
	vec3 ua = normalize(cross(vec3(0.0, 1.0, 0.0), wnrm));
	vec3 V = normalize(wpos - CAMERA_POSITION_WORLD);
	vec3 rd = vec3(dot(V, ua), V.y, -dot(V, wnrm));
	rd.z = max(rd.z, 0.02);
	vec3 ro = vec3(f.x * BW, f.y * FH, 0.12);
	float tx = rd.x > 0.0 ? (BW - ro.x) / rd.x : -ro.x / min(rd.x, -1e-4);
	float ty = rd.y > 0.0 ? (FH - ro.y) / rd.y : -ro.y / min(rd.y, -1e-4);
	float tz = (RDEPTH - ro.z) / rd.z;
	float tm = min(tx, min(ty, tz));
	vec3 hp = ro + rd * tm;
	vec2 id = cell + vec2(seed * 113.0, seed * 71.0);
	float r = h21(id); float r2 = fract(r * 17.31); float r3 = fract(r * 7.77);
	vec3 wallc = mix(vec3(0.75, 0.72, 0.66), vec3(0.55, 0.62, 0.7), r3);
	vec3 room = wallc * 0.55;
	if (tm == ty) { room = rd.y > 0.0 ? vec3(0.85) * (1.2 - 0.4 * length(hp.xz - vec2(BW * 0.5, 2.5))) : vec3(0.35, 0.3, 0.27); }
	else if (tm == tx) { room = wallc * 0.45; }
	else { room = wallc * (0.6 + 0.25 * step(0.45, fract(hp.x * 0.9 + r))); }
	room *= exp(-hp.z * 0.12);
	float thr = mix(0.8, 0.42, city_lights);
	float lit = mix(step(thr, r), 1.0 - thr, far);
	vec3 tint = r2 < 0.35 ? vec3(0.55, 0.95, 1.0) : (r2 < 0.6 ? vec3(1.0, 0.55, 0.9) : vec3(1.0, 0.85, 0.6));
	vec3 inside = room * mix(0.06, 1.0, lit) * mix(vec3(1.0), tint, 0.5) * mix(0.35, 1.25, city_lights);
	float fres = pow(1.0 - clamp(-dot(V, wnrm), 0.0, 1.0), 4.0);
	vec3 frame = st > 0.5 && st < 0.8 ? fr * (0.9 + 0.1 * step(0.2, f.y)) : mix(fr * 1.25, fr, step(0.2, f.y));
	ALBEDO = side > 0.5 ? mix(frame, vec3(0.03, 0.05, 0.08), glass) : fr * 0.45;
	ROUGHNESS = mix(st > 0.5 && st < 0.8 ? 0.6 : 0.38, 0.04, glass); METALLIC = mix(st > 0.5 && st < 0.8 ? 0.05 : 0.75, 0.9, glass); SPECULAR = 0.6;
	EMISSION = glass * inside * (1.0 - fres * 0.85);
}
""".replace("WIN_AA_HERE", Kit.WIN_AA)
	var m := ShaderMaterial.new(); m.shader = sh
	return m

# ---------------------------------------------------------------- placement helpers (every piece through _xf)
func _rec(kind: String, tier: int, y0: float, y1: float, w := 0.0, d := 0.0) -> void:
	_pieces.append({"kind": kind, "tier": tier, "y0": y0, "y1": y1, "w": w, "d": d})

func _box(c: Vector3, s: Vector3, col: Color, material := "steel", solid := false, shadow := false, vis := VIS_DETAIL) -> void:
	kit._add("box", material, _xf * Transform3D(Basis.from_scale(s), c), col, shadow, vis)
	if solid: kit._shape(_bshape(s), _xf * Transform3D(Basis(), c))

func _cyl(c: Vector3, r: float, h: float, col: Color, material := "steel", solid := false, shadow := false, vis := VIS_DETAIL) -> void:
	kit._add("cyl", material, _xf * Transform3D(Basis.from_scale(Vector3(r * 2.0, h, r * 2.0)), c), col, shadow, vis)
	if solid:
		var s := CylinderShape3D.new(); s.radius = r; s.height = h
		kit._shape(s, _xf * Transform3D(Basis(), c))

## a prism piece of a tier's outline from y0 to y1, its x/z scaled by sxz about the axis
func _prism(t: Dictionary, y0: float, y1: float, col: Color, material: String, shadow: bool, vis: float, sxz := 1.0) -> void:
	var key := _prism_key(t)
	kit._add(key, material, _xf * Transform3D(Basis.from_scale(Vector3(sxz, y1 - y0, sxz)), Vector3(0, y0, 0)), col, shadow, vis)

func _prism_key(t: Dictionary) -> String:
	prism(t.w, t.d, t.ch, t.rad)
	return "bk_prism_%.2f_%.2f_%.2f_%.2f" % [t.w, t.d, t.ch, t.rad]

func _prism_shape(t: Dictionary, y0: float, y1: float) -> void:
	var s := ConvexPolygonShape3D.new(); var pts := PackedVector3Array()
	for p in ring(t.w, t.d, t.ch, t.rad): pts.append(Vector3(p.x, y0, p.y)); pts.append(Vector3(p.x, y1, p.y))
	s.points = pts
	kit._shape(s, _xf)

static func _bshape(s: Vector3) -> BoxShape3D:
	var b := BoxShape3D.new(); b.size = s; return b

## glass balustrade round a tier's outline at height y (one thin box per outline edge)
func _balustrade(t: Dictionary, y: float, inset := 0.4) -> void:
	var r := ring(t.w - inset * 2.0, t.d - inset * 2.0, maxf(t.ch - inset * 0.6, 0.0), maxf(t.rad - inset, 0.0))
	for i in r.size():
		var a: Vector2 = r[i]; var b: Vector2 = r[(i + 1) % r.size()]
		var L := a.distance_to(b)
		if L < 0.05: continue
		var m := (a + b) * 0.5; var yaw := atan2(b.x - a.x, b.y - a.y)
		var xf := Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(0.06, 1.1, L)), Vector3(m.x, y + 0.55, m.y))
		kit._add("box", "bk_glass", _xf * xf, Color(0.6, 0.85, 0.95, 0.28), false, VIS_DETAIL)
		var rail := Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(0.1, 0.08, L)), Vector3(m.x, y + 1.12, m.y))
		kit._add("box", "steel", _xf * rail, BRONZE, false, VIS_DETAIL)

# ---------------------------------------------------------------- THE BUILD
## build one tower: spec (see top), at (kit-local base centre), face (quarter turns; 0 = frontage +Z) → info
func build(spec: Dictionary, at: Vector3, face := 0) -> Dictionary:
	var s := defaults(spec)
	_rng.seed = hash([s.footprint, s.floors, s.facade, s.base, s.roof, s.seed])
	_xf = Transform3D(Basis(Vector3.UP, PI * 0.5 * face), at)
	_pieces = []; _doors = []; _parts = []; _cards = []
	_civic = "police" if bool(spec.get("police", false)) else ""
	var tiers := tiers_of(s)
	var bh := base_h(s.base)
	var fcol: Color = s.tint if s.tint.r >= 0.0 else FRAME[s.facade]
	var col := Color(fcol.r, fcol.g, fcol.b, FACADES[s.facade])
	var t0: Dictionary = tiers[0]
	# BASE + its lot (the sidewalk rule)
	var lot := _base(s.base, t0, bh, col, float(s.get("front", 0.0)), bool(s.get("walk", true)))
	# SHAFT: per tier, the 10s then the 1s, stacked from the tier's floor
	var occ: Array = []
	_entr = []
	var ents := _entrance_cuts(s, tiers)                  # (skydoor-1111) {tier index: [{floor, side, u, kind, label}]}
	for ti in tiers.size():
		var t: Dictionary = tiers[ti]
		_shaft_tier(t, ti, col, s, ents.get(ti, []))
		if float(t.f1) * FH - float(t.f0) * FH > 1.0: occ.append([t, float(t.f0) * FH, float(t.f1) * FH])
		if ti + 1 < tiers.size(): _setback(t, tiers[ti + 1], float(t.f1) * FH)
	var last: Dictionary = tiers.back()
	var top := float(last.f1) * FH
	var roof := _roof(s.roof, last, top)
	var attach := _skywalk_points(s, tiers)
	var info := {"pieces": _pieces, "base_h": bh, "top_y": roof.top, "roof_y": top, "tiers": tiers, "attach": attach,
		"lot": lot.rect, "sidewalk": lot.sidewalk, "pads": roof.pads, "spec": s, "xf": _xf, "doors": _doors, "parts": _parts,
		"occluders": occ if roof.top > OCC_MIN_H else [], "entrances": _entr, "cards": _cards, "civic": _civic}
	return info

## one tier's shaft (its runs of 10s + 1s, every entrance storey notched), fins, collider (cut round the modules), modules
func _shaft_tier(t: Dictionary, ti: int, col: Color, s: Dictionary, tc: Array) -> void:
	var fl := int(t.f0)
	var cut_floors: Array = []
	for c in tc: if not (int(c.floor) in cut_floors): cut_floors.append(int(c.floor))
	cut_floors.sort()
	for e in cut_floors:                              # the runs between entrance storeys stack exactly as before;
		_run(t, ti, fl, e, col, s)                    # each entrance storey = ONE notched 1-storey section
		var here := tc.filter(func(c): return int(c.floor) == e)
		_facade_piece(_prism_cut_key(t, here), Transform3D(Basis.from_scale(Vector3(1, FH, 1)), Vector3(0, e * FH, 0)), col)
		_rec("shaft1", ti, e * FH, (e + 1) * FH, t.w, t.d)
		fl = e + 1
	_run(t, ti, fl, int(t.f1), col, s)
	if s.facade == "curtain": _fins(t, float(t.f0) * FH, float(t.f1) * FH, tc)
	if tc.is_empty(): _prism_shape(t, float(t.f0) * FH, float(t.f1) * FH)
	else: _prism_shape_cut(t, tc)
	for c in tc: _entr.append(_place_entrance(t, c) if c.module else _cut_info(t, c))

## the shaft of tier t from storey fa to fb: the 10s then the 1s (+ every 10's sky band, the ledge facade's ledges)
func _run(t: Dictionary, ti: int, fa: int, fb: int, col: Color, s: Dictionary) -> void:
	var y := float(fa) * FH
	for m in decompose(fb - fa):
		var y1 := y + float(m) * FH
		_facade_piece(_prism_key(t), Transform3D(Basis.from_scale(Vector3(1, y1 - y, 1)), Vector3(0, y, 0)), col)
		_rec("shaft10" if m == 10 else "shaft1", ti, y, y1, t.w, t.d)
		if m == 10 and absf(y1 - float(t.f1) * FH) > 0.01:       # the sky band (a mechanical floor) on every 10-storey top
			_prism(t, y1 - 0.75, y1 - 0.3, CYAN, "neon", false, VIS_MID, 1.0 + 0.24 / maxf(t.w, 1.0))
		if s.facade == "ledge":
			var k := 5
			while k < m:
				_prism(t, y + k * FH - 0.35, y + k * FH, BRONZE, "steel", false, VIS_MID, 1.0 + 1.6 / maxf(t.w, 1.0))
				k += 5
		y = y1

## occluders for a built tower (call once, after build): one inset box per tier, under `parent` (kit.root)
static func add_occluders(parent: Node3D, info: Dictionary) -> int:
	var n := 0
	for o in info.occluders:
		var t: Dictionary = o[0]
		var oc := BoxOccluder3D.new(); oc.size = Vector3(maxf(t.w - 1.2, 1.0), float(o[2]) - float(o[1]) - 0.4, maxf(t.d - 1.2, 1.0))
		var oi := OccluderInstance3D.new(); oi.occluder = oc; oi.name = "BkOcc"
		oi.transform = (info.xf as Transform3D) * Transform3D(Basis(), Vector3(0, (float(o[1]) + float(o[2])) * 0.5, 0))
		parent.add_child(oi); n += 1
	return n

# ---------------------------------------------------------------- BASES (each owns its lot + the Finland sidewalk)
## walk = false (tallcore-1112): the lot WITHOUT its frontage sidewalk — a district that lays every street's sidewalk itself
## (city_tallcore.gd) would get two on top of each other
func _base(kind: String, t: Dictionary, bh: float, col: Color, want_front: float, walk := true) -> Dictionary:
	var hd: float = t.d * 0.5
	var front := maxf(FRONT_MIN[kind], want_front)   # plaza depth in front of the facade (the valet's drive-in is deeper)
	match kind:
		"lobby": _base_lobby(t, bh, col)
		"valet": _base_valet(t, bh, col)
		"arcade": _base_arcade(t, bh, col)
	_rec("base_" + kind, -1, 0.0, bh, t.w, t.d)
	# the LOT: a stone plaza round the footprint (4 m sides/back, `front` at the street), then the SIDEWALK on the frontage
	var lw: float = t.w + 8.0
	var z0 := -hd - 4.0; var z1 := hd + front
	_box(Vector3(0, 0.06, (z0 + z1) * 0.5), Vector3(lw, 0.12, z1 - z0), PAVE, "concrete", true, false, VIS_MID)
	if not walk: return {"rect": Rect2(-lw * 0.5, z0, lw, z1 - z0), "sidewalk": {}}
	var sw := _sidewalk(Vector2(-lw * 0.5, z1), lw)
	return {"rect": Rect2(-lw * 0.5, z0, lw, z1 - z0 + SIDEWALK_W), "sidewalk": sw}

## the FINLAND-STYLE sidewalk on a lot's frontage, from (x0, z) across `len` in +X, SIDEWALK_W deep toward +Z (the road):
## the walking zone (building side), then the two-way hoverboard lane (two LANE_W halves, a dashed divider, edge lines),
## then the kerb — a sidewalk as wide as the road (11-07 rule)
func _sidewalk(o: Vector2, span: float) -> Dictionary:
	var cx := o.x + span * 0.5
	var zw := o.y + WALK_W * 0.5
	_box(Vector3(cx, 0.08, zw), Vector3(span, 0.16, WALK_W), STONE, "concrete", true, false, VIS_MID)
	var zl := o.y + WALK_W + LANE_W
	_box(Vector3(cx, 0.07, zl), Vector3(span, 0.14, LANE_W * 2.0), LANE, "concrete", true, false, VIS_MID)
	var dashes := 0
	var x := o.x + 1.0
	while x + 1.5 <= o.x + span - 0.5:                       # the divider: 1.5 m dashes, 1.5 m gaps
		_box(Vector3(x + 0.75, 0.145, zl), Vector3(1.5, 0.012, 0.12), PAINT, "concrete", false, false, VIS_DETAIL)
		x += 3.0; dashes += 1
	for e in [o.y + WALK_W + 0.1, o.y + SIDEWALK_W - 0.1]:   # solid edge lines (walk zone | lane | kerb)
		_box(Vector3(cx, 0.145, e), Vector3(span, 0.012, 0.1), PAINT, "concrete", false, false, VIS_DETAIL)
	_box(Vector3(cx, 0.1, o.y + SIDEWALK_W - 0.15), Vector3(span, 0.2, 0.3), Color(0.62, 0.6, 0.57, 0.0), "concrete", false, false, VIS_MID)   # kerb
	# lit lane studs (the hoverboard lane reads at night)
	var k := 0
	x = o.x + 2.0
	while x < o.x + span - 1.0:
		_box(Vector3(x, 0.15, o.y + WALK_W + 0.1), Vector3(0.3, 0.02, 0.08), CYAN, "neon", false, false, VIS_DETAIL)
		x += 6.0; k += 1
	return {"x0": o.x, "x1": o.x + span, "z0": o.y, "z1": o.y + SIDEWALK_W, "walk_w": WALK_W, "lane_w": LANE_W * 2.0, "dashes": dashes, "studs": k}

## a Finland sidewalk strip anywhere (e.g. the gaps between lots, the far side of a road): x0 … x0 + span, its BUILDING-side
## edge at z_b; the road lies toward −Z (road_minus) or +Z. Uses the kit's frame (no tower placement).
func sidewalk_strip(o: Vector2, span: float, road_minus: bool) -> Dictionary:
	var keep := _xf
	if road_minus:
		_xf = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
		o = Vector2(-(o.x + span), -o.y)
	else:
		_xf = Transform3D()
	var r := _sidewalk(o, span)
	_xf = keep
	return r

## a podium slab at the base's top (the shaft stands on it) — the tier outline, a touch wider, bronze edge + lit soffit
func _podium(t: Dictionary, bh: float) -> void:
	_prism(t, bh - 0.7, bh, GRAPHITE, "steel", false, VIS_MID, 1.0 + 1.2 / maxf(t.w, 1.0))
	_prism(t, bh - 0.82, bh - 0.7, WARM, "neon", false, VIS_DETAIL, 1.0 + 1.0 / maxf(t.w, 1.0))
	_prism_shape(_scaled(t, 1.0 + 1.2 / maxf(t.w, 1.0)), bh - 0.82, bh)     # (tallcore-1112, holes H2) the podium slab is solid — at the VISIBLE slab's outline (1.2 m wider than the tier: a 0.6 m rim you could stand on dropped 8 m)

func _base_lobby(t: Dictionary, bh: float, col: Color, pillars := true) -> void:
	var hw: float = t.w * 0.5; var hd: float = t.d * 0.5
	var gi := 1.4                                           # the glass line sits back under the podium
	_box(Vector3(0, bh * 0.5, 0), Vector3(t.w - gi * 2.0, bh - 0.7, t.d - gi * 2.0), Color(0.55, 0.78, 0.9, 0.22), "bk_glass", false, false, VIS_MID)
	kit._shape(_bshape(Vector3(t.w - gi * 2.0, bh - 0.7, t.d - gi * 2.0)), _xf * Transform3D(Basis(), Vector3(0, bh * 0.5, 0)))
	_box(Vector3(0, 0.15, 0), Vector3(t.w - gi * 2.0 - 0.2, 0.06, t.d - gi * 2.0 - 0.2), Color(0.86, 0.85, 0.82, 0.0), "concrete", false, false, VIS_DETAIL)
	_lobby_frame(t, bh, gi, pillars)
	_box(Vector3(0, bh - 1.0, 0), Vector3(t.w - gi * 2.0 - 0.6, 0.1, t.d - gi * 2.0 - 0.6), WARM, "neon", false, false, VIS_DETAIL)   # lit ceiling
	_podium(t, bh)
	# slim bronze columns along the frontage + the corners, the reception block + a lit brand wall inside
	var n := int(t.w / 6.0)
	for i in n + 1:
		var x: float = -hw + gi + (t.w - gi * 2.0) * float(i) / n
		if absf(x) < DOOR_SIZE.x * 0.5 + (PARTS.scifi_pillar.size.x if pillars else 0.0) + 0.3: continue   # (kitdrip-1109/2) the door's span (+ its pillars) stay clear
		_cyl(Vector3(x, (bh - 0.7) * 0.5, hd - gi + 0.25), 0.22, bh - 0.7, BRONZE, "steel", false, false, VIS_DETAIL)
	_box(Vector3(0, 0.6, -hd * 0.35), Vector3(t.w * 0.3, 1.1, 1.0), Color(0.86, 0.85, 0.82, 0.0), "concrete", false, false, VIS_DETAIL)
	_box(Vector3(0, bh * 0.45, -hd + gi + 0.3), Vector3(t.w * 0.45, bh * 0.45, 0.2), CYAN, "neon", false, false, VIS_DETAIL)
	# the entrance: a cantilevered bronze canopy + THE KIT DOOR (kitdrip-1109; was a plain lit portal) with a lit lintel strip
	_box(Vector3(0, 5.2, hd + 1.0), Vector3(t.w * 0.42, 0.35, 5.0), GRAPHITE, "steel", true, false, VIS_DETAIL)
	_box(Vector3(0, 5.0, hd + 1.0), Vector3(t.w * 0.4, 0.06, 4.7), WARM, "neon", false, false, VIS_DETAIL)
	_door(Vector3(0, 0.12, hd - gi + DOOR_SIZE.z * 0.5))
	var pw: float = PARTS.scifi_pillar.size.x; var pd: float = PARTS.scifi_pillar.size.z
	for sx in ([-1.0, 1.0] if pillars else []):            # (kitdrip2-1109) a lit sci-fi pillar either side of the door, backs on the glass line
		part("scifi_pillar", Vector3(sx * (DOOR_SIZE.x * 0.5 + pw * 0.5 + 0.05), 0.12, hd - gi + pd * 0.5))
	_box(Vector3(0, 0.12 + DOOR_SIZE.y + 0.25, hd - gi + 0.08), Vector3(DOOR_SIZE.x, 0.12, 0.12), Color(0.85, 0.95, 1.0), "neon", false, false, VIS_DETAIL)

## (d7c-street-1115, Zeke VR 11-14 22:43: "glass lobbies are COMPLETELY see-through — glass needs PILLARS/mullions/FRAMES holding it,
## not floating panes") THE LOBBY'S CURTAIN-WALL FRAME — one module on every kit lobby (+ the valet's, which builds on it): on all
## four faces of the glass a vertical MULLION every `mp` m + the four corner posts, a SILL, a HEAD under the podium and a TRANSOM
## band, all just proud of the glass; the door's span (+ its pillars) and the frontage's bronze columns stay clear. Seeded per
## tower from its own position + size (a LOCAL rng: the tower's _rng sequence — every other random pick — is untouched):
## mullion pitch 1.5 / 2.0 / 2.5 m, frame bronze or graphite, transom at 4.2 or 2/3 up. Visual only (the glass block is the
## collider); box × "steel" = the kit's existing batch: no new draw. lobby_frames[] for the guards.
const LOBBY_MP := [1.5, 2.0, 2.5]
const LOBBY_FRAME_W := 0.14            ## a mullion's face width
const LOBBY_FRAME_D := 0.12            ## …its depth (proud of the glass by FRAME_OUT)
const LOBBY_FRAME_OUT := 0.02
var lobby_frames: Array = []           ## [{at (tower origin), mp, col, verticals, gw, gd, top, transom}] — every lobby frame this kit built
func _lobby_frame(t: Dictionary, bh: float, gi: float, pillars: bool) -> void:
	var r := RandomNumberGenerator.new(); r.seed = hash([snappedf(_xf.origin.x, 0.1), snappedf(_xf.origin.z, 0.1), snappedf(float(t.w), 0.1), snappedf(float(t.d), 0.1), 7115])
	var mp: float = LOBBY_MP[r.randi() % LOBBY_MP.size()]
	var col: Color = BRONZE if r.randf() < 0.5 else GRAPHITE
	var gw: float = t.w - gi * 2.0; var gd: float = t.d - gi * 2.0
	var y0 := 0.35; var y1 := bh - 0.82                       # the glass's foot → the podium's underside
	var ym := (y0 + y1) * 0.5; var hh := y1 - y0
	var tr_y := 4.2 if r.randf() < 0.5 else y0 + hh * 0.66
	tr_y = clampf(tr_y, 3.9, y1 - 0.6)                         # (always over the door's lit lintel, ~3.5 m)
	var door_half := DOOR_SIZE.x * 0.5 + ((PARTS.scifi_pillar.size.x + 0.05) if pillars else 0.0) + 0.3
	var hw: float = t.w * 0.5
	var cols_x := []                                           # the frontage's bronze columns (_base_lobby): keep the mullions off them
	var n := int(t.w / 6.0)
	for i in n + 1: cols_x.append(-hw + gi + gw * float(i) / n)
	var o := LOBBY_FRAME_OUT + LOBBY_FRAME_D * 0.5
	var verts := 0
	# faces: [half-length along the face, the face's offset, along x?, sign, front?]
	for f in [[gw * 0.5, gd * 0.5, true, 1.0, true], [gw * 0.5, gd * 0.5, true, -1.0, false], [gd * 0.5, gw * 0.5, false, 1.0, false], [gd * 0.5, gw * 0.5, false, -1.0, false]]:
		var half: float = f[0]; var off: float = f[1] + o; var ax: bool = f[2]; var sg: float = f[3]; var front: bool = f[4]
		var nseg := maxi(1, int(round(half * 2.0 / mp)))
		for i in range(1, nseg):                               # (the ends: the corner posts below)
			var u := -half + half * 2.0 * float(i) / nseg
			if front and absf(u) < door_half: continue
			if front:
				var near := false
				for cx in cols_x:
					if absf(u - float(cx)) < 0.45: near = true
				if near: continue
			var c := Vector3(u, ym, sg * off) if ax else Vector3(sg * off, ym, u)
			_box(c, Vector3(LOBBY_FRAME_W, hh, LOBBY_FRAME_D) if ax else Vector3(LOBBY_FRAME_D, hh, LOBBY_FRAME_W), col, "steel", false, false, VIS_DETAIL)
			verts += 1
		# sill / head / transom: full length, except the frontage's sill + transom break at the door
		for hy in [[y0 + 0.08, 0.16], [y1 - 0.08, 0.16], [tr_y, 0.1]]:
			var yy: float = hy[0]; var th: float = hy[1]
			var spans := [[-half, half]]
			if front and yy < y1 - 0.5: spans = [[-half, -door_half], [door_half, half]]
			for sp in spans:
				var a: float = sp[0]; var b: float = sp[1]
				if b - a < 0.2: continue
				var cc := Vector3((a + b) * 0.5, yy, sg * off) if ax else Vector3(sg * off, yy, (a + b) * 0.5)
				_box(cc, Vector3(b - a, th, LOBBY_FRAME_D) if ax else Vector3(LOBBY_FRAME_D, th, b - a), col, "steel", false, false, VIS_DETAIL)
	for sx in [-1.0, 1.0]:                                     # the four corner posts (wrap the glass's corners)
		for sz in [-1.0, 1.0]:
			_box(Vector3(sx * (gw * 0.5 + o * 0.5), ym, sz * (gd * 0.5 + o * 0.5)), Vector3(0.22, hh, 0.22), col, "steel", false, false, VIS_DETAIL)
	lobby_frames.append({"at": _xf.origin, "face_basis": _xf.basis, "mp": mp, "col": col, "verticals": verts, "gw": gw, "gd": gd, "y0": y0, "top": y1, "transom": tr_y, "door_half": door_half})

## the kit's standard entrance door, its bottom centre at c (tower frame), facing +Z (the frontage): the model batched with its own
## materials + ONE box collider (closed, static)
func _door(c: Vector3) -> void:
	var key: String = kit.model_mesh(DOOR_GLB)
	if key == "": return
	kit._add(key, "model", _xf * Transform3D(Basis(), c), Color.WHITE, false, VIS_DETAIL)   # no shadow pass (it stands under the canopy)
	var cc := c + Vector3(0, DOOR_SIZE.y * 0.5, 0)
	kit._shape(_bshape(DOOR_SIZE), _xf * Transform3D(Basis(), cc))
	_doors.append({"at": _xf * c, "w": DOOR_SIZE.x, "h": DOOR_SIZE.y, "d": DOOR_SIZE.z, "normal": _xf.basis * Vector3.BACK})

## (kitdrip2-1109) a kit PART (PARTS id) with its bottom centre at c (tower frame), turned yaw about +Y (0: front +Z): the model
## batched with its own materials + ONE box collider of its size → true if placed
func part(id: String, c: Vector3, yaw := 0.0, shadow := false) -> bool:
	var pd: Dictionary = PARTS.get(id, {})
	if pd.is_empty(): return false
	var key: String = kit.model_mesh(str(pd.glb))
	if key == "": return false
	var xf := Transform3D(Basis(Vector3.UP, yaw), c)
	kit._add(key, "model", _xf * xf, Color.WHITE, shadow, VIS_DETAIL)
	var sz: Vector3 = pd.size
	kit._shape(_bshape(sz), _xf * xf * Transform3D(Basis(), Vector3(0, sz.y * 0.5, 0)))
	_parts.append({"id": id, "at": _xf * c, "yaw": yaw, "normal": _xf.basis * (Basis(Vector3.UP, yaw) * Vector3.BACK)})
	return true

## VALET / PORTE-COCHÈRE: the lobby's glass + a deep canopy over a drive-in loop on two rows of PILLARS, a lit soffit, a
## central planter island; the drive lane is paved dark between lit kerbs
func _base_valet(t: Dictionary, bh: float, col: Color) -> void:
	_base_lobby(t, bh, col, false)                          # (kitdrip2-1109) no door pillars: the porte-cochère's own pillars frame it (and the draw budget, K4)
	var hd: float = t.d * 0.5
	var cw := minf(t.w * 0.92, 28.0); var z0 := hd + 1.0; var z1 := hd + 16.0
	var ch := 7.8
	_box(Vector3(0, ch + 0.45, (z0 + z1) * 0.5), Vector3(cw, 0.9, z1 - z0), GRAPHITE, "steel", true, false, VIS_MID)
	_box(Vector3(0, ch - 0.02, (z0 + z1) * 0.5), Vector3(cw - 1.0, 0.06, z1 - z0 - 1.0), WARM, "neon", false, false, VIS_DETAIL)
	_box(Vector3(0, ch + 0.92, z1 - 0.1), Vector3(cw, 0.12, 0.25), CYAN, "neon", false, false, VIS_DETAIL)      # the lit front edge
	for z in [z0 + 4.0, z1 - 1.2]:
		for x in [-cw * 0.42, -cw * 0.16, cw * 0.16, cw * 0.42]:
			_cyl(Vector3(x, ch * 0.5, z), 0.5, ch, Color(0.86, 0.85, 0.82, 0.0), "concrete", true, false, VIS_MID)
			_cyl(Vector3(x, ch - 0.25, z), 0.56, 0.18, BRONZE, "steel", false, false, VIS_DETAIL)
			_cyl(Vector3(x, 0.3, z), 0.56, 0.2, BRONZE, "steel", false, false, VIS_DETAIL)
	# the drive-in loop: dark paving + lit kerbs + the island
	_box(Vector3(0, 0.13, (z0 + z1) * 0.5 + 0.5), Vector3(cw - 2.0, 0.03, z1 - z0 - 1.0), Color(0.12, 0.12, 0.13, 0.0), "concrete", false, false, VIS_MID)
	_cyl(Vector3(0, 0.45, (z0 + z1) * 0.5 + 1.5), 3.0, 0.7, STONE, "concrete", true, false, VIS_DETAIL)
	_cyl(Vector3(0, 1.1, (z0 + z1) * 0.5 + 1.5), 2.6, 0.7, GREEN, "concrete", false, false, VIS_DETAIL)
	_cyl(Vector3(0, 0.82, (z0 + z1) * 0.5 + 1.5), 3.04, 0.06, CYAN, "neon", false, false, VIS_DETAIL)
	_box(Vector3(0, 2.6, z0 + 0.4), Vector3(8.0, 1.0, 0.2), Color(0.75, 0.9, 1.0), "neon", false, false, VIS_DETAIL)   # "VALET" bar
	_rec("valet_canopy", -1, ch, ch + 0.9, cw, z1 - z0)

## ARCADE: shops behind a colonnade — the shop fronts set 4 m back under the building's first floors, pillars on the
## outline, a warm lit shop window + a holo sign per bay
func _base_arcade(t: Dictionary, bh: float, col: Color) -> void:
	var hw: float = t.w * 0.5; var hd: float = t.d * 0.5
	var back := 4.0
	var pen := POLICE_PEN if _civic == "police" else 0.0       # (d7c-hall-1115) the Police HQ: a bullpen strip behind glass
	var inner := Vector3(t.w - 2.0, bh - 0.7, t.d - back - 1.0 - pen)
	_box(Vector3(0, inner.y * 0.5, -back * 0.5 + 0.5 - 0.5 - pen * 0.5), inner, Color(0.2, 0.2, 0.22, 0.0), "concrete", true, false, VIS_MID)
	_podium(t, bh)
	var bays := maxi(int(t.w / 5.0), 3)
	var bw: float = t.w / bays
	var fz := hd - back
	if _civic == "police":
		_police_bays(t, bh, bays, bw, fz, pen)
	for i in (bays if _civic != "police" else 0):
		var x: float = -hw + bw * (i + 0.5)
		var shop: Color = [WARM, Color(0.75, 0.9, 1.0), Color(1.0, 0.6, 0.85), Color(0.7, 1.0, 0.8)][_rng.randi() % 4]
		_box(Vector3(x, 2.0, fz + 0.06), Vector3(bw - 1.0, 3.4, 0.08), shop, "neon", false, false, VIS_DETAIL)
		var card: Array = HoloBoard.CARDS[4 + _rng.randi() % (HoloBoard.CARDS.size() - 6)]     # a shop's card (past the canon headliners, not Aurelion's two)
		var slot_i: int = HoloBoard.slot(card[0], card[1], card[2])
		_cards.append(card[0])
		_box(Vector3(x, 4.6, fz + 0.45), Vector3(bw - 1.2, 1.1, 0.5), HoloBoard.color([CYAN, PINK, WARM][_rng.randi() % 3], slot_i), "holobox", false, false, VIS_DETAIL)
	for i in bays + 1:
		var x: float = -hw + 0.45 + (t.w - 0.9) * float(i) / bays
		_cyl(Vector3(x, (bh - 0.7) * 0.5, hd - 0.45), 0.42, bh - 0.7, STONE, "concrete", true, false, VIS_MID)
	var cw := maxf(float(t.ch), float(t.rad))                   # (tallcore2-1112, holes H2) the soffit stays inside a chamfered/round outline:
	_box(Vector3(0, bh - 0.9, hd - back * 0.5), Vector3(t.w - 0.4 - cw * 2.0, 0.06, back - 0.4), WARM, "neon", false, false, VIS_DETAIL)   # soffit (a full-width strip stuck out past the cut corners under no podium — 3 × 3 m of lit 'floor' 7.5 m up)
	_box(Vector3(0, 0.14, hd - back * 0.5), Vector3(t.w, 0.04, back), Color(0.62, 0.6, 0.57, 0.0), "concrete", false, false, VIS_DETAIL)

## (d7c-hall-1115, Zeke 11-14 22:41–22:44 in VR: the Police HQ had "NEON DUMPLING / STEAM FRIED / FORT CAFE" shop signs — "this is
## supposed to be a police station" — and wants police + detective CUBICLES inside, its own police look) the POLICE BAYS: behind
## the colonnade a glass front (solid) onto a POLICE_PEN-deep bullpen — two cubicles a bay (desk, chair, a lit screen, fabric
## partitions: ONE module, repeated), a cool ceiling strip — and a police card over each bay (front desk, detectives, patrol,
## records, dispatch); glass end caps close the strip. Not enterable yet (like every kit lobby): you see it through the glass.
const POLICE_PEN := 3.5
## (3 cards, repeated: the hologram atlas has 32 slots and the city used 29 — a 6-card set pushed the SKY LOBBY + an AURELION
## board off it, both silently showing card 0; HoloBoard.refused now counts that, unit/roofgap RG4 keeps it empty)
## (d7c-look-1115, Zeke 11-15) every police card carries the B emblem (the shield crest) as its picture — same 3 titles ⇒ same 3
## atlas slots. ONE-FILE SWAP: assets/police/emblem_police.png (= city_tallcore.gd EMBLEM_POLICE)
const POLICE_EMBLEM := "res://assets/police/emblem_police.png"
const POLICE_CARDS := [["LUMEN POLICE", "FRONT DESK · 24H"], ["DETECTIVE BUREAU", "MAJOR CASES"], ["PATROL · DISPATCH", "SKY PATROL"]]
const POLICE_BLUE := Color(0.15, 0.4, 1.0)
const POLICE_FABRIC := Color(0.22, 0.27, 0.36, 0.0)
func _police_bays(t: Dictionary, bh: float, bays: int, bw: float, fz: float, pen: float) -> void:
	var hw: float = t.w * 0.5
	var z0 := fz - pen                                         # the bullpen: z0 … fz (tower frame), x ±(hw − 1)
	for i in bays:
		var x: float = -hw + bw * (i + 0.5)
		_box(Vector3(x, 1.85, fz + 0.06), Vector3(bw - 1.0, 3.5, 0.08), Color(0.7, 0.82, 0.92), "glass", true, false, VIS_DETAIL)   # the glass front
		if i == bays / 2:                                      # the FRONT DESK bay: a long counter + the duty officer's screens
			_box(Vector3(x, 0.55, fz - 1.4), Vector3(bw - 1.6, 1.1, 0.8), Color(0.82, 0.84, 0.88, 0.0), "concrete", true, false, VIS_DETAIL)
			_box(Vector3(x, 1.12, fz - 1.4), Vector3(bw - 1.5, 0.05, 0.9), POLICE_BLUE, "neon", false, false, VIS_DETAIL)
		else:
			for sx in [-1.0, 1.0]:
				_cubicle(Vector3(x + sx * bw * 0.24, 0.12, z0 + 1.0))
		_box(Vector3(x, bh - 1.05, (z0 + fz) * 0.5), Vector3(bw - 1.4, 0.06, 0.4), Color(0.85, 0.92, 1.0), "neon", false, false, VIS_DETAIL)   # cool ceiling strip
		var card: Array = POLICE_CARDS[i % POLICE_CARDS.size()]
		var slot_i: int = HoloBoard.slot(card[0], card[1], POLICE_EMBLEM)
		_cards.append(card[0])
		_box(Vector3(x, 4.6, fz + 0.45), Vector3(bw - 1.2, 1.1, 0.5), HoloBoard.color(POLICE_BLUE if i % 2 == 0 else Color(0.85, 0.92, 1.0), slot_i), "holobox", false, false, VIS_DETAIL)
	for sx in [-1.0, 1.0]:                                     # the strip's end caps (glass)
		_box(Vector3(sx * (hw - 1.0), 1.85, (z0 + fz) * 0.5), Vector3(0.08, 3.5, pen), Color(0.7, 0.82, 0.92), "glass", true, false, VIS_DETAIL)

## one police/detective CUBICLE (made once, repeated): feet-centre c (tower frame), facing +Z (the glass): a desk, a chair, a lit
## screen, fabric partitions behind + both sides
func _cubicle(c: Vector3) -> void:
	_box(c + Vector3(0, 0.37, 0.3), Vector3(1.5, 0.74, 0.7), Color(0.55, 0.5, 0.44, 0.0), "concrete", true, false, VIS_DETAIL)          # desk
	_box(c + Vector3(0, 0.98, 0.15), Vector3(0.6, 0.4, 0.05), Color(0.55, 0.75, 1.0), "neon", false, false, VIS_DETAIL)                 # screen
	_box(c + Vector3(0, 0.25, 1.05), Vector3(0.5, 0.5, 0.5), Color(0.12, 0.12, 0.14, 0.0), "concrete", true, false, VIS_DETAIL)         # chair
	_box(c + Vector3(0, 0.7, -0.1), Vector3(1.8, 1.4, 0.06), POLICE_FABRIC, "concrete", true, false, VIS_DETAIL)                        # back panel
	for sx in [-1.0, 1.0]:
		_box(c + Vector3(sx * 0.9, 0.7, 0.55), Vector3(0.06, 1.4, 1.3), POLICE_FABRIC, "concrete", true, false, VIS_DETAIL)            # side panels

## Aurelion's real vertical FINS (0.5 m deep, every ~3 m along the outline) up a curtain-wall tier — the box/steel batch every
## tower already has (no extra draw); drawn to VIS_MID (past it the shader's mullions carry the facade)
func _fins(t: Dictionary, y0: float, y1: float, cuts := []) -> void:
	var r := ring(t.w, t.d, t.ch, t.rad)
	var h := y1 - y0 - 0.1
	for i in r.size():
		var a: Vector2 = r[i]; var b: Vector2 = r[(i + 1) % r.size()]
		var L := a.distance_to(b)
		var n := int(floor(L / 3.0))
		if n < 1: continue
		var dir := (b - a) / L; var nrm := Vector2(dir.y, -dir.x)
		var yaw := atan2(dir.x, dir.y)
		for k in n:
			var p := a + dir * (L * (k + 0.5) / n) + nrm * 0.25
			var spans := [[y0 + 0.05, y0 + 0.05 + h]]
			for c in cuts:                                # (skydoor-1111) a fin in front of an entrance stops above + below its storey
				var m := _in_cut(t, c, p, 0.5)
				if absf(m.x) > SkyEntrance.W * 0.5 + 0.4 or absf(m.y) > 0.6: continue
				var lo := float(c.floor) * FH; var hi := lo + FH
				var nx: Array = []
				for sp in spans:
					if sp[1] <= lo or sp[0] >= hi: nx.append(sp); continue
					if sp[0] < lo - 0.1: nx.append([sp[0], lo])
					if sp[1] > hi + 0.1: nx.append([hi, sp[1]])
				spans = nx
			for sp in spans:
				var hh: float = sp[1] - sp[0]
				kit._add("box", "steel", _xf * Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(0.5, hh, 0.12)), Vector3(p.x, sp[0] + hh * 0.5, p.y)), GRAPHITE, false, VIS_MID)

# ---------------------------------------------------------------- SETBACK transition
func _setback(lo: Dictionary, hi: Dictionary, y: float) -> void:
	_prism(lo, y - 0.45, y + 0.05, GRAPHITE, "steel", false, VIS_MID, 1.0 + 0.5 / maxf(lo.w, 1.0))      # the terrace slab
	_prism(lo, y - 0.62, y - 0.45, CYAN, "neon", false, VIS_MID, 1.0 + 0.45 / maxf(lo.w, 1.0))          # lit soffit
	_balustrade(lo, y + 0.05)
	_rec("setback", -1, y - 0.45, y + 0.05, lo.w, lo.d)

# ---------------------------------------------------------------- ROOFS
func _roof(kind: String, t: Dictionary, y: float) -> Dictionary:
	var pads: Array = []
	var top := y
	# every roof: a parapet slab + bronze cap
	_prism(t, y, y + 0.4, GRAPHITE, "steel", false, VIS_MID, 1.0 + 0.3 / maxf(t.w, 1.0))
	y += 0.4
	match kind:
		"crown":
			var h := 0.0
			for i in 3:
				var k := 0.82 - i * 0.18
				var ti := _scaled(t, k)
				_prism(t, y + h, y + h + 4.2, Color(0.12, 0.13, 0.16, 1.0), "bk_facade", true, -1.0, k)     # the tier's own mesh, scaled
				_prism(t, y + h + 4.2, y + h + 4.5, CYAN if i % 2 == 0 else WARM, "neon", false, VIS_MID, k * 1.01)
				_prism_shape(ti, y + h, y + h + 4.5)
				h += 4.5
			var sp := minf(t.w, t.d) * 1.6
			_cyl(Vector3(0, y + h + sp * 0.5, 0), 0.45, sp, Color(0.7, 0.72, 0.75, 0.0), "steel", true, false, VIS_MID)      # (tallcore2-1112, holes H2: spire, collar +
			_cyl(Vector3(0, y + h + sp * 0.12, 0), 1.1, sp * 0.24, Color(0.7, 0.72, 0.75, 0.0), "steel", true, false, VIS_MID)   # beacon solid — their tops were
			_cyl(Vector3(0, y + h + sp + 0.4, 0), 0.45, 0.8, RED, "neon", true, false, -1.0)                                  # landable from a flying car)
			top = y + h + sp + 0.8
		"holopad":
			var dk := 22.0
			_box(Vector3(0, y + 0.9, 0), Vector3(dk, 0.6, dk), GRAPHITE, "steel", true, false, VIS_MID)
			for sx in [-1, 1]:                   # the deck's struts down to the roof
				for sz in [-1, 1]:
					_box(Vector3(sx * dk * 0.3, y + 0.3, sz * dk * 0.3), Vector3(0.8, 0.6, 0.8), BRONZE, "steel", false, false, VIS_DETAIL)
			var py := y + 1.2
			_cyl(Vector3(0, py + 0.02, 0), PAD_R, 0.04, CYAN, "neon", false, false, VIS_MID)
			_cyl(Vector3(0, py + 0.04, 0), PAD_R - 0.5, 0.04, Color(0.08, 0.09, 0.11, 0.0), "steel", false, false, VIS_MID)
			_box(Vector3(-1.6, py + 0.06, 0), Vector3(0.7, 0.02, 5.0), CYAN, "neon", false, false, VIS_DETAIL)    # the "H"
			_box(Vector3(1.6, py + 0.06, 0), Vector3(0.7, 0.02, 5.0), CYAN, "neon", false, false, VIS_DETAIL)
			_box(Vector3(0, py + 0.06, 0), Vector3(2.5, 0.02, 0.7), CYAN, "neon", false, false, VIS_DETAIL)
			for i in 8:                           # edge beacons
				var a := TAU * i / 8.0
				_cyl(Vector3(cos(a) * (dk * 0.5 - 0.5), py + 0.15, sin(a) * (dk * 0.5 - 0.5)), 0.2, 0.3, RED if i % 2 == 0 else CYAN, "neon", false, false, VIS_DETAIL)
			_box(Vector3(0, py + 3.0, -dk * 0.5 + 0.6), Vector3(9.0, 3.0, 0.8), HoloBoard.color(PINK, HoloBoard.slot("SKY PAD", "FLYING CARS · LAND HERE")), "holobox", false, false, VIS_DETAIL)   # the pad's hologram
			pads.append(_xf * Vector3(0, py, 0))
			top = py + 4.5
		"garden":
			_balustrade(t, y)
			var gi := 2.0
			_box(Vector3(0, y + 0.15, 0), Vector3(t.w - gi * 2.0, 0.3, t.d - gi * 2.0), Color(0.3, 0.27, 0.22, 0.0), "concrete", true, false, VIS_MID)
			_box(Vector3(0, y + 0.31, t.d * 0.18), Vector3(t.w * 0.4, 0.04, t.d * 0.2), Color(0.1, 0.3, 0.4, 0.0), "steel", false, false, VIS_DETAIL)   # pool
			for i in 7:
				var p := Vector3(_rng.randf_range(-t.w * 0.32, t.w * 0.32), 0, _rng.randf_range(-t.d * 0.32, -t.d * 0.02))
				_cyl(p + Vector3(0, y + 0.8, 0), 0.9, 1.0, STONE, "concrete", true, false, VIS_DETAIL)        # planter (solid: holes H2)
				_cyl(p + Vector3(0, y + 1.9, 0), 0.12, 1.4, Color(0.3, 0.22, 0.15, 0.0), "concrete", false, false, VIS_DETAIL)
				_cyl(p + Vector3(0, y + 3.2, 0), 1.3, 1.6, GREEN, "concrete", true, false, VIS_DETAIL)   # (tallcore-1112, holes H2: solid)
			for x in [-t.w * 0.25, 0.0, t.w * 0.25]:      # a pergola
				_box(Vector3(x, y + 3.0, t.d * 0.3), Vector3(0.25, 0.25, t.d * 0.2), BRONZE, "steel", false, false, VIS_DETAIL)
			_box(Vector3(0, y + 0.35, -t.d * 0.4 + 1.0), Vector3(t.w * 0.5, 0.05, 0.12), WARM, "neon", false, false, VIS_DETAIL)
			var wp: Vector3 = PARTS.scifi_wall_panel.size        # (kitdrip2-1109) the garden's back wall: two sci-fi panels behind the planters
			for sx in [-1.0, 1.0]:
				part("scifi_wall_panel", Vector3(sx * (wp.x * 0.5 + 0.1), y, -t.d * 0.5 + 0.6 + wp.z * 0.5))
			top = y + maxf(4.0, wp.y)
		"antenna":
			var mh := maxf(t.w, t.d) * 2.2
			var r := 1.6
			var legs := [Vector3(r, 0, 0), Vector3(-r * 0.5, 0, r * 0.866), Vector3(-r * 0.5, 0, -r * 0.866)]
			for L in legs:
				kit._add("box", "steel", _xf * _beam_xf(Vector3(0, y, 0) + L, Vector3(0, y + mh, 0) + L * 0.25, 0.25), Color(0.7, 0.72, 0.75, 0.0), false, VIS_MID)
			var k := 0
			while k < 6:
				var hy := y + mh * (k + 1) / 7.0
				_cyl(Vector3(0, hy, 0), r * (1.0 - 0.75 * (k + 1) / 7.0) + 0.1, 0.15, Color(0.7, 0.72, 0.75, 0.0), "steel", true, false, VIS_DETAIL)   # mast ring (solid: holes H2)
				_cyl(Vector3(r * 0.4, hy + 0.3, 0), 0.15, 0.3, RED, "neon", false, false, VIS_MID)
				k += 1
			_cyl(Vector3(0, y + mh + 0.5, 0), 0.4, 1.0, RED, "neon", true, false, -1.0)   # beacon (solid: holes H2)
			_cyl(Vector3(t.w * 0.25, y + 2.0, 0), 1.6, 0.25, Color(0.85, 0.86, 0.88, 0.0), "steel", true, false, VIS_DETAIL)   # dish (solid: holes H2)
			_box(Vector3(-t.w * 0.25, y + 1.2, t.d * 0.2), Vector3(4.0, 2.4, 3.0), Color(0.3, 0.31, 0.33, 0.0), "steel", true, false, VIS_DETAIL)   # plant room
			top = y + mh + 1.0
		"terrace":
			_balustrade(t, y)
			var tp := _scaled(t, 0.58)
			_prism(t, y, y + FH * 2.0, Color(0.12, 0.13, 0.16, 1.0), "bk_facade", true, -1.0, 0.58)      # the tier's own mesh, scaled
			_prism(t, y + FH * 2.0, y + FH * 2.0 + 0.5, GRAPHITE, "steel", false, VIS_MID, 0.58 * 1.12)
			_prism(t, y + FH * 2.0 - 0.1, y + FH * 2.0, WARM, "neon", false, VIS_DETAIL, 0.58 * 1.1)
			_prism_shape(tp, y, y + FH * 2.0 + 0.5)
			var ws: Vector3 = PARTS.scifi_window_strip.size     # (kitdrip2-1109) the penthouse's arched window band, on its front face — the
			part("scifi_window_strip", Vector3(0, y + FH + 0.9, t.d * 0.29 + ws.z * 0.5))   # UPPER storey (the deck's parasols hid it at 1.2 m)
			for i in 4:                          # loungers + parasols on the deck in front
				var x: float = -t.w * 0.3 + i * t.w * 0.2
				_box(Vector3(x, y + 0.35, t.d * 0.38), Vector3(0.8, 0.3, 2.0), Color(0.9, 0.9, 0.88, 0.0), "concrete", false, false, VIS_DETAIL)
				_cyl(Vector3(x + 0.8, y + 2.4, t.d * 0.38), 1.3, 0.12, [PINK, CYAN][i % 2], "neon", true, false, VIS_DETAIL)   # (solid: holes H2)
				_cyl(Vector3(x + 0.8, y + 1.2, t.d * 0.38), 0.05, 2.4, BRONZE, "steel", false, false, VIS_DETAIL)
			top = y + FH * 2.0 + 0.5
	_rec("roof_" + kind, -1, y - 0.4, top, t.w, t.d)
	return {"top": top, "pads": pads}

static func _scaled(t: Dictionary, k: float) -> Dictionary:
	return {"f0": t.f0, "f1": t.f1, "inset": t.inset, "w": t.w * k, "d": t.d * k, "ch": t.ch * k, "rad": t.rad * k}

static func _beam_xf(a: Vector3, b: Vector3, th: float) -> Transform3D:
	var d := b - a; var L := d.length(); var z := d / maxf(L, 1e-5)
	var up := Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(z).normalized(); var y := z.cross(x)
	return Transform3D(Basis(x, y, z) * Basis.from_scale(Vector3(th, th, L)), (a + b) * 0.5)

# ---------------------------------------------------------------- SKYWALKS
## attach points at each skywalk floor on the ±X faces (the row's neighbours) + a lit portal on the face; floor n = y n·FH
func _skywalk_points(s: Dictionary, tiers: Array) -> Array:
	var out: Array = []
	for fl in s.skywalk_floors:
		var f := int(fl)
		var t: Dictionary = {}
		for ti in tiers:
			if f >= int(ti.f0) and f < int(ti.f1) - 1: t = ti
		if t.is_empty(): continue
		var y := f * FH
		for side in [1, -1]:
			var lp := Vector3(side * t.w * 0.5, y, 0)
			_box(lp + Vector3(side * 0.3, 1.9, 0), Vector3(0.6, 0.4, 5.0), GRAPHITE, "steel", false, false, VIS_MID)   # lintel
			_box(lp + Vector3(side * 0.3, 1.68, 0), Vector3(0.62, 0.06, 4.6), CYAN, "neon", false, false, VIS_MID)
			for zz in [-2.4, 2.4]: _box(lp + Vector3(side * 0.3, 0.9, zz), Vector3(0.6, 2.2, 0.25), GRAPHITE, "steel", false, false, VIS_MID)
			out.append({"floor": f, "at": _xf * lp, "normal": (_xf.basis * Vector3(side, 0, 0)).normalized(), "side": "e" if side > 0 else "w"})
	return out

## a glass SKYWALK between two attach points that face each other (same floor): deck, glass walls + roof, lit edges, collision
## open_top (lobby5b-1114, DK-112): no glass roof + no roof light strip (Zeke: "anybody flying/swinging can just DROP IN");
## (d7c-street-1115) + the 3.5 m glass walls become framed RAILINGS (posts, handrail, kick rail, glass infill) — one module everywhere
const RAIL_H := 1.15                  ## (d7c-street-1115) an open skywalk's handrail height (IBC guard ≥ 1.07 m)
const RAIL_COL_H := 1.3                ## …its collider (a little over the rail: no body vaults it by walking)
const RAIL_POST := 1.5                 ## …the posts' spacing (≤)
## ramp (d7c-street-1115): the SAME module tilted from pa up/down to pb (a footbridge's approach ramp; the posts stay vertical)
static func skywalk(k, a: Dictionary, b: Dictionary, open_top := false, ramp := false) -> Dictionary:
	var pa: Vector3 = a.at; var pb: Vector3 = b.at
	var d := pb - pa; var L := Vector3(d.x, 0, d.z).length()
	var yaw := atan2(d.x, d.z)
	var bs := Basis(Vector3.UP, yaw)
	var up_bs := bs                                            # (the posts: always vertical)
	var L_flat := L
	if ramp:
		bs = bs * Basis(Vector3.RIGHT, -atan2(pb.y - pa.y, L))
		L = Vector2(L, pb.y - pa.y).length()                   # (the deck's slope length)
	var mid := (pa + pb) * 0.5
	var w := 4.4
	var parts := [[Vector3(0, -0.2, 0), Vector3(w, 0.4, L), GRAPHITE, "steel", true],
		[Vector3(0, 3.5, 0), Vector3(w, 0.1, L), Color(0.55, 0.78, 0.9, 0.22), "bk_glass", true],
		[Vector3(w * 0.5, 1.75, 0), Vector3(0.08, 3.5, L), Color(0.55, 0.78, 0.9, 0.22), "bk_glass", true],
		[Vector3(-w * 0.5, 1.75, 0), Vector3(0.08, 3.5, L), Color(0.55, 0.78, 0.9, 0.22), "bk_glass", true],
		[Vector3(w * 0.5 - 0.1, 0.03, 0), Vector3(0.1, 0.06, L), CYAN, "neon", false],
		[Vector3(-w * 0.5 + 0.1, 0.03, 0), Vector3(0.1, 0.06, L), CYAN, "neon", false],
		[Vector3(0, 3.62, 0), Vector3(0.6, 0.15, L), WARM, "neon", false]]
	if open_top:
		# (d7c-street-1115, Zeke VR 11-14 23:10 "EVERY skywalk gets an OPEN TOP" + 22:43 "glass needs PILLARS/frames — not floating
		# panes") the open walk is a BRIDGE WITH RAILINGS, not a roofless glass box: per side a steel post every ≤ RAIL_POST m, a
		# handrail at RAIL_H, a kick rail, a framed glass infill between them; ONE solid box per side (RAIL_COL_H tall: a body
		# can't step, slide or fall through — unit/street7c_unit ST5 walks into it). Same mesh × materials as before (box ×
		# steel / bk_glass / neon): no new draw. Flying / swinging in: nothing over the deck.
		parts = parts.filter(func(p): return (p[0] as Vector3).y < 0.5)
		for sd in [-1.0, 1.0]:
			var x: float = sd * (w * 0.5 - 0.05)
			parts.append([Vector3(x, 0.62, 0), Vector3(0.03, 0.86, L), Color(0.55, 0.78, 0.9, 0.22), "bk_glass", false])
			parts.append([Vector3(x, RAIL_H - 0.04, 0), Vector3(0.1, 0.08, L), GRAPHITE, "steel", false])
			parts.append([Vector3(x, 0.1, 0), Vector3(0.1, 0.2, L), GRAPHITE, "steel", false])
			var np := int(ceil(L / RAIL_POST)) + 1
			for i in np:
				var z := -L * 0.5 + 0.05 + (L - 0.1) * float(i) / float(np - 1)
				parts.append([Vector3(x, RAIL_H * 0.5, z), Vector3(0.08, RAIL_H, 0.08), GRAPHITE, "steel", false, "post"])
			parts.append([Vector3(x, RAIL_COL_H * 0.5, 0), Vector3(0.1, RAIL_COL_H, L), Color(0, 0, 0, 0), "", true])   # the rail's collider
	for p in parts:
		if p[3] == "":
			k._shape(_bshape(p[1]), Transform3D(bs, mid + bs * p[0])); continue
		k._add("box", p[3], Transform3D((up_bs if p.size() > 5 else bs) * Basis.from_scale(p[1]), mid + bs * p[0]), p[2], false, VIS_MID)
		if p[4]: k._shape(_bshape(p[1]), Transform3D(bs, mid + bs * p[0]))
	return {"len": L_flat, "slope_deg": rad_to_deg(atan2(absf(pb.y - pa.y), L_flat)) if ramp else 0.0, "y": mid.y, "open_top": open_top, "rail_h": RAIL_H if open_top else 3.5, "rail_col_h": RAIL_COL_H if open_top else 3.5, "w": w, "dy": absf(pa.y - pb.y), "facing": (a.normal as Vector3).dot(b.normal), "lateral": absf((d - (a.normal as Vector3) * d.dot(a.normal)).length())}

# ---------------------------------------------------------------- SKY ENTRANCES (skydoor-1111, DK-69)
## Zeke 11-11: the sky-parking bays need DOORS "so the people who get out of the flying cars can actually enter the building" —
## a 1-storey ENTRANCE MODULE (scripts/kit/sky_entrance.gd, 10 kinds) that drops into any kit facade at any floor:
##   spec.entrances = [{floor, side (quarter of the tower: 0 = the frontage +Z, 1 = +X, 2 = −Z, 3 = −X), u (m along the face,
##   + = the module's +X), kind (a sky_entrance KINDS key or a seed), label}]  → build() cuts that storey (a NOTCHED prism
##   section with the opening left out + the tier's collider split into convex pieces round the module's box) and places
##   the module flush with the face; info.entrances = the modules' infos. Skipped (push_warning) when the floor is in the
##   base or a tier's top storey, the module doesn't fit the face's FLAT part, or it overlaps another on that storey.
## entrance(facade, floor, kind) places a module on ANY facade {at (a point on the face at the building's ground), normal
## (outward)} at storey `floor` — the host must leave cut() open (kit towers: list it in spec.entrances instead).
## at_bay(k, attach, kind): a SKY BAY's attach point {pos (the face point at the deck's top), facing (outward)} → the module
## flush with the face, its floor on the deck's (+2 cm), so stepping off the deck walks straight through the door.

## the face frame of tier t's side: [origin (on the face, 2-D x/z), tangent (module +X), normal (out)]
static func _cut_frame(t: Dictionary, side: int, u: float) -> Array:
	var th := PI * 0.5 * side
	var n2 := Vector2(sin(th), cos(th)); var t2 := Vector2(cos(th), -sin(th))
	var half: float = (float(t.d) if posmod(side, 2) == 0 else float(t.w)) * 0.5
	return [n2 * half + t2 * u, t2, n2]

## a point (tier-local x/z) in the module frame of cut c: (x along the face, z out of it)
static func _in_cut(t: Dictionary, c: Dictionary, p: Vector2, _pad := 0.0) -> Vector2:
	var fr := _cut_frame(t, int(c.side), float(c.u))
	var d: Vector2 = p - fr[0]
	return Vector2(d.dot(fr[1]), d.dot(fr[2]))

## the flat part of a side's face (half-width) — a module needs |u| + W/2 inside it
static func flat_half(t: Dictionary, side: int) -> float:
	var half: float = (float(t.w) if posmod(side, 2) == 0 else float(t.d)) * 0.5
	return half - maxf(float(t.ch), float(t.rad))

## spec.entrances → {tier index: [cut]} (validated; see above)
func _entrance_cuts(s: Dictionary, tiers: Array) -> Dictionary:
	var out := {}
	for e in s.get("entrances", []):
		var f := int(e.get("floor", 0)); var side := posmod(int(e.get("side", 0)), 4); var u := float(e.get("u", 0.0))
		var ti := -1
		for i in tiers.size():
			if f >= int(tiers[i].f0) and f < int(tiers[i].f1) - 1: ti = i
		if ti < 0: push_warning("[bkit] entrance @%d: not a shaft storey with one above it" % f); continue
		var t: Dictionary = tiers[ti]
		var depth_ok := (float(t.w) if posmod(side, 2) == 1 else float(t.d)) >= SkyEntrance.DEPTH + 4.0
		if absf(u) + SkyEntrance.W * 0.5 > flat_half(t, side) + 0.001 or not depth_ok:
			push_warning("[bkit] entrance @%d side %d u %.1f: doesn't fit the face's flat part" % [f, side, u]); continue
		var clash := false
		for o in out.get(ti, []):
			if int(o.floor) == f and int(o.side) == side and absf(float(o.u) - u) < SkyEntrance.W: clash = true
			if int(o.floor) == f and int(o.side) != side: clash = clash or not _cuts_apart(t, o, {"side": side, "u": u})
		if clash: push_warning("[bkit] entrance @%d side %d: overlaps another" % [f, side]); continue
		if not out.has(ti): out[ti] = []
		out[ti].append({"floor": f, "side": side, "u": u, "kind": e.get("kind", "glass"), "label": str(e.get("label", "")), "module": bool(e.get("module", true))})
	return out

## two cuts on different sides of one storey don't touch (their module boxes, 0.5 m apart)
static func _cuts_apart(t: Dictionary, a: Dictionary, b: Dictionary) -> bool:
	var ra := _cut_rect(t, a); var rb := _cut_rect(t, b)
	return not ra.grow(0.5).intersects(rb)

static func _cut_rect(t: Dictionary, c: Dictionary) -> Rect2:
	var fr := _cut_frame(t, int(c.side), float(c.u))
	var o: Vector2 = fr[0]; var tx: Vector2 = fr[1]; var nz: Vector2 = fr[2]
	var r := Rect2(o, Vector2.ZERO)
	for p in [o + tx * SkyEntrance.W * 0.5, o - tx * SkyEntrance.W * 0.5, o + tx * SkyEntrance.W * 0.5 - nz * SkyEntrance.DEPTH, o - tx * SkyEntrance.W * 0.5 - nz * SkyEntrance.DEPTH]:
		r = r.expand(p)
	return r

## the 1-storey shaft section of tier t with the openings of `cuts` (one storey's) left out: unit height, the same UVs as
## prism() (UV.x = the uncut perimeter coordinate, so its windows line up with the storeys above + below), no cap
func _prism_cut_key(t: Dictionary, cuts: Array) -> String:
	var cs: Array = []
	for c in cuts: cs.append("%d:%.2f" % [int(c.side), float(c.u)])
	var key := "bk_prismcut_%.2f_%.2f_%.2f_%.2f_%s" % [t.w, t.d, t.ch, t.rad, ",".join(cs)]
	if Kit._meshes.has(key): return key
	var r := ring(t.w, t.d, t.ch, t.rad)
	var n := r.size()
	var en: Array = []
	for i in n:
		var e: Vector2 = r[(i + 1) % n] - r[i]
		en.append(Vector2(e.y, -e.x).normalized())
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u := 0.0
	var hw := SkyEntrance.W * 0.5
	for i in n:
		var a: Vector2 = r[i]; var b: Vector2 = r[(i + 1) % n]
		var L := a.distance_to(b)
		var na: Vector2 = en[i]; var nb: Vector2 = en[i]
		var prev: Vector2 = en[(i - 1 + n) % n]; var nxt: Vector2 = en[(i + 1) % n]
		if t.rad > 0.01 and prev.dot(en[i]) > 0.8: na = (prev + en[i]).normalized()
		if t.rad > 0.01 and nxt.dot(en[i]) > 0.8: nb = (nxt + en[i]).normalized()
		var ts := [0.0, 1.0]
		for c in cuts:                                    # split the edge where an opening starts / ends on it
			var ma := _in_cut(t, c, a); var mb := _in_cut(t, c, b)
			if absf(ma.y) > 0.02 or absf(mb.y) > 0.02: continue
			for xx in [-hw, hw]:
				if (ma.x - xx) * (mb.x - xx) < 0.0: ts.append((xx - ma.x) / (mb.x - ma.x))
		ts.sort()
		var out := Vector3(en[i].x, 0, en[i].y)
		for j in ts.size() - 1:
			var t0: float = ts[j]; var t1: float = ts[j + 1]
			if t1 - t0 < 1e-5: continue
			var pa := a.lerp(b, t0); var pb := a.lerp(b, t1)
			var mid := (pa + pb) * 0.5
			var skip := false
			for c in cuts:
				var mm := _in_cut(t, c, mid)
				if absf(mm.y) < 0.05 and absf(mm.x) < hw: skip = true
			if skip: continue
			var qa := na.lerp(nb, t0).normalized(); var qb := na.lerp(nb, t1).normalized()
			var ua := u + L * t0; var ub := u + L * t1
			var v := [[Vector3(pa.x, 0, pa.y), qa, ua, 0.0], [Vector3(pb.x, 0, pb.y), qb, ub, 0.0], [Vector3(pa.x, 1, pa.y), qa, ua, 1.0], [Vector3(pb.x, 1, pb.y), qb, ub, 1.0]]
			for tri in [[v[0], v[2], v[1]], [v[1], v[2], v[3]]]:
				var g: Vector3 = (tri[1][0] - tri[0][0]).cross(tri[2][0] - tri[0][0])
				if g.dot(out) > 0.0: tri = [tri[0], tri[2], tri[1]]
				for p in tri:
					st.set_normal(Vector3(p[1].x, 0, p[1].y)); st.set_uv(Vector2(p[2], p[3])); st.add_vertex(p[0])
		u += L
	Kit._meshes[key] = st.commit()
	return key

## a convex 2-D polygon clipped to the half-plane p·nrm <= c (Sutherland–Hodgman, one plane)
static func _clip(poly: PackedVector2Array, nrm: Vector2, c: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in n:
		var a: Vector2 = poly[i]; var b: Vector2 = poly[(i + 1) % n]
		var da := a.dot(nrm) - c; var db := b.dot(nrm) - c
		if da <= 0.0: out.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0): out.append(a.lerp(b, da / (da - db)))
	return out

## the convex pieces of tier t's outline with the module boxes of `cuts` taken out (each cut → behind it + either side of it)
static func cut_pieces(t: Dictionary, cuts: Array) -> Array:
	var pieces: Array = [ring(t.w, t.d, t.ch, t.rad)]
	var hw := SkyEntrance.W * 0.5
	for c in cuts:
		var fr := _cut_frame(t, int(c.side), float(c.u))
		var o: Vector2 = fr[0]; var tx: Vector2 = fr[1]; var nz: Vector2 = fr[2]
		var back := o.dot(nz) - SkyEntrance.DEPTH
		var nx: Array = []
		for pc in pieces:
			for q in [_clip(pc, nz, back), _clip(_clip(pc, -nz, -back), tx, o.dot(tx) - hw), _clip(_clip(pc, -nz, -back), -tx, -(o.dot(tx) + hw))]:
				if (q as PackedVector2Array).size() >= 3 and _area(q) > 0.01: nx.append(q)
		pieces = nx
	return pieces

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size(): a += p[i].cross(p[(i + 1) % p.size()])
	return absf(a) * 0.5

## tier t's collider with its entrance storeys cut: full prisms between them, convex pieces round each module box
func _prism_shape_cut(t: Dictionary, cuts: Array) -> void:
	var fl := int(t.f0)
	var floors: Array = []
	for c in cuts: if not (int(c.floor) in floors): floors.append(int(c.floor))
	floors.sort()
	for e in floors:
		if e > fl: _prism_shape(t, fl * FH, e * FH)
		for q in cut_pieces(t, cuts.filter(func(c): return int(c.floor) == e)):
			var s := ConvexPolygonShape3D.new(); var pts := PackedVector3Array()
			for p in q: pts.append(Vector3(p.x, e * FH, p.y)); pts.append(Vector3(p.x, (e + 1) * FH, p.y))
			s.points = pts
			kit._shape(s, _xf)
		fl = e + 1
	if int(t.f1) > fl: _prism_shape(t, fl * FH, float(t.f1) * FH)

## place cut c's module on tier t (tower frame → kit space)
func _place_entrance(t: Dictionary, c: Dictionary) -> Dictionary:
	var fr := _cut_frame(t, int(c.side), float(c.u))
	var o: Vector2 = fr[0]
	var mxf := Transform3D(Basis(Vector3.UP, PI * 0.5 * int(c.side)), Vector3(o.x, float(c.floor) * FH, o.y))
	var info := SkyEntrance.build(kit, _xf * mxf, c.kind, c.label)
	info["floor"] = c.floor; info["side"] = c.side; info["u"] = c.u; info["module"] = true
	return info

## cut c with no module (spec module:false — a caller places one itself, e.g. at_bay): {floor, side, u, at, normal, module: false}
func _cut_info(t: Dictionary, c: Dictionary) -> Dictionary:
	var fr := _cut_frame(t, int(c.side), float(c.u))
	var o: Vector2 = fr[0]
	return {"floor": c.floor, "side": c.side, "u": c.u, "module": false, "at": _xf * Vector3(o.x, float(c.floor) * FH, o.y),
		"normal": (_xf.basis * Vector3(fr[2].x, 0, fr[2].y)).normalized()}

## one shaft piece (a prism run or a notched storey, tier-local xf) of the facade: a kit batch — or, while block() is merging
## (rbsky-1112), kept in _shaft_merge to become ONE mesh
var _shaft_merge = null
func _facade_piece(key: String, local: Transform3D, col: Color) -> void:
	if _shaft_merge != null: (_shaft_merge as Array).append([key, local]); return
	kit._add(key, "bk_facade", _xf * local, col, true, -1.0)

## (rbsky-1112) the pieces of _shaft_merge as ONE ArrayMesh (registered in Kit._meshes) → its key. The facade shader reads floors
## from WORLD y, bays from UV.x and its seed from the instance origin, so the merged shaft looks exactly like its pieces did
## (the gallery's entrance-row block was 3 facade draws: its notched storeys 0 + 1 and the plain storey above → 1)
static func _merged_mesh(pieces: Array) -> String:
	var parts: Array = []
	for pc in pieces: parts.append("%s@%s" % [pc[0], pc[1]])
	var key := "bk_merged_%d" % hash("|".join(parts))
	if Kit._meshes.has(key): return key
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for pc in pieces: st.append_from(Kit.mesh(str(pc[0])), 0, pc[1])
	Kit._meshes[key] = st.commit()
	return key

## a plain HOST BLOCK (no base, no roof furniture): a w × d shaft of `floors` storeys from the ground with the kit's facade, a
## parapet, and entrances (spec.entrances rules) — the gallery's entrance row + bay demo stand in one. → {entrances, top_y, xf, tiers}
func block(w: float, d: float, floors: int, at: Vector3, face: int, entrances: Array, facade_kind := "curtain") -> Dictionary:
	_xf = Transform3D(Basis(Vector3.UP, PI * 0.5 * face), at)
	_pieces = []; _doors = []; _parts = []; _entr = []
	var t := {"f0": 0, "f1": floors, "inset": 0.0, "w": w, "d": d, "ch": 0.0, "rad": 0.0}
	var s := {"facade": facade_kind, "entrances": entrances}
	var fcol: Color = FRAME[facade_kind]
	var col := Color(fcol.r, fcol.g, fcol.b, FACADES[facade_kind])
	var ents := _entrance_cuts(s, [t])
	_shaft_merge = []                                  # (rbsky-1112) the shaft's pieces → ONE facade draw
	_shaft_tier(t, 0, col, s, ents.get(0, []))
	var sp: Array = _shaft_merge; _shaft_merge = null
	if not sp.is_empty(): kit._add(_merged_mesh(sp), "bk_facade", _xf, col, true, -1.0)
	var top := floors * FH
	_box(Vector3(0, top + 0.3, 0), Vector3(w + 0.3, 0.6, d + 0.3), GRAPHITE, "steel", false, false, VIS_MID)     # the parapet (a box: a block
	_box(Vector3(0, top + 0.64, 0), Vector3(w + 0.36, 0.08, d + 0.36), BRONZE, "steel", false, false, VIS_MID)  #  is a rectangle — no prism batch)
	return {"entrances": _entr, "top_y": top + 0.68, "xf": _xf, "tiers": [t], "pieces": _pieces}

## a built kit tower's facade on `side` at storey `floor` (its tier's face): {at (on the face, at the tower's ground), normal}
static func facade(info: Dictionary, side: int, floor: int, u := 0.0) -> Dictionary:
	var t: Dictionary = info.tiers.back()
	for ti in info.tiers:
		if floor >= int(ti.f0) and floor < int(ti.f1): t = ti
	var fr := _cut_frame(t, side, u)
	var o: Vector2 = fr[0]
	var xf: Transform3D = info.xf
	return {"at": xf * Vector3(o.x, 0, o.y), "normal": (xf.basis * Vector3(fr[2].x, 0, fr[2].y)).normalized()}

## a module on any facade {at, normal} at storey `floor` (y = at.y + floor·FH) → its info (the host must leave cut() open)
func entrance(fac: Dictionary, floor: int, kind = "glass", label := "") -> Dictionary:
	var at: Vector3 = fac.at; var n: Vector3 = fac.normal
	var xf := Transform3D(Basis(Vector3.UP, atan2(n.x, n.z)), at + Vector3(0, floor * FH, 0))
	var info := SkyEntrance.build(kit, xf, kind, label)
	info["floor"] = floor
	return info

## a SKY BAY's attach point → a module flush with the face, its floor on the deck (see above). attach = {pos, facing}
## (+ optional "floor_y": the deck top if pos.y isn't). k = a city_kit. → the module's info + "deck_y"
static func at_bay(k, attach: Dictionary, kind = "glass", label := "") -> Dictionary:
	var pos: Vector3 = attach.pos; var n: Vector3 = attach.facing
	n = Vector3(n.x, 0, n.z).normalized()
	var y: float = float(attach.get("floor_y", pos.y))
	var xf := Transform3D(Basis(Vector3.UP, atan2(n.x, n.z)), Vector3(pos.x, y, pos.z))
	var info := SkyEntrance.build(k, xf, kind, label)
	info["deck_y"] = y
	return info
