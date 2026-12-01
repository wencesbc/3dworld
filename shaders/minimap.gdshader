shader_type canvas_item;

// Orthographic globe drawn from an equirectangular height map.

uniform sampler2D height_map : filter_linear, repeat_enable;
uniform vec2 center = vec2(0.0);          // (longitude, latitude) in radians

#include "res://shaders/surface.gdshaderinc"

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	p.y = -p.y;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float z = sqrt(1.0 - r * r);

	float lon = center.x;
	float lat = center.y;
	vec3 east = vec3(-sin(lon), 0.0, -cos(lon));
	vec3 north = vec3(-sin(lat) * cos(lon), cos(lat), sin(lat) * sin(lon));
	vec3 up = vec3(cos(lat) * cos(lon), sin(lat), -cos(lat) * sin(lon));
	vec3 d = east * p.x + north * p.y + up * z;

	float point_lat = asin(clamp(d.y, -1.0, 1.0));
	float point_lon = atan(-d.z, d.x);
	vec2 uv = vec2(point_lon / TAU + 0.5, 0.5 - point_lat / PI);
	vec3 sampled = textureLod(height_map, uv, 0.0).rgb;
	float h = sampled.r;
	bool sea = has_sea() && h < sea_level;
	vec3 color = sea ? sea_color(sea_level - h, point_lat, point_lon, sampled.b)
		: ground_color(h, point_lat, point_lon, sampled.g, sampled.b);

	if (!sea && has_sea() && liquid != 2) {
		float river = smoothstep(0.1, 0.5, river_at(point_lat, point_lon));
		color = mix(color, vec3(0.20, 0.55, 0.80), river);
	}

	// Equator and a 30 degree graticule.
	vec2 degrees_at = degrees(vec2(point_lon, point_lat));
	float pixel = degrees(fwidth(d.y) + fwidth(d.x)) + 0.05;
	vec2 to_line = abs(mod(degrees_at + 15.0, 30.0) - 15.0);
	float meridian = (1.0 - smoothstep(0.0, pixel, to_line.x * cos(point_lat))) * step(abs(point_lat), 1.45);
	float parallel = 1.0 - smoothstep(0.0, pixel, to_line.y);
	color = mix(color, vec3(1.0), max(meridian, parallel) * 0.18);
	color = mix(color, vec3(1.0, 0.8, 0.2), (1.0 - smoothstep(0.0, pixel, abs(degrees_at.y))) * 0.7);

	color *= 0.55 + 0.45 * z;
	COLOR = vec4(color, 1.0 - smoothstep(0.985, 1.0, r));
}
