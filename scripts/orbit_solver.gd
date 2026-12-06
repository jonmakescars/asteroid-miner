class_name OrbitSolver
extends RefCounted
## Version 0.3.3 (step 4 of the build order of Prototype 3, B-065): a new orbit round the body the ship is flying round, planned
## from the STATE of the ship (position and velocity), not from the apsides of its orbit. The ship may burn at any time within one
## revolution: the solver tries one burn at every time and two burns (a tangential burn that puts the other apsis at a radius
## between the periapsis and the apoapsis of the target orbit, and the burn there), and takes the cheapest. Ported from the
## Python prototype (solver_proto/solver.py: burn_to_orbit, plan_orbit); the second burn is worked out directly (it is at the
## opposite apsis of the first ellipse), so no propagation is needed for it. All vectors are 64-bit [x, y] Arrays.
## The result is a plan in the format of the game (the same fields as MissionPlanner._plan_orbit_change): the first burn is the
## departure, the second the arrival (the "capture"), and the legs are the middle ellipse and the target orbit.

const TIME_SAMPLES := 180      # burn times tried in one revolution
const RADIUS_SAMPLES := 24     # radii of the other apsis of the two-burn solution
const REFINE_SAMPLES := 24     # burn times tried again round the best one
const MAX_HORIZON_DAYS := 40.0
const OPEN_HORIZON_DAYS := 2.0     # (0.3.19) on an open course the burn times are scanned this far ahead


static func _rot90(v: Array) -> Array:
	return [-float(v[1]), float(v[0])]


static func _scale(v: Array, k: float) -> Array:
	return [float(v[0]) * k, float(v[1]) * k]


## One burn at the position r (velocity v_old) into an orbit with periapsis rp and apoapsis ra (the angle of its periapsis is
## free), counter-clockwise (sgn = 1) or clockwise (-1). Needs rp <= |r| <= ra. Returns {"dv": [x, y], "v_new": [x, y]} (the cheaper
## of the two flight path angles) or {}.
static func burn_to_orbit(r: Array, v_old: Array, mu: float, rp: float, ra: float, sgn: float) -> Dictionary:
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
	var best_len := INF
	for side in [1.0, -1.0]:
		var v_new: Array = Trajectory._add(_scale(tangent, vt * cg), _scale(radial, float(side) * vt * sg))
		var dv: Array = Trajectory._sub(v_new, v_old)
		var length := Trajectory._len(dv)
		if length < best_len:
			best_len = length
			best = {"dv": dv, "v_new": v_new}
	return best


## The cheapest way to the orbit (rp, ra) from the state (r0, v0 at jd0) with a burn between jd0 and jd0 + horizon_days (in steps of
## `samples` from jd_from to jd_to). Returns {} or {"cost", "kind" ("one burn" or "two burns"), "t1", "r1", "v1" (before burn 1),
## "v1_after", and for two burns "t2", "r2", "v2" (before burn 2) }.
static func _scan(frame: String, state: Dictionary, mu: float, rp: float, ra: float, sgn: float, jd_from: float, jd_to: float, samples: int) -> Dictionary:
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
		var single := burn_to_orbit(r1, v1, mu, rp, ra, sgn)
		if not single.is_empty():
			var c1 := Trajectory._len(single["dv"])
			if c1 < best_cost:
				best_cost = c1
				best = {"cost": c1, "kind": "one burn", "t1": t, "r1": r1, "v1": v1, "v1_after": single["v_new"]}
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
			var second := burn_to_orbit(rb, vb, mu, rp, ra, sgn)
			if second.is_empty():
				continue
			var total := dv1 + Trajectory._len(second["dv"])
			if total < best_cost:
				best_cost = total
				best = {"cost": total, "kind": "two burns", "t1": t, "r1": r1, "v1": v1, "v1_after": v_after1,
						"t2": t + PI * sqrt(a_i * a_i * a_i / mu) / Trajectory.DAY_S, "r2": rb, "v2": vb, "v2_after": second["v_new"]}
	return best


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
	var best := _scan(frame, state, mu, rp_t, ra_t, sgn, t_earliest, t_earliest + horizon_days, TIME_SAMPLES)
	if best.is_empty():
		return {"error": "No way to that orbit was found from here."}
	var step := horizon_days / float(TIME_SAMPLES)
	var refined := _scan(frame, state, mu, rp_t, ra_t, sgn, maxf(t_earliest, float(best["t1"]) - step), float(best["t1"]) + step, REFINE_SAMPLES)
	if not refined.is_empty() and float(refined["cost"]) < float(best["cost"]):
		best = refined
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
		note = "Orbit change: two burns, the first in %s (%.0f m/s), the second %s later (%.0f m/s). The burn times are the cheapest within %s." % [
				_span_text(t1 - GameState.time_jd), dv1 * 1000.0, _span_text(t2 - t1), dv2 * 1000.0, window_text]
	else:
		note = "Orbit change: one burn in %s (%.0f m/s), the cheapest time within %s." % [_span_text(t1 - GameState.time_jd), dv1 * 1000.0, window_text]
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
	}
	result["aero"] = {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	AeroBraking._use_propulsive_capture(result)
	(result["capture_legs"] as Array)[0]["t_start"] = t2
	return result


static func _span_text(days: float) -> String:
	if days < 1.0 / 24.0:
		return "%.0f min" % maxf(0.0, days * 1440.0)
	if days < 1.0:
		return "%.1f h" % (days * 24.0)
	return "%.1f d" % days
