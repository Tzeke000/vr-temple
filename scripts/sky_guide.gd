extends RefCounted
## THE SKY GUIDE (d7c-small-1115 — Zeke VR 11-14 22:51, looking for the third moon: "would be nice if I knew where it comes
## from — I'm not used to this world yet"). Everything is read off daynight.gd's own sky maths (sun_at / moon_at / MOONS, a
## pure function of the server-synced phase), so the guide can never disagree with the sky:
##   · lines(p) — the LIVE board: which moons are up now (where to look: compass + height), and for the others WHEN (real
##     minutes) and WHERE (compass) they rise next; by day, when the moons come out
##   · pages()  — the kiosk pages: the three moons (what to look for), where each one RISES and SETS (compass), and how the
##     night goes (their order over one night)
## Shown on a hologram kiosk beside the TEMPLE spawn (skyguide-temple-1115; was Lumen's arrival) (data/holo_content.json "sky_guide", holo_kiosk "source": "sky").
const DN := preload("res://scripts/daynight.gd")
const LOOKS := {"Verdai": "the BIG GREEN one — alive", "Ash": "the GREY one — middle size", "Cinder": "SMALL + DARK ember red — a dim red dot, easy to miss"}
const STEP := 1.0 / 1440.0          ## the search step: 1/1440 of a cycle = 10 real seconds (CYCLE_S 4 h)
const COMPASS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

## a direction (world: +X east, −Z north) → "NE" …
static func compass(v: Vector3) -> String:
	var b := fposmod(rad_to_deg(atan2(v.x, -v.z)), 360.0)
	return COMPASS[int(round(b / 45.0)) % 8]

## real minutes for a phase span
static func minutes(dp: float) -> float:
	return dp * DN.CYCLE_S / 60.0

## moon i from phase p: the next time its elevation crosses 0 going UP (rising=true) or DOWN → [dp (cycle fraction), dir at it]
static func next_cross(i: int, p: float, rising: bool) -> Array:
	var prev: float = DN.moon_at(i, p)[0]
	var q := p
	for k in 1500:
		q += STEP
		var m: Array = DN.moon_at(i, q)
		var e: float = m[0]
		if (rising and prev < 0.0 and e >= 0.0) or (not rising and prev >= 0.0 and e < 0.0):
			return [q - p, m[1]]
		prev = e
	return [INF, Vector3.ZERO]

## a short "how high": low / halfway up / high
static func height_word(elev: float) -> String:
	return "low" if elev < 15.0 else ("halfway up" if elev < 45.0 else "high")

## the live board's lines (≤ 5): the first is the headline
static func lines(p: float) -> Array:
	var sun_h: float = DN.sun_at(p)[0]
	var vis: float = DN.moons_vis(sun_h)
	var out := []
	if vis < 0.05:
		var dusk := 0.0; var q := p
		for k in 1500:
			q += STEP; dusk += STEP
			if DN.moons_vis(DN.sun_at(q)[0]) >= 0.05: break
		out.append("DAYTIME — the moons come out in %d min" % int(ceil(minutes(dusk))))
	else:
		out.append("TONIGHT'S SKY")
	for i in DN.MOONS.size():
		var nm: String = DN.MOONS[i][0]
		var m: Array = DN.moon_at(i, p)
		var e: float = m[0]
		if e >= 0.0 and vis >= 0.05:
			out.append("%s: UP in the %s, %s (%d°)" % [nm.to_upper(), compass(m[1]), height_word(e), int(round(e))])
		elif e >= 0.0:
			out.append("%s: up in the %s (shows after dusk)" % [nm.to_upper(), compass(m[1])])
		else:
			var r := next_cross(i, p, true)
			out.append("%s: rises in %d min in the %s" % [nm.to_upper(), int(ceil(minutes(r[0]))), compass(r[1])])
	return out

## the static pages (where each one rises/sets is fixed: a moon keeps its declination + hour-angle offset)
static func pages() -> Array:
	var moons_txt := []
	var where_txt := []
	var order := []
	for i in DN.MOONS.size():
		var nm: String = DN.MOONS[i][0]
		moons_txt.append("%s — %s" % [nm.to_upper(), LOOKS.get(nm, "")])
		var r := next_cross(i, 0.5, true)       # from sunset: tonight's rise
		var s := next_cross(i, 0.5 + r[0], false)
		where_txt.append("%s rises in the %s, sets in the %s" % [nm.to_upper(), compass(r[1]), compass(s[1])])
		order.append([r[0], nm, minutes(r[0])])
	order.sort_custom(func(a, b): return a[0] < b[0])
	var night := ["From SUNSET:"]
	for o in order: night.append("%s rises %s" % [str(o[1]).to_upper(), ("%d min after sunset" % int(round(o[2]))) if o[2] < 120.0 else ("%d min after sunset (late)" % int(round(o[2])))])
	night.append("A full day + night = 4 hours.")
	return [{"tab": "MOONS", "title": "MOONS", "body": "Three moons over Caelith:\n\n" + "\n".join(moons_txt)},
		{"tab": "WHERE", "title": "WHERE", "body": "\n".join(where_txt) + "\n\nThe sun VEY rises in the E."},
		{"tab": "WHEN", "title": "WHEN", "body": "\n".join(night)}]
