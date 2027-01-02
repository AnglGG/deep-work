# Deep Work en el iPhone

SwiftUI, iOS 26, solo iPhone, siempre en oscuro. Diseño y reglas: `docs/design-research/2026-12-21-cielo/`.

| Carpeta | Qué hay |
|---|---|
| `Core/` | Paquete Swift. `PhoneCore`: modelo (`Agenda`), cambios, lectura del campo, almacén, avisos y sincronización. Los demás módulos son enlaces a `native-swift/`: nunca copias |
| `Capture/` | App y extensión de compartir: el campo, su estilo, los avisos y `Capturing.save`, el camino de lo que se apunta desde fuera |
| `Share/` | «Compartir → Deep Work». Una página o un texto (`SharedPiece`); nunca carga la página |
| `App/` | Pantallas. `DayModel` aplica las reglas y guarda; `HoursView` y `BlockView`, el día; `Panels`, la lista y la ficha del bloque; `Editors`, la de la tarea y el bloque nuevo o editado (`BlockPlan`) |
| `Shared/` | App y widgets: archivo común, reloj, colores, Live Activity e intents de pausar y terminar |
| `Widgets/` | Widget «Ahora», Live Activity, isla y control «Apuntar» |

- **Quién sabe qué:** solo `Connection.swift` conoce `SyncDomain`; solo `CaptureParserReader.swift` conoce `CaptureParser`.
- **Sin leer no es vacío:** si `agenda.json` no se puede leer no hay `DayModel` ni agenda (`nil`), y con `Agenda.alone` el Mac aún no ha mandado nada: en ninguno de los dos se dice «Nada» ni «libre». Los widgets preguntan a `Glance`.
- **Todo cambio** es una función de `Agenda` y pasa por `DayModel.change` (disco, pantalla, bloqueo, avisos, envío). Se deshace con `AgendaUndo`.
- **Enlaces:** los limpia `TaskLink` (de `Tasks/Domain`). «Abrir» es el de la tarea; «Unirse», el de la reunión, desde 5 minutos antes.
- **Dónde está cada tarea** (`Agenda.bucket`, `board`): lo dice el Mac (`SyncTask.bucket`, con la regla `TaskBucket` de los dos) y aquí se cambia con `place` (`SyncOp.placeTask`); «Con fecha» es una fecha (`setDue`). Lo del bloque en marcha está «En curso» hasta que para.
  En la lista: deslizar a la derecha, «En curso» (o «Siguiente»); a la izquierda, «Más tarde», que pregunta para cuándo. Con un Mac anterior manda la fecha.
- **Planes** (`Plans.swift`): un recordatorio propio de uno o varios días (`Reminder.isPlan`) con sus tareas dentro; encima de las horas (`PlanHead`), una línea en la semana y los grupos de «Más tarde». Se crean y cambian con `SyncOp.setPlan`.
  Lo que les falta vuelve solo (`NudgePlan`): mañanas de antes, la víspera por la tarde si se apuntó tarde, y los domingos algo sin fecha. «Luego» (`Nudge`) no pide día.
- **Decirlo entero** (`Sense`, `DayModel.understand`): la frase está en la lista desde que se dice; leída, `Agenda.apply` pone cada cosa en su sitio. Sin red se vuelve a intentar durante un día. La dirección y la clave las da el Mac (`SyncPicture.reader`).
- **Avisos** (`NoticePlan`, puro; `Notices` lo lleva al sistema): un bloque tuyo, a su hora; una reunión con enlace, un minuto antes; el resto del calendario, nada.
  A las 9:00, uno solo con todo lo de ese día (`DateNotices`); si después se hace o se mueve algo de él, se corrige sin sonar.
  Se rehacen con cada cambio, cada foto y cada botón de la pantalla de bloqueo. Si la foto dice que el Mac se queda uno, el del iPhone espera 2 minutos por si acaso (45 segundos en una reunión, para llegar antes de que empiece). El Mac solo lo da por visto si después de enseñarlo hay teclado o ratón, o se toca. Lo entregado que ya no es verdad se retira.
  Límite conocido: si el Mac sigue con un bloque pasado su final, la foto no lo dice y aquí se ve como acabado; si se empezó en el Mac, allí sigue contando: el reloj del iPhone no lo termina. Un bloque con invitados llega como cita: sin enlace no avisa.
  Sin poder leer la agenda no se toca ninguno; empezada de cero (`alone`), solo se quitan los de lo que se conoce.
  Lo que iOS rechaza no se da por puesto: se repite, y si falla dos veces seguidas con la app abierta, el día lo dice (`NoticeDesk`).
- **Lo que se adelanta** (`Ahead`, qué fechas y con cuánto margen; `AheadPlan`, qué mañana y qué dice): cumpleaños, aniversarios, papeles, seguros, viajes y tres fechas que sabe todo el mundo, que la primera vez preguntan.
  Dos en siete días como mucho, cada uno en una mañana suya para tener botones; si no la hay, una línea del resumen. Lo ya apuntado no se pregunta. Lo dicho y su mañana, en `NoticeMemory`; lo contestado, en la agenda.
  Salen de lo que ya está escrito: recordatorios anuales, días del calendario y tareas con fecha («El DNI caduca»). El Mac manda las de diez semanas en `further`, que no se pintan.
- **Contactos** (`ContactDates` los lee, `Person` los reduce): solo cumpleaños, y solo si dice que sí al final de la lista; se ofrece una vez. Se leen de nuevo cada vez y viven en `Agenda.people`, que no está en `CodingKeys`: ni archivo, ni iCloud, ni Mac.
  Lo dicho y lo contestado se guarda con una marca (`contacto-…`) que no lleva nombre ni fecha, y no sale del teléfono. Si no se pueden leer (`nil`, «Compartir»), sus avisos se quedan como estaban. Los que ya dice el calendario, una sola vez.
- **«Hecha» y «Mañana»** (`DueAnswers`, `DueNotices`), en un aviso que habla de una sola cosa: sin abrir la app, sobre la agenda de ese momento. Una entrega, o una tarea que se repite en Todoist (rechaza otro día), solo «Hecha». «Mañana» conserva su hora.
- **Un bloque solo mide si se empieza.** Llega a su hora: «Empezar». Se pasó sin medir: «Lo hice», o «Mover a 17:00» (`DayGaps.later`, la regla del Mac). Al llegar a su final se cierra solo.

```sh
zsh scripts/turno.sh swift test --package-path ios/Core --scratch-path build/ios-core   # reglas, sin simulador
zsh scripts/turno.sh zsh ios/build.sh                                                   # app para el simulador, sin certificado
DESTINO='platform=iOS Simulator,name=iPhone 17' zsh scripts/turno.sh zsh ios/build.sh test   # recorridos de interfaz
zsh scripts/turno.sh zsh ios/upgrade.sh 8ef28ba0   # la app nueva encima de una anterior, con su permiso y sus avisos
```

Solo en Debug: `-datos ejemplo|libres|vacio|nuevo|ilegible` (libres: nada tuyo y tareas sin asignar; nuevo: el Mac no ha mandado nada; ilegible: el archivo no se puede leer), `-ahora 2026-12-21T11:42:00`, `-sinPermisos YES`, `-preguntar YES` (la pregunta de los avisos, aunque ya se respondiera), `-verAvisos YES` (lo que iOS tiene programado) y `-entiende 2` (responde a cualquier frase a los 2 segundos; 0, nunca), `-dicho "…"` (lo que oye el micro), `-datos planes` y `-control YES` (como si se abriera desde el control «Apuntar»; con la app abierta, la señal `local.angel.deepwork.control`).
En el iPhone de Ángel: `zsh scripts/turno.sh zsh ios/device.sh install`, solo si él lo pide ([iCloud](../docs/SYNC-CLOUDKIT.md)).
