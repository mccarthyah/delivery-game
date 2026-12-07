extends Node3D
## Golden-hour lighting: warm sky, long soft key light, cool ink-ish shadows.
## Everything is built in code so the look lives in one readable place.

@export var sun_energy := 0.95
@export var sun_angle_deg := Vector3(-52.0, -38.0, 0.0)
@export var sun_colour := Color(1.0, 0.94, 0.84)
@export var ambient_energy := 0.45
@export var ambient_colour := Color(0.78, 0.82, 0.92)


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color("a9bdd7")
	psm.sky_horizon_color = Color("f2d9ae")
	psm.ground_horizon_color = Color("e8cfae")
	psm.ground_bottom_color = Color("cdbb9e")
	psm.sun_angle_max = 30.0
	psm.sun_curve = 0.12
	sky.sky_material = psm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.ambient_light_color = ambient_colour
	env.ambient_light_energy = ambient_energy
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 0.85
	env.tonemap_white = 6.0
	# SSAO is a Forward+ feature; the Compatibility renderer (used by the web
	# build) ignores it, so only ask for it when it can be honoured.
	var has_ssao := RenderingServer.get_current_rendering_method() == "forward_plus"
	env.ssao_enabled = has_ssao
	env.ssao_radius = 1.6
	env.ssao_intensity = 1.4
	env.fog_enabled = true
	env.fog_light_color = Color("efd9b8")
	env.fog_density = 0.0035
	env.fog_sky_affect = 0.35
	env.glow_enabled = false

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = sun_colour
	sun.light_energy = sun_energy
	sun.rotation_degrees = sun_angle_deg
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 120.0
	sun.directional_shadow_split_1 = 0.08
	sun.directional_shadow_split_2 = 0.2
	sun.directional_shadow_split_3 = 0.5
	sun.shadow_blur = 1.4
	sun.light_angular_distance = 1.2
	add_child(sun)

	# A cool fill from the opposite side keeps ink shadows from going black.
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.62, 0.72, 0.95)
	fill.light_energy = 0.22
	fill.rotation_degrees = Vector3(-26.0, 142.0, 0.0)
	fill.shadow_enabled = false
	add_child(fill)


func set_sun_energy(e: float) -> void:
	for c in get_children():
		if c is DirectionalLight3D and (c as DirectionalLight3D).shadow_enabled:
			(c as DirectionalLight3D).light_energy = e
