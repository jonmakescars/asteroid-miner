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
static func _scan(frame: String, state: Dictionary, mu: float, rp: float, ra: float, sgn: float, jd_from: float, jd_to: float, samples: int, target_axis: float = NAN) -> Dictionary:
	var best := {}
	var best_cost := INF
	var radius := Trajectory.radius_of(frame)
	var soi_limit := 0.9 * Trajectory.soi_of(frame)   # (INF for the Sun)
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
		var single := burn_to_orbit(r1, v1, mu, rp, ra, sgn, target_axis)
		if not single.is_empty():
			var c1 := float(single["score"])
			if c1 < best_cost:
				best_cost = c1
				best = {"cost": c1, "kind": "one burn", "t1": t, "r1": r1, "v1": v1, "v1_after": single["v_new"], "how": "the cheapest burn time"}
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
			if dv1 >= best_cost:
				continue
			var rb := _scale(radial, -r2)
			var vb := _scale(_rot90(_scale(rb, 1.0 / r2)), sgn * sqrt(maxf(mu * (2.0 / r2 - 1.0 / a_i), 0.0)))
			var second := burn_to_orbit(rb, vb, mu, rp, ra, sgn, target_axis)
			if second.is_empty():
				continue
			var total := dv1 + float(second["score"])
			if total < best_cost:
				best_cost = total
				best = {"cost": total, "kind": "two burns", "t1": t, "r1": r1, "v1": v1, "v1_after": v_after1,
						"t2": t + PI * sqrt(a_i * a_i * a_i / mu) / Trajectory.DAY_S, "r2": rb, "v2": vb, "v2_after": second["v_new"],
						"how": "the cheapest burn times"}
	return best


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
	var best := _scan(frame, state, mu, rp_t, ra_t, sgn, t_earliest, t_earliest + horizon_days, TIME_SAMPLES, axis_rad)
	if best.is_empty():
		return {"error": "No way to that orbit was found from here."}
	var step := horizon_days / float(TIME_SAMPLES)
	var refined := _scan(frame, state, mu, rp_t, ra_t, sgn, maxf(t_earliest, float(best["t1"]) - step), float(best["t1"]) + step, REFINE_SAMPLES, axis_rad)
	if not refined.is_empty() and float(refined["cost"]) < float(best["cost"]):
		best = refined
	# The candidates that end on the right axis, and the best of each kind (kept in the plan for the choice between time and fuel).
	var options: Array = [{"how": str(best["how"]), "cost": float(best["cost"]), "days": _end_time(best) - t_earliest}]
	if not is_nan(axis_rad):
		var seen := {}
		for cand: Dictionary in _exact_candidates(frame, state, mu, rp_t, ra_t, sgn, axis_rad, t_earliest, t_earliest + horizon_days, TIME_SAMPLES):
			var how := str(cand["how"])
			if not seen.has(how) or float(cand["cost"]) < float((seen[how] as Dictionary)["cost"]):
				seen[how] = cand
			if float(cand["cost"]) < float(best["cost"]) - 1e-9:
				best = cand
		for how in seen.keys():
			var c: Dictionary = seen[how]
			options.append({"how": str(how), "cost": float(c["cost"]), "days": _end_time(c) - t_earliest})
	print("[OrbitSolver] orbit change, %d candidate kinds (burns plus axis turn, km/s, days): %s; chosen: %s" % [options.size(), str(options), str(best["how"])])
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
		"aimable": false,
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
	AeroBraking._use_propulsive_capture(result)
	(result["capture_legs"] as Array)[0]["t_start"] = t2
	return result


static func _end_time(c: Dictionary) -> float:
	return float(c["t2"]) if str(c["kind"]) == "two burns" else float(c["t1"])


static func _span_text(days: float) -> String:
	if days < 1.0 / 24.0:
		return "%.0f min" % maxf(0.0, days * 1440.0)
	if days < 1.0:
		return "%.1f h" % (days * 24.0)
	return "%.1f d" % days
