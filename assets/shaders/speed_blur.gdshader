shader_type canvas_item;
// Speed: the edges of the picture stretch away from where you are going. The middle, where the car and the road
// ahead are, stays sharp. Drawn only when the car is fast (scripts/ui/speed_blur.gd).
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform vec2 focus = vec2(0.5, 0.46);

float ign(vec2 p) { return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715)))); }

void fragment() {
	vec2 d = SCREEN_UV - focus;
	float edge = smoothstep(0.24, 0.72, length(d * vec2(1.0, 0.9)));
	vec2 step_ = d * edge * amount * 0.016;
	float j = ign(FRAGCOORD.xy);
	vec3 c = vec3(0.0);
	for (int i = 0; i < 6; i++) {
		c += textureLod(screen, SCREEN_UV - step_ * (float(i) + j), 0.0).rgb;
	}
	COLOR = vec4(c / 6.0, 1.0);
}
