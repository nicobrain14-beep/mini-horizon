# Edificios (assets/models/buildings)

Modelos de Sketchfab (CC BY 4.0, créditos en `CREDITS.md` y en `library.json`) preparados para Godot:

1. `prep_building.py` (Blender, módulo `bpy`): junta las piezas, escala real (1 unidad = 1 m), base al centro
   en el origen, frente hacia +Z, menos triángulos, texturas máximo 1K; hace 4 vistas para revisar el frente.
2. `repack_glb.py`: vuelve a guardar las texturas en JPEG simple (Godot 4.7 no lee los JPEG con perfil ICC de Blender).
3. `glb_to_gltf.py`: .glb → .gltf + .bin + texturas sueltas (Godot las importa comprimidas y no se guardan dos veces).
4. `shrink_textures.py` y `strip_unused.py`: texturas por tipo (color 1K, relieve 512) y sin datos que nadie usa.
5. `set_texture_imports.py`: compresión VRAM y mipmaps; luego Godot reimporta.

`library.json` dice el tipo de cada edificio (colonial, barrio, house, centro, modern, church, palace, kiosk,
stall, market_hall, hacienda); `tools/world/build_godot_world.py` los acomoda en las manzanas según el pueblo.
6. `apply_scale.py`: proporciones reales. Cada edificio se midió contra una regla de 1 m con una persona de 1.75 m y
   un carro de 4.5 m (piso de 3 a 3.3 m, puerta de 2.1 a 2.5 m); la escala (y el giro, si el frente no daba a
   la calle) se aplica a los vértices del modelo y queda anotada en `library.json` (`fixed`). Correrlo dos veces
   no cambia nada. También quita los modelos que son bloques lisos sin puertas ni ventanas.
7. `pot_textures.py`: texturas de todos los modelos a lados en potencia de 2 (64 a 1024), como pide la skill
   `3d-modeling`, para que la compresión VRAM y los mipmaps funcionen mejor en la Mac.
8. `find_windows.py`: ventanas que en el modelo son solo un hueco en la pared (por dentro se veía la pared blanca
   de atrás). Encuentra cada hueco del tamaño de una ventana y guarda un vidrio para él en `glass.json`; el juego
   (`scripts/world/town_models.gd`) dibuja todos los vidrios de un pedazo como una sola malla con el shader
   `assets/shaders/window_glass.gdshader` (marco pintado, travesaño, reflejo del cielo, algunas con cortina).
   Los puestos del mercado, el kiosco y el mercado techado no se tocan (son estructuras abiertas).
9. `opaque_glass.py`: el vidrio casi transparente de algunos modelos (se veía el interior vacío) pasa a ser vidrio
   oscuro y liso, sin transparencia (además es más barato de dibujar).
