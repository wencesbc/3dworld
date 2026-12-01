class_name Terrain
## Planet shape: ellipsoid plus a height field. Read-only after construction,
## so worker threads can share one instance.
##
## Axes: +Y north pole, +X lat 0 / lon 0, -Z lat 0 / lon 90 E.
## Absolute positions are PackedFloat64Array [x, y, z]; Vector3 is 32-bit.

const FINEST := 4.0                       # shortest noise wavelength, meters
## Loaded at run time, not preloaded: a Godot build without .NET cannot parse
## .cs files, and a preload would break every script that depends on this one
## before main.gd can explain what is wrong.
const GENERATOR_PATH := "res://csharp/TerrainGenerator.cs"

var params: PlanetParams
var generator: RefCounted                 # C#: height field and chunk meshes
var a: float                              # equatorial radius
var b: float                              # polar radius
var min_height: float                     # lower bound of height()
var max_height: float                     # upper bound of height()
var initial_sea_level: float
var sea_level: float                      # adjustable
var water_enabled := true

var _height_samples := PackedFloat32Array()
var _river_texture: ImageTexture


func _init(p_params: PlanetParams) -> void:
	params = p_params
	a = params.radius
	b = a * (1.0 - params.flattening)
	# Crater depth grows slowly with size; this covers a few overlapping ones.
	var craters := 12000.0 * params.crater_depth_scale if params.crater_density > 0.0 else 0.0
	min_height = -(params.ocean_depth + params.trench_depth + params.valley_depth
		+ params.canyon_depth + params.basin_depth + params.hill_height * 2.0 + craters + 500.0)
	max_height = params.mountain_height * 1.2 + params.interior_height + params.volcano_height * 1.4 \
		+ params.hill_height * 2.0 + craters * 0.4 + params.giant_volcano * 1.1 + params.basin_depth * 0.2
	generator = load(GENERATOR_PATH).new()
	generator.Setup(params)
	_height_samples = generator.SortedHeights(6000, 20000.0)
	water_enabled = params.liquid != PlanetPhysics.Liquid.NONE
	# The sea rises until it covers the share of the planet the physics allows.
	if params.water_coverage >= 1.0:
		initial_sea_level = height_quantile(1.0) + 50.0
	else:
		initial_sea_level = height_quantile(params.water_coverage)
	sea_level = initial_sea_level
	# Rivers need liquid that rains and flows to a sea.
	if params.liquid == PlanetPhysics.Liquid.WATER or params.liquid == PlanetPhysics.Liquid.METHANE:
		generator.BuildHydrology(sea_level)


## Height below which the given share (0..1) of the surface lies.
func height_quantile(share: float) -> float:
	return _height_samples[clampi(int(share * (_height_samples.size() - 1)), 0, _height_samples.size() - 1)]


## Map of the rivers for distant views, empty on dry worlds.
func river_texture() -> ImageTexture:
	if _river_texture == null:
		_river_texture = ImageTexture.create_from_image(generator.RiverMap(4096, 2048))
	return _river_texture


## Height of the water surface, or far below everything when there is none.
func water_level() -> float:
	return sea_level if water_enabled else -1.0e9


## Fraction of the planet below sea level.
func water_coverage() -> float:
	return float(_height_samples.bsearch(sea_level)) / _height_samples.size()


## Height of what can be stood on: ground or water.
func surface_at(lat: float, lon: float, spacing := FINEST) -> float:
	if not water_enabled:
		return height_at(lat, lon, spacing)
	var d := surface_direction(lat, lon)
	return maxf(generator.SurfaceHeight(d[0], d[1], d[2], spacing), water_level())


## Height above the ellipsoid in the unit direction (dx, dy, dz). `spacing` is
## the sample distance; detail too small to be sampled is faded out.
func height(dx: float, dy: float, dz: float, spacing: float) -> float:
	return generator.Height(dx, dy, dz, spacing)


## Whether water at a geodetic position is ice that can be walked on.
func is_frozen(lat: float, lon: float) -> bool:
	if params.liquid == PlanetPhysics.Liquid.ICE:
		return true
	if params.liquid != PlanetPhysics.Liquid.WATER:
		return false
	var d := surface_direction(lat, lon)
	var climate: Vector2 = generator.ClimateAt(d[0], d[1], d[2])
	var heating := maxf(d[0], 0.0) - 0.25 if params.tidally_locked else 0.33 - pow(sin(lat), 2.0)
	return params.temperature + params.temperature_contrast * heating + climate.y * 12.0 < 263.0


## Mean temperature of the air over a geodetic position (radians), K.
func temperature_at(lat: float, lon: float) -> float:
	var d := surface_direction(lat, lon)
	var climate: Vector2 = generator.ClimateAt(d[0], d[1], d[2])
	var heating := maxf(d[0], 0.0) - 0.25 if params.tidally_locked else 0.33 - pow(sin(lat), 2.0)
	var ground := height_at(lat, lon, 100.0)
	var above := ground - sea_level if water_enabled else ground
	return params.temperature + params.temperature_contrast * heating + climate.y * 12.0 \
		- params.lapse_rate() * maxf(above, 0.0) / 1000.0


## Name of the landscape at a geodetic position (radians).
func biome_at(lat: float, lon: float) -> String:
	if not params.is_living():
		return ""
	var height_here := height_at(lat, lon, 100.0)
	var above := height_here - sea_level if water_enabled else height_here
	if water_enabled and above < 0.0:
		return "Mar"
	var d := surface_direction(lat, lon)
	var climate: Vector2 = generator.ClimateAt(d[0], d[1], d[2])
	var moisture := climate.x
	var heating := maxf(d[0], 0.0) - 0.25 if params.tidally_locked else 0.33 - pow(sin(lat), 2.0)
	var warmth := params.temperature + params.temperature_contrast * heating + climate.y * 12.0 \
		- params.lapse_rate() * maxf(above, 0.0) / 1000.0
	var name := "Nieve"
	if warmth >= 261.0:
		if warmth < 270.0:
			name = "Tundra"
		elif moisture < 0.25:
			name = "Desierto"
		elif moisture < 0.52:
			name = "Sabana" if warmth > 292.0 else "Pradera"
		elif warmth < 281.0:
			name = "Taiga"
		elif warmth < 293.0:
			name = "Bosque templado"
		else:
			name = "Selva tropical"
	return "%s (%.0f °C, humedad %.0f %%)" % [name, warmth - 273.15, moisture * 100.0]


# --- Ellipsoid ---------------------------------------------------------------

## Height under a geodetic position (radians).
func height_at(lat: float, lon: float, spacing := FINEST) -> float:
	var d := surface_direction(lat, lon)
	return height(d[0], d[1], d[2], spacing)


## Unit-sphere direction that the generator uses for a geodetic position.
func surface_direction(lat: float, lon: float) -> PackedFloat64Array:
	var p := geodetic_to_ecef(lat, lon, 0.0)
	var x := p[0] / a
	var y := p[1] / b
	var z := p[2] / a
	var length := sqrt(x * x + y * y + z * z)
	return PackedFloat64Array([x / length, y / length, z / length])


func geodetic_to_ecef(lat: float, lon: float, altitude_m: float) -> PackedFloat64Array:
	var e2 := 1.0 - (b * b) / (a * a)
	var s := sin(lat)
	var n := a / sqrt(1.0 - e2 * s * s)
	var r := (n + altitude_m) * cos(lat)
	return PackedFloat64Array([r * cos(lon), (n * (1.0 - e2) + altitude_m) * s, -r * sin(lon)])


## Geodetic latitude and longitude (radians) of a position near the surface.
func ecef_to_latlon(p: PackedFloat64Array) -> Vector2:
	var horizontal := sqrt(p[0] * p[0] + p[2] * p[2])
	return Vector2(atan2(p[1] * a * a, horizontal * b * b), atan2(-p[2], p[0]))


## Approximate height of a position above the ellipsoid.
func altitude(p: PackedFloat64Array) -> float:
	var x := p[0] / a
	var y := p[1] / b
	var z := p[2] / a
	var k := sqrt(x * x + y * y + z * z)
	var length := sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2])
	return length * (1.0 - 1.0 / k)


static func east(lon: float) -> Vector3:
	return Vector3(-sin(lon), 0.0, -cos(lon))


static func north(lat: float, lon: float) -> Vector3:
	return Vector3(-sin(lat) * cos(lon), cos(lat), sin(lat) * sin(lon))


static func up(lat: float, lon: float) -> Vector3:
	return Vector3(cos(lat) * cos(lon), sin(lat), -cos(lat) * sin(lon))
