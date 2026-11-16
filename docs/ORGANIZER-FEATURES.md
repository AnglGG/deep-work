# Deep Work como sistema central de organización — funcionalidades

Estado: lista de funcionalidades acordada con Ángel el 08/11/2026. Aún no hay diseño
ni tareas: siguientes pasos, diseño → pre-council → council. Este documento no
autoriza implementar, instalar ni cambiar permisos.

## Problema y objetivo

Ángel tiene tareas, calendario y registro de actividad repartidos en varios sitios
(Todoist, Notion —personal, Budgy…—, Google Calendar, Deep Work). Budgy es un
espacio de Notion propio (otra integración de Notion), no la API del producto Budgy. Quiere un único
sistema en el Mac (solo macOS) para: apuntar tareas de cualquier proyecto,
priorizarlas, reservarles tiempo con un temporizador asociado, registrar lo que
realmente hace y compararlo con lo previsto. Interfaz bonita, uniforme y muy simple.
Solo entran funcionalidades extremadamente útiles.

Ciclo: **apuntar → priorizar → reservar tiempo → ejecutar con el temporizador →
registrar → revisar lo previsto frente a lo real**.

## Versión 1

### Tareas
- Bandeja única con las tareas de Todoist, de varias bases de datos de Notion y de
  otras fuentes que se añadan (ref. Morgen, Akiflow).
- Sincronización bidireccional: completar o cambiar la fecha en Deep Work se
  refleja en el origen (ref. Morgen).
- Proyectos, prioridades, etiquetas y subtareas tomados del origen, sin crear un
  sistema paralelo (ref. Super Productivity, Woday).
- Captura rápida con un atajo global ⌥Espacio que abre ⌘K encima de cualquier app
  (ref. Open Sunsama, Woday). ⌘K también crea rutinas («gimnasio cada día 8:00»).
- Editar una tarea (título, fecha, estimación, prioridad, subtareas) en la propia
  fila; se guarda en el origen.
  Desde el 15/11/2026 el editor lleva «Guardar ↵», «Cancelar» y una papelera bajo los
  campos; un clic fuera guarda (si un valor no vale, muestra el error sin robar el foco),
  ⇥ recorre campos y botones y esc cancela también desde un botón.
- Eliminar una tarea directamente (15/11/2026): papelera en el editor de la fila y en la
  ficha, además de ⌫ y «⋯ → Eliminar»; se puede deshacer.
- Ver una tarea (15/11/2026): un clic en la fila abre una ficha al lado de la columna, como
  la de los bloques del calendario: título completo, día, hora y estimación, proyecto y
  origen, fecha límite, prioridad, etiquetas y aplazamientos, subtareas con su casilla y
  estado de guardado; «Empezar», lápiz (editar en la fila), ✕ y «Abrir en Todoist ↗».
  Otro clic en la misma fila, esc o un clic fuera la cierran; doble clic sigue editando.
  Descripción (15/11/2026), solo lectura y en texto plano (el Markdown pierde sus marcas),
  recortada a 8 líneas con «…»: en Todoist es el campo `description`, que llega con cada
  sincronización y se guarda en la caché; en Notion es el cuerpo de la página, que no viene
  en la consulta de la base: se lee al abrir la ficha con una petición (`blocks/{página}/children`,
  primeros 100 bloques de primer nivel, sin anidados ni imágenes) y se recuerda mientras la
  página no cambie de versión. La ficha crece cuando llega; si falla, no se muestra.
- Acciones de cada tarea (11/11/2026): «⋯» al pasar el ratón, clic derecho o teclas
  sobre la fila — T hoy, M mañana, D elegir día, B a la bandeja, A Algún día,
  W Esperando, E editar, ⌫ eliminar —; cada una se escribe en el origen con deshacer.
  Poner fecha saca la tarea de Algún día o Esperando. «+ Añadir tarea» (o N) arriba de
  cada pestaña crea en el origen predeterminado de Ajustes con el día de la pestaña
  (hoy en Ahora, mañana en Todavía no, sin día en Bandeja y Todo) (ref. Todoist, Things).
- Pestañas por estado (decisión del 14/11/2026): Ahora (atrasadas y de hoy) · Bandeja
  (sin día ni Esperando/Algún día) · Todavía no (Mañana, Más adelante con «vuelve el…»,
  Esperando a alguien, Algún día) · Todo (todo lo abierto por estado). La fecha es un
  dato de la tarea, no la pestaña; Todoist sigue siendo la fuente.
- Prioridad y fecha escrita (11/11/2026): teclas 1–4 o submenú «Prioridad» en la fila
  (Todoist y la propiedad «Prioridad» P1–P4 de Notion). Al crear, una fecha escrita al
  final («… viernes 10:00», «mañana a las 18») fija el día y la hora; la pista lo muestra.
- Ampliar o mover el bloque de la sesión en curso mueve también su horario previsto.
- Pestañas en lugar de listas (decisión del 08/11/2026): la columna de tareas tenía
  Hoy, Mañana y Bandeja (desde el 14/11/2026, pestañas por estado). Algún día queda en
  Todavía no, separado de lo comprometido. Sustituye a las listas GTD y al Kanban.
  Diseño en [ORGANIZER-DESIGN.md](ORGANIZER-DESIGN.md).
- Hábitos como rutinas: bloques recurrentes en el calendario con check y racha, sin
  pantalla propia (ref. Routines de Morgen). Las rutinas viven en Deep Work; no se
  escriben en Google (el código actual no toca eventos recurrentes).

### Planificación
- Arrastrar una tarea al calendario crea un bloque vinculado a ella (ref. todas).
- Estimación de duración por tarea (ref. Sunsama).
- Capacidad del día: horas comprometidas frente a huecos libres (ref. Morgen).
- Aviso de tareas en riesgo: vencen y no tienen hueco (ref. Morgen); se puede ignorar.

### Calendario
- Google Calendar bidireccional mediante la API de Google, con vistas Día, 3 días y
  Semana.
- Los bloques de tareas también aparecen en Google (Open Sunsama no lo hace y es una
  de sus críticas).
- Varias cuentas de calendario en una sola vista (ref. Morgen).
- Fechas límite como marcadores (implementado el 15/11/2026): bajo el título de cada día
  (Día, 3 días, Semana) una bandera compacta «⚑ título · vence · origen», con «+N» si hay
  más ese día; no es un bloque ni reserva horas, y es de solo lectura (no se arrastra). Ámbar si la tarea está en riesgo (el mismo cálculo que el
  aviso y la fila), gris neutro si no. Sale del campo `deadline` de Todoist, distinto de
  `due` (el día previsto); sin `deadline` no hay bandera. Notion queda fuera de esta
  versión hasta que Ángel elija qué propiedad de fecha es la límite (ref. Morgen).
  Convive con las marcas «Entrega» del repaso del día (PR #7: etiqueta «entrega» o lista
  «fechas fijas», línea a su hora): una tarea con `deadline` de Todoist en los días visibles
  solo lleva su bandera, nunca también la marca (decisión de Ángel, 16/11/2026).
- Qué recibe Google, explicado en Ajustes › Calendario (implementado el 15/11/2026): bajo
  el estado de conexión, «Google recibe solo los bloques que creas o confirmas. Si la
  sincronización de Todoist con Google está activa, verás cada tarea dos veces en el
  móvil: desactívala en Todoist › Ajustes › Calendario.» Sin cambios de comportamiento:
  Deep Work es el único publicador y las rutinas siguen locales.

### Ejecución
- Se conservan el temporizador actual (dial) y sus modos existentes: cuenta atrás y
  cronómetro. ▶ en una fila o un bloque empieza con la duración prevista.
- Descansos con su recordatorio (ref. Super Productivity).
- Al empezar se declara Profundo o Superficial, como ahora; no se añade otro modo
  foco.
- Ayuda contra la procrastinación: cuando una tarea se aplaza mucho, se pregunta por
  qué y se sugiere dividirla o empezar 5 minutos (ref. Super Productivity, según
  su descripción; no se ha probado). Se ve como «aplazada N veces» en la fila.

### Registro automático
- Uso de apps en el Mac, con detección de inactividad (ref. ActivityWatch, Timing).
  Sin webs por decisión del 08/11/2026: evita el permiso de Automatización.
- Tiempo de uso del iPhone leído en el Mac gracias a «Compartir entre
  dispositivos» de Screen Time (ref. Timing, screentime de nichtlegacy,
  aw-import-screentime). Requiere Acceso total al disco, que concede Ángel. Usa un
  formato no documentado de Apple (knowledgeC / Biome App.InFocus) que puede dejar
  de funcionar. Antes de construirlo hay que comprobar en su Mac (macOS 27) que los
  datos del iPhone llegan con intervalos de inicio y fin por app; si no, el iPhone
  sale de la versión 1. No se usa Atajos.

### Distracciones en bloques profundos (09/11/2026)
Decisiones de Ángel: avisos solo en bloques o sesiones profundas, nunca en superficiales (subir un
vídeo a TikTok); una app se puede permitir en un bloque concreto; lista razonable y editable.
- Patrón copiado de Rize (umbral de bloqueo y respuesta «This is not a distraction» para esa sesión),
  con lista permitida por bloque como Opal/Apple «Siempre permitidas» y resumen final como la
  revisión de sesión de Rize/RescueTime. Desglose por app al pasar el ratón, como Rize/Timing.
- Aviso: en una sesión profunda en marcha, al sumar 90 s de apps de la lista (Mac o iPhone) desde el
  inicio o el último aviso, el notch muestra «iPhone · TikTok · 2 min» sobre la sesión, sin tomar
  el foco, unos 45 s. «Permitir aquí» deja de contar esa app en ese bloque; tocar el aviso lo
  descarta y solo cuenta lo nuevo. Las pausas no cuentan.
- Al terminar: «25 de 60 min en TikTok/Instagram» (o «Sin distracciones · 60 min») en el notch.
- Calendario: cada bloque lista sus apps (la distracción primero y en color de aviso, con rayado
  cálido y barra a la izquierda); la tarjeta tiene «Lo hecho» con «Permitir aquí» por app.
- Ajustes › Distracciones: nombres de la lista estándar (TikTok, Instagram, YouTube, X, Facebook,
  Threads, Reddit, Snapchat, Pinterest, Twitch, Netflix) o bundle IDs. Se guarda en
  `organizer-state.json` (`distractions`, `distractionAllowed`), nunca en state.json.
- Límites: solo apps (las webs del navegador del Mac no se ven: no se guardan URLs). El iPhone
  llega al Mac cuando Screen Time sincroniza (minutos u horas, ver RESULTS); el aviso dice
  «hace N min» si el uso tiene 3 min o más, y el calendario se completa cuando llega.

### Notch con pestañas (16/11/2026)
Diseño aprobado por Ángel: maqueta `build/notch-tabs-ref/notch-v5.html`, inspirado en ILoveNotch.
- Cerrado en sesión: carátula de 20 px y ecualizador mientras suena algo (si no, el objetivo); a la
  derecha, el tiempo. Al completar una tarea, «Hecha» un momento.
- Abierto (560 × notch+300): pestañas Bloque (solo en sesión: Pausar/Seguir, Descanso, Terminar),
  Música, Tareas y Ritmo. Sin sesión, en pantallas con notch físico, un panel negro invisible sobre
  el notch se abre al pasar el ratón.
- Música: lo que suena en cualquier app vía mediaremote-adapter (BSD-3, `vendor/`), con anterior,
  play/pausa y siguiente; el fondo toma el color medio de la carátula.
- Tareas: las de hoy y atrasadas, primero las abiertas; el círculo completa en Todoist/Notion y
  «Nueva tarea» crea en el origen por defecto para hoy.
- Ritmo: tareas hechas de hoy y foco de hoy con minutos de iPhone.
- Retirado del notch: selector de sonido/YouTube, ruido, música local, volumen y anterior/siguiente.
  El ruido blanco y la música local siguen en el motor, pero ya no tienen control en el notch.

### Revisión
- Previsto frente a real por tarea y por bloque (ya existe en parte).
- Tareas atrasadas (día ya pasado en el origen) en «Ahora», grupo «Atrasadas».
- Repaso semanal o mensual en la vista Semana: profundo previsto frente a real,
  tareas hechas, tiempo de iPhone y horas por proyecto (adelantado desde la siguiente
  versión el 08/11/2026).
- «Repaso del día»: qué se hizo en cada bloque (hecho, a medias, no empezado).

## Sin IA dentro de Deep Work (16/11/2026)
Organiza Gestor; T3 ejecuta. Deep Work es visor de tareas y registro de tiempo: se
retiraron el chat con Claude, las sugerencias y propuestas con «Guardar», el servidor
MCP propio (127.0.0.1:52731), «Cerrar el día», «Organizar mañana», «Replanificar», el
aviso de desvío («Reajustar»), las preguntas al historial y la lectura del plan de
Gestor. La carpeta del plan (`services.planFolder`) se usa ahora, sin IA, para la lista
«Hoy» y el registro diario.

## «Hoy» de Gestor (16/11/2026)
Gestor (bot del servidor) decide cada mañana las tareas del día y deja
`<planFolder>/propuestas/dia-AAAA-MM-DD.json` en la carpeta de Syncthing. Deep Work solo
la muestra: sección «Hoy» arriba en «Ahora», en el orden de la lista (prioridad), con la
estimación de la lista; las tareas se buscan por origen e id (nunca por título), las hechas
pasan a «Hecho» y una que no esté cargada aparece atenuada y sin acciones. La capacidad
pasa a «X en Hoy · Y libres». Esquema `deep-work.day/1`:
`{"schema","day","revision","generatedAt" (ISO con desfase),"items":[{"task":{"origin":"todoist"|"notion","workspace"?,"originID"},"title","estimateMinutes"? (1…720)}]}`.
Claves cerradas, ≤60 tareas, ≤256 KB, sin enlaces simbólicos y `day` igual al del nombre;
si algo falla no hay sección y solo se anota «Gestor» en el detalle de sincronización.

## Tiempo real por tarea y registro para Gestor (16/11/2026)
No hay botón de empezar: arrastrar es empezar. Soltar una tarea en un bloque propio en curso
la añade al bloque sin preguntar, arranca la sesión del bloque si no corre («Terminar y
cambiar» si había otra abierta) y la deja como tarea activa; la anterior queda en pausa (una
activa a la vez). Soltarla en la hora actual sin bloque crea un bloque desde ahora con su
estimación + 25 % y lo arranca igual. Horas y bloques futuros siguen pidiendo duración o
atención. La tarjeta del bloque en curso marca la activa («ahora · N min») y el tiempo real
de cada una; la columna la muestra en «En marcha». Se para al marcarla hecha (casilla o
«Completado») o cuando el refresco la ve completada o en «En revisión» (Notion): su resultado
en el bloque pasa a «Completado» y la sesión sigue. El tiempo de cada tarea es la parte de
cada tramo (de un cambio al siguiente o al fin de la sesión) que cae en tiempo efectivo de la
sesión, sin pausas.

Registro diario en `<planFolder>/registro/registro-AAAA-MM-DD.json`, reescrito tras cada
cambio relevante (como mucho uno cada 2 s) y, al abrir la app, el de ayer si tiene datos:
`{"schema":"deep-work.log/1","day","generatedAt","todayRevision":N|null,"focusMinutes":N,"tasks":[{"task":{"origin","workspace"?,"originID"},"title","project"?,"inToday","estimateMinutes":N|null,"realMinutes","sessions","outcome":"hecha"|"parcial"|"no hecha"|"sin tocar","firstStartedAt":ISO|null,"doneAt":ISO|null}]}`.
Incluye todas las tareas de «Hoy» y cualquier tarea trabajada ese día. «hecha»: completada
ese día (también «En revisión»); «no hecha»: cerrada así en un bloque; «parcial»: con tiempo
y sin terminar; «sin tocar»: en «Hoy» sin tiempo. Solo se escribe dentro de `registro/` y
nada si falta la carpeta del plan.

## Sin conexión con T3 (decidido el 16/11/2026)
Deep Work es visor de tareas y registro de tiempo; T3 ejecuta por su cuenta. Se retiró el
trabajo en paralelo con agentes de T3 (hilos en «En marcha», «N sin abrir», carril de
agentes, cifras de agentes del repaso y «Respondes a agentes»). Queda «En marcha» con la
tarea de la sesión, y en el repaso «tu tiempo» y la franja semanal.
Detalle en [ORGANIZER-DESIGN.md](ORGANIZER-DESIGN.md#sin-conexión-con-t3).

## Siguiente versión
- Tareas, frente a Todoist/Things/Sunsama/Akiflow (11/11/2026, de memoria, sin probar
  esas apps): notas y subtareas nuevas, mover de proyecto, acciones
  sobre varias tareas, arrastrar a una pestaña, buscar o filtrar en la bandeja, mostrar
  la repetición.
- Modos Pomodoro y Flowtime del temporizador (aplazado el 08/11/2026).
- Vista Mes del calendario (aplazado el 08/11/2026; el repaso mensual sí está).
- Webs visitadas en el registro del Mac.

## Descartadas
Matriz de Eisenhower; notas o documentos tipo Notion; temas por día y objetivos
semanales; franjas fijas por tipo de trabajo; enlaces de reserva y reuniones con
invitados; bloqueo de webs o apps; hojas de horas y exportación; registro de otros
ordenadores; versiones móvil y web, equipos y autoalojamiento.

## Punto de partida comprobado (código, 08/11/2026)
- Calendario mediante EventKit; Google llega a través de la cuenta configurada en
  macOS. El 26/10 se comprobó que las escrituras llegaban a Google
  (verification/RESULTS.md).
- Ya existen: Día y Semana, Previsto/Realizado, inicio desde un bloque, ampliar y
  Resumen del día.
- Fallo abierto: un borrado recurrente en conflicto detiene toda la sincronización
  (`Calendar/Domain/features/ledger/CalendarDeletionDrain.swift`).
- La puerta de entrega está bloqueada por un fallo de Shell («Actual surface hover
  settles with original spring») cuya causa no se ha probado.

## Fuentes revisadas (08/11/2026; no se ha probado ninguna app)
- Morgen: https://www.morgen.so/todoist-notion-integration
- Sunsama: https://help.sunsama.com/docs/usage-guides/daily-planning/
- Open Sunsama: https://github.com/kaijiabo/open-sunsama ·
  https://www.makeuseof.com/replaced-todoist-google-calendar-notion-one-app/
- Super Productivity: https://github.com/super-productivity/super-productivity
- Dayflow: https://github.com/JerryZLiu/Dayflow
- ActivityWatch: https://github.com/ActivityWatch/activitywatch
- Woday: https://www.woday.app/
- Screen Time en el Mac: https://timingapp.com/help/screen-time ·
  https://screentime.nichtlegacy.com/ ·
  https://boazsobrado.com/blog/2026/02/03/how-i-built-a-personal-screen-time-tracker-for-mac-and-iphone-using-claude/
