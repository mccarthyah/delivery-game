extends CanvasLayer
## On-screen controls for touch devices: a thumb stick on the bottom left that
## steers, and turbo / ride / pause buttons on the bottom right.
##
## The stick and turbo write the normal `move_*` / `turbo` actions, so the
## player, camera and game code stay input-agnostic and a keyboard (or a phone
## with a keyboard case) still works alongside. Ride and pause are emitted as
## signals, so the game calls exactly the same handlers the keys do.
##
## Layout: the stick is a fixed pad (no "anywhere on the screen" stick) so the
## HUD's bottom-centre objective line and the minimap stay readable, and the
## buttons sit in a thumb arc rather than a column.
##
## Camera: pinch anywhere that is not a pad to zoom (the same 0.55-1.8 range the
## wheel uses). Pad fingers are excluded, so steering with one thumb never
## blocks a pinch with the other.

signal ride_pressed
signal pause_pressed
signal zoom_changed(amount: float)

const DEAD_ZONE := 0.12  # of the stick radius; a thumb is not a joystick
const STICK_RADIUS := 132.0
const KNOB_SIZE := 96.0
const ACTION_BUTTON := 88.0
const TURBO_SIZE := 104.0
const PINCH_MIN := 0.55
const PINCH_MAX := 1.8

var _stick_base: Control
var _stick_knob: Control
var _stick_finger := -1
var _stick_vec := Vector2.ZERO
var _turbo: Control
var _turbo_finger := -1
var _ride: Control
var _pause: Control

## Pinch zoom state: two fingers that did not start on a pad.
var _pinch_a := -1
var _pinch_b := -1
var _pinch_from := 0.0      ## finger separation when the pinch began
var _pinch_start_zoom := 1.0

## Where each live finger is, keyed by touch index.
var _fingers := {}

## Frames during which we allow the actions to be (re-)pressed after we last
## saw the finger. If the engine drops pressed actions (window blur, app switch,
## a swallowed touchcancel) we stop re-asserting them instead of pinning the
## courier in motion forever.
var _stick_assert := 0
var _turbo_assert := 0
const ASSERT_FRAMES := 12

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

	# Right thumb cluster: turbo sits close to the thumb, ride and pause above it.
	var cluster := Control.new()
	cluster.name = "Cluster"
	cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cw := ACTION_BUTTON * 2 + 20
	var ch := TURBO_SIZE + ACTION_BUTTON + 34
	cluster.custom_minimum_size = Vector2(cw, ch)
	cluster.size = Vector2(cw, ch)
	cluster.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	cluster.offset_left = -cw - 26
	cluster.offset_right = -26
	cluster.offset_top = -ch - 26
	cluster.offset_bottom = -26
	root.add_child(cluster)

	_turbo = _action_button(TURBO_SIZE)
	_turbo.name = "Turbo"
	_turbo.position = Vector2(cw * 0.5 - TURBO_SIZE * 0.5, ACTION_BUTTON + 34)
	_turbo.draw.connect(_draw_turbo.bind(_turbo))
	cluster.add_child(_turbo)

	_ride = _action_button(ACTION_BUTTON)
	_ride.name = "Ride"
	_ride.position = Vector2(0, 0)
	_ride.draw.connect(_draw_ride.bind(_ride))
	cluster.add_child(_ride)

	_pause = _action_button(ACTION_BUTTON)
	_pause.name = "Pause"
	_pause.position = Vector2(ACTION_BUTTON + 20, 0)
	_pause.draw.connect(_draw_pause.bind(_pause))
	cluster.add_child(_pause)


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
	_stick_vec = Vector2.ZERO
	_stick_assert = 0
	_turbo_assert = 0
	_fingers.clear()
	_pinch_a = -1
	_pinch_b = -1
	_ride.set_meta("held", false)
	_ride.queue_redraw()
	_pause.set_meta("held", false)
	_pause.queue_redraw()
	_turbo.set_meta("held", false)
	_turbo.queue_redraw()
	if _stick_knob != null:
		_center_knob()
	for action in ["move_left", "move_right", "move_up", "move_down", "turbo"]:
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
		if _stick_finger < 0 and _turbo_finger < 0:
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
			_stick_assert = ASSERT_FRAMES
			_update_stick(pos)
		else:
			_release_stick()
		return

	# Turbo.
	if _turbo_finger == index or (_turbo_finger < 0 and is_press and _hit(_turbo, pos)):
		if pressed:
			_turbo_finger = index
			_turbo_assert = ASSERT_FRAMES
			_turbo.set_meta("held", true)
			_turbo.queue_redraw()
		else:
			_turbo_finger = -1
			_turbo.set_meta("held", false)
			_turbo.queue_redraw()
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
	return index == _stick_finger or index == _turbo_finger


func _on_pad(pos: Vector2) -> bool:
	if _hit_stick(pos):
		return true
	return _hit(_turbo, pos) or _hit(_ride, pos) or _hit(_pause, pos)


func _hit(control: Control, pos: Vector2) -> bool:
	if control == null:
		return false
	var r := Rect2(control.global_position, control.size)
	return r.has_point(pos)


func _hit_stick(pos: Vector2) -> bool:
	if _stick_base == null:
		return false
	var centre := _stick_base.global_position + _stick_base.size * 0.5
	return pos.distance_to(centre) <= STICK_RADIUS + 34.0


func _update_stick(pos: Vector2) -> void:
	_stick_assert = ASSERT_FRAMES
	var centre := _stick_base.global_position + _stick_base.size * 0.5
	var v := pos - centre
	if v.length() > STICK_RADIUS:
		v = v.normalized() * STICK_RADIUS
	_stick_knob.position = _stick_base.size * 0.5 - _stick_knob.size * 0.5 + v
	_stick_vec = v / STICK_RADIUS
	if _stick_vec.length() < DEAD_ZONE:
		_stick_vec = Vector2.ZERO


func _release_stick() -> void:
	_stick_finger = -1
	_stick_vec = Vector2.ZERO
	_center_knob()


func _center_knob() -> void:
	_stick_knob.position = _stick_base.size * 0.5 - _stick_knob.size * 0.5
	_stick_knob.queue_redraw()


func _flash(control: Control) -> void:
	var tw := create_tween()
	tw.tween_callback(func(): control.set_meta("held", false); control.queue_redraw()).set_delay(0.09)


func _process(_delta: float) -> void:
	# The stick talks to the player through the same input actions a keyboard
	# uses, but only while it is actually held so keys never get overridden.
	_stick_assert = maxi(_stick_assert - 1, 0)
	_turbo_assert = maxi(_turbo_assert - 1, 0)
	if _stick_assert == 0 and _stick_finger >= 0:
		# The finger is gone as far as we can tell: let go rather than keep
		# driving with a stick nobody is holding.
		_release_stick()
	if _turbo_assert == 0 and _turbo_finger >= 0:
		_turbo_finger = -1
		_turbo.set_meta("held", false)
		_turbo.queue_redraw()

	var stick_live := _stick_assert > 0
	var want := {
		"move_left": stick_live and _stick_vec.x < -DEAD_ZONE,
		"move_right": stick_live and _stick_vec.x > DEAD_ZONE,
		"move_up": stick_live and _stick_vec.y < -DEAD_ZONE,
		"move_down": stick_live and _stick_vec.y > DEAD_ZONE,
		"turbo": _turbo_finger >= 0 and _turbo_assert > 0,
	}
	for action in want:
		if want[action]:
			Input.action_press(action)
		elif Input.is_action_pressed(action):
			Input.action_release(action)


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
	var c := _stick_base.size * 0.5
	var r := STICK_RADIUS
	_stick_base.draw_circle(c, r + 10.0, Color(0.96, 0.93, 0.85, 0.26))
	_stick_base.draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.20), 8.0, true)
	for i in 4:
		var a := TAU * float(i) / 4.0 - PI * 0.5
		var dir := Vector2(cos(a), sin(a))
		_stick_base.draw_line(c + dir * (r - 22.0), c + dir * (r - 6.0), Color(1, 1, 1, 0.22), 3.0)


func _draw_knob() -> void:
	var c := _stick_knob.size * 0.5
	var r := _stick_knob.size.x * 0.5
	_stick_knob.draw_circle(c, r, Color(0.96, 0.93, 0.85, 0.88))
	_stick_knob.draw_arc(c, r, 0.0, TAU, 32, UITheme.INK, 3.0, true)
	_stick_knob.draw_circle(c, r * 0.32, Color(0.18, 0.16, 0.15, 0.35))


func _draw_turbo(b: Control) -> void:
	var c := b.size * 0.5
	var r := b.size.x * 0.5 - 2.0
	var held: bool = b.get_meta("held", false)
	b.draw_circle(c, r, Color(0.91, 0.64, 0.24, 0.95) if held else Color(0.96, 0.93, 0.85, 0.72))
	b.draw_arc(c, r, 0.0, TAU, 40, UITheme.INK, 3.0, true)
	# Lightning bolt for boost.
	var p := PackedVector2Array([
		c + Vector2(6, -24), c + Vector2(-12, 3), c + Vector2(1, 3),
		c + Vector2(-5, 24), c + Vector2(14, -4), c + Vector2(2, -4),
	])
	b.draw_colored_polygon(p, UITheme.INK)
	b.draw_polyline(p + PackedVector2Array([p[0]]), UITheme.INK, 2.0)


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
