class_name PosePack
## Compact pose packets (load test 10-23: poses were ~90 % of the server's upload). 56 bytes instead of ~190:
##   t f32 · head pos f32×3 · head quat i16×4 · per hand: pos rel. head i16×3 (mm) + quat i16×4 · curl u8×4
const SIZE := 56
## the farthest a head/prop may be from the world origin (a sanity gate on every pose/prop packet). 300 m until the
## city grew ×8 (Zeke 10-29): its far districts reach ~850 m (+ rooftops). 1200 until the REAL CITIES (10-31,
## destinations.gd): a row at z −2000 (±500), slots to x ±2000, Dubai's 828 m Burj ⇒ ~2.9 km. Floats are ~0.25 mm out there.
const MAX_RANGE := 3600.0
## + an OPTIONAL full-body-tracking block (10-26, fbt.gd): mask u8, then per set bit (FBT_KEYS order) the position rel.
## head i16×3 (mm); the waist adds its yaw i16 (×1e4 rad) + its standing height u16 (mm). Old 56-byte packets still parse.
const FBT_KEYS := ["waist", "l_foot", "r_foot", "l_knee", "r_knee", "chest", "l_elbow", "r_elbow"]

static func _q(b: PackedByteArray, at: int, q: Quaternion) -> void:
	q = q.normalized()
	b.encode_s16(at, int(round(q.x * 32767.0))); b.encode_s16(at + 2, int(round(q.y * 32767.0)))
	b.encode_s16(at + 4, int(round(q.z * 32767.0))); b.encode_s16(at + 6, int(round(q.w * 32767.0)))

static func _uq(b: PackedByteArray, at: int) -> Quaternion:
	var q := Quaternion(b.decode_s16(at) / 32767.0, b.decode_s16(at + 2) / 32767.0, b.decode_s16(at + 4) / 32767.0, b.decode_s16(at + 6) / 32767.0)
	return q.normalized() if q.length() > 0.5 else Quaternion()

## + (10-26) an optional GESTURE byte right after the 56: 0x80 | left id (3 bits) | right id << 3 — older packets have no 0x80 flag
## + (10-30) bit 0x40 of that byte = FLOOR follows: u16 mm, how high the head is above the floor the SENDER's own avatar
##   stands on. Remotes used to ray-cast their own floor down from the head — it landed on the table he leaned over (his
##   body crouched on it for everyone else) or on the ground metres below while he swung (his body stood down there).
static func pack(h: Transform3D, l: Transform3D, r: Transform3D, t: float, curl: Vector4, fbt := {}, gest := [0, 0], floor_h := -1.0) -> PackedByteArray:
	var b := PackedByteArray(); b.resize(SIZE)
	b.encode_float(0, t)
	b.encode_float(4, h.origin.x); b.encode_float(8, h.origin.y); b.encode_float(12, h.origin.z)
	_q(b, 16, h.basis.get_rotation_quaternion())
	var at := 24
	for x in [l, r]:
		var rel: Vector3 = (x.origin - h.origin) * 1000.0
		b.encode_s16(at, int(clamp(rel.x, -32000, 32000))); b.encode_s16(at + 2, int(clamp(rel.y, -32000, 32000))); b.encode_s16(at + 4, int(clamp(rel.z, -32000, 32000)))
		_q(b, at + 6, x.basis.get_rotation_quaternion())
		at += 14
	for i in 4: b[52 + i] = int(clamp(curl[i], 0.0, 1.0) * 255.0)
	# (the gesture byte ALWAYS precedes an FBT block: an 8-key FBT mask can have bit 7 set, which would read as the gesture flag)
	var has_floor := floor_h >= 0.0 and is_finite(floor_h)
	if int(gest[0]) != 0 or int(gest[1]) != 0 or not fbt.is_empty() or has_floor:
		b.append(0x80 | (0x40 if has_floor else 0) | (int(gest[0]) & 7) | ((int(gest[1]) & 7) << 3))
	if has_floor:
		var fb := PackedByteArray(); fb.resize(2); fb.encode_u16(0, int(clamp(floor_h * 1000.0, 0.0, 65535.0))); b.append_array(fb)
	if fbt.is_empty(): return b
	var mask := 0; var extra := PackedByteArray()
	for k in FBT_KEYS.size():
		var key: String = FBT_KEYS[k]
		if not fbt.has(key): continue
		mask |= 1 << k
		var pos: Vector3 = (fbt[key] as Transform3D).origin if fbt[key] is Transform3D else fbt[key]
		var rel: Vector3 = (pos - h.origin) * 1000.0
		var e := PackedByteArray(); e.resize(6)
		e.encode_s16(0, int(clamp(rel.x, -32000, 32000))); e.encode_s16(2, int(clamp(rel.y, -32000, 32000))); e.encode_s16(4, int(clamp(rel.z, -32000, 32000)))
		extra.append_array(e)
		if key == "waist":
			var w: Transform3D = fbt[key]; var f := -w.basis.z
			var e2 := PackedByteArray(); e2.resize(4)
			e2.encode_s16(0, int(round(atan2(-f.x, -f.z) * 10000.0)))
			e2.encode_u16(2, int(clamp(float(fbt.get("waist_rest_h", 0.0)) * 1000.0, 0.0, 3000.0)))
			extra.append_array(e2)
	b.append(mask); b.append_array(extra)
	return b

## [ok, head, left, right, t, curl, fbt, gest, floor_h (−1 = not sent)]
static func unpack(b: PackedByteArray) -> Array:
	if b.size() < SIZE or b.size() > SIZE + 4 + 6 * FBT_KEYS.size() + 4: return [false]   # (mask is one byte: ≤ 8 keys)
	var t := b.decode_float(0)
	var hp := Vector3(b.decode_float(4), b.decode_float(8), b.decode_float(12))
	if not is_finite(t) or not hp.is_finite() or hp.length() > MAX_RANGE: return [false]
	var h := Transform3D(Basis(_uq(b, 16)), hp)
	var hands := []
	var at := 24
	for i in 2:
		var rel := Vector3(b.decode_s16(at), b.decode_s16(at + 2), b.decode_s16(at + 4)) / 1000.0
		hands.append(Transform3D(Basis(_uq(b, at + 6)), hp + rel)); at += 14
	var fbt := {}
	var gest := [0, 0]
	var floor_h := -1.0
	var o := SIZE
	if b.size() > SIZE and (b[SIZE] & 0x80):
		gest = [b[SIZE] & 7, (b[SIZE] >> 3) & 7]; o = SIZE + 1
		if b[SIZE] & 0x40:
			if b.size() < o + 2: return [false]
			floor_h = b.decode_u16(o) / 1000.0; o += 2
	if b.size() > o:
		var mask: int = b[o]; at = o + 1
		for k in FBT_KEYS.size():
			if not (mask & (1 << k)): continue
			if at + 6 > b.size(): return [false]
			var p := hp + Vector3(b.decode_s16(at), b.decode_s16(at + 2), b.decode_s16(at + 4)) / 1000.0; at += 6
			if FBT_KEYS[k] == "waist":
				if at + 4 > b.size(): return [false]
				var yaw := b.decode_s16(at) / 10000.0
				fbt["waist"] = Transform3D(Basis(Vector3.UP, yaw), p); fbt["waist_rest_h"] = b.decode_u16(at + 2) / 1000.0; at += 4
			else: fbt[FBT_KEYS[k]] = p
		if at != b.size(): return [false]
	return [true, h, hands[0], hands[1], t, Vector4(b[52], b[53], b[54], b[55]) / 255.0, fbt, gest, floor_h]
