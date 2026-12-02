shader_type spatial;
// The open world's ground, without any plugin (macOS blocks unsigned add-ons on the development Mac).
// Flat grid patches are lifted in the vertex shader from the height map (R32F, one texel every `spacing`
// metres), so every chunk shares the same three meshes (one per level of detail). The control map is
// Terrain3D's format (base texture << 27, overlay << 22, blend << 14, uv angle << 10) read as uint bits.
// Each pixel blends the four nearest control texels, each a mix of two of the twelve real ground textures
// (Poly Haven) with height-aware blending, a per-texture tint and a slow colour variation over kilometres.

uniform sampler2D heightmap : filter_nearest, repeat_disable;
uniform sampler2D controlmap : filter_nearest, repeat_disable;
uniform sampler2DArray albedo_array : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_array : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;

uniform vec2 area_origin = vec2(0.0);
uniform float spacing = 2.0;
uniform int map_size = 2000;
uniform float lod_step = 1.0;          // texels between this mesh's vertices
uniform float lod_drop = 0.0;          // coarse levels sit a little lower (they never poke through roads)
uniform float skirt_depth = 8.0;       // border vertices hang down: no cracks between levels
uniform float uv_scales[16];
uniform vec3 tints[16];
uniform vec3 macro_variation_1 : source_color = vec3(0.9, 1.0, 0.85);
uniform vec3 macro_variation_2 : source_color = vec3(1.0, 0.92, 0.82);
uniform float macro_scale = 0.0016;    // colour variation cycles per metre
uniform float blend_sharpness = 0.75;
uniform float normal_strength = 1.0;

varying vec3 world_pos;
varying vec3 world_normal;

float h_at(ivec2 t) {
	t = clamp(t, ivec2(0), ivec2(map_size - 1));
	return texelFetch(heightmap, t, 0).r;
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	ivec2 t = ivec2(round((w.xz - area_origin) / spacing));
	int s = max(int(lod_step), 1);
	float h = h_at(t);
	float dx = h_at(t + ivec2(s, 0)) - h_at(t - ivec2(s, 0));
	float dz = h_at(t + ivec2(0, s)) - h_at(t - ivec2(0, s));
	world_normal = normalize(vec3(-dx, 2.0 * spacing * float(s), -dz));
	float y = h - lod_drop - (VERTEX.y < -0.5 ? skirt_depth : 0.0);
	VERTEX = vec3(VERTEX.x, y - MODEL_MATRIX[3].y, VERTEX.z);
	NORMAL = world_normal;
	world_pos = vec3(w.x, y, w.z);
}

vec2 rotate_uv(vec2 uv, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c * uv.x - s * uv.y, s * uv.x + c * uv.y);
}

void fragment() {
	vec2 g = (world_pos.xz - area_origin) / spacing;
	vec2 g0 = floor(g);
	vec2 f = g - g0;
	vec2 grid_uv = world_pos.xz / spacing;
	vec3 albedo = vec3(0.0);
	vec3 tnormal = vec3(0.0);
	float rough = 0.0;
	for (int k = 0; k < 4; k++) {
		ivec2 o = ivec2(k & 1, k >> 1);
		float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
		if (w < 0.001) continue;
		ivec2 tc = clamp(ivec2(g0) + o, ivec2(0), ivec2(map_size - 1));
		uint c = floatBitsToUint(texelFetch(controlmap, tc, 0).r);
		int base = int((c >> 27u) & 31u);
		int over = int((c >> 22u) & 31u);
		float blend = float((c >> 14u) & 255u) / 255.0;
		float ang = float((c >> 10u) & 15u) * (6.2831853 / 16.0);
		vec2 uvb = rotate_uv(grid_uv * uv_scales[base], ang);
		vec4 ab = texture(albedo_array, vec3(uvb, float(base)));
		vec4 nb = texture(normal_array, vec3(uvb, float(base)));
		vec3 nbt = nb.rgb * 2.0 - 1.0;
		nbt.xy = rotate_uv(nbt.xy, -ang);
		vec3 col = ab.rgb * tints[base];
		vec3 nrm = nbt;
		float r = nb.a;
		if (blend > 0.004) {
			vec2 uvo = rotate_uv(grid_uv * uv_scales[over], ang);
			vec4 ao = texture(albedo_array, vec3(uvo, float(over)));
			vec4 no = texture(normal_array, vec3(uvo, float(over)));
			vec3 not_ = no.rgb * 2.0 - 1.0;
			not_.xy = rotate_uv(not_.xy, -ang);
			// height-aware: the overlay fills the low parts of the base first (stones stay on top of mud...)
			float b = clamp(blend + (ao.a - ab.a) * blend * (1.0 - blend) * 4.0 * blend_sharpness, 0.0, 1.0);
			col = mix(col, ao.rgb * tints[over], b);
			nrm = mix(nrm, not_, b);
			r = mix(r, no.a, b);
		}
		albedo += col * w;
		tnormal += nrm * w;
		rough += r * w;
	}
	float m = texture(macro_noise, world_pos.xz * macro_scale).r;
	albedo *= mix(macro_variation_1, macro_variation_2, m);
	vec3 n = normalize(world_normal);
	vec3 t = normalize(vec3(1.0, 0.0, 0.0) - n * n.x);
	vec3 b = cross(n, t);
	tnormal.xy *= normal_strength;
	vec3 wn = normalize(t * tnormal.x + b * tnormal.y + n * max(tnormal.z, 0.05));
	ALBEDO = albedo;
	ROUGHNESS = clamp(rough, 0.35, 1.0);
	METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
