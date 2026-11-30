extends "res://scripts/prop.gd"
const RidEx := preload("res://scripts/kit/rid_exceptions.gd")   ## (gfenergy-1124) RID-level exceptions that outlive their body
## THE GUN (guns6b-1114, DK-49 / 6B step 1) — ONE class for every modern firearm, BONELAB's way (research/bonelab_bas_deep_2026-11-13.md
## §3 + §4, grab_snap_and_bow_2026-11-13.md §A.2.3.1). LEARN + REWRITE: our own code from the numbers in those docs.
## What makes THIS one a 9 mm service pistol is data (data/firearms/firearms.json) + its model (props/service_pistol, Poly Haven CC0).
##
## ═══ HOW IT WORKS ═══
## · MECHANISM = firearm_mech.gd (pure, unit-tested): trigger hysteresis 0.5/0.1, cycle rate, chamber NONE/LIVE/SPENT, a slide
##   that is a 1-D VALUE (not a joint), magazine in/out with a platform tag, lock back on empty.
## · GRIPS: the pistol grip (the trigger hand) and the SLIDE (a second hand on the serrations at the back of the slide). A hand
##   on the slide does not steer the gun: its motion along the bore, in the gun's frame, IS the slide position (§3.5) — pull it
##   fully back ⇒ the round/case in the chamber flies out and the hammer cocks; let it go home ⇒ the next round is fed.
## · MAGAZINE = its own prop (firearm_mag.gd) that seats in the MAGWELL (magwell.gd, a socket): bring it to the bottom of the grip
##   on the magwell line and push — past the insert depth it LEAVES your hand and seats (BONELAB's force-detach). The eject
##   button (g7a-1115: HOLD B/Y on the hand holding the gun — A is jump; desktop/bot: op eject) drops it out; a hand can also pull a seated mag out.
## · FIRE: one IMPULSE at the muzzle, J = 4 × bullet momentum (§3.3, 11.5 N·s for the 9 mm), straight back along the bore +
##   a tiny sideways jitter. Held, it acts on the gun + the holding hand(s) as one rigid lump (BONELAB's gun is jointed to a
##   1.65 kg hand rigidbody): the muzzle sits ABOVE the grip, so the same impulse is a torque ⇒ the muzzle RISES on its own;
##   two hands = twice the hand mass and a longer lever ⇒ about half the flip. The hold then pulls it back (that's recovery).
## · BULLET: the SERVER flies it (firearms.gd): stepped rays with gravity, damage × v/v0, penetration, health via damage.gd.
## · IRON SIGHTS = the model's own front post + rear notch; SIGHT ASSIST (handgun, §3.6): when your eye looks down the sights
##   within 15° of the bore, the hold target turns the last few degrees to line them up (0.6 strength, eased).
## · SOUND per event: shot (4 real 9 mm recordings, round-robin), dry click, slide back, slide home, mag in, mag out.
## · (shotgun6b-1114) THE PUMP SHOTGUN is the same class: LAYOUT[gun_id] says where its muzzle, grips, port and parts are.
##   Its second grip is the FORE-END (the pump): a hand on it still SUPPORTS + aims the gun (rifle-style, BONELAB's pump hands
##   over to the rifle controller when it isn't moving), and its motion along the bore IS the pump value (0 forward … 1 back,
##   stroke slide_m 9 cm): BACK throws the spent hull out of the port, FORWARD feeds the next shell from the tube. No
##   magazine: a SHELL (firearm_shell.gd) pushed nose-first into the LOADING PORT under the receiver leaves the hand and goes
##   into the tube, one at a time (4 max). A shot = 9 PELLETS in a 2° cone (each one server-flown → damage.gd "bullet");
##   recoil = ONE impulse 4 × 9 × 3.5 g × 400 = 50.4 N·s on the gun + both hands.
## · (rifle6b-1114) THE RIFLES are the same class too: the ASSAULT RIFLE (the armory's AR-181, 5.56, 30-round STANAG mag, a
##   FIRE SELECTOR semi ⇄ auto on B/Y, a side charging knob = the slide value, a red dot) and the BOLT SNIPER (Poly Haven bolt
##   rifle CC0, 7.62×54R, 5-round box, the BOLT = the slide value but manual: back ejects, forward feeds; a 3.5× scope).
##   Both have a SUPPORT grip under the fore-end: with two hands the gun follows the LINE BETWEEN THE HANDS (BONELAB's
##   VirtualController — the grab driver's aim), and past HARD desync (0.58 arm lengths / 142°) the support hand is torn off;
##   the STOCK rests on your SHOULDER: a contact on a chest patch that slides with the aim (BONELAB RifleVirtualController — rifle_hold.gd; a pivot, never a lock), a
##   soft turn only for a butt OFF the chest. SCOPE: a SubViewport camera (fov = eye fov / zoom) on the lens, rendered only when
##   your head is within 1 m and looking down it (dot > 0.85), every 2nd frame, the stale picture turned by how far the scope
##   moved since (BONELAB ScopeManager); eye relief = a shadow when your eye is off the lens axis. RED DOT: a shader on the glass
##   that draws the dot along the BORE direction from wherever your eye is — parallax-free, no extra render.
const FirearmMech := preload("res://scripts/firearm_mech.gd")
const RifleHold := preload("res://scripts/rifle_hold.gd")
const GunFx := preload("res://scripts/gun_fx.gd")       ## (g7a-1115) the visible shot: flash + sparks + smoke (pooled)
const SfxDuck := preload("res://scripts/sfx_duck.gd")
const GLB := "res://props/service_pistol/service_pistol.glb"
## my frame (measured on the prepped model — props/service_pistol/SOURCE.md): origin = middle of the grip, muzzle −Z, up +Y
const MUZZLE := Vector3(0.0, 0.066, -0.175)
const REAR_SIGHT := Vector3(0.0, 0.0835, 0.010)
const FRONT_SIGHT := Vector3(0.0, 0.0827, -0.160)
const MAG_RAKE_DEG := 12.18
const MAG_SEAT := Vector3(-0.0003, 0.0049, 0.002)             ## the seated magazine's centre
const MAG_TOP := 0.048                                         ## its plug point: the top of the magazine body, along its +Y
const PORT := Vector3(0.016, 0.07, -0.02)                      ## the ejection port (right side of the slide)
const SLIDE_GRIP := Vector3(0.0, 0.068, 0.018)                 ## the rear serrations
## (int6b-1114) every grip names its 6A HOLD POSE (hold_poses.gd): trigger hand "pistol", fore-end/pump/support "rifle_fore";
## the slide / charging knob / bolt stay untagged ⇒ "handle". Without it every working gun fell back to "handle" (the static armory guns had them).
## (g7a-1115) GRAB ONLY AT THESE (prop.gd grip_only): reach measured at the PALM — BONELAB's grab targets are 1–2 cm spheres reached by a
## 9 cm hover sphere (research/bonelab_bullets_guns_2026-11-15.md §3.1) ⇒ main grip 8 cm, slide 6 cm (it wins when nearer: small handle);
## a CUPPING support grip under the trigger guard that only a SECOND hand takes (BONELAB 1911 secondaryGripPoint).
const GRIPS := [{"at": Vector3(0.0, 0.0, 0.004), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.977, -0.211), "edge": Vector3.FORWARD, "reach": 0.08, "pose": "pistol"},
	{"at": SLIDE_GRIP, "curl": Vector2(0.7, 0.6), "reach": 0.06, "slide": true},
	{"at": Vector3(0.0, -0.035, -0.03), "curl": Vector2(0.85, 0.8), "reach": 0.07, "second_only": true}]
## (shotgun6b-1114) every gun's geometry, in ITS model's frame (muzzle −Z, up +Y). The pistol's constants above stay (tests read them).
## pump_shotgun: props/pump_shotgun (the armory's Remington M31 by minghau, CC BY 4.0, cut into Frame + Pump: tools/pump_shotgun/
## split_pump.py) — measured from the cut's bounds + research/shotgun6b_1114/cut_sheet.jpg: barrel axis (0.012, 0.052), muzzle at
## z −0.875; fore-end centre (0.008, 0.026, −0.575), 19 cm long; ejection port on the RIGHT of the receiver (+X) at z −0.33;
## loading port under the receiver ahead of the trigger guard; wrist of the stock behind the trigger at z −0.165.
const SG_MUZZLE := Vector3(0.012, 0.052, -0.875)
const SG_PUMP := Vector3(0.008, 0.026, -0.575)
const SG_LOAD_PORT := Vector3(0.009, 0.006, -0.335)
## (d7b-sounds-1115, list: 7B) the REAL action sounds (assets/sfx/real_1115, ASSETS.md there): a "sfx" name that is a full
## res:// path is used as-is, a bare name is assets/sfx/guns/<name>.ogg. New events: lock (the slide/bolt catches open on the
## last round) · release (the slide drops / the bolt catch is hit) · hand_home (a HAND rode the slide/handle home — the AR's
## charging handle; a self-cycled shot keeps "chamber") · rack+ / chamber+ (a LAYER played with rack / chamber: the pump
## shotgun's receiver shuck over its fore-end) · case (the brass / hull hitting the floor: one picked at random, pitch ±8 %).
const R7 := "res://assets/sfx/real_1115/"
const CASES := [R7 + "casing_drop.ogg", R7 + "casing_drop_2.ogg"]
const LAYOUT := {
	"service_pistol": {"glb": GLB, "muzzle": MUZZLE, "rear": REAR_SIGHT, "port": PORT, "slide": SLIDE_GRIP, "com": Vector3(0.0, 0.035, -0.035),
		"grips": GRIPS, "magwell": true, "round": "Round", "part": "Slide", "shot_db": 2.0,   # (mp5snd-1127) the PPQ take sits 3.2 dB under the AR (build_report_c ref) — up to near it (peaks stay ≤ +3.5 heard)
		"why": "a 9 mm service pistol with a loaded magazine (data/firearms/firearms.json — Walther P38 class: 800 g + mag)",
		"sfx": {"shots": ["gun_pistol_ppq_1", "gun_pistol_ppq_2", "gun_pistol_ppq_3", "gun_pistol_ppq_4"], "dry": "gun_dryfire_2", "rack": "gun_chamber_3",
			"chamber": "gun_chamber_1", "mag_in": "gun_mag_in_1", "mag_out": "gun_mag_out_2",
			"lock": R7 + "pistol_slide_lock.ogg", "release": R7 + "pistol_slide_release.ogg", "case": CASES}},
	"pump_shotgun": {"glb": "res://props/pump_shotgun/pump_shotgun.glb", "muzzle": SG_MUZZLE, "rear": Vector3(0.012, 0.072, -0.22),
		"port": Vector3(0.029, 0.05, -0.33), "slide": SG_PUMP, "com": Vector3(0.006, 0.018, -0.29), "load_port": SG_LOAD_PORT,
		"load_into": Vector3(0.0, 0.6, -0.8),           # a shell goes in nose-first: UP through the port and FORWARD into the tube
		"trigger_at": Vector3(0.0030, -0.0040, -0.2260),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 4.3 cm up the grip axis, 4.4 cm forward (base grip)
		"grips": [{"at": Vector3(0.003, -0.012, -0.165), "curl": Vector2(0.95, 0.9), "axis": Vector3(0.0, 0.8, -0.6), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": SG_PUMP, "curl": Vector2(0.85, 0.8), "reach": 0.11, "slide": true, "pose": "barrel_grip", "axis": Vector3.FORWARD, "len": 0.14, "r": 0.026, "seat": "surface", "solo": true, "roll": {"ref": Vector3.DOWN, "acc": 120.0, "held": 30.0}}],
		"magwell": false, "round": "shell", "part": "Pump", "shot_db": 2.0,
		"stock": Vector3(0.003, -0.025, 0.065),          # (d7b-rest-1115) butt plate y −0.11..0.05 ends z 0.125 (COL_butt) ⇒ 0.06 in from its end (BONELAB)
		"why": "a Remington Model 31 class pump shotgun, empty tube (data/firearms/firearms.json: 3.2 kg)",
		"sfx": {"shots": ["gun_shotgun_model12_1", "gun_shotgun_model12_2", "gun_shotgun_nova_1", "gun_shotgun_nova_2"], "dry": "gun_dryfire_2",
			"rack": "gun_shotgun_pump_back", "chamber": "gun_shotgun_pump_fwd", "load": "gun_shell_insert_1",   # (gfmisc-1123, DK-GF-9; BONELAB §4.4: slidePull = RackBack, slideRelease = RackForward) ONE recorded pump (gun_shotgun_pump_2: clacks at 0.13 + 0.39 s) cut in two — back at the latch, forward at home; no layers (each stroke played 2 clacks + a layer = ~4 per pump)
			"case": [R7 + "shotgun_shell_drop.ogg"]}},   # (d7b-sounds-1115) the hull hits the floor   # (sn7a-1116: d7b-sounds-1115 0f6043c's pump split) the receiver shuck LAYERED on the fore-end: back stroke = back half, home = forward half
	# (rifle6b-1114) props/assault_rifle: the armory's "AR-181" by Frostoise (CC BY 4.0) cut into Frame + the right-side charging
	# KNOB ("Bolt") + a separate 30-round magazine (tools/rifle6b/cut_rifles.py; research/rifle6b_1114/cut_sheet.jpg) — the armory's
	# own frame (muzzle −Z): suppressor z −0.645..−0.447 on the bore y 0.082; magazine (0, −0.060, −0.182), 18 cm tall, straight;
	# pistol grip z −0.04..0.04 under the receiver; handguard y 0.045..0.11 over z −0.46..−0.23; stock to z 0.205; rail top y 0.132.
	"assault_rifle": {"glb": "res://props/assault_rifle/assault_rifle.glb", "mag_glb": "res://props/assault_rifle/assault_rifle_mag.glb",
		"muzzle": Vector3(0.0, 0.082, -0.645), "rear": Vector3(0.0, 0.150, -0.20), "port": Vector3(0.03, 0.08, -0.15),
		"slide": Vector3(0.024, 0.078, -0.202), "com": Vector3(0.0, 0.05, -0.15),
		# (gfgrab-1123, DK-GF-6 — Zeke VR 11-23 22:14:59 "the AR grip sits the gun too LOW in the hand: the index finger is NOT over the
		# trigger") MEASURED: a mid-plane (|x| < 4 mm) section of the drawn model in the grip's frame puts the trigger blade 6.5–8 cm up the
		# grip axis (5 mm cells; the same section reproduces the service pistol's Trigger node at 4.2 cm); the guns Zeke finds right sit
		# 4.2 (service pistol) / 5.0 (Deagle) / 6.2 (AK) cm. The grip point moves 1.5 cm UP its axis ⇒ the trigger at ~5.7 cm.
		# Was at (0, −0.05, 0). Guard: harness unit/gfgrab_unit.gd G1 (trigger height per gun). Needs Zeke's headset check.
		"trigger_at": Vector3(0.0, 0.0063, -0.0576),   # the blade: 7.25 cm up the OLD grip axis point, 3.5 cm ahead of it (section)
		"grips": [{"at": Vector3(0.0, -0.0359, -0.0051), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.94, -0.34), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0.024, 0.078, -0.202), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0.0, 0.073, -0.37), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.24, "r": 0.022, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip"}],
		"magwell": true, "mag_seat": Vector3(0.0, -0.0599, -0.1817), "mag_rake": 0.0, "mag_top": 0.0914, "mag_kind": "ar_30",
		"round": "brass556", "part": "Bolt", "stock": Vector3(0.0, 0.05, 0.145), "shot_db": 0.0,
		"optic": "red_dot", "dot_at": Vector3(0.0, 0.150, -0.215),
		# (s7b-1116, list 7B) the flat-top PICATINNY RAIL: top y 0.132 (rifle6b's measure), clear between the front sight tower (z −0.44..−0.42,
		# up to y 0.153) and the rear sight (z −0.10..−0.09) — MEASURED: tools/s7b_sights top-height profile of the model. A rail sight
		# mounted here replaces the built-in red dot (it hides while one is on). TWO clear spans: a raised base (y ≤ 0.138, |x| ≤ 9 mm — under
		# the built-in dot) stands on the rail at z −0.26..−0.20 (unit s7b R2 found it: 10 of its vertices inside a sight at z −0.28)
		# (b9rails-1123) the REAR span ends at z −0.130, not −0.105: the rail top is flat (0.1315) only to −0.132, then RAMPS up into the rear
		# sight's base (0.1340 at −0.128 … 0.1364 at −0.100 — ray profile of the model, unit b9rails_unit G1) ⇒ a sight slid fully back sank
		# up to 3.4 mm into it (G1 red: "rail top +0.0034 m from the declared line")
		"rail": {"y": 0.132, "z": [-0.415, -0.130], "spans": [[-0.415, -0.262], [-0.203, -0.130]]},
		"why": "an AR-15/M4 class carbine with a loaded 30-round magazine (data/firearms/firearms.json: 3.4 kg)",
		"sfx": {"shots": ["gun_rifle_ar15_1", "gun_rifle_ar15_2", "gun_rifle_ar15_3", "gun_rifle_ar15_4"], "tail": "real_1116/gun_shot_tail", "dry": "gun_dryfire_1",
			"rack": R7 + "rifle_charging_pull.ogg", "hand_home": R7 + "rifle_charging_release.ogg",   # (7B: was the gun_chamber_2 stand-in)
			"chamber": "gun_chamber_1", "mag_in": "gun_mag_in_2", "mag_out": "gun_mag_out_1", "selector": "gun_switch_click_1",
			"lock": R7 + "rifle_bolt_release.ogg", "release": R7 + "rifle_bolt_release.ogg", "case": CASES}},
	# (m16model-1124, DK-9-3, Deploy 9B) the M16A4 SERVICE RIFLE — "low-poly FN M16A4" by D_U (Sketchfab, CC BY 4.0, CREDITS.txt), cut by
	# tools/m16model/cut_m16a4.py (props/m16a4/SOURCE.md): origin under the trigger pin, bore y 0.045, muzzle z −0.6466, butt z 0.3564 =
	# 1,003 mm overall. EVERY point below is MEASURED on that mesh (the cut script's MEASURE lines + ray profiles):
	#   irons: the rear flip-up's aperture RING centre (0, 0.1122, 0.0274) and the front sight POST's tip — a 2 mm flat at (0, 0.1061, −0.4693)
	#   between the FSB's ears (the ears top out at 0.110: NOT the post) ⇒ the model's iron line drops 6.1 mm over 0.497 m (12.3 mrad: its post is
	#   ~6 mm low against a co-witnessed real A4). sight_back/sight_front = those two (gfshoulder-1123 DK-GF-7's keys: fire_dir() meets the
	#   sight line at ZERO_M once that lands — the BONELAB firepoint-to-the-sights rule; on a base without it the shot runs straight down the
	#   bore ≈ 61 cm HIGH at 50 m over the irons — harness unit/b9rails_unit Z1–Z3).
	#   rails: the model's OWN slots (ray profiles): the receiver rail top y 0.0773, 11 slots at 10.07 mm from z −0.1049; the handguard's
	#   quad rail at 11.35 mm (the model's pitch — not MIL-STD's 10.01) from z −0.4204 on every face; tops 32.3 / 29.6 / 29.6 / 28.4 mm
	#   (top / left / right / under) off the bore, each centred on it. "slot0" + "pitch" ⇒ an attachment clicks only INTO a slot you see.
	#   magazine: the model's own (props/m16a4/m16a4_mag.glb, kind m16_30, platform stanag_556 — any STANAG fits) seated where the model had it.
	"m16a4": {"glb": "res://props/m16a4/m16a4.glb", "mag_glb": "res://props/m16a4/m16a4_mag.glb",
		"muzzle": Vector3(0.0, 0.045, -0.6466), "rear": Vector3(0.0, 0.1122, 0.0274), "front": Vector3(0.0, 0.1061, -0.4693),
		"sight_back": Vector3(0.0, 0.1122, 0.0274), "sight_front": Vector3(0.0, 0.1061, -0.4693), "port": Vector3(0.016, 0.045, -0.066),
		"slide": Vector3(0.0, 0.069, 0.064), "com": Vector3(0.0, 0.03, -0.12),
		# (fix9b-1126, Deploy 9B) the D_U model swap (m16model-1124) dropped the stand-in's Trigger node + COL_ proxies ⇒ gfgrab G1 "trigger
		# unknown", g7a GA9 "Box_Frame = 97 % of the gun's AABB" (one auto box round the whole Frame). The trigger blade MEASURED on a mid-plane
		# slice (harness tools/trigger_stills.gd SLICE=0.004 + a 4 mm vertex raster in the grip frame): 5.2 cm up the grip axis, 3.0 cm forward
		# (just under the trigger pin at the origin). Colliders = AUTHORED prims (the one-mesh-model rule of the smg/AK/MP5/Deagle…) from the
		# Frame's measured z-profile (barrel z −0.647..−0.477 y 0.033..0.057; FSB to y 0.110; handguard z −0.45..−0.13 y 0.017..0.077 x ±0.030;
		# receiver + well z −0.14..0.08 y −0.037..0.077; pistol grip y −0.107..−0.037; A2 stock to z 0.356) — colfit then shrinks each to the
		# drawn mesh (data/firearms/colliders_fit.json rebaked). Guards: harness unit/gfgrab_unit G1, unit/g7a_guns_unit GA9/GD1 + GA10.
		"trigger_at": Vector3(0.0, -0.0287, -0.0040),
		"prims": [{"box": Vector3(0.024, 0.026, 0.17), "at": Vector3(0.0, 0.045, -0.562)}, {"box": Vector3(0.022, 0.09, 0.04), "at": Vector3(0.0, 0.065, -0.47)},
			{"box": Vector3(0.06, 0.062, 0.32), "at": Vector3(0.0, 0.047, -0.29)}, {"box": Vector3(0.05, 0.132, 0.22), "at": Vector3(0.0, 0.028, -0.03)},
			{"box": Vector3(0.034, 0.072, 0.064), "at": Vector3(0.0, -0.072, 0.064)}, {"box": Vector3(0.038, 0.073, 0.055), "at": Vector3(0.0, 0.0265, 0.1275)},
			{"box": Vector3(0.038, 0.092, 0.055), "at": Vector3(0.0, 0.017, 0.1825)}, {"box": Vector3(0.040, 0.110, 0.055), "at": Vector3(0.0, 0.008, 0.2375)},
			{"box": Vector3(0.044, 0.137, 0.092), "at": Vector3(0.0, -0.0055, 0.311)}],   # the A2 stock in 4 steps: its belly slopes y 0.003 (z 0.11) → −0.073 (z 0.30)
		"grips": [{"at": Vector3(0.0, -0.055, 0.050), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.83, -0.56), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0.0, 0.069, 0.064), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0.0, 0.045, -0.285), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.26, "r": 0.030, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip"}],
		"magwell": true, "mag_seat": Vector3(0.0, -0.0523, -0.0701), "mag_rake": 0.0, "mag_top": 0.091, "mag_kind": "m16_30",
		"round": "brass556", "part": "Bolt", "stock": Vector3(0.0, 0.015, 0.29), "shot_db": 0.0,
		# the receiver rail (slots z −0.1049..−0.0042; the flip-up rear sight stands behind z 0.002) = the TOP sight rail every rail sight fits
		# the flip-up rear sight's LEAF (node RearSight, origin on its hinge (0, 0.0935, 0.0274)) folds flat (+90°: its top goes back, under a
		# scope's eyepiece: the leaf then lies at y ≤ 0.0955, the 4x's eyepiece bottom is 0.0963) while a rail attachment reaches back past z 0.002
		"fold": {"node": "RearSight", "deg": 90.0, "from_z": 0.002},
		"rail": {"y": 0.0773, "z": [-0.1100, 0.0010], "slot0": -0.1049, "pitch": 0.01007},
		# the quad rail's four faces (rail ends = the first/last slot ± half a pitch); what fits = the footprint rule (kit/rail_fit.gd)
		"rails": [{"name": "RailFore", "slot": "top", "bore_y": 0.045, "d": 0.0323, "z": [-0.4261, -0.1538], "slot0": -0.4204, "pitch": 0.011345},
			{"name": "RailLeft", "slot": "left", "bore_y": 0.045, "d": 0.0296, "z": [-0.3694, -0.1425], "slot0": -0.4204, "pitch": 0.011345},
			{"name": "RailRight", "slot": "right", "bore_y": 0.045, "d": 0.0296, "z": [-0.3694, -0.1425], "slot0": -0.4204, "pitch": 0.011345},
			{"name": "RailUnder", "slot": "under", "bore_y": 0.045, "d": 0.0284, "z": [-0.4261, -0.1425], "slot0": -0.4204, "pitch": 0.011345}],
		"why": "an M16A4 service rifle with a loaded 30-round magazine (data/firearms/firearms.json: 3.99 kg)",
		"sfx": {"shots": ["gun_rifle_ar15_1", "gun_rifle_ar15_2", "gun_rifle_ar15_3", "gun_rifle_ar15_4"], "tail": "real_1116/gun_shot_tail", "dry": "gun_dryfire_1",
			"rack": R7 + "rifle_charging_pull.ogg", "hand_home": R7 + "rifle_charging_release.ogg",
			"chamber": "gun_chamber_1", "mag_in": "gun_mag_in_2", "mag_out": "gun_mag_out_1", "selector": "gun_switch_click_1",
			"lock": R7 + "rifle_bolt_release.ogg", "release": R7 + "rifle_bolt_release.ogg", "case": CASES}},
	# (rifle6b-1114) props/bolt_sniper: Poly Haven "Bolt Action Rifle 7.62" (CC0), turned muzzle −Z, origin at the stock's wrist,
	# cut into Frame (+ its PU scope) + Bolt + a 5-round box + Round (tools/rifle6b/cut_rifles.py): muzzle z −0.916 on the bore y ~0.078;
	# the scope tube x −0.007, y 0.104 over z −0.167 (objective) .. −0.059 (eyepiece); bolt handle on the right at the rear of the bolt.
	"bolt_sniper": {"glb": "res://props/bolt_sniper/bolt_sniper.glb", "mag_glb": "res://props/bolt_sniper/bolt_sniper_mag.glb",
		"muzzle": Vector3(0.0, 0.078, -0.916), "rear": Vector3(-0.0005, 0.1159, -0.059), "port": Vector3(0.02, 0.075, -0.12),
		# (gfgrab-1123, DK-GF-5 — Zeke VR 11-23 22:41 "the grab ball is NOT on the bolt ball") the bolt KNOB, MEASURED: the bolt part's outer
		# 6 mm band centroid (0.037, 0.056, −0.095), outer face x 0.040 ⇒ ball centre ≈ (0.034, 0.056, −0.095); was (0.035, 0.05, −0.05) = 4.5 cm
		# behind the ball (harness unit/gfgrab_unit.gd P1 measured 3.7 cm off the mesh)
		"slide": Vector3(0.034, 0.056, -0.095), "com": Vector3(0.0, 0.04, -0.15),
		"trigger_at": Vector3(0.0000, 0.0154, -0.0278),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 4.9 cm up the grip axis, 2.3 cm forward (base grip)
		"grips": [{"at": Vector3(0.0, -0.01, 0.02), "curl": Vector2(0.95, 0.9), "axis": Vector3(0.0, 0.8, -0.6), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "musket"},
			{"at": Vector3(0.034, 0.056, -0.095), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0.0, 0.05, -0.26), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.14, "r": 0.02, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip"}],
		"magwell": true, "mag_seat": Vector3(0.0, 0.0149, -0.1188), "mag_rake": 0.0, "mag_top": 0.0259, "mag_kind": "bolt_5",
		"round": "Round", "part": "Bolt", "stock": Vector3(0.0, 0.0, 0.255), "shot_db": 3.0, "bolt_axis": Vector3(0.0, 0.066, 0.0),
		"optic": "scope", "scope_eye": Vector3(-0.0005, 0.1159, -0.059), "scope_obj": Vector3(-0.0005, 0.1159, -0.163), "scope_r": 0.0066,
		# (fix9cguns, Zeke VR 11-26 14:10 "I CAN'T SHOVE IT INTO MY FACE … can't bring it all the way back") a CHEEK-WELD relief: at 8 cm the
		# clear eye box sat −4…+4 cm right over the trigger palm (eyepiece z −0.059, palm z +0.02) — the controller in the chin. 16 cm puts it
		# 4–12 cm behind the hand like the railgun's (fine in the headset); the lens keeps its glass, the 3.5× is unchanged. Guard gfshoulder A3.
		"scope_relief": 0.16,
		# (7A W7, w7_handlook_1116) MEASURED from the model (scratch scope_glass.py on props/bolt_sniper/bolt_sniper.glb, Blender headless, + a
		# back-view still): the eyepiece GLASS is a 13.4 mm disc centred (−0.0005, 0.1159) at z −0.065, recessed ~6 mm inside a knurled ring
		# (inner r 6.3–6.7 mm, outer r 8.2 mm) whose rear face is z −0.059; the objective glass is at z −0.163. The old lens (r 16 mm at
		# (−0.007, 0.107)) was 2.4× the eyepiece and ~1 cm down-left of its axis: a big disc hanging off the scope (Zeke "black disc not the
		# size of the scope"). scope_r = the ring's inner radius ⇒ the lens fills the eyepiece. Magnification stays 3.5× (scope_cam_fov
		# divides the lens's apparent angle), but the picture is now ~9.4° across at 8 cm relief (was 22.6°) — the real glass size; HEADSET check.

		"why": "a Mosin-Nagant 91/30 PU class bolt rifle with its scope and a loaded 5-round box (data/firearms/firearms.json: 4.5 kg)",
		"sfx": {"shots": ["gun_rifle_mosin_1", "gun_rifle_mosin_2", "gun_rifle_mosin_3", "gun_rifle_mosin_4"], "tail": "real_1116/gun_shot_tail", "dry": "gun_dryfire_2",
			"rack": R7 + "bolt_action_open.ogg", "chamber": R7 + "bolt_action_close.ogg", "lock": "gun_switch_click_1",   # (fix9cguns) the turn-down lock click   # (7B: the real Mosin bolt, was chamber_3 / chamber_2)
			"mag_in": "gun_mag_in_1", "mag_out": "gun_mag_out_2", "case": CASES}},
	# ═══ (x7a-1115, list 7A — Zeke 11-15 #3: "make them WORK … BONELAB-style") THE FIVE BENCHED GUNS, back from the static exhibits ═══
	# Models: the armory's own (credited, CC BY 4.0), cut + re-oriented by tools/x7a_guns/cut_guns.py into props/<id>/ (SOURCE.md there).
	# Points measured on 5 cm-grid side renders of each cut (the cut script's report has them). Colliders: ≤ 4 AUTHORED boxes each
	# ("prims", the g7a perf rule — never a hull per piece). Energy guns: no case, no slide, no magazine — a cell readout ON the gun.
	# SMG: "SMG-M32" (Frostoise) — 9 mm, 32-round mag (its own 'Cartridge' part, raked forward), the right-side charging KNOB = the
	# slide value (6 cm), a support grip under the handguard; the trigger hand wraps the slanted bar between the thumbhole and the trigger
	# opening (7.4 cm long, raked 17° forward — the model has no conventional pistol grip).
	"smg": {"glb": "res://props/smg/smg.glb", "mag_glb": "res://props/smg/smg_mag.glb",
		"muzzle": Vector3(0.0, 0.066, -0.449), "rear": Vector3(0.0, 0.145, -0.07), "port": Vector3(0.018, 0.07, -0.11),   # (tf7a-1116, Zeke: the chambered round sat ~2 cm ABOVE the bore at y 0.09) on the bore: muzzle y 0.066 + the 4 mm chamber_point offset
		"slide": Vector3(0.024, 0.082, -0.053), "com": Vector3(0.0, 0.05, -0.10),
		"sight_back": Vector3(0, 0.1577, -0.111), "sight_front": Vector3(0, 0.1606, -0.209),   # (gfpolish-1124, DK-GF-7 sight audit: tools/sight_profile.gd centreline + ±4 mm cuts, 1 mm inside the tops) rear blade top 0.1587 (x -4 mm ear) at z -0.111, front post tip 0.1616 at z -0.209: the sight line +1.69 deg above the bore (shot low) => fire_dir() zeroes the shot to it at ZERO_M
		"trigger_at": Vector3(0.0000, 0.0426, -0.0192),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 1.7 cm up the grip axis, 1.6 cm forward (base grip) => the grip point moves 2.5 cm DOWN its axis: trigger 1.7 -> 4.2 cm up (the service pistol's)
		"grips": [{"at": Vector3(0.0, 0.0071, 0.0082), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.96, -0.29), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},   # the slanted bar between the thumbhole and the trigger opening (zoomed render 00:20)
			{"at": Vector3(0.024, 0.082, -0.053), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0.0, 0.07, -0.28), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.08, "r": 0.016, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip", "solo": true, "roll": {"ref": Vector3.DOWN, "acc": 90.0, "held": 50.0}}],
		"magwell": true, "mag_seat": Vector3(0.0, -0.0263, -0.1008), "mag_rake": 0.0, "mag_top": 0.0752, "mag_kind": "smg_32",
		"round": "brass9", "part": "Bolt", "stock": Vector3(0.0, 0.06, 0.15), "shot_db": 3.0,
		# (s7b-1116, list 7B) its top rail: y 0.1344, clear only BETWEEN its fixed irons (front post z −0.214..−0.196, rear sight −0.115..−0.04,
		# both ~2.5 cm tall — MEASURED from the model's loose pieces) = 8.1 cm: the small sights fit, the 9.6–10.5 cm ones don't (refused)
		"rail": {"y": 0.1344, "z": [-0.196, -0.115]},
		"prims": [{"box": Vector3(0.034, 0.11, 0.46), "at": Vector3(0.0, 0.09, -0.09)}, {"box": Vector3(0.026, 0.04, 0.12), "at": Vector3(0.0, 0.066, -0.39)},
			{"box": Vector3(0.03, 0.12, 0.05), "at": Vector3(0.0, 0.0, 0.135)}, {"box": Vector3(0.03, 0.06, 0.04), "at": Vector3(0.0, 0.03, -0.005)}],
		"why": "an MP5-class 9 mm submachine gun with a loaded 32-round magazine (data/firearms/firearms.json: 3.0 kg)",
		"sfx": {"shots": ["real_1116/smg_shot", "guns8e2/smg_shot_2", "guns8e2/smg_shot_3"], "dry": "gun_dryfire_1", "rack": "gun_chamber_2",   # (sn7a-1116) a real P90-class shot (was the PPQ ×1.08)
			"chamber": "gun_chamber_1", "mag_in": "gun_mag_in_2", "mag_out": "gun_mag_out_1", "selector": "gun_switch_click_1"}},
	# REVOLVER: "Revolver Navy Colt 1851" (johanpindeville) — its drum cut out as "Cylinder" (axis (0.0046, 0.0464) ∥ the bore): it TURNS
	# 60° a shot (double action) and SWINGS OUT to the left on a crane (CYL_PIVOT, 90° about the bore) — B/Y tap opens/closes, B/Y hold
	# with it open = the ejector rod (every case flies), a hand on the cylinder pulled back 3 cm opens it / pushed home closes it; loose
	# .38 rounds go in nose-first at the open cylinder's face, one at a time (the shotgun's loading-port path). No self-cycling.
	# (gn7a-1116, list 7A — Zeke 11-16 "some other ones as well") the REVOLVER's body is now a COLT PYTHON ("GameReady: Colt Python Revolver" by
	# HYQQM, CC BY 4.0 — a real swing-out crane: Cylinder = drum + ejector star + rod + crane, cut by tools/gn7a_guns/cut.py); x7a's mechanics kept,
	# its chamber circle is per-layout now (cyl_r / cyl_bore_deg / cyl_z — the Navy's were the CYL_* constants).
	"revolver": {"glb": "res://props/revolver/revolver.glb",
		# (fix9cguns, Zeke VR 11-26 14:06 "COCKEYED") the model recut UPRIGHT (tools/gn7a_guns/cuts.json _roll): the crane line + the swung-out port/load_port turned with it (+21.8° about cyl_axis)
		"muzzle": Vector3(0.0005, 0.0685, -0.256), "rear": Vector3(0.0005, 0.083, -0.06), "port": Vector3(-0.0271, 0.0381, -0.07),
		"slide": Vector3(-0.018, 0.0565, -0.088), "com": Vector3(0, 0.04, -0.08),
		"trigger_at": Vector3(0.0000, 0.0132, -0.0718),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 4.8 cm up the grip axis, 5.5 cm forward (base grip)
		"grips": [{"at": Vector3(0, 0, 0), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.86, -0.51), "edge": Vector3.FORWARD, "reach": 0.08, "pose": "pistol"},
			{"at": Vector3(-0.018, 0.0565, -0.088), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true}],
		"magwell": false, "round": "brass38", "part": "Cylinder", "shot_db": 1, "load_port": Vector3(-0.0271, 0.0381, -0.064), "load_into": Vector3(0.0, 0.0, -1.0), "cyl_axis": Vector2(0, 0.0565), "cyl_pivot": Vector2(-0.0044, 0.0338), "cyl_r": 0.012, "cyl_bore_deg": 90, "cyl_z": -0.088,
		"prims": [{"box": Vector3(0.03, 0.09, 0.06), "at": Vector3(0, 0, 0)}, {"box": Vector3(0.038, 0.05, 0.12), "at": Vector3(0, 0.055, -0.06)}, {"box": Vector3(0.016, 0.035, 0.15), "at": Vector3(0.0005, 0.07, -0.18)}],
		"why": "a Colt Python class six-shot double-action revolver (.38 Special loads in a .357 Magnum cylinder), empty (data/firearms/firearms.json: 1.2 kg)",
		"sfx": {"shots": ["real_1116/revolver_shot", "guns8e2/revolver_shot_2", "guns8e2/revolver_shot_3"], "dry": "gun_dryfire_2", "rack": "real_1116/revolver_cyl_open",   # (sn7a-1116) real shot + crane clicks (int7a: kept on gn7a's Colt Python body)
			"chamber": "real_1116/revolver_cyl_close", "load": "gun_shell_insert_1"}},
	# (w12-1116, list 7A, Zeke 11-15 20:29 "can't shoot it ⇒ not on the rack" / 20:39 "bring the working laser pistol over") LP-1, the
	# AURELION light-division LASER PISTOL: the rack's own model (props/armory/laser_pistol — build_armory.sh: origin = the top of the
	# grip, muzzle −Z, real size) on the energy pipeline (x7a): a 12-shot CELL, semi-auto, the laser rifle's cyan bolt, the readout on
	# the top strap facing the shooter. Points measured on a 1:2500 orthographic side render + vertex slices (front face y −0.015…0.105,
	# the emitter line mid-face y ≈ 0.06; the grip y −0.087…−0.03, raked ~26°).
	"laser_pistol": {"glb": "res://props/armory/laser_pistol/laser_pistol.glb", "muzzle": Vector3(0.0, 0.06, -0.236), "rear": Vector3(0.0, 0.104, -0.03),
		"port": Vector3(0.0, 0.07, -0.12), "slide": Vector3(0.0, -0.03, -0.004), "com": Vector3(0.0, 0.03, -0.09),
		"trigger_at": Vector3(0.0000, -0.0063, -0.0519),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 4.2 cm up the grip axis, 3.3 cm forward (base grip)
		"grips": [{"at": Vector3(0.0, -0.03, -0.004), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.9, -0.43), "edge": Vector3.FORWARD, "reach": 0.08, "pose": "pistol"}],
		"magwell": false, "energy": true, "round": "", "part": "", "shot_db": -3.0,
		"rail": {"y": 0.1029, "z": [-0.176, -0.130], "pitch": 0.0113},   # (fix9cguns, Zeke VR 11-26 14:12 "LP-1 also has a TOP RAIL meant for a very short sight") MEASURED (1 mm ray grid): two edge rails y 0.1029 at |x| 8–11 mm over a 5 mm channel, cross-ribs at z −0.172/−0.161/−0.150/−0.138 (pitch 11.3 mm, not Picatinny) over z −0.176…−0.130 = 4 slots
		"readout": Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35.0)), Vector3(0.0, 0.107, -0.04)), "beam": Color(0.35, 0.85, 1.0),   # (guns8c-1121) 7 mm over the top strap (MEASURED y 0.100), was 1.2 cm
		"prims": [{"box": Vector3(0.052, 0.136, 0.266), "at": Vector3(0.0, 0.038, -0.103)}, {"box": Vector3(0.03, 0.06, 0.05), "at": Vector3(0.0, -0.058, 0.004)}],
		"why": "the AURELION LP-1 laser pistol (game): a built-in cell, no cartridge (data/firearms/firearms.json: 1.0 kg)",
		"sfx": {"shots": ["real_1116/laser_rifle_shot", "guns8e2/laser_pistol_shot_2", "guns8e2/laser_pistol_shot_3"], "rack": "", "chamber": "", "shot_pitch": 1.2, "dry": "gun_dryfire_1"}},   # (int7a: w12 × sn7a) the laser rifle's real bolt, pitched up — no synth pew left on any gun (sounds7a_unit G3)
	# LASER RIFLE (Aurelion light division): "Sci Fi Assault rifle laser blaster" (Artem.Goyko) — the source faced +Z and the armory gripped
	# it by its magazine (FORE sat on the stock): turned 180°, origin at the pistol grip. A 30-shot CELL (full auto), cyan bolts.
	"laser_rifle": {"glb": "res://props/laser_rifle/laser_rifle.glb", "muzzle": Vector3(0.0, 0.208, -0.7875), "rear": Vector3(0.0, 0.245, -0.07),
		"port": Vector3(0.0, 0.16, -0.12), "slide": Vector3(0.0, 0.055, -0.008), "com": Vector3(0.0, 0.13, -0.2),
		"trigger_at": Vector3(0.0000, 0.1058, -0.0885),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 7.7 cm up the grip axis, 5.6 cm forward (base grip) => the grip point moves 1.9 cm UP its axis: trigger 7.7 -> 5.8 cm up
		"grips": [{"at": Vector3(0.0, 0.0727, -0.0150), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.93, -0.37), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},   # mid-grip (zoomed render 00:21)
			{"at": Vector3(0.0, 0.119, -0.45), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.20, "r": 0.024, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip"}],
		"magwell": false, "energy": true, "round": "", "part": "", "stock": Vector3(0.0, 0.13, 0.09), "shot_db": -2.0,
		"readout": Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35.0)), Vector3(0.0, 0.228, 0.005)), "beam": Color(0.35, 0.85, 1.0),   # (guns8c-1121) ON the rear receiver top (MEASURED y 0.221), was hovering 3 cm over it
		# (lf7a-1116) the body box runs on to z −0.745 (was −0.60): the barrel/muzzle (z −0.79..−0.62, y 0.09..0.22, MEASURED by vertex
		# coverage) had NO collider — 15 % of the mesh's vertices > 2 cm outside every box, worst 18.8 cm (propfit F1). The last 4 cm
		# tip (y 0.19..0.22 only) stays outside: a box reaching it would poke ~10 cm below it (F3)
		"prims": [{"box": Vector3(0.05, 0.13, 0.765), "at": Vector3(0.0, 0.16, -0.3625)}, {"box": Vector3(0.03, 0.10, 0.06), "at": Vector3(0.0, 0.04, 0.005)},
			{"box": Vector3(0.03, 0.15, 0.08), "at": Vector3(0.0, 0.03, -0.26)}, {"box": Vector3(0.04, 0.10, 0.10), "at": Vector3(0.0, 0.13, 0.06)}],
		"why": "the AURELION laser rifle (game): a built-in cell, no cartridge (data/firearms/firearms.json: 3.2 kg)",
		"sfx": {"shots": ["real_1116/laser_rifle_shot", "guns8e2/laser_rifle_shot_2", "guns8e2/laser_rifle_shot_3"], "rack": "", "chamber": "", "dry": "gun_dryfire_1"}},   # (sn7a-1116) a real blaster bolt (was the laser synth)
	# RAIL GUN (Heavy Arms): "Sci-fi rifle M13-Gaus" (irons) — the source was UPSIDE DOWN (its scope hung under it): turned 180° about X,
	# origin at the pistol grip. Hold the trigger 0.6 s (the rails charge — the readout fills), then a 72 N·s slug; 4 per cell.
	# (gfshoulder-1123, DK-GF-11 "railgun scope = solid GREEN", Zeke VR 11-23 22:25) the model's scope has two glass discs painted bright green
	# in its texture (albedo #7bd865 + a green emission) and NO optic entry fed them a picture. MEASURED on the mesh (harness unit/gfscope_unit
	# finds the glass by colour at test time): the eyepiece GLASS face is a disc centre (0.0016, 0.1945) r 8.2 mm at z 0.0008 (a green-tinted rim
	# out to ~16 mm sits 4 mm deeper — housing, left as modelled); objective (0.001, 0.195) r 11 mm at z −0.185 — the tube is parallel to the bore. Now the bolt sniper's scope path (BONELAB ScopeManager gate: eye ≤ 1 m + dot ≥ 0.85, every 2nd frame).
	"railgun": {"glb": "res://props/railgun/railgun.glb", "muzzle": Vector3(0.0, 0.038, -0.86), "rear": Vector3(0.0016, 0.1945, 0.0008),
		# (b9rails2-1124, Zeke 11-24 09:0x "the zoomed picture must FILL the ~1.5 cm green painted ring around the glass too") the green
		# paint is the 8.2 mm glass face AND a conical rim (faces 30° off the axis, z −2.3..−0.7 mm) out to r 16.7 mm — MEASURED by colour on
		# the mesh (tools/b9rails2/rg_ring.gd; the housing wall stands at r 19 mm). scope_r = the ring's OUTER radius + 0.5 mm (the 12-gon rim
		# showed a green sliver at 16.7 on the eye still, tools/b9rails2/rg_eye_still.gd) ⇒ the lens (a circle,
		# scope_lens.gdshader) covers every green pixel; the magnification is unchanged (scope_cam_fov divides the lens's apparent angle).
		# GUARD: harness unit/gfscope_unit G3.
		"optic": "scope", "scope_eye": Vector3(0.0016, 0.1945, 0.0008), "scope_obj": Vector3(0.001, 0.195, -0.185), "scope_r": 0.0172,
		"port": Vector3(0.0, 0.06, -0.2), "slide": Vector3(0.0, -0.03, 0.0), "com": Vector3(0.0, 0.03, -0.25),
		"trigger_at": Vector3(0.0000, 0.0204, -0.0693),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 7.1 cm up the grip axis, 4.8 cm forward (base grip) => the grip point moves 1.3 cm UP its axis: trigger 7.1 -> 5.8 cm up
		"grips": [{"at": Vector3(0.0, -0.0178, -0.0044), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.94, -0.34), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0.0, 0.014, -0.45), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.20, "r": 0.034, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip"}],
		"magwell": false, "energy": true, "round": "", "part": "", "stock": Vector3(0.0, 0.03, 0.30), "shot_db": 4.0,
		"readout": Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35.0)), Vector3(0.0, 0.141, 0.10)), "beam": Color(0.75, 0.9, 1.0),   # (guns8c-1121) on the receiver top BEHIND the scope (MEASURED y 0.134 at z 0.06..0.14); it was at z −0.06 UNDER the scope (top 0.21) — buried, blocked from the eye
		"prims": [{"box": Vector3(0.07, 0.12, 0.72), "at": Vector3(0.0, 0.04, -0.46)}, {"box": Vector3(0.05, 0.12, 0.36), "at": Vector3(0.0, 0.04, 0.12)},
			{"box": Vector3(0.03, 0.09, 0.05), "at": Vector3(0.0, -0.045, 0.0)}, {"box": Vector3(0.04, 0.05, 0.22), "at": Vector3(0.0, 0.18, -0.09)}],
		"why": "the HEAVY ARMS rail gun (game): a charged cell, a tungsten slug (data/firearms/firearms.json: 6.5 kg)",
		"sfx": {"shots": ["real_1116/railgun_fire", "guns8e2/railgun_shot_2", "guns8e2/railgun_shot_3"], "charge": "real_1116/railgun_charge", "rack": "", "chamber": "", "dry": "gun_dryfire_2"}},   # (sn7a-1116)
	# ENERGY CANNON (Heavy Arms) — (gn7a-1116) its body is now "Plasma Rifle" by Manny Ruiz (CC BY 4.0, props/heavy_cannon/SOURCE.md): a real
	# pistol grip + vertical foregrip + stock (x7a's was a pedestal turret with two added dowel handles). x7a's mechanics kept: hold 1.0 s, a slow
	# fat plasma bolt, 3 per cell — now shouldered (it has a stock).
	"heavy_cannon": {"glb": "res://props/heavy_cannon/heavy_cannon.glb",
		"muzzle": Vector3(0, 0.21, -0.59), "rear": Vector3(0, 0.36, 0), "port": Vector3(0, 0.2, -0.3),
		"slide": Vector3(0, 0, 0), "com": Vector3(0, 0.15, -0.15),
		"trigger_at": Vector3(0.0000, 0.0578, -0.0298),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 6.5 cm up the grip axis, 0.2 cm forward (base grip) => the grip point moves 3 cm BACK onto the handle bar (it sat in the finger slot) + 0.5 cm up: trigger 6.5/0.2 -> 6.0 up / 3.2 cm fwd
		"grips": [{"at": Vector3(0.0, 0.0174, 0.0249), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.9, -0.43), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0, 0.02, -0.34), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.97, -0.22), "reach": 0.12, "support": true, "pose": "handle"}],   # (int7a: w7 × gn7a) a VERTICAL FOREGRIP is a bar in the fist = B&S HandleDefault ⇒ "handle" (w7 measured the old turret's bar; this one is unmeasured)
		"magwell": false, "energy": true, "round": "", "part": "", "stock": Vector3(0, 0.19, 0.34), "shot_db": 6, "readout": Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35.0)), Vector3(0, 0.325, 0.11)), "beam": Color(1, 0.45, 0.15),   # (guns8c-1121) 7 mm over the flat rear deck (MEASURED y 0.318 at z 0.07..0.15); was at z 0.05, 2.3 cm over a slope
		"prims": [{"box": Vector3(0.13, 0.34, 0.95), "at": Vector3(0, 0.24, -0.125)}, {"box": Vector3(0.035, 0.11, 0.05), "at": Vector3(0, -0.02, 0)}, {"box": Vector3(0.035, 0.11, 0.04), "at": Vector3(0, 0, -0.34)}],
		"why": "the HEAVY ARMS energy cannon (game): a charged cell, a plasma bolt (data/firearms/firearms.json: 9.0 kg)",
		"sfx": {"shots": ["real_1116/plasma_cannon_fire", "guns8e2/heavy_cannon_shot_2", "guns8e2/heavy_cannon_shot_3"], "shot_pitch": 1.0, "charge": "real_1116/railgun_charge", "charge_pitch": 0.8, "rack": "", "chamber": "", "dry": "gun_dryfire_2"}},   # (sn7a/sn7b-1116 real sounds, kept on gn7a's plasma-rifle body)

	# ═══ (gn7a-1116, list 7A) NEW GUNS from Sketchfab CC BY 4.0 (each props/<id>/SOURCE.md; cut by tools/gn7a_guns/cut.py from cuts.json, points in
	# tools/gn7a_guns/spec.py — one source for this table and the check stills). Each source faced +Z (backwards) and was turned 180°. ═══
	# (gfshoulder-1123, DK-GF-7 "MP5 shoots LOW", Zeke VR 11-23) the MP5 MODEL is pitched ~10° nose-up against our −Z bore: its sights,
	# MEASURED on the mesh centreline (harness unit/gfzero_unit re-checks them against the vertices), are the rear drum APERTURE centre
	# (0, 0.163, 0.005) and the front hood RING centre (0, 0.2285, −0.37) (post tip 0.227–0.228) ⇒ the sight line climbs 9.8° over the bore, so
	# lining up the sights pointed the −Z bore ~10° low. BONELAB fires along a firePointTransform AUTHORED to the sights' zero (BG §1) ⇒
	# "sight_front" + "sight_back": the shot leaves along the line that meets the sight line at ZERO_M (fire_dir()).
	"mp5": {"glb": "res://props/mp5/mp5.glb", "mag_glb": "res://props/mp5/mp5_mag.glb",
		"muzzle": Vector3(0, 0.194, -0.437), "rear": Vector3(0, 0.177, 0.02), "sight_back": Vector3(0, 0.163, 0.005), "sight_front": Vector3(0, 0.2285, -0.37), "port": Vector3(0.02, 0.198, -0.135),
		"slide": Vector3(-0.025, 0.185, -0.315), "com": Vector3(0, 0.12, -0.12),
		"trigger_at": Vector3(0.0000, 0.0360, -0.0770),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 6.8 cm up the grip axis, 5.1 cm forward (base grip) => the grip point moves 0.4 cm UP its axis: trigger 6.8 -> 6.4 cm up (in band; 1.0 cm made a support hand on the fore-end take the charging knob 2.9 cm away: guns8e4 A2)
		"grips": [{"at": Vector3(0.0, 0.0035, -0.0019), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.88, -0.47), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(-0.025, 0.185, -0.315), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0, 0.17, -0.33), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.14, "r": 0.03, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip", "roll": {"ref": Vector3.DOWN, "acc": 90.0, "held": 30.0}}],
		"magwell": true, "mag_seat": Vector3(0, 0.0125, -0.2284), "mag_rake": 0.0, "mag_top": 0.093, "mag_kind": "mp5_30", "round": "", "part": "Bolt", "stock": Vector3(0, 0.082, 0.235), "shot_db": 3.5,
		# (lf7a-1116) + the LOWER RECEIVER box (trigger group/mag-well housing, z −0.15..−0.05, y 0.01..0.10): it had no collider —
		# 11.3 % of the mesh surface > 2 cm outside every box, worst 8.5 cm (propfit F1) → 4.5 %, worst 5.2; its faces 7/218 > 2 cm off the mesh
		"prims": [{"box": Vector3(0.05, 0.11, 0.54), "at": Vector3(0, 0.155, -0.175)}, {"box": Vector3(0.03, 0.11, 0.06), "at": Vector3(0, -0.01, -0.005)}, {"box": Vector3(0.05, 0.15, 0.16), "at": Vector3(0, 0.04, 0.175)},
			{"box": Vector3(0.03, 0.09, 0.10), "at": Vector3(0, 0.055, -0.10)}],
		"why": "an MP5A3 class 9 mm submachine gun with a loaded 30-round curved magazine (data/firearms/firearms.json: 3.1 kg)",
		# (fix9cguns, Zeke VR 11-26 "I just hear the gun CLICKING"): the per-shot bolt click out-played a thin 0.2 s shot (+ a bassless
		# Grease-gun take) ⇒ the report +3.5 dB (= the AR, sounds7c L3), the rifle tail, a real SMG take. Guard: gun_keep_unit R1.
		"sfx": {"shots": ["real_1116/mp5_shot", "guns8e2/smg_shot_2"], "tail": "real_1116/gun_shot_tail", "dry": "gun_dryfire_1", "rack": "gun_chamber_2", "chamber": "gun_chamber_1", "mag_in": "gun_mag_in_2", "mag_out": "gun_mag_out_1", "selector": "gun_switch_click_1"}},   # (sn7c-1116) a real 9 mm SMG shot (was the PPQ ×1.04)
	"ak47": {"glb": "res://props/ak47/ak47.glb", "mag_glb": "res://props/ak47/ak47_mag.glb",
		"muzzle": Vector3(0, 0.086, -0.61), "rear": Vector3(0, 0.134, -0.227), "port": Vector3(0.02, 0.1, -0.17),
		# (gfgrab-1123, DK-GF-5) the charging KNOB, MEASURED: the handle part's outer 6 mm band centroid (0.026, 0.091, −0.203), outer face x 0.028
		# ⇒ (0.024, 0.091, −0.203); was (0.026, 0.098, −0.215) — 1.2 cm off the drawn knob (gfgrab_unit P1)
		"slide": Vector3(0.024, 0.091, -0.203), "com": Vector3(0, 0.05, -0.2),
		"grips": [{"at": Vector3(0, 0, 0), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.9, -0.43), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0.024, 0.091, -0.203), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0, 0.09, -0.32), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.12, "r": 0.024, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip", "solo": true, "roll": {"ref": Vector3.DOWN, "acc": 120.0, "held": 30.0}}],
		"magwell": true, "mag_seat": Vector3(-0.0045, -0.0224, -0.1825), "mag_rake": 0.0, "mag_top": 0.0993, "mag_kind": "ak_30", "round": "", "part": "Bolt", "stock": Vector3(0, 0.068, 0.243), "shot_db": 1.5,
		"prims": [{"box": Vector3(0.05, 0.1, 0.56), "at": Vector3(0, 0.088, -0.337)}, {"box": Vector3(0.045, 0.11, 0.33), "at": Vector3(0, 0.053, 0.108)}, {"box": Vector3(0.03, 0.1, 0.05), "at": Vector3(0, -0.007, 0.003)}],
		"why": "an AKM class 7.62×39 rifle with a loaded 30-round magazine (data/firearms/firearms.json: 3.6 kg)",
		"sfx": {"shots": ["real_1116/ak47_shot", "guns8e2/ak47_shot_2", "guns8e2/ak47_shot_3"], "tail": "real_1116/gun_shot_tail", "dry": "gun_dryfire_1", "rack": "gun_chamber_2", "chamber": "gun_chamber_1", "mag_in": "gun_mag_in_2", "mag_out": "gun_mag_out_1", "selector": "gun_switch_click_1"}},
	"desert_eagle": {"glb": "res://props/desert_eagle/desert_eagle.glb", "mag_glb": "res://props/desert_eagle/desert_eagle_mag.glb",
		"muzzle": Vector3(0, 0.083, -0.21), "rear": Vector3(0, 0.1, 0.008), "port": Vector3(0.02, 0.09, -0.05),
		# (s7b-1116, list 7B) the Mark XIX's barrel-top rail: y 0.0946 flat z −0.185..−0.095 (MEASURED top-height profile), clear between
		# the front sight (z −0.21..−0.20, y 0.103) and the slide (z ≥ −0.08, top 0.0976 — 3 mm over the rail: nothing may overhang it)
		"rail": {"y": 0.0946, "z": [-0.193, -0.083]},   # (front −0.193: the front sight's base reaches back to z −0.1942 — unit s7b R2)
		# (b9rails2-1124, DK-9-2 — Zeke 11-24 "Deagle: small laser/light yes, under-barrel grenade launcher no") the dust cover's UNDER rail,
		# MEASURED on the model (tools/b9rails2/rail_scan.gd ray profile): 10 slots at 10.33 mm from z −0.1870 to −0.0940, its face y 0.0453
		# (37.7 mm under the bore); ends = the first/last slot ± half a pitch. What fits is the footprint rule (kit/rail_fit.gd), not a list.
		"rails": [{"name": "RailUnder", "slot": "under", "bore_y": 0.083, "d": 0.0377, "z": [-0.1922, -0.0888], "slot0": -0.1870, "pitch": 0.01033}],
		"slide": Vector3(0, 0.085, 0.015), "com": Vector3(0, 0.05, -0.05),
		"grips": [{"at": Vector3(0, 0, 0), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.95, -0.31), "edge": Vector3.FORWARD, "reach": 0.08, "pose": "pistol"},
			{"at": Vector3(0, 0.085, 0.015), "curl": Vector2(0.6, 0.5), "reach": 0.06, "slide": true},
			{"at": Vector3(0, 0.005, -0.055), "curl": Vector2(0.85, 0.8), "reach": 0.07, "second_only": true}],
		"magwell": true, "mag_seat": Vector3(0, 0.0094, -0.0059), "mag_rake": 0.0, "mag_top": 0.0635, "mag_kind": "deagle_8", "round": "", "part": "Slide", "shot_db": 3,
		"prims": [{"box": Vector3(0.034, 0.07, 0.28), "at": Vector3(0, 0.069, -0.075)}, {"box": Vector3(0.038, 0.1, 0.06), "at": Vector3(0, 0.005, 0.01)}, {"box": Vector3(0.02, 0.03, 0.05), "at": Vector3(0, 0.03, -0.05)}],
		"why": "a Desert Eagle Mark XIX class .44 Magnum pistol with a loaded 8-round magazine (data/firearms/firearms.json: 2.0 kg)",
		"sfx": {"shots": ["real_1116/deagle_shot", "guns8e2/deagle_shot_2", "guns8e2/deagle_shot_3"], "dry": "gun_dryfire_2", "rack": "gun_chamber_3", "chamber": "gun_chamber_1", "mag_in": "gun_mag_in_1", "mag_out": "gun_mag_out_2"}},   # (sn7c-1116) a real magnum shot with its tail (was the PPQ ×0.78)
	"pulse_pistol": {"glb": "res://props/pulse_pistol/pulse_pistol.glb",
		"muzzle": Vector3(0, 0.115, -0.243), "rear": Vector3(0, 0.12, 0), "port": Vector3(0, 0.1, -0.1),
		"slide": Vector3(0, 0, 0), "com": Vector3(0, 0.06, -0.08),
		"trigger_at": Vector3(0.0000, 0.0104, -0.0834),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 4.8 cm up the grip axis, 6.9 cm forward (base grip)
		"grips": [{"at": Vector3(0, 0, 0), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.885, -0.465), "edge": Vector3.FORWARD, "reach": 0.08, "pose": "pistol"},
			{"at": Vector3(0, -0.003, -0.111), "curl": Vector2(0.85, 0.8), "reach": 0.07, "second_only": true}],
		"rail": {"y": 0.1535, "z": [-0.195, -0.107]},   # (fix9cguns, Zeke VR 11-26 14:02 "the small flashlight won't attach") MEASURED: ribs 0.1548 / grooves 0.1529 (4 mm pitch, not Picatinny) between its sights — the clamp line midway (b9rails G1)
		"magwell": false, "energy": true, "round": "", "part": "", "shot_db": -3, "readout": Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35.0)), Vector3(0, 0.097, 0)), "beam": Color(0.4, 1, 0.5),   # (guns8c-1121) on the rear deck behind the sight block (MEASURED y 0.090), was 2.2 cm over it
		"prims": [{"box": Vector3(0.05, 0.1, 0.29), "at": Vector3(0, 0.095, -0.1)}, {"box": Vector3(0.03, 0.08, 0.05), "at": Vector3(0, -0.005, 0)}, {"box": Vector3(0.03, 0.08, 0.04), "at": Vector3(0, -0.005, -0.11)}],
		"why": "the AURELION pulse pistol (game): a built-in 12-shot cell, no cartridge (data/firearms/firearms.json: 1.4 kg)",
		"sfx": {"shots": ["real_1116/pulse_pistol_zap", "guns8e2/pulse_pistol_shot_2", "guns8e2/pulse_pistol_shot_3"], "rack": "", "chamber": "", "dry": "gun_dryfire_1"}},   # (sn7c-1116) a real laser zap (was the synth pew ×1.35)

	# (gn7a-1116) the NEW MECHANISMS: a LEVER action (Henry, tube-fed .38s: the lever swings down 50° about lever_pivot = the slide value,
	# the hand's throw along slide_dir), a BREAK action (double barrel: barrels tip 30° muzzle-down about the hinge, a round per barrel —
	# L.chambers), and a SWING-OUT single shot (grenade launcher: x7a's revolver crane with ONE chamber, the barrel swings out left 90°
	# — a game choice; its 40 mm grenade explodes past 10 m, firearms.gd explode()).
	"henry_lever": {"glb": "res://props/henry_lever/henry_lever.glb",
		"muzzle": Vector3(0, 0.0435, -0.722), "rear": Vector3(0, 0.065, -0.255), "port": Vector3(0, 0.05, -0.17),
		"slide": Vector3(0, -0.045, -0.06), "com": Vector3(0, 0, -0.2),
		"trigger_at": Vector3(0.0000, -0.0184, -0.1162),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 5.5 cm up the grip axis, 10.4 cm forward (base grip) — NOT moved: the lever loop is worked by this hand's own fingers, and any forward move of the wrist grip steals the lever's grab (colfit KN1 128/200 at 3.9 cm, 144/200 at 1.5 cm); harness gfgrab_unit G1 lists it as a named exception (owed: a lever-action hand design)
		"grips": [{"at": Vector3(0, 0, 0), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.8, -0.6), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0, -0.045, -0.06), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0, 0.02, -0.33), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.22, "r": 0.016, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip"}],
		"magwell": false, "round": "brass38", "part": "Lever", "stock": Vector3(0, -0.04, 0.245), "shot_db": 2, "load_port": Vector3(0.016, 0.015, -0.195), "load_into": Vector3(-0.45, 0, -0.89), "lever_pivot": Vector3(0, 0.005, -0.16), "lever_deg": 50, "slide_dir": Vector3(0, -0.62, -0.78),
		"prims": [{"box": Vector3(0.035, 0.075, 0.64), "at": Vector3(0, 0.0225, -0.405)}, {"box": Vector3(0.045, 0.15, 0.35), "at": Vector3(0, -0.051, 0.09)}],
		"why": "a Henry Big Boy class lever-action rifle in .357 Magnum / .38 Special, a 10-round tube, empty (data/firearms/firearms.json: 3.6 kg)",
		"sfx": {"shots": ["real_1116/lever_rifle_shot", "guns8e2/lever_rifle_shot_2"], "dry": "gun_dryfire_2", "rack": "real_1116/lever_clack_down", "chamber": "real_1116/lever_clack_up", "load": "gun_shell_insert_1"}},   # (sn7c-1116) a real 30-30 lever shot; the lever = the pump shuck halves ×1.2 (was Mosin ×1.12 + pump_1/2)
	"double_barrel": {"glb": "res://props/double_barrel/double_barrel.glb",
		"muzzle": Vector3(0, 0.04, -0.787), "rear": Vector3(0, 0.07, -0.13), "port": Vector3(0, 0.07, -0.14),
		"slide": Vector3(0, 0.06, -0.2), "com": Vector3(0, 0.02, -0.15),
		"sight_back": Vector3(0, 0.0484, -0.297), "sight_front": Vector3(0, 0.0346, -0.760),   # (gfpolish-1124, DK-GF-7 sight audit: tools/sight_profile.gd centreline + ±4 mm cuts, 1 mm inside the tops) breech rib top 0.0494 at z -0.297, front bead 0.0356 at z -0.760: the barrels + rib slope 1.71 deg nose-DOWN vs the -Z bore (shot high; visible on the still) => fire_dir() zeroes the shot to it at ZERO_M
		"trigger_at": Vector3(0.0000, -0.0172, -0.0596),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 2.2 cm up the grip axis, 5.8 cm forward (base grip) => the grip point moves 2.0 cm DOWN its axis: front trigger 2.2 -> 4.2 cm up
		"grips": [{"at": Vector3(0.0, -0.0160, 0.0120), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.8, -0.6), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0, 0.06, -0.2), "curl": Vector2(0.6, 0.5), "reach": 0.05, "slide": true},
			{"at": Vector3(0, 0.03, -0.40), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.08, "r": 0.029, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip"}],
		"magwell": false, "round": "shell", "part": "Barrels", "stock": Vector3(0, -0.03, 0.33), "shot_db": 3, "load_port": Vector3(0, 0.065, -0.14), "load_into": Vector3(0, -0.5, -0.866), "hinge": Vector3(0, 0.005, -0.18), "break_deg": 30, "chambers": [Vector3(-0.0145, 0.04, -0.155), Vector3(0.0145, 0.04, -0.155)], "cyl_axis": Vector2(0, 0.04), "cyl_pivot": Vector2(0, 0.005),
		"prims": [{"box": Vector3(0.045, 0.16, 0.35), "at": Vector3(0, -0.05, 0.175)}, {"box": Vector3(0.06, 0.1, 0.2), "at": Vector3(0, 0.02, -0.1)}, {"box": Vector3(0.06, 0.04, 0.6), "at": Vector3(0, 0.035, -0.45)}],
		"why": "a side-by-side 12 gauge double-barrel shotgun, empty (data/firearms/firearms.json: 3.3 kg)",
		"sfx": {"shots": ["gun_shotgun_model12_1", "gun_shotgun_model12_2", "gun_shotgun_nova_1", "gun_shotgun_nova_2"], "dry": "gun_dryfire_2", "rack": "gun_mag_out_2", "chamber": "real_1116/double_barrel_close", "load": "real_1116/double_barrel_load"}},   # (sn7c-1116) a real shell-in + action-shut (break OPEN stays mag_out_2)
	"grenade_launcher": {"glb": "res://props/grenade_launcher/grenade_launcher.glb",
		# (guns8e5-1122, DK-8E G7 — Zeke VR 11-22 23:03 "find a better grenade launcher, I don't even like it") an M79 ("Grenade-launcher
		# M79" by balaganila, CC BY 4.0, re-cut: tools/gn7a_guns cuts.json — the barrel = the faces SKINNED to the model's own barrel bone).
		# A classic break-open 40 mm: no pistol grip — the trigger hand holds the stock WRIST (origin), the support hand the wooden fore-end
		# UNDER the barrel (a bar along the bore = rifle_fore, not the old vertical foregrip "handle"). Points MEASURED off the cut mesh
		# (scratch slices): bore y 0.029, muzzle z −0.465, breech face z −0.100 (barrel + standing breech meet there), fore-end z −0.21..−0.37
		# y −0.026..0.006, butt z 0.273 (y −0.024..0.091). The hinge = "mesh" ⇒ hinge_from_mesh → (0, −0.007, −0.208) — within 0.6 cm of the
		# source's own Barrel bone head (0, −0.002, −0.205), so the derivation agrees with the author. load_port / load_into = the breech face
		# (0, 0.029, −0.100) / the bore turned −40° about that pin (guard gn7a GN5d recomputes them from the live pin).
		"muzzle": Vector3(0, 0.029, -0.465), "rear": Vector3(0, 0.065, -0.11), "port": Vector3(0, 0.05, -0.10),
		"slide": Vector3(0, 0.06, -0.30), "com": Vector3(0, 0.02, -0.12),
		"sight_back": Vector3(0, 0.0627, -0.130), "sight_front": Vector3(0, 0.0738, -0.461),   # (gfpolish-1124, DK-GF-7 sight audit: tools/sight_profile.gd centreline + ±4 mm cuts, 1 mm inside the tops) rear (folded ladder) top 0.0637 at z -0.130, front blade top 0.0748 at z -0.461: +1.92 deg (shot low) => fire_dir() zeroes the shot to it at ZERO_M
		"trigger_at": Vector3(0.0000, -0.0252, -0.0636),   # (gfpolish-1124, DK-GF-6) the trigger blade centre MEASURED on a mid-plane slice still (tools/trigger_stills.gd SLICE=0.004): 1.8 cm up the grip axis, 6.6 cm forward (base grip) => the grip point moves 2.4 cm DOWN its axis: trigger 1.8 -> 4.2 cm up
		"grips": [{"at": Vector3(0.0, -0.0192, 0.0144), "curl": Vector2(0.95, 0.9), "axis": Vector3(0, 0.8, -0.6), "edge": Vector3.FORWARD, "reach": 0.09, "pose": "pistol"},
			{"at": Vector3(0, 0.06, -0.30), "curl": Vector2(0.85, 0.8), "reach": 0.07, "slide": true, "axis": Vector3.FORWARD, "edge": Vector3.UP, "pose": "rifle_fore"},
			{"at": Vector3(0, 0.01, -0.29), "curl": Vector2(0.9, 0.8), "axis": Vector3.FORWARD, "len": 0.12, "r": 0.019, "seat": "surface", "reach": 0.08, "support": true, "pose": "barrel_grip", "roll": {"ref": Vector3.DOWN, "acc": 90.0, "held": 60.0}}],   # (gripsB) from below: the barrel's top is the break grip
		"magwell": false, "round": "grenade40", "part": "Barrel", "stock": Vector3(0, 0.034, 0.27), "shot_db": 0, "load_port": Vector3(0, 0.0898, -0.1483), "load_into": Vector3(0, -0.6428, -0.766), "hinge": "mesh", "break_deg": 40, "chambers": [Vector3(0, 0.029, -0.152)], "cyl_axis": Vector2(0, 0.029), "cyl_pivot": Vector2(0, -0.007),
		"prims": [{"box": Vector3(0.046, 0.05, 0.365), "at": Vector3(0, 0.029, -0.2825)}, {"box": Vector3(0.04, 0.034, 0.16), "at": Vector3(0, -0.01, -0.29)},
			{"box": Vector3(0.044, 0.107, 0.12), "at": Vector3(0, 0.01, -0.07)}, {"box": Vector3(0.033, 0.135, 0.29), "at": Vector3(0, 0.024, 0.13)}],   # (stock: wrist + butt in ONE box — GN2's ≤ 4; the fit shrinks it to the wood)
		"why": "a single-shot break-open 40 mm grenade launcher (M79 class), empty (data/firearms/firearms.json: 2.8 kg)",
		"sfx": {"shots": ["real_7b/grenade_launcher_launch", "guns8e2/grenade_launcher_shot_2", "guns8e2/grenade_launcher_shot_3"], "dry": "gun_dryfire_2", "rack": "gun_mag_out_2", "chamber": "gun_mag_in_1", "load": "gun_shell_insert_1"}},   # (a7b-1116) a REAL 40 mm launch thoomp (was sn7c's thump cut from an explosion's onset; before that the Nova ×0.6); the burst = firearms.gd BOOM_SFX
}
const HAND_KG := 1.65                ## [BONELAB deep §1.2] the reference avatar's hand rigidbody — the gun is jointed to it
const HAND_I := 0.004                ## kg·m² a hand's own rotational inertia about its centre (≈ a 1.65 kg, 9 cm block) [inf]
## (d7b-rest-1115, Zeke 11-15 answer 1: "YES — BONELAB-style SHOULDER STOCK") A BRACED STOCK takes the kick into the body.
## BONELAB (RifleVirtualController, asm OnVirtualControllerSolve: butt point 0.06 m along the stock, Lerp 10/15 × fixedDeltaTime,
## 0.5 blends, ×5 smoothing) only SOFT-pulls the stock onto the shoulder line; the kick itself is the muzzle impulse on a gun whose
## physical hands hang off a PHYSICAL body — a stock against the chest collider pushes that body. We have no physical torso, so
## the shoulder is a ONE-SIDED CONTACT at the butt with the mass of what it pushes: the butt can't go back INTO the shoulder
## (the contact impulse only ever pushes the gun forward), it may leave it freely. Result (unit stock_unit): the gun's slam back
## along the bore drops by most of the impulse, and the bore sitting ABOVE the butt turns the contact into a torque ⇒ the muzzle
## CLIMBS about the shoulder (real shotgun kick) instead of the 0.7° an unbraced inline gun gets. The camera is NEVER moved
## (comfort rule: nothing moves the player's view without them) — the body's share is reported as `shove_mps` + a haptic thump.
const SHOULDER_KG := 10.0            ## [BONELAB §1.2: chest = 25 % of the torso ≈ 10 kg for a 75 kg avatar] what the butt pushes
const SHOULDER_BRACE_M := 0.08       ## [tune] the stock point this close to the chest patch = BRACED (the soft pull reaches shoulder_m 0.2)
const JITTER := 0.0015               ## [§3.3] sideways ± this × J ÷ min(d², 0.08)
const ASSIST_EASE := 5.0             ## [§3.6] the assist weight eases at 5 × the tick

var gun_id := "service_pistol"
var L: Dictionary = LAYOUT["service_pistol"]   ## my geometry (LAYOUT[gun_id])
var load_port: Node3D = null         ## (pump) where shells go in
var port_mark: MeshInstance3D = null ## (w12) the white dot on the load port (grip_marker.gd; none headless)
var port_mark_shows := 0             ## (tests) ticks the port dot was asked for (counted headless too, like prop.marker_shows)
var port_mark_lit := false           ## (tests) the last ask was BRIGHT (a round in the push-in window)
const PORT_MARK_R := 0.40            ## m: a held round's nose this near an open port shows the dot (dim)
var loads := 0                       ## (tests) shells that went in through my port
var mech                             ## firearm_mech.gd — my copy (the server's copy is the truth: firearms.gd)
var magwell: Node3D
var mag = null                       ## the seated magazine prop (null = none)
var last_recoil := {}                ## (tests) the last kick: J, Δv, Δω, hands
var assist_w := 0.0                  ## the sight assist's current weight (0..0.6)
var eye_source := Callable()         ## (tests) where the eye is (else the camera)
var bot_trigger_hands := 0           ## (tests) a bot holding me says how many hands
var _slide_by: Node3D = null         ## the hand on my slide (XR pickup)
var _slide_src := Callable()         ## (bot) a callable → that hand's world position
var _slide_base := Vector3.ZERO      ## where that hand was (my frame) when it took the slide …
var _slide_start := 0.0              ## … and the slide value then
## (gfmisc-1123, DK-GF-9; BONELAB PumpShotgunVirtualController [spec §4.4]: the pump reads the hand's HANDLE POINT on the grip axis, not the
## wrist) the point of the pump hand that sat ON the pump line when it took it, in that HAND's frame: rolling/twisting the hand about that
## point moves nothing. Plus a turn dead-zone: a tick where the hand turns fast (> PUMP_TURN_RAD_S) while that point barely travels along
## the bore (< PUMP_TURN_AX_M_S) moves the base with it (no pump). A/B: IRIS_PUMP_POINT=0.
const SLING_OVER_M := 0.0015          ## (gfmisc-1123, DK-GF-8) the slingshot's over-travel past the slide catch (Zeke: +1–1.5 mm)
const SLING_SFX := "gun_switch_click_1"   ## (gfmisc) its own click: the slide coming off the catch (the release LEVER keeps pistol_slide_release)
var sling_clicks := 0                 ## (tests)
static var pump_point_on := OS.get_environment("IRIS_PUMP_POINT") != "0"
const PUMP_TURN_RAD_S := 3.0
const PUMP_TURN_AX_M_S := 0.05
var _slide_hand_pt := Vector3.ZERO    ## that point in the hand's frame (pump + turn bolt)
## (gfmisc-1123, DK-GF-8, Zeke 11-23 22:41) a REAL BOLT ACTION: rotate UP → back → forward → DOWN. The 1-D value keeps its meaning
## (part_local_xf: 0…BOLT_LIFT_S = the 60° lift, BOLT_LIFT_S…1 = the throw) but the HAND drives two stages: TURN — the hand's angle about
## the bolt axis lifts/lowers the handle, and pulling back does NOTHING while it is down (a locked bolt can't slide); SLIDE — once it is
## ≥ 0.99 up (or ≥ BOLT_FREE_AT up and the hand pulls), the pull along the bore throws it back/forward; home again ⇒ TURN (lower it to fire: the trigger is dead above SLIDE_HOME).
## BONELAB has no bolt action (spec 11-24 §4.5): the hinge-then-slide rule is the spec's L8 design. A/B: IRIS_BOLT_TURN=0 (old: pull = lift).
static var bolt_turn_on := OS.get_environment("IRIS_BOLT_TURN") != "0"
const BOLT_LIFT_S := 0.2
const BOLT_LIFT_DEG := 60.0
const BOLT_CAM_V := 0.07             ## (gfmisc) within this of home (0.07 × throw / 0.8 ≈ 8 mm) turning the handle DOWN cams the bolt home
const BOLT_FREE_AT := 0.75            ## (gfmisc) ≥ 75 % up ⇒ the bolt is free to slide (the cocking cam finishes the turn: it snaps fully up)
var _bolt_turning := true
var _bolt_th0 := 0.0                  ## the hand's angle about the bolt axis when this stage began
var _bolt_v0 := 0.0                   ## the slide value then
var _bolt_z0 := 0.0                   ## the hand's z (my frame) when this stage began
var _bolt_v0_turn := 0.0              ## the lift value when the TURN stage began
var _bolt_th_up := 0.0                ## the hand's angle with the bolt fully up
var _bolt_went := false               ## the SLIDE stage has thrown it back (home again ⇒ turn down)
var _slide_last_b := Basis()          ## the hand's basis last tick (turn dead-zone)
var _slide_last_g := Vector3.ZERO     ## the point in my frame last tick
var _cycle := -1.0                   ## 0..1 the self-cycling slide's animation after a shot (-1 = none)
var _ev_seen := 0
var _slide_node: Node3D
var _slide_home := Vector3.ZERO
var _hammer: Node3D
var _hammer_rest := Basis()
var _trigger_node: Node3D
var _trigger_rest := Basis()
var _trig_axis := Vector3.RIGHT      ## (g7a) MY +X (the gun's side axis) expressed in the trigger's PARENT frame
var _round_mesh: Mesh
var _flash: OmniLight3D
var _flash_t := 0.0
var _flash_peak := 3.0               ## (bl7a) the light's peak energy (pistol 2.5, the rest 4)
var _barrel: CPUParticles3D          ## (bl7a) the LINGERING barrel smoke (powder) / the emitter glow (energy) — one per gun, made once
var barrel_heat := 0.0               ## (bl7a, tests) barrel heat: + GunFx.HEAT_PER_SHOT per shot, cools GunFx.HEAT_COOL / s
var _snd := {}                       ## event -> AudioStreamPlayer3D
var _shot_streams: Array = []
var _shot_k := 0
var _trig_val := 0.0
var _seq := 0
var support_src := Callable()        ## (bot) a callable → the support hand's world position (null = no support hand)
var support_drops := 0               ## (tests) support hands torn off by HARD desync
var support_level := "none"          ## (tests) the support hand's desync level now: none | ok | soft | hard
var shoulder_w := 0.0                ## how much my butt is on the shoulder (0..1; the turn = this × 0.75)
var head_source := Callable()        ## (tests) → the head Transform3D (else the camera)
var _sel_was := false

func configure(id := "pistol", gun := "service_pistol") -> void:
	prop_id = id; gun_id = gun; L = LAYOUT.get(gun, LAYOUT["service_pistol"]); model_path = str(L.glb); material_name = "steel"
	var g: Dictionary = (FirearmMech.load_data().get("guns", {}) as Dictionary).get(gun, {})
	mass_kg = float(g.get("kg", 0.95)); mass_why = str(L.why)
	com_local = L.com                                          # pistol: the steel slide + barrel above and ahead of the grip; shotgun: the receiver
	grips = complete_grips(authored_grips(gun), str(L.part))
	own_two_hand = true                                         # (int6b) BONELAB VirtualController, not 6A's B&S support hand (prop.gd)
	grip_only = true                                            # (g7a-1115) a hand takes me ONLY at a grip (prop.gd) — never the muzzle/frame
	model_collider = "boxes"                                    # (g7a-1115 perf) one box per model piece, not one convex hull each (prop.gd)
	if L.has("prims"): model_collider = "prims"; model_prims = (L.prims as Array).duplicate(true)   # (x7a) ≤ 4 AUTHORED boxes (one-mesh models)

func _ready() -> void:
	if mech == null: mech = FirearmMech.make(gun_id)
	if mech.gun.get("wrist") is Dictionary: wrist = RecoilProfile.from_dict(mech.gun.wrist, gun_id)   # (guns8c-1121)
	super._ready()
	set_meta("weapon", true); set_meta("blunt", "gun"); set_meta("firearm", gun_id)
	process_physics_priority = 100
	action_pressed.connect(func(_p): _digital_trigger(true))
	action_released.connect(func(_p): _digital_trigger(false))
	_slide_node = find_child(str(L.part), true, false) as Node3D if str(L.part) != "" else null
	if _slide_node: _slide_home = _slide_node.position; _cyl_rest = _slide_node.transform
	_crane_node = find_child("Crane", true, false) as Node3D if mech.is_revolver() else null   # (gfmisc-1123, DK-GF-13) the crane: swings, never spins
	if _crane_node: _crane_rest = _crane_node.transform
	_hammer = find_child("Hammer", true, false) as Node3D
	if _hammer: _hammer_rest = _hammer.basis
	_trigger_node = find_child("Trigger", true, false) as Node3D
	if _trigger_node: _trigger_rest = _trigger_node.basis; _trig_axis = trigger_axis_in_parent(self, _trigger_node)
	if bool(L.get("paint", gun_id == "service_pistol")): paint(self)    # (the shotgun + rifles keep their models' own textured materials)
	var rd = find_child("Round", true, false)
	var round_b := Basis(Vector3.RIGHT, -PI * 0.5)            # (g7a) a generated round/shell lies along its +Y: nose → my −Z
	if rd is MeshInstance3D:
		_round_mesh = (rd as MeshInstance3D).mesh; rd.visible = false
		round_b = Basis()                                    # the model's own cartridge: its orientation in MY frame
		var n: Node = rd
		while n != null and n != self:
			if n is Node3D: round_b = (n as Node3D).basis * round_b
			n = n.get_parent()
	if str(L.round) == "shell": _round_mesh = load("res://scripts/firearm_shell.gd").hull_mesh()
	if str(L.round) == "brass38": _round_mesh = load("res://scripts/firearm_shell.gd").round_mesh()   # (x7a) the .38: brass + lead nose, along +Y
	if str(L.round) == "grenade40": _round_mesh = load("res://scripts/firearm_shell.gd").grenade_mesh()   # (gn7a) the 40 mm grenade, along +Y
	var energy := bool(L.get("energy", false))
	if _round_mesh == null and not energy:                    # (rifle6b) no case in the model: a small brass cylinder (5.56 case: Ø9.6 mm × 45 mm; x7a: its own size per gun)
		var cd: Array = CASE_DIMS.get(gun_id, [0.0048, 0.045])
		var cm := CylinderMesh.new(); cm.top_radius = float(cd[0]); cm.bottom_radius = float(cd[0]); cm.height = float(cd[1]); cm.radial_segments = 8; cm.rings = 1
		var bm := StandardMaterial3D.new(); bm.albedo_color = Color(0.78, 0.6, 0.25); bm.metallic = 1.0; bm.roughness = 0.35; cm.material = bm
		_round_mesh = cm
	if not energy and not mech.is_revolver(): _build_chamber_round(round_b)   # (x7a) a revolver shows its rounds IN the cylinder; energy: none
	if mech.is_revolver(): _round_b = round_b; _build_cyl_rounds()
	if energy: _build_readout(); _build_cell_well()
	_build_optic()
	if L.has("rail"): _build_rail()
	if bool(L.magwell): _build_magwell()
	if L.has("load_port"): _build_load_port()
	_fit_boxes_to_mesh()
	_fill_uncovered()
	_add_cover_grips()
	_muzzle_tip_collider()
	HandSkin.build(self)          # (proxy8e-1123, DK-8E R3) fine colliders → a hand-only skin; this body keeps coarse boxes (the pile's tick)
	_part_skin()                  # (gfgrab-1123, DK-GF-5) the moving part's own fitted colliders, riding it
	_presser = Node3D.new(); _presser.set_script(load("res://scripts/held_presser.gd")); _presser.name = "HeldPresser"; _presser.item = self; add_child(_presser)
	_build_fx()
	if Net.get("firearms") != null and Net.firearms: Net.firearms.register(self)

## ═══ SNAP ON EVERY GRIP (guns8d-1121, DK-8D-0 item 3; Zeke VR 11-21: "guns don't snap into the hand") ═══ prop.gd snaps a held item
## so its grip lies IN the fist (axis_grip_basis) only for a grip with an "axis" — the slide / charging-handle / bolt / lever grips and the
## pistols' cupping support grips had none ("held where grabbed"), several had no "edge" (no roll) or "pose". BONELAB (spec §2): every grip
## has a target transform + a HandPose (CylinderGripSmall on handles, BarrelGrip on fore-ends). The CLASS rule, for every gun now and later:
##  · a slide on a pump / break barrels / revolver cylinder = a fore-end: along the bore, "rifle_fore";
##  · any other slide/handle/bolt/lever = a small knob across the gun (the fist closes round it, BONELAB CylinderGripSmall): "handle_small";
##  · a second-hand-only cupping grip wraps the main grip: the main grip's axis + edge;
##  · then any grip still missing one gets axis = the bore, edge = up (or the bore, for an upright axis), pose "handle".
## Guard: harness unit/guns8d_unit.gd P1.
## ═══ (gripsB-1123, DK-8E B1/B5/B6 — Zeke 01:5x: BONELAB's way, "A" = an AUTHORED grip + hand pose for every holdable part of every gun,
## the free grab only as a last resort; study profiles/vr_temple/specs/bonelab_gun_hands_study_2026-11-23.md §1/§10) ═══
##  · B1 every long gun's fore-end is a LINE on the handguard's centre line ("len", "seat": "surface": the palm lands ON the handguard on
##    whatever side it comes from — prop.seat_point_l), pose "barrel_grip" (BONELAB BarrelGrip, not the pistol support cup). Lines/radii
##    MEASURED: lines inside the DRAWN part (scratch/gripsB/mesh_ray.txt, ray-vs-triangle); the palm seats on the drawn mesh (prop.seat_r_exact).
##    The old MP5 point sat 1.5 cm inside the COLLIDER bottom, which itself hangs 4–7 cm under the drawn handguard (one fitted box spans the
##    lower receiver + handguard) ⇒ the palm hung ~5–8 cm under what Zeke sees (11-22 "hovering"). The box itself is NOT refitted here (owed, G3).
##  · B2 roll windows (BONELAB accept / held, ref = palm below): MP5 90/30, AK 120/30, pump 120/30 (BONELAB FAB; 90 refused a fingertip on the pump's side, guns8d G1), SMG (UMP class) 90/50; the AR/M16
##    class, bolt sniper, lever, double barrel, GL and the energy rifles take any roll (M16/M1 rule). "solo": one hand (AK, pumps, SMG).
##  · B5 the pump: a 14 cm line, seated, barrel_grip, roll 90/30, and its hand aims the gun at PUMP_AIM (BONELAB PumpShotgunVirtualController look 0.9).
##  · B6 EXTRA_GRIPS (appended AFTER the LAYOUT grips — indices 0..n stay): stocks (BONELAB ClipboardGrip pri 2, "stock_pinch"), barrels
##    (CylinderGripSmall, pri 1 — BONELAB's barrel grips are 1–2; at 2 the fore-end's reach shadowed them, guard S1), mag wells (M16ForwardHandMag pri 1.2, "mag_well"). All marked holds (white ball).
##    NOT built tonight (report): AR handguard flats, the mag-base proxy that takes the seated mag, pistol front slide + support onto the grip.
## Guards: harness unit/gripsB_unit.gd.
const PUMP_AIM := 0.9
const _STOCK := {"curl": Vector2(0.6, 0.3), "axis": Vector3.FORWARD, "len": 0.10, "seat": "surface", "reach": 0.07, "pri": 2.0, "solo": true, "pose": "stock_pinch", "part_name": "stock"}
const _BARREL := {"curl": Vector2(0.9, 0.85), "axis": Vector3.FORWARD, "len": 0.10, "seat": "surface", "reach": 0.05, "pri": 1.0, "solo": true, "pose": "handle_small", "part_name": "barrel"}
const _WELL := {"curl": Vector2(0.8, 0.6), "axis": Vector3.UP, "edge": Vector3.FORWARD, "reach": 0.08, "pri": 1.2, "pose": "mag_well", "part_name": "mag_well"}
## per gun: [kind, at, len (0 = the template's)] — measured off the fitted colliders (scratch/gripsB/measure_extra.txt)
const EXTRA_GRIPS := {
	"pump_shotgun": [["stock", Vector3(0.003, -0.04, 0.03), 0.07], ["barrel", Vector3(0.012, 0.052, -0.80), 0.0]],
	"assault_rifle": [["stock", Vector3(0, 0.035, 0.11), 0.0], ["barrel", Vector3(0, 0.082, -0.605), 0.08], ["well", Vector3(0, 0.023, -0.182), 0.0]],
	"bolt_sniper": [["stock", Vector3(0, -0.014, 0.21), 0.12], ["barrel", Vector3(0, 0.086, -0.86), 0.08], ["well", Vector3(0, 0.015, -0.119), 0.0]],
	"smg": [["well", Vector3(0, 0.02, -0.101), 0.0]],                  # (the muzzle shroud is the fore-end: no separate barrel grip)
	"railgun": [["stock", Vector3(0, 0.083, 0.24), 0.0]],
	"mp5": [["well", Vector3(0, 0.085, -0.228), 0.0]],             # (its stock is an open wire frame: no solid under a line)
	"ak47": [["stock", Vector3(0, 0.053, 0.185), 0.0], ["well", Vector3(0, 0.045, -0.1825), 0.0]],   # (colfit) well 1 cm under the DRAWN receiver bottom (y 0.055); 0.023 was measured off the old box that hung into the empty well
	"henry_lever": [["stock", Vector3(0, -0.05, 0.19), 0.0], ["barrel", Vector3(0, 0.0225, -0.64), 0.12]],
	"double_barrel": [["stock", Vector3(0, -0.05, 0.27), 0.0], ["barrel", Vector3(0, 0.035, -0.70), 0.08]],
	"grenade_launcher": [["stock", Vector3(0, 0.025, 0.21), 0.0]],
	# (b9rails-1123) M16A4 — (m16model-1124) re-checked by ray on the D_U mesh: the A2 stock at z 0.20 spans y −0.021…0.062 (0.02 = its
	# middle); the bare barrel between the FSB (z −0.478) and the flash hider (−0.599) is centred y 0.045 (r 8.6 mm); the magwell walls at
	# z −0.068 stand at x ±0.017 at y −0.03 (the well's mid, round the seated magazine)
	# (m16model-1124) the WELL grip on the well's REAR half (z −0.048: 9.8 cm ahead of the pistol grip at z 0.050) — at its middle (−0.068,
	# 11.8 cm) a hand on the magwell STEERED the gun (drive_aim 0.13; AIM_LEVER_0 is 10 cm): guns8e4 A3 red (0.08 already on e61236e8)
	"m16a4": [["stock", Vector3(0, 0.02, 0.20), 0.0], ["barrel", Vector3(0, 0.045, -0.53), 0.08], ["well", Vector3(0, -0.03, -0.048), 0.0]],
}
## every AUTHORED grip of a gun (LAYOUT's, then the B6 extras) — a fresh deep copy
static func authored_grips(gid: String) -> Array:
	var out: Array = (LAYOUT[gid].grips as Array).duplicate(true)
	for e in EXTRA_GRIPS.get(gid, []):
		var g: Dictionary = ({"stock": _STOCK, "barrel": _BARREL, "well": _WELL}[e[0]] as Dictionary).duplicate(true)
		g["at"] = e[1]
		if float(e[2]) > 0.0: g["len"] = float(e[2])
		out.append(g)
	if PISTOL_CUP.has(gid):                                      # (colfit C3) the support hand CUPS UNDER the main grip
		var m: Dictionary = out[0]; var ax: Vector3 = (m.axis as Vector3).normalized()
		var cup := {"at": (m.at as Vector3) + ax * (float(PISTOL_CUP[gid]) - CUP_UNDER_M), "curl": Vector2(0.85, 0.8), "reach": 0.10,
			"second_only": true, "axis": m.axis, "edge": m.get("edge", Vector3.FORWARD), "pose": "rifle_fore", "part_name": "cup"}
		var found := false
		for i in out.size():
			if (out[i] as Dictionary).get("second_only", false): out[i] = cup; found = true   # the SAME index (grip indices are synced)
		if not found: out.append(cup)
	if FRONT_SLIDE.has(gid):                                     # (colfit C3) BONELAB's second (front) slide grip
		out.append({"at": FRONT_SLIDE[gid], "curl": Vector2(0.7, 0.6), "reach": 0.05, "slide": true, "part_name": "slide_front"})
	for g in out:                                                # (guns9d) every point handle's zone grows — HANDLE_R
		if not g.get("slide", false) or g.has("r"): continue
		var room := INF                                          # …but never over a SUPPORT grip's centre (a palm on the fore-end keeps it)
		for o in out: if o.get("support", false) or str(o.get("pose", "")) in ["barrel_grip", "rifle_fore"]: room = minf(room, (o.at as Vector3).distance_to(g.at))
		g["r"] = clampf(room - float(g.reach) - HANDLE_R, 0.0, HANDLE_R)
	return out
## (guns9d-1127, Zeke VR 11-27 "the M16 charging handle — my palm has to be EXACTLY over it") a slide / charging handle / bolt / pump / lever
## grip was a POINT with a 5 cm palm reach: the receiver + rail keep a real palm off it, so only 11 % of the palm spots outside the M16 within
## 8 cm took it (AR 20 %, MP5 12 %). BONELAB reaches a handle from 16–18 cm ahead of the palm (bonelab_bullets_guns §3.1: 9 cm hover sphere
## 7.2 cm ahead, slide grips accept ≤ 15 cm). Reach (palm and fingertip) is now measured to a volume up to HANDLE_R round the point — capped
## so the handle's zone stays HANDLE_R short of every SUPPORT (fore-end/barrel) grip's centre (the MP5's knob sits 3.3 cm over its fore-end:
## a full 2.5 cm let it take a palm ON the fore-end, guns8e4 A2; the MP5 + GL keep their old zones).
## Guard: harness unit/guns9d_unit.gd H1/H2.
const HANDLE_R := 0.025

## ═══ (colfit-1123, DK-8E C3 — gripsB B6 leftovers; study profiles/vr_temple/specs/bonelab_gun_hands_study_2026-11-23.md finding 9) ═══
##  · PISTOL CUP: every one-handed gun (no stock, no fore-end) — the support hand cups UNDER the main grip, never the slide or the trigger
##    guard, never steers (BONELAB secondaryGripPoint: 3 mm under the main grip, OffGlock = our "rifle_fore", HandgunVirtualController look
##    0 — ours: no "support" grip ⇒ firearm._support_drive, aim 0). The point is ON the main grip's axis, CUP_UNDER_M below the DRAWN grip's
##    bottom along that axis (PISTOL_CUP = that bottom's distance down the axis from the grip point, MEASURED off the mesh: within 2.5 cm of
##    the axis, scratch/colfit/dbg5.gd). Was: the service pistol 3.5 cm under + 3 cm AHEAD (on the trigger guard), the deagle/pulse ahead
##    of the guard, the revolver/laser pistol none. It REPLACES the old second_only grip at its index.
##  · FRONT SLIDE: a second slide grip near the slide's front (BONELAB SlideGrip (1): 1911/P350/Eder22) — 2.5 cm behind the slide's
##    front face, at the rear grip's height; it racks like the rear one (firearm._took_slide reads the grip the hand took).
## Guards: harness unit/colfit_unit.gd P1/P2/F1.
const CUP_UNDER_M := 0.003
const PISTOL_CUP := {"service_pistol": -0.052, "revolver": -0.055, "laser_pistol": -0.053, "desert_eagle": -0.057, "pulse_pistol": -0.081}
const FRONT_SLIDE := {"service_pistol": Vector3(0, 0.068, -0.079), "desert_eagle": Vector3(0, 0.085, -0.157)}
const FORE_PARTS := ["Pump", "Barrels", "Barrel", "Cylinder"]
static func complete_grips(gs: Array, part: String) -> Array:
	var main: Dictionary = gs[0] if not gs.is_empty() else {}
	for g in gs:
		if g.get("slide", false) and not g.has("axis"):
			var fore: bool = part in FORE_PARTS
			g["axis"] = Vector3.FORWARD if fore else Vector3.RIGHT
			if not g.has("pose"): g["pose"] = ("rifle_fore" if part == "Cylinder" else "barrel_grip") if fore else "handle_small"   # (gripsB B4) a pump/barrel = BONELAB BarrelGrip
			elif not fore and str(g.pose) == "handle": g["pose"] = "handle_small"
		if g.get("second_only", false) and not g.has("axis") and main.has("axis"):
			g["axis"] = main.axis; g["edge"] = main.get("edge", Vector3.FORWARD)
			if not g.has("pose"): g["pose"] = "handle"
		if not g.has("axis"): g["axis"] = Vector3.FORWARD
		if not g.has("pose"): g["pose"] = "handle"
		if is_barrel_grip(g): g.erase("edge")                  # (revgrip-1122) roll FREE round the barrel — see is_barrel_grip
		elif not g.has("edge"): g["edge"] = Vector3.UP if absf((g.axis as Vector3).normalized().dot(Vector3.UP)) < 0.7 else Vector3.FORWARD
	return gs

## (revgrip-1122, DK-8E; Zeke VR 11-22 on live 8D: "LEFT hand under the barrel ⇒ my fingertips are on the LEFT side — a REVERSE grip, never
## a problem before") a BARREL grip = a fore-end / pump / barrel held along the bore ("rifle_fore", axis ∥ the bore). Its hand may sit
## ANYWHERE round the barrel = BONELAB's MP5 fore-end (BarrelGrip = a CylinderGrip: the axis snaps, the roll is the wrist's own) and our
## 8C rule (these grips had an axis and NO edge). complete_grips (8D) gave them edge = UP, which prop.axis_grip_basis rolls onto the
## knuckle axis (grip ±Y): 90° from a palm-up hand, its sign picked by a near-TIE ⇒ the drawn hand palm-SIDEWAYS, and a few degrees of
## wrist flipped it 180° across the barrel (fingertips on the wrong side). So a barrel grip carries no edge, authored or filled.
## Guard: harness unit/revgrip_unit.gd S1/S2 (every gun, both hands as the support hand) + guns8d_unit P1.
static func is_barrel_grip(g: Dictionary) -> bool:
	# (gripsB × revgrip) the fore-ends/pumps wear "barrel_grip" now and the barrels are authored grips: the rule follows the GRIP, not one pose name
	return (str(g.get("pose", "")) in ["rifle_fore", "barrel_grip"] or str(g.get("part_name", "")) == "barrel") and g.has("axis") and absf((g.axis as Vector3).normalized().z) > 0.9

## (guns8d, DK-8D-0 item 7) the barrel presses buttons while a hand holds me (held_presser.gd): the bore from 15 cm behind the muzzle to
## the muzzle face, barrel-thick; the press haptic goes to the trigger hand
var _presser: Node3D
const PRESS_BACK_M := 0.15
const PRESS_R := 0.012
func press_segment() -> Array:
	var mz := muzzle_world(); var d := bore_dir()
	return [mz - d * PRESS_BACK_M, mz - d * PRESS_R, PRESS_R]
func press_buzz() -> void:
	var c = _xr_hand()
	if c: Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", 0.5, 0.06)

## ═══ (guns8e4-1122, DK-8E G3 — Zeke VR 11-22 22:51/22:56: "ALL of the occlusions on the gun need to be fixed" · "what's VISUALLY on the
## gun is what you should actually INTERACT with") ═══ Every gun's colliders are boxes — hand-typed "prims" (x7a/gn7a guns) or one box
## per COL_ proxy/mesh piece — and many stuck out into air: the energy cannon's 13 × 34 × 95 cm box (22 % of it empty), the MP5's and
## the GL's stock boxes (24 %), the SMG's butt (19 %): a hand stopped on nothing. The CLASS rule for every gun (and every gun added
## later): after the colliders are built, each BOX shrinks to the tight bounds of MY OWN visible mesh inside it (its vertices + 4000 surface samples, + FIT_PAD_M), in its
## own frame — it never grows (so nothing that was covered loses cover) and a box with < FIT_MIN_PTS samples inside is left alone.
## Built once per gun type (cached). A/B: IRIS_GUN_FIT=0. Guard: harness unit/guns8e4_unit.gd C1 (no box face > 6 mm from the mesh it
## holds, every gun) + C2 (no mesh sample loses its collider: the fraction within 1 cm of a box doesn't drop).
const FIT_PAD_M := 0.003
const FIT_MIN_PTS := 12
static var fit_on := OS.get_environment("IRIS_GUN_FIT") != "0"
static var _fit_cache := {}              ## gun_id → [[box index, [[size, position], …]]] per fitted box (1 row per LEAF)
var fitted_boxes := 0                    ## (tests) original boxes refitted
var split_boxes := 0                     ## (tests) extra boxes the split added
var g3_rows: Array = []                  ## (proxy8e) [[box node, BoxShape3D size, centre]] the split-off (G3) fit — the rigid body's boxes under a hand skin
static var _g3_cache := {}               ## gun_id → [[box index, size, centre]]
func _fit_boxes_to_mesh() -> void:
	if not fit_on: return
	if split_on and HandSkin.on: _g3_fit()
	var r := fit_colliders(self, gun_id, _fit_cache, func(): return _type_samples(4000))
	fitted_boxes = r.x; split_boxes = r.y

## ═══ SHAPE FIT, NOT BOX FIT (colfit-1123, DK-8E C1; Zeke VR 11-22: "what's visually on the gun is what you interact with") ═══ the
## G3 fit above shrank each box to the AABB of the mesh inside it — but ONE box round an L-shape (the MP5's lower receiver + handguard,
## a pistol frame's dust cover + trigger guard, a slanted grip) keeps the L's empty corner: gripsB MEASURED the MP5's collider 4–7 cm
## under its drawn handguard, AK 2.5–4.5, Henry/GL ~2, railgun stock 8.6 (scratch/gripsB/mesh_ray.txt) and colfit_unit's rays found
## 15–70 % of every gun's exposed collider surface > 1 cm off the drawn triangles. The CLASS rule for every gun + magazine (and every
## one added later): each box's own mesh points (its frame) are SPLIT recursively — the cut (5 mm bins, any of the 3 axes) that
## minimises the two halves' summed AABB volume, kept while it pulls some face ≥ SPLIT_GAIN in — so every leaf is a tight box round a
## convex-ish run of the drawn part. Leaves snap back to a cut plane across sampling gaps < GAP_FILL (never a slot between two halves
## of one solid). Never grows a box (clipped to the original), never moves its frame. Built once per TYPE; the rows are BAKED
## (data/firearms/colliders_fit.json, tools/colfit_bake.gd) under a stamp of the box list + vertex counts, so the first spawn costs a
## dictionary read — a stale stamp (a re-cut model) falls back to the live fit (correct, slower) + a warning. Guard: harness
## unit/colfit_unit.gd K1 (rays from outside, every gun + mag: no collider point > OV_TOL off the drawn mesh) + K2 (cover ≥ 95 %) + K5
## (the baked rows == a fresh fit). A/B: IRIS_GUN_SPLIT=0 → the G3 single-box fit.
const SPLIT_BIN := 0.005
const SPLIT_GAIN := 0.006
const SPLIT_LEAVES := 16
const SPLIT_PER_M := 0.025              ## …or one leaf per 2.5 cm of the box's longest side (the energy cannon's 95 cm box: 38)
const SPLIT_LEAVES_MAX := 40
const LEAF_PAD_M := 0.001               ## a split leaf is padded 1 mm (its extremes are the drawn VERTICES, exact — not samples)
const NO_SLAB := AABB(Vector3(-1e4, -1e4, -1e4), Vector3(2e4, 2e4, 2e4))   ## no cut planes yet (a leaf never snaps to an outer face)
const SPLIT_MIN_PTS := 10
const GAP_FILL := 0.006
const BAKED_PATH := "res://data/firearms/colliders_fit.json"
static var split_on := OS.get_environment("IRIS_GUN_SPLIT") != "0"
static var _baked: Variant = null if OS.get_environment("IRIS_GUN_BAKED") != "0" else {}   ## IRIS_GUN_BAKED=0: always fit live (A/B, tuning)
static var baked_hits := 0               ## (tests) types served from the baked table
static var live_fits := 0                ## (tests) types fitted live (no / stale baked row)
static var last_stamp := {}             ## key → the stamp its rows were fitted under (tools/colfit_bake.gd writes it)
static var baked_ok := {}                ## key → true: its baked rows matched (the fill rows come from the same entry)
## fit `body`'s direct box colliders to its drawn mesh (cache[key] = rows); samples: Callable → extra surface points (its frame)
static func fit_colliders(body: Node3D, key: String, cache: Dictionary, samples: Callable) -> Vector2i:
	var boxes: Array = []                                         # the direct box colliders, in child order (names differ per instance)
	for c in body.get_children():
		if c is CollisionShape3D and not (c as CollisionShape3D).disabled and (c as CollisionShape3D).shape is BoxShape3D: boxes.append(c)
	if not cache.has(key):
		var stamp := fit_stamp(body, boxes); last_stamp[key] = stamp
		var bk: Dictionary = baked().get(key, {}) if split_on else {}
		if not bk.is_empty() and str(bk.get("stamp", "")) == stamp:
			cache[key] = rows_from_json(bk.rows); baked_hits += 1; baked_ok[key] = true
		else:
			if split_on and not bk.is_empty(): push_warning("[colfit] %s: baked collider rows are STALE (stamp %s vs %s) — fitting live; rerun tools/colfit_bake.gd" % [key, bk.get("stamp", ""), stamp])
			var pts: PackedVector3Array = samples.call()
			pts.append_array(visible_vertices(body))               # + every drawn vertex: the exact extremes (samples alone undershoot a face)
			if split_on: pts.append_array(hull_fill(pts))           # + the SOLID inside the shell, from the WHOLE body (a box may cut a wall off)
			cache[key] = fit_rows(boxes, pts); live_fits += 1
	var n := 0; var extra := 0
	for r in cache[key]:
		if int(r[0]) >= boxes.size(): continue
		var c := boxes[int(r[0])] as CollisionShape3D
		var leaves: Array = r[1]
		for j in leaves.size():
			var b := BoxShape3D.new(); b.size = leaves[j][0]; b.margin = (c.shape as BoxShape3D).margin
			if j == 0:
				c.shape = b; c.position = leaves[j][1]; n += 1
			else:
				var cs := CollisionShape3D.new(); cs.name = "%s_s%d" % [c.name, j]; cs.shape = b
				cs.set_meta("leaf_of", c)                 # (proxy8e) the box this leaf was split from (names get sanitised: '@' → '_') — hand_skin.coarsen
				cs.transform = Transform3D(c.transform.basis, leaves[j][1])
				body.add_child(cs); extra += 1
	return Vector2i(n, extra)

## (proxy8e-1123, DK-8E R3) the rigid body under a HAND SKIN must be EXACTLY the split-off (G3) build — lag8d A2: an approximation of it
## (the union of each box's leaves + G3-style fills) still kept 25–39 props of the thrown pile awake vs G3's 11–13. So: the G3 fit of my
## ORIGINAL boxes, from the same points the split-off build uses (samples + drawn vertices, no hull fill), taken before the split fit
## replaces them; hand_skin.coarsen applies it. Cached per type.
func _g3_fit() -> void:
	var boxes: Array = []
	for c in get_children():
		if c is CollisionShape3D and not (c as CollisionShape3D).disabled and (c as CollisionShape3D).shape is BoxShape3D: boxes.append(c)
	if not _g3_cache.has(gun_id):
		var pts: PackedVector3Array = _type_samples(4000)
		pts.append_array(visible_vertices(self))
		var was := split_on; split_on = false
		var rows := fit_rows(boxes, pts)
		split_on = was
		var out: Array = []
		for r in rows: out.append([int(r[0]), r[1][0][0], r[1][0][1]])
		_g3_cache[gun_id] = out
	g3_rows.clear()
	for r in _g3_cache[gun_id]:
		if int(r[0]) < boxes.size(): g3_rows.append([boxes[int(r[0])], r[1], r[2]])

## the rows for these boxes from these points (my frame): [box index, [[size, centre in my frame], …]]
static func fit_rows(boxes: Array, pts: PackedVector3Array) -> Array:
	var rows: Array = []
	for i in boxes.size():
		var c := boxes[i] as CollisionShape3D
		var he: Vector3 = (c.shape as BoxShape3D).size * 0.5
		var inv: Transform3D = c.transform.affine_inverse()
		var loc := PackedVector3Array()
		for q in pts:
			var l: Vector3 = inv * q
			if absf(l.x) > he.x or absf(l.y) > he.y or absf(l.z) > he.z: continue
			loc.append(l)
		if loc.size() < FIT_MIN_PTS: continue
		var leaves: Array = []
		if split_on: split_fit(loc, NO_SLAB, 0, leaves)
		else: leaves = [pts_aabb(loc)]
		var out: Array = []
		for bb in leaves:
			var g: AABB = (bb as AABB).grow(LEAF_PAD_M if split_on else FIT_PAD_M)
			var lo := Vector3(maxf(g.position.x, -he.x), maxf(g.position.y, -he.y), maxf(g.position.z, -he.z))
			var hi := Vector3(minf(g.end.x, he.x), minf(g.end.y, he.y), minf(g.end.z, he.z))
			out.append([(hi - lo).max(Vector3.ONE * 0.01), c.transform * ((lo + hi) * 0.5)])
		rows.append([i, out])
	return rows

static func pts_aabb(pts: PackedVector3Array) -> AABB:
	var lo := pts[0]; var hi := pts[0]
	for p in pts: lo = lo.min(p); hi = hi.max(p)
	return AABB(lo, hi - lo)

## BEST-FIRST volume split of `pts` (one box's frame) into ≤ SPLIT_LEAVES tight boxes: repeatedly split the leaf whose best cut saves
## the most volume (and pulls a face in ≥ SPLIT_GAIN), so a big L-step (gas tube over a wide handguard) goes before small slices
static func split_fit(pts: PackedVector3Array, slab: AABB, _depth: int, out: Array, gain := SPLIT_GAIN) -> void:   # (gfgrab) gain: finer for a handle
	var work: Array = [[pts, slab, _best_cut(pts, gain)]]                # [points, slab, [gain, axis, cut, retreat]]
	var done: Array = []
	var cap := clampi(int(ceil(maxf(pts_aabb(pts).size.x, maxf(pts_aabb(pts).size.y, pts_aabb(pts).size.z)) / SPLIT_PER_M)), SPLIT_LEAVES, SPLIT_LEAVES_MAX)
	while not work.is_empty() and work.size() + done.size() < cap:
		var bi := -1; var bg := 0.0
		for i in work.size():
			var bc: Array = work[i][2]
			if int(bc[1]) >= 0 and float(bc[3]) >= gain and float(bc[0]) > bg: bg = bc[0]; bi = i
		if bi < 0: break
		var it: Array = work[bi]; work.remove_at(bi)
		var ps: PackedVector3Array = it[0]; var sl: AABB = it[1]; var ax: int = it[2][1]; var cut: float = it[2][2]
		var pl := PackedVector3Array(); var pr := PackedVector3Array()
		for p in ps:
			if p[ax] < cut: pl.append(p)
			else: pr.append(p)
		var sll := sl; var slr := sl
		sll.size[ax] = cut - sll.position[ax]
		slr.size[ax] = slr.end[ax] - cut; slr.position[ax] = cut
		work.append([pl, sll, _best_cut(pl, gain)]); work.append([pr, slr, _best_cut(pr, gain)])
	for it in work + done:
		var bb := pts_aabb(it[0]); var sl: AABB = it[1]
		for ax in 3:                                                       # snap to the CUT planes (never an outer face) across sampling gaps
			if sl.position[ax] > -1e3 and bb.position[ax] - sl.position[ax] < GAP_FILL and bb.position[ax] > sl.position[ax]:
				bb.size[ax] += bb.position[ax] - sl.position[ax]; bb.position[ax] = sl.position[ax]
			if sl.end[ax] < 1e3 and sl.end[ax] - bb.end[ax] < GAP_FILL and bb.end[ax] < sl.end[ax]:
				bb.size[ax] = sl.end[ax] - bb.position[ax]
		out.append(bb)

## the SOLID the rays see: a mesh is a SHELL (surface points only), so a volume split would carve a closed shell's empty inside out (an
## AR mag became a ring of 10 slats: 76 % ray cover). Every HULL_CELL voxel that lies between the first and last surface point of its
## column along ALL 3 axes (the axis visual hull — exactly what rays from outside meet) becomes an interior point.
const HULL_CELL := 0.01
static func hull_fill(pts: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	if pts.size() < 8: return out
	var bb := pts_aabb(pts)
	var cols: Array = [{}, {}, {}]
	for p in pts:
		var q := ((p - bb.position) / HULL_CELL).floor()
		for ax in 3:
			var key := Vector2i(int(q[(ax + 1) % 3]), int(q[(ax + 2) % 3]))
			var c: Vector2 = (cols[ax] as Dictionary).get(key, Vector2(INF, -INF))
			cols[ax][key] = Vector2(minf(c.x, p[ax]), maxf(c.y, p[ax]))
	var n := Vector3i((bb.size / HULL_CELL).floor()) + Vector3i.ONE
	for i in n.x:
		for j in n.y:
			for k in n.z:
				var ijk := Vector3i(i, j, k)
				var c := bb.position + (Vector3(ijk) + Vector3.ONE * 0.5) * HULL_CELL
				var inside := true
				for ax in 3:
					var col = (cols[ax] as Dictionary).get(Vector2i(ijk[(ax + 1) % 3], ijk[(ax + 2) % 3]))
					if col == null or c[ax] < (col as Vector2).x or c[ax] > (col as Vector2).y: inside = false; break
				if inside: out.append(c)
	return out

## the volume-minimising cut of pts (5 mm bins, 3 axes) → [volume saved, axis (−1 none), cut, how far it pulls a face in]
static func _best_cut(pts: PackedVector3Array, gain := SPLIT_GAIN) -> Array:
	if pts.size() < 2 * SPLIT_MIN_PTS: return [0.0, -1, 0.0, 0.0]
	var bb := pts_aabb(pts)
	var v0 := bb.size.x * bb.size.y * bb.size.z
	var best_v := INF; var best_ax := -1; var best_cut := 0.0; var best_ret := 0.0
	for ax in 3:
		var lo: float = bb.position[ax]
		var nb := int(bb.size[ax] / SPLIT_BIN)
		if nb < 2: continue
		var mn: Array = []; var mx: Array = []; var cnt := PackedInt32Array(); cnt.resize(nb)
		for k in nb: mn.append(Vector3.INF); mx.append(-Vector3.INF)
		for p in pts:
			var k := clampi(int((p[ax] - lo) / SPLIT_BIN), 0, nb - 1)
			mn[k] = (mn[k] as Vector3).min(p); mx[k] = (mx[k] as Vector3).max(p); cnt[k] += 1
		var lmn: Array = []; var lmx: Array = []; var lc := PackedInt32Array(); lc.resize(nb)
		var a := Vector3.INF; var b := -Vector3.INF; var c := 0
		for k in nb:
			a = a.min(mn[k]); b = b.max(mx[k]); c += cnt[k]; lmn.append(a); lmx.append(b); lc[k] = c
		a = Vector3.INF; b = -Vector3.INF; c = 0
		for k in range(nb - 1, 0, -1):
			a = a.min(mn[k]); b = b.max(mx[k]); c += cnt[k]
			var nl: int = lc[k - 1]
			if nl < SPLIT_MIN_PTS or c < SPLIT_MIN_PTS: continue
			var sl: Vector3 = (lmx[k - 1] as Vector3) - (lmn[k - 1] as Vector3); var sr: Vector3 = b - a
			var v := sl.x * sl.y * sl.z + sr.x * sr.y * sr.z
			var ret := (a[ax] - (lmx[k - 1] as Vector3)[ax])                # the empty gap between the halves along the cut axis
			for o in 3:
				if o == ax: continue
				ret = maxf(ret, maxf(maxf((lmn[k - 1] as Vector3)[o] - bb.position[o], bb.end[o] - (lmx[k - 1] as Vector3)[o]),
					maxf(a[o] - bb.position[o], bb.end[o] - b[o])))
			if ret < gain: continue                                         # a cut that pulls no face in is no use
			if v < best_v: best_v = v; best_ax = ax; best_cut = lo + k * SPLIT_BIN; best_ret = ret
	return [v0 - best_v if best_ax >= 0 else 0.0, best_ax, best_cut, best_ret]

## every VISIBLE drawn vertex under root (root's frame) — the rounds / grip markers excluded (as surface_samples)
static func visible_vertices(root: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var stack: Array = [[root, Transform3D()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var node: Node = it[0]; var xf: Transform3D = it[1]
		for c in node.get_children():
			if not (c is Node3D) or not (c as Node3D).visible: continue
			var cx: Transform3D = xf * (c as Node3D).transform
			var nm := str(c.name)
			if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and not nm.begins_with("Round") and not nm.begins_with("ChamberRound") and not nm.begins_with("GripMark"):
				var m: Mesh = (c as MeshInstance3D).mesh
				for si in m.get_surface_count():
					for v in (m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array): out.append(cx * v)
			if not (c is CollisionObject3D): stack.append([c, cx])
	return out

## what the baked rows were fitted FROM: the box list (size + transform, 0.1 mm) + every visible mesh's vertex count — a re-cut model
## or a changed box changes it
static func fit_stamp(body: Node3D, boxes: Array) -> String:
	var parts := PackedStringArray()
	for c in boxes:
		var xf: Transform3D = (c as Node3D).transform
		parts.append("%s|%s|%s" % [((c as CollisionShape3D).shape as BoxShape3D).size.snapped(Vector3.ONE * 0.0001), xf.origin.snapped(Vector3.ONE * 0.0001), xf.basis.get_euler().snapped(Vector3.ONE * 0.001)])
	var nv := 0
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		if not (mi as Node3D).is_visible_in_tree() and body.is_inside_tree(): continue
		var m: Mesh = (mi as MeshInstance3D).mesh
		if m is ArrayMesh:
			for si in m.get_surface_count(): nv += (m as ArrayMesh).surface_get_array_len(si)
	parts.append(str(nv))
	return "%08x" % ("/".join(parts).hash() & 0xffffffff)

static func baked() -> Dictionary:
	if _baked == null:
		_baked = {}
		if FileAccess.file_exists(BAKED_PATH):
			var d = JSON.parse_string(FileAccess.get_file_as_string(BAKED_PATH))
			if d is Dictionary: _baked = d
	return _baked
static func rows_to_json(rows: Array) -> Array:
	var out: Array = []
	for r in rows:
		var lv: Array = []
		for l in r[1]: lv.append([snappedf(l[0].x, 1e-5), snappedf(l[0].y, 1e-5), snappedf(l[0].z, 1e-5), snappedf(l[1].x, 1e-5), snappedf(l[1].y, 1e-5), snappedf(l[1].z, 1e-5)])
		out.append([int(r[0]), lv])
	return out
static func rows_from_json(j: Array) -> Array:
	var out: Array = []
	for r in j:
		var lv: Array = []
		for l in r[1]: lv.append([Vector3(l[0], l[1], l[2]), Vector3(l[3], l[4], l[5])])
		out.append([int(r[0]), lv])
	return out

## (guns8e4c G3, part 2) …and the drawn parts with NO collider get one: every mesh sample > FILL_GAP_M from all my colliders is binned
## into FILL_CELL cells (5 cm along the bore × 4 cm high × 4 cm across) and each cell with ≥ FILL_MIN_PTS samples gets a tight box (+ FIT_PAD_M) — the
## energy guns' side pods, the railgun's coils, the laser pistol's body (cover within 1 cm was 73–86 %). Cached per gun type.
const FILL_GAP_M := 0.008
const FILL_CELL := Vector2(0.05, 0.04)
const FILL_SPLIT_PTS := 40                ## (colfit) only a fill cell with this many samples is split (a sparse patch stays one small box)
const FILL_MIN_PTS := 4                  ## (colfit-1123: was 8 — thin sparse parts went uncovered: laser rifle / railgun 90 % ray cover)
static var _fill_cache := {}
var filled_boxes := 0                    ## (tests)
func _fill_uncovered() -> void:
	if not fit_on: return
	if not _fill_cache.has(gun_id) and baked_ok.has(gun_id) and (baked()[gun_id] as Dictionary).has("fill"):
		var fr: Array = []
		for l in baked()[gun_id].fill: fr.append([Vector3(l[0], l[1], l[2]), Vector3(l[3], l[4], l[5])])
		_fill_cache[gun_id] = fr
	if not _fill_cache.has(gun_id):
		var pts := _type_samples(4000)
		var cells := {}
		var near := _box_dists_local()
		for q in pts:
			if near.call(q) <= FILL_GAP_M: continue
			var key := Vector3i(floori(q.z / FILL_CELL.x), floori(q.y / FILL_CELL.y), floori(q.x / FILL_CELL.y))
			if not cells.has(key): cells[key] = []
			(cells[key] as Array).append(q)
		var rows: Array = []
		for key in cells:
			var cp: Array = cells[key]
			if cp.size() < FILL_MIN_PTS: continue
			var cpp := PackedVector3Array(cp)
			var leaves: Array = []
			if split_on and cpp.size() >= FILL_SPLIT_PTS: cpp.append_array(hull_fill(cpp)); split_fit(cpp, NO_SLAB, 0, leaves)    # (colfit-1123) a fill cell is split like a box (an L inside 5 cm too)
			else: leaves = [pts_aabb(cpp)]
			if leaves.is_empty(): leaves = [pts_aabb(cpp)]
			for lb in leaves:
				var bb: AABB = (lb as AABB).grow(LEAF_PAD_M if split_on else FIT_PAD_M)
				rows.append([bb.size.max(Vector3.ONE * 0.008), bb.get_center()])
		_fill_cache[gun_id] = rows
	for r in _fill_cache[gun_id]:
		var cs := CollisionShape3D.new(); cs.name = "Fill%d" % filled_boxes
		var b := BoxShape3D.new(); b.size = r[0]; b.margin = 0.002; cs.shape = b; cs.position = r[1]
		add_child(cs); filled_boxes += 1

## (proxy8e-1123, DK-8E R3) the G3 FILL for the COARSE rigid body (hand_skin.gd): the split build's fill cells are themselves split into
## leaves — a bumpy contact surface that kept the armory pile awake (lag8d A2: 25–43 props awake vs the G3 build's 13). The rigid body gets
## exactly the split-off rule instead: cells of samples > FILL_GAP_M from the COARSE boxes, one box each (+ FIT_PAD_M). Cached per type.
static var _coarse_fill_cache := {}
func coarse_fill_rows() -> Array:
	if not _coarse_fill_cache.has(gun_id):
		var pts := _type_samples(4000)
		var cells := {}
		var near := _box_dists_local(self, true)
		for q in pts:
			if near.call(q) <= FILL_GAP_M: continue
			var key := Vector3i(floori(q.z / FILL_CELL.x), floori(q.y / FILL_CELL.y), floori(q.x / FILL_CELL.y))
			if not cells.has(key): cells[key] = []
			(cells[key] as Array).append(q)
		var rows: Array = []
		for key in cells:
			var cp: Array = cells[key]
			if cp.size() < FILL_MIN_PTS: continue
			var bb: AABB = pts_aabb(PackedVector3Array(cp)).grow(FIT_PAD_M)
			rows.append([bb.size.max(Vector3.ONE * 0.008), bb.get_center()])
		_coarse_fill_cache[gun_id] = rows
	return _coarse_fill_cache[gun_id]

## (guns8d, DK-8D-0 item 7) the barrel must be SOLID to its muzzle (it pokes buttons, doors, people): the bolt sniper, laser rifle, railgun
## and double barrel's colliders stopped short (harness guns8d_unit K4). The class rule: no collider box within 1 cm of the muzzle ⇒ a
## barrel-thick "MuzzleTip" box over the last 8 cm of the bore.
var muzzle_tip_added := false        ## (tests)
func _muzzle_tip_collider() -> void:
	var mz: Vector3 = L.muzzle
	for cs in find_children("*", "CollisionShape3D", true, false):
		if (cs as CollisionShape3D).shape == null or (cs as CollisionShape3D).disabled: continue
		var xf: Transform3D = global_transform.affine_inverse() * (cs as Node3D).global_transform if is_inside_tree() else (cs as Node3D).transform
		var bb: AABB = xf * (cs as CollisionShape3D).shape.get_debug_mesh().get_aabb()
		if bb.grow(0.005).has_point(mz): return
	var box := CollisionShape3D.new(); box.name = "MuzzleTip"
	var sh := BoxShape3D.new(); sh.size = Vector3(0.016, 0.016, 0.08); box.shape = sh
	box.position = mz + Vector3(0, 0, 0.04 - 0.002)
	add_child(box); muzzle_tip_added = true

## ═══ COVER GRIPS (guns8d-1121, DK-8D-0 item 2; Zeke VR 11-21: "fingertip grabs only work on the pistol") ═══ BONELAB (spec
## bonelab_gun_system_2026-11-21.md §1): grip VOLUMES cover a gun's whole graspable surface — capsules along the handguard, barrel, stock
## at priority 2–3 (they lose to the working grips). Ours, the CLASS fix for every gun (and every gun added later): sample MY mesh surface,
## and wherever a fingertip touching it would be > COVER_R from every authored grip, add a FALLBACK capsule along the bore (prop.gd
## "fallback" + "r" + "len": taken only when no authored grip is in reach, by the palm or the fingers). Built once per gun type.
## Guard: harness unit/guns8d_unit.gd G1 (≥ 90 % of every gun's surface takes a fingertip grab, real rig).
const COVER_R := 0.03                    ## = prop.TIP_GRAB_R: a fingertip ON the surface reaches a volume this close
const COVER_CELL := Vector2(0.10, 0.05)  ## capsule cell: 10 cm along the bore × 5 cm high
static var _cover_cache := {}            ## gun_id → [cover grips]
var cover_grips := 0                     ## (tests)
func _add_cover_grips() -> void:
	if not _cover_cache.has(gun_id):
		_cover_cache[gun_id] = cover_for(_type_samples(1500), grips)
		_samples_cache.erase(gun_id)                               # (guns8e5) every per-type cache is built: the samples are done
	for g in _cover_cache[gun_id]: grips.append((g as Dictionary).duplicate(true))
	cover_grips = (_cover_cache[gun_id] as Array).size()

## (guns8e5-1122, the G3 first-spawn cost: +~88 ms per gun TYPE) fit, fill and cover each re-sampled the same mesh with the same seed —
## ONE seeded set per type now (n ≤ 4000 = its first n points: the same rng sequence ⇒ the same points as surface_samples(self, n)),
## built in _ready before any of them and dropped once the cover grips (the last user) are cached.
static var _samples_cache := {}
func _type_samples(n: int) -> PackedVector3Array:
	if not _samples_cache.has(gun_id): _samples_cache[gun_id] = surface_samples(self, 4000)
	var all: PackedVector3Array = _samples_cache[gun_id]
	return all if n >= all.size() else all.slice(0, n)
## the fill's "is this sample already near a collider" in MY frame, each shape's inverse taken ONCE (prop.grab_dist re-inverts every
## shape's GLOBAL transform per point — 4000 × up to 60 shapes): the same signed box/sphere/capsule/cylinder distances, my direct shapes
func _box_dists_local(on: Node = null, no_tip := false) -> Callable:
	var rows: Array = []
	var src: Node = on if on != null else (hand_skin if hand_skin != null and is_instance_valid(hand_skin) else self)   # (proxy8e) the set grab_dist reads
	for cs in src.get_children():
		if not (cs is CollisionShape3D) or cs.disabled or cs.shape == null: continue
		if no_tip and str(cs.name) == "MuzzleTip": continue             # (proxy8e) the G3 fill runs before the muzzle tip exists
		rows.append([(cs as CollisionShape3D).transform.affine_inverse(), cs])
	return func(q: Vector3) -> float:
		var best := INF
		for r in rows:
			best = minf(best, _shape_dist(r[1], (r[0] as Transform3D) * q))
		return best
## one collider's signed distance at l (the shape's own frame) — prop.grab_dist's per-shape rule, unchanged
func _shape_dist(cs: CollisionShape3D, l: Vector3) -> float:
	var sh: Shape3D = cs.shape
	if sh is SphereShape3D: return l.length() - (sh as SphereShape3D).radius
	if sh is CylinderShape3D or cs.has_meta("cyl_rh"):
		var rh: Vector2 = cs.get_meta("cyl_rh") if cs.has_meta("cyl_rh") else Vector2((sh as CylinderShape3D).radius, (sh as CylinderShape3D).height)
		var rr: float = Vector2(l.x, l.z).length() - rh.x; var yy: float = absf(l.y) - rh.y * 0.5
		return Vector2(maxf(rr, 0.0), maxf(yy, 0.0)).length() + minf(maxf(rr, yy), 0.0)
	if sh is CapsuleShape3D:
		var cp := sh as CapsuleShape3D; var hl: float = maxf(cp.height * 0.5 - cp.radius, 0.0)
		return Vector3(l.x, l.y - clampf(l.y, -hl, hl), l.z).length() - cp.radius
	if not _shape_bb.has(sh): _shape_bb[sh] = sh.get_debug_mesh().get_aabb() if not (sh is BoxShape3D) else AABB(-(sh as BoxShape3D).size * 0.5, (sh as BoxShape3D).size)
	var bb: AABB = _shape_bb[sh]
	var q := Vector3(maxf(bb.position.x - l.x, l.x - bb.end.x), maxf(bb.position.y - l.y, l.y - bb.end.y), maxf(bb.position.z - l.z, l.z - bb.end.z))
	return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)

## area-weighted points on every visible mesh under `root`, in root's frame (deterministic)
static func surface_samples(root: Node3D, n: int) -> PackedVector3Array:
	var tris: Array = []; var areas := PackedFloat32Array(); var total := 0.0
	var stack: Array = [[root, Transform3D()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var node: Node = it[0]; var xf: Transform3D = it[1]
		for c in node.get_children():
			if not (c is Node3D) or not (c as Node3D).visible: continue
			var cx: Transform3D = xf * (c as Node3D).transform
			if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and not str(c.name).begins_with("Round") and not str(c.name).begins_with("GripMark"):
				var m: Mesh = (c as MeshInstance3D).mesh
				for si in m.get_surface_count():
					var arr: Array = m.surface_get_arrays(si)
					var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					var idx = arr[Mesh.ARRAY_INDEX]
					var nt: int = (idx.size() if idx != null and idx.size() > 0 else v.size()) / 3
					for ti in nt:
						var a: Vector3; var b: Vector3; var d: Vector3
						if idx != null and idx.size() > 0: a = cx * v[idx[ti * 3]]; b = cx * v[idx[ti * 3 + 1]]; d = cx * v[idx[ti * 3 + 2]]
						else: a = cx * v[ti * 3]; b = cx * v[ti * 3 + 1]; d = cx * v[ti * 3 + 2]
						var ar := (b - a).cross(d - a).length() * 0.5
						if ar <= 0.0: continue
						tris.append([a, b, d]); total += ar; areas.append(total)
			if not (c is CollisionObject3D): stack.append([c, cx])
	var out := PackedVector3Array()
	if tris.is_empty(): return out
	var rng := RandomNumberGenerator.new(); rng.seed = 8121
	for k in n:
		var x := rng.randf() * total
		var ti := areas.bsearch(x)
		ti = mini(ti, tris.size() - 1)
		var r1 := sqrt(rng.randf()); var r2 := rng.randf()
		var t: Array = tris[ti]
		out.append((t[0] as Vector3) * (1.0 - r1) + (t[1] as Vector3) * (r1 * (1.0 - r2)) + (t[2] as Vector3) * (r1 * r2))
	return out

## a point's distance to grip g's VOLUME (its point / "len" segment, minus "r"), all in the gun's frame
static func grip_volume_dist(g: Dictionary, l: Vector3) -> float:
	var at_l: Vector3 = g.at
	if g.has("axis") and float(g.get("len", 0.0)) > 0.0:
		var ax_l: Vector3 = (g.axis as Vector3).normalized(); var hl: float = float(g.len) * 0.5
		at_l = at_l + ax_l * clampf((l - at_l).dot(ax_l), -hl, hl)
	return maxf(at_l.distance_to(l) - float(g.get("r", 0.0)), 0.0)

## the fallback capsules that cover every sample no grip in `have` covers (within COVER_R)
static func cover_for(pts: PackedVector3Array, have: Array) -> Array:
	var cells := {}
	for q in pts:
		var ok := false
		for g in have:
			if grip_volume_dist(g, q) < COVER_R and roll_accepts(g, q): ok = true; break   # (gripsB B2) a roll-windowed grip covers only the sides it takes (guns8d G1: the MP5's top was a hole)
		if ok: continue
		var key := Vector2i(floori(q.z / COVER_CELL.x), floori(q.y / COVER_CELL.y))
		if not cells.has(key): cells[key] = []
		cells[key].append(q)
	var out: Array = []
	for key in cells:
		var cp: Array = cells[key]
		if cp.size() < 3: continue                                     # (a stray sample or two: not a part)
		var c := Vector3.ZERO; var z0 := INF; var z1 := -INF
		for q in cp: c += q; z0 = minf(z0, q.z); z1 = maxf(z1, q.z)
		c /= float(cp.size())
		var rr := 0.0
		for q in cp: rr = maxf(rr, Vector2(q.x - c.x, q.y - c.y).length())
		out.append({"at": Vector3(c.x, c.y, (z0 + z1) * 0.5), "axis": Vector3.FORWARD, "len": maxf(z1 - z0, 0.01), "r": clampf(rr - COVER_R + 0.004, 0.0, 0.05),
			"curl": Vector2(0.85, 0.8), "reach": 0.06, "pose": "cylinder" if rr <= 0.035 else "open", "fallback": true, "cover": true, "free": true})   # (guns8e4 G2) a FREE grab: held where touched, a conforming pose, no dot
	return out

func _exit_tree() -> void:
	if Net.get("firearms") != null and Net.firearms: Net.firearms.unregister(prop_id)

# ---------- the look: ONE material for the gun + its magazines (the GLBs carry no images — props/service_pistol/SOURCE.md) ----------
const TEX := "res://props/service_pistol/service_pistol_"
static var _mat: StandardMaterial3D
static func material() -> StandardMaterial3D:
	if _mat: return _mat
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + "diff.jpg")
	m.normal_enabled = true; m.normal_texture = load(TEX + "nor_gl.jpg")
	var arm: Texture2D = load(TEX + "arm.jpg")                  # Poly Haven ARM: R = ambient occlusion, G = roughness, B = metal
	m.ao_enabled = true; m.ao_texture = arm; m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness = 1.0; m.roughness_texture = arm; m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic = 1.0; m.metallic_texture = arm; m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	_mat = m
	return m

static func paint(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		if str((mi as Node).name) in ["Frame", "Slide", "Hammer", "Trigger", "Round", "Mag", "MagEmpty"]:
			(mi as MeshInstance3D).material_override = material()

# ---------- frames ----------
func muzzle_world() -> Vector3: return global_transform * (L.muzzle as Vector3)
func bore_dir() -> Vector3: return (-global_basis.z).normalized()
## (gfshoulder-1123, DK-GF-7) where the SHOT goes: a gun with measured iron sights (LAYOUT sight_back + sight_front) fires along the line from
## its muzzle to the point the sight line reaches at ZERO_M (BONELAB's firepoint is authored to the sights) — else straight down the bore
const ZERO_M := 50.0
static func zero_dir_local(Lx: Dictionary) -> Vector3:
	if not (Lx.has("sight_back") and Lx.has("sight_front")): return Vector3.FORWARD
	var sb: Vector3 = Lx.sight_back; var sf: Vector3 = Lx.sight_front
	var aim: Vector3 = sb + (sf - sb).normalized() * ZERO_M
	return (aim - (Lx.muzzle as Vector3)).normalized()
func fire_dir() -> Vector3: return (global_basis * zero_dir_local(L)).normalized()
## ═══ (guns9d-1127, Zeke VR 11-27 "the assault rifle's red dot isn't the most accurate thing") ═══ MEASURED (harness unit/guns9d_unit.gd
## Z1): the AR's BUILT-IN dot was drawn along the BORE, never zeroed — the shot landed the dot's 8 cm height low at EVERY range (27 MOA at
## 10 m); rail sights + scopes were zeroed to the STRAIGHT shot line (no drop: a 9 mm red dot 9 cm low at its 50 m zero) — and 50 m is far
## past where LUMEN shoots (the range 5–14 m). Every optic now aims at where MY bullet IS at its zero range (shot line − gravity drop,
## the gun level): dots/holos OPTIC_ZERO_M, magnified scopes their "zero_m" (a real 25 m zero: the dot within ~0.6× its height below
## 25 m). Iron sights (fire_dir, ZERO_M) unchanged.
const OPTIC_ZERO_M := 25.0
const SCOPE_ZERO_M := 100.0          ## a MAGNIFIED optic (built-in or rail "scope") zeroes further out — it's for the long shots
func zero_point_local(z: float) -> Vector3:
	var t: float = z / maxf(float(mech.cart.get("v0", 360.0)), 1.0)
	var sag: float = 0.5 * FirearmMech.G * t * t if bool(mech.cart.get("drop", true)) else 0.0
	return (L.muzzle as Vector3) + zero_dir_local(L) * z - Vector3(0, sag, 0)
## a built-in optic's zeroed aim (MY frame) from its lens point `at`
func optic_dir_local(at: Vector3) -> Vector3:
	return (zero_point_local(float(L.get("zero_m", SCOPE_ZERO_M if str(L.get("optic", "")) == "scope" else OPTIC_ZERO_M))) - at).normalized()
func mag_dock_local() -> Transform3D: return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-float(L.get("mag_rake", MAG_RAKE_DEG)))), L.get("mag_seat", MAG_SEAT))

# ---------- the magazine well ----------
func _build_magwell() -> void:
	magwell = Node3D.new(); magwell.set_script(load("res://scripts/magwell.gd")); magwell.name = "Magwell"
	var top := float(L.get("mag_top", MAG_TOP))
	magwell.tag = "mag_" + mech.platform(); magwell.dock_local = mag_dock_local(); magwell.plug_at = Vector3(0, top, 0)
	var d := mag_dock_local()
	magwell.transform = Transform3D(d.basis * Basis(Vector3.RIGHT, PI), d * Vector3(0, top, 0))   # seat +Y = out of the gun
	add_child(magwell)
	magwell.docked.connect(_on_mag_docked)
	magwell.undocked.connect(_on_mag_undocked)

func _on_mag_docked(p) -> void:
	mag = p
	if mech.insert_mag(int(p.get("rounds")), str(p.get_meta("platform", ""))): _play("mag_in")
	if Net.firearms: Net.firearms.trace(self, "mag_docked", "mag=%s owner=%d" % [str(p.prop_id), int(p.owner_peer)])
	# (gfammo-1123, DK-GF-1) MY hand seated it (I hold the gun and simulate the mag): tell the server NOW — reliable + ordered, so it is
	# seated there before my rack arrives (it only recognised it geometrically on lagged copies and flip-flopped — magwell.gd)
	if Net.online() and not Net.is_server and Net.firearms and owner_peer == Props.my_id() and p.owner_peer == Props.my_id():
		Net.firearms.mag_seat(self, p, true)

func _on_mag_undocked(p) -> void:
	if mag != p: return
	if is_instance_valid(p) and p.has_method("set_rail") and (p.is_picked_up() or p.desktop_held): p.set_rail(magwell)   # (guns8e) pulled by hand: out along the well
	if Net.online() and not Net.is_server and Net.firearms and owner_peer == Props.my_id() and is_instance_valid(p) and (p.is_picked_up() or p.desktop_held):
		Net.firearms.mag_seat(self, p, false)                  # (gfammo-1123) my hand pulled it out: the server unseats it too
	var left: int = mech.eject_mag()
	if left >= 0 and is_instance_valid(p):
		p.set_rounds(left)
		if not Net.online() or Net.is_server: Net.firearms.mag_rounds_changed(p)
	if Net.firearms: Net.firearms.trace(self, "mag_undocked", "mag=%s owner=%d left=%d" % [str(p.prop_id) if is_instance_valid(p) else "?", int(p.owner_peer) if is_instance_valid(p) else -1, left])
	mag = null
	_play("mag_out")

## the EJECT button: the magazine drops out (its simulator launches it; everyone else hears the server)
func eject_mag() -> bool:
	if mech != null and mech.is_energy(): return false          # (fix9cguns) an energy gun's cell is BUILT IN: charged by a battery, never ejected
	if mag == null or not is_instance_valid(mag): return false
	var p = mag
	var mine: bool = not Net.online() or p.owner_peer == Props.my_id()
	if mine or Net.is_server:
		magwell.release(p)
		if p.freeze and not p.desktop_held: p.freeze = false
		p.linear_velocity = PhysSafe.vel(linear_velocity + (global_basis * mag_dock_local().basis * Vector3.DOWN) * 1.2, "firearm.gd:eject_mag")
		p.angular_velocity = Vector3.ZERO
	if Net.online(): Net.firearms.act(self, "eject")
	return true

## server: a holder ejected (its own magwell lets go)
func server_eject() -> void:
	if mag != null and is_instance_valid(mag):
		var p = mag
		magwell.release(p)
		if p.owner_peer == 1 or not Net.online(): p.freeze = false; p.linear_velocity = PhysSafe.vel((global_basis * mag_dock_local().basis * Vector3.DOWN) * 1.2, "firearm.gd:server_eject")

## everyone: the server says the magazine came out
func mag_out_seen() -> void:
	if mag != null and is_instance_valid(mag): magwell.release(mag)

# ---------- the trigger ----------
func _digital_trigger(on: bool) -> void:
	if _xr_hand() != null: return                              # VR reads the analog value every tick (_physics_process)
	trigger(1.0 if on else 0.0)

## desktop: player_flat calls use() on mouse-down and use_release() on mouse-up
func use() -> void: trigger(1.0)
func use_release() -> void: trigger(0.0)

func trigger(value: float) -> String:
	_trig_val = value
	if mech.is_energy() and mech.charge_s() > 0.0 and mech.mag_rounds > 0:   # (x7a) a CHARGE gun: the pull only reaches the mechanism once charged
		if value < FirearmMech.TRIG_OFF: charge_t = 0.0; _charge_spent = false
		var pass_v: float = value if (charge_t >= mech.charge_s() and not _charge_spent) else 0.0
		var rc: String = mech.trigger(pass_v, _sim_t)
		if rc == "fire" or rc == "dry": _charge_spent = true; charge_t = 0.0
		elif pass_v > 0.0: mech.trigger(0.0, _sim_t)        # charged but still inside the cycle interval: let go of the mechanism's pull so the next tick retries
		_after_events()
		return rc
	var r: String = mech.trigger(value, _sim_t)
	_after_events()
	return r

# ---------- (x7a-1115) ENERGY: the charge, the cell, the readout ON the gun ----------
## A rail gun / cannon fires once the trigger has been HELD charge_s (gun.charge_s) — charge_t fills while it's held (and the cell
## has a shot), resets on release; one charge = one shot (release to charge again). The cell refills itself (firearm_mech.gd regen).
## The READOUT is a small Label3D on the gun (L.readout: rear-top, facing the holder, tilted up 35° — SONIC-1's place): the cell as
## bars + the count, the charge bar while charging, red when flat. Rewritten only when what it shows changes (no string per frame).
var charge_t := 0.0                  ## (tests) seconds the trigger has been held toward this shot
var _charge_snd: AudioStreamPlayer3D = null
var _charge_buzz := 0.0
## (sn7a-1116) a real charge-up file starts this far in (stream seconds) so it ENDS — peaks — as the charge fills: the remaining
## (len − from) ÷ pitch == charge_s. A file shorter than the charge plays from 0.
static func charge_from(len_s: float, charge_s: float, pitch: float) -> float: return clampf(len_s - charge_s * pitch, 0.0, maxf(len_s - 0.05, 0.0))
## (x7a) the charge is FELT + HEARD: the hum plays while charging, its pitch 0.6 → 1.6 with the fill; the holding hand gets a light tick
## every 0.1 s that grows with the fill (BONELAB's charge weapons buzz the same way). Stops the moment the charge ends or fires.
func _charge_feel(delta: float, c) -> void:
	var on: bool = charge_t > 0.0 and not _charge_spent
	if _charge_snd:
		var real := str((L.sfx as Dictionary).get("charge", "")) != ""
		if on and not _charge_snd.playing:
			if real: _charge_snd.pitch_scale = float((L.sfx as Dictionary).get("charge_pitch", 1.0)); _charge_snd.play(charge_from(_charge_snd.stream.get_length(), mech.charge_s(), _charge_snd.pitch_scale))
			else: _charge_snd.play()
		elif not on and _charge_snd.playing: _charge_snd.stop()
		if on and not real: _charge_snd.pitch_scale = 0.6 + clampf(charge_t / mech.charge_s(), 0.0, 1.0)
	if on and c:
		_charge_buzz -= delta
		if _charge_buzz <= 0.0:
			_charge_buzz = 0.1
			Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", 0.1 + 0.4 * clampf(charge_t / mech.charge_s(), 0.0, 1.0), 0.03)
var _charge_spent := false
var _readout: Label3D = null
var _readout_key := ""
var readout_text := ""               ## (tests) what the readout shows
func _build_readout() -> void:
	if not L.has("readout"): return
	_readout = Label3D.new(); _readout.name = "CellReadout"; _readout.transform = L.readout
	_readout.pixel_size = 0.0003; _readout.font_size = 40; _readout.outline_size = 8   # ~1.2 cm letters, "||||| 30" ≈ 5.5 cm
	_readout.modulate = L.get("beam", Color(0.4, 0.9, 1.0)); _readout.outline_modulate = Color(0, 0, 0, 0.9)
	_readout.double_sided = false; _readout.shaded = false
	TextBoard.mounted(_readout, self)                          # (SONIC-1's readout does the same: a label ON a surface)
	add_child(_readout)
	_readout_tick()

static func readout_for(rounds: int, cap: int, charge: float) -> String:
	var n := 5                                                                   # 5 bars: the words fit ACROSS the narrowest gun (laser rifle 7 cm)
	var full := int(round(float(rounds) / maxf(float(cap), 1.0) * n))
	var s := "|".repeat(full) + "·".repeat(n - full) + " %d" % rounds          # ASCII/Latin-1 only: the project draws Label3D with Godot's
	var cf := int(round(clampf(charge, 0.0, 1.0) * n))                          # fallback font (TextBoard) — no block-element glyphs in it
	if charge > 0.0: s += "\n" + "=".repeat(cf) + "·".repeat(n - cf)
	return s

func _readout_tick() -> void:
	var ch: float = charge_t / mech.charge_s() if mech.charge_s() > 0.0 else 0.0
	var key := "%d|%d|%s" % [mech.mag_rounds, int(ch * 5.0), cell_kind]
	if key == _readout_key: return
	_readout_key = key
	readout_text = readout_for(mech.mag_rounds, mech.capacity(), ch) if cell_kind != "" else NO_CELL_TEXT   # (guns8e2) an empty well says so
	if _readout:
		_readout.text = readout_text
		_readout.modulate = Color(1.0, 0.25, 0.2) if mech.mag_rounds <= 0 else L.get("beam", Color(0.4, 0.9, 1.0))
	_paint_cell()                                              # (guns8e2) the seated cell's glowing core = its charge

# ---------- (x7a-1115) THE REVOLVER'S CYLINDER ----------
## The Cylinder node (cut from the model, its vertices in MY frame) turns about its own axis (L.cyl_axis, ∥ the bore) by 60° per chamber
## (cyl_i), and swings out about the crane line (L.cyl_pivot, ∥ the bore, lower-left) by CYL_SWING when open — eased, so it's seen.
## Six rounds ride in it (ChamberRounds), shown per chamber state: live = brass + bullet, spent = a dark case; empty = none — a
## BRASS CHECK is just opening it and looking (BONELAB's revolvers show the same).
const CYL_SWING := 90.0               ## degrees: swung out to the LEFT (−X), a real double action's crane
const CYL_R := 0.0102                 ## m: chamber centres off the cylinder axis (bore (0.001, 0.056) vs axis (0.0046, 0.0464))
const CYL_BORE_DEG := 110.6           ## the bore's angle about the axis (atan2(0.0096, −0.0036)) — chamber cyl_i sits there
const CYL_Z := -0.0905                ## the cylinder's middle along the bore
var _cyl_rest := Transform3D()
## (gfmisc-1123, DK-GF-13, Zeke 8E: "the under-barrel part spins with the cylinder") the revolver's CRANE (the arm under the barrel that
## carries the cylinder out) was cut INTO the Cylinder part, so every advance orbited it about the drum axis (it sits 17/28 mm off it).
## It is its own part now (tools/gn7a_guns/cuts.json "Crane"): it swings out with the cylinder (same pivot + angle) and never spins.
var _crane_node: Node3D = null
var _crane_rest := Transform3D()
var _cyl_open_v := 0.0               ## 0 closed … 1 swung out (eased)
var _cyl_ang := 0.0                  ## radians turned (eased toward cyl_i × 60°)
var _cyl_rounds: Array = []          ## 6 MeshInstance3D (children of the Cylinder)
var _spent_mat: StandardMaterial3D = null
var cyl_shown: Array = []            ## (tests) what each chamber shows: "" | "live" | "spent"
## (gn7a-1116) the chamber circle is per LAYOUT now (the Colt Python: cyl_r / cyl_bore_deg / cyl_z); the CYL_* constants are the defaults
static func cyl_chamber_pos(k: int, n: int, axis: Vector2, r := CYL_R, bore_deg := CYL_BORE_DEG, z := CYL_Z) -> Vector3:
	var a := deg_to_rad(bore_deg) + TAU * float(k) / float(maxi(n, 1))
	return Vector3(axis.x + cos(a) * r, axis.y + sin(a) * r, z)
## (gn7a-1116) chamber k's centre in MY layout (cylinder: on its circle; a break action: L.chambers, one per barrel)
static func chamber_pos_for(Lx: Dictionary, k: int, n: int) -> Vector3:
	if Lx.has("chambers"): return (Lx.chambers as Array)[k % (Lx.chambers as Array).size()]
	return cyl_chamber_pos(k, n, Lx.cyl_axis, float(Lx.get("cyl_r", CYL_R)), float(Lx.get("cyl_bore_deg", CYL_BORE_DEG)), float(Lx.get("cyl_z", CYL_Z)))
## the cylinder's transform (my frame) for an open fraction + a turn angle — pure (tests)
static func cyl_transform(rest: Transform3D, axis: Vector2, pivot: Vector2, open_v: float, ang: float, swing_deg := CYL_SWING) -> Transform3D:
	var ax := Vector3(axis.x, axis.y, 0.0); var pv := Vector3(pivot.x, pivot.y, 0.0)
	var sb := Basis(Vector3.BACK, -ang)
	var spin := Transform3D(sb, ax - sb * ax)
	var wb := Basis(Vector3.BACK, deg_to_rad(swing_deg) * clampf(open_v, 0.0, 1.0))   # (gn7a) per layout: the grenade launcher's barrel swings 40°
	var swing := Transform3D(wb, pv - wb * pv)
	return swing * spin * rest
## ═══ (guns8e4-1122, DK-8E G7 — Zeke VR 11-22 23:03: "are you doing this by hand?" — yes: every break action's hinge was a hand-typed
## LAYOUT number, and the GL's made it WORSE) ═══ THE HINGE FROM THE MESH: a break-action barrel turns about the pin that joins it to the
## frame, so the pin lies where the barrel part and the frame TOUCH — their contact band (barrel vertices within CONTACT_M of a frame
## vertex) — at its BOTTOM (the lug under the barrel) and its FRONT (the pin sits in the frame's forward lug, ahead of the standing
## breech). → Vector3(0, y, z) in my frame, or null when the parts never touch. A LAYOUT "hinge": "mesh" uses it (the new GL), and the
## guard (harness unit/guns8e4_unit.gd B1–B4) checks EVERY break action's hinge against it and against both meshes.
const HINGE_CONTACT_M := 0.004
const HINGE_BAND_M := 0.012              ## the contact points this close above the lowest one = the pin's band
const HINGE_INSET_M := 0.01              ## the pin sits this far behind the joint's front edge (the lug wraps round it)
static var _hinge_cache := {}            ## gun_id → the mesh-derived pin
## MY hinge pin (my frame): LAYOUT "hinge" as typed, or "mesh" ⇒ hinge_from_mesh (once per gun type); null = not a break action
func hinge_pin():
	return layout_hinge(gun_id)
## (guns8e5-1122) the same pin WITHOUT a gun in the world (tests, tools, the load port): LAYOUT "hinge" as typed, or "mesh" ⇒ the GLB's
## own vertices (part vs the rest, in the model's frame — the gun draws its model unscaled at its origin), once per gun type
static func layout_hinge(gid: String):
	var Lx: Dictionary = LAYOUT.get(gid, {})
	if not Lx.has("hinge"): return null
	if Lx.hinge is Vector3: return Lx.hinge
	if not _hinge_cache.has(gid):
		var inst: Node = (load(str(Lx.glb)) as PackedScene).instantiate()
		_hinge_cache[gid] = hinge_from_mesh(model_points(inst, str(Lx.part), true), model_points(inst, str(Lx.part), false))
		inst.free()
	return _hinge_cache[gid]
## every vertex (the model root's frame) of the meshes under `part` (part_only) or not under it — an instanced model NOT in the tree
static func model_points(root: Node, part: String, part_only: bool) -> PackedVector3Array:
	var out := PackedVector3Array()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).mesh == null: continue
		var under := false; var xf := Transform3D()
		var n: Node = mi
		while n != null and n != root:
			if str(n.name) == part: under = true
			if n is Node3D: xf = (n as Node3D).transform * xf
			n = n.get_parent()
		if under != part_only: continue
		var m: Mesh = (mi as MeshInstance3D).mesh
		for si in m.get_surface_count():
			for v in (m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array): out.append(xf * v)
	return out
static func hinge_from_mesh(barrel: PackedVector3Array, frame: PackedVector3Array):
	var cell := HINGE_CONTACT_M
	var grid := {}
	for f in frame:
		var key := Vector3i(floori(f.x / cell), floori(f.y / cell), floori(f.z / cell))
		if not grid.has(key): grid[key] = []
		(grid[key] as Array).append(f)
	var cont: Array = []
	for q in barrel:
		var k0 := Vector3i(floori(q.x / cell), floori(q.y / cell), floori(q.z / cell))
		var hit := false
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					var key: Vector3i = k0 + Vector3i(dx, dy, dz)
					if not grid.has(key): continue
					for f in grid[key]:
						if (f as Vector3).distance_to(q) < HINGE_CONTACT_M: hit = true; break
					if hit: break
				if hit: break
			if hit: break
		if hit: cont.append(q)
	if cont.is_empty(): return null
	var y0 := INF
	for q in cont: y0 = minf(y0, (q as Vector3).y)
	var zf := INF
	for q in cont:
		if (q as Vector3).y <= y0 + HINGE_BAND_M: zf = minf(zf, (q as Vector3).z)
	return Vector3(0.0, y0, zf + HINGE_INSET_M)

## every vertex (my frame) of the visible meshes under `part` (or, part_only = false, everything NOT under it) — rounds/markers excluded
func part_points(part: String, part_only: bool) -> PackedVector3Array:
	var out := PackedVector3Array()
	for mi in find_children("*", "MeshInstance3D", true, false):
		var nm := str(mi.name)
		if nm.begins_with("Round") or nm.begins_with("ChamberRound") or nm.begins_with("GripMark") or (mi as MeshInstance3D).mesh == null: continue
		var under := false
		var n: Node = mi
		while n != null and n != self:
			if str(n.name) == part: under = true
			n = n.get_parent()
		if under != part_only: continue
		var xf: Transform3D = global_transform.affine_inverse() * (mi as Node3D).global_transform if is_inside_tree() else Transform3D()
		var m: Mesh = (mi as MeshInstance3D).mesh
		for si in m.get_surface_count():
			for v in (m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array): out.append(xf * v)
	return out

## (gn7a-1116) a BREAK ACTION's barrels (my frame): turned MUZZLE-DOWN by deg × open_v about the hinge pin (a line along my X through `hinge`)
static func break_transform(rest: Transform3D, hinge: Vector3, deg: float, open_v: float) -> Transform3D:
	var b := Basis(Vector3.RIGHT, -deg_to_rad(deg) * clampf(open_v, 0.0, 1.0))
	return Transform3D(b, hinge - b * hinge) * rest
## (gn7a-1116) a LEVER (my frame): turned down by deg × s about its pivot (a line along my X) — s = the slide value (0 shut … 1 thrown)
static func lever_transform(rest: Transform3D, pivot: Vector3, deg: float, s: float) -> Transform3D:
	var b := Basis(Vector3.RIGHT, deg_to_rad(deg) * clampf(s, 0.0, 1.0))
	return Transform3D(b, pivot - b * pivot) * rest
func _build_cyl_rounds() -> void:
	if _slide_node == null or _round_mesh == null: return
	_spent_mat = StandardMaterial3D.new(); _spent_mat.albedo_color = Color(0.32, 0.25, 0.14); _spent_mat.metallic = 0.8; _spent_mat.roughness = 0.6
	var n: int = mech.capacity()
	for k in n:
		var mi := MeshInstance3D.new(); mi.name = "ChamberRound%d" % k; mi.mesh = _round_mesh; mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), chamber_pos_for(L, k, n))   # along the bore
		_slide_node.add_child(mi); _cyl_rounds.append(mi)
func _cyl_look(delta: float) -> void:
	if _slide_node == null: return
	var want_v: float = mech.slide if mech.is_break() and (_slide_by != null or _slide_src.is_valid()) else (1.0 if mech.cyl_open else 0.0)   # (break9d, Zeke 19:3x) the barrels follow the hand
	_cyl_open_v = move_toward(_cyl_open_v, want_v, delta * 6.0)
	# (fix9cguns, Zeke VR 11-26 14:07 "every time I pull the trigger it looks the same") DOUBLE ACTION: the PULL turns the cylinder (a 60° step
	# that snapped in 40 ms after the shot looked like nothing on a 6-flute cylinder) — p = the pull's travel to the break, 0 once it broke
	var p: float = 0.0 if mech._pulled or mech.cyl_open or L.has("hinge") else clampf(_trig_val / FirearmMech.TRIG_ON, 0.0, 1.0)
	var want := TAU * (float(mech.cyl_i) + p) / float(maxi(mech.capacity(), 1))
	_cyl_ang = lerp_angle(_cyl_ang, want, clampf(delta * 25.0, 0.0, 1.0))
	if L.has("hinge"): _slide_node.transform = break_transform(_cyl_rest, hinge_pin() if hinge_pin() is Vector3 else Vector3.ZERO, float(L.get("break_deg", 30.0)), _cyl_open_v)   # (gn7a) a break action tips down
	else: _slide_node.transform = cyl_transform(_cyl_rest, L.cyl_axis, L.cyl_pivot, _cyl_open_v, _cyl_ang, float(L.get("cyl_swing", CYL_SWING)))
	if _crane_node: _crane_node.transform = cyl_transform(_crane_rest, L.cyl_axis, L.cyl_pivot, _cyl_open_v, 0.0, float(L.get("cyl_swing", CYL_SWING)))
	cyl_shown = []
	for k in _cyl_rounds.size():
		var c: int = int(mech.cyl[k]) if k < mech.cyl.size() else 0
		var mi: MeshInstance3D = _cyl_rounds[k]
		mi.visible = c != FirearmMech.Chamber.NONE
		mi.material_override = _spent_mat if c == FirearmMech.Chamber.SPENT else null
		if c == FirearmMech.Chamber.NONE and (k == ghost_chamber or (ghost_all and ghost_chamber >= 0)) and _sim_t < _ghost_until:   # (guns8e2) the WILL-SEAT ghost round
			mi.visible = true; mi.material_override = _ghost_round_mat()
		cyl_shown.append(["", "live", "spent"][c])
## swing the cylinder out / in (B/Y tap, a hand on it, desktop/bot op) — the server hears it so its copy loads the same chambers
func cylinder(open: bool) -> bool:
	if not mech.open_cylinder(open): return false
	if Net.online(): Net.firearms.act(self, "cyl_open" if open else "cyl_close")
	_play("rack" if open else "chamber")
	if _slide_by != null and is_instance_valid(_slide_by): _begin_slide(_slide_by)   # (break9d) a hand on it starts over from HERE
	elif _slide_src.is_valid(): slide_hand(_slide_src)
	_after_events()
	return true
## the ejector rod (B/Y held with the cylinder open): every case out, each one flies
const TIP_UP_Y := 0.7                ## (fix9cguns) the bore's world-up component past which an open cylinder's cases fall out (~44° up)
func cyl_eject() -> Array:
	var r: Array = mech.eject_cylinder()
	if int(r[0]) + int(r[1]) > 0 and Net.online(): Net.firearms.act(self, "cyl_eject")
	_after_events()
	return r
## (bot/tests) the revolver's B/Y rule: a hold ejects (open), a tap swings it OUT — never in (guns8e-1121, Zeke 19:53: "you'd have to
## actually SLAP it"): an open cylinder / break action closes by a SLAP, a WRIST FLICK or a hand pushing it home (_close_step)
static func revolver_button(held_s: float, open: bool) -> String:
	if held_s >= EJECT_HOLD_S: return "eject" if open else ""
	return "" if open else "open"

# ---------- (guns8e-1121) CLOSE BY SLAP / WRIST FLICK + the HK SLAP (spec §7 build 2–5, §6.2) ----------
## BONELAB has no revolver; its slap number is Gun.OnCollisionEnter's: impulse > 1 N·s within 0.08 m of the part (asm RVA 0x24BE720).
## Our hands are not colliders on the gun, so the slap is measured on the hand: its velocity RELATIVE TO THE GUN, along the close
## direction, × a hand's mass (HAND_KG 1.65) > SLAP_J, while the palm is within SLAP_R of the part. The FLICK: the gun's own angular
## velocity about the hinge, in the closing sense, ≥ FLICK_RAD_S for FLICK_TICKS physics ticks — revolver: ROLL RIGHT (the crane
## swings in from the left), break action: MUZZLE UP. The same slap on a LOCKED-BACK MP5/SMG handle releases the bolt (the HK slap).
const SLAP_J := 1.0                   ## N·s [BONELAB Gun.OnCollisionEnter]
const SLAP_R := 0.08                  ## m [BONELAB: 0.08 from the handle helper]
const FLICK_RAD_S := 6.0              ## rad/s ≈ 340°/s [spec §7-3, tune; a real flick is 400–800°/s]
const FLICK_TICKS := 2
var slap_sources: Array = []          ## (tests/bot) Callables → a hand's world position (else the holder's two palms)
var closes_by := {}                   ## (tests) how each close / release happened: "slap" | "flick" | "hand" | "hk_slap"
var flick_w := 0.0                    ## (tests) the last tick's closing angular velocity (rad/s)
var _flick_n := 0
var _prev_b := Basis()
var _prev_ok := false
var _slap_prev := {}
## (break9d-1127) a palm inside SLAP_R while a hand holds the barrels / crane is no slap until it has LEFT the zone: the support hand that
## opened the GL sits in its slap zone, and letting go of the barrels slapped it shut again (xr/breaksupport S3a)
var _slap_off := {}
## the closing sense of an angular velocity in MY frame (rad/s): revolver roll right (about the bore, −Z), break action muzzle up (+X)
static func flick_sense(is_break: bool, w_local: Vector3) -> float: return w_local.x if is_break else -w_local.z
## where a slap must land (MY frame) and the way it must push: the open part's middle; the locked handle for the HK slap
func slap_target() -> Array:
	if mech.is_revolver():
		if _slide_node == null: return []
		var n: int = maxi(mech.capacity(), 1); var c := Vector3.ZERO
		for k in n: c += chamber_pos_for(L, k, n)
		c /= float(n)
		var at: Vector3 = global_transform.affine_inverse() * ((_slide_node.get_parent() as Node3D).global_transform * (_slide_node.transform * c)) if _slide_node.is_inside_tree() else c
		if mech.is_break(): at = (at + (L.muzzle as Vector3)) * 0.5     # the barrels: half-way to the muzzle (where a palm slaps them up)
		return [at, Vector3.UP if mech.is_break() else Vector3.RIGHT]
	return [slide_at_now(), Vector3.ZERO]                                  # the HK slap: any direction INTO the handle (gfgrab: where it IS)
func _hold_rig():
	var c = _xr_hand()
	var n = c
	while n != null and not (n is Node and n.get("palm_l") != null): n = n.get_parent() if n is Node else null
	return [n, c]
func _slap_points() -> Dictionary:
	var out := {}
	for k in slap_sources.size():
		var p = (slap_sources[k] as Callable).call()
		if p != null: out["t%d" % k] = p
	if not slap_sources.is_empty(): return out
	var rc: Array = _hold_rig()
	var rig = rc[0]
	if rig == null: return out
	if rig.palm_l and rig.get("left") != rc[1]: out["l"] = rig.palm_l.global_position     # never the hand holding me
	if rig.palm_r and rig.get("right") != rc[1]: out["r"] = rig.palm_r.global_position
	return out
func _close_step(delta: float) -> void:
	if Net.online() and owner_peer != Props.my_id(): _prev_ok = false; _slap_prev.clear(); _slap_off.clear(); return   # only the gun's simulator decides (an observer's copy is interpolated)
	var want_close: bool = mech.is_revolver() and mech.cyl_open
	var want_hk: bool = not mech.is_revolver() and mech.locked and bool(mech.gun.get("slap_release", false))
	var B := global_basis.orthonormalized()
	if not want_close and not want_hk: _flick_n = 0; _prev_b = B; _prev_ok = true; _slap_prev.clear(); _slap_off.clear(); return
	if want_close and _prev_ok and delta > 0.0:
		var q := (_prev_b.inverse() * B).get_rotation_quaternion()
		var ang := q.get_angle(); if ang > PI: ang -= TAU
		var w := q.get_axis() * ang / delta if ang != 0.0 else Vector3.ZERO
		flick_w = flick_sense(mech.is_break(), w)
		_flick_n = _flick_n + 1 if flick_w >= FLICK_RAD_S else 0
		if _flick_n >= FLICK_TICKS: _close_by("flick"); return
	_prev_b = B; _prev_ok = true
	var tg: Array = slap_target()
	if tg.is_empty(): return
	var inv := global_transform.affine_inverse()
	var pts := _slap_points()
	for k in pts:
		var lp: Vector3 = inv * (pts[k] as Vector3)
		var inside: bool = lp.distance_to(tg[0]) <= SLAP_R
		if inside and (_slide_by != null or _slide_src.is_valid()): _slap_off[k] = true   # the hand ON it (or beside it) isn't slapping
		elif not inside: _slap_off.erase(k)
		if _slap_prev.has(k) and delta > 0.0 and inside and not _slap_off.has(k):
			var v: Vector3 = (lp - (_slap_prev[k] as Vector3)) / delta
			var d: Vector3 = tg[1] if tg[1] != Vector3.ZERO else ((tg[0] as Vector3) - (_slap_prev[k] as Vector3)).normalized()
			if v.dot(d) * HAND_KG > SLAP_J:
				_slap_prev.clear(); _slap_off.clear()
				if want_close: _close_by("slap")
				else: closes_by["hk_slap"] = int(closes_by.get("hk_slap", 0)) + 1; slide_release(); press_buzz_gun(0.5)
				return
		_slap_prev[k] = lp
	for k in _slap_prev.keys(): if not pts.has(k): _slap_prev.erase(k); _slap_off.erase(k)
func _close_by(how: String) -> void:
	_flick_n = 0; _slap_prev.clear(); _slap_off.clear()
	if cylinder(false): closes_by[how] = int(closes_by.get(how, 0)) + 1; press_buzz_gun(0.5)
## a short buzz on the hand holding me (the close clack / the HK slap) — amplitude × 40 ms
func press_buzz_gun(amp: float) -> void:
	var c = _xr_hand()
	if c: Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", amp, 0.04)

func _xr_hand():
	if not is_picked_up(): return null
	var c = get_picked_up_by_controller()
	return c if c is XRController3D else null

## server (firearms.gd) decided my shot flew: my server copy is already advanced by its own trigger()
func server_fired() -> void:
	_after_events(true)

## the server's word on me — the holder trusts its own prediction unless the server refused (then it resyncs)
func server_state(rounds: int, chamber: int, locked: bool, mag_in: bool, cyl := -1) -> void:
	mech.mag_rounds = rounds; mech.chamber = chamber; mech.locked = locked
	if locked: mech.slide = 1.0
	mech.mag_in = mag_in
	# (w5-netvis) the revolver's cylinder: only a copy I don't hold follows the server (mine predicted it already; a late echo
	# of "open" after I'd closed it would swing it back out). _cyl_look eases the swing + shows the rounds per chamber.
	if cyl >= 0 and mech.is_revolver() and not (Net.online() and owner_peer == Props.my_id()):
		if mech.set_cyl_word(cyl): cyl_synced += 1
var cyl_synced := 0                  ## (tests) server cylinder states my (observer) copy took

## someone else fired me (I am not the holder): fx + my copy's slide cycle
var remote_shots := 0                ## (tests) shots by someone else that reached my copy
func remote_shot(origin: Vector3, dir: Vector3, sd := 0) -> void:
	remote_shots += 1
	_play("shot"); _shot_fx_state(); _cycle = 0.0 if not mech.is_manual() else -1.0
	GunFx.muzzle(Net.world, origin, dir, big_flash(), L.get("beam", Color(0, 0, 0, 0)))
	if mech.is_energy(): mech.mag_rounds = maxi(mech.mag_rounds - 1, 0); mech._since_shot = 0.0   # (x7a) my copy's readout counts the holder's shot down
	if mech.is_revolver() and not mech.cyl.is_empty():                                             # (x7a) my copy's cylinder turns + that chamber is spent
		mech.cyl_i = (mech.cyl_i + 1) % mech.cyl.size(); mech.cyl[mech.cyl_i] = FirearmMech.Chamber.SPENT
	if Net.firearms:
		for pd in FirearmMech.pellet_dirs(dir, mech.pellets(), float(mech.cart.get("cone_deg", 0.0)), sd):
			Net.firearms.tracer(origin, (pd as Vector3) * float(mech.cart.get("v0", 360.0)), mech.cart)

# ---------- events → sounds, fx, recoil, the shot ----------
var _sim_t := 0.0
func _after_events(server_only := false) -> void:
	var evs: Array = mech.events
	var fresh: int = mini(int(mech.ev_total) - _ev_seen, evs.size())
	_ev_seen = int(mech.ev_total)
	var fired := false                        # (7B) a "chamber" in the same batch as a shot = the gun cycling itself
	var released := false                     # (7B) … after a release = the slide dropping (its own sound)
	for i in range(evs.size() - fresh, evs.size()):
		var e: String = evs[i]
		if server_only:
			if e == "fire": _play("shot")
			continue
		match e:
			"fire": _on_fire(); fired = true
			"dry": _play("dry")
			"eject_spent": _eject_case(false)
			"eject_live": _eject_case(true); _play("rack")
			"load": _play("load")
			"chamber", "home":
				if not released: _play("cycle" if fired else "chamber" if not _has_sfx("hand_home") else "hand_home")   # (7B) after a release: its sound IS the slide going home; (mp5snd) fired = the gun cycling itself
			"release":
				if _has_sfx("release"): _play("release"); released = true
				else: _play("chamber")
			"lock": _play("lock")                 # (7B) the slide / bolt catches open on the last round

var rise_peak_deg := 0.0              ## (tests) the muzzle's rise above its elevation at the shot, peak within 0.4 sim-s …
var rise_back_deg := 0.0             ## … and what's left 0.45 sim-s after it (recovery)
var _rise_t0 := -1.0
var _rise_el0 := 0.0
func _elev() -> float: return rad_to_deg(asin(clampf(bore_dir().y, -1.0, 1.0)))

func _on_fire() -> void:
	_rise_t0 = _sim_t; _rise_el0 = _elev(); rise_peak_deg = 0.0; rise_back_deg = 0.0
	_play("shot"); _shot_fx_state(); _cycle = 0.0 if not (mech.locked or mech.is_manual()) else -1.0
	_kick()
	var mz := muzzle_world(); var d := fire_dir()                         # (gfshoulder-1123, DK-GF-7) zeroed to the sights
	GunFx.muzzle(Net.world, mz, d, big_flash(), L.get("beam", Color(0, 0, 0, 0)))
	if Net.firearms:
		for pd in FirearmMech.pellet_dirs(d, mech.pellets(), float(mech.cart.get("cone_deg", 0.0)), Net.firearms.shot_seed(prop_id, mech.shots)):
			Net.firearms.tracer(mz, (pd as Vector3) * float(mech.cart.get("v0", 360.0)), mech.cart)
		Net.firearms.shot(self, mz, d)
	var c = _xr_hand()
	if c: Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", clampf(mech.impulse() / 12.0, 0.2, 1.0), 0.07)

## [§3.3] ONE impulse at the muzzle, J = 4 × m·v, straight back along the bore (+ a small sideways jitter). Held: the gun + the
## holding hand(s) take it as one rigid lump (BONELAB's gun is jointed to a 1.65 kg hand body) — the muzzle above the grip makes the
## same impulse a torque ⇒ the muzzle rises by itself; the hold's spring is the wrist bringing it back. Free: on the gun alone.
func _kick() -> void:
	var J: float = mech.impulse()
	var st := PhysicsServer3D.body_get_direct_state(get_rid())
	if st == null or freeze or J <= 0.0: return
	var com: Vector3 = global_position + st.center_of_mass
	var mz := muzzle_world()
	var d2: float = maxf((mz - com).length_squared(), 1e-4)
	var side := global_basis.x.normalized() * randf_range(-JITTER, JITTER) * J / minf(d2, 0.08)
	var Jv: Vector3 = -bore_dir() * J + side
	var hands: Array = _hand_points()
	last_recoil = {"J": snappedf(J, 0.001), "Jv": [Jv.x, Jv.y, Jv.z], "hands": hands.size(), "held": not hands.is_empty()}
	if hands.is_empty():
		PhysSafe.impulse_at(self, Jv, mz - global_position, "firearm.gd:_kick")
		last_recoil["dv"] = snappedf(J / mass, 0.001)
		return
	var r := recoil_response(mass, com, _inertia_world(st), hands, mz, Jv)
	var butt = braced_butt()                                           # (d7b-rest-1115) a stock in the shoulder takes the kick
	if butt is Vector3:
		r = recoil_braced(mass, com, _inertia_world(st), hands, mz, Jv, butt, -bore_dir(), SHOULDER_KG)
		last_recoil["braced"] = true; last_recoil["shoulder_J"] = snappedf(float(r[2]), 0.001); last_recoil["shove_mps"] = snappedf(float(r[2]) / SHOULDER_KG, 0.001)
		var hc = _xr_hand()
		if hc and float(r[2]) > 0.0: Haptics.pulse("L" if str(hc.tracker).begins_with("right") else "R", clampf(float(r[2]) / 40.0, 0.2, 1.0), 0.09)   # the shoulder thump: the OTHER (support) hand
	else: last_recoil["braced"] = false
	if wrist != null and not (butt is Vector3):                     # (guns8c-1121) the gun's own WRIST YIELD (see _wrist below)
		wrist_kick.kick(_sim_t, wrist, 1.0, hands.size()); last_recoil["wrist_deg"] = snappedf(rad_to_deg(wrist_kick.amp), 0.1)
	linear_velocity += PhysSafe.vel(r[0], "firearm.gd:_kick"); angular_velocity += PhysSafe.vel(r[1], "firearm.gd:_kick")
	last_recoil["dv"] = snappedf((r[0] as Vector3).length(), 0.001); last_recoil["dw"] = snappedf((r[1] as Vector3).length(), 0.001)
	last_recoil["rise_axis_w"] = snappedf((r[1] as Vector3).dot(global_basis.x), 0.001)      # + = muzzle up (about my +X)

## (guns8c-1121, Zeke 11-21 VR: "a real Deagle almost hits 45 degrees") THE WRIST YIELD. MEASURED (harness gunflip.py, base): the
## 9 mm AND the .44 Desert Eagle both peaked at 29.97° — the kick's spin (68 rad/s for either: J grows 2.4× but so does the lump it
## turns) is past the engine's angular-velocity cap (Jolt ~47 rad/s), so every pistol flips the same. A real Deagle flips because
## the WRIST gives way to a 0.6 kg slide slamming back on a high bore axis — so (like SONIC-1, sonic_gun.gd _hold_target) the hold
## TARGET itself turns muzzle-up about the grip by the gun's profile (firearms.json guns.*.wrist → RecoilProfile) and recovers;
## two hands = its two_hand_scale. A gun with no "wrist" record is unchanged (physics alone).
var wrist: RecoilProfile = null
var wrist_kick := RecoilProfile.State.new()
func _wrist(T: Transform3D) -> Transform3D:
	if wrist == null or not wrist_kick.active(_sim_t): return T
	var a: float = wrist_kick.angle(_sim_t); var b: float = wrist_kick.back(_sim_t)
	var piv: Vector3 = grips[0].at if not grips.is_empty() else Vector3.ZERO
	return T * Transform3D(Basis(), Vector3(0, 0, b)) * Transform3D(Basis(), piv) * Transform3D(Basis(Vector3.RIGHT, a), Vector3.ZERO) * Transform3D(Basis(), -piv)

## the gun + hands as one rigid body: → [Δv of the GUN's centre of mass, Δω] for impulse Jv at point `at` (static: unit-tested)
static func recoil_response(m_gun: float, com_gun: Vector3, I_gun: Basis, hands: Array, at: Vector3, Jv: Vector3) -> Array:
	var M := m_gun + HAND_KG * hands.size()
	var c := com_gun * m_gun
	for h in hands: c += (h as Vector3) * HAND_KG
	c /= M
	var I := _shift(I_gun, m_gun, com_gun - c)
	for h in hands: I = _add_b(I, _shift(Basis().scaled(Vector3.ONE * HAND_I), HAND_KG, (h as Vector3) - c))
	var dv_c := Jv / M
	var dw: Vector3 = I.inverse() * (at - c).cross(Jv)
	return [dv_c + dw.cross(com_gun - c), dw]

## (d7b-rest-1115) the same lump with the stock BRACED: the shoulder at `butt` is a one-sided contact along `back` (the bore's
## backward direction) with a body of mass m_sh behind it. → [Δv of the gun's COM, Δω, λ = the impulse the shoulder took (≥ 0)].
## Plastic contact (the butt ends at the body's speed along `back`, no bounce); a kick that would move the butt AWAY from the
## shoulder gets no contact (λ = 0 ⇒ exactly recoil_response). Static: unit-tested (unit/stock_unit).
static func recoil_braced(m_gun: float, com_gun: Vector3, I_gun: Basis, hands: Array, at: Vector3, Jv: Vector3, butt: Vector3, back: Vector3, m_sh: float) -> Array:
	var M := m_gun + HAND_KG * hands.size()
	var c := com_gun * m_gun
	for h in hands: c += (h as Vector3) * HAND_KG
	c /= M
	var I := _shift(I_gun, m_gun, com_gun - c)
	for h in hands: I = _add_b(I, _shift(Basis().scaled(Vector3.ONE * HAND_I), HAND_KG, (h as Vector3) - c))
	var Ii := I.inverse()
	var n := back.normalized()
	var dv := Jv / M
	var dw: Vector3 = Ii * (at - c).cross(Jv)
	var rb := butt - c
	var vn: float = (dv + dw.cross(rb)).dot(n)          # how fast the butt now drives back into the shoulder
	var lam := 0.0
	if vn > 0.0 and m_sh > 0.0:
		var k_gun: float = 1.0 / M + n.dot((Ii * rb.cross(n)).cross(rb))   # 1 / the lump's effective mass at the butt along n
		lam = vn / (k_gun + 1.0 / m_sh)                  # both end at one speed along n (the body moves back λ/m_sh)
		dv -= n * (lam / M); dw -= Ii * rb.cross(n * lam)
	return [dv + dw.cross(com_gun - c), dw, lam]

## (d7b-rest-1115 → gfshoulder-1123) where my butt meets the shoulder, if it's braced (else null): a stock gun (LAYOUT stock + data shoulder_m),
## held, the stock point within SHOULDER_BRACE_M of the shoulder pull's own contact on the chest patch (shoulder_contact_for). Bots/tests: bot_braced = true braces whatever the pose (no head to measure from).
var bot_braced := false
var test_held := false               ## (tests) count as held for braced_butt (unit/gfshoulder_unit B)
func braced_butt():
	if not L.has("stock") or float(mech.gun.get("shoulder_m", 0.0)) <= 0.0: return null
	var stock: Vector3 = global_transform * (L.stock as Vector3)
	if bot_braced and (bot_trigger_hands > 0 or desktop_held): return stock
	if not (is_picked_up() or test_held): return null
	var ct = shoulder_contact_for(global_transform)                # (gfshoulder-1123, spec W5) THE pull's contact — one point, not L.rear vs sight_rear
	return stock if ct != null and float(ct.d) <= SHOULDER_BRACE_M else null

static func _shift(I: Basis, m: float, d: Vector3) -> Basis:              ## parallel axis: I + m(|d|²E − d dᵀ)
	var dd := d.length_squared()
	return _add_b(I, Basis(Vector3(dd - d.x * d.x, -d.y * d.x, -d.z * d.x), Vector3(-d.x * d.y, dd - d.y * d.y, -d.z * d.y), Vector3(-d.x * d.z, -d.y * d.z, dd - d.z * d.z)) * m)

static func _add_b(a: Basis, b: Basis) -> Basis: return Basis(a.x + b.x, a.y + b.y, a.z + b.z)

func _inertia_world(st: PhysicsDirectBodyState3D) -> Basis:
	var inv: Basis = st.inverse_inertia_tensor
	if absf(inv.determinant()) < 1e-12: return Basis().scaled(Vector3.ONE * 0.003)
	return inv.inverse()

## the holding hands, world points (XR: primary + secondary unless the second is on my slide; a bot: its hand count at the grip)
func _hand_points() -> Array:
	var out: Array = []
	if is_picked_up() and _grab_driver:
		for g in [_grab_driver.primary, _grab_driver.secondary]:
			if g and is_instance_valid(g) and (g.by != _slide_by or mech.is_pump()): out.append(global_transform * g.transform.origin)   # a hand on the PUMP still holds the gun
	elif bot_trigger_hands > 0 or desktop_held:
		out.append(global_transform * (grips[0].at as Vector3))
		var sg = _support_grip()
		if bot_trigger_hands >= 2: out.append(global_transform * (L.slide as Vector3 if mech.is_pump() else (sg.at as Vector3 if sg else Vector3(0.0, 0.0, -0.04))))   # pistol: a support hand under the grip; shotgun: on the fore-end
	return out

# ---------- the slide by hand ----------
func pick_up(by: Node3D) -> void:
	var was := is_picked_up()
	super.pick_up(by)
	if was and _grab_driver and _grab_driver.secondary and _grab_driver.secondary.by == by and _on_trigger_grip(by) and not _on_trigger_grip(_grab_driver.primary.by):
		_swap_roles()                                                   # (guns8d) the hand on the PISTOL GRIP owns the gun, whatever came first
	elif was and _grab_driver and _grab_driver.secondary and _grab_driver.secondary.by == by and not _took_slide(by) and _support_grip() == null:
		_support_drive(_grab_driver.secondary)                          # (guns8d) a pistol's support hand never steers it
	elif was and _grab_driver and _grab_driver.secondary and _grab_driver.secondary.by == by and not _took_slide(by):
		_grab_driver.secondary.drive_aim *= aim_lever_w(_grab_driver.primary, _grab_driver.secondary)   # (guns8e4 G5) a short lever never steers
	if was and _grab_driver and _grab_driver.secondary and _grab_driver.secondary.by == by and hover_aim_on:
		_grab_driver.secondary.aim_off = hover_aim_off(_grab_driver.secondary)   # (guns8e5) a hovering support hand never tilts the barrel
	if was and _grab_driver and _grab_driver.secondary and _grab_driver.secondary.by == by and _took_slide(by):
		_grab_driver.secondary.drive_position = 0.0; _grab_driver.secondary.drive_angle = 0.0
		if not mech.is_pump(): _grab_driver.secondary.drive_aim = 0.0     # the PUMP hand still aims the gun (rifle-style support)
		else: _grab_driver.secondary.drive_aim = PUMP_AIM * aim_lever_w(_grab_driver.primary, _grab_driver.secondary)   # (gripsB B5) BONELAB pump look 0.9
		_begin_slide(by)

## (gfmisc-1123) a hand takes my slide/pump: where it is now (my frame) and the slide value then. A PUMP remembers the hand's point ON the
## pump line (the BONELAB handle point, §4.4) and reads that point every tick instead of the hand's origin.
const SLIDE_SETTLE_TICKS := 3          ## (gfmisc) the rig snaps the drawn hand (and its pickup) to the grip pose after a grab: re-anchor till then
var _slide_settle := 0
func _begin_slide(by: Node3D) -> void:
	_slide_by = by; _slide_start = mech.slide
	_slide_settle = SLIDE_SETTLE_TICKS if (_bolt_turn() or (pump_point_on and mech.is_pump())) else 0
	_anchor_slide(by)

## (gfmisc) the hand's point on the knob / pump line, in the hand's frame, from where the hand is NOW (the stage starts here)
func _anchor_slide(by: Node3D) -> void:
	var hx: Transform3D = by.global_transform
	if _bolt_turn():
		var kn: Vector3 = part_gun_xf(mech.slide) * part_gun_xf(0.0).affine_inverse() * (L.slide as Vector3)   # the knob where it is now
		_slide_hand_pt = hx.affine_inverse() * (global_transform * kn)
		_slide_base = kn; _bolt_stage(kn)
		return
	if pump_point_on and mech.is_pump():
		var hg: Vector3 = global_transform.affine_inverse() * hx.origin
		var on_line := Vector3((L.slide as Vector3).x, (L.slide as Vector3).y, hg.z)      # the pump line runs along the bore through L.slide
		_slide_hand_pt = hx.affine_inverse() * (global_transform * on_line)
		_slide_last_b = hx.basis.orthonormalized(); _slide_last_g = on_line
		_slide_base = on_line
	else:
		_slide_hand_pt = Vector3.ZERO
		_slide_base = global_transform.affine_inverse() * hx.origin

## ═══ ROLES BY GRIP (guns8d-1121, DK-8D-0 item 4; Zeke VR 11-21: "the second hand steals the aim") ═══ BONELAB (spec §3): the trigger is
## read from the hand on Gun.triggerGrip (the pistol grip) — never "the first hand"; a handgun's support hand has look/twist/swing 0 and
## position 0.15 (HandgunVirtualController), a rifle's fore-end hand aims the barrel line. Ours was: trigger + base pose = the grab driver's
## PRIMARY = the FIRST hand ⇒ take a rifle by the fore-end, then the grip ⇒ the fore-end hand fired + the grip hand only aimed; and a
## pistol's cupping hand got drive_aim 1.0 (steered it). Now: the trigger grip = grips[0] (or "trigger": true); a hand taking it second
## SWAPS the driver's primary/secondary; the trigger reads only a hand ON it (fore-end only ⇒ carried, the trigger does nothing); a gun with
## no support grip (a pistol) gives its second hand drive_aim 0 + position 0.15. Guard: harness unit/guns8d_unit.gd R1–R4.
const PISTOL_SUPPORT_POS := 0.15
func is_trigger_grip(g) -> bool:
	return g is Dictionary and not (g as Dictionary).is_empty() and (bool((g as Dictionary).get("trigger", false)) or (not grips.is_empty() and g == grips[0]))
func _on_trigger_grip(by) -> bool:
	return by != null and _held_grip.has(by) and is_trigger_grip(_held_grip[by])

## ═══ (guns8e5-1122, DK-8E — Zeke VR 11-22 "MP5 underbarrel jank", his 01:2x answer: "my hand was HOVERING UNDER the handguard in a
## REVERSED grip") ═══ XR Tools' two-hand aim turns the gun so the support GRAB POINT lies on the line primary hand → the support hand's
## CONTROLLER position. A support hand takes its grip from up to its reach (12–14 cm, not touching), so that gap became barrel tilt the
## moment it grabbed: MEASURED headless (probe scratch/guns8e5 hover2.gd), hand below the handguard by 4 / 8 / 12 cm ⇒ the muzzle
## dropped 6 / 13 / 19° on the AK, the AR and the MP5 (the MP5 8.7° even at 0 cm: its pickup sits 7.8 cm off its support grip). The class
## rule for every gun: the aim goes through the grab point's offset FROM THE HAND at grab time (Grab.aim_off, hand frame) — nothing turns
## when a hand grabs; moving that hand still aims the gun. A/B: IRIS_HOVER_AIM=0. Guard: harness guns8d_unit H1 (every two-hand gun).
static var hover_aim_on := OS.get_environment("IRIS_HOVER_AIM") != "0"
func hover_aim_off(gs) -> Vector3:
	return grabber_home(gs.by as Node3D).affine_inverse() * (global_transform * (gs.transform as Transform3D).origin)   # the hand where it WILL be (a blocked collision hand rides off its target until the exception lands — the grab point uses the same pose)

func _swap_roles() -> void:
	var gp = _grab_driver.primary; var gs = _grab_driver.secondary
	_grab_driver.primary = gs; _grab_driver.secondary = gp
	gs.drive_position = 1.0; gs.drive_angle = 1.0; gs.drive_aim = 0.0
	if _support_grip() == null: _support_drive(gp)                    # a pistol: the other hand only cups it
	else: gp.drive_position = 0.0; gp.drive_angle = 0.0; gp.drive_aim = aim_lever_w(gs, gp)    # a rifle: the fore-end hand aims the barrel line (guns8e4 G5: × its lever)
	if gp.by == _slide_by and not mech.is_pump(): gp.drive_aim = 0.0
	elif gp.by == _slide_by: gp.drive_aim *= PUMP_AIM                   # (gripsB B5)
	if hover_aim_on: gp.aim_off = hover_aim_off(gp)                      # (guns8e5) the fore-end hand (now the aiming one): no tilt at the swap
	roles_swapped += 1
	if _grab_driver.has_method("_update_weight"): _grab_driver._update_weight()
var roles_swapped := 0                ## (tests)

## ═══ (guns8e4-1122, DK-8E G5 — Zeke VR 11-22 22:53: the second-hand grip is still "janky" on all guns; 22:51: the MP5 "underbarrel"
## grab misbehaves) ═══ XR Tools' grab driver AIMS the gun with the second hand by turning it about the PRIMARY hand so the second grip
## lies on the line to the second hand: the turn per cm of hand shake is 1 / (lever arm). 8D made every surface grabbable (free cover
## grips), so a second hand on the mag, the receiver top or the stock — 2–10 cm from the grip hand — got drive_aim 1.0 and turned the gun
## 6–30° per cm of tracking noise (and backwards from the stock). BONELAB (spec §3): only fore-end/barrel grips aim (RifleVirtualController
## line), mag/receiver grips don't. The CLASS rule for every gun and every second hand: aim × its lever = how far AHEAD of the primary grab
## point (along the bore) the second grab point sits: 0 within AIM_LEVER_0, full from AIM_LEVER_1, smooth in between; behind ⇒ 0.
## Guard: harness unit/guns8e4_unit.gd A1–A3.
const AIM_LEVER_0 := 0.10            ## m ahead of the grip hand: below this a second hand never turns the gun (mag well, receiver)
const AIM_LEVER_1 := 0.18            ## m: from here a second hand aims fully (every fore-end/handguard: MP5 0.29, AK 0.36, AR 0.36)
static func aim_lever_k(ahead_m: float) -> float:
	return smoothstep(AIM_LEVER_0, AIM_LEVER_1, ahead_m)
func aim_lever_w(prim, sec) -> float:
	if prim == null or sec == null or not is_instance_valid(prim) or not is_instance_valid(sec): return 1.0
	var a: Vector3 = prim.transform.origin; var b: Vector3 = sec.transform.origin   # each hand's grab point, in MY frame
	last_aim_lever = a.z - b.z                                        # the bore is −Z: ahead = a.z − b.z
	return aim_lever_k(last_aim_lever)
var last_aim_lever := -1.0           ## (tests)

func _support_drive(gr) -> void:
	gr.drive_position = PISTOL_SUPPORT_POS; gr.drive_angle = 0.0; gr.drive_aim = 0.0

## the hand whose trigger fires me: the XR primary, only while it holds the trigger grip
func trigger_hand():
	var c = _xr_hand()
	if c == null or not _grab_driver or not _grab_driver.primary: return null
	return c if _on_trigger_grip(_grab_driver.primary.by) else null

func let_go(by: Node3D, lv: Vector3, av: Vector3) -> void:
	if by == _slide_by: _slide_let_go()
	super.let_go(by, lv, av)

## (g7a-1115) the grip the hand actually took decides (prop.gd scored it); the distance test is the fallback for a hand with no grip
func _took_slide(by: Node3D) -> bool:
	if _held_grip.has(by): return bool((_held_grip[by] as Dictionary).get("slide", false))
	return _on_slide_grip(by.global_position)

func _on_slide_grip(at: Vector3) -> bool:
	var r := 0.07
	for g in grips: if g.get("slide", false): r = float(g.reach)
	return (global_transform * slide_at_now()).distance_to(at) < r          # (gfgrab-1123) where the handle IS (locked back too)

## (gfgrab-1123, DK-GF-5) the slide/handle grip spot (MY frame) where the moving part is NOW (home when it's home)
func slide_at_now() -> Vector3:
	if _follow_s <= 1e-4 or mech.is_revolver() or not hand_rides_on: return L.slide as Vector3
	return part_gun_xf(_follow_s) * part_gun_xf(0.0).affine_inverse() * (L.slide as Vector3)

## (rifle6b) my support grip (a long gun's fore-end), or null
func _support_grip():
	for g in grips: if g.get("support", false): return g
	return null

## (gfmisc) is my slide a TURN BOLT worked in two stages?
func _bolt_turn() -> bool: return bolt_turn_on and mech.is_bolt() and L.has("bolt_axis")
func _bolt_angle(g: Vector3) -> float:
	var ax: Vector3 = L.bolt_axis
	return atan2(g.y - ax.y, g.x - ax.x)
## (gfmisc) start a stage at the hand's point g (my frame): TURN while the bolt is down/turning (value ≤ BOLT_LIFT_S), else SLIDE
func _bolt_stage(g: Vector3) -> void:
	_bolt_turning = mech.slide <= BOLT_LIFT_S + 1e-4 and not (mech.slide >= BOLT_LIFT_S - 1e-4 and _bolt_went)
	_bolt_th0 = _bolt_angle(g); _bolt_v0 = mech.slide; _bolt_v0_turn = mech.slide; _bolt_z0 = g.z
	_bolt_th_up = _bolt_th0 + deg_to_rad(BOLT_LIFT_DEG) * (1.0 - mech.slide / BOLT_LIFT_S)
	_bolt_went = false
## (gfmisc) the bolt's value from the hand's point g: TURN = the angle turned (handle on the right: up = +angle about +Z), axial ignored;
## at ≥ 0.99 up it switches to SLIDE (the throw from here); back home (≤ BOLT_LIFT_S) it switches to TURN again
func _bolt_value(g: Vector3) -> float:
	var thr := maxf(float(mech.gun.get("slide_m", 0.09)), 1e-3)
	if _bolt_turning:
		var d := wrapf(_bolt_angle(g) - _bolt_th0, -PI, PI)
		var lift := clampf(_bolt_v0 / BOLT_LIFT_S + d / deg_to_rad(BOLT_LIFT_DEG), 0.0, 1.0)
		if lift >= BOLT_FREE_AT and (lift >= 0.99 or g.z - _bolt_z0 > 0.004):   # fully up, or mostly up and the hand already pulls back
			_bolt_turning = false; _bolt_v0 = BOLT_LIFT_S; _bolt_z0 = g.z; _bolt_went = false
			_bolt_th_up = _bolt_angle(g)                                # the cam snapped it fully up HERE: lowering is measured from this hand angle
			return BOLT_LIFT_S
		return lift * BOLT_LIFT_S
	var v := clampf(_bolt_v0 + (g.z - _bolt_z0) / thr * (1.0 - BOLT_LIFT_S), BOLT_LIFT_S, 1.0)
	if v > BOLT_LIFT_S + 0.05: _bolt_went = true
	# home again (it went back, or the hand turns it down without throwing it): lower it by turning, continuous from fully up
	var turned_down := wrapf(_bolt_angle(g) - _bolt_th_up, -PI, PI) < -deg_to_rad(5.0)
	if (v <= BOLT_LIFT_S + 1e-4 and (_bolt_went or turned_down)) or (v <= BOLT_LIFT_S + BOLT_CAM_V and turned_down):
		_bolt_turning = true; _bolt_th0 = _bolt_th_up; _bolt_v0 = BOLT_LIFT_S; _bolt_v0_turn = BOLT_LIFT_S
		return BOLT_LIFT_S                                          # (gfmisc) the handle turning down cams the last few mm home
	return v

## (bot) a hand takes the slide: src() → that hand's world position every tick; null = it lets go
func slide_hand(src) -> void:
	if src is Callable and (src as Callable).is_valid():
		_slide_src = src; _slide_base = global_transform.affine_inverse() * (src as Callable).call(); _slide_start = mech.slide
		if _bolt_turn(): _bolt_stage(_slide_base)
	else:
		_slide_src = Callable(); _slide_let_go()

## ═══ THE HAND RIDES THE HANDLE (hands8c-1121, DK-D8-18; Zeke 11-21 VR: "the hand stays frozen where it first grabbed while the slide /
## charging handle moves" — service pistol, SMG, AR, bolt sniper) ═══ BONELAB (research/bonelab_bullets_guns_2026-11-15.md §3.1/§3.4):
## the slide/handle grips are trigger spheres ON the moving slide's own rigidbody (SlideVirtualController drives that body along its
## track), and the hand is JOINTED to the grip — so the hand you see goes wherever the handle goes. Ours: the hand on my slide holds a
## grab point fixed in MY frame (its drive is zeroed: it doesn't steer the gun) and rig_xr draws the hand there (prop.hand_pose_for) —
## so the handle slid away under a frozen hand. Now the drawn hand (and its fingers, which live in the hand's frame) is carried by the
## moving part: grab point × the part's motion from home (part_gun_xf(s) · part_gun_xf(0)⁻¹) — a straight slide/handle/bolt pull, the
## turn bolt's lift, the lever's swing; no part ⇒ a straight pull along the bore. Revolvers / break actions: unchanged (the hand opens the
## cylinder, it doesn't ride a track). A/B: IRIS_HAND_RIDES=0. Guard: harness unit/hands8c_unit.gd S1–S3.
static var hand_rides_on := OS.get_environment("IRIS_HAND_RIDES") != "0"
## the moving part's transform in its PARENT's frame at slide value s (what _process poses it to)
func part_local_xf(s: float) -> Transform3D:
	if _slide_node == null: return Transform3D()
	if L.has("bolt_axis"):                                 # (rifle6b) a TURN BOLT: the first 20 % of the stroke lifts the handle 60° about the
		var lift := clampf(s / 0.2, 0.0, 1.0)              #   bore line, the rest slides it back (the 1-D value stays the hand's pull)
		var tr := clampf((s - 0.2) / 0.8, 0.0, 1.0) * float(mech.gun.get("slide_m", 0.09))
		var ax: Vector3 = L.bolt_axis
		var R := Basis(Vector3.BACK, deg_to_rad(60.0) * lift)   # handle on the right (+X) turns UP: about +Z (back) by + angle
		return Transform3D(R, _slide_home + Vector3(0, 0, tr) + ax - R * ax)
	if L.has("lever_pivot"): return lever_transform(_cyl_rest, L.lever_pivot, float(L.get("lever_deg", 50.0)), s)   # (gn7a) the Henry's lever swings down
	return Transform3D(_cyl_rest.basis, _slide_home + Vector3(0, 0, s * float(mech.gun.get("slide_m", 0.03))))
## the same part in MY frame (no part: a straight pull back along the bore by s × slide_m)
func part_gun_xf(s: float) -> Transform3D:
	if _slide_node == null or not _slide_node.is_inside_tree() or not is_inside_tree():
		return Transform3D(Basis(), Vector3(0, 0, s * float(mech.gun.get("slide_m", 0.03))))
	return global_transform.affine_inverse() * (_slide_node.get_parent() as Node3D).global_transform * part_local_xf(s)
## does a hand on my slide grip ride the moving part? (not a cylinder / break action)
func hand_rides() -> bool: return hand_rides_on and not mech.is_revolver()
## ═══ GRIP POINTS RIDE THEIR PART (gfgrab-1123, DK-GF-5 — Zeke VR 11-23 22:15: "when the charging handle is LOCKED TO THE REAR its grab ball
## stays at the FORWARD spot"; 22:43 "what you physically SEE is what should physically BE") ═══ BONELAB (spec §6.1 + hands study §0.8): the
## slide/handle grips are trigger volumes ON the moving part's own body, so they go wherever it goes. Ours were points fixed in the gun's
## frame at the part's HOME (hands8c only carried the DRAWN hand once held): a hand reaching for a locked-back handle met an empty spot 5–9 cm
## ahead of it. Now every grip on the moving part (the "slide" grips) carries "at_now" = the part's motion from home × its authored point,
## updated with the pose the player SEES (s, incl. the self-cycle) — prop._grip_point_l / _get_grab_point / the marker read it. A grab taken
## off home is re-based to home (hand_pose_for multiplies the part's motion back in). Guard: harness unit/gfgrab_unit.gd P1–P3.
var _follow_s := -1.0
func grips_follow(s: float) -> void:
	if not hand_rides_on or mech.is_revolver() or absf(s - _follow_s) < 1e-4: return
	_follow_s = s
	var m := part_gun_xf(s) * part_gun_xf(0.0).affine_inverse()
	for r in _part_leaves:
		if is_instance_valid(r[0]): (r[0] as CollisionShape3D).transform = m * (r[1] as Transform3D)
	for g in grips:
		if not g.get("slide", false): continue
		if s <= 1e-4: g.erase("at_now")
		else: g["at_now"] = m * (g.at as Vector3)

## ═══ THE MOVING PART'S COLLIDERS ARE ITS OWN AND RIDE IT (gfgrab-1123, DK-GF-5 — Zeke VR 11-23 22:44: the AK charging handle's collider
## is "BIGGER than it actually is" and BLOCKS the hand from the grab ball) ═══ colfit fitted every gun's hand colliders ONCE, to the mesh as it
## stands at home, the moving part included — so (1) leaves built round the handle + the receiver behind it stood up to ~1 cm proud of the
## thin handle (gfgrab_unit P3 MEASURED: AK 14/14 rays, max 9.4 mm), and (2) they stayed at HOME when the handle went back (an invisible
## bump where the handle was, nothing where it is). BONELAB (spec §6.1): the handle is its own body with its own colliders on the slide
## track. Ours, on the HAND SKIN (what hands meet): a skin leaf that holds the part's drawn vertices but (almost) none of the REST of the
## gun's surface is the part's ⇒ off; the part gets its own leaves (colfit's split_fit on its own drawn vertices + hull fill, +LEAF_PAD_M),
## carried by the part's motion (grips_follow). The rigid body's coarse boxes are untouched (the solver's world). Guard: gfgrab_unit P3/P4.
static var _part_fit_cache := {}         ## gun_id → [AABB in MY frame at home] (the part's leaves)
var _part_leaves: Array = []             ## [[CollisionShape3D on the skin, its home transform]]
var part_leaves_off := 0                 ## (tests) skin leaves handed over to the part
var part_leaves_shrunk := 0              ## (tests) skin leaves shrunk off the part onto the rest of the gun
const PART_OTHER_MAX := 2                ## a skin leaf holding ≤ this many of the REST of the gun's surface samples is the part's
const PART_GAIN := 0.002                 ## round the handle a leaf splits while it pulls a face ≥ 2 mm in (colfit's SPLIT_GAIN 6 mm elsewhere)
static var part_skin_on := OS.get_environment("IRIS_PART_SKIN") != "0"   ## A/B
func _part_skin() -> void:
	if not part_skin_on: return
	if hand_skin == null or not is_instance_valid(hand_skin) or _slide_node == null or not hand_rides_on: return
	if mech.is_revolver() or mech.is_break(): return
	var pv := _part_points()
	if pv.size() < 8: return
	# every skin leaf holding the part's drawn vertices: shrink it to the REST of the gun's drawn vertices inside it (+LEAF_PAD_M, never
	# grown); none ⇒ it was the part's alone ⇒ off. (gfgrab_unit P3, AK: 37 of 47 proud rays hit two receiver leaves that ALSO enclosed
	# the handle, 8–15 mm proud of it.)
	# (perf) the plan is per gun TYPE (the skin is built the same way for every copy): computed once, then applied by the skin child's
	# build index — an armory of copies costs one plan (surface sampling + splits), not one per gun
	var kids: Array = hand_skin.get_children().filter(func(c): return c is CollisionShape3D)
	if not _part_plan_cache.has(gun_id): _part_from_bake(kids, pv)        # (fix9a4) the baked plan + fit: no fitting at spawn
	if not _part_plan_cache.has(gun_id): _part_plan_cache[gun_id] = _plan_part_skin(kids, pv); part_live_fits += 1
	var plan: Dictionary = _part_plan_cache[gun_id]
	for idx in plan:
		if int(idx) >= kids.size(): continue
		var c: CollisionShape3D = kids[int(idx)]
		var rows_: Array = plan[idx]
		if rows_.is_empty(): c.disabled = true; part_leaves_off += 1; continue
		for k in rows_.size():
			var bx := BoxShape3D.new(); bx.size = rows_[k][0]; bx.margin = float(rows_[k][2])
			var tgt: CollisionShape3D = c
			if k > 0:
				tgt = CollisionShape3D.new(); tgt.name = "%s_g%d" % [c.name, k]; hand_skin.add_child(tgt)
			tgt.shape = bx; tgt.transform = rows_[k][1]
		part_leaves_shrunk += 1
	# the part's leaves fit only what of it is EXPOSED — outside the rest of the gun's hand colliders (a bolt carrier runs mostly INSIDE
	# the receiver: one fit over all of it gave leaves up to 2 cm proud of the knob, gfgrab_unit P3)
	if not _part_fit_cache.has(gun_id):
		var dist := _box_dists_local(hand_skin, true)
		var ex := PackedVector3Array()
		var dense := pv.duplicate()                                  # + area samples of the part (vertices alone are sparse on a big flat slide:
		var prel := _part_home_rel()                                 #   colfit's gap-snap then stretched leaves up to 7 mm proud — the Deagle)
		if _slide_node is MeshInstance3D and (_slide_node as MeshInstance3D).mesh != null:
			for q in tri_samples((_slide_node as MeshInstance3D).mesh.get_faces(), 1500): dense.append(prel * q)
		for q in dense: if dist.call(q) > 0.001: ex.append(q)
		var lv: Array = []
		if ex.size() >= 4: split_fit(ex, NO_SLAB, 0, lv, PART_GAIN)
		var fit: Array = []
		var near := AABB(L.slide as Vector3, Vector3.ZERO).grow(SLAB_NEAR_M)
		for bb in lv: fit.append_array(part_leaf_best(bb as AABB, ex, near, lv))
		_part_fit_cache[gun_id] = fit
	var leaves: Array = _part_fit_cache[gun_id]
	var rows: Array = []
	for lf in leaves:
		var d: Dictionary = lf
		if d.has("obb"):                                   # (gfpolish-1124) a SLANTED part (bolt stem): a box on its own axes
			var ob := BoxShape3D.new(); ob.size = d.obb[2]; ob.margin = 0.001
			rows.append([ob, Transform3D(d.obb[1] as Basis, d.obb[0] as Vector3)])
			continue
		if d.has("cap"):                                   # (gfpolish-1124) a ROUND knob/handle: a capsule hugs it (a box stands r(√2−1) proud)
			var cp := CapsuleShape3D.new(); cp.radius = float(d.cap[2]); cp.height = float(d.cap[3]); cp.margin = 0.001
			rows.append([cp, Transform3D(d.cap[1] as Basis, d.cap[0] as Vector3)])
			continue
		var b: AABB = (d.box as AABB).grow(LEAF_PAD_M)
		var bx := BoxShape3D.new(); bx.size = b.size; bx.margin = 0.002
		rows.append([bx, Transform3D(Basis(), b.get_center())])
	hand_skin.set_tag("part", rows)
	_part_leaves.clear()
	var made: Array = hand_skin.get("_tags").get("part", [])
	for k in made.size(): _part_leaves.append([made[k], rows[k][1]])
	_follow_s = -1.0
	grips_follow(mech.slide)
## (gfpolish-1124, DK-GF-5 owed "capsule colliders for round knobs/handles" — gfgrab P3: a BOX round a Ø1 cm knob stands r(√2−1) ≈ 2 mm
## proud at its edges + the pad: AK 4.4, sniper 5.5 mm) one leaf of the part as {"box": AABB} or, when a capsule along the points' PRINCIPAL
## axis (a slanted bolt stem, a knob) is smaller than the box, {"cap": [centre, basis (Y = that axis), radius, height]} — the radius = the
## farthest point off the axis + LEAF_PAD_M, the height = their extent along it + 2 pads (≥ 2 r). Computed once per gun type (cached).
## (gfpolish-1124) a leaf where the hand closes (within SLAB_NEAR_M of the grab point) longer than SLAB_M is cut into SLAB_M slabs along its
## long axis, each the AABB of ITS points: an L / a knob on a stem / a tapered end no longer shares one box (AK: a 17.5 mm tall box round a
## 5.2 mm knob end stood 4.4 mm proud). Elsewhere the leaf stays whole (collider count: lag8d).
const SLAB_M := 0.005
const SLAB_NEAR_M := 0.02                ## slabs only for leaves within this of the grab point (the knob the hand closes on; collider count)
const SLAB_GAIN := 0.6                   ## the slabs' padded volume must be ≤ this × the whole leaf's (a plain bar/slide stays ONE box)
const SLAB_MAX := 8                      ## at most this many slabs per leaf (SLAB_M grows for a long one)
static func part_slabs(bb: AABB, pts: PackedVector3Array, la: int) -> Array:
	var n: int = mini(int(ceil(bb.size[la] / SLAB_M)), SLAB_MAX)
	if n < 2: return []
	var step: float = bb.size[la] / float(n)
	var inb := bb.grow(0.0005)
	var out: Array = []
	for k in n:
		var a0: float = bb.position[la] + step * k - 0.0005; var a1: float = bb.position[la] + step * (k + 1) + 0.0005
		var sb := AABB(); var any := false
		for q in pts:
			if not inb.has_point(q) or q[la] < a0 or q[la] > a1: continue
			if not any: sb = AABB(q, Vector3.ZERO); any = true
			else: sb = sb.expand(q)
		if any: out.append(sb)
	return out
## the volume of one fit ({"box"} / {"obb"} / {"cap"}) WITHOUT its pad — how much it encloses beyond the points (the pads overlap between
## slabs: counting them would make any split look worse than one box)
static func fit_volume(d: Dictionary) -> float:
	if d.has("obb"):
		var o: Vector3 = (d.obb[2] as Vector3) - Vector3.ONE * (2.0 * LEAF_PAD_M); return maxf(o.x, 0.0) * maxf(o.y, 0.0) * maxf(o.z, 0.0)
	if d.has("cap"):
		var r: float = float(d.cap[2]) - LEAF_PAD_M; var h: float = float(d.cap[3]) - 2.0 * LEAF_PAD_M
		return PI * r * r * maxf(h - 2.0 * r, 0.0) + 4.0 / 3.0 * PI * r * r * r
	var pb: Vector3 = (d.box as AABB).size
	return pb.x * pb.y * pb.z
## the TIGHTEST cover of one leaf: the whole leaf (box or capsule) or — where the hand goes — slabs along x, y or z (each a box or a
## capsule), the smallest padded volume; slabs only when they save ≥ (1 − SLAB_GAIN) of it (fewer colliders win a tie)
static func part_leaf_best(bb: AABB, pts: PackedVector3Array, near: AABB, all_leaves: Array = []) -> Array:
	var whole: Dictionary = part_leaf_fit(bb, pts, all_leaves)
	var best: Array = [whole]; var bv: float = fit_volume(whole) * SLAB_GAIN
	if not bb.intersects(near): return best
	for la in 3:
		if bb.size[la] <= SLAB_M * 1.5: continue
		var cand: Array = []; var v := 0.0
		for sb in part_slabs(bb, pts, la):
			var f: Dictionary = part_leaf_fit(sb as AABB, pts); cand.append(f); v += fit_volume(f)
		if not cand.is_empty() and v < bv: bv = v; best = cand
	var inb := bb.grow(0.0005); var sel := PackedVector3Array()
	for q in pts: if inb.has_point(q): sel.append(q)
	var pc: Array = []; var pv := 0.0
	for it in pca_slabs(sel, bb):
		var f2: Dictionary = fit_sel(it[0], it[1]); pc.append(f2); pv += fit_volume(f2)
	if not pc.is_empty() and pv < bv: best = pc
	return best

const CAP_GAIN := 0.85                   ## the capsule's volume must be ≤ this × the (padded) box's to be chosen
static func part_leaf_fit(bb: AABB, pts: PackedVector3Array, all_leaves: Array = []) -> Dictionary:
	var inb := bb.grow(0.0005)
	var sel := PackedVector3Array()
	for q in pts: if inb.has_point(q): sel.append(q)
	return fit_sel(sel, bb, all_leaves)
## the points' principal axis (power iteration on their covariance) + their mean
static func pca_axis(sel: PackedVector3Array, bb: AABB) -> Array:
	var m := Vector3.ZERO
	for q in sel: m += q
	m /= float(maxi(sel.size(), 1))
	var cxx := 0.0; var cxy := 0.0; var cxz := 0.0; var cyy := 0.0; var cyz := 0.0; var czz := 0.0
	for q in sel:
		var d: Vector3 = q - m
		cxx += d.x * d.x; cxy += d.x * d.y; cxz += d.x * d.z; cyy += d.y * d.y; cyz += d.y * d.z; czz += d.z * d.z
	var C := Basis(Vector3(cxx, cxy, cxz), Vector3(cxy, cyy, cyz), Vector3(cxz, cyz, czz))
	var ax := Vector3(1, 0, 0)
	for a in [1, 2]: if bb.size[a] > bb.size[0] and bb.size[a] >= bb.size[(a % 2) + 1]: ax = Vector3.ZERO; ax[a] = 1.0
	for it in 16:
		var nx: Vector3 = C * ax
		if nx.length() < 1e-12: break
		ax = nx.normalized()
	return [m, ax]
## slabs of the points ALONG their principal axis (a slanted stem cut into short pieces: a neighbour's points poking in land in one piece)
static func pca_slabs(sel: PackedVector3Array, bb: AABB) -> Array:
	if sel.size() < 12: return []
	var pa: Array = pca_axis(sel, bb); var m: Vector3 = pa[0]; var ax: Vector3 = pa[1]
	var lo := INF; var hi := -INF
	for q in sel: var t: float = (q - m).dot(ax); lo = minf(lo, t); hi = maxf(hi, t)
	var n: int = mini(int(ceil((hi - lo) / SLAB_M)), SLAB_MAX)
	if n < 2: return []
	var step: float = (hi - lo) / float(n)
	var out: Array = []
	for k in n:
		var a0: float = lo + step * k - 0.0005; var a1: float = lo + step * (k + 1) + 0.0005
		var ss := PackedVector3Array(); var sb := AABB(); var any := false
		for q in sel:
			var t2: float = (q - m).dot(ax)
			if t2 < a0 or t2 > a1: continue
			ss.append(q)
			if not any: sb = AABB(q, Vector3.ZERO); any = true
			else: sb = sb.expand(q)
		if any: out.append([ss, sb])
	return out
static func fit_sel(sel: PackedVector3Array, bb: AABB, all_leaves: Array = []) -> Dictionary:
	if sel.size() < 6: return {"box": bb}
	var m := Vector3.ZERO
	for q in sel: m += q
	m /= float(sel.size())
	var cxx := 0.0; var cxy := 0.0; var cxz := 0.0; var cyy := 0.0; var cyz := 0.0; var czz := 0.0
	for q in sel:
		var d: Vector3 = q - m
		cxx += d.x * d.x; cxy += d.x * d.y; cxz += d.x * d.z; cyy += d.y * d.y; cyz += d.y * d.z; czz += d.z * d.z
	var C := Basis(Vector3(cxx, cxy, cxz), Vector3(cxy, cyy, cyz), Vector3(cxz, cyz, czz))   # symmetric
	var ax := Vector3(1, 0, 0)
	for a in [1, 2]: if bb.size[a] > bb.size[0] and bb.size[a] >= bb.size[(a % 2) + 1]: ax = Vector3.ZERO; ax[a] = 1.0
	for it in 16:                                      # power iteration: the principal axis (a slanted bolt stem, a knob's length)
		var nx: Vector3 = C * ax
		if nx.length() < 1e-12: break
		ax = nx.normalized()
	var lo := INF; var hi := -INF; var r := 0.0
	var rs := PackedFloat32Array()
	for q in sel:
		var d: Vector3 = q - m; var t: float = d.dot(ax)
		lo = minf(lo, t); hi = maxf(hi, t); r = maxf(r, (d - ax * t).length()); rs.append((d - ax * t).length())
	# a neighbour's points poking into this box (the sniper's ball top into its stem's box) would size the capsule to the BALL: take the
	# 90th-percentile radius when every point outside it lies inside ANOTHER leaf (covered there), else the full one
	if not all_leaves.is_empty():
		rs.sort(); var r90: float = rs[int(rs.size() * 0.9)]
		var covered := true
		for q in sel:
			var d2: Vector3 = q - m; var t2: float = d2.dot(ax)
			if (d2 - ax * t2).length() <= r90 + 1e-5: continue
			var inside := false
			for ol in all_leaves:
				if (ol as AABB) != bb and (ol as AABB).grow(LEAF_PAD_M).has_point(q): inside = true; break
			if not inside: covered = false; break
		if covered: r = r90
	var rp: float = r + LEAF_PAD_M
	var h: float = maxf(hi - lo + 2.0 * LEAF_PAD_M, 2.0 * rp + 0.0005)
	var v_cap: float = PI * rp * rp * (h - 2.0 * rp) + 4.0 / 3.0 * PI * rp * rp * rp
	var pb: Vector3 = bb.size + Vector3.ONE * (2.0 * LEAF_PAD_M)
	var v_box: float = pb.x * pb.y * pb.z
	# an ORIENTED box on the same principal axis (a slanted stem with a neighbour's points in its box: the sniper's bolt handle) — the
	# section's own principal direction for its 2nd axis
	var u: Vector3 = (Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).cross(ax).normalized()
	var su := 0.0; var sw := 0.0; var suw := 0.0
	var w0: Vector3 = ax.cross(u).normalized()
	for q in sel:
		var d: Vector3 = q - m; var a: float = d.dot(u); var b: float = d.dot(w0)
		su += a * a; sw += b * b; suw += a * b
	var th: float = 0.5 * atan2(2.0 * suw, su - sw)
	u = (u * cos(th) + w0 * sin(th)).normalized(); var w: Vector3 = ax.cross(u).normalized()
	var mn := Vector3(INF, INF, INF); var mx := -mn
	for q in sel:
		var d: Vector3 = q - m; var l := Vector3(d.dot(u), d.dot(ax), d.dot(w))
		mn = mn.min(l); mx = mx.max(l)
	var ob: Vector3 = (mx - mn) + Vector3.ONE * (2.0 * LEAF_PAD_M)
	var v_obb: float = ob.x * ob.y * ob.z
	var obb_c: Vector3 = m + u * (mn.x + mx.x) * 0.5 + ax * (mn.y + mx.y) * 0.5 + w * (mn.z + mx.z) * 0.5
	if v_cap <= CAP_GAIN * v_box and v_cap <= v_obb:
		var y: Vector3 = ax; var x: Vector3 = (Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).cross(y).normalized(); var z: Vector3 = x.cross(y).normalized()
		return {"cap": [m + ax * (lo + hi) * 0.5, Basis(x, y, z), rp, h]}
	if v_obb <= CAP_GAIN * v_box:
		return {"obb": [obb_c, Basis(u, ax, w), ob]}
	return {"box": bb}

## ═══ (fix9a4-1124, Deploy 9A) THE PART SKIN IS BAKED, like colfit's rows ═══ _plan_part_skin + the part's leaf fit are ~0.2–0.8 s of
## GDScript per gun TYPE (surface sampling, splits, PCA) — the armory builds every type once at boot, so the per-type cache saved nothing
## there: 9A's armory build went 3.6 → 6.4 s (bot "connecting" +4 s: mp/revoke, followpath, micvad). The plan + fit are pure functions
## of the gun's model + layout, so tools/partskin_bake.gd writes them to data/firearms/part_skin.json under a stamp of their inputs (the
## skin's box list, the part's points, the colfit stamp); a stale/missing stamp falls back to the live fit (correct, slower) + a warning.
## GUARD: harness unit/partskin_bake_unit.gd (B1 every armory gun served from the bake — 0 live fits; B2 baked == a fresh fit).
## A/B: IRIS_GUN_BAKED=0 → always fit live.
const PART_BAKED_PATH := "res://data/firearms/part_skin.json"
static var _part_baked: Variant = null if OS.get_environment("IRIS_GUN_BAKED") != "0" else {}
static var part_live_fits := 0           ## (tests) gun types whose part skin was fitted live at spawn (0 = all baked)
static var part_baked_hits := 0          ## (tests) gun types served from the baked table
static var part_last_stamp := {}         ## gun_id → the stamp of its part-skin inputs (tools/partskin_bake.gd writes it)
static func part_baked() -> Dictionary:
	if _part_baked == null:
		_part_baked = {}
		if FileAccess.file_exists(PART_BAKED_PATH):
			var j = JSON.parse_string(FileAccess.get_file_as_string(PART_BAKED_PATH))
			if j is Dictionary: _part_baked = j
	return _part_baked
## the inputs of the part-skin plan + fit, hashed: the skin's colliders (name class, shape, frame, on/off), the part's points, the part's home,
## the colfit stamp (box list + drawn vertex counts) and the fit constants
func part_stamp(kids: Array, pv: PackedVector3Array) -> String:
	var parts: Array = [str(last_stamp.get(gun_id, "")), pv.size(), var_to_str(pv).md5_text(), var_to_str(_part_home_rel()), L.slide,
		PART_NEAR_M, PART_GAIN, LEAF_PAD_M, SLAB_M, SLAB_NEAR_M, SLAB_GAIN, SLAB_MAX, CAP_GAIN]
	for c in kids:
		var cs := c as CollisionShape3D
		var nm := str(cs.name)                         # (auto names differ per instance: only what the plan reads of them)
		parts.append(["muzzle" if nm == "MuzzleTip" else ("part" if nm.begins_with("part_") else "-"), cs.disabled, var_to_str(cs.transform), (cs.shape as BoxShape3D).size if cs.shape is BoxShape3D else cs.shape.get_class()])
	return var_to_str(parts).md5_text()
func _part_from_bake(kids: Array, pv: PackedVector3Array) -> void:
	var stamp := part_stamp(kids, pv); part_last_stamp[gun_id] = stamp
	var bk: Dictionary = part_baked().get(gun_id, {})
	if bk.is_empty(): return
	if str(bk.get("stamp", "")) != stamp:
		push_warning("[partskin] %s: baked part skin is STALE — fitting live; rerun tools/partskin_bake.gd" % gun_id); return
	var plan = str_to_var(str(bk.get("plan", "")))
	var fit = str_to_var(str(bk.get("fit", "")))
	if not (plan is Dictionary) or not (fit is Array): return
	_part_plan_cache[gun_id] = plan; _part_fit_cache[gun_id] = fit; part_baked_hits += 1

static var _part_plan_cache := {}         ## gun_id → {skin child index: [[size, transform, margin], …] ([] = off)}
## the per-type plan: every skin box that ENCLOSES some of the handle near its grab point (PART_NEAR_M) is re-fit to the REST of the gun's drawn surface inside it (vertices + area
## samples; colfit's split at PART_GAIN, +LEAF_PAD_M, never grown); none ⇒ it was the part's alone ⇒ off. (gfgrab_unit P3, AK: 37 of 47 proud
## rays hit two receiver boxes that ALSO enclosed the handle, 8–15 mm proud of it.)
const PART_NEAR_M := 0.035               ## the handle's vertices within this of its grab point = where a hand goes (a carrier running on over
										 ## the AK's mag well is not: re-fitting the well's cover box opened a 3.6 cm gap there, gripsB E2)
func _plan_part_skin(kids: Array, pv_all: PackedVector3Array) -> Dictionary:
	var plan := {}
	var pv := PackedVector3Array()
	for q in pv_all: if q.distance_to(L.slide as Vector3) <= PART_NEAR_M: pv.append(q)
	if pv.size() < 4: return plan
	var pa := pts_aabb(pv_all).grow(LEAF_PAD_M)
	var pbb := pts_aabb(pv).grow(0.01)
	var cand: Array = []; var region := AABB()
	for idx in kids.size():
		var c: CollisionShape3D = kids[idx]
		if c.disabled or not (c.shape is BoxShape3D) or str(c.name) == "MuzzleTip" or str(c.name).begins_with("part_"): continue
		var cb: AABB = c.transform * AABB(-(c.shape as BoxShape3D).size * 0.5, (c.shape as BoxShape3D).size)
		if not cb.intersects(pbb): continue
		var inv0: Transform3D = c.transform.affine_inverse(); var h0: Vector3 = (c.shape as BoxShape3D).size * 0.5; var has_part := false
		for q in pv:
			var l0: Vector3 = inv0 * q
			if absf(l0.x) <= h0.x and absf(l0.y) <= h0.y and absf(l0.z) <= h0.z: has_part = true; break
		if not has_part: continue                                       # only a box that ENCLOSES some of the handle (gripsB E2: re-fitting every
		cand.append(idx)                                                # box near it opened a 2 cm gap at the sniper's mag well); region = cb if region.size == Vector3.ZERO else region.merge(cb)
	if cand.is_empty(): return plan
	var rg := region.grow(0.001)
	var others := _other_points(rg)
	var was_v: bool = _slide_node.visible
	_slide_node.visible = false
	for q in surface_samples(self, 4000): if rg.has_point(q): others.append(q)   # + area samples: a flat face has 4 vertices
	_slide_node.visible = was_v
	for idx in cand:
		var c: CollisionShape3D = kids[idx]
		var inv: Transform3D = c.transform.affine_inverse()
		var h: Vector3 = (c.shape as BoxShape3D).size * 0.5
		var inl := PackedVector3Array()
		for q in others:
			var l: Vector3 = inv * q
			if absf(l.x) <= h.x and absf(l.y) <= h.y and absf(l.z) <= h.z: inl.append(l)
		if inl.is_empty():                                             # none of the rest of the gun's surface inside: keep only the slab of the
			plan[idx] = _outside_slab(c, pa)                            # box OUTSIDE the handle's own extent (a fill reaching on into the AK's
			continue                                                    # mag well stays; a box wholly round the handle goes)
		var lv: Array = []
		if inl.size() >= 8:
			split_fit(inl, NO_SLAB, 0, lv, PART_GAIN)                  # an L/U round the handle's slot ⇒ tight leaves (colfit's own split)
		else: lv = [pts_aabb(inl)]
		var rows: Array = []
		for bb in lv:
			var nb: AABB = (bb as AABB).grow(LEAF_PAD_M).intersection(AABB(-h, h * 2.0))
			if nb.size.x <= 0.0 or nb.size.y <= 0.0 or nb.size.z <= 0.0: continue
			rows.append([nb.size, c.transform * Transform3D(Basis(), nb.get_center()), (c.shape as BoxShape3D).margin])
		if rows.size() == 1 and (rows[0][0] as Vector3).is_equal_approx(h * 2.0): continue   # unchanged
		plan[idx] = rows
	return plan
## the biggest slab of box c (axis-aligned in MY frame) lying outside AABB pa, as plan rows ([] if none worth a collider / not axis-aligned)
func _outside_slab(c: CollisionShape3D, pa: AABB) -> Array:
	if not c.transform.basis.is_equal_approx(Basis()): return []
	var cb: AABB = c.transform * AABB(-(c.shape as BoxShape3D).size * 0.5, (c.shape as BoxShape3D).size)
	var best := AABB(); var bv := 0.0
	for ax in 3:
		for lo in [true, false]:
			var sl := cb
			if lo:
				if cb.position[ax] >= pa.position[ax]: continue
				sl.size[ax] = minf(pa.position[ax], cb.end[ax]) - cb.position[ax]
			else:
				if cb.end[ax] <= pa.end[ax]: continue
				var st: float = maxf(pa.end[ax], cb.position[ax]); sl.size[ax] = cb.end[ax] - st; sl.position[ax] = st
			if sl.get_volume() > bv: bv = sl.get_volume(); best = sl
	if bv < 1e-7 or minf(best.size.x, minf(best.size.y, best.size.z)) < 0.002: return []
	return [[best.size, Transform3D(Basis(), best.get_center()), (c.shape as BoxShape3D).margin]]

## every OTHER drawn vertex (not the moving part's) in MY frame that lies inside `region`
func _other_points(region: AABB) -> PackedVector3Array:
	var out := PackedVector3Array()
	var stack: Array = [[self as Node3D, Transform3D()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var node: Node3D = it[0]; var xf: Transform3D = it[1]
		for c in node.get_children():
			if not (c is Node3D) or c == _slide_node or not (c as Node3D).visible: continue
			var cx: Transform3D = xf * (c as Node3D).transform
			if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and not str(c.name).begins_with("Round") and not str(c.name).begins_with("GripMark"):
				var m: Mesh = (c as MeshInstance3D).mesh
				for si in m.get_surface_count():
					var v: PackedVector3Array = m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
					for p in v:
						var w: Vector3 = cx * p
						if region.has_point(w): out.append(w)
			stack.append([c, cx])
	return out

## (gfgrab) ~n area-weighted, deterministic points on triangle list `f` (low-discrepancy barycentrics per triangle)
static func tri_samples(f: PackedVector3Array, n: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var total := 0.0
	for k in range(0, f.size() - 2, 3): total += (f[k + 1] - f[k]).cross(f[k + 2] - f[k]).length() * 0.5
	if total <= 0.0: return out
	var carry := 0.0; var idx := 0
	for k in range(0, f.size() - 2, 3):
		var a: float = (f[k + 1] - f[k]).cross(f[k + 2] - f[k]).length() * 0.5
		carry += float(n) * a / total
		while carry >= 1.0:
			carry -= 1.0; idx += 1
			var u := fmod(float(idx) * 0.7548776662, 1.0); var v := fmod(float(idx) * 0.5698402910, 1.0)
			if u + v > 1.0: u = 1.0 - u; v = 1.0 - v
			out.append(f[k] + (f[k + 1] - f[k]) * u + (f[k + 2] - f[k]) * v)
	return out
## the part node's home transform in MY frame
func _part_home_rel() -> Transform3D:
	var rel := Transform3D(); var q: Node = _slide_node
	while q != null and q != self:
		if q is Node3D: rel = ((q as Node3D).transform if q != _slide_node else part_local_xf(0.0)) * rel
		q = q.get_parent()
	return rel
## the moving part's drawn vertices in MY frame, at home (local transform chains, like surface_samples)
func _part_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	var stack: Array = [[_slide_node, _part_home_rel()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var node: Node3D = it[0]; var xf: Transform3D = it[1]
		if not node.visible: continue
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and not str(node.name).begins_with("Round") and not str(node.name).begins_with("GripMark"):
			var m: Mesh = (node as MeshInstance3D).mesh
			for si in m.get_surface_count():
				var v: PackedVector3Array = m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
				for p in v: out.append(xf * p)
		for c in node.get_children():
			if c is Node3D: stack.append([c, xf * (c as Node3D).transform])
	return out

func _get_grab_point(grabber: Node3D, current: XRToolsGrabPoint) -> XRToolsGrabPoint:
	var pt := super._get_grab_point(grabber, current)
	if pt != null and hand_rides() and _held_grip.has(grabber) and (_held_grip[grabber] as Dictionary).has("at_now"):
		pt.transform = (part_gun_xf(0.0) * part_gun_xf(_follow_s).affine_inverse()) * pt.transform   # back to home: hand_pose_for rides it out again
	return pt

func hand_pose_for(by: Node3D) -> Transform3D:
	var base: Transform3D = super.hand_pose_for(by)
	if by == null or by != _slide_by or not hand_rides() or _grab_driver == null: return base
	var g = _grab_driver.get_grab(by)
	if not g: return base
	return global_transform * (part_gun_xf(mech.slide) * part_gun_xf(0.0).affine_inverse()) * g.transform

func _slide_let_go() -> void:
	_slide_by = null
	if mech.is_manual(): return                        # a pump (or a bolt) STAYS where the hand left it (no spring): out of battery ⇒ no shot
	if not mech.locked:
		var was_back: bool = mech.slide >= FirearmMech.SLIDE_BACK - 1e-3 or mech._was_back
		mech.set_slide(0.0)                            # it springs home (and feeds if it went all the way back)
		if was_back and Net.online(): Net.firearms.act(self, "rack")
		_after_events()

func _slide_step() -> void:
	var hp = null
	if _slide_by != null and is_instance_valid(_slide_by):
		hp = _slide_by.global_position
		if _slide_settle > 0:                                         # (gfmisc) the grab snap: nothing moves, the anchor follows the hand
			_slide_settle -= 1; _anchor_slide(_slide_by); return
		if _bolt_turn() and _slide_hand_pt != Vector3.ZERO: hp = _slide_by.global_transform * _slide_hand_pt   # the hand's point on the knob
		if pump_point_on and mech.is_pump() and _slide_hand_pt != Vector3.ZERO:
			var hx: Transform3D = _slide_by.global_transform
			hp = hx * _slide_hand_pt                                   # (gfmisc) the handle point, not the wrist
			var g_now: Vector3 = global_transform.affine_inverse() * (hp as Vector3)
			var dt := maxf(get_physics_process_delta_time(), 1e-4)
			var turn := (_slide_last_b.inverse() * hx.basis.orthonormalized()).get_rotation_quaternion().get_angle() / dt
			var ax := absf(g_now.z - _slide_last_g.z) / dt
			if turn > PUMP_TURN_RAD_S and ax < PUMP_TURN_AX_M_S:
				_slide_base.z += g_now.z - _slide_last_g.z                 # a turn, not a stroke: the base rides along (no pump)
			_slide_last_b = hx.basis.orthonormalized(); _slide_last_g = g_now
	elif _slide_src.is_valid(): hp = _slide_src.call()
	if hp == null: return
	var dz: float = ((global_transform.affine_inverse() * (hp as Vector3)) - _slide_base).z     # back along the bore = +Z
	if mech.is_revolver(): dz = -((global_transform.affine_inverse() * (hp as Vector3)) - _slide_base).x   # (x7a) the cylinder swings out LEFT: a hand pulling it left (−X) opens, pushing right closes
	if mech.is_break(): dz = -((global_transform.affine_inverse() * (hp as Vector3)) - _slide_base).y      # (gn7a) a hand on the barrels pushes them DOWN to break it open
	if L.has("slide_dir"): dz = ((global_transform.affine_inverse() * (hp as Vector3)) - _slide_base).dot((L.slide_dir as Vector3).normalized())   # (gn7a) the lever: the hand's travel along the lever's throw
	var was_locked: bool = mech.locked
	var was_back: bool = mech._was_back
	if _bolt_turn():
		mech.set_slide(_bolt_value(global_transform.affine_inverse() * (hp as Vector3)))
		if mech.slide >= FirearmMech.SLIDE_BACK and not was_back: _play("rack")
		if was_back and mech.slide <= FirearmMech.SLIDE_HOME and not mech._was_back:
			_play("chamber")
			if Net.online(): Net.firearms.act(self, "rack")
		_after_events()
		return
	# (gfmisc-1123, DK-GF-8, Zeke 11-23 22:30) the pistol SLINGSHOT: a slide held open on its catch stays there under the hand until the
	# hand pulls it SLING_OVER_M further back (off the catch: its own click + a 0.3 tap); only then does it ride the hand — let go ⇒ it slams
	# home and chambers (the one feed cycle). Before: any grab of a locked slide set slide ≥ 0.99 ⇒ it released on touch. BONELAB has no
	# over-travel stage (spec 11-24 §4.2: a full stroke, from 0, releases) — this stage is ours, Zeke's spec.
	if was_locked and not mech.is_manual() and not mech.is_revolver() and not mech.is_break():
		if dz < SLING_OVER_M: return                                 # on the catch: the hand can't move it, letting go leaves it locked
		sling_clicks += 1
		_play("sling")
		var tr = _slide_by.get_parent() if _slide_by != null and is_instance_valid(_slide_by) else null
		if tr is XRController3D: Haptics.pulse("L" if str(tr.tracker).begins_with("left") else "R", 0.3, 0.02)
		mech.set_slide(1.0)                                          # off the catch (firearm_mech: a locked slide at ≥ 0.99 unlocks)
		_slide_start = 1.0; _slide_base = global_transform.affine_inverse() * (hp as Vector3)
		_after_events()
		return
	var was_open: bool = mech.cyl_open
	mech.set_slide(_slide_start + dz / maxf(float(mech.gun.get("slide_m", 0.03)), 1e-3))
	# (break9d-1127, Zeke VR 11-27 "kept FLIPPING BACK AND FORTH") a crane / break action sounds on its open/close EDGE: _was_back never
	# sets for them, so "rack" replayed EVERY tick a hand held it open (xr/breaksupport S2: 161 in 2 s) and the server never heard it
	if mech.is_revolver():
		if mech.cyl_open != was_open:
			_play("rack" if mech.cyl_open else "chamber")
			if Net.online(): Net.firearms.act(self, "cyl_open" if mech.cyl_open else "cyl_close")
	elif mech.slide >= FirearmMech.SLIDE_BACK and not was_back and not was_locked: _play("rack")
	if mech.is_manual() and was_back and mech.slide <= FirearmMech.SLIDE_HOME and not mech._was_back: _play("chamber")   # the pump slams home
	if was_locked and not mech.locked: _slide_start = 1.0; _slide_base = global_transform.affine_inverse() * (hp as Vector3)
	if was_back and mech.slide <= FirearmMech.SLIDE_HOME and not mech._was_back and Net.online(): Net.firearms.act(self, "rack")
	_after_events()

## (bot / desktop) the slide release lever
func slide_release() -> void:
	mech.release_slide()
	if Net.online(): Net.firearms.act(self, "release")
	_after_events()

# ---------- (g7a-1115) THE GUN'S BUTTONS — mag eject OFF A (A = JUMP) ----------
## Zeke 11-15: the eject was on A/X — the right A is JUMP (rig_xr.gd jump_button_action) and the left X is the kick tap / 3 s menu, so
## jumping with a pistol in hand dropped its magazine. BONELAB has NO eject face button (a radial-menu entry, or pull the mag out by
## hand — research/bonelab_bullets_guns_2026-11-15.md §3.5). Ours, on the hand HOLDING the gun, B (right) / Y (left) only:
##   · HOLD ≥ EJECT_HOLD_S ⇒ the magazine drops (every magazine gun);
##   · a short TAP (released before that) ⇒ the FIRE SELECTOR (select-fire guns only: the AR). A hold never also clicks the selector.
## Pulling the seated magazine out by hand works too (magwell.gd). GUN_BUTTONS is the binding table the input-clash GUARD reads
## (harness unit/gun_input_guard_unit.gd): no gun action may sit on a button the rig owns (RIG_OWNED).
const EJECT_HOLD_S := 0.3
const GUN_BUTTONS := {"eject": "by_button", "selector": "by_button", "trigger": "trigger", "grab": "grip", "att_switch": "by_button"}   # (fix9cguns) att_switch: the SUPPORT hand's
const RIG_OWNED := ["ax_button", "menu_button", "primary", "secondary", "primary_click", "secondary_click", "thumbstick_click"]   ## jump / kick+menu / menu / move / turn / crouch
var _by_t := -1.0                    ## how long B/Y has been held (-1 = up)
var _by_fired := false
var ejects_by_button := 0            ## (tests)
func _buttons_step(c, delta: float) -> void:
	var down: bool = c != null and c.is_button_pressed(GUN_BUTTONS.eject)
	if mech.is_revolver():                                     # (x7a) TAP = swing the cylinder out / in, HOLD (open) = the ejector rod
		if down:
			if _by_t < 0.0: _by_t = 0.0; _by_fired = false
			_by_t += delta
			if not _by_fired and _by_t >= EJECT_HOLD_S:
				_by_fired = true
				if revolver_button(_by_t, mech.cyl_open) == "eject": cyl_eject(); ejects_by_button += 1
		elif _by_t >= 0.0:
			if not _by_fired and revolver_button(_by_t, mech.cyl_open) == "open": cylinder(true)   # (guns8e) a tap OPENS only
			_by_t = -1.0
		_sel_was = down
		return
	if down:
		if _by_t < 0.0:
			_by_t = 0.0; _by_fired = false
			if press_ejects() and mag != null:                  # (guns8e, Zeke 11-21) no selector: B/Y = MAG RELEASE on the PRESS
				_by_fired = true
				if eject_mag(): ejects_by_button += 1
		_by_t += delta
		if not _by_fired and _by_t >= EJECT_HOLD_S:
			_by_fired = true
			if mag != null and eject_mag(): ejects_by_button += 1
	elif _by_t >= 0.0:
		if not _by_fired and mech.modes().size() > 1: selector()        # a TAP: the selector (one click per tap)
		_by_t = -1.0
	_sel_was = down

## (guns8e-1121, Zeke VR 11-21 19:50: "B right / Y left = MAG RELEASE while that hand holds a weapon, and it does NOT trigger powers")
## a gun with a magazine well and NO fire selector drops its mag on the PRESS (spec §5 build); select-fire keeps tap = selector, hold = eject.
func press_ejects() -> bool: return magwell != null and mech.modes().size() <= 1
## THE one question the powers ask (power_web_vr.held_owns_face): does B/Y on the hand holding me belong to ME? Every gun whose
## B/Y does something: a magazine well (release), a selector, a cylinder / break action (open + ejector).
func owns_face_button() -> bool: return magwell != null or mech.modes().size() > 1 or mech.is_revolver() or mech.is_energy()   # (guns8e2) + the cell release

## (bot/tests) the same rule with a held time: → "eject" | "selector" | ""
static func button_action(held_s: float, has_mag: bool, select_fire: bool) -> String:
	if not select_fire: return "eject" if has_mag else ""       # (guns8e) no selector: the press itself releases the mag
	if held_s >= EJECT_HOLD_S: return "eject" if has_mag else ""
	return "selector" if select_fire else ""

# ---------- (rifle6b) the fire selector + the support hand ----------
## the FIRE SELECTOR (B/Y on the hand holding it; bot/desktop: op selector): semi → auto → semi …
func selector() -> String:
	var m: String = mech.toggle_selector()
	_play("selector")
	if Net.online(): Net.firearms.act(self, "selector")
	_after_events()
	return m

## the support hand vs its grip each tick: past HARD desync (0.58 arm lengths / 142°) it is torn off the gun (BONELAB CheckHandDesync)
func _support_step() -> void:
	var sg = _support_grip()
	if sg == null: support_level = "none"; return
	var gp: Vector3 = global_transform * (sg.at as Vector3)
	var gf: Vector3 = (global_basis * Vector3.FORWARD).normalized()
	if support_src.is_valid():                                     # (bot) a hand on my fore-end
		var hp = support_src.call()
		if not (hp is Vector3): return
		var d: Dictionary = RifleHold.desync(hp, gp, gf, gf)
		support_level = d.level
		if d.level == "hard": support_drops += 1; support_src = Callable(); support_level = "none"; bot_trigger_hands = mini(bot_trigger_hands, 1)
		return
	if not is_picked_up() or _grab_driver == null or _grab_driver.secondary == null or not is_instance_valid(_grab_driver.secondary.by):
		support_level = "none"; return
	var sec = _grab_driver.secondary
	if sec.by == _slide_by: support_level = "none"; return
	var ctrl: Node3D = sec.by
	var d: Dictionary = RifleHold.desync(ctrl.global_position, global_transform * sec.transform.origin, -ctrl.global_basis.z, global_basis * (sec.transform.basis * Vector3.FORWARD))
	support_level = d.level
	if d.level == "hard" and ctrl.has_method("drop_object"):
		support_drops += 1
		var tr = ctrl.get_parent()
		if tr is XRController3D: Haptics.pulse("L" if str(tr.tracker).begins_with("left") else "R", 0.5, 0.05)   # BONELAB Haptic_Tap(0.5)
		ctrl.drop_object()

## (bot) a hand takes / lets go of my support grip: src() → its world position every tick
func support_hand(src) -> void:
	support_src = src if src is Callable and (src as Callable).is_valid() else Callable()
	if not support_src.is_valid(): support_level = "none"

# ---------- (pump) the loading port: shells go in one at a time ----------
const LOAD_R := 0.10                 ## [§3.5 AlignPlug] BONELAB: inside the socket's influence radius (0.12 m) and aligned, the plug is put on
                                     ## the socket LINE and pushed home. Ours: the nose within 10 cm of the port, ON its line (≤ LOAD_OFF
                                     ## off-axis) and aligned ⇒ in. (A 3.5 cm / 6 cm nose gate failed: shotgun.py L1 runs 3–4 — the
                                     ## fist holding a 7 cm shell meets the wrist + receiver colliders with the nose still 8.7 cm out.)
const LOAD_OFF := 0.10               ## BONELAB's AlignPlug SNAPS the plug onto the socket line inside its influence radius — so off-axis only
                                     ## has to be inside that radius; what counts is being aligned and pushed up to the port plane (shotgun.py
                                     ## L1 run 5: the fist slides along the receiver, nose 3.8 cm past the port plane but 8.2 cm off its line)
const LOAD_COS := 0.7                ## within ~45° of the port's in-direction
var _load_t := -1.0
var _shells: Array = []
var _shell_ex := {}                  ## shell rid -> true: collision exception with me while it's near my port
var load_dbg := {}                   ## (tests) the last held shell near my port: how far its nose was, how well it lined up
var _shells_scan := 0.0
func _build_load_port() -> void:
	load_port = Node3D.new(); load_port.name = "LoadPort"; load_port.position = L.load_port; add_child(load_port)
	# (w12-1116, list 7A, Zeke ANSWER 3 "grab markers on the slide / shotgun loading port") THE PORT DOT: the grips' white dot
	# (grip_marker.gd) on EVERY loading port — any LAYOUT row with a load_port gets it (pump tube, the revolver's open-cylinder face,
	# any later tube/break gun). Shown while a hand holds a round of MY kind near an OPEN port: dim = bring it here, bright = push it in.
	if DisplayServer.get_name() != "headless":
		port_mark = MeshInstance3D.new(); port_mark.set_script(load("res://scripts/grip_marker.gd")); port_mark.name = "PortMark"; load_port.add_child(port_mark)

## a shell of my type, held by a hand I simulate, brought nose-first (within 60° of the port's in-direction) to the port:
## it LEAVES THE HAND, goes into the tube (mech.load_shell), and the token goes back to its box (firearm_shell.gd go_home).
## Tube full ⇒ nothing happens (it stays in the hand). Online: the server hears "load" and fills ITS copy (firearms.gd).
func _shell_port_step() -> void:   # (int6b: was _load_step — collided with body6a prop._load_step(delta), the smoothed hold load)
	if _sim_t - _load_t < 0.25: return                  # one shell per quarter second (a thumb can't go faster)
	var tag := str(mech.gun.get("shell", ""))
	var into: Vector3 = (global_basis * (L.load_into as Vector3)).normalized()
	var at: Vector3 = load_port.global_position
	_shells_scan -= get_physics_process_delta_time()
	if _shells_scan <= 0.0:                             # the shells of my type, re-listed once a second (socket.gd's habit)
		_shells_scan = 1.0
		_shells = Props._props.values().filter(func(q): return is_instance_valid(q) and str(q.get_meta("plug_tag", "")) == tag)
	for p in _shells:
		if not is_instance_valid(p): continue
		# a shell near the port passes INTO the receiver (a collision exception while it's close — magwell.gd does the same for a mag)
		var near: bool = p.global_position.distance_to(at) < 0.25
		var rid: RID = p.get_rid()
		if near and not _shell_ex.has(rid): RidEx.add(_shell_ex, get_rid(), p)          # (gfenergy-1124) one rule, dead RIDs purged
		elif not near and _shell_ex.has(rid): RidEx.drop(_shell_ex, get_rid(), rid)
		if not (p.is_picked_up() or p.get("desktop_held") == true): continue
		if Net.online() and p.owner_peer != Props.my_id(): continue
		var sl: bool = p.has_meta("speed_loader")              # (guns8e2) a SPEED LOADER fits only a cylinder (never the Henry's tube)
		if sl and not mech.is_revolver(): continue
		_port_dot(p, at)                                   # (w12) the white dot on the port while this round is near it
		if not near: continue
		var nose: Vector3 = p.nose_world(); var ax: Vector3 = p.axis_world()
		var nd := nose.distance_to(at)
		load_dbg = {"shell": p.prop_id, "nose_m": snappedf(nd, 0.001), "dot": snappedf(ax.dot(into), 0.001),
			"nose_min": snappedf(minf(nd, float(load_dbg.get("nose_min", 9.0))) if load_dbg.get("shell", "") == p.prop_id else nd, 0.001)}
		var rel: Vector3 = nose - at
		var along: float = rel.dot(into)                     # < 0: still outside (below/behind) the port
		var off: float = (rel - into * along).length()       # how far the nose is off the port's line
		load_dbg["off_m"] = snappedf(off, 0.001); load_dbg["along_m"] = snappedf(along, 0.001)
		if nd > LOAD_R + 0.02 or off > LOAD_OFF or along < -0.02 or ax.dot(into) < LOAD_COS: continue   # pushed up to (or past) the port plane
		if sl:                                              # (guns8e2) EVERY empty chamber at once (up to the rounds it carries)
			var want := int(p.get("rounds")); var n := 0
			while n < want and mech.load_shell(): n += 1
			if n == 0: return
			_load_t = _sim_t; loads += n; speedloads += 1
			if Net.ammo and not Net.online() and Net.ammo.has_method("speed_refund"): Net.ammo.speed_refund(p, want - n)   # offline: I am the server
			p.go_home()
			if Net.online(): Net.firearms.act(self, "speedload")
			_after_events()
			return
		if not mech.load_shell(): return
		_load_t = _sim_t; loads += 1
		p.go_home()
		if Net.online(): Net.firearms.act(self, "load")
		_after_events()
		return

## (w12-1116) the port dot for a held round p (port at `at`): only while the port can take one (FirearmMech.can_load — a full tube or
## a SHUT revolver cylinder shows nothing), dim within PORT_MARK_R, bright once the nose is in the push-in window (port_dot_lit)
func _port_dot(p, at: Vector3) -> void:
	if not mech.can_load(): return
	var nose: Vector3 = p.nose_world()
	var lit = port_dot_lit(nose, at, (global_basis * (L.load_into as Vector3)).normalized())
	if lit == null: return
	port_mark_shows += 1; port_mark_lit = lit
	if port_mark: port_mark.call("show_for", lit)
	if lit and mech.is_revolver():                       # (guns8e2) + a GHOST ROUND in the very chamber it will seat in (a cylinder / break action)
		ghost_chamber = mech.next_load_chamber(); _ghost_until = _sim_t + GHOST_HOLD_S; ghost_shows += 1
		ghost_all = p.has_meta("speed_loader")            # a speed loader: a ghost in EVERY empty chamber (it fills them all)
## (guns8e2-1121, Zeke 11-21: the dim/bright dot is hard to read in a headset) THE WILL-SEAT GHOST: while a held round is in the
## push-in window of an open cylinder / break action, a faint see-through round sits IN the chamber it will go into (the same mesh
## as a loaded round, in the chamber's own place on the swung-out cylinder) — you see where it goes, not just "now". Subtle: 30 %
## alpha, unshaded, no shadow; gone GHOST_HOLD_S after the round leaves the window. Every peer's copy may draw it; only the holder asks.
const GHOST_HOLD_S := 0.12
var ghost_chamber := -1              ## (tests) the chamber the ghost was last asked for
var ghost_shows := 0                 ## (tests)
var ghost_all := false               ## (guns8e2) the ghost is in every empty chamber (a speed loader at the port)
var speedloads := 0                  ## (tests) speed loader seats
var _ghost_until := -1.0
var _ghost_mat: StandardMaterial3D = null
func _ghost_round_mat() -> StandardMaterial3D:
	if _ghost_mat == null:
		_ghost_mat = StandardMaterial3D.new(); _ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; _ghost_mat.albedo_color = Color(0.85, 0.95, 1.0, 0.3)
		_ghost_mat.no_depth_test = false
	return _ghost_mat
func ghost_shown() -> bool: return ghost_chamber >= 0 and _sim_t < _ghost_until and ghost_chamber < _cyl_rounds.size() and (_cyl_rounds[ghost_chamber] as MeshInstance3D).material_override == _ghost_mat and (_cyl_rounds[ghost_chamber] as MeshInstance3D).visible
## pure (tests): null = too far for a dot, false = dim (bring it here), true = bright (the nose is at the port: push it in)
static func port_dot_lit(nose: Vector3, at: Vector3, into: Vector3):
	var nd := nose.distance_to(at)
	if nd > PORT_MARK_R: return null
	var rel := nose - at
	var off := (rel - into * rel.dot(into)).length()
	return nd <= LOAD_R + 0.02 and off <= LOAD_OFF

# ---------- sight assist (§3.6 / §4.1) ----------
## the handgun sight assist as a pure function: bore dir, rear sight + eye (world) → [weight 0..max, the rotation that lines the
## sights up with the eye]. Full when the eye is ≥ 0.2 m behind the rear sight, ramping in from 0.1 m; zero outside the cone.
static func assist(bore: Vector3, rear: Vector3, eye: Vector3, strength := 0.6, cone_deg := 15.0) -> Array:
	var e := rear - eye
	var depth := e.dot(bore)
	if depth <= 0.1 or e.length() < 1e-3: return [0.0, Quaternion()]
	var ed := e.normalized()
	var cs := ed.dot(bore.normalized())
	var c15 := cos(deg_to_rad(cone_deg))
	if cs <= c15: return [0.0, Quaternion()]
	var w := pow((cs - c15) / (1.0 - c15), 2.0) * clampf((depth - 0.1) / 0.1, 0.0, 1.0) * strength
	return [w, Quaternion(bore.normalized(), ed)]

func _eye():
	if eye_source.is_valid(): return eye_source.call()
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null: return null
	return dom_eye(cam.global_transform)              # (7A) the DOMINANT EYE, not the head centre (Zeke 22:32)

## (7A) the dominant eye (Settings ▸ Comfort ▸ Dominant eye) for a head transform: the XR runtime's own view transforms when it is
## running with two views, else head ± half an IPD. Desktop (no XR): the camera itself — a flat screen has one eye.
static func dominant_eye_setting() -> String:
	var st = Engine.get_main_loop().root.get_node_or_null("/root/Settings") if Engine.get_main_loop() is SceneTree else null
	var v = st.get_value("comfort", "dominant_eye") if st and st.has_method("get_value") else null
	return str(v) if v in ["left", "right"] else RifleHold.DOMINANT_DEFAULT
func dom_eye(head: Transform3D) -> Vector3:
	var xi := XRServer.primary_interface
	if xi == null or not xi.is_initialized() or not get_viewport().use_xr: return head.origin
	var views := []
	if xi.get_view_count() == 2:
		var org := XRServer.world_origin
		for v in 2: views.append((xi.get_transform_for_view(v, org) as Transform3D).origin)
	return RifleHold.eye_pos(head, dominant_eye_setting(), views)

func _hold_target(T: Transform3D) -> Transform3D:
	var eye = _eye()
	var want := 0.0; var q := Quaternion()
	if eye is Vector3 and _slide_by == null:
		var bore := (-T.basis.z).normalized()
		var a := assist(bore, T * sight_rear(), eye, float(mech.gun.get("sight_assist", 0.6)), float(mech.gun.get("assist_deg", 15.0)))
		want = a[0]; q = a[1]
	assist_w = lerpf(assist_w, want, clampf(ASSIST_EASE * get_physics_process_delta_time(), 0.0, 1.0))
	T = _shoulder(T)
	if assist_w < 1e-3: return _wrist(T)
	var rot := Basis(Quaternion().slerp(q, assist_w))
	var piv: Vector3 = T * sight_rear()                              # turn about the rear sight (the eye's anchor), not the grip
	return _wrist(Transform3D(rot * T.basis, piv + rot * (T.origin - piv)))   # (guns8c-1121) the wrist yield goes on LAST (the assist doesn't eat it)

## (rifle6b → gfshoulder-1123, DK-GF-4) the SHOULDER (BONELAB RifleVirtualController — rifle_hold.gd "THE SHOULDER IS A CHEST PATCH"): my butt's
## contact on the chest patch (L/R shoulder × sacrum, from the head); the gap that is OFF the chest (out to the side, out in front, below the
## sacrum) turns the hold target about the trigger grip toward the contact by (0.2 − d)/0.2 × 0.75. A butt anywhere ON the chest (any shoulder
## pocket, sliding down it as the muzzle rises, the cheek weld above the shoulder line, the sniper's butt deep behind the eye) gets NO turn:
## the gun pitches + yaws with the hands (Zeke 11-23 22:18 "the shoulder should be able to ROTATE"). Guards: harness unit/gfshoulder_unit.
var shoulder_dbg := {}               ## (tests) the contact: distance, weight, patch t, how far inside the chest
var _sh_t := Vector2.ZERO            ## the patch coordinate of my butt (tests)
var _sh_gap := Vector3.ZERO          ## the eased off-the-chest gap (the contact glides, never jumps)
var _sh_fresh := true                ## the next contact snaps the gap (BONELAB's first-solve flag)
func _head():
	if head_source.is_valid(): return head_source.call()
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return cam.global_transform if cam else null

## (gfpolish-1124, gfshoulder owed #4) the HOLDER's calibrated body for the shoulder patch: [player model (body_model.player), tracking scale]
## — the hand that holds me → its XROrigin3D (rig_xr) → own_body (avatar_body).player_model; [{}, 1] (head constants) when there is none
## (bots, desktop, a body not built yet). Tests: shoulder_body_override.
var shoulder_body_override: Array = []
func _shoulder_body() -> Array:
	if shoulder_body_override.size() == 2: return shoulder_body_override
	var n: Node = _xr_hand()
	while n != null and not (n is XROrigin3D): n = n.get_parent()
	if n == null: return [{}, 1.0]
	var ob = n.get("own_body")
	if ob == null or not is_instance_valid(ob): return [{}, 1.0]
	var P = ob.get("player_model")
	if not (P is Dictionary) or (P as Dictionary).is_empty(): return [{}, 1.0]
	var s := float(n.get("tracking_scale")) if n.get("tracking_scale") != null else 1.0
	return [P, s]

## my butt's contact for the hold pose T (null = no stock / no head): RifleHold.shoulder_contact + the patch
func shoulder_contact_for(T: Transform3D):
	if not L.has("stock") or float(mech.gun.get("shoulder_m", 0.0)) <= 0.0: return null
	var hd = _head()
	if not (hd is Transform3D): return null
	var sb: Array = _shoulder_body()
	var pa := RifleHold.shoulder_patch(hd, sb[0], sb[1])
	var ct := RifleHold.shoulder_contact(pa, T * (L.stock as Vector3))
	ct["patch"] = pa
	return ct

func _shoulder(T: Transform3D) -> Transform3D:
	var max_m := float(mech.gun.get("shoulder_m", 0.0))
	var ct = shoulder_contact_for(T)
	if ct == null: shoulder_w = 0.0; _sh_fresh = true; return T
	var st: Vector3 = T * (L.stock as Vector3)
	# BONELAB's linear weight, eased at the old 10/s (ours: BONELAB's hands are physics-smoothed; ours are raw tracking, and ±1 cm of shake
	# at the weight's slope turned a long gun 1.6°/tick — guns8e4 J1)
	var w_now := RifleHold.shoulder_weight(float(ct.d), max_m)
	var w := w_now if _sh_fresh else lerpf(shoulder_w * RifleHold.SHOULDER_ROT, w_now, RifleHold.ease_w(RifleHold.SHOULDER_RATE, get_physics_process_delta_time()))
	shoulder_w = w / RifleHold.SHOULDER_ROT                          # 0..1: how much I'm on the shoulder (1 = on the chest)
	# the contact GLIDES (BONELAB eases t at (1 + 15·max(0, 1 − 10·gap_in))·dt). Ours eases the GAP that is off the chest at the on-chest
	# 16/s instead: easing t itself left the turn aiming at a STALE contact whenever the butt was deep in the chest (rate 1/s), where our
	# rules make every position free — the bolt sniper at ADS was turned 5–11° off the aim by a contact 0.4 s old (gfshoulder A2).
	var gap: Vector3 = ct.gap
	if _sh_fresh: _sh_gap = gap
	else: _sh_gap = _sh_gap.lerp(gap, RifleHold.patch_ease(0.0, get_physics_process_delta_time()))
	_sh_t = ct.t
	_sh_fresh = w_now <= 0.0 and w < 1e-3
	shoulder_dbg = {"stock_to_shoulder_m": snappedf(float(ct.d), 0.001), "w": snappedf(w, 0.001), "t": [snappedf(_sh_t.x, 0.01), snappedf(_sh_t.y, 0.01)],
		"inside_m": snappedf(float(ct.gap_in), 0.001)}
	if w < 1e-3 or _sh_gap.length() < 1e-5: return T
	gap = _sh_gap
	var piv: Vector3 = T * (grips[0].at as Vector3)
	var a := st - piv; var b := st + gap - piv
	if a.length() < 1e-3 or b.length() < 1e-3: return T
	var R := Basis(Quaternion().slerp(Quaternion(a.normalized(), b.normalized()), clampf(w, 0.0, 1.0)))
	return Transform3D(R * T.basis, piv + R * (T.origin - piv))

# ---------- (rifle6b) optics: the red dot (a glass shader) + the magnified scope (a gated SubViewport camera) ----------
var scope_vp: SubViewport = null
var scope_cam: Camera3D = null
var _lens_mat: ShaderMaterial = null
var _scope_basis := Basis()          ## my scope's basis at its last render
var _scope_k := 0
var scope_live_frames := 0           ## (tests) frames someone was looking through it
var scope_renders := 0               ## (tests) frames it actually rendered (≈ half of the live ones: frame skip 1)
var scope_idle_frames := 0           ## (tests) frames it didn't render because no one was looking
var scope_shadow := 1.0              ## the eye-box shadow now (0 clear … 1 black)
const SCOPE_SKIP := 1                ## [§4.2] render every 2nd frame (the stale one is reprojected)
const SCOPE_RES := 512               ## [§4 ours] 512² on a ~3 cm lens is plenty
const SCOPE_RELIEF := 0.08           ## [§4 ours] eye relief: the eye sits ~8 cm behind the eyepiece (LAYOUT scope_relief overrides per gun)
func scope_relief() -> float: return float(L.get("scope_relief", SCOPE_RELIEF))
## the scope camera's fov = the LENS's apparent angle at the eye ÷ zoom (tan-correct): a 3.2 cm eyepiece at 8 cm subtends 22.6°, so
## 3.5× shows 6.5° of the world across it. (First cut used the EYE's 90° fov ÷ zoom = 31.9° — in-engine still: the scope SHRANK the
## view to 0.7×. research/rifle6b_1114/optics.jpg)
func scope_cam_fov() -> float:
	var app := rad_to_deg(2.0 * atan(float(L.get("scope_r", 0.016)) / scope_relief()))
	return RifleHold.scope_fov(app, float(mech.gun.get("zoom", 3.5)))
const DOT_MRAD := 1.5                ## the red dot's radius (1.5 mrad ≈ 5 MOA: a visible dot in a headset)
# ---------- (s7b-1116, list 7B) THE TOP RAIL: rail sights (gun_sight.gd) clamp on, slide, come off — rail_socket.gd ----------
const RailSocketS := preload("res://scripts/rail_socket.gd")
const RailFitS := preload("res://scripts/kit/rail_fit.gd")        ## (b9rails2-1124) the footprint fit rule + the baked table
var rail = null                      ## my rail socket (null = no rail)
func _build_rail() -> void:
	var R: Dictionary = L.rail
	rail = Node3D.new(); rail.set_script(RailSocketS); rail.name = "Rail"
	rail.z_front = float(R.z[0]); rail.z_rear = float(R.z[1]); rail.y_top = float(R.y)
	rail.spans = R.get("spans", [R.z])
	rail.pitch = float(R.get("pitch", RailSocketS.SLOT_M)); rail.slot0 = float(R.get("slot0", NAN))   # (m16model-1124) the model's measured slots
	rail.fit = RailFitS.rail_table(gun_id, "Rail")                        # (b9rails2) the baked mesh fit (null = not baked)
	rail.position = Vector3(0, float(R.y), 0)
	add_child(rail)
	rails = [rail]
	rail.docked.connect(_on_sight_docked.bind(rail)); rail.undocked.connect(_on_sight_undocked.bind(rail))
	for E in L.get("rails", []): _build_more_rail(E)                     # (b9rails) the side / under / fore rails
	warm_register()                                                      # the reticle glass warms with the gun optics (FxWarm)

## (b9rails-1123, DK-9-2) EVERY rail of a gun, the top one first (rails[0] == rail). A rail's frame: +Y = OUT of the rail (its top face's
## normal), −Z = the muzzle way, origin on the rail's top centre line — so a top / left / right / under rail are the SAME socket turned
## about the bore (rail_xf). An attachment's frame is the same (origin = the bottom of its clamp, +Y out), so seated it sits ON the rail.
var rails: Array = []
## (b9rails2-1124) the 11-21 per-rail "takes" allow-lists are GONE: what fits a rail is the footprint rule (kit/rail_fit.gd — the
## attachment's faces + clamp length vs the rail's free span, nothing of the gun's model inside it, no overlap with what's already on).
static func rail_xf(slot: String, bore_y: float, d: float) -> Transform3D: return RailFitS.rail_xf(slot, bore_y, d)

func _build_more_rail(E: Dictionary) -> void:
	# (b9rails2-1124) a LONG rail (≥ 12 slots: an M16A4 RAS face) is TWO sockets on the same line — two attachments side by side (a light +
	# a laser), each limited by the other's parts (gun_sight.rail_detents overlap rule); socket.gd holds one seated prop per socket
	var copies: int = RailFitS.rail_copies({"spans": E.get("spans", [E.z]), "pitch": float(E.get("pitch", RailSocketS.SLOT_M))})
	for ci in copies:
		var r := Node3D.new(); r.set_script(RailSocketS); r.name = str(E.get("name", "Rail" + str(E.slot))) + ("" if ci == 0 else str(ci + 1))
		r.slot = str(E.slot)
		r.z_front = float(E.z[0]); r.z_rear = float(E.z[1]); r.y_top = float(E.d)
		r.spans = E.get("spans", [E.z])
		r.pitch = float(E.get("pitch", RailSocketS.SLOT_M)); r.slot0 = float(E.get("slot0", NAN))         # (m16model-1124)
		r.fit = RailFitS.rail_table(gun_id, str(E.get("name", "Rail" + str(E.slot))))                     # (b9rails2) baked mesh fit, per LAYOUT rail
		r.transform = rail_xf(str(E.slot), float(E.bore_y), float(E.d))
		add_child(r); rails.append(r)
		r.docked.connect(_on_sight_docked.bind(r)); r.undocked.connect(_on_sight_undocked.bind(r))

## the SIGHT (reflex / holo / scope) on one of my rails — the top one first (null = none). (b9rails: a scope may sit on the RAS top rail)
func mounted_sight():
	var rs: Array = rails if not rails.is_empty() else ([rail] if rail != null else [])
	for r in rs:
		var p = r.seated
		if p != null and is_instance_valid(p) and str(p.get("K").get("type", "sight") if p.get("K") != null else "sight") in ["sight", "scope"]: return p
	return null

## (b9rails) everything clamped on any of my rails
func mounted_attachments() -> Array:
	var out: Array = []
	for r in rails:
		if r.seated != null and is_instance_valid(r.seated): out.append(r.seated)
	return out

## (b9rails, the ON-THE-RAIL guard) the seated attachment vs its rail, read in ONE frame: [m off the rail's top line, ° between its up and
## the rail's outward normal, ° between its forward and the rail's] — [] when nothing is seated
func seat_err(r) -> Array:
	var p = r.seated
	if p == null or not is_instance_valid(p): return []
	var l: Transform3D = (r as Node3D).global_transform.affine_inverse() * (p as Node3D).global_transform
	return [snappedf(Vector2(l.origin.x, l.origin.y).length(), 0.00001), snappedf(rad_to_deg(l.basis.y.normalized().angle_to(Vector3.UP)), 0.001),
		snappedf(rad_to_deg((-l.basis.z).normalized().angle_to(Vector3.FORWARD)), 0.001)]

## the seat of a rail's attachment in MY frame (where its clamp's origin sits)
func rail_seat(r, z: float) -> Transform3D:
	return (r as Node3D).transform * Transform3D(Basis(), Vector3(0, 0, z))

func _on_sight_docked(p, r = null) -> void:
	if r == null: r = rail
	if p.has_method("mount"): p.mount(self, rail_seat(r, r.dock_z(p)), L.muzzle as Vector3, zero_dir_local(L))   # (fix9batt-1125) zeroed to the SHOT, not the bore
	var K0 = p.get("K")
	if K0 is Dictionary and str(K0.get("type", "")) == "grip":          # (fix9cguns, Zeke VR 11-26 13:59 / 14:00:06) a mounted FOREGRIP is a
		var s := rail_seat(r, r.dock_z(p))                               # SUPPORT HANDHOLD: held like a pistol grip, along its own axis (the rail's
		grips.append({"at": s * (K0.lens as Vector3), "curl": Vector2(0.95, 0.9), "axis": -s.basis.y.normalized(), "edge": Vector3.FORWARD,   # inward normal);
			"reach": 0.08, "pose": "pistol", "support": true, "att": p})   # a grab there takes the GUN (rail_socket _fold hides the grip from hands)
	if r == rail:
		_builtin_optic_visible(false)
		var K = p.get("K")
		_fold_rear(fold_needed(L, r.dock_z(p), float(((K as Dictionary).body[1] as Vector3).z) if K is Dictionary and (K as Dictionary).has("body") else 0.0))

func _on_sight_undocked(p, r = null) -> void:
	if r == null: r = rail
	if is_instance_valid(p) and p.has_method("unmount"): p.unmount()
	grips = grips.filter(func(gp): return gp.get("att") != p)            # (fix9cguns) its foregrip handhold goes with it
	if r == rail:
		_builtin_optic_visible(true)
		_fold_rear(false)

## (m16model-1124) THE BACK-UP IRON SIGHT FOLDS: a gun whose LAYOUT has "fold" ({node, deg, from_z}: the M16A4's flip-up rear sight leaf,
## its node origin on the hinge — tools/m16model) lays that leaf flat while an attachment on its TOP rail reaches back past from_z (a scope's
## eyepiece over the sight's housing), and stands it up again when it comes off. Pure rule (unit b9rails_unit G8): z_seat + the
## attachment's body rear z > from_z.
var rear_folded := false
static func fold_needed(Lx: Dictionary, z_seat: float, body_zmax: float) -> bool:
	return RailFitS.fold_needed(Lx, z_seat, body_zmax)                  # (b9rails2) one rule with the bake
func _fold_rear(on: bool) -> void:
	if not L.has("fold"): return
	var n := find_child(str(L.fold.node), true, false) as Node3D
	if n == null: return
	rear_folded = on
	n.rotation.x = deg_to_rad(float(L.fold.deg)) if on else 0.0

## (fix9cguns, Zeke VR 11-26 13:58 "just like B releases the mag, it would be your LEFT-HAND Y and then that would toggle the laser") THE
## ATTACHMENT SWITCH: B/Y on the SUPPORT hand (the hand on the gun that isn't on its trigger grip — left Y for a right-hander) toggles
## every mounted laser + light, with a click and a buzz in that hand. (b9rails' support-TRIGGER toggle went: unseen, it also fired the
## M203 — the support trigger now only fires a mounted M203.) Bots/desktop: op "attswitch" (switch_attachments()).
var _sw_down := false                ## the support hand's B/Y (an edge per press)
var _ub_down := false                ## the support hand's trigger: the M203's (hysteresis TRIG_ON / TRIG_OFF)
var att_switches := 0                ## (tests)
func _support_controller():
	if not _grab_driver or not _grab_driver.secondary: return null
	var n: Node = _grab_driver.secondary.by
	while n != null:
		if n is XRController3D: return n
		n = n.get_parent()
	return null

func _att_switch_step() -> void:
	var sc = _support_controller()
	var by: bool = sc != null and (sc as XRController3D).is_button_pressed(GUN_BUTTONS.att_switch)
	if by and not _sw_down and switch_attachments() > 0: Haptics.pulse("L" if str(sc.tracker).begins_with("left") else "R", 0.35, 0.04)
	_sw_down = by
	if ubgl_mounted() == null: return
	var v: float = (sc as XRController3D).get_float("trigger") if sc != null else 0.0
	if _ub_down: _ub_down = v >= FirearmMech.TRIG_OFF
	elif v > FirearmMech.TRIG_ON: _ub_down = true; ubgl_fire()

func switch_attachments() -> int:
	var n := 0
	for a in mounted_attachments():
		if a.has_method("toggle") and str(a.K.get("type", "")) in ["laser", "light"]: a.toggle(); n += 1
	if n > 0: att_switches += 1; press_buzz_gun(0.2)
	return n

## ═══ (b9rails2-1124, DK-9-2, Deploy 9B) THE 40 mm UNDER-BARREL LAUNCHER FIRES ═══
## An M203-class launcher clamped on my UNDER rail is ONE more chamber with its own trigger:
##  · LOAD at its BREECH (the tube's rear face, gun_sight UBGL_BREECH): a 40 mm grenade held nose-first INTO the tube there (the same
##    push-in window as every port: LOAD_R / LOAD_OFF / LOAD_COS) leaves the hand and sits in the tube (ubgl.rounds 1). Online the round's
##    token is granted at that breech (ammo.gd _grant_token knows it) and the server's copy loads on "ubgl_load" (paid, fail-closed).
##    (A real M203 slides its barrel forward to open the breech; here the breech is always open — the slide is OWED, named in the report.)
##  · FIRE: the SUPPORT hand's trigger (the hand on the launcher, never the rifle's trigger hand — D8-15) — empty ⇒ a dry click. The shot
##    is the grenade launcher's own cartridge (40x46_he: 76 m/s, explosive, main's grenade rules: arm 0 / water / drag / no wall
##    penetration) from the launcher's MUZZLE along the bore, spawned by the SERVER through firearms.gd's bullet path ("ubgl_fire").
##  GUARDS: harness unit/b9rails_unit U1–U4.
const UBGL_CART := "40x46_he"
const UBGL_RPM := 30.0               ## a cap: one 40 mm per 2 s (a single-shot breech can't go faster)
var ubgl_shots := 0                  ## (tests) launches (predicted / authority)
var ubgl_dry := 0                    ## (tests) dry clicks
var _ubgl_t := -1e9
func ubgl_mounted():
	for a in mounted_attachments():
		if a.get("K") is Dictionary and str(a.K.get("type", "")) == "ubgl": return a
	return null
static func ubgl_cart() -> Dictionary:
	return (FirearmMech.load_data().get("cartridges", {}) as Dictionary).get(UBGL_CART, {}).duplicate(true)
## the launcher's muzzle + direction (world): along MY bore (the tube is clamped parallel to it)
func ubgl_shot_pose(u) -> Array:
	return [(u as Node3D).global_transform * (u.UBGL_MUZZLE as Vector3), bore_dir()]
func ubgl_fire() -> bool:
	var u = ubgl_mounted()
	if u == null: return false
	if int(u.rounds) < 1 or _sim_t - _ubgl_t < 60.0 / UBGL_RPM:
		ubgl_dry += 1; u.play_sfx("dry"); press_buzz_gun(0.15); return false
	_ubgl_t = _sim_t
	u.rounds = 0; ubgl_shots += 1
	u.play_sfx("shot"); press_buzz_gun(0.9)
	var sp: Array = ubgl_shot_pose(u)
	if Net.get("firearms") != null and Net.firearms != null: Net.firearms.ubgl_shot(self, sp[0], sp[1])
	return true
## (bots / tests) a round straight into the launcher (the hand path is _ubgl_load_step)
func ubgl_load_direct() -> bool:
	var u = ubgl_mounted()
	if u == null or int(u.rounds) >= 1: return false
	u.rounds = 1; u.play_sfx("load"); return true
var _ubgl_shells: Array = []
var _ubgl_scan := 0.0
var ubgl_loads := 0                  ## (tests)
func _ubgl_load_step(u) -> void:
	if int(u.rounds) >= 1: return
	_ubgl_scan -= get_physics_process_delta_time()
	if _ubgl_scan <= 0.0:
		_ubgl_scan = 1.0
		_ubgl_shells = Props._props.values().filter(func(q): return is_instance_valid(q) and str(q.get_meta("plug_tag", "")) == "grenade_40")
	var at: Vector3 = (u as Node3D).global_transform * (u.UBGL_BREECH as Vector3)
	var into: Vector3 = bore_dir()
	for p in _ubgl_shells:
		if not is_instance_valid(p) or not (p.is_picked_up() or p.get("desktop_held") == true): continue
		if Net.online() and p.owner_peer != Props.my_id(): continue
		if not p.has_method("nose_world"): continue
		var nose: Vector3 = p.nose_world(); var ax: Vector3 = p.axis_world()
		var rel: Vector3 = nose - at
		var along: float = rel.dot(into)
		var off: float = (rel - into * along).length()
		if nose.distance_to(at) > LOAD_R + 0.02 or off > LOAD_OFF or along < -0.02 or ax.dot(into) < LOAD_COS: continue
		u.rounds = 1; ubgl_loads += 1; u.play_sfx("load")
		p.go_home()
		if Net.online(): Net.firearms.act(self, "ubgl_load")
		return
## the launcher's breech (world) — ammo.gd grants a round's load token here too (it has no LoadPort node)
func ubgl_breech_world():
	var u = ubgl_mounted()
	return null if u == null else (u as Node3D).global_transform * (u.UBGL_BREECH as Vector3)

## the assault rifle's built-in red dot steps aside while a rail sight is on (one optic on a rail)
func _builtin_optic_visible(on: bool) -> void:
	for n in ["DotHousing", "DotRing", "DotGlass"]:
		var c := get_node_or_null(n) as Node3D
		if c: c.visible = on

## the sight line's REAR point in my frame: a mounted sight's lens, else my rear iron (sight assist + the cheek weld use it)
func sight_rear() -> Vector3:
	var s = mounted_sight()
	return s.lens_in(self) if s != null and s.has_method("lens_in") else (L.rear as Vector3)

func _build_optic() -> void:
	if str(L.get("optic", "")) in ["red_dot", "scope"]: warm_register()
	match str(L.get("optic", "")):
		"red_dot": _build_red_dot()
		"scope": _build_scope()

func _build_red_dot() -> void:
	var at: Vector3 = L.dot_at
	var hb := MeshInstance3D.new(); hb.name = "DotHousing"
	var bx := BoxMesh.new(); bx.size = Vector3(0.034, 0.008, 0.03); hb.mesh = bx; hb.position = at + Vector3(0, -0.019, 0)
	var hm := StandardMaterial3D.new(); hm.albedo_color = Color(0.07, 0.07, 0.08); hm.roughness = 0.6; hm.metallic = 0.4; bx.material = hm
	add_child(hb)
	var ring := MeshInstance3D.new(); ring.name = "DotRing"
	var tm := TorusMesh.new(); tm.inner_radius = 0.0145; tm.outer_radius = 0.018; tm.rings = 24; tm.ring_segments = 6; tm.material = hm
	ring.mesh = tm; ring.position = at; ring.basis = Basis(Vector3.RIGHT, PI * 0.5); add_child(ring)
	var gl := MeshInstance3D.new(); gl.name = "DotGlass"
	var q := QuadMesh.new(); q.size = Vector2(0.03, 0.03); gl.mesh = q; gl.position = at       # a quad facing +Z (toward the shooter)
	gl.basis = Basis.looking_at(optic_dir_local(at))                                          # (guns9d) its −Z (the dot's line) ZEROED
	var sm := ShaderMaterial.new(); sm.shader = load("res://scripts/red_dot.gdshader")
	sm.set_shader_parameter("dot_rad", DOT_MRAD * 0.001)
	gl.material_override = sm; gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gl); _lens_mat = sm

func _build_scope() -> void:
	var eye_p: Vector3 = L.scope_eye
	var lens := MeshInstance3D.new(); lens.name = "ScopeLens"
	var q := QuadMesh.new(); q.size = Vector2.ONE * float(L.scope_r) * 2.0; lens.mesh = q; lens.position = eye_p + Vector3(0, 0, 0.001)
	var sm := ShaderMaterial.new(); sm.shader = load("res://scripts/scope_lens.gdshader")
	sm.set_shader_parameter("fov_tan", tan(deg_to_rad(scope_cam_fov()) * 0.5))
	# (7A) the per-eye lens: its apparent half-angle + the eye-box numbers (RifleHold's, so the CPU gate and the glass agree)
	sm.set_shader_parameter("app_tan", float(L.scope_r) / scope_relief()); sm.set_shader_parameter("relief", scope_relief())
	sm.set_shader_parameter("box_clear", RifleHold.BOX_CLEAR); sm.set_shader_parameter("box_black", RifleHold.BOX_BLACK)
	sm.set_shader_parameter("relief_tol", RifleHold.RELIEF_TOL)
	sm.set_shader_parameter("per_eye", OS.get_environment("IRIS_SCOPE_PER_EYE") != "0")
	lens.material_override = sm; lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lens); _lens_mat = sm
	if DisplayServer.get_name() == "headless": return             # (headless: the gating still runs + counts; nothing renders)
	scope_vp = SubViewport.new(); scope_vp.name = "ScopeView"; scope_vp.size = Vector2i(SCOPE_RES, SCOPE_RES)
	scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	scope_vp.use_xr = false
	scope_cam = Camera3D.new(); scope_cam.fov = scope_cam_fov(); scope_cam.far = RifleHold.SCOPE_FAR_M; scope_cam.near = 1.0   # (near 1 m: it never sees its own barrel + front sight — in-engine still)
	scope_vp.add_child(scope_cam); add_child(scope_vp)
	_scope_sync()
	sm.set_shader_parameter("view", scope_vp.get_texture())

## (scopefix-1114) the scope view follows the MAIN view: its MSAA (else every material through it builds its own pipeline — the
## first-look hitch) + the main camera's cull mask minus my own body (RifleHold.scope_msaa / scope_cull). Called at every render.
func _scope_sync() -> void:
	if scope_vp == null or not is_inside_tree(): return
	var root := get_tree().root
	var want := RifleHold.scope_msaa(int(root.msaa_3d)) as Viewport.MSAA
	if scope_vp.msaa_3d != want: scope_vp.msaa_3d = want
	var mc := root.get_camera_3d()
	if mc and scope_cam:
		var m := RifleHold.scope_cull(mc.cull_mask)
		if scope_cam.cull_mask != m: scope_cam.cull_mask = m

## (scopefix-1114) the scope view + both glass shaders WARM under the loading cover (FxWarm — fx_warm.gd, on main since fix5a): the
## first look through a scope or a red dot built its pipelines that frame (tower 3060: 3 for the dot, 12–28 for the scope).
## The maker draws a 512² scope view (the main view's MSAA, out along the main camera) + a lens + a dot glass; FxWarm keeps the
## materials. Looked up by path, not by class: a branch without fx_warm.gd still compiles (then there is nothing to warm with).
static var _warm_done := false
static func warm_register() -> void:
	if _warm_done or DisplayServer.get_name() == "headless": return
	_warm_done = true
	if not ResourceLoader.exists("res://scripts/fx_warm.gd"): return
	var fw = load("res://scripts/fx_warm.gd")
	if fw and fw.has_method("register"): fw.register("gun_optics", warm_node)

## one scope view + one scope lens + one red-dot glass, as a FxWarm look (unparented; FxWarm places it in front of the camera)
static func warm_node() -> Node3D:
	var n := Node3D.new(); n.name = "GunOpticsWarm"
	var ml := Engine.get_main_loop()
	var root: Window = (ml as SceneTree).root if ml is SceneTree else null
	var vp := SubViewport.new(); vp.name = "ScopeViewWarm"; vp.size = Vector2i(SCOPE_RES, SCOPE_RES); vp.use_xr = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam := Camera3D.new(); cam.fov = 6.5; cam.far = RifleHold.SCOPE_FAR_M; cam.near = 1.0
	if root:
		vp.msaa_3d = RifleHold.scope_msaa(int(root.msaa_3d)) as Viewport.MSAA
		var mc := root.get_camera_3d()
		if mc:
			cam.transform = mc.global_transform              # (a Camera3D under a SubViewport: its local transform IS its global one)
			cam.cull_mask = RifleHold.scope_cull(mc.cull_mask)
	vp.add_child(cam); n.add_child(vp)
	var lens := MeshInstance3D.new(); lens.name = "Lens"
	var q := QuadMesh.new(); q.size = Vector2.ONE * 0.004; lens.mesh = q   # (tiny: a late warm draws it for 1 s in view)
	var lm := ShaderMaterial.new(); lm.shader = load("res://scripts/scope_lens.gdshader")
	lm.set_shader_parameter("fov_tan", tan(deg_to_rad(6.5) * 0.5)); lm.set_shader_parameter("live", true); lm.set_shader_parameter("shadow", 0.0)
	lm.set_shader_parameter("view", vp.get_texture())
	lens.material_override = lm; lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; n.add_child(lens)
	var dot := MeshInstance3D.new(); dot.name = "DotGlass"
	var dq := QuadMesh.new(); dq.size = Vector2.ONE * 0.004; dot.mesh = dq; dot.position = Vector3(0.006, 0, 0)
	var dm := ShaderMaterial.new(); dm.shader = load("res://scripts/red_dot.gdshader")
	dm.set_shader_parameter("dot_rad", DOT_MRAD * 0.001)
	dot.material_override = dm; dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; n.add_child(dot)
	var sg := MeshInstance3D.new(); sg.name = "SightGlass"                  # (s7b-1116) the rail sights' reticle glass (gun_sight.gd)
	var sq := QuadMesh.new(); sq.size = Vector2.ONE * 0.004; sg.mesh = sq; sg.position = Vector3(-0.006, 0, 0)
	var smm := ShaderMaterial.new(); smm.shader = load("res://scripts/sight_reticle.gdshader")
	sg.material_override = smm; sg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; n.add_child(sg)
	return n

## (7A) DESKTOP SCOPE (player_flat.set_desk_scope, right-click): the picture is wanted whatever the eye — the flat player sees it full
## screen, not through the lens
var desk_scoped := false
func set_desk_scope(on: bool) -> void: desk_scoped = on and desktop_held

## every frame: does anyone look through me? render (every 2nd frame) or reproject the stale picture
func _scope_tick() -> void:
	if desk_scoped and not desktop_held: desk_scoped = false
	var hd = _head()
	var obj: Vector3 = global_transform * (L.scope_obj as Vector3)
	var fwd: Vector3 = (global_basis * Vector3.FORWARD).normalized()
	# (7A) the gate + the CPU shadow from the DOMINANT EYE (test eye_source → that point), never the head centre; the lens shader
	# does the real per-eye box for each view
	var ep = null
	if hd is Transform3D: ep = eye_source.call() if eye_source.is_valid() else (dom_eye(hd) if is_inside_tree() else (hd as Transform3D).origin)
	var live: bool = desk_scoped or (ep is Vector3 and RifleHold.scope_live(ep, -(hd as Transform3D).basis.z, global_transform * (L.scope_eye as Vector3), fwd))
	if desk_scoped: scope_shadow = 0.0
	elif ep is Vector3:
		scope_shadow = RifleHold.eye_box_shadow_7a(ep, global_transform * (L.scope_eye as Vector3), -fwd, scope_relief())
		if _lens_mat: _lens_mat.set_shader_parameter("shadow", scope_shadow)
	if not live:
		scope_idle_frames += 1
		if scope_vp: scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _lens_mat: _lens_mat.set_shader_parameter("live", false)
		return
	scope_live_frames += 1
	if _lens_mat: _lens_mat.set_shader_parameter("live", true)
	if desk_scoped or RifleHold.scope_render_now(_scope_k, SCOPE_SKIP):   # (7A) full screen on desktop: every frame (no lens to reproject on)
		scope_renders += 1; _scope_basis = global_basis.orthonormalized()
		if scope_cam: scope_cam.global_transform = Transform3D(_scope_basis * Basis.looking_at(optic_dir_local(L.scope_obj as Vector3)), obj)   # (guns9d) zeroed
		if scope_vp: _scope_sync(); scope_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_scope_k += 1
	if _lens_mat: _lens_mat.set_shader_parameter("delta", RifleHold.scope_delta(_scope_basis, global_basis))

# ---------- the tick ----------
func _physics_process(delta: float) -> void:
	_case_sfx_tick(delta)                                          # (fix7c C6) case floor sound without contact_monitor
	super._physics_process(delta)
	if not is_physics_processing(): set_physics_process(true)
	_sim_t += delta
	var c = _xr_hand()
	if mech.is_energy():                                       # (x7a) the cell refills; a held trigger charges
		if mech.regen(delta) > 0 and mech.mag_rounds >= mech.capacity(): _play("cell_full")   # (a7b-1116) the cell is FULL again: a quiet latch click
		if mech.charge_s() > 0.0 and _trig_val > FirearmMech.TRIG_ON and not _charge_spent and mech.mag_rounds > 0: charge_t += delta
	if mech.charge_s() > 0.0: _charge_feel(delta, c)
	var tc = trigger_hand()                                         # (guns8d) only a hand ON the trigger grip fires (fore-end only: carried)
	if tc: trigger(tc.get_float("trigger"))
	elif c: trigger(0.0)
	elif _trig_val > FirearmMech.TRIG_ON and (mech.auto_fire() or (mech.charge_s() > 0.0 and not _charge_spent)): trigger(_trig_val)   # (rifle6b) a held trigger (desktop mouse / bot) keeps a full-auto gun firing (x7a: and finishes a charge)
	_buttons_step(c, delta)
	if _presser: _presser.set_on(is_picked_up())                  # (guns8d) a gun in a hand presses buttons with its barrel
	_support_step()
	if not rails.is_empty(): _att_switch_step()                    # (fix9cguns) the support hand's B/Y: laser / light on-off (+ its trigger: an M203)
	if load_port and (is_picked_up() or desktop_held): _shell_port_step()   # (a gun in someone's hands — not every shotgun on every rack, every tick)
	elif load_port and not _shell_ex.is_empty():   # (bp_rig_1116 #3) let go with a shell near the port ⇒ drop every exception, or that shell passes through me forever
		RidEx.drop_all(_shell_ex, get_rid())         # (gfenergy-1124) a FREED round's side is gone — only mine is removed (Zeke's first engine error)
	# (fix9b-1126) the 40 mm step sat BETWEEN the port step and its `elif` (b9rails2 6b583e47) ⇒ the let-go cleanup became the else of
	# "has rails + held": every rail-less gun IN A HAND dropped its shell exceptions every tick (a round near the revolver/pump/Henry port
	# collided with the gun instead of passing in: gfenergy R1 "excepted while near false"). Its own `if`, after. Guard: harness
	# unit/gfenergy_unit.gd R1 + R3 (held, near ⇒ still excepted N ticks later, every load_port gun).
	if not rails.is_empty() and (is_picked_up() or desktop_held):         # (b9rails2) a 40 mm on my under rail loads at its breech
		var ub = ubgl_mounted()
		if ub != null: _ubgl_load_step(ub)
	if not _shell_ex.is_empty(): RidEx.purge(_shell_ex, get_rid())   # (gfenergy-1124) a round/loader that LOADED was freed while excepted
	_slide_step()
	_close_step(delta)                                             # (guns8e) slap / flick shut; the HK slap
	if _rise_t0 >= 0.0:
		var dt := _sim_t - _rise_t0; var rise := _elev() - _rise_el0
		if dt <= 0.4: rise_peak_deg = maxf(rise_peak_deg, rise)
		if dt >= 0.45: rise_back_deg = rise; _rise_t0 = -1.0

func _process(delta: float) -> void:
	if L.get("optic", "") == "scope" and (is_picked_up() or desktop_held or head_source.is_valid()): _scope_tick()
	elif scope_vp and scope_vp.render_target_update_mode != SubViewport.UPDATE_DISABLED: scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# the slide: the hand's value, or the self-cycle after a shot (back and home inside one cycle interval)
	var s: float = mech.slide
	if _cycle >= 0.0:
		_cycle += delta / maxf(mech.interval() * 0.8, 0.02)
		s = maxf(s, 1.0 - absf(_cycle * 2.0 - 1.0))
		if _cycle >= 1.0: _cycle = -1.0
	if mech.is_revolver():
		_cyl_look(delta)                                         # (x7a) the cylinder turns + swings; its rounds show per chamber
		# (fix9cguns, Zeke VR 11-26 14:06 "the shells won't fall out" ⇒ the speed loader was unusable) an OPEN cylinder tipped muzzle-UP (> TIP_UP_Y)
		# in the holder's hands: gravity slides the cases out the back — the ejector rod's path (cyl_eject: sounds, cases, the server's word).
		# (9HF-8/9HF-32) NESTED: as a sibling `if` it took the `elif` below, so the slide pose overwrote the crane swing / barrel drop every frame
		if mech.cyl_open and not L.has("hinge") and (is_picked_up() or desktop_held) and bore_dir().y > TIP_UP_Y \
				and mech.cyl.any(func(c): return int(c) != FirearmMech.Chamber.NONE): cyl_eject()
	elif _slide_node: _slide_node.transform = part_local_xf(s)   # slide / charging handle / turn bolt / lever (ONE formula: part_local_xf)
	grips_follow(s)
	if _hammer: _hammer.basis = _hammer_rest * Basis(Vector3.RIGHT, deg_to_rad(-55.0) if mech.hammer_cocked or s > 0.3 else 0.0)
	if _trigger_node: _trigger_node.basis = trigger_basis(_trigger_rest, _trig_axis, _trig_val)
	if mag != null and is_instance_valid(mag) and mag.has_method("show_rounds"): mag.show_rounds(mech.mag_rounds)
	if not mech.is_revolver(): _chamber_look(s)
	if mech.is_energy(): _readout_tick()
	if _flash:
		_flash_t -= delta                                         # (bl7a) a DECAYING flash (quadratic over GunFx.LIGHT_S), not an on/off box
		var lf: float = GunFx.light_frac(GunFx.LIGHT_S - _flash_t) if _flash_t > 0.0 else 0.0
		_flash.visible = lf > 0.0
		if lf > 0.0: _flash.light_energy = _flash_peak * lf
	barrel_heat = GunFx.heat_cool(barrel_heat, delta)              # (bl7a) the barrel cools; the wisp / glow shows while it is hot
	if _barrel:
		var on := GunFx.wisp_on(barrel_heat)
		if _barrel.emitting != on: _barrel.emitting = on

# ---------- (g7a-1115) BRASS CHECK + THE VISIBLE FEED ----------
## Zeke 11-15 22:32 (service pistol): "brass check works + round visible in mag, but NO visible round going mag→chamber on slide-forward"
## — every gun. BONELAB (research/bonelab_bullets_guns_2026-11-15.md §3.4): a partial pull only MOVES the slide (eject/feed happen at
## 100 % / 0 %, firearm_mech.gd 0.99 / 0.01 — unchanged), and the chambered round's art stays in the chamber, so a press-check SHOWS it.
## One ChamberRound mesh (the gun's own cartridge / shell):
##   · BRASS CHECK: a round (live or spent) in the chamber and the slide/bolt/pump open ≥ BRASS_SHOW ⇒ it shows, in the chamber;
##   · FEED: after a full stroke back, with a round to feed and the chamber empty, the top round RIDES from the mag lips (shotgun:
##     the lifter under the chamber) to the chamber as the slide comes forward — position = lerp(feed_from, chamber, 1 − slide);
##   · closed (slide < BRASS_SHOW, no feed in progress) ⇒ hidden (it's under the slide).
const BRASS_SHOW := 0.3
var _chamber_mi: MeshInstance3D = null
var _round_b := Basis()
var chamber_shown := ""              ## (tests) "" | "chamber" | "feed" — what the ChamberRound showed this frame
var feed_frac := 0.0                 ## (tests) 0 at the mag lips … 1 in the chamber
func chamber_point() -> Vector3:
	var pt: Vector3 = L.port; var mz: Vector3 = L.muzzle
	return Vector3(mz.x, pt.y - 0.004, pt.z)
func feed_from_point() -> Vector3:
	if bool(L.magwell): return mag_dock_local() * Vector3(0.0, float(L.get("mag_top", MAG_TOP)), 0.0)
	var c := chamber_point(); return Vector3(c.x, c.y - 0.03, c.z + 0.01)      # (pump) the lifter, under the chamber

func _build_chamber_round(rb: Basis) -> void:
	if _round_mesh == null: return
	_round_b = rb
	_chamber_mi = MeshInstance3D.new(); _chamber_mi.name = "ChamberRound"; _chamber_mi.mesh = _round_mesh
	_chamber_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _chamber_mi.visible = false
	if bool(L.get("paint", gun_id == "service_pistol")): _chamber_mi.material_override = material()
	add_child(_chamber_mi)

## what the chamber shows at slide value s (pure: tests call it with any state) → ["" | "chamber" | "feed", frac]
static func chamber_view(s: float, chamber: int, was_back: bool, mag_in: bool, mag_rounds: int, locked: bool) -> Array:
	if was_back and not locked and chamber == FirearmMech.Chamber.NONE and mag_in and mag_rounds > 0 and s < FirearmMech.SLIDE_BACK:
		return ["feed", clampf(1.0 - s, 0.0, 1.0)]
	if chamber != FirearmMech.Chamber.NONE and s >= BRASS_SHOW: return ["chamber", 1.0]
	return ["", 0.0]

func _chamber_look(s: float) -> void:
	var v: Array = chamber_view(s, mech.chamber, mech._was_back, mech.mag_in, mech.mag_rounds, mech.locked)
	chamber_shown = v[0]; feed_frac = v[1]
	if _chamber_mi == null: return
	if chamber_shown == "":
		if _chamber_mi.visible: _chamber_mi.visible = false
		return
	var at: Vector3 = feed_from_point().lerp(chamber_point(), feed_frac)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(18.0) * (1.0 - feed_frac)) if chamber_shown == "feed" else Basis()   # nose up off the lips
	var b: Basis = tilt * _round_b
	var c: Vector3 = _round_mesh.get_aabb().get_center()
	_chamber_mi.transform = Transform3D(b, at - b * c)
	_chamber_mi.visible = true

# ---------- (g7a-1115) the trigger blade's pivot ----------
## Zeke 11-15: "the trigger rotates sideways". It turned about its OWN local X (`rest * Basis(RIGHT, a)`), and the GLB's Trigger node is
## rotated, so that axis was not the gun's side axis on any gun. Now it turns about the GUN's +X, expressed in the trigger's parent
## frame, applied on the LEFT of the rest basis (a parent-frame rotation). A pull of v (0..1) = TRIGGER_DEG × v, the blade's lower
## part going BACK (+Z, toward the shooter: the muzzle is −Z) — a rotation about +X by a NEGATIVE angle. Every gun (one function).
const TRIGGER_DEG := 12.0
static func trigger_axis_in_parent(gun: Node3D, trig: Node3D) -> Vector3:
	var b := Basis()                                  # the parent's basis in the GUN's frame (walk up to the gun; no globals needed)
	var n: Node = trig.get_parent()
	while n != null and n != gun:
		if n is Node3D: b = (n as Node3D).basis * b
		n = n.get_parent()
	return (b.orthonormalized().inverse() * Vector3.RIGHT).normalized()

static func trigger_basis(rest: Basis, axis_p: Vector3, v: float) -> Basis:
	return Basis(axis_p.normalized(), -deg_to_rad(TRIGGER_DEG * clampf(v, 0.0, 1.0))) * rest

# ---------- cases + fx ----------
## (g7a-1115) EJECTED CASES — BONELAB §2.2 (research/bonelab_bullets_guns_2026-11-15.md row 9): a capsule + a box (it can't roll like a
## ball — was a 1×2×1 cm box for every gun, the shotgun's 7 cm hull too), linear drag 0.3 / angular 0.7, out of the port at the port's
## own velocity + 2 m/s × U(0.75, 1.25) up-right-back, spinning end over end; a POOL of 16 per gun type, the oldest reused
## (was RigidBody3D.new() + a 4 s timer per shot). Case sizes per cartridge [r, length] (real dims: 9×19 mm, 12 ga hull, 5.56×45, 7.62×54R).
const CASE_DIMS := {"service_pistol": [0.0050, 0.019], "pump_shotgun": [0.0105, 0.070], "assault_rifle": [0.0048, 0.045], "bolt_sniper": [0.0060, 0.054],
	"smg": [0.0050, 0.019], "revolver": [0.0048, 0.029],
	"mp5": [0.0050, 0.019], "ak47": [0.0057, 0.039], "desert_eagle": [0.0058, 0.033],
	"henry_lever": [0.0048, 0.029], "double_barrel": [0.0105, 0.070], "grenade_launcher": [0.02, 0.10],
	"m16a4": [0.0048, 0.045]}   # (fix9b-1126) 5.56×45 NATO (Ø9.6 × 44.7 mm), as the AR — the M16A4 (b9rails) never got one (g7a GD1)   # (gn7a) .38 case; 12 ga hull; the 40 mm case   # (gn7a-1116) 9×19; 7.62×39 (Ø11.3 × 38.7 mm); .44 Magnum (Ø11.6 × 32.6 mm)   # (x7a) 9×19 mm; .38 Special case Ø9.6 × 29 mm (a rimmed straight case)
const CASE_POOL := 16
static var _case_pool := {}          ## gun_id -> [RigidBody3D] (≤ CASE_POOL)
static var _case_k := {}
var cases_ejected := 0               ## (tests)
static func case_body(r: float, ln: float, kg: float) -> RigidBody3D:
	var b := RigidBody3D.new(); b.mass = kg; b.name = "Case"
	b.collision_layer = 0; b.collision_mask = Layers.WORLD
	var cs := CollisionShape3D.new(); var cp := CapsuleShape3D.new(); cp.radius = r; cp.height = maxf(ln, r * 2.0 + 0.001)
	cs.shape = cp; cs.basis = Basis(Vector3.RIGHT, -PI * 0.5); b.add_child(cs)          # along −Z (the bore), like the round
	var rs: Array = load("res://scripts/firearm_shell.gd").rim_shape(r, ln)
	var bc := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = rs[0]; bc.shape = bx
	bc.basis = cs.basis; bc.position = cs.basis * Vector3(0, rs[1], 0); b.add_child(bc)
	b.linear_damp = 0.3; b.angular_damp = 0.7
	b.continuous_cd = true
	return b

func _eject_case(live: bool) -> void:
	cases_ejected += 1
	if DisplayServer.get_name() == "headless" or _round_mesh == null or Net.world == null: return
	var dims: Array = CASE_DIMS.get(gun_id, [0.005, 0.02])
	var pool: Array = _case_pool.get(gun_id, [])
	pool = pool.filter(func(q): return is_instance_valid(q))
	var b: RigidBody3D
	if pool.size() < CASE_POOL:
		b = case_body(float(dims[0]), float(dims[1]), 0.012 if live else 0.005)
		var mi := MeshInstance3D.new(); mi.mesh = _round_mesh; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var c: Vector3 = _round_mesh.get_aabb().get_center()
		mi.transform = Transform3D(_round_b, -(_round_b * c)); b.add_child(mi)
		b.add_to_group("decor")
		Net.world.add_child(b); pool.append(b)
	else:
		var k: int = int(_case_k.get(gun_id, 0)); _case_k[gun_id] = k + 1
		b = pool[k % pool.size()]; b.mass = 0.012 if live else 0.005
	_case_pool[gun_id] = pool
	var port: Vector3 = L.port
	b.global_transform = Transform3D(global_basis, global_transform * port)
	var st := PhysicsServer3D.body_get_direct_state(get_rid())
	var pv: Vector3 = st.get_velocity_at_local_position(global_transform * port - global_position) if st else linear_velocity
	b.linear_velocity = PhysSafe.vel(pv + (global_basis * Vector3(1.0, 0.6, 0.2)).normalized() * 2.0 * randf_range(0.75, 1.25), "firearm.gd:_eject_case")   # [§2.2] 2 m/s × 0.75–1.25
	b.angular_velocity = PhysSafe.vel(global_basis.y * randf_range(-25.0, 25.0) + global_basis.x * randf_range(10.0, 20.0), "firearm.gd:_eject_case")   # end over end
	b.sleeping = false
	var cf := case_sound(randi())                                   # (d7b-sounds-1115, on 7A's POOLED cases — i7bc) the brass / hull hits the floor ONCE,
	if cf != "":                                                    # at its first touch after each eject: one player per pooled case, re-armed
		var a: AudioStreamPlayer3D = b.get_node_or_null("CaseSfx")
		if a == null:
			var sp: Array = sfx_spec(L).case
			a = AudioStreamPlayer3D.new(); a.name = "CaseSfx"; a.bus = SfxDuck.loud_bus()
			a.volume_db = sp[2]; a.unit_size = sp[3]; a.max_distance = sp[4]; b.add_child(a)
			# (fix7c C6) NO contact_monitor (boot_clean C6, godot#95512: export error spam) — the first floor hit is read from the
			# case's own motion in _case_sfx_tick (a fall that stops / bounces), the way Impacts hears every prop
		a.stream = load(cf); a.pitch_scale = randf_range(0.92, 1.08); b.set_meta("case_armed", true)
		b.set_meta("case_vy", b.linear_velocity.y); b.set_meta("case_t", 0.0)

## (fix7c C6) the case sound at the FIRST floor contact after each eject, without contact_monitor: an armed pooled case that was
## FALLING (vy < −CASE_HIT_VY) and whose fall stopped or reversed this tick has hit something ⇒ play once, disarm. Disarms after
## CASE_SFX_S if it never landed (fell out of the world / caught on something soft).
const CASE_HIT_VY := 0.6
const CASE_SFX_S := 3.0
static func case_hit(prev_vy: float, vy: float) -> bool: return prev_vy < -CASE_HIT_VY and vy > prev_vy * 0.4
func _case_sfx_tick(delta: float) -> void:
	for b in _case_pool.get(gun_id, []):
		if not is_instance_valid(b) or not b.get_meta("case_armed", false): continue
		var vy: float = (b as RigidBody3D).linear_velocity.y
		var t: float = float(b.get_meta("case_t", 0.0)) + delta
		if case_hit(float(b.get_meta("case_vy", 0.0)), vy) or t > CASE_SFX_S:
			b.set_meta("case_armed", false)
			var a = b.get_node_or_null("CaseSfx")
			if a and t <= CASE_SFX_S: a.play()
		else: b.set_meta("case_t", t)
		b.set_meta("case_vy", vy)

## (bl7a) a full-size flare + double heat: shotgun / rifles / energy long guns (BONELAB's shotgun flare); the handguns + SMG are small
const SMALL_FLASH := ["service_pistol", "smg", "revolver", "laser_pistol", "mp5", "desert_eagle", "pulse_pistol"]   # (int7a: w12 LP-1 + gn7a MP5 / Desert Eagle / pulse pistol are handguns or an SMG ⇒ small flare + single heat)
func big_flash() -> bool: return not SMALL_FLASH.has(gun_id)

## (bl7a) a shot: the light restarts its decay, the barrel heats (a shotgun / rifle shot heats it twice as much)
func _shot_fx_state() -> void:
	_flash_t = GunFx.LIGHT_S
	barrel_heat = GunFx.heat_after_shot(barrel_heat, big_flash())

func _build_fx() -> void:
	if DisplayServer.get_name() == "headless": return
	_flash_peak = 2.5 if gun_id == "service_pistol" else 4.0
	_flash = OmniLight3D.new(); _flash.light_color = Color(1.0, 0.75, 0.4); _flash.light_energy = _flash_peak; _flash.omni_range = 4.0   # [§2.1] BONELAB: a 4 m point light
	_flash.position = L.muzzle; _flash.visible = false; _flash.shadow_enabled = false; add_child(_flash)
	_barrel = GunFx.barrel_fx(L.has("beam"), L.get("beam", Color.WHITE)); _barrel.position = L.muzzle; add_child(_barrel)   # (bl7a) wisp / glow
	GunFx.register_warm()                                     # (bl7a) every shot look warm under the loading cover (once per session)
	var X: Dictionary = L.sfx
	for nm in X.shots: _shot_streams.append(load(sfx_path(str(nm))))
	if str(X.get("synth", "")) == "pew": _shot_streams.append(load("res://scripts/laser_gun.gd")._pew_stream())   # (x7a) a synth shot (no LAYOUT gun uses it since sn7a-1116 — real files)
	if L.has("beam"): _flash.light_color = L.beam
	if mech.charge_s() > 0.0:                                 # (x7a) the CHARGE hum: the laser's hiss, rising in pitch as the rails/coils fill
		_charge_snd = AudioStreamPlayer3D.new(); _charge_snd.name = "ChargeHum"
		_charge_snd.stream = load(sfx_path(str(X.charge))) if str(X.get("charge", "")) != "" else load("res://scripts/laser_gun.gd")._hiss_stream()   # (sn7a-1116) a real charge-up
		_charge_snd.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"; _charge_snd.volume_db = -10.0; _charge_snd.unit_size = 1.5; _charge_snd.max_distance = 15.0
		_charge_snd.position = L.muzzle * 0.5; add_child(_charge_snd)
	var spec := sfx_spec(L)                                   # (i7bc) ONE spec: d7b-sounds' sfx_spec + 7A's tail / cell_full / layers
	for ev in spec:
		var sp: Array = spec[ev]
		if ev == "case": continue                 # (7B) the case's sound rides on the case itself (_eject_case)
		var a := AudioStreamPlayer3D.new(); a.bus = SfxDuck.loud_bus()   # (d7b-rest-1115) guns are LOUD: they duck the music, speech ducks them
		if sp[0] != "": a.stream = load(sfx_path(str(sp[0])))
		a.position = sp[1]; a.volume_db = sp[2]; a.unit_size = sp[3]; a.max_distance = sp[4]; a.max_db = sp[5]
		add_child(a); _snd[ev] = a

## (mp5snd-1127, Zeke VR 11-26 + 11-27 "I just hear the gun CLICKING"): a player's max_db caps volume_db + its distance gain (Godot's
## _get_attenuation_db; default +3) ⇒ within ~0.7 m EVERY gun sound hit +3 and the levels below meant nothing up close: the MP5's
## report played under its own bolt click. Each cap sits NEAR_DB over its own level, so the mix below holds at the ear. Guard: gun_keep R1b.
const NEAR_DB := 3.0
## (7B) every sound event of a gun layout → [file, local position, volume_db, unit_size, max_distance, max_db] ("shot": file "" —
## its streams rotate; "case": file = the FIRST of its list). Only events the gun has. LEVELS: nothing above the shot (0 dB
## + shot_db): actions −4…−8 dB, the brass −14 dB. (tests read this; _build_fx builds its players from it)
static func sfx_spec(lay: Dictionary) -> Dictionary:
	var X: Dictionary = lay.sfx
	var lp: Vector3 = lay.get("load_port", lay.get("mag_seat", MAG_SEAT))
	var sl: Vector3 = lay.slide
	var all := {"shot": ["", lay.muzzle, float(lay.get("shot_db", 0.0)), 6.0, 120.0], "dry": [X.get("dry", ""), Vector3.ZERO, -6.0, 1.0, 8.0],
		"rack": [X.get("rack", ""), sl, -4.0, 1.0, 10.0], "chamber": [X.get("chamber", ""), sl, -6.0, 1.0, 10.0],
		"cycle": [X.get("chamber", ""), sl, -14.0, 1.0, 10.0],   # (mp5snd-1127, Zeke 11-27 "actual BANGS … louder than the clicks by a wide margin") the bolt the SHOT cycles: well under the report (gun_keep R1b)
		"hand_home": [X.get("hand_home", ""), sl, -5.0, 1.0, 10.0], "rack+": [X.get("rack+", ""), sl, -7.0, 1.0, 10.0],
		"chamber+": [X.get("chamber+", ""), sl, -7.0, 1.0, 10.0], "lock": [X.get("lock", ""), sl, -5.0, 1.0, 10.0],
		"release": [X.get("release", ""), sl, -5.0, 1.0, 10.0],
		"sling": [X.get("sling", SLING_SFX if not bool(lay.get("energy", false)) else ""), sl, -8.0, 1.0, 6.0],   # (gfmisc) the slingshot's off-the-catch click
		"mag_in": [X.get("mag_in", ""), lp, -4.0, 1.0, 10.0], "mag_out": [X.get("mag_out", ""), lp, -4.0, 1.0, 10.0],
		"load": [X.get("load", ""), lp, -4.0, 1.0, 10.0], "selector": [X.get("selector", ""), Vector3.ZERO, -8.0, 1.0, 6.0],
		"case": [(X.get("case", []) as Array)[0] if not (X.get("case", []) as Array).is_empty() else "", lay.port, -14.0, 0.6, 8.0],
		"tail": [X.get("tail", ""), lay.muzzle, float(lay.get("shot_db", 0.0)) + TAIL_DB, 6.0, 120.0],   # (sn7a-1116) the shot's room tail, under the shot
		"cell_in": [CELL_IN_SFX if bool(lay.get("energy", false)) else "", lay.get("cell_well", Transform3D()).origin if lay.get("cell_well") is Transform3D else Vector3.ZERO, -4.0, 1.0, 10.0],   # (guns8e2) a cell SEATS (the mag_in class)
		"cell_full": [cell_full_sfx(lay), lay.get("readout", Transform3D()).origin if lay.get("readout") is Transform3D else Vector3.ZERO, -10.0, 0.8, 6.0]}   # (a7b-1116) a built-in cell full again
	var out := {}
	for ev in all:
		var sp: Array = all[ev]
		if ev != "shot" and str(sp[0]) == "": continue
		sp[0] = sfx_path(sp[0]) if ev != "shot" else ""
		out[ev] = sp + [float(sp[2]) + NEAR_DB]
	return out

func _has_sfx(ev: String) -> bool: return str((L.sfx as Dictionary).get(ev, "")) != "" if L else false

## (7B) the case-drop file for a case: one of the gun's "case" list (k = any int; tests pass it, the game a random one)
func case_sound(k: int) -> String:
	var cs: Array = (L.sfx as Dictionary).get("case", []) if L else []
	return "" if cs.is_empty() else sfx_path(cs[posmod(k, cs.size())])

var sfx_log: Array = []                ## (tests; d7b 0f6043c's name) the last 32 sound events asked for — headless too (no players there)
var sfx_n := {}                        ## (tests, break9d) every sound event asked for, counted (the log above rolls over)
## (d7b 0f6043c + 89b1068, ported by sn7a-1116) an event plays its LAYER first when the LAYOUT names one (ev + "+"): the pump's
## "rack" (back stroke) → rack+ = the receiver shuck's BACK half; "chamber" (home) → chamber+ = its FORWARD half. Never the other half.
static func play_events(lay: Dictionary, ev: String) -> Array:
	return ([ev + "+"] if str((lay.get("sfx", {}) as Dictionary).get(ev + "+", "")) != "" else []) + [ev]
func _play(ev: String) -> void:
	sfx_log.append(ev); if sfx_log.size() > 32: sfx_log.pop_front()
	sfx_n[ev] = int(sfx_n.get(ev, 0)) + 1
	if not ev.ends_with("+") and str((L.sfx as Dictionary).get(ev + "+", "")) != "": _play(ev + "+")    # (d7b 89b1068) its layer, read from the layout
	var a: AudioStreamPlayer3D = _snd.get(ev)
	if a == null: return
	if ev == "shot" and not _shot_streams.is_empty():
		a.stream = _shot_streams[_shot_k % _shot_streams.size()]; _shot_k += 1
		a.pitch_scale = randf_range(0.97, 1.03) * float((L.sfx as Dictionary).get("shot_pitch", 1.0))
		var tl: AudioStreamPlayer3D = _snd.get("tail")
		if tl: tl.pitch_scale = a.pitch_scale; tl.play()   # (sn7a) restarts per shot: an auto string rings out after its LAST round
	a.play()

## (a7b-1116, list: 7B) A BUILT-IN ENERGY CELL REFILLED: the x7a energy guns have no swappable cell (magwell false, the cell regens in
## place — firearm_mech.gd regen), so the 7B "cell clicks in" event lands on the moment the regen reaches FULL: a short quiet latch
## (real_7b/energy_cell_ready) at the readout. Every peer runs its own copy's regen, so every peer hears it — nothing on the wire.
## Every energy gun gets it unless its LAYOUT sfx names its own "cell_full" ("" = none).
const CELL_FULL_SFX := "real_7b/energy_cell_ready"
static func cell_full_sfx(lay: Dictionary) -> String:
	if not bool(lay.get("energy", false)): return ""
	return str((lay.get("sfx", {}) as Dictionary).get("cell_full", CELL_FULL_SFX))

## (sn7a-1116) a LAYOUT sfx name → its file: a bare name is in assets/sfx/guns/, "folder/name" is under assets/sfx/ (real_1116/…)
const TAIL_DB := -10.0               ## (sn7a-1116) the tail sits this far under the gun's own shot
## (i7bc) …and a full res:// path is kept as-is (d7b-sounds' R7 entries), "" stays "" — ONE resolver for both branches' tables
static func sfx_path(nm) -> String:
	var n := str(nm)
	if n == "" or n.begins_with("res://"): return n
	return ("res://assets/sfx/" + n if n.contains("/") else "res://assets/sfx/guns/" + n) + ".ogg"

## (tests) everything about me
func state() -> Dictionary:
	var st := _state_core()
	var th = trigger_hand()                                            # (guns8d) roles by grip: is a hand ON the trigger grip (XR)?
	st["trigger_hand"] = str(th.tracker) if th else ""; st["cover_grips"] = cover_grips; st["roles_swapped"] = roles_swapped
	if not rails.is_empty():                                           # (b9rails) my rails + what's clamped on each (tests / the bot)
		var rl: Array = []
		for r in rails:
			var rg: Transform3D = (r as Node3D).global_transform
			rl.append({"name": str(r.name), "slot": str(r.slot), "seated": str(r.seated.prop_id) if r.seated != null and is_instance_valid(r.seated) else "", "z": snappedf(r.seated_z(), 0.0001) if r.seated != null else null,
				"o": [rg.origin.x, rg.origin.y, rg.origin.z], "n": [rg.basis.y.x, rg.basis.y.y, rg.basis.y.z], "fwd": [-rg.basis.z.x, -rg.basis.z.y, -rg.basis.z.z],
				"seat_err": seat_err(r), "on": bool(r.seated.get("on")) if r.seated != null and is_instance_valid(r.seated) else null})
		st["rails"] = rl; st["att_switches"] = att_switches; st["burst_n"] = mech.burst_n
	var sn := {}                                                       # (revgrip-1122) the drawn palm per hand, MY frame (x + = my right)
	for k in last_snap: sn[k] = {"palm": [snappedf(last_snap[k].palm.x, 0.001), snappedf(last_snap[k].palm.y, 0.001), snappedf(last_snap[k].palm.z, 0.001)], "real": [snappedf(last_snap[k].real.x, 0.001), snappedf(last_snap[k].real.y, 0.001), snappedf(last_snap[k].real.z, 0.001)], "pose": last_snap[k].pose}
	st["snap_palm"] = sn
	if rail != null:                                                     # (s7b-1116) the rail + what's on it
		var ms = mounted_sight()
		st["rail"] = {"sight": ms.prop_id if ms != null else "", "z": snappedf(rail.seated_z(), 0.0001) if ms != null else null, "span": [rail.z_front, rail.z_rear]}
	return st

## (kick8c-1121, Zeke 11-21 "energy guns draw cells from the hip") an ENERGY gun's CELL PORT: where a drawn AURELION cell is put to
## top its built-in cell up (ammo.gd _cell_tick, the server) — the readout's spot on the rear-top (every energy gun has one), else the
## centre of mass. Modern guns: none (Vector3.INF).
func cell_port_world() -> Vector3:
	if mech == null or not mech.is_energy(): return Vector3.INF
	return global_transform * cell_well_local().origin        # (guns8e2) the port IS the cell well now (no touch top-up)

func _state_core() -> Dictionary:
	var mz := muzzle_world(); var d := bore_dir(); var fd := fire_dir()
	# (fix9a3-1124) "fire_dir" = where the SHOT goes (zeroed to the sights, DK-GF-7); "dir" stays the bore (−Z). The bot's aim op aims the
	# shot since 10c69ba7 — aim checks must read fire_dir (gn7a G-mp5 read the bore: 9.9° "off" on a gun aimed dead on)
	return {"id": prop_id, "mech": mech.state(), "mag": mag.prop_id if mag != null and is_instance_valid(mag) else "", "muzzle": [mz.x, mz.y, mz.z],
		"dir": [d.x, d.y, d.z], "fire_dir": [fd.x, fd.y, fd.z], "held": is_picked_up() or desktop_held, "owner": owner_peer, "last_recoil": last_recoil, "assist_w": snappedf(assist_w, 0.001),
		"slide_hand": _slide_by != null or _slide_src.is_valid(), "at": [global_position.x, global_position.y, global_position.z], "kg": snappedf(mass, 0.001),
		"magwell": magwell.state() if magwell else {}, "x": [global_basis.x.x, global_basis.x.y, global_basis.x.z], "z": [global_basis.z.x, global_basis.z.y, global_basis.z.z],
		"slide_grip": _w(L.slide), "grip": _w(grips[0].at), "bolt_axis": _w(L.bolt_axis) if _bolt_turn() else null, "bolt_lift_s": BOLT_LIFT_S, "gun_id": gun_id, "cell_port": _w3(cell_port_world()), "loads": loads, "load_dbg": load_dbg, "port_dots": port_mark_shows, "port_lit": port_mark_lit,
		"load_port": _w(L.load_port) if L.has("load_port") else [], "load_into": _wd(L.load_into) if L.has("load_into") else [], "mag_seat": _w(L.get("mag_seat", MAG_SEAT)), "mag_axis": _wd(mag_dock_local().basis.y), "rear_sight": _w(L.rear),
		"force_detaches": magwell.force_detaches if magwell else 0, "remote_shots": remote_shots,
		"rise_peak_deg": snappedf(rise_peak_deg, 0.01), "rise_back_deg": snappedf(rise_back_deg, 0.01), "hands": _hand_points().size(),
		"fire_mode": mech.mode_now(), "support_level": support_level, "support_drops": support_drops, "support_grip": _w(_support_grip().at) if _support_grip() else [],
		"shoulder": shoulder_dbg, "optic": str(L.get("optic", "")), "scope": {"live": scope_live_frames, "renders": scope_renders, "idle": scope_idle_frames,
		"shadow": snappedf(scope_shadow, 0.001), "fov": snappedf(scope_cam_fov(), 0.01),
		"msaa": int(scope_vp.msaa_3d) if scope_vp else -1, "far": scope_cam.far if scope_cam else RifleHold.SCOPE_FAR_M, "cull": scope_cam.cull_mask if scope_cam else -1},
		"scope_eye": _w(L.scope_eye) if L.has("scope_eye") else [], "stock": _w(L.stock) if L.has("stock") else [],
		"charge_t": snappedf(charge_t, 0.001), "readout": readout_text, "cyl_shown": cyl_shown, "cyl_open_v": snappedf(_cyl_open_v, 0.01), "sfx_n": sfx_n.duplicate(), "closes_by": closes_by.duplicate(),   # (break9d) what the gun played / how it closed (tests)
		"cyl_word": mech.cyl_word(), "cyl_synced": cyl_synced, "cell": cell_state(), "speedloads": speedloads, "ghost": {"k": ghost_chamber, "all": ghost_all, "shows": ghost_shows, "on": ghost_shown()},
		"chamber_shown": chamber_shown, "feed_frac": snappedf(feed_frac, 0.01), "cases": cases_ejected}

func _w(v: Vector3) -> Array: var q := global_transform * v; return [q.x, q.y, q.z]
func _wd(v: Vector3) -> Array: var q := (global_basis * v).normalized(); return [q.x, q.y, q.z]

## (guns8c-1121, Zeke 11-21 VR + Discord) NO floating ammo count on a gun. d7c-ammo-1115's billboard "8+1 · 32" (a Label3D over every
## held gun) is GONE: on a modern gun "the person would just have to guess by knowing" — count your shots, check the mag. The pools
## still show on the wrist (ammo_pools.gd wrist_text). Futuristic guns keep their readout BUILT INTO the gun (_build_readout: a screen
## on the body facing the shooter; harness unit/gun_readout_unit guards both rules).

func _w3(v: Vector3) -> Array: return [v.x, v.y, v.z] if v.is_finite() else []   # (kick8c-1121) state: a world point or [] (none)

# ---------- (guns8e2-1121, Zeke VR 11-21 + 22:1x "energy cells seat INTO the gun like mags", list: DK-8E) THE CELL WELL ----------
## Every energy gun has a visible CELL WELL (two dark collars + a cradle on its LEFT flank, the cell lying along the bore, half sunk —
## the support hand's side, like a mag well is the support hand's job). The gun fires ONLY from the SEATED cell: its shots are the
## cell's charges ÷ the gun's cell_cost (firearms.json), capped at the gun's "cell" (a full cell of the gun's size = exactly that).
## (fix9cguns, Zeke VR 11-26 14:13) the seated cell is the gun's BUILT-IN charge piece — never ejected (B/Y does nothing on an energy
## gun): a drawn BATTERY (the original small / medium AURELION cell, AmmoPools.BATTERY) held at the well within CELL_INSERT_R of its
## centre, by the gun's holder, CHARGES it (ammo.gd server_insert_cell → firearms.gd cell_set → every peer, "cell_full" plays).
## No self-recharge (guns8e removed the regen).
## Every energy gun starts with a FULL cell of its size seated.
const CELL_IN_SFX := "real_7b/energy_cell_ready"   ## the seat: the 7B cell latch (was the regen-full click)
const NO_CELL_TEXT := "NO CELL"
var cell_kind := ""                  ## the seated cell's size ("" = the well is EMPTY)
var cell_spare := 0                  ## charges in the seated cell below one shot's cost (they leave with the cell)
var cell_seats := 0                  ## (tests)
var _cell_vis: Node3D = null
var _cell_core: MeshInstance3D = null
var _cell_core_mat: StandardMaterial3D = null
var _cell_well_node: Node3D = null

func cell_size_of() -> String: return str(mech.gun.get("cell_size", "small")) if mech != null else "small"
func cell_cost() -> int: return maxi(int(mech.gun.get("cell_cost", 1)), 1) if mech != null else 1
## the well in MY frame: origin = the seated cell's centre, basis.y = the cell's axis (∥ the bore). LAYOUT "cell_well" overrides.
func cell_well_local() -> Transform3D:
	if L.get("cell_well") is Transform3D: return L.cell_well
	var r := float(SonicCells.spec(cell_size_of()).get("radius", 0.05))
	var p: Dictionary = (L.prims as Array)[0] if not (L.get("prims", []) as Array).is_empty() else {"box": Vector3(0.05, 0.1, 0.2), "at": com_local}
	var bx: Vector3 = p.box; var at: Vector3 = p.at
	var h := float(SonicCells.spec(cell_size_of()).get("height", 0.14))
	var z := maxf(at.z, -(h * 0.5 + CELL_WELL_FWD))           # never further forward than a hand's width in front of the grip (the support hand's reach)
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90.0)), Vector3(-bx.x * 0.5 - r * 0.35, at.y, z))
const CELL_WELL_FWD := 0.08          ## the well's front end ≤ this + its length in front of the grip (railgun's body centre was 46 cm out: the bot couldn't reach it)
func cell_well_world() -> Transform3D: return global_transform * cell_well_local()
## the charges the seated cell carries right now (what it leaves with)
func cell_charges() -> int: return 0 if cell_kind == "" else mech.mag_rounds * cell_cost() + cell_spare
## a full cell of `kind` in this gun → [shots, spare]
func cell_load(charges: int) -> Array:
	var shots := mini(mech.capacity(), maxi(charges, 0) / cell_cost())
	return [shots, maxi(charges - shots * cell_cost(), 0)]

func _build_cell_well() -> void:
	if mech == null or not mech.is_energy(): return
	var s := SonicCells.spec(cell_size_of()); var r := float(s.get("radius", 0.05)); var h := float(s.get("height", 0.14))
	_cell_well_node = Node3D.new(); _cell_well_node.name = "CellWell"; _cell_well_node.transform = cell_well_local(); add_child(_cell_well_node)
	var dark := StandardMaterial3D.new(); dark.albedo_color = Color(0.06, 0.065, 0.075); dark.metallic = 0.6; dark.roughness = 0.45
	for e in [-1.0, 1.0]:                                     # the two collars the cell's ends sit in (the slot reads when it's empty)
		var tm := TorusMesh.new(); tm.inner_radius = r * 1.02; tm.outer_radius = r * 1.22; tm.rings = 16; tm.ring_segments = 6; tm.material = dark
		var mi := MeshInstance3D.new(); mi.mesh = tm; mi.position = Vector3(0, e * h * 0.36, 0); _cell_well_node.add_child(mi)
	var cb := BoxMesh.new(); cb.size = Vector3(r * 0.9, h * 0.8, r * 0.5); cb.material = dark   # the cradle: on the gun side of the cell
	var cm := MeshInstance3D.new(); cm.mesh = cb; cm.position = Vector3(r * 0.75, 0, 0); _cell_well_node.add_child(cm)
	var sp: Array = cell_load(SonicCells.capacity(cell_size_of()))
	cell_kind = cell_size_of(); cell_spare = int(sp[1])       # every energy gun starts with a FULL cell seated
	_show_cell()

func _show_cell() -> void:
	if _cell_well_node == null: return
	if cell_kind == "":
		if _cell_vis: _cell_vis.queue_free(); _cell_vis = null; _cell_core = null
		return
	if _cell_vis == null:
		var v := SonicCells.build_cell(cell_kind)
		_cell_vis = v[0]; _cell_core = v[1]; _cell_core_mat = v[2]; _cell_vis.name = "SeatedCell"; _cell_well_node.add_child(_cell_vis)
	_paint_cell()
func _paint_cell() -> void:
	if _cell_core: SonicCells.paint_core(_cell_core, _cell_core_mat, float(mech.mag_rounds) / float(maxi(mech.capacity(), 1)), 0.0)

## every peer: the server's word on the seated cell (boot / a battery top-up); idempotent (the holder's prediction already made it)
func cell_apply(kind: String, shots: int, spare: int, silent := false) -> void:   # (guns8e3) silent: a late joiner's snapshot
	if mech == null or not mech.is_energy(): return
	var was := cell_kind
	cell_kind = kind
	mech.mag_rounds = clampi(shots, 0, mech.capacity()) if kind != "" else 0
	cell_spare = maxi(spare, 0) if kind != "" else 0
	if was == "" and kind != "":
		cell_seats += 1
		if not silent: _play("cell_in")
	if was != kind and _cell_vis: _cell_vis.queue_free(); _cell_vis = null; _cell_core = null
	_show_cell(); _readout_key = ""; _readout_tick()

## (tests) the well + what's in it
func cell_state() -> Dictionary:
	if mech == null or not mech.is_energy(): return {}
	var w := cell_well_world()
	return {"kind": cell_kind, "charges": cell_charges(), "spare": cell_spare, "well": _w3(w.origin), "axis": _w3(w.basis.y.normalized()),
		"seats": cell_seats, "shown": _cell_vis != null and is_instance_valid(_cell_vis), "well_built": _cell_well_node != null}
