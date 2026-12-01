class_name StreetView
extends Camera3D
## First person view standing on the terrain.
## The node never leaves the origin. `eye` holds the real position.

const EYE_HEIGHT := 1.8
const MAX_EYE_HEIGHT := 3000.0
const WALK_SPEED := 5.0                   # m/s
const FAST_FACTOR := 40.0                 # with Shift
const MAX_PITCH := deg_to_rad(89.0)
const MAX_LAT := deg_to_rad(89.9)
const DEFAULT_FOV := 70.0

var planet: Planet

var lat := 0.0
var lon := 0.0
var heading := 0.0                        # radians, clockwise from north
var pitch := 0.0                          # radians, positive looks up
var eye_height := EYE_HEIGHT
var dive := 0.0                           # meters below the swimming position
var swimming := false
var water_depth := 0.0                    # of the eye, positive under water

var eye := PackedFloat64Array([0.0, 0.0, 0.0])
var ground_height := 0.0                  # of the ground or water, above the datum
var ground_clearance := EYE_HEIGHT


## Places the observer at a geodetic position (radians).
func enter(p_lat: float, p_lon: float, p_heading: float) -> void:
	lat = clampf(p_lat, -MAX_LAT, MAX_LAT)
	lon = p_lon
	heading = p_heading
	pitch = 0.0
	eye_height = EYE_HEIGHT
	dive = 0.0
	fov = DEFAULT_FOV


func update_camera(delta: float) -> void:
	_keyboard(delta)

	# Follow the mesh on screen, which may still be coarser than the terrain.
	var terrain := planet.terrain
	var bed := planet.solid_height(lat, lon)
	var water := planet.water_height(lat, lon)
	swimming = water - bed > 1.2 and not terrain.is_frozen(lat, lon)
	var eye_level: float
	if swimming:
		ground_height = water
		dive = clampf(dive, 0.0, maxf(water + 0.4 - (bed + 0.6), 0.0))
		if eye_height > EYE_HEIGHT:
			dive = 0.0
			eye_level = water + eye_height
		else:
			eye_level = water + 0.4 - dive
	else:
		dive = 0.0
		ground_height = maxf(bed, water)
		eye_level = ground_height + eye_height
	water_depth = water - eye_level
	ground_clearance = maxf(eye_level - ground_height, 0.5)
	eye = terrain.geodetic_to_ecef(lat, lon, eye_level)

	var up := Terrain.up(lat, lon)
	var level := Terrain.north(lat, lon) * cos(heading) + Terrain.east(lon) * sin(heading)
	var forward := level * cos(pitch) + up * sin(pitch)
	var camera_up := up * cos(pitch) - level * sin(pitch)
	basis = Basis(forward.cross(camera_up).normalized(), camera_up.normalized(), -forward.normalized())

	near = clampf(eye_height * 0.1, 0.1, 50.0)
	var drop := maxf(eye_level - terrain.min_height, 0.0)
	var relief := terrain.max_height - terrain.min_height
	far = (sqrt(drop * (drop + 2.0 * terrain.a)) + sqrt(2.0 * terrain.a * relief)) * 1.2


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.92)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0 / 0.92)
	elif event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
			_look(event.relative)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / event.factor)
	elif event is InputEventPanGesture:
		_zoom(exp(event.delta.y * 0.02))


## Drags the scenery with the mouse.
func _look(pixels: Vector2) -> void:
	var per_pixel := deg_to_rad(fov) / get_viewport().get_visible_rect().size.y
	heading = wrapf(heading - pixels.x * per_pixel, -PI, PI)
	pitch = clampf(pitch + pixels.y * per_pixel, -MAX_PITCH, MAX_PITCH)


func _zoom(factor: float) -> void:
	fov = clampf(fov * factor, 15.0, 90.0)


func _keyboard(delta: float) -> void:
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var move := Vector2(
		_axis(KEY_D, KEY_A) + _axis(KEY_RIGHT, KEY_LEFT),
		_axis(KEY_W, KEY_S) + _axis(KEY_UP, KEY_DOWN)).limit_length()
	if move != Vector2.ZERO:
		var speed := WALK_SPEED * maxf(eye_height / EYE_HEIGHT, 1.0)
		if Input.is_physical_key_pressed(KEY_SHIFT):
			speed *= FAST_FACTOR
		var step := move * speed * delta / planet.terrain.a
		var north := step.y * cos(heading) - step.x * sin(heading)
		var east := step.y * sin(heading) + step.x * cos(heading)
		lat = clampf(lat + north, -MAX_LAT, MAX_LAT)
		lon = wrapf(lon + east / maxf(cos(lat), 0.01), -PI, PI)
	heading = wrapf(heading + _axis(KEY_E, KEY_Q) * delta * 1.5, -PI, PI)
	var climb := _axis(KEY_X, KEY_Z)
	if climb == 0.0:
		return
	# Over water, going down from the surface dives.
	if swimming and eye_height <= EYE_HEIGHT and (climb < 0.0 or dive > 0.0):
		var pace := 6.0 * (10.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
		dive = maxf(dive - climb * pace * delta, 0.0)
	else:
		eye_height = clampf(eye_height * exp(climb * delta * 2.0), EYE_HEIGHT, MAX_EYE_HEIGHT)


static func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))
