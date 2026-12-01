// Surface colors shared by the planet and the minimap. Set by appearance.gd.

uniform vec3 ground_0 = vec3(0.2, 0.36, 0.14);
uniform vec3 ground_1 = vec3(0.45, 0.52, 0.24);
uniform vec3 ground_2 = vec3(0.52, 0.37, 0.24);
uniform vec3 ground_3 = vec3(0.5, 0.46, 0.43);
uniform float height_low = -5000.0;
uniform float height_high = 5000.0;
uniform bool living = false;
// Temperatures (K) where it lives, which depend on its chemistry (Biology).
uniform float life_min = 263.0;
uniform float life_max = 330.0;
uniform vec3 foliage = vec3(0.2, 0.38, 0.12);
uniform int liquid = 0;                   // none, water, ice, methane, ammonia
uniform float sea_level = -1.0e9;         // below -1e8 there is no sea
uniform float temperature = 288.0;        // mean at sea level, K
uniform float temperature_contrast = 50.0;
uniform float lapse_rate = 6.5;           // K per km
uniform float frost_point = 263.0;        // 0 disables frost
uniform bool tidally_locked = false;
uniform float season = 0.0;               // warmer north when positive

bool has_sea() {
	return sea_level > -1.0e8;
}

// Temperature at a latitude and longitude (radians) and a height over the sea.
float surface_temperature(float lat, float lon, float above, float weather) {
	float heating;
	if (tidally_locked) {
		// The star stays over longitude 0.
		heating = max(cos(lat) * cos(lon), 0.0) - 0.25;
	} else {
		float s = sin(lat);
		heating = 0.33 - s * s;
	}
	return temperature + temperature_contrast * (heating + season * sin(lat)) + weather * 12.0
		- lapse_rate * max(above, 0.0) / 1000.0;
}

// Color of dry or frozen ground, in sRGB.
// `moisture` and `weather` come from TerrainClimate.cs. `cover` receives how
// much of the ground is (sand, grass, snow).
vec3 ground_surface(float h, float lat, float lon, float moisture, float weather, out vec3 cover_out) {
	cover_out = vec3(0.0);
	float base = has_sea() ? sea_level : height_low;
	float above = h - base;
	float t = clamp(above / max(height_high - base, 1.0), 0.0, 1.0);
	vec3 color = mix(ground_0, ground_1, smoothstep(0.0, living ? 0.1 : 0.3, t));
	color = mix(color, ground_2, smoothstep(living ? 0.18 : 0.35, living ? 0.4 : 0.65, t));
	color = mix(color, ground_3, smoothstep(0.55, 0.9, t));

	float warmth = surface_temperature(lat, lon, has_sea() ? above : h, weather);
	if (living) {
		// Biomes: sand where dry, then grassland and forest; tundra where cold.
		float hot = smoothstep(life_min + 15.0, life_min + 29.0, warmth);
		vec3 desert = mix(ground_1, vec3(0.76, 0.63, 0.41), hot);
		color = mix(desert, color, smoothstep(0.2, 0.5, moisture));
		vec3 grass = mix(foliage * 1.35, vec3(0.55, 0.50, 0.24), (1.0 - smoothstep(0.3, 0.55, moisture)) * 0.8);
		vec3 forest = foliage * mix(0.72, 0.62, hot);
		float cover = smoothstep(0.16, 0.42, moisture)
			* smoothstep(life_min + 3.0, life_min + 15.0, warmth) * (1.0 - smoothstep(life_max - 15.0, life_max, warmth));
		float woods = smoothstep(0.45, 0.68, moisture) * smoothstep(life_min + 5.0, life_min + 13.0, warmth);
		color = mix(color, mix(grass, forest, woods), cover);
		cover_out.x = (1.0 - smoothstep(0.2, 0.45, moisture)) * hot;
		cover_out.y = cover;
		// Tundra between the forest and the snow.
		float tundra = (1.0 - smoothstep(life_min + 3.0, life_min + 13.0, warmth));
		color = mix(color, vec3(0.45, 0.42, 0.31), tundra * 0.8);
	}
	if (has_sea() && liquid == 1) {
		float beach = 1.0 - smoothstep(1.0, living ? 8.0 : 40.0, above);
		color = mix(color, vec3(0.66, 0.58, 0.40), beach);
		cover_out = mix(cover_out, vec3(1.0, 0.0, 0.0), beach);
	}
	if (frost_point > 0.0) {
		float snow = 1.0 - smoothstep(frost_point - 6.0, frost_point + 4.0, warmth);
		color = mix(color, vec3(0.93, 0.95, 0.98), snow);
		cover_out = mix(cover_out, vec3(0.0, 0.0, 1.0), snow);
	}
	return color;
}

vec3 ground_color(float h, float lat, float lon, float moisture, float weather) {
	vec3 unused;
	return ground_surface(h, lat, lon, moisture, weather, unused);
}

uniform sampler2D river_map : filter_linear_mipmap, repeat_enable;

// How much river covers a point, 0..1, for distant views. `lat`, `lon` radians.
float river_at(float lat, float lon) {
	return texture(river_map, vec2(lon / TAU + 0.5, 0.5 - lat / PI)).r;
}

// Whether the sea is frozen at this place.
bool frozen_sea(float lat, float lon, float weather) {
	return liquid == 2 || (liquid == 1 && surface_temperature(lat, lon, 0.0, weather) < 263.0);
}

// Color of the sea, `d` meters deep, in sRGB.
vec3 sea_color(float d, float lat, float lon, float weather) {
	if (frozen_sea(lat, lon, weather)) {
		return mix(vec3(0.76, 0.84, 0.90), vec3(0.90, 0.93, 0.96), smoothstep(0.0, 500.0, d));
	}
	if (liquid == 3) {
		return mix(vec3(0.22, 0.15, 0.08), vec3(0.04, 0.025, 0.015), smoothstep(0.0, 300.0, d));
	}
	if (liquid == 4) {
		// Clear like water, with a grey cast from what it dissolves.
		vec3 ammonia = mix(vec3(0.50, 0.55, 0.50), vec3(0.18, 0.30, 0.34), smoothstep(0.0, 20.0, d));
		return mix(ammonia, vec3(0.05, 0.10, 0.14), smoothstep(20.0, 3000.0, d));
	}
	vec3 color = mix(vec3(0.45, 0.55, 0.42), vec3(0.12, 0.50, 0.55), smoothstep(0.0, 8.0, d));
	color = mix(color, vec3(0.07, 0.30, 0.52), smoothstep(8.0, 150.0, d));
	color = mix(color, vec3(0.04, 0.17, 0.37), smoothstep(150.0, 2500.0, d));
	return mix(color, vec3(0.015, 0.07, 0.19), smoothstep(2500.0, 8000.0, d));
}
