# Control local de historial

La aplicación instalada debe incorporar esta versión y estar ejecutándose. El
cliente `scripts/deep-work-history.py` intercambia archivos con el proceso de
Deep Work en `~/Library/Application Support/Deep Work Control/`; no abre ni
escribe el documento de sesiones. El proceso propietario procesa cada petición
en el hilo principal mediante los comandos de historial y su journal normal.
No instala un servicio, agente persistente ni programación.

Para una edición autorizada, leer primero el identificador exacto:

```sh
python3 scripts/deep-work-history.py read ID-DE-SESION
python3 scripts/deep-work-history.py edit ID-DE-SESION --version VERSION-RECIBIDA --kind shallow --objective 'Objetivo' --note 'Nota'
```

La versión es efímera y se invalida al cambiar el registro o reiniciar. La
edición solo admite objetivo, tipo y nota; preserva los tiempos. Un conflicto
rechaza la escritura: leer de nuevo y revisar antes de decidir. Si el cliente
agota el plazo, la operación podría haberse guardado; leer antes de reintentar.
La respuesta acredita el guardado local, no la sincronización de Google. Los
campos `calendarConflicts` y `pendingHistory` señalan problemas conocidos, no
certifican el estado remoto. Para conservar un evento de Calendar ya corregido,
`keep_calendar ID-DE-SESION --version VERSION-RECIBIDA` usa el mecanismo de
resolución existente solo si hay exactamente un conflicto de esa sesión y el
evento todavía existe. No envía una edición del evento. Varios conflictos o un
evento ausente se rechazan para revisarlos; un fallo puede ocurrir después de
resolverlo, por lo que debe consultarse de nuevo antes de reintentar.

`python3 scripts/deep-work-history.py notch` devuelve si el panel existe, si
debería mostrarse, su visibilidad, espacio activo y contadores de presentación,
sin incluir objetivo ni contenido de la sesión. No altera ventanas.

El directorio es privado para el usuario local (0700); el archivo de acceso y
las solicitudes usan 0600 y un token de cada proceso. Un lock impide que dos
instancias del canal compartan dueño. Esto evita acceso de otras cuentas y
peticiones accidentales, pero **no es una frontera frente a procesos maliciosos
de la misma cuenta**, que tienen acceso a los archivos del usuario. No exponer el
directorio en red ni registrar los tokens. Si el proceso cae tras reclamar una
petición, no se repite automáticamente; pueden quedar archivos temporales con
datos del pedido, que deben retirarse únicamente cuando se haya aclarado su
resultado. La app anterior a esta interfaz no responde a estas solicitudes.

## Foco (integración con T3)

Operaciones para `integrations/t3/` (orden `deep-work-t3`). Todas responden `ok` o `error`:

- `focus_status`: devuelve `active` (id, fase, tipo, modo, objetivo, inicio, `targetMs`, `elapsedMs`, `remainingMs` y
  tarea) y `lastFinished`. En prórroga (pasado el objetivo, el temporizador sigue como cronómetro) `active` trae
  además `overtimeFromMs`, el objetivo original; `remainingMs` deja de tener sentido.
- `focus_start {minutes 1…480, objective ≤180, kind deep|shallow, task?}`:
  - Para una o varias tareas, el panel y el comando usan `focus_start_block` con `tasks` (1–30 identificadores). Así una versión antigua no puede ignorarlas y arrancar un temporizador suelto.
  - Reutiliza el bloque que ya contiene todas las tareas a esta hora o crea uno desde el minuto actual. La primera recibe el foco y el estado incluye las demás en `blockTasks`.
  - Sin organizador, una petición con tareas devuelve `unknown_task`. Un temporizador libre puede arrancar con el aviso `no_organizer`.
  - Si Calendar rechaza un bloque con tarea, devuelve `calendar_block_failed` y no inicia la sesión. Solo un temporizador sin tarea puede empezar con ese aviso.
  - Errores: `busy` (ya hay sesión) y `unknown_task`.
- `focus_pause`, `focus_resume`, `focus_finish`: devuelven `invalid_state` si no encajan con la fase actual.
  - Con `id` opcional, devuelven `stale_session` si la sesión abierta es otra, y no la tocan.
  - Al terminar una sesión, venga de donde venga, la app ejecuta `deep-work-t3 auto-close ID`. La ruta del lanzador
    está en `~/Library/Application Support/Deep Work T3/launcher`, que debe ser del usuario y no escribible por otros.
    No se ejecuta nada si ese archivo no existe.
- `focus_tasks`: tareas abiertas del organizador, las de hoy primero, hasta 120.
- `focus_sync`: vuelve a leer ya Notion y Todoist con la misma recarga que «Reintentar» (si la app aún está arrancando o
  hay una en curso, espera y lee otra vez) y responde al terminar; el cliente espera hasta 3 min. `sync` trae `syncedAt`, `tasks` (abiertas),
  `origins` (`name`, `status` `ok`/`error`/`off` y `note` con el motivo) y `localError`. Sin organizador responde
  `no_organizer`. Sirve tras crear una tarea en su origen: con la ventana oculta y sin sesión, la app solo relee cada
  5 min.
- `sessions {from, to}`: sesiones en ISO 8601, con un rango de hasta 62 días y 200 sesiones. Incluye la sesión abierta
  con su tiempo en vivo, las tareas trabajadas y los tramos de foco sin pausas (`segments`).

La versión anterior de la app responde `invalid_fields` a estas operaciones. El cliente lo traduce como «instala la
versión nueva».

## Organizar (IA por MCP)

Operaciones para `integrations/mcp/`, con sus campos en `assistant` y la respuesta en `assistant` (un objeto si `ok`; si no, la frase que dice qué hacer,
con el código en `error`): `assistant_day`, `assistant_search`, `assistant_time`, `assistant_plan` (vista previa), `assistant_apply`, `assistant_note`, `assistant_complete`,
`assistant_work`, `assistant_claim` y `assistant_undo`. Los campos están en `AssistantRequest` y las reglas en [integrations/mcp/README.md](../integrations/mcp/README.md).

- Contestan cuando la escritura termina, fuera de la pasada que las encontró; de una en una (si hay otra en marcha espera hasta 20 s, y después contesta `ocupado`).
- Exigen el organizador (`no_organizer`). Una app anterior responde `invalid_fields`.
- La respuesta aparece con su nombre cuando ya está entera (antes, `.partial`), para que nadie lea media respuesta.
