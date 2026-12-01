// Clouds: a thin layer seen from far away and a volume near it, intersected
// analytically. Positions are handled in the
// space where the ellipsoid is a sphere, relative to the planet center.

uniform float cloud_cover = 0.0;          // 0 disables the layer
uniform float cloud_height = 7000.0;
uniform vec3 camera_scaled = vec3(0.0, 7.0e6, 0.0);
uniform float camera_height = 1000.0;     // over the sphere, in full precision
uniform float equator_radius = 6378137.0;
uniform float polar_squash = 1.0034;      // equator radius / polar radius
// The volume near the observer.
uniform float cloud_base = 2500.0;
uniform float cloud_top = 5000.0;
uniform vec3 local_direction = vec3(0.0, 1.0, 0.0);   // under the observer, scaled space
uniform float local_cover = -1.0;         // cloudiness of the local weather, <0 none
uniform float storm_amount = 0.0;

float cloud_hash(vec3 p) {
	p = mod(p, 289.0);
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float cloud_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(cloud_hash(i), cloud_hash(i + vec3(1, 0, 0)), f.x),
			mix(cloud_hash(i + vec3(0, 1, 0)), cloud_hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(cloud_hash(i + vec3(0, 0, 1)), cloud_hash(i + vec3(1, 0, 1)), f.x),
			mix(cloud_hash(i + vec3(0, 1, 1)), cloud_hash(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

// Density 0..1 over a unit direction. `footprint` is the size of a pixel in
// meters: smaller detail fades to its mean.
float cloud_density(vec3 n, float footprint, float time) {
	vec3 position = n * equator_radius;
	// Slow drift, and swirls from displacing the pattern.
	position += vec3(12.0, 0.0, 7.0) * time;
	vec3 swirl = vec3(cloud_noise(position / 900000.0), cloud_noise(position / 900000.0 + 31.0),
		cloud_noise(position / 900000.0 + 67.0)) - 0.5;
	position += swirl * 600000.0;
	float sum = 0.0;
	float amplitude = 0.5;
	float cell = 620000.0;
	for (int i = 0; i < 8; i++) {
		float weight = 1.0 - smoothstep(cell * 0.2, cell * 0.8, footprint);
		sum += amplitude * (cloud_noise(position / cell + float(i) * 17.0) - 0.5) * weight;
		amplitude *= 0.7;
		cell *= 0.38;
	}
	// Cloudier near the equator and the middle latitudes.
	float bands = 0.09 * cos(n.y * 9.0);
	float value = 0.5 + sum * 1.25 + bands;
	float cover = cloud_cover;
	if (local_cover >= 0.0) {
		// The local weather takes over around the observer.
		float away = length(n - local_direction) * equator_radius;
		cover = mix(local_cover, cover, smoothstep(60000.0, 220000.0, away));
	}
	float threshold = 1.0 - cover;
	return smoothstep(threshold - 0.08, threshold + 0.22, value);
}

// Color and opacity of the layer along a unit ray from the camera, ignoring
// hits further than `max_distance`.
vec4 cloud_layer(vec3 ray, float max_distance, vec3 light, vec3 tint, float time, float pixel_angle,
		out float hit_distance) {
	hit_distance = 0.0;
	if (cloud_cover <= 0.0) {
		return vec4(0.0);
	}
	vec3 d = ray * vec3(1.0, polar_squash, 1.0);
	float stretch = length(d);
	d /= stretch;
	float b = dot(camera_scaled, d);
	// |o|^2 - R^2 without subtracting two huge numbers.
	float c = (camera_height - cloud_height) * (2.0 * equator_radius + camera_height + cloud_height);
	float disc = b * b - c;
	if (disc <= 0.0) {
		return vec4(0.0);
	}
	float root = sqrt(disc);
	float t;
	if (camera_height < cloud_height) {
		t = b > 0.0 ? -c / (b + root) : -b + root;
	} else {
		if (b >= 0.0) {
			return vec4(0.0);
		}
		t = c / (-b + root);
	}
	float real_distance = t / stretch;
	if (t <= 0.0 || real_distance > max_distance) {
		return vec4(0.0);
	}
	hit_distance = real_distance;
	vec3 n = normalize(camera_scaled + d * t);
	float incidence = max(abs(dot(n, d)), 0.08);
	float footprint = real_distance * pixel_angle / sqrt(incidence);
	float density = cloud_density(n, footprint, time);
	float day = smoothstep(-0.12, 0.35, dot(n, light));
	// Thick parts are darker seen from below.
	float shade = camera_height < cloud_height ? mix(1.0, 0.62, density) : mix(0.82, 1.0, density);
	vec3 color = mix(vec3(1.0), tint, 0.6) * shade * (0.025 + 0.9 * day);
	float alpha = density * 0.85;
	if (camera_height < cloud_height) {
		alpha *= exp(-real_distance / 250000.0);
	}
	return vec4(color, alpha);
}

// Crossing of a sphere `height` over the surface: (near, far) distances along a
// unit ray in scaled space; near > far if it misses.
vec2 cloud_sphere(vec3 d, float height) {
	float b = dot(camera_scaled, d);
	float c = (camera_height - height) * (2.0 * equator_radius + camera_height + height);
	float disc = b * b - c;
	if (disc <= 0.0) {
		return vec2(1.0, -1.0);
	}
	float root = sqrt(disc);
	// Without subtracting nearly equal numbers.
	float first = b > 0.0 ? -b - root : c / (-b + root);
	float second = b > 0.0 ? -c / (b + root) : -b + root;
	return vec2(first, second);
}

// Lumps inside the clouds, 0..1.
float cloud_billows(vec3 position, float footprint, int octaves) {
	float sum = 0.5;
	float amplitude = 0.55;
	float cell = 1900.0;
	for (int i = 0; i < octaves; i++) {
		float weight = 1.0 - smoothstep(cell * 0.3, cell * 1.2, footprint);
		sum += amplitude * (cloud_noise(position / cell + float(i) * 11.0) - 0.5) * weight;
		amplitude *= 0.55;
		cell *= 0.37;
	}
	return clamp((sum - 0.5) * 1.6 + 0.5, 0.0, 1.0);
}

float cloud_volume_density(float height, float cover, vec3 position, float footprint, int octaves) {
	float part = (height - cloud_base) / (cloud_top - cloud_base);
	if (part <= 0.0 || part >= 1.0 || cover <= 0.01) {
		return 0.0;
	}
	// Flat bases, rounded tops that rise higher where the cover is thick.
	float profile = smoothstep(0.0, 0.1, part) * (1.0 - smoothstep(0.2 + 0.65 * cover, 1.0, part));
	float lumps = cloud_billows(position, footprint, octaves);
	float erosion = 1.35 - 0.7 * storm_amount;
	return clamp((cover * 1.15 * profile - (1.0 - lumps) * erosion) * 2.4, 0.0, 1.0);
}

vec4 cloud_volume(vec3 ray, float max_distance, vec3 light, vec3 tint, float time, float pixel_angle,
		out float hit_distance) {
	hit_distance = 0.0;
	vec3 d = ray * vec3(1.0, polar_squash, 1.0);
	float stretch = length(d);
	d /= stretch;
	vec2 inner = cloud_sphere(d, cloud_base);
	vec2 outer = cloud_sphere(d, cloud_top);
	float t0;
	float t1;
	if (camera_height < cloud_base) {
		vec2 ground = cloud_sphere(d, -500.0);
		if (ground.x < ground.y && ground.x > 0.0) {
			return vec4(0.0);
		}
		t0 = inner.y;
		t1 = outer.y;
	} else if (camera_height < cloud_top) {
		t0 = 0.0;
		t1 = (inner.x < inner.y && inner.x > 0.0) ? inner.x : outer.y;
	} else {
		if (outer.x > outer.y || outer.x <= 0.0) {
			return vec4(0.0);
		}
		t0 = outer.x;
		t1 = (inner.x < inner.y && inner.x > 0.0) ? inner.x : outer.y;
	}
	t0 = max(t0, 0.0);
	t1 = min(min(t1, max_distance * stretch), t0 + 45000.0);
	if (t1 <= t0) {
		return vec4(0.0);
	}
	// The large pattern changes slowly: sample it at both ends and the middle.
	float footprint = max(t0, 500.0) * pixel_angle;
	float near_cover = cloud_density(normalize(camera_scaled + d * t0), footprint, time);
	float mid_cover = cloud_density(normalize(camera_scaled + d * mix(t0, t1, 0.5)), footprint, time);
	float far_cover = cloud_density(normalize(camera_scaled + d * t1), footprint, time);

	const int STEPS = 18;
	float step_length = (t1 - t0) / float(STEPS);
	float jitter = cloud_hash(floor(ray * 900.0));
	vec3 drift = vec3(18.0, 0.0, 9.0) * time;
	vec3 total = vec3(0.0);
	float through = 1.0;
	float weighted = 0.0;
	for (int i = 0; i < STEPS; i++) {
		float x = (float(i) + jitter) / float(STEPS);
		float t = t0 + (t1 - t0) * x;
		vec3 p = camera_scaled + d * t;
		float radius = length(p);
		float height = radius - equator_radius;
		float cover = x < 0.5 ? mix(near_cover, mid_cover, x * 2.0) : mix(mid_cover, far_cover, x * 2.0 - 1.0);
		float lod = max(t * pixel_angle, step_length * 0.25);
		float density = cloud_volume_density(height, cover, p + drift, lod, 3);
		if (density <= 0.0) {
			continue;
		}
		vec3 n = p / radius;
		float above = cloud_volume_density(height + dot(n, light) * 350.0, cover,
			p + light * 350.0 + drift, lod, 2);
		float day = smoothstep(-0.12, 0.3, dot(n, light));
		float lit = exp(-above * 2.2);
		vec3 sun = mix(vec3(1.0), tint, 0.6) * (0.25 + 0.75 * lit) * (1.0 - 0.65 * storm_amount);
		vec3 sky = vec3(0.16, 0.2, 0.27) * (1.0 - 0.5 * storm_amount);
		vec3 color = (sun * 0.75 + sky) * (0.02 + 0.98 * day);
		float opacity = 1.0 - exp(-density * 0.006 * step_length);
		total += through * opacity * color;
		weighted += through * opacity * t;
		through *= 1.0 - opacity;
		if (through < 0.03) {
			break;
		}
	}
	float alpha = 1.0 - through;
	if (alpha < 0.003) {
		return vec4(0.0);
	}
	hit_distance = weighted / alpha / stretch;
	// Distant clouds sink into the haze.
	float seen = exp(-hit_distance / 120000.0);
	return vec4(total / alpha, alpha * seen);
}

// Volume near the clouds, flat layer from far away.
vec4 cloud_render(vec3 ray, float max_distance, vec3 light, vec3 tint, float time, float pixel_angle,
		out float hit_distance) {
	hit_distance = 0.0;
	if (cloud_cover <= 0.0) {
		return vec4(0.0);
	}
	float far_view = smoothstep(30000.0, 60000.0, camera_height);
	vec4 near_color = vec4(0.0);
	vec4 far_color = vec4(0.0);
	float near_distance = 0.0;
	float far_distance = 0.0;
	if (far_view < 1.0) {
		near_color = cloud_volume(ray, max_distance, light, tint, time, pixel_angle, near_distance);
	}
	if (far_view > 0.0) {
		far_color = cloud_layer(ray, max_distance, light, tint, time, pixel_angle, far_distance);
	}
	hit_distance = mix(near_distance, far_distance, step(0.5, far_view));
	float alpha = mix(near_color.a, far_color.a, far_view);
	vec3 color = (near_color.rgb * near_color.a * (1.0 - far_view) + far_color.rgb * far_color.a * far_view)
		/ max(alpha, 1.0e-5);
	return vec4(color, alpha);
}

// Sunlight blocked by the layer over a point of the ground.
float cloud_shadow(vec3 point_scaled, vec3 light, float footprint, float time) {
	if (cloud_cover <= 0.0) {
		return 0.0;
	}
	vec3 n = normalize(point_scaled);
	float rise = cloud_height / max(dot(n, light), 0.25);
	return cloud_density(normalize(point_scaled + light * rise), max(footprint, 2000.0), time);
}
