extends SceneTree
## GRAB WHAT YOUR HAND IS ON (10-29, Zeke: "I grabbed the orange one but it said I grabbed the yellow one", "the grab part
## for this cube is beside the cube"): pickup_surface.gd picks the candidate whose COLLIDER surface is nearest the hand,
## not whose ORIGIN is (XR Tools' rule).
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/pickup_surface_unit.gd
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _body(shape: Shape3D, at: Vector3) -> RigidBody3D:
	var b := RigidBody3D.new(); b.freeze = true
	var cs := CollisionShape3D.new(); cs.shape = shape; b.add_child(cs)
	b.position = at; root.add_child(b)
	return b

func _init() -> void:
	await process_frame
	var PS = load("res://scripts/pickup_surface.gd")
	# a long plank whose SURFACE is 1 cm from the hand but whose ORIGIN is 30 cm away, and a small ball whose origin is
	# 6 cm away (surface 4 cm): origin-distance picks the ball; the hand is actually ON the plank
	var plank_shape := BoxShape3D.new(); plank_shape.size = Vector3(0.6, 0.04, 0.1)
	var plank := _body(plank_shape, Vector3(0.3, 0.0, 0.0))
	var ball_shape := SphereShape3D.new(); ball_shape.radius = 0.02
	var ball := _body(ball_shape, Vector3(0.0, 0.06, 0.0))
	await process_frame
	var hand := Vector3(0.0, 0.03, 0.0)
	var dp: float = PS.surface_dist(plank, hand); var db: float = PS.surface_dist(ball, hand)
	t("S1 the plank's surface is ~1 cm from the hand", absf(dp - 0.01) < 0.002, "%.4f" % dp)
	t("S2 the ball's surface is ~1 cm too (6 cm origin − 2 cm radius − 3 cm hand) and its origin is the nearer one", absf(db - 0.01) < 0.002 and ball.position.distance_to(hand) < plank.position.distance_to(hand), "%.4f" % db)
	# move the hand onto the plank's top face, 15 cm along it: surface 0, origin 15 cm; the ball's surface is now ~13 cm off
	hand = Vector3(0.15, 0.02, 0.0)
	dp = PS.surface_dist(plank, hand); db = PS.surface_dist(ball, hand)
	t("S3 hand on the plank's face: plank 0 m, the ball ~13 cm — the plank wins even though its origin is farther", dp < 0.001 and db > 0.1, "plank %.4f ball %.4f" % [dp, db])
	# a capsule + a cylinder: exact distances
	var cap := CapsuleShape3D.new(); cap.radius = 0.03; cap.height = 0.2
	var cb := _body(cap, Vector3(1.0, 0.0, 0.0))
	var cyl := CylinderShape3D.new(); cyl.radius = 0.05; cyl.height = 0.2
	var yb := _body(cyl, Vector3(2.0, 0.0, 0.0))
	await process_frame
	t("S4 capsule: 5 cm beside its side = 2 cm from its surface", absf(PS.surface_dist(cb, Vector3(1.05, 0.0, 0.0)) - 0.02) < 0.001)
	t("S5 cylinder: 3 cm above its top cap = 3 cm", absf(PS.surface_dist(yb, Vector3(2.0, 0.13, 0.0)) - 0.03) < 0.001)
	print("DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
