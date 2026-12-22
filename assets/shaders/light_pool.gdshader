shader_type spatial;
// The patch of light under a street lamp far away (near ones have a real light): a flat quad that adds light.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float night_glow;
uniform vec3 tint : source_color = vec3(1.0, 0.72, 0.4);
uniform float strength = 0.16;
uniform float near_start = 55.0;       // fades in here, where the real lights end
uniform float near_end = 80.0;

varying float dist;

void vertex() {
	dist = distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, CAMERA_POSITION_WORLD);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float a = pow(max(1.0 - r, 0.0), 1.8);
	ALBEDO = tint * a * strength * night_glow * smoothstep(near_start, near_end, dist);
}
