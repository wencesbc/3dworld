class_name Biology
## Which chemistry life uses on a planet, and what follows from it. Speculative
## but grounded: each chemistry needs its solvent to be liquid, and the energy
## it can draw sets how much and how fast anything lives.
##
## - OXYGEN: carbon in water, breathing oxygen. Earth.
## - ANAEROBIC: carbon in water without oxygen, like the early Earth: microbial
##   mats and stromatolites, too little energy for animals.
## - AMMONIA: carbon in liquid ammonia, cold or under high pressure. Thick dark
##   air favors hearing over sight: blind animals that echolocate, mineral shells.
## - METHANE: in liquid methane near 90 K, like on Titan. Chemistry crawls in
##   the cold: tall fragile growths, animals that barely move.
## - CLOUD: in the sulfuric acid droplets of a temperate cloud layer over a
##   scorching world, like the proposals for Venus: floating life only.
## - SILICON: silicon compounds in a furnace world: crystalline growths and slow
##   armored crawlers.

enum Chemistry { NONE, OXYGEN, ANAEROBIC, AMMONIA, METHANE, CLOUD, SILICON }

const NAMES := ["Sin vida", "Carbono y oxígeno", "Carbono sin oxígeno", "Amoníaco", "Metano",
	"Nubes de ácido sulfúrico", "Silicio"]

## Biome names: snow, tundra, desert, dry, grassland, cold forest, forest, jungle.
const BIOMES := {
	Chemistry.OXYGEN: ["Nieve", "Tundra", "Desierto", "Sabana", "Pradera", "Taiga", "Bosque templado", "Selva tropical"],
	Chemistry.ANAEROBIC: ["Hielo", "Costra helada", "Desierto", "Costra microbiana", "Tapete microbiano",
		"Tapete frío", "Arrecife de estromatolitos", "Tapete denso"],
	Chemistry.AMMONIA: ["Escarcha de amoníaco", "Páramo helado", "Desierto", "Estepa", "Pradera de amoníaco",
		"Bosque de sombrillas", "Bosque de amoníaco", "Espesura de amoníaco"],
	Chemistry.METHANE: ["Nieve de metano", "Llanura de tolinas", "Dunas", "Matorral criogénico", "Pradera de metano",
		"Agujas heladas", "Bosque criogénico", "Ciénaga de metano"],
	Chemistry.SILICON: ["Roca enfriada", "Costra vítrea", "Desierto ardiente", "Campo de cristales",
		"Pradera de cristal", "Cristales oscuros", "Bosque de cristal", "Espesura de cristal"],
}


## The chemistry of the planet, from its physics and a roll of its own.
static func decide(p: PlanetParams) -> int:
	if not p.preset_name.is_empty():
		return Chemistry.OXYGEN if p.preset_name == "Tierra" else Chemistry.NONE
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed_value ^ 0x11fe
	var rolls := []
	for i in 5:
		rolls.append(rng.randf())
	if p.atmosphere == PlanetPhysics.Atmosphere.NITROGEN_OXYGEN and p.liquid == PlanetPhysics.Liquid.WATER:
		return Chemistry.OXYGEN
	if p.liquid == PlanetPhysics.Liquid.WATER and p.temperature > 268.0 and p.temperature < 345.0 and rolls[0] < 0.55:
		return Chemistry.ANAEROBIC
	if p.liquid == PlanetPhysics.Liquid.AMMONIA and rolls[1] < 0.7:
		return Chemistry.AMMONIA
	if p.liquid == PlanetPhysics.Liquid.METHANE and rolls[2] < 0.6:
		return Chemistry.METHANE
	if p.atmosphere == PlanetPhysics.Atmosphere.DENSE_CO2 and cloud_layer(p) > 0.0 and rolls[3] < 0.5:
		return Chemistry.CLOUD
	if p.temperature > 520.0 and p.temperature < 920.0 and rolls[4] < 0.4:
		return Chemistry.SILICON
	return Chemistry.NONE


## Height of a layer between 0 and 100 °C over a hot surface, meters; 0 if none.
static func cloud_layer(p: PlanetParams) -> float:
	var lapse := 6.5 * p.gravity                    # K per km in dense air
	if p.temperature < 400.0 or lapse <= 0.0:
		return 0.0
	var height := (p.temperature - 320.0) / lapse * 1000.0
	# The air must still be thick enough up there to hold droplets.
	var scale_height := 8500.0 / maxf(p.gravity, 0.1)
	return height if p.pressure * exp(-height / scale_height) > 0.05 else 0.0


## Temperatures (K) where it lives on the ground.
static func window(chemistry: int, p: PlanetParams) -> Vector2:
	match chemistry:
		Chemistry.OXYGEN:
			return Vector2(263.0, 330.0)
		Chemistry.ANAEROBIC:
			return Vector2(268.0, 355.0)
		Chemistry.AMMONIA:
			var boiling := minf(1.0 / (1.0 / 239.8 - 8.314 / 23350.0 * log(maxf(p.pressure, 0.06))), 405.0)
			return Vector2(196.0, boiling - 2.0)
		Chemistry.METHANE:
			return Vector2(86.0, 118.0)
		Chemistry.SILICON:
			return Vector2(480.0, 950.0)
	return Vector2(0.0, 0.0)


## Whether something grows on the ground.
static func on_ground(chemistry: int) -> bool:
	return chemistry != Chemistry.NONE and chemistry != Chemistry.CLOUD


## Energy that metabolism can draw, relative to breathing oxygen.
static func energy(chemistry: int) -> float:
	return [0.0, 1.0, 0.12, 0.5, 0.35, 0.3, 0.25][chemistry]


## How fast life goes, relative to Earth: energy, and chemistry slowed by the
## cold or quickened by heat (Arrhenius, softened).
static func pace(chemistry: int, p: PlanetParams) -> float:
	if chemistry == Chemistry.NONE:
		return 0.0
	var temperature := p.temperature
	if chemistry == Chemistry.CLOUD:
		temperature = 300.0
	var tempo := clampf(exp((temperature - 288.0) / 70.0), 0.12, 1.6)
	if chemistry == Chemistry.SILICON:
		# Silicon bonds are sluggish whatever the heat.
		tempo = 0.5
	return energy(chemistry) * tempo


## Starlight that reaches the ground, relative to a clear day on Earth.
static func surface_light(p: PlanetParams) -> float:
	var veil := Appearance.veil(p)
	return p.sunlight * exp(-p.pressure / 40.0) * (1.0 - veil)


## Animals see where there is light, and hear their way through thick dark air.
static func sighted(chemistry: int, p: PlanetParams) -> bool:
	if chemistry == Chemistry.AMMONIA and p.pressure > 4.0:
		return false
	return surface_light(p) > 0.05


## How its animals perceive the world (see spectrum.gdshaderinc): 0 visible
## light, 1 thermal infrared, 2 echoes. Thick air that hides the light carries
## sound well; a dark but clear world leaves heat to sense.
static func sense(chemistry: int, p: PlanetParams) -> int:
	if chemistry == Chemistry.NONE or chemistry == Chemistry.ANAEROBIC:
		return 0
	if not sighted(chemistry, p):
		return 2 if p.pressure > 2.0 else 1
	return 0


const SENSE_NAMES := ["luz visible", "infrarrojo térmico", "ecos"]


## Light of their own where the world is dark.
static func glows(chemistry: int, p: PlanetParams) -> bool:
	return chemistry == Chemistry.CLOUD or chemistry == Chemistry.METHANE or surface_light(p) < 0.08


## Share of the trees and of the ground cover that grow, relative to Earth.
static func tree_density(chemistry: int) -> float:
	return [0.0, 1.0, 0.0, 0.7, 0.45, 0.0, 0.3][chemistry]


## Added to the moisture of the climate: silicon life does not wait for rain,
## it spreads wherever the heat and the minerals are.
static func moisture_bias(chemistry: int) -> float:
	return 0.35 if chemistry == Chemistry.SILICON else 0.0


static func cover_density(chemistry: int) -> float:
	return [0.0, 1.0, 1.0, 0.9, 0.7, 0.0, 0.6][chemistry]


## Color of what grows, from the light of the star and the chemistry.
static func pigment(chemistry: int, p: PlanetParams, roll: float) -> Color:
	match chemistry:
		Chemistry.ANAEROBIC:
			# Purple bacteria and brown mats, as on the early Earth.
			return Color.from_hsv(fposmod(0.82 + 0.12 * roll, 1.0), 0.5, 0.32) if roll < 0.3 \
				else Color.from_hsv(0.08 + 0.04 * roll, 0.55, 0.3)
		Chemistry.AMMONIA:
			return Color.from_hsv([0.6, 0.72, 0.08][int(absf(roll) * 2.99)], 0.45, 0.33)
		Chemistry.METHANE:
			# Organic haze compounds: yellows and oranges.
			return Color.from_hsv(0.09 + 0.05 * roll, 0.6, 0.45)
		Chemistry.SILICON:
			# Glassy teals, ambers and whites.
			return Color.from_hsv(fposmod(0.48 + 0.4 * roll, 1.0), 0.3, 0.62)
	return Color.BLACK


## Name of the landscape for a temperature (K) and moisture.
static func biome(chemistry: int, p: PlanetParams, warmth: float, moisture: float) -> String:
	var names: Array = BIOMES.get(chemistry, BIOMES[Chemistry.OXYGEN])
	var w := window(chemistry, p)
	var span := w.y - w.x
	var u := (warmth - w.x) / span
	if u < -0.03:
		return names[0]
	if u < 0.1:
		return names[1]
	if moisture < 0.25:
		return names[2]
	if moisture < 0.52:
		return names[3] if u > 0.43 else names[4]
	if u < 0.27:
		return names[5]
	if u < 0.45:
		return names[6]
	return names[7]


static func describe(chemistry: int, p: PlanetParams) -> String:
	var lines := ["BIOQUÍMICA: %s" % NAMES[chemistry]]
	match chemistry:
		Chemistry.NONE:
			lines.append("Ningún disolvente líquido con la energía y la temperatura adecuadas.")
			return "\n".join(lines)
		Chemistry.OXYGEN:
			lines.append("Agua líquida y oxígeno libre: mucha energía.")
		Chemistry.ANAEROBIC:
			lines.append("Agua líquida sin oxígeno, como la Tierra primitiva.")
			lines.append("Tapetes microbianos y estromatolitos; sin animales.")
		Chemistry.AMMONIA:
			lines.append("Disolvente: amoníaco líquido (%.0f a %.0f °C)." % [window(chemistry, p).x - 273.15, window(chemistry, p).y - 273.15])
		Chemistry.METHANE:
			lines.append("Disolvente: metano líquido a %.0f °C. La química se arrastra." % (p.temperature - 273.15))
		Chemistry.CLOUD:
			lines.append("Gotas de ácido sulfúrico en la capa templada,")
			lines.append("a %.0f km; la superficie está estéril." % (cloud_layer(p) / 1000.0))
		Chemistry.SILICON:
			lines.append("Compuestos de silicio a %.0f °C: crecen como cristales." % (p.temperature - 273.15))
	lines.append("Energía: %s   Ritmo: %.0f %% de la Tierra" % [
		["", "alta", "muy baja", "media", "baja", "baja", "baja"][chemistry], pace(chemistry, p) * 100.0])
	var light := surface_light(p)
	if chemistry != Chemistry.CLOUD and chemistry != Chemistry.ANAEROBIC:
		lines.append("Luz en el suelo: %s de la Tierra; los animales perciben con %s." % [
			_share(light), SENSE_NAMES[sense(chemistry, p)]])
		if sense(chemistry, p) != 0:
			lines.append("Pulsa 0 para ver como ellos.")
	if glows(chemistry, p):
		lines.append("Bioluminiscencia en la oscuridad.")
	return "\n".join(lines)


static func _share(value: float) -> String:
	return "%.0f %%" % (value * 100.0) if value >= 0.01 else "<1 %"
