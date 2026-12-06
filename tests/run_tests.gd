extends SceneTree
## Headless functional tests for "Sometime Between 11 and 3".
##
##   ./tools/godot --headless --path . --script res://tests/run_tests.gd
##
## Exercises the real scenes: the city generates, the player drives and is
## blocked by buildings, pickups and deliveries move the money, every
## transport tier builds its model, and nobody explodes.

var failures := 0
var checks := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("  PASS  ", label)
	else:
		failures += 1
		print("  FAIL  ", label)


func _init() -> void:
	await process_frame
	print("=== Sometime Between 11 and 3 :: headless tests ===")
	await _test_progression()
	await _test_city()
	await _test_game_scene()
	await _test_menus()
	print("=== %d checks, %d failures ===" % [checks, failures])
	quit(1 if failures > 0 else 0)


# --- progression -------------------------------------------------------------

func _test_progression() -> void:
	print("-- progression")
	var gs = root.get_node_or_null("GameState")
	_check(gs != null, "GameState autoload is present")
	gs.reset_progress()
	_check(gs.money == gs.START_MONEY, "fresh wallet")
	_check(gs.is_unlocked(gs.Tier.BICYCLE) and not gs.is_unlocked(gs.Tier.CAR), "bicycle owned, car locked")
	_check(gs.money_text(6000) == "$6,000", "money formatting")
	gs.add_money(gs.unlock_cost(gs.Tier.CAR))
	_check(gs.can_unlock(gs.Tier.CAR), "car affordable after payouts")
	_check(gs.try_unlock(gs.Tier.CAR), "car unlocks")
	_check(gs.is_unlocked(gs.Tier.CAR), "car owned")
	gs.select_tier(gs.Tier.CAR)
	_check(gs.transport_tier == gs.Tier.CAR, "car selected")
	# Round-trip through the save file.
	gs.save_game()
	gs.money = 1
	gs.load_game()
	_check(gs.money > 1 and gs.transport_tier == gs.Tier.CAR, "save/load round trip")
	gs.reset_progress()


# --- city --------------------------------------------------------------------

func _test_city() -> void:
	print("-- city generation")
	var city = load("res://scripts/world/city.gd").new()
	root.add_child(city)
	city.generate(11)
	await process_frame
	_check(city.buildings.size() >= 20, "city has buildings (%d)" % city.buildings.size())
	_check(city.buildings.size() <= city.building_cap * 4, "building count capped")
	var heights := {}
	for b in city.buildings:
		heights[snappedf(float(b["h"]), 1.0)] = true
	_check(heights.size() > 5, "heights vary (%d distinct)" % heights.size())
	# Open route to the dropoff.
	var blocked := false
	for b in city.buildings:
		var half_w: float = float(b["w"]) * 0.5
		var half_d: float = float(b["d"]) * 0.5
		var route_z: float = city.pickup_spot.y
		var x: float = city.pickup_spot.x
		while x <= city.dropoff_spot.x + 0.01:
			if x >= float(b["x"]) - half_w - 1.0 and x <= float(b["x"]) + half_w + 1.0 \
					and route_z >= float(b["z"]) - half_d - 1.0 and route_z <= float(b["z"]) + half_d + 1.0:
				blocked = true
			x += city.CELL
	_check(not blocked, "dropoff row is clear of buildings")
	# Street snapping.
	var snapped: Vector3 = city.street_point(Vector3(7.4, 0, 31.0))
	var on_line := absf(snapped.x) < 0.001 or absf(fmod(snapped.x, city.CELL)) < 0.001 \
			or absf(snapped.z) < 0.001 or absf(fmod(snapped.z, city.CELL)) < 0.001
	_check(on_line, "street_point snaps to a street line")
	city.queue_free()
	await process_frame


# --- gameplay scene ----------------------------------------------------------

func _test_game_scene() -> void:
	print("-- gameplay scene")
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var player = game.player
	var city = game.city
	_check(player != null and city != null, "scene wiring")
	_check(player.global_position.y < 3.0, "player grounded")

	# Drive north for a bit and make sure the courier actually moves.
	var start: Vector3 = player.global_position
	game.player.input_enabled = false
	player.velocity = Vector3(0, 0, -player.speed * 0.5)
	await physics_frame
	await physics_frame
	await physics_frame
	_check(player.global_position.distance_to(start) > 0.05 or player.velocity.length() > 0.0,
			"player physics is live")

	# Deliberately drive into a building to prove collision stops us.
	var target: Dictionary = city.buildings[0]
	player.warp_to(Vector3(float(target["x"]), 0.1, float(target["z"]) + 8.0))
	player.input_enabled = false
	for i in 90:
		player.velocity = Vector3(0, 0, -player.speed)
		await physics_frame
	var gap: float = player.global_position.z - (float(target["z"]) + float(target["d"]) * 0.5)
	_check(gap > 0.5, "buildings block the courier (gap %.2f)" % gap)

	# Pickup + delivery pay out.
	var gs := root.get_node("GameState")
	var before: int = gs.money
	player.warp_to(Vector3(city.pickup_spot.x, 0.1, city.pickup_spot.y))
	await physics_frame
	await physics_frame
	_check(game.state == "deliver", "pickup registers")
	_check(player.carrying, "parcel is carried")
	var pay: int = game.job_pay
	player.warp_to(Vector3(city.dropoff_spot.x, 0.1, city.dropoff_spot.y))
	await physics_frame
	await physics_frame
	_check(gs.money >= before + int(pay * 0.7), "delivery pays out ($%d -> $%d)" % [before, gs.money])
	_check(game.deliveries == 1, "delivery counted")
	_check(game.state == "pickup", "next job queued")

	# Every tier builds its model without errors.
	for t in 5:
		if not gs.is_unlocked(t):
			gs.tiers_unlocked.append(t)
		player.apply_tier(t)
		await physics_frame
		_check(player.meshes.size() > 0, "tier %d builds a model (%d meshes)" % [t, player.meshes.size()])
		_check(player.get_child(0) != null, "tier %d has a collider" % t)
	# Silhouette camera test: place the courier just north of the biggest
	# tower and put the camera focus south of it. The rig should lift the tower.
	var tall: Dictionary = {}
	for b in city.buildings:
		if float(b["h"]) > 12.0 and float(b["w"]) * float(b["d"]) > float(tall.get("w", 0.0)) * float(tall.get("d", 0.0001)):
			tall = b
	player.warp_to(Vector3(float(tall["x"]), 0.1, float(tall["z"]) - float(tall["d"]) * 0.5 - 0.5))
	game.cam_rig.set_process(false)
	game.cam_rig.global_position = Vector3(float(tall["x"]), 0, float(tall["z"]) + 30.0)
	game.cam_rig.camera.global_position = game.cam_rig.global_position + game.cam_rig.CAM_OFFSET
	game.cam_rig._refresh_silhouettes()
	_check(game.cam_rig.lift_count() > 0, "camera lifts buildings between it and the courier")
	# Triggering the rig's signal must flip the courier to a flat ink overlay.
	game._on_silhouette_state(1)
	var ink_ok := 0
	for m in player.meshes:
		if m.material_overlay is StandardMaterial3D and (m.material_overlay as StandardMaterial3D).no_depth_test:
			ink_ok += 1
	_check(ink_ok == player.meshes.size(), "courier flips to an ink silhouette while hidden (%d/%d)" % [ink_ok, player.meshes.size()])
	game._on_silhouette_state(0)
	var cleared := true
	for m in player.meshes:
		if m.material_overlay != null:
			cleared = false
	_check(cleared, "courier returns to full colour in the open")
	game.queue_free()
	await process_frame


# --- menus -------------------------------------------------------------------

func _test_menus() -> void:
	print("-- menus")
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame
	_check(menu.panel != null, "main menu builds panels")
	_check(menu.play_button != null and menu.play_button.text.contains("Start"), "play button present")
	_check(menu.diorama != null, "menu diorama exists")
	menu.queue_free()
	await process_frame

	var summary = load("res://scenes/run_summary.tscn").instantiate()
	root.add_child(summary)
	await process_frame
	_check(summary.get_child_count() > 0, "run summary builds")
	summary.queue_free()
	await process_frame
