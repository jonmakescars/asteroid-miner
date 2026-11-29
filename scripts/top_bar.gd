class_name TopBar
extends PanelContainer
## The bar along the top edge of the orbital screens: time controls, a screen-specific view button,
## navigation to the other screens, and the game date with the pause / time flow status.
## A screen can add its own rows below with add_row() / box.
## Time itself is advanced by the screen (GameState.advance); the bar only changes the controls
## and shows the state. Call refresh() every frame.

signal navigate(scene_path: String)
signal view_pressed

const SCREENS := [
	["Map", "res://main.tscn"],
	["Ship design", "res://ship_design.tscn"],
	["Settings", "res://settings.tscn"],
	["Menu", "res://menu.tscn"],
]

const MAX_HEIGHT_PORTRAIT := 0.45   # share of the screen height the bar may use before it scrolls
const MAX_HEIGHT_LANDSCAPE := 0.45
const WHEEL_STEP_PX := 48
const DEAD_ZONE_PX := 80   # the least width of the gap in the middle of the first row (the Fairphone camera); a bit wider than the word "Menu"
const STATUS_ITEM_GAP := 10   # space between the items of the text list (about half a line)

var scroll: ScrollContainer
var box: VBoxContainer
var pause_button: Button
var view_button: Button
var design_button: Button
var date_label: Label
var status_label: Label
var ship_label: Label
var orbit_label: Label
var label_px := 0   # the font size the labels have now (the map label setting)


## current_scene is the path of the screen the bar sits on (its own button is left out).
func setup(current_scene: String, view_text: String) -> void:
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	# Everything sits in a scroll area that is limited in height, so that on a low (landscape) screen the
	# bar does not cover the whole map: drag the content or use the scroll bar.
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	scroll.get_v_scroll_bar().custom_minimum_size.x = 16
	scroll.gui_input.connect(_on_scroll_input)
	box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", STATUS_ITEM_GAP)
	scroll.add_child(box)

	# With the setting "Front Camera Blocks Center of Screen" (on by default) the first row has a gap in the middle: the time
	# controls sit in the left half and the screen buttons in the right half, against the right edge, and between them is a gap
	# of at least DEAD_ZONE_PX at the middle of the screen (the front camera of Jon's Fairphone is there), which grows with the
	# width of the screen. With the setting off the row is the one of 0.2.20: one flowing row from the left.
	var left_half: HFlowContainer
	var row: HFlowContainer   # (the screen buttons)
	if UserSettings.flag("camera_blocks_center"):
		var top_row := HBoxContainer.new()
		box.add_child(top_row)
		left_half = HFlowContainer.new()
		left_half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_child(left_half)
		var dead_zone := Control.new()
		dead_zone.custom_minimum_size = Vector2(DEAD_ZONE_PX, 0)
		top_row.add_child(dead_zone)
		row = HFlowContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.alignment = FlowContainer.ALIGNMENT_END
		top_row.add_child(row)
	else:
		row = HFlowContainer.new()
		box.add_child(row)
		left_half = row
	_add_button(left_half, "Slower", func() -> void: GameState.change_warp(-1))
	pause_button = _add_button(left_half, "Pause", func() -> void: GameState.toggle_pause())
	_add_button(left_half, "Faster", func() -> void: GameState.change_warp(1))
	if view_text != "":   # a screen without a view button passes ""
		view_button = _add_button(left_half, view_text, func() -> void: view_pressed.emit())
	for screen in SCREENS:
		var path: String = screen[1]
		if path != current_scene:
			var button := _add_button(row, screen[0], func() -> void:
				if path == "res://settings.tscn":
					UserSettings.settings_return = current_scene   # (the Back button of Settings then returns here)
				navigate.emit(path))
			if path == "res://ship_design.tscn":
				design_button = button   # (visible all the time, see set_design_visible)

	var time_row := HBoxContainer.new()
	box.add_child(time_row)
	date_label = Label.new()
	time_row.add_child(date_label)
	status_label = Label.new()
	time_row.add_child(status_label)
	ship_label = Label.new()
	time_row.add_child(ship_label)
	orbit_label = Label.new()
	orbit_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(orbit_label)


## Scrolling of the bar by hand: the mouse wheel and a drag with a finger or the left button move the content. The
## events are taken here, so they never reach the map below (the wheel would zoom it, a drag would move it).
func _on_scroll_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll.scroll_vertical -= WHEEL_STEP_PX
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			scroll.scroll_vertical += WHEEL_STEP_PX
		elif button.button_index != MOUSE_BUTTON_LEFT:
			return
		scroll.accept_event()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		scroll.scroll_vertical -= int(motion.relative.y)
		scroll.accept_event()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		scroll.accept_event()   # (the touch is also sent as mouse events, which do the scrolling)


## Adds a row of controls below the time row (before anything a screen adds later).
func add_row() -> HFlowContainer:
	var row := HFlowContainer.new()
	box.add_child(row)
	return row


## The Ship design button (visible all the time since 0.2.20; GameState.design_available will grey it out later).
func set_design_visible(value: bool) -> void:
	if design_button != null:
		design_button.visible = value


func set_view_text(text: String) -> void:
	if view_button != null:
		view_button.text = text


func refresh() -> void:
	var screen := get_viewport_rect().size
	var limit := screen.y * (MAX_HEIGHT_LANDSCAPE if screen.x > screen.y else MAX_HEIGHT_PORTRAIT)
	var wanted := minf(box.get_combined_minimum_size().y, limit)
	if absf(scroll.custom_minimum_size.y - wanted) > 1.0:
		scroll.custom_minimum_size.y = wanted
	var wanted_px := UserSettings.map_text_px(UserSettings.BASE_FONT_SIZE)
	if wanted_px != label_px:   # (the numbers of the bar follow the map label size)
		label_px = wanted_px
		for label: Label in [date_label, status_label, ship_label, orbit_label]:
			label.add_theme_font_size_override("font_size", wanted_px)
	pause_button.text = "Resume" if GameState.paused else "Pause"
	date_label.text = GameState.date_text(GameState.time_jd)
	ship_label.text = "   Ship: %s" % GameState.ship_name
	orbit_label.text = GameState.orbit_status_text()
	if GameState.paused:
		status_label.text = "   Paused"
		status_label.add_theme_color_override("font_color", UserSettings.colour("paused"))
	else:
		status_label.remove_theme_color_override("font_color")
		status_label.text = "" if GameState.warp_index == 0 else "   Warp: %s" % GameState.WARP_LABELS[GameState.warp_index]


static func _add_button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 40)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
