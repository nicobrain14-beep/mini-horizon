shader_type spatial;
// Tents, flags and balloons: cloth that lets some light through, moves a little in the wind and glows softly at
// night from the lamps inside.
render_mode cull_disabled;
global uniform float night_glow;
global uniform vec4 veg_wind;
uniform float flutter = 0.02;
uniform float inner_light = 0.1;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(TIME * 2.6 + wp.x * 1.3 + wp.y * 0.9) + 0.5 * sin(TIME * 5.3 + wp.z * 2.1 + wp.y * 1.7);
	VERTEX += NORMAL * w * flutter;
}

void fragment() {
	vec3 c = COLOR.rgb * mix(0.86, 1.05, texture(grime, wp.xy * 0.17 + wp.z * 0.11).r);
	ALBEDO = c;
	ROUGHNESS = 0.86;
	SPECULAR = 0.25;
	BACKLIGHT = c * 0.45;
	EMISSION = c * night_glow * inner_light;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
