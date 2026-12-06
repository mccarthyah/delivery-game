class_name Traffic
extends Node3D
## Light road traffic: a handful of cars that drive street lines, turn at
## intersections, and slow for whoever's ahead. They're obstacles, not
## hazards — bumps cost momentum, not lives.

const CELL := 12.0

var city: City
var cars: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()


func setup(p_city: City, count := 10) -> void:
	city = p_city
	rng.seed = 4021
	var streets_x: Array[float] = []
	var streets_z: Array[float] = []
	for i in p_city.north_south_roads:
		streets_z.append(-CELL * float(i))
	for i in p_city.east_west_roads:
		streets_x.append(-CELL * float(i))
	for i in count:
		_spawn(streets_x, streets_z)


func _spawn(xs: Array[float], zs: Array[float]) -> void:
	var node := Node3D.new()
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.25, 0.75, 2.35)
	body.mesh = box
	var m := StandardMaterial3D.new()
	m.albedo_color = [
		Color("c9554a"), Color("e0c065"), Color("5f8fbf"),
		Color("d8d8d0"), Color("7a6f9e"), Color("6fa080"),
	][rng.randi_range(0, 5)]
	m.roughness = 0.5
	body.material_override = m
	body.position.y = 0.55
	node.add_child(body)
	var cab := MeshInstance3D.new()
	var cb := BoxMesh.new()
	cb.size = Vector3(1.1, 0.5, 1.1)
	cab.mesh = cb
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color("2c3340")
	cab.material_override = cm
	cab.position = Vector3(0, 1.05, -0.1)
	node.add_child(cab)
	add_child(node)

	# xs are X positions of north-south streets; zs are Z positions of
	# east-west streets. Pick the right array for each axis.
	var horizontal := rng.randf() < 0.5
	var pos := Vector3.ZERO
	if horizontal:
		pos = Vector3(xs[rng.randi_range(0, xs.size() - 1)], 0, zs[rng.randi_range(0, zs.size() - 1)])
	else:
		pos = Vector3(xs[rng.randi_range(0, xs.size() - 1)], 0, zs[rng.randi_range(0, zs.size() - 1)])
	# Lane offset to the right of travel.
	var dir := Vector3.RIGHT if horizontal else Vector3.FORWARD
	pos += dir.cross(Vector3.UP) * -1.4
	node.position = pos
	cars.append({
		"node": node,
		"dir": dir,
		"speed": rng.randf_range(8.0, 12.0),
		"cur": 0.0,
		"turn_in": rng.randf_range(14.0, 40.0),
		"turned": false,
	})


func _physics_process(delta: float) -> void:
	var player := get_tree().get_first_node_in_group("player")
	for c in cars:
		var node: Node3D = c["node"]
		var dir: Vector3 = c["dir"]
		var speed: float = c["speed"]
		# Slow near the player to avoid silly bulldozing.
		var cur_speed := speed
		if player != null:
			var to_p: Vector3 = player.global_position - node.global_position
			if to_p.length() < 4.0:
				cur_speed = speed * clampf(to_p.length() / 4.0, 0.0, 1.0)
		node.position += dir * cur_speed * delta

		c["turn_in"] = float(c["turn_in"]) - delta
		# Turn once past a crossing.
		var at_cross := absf(fmod(node.position.x, CELL)) < 0.6 and absf(fmod(node.position.z, CELL)) < 0.6
		if float(c["turn_in"]) <= 0.0 and at_cross:
			var snapped := Vector3(roundf(node.position.x / CELL) * CELL, 0, roundf(node.position.z / CELL) * CELL)
			if rng.randf() < 0.45:
				dir = dir.cross(Vector3.UP) * (1.0 if rng.randf() < 0.5 else -1.0)
			node.position = snapped
			node.position += dir.cross(Vector3.UP) * -1.4
			c["dir"] = dir
			c["turn_in"] = rng.randf_range(14.0, 40.0)
		# Keep within the grid; turn around at the edge.
		if absf(node.position.x) > 60.0 or absf(node.position.z) > 60.0:
			c["dir"] = -dir
		node.rotation.y = atan2(c["dir"].x, c["dir"].z)
