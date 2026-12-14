# Plan: funciones tipo Forza Horizon (propuesta, esperando aprobación)

Adaptación de las funciones de Forza Horizon 5 al juego, con nombres propios y pensando en la Mac
(A18 Pro, 8 GB). Nada de esto está hecho todavía; se construye por fases, cada una jugable y probada
antes de pasar a la siguiente. Lo que ya existe se reutiliza: carreras con rivales (`RaceSession`),
giros (`CarGacha`), garage y skins (`CarSkins`), guardado (`SaveManager`), mapa y GPS (`MapData`,
`RoadGraph`), créditos por manejar (`DriveRewards`), ayudas del carro (`CarController`: control de
tracción, estabilidad, ayuda de derrape).

## Fase 1 — Fama y progreso (la base de todo lo demás)
- **Habilidades al manejar** (como las "skills" de Horizon): derrape, rebase cerrado, salto, velocidad
  alta, casi choque, destruir cosas (macetas, conos), tramo limpio. Se encadenan en un combo con
  multiplicador; un choque pierde el combo. Texto en pantalla estilo festival.
- **Fama (XP) y niveles**: todo da fama (habilidades, carreras, descubrir lugares). Cada nivel da un giro.
- **Hazañas** (los "accolades"): lista por categorías (carreras, derrapes, exploración, coleccionables,
  colección de carros, pueblo) con premios en créditos, giros y skins. Pantalla nueva en la pausa.
- **Salón de Leyendas** (el "Hall of Fame"): 10 escalones; cada uno pide puntos de hazañas y da un premio
  grande (carro especial, skin dorada) y una placa en el festival.
- **Puestos del festival** (outposts): 3 sitios en el mapa (San Lucero, la sierra, la costa) que se abren
  con fama; sirven de viaje rápido y de garage.
- Costo: solo lógica y HUD; sin efecto en FPS.

## Fase 2 — Ayudas y rebobinar
- **Menú de ayudas** en Ajustes: ABS (nuevo), control de tracción y estabilidad (ya existen, hoy no se
  pueden cambiar en el menú), cambios automáticos/manuales, dirección asistida.
- **Línea de carrera** en el asfalto: flechas que cambian de verde a amarillo y rojo según cuánto hay que
  frenar (sale del perfil de velocidad que ya usan los rivales). Opciones: completa, solo frenadas, apagada.
- **Rebobinar** (tecla R / botón): guarda los últimos 10 s del carro, rivales y cronómetro y regresa el
  tiempo. Barato: un buffer de posiciones, sin volver a simular.
- Premio por dificultad: con menos ayudas y rivales más rápidos, más créditos (como en Horizon).

## Fase 3 — Exploración y coleccionables
- **Letreros de bonus** (44): letreros para romper por todo el mapa: fama, y descuentos en viaje rápido.
- **Graneros Olvidados** (43, "barn finds"): un rumor marca una zona en el mapa; dentro hay un granero con
  un carro abandonado que se restaura en el garage (carros que no salen en los giros).
- **Retos del camino** (23–26): radares de velocidad, zonas de velocidad, zonas de derrape y saltos largos
  con 1–3 estrellas y récord guardado.
- **Niebla del mapa y viaje rápido** (pendientes del plan del mapa): carreteras sin recorrer más oscuras;
  viaje rápido al festival, puestos, casas y eventos descubiertos.

## Fase 4 — Mundo vivo: día/noche, clima y estaciones
- **Día y noche** (etapa 6 del plan general): sol y cielo que avanzan, faros, farolas y ventanas encendidas
  de noche. Los semáforos y casas ya tienen emisión.
- **Clima**: despejado, nublado, lluvia y neblina. Lluvia con partículas GPU (barata), piso mojado por
  shader (charcos, reflejos) y menos agarre en asfalto mojado (`fisicas_y_realismo.md`). Sin niebla
  volumétrica (demasiado cara para la GPU de 5 núcleos).
- **Temporadas** semanales con la fecha real (Seca, Lluvias, Otoño, Fiestas): cambian colores de pasto y
  árboles, el clima más común y una lista de retos de la semana (la "playlist").
- Costo: medir FPS antes y después; la lluvia lleva un ajuste de calidad.

## Fase 5 — Garage: ajustes finos, casas y detalles
- **Ajuste fino del carro** (tuning): presión de llantas, alineación, barras, resortes, amortiguadores,
  altura, relaciones de caja, diferencial, frenos. Son controles en el garage sobre los valores que ya
  existen en `CarTuning`/`CarController`, con prueba en la pista de pruebas.
- **Ajustes compartidos**: cada ajuste se guarda con nombre y se puede pasar a otra persona como un código
  de texto (sin servidor).
- **Pintura de cálipers y rines**, y quitar/poner techo en los carros que lo tengan como pieza separada.
- **Casas del jugador**: 3 casas en venta en el mapa (casa de pueblo, rancho, casa en la costa); dan viaje
  rápido, garage y un bono (más fama o créditos).

## Fase 6 — Subastas
- **Casa de subastas** sin internet: vendedores del juego ponen carros (incluidos raros) que cambian cada
  día, con precio de salida, puja y "comprar ya". Los rivales pujan con reglas sencillas.
- Giros: agregar **súper giro** (3 premios a la vez) como premio de niveles altos.

## Fase 7 — Multijugador y editor de eventos (lo más grande; propongo dejarlo al final)
- **Multijugador en línea real** necesita servidores, cuentas y moderación. Propuesta para empezar:
  **fantasmas compartibles** (tu mejor vuelta como archivo que otra persona carga como rival) y tablas de
  récords locales. Más adelante, si se quiere, servidor propio (tarea pendiente de backend).
- **Editor de eventos** (como EventLab, versión ligera): elegir en el mapa salida, checkpoints sobre las
  carreteras, vueltas, hora, clima y qué carros; se guarda y se comparte como archivo.

## Orden propuesto
1 → 2 → 3 → 4 → 5 → 6 → 7. La fase 1 primero porque todo da fama y premios; la 2 hace las carreras más
justas; la 4 es la que más cuesta en rendimiento y se mide con cuidado.

## Lo que no se copia
Nombres, logos y carros reales de Forza o de marcas; música con licencia; servicios en línea de Microsoft.
