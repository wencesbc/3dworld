class_name AnimalGenome
## The animals of a living planet. Each ecological slot (grazers in herds,
## small runners, large browsers, hunters, flyers) gets a body plan whose
## measures follow from gravity, air, cold and starlight, plus chance from
## the seed:
## - Gravity limits size; heavy worlds breed low, thick-legged, many-legged
##   bodies, light worlds tall and slender ones.
## - Flight needs air dense enough for the gravity; wings grow as it thins.
## - Cold makes bodies bulkier (Bergmann) and paler; heat, slimmer.
## - A dim star makes big eyes and dark coats that soak up the light.
## - Coats take the colors of the ground and plants: camouflage.

enum Slot { GRAZER, RUNNER, BROWSER, HUNTER, FLYER, FLOATER }

const SLOT_NAMES := ["Pastadores", "Corredores", "Ramoneadores", "Cazadores", "Voladores", "Flotadores"]
## Body length in meters of each slot on Earth; floaters are gas bags.
const EARTH_LENGTH := [2.0, 0.45, 3.2, 1.7, 0.5, 28.0]
## Which slots each chemistry fills (Biology.Chemistry order).
const SLOTS_BY_CHEMISTRY := [
	[], [0, 1, 2, 3, 4], [], [0, 1, 2, 3, 4], [0, 1, 2, 4], [5], [0, 1],
]

var slot: Slot
var exists := true
var legs := 4                             # 0 for flyers in the air, 2, 4 or 6
var length: float                         # of the body, meters
var height: float                         # of the body, meters
var width: float
var leg_length: float
var leg_thickness: float
var neck: float                           # length, meters
var head: float                           # radius, meters
var tail: float                           # length, meters
var eyes: float                           # radius, meters
var horns := 0.0                          # length, meters; 0 for none
var wingspan := 0.0                       # meters; 0 for none
var floater := false                      # a living gas bag, drifting in the clouds
var sighted := true                       # eyes, or organs that hear echoes
var shell := false                        # mineral plates over the back
var glow := Color.BLACK                   # light of its own; black for none
var speed: float                          # running speed, m/s
var herd: Vector2i                        # smallest and largest group
var coat := Color.WHITE
var belly := Color.WHITE
var stripes := 0.0                        # contrast of a pattern, 0..1
var moisture := Vector2(0.0, 1.0)         # range of habitats
var shape_seed: int


static func for_planet(p: PlanetParams) -> Array[AnimalGenome]:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed_value ^ 0xfa07a
	var result: Array[AnimalGenome] = []
	var g_force := p.gravity
	# Size: the bearable weight scales as 1/g; length as its cube root,
	# softened.
	var stature := clampf(pow(g_force, -0.45), 0.45, 2.2)
	# Heavy worlds favor more legs and wider stances.
	var heavy := smoothstep(1.2, 2.0, g_force)
	var light := 1.0 - smoothstep(0.45, 0.9, g_force)
	var cold := clampf((283.0 - p.temperature) / 30.0, -1.0, 1.0)
	var dim := clampf((5800.0 - p.star_temperature) / 2600.0, 0.0, 1.0)
	# Lift against weight: air density (about the pressure) over gravity.
	var lift := maxf(p.pressure, 0.0) / maxf(g_force, 0.05)

	# The Earth preset keeps familiar body plans, like its plants.
	var earth := p.preset_name == "Tierra"
	var ground: Array = Appearance.palette(p)
	var foliage := Appearance.foliage(p)
	var chemistry := p.chemistry
	var allowed: Array = SLOTS_BY_CHEMISTRY[chemistry]
	# Little energy, or chemistry slowed by the cold: everything moves slowly.
	var pace := clampf(Biology.pace(chemistry, p), 0.1, 1.3)
	var sighted := Biology.sighted(chemistry, p)
	var glows := Biology.glows(chemistry, p)
	var armored := chemistry == Biology.Chemistry.AMMONIA or chemistry == Biology.Chemistry.SILICON
	for slot in Slot.size():
		var g := AnimalGenome.new()
		g.slot = slot
		g.shape_seed = rng.randi()
		var variation := rng.randf_range(0.75, 1.3)
		var leg_roll := rng.randf()
		var plumpness := rng.randf_range(0.85, 1.2)
		var neck_roll := rng.randf()
		var tail_roll := rng.randf()
		var horn_roll := rng.randf()
		var hue := rng.randf()
		var pattern_roll := rng.randf()
		var trait_roll := rng.randf()
		g.length = EARTH_LENGTH[slot] * stature * variation
		# Cold: bulkier and rounder bodies keep the heat.
		var bulk := plumpness * (1.0 + 0.25 * cold)
		g.height = g.length * [0.42, 0.45, 0.42, 0.36, 0.35, 0.75][slot] * bulk
		g.width = g.length * [0.32, 0.38, 0.33, 0.26, 0.3, 0.7][slot] * bulk * (1.0 + 0.35 * heavy)
		g.leg_length = g.length * [0.55, 0.45, 0.75, 0.6, 0.25, 0.0][slot] * clampf(pow(g_force, -0.35), 0.6, 1.6)
		g.leg_thickness = g.length * [0.06, 0.07, 0.07, 0.05, 0.03, 0.01][slot] * clampf(pow(g_force, 0.5), 0.7, 1.6)

		g.legs = 4
		if leg_roll < 0.15 + 0.6 * heavy:
			g.legs = 6
		# Two legs balance poorly under a heavy weight.
		elif slot == Slot.RUNNER and leg_roll > 0.6 + 0.4 * heavy:
			g.legs = 2
		elif leg_roll > 0.92 - 0.3 * light + 0.1 * heavy:
			g.legs = 2
		if earth:
			g.legs = 2 if slot == Slot.RUNNER and leg_roll > 0.6 else 4

		g.neck = g.length * ([0.3, 0.1, 0.9, 0.2, 0.25, 0.0][slot] + 0.25 * light) * (0.6 + 0.8 * neck_roll)
		if slot == Slot.BROWSER:
			g.neck *= 1.0 - 0.5 * heavy
		g.head = g.length * [0.13, 0.17, 0.1, 0.14, 0.13, 0.08][slot]
		g.tail = g.length * [0.3, 0.4, 0.3, 0.6, 0.35, 0.8][slot] * (0.4 + tail_roll)
		g.eyes = g.head * (0.14 + 0.16 * dim)
		if (slot == Slot.GRAZER or slot == Slot.BROWSER) and horn_roll < 0.6:
			g.horns = g.head * rng.randf_range(0.8, 2.2)
		# Strides: long legs run faster, heavy worlds slower.
		g.speed = clampf(g.leg_length * 7.0 * clampf(pow(g_force, -0.25), 0.6, 1.4), 1.5, 18.0)

		g.herd = [Vector2i(5, 14), Vector2i(1, 4), Vector2i(2, 6), Vector2i(1, 2), Vector2i(6, 16), Vector2i(3, 9)][slot]
		g.moisture = [Vector2(0.15, 0.6), Vector2(0.2, 1.0), Vector2(0.45, 1.0), Vector2(0.15, 0.8), Vector2(0.15, 1.0),
			Vector2(0.0, 1.0)][slot]

		if slot == Slot.FLYER:
			g.exists = lift > 0.35
			g.legs = 2
			# Thin air or strong gravity need longer wings for the same weight.
			g.wingspan = g.length * clampf(2.2 * sqrt(1.0 / maxf(lift, 0.05)), 1.6, 5.0)
			g.speed = clampf(10.0 * sqrt(g_force / maxf(p.pressure, 0.05)), 5.0, 25.0)

		if slot == Slot.FLOATER:
			g.floater = true
			g.legs = 0
			g.wingspan = 0.0
			g.height = g.length * 0.75
			g.width = g.length * 0.7
			g.neck = 0.0
			g.horns = 0.0
			g.tail = g.length * rng.randf_range(0.5, 1.1)    # tendrils
			g.speed = 4.0
		g.exists = g.exists and slot in allowed
		g.speed *= pace
		g.sighted = sighted
		if not sighted:
			g.eyes = 0.0
		g.shell = (armored or heavy > 0.6) and trait_roll < 0.75 and not g.floater and slot != Slot.FLYER
		if chemistry == Biology.Chemistry.SILICON and g.legs < 6:
			g.legs = 6 if trait_roll < 0.6 else 8
		if glows:
			g.glow = Color.from_hsv(fposmod(0.45 + hue * 0.5, 1.0), 0.8, 1.0)

		# Camouflage from the ground and the plants; cold coats go pale, a dim
		# star makes them dark.
		var base: Color = (ground[2] as Color).lerp(foliage, [0.25, 0.5, 0.55, 0.3, 0.2, 0.0][slot])
		base = Color.from_hsv(fposmod(base.h + (hue - 0.5) * 0.15, 1.0), clampf(base.s * 0.9, 0.05, 0.7),
			clampf(base.v * (1.0 + 0.35 * maxf(cold, 0.0) - 0.35 * dim), 0.08, 0.9))
		if slot == Slot.FLYER and hue > 0.7:
			# Some flyers show off instead.
			base = Color.from_hsv(hue, 0.6, 0.7)
		if g.floater:
			# Translucent-looking bags, tinted by what they absorb.
			base = Color.from_hsv(fposmod(0.08 + hue * 0.3, 1.0), 0.35, 0.75)
		elif chemistry == Biology.Chemistry.SILICON:
			base = Color.from_hsv(fposmod(0.5 + hue * 0.4, 1.0), 0.25, 0.55)
		g.coat = base
		g.belly = base.lightened(0.35)
		g.stripes = 0.0 if pattern_roll < 0.5 else rng.randf_range(0.2, 0.6)
		result.append(g)
	return result


func describe() -> String:
	if not exists:
		return "no pueden volar aquí"
	var size := "%.1f m" % length if length < 10.0 else "%.0f m" % length
	var body := "%d patas" % legs
	if wingspan > 0.0:
		body = "alas de %.1f m" % wingspan
	elif floater:
		body = "globos con tentáculos"
	if not sighted:
		body += ", ciegos (ecos)"
	if shell:
		body += ", caparazón"
	if glow != Color.BLACK:
		body += ", luminiscentes"
	var group := "solitarios" if herd.y <= 1 else ("parejas" if herd.y == 2 else "grupos de %d-%d" % [herd.x, herd.y])
	var extra := ", cuernos" if horns > 0.0 else ""
	return "%s, %s%s, %s" % [size, body, extra, group]
