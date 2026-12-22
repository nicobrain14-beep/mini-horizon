shader_type spatial;
// The land outside the built area, only for the horizon: the satellite map over a coarse height mesh, with woods and
// meadows by a noise and bare rock with strata where it is steep (the map alone looked like flat paper in the distance).
render_mode cull_disabled;
uniform sampler2D map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 tint : source_color = vec3(0.86, 0.95, 0.76);
uniform vec3 woods : source_color = vec3(0.2, 0.27, 0.13);
uniform vec3 rock : source_color = vec3(0.6, 0.52, 0.43);
global uniform float wetness;
varying vec3 v_world;
varying vec3 v_normal;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 c = texture(map, UV).rgb * tint;
	float broad = noise(v_world.xz * 0.006) * 0.6 + noise(v_world.xz * 0.021) * 0.4;
	float fine = noise(v_world.xz * 0.09) * 0.55 + noise(v_world.xz * 0.23) * 0.45;
	fine = mix(fine, 0.5, clamp(fwidth(v_world.x) * 0.12, 0.0, 1.0));
	float trees = smoothstep(0.42, 0.58, broad * 0.75 + fine * 0.35 - 0.02) * smoothstep(2.0, 14.0, v_world.y) * (1.0 - smoothstep(520.0, 760.0, v_world.y));
	c = mix(c, woods * (0.55 + 0.9 * fine), trees * 0.8);
	float strata = noise(vec2(v_world.y * 0.055 + broad * 2.0, broad * 3.0)) * 0.6 + noise(vec2(v_world.y * 0.19, v_world.x * 0.004)) * 0.4;
	float gully = noise(vec2((v_world.x + v_world.z) * 0.03, v_world.y * 0.004));
	float steep = 1.0 - smoothstep(0.62, 0.8, normalize(v_normal).y + (fine - 0.5) * 0.25);
	c = mix(c, rock * (0.5 + 0.4 * strata) * (0.7 + 0.4 * gully), steep * (0.45 + 0.4 * gully));      // half grown over: from far away bare strata looked like white stripes
	c = mix(c, vec3(0.66, 0.58, 0.44), (1.0 - smoothstep(2.0, 6.0, v_world.y)) * (1.0 - steep));     // beaches
	ALBEDO = c * (0.82 + 0.3 * fine) * (1.0 - 0.2 * wetness);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
