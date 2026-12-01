class_name Vegetation
extends Node3D
## Plants around the camera, in rings: grass, then trees at full, medium and
## far detail. Neighboring rings overlap and cross-fade with a screen dither,
## so a plant never pops from one mesh to the other. Cells are generated on worker threads and placed relative to
## the camera, like the terrain.

const MAX_JOBS := 8
const UPLOADS_PER_FRAME := 6
const MAX_CLEARANCE := 2500.0             # higher up, only the ground color
const MAX_LOD_SCALE := 1.5


class Layer:
	var cell_size: float                  # wanted cell edge, meters
	var base_size: float                  # edge of the cells that own plants
	var spacing: float                    # between candidate plants
	var earth_spacing: float
	var near: float                       # drawn between these distances
	var far: float
	var near_band := 0.0                  # fade in over [near, near + near_band]
	var far_band := 0.0                   # fade out over [far - far_band, far]
	var undergrowth := false
	var detail := PlantMeshes.Detail.FULL
	var keep := 1.0                       # share of the trees drawn
	var relief_steps := 16                # shadow of the relief, per vertex
	var level := 0
	var base_level := 0
	var meshes: Array[Mesh] = []
	var shadows: Array[ShaderMaterial] = []   # per kind, null for none
	var material := ShaderMaterial.new()
	var cells := {}                       # Vector3i(face, ix, iy) -> Cell


class Cell:
	var node: Node3D
	var center: PackedFloat64Array
	var count := 0


class Job:
	var layer: Layer
	var key: Vector3i
	var terrain: Terrain
	var sea: float
	var data: Dictionary
	var task: int

	func run() -> void:
		data = terrain.generator.GeneratePlants(key.x, layer.level, key.y, key.z,
			layer.base_level, layer.spacing, layer.undergrowth, sea, layer.keep)


var terrain: Terrain
var genomes: Array[PlantGenome] = []
var plant_count := 0
var pending_count := 0

var _layers: Array[Layer] = []
var _jobs: Array[Job] = []
var _sea := 0.0
var _disc := PlaneMesh.new()
var _lod_scale := 1.0


func _init() -> void:
	_disc.size = Vector2(2.0, 2.0)
	var full := PlantMeshes.Detail.FULL
	# The fade out band of a ring is the fade in band of the next one, and
	# they share the same distances, so together they always add up to one.
	# cell size, base cell size, spacing, near, near band, far, far band, undergrowth, detail
	for spec in [
			[24.0, 24.0, 0.9, 0.0, 0.0, 70.0, 15.0, true, full],
			[150.0, 150.0, 7.0, 0.0, 0.0, 300.0, 50.0, false, full],
			[300.0, 150.0, 7.0, 250.0, 50.0, 900.0, 100.0, false, PlantMeshes.Detail.MEDIUM],
			[600.0, 150.0, 7.0, 800.0, 100.0, 2400.0, 400.0, false, PlantMeshes.Detail.FAR]]:
		var layer := Layer.new()
		layer.cell_size = spec[0]
		layer.base_size = spec[1]
		layer.earth_spacing = spec[2]
		layer.near = spec[3]
		layer.near_band = spec[4]
		layer.far = spec[5]
		layer.far_band = spec[6]
		layer.undergrowth = spec[7]
		layer.detail = spec[8]
		# Distant woods merge into a canopy: half the trees, a cheaper shadow.
		layer.keep = 0.5 if layer.detail == PlantMeshes.Detail.FAR else 1.0
		layer.relief_steps = [16, 10, 6][layer.detail]
		layer.material.shader = preload("res://shaders/plant.gdshader")
		_set_range(layer.material, layer)
		_layers.append(layer)


func set_planet(p_terrain: Terrain) -> void:
	clear()
	terrain = p_terrain
	_sea = terrain.water_level()
	genomes = PlantGenome.for_planet(terrain.params)
	# Big species stand further apart.
	var tree_size := 0.0
	for slot in 4:
		tree_size += genomes[slot].spread / PlantGenome.EARTH_HEIGHT[slot] / [0.25, 0.37, 0.28, 0.65][slot] / 4.0
	var crowding := clampf(tree_size, 0.6, 1.8)
	for layer in _layers:
		_grow_species(layer, crowding)
		layer.level = _level_for(layer.cell_size)
		layer.base_level = _level_for(layer.base_size)
		layer.material.set_shader_parameter("foliage", Appearance.as_vector(Appearance.foliage(terrain.params)))
		layer.material.set_shader_parameter("rock", Appearance.as_vector(Appearance.rock(terrain.params)))
		layer.material.set_shader_parameter("lod_scale", _scale_of(layer))


func materials() -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial] = []
	for layer in _layers:
		result.append(layer.material)
	return result


## Meshes and shadows of the species of this planet.
func _grow_species(layer: Layer, crowding: float) -> void:
	layer.spacing = layer.earth_spacing * (1.0 if layer.undergrowth else crowding)
	layer.meshes.clear()
	layer.shadows.clear()
	for kind in PlantMeshes.Kind.size():
		var genome: PlantGenome = genomes[kind] if kind < genomes.size() else null
		layer.meshes.append(PlantMeshes.create(kind, layer.detail, genome))
		var shadow: ShaderMaterial = null
		# Crown radius and height of its middle; ground cover casts none.
		var size := Vector2(1.1, 0.4) if genome == null else Vector2(genome.spread, genome.height * 0.55)
		if layer.detail != PlantMeshes.Detail.FAR and kind != PlantMeshes.Kind.GRASS:
			shadow = ShaderMaterial.new()
			shadow.shader = preload("res://shaders/shadow.gdshader")
			shadow.set_shader_parameter("crown", size.x)
			shadow.set_shader_parameter("height", size.y)
			_set_range(shadow, layer)
			shadow.set_shader_parameter("lod_scale", _scale_of(layer))
		layer.shadows.append(shadow)


func _set_range(material: ShaderMaterial, layer: Layer) -> void:
	material.set_shader_parameter("layer_near", layer.near)
	material.set_shader_parameter("layer_far", layer.far)
	material.set_shader_parameter("near_band", layer.near_band)
	material.set_shader_parameter("far_band", layer.far_band)
	material.set_shader_parameter("relief_steps", layer.relief_steps)
	# Grass and the farthest trees have no ring behind them.
	material.set_shader_parameter("far_shrinks", layer.undergrowth or layer.detail == PlantMeshes.Detail.FAR)


## Zooming in makes plants look bigger: every ring reaches further, by up to
## `MAX_LOD_SCALE`. `fov` in degrees; 70 is the normal view on foot.
func set_field_of_view(fov: float) -> void:
	var scale := clampf(tan(deg_to_rad(70.0) * 0.5) / tan(deg_to_rad(fov) * 0.5), 1.0, MAX_LOD_SCALE)
	# In steps, so that zooming does not reshuffle cells all the time.
	scale = snappedf(scale, 0.25)
	if scale == _lod_scale:
		return
	_lod_scale = scale
	for layer in _layers:
		layer.material.set_shader_parameter("lod_scale", _scale_of(layer))
		for shadow in layer.shadows:
			if shadow != null:
				shadow.set_shader_parameter("lod_scale", _scale_of(layer))


## Grass is dense and small: reaching further costs a lot for little.
func _scale_of(layer: Layer) -> float:
	return 1.0 if layer.undergrowth else _lod_scale


func set_parameter(parameter: String, value: Variant) -> void:
	for layer in _layers:
		layer.material.set_shader_parameter(parameter, value)
		if parameter == "light_direction" or parameter == "weather_dim":
			for shadow in layer.shadows:
				if shadow != null:
					shadow.set_shader_parameter(parameter, value)


func clear() -> void:
	for job in _jobs:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()
	for layer in _layers:
		for cell: Cell in layer.cells.values():
			if cell.node != null:
				cell.node.queue_free()
		layer.cells.clear()
	plant_count = 0
	pending_count = 0


## `eye` is the absolute camera position: rings are measured from it.
func update_view(eye: PackedFloat64Array, clearance: float) -> void:
	if not visible or clearance > MAX_CLEARANCE:
		if plant_count > 0 or not _jobs.is_empty() or not _layers[0].cells.is_empty():
			clear()
		return
	if terrain.water_level() != _sea:
		clear()
		_sea = terrain.water_level()

	_collect()
	# Height of the eye over the ground below it.
	var below := terrain.ecef_to_latlon(eye)
	var clearance_sq := maxf(terrain.altitude(eye) - terrain.height_at(below.x, below.y, 50.0), 0.0) ** 2
	var requests := []
	for layer in _layers:
		var wanted := _cells_around(layer, eye, clearance_sq)
		for key in layer.cells.keys():
			var cell: Cell = layer.cells[key]
			if not wanted.has(key) and cell.node != null:
				plant_count -= cell.count
				cell.node.queue_free()
				layer.cells.erase(key)
		for key in wanted:
			if not layer.cells.has(key):
				# Distance in cells, so every layer fills from the inside out.
				requests.append([wanted[key] / (layer.far * _scale_of(layer)), layer, key])

	requests.sort_custom(func(first, second): return first[0] < second[0])
	var started := 0
	for request in requests:
		if _jobs.size() >= MAX_JOBS:
			break
		_start(request[1], request[2])
		started += 1
	pending_count = requests.size() - started + _jobs.size()

	for layer in _layers:
		for cell: Cell in layer.cells.values():
			if cell.node != null:
				cell.node.position = Vector3(
					cell.center[0] - eye[0],
					cell.center[1] - eye[1],
					cell.center[2] - eye[2])


func _level_for(size: float) -> int:
	return maxi(0, roundi(log(terrain.a * PI / 2.0 / size) / log(2.0)))


## Cells within the reach of a layer: key -> distance to the eye.
func _cells_around(layer: Layer, eye: PackedFloat64Array, clearance_sq: float) -> Dictionary:
	var x := eye[0] / terrain.a
	var y := eye[1] / terrain.b
	var z := eye[2] / terrain.a
	var length := sqrt(x * x + y * y + z * z)
	var here := PlanetChunk.locate(x / length, y / length, z / length)
	var face: int = here[0]
	var cells_per_side := 1 << layer.level
	var span := 2.0 / cells_per_side
	var size := terrain.a * span * PI / 4.0
	var far := layer.far * _scale_of(layer)
	var near := layer.near * _scale_of(layer)
	var reach := int(ceil(far / size)) + 1
	var home_i := int((here[1] + 1.0) / span)
	var home_j := int((here[2] + 1.0) / span)

	var result := {}
	for dj in range(-reach, reach + 1):
		for di in range(-reach, reach + 1):
			# Cells past a face edge belong to the neighbor face.
			var u := -1.0 + span * (home_i + di + 0.5)
			var v := -1.0 + span * (home_j + dj + 0.5)
			var d := PlanetChunk.unit(face, u, v)
			var there := PlanetChunk.locate(d[0], d[1], d[2])
			var i := clampi(int((there[1] + 1.0) / span), 0, cells_per_side - 1)
			var j := clampi(int((there[2] + 1.0) / span), 0, cells_per_side - 1)
			var c := PlanetChunk.unit(there[0], -1.0 + span * (i + 0.5), -1.0 + span * (j + 0.5))
			var dx: float = (c[0] - x / length) * terrain.a
			var dy: float = (c[1] - y / length) * terrain.a
			var dz: float = (c[2] - z / length) * terrain.a
			var distance := sqrt(dx * dx + dy * dy + dz * dz)
			# Rings are measured in 3D: high up, the ground is further away.
			distance = sqrt(distance * distance + clearance_sq)
			if distance >= far + size * 0.75:
				continue
			# Cells wholly inside the near edge would draw nothing.
			if distance + size * 0.75 < near:
				continue
			result[Vector3i(there[0], i, j)] = distance
	return result


func _start(layer: Layer, key: Vector3i) -> void:
	var job := Job.new()
	job.layer = layer
	job.key = key
	job.terrain = terrain
	job.sea = _sea
	# Marks the cell as requested.
	layer.cells[key] = Cell.new()
	job.task = WorkerThreadPool.add_task(job.run, false)
	_jobs.append(job)


func _collect() -> void:
	var uploads := 0
	for index in range(_jobs.size() - 1, -1, -1):
		var job := _jobs[index]
		if uploads >= UPLOADS_PER_FRAME or not WorkerThreadPool.is_task_completed(job.task):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_jobs.remove_at(index)
		uploads += 1
		var cell: Cell = job.layer.cells.get(job.key)
		if cell == null:
			continue
		cell.center = job.data.center
		cell.node = Node3D.new()
		cell.node.visible = true
		add_child(cell.node)
		for kind in job.data.buffers.size():
			var buffer: PackedFloat32Array = job.data.buffers[kind]
			if buffer.is_empty():
				continue
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.use_colors = true
			multimesh.mesh = job.layer.meshes[kind]
			multimesh.instance_count = buffer.size() / 16
			multimesh.buffer = buffer
			var instance := MultiMeshInstance3D.new()
			instance.multimesh = multimesh
			instance.material_override = job.layer.material
			cell.node.add_child(instance)
			cell.count += multimesh.instance_count
			if job.layer.shadows[kind] != null:
				# Same transforms, drawn as flat discs.
				var discs := MultiMesh.new()
				discs.transform_format = MultiMesh.TRANSFORM_3D
				discs.use_colors = true
				discs.mesh = _disc
				discs.instance_count = multimesh.instance_count
				discs.buffer = buffer
				var shade := MultiMeshInstance3D.new()
				shade.multimesh = discs
				shade.material_override = job.layer.shadows[kind]
				# The shader moves the disc away from the instance.
				shade.extra_cull_margin = 40.0
				cell.node.add_child(shade)
		plant_count += cell.count
		# Hidden until the next update places it.
		cell.node.position = Vector3(1.0e9, 0.0, 0.0)


func _exit_tree() -> void:
	clear()
