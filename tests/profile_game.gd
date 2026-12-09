extends SceneTree
## Repeatable CPU benchmark; headless results do not measure rendering or mobile GPU cost.

func _initialize() -> void:
	await process_frame
	var gs = root.get_node("GameState")
	gs.save_path = "user://delivery_profile_only.save"
	gs.settings.city_level = 2
	gs.settings["world_seed"] = 11
	gs.settings.touch_controls = "off"
	gs.settings.sfx = false
	OS.low_processor_usage_mode_sleep_usec = 0
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	game.player.input_enabled = false
	for i in 90:
		await process_frame
	var samples: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 900:
		await process_frame
		var now := Time.get_ticks_usec()
		samples.append((now - last) / 1000.0)
		last = now
	samples.sort()
	var total := 0.0
	for ms in samples:
		total += ms
	print("PROFILE mode=%s seed=11 city=Sprawl avg=%.3fms p95=%.3fms p99=%.3fms nodes=%d resources=%d" % [
		DisplayServer.get_name(), total / samples.size(), samples[855], samples[891],
		get_node_count(), int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))])
	# Isolated traffic work, excluding rendering, frame limiting and file I/O.
	game.traffic.set_physics_process(false)
	var traffic_samples: Array[float] = []
	for run in 5:
		var start := Time.get_ticks_usec()
		for tick in 1800:
			game.traffic._physics_process(1.0 / 60.0)
		traffic_samples.append((Time.get_ticks_usec() - start) / 1800.0)
	traffic_samples.sort()
	print("TRAFFIC median_us_per_tick=%.3f cars=%d" % [traffic_samples[2], game.traffic.cars.size()])
	game.queue_free()
	await process_frame
	quit(0)
