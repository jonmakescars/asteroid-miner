class_name KeyboardAvoid
extends Node
## (0.5.25, Jon, B-115) Keeps the text box that is being edited above the on-screen keyboard of a phone, on every screen with text boxes.
## The bottom margin of the screen grows by the height of the keyboard, and the box in focus is scrolled into view. Some phones report a keyboard
## height of 0 (for example with the navigation bar hidden): when a text box in the lower part of the screen has the focus on a phone and the
## reported height is 0, a keyboard of about 45% of the screen height is assumed. A tap outside the box ends the editing.

const FALLBACK_SHARE := 0.45     # the share of the window height that the keyboard is assumed to cover when the phone reports 0
const LOWER_PART := 0.4          # a box above this share of the window height (from the top) is never covered by the keyboard

var margin_box: MarginContainer
var scroll_box: ScrollContainer
var base_margin := 16            # the bottom margin without the keyboard
var pad := -1                    # the keyboard height (screen units) that the bottom margin was made for
var last_focus: Control = null


## Adds the helper to a screen: margin is the MarginContainer whose bottom margin is made larger, scroll the ScrollContainer that shows the box.
static func attach(screen: Control, margin: MarginContainer, scroll: ScrollContainer) -> KeyboardAvoid:
	var helper := KeyboardAvoid.new()
	helper.margin_box = margin
	helper.scroll_box = scroll
	helper.base_margin = margin.get_theme_constant("margin_bottom")
	screen.add_child(helper)
	return helper


func _process(_delta: float) -> void:
	if margin_box == null or scroll_box == null:
		return
	var window := get_window()
	var scale := maxf(window.content_scale_factor, 0.1)
	var focused := get_viewport().gui_get_focus_owner()
	var edit_focus: Control = focused if focused is LineEdit else null
	var keyboard_px := DisplayServer.virtual_keyboard_get_height()
	if keyboard_px <= 0 and edit_focus != null and OS.has_feature("mobile"):
		var window_height := float(window.size.y) / scale
		if edit_focus.get_global_rect().position.y > window_height * LOWER_PART:
			keyboard_px = int(float(window.size.y) * FALLBACK_SHARE)
	var keyboard := int(ceil(float(keyboard_px) / scale))
	if keyboard != pad:
		pad = keyboard
		margin_box.add_theme_constant_override("margin_bottom", base_margin + keyboard)
		last_focus = null   # scroll to the box again with the new margin
	if edit_focus != last_focus:
		last_focus = edit_focus
		if edit_focus != null:
			_show_focused.call_deferred(edit_focus)


func _show_focused(control: Control) -> void:
	await get_tree().process_frame   # the new margin has to be laid out first
	if is_instance_valid(control) and control.is_inside_tree():
		scroll_box.ensure_control_visible(control)


## A tap outside the focused text box ends the editing, which applies the typed value.
func _input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit and not focused.get_global_rect().has_point(click.global_position):
		focused.release_focus()
