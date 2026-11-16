# Deep Work como sistema central — plan de verificación

Estado: decisiones de Ángel del 08/11/2026, revisado tras el Council 1 (diseño).
Complementa [ORGANIZER-FEATURES.md](ORGANIZER-FEATURES.md) y
[ORGANIZER-DESIGN.md](ORGANIZER-DESIGN.md). No autoriza implementar.

## Decisiones que fija este plan
- Se **mantiene** la app actual (Calendar, Session, Sound, Shell, History, Shared,
  Composition; ~24.500 líneas de Swift) y su verificación. Se rehace la ventana
  principal según las maquetas y se cambian las integraciones.
- Google Calendar pasa a la **API de Google** (OAuth, token en el llavero). Versión 1
  con **consultas periódicas incrementales**; un bloque posterior, «tiempo real con
  el servidor HP», solo si una prueba técnica muestra una mejora apreciable.
- Orígenes de tareas: Todoist y Notion (varias bases en dos espacios: personal y
  Budgy, cada uno con su integración). Todos bidireccionales.
- Registro: apps del Mac (sin webs) y Tiempo de uso del iPhone leído en el Mac
  (Screen Time compartido, Acceso total al disco), condicionado a una prueba técnica.
- Fuera de la versión 1: Pomodoro, Flowtime y la vista Mes del calendario.
- La prueba con usuario la hace Ángel con la app terminada.
- Linters gratuitos instalados el 08/11/2026: SwiftLint 0.65.1 y Periphery 3.8.0.

## Bloques y condiciones previas
Orden: cada bloque termina con sus criterios en verde antes del siguiente.
0. **Pruebas técnicas** (no producen código de producto): Tiempo de uso del iPhone en
   el Mac; latencia real de las APIs con datos de prueba; `claude -p` aislado (hecho,
   abajo); configuración de Periphery para el build de `scripts/`.
1. **Sincronización aislada**: rehacer el bucle de `CalendarSynchronization.swift`
   (hoy un error no resuelto en `saveLedgerItem` corta el resto, líneas 23 y 28) y el
   de `CalendarDeletionDrain.swift`, con aislamiento por elemento, antes de añadir
   orígenes. El patrón se reutiliza para Todoist y Notion.
2. **Migración EventKit → API de Google** (contrato abajo).
3. Ventana nueva (Hoy) con tareas de Todoist y Notion.
4. Flujos de la IA. 5. Registro de actividad. 6. Repaso, MCP y resto.

## Contratos que el diseño exige
### Migración de Google (un único escritor)
- Antes de activar la API, cada registro del ledger traduce sus referencias de
  EventKit (`calendarID` UUID local, `eventID`, `externalID`/iCalUID) al `id` de
  calendario y de evento de Google, buscando por iCalUID y, si el registro es una
  repetición (`occurrenceKey`/`originalStart`), por la instancia con ese
  `originalStartTime`; nunca se asigna a la serie entera. Si no se encuentra, el
  registro queda en «revisar», nunca se crea un evento nuevo. Antes de migrar se
  comprueba en el calendario de pruebas que el `externalID` de EventKit coincide con
  el iCalUID de la API.
- Las operaciones pendientes se vacían o se trasladan con su id antes del cambio; la
  migración es reanudable tras una caída y no se repite.
- Eventos de sesiones anteriores: se reconocen también por las marcas actuales (`url`
  `deepwork://session/…` o nota `deepwork-session:`). La migración les añade el id en
  `extendedProperties.private`: es una escritura única en Google que Ángel confirma
  antes de migrar, viendo cuántos eventos son. Los que hoy reutilizan un evento que
  Ángel creó (el ledger sabe si lo creó o lo reutilizó) no se marcan como propios:
  quedan en «revisar» y nunca se borran desde el historial.
- Desde el cambio, Deep Work escribe en Google **solo por la API**; EventKit queda en
  solo lectura para los calendarios de otras cuentas y no muestra los calendarios de
  Google ya leídos por la API (sin duplicados en «varias cuentas»).
- Cada evento creado por Deep Work lleva su id en `extendedProperties.private`; la
  importación reconoce sus propios cambios y no los vuelve a exportar (sin bucles).

### Escrituras, deshacer y reintento
- Toda escritura lleva un id de operación que se guarda en local **antes** de enviarla
  y que el origen conserva, para encontrarla tras una caída: Google, id de evento
  fijado por el cliente; Todoist, `uuid` del comando de sincronización (idempotente
  en el servidor) y `temp_id`; Notion, propiedad de texto «Deep Work id» en cada base
  configurada (la configuración de una base la exige). Reintentar con el mismo id no
  duplica.
- Resultado incierto (tiempo agotado o caída): la operación queda «incierta» y no se
  reintenta hasta reconciliarla. Se espera a que venza el plazo de la petición
  original más 2 min y se busca en el origen por el id de operación (en Notion,
  filtro por «Deep Work id»). En Google y Todoist, si no aparece, se reintenta con el
  mismo id porque el servidor lo rechaza o lo ignora si ya existe. Notion no tiene
  clave idempotente: una creación incierta que no aparece **nunca se reintenta sola**;
  queda «sin confirmar» en Estados y solo Ángel la reenvía («Volver a crear en
  Notion»), avisado de que podría duplicarse; el reenvío usa el mismo id de operación.
  Solo es duplicado si las dos páginas las creó la integración de Deep Work
  (`created_by`) dentro de la ventana de esa operación; una copia hecha por Ángel en
  Notion es otra tarea y se importa como tal por su id de página.
  Si aun así aparecen dos elementos con el mismo id, no se borra ninguno: se muestra
  como conflicto «duplicado» para que Ángel elija. El que no elige queda «descartado»
  en local por su id de página: la sincronización no lo importa ni vuelve a avisar
  hasta que Ángel lo borre en Notion; el detalle de sincronización lista los
  descartados con «Recuperar». Una página con un «Deep Work id» que ninguna
  operación conoce se importa como tarea normal. Prueba con confirmación remota tardía en los tres orígenes.
- Deshacer solo se aplica si el elemento sigue en la versión que escribió Deep Work
  (etag de Google, `updated_at` de Todoist, `last_edited_time` de Notion). Si cambió
  después, no se deshace y se avisa.
- Nadie borra por su cuenta: ni la IA, ni el MCP, ni la sincronización. Lo que Ángel
  quiera borrar lo borra en el origen o en Deep Work con su botón, o lo pide al chat:
  una propuesta `deleteTask` que solo se aplica al pulsar «Guardar». En Notion la página
  va a la papelera y «Deshacer» la saca; en Todoist se borra y «Deshacer» la vuelve a
  crear con sus campos (id nuevo, sin comentarios). Deshacer cualquier
  lista confirmada (o una unidad a medias) revierte también lo que creó en Google, con
  la condición de versión: no es un borrado nuevo, es su deshacer. Dos excepciones,
  siempre confirmadas y con deshacer: borrar una sesión del historial borra su evento
  propio en Google (ya existente), y una lista de propuestas confirmada que cambia el
  día de una tarea quita sus bloques sin empezar del día antiguo (ver «Tarea y
  bloque»; deshacer esa lista o una unidad a medias revierte también sus bloques
  creados) (`CalendarDeletionDrain.swift`, que el bloque 1
  aísla por elemento).
- Eventos de Google con invitados: solo lectura en Deep Work, como hoy; no se
  arrastran ni editan, así que nunca se notifica a terceros.
- Excepción ya autorizada y declarada: las sesiones terminadas se siguen escribiendo
  solas en Google como eventos propios de Deep Work (minutos efectivos, valoración,
  distracciones), como hoy (RESULTS.md). Cambio respecto a hoy: solo se modifica un
  evento que lleve el id de Deep Work en `extendedProperties.private`. Una sesión
  empezada desde un evento importado o creado fuera de Deep Work crea su propio evento
  y nunca toca el original (hoy `CalendarSynchronization.swift:35–53` lo reutiliza si
  es del usuario y no tiene invitados).
- Sesión y bloque previsto (decisión de Ángel, 08/11/2026: como hoy): al terminar,
  la sesión reescribe su bloque propio en Google con la hora real y queda un solo
  evento. El plan original (hora y duración del bloque) se guarda en local antes de
  reescribirlo, y es lo que usan el borde del calendario, «previsto frente a real», el
  riesgo y el Repaso; Google solo guarda lo real. Si el bloque es ajeno, se crea un
  evento propio (regla anterior). Una sesión sin bloque crea su evento propio.
  Prueba: tras reescribir el bloque, Deep Work sigue mostrando el plan de 15:00–17:00
  y lo real de 15:20–16:40, también tras reiniciar.
- La importación reconoce sus propias escrituras por el id de Deep Work y no las
  propaga. En Notion el «Deep Work id» solo vale si la página la creó la integración
  (`created_by`) y su id de página es el que se guardó (o, en una creación incierta,
  se creó dentro de la ventana de la operación); una copia hecha por Ángel, que copia
  la propiedad, es otra tarea y no confirma ninguna creación incierta.
- Tarea y bloque: la tarea tiene en su origen un día (y opcionalmente fecha límite y
  estimación); un bloque es un evento de Google enlazado a la tarea. La hora de la
  fila es la del primer bloque de ese día. Mover un bloque dentro del mismo día solo
  cambia el bloque. Moverlo a otro día desde Deep Work cambia también el día de la
  tarea en su origen, dentro de la misma acción confirmada. Cambiar el día de una tarea
  desde una lista de propuestas quita sus bloques futuros sin empezar del día antiguo,
  solo si los creó Deep Work y siguen en la versión que escribió (etag); la lista lo
  dice y se puede deshacer. Un bloque ajeno o editado después en Google no se toca:
  esa propuesta falla entera (regla de unidad de abajo), la tarea no cambia de día y
  el bloque se muestra como conflicto. Cambiar el día fuera de una lista (editar en la fila,
  arrastrar) nunca quita bloques: el bloque se queda y la fila indica «bloque en otro
  día». Moverlo en Google solo
  cambia el bloque; si queda en otro día, la fila lo indica y no se escribe nada. Las
  estimaciones no cambian al acortar un bloque. Crear un bloque en un día distinto
  del de la tarea (adelantarla) no cambia su día en el origen; la tarea aparece en la
  columna de cada día en que tiene bloque. Una tarea con fecha límite hoy aparece en
  «Hoy» y en el Cierre aunque no tenga bloque, y el Cierre nunca la pasa a mañana
  marcada por defecto. Una tarea cuyo día en el origen ya pasó sale en «Hoy» en
  «Atrasadas» (plegado si son más de 5) hasta que se haga o se mueva; el Cierre y
  Replanificar la incluyen en su lista sin marcar, y Organizar mañana la recibe.
  Prueba unitaria: tarea de hace 3 días sin cerrar el día → en Atrasadas y en la lista
  del Cierre.
- Tiempo libre (una sola definición, usada por la capacidad del día, el riesgo y la
  IA): suma de huecos de al menos 30 min (o de lo que le queda a la tarea, si es menos,
  al calcular su riesgo) dentro del horario de trabajo (configurable;
  por defecto 8:00–20:00 todos los días), desde ahora si es hoy o el día entero si no,
  restando eventos, rutinas y bloques. Las propuestas sin guardar no restan; mientras
  hay una propuesta en pantalla, las dos cifras (planificadas y libres) se muestran
  «con la propuesta», es decir, descontándola. La capacidad es «planificadas / libres». Prueba
  unitaria con las maquetas: sábado 12:40 → 1 h libre; domingo con la propuesta →
  4 h 10 planificadas y 4 h 10 libres.
- «Tarea en riesgo» (solo tareas con fecha límite y estimación; sin estimación nunca
  está en riesgo): lo que le queda
  de su estimación, menos sus propios bloques futuros antes de la fecha límite, es
  mayor que el tiempo libre entre ahora y su fecha límite. Una tarea sin fecha límite
  nunca está en riesgo; lo que no cabe hoy lo recoge el Cierre. Prueba unitaria con
  el ejemplo de las maquetas (Práctica 4: 2 h frente a 1 h libre en huecos de 15:00–15:30 y 17:00–17:30). Un conflicto es el mismo campo de la tarea
  (día, título, estimación) cambiado en el origen y en Deep Work a la vez.
- Ninguna propuesta cae encima de un evento, de una rutina ni de otra propuesta de la
  misma lista; la prueba lo comprueba sobre cada lista generada.
- Repaso: previsto = todos los bloques de la semana o el mes, también los que aún no
  han llegado; real = lo real de esos bloques hasta ahora (sesión menos iPhone) más
  las sesiones sin bloque, que suman en su tipo y en su proyecto. Las
  cifras del panel se calculan de los mismos datos que pinta el calendario; prueba
  que suma los bloques visibles y compara con el panel. Una rutina sin marcar al
  acabar el día cuenta como no hecha y reinicia su racha; el Cierre no pregunta por
  ella.
- Propuestas dependientes: si desmarcar una propuesta deja otra marcada en conflicto
  (solape o tarea que pierde su hueco), la IA recalcula; si no puede, «Guardar» se
  desactiva y la lista dice qué cambio depende de cuál.
  Al guardar, las escrituras van en orden de dependencia (primero lo que libera hueco);
  si falla un requisito, sus dependientes no se envían y quedan «en espera de …» en
  «Guardado a medias», también tras reiniciar; las independientes siguen. Prueba: en
  Replanificar falla mover «Diseño» → «Práctica 4» no se crea y nada queda solapado.
  Cada propuesta es una unidad: primero su escritura en Google (libera u ocupa el
  hueco) y después la del origen; si una falla o se rechaza (bloque editado en Google,
  etag distinto), la propuesta cuenta como fallida, la escritura del origen no se envía
  y sus dependientes esperan. Si Google se aplica y falla el origen, la escritura del
  origen se reintenta sola con el mismo id (en Notion, con la regla de creación
  incierta); la unidad queda «a medias» y Estados dice qué ya cambió en Google y qué
  falta. **Nada se revierte solo ni caduca por un temporizador** (lo «caducado» solo
  se decide al ir a enviar): una unidad a medias sigue así
  hasta que se completa o Ángel pulsa «Deshacer». Deshacer primero para los
  reintentos y reconcilia el origen por id de operación; después revierte los dos
  lados con la condición de versión (si el origen sí se aplicó y no cambió, también se
  revierte; si cambió, queda como conflicto). Revertir una creación propia en Google
  es parte de ese deshacer confirmado, no un borrado nuevo. Lo que espera solo se
  envía cuando su requisito se completa y tras volver a validar su hueco (libre y en
  el futuro); si ya no vale, no se escribe nada, queda «caducada» en Estados con
  «Replanificar» y la IA solo vuelve a proponer cuando Ángel abre ese flujo (la IA
  nunca se ejecuta sola). Prueba: confirmación tardía de Todoist y de Notion después
  de pulsar Deshacer.
  Una propuesta con varias escrituras (dividir, quitar varios bloques) comprueba
  antes las versiones de todo lo que va a tocar; si alguna ya no coincide, no escribe
  nada. Si aun así una falla a mitad (cambio entre la comprobación y la escritura, o
  sin conexión), se aplica la misma regla de «a medias»: Estados lista qué escrituras
  se aplicaron y cuál falta, el resto se reintenta solo y «Deshacer» revierte solo las
  aplicadas. Prueba: dos bloques a quitar, el segundo rechazado por etag.
  Reintentos de una unidad a medias: solo ante red, 5xx o 429, con espera creciente
  (respetando `Retry-After`). Antes de cada reintento se lee el campo y su versión
  (`updated_at`, `last_edited_time`). Si el campo ya tiene el valor de destino, o una
  creación con el id de Deep Work devuelve 409 y al leerla no está cancelada, cuenta
  como aplicada (se lee y entra en la lista de aplicadas que Deshacer revierte). Si
  está cancelada (alguien la borró en Google), es un conflicto, no una aplicación:
  Google conserva el id borrado y vuelve a responder 409 (medido en el bloque 0). Si ese mismo campo cambió a otro valor
  desde la confirmación (otro campo no cuenta, igual que en «conflicto») o la fecha de
  destino ya pasó, no se envía y queda «conflicto» o «caducada» con «Replanificar».
  En Notion, cualquier respuesta de una creación que no sea 2xx ni un rechazo claro
  (también 5xx) la deja «incierta» y nunca se reintenta sola. Un bloque nuevo se
  enlaza a la tarea por el id local de Deep Work (en `extendedProperties.private`); el
  id del origen solo se guarda en local, así que no hay una segunda escritura en
  Google. Otro 4xx (borrada, sin permiso, propiedad que ya no existe, token revocado) detiene el
  reintento y queda como error por elemento en Estados, con la unidad a medias.
  Deshacer en una actualización reconcilia leyendo campo y versión (el id de
  operación solo sirve para encontrar creaciones); si hay una petición en vuelo,
  espera a su plazo más 2 min; sin conexión, la unidad queda «deshaciendo…». Lo que
  llegue al origen después de deshacer se trata como cambio externo (conflicto), no
  como escritura propia. Pruebas: cambio en el móvil antes del reintento (no se pisa),
  tarea borrada antes del reintento (para y avisa), petición en vuelo al deshacer
  (acaba en conflicto visible, nunca en «deshecho» falso).
  Límite declarado: Google rechaza de forma atómica una escritura sobre otra versión
  (`If-Match` con etag); Todoist y Notion, según su documentación, no. En ellos queda
  una ventana de menos de 1 s entre leer y escribir. El bloque 0 comprueba por origen
  si existe escritura condicionada; si no, la garantía es: lectura justo antes de
  escribir, relectura justo después y, si la versión saltó más de lo esperado, la
  unidad pasa a «conflicto» con el valor anterior visible (historial de actividad de
  Todoist, versiones de Notion) para que Ángel elija. Prueba: edición intercalada
  entre la lectura y la escritura con un servidor simulado.
  Deshacer va en orden inverso: un requisito no se revierte mientras siga aplicado
  algo que depende de él (p. ej. «Diseño» no vuelve a su hora si «Práctica 4» no se
  pudo deshacer porque cambió en Google); queda «no se puede deshacer: depende de …»,
  también tras un fallo o un reinicio. Prueba con ese caso.

### Bloque 0: escritura y sincronización medidas (08/11/2026)
Con datos de prueba (calendario «Deep Work pruebas», sección «Deep Work pruebas» de
Todoist); scripts del sondeo fuera del repositorio.
- **Google:** `If-Match` con etag antiguo → 412 en PATCH y DELETE; con etag vigente → 200
  / 204. Crear con el mismo id → 409. `extendedProperties.private` se conserva y se puede
  buscar (`privateExtendedProperty`). Lectura incremental con `syncToken` ve el cambio
  en 0,25 s; escritura 0,46–0,52 s.
- **Todoist:** sin escritura condicionada (la API v1 no documenta `If-Match`). Un
  comando repetido con el mismo `uuid` devuelve «ok» y no duplica (1 copia). La
  versión utilizable es `updated_at`, que cambia en cada edición. Lectura incremental
  con `sync_token` ve el cambio en 0,28 s; escritura 0,51–0,55 s.
- **Notion:** sin escritura condicionada según su documentación (`conflict_error` 409
  es un choque transitorio, no una comprobación de versión); se mide con la base de
  pruebas en el bloque de Notion.
- **iPhone (Tiempo de uso): pasa.** Con Acceso total al disco, Biome
  (`streams/restricted/App.InFocus/remote/<dispositivo>`) guarda intervalos por app del
  iPhone con inicio y fin (4 semanas, ~10.000 eventos); el último llegó al Mac 8 min
  después de ocurrir (objetivo ≤ 1 h). `knowledgeC.db` solo tiene el Mac. Riesgo: el
  formato (SEGB + protobuf) no está documentado y puede cambiar con macOS; el lector
  debe fallar de forma visible («iPhone no disponible») y nunca bloquear el resto.
  Deep Work necesitará su propio Acceso total al disco.
- **Rendimiento:** sin medir. La copia de desarrollo solo arranca en modo producción:
  usa el `state.json` y las preferencias reales, abre ventana y notch encima de lo que
  haya en pantalla y accede al calendario real. Hace falta un modo de medición (estado
  en carpeta temporal, sin ventana, calendario simulado) antes de medir; mientras,
  vale la línea base anotada (CPU 0,0 % en reposo, ~33 MB).

### IA local aislada (medido el 08/11/2026)
`claude -p --model haiku --tools "" --strict-mcp-config --mcp-config '{"mcpServers":{}}'
--setting-sources "" --no-session-persistence --system-prompt …` (Haiku desde el 09/11/2026, por decisión de Ángel):
- sin herramientas, sin MCP y sin CLAUDE.md ni ajustes de Ángel; una petición que pide
  leer `/etc/hosts` no ejecutó ninguna herramienta (1 turno);
- ~1.000 fichas de contexto frente a ~36.000 sin aislar; respuesta mínima en
  1,8–2,0 s frente a 5 s.
- La salida se trata como datos no fiables: solo se acepta JSON de propuestas con
  esquema; el texto que imite llamadas a herramientas se ignora (se observó).
- La sesión de Claude Code de Ángel caduca entre el 10 y el 13/11; la app debe
  avisar y usar `claude setup-token` o un nuevo inicio de sesión.

### Qué recibe la IA
Siempre: lo escrito en el chat. Nunca: títulos de ventana, webs, notas de tareas,
credenciales, ni otros archivos que los que Ángel lista en `organizer.json` › `assistant.notes`
(decisión del 09/11/2026: el chat libre lee sus memorias de organización y sus reuniones). Además, por flujo (la prueba compara la petición con esta
tabla):
| Flujo | Se envía |
|---|---|
| Organizar mañana / Replanificar | Tareas (también las atrasadas), bloques, eventos y rutinas del día; profundo real por franja horaria de las últimas 4 semanas, sin el iPhone (totales, sin apps); horas de foco reales (con 10 sesiones en 5 días) y desvío de estimación por proyecto (con 5 tareas cerradas) |
| Cierre (se genera al abrir el aviso, no antes) | Tareas pendientes de hoy y atrasadas; tareas cerradas hoy con su hora; bloques y lo real de hoy, con lo ya apuntado (ids de «Tareas hechas» y líneas de «Trabajo hecho»); intervalos de uso de apps del Mac y del iPhone de hoy (app, inicio, fin); hilos de T3 Code de ayer y hoy (título, proyecto, cuándo escribió y sus últimos mensajes); desvío de estimación por proyecto (con 5 tareas cerradas). «Hoy» dura hasta las 5:00 |
| Bandeja | Tareas de la bandeja (título, proyecto, origen, veces aplazada) y huecos libres de la semana |
| Repaso | Totales de la semana o el mes y de las 3 anteriores; minutos de iPhone por franja horaria; desvío de estimación por proyecto |
| Pregunta al historial | Lo anterior, solo del periodo preguntado |
| Chat libre del panel de Claude | Tareas de hoy a una semana, la bandeja y hasta 30 tareas hechas (título, proyecto, origen, hora de cierre; las últimas primero); bloques con lo real y lo ya apuntado, eventos y rutinas de esos días; uso de apps del Mac y del iPhone de hoy; huecos libres; profundo real por franja, horas de foco, desvío de estimación por proyecto y totales de las últimas semanas; memorias de organización (instrucciones del Organizador y ACTIVE.md de cada ámbito, 20 000 caracteres como máximo cada una, desde el principio) hilos de T3 Code de ayer y hoy (lo que escribió Ángel y el principio de la última respuesta del agente, 400 caracteres en una línea, leído sin escribir de `~/.t3/userdata/statev2.sqlite`; 25 hilos, 6 mensajes de 280 caracteres como máximo; «hoy» dura hasta las 5:00) y resúmenes de reuniones de las últimas 2 semanas (base de Notion `assistant.meetings`, 10 como máximo, 6 000 caracteres cada uno; solo lectura, caché de 15 min). Lo que no se pudo leer llega como nota «Sin leer». Claude empieza con «Mirado: …» (se muestra como «Ha mirado …») y solo cambia algo mediante la lista que Ángel aplica |

### Apuntar lo hecho en bloques pasados
Desde el chat o el Cierre, Claude puede proponer `noteDone` (una tarea, pendiente o hecha, en
«Tareas hechas» del bloque) y `noteWork` (una línea de lo que muestran los hilos de T3 Code,
en «Trabajo hecho» del bloque). Solo en bloques propios que ya empezaron; no completa la
tarea (para eso va `complete`) ni repite lo ya apuntado. Se escribe en la descripción del
evento de Google tal como está al guardar y «Deshacer» devuelve la descripción anterior.

### Bandeja en el origen
«Esperando a alguien» y «Algún día» se guardan en el origen: etiqueta `esperando` /
`algun-dia` en Todoist; propiedad de estado configurada por base en Notion. Una
propuesta que no cambia nada no cuenta ni se aplica.

### MCP propio
Token propio en un archivo `0600` de la carpeta de datos de la app
(`Organizer/mcp-token`), por decisión: así arrancar el servidor nunca pide el
llavero. Solo lectura y creación de **propuestas** que aparecen en
Deep Work para confirmar; nunca escribe en los orígenes.

## Criterios por categoría
Las cifras marcadas «sin medir» se confirman en el bloque 0 antes de fijarlas.
Datos de prueba: un calendario «Deep Work pruebas» en Google, un proyecto
«Deep Work pruebas» en Todoist y una base de pruebas en cada espacio de Notion, que
crea Ángel (pendiente). Ninguna prueba toca datos reales.

### Código
| Criterio | Cómo se comprueba |
|---|---|
| Dueños, dependencias entre módulos, imports y separación código/tests | `zsh scripts/check.sh` (`verification/contracts.py`); cada módulo nuevo (Tasks, Activity, Assistant, Sync, MCP) declara su contrato |
| Solo Sync escribe en los orígenes, y solo tras una confirmación | Contrato: Assistant y MCP no dependen de Sync; prueba que intenta escribir sin confirmación y falla |
| IA aislada | Prueba que comprueba los argumentos de lanzamiento de `claude` (arriba) y que una salida con llamadas fingidas no produce acciones |
| Estilo y riesgos | SwiftLint con configuración del repo: código nuevo sin avisos; el antiguo no empeora (línea base 08/11: 7.426 avisos por defecto, 96 `force_cast`) |
| Código muerto | Periphery sobre el código nuevo, con la configuración del bloque 0 |
| Sincronización | Por origen, con datos de prueba: alta, edición, conflicto, sin conexión, reintento con el mismo id, resultado incierto con caída antes de guardar la respuesta (por origen), sesión empezada desde un evento ajeno que lo deja intacto, propuestas dependientes desmarcadas, ninguna propuesta sobre un evento o rutina, bloque movido en Google a otro día sin escritura en el origen, migración de sesiones antiguas con sus marcas, deshacer con y sin cambio posterior, sin duplicados tras reinicio, un elemento fallido que no detiene el resto, migración reanudada tras caída |

### Rendimiento
Política de consultas: rápida con la ventana abierta o una sesión en marcha; cada
60 s con todo cerrado; nada con el Mac en reposo.
| Criterio | Objetivo | Cómo se mide |
|---|---|---|
| Cambio hecho en Deep Work visible en su origen | ≤ 2 s (sin medir; Notion puede necesitar más por su límite de peticiones), leyendo el origen por su API | Prueba automática con datos de prueba |
| Cambio en Google / Todoist / Notion visible en Deep Work, ventana abierta | ≤ 15 s / ≤ 10 s / ≤ 30 s (sin medir) | Ídem: escribir por API y cronometrar hasta que aparece |
| Ídem con la ventana cerrada | ≤ 60 s | Ídem |
| Sincronización continua | 0 cambios perdidos ni duplicados en 8 h | Comparación del registro con el origen |
| CPU en reposo, ventana cerrada | < 1 % de media en 10 min (línea base 0,0 %) | `ps`/`top` sobre una copia de desarrollo |
| CPU con temporizador del notch | < 2 % de media | Ídem |
| Fluidez del notch | Tirones < 5 ms/s de media en 20 aperturas | Instruments (Animation Hitches) |
| Memoria | < 200 MB (línea base ~33 MB) | `ps -o rss` |
| Energía | Impacto energético medio < 1 en 10 min | `top -stats pid,power` |
| Primera palabra de la IA | ≤ 3 s | Cronómetro en el panel, con el lanzamiento aislado y salida en streaming (aislado mide 1,8–2,0 s completo) |

### Registro automático
| Criterio | Cómo se comprueba |
|---|---|
| Apps del Mac: tiempo por app dentro de ±5 % frente a un registro manual de 1 h | Prueba guiada con apps conocidas |
| Inactividad: tras 5 min sin entrada no cuenta como uso | Prueba con adaptador simulado y una manual |
| iPhone: intervalos por app con inicio y fin que llegan al Mac en ≤ 1 h | Prueba técnica del bloque 0; si falla, sale de la v1 |
| Atribución del uso | Regla única: lo real de un bloque es el tiempo de su sesión menos el iPhone. Cada sesión guarda el id del bloque desde el que se inició (o ninguno); lo real se asigna por ese id, nunca por coincidencia de horas, y un exceso sigue perteneciendo a su bloque. El iPhone sin sesión cuenta en el bloque donde empieza; bloques contiguos no comparten tiempo. Sin sesión, un bloque no acumula real (solo se ve el rayado del iPhone). El uso del Mac fuera de una sesión queda como «sin sesión · app · minutos» (o «sin planificar» fuera de bloques), nunca como una tarea inferida; Ángel puede asignarlo a una tarea | Prueba con adaptador simulado |
| Sin duplicar tiempo Mac + iPhone | Si coinciden, el iPhone se pinta encima y los totales no suman dos veces |

### UX
| Criterio | Cómo se comprueba |
|---|---|
| Cada parte tiene un uso y no duplica otra | Revisión contra ORGANIZER-DESIGN.md |
| El ciclo diario se completa sin pantallas invisibles | Recorrido cognitivo sobre maquetas (ahora) y sobre la app (cada bloque) |
| Problemas de usabilidad | Evaluación heurística de Nielsen; ninguno con gravedad ≥ 3 abierto |
| Riesgos del pre-mortem | Cada riesgo tiene su prueba o contrato en este documento |
| Uso real | Ángel usa la app 5 días laborables y confirma que sustituye a lo que usa hoy |

### UI
| Criterio | Cómo se comprueba |
|---|---|
| Base común: mismas piezas, fuente y tokens | Tokens en un único archivo Swift; prueba que falla si una vista usa un color literal |
| Contraste: texto ≥ 4,5:1; bordes e iconos que informan ≥ 3:1 (WCAG 1.4.3 y 1.4.11) | Prueba unitaria sobre la tabla de tokens (pares texto/fondo y borde/fondo), incluidos los del notch oscuro |
| El relleno real y el rayado del iPhone siempre tienen texto equivalente | Cada bloque hecho dice «1 h 40 de 2 h · iPhone 15 min» en Día, 3 días y Semana; en bloques cortos va en la misma línea y siempre en su etiqueta de VoiceOver |
| Zonas de clic ≥ 24 px | Prueba de layout sobre las vistas renderizadas fuera de pantalla |
| Sin solapes ni recortes | Renders fuera de pantalla de cada pantalla, como los del notch, comparados con capturas aprobadas |
| Etiquetas para VoiceOver | Árbol de accesibilidad de cada vista con nombre en todos los controles |

### Datos y seguridad
| Criterio | Cómo se comprueba |
|---|---|
| Nada se escribe sin confirmación salvo la excepción declarada | Contratos y pruebas de arriba |
| Los datos de actividad no salen del Mac sin saberlo | El panel de la IA muestra siempre «qué se envía»; prueba sobre el contenido de la petición |
| Permisos y credenciales declarados | Tabla de abajo, igual en la app |

## Flujo de datos y permisos
| Origen o destino | Vía | Credencial o permiso | Sale del Mac |
|---|---|---|---|
| Google Calendar | API de Google | OAuth (app propia publicada en Google Cloud para que el token no caduque a los 7 días); llavero | Sí, a Google |
| Sesiones terminadas | API de Google (eventos propios) | La misma | Sí, a Google (ya ocurre hoy) |
| Todoist | API, sincronización incremental | Token en el llavero | Sí, a Todoist |
| Notion personal y Notion Budgy | API | Un token de integración por espacio; llavero | Sí, a Notion |
| Uso del Mac (apps) | `NSWorkspace` e inactividad | Ninguno | Solo lo que se pregunta a la IA (abajo) |
| Uso del iPhone | Screen Time compartido, base local de macOS | Acceso total al disco, que concede Ángel | Solo lo que se pregunta a la IA (abajo) |
| Calendarios de otras cuentas | EventKit, solo lectura | Permiso de Calendarios (ya concedido) | No |
| IA | `claude -p` aislado | Sesión de Claude Code de Ángel | **Sí, a Anthropic**: lo de «Qué recibe la IA» |
| MCP propio | Canal local | Token propio en un archivo 0600 de la carpeta de datos (por decisión) | No |
| Almacenamiento | Archivo local de Deep Work | — | No |

No se usan Accesibilidad, Automatización, grabación de pantalla ni notificaciones del
sistema: el aviso de cierre y los de descanso salen en el notch, que ya existe. El
atajo global ⌥Espacio se registra con `RegisterEventHotKey` (Carbon), que no pide
permisos; nunca con un monitor global de teclado.
