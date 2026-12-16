class_name OrbitControl
extends GridContainer
## A general control for an orbit around a body: periapsis altitude, apoapsis altitude, the angle of its axis of
## eccentricity (offset, in degrees; only if the orbit is not circular) and the direction it runs in (a switch:
## counter-clockwise, direction 1, or clockwise, direction -1).
##
## The two altitudes never conflict: lowering the apoapsis below the periapsis pulls the periapsis down
## with it, raising the periapsis to the apoapsis or beyond pushes the apoapsis up. In both cases they keep
## a tiny gap (EPS), so the orbit is "circular" for all practical purposes without any special case.
## Nothing is forbidden: orbits below the surface are allowed (the mission planner only warns).
##
## (0.3.93, Jon) Four columns: Periapsis, Apoapsis, Axis offset and the direction switch; each has its label on top, the number box under it and the slider
## under that (the direction column has no slider).
##
## Altitudes are in km above the surface. The signal is sent when the player finishes a change: a slider is
## released, or a number is entered.

signal orbit_changed(rp_alt_km: float, ra_alt_km: float, offset_deg: float, direction: int)

const EPS := 0.001            # km, the invisible gap between periapsis and apoapsis
const CIRCULAR_BELOW := 0.0105  # a gap smaller than this (km) counts as circular
const MIN_FRACTION := -0.9    # the lowest altitude, as a fraction of the body radius
const FLYBY_MIN_FRACTION := -1.0   # (0.3.90) for a fly-by: down to the centre of the body (a direct hit)

var radius_km := 6371.0
var max_alt_km := 100000.0
var rp_alt := 400.0
var ra_alt := 400.0 + EPS
var offset_deg := 0.0
var direction := 1   # 1 counter-clockwise, -1 clockwise

var _syncing := false
var _direction_switch: CheckButton
var _rp_slider: HSlider
var _rp_slider_shown := -1.0   # (0.3.105) the slider positions that set_orbit gave the sliders (rounded to the slider step)
var _ra_slider_shown := -1.0
var _rp_spin: SpinBox
var _ra_slider: HSlider
var _ra_spin: SpinBox
var _offset_slider: HSlider
var _offset_spin: SpinBox
var _offset_label: Label
var _unit := 1.0   # the shown unit of the altitude boxes per km (1 for km, 1/1.609 for miles)
var _flyby := false   # (0.3.90) a fly-by is planned: only the periapsis is used, the apoapsis is greyed out and the periapsis may go down to the centre of the body
var _ra_label: Label


## Both altitudes after a change. changed is "rp" or "ra": the one the player changed stays as it is.
static func normalise(rp: float, ra: float, changed: String) -> Vector2:
	if changed == "ra":
		if ra < rp + EPS:
			rp = ra - EPS
	else:
		if rp > ra - EPS:
			ra = rp + EPS
	return Vector2(rp, ra)


static func is_circular(rp: float, ra: float) -> bool:
	return ra - rp < CIRCULAR_BELOW


func _init() -> void:
	_syncing = true   # changing the limits of a spin box can change (and announce) its value: ignore that
	_unit = UnitFormat.length_factor()
	columns = 4
	add_theme_constant_override("h_separation", 8)
	add_theme_constant_override("v_separation", 2)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rp_label := _make_label("Periapsis (%s)" % UnitFormat.length_unit())
	_ra_label = _make_label("Apoapsis (%s)" % UnitFormat.length_unit())
	_offset_label = _make_label("Axis offset (deg)")
	var direction_label := _make_label("Direction")
	direction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER   # (0.3.94) the switch is centred under its text
	_rp_spin = _make_spin(true)
	_ra_spin = _make_spin(true)
	_offset_spin = _make_spin(false)
	_rp_slider = _make_slider()
	_ra_slider = _make_slider()
	_offset_slider = _make_slider()
	_rp_spin.value_changed.connect(func(value: float) -> void: _commit("rp", value / _unit))
	_ra_spin.value_changed.connect(func(value: float) -> void: _commit("ra", value / _unit))
	_offset_spin.value_changed.connect(func(value: float) -> void: _commit("offset", value))
	# (0.3.94, Jon) The number boxes follow the sliders while they are dragged; the orbit is only changed when a slider is let go.
	_rp_slider.value_changed.connect(func(value: float) -> void:
		if not _syncing:
			_rp_spin.set_value_no_signal(_from_slider(value) * _unit))
	_ra_slider.value_changed.connect(func(value: float) -> void:
		if not _syncing:
			_ra_spin.set_value_no_signal(_from_slider(value) * _unit))
	_offset_slider.value_changed.connect(func(value: float) -> void:
		if not _syncing:
			_offset_spin.set_value_no_signal(value))
	# (0.3.105) A slider let go where it was shown is no change: its position is rounded to the slider step, which alone would give an altitude 0.1 to 0.2 km off.
	_rp_slider.drag_ended.connect(func(_c: bool) -> void:
		if absf(_rp_slider.value - _rp_slider_shown) < 0.0005:
			set_orbit(rp_alt, ra_alt, offset_deg, direction)
			return
		_commit("rp", _from_slider(_rp_slider.value)))
	_ra_slider.drag_ended.connect(func(_c: bool) -> void:
		if absf(_ra_slider.value - _ra_slider_shown) < 0.0005:
			set_orbit(rp_alt, ra_alt, offset_deg, direction)
			return
		_commit("ra", _from_slider(_ra_slider.value)))
	_offset_slider.drag_ended.connect(func(_c: bool) -> void: _commit("offset", _offset_slider.value))
	_direction_switch = CheckButton.new()
	_direction_switch.custom_minimum_size = Vector2(0, 40)
	_direction_switch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_direction_switch.text = "CCW"   # (0.3.93) short, so that the four columns fit a portrait screen: CCW counter-clockwise, CW clockwise
	_direction_switch.tooltip_text = "Direction of the orbit: counter-clockwise (CCW) or clockwise (CW)"
	_direction_switch.toggled.connect(func(on: bool) -> void: _commit("dir", -1.0 if on else 1.0))
	# the cells in the order of the rows: labels, number boxes (and the switch), sliders (and a gap under the switch)
	for cell: Control in [rp_label, _ra_label, _offset_label, direction_label, _rp_spin, _ra_spin, _offset_spin, _direction_switch,
			_rp_slider, _ra_slider, _offset_slider, Control.new()]:
		add_child(cell)
	_offset_slider.min_value = -180.0
	_offset_slider.max_value = 180.0
	_offset_slider.step = 1.0
	_offset_spin.min_value = -180.0
	_offset_spin.max_value = 180.0
	_offset_spin.step = 1.0
	for slider in [_rp_slider, _ra_slider]:
		(slider as HSlider).step = 0.001
	_syncing = false


func _make_label(title: String) -> Label:
	var label := Label.new()
	label.text = title
	return label


func _make_spin(altitude: bool) -> SpinBox:
	var spin := SpinBox.new()
	spin.allow_greater = not altitude   # (an altitude cannot be higher than the sphere of influence of the body)
	spin.allow_lesser = true
	spin.custom_minimum_size = Vector2(90, 40)
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hide_arrows(spin)
	return spin


## (0.3.94, Jon) No up/down arrows on the number boxes (too small to use; the sliders and the keyboard set the values). An empty icon takes no room.
## (0.3.95) The 0.3.94 override of "updown" alone was not enough on the phone (Godot 4.4 and later draw separate up and down icons): all icons are
## emptied, and the width of the button area and its gap to the text are set to 0.
static func hide_arrows(spin: SpinBox) -> void:
	var empty := ImageTexture.new()
	for icon_name in ["updown", "up", "up_hover", "up_pressed", "up_disabled", "down", "down_hover", "down_pressed", "down_disabled"]:
		spin.add_theme_icon_override(icon_name, empty)
	spin.add_theme_constant_override("buttons_width", 0)
	spin.add_theme_constant_override("field_and_buttons_separation", 0)
	spin.add_theme_constant_override("buttons_vertical_separation", 0)


func _make_slider() -> HSlider:
	var slider := HSlider.new()
	slider.scrollable = false   # (0.3.71)
	slider.custom_minimum_size = Vector2(60, 40)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return slider


## Sets the body and the limits for the sliders.
func setup(body_radius_km: float, max_altitude_km: float) -> void:
	radius_km = body_radius_km
	max_alt_km = max_altitude_km
	_syncing = true   # setting the limits and the step re-snaps the spin boxes and may emit value_changed
	for slider in [_rp_slider, _ra_slider]:
		(slider as HSlider).min_value = 0.0
		(slider as HSlider).max_value = _to_slider(max_alt_km)
	for spin in [_rp_spin, _ra_spin]:
		(spin as SpinBox).min_value = MIN_FRACTION * radius_km * _unit
		(spin as SpinBox).max_value = max_alt_km * _unit
		(spin as SpinBox).step = 0.1
	_rp_spin.min_value = (FLYBY_MIN_FRACTION if _flyby else MIN_FRACTION) * radius_km * _unit
	_syncing = false


## Shows an orbit without sending the signal.
func set_orbit(rp_alt_km: float, ra_alt_km: float, offset: float, way := 1) -> void:
	rp_alt = rp_alt_km
	ra_alt = ra_alt_km
	offset_deg = offset
	direction = -1 if way < 0 else 1
	_syncing = true
	_direction_switch.set_pressed_no_signal(direction < 0)
	_direction_switch.text = "CW" if direction < 0 else "CCW"
	_rp_spin.set_value_no_signal(rp_alt * _unit)
	_ra_spin.set_value_no_signal(ra_alt * _unit)
	_rp_slider.set_value_no_signal(_to_slider(rp_alt))
	_ra_slider.set_value_no_signal(_to_slider(ra_alt))
	_rp_slider_shown = _rp_slider.value
	_ra_slider_shown = _ra_slider.value
	_offset_spin.set_value_no_signal(offset_deg)
	_offset_slider.set_value_no_signal(offset_deg)
	var circular := is_circular(rp_alt, ra_alt)
	_offset_spin.editable = not circular
	_offset_slider.editable = not circular
	_offset_label.modulate = Color(1, 1, 1, 0.4 if circular else 1.0)
	_apply_flyby()
	_syncing = false


## (0.3.54) Greys the whole control out and locks it (the rescue burn is planned for the orbit the ship is on, not for a target orbit). Unlocking
## puts the circular-orbit state of the axis offset back.
func set_locked(locked: bool) -> void:
	for child in get_children():
		if child is Label:
			(child as Label).modulate = Color(1, 1, 1, 0.4 if locked else 1.0)
		elif child is SpinBox:
			(child as SpinBox).editable = not locked
		elif child is HSlider:
			(child as HSlider).editable = not locked
		elif child is CheckButton:
			(child as CheckButton).disabled = locked
	if not locked:
		set_orbit(rp_alt, ra_alt, offset_deg, direction)


## (0.3.90, Jon) A fly-by uses the periapsis (and the direction) of this control: the apoapsis is greyed out and the periapsis may go down to the centre of the
## body. Called every time the screen is refreshed, so nothing happens when the state is the same.
func set_flyby(on: bool) -> void:
	if on == _flyby:
		return
	_flyby = on
	_syncing = true
	_apply_flyby()
	_syncing = false


func _apply_flyby() -> void:
	_rp_spin.min_value = (FLYBY_MIN_FRACTION if _flyby else MIN_FRACTION) * radius_km * _unit
	_ra_label.modulate = Color(1, 1, 1, 0.4 if _flyby else 1.0)
	_ra_spin.editable = not _flyby
	_ra_slider.editable = not _flyby


## Slider position (0 .. log10 range) for an altitude: logarithmic, so that both low orbits and far
## orbits are easy to set.
func _to_slider(altitude_km: float) -> float:
	return log(maxf(altitude_km, 0.0) + 10.0) / log(10.0) - 1.0


func _from_slider(value: float) -> float:
	return snappedf(pow(10.0, value + 1.0) - 10.0, 0.1)


func _commit(which: String, value: float) -> void:
	if _syncing:
		return
	var rp := rp_alt
	var ra := ra_alt
	var offset := offset_deg
	var way := direction
	match which:
		"rp":
			rp = minf(value, max_alt_km)
			var pair := normalise(rp, ra, "rp")
			rp = pair.x
			ra = pair.y
		"ra":
			ra = minf(value, max_alt_km)
			var pair := normalise(rp, ra, "ra")
			rp = pair.x
			ra = pair.y
		"offset":
			offset = value
		"dir":
			way = -1 if value < 0.0 else 1
	if absf(rp - rp_alt) < 0.0001 and absf(ra - ra_alt) < 0.0001 and absf(offset - offset_deg) < 0.001 and way == direction:
		set_orbit(rp_alt, ra_alt, offset_deg, direction)   # (0.3.103) nothing changed (a slider let go where it was): the boxes and sliders show the orbit again, no new plan
		return
	set_orbit(rp, ra, offset, way)
	orbit_changed.emit(rp, ra, offset, way)
