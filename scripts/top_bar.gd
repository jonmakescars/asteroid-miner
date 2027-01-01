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
	["Construction", "res://construction.tscn"],
	["Operations", "res://cargo.tscn"],   # (0.5.24, Jon) was "Cargo": the facilities of a body (the file keeps its old name)
	["Ship status", "res://ship_status.tscn"],   # (0.5.24) what the selected ship carries, and jettisoning
	["Bodies", "res://body_index.tscn"],
	["Settings", "res://settings.tscn"],
	["Menu", "res://menu.tscn"],
]

const MAX_HEIGHT_PORTRAIT := 0.45   # share of the screen height the bar may use before it scrolls
const MAX_HEIGHT_LANDSCAPE := 0.45
const WHEEL_STEP_PX := 48
const DEAD_ZONE_PX := 80   # the least width of the gap in the first row with the setting on (the Fairphone camera); a bit wider than the word "Menu"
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
var top_row: HBoxContainer   # the first row: time controls, gap, screen buttons
var left_group: HBoxContainer
var gap: Control
var right_group: HBoxContainer
var wrap_row: HBoxContainer   # a line of its own for the screen buttons when the first row is too narrow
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
	TouchScroll.attach(scroll)   # (0.3.103) a finger that starts on a slider or a box can scroll the bar too
	box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", STATUS_ITEM_GAP)
	scroll.add_child(box)

	# The first row (0.2.26, B-059): the time controls sit against the left corner, the screen buttons against the right
	# corner, and between them is one gap that takes all the width that is left. With the setting "Front Camera Blocks Center
	# of Screen" (off by default) the gap is at least DEAD_ZONE_PX wide (the front camera of some phones sits there); with
	# the setting off it can shrink to nothing. Each group is as wide as its buttons. When both groups do not fit in one
	# line (a narrow screen) the screen buttons move to a line of their own below, against the right edge (_fit_row).
	top_row = HBoxContainer.new()
	box.add_child(top_row)
	left_group = HBoxContainer.new()
	top_row.add_child(left_group)
	gap = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.custom_minimum_size = Vector2(DEAD_ZONE_PX if UserSettings.flag("camera_blocks_center") else 0, 0)
	top_row.add_child(gap)
	right_group = HBoxContainer.new()
	top_row.add_child(right_group)
	wrap_row = HBoxContainer.new()
	wrap_row.alignment = BoxContainer.ALIGNMENT_END
	wrap_row.visible = false
	box.add_child(wrap_row)
	var left_half := left_group
	var row := right_group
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
				elif path == "res://body_index.tscn":
					UserSettings.bodies_return = current_scene   # (0.4.6, the same for the Bodies screen)
				elif path == "res://construction.tscn":
					UserSettings.construction_return = current_scene   # (0.4.29, and for the Construction screen)
				navigate.emit(path))
			if path == "res://construction.tscn":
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


## Keeps the screen buttons in the first row when both groups fit in it, and moves them to the line below when not.
## The decision only depends on the widths of the groups, so it does not flicker.
func _fit_row() -> void:
	if top_row == null or box.size.x <= 0.0:
		return
	var needed := left_group.get_combined_minimum_size().x + gap.custom_minimum_size.x \
			+ right_group.get_combined_minimum_size().x + 2.0 * top_row.get_theme_constant("separation")
	var wrapped := right_group.get_parent() == wrap_row
	# (0.3.92) The width that counts is the screen's: a wide row anywhere in the bar made the bar (and so the box) wider than a portrait screen, and the
	# buttons were let stay in the first row and ran off the screen (Settings cut, Menu not seen).
	var available := minf(box.size.x, get_viewport_rect().size.x)
	if needed <= available and wrapped:
		wrap_row.remove_child(right_group)
		top_row.add_child(right_group)
		wrap_row.visible = false
	elif needed > available and not wrapped:
		top_row.remove_child(right_group)
		wrap_row.add_child(right_group)
		wrap_row.visible = true


func refresh() -> void:
	_fit_row()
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
