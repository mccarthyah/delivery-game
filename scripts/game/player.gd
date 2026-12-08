class_name Player
extends CharacterBody3D
## The courier. One CharacterBody3D, one collider; the visual rig and movement
## stats swap per transport tier: on foot, bicycle, car, drone, semi.
##
## Silhouette: every visual material gets an ink `next_pass` that draws with
## depth testing off (and inset via `grow`), so the courier reads as a flat,
## slightly larger shape behind buildings — like a shape behind frosted glass.

signal tier_applied(tier: int)

const INK := Color("24202b")

## Per-tier movement + silhouette tuning.
const TIERS := {
	0: {"speed": 8.0, "accel": 34.0, "radius": 0.5, "height": 1.7, "turbo": 0.0,
		"engine": false, "engine_hz": 0.0, "carry": 0.95, "inset": 0.05},
	1: {"speed": 23.0, "accel": 26.0, "radius": 0.55, "height": 1.7, "turbo": 0.0,
		"engine": false, "engine_hz": 0.0, "carry": 0.9, "inset": 0.05},
	2: {"speed": 40.0, "accel": 20.0, "radius": 1.3, "height": 1.5, "turbo": 1.3,
		"engine": true, "engine_hz": 95.0, "carry": 0.6, "inset": 0.04},
	3: {"speed": 46.0, "accel": 30.0, "radius": 1.0, "height": 1.0, "turbo": 1.45,
		"engine": true, "engine_hz": 220.0, "carry": 0.4, "inset": 0.03},
	4: {"speed": 27.0, "accel": 13.0, "radius": 1.5, "height": 2.7, "turbo": 1.18,
		"engine": true, "engine_hz": 70.0, "carry": 1.0, "inset": 0.06},
}

## Delivery pay multiplier by tier (semis pay more per run).
const PAY_MULT := [0.75, 1.0, 1.3, 1.6, 2.1]

## How fast the courier may swing towards its direction of travel, in radians per
## second, and how quickly the remaining error decays. Between them a 180-degree
## reversal takes about a fifth of a second instead of a single frame, so a
## slide-and-release reads as a pivot rather than a mirror flip.
const TURN_RATE := 14.0
const TURN_SMOOTH := 9.0

var tier: int = 1
var speed := 20.0
## Held still by the pause menu. Distinct from `input_enabled`, which is about
## where movement comes from rather than whether the body may move at all.
var frozen := false
var collision_radius := 0.6
var height := 1.7
var input_enabled := true
var facing := Vector3.FORWARD
var visual: Node3D
var cargo: Node3D
var carrying := false
var meshes: Array[MeshInstance3D] = []
var _anim := 0.0
var _engine_hz := 0.0
var _silhouette := false
var _silhouette_apply_pending := false
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _box: BoxShape3D


func _ready() -> void:
	add_to_group("player")
	_capsule = CapsuleShape3D.new()
	_box = BoxShape3D.new()
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	add_child(_shape)
	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	cargo = Node3D.new()
	cargo.name = "Cargo"
	add_child(cargo)
	apply_tier(GameState.transport_tier)


func apply_tier(new_tier: int) -> void:
	tier = clampi(new_tier, 0, 4)
	var d: Dictionary = TIERS[tier]
	speed = float(d["speed"])
	collision_radius = float(d["radius"])
	height = float(d["height"])
	# Drones fly over buildings; boundary and traffic use separate layers.
	collision_mask = 4 if tier == 3 else 7
	if tier == 4:
		_box.size = Vector3(2.4, 3.0, 7.8)
		_shape.shape = _box
		_shape.rotation = Vector3.ZERO
	else:
		_capsule.radius = collision_radius
		_capsule.height = height
		_shape.shape = _capsule
		_shape.rotation = Vector3.ZERO
	_shape.position = Vector3(0, height * 0.5 + 0.05, 0)
	_build_model()
	_silhouette = false
	_silhouette_apply_pending = false
	tier_applied.emit(tier)


func warp_to(pos: Vector3) -> void:
	global_position = pos
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	var dir := Vector3.ZERO
	# Frozen means stopped dead. Zeroing velocity once when the menu opens is not
	# enough: the next physics step coasts to a halt over `accel`, so the courier
	# visibly drifts while the menu is up. This is separate from `input_enabled`,
	# which only says whether to read the controls (tests drive the body directly
	# with input off).
	if frozen:
		velocity = Vector3.ZERO
		move_and_slide()
		return
	if input_enabled:
		dir = Vector3(
			Input.get_axis("move_left", "move_right"), 0.0,
			Input.get_axis("move_up", "move_down")
		)
		var keyboard := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if keyboard.length() > 0.01:
			dir = Vector3(keyboard.x, 0.0, keyboard.y)
		if dir.length() > 1.0:
			dir = dir.normalized()
	var boost := 1.0
	if input_enabled and Input.is_action_pressed("turbo"):
		boost = float(TIERS[tier]["turbo"]) if float(TIERS[tier]["turbo"]) > 0.0 else 1.0
	var target_vel := dir * speed * boost
	var accel := float(TIERS[tier]["accel"])
	velocity.x = move_toward(velocity.x, target_vel.x, accel * delta)
	velocity.z = move_toward(velocity.z, target_vel.z, accel * delta)
	velocity.y = 0.0
	move_and_slide()

	var planar := Vector2(velocity.x, velocity.z)
	if planar.length() > 0.5:
		var f := Vector3(velocity.x, 0.0, velocity.z).normalized()
		# Turn towards travel along the shorter arc, at a bounded rate.
		#
		# This used to snap `facing` straight to `f` whenever the two disagreed
		# by more than about 126 degrees (`facing.dot(f) < -0.6`). Sliding and
		# then pushing back home crosses that threshold in one step, so the
		# courier span 180 degrees between two frames - on iOS, which renders the
		# slide-out more slowly than the browser, that read as the character
		# suddenly flipping left/right as it returned to a run.
		#
		# Turns are now rate-limited and the remaining error decays with a
		# frame-rate independent factor, so a reversal is a quick but smooth
		# pivot and a slow frame cannot make it jump further than a fast one.
		var yaw := atan2(facing.x, facing.z)
		var want := atan2(f.x, f.z)
		var diff := angle_difference(yaw, want)
		var step := clampf(diff, -TURN_RATE * delta, TURN_RATE * delta)
		yaw = wrapf(yaw + step, -PI, PI)
		var residual := angle_difference(yaw, want)
		yaw = wrapf(yaw + residual * (1.0 - exp(-TURN_SMOOTH * delta)), -PI, PI)
		facing = Vector3(sin(yaw), 0.0, cos(yaw))
		visual.rotation.y = yaw
		if tier == 4:
			_shape.rotation.y = yaw

	_anim += delta * (1.5 + planar.length() * 0.15)
	var bob := 0.0
	if tier <= 1 and planar.length() > 1.0:
		bob = absf(sin(_anim * 6.0)) * 0.1
	elif tier == 3:
		bob = 5.0 + sin(_anim * 3.2) * 0.18
	visual.position.y = bob

	if bool(TIERS[tier]["engine"]):
		var t := clampf(planar.length() / maxf(speed, 0.01), 0.0, 1.0)
		_engine_hz = lerpf(_engine_hz, float(TIERS[tier]["engine_hz"]) * (0.7 + t * 1.5), delta * 4.0)
		SFX.set_engine(true, _engine_hz, -30.0 + t * 10.0)
		if tier == 3:
			for m in meshes:
				if m.name.begins_with("Rotor"):
					m.rotate_y(delta * 26.0)
	else:
		SFX.set_engine(false, 40.0, -40.0)


## Height of the middle of the drawn body, so a follow camera can frame the
## figure rather than the ground it stands on.
func body_centre_height() -> float:
	return 5.0 if tier == 3 else height * 0.55


func speed_ratio() -> float:
	return clampf(Vector2(velocity.x, velocity.z).length() / maxf(speed, 0.01), 0.0, 1.5)


func mask_level() -> String:
	return "vis_%s" % ["foot", "bicycle", "car", "drone", "semi"][tier]


## Draws the whole figure as a flat ink cutout on top of the world. The camera
## rig switches this on whenever a building stands in the courier's way, so
## you always read as a silhouette while passing behind something.
func set_silhouette(hidden: bool) -> void:
	if hidden == _silhouette:
		return
	_silhouette = hidden
	var overlay: Material = _ink_overlay() if hidden else _outline_material()
	for m in meshes:
		if is_instance_valid(m):
			m.material_overlay = overlay


func is_silhouette() -> bool:
	return _silhouette


## A dark rim around every part of the courier. At phone distance the model is a
## few dozen pixels tall, and without a contrasting edge it disappears into the
## road or the pavement depending on where it is.
func _outline_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color("12101a")
	m.cull_mode = BaseMaterial3D.CULL_FRONT
	m.grow = true
	m.grow_amount = 0.055
	return m


func _apply_outline(mesh: MeshInstance3D) -> void:
	var existing := mesh.material_override
	if existing is StandardMaterial3D and (existing as StandardMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return  # the silhouette underlay is already ink
	mesh.material_overlay = _outline_material()


func _ink_overlay() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	m.disable_receive_shadows = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = INK
	m.render_priority = Material.RENDER_PRIORITY_MAX - 4
	return m


func _mat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour.srgb_to_linear()
	m.roughness = 0.62
	m.metallic = 0.05
	return m


func _add(size: Vector3, pos: Vector3, colour: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = _mat(colour)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_apply_outline(mi)
	visual.add_child(mi)
	meshes.append(mi)
	return mi


func _add_cyl(radius: float, h: float, pos: Vector3, colour: Color, name := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = h
	mi.mesh = cyl
	mi.material_override = _mat(colour)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if name != "":
		mi.name = name
	_apply_outline(mi)
	visual.add_child(mi)
	meshes.append(mi)
	return mi


func _build_model() -> void:
	for c in visual.get_children():
		if c is MeshInstance3D:
			c.queue_free()
	meshes.clear()
	var coat := Color("3b6f8f")
	var skin := Color("e9c9a6")
	var accent := UITheme.TERRACOTTA
	match tier:
		0:
			_add(Vector3(0.5, 0.95, 0.36), Vector3(0, 1.0, 0), coat)
			_add(Vector3(0.42, 0.42, 0.4), Vector3(0, 1.62, 0), skin)
			_add(Vector3(0.16, 0.6, 0.16), Vector3(-0.36, 1.0, 0), coat)
			_add(Vector3(0.16, 0.6, 0.16), Vector3(0.36, 1.0, 0), coat)
			_add(Vector3(0.18, 0.55, 0.18), Vector3(-0.14, 0.3, 0), Color("3a3a44"))
			_add(Vector3(0.18, 0.55, 0.18), Vector3(0.14, 0.3, 0), Color("3a3a44"))
			_add(Vector3(0.34, 0.4, 0.22), Vector3(0, 1.15, -0.3), accent)
		1:
			# Real wheel silhouettes and a triangulated frame, along the road axis.
			for z in [-0.72, 0.72]:
				_wheel(Vector3(0, 0.5, z), 0.48)
			_beam(Vector3(0, 0.5, -0.72), Vector3(0, 0.58, 0), 0.08, UITheme.TEAL)
			_beam(Vector3(0, 0.58, 0), Vector3(0, 1.03, -0.25), 0.08, UITheme.TEAL)
			_beam(Vector3(0, 1.03, -0.25), Vector3(0, 0.5, -0.72), 0.08, UITheme.TEAL)
			_beam(Vector3(0, 1.03, -0.25), Vector3(0, 1.1, 0.49), 0.08, UITheme.TEAL)
			_beam(Vector3(0, 0.58, 0), Vector3(0, 1.1, 0.49), 0.08, UITheme.TEAL)
			_beam(Vector3(0, 0.5, 0.72), Vector3(0, 1.25, 0.45), 0.07, Color("c4d5d3"))
			_add(Vector3(0.75, 0.09, 0.1), Vector3(0, 1.26, 0.45), Color("263944"))
			_add(Vector3(0.35, 0.1, 0.3), Vector3(0, 1.07, -0.28), Color("263944"))
			_add(Vector3(0.46, 0.65, 0.3), Vector3(0, 1.5, -0.06), coat)
			_add(Vector3(0.4, 0.4, 0.38), Vector3(0, 2.02, 0.06), skin)
			_add(Vector3(0.46, 0.16, 0.44), Vector3(0, 2.23, 0.06), UITheme.GOLD)
			for x in [-0.25, 0.25]:
				_beam(Vector3(x, 1.72, 0), Vector3(x, 1.28, 0.45), 0.12, coat)
				_beam(Vector3(x * 0.6, 1.28, -0.2), Vector3(x * 0.6, 0.62, 0.1), 0.14, Color("273d50"))
			_add(Vector3(0.53, 0.5, 0.35), Vector3(0, 1.55, -0.4), accent)
		2:
			_add(Vector3(1.62, 0.5, 3.0), Vector3(0, 0.5, 0), Color("2f6f9e"))
			_add(Vector3(1.44, 0.46, 1.5), Vector3(0, 0.95, -0.1), Color("d8e2e8"))
			_add(Vector3(1.46, 0.16, 1.52), Vector3(0, 1.2, -0.1), Color("2f6f9e"))
			_wheel(Vector3(-0.78, 0.34, 0.95), 0.36)
			_wheel(Vector3(0.78, 0.34, 0.95), 0.36)
			_wheel(Vector3(-0.78, 0.34, -0.95), 0.36)
			_wheel(Vector3(0.78, 0.34, -0.95), 0.36)
			_add(Vector3(1.66, 0.2, 0.3), Vector3(0, 0.42, 1.52), Color("e9d48a"))
			_add(Vector3(1.66, 0.2, 0.3), Vector3(0, 0.42, -1.52), Color("c9554a"))
		3:
			_add(Vector3(0.66, 0.26, 1.3), Vector3(0, 0, 0), accent)
			_add(Vector3(0.5, 0.14, 0.44), Vector3(0, 0.2, 0.28), Color("2b2b33"))
			_add(Vector3(1.9, 0.09, 0.1), Vector3(0, 0.16, 0), Color("5c5c66"))
			_add(Vector3(0.1, 0.09, 1.9), Vector3(0, 0.16, 0), Color("5c5c66"))
			for p in [Vector3(-0.9, 0.18, 0), Vector3(0.9, 0.18, 0), Vector3(0, 0.18, -0.9), Vector3(0, 0.18, 0.9)]:
				_add_cyl(0.34, 0.03, p, Color("cfc9bd"), "Rotor")
		4:
			_add(Vector3(1.7, 1.5, 2.2), Vector3(0, 1.2, 3.0), Color("d8e2e8"))
			_add(Vector3(1.4, 0.5, 0.06), Vector3(0, 1.45, 4.12), Color("2c3340"))
			_add(Vector3(2.3, 1.9, 5.6), Vector3(0, 1.05, -0.4), accent)
			_add(Vector3(2.34, 0.9, 5.4), Vector3(0, 2.15, -0.45), Color("f2e6bd"))
			for z in [-2.6, -0.9, 0.8, 2.2]:
				for x in [-1.05, 1.05]:
					_wheel(Vector3(x * 1.0, 0.42, z), 0.42)
	if tier == 2:
		for x in [-0.55, 0.55]:
			_add(Vector3(0.32, 0.15, 0.08), Vector3(x, 0.65, 1.55), Color("fff0b8"))
		_add(Vector3(0.4, 0.04, 2.7), Vector3(0, 1.3, -0.1), UITheme.PAPER)
		_add(Vector3(0.8, 0.12, 0.36), Vector3(0, 1.45, 0), UITheme.GOLD)
	elif tier == 3:
		_add(Vector3(0.16, 0.12, 0.14), Vector3(-0.85, 0.15, 0), Color("ed6656"))
		_add(Vector3(0.16, 0.12, 0.14), Vector3(0.85, 0.15, 0), Color("65d9be"))
	elif tier == 4:
		for x in [-1.16, 1.16]:
			_add(Vector3(0.04, 0.18, 5.3), Vector3(x, 1.7, -0.4), UITheme.PAPER)
			_add(Vector3(0.04, 0.45, 2.5), Vector3(x, 2.1, -0.4), UITheme.GOLD)
	# nudge the ink inset to stay readable at this tier's scale
	for m in meshes:
		var std := m.material_override as StandardMaterial3D
		if std != null and std.next_pass != null:
			(std.next_pass as StandardMaterial3D).grow_amount = float(TIERS[tier]["inset"])
	if tier != 3 and visual.get_node_or_null("Rotor"):
		pass


func _wheel(at: Vector3, radius: float) -> void:
	var tyre := _add_cyl(radius, 0.16, at, Color("26333d"))
	tyre.rotation.z = PI * 0.5
	var hub := _add_cyl(radius * 0.6, 0.18, at, Color("bccdca"))
	hub.rotation.z = PI * 0.5


func _beam(start: Vector3, end: Vector3, radius: float, colour: Color) -> void:
	var beam := _add_cyl(radius, start.distance_to(end), (start + end) * 0.5, colour)
	beam.quaternion = Quaternion(Vector3.UP, (end - start).normalized())
