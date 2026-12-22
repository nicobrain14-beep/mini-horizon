shader_type spatial;
// The land outside the built area, only for the horizon: the satellite map over a coarse height mesh.
render_mode cull_disabled;
uniform sampler2D map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 tint : source_color = vec3(0.86, 0.9, 0.82);
global uniform float wetness;

void fragment() {
	vec3 c = texture(map, UV).rgb;
	float g = dot(c, vec3(0.3, 0.59, 0.11));
	ALBEDO = mix(c, vec3(g), 0.12) * tint * 0.8 * (1.0 - 0.2 * wetness);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
