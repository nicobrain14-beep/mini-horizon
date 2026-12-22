shader_type spatial;
// The glare of a lamp at night: a quad that always faces the camera and adds light. Street lamps, car lights and
// festival bulbs share it (MultiMesh, so hundreds cost one draw call).
//   COLOR = the light's colour; INSTANCE_CUSTOM = facing x and z (0, 0: seen from every side), size, strength.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float night_glow;
uniform float always = 0.0;              // 1: it shines by day too (brake lights)
uniform float min_pixels = 0.0022;       // far lamps never shrink below this share of the distance: a city's lights

varying vec3 tint;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - centre;
	float dist = length(to_cam);
	vec2 face = INSTANCE_CUSTOM.xy;
	float seen = 1.0;
	if (dot(face, face) > 0.01) {
		seen = smoothstep(-0.05, 0.75, dot(normalize(to_cam.xz + 1e-4), normalize(face)));
	}
	float size = max(INSTANCE_CUSTOM.z, dist * min_pixels);
	centre += to_cam / max(dist, 0.01) * min(0.35, dist * 0.2);      // in front of the lamp's own glass
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(centre + (right * VERTEX.x + up * VERTEX.y) * size, 1.0);
	tint = COLOR.rgb * INSTANCE_CUSTOM.w * seen * mix(night_glow, 1.0, always);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float core = exp(-r * r * 26.0);
	float halo = pow(max(1.0 - r, 0.0), 3.0) * 0.28;
	ALBEDO = tint * (core * 1.6 + halo);
}
