
## tiny per-system cost meter (µs per physics tick, smoothed) — the "perf" test command reads it
static var avg := {}
static func add(key: String, us: int) -> void:
	avg[key] = lerpf(float(avg.get(key, us)), float(us), 0.05)
