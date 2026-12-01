shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec3 foliage = vec3(0.16, 0.34, 0.10);
uniform vec3 rock = vec3(0.4, 0.37, 0.33);
uniform vec3 light_direction = vec3(0.0, 0.0, 1.0);
uniform vec3 sun_color = vec3(1.0);
uniform vec3 sky_color : source_color = vec3(0.35, 0.6, 1.0);
uniform bool real_sun = false;
uniform bool underwater = false;
uniform float wind = 1.0;

#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/plant_range.gdshaderinc"
#include "res://shaders/terrain_shadow.gdshaderinc"
#include "res://shaders/spectrum.gdshaderinc"

varying vec3 world_normal;
varying vec3 world_up;
varying vec3 world_position;
varying vec3 model_position;
// The air changes little across a plant: computed per vertex.
varying vec3 air_through;
varying vec3 air_light;
varying vec3 sun_through;
varying vec2 keep;

void vertex() {
	// The camera is at the world origin; MODEL_MATRIX includes the instance.
	vec3 base = MODEL_MATRIX[3].xyz;
	float distance_to_eye = length(base);
	keep = ring_keep(distance_to_eye);
	// Plants outside the ring collapse to a point and draw nothing.
	float size = ring_size(keep);

	// Wind, stronger towards the top.
	float phase = dot(base, vec3(0.13, 0.17, 0.11));
	float sway = (sin(TIME * 1.6 + phase) + sin(TIME * 3.7 + phase * 2.3) * (wind - 1.0) * 0.3)
		* 0.012 * min(wind, 3.0) * VERTEX.y;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
	model_position = VERTEX;
	// Rocks stay still.
	if (abs(COLOR.a - 0.5) < 0.25) {
		VERTEX.x -= sway;
		VERTEX.z -= sway * 0.6;
	}
	VERTEX *= size;

	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	world_up = MODEL_MATRIX[1].xyz;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	sun_through = atmo_sunlight(dot(normalize(world_up), light_direction));
	// The whole plant shares the light at its foot: a few steps are enough.
	if (size > 0.0) {
		sun_through *= relief_light(base + normalize(world_up) * 2.0, light_direction, relief_steps);
	}
	air_through = vec3(1.0);
	air_light = vec3(0.0);
	// Negligible for nearby plants.
	if (!underwater && size > 0.0 && distance_to_eye > 150.0) {
		air_light = atmo_scatter(normalize(world_position), length(world_position),
			light_direction, 4, air_through);
	}
}

void fragment() {
	if (ring_hidden(keep, FRAGCOORD.xy)) {
		discard;
	}
	vec3 up = normalize(world_up);
	vec3 normal = normalize(world_normal);
	// Foliage lets light through: soften towards the ground normal.
	if (COLOR.a > 0.75) {
		normal = normalize(mix(normal, up, 0.35));
	}

	// COLOR holds the vertex color times the instance tint.
	bool leaf = COLOR.a > 0.75;
	bool stone = !leaf && COLOR.a > 0.25;
	vec3 color = leaf ? foliage * COLOR.rgb : (stone ? rock * COLOR.rgb : COLOR.rgb);
	// Speckles break the flat faces, fading with distance.
	float seen = 1.0 - smoothstep(25.0, 90.0, length(world_position));
	if (seen > 0.0) {
		vec3 cell = floor(model_position * (leaf ? 9.0 : (stone ? 14.0 : 7.0)));
		cell.y = stone || leaf ? cell.y : floor(model_position.y * 1.5);
		float speck = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453) - 0.5;
		color *= 1.0 + speck * seen * (stone ? 0.35 : 0.45);
	}
	color = pow(max(color, vec3(0.0)), vec3(2.2));
	// Snow on what faces up, and rain darkens the rest.
	if (ground_snow > 0.0 || ground_wet > 0.0) {
		float reach = ground_weather_reach(camera_scaled + world_position * vec3(1.0, polar_squash, 1.0));
		float top = smoothstep(0.15, 0.65, dot(normalize(world_normal), up));
		float snowy = top * smoothstep(0.1, 0.6, ground_snow * reach) * (stone ? 1.0 : 0.85);
		color *= 1.0 - 0.25 * ground_wet * reach * (1.0 - snowy);
		color = mix(color, FRESH_SNOW, snowy);
	}

	float diffuse = max(dot(normal, light_direction), 0.0);
	// Less light reaches the foot of a plant.
	float occlusion = stone ? 1.0 : mix(0.78, 1.0, smoothstep(0.0, 5.0, model_position.y * 1.0 + (model_position.y < 0.7 ? model_position.y * 5.0 : 3.5)));
	vec3 starlight = mix(vec3(1.0), pow(sun_color, vec3(2.2)), 0.8);
	float ambient = 0.3;
	float daylight = 1.0;
	if (real_sun) {
		float elevation_sine = dot(up, light_direction);
		daylight = smoothstep(-0.15, 0.25, elevation_sine);
		diffuse *= smoothstep(-0.06, 0.08, elevation_sine);
		ambient = mix(0.035, 0.42, daylight);
	}
	vec3 direct = starlight * sun_through * (1.0 - weather_dim);
	vec3 fill = mix(starlight, sky_color * 1.3, 0.45 * atmo_strength);
	color *= (ambient * fill * (1.0 - 0.35 * weather_dim) + 1.15 * diffuse * direct
		+ vec3(0.6, 0.65, 0.85) * lightning) * occlusion;

	if (!underwater) {
		color = color * air_through + air_light * (1.0 - 0.6 * weather_dim);
		color = weather_apply(color, length(world_position));
	}
	// Plants on the shore fade out when seen from under water.
	ALBEDO = underwater ? color * exp(-length(world_position) / 30.0) : color;
	// Leaves shed heat by evaporation: a little cooler than the air.
	if (spectrum_mode == 1) {
		ALBEDO = spectrum_thermal(spectrum_temps.z - (stone ? 0.0 : 4.0), length(world_position));
	} else if (spectrum_mode == 2) {
		ALBEDO = spectrum_echo(normal, normalize(-world_position), length(world_position), TIME);
	}
}
