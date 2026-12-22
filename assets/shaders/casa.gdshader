shader_type spatial;
// The game's own Mexican houses (tools/buildings/build_casas.py): one material for all of them, so a street costs few
// draw calls. Each vertex says what it is made of (COLOR.r * 15), which colour slot it uses (COLOR.g * 7), its baked
// shade (COLOR.b) and a random number (COLOR.a; on walls: the wall's height / 25); each copy of a house brings its
// colour and a seed (INSTANCE_CUSTOM), from which come its skirting, frames, door, sign and wear: no two look alike.
render_mode cull_back;

global uniform float night_glow;
global uniform float wetness;
global uniform vec4 env_zenith;
global uniform vec4 env_horizon;
global uniform vec4 env_ground;

uniform sampler2DArray albedo_array : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_array : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D signs : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D murals : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wear : hint_range(0.0, 1.0) = 0.38;           // old plaster showing, rain streaks, damp
uniform float lit_strength = 2.4;                            // windows at night
uniform float lit_share : hint_range(0.0, 1.0) = 0.55;

varying flat int mat_id;
varying flat int slot;
varying flat float rnd;
varying flat vec4 inst;
varying vec3 v_world;
varying float shade;

const int WALL = 0; const int TEJA = 1; const int BRICK = 2; const int STONE = 3; const int WOOD = 4; const int CONCRETE = 5;
const int SIGN = 6; const int PANE = 7; const int TRIM = 8; const int SHUTTER = 9; const int IRON = 10; const int LEAF = 11;
const int FLOWER = 12; const int PLASTIC = 13; const int LAMP = 14; const int GATE = 15;

float h1(float n) { return fract(sin(n * 78.233) * 43758.5453); }
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x), mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x), f.y);
}
float bar(float x, float centre, float half_width) {
	float aa = fwidth(x) + 1e-4;
	return smoothstep(centre - half_width - aa, centre - half_width, x) - smoothstep(centre + half_width, centre + half_width + aa, x);
}
// bars every `step` metres; far away they melt into an even shade
float bars(float x, float step_, float half_width) {
	float aa = fwidth(x);
	float d = abs(fract(x / step_) - 0.5) * step_;
	float sharp = smoothstep(half_width + aa, half_width, 0.5 * step_ - d);
	return mix(sharp, 2.0 * half_width / step_, smoothstep(0.2, 0.6, aa / step_));
}

vec3 frame_color(float s) {                 // window frames, bands: white, cream, stone, or the house's skirting
	int k = int(h1(s + 0.31) * 5.0);
	return k == 0 ? vec3(0.86, 0.84, 0.78) : k == 1 ? vec3(0.8, 0.7, 0.5) : k == 2 ? vec3(0.62, 0.6, 0.56) : k == 3 ? vec3(0.45, 0.13, 0.08) : vec3(0.84, 0.82, 0.76);
}
vec3 skirt_color(float s, vec3 wall) {
	int k = int(h1(s + 0.77) * 7.0);
	float light = dot(wall, vec3(0.3, 0.6, 0.1));
	if (light > 0.62) {                      // white houses: the red, blue or ochre band of the villages
		return k < 4 ? vec3(0.36, 0.07, 0.045) : k == 4 ? vec3(0.05, 0.13, 0.36) : k == 5 ? vec3(0.62, 0.34, 0.06) : vec3(0.05, 0.24, 0.17);
	}
	return k < 3 ? wall * wall * vec3(0.55, 0.5, 0.5) : k == 3 ? vec3(0.32, 0.06, 0.05) : k == 4 ? vec3(0.8, 0.77, 0.7) : k == 5 ? vec3(0.07, 0.12, 0.24) : wall * 0.42;
}
vec3 door_color(float s) {
	int k = int(h1(s + 1.9) * 7.0);
	return k == 0 ? vec3(0.05, 0.17, 0.13) : k == 1 ? vec3(0.06, 0.13, 0.27) : k == 2 ? vec3(0.32, 0.055, 0.045) : k == 3 ? vec3(0.19, 0.1, 0.05) : k == 4 ? vec3(0.29, 0.155, 0.07) : k == 5 ? vec3(0.13, 0.065, 0.035) : vec3(0.42, 0.24, 0.1);
}

void vertex() {
	mat_id = int(COLOR.r * 15.0 + 0.5);
	slot = int(COLOR.g * 7.0 + 0.5);
	shade = COLOR.b;
	rnd = COLOR.a;
	inst = INSTANCE_CUSTOM;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// the texture's directions on this face: along it and up it (UVs are metres in those directions)
	vec3 t = cross(vec3(0.0, 1.0, 0.0), NORMAL);
	t = dot(t, t) < 1e-4 ? vec3(1.0, 0.0, 0.0) : normalize(t);
	TANGENT = t;
	BINORMAL = cross(NORMAL, t);
	if (mat_id == LEAF || mat_id == FLOWER) {
		VERTEX += vec3(0.02, 0.012, 0.02) * sin(TIME * vec3(1.7, 2.3, 1.3) + v_world.zxy * 2.1 + rnd * 6.0);
	}
}

void fragment() {
	float seed = inst.a;
	vec3 wall = inst.rgb;
	vec3 col = vec3(0.5);
	vec3 nrm = vec3(0.5, 0.5, 1.0);
	float rough = 0.85;
	float metal = 0.0;
	float spec = 0.4;
	float ao = shade;
	vec3 emit = vec3(0.0);
	float layer = -1.0;
	float tile = 0.4;
	if (mat_id == WALL && slot == 3) {                                       // the domes: glazed tiles in zigzag, as in Puebla
		vec2 c = floor(UV / 0.2);
		float zig = mod(c.y + abs(mod(c.x, 8.0) - 4.0), 6.0);
		vec3 blue = vec3(0.025, 0.075, 0.3);
		vec3 glaze = zig < 2.0 ? vec3(0.78, 0.5, 0.06) : zig < 3.0 ? vec3(0.78, 0.76, 0.68) : zig < 5.0 ? blue : vec3(0.78, 0.76, 0.68);
		float px = max(fwidth(UV.x), fwidth(UV.y)) / 0.2;                    // far away the tiles melt into their mean colour
		glaze = mix(glaze, vec3(0.53, 0.45, 0.28), smoothstep(0.45, 1.6, px));
		vec2 e = abs(fract(UV / 0.2) - 0.5);
		float joint = smoothstep(0.44, 0.48, max(e.x, e.y)) * (1.0 - smoothstep(0.1, 0.4, px));
		col = mix(glaze * mix(0.82, 1.08, mix(h2(c), 0.5, smoothstep(0.3, 1.0, px))), vec3(0.3, 0.27, 0.22), joint);
		rough = mix(0.22, 0.8, joint);
		spec = 0.55;
	} else if (mat_id == WALL || mat_id == TRIM && slot < 3) {
		vec2 p = vec2(UV.x, UV.y);
		vec3 paint = mat_id == TRIM ? (slot == 1 ? skirt_color(seed, wall) : slot == 2 ? vec3(0.8, 0.79, 0.74) : frame_color(seed))
				: slot == 1 ? skirt_color(seed, wall) : slot == 2 ? vec3(0.72, 0.71, 0.68) : wall;
		vec3 q = vec3(p.x, -p.y, 0.0);
		vec4 a = texture(albedo_array, vec3(q.xy * 0.42, 0.0));
		vec4 n = texture(normal_array, vec3(q.xy * 0.42, 0.0));
		vec2 wp = vec2(v_world.x + v_world.z * 0.83, v_world.y);
		float big = noise(wp * vec2(0.55, 0.4)) * 0.6 + noise(wp * 1.9) * 0.4;
		if (mat_id == WALL && (slot == 0 || slot == 4)) {
			float skirt_h = h1(seed + 4.2) < 0.72 ? mix(0.75, 1.25, h1(seed + 5.5)) : 0.0;
			float aa = fwidth(p.y) + 0.004;
			float in_skirt = 1.0 - smoothstep(skirt_h - aa, skirt_h, p.y);
			float line = bar(p.y, skirt_h + 0.05, 0.022) * step(0.5, h1(seed + 6.1)) * step(0.1, skirt_h);
			paint = mix(paint, skirt_color(seed, wall), max(in_skirt, line));
		}
		col = a.rgb * a.rgb * paint * 1.32;                              // brushed and faded unevenly
		col = mix(col, vec3(dot(col, vec3(0.333))) * 1.15 + 0.02, 0.16 * big);
		col *= 0.86 + 0.24 * big;
		nrm = n.rgb;
		rough = 0.78 + 0.2 * n.a;
		if (mat_id == WALL) {
			float top = rnd * 25.0;
			float w = slot == 4 ? wear * 0.1 : wear * mix(0.35, 1.25, h1(seed + 8.8));      // slot 4: the landmarks, looked after
			// old plaster and brick where the paint has come off: low down, at the top and here and there
			float edge = exp(-p.y * 1.3) * 0.3 + exp(-max(top - p.y, 0.0) * 2.2) * 0.12;
			float peel = noise(wp * 1.35 + seed * 31.0) * 0.62 + noise(wp * 5.1) * 0.27 + noise(wp * 15.0) * 0.11;
			float bare = smoothstep(0.80 - 0.2 * w, 0.82 - 0.2 * w, peel + edge * w - (slot == 4 ? 0.06 : 0.0));
			if (bare > 0.01) {
				vec4 o = texture(albedo_array, vec3(q.xy * 0.38, 6.0));
				vec4 on = texture(normal_array, vec3(q.xy * 0.38, 6.0));
				float rim = 1.0 - smoothstep(0.82 - 0.2 * w, 0.845 - 0.2 * w, peel + edge * w);
				col = mix(col, o.rgb * mix(vec3(1.25, 1.12, 0.98), vec3(1.5), rim * 0.4), bare);
				nrm = mix(nrm, on.rgb, bare);
			}
			// rain streaks down from the top, damp and dust at the foot
			float streak = noise(vec2(wp.x * 5.0, wp.y * 0.25)) * noise(vec2(wp.x * 17.0, wp.y * 0.4 + 9.0));
			float reach = clamp(1.0 - (top - p.y) / 2.4, 0.0, 1.0);
			col *= 1.0 - smoothstep(0.22, 0.6, streak) * reach * (0.35 + 0.5 * w);
			float damp = 1.0 - smoothstep(0.0, 0.5 + 0.5 * noise(vec2(wp.x * 1.3, 2.0)), p.y);
			col = mix(col, col * vec3(0.6, 0.55, 0.48), damp * (0.35 + 0.45 * w));
		}
		ao *= mix(0.72, 1.0, smoothstep(0.0, 0.35, p.y));
	} else if (mat_id == TEJA) {
		vec2 q = UV * vec2(0.5, -0.5);
		vec4 a = texture(albedo_array, vec3(q, 1.0));
		col = a.rgb * mix(vec3(0.82, 0.8, 0.8), vec3(1.16, 1.02, 0.92), h1(seed + 2.4)) * (slot == 1 ? 0.95 : 1.0);
		col = mix(vec3(dot(col, vec3(0.3, 0.6, 0.1))), col, 0.7) * mix(0.72, 0.98, noise(v_world.xz * 2.3));      // sun-worn clay, not fresh orange
		float moss = smoothstep(0.55, 0.85, noise(v_world.xz * 0.7) * 0.6 + noise(v_world.xz * 3.1) * 0.4);
		col = mix(col, vec3(0.13, 0.13, 0.09), moss * 0.5);
		vec4 n = texture(normal_array, vec3(q, 1.0));
		nrm = n.rgb;
		NORMAL_MAP_DEPTH = 1.5;
		rough = 0.65 + 0.3 * n.a;
	} else if (mat_id == BRICK || mat_id == STONE || mat_id == CONCRETE) {
		bool carved = mat_id == STONE && slot == 0;                       // frames and cornices: smooth, no joints
		layer = mat_id == BRICK ? 2.0 : mat_id == STONE ? (carved ? 5.0 : 3.0) : 5.0;
		tile = mat_id == BRICK ? 0.62 : mat_id == STONE ? (carved ? 0.9 : 0.55) : 0.33;
		vec2 q = UV * vec2(tile, -tile);
		vec4 a = texture(albedo_array, vec3(q, layer));
		vec4 n = texture(normal_array, vec3(q, layer));
		vec3 tint = vec3(1.0);
		if (mat_id == STONE) {                                             // cantera: pink, grey, honey or greenish by house
			int k = int(h1(seed + 3.3) * 4.0);
			tint = k == 0 ? vec3(1.05, 0.82, 0.74) : k == 1 ? vec3(0.86, 0.85, 0.82) : k == 2 ? vec3(1.05, 0.93, 0.74) : vec3(0.9, 0.78, 0.68);
			tint *= carved ? 1.5 : 1.0;
		} else if (mat_id == BRICK) {
			tint = mix(vec3(1.08, 0.94, 0.86), vec3(1.2, 1.05, 0.95), h1(seed + 1.4));
		} else if (slot == 1) {                                            // the roof: red waterproofing, white, or bare
			float k = h1(seed + 9.7);
			tint = k < 0.36 ? vec3(0.42, 0.15, 0.1) : k < 0.52 ? vec3(0.62, 0.61, 0.58) : vec3(0.34, 0.32, 0.29);
			float stains = noise(v_world.xz * 0.35) * 0.55 + noise(v_world.xz * 1.6) * 0.3 + noise(v_world.xz * 7.0) * 0.15;
			tint *= 0.62 + 0.62 * stains;
			a.rgb = mix(vec3(1.0), a.rgb / 0.24, 0.12);                       // screed: only a trace of the wall's boards
			n.rgb = mix(vec3(0.5, 0.5, 1.0), n.rgb, 0.2);
		}
		col = a.rgb * tint * (0.85 + 0.25 * noise(vec2(v_world.x + v_world.z, v_world.y) * 0.9));
		nrm = n.rgb;
		rough = 0.7 + 0.28 * n.a;
		if (mat_id != CONCRETE || slot == 0) {
			ao *= mix(0.72, 1.0, smoothstep(0.0, 0.35, UV.y)) ;
		}
	} else if (mat_id == WOOD || mat_id == GATE) {
		vec2 sz = UV2;
		if (sz.x > 0.0) {
			// a door: two leaves with panels, or a metal gate with ribs
			vec2 m = UV * sz;
			vec3 paint = door_color(seed + rnd * 0.0);
			float leaves = mat_id == GATE && sz.x > 2.0 ? 4.0 : sz.x > 1.05 ? 2.0 : 1.0;
			float lw = sz.x / leaves;
			vec2 l = vec2(mod(m.x, lw), m.y);
			float gap = 1.0 - smoothstep(0.004, 0.014, min(l.x, lw - l.x));
			float rows = mat_id == GATE ? 2.0 : 4.0;
			vec2 cell = vec2((l.x - 0.09) / (lw - 0.18), fract((m.y - 0.12) / (sz.y - 0.2) * rows));
			vec2 e = min(cell, 1.0 - cell) * vec2(lw - 0.18, (sz.y - 0.2) / rows);
			float inside = step(0.0, cell.x) * step(cell.x, 1.0) * step(0.12, m.y) * step(m.y, sz.y - 0.08);
			float dist = min(e.x, e.y - 0.04);
			float groove = (1.0 - smoothstep(0.0, 0.02, abs(dist - 0.012))) * inside;
			vec4 a = texture(albedo_array, vec3(m.x * 0.8, -m.y * 0.8, 4.0));
			vec4 n = texture(normal_array, vec3(m.x * 0.8, -m.y * 0.8, 4.0));
			if (mat_id == GATE) {
				paint = h1(seed + 1.2) < 0.5 ? vec3(0.055, 0.06, 0.065) : h1(seed + 1.2) < 0.75 ? vec3(0.62, 0.61, 0.57) : paint;
				float rib = bars(m.x, 0.11, 0.012) * inside * step(0.03, dist);
				col = paint * (1.0 - 0.35 * rib) * (0.9 + 0.2 * noise(m * 3.0));
				float rust = smoothstep(0.62, 0.8, noise(m * vec2(3.0, 1.6) + seed * 17.0) + exp(-m.y * 4.0) * 0.35);
				col = mix(col, vec3(0.22, 0.09, 0.035), rust * 0.6);
				rough = 0.42;
				nrm.x += rib * 0.12;
			} else {
				col = paint * (a.r * 1.5 + 0.32);
				nrm = mix(vec3(0.5, 0.5, 1.0), n.rgb, 0.6);
				rough = 0.55;
			}
			col *= 1.0 - 0.72 * max(gap, groove);
			ao *= 1.0 - 0.45 * smoothstep(0.5, 0.0, sz.y - m.y);
			float knob = 1.0 - smoothstep(0.028, 0.036, length(vec2(l.x - (lw - 0.07), m.y - 1.05)));
			col = mix(col, vec3(0.5, 0.36, 0.14), knob);
			metal = knob;
			rough = mix(rough, 0.35, knob);
		} else {
			vec4 a = texture(albedo_array, vec3(UV.yx * vec2(0.7, 0.7), 4.0));
			vec3 t = slot == 2 ? vec3(0.62, 0.44, 0.3) : vec3(0.95, 0.76, 0.52);
			col = a.rgb * t;
			nrm = texture(normal_array, vec3(UV.yx * vec2(0.7, 0.7), 4.0)).rgb;
			rough = 0.8;
		}
	} else if (mat_id == SIGN) {
		if (slot == 1) {
			float k = floor(h1(seed + 11.0) * 4.0);
			col = texture(murals, (vec2(mod(k, 2.0), floor(k / 2.0)) + vec2(UV.x, 1.0 - UV.y) * 0.996 + 0.002) / 2.0).rgb;
			float peel = noise(UV * UV2 * 1.7 + seed * 13.0) * 0.6 + noise(UV * UV2 * 6.0) * 0.4;
			col = mix(col, vec3(0.6, 0.57, 0.52), smoothstep(0.74, 0.77, peel));
			nrm = texture(normal_array, vec3(UV * UV2 * 0.42, 0.0)).rgb;
		} else {
			float k = floor(fract(seed * 7.13 + rnd * 3.7) * 32.0);
			col = texture(signs, (vec2(mod(k, 4.0), floor(k / 4.0)) + vec2(UV.x, 1.0 - UV.y) * vec2(0.996, 0.984) + vec2(0.002, 0.008)) / vec2(4.0, 8.0)).rgb;
			rough = 0.6;
			emit = col * 0.55 * night_glow;                                 // a lamp over it at night
		}
	} else if (mat_id == PANE) {
		vec2 sz = UV2;
		vec2 m = UV * sz;
		float id = fract(seed * 5.77 + rnd * 9.31);
		float lit = step(1.0 - lit_share, id) * smoothstep(id * 0.5, id * 0.5 + 0.25, night_glow);
		vec3 warm = mix(vec3(1.0, 0.55, 0.23), vec3(1.0, 0.82, 0.58), h1(id + 0.7));
		if (slot == 2) {
			// a shop seen from the street: shelves full of coloured goods, a counter, a lit ceiling
			float floor_y = m.y;
			vec2 g = vec2(m.x / 0.13, (m.y - 0.95) / 0.36);
			vec2 c = floor(g);
			vec2 f = fract(g);
			float tall_ = 0.45 + 0.45 * h2(c + seed * 91.0);
			float item = step(0.06, f.x) * step(f.x, 0.94) * step(f.y, tall_) * step(0.1, f.y);
			vec3 goods = 0.25 + 0.6 * vec3(h2(c + 3.0 + seed), h2(c + 17.0 + seed), h2(c + 29.0 + seed));
			vec3 inside = mix(vec3(0.075, 0.06, 0.05), goods * goods * 0.55, item);
			inside = mix(inside, vec3(0.16, 0.1, 0.06), step(f.y, 0.1));
			if (floor_y < 0.95) {
				inside = mix(vec3(0.2, 0.13, 0.08), vec3(0.34, 0.33, 0.31), step(0.86, floor_y)) * (0.4 + 0.6 * floor_y);
			}
			float fall = 0.35 + 0.65 * smoothstep(0.0, 0.8, sz.y - m.y) * smoothstep(0.0, 0.3, min(m.x, sz.x - m.x));
			col = inside * fall;
			rough = 0.7;
			emit = inside * vec3(1.0, 0.9, 0.74) * mix(0.55, 3.4, night_glow) * fall * mix(env_ground.r + 0.3, 1.0, night_glow);
		} else {
			float fw = 0.055;
			vec2 aa = fwidth(m) + 1e-4;
			vec2 inner = smoothstep(vec2(fw), vec2(fw) + aa, m) * smoothstep(vec2(fw), vec2(fw) + aa, sz - m);
			float frame = 1.0 - inner.x * inner.y;
			frame = max(frame, bar(m.x, sz.x * 0.5, 0.035));
			if (sz.y > 1.35) {
				frame = max(frame, bar(m.y, sz.y - 0.5, 0.028));
				frame = max(frame, step(1.8, sz.y) * step(m.y, 0.62));       // tall ones: wood below
				frame = max(frame, bar(m.y, sz.y * 0.5 + 0.05, 0.016));
			}
			float shut = step(0.86, fract(id * 13.0)) * step(1.3, sz.y);     // some keep the shutters closed
			vec3 fc = h1(seed + 1.9) < 0.6 ? door_color(seed) : vec3(0.72, 0.7, 0.64);
			vec4 a = texture(albedo_array, vec3(m * 0.8, 4.0));
			vec3 wood = fc * (a.r * 1.2 + 0.4) * (1.0 - 0.5 * bars(m.y, 0.07, 0.008) * shut * (1.0 - frame));
			frame = max(frame, shut);
			// glass: a dark room, curtains in some, the sky on it
			float curtain = step(0.45, fract(id * 7.0)) * smoothstep(0.3, 0.24, abs(abs(UV.x - 0.5) - 0.28)) ;
			vec3 room = mix(vec3(0.018, 0.02, 0.024), vec3(0.3, 0.27, 0.22) * (0.75 + 0.25 * sin(m.x * 55.0)), curtain * 0.75);
			vec3 v = normalize((INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).xyz);
			vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
			vec3 r = reflect(v, wn);
			float fres = 0.1 + 0.9 * pow(1.0 - max(dot(-v, wn), 0.0), 4.0);
			vec3 sky = mix(env_horizon.rgb, env_zenith.rgb, clamp(r.y * 1.6, 0.0, 1.0));
			float roofs = 0.28 + 0.16 * noise(vec2(v_world.x * 0.35 + r.x * 6.0, v_world.z * 0.35 + r.z * 6.0));     // the houses across the street
			sky = mix(env_ground.rgb * vec3(0.8, 0.62, 0.48), sky, smoothstep(roofs - 0.04, roofs + 0.04, r.y));
			col = mix(room, wood, frame);
			emit = sky * min(fres, 0.75) * (1.0 - frame) * (1.0 - lit * 0.6);
			vec2 cc = UV - vec2(0.5, 0.6);
			emit += warm * lit * lit_strength * (1.0 - frame) * (1.0 - 1.6 * dot(cc, cc)) * (0.75 + 0.25 * curtain * sin(m.x * 55.0)) * (0.4 + 0.6 * h1(id));
			rough = mix(0.2, 0.6, frame);
			spec = mix(0.5, 0.4, frame);
			if (slot == 1) {                                                // iron bars in front
				float ir = max(bars(m.x, 0.13, 0.011), max(bar(m.y, sz.y * 0.33, 0.014), bar(m.y, sz.y * 0.72, 0.014)));
				col = mix(col, vec3(0.02), ir);
				emit *= 1.0 - ir;
			}
		}
	} else if (mat_id == TRIM) {
		if (slot == 3) {                                                     // awnings: stripes or one colour
			vec3 c1 = door_color(seed * 1.7 + 0.2) * 1.9 + 0.03;
			float s = step(0.5, fract(UV.x / 0.42));
			float aa = clamp(fwidth(UV.x) / 0.42 * 2.0, 0.0, 1.0);
			col = mix(c1, vec3(0.8, 0.77, 0.7), mix(s, 0.5, aa) * step(0.35, h1(seed + 2.9)));
			col *= 0.85 + 0.15 * noise(v_world.xz * 2.0 + v_world.y);
		} else {                                                             // the washing
			col = slot == 4 ? vec3(0.8, 0.79, 0.76) : slot == 5 ? vec3(0.1, 0.2, 0.42) : slot == 6 ? vec3(0.62, 0.1, 0.12) : vec3(0.75, 0.55, 0.15);
		}
		rough = 0.9;
		BACKLIGHT = col * 0.35;
	} else if (mat_id == SHUTTER) {
		vec2 m = UV2.x > 0.0 ? UV * UV2 : UV;
		float rib = fract(m.y / 0.085);
		float far = smoothstep(0.25, 0.6, fwidth(m.y) / 0.085);
		vec3 c = h1(seed + 7.4) < 0.55 ? vec3(0.47, 0.48, 0.49) : h1(seed + 7.4) < 0.75 ? door_color(seed + 0.5) * 1.3 : vec3(0.68, 0.65, 0.56);
		col = c * mix(0.62 + 0.45 * sin(rib * 3.1416), 0.9, far) * (0.85 + 0.2 * noise(m * vec2(2.0, 5.0)));
		col = mix(col, vec3(0.2, 0.09, 0.04), smoothstep(0.66, 0.85, noise(m * vec2(2.2, 1.1) + seed * 9.0) + exp(-m.y * 5.0) * 0.3) * 0.55);
		nrm.y = mix(0.5 + 0.35 * cos(rib * 3.1416), 0.5, far);
		rough = 0.45;
		metal = 0.35;
	} else if (mat_id == IRON) {
		col = slot == 1 ? vec3(0.17, 0.075, 0.035) : vec3(0.022, 0.022, 0.025);
		rough = 0.55;
		metal = 0.3;
	} else if (mat_id == LEAF) {
		col = mix(vec3(0.05, 0.13, 0.025), vec3(0.13, 0.25, 0.05), rnd);
		BACKLIGHT = col * 0.9;
		rough = 0.65;
	} else if (mat_id == FLOWER) {
		float k = h1(seed + 12.3);
		vec3 c = k < 0.55 ? vec3(0.78, 0.035, 0.32) : k < 0.72 ? vec3(0.8, 0.16, 0.03) : k < 0.86 ? vec3(0.4, 0.06, 0.55) : vec3(0.85, 0.78, 0.7);
		col = c * mix(0.7, 1.25, rnd);
		BACKLIGHT = col * 0.8;
		rough = 0.7;
	} else if (mat_id == PLASTIC) {
		col = slot == 1 ? vec3(0.7, 0.7, 0.68) : h1(seed + 5.1) < 0.7 ? vec3(0.018, 0.018, 0.02) : vec3(0.62, 0.52, 0.36);
		col *= 1.0 - 0.3 * bars(UV.y, 0.22, 0.01);
		rough = 0.5;
	} else if (mat_id == LAMP) {
		col = vec3(0.7, 0.6, 0.42);
		emit = vec3(1.0, 0.66, 0.3) * 7.0 * night_glow;
	}
	ALBEDO = col * mix(1.0, mat_id == PANE ? 1.0 : 0.72, wetness);
	NORMAL_MAP = nrm;
	ROUGHNESS = clamp(rough - 0.3 * wetness, 0.05, 1.0);
	METALLIC = metal;
	SPECULAR = spec;
	EMISSION = emit;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
}
