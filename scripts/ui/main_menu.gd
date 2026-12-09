extends Node
## Main menu: the title card, a live low-poly city diorama behind it, and
## the paper panels for Play / Your Ride / How to Play / Settings.

const SKY := UITheme.SKY

var root: Control
var viewport: SubViewport
var diorama: Node3D
var panel: PanelContainer
var panel_body: VBoxContainer
var money_label: Label
var play_button: Button
var overlay: Control
var modal: Control
var _diode_t := 0.0
var content: BoxContainer
var title_box: VBoxContainer
var title: Label
var title2: Label
var subtitle: Label
var main_scroll: ScrollContainer
var modal_scroll: ScrollContainer
var portrait := false
var _waiting_for := ""
var _binding_status: Label
var _return_focus: Control
var save_label: Label


func _ready() -> void:
	SFX.init(self)
	_build_stage()
	_build_ui()
	_refresh()
	play_button.call_deferred("grab_focus")
	# A gentle swing on the diorama camera for a living title screen.
	var tween := create_tween().set_loops()
	tween.tween_method(func(t: float):
		if diorama != null and not bool(GameState.settings.get("reduce_motion", false)):
			var cam: Camera3D = diorama.get_node("Camera3D")
			cam.position = Vector3(cos(t * 0.15) * 65.0, 70.0, sin(t * 0.15) * 35.0 + 80.0)
			cam.look_at(Vector3(0, 2, 0), Vector3.UP)
	, 0.0, 20.0, 18.0).set_trans(Tween.TRANS_SINE)


func _process(delta: float) -> void:
	_diode_t += delta
	SFX.update_engine(delta)


# --- 3D stage ----------------------------------------------------------------

func _build_stage() -> void:
	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := Control.new()
	top.set_anchors_preset(Control.PRESET_FULL_RECT)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	top.add_child(svc)

	viewport = SubViewport.new()
	viewport.size = Vector2i(1600, 900)
	viewport.transparent_bg = false
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(viewport)

	diorama = Node3D.new()
	viewport.add_child(diorama)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color("9db7d6")
	psm.sky_horizon_color = Color("f4dcb4")
	psm.ground_horizon_color = Color("ecd0a8")
	psm.ground_bottom_color = Color("c8b494")
	sky.sky_material = psm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	diorama.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.3
	sun.rotation_degrees = Vector3(-55, -40, 0)
	sun.shadow_enabled = true
	diorama.add_child(sun)

	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.position = Vector3(65.0, 70.0, 80.0)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 100.0
	cam.fov = 46.0
	cam.current = true
	diorama.add_child(cam)
	cam.look_at(Vector3(0, 2, 0), Vector3.UP)

	var city := City.new()
	city.auto_generate = false
	city.pickup_spot = Vector2(-12, -12)
	city.dropoff_spot = Vector2(24, -12)
	diorama.add_child(city)
	city.generate(7)
	city.get_node("PickupMarker").hide()
	city.get_node("DropoffMarker").hide()

	# Courier + parcel, parked on the corner.
	var rider := _tiny_courier()
	rider.position = Vector3(-14, 0, 2)
	rider.rotation.y = 0.5
	diorama.add_child(rider)

	var parcel := MeshInstance3D.new()
	var pbox := BoxMesh.new()
	pbox.size = Vector3(0.7, 0.7, 0.7)
	parcel.mesh = pbox
	var pm := StandardMaterial3D.new()
	pm.albedo_color = UITheme.GOLD
	parcel.material_override = pm
	parcel.position = Vector3(3, 0.7, 6)
	diorama.add_child(parcel)


func _tiny_courier() -> Node3D:
	var n := Node3D.new()
	var body := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.9, 1.5, 0.6)
	body.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = UITheme.TEAL
	body.material_override = m
	body.position.y = 1.0
	n.add_child(body)
	var head := MeshInstance3D.new()
	var h := BoxMesh.new()
	h.size = Vector3(0.5, 0.5, 0.5)
	head.mesh = h
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color("e9c9a6")
	head.material_override = hm
	head.position.y = 2.0
	n.add_child(head)
	return n


# --- UI ----------------------------------------------------------------------

func _build_ui() -> void:
	root = Control.new()
	root.theme = UITheme.make_theme()
	add_child(root)
	var shade := ColorRect.new()
	shade.color = Color(0.07, 0.15, 0.19, 0.58)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)

	main_scroll = ScrollContainer.new()
	main_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(main_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 24)
	main_scroll.add_child(margin)
	content = BoxContainer.new()
	content.add_theme_constant_override("separation", 32)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(content)
	title_box = VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_box.add_theme_constant_override("separation", 10)
	content.add_child(title_box)
	title_box.add_child(UIKit.label("EASTBOROUGH COURIER CO.", 16, UITheme.GOLD, true))
	title = UIKit.label("Sometime\nBetween", 68, UITheme.PAPER, true)
	title_box.add_child(title)
	title2 = UIKit.label("11 and 3", 100, UITheme.GOLD, true)
	title_box.add_child(title2)
	subtitle = UIKit.label("Small streets. Big deliveries.\nEarn your next set of wheels.", 22, UITheme.PAPER)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_box.add_child(subtitle)
	money_label = UIKit.label("", 19, Color("c4e5df"), true)
	money_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_box.add_child(money_label)

	panel = PanelContainer.new()
	panel.custom_minimum_size.x = 430
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content.add_child(panel)
	panel_body = VBoxContainer.new()
	panel_body.add_theme_constant_override("separation", 12)
	panel.add_child(panel_body)
	panel_body.add_child(UIKit.label("PLAN YOUR DAY", 16, UITheme.TEAL, true))
	var level_row := HBoxContainer.new()
	level_row.add_theme_constant_override("separation", 8)
	var group := ButtonGroup.new()
	for i in 3:
		var lb := Button.new()
		lb.text = ["Compact", "Downtown", "Sprawl"][i]
		lb.toggle_mode = true
		lb.button_group = group
		lb.button_pressed = int(GameState.settings.get("city_level", 1)) == i
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.custom_minimum_size.y = 64
		lb.add_theme_font_size_override("font_size", 16)
		var style := UITheme._box(UITheme.PAPER, UITheme.PAPER_DARK, 1, 10)
		style.content_margin_left = 8
		style.content_margin_right = 8
		lb.add_theme_stylebox_override("normal", style)
		lb.add_theme_stylebox_override("hover", style)
		lb.add_theme_stylebox_override("disabled", style)
		var selected := style.duplicate() as StyleBoxFlat
		selected.bg_color = Color("d5e9e2")
		selected.border_color = UITheme.TEAL
		lb.add_theme_stylebox_override("pressed", selected)
		var idx := i
		lb.pressed.connect(func():
			GameState.settings["city_level"] = idx
			GameState.save_game()
			SFX.play("click", -10.0)
		)
		level_row.add_child(lb)
	panel_body.add_child(level_row)
	var clock := CheckButton.new()
	clock.text = "Timed delivery day"
	clock.custom_minimum_size.y = 54
	clock.add_theme_font_size_override("font_size", 19)
	clock.button_pressed = bool(GameState.settings.get("clock_mode", false))
	clock.toggled.connect(func(on: bool):
		GameState.settings["clock_mode"] = on
		GameState.save_game()
	)
	panel_body.add_child(clock)
	play_button = UIKit.button("Start the day", true)
	play_button.custom_minimum_size.y = 68
	play_button.pressed.connect(_on_play)
	panel_body.add_child(play_button)
	_add_menu_button("Your Ride", _show_ride)
	_add_menu_button("How to Play", _show_help)
	_add_menu_button("Settings", _show_settings)
	_add_menu_button("Controls", _show_controls)
	save_label = UIKit.label(GameState.save_notice, 17, UITheme.TERRACOTTA)
	save_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	save_label.visible = not GameState.save_notice.is_empty()
	panel_body.add_child(save_label)
	GameState.save_problem.connect(func(message: String):
		save_label.text = message
		save_label.show()
	)
	if not OS.has_feature("web") and not OS.has_feature("mobile"):
		_add_menu_button("Quit", func(): get_tree().quit())
	var note := UIKit.label("COLLECT. DELIVER. UPGRADE.", 14, UITheme.FADED, true)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel_body.add_child(note)

	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.visible = false
	root.add_child(overlay)
	var scrim := ColorRect.new()
	scrim.color = Color(0.04, 0.09, 0.12, 0.8)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.gui_input.connect(_on_scrim_input)
	overlay.add_child(scrim)
	modal = PanelContainer.new()
	overlay.add_child(modal)
	modal_scroll = ScrollContainer.new()
	modal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal.add_child(modal_scroll)
	get_viewport().size_changed.connect(_layout_menu)
	_layout_menu()


func _layout_menu() -> void:
	var canvas := get_viewport().get_visible_rect().size
	portrait = canvas.x < canvas.y
	var design_width := 400.0 if portrait else clampf(float(DisplayServer.window_get_size().x), 960.0, 1440.0)
	var factor := canvas.x / design_width
	root.scale = Vector2.ONE * factor
	root.size = canvas / factor
	content.vertical = portrait
	panel.custom_minimum_size.x = 0 if portrait else 430
	content.custom_minimum_size.y = root.size.y - 48
	title.text = "Sometime Between" if portrait else "Sometime\nBetween"
	title.add_theme_font_size_override("font_size", 31 if portrait else 64)
	title2.add_theme_font_size_override("font_size", 74 if portrait else 98)
	subtitle.add_theme_font_size_override("font_size", 18 if portrait else 22)
	title_box.add_theme_constant_override("separation", 6 if portrait else 14)
	var width := minf(760.0, root.size.x - 32)
	modal.position = Vector2((root.size.x - width) * 0.5, 24)
	modal.size = Vector2(width, root.size.y - 48)
	modal.custom_minimum_size = Vector2.ZERO


func _add_menu_button(text: String, action: Callable) -> void:
	var b := UIKit.button(text, false)
	b.pressed.connect(action)
	panel_body.add_child(b)


func _on_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_modals()


func _refresh() -> void:
	money_label.text = "%s in your pocket  ·  %s outside" % [
		GameState.money_text(GameState.money),
		GameState.TIER_NAMES[GameState.transport_tier].to_lower(),
	]


func _on_play() -> void:
	SFX.play("click", -6.0)
	GameState.save_game()
	var tw := create_tween()
	tw.tween_property(root, "modulate:a", 0.0, 0.28)
	tw.tween_callback(func(): get_tree().change_scene_to_file("res://scenes/game.tscn"))


# --- modal panels -------------------------------------------------------------

func _open_modal(heading: String, build: Callable) -> void:
	_waiting_for = ""
	if not overlay.visible:
		_return_focus = get_viewport().gui_get_focus_owner()
	overlay.modulate.a = 1.0
	main_scroll.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	main_scroll.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	for c in modal_scroll.get_children():
		modal_scroll.remove_child(c)
		c.queue_free()
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 18)
	modal_scroll.add_child(col)
	col.add_child(UIKit.label(heading, 32, UITheme.INK, true))
	build.call(col)
	var back := UIKit.button("Back", false)
	back.pressed.connect(_close_modals)
	col.add_child(back)
	overlay.visible = true
	_layout_menu()
	modal_scroll.scroll_vertical = 0
	_focus_first.call_deferred(col)
	SFX.play("click", -8.0)


func _close_modals() -> void:
	if not overlay.visible:
		return
	SFX.play("back", -8.0)
	_waiting_for = ""
	overlay.visible = false
	overlay.modulate.a = 1.0
	main_scroll.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED
	main_scroll.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_ENABLED
	if is_instance_valid(_return_focus):
		_return_focus.grab_focus()
	else:
		play_button.grab_focus()



func _show_ride() -> void:
	_open_modal("Your Ride", func(col: VBoxContainer):
		for t in [GameState.Tier.ON_FOOT, GameState.Tier.BICYCLE, GameState.Tier.CAR, GameState.Tier.DRONE, GameState.Tier.SEMI]:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 14)
			var swatch := ColorRect.new()
			swatch.color = GameState.TIER_COLORS[t]
			swatch.custom_minimum_size = Vector2(14, 46)
			row.add_child(swatch)
			var names := VBoxContainer.new()
			names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			names.add_child(UIKit.label(GameState.TIER_NAMES[t], 24, UITheme.INK, true))
			var desc := UIKit.label(GameState.TIER_DESCRIPTIONS[t], 17, UITheme.FADED)
			desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			names.add_child(desc)
			row.add_child(names)
			var status := ""
			if GameState.is_unlocked(t):
				status = "Equipped" if GameState.transport_tier == t else "Owned"
			else:
				status = "$%d" % GameState.unlock_cost(t)
			var btn := UIKit.button(status, false)
			btn.custom_minimum_size = Vector2(110, 56)
			btn.add_theme_font_size_override("font_size", 17)
			btn.disabled = not GameState.is_unlocked(t)
			btn.pressed.connect(func():
				GameState.select_tier(t)
				SFX.play("click", -6.0)
				_show_ride()
				_refresh()
			)
			row.add_child(btn)
			col.add_child(row)
		var note := UIKit.label("Bicycle included. Car, drone and semi unlock automatically as deliveries pay out.", 18, UITheme.FADED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(note)
	)


func _show_help() -> void:
	_open_modal("How to Play", func(col: VBoxContainer):
		for tip in [
			["01  COLLECT", "Head to the teal P ring. Parcels load automatically when you get close."],
			["02  DELIVER", "Reach the terracotta D ring to get paid. Your next route appears after each delivery."],
			["03  UPGRADE", "Keep earning to unlock the car, drone and semi. Switch rides with Tab or the Ride button."],
			["ON A TOUCHSCREEN", "Use the left stick to steer. Hold BOOST to accelerate, or BRAKE to stop. Pinch with two fingers to zoom."],
			["WITH A KEYBOARD", "WASD or arrows to move. Shift boosts powered rides. Space brakes. Mouse wheel zooms. Esc pauses."],
			["CHOOSE YOUR JOB", "Standard favours the car, fragile favours the bicycle, express favours the drone, and freight favours the semi. Choose a ride before collecting; finish that parcel before switching."],
			["EXTRA TIPS", "Express tips expire; fragile tips need a careful ride. Your base delivery pay is always protected. Follow the gold route on the minimap."],
			["WITH A CONTROLLER", "Left stick or D-pad moves. A boosts, B brakes, X changes ride, shoulders zoom, and Start pauses. Change bindings in Controls."],
			["YOUR WORKING DAY", "Free play has no time limit. Enable the timed day for a short shift; choose its length in Settings."],
		]:
			col.add_child(UIKit.label(tip[0], 18, UITheme.TEAL, true))
			var description := UIKit.label(tip[1], 20, UITheme.INK)
			description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(description)
	)


func _show_settings() -> void:
	_open_modal("Settings", func(col: VBoxContainer):
		var duration := OptionButton.new()
		duration.custom_minimum_size.y = 56
		for minutes in [5, 10, 15]:
			duration.add_item("%d minute shift" % minutes)
			duration.set_item_metadata(duration.item_count - 1, minutes)
			if int(GameState.settings.get("day_minutes", 10)) == minutes:
				duration.select(duration.item_count - 1)
		duration.item_selected.connect(func(idx: int):
			GameState.settings["day_minutes"] = duration.get_item_metadata(idx)
			GameState.save_game()
		)
		col.add_child(UIKit.label("Timed day length", 22))
		col.add_child(duration)
		var sfx_row := HBoxContainer.new()
		sfx_row.add_child(UIKit.label("Sound", 22))
		var toggle := CheckButton.new()
		toggle.button_pressed = bool(GameState.settings.get("sfx", true))
		toggle.toggled.connect(func(on):
			GameState.settings["sfx"] = on
			GameState.save_game()
			if on:
				SFX.play("click", -6.0)
		)
		toggle.custom_minimum_size.y = 56
		sfx_row.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sfx_row.add_child(toggle)
		col.add_child(sfx_row)

		var fs_row := HBoxContainer.new()
		fs_row.add_child(UIKit.label("Fullscreen", 22))
		var fs := CheckButton.new()
		fs.button_pressed = bool(GameState.settings.get("fullscreen", false))
		fs.toggled.connect(func(on):
			GameState.settings["fullscreen"] = on
			GameState.save_game()
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
		)
		fs.custom_minimum_size.y = 56
		fs_row.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fs_row.add_child(fs)
		col.add_child(fs_row)

		var zoom_row := VBoxContainer.new()
		zoom_row.add_child(UIKit.label("Camera distance", 22))
		var zoom := HSlider.new()
		zoom.min_value = 0.6
		zoom.max_value = 1.6
		zoom.step = 0.05
		zoom.value = float(GameState.settings.get("camera_zoom", 1.0))
		zoom.value_changed.connect(func(v):
			GameState.settings["camera_zoom"] = v
			GameState.save_game()
		)
		zoom.custom_minimum_size.y = 56
		zoom_row.add_child(zoom)
		col.add_child(zoom_row)

		# The two rigid views. "top" is the designed isometric view; "close" sits
		# lower and nearer so the courier reads at the size of the ride. Neither
		# rotates, which is what keeps the silhouette rule valid.
		var view_row := HBoxContainer.new()
		view_row.add_child(UIKit.label("Camera view", 22))
		var view := OptionButton.new()
		for option in [["Top-down", "top"], ["Close", "close"]]:
			view.add_item(option[0])
			view.set_item_metadata(view.item_count - 1, option[1])
		var current_view := String(GameState.settings.get("camera_view", "top"))
		for i in view.item_count:
			if String(view.get_item_metadata(i)) == current_view:
				view.select(i)
		view.item_selected.connect(func(idx):
			GameState.settings["camera_view"] = String(view.get_item_metadata(idx))
			GameState.save_game()
			SFX.play("click", -6.0)
		)
		view.custom_minimum_size.y = 56
		view_row.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view_row.add_child(view)
		col.add_child(view_row)

		var touch_row := HBoxContainer.new()
		touch_row.add_child(UIKit.label("Touch controls", 22))
		var touch := OptionButton.new()
		for option in [["Auto", "auto"], ["On", "on"], ["Off", "off"]]:
			touch.add_item(option[0])
			touch.set_item_metadata(touch.item_count - 1, option[1])
		var current := String(GameState.settings.get("touch_controls", "auto"))
		for i in touch.item_count:
			if String(touch.get_item_metadata(i)) == current:
				touch.select(i)
		touch.item_selected.connect(func(idx):
			GameState.settings["touch_controls"] = String(touch.get_item_metadata(idx))
			GameState.save_game()
			SFX.play("click", -6.0)
		)
		touch.custom_minimum_size = Vector2(120, 56)
		touch_row.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		touch_row.add_child(touch)
		col.add_child(touch_row)

		col.add_child(UIKit.label("City seed (0 = new city)", 22))
		var seed_box := SpinBox.new()
		seed_box.min_value = 0
		seed_box.max_value = 999999999
		seed_box.step = 1
		seed_box.value = int(GameState.settings.get("world_seed", 0))
		seed_box.custom_minimum_size.y = 56
		seed_box.value_changed.connect(func(value: float):
			GameState.settings.world_seed = int(value)
			GameState.save_game()
		)
		col.add_child(seed_box)
		_setting_toggle(col, "Reduce camera motion", "reduce_motion")
		col.add_child(UIKit.label("Camera shake", 22))
		var shake := HSlider.new()
		shake.min_value = 0.0
		shake.max_value = 1.0
		shake.step = 0.05
		shake.value = float(GameState.settings.get("shake_strength", 0.65))
		shake.custom_minimum_size.y = 56
		shake.value_changed.connect(func(value: float):
			GameState.settings.shake_strength = value
			GameState.save_game()
		)
		col.add_child(shake)
		var reset := UIKit.button("Reset progress", false)
		reset.pressed.connect(func():
			_open_modal("Reset progress?", func(body: VBoxContainer):
				var warning := UIKit.label("This clears your wallet, rides and delivery records.", 20, UITheme.INK)
				warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				body.add_child(warning)
				var cancel := UIKit.button("Keep my progress", true)
				cancel.pressed.connect(_show_settings)
				body.add_child(cancel)
				var confirm := UIKit.button("Clear progress", false)
				confirm.pressed.connect(func():
					GameState.reset_progress()
					_refresh()
					_close_modals()
				)
				body.add_child(confirm)
			)
		)
		col.add_child(reset)
	)


func _focus_first(container: Node) -> void:
	for control in container.find_children("*", "Control", true, false):
		if control.focus_mode == Control.FOCUS_ALL and control.is_visible_in_tree() and not (control is BaseButton and control.disabled):
			control.grab_focus()
			return

func _unhandled_input(event: InputEvent) -> void:
	if overlay.visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		_close_modals()
		get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if _waiting_for.is_empty():
		return
	if event.is_action_pressed("ui_cancel"):
		_waiting_for = ""
		_binding_status.text = "Cancelled. Choose a control to change."
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey or event is InputEventJoypadButton) or not event.pressed or event.is_echo():
		return
	get_viewport().set_input_as_handled()
	var result := Controls.rebind(_waiting_for, event)
	if result.is_empty():
		_waiting_for = ""
		_show_controls.call_deferred()
	else:
		_binding_status.text = result + ". Try another, or press Escape / Back."

func _setting_toggle(col: VBoxContainer, text: String, key: String) -> void:
	var row := HBoxContainer.new()
	var label := UIKit.label(text, 20, UITheme.INK)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var toggle := CheckButton.new()
	toggle.custom_minimum_size = Vector2(64, 56)
	toggle.tooltip_text = text
	toggle.button_pressed = bool(GameState.settings.get(key, false))
	toggle.toggled.connect(func(on: bool):
		GameState.settings[key] = on
		GameState.save_game()
	)
	row.add_child(toggle)
	col.add_child(row)


func _show_controls() -> void:
	_open_modal("Controls", func(col: VBoxContainer):
		_binding_status = UIKit.label("Choose Set, then press a key or controller button. Escape / Back cancels.", 18, UITheme.FADED)
		_binding_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(_binding_status)
		var handling_note := UIKit.label("Point to steer turns bikes and vehicles into your chosen direction. Short stick movements drive slowly. Hold Brake to stop; release the stick to slow down. Point behind a stopped car or semi to reverse.", 18, UITheme.FADED)
		handling_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(handling_note)
		var handling := OptionButton.new()
		handling.custom_minimum_size.y = 56
		handling.add_item("Point to steer")
		handling.add_item("Direct movement")
		handling.select(1 if GameState.settings.get("handling", "steer") == "direct" else 0)
		handling.item_selected.connect(func(index: int):
			GameState.settings.handling = "direct" if index == 1 else "steer"
			GameState.save_game()
		)
		col.add_child(handling)
		_setting_toggle(col, "Toggle turbo instead of holding", "toggle_turbo")
		col.add_child(UIKit.label("Stick deadzone", 22))
		var deadzone := HSlider.new()
		deadzone.min_value = 0.05
		deadzone.max_value = 0.5
		deadzone.step = 0.01
		deadzone.value = float(GameState.settings.get("stick_deadzone", 0.22))
		deadzone.custom_minimum_size.y = 56
		deadzone.value_changed.connect(func(value: float):
			GameState.settings.stick_deadzone = value
			Controls.apply_saved()
			GameState.save_game()
		)
		col.add_child(deadzone)
		for i in Controls.ACTIONS.size():
			var action: String = Controls.ACTIONS[i]
			var label := UIKit.label(Controls.LABELS[i] + ": " + Controls.binding_label(action), 18, UITheme.INK)
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(label)
			var button := UIKit.button("Set " + Controls.LABELS[i].to_lower())
			button.pressed.connect(func():
				_waiting_for = action
				_binding_status.text = "Press a key or button for " + Controls.LABELS[i] + ". Escape / Back cancels."
				modal_scroll.scroll_vertical = 0
			)
			col.add_child(button)
		var reset := UIKit.button("Restore default controls")
		reset.pressed.connect(func():
			Controls.reset_bindings()
			_show_controls()
		)
		col.add_child(reset)
	)
