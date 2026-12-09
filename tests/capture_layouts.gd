extends SceneTree
## Rendered layout checks. Run with a graphical Compatibility renderer:
## godot --path . --rendering-method gl_compatibility --script res://tests/capture_layouts.gd
## Captures are genuine engine screenshots, not offline scene approximations.

var failures := 0
var menu: Node
var output := "res://docs/preview"

func _settle() -> void:
	for frame in 5:
		await process_frame
	await RenderingServer.frame_post_draw

func _check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1

func _capture(filename: String) -> void:
	await _settle()
	root.get_texture().get_image().save_png(output.path_join(filename + ".png"))

func _init() -> void:
	await process_frame
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	if DisplayServer.get_name() == "headless":
		push_error("Layout captures need a graphical display driver.")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	var gs = root.get_node("GameState")
	var controls = root.get_node("Controls")
	gs.save_path = "user://layout_review_only.save"
	gs.reset_progress()
	gs.settings.touch_controls = "on"
	gs.settings.camera_zoom = 1.0
	gs.settings.clock_mode = false
	gs.settings["world_seed"] = 82
	for dimensions in [Vector2i(390, 844), Vector2i(320, 568), Vector2i(844, 390), Vector2i(768, 1024), Vector2i(1440, 900), Vector2i(1280, 720), Vector2i(2560, 1080), Vector2i(1080, 2340)]:
		DisplayServer.window_set_size(dimensions)
		await _settle()
		menu = load("res://scenes/main_menu.tscn").instantiate()
		root.add_child(menu)
		await _settle()
		var tag := "%dx%d" % [dimensions.x, dimensions.y]
		var canvas := root.get_visible_rect().size
		var button_pixels: float = menu.play_button.get_global_rect().size.y * dimensions.x / canvas.x
		_check(button_pixels >= 48, tag + " primary action is at least 48 screen pixels tall")
		_check(menu.content.get_combined_minimum_size().x <= menu.root.size.x - 47, tag + " menu fits without horizontal overflow")
		await _capture("menu_" + tag)
		if dimensions == Vector2i(390, 844):
			for entry in [["rides", "_show_ride"], ["help", "_show_help"], ["settings", "_show_settings"], ["controls", "_show_controls"]]:
				menu.call(entry[1])
				await _settle()
				_check(Rect2(Vector2.ZERO, canvas).encloses(menu.modal.get_global_rect()), entry[0] + " panel stays inside display")
				var body: Control = menu.modal_scroll.get_child(0)
				_check(body.get_combined_minimum_size().x <= menu.modal_scroll.size.x + 1, entry[0] + " fits portrait modal")
				await _capture(entry[0] + "_portrait")
				menu._close_modals()
		menu.queue_free()
		await process_frame
		if true: # Gameplay controls must fit every supported orientation.
			var game = load("res://scenes/game.tscn").instantiate()
			root.add_child(game)
			await _settle()
			var touch = game.get_node("TouchControls")
			var screen_rect := Rect2(Vector2.ZERO, root.get_visible_rect().size)
			for name in ["Ride", "Pause", "Brake", "Turbo"]:
				var button: Control = touch.get_node("Root/Cluster/" + name)
				_check(screen_rect.encloses(button.get_global_rect()), tag + " " + name + " stays on screen")
				var pixels: float = button.size.y * touch.pixels_per_unit() / controls.touch_density
				_check(pixels >= 47.9, tag + " " + name + " meets its touch target")
			var ride_button: Control = touch.get_node("Root/Cluster/Ride")
			_check(not ride_button.get_global_rect().intersects(game.hud._right.get_global_rect()), tag + " toolbar clears ride text")
			_check(not game.hud.map.get_global_rect().intersects(ride_button.get_global_rect()), tag + " minimap clears toolbar")
			_check(not game.hud.map.get_global_rect().intersects(game.hud.dest_label.get_global_rect()), tag + " minimap clears objective")
			await _capture("game_" + tag)
			load("res://scripts/audio/sfx.gd").play("pickup")  # Audio must survive menu -> game transitions.
			if dimensions.x == 390:
				game._toggle_pause()
				await _capture("pause_portrait")
				game._toggle_pause()
			game.queue_free()
			await process_frame
	DisplayServer.window_set_size(Vector2i(390, 844))
	await _settle()
	gs.record_run(123, 3)
	var summary = load("res://scenes/run_summary.tscn").instantiate()
	root.add_child(summary)
	await _capture("summary_portrait")
	summary.queue_free()
	await process_frame
	for suffix in ["", ".bak", ".tmp"]:
		var path := ProjectSettings.globalize_path(gs.save_path + suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("Layout failures: ", failures)
	quit(1 if failures else 0)

