extends "res://scripts/prop.gd"
## COMPACT ROBOT LASER (Zeke's Meshy model, 10-24 round 3). A grabbable gun: pull the TRIGGER while holding it (VR: your
## controller's trigger = XR Tools' action; desktop: left click) and it fires a cheap visible BEAM: one ray out of the
## emitter (60 m), the shooting range's shared beam line + a spark burst where it ends, a nudge on whatever prop it hits (if
## I simulate it), a hit on range targets — synced to everyone like my eye-laser (ShootingRange.laser_shot). Cooldown 0.25 s.
## Its bottom RAIL is a PLUG (meta plug_tag "mount") so it snaps onto any socket.gd with tag "mount" — a drone, a turret, my
## body later; for now a mount post in the training corner holds it.
const MUZZLE := Vector3(0, 0, -0.21)           ## the emitter's face, in my frame (build meta: muzzle along −Z)
const COOLDOWN := 0.25
var shots := 0                                 ## (tests)
var last_shot := {}
var _cool := 0.0
var _flash: OmniLight3D

func _ready() -> void:
	super._ready()
	action_pressed.connect(func(_p): use())
	_flash = OmniLight3D.new(); _flash.light_color = Color(0.4, 0.9, 1.0); _flash.omni_range = 2.5; _flash.light_energy = 0.0
	_flash.shadow_enabled = false; _flash.position = MUZZLE + Vector3(0, 0, -0.03); add_child(_flash)

## pull the trigger
func use() -> void:
	if _cool > 0.0: return
	_cool = COOLDOWN
	var from: Vector3 = global_transform * MUZZLE
	var dir: Vector3 = -global_basis.z.normalized()
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	if rg == null: return
	var ex: Array[RID] = [get_rid()]
	last_shot = rg.laser_shot(from, from + dir * 60.0, ex)
	shots += 1
	_flash.light_energy = 2.5
	if is_picked_up():
		var c = get_picked_up_by_controller()
		if c: Haptics.pulse("L" if str(c.tracker).begins_with("left") else "R", 0.5, 0.05)
	set_process(true)

func _process(delta: float) -> void:
	_cool = max(_cool - delta, 0.0)
	_flash.light_energy = max(_flash.light_energy - delta * 20.0, 0.0)
