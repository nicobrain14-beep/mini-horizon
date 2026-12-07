shader_type spatial;
render_mode cull_disabled;
// Glass for the window openings that are holes in a building's walls (tools/buildings/find_windows.py;
// scripts/world/town_models.gd draws all the panes of a chunk as one mesh). Each pane: UV 0..1 across it,
// UV2 = its size in metres, COLOR = its tint (dark glass, some with a curtain behind). A painted wooden frame
// with a middle bar on wide windows and a transom on tall ones; the glass mirrors the sky softly (not so much
// that it turns white seen at a slant).

uniform vec3 frame_color : source_color = vec3(0.84, 0.82, 0.77);
uniform float frame_width = 0.07;          // metres
uniform float bar_width = 0.055;
uniform float split_width = 0.75;          // wider than this: a middle bar
uniform float transom_height = 1.1;        // taller than this: a bar across, at 2/3 of the height
uniform float glass_roughness = 0.28;     // a mirror (0) turns white at a slant: the sky near the horizon
uniform float glass_specular = 0.5;

varying vec2 size;

void vertex() {
	size = UV2;
}

float band(float x, float centre, float half_width) {
	float aa = fwidth(x) + 1e-4;
	return smoothstep(centre - half_width - aa, centre - half_width, x) - smoothstep(centre + half_width, centre + half_width + aa, x);
}

void fragment() {
	vec2 m = UV * size;                    // metres from the bottom left corner
	vec2 aa = fwidth(m) + 1e-4;
	vec2 inner = smoothstep(vec2(frame_width), vec2(frame_width) + aa, m) * smoothstep(vec2(frame_width), vec2(frame_width) + aa, size - m);
	float frame = 1.0 - inner.x * inner.y;
	if (size.x > split_width) {
		frame = max(frame, band(m.x, size.x * 0.5, bar_width * 0.5));
	}
	if (size.y > transom_height) {
		frame = max(frame, band(m.y, size.y * 0.66, bar_width * 0.5));
	}
	ALBEDO = mix(COLOR.rgb, frame_color, frame);
	ROUGHNESS = mix(glass_roughness, 0.7, frame);
	SPECULAR = mix(glass_specular, 0.4, frame);
	METALLIC = 0.0;
}
