extends RefCounted
## THE FINISHED SIDEWALK, AS TWO PIECES (d7c-street-1115 — Zeke VR 11-14 22:53: "at the very ENTRANCE (the LUMEN sign) near the
## TEMPLE the sidewalks are still the old unfinished ones ⇒ extend the finished sidewalk module city-wide (modular copy-paste)";
## 11-14 00:40: "you make one sidewalk well and then you just copy and paste it … you make the corner specifically"). Skill
## modular-city-building: ONE straight piece + ONE corner piece, each a mesh made once, laid along every block edge by a rule and
## drawn as ONE MultiMesh per piece (the whole old core = 2 draws, no shadow pass: flat paving casts nothing).
##   STRAIGHT  SEG m along the edge × BAND m deep: the walking band (light stone, a joint every JOINT m, a groove line where the
##             kerb begins), the KERB stone (KERB_W, lighter) flush with the walk's top, and the kerb's FACE down to the road
##   CORNER    BAND × BAND: the same paving, the kerb + face on BOTH street sides (an L), a diagonal joint
## Local frame of a piece: the street edge on +Z (the kerb's face looks +Z), the walk runs along X; y 0 = the paving's top.
## Visual only — the host's own slab colliders stay the ground (the paving sits LIFT m over the slab top: no z-fight, no step).
const SEG := 6.0                       ## a straight piece's length (the old core's 25.5 m edges = corners + 3 pieces + a stretched one)
const BAND := 3.2                      ## the finished band's depth from the street edge inward (a tower covers the rest of a lot)
const KERB_W := 0.32
const JOINT := 1.5
const JOINT_W := 0.035
const FACE_H := 0.16                   ## the kerb face's height (the slab top → the road)
const LIFT := 0.012
const C_WALK := Color(0.66, 0.645, 0.61)
const C_JOINT := Color(0.43, 0.42, 0.4)
const C_KERB := Color(0.78, 0.77, 0.74)
const C_FACE := Color(0.55, 0.54, 0.52)
static var _meshes := {}

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, n := Vector3.UP) -> void:
	for p in [a, b, c, a, c, d]:
		st.set_color(col); st.set_normal(n); st.add_vertex(p)

## a flat rect on top (x0..x1, z0..z1) at height y, facing up (counter-clockwise seen from above = Godot's front face)
static func _top(st: SurfaceTool, x0: float, z0: float, x1: float, z1: float, y: float, col: Color) -> void:
	_quad(st, Vector3(x0, y, z0), Vector3(x0, y, z1), Vector3(x1, y, z1), Vector3(x1, y, z0), col)

static func _mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.roughness = 0.88
	m.cull_mode = BaseMaterial3D.CULL_DISABLED                    # (flat paving + faces: winding-proof; the normals are set per quad)
	m.resource_name = "sidewalk_kit"
	return m

## the STRAIGHT piece (centred on x 0, the street edge at z = BAND * 0.5, the walk's inner edge at z = −BAND * 0.5)
static func straight() -> ArrayMesh:
	if _meshes.has("straight"): return _meshes.straight
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := SEG * 0.5; var zb := BAND * 0.5; var zk := zb - KERB_W
	_top(st, -h, -zb, h, zk - JOINT_W, 0.0, C_WALK)
	_top(st, -h, zk - JOINT_W, h, zk, -0.002, C_JOINT)          # the groove at the kerb's back
	_top(st, -h, zk, h, zb, 0.0, C_KERB)
	var x := -h + JOINT
	while x < h - 0.01:                                           # the joints across the walk (a hair over the paving)
		_top(st, x - JOINT_W * 0.5, -zb, x + JOINT_W * 0.5, zk - JOINT_W, 0.001, C_JOINT)
		x += JOINT
	_quad(st, Vector3(-h, 0, zb), Vector3(h, 0, zb), Vector3(h, -FACE_H, zb), Vector3(-h, -FACE_H, zb), C_FACE, Vector3.BACK)   # the kerb face (+Z)
	st.set_material(_mat())
	_meshes.straight = st.commit()
	return _meshes.straight

## the CORNER piece (centred; street edges on +Z and +X: the kerb + face wrap both)
static func corner() -> ArrayMesh:
	if _meshes.has("corner"): return _meshes.corner
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b := BAND * 0.5; var k := b - KERB_W
	_top(st, -b, -b, k, k, 0.0, C_WALK)
	_top(st, -b, k, b, b, 0.0, C_KERB)                            # the +Z kerb (runs to the corner)
	_top(st, k, -b, b, k, 0.0, C_KERB)                            # the +X kerb
	_top(st, -b, k - JOINT_W, k, k, 0.001, C_JOINT)
	_top(st, k - JOINT_W, -b, k, k, 0.001, C_JOINT)
	_quad(st, Vector3(-b, 0, b), Vector3(b, 0, b), Vector3(b, -FACE_H, b), Vector3(-b, -FACE_H, b), C_FACE, Vector3.BACK)
	_quad(st, Vector3(b, 0, b), Vector3(b, 0, -b), Vector3(b, -FACE_H, -b), Vector3(b, -FACE_H, b), C_FACE, Vector3.RIGHT)
	st.set_material(_mat())
	_meshes.corner = st.commit()
	return _meshes.corner

## the LAYOUT RULE for one rectangular block (centre c (x, z), half size hx × hz, top y): a corner at each of the 4 corners, the
## straights between them (the last one of an edge scaled along X to close the gap exactly). → {straight: [Transform3D], corner: [...]}
static func block(c: Vector2, hx: float, hz: float, y: float) -> Dictionary:
	var out := {"straight": [], "corner": []}
	var b := BAND * 0.5
	# the 4 edges: [outward normal (the street side), half length along, half depth to the edge]
	for e in [[Vector2(0, 1), hx, hz], [Vector2(1, 0), hz, hx], [Vector2(0, -1), hx, hz], [Vector2(-1, 0), hz, hx]]:
		var n: Vector2 = e[0]; var ha: float = e[1]; var hd: float = e[2]
		var along := Vector2(n.y, -n.x)                           # (the piece's +X: X × UP = n's Z, a proper rotation, never a mirror)
		var bas := Basis(Vector3(along.x, 0, along.y), Vector3.UP, Vector3(n.x, 0, n.y))
		var run := 2.0 * (ha - BAND)                              # between the corners
		var cnt := maxi(1, int(floor(run / SEG + 0.001)))
		var seg := run / cnt                                      # (every piece stretched alike: < 1 SEG off, joints stay even-ish)
		for i in cnt:
			var u := -ha + BAND + seg * (float(i) + 0.5)
			var p := c + along * u + n * (hd - b)
			out.straight.append(Transform3D(bas * Basis.from_scale(Vector3(seg / SEG, 1, 1)), Vector3(p.x, y, p.y)))
		# this edge's +along end corner (4 edges ⇒ each corner once): the corner's street sides = +Z (n) and +X (along)
		var pc := c + along * (ha - b) + n * (hd - b)
		out.corner.append(Transform3D(bas, Vector3(pc.x, y, pc.y)))
	return out

## a MultiMesh node for a list of transforms of one piece
static func multimesh(piece: String, xforms: Array, nm: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = straight() if piece == "straight" else corner()
	mm.instance_count = xforms.size()
	for i in xforms.size(): mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.name = nm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
