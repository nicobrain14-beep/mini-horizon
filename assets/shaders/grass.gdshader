shader_type spatial;
// Grass around the car (scripts/world/grass.gd). Tiles of tufts slide along with the camera; this shader finds the
// ground under each tuft from the terrain's own maps: how high it is, what is painted there (grass, forest floor,
// dry land, fields...) and whether something is built on it (mask), and takes the ground's colour, so the blades
// grow out of the terrain instead of lying on it. Wind like the trees', and the car presses it down.
render_mode cull_disabled, specular_disabled;

global uniform vec3 veg_camera;
global uniform vec4 veg_wind;
global uniform float wetness;

uniform sampler2D heightmap : filter_nearest, repeat_disable;
uniform sampler2D controlmap : filter_nearest, repeat_disable;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform sampler2DArray albedo_array : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 tints[16];
uniform vec3 macro_variation_1 : source_color = vec3(0.9, 1.0, 0.85);
uniform vec3 macro_variation_2 : source_color = vec3(1.0, 0.92, 0.82);
uniform float macro_scale = 0.0016;
uniform vec3 lush_tint : source_color = vec3(0.93, 0.97, 0.8);       // the meadows' patches, as in terrain.gdshader
uniform vec3 golden_tint : source_color = vec3(1.0, 0.95, 0.74);
uniform vec2 area_origin;
uniform float spacing = 2.0;
uniform int map_size = 2000;
// how thick (x), how tall (y), how dry (z) the grass is on each painted ground; w: flowers
uniform vec4 kinds[16];
uniform float verge_height = 0.75;            // how much taller the grass beside the roads is
uniform vec2 fade_in = vec2(-1.0, 0.0);      // the far tufts appear where the near ones end
uniform vec2 fade_out = vec2(24.0, 32.0);
uniform vec3 car_pos = vec3(1e6);
uniform vec3 car_dir = vec3(0.0, 0.0, 1.0);

varying vec3 v_col;
varying float v_h;
varying float v_flower;

float h_at(ivec2 t) {
	return texelFetch(heightmap, clamp(t, ivec2(0), ivec2(map_size - 1)), 0).r;
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float r1 = hash(root.xz * 13.7);
	float r2 = hash(root.zx * 7.3 + 5.1);
	root.xz += (vec2(r1, r2) - 0.5) * 0.7;
	vec2 g = (root.xz - area_origin) / spacing;
	ivec2 i = ivec2(floor(g));
	vec2 f = g - floor(g);
	float y00 = h_at(i), y10 = h_at(i + ivec2(1, 0)), y01 = h_at(i + ivec2(0, 1)), y11 = h_at(i + ivec2(1, 1));
	// the same two triangles the ground is made of
	float y = f.x + f.y <= 1.0 ? y00 + f.x * (y10 - y00) + f.y * (y01 - y00) : y11 + (1.0 - f.x) * (y01 - y11) + (1.0 - f.y) * (y10 - y11);
	vec3 gn = normalize(vec3(y00 + y01 - y10 - y11, 2.0 * spacing, y00 + y10 - y01 - y11));
	uint c = floatBitsToUint(texelFetch(controlmap, clamp(i + ivec2(int(f.x + r1), int(f.y + r2)), ivec2(0), ivec2(map_size - 1)), 0).r);
	int base = int((c >> 27u) & 31u);
	int over = int((c >> 22u) & 31u);
	float blend = float((c >> 14u) & 255u) / 255.0;
	int k = r2 < blend ? over : base;
	vec4 kind = kinds[k];
	float free = texture(mask, (g + 0.5) / float(map_size)).r * 63.75;      // metres to the nearest road or wall
	float patch_ = texture(macro_noise, root.xz * 0.021).r;
	float dist = distance(root.xz, veg_camera.xz);
	float verge = smoothstep(0.6, 1.6, free) * (1.0 - smoothstep(3.0, 5.5, free)) * step(0.25, kind.x);       // tall and thick along the roads, where nobody grazes or mows
	float grow = step(r1 * 0.999 + 0.001, max(kind.x * smoothstep(0.18, 0.55, patch_ + kind.x * 0.25), verge * 0.85));
	grow *= smoothstep(0.7, 1.8, free + (patch_ - 0.5) * 1.6) * smoothstep(0.72, 0.86, gn.y);
	grow *= 1.0 - smoothstep(fade_out.x, fade_out.y, dist + r2 * 3.0);
	grow *= smoothstep(fade_in.x, fade_in.y, dist + r2 * 3.0);
	float size = grow * kind.y * mix(0.65, 1.35, r2) * mix(0.7, 1.15, patch_) * (1.0 + verge * verge_height * (0.35 + 0.65 * r1));
	// the ground's own colour (a blurred read of its photo), a little lighter towards the tip
	vec3 col = mix(textureLod(albedo_array, vec3(g * 0.25, float(base)), 6.0).rgb * tints[base], textureLod(albedo_array, vec3(g * 0.25, float(over)), 6.0).rgb * tints[over], blend);
	col *= mix(macro_variation_1, macro_variation_2, texture(macro_noise, root.xz * macro_scale).r);
	float gold = smoothstep(0.36, 0.64, texture(macro_noise, root.xz * 0.0085 + 0.21).r * 0.65 + texture(macro_noise, root.zx * 0.031).r * 0.35);
	float green = (base <= 1 ? 1.0 - blend : 0.0) + (over <= 1 ? blend : 0.0);
	col *= mix(vec3(1.0), mix(lush_tint, golden_tint * 1.22, gold), green);
	float up = UV.y;                            // 0 at the root, 1 at the tip
	vec3 tip = mix(col * vec3(1.4, 1.36, 1.0), vec3(0.6, 0.5, 0.28), clamp(kind.z + gold * green * 0.3, 0.0, 1.0) * mix(0.35, 0.9, r1));
	v_col = mix(col * 0.72, tip, up);
	v_flower = 0.0;
	if (UV2.x > 0.5) {                          // the flower's head: only a few tufts have one
		float has = step(1.0 - kind.w, hash(floor(root.xz * 0.35) + 3.0) * 0.6 + r2 * 0.4) * grow;
		float which = hash(floor(root.xz * 0.11));
		v_col = which < 0.3 ? vec3(0.95, 0.42, 0.03) : (which < 0.55 ? vec3(0.9, 0.78, 0.1) : (which < 0.8 ? vec3(0.85, 0.83, 0.86) : vec3(0.5, 0.16, 0.62)));
		v_flower = 1.0;
		size *= has;
	}
	mat3 turn = mat3(MODEL_MATRIX);
	vec3 p = turn * VERTEX;
	p.xz *= grow > 0.02 ? mix(0.8, 1.1, r1) : 0.0;
	p.y *= size;
	float bend = up * up;
	float t = TIME * veg_wind.w;
	vec2 dir = normalize(veg_wind.xy + vec2(1e-4));
	float gust = 0.5 + 0.5 * sin(dot(root.xz, dir) * 0.16 - t * 1.25);
	float sway = gust * 0.75 + 0.3 * sin(t * 3.7 + r1 * 6.28 + root.x) + 0.1;
	p.xz += dir * sway * bend * size * 0.42 * clamp(veg_wind.z, 0.3, 2.5);
	// the car pushes it away and flattens it
	vec3 to_car = root - car_pos;
	float side = abs(dot(to_car.xz, vec2(car_dir.z, -car_dir.x)));
	float along = abs(dot(to_car.xz, car_dir.xz));
	float press = (1.0 - smoothstep(0.7, 1.7, side)) * (1.0 - smoothstep(1.9, 3.1, along));
	p.xz += normalize(to_car.xz + 1e-3) * press * bend * 0.4;
	p.y *= 1.0 - 0.75 * press;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(root.x + p.x, y - 0.03 + p.y, root.z + p.z, 1.0)).xyz;
	NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * normalize(gn + vec3(dir.x, 0.0, dir.y) * 0.15 * up));
	v_h = up;
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = v_col * mix(1.0, 0.75, wetness);
	ROUGHNESS = 0.9;
	SPECULAR = mix(0.16, 0.5, wetness);
	AO = mix(0.55, 1.0, v_h);
	BACKLIGHT = v_col * 0.45 * v_h;
}
