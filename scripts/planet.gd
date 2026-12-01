class_name Planet
extends Node3D
## Quadtree level of detail with camera-relative placement. Meshes are
## generated on the worker thread pool.

const MIN_LEVEL := 2                      # keeps coastlines smooth from space
const MAX_LEVEL := 18                     # ~1 m between vertices
const SEA_MAX_LEVEL := 11                 # enough for open water, which is flat
const SEA_RANGE := 3000.0                 # adjustment around the seed sea level
const SPLIT_FACTOR := 1.7                 # split when closer than size * factor
const UPLOADS_PER_FRAME := 32
const UNUSED_FRAMES := 240                # frames before a subtree is freed


class Job:
	var chunk: PlanetChunk
	var terrain: Terrain
	var data: Dictionary
	var task: int

	func run() -> void:
		data = chunk.generate(terrain)


var terrain: Terrain
var material: ShaderMaterial
var visible_count := 0
var max_visible_level := 0
var pending_count := 0
var underwater := false                   # the camera is below the sea

var _roots: Array[PlanetChunk] = []
var _shown: Array[PlanetChunk] = []
var _requests: Array = []                 # [distance, chunk]
var _jobs: Array[Job] = []
# Jobs are collected once per frame, so queue several per core.
var _max_jobs := maxi(OS.get_processor_count() - 2, 1) * 3
var _frame := 0


func _init() -> void:
	material = ShaderMaterial.new()
	material.shader = preload("res://shaders/earth.gdshader")


## Replaces the whole planet.
func generate(p_terrain: Terrain) -> void:
	_clear()
	terrain = p_terrain
	Appearance.apply(material, terrain)
	for face in 6:
		_roots.append(PlanetChunk.new(terrain, face, 0, -1.0, -1.0))
	var jobs: Array[Job] = []
	for root in _roots:
		jobs.append(_start(root))
	# The coarsest level is needed before the first frame.
	for job in jobs:
		_finish(job)


## Height of the ground or water as currently drawn, under a geodetic position
## (radians).
func ground_height(lat: float, lon: float) -> float:
	return maxf(water_height(lat, lon), solid_height(lat, lon))


## Height of the ground as currently drawn, even under water.
func solid_height(lat: float, lon: float) -> float:
	var found := _drawn_chunk(lat, lon)
	return found[0].mesh_height(found[1], found[2], found[0].heights)


## Surface of the sea, river or lake here; the ground itself where dry.
func water_height(lat: float, lon: float) -> float:
	if not terrain.water_enabled:
		return terrain.water_level()
	var found := _drawn_chunk(lat, lon)
	return maxf(found[0].mesh_height(found[1], found[2], found[0].tops), terrain.water_level())


## [chunk, u, v] of the finest chunk on screen under a geodetic position.
func _drawn_chunk(lat: float, lon: float) -> Array:
	var p := terrain.geodetic_to_ecef(lat, lon, 0.0)
	var x := p[0] / terrain.a
	var y := p[1] / terrain.b
	var z := p[2] / terrain.a
	var length := sqrt(x * x + y * y + z * z)
	var where := PlanetChunk.locate(x / length, y / length, z / length)
	var u: float = where[1]
	var v: float = where[2]
	var chunk := _roots[where[0]]
	while not chunk.instance.visible and _children_ready(chunk):
		var half := chunk.span * 0.5
		var i := 1 if u >= chunk.u0 + half else 0
		var j := 1 if v >= chunk.v0 + half else 0
		chunk = chunk.children[j * 2 + i]
	return [chunk, u, v]


func _children_ready(chunk: PlanetChunk) -> bool:
	if chunk.children.is_empty():
		return false
	for child in chunk.children:
		if child.instance == null:
			return false
	return true


## `eye` is the absolute camera position. The camera itself stays at the origin.
## Chunks in the `forward` direction are generated first.
func update_view(eye: PackedFloat64Array, forward: Vector3) -> void:
	_frame += 1
	_collect()
	for chunk in _shown:
		chunk.instance.visible = false
	_shown.clear()
	_requests.clear()
	max_visible_level = 0

	# Camera in the space where the ellipsoid is a unit sphere. Nothing is
	# lower than the occluder sphere, so it gives a safe horizon.
	var scaled := Vector3(eye[0] / terrain.a, eye[1] / terrain.b, eye[2] / terrain.a)
	var lowest := terrain.min_height if underwater else maxf(terrain.min_height, terrain.water_level() - 300.0)
	var occluder := 1.0 + lowest / terrain.a
	var horizon := acos(clampf(occluder / scaled.length(), -1.0, 1.0))
	var view_dir := scaled.normalized()

	for root in _roots:
		_select(root, eye, view_dir, horizon, occluder)

	for chunk in _shown:
		chunk.instance.position = Vector3(
			chunk.center[0] - eye[0],
			chunk.center[1] - eye[1],
			chunk.center[2] - eye[2])
		chunk.instance.visible = true
		max_visible_level = maxi(max_visible_level, chunk.level)
	visible_count = _shown.size()
	material.set_shader_parameter("planet_center", Vector3(-eye[0], -eye[1], -eye[2]))
	material.set_shader_parameter("sea_level", terrain.water_level())

	_dispatch(eye, forward)
	if _frame % 60 == 0:
		for root in _roots:
			_prune(root)


## Appends the chunks to draw. The caller guarantees `chunk` has a mesh.
func _select(chunk: PlanetChunk, eye: PackedFloat64Array, view_dir: Vector3, horizon: float, occluder: float) -> void:
	chunk.last_used = _frame
	var top := maxf(chunk.max_height, terrain.water_level())
	var peak := acos(clampf(occluder / maxf(1.0 + top / terrain.a, occluder), -1.0, 1.0))
	if view_dir.angle_to(chunk.direction) > horizon + peak + chunk.angular_radius + 0.002:
		return                            # below the horizon

	var near := chunk.level < MIN_LEVEL or _distance(chunk, eye) < chunk.size * SPLIT_FACTOR
	var submerged := not underwater and chunk.max_height < terrain.water_level() - 100.0
	if chunk.level < (SEA_MAX_LEVEL if submerged else MAX_LEVEL) and near:
		if chunk.children.is_empty():
			_split(chunk)
		var ready := true
		for child in chunk.children:
			child.last_used = _frame
			if child.instance == null:
				ready = false
				if not child.building:
					_requests.append([0.0, child])
		# Keep drawing the parent until all four children exist.
		if ready:
			for child in chunk.children:
				_select(child, eye, view_dir, horizon, occluder)
			return
	_shown.append(chunk)


func _split(chunk: PlanetChunk) -> void:
	var half := chunk.span * 0.5
	for j in 2:
		for i in 2:
			var child := PlanetChunk.new(terrain, chunk.face, chunk.level + 1, chunk.u0 + half * i, chunk.v0 + half * j)
			child.max_height = chunk.max_height
			child.center_height = chunk.center_height
			chunk.children.append(child)


## Distance to the visible surface of a chunk: the sea, if it is submerged.
func _distance(chunk: PlanetChunk, eye: PackedFloat64Array) -> float:
	var rise := 0.0 if underwater else maxf(terrain.water_level() - chunk.center_height, 0.0)
	var dx := chunk.center[0] + chunk.direction.x * rise - eye[0]
	var dy := chunk.center[1] + chunk.direction.y * rise - eye[1]
	var dz := chunk.center[2] + chunk.direction.z * rise - eye[2]
	return maxf(sqrt(dx * dx + dy * dy + dz * dz) - chunk.radius, 0.0)


## Starts jobs for the most urgent requests: the ones that look biggest on
## screen, with a penalty behind the camera.
func _dispatch(eye: PackedFloat64Array, forward: Vector3) -> void:
	for request in _requests:
		var chunk: PlanetChunk = request[1]
		var to_chunk := Vector3(
			chunk.center[0] - eye[0],
			chunk.center[1] - eye[1],
			chunk.center[2] - eye[2])
		var behind := to_chunk.dot(forward) < -chunk.radius
		request[0] = (_distance(chunk, eye) + 1.0) / chunk.size * (4.0 if behind else 1.0)
	_requests.sort_custom(func(first, second): return first[0] < second[0])
	var started := 0
	for request in _requests:
		if _jobs.size() >= _max_jobs:
			break
		_jobs.append(_start(request[1]))
		started += 1
	pending_count = _requests.size() - started + _jobs.size()


func _start(chunk: PlanetChunk) -> Job:
	var job := Job.new()
	job.chunk = chunk
	job.terrain = terrain
	chunk.building = true
	job.task = WorkerThreadPool.add_task(job.run, true)
	return job


func _collect() -> void:
	var uploads := 0
	for i in range(_jobs.size() - 1, -1, -1):
		if uploads < UPLOADS_PER_FRAME and WorkerThreadPool.is_task_completed(_jobs[i].task):
			_finish(_jobs[i])
			_jobs.remove_at(i)
			uploads += 1


func _finish(job: Job) -> void:
	WorkerThreadPool.wait_for_task_completion(job.task)
	var chunk := job.chunk
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.data.arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		| Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
		| Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	chunk.center = job.data.center
	chunk.radius = job.data.radius
	chunk.max_height = job.data.max_height
	chunk.min_height = job.data.min_height
	chunk.center_height = job.data.center_height
	chunk.heights = job.data.heights
	chunk.tops = job.data.tops
	chunk.building = false

	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.visible = false
	# The shader lifts submerged vertices to the sea: widen the culling bounds.
	var highest_sea := terrain.initial_sea_level + SEA_RANGE
	instance.extra_cull_margin = maxf(highest_sea - chunk.min_height, 0.0)
	instance.set_instance_shader_parameter("level", float(chunk.level))
	# The distance at which the parent stops being split.
	var morph_end := chunk.size * 2.0 * SPLIT_FACTOR if chunk.level > MIN_LEVEL else 1.0e12
	instance.set_instance_shader_parameter("morph_end", morph_end)
	# Chunk origin modulo the period of the ground detail, in full precision.
	instance.set_instance_shader_parameter("detail_offset", Vector3(
		fposmod(chunk.center[0], 1024.0),
		fposmod(chunk.center[1], 1024.0),
		fposmod(chunk.center[2], 1024.0)))
	add_child(instance)
	chunk.instance = instance


func _prune(chunk: PlanetChunk) -> void:
	if chunk.children.is_empty():
		return
	var stale := true
	for child in chunk.children:
		if _frame - child.last_used < UNUSED_FRAMES or _is_building(child):
			stale = false
	if stale:
		for child in chunk.children:
			_free_subtree(child)
		chunk.children.clear()
	else:
		for child in chunk.children:
			_prune(child)


func _is_building(chunk: PlanetChunk) -> bool:
	if chunk.building:
		return true
	for child in chunk.children:
		if _is_building(child):
			return true
	return false


func _free_subtree(chunk: PlanetChunk) -> void:
	for child in chunk.children:
		_free_subtree(child)
	chunk.children.clear()
	if chunk.instance != null:
		_shown.erase(chunk)
		chunk.instance.queue_free()
		chunk.instance = null


func _clear() -> void:
	for job in _jobs:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()
	for root in _roots:
		_free_subtree(root)
	_roots.clear()
	_shown.clear()
	_requests.clear()


func _exit_tree() -> void:
	_clear()
