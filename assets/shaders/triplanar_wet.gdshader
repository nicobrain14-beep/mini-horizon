shader_type spatial;
// Concrete mapped in world space (sidewalks, bridges), that gets dark and shiny in the rain.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float scale = 0.3;
global uniform float wetness;

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 a = abs(normalize(wn));
	// the face it looks at (concrete has straight edges: no blend needed, a third of the texture reads)
	vec2 uv = a.y >= a.x && a.y >= a.z ? wp.xz : (a.x > a.z ? wp.zy : wp.xy);
	uv *= scale;
	vec3 t = a.y >= a.x && a.y >= a.z ? vec3(1.0, 0.0, 0.0) : (a.x > a.z ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0));
	vec3 n = texture(normal_tex, uv).rgb * 2.0 - 1.0;
	n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.0));
	vec3 wnn = normalize(wn);
	vec3 tt = normalize(t - wnn * dot(wnn, t));
	vec3 bb = cross(wnn, tt);
	float wet = wetness * smoothstep(0.3, 0.9, wnn.y);
	NORMAL = normalize((VIEW_MATRIX * vec4(wnn * n.z + (tt * n.x - bb * n.y) * mix(0.9, 0.4, wet), 0.0)).xyz);
	vec3 orm = texture(orm_tex, uv).rgb;
	ALBEDO = texture(albedo_tex, uv).rgb * tint * mix(1.0, 0.55, wet);
	AO = orm.r;
	ROUGHNESS = mix(orm.g, 0.2 + orm.g * 0.25, wet);
	METALLIC = 0.0;
}
