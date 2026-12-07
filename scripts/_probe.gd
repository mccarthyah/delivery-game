extends Node
## Temporary diagnostic: dumps the real window/viewport/DPR numbers and the
## measured layout to the page so a phone screenshot can report them.

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(2.5).timeout
	var lines := PackedStringArray()
	lines.append("window.size=%s" % str(DisplayServer.window_get_size()))
	lines.append("screen.size=%s" % str(DisplayServer.screen_get_size()))
	lines.append("viewport=%s" % str(get_viewport().get_visible_rect().size))
	lines.append("content_scale=%s" % str(get_window().content_scale_size))
	lines.append("dpr=%s" % str(DisplayServer.screen_get_scale()))
	lines.append("safe=%s" % str(DisplayServer.get_display_safe_area()))
	var tree := get_tree()
	for path in ["HUD", "TouchControls"]:
		var n := tree.root.find_child(path, true, false)
		if n == null:
			lines.append("%s MISSING" % path)
			continue
		if path == "TouchControls":
			lines.append("per_unit=%.4f" % n.pixels_per_unit())
			lines.append("stick_r=%.1f" % n.stick_radius())
			var c := n.get_node("Root/Cluster")
			lines.append("cluster=%.1f" % c.size.x)
			lines.append("btn=%.1f" % n.get_node("Root/Cluster/Ride").size.x)
	var text := "\n".join(lines)
	print("[PROBE]\n" + text)
	# Also paint it on screen, large, so a screenshot captures it.
	var layer := CanvasLayer.new()
	layer.layer = 200
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 26)
	l.add_theme_color_override("font_color", Color(1, 0, 1))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0))
	l.add_theme_constant_override("shadow_outline_size", 6)
	l.position = Vector2(20, 120)
	layer.add_child(l)
	tree.root.add_child(layer)
