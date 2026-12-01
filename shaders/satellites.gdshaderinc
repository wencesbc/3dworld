// Moons and rings (see satellites.gd), drawn analytically: in the sky, in
// front of the planet seen from space, and the shadow of the rings on it.
// Include after clouds.gdshaderinc, which has cloud_noise().

uniform vec3 star_direction = vec3(0.0, 1.0, 0.0);   // the real star, unlike a headlight

uniform int moon_count = 0;
uniform vec4 moon_direction[4];           // xyz from the camera, w angular radius
uniform vec4 moon_color[4];               // albedo
uniform vec4 moon_facing[4];              // from the moon towards the planet

uniform float ring_inner = 0.0;           // meters from the center, 0 for none
uniform float ring_outer = 0.0;
uniform float ring_opacity = 0.0;
uniform vec3 ring_color = vec3(0.8);
uniform float ring_seed = 0.0;
uniform vec3 ring_center = vec3(0.0);     // planet center, camera relative
uniform float ring_planet_radius = 6.4e6;

// Share of the light the rings stop at `r` meters from the center: bands, a
// wide gap, soft edges.
float ring_density(float r) {
	if (r <= ring_inner || r >= ring_outer) {
		return 0.0;
	}
	float x = (r - ring_inner) / (ring_outer - ring_inner);
	float bands = 0.55 + 0.22 * sin(x * 37.0 + ring_seed) + 0.14 * sin(x * 113.0 + ring_seed * 1.7)
		+ 0.09 * sin(x * 291.0 + ring_seed * 2.3);
	float gap = 1.0 - smoothstep(0.0, 0.025, abs(x - (0.35 + 0.4 * fract(ring_seed * 0.37))));
	float edges = smoothstep(0.0, 0.05, x) * (1.0 - smoothstep(0.9, 1.0, x));
	return clamp(bands, 0.0, 1.0) * edges * (1.0 - gap) * ring_opacity;
}

// Whether the planet stands on a ray from `origin` (relative to its center).
bool ring_planet_blocks(vec3 origin, vec3 direction) {
	float b = dot(origin, direction);
	float c = dot(origin, origin) - ring_planet_radius * ring_planet_radius;
	float discriminant = b * b - c;
	return discriminant > 0.0 && -b - sqrt(discriminant) > 0.0;
}

// The rings crossed by a ray from the camera within `limit` meters: lit color
// (to multiply by the starlight) and coverage.
vec4 rings_along(vec3 direction, float limit) {
	if (ring_outer <= 0.0 || abs(direction.y) < 1e-6) {
		return vec4(0.0);
	}
	vec3 origin = -ring_center;
	float t = -origin.y / direction.y;
	if (t <= 0.0 || t > limit) {
		return vec4(0.0);
	}
	vec3 hit = origin + direction * t;
	float density = ring_density(length(hit.xz));
	if (density <= 0.0) {
		return vec4(0.0);
	}
	// The lit face is brighter than the one seen through.
	float lit_face = sign(star_direction.y) == sign(origin.y) ? 1.0 : 0.4;
	float shade = (0.2 + 0.8 * sqrt(abs(star_direction.y))) * lit_face;
	if (ring_planet_blocks(hit, star_direction)) {
		shade *= 0.06;
	}
	return vec4(ring_color * shade, density);
}

// Starlight let through by the rings towards a point (camera relative).
float ring_shadow(vec3 position) {
	if (ring_outer <= 0.0 || abs(star_direction.y) < 1e-4) {
		return 1.0;
	}
	vec3 p = position - ring_center;
	float t = -p.y / star_direction.y;
	if (t <= 0.0) {
		return 1.0;
	}
	return 1.0 - 0.85 * ring_density(length((p + star_direction * t).xz));
}

// Moon discs in a direction: color (to multiply by the starlight) and coverage.
vec4 moon_discs(vec3 direction) {
	vec4 result = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		if (i >= moon_count) {
			break;
		}
		vec3 center = moon_direction[i].xyz;
		float radius = moon_direction[i].w;
		float cosine = dot(direction, center);
		if (cosine < cos(radius * 1.05)) {
			continue;
		}
		// The point of the sphere seen in this direction.
		vec3 offset = (direction - center * cosine) / sin(radius);
		float r2 = dot(offset, offset);
		if (r2 >= 1.0) {
			continue;
		}
		vec3 normal = offset - center * sqrt(1.0 - r2);
		float lit = smoothstep(-0.04, 0.12, dot(normal, star_direction));
		// A fixed face: moons show the same side to their planet.
		vec3 facing = moon_facing[i].xyz;
		vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), facing));
		vec3 local = vec3(dot(normal, side), dot(normal, cross(facing, side)), dot(normal, facing));
		float seas = smoothstep(0.5, 0.62, cloud_noise(local * 2.2 + float(i) * 17.0));
		float speckle = cloud_noise(local * 11.0 + float(i) * 5.0);
		vec3 albedo = moon_color[i].rgb * (1.0 - 0.38 * seas) * (0.85 + 0.3 * speckle);
		// A little light from the planet on the dark side.
		vec3 c = albedo * (lit + 0.015);
		float coverage = 1.0 - smoothstep(0.94, 1.0, sqrt(r2));
		result = vec4(mix(result.rgb, c, coverage), max(result.a, coverage));
	}
	return result;
}
