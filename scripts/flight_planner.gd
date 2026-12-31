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

## (0.3.88, Jon: the ship need not be in the space of the body; the sooner the burn is made the cheaper it is to change the periapsis, and a new
## target can be chosen after jettisoning something in the direction of a fly-by) A fly-by of any body the planner can send the ship to: the same
## transfer as to a circular orbit at the fly-by altitude (aimed at that periapsis, on either side of the body, the cheaper side is kept), without the
## capture: the plan ends at the periapsis and the ship flies on in free fall (GameState._finish_flyby_plan).
static func plan_flyby_inflight(target_id: String, start: float) -> Dictionary:
	var best := {}
	for direction: int in _flyby_directions():
		AeroBraking.request = {"mode": "off"}
		var made := _into_flyby(plan_inflight_with_aero(target_id, start, _flyby_orbit(direction, target_id)), target_id)
		best = _better_flyby(best, made)
	return best


## (0.3.88) The same from a parking orbit (the launch window is searched as for any transfer).
static func plan_flyby_from_parking(origin_id: String, segment: Dictionary, target_id: String, start: float) -> Dictionary:
	var best := {}
	for direction: int in _flyby_directions():
		AeroBraking.request = {"mode": "off"}
		var made := _into_flyby(plan_from_parking(origin_id, segment, target_id, start, _flyby_orbit(direction, target_id)), target_id)
		best = _better_flyby(best, made)
	return best


static func _flyby_orbit(direction: int, target_id: String) -> Dictionary:
	var alt := flyby_alt_for(target_id)
	return {"rp_alt_km": alt, "ra_alt_km": alt, "offset_deg": 0.0, "dir": direction}


## (0.3.90, Jon) The side the ship passes the body on is the switch of the orbit control (counter-clockwise: 1, clockwise: -1), no longer the cheaper one.
## 0: both are tried and the cheaper kept (not used by OrbitView any more).
static func _flyby_directions() -> Array:
	if flyby_direction == 1 or flyby_direction == -1:
		return [flyby_direction]
	return [1, -1]


## (0.3.90) The altitude of the fly-by at that body: the wanted one, but not below the centre of the body.
static func flyby_alt_for(target_id: String) -> float:
	return maxf(flyby_altitude_km, OrbitSolver.flyby_floor_alt_km(target_id))


## (0.3.88) Of two fly-by plans (or errors) the better: a plan beats an error, and of two plans the one with the smaller departure burn wins.
static func _better_flyby(a: Dictionary, b: Dictionary) -> Dictionary:
	if a.is_empty() or (a.has("error") and not b.has("error")):
		return b
	if b.has("error") or b.is_empty():
		return a
	return b if float(b["dv_departure"]) < float(a["dv_departure"]) else a


## (0.3.88) A transfer plan to a circular orbit at the fly-by altitude becomes a fly-by plan: no capture burn, no capture legs, no aerobraking; the plan
## ends at the arrival (the periapsis). Errors and plans of the old planners (which cannot do it) are answered with a text.
static func _into_flyby(result: Dictionary, target_id: String) -> Dictionary:
	if result.has("error"):
		return result
	if result.has("fallback") or not bool(result.get("new_solver", false)):
		return {"error": "A fly-by of %s cannot be planned from here yet." % str(GameState.bodies[target_id]["name"])}
	var shown: Dictionary = GameState.target_orbits.get(target_id, default_target_orbit(target_id))
	result["flyby_plan"] = true
	result["flyby_transfer"] = true
	result["flyby_alt_km"] = flyby_alt_for(target_id)
	result["warning"] = OrbitSolver.flyby_warning(target_id, flyby_alt_for(target_id))   # (0.3.90) shown, but the ship can be launched
	result["dv_arrival"] = 0.0
	result["dv_capture"] = 0.0
	result["dv_circularize"] = 0.0
	result["capture_legs"] = []
	result["t_end"] = float(result["t_arr"])
	result["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	result["aero_skip"] = true
	result["via_moon_orbit"] = shown   # (the orbit control keeps showing the player's orbit)
	result.erase("follow_up")
	result["burn_note"] = "Fly-by of %s: departure burn %.0f m/s in %s; the ship passes about %.0f %s above the surface on %s (flight %s). There is no capture burn; from there the ship flies on in free fall." % [
			str(result["target_name"]), float(result["dv_departure"]) * 1000.0, OrbitSolver._span_text(float(result["t_dep"]) - GameState.time_jd),
			UnitFormat.length(flyby_alt_for(target_id)), UnitFormat.length_unit(), GameState.date_text(float(result["t_arr"])),
			OrbitSolver._span_text(float(result["t_arr"]) - float(result["t_dep"]))]
	return result


## (0.3.50) True while the planner makes a rescue burn (the ship's orbit dips into the atmosphere): set by OrbitView before a calculation,
## used by plan_parked_here.
static var rescue_mode := false

## (0.3.88) True while the planner makes a fly-by plan (only the periapsis altitude of the pass is set, flyby_altitude_km): set by OrbitView.
static var flyby_mode := false
static var flyby_altitude_km := 1000.0
static var flyby_direction := 1   # (0.3.90) the side of the pass (the direction switch of the orbit control): 1 counter-clockwise, -1 clockwise

const FRAMES := ["earth", "mars", "ceres", "sun", "moon"]   # the spaces the ship can start from
const TARGETS := ["earth", "mars", "ceres", "moon"]         # the bodies it can be sent to
const PLANETS := ["earth", "mars", "ceres"]   # (0.3.31) Ceres is planned like a planet: its sphere of influence is large enough (about 77000 km)
const MOON_TOF_MIN_DAYS := 0.5                # (0.3.20) flights between Earth and the Moon
const MOON_TOF_MAX_DAYS := 8.0
const MOON_END_MARGIN_DAYS := 4.0
const SUN_TOF_MIN_DAYS := 5.0                 # flight times tried from the Sun's space (a geometric grid)
const SUN_TOF_MAX_DAYS := 700.0
const SIB_TOF_MIN_DAYS := 60.0                # ... and from the space of a planet
const SIB_TOF_MAX_DAYS := 700.0
const PARKED_WINDOW_DAYS := 800.0             # (0.3.29) a ship in a parking orbit: the departure is searched over this many days (a bit more than a synodic period)
const PARKED_DEP_SAMPLES := 40
const PARKED_TOF_SAMPLES := 18                # ... with this geometric grid of flight times
const PARKED_TOF_MIN_DAYS := 80.0
const PARKED_TOF_MAX_DAYS := 600.0
const AERO_RETRIES := 4                       # (0.3.65) options left out of the grid because their aerobraking does not work out, at most this many times
const PARKED_TRIES := 3                       # the next best (different) departures are tried when one does not work out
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
	if rendezvous_ok(target_id):
		return handles(str(GameState.bodies[target_id]["parent"]), jd)   # (0.3.33) Phobos and Deimos: the course to the planet, then the rendezvous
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
		return "moon_out" if (PLANETS.has(target_id) and target_id != "earth") else ""   # (0.3.31) Mars and Ceres
	return ""


## The new course: burn at t_burn (not earlier than that: the burn of an orbit change is the cheapest within the next two days) from the
## state of the ship, to the target orbit (as in CourseChange.make_plan). Returns a plan, {"error": text} or {"fallback": true}.
static func plan(target_id: String, t_burn: float, target_orbit: Dictionary, parked := false) -> Dictionary:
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
	var orbit := default_target_orbit(target_id)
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
	var aim_rp := TransferSolver.aero_aim_rp if TransferSolver.aero_aim_rp > 0.0 else rp_t   # (0.3.98: also for "here", the capture at the body the ship is at)
	TransferSolver.aero_orbit_rp = rp_t
	if kind == "here" and (flyby_mode or rescue_mode):
		TransferSolver.aero_aim_rp = -1.0   # (a fly-by and a rescue burn have no aerobraking of their own)
	TransferSolver._log("in-flight plan to %s from the state in the space of %s at t=%.4f: r %.1f km, v %.5f km/s; target orbit rp %.1f km, ra %.1f km" % [
			target_id, frame, t_burn, Trajectory._len(state["r"]), Trajectory._len(state["v"]), rp_t, ra_t])
	if flyby_mode and kind == "here":
		# (0.3.88) Fly-by planning: one burn that gives the course the wanted periapsis altitude.
		var shown_flyby: Dictionary = GameState.target_orbits.get(target_id, default_target_orbit(target_id))
		var flyby := OrbitSolver.flyby_plan_from_state(state, flyby_altitude_km, shown_flyby)
		if not flyby.has("error"):
			flyby["midflight"] = true
			flyby["aero_skip"] = true
		return flyby
	if rescue_mode and kind == "here":
		# (0.3.51) A ship in flight on an orbit that dips into the atmosphere (the capture orbit before the first apoapsis, for example): the rescue burn.
		var shown_orbit: Dictionary = GameState.target_orbits.get(target_id, default_target_orbit(target_id))
		var rescue := OrbitSolver.rescue_plan_from_state(state, shown_orbit)
		if not rescue.has("error"):
			rescue["midflight"] = true
			rescue["aero_skip"] = true
		return rescue
	_use_grid = not parked
	var result := _dispatch_course(kind, state, target_id, orbit, aim_rp, rp_t, ra_t, sgn, side)
	# (0.3.45) The capture at the periapsis leaves a large turn of the axis (the case of a clockwise orbit round a planet the ship comes to from
	# the other side): the course aimed at the apoapsis of the target orbit is planned too, and the cheaper of the two is kept.
	if kind != "here" and TransferSolver.aero_aim_rp <= 0.0 and _worth_apoapsis_capture(result):
		TransferSolver.capture_at_apoapsis = true
		var alternative := _dispatch_course(kind, state, target_id, orbit, ra_t, rp_t, ra_t, sgn, side)
		TransferSolver.capture_at_apoapsis = false
		if alternative.has("error") or alternative.has("fallback") or not bool(alternative.get("new_solver", false)):
			print("[FlightPlanner] the capture at the apoapsis could not be planned: ", str(alternative.get("error", "no plan")))
		else:
			if _alternative_wins(result, alternative):
				result = alternative
	_use_grid = false
	if result.has("error") or result.has("fallback"):
		return result
	if parked:
		return result   # (0.3.29) a plan from a parking orbit: the burn note and the legs are those of the transfer, not of a course change
	result["midflight"] = true
	if not result.has("burn_note") or not bool(result.get("orbit_change", false)):
		result["burn_note"] = "Course change: burn in %s, arrival (periapsis at %s) %s, flight %s." % [
				OrbitSolver._span_text(float(result["t_dep"]) - GameState.time_jd), str(target["name"]),
				GameState.date_text(float(result["t_arr"])), OrbitSolver._span_text(float(result["t_arr"]) - float(result["t_dep"]))]
	return result


## (0.3.68) The in-flight plan with aerobraking: as the parked planner does, an option of the grid whose aerobraking plan does not work out
## (the heat, or the plan without it is cheaper) is left out of the grid and the plan is made again (at most AERO_RETRIES times).
static func plan_inflight_with_aero(target_id: String, t_burn: float, target_orbit: Dictionary) -> Dictionary:
	TransferSolver._extra_excluded = []
	var made := {}
	for _try in AERO_RETRIES + 1:
		TransferSolver.aero_assumed = false
		TransferSolver.last_grid_pair = {}
		made = AeroBraking.plan_with_aero(target_id, func(_aim_rp: float, _reference_dv: float) -> Dictionary:
			return plan(target_id, t_burn, target_orbit))
		if made.has("error") or made.has("fallback") or not TransferSolver.aero_assumed or TransferSolver.last_grid_pair.is_empty():
			break
		if AeroBraking.plan_works(made.get("aero", {})):
			break
		TransferSolver._log("aerobraking does not work out for the option %.4f / %.2f days: leaving it out of the grid and planning again" % [
				float(TransferSolver.last_grid_pair["t_dep"]), float(TransferSolver.last_grid_pair["tof_days"])])
		TransferSolver._extra_excluded.append(TransferSolver.last_grid_pair.duplicate())
	TransferSolver._extra_excluded = []
	TransferSolver.aero_assumed = false
	return made


## (0.3.68) True while FlightPlanner.plan may plan a ship on a closed orbit with the grid of options of the parked planner.
static var _use_grid := false
const GRID_MIN_WINDOW_DAYS := 0.05   # a ship that enters the atmosphere sooner than this (72 minutes) keeps the plan of a single burn

## (0.3.68) The options of a ship in flight on a closed orbit round a body (an aborted mission, the capture orbit): the same grid of
## departures and flight times as from a parking orbit (TransferSolver.plan with a segment made from the state of the ship at the burn),
## so the slider between time and fuel works in flight too. Departures are limited to the time before the orbit first enters the atmosphere
## of the body (a ship that is about to enter it needs the rescue burn, which stays a separate switch) and to the end of the leg the ship is on.
## Returns {} where the grid does not apply (open course, no solver for the pair, the ship is about to enter the atmosphere): the plan of a
## single burn is then made as before.
static func _plan_inflight_grid(state: Dictionary, target_id: String, orbit: Dictionary, aim_rp: float, rp_t: float, ra_t: float) -> Dictionary:
	var frame := str(state["frame"])
	if frame == "sun" or not GameState.bodies.has(frame) or not TransferSolver.supported(frame, target_id) or rendezvous_ok(target_id):
		return {}
	var segment := Trajectory.segment_from_state(state)
	if Kepler.is_hyperbolic(segment):
		return {}
	var t0 := float(state["t"])
	var period_days := float(Trajectory.elements(state["r"], state["v"], Trajectory.gm_of(frame))["period"]) / Trajectory.DAY_S
	if is_inf(period_days) or period_days <= 0.0:
		return {}
	var limit := _atmosphere_entry_jd(state, segment, period_days)
	var index := GameState.leg_index_at(t0)
	if index + 1 < GameState.legs.size():
		limit = minf(limit, float(GameState.legs[index + 1]["t_start"]) - 1.0e-4)
	if limit - t0 < GRID_MIN_WINDOW_DAYS:
		TransferSolver._log("in-flight options: the ship leaves its orbit's leg or enters the atmosphere in %.3f days: the plan of a single burn" % (limit - t0))
		return {}
	TransferSolver.dep_limit_jd = limit
	TransferSolver.aero_orbit_rp = rp_t
	var made := TransferSolver.plan(frame, segment, target_id, t0, orbit, aim_rp, ra_t)
	TransferSolver.dep_limit_jd = INF
	if made.has("error"):
		return {}   # the single burn plan gets its turn
	return made


## (0.3.68) The first time after the state at which a ship on its closed orbit is inside the atmosphere of its body (INF: never within one
## period, or the body has no atmosphere; the time of the state when it is in it already).
static func _atmosphere_entry_jd(state: Dictionary, segment: Dictionary, period_days: float) -> float:
	var body: Dictionary = GameState.bodies[str(state["frame"])]
	if not (body.get("atmosphere") is Dictionary):
		return INF
	var r_atm := float(body["radius_km"]) + AeroBraking.interface_altitude_km(body["atmosphere"])
	var t0 := float(state["t"])
	if Trajectory._len(state["r"]) <= r_atm:
		return t0
	var previous := t0
	var steps := 720
	for i in range(1, steps + 1):
		var t := t0 + period_days * float(i) / float(steps)
		if Trajectory._len(Kepler.position_xy(segment, t)) <= r_atm:
			var lo := previous
			var hi := t
			for _k in 30:
				var mid := 0.5 * (lo + hi)
				if Trajectory._len(Kepler.position_xy(segment, mid)) <= r_atm:
					hi = mid
				else:
					lo = mid
			return lo   # the last moment outside the atmosphere
		previous = t
	return INF


## (0.3.45) The plan of the case kind (see case_for) with the arrival aimed at the radius aim_rp (rp_t, the periapsis of the target orbit, or
## the radius of the aerobraking passes, or with TransferSolver.capture_at_apoapsis its apoapsis).
static func _dispatch_course(kind: String, state: Dictionary, target_id: String, orbit: Dictionary, aim_rp: float, rp_t: float, ra_t: float, sgn: float, side: float) -> Dictionary:
	var result := {}
	if _use_grid and (kind == "down" or kind == "up" or kind == "sibling" or kind == "moon_out"):
		var gridded := _plan_inflight_grid(state, target_id, orbit, aim_rp, rp_t, ra_t)
		if not gridded.is_empty():
			return gridded
	match kind:
		"here":
			result = _plan_here(state, target_id, orbit, aim_rp, rp_t, ra_t, sgn)
			# (0.3.98) Only the capture on the way in (the periapsis aimed at the atmosphere, then the passes) takes aerobraking; an orbit change from the state keeps none.
			result["aero_skip"] = not bool(result.get("new_solver", false))
		"sun":
			result = _plan_in_sun(state, target_id, orbit, aim_rp, ra_t, sgn, side)
		"down":
			result = _plan_down(state, target_id, orbit, aim_rp, ra_t, sgn, side)
		"up":
			result = _plan_up(state, target_id, orbit, aim_rp, ra_t, sgn)
		_:
			result = _plan_from_space_of(state, target_id, orbit, aim_rp, ra_t, sgn, side)   # sibling and moon_out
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
	var orbit := default_target_orbit(target_id)
	orbit.merge(GameState.target_orbits.get(target_id, {}), true)
	var rp_t := float(target["radius_km"]) + float(orbit["rp_alt_km"])
	var t0 := float(state["t"])
	var candidates := _tof_candidates("sun", state["r"], state["v"], "sun", 0.0, 0.0, [0.0, 0.0], target_id, t0, SUN_TOF_MIN_DAYS, tof_max_days("sun", target_id, SUN_TOF_MAX_DAYS), rp_t)
	for tof: float in candidates:
		var arc := _aimed_arc("sun", state["r"], target_id, t0, tof, rp_t, 1.0)
		if not arc.is_empty():
			return Trajectory._len(Trajectory._sub(arc[0], state["v"]))
	return -1.0


# ---------------------------------------------------------------- the entry points of the game (0.3.35: the old planners are gone)
## The default target orbit of a body: circular, at the body's default altitude (as altitudes above the surface).
static func default_target_orbit(target_id: String) -> Dictionary:
	var altitude := float(GameState.bodies[target_id]["default_orbit_altitude_km"])
	return {"rp_alt_km": altitude, "ra_alt_km": altitude + OrbitControl.EPS, "offset_deg": 0.0,
			"dir": GameState.natural_orbit_dir(target_id)}


## The destinations offered at a body: the bodies in its own sphere of influence (its moons, and
## if it is a moon, its planet and the planet's other moons), plus the other planets and dwarf
## planets that orbit the Sun.
static func destinations(origin_id: String) -> Array:
	var bodies := GameState.bodies
	var children := GameState.children
	var result: Array = [origin_id]   # a new orbit around the body the ship is at
	for id in children[origin_id]:
		result.append(id)
	var origin_parent: Variant = bodies[origin_id]["parent"]
	if origin_parent != null and origin_parent != "sun":
		result.append(origin_parent)
		for id in children[origin_parent]:
			if id != origin_id:
				result.append(id)
	for id in children["sun"]:
		if id != origin_id and not result.has(id):
			result.append(id)
	result.append_array(GameState.ship_target_ids(origin_id))   # (0.4.7) the other ships in a circular orbit round this body
	# The moons of the other planets (on the way to them the ship aerobrakes at the planet, see _plan_via_planet).
	for planet in children["sun"]:
		if str(planet) == origin_id or str(planet) == str(origin_parent):
			continue
		for id in children[planet]:
			if id != origin_id and not result.has(id):
				result.append(id)
	return result


## The bodies a ship in flight can be sent to: those that orbit the body it is flying around, a new orbit round that body, and every body the
## in-flight planner can plan a course to from the space the ship is in (a ship that has just left Earth can be sent to Mars), with Phobos
## and Deimos wherever Mars can be reached.
static func inflight_destinations() -> Array:
	var leg: Dictionary = GameState.legs[GameState.leg_index_at(GameState.time_jd)]
	if not str(leg["kind"]) in ["transfer", "aero"]:
		return []
	var frame := str(leg["parent"])
	var result: Array = (GameState.children[frame] as Array).duplicate()
	if frame != "sun":
		result.append(frame)   # a new orbit around the body the ship is flying to
	var ship_frame := str(Trajectory.ship_state(GameState.time_jd)["frame"])
	for id in TARGETS:
		if not result.has(id) and case_for(ship_frame, id) != "":
			result.append(id)
	for moon_id in RENDEZVOUS_MOONS:
		if not result.has(moon_id) and case_for(ship_frame, "mars") != "":
			result.append(moon_id)
	return result


## The plan of a ship in a parking orbit (the segment round origin_id), not before t_start, to target_id with the target orbit (the stored one
## of the target; the default where nothing is set). {"error": text} where the pair is not planned. (0.3.35: replaces MissionPlanner.make_plan.)
static func plan_from_parking(origin_id: String, segment: Dictionary, target_id: String, t_start: float, target_orbit: Dictionary) -> Dictionary:
	var made := _plan_from_parking_inner(origin_id, segment, target_id, t_start, target_orbit)
	TransferSolver._extra_excluded = []   # (0.3.65) belongs to this calculation only
	# (0.3.64) The pairs that TransferSolver has taken over (Ceres and the other planet pairs, never tested in Godot before): where it finds no
	# route the old parked planner still gets its turn (no time versus fuel choice then), until the new solver has proved itself there.
	if made.has("error") and _newly_solved_pair(origin_id, target_id) and parked_ok_old(origin_id, target_id):
		TransferSolver._log("TransferSolver found no route (%s); trying the old parked planner" % str(made["error"]))
		var old := AeroBraking.plan_with_aero(target_id, func(_aim_rp: float, _reference_dv: float) -> Dictionary:
			return plan_parked(target_id, t_start, target_orbit))
		if not old.has("fallback") and not old.has("error"):
			return old
	return made


## (0.3.64) A pair that TransferSolver.supported() took over from the old parked planner in 0.3.64 (everything but Earth and Mars, and Earth and the Moon).
static func _newly_solved_pair(origin_id: String, target_id: String) -> bool:
	if not TransferSolver.supported(origin_id, target_id):
		return false
	var pair := [origin_id, target_id]
	return not ((pair.has("moon") and pair.has("earth")) or (pair.has("earth") and pair.has("mars")))


## (0.3.64) What parked_ok() said before TransferSolver took the planet pairs over: the case is a "sibling" or "moon_out".
static func parked_ok_old(origin_id: String, target_id: String) -> bool:
	var kind := case_for(origin_id, target_id)
	return kind == "sibling" or kind == "moon_out"


static func _plan_from_parking_inner(origin_id: String, segment: Dictionary, target_id: String, t_start: float, target_orbit: Dictionary) -> Dictionary:
	if parked_here_ok(origin_id, target_id):
		return plan_parked_here(target_id, segment, t_start, target_orbit)   # an orbit change at the body the ship is parked at
	if rendezvous_ok(target_id):
		var route := plan_rendezvous_route(origin_id, segment, target_id, t_start, target_orbit)
		return {"error": "No route to %s from here is planned yet." % str(GameState.bodies[target_id]["name"])} if route.has("fallback") else route
	if TransferSolver.supported(origin_id, target_id):
		var target: Dictionary = GameState.bodies[target_id]
		var orbit := default_target_orbit(target_id)
		orbit.merge(target_orbit, true)
		orbit["dir"] = -1 if int(orbit.get("dir", 1)) < 0 else 1
		var pair := OrbitControl.normalise(float(orbit["rp_alt_km"]), float(orbit["ra_alt_km"]), "rp")
		orbit["rp_alt_km"] = pair.x
		orbit["ra_alt_km"] = pair.y
		var rp_t := float(target["radius_km"]) + pair.x
		var ra_t := float(target["radius_km"]) + pair.y
		# (0.3.21) With aerobraking the arrival is aimed at the periapsis of the passes (AeroBraking.plan_with_aero asks for it).
		# (0.3.65) The grid prices the options with the capture after aerobraking where the shield can take the arrival (TransferSolver). An
		# option whose aerobraking plan then does not work out (the heat, or the plan without it is cheaper) is left out of the grid and the
		# plan is made again (at most AERO_RETRIES times).
		TransferSolver._extra_excluded = []
		var primary := {}
		for _try in AERO_RETRIES + 1:
			primary = AeroBraking.plan_with_aero(target_id, func(aim_rp: float, _reference_dv: float) -> Dictionary:
				TransferSolver.aero_orbit_rp = rp_t
				TransferSolver.capture_at_apoapsis = false
				return TransferSolver.plan(origin_id, segment, target_id, t_start, orbit, aim_rp if aim_rp > 0.0 else rp_t, ra_t))
			if primary.has("error") or primary.has("fallback") or not TransferSolver.aero_assumed or TransferSolver.last_grid_pair.is_empty():
				break
			if AeroBraking.plan_works(primary.get("aero", {})):
				break
			TransferSolver._log("aerobraking does not work out for the option %.4f / %.2f days: leaving it out of the grid and planning again" % [
					float(TransferSolver.last_grid_pair["t_dep"]), float(TransferSolver.last_grid_pair["tof_days"])])
			TransferSolver._extra_excluded.append(TransferSolver.last_grid_pair.duplicate())
		# (0.3.45) A capture at the periapsis that leaves a large turn of the axis (a clockwise orbit that the ship approaches the other way
		# round, an axis on the far side): the plan aimed at the apoapsis of the target orbit is tried too, and the cheaper of the two is kept.
		if not _worth_apoapsis_capture(primary):
			return primary
		var alternative := AeroBraking.plan_with_aero(target_id, func(aim_rp: float, _reference_dv: float) -> Dictionary:
			TransferSolver.aero_orbit_rp = rp_t
			TransferSolver.capture_at_apoapsis = aim_rp <= 0.0
			var made := TransferSolver.plan(origin_id, segment, target_id, t_start, orbit, aim_rp if aim_rp > 0.0 else ra_t, ra_t)
			TransferSolver.capture_at_apoapsis = false
			return made)
		TransferSolver.capture_at_apoapsis = false
		if alternative.has("error") or alternative.has("fallback") or not bool(alternative.get("new_solver", false)):
			return primary
		return alternative if _alternative_wins(primary, alternative) else primary
	if parked_ok(origin_id, target_id):
		var fresh := AeroBraking.plan_with_aero(target_id, func(_aim_rp: float, _reference_dv: float) -> Dictionary:
			return plan_parked(target_id, t_start, target_orbit))
		if not fresh.has("fallback"):
			return fresh
	return {"error": "No route from %s to %s is planned yet." % [str(GameState.bodies[origin_id]["name"]), str(GameState.bodies[target_id]["name"])]}


## (0.3.47) True where the plan aimed at the apoapsis (alternative) is the better one. Two plans are a tie when their total delta v
## (departure plus arrival) differs by less than the smaller of TIE_DV (km/s) and TIE_FRACTION of the dearer plan. In a tie the plan with the
## smaller turn of the axis (the burn that rotates the ellipse, AeroBraking.axis_turn_dv) wins (Jon: that is the more natural plan); if the turns
## are equal too, the plan that arrives earlier wins. Outside a tie the cheaper plan wins. Prints both totals and what decided.
const TIE_DV := 0.1
const TIE_FRACTION := 0.02
static func _alternative_wins(primary: Dictionary, alternative: Dictionary) -> bool:
	var total_primary := float(primary["dv_departure"]) + float(primary["dv_arrival"])
	var total_alternative := float(alternative["dv_departure"]) + float(alternative["dv_arrival"])
	var margin := minf(TIE_DV, TIE_FRACTION * maxf(total_primary, total_alternative))
	var wins := false
	var why := ""
	if absf(total_alternative - total_primary) >= margin:
		wins = total_alternative < total_primary
		why = "less delta v"
	else:
		var turn_primary := AeroBraking.axis_turn_dv(primary)
		var turn_alternative := AeroBraking.axis_turn_dv(alternative)
		if absf(turn_alternative - turn_primary) > 0.001:
			wins = turn_alternative < turn_primary
			why = "a tie in delta v (within %.0f m/s), the smaller turn of the axis (%.0f m/s against %.0f m/s)" % [margin * 1000.0, minf(turn_alternative, turn_primary) * 1000.0, maxf(turn_alternative, turn_primary) * 1000.0]
		else:
			wins = float(alternative.get("t_arr", 0.0)) < float(primary.get("t_arr", 0.0)) - 0.01
			why = "a tie in delta v and in the turn of the axis, the earlier arrival"
	print("[FlightPlanner] capture at the periapsis %.0f m/s, at the apoapsis %.0f m/s: %s (%s)" % [
			total_primary * 1000.0, total_alternative * 1000.0, "apoapsis" if wins else "periapsis", why])
	return wins


## (0.3.45) True where a plan of the new solver ends in a propulsive capture at the periapsis of a non-circular target orbit that still needs a
## turn of the axis costing more than 10 m/s: then the capture at the apoapsis (other side of the body) may be cheaper.
static func _worth_apoapsis_capture(plan: Dictionary) -> bool:
	if plan.has("error") or plan.has("fallback") or not bool(plan.get("new_solver", false)) or bool(plan.get("capture_at_apoapsis", false)):
		return false
	if plan.has("aero") and bool((plan["aero"] as Dictionary).get("enabled", false)):
		return false
	if OrbitControl.is_circular(float(plan["rp_t"]), float(plan["ra_t"])):
		return false
	return AeroBraking.axis_turn_dv(plan) > 0.01


## Stage 2 of a route to Phobos or Deimos (the phasing): made again whenever stage 1 changes (the aerobraking settings change the orbit it
## ends in and the time the ship is there). It is stored in plan["follow_up"] and launched by GameState at the end of stage 1; via_moon_dv is its
## cost, via_wait_days the time the ship waits, via_total_days the time from the departure to the end of stage 2.
static func update_follow_up(plan: Dictionary) -> void:
	if not plan.has("via_moon_id"):
		return
	plan.erase("follow_up")
	plan.erase("follow_up_error")
	if bool(plan.get("tradeoff_from_follow", false)):
		plan.erase("tradeoff")   # (0.3.101) the slider of an earlier phasing
		plan.erase("tradeoff_from_follow")
		if plan.has("tradeoff_stage1"):
			plan["tradeoff"] = plan["tradeoff_stage1"]   # (0.3.102) the record stage 1 had (one option) comes back
			plan.erase("tradeoff_stage1")
	var captures: Array = plan.get("capture_legs", [])
	if captures.is_empty() or str(plan.get("outcome", "ok")) != "ok" or str(captures[captures.size() - 1]["kind"]) != "orbit":
		return
	var parked: Dictionary = captures[captures.size() - 1]
	var t_free := float(parked["t_start"])
	var follow := plan_rendezvous(str(plan["target_id"]), str(plan["via_moon_id"]), parked["segment"], t_free)
	if follow.has("error"):
		plan["follow_up_error"] = str(follow["error"])
		return
	plan["follow_up"] = follow
	# (0.3.102) The slider of the phasing is used when stage 1 gives no choice of its own: no record, or one with fewer than two options (the orbit
	# change into the rendezvous orbit has a record of a single option, and 0.3.101 left the slider locked because of it).
	var stage1_options := ((plan.get("tradeoff", {}) as Dictionary).get("front", []) as Array).size()
	var follow_options := ((follow.get("tradeoff", {}) as Dictionary).get("front", []) as Array).size()
	if stage1_options < 2 and follow_options >= 2:
		if plan.has("tradeoff"):
			plan["tradeoff_stage1"] = plan["tradeoff"]
		plan["tradeoff"] = (follow["tradeoff"] as Dictionary).duplicate(true)
		plan["tradeoff_from_follow"] = true
	TransferSolver._log("rendezvous stage 2: stage 1 ends and the ship is free at +%.4f d, the phasing burn is at +%.4f d, the phasing ends at +%.4f d (from now); options: stage 1 %d, phasing %d; slider from the phasing: %s" % [
			t_free - GameState.time_jd, float(follow["t_dep"]) - GameState.time_jd, GameState._plan_finish_time(follow) - GameState.time_jd,
			stage1_options, follow_options, str(bool(plan.get("tradeoff_from_follow", false)))])
	plan["via_moon_dv"] = float(follow["dv_departure"]) + float(follow["dv_arrival"])
	plan["via_wait_days"] = float(follow["t_dep"]) - t_free
	plan["via_total_days"] = GameState._plan_finish_time(follow) - float(plan["t_dep"])


# ---------------------------------------------------------------- Phobos and Deimos: a rendezvous (0.3.32)
const RENDEZVOUS_MOONS := ["phobos", "deimos"]
const PHASE_MAX_REVS := 8             # the phasing orbit is flown at most this many times (the more, the smaller the burns)
const PHASE_PERI_MARGIN_KM := 100.0   # a lower phasing orbit keeps its periapsis this far above the top of the atmosphere
const PHASE_APO_MAX_FACTOR := 3.0     # a higher phasing orbit reaches at most this many times the radius of the rendezvous orbit
const SAME_ORBIT_KM := 3.0            # (0.4.10) a ship whose orbit differs from the target ship's by less than this (km, the rendezvous point is 1 km inside the target) phases in its own orbit; with a larger difference the direct transfer ends at the target
const PHASE_CIRCULAR_KM := 2.0        # (0.4.10) the ship that phases must be in a circular orbit, to within this difference of the apsides (km)
const PHASE_RESERVE_SHARE := 1.1      # the propellant kept back for stage 2 during aerobraking: the worst phasing cost + 10 %
const ELLIPSE_PASSAGES := 12          # (0.4.17) phasing round an elliptical target: the ship may wait for the 1st to the 13th passage of the target at the apsis
const ELLIPSE_RA_TOL_KM := 1.5        # (0.4.18) a passage of a decaying target is used when its apoapsis (less 1 km) is this close to the ship's
const DECAY_PASSAGES_TRIED := 6       # (0.4.18, 0.4.20: 4 before) the number of passages of a decaying target that the route tries
const DIRECT_WINDOWS := 6             # (0.4.21) the direct rendezvous with a decaying target looks at this many of its orbits (those before the rescue limit)
const DIRECT_MEETINGS := 20           # (0.4.21) meeting times tried in each orbit (denser early)
const DIRECT_BURNS := 40              # (0.4.21) burn times tried for each meeting (denser early)
const DOCK_NOW_KM := 10.0             # (0.4.21, B-089; 0.5.16: 10 km, Jon) ships this close (km) ...
const DOCK_NOW_MS := 50.0             # ... and with this relative speed (m/s) or less dock at once
const DIRECT_MIN_TOF_S := 60.0        # (0.4.20) the transfer takes at least this long
const DIRECT_BURN_ALT_KM := 5.0       # (0.4.20) the first burn is at least this far above the top of the atmosphere
const RESCUE_GAP_S := 60.0            # (0.4.20) the rendezvous with a decaying ship is at least this long before the last moment a rescue burn could still start
const ELLIPSE_MATCH_KM := 10.0        # (0.4.17) the ship's orbit has to match the elliptical target's orbit (apsides and axis) to this many km for the phasing


## Phobos and Deimos have no sphere of influence (7 and 8 km, smaller than the bodies), so there is no orbit round them to fly: the
## planner makes a RENDEZVOUS (the same idea as docking with a ship or a station later): the ship goes into a circular orbit round Mars
## at the moon's mean distance less the offset (the altitude of the target orbit of the moon, 20 km by default: the point between Mars
## and the moon, L1) and is phased so that it arrives at the moon's angle. Stage 1 is the transfer (or an orbit change at Mars) into that
## circular orbit, with aerobraking where it applies; stage 2 (plan["follow_up"], MissionPlanner.update_follow_up) is the phasing: a burn
## into a faster (lower) or slower (higher) orbit that is flown N times, and a burn back into the circular orbit at the same point at the
## time the moon is there. At a Lagrange point the station keeping is free (not implemented yet: the ship drifts away from the point).
static func rendezvous_ok(moon_id: String) -> bool:
	return RENDEZVOUS_MOONS.has(moon_id) or GameState.is_ship_target(moon_id)   # (0.4.7) another ship in a circular orbit is a target like the moons


static func _phase_min_periapsis(host: Dictionary) -> float:
	var atmosphere = host.get("atmosphere")
	var top := 50.0
	if atmosphere is Dictionary:
		top = AeroBraking.interface_altitude_km(atmosphere) + PHASE_PERI_MARGIN_KM
	return float(host["radius_km"]) + top


## The angle (radians, in the direction of travel `way`) that the moon moves between t_a and t_b (modulo a full turn).
static func _moon_forward(moon_id: String, t_a: float, t_b: float, way: int) -> float:
	return float(way) * (GameState.body_rel(moon_id, t_b).angle() - GameState.body_rel(moon_id, t_a).angle())


## The cheapest phasing: the ship in the circular orbit of radius r_s is the angle `delta` (radians, in the direction of travel) behind
## the moon's point... precisely: delta is the angle the moon has to move forward to reach the ship's point. For N = 1 to PHASE_MAX_REVS
## revolutions of the phasing orbit and the moon's j = N - 1 or N revolutions (plus delta), the period of the phasing orbit follows; the
## burn is the difference of the circular speed and the speed at the burn point (twice: out and back). With moon_id the period is refined
## with the real position of the moon (its orbit is slightly eccentric), without it the moon moves evenly (n_p, rad/day: the estimate of
## the reserve). Returns {"cost", "dv", "n", "t_days" (one revolution), "a", "other" (the other apsis)} or {}.
static func _phasing_options(gm: float, r_s: float, min_peri: float, delta: float, n_p: float, way: int, moon_id: String, t1: float) -> Dictionary:
	var best := {}
	var all_options: Array = []   # (0.3.101) every phasing orbit that can be flown, for the choice between time and fuel
	var v_c := sqrt(gm / r_s)
	for n in range(1, PHASE_MAX_REVS + 1):
		for j in [n - 1, n]:
			var phi := delta + TAU * float(j)
			var t_days := phi / (n_p * float(n))
			if moon_id != "" and t_days > 0.0:
				for _i in 4:
					var moved := _moon_forward(moon_id, t1, t1 + t_days * float(n), way)
					t_days -= wrapf(moved - phi, -PI, PI) / (n_p * float(n))
			if t_days <= 0.0:
				continue
			var a_ph := pow(gm * pow(t_days * Trajectory.DAY_S / TAU, 2.0), 1.0 / 3.0)
			var other := 2.0 * a_ph - r_s
			if a_ph < r_s:
				if other < min_peri:
					continue
			elif other > PHASE_APO_MAX_FACTOR * r_s:
				continue
			var dv := absf(v_c - sqrt(maxf(gm * (2.0 / r_s - 1.0 / a_ph), 0.0)))
			var candidate := {"cost": 2.0 * dv, "dv": dv, "n": n, "t_days": t_days, "a": a_ph, "other": other}
			all_options.append({"dv": 2.0 * dv, "days": t_days * float(n), "way": candidate})
			if best.is_empty() or 2.0 * dv < float(best["cost"]) - 1.0e-9:
				best = candidate
	# (0.3.101) With a moon (the real plan, not the estimate of the reserve) the slider chooses between the revolutions: fewer are faster, more are cheaper.
	if moon_id != "" and all_options.size() > 1:
		var chosen := PlanOptions.choose(all_options, 1.0e9)
		if not chosen.is_empty():
			TransferSolver._log("phasing: %d ways (burns and days): %s; chosen %d revolutions" % [all_options.size(), str(PlanOptions.last.get("front", [])), int((chosen["way"] as Dictionary)["n"])])
			return chosen["way"]
	if moon_id != "":
		PlanOptions.last = {}
	return best



## (0.4.17) A target ship in an elliptical orbit (its apsides differ by more than the circular limit): the rendezvous follows the shape of its
## orbit, not a circle at its radius.
static func is_elliptical_target(moon_id: String) -> bool:
	if not GameState.is_ship_target(moon_id):
		return false
	var segment: Dictionary = (GameState.bodies[moon_id]["orbit_segments"] as Array)[0]
	return 2.0 * float(segment["semi_major_axis_km"]) * float(segment["eccentricity"]) >= PHASE_CIRCULAR_KM



## (0.4.18) A target ship in an elliptical orbit that dips into the atmosphere (its periapsis is below the lowest periapsis of a phasing orbit): the
## atmosphere lowers its apoapsis at every periapsis pass. The ship cannot fly that orbit, so the rendezvous is at an apoapsis passage of the target
## (a safe orbit with the same apoapsis and axis, a burn at the apoapsis, and a last burn there that matches the speed of the target).
static func is_decaying_ellipse(moon_id: String) -> bool:
	if not is_elliptical_target(moon_id):
		return false
	var body: Dictionary = GameState.bodies[moon_id]
	var segment: Dictionary = (body["orbit_segments"] as Array)[0]
	var rp := float(segment["semi_major_axis_km"]) * (1.0 - float(segment["eccentricity"]))
	return rp < _phase_min_periapsis(GameState.bodies[str(body["parent"])])


## The phasing options for a ship in a safe ellipse that has the apoapsis of the decaying target ship at one of its passages (1 km less): the burn
## is at the ship's apoapsis, the new orbit has that point as its other apsis, is flown N times and ends there at the time of the passage; the last
## burn matches the speed of the target. Options: {"dv" (both burns), "days", "way": the details}.
static func _decaying_phasing_options(gm: float, ship_segment: Dictionary, passages: Array, min_peri: float, t1: float) -> Array:
	var options: Array = []
	var a_s := float(ship_segment["semi_major_axis_km"])
	var ra_s := a_s * (1.0 + float(ship_segment["eccentricity"]))
	var v_s := sqrt(maxf(gm * (2.0 / ra_s - 1.0 / a_s), 0.0))
	var t_burn := _anomaly_time(ship_segment, 180.0, t1)
	for passage: Dictionary in passages:
		var target_segment: Dictionary = passage["segment"]
		if absf(float(passage["ra"]) - GameState.SHIP_OFFSET_KM - ra_s) > ELLIPSE_RA_TOL_KM:
			continue
		var span := float(passage["t"]) - t_burn
		if span <= 0.0:
			continue
		var a_t := float(target_segment["semi_major_axis_km"])
		var v_t := sqrt(maxf(gm * (2.0 / float(passage["ra"]) - 1.0 / a_t), 0.0))
		for n in range(1, PHASE_MAX_REVS + 1):
			var p_ph := span / float(n)
			var a_ph := pow(gm * pow(p_ph * Trajectory.DAY_S / TAU, 2.0), 1.0 / 3.0)
			var other := 2.0 * a_ph - ra_s
			if minf(ra_s, other) < min_peri or maxf(ra_s, other) > PHASE_APO_MAX_FACTOR * ra_s:
				continue
			var v_ph := sqrt(maxf(gm * (2.0 / ra_s - 1.0 / a_ph), 0.0))
			var dv_1 := absf(v_ph - v_s)
			var dv_2 := absf(v_t - v_ph)
			options.append({"dv": dv_1 + dv_2, "days": span, "way": {"n": n, "t_burn": t_burn, "t_end": float(passage["t"]), "a": a_ph, "other": other,
					"dv_1": dv_1, "dv_2": dv_2, "passage": passage}})
	return options


## The propellant to keep back for the phasing round a decaying elliptical target ship (km/s): the worst case over the places of the ship on its orbit.
static func _decaying_reserve_kms(host: Dictionary, ship_segment: Dictionary, passages: Array) -> float:
	var gm := float(host["gm_km3_s2"])
	var worst := 0.0
	for k in 12:
		var shifted := ship_segment.duplicate(true)
		shifted["mean_anomaly_deg"] = float(shifted["mean_anomaly_deg"]) + 360.0 * (float(k) + 0.5) / 12.0
		var best := 1.0e9
		for option: Dictionary in _decaying_phasing_options(gm, shifted, passages, _phase_min_periapsis(host), GameState.time_jd):
			best = minf(best, float(option["dv"]))
		if best < 1.0e9:
			worst = maxf(worst, best)
	return PHASE_RESERVE_SHARE * worst


## Stage 2 for a decaying elliptical target ship (see is_decaying_ellipse): the ship is in the safe ellipse that stage 1 ended in. Returns a plan or {"error"}.
static func _plan_rendezvous_decaying(host_id: String, moon_id: String, segment: Dictionary, t_start: float) -> Dictionary:
	var host: Dictionary = GameState.bodies[host_id]
	var target: Dictionary = GameState.bodies[moon_id]
	var gm := float(host["gm_km3_s2"])
	var radius := float(host["radius_km"])
	var passages := _passages_before_rescue(moon_id, GameState.ship_target_passages(moon_id, t_start))
	if passages.is_empty():
		return {"error": "%s is lost in the atmosphere, or too close to it, before a rendezvous with it is possible (it has to happen at least %.0f s before the last moment a rescue burn could start)." % [
				str(target["name"]), RESCUE_GAP_S]}
	var way := Kepler.direction(segment)
	var first_segment: Dictionary = (passages[0] as Dictionary)["segment"]
	if way != Kepler.direction(first_segment):
		return {"error": "The rendezvous with %s needs the ship to orbit %s the way the ship does." % [str(target["name"]), str(host["name"])]}
	var a_s := float(segment["semi_major_axis_km"])
	var e_s := float(segment["eccentricity"])
	var rp_s := a_s * (1.0 - e_s)
	var ra_s := a_s * (1.0 + e_s)
	var axis := float(first_segment["argument_of_periapsis_deg"])
	var axis_gap_km := absf(wrapf(float(segment["argument_of_periapsis_deg"]) - axis, -180.0, 180.0)) * PI / 180.0 * ra_s
	var min_peri := _phase_min_periapsis(host)
	if axis_gap_km > ELLIPSE_MATCH_KM or rp_s < min_peri - 1.0:
		return {"error": "The rendezvous with %s needs the ship in an orbit above the atmosphere with the axis of the ship's orbit (it is %.1f km off the axis, periapsis %.0f km)." % [
				str(target["name"]), axis_gap_km, rp_s - radius]}
	var t1 := t_start + GameState.half_turn_days() + GameState.BURN_MARGIN_S / Trajectory.DAY_S
	var options := _decaying_phasing_options(gm, segment, passages, min_peri, t1)
	if options.is_empty():
		return {"error": "No phasing orbit to meet %s was found: the apoapsis of the ship (%.0f km) does not fit an apoapsis passage of the ship, or its orbit is lowered too fast." % [
				str(target["name"]), ra_s - radius]}
	var chosen := PlanOptions.choose(options, 1.0e9)
	if chosen.is_empty():
		return {"error": "No phasing orbit to meet %s was found." % str(target["name"])}
	var best: Dictionary = chosen["way"]
	var tradeoff: Dictionary = PlanOptions.last.duplicate(true)
	var passage: Dictionary = best["passage"]
	var target_segment: Dictionary = passage["segment"]
	var rp_p := float(passage["rp"])
	var ra_p := float(passage["ra"])
	var revs := int(best["n"])
	var t_burn := float(best["t_burn"])
	var t_end := float(best["t_end"])
	var a_ph := float(best["a"])
	var other := float(best["other"])
	var burn_is_periapsis := other > ra_s
	var rp_ph := ra_s if burn_is_periapsis else other
	var ra_ph := other if burn_is_periapsis else ra_s
	var axis_ph := axis + 180.0 if burn_is_periapsis else axis
	var middle := AeroBraking._ellipse(gm, rp_ph, ra_ph, t_burn, axis_ph, 0.0 if burn_is_periapsis else 180.0, way)
	var dv_1 := float(best["dv_1"])
	var dv_2 := float(best["dv_2"])
	var orbit := {"rp_alt_km": rp_p - radius, "ra_alt_km": ra_p - radius, "offset_deg": axis, "dir": way}
	var plan := {
		"origin_id": host_id,
		"target_id": host_id,
		"target_name": target["name"],
		"frame": host_id,
		"t_dep": t_burn,
		"t_arr": t_end,
		"flight_days": t_end - t_burn,
		"dv_departure": dv_1,
		"dv_arrival": dv_2,
		"transfer_segment": middle,
		"committed": false,
		"departure_done": false,
		"arrival_seen": false,
		"target_orbit": orbit,
		"rp_t": rp_p,
		"ra_t": ra_p,
		"offset_deg": axis,
		"dv_circularize": 0.0,
		"arrival_energy": -gm / (2.0 * a_ph),
		"capture_phase_deg": axis,
		"capture_anomaly": 180.0,   # (the ship meets the target at its apoapsis)
		"gm_target": gm,
		"dv_capture": dv_2,
		"orbit_change": true,
		"orbit_dir": way,
		"origin_dir": way,
		"rendezvous_id": moon_id,
		"burn_note": "Rendezvous with %s at its apoapsis: the first burn in %s (%.0f m/s) puts the ship into a %s orbit that it flies %d time%s, the second burn %s later (%.0f m/s) matches the speed of the ship, which is in an orbit that dips into the atmosphere." % [
				str(target["name"]), OrbitSolver._span_text(t_burn - GameState.time_jd), dv_1 * 1000.0, "lower and faster" if a_ph < a_s else "higher and slower",
				revs, "" if revs == 1 else "s", OrbitSolver._span_text(t_end - t_burn), dv_2 * 1000.0],
	}
	plan["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	if not tradeoff.is_empty():
		plan["tradeoff"] = tradeoff
	OrbitSolver.add_flight_legs(plan)
	AeroBraking._use_propulsive_capture(plan)
	(plan["capture_legs"] as Array)[0]["t_start"] = t_end
	return plan


## (0.4.18) The route to a decaying elliptical target ship: stage 1 goes to the safe ellipse with the apoapsis of one of its passages, stage 2 phases to
## that passage. The passage is tried from the first one that leaves time for stage 1 on; when stage 2 finds no phasing the next passage is tried.
static func _plan_rendezvous_decaying_route(origin_id: String, segment: Dictionary, moon_id: String, t_start: float, target_orbit: Dictionary) -> Dictionary:
	var passages := _passages_before_rescue(moon_id, GameState.ship_target_passages(moon_id, t_start))
	var target: Dictionary = GameState.bodies[moon_id]
	if passages.is_empty():
		return {"error": "%s is lost in the atmosphere, or too close to it, before a rendezvous with it is possible (it has to happen at least %.0f s before the last moment a rescue burn could start)." % [
				str(target["name"]), RESCUE_GAP_S]}
	var result := {"error": "No passage of %s is far enough ahead for a rendezvous." % str(target["name"])}
	var tried := 0
	# (0.4.20) a passage is used from the moment the ship has turned (half a turn and the burn margin), no longer from 1.2 periods ahead
	var earliest := t_start + GameState.half_turn_days() + GameState.BURN_MARGIN_S / Trajectory.DAY_S
	for passage: Dictionary in passages:
		if float(passage["t"]) < earliest:
			continue
		target["aim_passage_t"] = float(passage["t"])
		result = _plan_rendezvous_route(origin_id, segment, moon_id, t_start, target_orbit)
		tried += 1
		var follow_error: bool = result.has("follow_up_error")
		if not result.has("error") and not result.has("fallback") and not follow_error:
			break
		if tried >= DECAY_PASSAGES_TRIED:
			break
	target.erase("aim_passage_t")
	# (0.4.21, B-088) The direct rendezvous (a transfer to a place of the target's orbit, anywhere above the atmosphere, as fast as the propellant allows)
	# and the route with the safe orbit and the phasing (which meets the target at an apoapsis) are options of one time/propellant slider.
	if origin_id != str(target["parent"]):
		return result
	var two_ok := not (result.has("error") or result.has("fallback") or result.has("follow_up_error"))
	TransferSolver._log("route with the safe orbit and the phasing for %s: %s" % [moon_id, "ok" if two_ok else str(result.get("error", result.get("follow_up_error", "fallback")))])
	var direct := _direct_options(origin_id, moon_id, segment, t_start)
	var options: Array = direct.get("options", [])
	if options.is_empty():
		TransferSolver._log("direct rendezvous with %s not possible: %s" % [moon_id, str(direct.get("error", ""))])
		if not two_ok and result.has("error") and str(result["error"]).begins_with("No passage of"):
			return direct
		return result
	if two_ok:
		var dv_two := float(result["dv_departure"]) + float(result["dv_arrival"])
		var end_two := float(result["t_arr"])
		var follow: Variant = result.get("follow_up")
		if follow is Dictionary and not (follow as Dictionary).is_empty():
			dv_two += float((follow as Dictionary)["dv_departure"]) + float((follow as Dictionary)["dv_arrival"])
			end_two = maxf(end_two, float((follow as Dictionary)["t_arr"]))
		options.append({"dv": dv_two, "days": end_two - t_start, "way": {"two_stage": true}})
	var chosen := PlanOptions.choose(options, GameState.dv_left_kms())
	if chosen.is_empty() or (chosen["way"] as Dictionary).has("two_stage"):
		return result
	var tradeoff: Dictionary = PlanOptions.last.duplicate(true)
	var made := _direct_plan(origin_id, moon_id, chosen["way"])
	if made.has("error"):
		return result if two_ok else made
	if not tradeoff.is_empty():
		made["tradeoff"] = tradeoff
	return made


## (0.4.20) The passages of a decaying target ship at which a rendezvous can still be made: at least RESCUE_GAP_S before the last moment a rescue burn could
## start before its next pass through the atmosphere (GameState.rescue_deadline).
static func _passages_before_rescue(moon_id: String, passages: Array) -> Array:
	var out: Array = []
	for passage: Dictionary in passages:
		if float(passage["t"]) <= GameState.rescue_deadline(moon_id, float(passage["t"])) - RESCUE_GAP_S / Trajectory.DAY_S:
			out.append(passage)
	return out


## (0.4.20) The start of the ship's own next pass through the atmosphere (its decay is already made while it is parked), or -1: a burn has to be before it.
static func _own_next_entry(t_start: float) -> float:
	var leg: Dictionary = GameState.legs[GameState.leg_index_at(t_start)]
	if str(leg["kind"]) != "orbit" or not leg.has("decay"):
		return -1.0
	var decay: Dictionary = leg["decay"]
	var steps: Array = decay["steps"]
	for i in range(int(decay["next"]), steps.size()):
		var entry := float(steps[i]["t_entry"])
		if entry > GameState.time_jd:
			return entry
	return -1.0


## The velocity (km/s) of an orbit segment at time t (from the positions a moment before and after).
static func _segment_velocity(segment: Dictionary, t: float) -> Array:
	var h := 1.0e-5   # days
	var ahead: Array = Kepler.position_xy(segment, t + h)
	var behind: Array = Kepler.position_xy(segment, t - h)
	var k := 1.0 / (2.0 * h * Trajectory.DAY_S)
	return [(float(ahead[0]) - float(behind[0])) * k, (float(ahead[1]) - float(behind[1])) * k]


## Lambert for an orbit in either direction (TransferSolver.lambert counts counter-clockwise: a clockwise problem is mirrored and the speeds mirrored back).
static func _lambert_way(gm: float, r1: Array, r2: Array, tof_s: float, way: int) -> Array:
	if way >= 0:
		return TransferSolver.lambert(gm, r1, r2, tof_s)
	var sol := TransferSolver.lambert(gm, [r1[0], -float(r1[1])], [r2[0], -float(r2[1])], tof_s)
	if sol.is_empty():
		return []
	return [[sol[0][0], -float(sol[0][1])], [sol[1][0], -float(sol[1][1])]]


## (0.4.21) The stretches of time in which a decaying target ship flies one orbit (the orbit it has between two passes through the atmosphere): {segment,
## t0 (the pass before has been left, or now), t1 (the entry of the next pass, INF after the last)}. The last one is the orbit before the pass in which it is lost.
static func _target_windows(moon_id: String, t_start: float) -> Array:
	var steps: Array = GameState.bodies[moon_id].get("decay_steps", [])
	var out: Array = []
	var from_t := t_start
	var segment := GameState.ship_target_segment_at(moon_id, t_start)
	var k := 0
	while true:
		var entry := INF
		var step_t := 0.0
		var lost := false
		if k < steps.size():
			entry = float((steps[k] as Dictionary)["t_entry"])
			step_t = float((steps[k] as Dictionary)["t"])
			lost = bool((steps[k] as Dictionary)["lost"])
		out.append({"segment": segment, "t0": from_t, "t1": entry})
		if k >= steps.size() or lost:
			break
		from_t = step_t + (step_t - entry)   # the pass is symmetric about its periapsis
		segment = GameState.ship_target_segment_at(moon_id, step_t)
		k += 1
	return out


## (0.4.23) Counters of the direct rendezvous search (printed to the console when it is over): why burns were left out.
static var _direct_stats: Dictionary = {}


static func _count(key: String) -> void:
	_direct_stats[key] = int(_direct_stats.get(key, 0)) + 1


## (0.4.21) The cheapest direct transfer to the target ship's place at the time t_end (1 km inside its orbit, radially): the first burn at one of
## DIRECT_BURNS times between t_first and the meeting (denser early; and before the ship's own next pass through the atmosphere, `own_limit`, -1 for none),
## a Lambert arc, a second burn that matches the speed of the target. The arc may not dip below the lower of min_peri and the ship's own radius at the burn.
## Returns {"t_b", "dv_1", "dv_2", "segment" (the transfer orbit)} or {}.
static func _direct_burn(gm: float, ship_segment: Dictionary, target_segment: Dictionary, t_end: float, t_first: float, own_limit: float, interface_r: float,
		min_peri: float, way: int, frame: String) -> Dictionary:
	var r_target: Array = Kepler.position_xy(target_segment, t_end)
	var rt := Trajectory._len(r_target)
	if rt < min_peri:
		_count("meeting below the safe orbit")
		return {}   # the meeting is not above the lowest safe orbit
	var scale := (rt - GameState.SHIP_OFFSET_KM) / rt
	var r2: Array = [float(r_target[0]) * scale, float(r_target[1]) * scale]
	var v_t := _segment_velocity(target_segment, t_end)
	var last_burn := t_end - DIRECT_MIN_TOF_S / Trajectory.DAY_S
	if own_limit > 0.0:
		last_burn = minf(last_burn, own_limit - GameState.BURN_MARGIN_S / Trajectory.DAY_S)
	if last_burn < t_first:
		_count("no time for a burn before the meeting")
		return {}
	var best := {}
	var best_dv := INF
	for k in DIRECT_BURNS:
		if TransferSolver.cancel_requested:
			break
		var g := float(k) / float(DIRECT_BURNS - 1)
		var t_b := t_first + (last_burn - t_first) * g * g
		var r1: Array = Kepler.position_xy(ship_segment, t_b)
		var r1n := Trajectory._len(r1)
		if r1n < interface_r + DIRECT_BURN_ALT_KM:
			_count("burn point in the atmosphere")
			continue
		var sol := _lambert_way(gm, r1, r2, (t_end - t_b) * Trajectory.DAY_S, way)
		if sol.is_empty():
			_count("no transfer orbit (Lambert)")
			continue
		var dv_1 := Trajectory._len(Trajectory._sub(sol[0], _segment_velocity(ship_segment, t_b)))
		var dv_2 := Trajectory._len(Trajectory._sub(sol[1], v_t))
		if dv_1 + dv_2 >= best_dv:
			continue
		var arc := Trajectory.segment_from_state({"frame": frame, "t": t_b, "r": r1, "v": sol[0]})
		if float(arc["eccentricity"]) >= 0.999 or float(arc["semi_major_axis_km"]) <= 0.0:
			_count("transfer orbit not an ellipse")
			continue
		var floor_r := minf(min_peri, r1n) - 1.0
		# (0.4.25, Jon) The arc must stay above the floor all the way: the lowest radius is the periapsis when the arc passes it, else the smaller end.
		# (24 samples over a transfer of days missed the short pass of a long arc: a route through the Earth, periapsis -4983 km, was offered.)
		if _arc_min_radius(arc, t_b, t_end) < floor_r:
			_count("transfer orbit dips too low")
			continue
		best_dv = dv_1 + dv_2
		best = {"t_b": t_b, "dv_1": dv_1, "dv_2": dv_2, "segment": arc}
	return best


## (0.4.25) The lowest radius (km from the centre) of the elliptical arc between t0 and t1: the periapsis radius when the arc passes the periapsis in
## between (the mean anomaly passes a multiple of 2 pi), else the smaller of the radii at the two ends (the radius is monotonic in between).
static func _arc_min_radius(arc: Dictionary, t0: float, t1: float) -> float:
	var low := minf(Trajectory._len(Kepler.position_xy(arc, t0)), Trajectory._len(Kepler.position_xy(arc, t1)))
	if floorf(Kepler.mean_anomaly_at(arc, t0) / TAU) != floorf(Kepler.mean_anomaly_at(arc, t1) / TAU):
		low = minf(low, float(arc["semi_major_axis_km"]) * (1.0 - float(arc["eccentricity"])))
	return low


## (0.4.21, B-088) The options of a direct rendezvous with a decaying target ship: for every orbit the target has before it is lost (`_target_windows`),
## DIRECT_MEETINGS meeting times (denser early) from the earliest the ship can be there to the rescue limit (the meeting is at least RESCUE_GAP_S before the
## last moment a rescue burn could start before the target's next pass: GameState.rescue_deadline), each with its cheapest burn. Returns {"options": [{"dv",
## "days", "way": {t_b, dv_1, dv_2, segment, t_end, target_segment}}]} or {"error"}.
static func _direct_options(host_id: String, moon_id: String, segment: Dictionary, t_start: float) -> Dictionary:
	var host: Dictionary = GameState.bodies[host_id]
	var target: Dictionary = GameState.bodies[moon_id]
	var gm := float(host["gm_km3_s2"])
	var windows := _target_windows(moon_id, t_start)
	var way := Kepler.direction(segment)
	if way != Kepler.direction((windows[0] as Dictionary)["segment"]):
		return {"error": "The rendezvous with %s needs the ship to orbit %s the way the ship does." % [str(target["name"]), str(host["name"])]}
	var atmosphere = host.get("atmosphere")
	var interface_r := float(host["radius_km"]) + (AeroBraking.interface_altitude_km(atmosphere) if atmosphere is Dictionary else 0.0)
	var min_peri := _phase_min_periapsis(host)
	var t_first := t_start + GameState.half_turn_days() + GameState.BURN_MARGIN_S / Trajectory.DAY_S
	var own_limit := _own_next_entry(t_start)
	var options: Array = []
	var used := 0
	_direct_stats = {}
	for window: Dictionary in windows:
		if used >= DIRECT_WINDOWS or TransferSolver.cancel_requested:
			break
		var lo := maxf(float(window["t0"]), t_first + DIRECT_MIN_TOF_S / Trajectory.DAY_S)
		var hi := float(window["t1"]) - 1.0 / Trajectory.DAY_S
		var deadline := GameState.rescue_deadline(moon_id, lo)
		if deadline < INF:
			hi = minf(hi, deadline - RESCUE_GAP_S / Trajectory.DAY_S)
		if hi == INF:
			var seg: Dictionary = window["segment"]
			hi = lo + _period_days(gm, float(seg["semi_major_axis_km"]))
		TransferSolver._log("direct rendezvous with %s: orbit %d from %.4f to %.4f (earliest meeting %.4f, rescue limit %.4f)" % [
				moon_id, used, float(window["t0"]), float(window["t1"]), lo, hi])
		if hi <= lo:
			_count("orbit too short before the rescue limit")
			continue
		used += 1
		for m in DIRECT_MEETINGS:
			if TransferSolver.cancel_requested:
				break
			var f := float(m) / float(DIRECT_MEETINGS - 1)
			var t_end := lo + (hi - lo) * f * f
			var found := _direct_burn(gm, segment, window["segment"], t_end, t_first, own_limit, interface_r, min_peri, way, host_id)
			if found.is_empty():
				continue
			found["t_end"] = t_end
			found["target_segment"] = window["segment"]
			options.append({"dv": float(found["dv_1"]) + float(found["dv_2"]), "days": t_end - t_start, "way": found})
	TransferSolver._log("direct rendezvous with %s: %d options; left out: %s; own pass at %.4f; first burn %.4f" % [moon_id, options.size(), str(_direct_stats), own_limit, t_first])
	if options.is_empty():
		return {"error": "No direct way to meet %s was found: before the ship's next pass through the atmosphere (or its own), and at least %.0f s before the last moment a rescue burn could start, no transfer to a place of its orbit keeps clear of the atmosphere." % [
				str(target["name"]), RESCUE_GAP_S]}
	return {"options": options}


## (0.4.21) The plan (an orbit change with two burns, the format of the other rendezvous plans) of a transfer orbit `transfer` from the burn at t_burn to the
## meeting at t_end with the target ship in its orbit `target_segment` (the orbit at that time): the end orbit is the orbit of the target at that place.
static func _ship_meeting_plan(host_id: String, moon_id: String, transfer: Dictionary, t_burn: float, t_end: float, dv_1: float, dv_2: float,
		target_segment: Dictionary, note: String) -> Dictionary:
	var host: Dictionary = GameState.bodies[host_id]
	var target: Dictionary = GameState.bodies[moon_id]
	var gm := float(host["gm_km3_s2"])
	var radius := float(host["radius_km"])
	var way := Kepler.direction(target_segment)
	var a_t := float(target_segment["semi_major_axis_km"])
	var e_t := float(target_segment["eccentricity"])
	var rp_p := a_t * (1.0 - e_t)
	var ra_p := a_t * (1.0 + e_t)
	var axis := float(target_segment["argument_of_periapsis_deg"])
	var anomaly := wrapf(rad_to_deg(Kepler.mean_anomaly_at(target_segment, t_end)), -180.0, 180.0) * float(way)
	var plan := {
		"origin_id": host_id,
		"target_id": host_id,
		"target_name": target["name"],
		"frame": host_id,
		"t_dep": t_burn,
		"t_arr": t_end,
		"flight_days": t_end - t_burn,
		"dv_departure": dv_1,
		"dv_arrival": dv_2,
		"transfer_segment": transfer,
		"committed": false,
		"departure_done": false,
		"arrival_seen": false,
		"target_orbit": {"rp_alt_km": rp_p - radius, "ra_alt_km": ra_p - radius, "offset_deg": axis, "dir": way},
		"rp_t": rp_p,
		"ra_t": ra_p,
		"offset_deg": axis,
		"dv_circularize": 0.0,
		"arrival_energy": -gm / (2.0 * float(transfer["semi_major_axis_km"])),
		"capture_phase_deg": axis,
		"capture_anomaly": anomaly,
		"gm_target": gm,
		"dv_capture": dv_2,
		"orbit_change": true,
		"orbit_dir": way,
		"origin_dir": way,
		"rendezvous_id": moon_id,
		"direct": true,
		"burn_note": note,
	}
	plan["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	OrbitSolver.add_flight_legs(plan)
	AeroBraking._use_propulsive_capture(plan)
	(plan["capture_legs"] as Array)[0]["t_start"] = t_end
	return plan


## (0.4.21) The plan of a chosen direct option (see _direct_options).
static func _direct_plan(host_id: String, moon_id: String, best: Dictionary) -> Dictionary:
	var t_burn := float(best["t_b"])
	var t_end := float(best["t_end"])
	var note := "Direct rendezvous with %s: the first burn in %s (%.0f m/s) puts the ship on a transfer orbit that meets the ship %s later, the second burn (%.0f m/s) matches its speed. It is the fastest way the propellant allows, not the cheapest." % [
			str(GameState.bodies[moon_id]["name"]), OrbitSolver._span_text(t_burn - GameState.time_jd), float(best["dv_1"]) * 1000.0,
			OrbitSolver._span_text(t_end - t_burn), float(best["dv_2"]) * 1000.0]
	return _ship_meeting_plan(host_id, moon_id, best["segment"], t_burn, t_end, float(best["dv_1"]), float(best["dv_2"]), best["target_segment"], note)


## (0.4.21, B-089) When the ship is already within DOCK_NOW_KM and DOCK_NOW_KMS of the target ship (both in an orbit round the same body), nothing is
## planned: a plan without burns that ends after the turn of the ship and the burn margin docks the ships at once. {} when the ships are not that close
## (or the ship's own orbit dips into the atmosphere before then).
static func _dock_now_plan(host_id: String, moon_id: String, segment: Dictionary, t_start: float) -> Dictionary:
	var target_segment := GameState.ship_target_segment_at(moon_id, t_start)
	var gap_km := Trajectory._len(Trajectory._sub(Kepler.position_xy(segment, t_start), Kepler.position_xy(target_segment, t_start)))
	var gap_kms := Trajectory._len(Trajectory._sub(_segment_velocity(segment, t_start), _segment_velocity(target_segment, t_start)))
	if gap_km > DOCK_NOW_KM or gap_kms * 1000.0 > DOCK_NOW_MS:
		return {}
	var t_dep := t_start + GameState.half_turn_days() + GameState.BURN_MARGIN_S / Trajectory.DAY_S
	var t_end := t_dep + GameState.BURN_MARGIN_S / Trajectory.DAY_S   # (0.4.22) 5 s after the turn (60 s before: found in 0.4.21 test 1)
	var own_limit := _own_next_entry(t_start)
	if own_limit > 0.0 and own_limit < t_end + DIRECT_MIN_TOF_S / Trajectory.DAY_S:
		return {}
	var note := "Docking at once: %s is %.1f km and %.1f m/s from the ship, within the docking range (%.0f km, %.0f m/s). No burn is needed." % [
			str(GameState.bodies[moon_id]["name"]), gap_km, gap_kms * 1000.0, DOCK_NOW_KM, DOCK_NOW_MS]
	var plan := _ship_meeting_plan(host_id, moon_id, segment.duplicate(true), t_dep, t_end, 0.0, 0.0, GameState.ship_target_segment_at(moon_id, t_end), note)
	if plan.has("error"):
		return {}
	return plan

## The time (not before t) at which the orbit of `segment` passes the mean anomaly `anomaly_deg` (0 periapsis, 180 apoapsis).
static func _anomaly_time(segment: Dictionary, anomaly_deg: float, t: float) -> float:
	var n := float(segment["mean_motion_deg_per_day"])
	var m_now := rad_to_deg(Kepler.mean_anomaly_at(segment, t))
	var diff := anomaly_deg - m_now
	if n < 0.0:
		diff = -diff
	return t + fposmod(diff, 360.0) / absf(n)


## The period (days) of an orbit round the body with gm.
static func _period_days(gm: float, a: float) -> float:
	return TAU * sqrt(a * a * a / gm) / Trajectory.DAY_S


## (0.4.17) The phasing options for a ship that flies the same ellipse as the target ship (or its own ellipse, 1 km inside it), at the time t1 or
## later: the burn is at an apsis (periapsis or apoapsis) of the ship's orbit; the new orbit has the same apsis and another period, is flown N times
## and ends at the apsis again, burning back into the ship's orbit, at a time when the target ship passes that apsis. Every combination of the apsis,
## the target's passage (the 1st, 2nd, ... after the burn) and N = 1 to PHASE_MAX_REVS that gives an orbit above the atmosphere (the other apsis not
## below min_peri, and not above PHASE_APO_MAX_FACTOR times the apoapsis) is an option {"dv" (both burns), "days", "way": the details}.
static func _ellipse_phasing_options(gm: float, ship_segment: Dictionary, target_segment: Dictionary, min_peri: float, t1: float) -> Array:
	var options: Array = []
	var a_s := float(ship_segment["semi_major_axis_km"])
	var e_s := float(ship_segment["eccentricity"])
	var rp_s := a_s * (1.0 - e_s)
	var ra_s := a_s * (1.0 + e_s)
	var p_t := _period_days(gm, float(target_segment["semi_major_axis_km"]))
	for apse in 2:
		var anomaly := 0.0 if apse == 0 else 180.0
		var r_b := rp_s if apse == 0 else ra_s
		var v_s := sqrt(maxf(gm * (2.0 / r_b - 1.0 / a_s), 0.0))
		var t_burn := _anomaly_time(ship_segment, anomaly, t1)
		var t_first := _anomaly_time(target_segment, anomaly, t_burn + 1.0 / Trajectory.DAY_S)
		for j in range(0, ELLIPSE_PASSAGES + 1):
			var t_end := t_first + float(j) * p_t
			var span := t_end - t_burn
			for n in range(1, PHASE_MAX_REVS + 1):
				var p_ph := span / float(n)
				if p_ph <= 0.0:
					continue
				var a_ph := pow(gm * pow(p_ph * Trajectory.DAY_S / TAU, 2.0), 1.0 / 3.0)
				var other := 2.0 * a_ph - r_b
				if apse == 0:
					if other < r_b or other > PHASE_APO_MAX_FACTOR * ra_s:
						continue
				elif other > r_b or other < min_peri:
					continue
				var v_ph := sqrt(maxf(gm * (2.0 / r_b - 1.0 / a_ph), 0.0))
				var dv := absf(v_ph - v_s)
				options.append({"dv": 2.0 * dv, "days": span, "way": {"cost": 2.0 * dv, "dv": dv, "n": n, "apse": apse, "t_burn": t_burn,
						"t_end": t_end, "a": a_ph, "other": other, "r_b": r_b, "anomaly": anomaly}})
	return options


## The propellant to keep back for the phasing round an elliptical target ship (km/s): the worst case over the places of the ship on the ellipse.
static func _ellipse_reserve_kms(host: Dictionary, target_segment: Dictionary) -> float:
	var gm := float(host["gm_km3_s2"])
	var worst := 0.0
	for k in 12:
		var shifted := target_segment.duplicate(true)
		shifted["mean_anomaly_deg"] = float(shifted["mean_anomaly_deg"]) + 360.0 * (float(k) + 0.5) / 12.0
		var options := _ellipse_phasing_options(gm, shifted, target_segment, _phase_min_periapsis(host), GameState.time_jd)
		var best := 1.0e9
		for option: Dictionary in options:
			best = minf(best, float(option["dv"]))
		if best < 1.0e9:
			worst = maxf(worst, best)
	return PHASE_RESERVE_SHARE * worst


## (0.4.17) Stage 2 for a target ship in an elliptical orbit: the ship is in the ellipse of the target (stage 1 put it there, 1 km inside it) and
## phases along it, see _ellipse_phasing_options. Same format of plan as plan_rendezvous (an orbit change with two burns). Returns a plan or {"error"}.
static func plan_rendezvous_ellipse(host_id: String, moon_id: String, segment: Dictionary, t_start: float) -> Dictionary:
	var host: Dictionary = GameState.bodies[host_id]
	var target: Dictionary = GameState.bodies[moon_id]
	var target_segment: Dictionary = (target["orbit_segments"] as Array)[0]
	var gm := float(host["gm_km3_s2"])
	var radius := float(host["radius_km"])
	var way := Kepler.direction(segment)
	if way != Kepler.direction(target_segment):
		return {"error": "The rendezvous with %s needs the ship to orbit %s the way the ship does." % [str(target["name"]), str(host["name"])]}
	var a_s := float(segment["semi_major_axis_km"])
	var e_s := float(segment["eccentricity"])
	var rp_s := a_s * (1.0 - e_s)
	var ra_s := a_s * (1.0 + e_s)
	var a_t := float(target_segment["semi_major_axis_km"])
	var e_t := float(target_segment["eccentricity"])
	var axis := float(segment["argument_of_periapsis_deg"])
	var axis_gap_km := absf(wrapf(axis - float(target_segment["argument_of_periapsis_deg"]), -180.0, 180.0)) * PI / 180.0 * ra_s
	if absf(rp_s - a_t * (1.0 - e_t)) > ELLIPSE_MATCH_KM or absf(ra_s - a_t * (1.0 + e_t)) > ELLIPSE_MATCH_KM or axis_gap_km > ELLIPSE_MATCH_KM:
		return {"error": "The rendezvous with %s needs the ship in the same orbit as the ship: it is not (periapsis %.1f km, apoapsis %.1f km and axis differ by more than %.0f km)." % [
				str(target["name"]), absf(rp_s - a_t * (1.0 - e_t)), absf(ra_s - a_t * (1.0 + e_t)), ELLIPSE_MATCH_KM]}
	var t1 := t_start + GameState.half_turn_days() + GameState.BURN_MARGIN_S / Trajectory.DAY_S
	var options := _ellipse_phasing_options(gm, segment, target_segment, _phase_min_periapsis(host), t1)
	if options.is_empty():
		return {"error": "No phasing orbit to meet %s was found." % str(target["name"])}
	var chosen := PlanOptions.choose(options, 1.0e9)
	if chosen.is_empty():
		return {"error": "No phasing orbit to meet %s was found." % str(target["name"])}
	var best: Dictionary = chosen["way"]
	var tradeoff: Dictionary = PlanOptions.last.duplicate(true)
	var revs := int(best["n"])
	var t_burn := float(best["t_burn"])
	var t_end := float(best["t_end"])
	var a_ph := float(best["a"])
	var other := float(best["other"])
	var r_b := float(best["r_b"])
	var at_periapsis := int(best["apse"]) == 0
	var anomaly := float(best["anomaly"])
	var rp_ph := r_b if at_periapsis else other
	var ra_ph := other if at_periapsis else r_b
	var middle := AeroBraking._ellipse(gm, rp_ph, ra_ph, t_burn, axis, anomaly, way)
	var dv := float(best["dv"])
	var lower := a_ph < a_s
	var orbit := {"rp_alt_km": rp_s - radius, "ra_alt_km": ra_s - radius, "offset_deg": axis, "dir": way}
	var plan := {
		"origin_id": host_id,
		"target_id": host_id,
		"target_name": target["name"],
		"frame": host_id,
		"t_dep": t_burn,
		"t_arr": t_end,
		"flight_days": t_end - t_burn,
		"dv_departure": dv,
		"dv_arrival": dv,
		"transfer_segment": middle,
		"committed": false,
		"departure_done": false,
		"arrival_seen": false,
		"target_orbit": orbit,
		"rp_t": rp_s,
		"ra_t": ra_s,
		"offset_deg": axis,
		"dv_circularize": 0.0,
		"arrival_energy": -gm / (2.0 * a_ph),
		"capture_phase_deg": axis,   # (the axis of the orbit the burns lead to is the axis of the target orbit: no turn is left over)
		"capture_anomaly": anomaly,
		"gm_target": gm,
		"dv_capture": dv,
		"orbit_change": true,
		"orbit_dir": way,
		"origin_dir": way,
		"rendezvous_id": moon_id,
		"burn_note": "Rendezvous with %s: the first burn in %s (%.0f m/s) at the %s of the orbit puts the ship into a %s orbit that it flies %d time%s, the second burn %s later (%.0f m/s) returns it to the orbit of the ship, at the ship's place." % [
				str(target["name"]), OrbitSolver._span_text(t_burn - GameState.time_jd), dv * 1000.0, "periapsis" if at_periapsis else "apoapsis",
				"lower and faster" if lower else "higher and slower", revs, "" if revs == 1 else "s", OrbitSolver._span_text(t_end - t_burn), dv * 1000.0],
	}
	plan["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	if not tradeoff.is_empty():
		plan["tradeoff"] = tradeoff
	OrbitSolver.add_flight_legs(plan)
	AeroBraking._use_propulsive_capture(plan)
	(plan["capture_legs"] as Array)[0]["t_start"] = t_end
	return plan


## The propellant to keep back for the phasing of stage 2 (km/s): the worst case over the angles between ship and moon, with 10 % more.
static func rendezvous_reserve_kms(host: Dictionary, moon: Dictionary, r_s: float) -> float:
	var gm := float(host["gm_km3_s2"])
	var n_p := deg_to_rad(absf(float((moon["orbit_segments"] as Array)[0]["mean_motion_deg_per_day"])))
	var worst := 0.0
	for k in 12:
		var best := _phasing_options(gm, r_s, _phase_min_periapsis(host), TAU * (float(k) + 0.5) / 12.0, n_p, 1, "", 0.0)
		if not best.is_empty():
			worst = maxf(worst, float(best["cost"]))
	return PHASE_RESERVE_SHARE * worst


## Stage 2: the phasing plan from the circular orbit round the host (segment) that stage 1 ends in, not before t_start (plus the time to
## turn the ship). The plan is an orbit change of the game's format with two burns (flight = N revolutions of the phasing orbit) that ends
## in the same circular orbit, at the moon's angle. Returns a plan or {"error": text}.
static func plan_rendezvous(host_id: String, moon_id: String, segment: Dictionary, t_start: float) -> Dictionary:
	if is_decaying_ellipse(moon_id):
		return _plan_rendezvous_decaying(host_id, moon_id, segment, t_start)   # (0.4.18)
	if is_elliptical_target(moon_id):
		return plan_rendezvous_ellipse(host_id, moon_id, segment, t_start)   # (0.4.17)
	var host: Dictionary = GameState.bodies[host_id]
	var moon: Dictionary = GameState.bodies[moon_id]
	var gm := float(host["gm_km3_s2"])
	var radius := float(host["radius_km"])
	var a := float(segment["semi_major_axis_km"])
	var e := float(segment["eccentricity"])
	if 2.0 * a * e >= PHASE_CIRCULAR_KM:
		return {"error": "The rendezvous with %s needs the ship in a circular orbit round %s." % [str(moon["name"]), str(host["name"])]}
	var way := Kepler.direction(segment)
	var moon_segment: Dictionary = (moon["orbit_segments"] as Array)[0]
	if way != (1 if float(moon_segment["mean_motion_deg_per_day"]) > 0.0 else -1):
		return {"error": "The rendezvous with %s needs the ship to orbit %s the way the moon does." % [str(moon["name"]), str(host["name"])]}
	var t1 := t_start + GameState.half_turn_days() + GameState.BURN_MARGIN_S / Trajectory.DAY_S
	var theta_s := Kepler.position_at(segment, t1).angle()
	var theta_m := GameState.body_rel(moon_id, t1).angle()
	var delta := fposmod(float(way) * (theta_s - theta_m), TAU)
	var n_p := deg_to_rad(absf(float(moon_segment["mean_motion_deg_per_day"])))
	var best := _phasing_options(gm, a, _phase_min_periapsis(host), delta, n_p, way, moon_id, t1)
	if best.is_empty():
		return {"error": "No phasing orbit to meet %s was found." % str(moon["name"])}
	var revs := int(best["n"])
	var tradeoff: Dictionary = PlanOptions.last.duplicate(true)   # (0.3.101) what _phasing_options chose between (empty if there was one way)
	var t2 := t1 + float(revs) * float(best["t_days"])
	var a_ph := float(best["a"])
	var other := float(best["other"])
	var lower := a_ph < a
	var axis_deg := rad_to_deg(theta_s) + (180.0 if lower else 0.0)
	var middle := AeroBraking._ellipse(gm, other if lower else a, a if lower else other, t1, axis_deg, 180.0 if lower else 0.0, way)
	var dv := float(best["dv"])
	var orbit := {"rp_alt_km": a - radius, "ra_alt_km": a - radius + OrbitControl.EPS, "offset_deg": 0.0, "dir": way}
	var plan := {
		"origin_id": host_id,
		"target_id": host_id,
		"target_name": moon["name"],
		"frame": host_id,
		"t_dep": t1,
		"t_arr": t2,
		"flight_days": t2 - t1,
		"dv_departure": dv,
		"dv_arrival": dv,
		"transfer_segment": middle,
		"committed": false,
		"departure_done": false,
		"arrival_seen": false,
		"target_orbit": orbit,
		"rp_t": a,
		"ra_t": a + OrbitControl.EPS,
		"offset_deg": 0.0,
		"dv_circularize": 0.0,
		"arrival_energy": -gm / (2.0 * a_ph),
		"capture_phase_deg": rad_to_deg(theta_s),   # (a circular orbit has no axis: the ship is at this angle when the burn is over)
		"capture_anomaly": 0.0,
		"gm_target": gm,
		"dv_capture": dv,
		"orbit_change": true,
		"orbit_dir": way,
		"origin_dir": way,
		"rendezvous_id": moon_id,
		"burn_note": "Rendezvous with %s: the first burn in %s (%.0f m/s) puts the ship into a %s orbit that it flies %d time%s, the second burn %s later (%.0f m/s) returns it to the circular orbit, at the moon's place." % [
				str(moon["name"]), OrbitSolver._span_text(t1 - GameState.time_jd), dv * 1000.0, "lower and faster" if lower else "higher and slower",
				revs, "" if revs == 1 else "s", OrbitSolver._span_text(t2 - t1), dv * 1000.0],
	}
	plan["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	if not tradeoff.is_empty():
		plan["tradeoff"] = tradeoff
	OrbitSolver.add_flight_legs(plan)
	AeroBraking._use_propulsive_capture(plan)
	(plan["capture_legs"] as Array)[0]["t_start"] = t2
	return plan


## (0.3.33) The set-up of a rendezvous: the orbit round the planet that stage 1 ends in and the reserve for stage 2.
## The whole route to a rendezvous with Phobos or Deimos from a parking orbit (any origin the new planner knows, and an orbit round Mars):
## stage 1 (this plan) ends in the circular rendezvous orbit round the host, stage 2 is plan["follow_up"] (made by
## MissionPlanner.update_follow_up). Returns a plan, {"error": text} or {"fallback": true}.
static func _rendezvous_setup(moon_id: String, target_orbit: Dictionary) -> Dictionary:
	var bodies := GameState.bodies
	var moon: Dictionary = bodies[moon_id]
	var host_id := str(moon["parent"])
	var host: Dictionary = bodies[host_id]
	var radius := float(host["radius_km"])
	var moon_orbit := default_target_orbit(moon_id)
	moon_orbit.merge(target_orbit, true)
	var pair := OrbitControl.normalise(float(moon_orbit["rp_alt_km"]), float(moon_orbit["ra_alt_km"]), "rp")
	moon_orbit["rp_alt_km"] = pair.x
	moon_orbit["ra_alt_km"] = pair.y
	moon_orbit["dir"] = -1 if int(moon_orbit.get("dir", 1)) < 0 else 1
	if is_decaying_ellipse(moon_id):
		# (0.4.18) Stage 1 ends in the safe ellipse: the lowest periapsis of a phasing orbit, the apoapsis of the passage of the target that the route aims at
		# (1 km less), the axis and direction of the target.
		var passages := GameState.ship_target_passages(moon_id, GameState.time_jd)
		var aim_t := float(moon.get("aim_passage_t", -1.0))
		var aim: Dictionary = {}
		for passage: Dictionary in passages:
			if aim.is_empty() or absf(float(passage["t"]) - aim_t) < absf(float(aim["t"]) - aim_t):
				aim = passage
		if aim.is_empty():
			return {"error": "%s is lost in the atmosphere before a rendezvous with it is possible." % str(moon["name"])}
		var safe_rp := _phase_min_periapsis(host)
		var safe_ra := float(aim["ra"]) - GameState.SHIP_OFFSET_KM
		if safe_ra < safe_rp + 10.0:
			return {"error": "%s is too low above %s for a rendezvous: the ship would need an orbit with its apoapsis at %.0f km." % [str(moon["name"]), str(host["name"]), safe_ra - radius]}
		var aim_segment: Dictionary = aim["segment"]
		var decay_orbit := {"rp_alt_km": safe_rp - radius, "ra_alt_km": safe_ra - radius, "offset_deg": float(aim_segment["argument_of_periapsis_deg"]),
				"dir": Kepler.direction(aim_segment)}
		var safe_segment := AeroBraking._ellipse(float(host["gm_km3_s2"]), safe_rp, safe_ra, GameState.time_jd, float(aim_segment["argument_of_periapsis_deg"]), 0.0, Kepler.direction(aim_segment))
		var decay_reserve := _decaying_reserve_kms(host, safe_segment, passages)
		TransferSolver._log("rendezvous with %s (decaying elliptical orbit): safe orbit round %s, periapsis %.0f km, apoapsis %.0f km (passage at %.4f), reserve for the phasing %.0f m/s" % [
				moon_id, host_id, safe_rp, safe_ra, float(aim["t"]), decay_reserve * 1000.0])
		return {"host_id": host_id, "moon_orbit": moon_orbit, "r_s": safe_rp, "host_orbit": decay_orbit, "reserve": decay_reserve, "elliptical": true,
				"decaying": true, "rp_t": safe_rp, "ra_t": safe_ra}
	if is_elliptical_target(moon_id):
		# (0.4.17) A target ship in an elliptical orbit: stage 1 ends in its ellipse, 1 km inside it (both apsides), on the same axis; stage 2 phases along it.
		var target_segment: Dictionary = (moon["orbit_segments"] as Array)[0]
		var t_a := float(target_segment["semi_major_axis_km"])
		var t_e := float(target_segment["eccentricity"])
		var rp_e := t_a * (1.0 - t_e) - GameState.SHIP_OFFSET_KM
		var ra_e := t_a * (1.0 + t_e) - GameState.SHIP_OFFSET_KM
		var ellipse_orbit := {"rp_alt_km": rp_e - radius, "ra_alt_km": ra_e - radius, "offset_deg": float(target_segment["argument_of_periapsis_deg"]),
				"dir": Kepler.direction(target_segment)}
		var ellipse_reserve := _ellipse_reserve_kms(host, target_segment)
		TransferSolver._log("rendezvous with %s (elliptical orbit): orbit round %s, periapsis %.0f km, apoapsis %.0f km, reserve for the phasing %.0f m/s" % [
				moon_id, host_id, rp_e, ra_e, ellipse_reserve * 1000.0])
		return {"host_id": host_id, "moon_orbit": moon_orbit, "r_s": rp_e, "host_orbit": ellipse_orbit, "reserve": ellipse_reserve, "elliptical": true,
				"rp_t": rp_e, "ra_t": ra_e}
	var offset_km := maxf(pair.x, 1.0)   # (the altitude of the orbit of the moon is the distance of the rendezvous point from it, towards the host)
	var r_s := float((moon["orbit_segments"] as Array)[0]["semi_major_axis_km"]) - offset_km
	if r_s < _phase_min_periapsis(host) and not GameState.is_ship_target(moon_id):   # (0.4.14) a ship that is already there can be met in a low orbit
		return {"error": "The rendezvous point is too low above %s." % str(host["name"])}
	var host_orbit := {"rp_alt_km": r_s - radius, "ra_alt_km": r_s - radius + OrbitControl.EPS, "offset_deg": 0.0, "dir": GameState.natural_orbit_dir(host_id)}
	if GameState.is_ship_target(moon_id):
		host_orbit["dir"] = Kepler.direction((moon["orbit_segments"] as Array)[0])   # (0.4.12) the rendezvous orbit runs the way the target ship does
	var reserve := rendezvous_reserve_kms(host, moon, r_s)
	TransferSolver._log("rendezvous with %s: orbit round %s at %.0f km, reserve for the phasing %.0f m/s" % [moon_id, host_id, r_s, reserve * 1000.0])
	return {"host_id": host_id, "moon_orbit": moon_orbit, "r_s": r_s, "host_orbit": host_orbit, "reserve": reserve}


static func _add_via_fields(stage1: Dictionary, moon_id: String, setup: Dictionary) -> void:
	stage1["via_reserve_kms"] = float(setup["reserve"])
	stage1["via_moon_id"] = moon_id
	stage1["via_moon_name"] = GameState.bodies[moon_id]["name"]
	stage1["via_moon_orbit"] = setup["moon_orbit"]
	stage1["via_moon_dv"] = -1.0
	stage1["via_wait_days"] = 0.0
	update_follow_up(stage1)


static func plan_rendezvous_route(origin_id: String, segment: Dictionary, moon_id: String, t_start: float, target_orbit: Dictionary) -> Dictionary:
	if not GameState.is_ship_target(moon_id):
		return _plan_rendezvous_route(origin_id, segment, moon_id, t_start, target_orbit)
	# (0.4.21, B-089) A ship that is already at the target ship (within DOCK_NOW_KM and DOCK_NOW_MS) docks at once, with no route.
	if origin_id == str(GameState.bodies[moon_id]["parent"]):
		var at_once := _dock_now_plan(origin_id, moon_id, segment, t_start)
		if not at_once.is_empty():
			return at_once
	# (0.4.13) A target ship in a decaying orbit (passes through the atmosphere lower its orbit): the plan aims at the orbit it will have when the
	# rendezvous happens. The route is worked out with the orbit now, then again with the orbit at the end of that route (twice), and carries a warning.
	if is_decaying_ellipse(moon_id):
		var decaying_result := _plan_rendezvous_decaying_route(origin_id, segment, moon_id, t_start, target_orbit)   # (0.4.18)
		if not decaying_result.has("error") and not decaying_result.has("fallback"):
			var decay_note := "%s is in an orbit that dips into the atmosphere: it is lowered at every pass. The plan meets it at an apoapsis." % str(GameState.bodies[moon_id]["name"])
			if GameState.ship_target_decay(moon_id)["decaying"] == false:
				decay_note = "%s is in an orbit that dips into the upper atmosphere (a very slow decay)." % str(GameState.bodies[moon_id]["name"])
			elif bool(decaying_result.get("direct", false)):
				decay_note = "%s is in an orbit that dips into the atmosphere: it is lowered at every pass. The plan meets it before its next pass." % str(GameState.bodies[moon_id]["name"])
			var lost := float(GameState.ship_target_decay(moon_id)["lost_at"])
			if lost > 0.0:
				decay_note += " It will be lost on %s." % GameState.date_text(lost)
			decaying_result["warning"] = (str(decaying_result.get("warning", "")) + " " + decay_note).strip_edges()
		return decaying_result
	var decay := GameState.ship_target_decay(moon_id)
	var result := {}
	var aim_t := t_start
	for _round in (3 if bool(decay["decaying"]) else 1):
		(GameState.bodies[moon_id] as Dictionary)["orbit_segments"] = [GameState.ship_target_segment_at(moon_id, aim_t)]
		result = _plan_rendezvous_route(origin_id, segment, moon_id, t_start, target_orbit)
		if result.has("error") or result.has("fallback"):
			break
		aim_t = float(result["t_arr"])
		var follow: Variant = result.get("follow_up")
		if follow is Dictionary and not (follow as Dictionary).is_empty():
			aim_t = maxf(aim_t, float((follow as Dictionary)["t_arr"]))
	if bool(decay["decaying"]) and not result.has("error") and not result.has("fallback"):
		var warning := "%s is in a decaying orbit: the atmosphere lowers it. The plan aims at the orbit it will have at the rendezvous." % str(GameState.bodies[moon_id]["name"])
		if float(decay["lost_at"]) > 0.0:
			warning += " It will be lost on %s." % GameState.date_text(float(decay["lost_at"]))
		result["warning"] = (str(result.get("warning", "")) + " " + warning).strip_edges()
	return result


static func _plan_rendezvous_route(origin_id: String, segment: Dictionary, moon_id: String, t_start: float, target_orbit: Dictionary) -> Dictionary:
	var setup := _rendezvous_setup(moon_id, target_orbit)
	if setup.has("error"):
		return setup
	var host_id := str(setup["host_id"])
	var r_s := float(setup["r_s"])
	var host_orbit: Dictionary = setup["host_orbit"]
	var elliptical := bool(setup.get("elliptical", false))
	var in_same_orbit := absf(float(segment["semi_major_axis_km"]) - r_s) < SAME_ORBIT_KM
	if elliptical:
		# (0.4.17) The ship is in (nearly) the orbit of the elliptical target ship when both apsides and the axis agree within SAME_ORBIT_KM.
		var seg_a := float(segment["semi_major_axis_km"])
		var seg_e := float(segment["eccentricity"])
		var gap_axis := absf(wrapf(float(segment["argument_of_periapsis_deg"]) - float(host_orbit["offset_deg"]), -180.0, 180.0)) * PI / 180.0 * float(setup["ra_t"])
		in_same_orbit = absf(seg_a * (1.0 - seg_e) - r_s) < SAME_ORBIT_KM and absf(seg_a * (1.0 + seg_e) - float(setup["ra_t"])) < SAME_ORBIT_KM \
				and gap_axis < SAME_ORBIT_KM and Kepler.direction(segment) == int(host_orbit["dir"])
		if bool(setup.get("decaying", false)):
			# (0.4.18) any periapsis above the atmosphere will do: only the apoapsis, the axis and the direction have to agree
			in_same_orbit = seg_a * (1.0 - seg_e) >= r_s - 1.0 and absf(seg_a * (1.0 + seg_e) - float(setup["ra_t"])) < SAME_ORBIT_KM \
					and gap_axis < SAME_ORBIT_KM and Kepler.direction(segment) == int(host_orbit["dir"])
	if origin_id == host_id and GameState.is_ship_target(moon_id) and in_same_orbit:
		# (0.4.8) A ship in nearly the same orbit as the target ship: a transfer would hardly change the orbit, so the ship phases in the orbit it is in
		# (a lower and faster or a higher and slower orbit that is flown N times, the slider chooses between the revolutions).
		var phasing := plan_rendezvous(host_id, moon_id, segment, t_start)
		if phasing.has("error"):
			TransferSolver._log("ship rendezvous in the same orbit failed: %s" % str(phasing["error"]))
		else:
			phasing["via_moon_orbit"] = setup["moon_orbit"]
		return phasing
	var ship_target := GameState.is_ship_target(moon_id)
	if origin_id == host_id and not ship_target:
		# (0.3.33) A ship in a circular orbit round the planet: one transfer, timed so that it arrives at the moon's place (no phasing stage).
		# (0.4.11) Not for a target ship: its orbit is close, so the timed transfer waits days for the right geometry (0.02 to 1.2 km/s and no real choice
		# of time found in the 0.4.10 tests); the transfer into its orbit and the phasing there take hours and a few m/s.
		var direct := plan_rendezvous_direct(host_id, moon_id, segment, t_start, r_s, setup["moon_orbit"])
		if not direct.has("error"):
			return direct
		TransferSolver._log("direct rendezvous not possible (%s): transfer and phasing" % str(direct["error"]))
	AeroBraking.reserve_kms = float(setup["reserve"])
	var stage1: Dictionary = {"fallback": true}
	if origin_id == host_id:
		stage1 = plan_parked_here(host_id, segment, t_start, host_orbit)
	elif TransferSolver.supported(origin_id, host_id):
		var rp_t := r_s
		var ra_t := float(setup["ra_t"]) if elliptical else r_s + OrbitControl.EPS
		stage1 = AeroBraking.plan_with_aero(host_id, func(aim_rp: float, _reference_dv: float) -> Dictionary:
			TransferSolver.aero_orbit_rp = rp_t
			return TransferSolver.plan(origin_id, segment, host_id, t_start, host_orbit, aim_rp if aim_rp > 0.0 else rp_t, ra_t))
	elif parked_ok(origin_id, host_id):
		stage1 = AeroBraking.plan_with_aero(host_id, func(_aim_rp: float, _reference_dv: float) -> Dictionary:
			return plan_parked(host_id, t_start, host_orbit))
	AeroBraking.reserve_kms = 0.0
	if stage1.has("error") or stage1.has("fallback"):
		if ship_target and origin_id == host_id and not elliptical:
			TransferSolver._log("transfer and phasing to the ship failed (%s): the direct transfer instead" % str(stage1.get("error", "fallback")))
			var direct_ship := plan_rendezvous_direct(host_id, moon_id, segment, t_start, r_s, setup["moon_orbit"])
			if not direct_ship.has("error"):
				return direct_ship
		return stage1
	_add_via_fields(stage1, moon_id, setup)
	return stage1


## (0.3.33) The course to Phobos or Deimos for a ship IN FLIGHT: stage 1 is the new course to the planet into the circular rendezvous orbit
## (FlightPlanner.plan with that orbit, aerobraking where it applies), stage 2 the phasing, as for a ship in a parking orbit.
static func plan_rendezvous_inflight(moon_id: String, t_burn: float, target_orbit: Dictionary) -> Dictionary:
	var setup := _rendezvous_setup(moon_id, target_orbit)
	if setup.has("error"):
		return setup
	var host_id := str(setup["host_id"])
	var host_orbit: Dictionary = setup["host_orbit"]
	AeroBraking.reserve_kms = float(setup["reserve"])
	var stage1 := AeroBraking.plan_with_aero(host_id, func(_aim_rp: float, _reference_dv: float) -> Dictionary:
		return plan(host_id, t_burn, host_orbit))
	AeroBraking.reserve_kms = 0.0
	if stage1.has("error") or stage1.has("fallback"):
		return stage1
	_add_via_fields(stage1, moon_id, setup)
	return stage1


## (0.3.33) A ship in a circular orbit round the planet (radius r0, direction of the moon) goes to the circular rendezvous orbit (radius r_s)
## on one transfer ellipse (Hohmann): the burn time is searched so that the half revolution ends where the moon is (the ship at the
## burn point plus half a turn); the second burn circularises there. The search runs over about the synodic period of the ship and the
## moon (at most 40 revolutions of the ship). Returns an orbit change of the game's format (with `rendezvous_id`) or {"error": text}.
static func plan_rendezvous_direct(host_id: String, moon_id: String, segment: Dictionary, t_start: float, r_s: float, moon_orbit: Dictionary) -> Dictionary:
	var host: Dictionary = GameState.bodies[host_id]
	var moon: Dictionary = GameState.bodies[moon_id]
	var gm := float(host["gm_km3_s2"])
	var radius := float(host["radius_km"])
	var r0 := float(segment["semi_major_axis_km"])
	var e := float(segment["eccentricity"])
	if not OrbitControl.is_circular(r0 * (1.0 - e), r0 * (1.0 + e)):
		return {"error": "the orbit is not circular"}
	var way := Kepler.direction(segment)
	var moon_segment: Dictionary = (moon["orbit_segments"] as Array)[0]
	if way != (1 if float(moon_segment["mean_motion_deg_per_day"]) > 0.0 else -1):
		return {"error": "the ship runs against the moon"}
	if absf(r0 - r_s) < 1.0:
		return {"error": "the ship is already in the rendezvous orbit"}
	var up := r_s > r0
	var n_ship := deg_to_rad(absf(float(segment["mean_motion_deg_per_day"])))
	var n_moon := deg_to_rad(absf(float(moon_segment["mean_motion_deg_per_day"])))
	var rate := absf(n_ship - n_moon)
	var horizon := 40.0 * TAU / n_ship
	if rate > 1.0e-9:
		horizon = minf(horizon, 1.1 * TAU / rate)
	var t_first := t_start + GameState.half_turn_days() + GameState.BURN_MARGIN_S / Trajectory.DAY_S
	var min_peri := _phase_min_periapsis(host)
	# (0.3.103) The choice between time and fuel: the transfer ellipse is tangent at the burn point and reaches the circular orbit of the moon at
	# its other side (factor 1: the Hohmann transfer, the cheapest) or beyond it (a larger factor: a faster flight, a bigger burn at the end).
	# For each ellipse the burn time is searched at which the ship arrives at the moon's place; the options go to the slider.
	var all_options: Array = []
	for factor in DIRECT_FACTORS:
		var r_other := r_s * float(factor) if up else r_s / float(factor)
		if not up and r_other < min_peri:
			continue
		var conic := _direct_conic(gm, r0, r_other, r_s, up)
		var t_found := _direct_meeting(segment, moon_id, way, float(conic["tof"]), float(conic["sweep"]), t_first, horizon)
		if t_found < 0.0:
			continue
		var candidate := conic.duplicate()
		candidate["t1"] = t_found
		candidate["factor"] = float(factor)
		all_options.append({"dv": float(conic["dv1"]) + float(conic["dv2"]), "days": t_found + float(conic["tof"]) - t_start, "way": candidate})
	if all_options.is_empty():
		return {"error": "no time was found at which the transfer meets the moon"}
	var chosen := PlanOptions.choose(all_options, GameState.dv_left_kms())
	var pick: Dictionary = chosen["way"]
	var tradeoff: Dictionary = PlanOptions.last.duplicate(true)
	TransferSolver._log("direct rendezvous: %d ways (burns and days): %s; chosen factor %.2f" % [all_options.size(), str(tradeoff.get("front", [])), float(pick["factor"])])
	var t1 := float(pick["t1"])
	var tof := float(pick["tof"])
	var sweep := float(pick["sweep"])
	var t2 := t1 + tof
	var theta1 := Kepler.position_at(segment, t1).angle()
	var dv1 := float(pick["dv1"])
	var dv2 := float(pick["dv2"])
	var a_t := 0.5 * (float(pick["rp"]) + float(pick["ra"]))
	var axis_deg := rad_to_deg(theta1) + (0.0 if up else 180.0)   # (up: the burn is at the periapsis of the transfer ellipse, down: at its apoapsis)
	var middle := AeroBraking._ellipse(gm, float(pick["rp"]), float(pick["ra"]), t1, axis_deg, 0.0 if up else 180.0, way)
	var theta2 := theta1 + float(way) * sweep
	var orbit := {"rp_alt_km": r_s - radius, "ra_alt_km": r_s - radius + OrbitControl.EPS, "offset_deg": 0.0, "dir": way}
	var plan := {
		"origin_id": host_id,
		"target_id": host_id,
		"target_name": moon["name"],
		"frame": host_id,
		"t_dep": t1,
		"t_arr": t2,
		"flight_days": tof,
		"dv_departure": dv1,
		"dv_arrival": dv2,
		"transfer_segment": middle,
		"committed": false,
		"departure_done": false,
		"arrival_seen": false,
		"target_orbit": orbit,
		"rp_t": r_s,
		"ra_t": r_s + OrbitControl.EPS,
		"offset_deg": 0.0,
		"dv_circularize": 0.0,
		"arrival_energy": -gm / (2.0 * a_t),
		"capture_phase_deg": rad_to_deg(theta2),
		"capture_anomaly": 0.0,
		"gm_target": gm,
		"dv_capture": dv2,
		"orbit_change": true,
		"orbit_dir": way,
		"origin_dir": way,
		"rendezvous_id": moon_id,
		"via_moon_orbit": moon_orbit,   # (the orbit control shows the moon's orbit: its altitude is the offset of the rendezvous point)
		"burn_note": "Rendezvous with %s on one transfer: burn in %s (%.0f m/s), arrival %s later at the moon's place, second burn %.0f m/s into the circular orbit %s." % [
				str(moon["name"]), OrbitSolver._span_text(t1 - GameState.time_jd), dv1 * 1000.0, OrbitSolver._span_text(tof), dv2 * 1000.0,
				"above" if up else "below"],
	}
	if not tradeoff.is_empty():
		plan["tradeoff"] = tradeoff
	plan["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	OrbitSolver.add_flight_legs(plan)
	AeroBraking._use_propulsive_capture(plan)
	(plan["capture_legs"] as Array)[0]["t_start"] = t2
	return plan


const DIRECT_FACTORS := [1.0, 1.05, 1.1, 1.2, 1.35, 1.5, 1.75, 2.0, 2.5, 3.0]   # (0.3.103) the other apsis of a direct transfer as a multiple of (up) or a divisor of (down) the radius of the rendezvous orbit


## (0.3.103) The true anomaly nu (radians) as a mean anomaly, on an ellipse of eccentricity e.
static func _mean_anomaly_of(e: float, nu: float) -> float:
	var big_e := 2.0 * atan2(sqrt(1.0 - e) * sin(0.5 * nu), sqrt(1.0 + e) * cos(0.5 * nu))
	return big_e - e * sin(big_e)


## (0.3.103) A transfer ellipse from the circular orbit of radius r0 (tangent there: its periapsis when the ship goes up, its apoapsis when it goes down),
## whose other apsis is at r_other, to the circular orbit of radius r_s: the burn dv1 at the start, the flight time tof (days), the angle sweep (radians)
## that the ship flies, and the burn dv2 at the end that turns the arrival velocity (it has a radial part unless the arrival is at the apsis) into the
## circular velocity. Returns {dv1, dv2, tof, sweep, rp, ra}.
static func _direct_conic(gm: float, r0: float, r_other: float, r_s: float, up: bool) -> Dictionary:
	var rp := minf(r0, r_other)
	var ra := maxf(r0, r_other)
	var a := 0.5 * (rp + ra)
	var e := (ra - rp) / (ra + rp)
	var p := a * (1.0 - e * e)
	var cos_nu := -1.0
	if e > 1.0e-9:
		cos_nu = clampf((p / r_s - 1.0) / e, -1.0, 1.0)
	var nu_s := acos(cos_nu)
	var nu_dep := 0.0 if up else PI
	var nu_arr := nu_s if up else TAU - nu_s
	var m_dep := wrapf(_mean_anomaly_of(e, nu_dep), 0.0, TAU)
	var m_arr := wrapf(_mean_anomaly_of(e, nu_arr), 0.0, TAU)
	var tof := wrapf(m_arr - m_dep, 0.0, TAU) / sqrt(gm / (a * a * a)) / Trajectory.DAY_S
	var h := sqrt(gm * p)
	var v_t := h / r_s
	var v_r := sqrt(maxf(gm * (2.0 / r_s - 1.0 / a) - v_t * v_t, 0.0))
	var dv1 := absf(sqrt(gm * (2.0 / r0 - 1.0 / a)) - sqrt(gm / r0))
	var dv2 := sqrt(v_r * v_r + (sqrt(gm / r_s) - v_t) * (sqrt(gm / r_s) - v_t))
	return {"dv1": dv1, "dv2": dv2, "tof": tof, "sweep": nu_arr - nu_dep, "rp": rp, "ra": ra}


## (0.3.103) The first burn time t (from t_first, over the horizon) at which a ship that flies `sweep` radians in the direction `way` in `tof` days
## arrives at the moon's place; -1 if there is none. The search steps along the time and then halves the interval where the gap changes sign.
static func _direct_meeting(segment: Dictionary, moon_id: String, way: int, tof: float, sweep: float, t_first: float, horizon: float) -> float:
	var samples := 480
	var step := horizon / float(samples)
	var f_prev := 0.0
	var t_prev := t_first
	for k in samples + 1:
		var t := t_first + step * float(k)
		var f := _direct_gap(segment, moon_id, way, tof, sweep, t)
		if k > 0 and absf(f) + absf(f_prev) < PI and (f_prev <= 0.0) != (f <= 0.0):
			var lo := t_prev
			var hi := t
			var f_lo := f_prev
			for _i in 40:
				var mid := 0.5 * (lo + hi)
				var f_mid := _direct_gap(segment, moon_id, way, tof, sweep, mid)
				if (f_lo <= 0.0) == (f_mid <= 0.0):
					lo = mid
					f_lo = f_mid
				else:
					hi = mid
			return 0.5 * (lo + hi)
		f_prev = f
		t_prev = t
	return -1.0


## The angle (radians, -PI to PI) by which the moon is ahead of the point where a ship that burns at t ends its flight of `tof` days (it flies `sweep`
## radians in the direction of travel): zero when the transfer meets the moon.
static func _direct_gap(segment: Dictionary, moon_id: String, way: int, tof: float, sweep: float, t: float) -> float:
	var theta_end := Kepler.position_at(segment, t).angle() + float(way) * sweep
	var theta_moon := GameState.body_rel(moon_id, t + tof).angle()
	return wrapf(float(way) * (theta_moon - theta_end), -PI, PI)


# ---------------------------------------------------------------- from a parking orbit (0.3.29)
## (0.3.31) The orbital period (days) of a planet; the Moon counts as Earth (its orbit round the Sun); 0 for anything else (the Sun).
static func _sun_period_days(id: String) -> float:
	var key := "earth" if id == "moon" else id
	if not PLANETS.has(key):
		return 0.0
	var segments: Array = GameState.bodies[key]["orbit_segments"]
	return 360.0 / absf(float(segments[0]["mean_motion_deg_per_day"]))


## (0.3.31) The longest flight time searched between two spaces: 1.5 times the period of the faster body of the two (Jon's rule: Mars to
## Earth 1.5 Earth years, Mars to Ceres 1.5 Mars years); an origin that is not a planet (the Sun's space) counts only the target.
## `floor_days` keeps the window of the tested Earth-Mars routes where the rule gives less.
static func tof_max_days(origin_id: String, target_id: String, floor_days: float) -> float:
	var shortest := INF
	for id in [origin_id, target_id]:
		var period := _sun_period_days(str(id))
		if period > 0.0:
			shortest = minf(shortest, period)
	if is_inf(shortest):
		return floor_days
	return maxf(floor_days, 1.5 * shortest)


## (0.3.31) The span of departure times searched for a ship in a parking orbit: PARKED_WINDOW_DAYS or, where it is longer, a bit more than the
## synodic period of the two planets (Mars to Ceres: about 1170 days).
static func departure_window_days(origin_id: String, target_id: String) -> float:
	var p1 := _sun_period_days(origin_id)
	var p2 := _sun_period_days(target_id)
	if p1 <= 0.0 or p2 <= 0.0 or absf(p1 - p2) < 1.0:
		return PARKED_WINDOW_DAYS
	return maxf(PARKED_WINDOW_DAYS, 1.05 / absf(1.0 / p1 - 1.0 / p2))


## True for the routes from a parking orbit that this planner makes (not the pairs TransferSolver.plan makes itself): from a planet to the
## Moon (Mars to Moon) and from the Moon to the other planet (Moon to Mars). The ship waits in its orbit for the launch window.
static func parked_ok(origin_id: String, target_id: String) -> bool:
	if TransferSolver.supported(origin_id, target_id):
		return false
	var kind := case_for(origin_id, target_id)
	return kind == "sibling" or kind == "moon_out"


## (0.3.30) True for an orbit change round the body the ship is parked at (the target is the body itself): planned from the state of the
## ship by OrbitSolver, in place of MissionPlanner._plan_orbit_change.
static func parked_here_ok(origin_id: String, target_id: String) -> bool:
	return origin_id == target_id


## (0.3.43) Whether aerobraking can apply to a new orbit (target_orbit: rp_alt_km, ra_alt_km, dir) round the body the ship is parked at (segment):
## the same test as in plan_parked_here (a lower apoapsis, no raising first, a periapsis that can be lowered into the atmosphere), without
## any calculation, so the planner can grey the aerobraking controls out as soon as it opens.
static func parked_aero_possible(body_id: String, segment: Dictionary, target_orbit: Dictionary) -> bool:
	var body: Dictionary = GameState.bodies[body_id]
	if not (body.get("atmosphere") is Dictionary):
		return false
	var radius := float(body["radius_km"])
	var a := float(segment["semi_major_axis_km"])
	var e := float(segment["eccentricity"])
	var rp := a * (1.0 - e)
	var ra := a * (1.0 + e)
	var old_dir := Kepler.direction(segment)
	var new_dir := -1 if int(target_orbit.get("dir", old_dir)) < 0 else 1
	var pair := OrbitControl.normalise(float(target_orbit["rp_alt_km"]), float(target_orbit["ra_alt_km"]), "rp")
	var rp_t := radius + pair.x
	var ra_t := radius + pair.y
	var raise_first := ra < rp_t or (new_dir != old_dir and ra_t > ra + 1.0)
	if ra_t >= ra * 0.995 or raise_first:
		return false
	var atmosphere: Dictionary = body["atmosphere"]
	var h_mid := 0.5 * (float(atmosphere["min_periapsis_altitude_km"]) + AeroBraking.interface_altitude_km(atmosphere) - 1.0)
	return radius + h_mid < rp


## (0.3.30) The orbit change at the body the ship is parked at, not before t_start: the target orbit is the stored one (the present orbit
## where nothing is set). OrbitSolver tries a burn at every time of one revolution (one burn or two, the cheapest); the plan is that of an
## orbit change that waits for its burn (no "midflight"). Where the apoapsis is lowered in an atmosphere, the aerobraking variant of
## AeroBraking.orbit_aero_variant (a burn at the apoapsis that lowers the periapsis into the atmosphere) is added, as before.
static func plan_parked_here(body_id: String, segment: Dictionary, t_start: float, target_orbit: Dictionary) -> Dictionary:
	if flyby_mode:
		# (0.3.88) Fly-by planning (also on an open course that is kept as an orbit leg).
		var shown_flyby: Dictionary = GameState.target_orbits.get(body_id, default_target_orbit(body_id))
		var flyby := OrbitSolver.flyby_plan(body_id, segment, t_start, flyby_altitude_km, shown_flyby)
		if not flyby.has("error"):
			flyby["midflight"] = false
			flyby["aero_skip"] = true
		return flyby
	if rescue_mode:
		# (0.3.50) A ship on a decaying orbit: one burn that lifts the periapsis out of the atmosphere (the orbit it leaves is free).
		var shown: Dictionary = GameState.target_orbits.get(body_id, default_target_orbit(body_id))
		var rescue := OrbitSolver.rescue_plan(body_id, segment, t_start, shown)
		if not rescue.has("error"):
			rescue["midflight"] = false
		return rescue
	var body: Dictionary = GameState.bodies[body_id]
	var radius := float(body["radius_km"])
	var gm := float(body["gm_km3_s2"])
	var old_dir := Kepler.direction(segment)
	var a := float(segment["semi_major_axis_km"])
	var e := float(segment["eccentricity"])
	var rp := a * (1.0 - e)
	var ra := a * (1.0 + e)
	var orbit := {"rp_alt_km": rp - radius, "ra_alt_km": ra - radius, "offset_deg": 0.0, "dir": old_dir}
	orbit.merge(target_orbit, true)
	var new_dir := -1 if int(orbit.get("dir", 1)) < 0 else 1
	orbit["dir"] = new_dir
	var pair := OrbitControl.normalise(float(orbit["rp_alt_km"]), float(orbit["ra_alt_km"]), "rp")
	orbit["rp_alt_km"] = pair.x
	orbit["ra_alt_km"] = pair.y
	var rp_t := radius + pair.x
	var ra_t := radius + pair.y
	var plan := OrbitSolver.plan(body_id, t_start, orbit, rp_t, ra_t, {"segment": segment})
	if plan.has("error"):
		return plan
	plan["midflight"] = false
	plan.erase("burn_note")
	var circular := OrbitControl.is_circular(rp, ra)
	var flip := new_dir != old_dir
	var raise_first := ra < rp_t or (flip and ra_t > ra + 1.0)
	var atmosphere = body.get("atmosphere")
	if atmosphere is Dictionary and ra_t < ra * 0.995 and not raise_first:
		var h_mid := 0.5 * (float(atmosphere["min_periapsis_altitude_km"]) + AeroBraking.interface_altitude_km(atmosphere) - 1.0)
		if radius + h_mid < rp:
			# The burn is at the apoapsis (the next one the ship reaches; anywhere on a circular orbit).
			var t_burn := t_start
			var axis := float(segment["argument_of_periapsis_deg"])
			var motion_abs := absf(float(segment["mean_motion_deg_per_day"]))
			if not circular:
				var anomaly := float(segment["mean_anomaly_deg"]) + float(segment["mean_motion_deg_per_day"]) * (t_start - float(segment["epoch_jd"]))
				t_burn = t_start + fposmod(float(old_dir) * (180.0 - anomaly), 360.0) / motion_abs
			else:
				axis = rad_to_deg(Kepler.position_at(segment, t_burn).angle()) - 180.0
			var inputs := {"gm": gm, "radius": radius, "rp": rp, "ra": ra, "rp_t": rp_t, "ra_t": ra_t,
					"t_burn": t_burn, "axis": axis, "old_dir": old_dir, "new_dir": new_dir}
			var keep := {}
			for key in AeroBraking.VARIANT_KEYS:
				keep[key] = plan[key].duplicate(true) if plan[key] is Dictionary else plan[key]
			plan["orbit_variants"] = {"propulsive": keep, "aero": AeroBraking.orbit_aero_variant(inputs, h_mid), "aero_inputs": inputs}
			AeroBraking.setup_plan(plan)
			# (0.3.39) A new orbit at the body the ship is already at: aerobraking is not suggested by itself (only when the ship comes
			# from elsewhere); the mode "auto" leaves it off, and the player can switch it on.
			var aero_plan: Dictionary = plan["aero"]
			if str(AeroBraking.request.get("mode", "auto")) in ["auto", "off"] and bool(aero_plan["available"]) and bool(aero_plan["enabled"]):
				AeroBraking.apply(plan, false, int(aero_plan["n"]), float(aero_plan["h_km"]), true)
				plan["aero"]["message"] = "Aerobraking is off for a new orbit round the body the ship is at. You can switch it on."
	return plan


## The cheapest estimate (departure + capture, km/s) of a flight that leaves the parking orbit at t_dep, over the flight times tofs; -1 when
## there is none. The escape from a lunar orbit is estimated as from a circular orbit of Earth at the distance of the Moon (the exact
## escape is worked out afterwards by the plan itself; here only the ranking of the departure times matters).
static func _parked_cost(origin: String, t_dep: float, target_id: String, rp_t: float, tofs: Array) -> float:
	var state := Trajectory.ship_state(t_dep)
	if str(state["frame"]) != origin:
		return -1.0
	var cost_origin := origin
	var rb: Array = Trajectory.rel_xy("sun", origin, t_dep)
	var vb: Array = Trajectory.vel_xy("sun", origin, t_dep)
	var r1: Array = Trajectory._add(rb, state["r"])
	var v1: Array = Trajectory._add(vb, state["v"])
	var rn_o := Trajectory._len(state["r"])
	var speed_o := Trajectory._len(state["v"])
	var v_origin: Array = vb
	if origin == "moon":
		cost_origin = "earth"
		var rm: Array = Trajectory.rel_xy("earth", "moon", t_dep)
		var vm: Array = Trajectory.vel_xy("earth", "moon", t_dep)
		v_origin = Trajectory.vel_xy("sun", "earth", t_dep)
		r1 = Trajectory._add(Trajectory.rel_xy("sun", "earth", t_dep), rm)
		v1 = Trajectory._add(v_origin, vm)
		rn_o = Trajectory._len(rm)
		speed_o = Trajectory._len(vm)
	var best := -1.0
	for tof: float in tofs:
		var c := _arc_cost("sun", r1, v1, cost_origin, rn_o, speed_o, v_origin, target_id, t_dep, tof, rp_t)
		if c >= 0.0 and (best < 0.0 or c < best):
			best = c
	return best


## (0.3.29) A plan from a parking orbit (the ship waits for the launch window): the departure times over PARKED_WINDOW_DAYS are ranked by
## the estimate of the cheapest flight, the best one is refined, and the plan of a ship in the space of its body (plan(), the case
## "sibling" or "moon_out") is made for it: the burn is the cheapest within one orbit from that time. Returns a plan, {"error": text} or
## {"fallback": true}.
static func plan_parked(target_id: String, t_start: float, target_orbit: Dictionary) -> Dictionary:
	TransferSolver._t_begin_ms = Time.get_ticks_msec()
	var state0 := Trajectory.ship_state(t_start)
	var origin := str(state0["frame"])
	if not TARGETS.has(target_id) or not parked_ok(origin, target_id):
		return {"fallback": true}
	var target: Dictionary = GameState.bodies[target_id]
	var orbit := default_target_orbit(target_id)
	orbit.merge(target_orbit, true)
	var rp_t := float(target["radius_km"]) + float(orbit["rp_alt_km"])
	var tofs: Array = []
	var tof_max := tof_max_days(origin, target_id, PARKED_TOF_MAX_DAYS)
	for i in PARKED_TOF_SAMPLES + 1:
		tofs.append(PARKED_TOF_MIN_DAYS * pow(tof_max / PARKED_TOF_MIN_DAYS, float(i) / float(PARKED_TOF_SAMPLES)))
	TransferSolver._log("plan from the parking orbit round %s to %s from t=%.3f" % [origin, target_id, t_start])
	var step := departure_window_days(origin, target_id) / float(PARKED_DEP_SAMPLES)
	var grid: Array = []
	for k in PARKED_DEP_SAMPLES + 1:
		var t := t_start + step * float(k)
		var c := _parked_cost(origin, t, target_id, rp_t, tofs)
		if c >= 0.0:
			grid.append([c, t])
	if grid.is_empty():
		return {"error": "No transfer to %s was found." % str(target["name"])}
	grid.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var tried: Array = []
	var last_error := "No transfer to %s was found." % str(target["name"])
	for entry: Array in grid:
		var t_guess := float(entry[1])
		var distinct := true
		for other: float in tried:
			if absf(t_guess - other) < 2.0 * step:
				distinct = false
				break
		if not distinct:
			continue
		tried.append(t_guess)
		# the departure time is refined within one step on either side of the grid point
		var best_t := t_guess
		var best_cost := float(entry[0])
		var t_lo := maxf(t_start, t_guess - step)
		for k in 17:
			var t2 := t_lo + (t_guess + step - t_lo) * float(k) / 16.0
			var c2 := _parked_cost(origin, t2, target_id, rp_t, tofs)
			if c2 >= 0.0 and c2 < best_cost:
				best_cost = c2
				best_t = t2
		TransferSolver._log("departure search: best estimate %.4f km/s at t=%.3f" % [best_cost, best_t])
		var result := plan(target_id, best_t, target_orbit, true)
		if not result.has("error") and not result.has("fallback"):
			return result
		last_error = str(result.get("error", last_error))
		if tried.size() >= PARKED_TRIES:
			break
	return {"error": last_error}


static func _cost(result: Dictionary) -> float:
	return float(result["dv_departure"]) + float(result["dv_arrival"])


# ---------------------------------------------------------------- the space of the target
static func _plan_here(state: Dictionary, target_id: String, orbit: Dictionary, aim_rp: float, rp_t: float, ra_t: float, sgn: float) -> Dictionary:
	if TransferSolver.aero_aim_rp > 0.0:
		# (0.3.98) The second calculation of a plan with aerobraking: the periapsis is aimed at the radius of the passes (aim_rp) and the ship stays on the arrival
		# hyperbola or ellipse (TransferSolver._assemble does not add the capture burn).
		return _aim_and_capture(state, target_id, orbit, aim_rp, rp_t, ra_t, sgn)
	var change := OrbitSolver.plan_from_state(state, orbit, rp_t, ra_t)
	var mu := Trajectory.gm_of(target_id)
	var el := Trajectory.elements(state["r"], state["v"], mu)
	var moving_in: bool = Trajectory._dot(state["r"], state["v"]) < 0.0
	var has_atmosphere: bool = GameState.bodies[target_id].get("atmosphere") is Dictionary
	# (0.3.98) On the way in on an open course as before; on a closed orbit that is moving in only where the body has an atmosphere (aerobraking
	# is then possible: aim the periapsis at the atmosphere, and the cheaper of the two plans is kept as before).
	var inbound := moving_in and (is_inf(float(el["period"])) or has_atmosphere)
	if not inbound:
		TransferSolver._log("orbit change from the state: %s" % ("failed (%s)" % str(change["error"]) if change.has("error") else "%.4f km/s" % _cost(change)))
		return change
	# On the way in: a small burn that aims the periapsis, and the capture burn there.
	var aimed := _aim_and_capture(state, target_id, orbit, rp_t, rp_t, ra_t, sgn)
	TransferSolver._log("aim and capture: %s; orbit change: %s" % [
			("failed (%s)" % str(aimed["error"])) if aimed.has("error") else "%.4f km/s" % _cost(aimed),
			("failed (%s)" % str(change["error"])) if change.has("error") else "%.4f km/s" % _cost(change)])
	if aimed.has("error"):
		return change
	if change.has("error") or _cost(aimed) < _cost(change) - 0.001:   # (0.3.98: 1 m/s margin, so that noise does not turn an orbit change into a wait for the periapsis)
		return aimed
	return change


static func _aim_and_capture(state: Dictionary, target_id: String, orbit: Dictionary, aim_rp: float, rp_t: float, ra_t: float, sgn: float) -> Dictionary:
	var peri := TransferSolver._peri_info([{"frame": target_id, "t0": float(state["t"]), "r0": state["r"], "v0": state["v"]}], target_id)
	if peri.is_empty():
		return {"error": "no periapsis ahead"}
	var end_jd := float(peri["t"]) + PERI_END_MARGIN_DAYS
	var solved := TransferSolver._newton(state, [0.0, 0.0], target_id, aim_rp, end_jd)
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
		candidates = _tof_candidates("sun", r1, v1, "sun", 0.0, 0.0, [0.0, 0.0], target_id, t0, SUN_TOF_MIN_DAYS, tof_max_days("sun", target_id, SUN_TOF_MAX_DAYS), rp_t)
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
			if TransferSolver.aero_aim_rp <= 0.0 and not TransferSolver.capture_at_apoapsis:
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
		candidates = _tof_candidates("sun", r1, v1, origin, rn_o, speed_o, vb, target_id, t0, SIB_TOF_MIN_DAYS, tof_max_days(origin, target_id, SIB_TOF_MAX_DAYS), rp_t)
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
			if TransferSolver.aero_aim_rp <= 0.0 and not TransferSolver.capture_at_apoapsis:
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
static func _moon_vinf(vinf_e: Array, t: float, n := 360) -> Array:
	var mu := Trajectory.gm_of("earth")
	var rm: Array = Trajectory.rel_xy("earth", "moon", t)
	var vm: Array = Trajectory.vel_xy("earth", "moon", t)
	var sp := sqrt(Trajectory._dot(vinf_e, vinf_e) + 2.0 * mu / Trajectory._len(rm))
	var wanted := TransferSolver._unit(vinf_e)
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
		TransferSolver.aim_sense = sgn   # (0.3.100) the course passes Earth on the side of the wanted orbit
		var solved := TransferSolver._newton(burn_state, escape["dv"], target_id, rp_t, end_jd)
		TransferSolver.aim_sense = 0.0
		if solved.is_empty():
			continue
		var ctx := {"origin": origin, "target": target_id, "frame": target_id, "up": true, "sibling": false, "orbit": orbit, "rp_t": rp_t, "ra_t": ra_t,
				"sgn": sgn, "origin_dir": origin_dir, "mu_t": mu_f}
		var assembled := TransferSolver._assemble(ctx, burn_state, solved, {})
		if not assembled.has("error"):
			return assembled
		last_error = str(assembled["error"])
	return {"error": last_error}
