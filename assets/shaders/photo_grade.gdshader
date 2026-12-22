shader_type canvas_item;
// Photo mode's filters and dark edges.
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform int mode = 0;
uniform float vignette : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	float grain = hash(floor(FRAGCOORD.xy)) - 0.5;
	if (mode == 1) {
		c = mix(c, c * vec3(1.16, 1.02, 0.78) + vec3(0.03, 0.012, 0.0), 0.9);
	} else if (mode == 2) {
		c = mix(vec3(l), c, 0.85) * vec3(0.88, 1.0, 1.16);
	} else if (mode == 3) {
		c = vec3(smoothstep(0.02, 0.95, l)) + grain * 0.03;
	} else if (mode == 4) {                               // teal shadows, warm lights
		c = mix(c * vec3(0.82, 1.02, 1.1), c * vec3(1.12, 1.0, 0.86), smoothstep(0.15, 0.75, l));
		c = mix(c, smoothstep(vec3(0.0), vec3(1.0), c), 0.4) + grain * 0.025;
	} else if (mode == 5) {
		c = mix(vec3(l), c, 1.4);
		c = mix(c, smoothstep(vec3(0.0), vec3(1.0), c), 0.5);
	} else if (mode == 6) {
		vec3 s = vec3(l) * vec3(1.08, 0.94, 0.72);
		c = mix(c, s, 0.65) * 0.9 + vec3(0.08, 0.06, 0.04) + grain * 0.05;
	}
	vec2 q = (SCREEN_UV - 0.5) * vec2(1.0, 0.85);
	c *= 1.0 - vignette * smoothstep(0.25, 0.75, length(q)) * 0.95;
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
