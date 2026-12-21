# Destinos de un elemento creado en Deep Work

Rutas relativas a `native-swift/`. APIs: Todoist API v1 (`/api/v1/sync` item_add / `POST /api/v1/tasks`), Notion API 2022-06-28 (pages + property types), Google Calendar API v3 (Events resource).
Tablero Notion leído por MCP: «Tareas» `collection://d5bc9659-f532-473e-9cf1-aa8387fded1a` (workspace Cutmax + Budky › Seguimiento › Tareas).

## 1. Campo × destino

Leyenda: ✅ nativo · ◐ parcial/con pérdida · ✗ no existe · (DW hoy) = lo que ya escribe el adaptador.

| Campo editor | Deep Work local | Todoist (API v1) | Notion «Tareas» (esquema real) | Google Calendar (Events v3) |
|---|---|---|---|---|
| Título | ✅ (no existe aún) | ✅ `content` (DW hoy) | ✅ `Tarea` (title) (DW hoy) | ✅ `summary` (DW hoy) |
| Fecha | ✅ | ✅ `due.date` (DW hoy) | ◐ solo `Fecha límite` (date): DW la usa como fecha (NotionSchema la elige por nombre) → mezcla fecha y plazo. No hay «fecha de hacer» | ✅ `start.date`/`start.dateTime` (DW hoy) |
| Hora inicio | ✅ | ✅ `due.datetime` / `due.date` con `T…` (DW hoy, floating) | ◐ `Fecha límite.start` con hora + `time_zone` (DW hoy) | ✅ `start.dateTime`+`timeZone` (DW hoy) |
| Fin / duración | ✅ | ◐ `duration {amount, unit: minute\|day}` (no hay fin; DW hoy vía `setEstimate` tras crear) | ◐ `date.end` (rango) posible pero en «Fecha límite» no tiene sentido; `Story points` es complejidad, no minutos → ✗ | ✅ `end.dateTime` (DW hoy) |
| Todo el día | ✅ | ◐ implícito: `due.date` sin hora | ◐ implícito: date sin hora (`is_datetime`=0) | ✅ `start.date`/`end.date` (DW hoy) |
| Repetición | ✅ | ◐ `due.string` lenguaje natural («every mon») + `is_recurring`; no RRULE → traducción RRULE→texto con pérdida | ✗ (las plantillas repetidas de Notion no están en la API) | ✅ `recurrence[]` RRULE (DW hoy) |
| Prioridad | ✅ | ✅ `priority` 1–4 (4 = urgente; DW invierte) (DW update, no en create) | ✅ `Prioridad` select P1–P4 (DW update, no en create) | ✗ |
| Proyecto / lista / calendario | ✅ (lista local) | ✅ `project_id` + `section_id` (DW create: fijo `createProjectID`) | ◐ `Proyecto` (relation, DW solo lee); `Producto` select Cutmax/Budky/Ambos y `Área` select son lo más parecido | ✅ `calendarId` en la ruta (DW hoy, `draft.calendarID`) |
| Etiquetas | ✅ | ✅ `labels[]` por nombre (DW update) | ◐ `Tipo` (select, 1 valor, opciones fijas) / `Métrica` (multi_select, opciones fijas); no hay etiquetas libres | ✗ (solo `extendedProperties.private` invisible) |
| Descripción | ✅ | ✅ `description` (DW solo lee) | ◐ cuerpo de la página (`children` bloques) — DW solo lee (`notes`) | ✅ `description` (DW hoy) |
| Color | ✅ | ✗ (color solo en proyecto/etiqueta) | ✗ (color solo de opciones; como mucho `icon`) | ✅ `colorId` "1"–"11" (DW hoy) |
| Ubicación | ✅ | ✗ (solo recordatorio por ubicación, `reminder type=location`) | ✗ | ✅ `location` (DW lee, **no escribe**) |
| Videollamada (Meet) | ◐ (enlace guardado, sin crear sala) | ✗ (como mucho URL en `description`) | ✗ (como mucho URL en cuerpo) | ✅ `conferenceData.createRequest` + `conferenceDataVersion=1` (DW hoy) |
| Invitados | ✗ (no se puede invitar) | ◐ `assignee_id`: 1 colaborador de proyecto compartido, sin correo | ◐ `Responsable`/`Revisor` (people): solo usuarios del workspace, sin correo libre | ✅ `attendees[{email, displayName}]` + `sendUpdates` (DW hoy) |
| Recordatorios | ✅ (notificación local) | ◐ endpoint aparte (`reminder_add`, `minute_offset`), solo Pro | ✗ (no se pueden crear por API) | ✅ `reminders {useDefault, overrides[{method, minutes}]}` (DW hoy, al crear) |
| Tarea vinculada (bloque) | ✅ | ✗ (es la tarea misma) | ✗ (es la tarea misma) | ◐ `extendedProperties.private.deepworkURL` (DW hoy; invisible en Google) |
| Subtareas | ✅ | ✅ `parent_id` (DW hoy en create) | ◐ bloques `to_do` en el cuerpo; el tablero no tiene relación de subtarea | ✗ |
| Estado / hecho | ✅ | ✅ `item_close` / `item_uncomplete` (DW hoy) | ✅ `Estado` status: Backlog, Por hacer, En curso, En revisión, Hecho, Cancelado (DW hoy: abre «Por hacer», cierra «Hecho») | ✗ (`status` es confirmed/tentative/cancelled, no «hecho») |
| Tipo Deep / Shallow | ✅ | ✗ (◐ etiqueta) | ✗ (◐ `Tipo` no tiene esa opción) | ◐ hoy DW lo guarda **local** (`calendarOverrides`); en Google solo `eventType: focusTime` (calendario principal Workspace) o `extendedProperties.private` |
| Fecha límite (deadline) | ✅ | ✅ `deadline {date}` solo fecha (DW solo en restore) | ✅ `Fecha límite` (date) — choca con «Fecha» arriba | ✗ |

Tipos de propiedad del tablero: title (`Tarea`), status (`Estado`), select (`Prioridad` P1–P4, `Producto`, `Área`, `Tipo`), multi_select (`Métrica`), date (`Fecha límite`, `Empezado`, `Terminado`), number (`Story points`), people (`Responsable`, `Revisor`), checkbox (`Bloqueado`, `Sin revisión`), url (`PR`, `Origen`), relation (`Proyecto`, `Ciclo`, `Versión`, `Idea origen`), formula (`Ref`, `Aviso`, `Hace`, `Revisa`, `Orden`), created_time (`Creado`), unique_id (`ID`).
**No tiene `Deep Work id` (rich_text)**, que `NotionSource.create` exige (NotionSource.swift:176, NotionSchema.swift:61-67): hoy Deep Work no puede crear en este tablero hasta añadirla (el setup ofrece crearla).

## 2. Lo que ya escriben los adaptadores

### Todoist — `Tasks/Adapter/apis/domain_to_domain/TodoistSource.swift`
- `apply` :61. Create (`item_add`) :77-82 envía solo `content`, `due` (date/datetime floating), `parent_id` o el `project_id`/`section_id` fijos de configuración (:12-13, :24).
- Updates sueltos: `due` :67, `content` :68, `duration` :69, `priority` :70, `labels` :71-75, close/uncomplete :65-66, delete :83.
- `restore` :84-94 es el único que manda `priority`, `labels`, `duration`, `deadline`, proyecto.
- Huecos: create sin `priority`/`labels`/`description`/`deadline`/`duration`/`project_id` elegido; no hay `TaskChange` para descripción ni deadline (TaskChange.swift:3-19); recurrencia nunca (`due.string` no se usa); `Self.due` :138 descarta la recurrencia al reescribir.

### Notion — `Tasks/Adapter/apis/domain_to_domain/NotionSource.swift`
- `apply` :132, `create` :172-188: `title` + estado abierto + fecha + `Deep Work id`. Nada más.
- `properties` :227-252: estado (done/open/someday/waiting/setStatus), title, date (con `time_zone`), `estimateProperty` number, `Prioridad` select P1–P4.
- Proyecto solo lectura (`project` :292-304; relation → título). Cuerpo solo lectura (`notes` :107).
- Huecos: no escribe cuerpo (`children`), ni proyecto/Producto/Área, ni personas, ni Story points; create no manda prioridad; falta `Deep Work id` en el tablero; `dateProperty` cae en «Fecha límite» (NotionSchema.swift:113, nombres :168) → fecha y deadline son la misma columna.

### Google Calendar — `Calendar/Adapter/GoogleCalendarBackend.swift`
- `body` :721-753: `summary`, `description`, `start`/`end` (date o dateTime+timeZone si se repite), `extendedProperties.private.deepworkURL`, `colorId`, `attendees`, `conferenceData.createRequest`, `recurrence`, `reminders` (solo al cambiar).
- `query` :755 (`conferenceDataVersion=1`, `sendUpdates=all` con invitados). `planSave` :1255 (create: `id` idempotente + `reminders` :1267-1268). `createShown` :834, cola en `GoogleCalendarOutbox.swift`.
- Huecos: `location` se lee (:1611) pero **nunca se escribe**; el tipo deep/shallow no viaja a Google (se guarda en ajustes locales: `CalendarController.storeKind` Calendar/Domain/apis/domain_to_domain/CalendarController.swift:69); `PlannerBlockDraft` (Planner/UI/apis/domain_to_domain/PlannerBlocks.swift:241-265) no tiene campos de ubicación ni recordatorio.
- `CombinedCalendarBackend.swift:70-71` (`remote`): Google es el único escritor; los calendarios de EventKit son «solo lectura en Deep Work».

### Composición — `Composition/Desktop/`
- Tareas: `OrganizerCapture.createTask(_:)` :72 → `createTask(title:due:origin:minutes:)` :90 (create + `setEstimate` en una segunda unidad). Destino: `destination(id:)` :45, `captureContext` :51, `services.createIn` (OrganizerProduction.swift:70) y `OrganizerState.captureDestination` (DesktopOrganizer.swift:25). Resultado y deshacer: OrganizerWrites.swift:24.
- Bloques: `OrganizerBlocks.saveDraft` :285 → `fields` :272 → `createNow` :362 → `CalendarSchedule.createInBackground` (Calendar/Domain/apis/domain_to_domain/CalendarSchedule.swift:68). ⌘K bloque: OrganizerCapture.swift:105. Texto fijo «Bloque creado en Google Calendar.» (OrganizerBlocks.swift:287, :358).
- El editor de bloque (Planner/UI/PlannerBlockEditor.swift) solo conoce calendarios; no hay elección de destino tarea/evento.

### Deep Work local
- **No existe tarea local**: `TaskOrigin` = `todoist | notion | reminders` (Tasks/Domain/apis/domain_to_domain/TaskItem.swift:6-8). `tasks.json` (TaskStore.swift:20) es caché + libro de escrituras de orígenes remotos, no almacén propio. Lo más parecido a local es Recordatorios (RemindersSource.swift:88: crea con título, fecha, prioridad 4; sin etiquetas ni estimación).
- **No existe bloque local**: los bloques son eventos de Google; el tipo vive en `calendarOverrides` (Shared/Infrastructure/ScopedSettingsStore.swift:4).
- `organizer-state.json` (DesktopOrganizer.swift:136, struct :18-33) guarda vínculos (sesión→tarea, tareas por bloque, destino de captura, hechas), no elementos.
- Para «Deep Work» como destino hace falta: `TaskOrigin.local` + un `LocalTaskSource: TaskSource` que escriba en su propio archivo (p. ej. `local-tasks.json`), y un `CalendarBackend` local para bloques (o bloques locales en el mismo archivo) que `CombinedCalendarBackend.remote` acepte.

## 3. Regla al cambiar de destino

1. **Nunca en silencio.** Cada campo con valor se clasifica contra el destino nuevo:
   - ✅ nativo → se conserva y se traduce sin aviso (p. ej. prioridad Todoist 1–4 ↔ Notion P1–P4).
   - ◐ con pérdida → se conserva visible con una nota en línea bajo el campo: «En Notion se guarda como fecha límite» / «En Todoist la repetición se guarda como “cada lunes”» / «Solo personas de Notion».
   - ✗ sin equivalente → el campo **no se oculta mientras tenga valor**: queda tachado/atenuado con «Se perderá al guardar en Todoist». Si está vacío, se oculta.
2. **Aviso agrupado al guardar**: si hay campos ✗ con valor, el botón dice «Guardar en Notion · se perderán 3 campos» y un resumen lista cuáles (ubicación, Meet, invitados). Volver al destino anterior antes de guardar los recupera (el borrador conserva todo).
3. **Pérdidas expresadas de forma explícita y legible**, nunca metidas en propiedades inventadas:
   - Notion sin repetición: no escribir en una propiedad de texto (el tablero no la tiene y no se debe tocar su esquema sin permiso). Avisar «Se perderá: repetición» y, si el usuario quiere, añadir una línea al cuerpo («Se repite: cada lunes») — opción visible, no por defecto.
   - Descripción, Meet o ubicación hacia Todoist/Notion: opción «Añadir al texto» (descripción en Todoist, cuerpo en Notion) con prefijo claro («Lugar: …», «Meet: …»); si no, «se perderá».
   - Todo el día / duración en Notion: «Fecha límite» sin hora; duración ✗.
   - Deep/shallow hacia Google: guardarlo en `extendedProperties.private` (sin pérdida para Deep Work) y decirlo solo si el usuario abre el evento en otro sitio; hacia Todoist/Notion: ✗ con aviso.
4. **Campos obligatorios del destino**: Notion «Tareas» pide (por norma del usuario) `Producto`, `Story points`, `Responsable`; al elegir ese destino aparecen como campos nuevos, y si falta `Deep Work id` se bloquea guardar con «Falta preparar el tablero».
5. **Tarea ↔ evento**: pasar de tarea a Google crea un evento (hora/fin obligatorios); de bloque a Todoist/Notion convierte invitados, Meet, color, ubicación y recordatorios en ✗ con aviso.
