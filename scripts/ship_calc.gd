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
	return propellant * structure_fraction + engine_mass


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


## Gravity at the surface of a body in m/s2 from its GM (km3/s2) and radius (km).
static func surface_gravity_ms2(gm_km3_s2: float, radius_km: float) -> float:
	return gm_km3_s2 / (radius_km * radius_km) * 1000.0


## Thrust-to-weight ratio of a ship at lift-off: thrust (kN) against its weight (mass in kg) in the surface gravity (m/s2).
static func liftoff_twr(thrust_kn: float, mass_kg: float, gravity_ms2: float) -> float:
	return thrust_kn * 1000.0 / (mass_kg * gravity_ms2)


## The least thrust (kN) that lifts a ship of this mass off a surface with this gravity.
static func liftoff_min_thrust_kn(mass_kg: float, gravity_ms2: float) -> float:
	return LIFTOFF_MIN_TWR * mass_kg * gravity_ms2 / 1000.0
