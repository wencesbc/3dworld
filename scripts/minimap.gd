class_name Minimap
extends Control
## Small globe in the corner, north up, centered on the current position, with
## the view direction and a compass.

signal travel_requested(lat: float, lon: float)
signal north_requested

const SIZE := 260.0
const CENTER := Vector2(130, 130)
const RADIUS := 105.0
const COMPASS_CENTER := Vector2(32, 32)
const COMPASS_RADIUS := 28.0

var _lat := 0.0
var _lon := 0.0
var _heading := 0.0                       # radians, clockwise from north
var _footprint := 0.0                     # radius of the area in view, radians
var _globe: ColorRect
var _overlay: Control
var _material := ShaderMaterial.new()


func _init() -> void:
	size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_material.shader = preload("res://shaders/minimap.gdshader")
	_globe = ColorRect.new()
	_globe.position = CENTER - Vector2(RADIUS, RADIUS)
	_globe.size = Vector2(RADIUS, RADIUS) * 2.0
	_globe.material = _material
	_globe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_globe)

	_overlay = Control.new()
	_overlay.size = size
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)


## Takes the height map of a new planet.
func set_planet(terrain: Terrain) -> void:
	var image: Image = terrain.generator.HeightMap(1024, 512)
	_material.set_shader_parameter("height_map", ImageTexture.create_from_image(image))
	Appearance.apply(_material, terrain)


func set_season(strength: float) -> void:
	_material.set_shader_parameter("season", strength)


func show_view(lat: float, lon: float, heading: float, footprint: float, water_level: float) -> void:
	_lat = lat
	_lon = lon
	_heading = heading
	_footprint = footprint
	_material.set_shader_parameter("center", Vector2(lon, lat))
	_material.set_shader_parameter("sea_level", water_level)
	_overlay.queue_redraw()


## Only the globe and the compass catch the mouse, not the corners around them.
func _has_point(point: Vector2) -> bool:
	return point.distance_to(CENTER) <= RADIUS or point.distance_to(COMPASS_CENTER) <= COMPASS_RADIUS


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	accept_event()
	if event.position.distance_to(COMPASS_CENTER) <= COMPASS_RADIUS:
		north_requested.emit()
		return
	var target := position_at(event.position)
	if target != Vector2.INF:
		travel_requested.emit(target.x, target.y)


## Latitude and longitude (radians) under a point of the control, or
## Vector2.INF outside the globe.
func position_at(point: Vector2) -> Vector2:
	var p := (point - CENTER) / RADIUS
	p.y = -p.y
	if p.length_squared() > 1.0:
		return Vector2.INF
	var direction := Terrain.east(_lon) * p.x + Terrain.north(_lat, _lon) * p.y \
		+ Terrain.up(_lat, _lon) * sqrt(1.0 - p.length_squared())
	return Vector2(asin(clampf(direction.y, -1.0, 1.0)), atan2(-direction.z, direction.x))


func _draw_overlay() -> void:
	_overlay.draw_arc(CENTER, RADIUS + 1.0, 0.0, TAU, 96, Color(1, 1, 1, 0.7), 2.0, true)
	var directions := {"N": Vector2.UP, "E": Vector2.RIGHT, "S": Vector2.DOWN, "O": Vector2.LEFT}
	for letter in directions:
		var color := Color(1.0, 0.4, 0.35) if letter == "N" else Color.WHITE
		_letter(CENTER + directions[letter] * (RADIUS + 13.0), letter, 15, color)

	# View direction cone, and the area in view when it is large enough to see.
	var angle := _heading - PI / 2.0
	var cone := PackedVector2Array([CENTER])
	for i in 9:
		cone.append(CENTER + Vector2.from_angle(angle + deg_to_rad(-28.0 + 7.0 * i)) * 34.0)
	_overlay.draw_colored_polygon(cone, Color(1.0, 0.85, 0.2, 0.45))
	var area := sin(minf(_footprint, PI / 2.0)) * RADIUS
	if area > 8.0 and area < RADIUS - 2.0:
		_overlay.draw_arc(CENTER, area, 0.0, TAU, 64, Color(1.0, 0.85, 0.2, 0.9), 1.5, true)
	_overlay.draw_circle(CENTER, 5.5, Color.WHITE, true, -1.0, true)
	_overlay.draw_circle(CENTER, 3.5, Color(0.95, 0.25, 0.2), true, -1.0, true)

	_draw_compass()


## Rotates with the view: the red needle points to the north on screen.
func _draw_compass() -> void:
	var c := COMPASS_CENTER
	_overlay.draw_circle(c, COMPASS_RADIUS, Color(0.05, 0.07, 0.1, 0.85), true, -1.0, true)
	_overlay.draw_arc(c, COMPASS_RADIUS, 0.0, TAU, 48, Color(1, 1, 1, 0.7), 1.5, true)
	var north := Vector2.UP.rotated(-_heading)
	var side := north.orthogonal() * 5.0
	_overlay.draw_colored_polygon(PackedVector2Array([c + north * 14.0, c + side, c - side]), Color(0.95, 0.25, 0.2))
	_overlay.draw_colored_polygon(PackedVector2Array([c - north * 14.0, c - side, c + side]), Color(0.75, 0.78, 0.82))
	_letter(c + north * 21.0, "N", 11, Color.WHITE)


func _letter(at: Vector2, text: String, font_size: int, color: Color) -> void:
	var font := get_theme_default_font()
	var extent := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var origin := at + Vector2(-extent.x * 0.5, font_size * 0.36)
	_overlay.draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color.BLACK)
	_overlay.draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
