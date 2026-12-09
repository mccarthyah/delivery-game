extends Node
## Device-independent bindings, with protected Escape and controller menu buttons.
signal device_changed(device: String)
const ACTIONS := ["move_up", "move_down", "move_left", "move_right", "turbo", "cycle_ride", "pause", "zoom_in", "zoom_out", "brake"]
const LABELS := ["Move up", "Move down", "Move left", "Move right", "Turbo", "Change ride", "Pause", "Zoom in", "Zoom out", "Brake"]
var last_device := "keyboard"
var _defaults := {}
var touch_density := 1.0
var touch_active := false
var touch_vector := Vector2.ZERO

func _ready() -> void:
	if not InputMap.has_action("brake"):
		InputMap.add_action("brake")
	var brake_key := InputEventKey.new()
	brake_key.physical_keycode = KEY_SPACE
	InputMap.action_add_event("brake", brake_key)
	_add_gamepad_defaults()
	for action in ACTIONS:
		_defaults[action] = InputMap.action_get_events(action).duplicate()
	apply_saved()

func _add_gamepad_defaults() -> void:
	for pair in [["move_left", JOY_AXIS_LEFT_X, -1.0], ["move_right", JOY_AXIS_LEFT_X, 1.0], ["move_up", JOY_AXIS_LEFT_Y, -1.0], ["move_down", JOY_AXIS_LEFT_Y, 1.0]]:
		var event := InputEventJoypadMotion.new()
		event.device = -1
		event.axis = pair[1]
		event.axis_value = pair[2]
		InputMap.action_add_event(pair[0], event)
	for pair in [["move_up", JOY_BUTTON_DPAD_UP], ["move_down", JOY_BUTTON_DPAD_DOWN], ["move_left", JOY_BUTTON_DPAD_LEFT], ["move_right", JOY_BUTTON_DPAD_RIGHT], ["turbo", JOY_BUTTON_A], ["cycle_ride", JOY_BUTTON_X], ["pause", JOY_BUTTON_START], ["zoom_in", JOY_BUTTON_RIGHT_SHOULDER], ["zoom_out", JOY_BUTTON_LEFT_SHOULDER], ["brake", JOY_BUTTON_B]]:
		var event := InputEventJoypadButton.new()
		event.device = -1
		event.button_index = pair[1]
		InputMap.action_add_event(pair[0], event)

func _input(event: InputEvent) -> void:
	var device := last_device
	if event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > 0.35:
		device = "gamepad"
	elif event is InputEventKey and event.pressed:
		device = "keyboard"
	elif event is InputEventScreenTouch:
		device = "touch"
	if device != last_device:
		last_device = device
		device_changed.emit(device)

func _event(data: Dictionary) -> InputEvent:
	if data.get("kind") == "key" and (data.get("code", 0) is float or data.get("code", 0) is int):
		var event := InputEventKey.new()
		event.physical_keycode = int(data.code)
		return event
	if data.get("kind") == "button" and (data.get("code", -1) is float or data.get("code", -1) is int):
		var event := InputEventJoypadButton.new()
		event.device = -1
		event.button_index = int(data.code)
		return event
	return null

func rebind(action: String, captured: InputEvent, persist := true) -> String:
	if not ACTIONS.has(action):
		return "Unknown action"
	var binding: InputEvent
	var data := {}
	if captured is InputEventKey:
		if captured.physical_keycode in [KEY_ESCAPE, KEY_ENTER] or captured.physical_keycode <= 0:
			return "Escape and Enter stay available for menus"
		data = {"kind": "key", "code": captured.physical_keycode}
	elif captured is InputEventJoypadButton:
		if captured.button_index in [JOY_BUTTON_START, JOY_BUTTON_B] or captured.button_index < 0 or captured.button_index > JOY_BUTTON_MAX:
			return "Start and Back stay available for menus"
		data = {"kind": "button", "code": captured.button_index}
	else:
		return "Choose a keyboard key or controller button"
	binding = _event(data)
	for other in ACTIONS:
		if other != action and InputMap.action_has_event(other, binding):
			return "Already used by " + LABELS[ACTIONS.find(other)]
	for old in InputMap.action_get_events(action):
		if old.get_class() == binding.get_class():
			if old is InputEventKey and old.physical_keycode == KEY_ESCAPE or old is InputEventJoypadButton and old.button_index == JOY_BUTTON_START:
				continue
			InputMap.action_erase_event(action, old)
	InputMap.action_add_event(action, binding)
	if persist:
		var key := action + ":" + String(data.kind)
		GameState.settings.bindings[key] = data
		GameState.save_game()
	return ""

func _restore_defaults() -> void:
	for action in _defaults:
		InputMap.action_erase_events(action)
		for event in _defaults[action]:
			InputMap.action_add_event(action, event)

func apply_saved() -> void:
	_restore_defaults()
	var bindings: Dictionary = GameState.settings.get("bindings", {})
	var pending := {}
	for key in bindings:
		if not key is String or not bindings[key] is Dictionary:
			continue
		var action: String = key.get_slice(":", 0)
		var event := _event(bindings[key])
		if event != null and ACTIONS.has(action):
			pending[key] = event
	# Release all replaced defaults first. A valid remap may reuse a key another
	# action has freed; applying one at a time can falsely reject such swaps.
	for key in pending:
		var action: String = key.get_slice(":", 0)
		var replacement: InputEvent = pending[key]
		for old in InputMap.action_get_events(action):
			if old.get_class() == replacement.get_class():
				if old is InputEventKey and old.physical_keycode == KEY_ESCAPE or old is InputEventJoypadButton and old.button_index == JOY_BUTTON_START:
					continue
				InputMap.action_erase_event(action, old)
	for key in pending:
		if not rebind(key.get_slice(":", 0), pending[key], false).is_empty():
			_restore_defaults()
			break
	for action in ["move_up", "move_down", "move_left", "move_right"]:
		InputMap.action_set_deadzone(action, float(GameState.settings.get("stick_deadzone", 0.22)))


func reset_bindings() -> void:
	GameState.settings.bindings = {}
	apply_saved()
	GameState.save_game()

func binding_label(action: String, device := "all") -> String:
	var labels := PackedStringArray()
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and device != "gamepad":
			var code: int = event.physical_keycode
			if DisplayServer.get_name() != "headless":
				code = DisplayServer.keyboard_get_keycode_from_physical(event.physical_keycode)
			labels.append(OS.get_keycode_string(code))
		elif event is InputEventJoypadButton and device != "keyboard":
			var names := {JOY_BUTTON_A: "A / Cross", JOY_BUTTON_B: "B / Circle", JOY_BUTTON_X: "X / Square", JOY_BUTTON_Y: "Y / Triangle", JOY_BUTTON_START: "Start", JOY_BUTTON_LEFT_SHOULDER: "LB / L1", JOY_BUTTON_RIGHT_SHOULDER: "RB / R1", JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down", JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right"}
			labels.append(names.get(event.button_index, "Pad %d" % (event.button_index + 1)))
	return " / ".join(labels)


func movement_vector() -> Vector2:
	# Touch is already filtered radially; applying InputMap's deadzone again
	# would erase the fine-speed range close to the centre.
	if touch_active:
		return touch_vector
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")
