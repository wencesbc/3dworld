class_name Satellites
## Moons and rings, drawn from the seed with their own generator so they do not
## shift the other draws. Order-of-magnitude rules, like PlanetPhysics:
## gravity sets how much room the planet has to hold moons, Kepler their
## periods, and the cold keeps icy moons and rings.

const MAX_MOONS := 4
const SUN_MASS := 1.989e30
const AU := 1.496e11

## Real moons: [radius km, orbit km, inclination deg, albedo].
const PRESET_MOONS := {
	"Tierra": [[1737.4, 384400.0, 5.1, 0.12]],
	"Marte": [[11.3, 9376.0, 1.1, 0.07], [6.2, 23460.0, 0.9, 0.07]],
	"Venus": [], "Mercurio": [], "Luna": [], "Titán": [],
}


class Moon:
	var radius: float                     # meters
	var orbit: float                      # meters from the planet center
	var period_hours: float
	var inclination: float                # radians, to the equator
	var phase: float                      # orbit angle at hour 0
	var node: float                       # longitude of the ascending node
	var color: Color                      # albedo times tint


## Fills `p.moons` and the ring fields.
static func generate(p: PlanetParams) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed_value ^ 0x5a7e11
	p.moons.clear()
	var planet_mass := p.mass * PlanetPhysics.EARTH_MASS
	# Hill sphere, in planet radii: beyond it the star takes the moons away.
	var hill := p.distance * AU * pow(planet_mass / (3.0 * p.star_mass * SUN_MASS), 1.0 / 3.0) / p.radius
	var roll := rng.randf()
	var count := 0
	if hill > 30.0:
		count = 0 if roll < 0.3 else (1 if roll < 0.65 else (2 if roll < 0.88 else 3))
	if p.tidally_locked:
		count = mini(count, 1)
	var icy := p.sunlight < 0.12
	var drawn := []
	for i in MAX_MOONS:
		# Always drawn, so the count does not shift the moons.
		drawn.append([rng.randf(), rng.randf(), rng.randf(), rng.randf(), rng.randf(), rng.randf()])
	for i in count:
		var d: Array = drawn[i]
		var moon := Moon.new()
		# Outer moons are spread logarithmically between the Roche limit and
		# a third of the Hill sphere.
		var reach := minf(hill / 3.0, 120.0)
		moon.orbit = p.radius * exp(lerpf(log(3.0), log(reach), (i + d[0]) / count))
		moon.radius = p.radius * exp(lerpf(log(0.002), log(0.3), pow(d[1], 2.0)))
		moon.inclination = deg_to_rad(d[2] * 8.0)
		moon.phase = d[3] * TAU
		moon.node = d[4] * TAU
		moon.color = _moon_color(d[5], icy)
		p.moons.append(moon)

	if PRESET_MOONS.has(p.preset_name):
		var real: Array = PRESET_MOONS[p.preset_name]
		p.moons.clear()
		for i in real.size():
			var entry: Array = real[i]
			var moon := Moon.new()
			moon.radius = entry[0] * 1000.0
			moon.orbit = entry[1] * 1000.0
			moon.inclination = deg_to_rad(entry[2])
			moon.phase = float(i) * 2.1 + 0.6
			moon.node = float(i) * 1.3
			var a: float = entry[3] / 0.12
			moon.color = Color(0.62, 0.6, 0.57) * a
			p.moons.append(moon)
	for moon in p.moons:
		moon.period_hours = TAU * sqrt(pow(moon.orbit, 3.0)
			/ (PlanetPhysics.GRAVITATIONAL_CONSTANT * planet_mass)) / 3600.0

	# Rings: massive and cold planets hold them best.
	var ring_roll := rng.randf()
	var chance := 0.05 + 0.25 * smoothstep(1.5, 5.0, p.mass) + (0.12 if icy else 0.0)
	var inner := rng.randf_range(1.25, 1.8)
	var width := rng.randf_range(0.25, 0.9)
	p.ring_opacity = rng.randf_range(0.35, 0.9)
	p.ring_seed = rng.randf() * 1000.0
	var ice_roll := rng.randf()
	if ring_roll < chance and not PRESET_MOONS.has(p.preset_name):
		p.ring_inner = inner * p.radius
		p.ring_outer = minf(inner + width, 2.6) * p.radius
		p.ring_color = Color(0.86, 0.82, 0.74) if icy or ice_roll < 0.4 else Color(0.48, 0.42, 0.36)
	else:
		p.ring_inner = 0.0
		p.ring_outer = 0.0


static func _moon_color(roll: float, icy: bool) -> Color:
	if icy:
		return Color(0.86, 0.88, 0.9) if roll < 0.6 else Color(0.7, 0.62, 0.5)
	if roll < 0.6:
		return Color(0.55, 0.53, 0.5)
	if roll < 0.85:
		return Color(0.62, 0.5, 0.38)
	return Color(0.85, 0.75, 0.35)       # sulfur, like Io


## Position of a moon, relative to the planet center, in the frame that turns
## with the planet (the one the terrain is in). Uses the same spin as SunClock.
static func position(moon: Moon, p: PlanetParams, hours: float) -> Vector3:
	var along := moon.phase + TAU * hours / moon.period_hours
	# In the orbit plane, then tilted about the line of nodes.
	var flat := Vector3(cos(along), 0.0, -sin(along))
	var node := Vector3(cos(moon.node), 0.0, -sin(moon.node))
	var orbit := flat.rotated(node, moon.inclination)
	# The planet turns east, so a fixed direction drifts west.
	var spin := -1.0 if p.axial_tilt > 90.0 else 1.0
	var turned := orbit.rotated(Vector3.UP, -spin * TAU * hours / p.rotation_hours)
	return turned * moon.orbit


static func describe(p: PlanetParams) -> String:
	var lines := []
	if p.moons.is_empty():
		lines.append("Lunas: ninguna")
	else:
		lines.append("LUNAS")
		for i in p.moons.size():
			var moon: Moon = p.moons[i]
			var period := "%.1f h" % moon.period_hours if moon.period_hours < 48.0 else "%.1f días" % (moon.period_hours / 24.0)
			lines.append("%d: radio %s km   órbita %s km   %s" % [i + 1,
				String.num(moon.radius / 1000.0, 1 if moon.radius < 1.0e5 else 0),
				String.num(roundf(moon.orbit / 1000.0), 0), period])
	if p.ring_outer > 0.0:
		lines.append("Anillos: de %.0f a %.0f mil km" % [p.ring_inner / 1.0e6, p.ring_outer / 1.0e6])
	return "\n".join(lines)
