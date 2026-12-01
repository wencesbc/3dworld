class_name OrbitCamera
extends Camera3D
## Google Earth style camera: orbits a target point on the terrain.
## The node never leaves the origin. `eye` holds the real position.

const MIN_RANGE := 20.0
const MAX_RANGE := 60000000.0
const MAX_TILT := deg_to_rad(85.0)
const MAX_LAT := deg_to_rad(89.9)
const SMOOTHING := 12.0
const CLEARANCE := 5.0                    # minimum height over the ground

var terrain: Terrain

# Goal values set by input.
var target_lat := deg_to_rad(25.0)
var target_lon := deg_to_rad(-10.0)
var target_range := 18000000.0
var heading := 0.0                        # radians, clockwise from north
var tilt := 0.0                           # radians, 0 looks straight down

# Smoothed values used for rendering.
var lat := target_lat
var lon := target_lon
var distance := target_range
var target_height := 0.0                  # ground or water under the target

var eye := PackedFloat64Array([0.0, 0.0, 0.0])
var altitude := 0.0                       # above the datum
var ground_clearance := 0.0               # above the terrain


func _ready() -> void:
	fov = 45.0
	current = true


## Jumps to a view without animation.
func jump_to(lat_deg: float, lon_deg: float, range_m: float, tilt_deg := 0.0, heading_deg := 0.0) -> void:
	target_lat = deg_to_rad(lat_deg)
	target_lon = deg_to_rad(lon_deg)
	target_range = range_m
	tilt = deg_to_rad(tilt_deg)
	heading = deg_to_rad(heading_deg)
	lat = target_lat
	lon = target_lon
	distance = target_range
	snap_to_ground()


func snap_to_ground() -> void:
	target_height = terrain.surface_at(lat, lon, _detail())


func update_camera(delta: float) -> void:
	_keyboard(delta)
	var t := 1.0 - exp(-SMOOTHING * delta)
	lat = lerpf(lat, target_lat, t)
	lon += wrapf(target_lon - lon, -PI, PI) * t
	distance = exp(lerpf(log(distance), log(target_range), t))
	target_height = lerpf(target_height, terrain.surface_at(lat, lon, _detail()), t)

	var up := Terrain.up(lat, lon)
	var north := Terrain.north(lat, lon)
	var forward_ground := north * cos(heading) + Terrain.east(lon) * sin(heading)
	var offset := up * cos(tilt) - forward_ground * sin(tilt)
	var camera_up := forward_ground * cos(tilt) + up * sin(tilt)

	var target := terrain.geodetic_to_ecef(lat, lon, target_height)
	eye = PackedFloat64Array([
		target[0] + offset.x * distance,
		target[1] + offset.y * distance,
		target[2] + offset.z * distance])
	altitude = terrain.altitude(eye)

	# Lift the camera if the terrain rises above it.
	var below := terrain.ecef_to_latlon(eye)
	var ground := terrain.surface_at(below.x, below.y)
	if altitude < ground + CLEARANCE:
		var lift := ground + CLEARANCE - altitude
		var vertical := Terrain.up(below.x, below.y)
		eye = PackedFloat64Array([
			eye[0] + vertical.x * lift,
			eye[1] + vertical.y * lift,
			eye[2] + vertical.z * lift])
		altitude = ground + CLEARANCE
	ground_clearance = altitude - ground

	basis = Basis(camera_up.cross(offset).normalized(), camera_up.normalized(), offset.normalized())

	# Clip planes follow the altitude: near ground to beyond the horizon,
	# including mountains that stick out behind it.
	near = maxf(ground_clearance * 0.1, 0.5)
	var drop := maxf(altitude - terrain.min_height, 0.0)
	var relief := terrain.max_height - terrain.min_height
	var horizon := sqrt(drop * (drop + 2.0 * terrain.a)) + sqrt(2.0 * terrain.a * relief)
	far = maxf(horizon * 1.2, distance * 2.0)


## Terrain detail that matters at the current distance.
func _detail() -> float:
	return maxf(distance * 0.002, Terrain.FINEST)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var step: float = event.factor if event.factor > 0.0 else 1.0
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(pow(0.85, step))
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(pow(1.0 / 0.85, step))
		elif event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
			_zoom(0.35)
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT or (event.button_mask & MOUSE_BUTTON_MASK_LEFT and event.shift_pressed):
			_rotate_view(event.relative)
		elif event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_pan(event.relative)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / event.factor)
	elif event is InputEventPanGesture:
		if event.shift_pressed:
			_rotate_view(event.delta * 8.0)
		else:
			_zoom(exp(event.delta.y * 0.04))


func _keyboard(delta: float) -> void:
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var move := Vector2(
		float(Input.is_physical_key_pressed(KEY_A)) - float(Input.is_physical_key_pressed(KEY_D)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	if move != Vector2.ZERO:
		_pan(move * delta * 600.0)
	var turn := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	heading = wrapf(heading + turn * delta, -PI, PI)
	var zoom := float(Input.is_physical_key_pressed(KEY_X)) - float(Input.is_physical_key_pressed(KEY_Z))
	if zoom != 0.0:
		_zoom(exp(zoom * delta * 2.0))


func _zoom(factor: float) -> void:
	target_range = clampf(target_range * factor, MIN_RANGE, MAX_RANGE)


## Drags the ground under the cursor by `pixels`.
func _pan(pixels: Vector2) -> void:
	var height := get_viewport().get_visible_rect().size.y
	var meters := 2.0 * distance * tan(deg_to_rad(fov) * 0.5) / height
	var angle := pixels * minf(meters / terrain.a, 0.006)
	var move_north := angle.y * cos(heading) + angle.x * sin(heading)
	var move_east := angle.y * sin(heading) - angle.x * cos(heading)
	target_lat = clampf(target_lat + move_north, -MAX_LAT, MAX_LAT)
	target_lon = wrapf(target_lon + move_east / maxf(cos(target_lat), 0.05), -PI, PI)


func _rotate_view(pixels: Vector2) -> void:
	heading = wrapf(heading - pixels.x * 0.005, -PI, PI)
	tilt = clampf(tilt - pixels.y * 0.005, 0.0, MAX_TILT)
