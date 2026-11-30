extends Node3D
## THE SKY-ENTRANCE DOOR (skydoor-1111, Zeke 11-11 "people who get out of the flying cars can actually enter the building"):
## the moving part of a sky_entrance.gd module. Its frame = the module's: origin = the bottom centre of the DOOR LINE, +Z =
## outward (toward the deck / street), the building's inside = −Z.
##   slide    two leaves part sideways into the side panels (always solid: they never move toward anyone)
##   swing    two leaves swing INWARD on their hinges (solid only while shut: a swinging leaf never shoves a player)
##   revolve  a drum with four wings that turns while someone is near (wings are decor; while it stands still a block across
##            the drum keeps it shut)
## OPENS BY PROXIMITY: an Area3D (local body + other players' bodies) DOOR_SENSE m either side of the line; the leaves follow an
## eased 0…1 `open` (OPEN_S to open, CLOSE_S to shut, hold HOLD_S after the last body leaves). No Tween node: one eased value
## stepped in _physics_process — deterministic, the same on every peer that sees the same bodies.
## Cosmetic per client: nothing here is networked (each client opens the door for the bodies IT sees).
const Kit := preload("res://scripts/city_kit.gd")
const DOOR_SENSE := 3.2           ## m — the sensor reaches this far out (and in) from the door line
const OPEN_S := 0.55              ## s — shut → open
const CLOSE_S := 0.9              ## s — open → shut
const HOLD_S := 1.2               ## s — stays open after the last body leaves the sensor
const SWING_DEG := 92.0
const REVOLVE_RPM := 9.0          ## a real revolving door turns ~7–10 rpm

var type := "slide"
var dw := 2.6                     ## the opening's width (m)
var dh := 2.9                     ## its height
var open := 0.0                   ## (tests) 0 shut … 1 open (eased below)
var target := 0.0
var force := -1                   ## (tests/shows) −1 = by proximity, 0 = held shut, 1 = held open
var sensor: Area3D
var leaves: Array = []            ## [{node: AnimatableBody3D, shut: Transform3D, side: ±1, shape: CollisionShape3D}]
var wings: Node3D                 ## (revolve) the turning wing assembly
var block: CollisionShape3D       ## (revolve) the "shut" block across the drum
var spin := 0.0
var _hold := 0.0
var _near := 0

## built by sky_entrance.gd: leaf/wing boxes are [[Transform3D, Color], ...] in the door frame (Kit.boxes_mesh items)
## vis = the leaves' draw range (rbsky-1112: sky_entrance.gd passes NEAR_M — past it a batched shut-pose stand-in draws instead)
func setup(kind_type: String, width: float, height: float, leaf_mat: String, leaf_items: Array, frame_items: Array, vis := 220.0) -> void:
	type = kind_type; dw = width; dh = height
	name = "EntranceDoor"
	if not frame_items.is_empty():
		Kit.mesh_node(self, frame_items, "steel", false, vis).name = "DoorFrame"
	match type:
		"revolve":
			wings = Node3D.new(); wings.name = "Wings"; add_child(wings)
			var mi := Kit.mesh_node(wings, leaf_items, leaf_mat, false, vis); mi.name = "WingMesh"
			var sb := StaticBody3D.new(); sb.name = "DrumBlock"; sb.collision_layer = Layers.WORLD; sb.collision_mask = 0
			sb.set_meta("surface", Kit.registry_of(leaf_mat)); add_child(sb)         # (DK-96) the door's own material
			block = CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(dw, dh, 0.12); block.shape = bs
			block.position = Vector3(0, dh * 0.5, 0); sb.add_child(block)
			var cap := CollisionShape3D.new(); var cb := BoxShape3D.new(); cb.size = Vector3(dw, 0.12, dw)   # the drum's canopy: a 9 m²
			cap.shape = cb; cap.position = Vector3(0, dh + 0.06, 0); cap.name = "Canopy"; sb.add_child(cap)    # flat top (hole audit H2)
		_:
			for side in [-1.0, 1.0]:
				var ab := AnimatableBody3D.new(); ab.name = "Leaf%s" % ("L" if side < 0 else "R")
				ab.collision_layer = Layers.WORLD; ab.collision_mask = 0
				ab.set_meta("surface", Kit.registry_of(leaf_mat))                    # (DK-96) a glass door leaf IS glass
				var lw := dw * 0.5
				# the leaf's own frame: slide = its centre; swing = its HINGE (the outer jamb), the leaf extends toward the middle
				var shut := Transform3D(Basis(), Vector3(side * lw * 0.5, 0, 0)) if type == "slide" else Transform3D(Basis(), Vector3(side * dw * 0.5, 0, 0))
				var off := Vector3.ZERO if type == "slide" else Vector3(-side * lw * 0.5, 0, 0)
				var mine: Array = []
				for it in leaf_items:                      # leaf_items are ONE leaf, centred on x 0 → shifted into this leaf's frame
					var xf: Transform3D = it[0]
					mine.append([Transform3D(xf.basis, xf.origin + off), it[1]])
				var mi := Kit.mesh_node(ab, mine, leaf_mat, false, vis); mi.name = "LeafMesh"
				var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(lw - 0.02, dh, 0.08); cs.shape = bs
				cs.position = off + Vector3(0, dh * 0.5, 0); ab.add_child(cs)
				ab.transform = shut
				add_child(ab)
				leaves.append({"node": ab, "shut": shut, "side": side, "shape": cs})
	sensor = Area3D.new(); sensor.name = "DoorSensor"
	sensor.collision_layer = 0; sensor.collision_mask = Layers.PLAYER_BODY | Layers.REMOTE_HAND
	sensor.monitorable = false
	var ss := CollisionShape3D.new(); var sbx := BoxShape3D.new(); sbx.size = Vector3(dw + 2.0, 2.4, DOOR_SENSE * 2.0); ss.shape = sbx
	ss.position = Vector3(0, 1.2, 0); sensor.add_child(ss); add_child(sensor)
	_apply()

## the leaves' pose for the current `open` (and the revolve's spin)
func _apply() -> void:
	var e := Kit.smooth(open)
	for l in leaves:
		var side: float = l.side
		var shut: Transform3D = l.shut
		var xf := shut
		if type == "slide":
			xf.origin = shut.origin + Vector3(side * dw * 0.5 * 0.96 * e, 0, 0)
		else:                                               # swing inward (−Z): the right leaf (hinge +x) turns −, the left +
			xf.basis = Basis(Vector3.UP, -side * deg_to_rad(SWING_DEG) * e)
		(l.node as AnimatableBody3D).transform = xf
		(l.shape as CollisionShape3D).disabled = type == "swing" and open > 0.02
	if wings: wings.rotation.y = spin
	if block: block.disabled = open > 0.02

## bodies near the line right now (local player / remote players)
func near() -> int:
	if sensor == null or not sensor.is_inside_tree(): return 0
	return sensor.get_overlapping_bodies().size() + sensor.get_overlapping_areas().size()

func _physics_process(dt: float) -> void:
	# (bp-world-1116) a yes/no is all the tick needs: near()'s two get_overlapping_* Arrays were allocated per door per physics
	# tick, every door in the world, at any distance (near() stays for tests)
	_near = 1 if sensor != null and sensor.is_inside_tree() and (sensor.has_overlapping_bodies() or sensor.has_overlapping_areas()) else 0
	if force >= 0: target = float(force)
	else:
		if _near > 0: _hold = HOLD_S; target = 1.0
		else:
			_hold -= dt
			if _hold <= 0.0: target = 0.0
	var was := open
	if open < target: open = minf(target, open + dt / OPEN_S)
	elif open > target: open = maxf(target, open - dt / CLOSE_S)
	if type == "revolve":
		if open > 0.0: spin = fmod(spin + dt * open * REVOLVE_RPM / 60.0 * TAU, TAU)
		elif fmod(spin, PI * 0.5) > 0.01:                 # coast to the next quarter (wings square to the line) and stop
			var q := ceilf(spin / (PI * 0.5)) * PI * 0.5
			spin = minf(q, spin + dt * REVOLVE_RPM / 60.0 * TAU)
			if spin >= q - 0.001: spin = fmod(q, TAU)
	if open != was or type == "revolve": _apply()
