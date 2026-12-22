shader_type spatial;
// A beam of light in the air: a cone that adds light, soft at its edges and fading along its length (UV.y).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
global uniform float night_glow;
instance uniform vec3 beam_color : source_color = vec3(1.0, 0.4, 0.2);
uniform float strength = 0.2;

void fragment() {
	float edge = pow(abs(dot(NORMAL, VIEW)), 1.6);
	float along = pow(clamp(UV.y * 2.0, 0.0, 1.0), 2.2);         // the side of a CylinderMesh uses UV.y 0..0.5
	ALBEDO = beam_color * edge * along * strength * smoothstep(0.35, 0.8, night_glow);
}
