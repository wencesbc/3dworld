shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Soft shadow under each plant, stretched away from the star. The disc is one
// unit wide and takes the same instance transforms as the plants.

uniform vec3 light_direction = vec3(0.0, 1.0, 0.0);
uniform float strength = 0.3;
// Size of the crown and height of its middle, in model meters.
uniform float crown = 3.0;
uniform float height = 6.0;
uniform float weather_dim = 0.0;
// Shadows of distant plants are not worth drawing.
const float SHADOW_FAR = 600.0;

#include "res://shaders/plant_range.gdshaderinc"
#include "res://shaders/terrain_shadow.gdshaderinc"
#include "res://shaders/spectrum.gdshaderinc"

varying float fade;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	float scale = length(MODEL_MATRIX[1].xyz);
	float sine = dot(up, light_direction);
	vec3 flat_light = light_direction - up * sine;
	float reach = length(flat_light);
	vec3 away = reach > 0.001 ? -flat_light / reach : normalize(cross(up, vec3(0.3, 0.1, 0.9)));
	vec3 side = cross(up, away);
	// Longer shadows for a low star, up to a limit.
	float shift = min(height * reach / max(sine, 0.25), height * 3.0);
	float along = crown + shift * 0.5;
	vec3 offset = away * (shift * 0.5 + VERTEX.x * along) + side * (VERTEX.z * crown);
	vec3 position = base + (offset + up * 0.3) * scale;
	// Pulled towards the camera so uneven ground does not swallow it.
	position -= normalize(position) * min(length(position) * 0.012, 1.5);
	float distance_to_eye = length(base);
	// Same cross-fade as the plants, as opacity: shadows blend smoothly.
	vec2 keep = ring_keep(distance_to_eye);
	fade = keep.x * keep.y * smoothstep(0.0, 0.18, sine)
		* (1.0 - smoothstep(SHADOW_FAR * 0.6, SHADOW_FAR, distance_to_eye / lod_scale));
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(position, 1.0);
	// No plant shadow inside the shadow of a mountain.
	if (fade > 0.0) {
		fade *= relief_light(base + up * 2.0, light_direction, relief_steps);
	}
	// Contact shadows are a thing of visible light.
	if (spectrum_mode != 0) {
		fade = 0.0;
	}
	if (fade <= 0.0) {
		POSITION = vec4(0.0);
	}
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	ALBEDO = vec3(0.0);
	ALPHA = strength * (1.0 - weather_dim) * fade * (1.0 - smoothstep(0.35, 1.0, r));
}
