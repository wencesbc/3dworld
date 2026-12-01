shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec3 light_direction = vec3(0.0, 0.0, 1.0);
uniform vec3 planet_center = vec3(0.0);
uniform float exaggeration = 1.0;
uniform bool show_graticule = false;
uniform bool show_lod = false;
uniform bool show_colors = true;
uniform vec3 sky_color : source_color = vec3(0.35, 0.6, 1.0);
uniform vec3 sun_color = vec3(1.0);
uniform bool real_sun = false;            // night side, instead of a headlight
uniform float veil = 0.0;                 // clouds hiding the surface

uniform bool underwater = false;
uniform vec3 water_fog : source_color = vec3(0.03, 0.22, 0.30);

#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/terrain_shadow.gdshaderinc"
#include "res://shaders/satellites.gdshaderinc"
#include "res://shaders/spectrum.gdshaderinc"

instance uniform float level = 0.0;
instance uniform vec3 detail_offset = vec3(0.0);
// Distance at which the chunk has become its parent.
instance uniform float morph_end = 1.0e12;

varying vec3 world_normal;
varying vec3 world_position;
varying float elevation;
varying vec2 climate;                     // moisture, weather
varying vec3 detail_position;
varying float depth;                      // water over the ground, meters

void vertex() {
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	elevation = CUSTOM0.x;
	climate = CUSTOM0.yz;

	float fresh = CUSTOM0.w;

	// Geomorphing: towards the far end of its range a chunk takes the shape of
	// its parent, so neighbors of different levels match.
	vec3 seen = world_position;
	// Rivers and lakes go with the sea: hidden, or a dry world.
	bool wet = sea_level > -1.0e8;
	float surface_depth = wet ? max(sea_level - elevation, fresh) : -1.0;
	if (!underwater && surface_depth > 0.0) {
		seen += normalize(world_position - planet_center) * surface_depth;
	}
	float morph = smoothstep(morph_end * 0.7, morph_end * 0.97, length(seen));
	VERTEX += CUSTOM1.xyz * morph;
	world_position += CUSTOM1.xyz * morph;
	elevation = mix(elevation, CUSTOM1.w, morph);
	fresh = mix(fresh, CUSTOM2.w, morph);
	world_normal = normalize(mix(world_normal, (MODEL_MATRIX * vec4(CUSTOM2.xyz, 0.0)).xyz, morph));
	NORMAL = normalize(mix(NORMAL, CUSTOM2.xyz, morph));

	depth = wet ? max(sea_level - elevation, fresh) : sea_level - elevation;
	// The sea is the same mesh: submerged vertices rise to the surface.
	if (depth > 0.0 && !underwater) {
		vec3 rise = normalize(world_position - planet_center) * depth;
		VERTEX += rise;
		world_position += rise;
	}
	detail_position = VERTEX + detail_offset;
}

#include "res://shaders/ground.gdshaderinc"

// Surface normal of small moving waves. Fades out with distance.
vec3 wave_normal(vec3 up, vec3 position, float pixel) {
	vec3 tilt = vec3(0.0);
	float cell = 2.0;
	for (int i = 0; i < 3; i++) {
		float weight = 1.0 - smoothstep(cell * 0.15, cell * 0.6, pixel);
		if (weight > 0.0) {
			vec3 p = position + vec3(0.7, 0.2, 0.5) * TIME * sqrt(cell);
			float e = cell * 0.25;
			float base = value_noise(p, cell);
			tilt += vec3(
				value_noise(p + vec3(e, 0.0, 0.0), cell) - base,
				value_noise(p + vec3(0.0, e, 0.0), cell) - base,
				value_noise(p + vec3(0.0, 0.0, e), cell) - base) * weight * 0.25;
		}
		cell *= 4.0;
	}
	tilt -= up * dot(tilt, up);
	return normalize(up + tilt);
}

// Anti-aliased line coverage for a coordinate repeating every `spacing`.
float grid_line(float value, float spacing, float width) {
	float scaled = value / spacing;
	float d = abs(fract(scaled - 0.5) - 0.5);
	float pixel = max(fwidth(scaled), 1e-7);
	return 1.0 - smoothstep(width * 0.5, width * 0.5 + 1.0, d / pixel);
}

float single_line(float value, float width) {
	float pixel = max(fwidth(value), 1e-7);
	return 1.0 - smoothstep(width * 0.5, width * 0.5 + 1.0, abs(value) / pixel);
}

void fragment() {
	vec3 up = normalize(world_position - planet_center);
	vec3 normal = normalize(world_normal);
	float steepness = 1.0 - clamp(dot(normal, up), 0.0, 1.0);

	// Stronger relief shading from far away, where slopes average out.
	vec3 slope = normal / max(dot(normal, up), 0.15) - up;
	vec3 shading_normal = normalize(up + slope * exaggeration);

	// The camera is at the world origin.
	vec3 to_eye = normalize(-world_position);

	float pixel = length(fwidth(detail_position));
	bool water = depth > 0.0 && !underwater;
	float lat = radians(UV.y);
	float lon = radians(UV.x);
	bool ice = water && frozen_sea(lat, lon, climate.y);
	vec3 color;
	if (water) {
		color = show_colors ? pow(sea_color(depth, lat, lon, climate.y), vec3(2.2)) : vec3(0.08);
		if (ice) {
			shading_normal = up;
			color *= 0.93 + 0.14 * value_noise(detail_position, 8.0);
		} else {
			shading_normal = wave_normal(up, detail_position, pixel);
		}
	} else {
		color = vec3(0.35);
		vec3 cover = vec3(0.0);
		if (show_colors) {
			vec3 land = ground_surface(elevation, lat, lon, climate.x, climate.y, cover);
			// Far away rivers are thinner than the mesh: drawn from a map.
			float far_view = smoothstep(500.0, 2500.0, length(fwidth(world_position)));
			if (far_view > 0.0 && has_sea() && liquid != 2) {
				float river = smoothstep(0.08, 0.45, river_at(lat, lon)) * far_view;
				river *= 1.0 - cover.z;
				land = mix(land, sea_color(25.0, lat, lon, climate.y), river * 0.85);
			}
			color = pow(land, vec3(2.2));
		}
		// Bare rock on steep ground, with broken edges.
		float broken = steepness + (value_noise(detail_position, 8.0) - 0.5) * 0.12;
		float rock = smoothstep(0.08, 0.28, broken);
		if (show_colors) {
			color = mix(color, pow(ground_0, vec3(2.2)) * 0.55, rock * 0.75);
		}
		vec4 weights = vec4(rock, cover * (1.0 - rock));
		vec3 tint;
		float relief = ground_relief(detail_position, up, weights, pixel, tint);
		color *= tint;
		// Bump normal from how the relief changes between neighbor pixels.
		float near_enough = 1.0 - smoothstep(0.25, 1.0, pixel);
		if (near_enough > 0.0) {
			float step_size = clamp(pixel, 0.02, 0.5);
			vec3 side = normalize(cross(up, vec3(0.31, 0.12, 0.94)));
			vec3 forward = cross(up, side);
			vec3 unused;
			float east = ground_relief(detail_position + side * step_size, up, weights, pixel, unused);
			float north = ground_relief(detail_position + forward * step_size, up, weights, pixel, unused);
			vec3 gradient = side * (east - relief) / step_size + forward * (north - relief) / step_size;
			shading_normal = normalize(shading_normal - gradient * near_enough * 0.45);
		}
	}

	if (show_lod) {
		vec3 tint = 0.5 + 0.5 * cos(6.2831 * (level / 7.0 + vec3(0.0, 0.33, 0.67)));
		color = mix(color, tint, 0.45);
		vec2 border = min(UV2, 1.0 - UV2) / max(fwidth(UV2), vec2(1e-7));
		color = mix(color, vec3(1.0), 1.0 - smoothstep(0.5, 1.5, min(border.x, border.y)));
	}

	if (show_graticule) {
		float lines = max(grid_line(UV.x, 10.0, 1.0), grid_line(UV.y, 10.0, 1.0));
		color = mix(color, vec3(0.6, 0.75, 0.9), lines * 0.5);
		color = mix(color, vec3(1.0, 0.8, 0.2), single_line(UV.y, 2.0));
		color = mix(color, vec3(1.0, 0.35, 0.25), single_line(UV.x, 2.0));
	}

	float diffuse = max(dot(shading_normal, light_direction), 0.0);
	// Keeps the limb darker, whatever the local slope.
	float globe = max(dot(up, light_direction), 0.0);
	float ambient = 0.15;
	// Brightness of the sky over this point.
	float daylight = 1.0;
	if (real_sun) {
		float elevation_sine = dot(up, light_direction);
		daylight = smoothstep(-0.15, 0.25, elevation_sine);
		// No direct light once the star is below the horizon.
		diffuse *= smoothstep(-0.06, 0.08, elevation_sine);
		ambient = mix(0.03, 0.2, daylight);
	}
	vec3 point_scaled = camera_scaled + world_position * vec3(1.0, polar_squash, 1.0);
	float ground_pixel = length(fwidth(world_position));

	// Fresh snow settles on level ground first, in patches while thin; rain
	// darkens the rest and makes it shine.
	float wet_sheen = 0.0;
	if (!water && (ground_wet > 0.0 || ground_snow > 0.0)) {
		float reach = ground_weather_reach(point_scaled);
		float level_ground = smoothstep(0.55, 0.9, dot(normal, up));
		float patches = value_noise(detail_position, 7.0) * 0.6 + value_noise(detail_position, 41.0) * 0.4;
		patches = mix(patches, 0.5, smoothstep(2.0, 20.0, pixel));
		float snow = smoothstep(patches, patches + 0.12, ground_snow * reach * 1.1) * level_ground;
		wet_sheen = ground_wet * reach * (1.0 - snow);
		color *= 1.0 - 0.45 * wet_sheen;
		color = mix(color, FRESH_SNOW, snow);
	}
	diffuse *= 1.0 - 0.55 * cloud_shadow(point_scaled, light_direction, ground_pixel, TIME);
	// The air reddens a low star, and the sky lights the shade with its color.
	float sun_mu = dot(up, light_direction);
	vec3 starlight = mix(vec3(1.0), pow(sun_color, vec3(2.2)), 0.8);
	vec3 direct = starlight * atmo_sunlight(sun_mu) * (1.0 - weather_dim);
	// Mountains block the star, and rings dim it.
	if (sun_mu > -0.1) {
		direct *= relief_light(world_position, light_direction, 48);
		direct *= ring_shadow(world_position);
	}
	vec3 fill = mix(starlight, pow(sky_color, vec3(1.0)) * 1.3, 0.45 * atmo_strength);
	color *= ambient * fill * (1.0 - 0.35 * weather_dim) + 1.15 * diffuse * mix(1.0, globe, 0.3) * direct
		+ vec3(0.6, 0.65, 0.85) * lightning;

	if (water && !ice) {
		// Sky reflected at grazing angles, and the glint of the star.
		float fresnel = pow(1.0 - clamp(dot(shading_normal, to_eye), 0.0, 1.0), 5.0);
		vec3 mirrored = reflect(-to_eye, shading_normal);
		mirrored = normalize(mirrored + up * max(0.02 - dot(mirrored, up), 0.0));
		vec3 through;
		vec3 overhead = atmo_scatter(mirrored, 1.0e12, light_direction, 6, through);
		vec3 far_sky = sky_color * (0.25 + 0.5 * globe) * daylight * atmo_strength;
		overhead = mix(overhead, far_sky, smoothstep(2.0e4, 2.0e5, camera_height));
		color = mix(color, overhead, 0.02 + 0.75 * fresnel);
		vec3 halfway = normalize(light_direction + to_eye);
		float glint = pow(max(dot(shading_normal, halfway), 0.0), 250.0);
		float strength = mix(0.9, 0.2, smoothstep(5.0e4, 3.0e6, length(world_position)));
		color += direct * glint * strength * daylight;
	}

	if (wet_sheen > 0.0) {
		float fresnel = pow(1.0 - clamp(dot(shading_normal, to_eye), 0.0, 1.0), 5.0);
		vec3 far_sky = sky_color * (0.25 + 0.5 * globe) * daylight * atmo_strength;
		// A damp film, not a puddle: a faint sky at grazing angles.
		color = mix(color, far_sky * 0.7, wet_sheen * (0.02 + 0.14 * fresnel));
		vec3 halfway = normalize(light_direction + to_eye);
		color += direct * pow(max(dot(shading_normal, halfway), 0.0), 90.0) * 0.3 * wet_sheen * daylight;
	}

	// Thick atmospheres hide the ground from space.
	color = mix(color, sky_color * (0.25 + 0.75 * globe) * (0.03 + 0.97 * daylight), veil);

	if (!underwater) {
		vec3 through;
		vec3 scattered = atmo_scatter(-to_eye, length(world_position), light_direction, 10, through);
		color = color * through + scattered * (1.0 - 0.6 * weather_dim);
		color = weather_apply(color, length(world_position));

		float cloud_distance;
		vec4 cloud = cloud_render(-to_eye, length(world_position), light_direction,
			starlight, TIME, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y), cloud_distance);
		if (cloud.a > 0.0) {
			vec3 lit = cloud.rgb * atmo_sunlight(sun_mu + 0.04);
			vec3 before = atmo_scatter(-to_eye, cloud_distance, light_direction, 6, through);
			color = mix(color, weather_apply(lit * through + before, cloud_distance * 0.15), cloud.a);
		}
	}

	// Rings between a camera in space and the ground.
	vec4 ring = rings_along(normalize(world_position), length(world_position));
	if (ring.a > 0.0) {
		color = mix(color, ring.rgb * starlight, ring.a);
	}

	if (underwater) {
		// Water absorbs red first, and hides everything a short way off.
		float below = max(depth, 0.0);
		vec3 filtered = color * exp(-vec3(0.09, 0.025, 0.018) * below);
		float clarity = exp(-length(world_position) / 45.0);
		color = mix(water_fog * exp(-below * 0.012) * (0.05 + 0.95 * daylight), filtered, clarity);
	}

	if (spectrum_mode == 1) {
		float above = has_sea() ? elevation - sea_level : elevation;
		float kelvin = surface_temperature(lat, lon, max(above, 0.0), climate.y);
		// Sunlit dry ground warms up; water barely does.
		kelvin += (water ? 3.0 : 16.0) * diffuse * daylight;
		color = spectrum_thermal(kelvin, length(world_position));
	} else if (spectrum_mode == 2) {
		color = spectrum_echo(normal, to_eye, length(world_position), TIME);
	}
	ALBEDO = color;
}
