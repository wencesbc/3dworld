class_name Vegetation
extends Node3D
## Plants around the camera, in three rings: grass, detailed trees and simple
## distant trees. Cells are generated on worker threads and placed relative to
## the camera, like the terrain.

const MAX_JOBS := 8
const UPLOADS_PER_FRAME := 6
const MAX_CLEARANCE := 2500.0             # higher up, only the ground color


class Layer:
	var cell_size: float                  # wanted cell edge, meters
	var base_size: float                  # edge of the cells that own plants
	var spacing: float                    # between candidate plants
	var earth_spacing: float
	var near: float                       # drawn between these distances
	var far: float
	var undergrowth := false
	var detailed := true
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
			layer.base_level, layer.spacing, layer.undergrowth, sea)


var terrain: Terrain
var genomes: Array[PlantGenome] = []
var plant_count := 0
var pending_count := 0

var _layers: Array[Layer] = []
var _jobs: Array[Job] = []
var _sea := 0.0
var _disc := PlaneMesh.new()


func _init() -> void:
	_disc.size = Vector2(2.0, 2.0)
	# cell size, base cell size, spacing, near, far, undergrowth, detailed
	for spec in [
			[24.0, 24.0, 0.9, 0.0, 70.0, true, true],
			[150.0, 150.0, 7.0, 0.0, 280.0, false, true],
			[600.0, 150.0, 7.0, 280.0, 2400.0, false, false]]:
		var layer := Layer.new()
		layer.cell_size = spec[0]
		layer.base_size = spec[1]
		layer.earth_spacing = spec[2]
		layer.near = spec[3]
		layer.far = spec[4]
		layer.undergrowth = spec[5]
		layer.detailed = spec[6]
		layer.material.shader = preload("res://shaders/plant.gdshader")
		layer.material.set_shader_parameter("layer_near", layer.near)
		layer.material.set_shader_parameter("layer_far", layer.far)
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
		layer.meshes.append(PlantMeshes.create(kind, layer.detailed, genome))
		var shadow: ShaderMaterial = null
		# Crown radius and height of its middle; ground cover casts none.
		var size := Vector2(1.1, 0.4) if genome == null else Vector2(genome.spread, genome.height * 0.55)
		if layer.detailed and kind != PlantMeshes.Kind.GRASS:
			shadow = ShaderMaterial.new()
			shadow.shader = preload("res://shaders/shadow.gdshader")
			shadow.set_shader_parameter("crown", size.x)
			shadow.set_shader_parameter("height", size.y)
			shadow.set_shader_parameter("layer_far", layer.far)
		layer.shadows.append(shadow)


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


## `focus` is the point plants gather around, `eye` the camera; both absolute.
func update_view(eye: PackedFloat64Array, focus: PackedFloat64Array, clearance: float) -> void:
	if not visible or clearance > MAX_CLEARANCE:
		if plant_count > 0 or not _jobs.is_empty() or not _layers[0].cells.is_empty():
			clear()
		return
	if terrain.water_level() != _sea:
		clear()
		_sea = terrain.water_level()

	_collect()
	var requests := []
	for layer in _layers:
		var wanted := _cells_around(layer, focus)
		for key in layer.cells.keys():
			var cell: Cell = layer.cells[key]
			if not wanted.has(key) and cell.node != null:
				plant_count -= cell.count
				cell.node.queue_free()
				layer.cells.erase(key)
		for key in wanted:
			if not layer.cells.has(key):
				# Distance in cells, so every layer fills from the inside out.
				requests.append([wanted[key] / layer.far, layer, key])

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


## Cells within the reach of a layer: key -> distance to the focus.
func _cells_around(layer: Layer, focus: PackedFloat64Array) -> Dictionary:
	var x := focus[0] / terrain.a
	var y := focus[1] / terrain.b
	var z := focus[2] / terrain.a
	var length := sqrt(x * x + y * y + z * z)
	var here := PlanetChunk.locate(x / length, y / length, z / length)
	var face: int = here[0]
	var cells_per_side := 1 << layer.level
	var span := 2.0 / cells_per_side
	var size := terrain.a * span * PI / 4.0
	var reach := int(ceil(layer.far / size)) + 1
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
			if distance < layer.far + size * 0.75:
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
