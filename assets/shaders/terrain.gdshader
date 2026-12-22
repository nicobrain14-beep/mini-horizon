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
uniform sampler2D road_map : filter_linear_mipmap, repeat_disable;       // where the roads run (tools/world/smooth_roads.py)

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
uniform vec3 lush_tint : source_color = vec3(0.93, 0.97, 0.8);     // greener and drier patches of the meadows
uniform vec3 golden_tint : source_color = vec3(1.0, 0.95, 0.74);
uniform float cliff_scale = 0.075;     // rock on steep slopes: repeats per metre, laid on from the sides (never stretched)
uniform float cliff_from = 0.87;       // slopes start to show rock where the ground's normal points up less than this...
uniform float cliff_full = 0.72;       // ...and are all rock here
uniform float cliff_grey = 0.38;       // how much of the rock's orange is taken out
uniform vec3 cliff_green : source_color = vec3(0.36, 0.4, 0.2);       // bushes and moss on the ledges
uniform float cliff_growth = 0.75;     // how much of it grows

// the volcano: dark ash and lava high up, and snow that reaches down its gullies in streaks
uniform vec2 volcano = vec2(652.0, 1752.0);
uniform float snow_line = 965.0;       // metres above the sea: white from here up...
uniform float snow_reach = 150.0;      // ...and how far below it the streaks come down
uniform vec3 snow_tint : source_color = vec3(0.93, 0.95, 1.0);
uniform vec3 lava_tint = vec3(0.6, 0.55, 0.54);

uniform int gravel_layer = 9;
uniform int track_layer = 3;
uniform float shoulder = 1.25;         // metres of gravel beside the asphalt
uniform float dirt_half_width = 3.8;
uniform vec3 dust_tint = vec3(1.12, 1.0, 0.84);        // loose gravel by the roads
uniform vec3 track_tint = vec3(0.98, 0.89, 0.76);       // earth packed by the wheels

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
	if (world_normal.y < 0.7) {
		// steep: the shape over a dozen metres (with the 2 m one every little furrow drew a dark line down the slope)
		int S3 = s * 3;
		vec3 wide = vec3(h_at(t - ivec2(S3, 0)) - h_at(t + ivec2(S3, 0)), 2.0 * spacing * float(S3), h_at(t - ivec2(0, S3)) - h_at(t + ivec2(0, S3)));
		world_normal = normalize(mix(world_normal, normalize(wide), 0.75 * (1.0 - smoothstep(0.55, 0.7, world_normal.y))));
	}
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
	// gravel beside the asphalt, and dirt roads with the ruts the wheels leave (road_map: R metres to the asphalt's
	// edge, G metres across from the middle of the dirt road, B metres to that middle)
	vec2 rm_uv = (g + 0.5) / float(map_size);
	vec3 rm = texture(road_map, rm_uv).rgb * 255.0;
	float to_edge = rm.r / 16.0 - 4.0;
	float to_mid = rm.b / 20.0;
	float worn = 0.0;
	if ((to_edge < 4.0 || to_mid < dirt_half_width + 2.0) && natural > 0.05) {
		float n1 = texture(macro_noise, world_pos.xz * 0.11).r - 0.5;
		float n2 = texture(macro_noise, world_pos.zx * 0.43).r - 0.5;
		vec2 guv = world_pos.xz * 0.34;
		vec4 ga = texture(albedo_array, vec3(guv, float(gravel_layer)));
		vec4 gn = texture(normal_array, vec3(guv, float(gravel_layer)));
		vec3 gravel = ga.rgb * tints[gravel_layer] * dust_tint;
		float wob = n1 * 1.5 + n2 * 1.1 + (ga.a - 0.5) * 0.5;
		float side_ = 1.0 - smoothstep(shoulder - 0.55, shoulder + 0.45, to_edge + wob);
		float road_ = 1.0 - smoothstep(dirt_half_width - 0.8, dirt_half_width + 0.5, to_mid + wob * 1.1);
		vec3 col = gravel;
		vec3 nn = gn.rgb * 2.0 - 1.0;
		float rr = gn.a;
		if (road_ > 0.01 && to_edge > 0.0) {
			float x = (rm.g - 128.0) / 15.0 + n1 * 0.7;                  // the tracks wander a little
			float ax = abs(x);
			vec2 e = vec2((ax - 0.92) / 0.34, (ax - 2.72) / 0.36);
			vec2 rut = exp(-e * e);
			float ruts = max(rut.x, rut.y * 0.85) * (0.75 + n2 * 0.9);
			vec4 ta = texture(albedo_array, vec3(world_pos.xz * 0.27, float(track_layer)));
			vec4 tn = texture(normal_array, vec3(world_pos.xz * 0.27, float(track_layer)));
			vec3 track = ta.rgb * tints[track_layer] * track_tint * mix(1.16, 0.58, clamp(ruts, 0.0, 1.0));
			float packed = clamp(ruts * 1.5 + 0.42 + n1 * 0.9 - (ga.a - 0.5) * 0.9, 0.0, 1.0);
			col = mix(gravel, track, packed);
			nn = mix(nn, tn.rgb * 2.0 - 1.0, packed);
			// the ruts' sides: sloped across the road
			vec2 px = vec2(1.0 / float(map_size), 0.0);
			float gx = textureLod(road_map, rm_uv + px, 0.0).g - textureLod(road_map, rm_uv - px, 0.0).g;
			float gz = textureLod(road_map, rm_uv + px.yx, 0.0).g - textureLod(road_map, rm_uv - px.yx, 0.0).g;
			vec2 acr = vec2(gx, gz) / max(length(vec2(gx, gz)), 1e-4);
			float slope = -2.0 * (e.x * rut.x / 0.34 + e.y * rut.y * 0.85 / 0.36) * sign(x) * 0.12;      // metres up per metre across
			n = normalize(n + vec3(acr.x, 0.0, acr.y) * slope * road_ * (1.0 - smoothstep(40.0, 120.0, distance(world_pos, CAMERA_POSITION_WORLD))) * smoothstep(0.0, 1.2, dirt_half_width - ax));
			rr = mix(rr, mix(tn.a, 0.25, wetness * clamp(ruts, 0.0, 1.0)), packed);
			col *= mix(1.0, 0.6, wetness * clamp(ruts, 0.0, 1.0));
		}
		worn = max(side_, road_) * clamp(natural * 1.5, 0.0, 1.0) * smoothstep(0.72, 0.86, n.y);
		albedo = mix(albedo, col * mix(0.88, 1.12, m), worn);
		tnormal = mix(tnormal, nn, worn);
		rough = mix(rough, rr, worn);
	}
	vec3 t = normalize(vec3(1.0, 0.0, 0.0) - n * n.x);
	vec3 b = cross(n, t);
	tnormal.xy *= normal_strength;
	vec3 wn = normalize(t * tnormal.x + b * tnormal.y + n * max(tnormal.z, 0.05));
	// steep: bare rock with its strata, laid on from the side the slope faces
	float edge = (texture(macro_noise, world_pos.xz * 0.023).r - 0.5) * 0.16 + (lum - 1.0) * 0.05;
	float cliff = (1.0 - smoothstep(cliff_full, cliff_from, n.y + edge)) * natural * (1.0 - worn);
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
		// big light and dark patches, laid on from the side too (from above they were drawn out into streaks)
		vec2 buv = side.x > side.y ? vec2(world_pos.z, -world_pos.y) : vec2(world_pos.x, -world_pos.y);
		float broad_side = dot(texture(albedo_array, vec3(buv * 0.017, 2.0)).rgb, vec3(0.33)) / max(dot(textureLod(albedo_array, vec3(0.5, 0.5, 2.0), 9.0).rgb, vec3(0.33)), 0.01);
		float strata = texture(macro_noise, vec2(world_pos.y * 0.021 + m * 0.4, world_pos.x * 0.0011)).r;
		ca *= tints[2] * mix(vec3(0.74, 0.7, 0.66), vec3(1.26, 1.13, 0.98), strata) * mix(0.8, 1.2, clamp(broad_side, 0.0, 1.5) / 1.5);
		ca = mix(ca, vec3(dot(ca, vec3(0.3, 0.55, 0.15))) * vec3(1.05, 1.0, 0.93), cliff_grey);
		// growth on the ledges and in the hollows: patches of 5-20 m, thinner where it is steepest
		float g1 = texture(macro_noise, buv * 0.021 + 0.4).r * 0.6 + texture(macro_noise, buv * 0.093).r * 0.4;
		float grow = smoothstep(0.5, 0.62, g1 + (n.y - 0.5) * 0.28 + (cr - 0.7) * 0.2) * cliff_growth;
		ca = mix(ca, cliff_green * mix(0.55, 1.3, texture(macro_noise, buv * 0.37).r), grow);
		cr = mix(cr, 0.95, grow);
		albedo = mix(albedo, ca, cliff);
		wn = normalize(mix(wn, normalize(n + cn * 0.9), cliff));
		rough = mix(rough, cr, cliff);
	}
	vec2 from_top = world_pos.xz - volcano;
	float top_d = length(from_top);
	if (top_d < 950.0 && world_pos.y > 560.0) {
		float high = smoothstep(560.0, 860.0, world_pos.y) * (1.0 - smoothstep(800.0, 950.0, top_d)) * (1.0 - worn);
		albedo = mix(albedo, mix(albedo, vec3(dot(albedo, vec3(0.33))), 0.55) * lava_tint, high);
		// streaks: noise drawn out down the slope (round the top it repeats a whole number of times: no seam)
		float turn_ = atan(from_top.y, from_top.x) / 6.2831853;
		float s1 = texture(macro_noise, vec2(turn_ * 9.0, top_d * 0.0011)).r;
		float s2 = texture(macro_noise, vec2(turn_ * 31.0 + 0.37, top_d * 0.0032)).r;
		float s3 = texture(macro_noise, world_pos.xz * 0.045).r;
		float level = (world_pos.y - snow_line) / snow_reach + (s1 - 0.5) * 2.1 + (s2 - 0.5) * 1.3 + (s3 - 0.5) * 0.5;
		float lies = smoothstep(0.24, 0.5, n.y + (s3 - 0.5) * 0.25);              // none on the walls
		float snow = smoothstep(-0.12, 0.16, level) * lies * (1.0 - worn * 0.9);
		albedo = mix(albedo, snow_tint * mix(0.86, 1.0, s3), snow);
		wn = normalize(mix(wn, n, snow * 0.75));
		rough = mix(rough, 0.62, snow);
	}
	ALBEDO = albedo * mix(1.0, 0.68, wetness);                 // rain: darker, a little shinier
	ROUGHNESS = clamp(rough - 0.22 * wetness, 0.3, 1.0);
	METALLIC = 0.0;
	SPECULAR = mix(0.14, 0.5, wetness);                        // dry earth and grass do not mirror a low sun
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
