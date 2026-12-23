extends Control
## Start menu: opens the prototype screens.

const MOBILE_UI_SCALE := 2.0
const BUILD_LABEL := "Alpha v0.4.33 Testing"   # shown in the menu; update it with every new build
const MENU_SCENE_PATH := "res://menu.tscn"
const ENTRIES := [
	["Orbit map", "res://main.tscn"],
	["Construction", "res://construction.tscn"],
	["Bodies and ships", "res://body_index.tscn"],
	["Finance", "res://finance.tscn"],
	["Settings", "res://settings.tscn"],
	["Credits", "res://credits.tscn"],
]


func _ready() -> void:
	if OS.has_feature("mobile"):
		get_window().content_scale_factor = MOBILE_UI_SCALE
	RenderingServer.set_default_clear_color(Color(0.02, 0.02, 0.05))
	UserSettings.apply_text_scale(self)
	UserSettings.apply_display()
	GameState.load_data()   # (0.4.6) the game data (bodies, ships) is loaded when the menu opens, so that every screen reached from here can use it
	UserSettings.settings_return = MENU_SCENE_PATH
	UserSettings.construction_return = MENU_SCENE_PATH   # (0.4.29)
	UserSettings.bodies_return = MENU_SCENE_PATH   # (0.4.6) Back in the Bodies screen returns to the menu when it was opened from here
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	centre.add_child(box)

	var title := Label.new()
	title.text = "Space Logistics Game"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UserSettings.text_px(32))
	box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = BUILD_LABEL
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	box.add_child(subtitle)

	for entry in ENTRIES:
		var path: String = entry[1]
		var button := Button.new()
		button.text = entry[0]
		button.custom_minimum_size = Vector2(320, 56)
		button.pressed.connect(func() -> void: get_tree().change_scene_to_file(path))
		box.add_child(button)

	if not OS.has_feature("mobile"):
		var quit_button := Button.new()
		quit_button.text = "Quit"
		quit_button.custom_minimum_size = Vector2(320, 56)
		quit_button.pressed.connect(func() -> void: get_tree().quit())
		box.add_child(quit_button)


## (0.4.24) Android back button: on the main menu the game goes to the Android desktop (the state is saved).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		AndroidBack.to_background()
