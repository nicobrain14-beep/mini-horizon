shader_type spatial;
// Roads: real asphalt (or cobblestone in San Lucero) mapped in world space, a little wear, and painted
// lines drawn from the vertex data the exporter writes:
//   COLOR.r * 8 = style (0 street, 1 town street with a faint centre dash, 2 road: dashed yellow centre and
//   white edges, 3 avenue: double yellow and lane dashes, 4 highway: double yellow, lane dashes and edges,
//   5 cobblestone street), COLOR.g = 1 away from crossings (lines fade out near them), COLOR.b * 10 = half
//   width, COLOR.a * 40 = metres to the nearest crossing; UV.x = -1..1 across the road, UV.y = metres along it;
//   UV2.x = 0..1 where it runs under a road of a higher class (drawn further back there, see vertex()).
// Town streets get zebra crossings at the corners, tyre tracks worn into the lanes, and avenues a green bike
// lane on each side (the look of the "City Road Layout Mockup" by 99.Miles, CC BY, whose textures these are).

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray ground_array : source_color, filter_linear_mipmap_anisotropic, repeat_enable;     // the ground's textures: gravel strewn over the edges
uniform float gravel_layer = 9.0;
uniform vec3 gravel_tint = vec3(1.0);
uniform sampler2D wear_tex : hint_default_transparent, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crossing_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bike_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wear_strength = 0.55;
uniform float zebra_start = 1.2;           // metres from the crossing's edge to the zebra
uniform float zebra_length = 3.6;
uniform float bike_lane_width = 1.6;
uniform float asphalt_scale = 0.22;        // texture repeats per metre
uniform float cobble_scale = 0.62;
uniform vec3 old_town = vec3(-1700.0, 1400.0, 380.0);   // x, z, radius: every street of the old San Lucero is cobbled
uniform vec3 white_paint : source_color = vec3(0.88, 0.88, 0.85);
uniform vec3 yellow_paint : source_color = vec3(0.92, 0.7, 0.16);
uniform float asphalt_tint = 0.9;
uniform float under_push = 0.03;          // a road under another: drawn this fraction of the distance further back

global uniform float wetness;              // 0 dry .. 1 soaked (Weather)
global uniform float rain_amount;

varying vec3 world_pos;
varying vec4 data;
varying vec2 road_uv;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	data = COLOR;
	road_uv = UV;
	// where this road lies under another one (UV2.x > 0), it is drawn a little further from the camera, so the
	// road on top always wins (no flicker, no triangles of one cut into the other); the ground the car drives on
	// is not moved
	VERTEX -= transpose(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - world_pos) * (UV2.x * under_push);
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

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

// rings of the raindrops in a puddle: the slope of the water
vec2 drops(vec2 p, float t) {
	vec2 cell = floor(p);
	vec2 d = fract(p) - 0.5 - (vec2(hash2(cell), hash2(cell + 7.7)) - 0.5) * 0.5;
	float age = fract(t + hash2(cell + 3.1));
	float r = length(d);
	float ring = sin((r - age * 0.45) * 60.0) * exp(-abs(r - age * 0.45) * 26.0) * (1.0 - age);
	return d / max(r, 0.01) * ring;
}

void fragment() {
	int style = int(round(data.r * 8.0));
	if (style <= 1 && distance(world_pos.xz, old_town.xy) < old_town.z) {
		style = 5;
	}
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
	// tyre tracks along the lanes (not on cobblestone)
	if (style != 5) {
		float u = x / max(2.0 * hw, 1.0) + 0.5;
		float w = texture(wear_tex, vec2(u, v / 14.0)).a;
		albedo *= 1.0 - w * wear_strength * 0.6;
	}
	// bike lanes on the avenues
	if (style == 3 && abs(x) > hw - bike_lane_width - 0.35 && abs(x) < hw - 0.35) {
		vec3 bike = texture(bike_tex, vec2(x / 3.0, v / 3.0)).rgb;
		albedo = mix(albedo, bike, 0.85 * fade);
		white += line(abs(x), hw - bike_lane_width - 0.35, 0.06) * fade;
	}
	// zebra crossings near the corners of town streets
	float jd = data.a * 40.0;
	float z0 = hw + zebra_start;
	if ((style <= 1 || style == 3 || style == 5) && jd > z0 && jd < z0 + zebra_length && data.a < 0.99) {
		float t = (jd - z0) / zebra_length;
		vec3 zc = texture(crossing_tex, vec2(x / 8.0, 0.05 + t * 0.4)).rgb;
		float bright = smoothstep(0.35, 0.6, dot(zc, vec3(0.333)));
		white = max(white, bright * smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.92, 1.0, t)));
	}
	float paint = clamp(white + yellow, 0.0, 1.0);
	// country roads: the edge breaks up under gravel and dust washed over it
	float strewn = 0.0;
	if ((style == 2 || style == 4) && abs(x) > hw - 1.1) {
		vec4 ga = texture(ground_array, vec3(uv * 0.34, gravel_layer));
		float ragged = vnoise2(uv * 0.55) * 0.55 + vnoise2(uv * 2.3) * 0.3 + ga.a * 0.35;
		strewn = smoothstep(hw - 0.02, hw + 0.12, abs(x) + (ragged - 0.52) * 0.85 * smoothstep(0.0, 0.3, fade + 0.3));
		albedo = mix(albedo, ga.rgb * gravel_tint, strewn);
		albedo = mix(albedo, ga.rgb * gravel_tint * 0.8, 0.3 * smoothstep(hw - 1.1, hw, abs(x)) * smoothstep(0.35, 0.8, ragged) * (1.0 - strewn));
		paint *= 1.0 - strewn;
		arm.g = mix(arm.g, 0.95, strewn);
	}
	vec3 paint_col = white >= yellow ? white_paint : yellow_paint;
	ALBEDO = mix(albedo, paint_col * mix(0.85, 1.0, arm.g), paint * 0.92);
	AO = arm.r;
	ROUGHNESS = mix(arm.g, 0.55, paint);
	METALLIC = 0.0;
	vec3 nm = mix(nrm, vec3(0.5, 0.5, 1.0), paint * 0.7);
	if (wetness > 0.01) {
		// wet: darker and shiny everywhere, and puddles in the low spots (by the kerbs and in the tyre tracks)
		float low = vnoise2(world_pos.xz * 0.23) * 0.65 + vnoise2(world_pos.xz * 0.9) * 0.35;
		low += 0.12 * smoothstep(0.6, 0.95, abs(road_uv.x));
		float puddle = smoothstep(0.62, 0.7, low * (0.55 + 0.45 * wetness) + 0.06) * wetness;
		ALBEDO *= mix(1.0, 0.5, wetness) * mix(1.0, 0.72, puddle);
		ROUGHNESS = mix(mix(ROUGHNESS, 0.16 + 0.22 * arm.g, wetness * 0.85), 0.03, puddle);
		nm = mix(nm, vec3(0.5, 0.5, 1.0), max(puddle * 0.97, wetness * 0.45));
		if (rain_amount > 0.02 && puddle > 0.05) {
			float near = 1.0 - smoothstep(12.0, 30.0, length(VERTEX));
			vec2 s = drops(world_pos.xz * 3.0, TIME * 1.7) + drops(world_pos.zx * 4.1 + 3.0, TIME * 2.1);
			nm.xy += s * 0.35 * rain_amount * puddle * near;
		}
		SPECULAR = mix(0.5, 0.65, wetness);
	}
	NORMAL_MAP = nm;
}
