extends Control
## (0.4.29, Jon) The Construction screen (the old "Ship design" button): Build New Ship, Refit Existing Ship and Recycle (not built yet, greyed out).
## Build New Ship opens the ship design screen for a new design that is bought at a shipyard; Refit Existing Ship opens it for the selected ship (the
## full design where there is a shipyard, otherwise only the name).

const MOBILE_UI_SCALE := 2.0
const DESIGN_SCENE := "res://ship_design.tscn"
const NOTE_COLOUR := Color(0.6, 0.65, 0.75)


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
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 12)
	scroll.add_child(column)

	var title := Label.new()
	title.text = "Construction"
	title.add_theme_font_size_override("font_size", UserSettings.text_px(28))
	column.add_child(title)
	var place := GameState.ship_place()
	_add_note(column, "Selected ship: %s, %s." % [GameState.ship_name, (("landed on %s" if GameState.on_ground_now() else "in orbit round %s") % str(GameState.bodies[place]["name"])) if place != "" else "between bodies"])

	var yards: Array = GameState.shipyard_ids()
	var yard_names: PackedStringArray = []
	for yard_id: String in yards:
		yard_names.append(GameState.yard_label(yard_id))
	var new_button := _add_button(column, "Build New Ship", func() -> void: _open_design("new"))
	new_button.disabled = yards.is_empty()
	_add_note(column, ("Shipyards: %s. Design a new ship, choose where it is built and buy it." % ", ".join(yard_names)) if not yards.is_empty() else "There is no shipyard, so no ship can be built.")

	_add_button(column, "Refit Existing Ship", func() -> void: _open_design("refit"))
	var refit_reason := GameState.design_lock_reason()
	_add_note(column, "Change the design and the name of the selected ship." if refit_reason == "" else "Only the name of the selected ship can be changed now. %s" % refit_reason)

	var recycle_button := _add_button(column, "Recycle", func() -> void: pass)
	recycle_button.disabled = true   # (not built in version 0.4)
	_add_note(column, "Recycling a ship is not available yet.")

	var back_button := _add_button(column, "Back", _on_back)
	back_button.custom_minimum_size = Vector2(160, 48)


func _add_button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(320, 56)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _add_note(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(100, 0)
	label.add_theme_color_override("font_color", NOTE_COLOUR)
	parent.add_child(label)


func _open_design(mode: String) -> void:
	GameState.design_mode = mode
	get_tree().change_scene_to_file(DESIGN_SCENE)


## Back: to the screen the Construction screen was opened from (the orbit map or the menu).
func _on_back() -> void:
	var target := UserSettings.construction_return
	UserSettings.construction_return = "res://main.tscn"
	get_tree().change_scene_to_file(target)


## Android back button: the same as the Back button.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
