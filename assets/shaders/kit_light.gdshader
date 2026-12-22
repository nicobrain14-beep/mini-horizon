shader_type spatial;
// Bulbs, neon letters and light strips. COLOR.a = blink group: 0 is always on, the others take turns.
global uniform float night_glow;
uniform float by_day = 0.55;
uniform float by_night = 3.2;
uniform float chase_speed = 2.2;

void fragment() {
	float g = COLOR.a;
	float wave = 0.5 + 0.5 * sin(TIME * chase_speed * 3.14159 - g * 6.28318);
	float blink = g < 0.01 ? 1.0 : mix(0.45, 1.25, smoothstep(0.25, 0.75, wave));
	ALBEDO = COLOR.rgb * 0.6;
	EMISSION = COLOR.rgb * mix(by_day, by_night, night_glow) * blink;
	ROUGHNESS = 0.4;
}
