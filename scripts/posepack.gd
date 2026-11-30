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
## (d7a-fbt-1115, PROTO_SCHEMA 2) each FOOT adds its ROTATION + fade weight: toe yaw i16 (×1e4 rad) · pitch i16 (×1e4 rad, + = toes
## down; −32768 = no rotation, e.g. a kick's foot) · weight u8 (255 = tracked, < 255 = fading back to the estimated legs)
const FOOT_EXTRA := 5
const NO_ROT := -32768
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
## + (11-16, w5-netvis, PROTO_SCHEMA 2) a STATE byte ALWAYS follows the gesture byte (+ floor): bits 0-1 = CLIMB (0 none,
##   1 dangle, 2 wall, 3 up — avatar_body.climb_state, so others see my climbing legs), bit 2 = an ICE byte follows, bits 3-7
##   reserved (0; a packet with any set is refused). ICE byte = what my hands hold, drawn on my remote avatar (others never saw my
##   charging icicle / ice ball, only co-op offers): bit 7 set = the two-hand ICE BALL, bits 0-6 its size (×127); clear = one
##   icicle per hand, bits 0-2 the left's size, bits 3-5 the right's (level k ⇒ k/7 of full; 0 = none). Visual only — the
##   throw itself is still server-checked (water_casts), so a forged byte draws a fake icicle and nothing more.
const CLIMBS := ["", "dangle", "wall", "up"]
const ICE_LEVELS := 7

## the ICE byte for [left frac, right frac, ball frac] (0..1 each; 0 = not drawn) → -1 when nothing is held
static func ice_byte(ice: Array) -> int:
	if ice.size() < 3: return -1
	var fb := clampf(float(ice[2]), 0.0, 1.0)
	if fb > 0.0: return 0x80 | clampi(int(ceil(fb * 127.0)), 1, 127)
	var k := [0, 0]
	for i in 2:
		var f := clampf(float(ice[i]), 0.0, 1.0)
		k[i] = clampi(int(ceil(f * ICE_LEVELS)), 1, ICE_LEVELS) if f > 0.0 else 0
	if k[0] == 0 and k[1] == 0: return -1
	return k[0] | (k[1] << 3)

## ICE byte → [left, right, ball] fractions
static func ice_unbyte(v: int) -> Array:
	if v < 0: return [0.0, 0.0, 0.0]
	if v & 0x80: return [0.0, 0.0, (v & 0x7f) / 127.0]
	return [float(v & 7) / ICE_LEVELS, float((v >> 3) & 7) / ICE_LEVELS, 0.0]

## the bytes the state block at `o` (right after the gesture byte + floor) takes: 1, or 2 with an ice byte; −1 = cut short
static func _state_len(b: PackedByteArray, o: int) -> int:
	if b.size() <= o: return -1
	return 1 + (1 if (b[o] & 4) else 0)

static func pack(h: Transform3D, l: Transform3D, r: Transform3D, t: float, curl: Vector4, fbt := {}, gest := [0, 0], floor_h := -1.0,
		climb := "", ice := []) -> PackedByteArray:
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
	var ci := maxi(CLIMBS.find(climb), 0); var ib := ice_byte(ice)
	if int(gest[0]) != 0 or int(gest[1]) != 0 or not fbt.is_empty() or has_floor or ci != 0 or ib >= 0:
		b.append(0x80 | (0x40 if has_floor else 0) | (int(gest[0]) & 7) | ((int(gest[1]) & 7) << 3))
		if has_floor:
			var fb := PackedByteArray(); fb.resize(2); fb.encode_u16(0, int(clamp(floor_h * 1000.0, 0.0, 65535.0))); b.append_array(fb)
		b.append(ci | (4 if ib >= 0 else 0))                          # (schema 2) the STATE byte — always, after the gesture byte
		if ib >= 0: b.append(ib)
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
		elif key == "l_foot" or key == "r_foot":
			var e3 := PackedByteArray(); e3.resize(FOOT_EXTRA)
			var rot = fbt.get(key + "_rot")
			if rot is Vector2:
				e3.encode_s16(0, int(round(wrapf(rot.x, -PI, PI) * 10000.0))); e3.encode_s16(2, int(round(clampf(rot.y, -PI * 0.5, PI * 0.5) * 10000.0)))
			else:
				e3.encode_s16(0, 0); e3.encode_s16(2, NO_ROT)
			e3[4] = int(clamp(float(fbt.get(key + "_w", 1.0)), 0.0, 1.0) * 255.0)
			extra.append_array(e3)
	b.append(mask); b.append_array(extra)
	return b

## [ok, head, left, right, t, curl, fbt, gest, floor_h (−1 = not sent), climb ("" | dangle | wall | up), ice [l, r, ball]]
static func unpack(b: PackedByteArray) -> Array:
	if b.size() < SIZE or b.size() > SIZE + 6 + 6 * FBT_KEYS.size() + 4 + 2 * FOOT_EXTRA: return [false]   # (gest 1 + floor 2 + state ≤ 2 + mask 1; 2 feet × FOOT_EXTRA)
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
	var climb := ""; var ice := [0.0, 0.0, 0.0]
	var o := SIZE
	if b.size() > SIZE and (b[SIZE] & 0x80):
		gest = [b[SIZE] & 7, (b[SIZE] >> 3) & 7]; o = SIZE + 1
		if b[SIZE] & 0x40:
			if b.size() < o + 2: return [false]
			floor_h = b.decode_u16(o) / 1000.0; o += 2
		if b.size() <= o or (b[o] & 0xf8): return [false]           # (schema 2) the state byte: there, reserved bits clear
		climb = CLIMBS[b[o] & 3]
		if b[o] & 4:
			if b.size() <= o + 1: return [false]
			ice = ice_unbyte(b[o + 1]); o += 1
		o += 1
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
			elif FBT_KEYS[k] == "l_foot" or FBT_KEYS[k] == "r_foot":
				if at + FOOT_EXTRA > b.size(): return [false]
				var key: String = FBT_KEYS[k]
				fbt[key] = p
				if b.decode_s16(at + 2) != NO_ROT: fbt[key + "_rot"] = Vector2(b.decode_s16(at) / 10000.0, b.decode_s16(at + 2) / 10000.0)
				if b[at + 4] < 255: fbt[key + "_w"] = b[at + 4] / 255.0
				at += FOOT_EXTRA
			else: fbt[FBT_KEYS[k]] = p
		if at != b.size(): return [false]
	return [true, h, hands[0], hands[1], t, Vector4(b[52], b[53], b[54], b[55]) / 255.0, fbt, gest, floor_h, climb, ice]

## (netsafe-1106, docket M5) SERVER: clip a pose packet IN PLACE so no hand is farther than `hand_max` m from the head and no
## full-body tracker farther than `fbt_max` (the hand / tracker keeps its direction, it's pulled in onto that sphere). The
## bytes are the wire format above (hands at 24 / 38, the FBT block after the optional gesture byte + floor), so the packet the
## server forwards is the clipped one — every peer sees the same plausible body. → how many points were clipped (0 = untouched).
## A packet unpack() refuses is left alone (the caller drops it anyway).
static func clip_reach(b: PackedByteArray, hand_max: float, fbt_max: float) -> int:
	if b.size() < SIZE: return 0
	var n := 0
	for at in [24, 38]:
		if _clip_rel(b, at, hand_max): n += 1
	var o := SIZE
	if b.size() > SIZE and (b[SIZE] & 0x80):
		o = SIZE + 1 + (2 if (b[SIZE] & 0x40) else 0)
		var sl := _state_len(b, o)                                     # (schema 2) skip the state block
		if sl < 0: return n
		o += sl
	if b.size() <= o: return n
	var mask: int = b[o]; var at := o + 1
	for k in FBT_KEYS.size():
		if not (mask & (1 << k)): continue
		if at + 6 > b.size(): return n
		if _clip_rel(b, at, fbt_max): n += 1
		at += 6 + (4 if FBT_KEYS[k] == "waist" else (FOOT_EXTRA if FBT_KEYS[k] in ["l_foot", "r_foot"] else 0))
	return n

static func _clip_rel(b: PackedByteArray, at: int, m: float) -> bool:
	var rel := Vector3(b.decode_s16(at), b.decode_s16(at + 2), b.decode_s16(at + 4)) / 1000.0
	if rel.length() <= m: return false
	rel = rel.normalized() * maxf(m, 0.0) * 1000.0
	b.encode_s16(at, int(rel.x)); b.encode_s16(at + 2, int(rel.y)); b.encode_s16(at + 4, int(rel.z))   # (truncates toward 0: inside)
	return true
