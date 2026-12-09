extends SceneTree
## Integration regressions for jobs, save recovery, traffic, inputs and UI focus.
var failed := 0
var checks := 0
var game: Node

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error("FAIL " + label)

func _initialize() -> void:
	await process_frame
	var gs = root.get_node("GameState")
	gs.save_path = "user://delivery_development_only.save"
	gs.settings = gs.DEFAULT_SETTINGS.duplicate(true)
	gs.settings.sfx = false
	gs.settings.world_seed = 82
	gs.reset_progress()
	var watchdog := create_timer(90.0)
	watchdog.timeout.connect(func(): quit(1))
	for test in ["test_saves", "test_inputs", "test_jobs", "test_driving", "test_control_response", "test_traffic", "test_focus"]:
		if await call(test) != true:
			failed += 1
			push_error("Aborted test: " + test)
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = gs.save_path + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("DEVELOPMENT %d checks, %d failures" % [checks, failed])
	quit(1 if failed > 0 else 0)

func test_saves() -> bool:
	var gs = root.get_node("GameState")
	gs.money = 123
	gs.save_game()
	gs.money = 456
	gs.save_game()
	var file := FileAccess.open(gs.save_path, FileAccess.WRITE)
	file.store_string("{truncated")
	file.close()
	gs.load_game()
	check(gs.money == 123 and not gs.save_notice.is_empty(), "corrupt primary recovers last good backup")
	gs.money = 789
	gs.save_game()
	check(int(DeliverySaveStore.read(gs.save_path + ".bak").money) == 123, "recovery never rotates corrupt primary over backup")
	# Versionless fixture matches the previously shipped schema.
	var legacy := {"money": 250, "transport_tier": 2, "tiers_unlocked": [0, 1, 2], "settings": {"camera_zoom": 500, "touch_controls": "invalid", "city_level": -4}}
	check(DeliverySaveStore.write(gs.save_path, legacy) == OK, "legacy save fixture written")
	gs.load_game()
	check(gs.money == 250 and gs.transport_tier == 2, "versionless progression migrates")
	check(gs.settings.camera_zoom == 1.8 and gs.settings.city_level == 0 and gs.settings.touch_controls == "auto", "settings validated and clamped")
	legacy.version = 999
	DeliverySaveStore.write(gs.save_path, legacy)
	gs.load_game()
	check(gs.save_blocked, "future schema refuses to load or autosave")
	gs.money = 1
	gs.save_game()
	check(int(DeliverySaveStore.read(gs.save_path).version) == 999, "future save remains untouched")
	gs.save_blocked = false
	gs.settings = gs.DEFAULT_SETTINGS.duplicate(true)
	gs.settings.sfx = false
	gs.settings.world_seed = 82
	gs.reset_progress()
	return true

func test_inputs() -> bool:
	var controls = root.get_node("Controls")
	var gs = root.get_node("GameState")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_K
	check(controls.rebind("turbo", key).is_empty(), "physical keyboard rebind accepted")
	check(InputMap.action_has_event("turbo", key), "new key reaches action")
	check(not controls.rebind("cycle_ride", key).is_empty(), "conflicting binding rejected")
	key.physical_keycode = KEY_ESCAPE
	check(not controls.rebind("turbo", key).is_empty(), "Escape cannot be captured")
	gs.save_game()
	gs.load_game()
	controls.apply_saved()
	key.physical_keycode = KEY_K
	check(InputMap.action_has_event("turbo", key), "binding survives save and reload")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_Y
	check(controls.rebind("cycle_ride", pad).is_empty(), "gamepad remap accepted")
	var bound := false
	for event in InputMap.action_get_events("cycle_ride"):
		if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_Y:
			bound = event.device == -1
	check(bound, "remapped controller works for any device ID")
	key.physical_keycode = KEY_I
	check(controls.rebind("move_up", key).is_empty(), "free an original movement key")
	key.physical_keycode = KEY_W
	check(controls.rebind("move_down", key).is_empty(), "reuse freed movement key")
	key.physical_keycode = KEY_S
	check(controls.rebind("move_up", key).is_empty(), "complete movement key swap")
	controls.apply_saved()
	check(InputMap.action_has_event("move_up", key), "saved swaps apply independently of dictionary order")
	key.physical_keycode = KEY_W
	check(InputMap.action_has_event("move_down", key), "both swapped actions survive restore")
	key.physical_keycode = KEY_K
	controls.reset_bindings()
	check(not InputMap.action_has_event("turbo", key), "defaults restore without stale bindings")
	var motion := InputEventJoypadMotion.new()
	motion.axis = JOY_AXIS_LEFT_X
	motion.axis_value = 1.0
	check(InputMap.action_has_event("move_right", motion), "left stick maps to movement")
	return true

func test_jobs() -> bool:
	var gs = root.get_node("GameState")
	gs.tiers_unlocked.assign([0, 1, 2, 3, 4])
	game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	game.player.input_enabled = false
	check(game.world_seed == 82 and game.city.landmarks.size() == 3, "selected seed and landmarks reach gameplay")
	check(game.job.id == "standard", "first job teaches standard delivery")
	for job in DeliveryCatalog.JOBS:
		game.job = job
		game.job_pay = 100
		game.state = "deliver"
		game.pickup_tier = job.preferred_tier
		game.job_deadline = 30.0
		game.job_elapsed = 0.0
		game.parcel_intact = true
		var base := int(round(100 * game.player.PAY_MULT[job.preferred_tier]))
		check(game.preview_pay(job.preferred_tier) >= base, job.id + " preferred ride earns bonus")
		if job.id == "express":
			var on_time: int = game.preview_pay(3)
			game.job_elapsed = 31.0
			check(game.preview_pay(3) == on_time - job.bonus_cash, "late express loses only the tip")
		if job.id == "fragile":
			var intact: int = game.preview_pay(1)
			game.player.carrying = true
			game._on_hard_impact(12.0)
			check(game.preview_pay(1) == intact - job.bonus_cash, "hard impact loses only care tip")
	game.player.carrying = true
	var previous_tier: int = game.player.tier
	game._cycle_ride()
	check(game.player.tier == previous_tier, "cargo cannot change vehicle to exploit payout or teleport")
	game.player.carrying = false
	game.deliveries = 1
	var seen := {}
	var last := ""
	for i in 40:
		game._start_job()
		seen[game.job.id] = true
		check(game.job.id != last, "jobs do not repeat consecutively")
		last = game.job.id
	check(seen.size() == 4, "all four job types are offered when eligible")
	game.player.feedback()
	await create_timer(0.4).timeout
	check(game.player.visual.scale.is_equal_approx(Vector3.ONE), "feedback returns to rest")
	game.queue_free()
	await process_frame
	return true

func test_driving() -> bool:
	game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	game.traffic.set_physics_process(false)
	game.player.set_physics_process(false)
	game.player.input_enabled = false
	game.player.apply_tier(1)
	var velocities: Array[float] = []
	for rate in [30, 144]:
		game.player.warp_to(Vector3(1000, 0.1, 1000))
		game.player.velocity = Vector3(23, 0, 0)
		for tick in rate:
			game.player._physics_process(0.25 / rate)
		velocities.append(game.player.velocity.x)
	check(absf(velocities[0] - velocities[1]) < 0.01, "braking agrees at 30 and 144 steps")
	check(absf(velocities[0] - maxf(0.0, 23.0 - game.player.TIERS[1].braking * 0.25)) < 0.1, "bicycle braking matches its configured rate")
	game.player.set_physics_process(true)
	var wall: Dictionary = game.city.buildings[0]
	for candidate in game.city.buildings:
		if candidate.w * candidate.d > wall.w * wall.d:
			wall = candidate
	for tier in [0, 1, 2, 4]:
		game.player.apply_tier(tier)
		game.player.warp_to(Vector3(wall.x, 0.1, wall.z + wall.d * 0.5 + 5.0))
		var speed: float = game.player.TIERS[tier].speed * maxf(1.0, game.player.TIERS[tier].turbo)
		for tick in 45:
			game.player.velocity = Vector3(0, 0, -speed)
			await physics_frame
		check(game.player.global_position.z > wall.z + wall.d * 0.5, "tier %d cannot tunnel through a building at maximum turbo" % tier)
	game.queue_free()
	await process_frame
	return true


func test_control_response() -> bool:
	var handling = load("res://scripts/game/handling.gd")
	var bike = DeliveryCatalog.VEHICLES[1].movement()
	var car = DeliveryCatalog.VEHICLES[2].movement()
	var semi = DeliveryCatalog.VEHICLES[4].movement()
	var slow: Dictionary = handling.step(Vector2.UP * 0.25, Vector2.ZERO, Vector2.UP, bike, 1.0, false, 1.0, true)
	var fast: Dictionary = handling.step(Vector2.UP, Vector2.ZERO, Vector2.UP, bike, 1.0, false, 1.0, true)
	check(slow.velocity.length() < fast.velocity.length() * 0.4, "quarter stick gives a genuinely slower cruise")
	var turning: Dictionary = handling.step(Vector2.RIGHT, Vector2.UP * 12.0, Vector2.UP, car, 0.1, false, 1.0, true)
	check(turning.heading.dot(Vector2.RIGHT) < 0.9 and turning.heading.x > 0.0, "car starts a bounded turn instead of snapping sideways")
	check(turning.velocity.normalized().dot(turning.heading) > 0.99, "vehicle travels along its heading")
	var hauling: Dictionary = handling.step(Vector2.RIGHT, Vector2.UP * 12.0, Vector2.UP, semi, 0.1, false, 1.0, true)
	check(hauling.heading.x < turning.heading.x, "semi turns more slowly than the car")
	var backwards: Dictionary = handling.step(Vector2.DOWN, Vector2.ZERO, Vector2.UP, car, 0.25, false, 1.0, true)
	check(backwards.velocity.y > 0.0 and backwards.heading.dot(Vector2.UP) > 0.99, "stopped car reverses without spinning around")
	var stopping: Dictionary = handling.step(Vector2.DOWN, Vector2.UP * 12.0, Vector2.UP, car, 0.1, false, 1.0, true)
	check(stopping.velocity.y < 0.0 and stopping.velocity.length() < 12.0, "opposite direction brakes a moving car before reversing")
	var coast: Dictionary = handling.step(Vector2.ZERO, Vector2.UP * 14.0, Vector2.UP, bike, 0.1, false, 1.0, true)
	var brake: Dictionary = handling.step(Vector2.ZERO, Vector2.UP * 14.0, Vector2.UP, bike, 0.1, true, 1.0, true)
	check(brake.velocity.length() < coast.velocity.length(), "brake stops faster than releasing the stick")
	game = load("res://scenes/game.tscn").instantiate()
	var gs = root.get_node("GameState")
	gs.settings.touch_controls = "on"
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	game.player.frozen = true
	var touch = game.get_node("TouchControls")
	touch.release_all()
	var normal: Dictionary = touch.layout_metrics(Vector2(390, 844), 1.0)
	var retina: Dictionary = touch.layout_metrics(Vector2(1170, 2532), 3.0)
	check(is_equal_approx(normal.stick, retina.stick / 3.0), "touch stick keeps the same logical size on a 3x phone")
	check(is_equal_approx(retina.primary / 3.0, 64.0), "high-density screens retain 64-point pedals")
	var centre: Vector2 = touch.stick_centre()
	var press := InputEventScreenTouch.new()
	press.index = 5
	press.position = centre
	press.pressed = true
	touch.feed(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 5
	drag.position = centre + Vector2.RIGHT * touch.stick_radius() * 0.45
	touch.feed(drag)
	await process_frame
	var controls = root.get_node("Controls")
	var partial: float = controls.movement_vector().length()
	drag.position = centre + Vector2.RIGHT * touch.stick_radius()
	touch.feed(drag)
	await process_frame
	check(partial > 0.0 and partial < controls.movement_vector().length() * 0.5, "touch drag magnitude reaches gameplay without becoming a full-strength press")
	press.pressed = false
	touch.feed(press)
	await process_frame
	check(not controls.touch_active, "releasing the stick clears touch ownership")
	var button: Control = touch.get_node("Root/Cluster/Brake")
	press.index = 6
	press.position = button.get_global_rect().get_center()
	press.pressed = true
	touch.feed(press)
	await process_frame
	check(Input.is_action_pressed("brake"), "touch brake drives the shared action")
	touch.release_all()
	check(not Input.is_action_pressed("brake"), "focus loss clears a held brake")
	game.queue_free()
	await process_frame
	check(not controls.touch_active and controls.touch_vector == Vector2.ZERO, "leaving gameplay cannot retain a stale touch direction")
	gs.settings.touch_controls = "off"
	return true


func test_traffic() -> bool:
	game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	game.player.frozen = true
	game.player.tier = 3 # Aerial player cannot hold up test traffic.
	game.traffic.set_physics_process(false)
	var start: Array[Vector3] = []
	for car in game.traffic.cars:
		start.append(car.node.position)
	var states := {}
	for tick in 7200:
		game.traffic._physics_process(1.0 / 60.0)
		for car in game.traffic.cars:
			states[car.state] = true
	var moved := 0
	for i in game.traffic.cars.size():
		if start[i].distance_to(game.traffic.cars[i].node.position) > 1.0:
			moved += 1
	check(moved == start.size(), "all cars make progress through a two-minute simulation")
	check(states.has("yield"), "traffic obeys crossroad phases")
	check(game.traffic.neighbour_checks < start.size() * (start.size() - 1), "traffic perception uses local neighbours")
	var seconds: float = game.traffic.simulation_seconds
	game._toggle_pause()
	await physics_frame
	await physics_frame
	check(game.traffic.simulation_seconds == seconds, "pause freezes traffic signal time")
	game.queue_free()
	await process_frame
	return true

func test_focus() -> bool:
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame
	check(root.gui_get_focus_owner() == menu.play_button, "main menu opens with Play focused")
	for method in ["_show_ride", "_show_help", "_show_settings", "_show_controls"]:
		menu.call(method)
		await process_frame
		await process_frame
		var focus := root.gui_get_focus_owner()
		check(focus != null and menu.modal.is_ancestor_of(focus), method + " traps focus in modal")
		check(menu.overlay.modulate.a == 1.0, method + " restores visible modal after reopen")
		menu._close_modals()
		check(root.gui_get_focus_owner() == menu.play_button, "closing modal restores focus")
	menu.queue_free()
	await process_frame
	var summary = load("res://scenes/run_summary.tscn").instantiate()
	root.add_child(summary)
	await process_frame
	await process_frame
	check(root.gui_get_focus_owner() != null, "summary has controller focus")
	summary.queue_free()
	await process_frame
	return true
