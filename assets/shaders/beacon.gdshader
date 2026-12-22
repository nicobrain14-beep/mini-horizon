shader_type spatial;
// Glowing see-through light for race markers: the column of light over an event's start (seen from far
// away), the ring on the ground and the curtain of a checkpoint gate. Added light, no shadows, no fog.
// The glow fades towards the top (UV.y = 1 at the bottom of a cylinder) and at the silhouette edges.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.2, 0.5, 1.0, 1.0);
uniform float strength = 1.0;
uniform float height_fade = 1.6;        // power of the fade towards the top
uniform float edge_fade = 1.2;          // power of the fade at the silhouette
uniform float pulse = 0.0;              // 0 = steady; > 0 pulses (cycles per second)
uniform float near_fade = 0.0;         // > 0: gone within a third of this many metres of the camera
uniform float bands = 0.0;              // > 0: light bands that rise (count along the height)

void fragment() {
	float h = pow(clamp(UV.y, 0.0, 1.0), height_fade);
	float edge = pow(abs(dot(NORMAL, VIEW)), edge_fade);
	float p = pulse > 0.0 ? 0.75 + 0.25 * sin(TIME * pulse * 6.2831) : 1.0;
	float b = bands > 0.0 ? 0.7 + 0.3 * smoothstep(0.3, 0.9, sin((UV.y * bands + TIME * 0.6) * 6.2831)) : 1.0;
	float near = near_fade > 0.0 ? smoothstep(near_fade * 0.33, near_fade, length(VERTEX.xz)) : 1.0;
	ALBEDO = color.rgb * strength * h * edge * p * b * near;
	ALPHA = 1.0;
}
