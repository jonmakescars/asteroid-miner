class_name CalcOverlay
extends Control
## (0.3.17) Shown while a course is calculated on another thread: a rotating arc and the text "Calculating Course.".
## It covers the whole screen and takes all taps and clicks, so nothing can be changed while the calculation runs
## (the game time is stopped by GameState.planning_busy). The owner frees it when the result is there.

const TEXT := "Calculating Course."
const FONT_PX := 26
const RADIUS_PX := 26.0
const TURNS_PER_SECOND := 0.9

var _angle := 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, 0.35)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)


func _process(delta: float) -> void:
	_angle = fmod(_angle + TAU * TURNS_PER_SECOND * delta, TAU)
	queue_redraw()


func _draw() -> void:
	var centre := size * 0.5
	draw_arc(centre, RADIUS_PX, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.2), 4.0, true)
	draw_arc(centre, RADIUS_PX, _angle, _angle + TAU * 0.28, 24, Color(1.0, 1.0, 1.0, 0.95), 4.0, true)
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x
	draw_string(font, Vector2(centre.x - 0.5 * width, centre.y + RADIUS_PX + 2.0 * FONT_PX), TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX, Color.WHITE)
