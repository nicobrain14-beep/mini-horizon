shader_type spatial;
// Car paint for imported car models, with a glossy clear coat and metallic flakes under it.
// - Textured paint (old models): the red areas of the source texture are the paint, recoloured to
//   paint_color; trims, lights and badges keep the texture.
// - Untextured paint (the car series, material "Paint"): the whole surface is paint.
// Skins (scripts/vehicle/car_skins.gd) add a livery drawn in the car's own space (box_min..box_max,
// front = -Z), so it fits every car without UVs: stripes, two-tone, side stripe, fade, carbon hood,
// flames, camo, checker; and a finish: metallic, matte, pearl (colour shifts with the angle), chrome.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/car_env.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_albedo_tex = false;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;   // glTF: G roughness, B metallic
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 paint_color : source_color = vec4(0.95, 0.72, 0.05, 1.0);
uniform vec4 paint_color2 : source_color = vec4(0.05, 0.05, 0.06, 1.0);   // second livery colour
uniform int pattern = 0;        // 0 solid, 1 stripes, 2 two-tone, 3 side stripe, 4 fade, 5 carbon hood, 6 flames, 7 camo, 8 checker
uniform float pattern_scale = 1.0;
uniform float paint_metallic : hint_range(0.0, 1.0) = 0.55;
uniform float paint_roughness : hint_range(0.0, 1.0) = 0.38;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 1.0;
uniform float clearcoat_gloss : hint_range(0.0, 1.0) = 0.95;
uniform float pearl : hint_range(0.0, 1.0) = 0.0;          // angle colour shift towards paint_color2
uniform float flake_density = 900.0;        // flakes per UV unit (630 per metre without a texture)
uniform float flake_strength : hint_range(0.0, 1.0) = 0.35;
uniform vec3 box_min = vec3(-1.0, 0.0, -2.2);    // the car body's bounds (set by CarModel)
uniform vec3 box_max = vec3(1.0, 1.4, 2.2);

varying vec3 v_pos;        // body space
varying vec3 v_nrm;
varying vec3 v_world;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// soft edge 0..1 that stays about a pixel wide at any distance
float band(float d, float w) {
	float aa = max(fwidth(d), 1e-4);
	return 1.0 - smoothstep(w - aa, w + aa, d);
}

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// x: share of the second colour; y: carbon weave (0 = none)
vec2 livery(vec3 q, vec3 n) {
	vec3 sz = max(box_max - box_min, vec3(0.01));
	vec3 u = (q - box_min) / sz;          // 0..1; u.z = 0 at the front
	float s = pattern_scale;
	float half_w = sz.x * 0.5;
	float x = q.x - (box_min.x + box_max.x) * 0.5;
	if (pattern == 1) {            // two racing stripes over the top, nose to tail
		float d = abs(abs(x) - 0.16 * s);
		return vec2(band(d, 0.1 * s), 0.0);
	} else if (pattern == 2) {     // two-tone: roof and pillars in the second colour
		return vec2(smoothstep(0.62, 0.64, u.y), 0.0);
	} else if (pattern == 3) {     // a stripe along each side, at the shoulder
		float side = smoothstep(0.55, 0.75, abs(n.x));
		return vec2(band(abs(u.y - 0.47), 0.035 * s) * side, 0.0);
	} else if (pattern == 4) {     // fade from the front to the back, with a dotted edge
		float g = smoothstep(0.25, 0.8, u.z + (hash(floor(vec2(q.x, q.y) * 30.0)) - 0.5) * 0.12);
		return vec2(g, 0.0);
	} else if (pattern == 5) {     // carbon bonnet (and roof)
		float top = smoothstep(0.6, 0.85, n.y);
		float hood = (1.0 - smoothstep(0.36, 0.38, u.z)) * top;
		float roof = smoothstep(0.75, 0.77, u.y) * top;
		float m = max(hood, roof);
		return vec2(m, m);
	} else if (pattern == 6) {     // flames licking back from the nose
		float wave = vnoise(vec2(u.y * 9.0 * s, 3.0));
		float tongue = pow(abs(fract(u.y * 7.0 * s + vnoise(vec2(u.z * 3.0, u.y * 5.0)) * 0.6) * 2.0 - 1.0), 1.6);
		float reach = 0.12 + 0.32 * (1.0 - tongue) + 0.06 * wave;
		return vec2(1.0 - smoothstep(reach - 0.01, reach + 0.01, u.z), 0.0);
	} else if (pattern == 7) {     // camo blotches
		vec2 p = vec2(q.z + q.y * 0.6, q.x + q.y * 0.8) * 1.3 / s;
		float nz = vnoise(p) * 0.65 + vnoise(p * 2.3 + 7.0) * 0.35;
		return vec2(smoothstep(0.52, 0.54, nz), 0.0);
	} else if (pattern == 8) {     // checker band on the sides and the bonnet edge
		vec2 c = floor(vec2(q.z, q.y + q.x) * 6.0 / s);
		float chk = mod(c.x + c.y, 2.0);
		float stripe = band(abs(u.y - 0.4), 0.06);
		return vec2(chk * stripe, 0.0);
	}
	return vec2(0.0);
}

void fragment() {
	vec3 smooth_n = normalize(NORMAL);           // the lacquer is smooth: no flakes in it
	vec4 t = has_albedo_tex ? texture(albedo_tex, UV) : vec4(1.0);
	vec4 orm = texture(orm_tex, UV);
	float paint = has_albedo_tex ? smoothstep(0.08, 0.25, t.r - max(t.g, t.b)) : 1.0;
	float shade = has_albedo_tex ? clamp(t.r / 0.55, 0.0, 1.2) : 1.0;
	vec2 lv = livery(v_pos, normalize(v_nrm));
	vec3 col = mix(paint_color.rgb, paint_color2.rgb, lv.x);
	float carbon = lv.y;
	if (carbon > 0.0) {
		vec2 w = vec2(v_pos.x + v_pos.y, v_pos.z) * 90.0;
		float weave = step(0.5, fract(w.x * 0.5 + step(0.5, fract(w.y * 0.5)) * 0.5));
		col = mix(col, vec3(0.025 + 0.02 * weave), carbon);
	}
	// pearl: the colour slides towards the second colour at grazing angles
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	col = mix(col, paint_color2.rgb, fres * pearl * (1.0 - lv.x));
	ALBEDO = mix(t.rgb, col * shade, paint);
	// flakes fade out where they would be smaller than a pixel (no shimmer far away)
	vec2 fc = has_albedo_tex ? UV * flake_density : vec2(v_pos.x + v_pos.y * 0.7, v_pos.z + v_pos.y * 0.3) * flake_density * 0.7;
	float fade = 1.0 - smoothstep(0.08, 0.3, length(fwidth(fc)));
	vec2 cell = floor(fc);
	float f = hash(cell);
	vec2 tilt = vec2(hash(cell + 1.3), hash(cell + 7.1)) - 0.5;
	float flakes = paint * (1.0 - carbon) * step(0.02, paint_metallic);
	// under lacquer the paint itself has no wide white shine: the sharp glint is the lacquer's
	METALLIC = mix(orm.b, mix(paint_metallic * mix(1.0, 0.25, clearcoat_amount * step(paint_metallic, 0.95)), 0.2, carbon), paint);
	SPECULAR = mix(0.5, mix(0.5, 0.22, clearcoat_amount), paint);
	ROUGHNESS = mix(orm.g, mix(paint_roughness * (1.0 + (f - 0.5) * 0.6 * fade * flakes), 0.35, carbon), paint);
	NORMAL = normalize(NORMAL + (TANGENT * tilt.x + BINORMAL * tilt.y) * flake_strength * 0.35 * flakes * fade);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	// the lacquer's reflections
	float nv = dot(smooth_n, VIEW);
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, smooth_n), 0.0)).xyz;
	float soft = clamp((1.0 - clearcoat_gloss) * 3.0, 0.0, 1.0);
	float mirror = mix(car_fresnel(nv, 0.055), 0.75, step(0.95, paint_metallic));          // chrome finish
	vec3 env = car_env(r, v_world, soft);
	EMISSION = env * mirror * clearcoat_amount * paint * (1.0 - soft * 0.6);
	// under it, coloured metal gives back a blurred sky
	EMISSION += car_env(r, v_world, 1.0) * ALBEDO * paint_metallic * 0.38 * paint * (1.0 - carbon);
	CLEARCOAT = clearcoat_amount * paint;
	CLEARCOAT_ROUGHNESS = 1.0 - clearcoat_gloss;
}
