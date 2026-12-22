// Plants up close (trees, palms, cacti, magueys, bushes): the model's own textures with alpha cut-out leaves,
// wind that bends the crown (more at the top, each plant out of step with its neighbours) plus a small leaf
// flutter, and a dithered cross-fade into the far impostor around the plant's `near_dist`.
// Used by scripts/world/vegetation.gd (one material per model surface, copied from the imported model).
shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

global uniform vec3 veg_camera;     // the camera, set by vegetation.gd (shadow passes too, so shadows fade with the plant)
global uniform vec4 veg_wind;       // direction x, z, strength, speed

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_albedo_tex = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal_tex = false;
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.0;     // 0 = solid (trunks)
uniform vec4 tint = vec4(1.0, 1.0, 1.0, 0.0);             // rgb and amount, of the plant's own brightness
uniform float wind_amount = 0.5;                          // how much this kind of plant moves
uniform float plant_height = 10.0;
uniform float near_dist = 100.0;
uniform float crossfade = 8.0;
uniform float saturation = 0.76;                          // photo textures lit by a strong sun look neon at full colour
uniform float backlight = 0.3;                           // light through the leaves

uniform bool round_crown = false;                        // our own trees: cards that take the normals of the crown's ball
uniform vec3 crown = vec3(6.0, 3.0, 4.0);                 // its middle's height, half height and half width, in metres

varying float v_fade;
varying float v_shade;

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int m[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[y * 4 + x]) + 0.5) / 16.0;
}

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float scale = length(MODEL_MATRIX[1].xyz);
	float h = clamp((VERTEX.y - root.y) / max(plant_height * scale, 0.5), 0.0, 1.0);
	v_shade = 1.0;
	if (round_crown) {                                    // shaded inside, brighter towards the outside and the top
		vec3 q = (VERTEX - root) / max(scale, 0.01) - vec3(0.0, crown.x, 0.0);
		v_shade = mix(0.42, 1.0, smoothstep(0.35, 1.05, length(q / crown.zyz) + q.y / crown.y * 0.18));
	}
	float t = TIME * veg_wind.w;
	float phase = dot(root.xz, vec2(0.071, 0.113));
	float gust = sin(t * 0.37 + root.x * 0.004) * 0.5 + 0.5;
	float sway = (sin(t * 1.3 + phase) * 0.55 + sin(t * 2.9 + phase * 1.7) * 0.2 + 0.35 + gust * 0.4);
	vec2 dir = normalize(veg_wind.xy + vec2(1e-4));
	float bend = h * h * wind_amount * veg_wind.z * 0.32 * scale;
	VERTEX.xz += dir * sway * bend;
	VERTEX.y -= abs(sway) * bend * 0.15;
	float flutter = sin(t * 9.0 + dot(VERTEX, vec3(2.3, 1.7, 3.1))) * 0.03 * h * wind_amount * veg_wind.z;
	VERTEX += NORMAL * flutter;
	float d = distance(root, veg_camera);
	v_fade = smoothstep(near_dist - crossfade * 0.5, near_dist + crossfade * 0.5, d);
}

void fragment() {
	if (v_fade > 0.001 && bayer4(FRAGCOORD.xy) < v_fade) {
		discard;     // the impostor draws exactly the pixels this one leaves
	}
	vec4 c = albedo_color;
	if (has_albedo_tex) {
		c *= texture(albedo_tex, UV);
		c.a *= 1.0 + max(textureQueryLod(albedo_tex, UV).x, 0.0) * 0.28;      // smaller mipmaps lose leaves: give them back
	}
	if (alpha_cut > 0.0 && c.a < alpha_cut) {
		discard;
	}
	float lum = dot(c.rgb, vec3(0.3, 0.59, 0.11)) * 2.0;
	ALBEDO = mix(c.rgb, lum * tint.rgb, tint.a);
	ALBEDO = max(mix(vec3(dot(ALBEDO, vec3(0.3, 0.59, 0.11))), ALBEDO, saturation), vec3(0.0));
	ROUGHNESS = roughness;
	SPECULAR = 0.25;
	if (round_crown && alpha_cut > 0.0) {
		if (!FRONT_FACING) {
			NORMAL = -NORMAL;                              // both faces of a card are the outside of the crown
		}
		ALBEDO *= v_shade;
	}
	if (has_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	if (alpha_cut > 0.0) {
		BACKLIGHT = ALBEDO * backlight;
	}
}
