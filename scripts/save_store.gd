class_name DeliverySaveStore
extends RefCounted
## JSON only. A temporary file and last good backup protect interrupted writes.
const VERSION := 1

static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK or not parser.data is Dictionary:
		return {}
	var data: Dictionary = parser.data
	if not data.has("money") or not (data.get("version", 0) is float or data.get("version", 0) is int):
		return {}
	for key in ["money", "best_total", "best_day", "deliveries_made", "transport_tier"]:
		var value: Variant = data.get(key, 0)
		if not (value is float or value is int) or not is_finite(float(value)) or float(value) < 0.0 or float(value) > 1000000000.0:
			return {}
	if not data.get("settings", {}) is Dictionary or not data.get("tiers_unlocked", []) is Array:
		return {}
	# Versionless saves are the shipped v0 schema; v1 only adds settings and a stamp.
	return data

static func write(path: String, data: Dictionary) -> Error:
	var absolute := ProjectSettings.globalize_path(path)
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	# Never rotate a corrupt primary over the good backup during recovery.
	if not read(path).is_empty():
		error = DirAccess.copy_absolute(absolute, absolute + ".bak")
		if error != OK:
			return error
	return DirAccess.rename_absolute(absolute + ".tmp", absolute)
