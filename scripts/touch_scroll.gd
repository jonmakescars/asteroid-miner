class_name TouchScroll
extends Node
## (0.3.103, Jon) Scrolling a screen with a finger that starts on a slider, a number box or a text box. Godot gives a touch to the control under the
## finger, so only the gaps between the controls scrolled. This node watches the touches of a ScrollContainer before the controls get them:
## - A slider keeps its drag when the finger moves sideways (or the screen cannot be scrolled). When the finger moves up or down first, the
##   screen scrolls instead and the slider gets its old value back (the touch itself had moved it to the finger). The slider is let go in
##   the normal way, so its "drag_ended" comes: the handlers calculate again only when the value is not the one in use (see OrbitView).
## - A text or number box that is not being edited: a tap puts the cursor in (and opens the keyboard), a move up or down scrolls.
##   A box that is being edited works as before (the finger selects text).
## The events are the mouse events that Godot makes from touches (emulate_mouse_from_touch, the default).

const START_PX := 12.0           # the finger has to move this far before it is decided what the gesture is

const IDLE := 0
const PENDING := 1               # a touch began on a control: not decided yet
const SCROLLING := 2             # the screen follows the finger
const KEEPING := 3               # the control has the gesture (a slider drag, text selection)

var scroll: ScrollContainer
var state := IDLE
var press_pos := Vector2.ZERO
var start_scroll := 0
var target: Control = null
var saved_value := 0.0
var swallowed := false           # the press was kept from a text box (a tap gives it the focus at the release)
static var _first_edit_pending := true   # (0.4.26) the next edit is the first one since the game started
var touch_swallowed := false     # the touch events (not the mouse events made from them) of that press are kept from the box as well


## Puts a TouchScroll on the scroll container.
static func attach(scroll_box: ScrollContainer) -> TouchScroll:
	var helper := TouchScroll.new()
	helper.scroll = scroll_box
	scroll_box.add_child(helper)
	return helper


func _input(event: InputEvent) -> void:
	if scroll == null or not scroll.is_visible_in_tree():
		state = IDLE
		return
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_on_press(button.position)
		else:
			_on_release()
		return
	# The touch events themselves also go to the controls (a text box could open the keyboard from them): kept from the box like its press.
	if (event is InputEventScreenTouch or event is InputEventScreenDrag) and touch_swallowed:
		if event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
			touch_swallowed = false
		get_viewport().set_input_as_handled()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and state != IDLE and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_on_motion(motion.position)


func _on_press(position: Vector2) -> void:
	state = IDLE
	target = null
	swallowed = false
	touch_swallowed = false
	if not scroll.get_global_rect().has_point(position):
		return
	var control := _control_at(scroll, position)
	if control == null:
		return
	state = PENDING
	press_pos = position
	start_scroll = scroll.scroll_vertical
	target = control
	if control is Slider:
		saved_value = (control as Slider).value   # (this runs before the slider sees the touch: the value is the one from before it)
	elif control is LineEdit and not (control as LineEdit).has_focus():
		swallowed = true
		touch_swallowed = true
		get_viewport().set_input_as_handled()


func _on_motion(position: Vector2) -> void:
	var delta := position - press_pos
	if state == PENDING:
		if delta.length() < START_PX:
			if swallowed:
				get_viewport().set_input_as_handled()
			return
		# (0.3.105) A vertical drag is a scroll also at the top or the bottom of the panel (or when the content fits): the slider does not move.
		# Setting "Vertical scrolling sensitivity": the largest horizontal share of the movement that still counts as vertical (0.35: 65 % vertical, 35 % horizontal).
		var horizontal_share := absf(delta.x) / (absf(delta.x) + absf(delta.y))
		if horizontal_share <= UserSettings.number("scroll_sensitivity"):
			state = SCROLLING
			press_pos = position            # the screen starts to move from here (no jump)
			start_scroll = scroll.scroll_vertical
			delta = Vector2.ZERO
			if target is Slider and is_instance_valid(target) and (target as Slider).value != saved_value:
				(target as Slider).value = saved_value
		else:
			state = KEEPING
	if state == SCROLLING:
		scroll.scroll_vertical = start_scroll - int(delta.y)
		_restore_slider()   # (a slider that got a sideways nudge before the decision, or kept the grab, goes back to its old value)
		get_viewport().set_input_as_handled()
	elif swallowed:
		get_viewport().set_input_as_handled()


func _restore_slider() -> void:
	if target is Slider and is_instance_valid(target) and absf((target as Slider).value - saved_value) > 0.0000001:
		(target as Slider).value = saved_value


func _on_release() -> void:
	if state == SCROLLING:
		_restore_slider()
		if target is LineEdit:
			get_viewport().set_input_as_handled()   # a box that had the focus already: a scroll is not a tap (no keyboard)
	if swallowed:
		if state == PENDING and target != null and is_instance_valid(target) and target is LineEdit:
			_begin_edit(target as LineEdit)   # a tap: the cursor goes into the box and the keyboard opens
		get_viewport().set_input_as_handled()   # (the press was kept from the box, so is the release)
	state = IDLE
	target = null
	swallowed = false


## (0.4.24, B-094) Puts the cursor into the box and opens the keyboard. Found in 0.4.23 (Jon): the first tap in a box after the game started showed the
## cursor, but nothing could be typed or deleted until a second tap. When the box has the focus but is not editing a frame later (and again 0.2 s
## later), the focus is taken again and the editing started again, which is what the second tap did.
func _begin_edit(line: LineEdit) -> void:
	var text_before := line.text
	var first_edit := _first_edit_pending
	_first_edit_pending = false
	line.edit()
	for wait_s in [0.0, 0.2]:
		if wait_s == 0.0:
			await get_tree().process_frame
		else:
			await get_tree().create_timer(wait_s).timeout
		if not is_instance_valid(line) or not line.is_inside_tree() or not line.is_visible_in_tree():
			return
		if line.is_editing() and line.has_focus():
			break   # (it is working as far as the checks can tell: only the first edit of a run goes on below)
		if not line.has_focus() and wait_s > 0.0:
			return   # the player went on to something else
		line.release_focus()
		line.grab_focus()
		line.edit()
	# (0.4.26, Jon, B-094 came back in the 0.4.25 round: planner number box on the phone, first tap after the start: cursor, but typing and deleting do
	# nothing until the second tap.) The box said "editing" and had the focus, so the check above found nothing wrong. The first edit after the start now
	# does what the second tap does anyway: after 0.3 s, when nothing has been typed yet, the focus is released and taken again and the editing started
	# again (the keyboard is shown again). Only the first edit of a run, so the later ones do not flicker.
	if first_edit:
		await get_tree().create_timer(0.3).timeout
		if is_instance_valid(line) and line.is_inside_tree() and line.is_visible_in_tree() and line.has_focus() and line.text == text_before:
			line.release_focus()
			line.grab_focus()
			line.edit()


## The slider, number box (its line edit) or text box under the point, the innermost one; null if there is none.
func _control_at(node: Node, position: Vector2) -> Control:
	for child in node.get_children(true):
		var control := child as Control
		if control == null or not control.visible or not control.get_global_rect().has_point(position):
			continue
		var inner := _control_at(control, position)
		if inner != null:
			return inner
		if control is Slider or control is LineEdit:
			return control
	return null
