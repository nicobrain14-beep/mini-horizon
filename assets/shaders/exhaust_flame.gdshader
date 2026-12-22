shader_type spatial;
// The flash of a backfire: blue at the pipe, orange at the tip.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
instance uniform float power = 1.0;
void fragment() {
	float up = 1.0 - UV.y;
	float w = (1.0 - pow(up, 0.7)) * 0.9 + 0.08;
	float body = smoothstep(w, w * 0.25, abs(UV.x - 0.5) * 2.0);
	vec3 c = mix(vec3(0.5, 0.75, 2.6), vec3(3.4, 1.35, 0.3), smoothstep(0.05, 0.4, up));
	ALBEDO = c * body * smoothstep(1.0, 0.55, up) * power * 1.6;
}
