@tool
class_name City
extends Node3D
## Procedural 2.5D city block.
##
## Streets run along Z (even cols) and along X (even rows), spaced `CELL`
## apart. The land between four streets is a block, subdivided into up to 2x2
## building lots. Buildings are flat-colour extruded blocks with darker window
## bands, and each has a full-height collision box.
##
## `generate()` draws a guaranteed pickup -> junction -> dropoff route, keeps
## that route clear of buildings, fills the rest of the grid, then adds
## distant skyline silhouettes.

const CELL := 14.0
const STREET := 5.5
const CURB := 0.25
const ROAD_COLOUR := Color("565762")
const DASH_COLOUR := Color("f2e6bd")
const SIDEWALK_COLOUR := Color("e6e0d0")

const PALETTE_WALLS := [
	Color("b8724f"), Color("c9a469"), Color("8a93a8"), Color("9fb7a8"),
	Color("c98f86"), Color("a58dbb"), Color("d0b98a"), Color("7f8fa6"),
	Color("bb7f74"), Color("93a7c4"), Color("c2ad86"), Color("8fa08c"),
]
const PALETTE_ROOFS := [
	Color("6f4f3f"), Color("7d6a52"), Color("5c6470"), Color("6e7d74"),
	Color("7b5e73"), Color("6f6047"), Color("5f6b7a"),
]

@export var north_south_roads: int = 7
@export var east_west_roads: int = 6
@export var road_length: float = 132.0
@export var building_cap: int = 96

## Pickup and dropoff, in world units aligned to street crossings.
## Pickup and dropoff sit just off the streets bounding the clear delivery-loop
## cells (0,0)-(2,0) and (3,1). Derived from the grid below so they move with it.
var pickup_spot := Vector2.ZERO
var dropoff_spot := Vector2.ZERO

var _built := false
## Registry consumed by the camera rig (silhouettes) and traffic.
var buildings: Array[Dictionary] = []


func _ready() -> void:
	if not _built and not Engine.is_editor_hint():
		generate()


func generate(seed_value: int = 11) -> void:
	if _built:
		return
	_built = true
	buildings.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	# Roads end just outside the last cross street, so the grid reads as a
	# coherent block of city rather than ribbons trailing into empty grass.
	var span_x := CELL * (north_south_roads - 1) + CELL + STREET
	var span_z := CELL * (east_west_roads - 1) + CELL + STREET
	# Every street line is placed relative to the map's west/north edge, so the
	# generated city and `bounds()` describe the same rectangle. They used to
	# disagree: `_streets` counted down from 0 while `bounds()` claimed to be
	# centred on the origin, so the playfield slab sat 56 units right and
	# 49 units south of the streets it was meant to underline.
	var west := -bounds_half().x
	var north := -bounds_half().y
	var mid_x := west + span_x * 0.5
	var mid_z := north + span_z * 0.5
	for i in north_south_roads:
		_road(Vector3(west + CELL * i, 0, mid_z), Vector3(0, 0, 1), span_z, STREET)
	for i in east_west_roads:
		_road(Vector3(mid_x, 0, north + CELL * i), Vector3(1, 0, 0), span_x, STREET)

	# Keep the delivery loop (south -> west -> east) clear of buildings.
	var park := Vector2i(4, 4)
	var clear_a := Vector2i(0, 0)
	var clear_b := Vector2i(1, 0)
	var clear_c := Vector2i(2, 0)
	var clear_d := Vector2i(3, 1)
	var built := 0
	for r in east_west_roads - 1:
		for c in north_south_roads - 1:
			var cell := Vector2i(c, r)
			if cell == clear_a or cell == clear_b or cell == clear_c or cell == clear_d:
				continue
			if cell == park:
				_park(_cell_centre(c, r), rng)
				continue
			if built >= building_cap:
				continue
			build_block(_cell_centre(c, r), rng)
			built += 1

	# Both plazas sit on the street immediately south of the clear delivery
	# cells (0,0)-(2,0), so they are inside the grid rather than on the boundary
	# hedge: the north edge of the map is a wall, and a pickup against it cannot
	# be reached from the far side.
	var half := bounds_half()
	pickup_spot = Vector2(-half.x + CELL * 0.5, -half.y + CELL)
	dropoff_spot = Vector2(-half.x + CELL * 2.5, -half.y + CELL)
	_plaza(Vector3(pickup_spot.x, 0, pickup_spot.y))
	_plaza(Vector3(dropoff_spot.x, 0, dropoff_spot.y))
	_ground()
	_boundary(rng)
	_skyline(rng)
	_park_colliders()
	_marker("P", pickup_spot, UITheme.TEAL)
	_marker("D", dropoff_spot, UITheme.TERRACOTTA)


# --- layout ------------------------------------------------------------------

func _streets(n: int) -> Array[float]:
	var out: Array[float] = []
	for i in n:
		out.append(-CELL * float(i))
	return out


func _cell_centre(c: int, r: int) -> Vector3:
	var half := bounds_half()
	return Vector3(-half.x + CELL * (c + 0.5), 0.0, -half.y + CELL * (r + 0.5))


## Half the map's footprint, in world units. One definition, used by the layout
## and by bounds() so they cannot drift apart.
func bounds_half() -> Vector2:
	var half_x := CELL * (north_south_roads - 1) * 0.5 + CELL * 0.5 + STREET * 0.5
	var half_z := CELL * (east_west_roads - 1) * 0.5 + CELL * 0.5 + STREET * 0.5
	return Vector2(half_x, half_z)


# --- geometry ----------------------------------------------------------------

func _road(centre: Vector3, along: Vector3, length: float, width: float) -> void:
	var size := Vector3(width, 0.08, length) if along.z > 0.5 else Vector3(length, 0.08, width)
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = Palette.mat(ROAD_COLOUR, 0.95)
	mi.position = centre + Vector3(0, 0.02, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	var dash_count := int(length / 9.0)
	for i in dash_count:
		var off := -length * 0.5 + 4.5 + i * 9.0
		var d := MeshInstance3D.new()
		var db := BoxMesh.new()
		db.size = Vector3(0.26, 0.02, 1.7) if along.z > 0.5 else Vector3(1.7, 0.02, 0.26)
		d.mesh = db
		d.material_override = Palette.flat(DASH_COLOUR)
		d.position = centre + along * off + Vector3(0, 0.07, 0)
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(d)


func _plaza(centre: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(CELL - STREET, CURB, CELL - STREET)
	mi.mesh = box
	mi.material_override = Palette.mat(SIDEWALK_COLOUR, 0.95)
	mi.position = centre + Vector3(0, CURB * 0.5, 0)
	add_child(mi)


func build_block(centre: Vector3, rng: RandomNumberGenerator) -> void:
	var roll := rng.randf()
	var nx := 1
	var nz := 1
	if roll > 0.45:
		nx = 2
	if roll > 0.62:
		nz = 2
	if roll > 0.9:
		nz = 1
	var lot_w := (CELL - STREET) / float(nx)
	var lot_d := (CELL - STREET) / float(nz)
	for ix in nx:
		for iz in nz:
			var off := Vector3(
				(lot_w * 0.5) + ix * lot_w - (CELL - STREET) * 0.5,
				0.0,
				(lot_d * 0.5) + iz * lot_d - (CELL - STREET) * 0.5
			)
			var w := lot_w * rng.randf_range(0.9, 1.0)
			var d := lot_d * rng.randf_range(0.9, 1.0)
			_building(centre + off, w, d, _pick_height(rng), rng)


func _pick_height(rng: RandomNumberGenerator) -> float:
	var t := rng.randf()
	if t < 0.34:
		return rng.randf_range(3.0, 5.0)
	if t < 0.66:
		return rng.randf_range(5.0, 8.0)
	if t < 0.88:
		return rng.randf_range(8.0, 13.0)
	return rng.randf_range(13.0, 22.0)


func _building(base: Vector3, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	var wall := Palette.pick(PALETTE_WALLS, rng)
	var roof := Palette.pick(PALETTE_ROOFS, rng)
	var bw := w - 0.8
	var bd := d - 0.8

	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(bw, h, bd)
	body.mesh = box
	body.material_override = Palette.mat(wall, 0.92)
	body.position = base + Vector3(0, h * 0.5, 0)
	add_child(body)

	# Window bands on the two sides the camera can see.
	var band_mat := Palette.flat(roof.darkened(0.18))
	var floors := int((h - 1.8) / 2.4)
	for f in maxi(floors, 0):
		var y := 1.6 + f * 2.4
		if y + 0.5 > h - 0.3:
			break
		_band(body.position, bw, bd, y, band_mat)

	# Roof cap + water tank.
	var cap := MeshInstance3D.new()
	var cap_box := BoxMesh.new()
	cap_box.size = Vector3(bw + 0.2, 0.45, bd + 0.2)
	cap.mesh = cap_box
	cap.material_override = Palette.mat(roof, 0.9)
	cap.position = base + Vector3(0, h + 0.2, 0)
	add_child(cap)

	if h > 10.0 and rng.randf() < 0.7:
		var tank := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 1.2
		cyl.bottom_radius = 1.2
		cyl.height = 2.2
		tank.mesh = cyl
		tank.material_override = Palette.mat(roof.lightened(0.12), 0.85)
		tank.position = base + Vector3(bw * 0.2, h + 1.4, -bd * 0.15)
		add_child(tank)

	buildings.append({
		"mesh": body,
		"w": bw,
		"d": bd,
		"x": base.x,
		"z": base.z,
		"h": h,
		"y0": base.y,
		"wall": wall,
		"roof": roof,
	})

	var collider := StaticBody3D.new()
	collider.name = "Building"
	collider.position = base + Vector3(0, h * 0.5, 0)
	var shape := CollisionShape3D.new()
	var cb := BoxShape3D.new()
	cb.size = Vector3(bw + 0.2, h, bd + 0.2)
	shape.shape = cb
	collider.add_child(shape)
	add_child(collider)


func _band(centre: Vector3, w: float, d: float, y: float, mat: Material) -> void:
	var south := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(w * 0.8, 0.5, 0.06)
	south.mesh = sb
	south.material_override = mat
	south.position = Vector3(centre.x, y, centre.z + d * 0.5 + 0.03)
	south.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(south)

	var west := MeshInstance3D.new()
	var wb := BoxMesh.new()
	wb.size = Vector3(0.06, 0.5, d * 0.8)
	west.mesh = wb
	west.material_override = mat
	west.position = Vector3(centre.x - w * 0.5 - 0.03, y, centre.z)
	west.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(west)


func _skyline(rng: RandomNumberGenerator) -> void:
	for i in 30:
		var side := rng.randi_range(0, 3)
		var t := rng.randf_range(-1.0, 1.0)
		var dist := rng.randf_range(115.0, 170.0)
		var pos := Vector3.ZERO
		match side:
			0:
				pos = Vector3(t * dist, 0, -dist)
			1:
				pos = Vector3(dist, 0, t * dist)
			2:
				pos = Vector3(-dist, 0, t * dist)
			_:
				pos = Vector3(t * dist, 0, dist)
		var h := rng.randf_range(18.0, 64.0)
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(rng.randf_range(8, 22), h, rng.randf_range(8, 22))
		mi.mesh = b
		mi.material_override = Palette.flat(Color("c3c8d2").lerp(UITheme.PAPER, 0.35))
		mi.position = pos + Vector3(0, h * 0.5, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _marker(label: String, world_pos: Vector2, colour: Color) -> void:
	var ring := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 2.3
	c.bottom_radius = 2.3
	c.height = 0.06
	ring.mesh = c
	ring.material_override = Palette.flat(colour.lightened(0.1))
	ring.position = Vector3(world_pos.x, 0.1, world_pos.y)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)

	var lbl := Label3D.new()
	lbl.text = label
	lbl.font = UITheme.BOLD_FONT
	lbl.font_size = 128
	lbl.pixel_size = 0.01
	lbl.modulate = colour.darkened(0.3)
	lbl.position = Vector3(world_pos.x, 1.6, world_pos.y)
	lbl.rotation_degrees = Vector3(-52, 0, 0)
	add_child(lbl)


## Playable extent in XZ (world units): from the east/north edge streets to
## a half cell past the last south/west street.
## The playable rectangle: the road grid plus half a cell of kerb, centred on
## the grid so the camera framing is symmetric.
func bounds() -> Rect2:
	var half := bounds_half()
	return Rect2(-half, half * 2.0)


## A low hedge ring marks the edge of the delivered area, with full-height
## invisible colliders so the courier can't slip out of the city.
## Two slabs under everything. The big one stops the camera ever seeing past
## the horizon into the sky (which made the city read as a rectangle floating in
## space); the smaller, slightly raised one is the visible playfield, so what you
## see *is* the area you can drive in.
func _ground() -> void:
	var b := bounds()
	# The playfield is the city itself, inset so the hedge ring reads as its
	# edge. It must be the city's own rectangle: making it square (the obvious
	# thing, since a BoxMesh takes one span) drew a wide slab of grass off to one
	# side of the streets, which is what put "the square" in the wrong place.
	var inner := b.grow(-1.5)
	_slab("Playfield", Vector2(inner.size.x, inner.size.y), 0.0,
			Color("8fae83"), Vector2(inner.get_center().x, inner.get_center().y))
	# A much larger slab catches everything the camera can see past the city, so
	# the world never ends in sky. It sits just below the playfield.
	_slab("Ground", Vector2(b.size.x, b.size.y) * 8.0 + Vector2(600, 600), -0.07,
			Color("7f9c74"), Vector2(b.get_center().x, b.get_center().y))


## A flat slab of ground covering exactly `span`, centred on `at`.
func _slab(slab_name: String, span: Vector2, y: float, colour: Color, at := Vector2.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.name = slab_name
	var box := BoxMesh.new()
	box.size = Vector3(span.x, 0.1, span.y)
	mi.mesh = box
	mi.material_override = Palette.mat(colour, 0.95)
	mi.position = Vector3(at.x, y, at.y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _boundary(rng: RandomNumberGenerator) -> void:
	var b := bounds()
	var hedge := Color("5f7a5a")
	var th := 1.2
	var segments := [
		[Vector3(b.position.x + b.size.x * 0.5, 0, b.position.y), Vector3(b.size.x + th, th, th)],
		[Vector3(b.position.x + b.size.x * 0.5, 0, b.end.y), Vector3(b.size.x + th, th, th)],
		[Vector3(b.position.x, 0, b.position.y + b.size.y * 0.5), Vector3(th, th, b.size.y + th)],
		[Vector3(b.end.x, 0, b.position.y + b.size.y * 0.5), Vector3(th, th, b.size.y + th)],
	]
	for seg in segments:
		var centre: Vector3 = seg[0]
		var size: Vector3 = seg[1]
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(size.x, 1.6, size.z)
		mi.mesh = box
		mi.material_override = Palette.mat(hedge, 0.95)
		mi.position = centre + Vector3(0, 0.8, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
		var body := StaticBody3D.new()
		body.name = "Boundary"
		body.position = centre + Vector3(0, 3.0, 0)
		var shape := CollisionShape3D.new()
		var cb := BoxShape3D.new()
		cb.size = Vector3(size.x, 6.0, size.z)
		shape.shape = cb
		body.add_child(shape)
		add_child(body)


func _park(centre: Vector3, rng: RandomNumberGenerator) -> void:
	var ground := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(CELL - STREET, 0.12, CELL - STREET)
	ground.mesh = gb
	ground.material_override = Palette.mat(Color("8fae83"), 0.95)
	ground.position = centre + Vector3(0, 0.06, 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	for i in 5:
		var tree := MeshInstance3D.new()
		var trunk := CylinderMesh.new()
		trunk.top_radius = 0.22
		trunk.bottom_radius = 0.3
		trunk.height = 2.2
		tree.mesh = trunk
		tree.material_override = Palette.mat(Color("6b5340"), 0.9)
		var p := centre + Vector3(rng.randf_range(-3.4, 3.4), 1.1, rng.randf_range(-3.4, 3.4))
		tree.position = p
		add_child(tree)
		var crown := MeshInstance3D.new()
		var cr := SphereMesh.new()
		cr.radius = rng.randf_range(1.2, 2.0)
		cr.height = cr.radius * 2.0
		crown.mesh = cr
		crown.material_override = Palette.mat(Color("6f9a68"), 0.9)
		crown.position = p + Vector3(0, 1.7, 0)
		crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(crown)
	var collider := StaticBody3D.new()
	collider.name = "Park"
	collider.position = centre + Vector3(0, 4.0, 0)
	var shape := CollisionShape3D.new()
	var cb := BoxShape3D.new()
	cb.size = Vector3(CELL - STREET, 8.0, CELL - STREET)
	shape.shape = cb
	collider.add_child(shape)
	add_child(collider)


func _park_colliders() -> void:
	## Leave as-is; colliders are added next to their meshes.
	pass


## Snaps a world position onto the nearest street centre line.
func street_point(p: Vector3) -> Vector3:
	var half := bounds_half()
	var x := p.x
	var z := p.z
	# Streets sit on CELL-wide steps from the map's west/north edge.
	var near_x := -half.x + roundf((x + half.x) / CELL) * CELL
	var near_z := -half.y + roundf((z + half.y) / CELL) * CELL
	if absf(x - near_x) <= absf(z - near_z):
		x = near_x
	else:
		z = near_z
	return Vector3(x, 0.0, z)
