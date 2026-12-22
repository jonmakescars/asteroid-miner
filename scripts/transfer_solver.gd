class_name TransferSolver
extends RefCounted
## Version 0.3.4 (step 5a of the build order of Prototype 3): a transfer between a planet and its moon, Earth to Moon and Moon to Earth,
## planned with the new trajectory core (Trajectory), from the STATE of the ship in its parking orbit. Ported from the Python prototype
## (solver_proto/proto2.py, which mirrors this file step by step and was tested for both directions and both senses of the orbit).
##
## The steps: (1) a cheap search: a Lambert arc (two-body, in the frame of the planet) for a grid of departure times (within about one
## orbit of the ship) and flight times gives the cheapest pair; a second, finer grid refines it. (2) The first burn: from the planet
## orbit the burn is the one onto the Lambert arc; from the moon orbit it is the cheapest escape burn (time and direction within one
## orbit) onto the asymptote the arc needs. (3) The burn is corrected by Newton's method (two numbers, the burn vector) until the
## ship, flown through the spheres of influence with the full propagation, passes the target at the periapsis that was asked for.
## (4) The capture burn at that periapsis puts it into the target orbit. The result is a plan in the format of the game; the flight is
## stored as legs (one for each stretch in the space of one body: for example a transfer orbit round Earth and a hyperbola round the
## Moon), see plan["flight_legs"]. All vectors are 64-bit [x, y] Arrays; times are Julian Dates (days).

const DAY_S := 86400.0
const DEP_SAMPLES := 36            # departure times in the first grid (over 1.2 orbits of the ship)
const TOF_SAMPLES := 8             # flight times in the first grid
const TOF_MIN_DAYS := 2.5
const TOF_MAX_DAYS := 6.0
const REFINE_DEP_SAMPLES := 16
const REFINE_TOF_SAMPLES := 8
const SIB_WINDOW_DAYS := 800.0     # planet to planet: the departure is searched over this many days (a bit more than a synodic period)
const SIB_DEP_SAMPLES := 50
const SIB_TOF_SAMPLES := 12
const SIB_TOF_MIN_DAYS := 120.0
const SIB_TOF_MAX_DAYS := 330.0
const FLIGHT_MARGIN_SIB_DAYS := 40.0
const ESCAPE_FLIGHT_DAYS := 12.0   # stage 1 of a planet transfer: the ship is flown this long after the burn (out of the planet's sphere of influence)
const AIM_TOLERANCE_KM := 20.0
## (0.3.28) The result of the last propulsive plan (the reference plan of the aerobraking planner), for a warm start of the plan with aerobraking that
## follows it: {"key", "t_dep", "tof_days", "burn_state", "dv"} (TransferSolver.plan), or {"key", "tof_days", "dv"[, "burn_state"]} (FlightPlanner).
static var _warm: Dictionary = {}
static var _fallback_steps := 0   # (0.3.62) how often an option was dropped from the grid in this calculation because its flight could not be aimed
static var _excluded: Array = []   # (0.3.62) those options (departure, flight time) of this calculation only; cleared by plan()
const FALLBACK_MAX_STEPS := 8
const CORRECTION_MIN_KMS := 0.03   # (0.3.70) an option whose first burn comes out more than this (30 m/s) above its estimate is priced with the real burn
static var _corrections: Array = []   # (0.3.70) {"t_dep", "tof_days", "delta"}: real minus estimated first burn of options that were solved; cleared by plan()
const MOON_VINF_SAMPLES_GRID := 72     # (0.3.67) the directions tried by FlightPlanner._moon_vinf for each option of the grid (360 for the plan itself)
static var _extra_excluded: Array = []   # (0.3.65) options (t_dep, tof_days of the first grid) left out by the caller: their aerobraking turned out not to work
static var dep_limit_jd := INF           # (0.3.68) in-flight options: no departure after this time (the ship enters the atmosphere, or its leg ends)
static var aero_assumed := false         # (0.3.65) the option the last grid chose was priced with an aerobraking capture
static var last_grid_pair := {}          # (0.3.65) ... and this is that option (t_dep, tof_days)

const MOON_AIM_TOLERANCE_KM := 300.0   # (0.3.26) the flight passes the place of the moon (plus the aim offset) within this; the final solve (stage 2) does the rest
const MOON_AIM_ACCEPT_KM := 3000.0     # (0.3.27) ... or, when the steps stall, within this (stage 2 closed 6000 km in five steps in the 0.3.26 test)
const MOON_PLANET_CLEARANCE_KM := 500.0   # (0.3.27) the flight to the moon may not pass the planet closer than this above its surface
const AIM_ITERATIONS := 14
const ESCAPE_TIME_SAMPLES := 48    # burn times tried over one orbit of the ship when it leaves a moon
const ESCAPE_ANGLE_SAMPLES := 120  # directions of the burn tried at each of them
const NEWTON_TOLERANCE_KM := 0.3   # (0.3.8: was 0.01; the capture burn is worked out from the periapsis actually flown)
const NEWTON_TOLERANCE_LOOSE_KM := 1.0   # (0.3.76) ... and without aerobraking it is enough to be this close (and within 0.02% of the wanted periapsis): the capture burn takes the periapsis flown
## (0.3.77) The first grid and the refined search depend on the departure state, the route and (refined search) the slider choice, the aerobraking
## limit and the fuel left, but not on the slider position itself within them: a slider move reuses the grids it has already priced.
static var _grid_cache: Dictionary = {}     # {"key", "pairs", "best"}: every priced (departure, flight time) pair of the first grid, untouched
static var _refine_cache: Dictionary = {}   # {"key", "finer"}: the result of the refined search
static var _jac_hint: Dictionary = {}   # (0.3.76) {"key", "jac"}: the Jacobian of the last stage 2 of the same route, the start of the next one (measured again if it misleads)
const PERI_MARGIN_DAYS := 1.0      # (0.3.8) the flights of stage 2 end this long after the periapsis at the target
const NEWTON_ITERATIONS := 10
const NEWTON_MAX_STEP_KMS := 0.3
const NEWTON_DIFF_KMS := 1.0e-6    # the step of the finite differences for the Jacobian (stage 2)
const AIM_DIFF_KMS := 1.0e-4       # (0.3.13) the same for stage 1: with 1e-6 the 20 km tolerance and the noise of the flights (hundreds of days) stalled the aim in 4 of 36 test cases
const ACCEPT_FRACTION := 0.005     # (0.3.13) stage 2 accepts a periapsis that is off by up to this fraction of the wanted one (the capture burn is worked out from the periapsis flown)
const CORRECTION_MAX_KMS := 0.2     # (0.3.14) the invisible course correction at the exit from the sphere of influence may change the velocity by this much (200 m/s) at most
const STAGE1_LOOSE_KM := 3.0e7     # (0.3.14) a stage 1 that stalls with a miss under this is still used as the start of the course correction (3e7 km: practically any stall; the cap on the correction decides)
const CORRECTION_TRIGGER_MS := 10000   # (0.3.14) stage 1 gets this long (ms); if it has not converged by then the course correction takes over (0.3.15: stage 2 is no longer used for planet transfers)
const CORRECTION_SKIP_FRACTION := 0.0005   # (0.3.15) the course correction is skipped when the periapsis flown is within this fraction of the wanted one
const TIME_WEIGHT_KM_S := 0.5      # the time of the periapsis counts as this many km per second of error
const FLIGHT_MARGIN_DOWN_DAYS := 2.0   # to the moon: the flight is calculated this long after the planned arrival
const FLIGHT_MARGIN_UP_DAYS := 12.0    # to the planet: the same (the periapsis can come later than planned)


## The time to propagate the parking orbit for a wait of dt seconds: the orbit repeats, so only the part of the wait that is not a whole number of periods
## counts (propagating an orbit of 90 minutes over hundreds of days loses all precision).
static func _phase_seconds(dt: float, period_s: float) -> float:
	return fposmod(dt, period_s) if period_s > 0.0 and not is_inf(period_s) else dt


## A line in the Godot output for the tests (the stage and the time since the planning began).
static var _t_begin_ms := 0

## (0.3.21, step 6) Aerobraking. AeroBraking.plan_with_aero sets these before a solve: aero_aim_rp > 0 means the arrival is aimed at the
## periapsis of the aerobraking passes (radius, km; the rp_t the solvers are given is that radius), aero_orbit_rp is the periapsis radius
## of the target orbit the passes end in, and aero_ref_dv the propulsive capture burn (km/s) of the plan without aerobraking.
static var aero_aim_rp := -1.0
static var aero_orbit_rp := 0.0
static var aero_ref_dv := 0.0
## (0.3.45) true: the arrival is aimed at the apoapsis of the target orbit (the radius given to plan() is ra_t, aero_orbit_rp the periapsis radius of
## the orbit) and the capture burn at that point is tangential, so the periapsis of the orbit ends up on the far side of the body. FlightPlanner
## tries it when the capture at the periapsis needs a large turn of the axis (for example a clockwise orbit round a body the ship approaches
## the other way round), and keeps the cheaper plan. Set and reset by the caller.
static var capture_at_apoapsis := false

## (0.3.11) The reason the last measurement or Newton solve gave up (for the log when stage 1 fails).
## (0.3.14) The time (Time.get_ticks_msec) after which _solve2 gives up, or 0 for no limit.
static var _deadline_ms := 0

## (0.4.24, Jon) Set by the map (the Android back button) while a course is calculated on the thread: the long loops of the planners look at it and give
## up, and the map throws the result away. Reset when the next calculation starts (OrbitView._start_plan_thread).
static var cancel_requested := false

static var _diag := {"why": "", "best_x": [], "best_n": INF}


static func _log(text: String) -> void:
	print("[TransferSolver] %6d ms  %s" % [Time.get_ticks_msec() - _t_begin_ms, text])


static func _scale(v: Array, k: float) -> Array:
	return [float(v[0]) * k, float(v[1]) * k]


static func _rot90(v: Array) -> Array:
	return [-float(v[1]), float(v[0])]


static func _unit(v: Array) -> Array:
	return _scale(v, 1.0 / maxf(Trajectory._len(v), 1.0e-300))


static func _cross(a: Array, b: Array) -> float:
	return float(a[0]) * float(b[1]) - float(a[1]) * float(b[0])


## True for the pairs this solver plans: Earth and the Moon (both directions) and (0.3.64) every two of the bodies that go round the Sun
## (FlightPlanner.PLANETS: Earth, Mars, Ceres); everything else is left to the old planner (the moons of the other planets, and a planet
## to or from a moon that is not its own, until the solver is widened to them).
static func supported(origin_id: String, target_id: String) -> bool:
	if origin_id == target_id:
		return false
	if (origin_id == "earth" and target_id == "moon") or (origin_id == "moon" and target_id == "earth"):
		return true
	if FlightPlanner.PLANETS.has(origin_id) and FlightPlanner.PLANETS.has(target_id):
		return true
	# (0.3.67) the Moon and the planets other than Earth (Mars, Ceres) in both directions: out of the space of Earth across the Sun, or into it
	return (origin_id == "moon" and target_id != "earth" and FlightPlanner.PLANETS.has(target_id)) \
			or (target_id == "moon" and origin_id != "earth" and FlightPlanner.PLANETS.has(origin_id))


## (0.3.67) Is the body a moon (its parent is not the Sun)?
static func _is_moon(id: String) -> bool:
	return str(GameState.bodies[id].get("parent", "")) != "sun" and id != "sun"


## (0.3.67) The speed relative to the moon `target` that a ship arriving from the space of the Sun with the velocity `v_arrival` (in the space of
## the Sun, at the time t_arr) has at the moon: the planet's pull bends the straight line and speeds the ship up (see FlightPlanner._arc_cost).
## -1 where the line to the moon runs closer to the planet than FlightPlanner.MOON_EARTH_CLEARANCE_KM (the moon is behind the planet).
static func _moon_arrival_speed(target: String, v_arrival: Array, t_arr: float) -> float:
	var planet := str(GameState.bodies[target]["parent"])
	var vinf_e: Array = Trajectory._sub(v_arrival, Trajectory.vel_xy("sun", planet, t_arr))
	var vi2 := Trajectory._dot(vinf_e, vinf_e)
	if vi2 < 1.0e-9:
		return -1.0
	var rm_e: Array = Trajectory.rel_xy(planet, target, t_arr)
	var u: Array = _unit(vinf_e)
	var mu_e := Trajectory.gm_of(planet)
	if Trajectory._dot(rm_e, u) > 0.0:
		var b := absf(_cross(rm_e, u))
		var rp_planet := -mu_e / vi2 + sqrt(mu_e * mu_e / (vi2 * vi2) + b * b)
		if rp_planet < FlightPlanner.MOON_EARTH_CLEARANCE_KM:
			return -1.0
	var speed_m := sqrt(vi2 + 2.0 * mu_e / Trajectory._len(rm_e))
	return Trajectory._len(Trajectory._sub(_scale(u, speed_m), Trajectory.vel_xy(planet, target, t_arr)))


## (0.3.64) The search of a planet to planet transfer: the span of departure times (a bit more than the synodic period), the number of
## departure times, and the range of flight times (0.45 to 1.3 times that of the Hohmann transfer between the two orbits). Earth and Mars
## (both directions) keep the constants that were tested in 0.3.x.
static func _sib_params(origin_id: String, target_id: String) -> Dictionary:
	if (origin_id == "earth" and target_id == "mars") or (origin_id == "mars" and target_id == "earth"):
		return {"window": SIB_WINDOW_DAYS, "n_dep": SIB_DEP_SAMPLES, "tof_min": SIB_TOF_MIN_DAYS, "tof_max": SIB_TOF_MAX_DAYS}
	var p1 := FlightPlanner._sun_period_days(origin_id)
	var p2 := FlightPlanner._sun_period_days(target_id)
	if p1 <= 0.0 or p2 <= 0.0:
		return {"window": SIB_WINDOW_DAYS, "n_dep": SIB_DEP_SAMPLES, "tof_min": SIB_TOF_MIN_DAYS, "tof_max": SIB_TOF_MAX_DAYS}
	var p_in := minf(p1, p2)
	var p_out := maxf(p1, p2)
	var hohmann_days := 0.5 * p_in * pow(0.5 * (1.0 + pow(p_out / p_in, 2.0 / 3.0)), 1.5)
	var window := FlightPlanner.departure_window_days(origin_id, target_id)
	return {"window": window, "n_dep": maxi(SIB_DEP_SAMPLES, int(ceil(window / 16.0))),
			"tof_min": 0.45 * hohmann_days, "tof_max": 1.3 * hohmann_days}


# ---------------------------------------------------------------- Lambert's problem
static func _lambert_y(z: float, r1n: float, r2n: float, a_coef: float) -> float:
	return r1n + r2n + a_coef * (z * Trajectory._stumpff_s(z) - 1.0) / sqrt(Trajectory._stumpff_c(z))


static func _lambert_f(z: float, r1n: float, r2n: float, a_coef: float, sqrt_mu: float, tof: float) -> float:
	var y := _lambert_y(z, r1n, r2n, a_coef)
	return pow(y / Trajectory._stumpff_c(z), 1.5) * Trajectory._stumpff_s(z) + a_coef * sqrt(y) - sqrt_mu * tof


## The velocities [v1, v2] of the two-body orbit (counter-clockwise, less than one revolution) from the position r1 to r2 in tof_s
## seconds, or [] when there is none. The time of flight grows with the variable z, so a bisection finds it.
static func lambert(mu: float, r1: Array, r2: Array, tof_s: float) -> Array:
	var r1n := Trajectory._len(r1)
	var r2n := Trajectory._len(r2)
	if r1n <= 0.0 or r2n <= 0.0:
		return []
	var dth := acos(clampf(Trajectory._dot(r1, r2) / (r1n * r2n), -1.0, 1.0))
	if _cross(r1, r2) < 0.0:
		dth = TAU - dth
	if absf(sin(dth)) < 1.0e-6:
		return []
	var a_coef := sin(dth) * sqrt(r1n * r2n / (1.0 - cos(dth)))
	var sqrt_mu := sqrt(mu)
	var hi := TAU * TAU - 1.0e-6
	var lo := -100.0
	while _lambert_y(lo, r1n, r2n, a_coef) <= 0.0 and lo < hi - 1.0:
		lo += 5.0
	if _lambert_y(lo, r1n, r2n, a_coef) <= 0.0 or _lambert_y(hi, r1n, r2n, a_coef) <= 0.0:
		return []
	if _lambert_f(lo, r1n, r2n, a_coef, sqrt_mu, tof_s) > 0.0 or _lambert_f(hi, r1n, r2n, a_coef, sqrt_mu, tof_s) < 0.0:
		return []
	for _i in 70:
		var mid := 0.5 * (lo + hi)
		if _lambert_y(mid, r1n, r2n, a_coef) <= 0.0 or _lambert_f(mid, r1n, r2n, a_coef, sqrt_mu, tof_s) < 0.0:
			lo = mid
		else:
			hi = mid
	var z := 0.5 * (lo + hi)
	var y := _lambert_y(z, r1n, r2n, a_coef)
	var f := 1.0 - y / r1n
	var g := a_coef * sqrt(y / mu)
	var gd := 1.0 - y / r2n
	var v1: Array = [(float(r2[0]) - f * float(r1[0])) / g, (float(r2[1]) - f * float(r1[1])) / g]
	var v2: Array = [(gd * float(r2[0]) - float(r1[0])) / g, (gd * float(r2[1]) - float(r1[1])) / g]
	return [v1, v2]


# ---------------------------------------------------------------- hyperbolas
## The eccentricity vector of the orbit through (r, v).
static func _eccentricity_vector(r: Array, v: Array, mu: float) -> Array:
	var rn := Trajectory._len(r)
	var v2 := Trajectory._dot(v, v)
	var rv := Trajectory._dot(r, v)
	return [((v2 - mu / rn) * float(r[0]) - rv * float(v[0])) / mu, ((v2 - mu / rn) * float(r[1]) - rv * float(v[1])) / mu]


## The velocity at infinity (leaving) of the hyperbola through (r, v), or [] for a closed orbit.
static func vinf_vector(r: Array, v: Array, mu: float) -> Array:
	var h := _cross(r, v)
	if absf(h) < 1.0e-9:
		return []
	var evec := _eccentricity_vector(r, v, mu)
	var e := Trajectory._len(evec)
	if e <= 1.0:
		return []
	var p := h * h / mu
	var sgn := 1.0 if h > 0.0 else -1.0
	var nu := acos(-1.0 / e)
	var k := sqrt(mu / p)
	var vp0 := -sin(nu) * k
	var vp1 := sgn * (e + cos(nu)) * k
	var omega := atan2(float(evec[1]), float(evec[0]))
	return [cos(omega) * vp0 - sin(omega) * vp1, sin(omega) * vp0 + cos(omega) * vp1]


static func _periapsis_radius(r: Array, v: Array, mu: float) -> float:
	var h := _cross(r, v)
	return h * h / mu / (1.0 + Trajectory._len(_eccentricity_vector(r, v, mu)))


const ATMOSPHERE_PUSH_TOLERANCE_KM := 0.5   # (0.3.74) a burn may lower the periapsis by this much inside the atmosphere (the numbers of the solver)


## (0.3.74) "" if the burn dv at the state (a burn_state) does not push the ship deeper into the atmosphere of the body it is at; otherwise the text of
## the reason. Deeper means: the periapsis of the orbit after the burn is inside the atmosphere and lower than the periapsis of the orbit before it. A burn that
## leaves the atmosphere, or keeps the periapsis where it is, is always allowed.
static func _burn_pushes_into_atmosphere(burn_state: Dictionary, dv: Array) -> String:
	var frame := str(burn_state["frame"])
	var top := OrbitSolver.atmosphere_top_radius(frame)
	if top <= 0.0:
		return ""
	var mu := Trajectory.gm_of(frame)
	var r: Array = burn_state["r"]
	var v_old: Array = burn_state["v"]
	var rp_new := _periapsis_radius(r, Trajectory._add(v_old, dv), mu)
	var rp_old := _periapsis_radius(r, v_old, mu)
	if rp_new < top and rp_new < rp_old - ATMOSPHERE_PUSH_TOLERANCE_KM:
		return "the departure burn would push the ship deeper into the atmosphere of %s (periapsis %.1f km above the surface after the burn, %.1f km before)." % [
				str(GameState.bodies[frame]["name"]), rp_new - Trajectory.radius_of(frame), rp_old - Trajectory.radius_of(frame)]
	return ""


## The angle from the wanted direction to the direction of the velocity at infinity when a burn at r makes the speed sp in the
## direction phi (NAN if the new orbit is closed).
static func _escape_error(r: Array, sp: float, phi: float, mu: float, wanted: Array) -> float:
	var vn: Array = [sp * cos(phi), sp * sin(phi)]
	var vv := vinf_vector(r, vn, mu)
	if vv.is_empty():
		return NAN
	return atan2(float(wanted[0]) * float(vv[1]) - float(wanted[1]) * float(vv[0]), Trajectory._dot(wanted, vv))


## The cheapest burn within one orbit of the ship (from the state at t0) that sends it away from the body frame on a hyperbola with the
## velocity at infinity vinf_wanted. Returns {} or {"t", "dv" ([x, y]), "dv_len", "r", "v" (before the burn)}.
static func escape_burn(frame: String, state: Dictionary, vinf_wanted: Array) -> Dictionary:
	var mu := Trajectory.gm_of(frame)
	var wanted := _unit(vinf_wanted)
	var vi2 := Trajectory._dot(vinf_wanted, vinf_wanted)
	var el := Trajectory.elements(state["r"], state["v"], mu)
	var period := float(el["period"])
	# (0.3.19) A ship on an open course (in flight) has no orbit to wait on: the burn is made at the state itself.
	var open_course := is_inf(period)
	var samples := 0 if open_course else ESCAPE_TIME_SAMPLES
	var t0 := float(state["t"])
	var best := {}
	var best_len := INF
	for k in samples + 1:
		var t := t0 if open_course else t0 + period / DAY_S * float(k) / float(ESCAPE_TIME_SAMPLES)
		var rv := Trajectory.propagate(state["r"], state["v"], mu, (t - t0) * DAY_S)
		var r: Array = rv[0]
		var v: Array = rv[1]
		var rn := Trajectory._len(r)
		var sp := sqrt(vi2 + 2.0 * mu / rn)
		var phis: Array = []
		var errors: Array = []
		for i in ESCAPE_ANGLE_SAMPLES + 1:
			var phi := -PI + TAU * float(i) / float(ESCAPE_ANGLE_SAMPLES)
			phis.append(phi)
			errors.append(_escape_error(r, sp, phi, mu, wanted))
		for i in ESCAPE_ANGLE_SAMPLES:
			var a := float(errors[i])
			var b := float(errors[i + 1])
			if is_nan(a) or is_nan(b) or not (a * b < 0.0 and absf(a) < 1.0 and absf(b) < 1.0):
				continue
			var lo := float(phis[i])
			var hi := float(phis[i + 1])
			var f_lo := a
			for _n in 45:
				var mid := 0.5 * (lo + hi)
				var fm := _escape_error(r, sp, mid, mu, wanted)
				if is_nan(fm):
					break
				if fm * f_lo > 0.0:
					lo = mid
					f_lo = fm
				else:
					hi = mid
			var phi_best := 0.5 * (lo + hi)
			var vn: Array = [sp * cos(phi_best), sp * sin(phi_best)]
			if Trajectory._dot(r, vn) < 0.0 and _periapsis_radius(r, vn, mu) < Trajectory.radius_of(frame) * 1.02:
				continue   # the new orbit would pass inside the body
			var dv: Array = Trajectory._sub(vn, v)
			var length := Trajectory._len(dv)
			if length < best_len:
				best_len = length
				best = {"t": t, "dv": dv, "dv_len": length, "r": r, "v": v}
	return best


# ---------------------------------------------------------------- flying and measuring
static func _fly(state: Dictionary, end_jd: float) -> Trajectory.Job:
	var job := Trajectory.Job.new(state, end_jd)
	var guard := 0
	while not job.finished and guard < 4000:
		job.step(200)
		guard += 1
	return job


## The periapsis radius and the time of the periapsis (jd) of the first stretch of a flight that is in the space of the body target
## ({} if there is none, or no periapsis comes).
static func _peri_info(segments: Array, target: String) -> Dictionary:
	var found := {}
	for segment: Dictionary in segments:
		if str(segment["frame"]) == target:
			found = segment
			break
	if found.is_empty():
		return {}
	var mu := Trajectory.gm_of(target)
	var r0: Array = found["r0"]
	var v0: Array = found["v0"]
	var dt_p := 0.0
	if Trajectory._dot(r0, v0) < 0.0:
		var hi := 3600.0
		while _radial_speed(r0, v0, mu, hi) < 0.0 and hi < 1.0e9:
			hi *= 2.0
		if _radial_speed(r0, v0, mu, hi) < 0.0:
			return {}
		var lo := 0.0
		for _i in 60:
			var mid := 0.5 * (lo + hi)
			if _radial_speed(r0, v0, mu, mid) < 0.0:
				lo = mid
			else:
				hi = mid
		dt_p = 0.5 * (lo + hi)
	var rv := Trajectory.propagate(r0, v0, mu, dt_p)
	return {"rp": Trajectory._len(rv[0]), "t": float(found["t0"]) + dt_p / DAY_S, "r": rv[0], "v": rv[1], "segments": segments}


static func _radial_speed(r0: Array, v0: Array, mu: float, dt: float) -> float:
	var rv := Trajectory.propagate(r0, v0, mu, dt)
	return Trajectory._dot(rv[0], rv[1])


## Flies the ship from the burn state with the burn dv and measures the periapsis at the target ({} if it does not get there).
static func _measure(burn_state: Dictionary, dv: Array, target: String, end_jd: float) -> Dictionary:
	var v: Array = Trajectory._add(burn_state["v"], dv)
	if not is_finite(float(v[0])) or not is_finite(float(v[1])):
		return {}
	var job := _fly({"frame": burn_state["frame"], "t": burn_state["t"], "r": burn_state["r"], "v": v}, end_jd)
	var info := _peri_info(job.segments, target)
	if not info.is_empty():
		info["events"] = job.events
	return info


static func _norm2(f: Array) -> float:
	return sqrt(float(f[0]) * float(f[0]) + float(f[1]) * float(f[1]))


## Newton's method for two equations in two unknowns (the burn vector): measure(x) gives the two residuals or [] when the flight does
## not work out. Finite-difference Jacobian, steps of at most NEWTON_MAX_STEP_KMS, halved until the residual gets smaller.
## Returns the solution, or [] if it did not converge (to within ten times the tolerance).
static func _solve2(measure: Callable, x0: Array, tol: float, max_iter: int, det_min: float, chord: bool = false, tag: String = "", diff_h: float = NEWTON_DIFF_KMS, accept_km: float = 0.0, hint_key: String = "") -> Array:
	var limit := maxf(10.0 * tol, accept_km)
	var flights := 1   # (0.3.76) the flights this solve makes, for the log
	var x: Array = x0
	var f: Array = measure.call(x)
	if f.is_empty():
		if tag != "":
			_log("%s: the flight with the first guess did not work out: %s" % [tag, str(_diag["why"])])
		return []
	_diag["best_x"] = x.duplicate()   # (0.3.14) the best point so far, for a stage 1 that stalls
	_diag["best_n"] = _norm2(f)
	if tag != "":
		_log("%s: start burn (%.5f, %.5f) km/s, miss %.1f km" % [tag, float(x[0]), float(x[1]), _norm2(f)])
	# (0.3.7) The Jacobian is kept for the next steps (the chord method: one flight per step instead of three); it is measured
	# again when a step with an old one does not improve the residual. The iteration limit counts the steps, not the Jacobians.
	var jac: Array = [[0.0, 0.0], [0.0, 0.0]]   # jac[row][column]
	var jac_fresh := false
	var have_jac := false
	# (0.3.76) The chord method keeps the Jacobian and improves it from the steps it makes (Broyden's rank-one update) instead of measuring it again
	# whenever a step cuts the miss by less than a third (two flights each time), and starts from the Jacobian of the last solve of the same route.
	if chord and hint_key != "" and str(_jac_hint.get("key", "")) == hint_key:
		jac = (_jac_hint["jac"] as Array).duplicate(true)
		have_jac = true
	var it := 0
	while it < max_iter + 4:
		if cancel_requested:
			_diag["why"] = "cancelled"
			return []
		if _deadline_ms > 0 and Time.get_ticks_msec() > _deadline_ms:
			_diag["why"] = "time limit"
			if tag != "":
				_log("%s: not converged within %.0f s, giving up (miss %.1f km)" % [tag, 0.001 * CORRECTION_TRIGGER_MS, _norm2(f)])
			return []
		it += 1
		var n0 := _norm2(f)
		if tag != "":
			_log("%s: step %d, miss %.1f km" % [tag, it, n0])
		if n0 < tol:
			_finish_solve(tag, flights, it, jac, hint_key, chord)
			return x
		if not have_jac:
			for j in 2:
				var d: Array = [0.0, 0.0]
				d[j] = diff_h
				var fj: Array = measure.call(Trajectory._add(x, d))
				flights += 1
				if fj.is_empty():
					if tag != "":
						_log("%s: the flight for the Jacobian (column %d) did not work out: %s" % [tag, j, str(_diag["why"])])
					return []
				jac[0][j] = (float(fj[0]) - float(f[0])) / diff_h
				jac[1][j] = (float(fj[1]) - float(f[1])) / diff_h
			have_jac = true
			jac_fresh = true
		var det: float = float(jac[0][0]) * float(jac[1][1]) - float(jac[0][1]) * float(jac[1][0])
		if absf(det) < det_min:
			if tag != "":
				_log("%s: the Jacobian is nearly singular (det %s, limit %s)" % [tag, str(det), str(det_min)])
			return []
		var step: Array = [-(float(jac[1][1]) * float(f[0]) - float(jac[0][1]) * float(f[1])) / det,
				-(-float(jac[1][0]) * float(f[0]) + float(jac[0][0]) * float(f[1])) / det]
		var step_len := Trajectory._len(step)
		if step_len > NEWTON_MAX_STEP_KMS:
			step = _scale(step, NEWTON_MAX_STEP_KMS / step_len)
		var lam := 1.0
		var improved := false
		var used_fresh := jac_fresh
		for _k in (8 if jac_fresh else 3):   # (0.3.76) a Jacobian that is not fresh gets three tries, then it is measured again
			var trial: Array = Trajectory._add(x, _scale(step, lam))
			var fn: Array = measure.call(trial)
			flights += 1
			if not fn.is_empty() and _norm2(fn) < n0:
				if chord:
					_broyden_update(jac, Trajectory._sub(trial, x), Trajectory._sub(fn, f))
				x = trial
				f = fn
				improved = true
				_diag["best_x"] = x.duplicate()
				_diag["best_n"] = _norm2(f)
				break
			lam *= 0.5
		if not improved:
			if not jac_fresh:
				have_jac = false   # the old Jacobian misled the step: measure it again at this point
				continue
			if tag != "":
				_log("%s: no step made the miss smaller (miss %.1f km, step %.4f km/s, last reason: %s)" % [tag, n0, step_len, str(_diag["why"])])
			if n0 < limit:
				if tag != "" and n0 >= 10.0 * tol:
					_log("%s: accepted with a miss of %.1f km (limit %.1f km)" % [tag, n0, limit])
				_finish_solve(tag, flights, it, jac, hint_key, chord)
				return x
			return []
		jac_fresh = false
		# (0.3.7a) Without the chord option the Jacobian is measured at every step (plain Newton). (0.3.76) With it the Jacobian is kept and updated; it
		# is measured again only when a step with one that was not fresh cut the residual by less than 40%.
		if not chord or (not used_fresh and _norm2(f) > 0.6 * n0):
			have_jac = false
	if _norm2(f) < limit:
		if tag != "" and _norm2(f) >= 10.0 * tol:
			_log("%s: accepted with a miss of %.1f km (limit %.1f km)" % [tag, _norm2(f), limit])
		_finish_solve(tag, flights, it, jac, hint_key, chord)
		return x
	return []


## (0.3.76) Broyden's update of the Jacobian after a step dx that changed the residual by df.
static func _broyden_update(jac: Array, dx: Array, df: Array) -> void:
	var dxx := float(dx[0]) * float(dx[0]) + float(dx[1]) * float(dx[1])
	if dxx < 1.0e-24:
		return
	for row in 2:
		var predicted := float(jac[row][0]) * float(dx[0]) + float(jac[row][1]) * float(dx[1])
		var gap := (float(df[row]) - predicted) / dxx
		jac[row][0] = float(jac[row][0]) + gap * float(dx[0])
		jac[row][1] = float(jac[row][1]) + gap * float(dx[1])


## (0.3.76) A solve that worked: the log line with the number of flights, and the Jacobian kept as the hint of the next solve of the same route.
static func _finish_solve(tag: String, flights: int, steps: int, jac: Array, hint_key: String, chord: bool) -> void:
	if tag != "":
		_log("%s: done in %d steps, %d flights" % [tag, steps, flights])
	if chord and hint_key != "":
		_jac_hint = {"key": hint_key, "jac": jac.duplicate(true)}


## Stage 2: the burn vector such that the periapsis at the target is rp_t, at the time it has with the first guess. Returns
## {"dv", "info"} or {}.
## (0.3.100, Jon: CW still showed a CCW approach from the Moon to Earth) The side the arrival course must pass the target body on: +1 counter-clockwise, -1 clockwise,
## 0 no condition. With a side, `_newton` aims the SIGNED periapsis (the sign of the angular momentum at the periapsis times its radius), so a course on the
## wrong side is a large miss that the solver has to cure; before only the radius of the periapsis was held, which both sides satisfy.
static var aim_sense := 0.0


static func _newton(burn_state: Dictionary, dv0: Array, target: String, rp_t: float, end_jd: float) -> Dictionary:
	# (0.3.8) The first flight goes to end_jd (the planned arrival plus a margin); after it the flights end one day after the
	# periapsis it showed (PERI_MARGIN_DAYS), or at end_jd again if a trial flight does not reach its periapsis by then.
	var ref := {"t": NAN, "end": end_jd}
	var sense := aim_sense
	var measure := func(x: Array) -> Array:
		var m := _measure(burn_state, x, target, float(ref["end"]))
		if m.is_empty() and float(ref["end"]) < end_jd:
			m = _measure(burn_state, x, target, end_jd)
		if m.is_empty():
			return []
		if is_nan(float(ref["t"])):
			ref["t"] = float(m["t"])
			ref["end"] = minf(end_jd, float(m["t"]) + PERI_MARGIN_DAYS)
		var rp_miss := float(m["rp"]) - rp_t
		if sense != 0.0:
			rp_miss = (1.0 if _cross(m["r"], m["v"]) > 0.0 else -1.0) * float(m["rp"]) - sense * rp_t
		return [rp_miss, TIME_WEIGHT_KM_S * (float(m["t"]) - float(ref["t"])) * DAY_S]
	var accept := ACCEPT_FRACTION * rp_t
	# (0.3.76) Without aerobraking (where the altitude of the pass matters) the periapsis only has to be within 0.02% of the wanted one, at most 1 km.
	var tolerance := NEWTON_TOLERANCE_KM if aero_aim_rp > 0.0 else clampf(0.0002 * rp_t, NEWTON_TOLERANCE_KM, NEWTON_TOLERANCE_LOOSE_KM)
	var hint_key := "%s>%s|%s|%d" % [str(burn_state["frame"]), target, "aero" if aero_aim_rp > 0.0 else "plain", int(sense)]
	var x := _solve2(measure, dv0, tolerance, NEWTON_ITERATIONS, 1.0e-9, true, "stage 2", NEWTON_DIFF_KMS, accept, hint_key)
	if x.is_empty():
		_log("stage 2 with the old Jacobian failed, trying plain Newton")
		x = _solve2(measure, dv0, NEWTON_TOLERANCE_KM, NEWTON_ITERATIONS, 1.0e-9, false, "stage 2 (plain Newton)", NEWTON_DIFF_KMS, accept)
	if x.is_empty():
		return {}
	var info := _measure(burn_state, x, target, float(ref["end"]))
	if info.is_empty():
		info = _measure(burn_state, x, target, end_jd)
	if info.is_empty():
		return {}
	if sense != 0.0 and (1.0 if _cross(info["r"], info["v"]) > 0.0 else -1.0) != sense:
		_log("stage 2 ended on the wrong side of %s: not used" % target)
		return {}
	return {"dv": x, "info": info}


## Stage 1 of a transfer between planets: the burn vector such that the path in the frame of the Sun (the first stretch in the Sun's
## space, continued as a pure two-body orbit, as the Lambert arc is) passes the goal point at the time t_arr. The ship only has to be
## flown out of the sphere of influence of the planet it leaves, so this is cheap. Returns the burn vector or [].
static func _aim_newton(burn_state: Dictionary, dv0: Array, frame: String, goal: Array, t_arr: float) -> Array:
	var mu_f := Trajectory.gm_of(frame)
	var measure := func(x: Array) -> Array:
		var v: Array = Trajectory._add(burn_state["v"], x)
		if not is_finite(float(v[0])) or not is_finite(float(v[1])):
			_diag["why"] = "the velocity is not finite"
			return []
		var found := {}
		var last_job: Trajectory.Job = null
		for days in [ESCAPE_FLIGHT_DAYS, 4.0 * ESCAPE_FLIGHT_DAYS]:
			var job := _fly({"frame": burn_state["frame"], "t": burn_state["t"], "r": burn_state["r"], "v": v}, float(burn_state["t"]) + float(days))
			last_job = job
			for segment: Dictionary in job.segments:
				if str(segment["frame"]) == frame:
					found = segment
					break
			if not found.is_empty():
				break
		if found.is_empty():
			var frames: Array = []
			for segment2: Dictionary in last_job.segments:
				frames.append(str(segment2["frame"]))
			_diag["why"] = "no stretch in the space of %s after %.0f days (burn %.5f, %.5f km/s): segments %s, finished %s, events %s" % [frame, 4.0 * ESCAPE_FLIGHT_DAYS, float(x[0]), float(x[1]), str(frames), str(last_job.finished), str(last_job.events).substr(0, 300)]
			return []
		var rv := Trajectory.propagate(found["r0"], found["v0"], mu_f, (t_arr - float(found["t0"])) * DAY_S)
		var miss: Array = Trajectory._sub(rv[0], goal)
		if not is_finite(float(miss[0])) or not is_finite(float(miss[1])):
			_diag["why"] = "the miss is not finite (stretch from t=%.4f, r0 %s, v0 %s)" % [float(found["t0"]), str(found["r0"]), str(found["v0"])]
			return []
		return miss
	return _solve2(measure, dv0, AIM_TOLERANCE_KM, AIM_ITERATIONS, 1.0e-3, false, "stage 1", AIM_DIFF_KMS)


## (0.3.14) The invisible course correction at the exit from the sphere of influence of the planet that is left. The ship is flown with the
## burn dv to the point where it enters the space of the frame (the Sun), and there its velocity is changed (no animation, no fuel) so
## that it passes the target at the periapsis rp_t. The solve starts from a Lambert arc to the aim point and is finished by Newton's
## method (_newton, from the exit state); when the periapsis is already within ACCEPT_FRACTION of the wanted one nothing is changed.
## Returns {"dv" (the correction), "info" (the measurement of the corrected flight), "before" (the segments before the exit)} or {}.
static func _correct_at_exit(burn_state: Dictionary, dv: Array, frame: String, target: String, rp_t: float, t_arr: float, end_jd: float, side: float) -> Dictionary:
	var v: Array = Trajectory._add(burn_state["v"], dv)
	var job := _fly({"frame": burn_state["frame"], "t": burn_state["t"], "r": burn_state["r"], "v": v}, float(burn_state["t"]) + 4.0 * ESCAPE_FLIGHT_DAYS)
	var before: Array = []
	var exit_segment := {}
	for segment: Dictionary in job.segments:
		if str(segment["frame"]) == frame:
			exit_segment = segment
			break
		before.append(segment)
	if exit_segment.is_empty():
		_log("course correction: the ship does not leave the sphere of influence in %.0f days" % (4.0 * ESCAPE_FLIGHT_DAYS))
		return {}
	var s_exit := {"frame": frame, "t": float(exit_segment["t0"]), "r": exit_segment["r0"], "v": exit_segment["v0"]}
	var accept := ACCEPT_FRACTION * rp_t
	var dv_corr: Array = [0.0, 0.0]
	var base := _measure(s_exit, dv_corr, target, end_jd)
	var skip_km := CORRECTION_SKIP_FRACTION * rp_t
	if not base.is_empty() and absf(float(base["rp"]) - rp_t) <= skip_km:
		_log("course correction: the periapsis flown (%.1f km) is within %.1f km of the wanted one, no correction needed" % [float(base["rp"]), skip_km])
	else:
		if base.is_empty():
			_log("course correction: the ship does not reach a periapsis at %s without a correction" % target)
		else:
			_log("course correction: periapsis flown %.1f km, wanted %.1f km" % [float(base["rp"]), rp_t])
		var mu_f := Trajectory.gm_of(frame)
		var mu_t := Trajectory.gm_of(target)
		var rt: Array = Trajectory.rel_xy(frame, target, t_arr)
		var vt: Array = Trajectory.vel_xy(frame, target, t_arr)
		var tof_s := (t_arr - float(s_exit["t"])) * DAY_S
		var sol := lambert(mu_f, s_exit["r"], rt, tof_s)
		for _n in 2:
			if sol.is_empty():
				break
			var aim := _aim_point(mu_t, Trajectory._sub(sol[1], vt), rp_t, side)
			sol = lambert(mu_f, s_exit["r"], Trajectory._add(rt, aim), tof_s)
		if sol.is_empty():
			_log("course correction: no Lambert arc from the exit point")
			return {}
		var dv0: Array = Trajectory._sub(sol[0], s_exit["v"])
		_log("course correction: Lambert estimate %.4f m/s" % (1000.0 * Trajectory._len(dv0)))
		if str(GameState.bodies[target]["parent"]) != frame and target != frame:
			# (0.3.26) a moon of a planet other than the one the ship comes from: Earth's pull bends the path before the Moon is reached
			var toward := _aim_at_moon(s_exit, dv0, target, rp_t, side, t_arr)
			if toward.is_empty():
				_log("course correction: the flight could not be aimed at %s" % target)
				return {}
			dv0 = toward
		var solved := _newton(s_exit, dv0, target, rp_t, end_jd)
		if not solved.is_empty():
			dv_corr = solved["dv"]
		else:
			# Newton can stall at its noise floor: the Lambert estimate is kept when it is already close enough.
			var m0 := _measure(s_exit, dv0, target, end_jd)
			if m0.is_empty() or absf(float(m0["rp"]) - rp_t) > accept:
				_log("course correction: the solve failed")
				return {}
			dv_corr = dv0
	var size := Trajectory._len(dv_corr)
	if size > CORRECTION_MAX_KMS:
		_log("course correction: %.3f m/s is more than the %.1f m/s allowed" % [1000.0 * size, 1000.0 * CORRECTION_MAX_KMS])
		return {}
	var info := _measure(s_exit, dv_corr, target, end_jd)
	if info.is_empty():
		_log("course correction: the corrected flight does not reach the target")
		return {}
	_log("course correction: %.4f m/s at t=%.4f (exit from the sphere of influence), periapsis now %.1f km (wanted %.1f km)" % [1000.0 * size, float(s_exit["t"]), float(info["rp"]), rp_t])
	return {"dv": dv_corr, "info": info, "before": before}


## (0.3.27) The state [r, v] (relative to the body `parent`, which the moon belongs to) at the time t_arr of the flight that leaves the
## state `start` with the velocity v. A start in the space of the Sun is flown by hand: the two-body orbit round the Sun up to the sphere of
## influence of the parent (found by stepping and bisection), then the two-body orbit round the parent, exactly as the real flight is
## patched together, but in about a hundred propagations instead of the event-driven flight (which took half a second). Any other start is
## flown for real. Returns [] when the flight does not work out.
static func _state_in_parent(start: Dictionary, v: Array, parent: String, t_arr: float) -> Array:
	var t0 := float(start["t"])
	var span := (t_arr - t0) * DAY_S
	if span <= 0.0:
		return []
	if str(start["frame"]) != "sun" or parent == "sun":
		var job := _fly({"frame": start["frame"], "t": start["t"], "r": start["r"], "v": v}, t_arr + 1.0)
		var stretch := {}
		for segment: Dictionary in job.segments:
			if float(segment["t0"]) <= t_arr:
				stretch = segment
		if stretch.is_empty():
			return []
		var seg_frame := str(stretch["frame"])
		var rv_s := Trajectory.propagate(stretch["r0"], stretch["v0"], Trajectory.gm_of(seg_frame), (t_arr - float(stretch["t0"])) * DAY_S)
		if seg_frame == parent:
			return rv_s
		return [Trajectory._add(Trajectory.rel_xy(parent, seg_frame, t_arr), rv_s[0]), Trajectory._add(Trajectory.vel_xy(parent, seg_frame, t_arr), rv_s[1])]
	var mu_s := Trajectory.gm_of("sun")
	var soi := Trajectory.soi_of(parent)
	var r0: Array = start["r"]
	var gap := func(sec: float) -> Array:
		var rv: Array = Trajectory.propagate(r0, v, mu_s, sec)
		var jd := t0 + sec / DAY_S
		var rel: Array = Trajectory._sub(rv[0], Trajectory.rel_xy("sun", parent, jd))
		var vrel: Array = Trajectory._sub(rv[1], Trajectory.vel_xy("sun", parent, jd))
		return [Trajectory._len(rel) - soi, rel, vrel, rv]
	var here: Array = gap.call(0.0)
	var g := float(here[0])
	if g <= 0.0 or not is_finite(g):
		return []
	var lo := 0.0
	var hi := -1.0
	var sec := 0.0
	var last: Array = here
	var guard := 0
	while sec < span and guard < 400:
		guard += 1
		var bound := 1.2 * Trajectory._len(last[2]) + 3.0   # km/s: the fastest the gap can close
		sec = minf(sec + maxf(600.0, 0.5 * g / bound), span)
		var next: Array = gap.call(sec)
		var g2 := float(next[0])
		if not is_finite(g2):
			return []
		if g2 <= 0.0:
			hi = sec
			break
		lo = sec
		g = g2
		last = next
	if hi < 0.0:
		return [last[1], last[2]] if sec >= span else []   # not yet in the space of the parent at t_arr
	for _k in 40:
		var mid := 0.5 * (lo + hi)
		if float((gap.call(mid) as Array)[0]) <= 0.0:
			hi = mid
		else:
			lo = mid
	var entry: Array = gap.call(hi)
	return Trajectory.propagate(entry[1], entry[2], Trajectory.gm_of(parent), span - hi)


## (0.3.26, step 7; 0.3.27 fast and side-aware) The burn (or correction) vector dv such that the flight (all the spaces it passes through,
## with the pull of the planet the moon belongs to) is at the place of the moon plus the aim offset at the time t_arr. The aim offset is
## the impact parameter of the arrival hyperbola with the periapsis rp_t, to the side `side` (+1 clockwise orbit, -1 counter-clockwise) of
## the velocity the ship really has relative to the moon at that time (0.3.26 took the velocity of a straight arc, which Earth's pull
## bends: the ship could arrive on the wrong side and turn round at the periapsis). Starts from dv0, the vector of a straight Lambert arc.
## Returns the vector or [] (also when the flight passes too close to the planet).
static func _aim_at_moon(start: Dictionary, dv0: Array, target: String, rp_t: float, side: float, t_arr: float) -> Array:
	var parent := str(GameState.bodies[target]["parent"])
	var mu_t := Trajectory.gm_of(target)
	var measure := func(x: Array) -> Array:
		var v: Array = Trajectory._add(start["v"], x)
		if not is_finite(float(v[0])) or not is_finite(float(v[1])):
			return []
		var s := _state_in_parent(start, v, parent, t_arr)
		if s.is_empty():
			return []
		var vrel: Array = Trajectory._sub(s[1], Trajectory.vel_xy(parent, target, t_arr))
		if Trajectory._len(vrel) < 1.0e-6:
			return []
		var aim := _aim_point(mu_t, vrel, rp_t, side)
		var goal: Array = Trajectory._add(Trajectory.rel_xy(parent, target, t_arr), aim)
		var miss: Array = Trajectory._sub(s[0], goal)
		if not is_finite(float(miss[0])) or not is_finite(float(miss[1])):
			return []
		return miss
	var x := _solve2(measure, dv0, MOON_AIM_TOLERANCE_KM, AIM_ITERATIONS, 1.0e-3, false, "aim at the moon", AIM_DIFF_KMS, MOON_AIM_ACCEPT_KM)
	if x.is_empty():
		_log("aim at the moon: failed")
		return []
	var s_end := _state_in_parent(start, Trajectory._add(start["v"], x), parent, t_arr)
	if not s_end.is_empty():
		var rp_planet := _periapsis_radius(s_end[0], s_end[1], Trajectory.gm_of(parent))
		if rp_planet < Trajectory.radius_of(parent) + MOON_PLANET_CLEARANCE_KM:
			_log("aim at the moon: the flight passes %s at %.0f km from its centre, too close" % [parent, rp_planet])
			return []
	_log("aim at the moon: done, %.4f km/s" % Trajectory._len(x))
	return x


# ---------------------------------------------------------------- the search
## The aim point of an arrival (relative to the target body): the impact parameter of a hyperbola with periapsis rp_aim, to the side
## side (+1 gives a clockwise orbit round the target, -1 a counter-clockwise one).
static func _aim_point(mu_t: float, vinf_arrival: Array, rp_aim: float, side: float) -> Array:
	var vi := Trajectory._len(vinf_arrival)
	var b := rp_aim * sqrt(1.0 + 2.0 * mu_t / (rp_aim * vi * vi))
	return _scale(_rot90(_unit(vinf_arrival)), side * b)


## A grid of departure times and flight times; the cheapest estimate (departure burn + capture burn) wins. Returns {} or
## {"total", "t_dep", "tof_days"}.
static func _search(ctx: Dictionary, t_from: float, t_to: float, n_dep: int, tof_from: float, tof_to: float, n_tof: int) -> Dictionary:
	var origin: String = ctx["origin"]
	var frame: String = ctx["frame"]
	var target: String = ctx["target"]
	var up: bool = ctx["up"]
	var sibling: bool = ctx["sibling"]
	var mu_o: float = ctx["mu_o"]
	var mu_f: float = ctx["mu_f"]
	var mu_t: float = ctx["mu_t"]
	var rp_t: float = ctx["rp_t"]
	var sgn: float = ctx["sgn"]
	var t0 := float(ctx["t0"])
	var best := {}
	var best_score := INF
	var lam := float(ctx.get("lambda", 0.0))   # (0.3.58) km/s per day: the time to the arrival counts as much as this in the choice
	var options = ctx.get("collect")           # (0.3.58) when set, every (departure, flight time) pair that has a Lambert arc is added to it
	var dv_cap := float(ctx.get("dv_cap", INF))       # (0.3.61) the refined search stays within what the ship can afford ...
	var origin_moon := sibling and _is_moon(origin)   # (0.3.67) leaving a moon for the space of the Sun
	var target_moon := sibling and _is_moon(target)   # (0.3.67) arriving at a moon from the space of the Sun
	var aero_lim: Dictionary = ctx.get("aero", {})   # (0.3.65) {"e_max", "dv"}: the arrival energy the shield can take, the capture burn after the passes
	var arr_min := float(ctx.get("arr_min", -INF))    # ... and does not arrive before the fastest option of the first grid (it ended in flights that cannot be aimed)
	for i in n_dep + 1:
		var t_dep := t_from + (t_to - t_from) * float(i) / float(maxi(n_dep, 1))
		var rv_ship := Trajectory.propagate(ctx["r"], ctx["v"], mu_o, _phase_seconds((t_dep - t0) * DAY_S, float(ctx["period"])))
		var rs: Array = rv_ship[0]
		var vs: Array = rv_ship[1]
		var r1: Array = rs
		var v_moon: Array = [0.0, 0.0]
		if up or sibling:
			r1 = Trajectory.rel_xy(frame, origin, t_dep)
			v_moon = Trajectory.vel_xy(frame, origin, t_dep)
		for j in n_tof + 1:
			var tof_days := tof_from + (tof_to - tof_from) * float(j) / float(maxi(n_tof, 1))
			var t_arr := t_dep + tof_days
			var r2: Array = _scale(_rot90(_unit(r1)), rp_t * sgn) if up else Trajectory.rel_xy(frame, target, t_arr)
			var sol := lambert(mu_f, r1, r2, tof_days * DAY_S)
			if sol.is_empty():
				continue
			var dep := 0.0
			var cap := 0.0
			var e_in := -1.0
			var with_aero := false
			if up or sibling:
				var vi := Trajectory._len(Trajectory._sub(sol[0], v_moon))
				if origin_moon:
					var vm_all: Array = FlightPlanner._moon_vinf(Trajectory._sub(sol[0], Trajectory.vel_xy("sun", str(GameState.bodies[origin]["parent"]), t_dep)), t_dep, MOON_VINF_SAMPLES_GRID)
					if vm_all.is_empty():
						continue
					vi = Trajectory._len(vm_all)
				var rs_n := Trajectory._len(rs)
				dep = sqrt(vi * vi + 2.0 * mu_o / rs_n) - sqrt(mu_o / rs_n)
			else:
				dep = Trajectory._len(Trajectory._sub(sol[0], vs))
			if up:
				var vp := Trajectory._len(sol[1])
				cap = absf(vp - sqrt(mu_t / rp_t))
				e_in = 0.5 * vp * vp - mu_t / rp_t   # (0.3.68) the energy of the arrival orbit, for the aerobraking price
				if not aero_lim.is_empty():
					var priced_up := AeroBraking.grid_price(aero_lim, e_in)
					if priced_up >= 0.0 and priced_up < cap:
						cap = priced_up
						with_aero = true
			else:
				var va := Trajectory._len(Trajectory._sub(sol[1], Trajectory.vel_xy(frame, target, t_arr)))
				if target_moon:
					va = _moon_arrival_speed(target, sol[1], t_arr)
					if va < 0.0:
						continue
				cap = sqrt(va * va + 2.0 * mu_t / rp_t) - sqrt(mu_t / rp_t)
				e_in = 0.5 * va * va
				# (0.3.65) With aerobraking the capture is the small burn after the passes, for every arrival that the shield can take
				# (the heat limit is worked out once per calculation: ctx["aero"]); the others keep the propulsive capture.
				if not aero_lim.is_empty():
					var priced := AeroBraking.grid_price(aero_lim, e_in)
					if priced >= 0.0 and priced < cap:
						cap = priced
						with_aero = true
			if dep + cap > dv_cap or t_arr < arr_min:
				continue
			var score := dep + cap + lam * (t_arr - t0)
			if options is Array:
				(options as Array).append({"dv": dep + cap, "days": t_arr - t0, "t_dep": t_dep, "tof_days": tof_days, "dep": dep, "e_in": e_in, "aero": with_aero})
			if score < best_score:
				best_score = score
				best = {"total": dep + cap, "score": score, "t_dep": t_dep, "tof_days": tof_days, "dep": dep}
	return best


static func _leg_label(frame: String, origin: String, target: String, up: bool, sibling: bool) -> String:
	var target_name := str(GameState.bodies[target]["name"])
	if frame == origin:
		return ("Transfer orbit to %s" % target_name) if (not up and not sibling) else ("Escape from %s" % str(GameState.bodies[origin]["name"]))
	if frame == target:
		return ("Transfer orbit to %s" % target_name) if up else ("Flight around %s" % target_name)
	return "Transfer orbit to %s" % target_name


## The plan for the departure from the orbit orbit_segment (round origin_id) to the orbit (rp_t, ra_t) (radii from the centre, direction
## orbit["dir"]) round target_id, not before t_start. Returns a plan or {"error": text}.
static func plan(origin_id: String, orbit_segment: Dictionary, target_id: String, t_start: float, orbit: Dictionary, rp_t: float, ra_t: float) -> Dictionary:
	_fallback_steps = 0
	_excluded = _extra_excluded.duplicate()
	_corrections = []
	return _plan_inner(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)


static func _is_excluded(t_dep: float, tof_days: float) -> bool:
	for pair: Dictionary in _excluded:
		if absf(float(pair["t_dep"]) - t_dep) < 1.0e-9 and absf(float(pair["tof_days"]) - tof_days) < 1.0e-9:
			return true
	return false


static func _plan_inner(origin_id: String, orbit_segment: Dictionary, target_id: String, t_start: float, orbit: Dictionary, rp_t: float, ra_t: float) -> Dictionary:
	var bodies := GameState.bodies
	_t_begin_ms = Time.get_ticks_msec()
	_deadline_ms = 0
	_log("plan %s -> %s from t=%.3f" % [origin_id, target_id, t_start])
	if Kepler.is_hyperbolic(orbit_segment):
		_log("The ship is on an open course: a transfer cannot be planned from it yet.")
		return {"error": "The ship is on an open course: a transfer cannot be planned from it yet."}
	var up := str(bodies[origin_id]["parent"]) == target_id
	var sibling := not up and str(bodies[target_id]["parent"]) != origin_id   # two planets: the transfer is in the space of the Sun
	var frame := target_id if up else ("sun" if sibling else origin_id)   # (0.3.67: from a moon too the transfer is in the space of the Sun)
	var mu_o := Trajectory.gm_of(origin_id)
	var mu_f := Trajectory.gm_of(frame)
	var mu_t := Trajectory.gm_of(target_id)
	var sgn := -1.0 if int(orbit.get("dir", 1)) < 0 else 1.0
	var side := -sgn
	var h := 1.0 / 65536.0   # (0.3.12) 2^-16 d = 1.3 s, an exact offset of a Julian Date (see Trajectory.vel_xy)
	var pa: Array = Kepler.position_xy(orbit_segment, t_start - h)
	var pb: Array = Kepler.position_xy(orbit_segment, t_start + h)
	var r0: Array = Kepler.position_xy(orbit_segment, t_start)
	var v0: Array = []
	v0 = [(float(pb[0]) - float(pa[0])) / (2.0 * h * DAY_S), (float(pb[1]) - float(pa[1])) / (2.0 * h * DAY_S)]
	var el := Trajectory.elements(r0, v0, mu_o)
	var period := float(el["period"])
	_log("ship state: r %.1f km, v %.5f km/s, period %.1f s, orbit sense %+d; target orbit rp %.1f km, ra %.1f km, sense %+d" % [Trajectory._len(r0), Trajectory._len(v0), period, int(1.0 if float(el["h"]) > 0.0 else -1.0), rp_t, ra_t, int(orbit.get("dir", 1))])
	if is_inf(period):
		_log("The ship is not on a closed orbit: a transfer cannot be planned from here yet.")
		return {"error": "The ship is not on a closed orbit: a transfer cannot be planned from here yet."}
	var ctx := {"origin": origin_id, "frame": frame, "target": target_id, "up": up, "sibling": sibling, "mu_o": mu_o, "mu_f": mu_f, "mu_t": mu_t,
			"rp_t": rp_t, "sgn": sgn, "t0": t_start, "r": r0, "v": v0, "period": period}
	# (0.3.28) The plan with aerobraking (aero_aim_rp > 0) that follows the propulsive plan of the same departure state starts from its result:
	# the same departure and flight time, the burn already aimed. Only the arrival periapsis changes. If that does not work out, the plan is
	# made again from scratch.
	var warm_key := "%s>%s@%.6f|%.3f|%.5f" % [origin_id, target_id, t_start, Trajectory._len(r0), Trajectory._len(v0)]
	var warm := {}
	if aero_aim_rp > 0.0 and not up and str(_warm.get("key", "")) == warm_key:
		warm = _warm
	var best := {}
	var grid_pair := {}   # (0.3.62) the option of the first grid that the slider chose (dropped from the grid if its flight cannot be aimed)
	if not warm.is_empty():
		best = {"t_dep": float(warm["t_dep"]), "tof_days": float(warm["tof_days"]), "total": 0.0}
		_log("warm start from the propulsive plan: departure t=%.4f, flight %.2f days" % [float(best["t_dep"]), float(best["tof_days"])])
	else:
		var sp := _sib_params(origin_id, target_id) if sibling else {}
		var window := float(sp["window"]) if sibling else 1.2 * period / DAY_S
		var n_dep := int(sp["n_dep"]) if sibling else DEP_SAMPLES
		var n_tof := SIB_TOF_SAMPLES if sibling else TOF_SAMPLES
		var tof_min := float(sp["tof_min"]) if sibling else TOF_MIN_DAYS
		var tof_max := float(sp["tof_max"]) if sibling else TOF_MAX_DAYS
		if dep_limit_jd < INF:
			window = minf(window, dep_limit_jd - t_start)   # (0.3.68)
		var pairs: Array = []
		var grid_key := "%s>%s|%.9f|%.4f,%.4f|%.7f,%.7f|%.4f|%.0f|%.4f|%d|%d" % [origin_id, target_id, t_start, float(r0[0]), float(r0[1]), float(v0[0]), float(v0[1]),
				rp_t, sgn, window, n_dep, n_tof]
		var t_grid := Time.get_ticks_msec()
		if str(_grid_cache.get("key", "")) == grid_key:
			pairs = (_grid_cache["pairs"] as Array).duplicate(true)
			best = (_grid_cache["best"] as Dictionary).duplicate(true)
			_log("grid: reused the priced options of the last calculation (%d options, %d ms)" % [pairs.size(), Time.get_ticks_msec() - t_grid])
		else:
			ctx["collect"] = pairs
			best = _search(ctx, t_start, t_start + window, n_dep, tof_min, tof_max, n_tof)
			ctx.erase("collect")
			_grid_cache = {"key": grid_key, "pairs": pairs.duplicate(true), "best": best.duplicate(true)}
			_log("grid: priced %d options in %d ms" % [pairs.size(), Time.get_ticks_msec() - t_grid])
		_log("grid: %s" % str(best))
		if best.is_empty():
			_log("No transfer to %s was found." % str(bodies[target_id]["name"]))
			return {"error": "No transfer to %s was found." % str(bodies[target_id]["name"])}
		# (0.3.58) The choice between time and fuel (PlanOptions): the pairs that no other pair beats on both delta v and time, the one the
		# slider asks for (the knee of the curve until the player moves it). The refined search below then works with the same exchange rate.
		if not _excluded.is_empty():
			var viable: Array = []
			for pair: Dictionary in pairs:
				if not _is_excluded(float(pair["t_dep"]), float(pair["tof_days"])):
					viable.append(pair)
			pairs = viable
		# (0.3.70) Options that were solved before in this calculation are priced with their real first burn (see the check after the solution).
		for pair: Dictionary in pairs:
			for fix: Dictionary in _corrections:
				if absf(float(fix["t_dep"]) - float(pair["t_dep"])) < 1.0e-9 and absf(float(fix["tof_days"]) - float(pair["tof_days"])) < 1.0e-9:
					pair["dv"] = float(pair["dv"]) + float(fix["delta"])
					pair["dep"] = float(pair["dep"]) + float(fix["delta"])
		# (0.3.65) Aerobraking changes the price of the capture, so the options are priced with it where the target has an atmosphere
		# and the shield can take the arrival: without it the options of a ship that has fuel for the aerobraking plan only were all
		# "unaffordable" and the choice was a single option (Ceres to Earth). The arrivals the shield cannot take keep the propulsive price.
		aero_assumed = false
		last_grid_pair = {}
		var t_price := Time.get_ticks_msec()
		if (sibling or up) and aero_aim_rp <= 0.0 and not capture_at_apoapsis and not pairs.is_empty():
			var e_lo := INF
			var e_hi := -INF
			var dep_min := INF
			for pair: Dictionary in pairs:
				e_lo = minf(e_lo, float(pair["e_in"]))
				e_hi = maxf(e_hi, float(pair["e_in"]))
				dep_min = minf(dep_min, float(pair["dep"]))
			var aero_limit := AeroBraking.grid_limit(target_id, rp_t, ra_t, e_lo, e_hi, dep_min, t_start)
			if not aero_limit.is_empty():
				ctx["aero"] = aero_limit
				var n_aero := 0
				for pair: Dictionary in pairs:
					var priced := AeroBraking.grid_price(aero_limit, float(pair["e_in"]))
					if priced >= 0.0 and float(pair["dep"]) + priced < float(pair["dv"]):
						pair["dv"] = float(pair["dep"]) + priced
						pair["aero"] = true
						n_aero += 1
				_log("aerobraking: full braking up to %.1f km2/s2 (%.2f km/s), partial braking up to %.1f km2/s2 (%.2f km/s), the capture costs %s km/s at the knots: %d of %d options priced with it" % [
						float(aero_limit["e_full"]) if float(aero_limit["e_full"]) > -1.0e30 else -1.0, sqrt(2.0 * maxf(float(aero_limit["e_full"]), 0.0)),
						float(aero_limit["e_max"]), sqrt(2.0 * float(aero_limit["e_max"])), str(aero_limit["knots"]), n_aero, pairs.size()])
		var t_choose := Time.get_ticks_msec()
		var chosen := PlanOptions.choose(pairs, GameState.dv_left_kms() / 1.05)
		_log("pricing with aerobraking %d ms, choice on the slider %d ms" % [t_choose - t_price, Time.get_ticks_msec() - t_choose])
		if not chosen.is_empty():
			grid_pair = {"t_dep": float(chosen["t_dep"]), "tof_days": float(chosen["tof_days"]), "dep": float(chosen.get("dep", -1.0))}   # (0.3.70 dep)
			last_grid_pair = grid_pair.duplicate()
			aero_assumed = bool(chosen.get("aero", false))
		if not chosen.is_empty():
			var lambda_now := float(PlanOptions.last.get("lambda", 0.0))
			ctx["lambda"] = lambda_now
			best = {"total": float(chosen["dv"]), "score": float(chosen["dv"]) + lambda_now * float(chosen["days"]),
					"t_dep": float(chosen["t_dep"]), "tof_days": float(chosen["tof_days"]), "dep": float(chosen.get("dep", -1.0))}
			_log("time and fuel: %s; chosen %.4f km/s, %.1f days" % [str(PlanOptions.last.get("front", [])), float(chosen["dv"]), float(chosen["days"])])
		# (0.3.61) The refined search keeps within the options that are possible: no more delta v than the ship can use, no earlier arrival
		# than the fastest option of the first grid.
		var cap_dv := GameState.dv_left_kms() / 1.05
		var fastest_days := INF
		for pair: Dictionary in pairs:
			if float(pair["dv"]) <= cap_dv:
				fastest_days = minf(fastest_days, float(pair["days"]))
		if fastest_days < INF:
			ctx["dv_cap"] = cap_dv
			ctx["arr_min"] = t_start + fastest_days - 1.0e-9
		var dep_step := window / float(n_dep)
		var tof_step := (tof_max - tof_min) / float(n_tof)
		var refine_from := maxf(t_start, float(best["t_dep"]) - dep_step)
		var refine_to := minf(float(best["t_dep"]) + dep_step, t_start + window)
		var refine_key := "%s|%.9f,%.9f|%.9f,%.9f|%.9f|%.6f|%.9f|%d|%s" % [grid_key, refine_from, refine_to, float(best["tof_days"]), tof_step,
				float(ctx.get("lambda", 0.0)), float(ctx.get("dv_cap", INF)), float(ctx.get("arr_min", -INF)), 1 if ctx.has("aero") else 0, str(ctx.get("aero", {}))]
		var t_refine := Time.get_ticks_msec()
		var finer := {}
		if str(_refine_cache.get("key", "")) == refine_key:
			finer = (_refine_cache["finer"] as Dictionary).duplicate(true)
			_log("refined grid: reused (%d ms)" % (Time.get_ticks_msec() - t_refine))
		else:
			finer = _search(ctx, refine_from, refine_to, REFINE_DEP_SAMPLES,
					maxf(0.5 * tof_min, float(best["tof_days"]) - tof_step), float(best["tof_days"]) + tof_step, REFINE_TOF_SAMPLES)
			_refine_cache = {"key": refine_key, "finer": finer.duplicate(true)}
			_log("refined grid: searched in %d ms" % (Time.get_ticks_msec() - t_refine))
		if not finer.is_empty() and float(finer["score"]) < float(best["score"]):
			best = finer
		_log("refined grid: %s" % str(best))
	var t_dep := float(best["t_dep"])
	var tof_days := float(best["tof_days"])
	var t_arr := t_dep + tof_days
	var rv_dep := Trajectory.propagate(r0, v0, mu_o, _phase_seconds((t_dep - t_start) * DAY_S, period))
	var s_dep := {"frame": origin_id, "t": t_dep, "r": rv_dep[0], "v": rv_dep[1]}
	var burn_state := {}
	var dv_guess: Array = []
	var goal: Array = []
	if up:
		var r1: Array = Trajectory.rel_xy(frame, origin_id, t_dep)
		var v_moon: Array = Trajectory.vel_xy(frame, origin_id, t_dep)
		var guess := lambert(mu_f, r1, _scale(_rot90(_unit(r1)), rp_t * sgn), tof_days * DAY_S)
		if guess.is_empty():
			_log("No transfer to %s was found." % str(bodies[target_id]["name"]))
			return {"error": "No transfer to %s was found." % str(bodies[target_id]["name"])}
		var escape := escape_burn(origin_id, s_dep, Trajectory._sub(guess[0], v_moon))
		if escape.is_empty():
			_log("No way out of the orbit round %s towards %s was found." % [str(bodies[origin_id]["name"]), str(bodies[target_id]["name"])])
			return {"error": "No way out of the orbit round %s towards %s was found." % [str(bodies[origin_id]["name"]), str(bodies[target_id]["name"])]}
		var rv_b := Trajectory.propagate(rv_dep[0], rv_dep[1], mu_o, (float(escape["t"]) - t_dep) * DAY_S)
		burn_state = {"frame": origin_id, "t": float(escape["t"]), "r": rv_b[0], "v": rv_b[1]}
		dv_guess = escape["dv"]
	else:
		var r1: Array = rv_dep[0]
		var v_origin: Array = [0.0, 0.0]
		if sibling:
			r1 = Trajectory.rel_xy(frame, origin_id, t_dep)
			v_origin = Trajectory.vel_xy(frame, origin_id, t_dep)
		var rt: Array = Trajectory.rel_xy(frame, target_id, t_arr)
		var vt: Array = Trajectory.vel_xy(frame, target_id, t_arr)
		var sol := lambert(mu_f, r1, rt, tof_days * DAY_S)
		var aim: Array = [0.0, 0.0]
		for _n in 2:
			if sol.is_empty():
				break
			aim = _aim_point(mu_t, Trajectory._sub(sol[1], vt), rp_t, side)
			sol = lambert(mu_f, r1, Trajectory._add(rt, aim), tof_days * DAY_S)
		if sol.is_empty():
			_log("No transfer to %s was found." % str(bodies[target_id]["name"]))
			return {"error": "No transfer to %s was found." % str(bodies[target_id]["name"])}
		if sibling:
			if warm.is_empty():
				var vinf_origin: Array = Trajectory._sub(sol[0], v_origin)
				if _is_moon(origin_id):
					vinf_origin = FlightPlanner._moon_vinf(Trajectory._sub(sol[0], Trajectory.vel_xy("sun", str(bodies[origin_id]["parent"]), t_dep)), t_dep)
					if vinf_origin.is_empty():
						_log("No way out of the space of %s towards %s was found." % [str(bodies[bodies[origin_id]["parent"]]["name"]), str(bodies[target_id]["name"])])
						return {"error": "No way out of the space of %s towards %s was found." % [str(bodies[bodies[origin_id]["parent"]]["name"]), str(bodies[target_id]["name"])]}
				var escape := escape_burn(origin_id, s_dep, vinf_origin)
				if escape.is_empty():
					_log("No way out of the orbit round %s towards %s was found." % [str(bodies[origin_id]["name"]), str(bodies[target_id]["name"])])
					return {"error": "No way out of the orbit round %s towards %s was found." % [str(bodies[origin_id]["name"]), str(bodies[target_id]["name"])]}
				var rv_b := Trajectory.propagate(rv_dep[0], rv_dep[1], mu_o, (float(escape["t"]) - t_dep) * DAY_S)
				burn_state = {"frame": origin_id, "t": float(escape["t"]), "r": rv_b[0], "v": rv_b[1]}
				dv_guess = escape["dv"]
			goal = Trajectory._add(rt, aim)
		else:
			burn_state = s_dep
			dv_guess = Trajectory._sub(sol[0], rv_dep[1])
	if not warm.is_empty():
		burn_state = warm["burn_state"]
		dv_guess = warm["dv"]
	_log("first burn guess %.4f km/s at t=%.4f" % [Trajectory._len(dv_guess), float(burn_state["t"])])
	# (0.3.70) In flight on a closed orbit the burn itself (it can come later than the departure time, at the best point of the orbit) must be before
	# the limit (the first entry into the atmosphere): an option whose burn is after it is left out and the choice made again (Jon, 0.3.69 Test 5: the
	# fuel end of the slider chose a burn after the atmosphere had been entered).
	if dep_limit_jd < INF and float(burn_state["t"]) > dep_limit_jd:
		_log("the burn of the option %.4f / %.2f days is at t=%.4f, after the limit %.4f of the orbit: leaving it out" % [t_dep, tof_days, float(burn_state["t"]), dep_limit_jd])
		if _fallback_steps < FALLBACK_MAX_STEPS and not grid_pair.is_empty():
			_fallback_steps += 1
			_excluded.append(grid_pair)
			return _plan_inner(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)
		return {"error": "The burn would come after the ship has entered the atmosphere."}
	var end_jd := t_arr + (FLIGHT_MARGIN_UP_DAYS if up else (FLIGHT_MARGIN_SIB_DAYS if sibling else FLIGHT_MARGIN_DOWN_DAYS))
	var solved := {}
	var correction := {}
	if sibling:
		var sib := _solve_sibling(burn_state, dv_guess, goal, frame, target_id, rp_t, t_arr, end_jd, side)
		if sib.has("error"):
			if not warm.is_empty():
				return _plan_again_cold(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)
			return sib
		solved = sib["solved"]
		correction = sib["correction"]
	else:
		_deadline_ms = 0
		aim_sense = sgn if up else 0.0   # (0.3.100) from the Moon to Earth the course must pass Earth on the side of the wanted orbit
		solved = _newton(burn_state, dv_guess, target_id, rp_t, end_jd)
		aim_sense = 0.0
		_log("stage 2 %s" % ("failed" if solved.is_empty() else "done"))
	if solved.is_empty() and not warm.is_empty():
		return _plan_again_cold(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)
	if solved.is_empty():
		_log("The transfer to %s could not be aimed (no flight with the periapsis asked for was found)." % str(bodies[target_id]["name"]))
		# (0.3.62) A flight that cannot be aimed is not an option: it is left out of the grid (for this calculation only) and the choice is made
		# again with the same slider position, the front and the scale of the slider made from the options that are left.
		if _fallback_steps < FALLBACK_MAX_STEPS and not grid_pair.is_empty():
			_fallback_steps += 1
			_excluded.append(grid_pair)
			_log("leaving out the option %.4f / %.2f days (it cannot be aimed) and choosing again" % [float(grid_pair["t_dep"]), float(grid_pair["tof_days"])])
			return _plan_inner(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)
		return {"error": "The transfer to %s could not be aimed (no flight with the periapsis asked for was found)." % str(bodies[target_id]["name"])}
	# (0.3.74) The departure burn must not push the ship deeper into the atmosphere of the body it is leaving (Jon, 0.3.73 Test 5: after a rescue burn to
	# p167 a200 a plan to Phobos via Mars had a slightly inward burn and the ship burned up at once). Such an option is left out and the choice made again.
	var push_text := _burn_pushes_into_atmosphere(burn_state, solved["dv"])
	if push_text != "":
		_log("the first burn of the option %.4f / %.2f days: %s" % [t_dep, tof_days, push_text])
		if not warm.is_empty():
			return _plan_again_cold(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)
		if _fallback_steps < FALLBACK_MAX_STEPS and not grid_pair.is_empty():
			_fallback_steps += 1
			_excluded.append(grid_pair)
			return _plan_inner(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)
		return {"error": push_text}
	# (0.3.70) The slider only offers options that no other option beats, judged by the estimates of the grid. An option whose real first burn comes out
	# well above its estimate (Moon to Ceres: the slow end of the slider cost more fuel than the middle) is priced with the real burn and the choice made again.
	if warm.is_empty() and not grid_pair.is_empty() and float(best.get("dep", -1.0)) > 0.0 and _fallback_steps < FALLBACK_MAX_STEPS:
		# (the refined option next to the grid option that the slider chose has about the same error as that option, which gets the correction)
		var delta := Trajectory._len(solved["dv"]) - float(best["dep"])
		if delta > CORRECTION_MIN_KMS:
			_fallback_steps += 1
			_corrections.append({"t_dep": float(grid_pair["t_dep"]), "tof_days": float(grid_pair["tof_days"]), "delta": delta})
			_log("the first burn of the option %.4f / %.2f days is %.3f km/s above its estimate: pricing the option with the real burn and choosing again" % [
					float(grid_pair["t_dep"]), float(grid_pair["tof_days"]), delta])
			return _plan_inner(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)
	var ctx_out := {"origin": origin_id, "target": target_id, "frame": frame, "up": up, "sibling": sibling, "orbit": orbit,
			"rp_t": rp_t, "ra_t": ra_t, "sgn": sgn, "origin_dir": Kepler.direction(orbit_segment), "mu_t": mu_t}
	if aero_aim_rp <= 0.0 and not up and not capture_at_apoapsis:
		_warm = {"key": warm_key, "t_dep": t_dep, "tof_days": tof_days, "burn_state": burn_state, "dv": solved["dv"]}
	var made := _assemble(ctx_out, burn_state, solved, correction)
	if not made.has("error") and not PlanOptions.last.is_empty():
		made["tradeoff"] = PlanOptions.last.duplicate(true)   # (0.3.58) for the slider
	return made


## (0.3.28) The warm start did not work out: the plan again from scratch (the cache is cleared, so plan() takes the whole way).
static func _plan_again_cold(origin_id: String, orbit_segment: Dictionary, target_id: String, t_start: float, orbit: Dictionary, rp_t: float, ra_t: float) -> Dictionary:
	_log("the warm start did not work out, planning again from scratch")
	_warm = {}
	return _plan_inner(origin_id, orbit_segment, target_id, t_start, orbit, rp_t, ra_t)


## (0.3.19) Planet to planet, from the burn state: stage 1 (the path in the space of the Sun passes the aim point) and then the invisible
## course correction at the exit from the sphere of influence (instead of stage 2). Used by plan() and by FlightPlanner (a new course from
## the state of a ship in flight). Returns {"solved": {"dv", "info"} or {}, "correction": {...} or {}} or {"error": text}.
static func _solve_sibling(burn_state: Dictionary, dv_start: Array, goal: Array, frame: String, target_id: String, rp_t: float, t_arr: float,
		end_jd: float, side: float) -> Dictionary:
	var bodies := GameState.bodies
	var dv_guess: Array = dv_start
	var loose_aim := false
	_deadline_ms = Time.get_ticks_msec() + CORRECTION_TRIGGER_MS   # (0.3.14) stages 1 and 2 must converge within this time
	# Stage 1: the path in the space of the Sun passes the aim point at the arrival time (the full flight is not needed yet).
	var aimed := _aim_newton(burn_state, dv_guess, frame, goal, t_arr)
	if aimed.is_empty() and float(_diag["best_n"]) < STAGE1_LOOSE_KM and not (_diag["best_x"] as Array).is_empty():
		# (0.3.14) stage 1 stalled but got close: the course correction at the exit from the sphere of influence finishes the job
		aimed = (_diag["best_x"] as Array).duplicate()
		loose_aim = true
		_log("stage 1 stalled with a miss of %.0f km; the course correction will finish it" % float(_diag["best_n"]))
	if aimed.is_empty():
		_deadline_ms = 0
		_log("The transfer to %s could not be aimed (stage 1)." % str(bodies[target_id]["name"]))
		return {"error": "The transfer to %s could not be aimed (stage 1)." % str(bodies[target_id]["name"])}
	dv_guess = aimed
	_log("stage 1 done: %.4f km/s" % Trajectory._len(dv_guess))
	_deadline_ms = 0
	var solved := {}
	# (0.3.15) Planet to planet: no stage 2. The invisible course correction at the exit from the sphere of influence (no animation,
	# no fuel) finishes the plan after stage 1; it is skipped when the periapsis flown is already within CORRECTION_SKIP_FRACTION.
	_log("course correction at the exit from the sphere of influence (instead of stage 2)")
	var correction := _correct_at_exit(burn_state, dv_guess, frame, target_id, rp_t, t_arr, end_jd, side)
	if not correction.is_empty():
		solved = {"dv": dv_guess, "info": correction["info"]}
	elif not loose_aim:
		# the last resort: stage 2 from the burn of stage 1 (as in 0.3.13)
		_log("the course correction failed, trying stage 2")
		solved = _newton(burn_state, dv_guess, target_id, rp_t, end_jd)
		_log("stage 2 %s" % ("failed" if solved.is_empty() else "done"))
	return {"solved": solved, "correction": correction}


## (0.3.19) The plan (in the format of the game) from a solved flight: the legs of the flight, the capture burn at the periapsis at the
## target and the result dictionary. ctx: origin, target, frame, up, sibling, orbit, rp_t, ra_t, sgn, origin_dir, mu_t.
static func _assemble(ctx: Dictionary, burn_state: Dictionary, solved: Dictionary, correction: Dictionary) -> Dictionary:
	var bodies := GameState.bodies
	var origin_id: String = ctx["origin"]
	var target_id: String = ctx["target"]
	var frame: String = ctx["frame"]
	var up: bool = ctx["up"]
	var sibling: bool = ctx["sibling"]
	var orbit: Dictionary = ctx["orbit"]
	var aero_pass := aero_aim_rp > 0.0   # (0.3.21) the flight ends at the periapsis of the aerobraking passes, not at the target orbit
	var apo_capture := capture_at_apoapsis and not aero_pass   # (0.3.45) the flight ends at the apoapsis of the target orbit
	var rp_t: float = aero_orbit_rp if (aero_pass or apo_capture) else float(ctx["rp_t"])
	var ra_t: float = ctx["ra_t"]
	var sgn: float = ctx["sgn"]
	var mu_t: float = ctx["mu_t"]
	var dv: Array = solved["dv"]
	var info: Dictionary = solved["info"]
	var t_burn := float(burn_state["t"])
	var t_capture := float(info["t"])
	# The legs of the flight: one for each stretch in the space of one body, up to the periapsis at the target.
	var flight_legs: Array = []
	var all_segments: Array = info["segments"]
	if not correction.is_empty():
		all_segments = (correction["before"] as Array) + (info["segments"] as Array)   # (0.3.14) the escape stretch, then the corrected flight
	for segment: Dictionary in all_segments:
		var seg_frame := str(segment["frame"])
		var seg := Trajectory.segment_from_state({"frame": seg_frame, "t": float(segment["t0"]), "r": segment["r0"], "v": segment["v0"]})
		flight_legs.append({"parent": seg_frame, "segment": seg, "t_start": float(segment["t0"]), "kind": "transfer",
				"label": _leg_label(seg_frame, origin_id, target_id, up, sibling)})
		if seg_frame == target_id:
			break
	flight_legs[0]["t_start"] = t_burn
	var first: Dictionary = flight_legs[0]
	# The capture burn at the periapsis.
	var r_p: Array = info["r"]
	var v_p: Array = info["v"]
	var dv_capture := aero_ref_dv
	var final_segment: Dictionary
	if aero_pass:
		# (0.3.21) No capture burn here: the ship stays on the arrival hyperbola, whose periapsis is in the atmosphere. AeroBraking.apply
		# adds the passes and the burns after them; the numbers of the plan without aerobraking (dv_capture) are the reference.
		final_segment = Trajectory.segment_from_state({"frame": target_id, "t": t_capture, "r": r_p, "v": v_p})
	else:
		# (0.3.86) The side of the capture burn (the periapsis of the orbit it makes is on one side of the flight path angle or the other) is
		# chosen for the burn plus the turn of the axis that is left (OrbitSolver.burn_to_orbit with the target axis), as the search of
		# OrbitSolver does; before, the cheaper burn alone decided and the turn of the axis was added afterwards. A circular target has no
		# axis, and the capture at the apoapsis (apo_capture) keeps its own rule.
		var target_axis := NAN
		if not apo_capture and not OrbitControl.is_circular(rp_t, ra_t):
			target_axis = deg_to_rad(float(orbit.get("offset_deg", 0.0)))
		var capture := OrbitSolver.burn_to_orbit(r_p, v_p, mu_t, rp_t, ra_t, sgn, target_axis)
		if capture.is_empty():
			_log("The capture at %s did not work out (the periapsis is off by more than 0.1 %%)." % str(bodies[target_id]["name"]))
			return {"error": "The capture at %s did not work out (the periapsis is off by more than 0.1 %%)." % str(bodies[target_id]["name"])}
		dv_capture = Trajectory._len(capture["dv"])
		final_segment = Trajectory.segment_from_state({"frame": target_id, "t": t_capture, "r": r_p, "v": capture["v_new"]})
	var energy := float(Trajectory.elements(r_p, v_p, mu_t)["energy"])
	# (0.3.99) For the question of the direction switch (CW on a plan from the Moon to Earth showed the same route): the side the arrival passes the body on.
	_log("arrival at %s: the course passes it %s, the wanted orbit is %s%s" % [str(bodies[target_id]["name"]),
			"counter-clockwise" if _cross(r_p, v_p) > 0.0 else "clockwise", "counter-clockwise" if sgn > 0.0 else "clockwise",
			" (aerobraking passes)" if aero_pass else ""])
	var burn_text := "Transfer: departure burn %s, arrival (%s at %s) %s, flight %s." % [
			GameState.date_text(t_burn), "capture at the apoapsis of the orbit" if apo_capture else "periapsis", str(bodies[target_id]["name"]),
			GameState.date_text(t_capture), OrbitSolver._span_text(t_capture - t_burn)]
	var result := {
		"origin_id": origin_id,
		"target_id": target_id,
		"target_name": bodies[target_id]["name"],
		"frame": frame,   # (the system the transfer happens in, for the view before the departure)
		"t_dep": t_burn,
		"t_arr": t_capture,
		"flight_days": t_capture - t_burn,
		"dv_departure": Trajectory._len(dv),
		"dv_arrival": dv_capture,
		"transfer_segment": first["segment"],
		"flight_legs": flight_legs,
		"mid_legs": flight_legs.slice(1),
		"new_solver": true,
		"committed": false,
		"departure_done": false,
		"arrival_seen": false,
		"target_orbit": orbit,
		"rp_t": rp_t,
		"ra_t": ra_t,
		"offset_deg": float(orbit.get("offset_deg", 0.0)),
		"dv_circularize": 0.0,
		"arrival_energy": energy,
		"capture_phase_deg": float(final_segment["argument_of_periapsis_deg"]),
		"capture_anomaly": 0.0 if aero_pass else float(final_segment["mean_anomaly_deg"]) * float(Kepler.direction(final_segment)),
		"gm_target": mu_t,
		"dv_capture": dv_capture,
		"orbit_dir": int(sgn),
		"origin_dir": int(ctx["origin_dir"]),
		"reverse_capture": false,
		"capture_at_apoapsis": apo_capture,
		"aim_miss_km": 0.0,
		"burn_note": burn_text,
		"course_correction_ms": 0.0 if correction.is_empty() else 1000.0 * Trajectory._len(correction["dv"]),
	}
	result["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	AeroBraking._use_propulsive_capture(result)
	return result
