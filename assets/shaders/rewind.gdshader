shader_type canvas_item;
// While time goes back: the picture loses colour, darkens at the edges and gets faint moving lines.
uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;

void fragment() {
	vec2 uv = SCREEN_UV;
	uv.x += sin(uv.y * 90.0 + TIME * 30.0) * 0.0009;
	vec3 c = texture(screen, uv).rgb;
	float g = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(vec3(g), c, 0.35) * vec3(0.93, 0.98, 1.08);
	c *= 0.94 + 0.06 * sin(uv.y * 700.0 - TIME * 40.0);
	c *= 1.0 - 0.55 * pow(length(uv - 0.5) * 1.3, 2.5);
	COLOR = vec4(c, 1.0);
}
