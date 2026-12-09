extends Node
## Global progression + run settings for "Sometime Between 11 and 3".
## Autoloaded as `GameState`.

signal money_changed(total: int)
signal tier_changed(tier: int)

enum Tier { ON_FOOT, BICYCLE, CAR, DRONE, SEMI }

var TIER_NAMES: Array[String] = []
var TIER_DESCRIPTIONS: Array[String] = []
var TIER_COLORS: Array[Color] = []
signal save_problem(message: String)
var save_notice := ""
var save_blocked := false

## Bicycle is unlocked from the start, the rest are things to work toward.
const START_TIER := Tier.BICYCLE
const START_MONEY := 28
## Order in which tiers unlock and what each costs (in delivery earnings).
var UNLOCK_COSTS: Dictionary = {}

## Run settings, set from the menu.
var transport_tier: int = START_TIER
var clock_mode: bool = false  # The clock starts at 11:00 and runs to 15:00.

## Persistent progression.
var money: int = START_MONEY
var best_total: int = 0
var deliveries_made: int = 0
var best_day: int = 0
var last_run := {"earnings": 0, "deliveries": 0}
var tiers_unlocked: Array[int] = [Tier.ON_FOOT, Tier.BICYCLE]
const DEFAULT_SETTINGS := {
	"sfx": true,
	"camera_zoom": 1.0,
	"camera_view": "top",  # "top" | "close" - both rigid, neither rotates
	"fullscreen": false,
	"clock_mode": false,   # off by default: "not to start"
	"day_minutes": 10,
	"city_level": 1,       # 0 = compact, 1 = downtown, 2 = sprawl
	"touch_controls": "auto",  # "auto" | "on" | "off"
	"world_seed": 0, # 0 rolls a new city; positive seeds replay a layout.
	"shake_strength": 0.65,
	"reduce_motion": false,
	"toggle_turbo": false,
	"handling": "steer", # Point to steer, or direct movement for comparison.
	"stick_deadzone": 0.22,
	"bindings": {},
	"force_touch": false,      # pretend to be a touchscreen (capture + testing)
}

var settings: Dictionary = DEFAULT_SETTINGS.duplicate(true)

const SAVE_PATH := "user://sometime_between.save"
var save_path := SAVE_PATH  # Tests redirect writes to their own file.


func _ready() -> void:
	for i in DeliveryCatalog.VEHICLES.size():
		var spec = DeliveryCatalog.VEHICLES[i]
		TIER_NAMES.append(spec.display_name)
		TIER_DESCRIPTIONS.append(spec.description)
		TIER_COLORS.append(spec.colour)
		if spec.unlock_cost > 0:
			UNLOCK_COSTS[i] = spec.unlock_cost
	load_game()


func reset_progress() -> void:
	money = START_MONEY
	best_total = 0
	best_day = 0
	last_run = {"earnings": 0, "deliveries": 0}
	deliveries_made = 0
	tiers_unlocked = [Tier.ON_FOOT, Tier.BICYCLE]
	transport_tier = START_TIER
	save_game()
	money_changed.emit(money)
	tier_changed.emit(transport_tier)


func is_unlocked(tier: int) -> bool:
	return tiers_unlocked.has(tier)


func unlock_cost(tier: int) -> int:
	return int(UNLOCK_COSTS.get(tier, 0))


func can_unlock(tier: int) -> bool:
	return not is_unlocked(tier) and money >= unlock_cost(tier)


func try_unlock(tier: int) -> bool:
	if not UNLOCK_COSTS.has(tier):
		return false
	if is_unlocked(tier) or money < unlock_cost(tier):
		return false
	if unlock_cost(tier) > 0:
		money -= unlock_cost(tier)
	tiers_unlocked.append(tier)
	save_game()
	money_changed.emit(money)
	tier_changed.emit(transport_tier)
	return true


func add_money(amount: int) -> void:
	if amount == 0:
		return
	money += amount
	if money > best_total:
		best_total = money
	money_changed.emit(money)
	save_game()


func select_tier(tier: int) -> void:
	if not is_unlocked(tier):
		return
	transport_tier = tier
	save_game()
	tier_changed.emit(tier)


func record_delivery() -> void:
	deliveries_made += 1


func record_run(earnings: int, count: int) -> void:
	last_run = {"earnings": earnings, "deliveries": count}
	best_day = maxi(best_day, earnings)
	save_game()


func money_text(amount: int) -> String:
	return "$" + _with_commas(amount)


func _with_commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


# --- persistence -------------------------------------------------------------

func save_game() -> void:
	if save_blocked:
		return
	var data := {
		"version": DeliverySaveStore.VERSION,
		"money": money,
		"best_total": best_total,
		"best_day": best_day,
		"deliveries_made": deliveries_made,
		"tiers_unlocked": Array(tiers_unlocked),
		"transport_tier": transport_tier,
		"settings": settings.duplicate(),
	}
	var error := DeliverySaveStore.write(save_path, data)
	if error != OK:
		save_notice = "Progress could not be saved. Please check available storage."
		save_problem.emit(save_notice)
		push_warning("Save failed: %s" % error_string(error))


func load_game() -> void:
	save_notice = ""
	save_blocked = false
	var data := DeliverySaveStore.read(save_path)
	if int(data.get("version", 0)) > DeliverySaveStore.VERSION:
		save_blocked = true
		save_notice = "This progress was saved by a newer version. Update the game to continue saving."
		return
	if data.is_empty():
		data = DeliverySaveStore.read(save_path + ".bak")
		if int(data.get("version", 0)) > DeliverySaveStore.VERSION:
			save_blocked = true
			save_notice = "The backup needs a newer version. Update the game to continue saving."
			return
		if not data.is_empty():
			save_notice = "Recovered your progress from the last backup."
		elif FileAccess.file_exists(save_path):
			save_notice = "Saved progress could not be read. A new day is available."
	if data.is_empty():
		return
	money = int(data.get("money", START_MONEY))
	best_total = int(data.get("best_total", money))
	best_day = maxi(0, int(data.get("best_day", 0)))
	deliveries_made = int(data.get("deliveries_made", 0))
	var unlocked: Array[int] = [Tier.ON_FOOT, Tier.BICYCLE]
	var saved_unlocked: Variant = data.get("tiers_unlocked", [])
	if not saved_unlocked is Array:
		saved_unlocked = []
	for t in saved_unlocked:
		if not (t is int or t is float):
			continue
		var ti := int(t)
		if ti >= 0 and ti <= Tier.SEMI and not unlocked.has(ti):
			unlocked.append(ti)
	tiers_unlocked = unlocked
	var saved_tier := int(data.get("transport_tier", START_TIER))
	transport_tier = saved_tier if is_unlocked(saved_tier) else START_TIER
	var raw_settings: Variant = data.get("settings", {})
	var saved_settings: Dictionary = raw_settings if raw_settings is Dictionary else {}
	settings = DEFAULT_SETTINGS.duplicate(true)
	for k in saved_settings:
		if not settings.has(k):
			continue
		var value: Variant = saved_settings[k]
		var expected: Variant = settings[k]
		if typeof(value) == typeof(expected) or (value is float or value is int) and (expected is float or expected is int):
			settings[k] = value
	for key in ["camera_zoom", "day_minutes", "city_level", "world_seed", "shake_strength", "stick_deadzone"]:
		if not is_finite(float(settings[key])):
			settings[key] = DEFAULT_SETTINGS[key]
	settings.camera_zoom = clampf(float(settings.camera_zoom), 0.55, 1.8)
	settings.day_minutes = clampi(int(settings.day_minutes), 5, 30)
	settings.city_level = clampi(int(settings.city_level), 0, 2)
	settings.world_seed = clampi(int(settings.world_seed), 0, 999999999)
	settings.shake_strength = clampf(float(settings.shake_strength), 0.0, 1.0)
	settings.stick_deadzone = clampf(float(settings.stick_deadzone), 0.05, 0.5)
	if not settings.touch_controls in ["auto", "on", "off"]:
		settings.touch_controls = "auto"

	if not settings.handling in ["steer", "direct"]:
		settings.handling = "steer"
