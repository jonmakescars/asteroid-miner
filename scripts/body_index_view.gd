extends Control
## (0.4.1) The body index: every body (the sun, the planets and dwarf planets, their moons below them) with the ships that are at it.
## A ship button makes that ship the selected one and opens the map on it.

const MOBILE_UI_SCALE := 2.0
const MAP_SCENE := "res://main.tscn"
const NOTE_COLOUR := Color(0.6, 0.65, 0.75)


func _ready() -> void:
	if OS.has_feature("mobile"):
		get_window().content_scale_factor = MOBILE_UI_SCALE
	RenderingServer.set_default_clear_color(Color(0.02, 0.02, 0.05))
	UserSettings.apply_text_scale(self)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	var title := Label.new()
	title.text = "Bodies and ships"
	title.add_theme_font_size_override("font_size", UserSettings.text_px(28))
	column.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	TouchScroll.attach(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)

	var summaries := GameState.ship_summaries()
	_add_body(rows, "sun", 0, summaries)

	var back_button := Button.new()
	back_button.text = "Back"
	back_button.custom_minimum_size = Vector2(200, 48)
	back_button.pressed.connect(_on_back)
	column.add_child(back_button)


## One body, its ships, then its children (nearest first), each one level deeper.
func _add_body(rows: VBoxContainer, id: String, depth: int, summaries: Array) -> void:
	var label := Label.new()
	label.text = str(GameState.bodies[id]["name"])
	label.add_theme_font_size_override("font_size", UserSettings.text_px(22 if depth < 2 else 18))
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", 28 * depth)
	indent.add_child(label)
	rows.add_child(indent)
	for summary: Dictionary in summaries:
		if str(summary["body"]) != id:
			continue
		var ship_row := MarginContainer.new()
		ship_row.add_theme_constant_override("margin_left", 28 * depth + 28)
		var button := Button.new()
		var text := str(summary["name"])
		if bool(summary["in_flight"]):
			text += " (in flight)"
		if bool(summary["lost"]):
			text += " (lost)"
		if str(summary["docked_with"]) != "":
			text += " (docked with %s)" % str(summary["docked_with"])
		if bool(summary["active"]):
			text += "  - selected"
		button.text = text
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 48)
		var index := int(summary["index"])
		button.pressed.connect(func() -> void: _select_ship(index))
		ship_row.add_child(button)
		rows.add_child(ship_row)
	var children: Array = []
	for other_id: String in GameState.bodies:
		if str(GameState.bodies[other_id].get("parent", "")) == id and str(GameState.bodies[other_id].get("type", "")) != "ship":
			children.append(other_id)
	children.sort_custom(func(a: String, b: String) -> bool: return _orbit_size(a) < _orbit_size(b))
	for child_id: String in children:
		_add_body(rows, child_id, depth + 1, summaries)


func _orbit_size(id: String) -> float:
	var segments: Array = GameState.bodies[id].get("orbit_segments", [])
	if segments.is_empty():
		return 0.0
	return float((segments[0] as Dictionary).get("semi_major_axis_km", 0.0))


func _select_ship(index: int) -> void:
	GameState.switch_ship(index)
	get_tree().change_scene_to_file(MAP_SCENE)


## Back: to the screen the list was opened from (the orbit map or the menu).
func _on_back() -> void:
	var target := UserSettings.bodies_return
	UserSettings.bodies_return = MAP_SCENE
	get_tree().change_scene_to_file(target)


## (0.4.24) Android back button: the same as the Back button.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
