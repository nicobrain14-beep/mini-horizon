// What a car's lacquer and glass reflect: the sky of the moment (the same gradient, sun glow and clouds as
// sky.gdshader, from globals set by DayNight), the ground under it and the line of trees and houses beside the road,
// which slides over the body as the car moves. No extra render pass: a few texture reads per pixel.
global uniform vec4 env_zenith;
global uniform vec4 env_horizon;            // a: overcast
global uniform vec4 env_sun;                // colour, a: glow
global uniform vec4 env_sun_dir;            // a: 1 while the sun is up
global uniform vec4 env_cloud;              // lit clouds, a: spin
global uniform vec4 env_ground;             // light coming back from the ground, a: night
uniform sampler2D env_clouds : filter_linear_mipmap, repeat_enable;

float env_hash(float n) { return fract(sin(n * 91.345) * 47453.5453); }

float env_noise(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(env_hash(i), env_hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

// r: reflected ray, wp: where on the car (both world space); soft: 0 mirror .. 1 blurred
vec3 car_env(vec3 r, vec3 wp, float soft) {
	float up = max(r.y, 0.0);
	vec3 col = mix(env_horizon.rgb, env_zenith.rgb, clamp((1.0 - exp(-up * 3.4)) * 1.05, 0.0, 1.0));
	float cs = max(dot(r, env_sun_dir.xyz), 0.0);
	float clear = 1.0 - env_horizon.a;
	col += env_sun.rgb * (pow(cs, 6.0) * 0.22 + (pow(cs, 48.0) * 0.5 + pow(cs, 420.0) * 1.6) * (1.0 - soft)) * env_sun.a * env_sun_dir.a * clear;
	vec2 uv = vec2(atan(r.x, -r.z) / 6.2831853 + env_cloud.a, pow(1.0 - asin(clamp(up, 0.0, 1.0)) / 1.5707963, 1.7));
	vec2 c = textureLod(env_clouds, uv, soft * 3.0).rg;                 // a small blurred map: soft shapes on the lacquer
	col = mix(col, env_cloud.rgb * (0.35 + 0.75 * c.g), c.r * 0.9 * (0.35 + 0.65 * smoothstep(0.0, 0.16, up)) * mix(1.0, 0.4, env_horizon.a));
	// trees and walls 12 m to the side: what the ray hits there, by where it is in the world
	vec2 h = r.xz;
	float hl = max(length(h), 0.05);
	vec3 p = wp + r * (12.0 / hl);
	float along = p.x * 0.8 + p.z * 0.9;
	float top = 1.4 + 3.4 * env_noise(along * 0.09) + 1.1 * env_noise(along * 0.31) + 0.3 * env_noise(along * 1.1);
	float rise = r.y / hl * 12.0;
	float e = 0.9 + soft * 2.5;
	float wall = 1.0 - smoothstep(top - e, top + e, rise);
	vec3 side = env_ground.rgb * mix(vec3(0.42, 0.5, 0.3), vec3(0.85, 0.74, 0.58), smoothstep(0.45, 0.75, env_noise(along * 0.05 + 3.0))) * (0.7 + 0.3 * env_noise(along * 0.5));
	side = mix(side, env_horizon.rgb * 0.8, 0.25 * smoothstep(0.0, 5.0, rise));         // haze towards the tops
	col = mix(col, side, wall * 0.75);
	// the road: darker towards the car's own shade
	float down = smoothstep(0.02, -0.05 - soft * 0.2, r.y);
	col = mix(col, env_ground.rgb * mix(0.5, 0.16, smoothstep(0.0, -0.8, r.y)), down);
	return col;
}

// How much a lacquered or glass surface reflects at this angle (n1 = 1.0, f0 = 0.04..0.08).
float car_fresnel(float nv, float f0) {
	return f0 + (1.0 - f0) * pow(1.0 - clamp(nv, 0.0, 1.0), 5.0);
}
