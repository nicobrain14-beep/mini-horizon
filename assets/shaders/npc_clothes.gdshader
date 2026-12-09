shader_type spatial;
// Clothes on the mannequins: each part of the body gets its colour from where the vertex sits in the
// T-pose (CUSTOM0 = the bind-pose position, added once per model by NpcLook), so the colours stay put
// while the body moves. Per person: skin, hair, shirt, trousers or skirt, shoes; sleeve and trouser
// lengths vary. A little cloth shading and a soft fabric noise. `fade` dithers the body in when it appears.

uniform vec3 skin : source_color = vec3(0.62, 0.43, 0.32);
uniform vec3 hair : source_color = vec3(0.1, 0.07, 0.05);
uniform vec3 shirt : source_color = vec3(0.8, 0.2, 0.2);
uniform vec3 trousers : source_color = vec3(0.15, 0.18, 0.3);
uniform vec3 shoes : source_color = vec3(0.1, 0.1, 0.1);
uniform float height = 1.75;           // of the model, metres (bind pose)
uniform float sleeve = 0.45;            // 0 = sleeveless, 1 = long sleeves
uniform float hem = 0.12;               // trousers end this high above the floor (0.0 long, 0.45 shorts)
uniform float skirt = 0.0;              // 1 = a skirt from the hips down to `hem`
uniform float hair_long = 0.0;          // 1 = hair down to the shoulders
uniform float fade = 1.0;               // 0..1 while the person appears: more of the body drawn each frame (screen-door dither)

const float BAYER[16] = { 0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0 };

varying vec3 bind;

void vertex() {
	bind = CUSTOM0.xyz;
}

float hash3(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }

void fragment() {
	if (fade < 0.999) {
		ivec2 c = ivec2(FRAGCOORD.xy) % 4;
		if ((BAYER[c.y * 4 + c.x] + 0.5) / 16.0 > fade) {
			discard;
		}
	}
	float y = bind.y / height;
	float side = abs(bind.x) / height;             // arms stretch out along X in the T-pose
	vec3 col = trousers;
	float rough = 0.85;
	if (y > 0.86 && side < 0.12) {                 // head and neck; hair on top and at the back
		col = skin;
		rough = 0.7;
		bool behind = bind.z < -0.035 * height;
		if (y > 0.955 || (behind && y > 0.905 - hair_long * 0.06)) { col = hair; rough = 0.6; }
	} else if (side > 0.12) {                      // arms: sleeve, then skin, the hands
		float along = (side - 0.12) / 0.3;         // 0 at the shoulder, 1 at the hand
		col = along < sleeve ? shirt : skin;
		if (along >= sleeve) rough = 0.7;
	} else if (y > 0.53) {                         // torso
		col = shirt;
	} else if (y < 0.06) {                         // feet
		col = shoes;
		rough = 0.5;
	} else if (y < hem) {                          // legs below the hem
		col = skin;
		rough = 0.7;
	} else if (skirt > 0.5) {
		col = trousers;                            // the skirt shares the trousers colour
	}
	col *= 0.94 + 0.12 * hash3(floor(bind * 180.0));   // fabric grain
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
}
