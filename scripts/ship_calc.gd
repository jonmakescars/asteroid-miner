class_name ShipCalc
extends RefCounted
## Rocket-equation maths for a ship made of chemical stages (build step 5).
## Stages are listed in firing order: index 0 fires first and is dropped first.
## A stage is a Dictionary: engine_id (String), propellant_kg, thrust_kn, durability (0..1).
## Engine data and design rules come from data/engines.json.

const G0 := 9.80665  # m/s^2, standard gravity

## (0.3.69) The hull acceleration limit (g) that a stage's structure takes before the ship is damaged, and the durability (0..1) it stands for:
## (0.3.70: 1 to 20 g) durability = g / G_LIMIT_MAX. The ship design sets the limit; the durability (it sets the structure mass and with it the
## resistance to every other damage) follows from it. A durability of 0.5 is 10 g, the old fixed limit.
const G_LIMIT_MIN := 1.0
const G_LIMIT_MAX := 20.0

static func g_limit_of(durability: float) -> float:
	return clampf(durability * G_LIMIT_MAX, G_LIMIT_MIN, G_LIMIT_MAX)


static func durability_of(g_limit: float) -> float:
	return clampf(g_limit, G_LIMIT_MIN, G_LIMIT_MAX) / G_LIMIT_MAX


## Mass of the stage without propellant: tank structure (grows with durability) plus engine.
static func stage_dry_mass_kg(stage: Dictionary, engine: Dictionary, rules: Dictionary) -> float:
	var propellant := float(stage["propellant_kg"])
	var structure_fraction := float(rules["tank_structure_fraction_base"]) \
			+ float(rules["tank_structure_fraction_per_durability"]) * float(stage["durability"])
	var engine_mass := float(stage["thrust_kn"]) * 1000.0 / (float(engine["thrust_to_weight"]) * G0)
	return propellant * structure_fraction + engine_mass + float(stage.get("aid_mass_kg", 0.0))   # (0.5.8) the landing aid of the stage is part of its dry mass


## (0.5.8) Mass of a landing aid, designed for a body (placeholder formulas, Jon's plan of 29 December). Parachutes: the area that gives a sink speed of
## LANDING_SINK_SPEED_MS with a drag coefficient of 1.5 in the air of the body (area = 2 m g / (rho cd v^2)), at LANDING_CHUTE_KG_M2 per m2. Wings: a share of the
## landing mass at Earth (LANDING_WING_FRACTION), growing with the square root of the ratio of the Earth air density to the density of the body.
const LANDING_SINK_SPEED_MS := 8.0
const LANDING_CHUTE_KG_M2 := 0.5
const LANDING_WING_FRACTION := 0.12
const EARTH_AIR_DENSITY_KG_M3 := 1.217
## (0.5.12) The drogue chute (data from Mars missions, Mars 2020: 21.5 m, 81 kg, about 0.22 kg/m2 of nominal area; descent speeds of 60 to 100 m/s under the chute): it is sized for a
## terminal speed of DROGUE_SPEED_MS at drag coefficient DROGUE_CD, so it slows the ship a lot but never lands it without propulsion.
const DROGUE_SPEED_MS := 80.0
const DROGUE_CD := 0.6
const DROGUE_KG_M2 := 0.22


static func landing_aid_mass_kg(aid: String, landing_mass_kg: float, gravity_ms2: float, air_density_kg_m3: float) -> float:
	if air_density_kg_m3 <= 0.0 or landing_mass_kg <= 0.0:
		return 0.0
	if aid == "parachutes":
		var area := 2.0 * landing_mass_kg * gravity_ms2 / (air_density_kg_m3 * 1.5 * LANDING_SINK_SPEED_MS * LANDING_SINK_SPEED_MS)
		return area * LANDING_CHUTE_KG_M2
	if aid == "drogue":
		var drogue_area := 2.0 * landing_mass_kg * gravity_ms2 / (air_density_kg_m3 * DROGUE_CD * DROGUE_SPEED_MS * DROGUE_SPEED_MS)
		return drogue_area * DROGUE_KG_M2
	if aid == "wings":
		return LANDING_WING_FRACTION * landing_mass_kg * sqrt(EARTH_AIR_DENSITY_KG_M3 / air_density_kg_m3)
	return 0.0


## (0.5.11, Jon) Standard parachutes (and, since 0.5.12, wings) are offered only for bodies where the aid that lands the ship without propulsion weighs at most this share of the landing mass.
const PARACHUTE_MAX_MASS_FRACTION := 0.25


## (0.5.11) The mass of a landing aid as a share of the landing mass it is designed for (both aids grow in proportion to the landing mass).
static func landing_aid_fraction(aid: String, gravity_ms2: float, air_density_kg_m3: float) -> float:
	return landing_aid_mass_kg(aid, 1.0, gravity_ms2, air_density_kg_m3)


## (0.4.27) Prices of what is bought on Earth (data/prices.json); a missing file or value gives the default.
const PRICES_PATH := "res://data/prices.json"


static func load_prices() -> Dictionary:
	var prices := {"launch_eur_per_kg": 2000.0, "engine_eur_per_kg": 40000.0, "tank_eur_per_kg": 5000.0}
	if FileAccess.file_exists(PRICES_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRICES_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			for key: String in prices:
				if (parsed as Dictionary).has(key):
					prices[key] = float((parsed as Dictionary)[key])
	return prices


## (0.4.27) The price (EUR) of a new ship of this design: {"engines", "tanks", "shield", "launch", "total"}. The engines and the tank structure of every stage and
## the heat shield are paid per kg; the launch to low Earth orbit is paid per kg of all of them. The propellant is bought separately at the shipyard.
static func price_of_ship(stages: Array, engines: Dictionary, rules: Dictionary, shield_mass_kg: float, shield_eur_per_kg: float, prices: Dictionary) -> Dictionary:
	var engine_kg := 0.0
	var tank_kg := 0.0
	var aid_kg := 0.0
	for stage: Variant in stages:
		var stage_data: Dictionary = stage
		aid_kg += float(stage_data.get("aid_mass_kg", 0.0))   # (0.5.8) landing aids are priced like the tank structure
		var engine: Dictionary = engines[stage_data["engine_id"]]
		var fraction := float(rules["tank_structure_fraction_base"]) + float(rules["tank_structure_fraction_per_durability"]) * float(stage_data["durability"])
		tank_kg += float(stage_data["propellant_kg"]) * fraction
		engine_kg += float(stage_data["thrust_kn"]) * 1000.0 / (float(engine["thrust_to_weight"]) * G0)
	var engines_eur := engine_kg * float(prices["engine_eur_per_kg"])
	var tanks_eur := tank_kg * float(prices["tank_eur_per_kg"])
	var shield_eur := shield_mass_kg * shield_eur_per_kg
	var aids_eur := aid_kg * float(prices["tank_eur_per_kg"])
	var launch_eur := (engine_kg + tank_kg + aid_kg + shield_mass_kg) * float(prices["launch_eur_per_kg"])
	return {"engines": engines_eur, "tanks": tanks_eur, "aids": aids_eur, "shield": shield_eur, "launch": launch_eur, "total": engines_eur + tanks_eur + aids_eur + shield_eur + launch_eur}


## Full analysis of a ship. engines is a Dictionary id -> engine Dictionary.
## Returns {"stages": [per-stage Dictionaries], "total_dv_ms": float, "total_mass_kg": float}.
## Per stage: dv_ms, mass_start_kg, mass_end_kg, dry_kg, accel_start_ms2, burn_time_s.
static func analyse(stages: Array, engines: Dictionary, rules: Dictionary, payload_kg: float) -> Dictionary:
	var results: Array = []
	results.resize(stages.size())
	var mass_above := payload_kg
	# Work from the top stage down, since each stage has to lift everything above it.
	for i in range(stages.size() - 1, -1, -1):
		var stage: Dictionary = stages[i]
		var engine: Dictionary = engines[stage["engine_id"]]
		var propellant := float(stage["propellant_kg"])
		var dry := stage_dry_mass_kg(stage, engine, rules)
		var mass_start := mass_above + dry + propellant
		var mass_end := mass_start - propellant
		var exhaust_velocity := float(engine["isp_vac_s"]) * G0
		var thrust_n := float(stage["thrust_kn"]) * 1000.0
		results[i] = {
			"dv_ms": exhaust_velocity * log(mass_start / mass_end),
			"mass_start_kg": mass_start,
			"mass_end_kg": mass_end,
			"dry_kg": dry,
			"accel_start_ms2": thrust_n / mass_start,
			"burn_time_s": propellant * exhaust_velocity / thrust_n,
		}
		mass_above = mass_start
	var total_dv := 0.0
	for result in results:
		total_dv += float(result["dv_ms"])
	return {"stages": results, "total_dv_ms": total_dv, "total_mass_kg": mass_above}


## Minimum net acceleration for a lift-off, in units of the local surface gravity: 1 g to overcome gravity plus 0.5 g on top
## of it, so a ship needs a thrust-to-weight ratio of at least 1.5 at lift-off (0.5 g is 4.9 m/s2 on Earth). The atmosphere
## is ignored and lifting bodies or wings get no bonus.
const LIFTOFF_MIN_TWR := 1.5


## (0.5.5, E6) Landing rules of the design document. Thrust-to-weight ratio a ship needs to land without help from the air or parachutes (the same as for lift-off),
## and with parachutes in a thin atmosphere (Mars).
const LANDING_TWR := 1.5
const LANDING_TWR_PARACHUTE_THIN := 1.25


## What a ship with the landing aids `aids` ("none", "parachutes" or "wings") needs to land on a body with this atmosphere ("thick": parachutes work, "thin": enough air
## for aerobraking only, "none") where `wings_work` says whether the air is thick enough for wings, and `has_strip` whether a facility stands on the ground (a landing strip).
## Returns {"rule" (1 to 6 of the design document), "free" (true: no fuel and no thrust needed), "twr" (thrust-to-weight needed when not free), "text"}.
static func landing_requirement(aids: String, atmosphere: String, wings_work: bool, has_strip: bool) -> Dictionary:
	if aids == "parachutes":
		if atmosphere == "thick":
			return {"rule": 1, "free": true, "twr": 0.0, "text": "parachutes, no fuel needed (rule 1)"}
		if atmosphere == "thin":
			return {"rule": 5, "free": false, "twr": LANDING_TWR_PARACHUTE_THIN, "text": "parachutes in the thin air lower the thrust-to-weight needed (rule 5)"}
	elif aids == "drogue" and atmosphere != "none":
		return {"rule": 5, "free": false, "twr": LANDING_TWR_PARACHUTE_THIN, "text": "the drogue chute slows the descent, which lowers the thrust-to-weight needed and the delta-v (rule 5)"}
	elif aids == "wings":
		if wings_work and has_strip:
			return {"rule": 2, "free": true, "twr": 0.0, "text": "wings on the landing strip, no fuel needed (rule 2)"}
		if wings_work:
			return {"rule": 2, "free": false, "twr": LANDING_TWR, "text": "wings need a facility on the ground as a landing strip (rule 2)"}
		return {"rule": 3, "free": false, "twr": LANDING_TWR, "text": "the air is too thin for wings (rule 3)"}
	if atmosphere == "none":
		return {"rule": 6, "free": false, "twr": LANDING_TWR, "text": "vacuum (rule 6)"}
	return {"rule": 4, "free": false, "twr": LANDING_TWR, "text": "no landing aid that helps (rule 4)"}


## Gravity at the surface of a body in m/s2 from its GM (km3/s2) and radius (km).
static func surface_gravity_ms2(gm_km3_s2: float, radius_km: float) -> float:
	return gm_km3_s2 / (radius_km * radius_km) * 1000.0


## Thrust-to-weight ratio of a ship at lift-off: thrust (kN) against its weight (mass in kg) in the surface gravity (m/s2).
static func liftoff_twr(thrust_kn: float, mass_kg: float, gravity_ms2: float) -> float:
	return thrust_kn * 1000.0 / (mass_kg * gravity_ms2)


## The least thrust (kN) that lifts a ship of this mass off a surface with this gravity.
static func liftoff_min_thrust_kn(mass_kg: float, gravity_ms2: float) -> float:
	return LIFTOFF_MIN_TWR * mass_kg * gravity_ms2 / 1000.0
