shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Rain, snow or dust in a box that surrounds the camera. The node is oriented
// with +Y up; particle positions come from the instance number.

uniform vec3 box = vec3(36.0, 24.0, 36.0);
uniform vec3 velocity = vec3(1.0, -9.0, 0.0);   // m/s
uniform float width = 0.012;
uniform float stretch = 0.6;              // length along the motion
uniform float sway = 0.0;
uniform vec4 tint = vec4(0.75, 0.8, 0.9, 0.35);
uniform float brightness = 1.0;

varying float fade;

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void vertex() {
	float n = float(INSTANCE_ID);
	vec3 start = vec3(hash(n), hash(n + 0.37), hash(n + 0.71)) * box;
	float pace = 0.8 + 0.4 * hash(n + 0.13);
	vec3 p = mod(start + velocity * pace * TIME, box) - box * vec3(0.5, 0.45, 0.5);
	p.x += sin(TIME * 1.7 + n) * sway;
	p.z += cos(TIME * 1.3 + n * 1.7) * sway;
	vec3 along = normalize(velocity);
	// Face the camera, which sits at the origin.
	vec3 side = normalize(cross(along, p));
	vec3 corner = p + side * VERTEX.x * width + along * VERTEX.y * stretch;
	float distance_to_eye = length(p);
	fade = smoothstep(0.6, 2.5, distance_to_eye) * (1.0 - smoothstep(box.x * 0.3, box.x * 0.5, distance_to_eye));
	VERTEX = corner;
}

void fragment() {
	float edge = 1.0 - smoothstep(0.5, 1.0, length((UV - 0.5) * 2.0));
	ALBEDO = tint.rgb * brightness;
	ALPHA = tint.a * fade * edge;
}
