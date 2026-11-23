# Deep Work como sistema central — dirección de diseño

Estado: decisiones de Ángel del 08/11/2026, revisado tras el Council 1. Partió de 48
capturas reales de 15 apps (página privada https://claude.ai/artifact/9Zto2i6Zrq3TPW1SjABV3f)
y se simplificó tras revisar las maquetas
(https://claude.ai/artifact/LV74g5pD4CATsFuHWv49Hf). Complementa
[ORGANIZER-FEATURES.md](ORGANIZER-FEATURES.md) y
[ORGANIZER-VERIFICATION.md](ORGANIZER-VERIFICATION.md). No autoriza implementar.

## Regla general: una pantalla, sin IA dentro
- **Una sola ventana.** Columna de tareas a la izquierda y calendario como
  protagonista (estructura de Morgen). Sin barra lateral, sin panel de detalle y sin
  pantallas aparte para listas, hábitos o análisis.
- **Sin IA dentro de Deep Work (16/11/2026): organiza Gestor; T3 ejecuta.** Deep Work
  muestra las tareas y registra el tiempo. Se retiraron el chat, las sugerencias y
  propuestas con «Guardar», el servidor MCP propio, «Cerrar el día», el aviso
  «Reajustar» y el plan de Gestor; el código está en el historial de Git.
- **Aspecto de Woday.** Tipografía, bordes y tarjetas tomados de Woday; de Morgen no
  se toman ni la tipografía ni el estilo de los elementos.
- **Base común.** Una familia tipográfica (la del sistema), monocromo como en
  DESIGN.md y cinco piezas reutilizadas: columna de tareas, fila de tarea (también en
  ⌘K, en versión compacta), calendario, aviso (deshacer, errores) y notch.
- **Elementos sobrios.** Sin bordes dobles, franjas laterales ni texto tachado. Lo
  hecho se atenúa; lo activo lleva un único borde de acento. Contraste mínimo 4,5:1
  en texto y 3:1 en bordes que transmiten información.
- **El origen se nombra con texto** («Todoist», «Notion», «Notion Budgy») junto a su punto
  de color en las filas; el proyecto va después. El color nunca es la única
  señal.

## Plan = borde, real = relleno
| Caso | Cómo se ve |
|---|---|
| Bloque previsto (tarea) | Contorno del color de su tipo: profundo #6F86E3, superficial #AD8638 (≥ 3,3:1) |
| Trabajo real dentro del bloque | Relleno del mismo tono durante la sesión; si se pasa, el relleno sale del contorno. Lo real = sesión menos iPhone |
| Sesión sin bloque previsto | Relleno de su tipo sin contorno, con etiqueta «Sin planificar · título · minutos»; cuenta en los totales de su tipo. El uso del Mac fuera de sesiones no se pinta: aparece en el repaso |
| iPhone durante una sesión | Hueco sin relleno en el bloque: se resta de lo real («1 h 40 de 2 h»). La tarjeta no lleva rayado, marca ni cifra del iPhone; las apps del Mac dentro de una sesión cuentan como trabajo |
| Pausa en un bloque | Hueco sin relleno entre tramos con «Pausa · N min» en gris (si cabe bajo el título); la ayuda lista «Pausa 10:30 – 10:45 · 15 min». Una pausa de menos de un minuto se une al tramo. En Google el bloque pasa a ser el primer tramo trabajado (acaba donde se pausó) y cada reanudación es su propio evento; el planificador sigue dibujando el plan. Mover o redimensionar ese bloque cambia solo el plan de su sesión; editar, colorear o apuntar tareas avisa «borra su sesión en Historial» |
| Distracción en foco (opción B «Avisos», validada por Sol 9.1/9.0) | Sin franja por defecto. Un bloque o sesión profundos con apps de la lista (sin las permitidas) marca cada uso con su raya roja de 3 pt en el canto izquierdo, sin fondo cálido, y lo cuenta en rojo: con sitio, una línea «N distracciones en foco · X ›» en lugar de la de apps; sin ella, al final de la segunda línea («Distracción · X ›»), y en una tarjeta de una línea, una pastilla roja «● X» a la derecha. El clic abre BloquePopover con «N distracciones en foco» y cada uso (app · dispositivo, hh:mm – hh:mm · duración). Los bloques con tareas lo cuentan en sus filas. Cada día usado (hoy o antes, en Día y 3 días) lleva «iPhone · total ▾» a la derecha de su cabecera; abre el día: total y usos, distracciones en foco con su bloque, iPhone por horas (0–24 h, escala 60 min), las tres apps más usadas, «Mac · total · sobre todo app» y la casilla «Mostrar la franja de uso en la cuadrícula» (se guarda en organizer-state.json, `usageStrip`) |
| Franja de uso (opcional, Día y 3 días) | Dos carriles con el mismo eje horario a la izquierda de los bloques: Mac 84 pt + 4 + iPhone 24 pt (3 días: 44 + 4 + 24), con «💻 Mac» y el icono `iphone` en la cabecera. Cada carril sale de los intervalos de su dispositivo (el solape se ve en ambos). Mac: tarjeta neutra (radio 6) con app y minutos; iPhone: riel de 1 pt con cada uso como cuenta gris sin letras (vistazo: punto de 10 pt en su momento; uso largo: píldora de 16 pt a escala) y anillo del fondo que corta el riel; pausas ≤ 2 min unidas solo al dibujar. Rojo solo donde una app de la lista (sin las permitidas) coincide con un bloque o sesión profundos: canto de 2 pt en la tarjeta del Mac, tramo rojo en la píldora o punto entero rojo. Clic en Mac: «Apuntar trabajo…» y pérdidas; en iPhone: qué fue y «Pérdida de tiempo», nunca trabajo |
| Evento de Google | Contorno gris #8C8C88 sin relleno (no es trabajo; nunca parece hecho) |
| Rutina | Contorno gris oscuro con check redondo de 24 px; hecha: relleno neutro y check lleno |
Siempre hay texto equivalente: «1 h 40 de 2 h · iPhone 15 min», también en Semana y en
bloques cortos (en línea: si no cabe, se acorta el título y la cifra queda entera; el título completo va en la ayuda y en VoiceOver); el color nunca es la única señal. El check de una rutina
corta mantiene 24 px: el bloque mide al menos 24 px.

## Por pantalla o estado
| Parte | Para qué sirve | Detalle |
|---|---|---|
| Hoy | Ver el día y hacerlo | Columna con pestañas Ahora · Bandeja · Todavía no · Todo (filas de Akiflow, subtareas dentro de la fila). Calendario Día / 3 días / Semana. Aviso de tarea en riesgo con «Ignorar». Toda tarea cuyo día en el origen ya pasó sale en «Ahora», grupo «Atrasadas», hasta que se haga o se mueva. El botón de la barra es «Ir a hoy». |
| Editar tarea | Cambiar título, fecha o duración | En la propia fila al hacer doble clic; se guarda en el origen con deshacer. |
| Empezar | Arrancar el temporizador | ▶ al pasar el ratón por una fila o un bloque: cuenta atrás con la duración y el tipo (profundo o superficial) del bloque. |
| Rutinas | Mantener hábitos | Bloques recurrentes locales con check y racha; se crean desde ⌘K. Sin pantalla propia. |
| Semana · Repaso | Ver la tendencia | Vista Semana con panel: profundo previsto frente a real, tareas hechas, iPhone, barras por proyecto. Selector Semana · Mes en el panel: «Mes» cambia solo las cifras del panel; el calendario sigue en la semana (la vista Mes queda fuera de la v1). En Semana cada bloque lleva el título de su tarea, igual que en Día (el proyecto es un dato del bloque, no su título). En Semana no se pintan las rutinas (sí en Día y 3 días); el panel dice cuántas se hicieron. |
| Notch | Ejecutar sin abrir la app | Plegado: tarea, reloj restante y aro del tiempo hecho (en pausa, marca ámbar). Al pasar el ratón: pestañas Bloque/Música/Tareas/Ritmo; Bloque muestra proyecto · duración, la tarea, «32:10 restantes», la barra del tiempo hecho, Pausar/Reanudar, Iniciar descanso y Terminar bloque; «Descartar bloque» va en el menú ···. Al terminar, propone marcar la tarea como hecha en su origen, con deshacer. En descanso, «quedan 3:12». |
| Estados | Saber si todo está al día | «Al día» en la barra con detalle por origen; error por elemento sin parar el resto; conflicto con «Quedarme con esta»; aviso con Deshacer; «No se puede deshacer: cambió en Todoist»; guardado a medias. |
| ⌘K | Apuntar o buscar | Un campo que crea tareas o rutinas (detecta fecha, proyecto y duración) y busca. ⌥Espacio lo abre desde cualquier app. Es la única entrada para crear. |

## Sin conexión con T3
Decisión de Ángel del 16/11/2026: Deep Work es visor de tareas y registro de tiempo; T3
ejecuta por su cuenta. Deep Work no lee la base de T3 ni abre sus hilos: se retiraron los
hilos de «En marcha», «N sin abrir» del notch, el carril de agentes del Día, las cifras de
agentes del repaso y «Respondes a agentes» de Ritmo. El registro de uso del Mac sigue
contando la app T3 Code como cualquier otra.

- **Columna:** grupo «En marcha» sobre «Ahora» solo con la tarea de la sesión en curso.
- **Repaso:** «tu tiempo» (todas las sesiones de Deep Work, cada una para el proyecto de su
  tarea), barras por proyecto con su logo y «La semana», franja por proyecto y día con las
  sesiones.

## Rechazado
Toggl (cifra gigante), Akiflow y Amie como calendario, Notion Calendar, paneles de
gráficos tipo ActivityWatch, Toggl, Rize o Dayflow, resúmenes estáticos de Sunsama,
rachas de Babbel y Todoist, la creación de tareas de Structured, la barra lateral,
las listas GTD en columnas, la pantalla de hábitos y un notch con subtareas.
