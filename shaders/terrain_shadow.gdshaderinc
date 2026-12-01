// Shadows cast by the relief, from the height maps of relief_shadow.gd.
// A ray goes from the point towards the star over the maps; the closest it
// passes over the ground, relative to the distance, gives a soft penumbra.

global uniform sampler2D relief_near;
global uniform sampler2D relief_far;
global uniform vec3 relief_near_origin;    // map centers, camera relative
global uniform vec3 relief_far_origin;
global uniform vec3 relief_near_east;
global uniform vec3 relief_near_north;
global uniform vec3 relief_far_east;
global uniform vec3 relief_far_north;
// x: near map extent, y: far map extent, z: planet radius, w: 1 when ready.
global uniform vec4 relief_info;

const float RELIEF_CELLS = 256.0;
// Half width of the penumbra, radians: wider than the star, the maps are coarse.
const float RELIEF_PENUMBRA = 0.012;

// Position and light direction in the tangent frame of a map: x east, y north, z up.
void relief_frame(vec3 position, vec3 light, vec3 origin, vec3 east, vec3 north,
		out vec3 p, out vec3 l) {
	vec3 up = cross(east, north);
	vec3 rel = position - origin;
	p = vec3(dot(rel, east), dot(rel, north), dot(rel, up));
	l = vec3(dot(light, east), dot(light, north), dot(light, up));
}

// Ground under a point of a map, in the map frame: the sphere curves away
// from the tangent plane.
float relief_ground(sampler2D map, vec2 at, float extent) {
	float h = textureLod(map, at / extent + 0.5, 0.0).r;
	return h - dot(at, at) / (2.0 * relief_info.z);
}

// 1 in the light, 0 in the shadow of the relief. `steps` trades quality for
// speed: plants use few.
float relief_light(vec3 position, vec3 light, int steps) {
	if (relief_info.w < 0.5) {
		return 1.0;
	}
	vec3 pn, ln, pf, lf;
	relief_frame(position, light, relief_near_origin, relief_near_east, relief_near_north, pn, ln);
	relief_frame(position, light, relief_far_origin, relief_far_east, relief_far_north, pf, lf);
	// Star overhead or set: nothing to cast.
	if (length(ln.xy) < 1e-3 || ln.z < -0.05) {
		return 1.0;
	}
	float near_extent = relief_info.x;
	float far_extent = relief_info.y;
	float near_cell = near_extent / RELIEF_CELLS;
	float far_cell = far_extent / RELIEF_CELLS;
	float inner = near_extent * 0.48;
	float outer = far_extent * 0.48;
	bool starts_near = max(abs(pn.x), abs(pn.y)) < inner;
	if (!starts_near && max(abs(pf.x), abs(pf.y)) >= outer) {
		return 1.0;
	}
	// Distant meshes are coarser than the maps and sink below them on ridges
	// and slopes: the ray starts no lower than the map, or the ground would
	// shadow itself.
	pn.z = max(pn.z, relief_ground(relief_near, pn.xy, near_extent));
	pf.z = max(pf.z, relief_ground(relief_far, pf.xy, far_extent));
	// The ray reaches the far edge of the far map in `steps` growing steps.
	float t = 2.0 * (starts_near ? near_cell : far_cell);
	float growth = pow(far_extent * 0.5 / t, 1.0 / float(steps));
	float lowest = 1.0;
	for (int i = 0; i < steps; i++) {
		vec3 qn = pn + ln * t;
		float gap;
		if (max(abs(qn.x), abs(qn.y)) < inner) {
			gap = qn.z - relief_ground(relief_near, qn.xy, near_extent) + near_cell * 0.7;
		} else {
			vec3 qf = pf + lf * t;
			if (max(abs(qf.x), abs(qf.y)) >= outer) {
				break;
			}
			gap = qf.z - relief_ground(relief_far, qf.xy, far_extent) + far_cell * 0.7;
		}
		lowest = min(lowest, gap / (t * RELIEF_PENUMBRA));
		if (lowest < -1.0) {
			break;
		}
		t *= growth;
	}
	return smoothstep(-1.0, 1.0, lowest);
}
