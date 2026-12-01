extends Node3D

const DEFAULT_SEED := 1
## Required by the license: keep it visible. See LICENSE.md.
const CREDIT := "3dworld by Wenceslao Bernardez (ValaV) - github.com/wencesbc/3dworld"

var planet: Planet
var vegetation: Vegetation
var fauna: Fauna
var camera: OrbitCamera
var street: StreetView
var long_press: LongPress
var clock := SunClock.new()
var weather := Weather.new()
var relief := ReliefShadow.new()
var precipitation: Precipitation
var minimap: Minimap
var environment: Environment
var walking := false
var hud: Label
var seed_edit: LineEdit
var preset_list: OptionButton
var life_list: OptionButton               # which chemistry J looks for
var info_panel: TabContainer             # Sistema, Planeta, Vida, Controles
var sky_material: ShaderMaterial
var system_label: Label
var planet_label: Label
var life_label: Label
var controls_label: Label

var _toggles := {"show_graticule": false, "show_lod": false, "show_colors": true}
var _exaggerate := true
var _biome := ""
var _weather_settled := false
var _weather_spot := Vector2.ZERO
var _atmosphere := true
var _clouds := true
## 0: real star at ground level and headlight on the map, 1: real everywhere,
## 2: headlight everywhere.
var _sun_mode := 0
## 0 visible, 1 thermal infrared, 2 echoes (see spectrum.gdshaderinc).
var _spectrum := 0
const SPECTRUM_NAMES := ["visible", "infrarrojo térmico", "ecos"]
var _seed_text := ""
var _notice := ""                         # shown on the HUD for a while
var _notice_until := 0


func _ready() -> void:
	if not ClassDB.class_exists("CSharpScript"):
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		set_process_unhandled_key_input(false)
		_report_missing_dotnet()
		return
	RenderingServer.set_debug_generate_wireframes(true)

	environment = Environment.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/sky.gdshader")
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	# The sky is only looked at, never used for lighting.
	environment.sky.radiance_size = Sky.RADIANCE_SIZE_32
	environment.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky.sky_material = sky_material
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	planet = Planet.new()
	add_child(planet)

	vegetation = Vegetation.new()
	add_child(vegetation)

	fauna = Fauna.new()
	fauna.planet = planet
	add_child(fauna)

	camera = OrbitCamera.new()
	add_child(camera)

	precipitation = Precipitation.new()
	add_child(precipitation)

	street = StreetView.new()
	street.planet = planet
	street.set_process_unhandled_input(false)
	add_child(street)

	_build_interface()

	var seed_text := str(DEFAULT_SEED)
	var preset := "Tierra"
	var view := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			seed_text = argument.trim_prefix("--seed=")
			preset = ""
		elif argument.begins_with("--preset="):
			preset = argument.trim_prefix("--preset=")
		elif argument.begins_with("--view="):
			view = argument.trim_prefix("--view=")
	if view.is_empty() or not apply_view_code(view):
		generate(seed_text, preset)


## The terrain generator is C#: the standard Godot build cannot run it.
func _report_missing_dotnet() -> void:
	var message := "Este proyecto necesita Godot .NET (la versión estándar no ejecuta C#).\n" \
		+ "Descárgala en https://godotengine.org/download (\".NET\")\n" \
		+ "En Arch/CachyOS: paquete godot-mono, se ejecuta con 'godot-mono'."
	push_error(message)
	var label := Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	layer.add_child(label)
	add_child(layer)
	if DisplayServer.get_name() == "headless":
		get_tree().quit(1)


## A seed can be a number or any text. `preset` fixes the physics of a real
## body; empty derives everything from the seed.
func generate(seed_text: String, preset := "") -> void:
	seed_text = seed_text.strip_edges()
	if seed_text.is_empty():
		seed_text = str(DEFAULT_SEED)
	var value := seed_text.to_int() if seed_text.is_valid_int() else seed_text.hash()
	if walking:
		leave_ground()
	_seed_text = seed_text
	var terrain := Terrain.new(PlanetParams.from_seed(value, preset))
	planet.generate(terrain)
	camera.terrain = terrain
	camera.target_range = home_range()
	camera.distance = camera.target_range
	camera.snap_to_ground()
	clock.reset(terrain.params, camera.lon)
	weather.reset(terrain)
	_weather_settled = false
	minimap.set_planet(terrain)
	vegetation.set_planet(terrain)
	fauna.set_planet(terrain)
	relief.set_planet(terrain)
	seed_edit.text = seed_text
	for i in preset_list.item_count:
		if preset_list.get_item_text(i) == preset or (preset.is_empty() and i == 0):
			preset_list.select(i)
	_apply_atmosphere(terrain.params)
	_update_params()


## Code that reproduces the current view: see ViewCode.
func view_code() -> String:
	var n := ViewCode.number
	var terrain := planet.terrain
	var size := get_viewport().get_visible_rect().size
	var fields := [
		["seed", _seed_text],
		["preset", terrain.params.preset_name],
		["mode", "walk" if walking else "map"],
	]
	if walking:
		fields.append_array([
			["lat", n.call(rad_to_deg(street.lat), 7)],
			["lon", n.call(rad_to_deg(street.lon), 7)],
			["head", n.call(rad_to_deg(street.heading), 2)],
			["pitch", n.call(rad_to_deg(street.pitch), 2)],
			["eye", n.call(street.eye_height, 2)],
			["dive", n.call(street.dive, 2)],
			["fov", n.call(street.fov, 1)],
		])
	else:
		fields.append_array([
			["lat", n.call(rad_to_deg(camera.target_lat), 7)],
			["lon", n.call(rad_to_deg(camera.target_lon), 7)],
			["range", n.call(camera.target_range, 1)],
			["head", n.call(rad_to_deg(camera.heading), 2)],
			["tilt", n.call(rad_to_deg(camera.tilt), 2)],
		])
	fields.append_array([
		["hours", n.call(clock.hours, 4)],
		["season", n.call(clock.season_offset, 5)],
		["sunlon", n.call(clock.start_longitude, 6)],
		["rate", clock.rate_index],
		["sea", n.call(terrain.sea_level, 1)],
		["light", _sun_mode],
		["vision", _spectrum],
		["weather", weather.forced],
		["wet", n.call(weather.ground_wet, 3)],
		["snowfall", n.call(weather.ground_snow, 3)],
		["on", ViewCode.flags({
			"w": terrain.water_enabled, "a": _atmosphere, "c": _clouds,
			"k": vegetation.visible, "z": fauna.visible, "x": _exaggerate,
			"o": _toggles["show_colors"], "g": _toggles["show_graticule"], "l": _toggles["show_lod"],
			"f": get_viewport().debug_draw == Viewport.DEBUG_DRAW_WIREFRAME,
			"i": info_panel.visible, "m": minimap.visible,
		})],
		["win", "%dx%d" % [size.x, size.y]],
		["os", OS.get_name()],
	])
	return ViewCode.encode(fields)


## Restores a view from view_code(). False if `code` is not one.
func apply_view_code(code: String) -> bool:
	var f := ViewCode.decode(code)
	if f.is_empty():
		return false
	var num := func(key: String, default: float) -> float:
		return float(f[key]) if f.has(key) else default
	generate(f.get("seed", str(DEFAULT_SEED)), f.get("preset", ""))
	var terrain := planet.terrain

	if f.has("hours"):
		clock.hours = num.call("hours", 0.0)
		clock.season_offset = num.call("season", 0.0)
		clock.start_longitude = num.call("sunlon", clock.start_longitude)
	clock.rate_index = clampi(int(num.call("rate", clock.rate_index)), 0, SunClock.RATES.size() - 1)
	_sun_mode = clampi(int(num.call("light", _sun_mode)), 0, 2)
	_set_spectrum(clampi(int(num.call("vision", 0)), 0, 2))
	weather.forced = clampi(int(num.call("weather", 0)), 0, Weather.FORCED_NAMES.size() - 1)
	# Kept by the first weather update, which only adds what is falling.
	weather.ground_wet = clampf(num.call("wet", 0.0), 0.0, 1.0)
	weather.ground_snow = clampf(num.call("snowfall", 0.0), 0.0, 1.0)
	if f.has("on"):
		var on: String = f["on"]
		terrain.water_enabled = "w" in on and terrain.params.liquid != PlanetPhysics.Liquid.NONE
		_atmosphere = "a" in on
		_clouds = "c" in on
		vegetation.visible = "k" in on
		# Codes from before there were animals show them.
		fauna.visible = "z" in on or not f.has("snowfall")
		_exaggerate = "x" in on
		_set_toggle("show_colors", "o" in on)
		_set_toggle("show_graticule", "g" in on)
		_set_toggle("show_lod", "l" in on)
		get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if "f" in on else Viewport.DEBUG_DRAW_DISABLED
		info_panel.visible = "i" in on
		minimap.visible = "m" in on
	if f.has("sea"):
		change_sea_level(num.call("sea", terrain.sea_level) - terrain.sea_level)

	var lat := deg_to_rad(num.call("lat", 25.0) as float)
	var lon := deg_to_rad(num.call("lon", -10.0) as float)
	var heading: float = num.call("head", 0.0)
	if f.get("mode", "map") == "walk":
		camera.jump_to(rad_to_deg(lat), rad_to_deg(lon), 3000.0, 55.0, heading)
		walking = true
		street.enter(lat, lon, deg_to_rad(heading))
		street.pitch = deg_to_rad(num.call("pitch", 0.0))
		street.eye_height = clampf(num.call("eye", StreetView.EYE_HEIGHT), StreetView.EYE_HEIGHT, StreetView.MAX_EYE_HEIGHT)
		street.dive = maxf(num.call("dive", 0.0), 0.0)
		street.fov = clampf(num.call("fov", StreetView.DEFAULT_FOV), 15.0, 90.0)
		_activate(street, camera)
	else:
		var range_m: float = clampf(num.call("range", home_range()), OrbitCamera.MIN_RANGE, OrbitCamera.MAX_RANGE)
		camera.jump_to(rad_to_deg(lat), rad_to_deg(lon), range_m, num.call("tilt", 0.0), heading)
	_weather_settled = false
	_update_params()
	return true


## Copies the view code to the clipboard and the console.
func copy_view_code() -> void:
	var code := view_code()
	print("Código de vista: ", code)
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(code)
		_show_notice("Código de vista copiado al portapapeles")
	else:
		_show_notice("Código de vista en la consola")


func _show_notice(text: String) -> void:
	_notice = text
	_notice_until = Time.get_ticks_msec() + 3000


## Distance from which the whole planet fits on screen.
func home_range() -> float:
	return planet.terrain.a * 2.8


func _apply_atmosphere(p: PlanetParams) -> void:
	var sky := Appearance.sky_color(p)
	var star := PlanetPhysics.star_color(p.star_temperature)
	planet.material.set_shader_parameter("sky_color", sky)
	planet.material.set_shader_parameter("sun_color", Appearance.as_vector(star))
	vegetation.set_parameter("sky_color", sky)
	fauna.material.set_shader_parameter("sky_color", sky)
	vegetation.set_parameter("sun_color", Appearance.as_vector(star))
	fauna.material.set_shader_parameter("sun_color", Appearance.as_vector(star))
	for material in _air_materials():
		Appearance.apply_atmosphere(material, p)
		material.set_shader_parameter("water_fog", Appearance.liquid_fog(p))
		material.set_shader_parameter("cloud_height", Appearance.cloud_height(p))
		material.set_shader_parameter("equator_radius", planet.terrain.a)
		material.set_shader_parameter("polar_squash", planet.terrain.a / planet.terrain.b)
	sky_material.set_shader_parameter("sun_color", star)
	# Apparent size of the star, which is 0.27 degrees of radius from Earth.
	sky_material.set_shader_parameter("sun_radius", 0.00465 * p.star_radius / p.distance)
	var moon_colors := PackedVector4Array()
	for moon: Satellites.Moon in p.moons:
		var albedo := moon.color.srgb_to_linear()
		moon_colors.append(Vector4(albedo.r, albedo.g, albedo.b, 1.0))
	moon_colors.resize(Satellites.MAX_MOONS)
	for material in [planet.material, sky_material]:
		material.set_shader_parameter("moon_count", p.moons.size())
		material.set_shader_parameter("moon_color", moon_colors)
		material.set_shader_parameter("ring_inner", p.ring_inner)
		material.set_shader_parameter("ring_outer", p.ring_outer)
		material.set_shader_parameter("ring_opacity", p.ring_opacity)
		material.set_shader_parameter("ring_color", Appearance.as_vector(p.ring_color.srgb_to_linear()))
		material.set_shader_parameter("ring_seed", p.ring_seed)
		material.set_shader_parameter("ring_planet_radius", planet.terrain.a)


## Materials that see through the air.
func _air_materials() -> Array:
	return [planet.material, sky_material, fauna.material] + vegetation.materials()


## Fixed facts about the planet: refreshed when it or the sea level changes.
func _update_params() -> void:
	var terrain := planet.terrain
	var p := terrain.params
	var title := p.preset_name if not p.preset_name.is_empty() else "Planeta " + _seed_text
	system_label.text = p.describe_system()
	var surface: String = PlanetPhysics.LIQUID_NAMES[p.liquid]
	if terrain.water_enabled:
		surface += "   %.0f %% de la superficie   Nivel: %+.0f m" % [terrain.water_coverage() * 100.0, terrain.sea_level]
	elif p.liquid != PlanetPhysics.Liquid.NONE:
		surface += " (oculto)"
	planet_label.text = "\n".join([
		title.to_upper(), "",
		p.describe_planet(), "",
		"SUPERFICIE", surface,
		"Relieve: de %.0f a %+.0f m" % [terrain.height_quantile(0.0), terrain.height_quantile(1.0)],
	])


## What changes as the view moves: the open tab that depends on it.
func _update_panel() -> void:
	if not info_panel.visible or planet.terrain == null:
		return
	match info_panel.current_tab:
		2:
			life_label.text = _describe_life()
		3:
			controls_label.text = _describe_controls()


func _describe_life() -> String:
	var p := planet.terrain.params
	var lines := [Biology.describe(p.chemistry, p)]
	if p.chemistry == Biology.Chemistry.NONE:
		return "\n".join(lines)
	if p.is_living():
		lines.append_array(["", "AQUÍ", "%s" % _biome,
			"Plantas cerca: %d   Animales cerca: %d" % [vegetation.plant_count, fauna.animal_count],
			"", "PLANTAS"])
		for slot in vegetation.genomes.size():
			lines.append("%s: %s" % [PlantGenome.SLOT_NAMES[slot], vegetation.genomes[slot].describe()])
	else:
		lines.append_array(["", "Flotadores cerca: %d (baja hacia las nubes para verlos)" % fauna.animal_count])
	lines.append("")
	lines.append(fauna.describe())
	if not vegetation.visible:
		lines.append_array(["", "(plantas ocultas: K)"])
	if not fauna.visible:
		lines.append_array(["", "(animales ocultos: 9)"])
	return "\n".join(lines)


func _describe_controls() -> String:
	var lines: Array
	if walking:
		lines = [
			"A PIE",
			"Arrastrar: mirar   Rueda/pellizco: zoom",
			"WASD o flechas: andar (Shift rápido)",
			"Q/E girar   X/Z subir/bajar (Z en el agua: bucear)",
			"Clic largo: ir a ese punto   N mirar al norte",
			"Esc volver al mapa",
		]
	else:
		lines = [
			"MAPA",
			"Arrastrar o WASD: mover   Rueda/pellizco o Z/X: zoom",
			"Clic derecho o Shift+arrastrar, Q/E: girar/inclinar",
			"Clic largo: bajar al suelo   Doble clic: acercar",
			"N norte   H vista inicial",
		]
	lines.append_array([
		"",
		"PLANETA",
		"R aleatorio   J con vida",
		", / . bajar o subir el mar (Shift ×10)   B ocultar agua",
		"",
		"TIEMPO",
		"1/2 más lento o rápido   3 pausa   4/5 hora",
		"6/7 estación   Y mediodía aquí   8 clima   U tipo de luz",
		"",
		"VISTA",
		"T atmósfera   O nubes   K plantas   9 animales   C colores",
		"V relieve exagerado   G retícula   L LOD   F malla",
		"M miniglobo (clic: viajar, brújula: norte)",
		"0 visión: visible, infrarrojo térmico, ecos",
		"I mostrar/ocultar panel   Tab cambiar pestaña",
		"",
		"INFORMAR DE UN ERROR",
		"P copia un código con la semilla, posición, vista y hora.",
		"Pegándolo en Semilla se vuelve exactamente aquí.",
	])
	return "\n".join(lines)


## Raises or lowers the sea, within a range around the seed value.
func change_sea_level(meters: float) -> void:
	var terrain := planet.terrain
	if terrain.params.liquid == PlanetPhysics.Liquid.NONE:
		return
	var base := terrain.initial_sea_level
	terrain.sea_level = clampf(terrain.sea_level + meters, base - Planet.SEA_RANGE, base + Planet.SEA_RANGE)
	_update_params()


func _process(delta: float) -> void:
	var view: Camera3D = street if walking else camera
	clock.advance(delta)
	view.update_camera(delta)
	planet.underwater = walking and street.water_depth > 0.0 and planet.terrain.water_enabled
	planet.update_view(view.eye, -view.basis.z)
	# Plants are drawn in rings around the eye; on the map, only close to the
	# point it looks at.
	var clearance: float = view.ground_clearance if walking else camera.distance
	# On the map the camera looks at things about its distance away.
	var reach: float = view.ground_clearance if walking else maxf(camera.ground_clearance, camera.distance * 0.5)
	relief.update(view.lat, view.lon, reach, view.eye)
	vegetation.set_field_of_view(street.fov if walking else StreetView.DEFAULT_FOV)
	vegetation.update_view(view.eye, clearance)
	fauna.update_view(view.eye, view.lat, view.lon, clearance, walking, delta)
	_update_atmosphere(view)
	_update_spectrum(clearance)
	_update_minimap()
	_update_hud()


func _update_atmosphere(view: Camera3D) -> void:
	var lat: float = view.lat
	var lon: float = view.lon
	var clearance: float = view.ground_clearance
	# From space a headlight from the upper left; near the ground a low sun in
	# the northwest, which brings out the relief in tilted views.
	var space := 0.0 if walking else smoothstep(2.0e5, 3.0e6, camera.distance)
	var headlight := view.basis * Vector3(-0.55, 0.45, 0.7).normalized()
	var sun := (Terrain.up(lat, lon) * 0.45
		+ Terrain.north(lat, lon) * 0.6
		- Terrain.east(lon) * 0.65).normalized()

	var light: Vector3 = sun.slerp(headlight, space)
	var real := _sun_mode == 1 or (_sun_mode == 0 and walking)
	if real:
		light = clock.direction()
	var elevation_sine: float = Terrain.up(lat, lon).dot(light)
	var daylight := smoothstep(-0.15, 0.25, elevation_sine) if real else 1.0
	planet.material.set_shader_parameter("light_direction", light)
	planet.material.set_shader_parameter("real_sun", real)
	planet.material.set_shader_parameter("season", clock.season_strength())
	minimap.set_season(clock.season_strength())
	vegetation.set_parameter("light_direction", light)
	fauna.material.set_shader_parameter("light_direction", light)
	vegetation.set_parameter("real_sun", real)
	fauna.material.set_shader_parameter("real_sun", real)
	sky_material.set_shader_parameter("daylight", daylight)
	var exaggeration := clampf(clearance / 120000.0, 1.0, 14.0) if _exaggerate and not walking else 1.0
	planet.material.set_shader_parameter("exaggeration", exaggeration)

	var p := planet.terrain.params
	var cover := Appearance.veil(p) if _atmosphere else 0.0
	# Clouds lie high up: they vanish as the camera descends below them.
	planet.material.set_shader_parameter("veil", cover * smoothstep(3.0e4, 4.0e5, clearance))
	# From below, an overcast hides the star.
	sky_material.set_shader_parameter("veil", cover * (1.0 - smoothstep(3.0e4, 2.0e5, clearance)) * 0.9)
	sky_material.set_shader_parameter("local_up", Terrain.up(lat, lon))
	sky_material.set_shader_parameter("sun_direction", light)
	sky_material.set_shader_parameter("show_sun", walking)

	# Camera position in the space where the ellipsoid is a sphere, for clouds.
	var terrain := planet.terrain
	var squash := terrain.a / terrain.b
	var eye: PackedFloat64Array = view.eye
	var scaled_y := eye[1] * squash
	var scaled_height := sqrt(eye[0] * eye[0] + scaled_y * scaled_y + eye[2] * eye[2]) - terrain.a
	var clouds := Appearance.cloud_cover(p) if _atmosphere and _clouds else 0.0
	for material in _air_materials():
		material.set_shader_parameter("atmo_strength", 1.0 if _atmosphere and p.pressure > 0.0 else 0.0)
		material.set_shader_parameter("equator_radius", terrain.a)
		material.set_shader_parameter("polar_squash", squash)
		material.set_shader_parameter("camera_scaled", Vector3(eye[0], scaled_y, eye[2]))
		material.set_shader_parameter("camera_height", scaled_height)
		material.set_shader_parameter("cloud_cover", 0.0 if planet.underwater else clouds)
		material.set_shader_parameter("underwater", planet.underwater)
	vegetation.set_parameter("underwater", planet.underwater)
	fauna.material.set_shader_parameter("underwater", planet.underwater)
	sky_material.set_shader_parameter("water_depth", maxf(street.water_depth, 0.0))
	_update_satellites(eye)
	_update_weather(view, Vector3(eye[0], scaled_y, eye[2]).normalized(), scaled_height, daylight, light)


## Where the moons are seen from the camera, and the planet center for the rings.
func _update_satellites(eye: PackedFloat64Array) -> void:
	var p := planet.terrain.params
	var directions := PackedVector4Array()
	var facings := PackedVector4Array()
	for moon: Satellites.Moon in p.moons:
		var at := Satellites.position(moon, p, clock.hours)
		var to := Vector3(at.x - eye[0], at.y - eye[1], at.z - eye[2])
		var seen := to.normalized()
		directions.append(Vector4(seen.x, seen.y, seen.z, asin(minf(moon.radius / to.length(), 1.0))))
		var facing := -at.normalized()
		facings.append(Vector4(facing.x, facing.y, facing.z, 0.0))
	directions.resize(Satellites.MAX_MOONS)
	facings.resize(Satellites.MAX_MOONS)
	var center := Vector3(-eye[0], -eye[1], -eye[2])
	for material in [planet.material, sky_material]:
		material.set_shader_parameter("star_direction", clock.direction())
		material.set_shader_parameter("moon_direction", directions)
		material.set_shader_parameter("moon_facing", facings)
		material.set_shader_parameter("ring_center", center)


func _update_weather(view: Camera3D, under: Vector3, height: float, daylight: float, light: Vector3) -> void:
	var terrain := planet.terrain
	var lat: float = view.lat
	var lon: float = view.lon
	# A jump to another place brings its weather at once.
	var jumped := _weather_spot.distance_to(Vector2(lat, lon)) > 0.01
	_weather_spot = Vector2(lat, lon)
	if jumped and _weather_settled:
		weather.forget_ground()
	weather.update(lat, lon, clock.hours, clock.season_strength(), get_process_delta_time(),
		jumped or not _weather_settled)
	_weather_settled = true

	var base := Appearance.cloud_base(terrain)
	var top := base + 2200.0 + 4500.0 * weather.storm
	var active := _atmosphere and _clouds and weather.exists()
	# Rain and murk exist under the clouds.
	var below := (1.0 - smoothstep(base - 200.0, base + 1200.0, height)) if active else 0.0
	if planet.underwater:
		below = 0.0
	var dim := weather.dimming() * (1.0 - smoothstep(base, top, height)) if active else 0.0
	var murk := Color(0.42, 0.46, 0.52)
	if weather.snow > weather.rain and weather.snow > weather.dust:
		murk = Color(0.62, 0.65, 0.70)
	elif weather.dust > weather.rain:
		var ground: Color = Appearance.palette(terrain.params)[2]
		murk = ground * 0.8
	murk = murk.srgb_to_linear() * (0.02 + 0.98 * daylight) * (1.0 - 0.4 * weather.storm)
	var visibility := weather.visibility() / maxf(below, 1.0e-6) if below > 0.0 else 1.0e9
	for material in _air_materials():
		material.set_shader_parameter("local_direction", under)
		material.set_shader_parameter("local_cover", weather.cloudiness if active else -1.0)
		material.set_shader_parameter("storm_amount", weather.storm if active else 0.0)
		material.set_shader_parameter("cloud_base", base)
		material.set_shader_parameter("cloud_top", top)
		material.set_shader_parameter("weather_visibility", minf(visibility, 1.0e9))
		material.set_shader_parameter("weather_color", Appearance.as_vector(murk))
		material.set_shader_parameter("weather_dim", dim)
		material.set_shader_parameter("lightning", weather.flash * below)
		material.set_shader_parameter("ground_wet", weather.ground_wet if active else 0.0)
		material.set_shader_parameter("ground_snow", weather.ground_snow if active else 0.0)
	vegetation.set_parameter("weather_dim", dim)
	fauna.material.set_shader_parameter("weather_dim", dim)
	vegetation.set_parameter("wind", weather.wind() if active else 1.0)
	precipitation.show_weather(weather, terrain.params, below if walking or view.ground_clearance < 300.0 else 0.0,
		Terrain.up(lat, lon), Terrain.east(lon), daylight)


func _update_minimap() -> void:
	if walking:
		minimap.show_view(street.lat, street.lon, street.heading, 0.0, planet.terrain.water_level())
		return
	# Angle of the planet covered by half the screen height.
	var footprint := camera.distance * tan(deg_to_rad(camera.fov) * 0.5) / planet.terrain.a
	minimap.show_view(camera.lat, camera.lon, camera.heading, footprint, planet.terrain.water_level())


## Moves to a point chosen on the minimap, keeping the current mode.
func _on_minimap_travel(lat: float, lon: float) -> void:
	if walking:
		enter_ground(lat, lon)
	else:
		camera.target_lat = clampf(lat, -OrbitCamera.MAX_LAT, OrbitCamera.MAX_LAT)
		camera.target_lon = lon


func face_north() -> void:
	if walking:
		street.heading = 0.0
		street.pitch = 0.0
	else:
		camera.heading = 0.0
		camera.tilt = 0.0


## Stands on the terrain at a geodetic position (radians).
func enter_ground(lat: float, lon: float) -> void:
	var heading := street.heading if walking else camera.heading
	walking = true
	street.enter(lat, lon, heading)
	_activate(street, camera)


## Returns to the orbit view, looking at the place just visited.
func leave_ground() -> void:
	walking = false
	camera.jump_to(rad_to_deg(street.lat), rad_to_deg(street.lon), 3000.0, 55.0, rad_to_deg(street.heading))
	_activate(camera, street)


func _activate(active: Camera3D, inactive: Camera3D) -> void:
	inactive.set_process_unhandled_input(false)
	active.set_process_unhandled_input(true)
	active.current = true
	# So that the first frame already has a valid position.
	active.update_camera(0.0)


func _on_long_press(screen_position: Vector2) -> void:
	var view: Camera3D = street if walking else camera
	var hit := _pick(view.eye, view.project_ray_normal(screen_position))
	if hit != Vector2.INF:
		enter_ground(hit.x, hit.y)


## Latitude and longitude (radians) where a ray from `origin` meets the drawn
## terrain, or Vector2.INF if it misses.
func _pick(origin: PackedFloat64Array, direction: Vector3) -> Vector2:
	var terrain := planet.terrain
	# Start at the ellipsoid that encloses all the terrain.
	var top := maxf(terrain.max_height, terrain.water_level())
	var ra := terrain.a + top
	var rb := terrain.b + top
	var o := [origin[0] / ra, origin[1] / rb, origin[2] / ra]
	var d := [direction.x / ra, direction.y / rb, direction.z / ra]
	var qa: float = d[0] * d[0] + d[1] * d[1] + d[2] * d[2]
	var qb: float = o[0] * d[0] + o[1] * d[1] + o[2] * d[2]
	var qc: float = o[0] * o[0] + o[1] * o[1] + o[2] * o[2] - 1.0
	var discriminant := qb * qb - qa * qc
	if discriminant < 0.0:
		return Vector2.INF
	var t := maxf((-qb - sqrt(discriminant)) / qa, 0.0)
	var end := (-qb + sqrt(discriminant)) / qa

	var above := t
	for step in 2000:
		if t > end:
			break
		var p := _along(origin, direction, t)
		var where := terrain.ecef_to_latlon(p)
		var height := terrain.altitude(p) - planet.ground_height(where.x, where.y)
		if height <= 0.0:
			# Bisect between the last point above and this one.
			for i in 30:
				var middle := (above + t) * 0.5
				var q := _along(origin, direction, middle)
				var at := terrain.ecef_to_latlon(q)
				if terrain.altitude(q) > planet.ground_height(at.x, at.y):
					above = middle
				else:
					t = middle
			return terrain.ecef_to_latlon(_along(origin, direction, t))
		above = t
		t += maxf(height * 0.3, maxf(t * 0.001, 0.5))
	return Vector2.INF


func _along(origin: PackedFloat64Array, direction: Vector3, t: float) -> PackedFloat64Array:
	return PackedFloat64Array([
		origin[0] + direction.x * t,
		origin[1] + direction.y * t,
		origin[2] + direction.z * t])


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		get_viewport().gui_release_focus()
	if not (event is InputEventKey and event.pressed):
		return
	# Time keys repeat while held.
	match event.physical_keycode:
		KEY_4:
			clock.hours -= planet.terrain.params.rotation_hours / 48.0
		KEY_5:
			clock.hours += planet.terrain.params.rotation_hours / 48.0
		KEY_6:
			clock.season_offset -= TAU / 24.0
		KEY_7:
			clock.season_offset += TAU / 24.0
	# Sea level keys repeat while held.
	var sea_step := 100.0 if event.shift_pressed else 10.0
	if event.physical_keycode == KEY_PERIOD:
		change_sea_level(sea_step)
	elif event.physical_keycode == KEY_COMMA:
		change_sea_level(-sea_step)
	if event.echo:
		return
	match event.physical_keycode:
		KEY_B:
			if planet.terrain.params.liquid != PlanetPhysics.Liquid.NONE:
				planet.terrain.water_enabled = not planet.terrain.water_enabled
				_update_params()
		KEY_T:
			_atmosphere = not _atmosphere
		KEY_1:
			clock.rate_index = maxi(clock.rate_index - 1, 0)
		KEY_2:
			clock.rate_index = mini(clock.rate_index + 1, SunClock.RATES.size() - 1)
		KEY_3:
			clock.rate_index = 0 if clock.rate_index > 0 else 2
		KEY_Y:
			clock.set_noon(street.lon if walking else camera.lon)
		KEY_U:
			_sun_mode = (_sun_mode + 1) % 3
		KEY_8:
			weather.forced = (weather.forced + 1) % Weather.FORCED_NAMES.size()
		KEY_O:
			_clouds = not _clouds
		KEY_K:
			vegetation.visible = not vegetation.visible
		KEY_9:
			fauna.visible = not fauna.visible
		KEY_0:
			_set_spectrum((_spectrum + 1) % 3)
		KEY_I:
			info_panel.visible = not info_panel.visible
		KEY_TAB:
			info_panel.visible = true
			info_panel.current_tab = (info_panel.current_tab + 1) % info_panel.get_tab_count()
		KEY_G:
			_toggle("show_graticule")
		KEY_L:
			_toggle("show_lod")
		KEY_C:
			_toggle("show_colors")
		KEY_V:
			_exaggerate = not _exaggerate
		KEY_F:
			var viewport := get_viewport()
			viewport.debug_draw = Viewport.DEBUG_DRAW_DISABLED if viewport.debug_draw == Viewport.DEBUG_DRAW_WIREFRAME else Viewport.DEBUG_DRAW_WIREFRAME
		KEY_R:
			_random_seed()
		KEY_J:
			_random_living()
		KEY_ESCAPE:
			if walking:
				leave_ground()
		KEY_N:
			face_north()
		KEY_P:
			copy_view_code()
		KEY_M:
			minimap.visible = not minimap.visible
		KEY_H:
			if walking:
				leave_ground()
			camera.heading = 0.0
			camera.tilt = 0.0
			camera.target_range = home_range()


func _set_spectrum(mode: int) -> void:
	_spectrum = mode
	RenderingServer.global_shader_parameter_set("spectrum_mode", mode)


## Temperatures the infrared view spreads its colors over: around the air here
## on the ground, the whole planet from space.
func _update_spectrum(clearance: float) -> void:
	if _spectrum == 0:
		return
	var p := planet.terrain.params
	var air: float = weather.temperature if weather.exists() else p.temperature
	var space := smoothstep(5.0e3, 2.0e5, clearance)
	var cold := lerpf(air - 30.0, p.temperature - p.temperature_contrast * 0.7 - 10.0, space)
	var hot := lerpf(air + 30.0, p.temperature + p.temperature_contrast * 0.5 + 25.0, space)
	# Warm-blooded where there is oxygen to burn.
	var body := 18.0 if p.chemistry == Biology.Chemistry.OXYGEN else 7.0
	RenderingServer.global_shader_parameter_set("spectrum_temps", Vector4(cold, hot, air, body))


func _toggle(parameter: String) -> void:
	_set_toggle(parameter, not _toggles[parameter])


func _set_toggle(parameter: String, value: bool) -> void:
	_toggles[parameter] = value
	planet.material.set_shader_parameter(parameter, value)


func _random_seed() -> void:
	generate(str(randi()))


## Random seeds until one has life of the chosen chemistry: about 1 in 7 has
## some, the rarest about 1 in 100.
func _random_living() -> void:
	for attempt in 5000:
		var value := randi()
		var chemistry := PlanetParams.from_seed(value).chemistry
		var wanted := life_list.selected
		if (wanted == 0 and chemistry != Biology.Chemistry.NONE) or (wanted > 0 and chemistry == wanted):
			generate(str(value))
			return


func _build_interface() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	long_press = LongPress.new()
	long_press.triggered.connect(_on_long_press)
	layer.add_child(long_press)

	minimap = Minimap.new()
	minimap.travel_requested.connect(_on_minimap_travel)
	minimap.north_requested.connect(face_north)
	layer.add_child(minimap)
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 12)

	var credit := _label(CREDIT)
	credit.add_theme_font_size_override("font_size", 13)
	layer.add_child(credit)
	credit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 12)
	credit.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var column := VBoxContainer.new()
	column.position = Vector2(16, 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(column)

	var row := HBoxContainer.new()
	column.add_child(row)
	row.add_child(_label("Semilla"))
	seed_edit = LineEdit.new()
	seed_edit.custom_minimum_size.x = 200
	seed_edit.placeholder_text = "o pega un código de vista"
	seed_edit.text_submitted.connect(func(text):
		seed_edit.release_focus()
		_submit_seed(text))
	row.add_child(seed_edit)
	row.add_child(_button("Generar", func(): _submit_seed(seed_edit.text)))
	row.add_child(_button("Aleatoria (R)", _random_seed))
	row.add_child(_button("Copiar vista (P)", copy_view_code))
	# Second row: what to look for, and real bodies.
	var choices := HBoxContainer.new()
	column.add_child(choices)
	choices.add_child(_button("Con vida (J)", _random_living))
	life_list = OptionButton.new()
	life_list.focus_mode = Control.FOCUS_NONE
	life_list.add_item("Cualquier vida")
	for chemistry in range(1, Biology.NAMES.size()):
		life_list.add_item(Biology.NAMES[chemistry])
	choices.add_child(life_list)
	preset_list = OptionButton.new()
	preset_list.focus_mode = Control.FOCUS_NONE
	preset_list.add_item("Según semilla")
	for preset in PlanetPhysics.PRESETS:
		preset_list.add_item(preset)
	preset_list.item_selected.connect(func(index):
		generate(seed_edit.text, "" if index == 0 else preset_list.get_item_text(index)))
	choices.add_child(preset_list)

	info_panel = TabContainer.new()
	info_panel.focus_mode = Control.FOCUS_NONE
	info_panel.tab_focus_mode = Control.FOCUS_NONE
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.02, 0.03, 0.05, 0.65)
	background.set_corner_radius_all(6)
	background.set_content_margin_all(10)
	info_panel.add_theme_stylebox_override("panel", background)
	info_panel.add_theme_font_size_override("font_size", 13)
	# Wide enough for all the tabs, so it does not jump when switching.
	info_panel.custom_minimum_size.x = 340
	layer.add_child(info_panel)
	system_label = _panel_tab("Sistema")
	planet_label = _panel_tab("Planeta")
	life_label = _panel_tab("Vida")
	controls_label = _panel_tab("Controles")
	info_panel.tab_changed.connect(func(_tab): _update_panel())
	info_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	info_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hud = _label("")
	column.add_child(hud)


## The seed field also takes view codes.
func _submit_seed(text: String) -> void:
	if ViewCode.is_code(text):
		if apply_view_code(text):
			_show_notice("Vista restaurada")
	else:
		generate(text)


func _panel_tab(title: String) -> Label:
	var label := _label("")
	label.name = title
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_constant_override("line_spacing", 0)
	info_panel.add_child(label)
	return label


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	return label


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	return button


func _update_hud() -> void:
	var view: Camera3D = street if walking else camera
	var lat := rad_to_deg(view.lat)
	var lon := rad_to_deg(wrapf(view.lon, -PI, PI))
	var ground: float = street.ground_height if walking else camera.target_height
	var place := "Terreno: %.0f m" % ground
	if planet.terrain.water_enabled:
		var level := planet.terrain.sea_level
		place = "Sobre el mar o hielo" if ground <= level + 0.01 else "Terreno: %.0f m sobre el mar" % (ground - level)
	var lines := [
		_notice if Time.get_ticks_msec() < _notice_until else "",
		"%.5f° %s   %.5f° %s   %s" % [absf(lat), "N" if lat >= 0.0 else "S", absf(lon), "E" if lon >= 0.0 else "W", place],
	]
	if walking:
		var posture := "A pie   Ojos a %s sobre el suelo" % _format(street.eye_height)
		if street.water_depth > 0.0 and planet.terrain.water_enabled:
			posture = "Buceando a %s" % _format(street.water_depth)
		elif street.swimming and street.eye_height <= StreetView.EYE_HEIGHT:
			posture = "Nadando"
		lines.append("%s   Rumbo: %.0f°" % [posture, fposmod(rad_to_deg(street.heading), 360.0)])
	else:
		lines.append("Altura sobre suelo: %s   Distancia: %s" % [_format(camera.ground_clearance), _format(camera.distance)])
		lines.append("Rumbo: %.0f°   Inclinación: %.0f°" % [fposmod(rad_to_deg(camera.heading), 360.0), rad_to_deg(camera.tilt)])
	# Sampling the climate is cheap but not free: refresh a few times a second.
	if Engine.get_process_frames() % 15 == 0 or _biome.is_empty():
		if planet.terrain.params.is_living():
			_biome = planet.terrain.biome_at(view.lat, view.lon)
		_update_panel()
	var solar := clock.local_time(view.lon)
	var altitude_degrees := rad_to_deg(asin(clampf(Terrain.up(view.lat, view.lon).dot(clock.direction()), -1.0, 1.0)))
	lines.append("Hora local %02d:%02d   Sol a %+.0f°   Día %d de %d   Tiempo ×%d   Luz: %s" % [
		int(solar), int(fposmod(solar, 1.0) * 60.0), altitude_degrees,
		int(clock.orbit_phase() / TAU * planet.terrain.params.year_days) + 1, int(planet.terrain.params.year_days),
		int(clock.rate()), ["auto", "real", "fija"][_sun_mode]])
	if weather.exists():
		lines.append("Tiempo atmosférico: " + weather.describe())
	lines.append("FPS: %d   Chunks: %d   Nivel máx: %d   Pendientes: %d" % [Engine.get_frames_per_second(), planet.visible_count, planet.max_visible_level, planet.pending_count])
	var dark := Biology.surface_light(planet.terrain.params) < 0.05 or (walking and _night_here(view))
	if _spectrum != 0:
		lines.append("Visión: %s (0 cambia)" % SPECTRUM_NAMES[_spectrum])
	elif dark and planet.terrain.params.chemistry != Biology.Chemistry.NONE:
		var sense := Biology.sense(planet.terrain.params.chemistry, planet.terrain.params)
		lines.append("Poca luz: 0 para ver en %s, como los animales de aquí" % SPECTRUM_NAMES[maxi(sense, 1)])
	lines.append("")
	lines.append("Tab: sistema, planeta, vida y controles   P: copiar código de vista")
	hud.text = "\n".join(lines)


func _night_here(view: Camera3D) -> bool:
	return Terrain.up(view.lat, view.lon).dot(clock.direction()) < -0.1


func _format(meters: float) -> String:
	if meters < 10000.0:
		return "%.1f m" % meters
	return "%.1f km" % (meters / 1000.0)
