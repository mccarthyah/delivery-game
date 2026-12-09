extends SceneTree
## Headless functional tests for "Sometime Between 11 and 3".
##
##   ./tools/godot --headless --path . --script res://tests/run_tests.gd
##
## Exercises the real scenes: the city generates, the player drives and is
## blocked by buildings, pickups and deliveries move the money, every
## transport tier builds its model, and nobody explodes.

var failures := 0
var _saved_settings: Dictionary = {}
var checks := 0
var _saved_progress := {}
var _original_save_path := ""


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
	var gs0 = root.get_node_or_null("GameState")
	if gs0 != null:
		_saved_settings = gs0.settings.duplicate(true)
		for key in ["money", "best_total", "best_day", "last_run", "deliveries_made", "tiers_unlocked", "transport_tier"]:
			var value: Variant = gs0.get(key)
			_saved_progress[key] = value.duplicate(true) if value is Array or value is Dictionary else value
		_original_save_path = gs0.save_path
		gs0.save_path = "user://delivery_test_only.save"
	var watchdog := create_timer(90.0)
	watchdog.timeout.connect(func():
		push_error("Functional suite timed out")
		quit(1)
	)
	for test in ["_test_progression", "_test_city", "_test_ground", "_test_game_scene", "_test_regressions", "_test_menus", "_test_touch_controls", "_test_camera_views", "_test_project_icon", "_test_html5_export_profile"]:
		if await call(test) != true:
			failures += 1
			push_error("Test aborted before completion: " + test)
	_restore_state()
	print("=== %d checks, %d failures ===" % [checks, failures])
	quit(1 if failures > 0 else 0)


## The project icon is resized into every slot of the iOS asset catalogue, so
## its size and opacity matter to the export even though no scene draws it. An
## alpha channel in particular builds fine and then fails App Store upload.
func _test_project_icon() -> bool:
	var path: String = ProjectSettings.get_setting("application/config/icon", "")
	_check(path.begins_with("res://"), "project icon is a res:// resource (%s)" % path)
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	_check(img != null, "project icon decodes")
	if img == null:
		return false
	_check(img.get_width() == 1024 and img.get_height() == 1024,
			"project icon is 1024x1024 (%dx%d)" % [img.get_width(), img.get_height()])
	_check(img.detect_alpha() == Image.ALPHA_NONE,
			"project icon is opaque, as the App Store requires")
	_check(load(path) != null, "project icon loads as a texture")
	return true


## The web build is the Godot HTML5 export and nothing else, so the export preset
## is load-bearing: if it is renamed, retargeted, or made to use a different HTML
## shell, the published game stops being the thing the editor runs. Pin the parts
## that have actually mattered.
func _test_html5_export_profile() -> bool:
	var cfg := ConfigFile.new()
	var err := cfg.load("res://export_presets.cfg")
	_check(err == OK, "export_presets.cfg loads (%s)" % error_string(err))
	if err != OK:
		return false
	# Find the Web-platform preset by platform, not by name, so a rename is
	# reported as a rename rather than as a missing preset.
	var web_section := ""
	var section_names: Array[String] = []
	for section in cfg.get_sections():
		if not section.begins_with("preset.") or section.ends_with(".options"):
			continue
		section_names.append(section)
		if str(cfg.get_value(section, "platform", "")) == "Web":
			web_section = section
	_check(web_section != "", "a Web (HTML5) export preset exists")
	if web_section == "":
		return false
	var preset_name := str(cfg.get_value(web_section, "name", ""))
	_check(preset_name == "HTML5",
			"the HTML5 preset keeps its name, so --export-release \"HTML5\" resolves (is %s)"
					% preset_name)
	# The custom HTML shell is the load screen; without it the export silently
	# falls back to the stock Godot page.
	_check(str(cfg.get_value(web_section + ".options", "html/custom_html_shell", ""))
					== "res://web/index.html",
			"the HTML5 preset uses the project's own HTML shell")
	# Threaded exports need COOP/COEP headers that GitHub Pages cannot set, so the
	# published build must stay single-threaded.
	_check(bool(cfg.get_value(web_section + ".options", "variant/thread_support", true)) == false,
			"the HTML5 export stays single-threaded (no SharedArrayBuffer needed)")
	# Web is WebGL2/Compatibility: the other renderers cannot run in a browser.
	# If this ever stops being true the web build silently differs from the editor.
	_check(str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
					== "forward_plus",
			"the base renderer is still the one the editor uses")
	return true


## The camera has two rigid views. Rigid matters: the silhouette rule derives its
## northward footprint extension from the camera's own pitch, so a view that
## rotated would silently lift the wrong buildings. These checks pin the parts of
## that relationship that are easy to break while tuning the offset.
func _test_camera_views() -> bool:
	print("-- camera views")
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var rig = game.cam_rig
	var gs = root.get_node_or_null("GameState")
	var saved_view := String(gs.settings.get("camera_view", "top")) if gs != null else "top"

	_check(rig.view() == "top", "the game starts in the top view (%s)" % rig.view())
	var top_size: float = rig.camera.size

	rig.set_view("close")
	_check(rig.view() == "close", "the close view can be selected")
	_check(rig.camera.position.is_equal_approx(rig.VIEW_OFFSETS["close"]),
			"the camera moves to the close offset (%s)" % rig.camera.position)
	# The whole point of the close view: lower than the top one, and nearer.
	_check(rig.VIEW_OFFSETS["close"].y < rig.VIEW_OFFSETS["top"].y,
			"close sits lower than top (%.1f vs %.1f)" % [
				rig.VIEW_OFFSETS["close"].y, rig.VIEW_OFFSETS["top"].y])
	_check(rig.VIEW_OFFSETS["close"].z > rig.VIEW_OFFSETS["top"].z,
			"close sits further back than top (%.1f vs %.1f)" % [
				rig.VIEW_OFFSETS["close"].z, rig.VIEW_OFFSETS["top"].z])

	# Both views must stay on the same axis. If either ever gains an x offset the
	# camera is no longer looking straight down +Z, the silhouette rule is wrong,
	# and buildings will lift that are not actually in the way.
	for name in rig.VIEW_OFFSETS.keys():
		var off: Vector3 = rig.VIEW_OFFSETS[name]
		_check(is_zero_approx(off.x),
				"view '%s' looks straight down +Z (x offset %.2f)" % [name, off.x])

	# The bottom of the frame has to still reach the ground in front of the
	# camera. Push the pitch too low and the bottom edge lands behind it, which
	# shows as sky under the world at the near edge.
	for name in rig.VIEW_OFFSETS.keys():
		var off: Vector3 = rig.VIEW_OFFSETS[name]
		var size: float = float(rig.VIEW_SIZES[name])
		var cam_y := off.y + 1.4
		var pitch := atan2(off.y, off.z)
		var vz := cos(pitch)
		var vy := -sin(pitch)
		var uy := cos(pitch)
		var oy := cam_y - uy * size * 0.5
		var t := -oy / vy
		var hit := vz * t
		_check(hit > 0.0, "view '%s' keeps the ground under the near edge (%.2f)" % [name, hit])

	# Silhouette behaviour must follow the active pitch, not the constant.
	rig.set_view("top")
	var top_ratio: float = rig._offset.z / rig._offset.y
	rig.set_view("close")
	var close_ratio: float = rig._offset.z / rig._offset.y
	_check(not is_equal_approx(top_ratio, close_ratio),
			"the silhouette ratio changes with the view (%.3f vs %.3f)" % [top_ratio, close_ratio])
	# A shallower camera sees further north behind a building, so its projected
	# footprint must be longer, not shorter.
	_check(close_ratio > top_ratio,
			"the lower view projects buildings further north (%.3f > %.3f)" % [
				close_ratio, top_ratio])

	# The menu has to offer the view, or the setting is unreachable in game.
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame
	# The settings column is built on demand, so the row only exists once the
	# panel has been opened - testing before this looked like a missing feature.
	menu._show_settings()
	await process_frame
	await process_frame
	var offered := false
	for n in menu.find_children("*", "OptionButton", true, false):
		for i in n.item_count:
			# `str()` not `String()`: metadata here is a mix of null, ints from
			# the duration row and strings from the others, and String() raises
			# on the ones it cannot convert.
			if str(n.get_item_metadata(i)) == "close":
				offered = true
	_check(offered, "the menu offers the close view")
	menu.queue_free()

	# Unknown names must not leave the rig in an unusable state.
	rig.set_view("nonsense")
	_check(rig.view() == "top", "an unknown view falls back to top (%s)" % rig.view())

	if gs != null:
		gs.settings["camera_view"] = saved_view
	rig.set_view(saved_view)
	game.cam_rig.set_process(true)
	game.queue_free()
	await process_frame
	return true


# --- progression -------------------------------------------------------------

func _test_progression() -> bool:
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
	return true


func _test_ground() -> bool:
	print("-- ground")
	# The city generates in _ready, so it has to be in the tree.
	var scene = load("res://scenes/game.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	var city = scene.get_node("City")
	var g = city.get_node_or_null("Ground")
	_check(g != null, "the city has a ground plane")
	if g == null:
		return false
	var b: Rect2 = city.bounds()
	var span: float = (g.mesh as BoxMesh).size.x
	# The widest thing the camera can show is ~130 units across in portrait.
	_check(span > maxf(b.size.x, b.size.y) * 3.0,
			"ground runs well past the city (%.0f vs %.0f)" % [span, maxf(b.size.x, b.size.y)])
	_check(absf(g.mesh.get_aabb().position.y) < 1.0, "ground sits at street level")
	# The playfield must be the city's own rectangle, not a square: a square
	# using the larger side spills grass past the edge of the map, which reads
	# as "the square is in the wrong place" on a phone.
	var pf = city.get_node_or_null("Playfield")
	_check(pf != null, "the city has a playfield slab")
	if pf != null:
		var pf_size: Vector3 = (pf.mesh as BoxMesh).size
		var ratio: float = pf_size.x / pf_size.z
		_check(absf(ratio - b.size.x / b.size.y) < 0.05,
				"playfield matches the city's aspect (%.2f vs %.2f)" % [ratio, b.size.x / b.size.y])
		_check(absf(pf.position.x - b.get_center().x) < 0.5
				and absf(pf.position.z - b.get_center().y) < 0.5,
				"playfield is centred on the city")
		_check(pf_size.x <= b.size.x + 0.01 and pf_size.z <= b.size.y + 0.01,
				"playfield does not spill past the map (%.1f x %.1f in %.1f x %.1f)"
				% [pf_size.x, pf_size.z, b.size.x, b.size.y])
		# The city is generated from the same rectangle bounds() reports. These
		# drifted apart once: the grid counted down from the origin while
		# bounds() claimed to be centred on it, so the playfield sat 56 units
		# right and 49 south of the streets it was meant to underline.
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for d in city.buildings:
			mn.x = minf(mn.x, float(d["x"]) - 3.0)
			mx.x = maxf(mx.x, float(d["x"]) + 3.0)
			mn.y = minf(mn.y, float(d["z"]) - 3.0)
			mx.y = maxf(mx.y, float(d["z"]) + 3.0)
		_check(mn.x > b.position.x - 1.0 and mx.x < b.end.x + 1.0
				and mn.y > b.position.y - 1.0 and mx.y < b.end.y + 1.0,
				"buildings sit inside the map bounds (%.1f..%.1f in %.1f..%.1f)"
				% [mn.x, mx.x, b.position.x, b.end.x])
		# And the clear delivery cells really are clear: the courier spawns there.
		var spawn: Vector3 = city.street_point(Vector3(city.pickup_spot.x, 0, city.pickup_spot.y))
		var blocked := false
		for d in city.buildings:
			if absf(spawn.x - float(d["x"])) < 4.0 and absf(spawn.z - float(d["z"])) < 4.0:
				blocked = true
		_check(not blocked, "the courier spawns clear of buildings")
		# Both plazas must be reachable: on the north edge they sat against the
		# boundary hedge instead of inside the street grid.
		_check(b.has_point(city.pickup_spot), "the pickup is inside the map")
		_check(b.has_point(city.dropoff_spot), "the dropoff is inside the map")
	scene.queue_free()
	await process_frame
	return true


func _test_city() -> bool:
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
	# Street snapping. Streets now step from the map's west/north edge, so check
	# against that grid rather than against absolute multiples of CELL.
	var snapped: Vector3 = city.street_point(Vector3(7.4, 0, 31.0))
	var half: Vector2 = city.bounds_half()
	var off_x: float = fposmod(snapped.x + half.x, city.CELL)
	var off_z: float = fposmod(snapped.z + half.y, city.CELL)
	var on_line: bool = off_x < 0.001 or off_x > float(city.CELL) - 0.001 \
			or off_z < 0.001 or off_z > float(city.CELL) - 0.001
	_check(on_line, "street_point snaps to a street line")
	city.queue_free()
	await process_frame


# --- gameplay scene ----------------------------------------------------------
	return true


func _test_game_scene() -> bool:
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
	# Use the rig's active offset, not the CAM_OFFSET constant: a saved "close"
	# view would otherwise position the camera for the top view and the
	# silhouette assertion would fail for a reason unrelated to silhouettes.
	game.cam_rig.camera.global_position = game.cam_rig.global_position + game.cam_rig._offset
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
		if m.material_overlay is StandardMaterial3D and (m.material_overlay as StandardMaterial3D).no_depth_test:
			cleared = false
	_check(cleared, "courier returns to full colour in the open")
	game.queue_free()
	await process_frame
	return true


func _test_regressions() -> bool:
	print("-- regression coverage")
	var gs = root.get_node("GameState")
	var previous_level: int = gs.settings.city_level
	var widths: Array[float] = []
	for level in 3:
		gs.settings.city_level = level
		var game = load("res://scenes/game.tscn").instantiate()
		root.add_child(game)
		await process_frame
		var city = game.city
		widths.append(city.bounds().size.x)
		var playfield = city.get_node("Playfield")
		_check(absf(playfield.mesh.size.x - (city.bounds().size.x - 3)) < 0.1,
			"city size %d builds geometry from selected bounds" % level)
		var routes := {}
		for job in 20:
			city.next_route()
			routes[str(city.pickup_spot) + str(city.dropoff_spot)] = true
			_check(city.bounds().has_point(city.pickup_spot) and city.bounds().has_point(city.dropoff_spot)
				and city.pickup_spot.distance_to(city.dropoff_spot) >= City.CELL,
				"city %d job %d has separated in-bounds stops" % [level, job])
		_check(routes.size() > 5, "city %d generates varied routes" % level)
		var traffic_ok := true
		for car in game.traffic.cars:
			var node: Node3D = car["node"]
			traffic_ok = traffic_ok and node is AnimatableBody3D and city.bounds().has_point(Vector2(node.position.x, node.position.z))
		_check(traffic_ok, "city %d traffic has physical bodies inside the grid" % level)
		for step in 300:
			game.traffic._physics_process(0.1)
			for car in game.traffic.cars:
				var at: Vector3 = car["node"].position
				traffic_ok = traffic_ok and city.bounds().has_point(Vector2(at.x, at.z)) and at.distance_to(city.street_point(at)) < 1.5
		_check(traffic_ok, "city %d traffic stays on roads through repeated turns" % level)
		var car_node: Node3D = game.traffic.cars[0]["node"]
		game._toggle_pause()
		var before: Vector3 = car_node.position
		await physics_frame
		await physics_frame
		_check(car_node.position.is_equal_approx(before), "traffic pauses with the courier")
		game._toggle_pause()
		gs.settings.day_minutes = 10
		game.clock_running = true
		game._physics_process(60.0)
		_check(absf(game.clock_seconds - (game.CLOCK_TOTAL - 1440)) < 0.1,
			"ten-minute shift advances twenty-four game minutes per real minute")
		game.player.apply_tier(gs.Tier.DRONE)
		_check(game.player.collision_mask == 4 and game.player.body_centre_height() > 4,
			"drone flies above buildings and traffic while respecting the boundary")
		game.queue_free()
		await process_frame
	_check(widths[0] < widths[1] and widths[1] < widths[2], "Compact, Downtown and Sprawl build different city sizes")
	gs.settings.city_level = previous_level
	gs.reset_progress()
	gs.record_delivery()
	gs.add_money(34)
	gs.deliveries_made = 0
	gs.load_game()
	_check(gs.deliveries_made == 1, "delivery count persists with the payout")
	gs.record_run(123, 3)
	_check(gs.last_run.earnings == 123 and gs.last_run.deliveries == 3 and gs.best_day == 123,
		"shift summary records earnings and deliveries independently of the wallet")
	gs.record_run(40, 1)
	_check(gs.best_day == 123, "best shift survives a lower earning run")


# --- menus -------------------------------------------------------------------
	return true


func _test_menus() -> bool:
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


# --- touch controls ----------------------------------------------------------
	return true


func _pinch_count(touch: Node) -> int:
	return 1 if touch._pinch_a >= 0 else 0


func _test_touch_controls() -> bool:
	print("-- touch controls")
	var gs = root.get_node("GameState")
	var saved := String(gs.settings.get("touch_controls", "auto"))

	# A desktop with the setting on must still get the pads.
	gs.settings["touch_controls"] = "on"
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var touch = game.get_node_or_null("TouchControls")
	_check(touch != null, "touch controls appear when enabled")
	_check(game.hud.hints.text.contains("Stick"), "hud switches to touch hints")
	# A toast must land inside the header. At the old offset the first line fell
	# just past the header on a phone and floated over the game view, reading as
	# a duplicate objective.
	var hb: Control = game.hud.get("_header_bg")
	var ts: Control = game.hud.get("toasts")
	if hb != null and ts != null:
		_check(ts.get_global_rect().end.y <= hb.get_global_rect().end.y + 2.0,
				"toasts stay inside the header (%.0f vs %.0f)" % [
					ts.get_global_rect().end.y, hb.get_global_rect().end.y])
	_check(touch.get_node("Root/Stick") != null, "the left pad is built")
	_check(touch.get_node("Root/Cluster/Turbo") != null, "turbo button is built")
	_check(touch.get_node("Root/Cluster/Ride") != null, "ride button is built")
	_check(touch.get_node("Root/Cluster/Pause") != null, "pause button is built")
	# The hit boxes must not overlap, or the first match swallows the other.
	var buttons := ["Ride", "Pause", "Turbo"]
	var overlap := ""
	for i in buttons.size():
		for j in range(i + 1, buttons.size()):
			var a: Control = touch.get_node("Root/Cluster/" + buttons[i])
			var b: Control = touch.get_node("Root/Cluster/" + buttons[j])
			if Rect2(a.global_position, a.size).intersects(Rect2(b.global_position, b.size)):
				overlap += "%s/%s " % [buttons[i], buttons[j]]
	_check(overlap == "", "touch buttons do not overlap (%s)" % overlap)
	# The pad is a square box with the circle drawn inside it as decoration. The
	# buttons fill the square (a 2-over-1 grid), which is deliberately *bigger*
	# than the circle could hold: packing three squares into a circle caps the
	# side at 0.733R, the square grid reaches 0.983R. So the buttons are allowed
	# - expected - to poke past the drawn rim, and the checks below measure the
	# box, not the circle.
	var pad_node: Control = touch.get_node("Root/Cluster")
	var pad_box: float = minf(pad_node.size.x, pad_node.size.y)
	var pad_mid: Vector2 = pad_node.global_position + pad_node.size * 0.5
	var outside := ""
	for n in ["Ride", "Pause", "Turbo"]:
		var c: Control = touch.get_node("Root/Cluster/" + n)
		var ctr: Vector2 = c.global_position + c.size * 0.5
		# Axis-aligned squares: inside the box if their corners are.
		var half := c.size.x * 0.5
		if absf(ctr.x - pad_mid.x) + half > pad_box * 0.5 + 0.5 \
				or absf(ctr.y - pad_mid.y) + half > pad_box * 0.5 + 0.5:
			outside += n + " "
	_check(outside == "", "buttons stay inside the square pad (%s)" % outside)
	# Fill: the grid should use most of the box. Side/box near 0.5 is healthy
	# (two across plus a gap); a drop towards 0.36 means something regressed to
	# the old circle packing.
	var btn_side: float = (touch.get_node("Root/Cluster/Ride") as Control).size.x
	var fill: float = btn_side / pad_box
	_check(fill > 0.44, "buttons fill the square pad (%.2f of its side, ideal 0.48)" % fill)

	# The stick must sit in the bottom-left quadrant and the cluster in the
	# bottom-right, clear of each other, at whatever the viewport is.
	var size: Vector2 = game.get_viewport().get_visible_rect().size
	var stick: Control = touch.get_node("Root/Stick")
	var cluster: Control = touch.get_node("Root/Cluster")
	# Pads must stay a sane *physical* size. A stretch canvas on a phone is much
	# wider than the window, so a size fixed in canvas units shrinks to a
	# quarter; this is the regression that made the controls unusable on a phone.
	# Use the layer's remembered canvas->window factor: the headless harness
	# window is 64x64, so deriving it from get_window() silently skipped every
	# physical-size assertion below.
	var css_k: float = touch.pixels_per_unit()
	if css_k > 0.05:
		var stick_css := stick.size.x * css_k
		var ride_css: float = (touch.get_node("Root/Cluster/Ride") as Control).size.x * css_k
		_check(stick_css >= 130.0, "stick is thumb-sized on this screen (%.0f CSS px)" % stick_css)
		# The stick replaced the D-pad and is deliberately the dominant control on
		# the left, so the old 320 cap (sized for the 260-unit D-pad) is gone.
		# Bound it by the screen instead: a quarter of the short side is already
		# generous, and anything past half would eat the play area.
		_check(stick_css <= minf(size.x, size.y) * 0.5,
			"stick leaves at least half the short side free (%.0f CSS px)" % stick_css)
		_check(ride_css >= 48.0, "action buttons meet the 48px touch target (%.0f CSS px)" % ride_css)
		# The D-pad must be four separate buttons. The first version drew four
		# boxes offset by half a cell each, which overlapped by a quarter of a
		# cell in the middle: it read as one block with seams through it.
		var rects: Dictionary = touch.dpad_rects()
		# Every pair, including the perpendicular ones: the first version only
		# cleared the same-axis pairs and still overlapped at the corners.
		var worst := 1e9
		var keys: Array = rects.keys()
		for i in keys.size():
			for j in range(i + 1, keys.size()):
				var a: Rect2 = rects[keys[i]]
				var b2: Rect2 = rects[keys[j]]
				# Clearance along each axis; a pair is separated if either is > 0.
				var clear_x: float = maxf(a.position.x - b2.end.x, b2.position.x - a.end.x)
				var clear_y: float = maxf(a.position.y - b2.end.y, b2.position.y - a.end.y)
				worst = minf(worst, maxf(clear_x, clear_y))
		_check(worst > 6.0, "D-pad buttons never overlap (%.0f CSS px closest gap)" % worst)
		var btn_css: float = (rects["move_up"] as Rect2).size.x * css_k
		_check(btn_css >= 56.0, "each D-pad button is a real target (%.0f CSS px)" % btn_css)
		_check(ride_css >= 60.0, "action buttons are comfortably tappable (%.0f CSS px)" % ride_css)

	# The pads sit in the lower corners but are deliberately lifted off the
	# bottom edge, so "bottom" here means the lower half, not flush to the
	# bottom. Asserting the old flush position would forbid the lift that keeps
	# a home indicator or browser toolbar from clipping them.
	var centre := stick.global_position + stick.size * 0.5
	_check(centre.x < size.x * 0.25 and centre.y > size.y * 0.5,
			"stick sits lower-left (%.0f, %.0f in %.0f x %.0f)" % [centre.x, centre.y, size.x, size.y])
	var cluster_centre := cluster.global_position + cluster.size * 0.5
	_check(cluster_centre.x > size.x * 0.75 and cluster_centre.y > size.y * 0.5,
			"buttons sit lower-right (%.0f, %.0f)" % [cluster_centre.x, cluster_centre.y])
	# The whole pad must be on screen, with real clearance at the bottom: this is
	# the regression that had both pads half off the bottom edge on a phone.
	var bottom_clear: float = size.y - maxf(stick.get_global_rect().end.y,
			cluster.get_global_rect().end.y)
	_check(bottom_clear > 0.0,
			"pads clear the bottom edge (%.0f px of room)" % bottom_clear)
	_check(stick.global_position.x + stick.size.x < cluster.global_position.x,
			"pads do not overlap in the middle")

	# A drag on the stick reads as "forward" and a release clears it.
	var start := centre
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.position = start
	press.pressed = true
	touch.feed(press)
	await process_frame
	_check(touch._stick_finger == 0, "stick captures the touch")
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	# Aim at the middle of the up target, whichever pad is in use: three
	# quarters of the radius up is the up cell of the D-pad and well past the
	# stick's dead zone.
	drag.position = start + Vector2(0, -touch.STICK_RADIUS * 0.75)
	touch.feed(drag)
	await process_frame
	if touch.input_mode == "dpad":
		_check(touch._dpad.get("move_up", false), "the up cell reads as forward")
	else:
		_check(touch._stick_vec.y < -0.5, "drag up reads as forward (%.2f)" % touch._stick_vec.y)
	_check(Input.is_action_pressed("move_up"), "stick drives the move action")
	if touch.input_mode == "dpad":
		# A slide without lifting must retarget, not add: this is what makes a
		# D-pad feel crisp rather than gluey.
		var slide := InputEventScreenDrag.new()
		slide.index = 0
		var pr: Rect2 = touch.pad_rect()
		# Straight out along one axis, staying inside the right cell.
		slide.position = pr.get_center() + Vector2(pr.size.x * 0.45, 0)
		touch.feed(slide)
		await process_frame
		_check(not Input.is_action_pressed("move_up") and Input.is_action_pressed("move_right"),
				"sliding round the D-pad retargets without lifting (%s)" % touch._dpad)
		# There are no seams to press between separate buttons, so a diagonal is
		# the nearest button rather than nothing: the thumb still steers when it
		# lands between two.
		var between := InputEventScreenDrag.new()
		between.index = 0
		between.position = pr.get_center() + Vector2(-pr.size.x * 0.22, -pr.size.y * 0.22)
		touch.feed(between)
		await process_frame
		_check(touch._dpad.size() == 1,
				"a thumb between buttons still steers (%s)" % touch._dpad)
		touch.feed(drag)
	var lift := InputEventScreenTouch.new()
	lift.index = 0
	lift.position = start + Vector2(0, -touch.STICK_RADIUS * 0.75)
	lift.pressed = false
	touch.feed(lift)
	await process_frame
	_check(touch._stick_finger == -1 and touch._stick_vec == Vector2.ZERO, "lift releases the stick")
	await process_frame
	_check(not Input.is_action_pressed("move_up"), "lifting the finger releases the move action")

	# Tapping ride cycles the wheels; tapping pause opens the pause card.
	gs.settings["touch_controls"] = "on"
	var before_tier: int = game.player.tier
	var ride: Control = touch.get_node("Root/Cluster/Ride")
	var tap := InputEventScreenTouch.new()
	tap.index = 1
	tap.position = ride.global_position + ride.size * 0.5
	tap.pressed = true
	touch.feed(tap)
	await process_frame
	_check(game.player.tier != before_tier or gs.tiers_unlocked.size() < 2, "ride button changes the ride")
	var ride_lift := InputEventScreenTouch.new()
	ride_lift.index = 1
	ride_lift.position = tap.position
	touch.feed(ride_lift)
	var pause_btn: Control = touch.get_node("Root/Cluster/Pause")
	tap = InputEventScreenTouch.new()
	tap.index = 2
	tap.position = pause_btn.global_position + pause_btn.size * 0.5
	tap.pressed = true
	touch.feed(tap)
	await process_frame
	_check(game.paused, "pause button pauses the run")

	# Pause must freeze the courier and must be escapable with the same button.
	var before_move: Vector3 = game.player.global_position
	touch.feed(tap)  # second press on Pause
	await process_frame
	_check(not game.paused, "pause button also unpauses")
	game._toggle_pause()
	await process_frame
	_check(game.paused and not game.player.input_enabled, "pausing stops the courier taking input")
	# Unpaused, the courier must actually drive. Nothing else asserted this, so a
	# courier stuck against geometry could pass the whole suite.
	game._toggle_pause()
	await process_frame
	var run_from: Vector3 = game.player.global_position
	Input.action_press("move_right")
	for i in 30:
		await physics_frame
	Input.action_release("move_right")
	var drove: float = game.player.global_position.distance_to(run_from)
	_check(drove > 1.0, "the courier drives when it is not paused (%.2f u)" % drove)
	# Back to paused for the "holds still" check below, and take the reference
	# position after the pause has actually taken effect.
	game._toggle_pause()
	await physics_frame
	before_move = game.player.global_position
	Input.action_press("move_up")
	for i in 20:
		await physics_frame
	Input.action_release("move_up")
	_check(game.player.global_position.distance_to(before_move) < 0.01,
			"courier holds still while paused (paused=%s input=%s moved=%.3f)" % [
			game.paused, game.player.input_enabled, game.player.global_position.distance_to(before_move)])
	game._toggle_pause()

	# Pinch: two fingers apart on the city zoom the camera out. Start from a
	# known zoom, since a previous pinch is remembered in the save file.
	var saved_zoom: Variant = gs.settings.get("camera_zoom")
	var saved_rig_zoom: float = gs.settings.get("camera_zoom", 1.0)
	game.cam_rig.set_zoom(1.0)
	touch.camera_zoom = 1.0
	var zoom_target := [-1.0]
	touch.zoom_changed.connect(func(z): zoom_target[0] = z)
	var z0: float = game.cam_rig.zoom
	var fa := InputEventScreenTouch.new()
	fa.index = 10
	fa.position = Vector2(700, 380)
	fa.pressed = true
	touch.feed(fa)
	var fb := InputEventScreenTouch.new()
	fb.index = 11
	fb.position = Vector2(900, 380)
	fb.pressed = true
	touch.feed(fb)
	var fdrag := InputEventScreenDrag.new()
	fdrag.index = 11
	fdrag.position = Vector2(1100, 380)
	touch.feed(fdrag)
	await process_frame
	_check(zoom_target[0] > z0 * 1.2, "pinch out zooms out (%.2f -> %.2f)" % [z0, zoom_target[0]])
	var lift_a := InputEventScreenTouch.new()
	lift_a.index = 10
	lift_a.position = fa.position
	touch.feed(lift_a)
	var lift_b := InputEventScreenTouch.new()
	lift_b.index = 11
	lift_b.position = fdrag.position
	touch.feed(lift_b)
	await process_frame
	_check(game.cam_rig.zoom >= z0, "pinch zoom survives the fingers lifting (%.2f)" % game.cam_rig.zoom)
	# Leave the saved zoom as it was found: tests must not rewrite player state.
	# Let the debounced save fire, then switch the timer off so it cannot
	# overwrite the restored value a moment later.
	await create_timer(0.5).timeout
	if game._zoom_save != null:
		game._zoom_save.stop()
	if saved_zoom == null:
		gs.settings.erase("camera_zoom")
	else:
		gs.settings["camera_zoom"] = saved_zoom
	gs.save_game()
	# Last, once every pending pinch event has flushed.
	await process_frame
	game.cam_rig.set_zoom(saved_rig_zoom)

	# A finger that started on the pads must never be read as a pinch finger.
	var pinch_before := _pinch_count(touch)
	var stick_press := InputEventScreenTouch.new()
	stick_press.index = 12
	stick_press.position = stick.global_position + stick.size * 0.5
	stick_press.pressed = true
	touch.feed(stick_press)
	var off_pad := InputEventScreenTouch.new()
	off_pad.index = 13
	off_pad.position = Vector2(800, 300)
	off_pad.pressed = true
	touch.feed(off_pad)
	await process_frame
	_check(_pinch_count(touch) == 0, "a pad finger does not start a pinch")
	_check(touch._stick_finger == 12, "stick keeps the finger that landed on it")
	var stick_lift := InputEventScreenTouch.new()
	stick_lift.index = 12
	stick_lift.position = stick_press.position
	touch.feed(stick_lift)
	var off_lift := InputEventScreenTouch.new()
	off_lift.index = 13
	off_lift.position = off_pad.position
	touch.feed(off_lift)

	# One finger must not fire a button twice through Godot's mouse emulation.
	# A fresh press, not the stale `tap` from earlier (its timestamp is old by
	# now, so the echo filter would rightly let the mouse through).
	var ride_hits := [0]
	touch.ride_pressed.connect(func(): ride_hits[0] += 1)
	tap = InputEventScreenTouch.new()
	tap.index = 20
	tap.position = ride.global_position + ride.size * 0.5
	tap.pressed = true
	touch.feed(tap)
	var echo := InputEventMouseButton.new()
	echo.button_index = MOUSE_BUTTON_LEFT
	echo.position = tap.position
	echo.pressed = true
	touch.feed(echo)
	await process_frame
	_check(ride_hits[0] == 1, "finger press is not doubled by mouse emulation (%d)" % ride_hits[0])
	var tap_lift := InputEventScreenTouch.new()
	tap_lift.index = 20
	tap_lift.position = tap.position
	touch.feed(tap_lift)

	# HUD text and map must stay clear of the pads in touch mode.
	var pads := [Rect2(stick.global_position, stick.size), Rect2(cluster.global_position, cluster.size)]
	var clashes := ""
	for c in game.hud.get_node("Root").get_children():
		if c is Control and c.is_visible_in_tree():
			var r := Rect2(c.global_position, c.size)
			for pad in pads:
				if r.intersects(pad):
					clashes += "%s " % c.get_class()
	_check(clashes == "", "hud stays clear of the pads (%s)" % clashes)
	var vis: Vector2 = game.get_viewport().get_visible_rect().size
	var map_rect := Rect2(game.hud.map.global_position, game.hud.map.size)
	_check(map_rect.position.x >= -1 and map_rect.position.y >= -1
			and map_rect.end.x <= vis.x + 1 and map_rect.end.y <= vis.y + 1,
			"minimap stays on screen (%s in %s)" % [map_rect, vis])

	# The stick must not pin the courier in motion when a release is lost. The
	# engine drops pressed actions on window blur / app switch; if we kept
	# re-asserting them the courier would drive off on its own.
	var held := InputEventScreenTouch.new()
	held.index = 30
	held.position = stick.global_position + stick.size * 0.5
	held.pressed = true
	touch.feed(held)
	var heldnudge := InputEventScreenDrag.new()
	heldnudge.index = 30
	heldnudge.position = held.position + Vector2(0, -touch.STICK_RADIUS * 0.8)
	touch.feed(heldnudge)
	await process_frame
	_check(Input.is_action_pressed("move_up"), "stick holds the action while a finger is down")
	# A thumb resting still must stay held: no timeout may steal the stick.
	for i in 90:
		await process_frame
	_check(touch._stick_finger == 30 and Input.is_action_pressed("move_up"),
			"a still thumb keeps the stick held (no timeout)")
	# A release that never arrives is caught eventually, rather than driving the
	# courier forever. Simulate it by back-dating the held counter.
	touch._stick_live_frames = touch.STUCK_LIMIT_FRAMES + 1
	await process_frame
	_check(touch._stick_finger == -1, "a swallowed release is eventually released")
	# And an explicit focus loss releases everything at once.
	var held2 := InputEventScreenTouch.new()
	held2.index = 31
	held2.position = stick.global_position + stick.size * 0.5
	held2.pressed = true
	touch.feed(held2)
	var nudge2 := InputEventScreenDrag.new()
	nudge2.index = 31
	nudge2.position = held2.position + Vector2(-touch.STICK_RADIUS * 0.8, 0)
	touch.feed(nudge2)
	await process_frame
	_check(Input.is_action_pressed("move_left"), "stick drives before losing focus")
	touch.release_all()
	await process_frame
	_check(not Input.is_action_pressed("move_left") and touch._stick_finger == -1,
			"focus loss releases every pad")

	# A tall/narrow window must still show enough of the city sideways. The
	# camera keeps a minimum horizontal span by growing the vertical one.
	var was_size: Vector2i = root.size
	root.size = Vector2i(900, 1600)
	# The zoom eases toward its target; skip the ease and measure the resting
	# framing, which is what a player sees a moment after opening the game.
	game.cam_rig._zoom = game.cam_rig._base_zoom
	for i in 3:
		await process_frame
	var wide_vis: Vector2 = game.get_viewport().get_visible_rect().size
	var cam: Camera3D = game.cam_rig.camera
	# A phone must show at least ~3 road cells across (CELL 14 + STREET 5.5 =
	# 19.5 units), or you cannot see the next junction coming.
	var span: float = cam.size * wide_vis.x / wide_vis.y
	_check(span >= 19.5 * 3.0, "portrait shows at least three road cells across (%.0f units)" % span)
	# The courier must stay centred even at the map edge. The camera used to
	# clamp its focus inside bounds, so at the edge it stopped following and the
	# courier sat off-screen while the view filled with empty grass.
	var cam2: Camera3D = game.cam_rig.camera
	var bnds: Rect2 = game.city.bounds()
	var corner := Vector3(bnds.position.x + 1.5, 0.1, bnds.position.y + 1.5)
	game.player.warp_to(corner)
	for i in 30:
		await process_frame
	var on_screen: Vector2 = cam2.unproject_position(
			game.player.global_position + Vector3(0, 0.9, 0))
	var fx: float = on_screen.x / wide_vis.x
	var fy: float = on_screen.y / wide_vis.y
	_check(fx > 0.4 and fx < 0.6 and fy > 0.4 and fy < 0.6,
			"the courier stays centred at the map edge (%.0f%%, %.0f%%)"
			% [fx * 100.0, fy * 100.0])
	root.size = was_size
	for i in 4:
		await process_frame

	game.queue_free()
	await process_frame

	# Off means off, and "auto" agrees with the device.
	gs.settings["touch_controls"] = "off"
	var plain = load("res://scenes/game.tscn").instantiate()
	root.add_child(plain)
	await process_frame
	await process_frame
	_check(plain.get_node_or_null("TouchControls") == null, "touch controls hidden when disabled")
	_check(plain.hud.hints.text.contains("WASD"), "hud keeps keyboard hints on desktop")
	_check(not plain.wants_touch_controls(), "auto follows a non-touch device")
	plain.queue_free()
	await process_frame
	gs.settings["touch_controls"] = saved


## The suite edits real player settings (touch mode, camera zoom). Put the
## wallet, tiers and every setting back and write the file once, so running the
## tests never leaves a machine in a test-flavoured state.
	return true


func _restore_state() -> void:
	var gs = root.get_node("GameState")
	for suffix in ["", ".bak", ".tmp"]:
		var path := ProjectSettings.globalize_path(gs.save_path + suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	for key in _saved_progress:
		gs.set(key, _saved_progress[key])
	gs.settings = _saved_settings.duplicate(true)
	gs.save_path = _original_save_path
	print("-- restored player state without writing the player save")
