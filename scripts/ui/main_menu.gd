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


func _ready() -> void:
	SFX.init(self)
	_build_stage()
	_build_ui()
	_refresh()
	# A gentle swing on the diorama camera for a living title screen.
	var tween := create_tween().set_loops()
	tween.tween_method(func(t: float):
		if diorama != null:
			var cam: Camera3D = diorama.get_node("Camera3D")
			cam.position = Vector3(cos(t * 0.25) * 9.0, 13.0, sin(t * 0.25) * 9.0 + 18.0)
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
	cam.position = Vector3(9.0, 13.0, 18.0)
	cam.fov = 46.0
	cam.current = true
	diorama.add_child(cam)
	cam.look_at(Vector3(0, 2, 0), Vector3.UP)

	var city := City.new()
	city.pickup_spot = Vector2(-12, -12)
	city.dropoff_spot = Vector2(24, -12)
	diorama.add_child(city)
	city.generate(7)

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
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var shade := ColorRect.new()
	shade.color = Color(0.95, 0.92, 0.85, 0.0)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)

	# Title block, left.
	var title_box := VBoxContainer.new()
	title_box.position = Vector2(96, 110)
	title_box.add_theme_constant_override("separation", 4)
	root.add_child(title_box)
	var eyebrow := UIKit.label("A DELIVERY GAME  ·  EASTBOROUGH", UIKit.EYEBROW, UITheme.FADED)
	title_box.add_child(eyebrow)
	var title := UIKit.label("Sometime Between", 76, UITheme.INK, true)
	title_box.add_child(title)
	var title2 := UIKit.label("11 and 3", 118, UITheme.TERRACOTTA, true)
	title_box.add_child(title2)
	var subtitle := UIKit.label("Bike until you can afford the car.\nDrive until you can afford the drone.", 24, UITheme.INK)
	subtitle.modulate.a = 0.75
	title_box.add_child(subtitle)
	var money := UIKit.label("$28 in your pocket  ·  bicycle outside", 19, UITheme.FADED)
	money_label = money
	title_box.add_child(money)

	# Menu panel, right.
	panel = PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -520
	panel.offset_right = -96
	panel.offset_top = -250
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	panel.add_child(margin)
	panel_body = VBoxContainer.new()
	panel_body.add_theme_constant_override("separation", 12)
	margin.add_child(panel_body)

	# Level + clock options sit above the buttons.
	var level_row := HBoxContainer.new()
	level_row.add_theme_constant_override("separation", 10)
	panel_body.add_child(UIKit.label("CITY", 15, UITheme.FADED))
	for i in 3:
		var lb := Button.new()
		lb.text = ["Compact", "Downtown", "Sprawl"][i]
		lb.toggle_mode = true
		lb.button_pressed = int(GameState.settings.get("city_level", 1)) == i
		lb.custom_minimum_size = Vector2(0, 40)
		lb.add_theme_font_size_override("font_size", 16)
		var idx := i
		lb.pressed.connect(func():
			GameState.settings["city_level"] = idx
			GameState.save_game()
			for c in level_row.get_children():
				if c is Button and c != lb:
					c.button_pressed = false
			SFX.play("click", -10.0)
		)
		level_row.add_child(lb)
	panel_body.add_child(level_row)

	var clock_row := HBoxContainer.new()
	clock_row.add_child(UIKit.label("Delivery clock (11 → 3)", 16, UITheme.INK))
	var clock := CheckButton.new()
	clock.button_pressed = bool(GameState.settings.get("clock_mode", false))
	clock.toggled.connect(func(on):
		GameState.settings["clock_mode"] = on
		GameState.save_game()
		SFX.play("click", -10.0)
	)
	clock_row.add_child(clock)
	panel_body.add_child(clock_row)

	play_button = UIKit.button("▶   Start the day", true)
	play_button.tooltip_text = "Hop on and take the first parcel"
	play_button.pressed.connect(_on_play)
	panel_body.add_child(play_button)
	_add_menu_button("Your Ride", _show_ride)
	_add_menu_button("How to Play", _show_help)
	_add_menu_button("Settings", _show_settings)
	_add_menu_button("Quit", func(): get_tree().quit())

	var credit := UIKit.label("prototype build 0.1  ·  keyboard, mouse or touch", 15, UITheme.PAPER)
	credit.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	credit.position = Vector2(96, -52)
	root.add_child(credit)

	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.visible = false
	root.add_child(overlay)
	var scrim := ColorRect.new()
	scrim.color = Color(0.15, 0.13, 0.11, 0.35)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.gui_input.connect(_on_scrim_input)
	overlay.add_child(scrim)
	modal = PanelContainer.new()
	modal.anchor_left = 0.5
	modal.anchor_right = 0.5
	modal.anchor_top = 0.5
	modal.anchor_bottom = 0.5
	modal.offset_left = -380
	modal.offset_right = 380
	modal.offset_top = -300
	modal.grow_horizontal = Control.GROW_DIRECTION_BOTH
	overlay.add_child(modal)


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

func _open_modal(title: String, build: Callable) -> void:
	for c in modal.get_children():
		c.queue_free()
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	modal.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	margin.add_child(col)
	var head := UIKit.label(title, 40, UITheme.INK, true)
	col.add_child(head)
	build.call(col)
	var back := UIKit.button("Back", false)
	back.pressed.connect(_close_modals)
	col.add_child(back)
	overlay.visible = true
	overlay.modulate.a = 0.0
	create_tween().tween_property(overlay, "modulate:a", 1.0, 0.15)
	SFX.play("click", -8.0)


func _close_modals() -> void:
	if not overlay.visible:
		return
	SFX.play("back", -8.0)
	var tw := create_tween()
	tw.tween_property(overlay, "modulate:a", 0.0, 0.12)
	tw.tween_callback(func(): overlay.visible = false)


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
			var desc := UIKit.label(GameState.TIER_DESCRIPTIONS[t], 16, UITheme.FADED)
			names.add_child(desc)
			row.add_child(names)
			var status := ""
			if GameState.is_unlocked(t):
				status = "Equipped" if GameState.transport_tier == t else "Owned"
			else:
				status = "$%d" % GameState.unlock_cost(t)
			var btn := UIKit.button(status, false)
			btn.custom_minimum_size = Vector2(140, 44)
			btn.disabled = not GameState.is_unlocked(t)
			btn.pressed.connect(func():
				GameState.select_tier(t)
				SFX.play("click", -6.0)
				_show_ride()
				_refresh()
			)
			row.add_child(btn)
			col.add_child(row)
		col.add_child(UIKit.label("Bicycle included. Car, drone and semi unlock automatically as deliveries pay out.",
			15, UITheme.FADED))
	)


func _show_help() -> void:
	_open_modal("How to Play", func(col: VBoxContainer):
		for line in [
			["WASD / arrows", "drive the courier"],
			["Shift", "turbo (car, drone, semi)"],
			["Tab", "cycle your ride"],
			["Mouse wheel", "zoom"],
			["Esc", "pause / menu"],
			["Touch", "left stick drives, TURBO holds a boost"],
			["", ""],
			["Teal ring (P)", "pick up a parcel"],
			["Terracotta ring (D)", "deliver it for cash"],
			["", ""],
			["Behind buildings you become a silhouette —", ""],
			["keep an eye on the ink shape as you pass."],
		]:
			var row := HBoxContainer.new()
			var k := UIKit.label(line[0], 20, UITheme.INK, true)
			k.custom_minimum_size = Vector2(240, 0)
			row.add_child(k)
			row.add_child(UIKit.label(line[1], 20, UITheme.FADED))
			col.add_child(row)
	)


func _show_settings() -> void:
	_open_modal("Settings", func(col: VBoxContainer):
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
		zoom_row.add_child(zoom)
		col.add_child(zoom_row)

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
		touch_row.add_child(touch)
		col.add_child(touch_row)

		var reset := UIKit.button("Reset progress", false)
		reset.pressed.connect(func():
			GameState.reset_progress()
			_refresh()
			SFX.play("back", -4.0)
			_close_modals()
		)
		col.add_child(reset)
	)
