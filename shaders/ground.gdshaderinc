// Close-up detail of the ground: colors and bumps of rock, sand, grass, snow
// and soil. Positions repeat every 1024 m.

float ground_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// Value noise in cells of `cell` meters, periodic every 1024 m.
float value_noise(vec3 position, float cell) {
	vec3 p = position / cell;
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	float period = floor(1024.0 / cell + 0.5);
	vec3 a = mod(i, period);
	vec3 b = mod(i + 1.0, period);
	return mix(
		mix(mix(ground_hash(vec3(a.x, a.y, a.z)), ground_hash(vec3(b.x, a.y, a.z)), f.x),
			mix(ground_hash(vec3(a.x, b.y, a.z)), ground_hash(vec3(b.x, b.y, a.z)), f.x), f.y),
		mix(mix(ground_hash(vec3(a.x, a.y, b.z)), ground_hash(vec3(b.x, a.y, b.z)), f.x),
			mix(ground_hash(vec3(a.x, b.y, b.z)), ground_hash(vec3(b.x, b.y, b.z)), f.x), f.y),
		f.z);
}

// How much of a feature `cell` meters wide can be drawn.
float visible_at(float cell, float pixel) {
	return 1.0 - smoothstep(cell * 0.2, cell * 0.8, pixel);
}

// Relief in meters of the mixed material, and its color variation as a factor.
// weights: (rock, sand, grass, snow); soil takes the rest.
float ground_relief(vec3 position, vec3 up, vec4 weights, float pixel, out vec3 tint) {
	float soil = clamp(1.0 - weights.x - weights.y - weights.z - weights.w, 0.0, 1.0);
	float height = 0.0;
	tint = vec3(1.0);

	// Broad patches, seen from far away.
	float broad = (value_noise(position, 64.0) - 0.5) * visible_at(64.0, pixel)
		+ (value_noise(position, 16.0) - 0.5) * visible_at(16.0, pixel);
	tint *= 1.0 + broad * 0.22;

	float medium = value_noise(position, 2.0);
	float fine = value_noise(position, 0.5);
	float grain = value_noise(position, 0.125);
	float medium_seen = visible_at(2.0, pixel);
	float fine_seen = visible_at(0.5, pixel);
	float grain_seen = visible_at(0.125, pixel);

	if (weights.x > 0.001) {
		// Layered rock with cracks.
		float height_up = dot(position, up);
		float strata = value_noise(position + up * height_up * 3.0, 4.0);
		float crack = 1.0 - smoothstep(0.0, 0.09, abs(value_noise(position, 1.0) - 0.5));
		float lumps = (medium - 0.5) * 0.5 * medium_seen + (fine - 0.5) * 0.14 * fine_seen;
		height += weights.x * (lumps - crack * 0.07 * visible_at(1.0, pixel) + (strata - 0.5) * 0.3 * visible_at(4.0, pixel));
		tint *= 1.0 + weights.x * ((strata - 0.5) * 0.45 * visible_at(4.0, pixel)
			+ (fine - 0.5) * 0.35 * fine_seen - crack * 0.3 * visible_at(1.0, pixel));
	}
	if (weights.y > 0.001) {
		// Wind ripples, bent by larger noise.
		float bend = value_noise(position, 8.0) * 9.0;
		float ripple = sin(dot(position, vec3(4.7, 1.3, 3.1)) + bend);
		ripple = 1.0 - abs(ripple);
		height += weights.y * (ripple * 0.035 * visible_at(0.9, pixel) + (medium - 0.5) * 0.03 * medium_seen);
		tint *= 1.0 + weights.y * ((grain - 0.5) * 0.3 * grain_seen + (ripple - 0.4) * 0.12 * visible_at(0.9, pixel));
	}
	if (weights.z > 0.001) {
		// Tufts, with yellowish and dark spots.
		float tuft = value_noise(position, 0.25);
		height += weights.z * ((tuft - 0.5) * 0.12 * visible_at(0.25, pixel) + (medium - 0.5) * 0.15 * medium_seen);
		float dry = smoothstep(0.55, 0.8, value_noise(position, 4.0)) * visible_at(4.0, pixel);
		tint *= mix(vec3(1.0), vec3(1.25, 1.1, 0.7), weights.z * dry * 0.7);
		tint *= 1.0 + weights.z * ((tuft - 0.5) * 0.5 * visible_at(0.25, pixel) + (grain - 0.5) * 0.4 * grain_seen);
	}
	if (weights.w > 0.001) {
		float sparkle = step(0.93, value_noise(position, 0.0625)) * visible_at(0.0625, pixel);
		height += weights.w * ((medium - 0.5) * 0.09 * medium_seen + (fine - 0.5) * 0.025 * fine_seen);
		tint *= 1.0 + weights.w * ((medium - 0.5) * 0.06 + sparkle * 0.45);
	}
	if (soil > 0.001) {
		float pebble = smoothstep(0.66, 0.9, value_noise(position, 0.125)) * visible_at(0.125, pixel);
		height += soil * ((medium - 0.5) * 0.07 * medium_seen + (fine - 0.5) * 0.045 * fine_seen + pebble * 0.025);
		tint *= 1.0 + soil * ((medium - 0.5) * 0.2 * medium_seen + (fine - 0.5) * 0.25 * fine_seen
			+ (grain - 0.5) * 0.3 * grain_seen + pebble * 0.25);
	}
	return height;
}
