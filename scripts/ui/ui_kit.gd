class_name UIKit
## Small helpers for building menu screens in code.

const TITLE_FONT_SIZE := 84
const EYEBROW := 20


static func label(text: String, size: int, colour: Color = UITheme.INK, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	if bold:
		l.add_theme_font_override("font", UITheme.BOLD_FONT)
	return l


static func button(text: String, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(268, 56)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if primary:
		var hov := b.get_theme_stylebox("hover", "Button").duplicate() as StyleBoxFlat
		hov.border_color = UITheme.TERRACOTTA
		b.add_theme_stylebox_override("hover", hov)
	return b


## A full-bleed paper backdrop with the title treatment.
static func backdrop(parent: Control) -> void:
	var bg := ColorRect.new()
	bg.color = UITheme.PAPER
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)
	# Corner framing lines, like a printed menu card.
	var frame := Control.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.draw.connect(func():
		var r := Rect2(Vector2(18, 18), frame.size - Vector2(36, 36))
		frame.draw_rect(r, UITheme.INK, false, 2.0)
	)
	parent.add_child(frame)


static func scaled_title(parent: Control) -> Label:
	var l := label("SOMETIME\nBETWEEN\n11 AND 3", 62, UITheme.INK, true)
	l.add_theme_constant_override("line_spacing", -8)
	parent.add_child(l)
	return l
