// Single scattering in a spherical atmosphere: Rayleigh (gas) and Mie (dust and
// haze). Include after clouds.gdshaderinc, which declares the camera uniforms.
// All colors are linear.

uniform float atmo_strength = 0.0;        // 0: no air, or switched off
uniform vec3 atmo_rayleigh = vec3(5.8e-6, 13.5e-6, 33.1e-6);   // per meter at height 0
uniform vec3 atmo_mie = vec3(3.0e-6);     // scattering
uniform vec3 atmo_absorb = vec3(4.0e-7);  // absorption, by the dust
uniform vec3 atmo_g = vec3(0.76);         // forward scattering of the dust
uniform float atmo_rayleigh_height = 8500.0;
uniform float atmo_mie_height = 1200.0;
uniform float atmo_top = 80000.0;
uniform vec3 star_light = vec3(1.0);

const float ATMO_INTENSITY = 17.0;

// Local weather, only while the camera is under the clouds.
uniform float weather_visibility = 1.0e9;
uniform vec3 weather_color = vec3(0.4);   // of the murk
uniform float weather_dim = 0.0;          // direct light taken away
uniform float lightning = 0.0;
// What rain and snow left on the ground around the observer, 0..1.
uniform float ground_wet = 0.0;
uniform float ground_snow = 0.0;

// Share of the local wetness or snow that reaches a point (scaled space,
// planet centered): the weather is local.
float ground_weather_reach(vec3 point_scaled) {
	float d = length(normalize(point_scaled) - local_direction) * equator_radius;
	return 1.0 - smoothstep(15000.0, 40000.0, d);
}

const vec3 FRESH_SNOW = vec3(0.79, 0.83, 0.9);   // linear

// Rain, snow or dust between the camera and a point `distance` away.
vec3 weather_apply(vec3 color, float distance_to_eye) {
	float clear = exp(-distance_to_eye / weather_visibility);
	return mix(weather_color + vec3(0.5, 0.55, 0.7) * lightning * 0.6, color, clear);
}

// Air crossed towards the star, relative to a vertical column (Chapman).
float atmo_chapman(float x, float mu) {
	float c = sqrt(1.5708 * x);
	if (mu >= 0.0) {
		return c / ((c - 1.0) * mu + 1.0);
	}
	float s = sqrt(max(1.0 - mu * mu, 0.0));
	float up = c / ((c - 1.0) * -mu + 1.0);
	return min(2.0 * c * sqrt(s) * exp(min(x * (1.0 - s), 40.0)) - up, 1.0e6);
}

// Optical depth from a point at height h towards the star.
vec3 atmo_sun_depth(float h, float mu) {
	h = max(h, 0.0);
	float radius = equator_radius + h;
	float rayleigh = atmo_rayleigh_height * exp(-h / atmo_rayleigh_height)
		* atmo_chapman(radius / atmo_rayleigh_height, mu);
	float mie = atmo_mie_height * exp(-h / atmo_mie_height)
		* atmo_chapman(radius / atmo_mie_height, mu);
	return atmo_rayleigh * rayleigh + (atmo_mie + atmo_absorb) * mie;
}

// Color of the direct starlight on the ground, 1 for a star straight overhead.
vec3 atmo_sunlight(float mu) {
	if (atmo_strength <= 0.0) {
		return vec3(1.0);
	}
	vec3 now = atmo_sun_depth(0.0, max(mu, -0.02));
	vec3 noon = atmo_sun_depth(0.0, 1.0);
	return exp(-max(now - noon, vec3(0.0)) * 0.8 * atmo_strength);
}

// Light scattered towards the camera along a ray, up to `max_distance`, and the
// share of the background that gets through.
vec3 atmo_scatter(vec3 ray, float max_distance, vec3 light, int steps, out vec3 transmittance) {
	transmittance = vec3(1.0);
	if (atmo_strength <= 0.0) {
		return vec3(0.0);
	}
	vec3 d = ray * vec3(1.0, polar_squash, 1.0);
	float stretch = length(d);
	d /= stretch;
	float b = dot(camera_scaled, d);
	float c = (camera_height - atmo_top) * (2.0 * equator_radius + camera_height + atmo_top);
	float disc = b * b - c;
	if (disc <= 0.0) {
		return vec3(0.0);
	}
	float root = sqrt(disc);
	bool inside = camera_height < atmo_top;
	float t0 = inside ? 0.0 : max(c / (-b + root), 0.0);
	float t1 = inside ? (b > 0.0 ? -c / (b + root) : -b + root) : -b + root;
	t1 = min(t1, max_distance * stretch);
	// Nothing is seen through the planet.
	float low = (camera_height + 12000.0) * (2.0 * equator_radius + camera_height - 12000.0);
	float ground_disc = b * b - low;
	if (ground_disc > 0.0 && b < 0.0) {
		t1 = min(t1, max(low / (-b + sqrt(ground_disc)), 0.0));
	}
	if (t1 <= t0) {
		return vec3(0.0);
	}

	vec3 sum_rayleigh = vec3(0.0);
	vec3 sum_mie = vec3(0.0);
	vec3 sum_many = vec3(0.0);
	vec3 view_depth = vec3(0.0);
	float previous = t0;
	for (int i = 0; i < steps; i++) {
		float x = float(i + 1) / float(steps);
		// From inside, the samples crowd near the camera.
		float next = mix(t0, t1, inside ? x * x : x);
		float ds = next - previous;
		float t = previous + ds * 0.5;
		previous = next;

		vec3 p = camera_scaled + d * t;
		float radius = length(p);
		float h = max(radius - equator_radius, 0.0);
		float air = exp(-h / atmo_rayleigh_height) * ds;
		float dust = exp(-h / atmo_mie_height) * ds;
		vec3 step_depth = atmo_rayleigh * air + (atmo_mie + atmo_absorb) * dust;
		vec3 so_far = view_depth + step_depth * 0.5;
		view_depth += step_depth;

		float mu = dot(p / radius, light);
		vec3 arriving = exp(-(so_far + atmo_sun_depth(h, mu)));
		sum_rayleigh += arriving * air;
		sum_mie += arriving * dust;
		// Light bounced more than once keeps the shadowed side faintly lit.
		sum_many += exp(-so_far) * (atmo_rayleigh * air + atmo_mie * dust)
			* smoothstep(-0.25, 0.35, mu);
	}
	transmittance = exp(-view_depth * atmo_strength);

	float mu = dot(ray, light);
	float rayleigh_phase = 0.0597 * (1.0 + mu * mu);
	vec3 g2 = atmo_g * atmo_g;
	vec3 mie_phase = 0.0796 * (1.0 - g2) / pow(max(1.0 + g2 - 2.0 * atmo_g * mu, vec3(1.0e-3)), vec3(1.5));
	vec3 radiance = star_light * ATMO_INTENSITY * (atmo_rayleigh * rayleigh_phase * sum_rayleigh
		+ atmo_mie * mie_phase * sum_mie + sum_many * 0.01);
	// Dimmer from space, so the ground keeps its color.
	radiance *= mix(1.0, 0.55, smoothstep(3.0e4, 6.0e5, camera_height));
	return (1.0 - exp(-radiance)) * atmo_strength;
}
