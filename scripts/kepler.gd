class_name Kepler
extends RefCounted
## Two-body Kepler orbit maths for bodies on rails (2D map view).
## Data files use degrees, kilometres and Julian Dates. Everything here works in radians internally.
## The 2D map ignores inclination: the orbit lies in the map plane and is oriented by the
## longitude of periapsis (node + argument of periapsis). Apsides are held fixed over time.


## Solves M = E - e*sin(E) for the eccentric anomaly E (radians), valid for 0 <= e < 1.
static func solve_eccentric_anomaly(mean_anomaly: float, e: float) -> float:
	var m := wrapf(mean_anomaly, -PI, PI)
	var ecc_anomaly: float = m if e < 0.8 else PI * signf(m)
	for _i in 30:
		var delta := (ecc_anomaly - e * sin(ecc_anomaly) - m) / (1.0 - e * cos(ecc_anomaly))
		ecc_anomaly -= delta
		if absf(delta) < 1e-12:
			break
	return ecc_anomaly


## Solves M = e*sinh(H) - H for the hyperbolic anomaly H (e > 1, open orbit; 0.3.2). The semi-major axis of such a
## segment is stored as a positive number (the distance of the periapsis is a * (e - 1)).
static func solve_hyperbolic_anomaly(mean_anomaly: float, e: float) -> float:
	var h := asinh(mean_anomaly / e)
	for _i in 60:
		var delta := (e * sinh(h) - h - mean_anomaly) / (e * cosh(h) - 1.0)
		h -= delta
		if absf(delta) < 1e-13 * maxf(1.0, absf(h)):
			break
	return h


## Whether a segment is an open orbit (a flyby or an escape, 0.3.2).
static func is_hyperbolic(segment: Dictionary) -> bool:
	return float(segment["eccentricity"]) > 1.0


## The position in the orbit plane (periapsis on the x axis) at jd, for an ellipse and a hyperbola alike.
static func _in_plane(segment: Dictionary, jd: float) -> Array:
	var e := float(segment["eccentricity"])
	var a := float(segment["semi_major_axis_km"])
	var m := mean_anomaly_at(segment, jd)
	if e > 1.0:
		var h := solve_hyperbolic_anomaly(m, e)
		return [a * (e - cosh(h)), a * sqrt(e * e - 1.0) * sinh(h)]
	var ecc_anomaly := solve_eccentric_anomaly(m, e)
	return [a * (cos(ecc_anomaly) - e), a * sqrt(1.0 - e * e) * sin(ecc_anomaly)]


## Picks the orbit segment that applies at Julian Date jd: the last one whose epoch is not
## later than jd (or the first one, if jd is earlier than all of them). Later segments are
## added when something changes a body's orbit, for example an impact.
static func segment_at(segments: Array, jd: float) -> Dictionary:
	var chosen: Dictionary = segments[0]
	for segment in segments:
		if float(segment["epoch_jd"]) <= jd:
			chosen = segment
	return chosen


## Mean anomaly (radians) of an orbit segment at Julian Date jd.
static func mean_anomaly_at(segment: Dictionary, jd: float) -> float:
	var m0 := deg_to_rad(float(segment["mean_anomaly_deg"]))
	var n := deg_to_rad(float(segment["mean_motion_deg_per_day"]))
	return m0 + n * (jd - float(segment["epoch_jd"]))


## Position (km) relative to the parent body at Julian Date jd, in the 2D map plane.
## x and y follow the usual maths orientation (counter-clockwise motion); flip y when drawing.
static func position_at(segment: Dictionary, jd: float) -> Vector2:
	var xy := _in_plane(segment, jd)
	return Vector2(float(xy[0]), float(xy[1])).rotated(_periapsis_longitude(segment))


## The same position as position_at, but as an Array [x, y] of 64-bit floats (a Vector2 holds only 32-bit
## numbers, which loses tens of km at the distance of the asteroid belt). Add and subtract positions in this
## form and convert to Vector2 only after the subtraction.
static func position_xy(segment: Dictionary, jd: float) -> Array:
	var xy := _in_plane(segment, jd)
	var px := float(xy[0])
	var py := float(xy[1])
	var rotation := _periapsis_longitude(segment)
	var c := cos(rotation)
	var s := sin(rotation)
	return [px * c - py * s, px * s + py * c]


## Points (km, relative to the parent) along the whole orbit ellipse, for drawing.
static func orbit_points(segment: Dictionary, count: int = 128) -> PackedVector2Array:
	var e := float(segment["eccentricity"])
	var a := float(segment["semi_major_axis_km"])
	var rotation := _periapsis_longitude(segment)
	var points := PackedVector2Array()
	if e > 1.0:
		# an open orbit: the part within about 40 periapsis distances
		var h_max := acosh(minf(1.0e6, (40.0 * (e - 1.0) + 1.0) / e))
		for i in count + 1:
			var h := -h_max + 2.0 * h_max * float(i) / float(count)
			points.append(Vector2(a * (e - cosh(h)), a * sqrt(e * e - 1.0) * sinh(h)).rotated(rotation))
		return points
	for i in count + 1:
		var ecc_anomaly := TAU * float(i) / float(count)
		var in_plane := Vector2(a * (cos(ecc_anomaly) - e), a * sqrt(1.0 - e * e) * sin(ecc_anomaly))
		points.append(in_plane.rotated(rotation))
	return points


## The direction an orbit segment runs: 1 counter-clockwise (the direction of the bodies' orbits), -1 clockwise. A clockwise
## orbit is the same ellipse with a negative mean motion: the mean anomaly then runs backwards, so position_at needs
## no change. (The mean anomaly of a clockwise segment counts the same way, against the direction of travel.)
static func direction(segment: Dictionary) -> int:
	return -1 if float(segment["mean_motion_deg_per_day"]) < 0.0 else 1


static func _periapsis_longitude(segment: Dictionary) -> float:
	return deg_to_rad(float(segment["longitude_of_ascending_node_deg"]) + float(segment["argument_of_periapsis_deg"]))
