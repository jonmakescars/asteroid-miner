extends Control
## (0.5.1, economy step E4) The Cargo screen: the goods the selected ship carries (the eight resources of data/resources.json), their storage class and density,
## and, at a shipyard, buying the goods that are imported from Earth (electronics, structural parts). The mass of the goods counts in the delta-v of the ship.
## (0.5.3, E5) At a shipyard goods are bought and unloaded goods are refunded at the price; at a cargo depot of the player (Moon, Mars) goods are loaded and unloaded
## free of charge; elsewhere goods can only be jettisoned (no refund).
## (0.5.4, E5) Propellant at a propellant plant (plant stock to tank and back), goods between docked ships, and the amount box only where something can be done.

const MOBILE_UI_SCALE := 2.0
const NOTE_COLOUR := Color(0.6, 0.65, 0.75)
const DEFAULT_AMOUNT_KG := 1000.0

var header: VBoxContainer   # (0.5.2, Jon) the part that stays at the top: title, ship, payload and hold, messages
var column: VBoxContainer   # the part that scrolls: the resources
var amount_boxes: Dictionary = {}   # resource id -> LineEdit
var message_label: Label
var partner_index := -1   # (0.5.4) the docked ship that goods are moved to and from (an index of GameState.ships)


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
	column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	var back_button := Button.new()
	back_button.text = "Back"
	back_button.custom_minimum_size = Vector2(160, 48)
	back_button.pressed.connect(_on_back)
	outer.add_child(back_button)   # (0.5.2) fixed at the bottom
	_build()


func _build() -> void:
	for child in header.get_children():
		child.queue_free()
	for child in column.get_children():
		child.queue_free()
	amount_boxes = {}
	var title := Label.new()
	title.text = "Cargo"
	title.add_theme_font_size_override("font_size", UserSettings.text_px(28))
	header.add_child(title)
	var place := GameState.ship_place()   # (0.5.15) a ship landed on a small moon is at the moon
	var at_yard := place != "" and not GameState.facility_here("shipyard").is_empty()
	var depot := GameState.cargo_facility()   # (0.5.3) the shipyard or cargo depot where the ship is
	var player_depot := not depot.is_empty() and GameState.is_player_built(depot)
	var place_note := ""
	if at_yard:
		place_note = " (shipyard: goods are bought, and unloaded goods are refunded at the price)"
	elif player_depot:
		place_note = " (%s: goods are loaded and unloaded free of charge)" % str(depot["name"]).to_lower()
	var where := "landed on %s%s" if GameState.on_ground_now() else "in orbit round %s%s"   # (0.5.7) the ground and the orbit are different places
	_add_note(header, "Ship: %s, %s." % [GameState.ship_name, (where % [str(GameState.bodies[place]["name"]), place_note]) if place != "" else "between bodies"])
	for source: Dictionary in GameState.load_sources():   # (0.5.15) the mine, the depot and the warehouse of a shipyard are listed apart
		var stored: PackedStringArray = []
		var source_goods := GameState.facility_goods(source)
		for resource_id: String in GameState.resource_order:
			if float(source_goods.get(resource_id, 0.0)) > 0.0:
				stored.append("%s %s %s" % [str(GameState.resource_types[resource_id]["name"]), GameState.thousands(UnitFormat.mass_kg(float(source_goods[resource_id]))), UnitFormat.mass_kg_unit()])
		var kind := str(source["kind"])
		_add_note(header, "%s: %s." % ["In the mine" if kind == "mine" else ("In the shipyard warehouse" if kind == "shipyard" else ("In the %s" % str(source["name"]).get_slice(" on ", 0).to_lower() if kind == "processor" else "In the depot")), ", ".join(stored) if not stored.is_empty() else "nothing"])
	var partners: Array = GameState.docked_direct(GameState.active_ship)
	if partners.is_empty():
		partner_index = -1
	else:
		if not partners.has(partner_index):
			partner_index = int(partners[0])
		if partners.size() > 1:
			var picker := OptionButton.new()
			picker.custom_minimum_size = Vector2(0, 40)
			for other: int in partners:
				picker.add_item(GameState.ship_name_at(other))
			picker.selected = partners.find(partner_index)
			picker.item_selected.connect(func(chosen: int) -> void:
				partner_index = int(partners[chosen])
				_build())
			header.add_child(picker)
		_add_note(header, "Docked with %s: payload %s of %s %s, hold %s of %s m3. Goods can be moved between the ships." % [GameState.ship_name_at(partner_index),
				GameState.thousands(UnitFormat.mass_kg(GameState.cargo_mass_of(partner_index))), GameState.thousands(UnitFormat.mass_kg(GameState.payload_of(partner_index))), UnitFormat.mass_kg_unit(),
				String.num(GameState.goods_volume_of(partner_index), 1), String.num(GameState.hold_volume_of(partner_index), 1)])
	var mass_unit := UnitFormat.mass_kg_unit()
	var expected_id := str(GameState.ship_design.get("expected_cargo", ""))
	var expected_text := (" (planned for %s)" % str(GameState.resource_types[expected_id]["name"]).to_lower()) if GameState.resource_types.has(expected_id) else ""
	_add_note(header, "Payload: %s of %s %s. Hold: %s of %s m3%s. Budget: %s EUR." % [
			GameState.thousands(UnitFormat.mass_kg(GameState.cargo_mass_kg())), GameState.thousands(UnitFormat.mass_kg(GameState.ship_payload_kg)), mass_unit,
			String.num(GameState.cargo_volume_m3(), 1), String.num(GameState.hold_volume_m3(), 1), expected_text, GameState.thousands(GameState.budget_eur)])
	if not GameState.cargo.is_empty():
		var kits: PackedStringArray = []
		for type_id in GameState.cargo:
			kits.append("%s kit (%s %s)" % [str(GameState.facility_types[type_id]["name"]), GameState.thousands(UnitFormat.mass_kg(float(GameState.facility_types[type_id]["kit"]["mass_kg"]))), mass_unit])
		_add_note(header, "Equipment: %s." % ", ".join(kits))
	var classes := GameState.stock_by_class()
	if not classes.is_empty():
		var parts: PackedStringArray = []
		for class_id: String in classes:
			parts.append("%s %s %s" % [str(GameState.storage_class_names.get(class_id, class_id)), GameState.thousands(UnitFormat.mass_kg(float(classes[class_id]))), mass_unit])
		_add_note(header, "By storage class: %s." % ", ".join(parts))
	message_label = Label.new()
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.custom_minimum_size = Vector2(100, 0)
	message_label.add_theme_color_override("font_color", UserSettings.colour("warning"))
	header.add_child(message_label)
	_add_propellant()
	_add_mine()
	_add_processors()
	_add_kits()
	for resource_id: String in GameState.resource_order:
		_add_resource(resource_id, at_yard, depot)


## (0.5.14) At a mine: the resource it works on (selected by the player), its output and its stock. Goods are loaded from the stock below, like from a depot.
func _add_mine() -> void:
	var mine := GameState.mine_here()
	if mine.is_empty():
		return
	var unit := UnitFormat.mass_kg_unit()
	var head := Label.new()
	head.text = "%s" % str(mine["name"])
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	var available: Array = GameState.mine_resources_at(mine)
	var selected := str(mine.get("mine_resource", ""))
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(0, 40)
	for resource_id: Variant in available:
		picker.add_item(str(GameState.resource_types[str(resource_id)]["name"]))
	picker.selected = maxi(available.find(selected), 0)
	picker.item_selected.connect(func(chosen: int) -> void:
		var text := GameState.set_mine_resource(str(available[chosen]))
		_build()
		message_label.text = text)
	column.add_child(picker)
	_add_note(column, "Mining %s: +%s %s/day at %d%% power; stock %s of %s %s (the goods are loaded below, free of charge)." % [str(GameState.resource_types[selected]["name"]).to_lower() if GameState.resource_types.has(selected) else "nothing",
			GameState.thousands(UnitFormat.mass_kg(GameState.facility_output_per_day(mine))), unit, roundi(100.0 * GameState.power_share(mine)),
			GameState.thousands(UnitFormat.mass_kg(GameState.goods_total_kg(mine))), GameState.thousands(UnitFormat.mass_kg(float(mine["storage_capacity_kg"]))), unit])
	column.add_child(HSeparator.new())


## (0.5.21, Jon) Equipment kits: bought and loaded at a shipyard (or loaded free of charge from a cargo depot that holds one), offloaded at a shipyard (refund at the price) or into a cargo depot.
func _add_kits() -> void:
	var yard := not GameState.facility_here("shipyard").is_empty()
	var stored: Array = GameState.kits_in_depot_here()
	if not yard and stored.is_empty() and GameState.cargo.is_empty() and GameState.cargo_facility().is_empty():
		return
	var unit := UnitFormat.mass_kg_unit()
	var head := Label.new()
	head.text = "Equipment kits"
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	if not stored.is_empty():
		var in_depot: PackedStringArray = []
		for type_id: String in GameState.kit_type_ids():
			var count := stored.count(type_id)
			if count > 0:
				in_depot.append("%d x %s kit" % [count, str(GameState.facility_types[type_id]["name"]).to_lower()])
		_add_note(column, "In the depot: %s." % ", ".join(in_depot))
	for type_id: String in GameState.kit_type_ids():
		var name_text := str(GameState.facility_types[type_id]["name"]).to_lower()
		var on_board := GameState.cargo.count(type_id)
		var in_store := stored.count(type_id)
		if not yard and on_board == 0 and in_store == 0:
			continue
		var kit: Dictionary = GameState.facility_types[type_id]["kit"]
		_add_note(column, "%s kit: %s %s, %s on board%s." % [name_text.capitalize(), GameState.thousands(UnitFormat.mass_kg(float(kit["mass_kg"]))), unit, on_board,
				(", price %s EUR here" % GameState.thousands(GameState.kit_cost_here(type_id))) if yard else ""])
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		column.add_child(row)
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


## (0.5.23) The input of a refinery (plant, smelter, factory): what the body offers by itself. No manual feeding any more (Jon): hauled goods are unloaded into the depot.
func _add_feed(facility: Dictionary) -> void:
	var unit := UnitFormat.mass_kg_unit()
	var input_id := GameState.feed_resource(facility)
	var input_name := str(GameState.resource_types[input_id]["name"]).to_lower() if GameState.resource_types.has(input_id) else "nothing"
	_add_note(column, "Input (%s): taken by itself from the mine, the depot and the processors at this body (%s %s there now; goods you haul here are unloaded into the depot); it makes up to %s %s/day at %d%% power." % [input_name,
			GameState.thousands(UnitFormat.mass_kg(GameState.feed_available_kg(facility) + GameState.feed_kg(facility))), unit,
			GameState.thousands(UnitFormat.mass_kg(GameState.facility_output_per_day(facility))), unit, roundi(100.0 * GameState.power_share(facility))])


## (0.5.22) At a smelter or a factory: the product in its stock (loaded below, free of charge) and its input.
func _add_processors() -> void:
	for facility: Dictionary in GameState.processors_here():
		var head := Label.new()
		head.text = str(facility["name"])
		head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
		column.add_child(head)
		var recipe := GameState.recipe_of(facility)
		_add_note(column, "%s: stock %s of %s %s (the product is loaded below, free of charge)." % [str(recipe.get("name", "")), GameState.thousands(UnitFormat.mass_kg(GameState.goods_total_kg(facility))),
				GameState.thousands(UnitFormat.mass_kg(float(facility["storage_capacity_kg"]))), UnitFormat.mass_kg_unit()])
		_add_feed(facility)
		column.add_child(HSeparator.new())


## (0.5.4) At a propellant plant: the stock of the plant and the tank, with Load (plant to tank) and Unload (tank to plant).
func _add_propellant() -> void:
	var plant := GameState.plant_here()
	if plant.is_empty():
		return
	var unit := UnitFormat.mass_kg_unit()
	var head := Label.new()
	head.text = "Propellant: tank %s of %s %s" % [GameState.thousands(UnitFormat.mass_kg(GameState.fuel_of(GameState.active_ship))),
			GameState.thousands(UnitFormat.mass_kg(GameState.ship_fuel_capacity_kg)), unit]
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	_add_note(column, "%s: %s of %s %s in stock." % [str(plant["name"]), GameState.thousands(UnitFormat.mass_kg(float(plant["stock_kg"]))),
			GameState.thousands(UnitFormat.mass_kg(float(plant["storage_capacity_kg"]))), unit])
	# (0.5.21, Jon) the plant only refines: it needs water in its feed stock; (0.5.22) it takes it by itself from the mine and the depot at its body
	_add_feed(plant)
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
	load_button.text = "Load"
	load_button.custom_minimum_size = Vector2(110, 44)
	load_button.pressed.connect(func() -> void: _act("propellant", "fuel_load"))
	row.add_child(load_button)
	var unload_button := Button.new()
	unload_button.text = "Unload"
	unload_button.custom_minimum_size = Vector2(130, 44)
	unload_button.pressed.connect(func() -> void: _act("propellant", "fuel_unload"))
	row.add_child(unload_button)
	column.add_child(HSeparator.new())


func _add_resource(resource_id: String, at_yard: bool, depot: Dictionary) -> void:
	var type: Dictionary = GameState.resource_types[resource_id]
	column.add_child(HSeparator.new())
	var price: Variant = GameState.goods_price_here(resource_id)   # (0.5.7) less than the orbital price at a ground shipyard
	var head := Label.new()
	head.text = "%s: %s %s on board" % [str(type["name"]), GameState.thousands(UnitFormat.mass_kg(GameState.stock_of(resource_id))), UnitFormat.mass_kg_unit()]
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	_add_note(column, "%s, density %s kg/m3, %s." % [str(GameState.storage_class_names.get(str(type["storage_class"]), str(type["storage_class"]))),
			GameState.thousands(float(type["density_kg_m3"])), ("price %s EUR/kg at the shipyard" % GameState.thousands(float(price))) if price != null else "price 0 EUR/kg (it has no value yet and is not for sale: mines and factories make it)"])
	var in_depot := GameState.loadable_kg(resource_id)   # (0.5.14) in the mine and the depot at this place
	if in_depot > 0.0:
		_add_note(column, "Available to load here: %s %s." % [GameState.thousands(UnitFormat.mass_kg(in_depot)), UnitFormat.mass_kg_unit()])
	var on_partner := 0.0
	if partner_index >= 0:
		on_partner = float(GameState.goods_of(partner_index).get(resource_id, 0.0))
		if on_partner > 0.0:
			_add_note(column, "On %s: %s %s." % [GameState.ship_name_at(partner_index), GameState.thousands(UnitFormat.mass_kg(on_partner)), UnitFormat.mass_kg_unit()])
	# (0.5.4, Jon) the amount box and the buttons are only shown where something can be done with the good: it is on the ship, in the depot or on the docked ship, or the shipyard sells it
	if GameState.stock_of(resource_id) <= 0.0 and in_depot <= 0.0 and on_partner <= 0.0 and not (price != null and at_yard):
		return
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
	var remove := Button.new()
	remove.text = "Unload" if not depot.is_empty() else "Jettison"   # (0.5.3) at a shipyard or depot the goods are unloaded; elsewhere they are thrown off
	remove.custom_minimum_size = Vector2(130, 44)
	remove.disabled = GameState.stock_of(resource_id) <= 0.0
	remove.pressed.connect(func() -> void: _act(resource_id, "unload" if not depot.is_empty() else "jettison"))
	row.add_child(remove)
	if partner_index >= 0:   # (0.5.4) goods between the docked ships
		var take := Button.new()
		take.text = "Take"
		take.custom_minimum_size = Vector2(100, 44)
		take.disabled = on_partner <= 0.0
		take.pressed.connect(func() -> void: _act(resource_id, "take"))
		row.add_child(take)
		var give := Button.new()
		give.text = "Give"
		give.custom_minimum_size = Vector2(100, 44)
		give.disabled = GameState.stock_of(resource_id) <= 0.0
		give.pressed.connect(func() -> void: _act(resource_id, "give"))
		row.add_child(give)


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
		"fuel_unload":
			text = GameState.unload_propellant(kg)
		"take":
			text = GameState.move_goods(partner_index, GameState.active_ship, resource_id, kg)
		"give":
			text = GameState.move_goods(GameState.active_ship, partner_index, resource_id, kg)
		_:
			text = GameState.jettison_resource(resource_id, kg)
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
