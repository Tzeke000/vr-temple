extends "res://scripts/prop.gd"
## A GUN SIGHT (s7b-1116, list 7B — Zeke 11-16 "download sights for guns that we can use on guns"): a grabbable optic that CLAMPS onto a
## gun's top rail (rail_socket.gd), slides along it to a slot, and comes off by hand. BONELAB/Boneworks-style: the sight is its own
## item; on the rail it rides with the gun on every peer (socket.gd's dock + carry), folded out of the physics (no shove on the gun).
## THE RETICLE is drawn at INFINITY, no extra render (scripts/sight_reticle.gdshader — the rifle's red-dot method, research/
## bonelab_bas_deep_2026-11-13.md §4.1): a fragment of the glass lights where the ray from YOUR EYE through it points along the AIM
## direction, so it sits on the far target wherever your eye is (parallax-free), in both eyes, and only where you look THROUGH the glass.
## Mounted, the aim direction is ZEROED: the line from the lens through the bore's point ZERO_M down range (aim = bore at that range —
## reticle_dir, unit-tested). Off a gun it points straight out of the sight.
## Models: props/sight_* (Sketchfab CC BY 4.0 — authors in CREDITS.txt + each SOURCE.md; GENERIC names, no maker's trademark), made by
## tools/s7b_sights/run.sh: sight frame = optical axis −Z, up +Y, ORIGIN = the bottom of the rail clamp under the optical axis.
const RailSocket := preload("res://scripts/rail_socket.gd")
const ZERO_M := 25.0                 ## the zero: the reticle crosses the BULLET 25 m out (guns9d: was 50 m, past every LUMEN range; firearm.OPTIC_ZERO_M)
## body = the model's bounds in the sight frame (tools/s7b_sights/run.sh BOUNDS); lens = the glass centre, glass = its size (w, h)
## (LENS lines); reticle "dot" | "holo" (a ring + a centre dot, the holographic sight's look); sizes in mrad (VR-visible: a real 2 MOA
## dot is 0.6 mrad across — too fine for a headset's pixels, same call as firearm.gd DOT_MRAD 1.5).
## kg: real optic + its mount, by class (a 1x red dot with a riser ~0.2 kg; an EXPS3-class holographic 0.32 kg; a pistol-size reflex
## ~0.1–0.15; an MRO-class reflex + mount ~0.17).
const KINDS := {
	"red_dot": {"glb": "res://props/sight_red_dot/sight_red_dot.glb", "name": "RED DOT", "kg": 0.2,
		"body": [Vector3(-0.0443, 0.0, -0.0525), Vector3(0.0259, 0.0739, 0.0525)], "lens": Vector3(0, 0.0379, 0.0001), "glass": Vector2(0.034, 0.034),
		"shape": "round", "reticle": "dot", "dot_mrad": 1.5, "what": "a 1x red-dot sight on a riser mount"},
	"holo": {"glb": "res://props/sight_holo/sight_holo.glb", "name": "HOLO-3", "kg": 0.32,
		"body": [Vector3(-0.0301, 0.0, -0.048), Vector3(0.0273, 0.0728, 0.048)], "lens": Vector3(0, 0.0531, 0.0134), "glass": Vector2(0.035, 0.026),
		"shape": "rect", "reticle": "holo", "dot_mrad": 0.6, "ring_mrad": 9.9, "ring_w_mrad": 0.6, "what": "a holographic weapon sight (68 MOA ring + 1 MOA dot class)"},
	"reflex_r3": {"glb": "res://props/sight_reflex_r3/sight_reflex_r3.glb", "name": "REFLEX R3", "kg": 0.15,
		"body": [Vector3(-0.0165, 0.0, -0.026), Vector3(0.0121, 0.0366, 0.026)], "lens": Vector3(0, 0.0262, -0.0137), "glass": Vector2(0.021, 0.018),
		"shape": "round", "reticle": "dot", "dot_mrad": 1.2, "what": "a small open reflex sight on a rail clamp"},
	"reflex_mro": {"glb": "res://props/sight_reflex_mro/sight_reflex_mro.glb", "name": "REFLEX MRO", "kg": 0.17,
		"body": [Vector3(-0.0221, 0.0, -0.0375), Vector3(0.0197, 0.0706, 0.0375)], "lens": Vector3(0, 0.0408, -0.0042), "glass": Vector2(0.030, 0.030),
		"shape": "round", "reticle": "dot", "dot_mrad": 1.2, "what": "a tube reflex sight on a rail mount"},
	# (attach9c-1124, DK-9B round 2) two more downloaded sights + two SCI-FI restyles (Zeke 11-24 "futuristic scopes and red dots as well").
	# Every number MEASURED on the shipped mesh (tools/attach9c/run.sh LENS/BOUNDS/FIT lines). "dot_color" = the reticle's colour (the
	# sci-fi trims match their reticle: cyan / violet).
	"reflex_ks": {"glb": "res://props/sight_reflex_ks/sight_reflex_ks.glb", "name": "REFLEX KS", "kg": 0.08,
		"body": [Vector3(-0.0165, 0.0000, -0.0220), Vector3(0.0172, 0.0341, 0.0220)], "lens": Vector3(0.0000, 0.0248, 0.0168), "glass": Vector2(0.024, 0.017),
		"shape": "rect", "reticle": "dot", "dot_mrad": 1.2, "what": "a closed-emitter mini reflex sight (44 mm)"},
	"holo_xps": {"glb": "res://props/sight_holo_xps/sight_holo_xps.glb", "name": "HOLO-2", "kg": 0.25,
		"body": [Vector3(-0.0282, 0.0000, -0.0483), Vector3(0.0306, 0.0672, 0.0482)], "lens": Vector3(0.0000, 0.0472, 0.0073), "glass": Vector2(0.039, 0.027),
		"shape": "rect", "reticle": "holo", "dot_mrad": 0.6, "ring_mrad": 9.9, "ring_w_mrad": 0.6, "what": "a short holographic sight (96 mm, 68 MOA ring + 1 MOA dot)"},
	"red_dot_scifi": {"glb": "res://props/sight_scifi_dot/sight_scifi_dot.glb", "name": "NEON DOT", "kg": 0.2, "scifi": true,
		"body": [Vector3(-0.0443, 0.0000, -0.0525), Vector3(0.0259, 0.0739, 0.0525)], "lens": Vector3(0.0000, 0.0379, 0.0001), "glass": Vector2(0.035, 0.035),
		"shape": "round", "reticle": "dot", "dot_mrad": 1.5, "dot_color": Color(0.15, 0.85, 1.0),
		"what": "a SCI-FI restyle of the red dot (our white shell + a gunmetal clamp, a cyan dot)"},
	"holo_scifi": {"glb": "res://props/sight_scifi_holo/sight_scifi_holo.glb", "name": "PULSE HOLO", "kg": 0.32, "scifi": true,
		"body": [Vector3(-0.0301, 0.0000, -0.0480), Vector3(0.0273, 0.0728, 0.0480)], "lens": Vector3(0.0000, 0.0531, 0.0134), "glass": Vector2(0.036, 0.027),
		"shape": "rect", "reticle": "holo", "dot_mrad": 0.6, "ring_mrad": 9.9, "ring_w_mrad": 0.6, "dot_color": Color(0.75, 0.3, 1.0),
		"what": "a SCI-FI restyle of the holographic sight (our white shell + a gunmetal clamp, a violet ring)"}}
const ORDER := ["red_dot", "holo", "reflex_r3", "reflex_mro", "reflex_ks", "holo_xps", "red_dot_scifi", "holo_scifi"]   ## the optics shelf (armory.gd) — the top-rail SIGHTS ((attach9c) 4 → 8)
## (b9rails-1123, DK-9-2, Deploy 9B) RAIL ATTACHMENTS beyond the reflex sights. Our own models (tools/b9rails/build.py → props/att_*,
## BOUNDS measured from the GLBs). "type": sight | scope | laser | light | ubgl; "slots": which rails take it (rail_socket.gd slot — Zeke
## 11-21: the Deagle's under rail takes a light or a laser, the grenade launcher top/side/bottom: sights, light, laser); "fit": the z-range
## (sight frame) that must lie on the rail's CLEAR span — the clamp/base + any end that must not hang over the gun's irons (a scope's
## objective may overhang forward, as real ones do). No "fit" ⇒ the whole body (the 7B sights).
## kg: real class weights — a 4x32 scope in rings ~0.45 kg; a laser aiming module ~0.2 kg; a weapon light ~0.13 kg + clamp; an M203-class
## 40 mm launcher 1.36 kg.
## (b9rails2-1124) every kind's FOOTPRINT (kit/rail_fit.gd): "slots" = the faces it mounts on, "fit" = the clamp's z-range on the rail (its
## rail length: rail_fit.needs_slots), "parts" = its real volumes (what may not be inside the gun's model or another attachment).
## A procedural scope's parts come from the SAME numbers its model is built from (tools/b9rails/build.py rifle_scope) — scope_parts() (the 3x
## SHORT); (attach9b-1124) the downloaded models' parts are MEASURED on their meshes (tools/attach9b/prep.py PARTS).
static func scope_parts(obj_z: float, obj_r: float, eye_z: float, eye_r: float, tube_r: float, yc: float, base: Vector2, rings: Vector2, turret_z: float) -> Array:
	var rr := tube_r + 0.0035
	var bell0 := obj_z + (obj_r - tube_r) * 2.2 + 0.012
	var t_top := yc + tube_r + 0.003 + 0.0125
	return [[Vector3(-0.0125, 0.0, minf(base.x, rings.x - 0.0095)), Vector3(0.0125, yc - tube_r + 0.002, maxf(base.y, rings.y + 0.0095))],   # base + ring bases
		[Vector3(-obj_r - 0.0008, yc - obj_r - 0.0008, obj_z), Vector3(obj_r + 0.0008, yc + obj_r + 0.0008, bell0)],                          # objective bell
		[Vector3(-rr - 0.003, yc - rr, bell0), Vector3(rr + 0.003, yc + rr, eye_z - 0.026)],                                                 # tube + rings (+ caps)
		[Vector3(-eye_r - 0.0008, yc - eye_r - 0.0008, eye_z - 0.026), Vector3(eye_r + 0.0008, yc + eye_r + 0.0008, eye_z)],                  # power ring + eyepiece
		[Vector3(-tube_r - 0.003, yc - 0.010, turret_z - 0.014), Vector3(tube_r + 0.003, yc + tube_r + 0.003, turret_z + 0.014)],              # turret saddle
		[Vector3(-0.0095, yc + tube_r - 0.001, turret_z - 0.0095), Vector3(0.0095, t_top, turret_z + 0.0095)],                                # elevation turret
		[Vector3(tube_r - 0.001, yc - 0.0095, turret_z - 0.0095), Vector3(t_top - yc, yc + 0.0095, turret_z + 0.0095)]]                        # windage turret
static func _bounds(parts: Array) -> Array:
	var lo := Vector3(INF, INF, INF); var hi := Vector3(-INF, -INF, -INF)
	for pp in parts: lo = lo.min(pp[0] as Vector3); hi = hi.max(pp[1] as Vector3)
	return [lo, hi]
const _SS := [-0.075, 0.0175, 0.075, 0.018, 0.015, 0.034, Vector2(-0.035, 0.035), Vector2(-0.024, 0.024), -0.002]
static func _sp(a: Array) -> Array: return scope_parts(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8])
static var KINDS_B9 := {
	# (m16model-1124) "fit" = the one-piece BASE (what clamps the rail): the objective + eyepiece OVERHANG it, as a real scope's do.
	# (b9rails2-1124) the 4x's look reworked (Zeke 11-24 "could use a little work"): knurled power ring + eyepiece, turret caps with grip
	# ridges + index lines, a saddle, ring caps, a sunshade lip, COATED glass (glint) — same envelope. + a SHORT 3x and a LONG 8x50.
	# (attach9b-1124, DK-9B) the 4x slot is the CC BY ACOG-class 3.5x35 model (props/att_scope/SOURCE.md): every number below MEASURED on
	# that mesh by tools/attach9b/run.sh (LENS/GLASS/FIT/PARTS lines) — eyepiece glass = "lens" (the sight line's rear point), objective = "obj"
	"scope4": {"glb": "res://props/att_scope/att_scope.glb", "name": "SCOPE 3.5x", "kg": 0.45, "type": "scope", "slots": ["top"],
		"body": [Vector3(-0.0253, 0.0, -0.0735), Vector3(0.0196, 0.0571, 0.0735)], "fit": [-0.0427, 0.0217],
		"parts": [[Vector3(-0.0160, 0.0201, -0.0735), Vector3(0.0160, 0.0571, -0.0490)], [Vector3(-0.0253, 0.0000, -0.0490), Vector3(0.0160, 0.0547, -0.0245)], [Vector3(-0.0130, 0.0018, -0.0245), Vector3(0.0130, 0.0523, 0.0000)], [Vector3(-0.0253, 0.0000, 0.0000), Vector3(0.0196, 0.0570, 0.0245)], [Vector3(-0.0151, 0.0209, 0.0245), Vector3(0.0196, 0.0570, 0.0490)], [Vector3(-0.0159, 0.0245, 0.0490), Vector3(0.0159, 0.0479, 0.0735)]],
		"lens": Vector3(0, 0.0362, 0.0697), "obj": Vector3(0, 0.0362, -0.0533), "scope_r": 0.0091, "zoom": 3.5,
		"what": "a 3.5x35 combat scope (ACOG class, 14.7 cm) on its integral rail base"},
	# (attach9c-1124) the 3x SHORT slot is the CC BY Spitfire-class 3x PRISM model (props/att_scope_short/ASSETS.md), measured as above
	"scope_short": {"glb": "res://props/att_scope_short/att_scope_short.glb", "name": "PRISM 3x", "kg": 0.42, "type": "scope", "slots": ["top"],
		"body": [Vector3(-0.0185, 0.0000, -0.0560), Vector3(0.0275, 0.0648, 0.0560)], "fit": [-0.0266, 0.0297],
		"parts": [[Vector3(-0.0180, 0.0199, -0.0560), Vector3(0.0181, 0.0540, -0.0420)], [Vector3(-0.0180, 0.0199, -0.0420), Vector3(0.0181, 0.0540, -0.0280)], [Vector3(-0.0180, 0.0000, -0.0280), Vector3(0.0186, 0.0540, -0.0140)], [Vector3(-0.0183, 0.0000, -0.0140), Vector3(0.0275, 0.0648, 0.0000)], [Vector3(-0.0185, 0.0000, 0.0000), Vector3(0.0275, 0.0648, 0.0140)], [Vector3(-0.0185, 0.0000, 0.0140), Vector3(0.0199, 0.0644, 0.0280)], [Vector3(-0.0185, 0.0000, 0.0280), Vector3(0.0186, 0.0621, 0.0420)], [Vector3(-0.0153, 0.0208, 0.0420), Vector3(0.0154, 0.0515, 0.0560)]],
		"lens": Vector3(0.0000, 0.0361, 0.0506), "obj": Vector3(0.0000, 0.0361, -0.0455), "scope_r": 0.0121, "zoom": 3.0,
		"what": "a compact 3x prism sight (Spitfire class, 11 cm) on its rail base"},
	# (attach9b-1124) the 8x slot is the CC BY Mark-4-class long scope in two rings (props/att_scope_long/SOURCE.md), measured as above
	"scope_long": {"glb": "res://props/att_scope_long/att_scope_long.glb", "name": "SCOPE 8x LONG", "kg": 0.75, "type": "scope", "slots": ["top"],
		"body": [Vector3(-0.0315, 0.0, -0.1665), Vector3(0.0399, 0.0814, 0.1665)], "fit": [-0.0398, 0.0651],
		"parts": [[Vector3(-0.0236, 0.0177, -0.1665), Vector3(0.0236, 0.0650, -0.1332)], [Vector3(-0.0244, 0.0170, -0.1332), Vector3(0.0244, 0.0657, -0.0999)], [Vector3(-0.0228, 0.0185, -0.0999), Vector3(0.0228, 0.0642, -0.0666)], [Vector3(-0.0150, 0.0000, -0.0666), Vector3(0.0150, 0.0564, -0.0333)], [Vector3(-0.0315, 0.0000, -0.0333), Vector3(0.0399, 0.0814, -0.0000)], [Vector3(-0.0315, 0.0263, -0.0000), Vector3(0.0399, 0.0814, 0.0333)], [Vector3(-0.0143, 0.0000, 0.0333), Vector3(0.0143, 0.0557, 0.0666)], [Vector3(-0.0175, 0.0239, 0.0666), Vector3(0.0175, 0.0627, 0.0999)], [Vector3(-0.0191, 0.0223, 0.0999), Vector3(0.0191, 0.0604, 0.1332)], [Vector3(-0.0191, 0.0223, 0.1332), Vector3(0.0191, 0.0604, 0.1665)]],
		"lens": Vector3(0, 0.0414, 0.1529), "obj": Vector3(0, 0.0414, -0.1403), "scope_r": 0.016, "zoom": 8.0,
		"what": "a long 8x rifle scope (Mark 4 class, 33 cm) in two rings"},
	# (attach9b-1124) NEW slot: the CC BY TANGO6T-class 1-6x24 LPVO on its one-piece cantilever mount (props/att_scope_lpvo/ASSETS.md),
	# 26 cm, measured as above. A real LPVO's power ring turns 1-6x; this one is fixed at its TOP power (6x) — a ring is a next step.
	"scope_lpvo": {"glb": "res://props/att_scope_lpvo/att_scope_lpvo.glb", "name": "SCOPE 1-6x LPVO", "kg": 0.62, "type": "scope", "slots": ["top"],
		"body": [Vector3(-0.0304, 0.0, -0.1300), Vector3(0.0340, 0.0752, 0.1300)], "fit": [-0.0142, 0.0601],
		"parts": [[Vector3(-0.0224, 0.0226, -0.1300), Vector3(0.0224, 0.0674, -0.1138)], [Vector3(-0.0224, 0.0226, -0.1138), Vector3(0.0224, 0.0674, -0.0975)], [Vector3(-0.0224, 0.0226, -0.0975), Vector3(0.0224, 0.0674, -0.0813)], [Vector3(-0.0228, 0.0226, -0.0813), Vector3(0.0228, 0.0708, -0.0650)], [Vector3(-0.0233, 0.0217, -0.0650), Vector3(0.0233, 0.0717, -0.0488)], [Vector3(-0.0233, 0.0217, -0.0488), Vector3(0.0233, 0.0717, -0.0325)], [Vector3(-0.0171, 0.0279, -0.0325), Vector3(0.0171, 0.0621, -0.0163)], [Vector3(-0.0227, -0.0000, -0.0163), Vector3(0.0227, 0.0632, -0.0000)], [Vector3(-0.0292, -0.0000, -0.0000), Vector3(0.0227, 0.0740, 0.0162)], [Vector3(-0.0304, 0.0037, 0.0162), Vector3(0.0340, 0.0752, 0.0325)], [Vector3(-0.0304, 0.0000, 0.0325), Vector3(0.0340, 0.0752, 0.0487)], [Vector3(-0.0288, 0.0000, 0.0487), Vector3(0.0162, 0.0736, 0.0650)], [Vector3(-0.0145, 0.0067, 0.0650), Vector3(0.0145, 0.0595, 0.0812)], [Vector3(-0.0227, 0.0078, 0.0812), Vector3(0.0227, 0.0632, 0.0975)], [Vector3(-0.0227, 0.0136, 0.0975), Vector3(0.0227, 0.0632, 0.1137)], [Vector3(-0.0145, 0.0305, 0.1137), Vector3(0.0145, 0.0595, 0.1300)]],
		"lens": Vector3(0, 0.0450, 0.1184), "obj": Vector3(0, 0.0450, -0.1199), "scope_r": 0.0118, "zoom": 6.0,
		"what": "a 1-6x24 low-power variable optic (TANGO6T class, 26 cm) on a cantilever mount — at 6x"},
	# (attach9c-1124) the LASER MODULE is the CC BY LS321-class model (props/att_laser/ASSETS.md), measured as above; "lens" = the centre of its FRONT face
	# (prep FRONT: the aperture tube's face; the file's box was yawed 45° — prep align_emit squares it to the rail). LASER COLOURS (Zeke 11-24 "different laser
	# colors"): one kind per colour; the beam + the dot are ONE colour ("color"; attach9c_unit C1) — red 650 / green 520 / blue 450 nm class
	"laser": {"glb": "res://props/att_laser/att_laser.glb", "name": "LASER (RED)", "kg": 0.2, "type": "laser", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0273, 0.0000, -0.0440), Vector3(0.0273, 0.0414, 0.0440)], "fit": [-0.0220, 0.0236],
		"parts": [[Vector3(-0.0231, 0.0051, -0.0440), Vector3(0.0273, 0.0371, -0.0293)], [Vector3(-0.0273, 0.0000, -0.0293), Vector3(0.0273, 0.0414, -0.0147)], [Vector3(-0.0273, 0.0000, -0.0147), Vector3(0.0273, 0.0414, 0.0000)], [Vector3(-0.0231, 0.0000, 0.0000), Vector3(0.0273, 0.0371, 0.0147)], [Vector3(-0.0231, 0.0000, 0.0147), Vector3(0.0273, 0.0404, 0.0293)], [Vector3(-0.0231, 0.0117, 0.0293), Vector3(0.0273, 0.0404, 0.0440)]],
		"lens": Vector3(-0.0105, 0.0244, -0.0440), "color": Color(1.0, 0.08, 0.05),
		"what": "a laser aiming module (LS321 class) on a rail clamp — red beam"},
	"laser_green": {"glb": "res://props/att_laser/att_laser.glb", "name": "LASER (GREEN)", "kg": 0.2, "type": "laser", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0273, 0.0000, -0.0440), Vector3(0.0273, 0.0414, 0.0440)], "fit": [-0.0220, 0.0236],
		"parts": [[Vector3(-0.0231, 0.0051, -0.0440), Vector3(0.0273, 0.0371, -0.0293)], [Vector3(-0.0273, 0.0000, -0.0293), Vector3(0.0273, 0.0414, -0.0147)], [Vector3(-0.0273, 0.0000, -0.0147), Vector3(0.0273, 0.0414, 0.0000)], [Vector3(-0.0231, 0.0000, 0.0000), Vector3(0.0273, 0.0371, 0.0147)], [Vector3(-0.0231, 0.0000, 0.0147), Vector3(0.0273, 0.0404, 0.0293)], [Vector3(-0.0231, 0.0117, 0.0293), Vector3(0.0273, 0.0404, 0.0440)]],
		"lens": Vector3(-0.0105, 0.0244, -0.0440), "color": Color(0.15, 1.0, 0.2),
		"what": "a laser aiming module (LS321 class) on a rail clamp — green beam"},
	"laser_blue": {"glb": "res://props/att_laser/att_laser.glb", "name": "LASER (BLUE)", "kg": 0.2, "type": "laser", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0273, 0.0000, -0.0440), Vector3(0.0273, 0.0414, 0.0440)], "fit": [-0.0220, 0.0236],
		"parts": [[Vector3(-0.0231, 0.0051, -0.0440), Vector3(0.0273, 0.0371, -0.0293)], [Vector3(-0.0273, 0.0000, -0.0293), Vector3(0.0273, 0.0414, -0.0147)], [Vector3(-0.0273, 0.0000, -0.0147), Vector3(0.0273, 0.0414, 0.0000)], [Vector3(-0.0231, 0.0000, 0.0000), Vector3(0.0273, 0.0371, 0.0147)], [Vector3(-0.0231, 0.0000, 0.0147), Vector3(0.0273, 0.0404, 0.0293)], [Vector3(-0.0231, 0.0117, 0.0293), Vector3(0.0273, 0.0404, 0.0440)]],
		"lens": Vector3(-0.0105, 0.0244, -0.0440), "color": Color(0.2, 0.4, 1.0),
		"what": "a laser aiming module (LS321 class) on a rail clamp — blue beam"},
	# (attach9b-1124) the CC BY AN/PEQ-15-class model (props/att_peq/SOURCE.md): 120 x 71 x 41 mm (the real ATPIAL's size); "lens" = the
	# centre of its front emitter ports (prep.py FRONT); "fit" = its integral rail clamp (3 slots, under the box's middle)
	"peq": {"glb": "res://props/att_peq/att_peq.glb", "name": "IR LASER (PEQ)", "kg": 0.22, "type": "laser", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0356, 0.0, -0.0600), Vector3(0.0356, 0.0402, 0.0600)], "fit": [-0.016, 0.016],
		"parts": [[Vector3(-0.0331, 0.0030, -0.0600), Vector3(0.0326, 0.0369, -0.0400)], [Vector3(-0.0342, 0.0000, -0.0400), Vector3(0.0342, 0.0399, -0.0200)], [Vector3(-0.0356, 0.0000, -0.0200), Vector3(0.0356, 0.0381, -0.0000)], [Vector3(-0.0356, 0.0009, -0.0000), Vector3(0.0356, 0.0381, 0.0200)], [Vector3(-0.0342, 0.0010, 0.0200), Vector3(0.0346, 0.0402, 0.0400)], [Vector3(-0.0342, 0.0010, 0.0400), Vector3(0.0346, 0.0402, 0.0600)]],
		"lens": Vector3(-0.0212, 0.0154, -0.0600), "color": Color(0.25, 1.0, 0.35),
		# the IR BEAM look (night-vision style: a wide pale shaft you'd see through NODs) + the visible green aim dot
		"beam_w": 0.0045, "beam_a": 0.10, "beam_col": Color(0.78, 1.0, 0.85),
		"what": "a PEQ-style IR aiming laser + illuminator box (visible green aim laser)"},
	# (attach9b-1124) the CC BY M952V-class weapon light on its QD offset mount (props/att_flashlight/SOURCE.md): 13.7 cm; "lens" = the
	# bezel's centre (prep.py FRONT) — the light's origin; "fit" = the QD clamp (3.6 cm)
	"flashlight": {"glb": "res://props/att_flashlight/att_flashlight.glb", "name": "WEAPON LIGHT", "kg": 0.15, "type": "light", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0211, 0.0, -0.0685), Vector3(0.0211, 0.0480, 0.0685)], "fit": [-0.008, 0.028],
		"parts": [[Vector3(-0.0120, 0.0149, -0.0685), Vector3(0.0211, 0.0480, -0.0457)], [Vector3(-0.0143, 0.0023, -0.0457), Vector3(0.0211, 0.0480, -0.0228)], [Vector3(-0.0211, 0.0000, -0.0228), Vector3(0.0177, 0.0446, 0.0000)], [Vector3(-0.0211, 0.0000, 0.0000), Vector3(0.0177, 0.0446, 0.0228)], [Vector3(-0.0159, 0.0004, 0.0228), Vector3(0.0194, 0.0463, 0.0457)], [Vector3(-0.0103, 0.0166, 0.0457), Vector3(0.0194, 0.0463, 0.0685)]],
		"lens": Vector3(0.0046, 0.0315, -0.0685), "light": "standard",
		"what": "a 1 in weapon light (M952V class) on a QD rail mount — the STANDARD tier"},
	# (attach9c-1124) MORE lasers + lights + the FOREGRIPS (CC BY models, props/att_*/ASSETS.md; numbers measured as above).
	# FLASHLIGHT TIERS (Zeke 11-24 "a cheap one and good one then like a flood light one"): "light" = a LIGHT_TIERS key — energy / range /
	# cone / colour of the ONE shadowless SpotLight3D each light makes (attach9c_unit C2: ordered by energy, the flood the widest + shortest)
	"peq2": {"glb": "res://props/att_peq2/att_peq2.glb", "name": "AIM LASER (PEQ-2)", "kg": 0.21, "type": "laser", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0407, 0.0000, -0.0513), Vector3(0.0407, 0.0405, 0.1137)], "fit": [-0.0289, 0.0289],
		"parts": [[Vector3(-0.0378, 0.0000, -0.0513), Vector3(0.0344, 0.0395, -0.0238)], [Vector3(-0.0378, 0.0000, -0.0238), Vector3(0.0394, 0.0392, 0.0037)], [Vector3(-0.0407, -0.0000, 0.0037), Vector3(0.0407, 0.0405, 0.0312)], [Vector3(-0.0407, 0.0097, 0.0312), Vector3(0.0344, 0.0405, 0.0587)], [Vector3(-0.0344, 0.0097, 0.0587), Vector3(0.0344, 0.0373, 0.0862)], [Vector3(-0.0354, 0.0103, 0.0862), Vector3(0.0346, 0.0328, 0.1137)]],
		"lens": Vector3(-0.0233, 0.0216, -0.0513), "color": Color(1.0, 0.08, 0.05), "beam_w": 0.003, "beam_a": 0.12, "beam_col": Color(1.0, 0.08, 0.05),
		"what": "a PEQ-2-class aiming laser + illuminator box (16.5 cm) — a visible RED aim laser (the real one is infrared: our game choice)"},
	"light_cheap": {"glb": "res://props/att_light_cheap/att_light_cheap.glb", "name": "CHEAP LIGHT", "kg": 0.12, "type": "light", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0148, 0.0000, -0.0650), Vector3(0.0148, 0.0416, 0.0650)], "fit": [-0.0200, 0.0160],
		"parts": [[Vector3(-0.0148, 0.0120, -0.0650), Vector3(0.0148, 0.0416, -0.0433)], [Vector3(-0.0148, 0.0120, -0.0433), Vector3(0.0148, 0.0416, -0.0217)], [Vector3(-0.0129, -0.0000, -0.0217), Vector3(0.0129, 0.0397, 0.0000)], [Vector3(-0.0108, -0.0000, 0.0000), Vector3(0.0108, 0.0375, 0.0217)], [Vector3(-0.0116, 0.0151, 0.0217), Vector3(0.0116, 0.0384, 0.0433)], [Vector3(-0.0116, 0.0151, 0.0433), Vector3(0.0116, 0.0384, 0.0650)]],
		"lens": Vector3(0.0000, 0.0268, -0.0650), "light": "cheap",
		"what": "a cheap handheld torch (13 cm) on a plain rail clamp — dim, warm, narrow"},
	"light_good": {"glb": "res://props/att_light_good/att_light_good.glb", "name": "PRO LIGHT", "kg": 0.18, "type": "light", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0195, 0.0000, -0.0991), Vector3(0.0195, 0.0396, 0.0419)], "fit": [-0.0133, 0.0127],
		"parts": [[Vector3(-0.0103, 0.0098, -0.0991), Vector3(0.0195, 0.0396, -0.0756)], [Vector3(-0.0101, 0.0100, -0.0756), Vector3(0.0193, 0.0394, -0.0521)], [Vector3(-0.0086, 0.0114, -0.0521), Vector3(0.0179, 0.0379, -0.0286)], [Vector3(-0.0186, 0.0000, -0.0286), Vector3(0.0194, 0.0368, -0.0051)], [Vector3(-0.0195, 0.0000, -0.0051), Vector3(0.0194, 0.0368, 0.0184)], [Vector3(-0.0082, 0.0119, 0.0184), Vector3(0.0174, 0.0375, 0.0419)]],
		"lens": Vector3(0.0046, 0.0247, -0.0991), "light": "good",
		"what": "a high-output weapon light (M600DF class, 14 cm) on its rail mount — bright, clean white"},
	"light_flood": {"glb": "res://props/att_light_flood/att_light_flood.glb", "name": "FLOODLIGHT", "kg": 0.3, "type": "light", "slots": ["left", "right", "under", "top"],
		"body": [Vector3(-0.0324, 0.0000, -0.0750), Vector3(0.0324, 0.0768, 0.0750)], "fit": [-0.0050, 0.0350],
		"parts": [[Vector3(-0.0324, 0.0120, -0.0750), Vector3(0.0324, 0.0768, -0.0500)], [Vector3(-0.0258, 0.0186, -0.0500), Vector3(0.0258, 0.0702, -0.0250)], [Vector3(-0.0149, -0.0000, -0.0250), Vector3(0.0149, 0.0593, 0.0000)], [Vector3(-0.0124, -0.0000, 0.0000), Vector3(0.0124, 0.0568, 0.0250)], [Vector3(-0.0134, -0.0000, 0.0250), Vector3(0.0134, 0.0578, 0.0500)], [Vector3(-0.0134, 0.0310, 0.0500), Vector3(0.0134, 0.0578, 0.0750)]],
		"lens": Vector3(-0.0000, 0.0444, -0.0750), "light": "flood",
		"what": "a FLOODLIGHT: our wide-head edit of a handheld torch (15 cm, 6.5 cm head) on a rail clamp — very bright, wide, short"},
	# FOREGRIPS: they clamp on an UNDER rail (slots) and hang below it; no tick, no switch. The support hand still holds the gun's own fore-end
	# grip — a foregrip as the support-hand HOLD is a separate xr task (xr/rifle acceptance), not wired here. "lens" = the grip's middle.
	"grip_afg": {"glb": "res://props/att_grip_afg/att_grip_afg.glb", "name": "ANGLED GRIP", "kg": 0.06, "type": "grip", "slots": ["under"],
		"body": [Vector3(-0.0143, 0.0000, -0.0550), Vector3(0.0143, 0.0511, 0.0550)], "fit": [-0.0550, 0.0550],
		"parts": [[Vector3(-0.0143, -0.0000, -0.0550), Vector3(0.0143, 0.0511, -0.0367)], [Vector3(-0.0143, -0.0000, -0.0367), Vector3(0.0143, 0.0503, -0.0183)], [Vector3(-0.0143, 0.0000, -0.0183), Vector3(0.0143, 0.0336, 0.0000)], [Vector3(-0.0143, -0.0000, 0.0000), Vector3(0.0143, 0.0223, 0.0183)], [Vector3(-0.0143, -0.0000, 0.0183), Vector3(0.0143, 0.0106, 0.0367)], [Vector3(-0.0143, -0.0000, 0.0367), Vector3(0.0143, 0.0206, 0.0550)]],
		"lens": Vector3(0, 0.0255, 0),
		"what": "an angled foregrip (AFG class, 11 cm)"},
	"grip_vert": {"glb": "res://props/att_grip_vert/att_grip_vert.glb", "name": "VERTICAL GRIP", "kg": 0.09, "type": "grip", "slots": ["under"],
		"body": [Vector3(-0.0159, 0.0000, -0.0225), Vector3(0.0159, 0.1149, 0.0225)], "fit": [-0.0225, 0.0225],
		"parts": [[Vector3(-0.0119, 0.0000, -0.0225), Vector3(0.0119, 0.0179, -0.0150)], [Vector3(-0.0151, 0.0000, -0.0150), Vector3(0.0151, 0.1149, -0.0075)], [Vector3(-0.0151, 0.0000, -0.0075), Vector3(0.0151, 0.1149, 0.0000)], [Vector3(-0.0159, 0.0000, 0.0000), Vector3(0.0159, 0.1149, 0.0075)], [Vector3(-0.0151, 0.0000, 0.0075), Vector3(0.0151, 0.1149, 0.0150)], [Vector3(-0.0137, 0.0000, 0.0150), Vector3(0.0137, 0.1149, 0.0225)]],
		"lens": Vector3(0, 0.057, 0),
		"what": "a vertical foregrip (11.5 cm)"},
	"grip_stubby": {"glb": "res://props/att_grip_stubby/att_grip_stubby.glb", "name": "STUBBY GRIP", "kg": 0.07, "type": "grip", "slots": ["under"],
		"body": [Vector3(-0.0159, 0.0000, -0.0225), Vector3(0.0159, 0.0699, 0.0225)], "fit": [-0.0225, 0.0225],
		"parts": [[Vector3(-0.0119, 0.0000, -0.0225), Vector3(0.0119, 0.0179, -0.0150)], [Vector3(-0.0151, 0.0000, -0.0150), Vector3(0.0151, 0.0699, -0.0075)], [Vector3(-0.0151, 0.0000, -0.0075), Vector3(0.0151, 0.0699, 0.0000)], [Vector3(-0.0159, 0.0000, 0.0000), Vector3(0.0159, 0.0699, 0.0075)], [Vector3(-0.0151, 0.0000, 0.0075), Vector3(0.0151, 0.0699, 0.0150)], [Vector3(-0.0137, 0.0000, 0.0150), Vector3(0.0137, 0.0699, 0.0225)]],
		"lens": Vector3(0, 0.035, 0),
		"what": "a stubby vertical foregrip (7 cm)"},
	# (attach9b-1124) the CC BY M203-class model (props/att_ubgl/SOURCE.md): 380 mm (the real M203's length), tube axis y 0.050, muzzle
	# z -0.19, breech (the barrel's rear face at the receiver) z 0.09; "fit" = its quick-attach clamp (12 cm)
	"ubgl": {"glb": "res://props/att_ubgl/att_ubgl.glb", "name": "40MM UNDER-BARREL", "kg": 1.36, "type": "ubgl", "slots": ["under"],
		"body": [Vector3(-0.0357, 0.0, -0.1900), Vector3(0.0357, 0.1024, 0.1900)], "fit": [-0.065, 0.055],
		"parts": [[Vector3(-0.0285, 0.0099, -0.1900), Vector3(0.0285, 0.0791, -0.1425)], [Vector3(-0.0357, 0.0099, -0.1425), Vector3(0.0357, 0.0863, -0.0950)], [Vector3(-0.0357, 0.0000, -0.0950), Vector3(0.0357, 0.0863, -0.0475)], [Vector3(-0.0357, 0.0000, -0.0475), Vector3(0.0357, 0.0863, 0.0000)], [Vector3(-0.0357, 0.0012, 0.0000), Vector3(0.0357, 0.0863, 0.0475)], [Vector3(-0.0357, 0.0012, 0.0475), Vector3(0.0357, 0.0863, 0.0950)], [Vector3(-0.0321, 0.0012, 0.0950), Vector3(0.0321, 0.1024, 0.1425)], [Vector3(-0.0145, 0.0099, 0.1425), Vector3(0.0151, 0.1024, 0.1900)]],
		"lens": Vector3(0, 0.050, -0.1900),
		"what": "an M203-class 40 mm under-barrel grenade launcher (12 cm quick-attach clamp)"}}
const ORDER_B9 := ["scope4", "scope_short", "scope_long", "scope_lpvo", "laser", "peq", "flashlight", "ubgl",
	"laser_green", "laser_blue", "peq2", "light_cheap", "light_good", "light_flood", "grip_afg", "grip_vert", "grip_stubby"]
## what stands on the armory's ATTACHMENTS shelf — (b9rails2-1124) the 40 mm too: it LOADS at its breech + FIRES (firearm.gd ubgl_*)
const SHELF_B9 := ["scope4", "scope_short", "laser", "peq", "flashlight", "ubgl", "scope_lpvo", "scope_long"]   ## (attach9b) + the 1-6x LPVO (26 cm) beside the long scope   ## (b9rails2) the 40 mm FIRES now: on the shelf; the 33 cm long scope LAST (x 1.55): mid-shelf it reached back into the RELOAD card (s7b A2 / lb7a LB1)
## (attach9c-1124) the second attachments shelf, ACCESSORIES (armory.gd, on the MODERN II plinth): the grips, the other lasers + lights
const SHELF_ACC := ["grip_afg", "grip_vert", "grip_stubby", "laser_green", "laser_blue", "peq2", "light_cheap", "light_good", "light_flood"]
## (attach9c-1124) FLASHLIGHT TIERS — the ONE SpotLight3D per light (shadows OFF, always): energy, range m, cone half-angle deg, attenuation,
## colour. Anchors: a cheap torch ~150-300 lm, warm LED, tight hot-spot, ~15 m useful; a 1 in weapon light ~500 lm (the 7B standard); a
## high-output 1000-1500 lm light, clean ~6000 K, long throw; a floodlight: very bright, a wide 40 deg cone, short throw.
const LIGHT_TIERS := {
	"cheap": {"energy": 2.0, "range": 15.0, "angle": 10.0, "atten": 1.0, "color": Color(1.0, 0.82, 0.6)},
	"standard": {"energy": 6.0, "range": 30.0, "angle": 14.0, "atten": 0.8, "color": Color(1.0, 0.97, 0.9)},
	"good": {"energy": 10.0, "range": 45.0, "angle": 12.0, "atten": 0.7, "color": Color(0.95, 0.97, 1.0)},
	"flood": {"energy": 14.0, "range": 14.0, "angle": 40.0, "atten": 1.4, "color": Color(0.98, 0.98, 1.0)}}
const LIGHT_ORDER := ["cheap", "standard", "good", "flood"]
static func light_tier(k: String) -> Dictionary: return LIGHT_TIERS.get(str(kind_def(k).get("light", "standard")), LIGHT_TIERS["standard"])
## (b9rails2) every attachment kind (the bake + the guards walk these)
static func all_kinds() -> Array: return ORDER + ORDER_B9
static func kind_def(k: String) -> Dictionary: return KINDS[k] if KINDS.has(k) else KINDS_B9.get(k, KINDS["red_dot"])
static func has_kind(k: String) -> bool: return KINDS.has(k) or KINDS_B9.has(k)
static func type_of(k: String) -> String: return str(kind_def(k).get("type", "sight"))
static func slots_of(k: String) -> Array: return kind_def(k).get("slots", ["top"])
## the z-range along the rail that must sit on its clear span
static func fit_of(k: String) -> Array:
	var D := kind_def(k)
	return D.fit if D.has("fit") else [(D.body[0] as Vector3).z, (D.body[1] as Vector3).z]
var kind := "red_dot"
var K: Dictionary = KINDS["red_dot"]
var glass: MeshInstance3D = null
var _mat: ShaderMaterial = null
var aim_local := Vector3.FORWARD     ## the reticle's direction in MY frame (−Z off a gun; zeroed on one)
var mounted_on = null                ## the gun I'm clamped to (null = loose)

func configure(id: String, k := "red_dot") -> void:
	kind = k if has_kind(k) else "red_dot"; K = kind_def(kind)
	prop_id = id; model_path = str(K.glb); material_name = "aluminium"
	mass_kg = float(K.kg); mass_why = str(K.what) + " (gun_sight.gd KINDS)"
	set_meta("plug_tag", "sight_rail"); set_meta("plugs", [{"at": Vector3.ZERO, "dir": Vector3.DOWN}])
	var b: Array = K.body
	grips = [{"at": Vector3(0, ((b[1] as Vector3).y) * 0.45, 0), "curl": Vector2(0.8, 0.7), "reach": 0.09}]
	model_collider = "box"

func _ready() -> void:
	super._ready()
	set_meta("blunt", "gun")
	# (fix9cguns, Zeke VR 11-26 14:04 "some you can SEE THROUGH") the model draws BOTH faces: three light models came back-face culled over
	# open meshes (you saw through their backs). Their imported materials are shared, so this sets it once per model. Guard gun_keep M1.
	for mi in find_children("*", "MeshInstance3D", true, false):
		for si in (mi as MeshInstance3D).mesh.get_surface_count():
			var m = (mi as MeshInstance3D).get_active_material(si)
			if m is BaseMaterial3D: (m as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	set_process(str(K.get("type", "sight")) in ["laser", "light", "scope"])    # (b9rails) a reflex / holo sight stays tick-free (7B P1)
	match str(K.get("type", "sight")):
		"sight": _build_glass()
		"scope": _build_scope_lens()
		"laser": _build_laser()
		"light": _build_light()

func _build_glass() -> void:
	glass = MeshInstance3D.new(); glass.name = "ReticleGlass"
	var q := QuadMesh.new(); q.size = K.glass; glass.mesh = q; glass.position = K.lens     # faces +Z (toward the shooter)
	_mat = ShaderMaterial.new(); _mat.shader = load("res://scripts/sight_reticle.gdshader")
	_mat.set_shader_parameter("rect", str(K.shape) == "rect")
	_mat.set_shader_parameter("holo", str(K.reticle) == "holo")
	_mat.set_shader_parameter("dot_rad", float(K.dot_mrad) * 0.0005)                       # mrad across → rad radius
	_mat.set_shader_parameter("ring_rad", float(K.get("ring_mrad", 0.0)) * 0.001)
	_mat.set_shader_parameter("ring_w", float(K.get("ring_w_mrad", 0.0)) * 0.0005)
	if K.has("dot_color"): _mat.set_shader_parameter("dot_color", K.dot_color)   # (attach9c) a sci-fi sight's reticle = its trim colour
	glass.material_override = _mat; glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glass)
	set_aim(Vector3.FORWARD)

func set_aim(dir_local: Vector3) -> void:
	aim_local = dir_local.normalized()
	if _mat and str(K.get("type", "sight")) == "sight": _mat.set_shader_parameter("aim", aim_local)

## ═══ pure (unit-tested) ═══
## THE ZERO: the direction (any frame) from the lens centre to the point `zero_m` down the bore from the muzzle. A reticle drawn along
## it covers the bullet's line exactly at zero_m (the sight sits above the bore: nearer it shows high, farther low — parallel lines).
static func reticle_dir(lens: Vector3, muzzle: Vector3, bore: Vector3, zero_m := ZERO_M) -> Vector3:
	return ((muzzle + bore.normalized() * zero_m) - lens).normalized()

## the point the reticle covers at `range_m` along the reticle line (tests: = the bore point at the zero range)
static func aim_point(lens: Vector3, dir: Vector3, range_m: float) -> Vector3:
	return lens + dir.normalized() * range_m

## ═══ on a rail ═══
const RailFit := preload("res://scripts/kit/rail_fit.gd")
var _ds_cache := {}                  ## rail instance id → my BASE detents on it (the baked mesh fit: a rail's span + the gun's model never change)
## (b9rails2-1124, DK-9-2 — Zeke 11-24 "any rail attachment fits any gun that has a rail, limited only by the rail LENGTH it needs vs the
## free rail") WHERE I MAY CLAMP ON A RAIL: (1) the rail's face is one of mine (slots), (2) the baked mesh fit (kit/rail_fit.gd: my clamp
## on the rail's free span + nothing of the gun's model inside my parts — data/firearms/rail_fit.json), (3) LIVE: my parts there don't
## overlap any attachment already on that gun. No per-gun allow-list (the 11-21 "takes" lists are gone).
func rail_detents(rail) -> Array:
	var base := _base_detents(rail)
	if base.is_empty(): return base
	var g = (rail as Node).get_parent()
	if g == null or not g.has_method("mounted_attachments"): return base
	var others: Array = (g.mounted_attachments() as Array).filter(func(o): return o != self and is_instance_valid(o) and o.get("K") is Dictionary)
	if others.is_empty(): return base
	var gi: Transform3D = (g as Node3D).global_transform.affine_inverse()
	var oxs: Array = []
	for o in others: oxs.append([o.K, gi * (o as Node3D).global_transform])
	var rx: Transform3D = (rail as Node3D).transform
	var out: Array = []
	for z in base:
		var mine: Transform3D = rx * Transform3D(Basis(), Vector3(0, 0, float(z)))
		var clash := false
		for ox in oxs:
			if RailFit.parts_overlap(K, mine, ox[0], ox[1]): clash = true; break
		if not clash: out.append(z)
	return out

static var _warned := {}
func _base_detents(rail) -> Array:
	var k: int = rail.get_instance_id()
	if not _ds_cache.has(k):
		var sl = rail.get("slot")
		if not (str(sl if sl != null else "top") in slots_of(kind)): _ds_cache[k] = []   # this rail's face doesn't take me
		else:
			var ft = rail.get("fit")
			if ft is Dictionary:                                                         # the baked mesh fit (rail_fit.json)
				var zs: Array = []
				for z in (ft as Dictionary).get(kind, []): zs.append(float(z))
				_ds_cache[k] = zs
			else:                                                                        # not baked: span only (loud — rerun tools/railfit_bake.gd)
				var key := str(rail.get_parent().get("gun_id")) + "/" + str(rail.name)
				if not _warned.has(key): _warned[key] = true; push_warning("[rail_fit] %s has no baked fit — span-only rule; rerun tools/railfit_bake.gd" % key)
				var sp: Array = rail.spans if not (rail.spans as Array).is_empty() else [[rail.z_front, rail.z_rear]]
				var f := fit_of(kind)
				var pz = rail.get("pitch"); var s0 = rail.get("slot0")
				_ds_cache[k] = RailSocket.detents_spans(sp, float(f[0]), float(f[1]), float(pz) if pz != null else RailSocket.SLOT_M, float(s0) if s0 != null else NAN)
	return _ds_cache[k]

## the gun clamps me on at rail z `z` (its frame): zero the reticle to its bore (firearm.gd _on_sight_docked). Seated, my basis IS the
## gun's, so the gun-frame zero direction is my local aim — computed from the SEAT, not from where I am mid-glide.
## (b9rails) `seat` = my clamp's seat in the GUN frame (firearm.rail_seat: any rail, any face) — the zero is computed in the gun frame,
## then turned into mine (a top-rail seat is the gun's own basis: the 7B result unchanged).
## (fix9batt-1125) `shot_g` = the SHOT's direction in the gun frame (firearm.zero_dir_local: zeroed to its iron sights) — the reticle crosses
## the bullet's line at ZERO_M, not the bore's (they differ by up to ~2° on a gun with measured irons; the default = the bore, as before)
func mount(gun, seat: Transform3D, muzzle_g: Vector3, shot_g := Vector3.FORWARD) -> void:
	mounted_on = gun
	var zm := float(K.get("zero_m", 100.0 if str(K.get("type", "sight")) == "scope" else ZERO_M))   # (guns9d) = firearm.SCOPE_ZERO_M / OPTIC_ZERO_M
	var tgt: Vector3 = gun.zero_point_local(zm) if gun != null and gun.has_method("zero_point_local") else muzzle_g + shot_g.normalized() * zm   # (guns9d) the bullet's drop too
	set_aim(seat.basis.inverse() * (tgt - seat * (K.lens as Vector3)).normalized())

## (fix9cguns, Zeke VR 11-26 14:00 "racking the charging handle … still not what I'm trying to grab") a mounted attachment YIELDS to its gun's
## charging handle / slide: a hand within that grip's reach takes the GUN's handle (XR Tools picks the next closest), not the scope over it
func can_pick_up(by: Node3D) -> bool:
	if mounted_on != null and is_instance_valid(mounted_on):              # (guns9d) the GUN's own choice (its handle volume, palm or fingers) — the
		var gi: int = mounted_on.grip_index_for(by)                        # palm-only point test let the scope take a handle grab in the new zone
		if gi >= 0 and bool(mounted_on.grips[gi].get("slide", false)): return false
	return super.can_pick_up(by)

func unmount() -> void:
	mounted_on = null; set_aim(Vector3.FORWARD)
	if _scope_vp: _scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

## the lens centre in the gun's frame (the sight line's rear point for sight assist / the cheek weld)
func lens_in(gun: Node3D) -> Vector3:
	return gun.global_transform.affine_inverse() * (global_transform * (K.lens as Vector3))

## THE SLIDE: held near a free rail that fits me, my hold target is put ON the rail line (rail_socket.gd rail_guide)
var guide_w := 0.0                   ## (tests) 1 = the hand's target is on a rail this tick
func _hold_target(T: Transform3D) -> Transform3D:
	guide_w = 0.0
	if Net.get("firearms") == null or Net.firearms == null: return T
	var best = null; var bd := 0.35
	for g in Net.firearms.guns.values():
		if not is_instance_valid(g) or g.get("rail") == null: continue
		var rs: Array = g.rails if g.get("rails") != null and not (g.rails as Array).is_empty() else [g.rail]   # (b9rails) every rail of the gun
		for r in rs:
			if r.seated != null and r.seated != self: continue
			if rail_detents(r).is_empty(): continue                                          # a face that doesn't take me
			var l: Vector3 = (r as Node3D).global_transform.affine_inverse() * T.origin       # rail frame: off the line + past its span
			var dd: float = Vector2(l.x, l.y).length() + maxf(0.0, maxf(float(r.z_front) - l.z, l.z - float(r.z_rear)))
			if dd < bd: bd = dd; best = r
	if best == null: return T
	var res: Array = RailSocket.rail_guide(T, (best as Node3D).global_transform, rail_detents(best))
	guide_w = res[1]
	return res[0]

# ═══════════ (b9rails-1123, DK-9-2) THE POWERED ATTACHMENTS: scope / laser / light ═══════════
## ON/OFF: a laser or a light is ON by default. Toggle: holding it loose — the TRIGGER (BONELAB PropFlashlight.OnHandAttachedUpdate
## [asm RVA 0x73C120]: the index button's edge while the hand holds the light ⇒ a click + SwitchLight); on a gun — the SUPPORT hand's
## trigger (a pressure switch under the fore-end fingers: firearm.gd _att_switch_step; the trigger-grip hand fires, D8-15). Works
## only where it can matter: mounted on a gun or held (an attachment on a shelf draws nothing and casts no rays).
var on := true
var toggles := 0                     ## (tests)
func toggle() -> void:
	on = not on; toggles += 1
	var a := AudioStreamPlayer3D.new(); a.stream = load(CLICK_SFX); a.volume_db = -8.0; a.unit_size = 1.0; a.max_distance = 6.0   # (fix9cguns) an audible switch
	if is_inside_tree(): add_child(a); a.play(); a.finished.connect(a.queue_free)
const CLICK_SFX := "res://assets/sfx/guns/gun_switch_click_1.ogg"

func use() -> void:
	if str(K.get("type", "sight")) in ["laser", "light"]: toggle()
func use_release() -> void: pass

func powered() -> bool:
	return on and (mounted_on != null and is_instance_valid(mounted_on) or is_picked_up() or desktop_held)

# ---- the LASER: the dot = where THE SHOT lands (firearms.gd predict_impact — the bullet's own parabola, mask and exclusions) ----
const FirearmsS := preload("res://scripts/firearms.gd")
const DOT_MRAD := 1.2                ## the dot's size (a real visible laser ≈ 0.5–1 mrad; VR pixels: 1.2)
const DOT_MIN_M := 0.004
var beam: MeshInstance3D = null
var dot: MeshInstance3D = null
var dot_at := Vector3.INF            ## (tests) the dot's world point this frame (INF = no dot)
var dot_hit := false                 ## (tests) the dot is ON a surface (else the beam ends at its max range)
var laser_rays := 0                  ## (tests) predict_impact ray steps last frame
func _build_laser() -> void:
	var col: Color = K.get("color", Color(1, 0.1, 0.05))
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var bc: Color = K.get("beam_col", col)                                  # (b9rails2) the PEQ's IR-style beam: wide + pale
	m.albedo_color = Color(bc.r, bc.g, bc.b, float(K.get("beam_a", 0.35))); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam = MeshInstance3D.new(); beam.name = "LaserBeam"; beam.top_level = true
	var bm := BoxMesh.new(); bm.size = Vector3(float(K.get("beam_w", 0.0012)), float(K.get("beam_w", 0.0012)), 1.0); bm.material = m; beam.mesh = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; beam.visible = false; add_child(beam)
	var dm := StandardMaterial3D.new(); dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; dm.albedo_color = col
	dm.emission_enabled = true; dm.emission = col; dm.emission_energy_multiplier = 3.0; dm.no_depth_test = false
	dot = MeshInstance3D.new(); dot.name = "LaserDot"; dot.top_level = true
	var sm := SphereMesh.new(); sm.radius = 0.5; sm.height = 1.0; sm.radial_segments = 8; sm.rings = 4; sm.material = dm; dot.mesh = sm
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; dot.visible = false; add_child(dot)

## the ray the laser draws: mounted ⇒ the gun's SHOT (its muzzle, its cartridge, and THE SHOT'S direction: fire_dir — zeroed to the gun's
## iron sights since gfshoulder-1123, DK-GF-7; NOT the bore: the M16A4's dot sat 6 cm off the impact at 6 m and 29 m off on the ground at 40 m,
## fix9batt-1125 b9rails L1) ; loose in a hand ⇒ straight out of my emitter
func laser_target(space: PhysicsDirectSpaceState3D) -> Dictionary:
	var g = mounted_on
	if g != null and is_instance_valid(g) and g.has_method("muzzle_world") and g.get("mech") != null:
		var cart: Dictionary = g.mech.cart
		var sd: Vector3 = g.fire_dir() if g.has_method("fire_dir") else g.bore_dir()
		return FirearmsS.predict_impact(space, g.muzzle_world(), sd, cart, FirearmsS.shot_ex(g))
	var o: Vector3 = global_transform * (K.lens as Vector3)
	return FirearmsS.predict_impact(space, o, -global_basis.z, {"v0": 1000.0, "drop": false, "life_s": 0.3}, [get_rid()])

func _laser_tick() -> void:
	if beam == null: return
	if not powered() or not is_inside_tree():
		beam.visible = false; dot.visible = false; dot_at = Vector3.INF; dot_hit = false
		return
	var r := laser_target(get_world_3d().direct_space_state)
	laser_rays = int(r.steps)
	var from: Vector3 = global_transform * (K.lens as Vector3)
	var to: Vector3 = r.at
	dot_at = to; dot_hit = bool(r.hit)
	var d := from.distance_to(to)
	if d > 0.01:
		beam.visible = true
		beam.global_transform = Transform3D(Basis.looking_at(to - from, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT), (from + to) * 0.5)
		beam.scale = Vector3(1, 1, d)
	dot.visible = dot_hit
	if dot_hit:
		var cam := get_viewport().get_camera_3d()
		var dc: float = cam.global_position.distance_to(to) if cam else d
		dot.global_transform = Transform3D(Basis().scaled(Vector3.ONE * maxf(DOT_MIN_M, DOT_MRAD * 0.001 * dc)), to + (r.n as Vector3) * 0.002)

# ---- the LIGHT: a spot along my axis (shadowed while on, capped — _light_tick; range ~ a real 500–1000 lm weapon light's useful throw) ----
var spot: SpotLight3D = null
func _build_light() -> void:
	spot = SpotLight3D.new(); spot.name = "WeaponLight"
	var T: Dictionary = light_tier(kind)                                    # (attach9c) the tier: cheap / standard / good / flood
	spot.position = K.lens as Vector3; spot.spot_range = float(T.range); spot.spot_angle = float(T.angle); spot.spot_attenuation = float(T.atten)
	spot.light_energy = float(T.energy); spot.light_color = T.color; spot.shadow_enabled = false; spot.visible = false
	add_child(spot)

## (9HF-31, Zeke VR 11-28 "the light on the gun stand lights the pillar BEHIND it") a switched-on light CASTS SHADOWS — capped: only the
## SHADOW_CAP lit weapon lights nearest the camera (the one in my hand first: it is ~0.5 m from the eye) pay the extra depth pass over
## their cone; Settings ▸ Graphics ▸ Shadows off ⇒ none. Guard: harness unit/light_shadow_unit.gd
const SHADOW_CAP := 2
const ShadowQ := preload("res://scripts/shadow_quality.gd")
static var _lit: Array = []
func _light_tick() -> void:
	if spot == null: return
	spot.visible = powered()
	_lit = _lit.filter(func(l): return is_instance_valid(l) and l.is_inside_tree() and l.visible)
	if spot.visible and not _lit.has(spot): _lit.append(spot)
	var cam := get_viewport().get_camera_3d()
	spot.shadow_enabled = spot.visible and ShadowQ.lights_on() and shadow_rank(spot, _lit, cam.global_position if cam else Vector3.ZERO) < SHADOW_CAP
## how many of `lit` are nearer `at` than `l`
static func shadow_rank(l: Node3D, lit: Array, at: Vector3) -> int:
	var d := l.global_position.distance_squared_to(at); var n := 0
	for o in lit: if o != l and (o as Node3D).global_position.distance_squared_to(at) < d: n += 1
	return n

# ---- the SCOPE attachment: the bolt sniper's scope (firearm.gd _build_scope / _scope_tick — BONELAB ScopeManager's gate: the eye within
# 1 m + looking down it, every 2nd frame), its camera looking along my ZEROED aim — so the crosshair = the bore at the zero range ----
const RifleHoldS := preload("res://scripts/rifle_hold.gd")
const SCOPE_RES := 512
const SCOPE_RELIEF := 0.08
const SCOPE_SKIP := 1
var lens_mesh: MeshInstance3D = null
var _lens_m: ShaderMaterial = null
var _scope_vp: SubViewport = null
var _scope_cam: Camera3D = null
var _scope_k := 0
var _scope_b := Basis()
var scope_live_frames := 0           ## (tests)
var scope_renders := 0               ## (tests) frames it asked for a render
var scope_head := Callable()         ## (tests) → the eye's Transform3D (else the gun's head / the camera)
static var force_viewport := false   ## (tests) build the SubViewport headless too (the picture path is wired + flips per look)
func scope_cam_fov() -> float:
	var app := rad_to_deg(2.0 * atan(float(K.get("scope_r", 0.016)) / SCOPE_RELIEF))
	return RifleHoldS.scope_fov(app, float(K.get("zoom", 4.0)))

func _build_scope_lens() -> void:
	lens_mesh = MeshInstance3D.new(); lens_mesh.name = "ScopeLens"
	var q := QuadMesh.new(); q.size = Vector2.ONE * float(K.scope_r) * 2.0; lens_mesh.mesh = q
	lens_mesh.position = (K.lens as Vector3) + Vector3(0, 0, 0.001)
	_lens_m = ShaderMaterial.new(); _lens_m.shader = load("res://scripts/scope_lens.gdshader")
	_lens_m.set_shader_parameter("fov_tan", tan(deg_to_rad(scope_cam_fov()) * 0.5))
	_lens_m.set_shader_parameter("app_tan", float(K.scope_r) / SCOPE_RELIEF); _lens_m.set_shader_parameter("relief", SCOPE_RELIEF)
	_lens_m.set_shader_parameter("box_clear", RifleHoldS.BOX_CLEAR); _lens_m.set_shader_parameter("box_black", RifleHoldS.BOX_BLACK)
	_lens_m.set_shader_parameter("relief_tol", RifleHoldS.RELIEF_TOL)
	lens_mesh.material_override = _lens_m; lens_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lens_mesh)
	if DisplayServer.get_name() == "headless" and not force_viewport: return
	_scope_vp = SubViewport.new(); _scope_vp.name = "ScopeView"; _scope_vp.size = Vector2i(SCOPE_RES, SCOPE_RES)
	_scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED; _scope_vp.use_xr = false
	_scope_cam = Camera3D.new(); _scope_cam.fov = scope_cam_fov(); _scope_cam.far = RifleHoldS.SCOPE_FAR_M; _scope_cam.near = 1.0
	_scope_vp.add_child(_scope_cam); add_child(_scope_vp)
	_lens_m.set_shader_parameter("view", _scope_vp.get_texture())

## the picture's camera: at the objective, looking along the ZEROED aim (my aim_local), up = my up
func scope_cam_xf() -> Transform3D:
	var f: Vector3 = (global_basis * aim_local).normalized()
	return Transform3D(Basis.looking_at(f, global_basis.y), global_transform * (K.obj as Vector3))

func _eye():
	if scope_head.is_valid(): return scope_head.call()
	var g = mounted_on
	if g != null and is_instance_valid(g) and g.has_method("_head"):
		var hd = g._head()
		if hd is Transform3D and g.has_method("dom_eye") and g.is_inside_tree(): return Transform3D((hd as Transform3D).basis, g.dom_eye(hd))
		return hd
	return null

func _scope_tick() -> void:
	if _lens_m == null: return
	var hd = _eye()
	var eye_w: Vector3 = global_transform * (K.lens as Vector3)
	var fwd: Vector3 = (global_basis * Vector3.FORWARD).normalized()
	var live: bool = mounted_on != null and hd is Transform3D and RifleHoldS.scope_live((hd as Transform3D).origin, -(hd as Transform3D).basis.z, eye_w, fwd)
	if hd is Transform3D: _lens_m.set_shader_parameter("shadow", RifleHoldS.eye_box_shadow_7a((hd as Transform3D).origin, eye_w, -fwd, SCOPE_RELIEF))
	_lens_m.set_shader_parameter("live", live)
	if not live:
		if _scope_vp: _scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	scope_live_frames += 1
	if RifleHoldS.scope_render_now(_scope_k, SCOPE_SKIP):
		scope_renders += 1; _scope_b = global_basis.orthonormalized()
		if _scope_cam: _scope_cam.global_transform = scope_cam_xf()
		if _scope_vp:
			var mc := get_viewport().get_camera_3d()
			if mc: _scope_cam.cull_mask = RifleHoldS.scope_cull(mc.cull_mask)
			_scope_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_scope_k += 1
	_lens_m.set_shader_parameter("delta", RifleHoldS.scope_delta(_scope_b, global_basis))

# ---- (b9rails2) the 40 mm UNDER-BARREL: one chamber (firearm.gd ubgl_* — the gun it's clamped to loads + fires it) ----
const UBGL_BREECH := Vector3(0, 0.050, 0.090)     ## (attach9b) the barrel's rear face on the M203-class model (axis y 0.050, barrel z −0.19..0.09)
const UBGL_MUZZLE := Vector3(0, 0.050, -0.1900)
var rounds := 0                      ## a 40 mm in the tube (0 / 1)
var _sfx := {}
const UBGL_SFX := {"shot": "real_7b/grenade_launcher_launch", "dry": "gun_dryfire_2", "load": "gun_shell_insert_1"}
func play_sfx(ev: String) -> void:
	if not UBGL_SFX.has(ev) or not is_inside_tree(): return
	if not _sfx.has(ev):
		var n: String = UBGL_SFX[ev]
		var a := AudioStreamPlayer3D.new(); a.name = "Sfx_" + ev
		a.stream = load(("res://assets/sfx/" + n if n.contains("/") else "res://assets/sfx/guns/" + n) + ".ogg")
		a.position = UBGL_MUZZLE if ev == "shot" else UBGL_BREECH
		a.unit_size = 6.0 if ev == "shot" else 1.5; a.max_db = 4.0 if ev == "shot" else 0.0
		add_child(a); _sfx[ev] = a
	(_sfx[ev] as AudioStreamPlayer3D).play()

func _process(_dt: float) -> void:
	match str(K.get("type", "sight")):
		"laser": _laser_tick()
		"light": _light_tick()
		"scope": _scope_tick()

func scope_view_texture():
	return _lens_m.get_shader_parameter("view") if _lens_m else null

func state() -> Dictionary:
	return {"id": prop_id, "kind": kind, "docked": docked, "held": is_picked_up() or desktop_held,
		"mounted_on": mounted_on.prop_id if mounted_on != null and is_instance_valid(mounted_on) else "",
		"aim": [snappedf(aim_local.x, 1e-5), snappedf(aim_local.y, 1e-5), snappedf(aim_local.z, 1e-5)],
		"type": str(K.get("type", "sight")), "on": on, "powered": powered(), "dot": [dot_at.x, dot_at.y, dot_at.z] if dot_at != Vector3.INF else null, "dot_hit": dot_hit,
		"scope": {"live": scope_live_frames, "renders": scope_renders},
		"at": [global_position.x, global_position.y, global_position.z], "up": [global_basis.y.x, global_basis.y.y, global_basis.y.z], "emit": [(global_transform * (K.lens as Vector3)).x, (global_transform * (K.lens as Vector3)).y, (global_transform * (K.lens as Vector3)).z],
		"light": spot != null and spot.visible, "beam": beam != null and beam.visible, "rounds": rounds}
