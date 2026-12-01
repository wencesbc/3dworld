// Seeing in other ranges than visible light, like the animals of a dark
// world would: 0 visible, 1 thermal infrared, 2 echoes (sound).

global uniform int spectrum_mode;
// x, y: coldest and hottest temperatures shown (K); z: air near the observer;
// w: how much warmer than the air animal bodies are.
global uniform vec4 spectrum_temps;

// False color for heat: black, purple, red, orange, yellow, white.
vec3 spectrum_heat_color(float t) {
	t = clamp(t, 0.0, 1.0);
	vec3 c = mix(vec3(0.0, 0.0, 0.04), vec3(0.35, 0.0, 0.5), smoothstep(0.0, 0.25, t));
	c = mix(c, vec3(0.85, 0.08, 0.1), smoothstep(0.2, 0.5, t));
	c = mix(c, vec3(1.0, 0.55, 0.0), smoothstep(0.45, 0.75, t));
	c = mix(c, vec3(1.0, 0.95, 0.5), smoothstep(0.7, 0.92, t));
	return mix(c, vec3(1.0), smoothstep(0.92, 1.0, t));
}

// A surface at `kelvin`, `distance` meters away: air in between glows with its
// own temperature, and swallows what lies far.
vec3 spectrum_thermal(float kelvin, float distance) {
	float span = max(spectrum_temps.y - spectrum_temps.x, 1.0);
	vec3 surface = spectrum_heat_color((kelvin - spectrum_temps.x) / span);
	vec3 air = spectrum_heat_color((spectrum_temps.z - spectrum_temps.x) / span) * 0.6;
	return mix(air, surface, exp(-distance / 6000.0));
}

// Echoes: what faces the listener answers loudest; a pulse leaves it at the
// speed of sound; nothing comes back from far away.
vec3 spectrum_echo(vec3 normal, vec3 to_eye, float distance, float time) {
	float facing = abs(dot(normalize(normal), to_eye));
	float fade = exp(-distance / 700.0);
	float wave = fract((distance - time * 340.0) / 400.0);
	float pulse = smoothstep(0.9, 1.0, wave) * exp(-distance / 1200.0);
	return vec3(0.45, 0.75, 1.0) * (pow(facing, 1.5) * fade * 0.9 + pulse * 0.6);
}
