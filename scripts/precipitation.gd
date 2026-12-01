class_name Precipitation
extends MultiMeshInstance3D
## Particles of whatever is falling or blowing around the camera.

const PARTICLES := 9000

var _material := ShaderMaterial.new()


func _init() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	multimesh.instance_count = PARTICLES
	for i in PARTICLES:
		multimesh.set_instance_transform(i, Transform3D.IDENTITY)
	_material.shader = preload("res://shaders/precipitation.gdshader")
	material_override = _material
	# Particles move in the shader, away from the instance bounds.
	custom_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))
	visible = false


## `strength` scales the whole effect, 0 hides it; `up` is the local vertical.
func show_weather(weather: Weather, params: PlanetParams, strength: float, up: Vector3,
		east: Vector3, daylight: float) -> void:
	var amounts := [weather.rain * (1.0 + weather.storm * 0.6), weather.snow, weather.dust]
	var kind := 0
	for i in 3:
		if amounts[i] > amounts[kind]:
			kind = i
	var amount: float = minf(amounts[kind] * strength, 1.0)
	visible = amount > 0.03
	if not visible:
		return
	basis = Basis(east, up, east.cross(up))
	multimesh.visible_instance_count = int(PARTICLES * amount)
	var fall := sqrt(params.gravity)
	var wind := weather.wind()
	var velocity := Vector3(wind * 0.9, -9.0 * fall, wind * 0.3)
	var width := 0.012
	var length := 0.55
	var sway := 0.0
	var tint := Color(0.72, 0.78, 0.9, 0.35)
	if params.liquid == PlanetPhysics.Liquid.METHANE:
		tint = Color(0.8, 0.6, 0.35, 0.35)
	elif params.liquid == PlanetPhysics.Liquid.AMMONIA:
		tint = Color(0.78, 0.82, 0.8, 0.3)
	if kind == 1:
		velocity = Vector3(wind * 0.8, -1.3 * fall, wind * 0.4)
		width = 0.045
		length = 0.045
		sway = 0.4
		tint = Color(0.95, 0.96, 1.0, 0.85)
	elif kind == 2:
		velocity = Vector3(wind * 4.0, -0.4, wind)
		width = 0.03
		length = 0.25
		sway = 0.3
		var ground: Color = Appearance.palette(params)[2]
		tint = Color(ground.r, ground.g, ground.b, 0.5)
	_material.set_shader_parameter("velocity", velocity)
	_material.set_shader_parameter("width", width)
	_material.set_shader_parameter("stretch", length)
	_material.set_shader_parameter("sway", sway)
	_material.set_shader_parameter("tint", tint)
	_material.set_shader_parameter("brightness", 0.08 + 0.92 * daylight + weather.flash)
