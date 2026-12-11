class_name Trajectory
extends RefCounted
## Version 0.3.1: the new trajectory core (the first step of Prototype 3, see the design document), ported from the Python
## prototype (solver_proto/core.py, tested on 3 December). Nothing in the game uses it for flying yet: it only draws a second
## line, "the new course", next to the old one, so that the two can be compared.
##
## The truth about the ship is ONE state: the frame body it is in the space of, a time (jd), a position (km) and a velocity (km/s)
## relative to that body, as 64-bit floats in Arrays [x, y] (a Vector2 holds only 32-bit numbers). The path is always the state flown
## forward by `propagate` (two-body motion with universal variables: ellipse, parabola or hyperbola alike). The patched conics come
## from the events of the flight: entering the sphere of influence of a child of the frame body (the state is converted to the frame
## of that body), leaving the sphere of influence of the frame body (converted to its parent) and hitting the surface.
## In 0.3.1 the ship state comes from the old legs (the leg the ship is on now) and no burns are made: the line is the course the
## ship would follow if it did nothing more (after an abort, the way it is bent by the planet it passes).
## The flight is calculated by a Job in small steps of a few milliseconds per frame (`update`), so that the game does not stall.

const DAY_S := 86400.0
const HORIZON_DAYS := 700.0        # how far ahead the course is flown at most
const STEP_MIN_S := 60.0
const STEP_MAX_S := 2.0 * DAY_S
const SPEED_MARGIN_KMS := 30.0     # added to the speed of the ship when working out how far it can go before the next check
const MAX_SEGMENTS := 12
const BUDGET_MS := 4               # milliseconds per frame that the calculation may take
const BURN_REFRESH_MS := 200       # (0.3.9) during a burn the course is flown again this often (real time)
const BURN_HORIZON_DAYS := 8.0     # and only this far ahead (the part that matters is leaving the space of the body)
const RESEED_FRACTION := 0.5       # a new calculation starts when the present time is this share of the horizon past the last start
const POINT_ANGLE := 0.1           # the drawn path has a point about every 0.1 rad of a circular orbit at that distance
const MAX_POINTS_PER_SEGMENT := 400

static var _job: Job = null
static var _key := ""
static var _result: Dictionary = {}      # {"segments": [...], "events": [...], "start": jd} of the last finished calculation
static var _cache: Dictionary = {}       # view frame id -> the drawn runs of the result
static var _burning := false             # (0.3.9) the course is being flown from the state of a burn in progress
static var _burn_ms := -1000000          # when (Time.get_ticks_msec) that calculation was last started
static var _burn_jd := -1.0              # for which game time
static var _kids_cache: Dictionary = {}  # frame id -> the children that have a sphere of influence


# ---------------------------------------------------------------- small maths on [x, y] Arrays of 64-bit floats
static func _len(a: Array) -> float:
	return sqrt(float(a[0]) * float(a[0]) + float(a[1]) * float(a[1]))


static func _dot(a: Array, b: Array) -> float:
	return float(a[0]) * float(b[0]) + float(a[1]) * float(b[1])


static func _sub(a: Array, b: Array) -> Array:
	return [float(a[0]) - float(b[0]), float(a[1]) - float(b[1])]


static func _add(a: Array, b: Array) -> Array:
	return [float(a[0]) + float(b[0]), float(a[1]) + float(b[1])]


static func _stumpff_c(z: float) -> float:
	if z > 1e-8:
		return (1.0 - cos(sqrt(z))) / z
	if z < -1e-8:
		return (cosh(sqrt(-z)) - 1.0) / (-z)
	return 0.5 - z / 24.0 + z * z / 720.0


static func _stumpff_s(z: float) -> float:
	if z > 1e-8:
		var s := sqrt(z)
		return (s - sin(s)) / (s * s * s)
	if z < -1e-8:
		var s2 := sqrt(-z)
		return (sinh(s2) - s2) / (s2 * s2 * s2)
	return 1.0 / 6.0 - z / 120.0 + z * z / 5040.0


## The state [r, v] after dt seconds on the two-body orbit through (r0, v0) round a body with gravitational parameter mu
## (km3/s2). Ellipse, parabola and hyperbola alike (universal variables, Newton's method on the universal anomaly).
## Fast path first; the result is checked (the loop converged, every number is finite, the energy is kept) and, if the check
## fails, the same state is found again with a bracketed Newton solve that always converges (B-068: the starting guess for a
## hyperbola can be almost singular for a ship falling in towards a planet, and the plain loop then returned garbage).
static var _backup_uses := 0


## (0.3.16) The fast path of propagate gives up after this many Newton steps (it needs 4 to 10 normally) and the backup takes over.
const FAST_ITERATIONS := 60
## (0.3.16) An inbound hyperbola whose velocity is within about 2.5 degrees of the radial direction (|v_radial| / |v| above this) goes straight to the
## backup: the starting guess of the fast path is bad there (the case is the entry into the sphere of influence of a target planet on a course
## that aims at a low periapsis) and the fast path used to run 100 steps before it failed.
const RADIAL_INBOUND_FRACTION := 0.999

static func propagate(r0: Array, v0: Array, mu: float, dt: float) -> Array:
	if dt == 0.0:
		return [r0.duplicate(), v0.duplicate()]
	var rn := _len(r0)
	var rv := _dot(r0, v0)
	var vr := rv / rn
	var alpha := 2.0 / rn - _dot(v0, v0) / mu
	var sm := sqrt(mu)
	if alpha < -1e-12 and rv < 0.0 and -rv / (rn * sqrt(_dot(v0, v0))) > RADIAL_INBOUND_FRACTION:
		return _propagate_backup(r0, v0, mu, dt, alpha, rn, vr, sm, "")
	var chi := sm * dt / rn
	if alpha > 1e-12:
		# (0.3.78) A fraction of an orbit (chi * sqrt(alpha) below pi) starts from sm * dt / rn, which also suits an orbit that is nearly parabolic; a longer time from sm * dt * alpha
		if absf(chi) * sqrt(alpha) >= PI:
			chi = sm * dt * alpha
	elif alpha < -1e-12:
		var a := 1.0 / alpha
		var sgn := signf(dt)
		var arg := (-2.0 * mu * alpha * dt) / (rv + sgn * sqrt(-mu * a) * (1.0 - rn * alpha))
		if arg > 0.0:
			chi = sgn * sqrt(-a) * log(arg)
	# (0.3.78) Newton's method with a bracket (the function is increasing in chi): a step that leaves the bracket is replaced by its middle (or, with no upper
	# bound yet, by a doubling). The plain loop failed for about 4% of the states of a flight (an escape orbit that is nearly parabolic, an inbound or
	# outbound hyperbola that is nearly radial; Jon's log of 0.3.77: over a thousand calls of the backup in one plan), spent all its steps and then the backup
	# solved it again; a Python mirror of 24000 such states: 0 failures, 7.1 steps on average (the plain loop: 3.8% failures, 6.6 steps).
	var converged := false
	var sg_fast := signf(dt)
	var lo := 0.0
	var hi := INF
	var ax := maxf(absf(chi), 1e-9)
	for _i in FAST_ITERATIONS:
		var fd := _universal_f(sg_fast * ax, rn, vr, alpha, sm, dt)
		var f := float(fd[0])
		var df := float(fd[1])
		if is_finite(f):
			if sg_fast * f > 0.0:
				hi = minf(hi, ax)
			else:
				lo = maxf(lo, ax)
		else:
			hi = minf(hi, ax)   # an overflow: far above the root
		var xn := NAN
		if is_finite(f) and is_finite(df) and df > 0.0:
			xn = ax - sg_fast * f / df
		if not (xn > lo and xn < hi):
			xn = 0.5 * (lo + hi) if hi < INF else 2.0 * ax + 1e-3
		var done := absf(xn - ax) < 1e-10 * maxf(1.0, xn)
		ax = xn
		if done:
			converged = true
			break
	chi = sg_fast * ax
	var why := ""
	if not converged:
		why = "no convergence"
	elif not is_finite(chi):
		why = "universal anomaly not finite"
	else:
		var out := _state_from_chi(r0, v0, mu, dt, chi, alpha, rn, sm)
		if _state_is_sane(out, r0, v0, mu, rn):
			return out
		why = "state fails the energy check"
	return _propagate_backup(r0, v0, mu, dt, alpha, rn, vr, sm, why)


## Lagrange coefficients: the state after dt for the universal anomaly chi.
static func _state_from_chi(r0: Array, v0: Array, mu: float, dt: float, chi: float, alpha: float, rn: float, sm: float) -> Array:
	var z2 := alpha * chi * chi
	var c2 := _stumpff_c(z2)
	var s2 := _stumpff_s(z2)
	var f_lagrange := 1.0 - chi * chi / rn * c2
	var g_lagrange := dt - chi * chi * chi / sm * s2
	var r := [f_lagrange * float(r0[0]) + g_lagrange * float(v0[0]), f_lagrange * float(r0[1]) + g_lagrange * float(v0[1])]
	var rr := _len(r)
	var fd := sm / (rr * rn) * (z2 * s2 - 1.0) * chi
	var gd := 1.0 - chi * chi / rr * c2
	var v := [fd * float(r0[0]) + gd * float(v0[0]), fd * float(r0[1]) + gd * float(v0[1])]
	return [r, v]


## True if the state is finite and has the energy of the starting state (the tolerance is loose: it only has to catch garbage).
static func _state_is_sane(out: Array, r0: Array, v0: Array, mu: float, rn: float) -> bool:
	var r: Array = out[0]
	var v: Array = out[1]
	for k in 2:
		if not is_finite(float(r[k])) or not is_finite(float(v[k])):
			return false
	var rr := _len(r)
	if rr <= 0.0:
		return false
	var e0 := 0.5 * _dot(v0, v0) - mu / rn
	var e1 := 0.5 * _dot(v, v) - mu / rr
	var scale := 0.5 * _dot(v0, v0) + mu / rn + 0.5 * _dot(v, v) + mu / rr
	return absf(e1 - e0) <= 1e-7 * scale


## The universal Kepler function and its derivative (the radius) for the anomaly chi.
static func _universal_f(chi: float, rn: float, vr: float, alpha: float, sm: float, dt: float) -> Array:
	var z := alpha * chi * chi
	var c := _stumpff_c(z)
	var s := _stumpff_s(z)
	var f := rn * vr / sm * chi * chi * c + (1.0 - alpha * rn) * chi * chi * chi * s + rn * chi - sm * dt
	var df := rn * vr / sm * chi * (1.0 - z * s) + (1.0 - alpha * rn) * chi * chi * c + rn
	return [f, df]


## Backup of propagate: the function is increasing in chi (its derivative is the radius), so the root is bracketed and Newton's
## steps are kept inside the bracket (bisection when a step leaves it). Always converges. Writes a line to the output each time
## it is used (the first 100 uses, then every 100th).
static func _propagate_backup(r0: Array, v0: Array, mu: float, dt: float, alpha: float, rn: float, vr: float, sm: float, why: String) -> Array:
	if why != "":   # (0.3.16) a direct call (why is empty) is the normal way for a nearly radial inbound hyperbola: no count, no line
		_backup_uses += 1
	if why != "" and (_backup_uses <= 100 or _backup_uses % 100 == 0):
		print("[Trajectory] propagate backup (bracketed Newton) used, #%d: %s; dt %.1f s, mu %.1f, r %.1f km, v %.4f km/s" % [_backup_uses, why, dt, mu, rn, _len(v0)])
	var sg := signf(dt)
	var lo := 0.0
	var hi := maxf(absf(sm * dt / rn), 1e-3)
	for _i in 200:
		var fh := _universal_f(sg * hi, rn, vr, alpha, sm, dt)
		if is_finite(float(fh[0])) and sg * float(fh[0]) > 0.0:
			break
		hi *= 2.0
	var x := sg * 0.5 * hi
	for _i in 200:
		var fd := _universal_f(x, rn, vr, alpha, sm, dt)
		var f := float(fd[0])
		var df := float(fd[1])
		var usable := is_finite(f) and is_finite(df) and df > 0.0
		if is_finite(f):
			if sg * f > 0.0:
				hi = minf(hi, absf(x))
			else:
				lo = maxf(lo, absf(x))
		var xn := x - f / df if usable else sg * 0.5 * (lo + hi)
		if not (absf(xn) > lo and absf(xn) < hi) or xn * sg <= 0.0:
			xn = sg * 0.5 * (lo + hi)
		var done := absf(xn - x) < 1e-12 * maxf(1.0, absf(xn))
		x = xn
		if done:
			break
	return _state_from_chi(r0, v0, mu, dt, x, alpha, rn, sm)


## Energy, period (INF for an open orbit) and the signed angular momentum of the orbit through (r, v).
static func elements(r: Array, v: Array, mu: float) -> Dictionary:
	var rn := _len(r)
	var h := float(r[0]) * float(v[1]) - float(r[1]) * float(v[0])
	var energy := _dot(v, v) / 2.0 - mu / rn
	var period := INF
	if energy < -1e-14:
		var a := -mu / (2.0 * energy)
		period = TAU * sqrt(a * a * a / mu)
	return {"h": h, "energy": energy, "period": period}


# ---------------------------------------------------------------- bodies and frames
static func gm_of(id: String) -> float:
	return float(GameState.bodies[id]["gm_km3_s2"])


static func radius_of(id: String) -> float:
	return float(GameState.bodies[id]["radius_km"])


## The children of a body that have a sphere of influence (the game counts a smaller one than TINY_SOI_RADII body radii as none).
static func kids_with_soi(frame_id: String) -> Array:
	if _kids_cache.has(frame_id):
		return _kids_cache[frame_id]
	var out: Array = []
	for kid in GameState.children[frame_id]:
		var soi := GameState.soi_radius_km(str(kid))
		if soi > GameState.TINY_SOI_RADII * radius_of(str(kid)):
			out.append(str(kid))
	_kids_cache[frame_id] = out
	return out


## (0.3.17) Fills the cache of kids_with_soi for every body. Called on the main thread before a calculation starts on another thread, so that the
## thread only reads the cache (the game and the thread then never write to it at the same time).
static func warm_caches() -> void:
	for id in GameState.children.keys():
		kids_with_soi(str(id))


## The sphere of influence of a body for the flight: INF for the Sun (and for a body that has none).
static func soi_of(id: String) -> float:
	var soi := GameState.soi_radius_km(id)
	return soi if (is_inf(soi) or soi > GameState.TINY_SOI_RADII * radius_of(id)) else INF


## The position of body to_id relative to body from_id (km, [x, y], 64-bit), summed along the path through their common ancestor.
static func rel_xy(from_id: String, to_id: String, jd: float) -> Array:
	if from_id == to_id:
		return [0.0, 0.0]
	var from_chain: Array = GameState._ancestors(from_id)
	var to_chain: Array = GameState._ancestors(to_id)
	var common := ""
	for id in to_chain:
		if from_chain.has(id):
			common = str(id)
			break
	var from_pos: Array = [0.0, 0.0]
	for id in from_chain:
		if str(id) == common:
			break
		from_pos = _add(from_pos, GameState._body_rel_xy(str(id), jd))
	var to_pos: Array = [0.0, 0.0]
	for id in to_chain:
		if str(id) == common:
			break
		to_pos = _add(to_pos, GameState._body_rel_xy(str(id), jd))
	return _sub(to_pos, from_pos)


## The velocity of body to_id relative to body from_id (km/s), from the positions before and after jd.
## (0.3.12) The offset is a power of two of a day (2^-12 d = 21 s): a Julian Date is a 64-bit number of days with a resolution of
## 2^-31 d (40 microseconds) near 2.47 million, so jd +- 2^-12 d is exact, while jd +- one second was rounded and the difference
## quotient had errors of about 5e-4 km/s (the speed of a planet times the rounding), which after 200 days of flight is thousands
## of km: the Newton iteration of stage 1 (the aim) of the transfers between planets stalled in the noise (B-069).
static func vel_xy(from_id: String, to_id: String, jd: float) -> Array:
	var h := 1.0 / 4096.0
	var a := rel_xy(from_id, to_id, jd - h)
	var b := rel_xy(from_id, to_id, jd + h)
	var k := 1.0 / (2.0 * h * DAY_S)
	return [(float(b[0]) - float(a[0])) * k, (float(b[1]) - float(a[1])) * k]


## The state of the ship now: the leg it is on gives the frame (the parent of the leg) and the position and velocity there;
## then the frame is changed to the smallest sphere of influence the ship is inside (a ship on its heliocentric transfer leg
## that is already close to Mars is in the space of Mars, and the new course must start there).
static func ship_state(jd: float) -> Dictionary:
	var leg: Dictionary = GameState.legs[GameState.leg_index_at(jd)]
	var segment: Dictionary = leg["segment"]
	var h := 1.0 / 65536.0   # (0.3.12) 2^-16 d = 1.3 s: an exact offset (see vel_xy)
	var a: Array = Kepler.position_xy(segment, jd - h)
	var b: Array = Kepler.position_xy(segment, jd + h)
	var k := 1.0 / (2.0 * h * DAY_S)
	var state := {"frame": str(leg["parent"]), "t": jd, "r": Kepler.position_xy(segment, jd),
			"v": [(float(b[0]) - float(a[0])) * k, (float(b[1]) - float(a[1])) * k]}
	return settle(state)


## The state of the ship as the map SHOWS it (0.3.36): a transfer leg is bent into the hyperbola round the body it leaves or reaches
## (from_hyp, to_hyp, the offsets), and ship_state gives only the bare course of the leg. Inside the sphere of influence of such a
## body the shown position and its velocity (a central difference over one minute) are the state. Elsewhere ship_state.
static func ship_state_shown(jd: float) -> Dictionary:
	var leg: Dictionary = GameState.legs[GameState.leg_index_at(jd)]
	if str(leg["kind"]) == "transfer":
		for key in ["to_body", "from_body"]:
			var body := str(leg.get(key, ""))
			if body == "" or not GameState.bodies.has(body):
				continue
			var soi := soi_of(body)
			var here: Vector2 = GameState.ship_rel(body, jd)
			if is_inf(soi) or soi <= 0.0 or here.length() >= soi:
				continue
			var h := 1.0 / 1440.0
			var a: Vector2 = GameState.ship_rel(body, jd - h)
			var b: Vector2 = GameState.ship_rel(body, jd + h)
			var k := 1.0 / (2.0 * h * DAY_S)
			return {"frame": body, "t": jd, "r": [here.x, here.y], "v": [(b.x - a.x) * k, (b.y - a.y) * k]}
	return ship_state(jd)


## Moves a state into the space of the child body whose sphere of influence it lies inside (repeatedly), or out of the space
## of its own frame body when it lies outside that sphere.
static func settle(state: Dictionary) -> Dictionary:
	for _n in 6:
		var frame := str(state["frame"])
		var jd := float(state["t"])
		var moved := false
		for kid in kids_with_soi(frame):
			var rel := _sub(state["r"], rel_xy(frame, str(kid), jd))
			if _len(rel) < soi_of(str(kid)):
				state = {"frame": str(kid), "t": jd, "r": rel, "v": _sub(state["v"], vel_xy(frame, str(kid), jd))}
				moved = true
				break
		if moved:
			continue
		var own_soi := soi_of(frame)
		if not is_inf(own_soi) and _len(state["r"]) > own_soi:
			var parent_id := str(GameState.bodies[frame]["parent"])
			state = {"frame": parent_id, "t": jd, "r": _add(state["r"], rel_xy(parent_id, frame, jd)),
					"v": _add(state["v"], vel_xy(parent_id, frame, jd))}
			continue
		break
	return state


# ---------------------------------------------------------------- the flight (a calculation done in small steps)
class Job extends RefCounted:
	var state: Dictionary
	var jd_end := 0.0
	var segments: Array = []
	var events: Array = []
	var finished := false
	var _phase := 0            # 0: start a segment, 1: scan it for events
	var _frame := ""
	var _mu := 0.0
	var _keys: Array = []      # [kind, body] for each event function: "in" (a child's sphere), "out" (our own sphere), "hit" (the surface)
	var _soi_here := INF
	var _t0 := 0.0
	var _r0: Array = []
	var _v0: Array = []
	var _tau := 0.0
	var _tau_end := 0.0
	var _step_max := Trajectory.STEP_MAX_S
	var _prev: Array = []

	func _init(start_state: Dictionary, end_jd: float) -> void:
		state = start_state
		jd_end = end_jd

	## Works for at most budget_ms milliseconds.
	func step(budget_ms: int) -> void:
		var started := Time.get_ticks_usec()
		while not finished:
			if _phase == 0:
				_begin_segment()
			else:
				_scan(started, budget_ms)
			if Time.get_ticks_usec() - started > budget_ms * 1000:
				break

	func _begin_segment() -> void:
		if segments.size() >= Trajectory.MAX_SEGMENTS or float(state["t"]) >= jd_end - 1e-9:
			finished = true
			return
		_frame = str(state["frame"])
		_mu = Trajectory.gm_of(_frame)
		_r0 = state["r"]
		_v0 = state["v"]
		_t0 = float(state["t"])
		_soi_here = Trajectory.soi_of(_frame)
		_keys = []
		for kid in Trajectory.kids_with_soi(_frame):
			_keys.append(["in", kid])
		if not is_inf(_soi_here):
			_keys.append(["out", _frame])
		_keys.append(["hit", _frame])
		_tau = 0.0
		_tau_end = (jd_end - _t0) * Trajectory.DAY_S
		_step_max = Trajectory.STEP_MAX_S
		var el := Trajectory.elements(_r0, _v0, _mu)
		var period := float(el["period"])
		if not is_inf(period):
			# a closed orbit repeats: one revolution is enough (and the checks must not skip over its periapsis)
			_tau_end = minf(_tau_end, 1.01 * period)
			_step_max = minf(_step_max, period / 60.0)
		_prev = _values_from(_r0, _t0)
		_phase = 1

	func _values_from(r: Array, jd: float) -> Array:
		var out: Array = []
		for key in _keys:
			var kind := str(key[0])
			if kind == "in":
				var rc := Trajectory.rel_xy(_frame, str(key[1]), jd)
				out.append(Trajectory.soi_of(str(key[1])) - Trajectory._len(Trajectory._sub(r, rc)))
			elif kind == "out":
				out.append(Trajectory._len(r) - _soi_here)
			else:
				out.append(Trajectory.radius_of(_frame) - Trajectory._len(r))
		return out

	func _values_at(tau: float) -> Array:
		var rv := Trajectory.propagate(_r0, _v0, _mu, tau)
		return _values_from(rv[0], _t0 + tau / Trajectory.DAY_S)

	func _scan(started: int, budget_ms: int) -> void:
		while _tau < _tau_end - 1e-6:
			if Time.get_ticks_usec() - started > budget_ms * 1000:
				return
			var rv := Trajectory.propagate(_r0, _v0, _mu, _tau)
			var speed := Trajectory._len(rv[1]) + Trajectory.SPEED_MARGIN_KMS
			var gap := INF
			for value in _prev:
				gap = minf(gap, absf(float(value)))
			var dt := clampf(0.3 * gap / speed, Trajectory.STEP_MIN_S, _step_max)
			dt = minf(dt, _tau_end - _tau)
			var tau2 := _tau + dt
			var current := _values_at(tau2)
			var hit := _find_hit(_tau, tau2, current)
			if not hit.is_empty():
				_finish_segment(float(hit["tau"]), hit)
				return
			_prev = current
			_tau = tau2
		_finish_segment(_tau_end, {})

	## The earliest event between tau_a and tau_b (a value that goes from negative to zero or more), found by bisection.
	func _find_hit(tau_a: float, tau_b: float, current: Array) -> Dictionary:
		var best := {}
		for i in _keys.size():
			if not (float(_prev[i]) < 0.0 and float(current[i]) >= 0.0):
				continue
			var low := tau_a
			var high := tau_b
			for _n in 36:
				var middle := 0.5 * (low + high)
				if float(_values_at(middle)[i]) >= 0.0:
					high = middle
				else:
					low = middle
			var rv := Trajectory.propagate(_r0, _v0, _mu, high)
			var kind := str(_keys[i][0])
			var jd := _t0 + high / Trajectory.DAY_S
			# a sphere of influence counts only when it is crossed the right way (no flicker on its edge after a change of frame)
			if kind == "in":
				var kid := str(_keys[i][1])
				var rel_r := Trajectory._sub(rv[0], Trajectory.rel_xy(_frame, kid, jd))
				var rel_v := Trajectory._sub(rv[1], Trajectory.vel_xy(_frame, kid, jd))
				if Trajectory._dot(rel_r, rel_v) >= 0.0:
					continue
			elif kind == "out":
				if Trajectory._dot(rv[0], rv[1]) <= 0.0:
					continue
			if best.is_empty() or high < float(best["tau"]):
				best = {"tau": high, "kind": kind, "body": str(_keys[i][1])}
		return best

	func _finish_segment(tau_stop: float, hit: Dictionary) -> void:
		var rv := Trajectory.propagate(_r0, _v0, _mu, tau_stop)
		var t_stop := _t0 + tau_stop / Trajectory.DAY_S
		segments.append({"frame": _frame, "t0": _t0, "t1": t_stop, "r0": _r0, "v0": _v0})
		if hit.is_empty():
			finished = true
			return
		var kind := str(hit["kind"])
		var body := str(hit["body"])
		if kind == "in":
			state = {"frame": body, "t": t_stop, "r": Trajectory._sub(rv[0], Trajectory.rel_xy(_frame, body, t_stop)),
					"v": Trajectory._sub(rv[1], Trajectory.vel_xy(_frame, body, t_stop))}
			events.append({"t": t_stop, "kind": "enters the space of", "body": body})
		elif kind == "out":
			var parent_id := str(GameState.bodies[_frame]["parent"])
			state = {"frame": parent_id, "t": t_stop, "r": Trajectory._add(rv[0], Trajectory.rel_xy(parent_id, _frame, t_stop)),
					"v": Trajectory._add(rv[1], Trajectory.vel_xy(parent_id, _frame, t_stop))}
			events.append({"t": t_stop, "kind": "leaves the space of", "body": _frame})
		else:
			events.append({"t": t_stop, "kind": "hits", "body": body})
			finished = true
			return
		_phase = 0


# ---------------------------------------------------------------- the flight as legs (0.3.2)
const FLIGHT_DAYS := 400.0   # how far ahead an aborted ship is flown when its legs are made


## The orbit segment (the format of the legs and of the body data) of the orbit through a state: an ellipse or a hyperbola,
## counter-clockwise or clockwise.
static func segment_from_state(state: Dictionary) -> Dictionary:
	var frame := str(state["frame"])
	var mu := gm_of(frame)
	var r: Array = state["r"]
	var v: Array = state["v"]
	var rn := _len(r)
	var h := float(r[0]) * float(v[1]) - float(r[1]) * float(v[0])
	var v2 := _dot(v, v)
	var rv := _dot(r, v)
	var ex := ((v2 - mu / rn) * float(r[0]) - rv * float(v[0])) / mu
	var ey := ((v2 - mu / rn) * float(r[1]) - rv * float(v[1])) / mu
	var energy := v2 / 2.0 - mu / rn
	var e := sqrt(maxf(0.0, 1.0 + 2.0 * energy * h * h / (mu * mu)))
	var omega := atan2(ey, ex) if sqrt(ex * ex + ey * ey) > 1e-9 else atan2(float(r[1]), float(r[0]))
	var nu := atan2(float(r[1]), float(r[0])) - omega
	var direction := 1.0 if h >= 0.0 else -1.0
	var a_abs := absf(mu / (2.0 * energy)) if absf(energy) > 1e-14 else 1.0e15
	var m := 0.0
	if energy >= 0.0:
		e = maxf(e, 1.0000001)
		var sinh_h := sqrt(e * e - 1.0) * sin(nu) / (1.0 + e * cos(nu))
		var hyper := asinh(sinh_h)
		m = e * sinh(hyper) - hyper
	else:
		e = minf(e, 0.9999999)
		var ecc := atan2(sqrt(1.0 - e * e) * sin(nu), e + cos(nu))
		m = ecc - e * sin(ecc)
	return {
		"epoch_jd": float(state["t"]),
		"semi_major_axis_km": a_abs,
		"eccentricity": e,
		"longitude_of_ascending_node_deg": 0.0,
		"argument_of_periapsis_deg": rad_to_deg(omega),
		"mean_anomaly_deg": rad_to_deg(m),
		"mean_motion_deg_per_day": TransferPlanner.mean_motion_deg_per_day(mu, a_abs) * direction,
	}


## The legs of a ship that flies on from its present state with no more burns, as the game keeps them (GameState.legs): one
## leg for each stretch in the space of one body. Returns [] when the old leg of the ship already is that course (it stays in
## the space it is in and meets no other body within FLIGHT_DAYS), so nothing needs to change. With force the legs are always made
## from the present state (0.3.36: an abort, where the old leg's course is bent into the capture and is not the course flown).
static func free_flight_legs(jd: float, force: bool = false, start_state: Dictionary = {}) -> Array:
	var old_parent := str(GameState.legs[GameState.leg_index_at(jd)]["parent"])
	# (0.3.82) start_state: the state of the ship in the middle of a burn that was aborted (GameState._abort_in_burn)
	var start := start_state if not start_state.is_empty() else (ship_state_shown(jd) if force else ship_state(jd))
	var job := _run_job(start, jd + FLIGHT_DAYS)
	if job.segments.is_empty():
		return []
	if not force and str(start["frame"]) == old_parent and job.events.is_empty() and _first_atmosphere_pass(job.segments).is_empty():
		return []
	# (0.3.73) The flight is made of several jobs when the ship passes through an atmosphere on an open course: at the entry the job
	# ends, the pass is flown with the aerobraking model, and the next job starts from the state the ship leaves the atmosphere in.
	var segments: Array = []
	var events: Array = []
	var lost: Dictionary = {}
	var pass_in: Dictionary = {}
	var passes := 0
	while true:
		var found: Dictionary = _first_atmosphere_pass(job.segments) if passes < MAX_FREE_PASSES else {}
		var count := job.segments.size() if found.is_empty() else int(found["index"]) + 1
		for i in count:
			var kept: Dictionary = (job.segments[i] as Dictionary).duplicate()
			if i == 0 and not pass_in.is_empty():
				kept["pass_in"] = pass_in
			if i == count - 1 and not found.is_empty():
				kept["t1"] = float(found["t_entry"])
				kept["flyby"] = found["flyby"]   # (0.3.74) the window of the pass: the ship turns its heat shield to the flight direction
			segments.append(kept)
		if found.is_empty():
			events.append_array(job.events)
			break
		events.append_array(job.events.slice(0, int(found["index"])))
		if found.has("lost"):
			lost = found["lost"]
			break
		pass_in = found["pass_in"]
		passes += 1
		job = _run_job(found["state"], jd + FLIGHT_DAYS)
		if job.segments.is_empty():
			break
	var out: Array = []
	for segment: Dictionary in segments:
		var frame := str(segment["frame"])
		var seg := segment_from_state({"frame": frame, "t": float(segment["t0"]), "r": segment["r0"], "v": segment["v0"]})
		var e := float(seg["eccentricity"])
		var a := float(seg["semi_major_axis_km"])
		var soi := soi_of(frame)
		var kind := "transfer"
		if e < 1.0 and frame != "sun" and a * (1.0 - e) > radius_of(frame) and a * (1.0 + e) <= soi:
			kind = "orbit"
		var label := ("Orbit around %s" if kind == "orbit" else "Flight around %s") % str(GameState.bodies[frame]["name"])
		var leg := {"parent": frame, "segment": seg, "t_start": float(segment["t0"]), "label": label, "kind": kind}
		if segment.has("pass_in"):
			leg["pass_in"] = (segment["pass_in"] as Dictionary).duplicate()
		if segment.has("flyby"):
			var window: Dictionary = segment["flyby"]
			leg["flyby_t"] = float(window["t"])
			leg["flyby_days"] = float(window["days"])
			leg["flyby_heat"] = float(window["heat"])
			leg["flyby_label"] = str(window["label"])
		out.append(leg)
	var last_event: Dictionary = {} if events.is_empty() else events[events.size() - 1]
	if not lost.is_empty():
		out[out.size() - 1]["hit_at"] = float(lost["t"])
		out[out.size() - 1]["hit_body"] = str(lost["body"])
		out[out.size() - 1]["hit_text"] = str(lost["text"])
		out[out.size() - 1]["hit_burn"] = bool(lost["burn"])
		out[out.size() - 1]["hit_entry"] = float(lost["t_entry"])
	elif not last_event.is_empty() and str(last_event["kind"]) == "hits":
		out[out.size() - 1]["hit_at"] = float(last_event["t"])
		out[out.size() - 1]["hit_body"] = str(last_event["body"])
	out[0]["t_start"] = jd
	return out


const MAX_FREE_PASSES := 6   # (0.3.73) passes through atmospheres that are flown in one free flight


static func _run_job(start: Dictionary, jd_end: float) -> Job:
	var job := Job.new(start, jd_end)
	var guard := 0
	while not job.finished and guard < 4000:
		job.step(200)
		guard += 1
	return job


## (0.3.73) The mean anomaly (rad) of a hyperbola with eccentricity e and semi-major axis a (positive) at the radius r, on the way in: the time
## to the periapsis is this divided by the mean motion.
static func _hyperbolic_anomaly(r: float, a: float, e: float) -> float:
	var cosh_h := maxf((r / a + 1.0) / e, 1.0)
	var h := acosh(cosh_h)
	return e * sinh(h) - h


## (0.3.73) The first pass through an atmosphere that the ship makes on an OPEN course (a fly-by of a body with an atmosphere, with the periapsis in the
## atmosphere and above the surface), in the segments of a job. A closed orbit that dips into the atmosphere is not meant: its decay is carried out
## by GameState (_ensure_decay). Returns {} if there is none, otherwise {"index", "t_entry", and either "lost" ({t, body, text, burn}) or
## "state" (the state at the exit of the atmosphere, in the same frame) and "pass_in" (the entry, the exit, the heat and the peak g for GameState)}.
static func _first_atmosphere_pass(segments: Array) -> Dictionary:
	var area := GameState.ship_shield_area_m2
	if area <= 0.0:
		return {}
	for index in segments.size():
		var segment: Dictionary = segments[index]
		var frame := str(segment["frame"])
		var body: Dictionary = GameState.bodies[frame]
		if not (body.get("atmosphere") is Dictionary):
			continue
		var atmosphere: Dictionary = body["atmosphere"]
		var mu := gm_of(frame)
		var r0: Array = segment["r0"]
		var v0: Array = segment["v0"]
		var el := elements(r0, v0, mu)
		var energy := float(el["energy"])
		if energy <= 1e-12 or _dot(r0, v0) >= 0.0:
			continue   # (a closed orbit, or the ship is already on its way out)
		var h := float(el["h"])
		var e := sqrt(maxf(1.0 + 2.0 * energy * h * h / (mu * mu), 1.0))
		var rp := h * h / (mu * (1.0 + e))
		var radius := radius_of(frame)
		var interface_r := radius + AeroBraking.interface_altitude_km(atmosphere)
		if rp >= interface_r or rp <= radius:
			continue   # (it passes above the atmosphere, or it hits the surface: the job finds that)
		var a := mu / (2.0 * energy)
		var n := sqrt(mu / (a * a * a))   # rad/s
		var m0 := _hyperbolic_anomaly(_len(r0), a, e)
		var t0 := float(segment["t0"])
		var t_peri := t0 + m0 / n / DAY_S
		if t_peri > float(segment["t1"]):
			continue   # (the ship leaves this space or meets something else before the periapsis)
		var t_entry := t0
		if _len(r0) > interface_r:
			t_entry = t0 + (m0 - _hyperbolic_anomaly(interface_r, a, e)) / n / DAY_S
		var beta := (GameState.dry_mass_kg() + GameState.ship_fuel_kg) / (AeroBraking.DRAG_COEFFICIENT * area)
		var nose := sqrt(area / PI)
		var result := AeroBraking.simulate_pass(mu, radius, atmosphere, rp - radius, energy, beta, nose, 4.0)
		var body_name := str(body["name"])
		var flyby := {"t": t_peri, "days": maxf(float(result.get("seconds", 0.0)) / DAY_S, 60.0 / DAY_S), "label": "Atmosphere of %s" % body_name,
				"heat": 1.0 if result.has("crash") else GameState.heat_effect_strength(float(result.get("peak_flux_mw_m2", 0.0)))}
		if result.has("crash"):
			return {"index": index, "t_entry": t_entry, "flyby": flyby, "lost": {"t": t_peri, "body": frame, "burn": true, "t_entry": t_entry,
					"text": "Ship lost: it burned up in the atmosphere of %s." % body_name}}
		var new_energy := float(result["energy"])
		if new_energy < 0.0 and AeroBraking.apoapsis_from_energy(mu, rp, new_energy) <= interface_r:
			return {"index": index, "t_entry": t_entry, "flyby": flyby, "lost": {"t": t_peri, "body": frame, "burn": true, "t_entry": t_entry,
					"text": "Ship lost: it slowed down too much in the atmosphere of %s and could not get out of it again." % body_name}}
		# The state at the periapsis after the pass (the periapsis stays where it was, the speed is the one of the new energy), flown on to the exit.
		var rv := _dot(r0, v0)
		var v2 := _dot(v0, v0)
		var rn := _len(r0)
		var ex := ((v2 - mu / rn) * float(r0[0]) - rv * float(v0[0])) / mu
		var ey := ((v2 - mu / rn) * float(r0[1]) - rv * float(v0[1])) / mu
		var e_len := sqrt(ex * ex + ey * ey)
		var e_hat: Array = [ex / e_len, ey / e_len]
		var way := 1.0 if h >= 0.0 else -1.0
		var speed := sqrt(maxf(2.0 * (new_energy + mu / rp), 0.0))
		var r_p: Array = [float(e_hat[0]) * rp, float(e_hat[1]) * rp]
		var v_p: Array = [-float(e_hat[1]) * speed * way, float(e_hat[0]) * speed * way]
		var half_s := 0.5 * float(result["seconds"])
		var exit_rv := propagate(r_p, v_p, mu, half_s)
		var t_exit := t_peri + half_s / DAY_S
		return {"index": index, "t_entry": t_entry, "flyby": flyby,
				"state": {"frame": frame, "t": t_exit, "r": exit_rv[0], "v": exit_rv[1]},
				"pass_in": {"t_entry": t_entry, "t": t_exit, "heat": float(result["heat_mj_m2"]), "g": float(result["peak_g"]), "done": false}}
	return {}


# ---------------------------------------------------------------- managing the calculation
## Called every frame by the orbit map while the new course is switched on: starts a calculation when the ship's leg has
## changed (or the old one has got old) and gives it a few milliseconds.
static func update(jd: float) -> void:
	# (0.3.9) During a burn into or out of an open orbit the course is the one the ship would follow if the burn stopped now:
	# flown from the state of the burn, about five times a second, for a few days only. The line of the last finished
	# calculation stays on the screen until the next one is finished.
	var burn := GameState.burn_state_at(jd)
	if not burn.is_empty():
		var now := Time.get_ticks_msec()
		if not _burning:
			_burning = true
			_burn_ms = -1000000
			_burn_jd = -1.0
			_job = null
		if now - _burn_ms >= BURN_REFRESH_MS and absf(jd - _burn_jd) > 1.0e-9:
			_burn_ms = now
			_burn_jd = jd
			_job = Job.new(burn, jd + BURN_HORIZON_DAYS)
		if _job != null:
			_job.step(2 * BUDGET_MS)
			if _job.finished:
				_result = {"segments": _job.segments, "events": _job.events, "start": jd}
				_cache.clear()
				_job = null
		return
	if _burning:
		_burning = false
		_key = ""   # the normal calculation starts again
		_job = null
	var leg_index := GameState.leg_index_at(jd)
	var key := "%d|%d|%s|%s" % [leg_index, GameState.legs.size(), str(GameState.legs[leg_index]["parent"]), GameState.ship_context_id]
	if key != _key:
		_key = key
		_result = {}
		_cache.clear()
		_job = Job.new(ship_state(jd), jd + HORIZON_DAYS)
	elif _job == null and not _result.is_empty() and jd > float(_result["start"]) + RESEED_FRACTION * HORIZON_DAYS:
		_job = Job.new(ship_state(jd), jd + HORIZON_DAYS)
	if _job != null:
		_job.step(BUDGET_MS)
		if _job.finished:
			_result = {"segments": _job.segments, "events": _job.events, "start": float(_job.segments[0]["t0"]) if not _job.segments.is_empty() else jd}
			_cache.clear()
			_job = null


static func clear() -> void:
	_burning = false
	_job = null
	_key = ""
	_result = {}
	_cache.clear()


## The lines about the new course for the info text of the orbit map.
static func summary_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	if _result.is_empty():
		lines.append("New course (test): calculating...")
		return lines
	var parts: PackedStringArray = []
	var shown := 0
	for event: Dictionary in _result["events"]:
		if shown >= 3:
			break
		parts.append("%s %s in %.1f d" % [str(event["kind"]), str(GameState.bodies[str(event["body"])]["name"]), float(event["t"]) - GameState.time_jd])
		shown += 1
	lines.append("New course (test): %s" % ("; ".join(parts) if not parts.is_empty() else "no change of space within %.0f days" % HORIZON_DAYS))
	return lines


# ---------------------------------------------------------------- drawing
## The new course relative to the body view_frame, as runs of points: [{"pts": PackedVector2Array (km, y up), "t": PackedFloat64Array (jd)}].
## A run ends where the course leaves max_radius_km of the frame body (a far point would not draw properly). Calculated once for each
## view frame and kept until the course changes.
static func runs_for(view_frame: String, max_radius_km: float) -> Array:
	if _result.is_empty():
		return []
	if _cache.has(view_frame):
		return _cache[view_frame]
	var runs: Array = []
	for segment: Dictionary in _result["segments"]:
		var frame := str(segment["frame"])
		var mu := gm_of(frame)
		var t0 := float(segment["t0"])
		var tau_end := (float(segment["t1"]) - t0) * DAY_S
		var tau := 0.0
		var pts: Array = []     # (plain Arrays: a packed array inside a Dictionary is copied when it is cast, and the points were lost)
		var times: Array = []
		var count := 0
		while count <= MAX_POINTS_PER_SEGMENT:
			var rv := propagate(segment["r0"], segment["v0"], mu, tau)
			var r: Array = rv[0]
			var jd := t0 + tau / DAY_S
			var rel: Array = r if frame == view_frame else _add(r, rel_xy(view_frame, frame, jd))
			if _len(rel) <= max_radius_km:
				pts.append(Vector2(float(rel[0]), float(rel[1])))
				times.append(jd)
			elif not pts.is_empty():
				runs.append({"pts": PackedVector2Array(pts), "t": PackedFloat64Array(times)})
				pts = []
				times = []
			if tau >= tau_end:
				break
			var rn := _len(r)
			var dt := clampf(POINT_ANGLE * sqrt(rn * rn * rn / mu), 30.0, DAY_S * 20.0)
			if frame != view_frame:
				# seen from another body the line must have points where it passes that body, however far it is from its own centre
				var gap := maxf(_len(rel) - max_radius_km, 0.2 * max_radius_km)
				dt = minf(dt, maxf(30.0, 0.3 * gap / (_len(rv[1]) + 1.0)))
			tau = minf(tau + dt, tau_end)
			count += 1
		if not pts.is_empty():
			runs.append({"pts": PackedVector2Array(pts), "t": PackedFloat64Array(times)})
	_cache[view_frame] = runs
	return runs
