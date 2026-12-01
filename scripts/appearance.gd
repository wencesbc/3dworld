class_name Appearance
## Colors of a planet, derived from its physics. Feeds the shaders.

## Ground palettes, from low to high.
const GREY := [Color(0.22, 0.21, 0.20), Color(0.37, 0.35, 0.33), Color(0.50, 0.48, 0.46), Color(0.68, 0.66, 0.63)]
const RUST := [Color(0.35, 0.18, 0.11), Color(0.58, 0.32, 0.18), Color(0.67, 0.45, 0.28), Color(0.76, 0.62, 0.48)]
const SCORCHED := [Color(0.24, 0.14, 0.08), Color(0.44, 0.28, 0.13), Color(0.60, 0.42, 0.22), Color(0.72, 0.57, 0.36)]
const ORGANIC := [Color(0.20, 0.13, 0.07), Color(0.40, 0.27, 0.13), Color(0.55, 0.40, 0.20), Color(0.67, 0.53, 0.32)]
const FROZEN := [Color(0.45, 0.52, 0.60), Color(0.65, 0.70, 0.76), Color(0.79, 0.82, 0.86), Color(0.93, 0.95, 0.97)]
const BARREN := [Color(0.27, 0.23, 0.18), Color(0.47, 0.39, 0.27), Color(0.50, 0.40, 0.32), Color(0.62, 0.58, 0.55)]
const LIVING := [Color(0.36, 0.29, 0.19), Color(0.47, 0.39, 0.26), Color(0.48, 0.37, 0.27), Color(0.50, 0.46, 0.43)]


static func palette(p: PlanetParams) -> Array:
	if p.atmosphere == PlanetPhysics.Atmosphere.NITROGEN_METHANE:
		return ORGANIC
	if p.ice_world:
		return FROZEN
	if p.water_life():
		return LIVING
	if p.temperature > 500.0:
		return SCORCHED
	if p.atmosphere == PlanetPhysics.Atmosphere.NONE:
		return GREY
	if p.atmosphere == PlanetPhysics.Atmosphere.THIN_CO2:
		return RUST
	return BARREN


static func sky_color(p: PlanetParams) -> Color:
	var air: Color
	match p.atmosphere:
		PlanetPhysics.Atmosphere.NITROGEN_OXYGEN:
			air = Color(0.35, 0.60, 1.0)
		PlanetPhysics.Atmosphere.NITROGEN_CO2:
			air = Color(0.55, 0.66, 0.85)
		PlanetPhysics.Atmosphere.THIN_CO2:
			air = Color(0.80, 0.58, 0.40)
		PlanetPhysics.Atmosphere.DENSE_CO2:
			air = Color(0.90, 0.72, 0.40)
		PlanetPhysics.Atmosphere.NITROGEN_METHANE:
			air = Color(0.80, 0.52, 0.22)
		_:
			air = Color.BLACK
	return air * PlanetPhysics.star_color(p.star_temperature)


## Leaf color. Plants adapt their pigments to the light of their star.
static func foliage(p: PlanetParams) -> Color:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed_value ^ 0x1eaf
	var roll := rng.randf_range(-1.0, 1.0)
	if p.preset_name == "Tierra":
		return Color(0.20, 0.38, 0.12)
	if p.chemistry != Biology.Chemistry.OXYGEN and p.chemistry != Biology.Chemistry.NONE:
		return Biology.pigment(p.chemistry, p, roll)
	if p.star_temperature < 3900.0:
		# Dim red light: dark, from purple to deep red.
		return Color.from_hsv(fposmod(0.93 + 0.09 * roll, 1.0), 0.65, 0.30)
	if p.star_temperature < 5300.0:
		return Color.from_hsv(0.19 + 0.07 * roll, 0.70, 0.36)
	if p.star_temperature < 7000.0:
		return Color.from_hsv(0.28 + 0.06 * roll, 0.66, 0.38)
	# Strong blue light: bluish greens.
	return Color.from_hsv(0.41 + 0.07 * roll, 0.55, 0.40)


## Color of loose rocks, from the ground palette.
static func rock(p: PlanetParams) -> Color:
	var colors := palette(p)
	if p.water_life():
		return Color(0.45, 0.42, 0.38)
	return colors[1].lerp(colors[2], 0.35) * 0.92


## How visible the air is, 0..1.
static func air_density(p: PlanetParams) -> float:
	if p.pressure <= 0.0:
		return 0.0
	return clampf((log(p.pressure) / log(10.0) + 3.2) / 2.4, 0.0, 1.0)


## How much the clouds or haze hide the surface from space, 0..1.
static func veil(p: PlanetParams) -> float:
	if p.atmosphere == PlanetPhysics.Atmosphere.NITROGEN_METHANE:
		return clampf(p.pressure * 0.45, 0.0, 0.75)
	return 0.9 * smoothstep(3.0, 50.0, p.pressure)


static func as_vector(color: Color) -> Vector3:
	return Vector3(color.r, color.g, color.b)


## Sets the uniforms of atmosphere.gdshaderinc. Scattering coefficients are per
## meter at the surface.
static func apply_atmosphere(material: ShaderMaterial, p: PlanetParams) -> void:
	var gas := Vector3(5.8e-6, 13.5e-6, 33.1e-6)
	# Gas density follows pressure over temperature; thick air is capped, the
	# veil takes over.
	gas *= minf(p.pressure, 2.5) * 288.0 / maxf(p.temperature, 150.0)
	var scale_height := clampf(8500.0 * p.temperature / 288.0 / p.gravity, 6000.0, 40000.0)
	var dust := Vector3(3.0e-6, 3.0e-6, 3.0e-6)
	var absorb := Vector3(4.0e-7, 4.0e-7, 4.0e-7)
	var forward := Vector3(0.76, 0.76, 0.76)
	var dust_height := 1200.0
	match p.atmosphere:
		PlanetPhysics.Atmosphere.THIN_CO2:
			# Rusty dust: a butterscotch sky and a blue halo around a low star.
			dust = Vector3(2.4e-5, 1.7e-5, 1.1e-5)
			absorb = Vector3(1.0e-6, 6.0e-6, 1.3e-5)
			forward = Vector3(0.55, 0.65, 0.80)
			dust_height = scale_height
		PlanetPhysics.Atmosphere.DENSE_CO2:
			gas *= 0.25
			dust = Vector3(4.0e-5, 3.2e-5, 1.8e-5)
			absorb = Vector3(2.0e-6, 7.0e-6, 2.2e-5)
			forward = Vector3(0.6, 0.6, 0.6)
			dust_height = scale_height
		PlanetPhysics.Atmosphere.NITROGEN_METHANE:
			gas *= 0.15
			dust = Vector3(2.4e-5, 1.4e-5, 5.0e-6)
			absorb = Vector3(3.0e-6, 1.0e-5, 2.4e-5)
			forward = Vector3(0.55, 0.55, 0.55)
			dust_height = scale_height * 0.8
		PlanetPhysics.Atmosphere.NONE:
			gas = Vector3.ZERO
			dust = Vector3.ZERO
			absorb = Vector3.ZERO
	material.set_shader_parameter("atmo_rayleigh", gas)
	material.set_shader_parameter("atmo_mie", dust)
	material.set_shader_parameter("atmo_absorb", absorb)
	material.set_shader_parameter("atmo_g", forward)
	material.set_shader_parameter("atmo_rayleigh_height", scale_height)
	material.set_shader_parameter("atmo_mie_height", dust_height)
	material.set_shader_parameter("atmo_top", maxf(scale_height, dust_height) * 8.0)
	var star := PlanetPhysics.star_color(p.star_temperature).srgb_to_linear()
	material.set_shader_parameter("star_light", as_vector(star))


## Share of the sky covered by clouds. Thick hazes are drawn by `veil`.
static func cloud_cover(p: PlanetParams) -> float:
	match p.atmosphere:
		PlanetPhysics.Atmosphere.NITROGEN_OXYGEN, PlanetPhysics.Atmosphere.NITROGEN_CO2:
			if p.liquid == PlanetPhysics.Liquid.WATER:
				return 0.2 + 0.32 * p.water_coverage
			return 0.2
		PlanetPhysics.Atmosphere.THIN_CO2:
			return 0.12
	return 0.0


static func cloud_height(p: PlanetParams) -> float:
	return clampf(8000.0 / sqrt(p.gravity), 5000.0, 22000.0)


## Height over the datum of the base of the clouds near the ground.
static func cloud_base(terrain: Terrain) -> float:
	var lowlands := maxf(terrain.height_quantile(0.6), terrain.sea_level if terrain.water_enabled else -1.0e9)
	return lowlands + clampf(2200.0 / sqrt(terrain.params.gravity), 1500.0, 7000.0)


## Color of the murk under the surface.
static func liquid_fog(p: PlanetParams) -> Color:
	if p.liquid == PlanetPhysics.Liquid.METHANE:
		return Color(0.10, 0.06, 0.02)
	if p.liquid == PlanetPhysics.Liquid.AMMONIA:
		return Color(0.05, 0.13, 0.15)
	return Color(0.02, 0.20, 0.28)


## Sets the uniforms declared in surface.gdshaderinc.
static func apply(material: ShaderMaterial, terrain: Terrain) -> void:
	var p := terrain.params
	var colors := palette(p)
	for i in 4:
		# As a vector: Godot converts a Color to linear, and the shaders do that
		# themselves.
		material.set_shader_parameter("ground_%d" % i, as_vector(colors[i]))
	material.set_shader_parameter("height_low", terrain.height_quantile(0.03))
	material.set_shader_parameter("height_high", terrain.height_quantile(0.998))
	material.set_shader_parameter("living", p.is_living())
	var window := p.life_window()
	material.set_shader_parameter("life_min", window.x)
	material.set_shader_parameter("life_max", window.y)
	material.set_shader_parameter("foliage", as_vector(foliage(p)))
	material.set_shader_parameter("liquid", p.liquid)
	material.set_shader_parameter("river_map", terrain.river_texture())
	material.set_shader_parameter("temperature", p.temperature)
	material.set_shader_parameter("temperature_contrast", p.temperature_contrast)
	material.set_shader_parameter("lapse_rate", p.lapse_rate())
	material.set_shader_parameter("tidally_locked", p.tidally_locked)
	# Frost of water, or of carbon dioxide in cold thin air.
	var frost := 0.0
	if p.liquid == PlanetPhysics.Liquid.WATER or p.liquid == PlanetPhysics.Liquid.ICE:
		frost = 261.0
	elif p.liquid == PlanetPhysics.Liquid.AMMONIA:
		frost = 196.0
	elif p.atmosphere == PlanetPhysics.Atmosphere.THIN_CO2:
		frost = 170.0
	material.set_shader_parameter("frost_point", frost)
