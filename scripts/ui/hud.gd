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
var _money_tween: Tween
var _map_left := 0.0
var _active_target := Vector2.ZERO
var _fade := 1.0
var _left: VBoxContainer
var _right: VBoxContainer
## Display scaling for the HUD's own text boxes. NOTE: this is derived from
## DisplayServer.window_get_size(), which reports *device* pixels on the web, so
## it is NOT canvas-units-per-CSS-pixel and must never be used for edge insets -
## a "28 unit" margin came out as 10.7 CSS px, which is why the corner text was
## being eaten by the phone's rounded corner.
var _unit := 1.0
var _header_bg: ColorRect

const HINTS_DESKTOP := "WASD move   ·   Shift boost / Space brake   ·   Tab change ride   ·   wheel zoom   ·   Esc pause"
const HINTS_TOUCH := "Stick to drive   ·   BOOST to accelerate / BRAKE to stop   ·   Ride switches wheels"

const MAP_SIZE := 196.0
## Pad footprint, reported by the touch layer so the HUD never guesses wrong
## about how much of the corner the thumbs own.
var pad_height := 204.0
## Unusable band at the bottom of the display (home indicator, browser
## toolbar), in canvas units. Set by the game once the window exists.
var safe_bottom := 0.0
## Minimum distance every HUD element keeps from a screen edge, as a share of
## the short screen side. A share is unit-agnostic: 0.051 of the short side is
## 20 CSS px on a 393-pt-wide phone and also 20 CSS px in landscape, whereas a
## fixed canvas-unit margin was 10.7 and a fixed CSS conversion was wrong on
## every device with a different DPR. Phones round 16-20 px off each corner,
## and a notch/dynamic area needs clearance too.
const EDGE_SHARE := 0.051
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
	_header_bg = ColorRect.new()
	_header_bg.color = Color(UITheme.PAPER, 0.92)
	_header_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_header_bg)

	# Money, top left.
	var tl := VBoxContainer.new()
	_left = tl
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
	_right = tr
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
	dest_label.add_theme_stylebox_override("normal", UITheme._box(UITheme.PAPER, UITheme.PAPER_DARK, 1, 8))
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
	toasts.minimum_size_changed.connect(_toast_layout_changed)
	root.add_child(toasts)
	get_viewport().size_changed.connect(_layout_readable_hud)
	_layout_readable_hud()


func _label(text: String, size: int, colour: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	return l


# --- updates -----------------------------------------------------------------

func set_money(amount: int) -> void:
	var text := "$" + _commas(amount)
	if money_label.text == text:
		return
	money_label.text = text
	if _money_tween != null:
		_money_tween.kill()
	if bool(GameState.settings.get("reduce_motion", false)):
		money_label.scale = Vector2.ONE
		return
	money_label.pivot_offset = money_label.size * 0.5
	_money_tween = create_tween()
	money_label.scale = Vector2(1.12, 1.12)
	_money_tween.tween_property(money_label, "scale", Vector2.ONE, 0.2)


func set_deliveries(n: int) -> void:
	delivery_label.text = "%d deliver%s" % [n, "y" if n == 1 else "ies"]


func set_tier(name: String) -> void:
	tier_label.text = name


## The touch layer calls this with its real on-screen footprint, so the HUD can
## lift its bottom line and minimap clear of pads that scale with the screen.
## The bottom band the display keeps for itself, in canvas units.
func set_safe_bottom(units: float) -> void:
	safe_bottom = maxf(0.0, units)
	_layout_readable_hud()


func set_pad_footprint(height: float) -> void:
	pad_height = height
	if _touch_mode:
		_layout_readable_hud()


## Touch devices get no keyboard hint, and the bottom text has to lift clear of
## the on-screen pads. Everything is anchor/offset driven so this holds at any
## aspect ratio.
func set_touch_mode(on: bool) -> void:
	_touch_mode = on
	hints.text = HINTS_TOUCH if on else HINTS_DESKTOP
	_layout_readable_hud()
	hints.visible = not on and get_viewport().get_visible_rect().size.x > get_viewport().get_visible_rect().size.y
	_layout_bottom_text(on)
	_place_map(on)


func is_touch_mode() -> bool:
	return _touch_mode


## Bottom text sits above the pads when they are on. The pad footprint is
## PAD_ROW (204px) + 26px margin, so 250px of clearance covers it.
## The objective is the line the player has to read while driving, so it lives
## at the top of the screen under the header in every orientation - not in the
## bottom-centre strip where it was competing with the pads for the same space.
## Hints stay at the bottom (desktop only).
func _layout_bottom_text(touch: bool) -> void:
	var vis := get_viewport().get_visible_rect().size
	var vis_short := minf(vis.x, vis.y)
	var lift := (pad_height + 36.0 * _unit) if touch else 24.0 * _unit
	var hint_w := minf((680.0 if touch else 840.0) * _unit,
			maxf(vis.x - vis_short * 0.10, 320.0))
	_anchor_bottom_centre(hints, hint_w, lift, 19.0 * _unit)

	# Objective: centred, full width minus the corner insets, directly under
	# the header band.
	var inset := _edge_units()
	var obj_w := minf(vis_short * 1.45, maxf(vis.x - inset * 2.0, 240.0))
	var band := 104.0 if vis.x >= vis.y else (250.0 if clock_box.visible else 180.0)
	var obj_y := band * _unit + _header_gap()
	if toasts != null and toasts.get_child_count() > 0:
		obj_y = maxf(obj_y, toasts.position.y + toasts.get_combined_minimum_size().y * _unit + 8.0 * _unit)
	dest_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	dest_label.position = Vector2((vis.x - obj_w) * 0.5, obj_y)
	dest_label.size = Vector2(obj_w, vis_short * 0.12)


## Air between the header band and the first line under it.
func _header_gap() -> float:
	return get_viewport().get_visible_rect().size.y * 0.012


## The corner inset in canvas units, derived from the short screen side so it
## holds at any DPR or aspect ratio.
func _edge_units() -> float:
	var vis := get_viewport().get_visible_rect().size
	return minf(vis.x, vis.y) * EDGE_SHARE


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
	# Keep the map off the rounded corner and the bottom inset.
	var margin := _edge_units() + (safe_bottom if not touch else 0.0)
	var map_size := minf(156.0 * _unit, get_viewport().get_visible_rect().size.x * 0.28)
	map.custom_minimum_size = Vector2.ONE * map_size
	map.size = Vector2.ONE * map_size
	var vis := get_viewport().get_visible_rect().size
	if touch and vis.x > vis.y * 1.75:
		# On short landscape screens, place the map explicitly below the objective
		# and above the two pedals, rather than lifting it into the header.
		map_size = minf(map_size, vis.y * 0.20)
		map.custom_minimum_size = Vector2.ONE * map_size
		map.size = Vector2.ONE * map_size
		map.set_anchors_preset(Control.PRESET_TOP_LEFT)
		map.position = Vector2(vis.x - map_size - margin, dest_label.position.y + dest_label.size.y + 10.0 * _unit)
		return
	var top := -map_size - margin
	if touch:
		# Clear the pads and the bottom inset (home indicator / browser bar).
		top = -map_size - margin - pad_height - 26.0 * _unit - safe_bottom
	map.anchor_left = 1.0
	map.anchor_right = 1.0
	map.anchor_top = 1.0
	map.anchor_bottom = 1.0
	map.offset_left = -map_size - margin
	map.offset_right = -margin
	map.offset_top = top
	map.offset_bottom = top + map_size


func show_clock(on: bool) -> void:
	clock_box.visible = on
	_layout_readable_hud()


func set_clock(text: String, fraction: float) -> void:
	clock_label.text = text
	clock_label.modulate = Color.WHITE.lerp(Color("d95f4b"), 1.0 - clampf(fraction * 2.2, 0.0, 1.0))


func set_objective(text: String) -> void:
	if dest_label.text != text:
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
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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


func _process(delta: float) -> void:
	_map_left -= delta
	if map != null and _map_left <= 0.0:
		_map_left = 0.1
		map.queue_redraw()


func _draw_minimap(node: Control) -> void:
	if _map_city == null or _map_player == null:
		return
	var w := node.size.x
	var h := node.size.y
	var span := maxf(_map_city.bounds().size.x, _map_city.bounds().size.y) * 1.15
	var sc := w / span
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
	# Route guidance connects the courier and active stop; ground rides follow streets.
	var centre := Vector2(w, h) * 0.5
	var dest := ((_active_target - eye) * sc + centre).clamp(Vector2.ONE * 5.0, Vector2(w, h) - Vector2.ONE * 5.0)
	if _map_player.tier == 3:
		node.draw_line(centre, dest.clamp(Vector2.ONE * 4.0, Vector2(w, h) - Vector2.ONE * 4.0), UITheme.GOLD, 3.0)
	else:
		var turn := Vector2(dest.x, centre.y)
		node.draw_polyline(PackedVector2Array([centre, turn, dest]), UITheme.GOLD, 3.0)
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


func _layout_readable_hud() -> void:
	var canvas := get_viewport().get_visible_rect().size
	var window := DisplayServer.window_get_size()
	var physical_width := maxf(1.0, float(window.x))
	var density := Controls.touch_density if _touch_mode else 1.0
	var logical_width := physical_width / density
	_unit = 1.0 if DisplayServer.get_name() == "headless" else canvas.x / logical_width * clampf(logical_width / 1000.0, 0.85, 1.15)
	_header_bg.size = Vector2(canvas.x, (250.0 if clock_box.visible else 180.0) * _unit if canvas.x < canvas.y else 104.0 * _unit)
	_left.scale = Vector2.ONE * _unit
	var edge := _edge_units()
	_left.position = Vector2(edge, edge)
	_right.scale = Vector2.ONE * _unit
	# Right-align the ride box against the same inset as the left one. Its own
	# measured width is used, so a longer ride name cannot push it off-screen.
	var ride_w := _right.size.x * _unit
	_right.position = Vector2(canvas.x - ride_w - edge, edge)
	_right.get_child(0).visible = not (_touch_mode and canvas.x < canvas.y)
	if _touch_mode:
		var pixel := 1.0 if DisplayServer.get_name() == "headless" else canvas.x / physical_width * density
		if canvas.x < canvas.y:
			_right.position.y = edge + 62.0 * pixel
		else:
			_right.position.x -= 116.0 * pixel

	clock_box.scale = Vector2.ONE * _unit
	# Portrait stacks the clock under the money row; landscape has room beside it.
	var clock_y := edge + canvas.y * 0.085 if canvas.x < canvas.y else edge
	clock_box.position = Vector2(canvas.x * 0.5 - 120 * _unit, clock_y)
	dest_label.add_theme_font_size_override("font_size", int(22 * _unit))
	hints.add_theme_font_size_override("font_size", int(15 * _unit))
	dest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# An opaque text backing stays legible over the moving streets.
	dest_label.add_theme_color_override("font_shadow_color", UITheme.PAPER)
	dest_label.add_theme_constant_override("shadow_outline_size", 6)
	hints.visible = not _touch_mode and canvas.x > canvas.y
	toasts.scale = Vector2.ONE * _unit
	var toast_width := minf(600.0, canvas.x / _unit - 40)
	toasts.custom_minimum_size.x = toast_width
	toasts.size.x = toast_width
	# Toasts sit in the header, not below it. At 200 the first line landed 5 CSS
	# px past the 180-tall header on a phone, so a toast floated over the game
	# view and read as a second objective line.
	var header_h := 104.0 if canvas.x >= canvas.y else (250.0 if clock_box.visible else 180.0)
	var toast_y := (header_h - 44.0) if canvas.x < canvas.y else (header_h - 30.0)
	toasts.position = Vector2(canvas.x * 0.5 - toast_width * _unit * 0.5, toast_y * _unit)
	_layout_bottom_text(_touch_mode)
	_place_map(_touch_mode)


func set_target(point: Vector2) -> void:
	_active_target = point
	if map != null:
		map.queue_redraw()

func set_device_hint(device: String) -> void:
	if _touch_mode:
		return
	if device == "gamepad":
		hints.text = "Stick move · %s turbo · %s ride · shoulders zoom · Start pause" % [Controls.binding_label("turbo", "gamepad"), Controls.binding_label("cycle_ride", "gamepad")]
	else:
		hints.text = "%s move · %s turbo · %s ride · Esc pause" % [Controls.binding_label("move_up", "keyboard"), Controls.binding_label("turbo", "keyboard"), Controls.binding_label("cycle_ride", "keyboard")]


func _toast_layout_changed() -> void:
	if dest_label != null and hints != null:
		_layout_bottom_text(_touch_mode)
		if map != null:
			_place_map(_touch_mode)
