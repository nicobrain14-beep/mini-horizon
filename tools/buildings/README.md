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
