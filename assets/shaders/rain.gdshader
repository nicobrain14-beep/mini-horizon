shader_type spatial;
// One raindrop: a thin streak that turns around its own length to face the camera, brighter at night in the
// lamps' light, soft at both ends.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

global uniform float night_glow;
uniform vec3 tint : source_color = vec3(0.72, 0.78, 0.88);
uniform float opacity = 0.34;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 along = normalize(MODEL_MATRIX[1].xyz);
	vec3 side = normalize(cross(along, CAMERA_POSITION_WORLD - centre));
	vec3 w = centre + side * VERTEX.x + along * VERTEX.y;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
}

void fragment() {
	ALBEDO = tint * mix(1.0, 0.5, night_glow);
	float across = 1.0 - abs(UV.x - 0.5) * 2.0;
	float ends = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.6, UV.y);
	ALPHA = opacity * across * ends;
}
