shader_type spatial;
// Strings of cut paper (papel picado): four designs in one mask, the colour in the vertices, fluttering.
render_mode cull_disabled;
global uniform float night_glow;
uniform sampler2D mask : filter_linear_mipmap_anisotropic;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float loose = COLOR.a;                       // 0 at the string, 1 at the bottom of the paper
	float t = TIME * 3.1 + w.x * 1.7 + w.z * 2.3;
	VERTEX += NORMAL * (sin(t) * 0.09 + sin(t * 2.3) * 0.035) * loose;
}

void fragment() {
	float m = texture(mask, UV).r;
	ALPHA = m;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ALBEDO = COLOR.rgb;
	BACKLIGHT = COLOR.rgb * 0.7;
	EMISSION = COLOR.rgb * night_glow * 0.12;
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
