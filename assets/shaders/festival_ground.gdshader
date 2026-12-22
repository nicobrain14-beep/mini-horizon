shader_type spatial;
// The festival's asphalt: the avenue and the round plaza, with the sun emblem and coloured rings painted on it
// (worn by tyres). World space; `centre` is the middle of the plaza.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;
uniform float scale = 0.22;
uniform vec3 centre;
uniform float radius = 23.0;
global uniform float wetness;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 party(int i) {
	vec3 c[5] = vec3[5](vec3(1.0, 0.1, 0.014), vec3(0.89, 0.043, 0.22), vec3(1.0, 0.51, 0.027), vec3(0.01, 0.46, 0.43), vec3(0.115, 0.043, 0.67));
	return c[i % 5];
}

void fragment() {
	vec2 uv = wp.xz * scale;
	vec3 a = texture(albedo_tex, uv).rgb * 0.9;
	vec3 orm = texture(orm_tex, uv).rgb;
	float wear = texture(grime, wp.xz * 0.05).r * 0.6 + texture(grime, wp.zx * 0.31).r * 0.4;
	vec2 p = wp.xz - centre.xz;
	float r = length(p);
	float aa = fwidth(r) + 0.002;
	float paint = 0.0;
	vec3 col = vec3(0.8);
	float ang = atan(p.y, p.x) / 6.28318 + 0.5;
	// outer ring in five colours, a thin white one inside
	float ring = smoothstep(radius - 1.9 - aa, radius - 1.9, r) * (1.0 - smoothstep(radius - 1.0, radius - 1.0 + aa, r));
	if (ring > 0.0) { paint = ring; col = party(int(floor(ang * 20.0))); }
	float thin = smoothstep(radius - 2.6 - aa, radius - 2.6, r) * (1.0 - smoothstep(radius - 2.42, radius - 2.42 + aa, r));
	if (thin > 0.0) { paint = max(paint, thin); col = vec3(0.8); }
	// the sun: seen the right way up when arriving from the arch (from the west, looking east = +x up)
	vec2 q = vec2(p.y, p.x + 2.5);
	float sr = length(q);
	float R = 6.5;
	if (q.y > 0.0) {
		float band = q.y / R * 5.0;
		float gap = smoothstep(0.0, 0.03, fract(band) - 0.0) * (1.0 - smoothstep(0.80, 0.83, fract(band)));
		float disc = (1.0 - smoothstep(R - aa, R, sr)) * gap;
		if (disc > 0.0) { paint = max(paint, disc); col = mix(vec3(0.89, 0.043, 0.22), vec3(1.0, 0.55, 0.03), clamp(q.y / R, 0.0, 1.0)); }
		float t = atan(q.y, q.x) / 3.14159 * 9.0;
		float ray = 1.0 - smoothstep(0.0, 0.06, abs(fract(t) - 0.5) - 0.24 * (1.0 - (sr - R * 1.12) / (R * 0.4)));
		float inr = smoothstep(R * 1.12 - aa, R * 1.12, sr) * (1.0 - smoothstep(R * 1.5, R * 1.5 + aa, sr));
		if (ray * inr > 0.0) { paint = max(paint, ray * inr); col = vec3(1.0, 0.3, 0.02); }
	}
	paint *= smoothstep(0.3, 0.46, wear);
	ALBEDO = mix(a, col * 0.72, paint * 0.9) * mix(1.0, 0.55, wetness);
	AO = orm.r;
	ROUGHNESS = mix(mix(orm.g, 0.6, paint), 0.14, wetness * 0.9);
	NORMAL_MAP = mix(texture(normal_tex, uv).rgb, vec3(0.5, 0.5, 1.0), max(paint * 0.5, wetness * 0.5));
}
