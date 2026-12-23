extends Control
## (0.4.26) Finance screen, opened from the menu: the budget, the totals by category and the last entries of the ledger (GameState.ledger).

const MOBILE_UI_SCALE := 2.0
const MENU_SCENE := "res://menu.tscn"
const NOTE_COLOUR := Color(0.6, 0.65, 0.75)
const INCOME_COLOUR := Color(0.55, 0.85, 0.6)
const SPENDING_COLOUR := Color(0.95, 0.7, 0.55)
const LAST_ENTRIES := 60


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
	title.text = "Finance"
	title.add_theme_font_size_override("font_size", UserSettings.text_px(28))
	column.add_child(title)
	var balance := Label.new()
	balance.text = "Budget: %s EUR" % GameState.thousands(GameState.budget_eur)
	balance.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	column.add_child(balance)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)

	_add_heading(rows, "By category")
	for category: String in GameState.ledger_totals:
		_add_row(rows, str(GameState.LEDGER_CATEGORIES.get(category, category)), float(GameState.ledger_totals[category]))
	var unrecorded := GameState.ledger_unrecorded()
	if absf(unrecorded) >= 1.0:
		_add_row(rows, "Earlier (from before the ledger)", unrecorded)

	rows.add_child(HSeparator.new())   # (0.4.27, Jon) a divider between the totals and the dated entries
	_add_heading(rows, "Last entries")
	if GameState.ledger.is_empty():
		var none := Label.new()
		none.text = "Nothing recorded yet."
		none.add_theme_color_override("font_color", NOTE_COLOUR)
		rows.add_child(none)
	var first := maxi(GameState.ledger.size() - LAST_ENTRIES, 0)
	for i in range(GameState.ledger.size() - 1, first - 1, -1):
		var entry: Dictionary = GameState.ledger[i]
		_add_row(rows, "%s  %s" % [GameState.date_text(float(entry["t"])).substr(0, 16), str(entry["text"])], float(entry["amount"]))

	var back_button := Button.new()
	back_button.text = "Back"
	back_button.custom_minimum_size = Vector2(160, 48)
	back_button.pressed.connect(func() -> void: get_tree().change_scene_to_file(MENU_SCENE))
	column.add_child(back_button)


func _add_heading(rows: VBoxContainer, text: String) -> void:
	var heading := Label.new()
	heading.text = text
	heading.add_theme_font_size_override("font_size", UserSettings.text_px(20))
	rows.add_child(heading)


func _add_row(rows: VBoxContainer, left: String, amount: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var name_label := Label.new()
	name_label.text = left
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var amount_label := Label.new()
	amount_label.text = "%s%s EUR" % ["+" if amount > 0.0 else "", GameState.thousands(amount)]
	amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	amount_label.add_theme_color_override("font_color", INCOME_COLOUR if amount > 0.0 else SPENDING_COLOUR)
	row.add_child(amount_label)
	rows.add_child(row)


## Android back button: back to the menu.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		get_tree().change_scene_to_file(MENU_SCENE)
