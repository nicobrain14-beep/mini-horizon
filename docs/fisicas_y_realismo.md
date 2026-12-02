# Física y realismo: la lista completa

✅ = ya está en el juego · 🔜 = lo siguiente que se hace · el resto, en orden de prioridad dentro de cada sección.
Regla: todo se mide en la Mac (FPS, memoria, draw calls) antes y después; si algo cuesta mucho se busca una
versión más barata que se vea parecida.

## A. Física del carro (60)
1. ✅ Carro propio sobre RigidBody3D con Jolt (120 pasos por segundo)
2. ✅ Suspensión por rueda con rayos: resorte, amortiguador de compresión y de rebote
3. ✅ Barra estabilizadora (anti-roll)
4. ✅ Masa y centro de masa ajustables
5. ✅ Motor con curva de torque, ralentí, línea roja, freno de motor
6. ✅ Caja de cambios con relaciones, diferencial final y tiempo de cambio
7. ✅ Tracción trasera / delantera / integral
8. ✅ Frenos y freno de mano
9. ✅ Dirección que se reduce con la velocidad
10. ✅ Agarre lateral y longitudinal de llantas con ángulo de deslizamiento pico
11. ✅ Agarre por superficie (asfalto, mojado, tierra, pasto)
12. ✅ Derrape controlable (patada de derrape, ángulo máximo)
13. ✅ Control de tracción y de estabilidad
14. ✅ Resistencia del aire (arrastre), resistencia al rodamiento, carga aerodinámica
15. ✅ Inclinación de la carrocería en curvas, frenadas y aceleraciones
16. 🔜 Transferencia de peso real entre ejes al frenar y acelerar (más agarre adelante al frenar)
17. 🔜 Curva de agarre de llanta tipo "Pacejka" simplificada (pico y caída suave)
18. 🔜 Combinación de agarre: frenar y girar a la vez reduce el agarre disponible
19. Diferencial autoblocante (bloqueo ajustable)
20. Temperatura de llantas (frías agarran menos al inicio)
21. Desgaste de llantas en carreras largas
22. Presión de llantas
23. Frenos que se calientan (fading) en bajadas largas
24. ABS opcional
25. Embrague y patinar llantas al arrancar (launch control)
26. Turbo con retraso y silbido
27. Limitador de revoluciones con corte
28. Rebufo (slipstream) detrás de otro carro
29. Efecto suelo/downforce que crece con la velocidad al cuadrado
30. Viento lateral en puentes y autopista
31. Aquaplaning en charcos con lluvia
32. Agarre que cambia con la temperatura del asfalto
33. Topes y baches que sacuden la suspensión
34. Saltos: el carro vuela con física real y aterriza con rebote
35. Control en el aire (girar un poco el carro en saltos largos)
36. Volcaduras realistas y reinicio rápido (tecla R)
37. Golpes contra paredes con rebote y pérdida de velocidad según el ángulo
38. Fricción carro-pared (raspar la barrera)
39. Inercia de las llantas (girar en el aire, frenar en el aire)
40. Deformación visual por choque (abolladuras en la carrocería)
41. Piezas que se caen: defensa, espejos, cofre (con física)
42. Vidrios que se estrellan
43. Daño mecánico opcional: menos potencia, dirección chueca
44. Humo del motor dañado
45. Chispas al raspar el piso o paredes
46. Peso de pasajeros/carga (misiones de entrega)
47. Remolque (jalar algo con física)
48. Mojarse: el carro se ve mojado y gotea después de la lluvia
49. Barro que se pega a las llantas y carrocería
50. Polvo que se levanta al pasar por tierra
51. Huellas de llantas en tierra, arena y lodo
52. Marcas de derrape en asfalto que se quedan un rato
53. Llantas que se deforman un poco con el peso
54. Vibración del volante/control según la superficie
55. Sonido de llantas según el deslizamiento
56. Sonido del motor por capas según RPM y carga
57. Escape que truena al cambiar o soltar el acelerador
58. Transmisión con sonido al cambiar
59. Viento que suena más fuerte con la velocidad
60. Cámara con inercia (se atrasa un poco al acelerar, se adelanta al frenar)

## B. Física del mundo (45)
61. ✅ Terreno con colisión (sin complementos, por pedazos)
62. ✅ Gravedad real (9.8 m/s²)
63. ✅ Edificios (con su forma real: paredes, portales, esquinas), postes, árboles y carros estacionados con colisión
64. ✅ Personas que salen volando como muñeco de trapo y se levantan
65. 🔜 Objetos que se pueden tumbar: conos, botes, cajas, bolsas, sillas (física al tocarlos)
66. 🔜 Postes y señales que se doblan o caen al chocarlos fuerte
67. Carros estacionados que se mueven al chocarlos (con física, no fijos)
68. Bardas y cercas que se rompen
69. Cristales de tiendas que se rompen
70. Puestos del mercado que se derrumban
71. Agua: el carro se frena y flota un poco al entrar; olas al pasar
72. Salpicaduras en charcos y ríos
73. Viento que mueve árboles, pasto, banderas, papel picado y ropa tendida
74. Hojas y basura que vuelan al pasar rápido
75. Polvo en el aire en zonas secas
76. Lluvia con gotas que rebotan en el piso
77. Nieve en el volcán (resbala)
78. Lodo profundo que atasca
79. Arena que frena
80. Pendientes donde el carro resbala si no tiene tracción
81. Rocas que ruedan al golpearlas
82. Troncos que se mueven
83. Puentes con física al cruzar (vibran)
84. Rampas y saltos marcados
85. Barreras de concreto pesadas (no se mueven)
86. Barreras de plástico de obra (se mueven)
87. Llantas apiladas en circuitos (absorben el golpe)
88. Tráfico que frena y esquiva
89. Peatones que se apartan (✅), caen (✅), esperan en la banqueta si viene un carro (✅), se hacen a un lado al cruzarse (✅) y voltean a ver un choque (✅)
90. Animales que cruzan en el campo
91. Pájaros que vuelan al acercarse
92. Banderas con tela que ondea
93. Cables entre postes que se balancean
94. Columpios y juegos que se mueven al chocar
95. Fuegos artificiales en el festival
96. Humo de puestos de comida
97. Vapor de alcantarillas
98. Hojas que caen de los árboles
99. Nubes que se mueven con el viento
100. Olas en la costa
101. Reflejos del agua que se mueven
102. Péndulo/campana de la iglesia que suena a la hora
103. Puertas de cochera que se abren
104. Semáforos que funcionan con ciclo
105. Día y noche con el sol moviéndose (sombras que cambian)

## C. Gráficos y realismo visual (60)
106. ✅ Texturas reales escaneadas (Poly Haven) en piso, asfalto, empedrado, banquetas
107. ✅ Cielo HDRI real, sol con sombras en cascada, niebla de distancia
108. ✅ 114 edificios reales de Sketchfab con texturas, a escala real (pisos de ~3 m, puertas de ~2.2 m junto a persona y carro)
109. ✅ Props de calle reales (faroles, hidrantes, árboles, jardineras, carros, mesas de café, sillas de plástico, carritos de comida, tanques de gas, bancas con bote…)
110. ✅ Calles con cebras, desgaste de llantas, ciclovía, banquetas de losa
111. 🔜 Más texturas de piso por zona (decenas, no miles: cada una cuesta memoria) y mezcla por pendiente/altura/humedad
112. 🔜 Pasto en 3D que se mueve con el viento cerca del carro
113. 🔜 Bosques con árboles reales instanciados (pinos, encinos) con distancia de dibujo
114. Rocas y piedras sueltas en el campo
115. Flores y arbustos por zona
116. Decals: manchas de aceite, grietas, parches, basura en el piso
117. Charcos con reflejo después de la lluvia
118. Asfalto mojado con reflejos (SSR)
119. Reflejos en la pintura del carro (ReflectionProbe que sigue al carro)
120. Pintura con clearcoat y escamas metálicas
121. Faros y calaveras con brillo, luces de noche (SpotLight3D)
122. Ventanas que se iluminan de noche
123. Farolas con luz real de noche
124. SSAO (sombras de contacto entre objetos)
125. Iluminación global (SDFGI) si alcanza en la Mac
126. Glow suave en luces y sol
127. Tonemap AgX/ACES con exposición automática
128. Profundidad de campo en Modo Foto
129. Desenfoque de movimiento barato a alta velocidad
130. Desenfoque de llantas al girar rápido
131. Partículas: polvo, humo de derrape, chispas, salpicaduras, hojas
132. Calor que distorsiona el aire en el desierto
133. Niebla de altura en la sierra al amanecer
134. Rayos de luz entre árboles (volumétrica si alcanza)
135. Nubes volumétricas (Sky3D si funciona sin admin) o cielo pintado de alta calidad
136. Lluvia y tormenta con relámpagos
137. Agua con olas, espuma en la orilla y profundidad
138. Ríos con corriente
139. Montañas lejanas con detalle (imposters)
140. LOD automático para todo lo lejano
141. Sombras de nubes moviéndose en el piso
142. Suciedad en la parte baja de las paredes
143. Grafitis y carteles en paredes
144. Letreros de tiendas con nombres inventados
145. Cables de luz entre postes
146. Tinacos y antenas en azoteas
147. Ropa tendida en las casas
148. Macetas y plantas en balcones
149. Personas con ropa variada y animaciones (✅ ~300 animaciones)
150. Tráfico de carros genéricos
151. Animales: perros, gatos, palomas, vacas
152. Pájaros volando
153. Festival con escenario, carpas, puestos, papel picado y luces
154. Mercado/tianguis con lonas de colores
155. Iglesias, kiosco, plaza (✅ San Lucero)
156. Carreteras de montaña con barreras de metal y señales
157. Puentes reales sobre ríos
158. Faro en la costa
159. Ranchos con cercas y graneros
160. Campos de maguey y cultivos en 3D
161. Ciudad Alta con rascacielos y avenidas (pendiente de ampliar el área)
162. Suavizar las paredes de cerro casi verticales del terreno
163. Modo Foto con cámara libre y calidad máxima
164. Repeticiones con cámaras de TV
165. Cámara de cofre e interior

## D. Herramientas y fuentes (cómo se consigue todo)
- Texturas: Poly Haven, ambientCG (CC0); se preparan con `tools/world/pack_terrain_textures.py` y `tools/buildings/`.
- Modelos: Sketchfab (CC BY / CC0, con crédito en `CREDITS.md`), Poly Haven, Kenney, Quaternius; CGTrader/TurboSquid
  si el usuario compra y sube a la carpeta de Drive.
- Blender (en la nube, sin pantalla): escala real, frente hacia +Z, menos polígonos, texturas a 1K, LOD.
- Godot 4.7 + Jolt; sin complementos que macOS bloquee (la cuenta de la Mac no tiene permisos de administrador).
- Sonido: Freesound.org (licencia de cada uno en `CREDITS.md`).
