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
- **Un bloque solo mide si se empieza.** Llega a su hora: «Empezar». Se pasó sin medir: «Lo hice». Al llegar a su final se cierra solo.

```sh
zsh scripts/turno.sh swift test --package-path ios/Core --scratch-path build/ios-core   # reglas, sin simulador
zsh scripts/turno.sh zsh ios/build.sh                                                   # app para el simulador, sin certificado
DESTINO='platform=iOS Simulator,name=iPhone 17' zsh scripts/turno.sh zsh ios/build.sh test   # recorridos de interfaz
```

Solo en Debug: `-datos ejemplo|vacio|nuevo|ilegible` (nuevo: el Mac no ha mandado nada; ilegible: el archivo no se puede leer), `-ahora 2026-12-21T11:42:00`, `-sinPermisos YES` y `-control YES` (como si se abriera desde el control «Apuntar»; con la app abierta, la señal `local.angel.deepwork.control`).
En el iPhone de Ángel: `zsh scripts/turno.sh zsh ios/device.sh install`, solo si él lo pide ([iCloud](../docs/SYNC-CLOUDKIT.md)).
