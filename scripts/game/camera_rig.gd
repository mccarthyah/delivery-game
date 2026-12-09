class_name CameraRig
extends Node3D
## 2.5D follow camera + the "silhouette behind a building" effect.
##
## Buildings between the camera and the player are lifted to a flat ink colour
## (unshaded, depth-disabled) so you can read your position as a shape behind
## them. Without player timing, silhouettes flip instantly: `instant_silhouette`
## is true and `fade_time` is kept at 0.0 so the timed version has an obvious
## switch to flip later.
##
## The player also carries its own ink underlay (`next_pass`), so the character
## reads as a silhouette behind cover even when a building isn't lifting.

const CAM_OFFSET := Vector3(0.0, 27.0, 19.5)

## Two rigid views. Both keep the camera fixed relative to the rig - no yaw, no
## orbit - because the silhouette rule below is derived from a fixed camera
## direction (it extends each footprint northward by CAM_OFFSET.z / CAM_OFFSET.y).
## A rotating camera would invalidate that maths silently, so "close" is a lower,
## nearer offset along the same axis rather than a chase camera that swings.
##
## TOP is the game's designed view. CLOSE trades visibility of the city for a
## bigger courier: it sits nearer the courier's own height, which is what makes
## the ride readable, at the cost of seeing less of the street ahead.
const VIEW_OFFSETS := {
	"top": Vector3(0.0, 27.0, 19.5),
	"close": Vector3(0.0, 20.0, 28.0),
}
## How tall the view is in world units, per view. CLOSE is tighter so the courier
## fills more of the frame instead of shrinking inside the same window.
const VIEW_SIZES := {
	"top": 33.0,
	"close": 32.0,
}
## Vertical world units the camera shows. Smaller = closer = a bigger courier:
## at 43 the courier was 24px tall on a 900px screen, which was unreadable on a
## phone. 33 makes it ~33px, and a full car ~40px.
const BASE_CAM_SIZE := 33.0
const INK := Color("24202b")
const GHOST_ALPHA := 0.88
const MIN_HORIZONTAL_SPAN := 62.0  # world units across the short side (~4.4 road cells)
## Fallback body centre, in world units above the feet, used only when the
## target cannot report its own (the courier's height differs per ride, and the
## silhouette test uses this to decide where the figure actually is).
const FOCUS_LIFT := 1.4

## Camera follow stiffness. Too soft and the courier slides around the screen
## like it is on ice (at 6.0 it lagged by 15% of the screen height at full
## bike speed); too stiff and the world judders. 14.0 keeps it feeling
## attached without transmitting every physics-step jitter.
@export var follow_lerp: float = 14.0
## "We will have it timed but not to start." Instant for now.
@export var instant_silhouette: bool = true
@export var fade_time: float = 0.0

signal silhouette_state(building_count: int)

var target: Node3D
var camera: Camera3D

var _base_zoom := 1.0
var _zoom := 1.0
var _view := "top"
var _offset := CAM_OFFSET
var _shake := 0.0
var _speed_boost := 0.0
var _update_timer := 0.0
var _last_count := -1
var bounds := Rect2()  ## optional XZ clamp for the camera focus

## Building records: mesh, footprint centre + size, and a shared silhouette material.
var _buildings: Array[Dictionary] = []
var _lifted := {}
var _fade: Dictionary = {}   # mesh -> fading overlay material


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_to_group("camera_rig")
	camera = $Camera3D
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_base_zoom = float(GameState.settings.get("camera_zoom", 1.0))
	_zoom = _base_zoom
	set_view(String(GameState.settings.get("camera_view", "top")))
	_fit_aspect()
	_apply_camera(Vector3.ZERO)
	# React immediately to a rotate/fullscreen instead of waiting for a frame
	# of _process (a paused game still gets the right framing).
	get_viewport().size_changed.connect(_fit_aspect)


func set_target(t: Node3D) -> void:
	target = t
	if t != null:
		global_position = _desired()


## Point the rig at the generated city and build its silhouette records.
func bind_city(city: City) -> void:
	bounds = city.bounds()
	_buildings.clear()
	_lifted.clear()
	_fade.clear()
	if city == null:
		return
	for b in city.buildings:
		var mesh: MeshInstance3D = b["mesh"]
		if mesh == null or not (mesh.material_override is StandardMaterial3D):
			continue
		# Buildings in the courier's way become frosted paper: flat, pale and
		# slightly translucent, so the ink figure reads on top of them.
		var wall: Color = (mesh.material_override as StandardMaterial3D).albedo_color
		var ghost := wall.lerp(UITheme.PAPER, 0.72)
		var sil := StandardMaterial3D.new()
		sil.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sil.disable_receive_shadows = true
		sil.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sil.cull_mode = BaseMaterial3D.CULL_DISABLED
		sil.albedo_color = Color(ghost, 0.88)
		_buildings.append({
			"mesh": mesh,
			"sil": sil,
			"w": float(b["w"]),
			"d": float(b["d"]),
			"x": float(b["x"]),
			"z": float(b["z"]),
			"h": float(b["h"]),
		})


func _process(delta: float) -> void:
	if target != null:
		var want := _desired()
		global_position = global_position.lerp(want, 1.0 - exp(-delta * follow_lerp))
	_update_timer -= delta
	if _update_timer <= 0.0:
		_update_timer = 0.06
		_refresh_silhouettes()
	_animate_lifted(delta)

	if _shake > 0.0:
		_shake = maxf(_shake - delta * 2.2, 0.0)
		var strength := 0.0 if bool(GameState.settings.get("reduce_motion", false)) else float(GameState.settings.get("shake_strength", 0.65))
		camera.h_offset = sin(Time.get_ticks_msec() * 0.09) * _shake * _shake * strength * 1.5
		camera.v_offset = cos(Time.get_ticks_msec() * 0.13) * _shake * _shake * strength
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	var boost := 0.0 if bool(GameState.settings.get("reduce_motion", false)) else _speed_boost
	var want_zoom := _base_zoom * (1.0 + boost * 0.05)
	_zoom = lerpf(_zoom, want_zoom, 1.0 - exp(-delta * 3.0))
	_fit_aspect()
	_apply_camera(global_position)


func set_speed_boost(amount: float) -> void:
	_speed_boost = clampf(amount, 0.0, 1.0)


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


var zoom: float:
	get:
		return _base_zoom


func set_zoom(z: float) -> void:
	_base_zoom = clampf(z, 0.55, 1.8)


func add_zoom(delta_z: float) -> void:
	set_zoom(_base_zoom + delta_z)


## Which rigid view the rig is in: "top" (the designed isometric view) or
## "close" (lower and nearer, so the courier reads at the size of the ride).
func view() -> String:
	return _view


func set_view(name: String) -> void:
	var wanted := name if VIEW_OFFSETS.has(name) else "top"
	_view = wanted
	_offset = VIEW_OFFSETS[wanted]
	if camera != null:
		# Re-frame at the new height immediately; a paused game still has to
		# show the view the player just picked.
		_fit_aspect()
		_apply_camera(global_position)
	# Silhouettes were computed against the old pitch.
	_refresh_silhouettes()


func _desired() -> Vector3:
	if target == null:
		return global_position
	# Aim at the drawn figure's centre, not the ground at its feet: the camera is
	# pitched, so aiming at the feet leaves the courier low and to one side. The
	# height comes from the ride (a semi is much taller than a courier).
	var lift := FOCUS_LIFT
	if target.has_method("body_centre_height"):
		lift = float(target.body_centre_height())
	var eye := target.get_global_transform_interpolated().origin + Vector3(0.0, lift, 0.0)
	var p := Vector2(eye.x, eye.z)
	# The courier stays centred, including when it is at the city edge.
	#
	# This used to clamp the focus inside `bounds`, on the theory that it kept
	# the empty ground outside the city out of frame. The effect was the
	# opposite: at the map edge the camera stopped following, so the courier sat
	# off to one side of a view that was mostly empty grass, and on a phone you
	# could not see what you were driving into.
	return Vector3(p.x, eye.y, p.y)


func _apply_camera(focus: Vector3) -> void:
	if camera == null:
		return
	camera.position = _offset
	camera.look_at(focus, Vector3.UP)


## Keep the horizontal field of view constant and let tall screens see further
## north instead. Orthographic size is a *vertical* span by default, so on a
## phone the level would otherwise squeeze to about two road cells wide.
func _fit_aspect() -> void:
	if camera == null:
		return
	# Ask the camera's own viewport: `self` may be parented outside it (tests,
	# or a rig inside a SubViewport), and the framing must follow the camera.
	var vis := camera.get_viewport().get_visible_rect().size
	if vis.x <= 0.0:
		return
	var base: float = float(VIEW_SIZES.get(_view, BASE_CAM_SIZE))
	var want := maxf(base, MIN_HORIZONTAL_SPAN * vis.y / vis.x)
	camera.size = want / maxf(_zoom, 0.2)


func lift_count() -> int:
	return _lifted.size()


func _refresh_silhouettes() -> void:
	if target == null or camera == null:
		return
	var p := target.global_position
	# A building hides the courier when the courier stands inside the
	# building's *projected* silhouette on the ground plane. With the camera
	# south and above, that silhouette is the footprint extended northward by
	# roughly (camera_z / camera_y) * building_height — the classic 2.5D rule.
	# Follows the active view: the ratio is what makes the northward footprint
	# extension match the current camera pitch. Using the constant here would
	# leave the close view lifting the wrong buildings.
	var shift_ratio: float = _offset.z / maxf(_offset.y, 0.001)
	var active := {}
	for b in _buildings:
		var mesh: MeshInstance3D = b["mesh"]
		if not is_instance_valid(mesh):
			continue
		var hw := float(b["w"]) * 0.5 + 0.5
		var hd := float(b["d"]) * 0.5 + 0.4
		var proj_north := float(b["h"]) * shift_ratio
		var x0 := float(b["x"]) - hw
		var x1 := float(b["x"]) + hw
		var z0 := float(b["z"]) - hd - proj_north
		var z1 := float(b["z"]) + hd
		if p.x >= x0 and p.x <= x1 and p.z >= z0 and p.z <= z1:
			active[mesh] = b["sil"]

	for b in _buildings:
		var mesh: MeshInstance3D = b["mesh"]
		if active.has(mesh):
			if not _lifted.has(mesh) or float(_lifted[mesh]) < 0.0:
				_lifted[mesh] = 1.0
				var sil: StandardMaterial3D = active[mesh]
				var ghost: Color = sil.albedo_color
				sil.albedo_color = Color(ghost, GHOST_ALPHA if instant_silhouette else 0.0)
				mesh.material_overlay = sil
				_fade[mesh] = sil
		elif _lifted.has(mesh):
			if instant_silhouette:
				mesh.material_overlay = null
				_lifted.erase(mesh)
				_fade.erase(mesh)
			else:
				_lifted[mesh] = -1.0

	if _lifted.size() != _last_count:
		_last_count = _lifted.size()
		silhouette_state.emit(_last_count)


func _animate_lifted(delta: float) -> void:
	if fade_time <= 0.0:
		return
	for rec in _fade.keys():
		var mesh: MeshInstance3D = rec
		if not is_instance_valid(mesh):
			_fade.erase(rec)
			continue
		var sil: StandardMaterial3D = _fade[rec]
		var target_alpha := GHOST_ALPHA if float(_lifted.get(mesh, -1.0)) > 0.0 else 0.0
		sil.albedo_color.a = move_toward(sil.albedo_color.a, target_alpha, delta / fade_time)
		if sil.albedo_color.a <= 0.01:
			mesh.material_overlay = null
			_lifted.erase(mesh)
			_fade.erase(rec)
