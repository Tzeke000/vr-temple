class_name SetupFlow extends RefCounted
## FIRST-LAUNCH SETUP (friends-1103, Zeke 11-03: "the first launch runs a VR setup wizard — choose avatar, make username,
## calibrate height and other stuff, with button layouts that make sense"). The wizard's STATE MACHINE + the checks, no UI
## (setup_wizard.gd draws it; harness/unit/setup_unit.gd drives this headless). Steps, in order:
##   welcome → name → avatar → body → comfort → controls → share → done
## (perf-1104) "share": opt in to anonymous performance reports (perf_report.gd) — No is pre-picked, Next keeps it
## Back goes one step back (never past welcome), Next only when the step is valid (the name step needs a good name), Skip
## (body only) moves on with nothing measured, "Skip setup" (any step) ends it keeping what was already applied.
## The same steps flat and in VR; what a step SHOWS differs (VR: measure your height / snap turn / Touch buttons;
## desktop: a height slider / mouse feel / the keyboard).

const VERSION := 1                                  ## bump to show a changed wizard again to everyone (Settings setup/version)
const STEPS := ["welcome", "name", "avatar", "body", "comfort", "controls", "share", "done"]
const SKIPPABLE := ["body"]                         ## steps with their own Skip (nothing measured)
const TITLES := {"welcome": "Welcome", "name": "Your name", "avatar": "Your avatar", "body": "Your height",
	"comfort": "Comfort", "controls": "Controls", "share": "Sharing", "done": "All set"}

## ---- usernames: what other players see over your head. Identity still comes from the INVITE (net.gd: the server
## decides who you are; this is a display name the server may refuse — then you show as your invite name).
const NAME_MIN := 2
const NAME_MAX := 16
const NAME_RE := "^[A-Za-z0-9][A-Za-z0-9 _-]*$"
## words nobody may wear (case-insensitive) — the server adds owner names + every other invite's name + who's online
const RESERVED := ["iris", "server", "admin", "host", "guest", "moderator", "mod", "system", "everyone", "nobody", "player", "you", "me"]

## "" = a good name, else what to tell the player (one short line)
static func name_error(n: String) -> String:
	var s := n.strip_edges()
	if s.length() < NAME_MIN: return "At least %d characters" % NAME_MIN
	if s.length() > NAME_MAX: return "At most %d characters" % NAME_MAX
	if RegEx.create_from_string(NAME_RE.replace("$", "\\z")).search(s) == null:
		return "Letters, numbers, space, _ and - only (start with a letter or number)"
	if "  " in s: return "No double spaces"
	if s.to_lower() in RESERVED: return "\"%s\" is reserved — pick another" % s
	return ""

## the name as it's saved/sent: trimmed (the checks above passed)
static func clean_name(n: String) -> String:
	return n.strip_edges()

## ---- invite keys (the installer asks for one; Settings ▸ Online takes one): net.gd make_invite() = 3 groups of 6 from
## net.gd _new_code()'s alphabet (no 0/O/1/I), e.g. ABCDEF-GHJKLM-NPQRST. Typed keys are forgiving: lower case, spaces,
## no dashes all normalise to the canonical form.
const KEY_ABC := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
static func normalize_key(k: String) -> String:
	var s := k.strip_edges().to_upper().replace(" ", "").replace("-", "")
	if s.length() != 18: return k.strip_edges().to_upper()
	return "%s-%s-%s" % [s.substr(0, 6), s.substr(6, 6), s.substr(12, 6)]

static func key_error(k: String) -> String:
	var s := normalize_key(k)
	if s == "": return "Paste the invite key you were sent"
	if RegEx.create_from_string("^[A-Z0-9]{6}-[A-Z0-9]{6}-[A-Z0-9]{6}\\z").search(s) == null:
		return "An invite key is 18 letters/numbers, like ABCDEF-GHJKLM-NPQRST"
	for ch in s.replace("-", ""):
		if not ch in KEY_ABC: return "\"%s\" can't be in a key (0/O and 1/I aren't used) — check the key you were sent" % ch
	return ""

## ---- the machine
var vr := false
var i := 0
var done := false                                   ## finished (the last Next) or skipped
var skipped := false                                ## ended with "Skip setup"
var skipped_steps := []                             ## steps passed with their own Skip
var name_text := ""                                 ## what's typed on the name step (validated on Next)
var trail := []                                       ## every transition (tests): "next:name", "back:welcome", "refused:name", …

func _init(vr_ := false, name_ := "") -> void:
	vr = vr_; name_text = name_

func step() -> String: return STEPS[i]
func title() -> String: return TITLES[step()]
func is_first() -> bool: return i == 0
func is_last() -> bool: return i == STEPS.size() - 1
## "Step 2 of 6" (welcome and done aren't counted)
func progress() -> String:
	if step() in ["welcome", "done"]: return ""
	return "Step %d of %d" % [i, STEPS.size() - 2]

## why Next is disabled here ("" = it isn't)
func block_reason() -> String:
	if step() == "name": return name_error(name_text)
	return ""

func can_next() -> bool: return not done and block_reason() == ""
func can_back() -> bool: return not done and i > 0 and not is_last()
func can_skip_step() -> bool: return not done and step() in SKIPPABLE

## Next → the step we're on now. On the last step it finishes.
func next() -> String:
	if done: return step()
	if not can_next():
		trail.append("refused:" + step()); return step()
	if is_last():
		done = true; trail.append("finish"); return step()
	i += 1; trail.append("next:" + step())
	return step()

func back() -> String:
	if can_back():
		i -= 1; trail.append("back:" + step())
	return step()

func skip_step() -> String:
	if not can_skip_step(): return step()
	skipped_steps.append(step()); trail.append("skip:" + step())
	i += 1
	return step()

## "Skip setup": ends here; what earlier steps applied stays
func skip_all() -> void:
	if done: return
	done = true; skipped = true; trail.append("skip_all:" + step())

## jump (tests / "edit" links on the done page) — only backwards or to a step already passed
func go(s: String) -> String:
	var k := STEPS.find(s)
	if k >= 0 and k <= i and not done: i = k; trail.append("go:" + s)
	return step()
