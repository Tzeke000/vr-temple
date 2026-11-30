extends RefCounted
## NO CASTING DURING CALIBRATION (d7a-calibcast-1115, DEPLOY 7A, Zeke 11-15: "No cal first, then when it's done you can cast
## again"). THE one gate every caster on the client consults (power_web_vr.gd ticks it once per physics tick; every power
## reads `blocked` / `hand_ok(i)` from it — never its own calibration check). Pure logic: no nodes, so
## harness/unit/calibcast7a_unit.gd drives it with numbers.
##   · `calibrating` comes from rig_xr.calibrating(): the wrist menu's Calib page is OPEN (shown), or a calibration step runs
##     (full body, floor 10 s, the FBT tracker pose).
##   · START edge  ⇒ event "start": the caller cancels every held charge / jet / stream (exactly as a power switch — nothing
##     is cast, a READY charge does NOT fire) and tells the server (powers.gd set_calibrating — the server refuses casts too).
##   · while it runs ⇒ blocked: no power reads the hands.
##   · END edge    ⇒ event "end": the caller clears the pose recognizer (earth) and tells the server. A hand whose trigger
##     (or grip) is still HELD at the end is SPENT until it lets go — a squeeze made during calibration never becomes a cast
##     the instant it ends (BONELAB/B&S: a menu-held trigger never fires on menu close; the press has to be NEW).

const RELEASE := 0.35                    ## a hand is free again once trigger AND grip are below this (power_cast.RELEASE)

var blocked := false                     ## calibration running (or the Calib page open): no casting at all
var spent := [false, false]              ## per hand: held through the end of calibration — no new cast till released
var starts := 0                          ## (tests) how many times it closed
var ends := 0                            ## (tests) how many times it opened again

## one tick: `cal` = calibrating now; `held` = [h0, h1], each max(trigger, grip) of that hand. Returns "start" | "end" | "".
func tick(cal: bool, held: Array) -> String:
	var ev := ""
	if cal and not blocked:
		blocked = true; starts += 1; ev = "start"
	elif not cal and blocked:
		blocked = false; ends += 1; ev = "end"
		for i in 2: spent[i] = float(held[i]) >= RELEASE
	for i in 2:
		if spent[i] and float(held[i]) < RELEASE: spent[i] = false
	return ev

## may hand i start a NEW cast this tick?
func hand_ok(i: int) -> bool: return not blocked and not bool(spent[i])

## may any power read the hands at all (poses included)?
func open() -> bool: return not blocked
