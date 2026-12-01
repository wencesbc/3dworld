// Which plants a vegetation ring draws, and how it fades into its neighbors.
// Rings overlap: over the same band one fades out while the next fades in,
// with complementary dither patterns, so every pixel shows exactly one.

uniform float layer_near = 0.0;
uniform float layer_far = 1000.0;
uniform float near_band = 0.0;
uniform float far_band = 0.0;
// Zoomed in, every ring reaches further.
uniform float lod_scale = 1.0;
// The last ring of a kind has nothing to fade into: its plants shrink away
// instead of dissolving, which hides the dither on big near plants.
uniform bool far_shrinks = false;
// Steps of the relief shadow march, per vertex.
uniform int relief_steps = 16;

// x: share kept by the near edge, y: by the far edge; zero outside the ring.
vec2 ring_keep(float distance_to_eye) {
	float d = distance_to_eye / lod_scale;
	if (d < layer_near || d > layer_far) {
		return vec2(0.0);
	}
	float fade_in = near_band > 0.0 ? smoothstep(layer_near, layer_near + near_band, d) : 1.0;
	float fade_out = far_band > 0.0 ? 1.0 - smoothstep(layer_far - far_band, layer_far, d) : 1.0;
	return vec2(fade_in, fade_out);
}

// Ordered 4x4 dither, stable on screen.
float ring_dither(vec2 pixel) {
	ivec2 p = ivec2(pixel) & ivec2(3);
	const float bayer[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (bayer[p.y * 4 + p.x] + 0.5) / 16.0;
}

// Fading in keeps the top of the dither range and fading out the bottom, so
// two rings sharing a band split the pixels between them.
bool ring_hidden(vec2 keep, vec2 pixel) {
	float n = ring_dither(pixel);
	return n < 1.0 - keep.x || (!far_shrinks && n >= keep.y);
}

// Scale of the plant: 0 outside the ring, shrinking at a far edge that shrinks.
float ring_size(vec2 keep) {
	return keep.y <= 0.0 ? 0.0 : (far_shrinks ? keep.y : 1.0);
}
