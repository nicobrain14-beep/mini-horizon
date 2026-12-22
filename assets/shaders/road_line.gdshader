shader_type spatial;
// The arrows on the road (scripts/world/road_line.gd). COLOR.r: the speed wanted there (x 128 m/s), COLOR.g: 0 near .. 1 far;
// UV.y: metres along the line.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform float car_speed = 0.0;
uniform vec3 car_position;
uniform bool racing = false;
uniform bool only_braking = false;
uniform vec4 plain_color : source_color = vec4(0.7, 0.35, 1.0, 1.0);
uniform vec4 go_color : source_color = vec4(0.12, 0.62, 1.0, 1.0);
uniform vec4 ease_color : source_color = vec4(1.0, 0.78, 0.1, 1.0);
uniform vec4 brake_color : source_color = vec4(1.0, 0.13, 0.08, 1.0);
uniform float brightness = 1.5;
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 v = VIEW_MATRIX * vec4(wp, 1.0);
	v.xyz *= 0.9985;                              // a hair towards the camera: never under the asphalt
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float period = 3.0;
	float y = fract((UV.y + x * 0.62) / period);        // chevrons pointing ahead
	float edge = fwidth(UV.y) / period + 0.02;
	float arrow = smoothstep(0.0, edge, y) * (1.0 - smoothstep(0.42, 0.42 + edge, y));
	arrow *= 1.0 - smoothstep(0.86, 1.0, x);
	arrow = mix(arrow, 0.42, smoothstep(0.35, 0.9, fwidth(UV.y) / period));     // far away they melt into a strip
	vec4 c = plain_color;
	float over = 0.0;
	if (racing) {
		float want = COLOR.r * 128.0;
		over = car_speed / max(want, 1.0);
		c = mix(go_color, ease_color, smoothstep(0.93, 1.02, over));
		c = mix(c, brake_color, smoothstep(1.03, 1.12, over));
	}
	float a = arrow * (1.0 - smoothstep(0.72, 1.0, COLOR.g)) * smoothstep(3.5, 9.0, distance(wp.xz, car_position.xz));
	a *= racing ? 0.85 : 0.6;
	if (only_braking) {
		a *= smoothstep(0.95, 1.03, over);
	}
	ALBEDO = c.rgb * brightness;
	ALPHA = a;
}
