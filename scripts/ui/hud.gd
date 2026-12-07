class_name HUD
extends CanvasLayer
## In-run HUD: money, deliveries, ride, clock, minimap, objective and toasts.
## Everything is built in code so the look lives next to the theme.

var _touch_mode := false
var money_label: Label
var delivery_label: Label
var tier_label: Label
var clock_label: Label
var clock_box: VBoxContainer
var dest_label: Label
var toasts: VBoxContainer
var map: Control
var hints: Label
var _theme: Theme
var _fade := 1.0

const HINTS_DESKTOP := "WASD move   ·   Shift turbo   ·   Tab change ride   ·   wheel zoom   ·   Esc pause"
const HINTS_TOUCH := "D-pad to drive   ·   TURBO holds a boost   ·   Ride switches wheels"

const MAP_SIZE := 196.0
## Pad footprint, reported by the touch layer so the HUD never guesses wrong
## about how much of the corner the thumbs own.
var pad_height := 204.0
const MAP_SPAN := 230.0  ## world units the minimap width covers


func _ready() -> void:
	layer = 10
	_theme = UITheme.make_theme()
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme
	add_child(root)

	# Money, top left.
	var tl := VBoxContainer.new()
	tl.position = Vector2(28, 22)
	tl.add_theme_constant_override("separation", 0)
	root.add_child(tl)
	tl.add_child(_label("ON HAND", 15, UITheme.FADED))
	money_label = _label("$0", 34, UITheme.INK)
	money_label.add_theme_font_override("font", UITheme.BOLD_FONT)
	tl.add_child(money_label)
	delivery_label = _label("0 deliveries", 17, UITheme.FADED)
	tl.add_child(delivery_label)

	# Ride, top right.
	var tr := VBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.position = Vector2(-320, 22)
	tr.custom_minimum_size = Vector2(292, 0)
	root.add_child(tr)
	var rtag := _label("RIDE", 15, UITheme.FADED)
	rtag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr.add_child(rtag)
	tier_label = _label("Bicycle", 26, UITheme.INK)
	tier_label.add_theme_font_override("font", UITheme.BOLD_FONT)
	tier_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr.add_child(tier_label)

	# Clock, top centre (hidden unless the clock is on).
	clock_box = VBoxContainer.new()
	clock_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	clock_box.position = Vector2(-120, 18)
	clock_box.custom_minimum_size = Vector2(240, 0)
	clock_box.visible = false
	root.add_child(clock_box)
	clock_label = _label("11:00", 40, UITheme.INK)
	clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clock_label.add_theme_font_override("font", UITheme.BOLD_FONT)
	clock_box.add_child(clock_label)
	clock_box.add_child(_label("until 3 o'clock", 15, UITheme.FADED))

	# Objective + hints, bottom centre. Anchored with explicit offsets so the
	# text stays where it belongs at any aspect ratio (position alone on an
	# anchored Control resolves to literal coordinates near the top-left).
	dest_label = _label("", 22, UITheme.INK)
	dest_label.add_theme_font_override("font", UITheme.BOLD_FONT)
	dest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dest_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(dest_label)
	hints = _label(HINTS_DESKTOP, 15, UITheme.FADED)
	hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hints.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(hints)
	_layout_bottom_text(false)

	# Minimap, bottom right (moved to the top right when the touch pads need
	# the corner).
	map = Control.new()
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.custom_minimum_size = Vector2(MAP_SIZE, MAP_SIZE)
	map.size = Vector2(MAP_SIZE, MAP_SIZE)
	map.draw.connect(_draw_minimap.bind(map))
	root.add_child(map)
	_place_map(false)

	# Toasts.
	toasts = VBoxContainer.new()
	toasts.set_anchors_preset(Control.PRESET_CENTER)
	toasts.position = Vector2(-300, 70)
	toasts.custom_minimum_size = Vector2(600, 0)
	toasts.add_theme_constant_override("separation", 8)
	root.add_child(toasts)


func _label(text: String, size: int, colour: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	return l


# --- updates -----------------------------------------------------------------

func set_money(amount: int) -> void:
	money_label.text = "$" + _commas(amount)
	money_label.pivot_offset = money_label.size * 0.5
	var tw := create_tween()
	money_label.scale = Vector2(1.12, 1.12)
	tw.tween_property(money_label, "scale", Vector2.ONE, 0.2)


func set_deliveries(n: int) -> void:
	delivery_label.text = "%d deliver%s" % [n, "y" if n == 1 else "ies"]


func set_tier(name: String) -> void:
	tier_label.text = name


## The touch layer calls this with its real on-screen footprint, so the HUD can
## lift its bottom line and minimap clear of pads that scale with the screen.
func set_pad_footprint(height: float) -> void:
	pad_height = height
	if _touch_mode:
		_layout_bottom_text(true)
		_place_map(true)


## Touch devices get no keyboard hint, and the bottom text has to lift clear of
## the on-screen pads. Everything is anchor/offset driven so this holds at any
## aspect ratio.
func set_touch_mode(on: bool) -> void:
	_touch_mode = on
	hints.text = HINTS_TOUCH if on else HINTS_DESKTOP
	_layout_bottom_text(on)
	_place_map(on)


func is_touch_mode() -> bool:
	return _touch_mode


## Bottom text sits above the pads when they are on. The pad footprint is
## PAD_ROW (204px) + 26px margin, so 250px of clearance covers it.
func _layout_bottom_text(touch: bool) -> void:
	var lift := (pad_height + 46.0) if touch else 30.0
	var width := 680.0 if touch else 840.0
	# Never let the bottom line span the whole screen on a narrow window.
	var vis := get_viewport().get_visible_rect().size
	width = minf(width, maxf(vis.x - 80.0, 320.0))
	_anchor_bottom_centre(hints, width, lift, 19.0)
	_anchor_bottom_centre(dest_label, width, lift + 26.0, 28.0)


func _anchor_bottom_centre(c: Control, width: float, lift: float, height: float) -> void:
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = -width * 0.5
	c.offset_right = width * 0.5
	c.offset_top = -lift - height
	c.offset_bottom = -lift


## The pads own the bottom-right corner; the map moves up out of their way.
func _place_map(touch: bool) -> void:
	var margin := 28.0
	var top := -MAP_SIZE - margin
	if touch:
		top = -MAP_SIZE - margin - pad_height - 26.0
	map.anchor_left = 1.0
	map.anchor_right = 1.0
	map.anchor_top = 1.0
	map.anchor_bottom = 1.0
	map.offset_left = -MAP_SIZE - margin
	map.offset_right = -margin
	map.offset_top = top
	map.offset_bottom = top + MAP_SIZE


func show_clock(on: bool) -> void:
	clock_box.visible = on


func set_clock(text: String, fraction: float) -> void:
	clock_label.text = text
	clock_label.modulate = Color.WHITE.lerp(Color("d95f4b"), 1.0 - clampf(fraction * 2.2, 0.0, 1.0))


func set_objective(text: String) -> void:
	dest_label.text = text


func toast(text: String, colour: Color = UITheme.INK) -> void:
	var panel := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = UITheme.PAPER
	s.border_color = colour if colour != UITheme.INK else UITheme.INK
	s.set_border_width_all(2)
	s.set_corner_radius_all(8)
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", s)
	var l := _label(text, 22, colour)
	l.add_theme_font_override("font", UITheme.BOLD_FONT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(l)
	panel.modulate.a = 0.0
	toasts.add_child(panel)
	var tw := create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.16)
	tw.tween_interval(1.7)
	tw.tween_property(panel, "modulate:a", 0.0, 0.4)
	tw.tween_callback(panel.queue_free)
	while toasts.get_child_count() > 3:
		var old := toasts.get_child(0)
		toasts.remove_child(old)
		old.queue_free()


## Minimap data comes from the game scene.
var _map_city: City
var _map_player: Player


func bind(city: City, player: Player) -> void:
	_map_city = city
	_map_player = player


func _process(_delta: float) -> void:
	if map != null:
		map.queue_redraw()


func _draw_minimap(node: Control) -> void:
	if _map_city == null or _map_player == null:
		return
	var w := node.size.x
	var h := node.size.y
	var sc := w / MAP_SPAN
	var eye := Vector2(_map_player.global_position.x, _map_player.global_position.z)
	# Paper card.
	node.draw_rect(Rect2(0, 0, w, h), UITheme.PAPER, true)
	node.draw_rect(Rect2(0, 0, w, h), UITheme.INK, false, 2.0)
	# Streets.
	var cell: float = _map_city.CELL
	# Streets step from the map's west/north edge, the same grid the world uses.
	var half: Vector2 = _map_city.bounds_half()
	for i in _map_city.north_south_roads:
		var x: float = -half.x + cell * i
		var px := (x - eye.x) * sc + w * 0.5
		node.draw_line(Vector2(px, 0), Vector2(px, h), Color("d6c9b4"), 3.0)
	for i in _map_city.east_west_roads:
		var z: float = -half.y + cell * i
		var py := (z - eye.y) * sc + h * 0.5
		node.draw_line(Vector2(0, py), Vector2(w, py), Color("d6c9b4"), 3.0)
	# Job markers (clamped to the edge when off-map).
	for m in [[_map_city.pickup_spot, UITheme.TEAL], [_map_city.dropoff_spot, UITheme.TERRACOTTA]]:
		var pos := Vector2(m[0].x, m[0].y)
		var p := (pos - eye) * sc + Vector2(w, h) * 0.5
		var clamped := Vector2(clampf(p.x, 8, w - 8), clampf(p.y, 8, h - 8))
		node.draw_circle(clamped, 7.0, m[1])
		node.draw_arc(clamped, 7.0, 0, TAU, 20, UITheme.INK, 2.0)
	# Courier arrow.
	var f: Vector3 = _map_player.facing
	var a := atan2(f.x, f.z)
	var c := Vector2(w, h) * 0.5
	var pts := PackedVector2Array([
		c + Vector2(0, -9).rotated(a),
		c + Vector2(6.5, 7).rotated(a),
		c + Vector2(0, 3).rotated(a),
		c + Vector2(-6.5, 7).rotated(a),
	])
	node.draw_colored_polygon(pts, UITheme.TEAL)
	node.draw_polyline(pts + PackedVector2Array([pts[0]]), UITheme.INK, 1.5)


static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
