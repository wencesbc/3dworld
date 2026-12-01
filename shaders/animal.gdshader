shader_type spatial;
render_mode unshaded, cull_disabled;

// Animals from AnimalMeshes, moved by their rig (CUSTOM0, see animal_meshes.gd)
// and by what fauna.gd tracks per animal (INSTANCE_CUSTOM):
// x: stride phase, y: gait (0 still, 1 running), z: grazing (0..1), w: wing beat phase.

uniform vec3 light_direction = vec3(0.0, 0.0, 1.0);
uniform vec3 sun_color = vec3(1.0);
uniform vec3 sky_color : source_color = vec3(0.35, 0.6, 1.0);
uniform bool real_sun = false;
uniform bool underwater = false;

#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/terrain_shadow.gdshaderinc"
#include "res://shaders/spectrum.gdshaderinc"

varying vec3 world_normal;
varying vec3 world_up;
varying vec3 world_position;
varying vec3 air_through;
varying vec3 air_light;
varying vec3 sun_through;
// Parts that glow in the dark.
varying float glowing;

const float BODY = 0.0;
const float LEG = 1.0;
const float WING = 2.0;
const float TAIL = 3.0;
const float NECK = 4.0;
const float GLOW = 5.0;

void vertex() {
	vec4 rig = CUSTOM0;
	float part = rig.x;
	float stride = INSTANCE_CUSTOM.x + rig.y;
	float gait = INSTANCE_CUSTOM.y;
	vec3 v = VERTEX;
	if (abs(part - LEG) < 0.5) {
		// Swings about the hip, forwards and back.
		float angle = sin(stride) * 0.5 * gait;
		float drop = rig.w - v.y;
		v.y = rig.w - drop * cos(angle);
		v.z += drop * sin(angle);
		// The foot lifts on the way forward.
		v.y += max(cos(stride), 0.0) * 0.12 * drop * gait * rig.z;
	} else if (abs(part - WING) < 0.5) {
		float flap = sin(INSTANCE_CUSTOM.w) * 0.75;
		float reach = abs(v.x);
		v.y = rig.w + reach * sin(flap) * rig.z + (v.y - rig.w);
		v.x = sign(v.x) * reach * mix(1.0, cos(flap), rig.z);
	} else if (abs(part - TAIL) < 0.5 || (abs(part - GLOW) < 0.5 && rig.w > 0.0)) {
		// rig.w is the length of the tail.
		v.x += sin(stride * 0.5 + TIME * 1.7) * rig.z * rig.w * (0.15 + 0.2 * gait);
	} else if (abs(part - NECK) < 0.5) {
		// The head goes down to the ground to graze.
		float graze = INSTANCE_CUSTOM.z;
		v.y -= rig.z * graze * rig.w * 0.85;
		v.z -= rig.z * graze * rig.w * 0.25;
	}
	// The body bobs with each stride.
	if (abs(part - BODY) < 0.5) {
		v.y += abs(sin(INSTANCE_CUSTOM.x)) * gait * rig.w;
	}
	VERTEX = v;
	glowing = abs(part - GLOW) < 0.5 ? 1.0 : 0.0;

	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	world_up = normalize(MODEL_MATRIX[1].xyz);
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 base = MODEL_MATRIX[3].xyz;
	sun_through = atmo_sunlight(dot(world_up, light_direction))
		* relief_light(base + world_up, light_direction, 12);
	air_through = vec3(1.0);
	air_light = vec3(0.0);
	if (!underwater && length(base) > 150.0) {
		air_light = atmo_scatter(normalize(world_position), length(world_position), light_direction, 4, air_through);
	}
}

void fragment() {
	vec3 up = world_up;
	vec3 normal = normalize(world_normal);
	vec3 color = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	if (ground_snow > 0.0) {
		float reach = ground_weather_reach(camera_scaled + world_position * vec3(1.0, polar_squash, 1.0));
		color = mix(color, FRESH_SNOW, smoothstep(0.4, 0.8, dot(normal, up)) * smoothstep(0.2, 0.8, ground_snow * reach) * 0.6);
	}

	// Fur and skin scatter: soft wrap lighting.
	float diffuse = clamp((dot(normal, light_direction) + 0.35) / 1.35, 0.0, 1.0);
	vec3 starlight = mix(vec3(1.0), pow(sun_color, vec3(2.2)), 0.8);
	float ambient = 0.3;
	float daylight = 1.0;
	if (real_sun) {
		float elevation_sine = dot(up, light_direction);
		daylight = smoothstep(-0.15, 0.25, elevation_sine);
		diffuse *= smoothstep(-0.06, 0.08, elevation_sine);
		ambient = mix(0.035, 0.42, daylight);
	}
	// Less light underneath.
	float occlusion = mix(0.65, 1.0, clamp(dot(normal, up) * 0.5 + 0.5, 0.0, 1.0));
	vec3 direct = starlight * sun_through * (1.0 - weather_dim);
	vec3 fill = mix(starlight, sky_color * 1.3, 0.45 * atmo_strength);
	color *= (ambient * fill * (1.0 - 0.35 * weather_dim) + 1.1 * diffuse * direct
		+ vec3(0.6, 0.65, 0.85) * lightning) * occlusion;

	// Light of its own, plain in the dark.
	if (glowing > 0.5) {
		color += pow(COLOR.rgb, vec3(2.2)) * (0.4 + 2.2 * (1.0 - daylight));
	}

	if (!underwater) {
		color = color * air_through + air_light * (1.0 - 0.6 * weather_dim);
		color = weather_apply(color, length(world_position));
	}
	ALBEDO = color;
	// Bodies run warmer than the air.
	if (spectrum_mode == 1) {
		ALBEDO = spectrum_thermal(spectrum_temps.z + spectrum_temps.w * (glowing > 0.5 ? 1.3 : 1.0), length(world_position));
	} else if (spectrum_mode == 2) {
		ALBEDO = spectrum_echo(normal, normalize(-world_position), length(world_position), TIME);
	}
}
