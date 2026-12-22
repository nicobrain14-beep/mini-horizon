shader_type spatial;
// The open world's ground, without any plugin (macOS blocks unsigned add-ons on the development Mac).
// Flat grid patches are lifted in the vertex shader from the height map (R32F, one texel every `spacing`
// metres), so every chunk shares the same three meshes (one per level of detail). The control map is
// Terrain3D's format (base texture << 27, overlay << 22, blend << 14, uv angle << 10) read as uint bits.
// Each pixel blends the four nearest control texels, each a mix of two of the twelve real ground textures
// (Poly Haven) with height-aware blending, a per-texture tint and a slow colour variation over kilometres.

global uniform float wetness;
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
// Geomorphing: as its chunk gets farther away a level eases into the shape of the next, coarser one (its
// vertices slide onto the coarse triangles and down by the coarse drop), so when the coarse mesh takes over
// nothing jumps: no hills changing shape, no trees and houses bobbing as you drive. The distance is the one
// the visibility ranges use: from the camera to the chunk's box centre.
global uniform vec3 veg_camera;        // the camera (set by vegetation.gd; the same in the shadow passes)
instance uniform vec3 chunk_centre;    // this chunk's box centre (WorldTerrain)
uniform float morph_start = 1e9;       // the morph starts with the chunk centre this far...
uniform float morph_end = 2e9;         // ...and is complete here, before the next level takes over
uniform float next_step = 4.0;         // texels between the next level's vertices
uniform float next_drop = 0.25;
uniform bool morph_down_only = false;  // the fine level never rises onto the coarse one (keeps road cuts open)
uniform float uv_scales[16];
uniform vec3 tints[16];
uniform vec3 macro_variation_1 : source_color = vec3(0.9, 1.0, 0.85);
uniform vec3 macro_variation_2 : source_color = vec3(1.0, 0.92, 0.82);
uniform float macro_scale = 0.0016;    // colour variation cycles per metre
uniform float blend_sharpness = 0.75;
uniform float normal_strength = 1.0;
uniform vec3 lush_tint : source_color = vec3(0.86, 1.0, 0.74);     // greener and drier patches of the meadows
uniform vec3 golden_tint : source_color = vec3(1.0, 0.95, 0.74);
uniform float cliff_scale = 0.075;     // rock on steep slopes: repeats per metre, laid on from the sides (never stretched)
uniform float cliff_from = 0.87;       // slopes start to show rock where the ground's normal points up less than this...
uniform float cliff_full = 0.72;       // ...and are all rock here

varying vec3 world_pos;
varying vec3 world_normal;

float h_at(ivec2 t) {
	t = clamp(t, ivec2(0), ivec2(map_size - 1));
	return texelFetch(heightmap, t, 0).r;
}

// The height the next level's mesh has at texel t: its grid every S texels, each quad split from (S, 0) to (0, S)
// like WorldTerrain._grid's triangles.
float coarse_h(ivec2 t, int S) {
	ivec2 b = (max(t, ivec2(0)) / S) * S;
	vec2 f = vec2(t - b) / float(S);
	float h00 = h_at(b);
	float h10 = h_at(b + ivec2(S, 0));
	float h01 = h_at(b + ivec2(0, S));
	float h11 = h_at(b + ivec2(S, S));
	if (f.x + f.y <= 1.0) {
		return h00 + f.x * (h10 - h00) + f.y * (h01 - h00);
	}
	return h11 + (1.0 - f.x) * (h01 - h11) + (1.0 - f.y) * (h10 - h11);
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	ivec2 t = ivec2(round((w.xz - area_origin) / spacing));
	int s = max(int(lod_step), 1);
	float h = h_at(t);
	float dx = h_at(t + ivec2(s, 0)) - h_at(t - ivec2(s, 0));
	float dz = h_at(t + ivec2(0, s)) - h_at(t - ivec2(0, s));
	world_normal = normalize(vec3(-dx, 2.0 * spacing * float(s), -dz));
	float drop = lod_drop;
	float morph = smoothstep(morph_start, morph_end, distance(chunk_centre, veg_camera));
	if (morph > 0.0) {
		int S = max(int(next_step), 1);
		float hc = coarse_h(t, S);
		if (morph_down_only) {
			hc = min(hc, h);
		}
		h = mix(h, hc, morph);
		drop = mix(lod_drop, next_drop, morph);
		float cdx = h_at(t + ivec2(S, 0)) - h_at(t - ivec2(S, 0));
		float cdz = h_at(t + ivec2(0, S)) - h_at(t - ivec2(0, S));
		world_normal = normalize(mix(world_normal, normalize(vec3(-cdx, 2.0 * spacing * float(S), -cdz)), morph));
	}
	float y = h - drop - (VERTEX.y < -0.5 ? skirt_depth : 0.0);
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
	float green = 0.0;                     // share of grass and forest floor
	float natural = 0.0;                   // share that is not paved
	int main_layer = 0;
	float main_w = -1.0;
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
		green += w * ((base <= 1 ? 1.0 - blend : 0.0) + (over <= 1 ? blend : 0.0));
		natural += w * ((base < 10 ? 1.0 - blend : 0.0) + (over < 10 ? blend : 0.0));
		if (w > main_w) {
			main_w = w;
			main_layer = blend > 0.5 ? over : base;
		}
		tnormal += nrm * w;
		rough += r * w;
	}
	float m = texture(macro_noise, world_pos.xz * macro_scale).r;
	albedo *= mix(macro_variation_1, macro_variation_2, m);
	// the same ground again, eight times bigger: breaks the tiles up and keeps detail in the distance
	vec3 broad = texture(albedo_array, vec3(world_pos.xz * 0.013 + 0.37, float(main_layer))).rgb;
	float lum = dot(broad, vec3(0.33)) / max(dot(textureLod(albedo_array, vec3(0.5, 0.5, float(main_layer)), 9.0).rgb, vec3(0.33)), 0.01);
	albedo *= mix(1.0, clamp(lum, 0.45, 1.7), 0.55 * natural);
	// meadows: lush and golden patches of a few dozen metres
	float patch = texture(macro_noise, world_pos.xz * 0.0085 + 0.21).r * 0.65 + texture(macro_noise, world_pos.zx * 0.031).r * 0.35;
	albedo *= mix(vec3(1.0), mix(lush_tint, golden_tint * 1.22, smoothstep(0.36, 0.64, patch)), green);
	vec3 n = normalize(world_normal);
	vec3 t = normalize(vec3(1.0, 0.0, 0.0) - n * n.x);
	vec3 b = cross(n, t);
	tnormal.xy *= normal_strength;
	vec3 wn = normalize(t * tnormal.x + b * tnormal.y + n * max(tnormal.z, 0.05));
	// steep: bare rock with its strata, laid on from the side the slope faces
	float edge = (texture(macro_noise, world_pos.xz * 0.023).r - 0.5) * 0.16 + (lum - 1.0) * 0.05;
	float cliff = (1.0 - smoothstep(cliff_full, cliff_from, n.y + edge)) * natural;
	if (cliff > 0.01) {
		vec2 side = pow(abs(n.xz), vec2(3.0));
		side /= max(side.x + side.y, 1e-4);
		vec3 q = world_pos * cliff_scale;
		vec3 ca = vec3(0.0);
		vec3 cn = vec3(0.0);
		float cr = 0.0;
		if (side.x > 0.04) {
			ca += texture(albedo_array, vec3(q.z, -q.y, 2.0)).rgb * side.x;
			vec4 s = texture(normal_array, vec3(q.z, -q.y, 2.0));
			cn += vec3(0.0, s.y * 2.0 - 1.0, s.x * 2.0 - 1.0) * side.x;
			cr += s.a * side.x;
		}
		if (side.y > 0.04) {
			ca += texture(albedo_array, vec3(q.x, -q.y, 2.0)).rgb * side.y;
			vec4 s = texture(normal_array, vec3(q.x, -q.y, 2.0));
			cn += vec3(s.x * 2.0 - 1.0, s.y * 2.0 - 1.0, 0.0) * side.y;
			cr += s.a * side.y;
		}
		// up close: the same rock four times finer
		float cd = distance(world_pos, CAMERA_POSITION_WORLD);
		if (cd < 90.0) {
			vec3 q2 = world_pos * cliff_scale * 4.3 + 0.31;
			vec2 duv = side.x > side.y ? vec2(q2.z, -q2.y) : vec2(q2.x, -q2.y);
			float f = dot(texture(albedo_array, vec3(duv, 2.0)).rgb, vec3(0.33)) / max(dot(textureLod(albedo_array, vec3(0.5, 0.5, 2.0), 9.0).rgb, vec3(0.33)), 0.01);
			vec2 fn = texture(normal_array, vec3(duv, 2.0)).xy * 2.0 - 1.0;
			float near = 1.0 - smoothstep(40.0, 90.0, cd);
			ca *= mix(1.0, clamp(f, 0.4, 1.7), near * 0.8);
			cn += (side.x > side.y ? vec3(0.0, fn.y, fn.x) : vec3(fn.x, fn.y, 0.0)) * near;
		}
		float strata = texture(macro_noise, vec2(world_pos.y * 0.021 + m * 0.4, world_pos.x * 0.0011)).r;
		ca *= tints[2] * mix(vec3(0.74, 0.7, 0.66), vec3(1.26, 1.13, 0.98), strata) * mix(0.8, 1.15, clamp(lum, 0.0, 1.5) / 1.5);
		albedo = mix(albedo, ca, cliff);
		wn = normalize(mix(wn, normalize(n + cn * 0.9), cliff));
		rough = mix(rough, cr, cliff);
	}
	ALBEDO = albedo * mix(1.0, 0.68, wetness);                 // rain: darker, a little shinier
	ROUGHNESS = clamp(rough - 0.22 * wetness, 0.3, 1.0);
	METALLIC = 0.0;
	SPECULAR = mix(0.14, 0.5, wetness);                        // dry earth and grass do not mirror a low sun
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
