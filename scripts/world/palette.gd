class_name Palette
## Colour + material helpers shared across world builders.


static func pick(colours: Array, rng: RandomNumberGenerator) -> Color:
	return colours[rng.randi_range(0, colours.size() - 1)]


## Ink colour used for silhouettes, toned per world palette.
static func ink() -> Color:
	return Color("211f27")


## Ordinary rough material.
static func mat(colour: Color, roughness := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour.srgb_to_linear()
	m.roughness = roughness
	return m


## Flat, unlit material (window bands, road paint, markers).
static func flat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m
