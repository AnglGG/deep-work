# Deep Work como sistema central — dirección de diseño

Estado: decisiones de Ángel del 08/11/2026, revisado tras el Council 1. Partió de 48
capturas reales de 15 apps (página privada https://claude.ai/artifact/9Zto2i6Zrq3TPW1SjABV3f)
y se simplificó tras revisar las maquetas
(https://claude.ai/artifact/LV74g5pD4CATsFuHWv49Hf). Complementa
[ORGANIZER-FEATURES.md](ORGANIZER-FEATURES.md) y
[ORGANIZER-VERIFICATION.md](ORGANIZER-VERIFICATION.md). No autoriza implementar.

## Regla general: una pantalla y una IA
- **Una sola ventana.** Columna de tareas a la izquierda y calendario como
  protagonista (estructura de Morgen). Sin barra lateral, sin panel de detalle y sin
  pantallas aparte para listas, hábitos o análisis.
- **La IA organiza.** Planificar mañana, cerrar el día, ordenar la bandeja,
  replanificar y preguntar por el historial son conversaciones con la IA en un panel
  de la misma ventana. La IA propone (borde discontinuo) y Ángel marca, guarda o
  descarta; nada llega a Google, Todoist o Notion sin su confirmación. La IA solo
  propone borrar una tarea cuando Ángel lo pide (`deleteTask`), y con «Deshacer».
- **Aspecto de Woday.** Tipografía, bordes y tarjetas tomados de Woday; de Morgen no
  se toman ni la tipografía ni el estilo de los elementos.
- **Base común.** Una familia tipográfica (la del sistema), monocromo como en
  DESIGN.md y siete piezas reutilizadas: columna de tareas, fila de tarea (también en
  ⌘K, en versión compacta), calendario, panel de la IA (`AIComposer`, con el pie
  «qué recibe la IA»), lista de propuestas (`ProposalList`, con casilla por cambio),
  aviso (deshacer, errores) y notch.
- **Elementos sobrios.** Sin bordes dobles, franjas laterales ni texto tachado. Lo
  hecho se atenúa; lo activo lleva un único borde de acento. Contraste mínimo 4,5:1
  en texto y 3:1 en bordes que transmiten información.
- **El origen se nombra con texto** («Todoist», «Notion», «Notion Budgy») junto a su punto
  de color en filas y propuestas; el proyecto va después. El color nunca es la única
  señal.
- **La lista de propuestas dice exactamente qué cambia y dónde**: qué se escribe en
  cada origen y calendario (y qué no cambia), qué se crea (dividir = dos subtareas en el origen y dos bloques
  en Google) y que se puede deshacer.
- **En las pantallas de la IA** la columna de tareas no muestra la casilla de completar,
  para no confundirla con la de incluir una propuesta.

## Plan = borde, real = relleno
| Caso | Cómo se ve |
|---|---|
| Bloque previsto (tarea) | Contorno del color de su tipo: profundo #6F86E3, superficial #AD8638 (≥ 3,3:1) |
| Trabajo real dentro del bloque | Relleno del mismo tono durante la sesión; si se pasa, el relleno sale del contorno. Lo real = sesión menos iPhone |
| Sesión sin bloque previsto | Relleno de su tipo sin contorno, con etiqueta «Sin planificar · título · minutos»; cuenta en los totales de su tipo. El uso del Mac fuera de sesiones no se pinta: aparece en el repaso y en la IA |
| iPhone durante una sesión | Rayado encima del relleno; se resta de lo real («1 h 40 de 2 h · iPhone 15 min»). El rayado es solo iPhone; las apps del Mac dentro de una sesión cuentan como trabajo |
| iPhone en un bloque sin sesión | Rayado sin relleno debajo («0 de 1 h 30 · iPhone 1 h 24») |
| iPhone tras pasarse del bloque | Rayado fuera del contorno; también cuenta en el texto del bloque |
| Evento de Google | Contorno gris #8C8C88 sin relleno (no es trabajo; nunca parece hecho) |
| Rutina | Contorno gris oscuro con check redondo de 24 px; hecha: relleno neutro y check lleno |
| Propuesta de la IA | Contorno discontinuo; nunca encima de un evento o de una rutina |
Siempre hay texto equivalente: «1 h 40 de 2 h · iPhone 15 min», también en Semana y en
bloques cortos (en línea: si no cabe, se acorta el título y la cifra queda entera; el título completo va en la ayuda y en VoiceOver); el color nunca es la única señal. El check de una rutina
corta mantiene 24 px: el bloque mide al menos 24 px.

## Por pantalla o estado
| Parte | Para qué sirve | Detalle |
|---|---|---|
| Hoy | Ver el día y hacerlo | Columna con pestañas Ahora · Bandeja · Todavía no · Todo (filas de Akiflow, subtareas dentro de la fila). Calendario Día / 3 días / Semana. Aviso de tarea en riesgo con «Replanificar el resto del día». El botón de la barra es «Ir a hoy». |
| Editar tarea | Cambiar título, fecha o duración | En la propia fila al hacer doble clic; se guarda en el origen con deshacer. |
| Organizar mañana | Decidir el plan | Chat con la IA; propuestas sobre el calendario con casilla por bloque y destino visible (calendario de Google, Todoist, Notion). |
| Cierre del día | Hablar del día | El aviso sale en el notch a la hora elegida (si hay una sesión en curso, al terminarla). Si se pliega sin abrirlo, queda un punto en el notch y el botón de la barra pasa de «Hablar con la IA» a «Cerrar el día» hasta que se guarda o descarta su lista o se pulsa «Saltar hoy»; también «Cerrar el día» en ⌘K. Caduca al empezar el horario del día siguiente y el botón vuelve a «Hablar con la IA». Toda tarea cuyo día en el origen ya pasó (de ayer o de antes, se cerrara o no el día) sale en «Ahora» en el grupo «Atrasadas» hasta que se haga o se mueva. «Saltar hoy» tiene deshacer y «Cerrar el día» sigue en ⌘K hasta que caduca. En las pantallas de la IA el botón para salir es «Ocultar IA». Conversación: resumen en dos frases, pregunta abierta y lista de todo lo pendiente de hoy, también lo que no tenía hora, lo atrasado y lo que vence hoy (estos dos, sin marcar), con casilla («Pasar 2 a mañana») antes de aplicar. Sin tablas. |
| Replanificar | Rehacer el resto de hoy | Desde el aviso: lista de propuestas con casilla por cambio. Si desmarcar una deja otra en conflicto, la IA recalcula o «Guardar» se desactiva diciendo de cuál depende. |
| Bandeja | Ordenar lo pendiente | La IA propone el destino de cada tarea (un día, esperar a alguien, Algún día, dividirla) con casilla. Las tareas aplazadas muchas veces muestran «aplazada N veces» y la propuesta de dividirla. Si Ángel pide borrar, la IA propone «Algún día» o le indica que lo borre en el origen. |
| Empezar | Arrancar el temporizador | ▶ al pasar el ratón por una fila o un bloque: cuenta atrás con la duración y el tipo (profundo o superficial) del bloque. |
| Rutinas | Mantener hábitos | Bloques recurrentes locales con check y racha; se crean desde ⌘K. Sin pantalla propia. |
| Semana · Repaso | Ver la tendencia | Vista Semana con panel: profundo previsto frente a real, tareas hechas, iPhone, barras por proyecto, comentario de la IA y preguntas al historial. Si la IA propone mover bloques de la semana siguiente, usa la lista de propuestas. Selector Semana · Mes en el panel: «Mes» cambia solo las cifras del panel; el calendario sigue en la semana (la vista Mes queda fuera de la v1). En Semana cada bloque lleva el título de su tarea, igual que en Día (el proyecto es un dato del bloque, no su título). En Semana no se pintan las rutinas (sí en Día y 3 días); el panel dice cuántas se hicieron. Si las propuestas son de otra semana, › la abre con el panel y las propuestas discontinuas a la vista. |
| Notch | Ejecutar sin abrir la app | Plegado: tarea y «10 / 60 min». Al pasar el ratón: «10:42 de 60:00», Pausar, Descanso y ✓ Terminar sesión. Al terminar, propone marcar la tarea como hecha en su origen, con deshacer. En descanso, «quedan 3:12». |
| Estados | Saber si todo está al día | «Al día» en la barra con detalle por origen; error por elemento sin parar el resto; conflicto con «Quedarme con esta»; aviso con Deshacer; «No se puede deshacer: cambió en Todoist»; guardado a medias; IA no disponible; «Qué recibe la IA». |
| ⌘K | Apuntar o buscar | Un campo que crea tareas o rutinas (detecta fecha, proyecto y duración), busca y pregunta a la IA. ⌥Espacio lo abre desde cualquier app. Es la única entrada para crear. |

## Trabajo en paralelo con agentes de T3
Decisión de Ángel del 16/11/2026, implementado el mismo día (`T3AgentReader`,
`OrganizerAgents`). Maqueta:
`docs/design-research/2026-11-16-trabajo-paralelo.html`. Automático: solo lectura de
la base local de T3 (`~/.t3/userdata/statev2.sqlite`, como `T3WorkReader`), sin IA y
sin escribir en T3.

| Dato | De dónde sale |
|---|---|
| Proyecto del hilo | Reglas fijas, en orden, sobre el proyecto de T3 (`projection_projects`): 1) su nombre normalizado, o lo anterior a « · », coincide con un proyecto de Deep Work; 2) una carpeta de su `workspace_root` coincide («t3-workspaces/budgy» → Budgy; «CutMax/Marketing/…» → CutMax; «Desktop/Universidad/…» → Universidad); 3) lo anterior a « · » es otro proyecto de T3 ya resuelto («Budky · Vídeos» → Budky → Budgy). Sin coincidencia: «Sin proyecto». La corrección manual en Ajustes queda para más adelante: hoy no existe ni hace falta. |
| Agente trabajando | Turno de T3 con `status` «running» (`provider_turns`). Tiene prioridad sobre cualquier otro estado del hilo. Solo cuenta si es el último turno del hilo y empezó hace menos de 12 h: T3 deja turnos «running» huérfanos. |
| Terminó, sin abrir | Último turno «completed» o «failed» (este se muestra «Falló, sin abrir») con `completed_at` posterior a `lastVisitedAt`, sin `settledAt` ni pospuesto (`snoozedUntil` futuro). Los cancelados o interrumpidos no cuentan: los corta Ángel. Desaparece al abrir el hilo o escribir en él. Solo cubre turnos terminados en las últimas 24 h y los hilos archivados no cuentan: en la base real había decenas de hilos lanzados por agentes que nadie abre. Límite: si Ángel ya estaba mirando el hilo cuando terminó, aparece hasta que vuelva a abrirlo. No afirma que haga falta revisar: solo que hay un resultado que no ha visto. |
| Hilo de Ángel | Ángel ha escrito en él al menos una vez (mensaje de rol user con `createdBy` suyo, en todo su historial). Decisión del 16/11/2026: los hilos que lanza un agente como hilo normal (traspasos con `t3_thread_launch`, `delegate_task`, tareas programadas) tienen todos sus mensajes con `createdBy` «agent» y no salen en «En marcha» (ni «Agente trabajando» ni «Terminó, sin abrir») ni en el contador del notch; ya los representa el hilo que los lanzó. Sus turnos sí suman a las horas de agentes del Repaso, porque es trabajo real del proyecto. |
| Horas de agentes | Suma de turnos (`started_at`–`completed_at`) por proyecto; pueden solaparse y nunca se suman a «tu tiempo». |
| Esperó por ti | Desde el fin de un turno hasta el siguiente mensaje de Ángel en ese hilo (`orchestration_v2_projection_messages`, rol user y `createdBy` de Ángel; `projection_thread_messages` está vacía en la base real), siempre que no empezara otro turno entre medias; se leen turnos y mensajes desde 72 h antes del período para no perder la espera que cruza su inicio, recortada al período. Es historia verificable; un hilo que no se volvió a contestar no cuenta como espera. Decisión del 16/11/2026: se descuentan los silencios de Ángel, tramos de 3 h o más sin escribir en ningún hilo de T3 (dormir, salir); un agente que terminó a las 2:00 y se contestó a las 8:30 tras una noche sin mensajes no esperó por él. No se usa `lastVisitedAt`, que solo guarda la última visita. |
| Tu tiempo | Solo las sesiones de Deep Work. Una sesión cuenta para el proyecto de su tarea salvo que, durante ella, Ángel escribiera en hilos de T3 de otro proyecto: entonces va a «Varios proyectos». Los agentes trabajando solos no cuentan como actividad de Ángel. Un mensaje no se convierte en minutos (regla de [T3-DAILY-SUMMARY.md](T3-DAILY-SUMMARY.md)). |

- **Columna:** grupo «En marcha» sobre «Hoy»: la sesión (borde de acento) y los hilos
  que trabajan o terminaron sin abrir, con su título de T3 y estado en texto; «Terminó, sin
  abrir» con fondo de aviso y «Abrir en T3». Se excluyen subagentes, hilos borrados y archivados.
- **Notch:** solo añade «N sin abrir» durante una sesión; ni hilos ni subtareas.
- **Abrir en T3:** enlace propio de T3 `t3code://threads/<entorno>/<hilo>` (entorno de
  `~/.t3/userdata/environment-id`). La lectura se repite cada minuto, fuera del hilo principal, solo si T3 escribió desde la anterior (fecha y tamaño de `statev2.sqlite` y su WAL) o cambia el periodo; las fechas llegan de sqlite3 en segundos (`unixepoch`), sin interpretar texto.
- **Calendario Día:** sin carril de agentes. Decisión de Ángel del 16/11/2026: con
  muchos hilos a la vez (23 en una madrugada) eran columnas sin nombre que no se
  entendían; las horas de agentes y las esperas quedan en el Repaso. «Planificar mi día» no planifica agentes.
- **Repaso:** dos cifras, «tu tiempo» y «agentes trabajando»; aviso «Esperaron tu
  respuesta»; por proyecto, barra sólida (tú) y rayada (agentes) y la fila «Varios
  proyectos»; franja semanal por proyecto y día. El campo «Pregunta al historial» se
  sustituye por tres preguntas sugeridas que abren el panel de la IA; las libres, en ⌘K.
- **Fuera:** emparejar hilos con tareas de Todoist o Notion (sin IA no es fiable),
  planificar qué lanzar a un agente y el foco semanal.

## Rechazado
Toggl (cifra gigante), Akiflow y Amie como calendario, Notion Calendar, paneles de
gráficos tipo ActivityWatch, Toggl, Rize o Dayflow, resúmenes estáticos de Sunsama,
rachas de Babbel y Todoist, la creación de tareas de Structured, la barra lateral,
las listas GTD en columnas, la pantalla de hábitos y un notch con subtareas.
