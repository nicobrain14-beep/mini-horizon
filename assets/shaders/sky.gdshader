shader_type sky;
// The sky at any hour: a gradient and the glow around the sun (colours from DayNight, which reads them from
// tables by the hour), stars and the moon at night, and volumetric clouds rendered offline
// (tools/world/render_clouds.py): their maps keep the light that gets to every point from above and from the four
// sides, so they are lit here from wherever the sun is. The clouds turn slowly with the wind. On rainy days a grey
// deck closes in (clouds.png, cut out of photos by tools/world/build_clouds.py).
// Only a handful of texture reads: cheap for the small GPU of the development Mac.

uniform sampler2D clouds : filter_linear, repeat_enable;   // B: brightness of the grey deck
uniform sampler2D clouds_a : filter_linear, repeat_enable;   // light from above, from the sky (square roots), haze, A opacity
uniform sampler2D clouds_b : filter_linear, repeat_enable;   // light from +X, -X, +Z, -Z (square roots)
uniform vec3 zenith_color = vec3(0.1, 0.28, 0.74);
uniform vec3 horizon_color = vec3(0.66, 0.78, 0.92);
uniform vec3 horizon_away = vec3(0.5, 0.65, 0.9);         // opposite the sun: bluer
uniform vec3 ground_color = vec3(0.2, 0.2, 0.18);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color = vec3(1.0, 0.95, 0.9);
uniform float sun_glow = 0.5;                // glow around the sun (strong at sunrise and sunset)
uniform vec3 moon_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_color = vec3(0.75, 0.82, 1.0);
uniform vec3 light_dir = vec3(0.0, 1.0, 0.0);              // what lights the clouds: the sun, then the moon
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
	vec2 flat_d = normalize(d.xz + 1e-5);
	vec2 flat_s = normalize(sun_dir.xz + 1e-5);
	vec3 horizon = mix(horizon_away, horizon_color, smoothstep(-0.7, 0.75, dot(flat_d, flat_s)));
	vec3 col = mix(horizon, zenith_color, clamp(t * 1.05, 0.0, 1.0));
	float cs = max(dot(d, sun_dir), 0.0);
	float above = smoothstep(-0.12, 0.02, sun_dir.y);
	// light scattered around the sun, wider along the horizon when it is low
	float low = 1.0 - smoothstep(0.0, 0.45, sun_dir.y);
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
		float turn = cloud_spin * 6.2831853;
		float e = asin(clamp(d.y, 0.0, 1.0)) / 1.5707963;
		vec2 uv = vec2(atan(d.x, -d.z) / 6.2831853 + cloud_spin, clamp(pow(1.0 - e, 1.7), 0.002, 0.997));
		if (overcast < 0.99) {
			vec4 a = textureLod(clouds_a, uv, 0.0);
			vec4 b = textureLod(clouds_b, uv, 0.0);
			// the light's direction as the turned cloud map sees it
			vec3 l = vec3(light_dir.x * cos(turn) - light_dir.z * sin(turn), light_dir.y, light_dir.z * cos(turn) + light_dir.x * sin(turn));
			vec4 w = max(vec4(l.x, -l.x, l.z, -l.z), vec4(0.0));
			float light = a.r * a.r * max(l.y, 0.0) * max(l.y, 0.0) + dot(b * b, w * w);
			float cl = max(dot(d, light_dir), 0.0);
			float phase = 0.78 + 0.45 * pow(cl, 3.0) + 1.7 * pow(cl, 9.0) * (1.0 - a.a * 0.75);      // edges glow against the sun
			vec3 lit = cloud_light * light * phase * 1.45 + cloud_dark * a.g * a.g;
			float far = 1.0 - exp(-a.b * 2.4);                                                    // far clouds sink into the haze
			lit = mix(lit, horizon + sun_color * belt * 0.4 * sun_glow * above, far * 0.72);
			col = mix(col, lit, smoothstep(1.0 - coverage, 1.0, a.a + (1.0 - coverage) * a.a) * (1.0 - overcast));
		}
		if (overcast > 0.01) {
			float deck = textureLod(clouds, vec2(uv.x, clamp(1.0 - e, 0.002, 0.995)), 0.0).b;
			vec3 grey = mix(cloud_dark, cloud_light, 0.18 + deck * 0.55) * 0.92;
			col = mix(col, grey + vec3(0.8, 0.85, 1.0) * flash * (0.4 + deck), overcast);
			col = mix(horizon_color, col, mix(1.0, smoothstep(0.0, 0.16, d.y), 0.8 * overcast));
		}
	} else {
		// under the horizon: the haze first (distant land takes its colour from here), then the ground
		col = mix(horizon, ground_color, smoothstep(0.3, 0.85, -d.y));
	}
	COLOR = max(col, vec3(0.0));
}
