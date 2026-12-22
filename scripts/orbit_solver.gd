class_name OrbitSolver
extends RefCounted
## Version 0.3.3 (step 4 of the build order of Prototype 3, B-065): a new orbit round the body the ship is flying round, planned
## from the STATE of the ship (position and velocity), not from the apsides of its orbit. The ship may burn at any time within one
## revolution: the solver tries one burn at every time and two burns (a tangential burn that puts the other apsis at a radius
## between the periapsis and the apoapsis of the target orbit, and the burn there), and takes the cheapest. Ported from the
## Python prototype (solver_proto/solver.py: burn_to_orbit, plan_orbit); the second burn is worked out directly (it is at the
## opposite apsis of the first ellipse), so no propagation is needed for it. All vectors are 64-bit [x, y] Arrays.
## (0.3.45) The axis of the target orbit is part of the search. A burn sequence that ends on an orbit with the wrong axis needs a radial burn
## afterwards (AeroBraking.axis_turn_dv), so every candidate is scored as its burns plus that turn, and three families of candidates that end
## on the right axis are tried besides the scan: one burn at a point where the present orbit crosses the target orbit, a tangential burn at the
## angle that puts the other apsis opposite a point of the target orbit (then the burn there), and a circularising burn at an apsis of the
## present orbit followed, after a wait, by one burn where the circle meets the target orbit (an apoapsis that is already at the right
## height but in the wrong place costs almost nothing). Checked against a Python mirror of the search (orbit_proto.py, kept with the session files, not in the project).
## The result is a plan in the format of the game (the same fields as MissionPlanner._plan_orbit_change): the first burn is the
## departure, the second the arrival (the "capture"), and the legs are the middle ellipse and the target orbit.

const TIME_SAMPLES := 180      # burn times tried in one revolution
const RADIUS_SAMPLES := 24     # radii of the other apsis of the two-burn solution
const REFINE_SAMPLES := 24     # burn times tried again round the best one
const TIE_KMS := 1.0e-3          # (0.3.58) a way must be cheaper than the best by more than this (1 m/s) to replace it: the earliest of equal ways stays
const MAX_HORIZON_DAYS := 40.0
const OPEN_HORIZON_DAYS := 2.0     # (0.3.19) on an open course the burn times are scanned this far ahead
const EXACT_ROOT_STEPS := 40       # (0.3.45) bisection steps when a burn time is worked out exactly (a crossing, an angle, an apsis)


static func _rot90(v: Array) -> Array:
	return [-float(v[1]), float(v[0])]


static func _scale(v: Array, k: float) -> Array:
	return [float(v[0]) * k, float(v[1]) * k]


## The angle (radians) of the periapsis of the orbit through the position r with the velocity v (the direction of the eccentricity vector).
static func periapsis_angle(r: Array, v: Array, mu: float) -> float:
	var rn := Trajectory._len(r)
	var v2 := Trajectory._dot(v, v)
	var rv := Trajectory._dot(r, v)
	var ex := ((v2 - mu / rn) * float(r[0]) - rv * float(v[0])) / mu
	var ey := ((v2 - mu / rn) * float(r[1]) - rv * float(v[1])) / mu
	if sqrt(ex * ex + ey * ey) < 1e-9:
		return atan2(float(r[1]), float(r[0]))
	return atan2(ey, ex)


## (0.3.45) The delta v (km/s) of the radial burn that turns the axis of the orbit (rp, ra) from axis_rad to target_rad (the same formula as
## AeroBraking.axis_turn_dv). 0 where target_rad is NAN (a circular target has no axis).
static func turn_cost(mu: float, rp: float, ra: float, axis_rad: float, target_rad: float) -> float:
	if is_nan(target_rad):
		return 0.0
	var e := (ra - rp) / (ra + rp)
	var p := 2.0 * rp * ra / (rp + ra)
	var gap := absf(wrapf(axis_rad - target_rad, -PI, PI))
	return 2.0 * e * sqrt(mu / p) * absf(sin(gap * 0.5))


## One burn at the position r (velocity v_old) into an orbit with periapsis rp and apoapsis ra, counter-clockwise (sgn = 1) or clockwise (-1).
## Needs rp <= |r| <= ra. The angle of the periapsis follows from the flight path angle: of the two choices the cheaper is taken, and where
## target_axis (radians) is given the cheaper of burn plus the turn of the axis (0.3.45; NAN: the axis is free, as before).
## Returns {"dv": [x, y], "v_new": [x, y], "score": km/s} or {}.
static func burn_to_orbit(r: Array, v_old: Array, mu: float, rp: float, ra: float, sgn: float, target_axis: float = NAN) -> Dictionary:
	var rn := Trajectory._len(r)
	var tol := 1e-3 * rp
	if rn < rp - tol or rn > ra + tol:
		return {}
	var a_t := 0.5 * (rp + ra)
	var p_t := 2.0 * rp * ra / (rp + ra)
	var vt := sqrt(maxf(mu * (2.0 / rn - 1.0 / a_t), 0.0))
	if vt <= 0.0:
		return {}
	var cg := minf(1.0, sqrt(mu * p_t) / (rn * vt))
	var sg := sqrt(maxf(0.0, 1.0 - cg * cg))
	var radial := _scale(r, 1.0 / rn)
	var tangent := _scale(_rot90(radial), sgn)
	var best := {}
	var best_score := INF
	for side in [1.0, -1.0]:
		var v_new: Array = Trajectory._add(_scale(tangent, vt * cg), _scale(radial, float(side) * vt * sg))
		var dv: Array = Trajectory._sub(v_new, v_old)
		var score := Trajectory._len(dv)
		if not is_nan(target_axis):
			score += turn_cost(mu, rp, ra, periapsis_angle(r, v_new, mu), target_axis)
		if score < best_score:
			best_score = score
			best = {"dv": dv, "v_new": v_new, "score": score}
	return best


## The cheapest way to the orbit (rp, ra) from the state (r0, v0 at jd0) with a burn between jd0 and jd0 + horizon_days (in steps of
## `samples` from jd_from to jd_to). Returns {} or {"cost", "kind" ("one burn" or "two burns"), "t1", "r1", "v1" (before burn 1),
## "v1_after", and for two burns "t2", "r2", "v2" (before burn 2) }.
static func _scan(frame: String, state: Dictionary, mu: float, rp: float, ra: float, sgn: float, jd_from: float, jd_to: float, samples: int, target_axis: float = NAN, collect: Array = []) -> Dictionary:
	var best := {}
	var best_cost := INF
	var radius := Trajectory.radius_of(frame)
	var soi_limit := 0.9 * Trajectory.soi_of(frame)   # (INF for the Sun)
	# (0.3.83) The first burn must not push the ship deeper into the atmosphere (see _burn_pushes_into_atmosphere); not checked when the target orbit
	# itself dips into the atmosphere (the player asked for it).
	var top := atmosphere_top_radius(frame)
	var guard_atmosphere := top > 0.0 and rp >= top
	for k in samples + 1:
		var t := jd_from + (jd_to - jd_from) * float(k) / float(samples)
		var rv := Trajectory.propagate(state["r"], state["v"], mu, (t - float(state["t"])) * Trajectory.DAY_S)
		var r1: Array = rv[0]
		var v1: Array = rv[1]
		var rn1 := Trajectory._len(r1)
		if rn1 < radius:
			continue
		if rn1 > soi_limit:
			break   # (0.3.19) the burn must be made inside the space of the body
		# (0.3.58) The cheapest way for this burn time; every burn time is an option for the choice between time and fuel (collect).
		var here := {}
		var here_cost := INF
		var single := burn_to_orbit(r1, v1, mu, rp, ra, sgn, target_axis)
		if not single.is_empty() and guard_atmosphere and _burn_pushes_into_atmosphere(r1, v1, single["v_new"], mu, top):
			single = {}
		if not single.is_empty():
			here_cost = float(single["score"])
			here = {"cost": here_cost, "kind": "one burn", "t1": t, "r1": r1, "v1": v1, "v1_after": single["v_new"], "how": "the cheapest burn time"}
		var radial := _scale(r1, 1.0 / rn1)
		var tangent := _scale(_rot90(radial), sgn)
		for j in RADIUS_SAMPLES + 1:
			var r2 := rp + (ra - rp) * float(j) / float(RADIUS_SAMPLES)
			if absf(r2 - rn1) < 1.0:
				continue
			var a_i := 0.5 * (minf(rn1, r2) + maxf(rn1, r2))
			var v_i := sqrt(maxf(mu * (2.0 / rn1 - 1.0 / a_i), 0.0))
			var v_after1 := _scale(tangent, v_i)
			var dv1 := Trajectory._len(Trajectory._sub(v_after1, v1))
			if dv1 >= here_cost:
				continue
			if guard_atmosphere and _burn_pushes_into_atmosphere(r1, v1, v_after1, mu, top):
				continue
			var rb := _scale(radial, -r2)
			var vb := _scale(_rot90(_scale(rb, 1.0 / r2)), sgn * sqrt(maxf(mu * (2.0 / r2 - 1.0 / a_i), 0.0)))
			var second := burn_to_orbit(rb, vb, mu, rp, ra, sgn, target_axis)
			if second.is_empty():
				continue
			var total := dv1 + float(second["score"])
			if total < here_cost:
				here_cost = total
				here = {"cost": total, "kind": "two burns", "t1": t, "r1": r1, "v1": v1, "v1_after": v_after1,
						"t2": t + PI * sqrt(a_i * a_i * a_i / mu) / Trajectory.DAY_S, "r2": rb, "v2": vb, "v2_after": second["v_new"],
						"how": "the cheapest burn times"}
		if here.is_empty():
			continue
		collect.append(here)
		if here_cost < best_cost - TIE_KMS:   # (the earliest of ways that cost the same within TIE_KMS stays)
			best_cost = here_cost
			best = here
	return best


## (0.3.56) The way "circularise at an apsis, wait, burn where the circle meets the target orbit" on an orbit that is circular already starts with
## a burn of 0 m/s: the plan then had a departure with nothing to do, and the real burn half an orbit later. A way whose first burn is smaller
## than 1 m/s becomes a plan of its second burn alone.
static func _without_idle_burn(way: Dictionary) -> Dictionary:
	if str(way.get("kind", "")) != "two burns":
		return way
	if Trajectory._len(Trajectory._sub(way["v1_after"], way["v1"])) >= 0.001:
		return way
	var single := way.duplicate()
	single["kind"] = "one burn"
	single["t1"] = way["t2"]
	single["r1"] = way["r2"]
	single["v1"] = way["v2"]
	single["v1_after"] = way["v2_after"]
	for key in ["t2", "r2", "v2", "v2_after"]:
		single.erase(key)
	single["how"] = str(way["how"]) + " (the first burn is not needed)"
	return single


## (0.3.45) The state of the target orbit (rp, ra, periapsis at the angle tp in radians, direction sgn) at the angle phi seen from the centre:
## {"r", "v", "rad"}.
static func target_state(phi: float, mu: float, rp: float, ra: float, tp: float, sgn: float) -> Dictionary:
	var e := (ra - rp) / (ra + rp)
	var p := 2.0 * rp * ra / (rp + ra)
	var nu := sgn * wrapf(phi - tp, -PI, PI)   # (the true anomaly counts in the direction of travel)
	var rad := p / (1.0 + e * cos(nu))
	var vr := sqrt(mu / p) * e * sin(nu)
	var vtan := sqrt(mu / p) * (1.0 + e * cos(nu))
	var rhat: Array = [cos(phi), sin(phi)]
	var that := _scale(_rot90(rhat), sgn)
	return {"r": _scale(rhat, rad), "v": Trajectory._add(_scale(rhat, vr), _scale(that, vtan)), "rad": rad}


## The state of the ship at the time t, from the state it was given.
static func _state_at(state: Dictionary, mu: float, t: float) -> Array:
	return Trajectory.propagate(state["r"], state["v"], mu, (t - float(state["t"])) * Trajectory.DAY_S)


## The function whose zero a burn time is: kind 0 the distance of the ship from the centre minus that of the target orbit at the same angle (a
## crossing of the two orbits), kind 1 the angle of the ship minus p["phi"], kind 2 the radial speed times the distance (an apsis).
static func _eval(kind: int, t: float, state: Dictionary, mu: float, p: Dictionary) -> float:
	var rv := _state_at(state, mu, t)
	var r: Array = rv[0]
	if kind == 0:
		var phi := atan2(float(r[1]), float(r[0]))
		return Trajectory._len(r) - float(target_state(phi, mu, float(p["rp"]), float(p["ra"]), float(p["tp"]), float(p["sgn"]))["rad"])
	if kind == 1:
		return wrapf(atan2(float(r[1]), float(r[0])) - float(p["phi"]), -PI, PI)
	return Trajectory._dot(r, rv[1])


static func _bisect(kind: int, a: float, b: float, state: Dictionary, mu: float, p: Dictionary) -> float:
	var fa := _eval(kind, a, state, mu, p)
	for _i in EXACT_ROOT_STEPS:
		var m := 0.5 * (a + b)
		var fm := _eval(kind, m, state, mu, p)
		if fa * fm <= 0.0:
			b = m
		else:
			a = m
			fa = fm
	return 0.5 * (a + b)


## (0.3.45) The candidates that end on the target orbit with its own axis (no turn afterwards), in the format of _scan: a list of
## {"cost", "kind", "t1", "r1", "v1", "v1_after" (and for two burns "t2", "r2", "v2", "v2_after"), "how"}. tp is the axis (radians). The
## burn times are searched between jd_from and jd_to (samples steps), the crossings, angles and apsides inside a step are bisected.
static func _exact_candidates(frame: String, state: Dictionary, mu: float, rp: float, ra: float, sgn: float, tp: float, jd_from: float, jd_to: float, samples: int) -> Array:
	var out: Array = []
	var radius := Trajectory.radius_of(frame)
	var soi_limit := 0.9 * Trajectory.soi_of(frame)
	var e := (ra - rp) / (ra + rp)
	var p_t := 2.0 * rp * ra / (rp + ra)
	if e < 1e-6:
		return out
	var ts: Array = []
	var ok: Array = []
	var ang: Array = []
	var gap: Array = []
	var rvs: Array = []
	var params := {"rp": rp, "ra": ra, "tp": tp, "sgn": sgn}
	for k in samples + 1:
		var t := jd_from + (jd_to - jd_from) * float(k) / float(samples)
		var rv := _state_at(state, mu, t)
		var rn := Trajectory._len(rv[0])
		ts.append(t)
		ok.append(rn >= radius and rn <= soi_limit)
		ang.append(atan2(float(rv[0][1]), float(rv[0][0])))
		gap.append(rn - float(target_state(float(ang[k]), mu, rp, ra, tp, sgn)["rad"]))
		rvs.append(Trajectory._dot(rv[0], rv[1]))
	# 1. One burn where the present orbit crosses the target orbit: the ship is on the target orbit afterwards.
	for k in samples:
		if ok[k] and ok[k + 1] and float(gap[k]) * float(gap[k + 1]) <= 0.0:
			var t := _bisect(0, float(ts[k]), float(ts[k + 1]), state, mu, params)
			var rv := _state_at(state, mu, t)
			var phi := atan2(float(rv[0][1]), float(rv[0][0]))
			var v_t: Array = target_state(phi, mu, rp, ra, tp, sgn)["v"]
			out.append({"cost": Trajectory._len(Trajectory._sub(v_t, rv[1])), "kind": "one burn", "t1": t, "r1": rv[0], "v1": rv[1], "v1_after": v_t,
					"how": "one burn where the two orbits cross"})
	# 2. A tangential burn at the angle that puts the other apsis of the transfer ellipse opposite a point of the target orbit, then the burn there.
	for sig in [1.0, -1.0]:
		for j in RADIUS_SAMPLES + 1:
			var r2 := rp + (ra - rp) * float(j) / float(RADIUS_SAMPLES)
			var nu2 := acos(clampf((p_t / r2 - 1.0) / e, -1.0, 1.0))
			var phi2 := tp + sgn * float(sig) * nu2   # the angle where the target orbit is at the distance r2
			var phi1 := phi2 - PI                      # ... and the angle of the first burn
			params["phi"] = phi1
			for k in samples:
				if not (ok[k] and ok[k + 1]):
					continue
				var f0 := wrapf(float(ang[k]) - phi1, -PI, PI)
				var f1 := wrapf(float(ang[k + 1]) - phi1, -PI, PI)
				if f0 * f1 > 0.0 or absf(f0) + absf(f1) >= PI:
					continue
				var t := _bisect(1, float(ts[k]), float(ts[k + 1]), state, mu, params)
				var rv := _state_at(state, mu, t)
				var r1: Array = rv[0]
				var rn1 := Trajectory._len(r1)
				if absf(r2 - rn1) < 1.0 or minf(rn1, r2) < radius:
					break
				var radial := _scale(r1, 1.0 / rn1)
				var tangent := _scale(_rot90(radial), sgn)
				var a_i := 0.5 * (rn1 + r2)
				var v_after1 := _scale(tangent, sqrt(maxf(mu * (2.0 / rn1 - 1.0 / a_i), 0.0)))
				var rb := _scale(radial, -r2)
				var vb := _scale(_rot90(_scale(rb, 1.0 / r2)), sgn * sqrt(maxf(mu * (2.0 / r2 - 1.0 / a_i), 0.0)))
				var v_t: Array = target_state(atan2(float(rb[1]), float(rb[0])), mu, rp, ra, tp, sgn)["v"]
				out.append({"cost": Trajectory._len(Trajectory._sub(v_after1, rv[1])) + Trajectory._len(Trajectory._sub(v_t, vb)), "kind": "two burns",
						"t1": t, "r1": r1, "v1": rv[1], "v1_after": v_after1, "t2": t + PI * sqrt(a_i * a_i * a_i / mu) / Trajectory.DAY_S,
						"r2": rb, "v2": vb, "v2_after": v_t, "how": "a burn lined up with the target axis, then a burn at the other apsis"})
				break
	# 3. Circularise at an apsis of the present orbit, wait, and burn where the circle meets the target orbit (once per apsis).
	for k in samples:
		if not (ok[k] and ok[k + 1]) or float(rvs[k]) * float(rvs[k + 1]) > 0.0:
			continue
		var t := _bisect(2, float(ts[k]), float(ts[k + 1]), state, mu, params)
		var rv := _state_at(state, mu, t)
		var r1: Array = rv[0]
		var rc := Trajectory._len(r1)
		if rc < rp * (1.0 - 1e-3) or rc > ra * (1.0 + 1e-3):
			continue
		var radial := _scale(r1, 1.0 / rc)
		var v_c := sqrt(mu / rc)
		var v_circ := _scale(_rot90(radial), sgn * v_c)
		var nu := acos(clampf((p_t / clampf(rc, rp, ra) - 1.0) / e, -1.0, 1.0))
		var phi0 := atan2(float(r1[1]), float(r1[0]))
		var n_circ := sqrt(mu / (rc * rc * rc))
		var wait := INF
		var phi_b := 0.0
		for sig in [1.0, -1.0]:
			var phi := tp + sgn * float(sig) * nu
			var dt := fposmod(sgn * (phi - phi0), TAU) / n_circ
			if dt < wait:
				wait = dt
				phi_b = phi
		var rb := _scale([cos(phi_b), sin(phi_b)], rc)
		var vb := _scale(_rot90([cos(phi_b), sin(phi_b)]), sgn * v_c)
		var v_t: Array = target_state(phi_b, mu, rp, ra, tp, sgn)["v"]
		out.append({"cost": Trajectory._len(Trajectory._sub(v_circ, rv[1])) + Trajectory._len(Trajectory._sub(v_t, vb)), "kind": "two burns",
				"t1": t, "r1": r1, "v1": rv[1], "v1_after": v_circ, "t2": t + wait / Trajectory.DAY_S, "r2": rb, "v2": vb, "v2_after": v_t,
				"how": "circularise at an apsis, wait, burn where the circle meets the target orbit"})
	return out


## The plan of a change to the orbit (rp_t, ra_t) (radii in km from the centre, direction orbit["dir"]) round the body the ship flies
## round now (the parent of its present leg), from the first burn time t_earliest on. Returns a plan or {"error": text}.
static func plan(frame: String, t_earliest: float, orbit: Dictionary, rp_t: float, ra_t: float, leg: Dictionary) -> Dictionary:
	var segment: Dictionary = leg["segment"]
	if Kepler.is_hyperbolic(segment):
		return {"error": "The ship is on an open course round %s: a new orbit cannot be planned from it yet." % str(GameState.bodies[frame]["name"])}
	var h := 1.0 / 65536.0   # (0.3.12) 2^-16 d = 1.3 s: an exact offset of a Julian Date (see Trajectory.vel_xy)
	var a: Array = Kepler.position_xy(segment, t_earliest - h)
	var b: Array = Kepler.position_xy(segment, t_earliest + h)
	var k := 1.0 / (2.0 * h * Trajectory.DAY_S)
	var state := {"frame": frame, "t": t_earliest, "r": Kepler.position_xy(segment, t_earliest),
			"v": [(float(b[0]) - float(a[0])) * k, (float(b[1]) - float(a[1])) * k]}
	return plan_from_state(state, orbit, rp_t, ra_t)


## (0.3.19) The same from a state {"frame", "t", "r", "v"} (64-bit Arrays) instead of a leg: the ship can be on an open course (a hyperbola, in
## flight round the body), where the burn times are scanned over the next two days (not beyond the sphere of influence of the body).
static func plan_from_state(state: Dictionary, orbit: Dictionary, rp_t: float, ra_t: float) -> Dictionary:
	var frame := str(state["frame"])
	var t_earliest := float(state["t"])
	var mu := Trajectory.gm_of(frame)
	var el := Trajectory.elements(state["r"], state["v"], mu)
	var period := float(el["period"])
	var open_course := is_inf(period)
	if open_course and Trajectory._len(state["r"]) < Trajectory.radius_of(frame):
		return {"error": "The ship is inside %s." % str(GameState.bodies[frame]["name"])}
	var old_dir := 1 if float(el["h"]) > 0.0 else -1
	var new_dir := -1 if int(orbit.get("dir", old_dir)) < 0 else 1
	var sgn := float(new_dir)
	var horizon_days := minf(OPEN_HORIZON_DAYS if open_course else period / Trajectory.DAY_S, MAX_HORIZON_DAYS)
	# (0.3.45) The axis of the target orbit (none for a circular one): candidates are scored as their burns plus the turn of the axis left over.
	var axis_rad := NAN
	if not OrbitControl.is_circular(rp_t, ra_t):
		axis_rad = deg_to_rad(float(orbit.get("offset_deg", 0.0)))
	var collect: Array = []   # (0.3.58) the cheapest way for every burn time tried: the options of the choice between time and fuel
	# (0.3.71) On an orbit that dips into the atmosphere only burns before the next entry into it are options: the plan flies the orbit as it is now, and
	# after a pass through the atmosphere the orbit is another one (Jon, 0.3.70 Test 3: a burn planned after one pass jumped the ship to the planned orbit).
	var t_end := t_earliest + horizon_days
	if not open_course and state_dips_into_atmosphere(state):
		var entry := _level_time(state["r"], state["v"], mu, t_earliest, atmosphere_top_radius(frame), false)
		if entry > t_earliest + _rescue_latest_margin_days():
			t_end = minf(t_end, entry - _rescue_latest_margin_days())
	var best := _scan(frame, state, mu, rp_t, ra_t, sgn, t_earliest, t_end, TIME_SAMPLES, axis_rad, collect)
	if best.is_empty():
		return {"error": "No way to that orbit was found from here."}
	best = _without_idle_burn(best)
	var step := (t_end - t_earliest) / float(TIME_SAMPLES)
	var refined := _scan(frame, state, mu, rp_t, ra_t, sgn, maxf(t_earliest, float(best["t1"]) - step), minf(float(best["t1"]) + step, t_end), REFINE_SAMPLES, axis_rad, collect)
	if not refined.is_empty() and float(refined["cost"]) < float(best["cost"]) - TIE_KMS:
		best = refined
	# The candidates that end on the right axis, and the best of each kind (kept in the plan for the choice between time and fuel).
	var options: Array = [{"how": str(best["how"]), "cost": float(best["cost"]), "days": _end_time(best) - t_earliest}]
	if not is_nan(axis_rad):
		var seen := {}
		for cand: Dictionary in _exact_candidates(frame, state, mu, rp_t, ra_t, sgn, axis_rad, t_earliest, t_end, TIME_SAMPLES):
			collect.append(cand)
			var how := str(cand["how"])
			if not seen.has(how) or float(cand["cost"]) < float((seen[how] as Dictionary)["cost"]):
				seen[how] = cand
			if float(cand["cost"]) < float(best["cost"]) - TIE_KMS:
				best = cand
		for how in seen.keys():
			var c: Dictionary = seen[how]
			options.append({"how": str(how), "cost": float(c["cost"]), "days": _end_time(c) - t_earliest})
	best = _without_idle_burn(best)
	# (0.3.58) The choice between time and fuel (PlanOptions): the ways that no other way beats on both, the one the slider asks for.
	var picks: Array = []
	for way: Dictionary in collect:
		var plain := _without_idle_burn(way)
		picks.append({"dv": float(plain["cost"]), "days": _end_time(plain) - t_earliest, "way": plain})
	var chosen := PlanOptions.choose(picks, GameState.dv_left_kms() / 1.05)
	var fuel_best := str(best["how"])
	if not chosen.is_empty():
		best = chosen["way"]
	print("[OrbitSolver] orbit change, %d candidate kinds (burns plus axis turn, km/s, days): %s; chosen: %s (cheapest: %s); time and fuel: %s" % [
			options.size(), str(options), str(best["how"]), fuel_best, str(PlanOptions.last.get("front", []))])
	var result := _assemble(frame, mu, best, orbit, rp_t, ra_t, old_dir, new_dir, options, open_course)
	if not PlanOptions.last.is_empty():
		result["tradeoff"] = PlanOptions.last.duplicate(true)
	return result


## (0.3.55) Gives a plan the fields of every other plan (the flight in legs): its one transfer orbit, from the burn at t_dep. The plans of an
## orbit change and of a rendezvous used to have only transfer_segment; with this they are drawn and flown as the plans of the other solvers
## (the later legs of the flight, mid_legs, are none). label is the name of the leg; an empty label keeps the one the plan has.
static func add_flight_legs(plan: Dictionary, label := "") -> void:
	var leg_name := label
	if leg_name == "" and plan.has("flight_legs"):
		leg_name = str((plan["flight_legs"] as Array)[0]["label"])
	if leg_name == "":
		leg_name = "Orbit change around %s" % str(plan["target_name"])
	plan["flight_legs"] = [{"parent": str(plan["frame"]), "segment": plan["transfer_segment"], "t_start": float(plan["t_dep"]),
			"kind": "transfer", "label": leg_name}]
	plan["mid_legs"] = []


## (0.3.50) The plan (the fields of an orbit change) of the chosen way best (one or two burns, see _scan) to the orbit (rp_t, ra_t, orbit).
static func _assemble(frame: String, mu: float, best: Dictionary, orbit: Dictionary, rp_t: float, ra_t: float, old_dir: int, new_dir: int, options: Array, open_course: bool) -> Dictionary:
	# The states round the burns, and the segments (orbits) before and after them.
	var t1 := float(best["t1"])
	var r1: Array = best["r1"]
	var middle := Trajectory.segment_from_state({"frame": frame, "t": t1, "r": r1, "v": best["v1_after"]})
	var dv1 := Trajectory._len(Trajectory._sub(best["v1_after"], best["v1"]))
	var t2 := 0.0
	var dv2 := 0.0
	var final_state: Dictionary
	if str(best["kind"]) == "two burns":
		t2 = float(best["t2"])
		dv2 = Trajectory._len(Trajectory._sub(best["v2_after"], best["v2"]))
		final_state = {"frame": frame, "t": t2, "r": best["r2"], "v": best["v2_after"]}
	else:
		# One burn: the orbit after it is the target orbit; the mission ends a second later (as for a one-apsis change in MissionPlanner).
		t2 = t1 + 1.0 / Trajectory.DAY_S
		var later := Trajectory.propagate(r1, best["v1_after"], mu, 1.0)
		final_state = {"frame": frame, "t": t2, "r": later[0], "v": later[1]}
	var final_segment := Trajectory.segment_from_state(final_state)
	var body: Dictionary = GameState.bodies[frame]
	var middle_a := float(middle["semi_major_axis_km"])
	var note := ""
	var window_text := "the next two days" if open_course else "one revolution of the present orbit"   # (0.3.19)
	if str(best["kind"]) == "two burns":
		note = "Orbit change: two burns, the first in %s (%.0f m/s), the second %s later (%.0f m/s). The cheapest way found within %s: %s." % [
				_span_text(t1 - GameState.time_jd), dv1 * 1000.0, _span_text(t2 - t1), dv2 * 1000.0, window_text, str(best["how"])]
	else:
		note = "Orbit change: one burn in %s (%.0f m/s). The cheapest way found within %s: %s." % [_span_text(t1 - GameState.time_jd), dv1 * 1000.0, window_text, str(best["how"])]
	var result := {
		"origin_id": frame,
		"target_id": frame,
		"target_name": body["name"],
		"frame": frame,
		"t_dep": t1,
		"t_arr": t2,
		"flight_days": t2 - t1,
		"dv_departure": dv1,
		"dv_arrival": dv2,
		"transfer_segment": middle if str(best["kind"]) == "two burns" else final_segment,
		"committed": false,
		"departure_done": false,
		"arrival_seen": false,
		"target_orbit": orbit,
		"rp_t": rp_t,
		"ra_t": ra_t,
		"offset_deg": float(orbit["offset_deg"]),
		"dv_circularize": 0.0,
		"arrival_energy": -mu / (2.0 * middle_a),
		"capture_phase_deg": float(final_segment["argument_of_periapsis_deg"]),   # the axis the burns lead to (a turn to the target axis is left over)
		"capture_anomaly": float(final_segment["mean_anomaly_deg"]) * float(Kepler.direction(final_segment)),
		"gm_target": mu,
		"dv_capture": dv2,
		"orbit_change": true,
		"midflight": true,
		"orbit_dir": new_dir,
		"origin_dir": old_dir,
		"burn_note": note,
		"options": options,
	}
	result["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	add_flight_legs(result)
	AeroBraking._use_propulsive_capture(result)
	(result["capture_legs"] as Array)[0]["t_start"] = t2
	return result


# ---------------------------------------------------------------- (0.3.50) the rescue burn

const RESCUE_MARGIN_KM := 5.0              # the rescue lifts the periapsis this far above the top of the atmosphere
## (0.4.25, Jon) The same margins as every other manoeuvre (they were about 3 minutes here, so a ship 24 s from the atmosphere was "lost" although a burn
## in 16 s saves it). The state of a rescue plan is already the earliest burn time (the planners start half a turn + BURN_MARGIN_S from now), so only the
## margin before the entry is left: the burn starts at the latest BURN_MARGIN_S before the ship reaches the atmosphere; when the earliest burn is later
## than that, no burn before the pass is possible.
static func _rescue_latest_margin_days() -> float:
	return GameState.BURN_MARGIN_S / Trajectory.DAY_S
const RESCUE_TIME_SAMPLES := 60            # burn times tried between the earliest one and the entry into the atmosphere
const RESCUE_REFINE_SAMPLES := 20
const RESCUE_RADIUS_SAMPLES := 40          # new apoapsis radii tried for one burn time


## The radius (km) of the top of the atmosphere (where it starts to matter for the ship), or -1 for a body without one.
static func atmosphere_top_radius(frame: String) -> float:
	var body: Dictionary = GameState.bodies[frame]
	var atmosphere = body.get("atmosphere")
	if not (atmosphere is Dictionary):
		return -1.0
	return float(body["radius_km"]) + AeroBraking.interface_altitude_km(atmosphere)


## Does the (closed) orbit dip into the atmosphere of the body, so that the ship decays?
static func dips_into_atmosphere(frame: String, segment: Dictionary) -> bool:
	var top := atmosphere_top_radius(frame)
	if top <= 0.0 or Kepler.is_hyperbolic(segment):
		return false
	return float(segment["semi_major_axis_km"]) * (1.0 - float(segment["eccentricity"])) < top


## (0.3.83) Does a burn at r (velocity v_old before, v_new after) push the ship deeper into the atmosphere (top = radius of its top)? True when the
## periapsis after the burn is inside the atmosphere and lower than before. A burn that leaves the atmosphere or keeps the periapsis is allowed (the same
## rule as TransferSolver._burn_pushes_into_atmosphere of 0.3.74, which does it for departures).
static func _burn_pushes_into_atmosphere(r: Array, v_old: Array, v_new: Array, mu: float, top: float) -> bool:
	var after := _apsides(r, v_new, mu)
	if after.is_empty():
		return false   # (an escape: the periapsis of the hyperbola is the departure solver's business)
	var rp_new := float(after["rp"])
	if rp_new >= top:
		return false
	var before := _apsides(r, v_old, mu)
	var rp_old: float = float(before["rp"]) if not before.is_empty() else Trajectory._len(r)
	return rp_new < rp_old - 0.5


## The periapsis and apoapsis radius (km) of the orbit through the state (r, v), or {} on an open orbit.
static func _apsides(r: Array, v: Array, mu: float) -> Dictionary:
	var el := Trajectory.elements(r, v, mu)
	var energy := float(el["energy"])
	if energy >= -1e-14:
		return {}
	var a := -mu / (2.0 * energy)
	var e := sqrt(maxf(0.0, 1.0 + 2.0 * energy * float(el["h"]) * float(el["h"]) / (mu * mu)))
	return {"rp": a * (1.0 - e), "ra": a * (1.0 + e)}


## The cheapest burn at the state (r, v_old) that leaves an orbit with the periapsis at rp_min or higher (inside the atmosphere only as high as the
## present radius): the new apoapsis radius is free (up to ra_cap; it can be lower than the present one, never lower than the new periapsis), and for
## each of them the burn (burn_to_orbit) is the best of the two ways round. So the burn is a mix of prograde and radial: purely prograde at the
## apoapsis, partly radial further down. Returns burn_to_orbit's dict plus "ra_new" and "rp_new", or {}.
static func rescue_burn(r: Array, v_old: Array, mu: float, rp_min: float, ra_cap: float, sgn: float) -> Dictionary:
	var rn := Trajectory._len(r)
	var rp_use := minf(rp_min, rn)
	var from_ra := rn
	var to_ra := maxf(ra_cap, rn * 1.001)
	var best := {}
	var best_score := INF
	for pass_index in 2:
		var step := (to_ra - from_ra) / float(RESCUE_RADIUS_SAMPLES)
		for k in RESCUE_RADIUS_SAMPLES + 1:
			var ra_new := from_ra + step * float(k)
			var b := burn_to_orbit(r, v_old, mu, rp_use, ra_new, sgn)
			if not b.is_empty() and float(b["score"]) < best_score - 1e-12:
				best_score = float(b["score"])
				best = b
				best["ra_new"] = ra_new
		if best.is_empty():
			return {}
		from_ra = maxf(rn, float(best["ra_new"]) - step)
		to_ra = float(best["ra_new"]) + step
	best["rp_new"] = rp_use
	return best


## Does the orbit through the state (a closed one) dip into the atmosphere of the body the state is in?
static func state_dips_into_atmosphere(state: Dictionary) -> bool:
	var frame := str(state["frame"])
	var top := atmosphere_top_radius(frame)
	if top <= 0.0:
		return false
	var apsides := _apsides(state["r"], state["v"], Trajectory.gm_of(frame))
	return not apsides.is_empty() and float(apsides["rp"]) < top


## The first time from t0 on at which the radius of the (closed) orbit through (r0, v0) is at least level (upward: the climb out of the atmosphere) or
## below it (not upward: the entry into it); t0 itself if that is true there already; -1 if it never happens. Worked out from the Kepler equation
## (0.3.52: stepping through the orbit missed the short dip of a long orbit, for example the fall back to Earth after a lunar escape).
static func _level_time(r0: Array, v0: Array, mu: float, t0: float, level: float, upward: bool) -> float:
	var rn := Trajectory._len(r0)
	if (rn >= level) == upward:
		return t0
	var el := Trajectory.elements(r0, v0, mu)
	var energy := float(el["energy"])
	if energy >= -1e-14:
		return -1.0
	var a := -mu / (2.0 * energy)
	var e := sqrt(maxf(0.0, 1.0 + 2.0 * energy * float(el["h"]) * float(el["h"]) / (mu * mu)))
	if e < 1e-9 or level <= a * (1.0 - e) or level >= a * (1.0 + e):
		return -1.0   # (the radius never gets below or above the level)
	var n := sqrt(mu / (a * a * a))
	var ecc_anomaly := atan2(Trajectory._dot(r0, v0) / (e * sqrt(mu * a)), (1.0 - rn / a) / e)
	var m0 := fposmod(ecc_anomaly - e * sin(ecc_anomaly), TAU)
	var ecc_level := acos(clampf((1.0 - level / a) / e, -1.0, 1.0))
	var m_level := ecc_level - e * sin(ecc_level)   # (the mean anomaly after the periapsis at which the radius is the level)
	var m_target := m_level if upward else TAU - m_level
	return t0 + fposmod(m_target - m0, TAU) / n / Trajectory.DAY_S


## (0.3.74) Is the ship on a closed orbit that dips into the atmosphere, with the entry further away than the margin before it (so that a burn before the
## pass is possible)? (0.3.90, Jon, 0.3.89 Test 6) Also a ship that is still climbing to its apoapsis: it used to count as "not far" (the test asked for a ship
## on its way in), so the rescue was planned from the state after all the remaining passes (a day ahead) instead of at the coming apoapsis. A ship inside
## the atmosphere has its entry level behind it (_level_time gives the present time), so it stays "not far" as before.
static func _pass_is_far(state: Dictionary) -> bool:
	if not state_dips_into_atmosphere(state):
		return false
	var frame := str(state["frame"])
	var t_entry := _level_time(state["r"], state["v"], Trajectory.gm_of(frame), float(state["t"]), atmosphere_top_radius(frame), false)
	return t_entry > 0.0 and t_entry - _rescue_latest_margin_days() > float(state["t"])


## (0.3.53) The state of the ship at the periapsis of the pass through the atmosphere that it is about to make, on the orbit the pass leaves it on:
## the game's own decay model (GameState._ensure_decay, the same one that carries out the passes) on a copy of the orbit through the state. {} if there
## is nothing to model (no shield, no pass), {"lost": true} if the ship does not survive the pass.
static func _after_pass(state: Dictionary) -> Dictionary:
	if GameState.ship_shield_area_m2 <= 0.0:
		return {}
	var frame := str(state["frame"])
	var mu := Trajectory.gm_of(frame)
	var leg := {"parent": frame, "kind": "orbit", "segment": Trajectory.segment_from_state(state), "t_start": float(state["t"])}
	GameState._ensure_decay(leg)
	var steps: Array = (leg["decay"] as Dictionary)["steps"]
	# (0.4.25) What the decay model works with (B-099: the same orbit gave "lost" for one ship and a survivable pass for another: it is the ballistic
	# coefficient beta = mass / (1.5 * shield area) of the ship, not the apoapsis, that decides how much of the energy a pass at a low periapsis takes).
	var beta_now := (GameState.dry_mass_kg() + GameState.ship_fuel_kg) / (AeroBraking.DRAG_COEFFICIENT * GameState.ship_shield_area_m2)
	var rp_log := float(_apsides(state["r"], state["v"], mu)["rp"]) - Trajectory.radius_of(frame)
	var head := "rescue, the pass ahead: periapsis %.1f km, ship mass %.1f t (propellant %.1f t), shield %.1f m2, beta %.0f kg/m2" % [rp_log,
			(GameState.dry_mass_kg() + GameState.ship_fuel_kg) / 1000.0, GameState.ship_fuel_kg / 1000.0, GameState.ship_shield_area_m2, beta_now]
	if steps.is_empty():
		TransferSolver._log("%s: the decay model has no steps (the orbit decays too slowly to matter): the pass is ignored" % head)
		return {}
	var step: Dictionary = steps[0]
	if bool(step["lost"]):
		TransferSolver._log("%s: the pass is not survived (apoapsis after it %.0f km, g %.1f)" % [head, float(step["ra"]), float(step["g"])])
		return {"lost": true}
	TransferSolver._log("%s: the pass is survived (apoapsis after it %.0f km, g %.1f, heat %.1f MJ/m2)" % [head, float(step["ra"]), float(step["g"]), float(step["heat"])])
	var apsides := _apsides(state["r"], state["v"], mu)
	var rp := float(apsides["rp"])
	var ra := float(step["ra"])
	var a_new := 0.5 * (rp + ra)
	var way := 1.0 if float(state["r"][0]) * float(state["v"][1]) - float(state["r"][1]) * float(state["v"][0]) > 0.0 else -1.0
	var angle := periapsis_angle(state["r"], state["v"], mu)
	var r_hat: Array = [cos(angle), sin(angle)]
	var speed := sqrt(maxf(mu * (2.0 / rp - 1.0 / a_new), 0.0))
	return {"frame": frame, "t": float(step["t"]), "r": _scale(r_hat, rp), "v": _scale(_rot90(r_hat), speed * way)}


## (0.3.50) A plan for a ship on an orbit that dips into the atmosphere (the orbit decays), from a leg of the ship: see rescue_plan_from_state.
static func rescue_plan(frame: String, segment: Dictionary, t_start: float, shown_orbit: Dictionary) -> Dictionary:
	if Kepler.is_hyperbolic(segment):
		return {"error": "The ship is on an open course round %s: a rescue burn cannot be planned from it." % str(GameState.bodies[frame]["name"])}
	var h := 1.0 / 65536.0
	var a: Array = Kepler.position_xy(segment, t_start - h)
	var b: Array = Kepler.position_xy(segment, t_start + h)
	var k := 1.0 / (2.0 * h * Trajectory.DAY_S)
	var state := {"frame": frame, "t": t_start, "r": Kepler.position_xy(segment, t_start),
			"v": [(float(b[0]) - float(a[0])) * k, (float(b[1]) - float(a[1])) * k]}
	return rescue_plan_from_state(state, shown_orbit)


## (0.3.50) One burn that lifts the periapsis out of the atmosphere, made before the ship next reaches the atmosphere, from the state
## {"frame", "t" (the earliest burn time), "r", "v"}. At the apoapsis if the ship is still rising towards it (the cheapest place); as soon as the ship
## can start if it is past it. A ship that is inside the atmosphere when it could start waits until it is out of it (0.3.51). The new orbit is free; the
## player plans the orbit he wants afterwards. shown_orbit is the target orbit of the planner, kept in the plan so that the orbit control does not
## change. Returns a plan or {"error": text}.
static func rescue_plan_from_state(state: Dictionary, shown_orbit: Dictionary) -> Dictionary:
	# (0.3.53) A cancelled mission: the ship still flies the legs of the plan (the aerobraking passes among them) up to the cancelled burn, so the
	# rescue is planned from the state it is in then (after the passes, at the apoapsis of the capture orbit), not from the orbit it is on now.
	# (0.3.74) Only when the pass is about to happen: with the pass still far away (Jon, 0.3.73 Test 2: the ship was 2.5 days from it) the burn is planned
	# on the present course before the pass, which costs a few m/s where the burn at the apoapsis after the pass costs far more, and the heat is never
	# taken. Launching that plan replaces the plan of the aborted mission (and the abort that waits for its burn).
	if GameState.abort_pending_t > float(state["t"]) and not _pass_is_far(state):
		state = Trajectory.ship_state(GameState.abort_pending_t)
	var frame := str(state["frame"])
	var body: Dictionary = GameState.bodies[frame]
	var top := atmosphere_top_radius(frame)
	if top <= 0.0:
		return {"error": "%s has no atmosphere." % str(body["name"])}
	if not state_dips_into_atmosphere(state):
		return {"error": "The orbit does not reach the atmosphere of %s: no rescue burn is needed." % str(body["name"])}
	var mu := Trajectory.gm_of(frame)
	var radius := Trajectory.radius_of(frame)
	var t_start := float(state["t"])
	var r0: Array = state["r"]
	var v0: Array = state["v"]
	var rp_min := top + RESCUE_MARGIN_KM
	# (0.3.53) A ship that is falling into the atmosphere and cannot burn before it gets there flies the pass first: the game's decay model gives the
	# orbit the pass leaves it on (a lower apoapsis, reached sooner), and the burn is planned on that orbit, not on the orbit the ship is on now.
	var passed := false
	if Trajectory._dot(r0, v0) < 0.0:
		var t_entry_now := _level_time(r0, v0, mu, t_start, top, false)
		if t_entry_now >= 0.0 and t_entry_now - _rescue_latest_margin_days() <= t_start:
			var after := _after_pass(state)
			if bool(after.get("lost", false)):
				return {"error": "The ship cannot be saved: it does not survive the pass through the atmosphere of %s that it cannot avoid." % str(body["name"])}
			if not after.is_empty():
				state = after
				t_start = float(state["t"])
				r0 = state["r"]
				v0 = state["v"]
				passed = true
	var el := Trajectory.elements(r0, v0, mu)
	var old_dir := 1 if float(el["h"]) > 0.0 else -1
	var apsides := _apsides(r0, v0, mu)
	# A ship in the atmosphere (or within the margin above it) waits until it is out; then the next entry into the atmosphere is searched.
	var t_from := _level_time(r0, v0, mu, t_start, rp_min, true)
	if t_from < 0.0:
		return {"error": "No rescue burn was found from here."}
	var rv_from := Trajectory.propagate(r0, v0, mu, (t_from - t_start) * Trajectory.DAY_S)
	var t_entry := _level_time(rv_from[0], rv_from[1], mu, t_from, top, false)
	if t_entry < 0.0:
		return {"error": "The orbit does not reach the atmosphere of %s: no rescue burn is needed." % str(body["name"])}
	var t_to := maxf(t_from, t_entry - _rescue_latest_margin_days())
	var ra_cap := minf(float(apsides["ra"]) * 1.05, 0.9 * Trajectory.soi_of(frame))
	var best := {}
	var best_t := t_from
	var best_cost := INF
	var samples := RESCUE_TIME_SAMPLES if t_to - t_from > 1e-6 else 0
	var span_step := (t_to - t_from) / float(maxi(samples, 1))
	for i in samples + 1:
		var t := t_from + span_step * float(i)
		var rv := Trajectory.propagate(r0, v0, mu, (t - t_start) * Trajectory.DAY_S)
		if Trajectory._len(rv[0]) < radius:
			continue
		var cand := rescue_burn(rv[0], rv[1], mu, rp_min, ra_cap, float(old_dir))
		if not cand.is_empty() and float(cand["score"]) < best_cost - 1e-9:
			best_cost = float(cand["score"])
			best = cand
			best["r1"] = rv[0]
			best["v1"] = rv[1]
			best_t = t
	if best.is_empty():
		return {"error": "No rescue burn was found from here."}
	if samples > 0:
		var lo_t := maxf(t_from, best_t - span_step)
		var hi_t := minf(t_to, best_t + span_step)
		for i in RESCUE_REFINE_SAMPLES + 1:
			var t := lo_t + (hi_t - lo_t) * float(i) / float(RESCUE_REFINE_SAMPLES)
			var rv := Trajectory.propagate(r0, v0, mu, (t - t_start) * Trajectory.DAY_S)
			if Trajectory._len(rv[0]) < radius:
				continue
			var cand := rescue_burn(rv[0], rv[1], mu, rp_min, ra_cap, float(old_dir))
			if not cand.is_empty() and float(cand["score"]) < best_cost - 1e-9:
				best_cost = float(cand["score"])
				best = cand
				best["r1"] = rv[0]
				best["v1"] = rv[1]
				best_t = t
	var r1: Array = best["r1"]
	var v1: Array = best["v1"]
	var v_new: Array = best["v_new"]
	var dv: Array = best["dv"]
	var after := _apsides(r1, v_new, mu)
	var way: Dictionary = {"cost": best_cost, "kind": "one burn", "t1": best_t, "r1": r1, "v1": v1, "v1_after": v_new,
			"how": "the cheapest mix of prograde and radial burn that lifts the periapsis"}
	var orbit := {"rp_alt_km": float(after["rp"]) - radius, "ra_alt_km": float(after["ra"]) - radius,
			"offset_deg": rad_to_deg(periapsis_angle(r1, v_new, mu)), "dir": old_dir}
	var result := _assemble(frame, mu, way, orbit, float(after["rp"]), float(after["ra"]), old_dir, old_dir, [], false)
	# (the orbit the burn leaves is the target of this plan: its axis is the one the burn gives it, so no turn of the axis is left over)
	result["offset_deg"] = float(result["capture_phase_deg"])
	(result["target_orbit"] as Dictionary)["offset_deg"] = float(result["capture_phase_deg"])
	AeroBraking._use_propulsive_capture(result)
	(result["capture_legs"] as Array)[0]["t_start"] = float(result["t_arr"])
	result["rescue"] = true
	result["via_moon_orbit"] = shown_orbit   # (the orbit control keeps showing the player's orbit, not the rescue orbit)
	var v_hat := _scale(v1, 1.0 / Trajectory._len(v1))
	var r_hat := _scale(r1, 1.0 / Trajectory._len(r1))
	var along := Trajectory._dot(dv, v_hat)
	var radial := Trajectory._dot(dv, r_hat)
	var note := "Rescue Burn: raising orbit out of the atmosphere. Burn in %s (%.0f m/s: %.0f m/s prograde, %.0f m/s radially %s); the periapsis rises to %.0f km above the surface and the apoapsis becomes %.0f km." % [
			_span_text(best_t - GameState.time_jd), Trajectory._len(dv) * 1000.0, along * 1000.0, absf(radial) * 1000.0,
			"outward" if radial >= 0.0 else "inward", float(after["rp"]) - radius, float(after["ra"]) - radius]
	if passed:
		note += " The ship cannot avoid the pass through the atmosphere that comes first: the burn is planned on the orbit the pass leaves it on."
	elif t_from > t_start + 1e-5:
		note += " The ship is in the atmosphere now: the burn waits until it is out of it."
	result["burn_note"] = note
	return result


# ---------------------------------------------------------------- (0.3.88) fly-by planning

const FLYBY_MARGIN_KM := 5.0          # the lowest fly-by is this far above the top of the atmosphere (10 km above the surface of a body without one)
const FLYBY_TIME_SAMPLES := 60        # burn times tried between now and the periapsis
const FLYBY_REFINE_SAMPLES := 20
const FLYBY_SPEED_SAMPLES := 240      # radial speeds after the burn tried at one burn time
const FLYBY_MAX_DAYS := 40.0          # the burn is not planned further ahead than this


## (0.3.88) The lowest altitude (km above the surface) a fly-by can be planned for without touching the atmosphere. (0.3.90, Jon) No longer a limit: a
## fly-by may go through the atmosphere or into the body (a direct hit, later the crashes); the planner only warns (flyby_warning).
static func min_flyby_altitude_km(frame: String) -> float:
	var top := atmosphere_top_radius(frame)
	if top > 0.0:
		return top - Trajectory.radius_of(frame) + FLYBY_MARGIN_KM
	return 10.0


const FLYBY_FLOOR_KM := 1.0   # (0.3.90) the periapsis radius of a direct hit: not exactly 0, so that the course still has a direction


## (0.3.90) The lowest altitude a fly-by is planned for: just above the centre of the body (a negative altitude, as deep as minus the radius).
static func flyby_floor_alt_km(frame: String) -> float:
	return FLYBY_FLOOR_KM - Trajectory.radius_of(frame)


## (0.3.90) The warning for a fly-by altitude (km above the surface): inside the atmosphere (drag and heat) or below the surface (a hit). "" if none.
static func flyby_warning(frame: String, alt_km: float) -> String:
	var body_name := str(GameState.bodies[frame]["name"])
	if alt_km < 0.0:
		return "The course passes %.0f %s below the surface of %s: the ship will hit it." % [UnitFormat.length(-alt_km), UnitFormat.length_unit(), body_name]
	var top := atmosphere_top_radius(frame)
	if top > 0.0 and alt_km < top - Trajectory.radius_of(frame):
		return "The pass is inside the atmosphere of %s (it reaches up to %.0f %s): drag and heat act on the ship, and it may be slowed down or burn up." % [
				body_name, UnitFormat.length(top - Trajectory.radius_of(frame)), UnitFormat.length_unit()]
	return ""


## (0.3.88) Can a fly-by be planned from the state: the ship is in the space of a body (not the Sun) on an open course (a hyperbola), or on an orbit
## whose periapsis is below the top of the atmosphere or the surface (a course that leads to a crash or a burn-up)?
static func state_is_flyby_candidate(state: Dictionary) -> bool:
	var frame := str(state["frame"])
	if frame == "sun":
		return false
	var apsides := _apsides(state["r"], state["v"], Trajectory.gm_of(frame))
	if apsides.is_empty():
		return true
	return float(apsides["rp"]) < maxf(atmosphere_top_radius(frame), Trajectory.radius_of(frame))


## (0.3.99) The same for a state ({"frame", "r", "v"}): -1 where the periapsis is behind the ship or the state is not in the space of a body.
static func days_to_periapsis(state: Dictionary) -> float:
	var frame := str(state["frame"])
	if frame == "sun" or not GameState.bodies.has(frame):
		return -1.0
	return _days_to_periapsis(state["r"], state["v"], Trajectory.gm_of(frame))


## (0.3.88) Days from now until the ship passes the periapsis of the orbit through (r0, v0), or -1 on an open course when the periapsis is behind it
## (the ship is moving away).
static func _days_to_periapsis(r0: Array, v0: Array, mu: float) -> float:
	var rn := Trajectory._len(r0)
	var el := Trajectory.elements(r0, v0, mu)
	var energy := float(el["energy"])
	var h := float(el["h"])
	var e := sqrt(maxf(0.0, 1.0 + 2.0 * energy * h * h / (mu * mu)))
	var radial := Trajectory._dot(r0, v0)
	if energy >= -1e-14:
		if radial >= 0.0 or energy < 1e-14:
			return -1.0
		var a_open := mu / (2.0 * energy)
		var f := acosh(maxf(1.0, (1.0 + rn / a_open) / maxf(e, 1.0 + 1e-12)))
		var n_open := sqrt(mu / (a_open * a_open * a_open))
		return (e * sinh(f) - f) / n_open / Trajectory.DAY_S
	var a := -mu / (2.0 * energy)
	var n := sqrt(mu / (a * a * a))
	if e < 1e-9:
		return 0.0
	var ecc_anomaly := atan2(radial / (e * sqrt(mu * a)), (1.0 - rn / a) / e)
	var m0 := fposmod(ecc_anomaly - e * sin(ecc_anomaly), TAU)
	return fposmod(TAU - m0, TAU) / n / Trajectory.DAY_S


## (0.3.88) The cheapest burn at the state (r, v_old) that gives the orbit a periapsis at the radius rp (the apoapsis, or the open course, is free). The
## ship keeps its sense of rotation. The new speed has the radial part vr and the sideways part vt; a periapsis at rp needs
## vt^2 (rn^2 - rp^2) = rp^2 vr^2 + 2 mu rp (1 - rp / rn), so one number (vr) is left to choose and the burn is the shortest of the curve. On an open
## course (inbound_only) the new radial speed is inward: the periapsis is still ahead. Returns {"dv" (Array), "v_new", "score" (km/s)} or {}.
static func flyby_burn(r: Array, v_old: Array, mu: float, rp: float, inbound_only: bool) -> Dictionary:
	var rn := Trajectory._len(r)
	if rp >= rn - 1e-6:
		return {}
	var r_hat := _scale(r, 1.0 / rn)
	var h_old := float(r[0]) * float(v_old[1]) - float(r[1]) * float(v_old[0])
	var way := 1.0 if h_old > 0.0 else -1.0
	var t_hat := _scale(_rot90(r_hat), way)
	var vr0 := Trajectory._dot(v_old, r_hat)
	var vt0 := Trajectory._dot(v_old, t_hat)
	var denominator := rn * rn - rp * rp
	var k1 := rp * rp / denominator
	var k2 := 2.0 * mu * rp * (1.0 - rp / rn) / denominator
	var vmax := 3.0 * Trajectory._len(v_old) + sqrt(2.0 * mu / rn)
	var lo := -vmax
	var hi := 0.0 if inbound_only else vmax
	var best_vr := 0.0
	var best_cost := INF
	for pass_index in 2:
		var step := (hi - lo) / float(FLYBY_SPEED_SAMPLES)
		for k in FLYBY_SPEED_SAMPLES + 1:
			var vr := lo + step * float(k)
			var vt := sqrt(k1 * vr * vr + k2)
			var cost := sqrt((vr - vr0) * (vr - vr0) + (vt - vt0) * (vt - vt0))
			if cost < best_cost:
				best_cost = cost
				best_vr = vr
		var next_lo := maxf(lo, best_vr - step)
		var next_hi := minf(hi, best_vr + step)
		lo = next_lo
		hi = next_hi
	var vt_best := sqrt(k1 * best_vr * best_vr + k2)
	var v_new := Trajectory._add(_scale(r_hat, best_vr), _scale(t_hat, vt_best))
	return {"dv": Trajectory._sub(v_new, v_old), "v_new": v_new, "score": best_cost}


## (0.3.88) The same from a leg of the ship (an orbit leg, also an open course): the state is worked out like rescue_plan does.
static func flyby_plan(frame: String, segment: Dictionary, t_start: float, wanted_alt_km: float, shown_orbit: Dictionary) -> Dictionary:
	var h := 1.0 / 65536.0
	var a: Array = Kepler.position_xy(segment, t_start - h)
	var b: Array = Kepler.position_xy(segment, t_start + h)
	var k := 1.0 / (2.0 * h * Trajectory.DAY_S)
	var state := {"frame": frame, "t": t_start, "r": Kepler.position_xy(segment, t_start),
			"v": [(float(b[0]) - float(a[0])) * k, (float(b[1]) - float(a[1])) * k]}
	return flyby_plan_from_state(state, wanted_alt_km, shown_orbit)


## (0.3.88) Fly-by planning (Jon's idea of 8 December): one burn that gives the course the wanted periapsis altitude above the body the ship is
## near, at the lowest cost, with no wanted apoapsis and no axis. The burn is a mix of prograde and radial burn like the rescue burn, tried at times
## from now until the periapsis. The plan ends with the burn; the ship then flies on in free fall (GameState._finish_flyby_plan). state is
## {"frame", "t", "r", "v"}; shown_orbit is the planner's target orbit, kept in the plan so that the orbit control does not change.
static func flyby_plan_from_state(state: Dictionary, wanted_alt_km: float, shown_orbit: Dictionary) -> Dictionary:
	var frame := str(state["frame"])
	if frame == "sun":
		return {"error": "A fly-by is planned round a planet or a moon, not in the space of the Sun."}
	var body: Dictionary = GameState.bodies[frame]
	var mu := Trajectory.gm_of(frame)
	var radius := Trajectory.radius_of(frame)
	wanted_alt_km = maxf(wanted_alt_km, flyby_floor_alt_km(frame))   # (0.3.90) any altitude down to the centre of the body (Jon); a warning is made below
	var rp := radius + wanted_alt_km
	var t_start := float(state["t"])
	var r0: Array = state["r"]
	var v0: Array = state["v"]
	if Trajectory._len(r0) < radius:
		return {"error": "The ship is inside %s." % str(body["name"])}
	var days := _days_to_periapsis(r0, v0, mu)
	if days < 0.0:
		return {"error": "The ship is moving away from %s: there is no fly-by ahead." % str(body["name"])}
	var open_course := _apsides(r0, v0, mu).is_empty()
	var el := Trajectory.elements(r0, v0, mu)
	var old_dir := 1 if float(el["h"]) > 0.0 else -1
	var top := atmosphere_top_radius(frame)
	var t_to := t_start + minf(days * 0.98, FLYBY_MAX_DAYS)
	var best := {}
	var best_t := t_start
	var best_cost := INF
	var span_step := (t_to - t_start) / float(FLYBY_TIME_SAMPLES)
	for pass_index in 2:
		var from_t := t_start if pass_index == 0 else maxf(t_start, best_t - span_step)
		var to_t := t_to if pass_index == 0 else minf(t_to, best_t + span_step)
		var count := FLYBY_TIME_SAMPLES if pass_index == 0 else FLYBY_REFINE_SAMPLES
		for i in count + 1:
			var t := from_t + (to_t - from_t) * float(i) / float(maxi(count, 1))
			var rv := Trajectory.propagate(r0, v0, mu, (t - t_start) * Trajectory.DAY_S)
			if Trajectory._len(rv[0]) < maxf(radius, top) + 1.0 and t > t_start:
				continue   # (the ship is in the atmosphere by then: the burn comes before)
			var cand := flyby_burn(rv[0], rv[1], mu, rp, open_course)
			if not cand.is_empty() and float(cand["score"]) < best_cost - 1e-9:
				best_cost = float(cand["score"])
				best = cand
				best["r1"] = rv[0]
				best["v1"] = rv[1]
				best_t = t
		if best.is_empty():
			return {"error": "No burn was found that gives a fly-by at that altitude from here."}
	var r1: Array = best["r1"]
	var v1: Array = best["v1"]
	var v_new: Array = best["v_new"]
	var dv: Array = best["dv"]
	var way: Dictionary = {"cost": best_cost, "kind": "one burn", "t1": best_t, "r1": r1, "v1": v1, "v1_after": v_new,
			"how": "the cheapest mix of prograde and radial burn that gives the wanted periapsis"}
	var orbit := {"rp_alt_km": wanted_alt_km, "ra_alt_km": wanted_alt_km, "offset_deg": rad_to_deg(periapsis_angle(r1, v_new, mu)), "dir": old_dir}
	var result := _assemble(frame, mu, way, orbit, rp, rp, old_dir, old_dir, [], open_course)
	result["offset_deg"] = float(result["capture_phase_deg"])
	(result["target_orbit"] as Dictionary)["offset_deg"] = float(result["capture_phase_deg"])
	result["flyby_plan"] = true
	result["flyby_alt_km"] = wanted_alt_km
	result["warning"] = flyby_warning(frame, wanted_alt_km)   # (0.3.90) shown, but the ship can be launched
	# (the plan ends with the burn: no orbit after it. _assemble's capture leg is a circular orbit at the periapsis radius, where the ship stayed in
	# the test of 0.3.88 (Jon); the ship flies on in free fall from the state it has after the burn: GameState._finish_flyby_plan)
	result["capture_legs"] = []
	result["t_end"] = float(result["t_arr"])
	result["via_moon_orbit"] = shown_orbit   # (the orbit control keeps showing the player's orbit)
	var r_hat := _scale(r1, 1.0 / Trajectory._len(r1))
	var v_hat := _scale(v1, 1.0 / Trajectory._len(v1))
	var along := Trajectory._dot(dv, v_hat)
	var radial := Trajectory._dot(dv, r_hat)
	result["burn_note"] = "Fly-by of %s: one burn in %s (%.0f m/s: %.0f m/s along the course, %.0f m/s radially %s); the ship then passes %.0f %s above the surface, and flies on from there." % [
			str(body["name"]), _span_text(best_t - GameState.time_jd), Trajectory._len(dv) * 1000.0, along * 1000.0, absf(radial) * 1000.0,
			"outward" if radial >= 0.0 else "inward", UnitFormat.length(wanted_alt_km), UnitFormat.length_unit()]
	return result


static func _end_time(c: Dictionary) -> float:
	return float(c["t2"]) if str(c["kind"]) == "two burns" else float(c["t1"])


static func _span_text(days: float) -> String:
	return UnitFormat.duration(maxf(days, 0.0))   # (0.3.61) days, hours, minutes and seconds
