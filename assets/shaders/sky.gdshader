shader_type sky;
// The sky at any hour: a gradient and the glow around the sun (colours from DayNight, which reads them from
// tables by the hour), stars and the moon at night, and real clouds (assets/textures/sky/clouds.png, cut out of
// photos by tools/world/build_clouds.py) lit by the light of the moment. The clouds turn slowly with the wind.
// Only a handful of texture reads: cheap for the small GPU of the development Mac.

uniform sampler2D clouds : filter_linear, repeat_enable;   // R opacity, G brightness, B overcast brightness
uniform vec3 zenith_color = vec3(0.1, 0.28, 0.74);
uniform vec3 horizon_color = vec3(0.66, 0.78, 0.92);
uniform vec3 ground_color = vec3(0.2, 0.2, 0.18);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color = vec3(1.0, 0.95, 0.9);
uniform float sun_glow = 0.5;                // glow around the sun (strong at sunrise and sunset)
uniform vec3 moon_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_color = vec3(0.75, 0.82, 1.0);
uniform vec3 cloud_light = vec3(1.0);
uniform vec3 cloud_dark = vec3(0.45, 0.5, 0.6);
uniform float cloud_spin = 0.0;              // turns
uniform float coverage : hint_range(0.0, 1.0) = 0.8;
uniform float overcast : hint_range(0.0, 1.0) = 0.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float flash = 0.0;                   // lightning

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float stars(vec3 d) {
	float sum = 0.0;
	for (int layer = 0; layer < 2; layer++) {
		float n = layer == 0 ? 90.0 : 170.0;
		vec3 q = d * n;
		vec3 cell = floor(q);
		float h = hash(cell + float(layer) * 17.0);
		if (h > 0.965) {
			vec3 c = cell + 0.5 + 0.35 * (vec3(hash(cell + 3.1), hash(cell + 7.7), hash(cell + 11.3)) - 0.5);
			float r = length(q - c);
			sum += smoothstep(0.32, 0.0, r) * pow((h - 0.965) / 0.035, 3.0) * (layer == 0 ? 1.6 : 0.7);
		}
	}
	return sum;
}

void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	float t = 1.0 - exp(-up * 3.4);
	vec3 col = mix(horizon_color, zenith_color, clamp(t * 1.05, 0.0, 1.0));
	float cs = max(dot(d, sun_dir), 0.0);
	float above = smoothstep(-0.12, 0.02, sun_dir.y);
	// light scattered around the sun, wider along the horizon when it is low
	float low = 1.0 - smoothstep(0.0, 0.45, sun_dir.y);
	vec2 flat_d = normalize(d.xz + 1e-5);
	vec2 flat_s = normalize(sun_dir.xz + 1e-5);
	float belt = pow(max(dot(flat_d, flat_s), 0.0), 3.0) * exp(-up * 7.0) * low;
	vec3 glow = sun_color * (pow(cs, 6.0) * 0.22 + pow(cs, 48.0) * 0.5 + pow(cs, 420.0) * 1.6 + belt * 0.6) * sun_glow * above;
	col += glow * (1.0 - overcast * 0.85);
	if (!AT_CUBEMAP_PASS && night > 0.01 && d.y > 0.0) {
		float fade = smoothstep(0.02, 0.22, d.y) * night * (1.0 - overcast);
		col += vec3(0.85, 0.92, 1.0) * stars(d) * fade * 1.3;
		// a faint band across the sky
		float band = abs(dot(d, normalize(vec3(0.55, 0.35, -0.75))));
		col += vec3(0.05, 0.055, 0.08) * exp(-band * band * 26.0) * fade * (0.6 + 0.4 * textureLod(clouds, d.xz * 0.6, 0.0).b);
	}
	float cm = dot(d, moon_dir);
	if (night > 0.01) {
		float disk = smoothstep(0.99972, 0.99980, cm);
		float seas = 0.8 + 0.35 * (textureLod(clouds, d.xy * 9.0 + 0.3, 0.0).b - 0.5);
		col += moon_color * (disk * 2.2 * seas + pow(max(cm, 0.0), 900.0) * 0.18 + pow(max(cm, 0.0), 40.0) * 0.03) * night * (1.0 - overcast * 0.9);
	}
	if (!AT_CUBEMAP_PASS) {
		col += sun_color * smoothstep(0.99990, 0.99996, cs) * 40.0 * above * (1.0 - overcast);
	}
	// clouds
	if (d.y > 0.0) {
		vec2 uv = vec2(atan(d.x, -d.z) / 6.2831853 + cloud_spin, acos(clamp(d.y, -1.0, 1.0)) / 1.5707963);
		uv.y = clamp(uv.y, 0.002, 0.995);
		vec3 c = textureLod(clouds, uv, 0.0).rgb;
		float a = smoothstep(1.0 - coverage, 1.0 - coverage * 0.35, c.r + 0.02);
		vec3 lit = mix(cloud_dark, cloud_light, c.g * c.g);
		lit += sun_color * pow(cs, 9.0) * (1.0 - a * 0.7) * 0.9 * sun_glow * above;      // edges glow against the sun
		vec3 grey = mix(cloud_dark, cloud_light, 0.18 + c.b * 0.55) * 0.92;
		a = mix(a, 1.0, overcast);
		lit = mix(lit, grey, overcast) + vec3(0.8, 0.85, 1.0) * flash * (0.4 + c.b);
		float haze = smoothstep(0.0, 0.16, d.y);                                       // far clouds sink into the haze
		col = mix(col, lit, a * mix(0.35, 1.0, haze));
		col = mix(horizon_color, col, mix(1.0, haze, 0.55 * overcast + 0.25));
	} else {
		col = mix(horizon_color, ground_color, smoothstep(0.0, 0.25, -d.y));
	}
	COLOR = max(col, vec3(0.0));
}
