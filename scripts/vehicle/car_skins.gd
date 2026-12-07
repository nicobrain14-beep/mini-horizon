class_name CarSkins
extends RefCounted
## The skin shop's catalogue. A skin is bought once and can be used on every car; "fabrica"
## (the car's own colour) is free. A skin = colours + a livery pattern + a finish, all drawn
## by assets/shaders/car_paint.gdshader (see the pattern numbers there).

const DEFAULT_SKIN: String = "fabrica"

enum Pattern { SOLID, STRIPES, TWO_TONE, SIDE_STRIPE, FADE, CARBON_HOOD, FLAMES, CAMO, CHECKER }

## Shader values of each finish.
const FINISHES: Dictionary = {
	"metalico": {"paint_metallic": 0.55, "paint_roughness": 0.38, "clearcoat_amount": 1.0, "clearcoat_gloss": 0.95, "pearl": 0.0},
	"brillante": {"paint_metallic": 0.05, "paint_roughness": 0.3, "clearcoat_amount": 1.0, "clearcoat_gloss": 0.95, "pearl": 0.0},
	"mate": {"paint_metallic": 0.08, "paint_roughness": 0.78, "clearcoat_amount": 0.0, "clearcoat_gloss": 0.2, "pearl": 0.0},
	"satinado": {"paint_metallic": 0.4, "paint_roughness": 0.55, "clearcoat_amount": 0.3, "clearcoat_gloss": 0.6, "pearl": 0.0},
	"perla": {"paint_metallic": 0.45, "paint_roughness": 0.3, "clearcoat_amount": 1.0, "clearcoat_gloss": 0.97, "pearl": 0.75},
	"cromo": {"paint_metallic": 1.0, "paint_roughness": 0.06, "clearcoat_amount": 0.5, "clearcoat_gloss": 1.0, "pearl": 0.0},
}

const FINISH_NAMES: Dictionary = {
	"metalico": "Metálico", "brillante": "Brillante", "mate": "Mate", "satinado": "Satinado", "perla": "Perlado", "cromo": "Cromo",
}

## color "" = the car's own colour. tier: 0 básico, 1 diseño, 2 premium.
const SKINS: Array[Dictionary] = [
	{"id": "fabrica", "name": "De fábrica", "price": 0, "tier": 0, "color": "", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "metalico"},
	{"id": "blanco_nieve", "name": "Blanco Nieve", "price": 1200, "tier": 0, "color": "#eef0f2", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "brillante"},
	{"id": "negro_obsidiana", "name": "Negro Obsidiana", "price": 1200, "tier": 0, "color": "#0b0c0f", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "metalico"},
	{"id": "rojo_chile", "name": "Rojo Chile", "price": 1200, "tier": 0, "color": "#b3121b", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "metalico"},
	{"id": "azul_lago", "name": "Azul Lago", "price": 1200, "tier": 0, "color": "#1546a8", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "metalico"},
	{"id": "verde_maguey", "name": "Verde Maguey", "price": 1200, "tier": 0, "color": "#3f6e4c", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "metalico"},
	{"id": "amarillo_girasol", "name": "Amarillo Girasol", "price": 1200, "tier": 0, "color": "#f2b705", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "brillante"},
	{"id": "naranja_atardecer", "name": "Naranja Atardecer", "price": 1200, "tier": 0, "color": "#ef6a12", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "metalico"},
	{"id": "franjas_blancas", "name": "Franjas de Carrera", "price": 3000, "tier": 1, "color": "", "color2": "#f2f2f2", "pattern": Pattern.STRIPES, "finish": "metalico"},
	{"id": "franjas_negras", "name": "Franjas Negras", "price": 3000, "tier": 1, "color": "", "color2": "#0c0c0e", "pattern": Pattern.STRIPES, "finish": "metalico"},
	{"id": "dos_tonos", "name": "Dos Tonos", "price": 3000, "tier": 1, "color": "", "color2": "#111114", "pattern": Pattern.TWO_TONE, "finish": "metalico"},
	{"id": "linea_lateral", "name": "Línea Lateral", "price": 3000, "tier": 1, "color": "", "color2": "#f4f4f4", "pattern": Pattern.SIDE_STRIPE, "finish": "brillante"},
	{"id": "degradado_volcan", "name": "Degradado Volcán", "price": 4500, "tier": 1, "color": "#ff7a00", "color2": "#3a0404", "pattern": Pattern.FADE, "finish": "metalico"},
	{"id": "cofre_carbono", "name": "Cofre de Carbono", "price": 4500, "tier": 1, "color": "", "color2": "#111114", "pattern": Pattern.CARBON_HOOD, "finish": "metalico"},
	{"id": "ajedrez", "name": "Bandera a Cuadros", "price": 4500, "tier": 1, "color": "#f4f4f4", "color2": "#0c0c0e", "pattern": Pattern.CHECKER, "finish": "brillante"},
	{"id": "camuflaje_sierra", "name": "Camuflaje Sierra", "price": 4500, "tier": 1, "color": "#5b6340", "color2": "#3a3022", "pattern": Pattern.CAMO, "finish": "mate"},
	{"id": "flamas", "name": "Flamas", "price": 5500, "tier": 1, "color": "#0d0d10", "color2": "#ff6a00", "pattern": Pattern.FLAMES, "finish": "brillante"},
	{"id": "mate_grafito", "name": "Grafito Mate", "price": 6500, "tier": 2, "color": "#2a2c30", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "mate"},
	{"id": "mate_arena", "name": "Arena del Desierto", "price": 6500, "tier": 2, "color": "#b59a6d", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "mate"},
	{"id": "perla_coral", "name": "Perla Coral", "price": 8000, "tier": 2, "color": "#e8505b", "color2": "#f5c542", "pattern": Pattern.SOLID, "finish": "perla"},
	{"id": "perla_laguna", "name": "Perla Laguna", "price": 8000, "tier": 2, "color": "#0fa3a3", "color2": "#6a2bd8", "pattern": Pattern.SOLID, "finish": "perla"},
	{"id": "neon_noche", "name": "Neón Nocturno", "price": 9000, "tier": 2, "color": "#3b0a6e", "color2": "#19e3ff", "pattern": Pattern.SIDE_STRIPE, "finish": "perla"},
	{"id": "cromo_espejo", "name": "Cromo Espejo", "price": 12000, "tier": 2, "color": "#c9ced6", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "cromo"},
	{"id": "oro_festival", "name": "Oro del Festival", "price": 15000, "tier": 2, "color": "#d9a520", "color2": "#111114", "pattern": Pattern.SOLID, "finish": "cromo"},
	{"id": "calavera", "name": "Día de Muertos", "price": 15000, "tier": 2, "color": "#151216", "color2": "#ff4fa3", "pattern": Pattern.FLAMES, "finish": "perla"},
]

const TIER_NAMES: Array[String] = ["Básico", "Diseño", "Premium"]


static func get_skin(id: String) -> Dictionary:
	for s: Dictionary in SKINS:
		if s["id"] == id:
			return s
	return SKINS[0]


## Shader parameters for CarModel.apply_skin(); car_color is the car's own colour (catalogue).
static func shader_params(id: String, car_color: Color) -> Dictionary:
	var s: Dictionary = get_skin(id)
	var p: Dictionary = (FINISHES[s["finish"]] as Dictionary).duplicate()
	var c: String = s["color"]
	p["paint_color"] = car_color if c.is_empty() else Color(c)
	p["paint_color2"] = Color(s["color2"])
	p["pattern"] = int(s["pattern"])
	return p
