# Ciudad de referencia

`reference/` guarda lo que se sacó del modelo 3D de una ciudad real (fotogrametría, que el usuario compartió;
no se usa en el juego, solo como guía para que la ciudad se sienta humana):

- `layout.npz`: relieve del piso (cada 4 m), altura de los edificios y zona construida (cada 2 m).
- `streets.json`: calles rectas con su ancho, cruces y tramos (el grafo para el GPS).

Cómo se hizo (scripts de una sola vez, no hace falta repetirlo): una "radiografía" desde arriba del modelo
(un rayo por metro), el piso por apertura morfológica, las calles como corredores abiertos entre edificios
por cada dirección de la cuadrícula, unidas en calles completas y cortadas en los cruces.

`build_city_world.py` arma un mundo de prueba solo-ciudad con esos datos (`WORLD=world_city`).
Pendiente: llevar este trazo a Ciudad Alta dentro de Valle Alto (girado hacia la bahía).
