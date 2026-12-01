class_name PlanetPhysics
## Simplified astrophysics: from a few drawn inputs to gravity, magnetic field,
## atmosphere, temperature and surface liquid. Order-of-magnitude models tuned
## on the Solar System, not a simulation.
##
## Units: stars in solar units, planets in Earth units, distance in AU,
## pressure in bar, temperature in kelvin, age in Gyr, rotation in hours.

enum Atmosphere { NONE, THIN_CO2, NITROGEN_OXYGEN, NITROGEN_CO2, DENSE_CO2, NITROGEN_METHANE }
enum Liquid { NONE, WATER, ICE, METHANE, AMMONIA }
enum Tectonics { PLATES, VOLCANIC, INACTIVE }

const ATMOSPHERE_NAMES := ["Sin atmósfera", "CO₂ tenue", "N₂-O₂", "N₂-CO₂", "CO₂ densa", "N₂-CH₄"]
const LIQUID_NAMES := ["Sin líquidos", "Agua líquida", "Hielo", "Metano líquido", "Amoníaco líquido"]
const TECTONIC_NAMES := ["Placas tectónicas", "Volcánico de placa única", "Geológicamente inactivo"]

const GREENHOUSE := [0.0, 1.6, 1.0, 1.2, 1.6, 0.35]
const ALBEDO := [0.12, 0.25, 0.30, 0.30, 0.75, 0.22]

const GRAVITATIONAL_CONSTANT := 6.674e-11
const EARTH_MASS := 5.972e24
const EARTH_RADIUS := 6378137.0
const EARTH_ESCAPE := 11.19               # km/s

## Real bodies: the listed values replace the drawn ones. Their geography is
## still procedural.
const PRESETS := {
	"Tierra": {"star_mass": 1.0, "distance": 1.0, "mass": 1.0, "radius": 1.0, "age": 4.5, "rotation": 23.9,
		"magnetic": 1.0, "activity": 1.0, "pressure": 1.0, "atmosphere": Atmosphere.NITROGEN_OXYGEN,
		"water": 0.71, "tectonics": Tectonics.PLATES, "ice_world": false,
		"tilt": 23.4, "relief": {"mountain_height": 9000.0, "ocean_depth": 5200.0, "trench_depth": 5600.0, "interior_height": 800.0, "volcano_height": 4000.0}},
	"Marte": {"star_mass": 1.0, "distance": 1.524, "mass": 0.107, "radius": 0.532, "age": 4.5, "rotation": 24.6,
		"magnetic": 0.0, "activity": 0.35, "pressure": 0.006, "atmosphere": Atmosphere.THIN_CO2,
		"water": 0.0, "tectonics": Tectonics.VOLCANIC, "ice_world": false,
		"tilt": 25.2, "relief": {"mountain_height": 4000.0, "ocean_depth": 2800.0, "interior_height": 2800.0, "volcano_height": 6000.0, "giant_volcano": 24000.0, "basin_depth": 3200.0, "canyon_depth": 4500.0}},
	"Venus": {"star_mass": 1.0, "distance": 0.723, "mass": 0.815, "radius": 0.950, "age": 4.5, "rotation": 5832.0,
		"magnetic": 0.0, "activity": 0.9, "pressure": 92.0, "atmosphere": Atmosphere.DENSE_CO2,
		"water": 0.0, "tectonics": Tectonics.VOLCANIC, "ice_world": false,
		"tilt": 177.4, "relief": {"mountain_height": 4500.0, "ocean_depth": 1200.0, "interior_height": 1200.0, "volcano_height": 4000.0, "giant_volcano": 12500.0, "basin_depth": 0.0, "canyon_depth": 1200.0}},
	"Mercurio": {"star_mass": 1.0, "distance": 0.387, "mass": 0.055, "radius": 0.383, "age": 4.5, "rotation": 1408.0,
		"magnetic": 0.01, "activity": 0.15, "pressure": 0.0, "atmosphere": Atmosphere.NONE,
		"water": 0.0, "tectonics": Tectonics.INACTIVE, "ice_world": false,
		"tilt": 0.03, "relief": {"mountain_height": 2000.0, "ocean_depth": 2300.0, "interior_height": 1500.0, "basin_depth": 2500.0}},
	"Luna": {"star_mass": 1.0, "distance": 1.0, "mass": 0.0123, "radius": 0.2727, "age": 4.5, "rotation": 655.7,
		"magnetic": 0.0, "activity": 0.1, "pressure": 0.0, "atmosphere": Atmosphere.NONE,
		"water": 0.0, "tectonics": Tectonics.INACTIVE, "ice_world": false,
		"tilt": 1.5, "relief": {"mountain_height": 5500.0, "ocean_depth": 3700.0, "interior_height": 4500.0, "basin_depth": 7500.0}},
	"Titán": {"star_mass": 1.0, "distance": 9.58, "mass": 0.0225, "radius": 0.404, "age": 4.5, "rotation": 382.7,
		"magnetic": 0.0, "activity": 0.3, "pressure": 1.45, "atmosphere": Atmosphere.NITROGEN_METHANE,
		"water": 0.03, "tectonics": Tectonics.VOLCANIC, "ice_world": true,
		"tilt": 26.7, "relief": {"mountain_height": 2000.0, "ocean_depth": 1500.0, "interior_height": 600.0, "volcano_height": 1000.0, "canyon_depth": 800.0, "basin_depth": 0.0, "giant_volcano": 0.0}},
}


## Fills every physical property of `p`. Draws are made even when a preset
## replaces them, so the rest of the seed does not shift.
static func derive(p: PlanetParams, rng: RandomNumberGenerator, preset: Dictionary) -> void:
	_star(p, rng, preset)
	_body(p, rng, preset)
	_tilt(p, preset)
	_magnetism(p, rng, preset)
	_atmosphere(p, rng, preset)
	_surface(p, rng, preset)


static func _star(p: PlanetParams, rng: RandomNumberGenerator, preset: Dictionary) -> void:
	# Weighted towards small stars, though less than in the real galaxy.
	var classes := [[0.25, 0.12, 0.5], [0.55, 0.5, 0.8], [0.80, 0.8, 1.15], [0.95, 1.15, 1.5], [1.0, 1.5, 2.1]]
	var roll := rng.randf()
	var share := rng.randf()
	var mass := 1.0
	for entry in classes:
		if roll <= entry[0]:
			mass = lerpf(entry[1], entry[2], share)
			break
	p.star_mass = preset.get("star_mass", mass)

	var m := p.star_mass
	p.star_luminosity = 0.23 * pow(m, 2.3) if m < 0.43 else pow(m, 4.0)
	p.star_radius = pow(m, 0.8)
	p.star_temperature = 5772.0 * pow(p.star_luminosity / (p.star_radius * p.star_radius), 0.25)

	var lifetime := 10.0 * pow(m, -2.5)
	var age := rng.randf_range(0.5, minf(11.0, lifetime))
	p.age = preset.get("age", age)


static func _body(p: PlanetParams, rng: RandomNumberGenerator, preset: Dictionary) -> void:
	# Sunlight relative to Earth: half the planets near the temperate zone.
	var zone := rng.randf()
	var sunlight: float
	if zone < 0.5:
		sunlight = _log_range(rng, 0.35, 1.5)
	elif zone < 0.75:
		sunlight = _log_range(rng, 1.5, 10.0)
	else:
		sunlight = _log_range(rng, 0.008, 0.35)
	p.distance = preset.get("distance", sqrt(p.star_luminosity / sunlight))
	p.sunlight = p.star_luminosity / (p.distance * p.distance)

	p.mass = preset.get("mass", _log_range(rng, 0.01, 6.0))
	var ice_roll := rng.randf()
	p.ice_world = preset.get("ice_world", p.sunlight < 0.1 and p.mass < 0.5 and ice_roll < 0.8)
	var density_roll := rng.randf_range(0.88, 1.04)
	var radius := pow(p.mass, 0.3) * 1.35 if p.ice_world else pow(p.mass, 0.27) * density_roll
	var radius_earths: float = preset.get("radius", radius)
	p.radius = EARTH_RADIUS * radius_earths
	p.gravity = p.mass / (radius_earths * radius_earths)
	p.density = 5.51 * p.mass / pow(radius_earths, 3.0)
	p.escape_velocity = EARTH_ESCAPE * sqrt(p.mass / radius_earths)

	p.year_days = 365.25 * sqrt(pow(p.distance, 3.0) / p.star_mass)
	# Close planets end up showing the same face to their star.
	p.tidally_locked = p.distance < 0.5 * pow(p.star_mass, 1.0 / 3.0) * pow(p.age / 4.5, 1.0 / 6.0)
	var spin := _log_range(rng, 8.0, 80.0)
	if p.tidally_locked:
		spin = p.year_days * 24.0
	p.rotation_hours = preset.get("rotation", spin)

	# Rotation flattens the planet.
	var omega := TAU / (p.rotation_hours * 3600.0)
	var ratio := omega * omega * pow(p.radius, 3.0) / (GRAVITATIONAL_CONSTANT * p.mass * EARTH_MASS)
	p.flattening = clampf(ratio, 0.0, 0.04)


## Axial tilt, from its own generator so it does not shift the other draws.
static func _tilt(p: PlanetParams, preset: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed_value ^ 0x7117
	var roll := rng.randf()
	var tilt := rng.randf_range(0.0, 35.0)
	if roll > 0.85:
		tilt = rng.randf_range(35.0, 178.0)
	if p.tidally_locked:
		tilt = rng.randf_range(0.0, 2.0)
	p.axial_tilt = preset.get("tilt", tilt)


static func _magnetism(p: PlanetParams, rng: RandomNumberGenerator, preset: Dictionary) -> void:
	# Internal heat: large and young planets stay active.
	var activity := minf(1.5, sqrt(p.mass) * exp((4.5 - p.age) / 7.0))
	p.activity = preset.get("activity", activity)

	# A dynamo needs a hot core and rotation.
	var dynamo := rng.randf_range(0.5, 1.5)
	var field := 0.0
	if p.activity > 0.25:
		field = p.activity * sqrt(minf(24.0 / p.rotation_hours, 2.5)) * dynamo
	p.magnetic_field = preset.get("magnetic", field)


static func _atmosphere(p: PlanetParams, rng: RandomNumberGenerator, preset: Dictionary) -> void:
	var escape := p.escape_velocity / EARTH_ESCAPE
	# "Cosmic shoreline": gravity against stellar heating.
	var shore := pow(escape, 4.0) / p.sunlight
	var retention := smoothstep(-2.5, -0.5, log(shore) / log(10.0))
	# Without a magnetic field the stellar wind strips light planets.
	var exposure := (1.0 - clampf(p.magnetic_field, 0.0, 1.0)) * maxf(0.9 - escape, 0.0) \
		* minf(sqrt(p.sunlight), 1.5)
	var outgassed := _log_range(rng, 0.15, 6.0) * clampf(p.mass, 0.3, 3.0) * (2.0 if p.ice_world else 1.0)
	# Cold icy bodies release large amounts of nitrogen.
	if p.ice_world and p.sunlight < 0.1:
		outgassed *= 6.5
	var pressure := outgassed * retention * pow(10.0, -7.0 * exposure)

	var runaway_factor := _log_range(rng, 50.0, 300.0)
	var runaway := p.sunlight > 1.4 and p.mass > 0.5 and pressure > 0.2
	if runaway:
		pressure *= runaway_factor
	if pressure < 1.0e-4:
		pressure = 0.0

	var life_roll := rng.randf()
	var kind := Atmosphere.NITROGEN_CO2
	var cold := 278.5 * pow(p.sunlight, 0.25) < 150.0
	if pressure == 0.0:
		kind = Atmosphere.NONE
	elif runaway or pressure > 10.0:
		kind = Atmosphere.DENSE_CO2
	elif cold:
		kind = Atmosphere.NITROGEN_METHANE
	elif pressure < 0.1:
		kind = Atmosphere.THIN_CO2
	elif p.sunlight > 0.6 and p.sunlight < 1.3 and pressure > 0.3 and pressure < 5.0 and life_roll < 0.5:
		kind = Atmosphere.NITROGEN_OXYGEN

	p.pressure = preset.get("pressure", pressure)
	p.atmosphere = preset.get("atmosphere", kind)

	var equilibrium := 278.5 * pow(p.sunlight * (1.0 - ALBEDO[p.atmosphere]), 0.25)
	p.greenhouse = 33.0 * sqrt(p.pressure) * GREENHOUSE[p.atmosphere]
	p.temperature = equilibrium + p.greenhouse
	# Air carries heat from the equator to the poles. A tilted axis shares the
	# yearly sunlight too: past 54 degrees the poles get more than the equator.
	var lean := sin(deg_to_rad(p.axial_tilt))
	p.temperature_contrast = 80.0 / (1.0 + 0.6 * p.pressure) * maxf(1.0 - 1.5 * lean * lean, -0.4) / 0.763


static func _surface(p: PlanetParams, rng: RandomNumberGenerator, preset: Dictionary) -> void:
	var dry_roll := rng.randf()
	var amount := rng.randf_range(0.15, 0.92)
	var methane_amount := rng.randf_range(0.02, 0.3)
	var inventory := 0.0 if dry_roll < 0.25 else amount
	if p.ice_world:
		inventory = 1.0

	p.liquid = Liquid.NONE
	var coverage := 0.0
	if p.atmosphere == Atmosphere.NITROGEN_METHANE and p.temperature > 85.0 and p.temperature < 115.0:
		p.liquid = Liquid.METHANE
		coverage = methane_amount
	elif inventory > 0.0:
		# Boiling point of water at this pressure.
		var boiling := 1.0 / (1.0 / 373.15 - 8.314 / 40660.0 * log(maxf(p.pressure, 0.006)))
		if p.temperature < 273.15:
			# Without air, ice only survives far from the star.
			if p.pressure >= 0.006 or p.temperature < 180.0:
				p.liquid = Liquid.ICE
				coverage = inventory
		elif p.pressure >= 0.006 and p.temperature < boiling:
			p.liquid = Liquid.WATER
			coverage = inventory
	p.water_coverage = preset.get("water", coverage)
	if preset.has("water") and p.water_coverage <= 0.0:
		p.liquid = Liquid.NONE
	elif preset.has("water") and p.liquid == Liquid.NONE:
		p.liquid = Liquid.WATER
	if p.atmosphere == Atmosphere.NITROGEN_OXYGEN and p.liquid != Liquid.WATER and not preset.has("atmosphere"):
		p.atmosphere = Atmosphere.NITROGEN_CO2
	if not preset.has("water"):
		_ammonia(p)

	var plate_roll := rng.randf()
	var tectonics := Tectonics.INACTIVE
	var wet := p.liquid == Liquid.WATER
	if p.atmosphere != Atmosphere.DENSE_CO2 and not p.ice_world \
			and ((p.activity > 0.6 and wet) or (p.activity > 0.75 and plate_roll < 0.35)):
		tectonics = Tectonics.PLATES
	elif p.activity > 0.25:
		tectonics = Tectonics.VOLCANIC
	p.tectonics = preset.get("tectonics", tectonics)


## Seas of ammonia where water would be ice or vapor but ammonia stays liquid:
## from its melting point (195 K) to its boiling point at this pressure, below
## the critical point (405 K). Its own generator keeps the other draws.
static func _ammonia(p: PlanetParams) -> void:
	if p.liquid != Liquid.NONE and p.liquid != Liquid.ICE:
		return
	if p.atmosphere == Atmosphere.NONE or p.atmosphere == Atmosphere.NITROGEN_METHANE or p.pressure < 0.06:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed_value ^ 0xa33
	var roll := rng.randf()
	var amount := rng.randf_range(0.12, 0.65)
	var boiling := minf(1.0 / (1.0 / 239.8 - 8.314 / 23350.0 * log(p.pressure)), 405.0)
	if p.temperature > 197.0 and p.temperature < boiling - 4.0 and roll < 0.5:
		p.liquid = Liquid.AMMONIA
		p.water_coverage = amount


static func _log_range(rng: RandomNumberGenerator, from: float, to: float) -> float:
	return exp(rng.randf_range(log(from), log(to)))


static func star_class(temperature: float) -> String:
	var classes := [[3900.0, "M (enana roja)"], [5300.0, "K (enana naranja)"],
		[6000.0, "G (enana amarilla)"], [7500.0, "F (blanco amarillenta)"]]
	for entry in classes:
		if temperature < entry[0]:
			return entry[1]
	return "A (blanca)"


## Approximate color of the light of a star.
static func star_color(temperature: float) -> Color:
	var stops := [[2800.0, Color(1.0, 0.64, 0.38)], [4000.0, Color(1.0, 0.80, 0.62)],
		[5772.0, Color(1.0, 0.96, 0.92)], [7000.0, Color(0.91, 0.93, 1.0)], [10000.0, Color(0.74, 0.82, 1.0)]]
	var previous: Array = stops[0]
	for stop in stops:
		if temperature <= stop[0]:
			if stop[0] == previous[0]:
				return stop[1]
			return previous[1].lerp(stop[1], (temperature - previous[0]) / (stop[0] - previous[0]))
		previous = stop
	return previous[1]
