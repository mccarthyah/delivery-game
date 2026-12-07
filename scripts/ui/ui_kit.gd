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
	b.custom_minimum_size = Vector2(0, 60)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if primary:
		b.add_theme_stylebox_override("normal", UITheme._box(UITheme.TEAL, UITheme.TEAL, 2, 12))
		b.add_theme_stylebox_override("hover", UITheme._box(Color("23685f"), UITheme.TEAL, 2, 12))
		b.add_theme_stylebox_override("pressed", UITheme._box(Color("1b514b"), UITheme.TEAL, 2, 12))
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(state, UITheme.PAPER)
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
