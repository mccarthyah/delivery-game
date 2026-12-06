extends SceneTree
## Layout probe: dumps the real touch pads + HUD rects at a device size so the
## phone layout can be checked without a GPU. Writes /tmp/touch_layout.txt.
##
##   ./tools/godot --headless --path . --script res://tests/capture_touch.gd -- 900 1600 touch

func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var width := int(args[0]) if args.size() > 0 else 1600
	var height := int(args[1]) if args.size() > 1 else 900
	var touch_on := args.size() > 2 and args[2] == "touch"
	var gs = root.get_node("GameState")
	gs.settings["touch_controls"] = "on" if touch_on else "off"
	root.size = Vector2i(width, height)
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	for i in 8:
		await process_frame

	var vis: Vector2 = game.get_viewport().get_visible_rect().size
	var log := FileAccess.open("/tmp/touch_layout.txt", FileAccess.WRITE)
	log.store_line("%s window %dx%d -> logical %s" % ["TOUCH" if touch_on else "DESKTOP", width, height, vis])
	var rect := func(c: Control) -> Rect2: return Rect2(c.global_position, c.size)
	var pads: Array[Rect2] = []
	if touch_on:
		var t = game.get_node("TouchControls")
		for path in ["Root/Stick", "Root/Cluster"]:
			var r: Rect2 = rect.call(t.get_node(path))
			pads.append(r)
			log.store_line("pad %-14s %s" % [path.get_file(), r])
	var hud = game.get_node("HUD").get_node("Root")
	for c in hud.get_children():
		if c is Control and c.is_visible_in_tree():
			var r: Rect2 = rect.call(c)
			var hits := ""
			for i in pads.size():
				if r.intersects(pads[i]):
					hits += " OVERLAPS_PAD%d" % i
			var off := "" if (r.end.x <= vis.x + 1 and r.position.x >= -1 and r.end.y <= vis.y + 1 and r.position.y >= -1) else " OFFSCREEN"
			log.store_line("hud %-14s %s%s%s" % [c.get_class(), r, hits, off])
	log.close()
	print("wrote /tmp/touch_layout.txt")
	quit()
