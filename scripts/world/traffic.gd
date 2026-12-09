class_name Traffic
extends Node3D
## Road-aligned, collidable traffic. The city owns all grid coordinates.

var city: City
var cars: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()

func setup(p_city: City, count := 10) -> void:
	city = p_city
	rng.seed = city.seed_value + 4021
	for i in count:
		_spawn()
	_create_signals()

func _point(cell: Vector2i) -> Vector3:
	var half := city.bounds_half()
	return Vector3(-half.x + City.CELL * cell.x, 0, -half.y + City.CELL * cell.y)

func _next(cell: Vector2i, previous: Vector2i) -> Vector2i:
	var options: Array[Vector2i] = []
	for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var candidate: Vector2i = cell + direction
		if candidate.x >= 1 and candidate.x < city.north_south_roads - 1 and candidate.y >= 1 and candidate.y < city.east_west_roads - 1:
			if candidate != previous:
				options.append(candidate)
	return options[rng.randi_range(0, options.size() - 1)] if not options.is_empty() else previous

func _spawn() -> void:
	var node := AnimatableBody3D.new()
	node.sync_to_physics = false
	node.collision_layer = 1
	node.collision_mask = 0
	var shape := CollisionShape3D.new()
	var hitbox := BoxShape3D.new()
	hitbox.size = Vector3(1.3, 1.4, 2.5)
	shape.shape = hitbox
	shape.position.y = 0.7
	node.add_child(shape)
	var colour: Color = [Color("d5664e"), Color("e7b957"), Color("458dba"), Color("efe8d7"), Color("8d7aaa"), Color("589b85")][rng.randi_range(0, 5)]
	_part(node, Vector3(1.3, 0.6, 2.5), Vector3(0, 0.55, 0), colour)
	_part(node, Vector3(1.1, 0.55, 1.25), Vector3(0, 1.05, -0.15), Color("28465b"))
	_part(node, Vector3(1.16, 0.12, 1.28), Vector3(0, 1.35, -0.15), colour.lightened(0.1))
	for x in [-0.45, 0.45]:
		_part(node, Vector3(0.25, 0.18, 0.06), Vector3(x, 0.6, 1.28), Color("fff0b0"))
		_part(node, Vector3(0.22, 0.14, 0.06), Vector3(x, 0.6, -1.28), Color("e44e4a"))
	add_child(node)
	var cell := Vector2i(rng.randi_range(1, city.north_south_roads - 2), rng.randi_range(1, city.east_west_roads - 2))
	for attempt in 80:
		var occupied := false
		for car in cars:
			if car["from"] == cell:
				occupied = true
		if not occupied:
			break
		cell = Vector2i(rng.randi_range(1, city.north_south_roads - 2), rng.randi_range(1, city.east_west_roads - 2))
	var dest := _next(cell, Vector2i(-1, -1))
	var direction := (_point(dest) - _point(cell)).normalized()
	node.position = _point(cell) + direction.cross(Vector3.UP) * -1.15
	node.rotation.y = atan2(direction.x, direction.z)
	cars.append({"node": node, "from": cell, "to": dest, "speed": rng.randf_range(5.5, 8.5), "current_speed": 0.0, "desired_speed": 0.0, "state": "cruise", "stalled": 0.0, "player_blocked": false})

func _part(parent: Node3D, dimensions: Vector3, at: Vector3, colour: Color) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = dimensions
	mesh.mesh = box
	mesh.material_override = Palette.mat(colour, 0.65)
	mesh.position = at
	parent.add_child(mesh)

const BUCKET_SIZE := 6.0
var _buckets := {}
var _intersection_owners := {}
var _sense_left := 0.0
var simulation_seconds := 0.0
var neighbour_checks := 0
var _signal_multimesh: MultiMesh
var _signal_cells: Array[Vector2i] = []

func _bucket(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / BUCKET_SIZE), floori(pos.z / BUCKET_SIZE))

func _sense() -> void:
	_update_signals()
	for cell in _intersection_owners.keys():
		var owner: Node3D = _intersection_owners[cell]
		if not is_instance_valid(owner) or owner.position.distance_to(_point(cell)) > 4.5:
			_intersection_owners.erase(cell)
	_buckets.clear()
	neighbour_checks = 0
	# Snapshot every car before deciding. Decisions do not depend on movement order.
	for car in cars:
		car["snapshot"] = car["node"].position
		var key := _bucket(car["snapshot"])
		if not _buckets.has(key):
			_buckets[key] = []
		_buckets[key].append(car)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	for car in cars:
		var at: Vector3 = car["snapshot"]
		var direction := (_point(car["to"]) - _point(car["from"])).normalized()
		var goal := _point(car["to"]) + direction.cross(Vector3.UP) * -1.15
		var ahead := (goal - at).normalized()
		var desired: float = car["speed"]
		car["state"] = "cruise"
		car["player_blocked"] = false
		# Alternating crossroad phases include an all-red clearance interval.
		var green := signal_is_green(car["to"], absf(direction.z) > 0.5)
		var remaining := at.distance_to(goal)
		var owner: Node3D = _intersection_owners.get(car["to"])
		if remaining < 5.5 and remaining > 2.3 and green:
			if owner == null:
				_intersection_owners[car["to"]] = car["node"]
			elif owner != car["node"]:
				green = false
		if not green and remaining < 6.0 and remaining > 2.3:
			desired *= clampf((remaining - 3.0) / 2.5, 0.0, 1.0)
			car["state"] = "yield"
		if player != null and player.get("tier") != 3:
			var offset := player.global_position - at
			if offset.length_squared() < 36.0 and offset.dot(ahead) > 0.0 and absf(offset.cross(ahead).y) < 2.0:
				desired *= clampf((offset.length() - 2.5) / 3.5, 0.0, 1.0)
				car["player_blocked"] = true
				car["state"] = "yield"
		var cell := _bucket(at)
		for x in range(-1, 2):
			for y in range(-1, 2):
				for other in _buckets.get(cell + Vector2i(x, y), []):
					if other == car:
						continue
					neighbour_checks += 1
					var offset: Vector3 = other["snapshot"] - at
					if offset.length_squared() < 36.0 and offset.dot(ahead) > 0.0 and absf(offset.cross(ahead).y) < 1.6:
						desired = minf(desired, float(car["speed"]) * clampf((offset.length() - 3.0) / 3.0, 0.0, 1.0))
						car["state"] = "queue"
		car["desired_speed"] = desired

func _physics_process(delta: float) -> void:
	simulation_seconds += delta
	_sense_left -= delta
	if _sense_left <= 0.0:
		_sense_left = 0.1
		_sense()
	for car in cars:
		var node: Node3D = car["node"]
		var direction := (_point(car["to"]) - _point(car["from"])).normalized()
		var goal := _point(car["to"]) + direction.cross(Vector3.UP) * -1.15
		var ahead := (goal - node.position).normalized()
		var current := move_toward(float(car["current_speed"]), float(car["desired_speed"]), delta * 12.0)
		car["current_speed"] = current
		node.position = node.position.move_toward(goal, current * delta)
		node.rotation.y = lerp_angle(node.rotation.y, atan2(ahead.x, ahead.z), 1.0 - exp(-delta * 8.0))
		car["stalled"] = float(car["stalled"]) + delta if current < 0.3 else 0.0
		# A blocked lane can turn back after several signal cycles; never teleport or
		# push through the courier. The road remains the same segment, in reverse.
		if float(car["stalled"]) > 20.0 and not car["player_blocked"]:
			var previous: Vector2i = car["from"]
			car["from"] = car["to"]
			car["to"] = previous
			car["stalled"] = 0.0
			car["state"] = "recover"
		if node.position.distance_to(goal) < maxf(0.05, current * delta):
			var previous: Vector2i = car["from"]
			car["from"] = car["to"]
			car["to"] = _next(car["from"], previous)


func signal_is_green(cell: Vector2i, along_z: bool) -> bool:
	var phase := fposmod(simulation_seconds + cell.x * 1.7 + cell.y * 0.9, 12.0)
	return phase < 5.4 if along_z else (phase >= 6.0 and phase < 11.4)

func _create_signals() -> void:
	# One instanced mesh for all bulbs, another for poles: two draw submissions.
	for x in range(1, city.north_south_roads - 1):
		for y in range(1, city.east_west_roads - 1):
			_signal_cells.append(Vector2i(x, y))
	for bulbs in [false, true]:
		var instance := MultiMeshInstance3D.new()
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = true
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.5, 0.55, 0.5) if bulbs else Vector3(0.12, 2.4, 0.12)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		mesh.material = material
		multi.mesh = mesh
		multi.instance_count = _signal_cells.size() * 2
		for i in _signal_cells.size():
			for axis in 2:
				var pos := _point(_signal_cells[i]) + Vector3(2.5 if axis == 0 else -2.5, 2.5 if bulbs else 1.2, 2.5)
				multi.set_instance_transform(i * 2 + axis, Transform3D(Basis.IDENTITY, pos))
				multi.set_instance_color(i * 2 + axis, Color("33424a"))
		instance.multimesh = multi
		add_child(instance)
		if bulbs:
			_signal_multimesh = multi
	_update_signals()

func _update_signals() -> void:
	if _signal_multimesh == null:
		return
	for i in _signal_cells.size():
		for axis in 2:
			var green := signal_is_green(_signal_cells[i], axis == 0)
			_signal_multimesh.set_instance_color(i * 2 + axis, Color("4aa689") if green else Color("dc6551"))
