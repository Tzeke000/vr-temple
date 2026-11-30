extends RefCounted
## WHERE the HOLOGRAMS v2 things stand (holo2-1107) — all data: data/holo_content.json "kiosks" / "ads" / "glass", each with
## an `anchor` (who builds it, in whose frame), `at` (m, in that frame; for "spleef" it's added to the arena's lobby_at),
## `yaw_deg` and `enabled`. Moving or adding one = editing the JSON (no code). The anchors call spawn() once while they
## build: spleef_arena.gd (_build_lobby) → "spleef", (donut-1110) city_big.gd (_donut) → "donut": the ring's centre, its axis = local Z, stage_tower.gd (_signs) → "aurelion", (holofix-1107) city.gd (after its
## towers) → "city": City-local, and an entry with "roof": true stands ON the roof of the tower under its x/z ('at'.y = the
## lift over that roof) — a rooftop ad never needs its height retyped when the tower changes. It must fit the roof (fits_roof).
const Kiosk := preload("res://scripts/holo_kiosk.gd")
const Ad := preload("res://scripts/holo_ad.gd")
const Glass := preload("res://scripts/holo_glass.gd")
const Disc := preload("res://scripts/holo_disc.gd")             ## (donut-1110) the circular board (the donut's hole: anchor "donut")

## every enabled entry for `anchor` under `parent` (its local frame), offset by `origin`. Returns the nodes built.
## A headless process (the dedicated server, my bot) builds the kiosks (their buttons + panel words are cheap and testable)
## but no ad PERSON — nobody there can see one, and loading an avatar costs.
const KINDS := ["kiosks", "ads", "glass", "discs"]
static func spawn(anchor: String, parent: Node3D, origin := Vector3.ZERO, towers: Array = []) -> Array:
	var c: Dictionary = Kiosk.content()
	var out := []
	for kind in KINDS:
		for e in c.get(kind, []):
			if not (e is Dictionary) or str(e.get("anchor", "")) != anchor or not bool(e.get("enabled", true)): continue
			var n: Node3D = Node3D.new()
			match kind:
				"kiosks": n.set_script(Kiosk)
				"ads":
					if DisplayServer.get_name() == "headless" and not bool(e.get("build_headless", false)): n.free(); continue
					n.set_script(Ad)
				"glass": n.set_script(Glass)
				"discs": n.set_script(Disc)
			n.setup(e)
			n.position = origin + at_of(e, towers)
			n.rotation.y = deg_to_rad(float(e.get("yaw_deg", 0.0)))
			n.set_meta("holo_place", str(e.get("id", "")))
			parent.add_child(n)
			out.append(n)
	return out

## (tests) the entries for an anchor, enabled or not
static func entries(anchor: String) -> Array:
	var c: Dictionary = Kiosk.content()
	var out := []
	for kind in KINDS:
		for e in c.get(kind, []): if str(e.get("anchor", "")) == anchor: out.append([kind, e])
	return out

## (holofix-1107) an entry's position in its anchor's frame: 'at', or for "roof": true the top of the tower under at.x/at.z
## (towers = city.gd's [{c, s}], City-local) + at.y. A roof entry with no tower under it → its 'at' as written (and a warning).
static func at_of(e: Dictionary, towers: Array) -> Vector3:
	var a: Array = e.get("at", [0, 0, 0])
	var p := Vector3(float(a[0]), float(a[1]), float(a[2]))
	if bool(e.get("roof", false)):
		var t := tower_under(towers, p.x, p.z)
		if t.is_empty(): push_warning("[holo] %s: no tower under %s — not on a roof" % [e.get("id", "?"), p]); return p
		p.y += float(t.c.y) + float(t.s.y)
	return p

## the tower whose footprint holds x/z (the tallest if several), {} if none
static func tower_under(towers: Array, x: float, z: float) -> Dictionary:
	var best := {}
	for t in towers:
		var c: Vector3 = t.c; var sz: Vector3 = t.s
		if absf(x - c.x) <= sz.x * 0.5 and absf(z - c.z) <= sz.z * 0.5 and (best.is_empty() or sz.y > float(best.s.y)): best = t
	return best

## (tests) does a City-local AABB stand entirely on `t`'s roof (inside its footprint, nothing below the roof)?
static func fits_roof(box: AABB, t: Dictionary, tol := 0.05) -> bool:
	var c: Vector3 = t.c; var sz: Vector3 = t.s
	return box.position.x >= c.x - sz.x * 0.5 - tol and box.end.x <= c.x + sz.x * 0.5 + tol \
		and box.position.z >= c.z - sz.z * 0.5 - tol and box.end.z <= c.z + sz.z * 0.5 + tol and box.position.y >= c.y + sz.y - tol
