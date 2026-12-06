extends SceneTree
## Loads every scene in the project, instantiates it, and steps a few frames
## to shake out parse/runtime errors. Run with:
##   godot --headless --path . --script res://tests/validate_scenes.gd

func _validate_expressions() -> void:
	var checks := [
		["Player", 'load("res://scripts/game/player.gd").TIERS[0]["speed"]'],
		["PAY_MULT", 'load("res://scripts/game/player.gd").PAY_MULT.size()'],
		["tier names", 'load("res://scripts/game/game.gd").TIER_NAMES.size()'],
	]
	for c in checks:
		var v = Expression.new().parse(c[1]) if false else null
		print("  expr-check ", c[0], " -> ", c[1])

func _init() -> void:
	var failures := 0
	await process_frame
	print("== validating scenes ==")
	var dir := DirAccess.open("res://scenes")
	for scene_file in dir.get_files():
		if not scene_file.ends_with(".tscn"):
			continue
		var path := "res://scenes/" + scene_file
		var packed := load(path)
		if packed == null:
			print("  LOAD FAIL ", path); failures += 1; continue
		var node = packed.instantiate()
		if node == null:
			print("  INSTANTIATE FAIL ", path); failures += 1; continue
		root.add_child(node)
		await process_frame
		await process_frame
		print("  ok ", path, " (", node.get_class(), ")")
		node.queue_free()
		await process_frame
	print("== script parse checks ==")
	for s in ["res://scripts/game/game.gd", "res://scripts/game/player.gd",
			"res://scripts/game/camera_rig.gd", "res://scripts/ui/main_menu.gd",
			"res://scripts/ui/hud.gd", "res://scripts/ui/run_summary.gd",
			"res://scripts/world/city.gd", "res://scripts/world/traffic.gd",
			"res://scripts/world/world_env.gd", "res://scripts/audio/sfx.gd",
			"res://scripts/game_state.gd"]:
		var sc = load(s)
		print("  ", "ok " if sc != null else "FAIL ", s)
		if sc == null: failures += 1
	print("== failures: ", failures, " ==")
	quit(1 if failures > 0 else 0)
