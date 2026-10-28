extends Node3D
## SOCKET / DOCK (10-24, built for Zeke's precursor ENERGY CELL — the POWER ALTAR (relics.gd) uses one at its receptacle,
## listens to its signals; the relic torches use it for their wall brackets too). A magnetic receptacle, VR-socket style.
##  · Its SEAT is this node: a plug goes IN along the seat's −Y (+Y = straight out of the socket).
##  · A prop takes part when it has meta "plug_tag" == my `tag` and meta "plugs" = [{"at": Vector3, "dir": Vector3}, …] in its
##    own frame: `at` = the plug's tip, `dir` = the way that plug points OUT of the prop (a cell's bottom prongs point −Y, its
##    top prongs +Y — either end fits).
##  · Held and brought within SNAP_R (plug roughly pointing in): a gentle MAGNETIC tug toward the seat.
##  · Let go within SNAP_R: it SNAPS in — a short glide onto the seat, plug aligned, its spin about the axis kept — and is
##    DOCKED: frozen there on every peer (prop.docked; Props keeps a docked prop frozen through ownership changes).
##  · Grab it: it comes out (undocks) and won't re-snap until it has left the socket's reach once.
##  · Signals docked(prop) / undocked(prop); `seated` is what's in it (null = empty) — the altar reads that.
## AUTHORITY: whoever simulates the prop (offline me / the server at rest / the holder) decides the snap; every other peer
## RECOGNISES a prop sitting on the seat and marks it docked too, so a later owner keeps it frozen.
signal docked(prop)
signal undocked(prop)

var tag := "energy_cell"
var snap_r := 0.14                ## m: plug tip ↔ seat distance that catches it
var pull_n := 30.0                ## N: the magnetic tug on a held prop (at the seat; fades to 0 at SNAP_R)
var glide_s := 0.18
var max_speed := 3.0              ## faster than this it flies past (a throw through the socket doesn't catch)
var seated = null
var snaps := 0                    ## (tests) how many times something snapped in
var _glide := -1.0
var _from: Transform3D
var _to: Transform3D
var _rearm := {}                  ## prop id → true: just pulled out; must leave 1.6 × SNAP_R before it can snap again
var _rel := Transform3D()         ## the seated prop's pose relative to me — a socket on something that MOVES (a mic stand
var _rel_ok := false              ##   you drag, a gun mount on a drone) carries what's seated in it along
var _cands: Array = []
var _scan_t := 0.0
## (10-27, Zeke+Vale spec §7 P1 "when the stand is moved the mic LAGS"): the seated prop was re-placed from my
## _physics_process — which runs BEFORE the physics step moves my parent, so it trailed one tick behind; and on every other
## peer it only moved when its owner's (the server's) network state arrived — a round trip + 150 ms of playback behind the
## player dragging the stand. Now a docked prop is RIGIDLY ATTACHED: a RemoteTransform3D on the seat pushes my exact pose
## onto it the instant my transform changes (Godot syncs a body's node transform right after the physics step), on EVERY
## peer, and the prop ignores network playback while it's carried (prop.dock_carrier).
var _carry: RemoteTransform3D

func _mine(p) -> bool:
	return not Net.online() or p.owner_peer == Props.my_id()

static func _held(p) -> bool:
	return p.is_picked_up() or p.get("desktop_held") == true

## the plug of `p` nearest the seat that points INTO the socket: [distance, plug] ([INF, null] = none)
func plug_of(p) -> Array:
	var best := [INF, null]
	var down := -global_basis.y.normalized()
	for pl in p.get_meta("plugs", []):
		var dir_w: Vector3 = (p.global_basis * (pl.dir as Vector3)).normalized()
		if dir_w.dot(down) < 0.5: continue                      # within ~60° of straight in
		var d: float = (p.global_transform * (pl.at as Vector3)).distance_to(global_position)
		if d < best[0]: best = [d, pl]
	return best

## where `p` sits when seated by plug `pl`: plug direction turned onto the seat axis (shortest arc), tip on the seat
func seat_pose(p, pl) -> Transform3D:
	var dir_w: Vector3 = (p.global_basis * (pl.dir as Vector3)).normalized()
	var down := -global_basis.y.normalized()
	var b: Basis = p.global_basis.orthonormalized()
	if dir_w.dot(down) < 0.9999:
		var ax := dir_w.cross(down)
		if ax.length() > 1e-6: b = Basis(ax.normalized(), dir_w.angle_to(down)) * b
	return Transform3D(b, global_position - b * (pl.at as Vector3))

func _physics_process(delta: float) -> void:
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 1.0
		_cands = Props._props.values().filter(func(q): return str(q.get_meta("plug_tag", "")) == tag)
	if seated != null: _hold_seated(delta); return
	for p in _cands:
		if not is_instance_valid(p) or p.get_meta("broken", false): continue
		var pb := plug_of(p)
		var d: float = pb[0]
		if _rearm.has(p.prop_id):
			if d > snap_r * 1.6 or pb[1] == null: _rearm.erase(p.prop_id)
			continue
		if pb[1] == null or d > snap_r: continue
		if not _mine(p):
			# someone else simulates it: recognise it once it really sits on the seat (their snap reached me)
			if d < 0.012 and not _held(p) and (seat_pose(p, pb[1]).basis.y - p.global_basis.y).length() < 0.03: _dock(p, false)
			continue
		if _held(p):
			if p.get("phys_hold") == true:                        # the magnet pulls at the plug (you feel it tug)
				var tip: Vector3 = p.global_transform * (pb[1].at as Vector3)
				p.apply_force((global_position - tip).normalized() * pull_n * (1.0 - d / snap_r), tip - p.global_position)
			continue
		if p.linear_velocity.length() > max_speed: continue
		_to = seat_pose(p, pb[1]); _from = p.global_transform
		_glide = 0.0
		_dock(p, true)
		return

func _dock(p, simulate: bool) -> void:
	seated = p
	p.docked = true
	if not simulate: _attach(p)                                    # someone else's snap reached me: carry it from here on
	if simulate:
		p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		p.freeze = true
		p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
		snaps += 1
		Impacts.play(global_position, "metal", 2.0, 0.25, 0.05)       # clunk
	docked.emit(p)

func _undock(p, rearm: bool) -> void:
	_detach()
	seated = null; _glide = -1.0; _rel_ok = false
	if is_instance_valid(p):
		p.docked = false
		if rearm: _rearm[p.prop_id] = true
		if not _held(p): Props._apply_owner(p, p.owner_peer)      # back to normal freezing (a follower stays frozen)
	undocked.emit(p)

func _hold_seated(delta: float) -> void:
	var p = seated
	if not is_instance_valid(p) or p.get_meta("broken", false): _undock(p, false); return
	if _held(p): _undock(p, true); return                         # grabbed: it comes out
	if not p.docked: _undock(p, true); return                      # moved out by a reset / teleport: let it go (don't drag it back)
	if not _mine(p):
		_glide = -1.0
		# a PLAYER owns it now (owners change only on a grab / a throw — at rest the server keeps it): they took it out.
		# (The old test — it no longer sits on the seat — can't fire while I carry it rigidly.)
		if p.owner_peer != 1 and p.owner_peer != Props.my_id(): _undock(p, false); return
		if _carry == null or not is_instance_valid(_carry): _attach(p)
		return
	if _glide >= 0.0:                                               # snapping in: glide onto the seat
		_glide += delta
		var k: float = clamp(_glide / glide_s, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		p.global_transform = _from.interpolate_with(_to, k)
		if _glide >= glide_s:
			_glide = -1.0; p.global_transform = _to
			_attach(p)
			Props.snap(p)                                          # followers land exactly on the seat
		return
	if _carry == null or not is_instance_valid(_carry): _attach(p)    # (a socket that started with it seated, or re-owned)
	var want: Transform3D = global_transform * _rel
	if not want.origin.is_equal_approx(p.global_position) or not want.basis.is_equal_approx(p.global_basis):
		p.global_transform = want; _to = want                      # I moved (my parent did): carry the seated prop along
	if not p.freeze:                                                # ownership came to me and something unfroze it: re-seat
		var pb := plug_of(p)
		if pb[1] != null: _to = seat_pose(p, pb[1])
		p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; p.freeze = true
		p.global_transform = _to

func _attach(p) -> void:
	_detach()
	_rel = global_transform.affine_inverse() * p.global_transform; _rel_ok = true
	_carry = RemoteTransform3D.new(); _carry.name = "Carry"; _carry.update_scale = false
	add_child(_carry); _carry.transform = _rel; _carry.remote_path = _carry.get_path_to(p)
	p.dock_carrier = self

func _detach() -> void:
	if _carry and is_instance_valid(_carry): _carry.queue_free()
	_carry = null
	if seated != null and is_instance_valid(seated) and seated.get("dock_carrier") == self: seated.dock_carrier = null

## (tests, bug pass 5) what a player SEES: the worst plug↔seat gap at frame time (_process runs after every physics tick of
## the frame and their transform flush, right before drawing). A ctl read lands INSIDE a physics tick — between a followed
## stand's playback move and the RemoteTransform's push — so it can show the mic a tick out of its clip that nobody sees.
var seen_gap_max := 0.0
func _ready() -> void:
	set_process(false)                                            # only while a test watches (watch_gap)
func watch_gap(on: bool) -> void:
	seen_gap_max = 0.0; set_process(on)

func _process(_d: float) -> void:
	if seated != null and is_instance_valid(seated):
		var pb := plug_of(seated)
		if pb[1] != null: seen_gap_max = maxf(seen_gap_max, pb[0])

func state() -> Dictionary:
	var out := {"tag": tag, "seated": seated.prop_id if seated != null and is_instance_valid(seated) else "", "snaps": snaps,
		"seat": [snappedf(global_position.x, 0.001), snappedf(global_position.y, 0.001), snappedf(global_position.z, 0.001)]}
	if seated != null and is_instance_valid(seated):
		var pb := plug_of(seated)
		out["plug_gap_m"] = snappedf(pb[0], 0.0001) if pb[1] != null else -1.0
		out["frozen"] = seated.freeze
	out["seen_gap_max"] = snappedf(seen_gap_max, 0.0001)
	return out
