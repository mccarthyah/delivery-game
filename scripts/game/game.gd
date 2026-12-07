extends Node3D
## One run of the city: pickup -> dropoff loop, cash, tier switching, an
## optional 11:00-15:00 delivery clock, and the silhouette-aware camera.

const TIER_NAMES := ["On Foot", "Bicycle", "Car", "Drone", "Semi"]
const PAY_BASE := 18
const PAY_STEPS := 9
const CLOCK_TOTAL := 4.0 * 60.0 * 60.0  # 11:00 -> 15:00 in game seconds.

@onready var city: City = $City
@onready var player: Player = $Player
@onready var cam_rig: CameraRig = $CameraRig
@onready var hud: HUD = $HUD
@onready var traffic: Traffic = $Traffic

var state := "pickup"  # pickup -> deliver
var job_pay := 0
var deliveries := 0
var clock_seconds := CLOCK_TOTAL
var clock_running := false
var paused := false
var _pause_layer: CanvasLayer
var _last_silhouette := 0
var _touch: CanvasLayer
var _zoom_save: Timer


func _ready() -> void:
	SFX.init(self)
	_tune_city()
	city.generate(11)
	traffic.setup(city, 10)
	# Spawn on the street beside the pickup, not at a fixed offset from it: a
	# raw offset drifts off the road whenever the grid is re-anchored, and the
	# courier ends up wedged against a building.
	player.warp_to(city.street_point(Vector3(city.pickup_spot.x, 0, city.pickup_spot.y))
			+ Vector3(0, 0.1, 0))
	cam_rig.bind_city(city)
	cam_rig.set_target(player)
	cam_rig.set_zoom(float(GameState.settings.get("camera_zoom", 1.0)))
	cam_rig.silhouette_state.connect(_on_silhouette_state)
	player.tier_applied.connect(_on_tier_applied)
	hud.bind(city, player)
	clock_running = bool(GameState.settings.get("clock_mode", false))
	hud.show_clock(clock_running)
	_start_job()
	_refresh_hud()
	_maybe_add_touch_controls()
	await get_tree().create_timer(0.6).timeout
	if not is_inside_tree():
		return
	hud.toast("Collect the parcel at the teal ring", UITheme.TEAL)


## Touch controls follow the device by default (a tablet or phone gets them, a
## desktop browser gets the keyboard), and the menu can force them on or off.
func wants_touch_controls() -> bool:
	var preference := String(GameState.settings.get("touch_controls", "auto"))
	if preference == "on":
		return true
	if preference == "off":
		return false
	return DisplayServer.is_touchscreen_available() or bool(GameState.settings.get("force_touch", false))


func _maybe_add_touch_controls() -> void:
	if not wants_touch_controls():
		return
	# Loaded by path rather than a class_name so the script stays out of the
	# global class cache (see the note in ui_theme.gd about load order).
	_touch = load("res://scripts/ui/touch_controls.gd").new()
	_touch.name = "TouchControls"
	_touch.ride_pressed.connect(_cycle_ride)
	_touch.pause_pressed.connect(_toggle_pause)
	_touch.zoom_changed.connect(_zoom_to)
	# Let the pads read the rig directly, so a pinch never starts from a stale
	# mirrored value.
	_touch.live_zoom = func() -> float: return cam_rig.zoom
	_touch.camera_zoom = cam_rig.zoom
	add_child(_touch)
	hud.set_touch_mode(true)
	# The layer lays out in _ready, which fires inside add_child, so its size is
	# known now. Tell the HUD how tall the pads really are and keep it current
	# when the screen changes.
	hud.set_pad_footprint(_touch.pad_height())
	_touch.footprint_changed.connect(hud.set_pad_footprint)


## Explicit entry point for the touch layer (tests, and hosts that hand the
## game input before the canvas has focus). Normal play arrives via `_input`.
func feed_touch(event: InputEvent) -> void:
	if _touch != null:
		_touch.feed(event)


func _tune_city() -> void:
	# Levels = grid size. Keep the route clear cells consistent with the
	# pickup/dropoff layout below.
	var level := int(GameState.settings.get("city_level", 1))
	match level:
		0:
			city.north_south_roads = 5
			city.east_west_roads = 4
			city.building_cap = 60
		2:
			city.north_south_roads = 9
			city.east_west_roads = 7
			city.building_cap = 150
		_:
			pass


func _start_job() -> void:
	state = "pickup"
	job_pay = PAY_BASE + deliveries * PAY_STEPS + randi_range(0, 6)


func _physics_process(delta: float) -> void:
	# Pause must still listen for pause: otherwise the keyboard (or a touch
	# button) can open the card and the only way out is to find Resume.
	if Input.is_action_just_pressed("pause"):
		_toggle_pause()
		return
	if paused:
		return
	SFX.update_engine(delta)
	cam_rig.set_speed_boost(clampf(player.speed_ratio() - 0.55, 0.0, 1.0))

	if clock_running:
		clock_seconds -= delta
		hud.set_clock(_clock_text(), clampf(clock_seconds / CLOCK_TOTAL, 0.0, 1.0))
		if clock_seconds <= 0.0:
			_end_day()

	# Pickup / delivery checks.
	if state == "pickup":
		var d := _dist_to(city.pickup_spot)
		hud.set_objective("Pickup %d m away  ·  pays $%d" % [int(d), job_pay])
		if d < 3.0:
			_pick_up()
	else:
		var d := _dist_to(city.dropoff_spot)
		hud.set_objective("Deliver %d m away  ·  pays $%d" % [int(d), job_pay])
		if d < 3.2:
			_deliver()

	if Input.is_action_just_pressed("cycle_ride"):
		_cycle_ride()
	if Input.is_action_just_pressed("zoom_in"):
		_zoom(0.08)
	if Input.is_action_just_pressed("zoom_out"):
		_zoom(-0.08)


func _dist_to(p: Vector2) -> float:
	return Vector2(player.global_position.x - p.x, player.global_position.z - p.y).length()


func _pick_up() -> void:
	state = "deliver"
	player.carrying = true
	SFX.play("pickup")
	hud.toast("Parcel aboard — get it to the terracotta ring", UITheme.GOLD)
	_build_cargo()


func _deliver() -> void:
	state = "pickup"
	player.carrying = false
	for c in player.cargo.get_children():
		c.queue_free()
	var pay := int(round(job_pay * Player.PAY_MULT[player.tier]))
	GameState.add_money(pay)
	deliveries += 1
	GameState.record_delivery()
	SFX.play("deliver")
	SFX.play("cash", -7.0, 1.7)
	cam_rig.shake(0.14)
	hud.set_money(GameState.money)
	hud.set_deliveries(deliveries)
	hud.toast("+$%d delivered" % pay, UITheme.TEAL)
	_check_unlocks()
	_start_job()


func _build_cargo() -> void:
	for c in player.cargo.get_children():
		c.queue_free()
	var box := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.75, 0.6, 0.6) if player.tier >= 2 else Vector3(0.5, 0.45, 0.45)
	box.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = UITheme.GOLD.darkened(0.08)
	m.roughness = 0.7
	box.material_override = m
	player.cargo.add_child(box)
	player.cargo.position = Vector3(0, 1.5 if player.tier == 4 else 1.1, 0.2 if player.tier == 4 else 0.0)


func _check_unlocks() -> void:
	var next_tier := -1
	for t in [GameState.Tier.CAR, GameState.Tier.DRONE, GameState.Tier.SEMI]:
		if not GameState.is_unlocked(t):
			next_tier = t
			break
	if next_tier == -1:
		return
	if GameState.money >= GameState.unlock_cost(next_tier):
		GameState.try_unlock(next_tier)
		SFX.play("unlock")
		hud.toast("%s unlocked — press Tab" % TIER_NAMES[next_tier], UITheme.TERRACOTTA)


func _cycle_ride() -> void:
	var unlocked: Array[int] = GameState.tiers_unlocked.duplicate()
	unlocked.sort()
	if unlocked.size() < 2:
		return
	var idx := unlocked.find(player.tier)
	var next: int = unlocked[(idx + 1) % unlocked.size()]
	GameState.select_tier(next)
	player.apply_tier(next)
	SFX.play("click", -5.0, 1.1)


func _on_tier_applied(t: int) -> void:
	hud.set_tier(TIER_NAMES[t])
	if player.carrying:
		_build_cargo()


func _on_silhouette_state(count: int) -> void:
	player.set_silhouette(count > 0)
	_last_silhouette = count


func _refresh_hud() -> void:
	hud.set_money(GameState.money)
	hud.set_deliveries(deliveries)
	hud.set_tier(TIER_NAMES[player.tier])
	hud.set_clock(_clock_text(), 1.0)


func _clock_text() -> String:
	var minutes := int((CLOCK_TOTAL - clock_seconds) / 60.0)
	var total := 11 * 60 + minutes
	return "%d:%02d" % [total / 60, total % 60]


func _end_day() -> void:
	clock_running = false
	paused = true
	player.input_enabled = false
	player.frozen = true
	SFX.set_engine(false, 40.0, -40.0)
	hud.toast("Three o'clock. Day over.", UITheme.TERRACOTTA)
	await get_tree().create_timer(1.4).timeout
	get_tree().change_scene_to_file("res://scenes/run_summary.tscn")


## Absolute zoom from a pinch: applied every frame while the fingers move, but
## the settings file is only written once the pinch settles (a save per frame
## would hitch on a phone).
func _zoom_to(z: float) -> void:
	cam_rig.set_zoom(z)
	if _touch != null:
		_touch.camera_zoom = cam_rig.zoom
	if _zoom_save == null:
		_zoom_save = Timer.new()
		_zoom_save.one_shot = true
		_zoom_save.wait_time = 0.35
		_zoom_save.timeout.connect(_commit_zoom)
		add_child(_zoom_save)
	_zoom_save.start()


## Write the zoom that the pinch settled on (read live, so a later wheel or
## pinch in the same window is never clobbered by a stale value).
func _commit_zoom() -> void:
	GameState.settings["camera_zoom"] = cam_rig.zoom
	GameState.save_game()


func _zoom(dir: float) -> void:
	cam_rig.add_zoom(dir)
	if _touch != null:
		_touch.camera_zoom = cam_rig.zoom
	GameState.settings["camera_zoom"] = cam_rig.zoom
	GameState.save_game()


func _toggle_pause() -> void:
	paused = not paused
	player.input_enabled = not paused
	player.frozen = paused
	if paused:
		player.velocity = Vector3.ZERO
		SFX.set_engine(false, 40.0, -40.0)
		_open_pause()
	else:
		if _pause_layer:
			_pause_layer.queue_free()
			_pause_layer = null


func _open_pause() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 20
	var bg := ColorRect.new()
	bg.color = Color(0.96, 0.93, 0.86, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(bg)
	var box := VBoxContainer.new()
	box.theme = UITheme.make_theme()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(340, 0)
	box.position = Vector2(-170, -150)
	box.add_theme_constant_override("separation", 14)
	_pause_layer.add_child(box)
	var title := Label.new()
	title.text = "Paused"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_font_override("font", UITheme.BOLD_FONT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var resume := Button.new()
	resume.text = "Resume"
	resume.custom_minimum_size = Vector2(0, 64)
	resume.pressed.connect(_toggle_pause)
	box.add_child(resume)
	var menu := Button.new()
	menu.text = "Main menu"
	menu.custom_minimum_size = Vector2(0, 64)
	menu.pressed.connect(_to_menu)
	box.add_child(menu)
	add_child(_pause_layer)


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
