class_name DeliveryHandling
extends RefCounted
## Pure movement step, shared by gameplay and the handling regressions.
static func step(input: Vector2, velocity: Vector2, heading: Vector2, spec: Dictionary,
		delta: float, braking: bool, boost: float, steer: bool) -> Dictionary:
	var strength := clampf(input.length(), 0.0, 1.0)
	var direction := input.normalized() if strength > 0.001 else Vector2.ZERO
	var facing := heading.normalized() if heading.length_squared() > 0.001 else Vector2.UP
	var acceleration := float(spec.accel)
	var deceleration := float(spec.braking) * (2.2 if braking else 1.0)
	var target_speed := float(spec.speed) * boost * strength
	if braking or strength < 0.001:
		return {"velocity": velocity.move_toward(Vector2.ZERO, deceleration * delta), "heading": facing}
	if not steer:
		var target := direction * target_speed
		var rate := deceleration if velocity.dot(target) < 0.0 or target.length() < velocity.length() else acceleration
		var next := velocity.move_toward(target, rate * delta)
		return {"velocity": next, "heading": next.normalized() if next.length() > 0.1 else facing}
	var reverse_speed := float(spec.get("reverse_speed", 0.0))
	if reverse_speed > 0.0 and facing.dot(direction) < -0.7:
		var signed_speed := velocity.dot(facing)
		# Pointing behind a moving vehicle brakes first; once stopped, it reverses
		# at parking speed rather than trying to turn around inside a narrow road.
		var target := -reverse_speed * strength if signed_speed < 0.5 else 0.0
		var rate := acceleration if target < 0.0 else deceleration
		return {"velocity": facing * move_toward(signed_speed, target, rate * delta), "heading": facing}
	var current_speed := velocity.length()
	var error := facing.angle_to(direction)
	var fraction := clampf(current_speed / maxf(float(spec.speed), 0.01), 0.0, 1.0)
	var turn_rate := float(spec.turn_rate) * lerpf(1.8, 0.85, fraction)
	facing = facing.rotated(clampf(error, -turn_rate * delta, turn_rate * delta))
	# Tight corners shed speed, giving the vehicle room to complete the turn.
	var alignment := maxf(0.0, facing.dot(direction))
	target_speed *= lerpf(0.20, 1.0, alignment)
	var rate := deceleration if target_speed < current_speed else acceleration
	var next_speed := move_toward(current_speed, target_speed, rate * delta)
	return {"velocity": facing * next_speed, "heading": facing}
