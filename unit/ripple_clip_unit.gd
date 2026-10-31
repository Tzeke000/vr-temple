extends SceneTree
## RIPPLE CLIP unit suite (10-31, Zeke 10-29 at the WILL-IT-FLOAT tub: "the RIPPLE RINGS go THROUGH the container walls";
## spec §5 P0 splash/ripple). A big splash's ring grows to r0 + 0.25 + 0.35·k (up to ~1.3 m) — wider than the 1.1 × 0.65 m
## water — so the ring is drawn by a shader that DISCARDS everything outside the tub's inner rectangle. This checks the
## clip the shader does, with the uniforms the game sets (headless can't render): the shader's own maths, on the CPU.
##   godot --headless --path <project> -s <harness>/unit/ripple_clip_unit.gd
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1
func _drawn(m: ShaderMaterial, w: Vector3) -> bool:          # = the fragment shader's test
	var to: Projection = m.get_shader_parameter("to_water"); var h: Vector2 = m.get_shader_parameter("half_inner")
	var l4: Vector4 = to * Vector4(w.x, w.y, w.z, 1.0)
	return absf(l4.x) <= h.x and absf(l4.z) <= h.y
func _init() -> void:
	await process_frame
	var T = load("res://scripts/water_tub.gd")
	var tub := Node3D.new(); root.add_child(tub)
	tub.global_transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(3.0, 0.2, -5.0))   # turned + moved, like the world's
	var m: ShaderMaterial = T.ripple_material(tub)
	var inner: Vector3 = T.INNER
	t("R1 the ripple is a clip shader with the tub's own half size (%.2f × %.2f)" % [inner.x * 0.5, inner.z * 0.5],
		m.shader != null and "discard" in m.shader.code and (m.get_shader_parameter("half_inner") as Vector2).is_equal_approx(Vector2(inner.x * 0.5, inner.z * 0.5)))
	# a splash 8 cm from the +X wall, k = 3 (a hard throw): its ring at full size
	var at: Vector3 = tub.to_global(Vector3(inner.x * 0.5 - 0.08, T.LEVEL, 0.0))
	var res := {}
	for kk in [3.0, 0.5]:                                    # a hard throw's ring, and a small one (part on, part off the water)
		var r1: float = 0.03 + 0.25 + 0.35 * kk
		var inside := 0; var outside := 0; var leaked := 0
		for k in 96:
			var a := TAU * k / 96.0
			var w := at + Vector3(cos(a), 0, sin(a)) * r1
			var loc := tub.to_local(w)
			var really_in := absf(loc.x) <= inner.x * 0.5 and absf(loc.z) <= inner.z * 0.5
			if really_in: inside += 1
			else: outside += 1
			if _drawn(m, w) != really_in: leaked += 1
		res[kk] = [inside, outside, leaked]
	t("R2 a hard splash by the wall grows a ring past the walls (%d of 96 points outside) — what Zeke saw run over the tiles" % res[3.0][1], res[3.0][1] > 48)
	t("R3 the shader draws exactly the ring points on the water, none outside (hard ring %d mismatches; small ring %d on / %d off, %d mismatches)"
		% [res[3.0][2], res[0.5][0], res[0.5][1], res[0.5][2]], res[3.0][2] == 0 and res[0.5][2] == 0 and res[0.5][0] > 10 and res[0.5][1] > 10)
	t("R4 the tub's centre and a point 1 cm inside each wall are drawn; 1 cm past each wall is not",
		_drawn(m, tub.to_global(Vector3.ZERO)) and _drawn(m, tub.to_global(Vector3(inner.x * 0.5 - 0.01, 0, 0))) and _drawn(m, tub.to_global(Vector3(0, 0, -inner.z * 0.5 + 0.01)))
		and not _drawn(m, tub.to_global(Vector3(inner.x * 0.5 + 0.01, 0, 0))) and not _drawn(m, tub.to_global(Vector3(0, 0, -inner.z * 0.5 - 0.01))))
	print("RESULTS fails=%d" % fails)
	quit(1 if fails else 0)
