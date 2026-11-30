extends Node3D
## PARKED MODEL (d7c-vert-1115) — a static, decor-only copy of a .glb (a parked vehicle) that LOADS IN THE BACKGROUND: the city
## builds without waiting on a 3.7 MB model (ResourceLoader threaded request, polled each frame; LoadGate's queue is for the
## streamed districts, this is one file). No shadows, a visibility range, never a collider (the builder adds its own box: a
## primitive — research/bonelab_prop_collision_2026-11-13.md). Headless (the server): nothing is loaded at all.
## First user: the Police HQ's AIR UNIT hangar — Zeke's police flying car parked on its pad, its serial on both flanks.
const FlycarFX := preload("res://scripts/flycar_fx.gd")

var path := ""
var serial := ""                       ## a hull serial (flycar_fx.serial_labels) once the model is in, "" = none
var vis := 120.0                       ## m — drawn this near
var loaded := false                    ## (tests) the model is in
var _asked := false                    ## (fix7d) the request went through LoadGate (the ONE door: rid_race R1 / load_gate L4)

func _ready() -> void:
	if path == "" or DisplayServer.get_name() == "headless": set_process(false); return

func _process(_dt: float) -> void:
	if not _asked:                     # this model IS the queue (one file): ask the gate only while it waits — load_gate_unit L7
		if _in_flight() or not LoadGate.open(): return
		_asked = true
		if LoadGate.request(path, "", false, "parked model") != OK: set_process(false)
		return
	var st := ResourceLoader.load_threaded_get_status(path)
	if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
	set_process(false)
	if st != ResourceLoader.THREAD_LOAD_LOADED: push_warning("[parked] %s did not load" % path); return
	var ps := ResourceLoader.load_threaded_get(path) as PackedScene
	if ps == null: return
	_place(ps)

## another gated job is running (armory / tree_kit pattern: one threaded job at a time)
func _in_flight() -> bool: return LoadGate.loading()

## (fix7d) the one-shot build is out of _process (tick_alloc_guard A1: no find_children in a per-frame body)
func _place(ps: PackedScene) -> void:
	var inst: Node3D = ps.instantiate(); inst.name = "Model"; add_child(inst)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.visibility_range_end = vis; g.visibility_range_end_margin = 6.0
		Solid.decor(g)
	if serial != "": FlycarFX.serial_labels(self, serial, vis * 0.5)
	loaded = true
