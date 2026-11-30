shader_type spatial;
// Water for the sea, the lake and the rivers: two scrolling ripple normal maps, colour and opacity from
// how deep the water is at each pixel (clear and greenish by the shore, deep blue offshore), shiny.
render_mode blend_mix, cull_disabled, depth_draw_always, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.2, 0.46, 0.48);
uniform vec3 deep_color : source_color = vec3(0.03, 0.13, 0.2);
uniform sampler2D ripples_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripples_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform float depth_range = 8.0;           // metres of water until it looks fully deep
uniform float ripple_scale = 0.03;
uniform vec2 flow = vec2(0.01, 0.006);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n1 = texture(ripples_a, world_pos.xz * ripple_scale + TIME * flow).rgb;
	vec3 n2 = texture(ripples_b, world_pos.xz * ripple_scale * 1.9 - TIME * flow.yx * 1.3).rgb;
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.7;
	float depth = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float thickness = clamp((VERTEX.z - view.z) / depth_range, 0.0, 1.0);
	ALBEDO = mix(shallow_color, deep_color, sqrt(thickness));
	ALPHA = mix(0.45, 0.94, thickness);
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
