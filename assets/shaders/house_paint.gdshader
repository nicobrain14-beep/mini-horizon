// Painted plaster walls for the whitewashed town houses (TownModels): each copy gets its own colour from the
// MultiMesh custom data (rgb = paint, a = how much of it; 0 = left white), the plaster's own shading and detail
// stay, and the bottom of the wall is darker with damp and splashed dirt, a little higher here and lower there.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal = false;
uniform float roughness : hint_range(0.0, 1.0) = 0.9;
uniform float paint_gain = 1.12;            // the plaster is a little grey: paint over it comes out this much brighter
uniform float damp_height = 0.9;            // metres of damp at the bottom of the walls
uniform float damp_strength : hint_range(0.0, 1.0) = 0.32;

varying float local_y;
varying vec4 paint;
varying vec3 world_pos;

void vertex() {
	local_y = VERTEX.y;
	paint = INSTANCE_CUSTOM;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 tex = texture(albedo_tex, UV).rgb * albedo_color.rgb;
	vec3 painted = clamp(tex * paint.rgb * paint_gain, 0.0, 1.0);
	vec3 c = mix(tex, painted, paint.a);
	// damp at the foot of the wall: uneven top edge, darker and a little brown
	float edge = damp_height * (0.75 + 0.2 * sin(world_pos.x * 1.7 + world_pos.z * 0.6) + 0.12 * sin(world_pos.z * 3.1 - world_pos.x * 0.9));
	float damp = (1.0 - smoothstep(0.0, edge, local_y)) * damp_strength;
	c = mix(c, c * vec3(0.62, 0.58, 0.52), damp);
	ALBEDO = c;
	ROUGHNESS = roughness;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
