class_name DeliveryCatalog
extends RefCounted
const VEHICLES = [preload("res://data/vehicles/on_foot.tres"), preload("res://data/vehicles/bicycle.tres"),
	preload("res://data/vehicles/car.tres"), preload("res://data/vehicles/drone.tres"), preload("res://data/vehicles/semi.tres")]
const JOBS = [preload("res://data/jobs/standard.tres"), preload("res://data/jobs/express.tres"),
	preload("res://data/jobs/fragile.tres"), preload("res://data/jobs/freight.tres")]
static func movement_table() -> Dictionary:
	var result := {}
	for i in VEHICLES.size():
		result[i] = VEHICLES[i].movement()
	return result
static func pay_table() -> Array[float]:
	var result: Array[float] = []
	for spec in VEHICLES:
		result.append(spec.pay_multiplier)
	return result
