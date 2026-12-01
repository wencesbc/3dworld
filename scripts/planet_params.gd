class_name PlanetParams
## Every planet property, derived from a seed: first the physics of the star and
## the planet, then the relief that follows from it. Lengths in meters.

var seed_value: int
var preset_name := ""

# Star and orbit (see PlanetPhysics for the units)
var star_mass: float
var star_radius: float
var star_luminosity: float
var star_temperature: float
var distance: float
var sunlight: float                       # flux relative to Earth
var year_days: float
var age: float

# Planet
var mass: float
var radius: float                         # equatorial radius, meters
var gravity: float                        # relative to Earth
var density: float                        # g/cm3
var escape_velocity: float                # km/s
var rotation_hours: float
var tidally_locked: bool
var flattening: float
var axial_tilt: float                     # degrees; above 90 spins backwards
var ice_world: bool
var activity: float                       # internal heat, Earth = 1
var magnetic_field: float                 # Earth = 1

# Atmosphere and climate
var atmosphere: int                       # PlanetPhysics.Atmosphere
var pressure: float
var greenhouse: float
var temperature: float                    # mean at the surface, K
var temperature_contrast: float           # equator to pole, K

# Surface
var liquid: int                           # PlanetPhysics.Liquid
var water_coverage: float
var tectonics: int                        # PlanetPhysics.Tectonics

# Life (see Biology)
var chemistry := 0                        # Biology.Chemistry

# Moons and rings (see Satellites)
var moons: Array = []                     # of Satellites.Moon
var ring_inner := 0.0                     # meters from the center, 0 for none
var ring_outer := 0.0
var ring_opacity := 0.0
var ring_color := Color.WHITE
var ring_seed := 0.0

# Continents
var land_fraction: float                  # surface above the datum (height 0)
var continent_size: float                 # wavelength of the continent noise
var continent_warp: float                 # coastline distortion, 0..1
var interior_height: float                # mean rise of the highlands
var shelf_depth: float
var ocean_depth: float                    # depth of the lowlands

# Mountains
var belt_size: float                      # spacing between mountain belts
var belt_width: float                     # 0..1
var mountain_height: float
var mountain_size: float                  # wavelength of the largest peaks
var trench_depth: float

# Detail
var hill_height: float
var hill_size: float
var roughness: float                      # amplitude ratio between octaves
var valley_depth: float
var valley_size: float

# Volcanoes, canyons and craters
var volcano_height: float
var volcano_density: float                # 0..1
var canyon_depth: float
var giant_volcano: float                  # height of one huge shield volcano
var basin_depth: float                    # depth of one huge impact basin
var crater_density: float                 # 0..1
var crater_smallest: float                # diameter, the atmosphere erases less
var crater_depth_scale: float


## Something grows on the ground, whatever its chemistry (see Biology).
func is_living() -> bool:
	return Biology.on_ground(chemistry)


## Carbon life in water, with or without oxygen: Earth-like soils.
func water_life() -> bool:
	return chemistry == Biology.Chemistry.OXYGEN or chemistry == Biology.Chemistry.ANAEROBIC


# For the C# generator, which reads these by name.
func life_window() -> Vector2:
	return Biology.window(chemistry, self)


func tree_density() -> float:
	return Biology.tree_density(chemistry)


func cover_density() -> float:
	return Biology.cover_density(chemistry)


func moisture_bias() -> float:
	return Biology.moisture_bias(chemistry)


## Temperature drop with height, K per km.
func lapse_rate() -> float:
	return 6.5 * gravity * clampf(pressure, 0.0, 1.0)


## `preset` is a key of PlanetPhysics.PRESETS, or empty for a random planet.
## The order of the draws is part of the seed format.
static func from_seed(value: int, preset := "") -> PlanetParams:
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	var p := PlanetParams.new()
	p.seed_value = value
	p.preset_name = preset
	PlanetPhysics.derive(p, rng, PlanetPhysics.PRESETS.get(preset, {}))
	Satellites.generate(p)
	p.chemistry = Biology.decide(p)
	p._relief(rng)
	var calibrated: Dictionary = PlanetPhysics.PRESETS.get(preset, {}).get("relief", {})
	for property in calibrated:
		p.set(property, calibrated[property])
	return p


## Relief from physics: weaker gravity holds taller mountains, volcanoes need
## internal heat, craters survive without air or activity.
func _relief(rng: RandomNumberGenerator) -> void:
	var light := clampf(1.0 / gravity, 0.5, 4.0)

	continent_size = rng.randf_range(0.47, 1.1) * radius
	continent_warp = rng.randf_range(0.3, 1.0)
	belt_size = rng.randf_range(0.31, 0.7) * radius
	belt_width = rng.randf_range(0.12, 0.28)
	mountain_size = rng.randf_range(1.2e5, 2.8e5)
	roughness = rng.randf_range(0.46, 0.55)
	hill_size = rng.randf_range(4.0e4, 9.0e4)
	valley_size = rng.randf_range(2.0e4, 6.0e4)

	var mountains := rng.randf()
	var lowlands := rng.randf()
	var highlands := rng.randf()
	var trenches := rng.randf()
	var volcanoes := rng.randf()
	var canyons := rng.randf()
	var shelf := rng.randf()

	trench_depth = 0.0
	volcano_height = 0.0
	volcano_density = 0.0
	canyon_depth = 0.0
	match tectonics:
		PlanetPhysics.Tectonics.PLATES:
			land_fraction = clampf(1.0 - water_coverage, 0.08, 0.7) if water_coverage > 0.0 else lerpf(0.25, 0.55, shelf)
			mountain_height = lerpf(7500.0, 11500.0, mountains) * light
			ocean_depth = lerpf(3500.0, 6000.0, lowlands) * sqrt(light)
			interior_height = lerpf(300.0, 1200.0, highlands)
			shelf_depth = lerpf(100.0, 250.0, shelf)
			trench_depth = lerpf(2500.0, 5500.0, trenches) * light
			volcano_height = lerpf(2000.0, 5000.0, volcanoes) * light
			volcano_density = 0.15
		PlanetPhysics.Tectonics.VOLCANIC:
			land_fraction = lerpf(0.3, 0.7, shelf)
			mountain_height = lerpf(3000.0, 7000.0, mountains) * pow(light, 0.7)
			ocean_depth = lerpf(2000.0, 5000.0, lowlands) * pow(light, 0.4)
			interior_height = lerpf(800.0, 2500.0, highlands) * sqrt(light)
			shelf_depth = ocean_depth * 0.4
			volcano_height = lerpf(6000.0, 10000.0, volcanoes) * light
			volcano_density = 0.3
			canyon_depth = lerpf(2000.0, 6000.0, canyons) * pow(light, 0.3)
		_:
			land_fraction = lerpf(0.55, 0.85, shelf)
			mountain_height = lerpf(1500.0, 4000.0, mountains) * sqrt(light)
			ocean_depth = lerpf(1500.0, 3500.0, lowlands)
			interior_height = lerpf(500.0, 2000.0, highlands)
			shelf_depth = ocean_depth * 0.5

	# One-off giants: a volcano over a fixed hot spot, a basin from a huge impact.
	var giant := rng.randf()
	var basin := rng.randf()
	giant_volcano = 0.0
	basin_depth = 0.0
	if tectonics == PlanetPhysics.Tectonics.VOLCANIC and giant < 0.6:
		giant_volcano = lerpf(5000.0, 9000.0, giant / 0.6) * light
	if tectonics != PlanetPhysics.Tectonics.PLATES and pressure < 0.5 and basin < 0.7:
		basin_depth = lerpf(2500.0, 7000.0, basin / 0.7)

	# No relief can be a large fraction of the radius.
	var limit := radius * 0.008
	mountain_height = minf(mountain_height, limit * 2.0)
	volcano_height = minf(volcano_height, limit * 1.6)
	giant_volcano = minf(giant_volcano, limit * 3.0)
	basin_depth = minf(basin_depth, limit)
	ocean_depth = minf(ocean_depth, limit)
	interior_height = minf(interior_height, limit * 0.5)

	var erosion := clampf(pressure, 0.0, 1.0)
	var rivers := rng.randf()
	var hills := rng.randf()
	valley_depth = 0.0
	if liquid == PlanetPhysics.Liquid.WATER or liquid == PlanetPhysics.Liquid.METHANE \
			or liquid == PlanetPhysics.Liquid.AMMONIA:
		valley_depth = lerpf(700.0, 2500.0, rivers) * pow(light, 0.3)
	elif pressure > 0.0:
		valley_depth = lerpf(100.0, 800.0, rivers) * erosion
	hill_height = lerpf(300.0, 900.0, hills) * pow(light, 0.4)

	var bombardment := 1.0 - clampf(activity * 0.8, 0.0, 1.0)
	var shelter := smoothstep(0.0, 0.4, pressure)
	crater_density = clampf(1.15 * bombardment * (1.0 - shelter), 0.0, 1.0)
	crater_smallest = 80.0 + pressure * 4.0e5
	crater_depth_scale = pow(light, 0.2) * (0.5 if ice_world else 1.0)


## Star and orbit, one line per fact, with section titles in capitals.
func describe_system() -> String:
	var spin := "acoplado por marea" if tidally_locked else "día de %.1f h" % rotation_hours
	return "\n".join([
		"ESTRELLA",
		"Clase %s   %.0f K" % [PlanetPhysics.star_class(star_temperature), star_temperature],
		"Masa %.2f ☉   Radio %.2f ☉   Luz %s ☉" % [star_mass, star_radius, String.num(star_luminosity, 3)],
		"Edad: %.1f mil millones de años" % age,
		"",
		"ÓRBITA",
		"Distancia: %.3f UA   Luz recibida: %.2f × Tierra" % [distance, sunlight],
		"Año: %.0f días   %s" % [year_days, spin],
		"Inclinación del eje: %.1f°" % axial_tilt,
		"",
		Satellites.describe(self),
	])


## Body and atmosphere. The surface depends on the terrain: see main.gd.
func describe_planet() -> String:
	var air := PlanetPhysics.ATMOSPHERE_NAMES[atmosphere] as String
	if pressure > 0.0:
		air += "   Presión: %s bar" % String.num(pressure, 3 if pressure < 0.1 else 2)
	return "\n".join([
		"CUERPO" + ("  (helado)" if ice_world else ""),
		"Masa %.3f × T   Radio %.0f km" % [mass, radius / 1000.0],
		"Gravedad: %.2f g (%.1f m/s²)   Densidad %.1f g/cm³" % [gravity, gravity * 9.81, density],
		"Velocidad de escape: %.1f km/s" % escape_velocity,
		"Campo magnético: %.2f × Tierra" % magnetic_field,
		PlanetPhysics.TECTONIC_NAMES[tectonics],
		"",
		"ATMÓSFERA",
		air,
		"Temperatura media: %.0f °C   Efecto invernadero: +%.0f °C" % [temperature - 273.15, greenhouse],
	])
