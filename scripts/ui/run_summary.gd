extends Control
## Run statistics are separate from the lifetime wallet and unlock spending.

var card: PanelContainer

func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	theme = UITheme.make_theme()
	UIKit.backdrop(self)
	card = PanelContainer.new()
	add_child(card)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 18)
	scroll.add_child(col)
	col.add_child(UIKit.label("SHIFT COMPLETE", 18, UITheme.TEAL, true))
	col.add_child(UIKit.label("It's 3 o'clock.", 38, UITheme.INK, true))
	col.add_child(UIKit.label("TODAY'S EARNINGS", 16, UITheme.FADED, true))
	col.add_child(UIKit.label(GameState.money_text(int(GameState.last_run.earnings)), 64, UITheme.TERRACOTTA, true))
	var detail := UIKit.label("%d deliveries this shift\nBest shift: %s\nWallet: %s" % [int(GameState.last_run.deliveries), GameState.money_text(GameState.best_day), GameState.money_text(GameState.money)], 22, UITheme.INK)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(detail)
	var again := UIKit.button("Another day", true)
	again.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/game.tscn"))
	col.add_child(again)
	again.call_deferred("grab_focus")
	var menu := UIKit.button("Main menu", false)
	menu.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	col.add_child(menu)
	get_viewport().size_changed.connect(_layout)
	_layout()

func _layout() -> void:
	var canvas := get_viewport().get_visible_rect().size
	var width := 440.0 if canvas.x < canvas.y else 1000.0
	var factor := canvas.x / width
	scale = Vector2.ONE * factor
	size = canvas / factor
	var card_width := minf(560.0, size.x - 32)
	card.position = Vector2((size.x - card_width) * 0.5, 24)
	card.size = Vector2(card_width, size.y - 48)
