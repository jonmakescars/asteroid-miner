extends Control
## Orbit view: the one map screen. It shows a system (the Sun, a planet with its moons) with the bodies
## on rails, the ship and its planned route. The panels below the top bar depend on the context:
##  - the mission planner (destination, Plan, Launch, Skip) appears in a system that contains a ship
##    that can launch (it is in orbit around the body in view or one of its moons), or while a plan waits;
##  - ship operations (refuel, load facility kits at a shipyard, deploy a kit) appear with the planner,
##    each only where it is possible;
##  - the Ship design button in the top bar is always there (B-052; it will be greyed out later where a ship cannot be changed).
## "Plan" finds the next launch window and the burns; "Launch" commits the plan; then run time forward
## (or use "Skip to Departure") and watch the ship follow its orbit legs.

const PLAN_IN_THREAD := true   # (0.3.17) a transfer with the new solver is calculated on another thread (false: as before, on the main thread)
const SKIP_MARGINS := 2.0  # (0.4.20) "skip to departure" stops one half turn plus this many burn margins before the departure
const ROUTE_DRY_MARGIN := 1.02   # (0.5.30) the dry run of a route asks for 2% more delta-v than the route needs
const LATE_LAUNCH_DAYS := 300.0 / 86400.0  # a plan can still be launched this long after its departure time
const LAUNCH_DELAY_TOLERANCE_DAYS := 300.0 / 86400.0   # (0.3.27) a plan whose burn starts up to 5 minutes short of the lead time is accepted (the lead time was re-planned for seconds)
const MIN_LAUNCH_DELAY_DAYS := GameState.BURN_MARGIN_S / 86400.0  # the first burn (the start of the ship's turn for it) is never earlier than this after "now"
const MIN_BODY_RADIUS_PX := 3.0
const BIG_BODY_PX := 60.0             # a body bigger than this (radius on the screen) does not take taps in the time-control area
const SHIP_FOCUS := "@ship"            # the name of the ship as the target of a tap or a zoom
const SHIP_PLASMA := "effects/plasma_wide"   # the shock front of aerobraking (pointed, blunt or wide, by hull)
const SHIP_SPRITE := "ships/lander_parts/lander_body"   # the lander with its legs retracted (until the ship design chooses the hull)
const SHIP_LENGTH_PX := 22.6           # the ship is a marker: it keeps this length on the screen at every zoom (30% smaller than the extended lander at 36 px)
const SHIP_FULL_BODY_FRACTION := 0.25  # the sprite is shown in full once it covers at most this part of the body's diameter ...
const SHIP_FADE_FROM := 0.667          # ... and is replaced by the triangle below this fraction of that size (smooth transition)
const SHIP_SHADOW_LIGHT := 0.25        # brightness of the ship in the shadow of the body it orbits
const SHIP_VELOCITY_STEP_DAYS := 60.0 / 86400.0
const RING_RADIUS_PX := 10.0
const RING_BELOW_PX := 2.0         # a body whose true radius is smaller than this many pixels gets a ring around it
const ORBIT_SAMPLES := 160
# Orbit lines fade in with the size of the view of their body on the screen (radius of the view in pixels, zooming
# out) and out when the view is many times bigger than the screen (in half-screens, zooming in). 10bk: 16-60 px and 1.6-5.
## Atmospheric halo layers (atmo_day / atmo_twilight): turn them if the pack draws the Sun on another side than the right.
const ATMO_ROTATION_OFFSET_DEG := 0.0
const LINE_FADE_SMALL_PX := Vector2(13.0, 48.0)
const LINE_FADE_BIG_HALF_SCREENS := Vector2(8.0, 25.0)
const MOBILE_UI_SCALE := 2.0
const ZOOM_SECONDS := 0.7          # a change of the view is a zoom of this many (real) seconds
const DOUBLE_TAP_MS := 400         # two taps on the same body within this time focus the view on it
const MAX_PX_PER_KM := 2.0         # the most the view can be zoomed in by hand
const MIN_SUN_FIT := 0.25          # the most it can be zoomed out: this fraction of the scale that fits the Sun's system
const PAN_DELAY_MS := 250          # one-finger dragging is blocked this long after a zoom
const DRAG_START_PX := 12.0        # a finger that moves this far is dragging the view, not tapping
const SNAP_OUT := 0.6667           # zooming out until the view is 50% wider than a body's own view switches to the view of the body it orbits
const TAP_REACH_PX := 26.0         # a tap this close to a body (besides its size) counts as a tap on it
const VIEW_HYSTERESIS := 1.15     # the auto view switches outwards at this multiple of the distance it switched in at

# The game state is shared between screens (see GameState); these properties are shortcuts to it.
var bodies: Dictionary:
	get: return GameState.bodies
var children: Dictionary:
	get: return GameState.children
var time_jd: float:
	get: return GameState.time_jd
	set(value): GameState.time_jd = value
var paused: bool:
	get: return GameState.paused
	set(value): GameState.paused = value
var warp_index: int:
	get: return GameState.warp_index
	set(value): GameState.warp_index = value
var legs: Array:
	get: return GameState.legs
	set(value): GameState.legs = value
var plan: Dictionary:
	get: return GameState.plan
	set(value): GameState.plan = value
var route_draft: Dictionary:   # (0.3.18) the planner is open but the route is not calculated yet (GameState.route_draft)
	get: return GameState.route_draft
	set(value): GameState.route_draft = value
var message: String:
	get: return GameState.message
	set(value): GameState.message = value

var cam_body := ""              # the camera: the body its position is counted from ...
var cam_offset := Vector2.ZERO  # ... the point at the centre of the screen, relative to that body (km)
var cam_scale := 0.0            # pixels per km
var free_camera := false        # true after the player zoomed by hand: the camera stays where it is
var last_target := ""           # the view that was chosen last (a change of it starts a zoom)
var anim_target := ""           # while zooming to a view: that view, and where the zoom started
var anim_t := 0.0
var anim_free := false
var anim_keep_scale := false    # the zoom only centres the view on the body (the scale stays)
var ship_follow := false        # the view follows the ship (set by a zoom or a tap on the ship, never by a drag)
var follow_body := ""           # the body the ship orbits while the view follows it
var follow_scale := 0.0         # the scale at which the view started to follow the ship
var anim_body0 := ""
var anim_offset0 := Vector2.ZERO
var anim_scale0 := 1.0
var line_alpha := 1.0           # transparency of the orbit lines and of the markers of the scene being drawn
var marker_alpha := 1.0
var touches: Dictionary = {}    # finger index -> position, for the pinch gesture
var gesture_ms := -1000         # when a pinch or a wheel zoom last happened (taps right after it are ignored)
var last_tap_body := ""
var last_tap_ms := 0
var mouse_down := false         # the (first) finger or the left button is down
var dragged := false            # ... and has moved so far that it drags the view
var press_point := Vector2.ZERO
var last_tap_point := Vector2.ZERO
var last_context := ""          # the context of the ship at the last frame (a change of it resets the view, see _update_context_zoom)
var auto_frame := ""            # the body the "auto" view currently shows (see _update_auto_frame)
var _plan_thread: Thread = null     # (0.3.17) the thread that calculates a course (null: none)
var _calc_cancelled := false        # (0.4.24) the Android back button was pressed during the calculation: its result is thrown away
var _calc_close_planner := false    # ... and the planner closes too (the calculation was the first one of this planner or of this destination)
var _plan_state: Dictionary = {}    # {"done" (set by the thread), "aero_was_off", "on_done"} of the calculation that is running
var _calc_overlay: CalcOverlay = null
var destination_ids: Array = []  # what the destination picker currently offers
var picker_origin := ""         # the body the picker was filled for
var ship_targets_seen := ""     # (0.4.11) the ships the picker offers as targets, as text: the picker is filled again when it changes
var ship_targets_timer := 0.0

const AU_KM := 149597870.7
const SKY_LAYERS: Array = [["sky_milkyway", "milkyway_brightness"], ["sky_stars", "star_brightness"]]
const SKY_COVER := 1.5             # the sky image is scaled to cover this many times the larger screen side (room for the parallax shift)
const SKY_PAN_RATE := 0.1           # the sky moves this fraction of the screen movement of the map (at strength 1 and panning slider 1), in every view
const SKY_SHADER_CODE := """
shader_type canvas_item;
render_mode blend_add;
uniform float brightness = 1.0;
uniform float black_level = 0.1;
void fragment() {
	vec3 rgb = max(texture(TEXTURE, UV).rgb - vec3(black_level), vec3(0.0)) / (1.0 - black_level);
	COLOR = vec4(rgb * brightness, 1.0);
}
"""
const SKY_MAX_SHIFT := 0.2         # the shift never exceeds this fraction of the larger screen side
var sky_shift := Vector2.ZERO        # the sky's shift from the screen centre (px)
var sky_origin_body := ""            # B-049/B-050: where the view was last centred (a body and an offset from it, km) ...
var sky_origin_offset := Vector2.ZERO # ... the shift of the sky is the displacement of the view from there
var sky_last_km := Vector2.ZERO      # the displacement shown in the last frame (km)
var sky_anim_d0 := Vector2.ZERO      # the displacement when the running zoom began (km); it fades out with the zoom
var sky_last_anim_t := -1.0          # anim_t of the last frame while a zoom ran (-1: none), to see when a new zoom begins
var sky_nodes: Array = []          # [Sprite2D, brightness setting name] per sky layer; behind everything else
var sprite_layer: Node2D        # the body sprites; drawn behind this control's own drawing (lines, names, the ship)
var sprite_nodes: Dictionary = {}    # sprite key -> Sprite2D
var current_scene := ""         # the scene being drawn
var marker_owner: Dictionary = {}        # body id -> [scene that draws its marker, rank]
var marker_owner_alpha: Dictionary = {}  # body id -> opacity of its marker
var scene_rank := 0              # 0 while drawing the camera body's own scene (its positions are exact), else 1
var ship_layer: Node2D          # the ship sprite, drawn over this control's own drawing
var ship_node: Sprite2D
var ship_flame: Sprite2D
var ship_plasma: Sprite2D
var ship_pivot_x := 0.0
var ship_length_units := 0.0
var ship_request: Dictionary = {}
var ship_angle := 0.0
var flips_seen := 0             # B-047: turn-round burns the ship has passed (see GameState.attitude_at)
var retro_shown := 0.0          # how far round the ship is now (0 nose first, 1 tail first); follows the plan's attitude at the turning rate
var retro_jd := -1.0
var fixed_shown := 0.0         # the same for the turn to the fixed heading of the axis-turning burn (0 along the course, 1 at the burn heading)
var fixed_jd := -1.0
var sprite_requests: Dictionary = {}  # what _draw wants shown this frame: sprite key -> request
var bar: TopBar
var info_label: RichTextLabel
var target_picker: OptionButton
var plan_button: Button
var calc_button: Button   # (0.3.18) "Calculate Route"
var launch_button: Button
var abort_button: Button
var keep_button: Button
var warning_label: Label
var launch_dialog: ConfirmationDialog
var route_dialog: AcceptDialog   # (0.5.32, Jon) the pop-up of a route that stopped after it had started
var lock_dialog: ConfirmationDialog   # (0.4.8) the notice that a ship has to stay in its orbit for another ship's rendezvous
var lock_ship := -1   # the incoming ship that the dialog offers to jump to
var lock_undock := false   # (0.4.12) the dialog is the one of a docked ship: its button undocks
var undock_button: Button
var transfer_button: Button   # (0.4.16) propellant transfer between docked ships
var transfer_dialog: ConfirmationDialog
var transfer_partner_picker: OptionButton
var transfer_slider: HSlider
var transfer_label: Label
var transfer_partners: Array = []
var abort_mission_button: Button
var aero_auto_button: Button   # (0.3.42) greyed out with the rest of the aerobraking controls when aerobraking does not apply
var abort_dialog: ConfirmationDialog
var abort_was_paused := false   # (0.3.86) whether the game was paused when the abort dialog opened
var lost_overlay: ShipLostOverlay
var event_dialog: EventDialog   # (0.4.2) the dialog for an event of a ship that is not selected
var skip_button: Button
var refuel_button: Button
var deploy_button: Button
var land_button: Button   # (0.5.6) Land from orbit / Lift off
var lift_button: Button
var buy_button: Button
var shield_button: Button
var aero_row: HFlowContainer
var orbit_separator: HSeparator        # (0.3.93) a thin line between the aerobraking controls and the orbit controls
var planner_top_separator: HSeparator   # (0.3.96) a thin line above the planner items
var planner_end_separator: HSeparator   # (0.3.96) and one under them
var limits_separator: HSeparator      # (0.3.94) a thin line above the ship controls
var limits_row: HFlowContainer         # (0.3.79) the two limits of the aerobraking planner: the shield and the health the passes leave
var shield_limit_slider: HSlider
var shield_limit_label: Label
var health_limit_slider: HSlider
var health_limit_label: Label
var limits_dragging := false
var rescue_row: HFlowContainer   # (0.3.50) the rescue burn for a ship on an orbit that dips into the atmosphere
var rescue_check: CheckButton
var flyby_row: HFlowContainer   # (0.3.88) fly-by planning: only the altitude of the pass is set (0.3.90: with the periapsis and aerobraking controls)
var flyby_check: CheckButton
var rescue_locked := false   # (0.3.54) the rest of the planner is greyed out and locked while the rescue burn is selected
var tradeoff_row: HFlowContainer   # (0.3.58) the slider between the least fuel and the least time
var tradeoff_slider: HSlider
var tradeoff_label: Label
var tradeoff_dragging := false
var tradeoff_committed := -1.0   # (0.3.103) the position of the time-vs-fuel slider that the route on screen was calculated for
var _slider_recalc := false   # (0.3.61) the calculation was asked for by the slider
var plan_slider := -1.0            # the position the player set (0 least fuel, 1 least time), -1: the planner starts at the knee of the curve
var aero_check: CheckButton
var passes_edit: LineEdit   # (0.3.21: a text box, was a slider) the number of aerobraking passes, 1 to AeroBraking.MAX_PASSES
var passes_label: Label
var altitude_slider: HSlider
var altitude_label: Label
var altitude_spin: SpinBox
var altitude_minus: Button
var altitude_plus: Button
var altitude_dragging := false
var altitude_committed := -1.0   # (0.3.103) the aerobraking altitude that the plan on screen has (km)
var orbit_row: HFlowContainer
var orbit_control: OrbitControl
var orbit_title: Label
var planner_row: HFlowContainer
var ops_row: HFlowContainer
var syncing_aero := false


func _ready() -> void:
	if OS.has_feature("mobile"):
		get_window().content_scale_factor = MOBILE_UI_SCALE
	RenderingServer.set_default_clear_color(Color(0.02, 0.02, 0.05))
	UserSettings.apply_text_scale(self)
	UserSettings.apply_display()
	if not GameState.load_data():
		set_process(false)
		return
	_build_ui()
	_fill_destinations(GameState.view_target_id)
	_sync_aero()   # (0.3.18) a plan or a route draft that was open when the screen was left shows its controls again
	_sync_orbit_control()


func _goto(scene_path: String) -> void:
	GameState.view_target_id = _selected_target_id()
	get_tree().change_scene_to_file(scene_path)


# ---------------------------------------------------------------- user interface

func _build_ui() -> void:
	bar = TopBar.new()
	bar.setup("res://main.tscn", "")
	bar.navigate.connect(_goto)
	add_child(bar)

	planner_row = bar.add_row()
	var row := planner_row
	target_picker = OptionButton.new()
	target_picker.item_selected.connect(func(_i: int) -> void: _on_target_changed())
	row.add_child(target_picker)
	plan_button = _add_button(row, "Plan", _on_plan)
	calc_button = _add_button(row, "Calculate Route", _on_calculate)
	launch_button = _add_button(row, "Launch", _on_launch)
	skip_button = _add_button(row, "Skip to Departure & Launch", _on_skip)
	abort_button = _add_button(row, "Abort launch", _on_abort)
	keep_button = _add_button(row, "Keep current course", _on_keep_course)
	undock_button = _add_button(row, "Undock", func() -> void:   # (0.4.12)
		GameState.undock(GameState.active_ship))
	transfer_button = _add_button(row, "Transfer propellant", _open_transfer_dialog)   # (0.4.16)
	abort_mission_button = _add_button(row, "Abort mission", func() -> void:
		abort_dialog.dialog_text = _abort_dialog_text()   # (0.3.82)
		abort_was_paused = paused   # (0.3.86) the game stops while the dialog is open, so the abort acts on the moment of the press
		paused = true
		abort_dialog.popup_centered(Vector2i(int(minf(520.0, get_viewport().get_visible_rect().size.x - 40.0)), 0)))
	abort_dialog = ConfirmationDialog.new()
	abort_dialog.title = "Abort the mission?"
	abort_dialog.dialog_text = "The ship flies the plan as planned (also the aerobraking passes) up to its next burn. That burn and the ones after it are cancelled and cost no propellant; from there the ship flies on in free fall. You can plan a new course afterwards."
	abort_dialog.ok_button_text = "Abort mission"
	abort_dialog.cancel_button_text = "Keep going"
	abort_dialog.dialog_autowrap = true
	abort_dialog.wrap_controls = true
	abort_dialog.confirmed.connect(_do_abort_mission)
	abort_dialog.canceled.connect(func() -> void: paused = abort_was_paused)   # (0.3.86) "Keep going", the close button and Esc: as it was
	add_child(abort_dialog)
	launch_dialog = ConfirmationDialog.new()
	launch_dialog.title = "Warning"
	launch_dialog.ok_button_text = "Launch anyway"
	launch_dialog.cancel_button_text = "Back to planning"
	launch_dialog.dialog_autowrap = true
	launch_dialog.wrap_controls = true
	add_child(launch_dialog)
	transfer_dialog = ConfirmationDialog.new()   # (0.4.16)
	transfer_dialog.title = "Transfer propellant"
	transfer_dialog.ok_button_text = "Transfer"
	transfer_dialog.cancel_button_text = "Close"
	transfer_dialog.confirmed.connect(_on_transfer_confirmed)
	var transfer_box := VBoxContainer.new()
	transfer_partner_picker = OptionButton.new()
	transfer_partner_picker.item_selected.connect(func(_i: int) -> void: _setup_transfer_slider())
	transfer_box.add_child(transfer_partner_picker)
	transfer_label = Label.new()
	transfer_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	transfer_label.custom_minimum_size = Vector2(420, 0)
	transfer_box.add_child(transfer_label)
	transfer_slider = HSlider.new()
	transfer_slider.custom_minimum_size = Vector2(420, 40)
	transfer_slider.step = 1.0
	transfer_slider.value_changed.connect(func(_v: float) -> void: _update_transfer_label())
	transfer_box.add_child(transfer_slider)
	transfer_dialog.add_child(transfer_box)
	add_child(transfer_dialog)
	lock_dialog = ConfirmationDialog.new()
	lock_dialog.title = "Awaiting rendezvous"
	lock_dialog.cancel_button_text = "Close"
	lock_dialog.confirmed.connect(_on_lock_jump)
	lock_dialog.dialog_autowrap = true
	lock_dialog.wrap_controls = true
	add_child(lock_dialog)
	route_dialog = AcceptDialog.new()   # (0.5.32)
	route_dialog.title = "Route stopped"
	route_dialog.dialog_autowrap = true
	route_dialog.wrap_controls = true
	add_child(route_dialog)
	rescue_row = bar.add_row()
	rescue_check = CheckButton.new()
	rescue_check.text = "Rescue burn: raise the orbit out of the atmosphere"
	rescue_check.toggled.connect(func(pressed: bool) -> void:
		if pressed:
			flyby_check.set_pressed_no_signal(false)   # (0.3.88) one of the two at a time
		_on_calculate())   # (0.3.50) works the route out again, as a rescue burn or as before
	rescue_row.add_child(rescue_check)
	flyby_row = bar.add_row()
	flyby_check = CheckButton.new()
	flyby_check.text = "Fly-By without capture burn"   # (0.3.92, Jon) short: a long text made the panel wider than a portrait screen
	flyby_check.toggled.connect(func(pressed: bool) -> void:
		if pressed:
			rescue_check.set_pressed_no_signal(false)   # (one of the two at a time)
		if not pressed:
			_flyby_reset_periapsis()   # (0.3.91, Jon) back to the normal planner: a periapsis inside the atmosphere or the body is put back to the lowest safe one
		orbit_control.set_flyby(pressed and _flyby_available())   # (0.3.90) the apoapsis is greyed out, the periapsis goes down to the centre of the body
		_sync_aero()   # (0.3.90) the aerobraking controls show the periapsis as well
		_on_calculate())   # (0.3.88) works the route out again, as a fly-by or as before
	flyby_row.add_child(flyby_check)
	tradeoff_row = bar.add_row()
	var fuel_end := Label.new()
	fuel_end.text = "Least fuel"
	tradeoff_row.add_child(fuel_end)
	tradeoff_slider = HSlider.new()
	tradeoff_slider.scrollable = false   # (0.3.71)
	tradeoff_slider.min_value = 0.0
	tradeoff_slider.max_value = 1.0
	tradeoff_slider.step = 0.005
	tradeoff_slider.custom_minimum_size = Vector2(260, 40)
	tradeoff_slider.drag_started.connect(func() -> void: tradeoff_dragging = true)
	tradeoff_slider.drag_ended.connect(func(_changed: bool) -> void:
		tradeoff_dragging = false
		if absf(tradeoff_slider.value - tradeoff_committed) < 0.0005:
			return   # (0.3.103) let go where it was (a scroll that began on the slider, or a touch that moved nothing): no new calculation
		_on_tradeoff_released())   # (0.3.58) the route is worked out again with the exchange rate of the new position
	tradeoff_row.add_child(tradeoff_slider)
	var time_end := Label.new()
	time_end.text = "Least time"
	tradeoff_row.add_child(time_end)
	var tradeoff_gap := Control.new()   # (0.3.65) a gap, so that "Least time" and the cost text do not read as one sentence
	tradeoff_gap.custom_minimum_size = Vector2(28, 0)
	tradeoff_row.add_child(tradeoff_gap)
	tradeoff_label = Label.new()
	tradeoff_row.add_child(tradeoff_label)
	aero_row = bar.add_row()
	aero_check = CheckButton.new()
	aero_check.text = ""   # (0.3.93) the label "Aerobrake" is in the first row of the grid, the switch is under it
	aero_check.toggled.connect(func(pressed: bool) -> void:
		if syncing_aero:
			return
		if _flyby_active():
			_flyby_aero_toggled(pressed)   # (0.3.90) a fly-by: aerobraking is the periapsis inside the atmosphere
			return
		if _draft_aero_open():
			# (0.3.22) before the first calculation: switching it on calculates the route with the planner's suggestion; off is only noted
			if pressed:
				_set_draft_aero("force_auto", _passes_value(), -1.0)
				_on_calculate()
			else:
				_set_draft_aero("off", _passes_value(), -1.0)
			return
		if _aero_unavailable_open():
			if pressed:
				message = "Aerobraking does not apply to this orbit change: it can only lower the orbit."
			_sync_aero()
			return
		if _new_plan_open():
			_replan_with_aero("force_auto" if pressed else "off", _passes_value(), -1.0)   # (0.3.21) works out the route again
			return
		_apply_aero(pressed, _passes_value(), altitude_slider.value))
	aero_row.add_child(aero_check)
	passes_label = Label.new()
	passes_label.text = "Passes:"
	aero_row.add_child(passes_label)
	# (0.3.21) A text box instead of a slider: type the number of passes (1 to 20) and press Enter. The periapsis altitude that still
	# reaches the target orbit with that many passes is found and the route is calculated again.
	passes_edit = LineEdit.new()
	passes_edit.text = "1"
	passes_edit.max_length = 2
	passes_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	passes_edit.custom_minimum_size = Vector2(64, 40)
	passes_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	passes_edit.text_submitted.connect(func(_text: String) -> void:
		passes_edit.release_focus()
		_on_passes_changed())
	passes_edit.focus_exited.connect(func() -> void:   # (0.3.22) clicking away counts as Enter, if the number changed
		if not syncing_aero and _passes_value() != _passes_shown():
			_on_passes_changed())
	aero_row.add_child(passes_edit)
	altitude_label = Label.new()
	altitude_label.text = "Altitude:"
	aero_row.add_child(altitude_label)
	altitude_minus = _add_button(aero_row, "-", func() -> void: _nudge_altitude(-0.1))
	altitude_slider = HSlider.new()
	altitude_slider.scrollable = false   # (0.3.71)
	altitude_slider.step = 0.1
	altitude_slider.custom_minimum_size = Vector2(60, 40)
	altitude_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The slider only covers a band around the current setting (see AeroBraking.BAND_KM); the number box
	# takes any altitude. The aerobraking numbers are recalculated when the slider is released.
	altitude_slider.drag_started.connect(func() -> void: altitude_dragging = true)
	altitude_slider.drag_ended.connect(func(_changed: bool) -> void:
		altitude_dragging = false
		if absf(altitude_slider.value - altitude_committed) < 0.05:
			return   # (0.3.103) the altitude did not change: nothing to calculate
		altitude_committed = altitude_slider.value
		_apply_aero(aero_check.button_pressed, _passes_value(), altitude_slider.value))
	altitude_slider.value_changed.connect(func(value: float) -> void:
		if syncing_aero:
			return
		altitude_label.text = "Altitude:"
		if altitude_dragging:
			altitude_spin.set_value_no_signal(value * UnitFormat.length_factor())
		else:
			_apply_aero(aero_check.button_pressed, _passes_value(), value))
	aero_row.add_child(altitude_slider)
	altitude_plus = _add_button(aero_row, "+", func() -> void: _nudge_altitude(0.1))
	altitude_spin = SpinBox.new()
	altitude_spin.step = 0.1
	altitude_spin.suffix = UnitFormat.length_unit()
	altitude_spin.custom_minimum_size = Vector2(120, 40)
	OrbitControl.hide_arrows(altitude_spin)   # (0.3.94)
	altitude_spin.value_changed.connect(func(value: float) -> void:
		if not syncing_aero:
			_apply_aero(aero_check.button_pressed, _passes_value(), value / UnitFormat.length_factor(), true))
	aero_row.add_child(altitude_spin)
	aero_auto_button = _add_button(aero_row, "Auto", _on_aero_auto)
	# (0.3.93, Jon) Four columns. Row 1: the labels. Row 2: the switch, the passes, the altitude (with - and +) and the Auto button. Row 3: the altitude slider.
	var aero_title := Label.new()
	aero_title.text = "Aerobrake"
	for title: Label in [aero_title, passes_label, altitude_label]:
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER   # (0.3.94) the switch is centred under its text
	aero_check.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var altitude_box := HBoxContainer.new()
	altitude_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for part: Control in [aero_check, passes_label, passes_edit, altitude_label, altitude_minus, altitude_slider, altitude_plus, altitude_spin, aero_auto_button]:
		aero_row.remove_child(part)
	altitude_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	altitude_spin.custom_minimum_size = Vector2(80, 40)
	for part: Control in [altitude_minus, altitude_spin, altitude_plus]:
		altitude_box.add_child(part)
	var aero_grid := GridContainer.new()
	aero_grid.columns = 4
	aero_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aero_grid.add_theme_constant_override("h_separation", 8)
	aero_grid.add_theme_constant_override("v_separation", 2)
	for part: Control in [aero_title, passes_label, altitude_label, Control.new(),
			aero_check, passes_edit, altitude_box, aero_auto_button,
			Control.new(), Control.new(), altitude_slider, Control.new()]:
		aero_grid.add_child(part)
	aero_row.add_child(aero_grid)
	# (0.3.94, Jon) The ship controls (the limits the planner keeps for the heat shield and the health): always shown in the planner, in two columns,
	# under the orbit controls. The title and the percentage are in the first row, the slider under them.
	limits_row = bar.add_row()   # (0.3.79)
	var shield_limit_title := Label.new()
	shield_limit_title.text = "Keep shield:"
	shield_limit_title.tooltip_text = "The planner leaves at least this share of the full heat shield capacity after the aerobraking passes."
	shield_limit_slider = _make_limit_slider(AeroBraking.min_shield_after * 100.0, 0.0)
	shield_limit_label = Label.new()
	var health_limit_title := Label.new()
	health_limit_title.text = "Keep health:"
	health_limit_title.tooltip_text = "The least health the ship has after the passes. 100%: no damage is accepted. Lower: the planner may choose a plan that damages the ship, down to this health."
	health_limit_slider = _make_limit_slider(AeroBraking.min_health_after * 100.0, 1.0)
	health_limit_label = Label.new()
	var shield_head := HBoxContainer.new()
	shield_head.add_theme_constant_override("separation", 8)
	shield_head.add_child(shield_limit_title)
	shield_head.add_child(shield_limit_label)
	var health_head := HBoxContainer.new()
	health_head.add_theme_constant_override("separation", 8)
	health_head.add_child(health_limit_title)
	health_head.add_child(health_limit_label)
	var limits_grid := GridContainer.new()
	limits_grid.columns = 2
	limits_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	limits_grid.add_theme_constant_override("h_separation", 16)
	limits_grid.add_theme_constant_override("v_separation", 2)
	for part: Control in [shield_head, health_head, shield_limit_slider, health_limit_slider]:
		limits_grid.add_child(part)
	limits_row.add_child(limits_grid)
	_update_limit_labels()
	orbit_separator = HSeparator.new()   # (0.3.93, Jon)
	orbit_separator.visible = false
	bar.box.add_child(orbit_separator)
	orbit_row = bar.add_row()
	orbit_title = Label.new()
	orbit_title.text = "Target orbit:"
	orbit_title.visible = false   # (0.3.92, Jon) the text is not shown any more (the label stays for the dimming code)
	orbit_row.add_child(orbit_title)
	orbit_control = OrbitControl.new()
	orbit_control.orbit_changed.connect(_on_target_orbit_changed)
	orbit_row.add_child(orbit_control)
	limits_separator = HSeparator.new()   # (0.3.94, Jon) under the orbit controls; the ship controls are under it
	limits_separator.visible = false
	bar.box.add_child(limits_separator)
	bar.box.move_child(limits_separator, orbit_row.get_index() + 1)
	bar.box.move_child(limits_row, limits_separator.get_index() + 1)
	# (0.3.96, Jon) a line above and under the planner items, so it is clear where the menu starts and ends
	planner_top_separator = HSeparator.new()
	planner_top_separator.visible = false
	bar.box.add_child(planner_top_separator)
	bar.box.move_child(planner_top_separator, aero_row.get_index())
	planner_end_separator = HSeparator.new()
	planner_end_separator.visible = false
	bar.box.add_child(planner_end_separator)
	bar.box.move_child(planner_end_separator, limits_row.get_index() + 1)
	ops_row = bar.add_row()
	refuel_button = _add_button(ops_row, "Refuel", _on_refuel)
	buy_button = _add_button(ops_row, "Buy propellant", _on_buy)
	shield_button = _add_button(ops_row, "Replace heat shield", func() -> void: GameState.message = GameState.replace_shield())
	deploy_button = _add_button(ops_row, "Deploy", _on_deploy)
	land_button = _add_button(ops_row, "Land", func() -> void: GameState.message = GameState.land())
	lift_button = _add_button(ops_row, "Lift off", func() -> void: GameState.message = GameState.lift_off())
	_add_button(ops_row, "Reset game", _on_reset)

	warning_label = Label.new()
	warning_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning_label.add_theme_color_override("font_color", UserSettings.colour("warning"))
	bar.box.add_child(warning_label)
	info_label = RichTextLabel.new()   # rich text so that single lines can be coloured
	info_label.bbcode_enabled = true
	info_label.fit_content = true
	info_label.scroll_active = false
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bar.box.add_child(info_label)


## Two fingers zoom (and move) the view; the mouse wheel does the same. Tapping or clicking the bottom third of the
## screen changes the time flow, as in the solar system view: left half = slower, right half = faster. Two quick taps
## on a body zoom to it.
func _gui_input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if touch != null:
		if touch.pressed:
			touches[touch.index] = touch.position
			if touches.size() >= 2:
				gesture_ms = Time.get_ticks_msec()
		else:
			touches.erase(touch.index)
		return
	var drag := event as InputEventScreenDrag
	if drag != null:
		if touches.size() >= 2 and touches.has(drag.index):
			var before_middle := _touch_middle()
			var before_distance := _touch_distance()
			touches[drag.index] = drag.position
			var after_distance := _touch_distance()
			if before_distance > 8.0 and after_distance > 8.0:
				_zoom_about(before_middle, after_distance / before_distance, _touch_middle())
			gesture_ms = Time.get_ticks_msec()
		elif touches.has(drag.index):
			touches[drag.index] = drag.position
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		# One finger (or the left button) drags the view, but not while two fingers are down or shortly after a zoom
		# (so that lifting one finger a little earlier than the other does not move the view); a drag then starts from
		# where the finger is.
		if mouse_down:
			if touches.size() >= 2 or Time.get_ticks_msec() - gesture_ms < PAN_DELAY_MS:
				press_point = motion.position
				dragged = false
			elif anim_target == "":
				if not dragged and motion.position.distance_to(press_point) > DRAG_START_PX:
					dragged = true
					_pan(motion.position - press_point)
				elif dragged:
					_pan(motion.relative)
		return
	var click := event as InputEventMouseButton
	if click == null:
		return
	if click.pressed and (click.button_index == MOUSE_BUTTON_WHEEL_UP or click.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		_zoom_about(click.position, 1.2 if click.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2, click.position)
		gesture_ms = Time.get_ticks_msec()
		return
	if click.button_index != MOUSE_BUTTON_LEFT:
		return
	if click.pressed:
		mouse_down = true
		dragged = false
		press_point = click.position
		return
	mouse_down = false
	# A tap counts when the finger is lifted, and not at the end of a pinch or a drag.
	if dragged or Time.get_ticks_msec() - gesture_ms < 350:
		dragged = false
		return
	var tapped_ship := _other_ship_at(click.position)
	if tapped_ship >= 0:
		# (0.4.2) A tap on another ship in the space the view is in selects it (the selected ship is not in the list: a tap on it zooms as before).
		if GameState.switch_ship(tapped_ship):
			_goto("res://main.tscn")
			return
	var hit := _body_at(click.position)
	# A body so big that it fills the bottom of the screen must not swallow the taps for the time controls there.
	if hit != "" and hit != SHIP_FOCUS and click.position.y >= size.y * 0.67 \
			and float(bodies[hit]["radius_km"]) * cam_scale > BIG_BODY_PX:
		hit = ""
	if hit != "":
		# A tap on a body does not change the warp; two quick taps on the same body zoom to it.
		var now := Time.get_ticks_msec()
		if hit == last_tap_body and now - last_tap_ms <= DOUBLE_TAP_MS:
			last_tap_body = ""
			_focus_body(hit)
		else:
			last_tap_body = hit
			last_tap_ms = now
		return
	if click.position.y < size.y * 0.67:
		# Two quick taps on empty space: back to the automatic view.
		var now_empty := Time.get_ticks_msec()
		if last_tap_body == "-" and now_empty - last_tap_ms <= DOUBLE_TAP_MS and click.position.distance_to(last_tap_point) < 60.0:
			last_tap_body = ""
			_start_zoom(_frame_id(), false)
		else:
			last_tap_body = "-"
			last_tap_ms = now_empty
			last_tap_point = click.position
		return
	last_tap_body = ""
	GameState.change_warp(-1 if click.position.x < size.x * 0.5 else 1)


func _touch_middle() -> Vector2:
	var total := Vector2.ZERO
	for index in touches:
		total += touches[index] as Vector2
	return total / float(maxi(touches.size(), 1))


## Distance between the first two fingers.
func _touch_distance() -> float:
	var points: Array = touches.values()
	if points.size() < 2:
		return 0.0
	return (points[0] as Vector2).distance_to(points[1] as Vector2)


func _view_centre() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.58)


## Where a body is on the screen.
func _screen_of(id: String) -> Vector2:
	return _to_screen(GameState.body_rel_to(cam_body, id, time_jd) - cam_offset, _view_centre(), cam_scale)


## (0.4.2) The index of the ship (not the selected one) under a tap, or -1. Only ships in the same space as the view (the body the camera is about) count:
## a tap on Earth in the solar system view does not select a ship that orbits Earth.
func _other_ship_at(point: Vector2) -> int:
	if cam_body == "" or anim_target != "":
		return -1
	var best := -1
	var best_distance := INF
	for marker: Dictionary in GameState.other_ship_markers(cam_body, time_jd):
		if str(marker["context"]) != cam_body:
			continue
		var p := _to_screen((marker["pos"] as Vector2) - cam_offset, _view_centre(), cam_scale)
		var distance := p.distance_to(point)
		if distance <= UserSettings.number("ship_tap_reach") and distance < best_distance:
			best = int(marker["index"])
			best_distance = distance
	return best


## (0.4.2) Shows the first event of a ship that is not selected, if there is one and no dialog is open.
func _update_event_dialog() -> void:
	if is_instance_valid(event_dialog) or GameState.event_dialogs.is_empty():
		return
	event_dialog = EventDialog.new()
	add_child(event_dialog)
	event_dialog.setup(GameState.event_dialogs[0] as Dictionary)
	event_dialog.closed.connect(_on_event_closed)
	event_dialog.jump.connect(_on_event_jump)


## (0.4.33) The loss screen is closed: another ship is selected (the one that was docked with the lost ship, else the first living one); the last ship stays.
func _on_lost_overlay_closed() -> void:
	if GameState.select_after_loss():
		_goto("res://main.tscn")


func _on_event_closed() -> void:
	GameState.finish_event_dialog(false)
	event_dialog.queue_free()


func _on_event_jump() -> void:
	var event: Dictionary = GameState.event_dialogs[0]
	event_dialog.queue_free()
	var switched := GameState.switch_ship(int(event["ship"]))
	GameState.finish_event_dialog(true)
	if switched:
		_goto("res://main.tscn")


## The body under a tap, or "" (the nearest one if several are close).
func _body_at(point: Vector2) -> String:
	if cam_body == "" or anim_target != "":
		return ""
	# Only what the view is about can be tapped: the body of the view, the body it orbits and (once the view shows
	# the body in its own size) its moons and the ship; zoomed out, the bodies next to it instead. So a tap on a
	# planet in the solar system view never hits the moon that lies on top of it.
	var pool: Array = [cam_body]
	var parent: Variant = bodies[cam_body]["parent"]
	var close := cam_scale >= 0.7 * _fit_scale(cam_body)
	if parent != null:
		pool.append(str(parent))
		if not close:
			pool.append_array(children[str(parent)])
	if close:
		pool.append_array(children[cam_body])
		if not GameState.ship_lost and not GameState.legs.is_empty() and _ship_orbit_body() == cam_body:
			var ship_point := _to_screen(GameState.ship_rel(cam_body, time_jd) - cam_offset, _view_centre(), cam_scale)
			if ship_point.distance_to(point) <= TAP_REACH_PX:
				return SHIP_FOCUS
	var best := ""
	var best_distance := INF
	for id in pool:
		var radius_px := maxf(float(bodies[id]["radius_km"]) * cam_scale, RING_RADIUS_PX)
		var distance := _screen_of(str(id)).distance_to(point)
		if distance <= radius_px + TAP_REACH_PX and distance < best_distance:
			best = str(id)
			best_distance = distance
	return best


## Double tap on a body: the view zooms to it. A double tap on the body the view is already on zooms out to the
## body it orbits (back to the automatic view when that is the Sun).
func _focus_body(id: String) -> void:
	if id == SHIP_FOCUS:
		# The ship in focus (the view follows it): another double tap zooms out to the body it orbits.
		if _ship_locked() and absf(log(cam_scale / _ship_focus_scale())) < 0.35:
			_start_zoom(follow_body, true)
		else:
			_start_zoom(SHIP_FOCUS, true)
		return
	var on_it := id == cam_body and absf(log(cam_scale / _fit_scale(id))) < 0.35
	if not on_it:
		_start_zoom(id, true)
		return
	var parent: Variant = bodies[id]["parent"]
	if parent == null:
		_start_zoom(_frame_id(), false)
	else:
		_start_zoom(str(parent), true)


## Pixels per km of the view of a body: its widest orbit fits the screen.
func _fit_scale(frame_id: String) -> float:
	var half_extent := _half_screen()
	return half_extent * GameState.VIEW_FILL / GameState.view_extent_km(frame_id, time_jd)


## Zooms to the view of a body. keep_free: the camera then stays on that body (set by the player); otherwise it
## goes back to following the automatic view.
func _start_zoom(target: String, keep_free: bool) -> void:
	anim_target = target
	anim_free = keep_free
	anim_t = 0.0
	anim_body0 = cam_body
	anim_offset0 = cam_offset
	anim_scale0 = cam_scale
	anim_keep_scale = false
	free_camera = false
	ship_follow = false


## Moves the camera: follows the chosen view, or zooms to it when the choice changed, or stays where the
## player put it.
func _update_camera(delta: float) -> void:
	var target := _frame_id()
	if cam_body == "":
		cam_body = target
		cam_offset = Vector2.ZERO
		cam_scale = _fit_scale(target)
		last_target = target
		return
	if target != last_target:
		last_target = target
		_start_zoom(target, false)
	if anim_target != "":
		anim_t += delta / ZOOM_SECONDS
		var w := smoothstep(0.0, 1.0, clampf(anim_t, 0.0, 1.0))
		var from_point := GameState.body_rel_to(cam_body, anim_body0, time_jd) + anim_offset0
		var to_ship := anim_target == SHIP_FOCUS
		var to_point := GameState.ship_rel(cam_body, time_jd) if to_ship else GameState.body_rel_to(cam_body, anim_target, time_jd)
		var scale_end := anim_scale0 if anim_keep_scale else (_ship_focus_scale() if to_ship else _fit_scale(anim_target))
		var scale_now := exp(lerpf(log(anim_scale0), log(scale_end), w))
		var span := 1.0 / anim_scale0 - 1.0 / scale_end
		var k := w if absf(span) < 1.0e-30 else (1.0 / anim_scale0 - 1.0 / scale_now) / span
		cam_offset = from_point + (to_point - from_point) * k
		cam_scale = scale_now
		if anim_t >= 1.0:
			if to_ship:
				var orbited := _ship_orbit_body()
				if orbited != "":
					cam_body = orbited
					cam_offset = GameState.ship_rel(cam_body, time_jd)
					ship_follow = true
					follow_body = orbited
					follow_scale = scale_end
			else:
				cam_body = anim_target
				cam_offset = Vector2.ZERO
			cam_scale = scale_end
			free_camera = anim_free
			anim_target = ""
	elif not free_camera:
		cam_offset = GameState.body_rel_to(cam_body, target, time_jd)
		cam_scale = _fit_scale(target)
	_rebase()
	_lock_to_ship()


## The body the ship is really in orbit around now ("" on a transfer or when the ship is lost).
func _ship_orbit_body() -> String:
	if GameState.ship_lost or GameState.legs.is_empty():
		return ""
	var leg: Dictionary = GameState.legs[GameState.leg_index_at(time_jd)]
	return str(leg["parent"]) if str(leg["kind"]) in ["orbit", "aero"] else ""


## True while the view follows the ship instead of the body it orbits.
func _ship_locked() -> bool:
	return ship_follow


## Called after a zoom by hand: the view starts to follow the ship when it is zoomed in beyond the normal view of
## the body the ship orbits (the camera is on that body), the ship is on the screen and the centre of the body is
## farther from the middle of the screen than half the smaller screen dimension. A drag never starts it.
func _try_follow() -> void:
	if ship_follow or cam_body == "" or anim_target != "":
		return
	var orbited := _ship_orbit_body()
	if orbited == "" or orbited != cam_body or cam_scale < _fit_scale(orbited):
		return
	var ship_from_centre := GameState.ship_rel(cam_body, time_jd) - cam_offset
	if ship_from_centre.length() * cam_scale > maxf(size.x, size.y) * 0.6:
		return
	var body_from_centre := GameState.body_rel_to(cam_body, orbited, time_jd) - cam_offset
	if body_from_centre.length() * cam_scale > minf(size.x, size.y) * 0.5:
		ship_follow = true
		follow_body = orbited
		follow_scale = cam_scale


const FOLLOW_RELEASE_FACTOR := 1.25   # the view lets go of the ship when it is zoomed out by this much from where it began to follow

## Follows the ship, also on a burn or a transfer far from the body it left, until the view is zoomed out by more than
## FOLLOW_RELEASE_FACTOR from the scale at which the following began, the player taps out (any zoom to a body), or
## the ship goes into orbit around another body. Then the view lets go and centres on the body.
func _lock_to_ship() -> void:
	if not ship_follow:
		return
	var orbited := _ship_orbit_body()
	var other_orbit := orbited != "" and orbited != follow_body
	if other_orbit or GameState.ship_lost or cam_scale < follow_scale / FOLLOW_RELEASE_FACTOR:
		_start_zoom(orbited if other_orbit else follow_body, true)
		anim_keep_scale = true
		return
	cam_offset = GameState.ship_rel(cam_body, time_jd)
	free_camera = true


## Pixels per km at which the ship is in focus: the body it orbits is large and the ship is on its orbit well
## outside the middle of the screen, so the view follows the ship.
func _ship_focus_scale() -> float:
	var orbited := _ship_orbit_body()
	if orbited == "":
		return cam_scale
	var distance := maxf(GameState.ship_rel(orbited, time_jd).length(), 1.0)
	var wanted := 0.75 * minf(size.x, size.y) / distance
	return clampf(maxf(wanted, _fit_scale(orbited) * 1.01), 0.0, MAX_PX_PER_KM)


## Pinch, wheel: zooms by a factor so that the point under the fingers (point) ends up under the new
## position of the fingers (new_point).
func _zoom_about(point: Vector2, factor: float, new_point: Vector2) -> void:
	if cam_body == "" or anim_target != "":
		return   # a zoom to a view is running
	var centre := _view_centre()
	var lowest := MIN_SUN_FIT * _fit_scale("sun")
	var new_scale := clampf(cam_scale * factor, lowest, MAX_PX_PER_KM)
	# Zooming out past the normal view of a body: the view of the body it orbits takes over (Moon -> Earth -> Sun).
	var parent: Variant = bodies[cam_body]["parent"]
	if factor < 1.0 and parent != null and new_scale < SNAP_OUT * _fit_scale(cam_body):
		_start_zoom(str(parent), true)
		return
	var before := Vector2(point.x - centre.x, -(point.y - centre.y)) / cam_scale
	var after := Vector2(new_point.x - centre.x, -(new_point.y - centre.y)) / new_scale
	cam_offset = cam_offset + before - after
	cam_scale = new_scale
	free_camera = true
	_rebase()
	_try_follow()


## One finger drags the view: the picture moves with the finger.
func _pan(screen_delta: Vector2) -> void:
	if cam_body == "" or anim_target != "" or _ship_locked():
		return   # (a view that follows the ship cannot be dragged: zoom out first)
	cam_offset -= Vector2(screen_delta.x, -screen_delta.y) / cam_scale
	free_camera = true
	_rebase()


## The camera is counted from the body whose own view has about the scale it has now (its parent, itself or a
## child it is near), so that the numbers stay small. Nothing changes on the screen.
func _rebase() -> void:
	var best := cam_body
	var best_score := absf(log(cam_scale / _fit_scale(cam_body)))
	var candidates: Array = (children[cam_body] as Array).duplicate()
	var parent: Variant = bodies[cam_body]["parent"]
	if parent != null:
		candidates.append(str(parent))
	for id in candidates:
		var rel := GameState.body_rel_to(cam_body, str(id), time_jd)
		if str(id) != str(parent) and (cam_offset - rel).length() > 1.5 * GameState.view_radius_km(str(id), time_jd):
			continue   # a child the camera is not near
		var score := absf(log(cam_scale / _fit_scale(str(id))))
		if score < best_score - 0.5:
			best = str(id)
			best_score = score
	if best != cam_body:
		cam_offset += GameState.body_rel_to(best, cam_body, time_jd)
		cam_body = best


func _unhandled_input(event: InputEvent) -> void:
	if _plan_thread != null:
		return   # (0.3.17) nothing can be changed while a course is calculated
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_ESCAPE:
			_goto("res://menu.tscn")
		KEY_SPACE:
			GameState.toggle_pause()
		KEY_EQUAL, KEY_KP_ADD, KEY_PERIOD:
			GameState.change_warp(1)
		KEY_MINUS, KEY_KP_SUBTRACT, KEY_COMMA:
			GameState.change_warp(-1)


func _add_button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 40)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _selected_target_id() -> String:
	if target_picker.selected < 0 or target_picker.selected >= destination_ids.size():
		return ""
	return destination_ids[target_picker.selected]


## What the destination picker was filled for: the body the ship is orbiting, or the body it is flying around.
func _picker_key() -> String:
	var body := GameState.ship_body()
	return body if body != "" else "flight:" + GameState.ship_frame()


## Fills the destination picker (the bodies near the ship's orbit, or the bodies it can be redirected to in
## flight); keeps the previous choice if still offered.
func _fill_destinations(keep_id: String) -> void:
	picker_origin = _picker_key()
	target_picker.clear()
	destination_ids = []
	GameState.refresh_ship_targets()   # (0.4.7)
	if GameState.ship_body() != "":
		destination_ids = FlightPlanner.destinations(GameState.ship_body())
	else:
		destination_ids = FlightPlanner.inflight_destinations()
	var here := GameState.ship_body() if GameState.ship_body() != "" else GameState.ship_frame()
	for id in destination_ids:
		target_picker.add_item(("Orbit around " if id == here else ("Rendezvous with " if GameState.is_ship_target(str(id)) else "To ")) + str(bodies[id]["name"]))
	var index := destination_ids.find(keep_id)
	target_picker.select(maxi(index, 0))


func _on_target_changed() -> void:
	plan_slider = -1.0   # (0.3.58) another destination has other options: the slider starts at the knee again
	var route_open: bool = not route_draft.is_empty() or (not plan.is_empty() and not bool(plan["committed"]))
	if GameState.ship_in_transit() and not route_open:
		_drop_draft(false)   # another destination was picked: the draft of the old one is no longer meant
		return
	if route_open and (not GameState.parked_leg().is_empty() or GameState.ship_in_transit()):
		# (0.3.18) The planner is open: it stays open for the new destination, without calculating (Calculate Route does that). The orbit
		# that was chosen stays, as far as it is possible around the new body; the limits of the sliders start again for the new body.
		var new_id := _selected_target_id()
		if new_id != "":
			var old_orbit: Dictionary = route_draft["orbit"] if not route_draft.is_empty() else plan.get("via_moon_orbit", plan["target_orbit"])
			GameState.target_orbits[new_id] = _orbit_for_body(new_id, old_orbit)
			plan = {}
			message = ""
			route_draft = {"target_id": new_id, "orbit": _draft_orbit(new_id)}
			_sync_orbit_control()
			_calculate_on_open()
			return
	legs = [GameState.parked_leg()]
	plan = {}
	route_draft = {}
	message = ""


## (0.3.18) The target orbit of the planner while the route is not calculated: the orbit chosen for this destination (or the default one;
## when the destination is the body the ship is at, the orbit the ship is on now), with the altitudes put in order.
## (0.3.107) The orbit the ship is on round the body target_id (an orbit segment of that body's frame), or {} when it is not on a closed orbit round it:
## parked there, or in flight on a closed orbit in its space (after an abort, after an aerobraking capture, on the capture orbit before the first apoapsis).
func _present_orbit_segment(target_id: String) -> Dictionary:
	var parked := GameState.parked_leg()
	if not parked.is_empty():
		if str(parked["parent"]) != target_id:
			return {}
		# (0.5.20, Jon) the orbit the ship is on is the draft only when the ship is in the target's own sphere of view; a ship in an orbit round Mars that matches
		# Phobos (context Phobos) gets the default orbit of Mars when Mars is the destination
		if GameState.ship_context_id != "" and GameState.ship_context_id != target_id:
			return {}
		return parked["segment"]
	var state := Trajectory.ship_state(GameState.plan_base_jd(time_jd))   # (0.3.109) during an aerobraking pass: the orbit after the pass
	if str(state["frame"]) != target_id:
		return {}
	var flown := Trajectory.segment_from_state(state)
	return flown if float(flown["eccentricity"]) < 0.999 else {}


## (0.5.29, Jon) True when the ship orbits the target body, but on an orbit that belongs to another sphere of view (after a lift-off from Phobos or
## Deimos): the draft is then the default orbit of the body, and the route is calculated at once.
func _foreign_orbit(target_id: String) -> bool:
	var parked := GameState.parked_leg()
	return not parked.is_empty() and str(parked["parent"]) == target_id and _present_orbit_segment(target_id).is_empty()


func _draft_orbit(target_id: String) -> Dictionary:
	var orbit := FlightPlanner.default_target_orbit(target_id)
	var segment := _present_orbit_segment(target_id)
	if not segment.is_empty():
		var a := float(segment["semi_major_axis_km"])
		var e := float(segment["eccentricity"])
		var radius := float(bodies[target_id]["radius_km"])
		# (0.3.106) The axis offset is the one of the present orbit (the longitude of its periapsis), so that changing only one apsis keeps the orientation.
		var axis := 0.0
		if e > 0.0001:
			axis = wrapf(float(segment["longitude_of_ascending_node_deg"]) + float(segment["argument_of_periapsis_deg"]), -180.0, 180.0)
		var low_limit := OrbitControl.MIN_FRACTION * radius   # (an orbit that dips below the surface starts at the lowest periapsis the control accepts)
		orbit = {"rp_alt_km": maxf(a * (1.0 - e) - radius, low_limit), "ra_alt_km": a * (1.0 + e) - radius, "offset_deg": axis, "dir": Kepler.direction(segment)}
	orbit.merge(GameState.target_orbits.get(target_id, {}), true)
	orbit.merge(_route_orbit_setting(target_id), true)   # (0.5.31) the orbit of the mission settings of an automatic route
	orbit["dir"] = -1 if int(orbit.get("dir", 1)) < 0 else 1
	var pair := OrbitControl.normalise(float(orbit["rp_alt_km"]), float(orbit["ra_alt_km"]), "rp")
	orbit["rp_alt_km"] = pair.x
	orbit["ra_alt_km"] = pair.y
	return orbit


## The orbit (rp_alt_km, ra_alt_km, offset_deg) kept for another body: the same numbers, except that the periapsis
## is raised above the upper limit of the atmosphere of the body (where the orbit does not decay; B-038) and nothing
## goes above the highest possible altitude. (The lower limit for aerobraking, min_periapsis_altitude_km, is not touched.)
func _orbit_for_body(body_id: String, orbit: Dictionary) -> Dictionary:
	var body: Dictionary = bodies[body_id]
	var highest := GameState.max_orbit_altitude_km(body_id)
	var rp := float(orbit["rp_alt_km"])
	var ra := float(orbit["ra_alt_km"])
	if body.get("atmosphere") is Dictionary:
		# (rounded up to the next whole km, plus 1 km, so that it is clearly above the limit: 158.2 -> 160 km)
		rp = maxf(rp, ceilf(AeroBraking.interface_altitude_km(body["atmosphere"] as Dictionary)) + 1.0)
	rp = minf(rp, highest)
	ra = minf(maxf(ra, rp + OrbitControl.EPS), highest + OrbitControl.EPS)
	rp = minf(rp, ra - OrbitControl.EPS)
	return {"rp_alt_km": rp, "ra_alt_km": ra, "offset_deg": float(orbit["offset_deg"])}


## "Keep current course": drops the draft and shows the course the ship is following again, with its
## destination and target orbit.
func _on_keep_course() -> void:
	_drop_draft(true)


func _drop_draft(show_followed_course: bool) -> void:
	route_draft = {}
	if GameState.saved_plan.is_empty():
		return
	plan = GameState.saved_plan
	GameState.saved_plan = {}
	if show_followed_course:
		var index := destination_ids.find(_control_body_id())
		if index >= 0:
			target_picker.select(index)
		GameState.target_orbits[_control_body_id()] = plan.get("via_moon_orbit", plan["target_orbit"])
		_sync_aero()
		_sync_orbit_control()
		message = "Keeping the current course."


## Makes a plan whose first burn starts at least MIN_LAUNCH_DELAY_DAYS after now, counted from the moment the ship
## starts turning for it (the burn is centred on the departure time: half of its duration before it, and the turn
## before that). make_plan(start_jd) is the planner to call.
## (0.3.27) With a rough estimate of the burn (rough_dv_kms, km/s; -1 when there is none) the lead time includes one whole burn duration
## (the burn needs only half of it, so a precise burn up to twice as long as the rough one still fits) and the precise plan is made once.
## The plan is checked afterwards, with a tolerance of LAUNCH_DELAY_TOLERANCE_DAYS, and made again only if the burn does not fit.
func _plan_with_delay(make_plan: Callable, rough_dv_kms: float = -1.0) -> Dictionary:
	var turn := GameState.half_turn_days()
	var delay := MIN_LAUNCH_DELAY_DAYS + turn
	if rough_dv_kms >= 0.0:
		delay += GameState.burn_days(rough_dv_kms)
	# (0.3.109) Before and during an aerobraking pass the new course starts after the pass (the ship runs on rails: its state after the pass is known),
	# so the maneuver can be set up beforehand and the time can be warped through the pass.
	var base := _plan_base(delay)
	var result: Dictionary = make_plan.call(base + delay, -1.0, false)
	for _attempt in 2:
		if result.has("error"):
			break
		var burn := GameState.burn_days(float(result.get("dv_departure", 0.0)))
		var needed := MIN_LAUNCH_DELAY_DAYS + turn + 0.5 * burn
		base = _plan_base(needed)
		if float(result["t_dep"]) >= base + needed - LAUNCH_DELAY_TOLERANCE_DAYS:
			break
		delay = needed
		result = make_plan.call(base + delay, -1.0, false)
	return result


## (0.3.109) The time the first burn is counted from: now, or the end of an aerobraking pass that the ship is in or that the first burn would fall into.
func _plan_base(delay: float) -> float:
	var base := GameState.plan_base_jd(time_jd)
	var start := GameState.plan_base_jd(base + delay)
	return base if start == base + delay else start




func _on_plan() -> void:
	if not route_draft.is_empty() or (not plan.is_empty() and not plan["committed"]):
		_cancel_plan()
		return
	_open_route_draft()   # (0.3.19) also in flight: the course change is opened as a draft, and Calculate Route works it out


## (0.3.18) Opens the planner without calculating: the target orbit of the chosen destination is shown (and drawn on the map) and can be
## changed; "Calculate Route" finds the launch window and the burns, and only then can the ship be launched.
func _open_route_draft() -> void:
	var target_id := _selected_target_id()
	var parked := GameState.parked_leg()
	var in_transit := GameState.ship_in_transit()
	if target_id == "" or (parked.is_empty() and not in_transit):
		return
	if _open_course_blocks(target_id):
		message = "The ship is on an open course round %s (a flyby after an abort). A new course cannot be planned from it yet; wait until it has left, or reset the game." % GameState.ship_frame().capitalize()
		return
	rescue_check.set_pressed_no_signal(false)   # (0.3.50) a new planner starts without the rescue burn
	flyby_check.set_pressed_no_signal(false)   # (0.3.88) ... and without the fly-by
	plan_slider = float(_route_settings_now().get("slider", -1.0))   # (0.3.58) ... and with the slider at the knee of the curve (0.5.31: or where the mission settings of an automatic route put it)
	# A new orbit around the body the ship is at starts from the current orbit, not from an earlier choice.
	if not parked.is_empty() and target_id == str(parked["parent"]):
		GameState.target_orbits.erase(target_id)
	elif parked.is_empty() and not _present_orbit_segment(target_id).is_empty():
		GameState.target_orbits.erase(target_id)   # (0.3.107) in flight on an orbit round the body: the same (the draft starts from the present orbit)
	# Between the burns of a running plan the plan and its later legs stay while the planner is open (B-055); in flight (a course change)
	# the plan the ship is following stays saved until the new one is launched.
	if not plan.is_empty() and plan["committed"] and GameState.saved_plan.is_empty():
		GameState.saved_plan = plan
	if not in_transit and GameState.saved_plan.is_empty():
		legs = [parked]
	plan = {}
	message = ""
	route_draft = {"target_id": target_id, "orbit": _draft_orbit(target_id)}
	if _foreign_orbit(target_id) or not _route_orbit_setting(target_id).is_empty():
		GameState.target_orbits[target_id] = (route_draft["orbit"] as Dictionary).duplicate()   # (0.5.29) the default orbit is the one that is planned (the planner used the present orbit of the moon)
	paused = true
	_sync_orbit_control()
	last_target = _frame_id()
	_start_zoom(last_target, false)
	_calculate_on_open()


## (0.3.25) The route is calculated once as soon as the planner opens (or the destination changes), so that the aerobraking controls show the
## planner's suggestion instead of placeholders. (0.3.63) For every destination, not only one with an atmosphere: the slider between fuel and
## time is there at once (greyed out when there is no choice). Not for a new orbit round the body the ship is at: its target orbit has to be
## set first (the draft starts as the present orbit), and changing it starts the draft again.
func _calculate_on_open() -> void:
	if route_draft.is_empty() or _plan_thread != null:
		return
	var target_id := str(route_draft["target_id"])
	if (target_id == GameState.ship_body() or target_id == GameState.ship_frame()) and not GameState.ship_in_transit() and not _foreign_orbit(target_id):
		return
	if not _present_orbit_segment(target_id).is_empty():
		return   # (0.3.108) in flight on a closed orbit round the body the draft starts as the present orbit too (as for a parked ship): not calculated at once
	_on_calculate()


## (0.3.50) Is a rescue burn possible now: the planner is open for a new orbit round the body the ship is at, and the orbit the ship is on
## dips into the atmosphere of the body (the ship decays)?
func _rescue_available() -> bool:
	if route_draft.is_empty() and (plan.is_empty() or bool(plan["committed"])):
		return false
	var state := Trajectory.ship_state(time_jd)   # (0.3.51) also in flight: on the capture orbit before the first apoapsis the leg is not an orbit leg yet
	if _selected_target_id() != str(state["frame"]):
		return false
	return OrbitSolver.state_dips_into_atmosphere(state)


## (0.3.88) Is fly-by planning possible now: the planner is open and the destination is a body the planner can send the ship to, other than the
## space the ship is in (Jon: the ship need not be in the space of the body; a transfer without the capture), or the body whose space the ship is in
## when the ship is on an open course (it flies past the body) or on an orbit that dips below the atmosphere or the surface
## (OrbitSolver.state_is_flyby_candidate).
func _flyby_available() -> bool:
	if route_draft.is_empty() and (plan.is_empty() or bool(plan["committed"])):
		return false
	var target_id := _selected_target_id()
	if target_id == "" or not FlightPlanner.TARGETS.has(target_id):
		return false
	var state := Trajectory.ship_state(time_jd)
	if target_id != str(state["frame"]):
		return true
	# (0.3.99, Jon) A ship in flight (after a launch and an abort, for example) that is still moving in towards the body can always be given a fly-by
	# (a burn that sets the periapsis); before only an open course or a periapsis inside the atmosphere counted.
	if OrbitSolver.days_to_periapsis(state) < 0.0:
		return false   # (0.3.100) the ship is moving away from the body (an escape): there is no pass ahead
	if GameState.ship_in_transit():
		return true
	return OrbitSolver.state_is_flyby_candidate(state)


## (0.3.90) Is a fly-by being planned: the box is ticked and the planner is open for one.
func _flyby_active() -> bool:
	return flyby_check.button_pressed and _flyby_available()


## (0.3.90) The periapsis altitude (km) the planner has now for the destination: that of the orbit in the plan or the draft (the orbit control shows it).
func _flyby_shown_rp() -> float:
	var orbit: Dictionary = {}
	if not plan.is_empty():
		orbit = plan.get("via_moon_orbit", plan.get("target_orbit", {}))
	elif not route_draft.is_empty():
		orbit = route_draft["orbit"]
	return float(orbit.get("rp_alt_km", orbit_control.rp_alt))


## (0.3.90, Jon) The periapsis control and the aerobraking altitude are one setting in a fly-by: a new altitude goes into the orbit control (as if it had been
## typed there) and the fly-by is worked out again.
func _flyby_set_altitude(alt_km: float) -> void:
	if _plan_thread != null:
		_sync_aero()
		return
	if is_equal_approx(alt_km, _flyby_shown_rp()):
		return
	var pair := OrbitControl.normalise(alt_km, orbit_control.ra_alt, "rp")
	orbit_control.set_orbit(alt_km, pair.y, orbit_control.offset_deg, orbit_control.direction)
	_on_target_orbit_changed(alt_km, pair.y, orbit_control.offset_deg, orbit_control.direction)


## (0.3.91) The lowest periapsis (km above the surface) of an orbit that does not decay: just above the atmosphere (as in _orbit_for_body), or 10 km without one.
func _lowest_safe_periapsis_km(body_id: String) -> float:
	var atmosphere = bodies[body_id].get("atmosphere")
	if atmosphere is Dictionary:
		return ceilf(AeroBraking.interface_altitude_km(atmosphere as Dictionary)) + 1.0
	return 10.0


## (0.3.91, Jon) When the fly-by box is unticked: a periapsis below the lowest safe one is raised to it (the ship has no use for a decaying orbit as a target).
func _flyby_reset_periapsis() -> void:
	if _plan_thread != null or (route_draft.is_empty() and plan.is_empty()):
		return
	var low := _lowest_safe_periapsis_km(_selected_target_id())
	if _flyby_shown_rp() >= low:
		return
	var pair := OrbitControl.normalise(low, orbit_control.ra_alt, "rp")
	orbit_control.set_orbit(low, pair.y, orbit_control.offset_deg, orbit_control.direction)
	_on_target_orbit_changed(low, pair.y, orbit_control.offset_deg, orbit_control.direction)


## (0.3.90) The aerobraking box in a fly-by: on = a periapsis inside the atmosphere (a pass with drag, flown in free fall); off = above it.
func _flyby_aero_toggled(pressed: bool) -> void:
	var atmosphere = bodies[_selected_target_id()].get("atmosphere")
	if not (atmosphere is Dictionary):
		_sync_aero()
		return
	var top := AeroBraking.interface_altitude_km(atmosphere)
	if pressed:
		_flyby_set_altitude(clampf(altitude_slider.value, 0.0, top - 1.0))   # (0.3.91, Jon) the periapsis takes the altitude of the aerobraking slider (its top when the pass was above the atmosphere)
	else:
		_flyby_set_altitude(top + 20.0)


## (0.3.90) The aerobraking controls in a fly-by: one pass, the altitude is the periapsis of the fly-by (inside the atmosphere: on; above or below: off).
func _sync_flyby_aero() -> void:
	syncing_aero = true
	var dim := Color(1, 1, 1, 0.4)
	var atmosphere = bodies[_selected_target_id()].get("atmosphere")
	passes_edit.text = "1"
	passes_edit.editable = false
	passes_label.modulate = dim
	aero_auto_button.disabled = true
	if not (atmosphere is Dictionary):
		aero_check.set_pressed_no_signal(false)
		aero_check.disabled = true
		altitude_slider.editable = false
		altitude_spin.editable = false
		altitude_minus.disabled = true
		altitude_plus.disabled = true
		altitude_label.modulate = dim
		syncing_aero = false
		return
	var factor := UnitFormat.length_factor()
	var top := AeroBraking.interface_altitude_km(atmosphere)
	var rp := _flyby_shown_rp()
	var inside := rp >= 0.0 and rp < top
	aero_check.disabled = false
	aero_check.set_pressed_no_signal(inside)
	altitude_slider.min_value = 0.0
	altitude_slider.max_value = top - 1.0
	altitude_slider.set_value_no_signal(clampf(rp, 0.0, top - 1.0))
	altitude_committed = altitude_slider.value
	altitude_spin.min_value = 0.0
	altitude_spin.max_value = (top - 1.0) * factor
	altitude_spin.set_value_no_signal(clampf(rp, 0.0, top - 1.0) * factor)
	# (0.3.93, Jon) The altitude controls are greyed out while Aerobrake is off (switch it on first).
	altitude_slider.editable = inside
	altitude_spin.editable = inside
	altitude_minus.disabled = not inside
	altitude_plus.disabled = not inside
	altitude_label.modulate = Color(1, 1, 1, 1.0) if inside else dim
	syncing_aero = false


## (0.3.19) Does an open course (a hyperbola: a flyby after an abort, or the escape from a planet) stop the planner? Not when the new in-flight
## planner (FlightPlanner) plans from the state of the ship, which also works on a hyperbola.
func _open_course_blocks(target_id: String) -> bool:
	if not Kepler.is_hyperbolic(GameState.legs[GameState.leg_index_at(time_jd)]["segment"]):
		return false
	return not _flight_planner_ok(target_id)


## (0.3.19) True when the course change to this destination is planned by FlightPlanner (from the state of the ship in flight).
func _flight_planner_ok(target_id: String) -> bool:
	return GameState.ship_in_transit() and target_id != "" \
			and FlightPlanner.handles(target_id, GameState.plan_base_jd(time_jd) + MIN_LAUNCH_DELAY_DAYS)


## (0.3.18) "Calculate Route": works out the launch window and the burns for the target orbit that is set.
func _on_calculate() -> void:
	if _plan_thread != null:
		return
	GameState.refresh_ship_targets()   # (0.4.7) the orbits of the other ships now
	if route_draft.is_empty():
		# (0.3.23) A route that is calculated already: calculate it again (a new launch window, or the aerobraking settings that were
		# changed since). The aerobraking settings of the plan stay as they are: off stays off (a player who keeps the shield for later is
		# not overruled), a plan with aerobraking keeps its passes and altitude.
		if plan.is_empty() or bool(plan["committed"]):
			return
		var plan_aero: Dictionary = plan.get("aero", {})
		if not bool(plan_aero.get("available", false)):
			AeroBraking.request = {"mode": "auto"}
		elif bool(plan_aero["enabled"]) and _slider_recalc:
			# (0.3.62) A new launch window (the slider) is a new flight: other arrival speed, heat and fuel, so the passes and the altitude are worked out again.
			AeroBraking.request = {"mode": "auto"}
		elif bool(plan_aero["enabled"]):
			AeroBraking.request = {"mode": "manual", "n": int(plan_aero["n"]), "h_km": float(plan_aero["h_km"])}
		else:
			AeroBraking.request = {"mode": "off"}
		_make_plan(bool(plan_aero.get("available", false)) and not bool(plan_aero["enabled"]), func() -> void:   # (an old plan with aerobraking off keeps it off too)
			if not plan.is_empty():
				last_target = _frame_id()
				_start_zoom(last_target, false))
		return
	AeroBraking.request = _draft_request()
	_make_plan(false, func() -> void:
		if not plan.is_empty():
			last_target = _frame_id()
			_start_zoom(last_target, false))


## Cancel: forgets the orbit chosen for this destination and closes the planner. A course change in flight
## goes back to showing the course the ship is following.
func _cancel_plan() -> void:
	rescue_check.set_pressed_no_signal(false)
	flyby_check.set_pressed_no_signal(false)   # (0.3.88)
	plan_slider = -1.0
	if not plan.is_empty():
		GameState.target_orbits.erase(str(plan["target_id"]))
	if not route_draft.is_empty():
		GameState.target_orbits.erase(str(route_draft["target_id"]))
	GameState.target_orbits.erase(_selected_target_id())
	route_draft = {}
	if not GameState.saved_plan.is_empty():
		_drop_draft(true)
		return
	plan = {}
	var parked := GameState.parked_leg()
	if not parked.is_empty():
		legs = [parked]
	message = ""


## Plans the next departure with the player's target orbit for the chosen destination. With keep_aero_off an
## earlier decision to switch aerobraking off is kept.
func _make_plan(keep_aero_off: bool, on_done := Callable()) -> void:
	if _plan_thread != null:
		return   # (0.3.17) a course is being calculated; nothing can start another one
	FlightPlanner.rescue_mode = rescue_check.button_pressed and _rescue_available()   # (0.3.50)
	FlightPlanner.flyby_mode = flyby_check.button_pressed and _flyby_available()   # (0.3.88)
	FlightPlanner.flyby_altitude_km = _flyby_shown_rp()   # (0.3.90) the periapsis of the orbit control
	FlightPlanner.flyby_direction = orbit_control.direction   # (0.3.90) and its direction switch: the side the ship passes the body on
	PlanOptions.slider = plan_slider   # (0.3.58) the planners choose between time and fuel with this position (-1: the knee of the curve)
	PlanOptions.last = {}
	var target_id := _selected_target_id()
	if _open_course_blocks(target_id):
		# (0.3.2) the old planners work from an ellipse; (0.3.19) the in-flight planner (FlightPlanner) also plans from a hyperbola
		message = "The ship is on an open course round %s (a flyby after an abort). A new course cannot be planned from it yet; wait until it has left, or reset the game." % GameState.ship_frame().capitalize()
		return
	var aero_was_off: bool = keep_aero_off and not plan.is_empty() and not bool(plan.get("aero", {}).get("enabled", false))
	if aero_was_off and str(AeroBraking.request.get("mode", "auto")) == "auto":
		AeroBraking.request = {"mode": "off"}   # (0.3.21, new solver) an earlier decision to switch aerobraking off is kept
	if GameState.ship_in_transit():
		# A course change: the plan the ship is following stays saved until the new one is launched.
		if GameState.saved_plan.is_empty() and not plan.is_empty() and plan["committed"]:
			GameState.saved_plan = plan
		# (0.3.19) The new in-flight planner (FlightPlanner) plans from the state of the ship, on another thread; where it does not apply
		# (the Moon, other planets) the old planner (CourseChange) is used on the main thread, as before.
		var new_planner := _flight_planner_ok(target_id)
		var course_work := func() -> Dictionary:
			var rough_dv := FlightPlanner.rough_burn_kms(target_id, GameState.plan_base_jd(time_jd) + MIN_LAUNCH_DELAY_DAYS + GameState.half_turn_days()) if new_planner else -1.0
			var make_course := func(start: float, _fixed: float, _quick: bool) -> Dictionary:
				if not new_planner:
					return {"error": "A course to %s cannot be planned from where the ship is." % str(bodies[target_id]["name"])}
				if FlightPlanner.rendezvous_ok(target_id):   # (0.3.33) Phobos and Deimos in flight: the course to Mars and the phasing
					var rendezvous := FlightPlanner.plan_rendezvous_inflight(target_id, start, GameState.target_orbits.get(target_id, {}))
					if not rendezvous.has("fallback"):
						return rendezvous
				else:
					var fresh := {}
					if FlightPlanner.flyby_mode and str(Trajectory.ship_state(start)["frame"]) != target_id:
						fresh = FlightPlanner.plan_flyby_inflight(target_id, start)   # (0.3.88) a fly-by of another body: the transfer without the capture
					else:
						fresh = FlightPlanner.plan_inflight_with_aero(target_id, start, GameState.target_orbits.get(target_id, {}))   # (0.3.68)
					if not fresh.has("fallback"):
						return fresh
				return {"error": "A course to %s cannot be planned from where the ship is." % str(bodies[target_id]["name"])}
			return _plan_with_delay(make_course, rough_dv)
		if new_planner and PLAN_IN_THREAD and AeroBraking.reserve_kms <= 0.0 and _start_plan_thread(course_work, aero_was_off, on_done):
			return
		_apply_plan_result(course_work.call(), aero_was_off)
		if on_done.is_valid():
			on_done.call()
		return
	var parked := GameState.parked_leg()
	if parked.is_empty():
		return
	# (0.2.25, B-055) Between the burns of a running plan the ship is in an orbit, but the plan and its later legs must stay while the
	# planner is open (they were dropped, which ended the running burn even when the new plan was cancelled): keep them, as in a
	# course change; only a launched new plan replaces them.
	if not plan.is_empty() and plan["committed"] and GameState.saved_plan.is_empty():
		GameState.saved_plan = plan
	if GameState.saved_plan.is_empty():
		legs = [parked]
	var work := func() -> Dictionary:
		var make_parked := func(start: float, _fixed: float, _quick: bool) -> Dictionary:
			if FlightPlanner.flyby_mode and str(parked["parent"]) != target_id:
				return FlightPlanner.plan_flyby_from_parking(str(parked["parent"]), parked["segment"], target_id, start)   # (0.3.88)
			return FlightPlanner.plan_from_parking(str(parked["parent"]), parked["segment"], target_id, start, GameState.target_orbits.get(target_id, {}))
		return _plan_with_delay(make_parked)
	if _plan_in_thread(parked, target_id) and _start_plan_thread(work, aero_was_off, on_done):
		return
	_apply_plan_result(work.call(), aero_was_off)
	if on_done.is_valid():
		on_done.call()


## (0.3.17) The transfers of the new solver (planet to planet, Earth and Moon) are calculated on another thread; everything else (the old
## planners, which write to shared variables such as AeroBraking.reserve_kms) stays on the main thread.
func _plan_in_thread(parked: Dictionary, target_id: String) -> bool:
	if not PLAN_IN_THREAD or AeroBraking.reserve_kms > 0.0:
		return false
	var origin_id := str(parked["parent"])
	return FlightPlanner.rendezvous_ok(target_id) or FlightPlanner.parked_here_ok(origin_id, target_id) or (origin_id != target_id and (TransferSolver.supported(origin_id, target_id) or FlightPlanner.parked_ok(origin_id, target_id)))


## (0.3.17) Starts the calculation on a thread: the game time stops, an overlay with a rotating arc and "Calculating Course." takes the
## taps, and _poll_plan_thread finishes the plan on the main thread when the thread is done. False if the thread could not be started.
func _start_plan_thread(work: Callable, aero_was_off: bool, on_done: Callable) -> bool:
	Trajectory.warm_caches()
	var state := {"done": false, "aero_was_off": aero_was_off, "on_done": on_done}
	TransferSolver.cancel_requested = false
	_calc_cancelled = false
	var runner := func() -> Variant:
		var outcome: Variant = work.call()
		state["done"] = true
		return outcome
	var thread := Thread.new()
	if thread.start(runner) != OK:
		return false
	_plan_thread = thread
	_plan_state = state
	paused = true
	GameState.planning_busy = true
	_calc_overlay = CalcOverlay.new()
	add_child(_calc_overlay)
	return true


## (0.3.17) Called every frame: when the thread has finished, takes its plan and shows it (as the old synchronous planning did).
func _poll_plan_thread() -> void:
	if _plan_thread == null or not bool(_plan_state.get("done", false)):
		return
	var outcome: Variant = _plan_thread.wait_to_finish()
	_plan_thread = null
	GameState.planning_busy = false
	if is_instance_valid(_calc_overlay):
		_calc_overlay.queue_free()
	_calc_overlay = null
	if _calc_cancelled:
		_finish_cancelled_calculation()
		return
	var on_done: Callable = _plan_state["on_done"]
	var aero_was_off := bool(_plan_state["aero_was_off"])
	_plan_state = {}
	if outcome is Dictionary:
		_apply_plan_result(outcome as Dictionary, aero_was_off)
	else:
		_apply_plan_result({"error": "The course calculation failed (see the Godot output)."}, false)
	if on_done.is_valid():
		on_done.call()


## (0.4.24, Jon) The Android back button during a calculation: the planners look at TransferSolver.cancel_requested and give up; the result is thrown
## away. When the calculation was the first of the planner (the planner has just been opened, or the destination changed: there is no plan yet) the
## planner closes; when a plan was on the screen (a recalculation: the slider, the orbit, Calculate Route again) the plan stays and the planner stays open.
func _finish_cancelled_calculation() -> void:
	var close_planner := _calc_close_planner
	_calc_cancelled = false
	_calc_close_planner = false
	TransferSolver.cancel_requested = false
	_plan_state = {}
	_slider_recalc = false
	AeroBraking.request = {"mode": "auto"}
	paused = true
	if close_planner:
		_cancel_plan()
		message = "Calculation cancelled."
		return
	if not plan.is_empty():
		plan_slider = float((plan.get("tradeoff", {}) as Dictionary).get("slider", -1.0))   # the slider goes back to the plan that is shown
	message = "Calculation cancelled: the plan on the screen is the one from before."
	_sync_aero()
	_sync_orbit_control()


func _exit_tree() -> void:
	# (0.5.25, Jon) the Operations screen opens on the body the map is focused on (the ship's place when the map follows a ship)
	GameState.map_focus_body = cam_body if (GameState.bodies.has(cam_body) and not GameState.is_ship_target(cam_body)) else GameState.ship_place()
	if _plan_thread != null:   # a thread must be finished before it is freed
		_plan_thread.wait_to_finish()
		_plan_thread = null
		GameState.planning_busy = false
	if _dry_thread != null:
		_dry_thread.wait_to_finish()
		_dry_thread = null
		GameState.planning_busy = false


## The part of planning that comes after the calculation: shows the plan (or the error) and sets up the controls.
func _apply_plan_result(result: Dictionary, aero_was_off: bool) -> void:
	paused = true
	AeroBraking.request = {"mode": "auto"}   # (0.3.21) the request of the player's aerobraking settings is used up
	var from_slider := _slider_recalc
	_slider_recalc = false
	if result.has("error"):
		if from_slider and route_draft.is_empty() and GameState.saved_plan.is_empty() and not plan.is_empty() and not bool(plan["committed"]):
			# (0.3.61) No route could be made for the position of the slider: the plan on the screen stays (the planner used to close itself).
			plan_slider = float((plan.get("tradeoff", {}) as Dictionary).get("slider", -1.0))
		elif not route_draft.is_empty():
			plan = {}   # (0.3.18) the planner stays open on the target orbit: change it and calculate again
		else:
			plan = GameState.saved_plan if not GameState.saved_plan.is_empty() else {}
			GameState.saved_plan = {}
		message = str(result["error"])
	else:
		route_draft = {}
		plan = result
		message = str(result.get("route_note", ""))
		if plan_slider >= 0.0 and plan.has("tradeoff"):
			plan_slider = float((plan["tradeoff"] as Dictionary).get("slider", plan_slider))   # (0.3.61) the position that was used (a lower one if the flight could not be aimed)
		if aero_was_off and plan["aero"]["available"]:
			AeroBraking.reserve_kms = float(plan.get("via_reserve_kms", 0.0))
			AeroBraking.apply(plan, false, int(plan["aero"]["n"]), float(plan["aero"]["h_km"]))
			AeroBraking.reserve_kms = 0.0
			FlightPlanner.update_follow_up(plan)
		_sync_aero()
		_sync_orbit_control()


## The player changed the target orbit: remember it for this destination. In flight (a course change) the plan is made again at once;
## with the ship in orbit (0.3.18) the route that was calculated is dropped, the new orbit is drawn on the map and "Calculate Route"
## has to be pressed again.
func _on_target_orbit_changed(rp_alt_km: float, ra_alt_km: float, offset_deg: float, direction: int) -> void:
	if _plan_thread != null:
		return
	var target_id := _selected_target_id()
	var orbit := {"rp_alt_km": rp_alt_km, "ra_alt_km": ra_alt_km, "offset_deg": offset_deg, "dir": direction}
	if route_draft.is_empty() and (plan.is_empty() or plan["committed"]):
		return
	GameState.target_orbits[target_id] = orbit
	plan_slider = -1.0   # (0.3.58) another target orbit has other options
	var kept_aero: Dictionary = route_draft.get("aero", {})
	if kept_aero.is_empty() and not plan.is_empty() and bool(plan.get("aero", {}).get("available", false)) and not bool(plan["aero"]["enabled"]):
		kept_aero = {"mode": "off", "n": 1, "h_km": -1.0}   # (0.3.22) aerobraking switched off stays off
	plan = {}
	message = ""
	route_draft = {"target_id": target_id, "orbit": _draft_orbit(target_id)}
	if not kept_aero.is_empty():
		route_draft["aero"] = kept_aero
	_sync_orbit_control()
	if _flyby_active():
		_on_calculate()   # (0.3.90) a fly-by is worked out again at once (the periapsis or the direction was changed)


func _sync_orbit_control() -> void:
	_sync_aero()   # (0.3.22) the aerobraking controls follow the draft too
	var control_id: String
	var orbit: Dictionary
	if not plan.is_empty():
		control_id = _control_body_id()
		orbit = plan.get("via_moon_orbit", plan["target_orbit"])   # (on the way to a moon: the orbit around the moon)
	elif not route_draft.is_empty():
		control_id = str(route_draft["target_id"])
		orbit = route_draft["orbit"]
	else:
		return
	var target: Dictionary = bodies[control_id]
	orbit_control.setup(float(target["radius_km"]), GameState.max_orbit_altitude_km(control_id))
	orbit_control.set_orbit(float(orbit["rp_alt_km"]), float(orbit["ra_alt_km"]), float(orbit["offset_deg"]), int(orbit.get("dir", 1)))


## The moment the mission time is zero: the departure burn of the plan (in a launched plan the time stored at the launch; in a course
## change the zero of the plan it replaces, so the counter goes on).
func _mission_zero() -> float:
	if plan.has("t_zero"):
		return float(plan["t_zero"])
	if plan.get("midflight", false) and GameState.saved_plan.has("t_zero"):
		return float(GameState.saved_plan["t_zero"])
	return float(plan["t_dep"])


## The body whose orbit the orbit control shows: the destination, which on the way to a moon is the moon (the plan itself ends at its planet).
func _control_body_id() -> String:
	return str(plan.get("via_moon_id", plan.get("rendezvous_id", plan["target_id"])))   # (0.3.33: a direct rendezvous plan is controlled as the moon)


## Launches; if the plan will end badly (crash, burn-up, too slow, escape) the player must confirm first.
## (0.4.8) "Go to <ship>" in the lock dialog: the planner closes, the incoming ship is selected and time runs in real time.
func _on_lock_jump() -> void:
	if lock_undock:
		GameState.undock(GameState.active_ship)   # (0.4.13) "Undock and launch": the launch goes on (it was confirmed before the dialog came up)
		_do_launch()
		return
	if GameState.switch_ship(lock_ship):
		paused = false
		warp_index = 0
		_goto("res://main.tscn")


## (0.4.16) The dialog for moving propellant between this ship and a ship docked with it directly: the slider is the propellant of this ship, the
## other ship gets the rest of the two (free, immediate; nothing is lost).
func _open_transfer_dialog() -> void:
	transfer_partners = GameState.docked_direct(GameState.active_ship)
	if transfer_partners.is_empty():
		return
	transfer_partner_picker.clear()
	for i: int in transfer_partners:
		transfer_partner_picker.add_item(GameState.ship_name_at(i))
	transfer_partner_picker.visible = transfer_partners.size() > 1
	transfer_partner_picker.select(0)
	_setup_transfer_slider()
	var transfer_width := int(minf(520.0, get_viewport().get_visible_rect().size.x - 40.0))
	transfer_dialog.min_size = Vector2i(transfer_width, 0)
	transfer_dialog.popup_centered(Vector2i(transfer_width, 0))


func _setup_transfer_slider() -> void:
	var partner: int = transfer_partners[transfer_partner_picker.selected]
	var own := GameState.fuel_of(GameState.active_ship)
	var total := own + GameState.fuel_of(partner)
	transfer_slider.min_value = maxf(0.0, total - GameState.fuel_capacity_of(partner))   # (0.5.28) the tanks of the two ships can differ
	transfer_slider.max_value = minf(GameState.fuel_capacity_of(GameState.active_ship), total)
	transfer_slider.set_value_no_signal(own)
	_update_transfer_label()


func _update_transfer_label() -> void:
	var partner: int = transfer_partners[transfer_partner_picker.selected]
	var own := GameState.fuel_of(GameState.active_ship)
	var total := own + GameState.fuel_of(partner)
	var level := float(transfer_slider.value)
	var moved := own - level
	var lines: PackedStringArray = []
	lines.append("%s: %.0f kg (%.2f km/s)" % [GameState.ship_name, level, GameState.dv_for_fuel(level)])
	lines.append("%s: %.0f kg (%.2f km/s)" % [GameState.ship_name_at(partner), total - level, GameState.dv_for_fuel(total - level)])
	if absf(moved) < 1.0:
		lines.append("Move the slider to move propellant between the ships.")
	elif moved > 0.0:
		lines.append("%.0f kg go from %s to %s." % [moved, GameState.ship_name, GameState.ship_name_at(partner)])
	else:
		lines.append("%.0f kg go from %s to %s." % [-moved, GameState.ship_name_at(partner), GameState.ship_name])
	transfer_label.text = "\n".join(lines)


func _on_transfer_confirmed() -> void:
	var partner: int = transfer_partners[transfer_partner_picker.selected]
	GameState.transfer_propellant(GameState.active_ship, partner, float(transfer_slider.value))
	_update_ui()


func _popup_lock_dialog() -> void:
	var lock_width := int(minf(520.0, get_viewport().get_visible_rect().size.x - 40.0))
	lock_dialog.min_size = Vector2i(lock_width, 0)
	lock_dialog.size = Vector2i(lock_width, 0)
	lock_dialog.popup_centered(Vector2i(lock_width, 0))


## ---------------------------------------------------------------- automatic cargo route (0.5.28, Jon)
## A route that runs automatically (GameState.route_job) is carried out here, because time runs and the planner lives on this screen. It works out by itself which step is next:
## load at the start, lift off if landed, plan and launch the default transfer (as if the planner had been opened for the destination and nothing changed), wait for the flight
## (the player warps), land if the end is on the ground, unload. Anything that is not fine (an error or warning of the plan, too little propellant, ...) stops the route before it
## launches and says why; "Launch anyway" is never used.
var route_timer := 0.0


func _route_stop(reason: String, prefix := "The route stopped: ") -> void:
	if not route_draft.is_empty() or (not plan.is_empty() and not bool(plan["committed"])):
		_cancel_plan()   # a draft or a plan that was not launched is closed
	_route_restore_selection()
	_route_halt("%s%s" % [prefix, reason])


## (0.5.32, Jon) The route is over with a reason. Before anything has moved the Operations screen shows it (0.5.29); a run that has started shows a pop-up on the orbit map
## (whichever ship is selected) and the time stops, so the reason is not missed.
func _route_halt(text: String) -> void:
	var moved := bool(GameState.route_job.get("moved", false))
	GameState.stop_route_job(text)
	if moved:
		route_dialog.dialog_text = text
		paused = true
		route_dialog.popup_centered(Vector2i(int(minf(520.0, get_viewport().get_visible_rect().size.x - 40.0)), 0))
	else:
		get_tree().change_scene_to_file("res://cargo.tscn")


## (0.5.31) The mission settings of the route that plans now ({} = the default plan).
func _route_settings_now() -> Dictionary:
	if not _route_plans_now() or bool(GameState.route_job.get("back", false)):
		return {}   # (0.5.32) the way back uses the default plan
	var index := int(GameState.route_job["route"])
	if index < 0 or index >= GameState.routes.size():
		return {}
	return GameState.route_settings(GameState.routes[index])


## (0.5.31) The target orbit of the mission settings for a planet or moon target ({} when there is none, or the target is a ship).
func _route_orbit_setting(target_id: String) -> Dictionary:
	var settings := _route_settings_now()
	if not settings.has("rp"):
		return {}
	var route: Dictionary = GameState.routes[int(GameState.route_job["route"])]
	if str(route["to_level"]) == "ship" or str(route["to_body"]) != target_id:
		return {}
	return {"rp_alt_km": float(settings["rp"]), "ra_alt_km": maxf(float(settings["ra"]), float(settings["rp"]) + OrbitControl.EPS)}


## (0.5.29) Is the route planning in the background now (the planner is then not shown)?
func _route_plans_now() -> bool:
	return not GameState.route_job.is_empty() and bool(GameState.route_job.get("planning", false)) and GameState.active_ship == int(GameState.route_job["ship"])


## (0.5.29) The route drives its own ship, also when another one is selected: it selects the ship for a step and gives the selection back.
func _route_restore_selection() -> void:
	if GameState.route_job.is_empty() or not GameState.route_job.has("prev"):
		return
	var back := int(GameState.route_job["prev"])
	GameState.route_job.erase("prev")
	if back != GameState.active_ship:
		GameState.switch_ship(back)


## (0.5.29) Is the ship (not the selected one) still on a launched plan?
func _route_ship_busy(index: int) -> bool:
	var state: Dictionary = (GameState.ships[index] as Dictionary)["state"]
	var other_plan: Dictionary = state["plan"]
	if other_plan.is_empty() or not bool(other_plan.get("committed", false)):
		return false
	var final_t := float(other_plan.get("t_end", other_plan.get("t_arr", 0.0)))
	var follow: Variant = other_plan.get("follow_up", {})
	if follow is Dictionary and not (follow as Dictionary).is_empty():
		final_t = maxf(final_t, float((follow as Dictionary).get("t_arr", 0.0)))
	return time_jd < final_t + 1.0e-6


## "" when the calculated plan can be launched by the route, else why not (the same checks as the Launch button, and no dialogs).
func _route_launch_problem() -> String:
	if str(plan.get("outcome", "ok")) != "ok":
		return str(plan.get("outcome_text", "The default plan does not end well."))
	if str(plan.get("warning", "")) != "":
		return "The default plan has a warning: %s" % str(plan["warning"])
	if bool(plan.get("aero_stale", false)):
		return "The default plan is not aimed at the aerobraking settings."
	if _route_dv_total() > GameState.dv_left_kms() + 0.00001:
		return "Not enough propellant for the default plan (%s km/s needed, %s km/s left)." % [String.num(_route_dv_total(), 2), String.num(GameState.dv_left_kms(), 2)]
	if time_jd >= float(plan["t_dep"]) + LATE_LAUNCH_DAYS:
		return "The launch window of the default plan has passed."
	if GameState.docked_partner(GameState.active_ship) >= 0:
		return "The ship is docked."
	if GameState.ship_locked_by(GameState.active_ship) >= 0:
		return "Another ship is on its way to a rendezvous with this ship."
	return ""


## (0.5.32) Where a leg of the route goes: the destination on the way out (with the mission settings and the cargo) or the start on the way back (the default plan, no cargo yet).
func _route_leg(route: Dictionary, back: bool) -> Dictionary:
	if back:
		var start_body := str(route["from_body"])
		return {"body": start_body, "level": str(route["from_level"]), "id": start_body, "text": str(bodies[start_body]["name"]), "receiver": -1, "settings": {}, "cargo_kg": 0.0, "resource": ""}
	var dest_body := str(route["to_body"])
	var leg := {"body": dest_body, "level": str(route["to_level"]), "id": dest_body, "text": str(bodies[dest_body]["name"]), "receiver": -1,
			"settings": GameState.route_settings(route), "cargo_kg": float(route["kg"]), "resource": str(route["resource"])}
	if str(route["to_level"]) == "ship":
		var receiver := GameState.route_ship_index(route)
		leg["text"] = str(route.get("to_ship", ""))
		leg["receiver"] = receiver
		leg["id"] = "%s%d" % [GameState.SHIP_TARGET_PREFIX, receiver]
	return leg


func _drive_route_job(delta: float) -> void:
	if GameState.route_job.is_empty():
		return
	route_timer -= delta
	if route_timer > 0.0:
		return
	route_timer = 0.4
	var job: Dictionary = GameState.route_job
	var index := int(job["route"])
	if index < 0 or index >= GameState.routes.size():
		GameState.route_job = {}
		return
	var job_ship := int(job["ship"])
	if GameState.active_ship != job_ship:
		if bool(job.get("planning", false)):
			_route_halt("The route stopped: another ship was selected while the course was planned.")
			return
		var other_state: Dictionary = (GameState.ships[job_ship] as Dictionary)["state"]
		if bool(other_state.get("ship_lost", false)):
			_route_halt("The route stopped: the ship is lost.")
			return
		if _route_ship_busy(job_ship):
			job["note"] = "Flying. Run time to go on."
			route_timer = 1.5
			return
		job["prev"] = GameState.active_ship
		GameState.switch_ship(job_ship)
		if GameState.active_ship != job_ship:
			_route_stop("the ship could not be selected.")
			return
	if _plan_thread != null or _dry_thread != null:
		return   # a course is being calculated
	if GameState.ship_lost:
		_route_stop("the ship is lost.")
		return
	var base_route: Dictionary = GameState.routes[index]
	var route: Dictionary = GameState.route_effective(index)   # (0.5.32) with the kg of this trip
	var back := bool(job.get("back", false))   # (0.5.32) on the way back to the start (a route that repeats)
	var leg := _route_leg(route, back)
	var dest_body := str(leg["body"])
	var dest_level := str(leg["level"])
	var resource_id := str(route["resource"])
	var dest_text := str(leg["text"])
	var dest_id := str(leg["id"])   # (0.5.31) what the planner is sent to: the body, or the receiving ship
	var receiver := int(leg["receiver"])
	if dest_level == "ship" and receiver < 0:
		_route_stop("the receiving ship (%s) is not in the game any more." % dest_text)
		return
	# -1. (0.5.32, Jon) The start of a trip: a route that keeps a minimum stock waits until the stock at the destination is below it; the kg of the trip are fixed.
	if not back and not bool(job.get("begun", true)):
		var waiting := GameState.route_wait_text(base_route)
		if waiting != "":
			job["note"] = waiting
			return
		var trip_kg := GameState.route_trip_kg(base_route, job)
		if trip_kg <= 0.0:
			_route_restore_selection()
			GameState.route_job = {}
			GameSave.save()
			message = "Route finished. %s." % GameState.route_progress_text(base_route, job)
			return
		job["trip_kg"] = trip_kg
		job["begun"] = true
		job["note"] = "Starting trip %d." % (int(job.get("trips", 0)) + 1)
		return
	# 0. (0.5.30, Jon) Before anything moves: can the ship do the whole leg (lift-off, transfer, landing)? (0.5.32) If it can with a full tank, it is refuelled first.
	if not bool(job.get("checked", true)):
		_route_dry_run(job, route, leg)
		return
	# 0b. (0.5.32, Jon) Refuel: the place has the propellant and the full ship can do the leg.
	if bool(job.get("refuel", false)):
		var fill_problem := GameState.refuel_problem()
		if fill_problem != "":
			_route_stop("the ship cannot be refuelled: %s." % fill_problem)
			return
		var fill_text := GameState.load_propellant(GameState.ship_fuel_capacity_kg - GameState._tank_level())
		job["refuel"] = false
		job["moved"] = true
		if GameState._tank_level() < GameState.ship_fuel_capacity_kg - 0.5:
			_route_stop("the ship could not be refuelled. %s" % fill_text)
			return
		message = fill_text
		job["note"] = "Refuelled."
		return
	# 1. Load at the start.
	if not back and not bool(job["loaded"]):
		var step := GameState.route_step(route)
		if str(step["kind"]) == "load":
			var before := GameState._tank_level() if resource_id == "propellant" else GameState.stock_of(resource_id)
			var text := GameState.run_route_step(index)
			var after := GameState._tank_level() if resource_id == "propellant" else GameState.stock_of(resource_id)
			var tank_full := resource_id == "propellant" and GameState._tank_level() >= GameState.ship_fuel_capacity_kg - 0.5   # (0.5.31) a full tank is loaded already
			if after <= before + 0.001 and not tank_full:
				_route_stop("nothing could be loaded. %s" % text)
				return
			message = text
			job["moved"] = true
		elif str(step["kind"]) != "none":
			_route_stop("the ship is not at the start of the route.")
			return
		job["loaded"] = true
		job["note"] = "Loaded."
		return
	# 1b. (0.5.32) On the way back from a ship in orbit: undock first (the ship is then at the start when it is in orbit round the same body).
	if back and not GameState.docked_direct(GameState.active_ship).is_empty():
		GameState.undock(GameState.active_ship)
		job["note"] = "Undocked."
		return
	# 2. At the end: unload. (0.5.32) At the start again after the way back: the next trip begins.
	var at_end: bool
	if dest_level == "ship" and not back:
		at_end = str(GameState.route_step(route)["kind"]) == "hand_over"
	else:
		at_end = GameState._ship_at_place(dest_body, dest_level)
	if at_end and back:
		job["back"] = false
		job["begun"] = false
		job["checked"] = false
		job["dry"] = ""
		job["loaded"] = false
		job["refuel"] = false
		job["planning"] = false
		job["tries"] = 0
		job["note"] = "Back at the start."
		GameSave.save()
		return
	if at_end:
		var end_step := GameState.route_step(route)
		if str(end_step["kind"]) != "unload" and str(end_step["kind"]) != "hand_over":
			_route_stop("nothing to unload here (%s)." % str(end_step["text"]))
			return
		var carried_before := GameState._tank_level() if resource_id == "propellant" else GameState.stock_of(resource_id)
		var result := GameState.run_route_step(index)
		var carried_after := GameState._tank_level() if resource_id == "propellant" else GameState.stock_of(resource_id)
		var delivered := maxf(carried_before - carried_after, 0.0)
		job["trips"] = int(job.get("trips", 0)) + 1
		job["kg_done"] = float(job.get("kg_done", 0.0)) + delivered
		job["moved"] = true
		if GameState.route_repeat_mode(base_route) != "once" and delivered <= 0.001:
			_route_stop("nothing was delivered. %s" % result)
			return
		if GameState.route_repeat_again(base_route, job):
			job["back"] = true
			job["checked"] = false
			job["dry"] = ""
			job["refuel"] = false
			job["planning"] = false
			job["tries"] = 0
			job["note"] = "Delivered %s kg. Going back to the start." % GameState.thousands(delivered)
			message = "Trip %d done. %s" % [int(job["trips"]), result]
			GameSave.save()
			return
		_route_restore_selection()
		var progress := GameState.route_progress_text(base_route, job)
		GameState.route_job = {}
		GameSave.save()
		message = "Route finished. %s%s" % [result, (" %s." % progress) if progress != "" else ""]
		return
	# 3. Landed somewhere else: lift off. (0.5.32, B-122) Before that: a ship that receives the goods has to be a possible target, or the ship would lift off for nothing.
	var flying := GameState.ship_in_transit() or not GameState.saved_plan.is_empty() or (not plan.is_empty() and bool(plan["committed"]))
	if dest_level == "ship" and not back and not flying:
		var target_problem := GameState.ship_target_problem(receiver, dest_body)
		if target_problem != "":
			_route_stop("%s %s." % [dest_text, target_problem])
			return
	if GameState.landed_on != "":
		var lift_problem := GameState.lift_off_problem()
		if lift_problem != "":
			_route_stop(lift_problem)
			return
		message = GameState.lift_off()
		job["moved"] = true
		job["note"] = "Lifted off."
		return
	# 4. In flight or in a mission: wait (the player runs time).
	if flying:
		job["note"] = "Flying to %s. Run time to go on." % dest_text
		return
	# 5. In orbit at the destination body: land (the end is on the ground).
	if dest_level == "ground" and GameState.landing_target() == dest_body:   # (0.5.29) not when the ship is inside the sphere of Phobos or Deimos: it would land there
		var land_problem := GameState.landing_problem()
		if land_problem != "":
			_route_stop(land_problem)
			return
		message = GameState.land() + GameState.replace_heat_shield()   # (0.5.32, Jon) a new heat shield at every landing of a route run
		job["moved"] = true
		job["note"] = "Landed."
		return
	# 6. In orbit elsewhere: plan the default transfer and launch it.
	if route_draft.is_empty() and plan.is_empty():
		if bool(job.get("planning", false)):
			_route_stop("the course to %s was closed or could not be planned. %s" % [dest_text, message])
			return
		if picker_origin != _picker_key():
			return   # the list of destinations is filled in the next frame
		var at := destination_ids.find(dest_id)
		if at < 0 and dest_level == "ship":
			_fill_destinations(dest_id)   # (0.5.31) the ships that can be targets are offered once the targets are brought up to date
			at = destination_ids.find(dest_id)
		if at < 0:
			var not_offered := GameState.ship_target_problem(receiver, dest_body) if dest_level == "ship" else ""
			if not_offered != "":
				_route_stop("%s %s." % [dest_text, not_offered])
			else:
				_route_stop("%s is not offered as a destination from here." % dest_text)
			return
		if GameState.docked_partner(GameState.active_ship) >= 0:
			_route_stop("the ship is docked.")
			return
		target_picker.selected = at
		_on_target_changed()
		GameState.target_orbits.erase(dest_id)   # the default orbit of the destination (the orbit of the route settings is put in by _open_route_draft)
		job["planning"] = true
		job["tries"] = 0
		job["note"] = "Planning the course to %s." % dest_text
		_open_route_draft()
		return
	if plan.is_empty():
		job["tries"] = int(job.get("tries", 0)) + 1
		if message != "":
			_route_stop("no course to %s: %s" % [dest_text, message])   # the planner said why
			return
		if int(job["tries"]) == 1:
			_on_calculate()   # the planner did not calculate by itself
			return
		_route_stop("no course to %s could be calculated. %s" % [dest_text, message])
		return
	if bool(plan["committed"]):
		return
	var problem := _route_launch_problem()
	if problem != "":
		_route_stop(problem)
		return
	_do_launch()
	if plan.is_empty() or not bool(plan["committed"]):
		_route_stop("the launch did not happen.")
		return
	job["planning"] = false
	job["moved"] = true
	_route_restore_selection()
	job["note"] = "Launched to %s." % dest_text
	message = "Route: the %s to %s is launched. Run time to fly it; the route goes on when the ship arrives." % ["course of the mission settings" if not (leg["settings"] as Dictionary).is_empty() else "default plan", dest_text]
	GameSave.save()


## ---------------------------------------------------------------- (0.5.30, Jon) the dry run of a route
var _dry_thread: Thread = null
var _dry_state: Dictionary = {}
var _dry_result: Dictionary = {}


## The orbit the ship starts from: the one it is on, or (landed) the one it reaches by lifting off. {} when there is none.
func _dry_origin() -> Dictionary:
	if GameState.landed_on != "":
		var body_id := GameState.landed_on
		if body_id != GameState.ship_body():   # a small moon: the ship takes over the orbit of the moon round its planet
			var moon_segment: Dictionary = Kepler.segment_at(bodies[body_id]["orbit_segments"], time_jd)
			var segment := {}
			for key: String in ["epoch_jd", "semi_major_axis_km", "eccentricity", "longitude_of_ascending_node_deg", "argument_of_periapsis_deg", "mean_anomaly_deg", "mean_motion_deg_per_day"]:
				segment[key] = moon_segment[key]
			return {"parent": GameState.ship_body(), "segment": segment}
		var leg: Dictionary = GameState._orbit_leg_now(body_id)
		return {"parent": body_id, "segment": leg["segment"]}
	var parked := GameState.parked_leg()
	if parked.is_empty():
		return {}
	return {"parent": str(parked["parent"]), "segment": parked["segment"]}


## (0.5.32) "The route did not start" while nothing has moved, "The route stopped" later in a run.
func _route_dry_prefix(job: Dictionary) -> String:
	return "The route stopped: " if bool(job.get("moved", false)) else "The route did not start: "


func _route_dry_run(job: Dictionary, _route: Dictionary, leg: Dictionary) -> void:
	var phase := str(job.get("dry", ""))
	if phase == "running" and _dry_result.is_empty():
		job["dry"] = ""   # (a game that was saved and loaded during the calculation: it starts again)
		phase = ""
	if phase == "":
		var origin := _dry_origin()
		if origin.is_empty():
			_route_stop("the ship has no orbit to start from.", _route_dry_prefix(job))
			return
		var dest_body := str(leg["body"])
		# after a lift-off from Phobos or Deimos (or in an orbit that belongs to one) the ship goes to the default orbit of the planet: that needs a plan
		var moon_context := (GameState.landed_on != "" and GameState.landed_on != GameState.ship_body()) \
				or (GameState.landed_on == "" and GameState.ship_context_id != "" and GameState.ship_context_id != str(origin["parent"]))
		var settings: Dictionary = leg["settings"]   # (0.5.31) the mission settings of the route (none on the way back)
		var to_ship: bool = str(leg["level"]) == "ship"
		var dest_id := str(leg["id"])
		if to_ship:
			# (0.5.32, B-122) the same rule as the planner's list of targets, with the reason (a ship on a mission is no target)
			var target_problem := GameState.ship_target_problem(int(leg["receiver"]), dest_body)
			if target_problem != "" or not GameState.bodies.has(dest_id):
				_route_stop("%s %s." % [str(leg["text"]), target_problem if target_problem != "" else "cannot be a target for a rendezvous"], _route_dry_prefix(job))
				return
		var target_orbit := {}
		if not to_ship and settings.has("rp"):
			target_orbit = FlightPlanner.default_target_orbit(dest_body)
			target_orbit["rp_alt_km"] = float(settings["rp"])
			target_orbit["ra_alt_km"] = maxf(float(settings["ra"]), float(settings["rp"]) + OrbitControl.EPS)
		elif moon_context and str(origin["parent"]) == dest_body:
			target_orbit = FlightPlanner.default_target_orbit(dest_body)
		if str(origin["parent"]) == dest_body and not to_ship and (target_orbit.is_empty() or not moon_context):
			_dry_result = {"dv_departure": 0.0, "dv_arrival": 0.0, "no_transfer": true}   # the same body: no transfer
			job["dry"] = "running"
			return
		job["dry"] = "running"
		job["note"] = "Checking the course to %s." % str(leg["text"])
		var parent := str(origin["parent"])
		var segment: Dictionary = origin["segment"]
		FlightPlanner.rescue_mode = false
		FlightPlanner.flyby_mode = false
		AeroBraking.request = {"mode": "off"} if str(settings.get("aero", "auto")) == "off" else {"mode": "auto"}
		PlanOptions.slider = float(settings.get("slider", -1.0))
		PlanOptions.last = {}
		var work := func() -> Dictionary:
			var make := func(start: float, _fixed: float, _quick: bool) -> Dictionary:
				return FlightPlanner.plan_from_parking(parent, segment, dest_id, start, target_orbit)
			return _plan_with_delay(make)
		if _plan_in_thread({"parent": parent}, dest_id):
			Trajectory.warm_caches()
			var state := {"done": false}
			TransferSolver.cancel_requested = false
			var runner := func() -> Variant:
				var outcome: Variant = work.call()
				state["done"] = true
				return outcome
			var thread := Thread.new()
			if thread.start(runner) == OK:
				_dry_thread = thread
				_dry_state = state
				paused = true
				GameState.planning_busy = true
				_calc_overlay = CalcOverlay.new()
				add_child(_calc_overlay)
				return
		_dry_result = work.call()
		AeroBraking.request = {"mode": "auto"}
		return
	# phase "running" with a result: judge it
	var result := _dry_result
	_dry_result = {}
	job["dry"] = "done"
	var problem := _route_dry_problem(leg, result, job)
	if problem != "":
		_route_stop(problem, _route_dry_prefix(job))
		return
	job["checked"] = true
	job["note"] = "The ship can do the leg." if not bool(job.get("refuel", false)) else "The ship can do the leg when it is refuelled."


func _poll_dry_thread() -> void:
	if _dry_thread == null or not bool(_dry_state.get("done", false)):
		return
	var outcome: Variant = _dry_thread.wait_to_finish()
	_dry_thread = null
	_dry_state = {}
	GameState.planning_busy = false
	if is_instance_valid(_calc_overlay):
		_calc_overlay.queue_free()
	_calc_overlay = null
	AeroBraking.request = {"mode": "auto"}
	_dry_result = (outcome as Dictionary) if outcome is Dictionary else {"error": "The course calculation failed (see the Godot output)."}


## "" when the ship can do the whole leg, else why not. `result` is the plan of the transfer (or says that there is none).
## (0.5.32, Jon) A ship that cannot do it with the fuel it has, but can with a full tank, is refuelled where it is (job["refuel"]): if the place has the propellant (else the run stops).
func _route_dry_problem(leg: Dictionary, result: Dictionary, job: Dictionary) -> String:
	var dest_body := str(leg["body"])
	var dest_name := str(leg["text"])
	if result.has("error"):
		return "no course to %s: %s" % [dest_name, str(result["error"])]
	if str(result.get("outcome", "ok")) != "ok":
		return str(result.get("outcome_text", "the course to %s does not end well." % dest_name))
	if str(result.get("warning", "")) != "":
		return "the course to %s has a warning: %s" % [dest_name, str(result["warning"])]
	var cargo_kg := float(leg["cargo_kg"])
	var hauls_propellant := str(leg["resource"]) == "propellant"
	var dv_lift := 0.0
	if GameState.landed_on != "":
		dv_lift = GameState.liftoff_dv_kms(GameState.landed_on)
		var kg := cargo_kg if not hauls_propellant else 0.0
		var twr := ShipCalc.liftoff_twr(GameState.ship_thrust_kn, GameState.ship_total_mass_kg() + kg, GameState.surface_gravity_ms2(GameState.landed_on))
		if twr < ShipCalc.LIFTOFF_MIN_TWR:
			return "too little thrust to lift off from %s (thrust-to-weight %s, %s needed)." % [str(bodies[GameState.landed_on]["name"]), String.num(twr, 2), String.num(ShipCalc.LIFTOFF_MIN_TWR, 2)]
	var dv_transfer := float(result.get("dv_departure", 0.0)) + float(result.get("dv_arrival", 0.0))
	var follow: Dictionary = result.get("follow_up", {})
	if not follow.is_empty():
		dv_transfer += float(follow["dv_departure"]) + float(follow["dv_arrival"])
	var dv_landing := 0.0
	if str(leg["level"]) == "ground":
		var check := GameState.landing_check(dest_body, GameState.aids_of_design(GameState.ship_design), GameState.ship_thrust_kn, GameState.ship_total_mass_kg(), GameState.ship_total_mass_kg())
		if not bool(check["can"]) and not bool(check["free"]):
			return "too little thrust to land on %s (thrust-to-weight %s, %s needed)." % [dest_name, String.num(float(check["twr_ship"]), 2), String.num(float(check["twr"]), 2)]
		dv_landing = 0.0 if bool(check["free"]) else float(check["dv_kms"])
	var needed := (dv_lift + dv_transfer + dv_landing) * ROUTE_DRY_MARGIN
	# the ship with the cargo of the leg on board (propellant that is hauled is counted as fuel, up to the tank)
	var dry_mass := GameState.dry_mass_kg()
	var fuel := GameState._tank_level()
	if hauls_propellant:
		fuel = minf(GameState.ship_fuel_capacity_kg, fuel + cargo_kg)
	else:
		dry_mass += cargo_kg
	var available := GameState.ship_ve_ms * log((dry_mass + fuel) / dry_mass) / 1000.0
	if needed <= available + 0.00001:
		return ""
	var available_full := GameState.ship_ve_ms * log((dry_mass + GameState.ship_fuel_capacity_kg) / dry_mass) / 1000.0
	var numbers := "lift-off %s + transfer %s + landing %s km/s, %s km/s with the %s%% margin" % [
			String.num(dv_lift, 2), String.num(dv_transfer, 2), String.num(dv_landing, 2), String.num(needed, 2), String.num((ROUTE_DRY_MARGIN - 1.0) * 100.0, 0)]
	if needed > available_full + 0.00001:
		return "the ship cannot do the whole leg to %s: %s, but even with a full tank the ship has only %s km/s with the cargo on board." % [dest_name, numbers, String.num(available_full, 2)]
	var fill_problem := GameState.refuel_problem()
	if fill_problem != "":
		return "the ship has to be refuelled for the leg to %s (%s, the tank gives %s km/s), but %s." % [dest_name, numbers, String.num(available, 2), fill_problem]
	job["refuel"] = true
	return ""


func _on_launch() -> void:
	_confirm_then(_do_launch)


func _confirm_then(action: Callable) -> void:
	if plan.is_empty():
		return
	if not bool(plan["committed"]) and bool(plan.get("aero_stale", false)):
		message = "The aerobraking settings are newer than the course: press Calculate Route first."
		return
	if plan["committed"] or str(plan.get("outcome", "ok")) == "ok":
		action.call()
		return
	for connection in launch_dialog.confirmed.get_connections():
		launch_dialog.confirmed.disconnect(connection["callable"])
	launch_dialog.dialog_text = "%s\n\nLaunch anyway?" % str(plan["outcome_text"])
	launch_dialog.confirmed.connect(action)
	# Size the popup to the window: wrapped text, never wider than the screen.
	var window_size := get_viewport().get_visible_rect().size
	var width := int(minf(520.0, window_size.x - 40.0))
	launch_dialog.min_size = Vector2i(width, 0)
	launch_dialog.size = Vector2i(width, 0)
	launch_dialog.popup_centered(Vector2i(width, 0))


## Stops a launch before the departure burn. The plan stays as it is, the launch cost is refunded, and the
## planner controls come back, so the player can change what they want and launch again. For a course change
## the ship goes back to the plan it was following.
func _on_abort() -> void:
	if plan.is_empty() or not plan["committed"] or plan["departure_done"]:
		return
	plan["committed"] = false
	paused = true
	warp_index = 0
	if plan.get("midflight", false):
		legs = plan["legs_before"]
		GameState.saved_plan = plan["replaces"]
	elif plan.has("replaces"):   # (a new plan launched in the middle of a running plan: the old one comes back, the launch cost too)
		legs = plan["legs_before"]
		GameState.saved_plan = plan["replaces"]
	else:
		legs = [legs[0]]
	_sync_aero()
	_sync_orbit_control()
	message = "Launch aborted. The plan is unchanged: change what you like and press Launch again."


## Aborts the running mission after its departure burn (0.2.24): the ship stays on its orbit or course. An open draft of a course
## change is dropped first.
## (0.3.82) The text of the abort dialog: in a burn (or while turning for it) the abort acts at once.
func _abort_dialog_text() -> String:
	if not GameState._burn_window_now().is_empty():
		return "The burn stops where it is (if the ship is only turning for it, nothing is burnt). The propellant used so far stays used; the rest of the plan is cancelled. The ship flies on in free fall from the state it has now. You can plan a new course afterwards."
	for window: Dictionary in GameState.manoeuvre_windows():
		if bool(window.get("is_pass", false)) and GameState.time_jd >= float(window["t0"]) - float(window["lead"]) and GameState.time_jd <= float(window["t1"]):
			# (0.3.88) the abort in an aerobraking pass: the pass cannot be left halfway, so it is flown to its end
			return "The ship is in (or turning for) an aerobraking pass, and that pass is flown to its end. The plan after it is flown as planned up to its next burn; that burn and the ones after it are cancelled and cost no propellant; from there the ship flies on in free fall. You can plan a new course afterwards."
	return "The ship flies the plan as planned (also the aerobraking passes) up to its next burn. That burn and the ones after it are cancelled and cost no propellant; from there the ship flies on in free fall. You can plan a new course afterwards."


func _do_abort_mission() -> void:
	if not GameState.can_abort_mission():
		paused = abort_was_paused   # (0.3.86)
		return
	if not GameState.saved_plan.is_empty():
		_drop_draft(false)
	GameState.abort_mission()
	paused = true
	warp_index = 0
	_sync_orbit_control()


func _do_launch() -> void:
	if plan.is_empty():
		return
	var docked_to := GameState.docked_partner(GameState.active_ship)   # (0.4.12) a docked ship has to undock before it manoeuvres
	if docked_to >= 0:
		lock_undock = true
		lock_dialog.title = "Ship is docked"
		lock_dialog.dialog_text = "%s is docked with %s. Undock before planning a manoeuvre." % [GameState.ship_name, GameState.docked_names(GameState.active_ship)]
		lock_dialog.ok_button_text = "Undock and launch"
		_popup_lock_dialog()
		return
	var locking_ship := GameState.ship_locked_by(GameState.active_ship)   # (0.4.7) another ship is on its way to a rendezvous with this one
	if locking_ship >= 0:
		lock_undock = false
		lock_ship = locking_ship
		var incoming_name := GameState.ship_name_at(locking_ship)
		lock_dialog.title = "Awaiting rendezvous"
		lock_dialog.dialog_text = "Awaiting rendezvous with %s." % incoming_name
		lock_dialog.ok_button_text = "Go to %s" % incoming_name
		_popup_lock_dialog()
		return
	var transfer_leg := GameState.transfer_leg_for_plan(plan, GameState.parked_leg())
	GameState.set_morph_times(plan, transfer_leg)
	plan["committed"] = true
	GameState.abort_pending_t = -1.0   # (0.3.37: a new launch replaces an abort that was waiting for its burn)
	plan["t_zero"] = _mission_zero()   # (the mission time counts from the departure of the first plan, kept in a course change)
	if plan.get("midflight", false):
		# A course change: the flight so far stays, the old plan's later legs are replaced. No launch cost.
		plan["legs_before"] = legs.duplicate()
		plan["replaces"] = GameState.saved_plan
		GameState.saved_plan = {}
		var kept: Array = []
		for leg in legs:
			if float(leg["t_start"]) < float(plan["t_dep"]):
				kept.append(leg)
		legs = kept
		legs.append(transfer_leg)
	else:
		if not GameState.saved_plan.is_empty():
			# (0.2.25) A new plan from an orbit in the middle of a running plan: that plan and its later legs are replaced
			# (kept for "Abort launch", which brings them back).
			plan["legs_before"] = legs.duplicate()
			plan["replaces"] = GameState.saved_plan
			GameState.saved_plan = {}
			var parked_now := GameState.parked_leg()
			legs = [parked_now if not parked_now.is_empty() else legs[0], transfer_leg]
		else:
			legs = [legs[0], transfer_leg]
	legs.append_array(plan.get("mid_legs", []))   # (0.3.4: the later legs of a flight planned by the new solver)
	legs.append_array(plan["capture_legs"])


## Launches (commits the plan) if that has not happened yet, jumps to just before the departure burn
## and resumes time in real time.
func _on_skip() -> void:
	if plan.is_empty():
		return
	if not plan["committed"]:
		_confirm_then(func() -> void:
			_do_launch()
			_skip_to_departure())
		return
	_skip_to_departure()


## The time the skip to the departure stops at: a little before the burn, and never past the start of the ship's turn for the first burn.
func _skip_target_jd() -> float:
	var target_jd := float(plan["t_dep"]) - GameState.half_turn_days() - SKIP_MARGINS * GameState.BURN_MARGIN_S / 86400.0
	for window: Dictionary in GameState.manoeuvre_windows():
		if float(window["t1"]) > time_jd:
			target_jd = minf(target_jd, float(window["t0"]) - float(window["lead"]) - GameState.BURN_MARGIN_S / 86400.0)
			break
	return target_jd


func _skip_to_departure() -> void:
	var target_jd := _skip_target_jd()
	time_jd = maxf(time_jd, target_jd)
	paused = false
	warp_index = 0


func _on_refuel() -> void:
	var amount := GameState.refuel()
	message = "Refuelled %s %s." % [GameState.thousands(UnitFormat.mass_kg(amount)), UnitFormat.mass_kg_unit()] if amount > 0.0 else "Nothing to refuel."


## Copies the plan's aerobraking settings to the controls.
func _sync_aero() -> void:
	if _flyby_active():
		_sync_flyby_aero()   # (0.3.90)
		return
	syncing_aero = true
	var unavailable := _aero_unavailable_open()
	aero_check.disabled = unavailable   # (0.3.42) the words "Aerobrake" and "Auto" are greyed out where aerobraking does not apply
	aero_auto_button.disabled = unavailable
	var aero: Dictionary = plan.get("aero", {})
	if unavailable:
		aero_check.set_pressed_no_signal(false)
		passes_edit.editable = false
		altitude_slider.editable = false
		altitude_spin.editable = false
		altitude_minus.disabled = true
		altitude_plus.disabled = true
		passes_label.modulate = Color(1, 1, 1, 0.4)
		altitude_label.modulate = passes_label.modulate
	elif _draft_aero_open():
		# (0.3.22) Before the first calculation: the controls hold the settings Calculate Route will use (nothing set = the planner decides).
		var draft := _draft_aero()
		var atmosphere: Dictionary = bodies[str(route_draft["target_id"])]["atmosphere"]
		var h_min := float(atmosphere["min_periapsis_altitude_km"])
		var h_max := AeroBraking.interface_altitude_km(atmosphere) - 1.0
		var h := clampf(float(draft["h_km"]) if float(draft["h_km"]) >= 0.0 else h_min, h_min, h_max)
		aero_check.set_pressed_no_signal(str(draft["mode"]) in ["manual", "force_auto"])
		passes_edit.text = str(int(draft["n"]))
		altitude_slider.min_value = 0.0   # (0.3.43) the slider always runs from 0 to the limit of the atmosphere
		altitude_slider.max_value = h_max
		altitude_slider.set_value_no_signal(h)
		altitude_committed = altitude_slider.value
		altitude_spin.min_value = h_min * UnitFormat.length_factor()
		altitude_spin.max_value = h_max * UnitFormat.length_factor()
		altitude_spin.set_value_no_signal(h * UnitFormat.length_factor())
		passes_edit.editable = true
		altitude_slider.editable = true
		altitude_spin.editable = true
		altitude_minus.disabled = false
		altitude_plus.disabled = false
		passes_label.modulate = Color(1, 1, 1, 1)
		altitude_label.modulate = passes_label.modulate
	elif aero.get("available", false):
		var enabled: bool = aero["enabled"]
		aero_check.set_pressed_no_signal(enabled)
		passes_edit.text = str(int(aero["n"]))
		altitude_slider.min_value = 0.0   # (0.3.43) the slider always runs from 0 to the limit of the atmosphere
		altitude_slider.max_value = float(aero["h_max_km"])
		altitude_slider.set_value_no_signal(float(aero["h_km"]))
		altitude_committed = altitude_slider.value
		altitude_spin.min_value = float(aero["h_min_km"]) * UnitFormat.length_factor()
		altitude_spin.max_value = float(aero["h_max_km"]) * UnitFormat.length_factor()
		altitude_spin.set_value_no_signal(float(aero["h_km"]) * UnitFormat.length_factor())
		# Without aerobraking the passes and the altitude do not apply: grey them out.
		passes_edit.editable = enabled
		altitude_slider.editable = enabled
		altitude_spin.editable = enabled
		altitude_minus.disabled = not enabled
		altitude_plus.disabled = not enabled
		passes_label.modulate = Color(1, 1, 1, 1.0 if enabled else 0.4)
		altitude_label.modulate = passes_label.modulate
	syncing_aero = false


## (0.3.79) A slider for one of the limits of the aerobraking planner (percent). The label follows the slider; the route is worked out again when
## the slider is let go.
func _make_limit_slider(start: float, lowest: float) -> HSlider:
	var slider := HSlider.new()
	slider.scrollable = false
	slider.min_value = lowest
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = start
	slider.custom_minimum_size = Vector2(60, 40)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.drag_started.connect(func() -> void: limits_dragging = true)
	slider.drag_ended.connect(func(_changed: bool) -> void:
		limits_dragging = false
		if absf(shield_limit_slider.value - AeroBraking.min_shield_after * 100.0) < 0.5 and absf(health_limit_slider.value - AeroBraking.min_health_after * 100.0) < 0.5:
			_update_limit_labels()
			return   # (0.3.103) the limits are the ones the planner has: no new calculation
		_apply_limits())
	slider.value_changed.connect(func(_value: float) -> void:
		_update_limit_labels()
		if not limits_dragging and not syncing_aero:
			_apply_limits())
	return slider


func _update_limit_labels() -> void:
	shield_limit_label.text = "%.0f%%" % shield_limit_slider.value
	health_limit_label.text = "%.0f%%" % health_limit_slider.value


## (0.3.79) The sliders show the limits the planner has now.
func _sync_limits() -> void:
	syncing_aero = true
	shield_limit_slider.set_value_no_signal(AeroBraking.min_shield_after * 100.0)
	health_limit_slider.set_value_no_signal(AeroBraking.min_health_after * 100.0)
	_update_limit_labels()
	syncing_aero = false


## (0.3.79) A limit slider was let go: the limits count for the next calculation, and a route that is calculated is worked out again with the planner's
## suggestion under them (aerobraking that is switched off stays a suggestion that is used only if it is cheaper).
func _apply_limits() -> void:
	var shield := shield_limit_slider.value / 100.0
	var health := health_limit_slider.value / 100.0
	if is_equal_approx(shield, AeroBraking.min_shield_after) and is_equal_approx(health, AeroBraking.min_health_after):
		return
	if _plan_thread != null:
		_sync_limits()   # (a calculation is running: it keeps the limits it started with)
		message = "A route is being calculated: change the limits when it is done."
		return
	AeroBraking.min_shield_after = shield
	AeroBraking.min_health_after = health
	if _draft_aero_open() or plan.is_empty() or bool(plan["committed"]):
		return   # (used by Calculate Route)
	if _new_plan_open():
		_replan_with_aero("force_auto" if aero_check.button_pressed else "auto", _passes_value(), -1.0)
	else:
		message = "The limits count the next time the route is calculated: press Calculate Route."


func _nudge_altitude(delta_km: float) -> void:
	_apply_aero(aero_check.button_pressed, _passes_value(), altitude_spin.value / UnitFormat.length_factor() + delta_km, true)


## (0.3.21) The number of passes in the text box (1 to AeroBraking.MAX_PASSES; anything that is not a number counts as 1).
func _passes_value() -> int:
	var text := passes_edit.text.strip_edges()
	return clampi(int(text) if text.is_valid_int() else 1, 1, AeroBraking.MAX_PASSES)


## (0.3.22) The number of passes the plan (or the draft) has now: what the text box is compared with when it loses the focus.
func _passes_shown() -> int:
	if not plan.is_empty() and plan.get("aero", {}).has("n"):
		return int(plan["aero"]["n"])
	return int(_draft_aero().get("n", 1))


## (0.3.41) A calculated, not yet launched new orbit round the body the ship is at, a body with an atmosphere and a ship with a heat shield, where
## aerobraking cannot apply (a higher or equal orbit): the aerobraking controls stay on the screen, switched off and greyed out.
func _aero_unavailable_open() -> bool:
	if plan.is_empty():
		# (0.3.43) Before the first calculation: a quick check of the orbit the planner starts with (no calculation).
		if route_draft.is_empty() or str(route_draft.get("target_id", "")) != GameState.ship_body():
			return false
		var parked := GameState.parked_leg()
		var target_id := str(route_draft["target_id"])
		if parked.is_empty() or not (bodies[target_id].get("atmosphere") is Dictionary):
			return false
		return not FlightPlanner.parked_aero_possible(target_id, parked["segment"], route_draft["orbit"])
	if bool(plan["committed"]) or bool(plan.get("aero", {}).get("available", false)):
		return false
	if not bool(plan.get("orbit_change", false)):
		return false
	return str(plan.get("target_id", "")) == GameState.ship_body() and bodies[str(plan["target_id"])].get("atmosphere") is Dictionary


## (0.3.22) The planner is open but the route is not calculated yet and the destination has an atmosphere (and the ship a heat shield):
## the aerobraking controls are shown from the start; what is set there is used by Calculate Route (route_draft["aero"]).
func _draft_aero_open() -> bool:
	if not plan.is_empty() or route_draft.is_empty():
		return false
	return bodies[str(route_draft["target_id"])].get("atmosphere") is Dictionary


func _draft_aero() -> Dictionary:
	# (0.3.23) by default aerobraking is on (the planner's suggestion); (0.3.40) not for a new orbit at the body the ship is at
	var here: bool = not route_draft.is_empty() and str(route_draft.get("target_id", "")) == GameState.ship_body()
	var default_mode := "force_auto"
	if GameState.ship_shield_cm <= 0.0:
		default_mode = "off"   # (0.3.42) a ship without a heat shield: aerobraking is off until the player switches it on (and is warned)
	elif here:
		default_mode = "auto"
	return route_draft.get("aero", {"mode": default_mode, "n": 1, "h_km": -1.0})


func _set_draft_aero(mode: String, passes: int, altitude_km: float) -> void:
	if route_draft.is_empty():
		return
	route_draft["aero"] = {"mode": mode, "n": passes, "h_km": altitude_km}
	_sync_aero()


## (0.3.22) The aerobraking request of the draft, for Calculate Route.
func _draft_request() -> Dictionary:
	if str(_route_settings_now().get("aero", "auto")) == "off":
		return {"mode": "off"}   # (0.5.31) an automatic route with aerobraking switched off in its mission settings
	var draft := _draft_aero()
	var mode := str(draft["mode"])
	if mode == "manual":
		return {"mode": "manual", "n": int(draft["n"]), "h_km": float(draft["h_km"])}
	return {"mode": mode}


## (0.3.21) True if the plan on the screen is one of the new solver that can still be changed: its aerobraking settings change the
## arrival (the periapsis is aimed at the passes), so a change calculates the route again.
func _new_plan_open() -> bool:
	return not plan.is_empty() and not bool(plan["committed"]) and bool(plan.get("new_solver", false)) and bool(plan.get("aero", {}).get("available", false))


## (0.3.21) Calculates the route again with other aerobraking settings: mode "off", "force_auto" (the planner's suggestion), "manual"
## (passes and altitude; an altitude below zero is found for the passes). The same as pressing Calculate Route.
func _replan_with_aero(mode: String, passes: int, altitude_km: float) -> void:
	if _plan_thread != null:
		return
	AeroBraking.request = {"mode": mode, "n": passes, "h_km": altitude_km}
	_make_plan(false)


func _apply_aero(enabled: bool, passes: int, altitude_km: float, recenter := false) -> void:
	if _flyby_active():
		_flyby_set_altitude(altitude_km)   # (0.3.90) in a fly-by the aerobraking altitude is the periapsis
		return
	if _draft_aero_open():
		_set_draft_aero("manual", passes, altitude_km)   # (0.3.22) an altitude set before the first calculation
		return
	if plan.is_empty() or plan["committed"]:
		return
	if _aero_unavailable_open():
		_sync_aero()
		return
	AeroBraking.reserve_kms = float(plan.get("via_reserve_kms", 0.0))
	AeroBraking.apply(plan, enabled, passes, clampf(altitude_km, float(plan["aero"]["h_min_km"]), float(plan["aero"]["h_max_km"])), recenter)
	AeroBraking.reserve_kms = 0.0
	if bool(plan.get("new_solver", false)):
		# (0.3.22) Only the aerobraking numbers are worked out here (fast); the course itself is aimed at the periapsis of the passes when
		# Calculate Route is pressed. Until then the plan is stale and cannot be launched.
		var aero: Dictionary = plan["aero"]
		var stale: bool = bool(aero["enabled"]) and (not plan.has("aero_aimed_h") or absf(float(aero["h_km"]) - float(plan["aero_aimed_h"])) > 0.02)
		plan["aero_stale"] = stale
		if stale:
			message = "The course is not aimed at this periapsis yet: press Calculate Route. The aerobraking numbers below are already updated."
	FlightPlanner.update_follow_up(plan)   # (stage 2 of a route via a planet starts from the orbit this leaves the ship in)
	_sync_aero()


## A new number of passes: find the periapsis altitude that gives the target orbit with that many passes.
func _on_passes_changed() -> void:
	if _flyby_active():
		return   # (0.3.90) a fly-by is one pass
	var n := _passes_value()
	if _draft_aero_open():
		_set_draft_aero("manual", n, -1.0)   # (0.3.22) the altitude for n passes is found when the route is calculated
		return
	if plan.is_empty() or plan["committed"] or not plan["aero"]["available"]:
		return
	var h := AeroBraking.find_altitude(plan["aero"]["ctx"], n, AeroBraking.SEARCH_DT)
	if h < 0.0:
		message = "%d passes cannot slow the ship enough, even at the lowest periapsis." % n
		h = float(plan["aero"]["h_min_km"])
	_apply_aero(true, n, h, true)


## Back to the planner's suggestion.
func _on_aero_auto() -> void:
	if _flyby_active():
		return   # (0.3.90)
	if _draft_aero_open():
		_set_draft_aero("auto", _passes_value(), -1.0)   # (0.3.22) the same as Calculate Route with nothing set by hand
		_on_calculate()
		return
	if plan.is_empty() or plan["committed"] or not plan["aero"]["available"]:
		return
	if _new_plan_open():
		_replan_with_aero("auto", _passes_value(), -1.0)   # (0.3.21) works out the route again with the planner's suggestion, used only if it is cheaper than the burn
		return
	var suggestion := AeroBraking.suggest(plan["aero"]["ctx"], not bool(plan.get("orbit_change", false)))
	if suggestion.is_empty():
		message = "The planner has no safe aerobraking suggestion for this shield."
		_apply_aero(false, _passes_value(), altitude_slider.value)
	else:
		_apply_aero(true, int(suggestion["n"]), float(suggestion["h_km"]), true)


func _on_buy() -> void:
	var price := GameState.propellant_price_here()   # (0.5.7) cheaper on the ground
	var amount := GameState.buy_propellant()
	message = "Bought %s %s of propellant for %s EUR." % [GameState.thousands(UnitFormat.mass_kg(amount)), UnitFormat.mass_kg_unit(),
			GameState.thousands(amount * price)] if amount > 0.0 else "Nothing to buy."


func _on_deploy() -> void:
	message = GameState.deploy_kit()


func _on_reset() -> void:
	GameState.reset_mission()
	_fill_destinations("moon")


# ---------------------------------------------------------------- state helpers

## True from the departure burn until the arrival burn.
func _in_transit() -> bool:
	return GameState.ship_in_transit()


func _plan_dv_total() -> float:
	return float(plan["dv_departure"]) + float(plan["dv_arrival"])


## The delta-v of the whole route: on the way to a moon of another planet that includes the second stage (plan["follow_up"]).
func _route_dv_total() -> float:
	var total := _plan_dv_total()
	var follow: Dictionary = plan.get("follow_up", {})
	if not follow.is_empty():
		total += float(follow["dv_departure"]) + float(follow["dv_arrival"])
	return total


func _leg_index_at(jd: float) -> int:
	return GameState.leg_index_at(jd)


func _frame_id() -> String:
	var index := _leg_index_at(time_jd)
	var parent_id := str(legs[index]["parent"])
	# (0.3.18) With the planner open and no route yet the view shows the body of the target orbit.
	if (index == 0 or _in_transit()) and not route_draft.is_empty():
		var draft_id := str(route_draft["target_id"])
		if GameState.is_ship_target(draft_id):
			return str(bodies[draft_id]["parent"])   # (0.4.8) another ship has no view of its own: the view shows the body it orbits
		return draft_id
	# Before departure show the system the transfer happens in (for example the Sun for a planet transfer).
	if index == 0 and not plan.is_empty() and plan["frame"] != parent_id:
		return str(plan["frame"])
	return auto_frame if auto_frame != "" else parent_id


## Chooses the body whose view the "auto" setting shows: the smallest view that still contains the ship. A view
## is entered when the ship is inside the distance it shows at the edge of a portrait screen, and left only
## when the ship is VIEW_HYSTERESIS times further out (so it does not flicker at the border).
func _update_auto_frame() -> void:
	var best := GameState.smallest_view(time_jd)
	var best_radius := GameState.view_radius_km(best, time_jd)
	if auto_frame != "" and bodies.has(auto_frame) and best != auto_frame:
		var current_radius := GameState.view_radius_km(auto_frame, time_jd)
		var still_inside := GameState.ship_rel(auto_frame, time_jd).length() <= current_radius * VIEW_HYSTERESIS
		# Outside the context (the highest altitude) of the body the view goes to the next larger body at once.
		if GameState.ship_rel(auto_frame, time_jd).length() > GameState.context_radius_km(auto_frame) * GameState.CONTEXT_HYSTERESIS:
			still_inside = false
		if still_inside and best_radius >= current_radius:
			return   # keep the view: the ship has just left it, but not far enough to switch out
	auto_frame = best


# ---------------------------------------------------------------- time and text

func _process(delta: float) -> void:
	_poll_plan_thread()
	_poll_dry_thread()
	GameState.advance(delta)
	_drive_route_job(delta)   # (0.5.28)
	if not GameState.lost_event.is_empty() and not is_instance_valid(lost_overlay):
		var event: Dictionary = GameState.lost_event
		GameState.lost_event = {}
		lost_overlay = ShipLostOverlay.new()
		add_child(lost_overlay)
		lost_overlay.play(str(event["text"]), bool(event["burn"]) and UserSettings.flag("animations"))
		lost_overlay.finished.connect(_on_lost_overlay_closed)   # (0.4.33)
	_update_event_dialog()
	_update_auto_frame()
	_update_context_zoom()
	_update_camera(delta)
	if picker_origin != _picker_key():
		_fill_destinations(_selected_target_id())
	# (0.4.11) The other ships are brought up to date about once a second (a ship that arrived or finished a manoeuvre while it was not
	# selected is offered as a target without having to select it first); the picker is filled again if the list of ships changed.
	ship_targets_timer -= delta
	if ship_targets_timer <= 0.0:
		ship_targets_timer = 1.0
		if route_draft.is_empty() and GameState.ship_body() != "" and GameState.ships.size() > 1:
			GameState.refresh_ship_targets()
			var seen := str(GameState.ship_target_ids(GameState.ship_body()))
			if seen != ship_targets_seen:
				ship_targets_seen = seen
				_fill_destinations(_selected_target_id())
	if UserSettings.flag("show_new_course"):
		Trajectory.update(GameState.time_jd)
	_update_ui()
	_update_sky()
	queue_redraw()


## When the ship gets into another context (it leaves the highest altitude of a body, or enters the space of a
## smaller one) the view goes to the view the ship needs now, also if the camera was moved by hand (B-032).
func _update_context_zoom() -> void:
	var context := GameState.ship_context_id
	if context == last_context:
		return
	var first := last_context == ""
	last_context = context
	if first or cam_body == "":
		return
	last_target = _frame_id()
	_start_zoom(last_target, false)


func _update_ui() -> void:
	var in_transit := _in_transit()
	var burn_pending: bool = not plan.is_empty() and plan["committed"] and not plan["departure_done"]
	plan_button.disabled = destination_ids.is_empty() or burn_pending
	plan_button.text = "Cancel" if not route_draft.is_empty() or (not plan.is_empty() and not plan["committed"]) else "Plan"
	calc_button.visible = true   # (0.3.19) also in flight: a course change is calculated with it as well
	# (0.3.23) Calculate Route is always offered while the planner is open (also for a route that is calculated and unchanged: the launch
	# window may have passed); greyed out only when there is no planner open or a calculation is running.
	var planner_open: bool = not route_draft.is_empty() or (not plan.is_empty() and not bool(plan["committed"]))
	calc_button.disabled = not planner_open or _plan_thread != null
	target_picker.disabled = destination_ids.is_empty() or burn_pending
	keep_button.visible = not GameState.saved_plan.is_empty()
	abort_mission_button.visible = GameState.can_abort_mission()   # (0.2.24)
	undock_button.visible = GameState.docked_partner(GameState.active_ship) >= 0   # (0.4.12)
	transfer_button.visible = not GameState.docked_direct(GameState.active_ship).is_empty()   # (0.4.16)
	var draft_bad: bool = not plan.is_empty() and not plan["committed"] and str(plan.get("outcome", "ok")) != "ok"
	var warnings: PackedStringArray = []
	if draft_bad:
		warnings.append(str(plan["outcome_text"]))
	if not plan.is_empty() and not plan["committed"] and str(plan.get("warning", "")) != "":
		warnings.append(str(plan["warning"]))
	var not_aimed: bool = not plan.is_empty() and not bool(plan["committed"]) and bool(plan.get("aero_stale", false))
	if not_aimed:
		warnings.append("The course is not aimed at the new aerobraking settings yet. Press Calculate Route; Launch is not possible until then.")
	warning_label.text = "Warning: " + "\nWarning: ".join(warnings) if not warnings.is_empty() else ""
	warning_label.visible = not warnings.is_empty()
	var affordable := not plan.is_empty() and _route_dv_total() <= GameState.dv_left_kms() + 0.00001
	var window_open := not plan.is_empty() and time_jd < float(plan["t_dep"]) + LATE_LAUNCH_DAYS
	var funded := true   # (0.4.27) a mission costs no money any more: a ship is paid for when it is bought (the price is on the ship design screen)
	launch_button.disabled = plan.is_empty() or plan["committed"] or not affordable or not window_open or not funded or not_aimed
	skip_button.disabled = plan.is_empty() or not window_open or not affordable or (not funded and not plan["committed"]) or not_aimed
	abort_button.visible = not plan.is_empty() and plan["committed"] and not plan["departure_done"]
	skip_button.text = "Skip to Departure" if not plan.is_empty() and plan["committed"] else "Skip to Departure & Launch"
	# (0.3.23) Once the skip has been made (the time is at the stop before the departure burn) there is nothing left to skip to.
	var waiting_for_burn: bool = not plan.is_empty() and bool(plan["committed"]) and not bool(plan["departure_done"])
	skip_button.visible = plan.is_empty() or not bool(plan["committed"]) or (waiting_for_burn and time_jd < _skip_target_jd() - 1.0e-9)
	var ship_body := GameState.ship_body()
	var plant: Dictionary = GameState.plant_here() if ship_body != "" else {}
	refuel_button.visible = not plant.is_empty()
	refuel_button.disabled = GameState.plants_stock_here() <= 0.0 \
			or GameState.ship_fuel_kg >= GameState.ship_fuel_capacity_kg - 0.001
	var at_yard := ship_body != "" and not GameState.facility_here("shipyard").is_empty()
	buy_button.visible = at_yard
	buy_button.disabled = GameState.ship_fuel_kg >= GameState.ship_fuel_capacity_kg - 0.001 or GameState.budget_eur <= 0.0
	deploy_button.visible = GameState.deployable_type() != ""
	var landing_text := GameState.landing_problem()
	land_button.visible = GameState.landed_on == "" and ship_body != "" and GameState.has_hard_surface(ship_body) and not GameState.ship_lost
	land_button.disabled = landing_text != ""
	land_button.text = "Land" if ship_body == "" or GameState.landing_target() == ship_body else "Land on %s" % str(bodies[GameState.landing_target()]["name"])   # (0.5.15) a small moon at its orbit radius
	land_button.tooltip_text = landing_text
	var lift_text := GameState.lift_off_problem()
	lift_button.visible = GameState.landed_on != ""
	lift_button.disabled = lift_text != ""
	lift_button.tooltip_text = lift_text
	var frame_id := _frame_id()
	planner_row.visible = GameState.planner_available(frame_id) and not _route_plans_now()   # (0.5.29) an automatic route plans in the background
	ops_row.visible = true
	var aero_wanted: bool = planner_row.visible and ((not plan.is_empty() and not plan["committed"] \
			and bool(plan.get("aero", {}).get("available", false))) or _draft_aero_open() or _aero_unavailable_open())   # (0.3.22) also before the first calculation
	rescue_row.visible = planner_row.visible and _rescue_available()
	# (0.3.100, Jon) The box is there while the planner is open; where the ship is on a path that cannot make a fly-by (moving away from the body, for
	# example) it is greyed out and locked off (before it was hidden, or ticked and closed the planner).
	var flyby_possible := _flyby_available()
	flyby_row.visible = planner_row.visible and (not route_draft.is_empty() or (not plan.is_empty() and not bool(plan["committed"])))   # (0.3.88)
	flyby_check.disabled = not flyby_possible
	if not flyby_possible and flyby_check.button_pressed:
		flyby_check.set_pressed_no_signal(false)
	var flyby_on := flyby_row.visible and flyby_possible and flyby_check.button_pressed
	orbit_control.set_flyby(flyby_on)   # (0.3.90) the apoapsis is greyed out, the periapsis may go to the centre of the body
	# (0.3.92) The visibility of the two rows is worked out first and set once: 0.3.90 set it to false and then to true again on every refresh, and hiding
	# a control cancels the touch on it (the altitude slider let go after a moment, the keyboard of the altitude box closed, the Aerobrake box did not switch).
	var flyby_aero: bool = flyby_on and bodies[_selected_target_id()].get("atmosphere") is Dictionary   # (0.3.90) the aerobraking altitude and the periapsis are one setting in a fly-by
	aero_row.visible = aero_wanted or flyby_aero
	limits_row.visible = planner_row.visible and (not route_draft.is_empty() or (not plan.is_empty() and not bool(plan["committed"])))   # (0.3.94, Jon) there whenever the planner is open (0.3.95: not when it is closed)
	# (0.3.61) The slider row is there for every plan that is not launched; where there is no choice it is greyed out and locked, with the reason.
	# (0.3.64) It is also there from the moment the planner opens, before the first route exists (greyed out: "Waiting for mission plan").
	tradeoff_row.visible = planner_row.visible and ((plan.is_empty() and not route_draft.is_empty()) or (not plan.is_empty() and not bool(plan["committed"])))
	if tradeoff_row.visible:
		_sync_tradeoff()
	orbit_row.visible = planner_row.visible and (not route_draft.is_empty() or (not plan.is_empty() and not plan["committed"]))
	orbit_separator.visible = aero_row.visible and orbit_row.visible
	limits_separator.visible = limits_row.visible and (orbit_row.visible or aero_row.visible)
	planner_top_separator.visible = aero_row.visible   # (0.3.97, Jon) only above the aerobraking controls
	planner_end_separator.visible = limits_row.visible   # (0.3.97, Jon) and under the ship controls, only while the planner is open
	_update_rescue_lock()
	shield_button.visible = at_yard and GameState.shield_used_mj_m2 > 0.0
	shield_button.disabled = GameState.shield_replace_problem() != ""
	bar.set_design_visible(GameState.design_available(frame_id))
	bar.refresh()
	info_label.text = _info_bbcode(_info_text())


## (0.3.58) Is there a choice between time and fuel for the plan on the screen: a plan that is not launched, with at least two options that no
## other option beats (PlanOptions). (0.3.61) Aerobraking does not matter: it changes the cost of the capture, not the choice of the flight.
func _tradeoff_available() -> bool:
	return _tradeoff_reason() == ""


## (0.3.61) Why the slider is greyed out: "" if there is a choice.
func _tradeoff_reason() -> String:
	if plan.is_empty() or bool(plan["committed"]):
		return "no route"
	if bool(plan.get("rescue", false)):
		return "no choice for a rescue burn"
	if bool(plan.get("flyby_plan", false)) and not bool(plan.get("flyby_transfer", false)):
		return "no choice for a fly-by"   # (0.3.91) a fly-by that is a transfer (Earth to Mars) has the choice of the launch window and the speed
	if not plan.has("tradeoff"):
		return "no choice for this route yet"
	if ((plan["tradeoff"] as Dictionary).get("front", []) as Array).size() < 2:
		return "only one option"
	return ""


## (0.3.58) Shows the position of the plan on the slider, and what the plan costs: for example "1.8 km/s, 20 h". (0.3.61) Greyed out and locked,
## with the reason, where there is no choice.
func _sync_tradeoff() -> void:
	if plan.is_empty():
		tradeoff_slider.set_value_no_signal(0.5)
		tradeoff_slider.editable = false
		tradeoff_row.modulate = Color(1, 1, 1, 0.4)
		tradeoff_label.text = "Waiting for mission plan"
		return
	var reason := _tradeoff_reason()
	var cost_dv := float(plan["dv_departure"]) + float(plan["dv_arrival"])
	var cost_end := float(plan["t_arr"])
	var follow_plan: Variant = plan.get("follow_up")
	if follow_plan is Dictionary and not (follow_plan as Dictionary).is_empty() and (follow_plan as Dictionary).has("t_arr"):
		# (0.4.12) A rendezvous in two stages: the cost shown is that of both (it showed stage 1 only, the same at both ends of the slider).
		cost_dv += float(follow_plan["dv_departure"]) + float(follow_plan["dv_arrival"])
		cost_end = maxf(cost_end, float(follow_plan["t_arr"]))
	var cost_text := PlanOptions.describe(cost_dv, maxf(cost_end - time_jd, 0.0))
	if reason == "":
		var info: Dictionary = plan["tradeoff"]
		if not tradeoff_dragging:
			tradeoff_slider.set_value_no_signal(float(info.get("slider", 0.5)))
			tradeoff_committed = tradeoff_slider.value
		tradeoff_slider.editable = _plan_thread == null
		tradeoff_row.modulate = Color(1, 1, 1, 1)
		tradeoff_label.text = cost_text
	else:
		tradeoff_slider.set_value_no_signal(0.5)
		tradeoff_slider.editable = false
		tradeoff_row.modulate = Color(1, 1, 1, 0.4)
		tradeoff_label.text = "%s (%s)" % [cost_text, reason]


## (0.3.58) The slider was let go: the route is worked out again with the exchange rate of this position.
func _on_tradeoff_released() -> void:
	if _plan_thread != null:
		return
	plan_slider = tradeoff_slider.value
	_slider_recalc = true   # (0.3.61) if no route can be made for this position the plan stays as it was
	_on_calculate()
	if _plan_thread == null:
		_slider_recalc = false   # (the calculation was not started, or was done on the spot)


## (0.3.54) While the rescue burn is selected the rest of the planner is greyed out and locked: the destination, the aerobraking controls and
## the target orbit. A ship in an emergency has no other mission to plan; the check box (and Cancel, Calculate Route, Launch) stay available.
func _update_rescue_lock() -> void:
	var locked := rescue_row.visible and rescue_check.button_pressed   # (0.3.90) not for a fly-by any more: it uses the controls
	if locked:
		target_picker.disabled = true
		var dim := Color(1, 1, 1, 0.4)
		aero_check.disabled = true
		aero_auto_button.disabled = true
		passes_edit.editable = false
		altitude_slider.editable = false
		altitude_spin.editable = false
		altitude_minus.disabled = true
		altitude_plus.disabled = true
		passes_label.modulate = dim
		altitude_label.modulate = dim
		orbit_title.modulate = dim
		orbit_control.set_locked(true)
	if locked != rescue_locked:
		rescue_locked = locked
		if not locked:
			orbit_title.modulate = Color(1, 1, 1, 1)
			orbit_control.set_locked(false)
			_sync_orbit_control()   # puts the aerobraking and orbit controls back as the plan or draft has them


func _span_text(days: float) -> String:
	return UnitFormat.duration(days)   # (0.3.61) days, hours, minutes and seconds


func _fuel_text() -> String:
	var mass_unit := UnitFormat.mass_kg_unit()
	var speed_unit := UnitFormat.speed_kms_unit()
	return "%s %s (%.2f %s) of %s %s (%.2f %s)" % [
			GameState.thousands(UnitFormat.mass_kg(GameState.ship_fuel_kg)), mass_unit, UnitFormat.speed_kms(GameState.dv_left_kms()), speed_unit,
			GameState.thousands(UnitFormat.mass_kg(GameState.ship_fuel_capacity_kg)), mass_unit,
			UnitFormat.speed_kms(GameState.dv_for_fuel(GameState.ship_fuel_capacity_kg)), speed_unit]


## A heat load (MJ/m2) as a share of the full capacity of the heat shield.
func _heat_share_text(heat: float) -> String:
	var capacity := AeroBraking.shield_capacity_mj_m2(GameState.ship_shield_cm)
	if capacity <= 0.0:
		return "%.0f MJ/m2 (no heat shield)" % heat
	return "%.0f%% of the shield capacity" % (100.0 * heat / capacity)


## On the way to a moon of another planet: stage 1 is the plan itself (the arrival at the planet), stage 2 (the planet orbit to the
## moon) is plan["follow_up"] and starts by itself when stage 1 is over.
func _via_moon_line() -> String:
	var moon_name := str(plan["via_moon_name"])
	var host_radius := float(bodies[plan["target_id"]]["radius_km"])
	var unit := UnitFormat.speed_kms_unit()
	var text := "On the way to %s in two stages. Stage 1 (this plan): to %s, ending in an orbit of %s x %s %s (set by the route)" % [
			moon_name, str(plan["target_name"]),
			GameState.thousands(UnitFormat.length(float(plan["rp_t"]) - host_radius)),
			GameState.thousands(UnitFormat.length(float(plan["ra_t"]) - host_radius)), UnitFormat.length_unit()]
	var follow: Dictionary = plan.get("follow_up", {})
	if not follow.is_empty() and follow.has("rendezvous_id"):
		return text + ". Stage 2 (starts by itself): phasing to meet %s, first burn %s (in %s, %.2f %s), second burn %s (%.2f %s). Whole route: %.2f %s." % [
				moon_name, GameState.date_text(float(follow["t_dep"])), _span_text(float(follow["t_dep"]) - time_jd),
				UnitFormat.speed_kms(float(follow["dv_departure"])), unit, GameState.date_text(float(follow["t_arr"])),
				UnitFormat.speed_kms(float(follow["dv_arrival"])), unit, UnitFormat.speed_kms(_route_dv_total()), unit]
	if not follow.is_empty():
		return text + ". Stage 2 (starts by itself): %s to %s, departure %s (in %s), burn %.2f %s, arrival %s, capture %.2f %s into your orbit round %s. Whole route: %.2f %s." % [
				plan["target_name"], moon_name, GameState.date_text(float(follow["t_dep"])), _span_text(float(follow["t_dep"]) - time_jd),
				UnitFormat.speed_kms(float(follow["dv_departure"])), unit, GameState.date_text(float(follow["t_arr"])),
				UnitFormat.speed_kms(float(follow["dv_arrival"])), unit, moon_name, UnitFormat.speed_kms(_route_dv_total()), unit]
	if plan.has("follow_up_error"):
		return text + ". Stage 2 cannot be planned: %s" % str(plan["follow_up_error"])
	return text + ". Stage 2 (to %s) is not planned: stage 1 does not end in an orbit round %s." % [moon_name, str(plan["target_name"])]


## One line about the direction of the target orbit when it is not the usual one (the direction of the body's rotation), or
## when it costs extra because the ship has to be turned round.
func _direction_line() -> String:
	var way := int(plan.get("orbit_dir", 1))
	var target_name := str(plan["target_name"])
	if plan.get("orbit_change", false):
		if way == int(plan.get("origin_dir", way)):
			return ""
		return "Orbit direction: turning the ship round to run %s costs extra delta-v at the apoapsis, where the ship is slowest (included in the burns)." % ("clockwise" if way < 0 else "counter-clockwise")
	if plan.get("reverse_capture", false):
		return "Orbit direction: clockwise. The ship climbs to the apoapsis and is turned round there, as part of the capture burn (included). Aerobraking is still possible."
	if way < 0 and str(plan.get("frame", "")) != str(plan["origin_id"]):
		return "Orbit direction: clockwise. The ship leaves %s the other way round, so the turn-round is part of the departure burn, at the apoapsis of the transfer (included). The capture is a normal one." % GameState.bodies[plan["origin_id"]]["name"]
	if way != GameState.natural_orbit_dir(str(plan["target_id"])):
		return "Orbit direction: %s, against the rotation of %s. The ship passes %s on the other side; the cost of the arrival is the same." % [
				"clockwise" if way < 0 else "counter-clockwise", target_name, target_name]
	if int(plan.get("origin_dir", 1)) < 0 and str(plan.get("frame", "")) == str(plan["origin_id"]):
		return "The parking orbit runs clockwise: the departure burn is the same as from a counter-clockwise orbit, but the transfer is mirrored, so the launch window is different, and the ship meets %s head-on, which makes the capture there more expensive (included)." % str(plan["target_name"])
	return ""


func _aero_lines() -> PackedStringArray:
	var lines: PackedStringArray = []
	var aero: Dictionary = plan.get("aero", {})
	if not aero.get("available", false):
		if aero.get("message", "") != "":
			lines.append(str(aero["message"]))
	elif not aero["enabled"]:
		lines.append("Aerobraking off: propulsive capture. %s" % aero.get("message", ""))
	elif aero["outcome"] != "ok":
		lines.append("Aerobraking: %d passes at %.1f %s. Heat %s" % [int(aero["n"]), UnitFormat.length(float(aero["h_km"])), UnitFormat.length_unit(), _heat_share_text(float(aero["heat"]))])
	else:
		lines.append("Aerobraking: %d passes at %.1f %s, %s in total, final burns %.0f %s" % [
				int(aero["n"]), UnitFormat.length(float(aero["h_km"])), UnitFormat.length_unit(), _span_text(float(aero["days"])),
				UnitFormat.speed_ms(float(aero["final_dv"]) * 1000.0), UnitFormat.speed_ms_unit()])
		if bool(aero.get("partial_plan", false)):
			lines.append("Partial aerobraking: the periapsis is raised to spare the heat shield, and burns after the passes finish the capture.")   # (0.3.70)
		if float(aero.get("assist_dv", 0.0)) > 0.0:
			lines.append("Burns right after the passes keep the ship in orbit round the target: %.0f %s in total (propulsive and aerobraking combined)." % [
					UnitFormat.speed_ms(float(aero["assist_dv"]) * 1000.0), UnitFormat.speed_ms_unit()])
		lines.append("Heat %s | peak %.1f g | peak heating %.1f MW/m2" % [
				_heat_share_text(float(aero["heat"])), float(aero["peak_g"]), float(aero["peak_flux"])])
	if aero.get("enabled", false) and aero.has("shield_after"):
		# Below the minimum capacity of the planner screen (0.3.79: the slider, 20% by default), the line has the colour of the warnings.
		var has_shield := AeroBraking.shield_capacity_mj_m2(GameState.ship_shield_cm) > 0.0   # (0.3.80) a ship without a shield has no capacity to show
		var low_shield: bool = has_shield and float(aero["shield_after"]) < AeroBraking.min_shield_after - 1.0e-6
		if has_shield:
			# (0.4.35, Jon) a plan that is being flown: "now" is the shield now and "after" what is left after the passes still to come
			var shield_now := float(aero["shield_before"])
			var shield_end := float(aero["shield_after"])
			var taken_passes := int(aero.get("taken", 0))
			if taken_passes > 0:
				var capacity_now := AeroBraking.shield_capacity_mj_m2(GameState.ship_shield_cm)
				var coming_heat := 0.0
				for coming: Dictionary in AeroBraking.passes_of(aero):
					coming_heat += float(coming["heat"])
				shield_now = 1.0 - GameState.shield_used_share()
				shield_end = maxf(shield_now - (coming_heat / capacity_now if capacity_now > 0.0 else 0.0), 0.0)
				low_shield = has_shield and shield_end < AeroBraking.min_shield_after - 1.0e-6
			lines.append((WARNING_MARK if low_shield else "") + "Heat shield capacity: %.0f%% now, %.0f%% after the passes" % [
					shield_now * 100.0, shield_end * 100.0])
		if aero["outcome"] == "ok" and str(plan.get("outcome", "ok")) == "ok":
			var damage_info := AeroBraking.damage_result(aero)   # (0.4.32) the passes one after the other
			var damage := float(damage_info["damage_total"])
			var damage_text := " Expected damage: health %.0f%% -> %.0f%%." % [GameState.ship_health * 100.0,
					maxf(GameState.ship_health - damage, 0.0) * 100.0]
			if int(damage_info["destroyed_at"]) >= 0:
				lines.append(WARNING_MARK + "Warning: the ship is destroyed in pass %d of %d." % [int(damage_info["destroyed_at"]) + 1, int(aero.get("n", 1))])
			if AeroBraking.shield_capacity_mj_m2(GameState.ship_shield_cm) <= 0.0:
				lines.append(WARNING_MARK + "Warning: the ship has no heat shield. Aerobraking heats the bare hull and damages the ship; it is destroyed at 100% damage." + damage_text)
			elif float(aero["shield_after"]) <= 0.0 or float(aero["heat"]) > float(aero["shield_before"]) * AeroBraking.shield_capacity_mj_m2(GameState.ship_shield_cm):
				lines.append("Warning: the heat shield will be used up and the ship will be damaged." + damage_text)
			elif float(aero["peak_g"]) > AeroBraking.g_limit() + 1.0e-6:
				lines.append("Warning: the deceleration (%.1f g) is above the hull acceleration limit (%.1f g) and the ship will be damaged." % [float(aero["peak_g"]), AeroBraking.g_limit()] + damage_text)
			elif float(aero["shield_after"]) < AeroBraking.min_shield_after - 1.0e-6:
				lines.append("Warning: the heat shield will have only %.0f%% of its capacity left, less than the %.0f%% minimum you set." % [
						float(aero["shield_after"]) * 100.0, AeroBraking.min_shield_after * 100.0])
			if damage > 0.0 and GameState.ship_health - damage < AeroBraking.min_health_after - 1.0e-6:
				lines.append(WARNING_MARK + "Warning: the health after the passes (%.0f%%) is below the minimum you set (%.0f%%)." % [
						maxf(GameState.ship_health - damage, 0.0) * 100.0, AeroBraking.min_health_after * 100.0])
	if aero.get("burn_assist", false) and aero["outcome"] == "ok":
		lines.append("The passes alone leave the ship too fast to be captured: a burn right after the last pass finishes the capture.")
	if str(plan.get("outcome", "ok")) != "ok":
		lines.append("Warning: " + str(plan["outcome_text"]))
	if str(plan.get("warning", "")) != "":
		lines.append("Warning: " + str(plan["warning"]))
	return lines


const WARNING_MARK := "\u0001"   # at the start of an info line: draw the line in the colour of the warnings
const FACILITY_MARK := "\u0002"   # (0.5.24) at the start of an info line of a facility: followed by its colour (six hex digits) and "|"

## The info text as bbcode: brackets of the text are escaped, lines that start with WARNING_MARK are coloured.
func _info_bbcode(text: String) -> String:
	var out: PackedStringArray = []
	for line in text.split("\n"):
		if line.begins_with(FACILITY_MARK):   # (0.5.24) FACILITY_MARK, the colour as six hex digits, "|", the text
			var rest := line.trim_prefix(FACILITY_MARK)
			var bar := rest.find("|")
			out.append("[color=#%s]%s[/color]" % [rest.substr(0, bar), rest.substr(bar + 1).replace("[", "[lb]")])
			continue
		var colored: bool = line.begins_with(WARNING_MARK)
		var shown: String = line.trim_prefix(WARNING_MARK).replace("[", "[lb]")
		out.append("[color=#ff8c4d]%s[/color]" % shown if colored else shown)
	return "\n".join(out)


## (0.5.24) The info line of a facility (its colour is added by the caller).
func _facility_line(facility: Dictionary) -> String:
	var unit := UnitFormat.mass_kg_unit()
	var kind := str(facility["kind"])
	if kind == "depot":   # (0.5.3) a cargo depot: the goods in it (and the kits)
		var stored: PackedStringArray = []
		var depot_goods := GameState.facility_goods(facility)
		for resource_id: String in GameState.resource_order:
			if float(depot_goods.get(resource_id, 0.0)) > 0.0:
				stored.append("%s %s %s" % [str(GameState.resource_types[resource_id]["name"]), GameState.thousands(UnitFormat.mass_kg(float(depot_goods[resource_id]))), unit])
		if float(depot_goods.get("propellant", 0.0)) > 0.0:   # (0.5.26) propellant is kept in the depot too
			stored.append("propellant %s %s" % [GameState.thousands(UnitFormat.mass_kg(float(depot_goods["propellant"]))), unit])
		var kit_count := (facility.get("kits", []) as Array).size()
		if kit_count > 0:
			stored.append("%d kit%s" % [kit_count, "" if kit_count == 1 else "s"])
		return "%s: %s" % [str(facility["name"]), ", ".join(stored) if not stored.is_empty() else "empty"]
	if kind == "mine":   # (0.5.14) the stock and the output of a mine; (0.5.24) the resources of the body's split
		var split: PackedStringArray = []
		var fractions := GameState.mining_fractions(str(facility["body"]))
		for resource_id: String in fractions:
			split.append("%s %d%%" % [str(GameState.resource_types[resource_id]["name"]).to_lower(), roundi(100.0 * float(fractions[resource_id]))])
		return "%s (%s): +%s %s/day, power %d%%" % [facility["name"], ", ".join(split) if not split.is_empty() else "idle",
				GameState.thousands(UnitFormat.mass_kg(GameState.facility_output_per_day(facility))), unit, roundi(100.0 * GameState.power_share(facility))]
	if kind == "processor":   # (0.5.22) smelter and factory: the output stock, the output per day and the input available
		var recipe := GameState.recipe_of(facility)
		var feed_id := GameState.feed_resource(facility)
		return "%s (%s): up to %s %s/day, power %d%%; %s available at the body: %s %s" % [facility["name"], str(recipe.get("name", "")).to_lower(),
				GameState.thousands(UnitFormat.mass_kg(GameState.facility_output_per_day(facility))), unit, roundi(100.0 * GameState.power_share(facility)),
				str(GameState.resource_types[feed_id]["name"]).to_lower() if GameState.resource_types.has(feed_id) else "nothing",
				GameState.thousands(UnitFormat.mass_kg(GameState.feed_available_kg(facility) + GameState.feed_kg(facility))), unit]
	if kind != "propellant_plant":
		return str(facility["name"])
	return "%s: up to %s %s/day, power %d%%; water available at the body: %s %s" % [facility["name"],
			GameState.thousands(UnitFormat.mass_kg(GameState.facility_output_per_day(facility))), unit, roundi(100.0 * GameState.power_share(facility)),
			GameState.thousands(UnitFormat.mass_kg(GameState.feed_available_kg(facility) + GameState.feed_kg(facility))), unit]


func _info_text() -> String:
	var lines: PackedStringArray = []
	lines.append("%s: %s" % [GameState.ship_name, legs[_leg_index_at(time_jd)]["label"]])
	lines.append("Fuel: %s" % _fuel_text())
	if AeroBraking.shield_capacity_mj_m2(GameState.ship_shield_cm) <= 0.0:
		lines.append("No heat shield | Health: %.0f%%" % (GameState.ship_health * 100.0))
	else:
		lines.append("Heat shield: %.0f%% used, %.0f%% left | Health: %.0f%%" % [GameState.shield_used_share() * 100.0,
				(1.0 - GameState.shield_used_share()) * 100.0, GameState.ship_health * 100.0])
	lines.append("Budget: %s EUR" % GameState.thousands(GameState.budget_eur))
	if not GameState.route_job.is_empty() and int(GameState.route_job["route"]) < GameState.routes.size():   # (0.5.28)
		lines.append("Route: %s | %s" % [GameState.route_text(GameState.routes[int(GameState.route_job["route"])]), GameState.route_job_text()])
	if UserSettings.flag("show_frame_rate"):
		lines.append("Frame rate: %d fps (limit %d)" % [Engine.get_frames_per_second(), int(UserSettings.number("frame_cap"))])
	if UserSettings.flag("show_new_course"):
		lines.append_array(Trajectory.summary_lines())
	if GameState.stop_reason != "" and Time.get_ticks_msec() - GameState.stop_ms < 20000:   # (a test line: why the warp dropped)
		lines.append("Warp stopped: %s" % GameState.stop_reason)
	var turn_shown := retro_shown if (retro_shown > 0.001 and retro_shown < 0.999) else fixed_shown
	if turn_shown > 0.001 and turn_shown < 0.999:   # (a test line: shown while the ship turns)
		lines.append("Turning: %.0f%% of a half turn | rate %.1f deg/s, a half turn takes %.1f s" % [
				100.0 * turn_shown, GameState.rotation_rate_deg_s(), GameState.half_turn_days() * 86400.0])
	if not GameState.cargo.is_empty() or not GameState.cargo_stock.is_empty():
		var names: PackedStringArray = []
		for type_id in GameState.cargo:
			names.append(str(GameState.facility_types[type_id]["name"]))
		for resource_id: String in GameState.resource_order:
			if GameState.stock_of(resource_id) > 0.0:
				names.append("%s %s %s" % [str(GameState.resource_types[resource_id]["name"]), GameState.thousands(UnitFormat.mass_kg(GameState.stock_of(resource_id))), UnitFormat.mass_kg_unit()])   # (0.5.1)
		lines.append("Cargo (%s of %s %s): %s" % [GameState.thousands(UnitFormat.mass_kg(GameState.cargo_mass_kg())),
				GameState.thousands(UnitFormat.mass_kg(GameState.ship_payload_kg)), UnitFormat.mass_kg_unit(), ", ".join(names)])
	for id in GameState.facilities:   # (0.5.24, Jon) every line has the colour of its type, so that the types can be told apart
		var facility: Dictionary = GameState.facilities[id]
		lines.append(FACILITY_MARK + str(GameState.facility_types[str(facility.get("type", ""))].get("colour", "ffffff")) + "|" + _facility_line(facility))
	if plan.is_empty():
		if not route_draft.is_empty():
			lines.append("Plan: %s %s (route not calculated yet)" % ["new orbit around" if str(route_draft["target_id"]) == str(GameState.ship_body()) else "to", bodies[str(route_draft["target_id"])]["name"]])
			lines.append("Set the target orbit (the new orbit is drawn on the map), then press Calculate Route to find the launch window. Launch is possible after that.")
			if message != "":
				lines.append(message)
		elif message != "":
			lines.append(message)
		elif _in_transit():
			lines.append("In transit.")
		elif planner_row.visible:
			lines.append("Choose a destination and press Plan to find the next launch window.")
		return "\n".join(lines)
	if plan.get("rescue", false):
		lines.append("Rescue Burn: raising orbit out of the atmosphere.")
	elif plan.get("flyby_plan", false):
		lines.append("Fly-by of %s at %.0f %s above the surface (one burn, then free fall)." % [plan["target_name"], UnitFormat.length(float(plan["flyby_alt_km"])), UnitFormat.length_unit()])
	elif plan.get("orbit_change", false):
		lines.append("Plan: new orbit around %s" % plan["target_name"])
	elif plan.get("midflight", false):
		lines.append("Plan: course change to %s" % plan["target_name"])
	elif plan.has("via_moon_id"):
		lines.append("Plan: %s to %s (via %s)" % [bodies[plan["origin_id"]]["name"], plan["via_moon_name"], plan["target_name"]])
	else:
		lines.append("Plan: %s to %s" % [bodies[plan["origin_id"]]["name"], plan["target_name"]])
	# (0.2.19) One counter: the mission time is zero at the departure (the launch window), counts down to it from the moment the plan is made and up from it.
	var since_zero := time_jd - _mission_zero()
	if since_zero < 0.0:
		lines.append("Mission time: -%s (launch %s)" % [_span_text(-since_zero), GameState.date_text(_mission_zero())])
	else:
		lines.append("Mission time: %s (launched %s)" % [_span_text(since_zero), GameState.date_text(_mission_zero())])
	lines.append("Arrival%s: %s (flight %s)" % [" at " + str(plan["target_name"]) if plan.has("via_moon_id") else "",
			GameState.date_text(float(plan["t_arr"])), _span_text(float(plan["flight_days"]))])
	if plan.has("burn_note"):   # (0.2.26, B-056)
		lines.append(str(plan["burn_note"]))
	if float(plan.get("aim_miss_km", 0.0)) > 0.0:   # (0.2.23, B-036)
		lines.append("Aim: the transfer ends %s %s from the centre of %s, where the approach to the capture orbit comes in." % [
				GameState.thousands(roundi(UnitFormat.length(float(plan["aim_miss_km"])))), UnitFormat.length_unit(), plan["target_name"]])
	if plan.has("follow_up"):
		lines.append("Total mission time to %s: %s (flight to %s %s, then %s at %s and the transfer to %s)" % [
				plan["via_moon_name"], _span_text(float(plan["via_total_days"])), plan["target_name"], _span_text(float(plan["flight_days"])),
				_span_text(float(plan["via_wait_days"])), plan["target_name"], plan["via_moon_name"]])
	elif plan.has("via_moon_id") and float(plan["via_wait_days"]) > 0.0:
		lines.append("Total mission time to %s: about %s (flight %s + up to %s at %s for the moon to be in the right place; estimate)" % [
				plan["via_moon_name"], _span_text(float(plan["flight_days"]) + float(plan["via_wait_days"])),
				_span_text(float(plan["flight_days"])), _span_text(float(plan["via_wait_days"])), plan["target_name"]])
	if plan.get("flyby_propulsive", false):
		lines.append("Burns: departure %.2f %s (no capture burn: fly-by)" % [UnitFormat.speed_kms(float(plan["dv_departure"])), UnitFormat.speed_kms_unit()])
	else:
		lines.append("Burns: departure %.2f + capture %.2f = %.2f %s" % [
				UnitFormat.speed_kms(float(plan["dv_departure"])), UnitFormat.speed_kms(float(plan["dv_arrival"])),
				UnitFormat.speed_kms(_plan_dv_total()), UnitFormat.speed_kms_unit()])
	if not plan.get("orbit_change", false) and not OrbitControl.is_circular(float(plan["rp_t"]), float(plan["ra_t"])):
		var turn_deg := AeroBraking.axis_turn_deg(plan)
		var axis_line := "Orbit axis: %.0f deg (solar system frame), arrival aimed at %.0f deg" % [
				fposmod(AeroBraking._axis_deg(plan), 360.0), fposmod(AeroBraking._arrival_axis(plan), 360.0)]
		if turn_deg > 0.5:
			axis_line += "; turning the axis by %.0f deg costs %.0f %s (included in the capture burn)." % [turn_deg, UnitFormat.speed_ms(AeroBraking.axis_turn_dv(plan) * 1000.0), UnitFormat.speed_ms_unit()]
		else:
			axis_line += "; no turn needed."
		lines.append(axis_line)
	if plan.has("via_moon_id"):
		lines.append(_via_moon_line())
	var way_line := _direction_line()
	if way_line != "":
		lines.append(way_line)
	if float(plan.get("dv_circularize", 0.0)) > 0.0:
		lines.append("The periapsis of the parking orbit points the wrong way for this departure: circularising first (%.0f %s, included in the departure burn)." % [UnitFormat.speed_ms(float(plan["dv_circularize"]) * 1000.0), UnitFormat.speed_ms_unit()])
	lines.append_array(_aero_lines())
	if message != "":
		lines.append(message)
	if not plan["committed"] and _route_dv_total() > GameState.dv_left_kms():
		lines.append("Not enough fuel for this mission. Refuel, or build a stronger ship on the ship design screen.")
	elif plan["committed"]:
		lines.append(("Mission launched (the departure burn can still be aborted)." if not plan["departure_done"] else "Mission launched.") if time_jd < float(plan["t_arr"]) else "Arrived at %s." % plan["target_name"])
	elif time_jd >= float(plan["t_dep"]) + LATE_LAUNCH_DAYS:
		lines.append("The launch window has passed. Press Plan again.")
	else:
		lines.append("Ready: press Launch and resume time, or press Skip to Departure & Launch.")
	return "\n".join(lines)


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	sprite_requests.clear()
	ship_request = {}
	_draw_map()
	_apply_sprites()
	_apply_ship()


func _draw_map() -> void:
	if cam_body == "":
		return
	var centre := _view_centre()
	var half_extent := _half_screen()
	# The scenes of the camera's body, of the body it orbits and of its children are drawn together; each fades
	# in when its view gets big enough to see and its orbit lines fade out when it is far bigger than the screen.
	var scene_ids: Array = []
	var parent: Variant = bodies[cam_body]["parent"]
	if parent != null:
		scene_ids.append(str(parent))
	scene_ids.append(cam_body)
	scene_ids.append_array(children[cam_body])
	# A body can appear in two scenes (as a child of one and as the centre of the other). Its marker (disc, name, sprite)
	# is drawn only once, by the scene closest to the camera that is visible, with the larger of the opacities.
	var scene_alphas: Array = []
	marker_owner.clear()
	marker_owner_alpha.clear()
	for n in scene_ids.size():
		var id := str(scene_ids[n])
		var radius_px := GameState.view_radius_km(id, time_jd) * cam_scale
		var visible_enough := smoothstep(LINE_FADE_SMALL_PX.x, LINE_FADE_SMALL_PX.y, radius_px)
		scene_alphas.append([visible_enough * _too_big_fade(radius_px, half_extent), visible_enough])
		if visible_enough > 0.01:
			var rank := 0 if id == cam_body else 1
			for body_id: String in [id] + (children[id] as Array):
				marker_owner_alpha[body_id] = maxf(float(marker_owner_alpha.get(body_id, 0.0)), visible_enough)
				if not marker_owner.has(body_id) or rank < int(marker_owner[body_id][1]):
					marker_owner[body_id] = [id, rank]
	for n in scene_ids.size():
		var id := str(scene_ids[n])
		line_alpha = float(scene_alphas[n][0])
		marker_alpha = float(scene_alphas[n][1])
		scene_rank = 0 if id == cam_body else 1
		if line_alpha > 0.01 or marker_alpha > 0.01:
			current_scene = id
			_draw_scene(id, _screen_of(id), cam_scale)
	line_alpha = 1.0
	marker_alpha = 1.0
	_draw_other_ships(centre)
	if GameState.ship_lost:
		return   # the ship and its course are gone
	_draw_ship_orbit(half_extent)
	if UserSettings.flag("show_new_course"):
		# (0.3.1c) the orange line is drawn last, on top of the old lines, so that the ring of the ship's orbit cannot hide it
		for n in scene_ids.size():
			var new_id := str(scene_ids[n])
			line_alpha = float(scene_alphas[n][0])
			if line_alpha > 0.01:
				_draw_new_course(new_id, _screen_of(new_id), cam_scale)
		line_alpha = 1.0
	var ship_km := GameState.ship_rel(cam_body, time_jd)
	if GameState.landed_on != "":
		ship_km = GameState.body_rel_to(cam_body, GameState.landed_on, time_jd)   # (0.5.6) a landed ship stands on its body
	var p := _to_screen(ship_km - cam_offset, centre, cam_scale)
	# The ship points the way it flies (on the screen).
	# (measured along the one leg the ship is on, so that the direction does not jump where the leg changes)
	var leg_now: Dictionary = GameState.legs[GameState.leg_index_at(time_jd)]
	# (0.3.83, for every kind of leg since 0.3.84: the approach to Deimos is a transfer leg) On a leg round a body the direction of flight is taken in the frame of that body, also when the view is on one of its moons: seen from
	# Deimos a ship that is slower than the moon moves backwards, and the ship pointed retrograde round Mars (and burned that way) (Jon, 0.3.56).
	var heading_frame := cam_body
	var leg_parent := str(leg_now["parent"])
	if leg_parent != cam_body and leg_parent != "sun" and GameState._ancestors(cam_body).has(leg_parent):
		heading_frame = leg_parent
	var ahead := GameState.leg_rel_with_offsets(leg_now, heading_frame, time_jd + SHIP_VELOCITY_STEP_DAYS) \
			- GameState.leg_rel_with_offsets(leg_now, heading_frame, time_jd - SHIP_VELOCITY_STEP_DAYS)
	if ahead.length_squared() > 0.0:
		ship_angle = Vector2(ahead.x, -ahead.y).angle()
	var to_sun := GameState.body_rel_to(cam_body, "sun", time_jd) - ship_km if cam_body != "sun" else -ship_km
	# The sprite replaces the triangle once it would cover at most a quarter of the body's diameter (smoothly).
	var orbited := str(GameState.legs[GameState.leg_index_at(time_jd)]["parent"])
	var body_px := float(bodies[orbited]["radius_km"]) * cam_scale
	var full_px := SHIP_LENGTH_PX / (2.0 * SHIP_FULL_BODY_FRACTION)   # body radius at which the sprite covers the fraction
	# Zooming in: the sprite fades in completely over the first half of the range, and only then the triangle fades
	# out over the second half (zooming out is the reverse), so the ship is never see-through.
	var fade_lo := full_px * SHIP_FADE_FROM
	var fade_mid := 0.5 * (fade_lo + full_px)
	var sprite_a := smoothstep(fade_lo, fade_mid, body_px)
	var triangle_a := 1.0 - smoothstep(fade_mid, full_px, body_px)
	if SpriteLibrary.entry(SHIP_SPRITE).is_empty() or not UserSettings.flag("ship_sprites"):   # (the setting: always the icon)
		sprite_a = 0.0
		triangle_a = 1.0
	var attitude := GameState.attitude_at(time_jd)
	var flips := int(attitude["flips"])
	if flips != flips_seen:
		# B-047: a turn-round burn reverses the velocity under the ship, which keeps pointing where it pointed: nose first becomes
		# tail first or the other way round at once, so that the drawn heading does not change.
		if retro_jd >= 0.0 and (flips - flips_seen) % 2 != 0:
			retro_shown = 1.0 - retro_shown
		flips_seen = flips
	var retro := _turn_towards(float(attitude["retro"]))
	var heading := ship_angle + PI * retro   # nose first, turning to tail first for retrograde burns and aerobraking
	var fixed_weight := _turn_towards(float(attitude["fixed"]), true)   # (the same turning rate as for every other turn)
	var burn_now := int(attitude["burn"])
	if fixed_weight > 0.0:
		# The axis-turning burn: the ship turns from its course to a heading fixed in space and back again.
		heading = lerp_angle(heading, float(attitude["fixed_angle"]), fixed_weight)
		if burn_now == 2 and fixed_weight < 0.999:
			burn_now = 0   # (the engine only burns once the ship points the right way)
	ship_request = {"pos": p, "angle": heading, "sun": Vector2(to_sun.x, -to_sun.y).rotated(-heading),
			"burn": burn_now, "retro": retro, "heat": GameState.heat_at(time_jd), "alpha": sprite_a, "light": _ship_light(orbited)}
	# (B-062) A ship millions of pixels off the screen (zoomed in on Mars while the ship is near Earth) has a position so big that the
	# 32-bit corners of its triangle fall together and Godot reports "triangulation failed": it is not drawn then, nothing to see anyway.
	var ship_marker_ok := is_finite(p.x) and is_finite(p.y) and absf(p.x) < SHIP_MARKER_MAX_PX and absf(p.y) < SHIP_MARKER_MAX_PX
	if triangle_a > 0.0 and ship_marker_ok:
		var triangle := Color.WHITE.lerp(Color(1.0, 0.5, 0.15), float(ship_request["heat"]))   # glows orange while it heats up
		triangle.a = triangle_a
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -7), p + Vector2(6, 5), p + Vector2(-6, 5)]), triangle)
	if ship_marker_ok:
		draw_string(ThemeDB.fallback_font, p + Vector2(10, 22), GameState.ship_name, HORIZONTAL_ALIGNMENT_LEFT, -1, UserSettings.map_text_px(16), Color.WHITE)


## (0.4.1) The ships that are not selected: a small grey triangle and the name.
func _draw_other_ships(centre: Vector2) -> void:
	var grey := Color(0.6, 0.65, 0.75)
	for marker: Dictionary in GameState.other_ship_markers(cam_body, time_jd):
		var p := _to_screen((marker["pos"] as Vector2) - cam_offset, centre, cam_scale)
		if not (is_finite(p.x) and is_finite(p.y)) or absf(p.x) >= SHIP_MARKER_MAX_PX or absf(p.y) >= SHIP_MARKER_MAX_PX:
			continue
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6), p + Vector2(5, 4), p + Vector2(-5, 4)]), grey)
		draw_string(ThemeDB.fallback_font, p + Vector2(10, 22), str(marker["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, UserSettings.map_text_px(14), grey)


## More points for a line that is much bigger than the screen, so that its corners do not show.
func _sample_count(radius_px: float, half_extent: float, base: int) -> int:
	return clampi(int(float(base) * maxf(1.0, radius_px / (2.0 * half_extent))), base, 2048)


## The orbit lines of a scene fade out when its view is far bigger than the screen (the same for every line).
func _too_big_fade(radius_px: float, half_extent: float) -> float:
	return 1.0 - smoothstep(LINE_FADE_BIG_HALF_SCREENS.x * half_extent, LINE_FADE_BIG_HALF_SCREENS.y * half_extent, radius_px)


## The orbit the ship is in (green); while a burn or an aerobraking pass changes it, the orbit morphs. It is always
## drawn, whatever the scene it belongs to shows, unless it is so small that it cannot be told from the body, or so
## much bigger than the screen that a line through its points would be wrong.
func _draw_ship_orbit(half_extent: float) -> void:
	if GameState.landed_on != "":
		return   # (0.5.6) a landed ship has no orbit ring
	var leg: Dictionary = legs[_leg_index_at(time_jd)]
	var parent_id := str(leg["parent"])
	var segment: Dictionary = leg["segment"]
	var morph := GameState.morph_at(time_jd)
	if not morph.is_empty():
		parent_id = str(morph["parent"])
		segment = morph["segment"]
	# (0.3.9) During a burn into or out of an open orbit the new course (orange) shows the orbit the ship is flying.
	if UserSettings.flag("show_new_course") and not GameState.burn_state_at(time_jd).is_empty():
		return
	# On the way inside the local view of another body, the blue route of that view is the ship's course (and the
	# ship is drawn on it), so the orbit of the transfer leg is not drawn as a second line.
	var context := GameState.ship_context_id
	if str(leg["kind"]) == "transfer" and context != "" and context != parent_id and not plan.is_empty():
		return   # (without a plan, after "Abort mission", there is no blue route: the ring of the leg is drawn, B-061)
	if Kepler.is_hyperbolic(segment):
		return   # (0.3.2) an open orbit has no ring: its course is drawn by _draw_ship_course
	var apoapsis := float(segment["semi_major_axis_km"]) * (1.0 + float(segment["eccentricity"]))
	var above_body_px := (apoapsis - float(bodies[parent_id]["radius_km"])) * cam_scale
	if above_body_px * 1.0 < 2.0 or apoapsis * cam_scale > LINE_FADE_BIG_HALF_SCREENS.y * half_extent:
		return
	var origin := _screen_of(parent_id)
	var ring := PackedVector2Array()
	for point in Kepler.orbit_points(segment, _sample_count(apoapsis * cam_scale, half_extent, 128)):
		ring.append(_to_screen(point, origin, cam_scale))
	# It fades out with the same zoom rule as the blue lines (the size of the view of the body it orbits).
	var zoom_fade := _too_big_fade(GameState.view_radius_km(parent_id, time_jd) * cam_scale, half_extent)
	var ship_orbit_colour := UserSettings.colour("ship_orbit")
	ship_orbit_colour.a = clampf(0.85 * smoothstep(2.0, 6.0, above_body_px) * zoom_fade * UserSettings.number("line_brightness"), 0.0, 1.0)
	draw_polyline(ring, ship_orbit_colour, _lw(1.5), true)


## The faded colour of an orbit line, and of a marker (a body, its name).
func _fade(colour: Color) -> Color:
	return Color(colour.r, colour.g, colour.b, clampf(colour.a * line_alpha * UserSettings.number("line_brightness"), 0.0, 1.0))


## Line width times the thickness setting.
func _lw(width: float) -> float:
	return width * UserSettings.number("line_width")


## The colour of the planned course (the palette decides the hue) with an opacity.
func _course(alpha: float) -> Color:
	var colour := UserSettings.colour("course")
	return Color(colour.r, colour.g, colour.b, alpha)


func _mfade(colour: Color) -> Color:
	return Color(colour.r, colour.g, colour.b, colour.a * marker_alpha)


## Draws the view of one body (its children's orbits, the routes and the ship's orbit around it, the bodies):
## centre is where the body is on the screen, px_per_km the scale.
func _draw_scene(frame_id: String, centre: Vector2, px_per_km: float) -> void:
	var kid_ids: Array = children[frame_id]
	# (the orbits of moons can be switched off; the planets round the Sun stay)
	var show_orbits := frame_id == "sun" or UserSettings.flag("show_moon_orbits")
	for kid_id in kid_ids:
		if not show_orbits:
			break
		var segment := Kepler.segment_at(bodies[kid_id]["orbit_segments"], time_jd)
		var line := PackedVector2Array()
		for point in Kepler.orbit_points(segment, _sample_count(float(segment["semi_major_axis_km"]) * px_per_km, _half_screen(), ORBIT_SAMPLES)):
			line.append(_to_screen(point, centre, px_per_km))
		draw_polyline(line, _fade(Color(1, 1, 1, 0.25)), _lw(1.0), true)

	_draw_new_plan_flight(frame_id, centre, px_per_km)
	_draw_local_route(frame_id, centre, px_per_km)
	_draw_route_draft(frame_id, centre, px_per_km)
	_draw_ship_course(frame_id, centre, px_per_km)
	_draw_body(frame_id, centre, px_per_km)
	for kid_id in kid_ids:
		var segment := Kepler.segment_at(bodies[kid_id]["orbit_segments"], time_jd)
		_draw_body(kid_id, _to_screen(Kepler.position_at(segment, time_jd), centre, px_per_km), px_per_km)


const SHIP_MARKER_MAX_PX := 30000.0   # (B-062) the ship's triangle and name are not drawn farther than this from the origin of the screen
const SHIP_COURSE_MAX_DAYS := 200.0   # the course of a ship without a plan is drawn this far ahead at most

## (B-061) The course of the ship when there is no plan (after "Abort mission"): the rest of its transfer leg, drawn in the
## local view of the body whose space the ship is in, from the ship forwards until it leaves the view. With a plan the
## blue route of the plan is the course (_draw_local_route); in the view of the leg's own centre the ring of the leg is drawn.
func _draw_ship_course(frame_id: String, centre: Vector2, px_per_km: float) -> void:
	if not plan.is_empty() or not GameState.ship_in_transit() or GameState.ship_context_id != frame_id:
		return
	var leg: Dictionary = GameState.legs[GameState.leg_index_at(time_jd)]
	if str(leg["kind"]) != "transfer" or (str(leg["parent"]) == frame_id and not Kepler.is_hyperbolic(leg["segment"])):
		return
	var radius_km := GameState.view_radius_km(frame_id, time_jd)
	var path := PackedVector2Array()
	path.append(_to_screen(GameState.leg_rel_with_offsets(leg, frame_id, time_jd), centre, px_per_km))
	var step_seconds := 60.0
	for _k in 200:
		var t := time_jd + step_seconds / 86400.0
		if t > time_jd + SHIP_COURSE_MAX_DAYS:
			break
		var rel := GameState.leg_rel_with_offsets(leg, frame_id, t)
		path.append(_to_screen(rel, centre, px_per_km))
		if rel.length() > radius_km * 1.05:
			break
		step_seconds *= 1.12
	if path.size() > 1:
		draw_polyline(path, _fade(_course(0.9)), _lw(1.5), true)


## (0.3.1, a test) The course of the new trajectory core (Trajectory): the state of the ship flown forward with no more burns,
## drawn thin and orange next to the old lines so that the two can be compared. It starts at the ship and is drawn only in the
## view of the body whose space the ship is in or any body its course passes (points beyond the view are left out).
func _draw_new_course(frame_id: String, centre: Vector2, px_per_km: float) -> void:
	if not UserSettings.flag("show_new_course"):
		return
	var max_radius := GameState.view_radius_km(frame_id, time_jd) * 1.2
	var colour := _fade(Color(1.0, 0.55, 0.1, 0.95))
	for run: Dictionary in Trajectory.runs_for(frame_id, max_radius):
		var points: PackedVector2Array = run["pts"]
		if points.size() < 2:
			continue
		var line := PackedVector2Array()
		for point in points:
			line.append(_to_screen(point, centre, px_per_km))
		draw_polyline(line, colour, _lw(1.0), true)


## (0.3.4) The flight of a plan (since 0.3.55 every plan, also an orbit change and a rendezvous): its legs, each drawn where it lies inside the view of the body at the
## centre of the screen (the points are closer together where the course is near that body, so the bend of a flyby shows).
func _draw_new_plan_flight(frame_id: String, centre: Vector2, px_per_km: float) -> void:
	if plan.is_empty() or not plan.has("flight_legs"):   # (0.3.55) every plan has its flight in legs, also an orbit change and a rendezvous
		return
	var radius_km := GameState.view_radius_km(frame_id, time_jd) * 1.2
	var flight: Array = plan["flight_legs"]
	var colour := _fade(_course(0.9))
	for i in flight.size():
		var leg: Dictionary = flight[i]
		var t_first := float(plan["t_dep"]) if i == 0 else float(leg["t_start"])
		var t_last := float(plan["t_arr"]) if i == flight.size() - 1 else float((flight[i + 1] as Dictionary)["t_start"])
		var line := PackedVector2Array()
		var t := t_first
		var previous := Vector2.ZERO
		var have_previous := false
		var speed := 1.0   # km/s, until two points give a better value
		var step_days_last := 0.001
		for _k in 900:
			var rel := GameState.leg_rel_with_offsets(leg, frame_id, t)
			if rel.length() <= radius_km or str(leg["parent"]) == frame_id:   # (0.3.56) a leg round the body of the view is drawn whole (an orbit change)
				line.append(_to_screen(rel, centre, px_per_km))
			else:
				if line.size() > 1:
					draw_polyline(line, colour, _lw(1.5), true)
				line = PackedVector2Array()   # (0.3.56) also a single point: it must not be joined to the next one by a straight line
			if have_previous:
				speed = maxf(rel.distance_to(previous) / maxf(step_days_last * 86400.0, 1.0), 0.05)
			previous = rel
			have_previous = true
			if t >= t_last:
				break
			# (0.3.60) A leg round the body of the view has steps of 4% of its distance (the floor of 5% of the view radius made the first steps of
			# an orbit change thousands of km long, a straight chord next to the body), and the first step is the shortest (the speed is not known yet).
			var gap := rel.length() if str(leg["parent"]) == frame_id else maxf(rel.length(), 0.05 * radius_km)
			var step_days_next := clampf(0.04 * gap / speed / 86400.0, 30.0 / 86400.0, 0.25)
			if _k == 0:
				step_days_next = 30.0 / 86400.0
			step_days_last = step_days_next
			t = minf(t + step_days_next, t_last)
		if line.size() > 1:
			draw_polyline(line, colour, _lw(1.5), true)


## The parts of the planned route that lie inside the local view of a body: the escape from the body the ship
## leaves, the approach to the body it goes to, and the orbits it will have there (aerobraking passes and the
## final orbit). The path is the same one the ship follows (GameState.leg_rel_with_offsets).
## (0.3.18) The target orbit of the planner before the route is calculated: drawn round its body from the numbers of the orbit control
## (periapsis, apoapsis, offset, direction), so that it can be seen next to the moons and the other ships. The arrival will turn a circular
## orbit to the direction of the approach; an orbit with an offset keeps its axis (the offset is measured in the frame of the body).
func _draw_route_draft(frame_id: String, centre: Vector2, px_per_km: float) -> void:
	if route_draft.is_empty() or str(route_draft["target_id"]) != frame_id:
		return
	var orbit: Dictionary = route_draft["orbit"]
	var radius := float(bodies[frame_id]["radius_km"])
	var rp := maxf(radius + float(orbit["rp_alt_km"]), 1.0)
	var ra := maxf(radius + float(orbit["ra_alt_km"]), rp)
	var axis := 0.0 if OrbitControl.is_circular(rp, ra) else float(orbit["offset_deg"])
	var segment := AeroBraking._ellipse(float(bodies[frame_id]["gm_km3_s2"]), rp, ra, time_jd, axis, 0.0, int(orbit.get("dir", 1)))
	var ring := PackedVector2Array()
	for point in Kepler.orbit_points(segment, _sample_count(float(segment["semi_major_axis_km"]) * px_per_km, _half_screen(), 64)):
		ring.append(_to_screen(point, centre, px_per_km))
	draw_polyline(ring, _fade(_course(0.7)), _lw(1.0), true)


func _draw_local_route(frame_id: String, centre: Vector2, px_per_km: float) -> void:
	if plan.is_empty():
		return
	var route_colour := _fade(_course(0.9))
	if str(plan["frame"]) != frame_id:
		var transfer_leg := GameState.plan_transfer_leg(plan)
		if not transfer_leg.is_empty():
			var radius_km := GameState.view_radius_km(frame_id, time_jd)
			if str(transfer_leg.get("from_body", "")) == frame_id:
				draw_polyline(_route_points(transfer_leg, frame_id, float(plan["t_dep"]), 1.0, radius_km, centre, px_per_km), route_colour, _lw(1.5), true)
			if str(transfer_leg.get("to_body", "")) == frame_id:
				draw_polyline(_route_points(transfer_leg, frame_id, float(plan["t_arr"]), -1.0, radius_km, centre, px_per_km), route_colour, _lw(1.5), true)
	var captures: Array = plan.get("capture_legs", [])
	var follow: Dictionary = plan.get("follow_up", {})   # (0.2.18) stage 2 of a route via a planet: its transfer and its orbits are drawn too
	# (0.3.49) After "Abort mission" the plan stays until the cancelled burn: what comes from that burn on is not flown any more, so its
	# orbits (the capture orbit, stage 2) are not drawn (they stayed on the map until the ship had passed the moon).
	var abort_t := GameState.abort_pending_t
	if abort_t > 0.0:
		var kept: Array = []
		for capture_leg in captures:
			if float(capture_leg.get("t_start", 0.0)) < abort_t - 1e-6:
				kept.append(capture_leg)
		captures = kept
		follow = {}
	if not follow.is_empty():
		var follow_segment: Dictionary = follow.get("transfer_segment", {})
		if str(follow["frame"]) == frame_id and not follow_segment.is_empty() and float(follow_segment.get("semi_major_axis_km", -1.0)) > 0.0:
			var arc := PackedVector2Array()
			for point in Kepler.orbit_points(follow_segment, _sample_count(float(follow_segment["semi_major_axis_km"]) * px_per_km, _half_screen(), 64)):
				arc.append(_to_screen(point, centre, px_per_km))
			draw_polyline(arc, _fade(_course(0.6)), _lw(1.5), true)
		captures = captures + (follow.get("capture_legs", []) as Array)
	for capture_leg in captures:
		if str(capture_leg["parent"]) != frame_id:
			continue
		var ring := PackedVector2Array()
		for point in Kepler.orbit_points(capture_leg["segment"], _sample_count(float(capture_leg["segment"]["semi_major_axis_km"]) * px_per_km, _half_screen(), 64)):
			ring.append(_to_screen(point, centre, px_per_km))
		draw_polyline(ring, _fade(_course(0.7 if capture_leg["kind"] == "orbit" else 0.3)), _lw(1.0), true)


## Points of the route near one end of a transfer: sampled at growing time steps from t_origin (forwards for
## direction 1, backwards for -1) until the path leaves the view.
func _route_points(leg: Dictionary, frame_id: String, t_origin: float, direction: float, radius_km: float,
		centre: Vector2, px_per_km: float, t_last_override := -1.0) -> PackedVector2Array:
	var points := PackedVector2Array()
	var t_first := float(plan["t_dep"])
	var t_last := float(plan["t_arr"]) if t_last_override < 0.0 else t_last_override
	points.append(_to_screen(GameState.leg_rel_with_offsets(leg, frame_id, t_origin), centre, px_per_km))
	var step_seconds := 60.0
	for _k in 200:
		var t := t_origin + direction * step_seconds / 86400.0
		if t < t_first or t > t_last:
			break
		var rel := GameState.leg_rel_with_offsets(leg, frame_id, t)
		points.append(_to_screen(rel, centre, px_per_km))
		if rel.length() > radius_km * 1.05:
			break
		step_seconds *= 1.12
	return points


## Half the size of the part of the screen the map uses.
func _half_screen() -> float:
	return minf(size.x * 0.5, size.y * 0.38)


func _to_screen(position_km: Vector2, centre: Vector2, px_per_km: float) -> Vector2:
	return centre + Vector2(position_km.x, -position_km.y) * px_per_km


func _draw_body(id: String, screen_position: Vector2, px_per_km: float) -> void:
	if marker_owner.has(id) and str(marker_owner[id][0]) != current_scene:
		return   # another scene draws this body's marker
	if marker_owner_alpha.has(id):
		marker_alpha = float(marker_owner_alpha[id])
	var body: Dictionary = bodies[id]
	var true_radius_px := float(body["radius_km"]) * px_per_km
	var radius_px := maxf(MIN_BODY_RADIUS_PX, true_radius_px)
	var colour := _mfade(Color.html(body["draw_color"]))
	# Big enough to see: the sprite fades in over the coloured disc.
	var sprite_a := _place_body_sprites(id, screen_position, true_radius_px)
	if sprite_a < 1.0:
		draw_circle(screen_position, radius_px, Color(colour.r, colour.g, colour.b, colour.a * (1.0 - sprite_a)))
	if true_radius_px < RING_BELOW_PX:
		if UserSettings.flag("show_tiny_rings"):
			draw_arc(screen_position, RING_RADIUS_PX, 0.0, TAU, 32, colour, 1.5, true)
		radius_px = RING_RADIUS_PX
	var body_facilities := GameState.facilities_at(id)   # (0.5.25, Jon) one square per facility, in the colour of its type (the same as its text line)
	for n in body_facilities.size():
		var type_id := str((body_facilities[n] as Dictionary).get("type", ""))
		var icon_hex := str((GameState.facility_types[type_id] as Dictionary).get("colour", "ff9933")) if GameState.facility_types.has(type_id) else "ff9933"
		draw_rect(Rect2(screen_position + Vector2(-radius_px - 9.0 - 9.0 * n, -radius_px - 9.0), Vector2(7, 7)), _mfade(Color.html("#" + icon_hex)))
	if UserSettings.flag("show_body_names"):
		draw_string(ThemeDB.fallback_font, screen_position + Vector2(radius_px + 4.0, 5.0), body["name"],
				HORIZONTAL_ALIGNMENT_LEFT, -1, UserSettings.map_text_px(16), _mfade(Color(1, 1, 1, 0.8)))


## Asks for the sprites of a body (and its rings, snow, ...) and returns how opaque they are (0 when it is too small).
func _place_body_sprites(id: String, screen_position: Vector2, true_radius_px: float) -> float:
	var alpha := smoothstep(2.5, 7.0, true_radius_px) * marker_alpha
	if alpha <= 0.0:
		return 0.0
	var key := SpriteLibrary.body_key(id)
	if key == "":
		return 0.0
	var sprite_scale := true_radius_px / SpriteLibrary.DISC_RADIUS_PX
	# Bodies keep their orientation on the screen (tilted planets must not turn with their orbit), so the light
	# comes from the direction of the Sun on the screen.
	var sun_dir := Vector2.RIGHT
	if id != "sun":
		var to_sun := GameState.body_rel_to(id, "sun", time_jd)
		sun_dir = Vector2(to_sun.x, -to_sun.y).normalized()
	var lit := id != "sun"
	_request_sprite(key, key, screen_position, sprite_scale, sun_dir, alpha, lit)
	if id == "earth":
		# Northern winter: snow fades in when the north pole (the top of the sprite) leans away from the Sun.
		var snow := clampf(0.5 - 0.5 * sun_dir.dot(Vector2.UP), 0.0, 1.0)
		_request_sprite("bodies/earth_snow", "bodies/earth_snow", screen_position, sprite_scale, sun_dir, alpha * snow, true)
	# Lights on the night side (city lights): any body with a *_glow.png layer (Earth so far).
	var glow_key := key + "_glow"
	if not SpriteLibrary.entry(glow_key).is_empty() and not (SpriteLibrary.entry(key).get("normal") == null):
		_request_sprite(glow_key, glow_key, screen_position, sprite_scale, sun_dir, alpha, true, key)
	# Atmospheric halo: two generic white layers, added over the body, tinted per body, turned towards the Sun.
	var atmosphere := SpriteLibrary.atmosphere(id)
	if not atmosphere.is_empty():
		for layer in ["day", "twilight"]:
			var layer_key := SpriteLibrary.atmo_key("atmo_" + layer)
			if layer_key != "":
				var tint: Color = atmosphere[layer]
				var strength := float(atmosphere[layer + "_strength"])
				_request_sprite("atmo_%s_%s" % [layer, id], layer_key, screen_position, sprite_scale, sun_dir,
						alpha * strength, false, "", tint, sun_dir.angle() + deg_to_rad(ATMO_ROTATION_OFFSET_DEG))
	for ring_key in ["bodies/%s_rings" % id]:
		if not SpriteLibrary.entry(ring_key).is_empty():
			_request_sprite(ring_key, ring_key, screen_position, sprite_scale, sun_dir, alpha, false)
	return alpha / maxf(marker_alpha, 0.0001)


func _request_sprite(node_key: String, sprite_key: String, screen_position: Vector2, sprite_scale: float, sun_dir: Vector2, alpha: float, lit: bool, night_of := "", tint := Color.WHITE, rotation_rad := 0.0) -> void:
	if sprite_requests.has(node_key):
		# The same body drawn by two scenes at once: the camera body's own scene has exact positions (the others are
		# millions of pixels away and jitter in 32-bit floats), so its position wins; the opacity is the larger one.
		var earlier: Dictionary = sprite_requests[node_key]
		alpha = maxf(alpha, float(earlier["alpha"]))
		if int(earlier["rank"]) < scene_rank:
			earlier["alpha"] = alpha
			return
	sprite_requests[node_key] = {"sprite": sprite_key, "pos": screen_position, "scale": sprite_scale, "sun": sun_dir, "alpha": alpha, "lit": lit, "rank": scene_rank, "night_of": night_of, "tint": tint, "rot": rotation_rad, "additive": tint != Color.WHITE}


## The star background: the Milky Way and the stars as two additive layers behind everything, each scaled by its own
## brightness setting and slid a little as the camera moves (parallax). Nothing is drawn when the images are missing.
func _update_sky() -> void:
	if sky_nodes.is_empty():
		var created := false
		for layer: Array in SKY_LAYERS:
			var texture := SpriteLibrary.sky_texture(str(layer[0]))
			if texture == null:
				continue
			var node := Sprite2D.new()
			node.texture = texture
			node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			if str(layer[0]) == "sky_milkyway":   # (the Milky Way: a shader that also cuts the grey haze)
				var shader := Shader.new()
				shader.code = SKY_SHADER_CODE
				var shader_material := ShaderMaterial.new()
				shader_material.shader = shader
				node.material = shader_material
			else:
				var add_material := CanvasItemMaterial.new()
				add_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				node.material = add_material
			sky_nodes.append([node, str(layer[1])])
			created = true
		if not created:
			sky_nodes.append([null, ""])   # (marks the search as done)
		else:
			var sky_layer := Node2D.new()
			sky_layer.show_behind_parent = true
			add_child(sky_layer)
			move_child(sky_layer, 0)
			for entry: Array in sky_nodes:
				sky_layer.add_child(entry[0])
	var strength := UserSettings.number("parallax_strength")
	var larger := maxf(size.x, size.y)
	var limit := larger * SKY_MAX_SHIFT
	var zoom := 1.0
	if cam_body != "" and cam_scale > 0.0 and GameState.bodies.has(cam_body):
		# B-049/B-050: the shift of the sky is the displacement of the view from the place where it was last centred on a body
		# (a body and an offset from it, so it does not matter which body the camera is counted from), times a fixed rate. It
		# is zero while the view is centred, moving back moves the sky back, and a zoom to another body fades the displacement
		# out in step with the zoom, so nothing jumps when the zoom ends.
		var displacement := Vector2.ZERO
		if anim_target != "":
			if sky_last_anim_t < 0.0 or anim_t < sky_last_anim_t:
				sky_anim_d0 = sky_last_km   # a zoom (or a new one) begins: from what is shown now
			sky_last_anim_t = anim_t
			displacement = sky_anim_d0 * (1.0 - smoothstep(0.0, 1.0, clampf(anim_t, 0.0, 1.0)))
		else:
			if sky_last_anim_t >= 0.0 or not free_camera or sky_origin_body == "" or not GameState.bodies.has(sky_origin_body):
				# a zoom just ended, or the view is centred (following a body or the ship): this is the new origin
				sky_last_anim_t = -1.0
				sky_origin_body = cam_body
				sky_origin_offset = cam_offset
			else:
				displacement = GameState.body_rel_to(sky_origin_body, cam_body, time_jd) + cam_offset - sky_origin_offset
		sky_last_km = displacement
		var rate := strength * UserSettings.number("pan_parallax") * SKY_PAN_RATE
		var wanted := Vector2(-displacement.x, displacement.y) * cam_scale * rate   # (the map moves against the camera)
		sky_shift = Vector2(clampf(wanted.x, -limit, limit), clampf(wanted.y, -limit, limit))
		zoom = clampf(1.0 + strength * 0.02 * log(maxf(cam_scale, 1e-12)) / log(10.0), 0.9, 1.3)
	var shift := sky_shift if strength > 0.0 else Vector2.ZERO
	for entry: Array in sky_nodes:
		var node: Sprite2D = entry[0]
		if node == null:
			continue
		var brightness := UserSettings.number(str(entry[1]))
		node.visible = brightness > 0.0
		if node.material is ShaderMaterial:
			(node.material as ShaderMaterial).set_shader_parameter("brightness", brightness)
			(node.material as ShaderMaterial).set_shader_parameter("black_level", UserSettings.number("milkyway_black_level"))
		else:
			node.modulate = Color(brightness, brightness, brightness, 1.0)
		var image_size := maxf(node.texture.get_width(), node.texture.get_height())
		node.scale = Vector2.ONE * (larger * SKY_COVER / image_size * zoom)
		node.position = size * 0.5 + shift


## Shows the requested sprites (creating the nodes the first time) and hides the rest.
func _apply_sprites() -> void:
	if sprite_layer == null:
		sprite_layer = Node2D.new()
		sprite_layer.show_behind_parent = true
		add_child(sprite_layer)
	for node_key: String in sprite_requests:
		var request: Dictionary = sprite_requests[node_key]
		var info := SpriteLibrary.entry(str(request["sprite"]))
		if info.is_empty():
			continue
		var node: Sprite2D = sprite_nodes.get(node_key)
		if node == null:
			node = Sprite2D.new()
			node.centered = false
			node.texture = info["texture"]
			node.offset = -(info["pivot"] as Vector2)
			node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			var night_of := str(request.get("night_of", ""))
			var sprite_material: ShaderMaterial = null
			if bool(request.get("additive", false)):
				var add := CanvasItemMaterial.new()   # (halo layers add their light to the picture)
				add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				node.material = add
			if night_of != "":
				sprite_material = SpriteLibrary.night_material(SpriteLibrary.entry(night_of).get("normal") as Texture2D)   # (the lights of a body, lit by its normal map)
			else:
				sprite_material = SpriteLibrary.lit_material(info["normal"] as Texture2D)
			if sprite_material != null:
				node.set_meta("lit_material", sprite_material)
			sprite_layer.add_child(node)
			sprite_nodes[node_key] = node
		# (0.2.26a, B-064) get_meta(key, null) logs an error when the key is missing, every frame for every sprite without a lit material: ask first.
		var lit_material: ShaderMaterial = node.get_meta("lit_material") if node.has_meta("lit_material") else null
		if str(request.get("night_of", "")) != "" and lit_material == null:
			node.visible = false   # (no shader or normal map: the lights would show all round, so they are left out)
			continue
		node.visible = true
		node.position = request["pos"]
		node.scale = Vector2.ONE * float(request["scale"])
		node.rotation = float(request.get("rot", 0.0))
		var tint_colour: Color = request.get("tint", Color.WHITE)
		node.modulate = Color(tint_colour.r, tint_colour.g, tint_colour.b, float(request["alpha"]))
		if bool(request.get("additive", false)):
			pass   # (keeps its additive material)
		elif bool(request["lit"]) and lit_material != null:
			node.material = lit_material
			lit_material.set_shader_parameter("sun_dir", request["sun"])
		else:
			node.material = null
	for node_key: String in sprite_nodes:
		if not sprite_requests.has(node_key):
			(sprite_nodes[node_key] as Sprite2D).visible = false


## The attitude the ship shows: it moves towards the attitude the plan wants, but never faster than the ship can turn
## (in game time). So when a plan is aborted, or the attitude changes for any other reason, the ship turns round
## in the time a turn takes instead of jumping.
## (fixed_heading: the same rule for the turn to the fixed heading of the axis-turning burn, 0 = pointing along the
## course, 1 = at the burn heading; it has its own state.)
func _turn_towards(wanted: float, fixed_heading := false) -> float:
	var shown := fixed_shown if fixed_heading else retro_shown
	var last_jd := fixed_jd if fixed_heading else retro_jd
	var elapsed_s := (time_jd - last_jd) * 86400.0
	if last_jd < 0.0 or elapsed_s < 0.0:
		shown = wanted   # first frame, or time went backwards
	else:
		shown = move_toward(shown, wanted, GameState.rotation_rate_deg_s() / 180.0 * elapsed_s)
	if fixed_heading:
		fixed_shown = shown
		fixed_jd = time_jd
	else:
		retro_shown = shown
		retro_jd = time_jd
	return shown


## Shows the ship sprite (hull lit by the Sun, glow layer, engine flame while a burn is going on).
func _apply_ship() -> void:
	if ship_layer == null:
		ship_layer = Node2D.new()
		add_child(ship_layer)
	var info := SpriteLibrary.entry(SHIP_SPRITE)
	if info.is_empty() or ship_request.is_empty() or float(ship_request["alpha"]) <= 0.0:
		ship_layer.visible = false
		return
	if ship_node == null:
		var pivot: Vector2 = info["pivot"]
		ship_pivot_x = pivot.x
		ship_length_units = (info["texture"] as Texture2D).get_size().x
		ship_node = Sprite2D.new()
		ship_node.centered = false
		ship_node.texture = info["texture"]
		ship_node.offset = -pivot
		ship_node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		ship_node.scale = Vector2.ONE * SHIP_LENGTH_PX / (info["texture"] as Texture2D).get_size().x
		var ship_lit := SpriteLibrary.lit_material(info["normal"] as Texture2D)
		if ship_lit != null:
			ship_lit.set_shader_parameter("sun_elevation", 0.56)
			ship_node.material = ship_lit
		ship_layer.add_child(ship_node)
		if info["glow"] != null:
			var glow := Sprite2D.new()
			glow.centered = false
			glow.texture = info["glow"]
			glow.offset = -pivot
			glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			var add := CanvasItemMaterial.new()
			add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			glow.material = add
			ship_node.add_child(glow)
		var flame_info := SpriteLibrary.entry("effects/flame_vacuum")
		if not flame_info.is_empty():
			ship_flame = Sprite2D.new()
			ship_flame.centered = false
			ship_flame.texture = flame_info["texture"]
			ship_flame.offset = -(flame_info["pivot"] as Vector2)
			ship_flame.position = Vector2(-pivot.x + 12.0, 0.0)   # at the tail of the hull (the flame points left)
			ship_flame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			ship_node.add_child(ship_flame)
		var plasma_info := SpriteLibrary.entry(SHIP_PLASMA)
		if not plasma_info.is_empty():
			ship_plasma = Sprite2D.new()
			ship_plasma.centered = false
			ship_plasma.texture = plasma_info["texture"]
			ship_plasma.offset = -(plasma_info["pivot"] as Vector2)
			ship_plasma.position = Vector2((info["texture"] as Texture2D).get_size().x - pivot.x - 24.0, 0.0)   # the tip of the shock at the nose
			ship_plasma.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			var plasma_add := CanvasItemMaterial.new()
			plasma_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			ship_plasma.material = plasma_add
			ship_node.add_child(ship_plasma)
	ship_layer.visible = true
	ship_node.position = ship_request["pos"]
	ship_node.rotation = float(ship_request["angle"])
	ship_node.modulate = Color(1, 1, 1, float(ship_request["alpha"]))
	var light := float(ship_request["light"])
	var effects := UserSettings.number("effects_intensity")   # (plasma, hull glow and flame: 0 off, 1 full)
	var lit: ShaderMaterial = ship_node.material as ShaderMaterial
	if lit != null:
		lit.set_shader_parameter("sun_dir", ship_request["sun"])
		lit.set_shader_parameter("sun_strength", 1.15 * light)   # the glow layer stays as bright as it is
		lit.set_shader_parameter("ambient", 0.05 * light)
		lit.set_shader_parameter("heat", float(ship_request["heat"]) * effects)
		lit.set_shader_parameter("heat_dir", Vector2.RIGHT.rotated(-PI * float(ship_request["retro"])))   # the way the flow comes, in the hull's own space
	else:
		ship_node.self_modulate = Color(light, light, light, 1.0)
	if ship_plasma != null:
		var heat := float(ship_request["heat"]) * effects
		var tail_first := float(ship_request["retro"]) > 0.5
		ship_plasma.rotation = PI if tail_first else 0.0   # the shock is in front: at the tail (the heat shield) when flying tail first
		ship_plasma.position = Vector2(-ship_pivot_x + 24.0, 0.0) if tail_first else Vector2(ship_length_units - ship_pivot_x - 24.0, 0.0)
		ship_plasma.visible = heat > 0.01
		ship_plasma.modulate = Color(1, 1, 1, heat)
		ship_plasma.scale = Vector2.ONE * (1.0 + 0.5 * heat) * Vector2(1.0 + 0.05 * sin(Time.get_ticks_msec() * 0.04), 1.0)
	if ship_flame != null:
		var burn := int(ship_request["burn"])
		var retro_now := float(ship_request["retro"])
		# The flame only burns once the ship has turned the right way round (prograde: nose first, retrograde: tail first).
		ship_flame.visible = effects > 0.01 and ((burn == 1 and retro_now < 0.05) or (burn < 0 and retro_now > 0.95) or burn == 2)   # (2: the axis-turning burn, at its fixed heading)
		ship_flame.modulate = Color(1, 1, 1, effects)
		ship_flame.scale = Vector2(1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.03), 1.0)


## How brightly the Sun lights the ship: 1 in daylight, SHIP_SHADOW_LIGHT in the shadow of the body it orbits
## (a cylinder shadow with a soft edge).
func _ship_light(orbited: String) -> float:
	if orbited == "sun":
		return 1.0
	var radius := float(bodies[orbited]["radius_km"])
	var rel := GameState.ship_rel(orbited, time_jd)
	var to_sun := GameState.body_rel_to(orbited, "sun", time_jd).normalized()
	var along := rel.dot(to_sun)
	if along >= 0.0:
		return 1.0
	var off_axis := (rel - to_sun * along).length()
	# The edge gets softer the farther the ship is from the body (not exact, but more comfortable to look at):
	# sharp (2% of the radius) close to the surface, up to 62% of the radius three radii above it.
	var altitude := maxf(rel.length() - radius, 0.0)
	var softness := radius * (0.02 + 0.6 * clampf(altitude / (3.0 * radius), 0.0, 1.0))
	var shadow := smoothstep(-softness, softness, radius - off_axis)
	return lerpf(1.0, SHIP_SHADOW_LIGHT, shadow)


## (0.4.24) Android back button: one step back. In this order: a calculation in progress is cancelled (see _finish_cancelled_calculation); the dialog of an event is closed; an open
## confirmation dialog is closed; a text or number box that is being edited is ended; the planner (a route draft or a plan that is not launched) is
## cancelled; otherwise the game goes back to the menu.
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if _plan_thread != null:
		if not _calc_cancelled:
			_calc_cancelled = true
			_calc_close_planner = plan.is_empty()   # no plan yet: the planner closes with the calculation
			TransferSolver.cancel_requested = true
			if is_instance_valid(_calc_overlay):
				_calc_overlay.show_cancelling()
		return
	if is_instance_valid(event_dialog):
		_on_event_closed()
		return
	if is_instance_valid(route_dialog) and route_dialog.visible:
		route_dialog.hide()
		return
	for dialog: ConfirmationDialog in [launch_dialog, lock_dialog, transfer_dialog, abort_dialog]:
		if is_instance_valid(dialog) and dialog.visible:
			dialog.hide()
			return
	if AndroidBack.end_edit(get_viewport()):
		return
	if not route_draft.is_empty() or (not plan.is_empty() and not bool(plan["committed"])):
		_cancel_plan()
		return
	_goto("res://menu.tscn")
