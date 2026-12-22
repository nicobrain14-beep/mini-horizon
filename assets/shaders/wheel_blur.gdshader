shader_type spatial;
// The blur of a fast wheel (scripts/vehicle/car_detail.gd): a disc over the rim with the soft rings that turning
// spokes leave, a brighter lip and a dark middle ring where the gaps are. Fades in with the speed.
render_mode cull_disabled, depth_draw_never, shadows_disabled, specular_schlick_ggx;

instance uniform float blur = 0.0;

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	if (r > 1.0) {
		discard;
	}
	float gaps = smoothstep(0.24, 0.42, r) * smoothstep(0.94, 0.72, r);
	float rings = 0.5 + 0.5 * sin(r * 46.0);
	float lip = smoothstep(0.86, 0.92, r) * smoothstep(1.0, 0.95, r);
	vec3 metal = vec3(0.34, 0.35, 0.37);
	ALBEDO = mix(metal, vec3(0.05), gaps * (0.62 + 0.14 * rings)) + lip * 0.15;
	METALLIC = 0.6;
	ROUGHNESS = 0.42;
	ALPHA = blur * mix(0.55, 0.82, gaps) * smoothstep(1.0, 0.93, r) * smoothstep(0.08, 0.2, r);
}
