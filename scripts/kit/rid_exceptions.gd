extends RefCounted
## (gfenergy-1124, DK-GF-13 "revolver unresponsive after reload" + Zeke's 11-23 client log: a 340 MB flood of engine errors
## `body_remove_collision_exception` / `body_get_object_instance_id: Parameter "body" is null` from 22:28 on) RID-LEVEL COLLISION
## EXCEPTIONS THAT OUTLIVE THEIR BODY. The gun's load port (firearm.gd _shell_ex), every magwell and rail socket (_ex) except an item
## that comes near — at the PhysicsServer level, keyed by RID — and drop it when the item moves away. But a DRAWN round / mag / speed
## loader is FREED when it loads or goes home (ammo.gd despawn): it never "moves away", so its dead RID stayed in the gun's exception
## list for good — every get_collision_exceptions() on that gun (prop_guard, finger boxes: per tick) then logs an engine error per dead
## RID per call, and the let-go cleanup's (rid, gun) call errors on the freed side. ONE rule for every such table:
##   add(table, owner_rid, item)  — except both ways, remember the item's INSTANCE id
##   drop(table, owner_rid, rid)  — remove both ways if the item still exists, else only the owner's side (the dead side is gone)
##   purge(table, owner_rid)      — every entry whose item is gone: the owner's side removed, the entry forgotten (call every tick)
## Guard: harness unit/gfenergy_unit.gd R1 (every exception table in the game, an excepted item freed ⇒ 0 engine errors, 0 dead RIDs).
static func add(table: Dictionary, owner_rid: RID, item: Object) -> void:
	var rid: RID = item.get_rid()
	if table.has(rid): return
	PhysicsServer3D.body_add_collision_exception(owner_rid, rid); PhysicsServer3D.body_add_collision_exception(rid, owner_rid)
	table[rid] = item.get_instance_id()

static func drop(table: Dictionary, owner_rid: RID, rid: RID) -> void:
	if not table.has(rid): return
	var alive := is_instance_id_valid(int(table[rid]))
	PhysicsServer3D.body_remove_collision_exception(owner_rid, rid)
	if alive: PhysicsServer3D.body_remove_collision_exception(rid, owner_rid)
	table.erase(rid)

static func purge(table: Dictionary, owner_rid: RID) -> int:
	var n := 0
	for rid in table.keys():
		if is_instance_id_valid(int(table[rid])): continue
		PhysicsServer3D.body_remove_collision_exception(owner_rid, rid); table.erase(rid); n += 1
	return n

static func drop_all(table: Dictionary, owner_rid: RID) -> void:
	for rid in table.keys(): drop(table, owner_rid, rid)
