shader_type canvas_item;
// The minimap's map: a round window on the map texture, centred on the player and turned so that
// the way the player faces points up. Soft edge.

uniform sampler2D map_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 center_uv = vec2(0.5);         // the player on the map texture (0..1)
uniform float radius_uv = 0.04;             // how much of the map fits from the centre to the rim
uniform float heading = 0.0;                // radians, clockwise from north
uniform vec4 outside_color : source_color = vec4(0.11, 0.25, 0.376, 1.0);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float c = cos(heading);
	float s = sin(heading);
	vec2 q = vec2(p.x * c - p.y * s, p.x * s + p.y * c);
	vec2 uv = center_uv + q * radius_uv;
	bool out_of_map = uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0;
	vec3 col = out_of_map ? outside_color.rgb : texture(map_tex, uv).rgb;
	COLOR = vec4(col, smoothstep(1.0, 0.975, d));
}
