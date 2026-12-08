extends Node
## Global progression + run settings for "Sometime Between 11 and 3".
## Autoloaded as `GameState`.

signal money_changed(total: int)
signal tier_changed(tier: int)

enum Tier { ON_FOOT, BICYCLE, CAR, DRONE, SEMI }

const TIER_NAMES := ["On Foot", "Bicycle", "Car", "Drone", "Semi"]
const TIER_DESCRIPTIONS := [
	"Hustle. Every second counts when you're on foot.",
	"Quick, nimble and ready for the next parcel.",
	"Fast on the grid. Hold turbo on clear streets.",
	"Fly straight over rooftops and traffic.",
	"Heavy hauler. Slower starts, bigger delivery payouts.",
]
const TIER_COLORS := [
	Color(0.82, 0.45, 0.34),
	Color(0.27, 0.60, 0.55),
	Color(0.23, 0.37, 0.65),
	Color(0.52, 0.36, 0.68),
	Color(0.85, 0.62, 0.20),
]

## Bicycle is unlocked from the start, the rest are things to work toward.
const START_TIER := Tier.BICYCLE
const START_MONEY := 28
## Order in which tiers unlock and what each costs (in delivery earnings).
const UNLOCK_COSTS := {
	Tier.CAR: 300,
	Tier.DRONE: 1600,
	Tier.SEMI: 6000,
}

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
var settings := {
	"sfx": true,
	"camera_zoom": 1.0,
	"camera_view": "top",  # "top" | "close" - both rigid, neither rotates
	"fullscreen": false,
	"clock_mode": false,   # off by default: "not to start"
	"day_minutes": 10,
	"city_level": 1,       # 0 = compact, 1 = downtown, 2 = sprawl
	"touch_controls": "auto",  # "auto" | "on" | "off"
	"force_touch": false,      # pretend to be a touchscreen (capture + testing)
}

const SAVE_PATH := "user://sometime_between.save"
var save_path := SAVE_PATH  # Tests redirect writes to their own file.


func _ready() -> void:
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
	var data := {
		"money": money,
		"best_total": best_total,
		"best_day": best_day,
		"deliveries_made": deliveries_made,
		"tiers_unlocked": Array(tiers_unlocked),
		"transport_tier": transport_tier,
		"settings": settings.duplicate(),
	}
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("Could not write save file: %s" % FileAccess.get_open_error())
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func load_game() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		return
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed
	money = int(data.get("money", START_MONEY))
	best_total = int(data.get("best_total", money))
	best_day = maxi(0, int(data.get("best_day", 0)))
	deliveries_made = int(data.get("deliveries_made", 0))
	var unlocked: Array[int] = [Tier.ON_FOOT, Tier.BICYCLE]
	var saved_unlocked: Variant = data.get("tiers_unlocked", [])
	if not saved_unlocked is Array:
		saved_unlocked = []
	for t in saved_unlocked:
		var ti := int(t)
		if ti >= 0 and ti <= Tier.SEMI and not unlocked.has(ti):
			unlocked.append(ti)
	tiers_unlocked = unlocked
	var saved_tier := int(data.get("transport_tier", START_TIER))
	transport_tier = saved_tier if is_unlocked(saved_tier) else START_TIER
	var raw_settings: Variant = data.get("settings", {})
	var saved_settings: Dictionary = raw_settings if raw_settings is Dictionary else {}
	for k in saved_settings.keys():
		if settings.has(k):
			settings[k] = saved_settings[k]
