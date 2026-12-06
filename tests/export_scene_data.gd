extends SceneTree
## Dumps the generated city, courier model and camera to JSON so preview
## renders use the *real* scene geometry rather than a mock-up.
##   ./tools/godot --headless --path . --script res://tests/export_scene_data.gd

func _init() -> void:
	await process_frame
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var city = game.city
	var player = game.player
	var rig = game.cam_rig
	var out := {
		"city": {"cell": city.CELL, "street": city.STREET,
			"ns_roads": city.north_south_roads, "ew_roads": city.east_west_roads,
			"pickup": [city.pickup_spot.x, city.pickup_spot.y],
			"dropoff": [city.dropoff_spot.x, city.dropoff_spot.y]},
		"buildings": [],
		"cam_offset": [rig.CAM_OFFSET.x, rig.CAM_OFFSET.y, rig.CAM_OFFSET.z],
		"cam_size": rig.BASE_CAM_SIZE,
		"viewport": [1600, 900],
	}
	for b in city.buildings:
		out["buildings"].append({
			"x": b["x"], "z": b["z"], "w": b["w"], "d": b["d"], "h": b["h"],
			"wall": b["wall"].to_html(false), "roof": b["roof"].to_html(false),
		})
	# Courier model, per tier: boxes (size, pos, colour) in local space.
	var gs := root.get_node("GameState")
	var tiers := []
	for t in 5:
		if not gs.is_unlocked(t):
			gs.tiers_unlocked.append(t)
		player.apply_tier(t)
		await process_frame
		var parts := []
		for m in player.meshes:
			if m.mesh is BoxMesh:
				var bm: BoxMesh = m.mesh
				parts.append({"type": "box", "size": [bm.size.x, bm.size.y, bm.size.z],
					"pos": [m.position.x, m.position.y, m.position.z],
					"colour": (m.material_override as StandardMaterial3D).albedo_color.to_html(false)})
			elif m.mesh is CylinderMesh:
				var cm: CylinderMesh = m.mesh
				parts.append({"type": "cyl", "r": cm.top_radius, "h": cm.height,
					"pos": [m.position.x, m.position.y, m.position.z],
					"colour": (m.material_override as StandardMaterial3D).albedo_color.to_html(false)})
		tiers.append({"tier": t, "parts": parts})
	out["courier_tiers"] = tiers
	var f := FileAccess.open("/tmp/scene_data.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	print("wrote /tmp/scene_data.json  buildings=", out["buildings"].size())
	quit(0)
