shader_type spatial;
// Mexican town houses on a MultiMesh of unit boxes. Per house (INSTANCE_CUSTOM): rgb = wall colour,
// a = floors / 4. The box is scaled to the house: local X = depth (front and back walls face +-X),
// local Z = width along the street, Y = height. On the front and back walls: a darker skirting band
// (guardapolvo), windows with frames and iron bars, a wooden door on the ground floor, a parapet band at
// the top, damp near the ground and streaks under the windows. Party walls are plain; the roof is flat
// (grey concrete or red waterproofing). Wall detail comes from a real plaster texture in world space.

uniform sampler2D plaster : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float floor_height = 3.1;
uniform float parapet = 0.6;
uniform float module_width = 3.3;
uniform vec3 glass : source_color = vec3(0.05, 0.07, 0.09);
uniform vec3 iron : source_color = vec3(0.08, 0.08, 0.08);
uniform vec3 wood : source_color = vec3(0.32, 0.2, 0.12);

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 box_size;
varying vec3 world_pos;
varying vec4 custom;
varying float house_id;

float hash(float n) { return fract(sin(n * 12.9898) * 43758.5453); }
float box(vec2 p, vec2 lo, vec2 hi) {
	vec2 aa = fwidth(p) + 1e-4;
	vec2 s = smoothstep(lo - aa, lo, p) * (1.0 - smoothstep(hi, hi + aa, p));
	return s.x * s.y;
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	box_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	custom = INSTANCE_CUSTOM;
	house_id = float(INSTANCE_ID);
}

void fragment() {
	vec3 wall = custom.rgb;
	float floors = floor(custom.a * 4.0 + 0.5);
	float h = (local_pos.y + 0.5) * box_size.y;              // metres from the bottom of the box
	float top_floors = box_size.y - parapet;
	float ground = top_floors - floors * floor_height;       // where the ground floor starts (the box is sunk into slopes)
	vec2 tuv = (abs(local_normal.y) > 0.5) ? world_pos.xz : vec2(world_pos.x + world_pos.z, world_pos.y);
	vec3 tex = texture(plaster, tuv * 0.25).rgb;
	float detail = dot(tex, vec3(0.333)) / 0.55;
	vec3 col = wall * mix(0.82, 1.12, clamp(detail, 0.0, 1.5) * 0.6);
	float rough = 0.85;
	float metal = 0.0;
	if (local_normal.y > 0.5) {                                // the flat roof
		col = (hash(house_id) < 0.4) ? vec3(0.55, 0.2, 0.14) : vec3(0.52, 0.52, 0.5);
		col *= mix(0.85, 1.05, detail);
	} else if (abs(local_normal.x) > 0.5) {                    // front and back walls: windows and a door
		float u = (local_pos.z + 0.5) * box_size.z;              // metres along the facade
		float modules = max(1.0, floor(box_size.z / module_width));
		float mw = box_size.z / modules;
		float mi = floor(u / mw);
		float mu = u - mi * mw;                                  // metres inside this module
		float f = floor((h - ground) / floor_height);            // which floor
		float fv = (h - ground) - f * floor_height;              // metres inside this floor
		bool in_floors = h > ground && h < top_floors;
		float door_module = floor(hash(house_id + 3.0) * modules);
		if (in_floors) {
			if (f < 0.5 && mi == door_module) {                 // the door: wood with a darker frame
				float d = box(vec2(mu, fv), vec2(mw * 0.5 - 0.6, 0.0), vec2(mw * 0.5 + 0.6, 2.3));
				float frame = box(vec2(mu, fv), vec2(mw * 0.5 - 0.72, 0.0), vec2(mw * 0.5 + 0.72, 2.42)) - d;
				float planks = 0.9 + 0.1 * step(0.5, fract(mu * 3.0));
				col = mix(col, wood * planks, d);
				col = mix(col, wall * 0.55, frame);
				rough = mix(rough, 0.7, d);
			} else {                                            // a window with a frame and iron bars
				vec2 lo = vec2(mw * 0.5 - 0.62, 0.95), hi = vec2(mw * 0.5 + 0.62, 2.35);
				float win = box(vec2(mu, fv), lo, hi);
				float frame = box(vec2(mu, fv), lo - 0.12, hi + vec2(0.12, 0.18)) - win;
				float bars = (1.0 - smoothstep(0.0, 0.035, abs(fract((mu - lo.x) / 0.16) - 0.5) * 0.16)) * win;
				vec3 frame_col = (hash(house_id + 7.0) < 0.5) ? vec3(0.92, 0.9, 0.85) : wall * 0.6;
				col = mix(col, glass, win);
				col = mix(col, frame_col, frame);
				col = mix(col, iron, bars * 0.9);
				rough = mix(rough, 0.12, win * (1.0 - bars));
				metal = mix(metal, 0.4, win * (1.0 - bars));
				float streak = (1.0 - smoothstep(0.0, 0.5, abs(mu - mw * 0.5) - 0.4)) * smoothstep(0.95, 0.0, fv) * step(fv, 0.95) * 0.25;
				col *= 1.0 - streak * (0.5 + 0.5 * detail);       // streaks under the window
			}
		}
		if (h < ground + 0.9 && h > ground - 3.0) col = mix(col, wall * 0.5, 0.75);   // skirting band (guardapolvo)
		if (h > top_floors) col = mix(col, wall * 1.08 + 0.04, 0.6);                   // parapet
		if (abs(h - top_floors) < 0.08) col *= 0.7;                                    // cornice line
	}
	col *= mix(0.72, 1.0, smoothstep(ground - 0.5, ground + 1.6, h));                // damp near the ground
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	NORMAL_MAP = texture(plaster_normal, tuv * 0.25).rgb;
	NORMAL_MAP_DEPTH = 0.6;
}
