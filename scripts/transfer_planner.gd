class_name TransferPlanner
extends RefCounted
## Small helpers for orbits round a body (0.3.38: what is left of the old Hohmann/Lambert planner, whose search code was removed
## with the old mission planner; the transfers are made by TransferSolver and FlightPlanner). Positions are Vector2 in km, times
## are Julian Dates, GM is in km^3/s^2 and velocities are in km/s.

const SECONDS_PER_DAY := 86400.0

## (0.3.19) The half window in days for the velocity of a ship in a low orbit: a window of 0.01 d is a large part of a 90 minute
## orbit and the chord then understates the speed.
const SHORT_WINDOW_DAYS := 0.000244140625  # 2^-12 d (21 s), exact in binary so jd +/- h loses no precision


## Mean motion in degrees per day of a circular or elliptical orbit with semi-major axis a_km.
static func mean_motion_deg_per_day(gm: float, a_km: float) -> float:
	return rad_to_deg(sqrt(gm / (a_km * a_km * a_km)) * SECONDS_PER_DAY)


## Orbit segment (same format as the body data) for a circular orbit that starts at angle phase_deg.
static func circular_segment(radius_km: float, gm: float, epoch_jd: float, phase_deg: float) -> Dictionary:
	return {
		"epoch_jd": epoch_jd,
		"semi_major_axis_km": radius_km,
		"eccentricity": 0.0,
		"longitude_of_ascending_node_deg": 0.0,
		"argument_of_periapsis_deg": phase_deg,
		"mean_anomaly_deg": 0.0,
		"mean_motion_deg_per_day": mean_motion_deg_per_day(gm, radius_km),
	}


## Velocity (km/s) of something following pos_fn, from a numerical derivative. h is the half window in days (SHORT_WINDOW_DAYS
## for a ship in a low orbit).
static func velocity_kms(pos_fn: Callable, jd: float, h: float = 0.01) -> Vector2:
	var ahead: Vector2 = pos_fn.call(jd + h)
	var behind: Vector2 = pos_fn.call(jd - h)
	return (ahead - behind) / (2.0 * h * SECONDS_PER_DAY)
