class_name ReliefShadow
## Height maps of the surface around the observer, for the shadows that the
## relief casts. Shaders march towards the star over them (see
## terrain_shadow.gdshaderinc), so the shadows follow the star at once; the
## maps are only rebuilt when the observer moves away.
##
## Two cascades on the tangent plane of their own center: a fine one nearby
## and a coarse one that reaches distant ranges. Published as global shader
## uniforms, shared by the ground, the plants and their shadows.

const CELLS := 256
const MIN_EXTENT := 8000.0                # meters across the near map
const FAR_FACTOR := 8.0                   # far map extent / near map extent
const MAX_CLEARANCE := 400000.0           # higher up, relief shadows are off


class Cascade:
	var name: String                      # global uniform prefix
	var extent := 0.0
	var center := PackedFloat64Array()    # absolute, on the ellipsoid
	var east := Vector3.RIGHT
	var north := Vector3.UP
	var texture: ImageTexture
	var task := -1
	var pending: Dictionary               # data of the running job

	func _init(p_name: String) -> void:
		name = p_name


var _terrain: Terrain
var _near := Cascade.new("relief_near")
var _far := Cascade.new("relief_far")
var _enabled := false


func set_planet(terrain: Terrain) -> void:
	_finish_jobs()
	_terrain = terrain
	for cascade in [_near, _far]:
		cascade.extent = 0.0
		cascade.center = PackedFloat64Array()
	_set_enabled(false)


## `lat`/`lon` (radians) is the point to center on; `clearance` the camera
## height over the ground; `eye` the absolute camera position.
func update(lat: float, lon: float, clearance: float, eye: PackedFloat64Array) -> void:
	if _terrain == null:
		return
	_collect(_near)
	_collect(_far)
	if clearance > MAX_CLEARANCE:
		_set_enabled(false)
		return
	# Powers of two, so that small zooms reuse the maps.
	var extent := MIN_EXTENT * pow(2.0, ceil(log(maxf(clearance * 4.0, MIN_EXTENT) / MIN_EXTENT) / log(2.0)))
	_refresh(_near, extent, lat, lon)
	_refresh(_far, extent * FAR_FACTOR, lat, lon)

	var ready := _near.texture != null and _far.texture != null
	_set_enabled(ready)
	if ready:
		# Camera relative, recomputed every frame in full precision.
		for cascade in [_near, _far]:
			RenderingServer.global_shader_parameter_set(cascade.name + "_origin", Vector3(
				cascade.center[0] - eye[0], cascade.center[1] - eye[1], cascade.center[2] - eye[2]))
		RenderingServer.global_shader_parameter_set("relief_info",
			Vector4(_near.extent, _far.extent, _terrain.a, 1.0))


## Starts rebuilding a cascade when the observer has left its middle.
func _refresh(cascade: Cascade, extent: float, lat: float, lon: float) -> void:
	if cascade.task != -1:
		return
	var center := _terrain.geodetic_to_ecef(lat, lon, 0.0)
	if cascade.extent == extent and not cascade.center.is_empty():
		var dx := center[0] - cascade.center[0]
		var dy := center[1] - cascade.center[1]
		var dz := center[2] - cascade.center[2]
		if sqrt(dx * dx + dy * dy + dz * dz) < extent / 8.0:
			return
	var east := Terrain.east(lon)
	var north := Terrain.north(lat, lon)
	var terrain := _terrain
	var water := terrain.water_level()
	var job := {"extent": extent, "center": center, "east": east, "north": north}
	cascade.pending = job
	cascade.task = WorkerThreadPool.add_task(func():
		job["image"] = terrain.generator.ReliefMap(center[0], center[1], center[2], east, north,
			extent, CELLS, water))


func _collect(cascade: Cascade) -> void:
	if cascade.task == -1 or not WorkerThreadPool.is_task_completed(cascade.task):
		return
	WorkerThreadPool.wait_for_task_completion(cascade.task)
	cascade.task = -1
	var job := cascade.pending
	var image: Image = job["image"]
	if cascade.texture == null:
		cascade.texture = ImageTexture.create_from_image(image)
	else:
		cascade.texture.update(image)
	cascade.extent = job["extent"]
	cascade.center = job["center"]
	cascade.east = job["east"]
	cascade.north = job["north"]
	RenderingServer.global_shader_parameter_set(cascade.name, cascade.texture)
	RenderingServer.global_shader_parameter_set(cascade.name + "_east", cascade.east)
	RenderingServer.global_shader_parameter_set(cascade.name + "_north", cascade.north)


func _set_enabled(value: bool) -> void:
	if value == _enabled:
		return
	_enabled = value
	if not value:
		RenderingServer.global_shader_parameter_set("relief_info", Vector4(1.0, 1.0, 1.0, 0.0))


func _finish_jobs() -> void:
	for cascade in [_near, _far]:
		if cascade.task != -1:
			WorkerThreadPool.wait_for_task_completion(cascade.task)
			cascade.task = -1
