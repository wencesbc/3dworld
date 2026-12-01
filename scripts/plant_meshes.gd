class_name PlantMeshes
## Low polygon plants built in code. Sizes in meters, +Y up.
##
## Vertex color: rgb is the bark color when alpha is 0, a shade of the foliage
## color when 1, and a shade of the rock color when 0.5.

enum Kind { CONIFER, BROADLEAF, TROPICAL, SAVANNA, BUSH, GRASS, ROCK }
## FULL near the camera; MEDIUM keeps the shape with fewer leaves and sides;
## FAR is a silhouette: a trunk and a rounded crown.
enum Detail { FULL, MEDIUM, FAR }

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _rng := RandomNumberGenerator.new()
var _bark := Color(0.29, 0.20, 0.13, 0.0)
var _tint := Color.WHITE
var _detail := Detail.FULL


## Mesh of a species, or of a rock.
static func create(kind: Kind, detail: Detail, genome: PlantGenome = null) -> ArrayMesh:
	var m := PlantMeshes.new()
	m._detail = detail
	if kind == Kind.ROCK:
		m._rng.seed = 983
		m._rock(detail == Detail.FULL)
		return m._commit()
	m._rng.seed = genome.shape_seed
	m._bark = Color(genome.bark.r, genome.bark.g, genome.bark.b, 0.0)
	m._tint = genome.tint
	m._grow(genome)
	return m._commit()


func _grow(g: PlantGenome) -> void:
	var detailed := _detail != Detail.FAR
	var full := _detail == Detail.FULL
	var h := g.height
	var s := g.spread
	var r := maxf(g.trunk, 0.02)
	var top := Vector3(0.0, h, 0.0)
	match g.form:
		PlantGenome.Form.TIERS:
			if not detailed:
				_cone(h * 0.1, h, s * 0.9, 6, 0.85)
				return
			_trunk(Vector3.ZERO, top * 0.8, r, r * 0.15)
			var tiers := clampi(g.branches, 4, 9) if full else clampi(g.branches, 3, 5)
			for tier in tiers:
				var part := float(tier) / tiers
				var low := h * (0.13 + 0.77 * part)
				_boughs(low, low + h * 1.5 / tiers, s * (1.0 - part * 0.85), 11 if full else 6, 0.68 + part * 0.5)
		PlantGenome.Form.CROWN:
			if not detailed:
				_trunk(Vector3.ZERO, top * 0.5, r, r * 0.5, 3)
				_spindle(top * 0.65, Vector3(s, h * 0.36, s), 0.92)
				return
			var fork := top * 0.4
			_trunk(Vector3.ZERO, fork, r, r * 0.65)
			for i in g.branches:
				var angle := TAU * i / g.branches + _rng.randf()
				var end := Vector3(cos(angle) * s * 0.62, h * _rng.randf_range(0.58, 0.76), sin(angle) * s * 0.62)
				_trunk(fork * 0.92, end, r * 0.45, r * 0.12)
				_clump(end, Vector3(s * 0.55, h * 0.17, s * 0.55), _rng.randf_range(0.82, 1.05), g.leaf)
			_clump(top * 0.84, Vector3(s * 0.66, h * 0.2, s * 0.66), 1.08, g.leaf)
		PlantGenome.Form.UMBRELLA:
			if not detailed:
				_trunk(Vector3.ZERO, top * 0.8, r, r * 0.5, 3)
				_spindle(top * 0.82, Vector3(s, h * 0.18, s), 0.92)
				return
			var fork := top * 0.5
			_trunk(Vector3.ZERO, fork, r, r * 0.65)
			for i in g.branches:
				var angle := TAU * i / g.branches + _rng.randf()
				var end := Vector3(cos(angle) * s * 0.58, h * _rng.randf_range(0.8, 0.9), sin(angle) * s * 0.58)
				_trunk(fork * 0.9, end, r * 0.45, r * 0.12)
				_clump(end, Vector3(s * 0.6, h * 0.1, s * 0.6), 0.95, g.leaf)
		PlantGenome.Form.PALM:
			var lean := Vector3(_rng.randf_range(-0.1, 0.1) * h, h * 0.88, _rng.randf_range(-0.1, 0.1) * h)
			if detailed:
				_trunk(Vector3.ZERO, lean * 0.5, r, r * 0.75)
				_trunk(lean * 0.5, lean, r * 0.75, r * 0.5)
				for i in g.branches + 4:
					_frond(lean, TAU * i / (g.branches + 4) + _rng.randf() * 0.4,
						s * _rng.randf_range(1.0, 1.5), h * _rng.randf_range(0.08, 0.2), s * 0.2 * g.leaf, 7 if full else 3)
			else:
				_spindle(lean, Vector3(s, h * 0.14, s), 0.9)
		PlantGenome.Form.CAPS:
			var count := maxi(g.branches / 2, 1) if detailed else 1
			for i in count:
				var size := 1.0 if i == 0 else _rng.randf_range(0.35, 0.65)
				var foot := Vector3.ZERO if i == 0 else Vector3(cos(i * 2.4), 0.0, sin(i * 2.4)) * s * 0.55
				var head := foot + Vector3(0.0, h * 0.86 * size, 0.0)
				if detailed:
					_trunk(foot, head, r * 1.3 * size, r * 0.7 * size)
				_dome(head - Vector3(0.0, h * 0.08 * size, 0.0), s * size, h * 0.22 * size,
					12 if full else (8 if detailed else 6), 0.95)
		PlantGenome.Form.SPIRES:
			var count := g.branches if detailed else 1
			for i in count:
				var size := 1.0 if i == 0 else _rng.randf_range(0.35, 0.75)
				var foot := Vector3.ZERO if i == 0 else Vector3(cos(i * 2.4), 0.0, sin(i * 2.4)) * s * 0.5
				_spike(foot, Vector3(foot.x * 0.3, h * size, foot.z * 0.3), s * 0.28 * size, 6 if full else 4)
		PlantGenome.Form.ORBS:
			if not detailed:
				_spindle(top * 0.75, Vector3(s * 0.7, h * 0.25, s * 0.7), 0.95)
				return
			for i in g.branches:
				var angle := TAU * i / g.branches
				var reach := _rng.randf_range(0.2, 0.75) * s
				var end := Vector3(cos(angle) * reach, h * _rng.randf_range(0.55, 0.95), sin(angle) * reach)
				var bend := Vector3(end.x * 0.25, end.y * 0.55, end.z * 0.25)
				_trunk(Vector3.ZERO, bend, r * 0.6, r * 0.35)
				_trunk(bend, end, r * 0.35, r * 0.15)
				var ball := s * _rng.randf_range(0.18, 0.32)
				_blob(end, Vector3(ball, ball * 1.15, ball), _rng.randf_range(0.95, 1.3), true)
		PlantGenome.Form.COLUMNS:
			var thick := maxf(s * 0.22, r)
			_stem(Vector3.ZERO, top, thick, 8 if full else (5 if detailed else 4))
			if detailed:
				for i in g.branches - 2:
					var angle := i * 2.4
					var out := Vector3(cos(angle), 0.0, sin(angle))
					var at := Vector3(0.0, h * _rng.randf_range(0.3, 0.6), 0.0)
					var elbow := at + out * s * 0.6
					_stem(at, elbow, thick * 0.55, 6 if full else 4)
					_stem(elbow, elbow + Vector3(0.0, h * _rng.randf_range(0.2, 0.4), 0.0), thick * 0.55, 6 if full else 4)
		PlantGenome.Form.CUSHION:
			if detailed:
				_clump(Vector3(0.0, h * 0.4, 0.0), Vector3(s * 0.8, h * 0.55, s * 0.8), 0.82, g.leaf)
				for i in 2:
					var out := Vector3(cos(i * 2.7), 0.0, sin(i * 2.7)) * s * 0.55
					_clump(out + Vector3(0.0, h * 0.27, 0.0), Vector3(s * 0.5, h * 0.35, s * 0.5), 1.0, g.leaf)
			else:
				_spindle(Vector3(0.0, h * 0.45, 0.0), Vector3(s, h * 0.65, s), 0.85)
		PlantGenome.Form.TUFT:
			for i in 11:
				var angle := i * 2.4
				var base := Vector3(cos(angle), 0.0, sin(angle)) * (s * 0.3 * (i % 5))
				var side := Vector3(-sin(angle), 0.0, cos(angle)) * s * 0.1 * g.leaf
				var tip := base * 2.0 + Vector3(0.0, h * (0.6 + 0.17 * (i % 4)), 0.0)
				var low := _leaf_color(0.75)
				_triangle(base - side, base + side, tip, Vector3.UP, Vector3.UP, Vector3.UP,
					low, low, _leaf_color(1.4))
		PlantGenome.Form.FRONDS:
			var count := g.branches + 2 if detailed else 4
			for i in count:
				_frond(Vector3(0.0, h * 0.05, 0.0), TAU * i / count, s * _rng.randf_range(0.9, 1.4),
					-h * _rng.randf_range(0.5, 0.95), s * 0.22 * g.leaf, 5 if full else (3 if detailed else 2))
		PlantGenome.Form.CRYSTAL:
			if not detailed:
				_prism(Vector3.ZERO, Vector3.UP, h, s, 4, 1.0)
				return
			# A cluster of prisms leaning out from a common root.
			var count := g.branches if full else maxi(g.branches / 2, 2)
			for i in count:
				var size := 1.0 if i == 0 else _rng.randf_range(0.35, 0.8)
				var angle := i * 2.4 + _rng.randf()
				var lean := 0.0 if i == 0 else _rng.randf_range(0.2, 0.6)
				var axis := (Vector3.UP + Vector3(cos(angle), 0.0, sin(angle)) * lean).normalized()
				var foot := Vector3(cos(angle), 0.0, sin(angle)) * s * 0.3 * float(i > 0)
				_prism(foot, axis, h * size, s * 0.45 * size, 6 if full else 4, _rng.randf_range(0.85, 1.2))
		PlantGenome.Form.MOUND:
			# Stromatolites: layered domes, wider at the top.
			var layers := 3 if detailed else 1
			for i in layers:
				var part := float(i) / layers
				_dome(Vector3(0.0, h * part * 0.8, 0.0), s * (0.75 + 0.25 * part), h * (0.45 if detailed else 1.0),
					10 if full else 6, 0.75 + 0.2 * part)
		PlantGenome.Form.MAT:
			# Flat patches over the ground, overlapping.
			for i in (3 if detailed else 1):
				var center := Vector3(cos(i * 2.1), 0.0, sin(i * 2.1)) * s * 0.45 * float(i > 0)
				_patch(center + Vector3(0.0, h * (0.5 + 0.3 * i), 0.0), s * _rng.randf_range(0.55, 1.0), 7 if full else 5)


## A crystal: a prism with a pointed tip.
func _prism(foot: Vector3, axis: Vector3, length: float, radius: float, sides: int, shade: float) -> void:
	var side := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK).normalized()
	var other := axis.cross(side)
	var shoulder := foot + axis * length * 0.8
	var tip := foot + axis * length
	for i in sides:
		var a := side * cos(TAU * i / sides) + other * sin(TAU * i / sides)
		var b := side * cos(TAU * (i + 1) / sides) + other * sin(TAU * (i + 1) / sides)
		var n := (a + b).normalized()
		# Facets catch the light differently.
		var face := _leaf_color(shade * (0.75 + 0.5 * float(i % 2)))
		var bright := _leaf_color(shade * 1.45)
		_triangle(foot + a * radius, foot + b * radius, shoulder + a * radius, n, n, n, face, face, face)
		_triangle(foot + b * radius, shoulder + b * radius, shoulder + a * radius, n, n, n, face, face, face)
		var up := (n + axis).normalized()
		_triangle(shoulder + a * radius, shoulder + b * radius, tip, up, up, up, face, face, bright)


## A flat irregular patch, facing up.
func _patch(center: Vector3, radius: float, corners: int) -> void:
	var points := []
	for i in corners:
		var angle := TAU * i / corners
		points.append(center + Vector3(cos(angle), 0.0, sin(angle)) * radius * _rng.randf_range(0.6, 1.1))
	var middle := _leaf_color(1.05)
	var edge := _leaf_color(0.8)
	for i in corners:
		_triangle(center, points[i], points[(i + 1) % corners], Vector3.UP, Vector3.UP, Vector3.UP, middle, edge, edge)


func _leaf_color(shade: float) -> Color:
	return Color(shade * _tint.r, shade * _tint.g, shade * _tint.b, 1.0)


## A long leaf that arches from a point. A negative `droop` rises instead.
func _frond(from: Vector3, angle: float, length: float, droop: float, width: float, parts: int) -> void:
	var out := Vector3(cos(angle), 0.0, sin(angle))
	var side := Vector3(-sin(angle), 0.0, cos(angle))
	var previous := from
	var previous_width := width * 0.3
	for i in parts:
		var x := float(i + 1) / parts
		# Rises, then bends down; the reverse for upright fronds.
		var lift := absf(droop) * 2.2 * x * (1.0 - x * 0.75) if droop < 0.0 else droop * (1.4 * x - 2.4 * x * x)
		var at := from + out * length * x * 0.9 + Vector3(0.0, lift, 0.0)
		var wide := width * sin(PI * minf(x * 0.85 + 0.1, 1.0)) * (0.75 if i % 2 == 0 else 1.0)
		var color := _leaf_color(0.7 + 0.55 * x)
		_triangle(previous - side * previous_width, previous + side * previous_width, at,
			Vector3.UP, Vector3.UP, Vector3.UP, color, color, color)
		_triangle(previous + side * previous_width, at + side * wide, at,
			Vector3.UP, Vector3.UP, Vector3.UP, color, color, color)
		_triangle(previous - side * previous_width, at, at - side * wide,
			Vector3.UP, Vector3.UP, Vector3.UP, color, color, color)
		previous = at
		previous_width = wide


## A mushroom-like cap.
func _dome(base: Vector3, radius: float, height: float, sides: int, shade: float) -> void:
	var rings := [Vector2(1.0, 0.0), Vector2(0.82, 0.55), Vector2(0.45, 0.9), Vector2(0.0, 1.0)]
	for i in sides:
		var a := Vector3(cos(TAU * i / sides), 0.0, sin(TAU * i / sides))
		var b := Vector3(cos(TAU * (i + 1) / sides), 0.0, sin(TAU * (i + 1) / sides))
		var speckle := shade * _rng.randf_range(0.85, 1.15)
		for k in 3:
			var low: Vector2 = rings[k]
			var high: Vector2 = rings[k + 1]
			var p0 := base + a * radius * low.x + Vector3(0, height * low.y, 0)
			var p1 := base + b * radius * low.x + Vector3(0, height * low.y, 0)
			var p2 := base + a * radius * high.x + Vector3(0, height * high.y, 0)
			var p3 := base + b * radius * high.x + Vector3(0, height * high.y, 0)
			var n := (a + b + Vector3(0.0, 0.4 + k * 0.9, 0.0)).normalized()
			var color := _leaf_color(speckle * (0.85 + 0.2 * k))
			_triangle(p0, p1, p2, n, n, n, color, color, color)
			_triangle(p1, p3, p2, n, n, n, color, color, color)
		# Dark gills underneath.
		var under := _leaf_color(shade * 0.45)
		_triangle(base + b * radius, base + a * radius, base + Vector3(0, height * 0.25, 0),
			Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, under, under, under)


## A tapered photosynthetic needle.
func _spike(foot: Vector3, tip: Vector3, radius: float, sides: int) -> void:
	for i in sides:
		var a := Vector3(cos(TAU * i / sides), 0.0, sin(TAU * i / sides))
		var b := Vector3(cos(TAU * (i + 1) / sides), 0.0, sin(TAU * (i + 1) / sides))
		var middle := foot.lerp(tip, 0.35)
		var low := _leaf_color(0.65)
		var wide := _leaf_color(0.95)
		var high := _leaf_color(1.35)
		_triangle(foot + a * radius * 0.5, foot + b * radius * 0.5, middle + a * radius, a, b, a, low, low, wide)
		_triangle(foot + b * radius * 0.5, middle + b * radius, middle + a * radius, b, b, a, low, wide, wide)
		_triangle(middle + a * radius, middle + b * radius, tip, a, b, Vector3.UP, wide, wide, high)


## A fleshy segment with a rounded end.
func _stem(from: Vector3, to: Vector3, radius: float, sides: int) -> void:
	var axis := (to - from).normalized()
	var side := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK).normalized()
	var other := axis.cross(side)
	for i in sides:
		var a := side * cos(TAU * i / sides) + other * sin(TAU * i / sides)
		var b := side * cos(TAU * (i + 1) / sides) + other * sin(TAU * (i + 1) / sides)
		var color := _leaf_color(0.8 if i % 2 == 0 else 1.05)
		_triangle(from + a * radius, from + b * radius, to + a * radius, a, b, a, color, color, color)
		_triangle(from + b * radius, to + b * radius, to + a * radius, b, b, a, color, color, color)
		_triangle(to + a * radius, to + b * radius, to + axis * radius, a, b, axis, color, color, color)


## A tapered limb between two points.
## Six sides near the camera, four at medium detail, unless given.
func _trunk(from: Vector3, to: Vector3, bottom: float, top: float, sides := 0) -> void:
	if sides == 0:
		sides = 6 if _detail == Detail.FULL else 4
	var axis := (to - from).normalized()
	var side := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK).normalized()
	var other := axis.cross(side)
	for i in sides:
		var a := side * cos(TAU * i / sides) + other * sin(TAU * i / sides)
		var b := side * cos(TAU * (i + 1) / sides) + other * sin(TAU * (i + 1) / sides)
		_triangle(from + a * bottom, from + b * bottom, to + a * top, a, b, a, _bark, _bark, _bark)
		_triangle(from + b * bottom, to + b * top, to + a * top, b, b, a, _bark, _bark, _bark)


## One tier of a conifer: boughs of uneven length around the trunk.
func _boughs(base: float, tip: float, radius: float, count: int, shade: float) -> void:
	var turn := _rng.randf() * TAU
	for i in count:
		var angle := turn + TAU * i / count
		var next := turn + TAU * (i + 1) / count
		var middle := (angle + next) * 0.5
		var reach := radius * _rng.randf_range(0.75, 1.2)
		var end := Vector3(cos(middle) * reach, base - _rng.randf_range(0.0, 0.16) * radius, sin(middle) * reach)
		var a := Vector3(cos(angle), 0.0, sin(angle)) * radius * 0.45 + Vector3(0.0, base + radius * 0.11, 0.0)
		var b := Vector3(cos(next), 0.0, sin(next)) * radius * 0.45 + Vector3(0.0, base + radius * 0.11, 0.0)
		var top := Vector3(0.0, tip, 0.0)
		var outward := Vector3(cos(middle), 0.7, sin(middle)).normalized()
		var dark := _leaf_color(shade * 0.65)
		var light := _leaf_color(shade * 1.2)
		_triangle(a, end, top, outward, outward, Vector3.UP, dark, light, dark)
		_triangle(end, b, top, outward, outward, Vector3.UP, light, dark, dark)
		_triangle(a, b, end, outward, outward, outward, dark, dark, light)


## A mass of leaves: a core and many loose leaf sprays around it.
func _clump(center: Vector3, radius: Vector3, shade: float, leaf: float) -> void:
	# At medium detail a fuller core makes up for fewer sprays.
	var full := _detail == Detail.FULL
	_blob(center, radius * (0.68 if full else 0.85), shade * (0.72 if full else 0.85), not full)
	# Large leaves: fewer and bigger sprays.
	var sprays := int(26.0 / sqrt(leaf))
	if not full:
		sprays = maxi(sprays / 4, 3)
	for i in sprays:
		var direction := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		var at := center + direction * radius * _rng.randf_range(0.7, 1.12)
		var size := radius.x * _rng.randf_range(0.28, 0.44) * sqrt(leaf)
		var u := direction.cross(Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn())).normalized() * size
		var v := direction.cross(u).normalized() * size * 0.65
		var value := shade * (0.95 + 0.35 * direction.y) * _rng.randf_range(0.85, 1.15)
		var color := _leaf_color(value)
		# A diamond shaped spray.
		_triangle(at - u, at + v, at + u, direction, direction, direction, color, color, color)
		_triangle(at + u, at - v, at - u, direction, direction, direction, color, color, color)


## An angular boulder about 1 m in radius, half buried.
func _rock(detailed: bool) -> void:
	var points := {}
	var axes := [Vector3.RIGHT, Vector3.BACK, Vector3.LEFT, Vector3.FORWARD]
	var triangles := []
	for i in 4:
		for pole in [Vector3.UP, Vector3.DOWN]:
			var a: Vector3 = axes[i]
			var b: Vector3 = axes[(i + 1) % 4]
			if detailed:
				var ab := (a + b).normalized()
				var bp: Vector3 = (b + pole).normalized()
				var pa: Vector3 = (pole + a).normalized()
				triangles.append_array([[a, ab, pa], [ab, b, bp], [pa, bp, pole], [ab, bp, pa]])
			else:
				triangles.append([a, b, pole])
	for triangle in triangles:
		var corners := []
		for d: Vector3 in triangle:
			# Shared corners get the same random offset.
			var key := Vector3i((d * 100.0).round())
			if not points.has(key):
				points[key] = d * _rng.randf_range(0.6, 1.25) * Vector3(1.0, 0.7, 0.85) + Vector3(0.0, 0.25, 0.0)
			corners.append(points[key])
		var normal: Vector3 = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized()
		if normal.dot(triangle[0] + triangle[1] + triangle[2]) < 0.0:
			normal = -normal
		var value := _rng.randf_range(0.8, 1.15)
		var color := Color(value, value, value, 0.5)
		_triangle(corners[0], corners[1], corners[2], normal, normal, normal, color, color, color)


func _cone(base: float, tip: float, radius: float, sides: int, shade: float) -> void:
	var low := _leaf_color(shade * 0.7)
	var high := _leaf_color(shade * 1.2)
	var slope := radius / (tip - base)
	for i in sides:
		var a := Vector3(cos(TAU * i / sides), 0.0, sin(TAU * i / sides))
		var b := Vector3(cos(TAU * (i + 1) / sides), 0.0, sin(TAU * (i + 1) / sides))
		var up := Vector3(0.0, slope, 0.0)
		_triangle(a * radius + Vector3(0, base, 0), b * radius + Vector3(0, base, 0), Vector3(0, tip, 0),
			(a + up).normalized(), (b + up).normalized(), Vector3.UP, low, low, high)


## A rounded crown for distant plants: a six-sided bipyramid, rounder than an
## octahedron for half the triangles of a subdivided one.
func _spindle(center: Vector3, radius: Vector3, shade: float) -> void:
	for i in 6:
		var a := Vector3(cos(TAU * i / 6.0), 0.0, sin(TAU * i / 6.0))
		var b := Vector3(cos(TAU * (i + 1) / 6.0), 0.0, sin(TAU * (i + 1) / 6.0))
		_leaf(center, radius, shade, a, b, Vector3.UP)
		_leaf(center, radius, shade, b, a, Vector3.DOWN)


## An ellipsoid from an octahedron, subdivided once when `smooth`.
func _blob(center: Vector3, radius: Vector3, shade: float, smooth: bool) -> void:
	var axes := [Vector3.RIGHT, Vector3.BACK, Vector3.LEFT, Vector3.FORWARD]
	for i in 4:
		for pole in [Vector3.UP, Vector3.DOWN]:
			var a: Vector3 = axes[i]
			var b: Vector3 = axes[(i + 1) % 4]
			if smooth:
				var ab := (a + b).normalized()
				var bp: Vector3 = (b + pole).normalized()
				var pa: Vector3 = (pole + a).normalized()
				for face in [[a, ab, pa], [ab, b, bp], [pa, bp, pole], [ab, bp, pa]]:
					_leaf(center, radius, shade, face[0], face[1], face[2])
			else:
				_leaf(center, radius, shade, a, b, pole)


func _leaf(center: Vector3, radius: Vector3, shade: float, a: Vector3, b: Vector3, c: Vector3) -> void:
	var colors := []
	for d in [a, b, c]:
		# Darker underneath.
		var value: float = shade * (0.9 + 0.3 * d.y)
		colors.append(_leaf_color(value))
	_triangle(center + a * radius, center + b * radius, center + c * radius,
		a, b, c, colors[0], colors[1], colors[2])


func _triangle(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
		ca: Color, cb: Color, cc: Color) -> void:
	_vertices.append_array([a, b, c])
	_normals.append_array([na, nb, nc])
	_colors.append_array([ca, cb, cc])


## Indexed: corners with the same position, normal and color are shared, so
## the GPU shades them once.
func _commit() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var seen := {}
	for k in _vertices.size():
		var key := [_vertices[k], _normals[k], _colors[k]]
		var index: int = seen.get(key, -1)
		if index == -1:
			index = vertices.size()
			seen[key] = index
			vertices.append(_vertices[k])
			normals.append(_normals[k])
			colors.append(_colors[k])
		indices.append(index)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	# Float colors: shades go above 1.
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
