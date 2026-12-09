class_name VehicleSpec
extends Resource
## Shared, read-only ride configuration. Runtime state belongs to Player.
@export var display_name := "Bicycle"
@export_multiline var description := ""
@export var colour := Color.WHITE
@export var unlock_cost := 0
@export var speed := 23.0
@export var accel := 26.0
@export var braking := 40.0
@export var turn_rate := 5.0
@export var reverse_speed := 0.0
@export var radius := 0.55
@export var height := 1.7
@export var turbo := 0.0
@export var engine := false
@export var engine_hz := 0.0
@export var carry := 0.9
@export var inset := 0.05
@export var pay_multiplier := 1.0
func movement() -> Dictionary:
	return {"speed": speed, "accel": accel, "braking": braking, "radius": radius,
		"height": height, "turbo": turbo, "engine": engine, "engine_hz": engine_hz,
		"carry": carry, "inset": inset, "turn_rate": turn_rate, "reverse_speed": reverse_speed}
