extends Control
## Settings screen, opened from the menu. Every row writes its value to UserSettings at once.
## Rows are made by the _add_* helpers (section heading, slider, check box, drop-down list).

const MOBILE_UI_SCALE := 2.0
const MENU_SCENE := "res://menu.tscn"
const NOTE_COLOUR := Color(0.6, 0.65, 0.75)

var _refreshers: Array = []   # one Callable per row: shows the current value again (after a reset)
var _change_listener: Callable


func _ready() -> void:
	if OS.has_feature("mobile"):
		get_window().content_scale_factor = MOBILE_UI_SCALE
	RenderingServer.set_default_clear_color(Color(0.02, 0.02, 0.05))
	UserSettings.apply_text_scale(self)
	# The text size changes at once while the sliders are moved (the headings and notes follow when the screen is opened again).
	_change_listener = _on_setting_changed
	UserSettings.on_changed(_change_listener)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", UserSettings.text_px(28))
	column.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	TouchScroll.attach(scroll)   # (0.3.103)
	KeyboardAvoid.attach(self, margin, scroll)   # (0.5.25, B-115) the keyboard of a phone must not cover the text box
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 14)
	scroll.add_child(rows)

	_add_section(rows, "Background")
	_add_slider(rows, "milkyway_brightness", "Milky Way brightness", 0.0, 1.0, 0.05)
	_add_slider(rows, "milkyway_black_level", "Milky Way haze cut", 0.0, 0.3, 0.01,
			"Raises the black level of the Milky Way image: more removes the grey haze, but also the faint outer parts of the band.")
	_add_slider(rows, "star_brightness", "Star brightness", 0.0, 1.0, 0.05)
	_add_slider(rows, "parallax_strength", "Parallax strength", 0.0, 1.0, 0.05,
			"How far the stars follow the movement of the map and slightly its zoom. 0 keeps the background fixed.")
	_add_slider(rows, "pan_parallax", "Background movement when panning", 0.0, 1.0, 0.05,
			"How much the sky follows dragging the map. It also depends on the zoom: none when zoomed out as far as the view of the body goes, full when zoomed in as far as possible. 0 = never.")
	_add_section(rows, "Touch")
	_add_slider(rows, "ship_tap_reach", "Ship selection tap reach (px)", 40.0, 200.0, 1.0,
			"How close to another ship's marker on the map a tap must be to select that ship (only in the space the ship is in). Higher is easier to hit.")
	_add_slider(rows, "scroll_sensitivity", "Vertical scrolling sensitivity", 0.1, 0.9, 0.05,
			"When a finger starts on a slider or a text box and drags, this decides if the screen scrolls or the slider moves. The value is the largest share of sideways movement that still counts as scrolling: 0.35 = 65 % vertical and 35 % horizontal. Higher scrolls more easily (0.9 is the most), lower needs a straighter up or down drag (0.1: 90 % vertical).")
	_add_section(rows, "Starting conditions")
	_add_note(rows, "These take effect when the game is reset (Reset game in the menu). The starting ships all use the ship design of the ship design screen and begin in a circular orbit at the default altitude of the body.")
	_add_number_box(rows, "start_budget_billion_eur", "Starting budget (billion EUR)", 0.0, 1000.0,
			"Type a number and confirm it (Enter or leave the box). 1000 (the largest value) = 1,000,000,000,000 EUR; the value is multiplied by 1 billion.")
	var bodies_for_start := [["earth", "Earth"], ["moon", "Moon"], ["mars", "Mars"], ["phobos", "Phobos"], ["deimos", "Deimos"], ["ceres", "Ceres"]]
	_add_choice(rows, "start_ship_count", "Number of starting ships", [[1, "1"], [2, "2"], [3, "3"], [4, "4"]])
	for n in range(1, 5):
		_add_choice(rows, "start_ship_%d" % n, "Ship %d starts at" % n, bodies_for_start,
				"Ships beyond the number above are not created." if n == 4 else "")
	_add_section(rows, "Text size")
	_add_slider(rows, "text_scale", "Menu and panel text", 0.7, 2.0, 0.05,
			"The menus, the panels and the ship design screen; this screen follows at once.")
	_add_slider(rows, "map_label_scale", "Map labels", 0.7, 2.0, 0.05,
			"Body names, the ship name and the numbers in the top bar.")
	_add_section(rows, "Orbit lines")
	_add_slider(rows, "line_brightness", "Brightness", 0.25, 2.0, 0.05)
	_add_slider(rows, "line_width", "Thickness", 0.5, 3.0, 0.1)
	_add_section(rows, "Effects")
	_add_slider(rows, "effects_intensity", "Plasma, hull glow and engine flame", 0.0, 1.0, 0.05,
			"0 switches them off, 1 is full strength.")
	_add_section(rows, "Colours")
	_add_check(rows, "colour_blind", "Colour-blind-friendly colours",
			"Replaces the orange and red of warnings and the green and blue of the ship orbit and the planned course.")
	_add_section(rows, "Events of other ships")
	_add_check(rows, "pause_event_loss", "Dialog when a ship is lost", "Applies to ships that are not selected. The game stops exactly at the event and shows a dialog with a button to jump to the ship; Close goes on at the time flow it had, Jump to ship at real time. When a kind is off, nothing is shown and the game does not stop for it.")
	_add_check(rows, "pause_event_atmosphere", "Dialog when a ship reaches an atmosphere")
	_add_check(rows, "pause_event_burn", "Dialog when a ship starts a burn")
	_add_check(rows, "pause_event_arrival", "Dialog when a ship finishes a manoeuvre")
	_add_check(rows, "pause_event_dock", "Dialog when a ship docks with another ship")
	_add_check(rows, "pause_event_context", "Dialog when a ship enters the space of a smaller body")
	_add_section(rows, "Labels")
	_add_check(rows, "show_body_names", "Show body names")
	_add_check(rows, "show_moon_orbits", "Show the orbits of moons")
	_add_check(rows, "show_tiny_rings", "Show the rings round tiny bodies")
	_add_section(rows, "Behaviour")
	_add_check(rows, "animations", "Animations",
			"Crashes, launches and similar events. Only the burn-up animation exists so far; when it is off only the message is shown.")
	_add_check(rows, "ship_sprites", "Ship sprites",
			"When off, ships are always an icon on the map, even when zoomed in.")
	_add_section(rows, "Display")
	_add_choice(rows, "orientation", "Screen orientation", [["auto", "Automatic"], ["portrait", "Portrait only"], ["landscape", "Landscape only"]],
			"Phones and tablets only.")
	_add_choice(rows, "frame_cap", "Frame rate limit", [[30.0, "30 fps"], [60.0, "60 fps"]])
	_add_check(rows, "show_frame_rate", "Show frame rate", "Adds a line with the current frames per second to the text at the top of the orbit map.")
	_add_check(rows, "show_new_course", "Show the new course (test)", "Version 0.3.1: draws the course of the new trajectory calculation as a thin orange line next to the old lines, for comparison. It changes nothing in the game.")
	_add_check(rows, "camera_blocks_center", "Front Camera Blocks Center of Screen",
			"Keeps a gap of at least 80 pixels between the time buttons (left) and the screen buttons (right) at the top, where the front camera of some phones sits. Off: the gap can shrink to nothing. Takes effect when the map or another screen is opened again.")
	_add_check(rows, "lighting_shader", "Lighting shader",
			"When off, the bodies and the ship are drawn flat, without light and shadow (a fallback). Takes effect when the map is opened again.")
	_add_section(rows, "Units")
	_add_choice(rows, "units", "Units", [["metric", "Metric"], ["imperial", "Imperial"]],
			"Imperial: miles, feet, pounds and US tons, also in the input boxes. Heat (MJ, MW) and g stay as they are. Takes effect when the map or the ship design screen is opened again.")

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	var reset_button := Button.new()
	reset_button.text = "Reset to defaults"
	reset_button.custom_minimum_size = Vector2(200, 48)
	reset_button.pressed.connect(_on_reset)
	buttons.add_child(reset_button)
	var back_button := Button.new()
	back_button.text = "Back"
	back_button.custom_minimum_size = Vector2(160, 48)
	back_button.pressed.connect(_on_back)
	buttons.add_child(back_button)


## Back: to the screen Settings was opened from (the orbit map or the menu).
func _on_back() -> void:
	var target := UserSettings.settings_return
	UserSettings.settings_return = MENU_SCENE
	get_tree().change_scene_to_file(target)


func _exit_tree() -> void:
	UserSettings.remove_listener(_change_listener)


func _on_setting_changed(key: String) -> void:
	if key == "text_scale" or key == "":
		UserSettings.apply_text_scale(self)
	if key == "orientation" or key == "frame_cap" or key == "":
		UserSettings.apply_display()


func _add_section(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	label.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	parent.add_child(label)


## A grey line of explanation under a row.
func _add_note(block: Control, note: String) -> void:
	if note == "":
		return
	var note_label := Label.new()
	note_label.text = note
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.add_theme_font_size_override("font_size", UserSettings.text_px(14))
	note_label.add_theme_color_override("font_color", NOTE_COLOUR)
	block.add_child(note_label)


## A slider with its number next to it (so that values found in play can become the defaults).
func _add_slider(parent: Control, key: String, label_text: String, low: float, high: float, step: float, note := "") -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 4)
	parent.add_child(block)
	var label := Label.new()
	label.text = label_text
	block.add_child(label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	block.add_child(row)
	var slider := HSlider.new()
	slider.scrollable = false   # (0.3.71)
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(160, 32)
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(64, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	var show_current := func() -> void:
		var current := UserSettings.number(key)
		slider.set_value_no_signal(current)
		value_label.text = "%.2f" % current
	show_current.call()
	_refreshers.append(show_current)
	slider.value_changed.connect(func(value: float) -> void:
		var snapped_value := snappedf(value, step)
		UserSettings.set_value(key, snapped_value)
		value_label.text = "%.2f" % snapped_value)
	_add_note(block, note)


## (0.4.6) A row with a text box for a number; the value is kept when the box is confirmed or left, between low and high.
func _add_number_box(parent: Control, key: String, label_text: String, low: float, high: float, note := "") -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 4)
	parent.add_child(block)
	var row := HBoxContainer.new()
	block.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var edit := LineEdit.new()
	edit.custom_minimum_size = Vector2(200, 44)
	edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	row.add_child(edit)
	var show_current := func() -> void:
		edit.text = String.num(UserSettings.number(key), 2)
	show_current.call()
	_refreshers.append(show_current)
	var commit := func() -> void:
		var text := edit.text.strip_edges().replace(",", ".")
		if text.is_valid_float():
			UserSettings.set_value(key, clampf(text.to_float(), low, high))
		show_current.call()   # (a text that is not a number goes back to the saved value)
	edit.text_submitted.connect(func(_text: String) -> void:
		commit.call()
		edit.release_focus())
	edit.focus_exited.connect(func() -> void: commit.call())
	_add_note(block, note)


func _add_check(parent: Control, key: String, label_text: String, note := "") -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 4)
	parent.add_child(block)
	var check := CheckBox.new()
	check.text = label_text
	block.add_child(check)
	var show_current := func() -> void:
		check.set_pressed_no_signal(UserSettings.flag(key))
	show_current.call()
	_refreshers.append(show_current)
	check.toggled.connect(func(pressed: bool) -> void: UserSettings.set_value(key, pressed))
	_add_note(block, note)


## A row with a drop-down list. options: [[saved value, shown text], ...]; note: a small grey line under the row (or "").
func _add_choice(parent: Control, key: String, label_text: String, options: Array, note := "") -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 4)
	parent.add_child(block)
	var row := HBoxContainer.new()
	block.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(200, 44)
	for option: Array in options:
		picker.add_item(str(option[1]))
	row.add_child(picker)
	var show_current := func() -> void:
		var current: Variant = UserSettings.get_value(key)
		for i in options.size():
			if options[i][0] == current:
				picker.select(i)
	show_current.call()
	_refreshers.append(show_current)
	picker.item_selected.connect(func(index: int) -> void: UserSettings.set_value(key, options[index][0]))
	_add_note(block, note)


func _on_reset() -> void:
	UserSettings.reset_all()
	for refresh: Callable in _refreshers:
		refresh.call()


## (0.4.24) Android back button: ends the editing of a box, then goes back to the screen Settings was opened from.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not AndroidBack.end_edit(get_viewport()):
		_on_back()
