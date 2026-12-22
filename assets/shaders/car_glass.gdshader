shader_type spatial;
// Car windows: dark tinted glass that mirrors the sky and the roadside like the paint does (car_env.gdshaderinc).
render_mode blend_mix, depth_draw_opaque, cull_back;
#include "res://assets/shaders/car_env.gdshaderinc"
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform float opacity = 0.8;
varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(albedo_tex, UV) * tint;
	vec3 n = normalize(NORMAL);
	float f = car_fresnel(dot(n, VIEW), 0.09);
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
	ALBEDO = t.rgb;
	ROUGHNESS = 0.05;
	SPECULAR = 0.5;
	EMISSION = car_env(r, v_world, 0.0) * f;
	ALPHA = clamp(t.a * opacity + f, 0.0, 1.0);
}
