extends Control
## (0.5.24, Jon) The Ship status screen: what the selected ship carries (goods, kits, propellant), its payload and hold, and Jettison for the goods.
## When another ship is docked to it, goods can be taken from it and given to it (this was on the Cargo screen, now Operations, until 0.5.23).
## Loading and unloading at a body, and buying, are on the Operations screen.

const MOBILE_UI_SCALE := 2.0
const NOTE_COLOUR := Color(0.6, 0.65, 0.75)
const DEFAULT_AMOUNT_KG := 1000.0

var header: VBoxContainer
var column: VBoxContainer
var amount_boxes: Dictionary = {}   # resource id -> LineEdit
var message_label: Label
var partner_index := -1   # the docked ship that goods are moved to and from (an index of GameState.ships)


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
	outer.add_child(back_button)
	_build()


func _build() -> void:
	for child in header.get_children():
		child.queue_free()
	for child in column.get_children():
		child.queue_free()
	amount_boxes = {}
	var title := Label.new()
	title.text = "Ship status"
	title.add_theme_font_size_override("font_size", UserSettings.text_px(28))
	header.add_child(title)
	var place := GameState.ship_place()
	var where := "landed on %s" if GameState.on_ground_now() else "in orbit round %s"
	_add_note(header, "Ship: %s, %s." % [GameState.ship_name, (where % str(GameState.bodies[place]["name"])) if place != "" else "between bodies"])
	var unit := UnitFormat.mass_kg_unit()
	_add_note(header, "Propellant: %s of %s %s. Payload: %s of %s %s. Hold: %s of %s m3." % [GameState.thousands(UnitFormat.mass_kg(GameState.fuel_of(GameState.active_ship))),
			GameState.thousands(UnitFormat.mass_kg(GameState.ship_fuel_capacity_kg)), unit, GameState.thousands(UnitFormat.mass_kg(GameState.cargo_mass_kg())),
			GameState.thousands(UnitFormat.mass_kg(GameState.ship_payload_kg)), unit, String.num(GameState.cargo_volume_m3(), 1), String.num(GameState.hold_volume_m3(), 1)])
	if not GameState.cargo.is_empty():
		var kits: PackedStringArray = []
		for type_id in GameState.cargo:
			kits.append("%s kit (%s %s)" % [str(GameState.facility_types[type_id]["name"]), GameState.thousands(UnitFormat.mass_kg(float(GameState.facility_types[type_id]["kit"]["mass_kg"]))), unit])
		_add_note(header, "Equipment: %s." % ", ".join(kits))
	var classes := GameState.stock_by_class()
	if not classes.is_empty():
		var parts: PackedStringArray = []
		for class_id: String in classes:
			parts.append("%s %s %s" % [str(GameState.storage_class_names.get(class_id, class_id)), GameState.thousands(UnitFormat.mass_kg(float(classes[class_id]))), unit])
		_add_note(header, "By storage class: %s." % ", ".join(parts))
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
				GameState.thousands(UnitFormat.mass_kg(GameState.cargo_mass_of(partner_index))), GameState.thousands(UnitFormat.mass_kg(GameState.payload_of(partner_index))), unit,
				String.num(GameState.goods_volume_of(partner_index), 1), String.num(GameState.hold_volume_of(partner_index), 1)])
	message_label = Label.new()
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.custom_minimum_size = Vector2(100, 0)
	message_label.add_theme_color_override("font_color", UserSettings.colour("warning"))
	header.add_child(message_label)
	var any := false
	for resource_id: String in GameState.resource_order:
		var on_partner := float(GameState.goods_of(partner_index).get(resource_id, 0.0)) if partner_index >= 0 else 0.0
		if GameState.stock_of(resource_id) <= 0.0 and on_partner <= 0.0:
			continue
		any = true
		_add_resource(resource_id, on_partner)
	if not any:
		_add_note(column, "The ship carries no goods.")


func _add_resource(resource_id: String, on_partner: float) -> void:
	var type: Dictionary = GameState.resource_types[resource_id]
	var head := Label.new()
	head.text = "%s: %s %s on board" % [str(type["name"]), GameState.thousands(UnitFormat.mass_kg(GameState.stock_of(resource_id))), UnitFormat.mass_kg_unit()]
	head.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(head)
	_add_note(column, "%s, density %s kg/m3." % [str(GameState.storage_class_names.get(str(type["storage_class"]), str(type["storage_class"]))), GameState.thousands(float(type["density_kg_m3"]))])
	if on_partner > 0.0:
		_add_note(column, "On %s: %s %s." % [GameState.ship_name_at(partner_index), GameState.thousands(UnitFormat.mass_kg(on_partner)), UnitFormat.mass_kg_unit()])
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	column.add_child(row)
	var box := LineEdit.new()
	box.text = String.num(DEFAULT_AMOUNT_KG, 0)
	box.custom_minimum_size = Vector2(120, 44)
	box.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	row.add_child(box)
	amount_boxes[resource_id] = box
	var jettison := Button.new()
	jettison.text = "Jettison"
	jettison.custom_minimum_size = Vector2(130, 44)
	jettison.disabled = GameState.stock_of(resource_id) <= 0.0
	jettison.pressed.connect(func() -> void: _act(resource_id, "jettison"))
	row.add_child(jettison)
	if partner_index >= 0:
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
	column.add_child(HSeparator.new())


func _act(resource_id: String, action: String) -> void:
	var box: LineEdit = amount_boxes.get(resource_id)
	var kg := maxf(box.text.replace(",", "").to_float(), 0.0) if box != null else 0.0
	var text := ""
	match action:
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
