class_name Fauna
extends Node3D
## Animals around the observer, in herds and flocks that belong to places:
## each cell of a grid over the ground holds one group or none, decided by its
## hash and its habitat, so a place always has the same animals. Groups are
## simulated only while near. Herds wander around their home and flee from an
## observer on foot; flocks circle over theirs.

const CELL := 300.0                       # meters
const SPAWN := 1000.0                     # groups closer than this exist
const FORGET := 1300.0
## Floaters fill a layer of the sky: larger cells, seen from further away.
const AERIAL_CELL := 1500.0
const AERIAL_SPAWN := 8000.0
const AERIAL_FORGET := 10000.0
const AERIAL_REACH := 20000.0             # camera height difference to see them
const MAX_CLEARANCE := 1500.0             # higher up, no animals
const MAX_PER_SPECIES := 128
const GROUP_CHANCE := 0.3                 # of a cell with a suitable habitat


class Animal:
	var lat: float
	var lon: float
	var heading: float
	var speed := 0.0
	var target := Vector2.ZERO            # lat, lon
	var rest := 0.0                       # seconds left standing still
	var fleeing := false
	var stride := 0.0                     # phase
	var graze := 0.0
	var size := 1.0
	var ground := 0.0
	var wing := 0.0                       # flyers: wing beat phase
	var angle := 0.0                      # flyers: around the flock center
	var radius := 30.0
	var altitude := 40.0
	var sampled := Vector2.ZERO           # where `ground` was measured
	var measured := false
	var recheck := 0.0                    # seconds until the ground is asked again
	var index := -1                       # in the multimesh of its species
	var still := false                    # nothing to redraw this frame


class Group:
	var slot: int
	var home := Vector2.ZERO              # lat, lon
	var members: Array[Animal] = []
	var ground := 0.0                     # flyers: ground under the center
	var drift := 0.0                      # flyers: heading of the flock
	var refresh := 0.0


var planet: Planet
var genomes: Array[AnimalGenome] = []
var animal_count := 0
var material := ShaderMaterial.new()

var _terrain: Terrain
var _groups := {}                         # Vector2i cell -> Group, or null for none
var _instances: Array[MultiMeshInstance3D] = []
var _rng := RandomNumberGenerator.new()
# Instances are placed relative to an anchor near the observer, so animals
# standing still need no update when the camera moves.
var _anchor := PackedFloat64Array()
var _dirty := true                        # rewrite every instance
var _last_spawn := Vector2.ZERO
var _spawn_timer := 0.0
var _aerial := false                      # only floaters, in the clouds
var _layer := 0.0                         # their height over the datum
var _cell := CELL
var _spawn := SPAWN
var _forget := FORGET


func _init() -> void:
	material.shader = preload("res://shaders/animal.gdshader")


func set_planet(terrain: Terrain) -> void:
	clear()
	_terrain = terrain
	genomes.clear()
	_aerial = terrain.params.chemistry == Biology.Chemistry.CLOUD
	if terrain.params.is_living() or _aerial:
		genomes = AnimalGenome.for_planet(terrain.params)
	_cell = AERIAL_CELL if _aerial else CELL
	_spawn = AERIAL_SPAWN if _aerial else SPAWN
	_forget = AERIAL_FORGET if _aerial else FORGET
	# Under the visible cloud deck, where the floaters can be seen.
	_layer = Appearance.cloud_height(terrain.params) * 0.8
	for g in genomes:
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_custom_data = true
		multimesh.mesh = AnimalMeshes.create(g)
		multimesh.instance_count = MAX_PER_SPECIES
		multimesh.visible_instance_count = 0
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multimesh
		instance.material_override = material
		# The rig moves legs and wings out of the mesh bounds.
		instance.extra_cull_margin = g.length + g.wingspan
		add_child(instance)
		_instances.append(instance)


func clear() -> void:
	for instance in _instances:
		instance.queue_free()
	_instances.clear()
	_groups.clear()
	animal_count = 0
	_anchor = PackedFloat64Array()
	_spawn_timer = 0.0
	_dirty = true


func describe() -> String:
	if genomes.is_empty():
		return "FAUNA\nNo hay: requiere un planeta con vida."
	var lines := ["FAUNA"]
	var allowed: Array = AnimalGenome.SLOTS_BY_CHEMISTRY[_terrain.params.chemistry]
	if allowed.is_empty():
		lines.append("No hay: sin oxígeno falta energía para moverse.")
	for g in genomes:
		if g.slot in allowed:
			lines.append("%s: %s" % [AnimalGenome.SLOT_NAMES[g.slot], g.describe()])
	return "\n".join(lines)


## `lat`/`lon` (radians) is where the observer is, or the point the map looks
## at; `clearance` how high the camera is.
func update_view(eye: PackedFloat64Array, lat: float, lon: float, clearance: float, walking: bool, delta: float) -> void:
	if genomes.is_empty():
		return
	var out_of_reach := clearance > MAX_CLEARANCE
	if _aerial:
		out_of_reach = absf(_terrain.altitude(eye) - _layer) > AERIAL_REACH
	if not visible or out_of_reach:
		if not _groups.is_empty():
			_groups.clear()
			for instance in _instances:
				instance.multimesh.visible_instance_count = 0
			_spawn_timer = 0.0
		animal_count = 0
		return
	var here := Vector2(lat, lon)
	if _aerial:
		# Floaters gather around the camera itself, which flies near them.
		here = _terrain.ecef_to_latlon(eye)
		lat = here.x
		lon = here.y
	_spawn_timer -= delta
	if _spawn_timer <= 0.0 or _distance(_last_spawn, here) > 30.0:
		_spawn_timer = 1.0
		_last_spawn = here
		_spawn_around(lat, lon)
	# A new anchor once the observer is far from it: every instance moves.
	if _anchor.is_empty() or _distance(_terrain.ecef_to_latlon(_anchor), here) > 2000.0:
		_anchor = _terrain.geodetic_to_ecef(lat, lon, _terrain.surface_at(lat, lon, 50.0))
		_dirty = true
	position = Vector3(_anchor[0] - eye[0], _anchor[1] - eye[1], _anchor[2] - eye[2])

	var counts := []
	counts.resize(genomes.size())
	counts.fill(0)
	for key in _groups.keys():
		var group: Group = _groups[key]
		if group == null:
			continue
		if _distance(group.home, here) > _forget:
			_groups.erase(key)
			_dirty = true
			continue
		var g := genomes[group.slot]
		var multimesh := _instances[group.slot].multimesh
		if g.floater:
			_float(group, g, delta)
		elif g.wingspan > 0.0:
			_fly(group, g, delta)
		else:
			_roam(group, g, here, walking, delta)
		for animal in group.members:
			var index: int = counts[group.slot]
			if index >= MAX_PER_SPECIES:
				break
			counts[group.slot] += 1
			if index != animal.index:
				animal.index = index
				animal.still = false
			if animal.still and not _dirty:
				continue
			multimesh.set_instance_transform(index, _placement(animal, g.wingspan > 0.0))
			var gait := clampf(animal.speed / maxf(g.speed * 0.3, 0.1), 0.0, 1.0)
			multimesh.set_instance_custom_data(index, Color(animal.stride, gait, animal.graze, animal.wing))
	_dirty = false
	animal_count = 0
	for slot in genomes.size():
		_instances[slot].multimesh.visible_instance_count = counts[slot]
		animal_count += counts[slot]


# --- Where groups live --------------------------------------------------------

func _spawn_around(lat: float, lon: float) -> void:
	var a := _terrain.a
	var step := _cell / a
	var rows := int(ceil(_spawn / _cell))
	var row := int(floor(lat / step))
	for i in range(row - rows, row + rows + 1):
		var row_lat := (i + 0.5) * step
		if absf(row_lat) > PI / 2.0 - step:
			continue
		var columns := maxi(1, int(TAU * a * cos(row_lat) / _cell))
		var column := int(floor((lon + PI) / TAU * columns))
		for j in range(column - rows, column + rows + 1):
			var key := Vector2i(i, posmod(j, columns))
			if _groups.has(key):
				continue
			var center := Vector2(row_lat, (key.y + 0.5) / columns * TAU - PI)
			if _distance(center, Vector2(lat, lon)) > _spawn:
				continue
			_groups[key] = _settle(key, center)
			_dirty = true


## The group living in a cell, or null.
func _settle(key: Vector2i, center: Vector2) -> Group:
	_rng.seed = hash([_terrain.params.seed_value, key.x, key.y, 0xa41])
	if _rng.randf() > GROUP_CHANCE:
		return null
	if _aerial:
		return _settle_floaters(center)
	var height := _terrain.height_at(center.x, center.y, 50.0)
	if _terrain.water_enabled and height < _terrain.water_level() + 2.0:
		return null
	var d := _terrain.surface_direction(center.x, center.y)
	var moisture: float = _terrain.generator.ClimateAt(d[0], d[1], d[2]).x
	var warmth := _terrain.temperature_at(center.x, center.y)
	var window := _terrain.params.life_window()
	if warmth < window.x - 5.0 or warmth > window.y:
		return null

	# Each slot weighs how well it fits here.
	var weights := []
	var total := 0.0
	for g in genomes:
		var fit := 0.0
		if g.exists:
			fit = smoothstep(g.moisture.x - 0.08, g.moisture.x + 0.05, moisture) \
				* (1.0 - smoothstep(g.moisture.y - 0.05, g.moisture.y + 0.08, moisture))
			fit *= [1.0, 0.8, 0.6, 0.25, 0.6][g.slot]
		weights.append(fit)
		total += fit
	if total <= 0.0:
		return null
	var roll := _rng.randf() * total
	var slot := 0
	for k in weights.size():
		roll -= weights[k]
		if roll <= 0.0:
			slot = k
			break

	var g := genomes[slot]
	var group := Group.new()
	group.slot = slot
	group.home = center
	group.drift = _rng.randf() * TAU
	var count := _rng.randi_range(g.herd.x, g.herd.y)
	var spread := (6.0 + 4.0 * sqrt(count)) * maxf(g.length, 0.5)
	for n in count:
		var animal := Animal.new()
		var offset := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * spread
		animal.lat = center.x + offset.y / _terrain.a
		animal.lon = center.y + offset.x / (_terrain.a * cos(center.x))
		animal.heading = _rng.randf() * TAU
		animal.size = _rng.randf_range(0.85, 1.15)
		animal.rest = _rng.randf_range(0.0, 6.0)
		animal.target = Vector2(animal.lat, animal.lon)
		animal.stride = _rng.randf() * TAU
		animal.wing = _rng.randf() * TAU
		animal.angle = _rng.randf() * TAU
		animal.radius = _rng.randf_range(15.0, 45.0) * maxf(g.wingspan, 0.5)
		animal.altitude = _rng.randf_range(12.0, 45.0)
		group.members.append(animal)
	group.ground = _terrain.surface_at(center.x, center.y, 20.0)
	return group


## A herd of floaters somewhere in the layer: no ground to ask about.
func _settle_floaters(center: Vector2) -> Group:
	var slot := AnimalGenome.Slot.FLOATER
	var g := genomes[slot]
	var group := Group.new()
	group.slot = slot
	group.home = center
	group.drift = _rng.randf() * TAU
	for n in _rng.randi_range(g.herd.x, g.herd.y):
		var animal := Animal.new()
		animal.angle = _rng.randf() * TAU
		animal.radius = _rng.randf_range(0.5, 4.0) * g.length
		animal.altitude = _rng.randf_range(-800.0, 800.0)
		animal.heading = _rng.randf() * TAU
		animal.size = _rng.randf_range(0.7, 1.3)
		animal.stride = _rng.randf() * TAU
		group.members.append(animal)
	return group


# --- Behavior -----------------------------------------------------------------

## Herds: walk between nearby spots, stop to graze, run from an observer on foot.
func _roam(group: Group, g: AnimalGenome, observer: Vector2, walking: bool, delta: float) -> void:
	var a := _terrain.a
	var spread := (8.0 + 5.0 * sqrt(group.members.size())) * maxf(g.length, 0.5)
	for animal in group.members:
		var here := Vector2(animal.lat, animal.lon)
		# Too close: run away from the observer. Hunters do not.
		var wary := 8.0 + 7.0 * g.length
		var near := walking and g.slot != AnimalGenome.Slot.HUNTER and _distance(here, observer) < wary
		if near and not animal.fleeing:
			var away := (here - observer)
			away.y *= cos(animal.lat)
			away = away.normalized() if away.length() > 0.0 else Vector2.RIGHT
			var run := 25.0 + 10.0 * g.length
			animal.target = here + Vector2(away.x * run / a, away.y * run / (a * cos(animal.lat)))
			animal.fleeing = true
			animal.rest = 0.0
		var to_target := _distance(here, animal.target)
		if to_target < 1.0 + g.length * 0.5:
			if animal.fleeing:
				animal.fleeing = false
			if animal.rest <= 0.0:
				animal.rest = _rng.randf_range(2.0, 9.0)
				animal.target = _pick_spot(group.home, spread)
		if animal.rest > 0.0 and not animal.fleeing:
			animal.rest -= delta
		var wanted := 0.0
		if animal.fleeing:
			wanted = g.speed
		elif animal.rest <= 0.0:
			wanted = g.speed * 0.22
		animal.speed = move_toward(animal.speed, wanted, g.speed * delta * 1.5)
		if animal.speed > 0.05:
			var bearing := _bearing(here, animal.target)
			animal.heading += clampf(wrapf(bearing - animal.heading, -PI, PI), -3.0 * delta, 3.0 * delta)
			var step := animal.speed * delta
			animal.lat += cos(animal.heading) * step / a
			animal.lon += sin(animal.heading) * step / (a * cos(animal.lat))
		animal.stride = fposmod(animal.stride + delta * animal.speed / (g.leg_length * 1.3 + 0.05) * PI, TAU)
		var grazing := animal.rest > 0.0 and not animal.fleeing \
			and (g.slot == AnimalGenome.Slot.GRAZER or g.slot == AnimalGenome.Slot.BROWSER)
		var graze := move_toward(animal.graze, 1.0 if grazing else 0.0, delta * 1.2)
		var moving := animal.speed > 0.0 or graze != animal.graze
		animal.graze = graze
		# Standing animals keep their place and pose: nothing to redraw.
		animal.still = not moving and animal.index >= 0
		# The ground query walks the chunk tree: only after half a meter, or
		# now and then, as finer terrain arrives under a standing animal.
		var at := Vector2(animal.lat, animal.lon)
		animal.recheck -= delta
		if not animal.measured or animal.recheck <= 0.0 or _distance(animal.sampled, at) > 0.5:
			animal.measured = true
			animal.sampled = at
			animal.recheck = _rng.randf_range(1.0, 2.0)
			var ground := planet.ground_height(animal.lat, animal.lon)
			if absf(ground - animal.ground) > 0.01:
				animal.still = false
			animal.ground = ground


## A dry spot near home; staying put if none is found.
func _pick_spot(home: Vector2, spread: float) -> Vector2:
	for attempt in 4:
		var offset := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * spread
		var spot := Vector2(home.x + offset.y / _terrain.a, home.y + offset.x / (_terrain.a * cos(home.x)))
		if planet.water_height(spot.x, spot.y) - planet.solid_height(spot.x, spot.y) < 0.2:
			return spot
	return home


## Flocks: circle over a home that drifts with the wind.
func _fly(group: Group, g: AnimalGenome, delta: float) -> void:
	var a := _terrain.a
	group.drift += _rng.randf_range(-0.3, 0.3) * delta
	var move := 2.5 * delta
	group.home.x += cos(group.drift) * move / a
	group.home.y += sin(group.drift) * move / (a * cos(group.home.x))
	group.refresh -= delta
	if group.refresh <= 0.0:
		group.refresh = 1.0
		group.ground = maxf(_terrain.surface_at(group.home.x, group.home.y, 20.0), _terrain.water_level())
	for animal in group.members:
		animal.angle = fposmod(animal.angle + delta * g.speed / animal.radius, TAU)
		var offset := Vector2(cos(animal.angle), sin(animal.angle)) * animal.radius
		animal.lat = group.home.x + offset.y / a
		animal.lon = group.home.y + offset.x / (a * cos(group.home.x))
		# Tangent to the circle, counterclockwise seen from above.
		animal.heading = atan2(-sin(animal.angle), cos(animal.angle))
		animal.ground = group.ground + animal.altitude
		# Beats, with glides now and then.
		var gliding := sin(animal.angle * 3.0 + animal.altitude) > 0.5
		animal.wing = fposmod(animal.wing + delta * (2.0 if gliding else 14.0), TAU)
		animal.speed = g.speed
		animal.still = false


## Relative to the anchor.
## Floaters: drift with the wind, turn slowly, and pulse.
func _float(group: Group, g: AnimalGenome, delta: float) -> void:
	var a := _terrain.a
	group.drift += _rng.randf_range(-0.05, 0.05) * delta
	var move := g.speed * delta
	group.home.x += cos(group.drift) * move / a
	group.home.y += sin(group.drift) * move / (a * cos(group.home.x))
	for animal in group.members:
		animal.angle = fposmod(animal.angle + delta * 0.01, TAU)
		var offset := Vector2(cos(animal.angle), sin(animal.angle)) * animal.radius
		animal.lat = group.home.x + offset.y / a
		animal.lon = group.home.y + offset.x / (a * cos(group.home.x))
		animal.heading = fposmod(animal.heading + delta * 0.02, TAU)
		animal.stride = fposmod(animal.stride + delta * 0.8, TAU)
		animal.ground = _layer + animal.altitude + sin(animal.stride * 0.25) * 15.0
		animal.speed = g.speed
		animal.still = false


func _placement(animal: Animal, flying: bool) -> Transform3D:
	var p := _terrain.geodetic_to_ecef(animal.lat, animal.lon, animal.ground)
	var up := Terrain.up(animal.lat, animal.lon)
	var forward := Terrain.north(animal.lat, animal.lon) * cos(animal.heading) + Terrain.east(animal.lon) * sin(animal.heading)
	if flying:
		# Bank into the turn.
		var right := forward.cross(up)
		up = (up * cos(0.35) - right * sin(0.35)).normalized()
	var side := forward.cross(up).normalized()
	var s := animal.size
	return Transform3D(Basis(side * s, up * s, -forward * s),
		Vector3(p[0] - _anchor[0], p[1] - _anchor[1], p[2] - _anchor[2]))


func _distance(from: Vector2, to: Vector2) -> float:
	var dlat := (to.x - from.x) * _terrain.a
	var dlon := wrapf(to.y - from.y, -PI, PI) * _terrain.a * cos((from.x + to.x) * 0.5)
	return sqrt(dlat * dlat + dlon * dlon)


## Compass direction from one point to another, clockwise from north.
func _bearing(from: Vector2, to: Vector2) -> float:
	var north := to.x - from.x
	var east := wrapf(to.y - from.y, -PI, PI) * cos(from.x)
	return atan2(east, north)
