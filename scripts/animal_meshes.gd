class_name AnimalMeshes
## Low polygon animals built in code from an AnimalGenome. Meters, +Y up, -Z
## forward, feet at y = 0.
##
## CUSTOM0 holds the rig that animal.gdshader moves:
## x: part (Part), y: phase of the stride, z: weight (0 at the joint, 1 at the
## tip), w: height of the hip (legs), how far the head drops (neck), length of
## the tail, or bob amplitude (body).

enum Part { BODY, LEG, WING, TAIL, NECK }

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _rig := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _g: AnimalGenome


static func create(g: AnimalGenome) -> ArrayMesh:
	var m := AnimalMeshes.new()
	m._g = g
	m._rng.seed = g.shape_seed
	m._build()
	return m._commit()


func _build() -> void:
	var g := _g
	var flying := g.wingspan > 0.0
	var legs_up := 0.0 if flying else g.leg_length
	var body_y := legs_up + g.height * 0.5
	var half := g.length * 0.5
	var body_rig := Vector4(Part.BODY, 0.0, 0.0, g.height * 0.04)
	_ellipsoid(Vector3(0.0, body_y, 0.0), Vector3(g.width * 0.5, g.height * 0.5, half), body_rig, true)

	if not flying and g.legs > 0:
		var pairs := g.legs / 2
		var hip := legs_up + g.height * 0.2
		for k in pairs:
			var z := lerpf(-half * 0.62, half * 0.62, 0.5 if pairs == 1 else float(k) / (pairs - 1))
			for side in [-1.0, 1.0]:
				# Alternate gait: diagonal pairs, or tripods with six legs.
				var phase := (k + (0 if side < 0.0 else 1)) * PI
				var x: float = side * (g.width * 0.32 + g.leg_thickness)
				var foot := Vector3(x * 1.15, 0.0, z)
				_limb(Vector3(x, hip, z), foot, g.leg_thickness, g.leg_thickness * 0.6,
					g.coat.darkened(0.25), Part.LEG, phase, hip)

	# Neck and head, which dips to graze.
	var shoulder := Vector3(0.0, body_y + g.height * 0.2, -half * 0.85)
	var rise := 0.75 if g.neck > g.length * 0.4 else 0.35
	var head_at := shoulder + Vector3(0.0, g.neck * rise, -g.neck * sqrt(1.0 - rise * rise)) \
		+ Vector3(0.0, 0.0, -g.head * 0.6)
	var dip := head_at.y - g.head * 0.5
	if g.neck > 0.05:
		_limb(shoulder, head_at, maxf(g.head * 0.45, g.leg_thickness * 1.2), g.head * 0.4,
			g.coat, Part.NECK, 0.0, dip, 0.2)
	var head_rig := Vector4(Part.NECK, 0.0, 1.0, dip)
	_ellipsoid(head_at, Vector3(g.head * 0.75, g.head * 0.7, g.head * 1.25), head_rig, false)
	# Eyes on the sides, forward: big under a dim star.
	for side in [-1.0, 1.0]:
		var eye := head_at + Vector3(side * g.head * 0.55, g.head * 0.25, -g.head * 0.55)
		_ellipsoid(eye, Vector3.ONE * g.eyes, head_rig, false, Color(0.04, 0.04, 0.05), 4, 3)
		if g.horns > 0.0:
			var root := head_at + Vector3(side * g.head * 0.4, g.head * 0.55, g.head * 0.1)
			var tip := root + Vector3(side * g.horns * 0.35, g.horns * 0.75, g.horns * 0.45)
			_limb(root, tip, g.head * 0.14, g.head * 0.02, Color(0.75, 0.7, 0.6), Part.NECK, 0.0, dip, 1.0)

	if g.tail > 0.02:
		var base := Vector3(0.0, body_y + g.height * 0.1, half * 0.92)
		var droop := 0.15 if flying else 0.55
		_limb(base, base + Vector3(0.0, -g.tail * droop, g.tail), g.height * 0.14, g.height * 0.03,
			g.coat, Part.TAIL, 0.0, g.tail)

	if flying:
		for side in [-1.0, 1.0]:
			_wing(side, body_y, half)


func _wing(side: float, y: float, half: float) -> void:
	var g := _g
	var span := g.wingspan * 0.5
	var root_front := Vector3(side * g.width * 0.3, y, -half * 0.35)
	var root_back := Vector3(side * g.width * 0.3, y, half * 0.3)
	var elbow := Vector3(side * span * 0.55, y + span * 0.04, -half * 0.25)
	var tip := Vector3(side * span, y, half * 0.15)
	var trailing := Vector3(side * span * 0.5, y, half * 0.55)
	var color := g.coat.darkened(0.1)
	for triangle in [[root_front, elbow, root_back], [root_back, elbow, trailing], [elbow, tip, trailing]]:
		var corners := []
		for point: Vector3 in triangle:
			corners.append([point, absf(point.x) / span])
		_triangle_rigged(corners, Vector3.UP, color, Part.WING, 0.0, y)


## A tapered limb from `from` (weight 0) to `to` (weight 1), five sides.
func _limb(from: Vector3, to: Vector3, r0: float, r1: float, color: Color, part: Part,
		phase: float, joint: float, weight_from := 0.0) -> void:
	var axis := (to - from).normalized()
	var side := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK).normalized()
	var other := axis.cross(side)
	const SIDES := 5
	for i in SIDES:
		var a := side * cos(TAU * i / SIDES) + other * sin(TAU * i / SIDES)
		var b := side * cos(TAU * (i + 1) / SIDES) + other * sin(TAU * (i + 1) / SIDES)
		var corners := [[from + a * r0, weight_from], [from + b * r0, weight_from], [to + a * r1, 1.0]]
		_triangle_rigged(corners, (a + b).normalized(), color, part, phase, joint)
		corners = [[from + b * r0, weight_from], [to + b * r1, 1.0], [to + a * r1, 1.0]]
		_triangle_rigged(corners, (a + b).normalized(), color, part, phase, joint)


## A low polygon ellipsoid. `coated` bodies get a lighter belly and stripes.
func _ellipsoid(center: Vector3, radii: Vector3, rig: Vector4, coated: bool,
		color := Color(-1, 0, 0), segments := 8, rings := 5) -> void:
	var g := _g
	for j in rings:
		for i in segments:
			var quad := []
			for corner in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var theta := PI * float(j + corner.y) / rings
				var phi := TAU * float(i + corner.x) / segments
				quad.append(Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi)))
			var middle: Vector3 = (quad[0] + quad[1] + quad[2] + quad[3]).normalized()
			var shade := color
			if color.r < 0.0:
				shade = g.coat if middle.y > -0.25 else g.belly
				if coated and g.stripes > 0.0 and middle.y > -0.25 and sin(middle.z * 9.0 + middle.y * 2.0) > 0.3:
					shade = shade.darkened(g.stripes)
			shade = shade * _rng.randf_range(0.93, 1.07)
			for triangle in [[0, 1, 2], [0, 2, 3]]:
				var corners := []
				for k in triangle:
					corners.append([center + quad[k] * radii, rig.z])
				_triangle_rigged(corners, middle, shade, rig.x, rig.y, rig.w)


func _triangle_rigged(corners: Array, normal: Vector3, color: Color, part: float, phase: float, joint: float) -> void:
	for corner in corners:
		_vertices.append(corner[0])
		_normals.append(normal)
		_colors.append(Color(color.r, color.g, color.b, 1.0))
		_rig.append_array([part, phase, corner[1], joint])


func _commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_CUSTOM0] = _rig
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh
