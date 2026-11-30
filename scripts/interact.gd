class_name Interact
## DESKTOP: ONE INTERACT KEY (interact9-1123, list DK-9-9, Deploy 9 — Zeke 11-23 19:0x "E is fine"). Walk up to something, look at
## it, press E: ride a vehicle, press a button / kiosk / door, pick up a prop or gun. ONE query (look ray + reach) picks the
## target, the HUD prompt shows what E will do ("E — pick up Service pistol", "E — ride", "E — press"), and E does exactly that.
## Q stays the LEFT-hand grab; E / Q on a thing you hold still sets it down (unchanged); G stays building glue.
##
## PRIORITY (Zeke's order): vehicle seat (ride) > button / kiosk / door (press) > prop / gun (pick). Among the same kind the one
## nearest the crosshair wins. The "pick" tier hands over to player_flat's grab chain (props, slime, tails, Iris, earth rocks) so
## every hand grab works exactly as before — the query only puts rides and presses AHEAD of it.
##
## HOW A NEW THING BECOMES INTERACTABLE (the hook — no player_flat edit needed):
##   add_to_group("interactable") and give it
##     interact_kind() -> String      "ride" | "press" | "pick"
##     interact_label() -> String     what the prompt names ("Sport bike") — "" = just the verb
##     interact_point() -> Vector3    where the reach + cone are measured to (a seat, a button cap)
##     interact(me) -> void           what E does (me = the desktop player_flat)
##   optional: interact_reach() -> float (default REACH), interact_ok(me) -> bool (false = not now, e.g. a bike someone rides),
##             interact_cone() -> float degrees (default CONE_DEG; a BIG thing — a bike — is looked at, not its exact seat point)
## and add the script to REGISTRY below (the lint, harness unit/interact_unit L1, fails on any script with a hand / press / ride
## entry point that isn't there).
## DONE on int9a-1123 (was TODO moto9-1123): moto9's bikes mount with X (= SIT on desktop ⇒ conflict). When moto9
##   lands, each Moto joins group "interactable" with interact_kind() "ride", interact_label() its model name, interact_point() the
##   saddle, interact(me) = Motos.request_mount(me, self), interact_ok = no rider; drop moto9's X-mount block in toggle_sit() (X on a
##   bike stays "get off" only if Zeke wants it — E again gets off: set Interact.ride_exit = Motos.request_dismount on mount). Add "res://scripts/moto.gd": "ride"
##   to REGISTRY. unit/interact_unit W4 already proves a registered ride beats a button + a gun.

const REACH := 2.6               ## m from the eye (the old E grab ray)
const PRESS_REACH := 2.3         ## m, a press_button cap (the old _press_looked_at)
const CONE_DEG := 18.0           ## the old press cone
const PRIO := {"ride": 0, "press": 1, "pick": 2}
const VERB := {"ride": "ride", "press": "press", "pick": "pick up"}

## every script with a desktop / hand / ride ENTRY POINT → the kind E reaches it as. Guard: unit/interact_unit L1 greps scripts/ for
## the entry-point markers (ENTRY_MARKERS) and fails on a script that has one and no row here.
const REGISTRY := {
	"res://scripts/press_button.gd": "press",          # group "pressable" → desktop_press() (elevators, DJ decks, stage, pedestals, spleef, claw)
	"res://scripts/point_button.gd": "press",          # UI-layer button → point_press() (mirror, avatar room, wrist menu): was click only
	"res://scripts/holo_kiosk_button.gd": "press",     # holo kiosk buttons → point_press(): was click only
	"res://scripts/prop.gd": "pick",                   # every prop (net_set): player_flat._grab_looked_at
	"res://scripts/firearm.gd": "pick",                # guns are props (desk_guns hip hold)
	"res://scripts/slime.gd": "pick",                  # player_flat._slime_looked_at
	"res://scripts/potion.gd": "pick",                 # a prop; desktop_use = after pick-up (click)
	"res://scripts/bow.gd": "pick",                    # a prop; desktop_draw_start/fire = after pick-up (click)
	"res://scripts/earth_power.gd": "pick",            # earth rocks: player_flat._rock_looked_at (grab_at_palm)
	"res://scripts/moto.gd": "ride",                   # (int9a, moto9) a parked bike: interact() = Motos.request_mount; E again = get off
	"res://scripts/motos.gd": "ride",                  # (int9a, moto9) the mount/dismount requests the bikes + VR grab-mount call
}
## the scripts that CALL the entry points (the query + the desktop player) — not entry points themselves (L1 skips them)
const CONSUMERS := ["res://scripts/interact.gd", "res://scripts/player_flat.gd"]
## a script with one of these is an entry point (L1; CONSUMERS are skipped). `func interact(` = the generic hook above,
## `func net_set(` = a grabbable prop class.
const ENTRY_MARKERS := ["func desktop_press(", "func point_press(", "func interact(", "add_to_group(\"pressable\")",
	"add_to_group(\"interactable\")", "func request_mount(", "func try_grab_mount(", "func net_set("]

## E again = GET OFF: a ride sets this while I'm on it (e.g. Motos: ride_exit = request_dismount on mount, Callable() on getting
## off); player_flat's E calls it first (before anything in reach). Guard: unit/interact_unit W4c.
static var ride_exit := Callable()
static func riding() -> bool: return ride_exit.is_valid()
static func get_off() -> bool:
	if not ride_exit.is_valid(): return false
	var c := ride_exit; ride_exit = Callable(); c.call(); return true

## what E would act on right now. {} = nothing in reach; else {kind, node, label, prompt, dist, ang}
## (kind "pick" = a prop under the crosshair: player_flat runs its grab chain for it.)
static func query(me: Node3D, from: Vector3, fwd: Vector3, exclude: Array = []) -> Dictionary:
	var best := {}
	fwd = fwd.normalized()
	var tree := me.get_tree()
	var space := me.get_world_3d().direct_space_state
	# 1) the ray: the thing under the crosshair (props, UI buttons, the world occludes)
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * REACH, Layers.PROPS | Layers.UI | Layers.WORLD)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	var hit_node: Node = hit.get("collider") as Node if not hit.is_empty() else null
	if hit_node != null:
		var ia := _interactable_of(hit_node)
		if ia != null and _ok(ia, me): best = _better(best, _cand(ia, str(ia.interact_kind()), from, 0.0))
		elif hit_node.has_method("point_press"): best = _better(best, _cand(hit_node, "press", from, 0.0))
		elif hit_node.has_method("net_set") and hit_node.get("fixed") != true: best = _better(best, _cand(hit_node, "pick", from, 0.0))
	# 2) the cone: registered interactables + press buttons near the crosshair (a cap is small — you look AT it, not through it)
	var cone := deg_to_rad(CONE_DEG)
	for n in tree.get_nodes_in_group("interactable"):
		if not (n is Node3D) or not n.is_inside_tree() or not _ok(n, me): continue
		var p: Vector3 = n.interact_point() if n.has_method("interact_point") else (n as Node3D).global_position
		var r: float = float(n.interact_reach()) if n.has_method("interact_reach") else REACH
		var to := p - from
		if to.length() > r: continue
		var ang := fwd.angle_to(to)
		var c_n: float = deg_to_rad(float(n.interact_cone())) if n.has_method("interact_cone") else cone   # (int9a) a bike: you look at the BIKE
		if ang < c_n: best = _better(best, _cand(n, str(n.interact_kind()), from, ang, p))
	for btn in tree.get_nodes_in_group("pressable"):
		if not (btn is Node3D) or not btn.has_method("desktop_press"): continue
		var to: Vector3 = (btn as Node3D).global_position - from
		if to.length() > PRESS_REACH: continue
		var ang := fwd.angle_to(to)
		if ang < cone: best = _better(best, _cand(btn, "press", from, ang))
	if not best.is_empty():
		best["prompt"] = prompt_of(best)
	return best

## do it (ride / press). "pick" is player_flat's (its grab chain). true = something happened.
static func act(t: Dictionary, me: Node) -> bool:
	if t.is_empty(): return false
	var n: Node = t["node"]
	if not is_instance_valid(n): return false
	if n.is_in_group("interactable") and n.has_method("interact"): n.interact(me); return true
	if t["kind"] == "press":
		if n.has_method("desktop_press"): n.desktop_press(); return true
		if n.has_method("point_press"): n.point_press(); return true
	return false

## the HUD prompt: "E — ride Sport bike" · "E — press" · "E — pick up Service pistol"
static func prompt_of(t: Dictionary, key := "") -> String:
	if t.is_empty(): return ""
	if key == "": key = Keybinds.key1("grab_right")
	var lbl: String = t.get("label", "")
	return "%s — %s%s" % [key, VERB.get(t["kind"], str(t["kind"])), (" " + lbl) if lbl != "" else ""]

## a readable name for a prop / gun ("service_pistol" → "Service pistol")
static func name_of(n: Node) -> String:
	if n == null: return ""
	if n.has_meta("display_name"): return str(n.get_meta("display_name"))
	if n.has_method("interact_label"): return str(n.interact_label())
	var gid = n.get("gun_id")
	if gid != null and str(gid) != "" and n.get_script() != null and str(n.get_script().resource_path).ends_with("firearm.gd"): return pretty(str(gid))
	var pid := str(n.get("prop_id")) if n.get("prop_id") != null else ""
	if pid != "" and not pid.begins_with("b") and not pid.begins_with("u_"): return pretty(pid)
	var sk = n.get("shape_kind")
	return str(sk) if sk != null else ""

static func pretty(id: String) -> String:
	var s := id
	while s.length() > 0 and s[s.length() - 1] in "0123456789_": s = s.left(s.length() - 1)   # trailing instance numbers
	s = s.replace("_", " ").strip_edges()
	return s.left(1).to_upper() + s.substr(1) if s != "" else ""

static func _interactable_of(n: Node) -> Node:
	var x := n
	for i in 4:                                   # a collider may be a child of the interactable (a bike's body part)
		if x == null: return null
		if x.is_in_group("interactable") and x.has_method("interact"): return x
		x = x.get_parent()
	return null

static func _ok(n: Node, me: Node) -> bool:
	return n.has_method("interact") and n.has_method("interact_kind") and (not n.has_method("interact_ok") or bool(n.interact_ok(me)))

static func _cand(n: Node, kind: String, from: Vector3, ang: float, p = null) -> Dictionary:
	var at: Vector3 = p if p != null else ((n as Node3D).global_position if n is Node3D else from)
	var lbl := ""
	if kind == "pick": lbl = name_of(n)
	elif n.has_method("interact_label"): lbl = str(n.interact_label())
	return {"kind": kind, "node": n, "label": lbl, "dist": from.distance_to(at), "ang": ang}

## lower priority number wins; then the smaller angle off the crosshair; then nearer
static func _better(a: Dictionary, b: Dictionary) -> Dictionary:
	if a.is_empty(): return b
	var pa: int = PRIO.get(a["kind"], 9); var pb: int = PRIO.get(b["kind"], 9)
	if pb != pa: return b if pb < pa else a
	if absf(float(b["ang"]) - float(a["ang"])) > 0.01: return b if float(b["ang"]) < float(a["ang"]) else a
	return b if float(b["dist"]) < float(a["dist"]) else a
