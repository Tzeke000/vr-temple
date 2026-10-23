class_name PosePack
## Compact pose packets (load test 10-23: poses were ~90 % of the server's upload). 56 bytes instead of ~190:
##   t f32 · head pos f32×3 · head quat i16×4 · per hand: pos rel. head i16×3 (mm) + quat i16×4 · curl u8×4
const SIZE := 56

static func _q(b: PackedByteArray, at: int, q: Quaternion) -> void:
	q = q.normalized()
	b.encode_s16(at, int(round(q.x * 32767.0))); b.encode_s16(at + 2, int(round(q.y * 32767.0)))
	b.encode_s16(at + 4, int(round(q.z * 32767.0))); b.encode_s16(at + 6, int(round(q.w * 32767.0)))

static func _uq(b: PackedByteArray, at: int) -> Quaternion:
	var q := Quaternion(b.decode_s16(at) / 32767.0, b.decode_s16(at + 2) / 32767.0, b.decode_s16(at + 4) / 32767.0, b.decode_s16(at + 6) / 32767.0)
	return q.normalized() if q.length() > 0.5 else Quaternion()

static func pack(h: Transform3D, l: Transform3D, r: Transform3D, t: float, curl: Vector4) -> PackedByteArray:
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
	return b

## [ok, head, left, right, t, curl]
static func unpack(b: PackedByteArray) -> Array:
	if b.size() != SIZE: return [false]
	var t := b.decode_float(0)
	var hp := Vector3(b.decode_float(4), b.decode_float(8), b.decode_float(12))
	if not is_finite(t) or not hp.is_finite() or hp.length() > 300.0: return [false]
	var h := Transform3D(Basis(_uq(b, 16)), hp)
	var hands := []
	var at := 24
	for i in 2:
		var rel := Vector3(b.decode_s16(at), b.decode_s16(at + 2), b.decode_s16(at + 4)) / 1000.0
		hands.append(Transform3D(Basis(_uq(b, at + 6)), hp + rel)); at += 14
	return [true, h, hands[0], hands[1], t, Vector4(b[52], b[53], b[54], b[55]) / 255.0]
