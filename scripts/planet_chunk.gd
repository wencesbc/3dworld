class_name PlanetChunk
## One node of the cube-sphere quadtree.

const QUADS := 32                         # quads per chunk side

## Per cube face: [normal, u axis, v axis], with u x v = normal.
const FACES := [
	[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
	[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
	[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
	[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
]

var face: int
var level: int
var u0: float                             # face coordinates in [-1, 1]
var v0: float
var span: float

var direction: Vector3                    # unit-sphere direction of the center
var angular_radius: float                 # radians, on the unit sphere
var size: float                           # approximate edge length in meters
var center: PackedFloat64Array            # absolute position, mesh origin
var radius: float                         # bounding radius in meters
var max_height := 0.0
var min_height := 0.0
var center_height := 0.0
var heights := PackedFloat32Array()       # vertex grid, for ground queries
var tops := PackedFloat32Array()          # same, with rivers and lakes

var children: Array[PlanetChunk] = []
var instance: MeshInstance3D
var building := false
var last_used := 0


func _init(terrain: Terrain, p_face: int, p_level: int, p_u0: float, p_v0: float) -> void:
	face = p_face
	level = p_level
	u0 = p_u0
	v0 = p_v0
	span = 2.0 / (1 << level)

	var d := unit(face, u0 + span * 0.5, v0 + span * 0.5)
	direction = Vector3(d[0], d[1], d[2])
	angular_radius = 0.0
	for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
		var c := unit(face, u0 + span * corner.x, v0 + span * corner.y)
		var dot: float = d[0] * c[0] + d[1] * c[1] + d[2] * c[2]
		angular_radius = maxf(angular_radius, acos(clampf(dot, -1.0, 1.0)))
	size = angular_radius * terrain.a * sqrt(2.0)
	# Estimates until the mesh is built.
	center = PackedFloat64Array([d[0] * terrain.a, d[1] * terrain.b, d[2] * terrain.a])
	radius = angular_radius * terrain.a


## Unit-sphere direction for face coordinates, in double precision.
## The tangent warp evens out cell sizes between face centers and corners.
static func unit(p_face: int, u: float, v: float) -> PackedFloat64Array:
	var s := tan(u * PI / 4.0)
	var t := tan(v * PI / 4.0)
	var n: Vector3 = FACES[p_face][0]
	var ua: Vector3 = FACES[p_face][1]
	var va: Vector3 = FACES[p_face][2]
	# Face axes only hold 0 and +-1, so these products are exact.
	var x: float = n.x + ua.x * s + va.x * t
	var y: float = n.y + ua.y * s + va.y * t
	var z: float = n.z + ua.z * s + va.z * t
	var length := sqrt(x * x + y * y + z * z)
	return PackedFloat64Array([x / length, y / length, z / length])


## Face and face coordinates of a unit-sphere direction: inverse of `unit`.
static func locate(x: float, y: float, z: float) -> Array:
	var best := 0
	var best_dot := -INF
	for i in 6:
		var n: Vector3 = FACES[i][0]
		var dot: float = x * n.x + y * n.y + z * n.z
		if dot > best_dot:
			best = i
			best_dot = dot
	var ua: Vector3 = FACES[best][1]
	var va: Vector3 = FACES[best][2]
	var u: float = atan((x * ua.x + y * ua.y + z * ua.z) / best_dot) * 4.0 / PI
	var v: float = atan((x * va.x + y * va.y + z * va.z) / best_dot) * 4.0 / PI
	return [best, u, v]


## Value of a vertex grid (`heights` or `tops`) at face coordinates inside this
## chunk: the height of the built mesh.
func mesh_height(u: float, v: float, grid: PackedFloat32Array) -> float:
	var side := QUADS + 1
	var gx := clampf((u - u0) / span * QUADS, 0.0, QUADS)
	var gy := clampf((v - v0) / span * QUADS, 0.0, QUADS)
	var i := mini(int(gx), QUADS - 1)
	var j := mini(int(gy), QUADS - 1)
	var x := gx - i
	var y := gy - j
	var k := j * side + i
	# Same diagonal as the triangles of the mesh.
	if x + y <= 1.0:
		return grid[k] + (grid[k + 1] - grid[k]) * x + (grid[k + side] - grid[k]) * y
	var corner := grid[k + side + 1]
	return corner + (grid[k + side] - corner) * (1.0 - x) + (grid[k + 1] - corner) * (1.0 - y)


## Computes the mesh data in C#. Runs on worker threads: only reads immutable
## fields.
func generate(terrain: Terrain) -> Dictionary:
	return terrain.generator.GenerateChunk(face, u0, v0, span, QUADS, size, direction)
