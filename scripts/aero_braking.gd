class_name AeroBraking
extends RefCounted
## Aerobraking: slowing a ship down in the upper atmosphere of a planet instead of with a burn.
##
## A pass is simulated numerically (RK4) through an exponential atmosphere, with drag from the ship's
## ballistic coefficient (mass / (drag coefficient x area)). Heating uses the Sutton-Graves relation
## (flux = k * sqrt(density / nose radius) * speed^3); the heat load is its integral over the pass.
## Several passes at the same periapsis altitude lower the apoapsis step by step. The small burns that
## would keep the periapsis altitude between passes are ignored in this first version.
##
## The aerobraking data of a plan lives in plan["aero"]; the mission planner calls setup_plan() once, and
## the orbit view calls apply() when the player changes the number of passes or the periapsis altitude.
## Units: km, km/s, km^3/s^2 for orbits; the pass simulation works in metres internally.

const SHIP_DENSITY_KG_M3 := 300.0        # average density, to get a ship's size from its mass
const DRAG_COEFFICIENT := 1.5
const SHIELD_KG_PER_M2_CM := 3.0         # shield mass per m2 of area and cm of thickness
const SHIELD_MJ_PER_M2_CM := 15.0        # heat load a shield can take per cm of thickness
## (0.3.69) The peak deceleration (g) the hull takes: the hull acceleration limit of the ship design (it was a fixed 10 g).
static func g_limit() -> float:
	return GameState.ship_g_limit
## (0.3.79) The limits of the planner, set with the two sliders of the planner screen. The least heat shield capacity (a share of the FULL capacity of
## a new shield) that the passes leave: absolute, not a share of what is left (0.3.66 and before used 80% and 94% of the shield that was left, which let a
## worn shield go down to 1%). 0.3.68 to 0.3.78 had 20% where the ship brakes fully and 5% where it brakes only partly and finishes with propellant; now
## one limit for both (default 20%). And the least health of the ship after the passes: 100% allows no damage at all (the hull acceleration limit and
## the heat the shield can take); less lets the planner choose a plan that damages the ship, down to this health.
static var min_shield_after := 0.2
static var min_health_after := 1.0


## (0.3.79) The damage (health, 0 to 1) a plan may do: the health of the ship now less the minimum health after the passes.
static func damage_allowed() -> float:
	return maxf(GameState.ship_health - min_health_after, 0.0)


## (0.3.79) True if the heat (MJ/m2) and the peak deceleration (g) of the passes do no more damage than the minimum health allows.
static func damage_ok(passes_data: Dictionary) -> bool:
	return float(damage_result(passes_data)["damage_total"]) <= damage_allowed() + 1.0e-6


## (0.4.32) The passes of a result of run_passes or of a plan's aero dictionary as a list for GameState.damage_of_passes: one entry for each pass when it has pass_heat
## and pass_g, otherwise one entry with the total heat and the peak g (the old way).
static func passes_of(data: Dictionary) -> Array:
	var heats: Array = data.get("pass_heat", [])
	var gs: Array = data.get("pass_g", [])
	var passes: Array = []
	if not heats.is_empty() and heats.size() == gs.size():
		# (0.4.34, Jon, 0.4.32 test 4) A plan that is flown already: only the passes still to come count (the others are in the health and the shield now).
		for i in range(mini(int(data.get("taken", 0)), heats.size()), heats.size()):
			passes.append({"heat": float(heats[i]), "g": float(gs[i]), "count": 1})
	else:
		passes.append({"heat": float(data.get("heat", 0.0)), "g": float(data.get("peak_g", 0.0)), "count": 1})
	return passes


## (0.4.32) What the passes do to the ship as it is now (GameState.damage_of_passes): the prediction of the planner and the text of the plan.
static func damage_result(data: Dictionary) -> Dictionary:
	return GameState.damage_of_passes(passes_of(data), GameState.shield_used_mj_m2, GameState.ship_health, shield_capacity_mj_m2(GameState.ship_shield_cm), g_limit())
const MAX_PASSES := 20                   # (0.3.21: was 64) the most passes the player can ask for (text box) and the planner tries
const PASS_COUNTS := [1, 2, 3, 4, 6, 8, 12, 16, 20]   # tried in this order by the planner
const SEARCH_DT := 2.0                   # time step (s) for searching
const FINAL_DT := 1.0                    # time step (s) for the numbers that are shown
const INTERFACE_DENSITY := 1.0e-8        # the pass starts where the density is this small (kg/m3)
const G0 := 9.80665
const BAND_KM := 8.0                     # the periapsis slider covers this far above and below the setting

static var reserve_kms := 0.0   # (0.2.18) propellant kept back for a later stage of the route (the second stage of a plan via a planet), km/s
static var _acc := PackedFloat64Array([0.0, 0.0, 0.0])   # scratch: radial accel, tangential accel, drag accel
## (0.3.21, step 6) What the next plan of the new solver should do about aerobraking (read and reset by plan_with_aero): {"mode"} is "auto"
## (the planner's suggestion, if it is cheaper), "force_auto" (the suggestion, even if it is not cheaper: the player switched
## aerobraking on; the Auto button uses "auto"), "manual" (with "n" passes and the periapsis altitude "h_km", or -1 to find the altitude for n passes) or "off". The
## orbit view sets it before it plans and resets it (to "auto") when the plan is shown.
static var request := {"mode": "auto"}


# ---------------------------------------------------------------- ship size and shield

## Frontal area (m2) of a ship of a given mass: a sphere of average density.
static func area_for_mass(mass_kg: float) -> float:
	var volume := mass_kg / SHIP_DENSITY_KG_M3
	var radius := pow(3.0 * volume / (4.0 * PI), 1.0 / 3.0)
	return PI * radius * radius


static func shield_mass_kg(thickness_cm: float, area_m2: float) -> float:
	return thickness_cm * SHIELD_KG_PER_M2_CM * area_m2


static func shield_capacity_mj_m2(thickness_cm: float) -> float:
	return thickness_cm * SHIELD_MJ_PER_M2_CM


## Altitude (km) where a pass starts.
static func interface_altitude_km(atmosphere: Dictionary) -> float:
	return float(atmosphere["scale_height_km"]) * log(float(atmosphere["surface_density_kg_m3"]) / INTERFACE_DENSITY)


# ---------------------------------------------------------------- one pass

## Accelerations for the state (r, radial speed, tangential speed), in m and m/s: fills _acc.
static func _accel(r: float, vr: float, vt: float, mu: float, radius: float, rho0: float, scale_h: float, beta: float) -> void:
	var v := sqrt(vr * vr + vt * vt)
	var rho := rho0 * exp(-(r - radius) / scale_h)
	var drag := rho * v * v / (2.0 * beta)
	_acc[0] = -mu / (r * r) + vt * vt / r - drag * vr / v
	_acc[1] = -vr * vt / r - drag * vt / v
	_acc[2] = drag


## One pass through the atmosphere. The orbit before the pass has the specific energy energy (km2/s2) and its
## periapsis at periapsis_altitude_km. Returns {"crash": true} if the ship hits the ground or cannot leave the
## atmosphere again (it slows down too much), otherwise
## {"energy", "heat_mj_m2", "peak_g", "peak_flux_mw_m2", "seconds"} with the energy after the pass.
static func simulate_pass(gm: float, radius_km: float, atmosphere: Dictionary, periapsis_altitude_km: float,
		energy: float, beta: float, nose_radius_m: float, dt: float) -> Dictionary:
	var mu := gm * 1.0e9
	var radius := radius_km * 1000.0
	var rho0 := float(atmosphere["surface_density_kg_m3"])
	var scale_h := float(atmosphere["scale_height_km"]) * 1000.0
	var r0 := radius + interface_altitude_km(atmosphere) * 1000.0
	var rp := radius + periapsis_altitude_km * 1000.0
	if rp >= r0:
		return {"energy": energy, "heat_mj_m2": 0.0, "peak_g": 0.0, "peak_flux_mw_m2": 0.0, "seconds": 0.0}
	var e_si := energy * 1.0e6
	var vp := sqrt(2.0 * (e_si + mu / rp))
	var ang_mom := rp * vp
	var v0 := sqrt(2.0 * (e_si + mu / r0))
	var vt := ang_mom / r0
	var vr := -sqrt(maxf(v0 * v0 - vt * vt, 0.0))
	var r := r0
	var heat := 0.0
	var peak_g := 0.0
	var peak_flux := 0.0
	var seconds := 0.0
	for _step in int(30000.0 / dt):
		_accel(r, vr, vt, mu, radius, rho0, scale_h, beta)
		var a1r := _acc[0]
		var a1t := _acc[1]
		peak_g = maxf(peak_g, _acc[2] / G0)
		var v := sqrt(vr * vr + vt * vt)
		var flux := 1.7415e-4 * sqrt(rho0 * exp(-(r - radius) / scale_h) / nose_radius_m) * v * v * v
		peak_flux = maxf(peak_flux, flux)
		heat += flux * dt
		var h2 := 0.5 * dt
		_accel(r + h2 * vr, vr + h2 * a1r, vt + h2 * a1t, mu, radius, rho0, scale_h, beta)
		var a2r := _acc[0]
		var a2t := _acc[1]
		var k2r := vr + h2 * a1r
		_accel(r + h2 * k2r, vr + h2 * a2r, vt + h2 * a2t, mu, radius, rho0, scale_h, beta)
		var a3r := _acc[0]
		var a3t := _acc[1]
		var k3r := vr + h2 * a2r
		_accel(r + dt * k3r, vr + dt * a3r, vt + dt * a3t, mu, radius, rho0, scale_h, beta)
		var a4r := _acc[0]
		var a4t := _acc[1]
		var k4r := vr + dt * a3r
		var new_r := r + dt / 6.0 * (vr + 2.0 * k2r + 2.0 * k3r + k4r)
		var new_vr := vr + dt / 6.0 * (a1r + 2.0 * a2r + 2.0 * a3r + a4r)
		var new_vt := vt + dt / 6.0 * (a1t + 2.0 * a2t + 2.0 * a3t + a4t)
		r = new_r
		vr = new_vr
		vt = new_vt
		seconds += dt
		if r < radius:
			return {"crash": true}
		if r >= r0 and vr > 0.0:
			break
	if r < r0:
		return {"crash": true}   # still in the atmosphere after the time limit: the ship cannot leave it
	var speed := sqrt(vr * vr + vt * vt)
	return {
		"energy": (0.5 * speed * speed - mu / r) / 1.0e6,
		"heat_mj_m2": heat / 1.0e6,
		"peak_g": peak_g,
		"peak_flux_mw_m2": peak_flux / 1.0e6,
		"seconds": seconds,
	}


## Apoapsis radius (km) of the orbit with the periapsis radius rp and the specific energy energy. A huge
## number means the ship still has escape energy; 0 means the orbit would be below the periapsis (too deep).
static func apoapsis_from_energy(gm: float, rp: float, energy: float) -> float:
	if energy >= 0.0:
		return 1.0e12
	var ra := 2.0 * (-gm / (2.0 * energy)) - rp
	return ra if ra >= rp else 0.0


# ---------------------------------------------------------------- several passes

## ctx: {gm, radius, atmosphere, ra_t (apoapsis radius of the target orbit, the goal of the passes), energy
## (before the first pass), beta, nose, shield_left_mj_m2, shield_capacity_mj_m2}.
## Runs n passes at the periapsis altitude h_km. Returns {"status", "heat", "peak_g", "peak_flux", "ras"
## (apoapsis after each pass, km), "seconds" (the time spent in the atmosphere), "ra"}. The status is "ok",
## "escape" (the ship is still too fast to be captured) or "too_slow" (the ship slows down so much that it
## cannot leave the atmosphere again, or crashes).
static func run_passes(ctx: Dictionary, h_km: float, n: int, dt: float) -> Dictionary:
	var gm := float(ctx["gm"])
	var rp := float(ctx["radius"]) + h_km
	var energy := float(ctx["energy"])
	var heat := 0.0
	var peak_g := 0.0
	var peak_flux := 0.0
	var seconds := 0.0
	var pass_heat: Array = []   # (0.4.32) the heat and the peak g of each pass
	var pass_g: Array = []
	var ras: Array = []
	var status := "ok"
	var ra := 1.0e12
	var budget := float(ctx.get("burn_budget_kms", 0.0))   # (B-044) propellant for burns right after a pass, km/s
	var assist := 0.0
	var burns: Array = []
	for _i in n:
		var pass_result := simulate_pass(gm, float(ctx["radius"]), ctx["atmosphere"], h_km, energy,
				float(ctx["beta"]), float(ctx["nose"]), dt)
		if pass_result.has("crash"):
			status = "too_slow"
			ra = 0.0
			break
		energy = float(pass_result["energy"])
		heat += float(pass_result["heat_mj_m2"])
		peak_g = maxf(peak_g, float(pass_result["peak_g"]))
		pass_heat.append(float(pass_result["heat_mj_m2"]))
		pass_g.append(float(pass_result["peak_g"]))
		peak_flux = maxf(peak_flux, float(pass_result["peak_flux_mw_m2"]))
		seconds += float(pass_result["seconds"])
		ra = apoapsis_from_energy(gm, rp, energy)
		ras.append(ra)
		if ra <= 0.0:
			status = "too_slow"
			break
		if _i < n - 1 and ra >= float(ctx.get("soi_km", 1.0e11)):
			# B-044: the pass would throw the ship out of the space of the body. A short retrograde burn at the periapsis
			# (still at the exit of the atmosphere) lowers the apoapsis so that the next pass follows, if the tanks allow it.
			var cap_ra := maxf(0.25 * float(ctx.get("soi_km", 1.0e11)), float(ctx["ra_t"]))
			var v_now := sqrt(maxf(2.0 * (energy + gm / rp), 0.0))
			var energy_cap := -gm / (rp + cap_ra)
			var v_cap := sqrt(maxf(2.0 * (energy_cap + gm / rp), 0.0))
			var burn := v_now - v_cap
			if burn > 0.0 and burn <= budget - assist:
				assist += burn
				burns.append(burn)
				energy = energy_cap
				ra = cap_ra
				ras[ras.size() - 1] = cap_ra
			else:
				status = "escape"   # (the ship leaves the space of the body and never comes back for the next pass)
				break
	if status == "ok" and ra >= 1.0e11:
		status = "escape"
	return {"status": status, "heat": heat, "peak_g": peak_g, "peak_flux": peak_flux, "ras": ras, "pass_heat": pass_heat, "pass_g": pass_g,
			"seconds": seconds, "ra": ra, "energy": energy, "burn_dv": assist, "burns": burns}


## How far the result is from the goal: positive = the apoapsis is still above the target (braking missing),
## negative = the ship has slowed down too much.
static func _excess(result: Dictionary, ra_t: float) -> float:
	match str(result["status"]):
		"escape":
			return 1.0e12
		"too_slow":
			return -1.0
		_:
			return float(result["ra"]) - ra_t


## The periapsis altitude (km) at which n passes end with the apoapsis at (just above) the target apoapsis, or
## -1 if even the lowest allowed periapsis does not brake enough.
static func find_altitude(ctx: Dictionary, n: int, dt: float) -> float:
	var atmosphere: Dictionary = ctx["atmosphere"]
	var low := float(atmosphere["min_periapsis_altitude_km"])
	var high := interface_altitude_km(atmosphere) - 1.0
	var ra_t := float(ctx["ra_t"])
	if _excess(run_passes(ctx, low, n, dt), ra_t) > 0.0:
		return -1.0
	for _i in 12:
		var middle := 0.5 * (low + high)
		if _excess(run_passes(ctx, middle, n, dt), ra_t) > 0.0:
			high = middle
		else:
			low = middle
	return high


## The planner's suggestion: the fewest passes that stay within the shield's heat budget and the g limit.
## Heat grows with the number of passes while the g load falls, so the search stops at the first count that
## works, or gives up when the heat budget is already exceeded. Returns {"n", "h_km"} or {} if there is none.
## (0.3.68) The heat (MJ/m2) the shield can take if `floor_share` of its full capacity must be left afterwards.
static func heat_allowed(ctx: Dictionary, floor_share: float) -> float:
	var left := float(ctx["shield_left_mj_m2"])
	if float(ctx["shield_capacity_mj_m2"]) <= 0.0:
		floor_share = 0.0   # (0.3.80) a ship without a heat shield has none to keep: only the damage limit (minimum health) counts
	var allowed := maxf(0.0, left - floor_share * float(ctx["shield_capacity_mj_m2"]))
	# (0.3.79) With no shield to keep, heat above what the shield has left damages the hull (GameState.aerobraking_damage): the damage that the
	# minimum health allows pays for it. (Together with the g load: damage_ok() makes the final check.)
	var damage := damage_allowed()
	if floor_share <= 0.0 and damage > 0.0:
		allowed = left + damage * maxf(left, GameState.HULL_HEAT_MJ_M2)   # (0.4.32 the continuous formula; the passes one after the other are never milder than this lump)
	return allowed


## (0.3.69) True where the aerobraking part of a plan works out: switched on, a good outcome, within the hull acceleration limit and the shield floor
## (min_shield_after) and within the damage the minimum health allows. Used by the planners to leave an option out of the grid whose aerobraking does not.
static func plan_works(aero: Dictionary) -> bool:
	if not bool(aero.get("enabled", false)) or str(aero.get("outcome", "ok")) != "ok":
		return false
	var shield_ok := shield_capacity_mj_m2(GameState.ship_shield_cm) <= 0.0 or float(aero.get("shield_after", 1.0)) >= min_shield_after - 1.0e-6   # (0.3.80 no shield: nothing to keep)
	return damage_ok(aero) and shield_ok


## (0.3.66) With stretch the search goes on where the heat budget (80%) is exceeded: suggest_stretched().
static func suggest(ctx: Dictionary, stretch := false) -> Dictionary:
	var allowed := heat_allowed(ctx, min_shield_after)
	for n_value in PASS_COUNTS:
		var n: int = n_value
		var h := find_altitude(ctx, n, SEARCH_DT)
		if h < 0.0:
			continue
		var result := run_passes(ctx, h, n, SEARCH_DT)
		if str(result["status"]) != "ok":
			continue
		if float(result["heat"]) > allowed:
			break
		if damage_ok(result):
			return {"n": n, "h_km": h}
	if stretch:
		return suggest_stretched(ctx)
	return {}


## (0.3.80) The plan for aerobraking that the player switched on where no suggestion keeps the limits (a ship without a heat shield, a used-up shield,
## limits that are too tight): the plan that damages the ship least, as far as the propellant pays for the burns after the passes. (0.3.81: 0.3.80 took
## full braking at the fewest passes, which is the same deep pass that a ship with a shield would fly: Jon, 0.3.80 test: Moon to Earth, 77 km, one pass.)
## For every pass count the periapsis altitudes from the one that brakes fully up to the top of the atmosphere are tried (the higher, the less heat and the
## more propellant for the burns afterwards), then the best one is refined. {"n", "h_km", "damage", "dv"} or {}.
const LEAST_DAMAGE_SAMPLES := 6
const LEAST_DAMAGE_REFINE_STEPS := 6


static func suggest_least_damage(ctx: Dictionary) -> Dictionary:
	var atmosphere: Dictionary = ctx["atmosphere"]
	var h_floor := float(atmosphere["min_periapsis_altitude_km"])
	var h_top := interface_altitude_km(atmosphere) - 1.0
	var budget := float(ctx.get("burn_budget_kms", INF))
	var best := {}
	for n_value in PASS_COUNTS:
		var n: int = n_value
		var h_full := find_altitude(ctx, n, SEARCH_DT)
		var low := h_full if h_full >= 0.0 else h_floor
		for k in LEAST_DAMAGE_SAMPLES + 1:
			var option := _damage_option(ctx, n, low + (h_top - low) * float(k) / float(LEAST_DAMAGE_SAMPLES), budget)
			if not option.is_empty() and _less_damage(option, best):
				best = option
	if best.is_empty():
		return best
	# the highest periapsis (least damage) between the best sample and the next one that the propellant pays for
	var lo := float(best["h_km"])
	var hi := minf(h_top, lo + (h_top - h_floor) / float(LEAST_DAMAGE_SAMPLES))
	for _i in LEAST_DAMAGE_REFINE_STEPS:
		var mid := 0.5 * (lo + hi)
		var option := _damage_option(ctx, int(best["n"]), mid, budget)
		if not option.is_empty() and float(option["damage"]) <= float(best["damage"]) + 1.0e-9:
			lo = mid
			best = option
		else:
			hi = mid
	return best


## (0.3.81) n passes at the periapsis altitude h: {"n", "h_km", "damage", "dv"} (dv: the burns after the passes), or {} if the ship cannot leave the
## atmosphere or the burns do not fit the propellant.
static func _damage_option(ctx: Dictionary, n: int, h: float, budget: float) -> Dictionary:
	var result := run_passes(ctx, h, n, SEARCH_DT)
	var status := str(result["status"])
	if status == "too_slow":
		return {}
	var gm := float(ctx["gm"])
	var radius := float(ctx["radius"])
	var ra_t := float(ctx["ra_t"])
	var rp_t := float(ctx.get("rp_t", ra_t))
	var cost := float(result.get("burn_dv", 0.0))
	if status == "ok":
		cost += final_dv(gm, radius + h, float(result["ra"]), rp_t, ra_t)
	else:
		cost += escape_capture_dv(gm, radius + h, float(result["energy"]), rp_t, ra_t)
	if cost > budget:
		return {}
	return {"n": n, "h_km": h, "damage": float(damage_result(result)["damage_total"]), "dv": cost}


## (0.3.81) Less damage first; with the same damage the cheaper plan in propellant.
static func _less_damage(option: Dictionary, best: Dictionary) -> bool:
	if best.is_empty():
		return true
	var d := float(option["damage"]) - float(best["damage"])
	if d < -1.0e-9:
		return true
	return absf(d) <= 1.0e-9 and float(option["dv"]) < float(best["dv"])


## (0.3.66) Partial aerobraking, for the arrivals that full braking (down to the target apoapsis) cannot do within the heat budget: for each
## number of passes the periapsis is raised until the heat leaves at least min_shield_after of the full capacity (and the damage limit is kept), and the ship
## leaves the passes with an apoapsis above the target one; the burns after the passes (the apoapsis, then the periapsis) do the rest, with
## propellant. The count of passes with the least propellant for those burns is returned: {"n", "h_km", "dv", "partial": true}, or {} if none works
## (no shield, too fast even for that, burns do not fit the propellant).
static func suggest_stretched(ctx: Dictionary) -> Dictionary:
	# (0.3.79) One floor (the slider of the planner screen). 0.3.70 to 0.3.78 tried 20% first and only then 5%.
	return _stretched_to_floor(ctx, min_shield_after)


static func _stretched_to_floor(ctx: Dictionary, floor_share: float) -> Dictionary:
	var allowed := heat_allowed(ctx, floor_share)
	if allowed <= 0.0:
		return {}
	var atmosphere: Dictionary = ctx["atmosphere"]
	var low := float(atmosphere["min_periapsis_altitude_km"])
	var high := interface_altitude_km(atmosphere) - 1.0
	var gm := float(ctx["gm"])
	var radius := float(ctx["radius"])
	var ra_t := float(ctx["ra_t"])
	var rp_t := float(ctx.get("rp_t", ra_t))
	var budget := float(ctx.get("burn_budget_kms", INF))
	var best := {}
	var best_cost := INF
	for n_value in PASS_COUNTS:
		var n: int = n_value
		var top := run_passes(ctx, high, n, SEARCH_DT)
		if str(top["status"]) == "too_slow" or float(top["heat"]) > allowed:
			continue
		var h := high
		var bottom := run_passes(ctx, low, n, SEARCH_DT)
		if str(bottom["status"]) != "too_slow" and float(bottom["heat"]) <= allowed:
			h = low
		else:
			var lo := low
			var hi := high
			for _i in 12:
				var mid := 0.5 * (lo + hi)
				var r := run_passes(ctx, mid, n, SEARCH_DT)
				if str(r["status"]) == "too_slow" or float(r["heat"]) > allowed:
					lo = mid
				else:
					hi = mid
			h = hi
		var result := run_passes(ctx, h, n, SEARCH_DT)
		var status := str(result["status"])
		if status == "too_slow" or float(result["heat"]) > allowed or not damage_ok(result):
			continue
		var cost := float(result.get("burn_dv", 0.0))
		if status == "ok":
			cost += final_dv(gm, radius + h, float(result["ra"]), rp_t, ra_t)
		else:
			cost += escape_capture_dv(gm, radius + h, float(result["energy"]), rp_t, ra_t)
		if cost > budget or cost >= best_cost:
			continue
		best_cost = cost
		best = {"n": n, "h_km": h, "dv": cost, "partial": true}
	return best


# ---------------------------------------------------------------- burns after the passes

## Speed at the apoapsis (radius r2) of the ellipse with the periapsis radius r1 and the apoapsis radius r2.
static func _speed_at_apoapsis(gm: float, r1: float, r2: float) -> float:
	return sqrt(2.0 * gm * r1 / (r2 * (r1 + r2)))


## Speed at the periapsis (radius r1) of the same ellipse.
static func _speed_at_periapsis(gm: float, r1: float, r2: float) -> float:
	return sqrt(2.0 * gm * r2 / (r1 * (r1 + r2)))


## Delta-v (km/s) from the orbit after the passes (periapsis rp in the atmosphere, apoapsis ra) to the target
## orbit (rp_t, ra_t). If ra reaches rp_t: raise the periapsis to rp_t at the apoapsis, then move the apoapsis
## to ra_t at the new periapsis. Otherwise first raise the apoapsis to ra_t at the periapsis, then the
## periapsis at the new apoapsis.
## True if the apoapsis is set to the target apoapsis with a burn right after the last pass (at the periapsis),
## and the periapsis raised half an orbit later at the new apoapsis. That is the case when the passes leave the
## apoapsis below the target periapsis, or above the target apoapsis: the ship does not coast out to a far
## apoapsis and come back first.
static func burns_at_once(ra: float, rp_t: float, ra_t: float) -> bool:
	return ra < rp_t or ra > ra_t * 1.005


static func final_dv(gm: float, rp: float, ra: float, rp_t: float, ra_t: float) -> float:
	if not burns_at_once(ra, rp_t, ra_t):
		var raise_periapsis := absf(_speed_at_apoapsis(gm, rp_t, ra) - _speed_at_apoapsis(gm, rp, ra))
		var move_apoapsis := absf(_speed_at_periapsis(gm, rp_t, ra_t) - _speed_at_periapsis(gm, rp_t, ra))
		return raise_periapsis + move_apoapsis
	var raise_apoapsis := absf(_speed_at_periapsis(gm, rp, ra_t) - _speed_at_periapsis(gm, rp, ra))
	var raise_periapsis_later := absf(_speed_at_apoapsis(gm, rp_t, ra_t) - _speed_at_apoapsis(gm, rp, ra_t))
	return raise_apoapsis + raise_periapsis_later


## Delta-v (km/s) of the burns that capture a ship that leaves the last aerobraking pass still too fast (specific
## energy energy_after, km2/s2, above zero): at the periapsis right after the pass the apoapsis is set to the target
## apoapsis, and half an orbit later the periapsis is raised to the target periapsis.
static func escape_capture_dv(gm: float, rp: float, energy_after: float, rp_t: float, ra_t: float) -> float:
	var exit_speed := sqrt(maxf(2.0 * (energy_after + gm / rp), 0.0))
	var set_apoapsis := absf(_speed_at_periapsis(gm, rp, ra_t) - exit_speed)
	var raise_periapsis_later := absf(_speed_at_apoapsis(gm, rp_t, ra_t) - _speed_at_apoapsis(gm, rp, ra_t))
	return set_apoapsis + raise_periapsis_later


static func _period_days(gm: float, a_km: float) -> float:
	return TAU * sqrt(a_km * a_km * a_km / gm) / 86400.0


## direction: 1 counter-clockwise, -1 clockwise. mean_anomaly_deg counts in the direction of travel; a clockwise segment
## stores it (and the mean motion) with the opposite sign (see Kepler.direction).
static func _ellipse(gm: float, rp: float, ra: float, epoch_jd: float, axis_deg: float, mean_anomaly_deg: float, direction := 1) -> Dictionary:
	var a := 0.5 * (rp + ra)
	return {
		"epoch_jd": epoch_jd,
		"semi_major_axis_km": a,
		"eccentricity": (ra - rp) / (ra + rp),
		"longitude_of_ascending_node_deg": 0.0,
		"argument_of_periapsis_deg": axis_deg,
		"mean_anomaly_deg": mean_anomaly_deg * float(direction),
		"mean_motion_deg_per_day": TransferPlanner.mean_motion_deg_per_day(gm, a) * float(direction),
	}


## The direction of the orbit the plan ends in: 1 counter-clockwise, -1 clockwise.
static func orbit_dir(plan: Dictionary) -> int:
	return -1 if int(plan.get("orbit_dir", 1)) < 0 else 1


# ---------------------------------------------------------------- the plan's aerobraking data

## An orbit change at the body the ship is at (MissionPlanner._plan_orbit_change) can come in two variants: two propulsive
## burns, or a burn at the apoapsis that lowers the periapsis into the atmosphere followed by aerobraking passes. The plan
## holds both in plan["orbit_variants"] ({"propulsive": {...}, "aero": {...}}, the fields below) and switches the fields of
## the one in use into the plan itself, so that all the other code sees an ordinary plan.
const VARIANT_KEYS := ["t_dep", "t_arr", "flight_days", "dv_departure", "transfer_segment", "arrival_energy",
		"capture_phase_deg", "dv_capture", "capture_anomaly"]


## The aerobraking variant of an orbit change: the burn at the apoapsis of the current orbit (rp, ra) lowers the periapsis
## to altitude h_km, where the passes happen half an orbit later. If the target orbit runs the other way round, the ship is
## turned round at that burn (the speeds add up). inputs: gm, radius, rp, ra, rp_t, ra_t, t_burn, axis, old_dir, new_dir.
static func orbit_aero_variant(inputs: Dictionary, h_km: float) -> Dictionary:
	var gm := float(inputs["gm"])
	var rp := float(inputs["rp"])
	var ra := float(inputs["ra"])
	var rp_mid := float(inputs["radius"]) + h_km
	var t_burn := float(inputs["t_burn"])
	var before := _speed_at_apoapsis(gm, rp, ra)
	var after := _speed_at_apoapsis(gm, rp_mid, ra)
	var dv := before + after if int(inputs["new_dir"]) != int(inputs["old_dir"]) else absf(after - before)
	var half_days := _period_days(gm, 0.5 * (rp_mid + ra)) * 0.5
	return {
		"t_dep": t_burn,
		"t_arr": t_burn + half_days,
		"flight_days": half_days,
		"dv_departure": dv,
		"transfer_segment": _ellipse(gm, rp_mid, ra, t_burn, float(inputs["axis"]), 180.0, int(inputs["new_dir"])),
		"arrival_energy": -gm / (rp_mid + ra),
		"capture_phase_deg": float(inputs["axis"]),
		"dv_capture": final_dv(gm, rp_mid, ra, float(inputs["rp_t"]), float(inputs["ra_t"])),
		"capture_anomaly": 0.0,
	}


static func select_orbit_variant(plan: Dictionary, with_aerobraking: bool, h_km := -1.0) -> void:
	if not plan.has("orbit_variants"):
		return
	var variants: Dictionary = plan["orbit_variants"]
	if with_aerobraking and h_km > 0.0:
		variants["aero"] = orbit_aero_variant(variants["aero_inputs"], h_km)   # (the periapsis the burn sets is the one of the passes)
	var chosen: Dictionary = variants["aero"] if with_aerobraking else variants["propulsive"]
	for key in VARIANT_KEYS:
		var value = chosen[key]
		plan[key] = (value as Dictionary).duplicate(true) if value is Dictionary else value
	plan["aero_variant"] = with_aerobraking
	if plan.has("flight_legs"):
		OrbitSolver.add_flight_legs(plan)   # (0.3.55) the leg of the flight follows the transfer orbit of the variant


## Prepares plan["aero"] for a plan made by MissionPlanner (which provides rp_t, ra_t, offset_deg,
## arrival_energy, capture_phase_deg, gm_target and dv_capture) and switches the suggestion on if there is one. With known ({"n", "h_km"},
## 0.3.21) that setting is used in place of the planner's suggestion (which takes long to search for).
static func setup_plan(plan: Dictionary, known := {}) -> void:
	var target: Dictionary = GameState.bodies[plan["target_id"]]
	var aero := {"available": false, "enabled": false, "outcome": "ok", "message": ""}
	plan["aero"] = aero
	select_orbit_variant(plan, false)   # (the propulsive orbit change, if this is an orbit change)
	_use_propulsive_capture(plan)
	if not (target.get("atmosphere") is Dictionary):
		return
	# (0.3.42) A ship without a heat shield can still aerobrake (an emergency to save propellant): it is off by default and the plan warns
	# about the damage. Nothing is suggested (the shield left is 0), so the capture is propulsive until the player switches it on.
	var atmosphere: Dictionary = target["atmosphere"]
	var area := GameState.ship_shield_area_m2
	if area <= 0.0:
		area = area_for_mass(GameState.ship_mass_after_departure(0.0))   # (the frontal area of a ship that has no shield design)
	# The numbers of the aerobraking variant (an orbit change has its own departure and arrival for it), else the plan's own.
	var work := plan
	if plan.has("orbit_variants"):
		work = plan.duplicate()
		var variant: Dictionary = plan["orbit_variants"]["aero"]
		for key in VARIANT_KEYS:
			work[key] = variant[key]
	var propulsive_total := float(plan["dv_departure"]) + float(plan["dv_arrival"])   # (an orbit change is compared as a whole)
	var mass := GameState.ship_mass_after_departure(float(work["dv_departure"]))
	var ctx := {
		"gm": float(plan["gm_target"]), "radius": float(target["radius_km"]), "atmosphere": atmosphere,
		"ra_t": float(plan["ra_t"]), "rp_t": float(plan["rp_t"]), "energy": float(work["arrival_energy"]),
		"soi_km": GameState.context_radius_km(str(plan["target_id"]), float(work["t_arr"])),
		"burn_budget_kms": maxf(0.0, _dv_available() - float(work["dv_departure"])),
		"beta": mass / (DRAG_COEFFICIENT * area), "nose": sqrt(area / PI),
		"shield_left_mj_m2": GameState.shield_left_mj_m2(),
		"shield_capacity_mj_m2": shield_capacity_mj_m2(GameState.ship_shield_cm),
	}
	aero["available"] = true
	aero["ctx"] = ctx
	aero["h_min_km"] = float(atmosphere["min_periapsis_altitude_km"])
	aero["h_max_km"] = interface_altitude_km(atmosphere) - 1.0
	if float(work["arrival_energy"]) <= -float(plan["gm_target"]) / (float(plan["rp_t"]) + float(plan["ra_t"])):
		# B-037: the arrival orbit has less energy than the target orbit (for example from a moon up to a higher orbit round
		# its planet): aerobraking only takes energy away, so there is nothing for it to do.
		aero["n"] = 1
		aero["h_km"] = maxf(find_altitude(ctx, 1, SEARCH_DT), float(aero["h_min_km"]))
		center_band(aero, float(aero["h_km"]))
		aero["message"] = "The target orbit has more energy than the orbit the ship arrives on, so aerobraking cannot help here and the capture is propulsive. You can still switch aerobraking on."
		aero["off_reason"] = aero["message"]
		return
	var suggestion: Dictionary = known if not known.is_empty() else suggest(ctx, not bool(plan.get("orbit_change", false)))
	if suggestion.is_empty():
		aero["n"] = 1
		aero["h_km"] = maxf(find_altitude(ctx, 1, SEARCH_DT), float(aero["h_min_km"]))
		center_band(aero, float(aero["h_km"]))
		aero["message"] = "Aerobraking cannot be done within your limits (the heat shield keeps at least %.0f%% of its full capacity, the ship keeps at least %.0f%% health), so the capture is propulsive. You can lower the limits or switch aerobraking on anyway." % [min_shield_after * 100.0, min_health_after * 100.0]
		if GameState.ship_shield_cm <= 0.0:
			aero["message"] = "The ship has no heat shield, so the capture is propulsive. You can switch aerobraking on in an emergency: the planner then chooses the plan that damages the ship least (as high in the atmosphere as the propellant allows), and the plan shows how much damage that is. Or lower \"Keep health\": the planner then accepts the damage on its own."
		aero["off_reason"] = aero["message"]
		return
	var propulsive_dv := float(plan["dv_capture"]) + axis_turn_dv(plan)   # (the propulsive capture; the plan itself may be a fly-by without it)
	apply(plan, true, int(suggestion["n"]), float(suggestion["h_km"]), true)
	var not_cheaper := float(plan["dv_arrival"]) >= propulsive_dv - 1.0e-6
	if plan.has("orbit_variants"):
		not_cheaper = float(plan["dv_departure"]) + float(plan["dv_arrival"]) >= propulsive_total - 1.0e-6
	if bool(aero["enabled"]) and str(aero["outcome"]) == "ok" and not_cheaper:
		# B-037: suggested only when it is cheaper than the purely propulsive plan.
		apply(plan, false, int(suggestion["n"]), float(suggestion["h_km"]), true)
		aero["message"] = "Aerobraking would not save any propellant here, so the capture is propulsive. You can still switch aerobraking on."
		aero["off_reason"] = aero["message"]
	elif bool(aero["enabled"]) and str(aero["outcome"]) == "ok" and not damage_ok(aero):
		# (0.3.69) The suggestion that the search found (coarser time step, another ship mass) turns out above the hull acceleration limit when it is
		# calculated for the plan: the default plan never damages the ship, the capture is propulsive (aerobraking can still be switched on).
		var peak := float(aero["peak_g"])
		apply(plan, false, int(suggestion["n"]), float(suggestion["h_km"]), true)
		aero["message"] = "Aerobraking at this arrival would decelerate the ship by %.1f g (hull acceleration limit %.1f g) and damage it more than the minimum health you set allows, so the capture is propulsive. You can still switch aerobraking on." % [peak, g_limit()]
		aero["off_reason"] = aero["message"]


## (0.3.65) For the grid of options of a transfer (TransferSolver): which arrival energies (km2/s2, v_inf^2 / 2) can the ship aerobrake into the
## target orbit, and what does the capture cost for each. Up to e_full the passes brake the ship down to the target apoapsis within the heat budget
## (the shield floor of the planner screen) and the damage limit (the same test as suggest()), and the capture is the small burn after the passes (periapsis in the middle of the usable
## layer). (0.3.66) Above it, up to e_max, the periapsis is raised so that the shield keeps its floor (suggest_stretched) and the burns after the
## passes cost more; the price is interpolated between a few points (knots: [energy, km/s]). {} where aerobraking does not apply: no atmosphere,
## switched off, no arrival that the shield can take. The limits are found by bisection (suggest() is the expensive part, about 14 calls at most);
## `dep_ref_kms` (the cheapest departure of the grid) gives the ship mass, the largest of the options, so the limits err on the safe side. The
## plan that follows still checks the option it chose.
static func grid_limit(target_id: String, rp_t: float, ra_t: float, e_lo: float, e_hi: float, dep_ref_kms: float, jd: float) -> Dictionary:
	var target: Dictionary = GameState.bodies[target_id]
	if not (target.get("atmosphere") is Dictionary) or str(request.get("mode", "auto")) == "off":
		return {}
	var atmosphere: Dictionary = target["atmosphere"]
	var gm := Trajectory.gm_of(target_id)
	var radius := float(target["radius_km"])
	if e_hi < -gm / (rp_t + ra_t):
		return {}   # (the target orbit has more energy than any arrival: nothing to brake)
	var area := GameState.ship_shield_area_m2
	if area <= 0.0:
		area = area_for_mass(GameState.ship_mass_after_departure(0.0))
	var mass := GameState.ship_mass_after_departure(dep_ref_kms)
	var ctx := {
		"gm": gm, "radius": radius, "atmosphere": atmosphere, "ra_t": ra_t, "rp_t": rp_t, "energy": e_hi,
		"soi_km": GameState.context_radius_km(target_id, jd),
		"burn_budget_kms": maxf(0.0, _dv_available() - dep_ref_kms),
		"beta": mass / (DRAG_COEFFICIENT * area), "nose": sqrt(area / PI),
		"shield_left_mj_m2": GameState.shield_left_mj_m2(),
		"shield_capacity_mj_m2": shield_capacity_mj_m2(GameState.ship_shield_cm),
	}
	var h_mid := 0.5 * (float(atmosphere["min_periapsis_altitude_km"]) + interface_altitude_km(atmosphere) - 1.0)
	var full_dv := final_dv(gm, radius + h_mid, ra_t, rp_t, ra_t)
	# up to which energy the ship brakes fully
	var e_full := -INF
	ctx["energy"] = e_hi
	if not suggest(ctx).is_empty():
		e_full = e_hi
	else:
		ctx["energy"] = e_lo
		if not suggest(ctx).is_empty():
			var good := e_lo
			var bad := e_hi
			for _i in 5:
				var middle := 0.5 * (good + bad)
				ctx["energy"] = middle
				if suggest(ctx).is_empty():
					bad = middle
				else:
					good = middle
			e_full = good
	var e_start := maxf(e_full, e_lo)
	var start_dv := full_dv
	if e_full < e_lo:
		ctx["energy"] = e_lo
		var first := suggest_stretched(ctx)
		if first.is_empty():
			return {}
		start_dv = float(first["dv"])
	if e_full >= e_hi:
		return {"e_full": e_full, "e_max": e_hi, "knots": [[e_hi, full_dv]]}
	# above it: partial braking, as far as the shield allows
	var e_top := e_hi
	var dv_top := 0.0
	ctx["energy"] = e_hi
	var top := suggest_stretched(ctx)
	if not top.is_empty():
		dv_top = float(top["dv"])
	else:
		var good2 := e_start
		var good_dv := start_dv
		var bad2 := e_hi
		for _i in 4:
			var middle2 := 0.5 * (good2 + bad2)
			ctx["energy"] = middle2
			var s2 := suggest_stretched(ctx)
			if s2.is_empty():
				bad2 = middle2
			else:
				good2 = middle2
				good_dv = float(s2["dv"])
		e_top = good2
		dv_top = good_dv
	var knots: Array = [[e_start, start_dv]]
	if e_top > e_start + 1.0e-6:
		ctx["energy"] = 0.5 * (e_start + e_top)
		var mid_s := suggest_stretched(ctx)
		if not mid_s.is_empty():
			knots.append([ctx["energy"], float(mid_s["dv"])])
		knots.append([e_top, dv_top])
	return {"e_full": e_full, "e_max": e_top, "knots": knots}


## (0.3.66) The price (km/s) of the capture with aerobraking for an arrival of the energy e (km2/s2), from grid_limit(); -1 above e_max.
static func grid_price(limit: Dictionary, e: float) -> float:
	if e > float(limit["e_max"]):
		return -1.0
	var knots: Array = limit["knots"]
	var first: Array = knots[0]
	if e <= float(first[0]):
		return float(first[1])
	for i in range(1, knots.size()):
		var a: Array = knots[i - 1]
		var b: Array = knots[i]
		if e <= float(b[0]):
			var f := (e - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1.0e-9)
			return lerpf(float(a[1]), float(b[1]), f)
	var last: Array = knots[knots.size() - 1]
	return float(last[1])


## (0.3.21, step 6) A plan of the new solver with aerobraking. solve is a Callable (aim_radius_km, propulsive_capture_dv) -> plan; it is
## called with (-1, 0) for the plan without aerobraking (the periapsis of the target orbit) and, when aerobraking is used, once more
## with the radius of the periapsis of the passes: the arrival hyperbola then has its periapsis in the atmosphere (the solvers are given
## that radius in place of rp_orbit, see TransferSolver.aero_aim_rp), and apply() adds the passes, the burns after them and the legs
## of the orbit (the solve callable also sets TransferSolver.aero_orbit_rp, the periapsis radius of the target orbit). Where aerobraking does not apply the plan without it is returned, with the reason in plan["aero"]["message"].
static func plan_with_aero(target_id: String, solve: Callable) -> Dictionary:
	var req: Dictionary = request.duplicate()   # (not reset here: the launch search may plan the same course several times; the orbit view resets it)
	TransferSolver.aero_aim_rp = -1.0
	TransferSolver.aero_ref_dv = 0.0
	var base: Dictionary = solve.call(-1.0, 0.0)
	var target: Dictionary = GameState.bodies[target_id]
	if base.has("error") or base.has("fallback") or bool(base.get("aero_skip", false)) or not (target.get("atmosphere") is Dictionary) or not bool(base.get("new_solver", false)):
		return base
	setup_plan(base)   # (the passes and the periapsis the planner suggests; the legs are only used if the plan stays as it is)
	var aero: Dictionary = base["aero"]
	if not bool(aero["available"]):
		return base
	var ctx: Dictionary = aero["ctx"]
	var mode := str(req.get("mode", "auto"))
	var n := int(aero["n"])
	var h := float(aero["h_km"])
	var notice := ""
	if mode == "off":
		apply(base, false, n, h)
		return base
	elif mode == "auto":
		if not bool(aero["enabled"]):
			return base
	elif mode == "force_auto":
		var suggestion := suggest(ctx, not bool(base.get("orbit_change", false)))
		if suggestion.is_empty():
			# (0.3.22) No suggestion that keeps the heat margin: plan it anyway; the plan shows the heat warning, as in version 0.2.
			# (0.3.80) With the passes that damage the ship least (before: one pass, at the altitude that reaches the target orbit).
			var least := suggest_least_damage(ctx)
			if not least.is_empty():
				n = int(least["n"])
				h = float(least["h_km"])
			else:
				n = 1
				h = find_altitude(ctx, 1, SEARCH_DT)
				if h < 0.0:
					h = float(aero["h_min_km"])
			notice = "The planner has no aerobraking suggestion within your limits for this ship%s (see the warning below). " % (" and uses the plan that damages it least, as high in the atmosphere as the propellant allows" if not least.is_empty() else "")
		else:
			n = int(suggestion["n"])
			h = float(suggestion["h_km"])
	else:
		n = clampi(int(req.get("n", n)), 1, MAX_PASSES)
		h = float(req.get("h_km", -1.0))
		if h < 0.0:
			h = find_altitude(ctx, n, SEARCH_DT)
			if h < 0.0:
				h = float(aero["h_min_km"])
				notice = "%d passes cannot slow the ship enough, even at the lowest periapsis. " % n
	h = clampf(h, float(aero["h_min_km"]), float(aero["h_max_km"]))
	# The propulsive plan's cost, for comparing and as the reference of the plan with aerobraking.
	var propulsive_dv := float(base["dv_departure"]) + float(base["dv_capture"]) + axis_turn_dv(base)
	var radius := float(target["radius_km"])
	TransferSolver.aero_aim_rp = radius + h
	TransferSolver.aero_ref_dv = float(base["dv_capture"])
	var aimed: Dictionary = solve.call(radius + h, float(base["dv_capture"]))
	TransferSolver.aero_aim_rp = -1.0
	if aimed.has("error"):
		apply(base, false, n, h)
		aero["message"] = notice + "The course could not be aimed at the periapsis of the aerobraking passes (%s): the capture is propulsive." % str(aimed["error"])
		return base
	setup_plan(aimed, {"n": n, "h_km": h})
	if not bool(aimed["aero"]["available"]):
		apply(base, false, n, h)
		return base
	apply(aimed, true, n, h, true)
	aimed["aero_aimed_h"] = h   # (0.3.22) the periapsis altitude the course is aimed at; the orbit view marks the plan stale if the player changes it
	var aimed_aero: Dictionary = aimed["aero"]
	if mode == "auto" and (str(aimed_aero["outcome"]) != "ok" or float(aimed["dv_departure"]) + float(aimed["dv_arrival"]) >= propulsive_dv - 1.0e-6):
		apply(base, false, n, h)   # (not cheaper after all, or the aimed flight does not work out: the plan without aerobraking)
		aero["message"] = "Aerobraking would not save any propellant here, so the capture is propulsive. You can still switch aerobraking on."
		aero["off_reason"] = aero["message"]
		return base
	if notice != "":
		aimed_aero["message"] = notice + str(aimed_aero["message"])
	return aimed


## Centres the range of the periapsis slider on altitude h_km.
static func center_band(aero: Dictionary, h_km: float) -> void:
	aero["band_lo"] = maxf(float(aero["h_min_km"]), h_km - BAND_KM)
	aero["band_hi"] = minf(float(aero["h_max_km"]), h_km + BAND_KM)


## Checks the target orbit itself: sets plan["outcome"] ("ok", "crash" or "burn_up"), plan["outcome_text"]
## (what will happen) and plan["warning"] (something to know that does not destroy the ship).
static func _set_target_outcome(plan: Dictionary) -> void:
	var target: Dictionary = GameState.bodies[plan["target_id"]]
	var rp_alt := float(plan["rp_t"]) - float(target["radius_km"])
	plan["outcome"] = "ok"
	plan["outcome_text"] = ""
	plan["warning"] = ""
	# (0.4.24) The end of a rendezvous with a ship is the orbit of that ship, wherever its periapsis is: the ships dock there, and only the decay of
	# the orbit (the passes through the atmosphere, _ensure_decay) can destroy them. No "burn_up" or "crash" outcome for the plan itself.
	var ship_meeting := GameState.is_ship_target(str(plan.get("rendezvous_id", "")))
	if rp_alt <= 0.0 and not ship_meeting:
		plan["outcome"] = "crash"
		plan["outcome_text"] = "The periapsis of the target orbit (%.1f %s) is at or below the surface: the ship will crash into the surface of %s and be lost." % [UnitFormat.length(rp_alt), UnitFormat.length_unit(), target["name"]]
	elif target.get("atmosphere") is Dictionary:
		var atmosphere: Dictionary = target["atmosphere"]
		if rp_alt < float(atmosphere["min_periapsis_altitude_km"]) and not ship_meeting:
			plan["outcome"] = "burn_up"
			plan["outcome_text"] = "The periapsis of the target orbit (%.1f %s) is deep inside the atmosphere of %s (below %.0f %s): the ship will burn up." % [UnitFormat.length(rp_alt), UnitFormat.length_unit(), target["name"], UnitFormat.length(float(atmosphere["min_periapsis_altitude_km"])), UnitFormat.length_unit()]
			var burn_aero: Dictionary = plan.get("aero", {})
			if burn_aero.has("shield_after"):
				burn_aero["shield_after"] = 0.0   # the ship burns up: nothing is left of the shield
		elif rp_alt < interface_altitude_km(atmosphere):
			plan["warning"] = "The periapsis of the target orbit (%.1f %s) is inside the upper atmosphere of %s (below %.0f %s): the orbit will decay." % [UnitFormat.length(rp_alt), UnitFormat.length_unit(), target["name"], UnitFormat.length(interface_altitude_km(atmosphere)), UnitFormat.length_unit()]


## The angle of the axis of the target orbit. It is universal: measured in the frame of the whole solar system
## (counter-clockwise from the right-hand direction), the same for every body, so that ships arriving at different
## times or from different directions can be planned into the same orbit. A circular orbit has no axis, so it
## simply continues from the arrival.
static func _axis_deg(plan: Dictionary) -> float:
	if OrbitControl.is_circular(float(plan["rp_t"]), float(plan["ra_t"])):
		return float(plan["capture_phase_deg"])
	return float(plan["offset_deg"])


## The angle (degrees, -180 to 180) from the natural direction of the periapsis of the arrival to the axis of the
## target orbit.
static func _axis_gap_deg(plan: Dictionary) -> float:
	if OrbitControl.is_circular(float(plan["rp_t"]), float(plan["ra_t"])):
		return 0.0
	return wrapf(_axis_deg(plan) - float(plan["capture_phase_deg"]), -180.0, 180.0)


## The direction of the periapsis of the orbit the ship arrives on (and of the aerobraking passes): the axis the arrival ends on
## (0.3.48: the free aiming of the axis that the old planner had is gone; every plan arrives on its own axis, and the rest is the axis turn).
static func _arrival_axis(plan: Dictionary) -> float:
	return float(plan["capture_phase_deg"])


## What is left of the angle between the arrival orbit and the target orbit after the arrival (degrees, 0 to 180).
static func axis_turn_deg(plan: Dictionary) -> float:
	return absf(wrapf(_axis_deg(plan) - _arrival_axis(plan), -180.0, 180.0))


## Delta-v (km/s) for turning the axis of the arrival orbit to the axis of the target orbit by the angle that
## aiming could not cover: zero if there is nothing left or the orbit is circular, otherwise a burn at the crossing
## point of the two ellipses.
static func axis_turn_dv(plan: Dictionary) -> float:
	if OrbitControl.is_circular(float(plan["rp_t"]), float(plan["ra_t"])):
		return 0.0
	var rp := float(plan["rp_t"])
	var ra := float(plan["ra_t"])
	var e := (ra - rp) / (ra + rp)
	var p := 2.0 * rp * ra / (rp + ra)
	return 2.0 * e * sqrt(float(plan["gm_target"]) / p) * absf(sin(deg_to_rad(axis_turn_deg(plan)) * 0.5))


## Mean anomaly (degrees, 0 to 360) of the point with the true anomaly nu_deg on an orbit with the eccentricity e.
static func _mean_anomaly_deg(e: float, nu_deg: float) -> float:
	var nu := deg_to_rad(nu_deg)
	var ecc := 2.0 * atan2(sqrt(1.0 - e) * sin(nu * 0.5), sqrt(1.0 + e) * cos(nu * 0.5))
	return fposmod(rad_to_deg(ecc - e * sin(ecc)), 360.0)


## The ship is on the target-shaped orbit at the arrival axis, at the time t and the mean anomaly m0_deg. Two such
## orbits with different axes cross at two points on the line that bisects the axes, and at a crossing the ship has
## the same position and speed on both: only its radial speed changes sign, so a radial burn turns the axis without
## moving the ship. This adds the leg of the target orbit (at the universal axis) starting at the first crossing the
## ship reaches, and returns the time of that burn.
static func _append_turn_leg(legs: Array, plan: Dictionary, t: float, m0_deg: float) -> float:
	var gm := float(plan["gm_target"])
	var rp_t := float(plan["rp_t"])
	var ra_t := float(plan["ra_t"])
	var e := (ra_t - rp_t) / (ra_t + rp_t)
	var turn := wrapf(_axis_deg(plan) - _arrival_axis(plan), -180.0, 180.0)   # (positive: counter-clockwise)
	var n_deg_day := TransferPlanner.mean_motion_deg_per_day(gm, 0.5 * (rp_t + ra_t))
	var way := float(orbit_dir(plan))   # (the true anomaly counts in the direction of travel: against the angles on the screen for a clockwise orbit)
	var best_dt := INF
	var best_nu2 := 0.0
	for nu1 in [way * turn * 0.5, way * turn * 0.5 + 180.0]:   # true anomaly on the old orbit at the two crossings
		var dt := fposmod(_mean_anomaly_deg(e, nu1) - m0_deg, 360.0) / n_deg_day
		if dt < best_dt:
			best_dt = dt
			best_nu2 = nu1 - way * turn   # (the same point seen from the new orbit)
	var t_turn := t + best_dt
	legs.append({"parent": plan["target_id"],
			"segment": _ellipse(gm, rp_t, ra_t, t_turn, _axis_deg(plan), _mean_anomaly_deg(e, best_nu2), orbit_dir(plan)),
			"t_start": t_turn, "label": "Orbit around %s" % plan["target_name"], "kind": "orbit", "axis_turn": true})
	return t_turn


## Falls back to the propulsive capture burn at the target orbit.
static func _use_propulsive_capture(plan: Dictionary) -> void:
	plan["dv_arrival"] = float(plan["dv_capture"]) + axis_turn_dv(plan)
	plan["t_end"] = float(plan["t_arr"])
	var gm_t := float(plan["gm_target"])
	var rp_t := float(plan["rp_t"])
	var ra_t := float(plan["ra_t"])
	if axis_turn_deg(plan) > 0.5:
		# The ship is captured on the orbit it can reach (axis aimed as far as possible) and coasts to the point where
		# that orbit crosses the target orbit. There a radial burn turns the axis (part of dv_arrival): the ship
		# stays where it is and only the orbit changes.
		var legs: Array = [{
			"parent": plan["target_id"],
			"segment": _ellipse(gm_t, rp_t, ra_t, float(plan["t_arr"]), _arrival_axis(plan), float(plan.get("capture_anomaly", 0.0)), orbit_dir(plan)),
			"t_start": float(plan["t_arr"]),
			"label": "Capture orbit around %s" % plan["target_name"],
			"kind": "aero",
		}]
		plan["t_end"] = _append_turn_leg(legs, plan, float(plan["t_arr"]), float(plan.get("capture_anomaly", 0.0)))
		plan["capture_legs"] = legs
	else:
		plan["capture_legs"] = [{
			"parent": plan["target_id"],
			"segment": _ellipse(gm_t, rp_t, ra_t, float(plan["t_arr"]), _axis_deg(plan), float(plan.get("capture_anomaly", 0.0)), orbit_dir(plan)),
			"t_start": float(plan["t_arr"]),
			"label": "Orbit around %s" % plan["target_name"],
			"kind": "orbit",
		}]
	plan["flyby_propulsive"] = false
	_set_target_outcome(plan)
	_make_propulsive_flyby(plan)


## Step 4 (B-013): a ship with the propellant for the departure burn, but not for the capture burn, can still go.
## It flies past the target on a hyperbola (periapsis at the target orbit's periapsis) and stays on its orbit around
## the Sun. The capture burn is not counted any more, and the plan says so.
static func _make_propulsive_flyby(plan: Dictionary) -> void:
	if str(plan.get("outcome", "ok")) != "ok" or plan.get("orbit_change", false) or plan.get("committed", false) or plan.get("new_solver", false):
		return
	if not plan.has("arrival_energy") or float(plan["arrival_energy"]) <= 0.0 or str(plan.get("frame", "")) == str(plan["target_id"]):
		return
	var left := GameState.dv_left_kms()
	var dep := float(plan["dv_departure"])
	if dep > left + 0.00001 or dep + float(plan["dv_arrival"]) <= left + 0.00001:
		return
	plan["flyby_propulsive"] = true
	plan["outcome"] = "flyby"
	plan["outcome_text"] = "Not enough propellant for the capture burn at %s (%.0f %s needed, %.0f %s left after the departure): the ship will fly past and stay on its orbit around the Sun." % [
			plan["target_name"], UnitFormat.speed_ms(float(plan["dv_arrival"]) * 1000.0), UnitFormat.speed_ms_unit(),
			UnitFormat.speed_ms((left - dep) * 1000.0), UnitFormat.speed_ms_unit()]
	plan["warning"] = str(plan["outcome_text"])
	plan["dv_arrival"] = 0.0
	plan["capture_legs"] = []
	plan["t_end"] = float(plan["t_arr"])


## Switches aerobraking on or off, or changes its passes and periapsis altitude, and recomputes the results,
## the orbit legs after arrival, the final burns and the end time of the capture. recenter moves the range
## of the periapsis slider to h_km (this also happens when h_km is outside of it).
static func apply(plan: Dictionary, enabled: bool, n: int, h_km: float, recenter := false) -> void:
	var aero: Dictionary = plan["aero"]
	select_orbit_variant(plan, enabled and bool(aero["available"]), h_km)   # (only for an orbit change)
	if plan.get("flyby_propulsive", false):
		plan["flyby_propulsive"] = false   # (decided again below, or by _use_propulsive_capture)
		plan["outcome"] = "ok"
		plan["outcome_text"] = ""
		plan["warning"] = ""
	aero["n"] = n
	aero["h_km"] = h_km
	aero["partial_plan"] = false   # (0.3.71) set when the passes are calculated (see below)
	if aero["available"] and (recenter or not aero.has("band_lo") or h_km < float(aero["band_lo"]) or h_km > float(aero["band_hi"])):
		center_band(aero, h_km)
	if not enabled or not aero["available"]:
		aero["enabled"] = false
		aero["outcome"] = "ok"
		aero["message"] = str(aero.get("off_reason", ""))   # B-043: no message of an earlier aerobraking calculation
		_use_propulsive_capture(plan)
		return
	aero["enabled"] = true
	var ctx: Dictionary = aero["ctx"]
	ctx["burn_budget_kms"] = maxf(0.0, _dv_available() - float(plan["dv_departure"]))
	ctx["energy"] = float(plan["arrival_energy"])   # (an orbit change: the energy follows the periapsis the first burn sets)
	var gm := float(ctx["gm"])
	var radius := float(ctx["radius"])
	var rp_t := float(plan["rp_t"])
	var ra_t := float(plan["ra_t"])
	var result := run_passes(ctx, h_km, n, FINAL_DT)
	var status := str(result["status"])
	aero["burn_assist"] = false
	var assist := float(result.get("burn_dv", 0.0))   # B-044: burns right after the passes that keep the ship in orbit
	aero["assist_dv"] = assist
	aero["assist_burns"] = result.get("burns", [])
	var budget_short := false
	var escape_burn := -1.0
	var escape_needed := 0.0
	var early_leave := false
	if status == "escape":
		# Still too fast after the passes: a burn after the last pass can finish the capture if the tanks hold enough
		# delta-v. Otherwise the ship flies past (it is not lost: it keeps its orbit around the Sun).
		var soi_km := float(ctx.get("soi_km", 1.0e11))
		var left_before_last := true   # (a ship that leaves the space of the body after an earlier pass never comes back for the next one)
		for earlier in (result["ras"] as Array).slice(0, maxi(n - 1, 0)):
			if float(earlier) >= soi_km:
				left_before_last = false
		if left_before_last:
			escape_needed = escape_capture_dv(gm, radius + h_km, float(result["energy"]), rp_t, ra_t) + axis_turn_dv(plan)
		else:
			early_leave = true
		if left_before_last and escape_needed + assist <= _dv_available() - float(plan["dv_departure"]):
			status = "ok"
			escape_burn = escape_needed
			aero["burn_assist"] = true
		else:
			status = "flyby"
	if status == "ok" and assist > 0.0 and escape_burn < 0.0:
		var finishing := final_dv(gm, radius + h_km, float(result["ra"]), rp_t, ra_t) + axis_turn_dv(plan)
		if assist + finishing > _dv_available() - float(plan["dv_departure"]) + 1.0e-6:
			status = "flyby"
			budget_short = true
	# (0.3.71) Partial aerobraking: the passes leave the apoapsis above the target one (or the ship still too fast), the burns after them finish the capture.
	aero["partial_plan"] = str(result["status"]) == "escape" or (str(result["status"]) == "ok" and float(result.get("ra", 0.0)) > float(ctx["ra_t"]) * 1.02)
	aero["heat"] = float(result["heat"])
	aero["peak_g"] = float(result["peak_g"])
	aero["pass_heat"] = result.get("pass_heat", [])   # (0.4.32) the heat and g of each pass: charged one by one when the passes are flown
	aero["pass_g"] = result.get("pass_g", [])
	aero["peak_flux"] = float(result["peak_flux"])
	aero["pass_days"] = float(result["seconds"]) / float(maxi(n, 1)) / 86400.0   # the time of one pass (also for a fly-by: the glow and the turn use it)
	aero["outcome"] = status
	# The shield display never goes beyond what the shield had before the manoeuvre, or below zero.
	var capacity := maxf(float(ctx["shield_capacity_mj_m2"]), 0.000001)
	var left := float(ctx["shield_left_mj_m2"])
	aero["shield_before"] = left / capacity
	aero["shield_after"] = clampf(left - float(result["heat"]), 0.0, left) / capacity
	if status != "ok":
		if status == "flyby" and early_leave:
			aero["message"] = "An early pass throws the ship out of the space of %s, so it never comes back for the next pass: it will fly past and stay on its orbit around the Sun. Lower the periapsis or add passes." % plan["target_name"]
			plan["capture_legs"] = []
			plan["t_end"] = float(plan["t_arr"])
			plan["warning"] = ""
		elif status == "flyby" and budget_short:
			aero["message"] = "The burns after the passes (%.0f %s) and the final burns do not fit into the propellant that is left: the ship will fly past %s and stay on its orbit around the Sun. Lower the periapsis or add passes." % [
					UnitFormat.speed_ms(assist * 1000.0), UnitFormat.speed_ms_unit(), plan["target_name"]]
			plan["capture_legs"] = []
			plan["t_end"] = float(plan["t_arr"])
			plan["warning"] = ""
		elif status == "flyby":
			aero["message"] = "The ship is still too fast to be captured, and the propellant is not enough for a burn that captures it (%.0f %s needed after the passes): it will fly past %s and stay on its orbit around the Sun. Lower the periapsis or add passes." % [
					UnitFormat.speed_ms(escape_needed * 1000.0), UnitFormat.speed_ms_unit(), plan["target_name"]]
			plan["capture_legs"] = []   # the ship stays on the transfer orbit
			plan["t_end"] = float(plan["t_arr"])
			plan["warning"] = ""
		else:
			aero["message"] = "The ship slows down too much: it cannot get out of the atmosphere again, so there is no orbit."
			_use_propulsive_capture(plan)   # only for the legs; the ship is lost on arrival
		aero["days"] = 0.0
		aero["final_dv"] = 0.0
		plan["outcome"] = status
		plan["outcome_text"] = str(aero["message"])
		plan["dv_arrival"] = 0.0
		aero["entry_times"] = [float(plan["t_arr"]) - 300.0 / 86400.0]
		return
	aero["message"] = ""
	aero["pass_days"] = float(result["seconds"]) / float(maxi(n, 1)) / 86400.0   # the time of one pass: the orbit changes during it
	var ras: Array = result["ras"]
	var ra := float(result["ra"])
	var rp := radius + h_km
	var final_burn := escape_burn if escape_burn >= 0.0 else final_dv(gm, rp, ra, rp_t, ra_t) + axis_turn_dv(plan)
	aero["final_dv"] = final_burn
	aero["ra"] = ra
	# Orbit legs: one ellipse after each pass (a full period each, the last only to its apoapsis), possibly an
	# ellipse for raising the periapsis, and finally the target orbit.
	var phase := _arrival_axis(plan)
	var t := float(plan["t_arr"])
	var legs: Array = []
	var entry_times: Array = []   # when the ship reaches the upper atmosphere before each pass
	var lead_days := (float(result["seconds"]) / float(n) * 0.5 + 60.0) / 86400.0
	var apoapsis_too_low := burns_at_once(ra, rp_t, ra_t)
	for i in n:
		entry_times.append(t - lead_days)
		var last := i == n - 1
		var ra_i := float(ras[i])
		if last and apoapsis_too_low:
			ra_i = ra_t   # the apoapsis is set to the target apoapsis with a burn at once
		var period := _period_days(gm, 0.5 * (rp + ra_i))
		legs.append({"parent": plan["target_id"], "segment": _ellipse(gm, rp, ra_i, t, phase, 0.0, orbit_dir(plan)), "t_start": t,
				"label": "Aerobraking pass %d of %d" % [i + 1, n] if not last else "After aerobraking pass %d of %d" % [n, n],
				"kind": "aero"})
		t += period * (0.5 if last else 1.0)
	var final_anomaly := 180.0   # the ship is at the apoapsis of the target orbit
	if not apoapsis_too_low and absf(ra - ra_t) > 0.005 * ra_t:
		legs.append({"parent": plan["target_id"], "segment": _ellipse(gm, rp_t, ra, t, phase, 180.0, orbit_dir(plan)), "t_start": t,
				"label": "Raising the periapsis", "kind": "aero"})
		t += _period_days(gm, 0.5 * (rp_t + ra)) * 0.5
		final_anomaly = 0.0
	if axis_turn_deg(plan) > 0.5:
		# The ship is on the target-shaped orbit at the aimed axis; the axis is turned at the next crossing point.
		legs.append({"parent": plan["target_id"], "segment": _ellipse(gm, rp_t, ra_t, t, phase, final_anomaly, orbit_dir(plan)),
				"t_start": t, "label": "Capture orbit around %s" % plan["target_name"], "kind": "aero"})
		t = _append_turn_leg(legs, plan, t, final_anomaly)
	else:
		legs.append({"parent": plan["target_id"], "segment": _ellipse(gm, rp_t, ra_t, t, _axis_deg(plan), final_anomaly, orbit_dir(plan)),
				"t_start": t, "label": "Orbit around %s" % plan["target_name"], "kind": "orbit"})
	plan["capture_legs"] = legs
	aero["entry_times"] = entry_times
	plan["dv_arrival"] = final_burn + assist
	plan["t_end"] = t
	aero["days"] = t - float(plan["t_arr"])
	_set_target_outcome(plan)


## The propellant the plan may use at the target (km/s): what is left, less what a later stage needs (reserve_kms).
static func _dv_available() -> float:
	return GameState.dv_left_kms() - reserve_kms
