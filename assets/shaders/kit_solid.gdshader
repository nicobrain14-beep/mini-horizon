shader_type spatial;
// Painted and metal parts of the game's own models (tools/festival): colour and baked shade in the vertices,
// COLOR.a = how metallic. A little dirt and wear from noise in world space, so nothing looks like plastic.
global uniform float wetness;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float g = texture(grime, wp.xz * 0.21 + wp.y * 0.13).r * 0.6 + texture(grime, wp.zy * 0.63 + wp.x * 0.31).r * 0.4;
	float metal = COLOR.a;
	ALBEDO = COLOR.rgb * mix(0.8, 1.06, g);
	METALLIC = metal;
	ROUGHNESS = clamp(mix(0.52, 0.34, metal) + (g - 0.5) * 0.34 - wetness * 0.22, 0.08, 1.0);
}
