extends Node3D
## A THROWN SNOWBALL (spleef2-1105, Zeke 11-05 "snowballs are infinite"): not a prop — a light projectile every peer flies the
## same way from the same (from, vel) (the thrower's peer at once, the others when the server passes the accepted throw on).
## Ballistic step + a ray per physics tick (no body: nothing to sync, nothing to pile up). Only the THROWER's copy reports
## what it hit (Spleef.ball_hit → the server judges it); every copy splats and is gone on impact or after LIFE_S.
const LIFE_S := 4.0
const G := 9.80665
var thrower := 0
var mine := false
var vel := Vector3.ZERO
var mat: Material
var exclude: Array = []
var _t := 0.0

func _ready() -> void:
	if DisplayServer.get_name() == "headless": return
	var mi := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.045; sm.height = 0.09; sm.radial_segments = 10; sm.rings = 5
	mi.mesh = sm; mi.material_override = mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _physics_process(delta: float) -> void:
	_t += delta
	if _t > LIFE_S: queue_free(); return
	var p0 := global_position
	var v1 := vel + Vector3(0, -G * delta, 0)
	var p1 := p0 + (vel + v1) * 0.5 * delta
	var q := PhysicsRayQueryParameters3D.create(p0, p1); q.exclude = exclude; q.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var into := vel.length()                          # a snowball SPLATS: it stops dead, its whole speed goes into the hit
		if mine and Net.spleef: Net.spleef.ball_hit(hit.collider, into, vel)   # (as the 11-05 prop snowballs: max(dv, speed))
		queue_free(); return
	vel = v1; global_position = p1
