extends Control
## (0.5.24, Jon) The Operations screen (the file keeps its old name cargo_view.gd): the facilities of a body, whether or not a ship is there. It shows the stock and the output
## of every depot, mine, plant, smelter, factory and shipyard of the body (each in the colour of its type), the mining split and the goals of the body, and the kits in the depot
## (deploy them, or pack a facility up into its kit). Only when the selected ship is at the body (landed on it, or in orbit round it) it also loads and unloads goods and propellant
## and buys goods and kits at a shipyard. What the ship carries, and jettisoning, is on the Ship status screen.
## (0.5.1 to 0.5.23) This was the Cargo screen of the selected ship: goods bought at a shipyard, loaded from and unloaded into a depot, propellant from a plant, kits.

const MOBILE_UI_SCALE := 2.0
const NOTE_COLOUR := Color(0.6, 0.65, 0.75)
const DEFAULT_AMOUNT_KG := 1000.0

var header: VBoxContainer   # the part that stays at the top: title, body, ship, messages
var column: VBoxContainer   # the part that scrolls: the facilities and the goods
var amount_boxes: Dictionary = {}   # resource id -> LineEdit
var share_boxes: Dictionary = {}   # (mining menu) resource id -> LineEdit with the share
var goal_boxes: Dictionary = {}   # (mining menu) resource id -> LineEdit with the goal (kg)
var prod_boxes: Dictionary = {}   # (production goals) product id -> LineEdit with the goal (kg)
var message_label: Label
var ops_body := ""   # the body that is shown


func _ready() -> void:
	if OS.has_feature("mobile"):
		get_window().content_scale_factor = MOBILE_UI_SCALE
	RenderingServer.set_default_clear_color(Color(0.02, 0.02, 0.05))
	UserSettings.apply_text_scale(self)
	GameState.load_data()
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	margin.add_child(outer)
	header = VBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 6)
	outer.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	TouchScroll.attach(scroll)
	KeyboardAvoid.attach(self, margin, scroll)   # (0.5.25, B-115) the keyboard of a phone must not cover the text box
	column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	var back_button := Button.new()
	back_button.text = "Back"
	back_button.custom_minimum_size = Vector2(160, 48)
	back_button.pressed.connect(_on_back)
	outer.add_child(back_button)   # (0.5.2) fixed at the bottom
	var places := _places()
	ops_body = GameState.map_focus_body   # (0.5.25, Jon) opens on the body the orbit map is focused on, not on the body that was picked last
	if ops_body == "" or not places.has(ops_body):
		var here := GameState.ship_place()
		ops_body = here if (here != "" and places.has(here)) else (str(places[0]) if not places.is_empty() else "")
	_build()


## The bodies that the screen can show: those with a facility, and the body the ship is at.
func _places() -> Array:
	var result: Array = []
	var here := GameState.ship_place()
	if here != "" and GameState.bodies.has(here):
		result.append(here)
	if GameState.map_focus_body != "" and GameState.bodies.has(GameState.map_focus_body) and not result.has(GameState.map_focus_body):
		result.append(GameState.map_focus_body)   # (0.5.25) the focused body can be shown even if nothing is built there
	for id: String in GameState.facilities:
		var body_id := str((GameState.facilities[id] as Dictionary)["body"])
		if not result.has(body_id):
			result.append(body_id)
	return result


func _ship_here() -> bool:
	return ops_body != "" and GameState.ship_place() == ops_body


func _build() -> void:
	for child in header.get_children():
		child.queue_free()
	for child in column.get_children():
		child.queue_free()
	amount_boxes = {}
	share_boxes = {}
	goal_boxes = {}
	prod_boxes = {}
	var title := Label.new()
	title.text = "Operations"
	title.add_theme_font_size_override("font_size", UserSettings.text_px(28))
	header.add_child(title)
	var places := _places()
	if places.is_empty():
		_add_note(header, "There are no facilities yet.")
		message_label = Label.new()
		header.add_child(message_label)
		return
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(0, 44)
	for id: Variant in places:
		picker.add_item(str(GameState.bodies[str(id)]["name"]))
	picker.selected = maxi(places.find(ops_body), 0)
	picker.item_selected.connect(func(chosen: int) -> void:
		ops_body = str(places[chosen])
		GameState.operations_body = ops_body
		_build())
	header.add_child(picker)
	GameState.operations_body = ops_body
	_add_ship_picker()   # (0.5.25, Jon) the ships that are at this body, under the body list
	var here := GameState.ship_place()
	var where := "landed on %s" if GameState.on_ground_now() else "in orbit round %s"   # (0.5.7) the ground and the orbit are different places
	if _ship_here():
		_add_note(header, "Ship: %s, %s. Payload %s of %s %s, hold %s of %s m3. Budget: %s EUR." % [GameState.ship_name, where % str(GameState.bodies[here]["name"]),
				GameState.thousands(UnitFormat.mass_kg(GameState.cargo_mass_kg())), GameState.thousands(UnitFormat.mass_kg(GameState.ship_payload_kg)), UnitFormat.mass_kg_unit(),
				String.num(GameState.cargo_volume_m3(), 1), String.num(GameState.hold_volume_m3(), 1), GameState.thousands(GameState.budget_eur)])
	else:
		_add_note(header, "%s is not at this body: goods and propellant can be moved only with a ship here. Kits can be deployed and facilities packed up without one. Budget: %s EUR." % [GameState.ship_name, GameState.thousands(GameState.budget_eur)])
	message_label = Label.new()
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.custom_minimum_size = Vector2(100, 0)
	message_label.add_theme_color_override("font_color", UserSettings.colour("warning"))
	header.add_child(message_label)
	message_label.text = GameState.route_notice   # (0.5.29) why a route run stopped
	GameState.route_notice = ""
	_add_facilities()
	_add_mining_menu()
	_add_production_goals()
	_add_kits()
	_add_routes()   # (0.5.27)
	if _ship_here():
		_add_propellant()
		var depot := GameState.cargo_facility()   # (0.5.3) the shipyard or cargo depot where the ship is
		var at_yard := not GameState.facility_here("shipyard").is_empty()
		for resource_id: String in GameState.resource_order:
			_add_resource(resource_id, at_yard, depot)


## The colour of a facility's type (facilities.json).
func _colour_of(facility: Dictionary) -> Color:
	var type_id := str(facility.get("type", ""))
	var hex := str((GameState.facility_types[type_id] as Dictionary).get("colour", "ffffff")) if GameState.facility_types.has(type_id) else "ffffff"
	return Color.html("#" + hex)


## The goods of a facility as text.
func _goods_text(facility: Dictionary) -> String:
	var stored: PackedStringArray = []
	var goods := GameState.facility_goods(facility)
	for resource_id: String in GameState.resource_order:
		if float(goods.get(resource_id, 0.0)) > 0.0:
			stored.append("%s %s %s" % [str(GameState.resource_types[resource_id]["name"]), GameState.thousands(UnitFormat.mass_kg(float(goods[resource_id]))), UnitFormat.mass_kg_unit()])
	return ", ".join(stored) if not stored.is_empty() else "nothing"


var route_good := 0              # (0.5.27) the choices in the form for a new route
var route_from := 0
var route_to_ship := ""   # (0.5.31) the ship that a route to "ship in orbit" docks with
var route_settings_open := -1   # (0.5.31) the route whose mission settings are shown
var settings_rp_text := ""
var settings_ra_text := ""
var settings_slider_default := true
var settings_slider := 0.5
var settings_aero_off := false
var repeat_mode := 0   # (0.5.32) the repeat options in the form: an index of GameState.REPEAT_MODES
var repeat_n_text := "2"
var repeat_kg_text := ""
var repeat_stock_text := ""
var route_from_body := ""   # (0.5.30) the body that the start of the route form was last set for
var route_to := 0
var route_kg_text := "1000"


## (0.5.27, Jon) Cargo routes: saved jobs "kg of a good from place A to place B", run step by step with the selected ship (load at the start, unload or hand over at the end).
## A route can also end at a ship in orbit: a ship that loads on the ground, lifts off and docks hands the cargo over.
func _add_routes() -> void:
	var head := Label.new()
	head.text = "Cargo routes"
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	if GameState.routes.is_empty():
		_add_note(column, "No routes yet. A route says how much of which good goes from one place to another; the selected ship runs it one step at a time.")
	for n in GameState.routes.size():
		var route: Dictionary = GameState.routes[n]
		_add_note(column, GameState.route_text(route))
		if GameState.route_repeat_mode(route) != "once":
			_add_note(column, "Repeat: %s." % GameState.route_repeat_text(route))   # (0.5.32)
		var step := GameState.route_step(route)
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		column.add_child(row)
		var run := Button.new()
		run.text = str(step["text"])
		run.custom_minimum_size = Vector2(0, 44)
		run.disabled = str(step["kind"]) == "none"
		var route_index := n
		run.pressed.connect(func() -> void:
			var text := GameState.run_route_step(route_index)
			_build()
			message_label.text = text)
		row.add_child(run)
		var auto_run := Button.new()   # (0.5.28, Jon) the whole route in one go, driven by the orbit map
		auto_run.custom_minimum_size = Vector2(0, 44)
		var job_here: bool = not GameState.route_job.is_empty() and int(GameState.route_job["route"]) == n
		if job_here:
			auto_run.text = "Stop route"
			auto_run.pressed.connect(func() -> void:
				GameState.stop_route_job("The route was stopped. A ship that has already been launched flies on to its destination.")
				_build()
				message_label.text = GameState.message)
		else:
			var auto_problem := GameState.route_auto_problem(n)
			auto_run.text = "Run automatically"
			auto_run.disabled = auto_problem != ""
			auto_run.pressed.connect(func() -> void:
				var started := GameState.start_route_job(route_index)
				if GameState.route_job.is_empty():
					_build()
					message_label.text = started
				else:
					GameState.message = started
					get_tree().change_scene_to_file("res://main.tscn"))
			if auto_problem != "":
				_add_note(column, auto_problem)
		row.add_child(auto_run)
		var settings_button := Button.new()   # (0.5.31, Jon) mission planning for the route
		settings_button.text = "Mission settings" + (" (set)" if not GameState.route_settings(route).is_empty() or GameState.route_repeat_mode(route) != "once" else "")
		settings_button.custom_minimum_size = Vector2(0, 44)
		settings_button.pressed.connect(func() -> void:
			route_settings_open = -1 if route_settings_open == route_index else route_index
			if route_settings_open == route_index:
				_load_settings_form(GameState.routes[route_index])
			_build())
		row.add_child(settings_button)
		if job_here:
			_add_note(column, "Running: %s" % GameState.route_job_text())
		if route_settings_open == n:
			_add_route_settings(n, route)
		var remove := Button.new()
		remove.text = "Delete route"
		remove.custom_minimum_size = Vector2(0, 44)
		remove.pressed.connect(func() -> void:
			GameState.delete_route(route_index)
			_build())
		row.add_child(remove)
	var goods: Array = []   # [id, name]
	for resource_id: String in GameState.resource_order:
		goods.append([resource_id, str(GameState.resource_types[resource_id]["name"])])
	goods.append(["propellant", "Propellant"])
	var starts := GameState.route_places(false)
	var ends := GameState.route_places(true)
	if starts.is_empty() or ends.is_empty():
		return
	if route_from_body != ops_body:   # (0.5.30, Jon) the route form starts at the body that is shown (its ground depot, else its orbit); a pick by hand stays until the body changes
		route_from_body = ops_body
		for level: String in ["ground", "orbit"]:
			var found := -1
			for n in starts.size():
				if str((starts[n] as Dictionary)["body"]) == ops_body and str((starts[n] as Dictionary)["level"]) == level:
					found = n
					break
			if found >= 0:
				route_from = found
				break
	route_good = clampi(route_good, 0, goods.size() - 1)
	route_from = clampi(route_from, 0, starts.size() - 1)
	route_to = clampi(route_to, 0, ends.size() - 1)
	var good_picker := OptionButton.new()
	good_picker.custom_minimum_size = Vector2(0, 44)
	for entry: Array in goods:
		good_picker.add_item(str(entry[1]))
	good_picker.selected = route_good
	good_picker.item_selected.connect(func(chosen: int) -> void: route_good = chosen)
	column.add_child(good_picker)
	var from_picker := OptionButton.new()
	from_picker.custom_minimum_size = Vector2(0, 44)
	for entry: Dictionary in starts:
		from_picker.add_item("From: %s" % str(entry["label"]))
	from_picker.selected = route_from
	from_picker.item_selected.connect(func(chosen: int) -> void: route_from = chosen)
	column.add_child(from_picker)
	var to_picker := OptionButton.new()
	to_picker.custom_minimum_size = Vector2(0, 44)
	for entry: Dictionary in ends:
		to_picker.add_item("To: %s" % str(entry["label"]))
	to_picker.selected = route_to
	to_picker.item_selected.connect(func(chosen: int) -> void:
		route_to = chosen
		_build())
	column.add_child(to_picker)
	var to_is_ship: bool = str((ends[route_to] as Dictionary)["level"]) == "ship"
	if to_is_ship:
		# (0.5.31, Jon) a route to a ship in orbit names the ship: the route flies to it, docks and hands the goods over
		var ship_picker := OptionButton.new()
		ship_picker.custom_minimum_size = Vector2(0, 44)
		var ship_names: Array = []
		for i in GameState.ships.size():
			if i != GameState.active_ship:
				ship_names.append(GameState.ship_name_at(i))
		if ship_names.is_empty():
			_add_note(column, "There is no other ship to deliver to.")
		else:
			if not ship_names.has(route_to_ship):
				route_to_ship = str(ship_names[0])
			for ship_title: String in ship_names:
				ship_picker.add_item("Ship: %s" % ship_title)
			ship_picker.selected = ship_names.find(route_to_ship)
			ship_picker.item_selected.connect(func(chosen: int) -> void: route_to_ship = str(ship_names[chosen]))
			column.add_child(ship_picker)
	var add_row := HFlowContainer.new()
	add_row.add_theme_constant_override("h_separation", 8)
	column.add_child(add_row)
	var kg_box := LineEdit.new()
	kg_box.text = route_kg_text
	kg_box.custom_minimum_size = Vector2(120, 44)
	kg_box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	kg_box.text_changed.connect(func(text: String) -> void: route_kg_text = text)
	add_row.add_child(kg_box)
	var kg_label := Label.new()
	kg_label.text = "kg"
	add_row.add_child(kg_label)
	var add_button := Button.new()
	add_button.text = "Add route"
	add_button.custom_minimum_size = Vector2(0, 44)
	add_button.pressed.connect(func() -> void:
		var start: Dictionary = starts[route_from]
		var end: Dictionary = ends[route_to]
		var text := GameState.add_route(str((goods[route_good] as Array)[0]), maxf(route_kg_text.to_float(), 0.0), str(start["body"]), str(start["level"]), str(end["body"]), str(end["level"]), route_to_ship if str(end["level"]) == "ship" else "")
		_build()
		message_label.text = text)
	add_row.add_child(add_button)
	column.add_child(HSeparator.new())


## (0.5.31, Jon) Fills the settings form from the route (or the defaults of its destination).
func _load_settings_form(route: Dictionary) -> void:
	var settings := GameState.route_settings(route)
	var dest := str(route["to_body"])
	var default_alt := float(GameState.bodies[dest].get("default_orbit_altitude_km", 400.0)) if GameState.bodies.has(dest) else 400.0
	settings_rp_text = String.num(UnitFormat.length(float(settings.get("rp", default_alt))), 0)
	settings_ra_text = String.num(UnitFormat.length(float(settings.get("ra", default_alt))), 0)
	var slider := float(settings.get("slider", -1.0))
	settings_slider_default = slider < 0.0
	settings_slider = 0.5 if slider < 0.0 else slider
	settings_aero_off = str(settings.get("aero", "auto")) == "off"
	var repeat := GameState.route_repeat(route)   # (0.5.32, Jon)
	repeat_mode = maxi(GameState.REPEAT_MODES.find(GameState.route_repeat_mode(route)), 0)
	repeat_n_text = str(maxi(int(repeat.get("n", 2)), 1))
	repeat_kg_text = String.num(float(repeat.get("kg", float(route["kg"]) * 2.0)), 0)
	repeat_stock_text = String.num(float(repeat.get("stock", float(route["kg"]))), 0)


## (0.5.31, Jon) Mission planning for a route: what the planner is set to when the route runs by itself. Without settings the route uses the default plan.
func _add_route_settings(n: int, route: Dictionary) -> void:
	var to_ship: bool = str(route["to_level"]) == "ship"
	_add_note(column, "Mission settings: how the planner is set when this route runs by itself. Without settings the default plan is used.")
	if not to_ship:
		var orbit_row := HFlowContainer.new()
		orbit_row.add_theme_constant_override("h_separation", 8)
		column.add_child(orbit_row)
		for pair: Array in [["Periapsis altitude", "rp"], ["Apoapsis altitude", "ra"]]:
			var label := Label.new()
			label.text = "%s (%s)" % [str(pair[0]), UnitFormat.length_unit()]
			orbit_row.add_child(label)
			var box := LineEdit.new()
			box.text = settings_rp_text if str(pair[1]) == "rp" else settings_ra_text
			box.custom_minimum_size = Vector2(120, 44)
			box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
			var which := str(pair[1])
			box.text_changed.connect(func(text: String) -> void:
				if which == "rp":
					settings_rp_text = text
				else:
					settings_ra_text = text)
			orbit_row.add_child(box)
	var knee := CheckBox.new()
	knee.text = "Balance of fuel and time: the planner's choice"
	knee.button_pressed = settings_slider_default
	knee.toggled.connect(func(pressed: bool) -> void: settings_slider_default = pressed)
	column.add_child(knee)
	var slider_label := Label.new()
	slider_label.text = "Otherwise: 0 = least fuel, 1 = least time"
	column.add_child(slider_label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = settings_slider
	slider.custom_minimum_size = Vector2(300, 40)
	slider.value_changed.connect(func(value: float) -> void:
		settings_slider = value
		settings_slider_default = false
		knee.set_pressed_no_signal(false))
	column.add_child(slider)
	var aero_picker := OptionButton.new()
	aero_picker.custom_minimum_size = Vector2(0, 44)
	aero_picker.add_item("Aerobraking: automatic")
	aero_picker.add_item("Aerobraking: off (propulsive capture)")
	aero_picker.selected = 1 if settings_aero_off else 0
	aero_picker.item_selected.connect(func(chosen: int) -> void: settings_aero_off = chosen == 1)
	column.add_child(aero_picker)
	# (0.5.32, Jon) Repeat: what happens after a delivery. The ship flies back to the start (default plan, refuelled where needed) and loads again; after the last delivery it stays where it is.
	var repeat_head := Label.new()
	repeat_head.text = "Repeat"
	column.add_child(repeat_head)
	var repeat_picker := OptionButton.new()
	repeat_picker.custom_minimum_size = Vector2(0, 44)
	for repeat_name: String in ["Once", "A number of times", "Until an amount has been delivered", "Keep a minimum stock at the destination", "For ever"]:
		repeat_picker.add_item(repeat_name)
	repeat_picker.set_item_disabled(3, to_ship)   # a ship in orbit has no stock to keep
	repeat_picker.selected = repeat_mode
	repeat_picker.item_selected.connect(func(chosen: int) -> void:
		repeat_mode = chosen
		_build())
	column.add_child(repeat_picker)
	if repeat_mode >= 1 and repeat_mode <= 3:
		var repeat_row := HFlowContainer.new()
		repeat_row.add_theme_constant_override("h_separation", 8)
		column.add_child(repeat_row)
		var repeat_field := Label.new()
		repeat_field.text = str(["", "Trips", "kg to deliver in all", "Keep at least (kg) at the destination"][repeat_mode])
		repeat_row.add_child(repeat_field)
		var repeat_box := LineEdit.new()
		repeat_box.custom_minimum_size = Vector2(120, 44)
		repeat_box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		repeat_box.text = str([repeat_n_text, repeat_n_text, repeat_kg_text, repeat_stock_text][repeat_mode])
		repeat_box.text_changed.connect(func(text: String) -> void:
			if repeat_mode == 1:
				repeat_n_text = text
			elif repeat_mode == 2:
				repeat_kg_text = text
			else:
				repeat_stock_text = text)
		repeat_row.add_child(repeat_box)
	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 8)
	column.add_child(buttons)
	var save := Button.new()
	save.text = "Save settings"
	save.custom_minimum_size = Vector2(0, 44)
	save.pressed.connect(func() -> void:
		var settings := {"slider": -1.0 if settings_slider_default else settings_slider, "aero": "off" if settings_aero_off else "auto"}
		if not to_ship:
			var factor := UnitFormat.length_factor()
			var rp := maxf(settings_rp_text.replace(",", "").to_float() / factor, 0.0)
			var ra := maxf(settings_ra_text.replace(",", "").to_float() / factor, 0.0)
			settings["rp"] = minf(rp, ra)
			settings["ra"] = maxf(rp, ra)
		GameState.set_route_settings(n, settings)
		var mode_id := str(GameState.REPEAT_MODES[repeat_mode])
		var repeat_values := {}
		if mode_id != "once":
			repeat_values = {"mode": mode_id, "n": maxi(repeat_n_text.to_int(), 1), "kg": maxf(repeat_kg_text.replace(",", "").to_float(), 0.0), "stock": maxf(repeat_stock_text.replace(",", "").to_float(), 0.0)}
		GameState.set_route_repeat(n, repeat_values)
		var repeat_problem := GameState.route_repeat_problem(GameState.routes[n])
		_build()
		message_label.text = "Mission settings saved." + (" " + repeat_problem if repeat_problem != "" else ""))
	buttons.add_child(save)
	var reset := Button.new()
	reset.text = "Use the default plan"
	reset.custom_minimum_size = Vector2(0, 44)
	reset.pressed.connect(func() -> void:
		GameState.set_route_settings(n, {})
		route_settings_open = -1
		_build()
		message_label.text = "The route uses the default plan.")
	buttons.add_child(reset)
	column.add_child(HSeparator.new())


## (0.5.25, Jon) The list of the ships that are at the body (landed on it or in orbit round it); picking one makes it the selected ship.
func _add_ship_picker() -> void:
	var here: Array = GameState.ships_at(ops_body)
	if here.is_empty():
		_add_note(header, "No ship is at this body.")
		return
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(0, 44)
	var active_at := -1
	for n in here.size():
		var entry: Dictionary = here[n]
		picker.add_item("%s (%s)" % [str(entry["name"]), "landed" if bool(entry["landed"]) else "in orbit"])
		if int(entry["index"]) == GameState.active_ship:
			active_at = n
	if active_at < 0:
		picker.add_item("Select a ship here ...")   # the selected ship is somewhere else
		picker.selected = picker.item_count - 1
	else:
		picker.selected = active_at
	picker.item_selected.connect(func(chosen: int) -> void:
		if chosen < here.size() and GameState.switch_ship(int((here[chosen] as Dictionary)["index"])):
			_build())
	header.add_child(picker)


## The goods of several facilities added together, as text.
func _goods_text_of(list: Array) -> String:
	var sum: Dictionary = {}
	for facility: Dictionary in list:
		var goods := GameState.facility_goods(facility)
		for resource_id: String in goods:
			sum[resource_id] = float(sum.get(resource_id, 0.0)) + float(goods[resource_id])
	var stored: PackedStringArray = []
	for resource_id: String in GameState.resource_order:
		if float(sum.get(resource_id, 0.0)) > 0.0:
			stored.append("%s %s %s" % [str(GameState.resource_types[resource_id]["name"]), GameState.thousands(UnitFormat.mass_kg(float(sum[resource_id]))), UnitFormat.mass_kg_unit()])
	if float(sum.get("propellant", 0.0)) > 0.0:   # (0.5.26) propellant is kept in the depot too
		stored.append("Propellant %s %s" % [GameState.thousands(UnitFormat.mass_kg(float(sum["propellant"]))), UnitFormat.mass_kg_unit()])
	return ", ".join(stored) if not stored.is_empty() else "nothing"


## (0.5.24) One section per facility type of the body, in the colour of its type. (0.5.25, Jon) The facilities of a type are combined: "Mine (x 2)" shows the totals of
## stock and output, and every facility has its own Pack up button under it.
func _add_facilities() -> void:
	var unit := UnitFormat.mass_kg_unit()
	var groups: Dictionary = {}   # "type" or "type/orbit" -> the facilities
	var order: Array = []
	for facility: Dictionary in GameState.facilities_at(ops_body):
		var key := str(facility.get("type", "")) + ("" if GameState.is_ground_facility(facility) else "/orbit")
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		(groups[key] as Array).append(facility)
	for key: Variant in order:
		var list: Array = groups[key]
		var first: Dictionary = list[0]
		var kind := str(first["kind"])
		var type_name := str(GameState.facility_types[str(first["type"])]["name"]) if GameState.facility_types.has(str(first["type"])) else str(first["name"])
		var head := Label.new()
		head.text = "%s%s%s" % [type_name, (" (x %d)" % list.size()) if list.size() > 1 else "", "" if GameState.is_ground_facility(first) else " (orbit)"]
		head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
		head.add_theme_color_override("font_color", _colour_of(first))
		column.add_child(head)
		var output_kg := 0.0
		for facility: Dictionary in list:
			output_kg += GameState.facility_output_per_day(facility)
		var power := roundi(100.0 * GameState.power_share(first))
		match kind:
			"depot":
				var kits := 0
				for facility: Dictionary in list:
					kits += (facility.get("kits", []) as Array).size()
				_add_note(column, "In the depot: %s; %d kit%s." % [_goods_text_of(list), kits, "" if kits == 1 else "s"])
			"shipyard":
				_add_note(column, "Sells goods and kits at the Earth price. Warehouse: %s." % _goods_text_of(list))
			"mine":
				var by_resource: Dictionary = {}
				for facility: Dictionary in list:
					var one := GameState.mine_output_by_resource(facility)
					for resource_id: String in one:
						by_resource[resource_id] = float(by_resource.get(resource_id, 0.0)) + float(one[resource_id])
				var output: PackedStringArray = []
				for resource_id: String in by_resource:
					output.append("%s +%s %s/day" % [str(GameState.resource_types[resource_id]["name"]).to_lower(), GameState.thousands(UnitFormat.mass_kg(float(by_resource[resource_id]))), unit])
				_add_note(column, "Mining: %s (power %d%%). Everything goes into the depot." % [", ".join(output) if not output.is_empty() else "idle (every resource is at its goal, or has no share)", power])
			"processor":
				var recipe := GameState.recipe_of(first)
				_add_note(column, "%s: up to %s %s/day at %d%% power. The product goes into the depot." % [str(recipe.get("name", "")), GameState.thousands(UnitFormat.mass_kg(output_kg)), unit, power])
				_add_input_note(first)
			"propellant_plant":
				_add_note(column, "Propellant: up to %s %s/day at %d%% power. It goes into the depot." % [GameState.thousands(UnitFormat.mass_kg(output_kg)), unit, power])
				_add_input_note(first)
		var type_id := str(first.get("type", ""))
		if GameState.facility_types.has(type_id) and (GameState.facility_types[type_id] as Dictionary).has("kit"):
			for facility: Dictionary in list:
				var problem := GameState.undeploy_problem(facility)
				var pack := Button.new()
				pack.text = "Pack up %s into its kit" % str(facility["name"])
				pack.custom_minimum_size = Vector2(0, 44)
				pack.disabled = problem != ""
				var facility_id := str(facility["id"])
				pack.pressed.connect(func() -> void:
					var text := GameState.undeploy_facility(facility_id)
					_build()
					message_label.text = text)
				column.add_child(pack)
				if problem != "":
					_add_note(column, problem)
		column.add_child(HSeparator.new())


## The input of a refinery: taken by itself from the mines, the depot and the processors at the body.
func _add_input_note(facility: Dictionary) -> void:
	var input_id := GameState.feed_resource(facility)
	var input_name := str(GameState.resource_types[input_id]["name"]).to_lower() if GameState.resource_types.has(input_id) else "nothing"
	_add_note(column, "Input (%s): taken by itself from the mines, the depot and the processors at this body (%s %s there now)." % [input_name,
			GameState.thousands(UnitFormat.mass_kg(GameState.feed_available_kg(facility) + GameState.feed_kg(facility))), UnitFormat.mass_kg_unit()])


## (0.5.24, Jon) The mining menu of the body: the share of each resource in the mining of all its mines (a percentage of the mining capacity) and a goal for each resource
## (kg at the body; when it is reached the resource is left out of the split until the stock falls, 0 = no goal).
func _add_mining_menu() -> void:
	if GameState.mines_at(ops_body).is_empty():
		return
	var head := Label.new()
	head.text = "Mining split and goals (%d mine%s)" % [GameState.mines_at(ops_body).size(), "" if GameState.mines_at(ops_body).size() == 1 else "s"]
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	_add_note(column, "The mines of this body share their capacity between the resources in these percentages. A resource at its goal is left out and its share goes to the others. 0 as a goal means no goal.")
	var resources: Array = GameState.minable_resources(ops_body)
	var total := 0.0
	for resource_id: Variant in resources:
		total += GameState.mine_share(ops_body, str(resource_id))
	for resource_id: Variant in resources:
		var id := str(resource_id)
		var availability := float((GameState.bodies[ops_body]["resources"][id] as Dictionary).get("availability", 0.0))
		var name_label := Label.new()
		name_label.text = "%s (availability %d%%), %s %s at the body" % [str(GameState.resource_types[id]["name"]), roundi(100.0 * availability), GameState.thousands(UnitFormat.mass_kg(GameState.body_stock_kg(ops_body, id))), UnitFormat.mass_kg_unit()]
		column.add_child(name_label)
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		column.add_child(row)
		var share_label := Label.new()
		share_label.text = "Share %"
		row.add_child(share_label)
		var share_box := LineEdit.new()
		share_box.text = String.num(roundf(100.0 * GameState.mine_share(ops_body, id) / total) if total > 0.0 else 0.0, 0)
		share_box.custom_minimum_size = Vector2(90, 44)
		share_box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		row.add_child(share_box)
		share_boxes[id] = share_box
		var goal_label := Label.new()
		goal_label.text = "Goal (kg)"
		row.add_child(goal_label)
		var goal_box := LineEdit.new()
		goal_box.text = String.num(GameState.goal_of(ops_body, "mine_goal", id), 0)
		goal_box.custom_minimum_size = Vector2(140, 44)
		goal_box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		row.add_child(goal_box)
		goal_boxes[id] = goal_box
	var fractions := GameState.mining_fractions(ops_body)
	var working: PackedStringArray = []
	for resource_id: String in fractions:
		working.append("%s %d%%" % [str(GameState.resource_types[resource_id]["name"]).to_lower(), roundi(100.0 * float(fractions[resource_id]))])
	_add_note(column, "At work now: %s." % (", ".join(working) if not working.is_empty() else "nothing (every resource is at its goal, or has no share)"))
	var apply := Button.new()
	apply.text = "Apply split and goals"
	apply.custom_minimum_size = Vector2(0, 44)
	apply.pressed.connect(_on_apply_mining)
	column.add_child(apply)
	column.add_child(HSeparator.new())


func _on_apply_mining() -> void:
	var shares: Dictionary = {}
	var goals: Dictionary = {}
	for id: String in share_boxes:
		shares[id] = maxf((share_boxes[id] as LineEdit).text.replace(",", "").to_float(), 0.0)
		goals[id] = maxf((goal_boxes[id] as LineEdit).text.replace(",", "").to_float(), 0.0)
	var text := GameState.apply_mining_menu(ops_body, shares, goals)
	_build()
	message_label.text = text


## (0.5.24, Jon) Production goals of the body: for each product of its plants, smelters and factories the most of it to hold at the body; the plant, smelter or factory waits when the goal is reached (0 = no goal).
func _add_production_goals() -> void:
	var products: Array = []
	for facility: Dictionary in GameState.facilities_at(ops_body):
		var product := ""
		if str(facility["kind"]) == "propellant_plant":
			product = "propellant"
		elif str(facility["kind"]) == "processor":
			product = str(GameState.recipe_of(facility).get("output", ""))
		if product != "" and not products.has(product):
			products.append(product)
	if products.is_empty():
		return
	var head := Label.new()
	head.text = "Production goals"
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	_add_note(column, "A plant, smelter or factory waits while the body holds its goal of the product. 0 means no goal.")
	for product: Variant in products:
		var id := str(product)
		var product_name := "Propellant" if id == "propellant" else str(GameState.resource_types[id]["name"])
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		column.add_child(row)
		var label := Label.new()
		label.text = "%s (%s %s at the body), goal (kg)" % [product_name, GameState.thousands(UnitFormat.mass_kg(GameState.body_stock_kg(ops_body, id))), UnitFormat.mass_kg_unit()]
		row.add_child(label)
		var box := LineEdit.new()
		box.text = String.num(GameState.goal_of(ops_body, "prod_goal", id), 0)
		box.custom_minimum_size = Vector2(140, 44)
		box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		row.add_child(box)
		prod_boxes[id] = box
	var apply := Button.new()
	apply.text = "Apply production goals"
	apply.custom_minimum_size = Vector2(0, 44)
	apply.pressed.connect(_on_apply_production)
	column.add_child(apply)
	column.add_child(HSeparator.new())


func _on_apply_production() -> void:
	var goals: Dictionary = {}
	for id: String in prod_boxes:
		goals[id] = maxf((prod_boxes[id] as LineEdit).text.replace(",", "").to_float(), 0.0)
	var text := GameState.apply_production_goals(ops_body, goals)
	_build()
	message_label.text = text


## (0.5.21, Jon) Equipment kits. (0.5.24) The kits in the depot of the body can be deployed there with no ship; a ship at the body buys kits at a shipyard, loads them free of charge
## from the depot, and offloads them (refund at a shipyard, into the depot at a depot).
func _add_kits() -> void:
	var stored: Array = GameState.depot_kits_at(ops_body)
	var ship_here := _ship_here()
	var yard := ship_here and not GameState.facility_here("shipyard").is_empty()
	if not yard and stored.is_empty() and not (ship_here and (not GameState.cargo.is_empty() or not GameState.cargo_facility().is_empty())):
		return
	var unit := UnitFormat.mass_kg_unit()
	var head := Label.new()
	head.text = "Equipment kits"
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	for type_id: String in GameState.kit_type_ids():
		var name_text := str(GameState.facility_types[type_id]["name"]).to_lower()
		var on_board := GameState.cargo.count(type_id) if ship_here else 0
		var in_store := stored.count(type_id)
		if not yard and on_board == 0 and in_store == 0:
			continue
		var kit: Dictionary = GameState.facility_types[type_id]["kit"]
		_add_note(column, "%s kit: %s %s; %d in the depot%s%s." % [name_text.capitalize(), GameState.thousands(UnitFormat.mass_kg(float(kit["mass_kg"]))), unit, in_store,
				(", %d on board" % on_board) if ship_here else "", (", price %s EUR here" % GameState.thousands(GameState.kit_cost_here(type_id))) if yard else ""])
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		column.add_child(row)
		if in_store > 0:
			var site_problem := GameState.kit_site_problem(type_id, ops_body)
			var deploy_button := Button.new()
			deploy_button.text = "Deploy %s kit here" % name_text
			deploy_button.custom_minimum_size = Vector2(0, 44)
			deploy_button.disabled = site_problem != ""
			deploy_button.pressed.connect(func() -> void:
				var text := GameState.deploy_kit_from_depot(type_id, ops_body)
				_build()
				message_label.text = text)
			row.add_child(deploy_button)
			if site_problem != "":
				_add_note(column, site_problem)
		if ship_here:
			var load_button := Button.new()
			load_button.text = "Load %s kit" % name_text
			load_button.custom_minimum_size = Vector2(0, 44)
			load_button.disabled = GameState.kit_load_problem(type_id) != ""
			load_button.pressed.connect(func() -> void:
				var text := GameState.load_kit(type_id)
				_build()
				message_label.text = text)
			row.add_child(load_button)
			if on_board > 0:
				var offload_button := Button.new()
				offload_button.text = "Offload %s kit" % name_text
				offload_button.custom_minimum_size = Vector2(0, 44)
				offload_button.disabled = GameState.kit_offload_problem(type_id) != ""
				offload_button.pressed.connect(func() -> void:
					var text := GameState.offload_kit(type_id)
					_build()
					message_label.text = text)
				row.add_child(offload_button)
	column.add_child(HSeparator.new())


## (0.5.4) With a ship at a propellant plant: the stock of the plants and the tank, with Load (plants to tank) and Unload (tank to plants).
func _add_propellant() -> void:
	var place := GameState.propellant_place()   # (0.5.31, Jon) a depot of the player (ground or orbit) or a shipyard
	if place.is_empty():
		return
	var at_yard := not GameState.is_player_built(place)
	var unit := UnitFormat.mass_kg_unit()
	var head := Label.new()
	head.text = "Propellant: tank %s of %s %s" % [GameState.thousands(UnitFormat.mass_kg(GameState.fuel_of(GameState.active_ship))),
			GameState.thousands(UnitFormat.mass_kg(GameState.ship_fuel_capacity_kg)), unit]
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	if at_yard:
		_add_note(column, "%s sells propellant at %s EUR/kg and buys it back at the same price." % [str(place["name"]), GameState.thousands(GameState.propellant_price_here())])
	else:
		_add_note(column, "The depot here holds %s %s of propellant." % [GameState.thousands(UnitFormat.mass_kg(float(GameState.facility_goods(place).get("propellant", 0.0)))), unit])
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	column.add_child(row)
	var box := LineEdit.new()
	box.text = String.num(DEFAULT_AMOUNT_KG, 0)
	box.custom_minimum_size = Vector2(120, 44)
	box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	row.add_child(box)
	amount_boxes["propellant"] = box
	var load_button := Button.new()
	load_button.text = "Buy" if at_yard else "Load"
	load_button.custom_minimum_size = Vector2(110, 44)
	load_button.pressed.connect(func() -> void: _act("propellant", "fuel_load"))
	row.add_child(load_button)
	var unload_button := Button.new()
	unload_button.text = "Sell" if at_yard else "Unload"
	unload_button.custom_minimum_size = Vector2(130, 44)
	unload_button.pressed.connect(func() -> void: _act("propellant", "fuel_unload"))
	row.add_child(unload_button)
	column.add_child(HSeparator.new())


func _add_resource(resource_id: String, at_yard: bool, depot: Dictionary) -> void:
	var type: Dictionary = GameState.resource_types[resource_id]
	var price: Variant = GameState.goods_price_here(resource_id)   # (0.5.7) less than the orbital price at a ground shipyard
	var in_depot := GameState.loadable_kg(resource_id)   # (0.5.14) in the mines, processors and depot at this place
	# (0.5.4, Jon) the amount box and the buttons are only shown where something can be done with the good: it is on the ship or in the depot, or the shipyard sells it
	if GameState.stock_of(resource_id) <= 0.0 and in_depot <= 0.0 and not (price != null and at_yard):
		return
	column.add_child(HSeparator.new())
	var head := Label.new()
	head.text = "%s: %s %s on board" % [str(type["name"]), GameState.thousands(UnitFormat.mass_kg(GameState.stock_of(resource_id))), UnitFormat.mass_kg_unit()]
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	_add_note(column, "%s, density %s kg/m3, %s." % [str(GameState.storage_class_names.get(str(type["storage_class"]), str(type["storage_class"]))),
			GameState.thousands(float(type["density_kg_m3"])), ("price %s EUR/kg at the shipyard" % GameState.thousands(float(price))) if price != null else "price 0 EUR/kg (it has no value yet and is not for sale: mines and factories make it)"])
	if in_depot > 0.0:
		_add_note(column, "Available to load here: %s %s." % [GameState.thousands(UnitFormat.mass_kg(in_depot)), UnitFormat.mass_kg_unit()])
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	column.add_child(row)
	var box := LineEdit.new()
	box.text = String.num(DEFAULT_AMOUNT_KG, 0)
	box.custom_minimum_size = Vector2(120, 44)
	box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	row.add_child(box)
	amount_boxes[resource_id] = box
	if price != null:
		var buy := Button.new()
		buy.text = "Buy"
		buy.custom_minimum_size = Vector2(110, 44)
		buy.disabled = not at_yard
		buy.pressed.connect(func() -> void: _act(resource_id, "buy"))
		row.add_child(buy)
	if in_depot > 0.0:
		var load_button := Button.new()
		load_button.text = "Load"
		load_button.custom_minimum_size = Vector2(110, 44)
		load_button.pressed.connect(func() -> void: _act(resource_id, "load"))
		row.add_child(load_button)
	if not depot.is_empty():   # (0.5.24) goods are only unloaded into a depot or a shipyard; jettisoning is on the Ship status screen
		var remove := Button.new()
		remove.text = "Unload"
		remove.custom_minimum_size = Vector2(130, 44)
		remove.disabled = GameState.stock_of(resource_id) <= 0.0
		remove.pressed.connect(func() -> void: _act(resource_id, "unload"))
		row.add_child(remove)


func _amount_of(resource_id: String) -> float:
	var box: LineEdit = amount_boxes.get(resource_id)
	if box == null:
		return 0.0
	return maxf(box.text.replace(",", "").to_float(), 0.0)


func _act(resource_id: String, action: String) -> void:
	var kg := _amount_of(resource_id)
	var text := ""
	match action:
		"buy":
			text = GameState.buy_resource(resource_id, kg)
		"load":
			text = GameState.load_from_depot(resource_id, kg)
		"unload":
			text = GameState.unload_resource(resource_id, kg)
		"fuel_load":
			text = GameState.load_propellant(kg)
		_:
			text = GameState.unload_propellant(kg)
	_build()
	message_label.text = text


func _add_note(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(100, 0)
	label.add_theme_color_override("font_color", NOTE_COLOUR)
	parent.add_child(label)


func _on_back() -> void:
	get_tree().change_scene_to_file("res://main.tscn")


## Android back button: the same as the Back button.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
