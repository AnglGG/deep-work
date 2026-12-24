# Sincronización: cómo se usa

`native-swift/Sync/Domain` (módulo `SyncDomain`, solo Foundation, macOS 14 e iOS 17, compila en Swift 5 y 6).
El Mac es quien habla con Google, Todoist y Notion. Los clientes (**iPhone** y **Claude**, un servidor local en el Mac) leen
una **foto** y dejan **órdenes**. Nadie más que el Mac cambia nada.

| Pieza | Para qué |
|---|---|
| `SyncPicture` | Lo que se pinta: `tasks`, `blocks`, `work` (sesión en marcha), `reminders`, `doneToday`. Sin notas ni invitados; enlaces, solo el de «Abrir» (`SyncTask.link`) y el de «Unirse» (`SyncBlock.meet`) |
| `SyncOp` | Un cambio: apuntar, completar, fecha, bloque, sesión, recordatorio |
| `SyncOrder` | Un gesto o un lote: **se aplica entero o nada** y se deshace de una vez |
| `SyncClient` | El extremo de un cliente: cola en disco, pinta al momento, sincroniza |
| `SyncDesk` + `SyncHost` | El extremo del Mac: aplica cada orden una vez y publica la foto |
| `SyncTransport` | Por dónde viaja: `MemorySyncTransport` (pruebas y vistas previas), `FolderSyncTransport` (dos procesos del mismo Mac), CloudKit (`SyncAdapter`) |

## Un cliente

```swift
let client = try SyncClient(transport: transport, folder: carpetaPropia)   // una carpeta por cliente, siempre la misma
client.onChange = { … }                 // repinta con client.picture

let order = try client.perform([.createTask(id: UUID().uuidString, title: "Pagar el gimnasio", due: SyncDue(day: "2026-12-24"))])
await client.sync()                     // al hacer un gesto, al abrir, al volver a primer plano y al llegar un aviso
try client.undo(order.id); await client.sync()
```

- `perform` guarda en disco **antes** de volver y `client.picture` ya lo incluye. Si lanza, no se guardó: dilo y no cierres el campo.
- `client.picture.list(now:)` es la lista ya ordenada (atrasadas, hoy, próximas, sin fecha) sin lo que está en un bloque por venir.
- `doneToday` es lo hecho hoy con su hora. Se deshace con `.completeTask(id:done: false)`.
- `client.notices`: lo que no salió, con el motivo y la orden completa. `retry(id)` insiste sobre lo que hay ahora en el Mac; `dismiss(id)` lo da
  por visto. **Enséñalos siempre**: ahí está el texto que Ángel escribió. `conflict` distingue «en el Mac lo cambiaste» de un error.
- `client.pending` / `waiting`: sin respuesta todavía y por qué espera. `photoAt`: de cuándo es la foto (`nil`: aún ninguna).
- `needsUpdate`: el Mac es más nuevo; se sigue apuntando. `problem`: último error de red o de iCloud.
- Todo en el hilo principal (`@MainActor`).

### Gestos del móvil

| Gesto | Órdenes |
|---|---|
| Apuntar con proyecto o prioridad | `.createTask(id:title:due:detail: SyncTaskDetail(project:priority:minutes:))`, con el nombre del proyecto tal como lo enseña la lista |
| Apuntar con un enlace | `detail: SyncTaskDetail(link: TaskLink.clean(url))`. `TaskLink` (en `TasksDomain`) quita usuario, contraseña y sesiones, y solo deja `http`, `https`, `file` y `message`; `nil` es que no se guarda. `TaskLink.name` da el texto corto |
| Apuntar con hora | `.createTask` (si es tarea) y `.createBlock(id:title:span:tasks:)` en el mismo `perform` |
| «¿Qué haces a las 13:00?» | `.createBlock` con la tarea en `tasks` |
| Mover o estirar | `DayPush` y luego `SyncGesture.arrange(slots, overflow:, in: client.picture, today:)` |
| +15 min | `.changeBlock` del bloque en marcha, con el final nuevo; la cuenta atrás lo sigue. Otro inicio se rechaza: ya está empezado |
| Llevar un bloque a otro día | `.changeBlock` y, si su tarea tenía la fecha del día viejo y no se repite (`repeats`), `.setDue` en la misma orden |
| Empezar o seguir | `.startWork(block:at:)` |
| Pausar | `.pauseWork(block:title:since: work.since, at:)` |
| Terminar | `SyncGesture.finish(work, at:, in:, today:)`: lo pendiente vuelve a la lista con fecha de hoy |
| Cambiar de sesión | terminar una y empezar otra **en el mismo `perform`** |
| «Lo hice» | `.logWork(block:title:span:)` |
| Cumpleaños | `.addReminder(SyncReminder(… yearly: true))` |

Para `DayPush`/`DayGaps`: `DaySlot(id: b.id, start: b.span.start, end: b.busyUntil, fixed: !b.movable || b.finished)`. Al volver, pasa a
`arrange` solo los que no sean `fixed`.

## Claude

La puerta MCP (`integrations/mcp` → `OrganizerAssistant`) usa las mismas órdenes y **el mismo ejecutor**. Como vive dentro de la app, no pasa por un transporte:

```swift
let sync = try organizer.orders()                    // se crea al usarlo; no enciende iCloud ni nada más
let leido = sync.picture(of: dia).reading(dia, day: "2026-12-21")
let r = try await sync.desk.submit(cambios, id: idDelPlan, reading: [leido], title: "Organizar la tarde")
```

`r.outcome`: `.done`, `.conflict` o `.refused`; `nil` si espera, con el motivo en `r.waiting` (sigue sola). El mismo `id` es la misma orden, también tras reiniciar.

## Lotes (iguales para todos)

- **Entero o nada**: se comprueba todo antes de tocar nada; si algo se rechaza a mitad, al final o **más tarde**, el Mac deshace el resto. Menos una sesión que se paró o terminó hace más de dos minutos: no vuelve a contar sola, y se dice.
- **Google, una sola espera**: todos los cambios salen seguidos y se espera a la vez.
- **Un solo «Deshacer»** (`client.undo(id)`, o las órdenes de `SyncOrder.undoing` con `undoes:`), que **no pisa lo que Ángel cambió después**: si algo del
  lote ya no está como quedó, no se deshace nada y se dice.
- **Lo que el Mac apartó solo** (una sesión que se alarga) no es un cambio de nadie: lo que pida el iPhone sobre la hora de antes vale. Y si esa sesión
  había terminado antes sin que el Mac lo supiera, los bloques vuelven a donde estaban.
- **Si el día cambió** desde la lectura (`reading:`), se rechaza entero con `.conflict`. Cuentan bloques, sesión y tareas con fecha hasta ese día; que pase el
  tiempo no. Un cliente lo saca de `client.picture.reading(of:calendar:)`, una por día.
- Los ids los crea el cliente (`UUID().uuidString`) y sirven dentro del mismo lote: crear una tarea y su bloque va en una orden.

## Reglas que garantiza

1. **Nada se pierde.** Una orden sale de la cola solo cuando una foto dice que el Mac la tiene. La app del Mac apagada, sin red o cortada a mitad
   solo retrasa.
2. **Nada se duplica.** El Mac recuerda cada id 30 días después de retirarse su registro. Si murió aplicando una orden, la repite sabiendo que puede estar a medias.
3. **Las respuestas viajan dentro de la foto** que ya incluye el cambio: el móvil deja de pintarlo encima justo entonces.
4. **Los dos cambian lo mismo:** gana lo que ya hay en el Mac y el cliente recibe un aviso para insistir. Se compara con el valor que vio (`from`), nunca con
   relojes. Completar no choca nunca. El tiempo trabajado se acepta siempre, aunque el bloque ya no exista.
5. **Orden:** por el número de cada cliente. Si una orden espera, esperan las que tocan lo mismo; las demás siguen.
6. **Un «no» de Google se dice siempre**, también si llega después de cerrar y reabrir el Mac: queda en disco, junto a la cola, hasta que se dice en el
   aparato que lo pidió, una vez. Primero se vuelve a leer ese calendario entero (sin red, espera): un bloque que Google no quitó no se crea otra vez, y
   vuelve con sus tareas. Luego la orden entera vuelve atrás (pasadas 24 h su contenido ya no se guarda: vuelve solo lo rechazado); el iPhone recibe su aviso (`late`), y lo de Claude (`unheard`) y lo del propio Mac salen
   en el aviso de la ventana hasta que Ángel los lee (`OrganizerRefusals`). Con Google caducado no hay rechazo: el cambio espera a que Ángel vuelva a entrar.
7. **Versiones:** `needs` dice la versión mínima para leer. Una orden más nueva espera en el Mac («Actualiza Deep Work en el Mac»); una foto más nueva
   deja la anterior en pantalla.

## En el Mac

`Composition/Desktop/OrganizerSync.swift`, el único ejecutor. Hacia otros aparatos está **apagado**: solo publica y escucha si alguien llama a
`organizer.startSync(["icloud": …])`, y nadie lo hace.

- Usa el motor de tareas, `CalendarController` y el de sesiones. La tarea creada lleva el id del cliente hasta Todoist o Notion.
- «Que no se te olvide» es lo mismo que la columna del Mac (`columnMemos`) más los eventos de todo el día. Uno nuevo va a la lista «Deep Work» de Recordatorios.
- `FolderSyncTransport` sirve para otro proceso del mismo Mac: la carpeta se vigila y contesta en menos de un segundo.
- Con el Mac apagado, las horas del móvil se registran al volver, en su bloque, sin repetir las que el Mac ya midió. Lo que contó después de una pausa
  del móvil se recorta, y un bloque que sigue pasado de su hora por sus pausas se alarga lo que le quedaba.
- Una tarea borrada en el móvil y recuperada allí vuelve entera (notas, etiquetas): es el «Deshacer» del borrado, no una nueva.
- Una orden de calendario deja sin efecto el ⌘Z que hubiera pendiente en el Mac, para que no deshaga lo del móvil.
- Encender iCloud: [docs/SYNC-CLOUDKIT.md](../../SYNC-CLOUDKIT.md).

## Por qué así

- **Foto entera y no diferencias:** 250 tareas y 126 bloques ocupan 82 KB sin comprimir. Así el móvil nunca queda con un trozo viejo.
- **El Mac decide y no se fusionan dos copias (CRDT):** quien manda en los datos son Google, Todoist y Notion, y solo el Mac habla con ellos.

## Límites conocidos

- Con el Mac apagado nada llega a Google ni a Todoist hasta que se encienda. El móvil lo guarda y lo enseña.
- La foto cubre 14 días. Más allá se puede crear, mover y deshacer igual, pero el móvil no lo ve al confirmarse.
- Deshacer «Terminar» de una sesión que estaba en pausa la deja en marcha, no en pausa.
- Los clientes no se ven entre sí hasta que pasan por el Mac.

## Comprobarlo

`zsh scripts/turno.sh zsh scripts/verify.sh swift-sync-domain swift-sync-adapter swift-tasks-domain swift-calendar-adapter swift-desktop unit` y las reglas del iPhone.
Cada suite cuenta **historias al azar** (red, respuestas perdidas, disco, muertes, medianoche, cambios de hora, viajes, Mac e iPhone a la vez):

| Suite | Qué cuenta | Archivo |
|---|---|---|
| `swift-sync-domain` | Las colas y la foto, con dos clientes | `Sync/Domain/tests/StoryChecks` |
| `swift-tasks-domain` | El motor de tareas contra Todoist y Notion en memoria | `Tasks/Domain/tests/StoryChecks` |
| `swift-calendar-adapter` | La cola de Google en disco | `Calendar/Adapter/tests/OutboxStoryChecks` |
| `swift-desktop` | Las órdenes del iPhone en el organizador entero | `Composition/Desktop/tests/OrganizerStoryChecks` |
| `ios/Core` | La agenda, «Deshacer», la conexión y el archivo compartido | `Tests/PhoneCoreTests/*StoryTests` |

`SYNC_SEEDS=4000` cuenta tantas y `SYNC_FROM=300` empieza en esa semilla. La que falla dice su semilla: `SYNC_FROM=131 SYNC_SEEDS=1 SYNC_TRACE=1` la repite paso a paso
(en `swift-sync-domain`, `--stories calm|both SEMILLA SEMILLA+1`).
