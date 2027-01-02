# Diseño vigente: «Cielo»

Aprobado por Ángel el 21/12/2026. Medidas, textos y comportamiento exactos: `docs/design-research/2026-12-21-cielo/`
(`PLAN.md` manda sobre `prototipos/`; `capturas/` enseña parte de las pantallas). Los editores de bloque y captura salieron de
`docs/design-research/2026-12-21-editores/`.

**Para qué.** Un segundo cerebro simple: apuntar al momento, ver el día, reajustarlo sin esfuerzo, no olvidar nada y medir lo
trabajado. Si algo no se usa casi a diario o añade un concepto que aprender, no entra: nada de ajustes nuevos, rachas,
paneles, etiquetas ni IA dentro, salvo la que separa lo que dice («Recordar», abajo).

1. **Siempre oscuro.** Fondo `#000`, tinta `#F5F5F7`, secundario `#98989D`, superficies y eventos de otros `#1C1C1E`.
2. **El color es la hora** (`DayColor`). Hecho: relleno. Previsto: contorno de 1 px y título del color de la hora en que empieza, con un 16 % de él detrás: un solo tono (votado, 24/12/2026).
   En la semana la hora va siempre bajo el título; si solo cabe una línea, delante. Si no cabe sin cortar el título, no sale. Detrás de la hora, el proyecto, si cabe entero. De lo ajeno, lo que está por venir se lee en blanco y lo pasado, en gris.
   Pasado sin medir: contorno `#48484C` y «Lo hice», con «Mover a 17:00» al lado: el primer hueco (`DayGaps.later`). El color no dice tipo, proyecto ni calendario.
3. **Bloque en marcha.** Se llena de arriba abajo hasta ahora, con halo suave y cuenta atrás grande si mide ≥ 96 pt (84 en el día del Mac); +15 min,
   Pausar y Terminar. El nivel nunca corta el texto, salvo en la semana un nombre que llena él solo el bloque: se lee en dos tintas antes que con «…». En el día, el color baja sin huecos desde arriba aunque empieces tarde. Las tareas conservan su posición. Al pausar, el color intenso se detiene y el reloj muestra «En pausa · 05:32». El relleno se atenúa y permanece continuo, con el borde entre tareas. Las pausas de menos de cinco minutos se marcan en el lateral izquierdo (5 pt). Desde cinco minutos ocupan su propio espacio gris entre tramos. Al pulsarlas se pueden nombrar o, una vez reanudada la sesión, registrar como trabajo independiente. La continuación conserva las tareas, el reloj y el final previsto según el tiempo restante. «Seguir» se destaca y recupera la cuenta atrás. En el día, en el Mac y en el iPhone (votado, 24/12/2026), el nombre, las horas, la cuenta
   atrás y los botones van en una zona propia, con el tinte suave de lo previsto. El color solo cubre lo que ha pasado de verdad: cuando llega al final de esa zona, la llena de una vez y sigue bajando; si el bloque no da para más (en el iPhone, ≤ 108 pt) o, en el iPhone, comparte sus horas con otro, va entero de su color.
   Cada bloque dice bajo su título cuándo es, y lo hecho, además, cuánto llevó; en el iPhone, a la derecha, nada. Si ahí solo cabe un renglón, va detrás del título, y en el que está en marcha, lo que queda; el nombre va siempre antes. Un bloque mide lo que dura: si hay alguno corto,
   ese día las horas son más altas (`HourScale`).
4. **Mover o estirar empuja** a los siguientes (`DayPush`). Reuniones y lo trabajado no se mueven; lo que no cabe vuelve a la
   lista con fecha de hoy. Un solo «Deshacer» lo devuelve todo.
5. **Huecos** (`DayGaps`): desde 30 min dicen «1 h libre» (en el iPhone solo el primero; los demás, el mismo gesto sin texto); al tocarlos se monta un bloque: se marcan varias tareas, se elige cuánto dura (pastillas de 30 min–3 h, `⌥↑/⌥↓` o borde inferior) y se pone. Un clic en una tarea solo la marca; solo «Poner bloque» (o «Empezar bloque» desde ahora) lo crea. El editor de bloques solo enseña lo que el bloque tiene (título, hora y duración, tareas elegidas y los datos que se salen de lo habitual); lo demás vive en «Más opciones ⌄».
6. **Un campo** para apuntar: sin fecha, a la lista; con día, a la lista con fecha; con hora, al calendario. Antes de guardar se
   ilumina lo entendido y se dice dónde irá.
7. **Los controles son los del sistema** (Ángel, 22/12/2026): botones, menús, casillas, interruptores, campos, fechas, popovers,
   hojas, alertas, símbolos SF, cristal y flecha del ratón. Propio solo lo que macOS no tiene: la rejilla del día y sus bloques,
   el notch y las filas de tareas. Los botones del notch los dibuja uno solo, `NotchControl`,
   con las formas del sistema: su ventana no toma el teclado y macOS pinta apagados los suyos. Lo que no se ve no se crea: un botón con borde pesa decenas de KB.
8. **Lista y Tablero** (aprobado por Ángel, 01/01/2027): las mismas tareas de dos formas, «Día» y «Tablero» (⌘1, ⌘4, o el control de arriba a la derecha). Los grupos son los de GTD (`TaskBucket`): «Siguiente», lo que ya se
   puede hacer; «En curso», lo del bloque en marcha y lo empezado sin terminar; y «Más tarde»: «Esperando», «Con fecha» y «Algún día». En el Día van en una columna, «En curso» primero y «Más tarde» plegado; en el Tablero, en tres
   columnas, y se arrastra de una a otra. En todos manda la prioridad (P1…P3, escrita delante del proyecto) y, a igual prioridad, la fecha; la tarea en marcha va siempre arriba. Una fecha futura es «Con fecha» hasta su día; si la pasa a «Siguiente», esa fecha es cuando
   vence. Trabajar en una tarea la deja «En curso». Lo que el origen no sabe decir se guarda aquí (`OrganizerState.placed`).
   Aquí el color sí dice el estado: azul, naranja y violeta en el título y la casilla. Las filas son texto sobre negro, sin tarjeta, ni logo de proyecto ni de origen; solo la tarea en marcha va rellena, y en el Tablero con su cuenta atrás y «Pausar». Sin botones, contadores ni avisos de más: los descartó.
   En el iPhone, una sola lista con los mismos grupos, pensada para el pulgar: la tarea en marcha arriba, rellena y con su cuenta atrás; se desliza a la derecha para «En curso» y a la izquierda para «Más tarde» («¿Para cuándo?», un toque). «Bloque» y «Borrar» van en la ficha y al mantener pulsado.
   La tarea sigue en la lista hasta que se marca hecha. El tiempo se cuenta por bloque, incluso si contiene una única tarea. «Preparar bloque» la deja marcada para añadir otras. En marcha, cambiar de tarea conserva la sesión. Terminar el bloque deja las tareas pendientes hasta que se marcan hechas. Los bloques admiten duración rápida (30 min–3 h) y varias tareas. Al montar un bloque, y en «Sin asignar», cada tarea va en su tarjeta `#1C1C1E`: arriba casilla (redonda para hecha; cuadrada al montar un bloque, con contorno del color de la hora y 16 % detrás al marcarla) y título a todo ancho; abajo, proyecto con su icono a la izquierda y fecha + logo del origen (Todoist, Notion o Recordatorios) a la derecha. Sin títulos al montar un bloque.
   **«Sin asignar»** (aprobado por Ángel, 29/12/2026): lo que nadie tiene en los tableros de Notion que comparte, siempre aparte de lo suyo. En el Mac, una línea fija al pie de la lista («Sin asignar 5 ›»), que la cambia en el mismo sitio; en el iPhone, un botón arriba en Tareas, donde el día tiene «Hoy». Cuenta solo lo que está por hacer; el Backlog va plegado debajo. Mismas tarjetas, con el logo del proyecto en lugar de la casilla, el título entero y «Asignarme»; no se completan ni se editan hasta que son suyas. Soltarla en una hora la asigna y pone su bloque, con un solo «Deshacer». Del Backlog pasa a «Por hacer». Si no le queda nada, su lista ofrece las tres primeras.
9. **Movimiento** solo con los muelles de `Motion`; «Reducir movimiento» lo quita. Contraste ≥ 4,5:1. Todo con teclado y VoiceOver.

Antes de crear un control, color o animación, usa los de `Shared/Motion` (`SystemControls`, `EditorKit`, `Theme`, `Motion`).
Los textos dicen qué pasó y qué hacer, en español llano, sin nombres internos.

## Recordar (aprobado por Ángel el 02/01/2027)

El papel de la app es que no se le olvide, no resolver: no pregunta ni pide que decida.

- **Un plan** ocupa uno o varios días y sale una sola vez encima de todos. Ámbar mientras le quede algo por hacer; gris si solo es para saberlo. El color no dice nada más.
- **Lo que hay que hacer para él va dentro.** En «Más tarde», los planes primero, con su nombre y sus días; después «Con fecha» y «Sin fecha». «Esperando» se lee en «Sin fecha».
- **Un campo, escrito o hablado.** El micro es un disco ámbar: encima del teclado en el iPhone, al final de «Nueva tarea» y en el campo en el Mac. Lo que dice varias cosas se reparte solo; un «Deshacer» lo devuelve como lo dijo.
- **Los avisos solo recuerdan:** «Hecho» y «Luego», que no pide día. Una mañana, un aviso como mucho. Un plan avisa 21, 7, 4, 2 y 1 días antes de lo que le falta, y el mismo día dice sus horas. Lo que no tiene fecha vuelve los domingos, de una en una.
- La única IA es la que separa lo dicho. No escribe, no aconseja y no decide.
