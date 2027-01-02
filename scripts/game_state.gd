class_name GameState
extends RefCounted
## The shared state of the running game, kept in static variables so that it survives switching
## between screens (scenes) and needs no autoload. Every screen reads and writes it directly:
## the game clock, the loaded data, the ship and its mission, the facilities and the budget.

const DATA_PATH := "res://data/bodies.json"
const FACILITIES_PATH := "res://data/facilities.json"
const RECIPES_PATH := "res://data/recipes.json"   # (0.5.10, E7)
const SETTINGS_PATH := "res://data/settings.json"
const RESOURCES_PATH := "res://data/resources.json"   # (0.5.1)
const DEFAULT_DESIGN_PATH := "res://data/default_design.json"   # (0.4.36) the starting ship
const DESIGN_PATH := "user://ship_design.json"  # written by the ship design screen
const NEW_DESIGN_PATH := "user://new_ship_design.json"  # (0.4.29) the design of the new ship (the ship design screen in the mode Build New Ship)
const DEFAULT_SHIP_DV_KMS := 10.0
const DEFAULT_SHIP_PROPELLANT_KG := 120000.0
const DEFAULT_SHIP_VE_MS := 3900.0   # effective exhaust velocity of the default ship
const DEFAULT_SHIP_PAYLOAD_KG := 5000.0
const DEFAULT_SHIP_THRUST_KN := 1000.0
const TINY_SOI_RADII := 5.0         # a sphere of influence smaller than this many body radii counts as none (Phobos, Deimos)
const CONTEXT_HYSTERESIS := 1.05   # the ship leaves a context at this multiple of its radius (and enters it at 1.0)
const VIEW_FILL := 0.9          # share of the half screen width that the widest orbit of a view fills

## Greatest distance (km) by which a transfer may miss the centre of its target for the curved approach to be drawn.
const ROUTE_FADE_LENGTHS := 6.0  # the jump at escape / insertion fades out over this many times its size
const DEFAULT_SHIELD_CM := 15.0
const HULL_HEAT_MJ_M2 := 15.0   # (0.3.42) the heat the bare hull of a ship takes before it is destroyed: that of 1 cm of heat shield (AeroBraking.SHIELD_MJ_PER_M2_CM)
const AERO_WARP_INDEX := 1   # time flow drops to this (1 min/s) when the ship reaches the upper atmosphere
const WARP_STEPS := [1.0 / 86400.0, 1.0 / 1440.0, 1.0 / 24.0, 1.0, 10.0, 100.0, 1000.0]  # game days per real second
const WARP_LABELS := ["real time", "1 min/s", "1 h/s", "1 day/s", "10 days/s", "100 days/s", "1000 days/s"]

# Data (loaded once from the data files).
static var data_loaded := false
static var bodies: Dictionary = {}          # id -> body dictionary
static var children: Dictionary = {}        # id -> array of child ids
static var facility_types: Dictionary = {}  # id -> facility type dictionary
static var recipes: Dictionary = {}  # (0.5.10) id -> recipe dictionary
static var start_facilities: Array = []
static var start_budget_eur := 0.0
static var propellant_price_eur_per_kg := 0.0
## (0.4.20) The one margin (seconds) every manoeuvre keeps beyond the turn of the ship: a burn can start this long after the half turn is done.
const BURN_MARGIN_S := 5.0
static var shield_cost_eur_per_kg := 0.0
static var design_mode := "refit"   # (0.4.29) what the ship design screen was opened for: "new" (Build New Ship) or "refit" (Refit Existing Ship); not saved
static var ship_design: Dictionary = {}   # (0.4.30) the design of the selected ship as the ship design screen saves it ({} = the defaults of the screen); every ship has its own
static var ship_price_eur := 0.0   # (0.4.27) the price of a new ship of the design on the ship design screen (from the saved design)
static var stop_reason := ""   # why the time flow was slowed down last (shown for a while, to find odd stops)
static var stop_ms := 0
static var rotation_max_deg_s := 180.0     # turning rate of a light ship ...
static var rotation_min_deg_s := 10.0      # ... and of a heavy one (log scale between the two masses)
static var rotation_light_mass_kg := 5000.0
static var rotation_heavy_mass_kg := 100000.0
static var heat_effect_min_mw_m2 := 0.1    # peak heat flux where the heating effect just shows ...
static var heat_effect_max_mw_m2 := 20.0   # ... and where it is at full strength (logarithmic in between)
static var start_jd := 0.0

# Game clock.
static var initialized := false
static var time_jd := 0.0
static var paused := true
static var planning_busy := false   # (0.3.17) a course is being calculated on another thread: the game time stands still
static var warp_index := 0

# The ship and its mission. legs: {parent, segment, t_start, label, kind}; kind is "orbit" or "transfer".
# The first leg is the orbit the ship is in when the mission is planned.
static var legs: Array = []
static var plan: Dictionary = {}
## While the player plans a course change in flight, plan is the draft and this is the plan that keeps running.
static var saved_plan: Dictionary = {}
static var route_draft: Dictionary = {}   # (0.3.18) the planner is open, the route is not calculated yet: {"target_id", "orbit" (rp_alt_km, ra_alt_km, offset_deg, dir)}
## The target orbit the player chose for each destination body: {rp_alt_km, ra_alt_km, offset_deg}.
static var target_orbits: Dictionary = {}
static var message := ""
static var abort_pending_t := -1.0   # (0.3.37) an abort waits for the next burn: the time the ship leaves its plan (-1: none)
static var ship_lost := false   # true once the ship has been lost: the screen draws no ship and no course
static var lost_event: Dictionary = {}   # {text, burn}: set when the ship is lost; the screen shows it and clears it
static var ship_name := "Ship"
static var cargo: Array = []   # facility type ids of the kits the ship carries
static var cargo_stock: Dictionary = {}   # (0.5.1) resource id -> kg of the goods the ship carries
static var resource_types: Dictionary = {}   # (0.5.1) data/resources.json: id -> {name, storage_class, density_kg_m3, price_eur_per_kg}
static var resource_order: Array = []
static var storage_class_names: Dictionary = {}
static var hold_reference_density_kg_m3 := 500.0

# The ship's tanks: a delta-v tank. The design gives a capacity in kg of propellant and in km/s; the
# two are linked by the rocket equation for an equivalent single stage (effective exhaust velocity and
# dry mass), so burning delta-v uses up propellant mass and refuelling restores it.
static var ship_dv_kms := DEFAULT_SHIP_DV_KMS           # capacity
static var ship_payload_kg := DEFAULT_SHIP_PAYLOAD_KG   # cargo capacity
static var ship_fuel_capacity_kg := DEFAULT_SHIP_PROPELLANT_KG
static var ship_ve_ms := DEFAULT_SHIP_VE_MS
static var ship_thrust_kn := DEFAULT_SHIP_THRUST_KN   # thrust of the first stage; sets how long burns take
static var ship_dry_kg := DEFAULT_SHIP_PROPELLANT_KG / (exp(DEFAULT_SHIP_DV_KMS * 1000.0 / DEFAULT_SHIP_VE_MS) - 1.0) - DEFAULT_SHIP_PAYLOAD_KG
# The heat shield: thickness, area, and the heat load (MJ/m2) it has already absorbed. Health drops when a
# pass overloads the shield or the g limit.
static var ship_shield_cm := DEFAULT_SHIELD_CM
static var ship_shield_area_m2 := AeroBraking.area_for_mass(DEFAULT_SHIP_PROPELLANT_KG * (1.0 + 1.0 / (exp(DEFAULT_SHIP_DV_KMS * 1000.0 / DEFAULT_SHIP_VE_MS) - 1.0)))
static var shield_used_mj_m2 := 0.0
static var ship_g_limit := 10.0   # (0.3.69) the hull acceleration limit (g) of the ship design: the peak deceleration of aerobraking above it damages the ship
static var ship_health := 1.0
static var ship_fuel_kg := -1.0                         # current propellant; negative = not set yet
static var ship_burned := false                         # true once the ship has used any delta-v
static var ship_dv_source := "default value; design a ship on the ship design screen"
static var entered_index := -1                          # (0.4.14) the ship that is the working copy while another one is selected (_enter_ship), else -1
static var firing_event := false                        # (0.4.14) true while _fire_event brings a ship up to date (it makes the dialog itself)
static var landed_on := ""                              # (0.5.6, E6) the id of the body the ship stands on, "" = not landed (the orbit leg it left stays in the legs, not flown)
static var docked_with := -1                            # (0.4.12) the index of the ship this one has docked with (set on the ship that arrived), -1 = not docked
static var ship_context_id := ""                        # the body whose space the ship is in (see update_ship_context); "" = not worked out yet

# Facilities: id -> state dictionary (type values plus body, name, stock_kg and last_jd).
static var facilities: Dictionary = {}
static var route_notice := ""   # (0.5.29) why a route stopped: the Operations screen shows it once
static var route_job: Dictionary = {}   # (0.5.28) the route that runs automatically: {"route", "ship", "loaded", "planning", "note"}; empty when none
static var routes: Array = []   # (0.5.27) the saved cargo routes: {"resource", "kg", "from_body", "from_level", "to_body", "to_level"}; a level is "ground", "orbit" or (destination only) "ship"
static var body_ops: Dictionary = {}   # (0.5.24) body id -> {"share": {resource: weight}, "mine_goal": {resource: kg}, "prod_goal": {product: kg}}: the mining split and the goals of a body (saved)
static var operations_body := ""   # (0.5.24) the body the Operations screen shows (not saved)
static var map_focus_body := ""   # (0.5.25) the body that the orbit map was focused on when it was left (the Operations screen opens on it; not saved)
static var budget_eur := 0.0

# (0.4.1) Several ships. ships has one entry per ship, {"state": Dictionary}. The variables above (legs, plan, ... ship_context_id) are the working copy
# of the active ship (the selected one); its entry is brought up to date only when the ship is switched (switch_ship). The time, the budget and the
# facilities are shared by all ships.
static var ships: Array = []
static var active_ship := 0

# Per-screen choices that are kept when switching screens.
static var view_frame_index := 0
static var view_target_id := "moon"


## Loads the data once and makes sure the game has been started. Returns false if the data is missing.
static func load_data() -> bool:
	if not data_loaded:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("Cannot read %s (on Android, add *.json to the export filter)." % DATA_PATH)
			return false
		start_jd = float(parsed["game_start"]["jd"])
		bodies = {}
		children = {}
		for body in parsed["bodies"]:
			bodies[body["id"]] = body
			children[body["id"]] = []
		for id in bodies:
			var parent_id: Variant = bodies[id]["parent"]
			if parent_id != null:
				children[parent_id].append(id)
		var facility_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(FACILITIES_PATH))
		facility_types = {}
		if typeof(facility_data) == TYPE_DICTIONARY:
			for type in facility_data["types"]:
				facility_types[type["id"]] = type
		recipes = {}
		var recipe_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECIPES_PATH))
		if typeof(recipe_data) == TYPE_DICTIONARY:
			for recipe: Dictionary in (recipe_data as Dictionary)["recipes"]:
				recipes[str(recipe["id"])] = recipe
		_load_resources()
		var settings: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if typeof(settings) == TYPE_DICTIONARY:
			start_budget_eur = float(settings["start_budget_eur"])
			start_facilities = settings["start_facilities"]
			propellant_price_eur_per_kg = float(settings.get("propellant_price_eur_per_kg", 0.0))
			shield_cost_eur_per_kg = float(settings.get("shield_cost_eur_per_kg", 0.0))
			rotation_max_deg_s = float(settings.get("rotation_rate_max_deg_s", rotation_max_deg_s))
			rotation_min_deg_s = float(settings.get("rotation_rate_min_deg_s", rotation_min_deg_s))
			rotation_light_mass_kg = float(settings.get("rotation_light_mass_kg", rotation_light_mass_kg))
			rotation_heavy_mass_kg = float(settings.get("rotation_heavy_mass_kg", rotation_heavy_mass_kg))
			heat_effect_min_mw_m2 = float(settings.get("heat_effect_min_mw_m2", heat_effect_min_mw_m2))
			heat_effect_max_mw_m2 = float(settings.get("heat_effect_max_mw_m2", heat_effect_max_mw_m2))
		data_loaded = true
	if not initialized:
		load_ship_design(true)   # (0.4.24) the defaults a save is completed from; a saved state replaces everything
		if not GameSave.load_saved():
			reset_mission()
	return true


## Back to the start: time paused at the start date, the ship in a parking orbit around Earth, no plan,
## the starting facilities and budget.
static func reset_mission() -> void:
	initialized = true
	time_jd = start_jd
	paused = true
	warp_index = 0
	plan = {}
	saved_plan = {}
	route_draft = {}
	target_orbits = {}
	message = ""
	cargo = []
	cargo_stock = {}
	legs = [_start_leg(_start_body(1))]   # (0.4.5) the start body of ship 1 is a setting (Settings > Starting conditions)
	ship_burned = false
	docked_with = -1
	landed_on = ""   # (0.5.9, B-109) a reset puts the first ship back in orbit, not on the ground
	ship_fuel_kg = ship_fuel_capacity_kg
	shield_used_mj_m2 = 0.0
	ship_health = 1.0
	lost_event = {}
	ship_lost = false
	abort_pending_t = -1.0
	budget_eur = 0.0
	ledger = []
	ledger_totals = {}
	earn("start", UserSettings.number("start_budget_billion_eur") * 1.0e9, "Starting budget")   # (0.4.5) a setting; start_budget_eur of settings.json is not used any more; (0.4.26) the first entry of the ledger
	facilities = {}
	body_ops = {}
	routes = []
	route_job = {}
	for entry in start_facilities:
		create_facility(str(entry["type"]), str(entry["body"]), entry.get("goods", {}))   # (0.5.3) a depot can start with goods
	# (0.4.5) The starting ships (number and place are settings): ship 1 as set up above, the others copies of its design in a circular orbit round their start body.
	active_ship = 0
	ship_design = {}
	load_ship_design(true)
	var first := _capture_ship()
	ships = [{"state": first}]
	for n in range(2, clampi(int(UserSettings.number("start_ship_count")), 1, MAX_START_SHIPS) + 1):
		ships.append({"state": _start_ship_state(first, _start_body(n), n)})
	event_list = []
	event_list_valid = false
	event_dialogs = []
	event_resume_set = false
	GameSave.save()   # (0.4.24) a reset replaces the saved game at once


const MAX_START_SHIPS := 4


## (0.4.24, Jon) The state that is saved (GameSave): the time, the budget, the facilities, every ship (the active ship's working copy is stored first) and
## the ship targets of the planner. {} when the state cannot be saved now (another ship is entered for a moment, or a course is being calculated).
static func export_state() -> Dictionary:
	if not initialized or entered_index >= 0 or planning_busy or ships.is_empty():
		return {}
	var ship_list: Array = []
	for i in ships.size():
		var state: Dictionary = _capture_ship() if i == active_ship else ((ships[i] as Dictionary)["state"] as Dictionary)
		var entry: Dictionary = (ships[i] as Dictionary).duplicate()
		entry["state"] = state.duplicate(true)
		ship_list.append(entry)
	var ship_bodies: Dictionary = {}
	for id: String in bodies:
		if str((bodies[id] as Dictionary).get("type", "")) == "ship":
			ship_bodies[id] = (bodies[id] as Dictionary).duplicate(true)
	return {
		"time_jd": time_jd, "budget_eur": budget_eur, "facilities": facilities.duplicate(true), "body_ops": body_ops.duplicate(true), "routes": routes.duplicate(true), "route_job": route_job.duplicate(true), "ships": ship_list, "active_ship": active_ship,
		"ship_bodies": ship_bodies, "view_target_id": view_target_id, "start_jd": start_jd, "ledger": ledger.duplicate(true), "ledger_totals": ledger_totals.duplicate(),
	}


## (0.4.24, Jon) Takes a saved state (see export_state) as the state of the game, paused. Entries that an older save does not have are filled from the
## state of a new ship (the save is tried even when the game has changed since). False when the save has no ships or no time.
static func import_state(saved: Dictionary) -> bool:
	var ship_list: Variant = saved.get("ships", null)
	if not (ship_list is Array) or (ship_list as Array).is_empty() or not saved.has("time_jd"):
		return false
	var defaults := _capture_ship()   # the working copy as it is now (the values of a new game): used for entries the save lacks
	var restored: Array = []
	for entry: Variant in ship_list as Array:
		if not (entry is Dictionary) or not ((entry as Dictionary).get("state", null) is Dictionary):
			return false
		var state: Dictionary = (entry as Dictionary)["state"]
		if not state.has("design") and bool(state.get("own_design", false)):
			state["design"] = {}   # (a ship of build 0.4.29 that was built from its own design: its stage values were not kept, the Refit screen starts from the defaults)
		for key: String in defaults:
			if not state.has(key):
				var fill: Variant = defaults[key]
				if fill is Dictionary:
					fill = (fill as Dictionary).duplicate(true)
				elif fill is Array:
					fill = (fill as Array).duplicate(true)
				state[key] = fill
		var legs_value: Variant = state["legs"]
		if not (legs_value is Array) or (legs_value as Array).is_empty():
			return false
		restored.append(entry)
	time_jd = float(saved["time_jd"])
	budget_eur = float(saved.get("budget_eur", budget_eur))
	var ledger_value: Variant = saved.get("ledger", null)
	ledger = ledger_value if ledger_value is Array else []   # (0.4.26) a game saved before the ledger has none: the finance screen shows the part it cannot explain
	var totals_value: Variant = saved.get("ledger_totals", null)
	ledger_totals = totals_value if totals_value is Dictionary else {}
	var facility_value: Variant = saved.get("facilities", null)
	if facility_value is Dictionary:
		facilities = facility_value
		for entry in start_facilities:   # (0.5.3) a game saved before the cargo depots gets them (a starting facility that is missing is created)
			if not facilities.has("%s_%s" % [str(entry["type"]), str(entry["body"])]):
				create_facility(str(entry["type"]), str(entry["body"]), entry.get("goods", {}))
	var ops_value: Variant = saved.get("body_ops", null)
	var routes_value: Variant = saved.get("routes", null)
	routes = (routes_value as Array) if routes_value is Array else []   # (0.5.27)
	var job_value: Variant = saved.get("route_job", null)
	route_job = (job_value as Dictionary) if job_value is Dictionary else {}   # (0.5.28)
	body_ops = ops_value if ops_value is Dictionary else {}   # (0.5.24) a game saved before the mining menu has no split: the mines keep their resources
	ships = restored
	active_ship = clampi(int(saved.get("active_ship", 0)), 0, ships.size() - 1)
	var ship_body_value: Variant = saved.get("ship_bodies", null)
	if ship_body_value is Dictionary:
		for id: String in ship_body_value:
			bodies[id] = (ship_body_value as Dictionary)[id]
	view_target_id = str(saved.get("view_target_id", view_target_id))
	initialized = true
	entered_index = -1
	firing_event = false
	_restore_ship((ships[active_ship] as Dictionary)["state"])
	paused = true
	warp_index = 0
	AeroBraking.request = {"mode": "auto"}
	AeroBraking.reserve_kms = 0.0
	FlightPlanner.flyby_mode = false
	PlanOptions.slider = -1.0
	PlanOptions.last = {}
	event_list = []
	event_list_valid = false
	event_dialogs = []
	event_resume_set = false
	return true


## (0.4.5) The body ship number n (1 to MAX_START_SHIPS) starts at, from the settings (Earth if the setting names no body).
static func _start_body(n: int) -> String:
	var id := str(UserSettings.get_value("start_ship_%d" % n))
	return id if bodies.has(id) else "earth"


## (0.4.5) The first leg of a ship: a circular orbit round a body at its default orbit altitude.
static func _start_leg(body_id: String) -> Dictionary:
	var body: Dictionary = bodies[body_id]
	var radius := float(body["radius_km"]) + float(body["default_orbit_altitude_km"])
	var segment := TransferPlanner.circular_segment(radius, float(body["gm_km3_s2"]), start_jd, 0.0)
	return {"parent": body_id, "segment": segment, "t_start": start_jd, "label": "Orbit around %s" % str(body["name"]), "kind": "orbit"}


## (0.4.1, 0.4.5) The state of another starting ship: the design of the first, in a circular orbit round its start body, with full tanks and nothing planned.
static func _start_ship_state(first: Dictionary, body_id: String, number: int) -> Dictionary:
	var second: Dictionary = first.duplicate()
	second["legs"] = [_start_leg(body_id)]
	second["plan"] = {}
	second["saved_plan"] = {}
	second["route_draft"] = {}
	second["target_orbits"] = {}
	second["message"] = ""
	second["abort_pending_t"] = -1.0
	second["ship_lost"] = false
	second["lost_event"] = {}
	second["cargo"] = []
	second["cargo_stock"] = {}
	second["ship_name"] = "%s %d" % [str(first["ship_name"]), number]
	second["ship_fuel_kg"] = float(first["ship_fuel_capacity_kg"])
	second["ship_burned"] = false
	second["shield_used_mj_m2"] = 0.0
	second["ship_health"] = 1.0
	second["ship_context_id"] = ""
	second["docked_with"] = -1
	second["landed_on"] = ""
	second["design"] = (first.get("design", {}) as Dictionary).duplicate(true)
	return second


## (0.4.1) Everything that belongs to the active ship, as a dictionary (the containers are not copied: the working copy is replaced, not changed, when
## another ship is made active).
static func _capture_ship() -> Dictionary:
	return {
		"legs": legs, "plan": plan, "saved_plan": saved_plan, "route_draft": route_draft, "target_orbits": target_orbits, "message": message,
		"abort_pending_t": abort_pending_t, "ship_lost": ship_lost, "lost_event": lost_event, "ship_name": ship_name, "cargo": cargo, "cargo_stock": cargo_stock,
		"ship_dv_kms": ship_dv_kms, "ship_payload_kg": ship_payload_kg, "ship_fuel_capacity_kg": ship_fuel_capacity_kg, "ship_ve_ms": ship_ve_ms,
		"ship_thrust_kn": ship_thrust_kn, "ship_dry_kg": ship_dry_kg, "ship_shield_cm": ship_shield_cm, "ship_shield_area_m2": ship_shield_area_m2,
		"shield_used_mj_m2": shield_used_mj_m2, "ship_g_limit": ship_g_limit, "ship_health": ship_health, "ship_fuel_kg": ship_fuel_kg,
		"ship_burned": ship_burned, "ship_dv_source": ship_dv_source, "ship_context_id": ship_context_id, "docked_with": docked_with, "design": ship_design, "landed_on": landed_on,
	}


static func _restore_ship(state: Dictionary) -> void:
	legs = state["legs"]
	plan = state["plan"]
	saved_plan = state["saved_plan"]
	route_draft = state["route_draft"]
	target_orbits = state["target_orbits"]
	message = str(state["message"])
	abort_pending_t = float(state["abort_pending_t"])
	ship_lost = bool(state["ship_lost"])
	lost_event = state["lost_event"]
	ship_name = str(state["ship_name"])
	cargo = state["cargo"]
	cargo_stock = state.get("cargo_stock", {})   # (0.5.1) a game saved earlier has none
	ship_dv_kms = float(state["ship_dv_kms"])
	ship_payload_kg = float(state["ship_payload_kg"])
	ship_fuel_capacity_kg = float(state["ship_fuel_capacity_kg"])
	ship_ve_ms = float(state["ship_ve_ms"])
	ship_thrust_kn = float(state["ship_thrust_kn"])
	ship_dry_kg = float(state["ship_dry_kg"])
	ship_shield_cm = float(state["ship_shield_cm"])
	ship_shield_area_m2 = float(state["ship_shield_area_m2"])
	shield_used_mj_m2 = float(state["shield_used_mj_m2"])
	ship_g_limit = float(state["ship_g_limit"])
	ship_health = float(state["ship_health"])
	ship_fuel_kg = float(state["ship_fuel_kg"])
	ship_burned = bool(state["ship_burned"])
	ship_dv_source = str(state["ship_dv_source"])
	ship_context_id = str(state["ship_context_id"])
	docked_with = int(state.get("docked_with", -1))
	landed_on = str(state.get("landed_on", ""))   # (0.5.6) a game saved earlier has none
	ship_design = state.get("design", {})


## (0.4.1) Makes another ship the active (selected) one: the working copy of the ship that was active is stored, and the one of the new ship is loaded.
## The planners' own settings of the screen that was open (the aerobraking request, the fly-by, the slider) belong to the ship that was open and are reset.
static func switch_ship(index: int) -> bool:
	if index < 0 or index >= ships.size() or index == active_ship:
		return false
	if bool(((ships[index] as Dictionary)["state"] as Dictionary).get("ship_lost", false)):
		return false   # (0.4.33) a destroyed ship cannot be selected
	(ships[active_ship] as Dictionary)["state"] = _capture_ship()
	active_ship = index
	_restore_ship((ships[index] as Dictionary)["state"])
	AeroBraking.request = {"mode": "auto"}
	AeroBraking.reserve_kms = 0.0
	FlightPlanner.flyby_mode = false
	PlanOptions.slider = -1.0
	PlanOptions.last = {}
	event_list_valid = false
	for _n in 3:
		_tick_ship()   # (the events that happened to this ship while it was not selected are carried out)
	return true


# ---------------------------------------------------------------- (0.4.7) other ships as rendezvous targets
## A ship in a circular orbit that is not the selected one can be the target of a rendezvous (the planner treats it like Phobos or Deimos: a point on a
## circular orbit round the host that the ship has to meet). For that every such ship gets an entry in `bodies` (id "ship_<index>", type "ship"; not in
## `children`, so it is not drawn and not listed as a body): a copy of the Phobos data with the name, the host and the circular orbit of the ship.
## An entry stays when the ship moves on ("stale": true, no longer offered) because a plan that was made with it still needs it.
const SHIP_TARGET_PREFIX := "ship_"
const SHIP_OFFSET_KM := 1.0   # the docking tolerance: the ship ends its rendezvous this far (radially, towards the host) from the target ship


static func is_ship_target(id: String) -> bool:
	return id.begins_with(SHIP_TARGET_PREFIX) and bodies.has(id) and str(bodies[id].get("type", "")) == "ship"


## The index of the ship that a ship target stands for, or -1.
static func ship_target_index(id: String) -> int:
	return int(bodies[id]["ship_index"]) if is_ship_target(id) else -1


## Brings the entries of the ship targets up to date (positions of the orbits now). Called when the planner is opened and when a plan is calculated.
static func refresh_ship_targets() -> void:
	if bodies.is_empty() or not bodies.has("phobos"):
		return
	for i in ships.size():
		var id := "%s%d" % [SHIP_TARGET_PREFIX, i]
		var decay_steps: Array = []   # (0.4.13) the passes of a decaying orbit that are still to come: {t, ra, lost}
		if i != active_ship:
			# (0.4.10) A ship that is not selected is brought up to the present first (what switch_ship does when it is selected): a plan that ended
			# while it was not selected is only closed then (found in 0.4.9: the ship was offered only after it had been selected once).
			var saved := _enter_ship(i)
			for _n in 3:
				_tick_ship()
			var now_leg: Dictionary = legs[leg_index_at(time_jd)]
			if str(now_leg["kind"]) == "orbit" and not ship_lost:
				_ensure_decay(now_leg)
				var all_steps: Array = (now_leg["decay"] as Dictionary)["steps"]
				for k in range(int((now_leg["decay"] as Dictionary)["next"]), all_steps.size()):
					var step_k: Dictionary = all_steps[k]
					decay_steps.append({"t": float(step_k["t"]), "t_entry": float(step_k["t_entry"]), "ra": float(step_k["ra"]), "lost": bool(step_k["lost"])})
			_leave_ship(i, saved)
		var state: Dictionary = _capture_ship() if i == active_ship else (ships[i] as Dictionary)["state"]
		var ship_legs: Array = state["legs"]
		var leg: Dictionary = ship_legs[_leg_index_in(ship_legs, time_jd)]
		var segment: Dictionary = leg["segment"]
		var gap_km: float = 2.0 * float(segment["semi_major_axis_km"]) * float(segment["eccentricity"])   # apoapsis less periapsis
		var is_last := _leg_index_in(ship_legs, time_jd) == ship_legs.size() - 1
		var finished := _plan_finished_in(state)
		# (0.4.8) A target ship counts as circular when its apsides differ by less than the docking tolerance (the ship that plans must be circular to 10 m).
		# (0.4.17) Also a ship in an elliptical orbit, if its periapsis is above the atmosphere (the phasing burns are at its apsides; an orbit that
		# dips into the atmosphere decays and is not offered, except a circular one as before).
		var elliptical_ok := false
		if bodies.has(str(leg["parent"])) and str(leg["parent"]) != "sun":
			var min_peri: float = FlightPlanner._phase_min_periapsis(bodies[str(leg["parent"])])
			elliptical_ok = float(segment["semi_major_axis_km"]) * (1.0 - float(segment["eccentricity"])) >= min_peri and decay_steps.is_empty()
			# (0.4.18) An elliptical orbit that dips into the atmosphere is offered too, while it has passages left (a safe orbit has to fit under its apoapsis).
			# (0.4.22) Also when the decay is too slow to make any passes (decay_steps empty): a periapsis in the upper atmosphere is enough (found in 0.4.21: p159 a~40000 was not offered).
			if not elliptical_ok and gap_km >= 2.0 * SHIP_OFFSET_KM:
				elliptical_ok = float(segment["semi_major_axis_km"]) * (1.0 + float(segment["eccentricity"])) - SHIP_OFFSET_KM >= min_peri + 10.0
		# (0.4.22) A ship that is docked with the selected ship (directly or through other ships) is no target any more.
		var in_group := i != active_ship and docked_group(active_ship).has(i)
		var eligible := i != active_ship and not in_group and not bool(state["ship_lost"]) and str(state.get("landed_on", "")) == "" and str(leg["kind"]) == "orbit" and is_last and finished \
				and bodies.has(str(leg["parent"])) and str(leg["parent"]) != "sun" and (gap_km < 2.0 * SHIP_OFFSET_KM or elliptical_ok)
		if i != active_ship and not eligible:
			TransferSolver._log("ship target %d (%s) not offered: lost %s, leg %s, last leg %s, plan finished %s, apsis gap %.3f km" % [
					i, str(state["ship_name"]), str(state["ship_lost"]), str(leg["kind"]), str(is_last), str(finished), gap_km])
		if eligible:
			var body: Dictionary = (bodies["phobos"] as Dictionary).duplicate(true)
			body["id"] = id
			body["name"] = str(state["ship_name"])
			body["type"] = "ship"
			body["parent"] = str(leg["parent"])
			body["radius_km"] = 0.5
			body["default_orbit_altitude_km"] = SHIP_OFFSET_KM
			body["orbit_segments"] = [segment]
			body["base_segment"] = segment.duplicate(true)   # (0.4.13) the orbit now; with decay_steps the orbit at any later time: ship_target_segment_at
			body["decay_steps"] = decay_steps
			body["ship_index"] = i
			body["stale"] = false
			bodies[id] = body
		elif bodies.has(id):
			(bodies[id] as Dictionary)["stale"] = true


## (0.5.32, B-122) "" when ship `index` can be the target of a rendezvous of the selected ship in orbit round `body_id` now, else why not (words that follow the ship's name).
## One rule for the button, the dry run and the driver of an automatic route: the same conditions as refresh_ship_targets uses for the list of targets.
static func ship_target_problem(index: int, body_id: String) -> String:
	if index < 0 or index >= ships.size():
		return "is not in the game any more"
	if index == active_ship:
		return "is the ship that runs the route"
	refresh_ship_targets()
	var state: Dictionary = (ships[index] as Dictionary)["state"]
	if bool(state["ship_lost"]):
		return "is lost"
	if str(state.get("landed_on", "")) != "":
		return "has landed"
	if docked_group(active_ship).has(index):
		return "is docked with this ship"
	var ship_legs: Array = state["legs"]
	var leg_at := _leg_index_in(ship_legs, time_jd)
	var leg: Dictionary = ship_legs[leg_at]
	if str(leg["kind"]) != "orbit" or leg_at != ship_legs.size() - 1 or not _plan_finished_in(state):
		return "has begun a mission or is manoeuvring, so it cannot be a target for a rendezvous until it has finished"
	if str(leg["parent"]) != body_id:
		return "is not in orbit round %s" % (str(bodies[body_id]["name"]) if bodies.has(body_id) else body_id)
	var id := "%s%d" % [SHIP_TARGET_PREFIX, index]
	if not bodies.has(id) or bool((bodies[id] as Dictionary).get("stale", false)):
		return "is in an orbit that cannot be a target (its periapsis is in the atmosphere)"
	return ""


## (0.4.12) Docking. A rendezvous with a ship that ends (the last plan, not a stage 1 with a phasing to come) docks the ship with its target: the ship
## takes over the orbit of the target (the two are at the same place and stay together), `docked_with` is set on the ship that arrived and a message is
## made. The ships stay separate ships. While docked neither can plan a manoeuvre; "Undock" ends the link (the ships stay on the same orbit).
static func _dock_after_rendezvous(finished: Dictionary) -> void:
	var target_id := str(finished.get("rendezvous_id", ""))
	if ship_lost or not is_ship_target(target_id):
		return
	var tail: Dictionary = legs[legs.size() - 1]
	if str(tail["kind"]) != "orbit":
		return
	tail["segment"] = ship_target_segment_at(target_id, time_jd)
	tail.erase("decay")
	tail["dock_t"] = time_jd   # (0.4.19) the orbit of the docked ships from now on: see _decay_group_info
	tail["dock_segment"] = (tail["segment"] as Dictionary).duplicate(true)
	docked_with = int(bodies[target_id]["ship_index"])
	message = "Docked with %s." % str(bodies[target_id]["name"])
	_dock_log("docking step: %s docks with %s (dialog setting %s)" % [ship_name, str(bodies[target_id]["name"]), str(UserSettings.flag("pause_event_dock"))])
	# (0.4.14) A ship that is not selected and docks outside the event list (brought up to date by something else than its event) still gets its dialog.
	if entered_index >= 0 and entered_index != active_ship and not firing_event and UserSettings.flag("pause_event_dock"):
		event_dialogs.append({"ship": entered_index, "name": ship_name, "kind": "dock", "t": time_jd,
				"text": "%s docks with %s." % [ship_name, str(bodies[target_id]["name"])]})
		if not event_resume_set:
			event_resume_set = true
			event_resume_paused = paused
			event_resume_warp = warp_index
		paused = true


## (0.4.19) The index of the ship whose state is in the working variables: the selected ship, or the ship that is entered for a moment (events, catching up).
static func _cur_index() -> int:
	return entered_index if entered_index >= 0 else active_ship


static func _docked_flag(index: int) -> int:
	if index == _cur_index():
		return docked_with
	return int(((ships[index] as Dictionary)["state"] as Dictionary).get("docked_with", -1))


## (0.4.14) All the ships that are docked with ship `index`, directly or through other docked ships (several ships can dock with one: later a station).
## Each ship is lost or survives on its own: a lost ship is no part of a group and breaks the chain.
static func docked_group(index: int) -> Array:
	var group: Array = []
	if _lost_flag(index):
		return group
	var seen: Array = [index]
	var queue: Array = [index]
	while not queue.is_empty():
		var current: int = queue.pop_front()
		for i in ships.size():
			if seen.has(i) or _lost_flag(i):
				continue
			if _docked_flag(i) == current or _docked_flag(current) == i:
				seen.append(i)
				queue.append(i)
				group.append(i)
	return group


## One ship that ship `index` is docked with, or -1 when it is not docked.
static func docked_partner(index: int) -> int:
	var group := docked_group(index)
	return -1 if group.is_empty() else int(group[0])


## The ships that ship `index` is docked with directly (not those that are only linked through another ship).
static func docked_direct(index: int) -> Array:
	var out: Array = []
	if _lost_flag(index):
		return out
	for i in ships.size():
		if i == index or _lost_flag(i):
			continue
		if _docked_flag(i) == index or _docked_flag(index) == i:
			out.append(i)
	return out


## The names of the ships docked directly with ship `index`, "A, B", or "" (0.4.15: only the direct partners, not the whole group).
static func docked_names(index: int) -> String:
	var names: PackedStringArray = []
	for i: int in docked_direct(index):
		names.append(ship_name_at(i))
	return ", ".join(names)


## (0.4.16) Propellant of any ship (the stored state for a ship that is not selected). A tank that is not set yet counts as full.
static func fuel_of(index: int) -> float:
	var value := ship_fuel_kg if index == _cur_index() else float(((ships[index] as Dictionary)["state"] as Dictionary)["ship_fuel_kg"])
	return fuel_capacity_of(index) if value < 0.0 else value


## (0.5.28, Jon) The tank capacity of any ship (the ships have designs of their own, so the tanks differ).
static func fuel_capacity_of(index: int) -> float:
	if index == _cur_index():
		return ship_fuel_capacity_kg
	return float(((ships[index] as Dictionary)["state"] as Dictionary).get("ship_fuel_capacity_kg", ship_fuel_capacity_kg))


static func _set_fuel_of(index: int, kg: float) -> void:
	var value := clampf(kg, 0.0, fuel_capacity_of(index))
	if index == active_ship:
		ship_fuel_kg = value
	else:
		((ships[index] as Dictionary)["state"] as Dictionary)["ship_fuel_kg"] = value


## (0.4.16) Propellant transfer between docked ships (design step 5, refuelling at a rendezvous): puts ship `index` at `new_kg` of propellant and the
## ship `partner` (docked with it directly) at the rest of the two, so that nothing is lost or made. Free and immediate. All ships have the same tanks
## for now, so the new level has to keep both between empty and full. Returns the propellant moved from `index` to `partner` (negative: the other way).
static func transfer_propellant(index: int, partner: int, new_kg: float) -> float:
	if not docked_direct(index).has(partner):
		return 0.0
	var own := fuel_of(index)
	var total := own + fuel_of(partner)
	var low := maxf(0.0, total - fuel_capacity_of(partner))   # (0.5.28, Jon) each ship keeps to its own tank
	var high := minf(fuel_capacity_of(index), total)
	var level := clampf(new_kg, low, high)
	_set_fuel_of(index, level)
	_set_fuel_of(partner, total - level)
	var moved := own - level
	if absf(moved) >= 1.0:
		message = "%.0f kg of propellant moved from %s to %s." % [absf(moved), ship_name_at(index) if moved > 0.0 else ship_name_at(partner),
				ship_name_at(partner) if moved > 0.0 else ship_name_at(index)]
	return moved


## (0.4.15) Diagnostic line for the console (dock dialog that did not appear, 0.4.14 test 2).
## (0.4.34) One line for the console for each pass a ship takes and each loss it is scheduled for (the ship's name and index, the game time): to follow the passes of docked ships.
static func _damage_log(text: String) -> void:
	print("[Damage] t=%.5f ship %d '%s' (entered %d, selected %d): %s" % [time_jd, _cur_index(), ship_name, entered_index, active_ship, text])


static func _dock_log(text: String) -> void:
	print("[Dock] t=%.5f active=%d entered=%d firing=%s  %s" % [time_jd, active_ship, entered_index, str(firing_event), text])


static func _set_docked_flag(index: int, value: int) -> void:
	if index == active_ship:
		docked_with = value
	else:
		((ships[index] as Dictionary)["state"] as Dictionary)["docked_with"] = value


static func _lost_flag(index: int) -> bool:
	if index == _cur_index():
		return ship_lost
	return bool(((ships[index] as Dictionary)["state"] as Dictionary).get("ship_lost", false))


## Ends the docking of ship `index`: it leaves the ships that it is docked to directly (the others stay docked with each other).
static func undock(index: int) -> void:
	var old_group := docked_group(index)
	if old_group.is_empty():
		return
	# (0.4.19) The ships of the group are brought up to date first (their orbits decay together), then they part with the orbit they have now.
	var everyone: Array = [index] + old_group
	for j: int in everyone:
		if j != _cur_index() and not _lost_flag(j):
			var kept := _enter_ship(j)
			_tick_ship()
			_leave_ship(j, kept)
	var names: PackedStringArray = []
	var own := _docked_flag(index)
	if own >= 0 and own < ships.size():
		names.append(ship_name_at(own))
		_set_docked_flag(index, -1)
	for i in ships.size():
		if i != index and _docked_flag(i) == index:
			names.append(ship_name_at(i))
			_set_docked_flag(i, -1)
	# The ship that leaves flies on alone from this orbit; the ships that stay together start from it again.
	var orbit_now: Dictionary = (_tail_of(index)["segment"] as Dictionary).duplicate(true)
	for j: int in everyone:
		var tail := _tail_of(j)
		tail.erase("decay")
		if j != index and not docked_group(j).is_empty():
			tail["segment"] = orbit_now.duplicate(true)
			tail["dock_t"] = time_jd
			tail["dock_segment"] = orbit_now.duplicate(true)
		else:
			tail.erase("dock_t")
			tail.erase("dock_segment")
	message = "Undocked from %s." % ", ".join(names)


## True when the stored state of a ship has no plan that is still running (an inactive ship keeps a plan that ended while it was not selected
## until it is selected again; that plan is over, and a plan with a stage 2 that is still to be launched is not).
static func _plan_finished_in(state: Dictionary) -> bool:
	for key in ["plan", "saved_plan"]:
		var stored: Dictionary = state[key]
		if stored.is_empty():
			continue
		var follow: Variant = stored.get("follow_up")
		if follow is Dictionary and not (follow as Dictionary).is_empty():
			return false
		if not bool(stored.get("committed", false)):
			continue
		if time_jd < _plan_finish_time(stored):
			return false
	return true


## (0.4.13) The orbit of a target ship at time jd: its orbit now, lowered by the passes of a decaying orbit that are over by then (the same
## formulas as the time passage in _decay_orbit). Without decay it is the orbit now.
static func ship_target_segment_at(id: String, jd: float) -> Dictionary:
	var body: Dictionary = bodies[id]
	var segment: Dictionary = (body["base_segment"] as Dictionary).duplicate(true)
	var gm := float(bodies[str(body["parent"])]["gm_km3_s2"])
	var rp := float(segment["semi_major_axis_km"]) * (1.0 - float(segment["eccentricity"]))
	for step: Dictionary in body.get("decay_steps", []):
		if float(step["t"]) > jd or bool(step["lost"]):
			break
		var ra := float(step["ra"])
		var a_new := 0.5 * (rp + ra)
		segment["epoch_jd"] = float(step["t"])
		segment["mean_anomaly_deg"] = 0.0
		segment["semi_major_axis_km"] = a_new
		segment["eccentricity"] = (ra - rp) / (ra + rp)
		segment["mean_motion_deg_per_day"] = TransferPlanner.mean_motion_deg_per_day(gm, a_new) * float(Kepler.direction(segment))
	return segment


## True when the orbit of a target ship is lowered by the atmosphere (it has passes still to come); `lost_at` is when it is lost then, or -1.
static func ship_target_decay(id: String) -> Dictionary:
	var steps: Array = bodies[id].get("decay_steps", [])
	var lost_at := -1.0
	for step: Dictionary in steps:
		if bool(step["lost"]):
			lost_at = float(step["t"])
			break
	return {"decaying": not steps.is_empty(), "lost_at": lost_at}


## (0.4.18) The apoapsis passages of a target ship whose orbit decays (each periapsis pass lowers its apoapsis, see decay_steps): {t, ra, rp, segment (the
## orbit it has at that passage)}, not before t_min, for every orbit it still has until it is lost (one passage per orbit).
static func ship_target_passages(id: String, t_min: float) -> Array:
	var out: Array = []
	if not is_ship_target(id):
		return out
	var body: Dictionary = bodies[id]
	var segments: Array = [(body["base_segment"] as Dictionary).duplicate(true)]
	var starts: Array = [time_jd]
	for step: Dictionary in body.get("decay_steps", []):
		if bool(step["lost"]):
			break
		starts.append(float(step["t"]))
		segments.append(ship_target_segment_at(id, float(step["t"])))
	for k in segments.size():
		var segment: Dictionary = segments[k]
		var t_apo := FlightPlanner._anomaly_time(segment, 180.0, float(starts[k]))
		var valid_until := float(starts[k + 1]) if k + 1 < starts.size() else 1.0e12
		if t_apo >= valid_until or t_apo < t_min:
			continue
		var a := float(segment["semi_major_axis_km"])
		var e := float(segment["eccentricity"])
		out.append({"t": t_apo, "ra": a * (1.0 + e), "rp": a * (1.0 - e), "segment": segment})
		# (0.4.22) An orbit that does not decay (no passes: the decay is too slow) is the same at every apoapsis: the next orbits are passages too.
		if body.get("decay_steps", []).is_empty():
			var period := FlightPlanner._period_days(float(bodies[str(body["parent"])]["gm_km3_s2"]), a)
			for n in range(1, 8):
				out.append({"t": t_apo + period * float(n), "ra": a * (1.0 + e), "rp": a * (1.0 - e), "segment": segment})
	return out


## The ship targets round a body that the planner offers (not stale).
static func ship_target_ids(host_id: String) -> Array:
	var out: Array = []
	for i in ships.size():
		var id := "%s%d" % [SHIP_TARGET_PREFIX, i]
		if bodies.has(id) and str(bodies[id]["parent"]) == host_id and not bool(bodies[id].get("stale", false)):
			out.append(id)   # (0.4.12 no filter for the direction: a ship that orbits the other way is offered, the plan starts with the reversal)
	return out


## The index of the ship whose rendezvous plan is waiting for ship `index` (it is locked in its orbit until then), or -1.
static func ship_locked_by(index: int) -> int:
	for i in ships.size():
		if i == index:
			continue
		var state: Dictionary = _capture_ship() if i == active_ship else (ships[i] as Dictionary)["state"]
		var other_plan: Dictionary = state["plan"]
		if other_plan.is_empty() or not bool(other_plan.get("committed", false)):
			continue
		var target := str(other_plan.get("rendezvous_id", other_plan.get("via_moon_id", "")))
		if not target.begins_with(SHIP_TARGET_PREFIX) or not bodies.has(target) or int(bodies[target].get("ship_index", -1)) != index:
			continue
		var final_t := float(other_plan.get("t_arr", 0.0))
		var follow: Variant = other_plan.get("follow_up")
		if follow is Dictionary and not (follow as Dictionary).is_empty():
			final_t = maxf(final_t, float((follow as Dictionary).get("t_arr", 0.0)))
		if time_jd < final_t:
			return i
	return -1


static func ship_name_at(index: int) -> String:
	if index == active_ship:
		return ship_name
	return str(((ships[index] as Dictionary)["state"] as Dictionary)["ship_name"])


## (0.4.1) One line of data per ship for the body index: {index, name, body (the body of the orbit or the frame of the flight), in_flight, label, lost, active}.
static func ship_summaries() -> Array:
	var out: Array = []
	for i in ships.size():
		var state: Dictionary = _capture_ship() if i == active_ship else (ships[i] as Dictionary)["state"]
		if bool(state["ship_lost"]) and i != active_ship:
			continue   # (0.4.33) a destroyed ship is not in the list any more
		var ship_legs: Array = state["legs"]
		var leg: Dictionary = ship_legs[_leg_index_in(ship_legs, time_jd)]
		out.append({"index": i, "name": str(state["ship_name"]), "body": str(leg["parent"]), "in_flight": str(leg["kind"]) != "orbit",
				"label": str(leg["label"]), "lost": bool(state["ship_lost"]), "active": i == active_ship,
				"docked_with": docked_names(i)})
	return out


## (0.4.1) The ships that are not the active one, as {name, pos} with the position (km) relative to the body frame_id, for the markers on the map.
static func other_ship_markers(frame_id: String, jd: float) -> Array:
	var out: Array = []
	for i in ships.size():
		if i == active_ship:
			continue
		var state: Dictionary = (ships[i] as Dictionary)["state"]
		if bool(state["ship_lost"]):
			continue
		var ship_legs: Array = state["legs"]
		var leg: Dictionary = ship_legs[_leg_index_in(ship_legs, jd)]
		var marker_pos := leg_rel_with_offsets(leg, frame_id, jd)
		var landed := str(state.get("landed_on", ""))
		if landed != "":
			marker_pos = body_rel_to(frame_id, landed, jd)   # (0.5.6) a landed ship stands on its body
		out.append({"name": str(state["ship_name"]), "pos": marker_pos, "index": i, "context": str(leg["parent"])})
	return out


# ---------------------------------------------------------------- (0.4.2) events of the other ships
# The ships that are not selected stay on rails. One list holds what is going to happen to them: {t (jd), ship (index), kind, text}. The time loop only looks
# at its first entry (and at the first one that pauses the game); when time reaches an entry, the ship is brought up to date (_tick_ship, with the ship swapped in
# as the working copy for a moment), a dialog entry is made for the map, and the game pauses if the setting for that kind says so.
const EVENT_HORIZON_DAYS := 120.0   # the list looks this far ahead and is made again after that (or when ships are switched)
const EVENT_PAUSE_SETTING := {
	"loss": "pause_event_loss", "atmosphere": "pause_event_atmosphere", "burn": "pause_event_burn",
	"arrival": "pause_event_arrival", "context": "pause_event_context", "dock": "pause_event_dock",
}
static var event_list: Array = []
static var event_list_valid := false
static var event_list_until := 0.0
static var event_dialogs: Array = []   # events waiting for the dialog of the map: {ship, name, kind, t, text}
static var event_resume_set := false   # (0.4.3) while dialogs wait the game is paused; this is how it was before the first one (and is restored after the last)
static var event_resume_paused := true
static var event_resume_warp := 0


## Makes the stored state of another ship the working copy; returns the working copy that was there (to be given to _leave_ship).
static func _enter_ship(index: int) -> Dictionary:
	var saved := _capture_ship()
	if entered_index < 0 and active_ship >= 0 and active_ship < ships.size():
		(ships[active_ship] as Dictionary)["state"] = saved   # (0.4.19) the stored state of the selected ship is up to date while another ship is entered
	_restore_ship((ships[index] as Dictionary)["state"])
	entered_index = index
	return saved


static func _leave_ship(index: int, saved: Dictionary) -> void:
	(ships[index] as Dictionary)["state"] = _capture_ship()
	_restore_ship(saved)
	entered_index = -1


static func _event(t: float, index: int, kind: String, text: String) -> Dictionary:
	return {"t": t, "ship": index, "kind": kind, "text": text}


## What is going to happen to one ship that is not selected, within the horizon.
static func _events_of_ship(index: int) -> Array:
	var out: Array = []
	var saved := _enter_ship(index)
	var name := ship_name
	if not ship_lost:
		var lost_at := _loss_time()
		if lost_at > time_jd:
			out.append(_event(lost_at, index, "loss", "%s is lost." % name))
		var running := running_plan()
		if not running.is_empty() and bool(running.get("committed", false)):
			var outcome := str(running.get("outcome", "ok"))
			if not outcome in ["crash", "burn_up"]:
				var end_t := _plan_finish_time(running)
				if end_t > time_jd:
					var docks := is_ship_target(str(running.get("rendezvous_id", ""))) and (running.get("follow_up", {}) as Dictionary).is_empty()
					_dock_log("event list: %s plan ends %.5f, rendezvous_id '%s', docks %s, follow_up %s" % [name, end_t,
							str(running.get("rendezvous_id", "")), str(docks), str(not (running.get("follow_up", {}) as Dictionary).is_empty())])
					if docks:
						out.append(_event(end_t, index, "dock", "%s docks with %s." % [name, str(bodies[str(running["rendezvous_id"])]["name"])]))   # (0.4.13)
					else:
						out.append(_event(end_t, index, "loss" if outcome == "too_slow" else "arrival",
								"%s: the manoeuvre to %s ends." % [name, str(running.get("target_name", ""))]))
		# The last pass of a decaying orbit: the ship is lost when it is over (the passes before it only lower the orbit).
		var orbit_leg: Dictionary = legs[leg_index_at(time_jd)]
		if str(orbit_leg["kind"]) == "orbit":
			_ensure_decay(orbit_leg)
			var decay_steps: Array = (orbit_leg["decay"] as Dictionary)["steps"]
			var orbit_end := _leg_end(leg_index_at(time_jd), half_turn_days())
			# (0.4.33) The pass in which the damage of the passes one after the other destroys the ship (its own shield and health): the loss comes then, not
			# only at the last pass of the decay.
			var step_passes: Array = []
			var step_ids: Array = []
			for i in range(int(orbit_leg["decay"]["next"]), decay_steps.size()):
				var coming: Dictionary = decay_steps[i]
				if float(coming["t_entry"]) >= orbit_end or bool(coming["lost"]):
					break
				step_passes.append({"heat": float(coming["heat"]), "g": float(coming["g"]), "count": int(coming.get("count", 1))})
				step_ids.append(i)
			var destroyed_t := -1.0
			if not step_passes.is_empty():
				var damage_info := damage_of_passes(step_passes, shield_used_mj_m2, ship_health, AeroBraking.shield_capacity_mj_m2(ship_shield_cm), AeroBraking.g_limit())
				if int(damage_info["destroyed_at"]) >= 0:
					destroyed_t = float((decay_steps[int(step_ids[int(damage_info["destroyed_at"])])] as Dictionary)["t"])
			for i in range(int(orbit_leg["decay"]["next"]), decay_steps.size()):
				var decay_step: Dictionary = decay_steps[i]
				if float(decay_step["t_entry"]) >= orbit_end:
					break
				if bool(decay_step["lost"]):
					if destroyed_t < 0.0 or float(decay_step["t"]) <= destroyed_t:
						# (0.4.34) A ship that is not selected is only brought up to date at its events, so a pass can be over already (its step is still to come for the ship):
						# the loss is then due now (0.4.33 test 6: the event was dropped because its time was in the past).
						out.append(_event(maxf(float(decay_step["t"]), time_jd), index, "loss", "%s is lost." % name))
						destroyed_t = -1.0
					break
			if destroyed_t >= 0.0:
				_damage_log("loss predicted for the ship at t=%.5f (shield used %.1f, health %.3f, passes ahead %d)" % [destroyed_t, shield_used_mj_m2, ship_health, step_passes.size()])
				out.append(_event(maxf(destroyed_t, time_jd), index, "loss", "%s is destroyed." % name))
		var entry := _next_atmosphere_entry()
		var decay_entry := _next_decay_entry(time_jd + EVENT_HORIZON_DAYS)
		if decay_entry > 0.0 and (entry < 0.0 or decay_entry < entry):
			entry = decay_entry
		if entry > time_jd:
			out.append(_event(entry, index, "atmosphere", "%s reaches an atmosphere." % name))
		for window: Dictionary in manoeuvre_windows():
			if bool(window.get("is_pass", false)):
				continue
			if float(window["t0"]) > time_jd:
				out.append(_event(float(window["t0"]), index, "burn", "%s starts a burn: %s." % [name, str(window["label"])]))
				break
		if abort_pending_t > time_jd:
			out.append(_event(abort_pending_t, index, "burn", "%s: the cancelled burn would start now, the mission is aborted." % name))
		var context_t := _next_context_entry(time_jd + EVENT_HORIZON_DAYS)
		if context_t > time_jd:
			out.append(_event(context_t, index, "context", "%s enters the space of a smaller body." % name))
	_leave_ship(index, saved)
	return out


static func _ensure_event_list() -> void:
	if event_list_valid and time_jd < event_list_until:
		return
	event_list = []
	for i in ships.size():
		if i != active_ship:
			event_list.append_array(_events_of_ship(i))
	event_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
	event_list_valid = true
	event_list_until = time_jd + EVENT_HORIZON_DAYS


## The time of the first event that pauses the game (by the settings), or -1.
static func _next_pause_event_t() -> float:
	if ships.size() < 2:
		return -1.0
	_ensure_event_list()
	for event: Dictionary in event_list:
		if UserSettings.flag(str(EVENT_PAUSE_SETTING[str(event["kind"])])):
			return float(event["t"])
	return -1.0


## Carries out the events whose time has come.
static func _process_events() -> void:
	if ships.size() < 2:
		return
	_ensure_event_list()
	var fired := 0
	while not event_list.is_empty() and float((event_list[0] as Dictionary)["t"]) <= time_jd and fired < 40:   # (0.4.34) 40: an event that is due now cannot loop for ever
		fired += 1
		_fire_event(event_list[0] as Dictionary)
		event_list_valid = false   # (the other entries of that ship are out of date now)
		_ensure_event_list()


static func _fire_event(event: Dictionary) -> void:
	var index := int(event["ship"])
	var kept_paused := paused
	var kept_warp := warp_index
	var saved := _enter_ship(index)
	# (0.4.16) The ship is brought up to the time of ITS event, not to the present: if the game ran on past two events of the ship that lie close
	# together (a burn that ends and the docking 2 s later), the first one used to carry the ship through the second, which then had no event
	# and no dialog (found in 0.4.15: the dock dialog only appeared with the burn dialog on). The next event of the ship follows in the loop.
	var kept_time := time_jd
	time_jd = minf(kept_time, float(event["t"]))
	firing_event = true
	for _n in 3:
		_tick_ship()
	firing_event = false
	time_jd = kept_time
	var kind := str(event["kind"])
	var text := str(event["text"])
	_dock_log("event fired: ship %d, kind %s, planned t=%.5f" % [index, kind, float(event["t"])])
	if kind == "context" and bodies.has(ship_context_id):
		text = "%s enters the space of %s." % [ship_name, str(bodies[ship_context_id]["name"])]
	elif (kind == "loss" or kind == "arrival") and message != "":
		text = message
	var name := ship_name
	_leave_ship(index, saved)
	paused = kept_paused   # (the loss of a ship pauses the working ship; whether the game pauses is decided by the setting)
	warp_index = kept_warp
	if UserSettings.flag(str(EVENT_PAUSE_SETTING[kind])):
		event_dialogs.append({"ship": index, "name": name, "kind": kind, "t": float(event["t"]), "text": text})
		if not event_resume_set:
			event_resume_set = true
			event_resume_paused = kept_paused
			event_resume_warp = kept_warp
		paused = true   # (0.4.3) the game always pauses while a dialog is open


## (0.4.3) The first dialog was closed (or left by jumping to the ship). When it was the last one, the game goes on as it was before the first dialog:
## at the time flow it had after Close, at real time after a jump to the ship (and stays paused if it was paused).
static func finish_event_dialog(jumped: bool) -> void:
	if not event_dialogs.is_empty():
		event_dialogs.pop_front()
	if event_dialogs.is_empty() and event_resume_set:
		event_resume_set = false
		if not event_resume_paused:
			paused = false
			warp_index = 0 if jumped else event_resume_warp


## (0.4.30) The values of a ship that follow from a saved design (the dictionary of the ship design screen), as the keys of a ship state; empty when the design
## is incomplete.
static func _design_values(design: Dictionary) -> Dictionary:
	if not (design.has("total_dv_ms") and design.has("propellant_kg") and design.has("ve_eff_ms")):
		return {}
	var payload := float(design.get("payload_kg", 0.0))
	var dry := float(design.get("dry_empty_kg", maxf(float(design.get("dry_eff_kg", 100.0)) - payload, 100.0)))
	return {
		"ship_dv_kms": float(design["total_dv_ms"]) / 1000.0, "ship_dv_source": "from the ship design screen", "ship_payload_kg": payload,
		"ship_fuel_capacity_kg": float(design["propellant_kg"]), "ship_ve_ms": float(design["ve_eff_ms"]), "ship_dry_kg": dry,
		"ship_thrust_kn": float(design.get("thrust_kn", 0.0)),
		"ship_g_limit": float(design["g_limit"]) if design.has("g_limit") else _g_limit_of_stages(design.get("stages", [])),
		"ship_shield_cm": float(design.get("shield_cm", 0.0)), "ship_shield_area_m2": float(design.get("shield_area_m2", 0.0)),
	}


## Reads the first ship's name, delta-v and tank data from the ship design screen's saved design (the start of a game; since 0.4.30 every ship has its own
## design, which is changed by Refit: see refit_ship).
static func load_ship_design(take_name: bool = false) -> void:
	# (0.4.36, Jon) The starting ship is the default ship of data/default_design.json (the old user file of the design screen is not read any more: since 0.4.30 it is not
	# written either, so it only held an old design).
	if FileAccess.file_exists(DEFAULT_DESIGN_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_DESIGN_PATH))
		if typeof(parsed) == TYPE_DICTIONARY and parsed.has("total_dv_ms"):
			var design: Dictionary = parsed
			var values := _design_values(design)
			if take_name:
				ship_name = str(design.get("name", ship_name))   # (0.4.29) only at the start of a game
			ship_design = design.duplicate(true)
			ship_price_eur = float(design.get("price_eur", ship_price_eur))
			if not values.is_empty():
				ship_dv_kms = float(values["ship_dv_kms"])
				ship_dv_source = str(values["ship_dv_source"])
				ship_payload_kg = float(values["ship_payload_kg"])
				ship_fuel_capacity_kg = float(values["ship_fuel_capacity_kg"])
				ship_ve_ms = float(values["ship_ve_ms"])
				ship_dry_kg = float(values["ship_dry_kg"])
				ship_thrust_kn = float(values["ship_thrust_kn"])
				ship_g_limit = float(values["ship_g_limit"])
				ship_shield_cm = float(values["ship_shield_cm"])
				ship_shield_area_m2 = float(values["ship_shield_area_m2"])
	_after_design_change()


## The tanks and the cargo after the design of the selected ship was set or changed. Until the ship has used any fuel the tanks are full; afterwards a new
## design can only lower the level. Kits that no longer fit into a smaller payload are taken off the ship and refunded.
static func _after_design_change(keep_fuel: bool = false) -> void:
	if ship_fuel_kg < 0.0 or (not ship_burned and not keep_fuel):
		ship_fuel_kg = ship_fuel_capacity_kg
	else:
		ship_fuel_kg = minf(ship_fuel_kg, ship_fuel_capacity_kg)
	while not cargo.is_empty() and cargo_mass_kg() > ship_payload_kg:
		var type_id: String = cargo.pop_back()
		earn("kits", float(facility_types[type_id]["kit"]["cost_eur"]), "%s kit returned (the payload became smaller)" % str(facility_types[type_id]["name"]))
	# (0.5.1) goods that no longer fit (the mass, or the volume of a smaller hold) are taken off and refunded at the Earth price, when they have one
	for resource_id: String in resource_order:
		var over_kg := maxf(cargo_mass_kg() - ship_payload_kg, 0.0)
		if over_kg <= 0.0 and cargo_volume_m3() <= hold_volume_m3() + 1.0e-6:
			break
		var have := float(cargo_stock.get(resource_id, 0.0))
		if have <= 0.0:
			continue
		var density := float(resource_types[resource_id]["density_kg_m3"])
		var over_volume := maxf(cargo_volume_m3() - hold_volume_m3(), 0.0)
		var take := minf(have, maxf(over_kg, over_volume * density))
		cargo_stock[resource_id] = have - take
		if float(cargo_stock[resource_id]) <= 0.0001:
			cargo_stock.erase(resource_id)
		var price: Variant = resource_types[resource_id].get("price_eur_per_kg")
		if price != null:
			earn("goods", take * float(price), "%s returned (the payload became smaller)" % str(resource_types[resource_id]["name"]))


## (0.4.30) Refit: the design the ship design screen shows (new_design) and the name become the design and the name of the selected ship. Where the design
## is locked (design_lock_reason) or new_design is incomplete only the name is changed. Returns a message.
static func refit_ship(new_design: Dictionary, new_name: String) -> String:
	var clean := new_name.strip_edges()
	if clean != "":
		ship_name = clean
	var reason := design_lock_reason()
	var values := _design_values(new_design)
	if reason != "" or values.is_empty():
		GameSave.save()
		return "The name of the ship is changed. The design was not changed: %s" % (reason if reason != "" else "there is no complete design.")
	var state := _capture_ship()
	for key: String in values:
		state[key] = values[key]
	var stored := new_design.duplicate(true)
	stored["name"] = ship_name
	state["design"] = stored
	_restore_ship(state)
	_after_design_change(true)   # (0.4.30, B-104 test 11) a refit keeps the propellant the ship has (a larger tank is not filled up)
	event_list_valid = false
	GameSave.save()
	# (0.4.34, Jon) the same delta-v as the Review of the design screen: full tanks, no payload
	var full_dv_kms := float(new_design.get("empty_dv_ms", 0.0)) / 1000.0
	if full_dv_kms <= 0.0:
		return "The ship %s is refitted: delta-v %s km/s with the propellant on board." % [ship_name, String.num(dv_left_kms(), 2)]
	return "The ship %s is refitted: delta-v %s km/s with full tanks and no payload (%s km/s with the propellant on board)." % [
			ship_name, String.num(full_dv_kms, 2), String.num(dv_left_kms(), 2)]


## (0.3.69) The acceleration limit of an older saved design (no "g_limit"): from the durability of its weakest stage; 10 g if there is none.
static func _g_limit_of_stages(stages: Variant) -> float:
	var limit := INF
	if typeof(stages) == TYPE_ARRAY:
		for stage: Variant in stages:
			if typeof(stage) == TYPE_DICTIONARY and (stage as Dictionary).has("durability"):
				limit = minf(limit, ShipCalc.g_limit_of(float(stage["durability"])))
	return limit if limit < INF else 10.0


## True for a body with a surface to lift off from (everything but the Sun).
static func has_hard_surface(body_id: String) -> bool:
	return bodies.has(body_id) and str(bodies[body_id]["type"]) != "star"


## (0.5.5, E6) The landing data of a body from bodies.json: {"atmosphere": "thick" | "thin" | "none", "wings": bool}.
static func landing_data(body_id: String) -> Dictionary:
	var data: Variant = bodies[body_id].get("landing", null)
	return data if typeof(data) == TYPE_DICTIONARY else {"atmosphere": "none", "wings": false}


## True when a facility stands on the ground of the body (not an orbital shipyard): a landing strip for winged ships.
static func has_ground_facility(body_id: String) -> bool:
	for facility in facilities_at(body_id):
		if bool(facility.get("on_ground", str(facility["kind"]) != "shipyard")):
			return true
	return false


## (0.5.5, E6) Whether a ship with the landing aids `aids`, a first stage thrust (kN) and a mass (kg) can land on a body, by the landing rules:
## {"can", "free" (no fuel needed), "twr" (the ship's), "needed" (thrust-to-weight needed), "rule", "text"}.
static func landing_check(body_id: String, aid_list: Array, thrust_kn: float, mass_kg: float, landing_mass_kg: float) -> Dictionary:
	var data := landing_data(body_id)
	var strip := has_ground_facility(body_id)
	var best := ShipCalc.landing_requirement("none", str(data.get("atmosphere", "none")), bool(data.get("wings", false)), strip)
	# (0.5.9) The parachutes on board add drag area even where they are not designed for this body or this mass: they slow the descent and so lower the delta-v of a propulsive landing.
	# (0.5.12) a drogue chute counts the same way, with its own drag coefficient: the drag area (Cd x A) of all chutes on board is added.
	var chute_cda := 0.0
	for chute: Dictionary in aid_list:
		if str(chute.get("aid", "")) == "parachutes":
			chute_cda += 1.5 * float(chute.get("mass_kg", 0.0)) / ShipCalc.LANDING_CHUTE_KG_M2
		elif str(chute.get("aid", "")) == "drogue":
			chute_cda += ShipCalc.DROGUE_CD * float(chute.get("mass_kg", 0.0)) / ShipCalc.DROGUE_KG_M2
	var dv := landing_dv_kms(body_id, landing_mass_kg, chute_cda)
	best["dv_kms"] = dv
	# (0.5.8) Every landing aid of the stages counts only for the body it was designed for and up to the combined landing mass it was designed for; the best one counts.
	for entry: Dictionary in aid_list:
		var for_body := str(entry.get("body", ""))
		var fits := (for_body == "" or for_body == body_id) and landing_mass_kg <= float(entry.get("max_kg", INF)) * 1.0001
		if not fits:
			continue
		var candidate := ShipCalc.landing_requirement(str(entry["aid"]), str(data.get("atmosphere", "none")), bool(data.get("wings", false)), strip)
		candidate["dv_kms"] = 0.0 if bool(candidate["free"]) else dv
		var candidate_score := -1.0 if bool(candidate["free"]) else float(candidate["twr"])
		var best_score := -1.0 if bool(best["free"]) else float(best["twr"])
		if candidate_score < best_score:
			best = candidate
	if bool(best["free"]):
		best["dv_kms"] = 0.0
	elif cda_matters(body_id):
		# (0.5.13, Jon) A landing that is not free: every chute on board helps, also one designed for another body or too small. The thrust-to-weight needed falls from 1.5 (no help)
		# to 1.25 (a descent at the drogue chute speed of 80 m/s) on a logarithmic scale of the speed the chutes leave (terminal speed of the ship, with the chutes on board).
		var bare := landing_terminal_ms(body_id, landing_mass_kg, 0.0)
		var slowed := landing_terminal_ms(body_id, landing_mass_kg, chute_cda)
		var share := 0.0
		if chute_cda > 0.0 and bare > ShipCalc.DROGUE_SPEED_MS:
			share = clampf(log(bare / slowed) / log(bare / ShipCalc.DROGUE_SPEED_MS), 0.0, 1.0)
		var scaled := ShipCalc.LANDING_TWR - (ShipCalc.LANDING_TWR - ShipCalc.LANDING_TWR_PARACHUTE_THIN) * share
		if scaled < float(best["twr"]):
			best["twr"] = scaled
			best["rule"] = 5
			best["text"] = "descent speed %s m/s with the chutes on board (%s m/s without): thrust-to-weight needed %s (rule 5)" % [String.num(slowed, 0), String.num(bare, 0), String.num(scaled, 2)]
	var twr := ShipCalc.liftoff_twr(thrust_kn, mass_kg, surface_gravity_ms2(body_id))
	best["twr_ship"] = twr
	best["can"] = bool(best["free"]) or twr >= float(best["twr"])
	return best


## (0.5.8) The landing aids of a list of stages (the stages of a design): [{aid, body, max_kg}] for every stage that has one.
static func aids_of_stages(stages: Variant) -> Array:
	var result: Array = []
	if typeof(stages) != TYPE_ARRAY:
		return result
	for stage: Variant in stages:
		if typeof(stage) == TYPE_DICTIONARY and str((stage as Dictionary).get("aid", "none")) not in ["none", ""]:
			result.append({"aid": str(stage["aid"]), "body": str(stage.get("aid_body", "")), "max_kg": float(stage.get("aid_landing_kg", INF)), "mass_kg": float(stage.get("aid_mass_kg", 0.0))})
	return result


## (0.5.8) The landing aids of a ship design. A design saved before 0.5.8 has one ship-wide choice ("landing_aids"): it counts for every body and every mass.
static func aids_of_design(design: Dictionary) -> Array:
	var result := aids_of_stages(design.get("stages", []))
	var legacy := str(design.get("landing_aids", "none"))
	if result.is_empty() and legacy not in ["none", ""]:
		result.append({"aid": legacy, "body": "", "max_kg": INF})
	return result


## (0.5.6, E6) The delta-v (km/s) of a lift-off: the circular orbital speed at the surface plus 10% for gravity losses (placeholder; the air is ignored).
static func liftoff_dv_kms(body_id: String) -> float:
	var radius := float(bodies[body_id]["radius_km"])
	return 1.1 * sqrt(float(bodies[body_id]["gm_km3_s2"]) / radius)


## (0.5.9) The delta-v (km/s) of a propulsive landing, for a ship of this mass (kg) with this much chute drag area (Cd x A, m2; 0.5.12). Without an atmosphere: the same as a lift-off.
## With an atmosphere the air brakes the ship first, to its terminal speed v = sqrt(2 m g / (rho cd A)) with cd 1.5 and the frontal area A of the ship (a sphere of average
## density, as for the heat shield) plus the parachutes; the landing then costs a deorbit burn of 0.1 km/s plus 1.1 times that speed. The heating of the entry is not counted yet.
static func landing_dv_kms(body_id: String, mass_kg: float = 0.0, chute_cda_m2: float = 0.0) -> float:
	if not cda_matters(body_id) or mass_kg <= 0.0:
		return liftoff_dv_kms(body_id)
	var terminal_ms := landing_terminal_ms(body_id, mass_kg, chute_cda_m2)
	return minf(0.1 + 1.1 * terminal_ms / 1000.0, liftoff_dv_kms(body_id))


## (0.5.13) True for a body with an air density above zero (where a descent is slowed by drag).
static func cda_matters(body_id: String) -> bool:
	var atmosphere: Variant = bodies[body_id].get("atmosphere", null)
	return typeof(atmosphere) == TYPE_DICTIONARY and float((atmosphere as Dictionary).get("surface_density_kg_m3", 0.0)) > 0.0


## (0.5.13) The terminal speed (m/s) of a ship of this mass at the surface of a body with an atmosphere, with the ship (Cd 1.5, a sphere of average density) and these chutes (Cd x A, m2).
static func landing_terminal_ms(body_id: String, mass_kg: float, chute_cda_m2: float) -> float:
	var rho := float((bodies[body_id]["atmosphere"] as Dictionary).get("surface_density_kg_m3", 0.0))
	var drag_area := 1.5 * AeroBraking.area_for_mass(mass_kg) + chute_cda_m2   # (0.5.12) Cd x A of the ship plus the chutes
	return sqrt(2.0 * mass_kg * surface_gravity_ms2(body_id) / (rho * drag_area))


## The mass of the ship as it is (dry mass with cargo and the propellant in the tanks), kg.
static func ship_total_mass_kg() -> float:
	return dry_mass_kg() + ship_fuel_kg


## (0.5.6) "" when the selected ship can land on the body it orbits, else the reason. Rules: a body with a surface, a ship alone in a near-circular orbit
## round it without a running plan, and the landing rules of the ship design (landing aids, thrust-to-weight, delta-v for a propulsive landing).
const LANDING_MAX_ALTITUDE_KM := 1005.0   # (0.5.19, Jon; 0.5.20: 1005, a circular 1000 km orbit has its apoapsis a little above 1000 km) a ship lands only from an orbit whose apoapsis (and so periapsis) is lower than this
static func landing_problem() -> String:
	if ship_lost:
		return "The ship is lost."
	if landed_on != "":
		return "The ship has landed already."
	var orbit_body := ship_body()
	if orbit_body == "" or not has_hard_surface(orbit_body):
		return "A ship can land only from an orbit round a body with a surface."
	var body_id := landing_target()   # (0.5.15) a small moon at its orbit radius, else the body of the orbit
	if not running_plan().is_empty():
		return "Finish or abort the mission first."
	if not docked_direct(_cur_index()).is_empty():
		return "Undock first: a docked ship does not land."
	var segment: Dictionary = (legs[leg_index_at(time_jd)])["segment"]
	if body_id == orbit_body:   # (0.5.16) a landing on a small moon works from any orbit inside its viewing sphere
		if Kepler.is_hyperbolic(segment):
			return "Land from a closed orbit."
		# (0.5.19, Jon) any eccentricity, as long as both apsides are less than LANDING_MAX_ALTITUDE_KM above the surface
		var surface_km := float(bodies[body_id]["radius_km"])
		var apoapsis_alt := float(segment["semi_major_axis_km"]) * (1.0 + float(segment["eccentricity"])) - surface_km
		if apoapsis_alt >= LANDING_MAX_ALTITUDE_KM:
			return "Land from an orbit with both apsides less than %s km above the surface (apoapsis %s km)." % [String.num(LANDING_MAX_ALTITUDE_KM, 0), String.num(apoapsis_alt, 0)]
	var check := landing_check(body_id, aids_of_design(ship_design), ship_thrust_kn, ship_total_mass_kg(), ship_total_mass_kg())
	if bool(check["free"]):
		return ""
	if not bool(check["can"]):
		return "Too little thrust to land on %s: thrust-to-weight %s, %s needed." % [str(bodies[body_id]["name"]), String.num(float(check["twr_ship"]), 2), String.num(float(check["twr"]), 2)]
	var needed := float(check["dv_kms"]) + (moon_relative_speed_kms(body_id) if body_id != orbit_body else 0.0)
	if dv_left_kms() < needed:
		return "Not enough delta-v to land on %s: %s km/s needed, %s km/s left." % [str(bodies[body_id]["name"]), String.num(needed, 2), String.num(dv_left_kms(), 2)]
	return ""


## Burns the propellant for a delta-v (km/s) from the tanks.
static func _burn_dv_now(dv_kms: float) -> void:
	var final_mass := ship_total_mass_kg() / exp(dv_kms * 1000.0 / ship_ve_ms)
	ship_fuel_kg = maxf(final_mass - dry_mass_kg(), 0.0)
	ship_burned = true


## (0.5.6) Lands the selected ship. Parachutes (or wings on a strip) land it without propellant. Returns a message.
static func land() -> String:
	var problem := landing_problem()
	if problem != "":
		return problem
	var body_id := landing_target()
	var check := landing_check(body_id, aids_of_design(ship_design), ship_thrust_kn, ship_total_mass_kg(), ship_total_mass_kg())
	var text := "%s landed on %s" % [ship_name, str(bodies[body_id]["name"])]
	if bool(check["free"]):
		text += " without propellant (%s)." % str(check["text"])
	else:
		var dv := float(check["dv_kms"]) + (moon_relative_speed_kms(body_id) if body_id != ship_body() else 0.0)   # (0.5.16) a rendezvous landing on a small moon kills the relative speed too
		_burn_dv_now(dv)
		text += " with a %s: %s km/s of delta-v used." % ["rendezvous landing" if body_id != ship_body() else "propulsive landing", String.num(dv, 2)]
	landed_on = body_id
	warp_index = 0
	return text


## (0.5.6) "" when the landed ship can lift off, else the reason: thrust-to-weight of 1.5 and the delta-v of the lift-off.
static func lift_off_problem() -> String:
	if landed_on == "":
		return "The ship has not landed."
	if ship_lost:
		return "The ship is lost."
	var twr := ShipCalc.liftoff_twr(ship_thrust_kn, ship_total_mass_kg(), surface_gravity_ms2(landed_on))
	if twr < ShipCalc.LIFTOFF_MIN_TWR:
		return "Too little thrust to lift off from %s: thrust-to-weight %s, %s needed." % [str(bodies[landed_on]["name"]), String.num(twr, 2), String.num(ShipCalc.LIFTOFF_MIN_TWR, 2)]
	var needed := liftoff_dv_kms(landed_on)
	if dv_left_kms() < needed:
		return "Not enough delta-v to lift off from %s: %s km/s needed, %s km/s left." % [str(bodies[landed_on]["name"]), String.num(needed, 2), String.num(dv_left_kms(), 2)]
	return ""


## (0.5.6) Lifts the landed ship into the circular orbit at the default orbit altitude of the body (always a propulsive burn). Returns a message.
static func lift_off() -> String:
	var problem := lift_off_problem()
	if problem != "":
		return problem
	var body_id := landed_on
	var small_moon := body_id != ship_body()   # (0.5.15) from a small moon the ship goes back to a circular orbit of the planet at the moon's orbit radius
	var dv := liftoff_dv_kms(body_id)
	_burn_dv_now(dv)
	if small_moon:
		var parent_id := ship_body()
		# (0.5.18, B-114) the ship leaves with the moon's velocity from the moon's place: it takes over the orbit of the moon round the planet (the same elements), so it stays
		# beside the moon. (0.5.16 used a circle at the moon's distance now: against the slightly elliptical orbit of Phobos it drifted away along a long S-shaped curve.)
		var moon_segment: Dictionary = Kepler.segment_at(bodies[body_id]["orbit_segments"], time_jd)
		var segment := {}
		for key: String in ["epoch_jd", "semi_major_axis_km", "eccentricity", "longitude_of_ascending_node_deg", "argument_of_periapsis_deg", "mean_anomaly_deg", "mean_motion_deg_per_day"]:
			segment[key] = moon_segment[key]
		legs.append({"parent": parent_id, "segment": segment, "t_start": time_jd,
				"label": "Orbit around %s" % str(bodies[parent_id]["name"]), "kind": "orbit"})
	else:
		legs.append(_orbit_leg_now(body_id))
	landed_on = ""
	plan = {}
	warp_index = 0
	return "%s lifted off from %s into orbit: %s km/s of delta-v used." % [ship_name, str(bodies[body_id]["name"]), String.num(dv, 2)]


## A circular orbit leg round a body at its default orbit altitude, starting now.
static func _orbit_leg_now(body_id: String) -> Dictionary:
	var body: Dictionary = bodies[body_id]
	var radius := float(body["radius_km"]) + float(body["default_orbit_altitude_km"])
	var segment := TransferPlanner.circular_segment(radius, float(body["gm_km3_s2"]), time_jd, 0.0)
	return {"parent": body_id, "segment": segment, "t_start": time_jd, "label": "Orbit around %s" % str(body["name"]), "kind": "orbit"}


## Gravity at the surface of a body (m/s2).
static func surface_gravity_ms2(body_id: String) -> float:
	return ShipCalc.surface_gravity_ms2(float(bodies[body_id]["gm_km3_s2"]), float(bodies[body_id]["radius_km"]))


## The mass of the ship without propellant: the empty ship plus the cargo it carries. This is the mass the
## rocket equation works with, so loading a kit lowers the delta-v and deploying it raises it again.
static func dry_mass_kg() -> float:
	return ship_dry_kg + cargo_mass_kg()


## Propellant mass (kg) that corresponds to a delta-v (km/s) for the equivalent single stage.
static func fuel_for_dv(dv_kms: float) -> float:
	return dry_mass_kg() * (exp(dv_kms * 1000.0 / ship_ve_ms) - 1.0)


## Delta-v (km/s) that a propellant mass (kg) gives.
static func dv_for_fuel(fuel_kg: float) -> float:
	return ship_ve_ms * log(1.0 + fuel_kg / dry_mass_kg()) / 1000.0


static func dv_left_kms() -> float:
	return dv_for_fuel(ship_fuel_kg)


## How long (game days) a burn of dv_kms takes with the ship's thrust (at least one second).
static func burn_days(dv_kms: float) -> float:
	if dv_kms <= 0.0 or ship_thrust_kn <= 0.0:
		return 0.0
	var mass_before := dry_mass_kg() + maxf(ship_fuel_kg, 0.0)
	var used_kg := mass_before * (1.0 - exp(-dv_kms * 1000.0 / ship_ve_ms))
	var seconds := used_kg * ship_ve_ms / (ship_thrust_kn * 1000.0)
	return maxf(seconds, 1.0) / 86400.0


## Uses up delta-v from the tanks.
static func apply_burn(dv_kms: float) -> void:
	ship_burned = true
	ship_fuel_kg = fuel_for_dv(maxf(dv_left_kms() - dv_kms, 0.0))


## The time (jd) when everything of a plan is over: the end of the plan and the end of the last burn or pass of its
## capture (the burns are centred on the start of their leg, so the plan is not over in the middle of one).
static func _plan_finish_time(a_plan: Dictionary) -> float:
	var finish := float(a_plan.get("t_end", a_plan["t_arr"]))
	for leg: Dictionary in a_plan.get("capture_legs", []):
		finish = maxf(finish, float(leg["t_start"]) + 0.5 * float(leg.get("morph_days", 0.0)))
	return finish


## The burn windows of a plan: [{"t0", "span", "weight"}] for the departure burn or the propulsive burns of the
## capture. The delta-v of the arrival is shared among them by their duration.
static func _burn_windows(a_plan: Dictionary, departure: bool) -> Array:
	var windows: Array = []
	if departure:
		for leg: Dictionary in legs:
			if leg["kind"] == "transfer" and absf(float(leg["t_start"]) - float(a_plan["t_dep"])) < 1.0e-9:
				var span := float(leg.get("morph_days", 0.0))
				windows.append({"t0": float(a_plan["t_dep"]) - 0.5 * span, "span": span, "weight": 1.0})
				break
		return windows
	var total := 0.0
	for leg: Dictionary in a_plan.get("capture_legs", []):
		var span := float(leg.get("morph_days", 0.0))
		if span > 0.0 and not bool(leg.get("is_pass", false)):
			windows.append({"t0": float(leg["t_start"]) - 0.5 * span, "span": span, "weight": span})
			total += span
	for window: Dictionary in windows:
		window["weight"] = float(window["weight"]) / total
	return windows


## Takes the propellant of the burns out of the tanks while they run, not all at once: the share of each burn that
## is done by now is used up. finish: the plan is over, so everything that is left is used up. Generic for every
## plan and every target.
static func _burn_fuel_gradually(a_plan: Dictionary, finish := false) -> void:
	for kind in ["dv_departure", "dv_arrival"]:
		var windows := _burn_windows(a_plan, kind == "dv_departure")
		var done := 1.0 if finish else 0.0
		if not finish:
			if windows.is_empty():
				done = 1.0 if (kind == "dv_departure" and time_jd >= float(a_plan["t_dep"])) else 0.0
			else:
				for window: Dictionary in windows:
					done += float(window["weight"]) * clampf((time_jd - float(window["t0"])) / maxf(float(window["span"]), 1.0e-9), 0.0, 1.0)
		var key: String = kind + "_applied"
		var wanted := float(a_plan[kind]) * clampf(done, 0.0, 1.0)
		var applied := float(a_plan.get(key, 0.0))
		if wanted > applied:
			apply_burn(wanted - applied)
			a_plan[key] = wanted


# ---------------------------------------------------------------- clock

## Advances the game clock by delta real seconds. On departure and arrival the burns are taken from
## the tanks; on arrival the plan is finished and the time flow drops to real time.
static func advance(delta: float) -> void:
	if planning_busy:
		return
	if not paused:
		var step := delta * float(WARP_STEPS[warp_index])
		var entry := _next_atmosphere_entry()
		var decay_entry := _next_decay_entry(time_jd + step)
		var entry_is_decay := false
		if decay_entry > 0.0 and (entry < 0.0 or decay_entry < entry):
			entry = decay_entry
			entry_is_decay = true
		if warp_index > 0:
			# Stop at the EARLIEST of the events that need a slow warp. Before a burn or an aerobraking pass (the ship
			# starts turning one half-turn time before it) the time flow drops to real time, so the turn and the burn
			# can be watched; the moment the ship gets inside the space of a smaller body only drops it to 1 min/s.
			var stop := -1.0
			var stop_to_real := true
			var reason := ""
			if entry > 0.0 and time_jd + step >= entry:
				stop = entry
				reason = "the ship reaches the atmosphere"
				# The outer limit of the atmosphere of an aerobraking plan only slows the time flow down to 1 min/s;
				# it drops to real time later, before the turn for the pass (the morph window below).
				stop_to_real = entry_is_decay
			var morph_window := _next_morph_window(time_jd + step)
			if not morph_window.is_empty() and (stop < 0.0 or float(morph_window["t_turn"]) < stop):
				stop = float(morph_window["t_turn"])
				reason = "%s: %s" % ["aerobraking pass" if bool(morph_window["is_pass"]) else "burn", str(morph_window["label"])]
			if warp_index > AERO_WARP_INDEX:
				var entry_time := _next_context_entry(time_jd + step)
				if entry_time > 0.0 and (stop < 0.0 or entry_time < stop):
					stop = entry_time
					stop_to_real = false
					reason = "the ship enters the space of a smaller body"
			if stop > 0.0:
				time_jd = maxf(time_jd, stop)
				stop_reason = reason
				stop_ms = Time.get_ticks_msec()
				warp_index = 0 if stop_to_real else AERO_WARP_INDEX
				step = delta * float(WARP_STEPS[warp_index])
		var lost_at := _loss_time()
		if abort_pending_t > 0.0 and time_jd + step >= abort_pending_t and (lost_at < 0.0 or abort_pending_t <= lost_at):
			time_jd = maxf(time_jd, abort_pending_t)   # stop exactly where the cancelled burn would start
		elif lost_at > 0.0 and time_jd + step >= lost_at:
			time_jd = maxf(time_jd, lost_at)   # stop exactly where the ship blows up
		elif _next_pause_event_t() > 0.0 and time_jd + step >= _next_pause_event_t():
			time_jd = maxf(time_jd, _next_pause_event_t())   # (0.4.2) stop exactly at an event of another ship that pauses the game
		else:
			time_jd += step
	_tick_ship()
	_process_events()
	_process_losses()   # (0.4.33)
	_update_facilities()


## (0.4.2) What happens to the working ship because time has passed: a cancelled burn takes effect, the context, the decay of the orbit, the running
## plan (fuel, the end of the plan, the loss of the ship) and the end of a free flight on a body. Called for the active ship every frame and, through
## _fire_event, for another ship when something happens to it.
static func _tick_ship() -> void:
	if abort_pending_t > 0.0 and time_jd >= abort_pending_t:
		_finish_abort()
	update_ship_context(time_jd)
	if landed_on == "":
		_decay_orbit()   # (0.5.6) a landed ship is not in the atmosphere or on its orbit
	var running := running_plan()
	if not running.is_empty() and running["committed"]:
		_burn_fuel_gradually(running)
		if not running["departure_done"]:
			# The departure can be aborted until the burn starts (before that no propellant has been used).
			var dep_windows := _burn_windows(running, true)
			var burn_start := float(dep_windows[0]["t0"]) if not dep_windows.is_empty() else float(running["t_dep"])
			if time_jd >= burn_start:
				running["departure_done"] = true
		var lost_at_end := _loss_time()
		var end_time := lost_at_end if lost_at_end > 0.0 else _plan_finish_time(running)
		if time_jd >= end_time:
			var next_plan := {}   # the second stage of a route via a planet, launched below
			var aero: Dictionary = running.get("aero", {})
			if str(running.get("outcome", "ok")) == "flyby":
				# Too fast to be captured, and no burn could capture it: the ship flies past and goes on around the Sun.
				message = "Fly-by of %s: the ship was too fast to be captured and flies on around the Sun." % running["target_name"]
				if running.get("flyby_propulsive", false):
					message = "Fly-by of %s: the propellant was not enough for the capture burn, so the ship flies on around the Sun. Plan a course change to try again." % running["target_name"]
				if aero.get("enabled", false):
					message += " " + _take_planned_passes(running, time_jd, true)
			elif bool(running.get("flyby_plan", false)):
				_finish_flyby_plan(running)   # (0.3.88) the burn of a fly-by plan is done: the ship flies on in free fall
			elif str(running.get("outcome", "ok")) != "ok":
				# The planner only warned about this; now it happens. (Placeholder rules: the ship is wrecked.)
				ship_health = 0.0
				message = _lost_text(str(running["outcome"]), str(running["target_name"]))
				_lose_ship(message, str(running["outcome"]) != "crash" and bodies[str(running["target_id"])].get("atmosphere") is Dictionary)
				warp_index = 0
			else:
				_burn_fuel_gradually(running, true)
				message = "Arrived at %s." % running["target_name"]
				if aero.get("enabled", false):
					message += " " + _take_planned_passes(running, time_jd, true)
				next_plan = running.get("follow_up", {})
				if next_plan.is_empty():
					_dock_after_rendezvous(running)   # (0.4.12) the end of a rendezvous with a ship is a docking
			plan = {}
			saved_plan = {}
			route_draft = {}
			if not next_plan.is_empty():
				_launch_follow_up(next_plan, float(running.get("t_zero", running["t_dep"])))
	var tail: Dictionary = legs[legs.size() - 1]
	if not ship_lost and tail.has("hit_at") and time_jd >= float(tail["hit_at"]):
		ship_health = 0.0
		message = "Ship lost: it hit %s." % str(bodies[str(tail["hit_body"])]["name"])
		if tail.has("hit_text"):
			message = str(tail["hit_text"])   # (0.3.73) burned up in an atmosphere
		_lose_ship(message, bool(tail.get("hit_burn", false)))
		warp_index = 0


## (0.3.88) The end of a fly-by plan (its one burn): the plan is over and the ship flies on from the state it has, pulled by the bodies it passes
## (Trajectory.free_flight_legs, as after an abort), so that the pass at the wanted altitude is flown (and the atmosphere, if there is one).
static func _finish_flyby_plan(running: Dictionary) -> void:
	_burn_fuel_gradually(running, true)
	var free_legs := Trajectory.free_flight_legs(time_jd, true)
	if bool(running.get("flyby_transfer", false)):
		message = "Fly-by of %s: closest approach, about %.0f %s above the surface. The ship flies on in free fall." % [
				str(running["target_name"]), UnitFormat.length(float(running.get("flyby_alt_km", 0.0))), UnitFormat.length_unit()]
	else:
		message = "Fly-by burn done at %s. The ship flies on in free fall and passes %s at about %.0f %s above the surface." % [
				str(running["target_name"]), str(running["target_name"]), UnitFormat.length(float(running.get("flyby_alt_km", 0.0))), UnitFormat.length_unit()]
	if not free_legs.is_empty():
		legs = legs.slice(0, leg_index_at(time_jd) + 1)
		legs.append_array(free_legs)


## Alpha v0.2.17: the end of stage 1 of a route via a planet (for example Earth to Phobos, via Mars) launches stage 2, the plan
## from the planet orbit the ship is in to the moon (made by MissionPlanner.update_follow_up when the route was planned).
static func _launch_follow_up(a_plan: Dictionary, t_zero: float) -> void:
	var parked := parked_leg()
	if parked.is_empty():
		return
	var transfer_leg := transfer_leg_for_plan(a_plan, parked)
	set_morph_times(a_plan, transfer_leg)
	a_plan["committed"] = true
	a_plan["t_zero"] = t_zero   # (the mission time goes on from the departure of stage 1)
	legs = [parked, transfer_leg]
	legs.append_array(a_plan.get("mid_legs", []))
	legs.append_array(a_plan["capture_legs"])
	plan = a_plan
	warp_index = 0   # (the ship waits in the orbit for the window of stage 2; the time flow starts again slowly)
	message += " On to %s: the departure burn is %s." % [a_plan["target_name"], date_text(float(a_plan["t_dep"]))]


## One line about the ship's current orbit for the top bar: periapsis and apoapsis altitude, the angle of the
## axis of the orbit, the current altitude and the speed relative to the body (the airspeed while the ship is
## in the atmosphere).
static func orbit_status_text() -> String:
	if ship_lost:
		return "Ship lost."
	if landed_on != "":
		return "Landed on %s." % str(bodies[landed_on]["name"])
	var leg: Dictionary = legs[leg_index_at(time_jd)]
	if leg["kind"] == "transfer":
		# On the way, but inside the local view of another body (leaving or approaching it): the altitude and the speed
		# relative to that body, not the numbers of the transfer orbit around the Sun.
		var near_id := smallest_view(time_jd)
		if near_id != str(leg["parent"]) and near_id != "sun":
			var dt := 60.0 / 86400.0
			var near_speed := (ship_rel(near_id, time_jd + dt) - ship_rel(near_id, time_jd - dt)).length() / 120.0
			var near_altitude := ship_rel(near_id, time_jd).length() - float(bodies[near_id]["radius_km"])
			var closing := ship_rel(near_id, time_jd + dt).length() < ship_rel(near_id, time_jd - dt).length()
			var verb := "Approaching " if closing else "Leaving "
			return "%s%s: altitude %s %s | Speed %.2f %s (relative to %s)" % [verb, str(bodies[near_id]["name"]), _km_text(near_altitude),
					UnitFormat.length_unit(), UnitFormat.speed_kms(near_speed), UnitFormat.speed_kms_unit(), str(bodies[near_id]["name"])]
	var frame := str(leg["parent"])
	var body: Dictionary = bodies[frame]
	var segment: Dictionary = leg["segment"]
	var shown := segment
	var morph := morph_at(time_jd)
	if not morph.is_empty() and str(morph["parent"]) == frame:
		shown = morph["segment"]   # while a burn or a pass changes the orbit, show it changing
	var a := float(shown["semi_major_axis_km"])
	var e := float(shown["eccentricity"])
	var radius := float(body["radius_km"])
	if e > 1.0:
		# (0.3.2) an open orbit (the course of an aborted ship past a body): no apoapsis
		var open_position: Vector2 = Kepler.position_at(segment, time_jd)
		var open_fn := func(t: float) -> Vector2: return Kepler.position_at(segment, t)
		var open_speed := TransferPlanner.velocity_kms(open_fn, time_jd, TransferPlanner.SHORT_WINDOW_DAYS).length()
		var open_closing := Kepler.position_at(segment, time_jd + 60.0 / 86400.0).length() < Kepler.position_at(segment, time_jd - 60.0 / 86400.0).length()
		return "Flyby of %s (%s): periapsis %s %s | altitude %s %s | Speed %.2f %s (relative to %s)" % [str(body["name"]),
				"approaching" if open_closing else "leaving", _km_text(a * (e - 1.0) - radius), UnitFormat.length_unit(),
				_km_text(open_position.length() - radius), UnitFormat.length_unit(), UnitFormat.speed_kms(open_speed),
				UnitFormat.speed_kms_unit(), str(body["name"])]
	var periapsis := a * (1.0 - e) - radius
	var apoapsis := a * (1.0 + e) - radius
	var position_fn := func(t: float) -> Vector2: return Kepler.position_at(segment, t)
	var position: Vector2 = position_fn.call(time_jd)
	var speed := TransferPlanner.velocity_kms(position_fn, time_jd, TransferPlanner.SHORT_WINDOW_DAYS).length()
	var altitude := position.length() - radius
	var speed_name := "Speed"
	if body.get("atmosphere") is Dictionary and altitude < AeroBraking.interface_altitude_km(body["atmosphere"]):
		speed_name = "Airspeed"
	var axis_text := "circular"
	if not OrbitControl.is_circular(periapsis, apoapsis):
		axis_text = "%.0f deg" % fposmod(float(shown["argument_of_periapsis_deg"]), 360.0)
	if leg["kind"] != "transfer" and Kepler.direction(segment) < 0:
		axis_text += ", clockwise"
	var length_unit := UnitFormat.length_unit()
	return "%s: periapsis %s %s | apoapsis %s %s | axis %s | altitude %s %s | %s %.2f %s" % [
			("Orbit around " if leg["kind"] == "orbit" else "Flight around ") + str(body["name"]),
			_km_text(periapsis), length_unit, _km_text(apoapsis), length_unit, axis_text, _km_text(altitude), length_unit,
			speed_name, UnitFormat.speed_kms(speed), UnitFormat.speed_kms_unit()]


## A distance given in km, in the unit of the Units setting (the unit itself is added by the caller).
static func _km_text(value: float) -> String:
	value = UnitFormat.length(value)
	return "%.1f" % value if absf(value) < 10000.0 else thousands(value)


## The plan the ship is actually following: the saved one while a course change is being drafted.
static func running_plan() -> Dictionary:
	return saved_plan if not saved_plan.is_empty() else plan


## Whether the rest of the running mission can be aborted (0.2.24): the departure burn is done and the plan has not ended, and the
## ship is not in the middle of a burn or an aerobraking pass.
static func can_abort_mission() -> bool:
	if ship_lost or abort_pending_t > 0.0:
		return false
	var running := running_plan()
	if running.is_empty() or not bool(running.get("committed", false)) or not bool(running.get("departure_done", false)):
		return false
	if time_jd >= _plan_finish_time(running):
		return false
	for window: Dictionary in manoeuvre_windows():
		if time_jd >= float(window["t0"]) - float(window["lead"]) and time_jd <= float(window["t1"]):
			# (0.3.82) In a burn (or turning for it) the mission can be aborted too. (0.3.88, Jon: it is easy to warp past the atmosphere in a low orbit)
			# In an aerobraking pass (or turning for it) the abort works as between burns: the pass is flown, the plan is cancelled from its next burn.
			if bool(window.get("is_pass", false)):
				return _next_burn_start() > 0.0
			return window.has("leg") and not _abort_state_in_burn(window).is_empty()
	return _next_burn_start() > 0.0   # (with no burn left in the plan there is nothing to cancel)


## (0.3.109) The earliest moment a new course can start from the course the ship is on at jd: jd itself, or, while the ship turns for an aerobraking pass
## or flies it at jd, the end of that pass (the ship runs on rails: the state after the pass is known, and the planner can be used before and during it).
static func plan_base_jd(jd: float) -> float:
	var base := jd
	for _n in 8:
		var moved := false
		for window: Dictionary in manoeuvre_windows():
			if bool(window.get("is_pass", false)) and base >= float(window["t0"]) - float(window["lead"]) and base <= float(window["t1"]):
				base = float(window["t1"]) + 1.0 / 86400.0
				moved = true
				break
		if not moved:
			break
	return base


## (0.3.82) The burn (not a pass) the ship is turning for or flying now: its window, with the index of its leg; {} if there is none.
static func _burn_window_now() -> Dictionary:
	for window: Dictionary in manoeuvre_windows():
		if bool(window.get("is_pass", false)) or not window.has("leg"):
			continue
		if time_jd >= float(window["t0"]) - float(window["lead"]) and time_jd <= float(window["t1"]):
			return window
	return {}


## (0.3.82) The state the ship has in a burn now, for an abort: {"state", "w" (the share of the burn done), "turn"}; while the ship is still
## turning for the burn nothing has been burnt ("turn": true, no state). {} where there is no real state of the burn (the two orbits of the burn
## are round different bodies).
static func _abort_state_in_burn(window: Dictionary) -> Dictionary:
	var i := int(window["leg"])
	var leg: Dictionary = legs[i]
	var span := float(leg.get("morph_days", 0.0))
	var t0 := float(leg["t_start"]) - 0.5 * span
	if span <= 0.0:
		return {}
	if time_jd < t0:
		return {"state": {}, "w": 0.0, "turn": true}
	if i < 1:
		return {}
	var before: Dictionary = legs[i - 1]
	if str(before["parent"]) != str(leg["parent"]):
		return {}
	var w := clampf((time_jd - t0) / span, 0.0, 1.0)
	var state := _burn_state(before["segment"], leg["segment"], str(leg["parent"]), float(leg["t_start"]), time_jd, w)
	if state.is_empty():
		return {}
	return {"state": state, "w": w, "turn": false}


## (0.3.82) The mission is aborted in the middle of a burn (or while the ship turns for it): the burn stops where it is, the propellant used so far
## stays used, the burn and everything after it are cancelled, and the ship flies on in free fall from the state it has now (Trajectory.free_flight_legs
## from that state). The passes flown so far have taken their heat (as in _finish_abort).
static func _abort_in_burn(running: Dictionary, window: Dictionary) -> void:
	var info := _abort_state_in_burn(window)
	if info.is_empty():
		return
	var index := int(window["leg"])
	var burning := not bool(info["turn"])
	_burn_fuel_gradually(running)   # (the share of the burns done up to now; the legs are still there)
	var passes_text := _take_planned_passes(running, time_jd, false)
	var free_legs := Trajectory.free_flight_legs(time_jd, true, info["state"] if burning else {})
	plan = {}
	saved_plan = {}
	route_draft = {}
	abort_pending_t = -1.0
	legs = legs.slice(0, index)   # (the burn leg and the later legs of the plan are gone)
	if not free_legs.is_empty():
		legs.append_array(free_legs)
	if burning:
		message = "Mission aborted during the burn: it stopped where it was (%.0f%% of it was done; the propellant it used stays used). The ship flies on from the state it has now, pulled by the bodies it passes. Plan a new course when you want to." % (100.0 * float(info["w"]))
	else:
		message = "Mission aborted before the burn: the ship was only turning for it, so nothing was burnt. The ship flies on from its present state. Plan a new course when you want to."
	if passes_text != "":
		message += " " + passes_text


## (0.3.37) When the ship starts turning for the next BURN of the running plan (not an aerobraking pass; the invisible corrections
## of the solver have no window and are not burns), or -1.
static func _next_burn_start() -> float:
	var best := -1.0
	for window: Dictionary in manoeuvre_windows():
		if bool(window.get("is_pass", false)):
			continue
		var start := float(window["t0"]) - float(window["lead"])
		if start > time_jd and (best < 0.0 or start < best):
			best = start
	return best


## Aborts the rest of the running mission (0.2.24, changed in 0.3.37 after Jon's test): the plan is flown as planned (the aerobraking
## passes, the invisible corrections) up to the START OF ITS NEXT BURN; the burn and everything after it are cancelled, and from
## there the ship flies on in free fall (`_finish_abort`). Cancelling at once and flying on from the present state lost the
## aerobraking of the plan (the ship dived too deep and blew up).
static func abort_mission() -> void:
	var running := running_plan()
	if running.is_empty():
		return
	var burn_window := _burn_window_now()
	if not burn_window.is_empty():
		_abort_in_burn(running, burn_window)   # (0.3.82) in the middle of a burn: it stops here
		return
	var burn_start := _next_burn_start()
	if burn_start < 0.0:
		return
	_burn_fuel_gradually(running)
	var index := leg_index_at(burn_start)
	legs = legs.slice(0, index + 1)   # (the burn and the later legs of the plan are gone; the plan itself stays until the burn)
	abort_pending_t = burn_start
	message = "Abort accepted. The ship flies the plan as planned (also the aerobraking) up to its next burn, which is cancelled; from there it flies on in free fall."


## Completes an abort at the start of the cancelled burn (0.3.37): the plan ends, the ship flies on from its state at that time under
## the gravity of the bodies it meets (Trajectory; a hyperbola round a planet it passes, the orbit it is captured in, the course
## after it leaves, or a crash).
static func _finish_abort() -> void:
	var t := abort_pending_t
	abort_pending_t = -1.0
	var running := running_plan()
	var passes_text := ""
	if not running.is_empty():
		_burn_fuel_gradually(running)
		passes_text = _take_planned_passes(running, t, false)   # (0.3.75, 0.3.74: _take_passes_flown)
	# (the state as the map shows it, before the plan is dropped: see Trajectory.ship_state_shown)
	var free_legs := Trajectory.free_flight_legs(t, true)
	plan = {}
	saved_plan = {}
	route_draft = {}
	message = "Mission aborted. The ship stays on its present course; the cancelled burn does not happen. Plan a new course when you want to."
	if not free_legs.is_empty():
		legs = legs.slice(0, leg_index_at(t) + 1)
		legs.append_array(free_legs)
		message = "Mission aborted. The ship flies on from its state at the cancelled burn, pulled by the bodies it passes. Plan a new course when you want to."
	if passes_text != "":
		message += " " + passes_text


## (0.3.75) The heat and the g load of the aerobraking passes of a plan are taken pass by pass, when each pass is over (Jon, 0.3.73 Test 1: a new plan made after
## the pass but before the plan's next burn, or an abort, dropped the plan and the heat of the passes was never taken). The heat of the plan is that of all its
## passes (n): each pass takes an equal share, the peak g load (damage above the limit) is taken with the first. aero["taken"] counts the passes done. With all
## the passes that are left are taken (the end of the plan). Returns the sentence for the message ("" if nothing was taken).
static func _take_planned_passes(running: Dictionary, until_t: float, all: bool) -> String:
	var aero: Dictionary = running.get("aero", {})
	if not bool(aero.get("enabled", false)):
		return ""
	var n := int(aero.get("n", 0))
	if n <= 0:
		return ""
	var taken := int(aero.get("taken", 0))
	var entries: Array = aero.get("entry_times", [])
	var over_days := float(aero.get("pass_days", 0.0)) + 120.0 / 86400.0   # (the pass is over this long after its entry)
	var upto := n if all else taken
	if not all:
		for i in range(taken, mini(n, entries.size())):
			if float(entries[i]) + over_days > until_t:
				break
			upto = i + 1
	if upto <= taken:
		return ""
	# (0.4.32) Every pass has its own heat and g (the plan keeps them: pass_heat, pass_g), charged one after the other. A plan without them (a game saved before
	# 0.4.32) takes an equal share of the heat for each pass and the peak g with the first, as before.
	var pass_heat: Array = aero.get("pass_heat", [])
	var pass_g: Array = aero.get("pass_g", [])
	var passes: Array = []
	if pass_heat.size() >= n and pass_g.size() >= n:
		for i in range(taken, upto):
			passes.append({"heat": float(pass_heat[i]), "g": float(pass_g[i]), "count": 1})
	else:
		for i in range(taken, upto):
			passes.append({"heat": float(aero["heat"]) / float(n), "g": float(aero["peak_g"]) if i == 0 else 0.0, "count": 1})
	aero["taken"] = upto
	return _take_aerobraking_effects({"passes": passes})


## The body the ship is flying around or orbiting (the parent of its current leg).
static func ship_frame() -> String:
	return str(legs[leg_index_at(time_jd)]["parent"])


## The next time (jd) the committed ship reaches the upper atmosphere, or -1.
static func _next_atmosphere_entry() -> float:
	var running := running_plan()
	if running.is_empty() or not running["committed"]:
		return -1.0
	var aero: Dictionary = running.get("aero", {})
	if not aero.get("enabled", false):
		return -1.0
	for entry in aero["entry_times"]:
		if float(entry) > time_jd:
			return float(entry)
	return -1.0


# ---------------------------------------------------------------- orbit decay

## The text shown after the ship was lost on arrival (past tense; the planner's own texts speak of the future).
static func _lost_text(outcome: String, target_name: String) -> String:
	match outcome:
		"crash":
			return "The ship crashed into the surface of %s and was lost." % target_name
		"burn_up":
			return "Ship lost: it burned up in the atmosphere of %s because the periapsis of the target orbit was too deep." % target_name
		"too_slow":
			return "Ship lost: it slowed down too much in the atmosphere of %s and could not get out of it again." % target_name
	return "Ship lost: it was too fast to be captured by %s and flew past." % target_name


## When the ship of the running plan blows up (crash or burn-up in the target orbit): the first time it reaches the
## periapsis of the target orbit (the end of the capture is when it would have finished the manoeuvre). -1 if the
## plan does not end in a loss of that kind.
static func _loss_time() -> float:
	var tail: Dictionary = legs[legs.size() - 1]
	if not ship_lost and tail.has("hit_at"):
		return float(tail["hit_at"])   # (0.3.2) the free flight of an aborted ship ends on a body
	var running := running_plan()
	if running.is_empty() or not running["committed"] or ship_lost:
		return -1.0
	if not str(running.get("outcome", "ok")) in ["crash", "burn_up"]:
		return -1.0
	var captures: Array = running.get("capture_legs", [])
	if captures.is_empty():
		return -1.0
	var segment: Dictionary = captures[captures.size() - 1]["segment"]
	var way := float(Kepler.direction(segment))   # (a clockwise segment counts its mean anomaly the other way)
	var to_periapsis_deg := fposmod(-way * float(segment["mean_anomaly_deg"]), 360.0)
	return float(segment["epoch_jd"]) + to_periapsis_deg / absf(float(segment["mean_motion_deg_per_day"]))


## Records that the ship was lost: time stops and the screen shows the loss (with the burning-up animation
## when it happened in an atmosphere).
static func _lose_ship(text: String, burn: bool) -> void:
	lost_event = {"text": text, "burn": burn}
	ship_lost = true
	paused = true
	# (0.4.33) A destroyed ship leaves the game: the ships that flew with it are noted (the group is repaired in _process_losses, which is safe to run from
	# the time loop; this function is called in the middle of a tick), and the ship that is selected after the loss screen is chosen among them.
	var me := _cur_index()
	var survivors: Array = []
	for j: int in _decay_members(me):
		if j != me and not _lost_flag(j):
			survivors.append(j)
	pending_losses.append({"index": me, "survivors": survivors})
	if me == active_ship:
		loss_survivors = survivors.duplicate()


## (0.4.33) Destroyed ships that still have to be taken out of their group: {"index", "survivors"}.
static var pending_losses: Array = []
## (0.4.33) The ships that were docked with the selected ship when it was destroyed: the loss screen selects one of them when it is closed.
static var loss_survivors: Array = []


## (0.4.33) The group of a destroyed ship is repaired: the ships that flew with it are brought up to date (up to the moment of the loss), the lost ship leaves every
## group (a ship that was docked only through it is no longer linked to the others), and the survivors fly on from the orbit they have now with their own mass: their
## decay is made again from now (as undock does). Called after the time step, never in the middle of a tick.
static func _process_losses() -> void:
	if pending_losses.is_empty() or entered_index >= 0:
		return
	var records := pending_losses.duplicate()
	pending_losses.clear()
	for record: Dictionary in records:
		var lost_index := int(record["index"])
		var survivors: Array = []
		for j: int in record["survivors"]:
			if j != lost_index and not _lost_flag(j):
				survivors.append(j)
		for j: int in survivors:
			if j != _cur_index():
				var kept := _enter_ship(j)
				_tick_ship()
				_leave_ship(j, kept)
		_set_docked_flag(lost_index, -1)
		for i in ships.size():
			if i != lost_index and _docked_flag(i) == lost_index:
				_set_docked_flag(i, -1)
		survivors = survivors.filter(func(j: int) -> bool: return not _lost_flag(j))   # (a survivor that was destroyed while it was brought up to date has its own record)
		if not survivors.is_empty():
			var orbit_now: Dictionary = (_tail_of(int(survivors[0]))["segment"] as Dictionary).duplicate(true)
			for j: int in survivors:
				var tail := _tail_of(j)
				tail.erase("decay")
				if not docked_group(j).is_empty():
					tail["segment"] = orbit_now.duplicate(true)
					tail["dock_t"] = time_jd
					tail["dock_segment"] = orbit_now.duplicate(true)
				else:
					tail.erase("dock_t")
					tail.erase("dock_segment")
		event_list_valid = false


## (0.4.33) After the loss screen of the selected ship is closed: another ship is selected, the one that was docked with the lost ship first, otherwise the first ship
## that is not lost; the time stays paused. False when there is none (the last ship: nothing changes) or the ship is not lost.
static func select_after_loss() -> bool:
	if not ship_lost:
		return false
	var target := -1
	for j: int in loss_survivors:
		if j != active_ship and not _lost_flag(j):
			target = j
			break
	if target < 0:
		for i in ships.size():
			if i != active_ship and not _lost_flag(i):
				target = i
				break
	loss_survivors = []
	return target >= 0 and switch_ship(target)


const DECAY_MAX_STEPS := 60       # the decay is simulated in at most this many groups of passes
const DECAY_MAX_PASSES := 20000   # a decay slower than this is ignored


## (0.4.19) The ships that fly together with the working ship (docked directly or through others), the lost ones too: their passes through the atmosphere
## were made together; sorted, with the working ship.
static func _decay_members(me: int) -> Array:
	var members: Array = [me]
	var queue: Array = [me]
	while not queue.is_empty():
		var current: int = queue.pop_front()
		for i in ships.size():
			if members.has(i):
				continue
			if _docked_flag(i) == current or _docked_flag(current) == i:
				members.append(i)
				queue.append(i)
	members.sort()
	return members


## The last leg of ship j (its orbit while it is parked).
static func _tail_of(j: int) -> Dictionary:
	var list: Array = legs if j == _cur_index() else (((ships[j] as Dictionary)["state"] as Dictionary)["legs"] as Array)
	return list[list.size() - 1] as Dictionary


## (0.4.19) What the decay of a docked group needs: {"sig" (the members and the moment of the last docking: when it changes the decay is made again),
## "mass" (the combined mass of the ships, kg), "area" (their combined shield area, m2), "t", "segment" (the orbit of the group at the last docking)}, or {} for a ship that is not docked.
static func _decay_group_info() -> Dictionary:
	var members := _decay_members(_cur_index())
	if members.size() < 2:
		return {}
	var mass := 0.0
	var origin_t := -1.0
	var origin: Dictionary = {}
	for j: int in members:
		mass += dry_mass_kg() + fuel_of(j)
		var tail := _tail_of(j)
		if tail.has("dock_t") and float(tail["dock_t"]) > origin_t:
			origin_t = float(tail["dock_t"])
			origin = tail["dock_segment"]
	if origin.is_empty():
		return {}
	var names: PackedStringArray = []
	for j: int in members:
		names.append(str(j))
	# (all ships have the same design for now: every ship adds one shield area, ship_shield_area_m2)
	return {"sig": "g%s@%.6f" % [",".join(names), origin_t], "mass": mass, "area": ship_shield_area_m2 * float(members.size()), "t": origin_t, "segment": origin}


## Prepares leg["decay"] for a parked orbit whose periapsis is inside the atmosphere: the passes through the
## atmosphere, in groups (one simulated pass stands for several similar ones when there are many).
## leg["decay"] = {"steps": [{"t_entry", "t", "ra" (km, radius), "heat", "g", "lost"}], "next": index}
static func _ensure_decay(leg: Dictionary) -> void:
	if leg["kind"] != "orbit":
		return
	# (0.4.19) Ships that are docked fly one orbit: the decay of the last leg is that of the group (the combined mass over the combined drag of the ships, from the moment of the
	# docking), the same for all of them, so that their orbits stay the same. It is made again when the group changes.
	var group_info: Dictionary = {}
	if not legs.is_empty() and is_same(leg, legs[legs.size() - 1]):
		group_info = _decay_group_info()
	var signature := "" if group_info.is_empty() else str(group_info["sig"])
	if leg.has("decay") and str((leg["decay"] as Dictionary).get("sig", "")) == signature:
		return
	leg["decay"] = {"steps": [], "next": 0, "sig": signature}
	if not group_info.is_empty():
		leg["segment"] = (group_info["segment"] as Dictionary).duplicate(true)
	var body: Dictionary = bodies[str(leg["parent"])]
	if not (body.get("atmosphere") is Dictionary):
		return
	var atmosphere: Dictionary = body["atmosphere"]
	var segment: Dictionary = leg["segment"]
	var a := float(segment["semi_major_axis_km"])
	var e := float(segment["eccentricity"])
	var radius := float(body["radius_km"])
	var rp := a * (1.0 - e)
	var interface_r := radius + AeroBraking.interface_altitude_km(atmosphere)
	if rp >= interface_r:
		return
	var gm := float(body["gm_km3_s2"])
	var area := ship_shield_area_m2
	var beta := (dry_mass_kg() + ship_fuel_kg) / (AeroBraking.DRAG_COEFFICIENT * area)
	var nose := sqrt(area / PI)
	# First periapsis passage that is still to come (for docked ships: after the docking, also when that is over: the passes are then taken when the ship is brought up to date).
	var t_start := maxf(time_jd, float(leg["t_start"]))
	if not group_info.is_empty():
		# the combined mass of the docked ships over their combined drag (Cd times the shield areas of all of them)
		beta = float(group_info["mass"]) / (AeroBraking.DRAG_COEFFICIENT * float(group_info["area"]))
		t_start = float(group_info["t"])
	var n_rate := float(segment["mean_motion_deg_per_day"])
	var m_deg := float(segment["mean_anomaly_deg"]) + n_rate * (t_start - float(segment["epoch_jd"]))
	var t_pass := t_start + fposmod(-signf(n_rate) * m_deg, 360.0) / absf(n_rate)
	var energy := -gm / (2.0 * a)
	var passes := 0
	var steps: Array = []
	while passes < DECAY_MAX_PASSES and steps.size() < DECAY_MAX_STEPS:
		var h_km := rp - radius
		var result := AeroBraking.simulate_pass(gm, radius, atmosphere, h_km, energy, beta, nose, 4.0)
		var group := maxi(1, int(passes / 20))
		if result.has("crash"):
			steps.append({"t_entry": t_pass - 0.002, "t": t_pass, "ra": 0.0, "heat": 0.0, "g": 0.0, "lost": true, "span": 0.004, "glow": 0.0})
			break
		var new_energy := float(result["energy"])
		var delta := new_energy - energy
		energy += delta * float(group)
		var half_days := 0.5 * float(result["seconds"]) / 86400.0
		var ra := AeroBraking.apoapsis_from_energy(gm, rp, energy)
		var lost := ra <= interface_r
		var period := 0.0 if ra <= 0.0 else TAU * sqrt(pow(0.5 * (rp + ra), 3.0) / gm) / 86400.0
		var t_group := t_pass + period * float(group - 1)
		steps.append({"t_entry": t_pass - half_days, "t": t_group, "ra": ra,
				"heat": float(result["heat_mj_m2"]) * float(group), "g": float(result["peak_g"]), "count": group, "lost": lost, "span": 2.0 * half_days,
				"glow": heat_effect_strength(float(result.get("peak_flux_mw_m2", 0.0)))})   # (0.3.83) glow: the strength of the heating effect of the pass
		passes += group
		if lost:
			break
		t_pass = t_group + period
	if not steps.is_empty() and not steps[steps.size() - 1]["lost"] and passes >= DECAY_MAX_PASSES:
		steps.clear()   # decays too slowly to matter
	leg["decay"]["steps"] = steps


## The start of the next pass through the atmosphere of a decaying parked orbit before time jd, or -1.
static func _next_decay_entry(until_jd: float) -> float:
	var best := -1.0
	var leg: Dictionary = legs[leg_index_at(until_jd)]
	if leg["kind"] == "orbit":
		_ensure_decay(leg)
		var decay: Dictionary = leg["decay"]
		var steps: Array = decay["steps"]
		var leg_end := _leg_end(leg_index_at(until_jd), half_turn_days())   # (0.3.91) passes after the end of the leg (a rescue burn) do not happen
		for i in range(int(decay["next"]), steps.size()):
			var entry := float(steps[i]["t_entry"])
			if entry >= leg_end:
				break
			if entry > time_jd:
				best = entry
				break
	# (0.3.73) the next pass through an atmosphere on an open course (free flight): the legs after the pass carry it in "pass_in"
	for other: Dictionary in legs:
		var pass_entry := -1.0
		if other.has("hit_entry"):
			pass_entry = float(other["hit_entry"])   # (the pass that ends in the loss of the ship)
		elif other.has("pass_in") and not bool(other["pass_in"]["done"]):
			pass_entry = float(other["pass_in"]["t_entry"])
		if pass_entry > time_jd and (best < 0.0 or pass_entry < best):
			best = pass_entry
	return best


## Carries out the passes of the decay that are over: the orbit gets lower, the shield takes the heat, and
## at the end the ship is lost.
static func _decay_orbit() -> void:
	if ship_lost:
		return
	# (0.3.73) the passes through an atmosphere on an open course that are over: the shield takes the heat, the g load can damage the ship
	var planned := running_plan()
	if not planned.is_empty() and bool(planned.get("committed", false)):
		var planned_text := _take_planned_passes(planned, time_jd, false)   # (0.3.75) the passes of the plan, each when it is over
		if planned_text != "":
			message = "Aerobraking pass done. " + planned_text
		if ship_lost:
			return
	for passed: Dictionary in legs:
		if not passed.has("pass_in") or bool(passed["pass_in"]["done"]) or float(passed["pass_in"]["t"]) > time_jd:
			continue
		passed["pass_in"]["done"] = true
		message = "The ship flew through the atmosphere of %s. %s" % [str(bodies[str(passed["parent"])]["name"]),
				_take_aerobraking_effects({"heat": float(passed["pass_in"]["heat"]), "peak_g": float(passed["pass_in"]["g"])})]
		if ship_lost:
			return
	var leg: Dictionary = legs[leg_index_at(time_jd)]
	if leg["kind"] != "orbit":
		return
	_ensure_decay(leg)
	var decay: Dictionary = leg["decay"]
	var steps: Array = decay["steps"]
	var segment: Dictionary = leg["segment"]
	var gm := float(bodies[str(leg["parent"])]["gm_km3_s2"])
	while int(decay["next"]) < steps.size() and float(steps[int(decay["next"])]["t"]) <= time_jd:
		var step: Dictionary = steps[int(decay["next"])]
		decay["next"] = int(decay["next"]) + 1
		var rp := float(segment["semi_major_axis_km"]) * (1.0 - float(segment["eccentricity"]))
		var text := _take_aerobraking_effects({"heat": float(step["heat"]), "peak_g": float(step["g"]), "count": int(step.get("count", 1))})
		if ship_lost:
			message = "Aerobraking pass done. " + text   # (0.4.20) the damage of this pass destroyed the ship
			return
		if bool(step["lost"]):
			ship_health = 0.0
			message = "Ship lost: the orbit decayed into the atmosphere of %s." % str(bodies[str(leg["parent"])]["name"])
			_lose_ship(message, true)
			warp_index = 0
			return
		var ra := float(step["ra"])
		var a_new := 0.5 * (rp + ra)
		segment["epoch_jd"] = float(step["t"])
		segment["mean_anomaly_deg"] = 0.0
		segment["semi_major_axis_km"] = a_new
		segment["eccentricity"] = (ra - rp) / (ra + rp)
		segment["mean_motion_deg_per_day"] = TransferPlanner.mean_motion_deg_per_day(gm, a_new) * float(Kepler.direction(segment))
		message = "The orbit is decaying: " + text


## (0.3.75) The windows of the passes of a decaying orbit (Jon, 0.3.73 Test 3: one case where the ship did not turn its heat shield forward): the ship keeps the
## shield forward through the passes of a group and until the next window. Only legs whose decay is made already are looked at (the leg the ship is on, and those
## it was on). Adds the windows to result and returns the attitude (0 nose first, 1 tail first) after them.
static func _decay_windows(leg: Dictionary, previous: float, turn: float, result: Array, until := INF) -> float:
	if str(leg["kind"]) != "orbit" or not leg.has("decay"):
		return previous
	var attitude := previous
	for step: Dictionary in (leg["decay"] as Dictionary)["steps"]:
		var step_span := float(step.get("span", 0.0))
		if step_span <= 0.0:
			continue
		if float(step["t_entry"]) >= until:
			break   # (0.3.91, Jon, 0.3.90 Test 6) the leg ends before this pass (a rescue burn): the orbit after it is another one, the pass never happens
		result.append({"t0": float(step["t_entry"]), "t1": float(step["t"]) + 0.5 * step_span, "tail_first": true, "is_pass": true,
				"label": "Pass through the atmosphere of %s" % str(bodies[str(leg["parent"])]["name"]),
				"from_retro": attitude, "lead": turn if attitude != 1.0 else 0.0})
		attitude = 1.0
	return attitude


## (0.4.32) The damage (health, 0 to 1) of ONE pass with the heat (MJ/m2) and the peak deceleration (g), for a shield that has `left` MJ/m2 left: the heat the
## shield cannot take, relative to what is left of it but at least the heat of the bare hull (HULL_HEAT_MJ_M2, continuous formula decided by Jon on 23 December:
## with 15 MJ/m2 or more left it is the old rule heat/left - 1, with none left heat/15), and the part of the deceleration above the limit.
static func damage_of_pass(heat: float, peak_g: float, left: float, g_limit: float) -> float:
	var excess_heat := maxf(heat - left, 0.0) / maxf(left, HULL_HEAT_MJ_M2)
	var excess_g := maxf(peak_g / g_limit - 1.0, 0.0)
	return excess_heat + excess_g


## (0.4.32) The passes one after the other (pure: it works on the numbers given, not on the ship). passes: [{"heat" (MJ/m2, of the entry in total), "g" (peak, each
## pass), "count" (the passes the entry stands for, default 1; the heat is shared equally)}]. Returns {"health_after", "shield_used_after", "damage_total",
## "destroyed_at" (index of the entry in which the health runs out, -1 if none), "per_pass" (the damage of each entry)}. The runtime (_take_aerobraking_effects)
## and the planner (AeroBraking.damage_ok) both use it, so the prediction and the result are the same.
static func damage_of_passes(passes: Array, shield_used: float, health: float, capacity: float, g_limit: float) -> Dictionary:
	var used := shield_used
	var current := health
	var destroyed_at := -1
	var per_pass: Array = []
	for index in passes.size():
		var entry: Dictionary = passes[index]
		var count := maxi(int(entry.get("count", 1)), 1)
		var heat_each := float(entry["heat"]) / float(count)
		var damage_entry := 0.0
		for _k in count:
			var damage := damage_of_pass(heat_each, float(entry["g"]), maxf(capacity - used, 0.0), g_limit)
			used += heat_each
			damage_entry += damage
			current -= damage
			if damage > 0.0 and current <= 0.0:
				break
		per_pass.append(damage_entry)
		if current <= 0.0 and damage_entry > 0.0:
			destroyed_at = index
			current = 0.0
			break
	return {"health_after": maxf(current, 0.0), "shield_used_after": used, "damage_total": health - maxf(current, 0.0),
			"destroyed_at": destroyed_at, "per_pass": per_pass}


## How much health (0 to 1) a heat load (MJ/m2) and a peak deceleration (g) take from the ship now in ONE pass (damage_of_pass with what is left of the shield).
static func aerobraking_damage(heat: float, peak_g: float) -> float:
	return damage_of_pass(heat, peak_g, shield_left_mj_m2(), AeroBraking.g_limit())


## The heat shield as a share of its full capacity: 0 to 1 (a ship without a shield counts as used up).
static func shield_used_share() -> float:
	var capacity := AeroBraking.shield_capacity_mj_m2(ship_shield_cm)
	return 1.0 if capacity <= 0.0 else clampf(shield_used_mj_m2 / capacity, 0.0, 1.0)


## Adds the heat of the aerobraking passes to the shield and damages the ship if the shield or the g
## limit was exceeded. Returns a sentence for the message.
static func _take_aerobraking_effects(aero: Dictionary) -> String:
	# (0.4.32) One entry {"heat", "peak_g", "count"} (a decay step: count passes of the same kind) or a list "passes" [{"heat", "g", "count"}] (the passes of a plan,
	# each with its own heat and g); they are charged one after the other (damage_of_passes).
	var passes: Array = []
	if aero.has("passes"):
		passes = aero["passes"]
	else:
		passes = [{"heat": float(aero["heat"]), "g": float(aero["peak_g"]), "count": int(aero.get("count", 1))}]
	var heat := 0.0
	for entry: Dictionary in passes:
		heat += float(entry["heat"])
	var capacity := AeroBraking.shield_capacity_mj_m2(ship_shield_cm)
	var result := damage_of_passes(passes, shield_used_mj_m2, ship_health, capacity, AeroBraking.g_limit())
	var damage := float(result["damage_total"])
	_damage_log("pass(es) taken: heat %.2f MJ/m2, damage %.3f, shield used %.1f of %.1f, health %.3f -> %.3f, destroyed_at %d" % [
			heat, damage, shield_used_mj_m2 + heat, capacity, ship_health, float(result["health_after"]), int(result["destroyed_at"])])
	event_list_valid = false   # (0.4.34) the loss times of the other ships were made with the shields and health of before
	shield_used_mj_m2 += heat
	ship_health = float(result["health_after"])
	var text := "The ship has no heat shield." if capacity <= 0.0 else "Aerobraking used %.0f%% of the heat shield; %.0f%% of it is left." % [
			100.0 * heat / capacity, 100.0 * (1.0 - shield_used_share())]
	if damage > 0.0:
		text += " The ship was damaged: health is now %.0f%%." % (ship_health * 100.0)
	# (0.4.20, B-086) A ship whose health is gone is destroyed, whatever damaged it (a pass of a decaying orbit, aerobraking, the g load): the screen shows the loss, a docked
	# ship is no longer docked with it (the ships that are lost are not in any group).
	if damage > 0.0 and ship_health <= 0.0 and not ship_lost:
		text += " The damage destroyed the ship."
		_lose_ship("Ship lost: " + text, true)
		warp_index = 0
	return text


## Faster: if paused, resumes at the selected rate; otherwise steps up one rate.
## Slower: if running at real time, pauses; otherwise steps down one rate (also while paused).
static func change_warp(step: int) -> void:
	if step > 0:
		if paused:
			paused = false
		else:
			warp_index = mini(warp_index + 1, WARP_STEPS.size() - 1)
	else:
		if not paused and warp_index == 0:
			paused = true
		else:
			warp_index = maxi(warp_index - 1, 0)


static func toggle_pause() -> void:
	paused = not paused


static func date_text(jd: float) -> String:
	return Time.get_datetime_string_from_unix_time(int((jd - 2440587.5) * 86400.0)).replace("T", " ")


# ---------------------------------------------------------------- (0.4.26) ledger
# Every movement of money is an entry of the ledger: {"t" (jd), "category", "amount" (EUR; + income, - spending), "text"}. The budget changes only through
# spend() and earn(). The list keeps the last LEDGER_MAX entries; ledger_totals (category -> sum) counts all of them.
const LEDGER_MAX := 400
const LEDGER_CATEGORIES := {"start": "Starting budget", "propellant": "Propellant", "launches": "Launches", "ships": "Ships", "goods": "Goods", "shields": "Heat shields", "kits": "Equipment kits"}
static var ledger: Array = []
static var ledger_totals: Dictionary = {}


## Pays amount_eur (positive) for something: the budget falls and the ledger gets an entry.
static func spend(category: String, amount_eur: float, text: String) -> void:
	_post(category, -amount_eur, text)


## Takes amount_eur (positive) in: the budget rises and the ledger gets an entry (also a refund).
static func earn(category: String, amount_eur: float, text: String) -> void:
	_post(category, amount_eur, text)


static func _post(category: String, signed_eur: float, text: String) -> void:
	if signed_eur == 0.0:
		return
	budget_eur += signed_eur
	ledger.append({"t": time_jd, "category": category, "amount": signed_eur, "text": text})
	ledger_totals[category] = float(ledger_totals.get(category, 0.0)) + signed_eur
	while ledger.size() > LEDGER_MAX:
		ledger.remove_at(0)


## The part of the budget that the ledger does not explain (a game saved before the ledger existed): the budget less the sum of all entries.
static func ledger_unrecorded() -> float:
	var sum := 0.0
	for category: String in ledger_totals:
		sum += float(ledger_totals[category])
	return budget_eur - sum


## A number with thousands separators, for example 120,000.
static func thousands(value: float) -> String:
	var digits := str(int(round(absf(value))))
	var out := "-" if value < 0.0 else ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return out


# ---------------------------------------------------------------- facilities

## Creates a facility of a type at a body (at game start, or when a kit is deployed). (0.5.24) Types with "several_per_body" can be built more than once at a body: the second gets the id <type>_<body>_2 and the name "<Type> 2 on <Body>".
static func create_facility(type_id: String, body_id: String, start_goods: Dictionary = {}) -> Dictionary:
	var state: Dictionary = (facility_types[type_id] as Dictionary).duplicate(true)
	var base_id := "%s_%s" % [type_id, body_id]
	var number := 1
	var new_id := base_id
	while facilities.has(new_id):
		number += 1
		new_id = "%s_%d" % [base_id, number]
	state["type"] = type_id
	state["id"] = new_id
	state["number"] = number
	state["body"] = body_id
	state["name"] = ("%s on %s" % [state["name"], bodies[body_id]["name"]]) if number == 1 else ("%s %d on %s" % [state["name"], number, bodies[body_id]["name"]])
	state["stock_kg"] = float(state.get("start_stock_kg", 0.0))
	state["goods"] = start_goods.duplicate()   # (0.5.3) the goods stored at the facility {resource id: kg}
	state["last_jd"] = time_jd
	if str(state.get("kind", "")) == "mine":   # (0.5.14) a mine starts on the first of its resources that the body has (0.5.24: the split of the body decides what the mines mine; this is the default of a body without a split)
		var available := mine_resources_at(state)
		state["mine_resource"] = str(available[0]) if not available.is_empty() else str((state["mine_resources"] as Array)[0])
	facilities[state["id"]] = state
	if ["propellant_plant", "mine", "processor"].has(str(state.get("kind", ""))):
		depot_for_output(body_id)   # (0.5.26, Jon) a body with a production facility always has a depot that takes what it makes
	return state


## (0.5.26, Jon) The ground depot of a body, which all facilities there store their output in. A body with a production facility but no depot gets one automatically
## (until stations and ships can be built on site).
static func depot_for_output(body_id: String) -> Dictionary:
	var depot := ground_depot_at(body_id)
	if depot.is_empty() and facility_types.has("depot"):
		depot = create_facility("depot", body_id)
	return depot


## (0.5.26, Jon) Everything that is made or mined is stored in the depot of the body. Moves what a facility of an older save still holds (its goods, its feed stock, the propellant
## of a plant) into the depot, and creates the depot where it is missing.
static func _move_stocks_to_depots() -> void:
	for facility: Dictionary in facilities.values():
		var kind := str(facility.get("kind", ""))
		if kind != "propellant_plant" and kind != "mine" and kind != "processor":
			continue
		var depot := depot_for_output(str(facility["body"]))
		if depot.is_empty():
			continue
		var depot_goods := facility_goods(depot)
		var stocks: Array = [facility_goods(facility), feed_dict(facility)]
		for stock: Dictionary in stocks:
			for resource_id: Variant in stock.keys():
				if float(stock[resource_id]) > 0.0:
					depot_goods[resource_id] = float(depot_goods.get(resource_id, 0.0)) + float(stock[resource_id])
				stock.erase(resource_id)
		if float(facility.get("stock_kg", 0.0)) > 0.0:
			depot_goods["propellant"] = float(depot_goods.get("propellant", 0.0)) + float(facility["stock_kg"])
		facility["stock_kg"] = 0.0


## Propellant plants produce continuously: output per day is the peak output times the availability
## of the resource on the body times the conversion, up to the storage capacity.
static func _update_facilities() -> void:
	_move_stocks_to_depots()
	for id in facilities:
		var facility: Dictionary = facilities[id]
		var days := time_jd - float(facility["last_jd"])
		if days <= 0.0:
			continue
		facility["last_jd"] = time_jd
		var kind := str(facility["kind"])
		if kind != "propellant_plant" and kind != "processor" and kind != "mine":
			continue
		var depot_goods := facility_goods(depot_for_output(str(facility["body"])))   # (0.5.26, Jon) everything goes into the depot of the body, which has no size limit
		if kind == "propellant_plant":
			# (0.5.21, Jon) the plant is a refinery: it turns water into propellant; (0.5.22) the water comes by itself from the mine and the depot at its body
			var plant_recipe := recipe_of(facility)
			var plant_conversion := maxf(float(plant_recipe.get("conversion", 1.0)), 0.0001)
			var wanted := facility_output_per_day(facility) * days
			wanted = minf(wanted, goal_headroom_kg(str(facility["body"]), "prod_goal", "propellant"))   # (0.5.24) a production goal of the body
			var plant_made := _draw_feed(facility, wanted / plant_conversion) * plant_conversion
			if plant_made > 0.0:
				depot_goods["propellant"] = float(depot_goods.get("propellant", 0.0)) + plant_made
		elif kind == "processor":   # (0.5.22) smelter and factory: the input comes from the feed stock, the mine, the depot or another processor; (0.5.26) the output goes into the depot
			var recipe := recipe_of(facility)
			var conversion := maxf(float(recipe.get("conversion", 1.0)), 0.0001)
			var out_wanted := facility_output_per_day(facility) * days
			out_wanted = minf(out_wanted, goal_headroom_kg(str(facility["body"]), "prod_goal", str(recipe.get("output", ""))))   # (0.5.24)
			var out_made := _draw_feed(facility, out_wanted / conversion) * conversion
			if out_made > 0.0:
				var out_id := str(recipe["output"])
				depot_goods[out_id] = float(depot_goods.get(out_id, 0.0)) + out_made
		else:   # (0.5.14) a mine; (0.5.24) the body's split decides which resources, and a resource at its goal is left out; (0.5.26) the goods go into the depot
			var by_resource := mine_output_by_resource(facility)
			for resource_id: String in by_resource:
				var made := minf(float(by_resource[resource_id]) * days, goal_headroom_kg(str(facility["body"]), "mine_goal", resource_id))
				if made > 0.0:
					depot_goods[resource_id] = float(depot_goods.get(resource_id, 0.0)) + made


## (0.5.10) The recipe of a facility (an empty dictionary if it makes nothing). Facilities saved before 0.5.10 have no recipe field: a propellant plant makes propellant from water.
static func recipe_of(facility: Dictionary) -> Dictionary:
	var recipe_id := str(facility.get("recipe", "propellant_from_water" if facility["kind"] == "propellant_plant" else ""))
	if str(facility["kind"]) == "mine":
		recipe_id = "mine_%s" % str(facility.get("mine_resource", ""))   # (0.5.14) the recipe follows the resource that the player selected
	return (recipes[recipe_id] as Dictionary) if recipes.has(recipe_id) else {}


## (0.5.10) Distance of a body from the Sun in AU: the mean distance of the planet or dwarf planet it belongs to (a moon counts as its planet).
static func sun_distance_au(body_id: String) -> float:
	var id := body_id
	while id != "" and bodies.has(id) and bodies[id]["parent"] != null and str(bodies[id]["parent"]) != "sun":
		id = str(bodies[id]["parent"])
	if id == "" or not bodies.has(id) or bodies[id]["orbit_segments"].is_empty():
		return 1.0
	return float((bodies[id]["orbit_segments"] as Array)[0]["semi_major_axis_km"]) / 149597870.7


## (0.5.10) The share (0 to 1) of its full power that a facility gets: the solar power of its array, falling with the square of the distance from the Sun, over the power its recipe needs.
static func power_share(facility: Dictionary) -> float:
	var recipe := recipe_of(facility)
	if recipe.is_empty() or float(recipe.get("power_mw", 0.0)) <= 0.0:
		return 1.0
	var distance_au := maxf(sun_distance_au(str(facility["body"])), 0.05)
	var supply_mw := float(facility.get("power_supply_mw_at_1au", recipe["power_mw"])) / (distance_au * distance_au)
	return clampf(supply_mw / float(recipe["power_mw"]), 0.0, 1.0)


## Production per day (kg) of a facility right now (zero for facilities that do not produce): the peak output of the recipe times the availability of the input on the body times the power share.
static func facility_output_per_day(facility: Dictionary) -> float:
	if str(facility["kind"]) == "mine":   # (0.5.24) the sum over the resources of the body's split
		var sum := 0.0
		var by_resource := mine_output_by_resource(facility)
		for resource_id: String in by_resource:
			sum += float(by_resource[resource_id])
		return sum
	var recipe := recipe_of(facility)
	if str(facility["kind"]) == "processor":   # (0.5.22) the peak output is the output at full power (the input used is output / conversion)
		return 0.0 if recipe.is_empty() else float(recipe["peak_output_kg_per_day"]) * power_share(facility)
	if recipe.is_empty() or str(recipe.get("output", "")) not in ["propellant", "goods"]:
		return 0.0
	if str(facility["kind"]) == "propellant_plant":   # (0.5.21) the refinery does not mine: no availability of the body, only power (the feed stock limits it in _update_facilities)
		return float(recipe["peak_output_kg_per_day"]) * float(recipe["conversion"]) * power_share(facility)
	var resource: Dictionary = bodies[facility["body"]]["resources"].get(str(recipe["input"]), {})
	return float(recipe["peak_output_kg_per_day"]) * float(resource.get("availability", 0.0)) * float(recipe["conversion"]) * power_share(facility)


## (0.5.22) Facilities that take in a resource and make another: the propellant plant (water) and the processors (smelter, factory).
static func is_refinery(facility: Dictionary) -> bool:
	return str(facility["kind"]) == "propellant_plant" or str(facility["kind"]) == "processor"


## (0.5.22) The dictionary that holds the feed stock of a refinery {resource id: kg}: the plant keeps its water in its goods, a processor has a feed stock of its own.
static func feed_dict(facility: Dictionary) -> Dictionary:
	if str(facility["kind"]) == "propellant_plant":
		return facility_goods(facility)
	if not facility.has("feed"):
		facility["feed"] = {}
	return facility["feed"]


## (0.5.22) The resource that a refinery takes in (the input of its recipe).
static func feed_resource(facility: Dictionary) -> String:
	return str(recipe_of(facility).get("input", ""))


## (0.5.22) The feed stock of a refinery (kg of its input resource).
static func feed_kg(facility: Dictionary) -> float:
	return float(feed_dict(facility).get(feed_resource(facility), 0.0))


## (0.5.22, Jon) Where a refinery gets its input from by itself, besides its own feed stock: the mine, the cargo depot and the processors at its body (the smelter feeds the factory).
static func feed_sources(facility: Dictionary) -> Array:
	var result: Array = []
	for other in facilities_at(str(facility["body"])):
		var kind := str(other["kind"])
		if str(other["id"]) == str(facility["id"]):
			continue
		if kind == "mine" or kind == "depot" or kind == "processor":
			result.append(other)
	return result


## (0.5.22) The input available to a refinery from the mine, depot and processors at its body (kg).
static func feed_available_kg(facility: Dictionary) -> float:
	var total := 0.0
	var resource_id := feed_resource(facility)
	for source: Dictionary in feed_sources(facility):
		total += float(facility_goods(source).get(resource_id, 0.0))
	return total


## (0.5.22) Takes up to kg of the input of a refinery: first from its own feed stock, then from the mine, the depot and the processors at its body. Returns the kg taken.
static func _draw_feed(facility: Dictionary, kg: float) -> float:
	var resource_id := feed_resource(facility)
	var still := kg
	var own := feed_dict(facility)
	var from_own := minf(still, float(own.get(resource_id, 0.0)))
	if from_own > 0.0:
		own[resource_id] = float(own[resource_id]) - from_own
		still -= from_own
	for source: Dictionary in feed_sources(facility):
		if still <= 0.0:
			break
		var goods := facility_goods(source)
		var taken := minf(still, float(goods.get(resource_id, 0.0)))
		if taken > 0.0:
			goods[resource_id] = float(goods[resource_id]) - taken
			still -= taken
	return kg - still


## (0.5.22) The processors (smelter, factory) at the ship's place; only a landed ship uses them.
static func processors_here() -> Array:
	var result: Array = []
	var body_id := ship_place()
	if body_id == "" or not on_ground_now():
		return result
	for facility in facilities_at(body_id):
		if str(facility["kind"]) == "processor":
			result.append(facility)
	return result


## The facilities at a body.
static func facilities_at(body_id: String) -> Array:
	var result: Array = []
	for id in facilities:
		if facilities[id]["body"] == body_id:
			result.append(facilities[id])
	return result


## (0.5.3, economy step E5) The facility that handles cargo (a shipyard or a cargo depot) where the selected ship is: the ship must be in orbit round the body.
static func cargo_facility() -> Dictionary:
	var body_id := ship_place()
	if body_id == "":
		return {}
	for facility in facilities_at(body_id):
		if (str(facility["kind"]) == "shipyard" or str(facility["kind"]) == "depot") and is_ground_facility(facility) == on_ground_now():
			return facility   # (0.5.7) the strict split between the ground and the orbit
	return {}


## The goods stored at a facility {resource id: kg} (a facility of an older save has none yet).
static func facility_goods(facility: Dictionary) -> Dictionary:
	if not facility.has("goods"):
		facility["goods"] = {}
	return facility["goods"]


## Facilities that the player built or that are the player's own: no price for the goods and no refund when goods are put into them.
static func is_player_built(facility: Dictionary) -> bool:
	return bool(facility.get("player_built", false))


## (0.5.14) The first mine at the ship's place (an empty dictionary if there is none; only a landed ship uses a mine).
static func mine_here() -> Dictionary:
	var all := mines_here()
	return (all[0] as Dictionary) if not all.is_empty() else {}


## (0.5.24) All the mines at the ship's place (the ground and the orbit are different places).
static func mines_here() -> Array:
	var result: Array = []
	var body_id := ship_place()
	if body_id == "":
		return result
	for facility in facilities_at(body_id):
		if str(facility["kind"]) == "mine" and is_ground_facility(facility) == on_ground_now():
			result.append(facility)
	return result


## (0.5.14) The resources a mine can work on at its body (those with an availability above zero), in the order of the type.
static func mine_resources_at(facility: Dictionary) -> Array:
	var result: Array = []
	for resource_id: Variant in facility.get("mine_resources", []):
		var resource: Dictionary = bodies[facility["body"]]["resources"].get(str(resource_id), {})
		if float(resource.get("availability", 0.0)) > 0.0:
			result.append(str(resource_id))
	return result


## (0.5.24) The mines at a body.
static func mines_at(body_id: String) -> Array:
	var result: Array = []
	for facility in facilities_at(body_id):
		if str(facility["kind"]) == "mine":
			result.append(facility)
	return result


## (0.5.24) The resources the mines of a body can work on (those the body has), in the order of the resources.
static func minable_resources(body_id: String) -> Array:
	var result: Array = []
	for resource_id: String in resource_order:
		for type_id: String in facility_types:
			var type: Dictionary = facility_types[type_id]
			if str(type.get("kind", "")) == "mine" and (type.get("mine_resources", []) as Array).has(resource_id):
				var resource: Dictionary = bodies[body_id]["resources"].get(resource_id, {})
				if float(resource.get("availability", 0.0)) > 0.0:
					result.append(resource_id)
				break
	return result


## (0.5.24, Jon) The settings of a body for mining and production: the share of each resource in the mining {resource id: weight}, and the goals {resource id: kg} (0 = no goal).
static func body_settings(body_id: String) -> Dictionary:
	if not body_ops.has(body_id):
		body_ops[body_id] = {}
	var settings: Dictionary = body_ops[body_id]
	for key: String in ["share", "mine_goal", "prod_goal"]:
		if not settings.has(key):
			settings[key] = {}
	return settings


## (0.5.24) The weight of a resource in the mining split of a body. Until the player sets a split, the mines keep working on the resource they were set to.
static func mine_share(body_id: String, resource_id: String) -> float:
	var shares: Dictionary = body_settings(body_id)["share"]
	if not shares.is_empty():
		return float(shares.get(resource_id, 0.0))
	var count := 0.0
	for mine: Dictionary in mines_at(body_id):
		if str(mine.get("mine_resource", "")) == resource_id:
			count += 1.0
	return count


## (0.5.24) The goal of a body for a resource: kind "mine_goal" (the most of it to hold at the body) or "prod_goal" (the most of a product, "propellant" too). 0 = no goal.
static func goal_of(body_id: String, kind: String, resource_id: String) -> float:
	return float((body_settings(body_id)[kind] as Dictionary).get(resource_id, 0.0))


## (0.5.24) The kg of a resource that the facilities of a body hold (goods, and the propellant stock of the plants for "propellant").
static func body_stock_kg(body_id: String, resource_id: String) -> float:
	var total := 0.0
	for facility in facilities_at(body_id):
		total += float(facility_goods(facility).get(resource_id, 0.0))   # (0.5.26) propellant is a good of the depot too
		if resource_id == "propellant" and str(facility["kind"]) == "propellant_plant":
			total += float(facility["stock_kg"])
	return total


## (0.5.24) How much more of a resource may be made at a body before its goal is reached (INF without a goal).
static func goal_headroom_kg(body_id: String, kind: String, resource_id: String) -> float:
	var goal := goal_of(body_id, kind, resource_id)
	if goal <= 0.0:
		return INF
	return maxf(goal - body_stock_kg(body_id, resource_id), 0.0)


## (0.5.24) The share of the mining capacity of a body that goes to each resource now {resource id: 0 to 1}: the split, with the resources that have reached their goal left out (their share goes to the others).
static func mining_fractions(body_id: String) -> Dictionary:
	var weights: Dictionary = {}
	var total := 0.0
	for resource_id: String in minable_resources(body_id):
		if goal_headroom_kg(body_id, "mine_goal", resource_id) <= 0.0:
			continue
		var weight := mine_share(body_id, resource_id)
		if weight > 0.0:
			weights[resource_id] = weight
			total += weight
	var result: Dictionary = {}
	for resource_id: String in weights:
		result[resource_id] = float(weights[resource_id]) / total
	return result


## (0.5.24) What a mine mines per day {resource id: kg}: its share of each resource times the peak output of the recipe, the availability on the body, the conversion and the power share.
static func mine_output_by_resource(mine: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var body_id := str(mine["body"])
	var fractions := mining_fractions(body_id)
	var power := power_share(mine)
	for resource_id: String in fractions:
		var recipe_id := "mine_%s" % resource_id
		if not recipes.has(recipe_id):
			continue
		var recipe: Dictionary = recipes[recipe_id]
		var availability := float((bodies[body_id]["resources"].get(resource_id, {}) as Dictionary).get("availability", 0.0))
		result[resource_id] = float(fractions[resource_id]) * float(recipe["peak_output_kg_per_day"]) * availability * float(recipe["conversion"]) * power
	return result


## (0.5.24) Sets the mining split and the mining goals of a body from the Operations screen (shares: {resource id: weight}, goals: {resource id: kg}). Returns a message.
static func apply_mining_menu(body_id: String, shares: Dictionary, goals: Dictionary) -> String:
	var total := 0.0
	for resource_id: String in shares:
		total += maxf(float(shares[resource_id]), 0.0)
	if total <= 0.0:
		return "Give at least one resource a share."
	var settings := body_settings(body_id)
	var new_shares: Dictionary = {}
	for resource_id: String in shares:
		new_shares[resource_id] = maxf(float(shares[resource_id]), 0.0)
	settings["share"] = new_shares
	var new_goals: Dictionary = {}
	for resource_id: String in goals:
		new_goals[resource_id] = maxf(float(goals[resource_id]), 0.0)
	settings["mine_goal"] = new_goals
	GameSave.save()
	return "Mining split and goals set."


## (0.5.24) Sets the production goals of a body (goals: {product id: kg}; "propellant" for the plants). Returns a message.
static func apply_production_goals(body_id: String, goals: Dictionary) -> String:
	var settings := body_settings(body_id)
	var new_goals: Dictionary = {}
	for resource_id: String in goals:
		new_goals[resource_id] = maxf(float(goals[resource_id]), 0.0)
	settings["prod_goal"] = new_goals
	GameSave.save()
	return "Production goals set."


## (0.5.14) The total mass (kg) of the goods stored in a facility.
static func goods_total_kg(facility: Dictionary) -> float:
	var total := 0.0
	for resource_id: Variant in facility_goods(facility):
		total += float(facility_goods(facility)[resource_id])
	return total


## (0.5.14) The facilities that a landed ship can load goods from, free of charge: the mine first, then the cargo depot of the player.
static func load_sources() -> Array:
	var result: Array = []
	result.append_array(mines_here())   # (0.5.24) all the mines at the place
	result.append_array(processors_here())   # (0.5.22) a landed ship loads the output of a smelter or a factory
	var depot := cargo_facility()
	if not depot.is_empty() and (is_player_built(depot) or not facility_goods(depot).is_empty()):   # (0.5.15) also the warehouse of a shipyard that holds goods
		result.append(depot)
	return result


## (0.5.14) The kg of a resource that can be loaded from the mine and the depot at the ship's place.
static func loadable_kg(resource_id: String) -> float:
	var total := 0.0
	for source: Dictionary in load_sources():
		total += float(facility_goods(source).get(resource_id, 0.0))
	return total


## (0.5.24, Jon) The kg of a resource that can be loaded now when kg are asked for: the most that the mines and the depot hold, the free payload mass and the free hold volume allow (it is cut down to that, not refused).
static func loadable_now_kg(resource_id: String, kg: float) -> float:
	if not resource_types.has(resource_id) or kg <= 0.0:
		return 0.0
	var density := float(resource_types[resource_id]["density_kg_m3"])
	var amount := minf(kg, loadable_kg(resource_id))
	amount = minf(amount, maxf(ship_payload_kg - cargo_mass_kg(), 0.0))
	amount = minf(amount, maxf(hold_volume_m3() - cargo_volume_m3(), 0.0) * density)
	return maxf(amount, 0.0)


## Why no goods at all can be loaded from the depot at the ship's place now ("" if some can): a depot of the player, goods in stock, room for them on the ship. (0.5.24) Asking for more than there is, or room for, is no problem: the possible amount is loaded.
static func depot_load_problem(resource_id: String, kg: float) -> String:
	if not resource_types.has(resource_id) or kg <= 0.0:
		return "Nothing to load."
	if load_sources().is_empty():
		return "Goods are loaded from a cargo depot or a mine (a shipyard sells them)."
	if loadable_kg(resource_id) <= 0.0:
		return "There is no %s to load here." % str(resource_types[resource_id]["name"]).to_lower()
	if loadable_now_kg(resource_id, kg) <= 0.0:
		if ship_payload_kg - cargo_mass_kg() <= 1.0e-6:
			return "No payload capacity left (%s kg free)." % thousands(maxf(ship_payload_kg - cargo_mass_kg(), 0.0))
		return "No room left in the hold (%s m3 free)." % String.num(maxf(hold_volume_m3() - cargo_volume_m3(), 0.0), 1)
	return ""


## Loads kg of a resource from the mines, processors and depot at the ship's place onto the ship (no price). (0.5.24) Loads as much as is possible when the amount asked for is more. Returns a message.
static func load_from_depot(resource_id: String, kg: float) -> String:
	var problem := depot_load_problem(resource_id, kg)
	if problem != "":
		return problem
	var amount := loadable_now_kg(resource_id, kg)
	var names: PackedStringArray = []
	var still := amount
	for source: Dictionary in load_sources():   # (0.5.14) the mines first, then the processors and the depot
		if still <= 0.0:
			break
		var goods := facility_goods(source)
		var taken := minf(still, float(goods.get(resource_id, 0.0)))
		if taken <= 0.0:
			continue
		var left := float(goods[resource_id]) - taken
		if left <= 0.0001:
			goods.erase(resource_id)
		else:
			goods[resource_id] = left
		still -= taken
		names.append(str(source["name"]))
	cargo_stock[resource_id] = stock_of(resource_id) + (amount - still)
	GameSave.save()
	return "Loaded %s kg %s from %s." % [thousands(amount - still), str(resource_types[resource_id]["name"]).to_lower(), " and ".join(names)]


## Unloads kg of a resource from the ship at the ship's shipyard or cargo depot. A depot of the player stores it (no money); a shipyard that the player did not
## build takes it back at its price (nothing for goods that have no price yet). Returns a message.
static func unload_resource(resource_id: String, kg: float) -> String:
	var facility := cargo_facility()
	if facility.is_empty():
		return "Goods are unloaded at a shipyard or a cargo depot."
	var have := stock_of(resource_id)
	if not resource_types.has(resource_id) or have <= 0.0 or kg <= 0.0:
		return "Nothing to unload."
	var taken := minf(kg, have)
	if have - taken <= 0.0001:
		cargo_stock.erase(resource_id)
	else:
		cargo_stock[resource_id] = have - taken
	var type: Dictionary = resource_types[resource_id]
	var text := "%s kg %s" % [thousands(taken), str(type["name"]).to_lower()]
	var price: Variant = goods_price_here(resource_id)
	var value := taken * float(price) if price != null else 0.0
	if is_player_built(facility):
		var goods := facility_goods(facility)
		goods[resource_id] = float(goods.get(resource_id, 0.0)) + taken
		text = "Unloaded %s into %s." % [text, str(facility["name"])]
	elif value > 0.0:
		earn("goods", value, "%s unloaded at %s" % [text, str(facility["name"])])
		text = "Unloaded %s at %s: refund %s EUR." % [text, str(facility["name"]), thousands(value)]
	else:
		# (0.5.15, Jon) a shipyard keeps goods that have no price in a warehouse for the player (free to load again) until they can be sold (E8)
		var warehouse := facility_goods(facility)
		warehouse[resource_id] = float(warehouse.get(resource_id, 0.0)) + taken
		text = "Unloaded %s into the warehouse of %s (no price yet: it stays yours and can be loaded again)." % [text, str(facility["name"])]
	GameSave.save()
	return text


## (0.5.4, E5) The first propellant plant at the ship's place (an empty dictionary if there is none; one that holds propellant comes first).
static func plant_here() -> Dictionary:
	# (0.5.26, Jon) the propellant is kept in the depot of the body: this is the depot at the ship's place, if it has plants or propellant
	# (0.5.31) also a depot in orbit, and only a depot of the player (a shipyard sells and buys propellant, see propellant_place)
	var depot := propellant_place()
	if depot.is_empty() or not is_player_built(depot):
		return {}
	if not plants_here().is_empty() or float(facility_goods(depot).get("propellant", 0.0)) > 0.0:
		return depot
	return {}


## (0.5.31, Jon) Where the ship at its place can load and unload propellant like any other good: the cargo depot of the player there (on the ground or in orbit,
## as the ship is), else the shipyard (which sells it at its price and buys it back at the same price). {} when there is neither.
static func propellant_place() -> Dictionary:
	var body_id := ship_place()
	if body_id == "":
		return {}
	var yard := {}
	for facility in facilities_at(body_id):
		if is_ground_facility(facility) != on_ground_now():
			continue
		if str(facility["kind"]) == "depot":
			return facility
		if str(facility["kind"]) == "shipyard" and yard.is_empty():
			yard = facility
	return yard


## (0.5.24) All the propellant plants at the ship's place.
static func plants_here() -> Array:
	var result: Array = []
	var body_id := ship_place()
	if body_id == "":
		return result
	for facility in facilities_at(body_id):
		if str(facility["kind"]) == "propellant_plant" and is_ground_facility(facility) == on_ground_now():
			result.append(facility)
	return result


## (0.5.24) The propellant (kg) in the stock of all the plants at the ship's place.
static func plants_stock_here() -> float:
	var depot := plant_here()
	return float(facility_goods(depot).get("propellant", 0.0)) if not depot.is_empty() else 0.0


static func _tank_level() -> float:
	return ship_fuel_capacity_kg if ship_fuel_kg < 0.0 else ship_fuel_kg


## Moves up to kg of propellant from the depot at the ship's place into the tank. Returns the propellant moved (kg).
static func _plant_to_tank(kg: float) -> float:
	var depot := plant_here()
	if depot.is_empty():
		return 0.0
	var goods := facility_goods(depot)
	var moved := minf(kg, minf(float(goods.get("propellant", 0.0)), ship_fuel_capacity_kg - _tank_level()))
	if moved <= 0.0:
		return 0.0
	goods["propellant"] = float(goods.get("propellant", 0.0)) - moved
	ship_fuel_kg = _tank_level() + moved
	return moved


## Cargo screen: propellant from the depot into the tank. Returns a message.
static func load_propellant(kg: float) -> String:
	var place := propellant_place()
	if place.is_empty():
		return "Propellant is loaded at a cargo depot or a shipyard."
	if kg <= 0.0:
		return "Nothing to load."
	if not is_player_built(place):
		# (0.5.31, Jon) a shipyard sells propellant at its price, up to the free room in the tank and what the budget allows
		var price := propellant_price_here()
		var room := ship_fuel_capacity_kg - _tank_level()
		if price <= 0.0:
			return "%s does not sell propellant." % str(place["name"])
		if room <= 0.0:
			return "Nothing was loaded: the tank is full."
		var bought := minf(minf(kg, room), budget_eur / price)
		if bought <= 0.0:
			return "Nothing was loaded: the budget is used up."
		spend("propellant", bought * price, "%s kg of propellant at %s" % [thousands(bought), str(place["name"])])
		ship_fuel_kg = _tank_level() + bought
		GameSave.save()
		return "Bought %s kg propellant at %s for %s EUR." % [thousands(bought), str(place["name"]), thousands(bought * price)]
	var moved := _plant_to_tank(kg)
	if moved <= 0.0:
		return "Nothing was loaded: the depot has no propellant or the tank is full."
	GameSave.save()
	return "Loaded %s kg propellant from %s." % [thousands(moved), str(place["name"])]


## Operations screen: propellant from the tank into the depot of the body (no size limit). Returns a message.
static func unload_propellant(kg: float) -> String:
	var place := propellant_place()
	if place.is_empty():
		return "Propellant is unloaded at a cargo depot or a shipyard."
	var moved := minf(kg, _tank_level())
	if moved <= 0.0:
		return "Nothing was unloaded: the tank is empty."
	var text := ""
	if is_player_built(place):
		var goods := facility_goods(place)
		goods["propellant"] = float(goods.get("propellant", 0.0)) + moved
		text = "Unloaded %s kg propellant into %s." % [thousands(moved), str(place["name"])]
	else:
		# (0.5.31, Jon) a shipyard buys propellant back at its price, like the goods that have a price
		var price := propellant_price_here()
		if price <= 0.0:
			return "%s does not buy propellant." % str(place["name"])
		earn("propellant", moved * price, "%s kg of propellant sold at %s" % [thousands(moved), str(place["name"])])
		text = "Sold %s kg propellant at %s for %s EUR." % [thousands(moved), str(place["name"]), thousands(moved * price)]
	ship_fuel_kg = _tank_level() - moved
	ship_burned = true   # (the tanks are not filled up again when a design is changed)
	GameSave.save()
	return text


## (0.5.25, Jon) The ships that are at a body: landed on it or in orbit round it (not on the way). Each entry {index, name, landed}.
static func ships_at(body_id: String) -> Array:
	var out: Array = []
	for i in ships.size():
		var state: Dictionary = (ships[i] as Dictionary)["state"]
		if i != active_ship and bool(state["ship_lost"]):
			continue
		var place := ""
		var landed := false
		if i == active_ship:
			place = ship_place()
			landed = landed_on != ""
		else:
			var landed_id := str(state.get("landed_on", ""))
			if landed_id != "":
				place = landed_id
				landed = true
			else:
				var ship_legs: Array = state["legs"]
				var leg: Dictionary = ship_legs[_leg_index_in(ship_legs, time_jd)]
				if str(leg["kind"]) == "orbit":
					place = str(leg["parent"])
		if place == body_id:
			out.append({"index": i, "name": ship_name_at(i), "landed": landed})
	return out


## (0.5.4, E5) Goods of any ship (the working copy for the ship that is selected, the stored state for the others), and what its hold allows.
static func goods_of(index: int) -> Dictionary:
	if index == _cur_index():
		return cargo_stock
	var state := (ships[index] as Dictionary)["state"] as Dictionary
	if not state.has("cargo_stock"):
		state["cargo_stock"] = {}
	return state["cargo_stock"]


static func payload_of(index: int) -> float:
	if index == _cur_index():
		return ship_payload_kg
	return float((((ships[index] as Dictionary)["state"]) as Dictionary).get("ship_payload_kg", 0.0))


static func design_of(index: int) -> Dictionary:
	if index == _cur_index():
		return ship_design
	return (((ships[index] as Dictionary)["state"]) as Dictionary).get("design", {})


static func cargo_mass_of(index: int) -> float:
	if index == _cur_index():
		return cargo_mass_kg()
	var total := 0.0
	var kits: Array = (((ships[index] as Dictionary)["state"]) as Dictionary).get("cargo", [])
	for type_id in kits:
		total += float(facility_types[type_id]["kit"]["mass_kg"])
	var goods := goods_of(index)
	for resource_id: String in goods:
		total += float(goods[resource_id])
	return total


static func goods_volume_of(index: int) -> float:
	var total := 0.0
	var goods := goods_of(index)
	for resource_id: String in goods:
		if resource_types.has(resource_id):
			total += float(goods[resource_id]) / float(resource_types[resource_id]["density_kg_m3"])
	return total


static func hold_volume_of(index: int) -> float:
	return payload_of(index) / hold_density_of(design_of(index))


## Why goods cannot move from ship from_i to ship to_i now ("" if they can): the ships are docked directly, the goods are there, and there is room (payload mass and hold volume).
static func ship_transfer_problem(from_i: int, to_i: int, resource_id: String, kg: float) -> String:
	if not resource_types.has(resource_id) or kg <= 0.0:
		return "Nothing to move."
	if not docked_direct(from_i).has(to_i):
		return "The ships are not docked with each other."
	var have := float(goods_of(from_i).get(resource_id, 0.0))
	var resource_name := str(resource_types[resource_id]["name"]).to_lower()
	if have <= 0.0:
		return "%s has no %s." % [ship_name_at(from_i), resource_name]
	if kg > have + 1.0e-6:
		return "%s has only %s kg %s." % [ship_name_at(from_i), thousands(have), resource_name]
	var free_kg := payload_of(to_i) - cargo_mass_of(to_i)
	if kg > free_kg + 1.0e-6:
		return "%s has not enough payload capacity (%s kg free)." % [ship_name_at(to_i), thousands(maxf(free_kg, 0.0))]
	var density := float(resource_types[resource_id]["density_kg_m3"])
	if goods_volume_of(to_i) + kg / density > hold_volume_of(to_i) + 1.0e-6:
		return "%s has not enough room in the hold (%s m3 free)." % [ship_name_at(to_i), String.num(maxf(hold_volume_of(to_i) - goods_volume_of(to_i), 0.0), 1)]
	return ""


## Moves kg of a resource from ship from_i to the ship to_i that is docked with it (free, at once). Returns a message.
static func move_goods(from_i: int, to_i: int, resource_id: String, kg: float) -> String:
	var problem := ship_transfer_problem(from_i, to_i, resource_id, kg)
	if problem != "":
		return problem
	var source := goods_of(from_i)
	var left := float(source[resource_id]) - kg
	if left <= 0.0001:
		source.erase(resource_id)
	else:
		source[resource_id] = left
	var target := goods_of(to_i)
	target[resource_id] = float(target.get(resource_id, 0.0)) + kg
	GameSave.save()
	return "Moved %s kg %s from %s to %s." % [thousands(kg), str(resource_types[resource_id]["name"]).to_lower(), ship_name_at(from_i), ship_name_at(to_i)]


## The facility of a kind (for example "shipyard") at a body, or an empty dictionary.
static func facility_of_kind(body_id: String, kind: String) -> Dictionary:
	for facility in facilities_at(body_id):
		if facility["kind"] == kind:
			return facility
	return {}


## (0.5.7) A facility on the ground (a depot, a plant, a ground shipyard) or in orbit (an orbital shipyard). Older saved facilities without the field: only a shipyard is orbital.
static func is_ground_facility(facility: Dictionary) -> bool:
	return bool(facility.get("on_ground", str(facility["kind"]) != "shipyard"))


## (0.5.7) True while the selected ship stands on the ground of the body it is at (it has landed).
static func on_ground_now() -> bool:
	return landed_on != ""


## (0.5.7) The strict split: the facility of a kind where the ship is now. A landed ship only sees facilities on the ground, a ship in orbit only orbital ones.
static func facility_here(kind: String) -> Dictionary:
	var body_id := ship_place()
	if body_id == "":
		return {}
	for facility in facilities_at(body_id):
		if str(facility["kind"]) == kind and is_ground_facility(facility) == on_ground_now():
			return facility
	return {}


## (0.5.7) The launch to low Earth orbit per kg (prices.json): what a shipyard on the ground does not charge.
static func launch_eur_per_kg() -> float:
	return float(ShipCalc.load_prices()["launch_eur_per_kg"])


## (0.5.7) The price of a good at the shipyard where the ship is: the Earth price at an orbital shipyard, less the launch at a ground shipyard (null: not for sale).
static func goods_price_here(resource_id: String) -> Variant:
	var price: Variant = resource_types[resource_id].get("price_eur_per_kg")
	if price == null:
		return null
	var yard := facility_here("shipyard")
	if not yard.is_empty() and is_ground_facility(yard):
		return maxf(float(price) - launch_eur_per_kg(), 0.0)
	return price


## (0.5.7) The price of the propellant at the shipyard where the ship is (a shipyard can have its own price, else the one of settings.json).
static func propellant_price_here() -> float:
	var yard := facility_here("shipyard")
	if not yard.is_empty() and yard.has("propellant_price_eur_per_kg"):
		return float(yard["propellant_price_eur_per_kg"])
	return propellant_price_eur_per_kg


## (0.5.7) The price of a facility kit where the ship is: less the launch of its mass at a ground shipyard.
static func kit_cost_here(type_id: String) -> float:
	var kit: Dictionary = facility_types[type_id]["kit"]
	var cost := float(kit["cost_eur"])
	var yard := facility_here("shipyard")
	if not yard.is_empty() and is_ground_facility(yard):
		cost -= float(kit["mass_kg"]) * launch_eur_per_kg()
	return maxf(cost, 0.0)


# ---------------------------------------------------------------- the ship's place

## The leg the ship is parked on (an orbit around a body), or an empty dictionary during a transfer.
static func parked_leg() -> Dictionary:
	var leg: Dictionary = legs[leg_index_at(time_jd)]
	return leg if leg["kind"] == "orbit" else {}


## The body the ship is in orbit around, or "" while it is on a transfer.
static func ship_body() -> String:
	var leg := parked_leg()
	return "" if leg.is_empty() else str(leg["parent"])


## (0.5.15) The place of the ship for facilities, goods and resources: the body it stands on when it has landed (also a small moon that it cannot orbit), else the body it orbits.
static func ship_place() -> String:
	return landed_on if landed_on != "" else ship_body()


## (0.5.15) Small moons such as Phobos and Deimos have no orbit of their own to enter (the sphere of influence is smaller than the moon): a ship lands on one by a rendezvous
## when the ship is inside the viewing sphere of the moon (0.5.16, Jon): the distance up to which the moon is the ship's context (context_radius_km, the radius of the moon's view).
## The ship need not be in a circular orbit (it can pass in a fly-by): the delta-v of the landing includes the speed relative to the moon (moon_relative_speed_kms).
## Returns the moon's id, or "" when the ship is not inside such a sphere.
static func rendezvous_moon() -> String:
	var leg := parked_leg()
	if leg.is_empty() or landed_on != "" or Kepler.is_hyperbolic(leg["segment"]):
		return ""
	for kid: Variant in children.get(str(leg["parent"]), []):
		var moon: Dictionary = bodies[str(kid)]
		if not bool(moon.get("rendezvous_landing", false)) or (moon["orbit_segments"] as Array).is_empty():
			continue
		if ship_rel(str(kid), time_jd).length() <= context_radius_km(str(kid)):
			return str(kid)
	return ""


## (0.5.16) The speed of the ship relative to a moon of the body it orbits now (km/s): the delta-v that kills the relative velocity before the landing.
static func moon_relative_speed_kms(moon_id: String) -> float:
	var leg := parked_leg()
	if leg.is_empty():
		return 0.0
	var ship_v: Array = _segment_velocity(leg["segment"], time_jd, 0.001)
	var moon_v: Array = _segment_velocity(Kepler.segment_at(bodies[moon_id]["orbit_segments"], time_jd), time_jd, 0.001)
	return sqrt(pow(float(ship_v[0]) - float(moon_v[0]), 2.0) + pow(float(ship_v[1]) - float(moon_v[1]), 2.0))


## (0.5.15) The body a Land would land on: a small moon when the ship is inside its viewing sphere (0.5.16), else the body the ship orbits.
static func landing_target() -> String:
	var moon := rendezvous_moon()
	return moon if moon != "" else ship_body()


## True while the ship is on a transfer orbit between bodies.
static func ship_in_transit() -> bool:
	return legs[leg_index_at(time_jd)]["kind"] != "orbit"


## The mission planner is always offered (0.3.36): parked at any body, whatever the map is looking at, and in flight on every kind of leg.
static func planner_available(_focus_id: String) -> bool:
	return landed_on == ""   # (0.5.6) a landed ship has to lift off first


## Whether the Ship design item in the menu bar can be used: always (B-052, 0.2.20), the designer can be opened at any time. Whether the
## design can be CHANGED is design_lock_reason().
static func design_available(_focus_id: String) -> bool:
	return true


## Why the ship design is locked against changes (0.2.22, decided by Jon on 29 Nov), or "" when it can be changed: the ship has to be in
## orbit round a body with a shipyard, and neither under thrust or aerobraking (a burn, including the turn of the ship before it) nor
## committed to a launched plan that has not left yet. Not built yet: a ship that changes itself on board (materials, equipment and
## labour carried along) and the time a change needs; landing does not exist, a ship at a shipyard is in orbit round its body.
static func design_lock_reason() -> String:
	if legs.is_empty():
		return ""   # (no game running yet: the designer works on the saved design)
	var body := ship_body()
	if body == "":
		return "The ship is on its way between bodies. Its design can only be changed in orbit at a shipyard."
	if facility_here("shipyard").is_empty():
		return "There is no shipyard %s at %s. The design can only be changed at a shipyard where the ship is, in orbit or on the ground (or by a ship that carries what it needs to rebuild itself, which does not exist yet)." % ["on the ground" if on_ground_now() else "in orbit", str(bodies[body]["name"])]
	for window: Dictionary in manoeuvre_windows():
		if time_jd >= float(window["t0"]) - float(window["lead"]) and time_jd <= float(window["t1"]):
			return "The ship is under thrust or aerobraking now. The design cannot be changed during a burn."
	if not plan.is_empty() and bool(plan.get("committed", false)) and not bool(plan.get("departure_done", false)):
		return "A launched plan is waiting for its departure. Abort it to change the design."
	return ""


# ---------------------------------------------------------------- heat shield

## Heat load (MJ/m2) the shield can still take.
static func shield_left_mj_m2() -> float:
	return maxf(AeroBraking.shield_capacity_mj_m2(ship_shield_cm) - shield_used_mj_m2, 0.0)


static func shield_mass_kg() -> float:
	return AeroBraking.shield_mass_kg(ship_shield_cm, ship_shield_area_m2)


## Ship mass (kg) after the departure burn, for the aerobraking pass at arrival.
static func ship_mass_after_departure(dv_departure_kms: float) -> float:
	return dry_mass_kg() + fuel_for_dv(maxf(dv_left_kms() - dv_departure_kms, 0.0))


## Why the shield cannot be replaced now ("" if it can).
static func shield_replace_problem() -> String:
	if shield_used_mj_m2 <= 0.0:
		return "The shield is unused."
	if facility_here("shipyard").is_empty():
		return "Shields are replaced at a shipyard."
	if shield_mass_kg() * shield_cost_eur_per_kg > budget_eur:
		return "Not enough budget for a new shield."
	return ""


## Replaces the used heat shield at a shipyard. Returns a message.
static func replace_shield() -> String:
	var problem := shield_replace_problem()
	if problem != "":
		return problem
	var cost := shield_mass_kg() * shield_cost_eur_per_kg
	spend("shields", cost, "New heat shield at %s" % str(bodies[ship_body()]["name"]))
	shield_used_mj_m2 = 0.0
	return "New heat shield fitted for %s EUR." % thousands(cost)


# ---------------------------------------------------------------- refuelling and cargo

## Fills the ship's tanks from the propellant plant at the ship's location. Returns the propellant taken (kg).
static func refuel() -> float:
	return _plant_to_tank(INF)   # (0.5.4) the same rule as Load propellant on the Cargo screen


## Buys propellant at a shipyard until the tanks are full or the budget runs out. Returns the kg bought.
static func buy_propellant() -> float:
	var price := propellant_price_here()
	if facility_here("shipyard").is_empty() or price <= 0.0:
		return 0.0
	var amount := minf(ship_fuel_capacity_kg - ship_fuel_kg, budget_eur / price)
	if amount <= 0.0:
		return 0.0
	spend("propellant", amount * price, "%s kg of propellant at %s" % [thousands(amount), str(bodies[ship_body()]["name"])])
	ship_fuel_kg += amount
	return amount


## (0.4.29) The bodies that have a shipyard, in the order of the facilities: the places where a new ship can be built.
static func shipyard_bodies() -> Array:
	var result: Array = []
	for id: String in facilities:
		var facility: Dictionary = facilities[id]
		if str(facility["kind"]) == "shipyard" and not result.has(str(facility["body"])):
			result.append(str(facility["body"]))
	return result


## (0.5.7) The shipyards, as facility ids in the order of the facilities: the places where a new ship can be built (Earth (Surface), Earth (Orbit) ...).
static func shipyard_ids() -> Array:
	var result: Array = []
	for id: String in facilities:
		if str((facilities[id] as Dictionary)["kind"]) == "shipyard":
			result.append(id)
	return result


## (0.5.7) The name of a shipyard for the lists: the body and where the yard is, "Earth (Surface)" or "Earth (Orbit)".
static func yard_label(yard_id: String) -> String:
	var facility: Dictionary = facilities[yard_id]
	return "%s (%s)" % [str(bodies[str(facility["body"])]["name"]), "Surface" if is_ground_facility(facility) else "Orbit"]


## (0.5.7) The price of a new ship at a shipyard: the design price, without the launch to orbit at a shipyard on the ground.
static func ship_price_at_yard(yard_id: String, total_eur: float, launch_eur: float) -> float:
	if facilities.has(yard_id) and is_ground_facility(facilities[yard_id]):
		return maxf(total_eur - launch_eur, 0.0)
	return total_eur


## (0.4.29) The design of the screen "Build New Ship" (user://new_ship_design.json, saved by the ship design screen in that mode), or an empty dictionary
## when it is missing or incomplete.
static func new_ship_design() -> Dictionary:
	if not FileAccess.file_exists(NEW_DESIGN_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(NEW_DESIGN_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var design: Dictionary = parsed
	if not (design.has("total_dv_ms") and design.has("propellant_kg") and design.has("ve_eff_ms") and design.has("price_eur")):
		return {}
	return design


## (0.4.29) Why a ship cannot be built at a body now, or "" when it can: the body has to have a shipyard, the design of the new ship has to be saved
## (the ship design screen in the mode Build New Ship does that) and the budget has to cover its price.
static func buy_ship_problem(yard_id: String) -> String:
	if yard_id == "" or not facilities.has(yard_id) or str((facilities[yard_id] as Dictionary)["kind"]) != "shipyard":
		return "Ships are built at a shipyard. Choose a place that has one."
	var design := new_ship_design()
	if design.is_empty() or float(design["price_eur"]) <= 0.0:
		return "The price of the design is not known yet. Change a value of the design once."
	var price := ship_price_at_yard(yard_id, float(design["price_eur"]), float(design.get("launch_eur", 0.0)))
	if budget_eur < price:
		return "Not enough budget: a new ship costs %s EUR." % thousands(price)
	return ""


## The mass (kg) of the empty ship of a saved design (older designs only have the mass with the full payload).
static func _design_dry_kg(design: Dictionary) -> float:
	var payload := float(design.get("payload_kg", 0.0))
	return float(design.get("dry_empty_kg", maxf(float(design.get("dry_eff_kg", 100.0)) - payload, 100.0)))


## (0.4.29, economy step E3) Builds a new ship of the design of the screen Build New Ship at a shipyard (a body from shipyard_bodies). The ship is
## built at once, in a circular orbit round the body (at a different place on the orbit than the starting ships, which are at 0), with its own design (the
## saved design of the other ships does not change it) and EMPTY tanks: the propellant is bought separately at the shipyard. The price of the
## design is paid into the ledger (category "ships"). The selected ship stays selected. Returns a message.
static func buy_ship(yard_id: String) -> String:
	var problem := buy_ship_problem(yard_id)
	if problem != "":
		return problem
	var design := new_ship_design()
	var values := _design_values(design)
	if values.is_empty():
		return "The design of the new ship is not complete."
	var yard: Dictionary = facilities[yard_id]
	var body_id := str(yard["body"])
	var on_ground := is_ground_facility(yard)
	var price := ship_price_at_yard(yard_id, float(design["price_eur"]), float(design.get("launch_eur", 0.0)))
	var base := _capture_ship()
	var design_name := str(design.get("name", "Ship")).strip_edges()
	base["ship_name"] = _free_ship_name(design_name if design_name != "" else "Ship")
	var number := ships.size() + 1
	var state := _start_ship_state(base, body_id, number)
	state["ship_name"] = base["ship_name"]   # (the starting ships get a number; a new ship only when the name is taken, B-101)
	var body_data: Dictionary = bodies[body_id]
	var radius := float(body_data["radius_km"]) + float(body_data["default_orbit_altitude_km"])
	state["legs"] = [{"parent": body_id, "segment": TransferPlanner.circular_segment(radius, float(body_data["gm_km3_s2"]), time_jd, fmod(37.0 * float(number), 360.0)),
			"t_start": time_jd, "label": "Orbit around %s" % str(body_data["name"]), "kind": "orbit"}]
	for key: String in values:
		state[key] = values[key]
	state["design"] = design.duplicate(true)
	state["ship_fuel_kg"] = 0.0
	state["ship_burned"] = true   # (ship_burned false means "tanks full": they are not refilled for nothing when a design is changed)
	if on_ground:
		state["landed_on"] = body_id   # (0.5.7) a ship built at a shipyard on the ground stands on it
	ships.append({"state": state})
	spend("ships", price, "New ship %s at %s" % [str(state["ship_name"]), yard_label(yard_id)])
	switch_ship(ships.size() - 1)   # (0.4.30, Jon) the new ship is selected
	GameSave.save()
	return "Built a new ship, %s, at %s for %s EUR and selected it. It %s with empty tanks: buy propellant for it." % [
			ship_name, yard_label(yard_id), thousands(price), "stands on the ground" if on_ground else "is in orbit"]


## (0.4.30) The name with a number added only when a ship of that name exists ("Name", then "Name 2", "Name 3" ...).
static func _free_ship_name(wanted: String) -> String:
	var taken: Array = []
	for i in ships.size():
		taken.append(ship_name if i == active_ship else str(((ships[i] as Dictionary)["state"] as Dictionary)["ship_name"]))
	if not taken.has(wanted):
		return wanted
	var n := 2
	while taken.has("%s %d" % [wanted, n]):
		n += 1
	return "%s %d" % [wanted, n]


static func cargo_mass_kg() -> float:
	var total := 0.0
	for type_id in cargo:
		total += float(facility_types[type_id]["kit"]["mass_kg"])
	for resource_id: String in cargo_stock:
		total += float(cargo_stock[resource_id])   # (0.5.1) the goods count in every mass calculation (delta-v, burn time, turning)
	return total


## (0.5.1) The goods the ship carries: the mass of one resource and the volume of all of them (their density turns mass into volume).
static func stock_of(resource_id: String) -> float:
	return float(cargo_stock.get(resource_id, 0.0))


static func cargo_volume_m3() -> float:
	var total := 0.0
	for resource_id: String in cargo_stock:
		if resource_types.has(resource_id):
			total += float(cargo_stock[resource_id]) / float(resource_types[resource_id]["density_kg_m3"])
	return total


## (0.5.2, Jon) The density (kg/m3) that sets the cargo bay volume of a design: that of its "expected cargo" (a resource chosen on the ship design screen, only an
## example), or the reference density for a design without one (older ships).
static func hold_density_of(design: Dictionary) -> float:
	var id := str(design.get("expected_cargo", ""))
	if resource_types.has(id):
		return float(resource_types[id]["density_kg_m3"])
	return hold_reference_density_kg_m3


## The volume of the cargo hold of the selected ship: the payload over the density of the expected cargo of its design.
static func hold_volume_m3() -> float:
	return ship_payload_kg / hold_density_of(ship_design)


## The mass of the goods on board in each storage class: {class id: kg}.
static func stock_by_class() -> Dictionary:
	var result: Dictionary = {}
	for resource_id: String in cargo_stock:
		if resource_types.has(resource_id):
			var storage_class := str(resource_types[resource_id]["storage_class"])
			result[storage_class] = float(result.get(storage_class, 0.0)) + float(cargo_stock[resource_id])
	return result


static func _load_resources() -> void:
	resource_types = {}
	resource_order = []
	storage_class_names = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RESOURCES_PATH)) if FileAccess.file_exists(RESOURCES_PATH) else null
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Cannot read %s (on Android, add *.json to the export filter)." % RESOURCES_PATH)
		return
	hold_reference_density_kg_m3 = maxf(float((parsed as Dictionary).get("hold_reference_density_kg_m3", 500.0)), 1.0)
	for entry: Dictionary in (parsed as Dictionary)["resources"]:
		resource_types[str(entry["id"])] = entry
		resource_order.append(str(entry["id"]))
	for entry: Dictionary in (parsed as Dictionary).get("storage_classes", []):
		storage_class_names[str(entry["id"])] = str(entry["name"])


## Why goods cannot be bought now ("" if they can): at a shipyard, for sale, room in the hold (mass and volume) and the budget.
static func stock_buy_problem(resource_id: String, kg: float) -> String:
	if not resource_types.has(resource_id) or kg <= 0.0:
		return "Nothing to buy."
	if facility_here("shipyard").is_empty():
		return "Goods are loaded at a shipyard where the ship is (on the ground or in orbit)."
	var price: Variant = goods_price_here(resource_id)
	if price == null:
		return "%s is not sold at the shipyard: it comes from mines and factories." % str(resource_types[resource_id]["name"])
	if kg > ship_payload_kg - cargo_mass_kg() + 1.0e-6:
		return "Not enough payload capacity (%s kg free)." % thousands(maxf(ship_payload_kg - cargo_mass_kg(), 0.0))
	var density := float(resource_types[resource_id]["density_kg_m3"])
	if cargo_volume_m3() + kg / density > hold_volume_m3() + 1.0e-6:
		return "Not enough room in the hold (%s m3 free)." % String.num(maxf(hold_volume_m3() - cargo_volume_m3(), 0.0), 1)
	if kg * float(price) > budget_eur:
		return "Not enough budget."
	return ""


## Buys kg of a resource at the shipyard and loads it. Returns a message.
static func buy_resource(resource_id: String, kg: float) -> String:
	var problem := stock_buy_problem(resource_id, kg)
	if problem != "":
		return problem
	var type: Dictionary = resource_types[resource_id]
	var unit_price := float(goods_price_here(resource_id))
	spend("goods", kg * unit_price, "%s kg %s" % [thousands(kg), str(type["name"]).to_lower()])
	cargo_stock[resource_id] = stock_of(resource_id) + kg
	GameSave.save()
	return "Loaded %s kg %s for %s EUR." % [thousands(kg), str(type["name"]).to_lower(), thousands(kg * unit_price)]


## Throws kg of a resource off the ship (no money back: selling and unloading at a place come with the inventories of the next steps). Returns a message.
static func jettison_resource(resource_id: String, kg: float) -> String:
	var have := stock_of(resource_id)
	if not resource_types.has(resource_id) or have <= 0.0 or kg <= 0.0:
		return "Nothing to remove."
	var taken := minf(kg, have)
	if have - taken <= 0.0001:
		cargo_stock.erase(resource_id)
	else:
		cargo_stock[resource_id] = have - taken
	GameSave.save()
	return "Removed %s kg %s (no refund)." % [thousands(taken), str(resource_types[resource_id]["name"]).to_lower()]


## Facility types that have a kit, in file order.
static func kit_type_ids() -> Array:
	var result: Array = []
	for id in facility_types:
		if facility_types[id].has("kit"):
			result.append(id)
	return result


## Why a kit cannot be loaded now ("" if it can).
static func kit_load_problem(type_id: String) -> String:
	var kit: Dictionary = facility_types[type_id]["kit"]
	var from_depot := kits_in_depot_here().has(type_id)   # (0.5.21) a kit stored in the player's depot is loaded free of charge
	if facility_here("shipyard").is_empty() and not from_depot:
		return "Kits are bought at a shipyard where the ship is, or loaded from a cargo depot that holds one."
	if float(kit["mass_kg"]) > ship_payload_kg - cargo_mass_kg():
		return "Not enough payload capacity for the kit."
	if not from_depot and kit_cost_here(type_id) > budget_eur:
		return "Not enough budget for the kit."
	return ""


## (0.5.21) The kits stored in the cargo depot at the ship's place (type ids; a facility of an older save has none).
static func kits_in_depot_here() -> Array:
	var depot := cargo_facility()
	if depot.is_empty() or not is_player_built(depot):
		return []
	return (depot.get("kits", []) as Array)


## Loads a kit: bought at a shipyard, or taken free of charge from the cargo depot. Returns a message.
static func load_kit(type_id: String) -> String:
	var problem := kit_load_problem(type_id)
	if problem != "":
		return problem
	var name_text := str(facility_types[type_id]["name"])
	var stored := kits_in_depot_here()
	if stored.has(type_id):
		stored.erase(type_id)
		cargo.append(type_id)
		GameSave.save()
		return "Loaded: %s kit from %s." % [name_text, str(cargo_facility()["name"])]
	spend("kits", kit_cost_here(type_id), "%s kit" % name_text)
	cargo.append(type_id)
	return "Loaded: %s kit." % name_text


## (0.5.21) Why a kit on board cannot be offloaded here ("" if it can).
static func kit_offload_problem(type_id: String) -> String:
	if not cargo.has(type_id):
		return "That kit is not on board."
	if cargo_facility().is_empty():
		return "Kits are offloaded at a shipyard or a cargo depot."
	return ""


## (0.5.21) Offloads a kit: at a shipyard it is refunded at the price a kit costs there, at a cargo depot it is stored (and can be loaded again free of charge). Returns a message.
static func offload_kit(type_id: String) -> String:
	var problem := kit_offload_problem(type_id)
	if problem != "":
		return problem
	var facility := cargo_facility()
	var name_text := str(facility_types[type_id]["name"])
	cargo.erase(type_id)
	if is_player_built(facility):
		if not facility.has("kits"):
			facility["kits"] = []
		(facility["kits"] as Array).append(type_id)
		GameSave.save()
		return "Offloaded: %s kit into %s." % [name_text, str(facility["name"])]
	var refund := kit_cost_here(type_id)
	earn("kits", refund, "%s kit offloaded at %s" % [name_text, str(facility["name"])])
	GameSave.save()
	return "Offloaded: %s kit at %s, refund %s EUR." % [name_text, str(facility["name"]), thousands(refund)]


## The type of the first kit on board that can be deployed at the ship's body now ("" if none): the
## resource it works on must be available there, and the body must not have that facility yet.
static func deployable_type() -> String:
	var body_id := ship_place()
	if body_id == "" or not on_ground_now():
		return ""   # (0.5.7) a kit is deployed only after a landing
	for type_id in cargo:
		var type: Dictionary = facility_types[type_id]
		if kit_site_problem(type_id, body_id) != "":   # (0.5.24) a type that allows several per body can be built again
			continue
		if type.has("resource"):
			var resource: Dictionary = bodies[body_id]["resources"].get(type["resource"], {})
			if float(resource.get("availability", 0.0)) <= 0.0:
				continue
		if type.has("mine_resources"):   # (0.5.14) a mine needs at least one of its resources on the body
			var any_here := false
			for resource_id: Variant in type["mine_resources"]:
				if float((bodies[body_id]["resources"].get(str(resource_id), {}) as Dictionary).get("availability", 0.0)) > 0.0:
					any_here = true
			if not any_here:
				continue
		return type_id
	return ""


## Deploys the first deployable kit at the ship's body. Returns a message.
static func deploy_kit() -> String:
	var type_id := deployable_type()
	if type_id == "":
		return "Nothing to deploy here."
	cargo.erase(type_id)
	var facility := create_facility(type_id, ship_place())
	GameSave.save()
	return "Built: %s." % facility["name"]


## (0.5.24) Why a kit cannot be deployed at a body ("" if it can): a type without "several_per_body" only once per body; a type that works on a resource needs it on the body.
static func kit_site_problem(type_id: String, body_id: String) -> String:
	var type: Dictionary = facility_types[type_id]
	if not bool(type.get("several_per_body", false)) and facilities.has("%s_%s" % [type_id, body_id]):
		return "There is a %s here already." % str(type["name"]).to_lower()
	if type.has("resource"):
		var resource: Dictionary = bodies[body_id]["resources"].get(type["resource"], {})
		if float(resource.get("availability", 0.0)) <= 0.0:
			return "This body has no %s." % str(type["resource"])
	if type.has("mine_resources"):
		var any_here := false
		for resource_id: Variant in type["mine_resources"]:
			if float((bodies[body_id]["resources"].get(str(resource_id), {}) as Dictionary).get("availability", 0.0)) > 0.0:
				any_here = true
		if not any_here:
			return "This body has nothing to mine."
	return ""


## (0.5.24) The cargo depot on the ground at a body (the player's own; an empty dictionary if there is none): it stores the kits and goods of Operations.
static func ground_depot_at(body_id: String) -> Dictionary:
	for facility in facilities_at(body_id):
		if str(facility["kind"]) == "depot" and is_ground_facility(facility):
			return facility
	return {}


## ---------------------------------------------------------------- cargo routes (0.5.27)
## A cargo route is a saved job: kg of a good (a resource or propellant) from one place to another. A place is a body and a level: the "ground" (the depot),
## "orbit" (the orbital shipyard or depot) or, for the destination only, "ship" (a ship in orbit round the body, docked with the ship that runs the route).
## The player runs the route step by step with the selected ship: where the ship is at the start it loads, where it is at the destination it unloads or hands over.
## Cargo from the surface to a ship in orbit: a ship on the ground loads, lifts off (the propellant it costs is the normal one), docks with the ship in orbit and hands the cargo over.

## The places that a route can start from or go to: [{body, level, label}]. Start places have a depot or shipyard; "ship" places are only for destinations.
static func route_places(as_destination: bool) -> Array:
	var result: Array = []
	for body_id: String in bodies:
		var has_ground := false
		var has_orbit := false
		for facility in facilities_at(body_id):
			var kind := str(facility["kind"])
			if kind != "depot" and kind != "shipyard":
				continue
			if is_ground_facility(facility):
				has_ground = true
			else:
				has_orbit = true
		var body_name := str(bodies[body_id]["name"])
		if has_ground:
			result.append({"body": body_id, "level": "ground", "label": "%s, ground depot" % body_name})
		if has_orbit:
			result.append({"body": body_id, "level": "orbit", "label": "%s, orbit" % body_name})
		if as_destination and (has_ground or has_orbit):
			result.append({"body": body_id, "level": "ship", "label": "%s, ship in orbit" % body_name})
	return result


static func _route_place_text(body_id: String, level: String) -> String:
	var body_name := str(bodies[body_id]["name"]) if bodies.has(body_id) else body_id
	return "%s, %s" % [body_name, {"ground": "ground depot", "orbit": "orbit", "ship": "ship in orbit"}.get(level, level)]


static func _route_good_name(resource_id: String) -> String:
	return "propellant" if resource_id == "propellant" else str(resource_types[resource_id]["name"]).to_lower()


## One line for a route.
static func route_text(route: Dictionary) -> String:
	var end_text := _route_place_text(str(route["to_body"]), str(route["to_level"]))
	if str(route.get("to_ship", "")) != "":
		end_text += " (%s)" % str(route["to_ship"])
	return "%s kg %s: %s to %s" % [thousands(float(route["kg"])), _route_good_name(str(route["resource"])), _route_place_text(str(route["from_body"]), str(route["from_level"])), end_text]


## (0.5.32, Jon) Repeat options of a route (they are kept apart from the mission settings): {"mode": "once" | "count" | "quantity" | "stock" | "forever", "n": trips, "kg": kg in all, "stock": kg to keep}; {} = once.
const REPEAT_MODES: Array = ["once", "count", "quantity", "stock", "forever"]


static func route_repeat(route: Dictionary) -> Dictionary:
	return route.get("repeat", {}) as Dictionary


static func route_repeat_mode(route: Dictionary) -> String:
	var mode := str(route_repeat(route).get("mode", "once"))
	return mode if REPEAT_MODES.has(mode) else "once"


static func set_route_repeat(index: int, repeat: Dictionary) -> void:
	if index < 0 or index >= routes.size():
		return
	if repeat.is_empty() or str(repeat.get("mode", "once")) == "once":
		(routes[index] as Dictionary).erase("repeat")
	else:
		(routes[index] as Dictionary)["repeat"] = repeat
	GameSave.save()


## One line about the repeat options ("" for a route that runs once).
static func route_repeat_text(route: Dictionary) -> String:
	var repeat := route_repeat(route)
	match route_repeat_mode(route):
		"count":
			return "%d times" % maxi(int(repeat.get("n", 1)), 1)
		"quantity":
			return "until %s kg have been delivered" % thousands(float(repeat.get("kg", 0.0)))
		"stock":
			return "keeps at least %s kg in stock at the destination" % thousands(float(repeat.get("stock", 0.0)))
		"forever":
			return "for ever"
	return ""


## The cargo depot of the player at the destination of a route (ground or orbit), {} if there is none (or the end is a ship).
static func route_dest_depot(route: Dictionary) -> Dictionary:
	var level := str(route["to_level"])
	if level == "ship":
		return {}
	for facility in facilities_at(str(route["to_body"])):
		if str(facility["kind"]) == "depot" and is_player_built(facility) and is_ground_facility(facility) == (level == "ground"):
			return facility
	return {}


## "" when the repeat options of the route can run, else why not.
static func route_repeat_problem(route: Dictionary) -> String:
	match route_repeat_mode(route):
		"stock":
			if str(route["to_level"]) == "ship":
				return "Keeping a minimum stock does not work for a ship in orbit: pick a depot as the destination."
			if route_dest_depot(route).is_empty():
				return "Keeping a minimum stock needs a cargo depot of yours at the destination."
		"quantity":
			if float(route_repeat(route).get("kg", 0.0)) <= 0.0:
				return "Enter how many kg the route has to deliver in all."
	return ""


## The kg of the good at the destination depot of a route (for the minimum stock).
static func route_dest_stock(route: Dictionary) -> float:
	var depot := route_dest_depot(route)
	if depot.is_empty():
		return 0.0
	return float(facility_goods(depot).get(str(route["resource"]), 0.0))


## The kg that the next trip carries: the route's amount, less for the last trip of a run "until a quantity has been delivered".
static func route_trip_kg(route: Dictionary, job: Dictionary) -> float:
	var kg := float(route["kg"])
	if route_repeat_mode(route) == "quantity":
		kg = minf(kg, maxf(float(route_repeat(route).get("kg", 0.0)) - float(job.get("kg_done", 0.0)), 0.0))
	return kg


## After a delivery: does the run go on with another trip? (the numbers of the job are up to date)
static func route_repeat_again(route: Dictionary, job: Dictionary) -> bool:
	var repeat := route_repeat(route)
	match route_repeat_mode(route):
		"count":
			return int(job.get("trips", 0)) < maxi(int(repeat.get("n", 1)), 1)
		"quantity":
			return float(job.get("kg_done", 0.0)) < float(repeat.get("kg", 0.0)) - 0.001
		"stock", "forever":
			return true
	return false


## "" when the next trip can start now; else why the ship waits (keeping a minimum stock at the destination).
static func route_wait_text(route: Dictionary) -> String:
	if route_repeat_mode(route) != "stock":
		return ""
	var have := route_dest_stock(route)
	var wanted := float(route_repeat(route).get("stock", 0.0))
	if have + 0.001 >= wanted:
		return "Waiting: the stock of %s at %s is %s kg (at least %s kg are kept)." % [_route_good_name(str(route["resource"])), _route_place_text(str(route["to_body"]), str(route["to_level"])), thousands(have), thousands(wanted)]
	return ""


## How far the run is ("" for a route that runs once).
static func route_progress_text(route: Dictionary, job: Dictionary) -> String:
	var trips := int(job.get("trips", 0))
	var repeat := route_repeat(route)
	match route_repeat_mode(route):
		"count":
			return "%d of %d trips done" % [trips, maxi(int(repeat.get("n", 1)), 1)]
		"quantity":
			return "%s of %s kg delivered in %d trips" % [thousands(float(job.get("kg_done", 0.0))), thousands(float(repeat.get("kg", 0.0))), trips]
		"stock", "forever":
			return "%d trips done, %s kg delivered" % [trips, thousands(float(job.get("kg_done", 0.0)))]
	return ""


## What the running route says about itself: the step and how far the run is.
static func route_job_text() -> String:
	if route_job.is_empty():
		return ""
	var text := str(route_job.get("note", ""))
	var index := int(route_job["route"])
	if index >= 0 and index < routes.size():
		var progress := route_progress_text(routes[index], route_job)
		if progress != "":
			text += " (%s)" % progress
	return text


## (0.5.32) The route with the kg of the trip that runs now (a run "until a quantity has been delivered" carries less on its last trip).
static func route_effective(index: int) -> Dictionary:
	var route: Dictionary = (routes[index] as Dictionary).duplicate()
	if not route_job.is_empty() and int(route_job["route"]) == index and route_job.has("trip_kg"):
		route["kg"] = float(route_job["trip_kg"])
	return route


## (0.5.32, Jon) "" when the tank of the ship can be filled up where it is (the depot has the propellant, or the shipyard sells it and the budget pays), else why not.
static func refuel_problem() -> String:
	var room := ship_fuel_capacity_kg - _tank_level()
	if room <= 0.5:
		return ""
	var place := propellant_place()
	if place.is_empty():
		return "there is no cargo depot or shipyard here to refuel at"
	if not is_player_built(place):
		var price := propellant_price_here()
		if price <= 0.0:
			return "%s does not sell propellant" % str(place["name"])
		if budget_eur < room * price:
			return "the budget (%s EUR) does not pay for %s kg of propellant at %s EUR/kg" % [thousands(budget_eur), thousands(room), thousands(price)]
		return ""
	var stock := float(facility_goods(place).get("propellant", 0.0))
	if stock + 0.001 < room:
		return "%s has %s kg of propellant, the tank needs %s kg" % [str(place["name"]), thousands(stock), thousands(room)]
	return ""


## (0.5.32, Jon) A ship that lands in a route run gets a new heat shield (a cheat until shields are made). Returns the text to add to the message ("" if it was not worn).
static func replace_heat_shield() -> String:
	if shield_used_mj_m2 <= 0.0:
		return ""
	shield_used_mj_m2 = 0.0
	return " The heat shield was replaced."


## Saves a new route. Returns a message.
static func add_route(resource_id: String, kg: float, from_body: String, from_level: String, to_body: String, to_level: String, to_ship := "") -> String:
	if resource_id != "propellant" and not resource_types.has(resource_id):
		return "Pick a good."
	if kg <= 0.0:
		return "Enter how many kg the route carries."
	if from_body == "" or to_body == "" or (from_body == to_body and from_level == to_level):
		return "The route destination must be different from the origin."
	if to_level == "ship" and to_ship == "":
		return "Pick the ship in orbit that receives the goods."
	var entry := {"resource": resource_id, "kg": kg, "from_body": from_body, "from_level": from_level, "to_body": to_body, "to_level": to_level}
	if to_level == "ship":
		entry["to_ship"] = to_ship   # (0.5.31) the ship that the route docks with
	routes.append(entry)
	GameSave.save()
	return "Route saved: %s." % route_text(routes[routes.size() - 1])


static func delete_route(index: int) -> void:
	if index >= 0 and index < routes.size():
		if not route_job.is_empty():
			if int(route_job["route"]) == index:
				route_job = {}
			elif int(route_job["route"]) > index:
				route_job["route"] = int(route_job["route"]) - 1
		routes.remove_at(index)
		GameSave.save()


## Is the selected ship at this place? A landed ship is at a "ground" place, a ship in orbit at an "orbit" place.
static func _ship_at_place(body_id: String, level: String) -> bool:
	if ship_place() != body_id or ship_lost:
		return false
	return on_ground_now() if level == "ground" else (not on_ground_now() and (level == "orbit" or level == "ship"))


## The ship in orbit round a body that the selected ship is docked with (-1 if none).
static func _route_partner(body_id: String, wanted := -1) -> int:
	for index: int in docked_direct(active_ship):
		if wanted >= 0 and index != wanted:
			continue   # (0.5.31) the route names the ship that receives the goods
		for entry: Dictionary in ships_at(body_id):
			if int(entry["index"]) == index and not bool(entry["landed"]):
				return index
	return -1


## (0.5.31) The index of the ship that a route delivers to (by its name), or -1 (no name: any ship docked there is taken).
static func route_ship_index(route: Dictionary) -> int:
	var ship_title := str(route.get("to_ship", ""))
	if ship_title == "":
		return -1
	for i in ships.size():
		if ship_name_at(i) == ship_title:
			return i
	return -2   # named, but no such ship any more


## (0.5.31, Jon) What a route run is set to do in the mission planner: {"rp": km, "ra": km, "slider": 0..1 or -1, "aero": "auto" | "off"}; {} = the default plan.
static func route_settings(route: Dictionary) -> Dictionary:
	return route.get("settings", {}) as Dictionary


static func set_route_settings(index: int, settings: Dictionary) -> void:
	if index < 0 or index >= routes.size():
		return
	if settings.is_empty():
		(routes[index] as Dictionary).erase("settings")
	else:
		(routes[index] as Dictionary)["settings"] = settings
	GameSave.save()


## What the next step of a route is for the selected ship: {"kind": "load" | "unload" | "hand_over" | "none", "text": what the button says or why there is nothing to do}.
static func route_step(route: Dictionary) -> Dictionary:
	var resource_id := str(route["resource"])
	var good := _route_good_name(resource_id)
	var kg := float(route["kg"])
	var to_level := str(route["to_level"])
	var at_start := _ship_at_place(str(route["from_body"]), str(route["from_level"]))
	var to_ship_partner := _route_partner(str(route["to_body"]), route_ship_index(route)) if to_level == "ship" and _ship_at_place(str(route["to_body"]), "ship") else -1
	var at_end := (to_ship_partner >= 0) if to_level == "ship" else _ship_at_place(str(route["to_body"]), to_level)
	var carried := _tank_level() if resource_id == "propellant" else stock_of(resource_id)
	if at_end and carried > 0.0 and not at_start:
		if to_level == "ship":
			return {"kind": "hand_over", "text": "Hand over %s to %s" % [good, ship_name_at(to_ship_partner)]}
		return {"kind": "unload", "text": "Unload %s here" % good}
	if at_start:
		var need := kg if resource_id == "propellant" else maxf(kg - stock_of(resource_id), 0.0)
		if need <= 0.0:
			return {"kind": "none", "text": "Loaded: fly to %s" % _route_place_text(str(route["to_body"]), to_level)}
		return {"kind": "load", "text": "Load %s kg %s here" % [thousands(need), good]}
	if to_level == "ship" and _ship_at_place(str(route["to_body"]), "ship"):
		return {"kind": "none", "text": "Dock with a ship in orbit round %s" % str(bodies[str(route["to_body"])]["name"])}
	if carried > 0.0:
		return {"kind": "none", "text": "Fly to %s" % _route_place_text(str(route["to_body"]), to_level)}
	return {"kind": "none", "text": "Go to %s" % _route_place_text(str(route["from_body"]), str(route["from_level"]))}


## (0.5.28, Jon) "" when the selected ship can start running route `index` automatically, else why not.
static func route_auto_problem(index: int) -> String:
	if index < 0 or index >= routes.size():
		return "There is no such route."
	var route: Dictionary = routes[index]
	if not route_job.is_empty():
		return "Another route is running: stop it first."
	if str(route["to_level"]) == "ship":
		var receiver := route_ship_index(route)
		if receiver == -2:
			return "The receiving ship (%s) is not in the game any more." % str(route.get("to_ship", ""))
		if receiver == active_ship:
			return "The ship cannot deliver to itself."
		if receiver >= 0:
			var target_problem := ship_target_problem(receiver, str(route["to_body"]))   # (0.5.32, B-122) the rule of the planner
			if target_problem != "":
				return "%s %s." % [str(route["to_ship"]), target_problem]
		else:
			return "Pick the receiving ship again: delete the route and add it with a ship."
	var repeat_problem := route_repeat_problem(route)   # (0.5.32)
	if repeat_problem != "":
		return repeat_problem
	if ship_lost:
		return "The ship is lost."
	if not docked_direct(active_ship).is_empty():
		return "Undock the ship first."
	if ship_in_transit() or not saved_plan.is_empty() or (not plan.is_empty() and bool(plan["committed"])):
		return "The ship is flying a mission: let it finish first."
	if not _ship_at_place(str(route["from_body"]), str(route["from_level"])):
		return "The ship has to be at %s to start." % _route_place_text(str(route["from_body"]), str(route["from_level"]))
	return ""


## Starts route `index` with the selected ship. The orbit map runs the steps (load, lift off, default plan, launch, land, unload) as time goes on. Returns a message.
static func start_route_job(index: int) -> String:
	var problem := route_auto_problem(index)
	if problem != "":
		return problem
	route_job = {"route": index, "ship": active_ship, "checked": false, "dry": "", "loaded": false, "planning": false, "note": "Checking that the ship can do the whole route.",
			"begun": false, "trips": 0, "kg_done": 0.0, "back": false, "refuel": false, "moved": false}   # (0.5.32) the repeat cycle
	GameSave.save()
	return "Route started: %s. The orbit map carries it out as time runs." % route_text(routes[index])


static func stop_route_job(reason: String) -> void:
	if route_job.is_empty():
		return
	route_job = {}
	message = reason
	route_notice = reason
	GameSave.save()


## Does the next step of a route for the selected ship. Returns a message.
static func run_route_step(index: int) -> String:
	if index < 0 or index >= routes.size():
		return "There is no such route."
	var route: Dictionary = route_effective(index)   # (0.5.32) the kg of this trip
	var step := route_step(route)
	var resource_id := str(route["resource"])
	var kg := float(route["kg"])
	match str(step["kind"]):
		"load":
			if resource_id == "propellant":
				return load_propellant(kg)
			return load_from_depot(resource_id, maxf(kg - stock_of(resource_id), 0.0))
		"unload":
			if resource_id == "propellant":
				return unload_propellant(minf(kg, _tank_level()))
			return unload_resource(resource_id, minf(kg, stock_of(resource_id)))
		"hand_over":
			var partner := _route_partner(str(route["to_body"]), route_ship_index(route))
			if partner < 0:
				return "No ship is docked here." if route_ship_index(route) < 0 else "%s is not docked with this ship." % str(route["to_ship"])
			if resource_id == "propellant":
				var room := fuel_capacity_of(partner) - fuel_of(partner)
				var amount := minf(minf(kg, _tank_level()), room)
				if amount <= 0.0:
					return "Nothing was handed over: the tank is empty or the other tank is full."
				transfer_propellant(active_ship, partner, _tank_level() - amount)
				return "Handed %s kg propellant to %s." % [thousands(amount), ship_name_at(partner)]
			return move_goods(active_ship, partner, resource_id, minf(kg, stock_of(resource_id)))
	return str(step["text"])


## (0.5.24, Jon) The kits stored in the depot at a body (type ids).
static func depot_kits_at(body_id: String) -> Array:
	var depot := ground_depot_at(body_id)
	return (depot.get("kits", []) as Array) if not depot.is_empty() else []


## (0.5.24) Deploys a kit from the depot of a body at that body, with no ship needed (Operations screen). Returns a message.
static func deploy_kit_from_depot(type_id: String, body_id: String) -> String:
	var depot := ground_depot_at(body_id)
	if depot.is_empty():
		return "A cargo depot on the ground holds the kits."
	if not depot_kits_at(body_id).has(type_id):
		return "That kit is not in the depot."
	var problem := kit_site_problem(type_id, body_id)
	if problem != "":
		return problem
	(depot["kits"] as Array).erase(type_id)
	var facility := create_facility(type_id, body_id)
	GameSave.save()
	return "Built: %s." % facility["name"]


## (0.5.24) Why a facility cannot be packed up into a kit ("" if it can): only types with a kit, with a cargo depot at the body that takes the kit and the goods, and no propellant left in a plant.
static func undeploy_problem(facility: Dictionary) -> String:
	var type_id := str(facility.get("type", ""))
	if not facility_types.has(type_id) or not (facility_types[type_id] as Dictionary).has("kit"):
		return "This facility cannot be packed up."
	if ground_depot_at(str(facility["body"])).is_empty():
		return "A cargo depot on the ground takes the kit and the goods."
	return ""   # (0.5.26) facilities keep no stock of their own: everything is already in the depot


## (0.5.24, Jon) Packs a facility up into its kit: the kit and all the goods in it go into the depot of the body. Returns a message.
static func undeploy_facility(facility_id: String) -> String:
	if not facilities.has(facility_id):
		return "There is no such facility."
	var facility: Dictionary = facilities[facility_id]
	var problem := undeploy_problem(facility)
	if problem != "":
		return problem
	var depot := ground_depot_at(str(facility["body"]))
	var depot_goods := facility_goods(depot)
	for stock: Dictionary in [facility_goods(facility), (facility["feed"] as Dictionary) if facility.has("feed") else {}]:
		for resource_id: String in stock:
			depot_goods[resource_id] = float(depot_goods.get(resource_id, 0.0)) + float(stock[resource_id])
	if not depot.has("kits"):
		depot["kits"] = []
	(depot["kits"] as Array).append(str(facility["type"]))
	facilities.erase(facility_id)
	GameSave.save()
	return "Packed up %s: the kit and its goods are in %s." % [str(facility["name"]), str(depot["name"])]


# ---------------------------------------------------------------- positions on rails

## The direction a ship orbits a body in when it follows the body's rotation: 1 counter-clockwise, -1 clockwise. That is the
## cheapest direction (for landing and taking off), so it is the default of the target orbit. A body can say otherwise in
## its data with "rotation_direction": -1 (a retrograde spinner); all the bodies so far spin counter-clockwise.
static func natural_orbit_dir(body_id: String) -> int:
	return -1 if int(bodies[body_id].get("rotation_direction", 1)) < 0 else 1


## Position (km) of a body relative to its parent.
static func body_rel(id: String, jd: float) -> Vector2:
	var segments: Array = bodies[id]["orbit_segments"]
	if segments.is_empty():
		return Vector2.ZERO
	return Kepler.position_at(Kepler.segment_at(segments, jd), jd)


## Position (km) of a body relative to the Sun.
static func body_abs(id: String, jd: float) -> Vector2:
	var total := Vector2.ZERO
	var current: Variant = id
	while current != null:
		total += body_rel(str(current), jd)
		current = bodies[str(current)]["parent"]
	return total


## The position of body to_id relative to body from_id (km), summed along the path through their common
## ancestor so that nearby bodies give small numbers (no precision lost to the Sun-centred coordinates).
static func body_rel_to(from_id: String, to_id: String, jd: float) -> Vector2:
	var from_chain: Array = _ancestors(from_id)
	var to_chain: Array = _ancestors(to_id)
	var common := ""
	for id in to_chain:
		if from_chain.has(id):
			common = str(id)
			break
	# Summed and subtracted as 64-bit floats; Vector2 (32-bit) only for the result (see B-014).
	var from_pos := [0.0, 0.0]
	for id in from_chain:
		if str(id) == common:
			break
		from_pos = _add_xy(from_pos, _body_rel_xy(str(id), jd), 1.0)
	var to_pos := [0.0, 0.0]
	for id in to_chain:
		if str(id) == common:
			break
		to_pos = _add_xy(to_pos, _body_rel_xy(str(id), jd), 1.0)
	return Vector2(to_pos[0] - from_pos[0], to_pos[1] - from_pos[1])


## Position of a body relative to its parent as 64-bit floats [x, y].
static func _body_rel_xy(id: String, jd: float) -> Array:
	var segments: Array = bodies[id]["orbit_segments"]
	if segments.is_empty():
		return [0.0, 0.0]
	return Kepler.position_xy(Kepler.segment_at(segments, jd), jd)


## a + factor * b for [x, y] pairs of 64-bit floats.
static func _add_xy(a: Array, b: Array, factor: float) -> Array:
	return [float(a[0]) + factor * float(b[0]), float(a[1]) + factor * float(b[1])]


## The body and the bodies it orbits, from the body up to the root.
static func _ancestors(id: String) -> Array:
	var chain: Array = []
	var current: Variant = id
	while current != null:
		chain.append(str(current))
		current = bodies[str(current)]["parent"]
	return chain


static func leg_index_at(jd: float) -> int:
	return _leg_index_in(legs, jd)


## (0.4.1) The index of the leg of a list of legs (of any ship) that is flown at jd.
static func _leg_index_in(leg_list: Array, jd: float) -> int:
	var chosen := 0
	for i in leg_list.size():
		if float((leg_list[i] as Dictionary)["t_start"]) <= jd:
			chosen = i
	return chosen


## Position (km) of the ship relative to the body frame_id. Vector2 holds 32-bit numbers, so subtracting
## two positions measured from the Sun (about 2e8 km) would lose several km of precision. Instead the
## ship's position around its body is added up the chain of parent bodies until it reaches the frame
## body; only when the frame is not an ancestor does it fall back to the difference of Sun positions.
## Near the start and the end of a transfer the position is shifted so that the path joins the orbit it
## leaves and the orbit it enters without a jump (see transfer_leg_for_plan).
static func ship_rel(frame_id: String, jd: float) -> Vector2:
	return leg_rel_with_offsets(legs[leg_index_at(jd)], frame_id, jd)


static func _leg_rel(leg: Dictionary, frame_id: String, jd: float) -> Vector2:
	# All sums and differences are done in 64-bit floats; only the result becomes a Vector2 (B-014: with
	# 32-bit numbers the position relative to Ceres was rounded to steps of about 32 km).
	var total: Array = Kepler.position_xy(leg["segment"], jd)
	var current := str(leg["parent"])
	# The frame is a body inside the leg's own system (for example a moon of the planet the ship orbits):
	# subtract the body's position around that planet, which keeps the full precision.
	var down: Array = [0.0, 0.0]
	var walker := frame_id
	while walker != current:
		var up: Variant = bodies[walker]["parent"]
		if up == null:
			break
		down = _add_xy(down, _body_rel_xy(walker, jd), 1.0)
		walker = str(up)
	if walker == current:
		return Vector2(float(total[0]) - float(down[0]), float(total[1]) - float(down[1]))
	while current != frame_id:
		var parent_id: Variant = bodies[current]["parent"]
		if parent_id == null:
			# The frame is not an ancestor: difference of the Sun positions of the leg's body and the frame.
			var leg_chain: Array = [0.0, 0.0]
			var walk: Variant = str(leg["parent"])
			while walk != null:
				leg_chain = _add_xy(leg_chain, _body_rel_xy(str(walk), jd), 1.0)
				walk = bodies[str(walk)]["parent"]
			var frame_chain: Array = [0.0, 0.0]
			walk = frame_id
			while walk != null:
				frame_chain = _add_xy(frame_chain, _body_rel_xy(str(walk), jd), 1.0)
				walk = bodies[str(walk)]["parent"]
			return Vector2(float(leg_chain[0]) + float(total[0]) - float(frame_chain[0]),
					float(leg_chain[1]) + float(total[1]) - float(frame_chain[1]))
		total = _add_xy(total, _body_rel_xy(current, jd), 1.0)
		current = str(parent_id)
	return Vector2(float(total[0]), float(total[1]))


## The position of a transfer leg relative to a body, with the jump at its start and end blended out (the orbit changes of a ship
## parked at a body: from_offset / to_offset, see transfer_leg_for_plan). (0.3.44) The hyperbolas and moon escapes of the old planner
## are gone: the legs of the solvers start and end on the state of the ship.
static func leg_rel_with_offsets(leg: Dictionary, frame_id: String, jd: float) -> Vector2:
	var base := _leg_rel(leg, frame_id, jd)
	if leg["kind"] != "transfer":
		return base
	var total := base
	if str(leg.get("from_body", "")) == frame_id and leg.has("from_offset"):
		total += _faded(leg["from_offset"], base - (leg["from_ref"] as Vector2))
	if str(leg.get("to_body", "")) == frame_id and leg.has("to_offset"):
		total += _faded(leg["to_offset"], base - (leg["to_ref"] as Vector2))
		if leg.has("to_mirror"):   # B-015: mirrored about the capture axis so that the approach sweeps counter-clockwise
			total = _mirrored(leg, total)
	return total


## The approach course of a leg in the view of its target, mirrored about the capture axis when the leg has to_mirror (B-015).
static func _mirrored(leg: Dictionary, position: Vector2) -> Vector2:
	if not leg.has("to_mirror"):
		return position
	var axis := float(leg["to_mirror"])
	return (position.rotated(-axis) * Vector2(1.0, -1.0)).rotated(axis)


## offset * a factor that is 1 at the point of the jump and falls to 0 once the path has moved a few times
## the size of the jump away from it.
static func _faded(offset: Vector2, moved: Vector2) -> Vector2:
	var length := offset.length()
	if length < 1.0:
		return Vector2.ZERO
	var factor := clampf(1.0 - moved.length() / (ROUTE_FADE_LENGTHS * length), 0.0, 1.0)
	return offset * factor * factor


## The transfer leg of a plan: the first leg of its flight. (Until 0.3.54 the plans of the old solver switched from the orbit round the origin
## to the transfer orbit at one point and held the jump in from_offset / to_offset, which leg_rel_with_offsets blended out.)
static func transfer_leg_for_plan(a_plan: Dictionary, _parked: Dictionary) -> Dictionary:
	# (0.3.55) Every plan has its flight in legs now (flight_legs), also an orbit change and a rendezvous: the first leg of the flight, as it is
	# (the burn is made on the state of the ship, so nothing has to be blended; the later legs of the flight are plan["mid_legs"]).
	var first: Dictionary = (a_plan["flight_legs"] as Array)[0]
	return {"parent": first["parent"], "segment": first["segment"], "t_start": a_plan["t_dep"], "label": first["label"], "kind": "transfer"}


## The transfer leg to draw for a plan: the real one once it is launched, otherwise a fresh one.
static func plan_transfer_leg(a_plan: Dictionary) -> Dictionary:
	if a_plan.is_empty():
		return {}
	if a_plan["committed"]:
		for leg in legs:
			if leg["kind"] == "transfer" and absf(float(leg["t_start"]) - float(a_plan["t_dep"])) < 1.0e-9:
				return leg
		return {}
	return transfer_leg_for_plan(a_plan, parked_leg())


## Gives the legs of a launched plan the time their changes of orbit take: the burn time of the burn, or the
## time of one pass through the atmosphere. During that time the displayed orbit morphs from the old orbit
## to the new one (see morph_at).
static func set_morph_times(a_plan: Dictionary, transfer_leg: Dictionary) -> void:
	transfer_leg["morph_days"] = burn_days(float(a_plan["dv_departure"]))
	var orbit_change := bool(a_plan.get("orbit_change", false))   # (0.3.61) the burns of an orbit change show the real orbit through the burn point (morph_at)
	if orbit_change:
		transfer_leg["burn_morph"] = true
	var aero: Dictionary = a_plan.get("aero", {})
	var aero_used: bool = aero.get("enabled", false) and str(aero.get("outcome", "ok")) == "ok"
	if str(a_plan.get("outcome", "ok")) == "flyby" and aero.get("enabled", false):
		# The pass of a fly-by: the heat glow, the plasma and the turn tail first belong to the transfer leg (no capture leg).
		transfer_leg["flyby_t"] = float(a_plan["t_arr"])
		transfer_leg["flyby_days"] = maxf(float(aero.get("pass_days", 0.0)), 60.0 / 86400.0)
		transfer_leg["flyby_heat"] = heat_effect_strength(float(aero.get("peak_flux", 0.0)))
	var captures: Array = a_plan.get("capture_legs", [])
	for i in captures.size():
		var capture_leg: Dictionary = captures[i]
		if orbit_change:
			capture_leg["burn_morph"] = true
		capture_leg["is_pass"] = aero_used and i < int(aero["n"])
		capture_leg["heat_peak"] = heat_effect_strength(float(aero.get("peak_flux", 0.0))) if capture_leg["is_pass"] else 0.0
		if aero_used and i < int(aero["n"]):
			capture_leg["morph_days"] = float(aero.get("pass_days", 0.0))
		else:
			# The burns after the passes (or the whole capture): the axis turn is its own burn (its own leg), the rest is
			# what remains of the delta-v.
			var total := float(aero.get("final_dv", 0.0)) if aero_used else float(a_plan["dv_arrival"])
			var turn_dv := AeroBraking.axis_turn_dv(a_plan)
			capture_leg["morph_days"] = burn_days(turn_dv if capture_leg.get("axis_turn", false) else maxf(total - turn_dv, 0.0))


## The start of the next morph (before jd_end), or -1.
static func _next_morph_window(jd_end: float) -> Dictionary:
	var best := {}
	for window: Dictionary in manoeuvre_windows():
		var t_turn := float(window["t0"]) - float(window["lead"])   # where the turn begins
		if t_turn > time_jd and t_turn <= jd_end and (best.is_empty() or t_turn < float(best["t_turn"])):
			best = window.duplicate()
			best["t_turn"] = t_turn
	return best


## Strength (0 to 1) of the heating effect for a heat flux in MW/m2: logarithmic between the two thresholds.
static func heat_effect_strength(flux_mw_m2: float) -> float:
	if flux_mw_m2 <= heat_effect_min_mw_m2:
		return 0.0
	return clampf(log(flux_mw_m2 / heat_effect_min_mw_m2) / log(heat_effect_max_mw_m2 / heat_effect_min_mw_m2), 0.0, 1.0)


## The heating effect now (0 to 1): during an aerobraking pass it rises and falls over the pass (the morph window
## of the pass leg), peaking at the strength of the pass's peak heat flux.
static func heat_at(jd: float) -> float:
	for i in range(1, legs.size()):
		var leg: Dictionary = legs[i]
		if leg.has("flyby_t"):
			var fly_span := float(leg["flyby_days"])
			var fly_t0 := float(leg["flyby_t"]) - 0.5 * fly_span
			if jd >= fly_t0 and jd <= fly_t0 + fly_span:
				var fly_bell := sin(PI * (jd - fly_t0) / fly_span)
				return float(leg["flyby_heat"]) * fly_bell * fly_bell
		var span := float(leg.get("morph_days", 0.0))
		if span <= 0.0 or not bool(leg.get("is_pass", false)):
			continue
		var t0 := float(leg["t_start"]) - 0.5 * span
		if jd >= t0 and jd <= t0 + span:
			var bell := sin(PI * (jd - t0) / span)
			return float(leg.get("heat_peak", 0.0)) * bell * bell
	return _decay_glow_at(jd)


## (0.3.83) The heating effect of the passes of a decaying orbit (a closed orbit that dips into the atmosphere): each step of the decay has the strength
## of its peak flux ("glow") and rises and falls over the pass like the passes of a plan. A step of several passes is drawn for the first and the last of
## them (the ones between are skipped by the decay).
static func _decay_glow_at(jd: float) -> float:
	for leg: Dictionary in legs:
		if not leg.has("decay"):
			continue
		for step: Dictionary in (leg["decay"] as Dictionary)["steps"]:
			var span := float(step.get("span", 0.0))
			var glow := float(step.get("glow", 0.0))
			if span <= 0.0 or glow <= 0.0:
				continue
			for centre in [float(step["t_entry"]) + 0.5 * span, float(step["t"])]:
				var t0: float = float(centre) - 0.5 * span
				if jd >= t0 and jd <= t0 + span:
					var bell := sin(PI * (jd - t0) / span)
					return glow * bell * bell
	return 0.0


## How fast the ship turns (degrees per game second): the heavier the ship, the slower (inertia, and the loads
## of turning a big craft). Logarithmic between a light and a heavy mass.
static func rotation_rate_deg_s() -> float:
	var mass := maxf(dry_mass_kg() + maxf(ship_fuel_kg, 0.0), 1.0)
	var w := clampf(log(mass / rotation_light_mass_kg) / log(rotation_heavy_mass_kg / rotation_light_mass_kg), 0.0, 1.0)
	return rotation_max_deg_s * pow(rotation_min_deg_s / rotation_max_deg_s, w)


## Time (days) the ship needs to turn half a turn.
static func half_turn_days() -> float:
	return 180.0 / rotation_rate_deg_s() / 86400.0


## (0.4.20) The same for a craft of the given mass (kg): for the ships that fly docked together (their combined mass).
static func half_turn_days_for_mass(mass_kg: float) -> float:
	var w := clampf(log(maxf(mass_kg, 1.0) / rotation_light_mass_kg) / log(rotation_heavy_mass_kg / rotation_light_mass_kg), 0.0, 1.0)
	return 180.0 / (rotation_max_deg_s * pow(rotation_min_deg_s / rotation_max_deg_s, w)) / 86400.0


## (0.4.20) The last moment at which a rescue burn could still start before the target ship's first pass through the atmosphere after time t: the entry of
## that pass, less the time the two ships need to turn together (their combined mass, the propellant they have now) and the burn margin. INF when the
## target has no pass left after t.
static func rescue_deadline(target_id: String, t: float) -> float:
	if not is_ship_target(target_id):
		return INF
	for step: Dictionary in bodies[target_id].get("decay_steps", []):
		if float(step.get("t_entry", -1.0)) > t:
			var mass := 2.0 * dry_mass_kg() + fuel_of(_cur_index()) + fuel_of(ship_target_index(target_id))
			return float(step["t_entry"]) - half_turn_days_for_mass(mass) - BURN_MARGIN_S / 86400.0
	return INF


## Does the burn that starts leg i speed the ship up (prograde)? Found from the velocity just before and after.
static func _burn_is_prograde(i: int) -> bool:
	var leg: Dictionary = legs[i]
	if leg.has("prograde"):
		return bool(leg["prograde"])
	var before_leg: Dictionary = legs[i - 1]
	var t0 := float(leg["t_start"])
	# The velocity is measured relative to the lower of the two bodies: arriving at a moon, relative to the moon (in
	# the frame of its planet the ship may overtake or trail the moon and the sign of the capture burn would be wrong).
	var frame := str(before_leg["parent"])
	if _ancestors(str(leg["parent"])).has(frame):
		frame = str(leg["parent"])
	var dt := 30.0 / 86400.0
	var before := leg_rel_with_offsets(before_leg, frame, t0) - leg_rel_with_offsets(before_leg, frame, t0 - dt)
	var after := leg_rel_with_offsets(leg, frame, t0 + dt) - leg_rel_with_offsets(leg, frame, t0)
	var change := after - before
	var result := change.dot(before) >= 0.0
	# B-047: the ship points along the thrust (the velocity change), so after the burn it is tail first if that points against
	# the new velocity. Normally the same as during the burn; after a turn-round (the velocity reverses) it is the opposite.
	leg["after_tail"] = change.dot(after) < 0.0
	leg["prograde"] = result
	return result


## Is the ship tail first (against its direction of flight) right after the burn that starts leg i?
static func _burn_after_tail(i: int) -> bool:
	_burn_is_prograde(i)   # (works it out and keeps it)
	return bool(legs[i]["after_tail"])


## The direction (angle on the screen, radians) in which the ship has to point for the axis-turning burn that starts
## leg i: along the change of velocity at the point where the two orbits cross (the thrust points along the nose).
static func _burn_heading(i: int) -> float:
	var leg: Dictionary = legs[i]
	if leg.has("burn_heading"):
		return float(leg["burn_heading"])
	var t := float(leg["t_start"])
	var h := 0.001   # days
	var old_segment: Dictionary = legs[i - 1]["segment"]
	var new_segment: Dictionary = leg["segment"]
	var v_old := Kepler.position_at(old_segment, t + h) - Kepler.position_at(old_segment, t - h)
	var v_new := Kepler.position_at(new_segment, t + h) - Kepler.position_at(new_segment, t - h)
	var dv := v_new - v_old
	var angle := Vector2(dv.x, -dv.y).angle() if dv.length_squared() > 0.0 else 0.0
	leg["burn_heading"] = angle
	return angle


## (0.3.91) The time an orbit leg ends for the windows of its decay: the start of the next leg's manoeuvre (half its morph time before it), or without end.
static func _leg_end(i: int, turn: float) -> float:
	if i + 1 >= legs.size():
		return INF
	var next: Dictionary = legs[i + 1]
	return float(next["t_start"]) - 0.5 * float(next.get("morph_days", 0.0)) - turn


## The burns and aerobraking passes of the ship in time order, with the attitude each one needs and when the
## ship has to start turning for it: {t0, t1, tail_first, is_pass, from_retro (the attitude before: 0 nose first,
## 1 tail first), lead (days the turn takes: 0 if the ship already points the right way)}. The ship keeps the
## attitude of its last burn or pass until the next one needs another, and then turns by the half turn.
static func manoeuvre_windows() -> Array:
	var result: Array = []
	var turn := half_turn_days()
	var previous := _decay_windows(legs[0], 0.0, turn, result, _leg_end(0, turn))   # (0.3.75) a parked orbit that decays is the first leg
	for i in range(1, legs.size()):
		var leg: Dictionary = legs[i]
		var span := float(leg.get("morph_days", 0.0))
		if span > 0.0:
			var is_pass := bool(leg.get("is_pass", false))
			if bool(leg.get("axis_turn", false)) and str(legs[i - 1]["parent"]) == str(leg["parent"]):
				# The radial burn that turns the axis: the ship points along the velocity change, fixed in space, for the
				# whole burn. It turns to that heading before the burn and back to its course after it.
				var fixed_t0 := float(leg["t_start"]) - 0.5 * span
				result.append({"t0": fixed_t0, "t1": fixed_t0 + span, "tail_first": previous > 0.5, "is_pass": false, "label": str(leg["label"]),
						"from_retro": previous, "lead": turn, "fixed": true, "fixed_angle": _burn_heading(i), "leg": i})
				continue
			var tail_first := is_pass or not _burn_is_prograde(i)
			var wanted := 1.0 if tail_first else 0.0
			var after := 1.0 if (is_pass or _burn_after_tail(i)) else 0.0   # (differs from wanted after a turn-round)
			var t0 := float(leg["t_start"]) - 0.5 * span
			result.append({"t0": t0, "t1": t0 + span, "tail_first": tail_first, "is_pass": is_pass, "label": str(leg["label"]),
					"from_retro": previous, "lead": turn if wanted != previous else 0.0,
					"after_retro": after, "t_mid": float(leg["t_start"]), "leg": i})
			previous = after
		previous = _decay_windows(leg, previous, turn, result, _leg_end(i, turn))
		if leg.has("flyby_t"):
			var fly_span := float(leg["flyby_days"])
			var fly_t0 := float(leg["flyby_t"]) - 0.5 * fly_span
			result.append({"t0": fly_t0, "t1": fly_t0 + fly_span, "tail_first": true, "is_pass": true,
				"label": str(leg["flyby_label"]) if leg.has("flyby_label") else "Fly-by of " + str(leg["label"]).trim_prefix("Transfer orbit to "),
					"from_retro": previous, "lead": turn if previous != 1.0 else 0.0})
			previous = 1.0
	return result


## The attitude of the ship at a time: {"retro": 0 to 1, "burn": 0 none / 1 prograde burn / -1 retrograde burn}.
## retro is how far the ship has turned from flying nose first to flying tail first (the engine and the heat shield
## are at the tail). Only a function of time, so it is right at every warp.
static func attitude_at(jd: float) -> Dictionary:
	var retro := 0.0
	var burn := 0
	var fixed := 0.0          # 0 to 1: how far the ship has turned from its course to the fixed heading of an axis-turning burn
	var fixed_angle := 0.0
	var flips := 0            # turn-round burns passed so far (the velocity reversed at the middle of each): the view needs them
	var windows := manoeuvre_windows()
	for window: Dictionary in windows:
		var wanted := 1.0 if bool(window["tail_first"]) else 0.0
		var from_retro := float(window["from_retro"])
		var t0 := float(window["t0"])
		var lead := float(window["lead"])
		if jd < t0 - lead:
			retro = from_retro
			break
		if bool(window.get("fixed", false)):
			retro = from_retro
			fixed_angle = float(window["fixed_angle"])
			# (the turn itself, at the turning rate, is done by the view: this is the heading the ship wants)
			if jd <= float(window["t1"]):
				fixed = 1.0
				if jd >= t0:
					burn = 2
				break
			fixed = 0.0
			continue
		fixed = 0.0
		if jd < t0:
			retro = lerpf(from_retro, wanted, smoothstep(t0 - lead, t0, jd))
			break
		retro = wanted
		var after_retro := float(window.get("after_retro", wanted))
		if after_retro != wanted and jd >= float(window["t_mid"]):
			retro = after_retro   # B-047: a turn-round: from the middle of the burn the velocity points the other way
			flips += 1
		if not bool(window["is_pass"]) and jd <= float(window["t1"]):
			burn = -1 if wanted > 0.5 else 1
	return {"retro": retro, "burn": burn, "fixed": fixed, "fixed_angle": fixed_angle, "flips": flips}

## Radius (km) of the sphere of influence of a body (Laplace). Bodies where this is smaller than the body itself
## (tiny moons) have none: 0.
static func soi_radius_km(id: String) -> float:
	var parent: Variant = bodies[id]["parent"]
	if parent == null:
		return INF
	var segment: Dictionary = bodies[id]["orbit_segments"][0]
	var soi := float(segment["semi_major_axis_km"]) * pow(float(bodies[id]["gm_km3_s2"]) / float(bodies[str(parent)]["gm_km3_s2"]), 0.4)
	return soi if soi > float(bodies[id]["radius_km"]) else 0.0




## The orbit during the radial burn that turns the axis (w from 0 to 1): the ship stays at the point P where the
## two orbits cross, and its velocity changes from the old one to the new one (only the radial part changes), so
## every orbit in between is the one through P with that velocity. The orbit turns about P and shrinks and grows
## again a little on the way (a stretch), instead of morphing from one orbit to the other. {} if it cannot be made.
static func _axis_turn_orbit(old_segment: Dictionary, new_segment: Dictionary, t_burn: float, w: float) -> Dictionary:
	var h := 0.001   # days
	var a := float(new_segment["semi_major_axis_km"])
	var n_rad_s := deg_to_rad(float(new_segment["mean_motion_deg_per_day"])) / 86400.0
	var mu := n_rad_s * n_rad_s * a * a * a
	var p := Kepler.position_at(new_segment, t_burn)
	var v_old := (Kepler.position_at(old_segment, t_burn + h) - Kepler.position_at(old_segment, t_burn - h)) / (2.0 * h * 86400.0)
	var v_new := (Kepler.position_at(new_segment, t_burn + h) - Kepler.position_at(new_segment, t_burn - h)) / (2.0 * h * 86400.0)
	return state_segment(mu, p, v_old.lerp(v_new, clampf(w, 0.0, 1.0)), t_burn)


## The orbit during a burn between two orbits of the same body of which one may be open: the position is that of the
## burn (the same on both orbits), the velocity goes from the old one to the new one (w from 0 to 1). {} if it cannot
## be made. 64-bit Arrays, like the rest of the new trajectory code.
static func _burn_state_orbit(old_segment: Dictionary, new_segment: Dictionary, parent_id: String, t_burn: float, jd: float, w: float) -> Dictionary:
	var state := _burn_state(old_segment, new_segment, parent_id, t_burn, jd, w)
	if state.is_empty():
		return {}
	return Trajectory.segment_from_state(state)


## The state (frame, t, r, v; 64-bit Arrays) of the ship at jd during a burn between two orbits of the same body: its real
## position (on the old orbit before the burn point, on the new one after it) and the velocity of that orbit plus the part of
## the burn's delta-v done so far (w of it). {} if it cannot be made.
static func _burn_state(old_segment: Dictionary, new_segment: Dictionary, parent_id: String, t_burn: float, jd: float, w: float) -> Dictionary:
	var h := 1.0 / 65536.0   # 2^-16 d = 1.3 s, an exact offset of a Julian Date (0.3.12)
	var v_old_b := _segment_velocity(old_segment, t_burn, h)
	var v_new_b := _segment_velocity(new_segment, t_burn, h)
	var dv: Array = [float(v_new_b[0]) - float(v_old_b[0]), float(v_new_b[1]) - float(v_old_b[1])]
	var k := clampf(w, 0.0, 1.0)
	var r: Array
	var v: Array
	# (0.3.8) The push keeps its direction relative to the orbit (as the ship's attitude does), not in space: the burn's
	# delta-v is turned with the direction of the ship's velocity on its orbit.
	if jd <= t_burn:
		r = Kepler.position_xy(old_segment, jd)
		var vo := _segment_velocity(old_segment, jd, h)
		var turn := atan2(float(vo[1]), float(vo[0])) - atan2(float(v_old_b[1]), float(v_old_b[0]))
		var dv_t: Array = [dv[0] * cos(turn) - dv[1] * sin(turn), dv[0] * sin(turn) + dv[1] * cos(turn)]
		v = [float(vo[0]) + dv_t[0] * k, float(vo[1]) + dv_t[1] * k]
	else:
		r = Kepler.position_xy(new_segment, jd)
		var vn := _segment_velocity(new_segment, jd, h)
		var turn_n := atan2(float(vn[1]), float(vn[0])) - atan2(float(v_new_b[1]), float(v_new_b[0]))
		var dv_n: Array = [dv[0] * cos(turn_n) - dv[1] * sin(turn_n), dv[0] * sin(turn_n) + dv[1] * cos(turn_n)]
		v = [float(vn[0]) - dv_n[0] * (1.0 - k), float(vn[1]) - dv_n[1] * (1.0 - k)]
	if absf(float(v[0])) + absf(float(v[1])) < 1.0e-9:
		return {}
	return {"frame": parent_id, "t": jd, "r": r, "v": v}


## (0.3.9) While a burn between a closed and an open orbit of the same body is going on (the new solver's escape and arrival
## hyperbolas), the state of the ship now, with the part of the burn done so far; {} at any other time. The new course (orange
## line) is flown from this state, a few times a second, instead of the green orbit being morphed.
static func burn_state_at(jd: float) -> Dictionary:
	for i in range(1, legs.size()):
		var leg: Dictionary = legs[i]
		var span := float(leg.get("morph_days", 0.0))
		if span <= 0.0:
			continue
		var t0 := float(leg["t_start"]) - 0.5 * span
		if jd < t0 or jd > t0 + span:
			continue
		var before: Dictionary = legs[i - 1]
		if str(before["parent"]) != str(leg["parent"]):
			continue
		if not (Kepler.is_hyperbolic(before["segment"]) or Kepler.is_hyperbolic(leg["segment"])):
			continue
		return _burn_state(before["segment"], leg["segment"], str(leg["parent"]), float(leg["t_start"]), jd, (jd - t0) / span)
	return {}


static func _segment_velocity(segment: Dictionary, jd: float, h: float) -> Array:
	var a: Array = Kepler.position_xy(segment, jd - h)
	var b: Array = Kepler.position_xy(segment, jd + h)
	return [(float(b[0]) - float(a[0])) / (2.0 * h * 86400.0), (float(b[1]) - float(a[1])) / (2.0 * h * 86400.0)]


static func morph_at(jd: float) -> Dictionary:
	for i in range(1, legs.size()):
		var leg: Dictionary = legs[i]
		var span := float(leg.get("morph_days", 0.0))
		if span <= 0.0:
			continue
		var t0 := float(leg["t_start"]) - 0.5 * span
		if jd < t0 or jd > t0 + span:
			continue
		var before: Dictionary = legs[i - 1]
		var new_segment: Dictionary = leg["segment"]
		var old_segment: Dictionary = before["segment"]
		if str(before["parent"]) == str(leg["parent"]) and (Kepler.is_hyperbolic(old_segment) or Kepler.is_hyperbolic(new_segment)):
			# (0.3.6) A burn between a closed orbit and an open one in the same space (the new solver's escape and arrival
			# hyperbolas): periapsis and apoapsis cannot be blended with an open orbit's, so the ship stays at the burn
			# point and the orbit through it with the changing velocity is shown. An open orbit is not drawn as a ring.
			var burning := _burn_state_orbit(old_segment, new_segment, str(leg["parent"]), float(leg["t_start"]), jd, (jd - t0) / span)
			if burning.is_empty():
				continue
			return {"parent": str(leg["parent"]), "segment": burning}
		if str(before["parent"]) != str(leg["parent"]):
			if leg["kind"] == "transfer":
				continue   # leaving for another body: the route is drawn instead
			# Insertion: the orbit shrinks from a very wide one with the same periapsis.
			var rp_new := float(new_segment["semi_major_axis_km"]) * (1.0 - float(new_segment["eccentricity"]))
			var wide := view_radius_km(str(leg["parent"]), jd) * 1.5
			old_segment = AeroBraking._ellipse(1.0, rp_new, maxf(wide, rp_new * 2.0), jd, float(new_segment["argument_of_periapsis_deg"]), 0.0, Kepler.direction(new_segment))
		var w := (jd - t0) / span
		if not bool(leg.get("is_pass", false)) and not leg.get("axis_turn", false) and str(before["parent"]) == str(leg["parent"]):
			# (0.3.61) A burn of an orbit change (closed to closed): the ship stays at the burn point and its velocity changes from the old one
			# to the new one, so the orbit shown is the real orbit through that point (periapsis and apoapsis move, the burn point stays on it),
			# not a blend of the two orbits (which turned the axis of the old orbit round to the new one).
			# (0.3.85) Every burn between two orbits of the same body is drawn so, not only those of an orbit change (before, the departure burn of a
			# transfer to a moon blended the apoapsis linearly, which showed an apoapsis far above the real one half way through the burn).
			# Not the passes of aerobraking (the drag, not a burn, changes the orbit then) and not the axis turn (its own picture below).
			var through := _burn_state_orbit(old_segment, new_segment, str(leg["parent"]), float(leg["t_start"]), jd, w)
			if not through.is_empty():
				return {"parent": str(leg["parent"]), "segment": through}
		if leg.get("axis_turn", false) and str(before["parent"]) == str(leg["parent"]):
			var turning := _axis_turn_orbit(old_segment, new_segment, float(leg["t_start"]), w)
			if not turning.is_empty():
				return {"parent": str(leg["parent"]), "segment": turning}
		var rp0 := float(old_segment["semi_major_axis_km"]) * (1.0 - float(old_segment["eccentricity"]))
		var ra0 := float(old_segment["semi_major_axis_km"]) * (1.0 + float(old_segment["eccentricity"]))
		var rp1 := float(new_segment["semi_major_axis_km"]) * (1.0 - float(new_segment["eccentricity"]))
		var ra1 := float(new_segment["semi_major_axis_km"]) * (1.0 + float(new_segment["eccentricity"]))
		var axis0 := float(old_segment["argument_of_periapsis_deg"])
		var axis1 := float(new_segment["argument_of_periapsis_deg"])
		if float(old_segment["eccentricity"]) < 0.002:
			axis0 = axis1   # a circular orbit has no axis: use the other one
		elif float(new_segment["eccentricity"]) < 0.002:
			axis1 = axis0
		var rp := lerpf(rp0, rp1, w)
		var ra := lerpf(ra0, ra1, w)
		var shown: Dictionary = new_segment.duplicate()
		shown["semi_major_axis_km"] = 0.5 * (rp + ra)
		shown["eccentricity"] = (ra - rp) / (ra + rp)
		shown["argument_of_periapsis_deg"] = axis0 + wrapf(axis1 - axis0, -180.0, 180.0) * w
		return {"parent": str(leg["parent"]), "segment": shown}
	return {}


# ---------------------------------------------------------------- views

## The distance that the view of a body is scaled to: the widest orbit of its children (or of the ship, if the
## body has no children), at least four body radii.
static func view_extent_km(frame_id: String, jd: float) -> float:
	var kid_ids: Array = children[frame_id]
	var extent := float(bodies[frame_id]["radius_km"]) * 4.0
	var tiny := tiny_moon_sphere_km(frame_id)   # (0.5.17) a small moon that ships rendezvous with and land on has a viewing sphere that reaches its neighbourhood in the orbit of the planet
	if tiny > 0.0:
		extent = maxf(extent, tiny * VIEW_FILL)
	var leg: Dictionary = legs[leg_index_at(jd)]
	if kid_ids.is_empty() and leg["parent"] == frame_id:
		extent = maxf(extent, float(leg["segment"]["semi_major_axis_km"]) * 1.5)
	for kid_id in kid_ids:
		var segment := Kepler.segment_at(bodies[kid_id]["orbit_segments"], jd)
		extent = maxf(extent, float(segment["semi_major_axis_km"]) * (1.0 + float(segment["eccentricity"])))
	# A ship that stays in orbit around the body keeps its whole orbit in the view (apoapsis + 10%), so it does not
	# get zoomed out to the next system when the orbit is wider than the moons, and the time flow does not drop every
	# time it passes the edge of the view. This goes for the orbit it is on and for the orbits it will be on (the
	# legs of a launched plan) and for the intended orbit of the plan in the planner. Not if the apoapsis is beyond
	# the highest orbit the body can have (then it is not staying in orbit).
	var limit := max_orbit_radius_km(frame_id)
	for index in range(leg_index_at(jd), legs.size()):
		var orbit_leg: Dictionary = legs[index]
		if orbit_leg["parent"] == frame_id and orbit_leg["kind"] != "transfer":
			var apoapsis := float(orbit_leg["segment"]["semi_major_axis_km"]) * (1.0 + float(orbit_leg["segment"]["eccentricity"]))
			if apoapsis <= limit:
				extent = maxf(extent, apoapsis * 1.1)
	if not plan.is_empty() and str(plan.get("target_id", "")) == frame_id and plan.has("ra_t"):
		if float(plan["ra_t"]) <= limit:
			extent = maxf(extent, float(plan["ra_t"]) * 1.1)
	return extent


## (0.5.17, Jon) The viewing sphere of a small moon with a rendezvous landing (Phobos, Deimos): TINY_MOON_SPHERE_SHARE of the radius of its orbit round the planet
## (about 470 km at Phobos, 1,170 km at Deimos). It is the radius up to which the moon is the ship's context (the view switches to the moon) and the range
## inside which Land lands on the moon. 0.0 for any other body.
const TINY_MOON_SPHERE_SHARE := 0.05
static func tiny_moon_sphere_km(id: String) -> float:
	if not bodies.has(id) or not bool(bodies[id].get("rendezvous_landing", false)):
		return 0.0
	var segments: Array = bodies[id]["orbit_segments"]
	if segments.is_empty():
		return 0.0
	return TINY_MOON_SPHERE_SHARE * float((segments[0] as Dictionary)["semi_major_axis_km"])


## The largest distance from the centre of a body that an orbit around it can reach: the edge of its sphere of
## influence; for tiny bodies without one, 100 body radii above the surface.
static func max_orbit_radius_km(id: String) -> float:
	var radius := float(bodies[id]["radius_km"])
	var soi := soi_radius_km(id)
	if is_inf(soi):
		return INF
	if soi < radius * TINY_SOI_RADII:
		return maxf(radius * 101.0, tiny_moon_sphere_km(id))   # (0.5.17)
	return maxf(soi, radius * 2.0)


## The highest altitude (km above the surface) that an orbit around a body can have: the edge of its sphere of
## influence. Tiny bodies (a sphere of influence smaller than TINY_SOI_RADII body radii, which is none or hardly
## more than the body itself, like Phobos and Deimos) keep a generous limit of 100 body radii.
static func max_orbit_altitude_km(id: String) -> float:
	var radius := float(bodies[id]["radius_km"])
	var soi := soi_radius_km(id)
	if is_inf(soi) or soi < radius * TINY_SOI_RADII:
		return radius * 100.0
	return maxf(soi - radius, radius)


## The distance from a body's centre that its view shows at the edge of a portrait screen.
static func view_radius_km(frame_id: String, jd: float) -> float:
	return view_extent_km(frame_id, jd) / VIEW_FILL


## The distance from the centre of a body up to which it is the ship's context: the distance its view shows at the
## edge of a portrait screen (view_radius_km, which contains the orbits of its moons and of the ship), but not
## beyond the edge of its sphere of influence (max_orbit_radius_km). Every body that can have a local view has one,
## small moons, asteroids and comets included. Leaving it changes the context to the next larger body; entering a
## smaller one slows the time flow and changes the view. jd < 0: now.
static func context_radius_km(id: String, jd := -1.0) -> float:
	return minf(max_orbit_radius_km(id), view_radius_km(id, time_jd if jd < 0.0 else jd))


## Works out the context of the ship (a parameter of the ship, ship_context_id): the body with the smallest
## context radius that contains the ship. A context is left only when the ship is CONTEXT_HYSTERESIS times
## further out than its radius, so a ship on the edge does not flip between two contexts. Returns the context.
static func update_ship_context(jd: float) -> String:
	var best := "sun"
	var best_radius := INF
	for id in bodies.keys():
		if str(bodies[id].get("type", "")) == "ship":
			continue   # (0.4.7)
		var radius := context_radius_km(str(id), jd)
		if radius < best_radius and ship_rel(str(id), jd).length() <= radius:
			best = str(id)
			best_radius = radius
	if ship_context_id != "" and bodies.has(ship_context_id) and best != ship_context_id:
		var current_radius := context_radius_km(ship_context_id, jd)
		if best_radius > current_radius and ship_rel(ship_context_id, jd).length() <= current_radius * CONTEXT_HYSTERESIS:
			return ship_context_id   # just outside the edge of the context: keep it
	ship_context_id = best
	return best


## The body with the smallest view that contains the ship (the view of a body is only used inside its context).
static func smallest_view(jd: float) -> String:
	var best := "sun"
	var best_radius := INF
	for id in bodies.keys():
		if str(bodies[id].get("type", "")) == "ship":
			continue   # (0.4.7)
		var radius := view_radius_km(str(id), jd)
		if radius < best_radius and ship_rel(str(id), jd).length() <= minf(radius, context_radius_km(str(id), jd)):
			best = str(id)
			best_radius = radius
	return best


## If the ship gets inside the context of a smaller body than the one it is in now before jd_end, when it gets in (else -1).
## The whole interval is sampled: at a high warp a step can carry the ship through a small view (Mars) and out
## again, so comparing only the two ends would miss it.
static func _next_context_entry(jd_end: float) -> float:
	var now_radius := context_radius_km(update_ship_context(time_jd), time_jd)
	var candidates: Array = []
	for id in bodies.keys():
		if str(bodies[id].get("type", "")) == "ship":
			continue   # (0.4.7)
		if context_radius_km(str(id), time_jd) < now_radius:
			candidates.append(str(id))
	if candidates.is_empty():
		return -1.0
	var span := jd_end - time_jd
	var samples := clampi(ceili(span / 0.01), 1, 160)
	var previous := time_jd
	for k in range(1, samples + 1):
		var t := time_jd + span * float(k) / float(samples)
		for id in candidates:
			if ship_rel(id, t).length() <= context_radius_km(id, t):
				var low := previous
				var high := t
				for _i in 24:
					var middle := 0.5 * (low + high)
					if ship_rel(id, middle).length() <= context_radius_km(id, middle):
						high = middle
					else:
						low = middle
				return high
		previous = t
	return -1.0


## Orbit segment (same format as the body data) of the ellipse through position r with velocity v at epoch_jd,
## or {} if it is not an ellipse. A clockwise ellipse (r.cross(v) below zero) is the mirror image of a counter-clockwise one:
## it is worked out for the mirrored state and then mirrored back (the axis and the mean anomaly change sign, and so does the
## mean motion, which is how a clockwise segment is stored; see Kepler.direction).
static func state_segment(mu: float, r: Vector2, v: Vector2, epoch_jd: float) -> Dictionary:
	if r.cross(v) < 0.0:
		var mirrored := state_segment(mu, Vector2(r.x, -r.y), Vector2(v.x, -v.y), epoch_jd)
		if mirrored.is_empty():
			return {}
		mirrored["argument_of_periapsis_deg"] = -float(mirrored["argument_of_periapsis_deg"])
		mirrored["mean_anomaly_deg"] = -float(mirrored["mean_anomaly_deg"])
		mirrored["mean_motion_deg_per_day"] = -float(mirrored["mean_motion_deg_per_day"])
		return mirrored
	var rm := r.length()
	var vm2 := v.length_squared()
	var energy := 0.5 * vm2 - mu / rm
	if energy >= 0.0 or r.cross(v) <= 0.0:
		return {}
	var a := -mu / (2.0 * energy)
	var ecc_vector := (r * (vm2 - mu / rm) - v * r.dot(v)) / mu
	var e := ecc_vector.length()
	if e >= 0.999:
		return {}
	var omega := ecc_vector.angle() if e > 1.0e-9 else r.angle()
	var nu := wrapf(r.angle() - omega, -PI, PI)
	var ecc_anomaly := 2.0 * atan2(sqrt(1.0 - e) * sin(0.5 * nu), sqrt(1.0 + e) * cos(0.5 * nu))
	var mean_anomaly := ecc_anomaly - e * sin(ecc_anomaly)
	return {
		"epoch_jd": epoch_jd,
		"semi_major_axis_km": a,
		"eccentricity": e,
		"longitude_of_ascending_node_deg": 0.0,
		"argument_of_periapsis_deg": rad_to_deg(omega),
		"mean_anomaly_deg": rad_to_deg(mean_anomaly),
		"mean_motion_deg_per_day": TransferPlanner.mean_motion_deg_per_day(mu, a),
	}
