# Proyecto: juego de carreras de mundo abierto (estilo "mini Horizon") en Godot 4

## Visión
Juego de carreras en mundo abierto, con el look más realista posible para el hardware disponible, inspirado en el concepto de Forza Horizon (pero con identidad propia: nombres, carros y mapa originales).
- Manejo libre por un mapa abierto sin pantallas de carga.
- Carreras repartidas en el mapa: circuito, sprint, tierra.
- Zonas: pueblo pequeño, carretera de montaña, autopista, tramos de tierra, bosque.
- Ciclo día/noche (después) y clima (más adelante).
- Prioridad #1: que se vea y se sienta muy bien. Mejor poco contenido muy pulido que mucho contenido mediocre.
- Prioridad #2: que corra fluido en la Mac de desarrollo (ver "Hardware").

## Hardware de desarrollo (IMPORTANTE)
- MacBook con chip A18 Pro (GPU de 5 núcleos), 8 GB de memoria unificada, SSD de 256/512 GB, sin ventilador.
- Todo debe diseñarse pensando en este límite: memoria, número de objetos, sombras y efectos.
- Medir siempre el rendimiento antes y después de cambios grandes (monitor de Godot: FPS, memoria de video, draw calls).
- Si un efecto cuesta mucho, proponer una alternativa más barata que se vea parecida.

## Lista completa de herramientas (resumen)
- Programas en la Mac: Godot 4.7, Claude Code, Blender, Git + GitHub (con Git LFS). No se usa Node.js.
- Conexión con Godot: sin MCP; Claude Code ejecuta Godot directo desde la Terminal (ver abajo).
- Conexión con Blender: Blender MCP (usa `uv`, no Node.js).
- Complementos de Godot: Jolt Physics (integrado). Terrain3D se quitó: macOS lo bloquea y la cuenta de la Mac no tiene permisos de administrador; el terreno es propio (`scripts/world/world_terrain.gd`). Nada de complementos con librerías nativas sin firmar.
- Texturas y cielos: Poly Haven, ambientCG.
- Modelos 3D: Sketchfab, CGTrader, TurboSquid, Kenney.nl, Quaternius.
- Personas (NPCs) y animaciones: Mixamo (gratis con cuenta de Adobe).
- Sonido: Freesound.org.

## Motor y herramientas
- Godot 4.7, renderer Forward+. Si el rendimiento no alcanza, probar el renderer Mobile.
- Física 3D: Jolt (Project Settings → Physics → 3D → Physics Engine).
- Lenguaje: GDScript con tipado estático.
- Assets: Poly Haven (texturas PBR, HDRIs, modelos, CC0), modelos de carros genéricos (sin marcas), Blender para ajustes y exportar a glTF (.glb).
- Audio: sonidos de Freesound.org; motor con varias capas según RPM (pitch y volumen).
- Control de versiones: Git + GitHub. Usar Git LFS para .glb, .png, .jpg, .exr, .hdr, .wav, .ogg.

## Flujo de trabajo actual
- El usuario NO usa la Terminal. No pedirle comandos de Terminal.
- Claude trabaja en una sesión en la nube (Godot y Blender sin pantalla ahí), sube los cambios a GitHub y el usuario actualiza su Mac con Code → Download ZIP (carpeta `Documents/Godot/mini-horizon-main`, abrir `project.godot` desde Godot). Dar los pasos uno por uno.
- Si el usuario conecta su carpeta con la app de escritorio de Claude (Remote Control), trabajar directo en esa carpeta.

## Cómo Claude Code usa Godot (sin MCP, sin Node.js)
- Ejecutable de Godot: `/Applications/Godot.app/Contents/MacOS/Godot` (si no existe ahí, preguntar al usuario dónde está).
- Revisar errores de scripts después de cada cambio: `/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --quit`
- Correr el juego o una escena y leer la salida de depuración: `/Applications/Godot.app/Contents/MacOS/Godot --path . res://scenes/levels/<escena>.tscn`
- Construir nodos por código o con scripts `@tool`/EditorScript cuando sea más seguro que editar `.tscn` a mano.
- Después de cada cambio, explicar al usuario qué abrir en el editor y qué debería ver.

## Conexiones MCP de Claude Code
- Blender MCP (`claude mcp add blender uvx mcp-for-blender`; requiere el complemento dentro de Blender abierto):
  - Usarlo para preparar modelos para Godot: separar llantas del chasis, poner el origen de cada llanta en su centro, aplicar escala (1 unidad = 1 m), orientar el carro hacia -Z, reducir polígonos si hace falta.
  - Crear piezas modulares sencillas (banquetas, barreras, señales, edificios simples) y exportar a `.glb` en `assets/models/`.
  - Puede descargar assets de Poly Haven directamente; guardar todo en las carpetas del proyecto.
- Solo usar los servidores MCP oficiales listados aquí. No instalar otros sin preguntar al usuario.

## Complementos de Godot
- Jolt (integrado): motor de física 3D. Project Settings → Physics → 3D → Physics Engine = Jolt.
- Terrain3D: QUITADO (macOS lo bloquea sin admin). Terreno propio: `WorldTerrain` (pedazos de 256 m, 3 niveles de detalle, HeightMapShape3D, shader `assets/shaders/terrain.gdshader` con el mismo mapa de control; geomorphing: cada nivel se acomoda poco a poco a la forma del siguiente según la distancia al centro del pedazo, la misma que usan los rangos de visibilidad, así que los cerros y lo que está encima no brincan al cambiar de nivel; prueba local `tools/_lod_pop.gd`). Antes: Terrain3D (AssetLib, de TokisanGames): terreno del mundo abierto. Usar su sistema de texturas (pintar asfalto/tierra/pasto/roca) y su sistema de instancias para pasto y rocas. Preparar texturas según su guía (albedo+altura y normal+rugosidad empacadas).
- Sky3D (AssetLib, de TokisanGames, es GDScript puro, sin librerías nativas): ciclo día/noche, sol, luna, nubes. Controlar la hora del juego desde `GameManager`.
- Carreteras: usar un complemento de carreteras del AssetLib solo si es compatible con la versión de Godot del proyecto; si no, generar mallas de carretera desde Path3D/Curve3D con un script `@tool` propio.
- Vegetación extra: MultiMeshInstance3D con rangos de visibilidad y shader de viento.
- Antes de instalar cualquier complemento nuevo: verificar compatibilidad con la versión de Godot y macOS, y preguntar al usuario.

## Fuentes de assets
- Poly Haven (CC0): texturas PBR, HDRIs, modelos.
- ambientCG (CC0): texturas extra (asfalto mojado, concreto, banquetas).
- Kenney.nl y Quaternius (CC0): edificios y props sencillos para relleno lejano.
- Sketchfab: solo modelos con licencia que permita uso en juegos (CC0 / CC-BY, dar crédito). Sin marcas reales.
- CGTrader / TurboSquid: modelos de carros de pago de alta calidad (revisar licencia).
- Mixamo: personajes humanos y animaciones (caminar, platicar, sentarse, saludar). Gratis, libre de regalías. Descargar en FBX y convertir a `.glb` con Blender si hace falta.
- Freesound.org: sonidos (revisar licencia de cada uno).
- Registrar cada asset con licencia que pida crédito en `CREDITS.md`.

## Skills del proyecto (`.claude/skills/`)
Usarlas cuando apliquen (licencias en `.claude/third_party_licenses/`):
- `racing-feel`: checklist de sensación de carreras (drift fácil, frenar para girar, giro suficiente, velocidad que se siente, tono de motor, reinicio rápido).
- `feel-pass`, `game-qa`, `game-ux-review`: revisar sensación, bugs y HUD con una build jugable.
- `systematic-debugging`, `verification-before-completion`, `writing-plans`: depurar con método, verificar antes de decir "listo", planear antes de funciones grandes.
- Blender (vía Blender MCP en la Mac): `vehicle-artist`, `blender-godot-export`, `export-pipeline`, `lod-pipeline`, `uv-workflow`, `texture-workflow`.
- Del artículo de Snyk (revisadas antes de instalar; licencias en `.claude/third_party_licenses/`): `game-developer` (patrones y rendimiento de juegos), `3d-modeling` (topología, escala aplicada, texturas en potencia de 2, LOD, exportación) y `blender-3d-modeling` (modelos por código con `bpy`/`bmesh`). La de shaders del artículo no se copió: su licencia no permite redistribuirla.

## Reglas de código
- GDScript con tipado estático (`var speed: float = 0.0`, `func foo(x: int) -> void`).
- Valores ajustables (potencia, agarre, suspensión, tiempos) como `@export`, nunca "hardcodeados". Agruparlos con `@export_group`.
- Comunicación entre sistemas con señales. Singletons (Autoload) solo para sistemas globales: `GameManager`, `RaceManager`, `SaveManager`, `AudioManager`.
- Un script por responsabilidad. Nombres de archivos en `snake_case`, clases con `class_name` en `PascalCase`.
- Los archivos `.tscn` y `.tres` son texto: se pueden editar, pero con cuidado. Para escenas complejas, preferir construir nodos por código o explicar los pasos en el editor.
- Después de cada cambio: verificar errores con Godot en modo `--headless` (ver "Cómo Claude Code usa Godot") y explicar cómo probarlo en el editor y qué debería verse.
- Cambios pequeños y verificables. Antes de una función grande, proponer un plan y esperar aprobación.

## Física del carro
- Implementar un vehículo propio basado en raycasts (suspensión por rueda, fuerzas de agarre lateral y longitudinal) sobre un `RigidBody3D`, porque da más control del "feel" que `VehicleBody3D`. Empezar con `VehicleBody3D` solo si se necesita un prototipo rápido.
- Estilo de manejo: arcade con peso (tipo Horizon): derrapes controlables, buen agarre, ayudas opcionales (control de tracción, estabilidad).
- Parámetros editables: curva de torque, relaciones de caja, peso, centro de masa, rigidez y amortiguación de suspensión, agarre por superficie (asfalto, tierra, pasto, mojado).
- Superficies detectadas por grupo o metadata del collider para cambiar agarre, sonido y partículas.

## Estándar visual ("look Horizon")
- Look objetivo: atardecer dorado, colores vivos pero creíbles, carro brillante, sensación fuerte de velocidad.
- Sensación de velocidad: cámara de persecución que se aleja y abre el FOV al acelerar, ligero temblor, partículas de polvo/humo al derrapar, marcas de llantas. La cámara solo choca con la capa física 6 (`CarCamera.BLOCK_LAYER`: terreno, calles, edificios; no postes, troncos, carros ni gente) y entra rápido / sale despacio: antes brincaba hasta 1.5 m al pasar junto a un poste.
- Vegetación con shader de viento (barato).
- Noche: faros con SpotLight3D, farolas con glow, ventanas iluminadas con emisión.
- HUD estilo Horizon: velocímetro, marcha, minimapa, notificaciones de carrera.
- WorldEnvironment:
  - Cielo: HDRI de Poly Haven (PanoramaSkyMaterial) para pruebas; `PhysicalSkyMaterial` + sol animado para día/noche.
  - Tonemap AgX o ACES (elegir el que se vea mejor), exposición controlada.
  - SSAO, SSR (reflejos en carro y asfalto mojado), Glow sutil, niebla (distancia + altura), niebla volumétrica solo si el rendimiento lo permite.
  - Iluminación global: SDFGI solo si alcanza el rendimiento; si no, iluminación ambiental del cielo + ReflectionProbes en zonas clave.
- DirectionalLight3D como sol, sombras con cascadas ajustadas (distancia razonable, no máxima).
- Materiales PBR con StandardMaterial3D u ORMMaterial3D:
  - El mapa ARM de Poly Haven = AO/Roughness/Metal → usar directamente en `ORMMaterial3D`.
  - Normales en formato OpenGL (`nor_gl`) — Godot usa la convención OpenGL. NO usar `nor_dx`.
  - Usar triplanar o escalas de UV correctas para que nada se vea estirado.
- Asfalto con variación (manchas, desgaste, marcas de llantas) usando decals o un shader con máscaras.
- Pintura de carro: shader con clearcoat, metallic y roughness bajos para reflejos bonitos.
- Escala real en todo (1 unidad = 1 metro).
- Texturas: 2K máximo (carro y asfalto principal); 1K en general; 512 a distancia. HDRI en 2K. Compresión VRAM activada con mipmaps.
- Post-efectos de cámara: FOV dinámico con la velocidad, ligero temblor, motion blur solo si es barato (shader propio o desactivado).

## Rendimiento (objetivo en esta Mac)
- Objetivo: 60 FPS en escenas de prueba, 30+ FPS estables en el mundo abierto.
- Usar escala de render 3D con FSR (Project Settings → Rendering → Scaling 3D) para ganar rendimiento.
- Rangos de visibilidad (visibility_range) en todo objeto del mundo; versiones simplificadas (LOD) para lo lejano.
- Occlusion culling en la zona urbana.
- Mundo dividido en secciones que se cargan/descargan según la posición del jugador (streaming manual con `ResourceLoader.load_threaded_request`).
- Vigilar memoria: presupuesto total del juego bajo ~3 GB.

## Plan por etapas (actualizar el estado aquí)
1. [ ] Carro + look: proyecto base, Jolt, carro con física propia, cámaras (persecución, cofre), escena de prueba con HDRI, asfalto de Poly Haven y post-procesado.
2. [ ] Mapa pequeño: terreno de ~1×1 km, una carretera desde Path3D, bosque con MultiMesh, rangos de visibilidad.
3. [ ] Primera carrera: checkpoints, cronómetro, inicio/fin, mejor tiempo guardado.
4. [ ] Zona urbana: pueblo con piezas modulares, farolas, occlusion culling.
5. [ ] Sistema de eventos: varias carreras en el mapa, minimapa, HUD (velocímetro, marcha, tiempo), menú de pausa.
6. [ ] Ampliar: streaming por secciones, más mapa, ciclo día/noche, sonido de motor por capas, más carros.
7. [ ] Avanzado: rivales IA (seguir la línea de carrera) — hecho, tráfico simple — hecho, garage/colores — hecho, fantasma de mejor vuelta — hecho.

## Estructura de carpetas
- `scripts/` — código GDScript (subcarpetas: `vehicle/`, `race/`, `world/`, `ui/`, `autoload/`)
- `scenes/` — escenas `.tscn` (`vehicles/`, `world/`, `ui/`, `levels/`)
- `assets/textures/polyhaven/` — texturas importadas (una carpeta por material)
- `assets/hdri/` — cielos HDRI
- `assets/models/` — modelos `.glb` (`cars/`, `props/`, `buildings/`, `vegetation/`)
- `assets/materials/` — materiales `.tres`
- `assets/shaders/` — shaders (`.gdshader`)
- `assets/audio/` — sonidos
- `tools/` — scripts de herramientas de editor (`@tool`, EditorScript)

## Realismo del carro (prioridad alta)
- Modelo 3D de buena calidad (~100k–300k triángulos para el carro del jugador), llantas separadas, faros e interiores con detalle.
- Shader de pintura con clearcoat y flakes metálicos; parámetro de color para cambiar pintura.
- ReflectionProbe que siga al carro + SSR para reflejos del cielo y del entorno en la carrocería.
- Sombra de contacto debajo del carro (decal oscuro y suave) para que no se vea flotando.
- Calaveras y faros con emisión; de noche, faros con SpotLight3D.
- Desenfoque de llantas al girar rápido.
- Inclinación de la carrocería en curvas, frenadas y aceleraciones.
- Desenfoque de velocidad en el piso y bordes de pantalla.
- Modo Foto: pausa el juego, cámara libre, y sube toda la calidad (sombras, reflejos, profundidad de campo) solo para la captura.
- Marcas reales solo para pruebas personales; para publicar, carros genéricos.

## Casas estilo pueblo mexicano (etapa 4)
- Listas de trabajo: `docs/cosas_de_la_calle.md` (400 cosas) y `docs/fisicas_y_realismo.md` (física y realismo).
- Estado: 114 edificios reales de Sketchfab (CC BY, créditos en `CREDITS.md`) en `assets/models/buildings/` con su tipo en `library.json`, a escala real medida contra persona y carro (`tools/buildings/apply_scale.py`); los acomoda `tools/world/build_godot_world.py` por pueblo y calle (frente a la banqueta, paleta por barrio). Herramientas de preparación en `tools/buildings/`. Rendimiento: sombras con cajas por pedazo, colores lisos unidos en un material. Ventanas: los huecos sin vidrio llevan vidrio (`find_windows.py` → `glass.json`, una malla por pedazo) y el vidrio casi transparente pasó a oscuro y opaco (`opaque_glass.py`). Calles: donde dos se enciman gana la de mayor clase (autopista > carretera > avenida > calle > callejón) y la de abajo se dibuja un poco más atrás (shader `road.gdshader`, UV2; el piso del carro no cambia) o se corta; las banquetas nunca pasan sobre otra calle (`build_godot_world.py`); las calles de medio ancho ≥ 5 m llevan 5 puntos de lado a lado (las demás 3) para que dos calles encimadas sigan el mismo piso sin escalón. Puentes: losa de concreto con pretiles (0.9 m, con colisión; se abren donde entra otra calle) y pilares donde el puente va alto; las terracerías llevan piso de concreto en sus puentes (antes no tenían piso). Pueblos ordenados: los tramos de carretera y terracería dentro de un pueblo pasan a calle de pueblo (`town_streets` en `build_roads.py`; los eventos y carreras no se mueven); fachadas una junto a otra sobre la banqueta, filas de atrás paralelas, esquinas libres, palacios solo cerca de la plaza (máximo 3 por pueblo), árboles en hilera junto a la banqueta. Pueblos con vida (`build_godot_world.py`, sección "life in the towns"): cosas en la puerta de casas y tiendas (macetas, sillas, tambos, bici, moto, mercancía), escenas en las esquinas (banca con bote, carrito de comida con sombrilla y sillas, teléfono, macetas, contenedor, parada de camión, señal de ALTO), casas en los lotes vacíos de las manzanas (de frente a la calle más cercana) y patios con tambos, mesa y sillas, carretilla y blocks, tinaco, bici, moto o carro; semáforos en dos esquinas opuestas de los cruces grandes (ahí no va ALTO): modelos reales de Sketchfab CC BY (poste amarillo con luces LED y de peatón, o brazo curvo sobre la calle; antes eran los de juguete de Kenney), preparados con `tools/props/prep_traffic_light.py` (escala real, una luz encendida verde o roja y las otras apagadas), uno por cruce y de cara a los carros que llegan (el poste en la esquina lejana a su derecha, el brazo en la de su izquierda para que pase sobre la calle); ningún objeto a menos de 0.45 m de otro (`PROP_GAP`) ni dentro del contorno de uno grande. Cada objeto se para sobre lo que de verdad hay debajo (`settle`/`ground_at`: banqueta, calle o el piso rebajado junto a ellas), con toda su huella: si queda mitad en la banqueta y mitad fuera se recorre hasta 0.75 m o no se pone; los grandes (carro, mesa, carrito) se inclinan con la pendiente hasta 12° (normal del piso en los campos 7 y 8 del objeto, `town_models.gd`) y los chicos y postes quedan derechos; antes todo iba a la altura de la banqueta y en esquinas y patios flotaba 23–50 cm (auditoría: `tools/_prop_ground.gd`, local). El terreno final (`height_a.bin`) conserva el rebaje bajo calles que van más bajas que el piso (antes la última escritura lo perdía). Biblioteca `assets/models/props/library.json` (108 modelos, Poly Haven CC0 y Sketchfab CC BY): cada uno con colisión (`collide`: none/post/box), distancia de vista (`view`) y sombra; en Godot (`town_models.gd`) las cosas chicas (vista ≤ 160 m) van en grupos de 100 m y las demás de 300 m; `prop_view_scale` acerca o aleja todas. Unos 28,800 objetos y 10,590 edificios; en el pueblo +14 % de draw calls y +6 % de triángulos contra antes. Casas sin flotar: al final del generador cada edificio baja hasta el punto más bajo de su contorno (medido cada ~1 m con `ground_at`; antes solo 4 esquinas y el piso cambiaba después: hasta 2 m en el aire) y en Godot llevan una base de piedra (`TownModels.foundation_depth`, huella en `footprints.json` de `tools/buildings/footprints.py`, textura Poly Haven `stone_wall`) que tapa el hueco con el terreno grueso de lejos; auditoría local `tools/_house_ground.gd`. Modelos feos o que flotan de origen marcados con `skip` en `library.json` (cajas blancas sin detalle, casa sobre un cubo de pasto, edificios negros lisos, villa y departamentos flotando). Las casas encaladas (`paint` en `library.json`) se pintan de colores de pueblo, una por casa, con humedad abajo (`house_paint.gdshader`, `TownModels.paint_colors`). Pendiente: terreno con laderas casi verticales junto a Ciudad Alta.
- Reglas de la red (`tools/world/build_roads.py`, revisada calle por calle con auditorías): dos caminos que corren encimados en el mismo corredor se cortan y se unen al otro (`dedupe_corridors`); toda curva se suaviza a un radio mínimo `BEND_MIN` (1.5×medio ancho + 2 m; autopista y periférico 20 m) moviendo la línea a lo más `BEND_MOVE` y midiendo la distancia en los dos sentidos, sin acortar un tramo que sube (sus ondas son el largo con el que sube: antes se hundía en cortes de 30–70 m); solo se parte donde el camino se regresa sobre sí mismo; las horquillas suben un poco menos (radio < 2.5×medio ancho); curvas verticales: en caminos rápidos las subidas y bajadas se redondean sobre `VCURVE` m (autopista 160, periférico 120, carretera 96, avenida 64, terracería 40; calles de pueblo no), porque el terreno ondulado dejaba olas de 1.8 m cada ~70 m y a 100 km/h los carros se salían; en los cruces la altura la pone la calle de mayor clase contando el ancho de la propia (`pin_get`); un camino que termina cerca de otro se continúa con asfalto solo hacia adelante (`close_gaps`); entre carreteras del mismo tipo, las del área jugable se calculan primero. Periférico: sus puntos se jalan hacia el centro para no subir el volcán (`ring_points`); el primer periférico solo sirve de guía (`ghost`) fuera de las laderas, para que los pueblos conserven su trazo; las calles de los pueblos usan un generador aleatorio con estado fijo. Subida al Volcán pasa por (-759, 805) y la Ruta de la Ceniza por (400, 2316) (si no, cambiaba San Lucero o la ruta rodeaba el volcán por otras carreteras); la Ceniza rodea la falda sur del volcán siguiendo el relieve (un punto de paso en la cañada la hacía bajar y subir en espiral sobre sí misma, con una horquilla de 5.5 m).
- Carreras (`tools/world/build_races.py`): se quitan las vueltas en gancho junto a los cruces (`ease_junctions`) y la línea se mantiene dentro del asfalto, a 0.4×medio ancho de la orilla (`keep_on_road`).
- Kit modular creado con Blender MCP: muros con aplanado, ventanas con herrería, puertas de madera, balcones, pretiles, tinacos, postes con cables, banquetas con guarnición amarilla, empedrado.
- Un solo material de pared con parámetro de color (azul, rosa, amarillo, terracota, blanco) + máscaras de suciedad, humedad abajo, pintura descarapelada y escurrimientos bajo ventanas.
- Herramienta @tool en Godot que genere calles automáticamente: casas de tamaños, colores y desgaste al azar.
- Detalles: macetas, letreros, cables entre postes, plantas, kiosco y plaza, iglesia, mercado.
- Edificios especiales (iglesia, kiosco, mercado): buscar en Sketchfab (descargables, licencia compatible); si pesan mucho, simplificarlos con Blender MCP.

## Personas (NPCs) en el pueblo
- Personajes y animaciones de Mixamo (caminar, platicar, sentarse, saludar, esperar).
- Solo en el pueblo y el festival. Cuántas hay a la vez depende de la calidad: 40 / 64 / 84 (Baja / Media / Alta; el usuario pidió más gente y más carros; antes 28).
- Aparecen cuando el jugador se acerca y desaparecen al alejarse (pool de NPCs reutilizables, sin crear/destruir constantemente).
- Comportamientos simples: caminar por banquetas siguiendo rutas (Path3D/NavigationRegion3D), pararse a platicar, sentarse en la plaza, comprar en el mercado.
- Se apartan cuando un carro lento se acerca (corren a un lado); un carro rápido sí los puede atropellar: salen volando como muñeco de trapo (física real, sin sangre) y se levantan enojados. (Cambio pedido por el usuario.)
- Personas realistas (pedido del usuario: los maniquíes se veían pobres): 11 escaneos de Sketchfab CC BY (6 hombres, 5 mujeres; Renderpeople, in3D y otros, créditos en `CREDITS.md`) en `assets/models/characters/people/<nombre>/` (glTF con texturas aparte, 19 MB). `tools/people/build_people.py` (lista, estaturas 1.60–1.78 m) llama a `prep_person.py` (bpy): pone a cada persona en la pose T del maniquí hueso por hueso, hornea la malla y le crea el esqueleto de las animaciones (mismos nombres y ejes) en sus propias articulaciones; en Godot `Skeleton3D.motion_scale` = cadera / 0.9167 (`NpcLook`). Así las ~300 animaciones sirven sin cambios. 16–24k triángulos cada una, con LOD automático hasta ~200. Fuera a propósito: avatares de Ready Player Me o Adobe Fuse (sus propias condiciones) y modelos de MetaHuman o Daz. Revisión local: `tools/_people_check.gd` (IDX, CLIP, TIMES).
- Rendimiento: animaciones a menor frecuencia y modelos simples a distancia; ocultar NPCs lejanos.
- Estado (`scripts/world/npc/`): 40 / 64 / 84 personas en el pool según la calidad (`NpcManager.quality_people`; en los pueblos 20–35 a la vista). Casi la mitad están en un **lugar** (`NpcPlaces`: 1,643 sitios en bancas, grupos platicando en las plazas (`meeting` en `area_a.json`, lo escribe `restyle_houses.py`), mesas de café, puestos de comida, paradas, teléfonos y el festival: sentadas, vendiendo, comprando, esperando; si el carro tumba la banca, quedan fuera hasta que te alejas) y el 40 % de las que caminan van en pareja (`Npc.walk_with`). Lejos se animan menos seguido y sin sombra; ~0.65 ms por cuadro con 64 (antes 0.78 ms con 28). Salen sobre todo en la calle que tienes enfrente y donde de verdad se ven (`street_bias`, `seen_bias`: ~20 personas a la vista en una calle normal, 37 en la plaza); si te teletransportas la calle se llena de golpe. Las que quedan detrás de una casa no se dibujan (`cover_distance`; los carros del tráfico igual, `cover_radius`): en los pueblos quedan 5–17 % más draw calls que con la gente y el tráfico de antes, en vez de 30–50 %. Salen a 16–115 m; a menos de 55 m solo donde la cámara no las ve (fuera de cuadro o detrás de una pared), más lejos con desvanecido (sus materiales en alpha hash mientras aparecen, `Npc.set_fade`); las que quedan atrás fuera de cuadro regresan al pool y salen adelante. Los pies siguen el piso con un rayo cada 0.12 s contra la capa física 5 (`NpcManager.GROUND_LAYER`: terreno, calles, banquetas, manzanas armadas). Animación cada cuadro a < 35 m, cada 2 a < 75 m, cada 3 más lejos (~0.78 ms por cuadro en total en la nube, igual con las personas realistas). Al correr (esquivar, cruzar de prisa, correr por la cuadra) la animación va a la velocidad real de los pies (`Npc.RUNS`: trote 2.15 m/s, carrera 3.0 m/s, rodada 2.6 m/s) y un rayo a la cintura los detiene antes de paredes y postes (`NpcManager`, grupo Running; prueba local `tools/_run_test.gd`). Las rutas (`walkways` en `area_a.json`, `build_godot_world.py`) van por la banqueta y rodean postes, árboles, mesas, motos y carritos; donde nada cabe la ruta se corta (`walkway_ends` = 0) y ahí se dan la vuelta. Prueba local: `tools/_npc_test.gd` (SPOTS / DRIVE, cuenta personas a la vista).
- Gente extra en eventos: público en las salidas de carreras y en el festival.
- Rendimiento: piezas compartidas (instancias/MultiMesh), rangos de visibilidad y versiones simples para casas lejanas.

## Mapa del mundo y mapa del juego (estilo Forza Horizon / GTA)

### Plan del mundo (aprobado)
- Mundo de 8×8 km (empezar con 4×4 km y ampliar sin mover nada: el diseño completo se hace desde el inicio).
- Terreno por regiones con carga por secciones (Terrain3D si pasa la prueba en la Mac del usuario; si macOS lo bloquea, terreno propio por regiones). Detalle solo cerca del jugador; lo lejano es terreno simple.
- El detalle (casas, NPCs, objetos) se concentra en ciudades, pueblos y lugares especiales; el resto es terreno, vegetación instanciada y carreteras.
- Sin patrones ni formas geométricas: nada de cuadros, círculos ni bordes rectos. La región tiene forma irregular con costa (bahías, penínsulas, cabos, una isla) y las zonas se mezclan de forma natural.
- Sin un "centro" literal: un estado con varias ciudades repartidas, como el mapa de Forza Horizon Japón.

### Distribución del mundo (estado inspirado en México, nombres originales)
- Ciudad Alta (metrópoli): en una bahía de la costa este, con puerto, centro histórico irregular, avenidas que salen como rayos, periférico curvo, colonias con calles en distintas direcciones, zona industrial y parques; el borde se deshace en casas sueltas.
- San Lucero (ciudad colonial de casas de colores): al suroeste, entre cerros; plaza, iglesia, mercado y callejones.
- Pueblos pequeños: uno junto al lago (pescadores), uno en la sierra (montaña), uno en la costa (playa y faro), uno en los campos (magueyes y ranchos).
- Volcán nevado grande (estilo Popocatépetl), fuera del centro, visible desde casi todo el mapa; bosque de pinos en sus faldas.
- Sierra con montañas y valles al noroeste; barranca profunda al noreste cavada por un río.
- Lago grande en el oeste; ríos que bajan de la sierra al lago y al mar.
- Costa con playas al oeste y al sur; península al sureste y una isla.
- Campos de cultivo y magueyes en las llanuras del noreste; ranchos; zona semidesértica en la meseta del noroeste.
- Festival (base del jugador) en una llanura entre las ciudades.
- Carreteras: autopista que cruza el estado y une las ciudades, periférico de la metrópoli, carreteras de montaña con curvas reales, terracerías y brechas, calles de ciudad y pueblo que siguen el terreno (no cuadrículas). Red guardada como grafo para el GPS (AStar3D).
- Pintura del terreno por reglas: roca en pendiente, nieve en la cima del volcán, arena/lodo cerca del agua, pasto, tierra seca y cultivos por zona. Vegetación instanciada por reglas, nunca sobre carreteras.

### Fases del mundo y del mapa
0. Prueba de Terrain3D en la Mac del usuario (escena mínima).
1. Generador del mundo (relieve, agua, zonas) → imagen de borrador del mapa.
2. Red de carreteras (grafo, aplanado del terreno) → mapa con carreteras.
3. Mundo en Godot (primeros 4×4 km): terreno por regiones, texturas por reglas, carreteras desde curvas, agua, Sky3D. Medir FPS y memoria.
4. Vegetación instanciada con viento. — Hecho: 11 plantas reales (Sketchfab CC BY) por bioma (`tools/vegetation/`, `scripts/world/vegetation.gd`): modelo completo cerca, impostor lejos, viento, troncos con colisión. Ranchos con terraza junto a caminos rurales. Pendientes de carretera limitadas por tipo (`build_roads.py`).
5. Imagen del mapa estilo satélite (herramienta @tool): texturas reales reducidas, copas de árboles en bosques, parcelas de cultivo, relieve sombreado con luz del noroeste, agua profunda con orilla clara, ciudades grises con calles, carreteras blancas con borde oscuro (autopista gruesa, terracería delgada/punteada), nombres en blanco con contorno según importancia, mosaicos por zoom; todo con @export.
6. Pantalla del mapa (M) y minimapa: zoom suave y arrastre, más detalle al acercarse, íconos por tipo, leyenda, filtros, tarjeta, waypoint + ruta GPS, niebla de mapa.
7. Ampliar a 8×8 km midiendo memoria.
- En cada fase: mostrar capturas al usuario y esperar su visto bueno antes de seguir.

### Mapa completo (pantalla de pausa, tecla M)
- Vista desde arriba del mundo entero, con zoom (rueda/gatillos) y arrastre.
- Imagen del mapa generada automáticamente con una herramienta @tool: cámara ortográfica desde arriba que "fotografía" el mundo y guarda una textura (estilizada: carreteras claras, agua azul, zonas con color suave). Regenerarla cuando cambie el mundo.
- Íconos por tipo de evento, con colores (y forma distinta, para no depender solo del color):
  - Azul – carreras de asfalto
  - Café/naranja – tierra y rally
  - Morado – contrarreloj y desafíos (radar, zona de velocidad, derrape, salto)
  - Amarillo/dorado – exhibiciones especiales
  - Verde – misiones de historia
  - Rosa – coleccionables y exploración (graneros, letreros, miradores)
  - Blanco – festival / casa del jugador
  - Gris – eventos bloqueados; palomita ✓ o estrellas en eventos completados
- Leyenda en una esquina y filtros para mostrar/ocultar cada tipo.
- Al pasar el cursor sobre un ícono: tarjeta con nombre, tipo, distancia, mejor tiempo y recompensa.
- Marcar destino (waypoint): clic en un ícono o en cualquier punto → se traza la ruta.
- Zonas descubiertas: las carreteras no visitadas se ven más oscuras hasta recorrerlas (niebla de mapa).
- Viaje rápido al festival y a eventos ya descubiertos (desbloqueable).

### Minimapa (HUD, esquina inferior izquierda)
- Circular, gira con el carro (el norte se mueve), muestra la misma textura del mapa.
- Muestra íconos cercanos con los mismos colores, flecha del jugador y la ruta GPS marcada en color sobre las carreteras.
- Íconos fuera de rango se quedan pegados al borde indicando la dirección.
- Durante una carrera: muestra los checkpoints y la línea de carrera.

### GPS y navegación
- Red de carreteras como grafo (nodos en intersecciones, generado desde los Path3D de carreteras) y ruta con A* (`AStar3D`).
- Línea de ruta en el minimapa y, opcional, flechas/brillo sobre el asfalto en el mundo.
- Recalcular la ruta si el jugador se desvía.

### Marcadores en el mundo
- Al acercarse a un evento: columna de luz del color de su tipo, visible a distancia, y círculo en el piso para iniciar.
- Notificación en pantalla al descubrir un evento nuevo ("Nuevo evento descubierto: Sprint de la Sierra").

### Implementación (orden)
1. `MapData` (Autoload): lista de eventos con posición, tipo, color, estado (bloqueado/disponible/completado). — Hecho (`scripts/autoload/map_data.gd`).
2. Herramienta @tool que genera la textura del mapa desde arriba. — Hecho con scripts de Python: `tools/world/paint_atlas.py` (estilo atlas, el del mapa M) y `paint_map.py` (satélite); zonas con nombre en `build_zones.py`.
3. Minimapa en el HUD. — Hecho (`scenes/ui/minimap.tscn`): redondo, gira con el carro, ruta GPS, distancia, destino pegado al borde, nombre de la zona al entrar.
4. Mapa completo con zoom, leyenda, filtros y tarjetas. — Hecho (`scenes/ui/world_map.tscn`): lista de misiones a la derecha, estilo GTA V; prueba en `scenes/levels/map_test.tscn`.
5. Waypoints + GPS con A*. — Hecho (`scripts/world/road_graph.gd`); recalcula la ruta al desviarse y la quita al llegar (`MapData`).
6. Niebla de mapa y viaje rápido.

## Menú, carros, giros y skins (plan A→E aprobado)
- Orden: A menú + giros + garage + skins + guardado → B carreras en el mapa (rivales, público, Aceptar/Rechazar, 3-2-1) → C tráfico (12–16 carros) → D misiones (Radar, Zona de derrape, Fantasma, Graneros, Circuito del Pueblo, Sprint de la Sierra) + 3 secretos → E los 69 carros.
- A — Hecho: menú principal (`scenes/ui/main_menu.tscn`, escena inicial; `scripts/ui/menu/`): Jugar, Girar, Garage (mis carros + colección), Pintura, Ajustes. Estudio 3D con plato giratorio. Guardado `SaveManager` (user://save.json).
- B — Hecho: carreras en el mapa. Rutas sobre las carreteras reales con `tools/world/build_races.py` → `assets/world/races.json` (5: Autopista a Fondo, Circuito de San Lucero, Bajada a la Costa (desde lo alto de la Subida al Volcán), Escape del Volcán, Circuito del Llano; los sprints siguen 150 m después de la meta para frenar; las rutas evitan los conectores del GPS sin asfalto). `RaceManager` (Autoload: rutas, premios, récords), `RaceEvents` (columna de luz + círculo; cerca: rivales esperando y público), `RaceSession` (parrilla, presentación, 3-2-1, checkpoints, vueltas, posiciones, meta, resultados), `RivalDriver` (IA: persecución pura + perfil de velocidad por curva, rebase, se recupera si se atora), `RaceHud`, `RaceOfferCard` (Aceptar Enter/A, Rechazar Retroceso/B). Premio = 30 % del premio del evento por lugar + 1 giro gratis la primera victoria. Prueba sin pantalla: `tools/_race_test.gd` (RACE=id).
- C — Hecho: tráfico (20 / 32 / 40 vehículos según la calidad, `Traffic.quality_cars`: 14 modelos comunes pintados con colores de calle, taxis rosa y blanco con letrero encendido, microbuses y camiones de redilas propios; ver `assets/data/traffic.json`; cuántos salen depende de cuántas calles hay alrededor: en el campo ~20, en los pueblos el máximo; los grandes no entran a los callejones; los lejanos se mueven y piensan menos seguido y sin sombra: ~0.35 ms por paso de física en un pueblo, 0.16 en el campo) en `scripts/world/traffic/` (lo crea `valle_alto.gd`). `TrafficNetwork`: carriles desde las aristas de `roads.json` (dos por arista, por la derecha; en los cruces no regresa, no gira más de 140° ni cambia de altura > 1.6 m; los carriles que solo llevan a callejones sin salida se quitan); las calles angostas (`street`) son de un solo sentido con el carril al centro; los carriles se desvían alrededor de los carros estacionados y obras del pueblo. `TrafficCar`: línea suave con curvas Bézier en los cruces; velocidad por límite de la calle, curvas, el carro de enfrente y turnos en los cruces (pasa primero la calle mayor, si no el que llega antes; si espera > 7 s pasa). Cerca del jugador (los 5 / 7 / 8 más cercanos a < 120 m) manejan con física (`CarController`, como los rivales); lejos se deslizan sobre la línea (barato). Rodean al jugador parado tras 4 s si hay lugar; se echan en reversa si quedan empujados contra una pared; si dos se esperan entre sí, uno pasa. Los rivales esperando en una salida de carrera cierran esa calle al tráfico. Aparecen a 170–380 m sin que se vea (en los pueblos a 68 % de eso), desaparecen a > 450 m; se quitan durante una carrera.. Pruebas locales (`tools/_*.gd` no se suben): `_traffic_test.gd` (SPOT=x,z / DRIVE=race_id), capturas `_shot_traffic.gd`.
- Pendiente antes de C (tráfico): quedan conectores del GPS sin asfalto (90 en el área jugable, 17 de más de 30 m; `close_gaps` ya pavimenta los que se pueden manejar). La Costera del Sur ya está unida con asfalto. También: islas cortas de calles muy empinadas en San Lucero (la mayor 0.25 km) y el corte de 30–50 m de la Costera del Sur bajando al mar (ya existía).
- 69 carros (serie "Low poly model" de DanielZhabotinsky, CC BY, nombres propios): `tools/cars/cars.json` → `tools/cars/build_cars.py` (descarga, `prep_car.py` con bpy, texturas compartidas en `assets/models/cars/shared/`) → `assets/data/cars.json`. Fotos de tarjetas: `tools/cars/render_thumbs.gd`. Física desde la ficha: `CarTuning`.
- Giros: Común 50 %, Raro 28 %, Épico 14 %, Legendario 6.5 %, Mítico 1.5 % (`CarGacha`); 1,500 CR o giro gratis; repetido regresa la mitad. Secretos fuera de los giros.
- Secretos (etapa D): Ocelote de Obsidiana (borde del cráter del volcán, quieto 10 s), Fantasma del Kiosco (3 vueltas derrapando al kiosco de San Lucero sin chocar), Relámpago en Reversa (1 km de reversa sin chocar ni parar).
- D — Hecho (pedido "agrega las misiones y haz el juego más vivo"):
  - Fama y combos (`scripts/progress/`, `SkillHud`, `GameFeed`): cadena de habilidades estilo Horizon (derrape, casi choque con el tráfico, salto, a fondo > 170 km/h, letreros); multiplicador hasta ×10, se cobra tras 3 s sin habilidad (Fama + 10 % en CR) y se pierde con un choque (`CarController.crashed`). Niveles de Fama (`SaveManager.add_fame`, 3,000 + 750 por nivel) dan 1 giro gratis. Eventos descubiertos a 170 m (+100 Fama, "Nuevo evento descubierto").
  - Retos del mapa (`tools/world/build_challenges.py` → `assets/world/challenges.json`, `scripts/challenges/`): 5 radares en las rectas más largas, 3 zonas de velocidad, 4 zonas de derrape, la Escalera al Cielo (subida al volcán, 3,480 m), 3 rampas de salto en terracerías rectas, 20 letreros de bonus, 3 graneros con un carro clásico adentro (se va al garage) y 4 miradores; 3 estrellas por reto, cada estrella nueva paga Fama y CR. Se arman al acercarse (650 m) y se quitan lejos. Sin aceptar: se manejan y cuentan (menos durante carreras y misiones). Texturas Poly Haven `weathered_plank_siding` y `rusty_corrugated_iron`.
  - Misiones de historia (`tools/world/build_missions.py` → `assets/world/missions.json`, `scripts/missions/`): El Primer Día (Mariana, junto al festival: 100 km/h, frenar en el círculo, derrapar, regresar), El Mecánico (Lupe: 3 piezas por el valle), Entrega Urgente (paquete frágil de San Lucero a Ciudad Alta contra reloj), Taxi de Ciudad Alta (3 pasajeros, cada golpe baja la propina), Llega a Tiempo (de Tlacotal a la boda en la iglesia de San Lucero). Una abre la siguiente; los tiempos salen de la distancia real por carretera. Tarjeta ACEPTAR/RECHAZAR (`RaceOfferCard` con texto propio), diálogos como subtítulos (`MissionHud`), ruta GPS al objetivo, falla con REINTENTAR/SALIR, el menú de pausa reinicia o sale (grupo `activity`). Los eventos que estaban fuera del área se movieron a lugares dentro.
  - Secretos (`SecretHunts`): los 3 de arriba, con avisos de progreso en el kiosco y en reversa.
  - Fantasma (`RaceGhost`): se graba tu carro en cada carrera; el mejor tiempo se guarda en `user://ghosts/<carrera>.ghost` y en la siguiente corre un carro transparente con ese recorrido.
  - Carreras nuevas (`build_races.py`): Sprint de la Sierra y Bajada del Mirador (Ribera Sur, del lago al mirador), Brecha del Río y Ruta de los Magueyes (tierra), Carrera de Leyenda (un solo rival muy rápido, "La Leyenda"; se abre al ganar 3 carreras de asfalto: `RaceManager.is_locked`/`race_unlocked`).
  - Pruebas locales: `tools/_skill_test.gd`, `_chal_test.gd` (ONLY=tipos), `_mission_test.gd`, `_race_test.gd` (RACE=id, LOCK=1).
- Skins universales (`CarSkins`): se compran una vez, sirven en todos los carros; libreas en el shader de pintura por espacio del carro (franjas, dos tonos, línea, degradado, carbono, flamas, camuflaje, cuadros) y acabados (metálico, brillante, mate, satinado, perlado, cromo).

## Mundo vivo: sonido, día y noche, clima, festival (hecho)
- **Sonido** (`AudioManager` autoload, `scripts/audio/`): motor por capas según RPM y carga (`EngineSound`, 6 familias en `assets/audio/engine/`, hechas con `tools/audio/build_engines.py`), llantas, viento, choques, claxon (H), radio con 7 canciones (N siguiente, B apagar), ambiente según lugar y hora (`Ambience`), carros cercanos. Volúmenes en Ajustes. El audio no va en Git LFS.
- **Día y noche** (`DayNight`, cielo propio `sky.gdshader` con nubes que se mueven, sol, luna y estrellas; valores por hora en el inspector) y **clima** (`Weather`: despejado, nublado, lluvia, tormenta, neblina). Globales de shader: `night_glow`, `wetness`, `rain_amount`. El piso mojado brilla, tiene charcos y agarra menos. Un evento puede fijar hora y clima con `DayNight.hold()` / `Weather.hold()`.
- **Luces**: faroles (`StreetLamps`, 1,499), faros y calaveras (`CarLights`), ventanas encendidas de noche.
- **Rebobinar** (R / Y, `Rewind`), regresar a la calle (T), cosas de la calle que salen volando (`StreetProps`), rescate si caes al agua o fuera del mapa (`WorldGuard`).
- **Tierra lejana** (`FarLand`): el terreno sigue más allá del área jugable hasta el horizonte; donde se acaban los caminos hay barreras y letrero de obra (`ClosedRoads`, datos en `road_ends.json`).
- **Festival Horizonte** (`scripts/world/festival/`, sitio en `tools/world/build_festival.py`, después de `build_godot_world.py`): es la salida del jugador. Modelos **propios** hechos por código con Blender (`tools/festival/kit.py`, `build_models.py` → `assets/models/festival/`): colores por vértice con sombras horneadas; el nombre del material ("solid", "cloth", "light", "wood", "concrete", "screen") lo cambia `KitMaterials` por los shaders del juego. Letras gigantes a la entrada de cada pueblo (`build_landmarks.py`), globos aerostáticos, fuegos artificiales de noche.
- **Pasto 3D** (`Grass`, `grass.gdshader`): dos anillos alrededor de la cámara; el shader lee los mapas del terreno (altura, pintura, `grass_mask.bin` de `tools/world/build_grass_mask.py`), se mueve con el viento y se aplasta bajo el carro. En calidad Baja solo queda el anillo lejano.
- **Carro**: sombra de contacto y rines borrosos (`CarDetail`), chispas y llama del escape (`CarSparks`), polvo en terracería y agua en piso mojado (`CarFx`), bordes de pantalla borrosos a alta velocidad (`SpeedBlur`).
- **Nunca cargar escenas con materiales en otro hilo** (`ResourceLoader.load_threaded_request` de carros, edificios, etc.): en Godot 4.7 se puede trabar para siempre con la compilación de un shader (pasó al acercarse a una carrera). Se cargan en el hilo principal, una por cuadro. Texturas sueltas sí pueden ir en otro hilo.
- Después de regenerar el mundo (`build_godot_world.py`): ver el orden de scripts en "Rediseño visual".

## Rediseño visual estilo Horizon (hecho; pedido "make it look like forza horizons")
- **Casas propias**: ya no quedan casas europeas ni americanas en los pueblos. `tools/buildings/build_casas.py` hace 200 casas mexicanas (colonial, tejado, popular, villa) del mismo tamaño que las de antes; `build_iglesias.py` hace la parroquia, la capilla, los palacios y el quiosco (se corre después: agrega a `casas.json`). Un solo material (`casa.gdshader`): el color por vértice dice de qué es cada cara (`COLOR.r*15` material, `COLOR.g*7` variante, `.b` sombra, `.a` azar) y cada copia trae su color y semilla (`TownModels._casa_look`; los edificios de plaza llevan el suyo en `look`). `tools/world/restyle_houses.py` las cambia en `area_a.json` (repetible); también quita las casas del asfalto (`clear_roads`; revisar con `tools/world/check_buildings_on_roads.py`) y deja abierta la Plaza Mayor alrededor del quiosco (`open_plaza`: se puede dar la vuelta derrapando para el secreto). Los modelos viejos siguen en `assets/models/buildings/` porque `build_godot_world.py` usa sus medidas; solo 18 se ven en el juego (torres de Ciudad Alta y el mercado).
- **Suelo** (`terrain.gdshader`): 12 texturas nuevas empacadas con `pack_terrain_textures.py`, manchas de pasto verde y dorado (iguales en `grass.gdshader`), roca triplanar con estratos en los cortes. Tierra lejana con bosques y playas (`far_land.gdshader`).
- **Calles**: asfalto sin grietas grandes (`clean_asphalt.py` → `assets/textures/road_clean/`).
- **Árboles propios** con flores: jacaranda, tabachín, huizache, bugambilia (`build_trees.py` → `prep_plant.py` con `even` → `build_library.py`); `plant_roadsides.py` los siembra junto a las carreteras (repetible; `vegetation.wild` guarda cuántas plantas había antes).
- **Papel picado** sobre las calles de los pueblos: `build_garlands.py` → `garlands.json`, `StreetGarlands`.
- **Carro**: reflejos del cielo y del entorno (`car_env.gdshaderinc`, globales `env_*` que pone `DayNight`), vidrios (`car_glass.gdshader`), placas propias. Faros: la proyección de dos haces solo existe con sombra (Godot no proyecta nada sin ella: la calle quedaba negra), así que va en calidad Alta; en Baja y Media es un cono sencillo más fuerte (`CarLights.apply_quality`, grupo `quality`).
- **Modelos propios de la calle** (`tools/festival/build_street.py`): banca de hierro de plaza (`assets/models/props/own/`, asiento a 45 cm; `restyle_houses.py` la pone en lugar de la banca de Poly Haven, que era una repisa), microbús, camión de redilas con naranjas y letrero de taxi. Los vehículos usan los nombres de los carros (Body, Wheel_FL…, Paint, glass, HeadLight, TailLight), así que `CarModel` los maneja igual.
- **San Lucero** empedrado en todo el centro (`old_town` en `road.gdshader`), la Plaza Mayor con cuatro jacarandas y bancas hacia el quiosco. El secreto del kiosco pide 220 puntos de derrape por vuelta; mientras das vueltas el tráfico no pasa por ahí (`Traffic.keep_out`; en la persecución del ladrón solo queda 35 % del tráfico, `Traffic.thin_out`) y las bancas están a 20 m (a 17 m se chocaba con ellas).
- **HUD**: tacómetro dibujado (`Tachometer`), teclas de ayuda solo en las 3 primeras partidas.
- **Texturas**: todo lo que se ve en el mundo 3D debe llevar mipmaps y compresión de VRAM. Godot solo lo pone solo cuando ve la textura en el editor 3D, y este mundo se arma por código: correr `python3 tools/fix_texture_imports.py` después de agregar texturas o modelos (234 no lo tenían: hojas y calles que brillaban y ~4 veces más memoria).
- **Historia, capítulo 2** (`build_missions.py`, `build_story.py`, `mission_chase.gd`, `mission_flyer.gd`): carreras contra una avioneta y contra un ladrón, amanecer, cometa, la Gran Noche.
- **Zonas de derrape y de velocidad**: se manejan en los dos sentidos (de bajada se derrapa mucho mejor); la subida al volcán solo de subida. El texto "sentido contrario" no se usa en ningún lado (pedido del usuario).
- **Revisión de calles**: `tools/_holes.gd` (local) recorre todas las calles cada 3 m: 102,980 puntos sin un solo hoyo; en los carriles solo hay carros estacionados y obras.
- **Cielo**: nubes con volumen y luz del sol (`tools/world/render_clouds.py` → `assets/textures/sky/`), neblina azul a lo lejos. MSAA 2x solo en calidad Alta. En Ajustes hay un interruptor "Imagen suave (MetalFX)", apagado de inicio y solo en Metal: no se ha probado en la Mac.
- **Orillas de las calles**: `tools/world/smooth_roads.py` suaviza las curvas y escribe `road_map.bin` (distancia a la calle), que leen `terrain.gdshader`, `road.gdshader` y `grass.gdshader` para el acotamiento de grava y las huellas en las terracerías.
- **Ocotes y encinos propios** (`tools/vegetation/build_forest.py`, después `prep_plant.py` y `build_library.py`): reemplazan los pinos de Sketchfab.
- **Volcán**: cráter de verdad (`tools/world/shape_volcano.py`), nieve por las cañadas y ceniza oscura (`terrain.gdshader`, grupo del volcán), rocas de lava arriba de 640 m (`Roadside.lava_height`).
- **Agua** (`tools/world/fit_water.py`): el lago está a 26.8 m (antes 42 m: quedaba como un muro de agua sobre los techos de Tlacotal), con fondo y orilla de arena; los arroyos pasan por debajo de las calles. `water.gdshader` lleva espuma en la orilla. También corrige el lago en `cache.npz`, así que después hay que correr `build_zones.py`, `paint_atlas.py` y `build_far_land.py`.
- **Orilla de pescadores en Tlacotal** (`LakeShore`, `shore.json` de `tools/world/build_shore.py`, modelos propios de `tools/festival/build_lake.py`): 3 muelles por los que cabe el carro, lanchas que se mecen, palapas, redes y gente platicando.
- **Entrada al juego** (`scripts/ui/arrival.gd`, clase `Arrival`; la crea `valle_alto.gd` si `GameManager.arriving`): la primera vez, 4 tomas de cámara (volcán, Costera del Sur con carros, San Lucero, festival; 24 s); después solo una bajada de 4.6 s. Cualquier tecla la salta. Dato guardado: `arrived`. Prueba local: `tools/_arrival.gd` (FULL, KEY, DRY).
- **Orden después de `build_godot_world.py`**: `smooth_roads.py`, `shape_volcano.py`, `fit_water.py`, `build_zones.py`, `paint_atlas.py`, `restyle_houses.py`, `build_races.py`, `build_missions.py`, `build_festival.py`, `paint_gardens.py` (pasto en la plaza y frente a las iglesias), `build_roadside.py`, `build_landmarks.py`, `build_shore.py`, `build_far_land.py`, `build_grass_mask.py`, `plant_roadsides.py`, `build_garlands.py`. (`paint_atlas.py` otra vez al final si cambiaron las casas.)

## Misiones y carreras (100 ideas)

### Sistemas necesarios (construirlos en este orden)
1. Checkpoints + cronómetro + inicio/fin (sirve para casi todas las carreras).
2. Radar de velocidad, zona de velocidad, zona de derrape, salto largo (retos de puntuación).
3. Fantasma de mejor vuelta y guardado de récords. — Hecho (1, 2 y 3; también 4, 5 y 6 en parte: retos y misiones de historia).
4. Eventos repartidos en el mapa (marcador, entrar y empezar) + condiciones (hora del día, clima).
5. Rivales IA siguiendo la línea de carrera.
6. Misiones con historia (objetivos, diálogos simples, entregas, pasajeros).
7. Modos especiales (policía, infectado, rey de la colina, etc.).

### Prioridad de implementación
- Etapa 3 (primeras): 1, 2, 23, 26, 27, 43.
- Etapa 4 (pueblo): 11, 33, 61, 62, 63, 65, 68.
- Etapa 5 (eventos en el mapa): 3, 4, 13, 18, 24, 25, 31, 32, 44, 45, 46, 75, 76.
- Etapa 6 (día/noche y clima): 5, 6, 7, 16, 20, 22, 73, 74, 77, 97.
- Etapa 7 (IA, historia y modos): todas las demás.

### Asfalto
1. Circuito del Pueblo – 3 vueltas por calles empedradas entre casas de colores.
2. Sprint de la Sierra – de la base de la montaña al mirador.
3. Bajada del Mirador – mismo camino cuesta abajo, curvas cerradas.
4. Autopista a Fondo – recta larga, gana la mayor velocidad.
5. Carrera al Atardecer – solo disponible con el sol bajo.
6. Medianoche en el Pueblo – circuito nocturno con faros y farolas.
7. Carrera bajo la Lluvia – asfalto mojado, menos agarre.
8. Vuelta Completa – recorre todo el mapa.
9. Eliminación – cada vuelta sale el último.
10. Salida en Reversa – arrancas último.
11. Circuito de la Plaza – vueltas cortas alrededor del kiosco.
12. Gran Final – se desbloquea al ganar todas.

### Tierra y rally
13. Rally del Bosque – tierra entre pinos.
14. Brecha del Río – cruzas el río varias veces.
15. Rally de Polvo – el polvo reduce la visibilidad.
16. Lodo y Lluvia – tierra mojada y resbalosa.
17. Cross Country – solo checkpoints, tú eliges la ruta.
18. Subida a la Antena – terracería empinada a la cima.
19. Saltos del Cerro – carrera con brincos grandes.
20. Rally Nocturno – tierra de noche con neblina.
21. Ruta del Rancho – entre cercas, establos y campos.
22. Contra la Tormenta – la lluvia empieza a mitad de carrera.

### Contrarreloj y desafíos
23. Radar de Velocidad – pasa a la mayor velocidad posible.
24. Zona de Velocidad – mejor velocidad promedio en un tramo.
25. Salto Largo – se mide la distancia del salto.
26. Zona de Derrape – puntos por derrapar.
27. Contra tu Fantasma – vence tu mejor tiempo.
28. Vuelta Perfecta – sin tocar nada ni salirte.
29. Sin Frenos – termina sin usar el freno.
30. Cronómetro en Reversa – cada checkpoint suma segundos.
31. Escalera al Cielo – sube la montaña en menos de X minutos.
32. Slalom de Conos – esquiva conos.
33. Derrape en la Plaza – gira alrededor del kiosco.
34. Precisión – estaciónate exacto en un cuadro.

### Exhibiciones especiales
35. Carro contra Tren.
36. Carro contra Avioneta.
37. Carro contra Motos.
38. El Cometa – persigue una luz hasta donde cae.
39. Desfile del Pueblo – carrera en fiesta con papel picado y cohetes.
40. Carrera de Leyenda – rival "famoso" muy rápido.
41. Escape del Volcán – baja la montaña con ceniza cayendo.
42. Persecución al Atardecer – helicóptero con cámara de película.

### Exploración y coleccionables
43. Graneros Olvidados – carros abandonados escondidos para restaurar.
44. Letreros de Bonus – rómpelos por todo el mapa.
45. Miradores – llega a los puntos más altos.
46. Desafío de Foto – foto de tu carro en un lugar específico (usa Modo Foto).
47. Ruta Turística – recorre los lugares más bonitos.
48. Caminos Secretos – descubre todas las carreteras.
49. Cazar al Rival – alcanza un carro que aparece al azar.
50. Tesoro Escondido – sigue pistas con fotos.

### Historia
51. El Primer Día – tutorial de manejo.
52. Entrega Urgente – paquete sin dañarlo.
53. Taxi del Pueblo – pasajeros sin chocar.
54. El Mecánico – consigue piezas por el mapa.
55. Rival del Barrio – serie de carreras hasta la final.
56. Prueba de Manejo – derrapar, frenar y saltar para entrar al festival.
57. Escolta – protege a un carro hasta su destino.
58. Llega a Tiempo – llega a una boda o fiesta antes de que empiece.
59. Doble Carro – misma carrera con deportivo y con 4x4.
60. El Festival – todas las carreras del festival en una noche.

### Pueblo y ciudad
61. Callejones – calles donde apenas cabe el carro.
62. Mercado – entre puestos sin chocar.
63. Subida de Escaleras – calles empinadas de piedra.
64. Ruta de las Iglesias – pasa por todas en orden.
65. Mañana de Tianguis – calles bloqueadas, busca otra ruta.
66. Semáforos en Verde – llega antes de que cambien.
67. Hora Pico – carrera con mucho tráfico.
68. Sin Tocar Banquetas – si subes a la banqueta, pierdes.
69. Puente Viejo – crúzalo antes de que lo cierren.
70. Callejón sin Salida – encuentra la salida del laberinto.

### Naturaleza
71. Cascada – carrera a una cascada escondida.
72. Orilla del Lago – circuito alrededor de un lago.
73. Niebla de la Sierra – visibilidad casi cero.
74. Amanecer en la Cima – llega antes de que salga el sol.
75. Ruta de los Magueyes – tierra entre campos de agave.
76. Barranca – camino junto a un precipicio.
77. Bosque Nocturno – solo faros y luciérnagas.
78. Playa – carrera sobre arena (si se amplía el mapa).
79. Cañón – entre paredes de roca.
80. Desierto – recta larga con distorsión por calor.

### Modos diferentes
81. Infectado – si te tocan, te infectas.
82. Rey de la Colina – quédate más tiempo en la cima.
83. Rompe Todo – destruye objetos en un minuto.
84. Persecución Policiaca – escapa (o persigue).
85. Carrera de Seguimiento – no pierdas de vista a un carro.
86. Combustible Limitado – recoge gasolina.
87. Sin Mapa – solo letreros del camino.
88. Carro Equivocado – gana en asfalto con camioneta vieja.
89. Relevo – cambias de carro a mitad de carrera.
90. Atrapa la Bandera – lleva banderas a tu base.

### Habilidad
91. Derrape en Equipo – junto a un carro IA sin chocar.
92. Tren de Derrapes – encadena derrapes en toda la montaña.
93. Saltos Combinados – 3 saltos seguidos sin chocar.
94. Aterrizaje Perfecto – cae en una zona marcada.
95. Velocidad Máxima – alcanza la máxima del carro.
96. Recorrido Limpio – todo el mapa sin choques.
97. Calles sin Faros – solo luz de farolas.
98. Máximo Rebase – rebasa a 20 carros.
99. Reto del Mecánico – carro dañado (menos potencia, dirección chueca).
100. Leyenda del Festival – asfalto, tierra, saltos, derrapes y noche juntos.

## Herramientas a crear
- EditorScript que importe una carpeta de Poly Haven (diffuse, nor_gl, arm) y genere automáticamente un `ORMMaterial3D` `.tres`.
- Herramienta para colocar vegetación sobre el terreno con reglas (pendiente, distancia a la carretera).

## Legal
- No usar marcas, logos ni modelos de carros reales sin licencia. Carros genéricos o diseños propios.
- Revisar la licencia de cada asset; Poly Haven es CC0.
