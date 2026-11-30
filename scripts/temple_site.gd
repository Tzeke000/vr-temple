class_name TempleSite
extends RefCounted
## (tmove9d-1127, DK-127, Zeke 11-27: "you just copy and paste it 800 m north, nothing crazy") THE TEMPLE'S PLACE IN THE
## WORLD — the one source of truth. The whole temple area (the big temple, its yard, the 3 element courts + gyms, statues,
## the armory, playground, gallery, avatar room, barracks, hub, NPC spots, the spawn) is built in its own TEMPLE FRAME
## (the old layout, centre = 0) and placed at AT. Every world position of a temple-area thing is AT + its local spot; the
## grep-lint harness unit/temple_site_unit.gd fails on a temple-frame world coordinate that skips AT.
## "North" here is the master plan's (lumen_master3_1107.png): AWAY from Lumen = world +Z (Lumen lies at z < −68).
const AT := Vector3(0.0, 0.0, 800.0)

## world → temple frame (e.g. "how far from the temple centre", "face the temple centre")
static func local(world: Vector3) -> Vector3: return world - AT

## (fix9d1-1128) SAVED world positions follow the temple: a spot saved inside the yard of the temple as it stood THEN (`was`, the
## site the save recorded — files from before tmove9d have none ⇒ the origin) comes back at the same temple-frame spot now. Anything
## else (Lumen, the wilds) stays. Builds made in the old yard otherwise sat 800 m from the temple, sent "home" every check (props KILL_R).
static func carry(p: Vector3, was: Vector3, yard_r := 110.0) -> Vector3:
	return p + (AT - was) if Vector2(p.x - was.x, p.z - was.z).length() < yard_r else p
## (fix9d2-1128) the OLD temple core — empty ground round the world origin since the move. A world target there is a temple-frame
## spot that skipped AT (water's tub, furniture's spots: suites ran 800 m from their props) ⇒ the offline bot refuses it
## (rig_iris _handle) so a stale test fails loudly and names itself. Lumen's south edge (z ≈ −68) stays outside OLD_R.
const OLD_R := 50.0
static func stale(p) -> bool:
	return p is Array and p.size() == 3 and AT.length() > 2.0 * OLD_R and Vector2(float(p[0]), float(p[2])).length() < OLD_R
