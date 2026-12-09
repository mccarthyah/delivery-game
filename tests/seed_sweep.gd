extends SceneTree
## Run in two separate processes; the final digest must match.
func _initialize() -> void:
	await process_frame
	var failed := 0
	var signatures := {}
	var all := PackedStringArray()
	for seed_value in 200:
		var city := City.new()
		city.auto_generate = false
		city.north_south_roads = [5, 7, 9][seed_value % 3]
		city.east_west_roads = [4, 6, 7][seed_value % 3]
		city.generate(seed_value)
		var rows := PackedStringArray()
		for building in city.buildings:
			rows.append("%.4f,%.4f,%.4f,%.4f,%.4f" % [building.x, building.z, building.w, building.d, building.h])
		for job in 20:
			city.next_route()
			if not city.bounds().has_point(city.pickup_spot) or not city.bounds().has_point(city.dropoff_spot) or city.pickup_spot == city.dropoff_spot:
				failed += 1
			for point in [city.pickup_spot, city.dropoff_spot]:
				for building in city.buildings:
					var footprint := Rect2(Vector2(building.x - building.w / 2.0, building.z - building.d / 2.0), Vector2(building.w, building.d))
					if footprint.has_point(point):
						failed += 1
			rows.append(str(city.pickup_spot) + str(city.dropoff_spot))
		var signature := "|".join(rows).sha256_text()
		signatures[signature] = true
		all.append(signature)
		city.free()
	print("SEED_SWEEP seeds=200 distinct=%d routes=4000 failures=%d digest=%s" % [signatures.size(), failed, "|".join(all).sha256_text()])
	quit(1 if failed > 0 or signatures.size() != 200 else 0)
