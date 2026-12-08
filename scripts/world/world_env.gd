extends Node3D
## Golden-hour lighting: warm sky, long soft key light, cool ink-ish shadows.
## Everything is built in code so the look lives in one readable place.

@export var sun_energy := 1.25
@export var sun_angle_deg := Vector3(-52.0, -38.0, 0.0)
@export var sun_colour := Color(1.0, 0.94, 0.84)
@export var ambient_energy := 0.72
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
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.55
	env.ambient_light_color = ambient_colour
	env.ambient_light_energy = ambient_energy
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	# Glow and SSAO need a Forward-class renderer. Compatibility is the one that
	# cannot draw them, and it was the iOS renderer until now, which is why the
	# bloom was missing on device but present in the browser. Both `forward_plus`
	# (web/desktop) and `mobile` (iOS) support them, so gate on "not
	# Compatibility" rather than on Forward+ specifically.
	var method := RenderingServer.get_current_rendering_method()
	# Glow reaches both Forward+ and Mobile; SSAO is Forward+ only (the Mobile
	# renderer warns and ignores it), so the two are gated separately.
	var forward := method != "gl_compatibility"
	var has_ssao := method == "forward_plus"
	env.ssao_enabled = has_ssao
	env.ssao_radius = 1.6
	env.ssao_intensity = 1.4
	env.fog_enabled = true
	env.fog_light_color = Color("efd9b8")
	env.fog_density = 0.0035
	env.fog_sky_affect = 0.35
	# A tight, warm bloom on the low sun and the lit windows. Threshold sits just
	# under the sun's tonemapped highlight so the road does not wash out.
	env.glow_enabled = forward
	env.glow_intensity = 0.55
	env.glow_strength = 1.0
	env.glow_bloom = 0.08
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 0.95
	env.glow_hdr_scale = 2.0
	env.glow_normalized = false
	for level in [3, 5]:
		env.set_glow_level(level, 1.0)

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
