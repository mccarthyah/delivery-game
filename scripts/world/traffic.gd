class_name Traffic
extends Node3D
## Road-aligned, collidable traffic. The city owns all grid coordinates.

var city: City
var cars: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()

func setup(p_city: City, count := 10) -> void:
	city = p_city
	rng.seed = 4021
	for i in count:
		_spawn()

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
	var dest := _next(cell, Vector2i(-1, -1))
	var direction := (_point(dest) - _point(cell)).normalized()
	node.position = _point(cell) + direction.cross(Vector3.UP) * -1.15
	node.rotation.y = atan2(direction.x, direction.z)
	cars.append({"node": node, "from": cell, "to": dest, "speed": rng.randf_range(5.5, 8.5)})

func _part(parent: Node3D, dimensions: Vector3, at: Vector3, colour: Color) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = dimensions
	mesh.mesh = box
	mesh.material_override = Palette.mat(colour, 0.65)
	mesh.position = at
	parent.add_child(mesh)

func _physics_process(delta: float) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	for car in cars:
		var node: Node3D = car["node"]
		var direction := (_point(car["to"]) - _point(car["from"])).normalized()
		var goal := _point(car["to"]) + direction.cross(Vector3.UP) * -1.15
		var speed: float = car["speed"]
		var ahead := (goal - node.position).normalized()
		if player != null and player.get("tier") != 3:
			var offset := player.global_position - node.global_position
			if offset.length() < 4.0 and offset.dot(ahead) > 0:
				speed *= clampf((offset.length() - 1.7) / 2.3, 0.0, 1.0)
		for other in cars:
			if other["node"] == node:
				continue
			var offset: Vector3 = other["node"].position - node.position
			if offset.length() < 3.3 and offset.dot(ahead) > 0.5 and absf(offset.cross(ahead).y) < 1.0:
				speed *= 0.3
		node.position = node.position.move_toward(goal, speed * delta)
		node.rotation.y = lerp_angle(node.rotation.y, atan2(ahead.x, ahead.z), minf(1.0, delta * 8.0))
		if node.position.distance_to(goal) < 0.05:
			var previous: Vector2i = car["from"]
			car["from"] = car["to"]
			car["to"] = _next(car["from"], previous)
