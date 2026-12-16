class_name PlanOptions
extends RefCounted
## Version 0.3.58: the choice between time and fuel (the slider of the planner). A planner that scans burn times, or departure and flight
## times, hands over its options, each with its delta v (km/s) and its time (days from now to the end of the plan); this class chooses one.
##
## The rules (agreed with Jon on 8 December):
## (1) the options are (method, waiting time) pairs, and an option that another one beats on both delta v and time is dropped (the "front");
##     an option that is slower than another one is only kept if it is cheaper by more than MIN_SAVING_KMS (1 m/s);
## (2) the slider sets an exchange rate: cost = delta v + lambda x days, lambda on a log scale; since 0.3.59 the scale runs from the rate at
##     which the cheapest option wins to the rate at which the fastest one wins (lambda_range), so every position of the slider is useful;
## (3) options the ship cannot afford (delta v above what is on board, with the margin of 5 %) are left out, not scored badly;
## (4) the slider starts at the least fuel (0.3.100; before: at the knee of the curve, where more time stops saving much fuel).

const LAMBDA_MIN := 1.0e-5      # km/s per day at the fuel end: a month costs 0.3 m/s
const LAMBDA_MAX := 0.1         # km/s per day at the time end: 100 m/s is worth one day
const MIN_SAVING_KMS := 1.0e-3  # a slower option must save at least this much (1 m/s) to be an option
const SCAN_STEPS := 200         # slider positions looked at when the start position of an option is searched

## The position the player asked for before the planner runs: 0 (least fuel) to 1 (least time), or -1 for the knee of the curve.
static var slider := -1.0
## What the last choice looked like: {"front": [{"dv", "days"}, ...] (fastest first), "index", "slider", "lambda"}; {} when nothing was chosen.
static var last := {}


## (0.3.59) The range of the exchange rate for a front: from the rate at which the cheapest option wins (half the smallest saving per day of
## any option over the cheapest one) to the rate at which the fastest option wins (one and a half times the largest saving per day of the
## fastest one over any other option). The fixed range of 0.3.58 (1e-5 to 0.1 km/s per day) left no useful positions where the options lie
## within hours and differ by km/s (an orbit change): every position gave the cheapest option.
static func lambda_range(front_list: Array) -> Vector2:
	var n := front_list.size()
	if n < 2:
		return Vector2(LAMBDA_MIN, LAMBDA_MAX)
	var first: Dictionary = front_list[0]
	var last_option: Dictionary = front_list[n - 1]
	var lo := INF
	var hi := 0.0
	for i in n - 1:
		var o: Dictionary = front_list[i]
		var saving_to_last := float(o["dv"]) - float(last_option["dv"])
		var days_to_last := float(last_option["days"]) - float(o["days"])
		if days_to_last > 1.0e-9 and saving_to_last > 0.0:
			lo = minf(lo, saving_to_last / days_to_last)
	for i in range(1, n):
		var o2: Dictionary = front_list[i]
		var saving_from_first := float(first["dv"]) - float(o2["dv"])
		var days_from_first := float(o2["days"]) - float(first["days"])
		if days_from_first > 1.0e-9 and saving_from_first > 0.0:
			hi = maxf(hi, saving_from_first / days_from_first)
	if is_inf(lo) or hi <= 0.0:
		return Vector2(LAMBDA_MIN, LAMBDA_MAX)
	lo = maxf(0.5 * lo, 1.0e-9)
	hi = maxf(1.5 * hi, lo * 2.0)
	return Vector2(lo, hi)


## The exchange rate (km/s per day) at the slider position s (0 to 1) for this front.
static func lambda_at(front_list: Array, s: float) -> float:
	var range_now := lambda_range(front_list)
	return range_now.x * pow(range_now.y / range_now.x, clampf(s, 0.0, 1.0))


## The options that no other option beats: sorted by time (fastest first), each one cheaper than the one before by more than MIN_SAVING_KMS.
## An option is a Dictionary with at least "dv" and "days"; the dictionaries are the same ones (not copies).
static func front(options: Array) -> Array:
	var sorted: Array = options.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["days"]) - float(b["days"])) > 1.0e-9:
			return float(a["days"]) < float(b["days"])
		return float(a["dv"]) < float(b["dv"]))
	var out: Array = []
	var best_dv := INF
	for option: Dictionary in sorted:
		if float(option["dv"]) < best_dv - MIN_SAVING_KMS or out.is_empty():
			out.append(option)
			best_dv = float(option["dv"])
	return out


## The index in the front of the option with the smallest dv + lambda x days (the earliest one if two cost the same).
static func pick(front_list: Array, lam: float) -> int:
	var best := 0
	var best_cost := INF
	for i in front_list.size():
		var option: Dictionary = front_list[i]
		var cost := float(option["dv"]) + lam * float(option["days"])
		if cost < best_cost - 1.0e-12:
			best_cost = cost
			best = i
	return best


## The knee of the front: the option farthest below the straight line between the fastest and the cheapest one, both axes scaled to 0..1.
static func knee(front_list: Array) -> int:
	var n := front_list.size()
	if n < 3:
		return 0
	var d0 := float((front_list[0] as Dictionary)["days"])
	var d1 := float((front_list[n - 1] as Dictionary)["days"])
	var v0 := float((front_list[n - 1] as Dictionary)["dv"])
	var v1 := float((front_list[0] as Dictionary)["dv"])
	if d1 - d0 < 1.0e-9 or v1 - v0 < 1.0e-9:
		return 0
	var best := 0
	var best_depth := -INF
	for i in n:
		var x := (float((front_list[i] as Dictionary)["days"]) - d0) / (d1 - d0)
		var y := (float((front_list[i] as Dictionary)["dv"]) - v0) / (v1 - v0)
		var depth := 1.0 - x - y
		if depth > best_depth + 1.0e-12:
			best_depth = depth
			best = i
	return best


## A slider position at which the option `index` of the front is the chosen one: the middle of its range of positions. An option that is
## never chosen (it lies above the convex hull of the front) gets the position that chooses the option nearest to it in the list.
static func position_for(front_list: Array, index: int) -> float:
	var hits: Array = []
	var nearest := INF
	var nearest_s := 0.5
	for k in SCAN_STEPS + 1:
		var s := float(k) / float(SCAN_STEPS)
		var chosen := pick(front_list, lambda_at(front_list, s))
		if chosen == index:
			hits.append(s)
		var gap := absf(float(chosen - index))
		if gap < nearest:
			nearest = gap
			nearest_s = s
	if not hits.is_empty():
		return float(hits[int(hits.size() * 0.5)])
	return nearest_s


## Chooses one of the options. dv_limit: what the ship can afford (km/s); options above it are left out (if none is left the cheapest one is
## kept, the plan will say that it cannot be afforded). Uses `slider` (-1: the knee). Stores `last` and returns the chosen option, or {} for
## no options.
static func choose(options: Array, dv_limit: float) -> Dictionary:
	last = {}
	if options.is_empty():
		return {}
	var usable: Array = []
	for option: Dictionary in options:
		if float(option["dv"]) <= dv_limit:
			usable.append(option)
	if usable.is_empty():
		var cheapest: Dictionary = options[0]
		for option: Dictionary in options:
			if float(option["dv"]) < float(cheapest["dv"]):
				cheapest = option
		usable = [cheapest]
	var front_list := front(usable)
	var s := slider
	if front_list.size() < 2:
		last = {"front": _summary(front_list), "index": 0, "slider": -1.0, "lambda": 0.0}
		return front_list[0]
	if s < 0.0:
		s = 0.0   # (0.3.100, Jon) the slider starts at the least fuel, not at the knee of the curve (position_for(front_list, knee(front_list)) before)
	var lam_now := lambda_at(front_list, s)
	var index := pick(front_list, lam_now)
	last = {"front": _summary(front_list), "index": index, "slider": s, "lambda": lam_now}
	return front_list[index]


static func _summary(front_list: Array) -> Array:
	var out: Array = []
	for option: Dictionary in front_list:
		out.append({"dv": float(option["dv"]), "days": float(option["days"])})
	return out


## "1.8 km/s, 20 d" (or hours for less than two days).
static func describe(dv_kms: float, days: float) -> String:
	return "%.2f %s, %s" % [UnitFormat.speed_kms(dv_kms), UnitFormat.speed_kms_unit(), UnitFormat.duration(days)]   # (0.3.61) days, hours, minutes, seconds
