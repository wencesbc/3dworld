class_name Weather
## Local weather around the observer: it drifts with time over the planet and
## follows its climate. Drives clouds, rain, snow, storms, dust and visibility.

const FORCED_NAMES := ["automático", "despejado", "nublado", "precipitación", "tormenta"]
## Cloudiness behind each forced weather.
const FORCED_VALUES := [0.0, 0.1, 0.62, 0.8, 0.98]

var forced := 0                           # index of FORCED_NAMES

# Smoothed state, all 0..1 but the temperature.
var cloudiness := 0.0
var rain := 0.0
var snow := 0.0
var storm := 0.0
var dust := 0.0
var temperature := 288.0                  # K, where the observer stands
var flash := 0.0                          # lightning
# What it leaves on the ground around the observer, 0..1. Follows the time on
# the planet: rain wets in minutes and dries in hours, snow builds up and melts.
var ground_wet := 0.0
var ground_snow := 0.0

var _noise := FastNoiseLite.new()
var _terrain: Terrain
var _rng := RandomNumberGenerator.new()
var _last_hours := -1.0


func reset(terrain: Terrain) -> void:
	_terrain = terrain
	_noise.seed = terrain.params.seed_value ^ 0x3ea7
	_noise.frequency = 1.0
	_noise.fractal_octaves = 3
	cloudiness = 0.0
	rain = 0.0
	snow = 0.0
	storm = 0.0
	dust = 0.0
	flash = 0.0
	forget_ground()


## Somewhere else: the ground there has its own past, guessed from its weather.
func forget_ground() -> void:
	ground_wet = 0.0
	ground_snow = 0.0
	_last_hours = -1.0


## Whether the planet has anything that can be called weather.
func exists() -> bool:
	return _terrain.params.pressure > 0.001


## `hours` is the time on the planet. `instant` skips the transitions.
func update(lat: float, lon: float, hours: float, season: float, delta: float, instant := false) -> void:
	if not exists():
		return
	var p := _terrain.params
	# Weather systems a few hundred kilometers wide, moving east.
	var d := Terrain.up(lat, lon - hours * 0.004)
	var value := _noise.get_noise_3d(d.x * 9.0, d.y * 9.0 + hours * 0.015, d.z * 9.0)
	var direction := _terrain.surface_direction(lat, lon)
	var climate: Vector2 = _terrain.generator.ClimateAt(direction[0], direction[1], direction[2])
	var moisture := climate.x if p.is_living() else p.water_coverage * 0.7
	var wetness := clampf(0.45 + value * 1.25 + (moisture - 0.45) * 0.45, 0.0, 1.0)
	if forced > 0:
		wetness = FORCED_VALUES[forced]
	temperature = _terrain.temperature_at(lat, lon) + p.temperature_contrast * season * sin(lat)

	var wet_world := p.liquid in [PlanetPhysics.Liquid.WATER, PlanetPhysics.Liquid.METHANE, PlanetPhysics.Liquid.AMMONIA]
	var falling := smoothstep(0.68, 0.84, wetness) if wet_world else 0.0
	var freezing := (p.liquid == PlanetPhysics.Liquid.WATER and temperature < 274.5) \
		or (p.liquid == PlanetPhysics.Liquid.AMMONIA and temperature < 198.0)
	var thunder := smoothstep(0.85, 0.95, wetness) if wet_world else 0.0
	if forced == 0 and temperature < 283.0 and p.liquid == PlanetPhysics.Liquid.WATER:
		thunder = 0.0
	# Dry worlds raise dust instead.
	var dusty := 0.0
	if not wet_world and p.pressure < 5.0:
		dusty = smoothstep(0.7, 0.92, wetness)

	var rate := 1.0 if instant else 1.0 - exp(-delta * 0.8)
	cloudiness = lerpf(cloudiness, wetness, rate)
	rain = lerpf(rain, 0.0 if freezing else falling, rate)
	snow = lerpf(snow, falling if freezing else 0.0, rate)
	storm = lerpf(storm, thunder, rate)
	dust = lerpf(dust, dusty, rate)

	_update_ground(hours, delta, instant)

	flash = maxf(flash - delta * 6.0, 0.0)
	if storm > 0.5 and not freezing and _rng.randf() < delta * 0.35 * storm:
		flash = _rng.randf_range(0.5, 1.0)


func _update_ground(hours: float, delta: float, instant: bool) -> void:
	if instant or _last_hours < 0.0:
		# Without a past, what is falling now has been falling for a while.
		ground_wet = maxf(ground_wet, rain)
		ground_snow = maxf(ground_snow, snow * 0.8)
		_last_hours = hours
		return
	# At least as fast as the default time rate, so paused weather still acts.
	var passed := clampf(maxf(hours - _last_hours, delta / 60.0), 0.0, 2.0)
	_last_hours = hours
	var warm := maxf(temperature - 273.15, 0.0)
	var melt := warm * 0.08 + rain * 0.5
	var melted := minf(ground_snow, melt * passed)
	ground_snow = clampf(ground_snow + snow * 0.6 * passed - melted, 0.0, 1.0)
	# Melting snow wets the ground too; sun and warmth dry it.
	var drying := (0.35 + warm * 0.04) * (1.0 - rain)
	ground_wet = clampf(ground_wet + (rain * 6.0 - drying) * passed + melted * 2.0, 0.0, 1.0)


## How far one can see through what falls or blows, meters.
func visibility() -> float:
	var thickness := rain / 9000.0 + snow / 2500.0 + storm / 8000.0 + dust / 1200.0
	return 1.0 / maxf(thickness, 1.0e-9)


## Share of the direct starlight that the weather takes away.
func dimming() -> float:
	return clampf(smoothstep(0.55, 0.9, cloudiness) * 0.7 + storm * 0.2 + dust * 0.5, 0.0, 0.92)


## Wind strength, 1 on a calm day.
func wind() -> float:
	return 1.0 + rain + snow * 0.6 + storm * 3.0 + dust * 3.0


func describe() -> String:
	if not exists():
		return "Sin clima"
	var sky := "Despejado"
	if dust > 0.4:
		sky = "Tormenta de polvo"
	elif storm > 0.4:
		sky = "Tormenta eléctrica" if snow < 0.2 else "Ventisca"
	elif snow > 0.15:
		sky = "Nieve"
	elif rain > 0.15:
		sky = {PlanetPhysics.Liquid.METHANE: "Lluvia de metano", PlanetPhysics.Liquid.AMMONIA: "Lluvia de amoníaco"}.get(
			_terrain.params.liquid, "Lluvia")
	elif cloudiness > 0.62:
		sky = "Cubierto"
	elif cloudiness > 0.38:
		sky = "Nubes dispersas"
	var text := "%s   %.0f °C" % [sky, temperature - 273.15]
	if ground_snow > 0.25:
		text += "   suelo nevado"
	elif ground_wet > 0.3:
		text += "   suelo mojado"
	if forced > 0:
		text += "   (forzado: %s)" % FORCED_NAMES[forced]
	return text
