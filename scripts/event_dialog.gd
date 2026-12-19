class_name EventDialog
extends Control
## (0.4.2) The dialog for an event of a ship that is not selected: what happened, a button that closes it and a button that jumps to the ship (which
## closes it too). It covers the whole screen (so taps do not reach the map under it) and holds the panel in the middle. (0.4.3: centred this way, the
## first version was drawn in the top left corner.)

signal closed
signal jump

const DIALOG_WIDTH := 460.0


func setup(event: Dictionary) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # (with the offsets: set_anchors_preset alone left the control at size 0 in the top left corner)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.05, 0.45)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()   # opaque: the map and the text behind it must not show through
	box.bg_color = Color(0.09, 0.1, 0.16, 1.0)
	box.border_color = Color(0.45, 0.5, 0.65)
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", box)
	centre.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)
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
