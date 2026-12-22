shader_type spatial;
// The stage's LED screens: a show drawn by the shader (sun over the mountains, tunnel of rings, sound bars) that
// changes every few bars of music, with the LED dots visible from close up.
global uniform float night_glow;
uniform float bpm = 124.0;
uniform float brightness = 1.5;

float h1(float x) { return fract(sin(x * 127.1) * 43758.5453); }

vec3 party(float t) {
	t = fract(t) * 5.0;
	vec3 c[5] = vec3[5](vec3(1.0, 0.1, 0.014), vec3(0.89, 0.043, 0.22), vec3(1.0, 0.51, 0.027), vec3(0.01, 0.46, 0.43), vec3(0.115, 0.043, 0.67));
	int i = int(t);
	return mix(c[i], c[(i + 1) % 5], smoothstep(0.0, 1.0, fract(t)));
}

void fragment() {
	vec2 uv = vec2(UV.x, 1.0 - UV.y);
	float beat = TIME * bpm / 60.0;
	float hit = exp(-fract(beat) * 4.0);
	int scene = int(mod(floor(beat / 32.0), 3.0));
	vec2 p = vec2((uv.x - 0.5) * 2.1, uv.y - 0.5);
	p.y = -p.y;
	vec3 c = vec3(0.0);
	if (scene == 0) {
		c = mix(vec3(0.25, 0.02, 0.2), vec3(0.02, 0.01, 0.08), smoothstep(-0.2, 0.5, p.y));
		float r = length(p - vec2(0.0, 0.02));
		float R = 0.3 + 0.015 * hit;
		float stripes = step(0.35 * smoothstep(0.1, -0.3, p.y), fract(p.y * 14.0 + TIME * 0.4));
		c = mix(c, mix(vec3(1.0, 0.05, 0.25), vec3(1.0, 0.6, 0.05), smoothstep(-0.3, 0.3, p.y)) * 1.5, (1.0 - smoothstep(R - 0.01, R, r)) * max(stripes, step(0.08, p.y)));
		float ridge = -0.17 + 0.09 * sin(p.x * 4.0 + TIME * 0.25) + 0.05 * sin(p.x * 9.0 + TIME * 0.4);
		c = mix(c, vec3(0.03, 0.01, 0.07), step(p.y, ridge));
		c += vec3(0.02, 0.6, 0.6) * smoothstep(0.012, 0.0, abs(p.y - ridge)) * (0.6 + hit);
	} else if (scene == 1) {
		float r = length(p);
		float a = atan(p.y, p.x);
		float ring = fract(1.0 / max(r, 0.05) * 0.35 + TIME * 0.7);
		c = party(ring + a / 6.28318 * 2.0 + beat * 0.03) * smoothstep(0.35, 0.5, ring) * smoothstep(0.02, 0.35, r) * (0.7 + 0.8 * hit);
	} else {
		float n = 28.0;
		float i = floor(uv.x * n);
		float level = 0.18 + 0.7 * pow(abs(sin(beat * 1.57 * (0.5 + h1(i)) + h1(i + 9.0) * 6.0)), 2.0) * (0.6 + 0.4 * hit);
		float bar = step(fract(uv.x * n), 0.78) * step(uv.y, level) * step(0.18, fract(uv.y * 26.0));
		c = party(uv.y * 0.55 + i / n * 0.5) * bar * 1.4;
		c += vec3(1.0, 0.4, 0.1) * hit * 0.08;
	}
	// LED dots from close up
	vec2 px = UV * vec2(220.0, 110.0);
	float dots = smoothstep(0.55, 0.25, length(fract(px) - 0.5));
	float blur = clamp(length(fwidth(px)) * 1.2, 0.0, 1.0);
	c *= mix(dots * 1.8, 1.0, blur);
	ALBEDO = vec3(0.01);
	ROUGHNESS = 0.35;
	EMISSION = c * brightness * mix(1.3, 1.0, night_glow);
}
