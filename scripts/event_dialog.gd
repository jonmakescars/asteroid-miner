class_name EventDialog
extends PanelContainer
## (0.4.2) The dialog for an event of a ship that is not selected: what happened (or is about to happen), a button that closes it and a button
## that jumps to the ship (which closes it too).

signal closed
signal jump

const DIALOG_WIDTH := 460.0


func setup(event: Dictionary) -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	add_child(column)
	var title := Label.new()
	title.text = "%s - %s" % [str(event["name"]), GameState.date_text(float(event["t"]))]
	title.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(title)
	var body := Label.new()
	body.text = str(event["text"])
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(DIALOG_WIDTH, 0.0)
	body.add_theme_font_size_override("font_size", UserSettings.text_px(16))
	column.add_child(body)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	var close_button := Button.new()
	close_button.text = "Close"
	close_button.custom_minimum_size = Vector2(140, 48)
	close_button.pressed.connect(func() -> void: closed.emit())
	buttons.add_child(close_button)
	var jump_button := Button.new()
	jump_button.text = "Jump to ship"
	jump_button.custom_minimum_size = Vector2(180, 48)
	jump_button.pressed.connect(func() -> void: jump.emit())
	buttons.add_child(jump_button)
	set_anchors_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
