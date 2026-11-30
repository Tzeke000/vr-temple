extends "res://scripts/prop.gd"
## AURELION POWER CELL (sonic_gun_1108; props-1108 VR-223: Zeke's models S/M/L/XL, props/cells): a loose, grabbable magazine. Its KIND (SonicCells,
## data/sonic/cells.json) sets the model, the capacity (small = 10 charges), the mass and the collider (a cylinder, physics
## unchanged by the model). The charge reads as 10 glowing hoops round the glass (cyan = charged, lit = ceil(n/cap × 10)).
## Bring a fuller cell to the gun's magwell (sonic_gun.gd BAY) and they trade places (sonic_station.gd swap): the gun gets this
## cell's kind + charges, this cell gets what the gun had. Resting on the rack it recharges (station).
## The SERVER owns `charges` + `kind` (sonic_station.gd); every copy just shows them.
var kind := "small"
var charges := 10
var CELL_MAX := 10                       ## = SonicCells.capacity(kind) (kept by name: the station + tests read it)
var _bands: Array = []
var _look: Node3D

func configure(id: String, k := "") -> void:
	kind = k if k != "" and SonicCells.has(k) else SonicCells.default_kind()
	var s := SonicCells.spec(kind)
	prop_id = id; shape_kind = "cylinder"; material_name = "metal"; color = Color(0.13, 0.14, 0.16)
	size = Vector3(float(s.radius), float(s.height), 0); mass_kg = float(s.kg)
	mass_why = "an energy cell: a cased battery (hollow shell + cells), its spec weight (sonic_cells.gd)"
	CELL_MAX = SonicCells.capacity(kind); charges = CELL_MAX
	_plug()

## a DOCK (socket.gd, tag "cell_<size>") seats me by my bottom: only the dock of my size takes me
func _plug() -> void:
	set_meta("plug_tag", "cell_" + SonicCells.size_of(kind))
	set_meta("plugs", [{"at": Vector3(0, -size.y * 0.5, 0), "dir": Vector3.DOWN}])

func _ready() -> void:
	super._ready()
	if mass_kg > 0.0: mass = mass_kg
	for c in get_children():                      # the primitive's own mesh (a direct child; prop.gd tags it decor) gives way to the model
		if c is MeshInstance3D: c.visible = false
	_rebuild_look()

var _core: MeshInstance3D
var _core_mat: StandardMaterial3D
var charging_until := -1.0               ## (every peer) a count that went UP = a dock is charging me: pulse until then (s, ticks)

func _rebuild_look() -> void:
	if _look: _look.queue_free()
	var v := SonicCells.build_cell(kind)           # Zeke's model, its energy band as GLASS, an energy CORE inside = the charge
	_look = v[0]; _core = v[1]; _core_mat = v[2]; _bands = []; add_child(_look); _show()

func is_charging() -> bool: return Time.get_ticks_msec() / 1000.0 < charging_until

func _process(_d: float) -> void:
	if _core == null or not is_charging(): return
	var t := Time.get_ticks_msec() / 1000.0
	SonicCells.paint_core(_core, _core_mat, float(charges) / float(maxi(CELL_MAX, 1)), 0.5 + 0.5 * sin(t * 7.0))

func set_charges(n: int) -> void:
	var was := charges
	charges = clampi(n, 0, CELL_MAX)
	if charges > was and charges < CELL_MAX: charging_until = Time.get_ticks_msec() / 1000.0 + 0.9   # filling: pulse
	elif charges >= CELL_MAX: charging_until = -1.0                                                   # full: steady
	_show()

## a swap hands me another kind of cell's contents (the gun's) — I become that kind
func set_kind(k: String, n: int) -> void:
	if k != kind and SonicCells.has(k):
		kind = k; CELL_MAX = SonicCells.capacity(k)
		var s := SonicCells.spec(k); size = Vector3(float(s.radius), float(s.height), 0); mass_kg = float(s.kg); mass = mass_kg
		for c in get_children():                  # the collider follows the kind
			if c is CollisionShape3D: c.shape = cyl_shape(size.x, size.y); c.set_meta("cyl_rh", Vector2(size.x, size.y))
		_plug()
		if is_inside_tree(): _rebuild_look()
	set_charges(n)

func _show() -> void:
	SonicCells.paint(_bands, kind, charges)
	SonicCells.paint_core(_core, _core_mat, float(charges) / float(maxi(CELL_MAX, 1)), 0.0)

## (tests) what the cell SHOWS: core fill fraction, charging pulse, glass found on the model
func look_state() -> Dictionary:
	if _core == null: return {"core": false}
	var y0: float = _core.get_meta("y0"); var y1: float = _core.get_meta("y1")
	return {"core": true, "fill": snappedf(_core.scale.y / (y1 - y0), 0.001) if _core.visible else 0.0, "charging": is_charging(), "glass": _core.get_meta("glass")}
