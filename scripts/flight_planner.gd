class_name FlightPlanner
extends RefCounted
## Version 0.3.19 (step 5c of the build order of Prototype 3, B-057): a new course for a ship that is IN FLIGHT, planned from its own state
## (position and velocity at the burn time, whatever space it is in: the space of Earth, of Mars or of the Sun), with the same trajectory
## core and the same pieces as the transfers from a parking orbit (TransferSolver). Ported from the Python study (exp_5c*.py).
##
## Three cases, by the space the ship is in at the burn time:
##   - the space of the target itself (a new orbit round the body the ship is flying to or away from): the cheapest orbit change from the
##     state (OrbitSolver.plan_from_state, one or two burns; it also works on a hyperbola); on the way IN a small aim burn that puts the
##     periapsis where the orbit needs it plus the capture burn at the periapsis is often cheaper, and is used when it is;
##   - the space of the Sun (the ship is on its way between the planets): a Lambert arc from the state to the target, the aim point
##     shifted so that the periapsis comes out right, Newton's method on the full flight (stage 2 of the transfer solver);
##   - the space of another planet (the ship has just left Earth or Mars and flies on a hyperbola): the burn is made at the state, stage 1
##     (the path in the space of the Sun passes the aim point) and the invisible course correction at the exit from the sphere of
##     influence (TransferSolver._solve_sibling).
## Anything else (the Moon in either role) returns {"fallback": true}: the old planner (CourseChange) takes over.
## The result is a plan in the format of the game, "midflight": true, "new_solver": true.

const FRAMES := ["earth", "mars", "sun", "moon"]   # the spaces the ship can start from
const TARGETS := ["earth", "mars", "moon"]         # the bodies it can be sent to
const PLANETS := ["earth", "mars"]
const MOON_TOF_MIN_DAYS := 0.5                # (0.3.20) flights between Earth and the Moon
const MOON_TOF_MAX_DAYS := 8.0
const MOON_END_MARGIN_DAYS := 4.0
const SUN_TOF_MIN_DAYS := 5.0                 # flight times tried from the Sun's space (a geometric grid)
const SUN_TOF_MAX_DAYS := 700.0
const SIB_TOF_MIN_DAYS := 60.0                # ... and from the space of a planet
const SIB_TOF_MAX_DAYS := 700.0
const TOF_SAMPLES := 60
const TOF_REFINE_FRACTION := 0.08             # the best flight time is refined within this fraction
const TOF_REFINE_SAMPLES := 16
const TOF_TRIES := 3                          # the next best (different) flight times are tried when one does not work out
const TOF_DISTINCT := 0.15                    # ... where "different" means by more than this fraction
const END_MARGIN_DAYS := 40.0                 # the flight of a Newton step is calculated this long after the planned arrival
const MOON_EARTH_CLEARANCE_KM := 20000.0       # (0.3.26) to the Moon from outside Earth's space: the line to the Moon must pass Earth at least this far (periapsis radius)
const PERI_END_MARGIN_DAYS := 3.0             # for an aim burn on the way in: the flight is calculated this long after the periapsis


## True when the ship's state at jd is one this planner can plan from, for this destination.
static func handles(target_id: String, jd: float) -> bool:
	if not TARGETS.has(target_id):
		return false
	var state := Trajectory.ship_state(jd)
	return case_for(str(state["frame"]), target_id) != ""


## (0.3.20) Which kind of plan goes from the space `frame` to the body `target_id` ("" when none does):
## here (the same body), sun (from the space of the Sun to a planet), sibling (a planet to the other), down (Earth to the Moon),
## up (the Moon to Earth), moon_out (the Moon to another planet, out of the space of Earth).
static func case_for(frame: String, target_id: String) -> String:
	if not FRAMES.has(frame) or not TARGETS.has(target_id):
		return ""
	if frame == target_id:
		return "here"
	if frame == "sun":
		return "sun" if (PLANETS.has(target_id) or target_id == "moon") else ""   # (0.3.26) also the Moon, from the space of the Sun
	if PLANETS.has(frame):
		if PLANETS.has(target_id):
			return "sibling"
		if target_id == "moon":
			return "down" if frame == "earth" else "sibling"   # (0.3.26) Mars space to the Moon: out of Mars, across the Sun, into Earth's space
		return ""
	if frame == "moon":
		if target_id == "earth":
			return "up"
		return "moon_out" if target_id == "mars" else ""
	return ""


## The new course: burn at t_burn (not earlier than that: the burn of an orbit change is the cheapest within the next two days) from the
## state of the ship, to the target orbit (as in CourseChange.make_plan). Returns a plan, {"error": text} or {"fallback": true}.
static func plan(target_id: String, t_burn: float, target_orbit: Dictionary) -> Dictionary:
	TransferSolver._t_begin_ms = Time.get_ticks_msec()
	TransferSolver._deadline_ms = 0
	if not TARGETS.has(target_id):
		return {"fallback": true}
	var state := Trajectory.ship_state(t_burn)
	var frame := str(state["frame"])
	var kind := case_for(frame, target_id)
	if kind == "":
		return {"fallback": true}
	var bodies := GameState.bodies
	var target: Dictionary = bodies[target_id]
	var orbit := MissionPlanner.default_target_orbit(target_id)
	orbit.merge(target_orbit, true)
	var pair := OrbitControl.normalise(float(orbit["rp_alt_km"]), float(orbit["ra_alt_km"]), "rp")
	orbit["rp_alt_km"] = pair.x
	orbit["ra_alt_km"] = pair.y
	orbit["dir"] = -1 if int(orbit.get("dir", 1)) < 0 else 1
	var rp_t := float(target["radius_km"]) + pair.x
	var ra_t := float(target["radius_km"]) + pair.y
	var sgn := float(orbit["dir"])
	var side := -sgn
	# (0.3.21) With aerobraking (AeroBraking.plan_with_aero) the arrival is aimed at the periapsis of the passes: the solvers get that
	# radius in place of the periapsis of the target orbit, and TransferSolver._assemble the orbit's own one (aero_orbit_rp).
	var aim_rp := TransferSolver.aero_aim_rp if TransferSolver.aero_aim_rp > 0.0 and kind != "here" else rp_t
	TransferSolver.aero_orbit_rp = rp_t
	if kind == "here":
		TransferSolver.aero_aim_rp = -1.0   # (an orbit change round the body the ship is at has no aerobraking in the new planner yet)
	TransferSolver._log("in-flight plan to %s from the state in the space of %s at t=%.4f: r %.1f km, v %.5f km/s; target orbit rp %.1f km, ra %.1f km" % [
			target_id, frame, t_burn, Trajectory._len(state["r"]), Trajectory._len(state["v"]), rp_t, ra_t])
	var result := {}
	match kind:
		"here":
			result = _plan_here(state, target_id, orbit, rp_t, ra_t, sgn)
			result["aero_skip"] = true
		"sun":
			result = _plan_in_sun(state, target_id, orbit, aim_rp, ra_t, sgn, side)
		"down":
			result = _plan_down(state, target_id, orbit, aim_rp, ra_t, sgn, side)
		"up":
			result = _plan_up(state, target_id, orbit, aim_rp, ra_t, sgn)
		_:
			result = _plan_from_space_of(state, target_id, orbit, aim_rp, ra_t, sgn, side)   # sibling and moon_out
	if result.has("error") or result.has("fallback"):
		return result
	result["midflight"] = true
	result["mid_offsets"] = {}
	if not result.has("burn_note") or not bool(result.get("orbit_change", false)):
		result["burn_note"] = "Course change: burn in %s, arrival (periapsis at %s) %s, flight %s." % [
				OrbitSolver._span_text(float(result["t_dep"]) - GameState.time_jd), str(target["name"]),
				GameState.date_text(float(result["t_arr"])), OrbitSolver._span_text(float(result["t_arr"]) - float(result["t_dep"]))]
	return result


## (0.3.27) A rough estimate (km/s) of the departure burn of a new course, from the straight Lambert arc of the best flight time (no aiming,
## no solving; a few milliseconds), for the lead time of the burn: the precise plan is then made once, with the burn already allowed for.
## Returns -1.0 where there is no cheap estimate (the caller then uses the lead time without the burn and checks the plan afterwards).
static func rough_burn_kms(target_id: String, t_burn: float) -> float:
	if not TARGETS.has(target_id):
		return -1.0
	var state := Trajectory.ship_state(t_burn)
	if case_for(str(state["frame"]), target_id) != "sun":
		return -1.0
	var target: Dictionary = GameState.bodies[target_id]
	var orbit := MissionPlanner.default_target_orbit(target_id)
	orbit.merge(GameState.target_orbits.get(target_id, {}), true)
	var rp_t := float(target["radius_km"]) + float(orbit["rp_alt_km"])
	var t0 := float(state["t"])
	var candidates := _tof_candidates("sun", state["r"], state["v"], "sun", 0.0, 0.0, [0.0, 0.0], target_id, t0, SUN_TOF_MIN_DAYS, SUN_TOF_MAX_DAYS, rp_t)
	for tof: float in candidates:
		var arc := _aimed_arc("sun", state["r"], target_id, t0, tof, rp_t, 1.0)
		if not arc.is_empty():
			return Trajectory._len(Trajectory._sub(arc[0], state["v"]))
	return -1.0


static func _cost(result: Dictionary) -> float:
	return float(result["dv_departure"]) + float(result["dv_arrival"])


# ---------------------------------------------------------------- the space of the target
static func _plan_here(state: Dictionary, target_id: String, orbit: Dictionary, rp_t: float, ra_t: float, sgn: float) -> Dictionary:
	var change := OrbitSolver.plan_from_state(state, orbit, rp_t, ra_t)
	var mu := Trajectory.gm_of(target_id)
	var el := Trajectory.elements(state["r"], state["v"], mu)
	var inbound := is_inf(float(el["period"])) and Trajectory._dot(state["r"], state["v"]) < 0.0
	if not inbound:
		TransferSolver._log("orbit change from the state: %s" % ("failed (%s)" % str(change["error"]) if change.has("error") else "%.4f km/s" % _cost(change)))
		return change
	# On the way in: a small burn that aims the periapsis, and the capture burn there.
	var aimed := _aim_and_capture(state, target_id, orbit, rp_t, ra_t, sgn)
	TransferSolver._log("aim and capture: %s; orbit change: %s" % [
			("failed (%s)" % str(aimed["error"])) if aimed.has("error") else "%.4f km/s" % _cost(aimed),
			("failed (%s)" % str(change["error"])) if change.has("error") else "%.4f km/s" % _cost(change)])
	if aimed.has("error"):
		return change
	if change.has("error") or _cost(aimed) < _cost(change):
		return aimed
	return change


static func _aim_and_capture(state: Dictionary, target_id: String, orbit: Dictionary, rp_t: float, ra_t: float, sgn: float) -> Dictionary:
	var peri := TransferSolver._peri_info([{"frame": target_id, "t0": float(state["t"]), "r0": state["r"], "v0": state["v"]}], target_id)
	if peri.is_empty():
		return {"error": "no periapsis ahead"}
	var end_jd := float(peri["t"]) + PERI_END_MARGIN_DAYS
	var solved := TransferSolver._newton(state, [0.0, 0.0], target_id, rp_t, end_jd)
	if solved.is_empty():
		return {"error": "the periapsis could not be aimed"}
	var ctx := {"origin": target_id, "target": target_id, "frame": target_id, "up": false, "sibling": false, "orbit": orbit,
			"rp_t": rp_t, "ra_t": ra_t, "sgn": sgn, "origin_dir": 1 if TransferSolver._cross(state["r"], state["v"]) > 0.0 else -1,
			"mu_t": Trajectory.gm_of(target_id)}
	return TransferSolver._assemble(ctx, state, solved, {})


# ---------------------------------------------------------------- flight times
## The cost (departure + capture, km/s) of the arc from r1 (with the velocity v1, in the space of the Sun) to the target in `tof` days, or
## -1 when there is no arc. With a body (the ship leaves its space) the departure is the burn from the velocity v1 relative to it.
static func _arc_cost(frame: String, r1: Array, v1: Array, origin_id: String, rn_o: float, speed_o: float, v_origin: Array, target_id: String, t_dep: float, tof: float, rp_t: float) -> float:
	var t_arr := t_dep + tof
	var mu := Trajectory.gm_of(frame)
	var mu_t := Trajectory.gm_of(target_id)
	var rt: Array = Trajectory.rel_xy(frame, target_id, t_arr)
	var vt: Array = Trajectory.vel_xy(frame, target_id, t_arr)
	var sol := TransferSolver.lambert(mu, r1, rt, tof * TransferSolver.DAY_S)
	if sol.is_empty():
		return -1.0
	var dep := 0.0
	if origin_id == frame:
		dep = Trajectory._len(Trajectory._sub(sol[0], v1))
	elif origin_id == "moon":
		# (0.3.20) out of the space of Earth from the Moon: the velocity at infinity relative to Earth is turned into the one relative to the Moon
		var vinf_m := _moon_vinf(Trajectory._sub(sol[0], Trajectory.vel_xy("sun", "earth", t_dep)), t_dep)
		if vinf_m.is_empty():
			return -1.0
		var vm2 := Trajectory._dot(vinf_m, vinf_m)
		dep = absf(sqrt(vm2 + 2.0 * Trajectory.gm_of("moon") / rn_o) - speed_o)
	else:
		var vi := Trajectory._len(Trajectory._sub(sol[0], v_origin))
		dep = absf(sqrt(vi * vi + 2.0 * Trajectory.gm_of(origin_id) / rn_o) - speed_o)
	var va := Trajectory._len(Trajectory._sub(sol[1], vt))
	if target_id == "moon":
		# (0.3.26) Arriving at the Moon from outside the space of Earth: the ship comes in on a hyperbola of Earth, not of the Moon. Its
		# velocity relative to the Moon at the Moon is worked out from that (the straight line to the Moon's place, bent by Earth's pull
		# only in speed), and a flight whose line runs too close to Earth before it reaches the Moon is left out (the Moon is behind Earth).
		var vinf_e: Array = Trajectory._sub(sol[1], Trajectory.vel_xy("sun", "earth", t_arr))
		var vi2 := Trajectory._dot(vinf_e, vinf_e)
		if vi2 < 1.0e-9:
			return -1.0
		var rm_e: Array = Trajectory.rel_xy("earth", "moon", t_arr)
		var u: Array = TransferSolver._unit(vinf_e)
		var mu_e := Trajectory.gm_of("earth")
		if Trajectory._dot(rm_e, u) > 0.0:
			var b := absf(TransferSolver._cross(rm_e, u))
			var rp_earth := -mu_e / vi2 + sqrt(mu_e * mu_e / (vi2 * vi2) + b * b)
			if rp_earth < MOON_EARTH_CLEARANCE_KM:
				return -1.0
		var speed_m := sqrt(vi2 + 2.0 * mu_e / Trajectory._len(rm_e))
		va = Trajectory._len(Trajectory._sub(TransferSolver._scale(u, speed_m), Trajectory.vel_xy("earth", "moon", t_arr)))
	var cap := sqrt(va * va + 2.0 * mu_t / rp_t) - sqrt(mu_t / rp_t)
	return dep + cap


## The flight times to try, best first: a coarse geometric grid, each local choice refined; times closer than TOF_DISTINCT to a better one are left out.
static func _tof_candidates(frame: String, r1: Array, v1: Array, origin_id: String, rn_o: float, speed_o: float, v_origin: Array, target_id: String, t_dep: float,
		tof_min: float, tof_max: float, rp_t: float) -> Array:
	var grid: Array = []
	for i in TOF_SAMPLES + 1:
		var tof := tof_min * pow(tof_max / tof_min, float(i) / float(TOF_SAMPLES))
		var cost := _arc_cost(frame, r1, v1, origin_id, rn_o, speed_o, v_origin, target_id, t_dep, tof, rp_t)
		if cost >= 0.0:
			grid.append([cost, tof])
	grid.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var chosen: Array = []
	for entry: Array in grid:
		var tof := float(entry[1])
		var distinct := true
		for other: float in chosen:
			if absf(tof - other) / other < TOF_DISTINCT:
				distinct = false
				break
		if not distinct:
			continue
		var best_tof := tof
		var best_cost := float(entry[0])
		for k in TOF_REFINE_SAMPLES + 1:
			var t2 := tof * (1.0 - TOF_REFINE_FRACTION + 2.0 * TOF_REFINE_FRACTION * float(k) / float(TOF_REFINE_SAMPLES))
			var c2 := _arc_cost(frame, r1, v1, origin_id, rn_o, speed_o, v_origin, target_id, t_dep, t2, rp_t)
			if c2 >= 0.0 and c2 < best_cost:
				best_cost = c2
				best_tof = t2
		chosen.append(best_tof)
		if chosen.size() >= TOF_TRIES:
			break
	return chosen


## The Lambert arc (aimed, so that the arrival hyperbola has its periapsis rp_t) from r1 for the flight time tof: [v at departure, aim point
## relative to the target, goal point] or [].
static func _aimed_arc(frame: String, r1: Array, target_id: String, t_dep: float, tof: float, rp_t: float, side: float) -> Array:
	var mu := Trajectory.gm_of(frame)
	var mu_t := Trajectory.gm_of(target_id)
	var t_arr := t_dep + tof
	var rt: Array = Trajectory.rel_xy(frame, target_id, t_arr)
	var vt: Array = Trajectory.vel_xy(frame, target_id, t_arr)
	var sol := TransferSolver.lambert(mu, r1, rt, tof * TransferSolver.DAY_S)
	var aim: Array = [0.0, 0.0]
	for _n in 2:
		if sol.is_empty():
			return []
		aim = TransferSolver._aim_point(mu_t, Trajectory._sub(sol[1], vt), rp_t, side)
		sol = TransferSolver.lambert(mu, r1, Trajectory._add(rt, aim), tof * TransferSolver.DAY_S)
	if sol.is_empty():
		return []
	return [sol[0], aim, Trajectory._add(rt, aim)]


# ---------------------------------------------------------------- the space of the Sun
static func _plan_in_sun(state: Dictionary, target_id: String, orbit: Dictionary, rp_t: float, ra_t: float, sgn: float, side: float) -> Dictionary:
	var t0 := float(state["t"])
	var r1: Array = state["r"]
	var v1: Array = state["v"]
	# (0.3.28) The plan with aerobraking that follows the propulsive plan from the same state starts from its flight time and burn.
	var warm_key := "sun|%s|%.6f|%.3f|%.5f" % [target_id, t0, Trajectory._len(r1), Trajectory._len(v1)]
	var warm := {}
	if TransferSolver.aero_aim_rp > 0.0 and str(TransferSolver._warm.get("key", "")) == warm_key:
		warm = TransferSolver._warm
	var candidates: Array = []
	if warm.is_empty():
		candidates = _tof_candidates("sun", r1, v1, "sun", 0.0, 0.0, [0.0, 0.0], target_id, t0, SUN_TOF_MIN_DAYS, SUN_TOF_MAX_DAYS, rp_t)
	else:
		candidates = [float(warm["tof_days"])]
		TransferSolver._log("warm start from the propulsive plan: flight time %.1f days" % float(warm["tof_days"]))
	if candidates.is_empty():
		return {"error": "No course to %s was found from here." % str(GameState.bodies[target_id]["name"])}
	for tof: float in candidates:
		TransferSolver._log("in the space of the Sun: flight time %.1f days" % tof)
		var t_arr := t0 + tof
		var end_jd := t_arr + (MOON_END_MARGIN_DAYS if target_id == "moon" else END_MARGIN_DAYS)
		var dv0: Array = []
		if not warm.is_empty():
			dv0 = warm["dv"]
		else:
			var arc := _aimed_arc("sun", r1, target_id, t0, tof, rp_t, side)
			if arc.is_empty():
				continue
			dv0 = Trajectory._sub(arc[0], v1)
			if target_id == "moon":
				# (0.3.26) the straight arc to the Moon's place misses it once Earth's pull is counted: aim the real flight at the Moon first
				var aimed := TransferSolver._aim_at_moon(state, dv0, target_id, rp_t, side, t_arr)
				if aimed.is_empty():
					TransferSolver._log("this flight time could not be aimed at the Moon, trying the next one")
					continue
				dv0 = aimed
		var solved := TransferSolver._newton(state, dv0, target_id, rp_t, end_jd)
		if solved.is_empty():
			# Newton can stall at its noise floor: the Lambert estimate is kept when it is already close enough.
			var m0 := TransferSolver._measure(state, dv0, target_id, end_jd)
			if not m0.is_empty() and absf(float(m0["rp"]) - rp_t) <= TransferSolver.ACCEPT_FRACTION * rp_t:
				solved = {"dv": dv0, "info": m0}
		if solved.is_empty():
			TransferSolver._log("this flight time did not work out, trying the next one")
			continue
		if _wrong_sense(solved["info"], target_id, sgn):
			continue
		var ctx := {"origin": "sun", "target": target_id, "frame": "sun", "up": false, "sibling": false, "orbit": orbit, "rp_t": rp_t, "ra_t": ra_t,
				"sgn": sgn, "origin_dir": 1, "mu_t": Trajectory.gm_of(target_id)}
		var assembled := TransferSolver._assemble(ctx, state, solved, {})
		if not assembled.has("error"):
			if TransferSolver.aero_aim_rp <= 0.0:
				TransferSolver._warm = {"key": warm_key, "tof_days": tof, "dv": solved["dv"]}
			return assembled
	if not warm.is_empty():
		TransferSolver._log("the warm start did not work out, planning again from scratch")
		TransferSolver._warm = {}
		return _plan_in_sun(state, target_id, orbit, rp_t, ra_t, sgn, side)
	return {"error": "No course to %s was found from here (no flight with the periapsis asked for)." % str(GameState.bodies[target_id]["name"])}


## (0.3.27) True when the flight arrives at the Moon on the wrong side: the orbit at the periapsis goes round the Moon the other way from
## the one asked for (sgn +1 counter-clockwise, -1 clockwise), so that the capture burn would have to turn the ship round. Only for the Moon.
static func _wrong_sense(info: Dictionary, target_id: String, sgn: float) -> bool:
	if target_id != "moon" or not info.has("r") or not info.has("v"):
		return false
	var h := TransferSolver._cross(info["r"], info["v"])
	if h * sgn < 0.0:
		TransferSolver._log("this flight arrives at the Moon on the wrong side (the orbit goes the other way round), trying the next flight time")
		return true
	return false


# ---------------------------------------------------------------- the space of another planet
static func _plan_from_space_of(state: Dictionary, target_id: String, orbit: Dictionary, rp_t: float, ra_t: float, sgn: float, side: float) -> Dictionary:
	var origin := str(state["frame"])
	var t0 := float(state["t"])
	var rb: Array = Trajectory.rel_xy("sun", origin, t0)
	var vb: Array = Trajectory.vel_xy("sun", origin, t0)
	var r1: Array = Trajectory._add(rb, state["r"])
	var v1: Array = Trajectory._add(vb, state["v"])
	var rn_o := Trajectory._len(state["r"])
	var speed_o := Trajectory._len(state["v"])
	# (0.3.28) The plan with aerobraking that follows the propulsive plan from the same state starts from its flight time and burn.
	var warm_key := "sib|%s|%s|%.6f|%.3f|%.5f" % [origin, target_id, t0, rn_o, speed_o]
	var warm := {}
	if TransferSolver.aero_aim_rp > 0.0 and str(TransferSolver._warm.get("key", "")) == warm_key:
		warm = TransferSolver._warm
	var candidates: Array = []
	if warm.is_empty():
		candidates = _tof_candidates("sun", r1, v1, origin, rn_o, speed_o, vb, target_id, t0, SIB_TOF_MIN_DAYS, SIB_TOF_MAX_DAYS, rp_t)
	else:
		candidates = [float(warm["tof_days"])]
		TransferSolver._log("warm start from the propulsive plan: flight time %.1f days" % float(warm["tof_days"]))
	if candidates.is_empty():
		return {"error": "No course to %s was found from here." % str(GameState.bodies[target_id]["name"])}
	var mu_o := Trajectory.gm_of(origin)
	var el := Trajectory.elements(state["r"], state["v"], mu_o)
	var origin_dir := 1 if float(el["h"]) > 0.0 else -1
	var last_error := "No course to %s was found from here." % str(GameState.bodies[target_id]["name"])
	for tof: float in candidates:
		TransferSolver._log("from the space of %s: flight time %.1f days" % [origin, tof])
		var arc := _aimed_arc("sun", r1, target_id, t0, tof, rp_t, side)
		if arc.is_empty():
			continue
		var t_arr := t0 + tof
		var burn_state := {}
		var dv_start: Array = []
		if not warm.is_empty():
			burn_state = warm["burn_state"]
			dv_start = warm["dv"]
		else:
			var vinf_wanted: Array = Trajectory._sub(arc[0], vb)
			if origin == "moon":
				vinf_wanted = _moon_vinf(Trajectory._sub(arc[0], Trajectory.vel_xy("sun", "earth", t0)), t0)   # (0.3.20)
			var escape := {}
			if not vinf_wanted.is_empty():
				escape = TransferSolver.escape_burn(origin, state, vinf_wanted)
			if escape.is_empty():
				last_error = "No way out of the space of %s towards %s was found from here." % [str(GameState.bodies[origin]["name"]), str(GameState.bodies[target_id]["name"])]
				continue
			var rv := Trajectory.propagate(state["r"], state["v"], mu_o, (float(escape["t"]) - t0) * TransferSolver.DAY_S)
			burn_state = {"frame": origin, "t": float(escape["t"]), "r": rv[0], "v": rv[1]}
			dv_start = escape["dv"]
		var end_jd := t_arr + (MOON_END_MARGIN_DAYS if target_id == "moon" else TransferSolver.FLIGHT_MARGIN_SIB_DAYS)
		var sib := TransferSolver._solve_sibling(burn_state, dv_start, arc[2], "sun", target_id, rp_t, t_arr, end_jd, side)
		if sib.has("error"):
			last_error = str(sib["error"])
			continue
		var solved: Dictionary = sib["solved"]
		if solved.is_empty():
			TransferSolver._log("this flight time did not work out, trying the next one")
			continue
		if _wrong_sense(solved["info"], target_id, sgn):
			continue
		var ctx := {"origin": origin, "target": target_id, "frame": "sun", "up": false, "sibling": true, "orbit": orbit, "rp_t": rp_t, "ra_t": ra_t,
				"sgn": sgn, "origin_dir": origin_dir, "mu_t": Trajectory.gm_of(target_id)}
		var assembled := TransferSolver._assemble(ctx, burn_state, solved, sib["correction"])
		if not assembled.has("error"):
			if TransferSolver.aero_aim_rp <= 0.0:
				TransferSolver._warm = {"key": warm_key, "tof_days": tof, "burn_state": burn_state, "dv": solved["dv"]}
			return assembled
		last_error = str(assembled["error"])
	if not warm.is_empty():
		TransferSolver._log("the warm start did not work out, planning again from scratch")
		TransferSolver._warm = {}
		return _plan_from_space_of(state, target_id, orbit, rp_t, ra_t, sgn, side)
	return {"error": last_error}


# ---------------------------------------------------------------- the Moon (0.3.20)
## The velocity at infinity relative to the Moon that a ship leaving the Moon needs to leave the space of Earth with the velocity at
## infinity vinf_e (relative to Earth, at the time t): at the place of the Moon the ship needs the velocity of the hyperbola of Earth with
## that asymptote (the one closest to the Moon's own velocity), and the difference to the Moon's velocity is what it must have leaving the
## Moon. Returns [] when there is none. (The study of Luna to Mars, 5 December: the escape from a 100 km orbit costs about 1.8 km/s.)
static func _moon_vinf(vinf_e: Array, t: float) -> Array:
	var mu := Trajectory.gm_of("earth")
	var rm: Array = Trajectory.rel_xy("earth", "moon", t)
	var vm: Array = Trajectory.vel_xy("earth", "moon", t)
	var sp := sqrt(Trajectory._dot(vinf_e, vinf_e) + 2.0 * mu / Trajectory._len(rm))
	var wanted := TransferSolver._unit(vinf_e)
	var n := 360
	var phis: Array = []
	var errors: Array = []
	for i in n + 1:
		var phi := -PI + TAU * float(i) / float(n)
		phis.append(phi)
		errors.append(TransferSolver._escape_error(rm, sp, phi, mu, wanted))
	var best: Array = []
	var best_len := INF
	for i in n:
		var a := float(errors[i])
		var b := float(errors[i + 1])
		if is_nan(a) or is_nan(b) or not (a * b < 0.0 and absf(a) < 1.0 and absf(b) < 1.0):
			continue
		var lo := float(phis[i])
		var hi := float(phis[i + 1])
		var f_lo := a
		for _k in 45:
			var mid := 0.5 * (lo + hi)
			var fm := TransferSolver._escape_error(rm, sp, mid, mu, wanted)
			if is_nan(fm):
				break
			if fm * f_lo > 0.0:
				lo = mid
				f_lo = fm
			else:
				hi = mid
		var phi_b := 0.5 * (lo + hi)
		var vn: Array = [sp * cos(phi_b), sp * sin(phi_b)]
		if Trajectory._dot(rm, vn) < 0.0 and TransferSolver._periapsis_radius(rm, vn, mu) < Trajectory.radius_of("earth") * 1.02:
			continue   # the hyperbola would pass inside Earth
		var rel: Array = Trajectory._sub(vn, vm)
		var length := Trajectory._len(rel)
		if length < best_len:
			best_len = length
			best = rel
	return best


## Earth to the Moon (the ship is in the space of Earth, on an ellipse or a hyperbola): Lambert in the space of Earth to the Moon, the aim
## point shifted for the periapsis, Newton on the full flight (the Python study: a few m/s for the course, then the capture).
static func _plan_down(state: Dictionary, target_id: String, orbit: Dictionary, rp_t: float, ra_t: float, sgn: float, side: float) -> Dictionary:
	var t0 := float(state["t"])
	var r1: Array = state["r"]
	var v1: Array = state["v"]
	var frame := str(state["frame"])
	var candidates := _tof_candidates(frame, r1, v1, frame, 0.0, 0.0, [0.0, 0.0], target_id, t0, MOON_TOF_MIN_DAYS, MOON_TOF_MAX_DAYS, rp_t)
	var origin_dir := 1 if TransferSolver._cross(r1, v1) > 0.0 else -1
	for tof: float in candidates:
		TransferSolver._log("to the Moon: flight time %.2f days" % tof)
		var arc := _aimed_arc(frame, r1, target_id, t0, tof, rp_t, side)
		if arc.is_empty():
			continue
		var t_arr := t0 + tof
		var end_jd := t_arr + MOON_END_MARGIN_DAYS
		var dv0: Array = Trajectory._sub(arc[0], v1)
		var solved := TransferSolver._newton(state, dv0, target_id, rp_t, end_jd)
		if solved.is_empty():
			var m0 := TransferSolver._measure(state, dv0, target_id, end_jd)
			if not m0.is_empty() and absf(float(m0["rp"]) - rp_t) <= TransferSolver.ACCEPT_FRACTION * rp_t:
				solved = {"dv": dv0, "info": m0}
		if solved.is_empty():
			continue
		var ctx := {"origin": frame, "target": target_id, "frame": frame, "up": false, "sibling": false, "orbit": orbit, "rp_t": rp_t, "ra_t": ra_t,
				"sgn": sgn, "origin_dir": origin_dir, "mu_t": Trajectory.gm_of(target_id)}
		var assembled := TransferSolver._assemble(ctx, state, solved, {})
		if not assembled.has("error"):
			return assembled
	return {"error": "No course to %s was found from here." % str(GameState.bodies[target_id]["name"])}


## The Moon to Earth (the ship is in the space of the Moon): out of the Moon's space towards the periapsis at Earth (Lambert in the space of
## Earth to a point at the periapsis radius, as in the transfer solver), then Newton on the full flight.
static func _plan_up(state: Dictionary, target_id: String, orbit: Dictionary, rp_t: float, ra_t: float, sgn: float) -> Dictionary:
	var origin := str(state["frame"])
	var t0 := float(state["t"])
	var mu_f := Trajectory.gm_of(target_id)
	var mu_o := Trajectory.gm_of(origin)
	var r1: Array = Trajectory.rel_xy(target_id, origin, t0)    # the centre of the Moon in the space of Earth (the offset of the ship is small)
	var v_moon: Array = Trajectory.vel_xy(target_id, origin, t0)
	var rn_o := Trajectory._len(state["r"])
	var speed_o := Trajectory._len(state["v"])
	var r2: Array = TransferSolver._scale(TransferSolver._rot90(TransferSolver._unit(r1)), rp_t * sgn)
	var grid: Array = []
	for i in TOF_SAMPLES + 1:
		var tof := 1.0 * pow(MOON_TOF_MAX_DAYS / 1.0, float(i) / float(TOF_SAMPLES))
		var sol := TransferSolver.lambert(mu_f, r1, r2, tof * TransferSolver.DAY_S)
		if sol.is_empty():
			continue
		var vi := Trajectory._len(Trajectory._sub(sol[0], v_moon))
		var dep := absf(sqrt(vi * vi + 2.0 * mu_o / rn_o) - speed_o)
		var cap := absf(Trajectory._len(sol[1]) - sqrt(mu_f / rp_t))
		grid.append([dep + cap, tof])
	grid.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var chosen: Array = []
	for entry: Array in grid:
		var tof2 := float(entry[1])
		var distinct := true
		for other: float in chosen:
			if absf(tof2 - other) / other < TOF_DISTINCT:
				distinct = false
				break
		if distinct:
			chosen.append(tof2)
		if chosen.size() >= TOF_TRIES:
			break
	var origin_dir := 1 if TransferSolver._cross(state["r"], state["v"]) > 0.0 else -1
	var last_error := "No course to %s was found from here." % str(GameState.bodies[target_id]["name"])
	for tof: float in chosen:
		TransferSolver._log("from the Moon to Earth: flight time %.2f days" % tof)
		var sol := TransferSolver.lambert(mu_f, r1, r2, tof * TransferSolver.DAY_S)
		if sol.is_empty():
			continue
		var escape := TransferSolver.escape_burn(origin, state, Trajectory._sub(sol[0], v_moon))
		if escape.is_empty():
			last_error = "No way out of the space of the Moon towards Earth was found from here."
			continue
		var rv := Trajectory.propagate(state["r"], state["v"], mu_o, (float(escape["t"]) - t0) * TransferSolver.DAY_S)
		var burn_state := {"frame": origin, "t": float(escape["t"]), "r": rv[0], "v": rv[1]}
		var t_arr := t0 + tof
		var end_jd := t_arr + TransferSolver.FLIGHT_MARGIN_UP_DAYS
		var solved := TransferSolver._newton(burn_state, escape["dv"], target_id, rp_t, end_jd)
		if solved.is_empty():
			continue
		var ctx := {"origin": origin, "target": target_id, "frame": target_id, "up": true, "sibling": false, "orbit": orbit, "rp_t": rp_t, "ra_t": ra_t,
				"sgn": sgn, "origin_dir": origin_dir, "mu_t": mu_f}
		var assembled := TransferSolver._assemble(ctx, burn_state, solved, {})
		if not assembled.has("error"):
			return assembled
		last_error = str(assembled["error"])
	return {"error": last_error}
