extends Control
## End-of-day card shown when the delivery clock runs out (4 in-game hours).
## Reached from gameplay once "the clock" is switched on.

const PAY_DETAIL := "You stopped at"


func _ready() -> void:
	UIKit.backdrop(self)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER)
	col.custom_minimum_size = Vector2(560, 0)
	col.position = Vector2(-280, -220)
	col.add_theme_constant_override("separation", 14)
	add_child(col)

	col.add_child(UIKit.label("QUITTING TIME", UIKit.EYEBROW, UITheme.FADED))
	col.add_child(UIKit.label("It's 3 o'clock.", 64, UITheme.INK, true))
	col.add_child(UIKit.label("The day's takings are counted and the parcels are done.", 22, UITheme.FADED))
	col.add_child(UIKit.label(GameState.money_text(GameState.money), 96, UITheme.TERRACOTTA, true))
	col.add_child(UIKit.label("%d deliveries on the books. Best day: %s." % [
		GameState.deliveries_made, GameState.money_text(GameState.best_total)
	], 20, UITheme.INK))

	var again := UIKit.button("Another day", true)
	again.pressed.connect(func():
		SFX.play("click", -6.0)
		get_tree().change_scene_to_file("res://scenes/game.tscn")
	)
	col.add_child(again)
	var menu := UIKit.button("Main menu", false)
	menu.pressed.connect(func():
		SFX.play("back", -6.0)
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	)
	col.add_child(menu)
