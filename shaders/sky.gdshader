shader_type sky;

// Black space with stars, or the sky seen from inside an atmosphere, with the
// disc of the star.

uniform vec3 local_up = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color : source_color = vec3(1.0);
uniform float veil = 0.0;                 // overcast hiding the star and the stars
uniform float sun_radius = 0.0047;        // apparent radius, radians
uniform bool show_sun = false;
uniform float daylight = 1.0;             // 0 at night
uniform bool underwater = false;
uniform vec3 water_fog : source_color = vec3(0.03, 0.22, 0.30);
uniform float water_depth = 1.0;          // of the camera

#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/satellites.gdshaderinc"
#include "res://shaders/spectrum.gdshaderinc"

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 color = vec3(0.0015, 0.002, 0.004);

	vec3 cell = floor(EYEDIR * 260.0);
	float brightness = step(0.9975, hash(cell));
	float star = brightness * (1.0 - smoothstep(0.1, 0.45, length(fract(EYEDIR * 260.0) - 0.5)));
	vec3 stars = vec3(star * (0.2 + 0.8 * hash(cell + 7.0)));

	vec3 through;
	vec3 scattered = atmo_scatter(EYEDIR, 1.0e12, sun_direction, 16, through);
	// A bright sky hides the stars.
	float brightness_here = dot(scattered, vec3(0.2126, 0.7152, 0.0722));
	color += stars * (1.0 - smoothstep(0.004, 0.08, brightness_here));
	// Moons and rings, seen through the air.
	vec3 starlight = sun_color * 1.4;
	vec4 moon = moon_discs(EYEDIR);
	color = mix(color, moon.rgb * starlight, moon.a);
	vec4 ring = rings_along(EYEDIR, 1.0e12);
	color = mix(color, ring.rgb * starlight, ring.a);
	color *= through * (1.0 - veil);

	if (show_sun) {
		float angle = acos(clamp(dot(EYEDIR, sun_direction), -1.0, 1.0));
		float disc = 1.0 - smoothstep(sun_radius * 0.9, sun_radius * 1.1, angle);
		color = mix(color, sun_color * 4.0 * through * (1.0 - veil), disc);
	}
	color += scattered * (1.0 - 0.6 * weather_dim);

	float cloud_distance;
	vec4 cloud = cloud_render(EYEDIR, 1.0e12, sun_direction, sun_color * sun_color, TIME,
		0.0009, cloud_distance);
	if (cloud.a > 0.0) {
		vec3 lit = cloud.rgb * atmo_sunlight(dot(local_up, sun_direction) + 0.04);
		vec3 before = atmo_scatter(EYEDIR, cloud_distance, sun_direction, 6, through);
		color = mix(color, lit * through + before, cloud.a);
	}
	color += vec3(0.5, 0.55, 0.75) * lightning * (0.15 + cloud.a);
	// Rain, snow and dust hide the horizon first.
	color = weather_apply(color, 900.0 / max(dot(EYEDIR, local_up) + 0.08, 0.04));

	if (underwater) {
		float upward = dot(EYEDIR, local_up);
		vec3 murk = water_fog * exp(-water_depth * 0.012) * (0.05 + 0.95 * daylight);
		color = murk * mix(0.5, 1.0, smoothstep(-0.7, 0.1, upward));
		if (upward > 0.05) {
			// The surface from below: a bright rippling window.
			vec2 plane = (EYEDIR - local_up * upward).xz / upward * water_depth;
			float ripple = sin(plane.x * 1.3 + TIME * 1.7) * sin(plane.y * 1.1 - TIME * 1.3)
				+ sin((plane.x + plane.y) * 0.7 + TIME);
			float window = smoothstep(0.35, 0.95, upward) * exp(-water_depth * 0.05);
			color = mix(color, vec3(0.55, 0.85, 0.9) * daylight * (0.85 + 0.15 * ripple), window * 0.8);
		}
	}
	if (spectrum_mode == 1) {
		// Cold sky, the star a white blaze.
		float span = max(spectrum_temps.y - spectrum_temps.x, 1.0);
		color = spectrum_heat_color((spectrum_temps.z - 40.0 - spectrum_temps.x) / span) * 0.35;
		if (show_sun) {
			float angle = acos(clamp(dot(EYEDIR, sun_direction), -1.0, 1.0));
			color = mix(color, vec3(1.0), 1.0 - smoothstep(sun_radius * 0.9, sun_radius * 1.4, angle));
		}
	} else if (spectrum_mode == 2) {
		// Nothing echoes from the open sky.
		color = vec3(0.0);
	}
	COLOR = color;
}
