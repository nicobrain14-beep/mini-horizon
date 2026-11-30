shader_type spatial;
// Roads: real asphalt (or cobblestone in San Lucero) mapped in world space, a little wear, and painted
// lines drawn from the vertex data the exporter writes:
//   COLOR.r * 8 = style (0 street, 1 town street with a faint centre dash, 2 road: dashed yellow centre and
//   white edges, 3 avenue: double yellow and lane dashes, 4 highway: double yellow, lane dashes and edges,
//   5 cobblestone street), COLOR.g = 1 away from crossings (lines fade out near them), COLOR.b * 10 = half
//   width; UV.x = -1..1 across the road, UV.y = metres along it.

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float asphalt_scale = 0.22;        // texture repeats per metre
uniform float cobble_scale = 0.62;
uniform vec3 white_paint : source_color = vec3(0.88, 0.88, 0.85);
uniform vec3 yellow_paint : source_color = vec3(0.92, 0.7, 0.16);
uniform float asphalt_tint = 0.9;

varying vec3 world_pos;
varying vec4 data;
varying vec2 road_uv;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	data = COLOR;
	road_uv = UV;
}

float line(float x, float centre, float half_width) {
	float aa = fwidth(x) + 1e-4;
	return smoothstep(centre - half_width - aa, centre - half_width, x) - smoothstep(centre + half_width, centre + half_width + aa, x);
}

float dashes(float v, float on, float period) {
	float f = mod(v, period);
	float aa = fwidth(v) + 1e-4;
	return smoothstep(0.0, aa, f) * (1.0 - smoothstep(on, on + aa, f));
}

void fragment() {
	int style = int(round(data.r * 8.0));
	float fade = data.g;
	float hw = data.b * 10.0;
	float x = road_uv.x * hw;                 // metres from the centre line
	float v = road_uv.y;
	vec2 uv = world_pos.xz;
	vec3 albedo; vec3 arm; vec3 nrm;
	if (style == 5) {
		albedo = texture(cobble_albedo, uv * cobble_scale).rgb;
		arm = texture(cobble_arm, uv * cobble_scale).rgb;
		nrm = texture(cobble_normal, uv * cobble_scale).rgb;
	} else {
		albedo = texture(asphalt_albedo, uv * asphalt_scale).rgb * asphalt_tint;
		albedo *= mix(0.86, 1.08, texture(asphalt_albedo, uv * 0.013).r);     // large patches of wear
		arm = texture(asphalt_arm, uv * asphalt_scale).rgb;
		nrm = texture(asphalt_normal, uv * asphalt_scale).rgb;
	}
	float white = 0.0;
	float yellow = 0.0;
	if (style == 1) {
		white = line(x, 0.0, 0.06) * dashes(v, 3.0, 9.0) * 0.7 * fade;
	} else if (style == 2) {
		yellow = line(x, 0.0, 0.07) * dashes(v, 4.0, 10.0) * fade;
		white = (line(x, -hw + 0.45, 0.07) + line(x, hw - 0.45, 0.07)) * fade;
	} else if (style == 3) {
		yellow = (line(x, -0.18, 0.06) + line(x, 0.18, 0.06)) * fade;
		white = (line(x, -hw * 0.5, 0.06) + line(x, hw * 0.5, 0.06)) * dashes(v, 3.0, 9.0) * fade;
	} else if (style == 4) {
		yellow = (line(x, -0.2, 0.07) + line(x, 0.2, 0.07)) * fade;
		white = ((line(x, -hw * 0.5, 0.07) + line(x, hw * 0.5, 0.07)) * dashes(v, 3.0, 12.0)
				+ line(x, -hw + 0.6, 0.08) + line(x, hw - 0.6, 0.08)) * fade;
	}
	float paint = clamp(white + yellow, 0.0, 1.0);
	vec3 paint_col = white >= yellow ? white_paint : yellow_paint;
	ALBEDO = mix(albedo, paint_col * mix(0.85, 1.0, arm.g), paint * 0.92);
	AO = arm.r;
	ROUGHNESS = mix(arm.g, 0.55, paint);
	METALLIC = 0.0;
	NORMAL_MAP = mix(nrm, vec3(0.5, 0.5, 1.0), paint * 0.7);
}
