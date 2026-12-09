extends CanvasLayer
## Analogue steering under the left thumb, labelled Brake/Boost under the right.
## Ride and Pause remain in the header. Pinch fingers never include owned controls.
## Touch strength is preserved through the shared action map; Controls also reads
## the radially filtered vector directly so fine movement has only one deadzone.

signal ride_pressed
signal pause_pressed
signal zoom_changed(amount: float)
signal footprint_changed(height: float)
## The window changed size or orientation, so the display safe area may have
## moved and the owner should re-measure it.
signal safe_area_dirty

const DEAD_ZONE := 0.12  # of the stick radius; a thumb is not a joystick
const STICK_RADIUS := 156.0  # at DESIGN size; scales with the screen
const KNOB_SIZE := 96.0
## Margin baked into each pad box beyond its visible circle: one on each side of
## both pads. Referenced by the width budget as well as the layout, so the two
## cannot drift apart and let the pads overlap.
const PAD_BOX_PAD := 30.0
## The D-pad is a square of four 44-unit cells drawn inside the same pad box the
## stick used, so both fit the layout without moving anything else. A cell is
## the whole hit target - the thumb is never asked to be precise.
const DPAD_CELLS := 2
## Actions this layer has pressed itself. Without this the layer cannot tell its
## own held action from a keyboard's, and releases both - which is why a key
## press did nothing while the touch pads were on screen.
var _holding := {}

## Which directions the thumb currently holds. A D-pad takes diagonals by
## sitting on the corner between two cells, which is how every handheld does it.
var _dpad := {}
const ACTION_BUTTON := 88.0
const TURBO_SIZE := 104.0
## Reference geometry used only during construction; responsive layout follows. Its radius is a
## share of the stick radius so the two pads read as a matched pair, and the
## three buttons are laid out on an arc inside it. This replaced a square
## cluster whose buttons sat in a column and spilled outside the wheel arc.
const RIGHT_PAD_SHARE := 1.06
## Distance of each button's centre from the disc centre, as a share of the
## disc radius. Ride and pause sit on the upper arc, turbo low and centred where
## a thumb naturally falls. The three are placed as a cluster inside the rim
## rather than in two rows: two rows put the upper pair too close together to
## fit a thumb-sized button between them.
const RIGHT_RING := 0.46
const PINCH_MIN := 0.55
const PINCH_MAX := 1.8

var _stick_base: Control
var _stick_knob: Control
var _stick_finger := -1
var _stick_vec := Vector2.ZERO
var _turbo: Control
var _turbo_finger := -1
var _brake: Control
var _brake_finger := -1
var _ride: Control
var _pause: Control

## Pinch zoom state: two fingers that did not start on a pad.
var _pinch_a := -1
var _pinch_b := -1
var _pinch_from := 0.0      ## finger separation when the pinch began
var _pinch_start_zoom := 1.0

## Where each live finger is, keyed by touch index.
var _fingers := {}

## Frames a pad stays "held" after its last touch event. This is NOT the main
## lost-release guard (that is the engine-state check below): a thumb resting
## still may send no events for a while, so this only exists to stop an action
## re-pressing forever if the action itself has gone.

## The engine drops every pressed action on window blur / app switch. We cannot
## see that happen, but we can notice it: if our stick is deflected and the
## action it drives has silently gone away, the release was lost.
var _lost_release_seen := false
## Frames a pad has been held without being let go. See STUCK_LIMIT_FRAMES.
var _stick_live_frames := 0
var _turbo_live_frames := 0
## ~60 seconds at 60fps. Only a lost release reaches this; a resting thumb is
## re-anchored by any touch event, so normal play never comes close.
const STUCK_LIMIT_FRAMES := 3600

## Pads are laid out against this reference resolution, then scaled by whichever
## axis needs the most growth so they stay thumb-sized on a small phone screen
## and do not swamp a tablet.
const DESIGN := Vector2(1600.0, 900.0)
var _scale := 1.0

## "stick" or "dpad". The stick is the default: on a phone it doubles as the
## place the thumb already rests, and the analogue travel is what makes the
## courier feel continuous rather than stepped. The D-pad is kept because the
## tests exercise both paths and it is still the crispest option for a mouse.
var input_mode := "stick"

## Camera zoom, mirrored from the game so a pinch can scale from it.
var camera_zoom := 1.0
## Optional live getter, set by the game: a pinch anchors on the rig's real
## value rather than this mirror, which can be a frame behind.
var live_zoom := Callable()

## Godot turns every finger into a mouse click too (emulate_mouse_from_touch),
## which would fire each pad twice on a phone. Remember the last real touch and
## drop the mouse event that mirrors it.
var _last_touch_ms := -1000
var _last_touch_pos := Vector2.ZERO
const TOUCH_ECHO_MS := 120


func _ready() -> void:
	layer = 11  # Above the HUD (10), below the pause overlay (20).
	get_viewport().size_changed.connect(_on_viewport_resized)
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.make_theme()
	add_child(root)

	_stick_base = Control.new()
	_stick_base.name = "Stick"
	_stick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pad := STICK_RADIUS * 2 + 20
	_stick_base.custom_minimum_size = Vector2(pad, pad)
	_stick_base.size = _stick_base.custom_minimum_size
	_stick_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_stick_base.offset_left = 26
	_stick_base.offset_right = 26 + pad
	_stick_base.offset_top = -26 - pad
	_stick_base.offset_bottom = -26
	_stick_base.pivot_offset = Vector2(pad, pad) * 0.5
	_stick_base.draw.connect(_draw_stick_base)
	root.add_child(_stick_base)

	_stick_knob = Control.new()
	_stick_knob.name = "Knob"
	_stick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stick_knob.custom_minimum_size = Vector2(KNOB_SIZE, KNOB_SIZE)
	_stick_knob.size = _stick_knob.custom_minimum_size
	_stick_knob.pivot_offset = _stick_knob.size * 0.5
	_stick_knob.draw.connect(_draw_knob)
	_stick_base.add_child(_stick_knob)
	_center_knob()

	# Shared group for the thumb buttons and the two independent header actions.
	var cluster := Control.new()
	cluster.name = "Cluster"
	cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := (STICK_RADIUS * RIGHT_PAD_SHARE) * 2.0
	cluster.custom_minimum_size = Vector2(box, box)
	cluster.size = Vector2(box, box)
	cluster.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	cluster.offset_left = -box - 26
	cluster.offset_right = -26
	cluster.offset_top = -box - 26
	cluster.offset_bottom = -26
	cluster.draw.connect(_draw_cluster.bind(cluster))
	root.add_child(cluster)

	_turbo = _action_button(TURBO_SIZE)
	_turbo.name = "Turbo"
	_turbo.draw.connect(_draw_turbo.bind(_turbo))
	cluster.add_child(_turbo)
	_brake = _action_button(TURBO_SIZE)
	_brake.name = "Brake"
	_brake.draw.connect(_draw_brake.bind(_brake))
	cluster.add_child(_brake)

	_ride = _action_button(ACTION_BUTTON)
	_ride.name = "Ride"
	_ride.draw.connect(_draw_ride.bind(_ride))
	cluster.add_child(_ride)

	_pause = _action_button(ACTION_BUTTON)
	_pause.name = "Pause"
	_pause.draw.connect(_draw_pause.bind(_pause))
	cluster.add_child(_pause)
	# Position the buttons once at design scale, so the layout is correct even if
	# _apply_scale declines to run (a headless harness window, or a resize in
	# progress). _apply_scale re-runs this with the real scale when it can.
	_layout_pads()
	_apply_scale()


## Size the pads for the screen, then re-anchor everything from one place so the
## drawn layout and the hit-test can never disagree.
## Size the pads relative to the *screen*, not to the design canvas.
##
## With a stretch canvas a 390x844 phone gets a 1600x3462 viewport, so any size
## fixed in canvas units lands a quarter of the size it should be. Measure
## against the real window instead (on the web that is in device pixels, so a
## fraction of it is a fraction of the physical screen on any device).
##
## PAD_SCREEN_SHARE is the stick's diameter as a share of the short screen side.
const PAD_SCREEN_SHARE := 0.32
## The pads sit *above* the bottom edge rather than touching it. Anchored flush
## to the bottom, a browser's dynamic toolbar, an iOS home indicator or the
## rounded corner of a phone clips them - and on the web the canvas is the full
## window, so "flush to the canvas" is not "flush to the visible screen".
## As a share of the short screen side so it scales with the device.
const BOTTOM_LIFT := 0.04
const MIN_PIXELS_PER_UNIT := 0.05
const MAX_SCALE_LIMIT := 2.6
## Comfortable touch target, in window pixels. 48 is the hard accessibility
## floor; aiming at 64 gives a thumb something to hit without looking, which is
## what "the buttons are too small" actually means.
const MIN_TARGET_PX := 64.0
## Canvas units -> window pixels, remembered for the layout.
var _per_unit := 1.0
## Canvas units to keep clear at the bottom for the dynamic window / home
## indicator. Set by the game from the real display safe area.
var safe_bottom := 0.0


## Canvas units -> real screen pixels. Exposed for the tests, which run in a
## 64x64 headless window and cannot otherwise assert anything about physical
## size.
func pixels_per_unit() -> float:
	return _per_unit
const MAX_STICK := 260.0   # design diameter in px


func _apply_scale() -> void:
	var win := get_window().size
	var vis := get_viewport().get_visible_rect().size
	if vis.x <= 1.0 or vis.y <= 1.0:
		return
	var per_unit := minf(float(win.x) / vis.x, float(win.y) / vis.y)
	if per_unit < MIN_PIXELS_PER_UNIT:
		per_unit = 1.0 # Stable fallback for headless tests and transient resizes.
	var density := 1.0 if DisplayServer.get_name() == "headless" else maxf(1.0, DisplayServer.screen_get_scale())
	Controls.touch_density = density
	var metrics := layout_metrics(vis * per_unit, density)
	var diameter: float = metrics.stick
	if input_mode == "dpad":
		diameter = maxf(diameter, 192.0 * density)
	_per_unit = per_unit
	_scale = diameter / ((STICK_RADIUS * 2.0 + PAD_BOX_PAD) * per_unit)
	_layout_pads()


## A window resize or an orientation flip can change both the scale and the
## safe area (the home indicator moves to the side), so refresh the layout and
## ask the owner to re-measure the inset.
func _on_viewport_resized() -> void:
	_apply_scale()
	safe_area_dirty.emit()


## The gap left between the two pads, so two thumbs do not collide in the
## middle of a narrow screen.
func _pad_gutter(vis: Vector2) -> float:
	return minf(vis.x, vis.y) * 0.02


## Re-run the layout, e.g. after safe_bottom changes.
func relayout() -> void:
	_apply_scale()


## How far off the bottom edge the pads stand, in canvas units: the larger of a
## share of the short side and whatever the display reports as unsafe.
func _bottom_lift() -> float:
	var vis := get_viewport().get_visible_rect().size
	var share := minf(vis.x, vis.y) * BOTTOM_LIFT
	return maxf(share, safe_bottom)


func _layout_pads() -> void:
	if _stick_base == null:
		return
	var pad := (STICK_RADIUS * 2.0 + PAD_BOX_PAD) * _scale
	var pixel := Controls.touch_density / maxf(_per_unit, 0.001)
	var vis := get_viewport().get_visible_rect().size
	var margin := maxf(12.0 * pixel, minf(vis.x, vis.y) * 0.051)
	var lift := maxf(12.0 * pixel, _bottom_lift())
	_stick_base.custom_minimum_size = Vector2.ONE * pad
	_stick_base.size = Vector2.ONE * pad
	_stick_base.offset_left = margin
	_stick_base.offset_right = margin + pad
	_stick_base.offset_top = -lift - pad
	_stick_base.offset_bottom = -lift
	_stick_base.pivot_offset = _stick_base.size * 0.5
	_stick_knob.custom_minimum_size = Vector2(KNOB_SIZE, KNOB_SIZE) * _scale
	_stick_knob.size = _stick_knob.custom_minimum_size
	_center_knob()
	# Only Brake and Boost live under the right thumb. Ride/Pause sit in the
	# header. Children may draw outside this mouse-ignoring group; no large pad.
	var cluster: Control = _pause.get_parent()
	var side := 64.0 * pixel
	var gap := 10.0 * pixel
	var box := Vector2(side * 2.0 + gap, side)
	cluster.custom_minimum_size = box
	cluster.size = box
	cluster.offset_left = -box.x - margin
	cluster.offset_right = -margin
	cluster.offset_top = -lift - box.y
	cluster.offset_bottom = -lift
	for button in [_brake, _turbo]:
		button.custom_minimum_size = Vector2.ONE * side
		button.size = Vector2.ONE * side
		button.position = Vector2.ZERO if button == _brake else Vector2(side + gap, 0)
		button.queue_redraw()
	var toolbar_side := 48.0 * pixel
	var toolbar_gap := 8.0 * pixel
	var header_y := margin - (vis.y - lift - box.y)
	for button in [_ride, _pause]:
		button.custom_minimum_size = Vector2.ONE * toolbar_side
		button.size = Vector2.ONE * toolbar_side
		var x := box.x - toolbar_side if button == _pause else box.x - toolbar_side * 2.0 - toolbar_gap
		button.position = Vector2(x, header_y)
		button.queue_redraw()
	cluster.queue_redraw()
	_stick_base.queue_redraw()
	footprint_changed.emit(pad_height())


func vis_width() -> float:
	return get_viewport().get_visible_rect().size.x


## How tall the pads stand off the bottom of the screen, in canvas units.
func pad_height() -> float:
	if _stick_base == null:
		return 0.0
	return _stick_base.size.y + PAD_BOX_PAD * _scale + _bottom_lift()


## Screen-space centre of the stick, from the control itself rather than from
## constants, so a scaled or re-anchored layout cannot desync the hit test.
func stick_centre() -> Vector2:
	return _stick_base.get_global_transform_with_canvas() * (_stick_base.size * 0.5)


## The radius the player sees, and the radius the knob may travel. Derived from
## the control box (which includes the margin) rather than from STICK_RADIUS, so
## the drawn rim and the knob's limit are the same circle - a knob flung to the
## edge cannot leave the ring it is sitting in.
func stick_radius() -> float:
	if _stick_base == null or _stick_base.size.x <= 0.0:
		return STICK_RADIUS * _scale
	return _stick_base.size.x * 0.5


# --- input -----------------------------------------------------------------

## Entry point the game can call directly (tests, and any platform that hands
## us input before the canvas has focus). Normal play arrives through `_input`.
## Kept because a CanvasLayer's `_input` is skipped while the window is unfocused
## and a first finger can land in that gap.
func feed(event: InputEvent) -> void:
	_input(event)


## Window blur / app switch: the finger release may never arrive, so let go of
## every pad now. Without this the stick keeps driving the courier.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		release_all()


## Drop every held pad and finger, and release the actions they were driving.
func release_all() -> void:
	_stick_finger = -1
	_turbo_finger = -1
	_brake_finger = -1
	Controls.touch_active = false
	Controls.touch_vector = Vector2.ZERO
	_stick_vec = Vector2.ZERO
	_stick_live_frames = 0
	_turbo_live_frames = 0
	_fingers.clear()
	for action in _holding:
		Input.action_release(action)
	_holding.clear()
	_pinch_a = -1
	_pinch_b = -1
	_ride.set_meta("held", false)
	_ride.queue_redraw()
	_pause.set_meta("held", false)
	_pause.queue_redraw()
	_turbo.set_meta("held", false)
	_turbo.queue_redraw()
	if _brake != null:
		_brake.set_meta("held", false)
		_brake.queue_redraw()
	if _stick_knob != null:
		_center_knob()
	for action in ["move_left", "move_right", "move_up", "move_down", "turbo", "brake"]:
		if Input.is_action_pressed(action):
			Input.action_release(action)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_pointer(event)
	elif event is InputEventMouseButton or event is InputEventMouseMotion:
		_pointer(event)


func _pointer(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event is InputEventScreenTouch:
			# Press and release both matter: the emulated click arrives for each.
			_last_touch_ms = Time.get_ticks_msec()
			_last_touch_pos = (event as InputEventScreenTouch).position
		elif event is InputEventScreenDrag:
			_last_touch_ms = Time.get_ticks_msec()
			_last_touch_pos = (event as InputEventScreenDrag).position
		if _gesture(event):
			return
	elif event is InputEventMouseButton or event is InputEventMouseMotion:
		if _is_touch_echo(event):
			return
		if _mouse_gesture(event):
			return

	var pos := Vector2.ZERO
	var pressed := false
	var index := 0
	if event is InputEventScreenTouch:
		index = (event as InputEventScreenTouch).index
		pos = (event as InputEventScreenTouch).position
		pressed = (event as InputEventScreenTouch).pressed
	elif event is InputEventScreenDrag:
		index = (event as InputEventScreenDrag).index
		pos = (event as InputEventScreenDrag).position
		pressed = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		index = 0
		pos = mb.position
		pressed = mb.pressed
	elif event is InputEventMouseMotion:
		if _stick_finger < 0 and _turbo_finger < 0 and _brake_finger < 0:
			return
		index = 0
		pos = (event as InputEventMouseMotion).position
		pressed = true
	# A button fires on the press that starts a finger on it, never on a drag
	# that happens to pass over it.
	var is_press := (event is InputEventScreenTouch or event is InputEventMouseButton) and pressed

	# Stick.
	if _stick_finger == index or (_stick_finger < 0 and is_press and _hit_stick(pos)):
		if pressed:
			_stick_finger = index
			_update_stick(pos)
		else:
			_release_stick()
		return

	# Turbo.
	if _turbo_finger == index or (_turbo_finger < 0 and is_press and _hit(_turbo, pos)):
		if pressed:
			_turbo_finger = index
			_turbo.set_meta("held", true)
			_turbo.queue_redraw()
		else:
			_turbo_finger = -1
			_turbo.set_meta("held", false)
			_turbo.queue_redraw()
		return

	if _brake_finger == index or (_brake_finger < 0 and is_press and _hit(_brake, pos)):
		_brake_finger = index if pressed else -1
		_brake.set_meta("held", pressed)
		_brake.queue_redraw()
		return

	if is_press and _hit(_ride, pos):
		_ride.set_meta("held", true)
		_ride.queue_redraw()
		ride_pressed.emit()
		_flash(_ride)
	elif is_press and _hit(_pause, pos):
		_pause.set_meta("held", true)
		_pause.queue_redraw()
		pause_pressed.emit()
		_flash(_pause)


## True when this mouse event is Godot's echo of a finger we just handled.
func _is_touch_echo(event: InputEvent) -> bool:
	if Time.get_ticks_msec() - _last_touch_ms > TOUCH_ECHO_MS:
		return false
	var pos := (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventMouseMotion).position
	return pos.distance_to(_last_touch_pos) < 48.0


## Mouse wheel over the city zooms, so the pads are usable (and testable) on a
## desktop. Kept separate from the touch machine below.
func _mouse_gesture(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_changed.emit(clampf(camera_zoom + 0.08, PINCH_MIN, PINCH_MAX))
			return true
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_changed.emit(clampf(camera_zoom - 0.08, PINCH_MIN, PINCH_MAX))
			return true
	return false


## Two-finger pinch to zoom. Fingers that land on a pad belong to that pad, so
## steering with one thumb never blocks a pinch with the other.
##
## No two-finger tap gesture: a pinch that barely moves would read as a tap and
## pause the run by accident. Pause has its own button.
func _gesture(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _on_pad(st.position):
				return false
			_fingers[st.index] = st.position
			if _pinch_a < 0 and _fingers.size() >= 2:
				_start_pinch()
			# A lone finger on the city does nothing; a second one makes a pinch.
			return _pinch_a >= 0
		if not _fingers.has(st.index):
			return false
		_fingers.erase(st.index)
		if st.index == _pinch_a or st.index == _pinch_b or _fingers.size() < 2:
			_end_pinch()
		return true

	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _fingers.has(sd.index):
			return false
		_fingers[sd.index] = sd.position
		if _pinch_a < 0 and _fingers.size() >= 2:
			_start_pinch()
		if _pinch_a >= 0 and (sd.index == _pinch_a or sd.index == _pinch_b):
			_apply_pinch()
		return true  # a finger sliding over the city is still not the stick
	return false


func _start_pinch() -> void:
	var keys := _fingers.keys()
	_pinch_a = int(keys[0])
	_pinch_b = int(keys[1])
	_pinch_from = (_fingers[_pinch_a] as Vector2).distance_to(_fingers[_pinch_b] as Vector2)
	# Anchor from the rig's live value: `camera_zoom` may be a frame behind.
	_pinch_start_zoom = live_zoom.call() if live_zoom.is_valid() else camera_zoom


## Absolute zoom target, scaled from the finger separation at pinch start.
## The camera rig clamps to its own 0.55-1.8 range.
func _apply_pinch() -> void:
	if not _fingers.has(_pinch_a) or not _fingers.has(_pinch_b):
		return
	var d := (_fingers[_pinch_a] as Vector2).distance_to(_fingers[_pinch_b] as Vector2)
	if _pinch_from < 8.0:
		return
	zoom_changed.emit(clampf(_pinch_start_zoom * (d / _pinch_from), PINCH_MIN, PINCH_MAX))


## One finger lifted: stop pinching. Only fingers that are genuinely still
## down may start the next pinch: a stale entry would let a single finger
## drag become a phantom pinch and move the camera on its own.
func _end_pinch() -> void:
	_pinch_a = -1
	_pinch_b = -1
	var down := _fingers.duplicate()
	_fingers.clear()
	for key in down:
		if not _pad_owns(int(key)):
			_fingers[key] = down[key]


## True when a live finger at this index is steering or holding a pad.
func _pad_owns(index: int) -> bool:
	return index == _stick_finger or index == _turbo_finger or index == _brake_finger


func _on_pad(pos: Vector2) -> bool:
	if _hit_stick(pos):
		return true
	if _hit(_turbo, pos) or _hit(_brake, pos) or _hit(_ride, pos) or _hit(_pause, pos):
		return true
	# Anywhere inside the right-hand disc belongs to that pad, so a finger
	# resting between the buttons does not start a camera pinch.
	var cluster: Control = _pause.get_parent() if _pause != null else null
	if cluster != null:
		var local := cluster.get_global_transform_with_canvas().affine_inverse() * pos
		var r := minf(cluster.size.x, cluster.size.y) * 0.5
		return local.distance_to(cluster.size * 0.5) <= r
	return false


## Hit test in the control's own space, so anchors, scaling and any canvas
## transform are accounted for automatically. A generous margin makes the small
## buttons forgiving on a real thumb.
func _hit(control: Control, pos: Vector2) -> bool:
	if control == null:
		return false
	var local := control.get_global_transform_with_canvas().affine_inverse() * pos
	var r := Rect2(Vector2.ZERO, control.size).grow(10.0 * _scale)
	return r.has_point(local)


func _hit_stick(pos: Vector2) -> bool:
	# The D-pad takes the whole pad square, including the diagonals between
	# cells; the stick only takes its ring.
	var box := pad_rect()
	if input_mode == "dpad":
		return box.has_point(pos)
	# A generous rim makes the stick forgiving, but it stays a circle: a thumb
	# in the corner of the square is not on the stick and must fall through to
	# the camera (pinch/zoom) instead of being swallowed.
	return pos.distance_to(stick_centre()) <= stick_radius() + 24.0 * _scale


## The pad's square, in canvas space.
func pad_rect() -> Rect2:
	if _stick_base == null:
		return Rect2()
	return Rect2(stick_centre() - Vector2.ONE * stick_radius(), Vector2.ONE * stick_radius() * 2.0)


## Every D-pad button as a rect, in the pad's local space. Shared by the drawing
## and the hit test so what you see is exactly what you can press.
func dpad_rects() -> Dictionary:
	var side: float = _stick_base.size.x if _stick_base != null else STICK_RADIUS * 2.0
	var cell := side * 0.5
	var c := Vector2.ONE * side * 0.5
	var half := cell * DPAD_FILL
	var out := {}
	for d in [["move_up", Vector2(0, -1)], ["move_down", Vector2(0, 1)],
			["move_left", Vector2(-1, 0)], ["move_right", Vector2(1, 0)]]:
		var centre: Vector2 = c + (d[1] as Vector2) * cell * DPAD_REACH
		out[d[0]] = Rect2(centre - Vector2.ONE * half, Vector2.ONE * half * 2.0)
	return out


## Directions held by a thumb at `pos` on the D-pad. Cardinal cells plus the
## corners between them, so sliding a thumb round the pad steers continuously.
func dpad_dirs(pos: Vector2) -> Dictionary:
	var box := pad_rect()
	if not box.has_point(pos):
		return {}
	# Work in the pad's local square, which is what the rects are expressed in.
	var local := pos - box.position
	var out := {}
	for action in dpad_rects():
		if (dpad_rects()[action] as Rect2).has_point(local):
			out[action] = true
	if not out.is_empty():
		return out
	# Between the buttons: the nearest one still steers, so a thumb resting in
	# the middle of the cross does something rather than nothing, and sliding
	# across a gutter never stalls.
	var u := (local / maxf(box.size.x, 0.001)) * 2.0 - Vector2.ONE
	if absf(u.x) < D_PAD_EDGE and absf(u.y) < D_PAD_EDGE:
		if not _dpad.is_empty():
			return _dpad.duplicate()
		return {}
	if absf(u.x) > absf(u.y):
		out["move_left" if u.x < 0.0 else "move_right"] = true
	else:
		out["move_up" if u.y < 0.0 else "move_down"] = true
	return out


## The D-pad needs no dead zone in the analogue sense; this is just the size of
## the neutral centre so a touch right on the middle does not jitter.
const D_PAD_EDGE := 0.26
## Each arrow button's size as a fraction of the pad's half-size, and how far its
## centre sits from the middle. These two are what stop the four buttons from
## overlapping: with 0.76 the boxes piled on top of each other in the middle and
## read as one block with three seams through it.
## Each arrow is a separate box in a cross. Clearing the *perpendicular* pairs
## too needs REACH - FILL > FILL, i.e. REACH > 2*FILL; at 0.66/0.50 the top and
## left boxes still overlapped by a third of a cell in the corner. 0.70/0.30
## leaves a 0.10-cell gutter on both axes, so the four read as four buttons.
## Closing the cross too far makes neighbours touch: at REACH exactly 2*FILL the
## gutter is zero, and at 0.64 it is 6 CSS px, which is too tight to read. 0.66
## leaves a clear 18 px gutter on a phone while needing a smaller pad than 0.70.
const DPAD_FILL := 0.30
const DPAD_REACH := 0.66


func _update_stick(pos: Vector2) -> void:
	if input_mode == "dpad":
		_dpad = dpad_dirs(pos)
		return
	var r := stick_radius()
	var v := pos - stick_centre()
	if v.length() > r:
		v = v.normalized() * r
	_stick_knob.position = _stick_base.size * 0.5 - _stick_knob.size * 0.5 + v
	var raw := v / r
	var dead := float(GameState.settings.get("stick_deadzone", 0.22))
	var magnitude := raw.length()
	_stick_vec = raw.normalized() * clampf((magnitude - dead) / (1.0 - dead), 0.0, 1.0) if magnitude > dead else Vector2.ZERO
	Controls.touch_active = _stick_finger >= 0
	Controls.touch_vector = _stick_vec


## The action the current deflection is driving, if any.
func _stick_action() -> String:
	if _stick_vec.y < -0.001:
		return "move_up"
	if _stick_vec.y > 0.001:
		return "move_down"
	if _stick_vec.x < -0.001:
		return "move_left"
	if _stick_vec.x > 0.001:
		return "move_right"
	return ""


func _release_stick() -> void:
	for action in ["move_left", "move_right", "move_up", "move_down"]:
		if _holding.has(action):
			_holding.erase(action)
			Input.action_release(action)
	Controls.touch_active = false
	Controls.touch_vector = Vector2.ZERO
	_stick_finger = -1
	_stick_live_frames = 0
	_stick_vec = Vector2.ZERO
	_dpad.clear()
	_center_knob()


func _center_knob() -> void:
	_stick_knob.position = _stick_base.size * 0.5 - _stick_knob.size * 0.5
	_stick_knob.queue_redraw()


func _flash(control: Control) -> void:
	var tw := create_tween()
	tw.tween_callback(func(): control.set_meta("held", false); control.queue_redraw()).set_delay(0.09)


func _process(_delta: float) -> void:
	# Touch events do not arrive while a thumb rests still, so nothing here may
	# expire on a timer: a finger we still hold is live however long it holds.
	#
	# Note on lost releases: `Input.action_press` state survives until it is
	# explicitly released (`release_pressed_events()` only clears API-pressed
	# states for joypad-only actions), so a dropped `touchend` cannot leave the
	# action down by itself. The guards here are for the opposite case: a release
	# that never arrives, which would otherwise keep re-pressing forever.
	if _stick_finger >= 0:
		_stick_live_frames += 1
	if _turbo_finger >= 0:
		_turbo_live_frames += 1
	var stick_live := _stick_finger >= 0
	var want := {
		"move_left": false, "move_right": false,
		"move_up": false, "move_down": false,
		"turbo": _turbo_finger >= 0,
		"brake": _brake_finger >= 0,
	}
	if input_mode == "dpad":
		for action in _dpad:
			want[action] = stick_live and _dpad[action]
	else:
		want["move_left"] = stick_live and _stick_vec.x < -0.001
		want["move_right"] = stick_live and _stick_vec.x > 0.001
		want["move_up"] = stick_live and _stick_vec.y < -0.001
		want["move_down"] = stick_live and _stick_vec.y > 0.001
	Controls.touch_active = stick_live
	Controls.touch_vector = _stick_vec if input_mode == "stick" else Vector2(float(want["move_right"]) - float(want["move_left"]), float(want["move_down"]) - float(want["move_up"])).limit_length()
	for action in want:
		if want[action]:
			var strength := 1.0
			if input_mode == "stick" and action in ["move_left", "move_right"]:
				strength = absf(_stick_vec.x)
			elif input_mode == "stick" and action in ["move_up", "move_down"]:
				strength = absf(_stick_vec.y)
			Input.action_press(action, strength)
			_holding[action] = true
		elif _holding.has(action):
			# Only release what we pressed. Releasing an action we merely
			# noticed being down would cancel the keyboard.
			_holding.erase(action)
			Input.action_release(action)

	# Last-resort guard. If a release never arrives, the layer would drive the
	# courier forever with no finger on the stick. Focus loss is handled
	# explicitly by release_all(); this covers a release swallowed while the app
	# stayed focused. It is deliberately long: a thumb can rest still for a
	# while, and dropping the stick under a player's thumb is far worse than
	# letting them stop driving a moment late.
	if _stick_live_frames > STUCK_LIMIT_FRAMES:
		_lost_release_seen = true
		_release_stick()
	if _turbo_live_frames > STUCK_LIMIT_FRAMES:
		_turbo_finger = -1
		_turbo.set_meta("held", false)
		_turbo.queue_redraw()


# --- buttons ---------------------------------------------------------------

func _action_button(size: float) -> Control:
	var b := Control.new()
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.custom_minimum_size = Vector2(size, size)
	b.size = b.custom_minimum_size
	b.pivot_offset = b.size * 0.5
	b.set_meta("held", false)
	return b


# --- drawing ---------------------------------------------------------------

func _draw_stick_base() -> void:
	if input_mode == "dpad":
		_draw_dpad(_stick_base)
		return
	var c := _stick_base.size * 0.5
	var r := stick_radius()
	_stick_base.draw_circle(c, r, Color(0.12, 0.10, 0.16, 0.34))
	_stick_base.draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.55), 6.0 * _scale, true)
	# Cardinal ticks just inside the rim: they mark the four directions without
	# reading as four separate buttons, which is what made the D-pad look like
	# a cross rather than a joystick.
	for i in 4:
		var a := TAU * float(i) / 4.0 - PI * 0.5
		var dir := Vector2(cos(a), sin(a))
		_stick_base.draw_line(c + dir * (r - 26.0 * _scale), c + dir * (r - 9.0 * _scale), Color(1, 1, 1, 0.42), 4.0 * _scale)


## Four arrow cells in a ring, lit while held. Drawn from the same square the
## hit test uses, so what you see is exactly what you can press - including the
## corner seams that give diagonals.
func _draw_dpad(b: Control) -> void:
	var lit := Color(1.0, 0.97, 0.88, 1.0)
	var dim := Color(0.96, 0.93, 0.85, 0.78)
	var rects := dpad_rects()
	var c := b.size * 0.5
	var cell := b.size.x * 0.5
	for action in rects:
		var r: Rect2 = rects[action]
		var on: bool = _dpad.get(action, false)
		b.draw_rect(r, lit if on else dim, true)
		b.draw_rect(r, UITheme.INK, false, 4.0 * _scale)
		# Arrow, pointing outward from the middle of the cross.
		var dir := (r.get_center() - c).normalized()
		var centre := r.get_center()
		var a := cell * 0.17
		var tip := centre + dir * a
		var back := centre - dir * a * 0.75
		var side := Vector2(-dir.y, dir.x) * a * 0.9
		b.draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]),
				UITheme.INK)


## The right-hand disc. Drawn at the box's inscribed radius so the visible rim
## is exactly the region the buttons are laid out inside.
## The pad is a rounded square: the three buttons fill it as a 2-over-1 grid,
## so the backing has to be the same shape or the buttons look like they
## spilled out of the circle they were drawn in.
func _draw_cluster(_b: Control) -> void:
	pass # Individual buttons have their own clear hit targets.


## A rounded-rect StyleBox in one colour, so the square pad matches the round
## buttons' look without adding a texture.
func _pad_box(colour: Color, radius: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = colour
	sb.set_corner_radius_all(int(radius))
	sb.set_border_width_all(int(maxf(2.0, 3.0 * _scale)))
	sb.border_color = Color(1, 1, 1, 0.30)
	sb.anti_aliasing = true
	return sb


func _draw_knob() -> void:
	if input_mode == "dpad":
		return
	var c := _stick_knob.size * 0.5
	var r := _stick_knob.size.x * 0.5
	_stick_knob.draw_circle(c, r, Color(0.96, 0.93, 0.85, 0.88))
	_stick_knob.draw_arc(c, r, 0.0, TAU, 32, UITheme.INK, 3.0, true)
	_stick_knob.draw_circle(c, r * 0.32, Color(0.18, 0.16, 0.15, 0.35))


func _draw_turbo(b: Control) -> void:
	_draw_pedal(b, "BOOST", UITheme.GOLD)

func _draw_brake(b: Control) -> void:
	_draw_pedal(b, "BRAKE", UITheme.TERRACOTTA)

func _draw_pedal(b: Control, text: String, colour: Color) -> void:
	var held: bool = b.get_meta("held", false)
	var style := _pad_box(colour if held else UITheme.PAPER, b.size.x * 0.20)
	style.border_color = UITheme.INK
	b.draw_style_box(style, Rect2(Vector2.ZERO, b.size))
	var font_size := maxi(12, int(b.size.x * 0.19))
	var font := UITheme.BOLD_FONT
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	b.draw_string(font, Vector2((b.size.x - width) * 0.5, b.size.y * 0.5 + font_size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, UITheme.INK)


func _draw_ride(b: Control) -> void:
	var c := b.size * 0.5
	var r := b.size.x * 0.5 - 2.0
	var held: bool = b.get_meta("held", false)
	b.draw_circle(c, r, Color(0.86, 0.82, 0.72, 0.95) if held else Color(0.96, 0.93, 0.85, 0.78))
	b.draw_arc(c, r, 0.0, TAU, 40, UITheme.INK, 3.0, true)
	var wheel := r * 0.27
	var l := c + Vector2(-wheel * 1.5, wheel * 0.7)
	var rr := c + Vector2(wheel * 1.5, wheel * 0.7)
	b.draw_arc(l, wheel, 0.0, TAU, 20, UITheme.INK, 2.4, true)
	b.draw_arc(rr, wheel, 0.0, TAU, 20, UITheme.INK, 2.4, true)
	var seat := c + Vector2(-wheel * 0.5, -wheel * 1.25)
	var bars := c + Vector2(wheel * 0.85, -wheel * 1.35)
	b.draw_polyline(PackedVector2Array([l, seat, rr, bars]), UITheme.INK, 2.4)
	b.draw_polyline(PackedVector2Array([bars, l]), UITheme.INK, 2.4)


func _draw_pause(b: Control) -> void:
	var c := b.size * 0.5
	var r := b.size.x * 0.5 - 2.0
	var held: bool = b.get_meta("held", false)
	b.draw_circle(c, r, Color(0.86, 0.82, 0.72, 0.95) if held else Color(0.96, 0.93, 0.85, 0.78))
	b.draw_arc(c, r, 0.0, TAU, 40, UITheme.INK, 3.0, true)
	var w := r * 0.17
	b.draw_rect(Rect2(c + Vector2(-w * 2.4, -r * 0.36), Vector2(w, r * 0.72)), UITheme.INK, true)
	b.draw_rect(Rect2(c + Vector2(w * 1.4, -r * 0.36), Vector2(w, r * 0.72)), UITheme.INK, true)


func _exit_tree() -> void:
	if is_instance_valid(_ride):
		release_all()


static func layout_metrics(window_pixels: Vector2, density: float) -> Dictionary:
	var scale := maxf(1.0, density)
	var short_points := minf(window_pixels.x, window_pixels.y) / scale
	return {"stick": clampf(short_points * PAD_SCREEN_SHARE, 112.0, 156.0) * scale,
		"primary": 64.0 * scale, "toolbar": 48.0 * scale}
