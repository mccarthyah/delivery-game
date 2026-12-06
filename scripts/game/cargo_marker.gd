extends Label3D
## The floating parcel tag over the current pickup / dropoff point.
## Bobs gently and always faces the camera plank (billboard off, tilted).

var _t := 0.0
var _base_y := 0.0


func _ready() -> void:
	_base_y = position.y
	font = UITheme.BOLD_FONT
	font_size = 72
	pixel_size = 0.011
	modulate = UITheme.GOLD.darkened(0.1)
	outline_modulate = UITheme.PAPER
	outline_size = 14
	no_depth_test = false


func _process(delta: float) -> void:
	_t += delta
	position.y = _base_y + sin(_t * 2.2) * 0.18
	rotation_degrees.y = sin(_t * 0.7) * 6.0
