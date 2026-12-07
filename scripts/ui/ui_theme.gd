@tool
class_name UITheme
## Shared palette + theme builder for the menu and HUD.
## Paper / ink / terracotta palette with a flat, rounded, hand-set look.

const INK := Color("2f2a26")
const PAPER := Color("f5edda")
const PAPER_DIM := Color("e6dccf")
const PAPER_DARK := Color("cfc2b2")
const TERRACOTTA := Color("d06a4b")
const TERRACOTTA_DARK := Color("a84f35")
const TEAL := Color("2e7d74")
const GOLD := Color("e8a33d")
const FADED := Color("7a6f66")
const SKY := Color("e8cfa8")

const REGULAR_FONT := preload("res://assets/fonts/Inter_Regular.woff2")
const BOLD_FONT := preload("res://assets/fonts/Inter_Bold.woff2")


static func font(serif := false) -> Font:
	# Inter is the only bundled family; the `serif` hint is kept for callers
	# that want a distinct display face later.
	return BOLD_FONT if serif else REGULAR_FONT


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = REGULAR_FONT
	t.default_font_size = 20

	# Buttons: flat paper cards with an ink outline that warm up on hover.
	t.set_stylebox("normal", "Button", _box(PAPER, INK, 2, 7))
	t.set_stylebox("hover", "Button", _box(Color("fff8eb"), TERRACOTTA, 3, 7))
	t.set_stylebox("pressed", "Button", _box(Color("e9dcc4"), INK, 3, 7))
	t.set_stylebox("focus", "Button", _outline_box(TERRACOTTA, 2, 7))
	t.set_stylebox("disabled", "Button", _box(PAPER_DIM, PAPER_DARK, 2, 7))
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", TERRACOTTA_DARK)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", INK)
	t.set_color("font_disabled_color", "Button", FADED)
	t.set_font_size("font_size", "Button", 23)
	for type in ["CheckButton", "OptionButton"]:
		t.set_font_size("font_size", type, 20)
		t.set_color("font_color", type, INK)

	t.set_stylebox("panel", "Panel", _box(PAPER, INK, 2, 9))
	var panel := _box(PAPER, PAPER_DARK, 1, 18)
	panel.shadow_color = Color(0.03, 0.08, 0.09, 0.28)
	panel.shadow_size = 16
	panel.shadow_offset = Vector2(0, 8)
	panel.content_margin_top = 24
	panel.content_margin_bottom = 24
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_color("font_color", "Label", INK)

	var slider := StyleBoxFlat.new()
	slider.bg_color = Color("d9ccb8")
	slider.set_corner_radius_all(6)
	slider.content_margin_top = 6
	slider.content_margin_bottom = 6
	t.set_stylebox("slider", "HSlider", slider)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = TERRACOTTA
	grabber.set_corner_radius_all(10)
	t.set_stylebox("grabber_area", "HSlider", grabber)

	return t


static func _box(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 12
	s.content_margin_bottom = 12
	s.anti_aliasing = true
	return s


static func _outline_box(border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 12
	s.content_margin_bottom = 12
	s.anti_aliasing = true
	return s
