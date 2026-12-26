extends Control
## Prototype build step 5: design one ship with two chemical stages and see its delta-v.
## All widgets are built in code. Sliders for masses and thrust are logarithmic, so one
## slider covers small probes and large ships alike.

const ENGINES_PATH := "res://data/engines.json"
const DESIGN_PATH := "user://ship_design.json"  # read by the mission planner
const NEW_DESIGN_PATH := "user://new_ship_design.json"  # (0.4.29) the design of the screen Build New Ship
const CONSTRUCTION_SCENE := "res://construction.tscn"
const MOBILE_UI_SCALE := 2.5  # phone screens are dense; the UI is scaled up there only
const PAYLOAD_RANGE := Vector2(100.0, 500000.0)       # kg
const PROPELLANT_RANGE := Vector2(100.0, 2000000.0)   # kg
const SHIELD_RANGE := Vector2(0.0, 30.0)               # cm
const THRUST_RANGE := Vector2(1.0, 50000.0)           # kN

# Starting design (0.4.36, Jon): 3 t payload, 15 cm heat shield (GameState.DEFAULT_SHIELD_CM); data/default_design.json has the same ship as the starting ship.
const DEFAULT_STAGES := [
	{"engine": "kerolox", "propellant": 50000.0, "thrust": 1000.0, "durability": 0.5},
	{"engine": "hydrolox", "propellant": 10000.0, "thrust": 100.0, "durability": 0.5},
]
const DEFAULT_PAYLOAD_KG := 3000.0

# Rough values from memory, only as a yardstick until the mission planner (step 6) calculates them.
const REFERENCE_DV := [
	["Earth orbit to Moon transfer", 3.1],
	["Moon orbit capture", 0.9],
	["Moon landing from low orbit", 1.8],
	["Earth orbit to Mars transfer", 3.6],
]

var engines: Dictionary = {}     # id -> engine dictionary
var prices: Dictionary = {}      # (0.4.27) data/prices.json
var last_price: Dictionary = {}  # (0.4.27) the price of the design now (ShipCalc.price_of_ship), saved with the design
var engine_order: Array = []     # ids in file order
var rules: Dictionary = {}
var payload_ctl: Dictionary = {}
var stage_ctls: Array = []       # per stage: {"engine": OptionButton, "propellant": ctl, "thrust": ctl, "durability": ctl}
var ship_name := "Ship 1"
var start_payload_kg := DEFAULT_PAYLOAD_KG
var start_shield_cm := GameState.DEFAULT_SHIELD_CM
var shield_ctl: Dictionary = {}
var shield_area_m2 := 0.0
var shield_mass_kg := 0.0
var start_stages: Array = []     # starting values of the sliders (defaults, or the last saved design)
var result_label: Label
var scroll_box: ScrollContainer      # the scrolled screen
var margin_box: MarginContainer      # its margin; the bottom margin grows by the height of the on-screen keyboard
var keyboard_pad := -1               # the keyboard height (in screen units) that the bottom margin was made for
var last_focus: Control = null
var new_mode := false                # (0.4.29) true: Build New Ship (the design is bought as a new ship); false: Refit Existing Ship (the selected ship)
var yard_picker: OptionButton        # (0.4.29) the places where a new ship can be built
var yard_ids: Array = []
var buy_button: Button
var buy_label: Label
var budget_label: Label   # (0.4.30) the budget, the price (orange) and the budget after buying, under the Cancel and Buy ship buttons
var price_label: Label
var after_label: Label
var buy_message := ""
var refit_button: Button   # (0.4.30) Refit mode: applies the design on the screen to the selected ship
var refit_label: Label
var start_name := ""      # the values Cancel goes back to
var current_design: Dictionary = {}   # the design on the screen (as the ship design file has it), made by every refresh
var lock_reason := ""                # not empty: the design is locked against changes (GameState.design_lock_reason)


func _ready() -> void:
	if OS.has_feature("mobile"):
		get_window().content_scale_factor = MOBILE_UI_SCALE
	UserSettings.apply_text_scale(self)
	if not _load_engines():
		return
	GameState.load_data()
	new_mode = GameState.design_mode == "new"
	lock_reason = "" if new_mode else GameState.design_lock_reason()
	_apply_saved_design()
	_build_ui()
	_remember_start()
	if lock_reason != "":
		_lock_controls()
	_refresh()


func _load_engines() -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ENGINES_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Cannot read %s (on Android, add *.json to the export filter)." % ENGINES_PATH)
		return false
	rules = parsed["design_rules"]
	prices = ShipCalc.load_prices()   # (0.4.27)
	for engine in parsed["engines"]:
		engines[engine["id"]] = engine
		engine_order.append(engine["id"])
	return true


## Starts from the saved design of the selected ship (Refit), or from the last design of a new ship (Build New Ship: its own file, else the design of the
## selected ship), so the design survives switching screens.
func _apply_saved_design() -> void:
	start_stages = DEFAULT_STAGES.duplicate(true)
	var saved: Variant = {}
	if new_mode:
		ship_name = "Ship"
		if FileAccess.file_exists(NEW_DESIGN_PATH):
			saved = JSON.parse_string(FileAccess.get_file_as_string(NEW_DESIGN_PATH))
			if typeof(saved) == TYPE_DICTIONARY:
				ship_name = str((saved as Dictionary).get("name", ship_name))
		else:
			saved = GameState.ship_design.duplicate(true)   # (the name of the other ship is not taken)
	else:
		saved = GameState.ship_design.duplicate(true)
		ship_name = GameState.ship_name   # (0.4.30) every ship has its own name and design
	if typeof(saved) != TYPE_DICTIONARY or (saved as Dictionary).is_empty():
		return
	start_payload_kg = clampf(float(saved.get("payload_kg", start_payload_kg)), PAYLOAD_RANGE.x, PAYLOAD_RANGE.y)
	start_shield_cm = clampf(float(saved.get("shield_cm", start_shield_cm)), 0.0, SHIELD_RANGE.y)
	var saved_stages: Variant = saved.get("stages", [])
	if typeof(saved_stages) != TYPE_ARRAY or saved_stages.size() != start_stages.size():
		return
	for i in start_stages.size():
		var stage: Dictionary = saved_stages[i]
		if not engines.has(str(stage.get("engine_id", ""))):
			continue
		start_stages[i] = {
			"engine": str(stage["engine_id"]),
			"propellant": clampf(float(stage["propellant_kg"]), PROPELLANT_RANGE.x, PROPELLANT_RANGE.y),
			"thrust": clampf(float(stage["thrust_kn"]), THRUST_RANGE.x, THRUST_RANGE.y),
			"durability": clampf(float(stage["durability"]), 0.0, 1.0),
		}


func _build_ui() -> void:
	var scroll := ScrollContainer.new()
	scroll_box = scroll
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	TouchScroll.attach(scroll)   # (0.3.103) a finger that starts on a slider or a box scrolls the screen
	var margin := MarginContainer.new()
	margin_box = margin
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	scroll.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var back_button := Button.new()
	back_button.text = "Back"
	back_button.custom_minimum_size = Vector2(0, 40)
	back_button.pressed.connect(_on_back)
	box.add_child(back_button)
	var menu_button := Button.new()
	menu_button.text = "Menu"
	menu_button.custom_minimum_size = Vector2(0, 40)
	menu_button.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://menu.tscn"))
	box.add_child(menu_button)
	var mission_button := Button.new()
	mission_button.text = "Orbit map"
	mission_button.custom_minimum_size = Vector2(0, 40)
	mission_button.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://main.tscn"))
	box.add_child(mission_button)
	if new_mode:
		_add_heading(box, "Build New Ship")
		var info := Label.new()
		info.text = "Design a new ship below, choose where it is built and buy it. The tanks of a new ship are empty (propellant is bought at the shipyard). The design of the ships you have already is not changed."
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.custom_minimum_size = Vector2(100, 0)
		box.add_child(info)
		var buy_row := HBoxContainer.new()
		box.add_child(buy_row)
		var place_label := Label.new()
		place_label.text = "Build at"
		buy_row.add_child(place_label)
		yard_picker = OptionButton.new()
		yard_picker.custom_minimum_size = Vector2(0, 40)
		yard_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		yard_ids = GameState.shipyard_bodies()
		for body_id: String in yard_ids:
			yard_picker.add_item(str(GameState.bodies[body_id]["name"]))
		yard_picker.item_selected.connect(func(_index: int) -> void:
			buy_message = ""
			_refresh())
		buy_row.add_child(yard_picker)
		var action_row := HBoxContainer.new()   # (0.4.30, Jon) Cancel on the left, Buy ship on the right, both half the width
		box.add_child(action_row)
		var new_cancel := Button.new()
		new_cancel.text = "Cancel"
		new_cancel.custom_minimum_size = Vector2(0, 40)
		new_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		new_cancel.pressed.connect(_on_cancel)
		action_row.add_child(new_cancel)
		buy_button = Button.new()
		buy_button.text = "Buy ship"
		buy_button.custom_minimum_size = Vector2(0, 40)
		buy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buy_button.pressed.connect(_on_buy_ship)
		action_row.add_child(buy_button)
		budget_label = Label.new()
		box.add_child(budget_label)
		price_label = Label.new()
		price_label.add_theme_color_override("font_color", UserSettings.colour("warning"))   # the price in orange
		box.add_child(price_label)
		after_label = Label.new()
		box.add_child(after_label)
		buy_label = Label.new()
		buy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		buy_label.custom_minimum_size = Vector2(100, 0)
		box.add_child(buy_label)
	else:
		_add_heading(box, "Refit: %s" % ship_name)
	if not new_mode:
		var refit_row := HBoxContainer.new()
		box.add_child(refit_row)
		var refit_cancel := Button.new()   # (0.4.30, Jon) Cancel on the left, Refit on the right, both half the width
		refit_cancel.text = "Cancel"
		refit_cancel.custom_minimum_size = Vector2(0, 40)
		refit_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		refit_cancel.pressed.connect(_on_cancel)
		refit_row.add_child(refit_cancel)
		refit_button = Button.new()
		refit_button.text = "Refit"
		refit_button.custom_minimum_size = Vector2(0, 40)
		refit_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		refit_button.pressed.connect(_on_refit)
		refit_row.add_child(refit_button)
		refit_label = Label.new()
		refit_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		refit_label.custom_minimum_size = Vector2(100, 0)
		box.add_child(refit_label)
	if lock_reason != "":
		var lock_label := Label.new()
		lock_label.text = "Only the name can be changed: " + lock_reason
		lock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lock_label.custom_minimum_size = Vector2(100, 0)
		lock_label.add_theme_color_override("font_color", UserSettings.colour("warning"))
		box.add_child(lock_label)
	var name_row := HBoxContainer.new()
	box.add_child(name_row)
	var name_label := Label.new()
	name_label.text = "Ship name"
	name_label.custom_minimum_size = Vector2(60, 0)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_label)
	var name_edit := LineEdit.new()
	name_edit.text = ship_name
	name_edit.name = "NameEdit"
	name_edit.custom_minimum_size = Vector2(180, 0)
	name_edit.max_length = 40
	name_edit.text_changed.connect(func(text: String) -> void:
		ship_name = text
		_refresh())
	name_row.add_child(name_edit)
	payload_ctl = _add_slider(box, "Payload", PAYLOAD_RANGE, true, start_payload_kg, "kg")
	shield_ctl = _add_slider(box, "Heat shield thickness", SHIELD_RANGE, false, start_shield_cm, "cm")

	for i in start_stages.size():
		var defaults: Dictionary = start_stages[i]
		_add_heading(box, "Stage %d%s" % [i + 1, " (fires first)" if i == 0 else ""])
		var picker := OptionButton.new()
		picker.custom_minimum_size = Vector2(0, 40)
		for id in engine_order:
			picker.add_item(str(engines[id]["name"]))
		picker.selected = engine_order.find(defaults["engine"])
		picker.item_selected.connect(func(_index: int) -> void: _refresh())
		box.add_child(picker)
		stage_ctls.append({
			"engine": picker,
			"propellant": _add_slider(box, "Propellant", PROPELLANT_RANGE, true, float(defaults["propellant"]), "kg"),
			"thrust": _add_slider(box, "Thrust", THRUST_RANGE, true, float(defaults["thrust"]), "kN"),
			"durability": _add_slider(box, "Hull acceleration limit", Vector2(ShipCalc.G_LIMIT_MIN, ShipCalc.G_LIMIT_MAX), false, ShipCalc.g_limit_of(float(defaults["durability"])), "g"),
		})

	_add_heading(box, "Result")
	result_label = Label.new()
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # long lines wrap instead of making the screen wider than a portrait phone
	result_label.custom_minimum_size = Vector2(100, 0)
	result_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(result_label)


## Locks the design (0.2.22): the controls cannot be changed and the design is not saved (see _save_design).
func _lock_controls() -> void:
	var name_edit := find_child("NameEdit", true, false) as LineEdit
	if name_edit != null:
		name_edit.editable = true   # (0.4.29) the name of a ship can always be changed
	var controls: Array = [payload_ctl, shield_ctl]
	for ctls in stage_ctls:
		for key in ["propellant", "thrust", "durability"]:
			controls.append(ctls[key])
		(ctls["engine"] as OptionButton).disabled = true
	for control: Dictionary in controls:
		(control["edit"] as LineEdit).editable = false
		(control["slider"] as HSlider).editable = false


func _add_heading(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", UserSettings.text_px(22))
	label.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(100, 0)
	parent.add_child(Control.new())  # small spacer
	parent.add_child(label)


## Adds a row with a title, a text box and a unit, plus a slider; returns a Dictionary describing the control.
## The slider and the text box change the same value. The text box accepts exact numbers.
func _add_slider(parent: Control, title: String, value_range: Vector2, logarithmic: bool, start: float, unit: String) -> Dictionary:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var title_label := Label.new()
	title_label.text = title
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # a long title wraps (portrait is narrow)
	title_label.custom_minimum_size = Vector2(70, 0)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title_label)
	var edit := LineEdit.new()
	edit.custom_minimum_size = Vector2(110, 0)
	edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	edit.select_all_on_focus = true
	edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	row.add_child(edit)
	var unit_label := Label.new()
	unit_label.text = UnitFormat.display_unit(unit)   # (kg, cm and kN are lb, in and klbf with imperial units)
	unit_label.custom_minimum_size = Vector2(44, 0)
	row.add_child(unit_label)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.001
	slider.custom_minimum_size = Vector2(0, 40)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(slider)

	slider.scrollable = false   # (0.3.71) the mouse wheel and scrolling the screen never change a slider
	var whole := unit != "g"   # (0.3.71) whole units everywhere except the acceleration limit
	if whole:
		start = float(roundi(start))
	else:
		start = snappedf(start, 0.1)   # (0.3.73) the acceleration limit moves in steps of 0.1 g
	var control := {"edit": edit, "slider": slider, "range": value_range, "log": logarithmic, "value": start, "unit": unit, "whole": whole}
	slider.set_value_no_signal(_to_slider(start, control))
	slider.value_changed.connect(func(_v: float) -> void:
		control["value"] = _value_from_slider(control)
		_refresh())
	edit.text_submitted.connect(func(text: String) -> void: _apply_text(control, text))
	edit.focus_exited.connect(func() -> void: _apply_text(control, edit.text))
	return control


## Takes a number typed into a text box: clamps it to the allowed range and moves the slider to match.
func _apply_text(control: Dictionary, text: String) -> void:
	var cleaned := text.strip_edges().replace(",", ".")
	if cleaned.is_valid_float():
		var value_range: Vector2 = control["range"]
		var value := clampf(UnitFormat.from_display(str(control["unit"]), cleaned.to_float()), value_range.x, value_range.y)   # (typed in the shown unit)
		if bool(control.get("whole", false)):
			value = clampf(float(roundi(value)), value_range.x, value_range.y)
		else:
			value = clampf(snappedf(value, 0.1), value_range.x, value_range.y)
		control["value"] = value
		(control["slider"] as HSlider).set_value_no_signal(_to_slider(value, control))
	_refresh()  # also rewrites the text box, which restores the old value if the input was not a number


func _to_slider(value: float, control: Dictionary) -> float:
	var value_range: Vector2 = control["range"]
	if control["log"]:
		return log(value / value_range.x) / log(value_range.y / value_range.x)
	return (value - value_range.x) / (value_range.y - value_range.x)


func _value_from_slider(control: Dictionary) -> float:
	var value_range: Vector2 = control["range"]
	var position: float = (control["slider"] as HSlider).value
	if control["log"]:
		var raw: float = value_range.x * pow(value_range.y / value_range.x, position)
		var step: float = pow(10.0, floorf(log(raw) / log(10.0)) - 2.0)  # three significant figures
		var stepped: float = roundf(raw / step) * step
		return float(roundi(stepped)) if bool(control.get("whole", false)) else stepped
	var linear := value_range.x + position * (value_range.y - value_range.x)
	return float(roundi(linear)) if bool(control.get("whole", false)) else snappedf(linear, 0.1)


func _value_of(control: Dictionary) -> float:
	return float(control["value"])


func _num(value: float) -> String:
	if value >= 100.0:
		return str(int(round(value)))
	if value >= 10.0:
		return "%.1f" % value
	return "%.2f" % value


## (0.3.69) The acceleration limit of the ship: that of its weakest stage (the equivalent single stage of the game carries all of them).
static func _weakest_g_limit(stages: Array) -> float:
	var limit := INF
	for stage: Dictionary in stages:
		limit = minf(limit, ShipCalc.g_limit_of(float(stage["durability"])))
	return limit if limit < INF else 10.0


func _refresh() -> void:
	if result_label == null:
		return
	var payload_kg := _value_of(payload_ctl)
	_update_label(payload_ctl)
	var stages: Array = []
	for ctls in stage_ctls:
		for key in ["propellant", "thrust", "durability"]:
			_update_label(ctls[key])
		var picker: OptionButton = ctls["engine"]
		stages.append({
			"engine_id": engine_order[picker.selected],
			"propellant_kg": maxf(_value_of(ctls["propellant"]), float(rules["min_stage_propellant_kg"])),
			"thrust_kn": _value_of(ctls["thrust"]),
			"durability": ShipCalc.durability_of(_value_of(ctls["durability"])),   # (0.3.69) the slider is the acceleration limit (g)
		})

	_update_label(shield_ctl)
	# The shield's area follows from the ship's size, which includes the shield: a few rounds settle it.
	var shield_cm := _value_of(shield_ctl)
	var bare_mass := float(ShipCalc.analyse(stages, engines, rules, payload_kg)["total_mass_kg"])
	shield_mass_kg = 0.0
	for _i in 4:
		shield_area_m2 = AeroBraking.area_for_mass(bare_mass + shield_mass_kg)
		shield_mass_kg = AeroBraking.shield_mass_kg(shield_cm, shield_area_m2)
	var analysis := ShipCalc.analyse(stages, engines, rules, payload_kg + shield_mass_kg)
	var lines: PackedStringArray = []
	# Without cargo only the shield rides on top of the stages; the payload slider is the cargo capacity.
	var empty_analysis := ShipCalc.analyse(stages, engines, rules, shield_mass_kg)
	var speed_unit := UnitFormat.speed_kms_unit()
	var tons_unit := UnitFormat.mass_t_unit()
	lines.append("Delta-v without payload: %s %s" % [_num(UnitFormat.speed_kms(float(empty_analysis["total_dv_ms"]) / 1000.0)), speed_unit])
	lines.append("Delta-v with full payload (%s %s): %s %s" % [
			_num(UnitFormat.mass_kg(payload_kg)), UnitFormat.mass_kg_unit(),
			_num(UnitFormat.speed_kms(float(analysis["total_dv_ms"]) / 1000.0)), speed_unit])
	lines.append("Total mass at launch: %s %s" % [_num(UnitFormat.mass_t(float(analysis["total_mass_kg"]) / 1000.0)), tons_unit])
	last_price = ShipCalc.price_of_ship(stages, engines, rules, shield_mass_kg, GameState.shield_cost_eur_per_kg, prices)
	lines.append("Price of a new ship: %s EUR (engines %s, tanks %s, heat shield %s, launch to orbit %s; the propellant is bought separately)" % [
			GameState.thousands(float(last_price["total"])), GameState.thousands(float(last_price["engines"])), GameState.thousands(float(last_price["tanks"])),
			GameState.thousands(float(last_price["shield"])), GameState.thousands(float(last_price["launch"]))])
	lines.append("Heat shield: %s %s over %s %s, takes %s MJ/m2 of heat (used for aerobraking at Earth and Mars)" % [
			_num(UnitFormat.mass_t(shield_mass_kg / 1000.0)), tons_unit, _num(UnitFormat.area_m2(shield_area_m2)), UnitFormat.area_unit(),
			_num(AeroBraking.shield_capacity_mj_m2(shield_cm))])
	for i in stages.size():
		var result: Dictionary = analysis["stages"][i]
		var accel := float(result["accel_start_ms2"])
		lines.append("")
		lines.append("Stage %d: %s %s | dry mass %s %s | start mass %s %s" % [
				i + 1, _num(UnitFormat.speed_kms(float(result["dv_ms"]) / 1000.0)), speed_unit,
				_num(UnitFormat.mass_t(float(result["dry_kg"]) / 1000.0)), tons_unit,
				_num(UnitFormat.mass_t(float(result["mass_start_kg"]) / 1000.0)), tons_unit])
		lines.append("   start acceleration %s %s (%s g) | burn time %s s" % [
				_num(UnitFormat.accel_ms2(accel)), UnitFormat.accel_unit(), _num(accel / ShipCalc.G0), _num(float(result["burn_time_s"]))])
		if accel < float(rules["warn_start_accel_below_ms2"]):
			lines.append("   Warning: very low acceleration, the burn takes long (the instant-burn model is only approximate)")
		if accel / ShipCalc.G0 > float(rules["warn_start_accel_above_g"]):
			lines.append("   Warning: acceleration above %s g, dangerous for crew" % str(rules["warn_start_accel_above_g"]))
	lines.append("")
	lines.append("Lift-off from a surface (first stage, full mass, thrust-to-weight %s needed; the atmosphere is ignored):" % _num(ShipCalc.LIFTOFF_MIN_TWR))
	GameState.load_data()
	var liftoff_mass := float(analysis["total_mass_kg"])
	var liftoff_thrust := float(stages[0]["thrust_kn"]) if not stages.is_empty() else 0.0
	for body_id in GameState.bodies:
		if str(GameState.bodies[body_id].get("type", "")) == "ship" or not GameState.has_hard_surface(body_id):
			continue
		var gravity := GameState.surface_gravity_ms2(body_id)
		var twr := ShipCalc.liftoff_twr(liftoff_thrust, liftoff_mass, gravity)
		lines.append("   %s (%s g): thrust-to-weight %s, %s (needs %s %s)" % [
				GameState.bodies[body_id]["name"], _num(gravity / ShipCalc.G0), _num(twr),
				"can lift off" if twr >= ShipCalc.LIFTOFF_MIN_TWR else "too little thrust",
				_num(UnitFormat.to_display("kN", ShipCalc.liftoff_min_thrust_kn(liftoff_mass, gravity))), UnitFormat.display_unit("kN")])
	lines.append("")
	lines.append("For comparison (approximate, from Earth orbit):")
	for reference in REFERENCE_DV:
		lines.append("   %s: %s %s" % [reference[0], _num(UnitFormat.speed_kms(float(reference[1]))), speed_unit])
	result_label.text = "\n".join(lines)
	_save_design(stages, payload_kg, analysis, empty_analysis)
	_update_buy_row()


func _update_label(control: Dictionary) -> void:
	var shown := UnitFormat.to_display(str(control["unit"]), _value_of(control))
	(control["edit"] as LineEdit).text = String.num(float(roundi(shown)), 0) if bool(control.get("whole", false)) else String.num(shown, 1)


## The on-screen keyboard (phones) covers the lower part of the screen: the bottom margin grows by its height so the
## scrolled screen can move the edited text box above it, and the box in focus is scrolled into view (B-012).
func _process(_delta: float) -> void:
	if scroll_box == null:
		return
	var keyboard := int(ceil(float(DisplayServer.virtual_keyboard_get_height()) / maxf(get_window().content_scale_factor, 0.1)))
	var focused := get_viewport().gui_get_focus_owner()
	var edit_focus: Control = focused if focused is LineEdit else null
	if keyboard != keyboard_pad:
		keyboard_pad = keyboard
		margin_box.add_theme_constant_override("margin_bottom", 16 + keyboard)
		last_focus = null   # scroll to the box again with the new margin
	if edit_focus != last_focus:
		last_focus = edit_focus
		if edit_focus != null:
			_show_focused.call_deferred(edit_focus)


func _show_focused(control: Control) -> void:
	await get_tree().process_frame   # the new margin has to be laid out first
	if is_instance_valid(control) and control.is_inside_tree():
		scroll_box.ensure_control_visible(control)


## A click outside the focused text box ends the editing, which applies the typed value.
func _input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit and not focused.get_global_rect().has_point(click.global_position):
		focused.release_focus()


## Saves the current design so that the mission planner can use it. Besides the delta-v it stores the
## tank data of the equivalent single stage: total propellant, the average exhaust velocity weighted by
## propellant mass, and the dry mass that gives the same total delta-v (rocket equation).
func _save_design(stages: Array, payload_kg: float, analysis: Dictionary, empty_analysis: Dictionary) -> void:
	var file: FileAccess = null
	if new_mode:
		file = FileAccess.open(NEW_DESIGN_PATH, FileAccess.WRITE)   # (0.4.30) only the design of a new ship is saved as the screen is changed; a refit is applied by the Refit button
	var propellant_kg := 0.0
	var momentum := 0.0
	for stage in stages:
		var stage_propellant := float(stage["propellant_kg"])
		propellant_kg += stage_propellant
		momentum += stage_propellant * float(engines[stage["engine_id"]]["isp_vac_s"]) * ShipCalc.G0
	var ve_eff := momentum / propellant_kg
	var total_dv_ms := float(analysis["total_dv_ms"])
	var dry_eff := propellant_kg / maxf(exp(total_dv_ms / ve_eff) - 1.0, 0.000001)
	# The same for the ship without cargo: the game adds the mass of the cargo it carries to this one.
	var dry_empty := propellant_kg / maxf(exp(float(empty_analysis["total_dv_ms"]) / ve_eff) - 1.0, 0.000001)
	current_design = {
		"name": ship_name.strip_edges() if ship_name.strip_edges() != "" else "Unnamed ship",
		"payload_kg": payload_kg,
		"thrust_kn": float(stages[0]["thrust_kn"]) if not stages.is_empty() else 0.0,
		"g_limit": _weakest_g_limit(stages),
		"shield_cm": _value_of(shield_ctl),
		"shield_area_m2": shield_area_m2,
		"shield_mass_kg": shield_mass_kg,
		"stages": stages,
		"total_dv_ms": total_dv_ms,
		"total_mass_kg": analysis["total_mass_kg"],
		"propellant_kg": propellant_kg,
		"ve_eff_ms": ve_eff,
		"dry_eff_kg": dry_eff,
		"dry_empty_kg": dry_empty,
		"empty_dv_ms": float(empty_analysis["total_dv_ms"]),
		"price_eur": float(last_price.get("total", 0.0)),
	}
	if file != null:
		file.store_string(JSON.stringify(current_design, "\t"))


## (0.4.30) Remembers the values of the controls as the values to which Cancel goes back: when the screen was opened, and after a Refit.
func _remember_start() -> void:
	start_name = ship_name
	start_payload_kg = _value_of(payload_ctl)
	start_shield_cm = _value_of(shield_ctl)
	start_stages = []
	for ctls in stage_ctls:
		var picker: OptionButton = ctls["engine"]
		start_stages.append({
			"engine": engine_order[picker.selected],
			"propellant": _value_of(ctls["propellant"]),
			"thrust": _value_of(ctls["thrust"]),
			"durability": ShipCalc.durability_of(_value_of(ctls["durability"])),
		})


## Puts a value into a slider control (rounded as the control rounds its values).
func _set_control(control: Dictionary, value: float) -> void:
	var rounded := float(roundi(value)) if bool(control.get("whole", false)) else snappedf(value, 0.1)
	control["value"] = rounded
	(control["slider"] as HSlider).set_value_no_signal(_to_slider(rounded, control))


## (0.4.30, Jon) Cancel: every slider, engine and the name go back to the values before the screen was opened (or before the last Refit).
func _on_cancel() -> void:
	ship_name = start_name
	var name_edit := find_child("NameEdit", true, false) as LineEdit
	if name_edit != null:
		name_edit.text = start_name
	_set_control(payload_ctl, start_payload_kg)
	_set_control(shield_ctl, start_shield_cm)
	for i in stage_ctls.size():
		var ctls: Dictionary = stage_ctls[i]
		var values: Dictionary = start_stages[i]
		(ctls["engine"] as OptionButton).selected = engine_order.find(values["engine"])
		_set_control(ctls["propellant"], float(values["propellant"]))
		_set_control(ctls["thrust"], float(values["thrust"]))
		_set_control(ctls["durability"], ShipCalc.g_limit_of(float(values["durability"])))
	buy_message = ""
	if refit_label != null:
		refit_label.text = ""
	_refresh()


## (0.4.30, Jon) Refit: the design and the name on the screen become those of the selected ship (only the name where the design is locked).
func _on_refit() -> void:
	AndroidBack.end_edit(get_viewport())   # (a box that was being edited applies its value)
	_refresh()
	refit_label.text = GameState.refit_ship(current_design, ship_name)
	_remember_start()


## (0.4.29) Buys the new ship at the place chosen in the list (Build New Ship).
func _on_buy_ship() -> void:
	if yard_picker == null or yard_ids.is_empty() or yard_picker.selected < 0:
		return
	_refresh()   # (the design is saved by every refresh: the ship is built from the saved design)
	var ships_before := GameState.ships.size()
	buy_message = GameState.buy_ship(str(yard_ids[yard_picker.selected]))
	if GameState.ships.size() > ships_before:
		# (0.4.35, Jon) the ship is bought (and selected): back to the orbit map at once
		UserSettings.construction_return = "res://main.tscn"
		get_tree().change_scene_to_file("res://main.tscn")
		return
	_refresh()


## (0.4.29) The text of the Buy ship button, whether it can be pressed, and the line below it.
func _update_buy_row() -> void:
	if buy_button == null:
		return
	var yard := str(yard_ids[yard_picker.selected]) if yard_picker != null and yard_picker.selected >= 0 and yard_picker.selected < yard_ids.size() else ""
	var problem := GameState.buy_ship_problem(yard)
	var price := float(last_price.get("total", 0.0))
	buy_button.disabled = problem != ""
	budget_label.text = "Budget: %s EUR" % GameState.thousands(GameState.budget_eur)
	price_label.text = "Price of the ship: %s EUR" % GameState.thousands(price)
	var budget_after := GameState.budget_eur - price
	var short := budget_after < 0.0
	after_label.text = "Budget after buying: %s EUR" % GameState.thousands(budget_after)   # (0.4.34, Jon) negative and orange is enough (the text was too long for the phone)
	if short:
		after_label.add_theme_color_override("font_color", UserSettings.colour("warning"))
	else:
		after_label.remove_theme_color_override("font_color")
	var shown_problem := "" if problem.begins_with("Not enough budget") else problem   # (the line after the budget says it)
	buy_label.text = buy_message if buy_message != "" else shown_problem
	if buy_message == "" and shown_problem != "":
		buy_label.add_theme_color_override("font_color", UserSettings.colour("warning"))   # (0.4.30, Jon) the warning is orange
	else:
		buy_label.remove_theme_color_override("font_color")


## (0.4.29) Back: to the Construction screen (which goes on to the screen it was opened from).
func _on_back() -> void:
	get_tree().change_scene_to_file(CONSTRUCTION_SCENE)


## (0.4.24) Android back button: ends the editing of a box, then goes back one step (0.4.29: to the Construction screen).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not AndroidBack.end_edit(get_viewport()):
		_on_back()
