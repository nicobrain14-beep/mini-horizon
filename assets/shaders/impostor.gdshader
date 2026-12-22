// Far plants: two crossed quads with the plant's picture from the impostor atlas (one MultiMesh per chunk,
// one draw call for every plant there). INSTANCE_CUSTOM.x is the plant kind; its atlas rectangle and its
// near/far distances come from the arrays below (filled by scripts/world/vegetation.gd). A plant inside its
// near distance is collapsed (the real model is drawn there, see foliage.gdshader) with a dithered cross-fade,
// and one beyond its far distance too. The crown sways a little with the same wind as the models.
shader_type spatial;
render_mode cull_disabled, shadows_disabled;

global uniform vec3 veg_camera;
global uniform vec4 veg_wind;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 rects[16];          // u0, v0, width, height in the atlas
uniform vec4 params[16];         // near, far, wind amount, -
uniform float crossfade = 8.0;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.42;
uniform float brightness = 0.8;
uniform float soft_normal = 0.65;   // 0 = flat quads, 1 = lit like a ball (crowns look round, not like cards)

varying float v_fade;
varying vec3 v_round;

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int m[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[y * 4 + x]) + 0.5) / 16.0;
}

uniform float saturation = 0.76;

void vertex() {
	int k = clamp(int(INSTANCE_CUSTOM.x + 0.5), 0, 15);
	vec4 p = params[k];
	vec3 root = MODEL_MATRIX[3].xyz;
	float d = distance(root, veg_camera);
	v_fade = smoothstep(p.x - crossfade * 0.5, p.x + crossfade * 0.5, d) * (1.0 - smoothstep(p.y * 0.85, p.y, d));
	if (v_fade <= 0.0) {
		VERTEX = vec3(0.0);       // degenerate: not drawn
	}
	vec4 r = rects[k];
	float h = 1.0 - UV.y;
	UV = r.xy + UV * r.zw;
	float t = TIME * veg_wind.w;
	float phase = dot(root.xz, vec2(0.071, 0.113));
	VERTEX.x += sin(t * 1.3 + phase) * 0.02 * h * h * p.z * veg_wind.z;
	v_round = normalize(vec3(VERTEX.x * 1.6, h - 0.35, VERTEX.z * 1.6) + vec3(0.0, 0.25, 0.0));
}

void fragment() {
	vec4 c = texture(atlas, UV);
	if (c.a < alpha_cut || bayer4(FRAGCOORD.xy) >= v_fade) {
		discard;
	}
	c.rgb = mix(vec3(dot(c.rgb, vec3(0.3, 0.59, 0.11))), c.rgb, saturation);      // as in foliage.gdshader
	ALBEDO = c.rgb * brightness;
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
	vec3 n_world = normalize(mix(vec3(0.0, 1.0, 0.0), (MODEL_MATRIX * vec4(v_round, 0.0)).xyz, soft_normal));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	BACKLIGHT = c.rgb * 0.12;
}
