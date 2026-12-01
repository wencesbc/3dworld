class_name PlantGenome
## The species of a planet. Each ecological slot (cold, temperate, tropical and
## dry trees, bushes, ground cover) gets a body plan and measures that follow
## from gravity, air, starlight and rotation, plus chance from the seed.

enum Form { TIERS, CROWN, UMBRELLA, PALM, CAPS, SPIRES, ORBS, COLUMNS, CUSHION, TUFT, FRONDS, CRYSTAL, MOUND, MAT }

const FORM_NAMES := ["coníferas", "de copa ramificada", "parasol", "palmas", "sombrillas fúngicas",
	"agujas", "de bulbos", "columnas carnosas", "cojines", "de briznas", "frondas",
	"cristales", "estromatolitos", "tapetes"]
const SLOT_NAMES := ["Frío", "Templado", "Tropical", "Árido", "Arbustos", "Suelo"]
## Height in meters of each slot on Earth.
const EARTH_HEIGHT := [12.5, 9.5, 17.0, 6.8, 1.1, 0.42]

var form: Form
var height: float                         # meters
var spread: float                         # crown radius, meters
var trunk: float                          # radius at the foot, meters
var branches: int
var leaf: float                           # size of leaf sprays, relative
var tint := Color.WHITE                   # multiplies the foliage color of the planet
var bark := Color(0.29, 0.20, 0.13)
var shape_seed: int


## One genome per slot, in the order of PlantMeshes.Kind.
static func for_planet(p: PlanetParams) -> Array[PlantGenome]:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed_value ^ 0x6e6e
	var earth := p.preset_name == "Tierra"

	# Weight limits height; thick moving air favors low plants.
	var stature := clampf(pow(p.gravity, -0.75), 0.25, 2.8) * clampf(pow(maxf(p.pressure, 0.2), -0.12), 0.75, 1.2)
	# Dim light asks for large leaves.
	var dim := clampf((5800.0 - p.star_temperature) / 2600.0, 0.0, 1.0)
	var bark_color := Color(0.29, 0.20, 0.13)
	if not earth:
		bark_color = Color.from_hsv(rng.randf(), rng.randf_range(0.15, 0.55), rng.randf_range(0.18, 0.45))

	var result: Array[PlantGenome] = []
	for slot in 6:
		var g := PlantGenome.new()
		g.shape_seed = rng.randi()
		var chosen := _choose_form(slot, p, dim, rng)
		chosen = _chemistry_form(slot, p.chemistry, chosen, rng.randf())
		var variation := rng.randf_range(0.7, 1.35)
		var width := rng.randf_range(0.75, 1.3)
		var count := rng.randi_range(3, 7)
		var hue := Vector3(rng.randf_range(0.7, 1.3), rng.randf_range(0.8, 1.2), rng.randf_range(0.7, 1.35))
		if earth:
			chosen = [Form.TIERS, Form.CROWN, Form.CROWN, Form.UMBRELLA, Form.CUSHION, Form.TUFT][slot]
			variation = 1.0
			width = 1.0
			count = [8, 4, 5, 3, 3, 11][slot]
			hue = Vector3.ONE
		g.form = chosen
		# Gravity matters less to something already near the ground.
		var effect := stature if slot < 4 else lerpf(1.0, stature, 0.6)
		g.height = EARTH_HEIGHT[slot] * effect * variation
		# Heavy worlds grow wide and stout, light ones slender.
		var squat := clampf(pow(p.gravity, 0.45), 0.6, 1.7)
		g.spread = g.height * [0.25, 0.37, 0.28, 0.65, 0.85, 0.5][slot] * squat * width
		g.trunk = g.height * [0.022, 0.038, 0.032, 0.048, 0.04, 0.0][slot] * squat
		if g.form == Form.MAT:
			g.height = 0.06 * variation
			g.spread = 0.9 * width
		elif g.form == Form.MOUND:
			g.spread = g.height * 0.9 * width
		elif g.form == Form.CRYSTAL:
			g.spread *= 0.55
		if g.form == Form.CAPS:
			g.spread *= 1.15
		elif g.form == Form.SPIRES or g.form == Form.COLUMNS:
			g.spread *= 0.65
		g.branches = count
		g.leaf = 1.0 + 0.7 * dim
		g.tint = Color(hue.x, hue.y, hue.z)
		g.bark = bark_color
		result.append(g)
	return result


## Forms that fit a chemistry other than carbon and oxygen. `roll` is drawn
## either way, so the draws of the seed do not shift.
static func _chemistry_form(slot: int, chemistry: int, chosen: Form, roll: float) -> Form:
	match chemistry:
		Biology.Chemistry.ANAEROBIC:
			# Only microbes: mats, and the mounds they build in shallow water.
			return Form.MOUND if slot == 4 else Form.MAT
		Biology.Chemistry.SILICON:
			return Form.CRYSTAL
		Biology.Chemistry.AMMONIA:
			# Caps and bulbs catch the little light; no conifers.
			if chosen == Form.TIERS or chosen == Form.PALM:
				return [Form.CAPS, Form.ORBS, Form.UMBRELLA][int(roll * 2.99)]
		Biology.Chemistry.METHANE:
			# Slow cold growth: thin spires and bulbs.
			if slot < 4 and roll < 0.7:
				return [Form.SPIRES, Form.ORBS, Form.COLUMNS][int(roll / 0.7 * 2.99)]
	return chosen


static func _choose_form(slot: int, p: PlanetParams, dim: float, rng: RandomNumberGenerator) -> Form:
	if slot == 5:
		return Form.TUFT if rng.randf() < 0.65 else (Form.FRONDS if rng.randf() < 0.5 else Form.CUSHION)
	if slot == 4:
		return [Form.CUSHION, Form.FRONDS, Form.ORBS, Form.COLUMNS, Form.CUSHION][rng.randi_range(0, 4)]

	# Weight of each tree body plan.
	var weights := {Form.TIERS: 1.0, Form.CROWN: 1.4, Form.UMBRELLA: 0.7, Form.PALM: 0.6,
		Form.CAPS: 0.6, Form.SPIRES: 0.5, Form.ORBS: 0.5, Form.COLUMNS: 0.3}
	if slot == 0:
		weights[Form.TIERS] += 1.8
		weights[Form.PALM] *= 0.2
	elif slot == 3:
		weights[Form.COLUMNS] += 1.8
		weights[Form.UMBRELLA] += 0.8
	elif slot == 2:
		weights[Form.PALM] += 0.8
	# High gravity cannot hold thin tall bodies; low gravity invites them.
	var heavy := smoothstep(1.1, 1.8, p.gravity)
	var light := 1.0 - smoothstep(0.5, 0.95, p.gravity)
	for tall in [Form.PALM, Form.SPIRES, Form.ORBS]:
		weights[tall] *= (1.0 - 0.95 * heavy) * (1.0 + 2.0 * light)
	for low in [Form.CAPS, Form.UMBRELLA]:
		weights[low] *= 1.0 + 1.5 * heavy
	# Broad catchers under dim light, or under a star that never moves.
	weights[Form.CAPS] *= 1.0 + 2.0 * dim
	weights[Form.UMBRELLA] *= 1.0 + 2.0 * dim + (3.0 if p.tidally_locked else 0.0)

	var total := 0.0
	for form_key in weights:
		total += weights[form_key]
	var roll := rng.randf() * total
	for form_key in weights:
		roll -= weights[form_key]
		if roll <= 0.0:
			return form_key
	return Form.CROWN


func describe() -> String:
	var size := "%.0f m" % height if height >= 2.0 else "%.1f m" % height
	return "%s, %s" % [FORM_NAMES[form], size]
