class_name Seats
## SITTING, VRChat-style: anything flat at chair height is a seat — the chair you built, a bench, his bed,
## a crate. Sit ⇒ your avatar sits (hips on the seat, knees bent, feet on the floor) for everyone; you
## face the way you were coming from (you turn round and sit, like in life). Desktop Q, VR right B.

const MIN_H := 0.25
const MAX_H := 0.9

## looking from `from` along `dir`: a seat surface within reach, or null. floor_y = the sitter's floor.
static func find(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, floor_y: float, exclude: Array = []):
	var q := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * 2.4, Layers.WORLD | Layers.PROPS)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	if hit.is_empty() or hit.normal.y < 0.75: return null
	var h: float = float(hit.position.y) - floor_y
	if h < MIN_H or h > MAX_H: return null
	var away: Vector3 = from - hit.position; away.y = 0
	var yaw := atan2(-away.x, -away.z) if away.length() > 0.05 else 0.0   # −Z (facing) points back toward where I stood
	return Transform3D(Basis(Vector3.UP, yaw), hit.position)

## where to stand up: half a metre in front of the seat, on its floor
static func stand_point(seat: Transform3D, floor_y: float) -> Vector3:
	var p := seat.origin - seat.basis.z * 0.55
	return Vector3(p.x, floor_y, p.z)
