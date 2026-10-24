# B2 Shell — implementación aislada

Responsable: Sol implementador; Astra coordina/revisa/integra. Inicio UTC:
2026-10-24T22:01:32Z. HEAD inicial verificado y limpio:
`f32dacf728ffff10cb7d3f68c41be0867ae44bfc`.
Baseline único: `build/swift-b2-appshell-20261024T220132Z.json`.
No subdelegación, cambio de binding, instalación, push o cambios de arranque.
Los commits comunes `ee8881d59b2b258c0a4351896265edb1090734f9` y `27a4019`
se incorporaron por instrucción del coordinador, fuera de compilaciones activas.
Después se incorporaron `13f1c162`, `46fb781`, `6e846f7`, `9fcd3a2` y `07eab8d` en orden.
El shell no modifica las reglas durables del proveedor.

## Dueños y archivos

Única escritura de producto: `native-swift/AppShell/`; harness:
`verification/swift-modules/AppShell/`. El módulo declara únicamente Sessions y
Contracts como dependencias de producción. Infrastructure y SessionUI son
`tests.dependencies`, usando el parche común, sin importarlos en producto.
Todos los archivos Swift mantenidos de este frente tienen <=100 líneas.

- `ShellHost` posee destino, apariencia confirmada, aviso/recibo de Deshacer y
  estado de presentación de ventana. No almacena copias de registros. `completionID`
  es una referencia transitoria de presentación; cada refresh relee al proveedor.
- `AppearanceController` lee/escribe exclusivamente `AppearanceSettingsStorage`;
  guarda antes de publicar, conserva tema ante error y admite system/light/dark.
- `ShellHostView` aloja Sesión a bounds completos. Cabecera 52/36 pt y pie 88/80 pt
  conservan centro/dial. Navegación y Música son botones nativos operativos.
  Música está en y=h-67 compacto/h-73 normal, alto34. Los últimos32pt quedan para
  Guardado/Deshacer/Editar de Sesión, sin segundo toast completion. El aviso del
  shell ocupa temporalmente la fila de Música y restaura el botón al desaparecer.
  No hay etiqueta vacía ni botón shell capturando eventos en la franja reservada.
  Cambiar pestaña oculta la vista anterior y libera su primer respondedor.
- Historial, Calendario y Sonido son `ShellContent` inyectados, nunca módulos
  inexistentes ni copias de sus reglas. Las capturas `*-history-slot.png` acreditan
  el host con contenido vacío inyectado; no acreditan Historial/Progreso/Calendario.
- `ShellLifecycle` posee el único pulse de negocio. Reposo sin audio ni recibo no
  mantiene timer; checkpoints cada 15 s. Tick usa reloj de Sesiones inyectado.
  Repaint de contenido baja a 15 s oculto/inactivo, sin cambiar el tiempo efectivo.
- `ShellWindowController` construye ventana oculta, mínimos, autosave opcional y
  adapta cierre, suspensión, foreground, reapertura y terminación con acuse. Los
  observadores se instalan explícitamente y se retiran al liberar el controlador.
- `SystemStatusSurface` es el adaptador real de barra y actividad; incluye feedback
  opcional de finalización (desactivable). `SystemNotchSurface` es el adaptador real
  de panel no activador, persistencia notch inyectada y pantallas de macOS. No se
  construyen con el host: se entregan mediante factories y `host.start()` explícito.
- `ShellNotchState` contiene únicamente presentación/geometría derivada. Sin arco,
  ala derecha de reloj, 420 pt mínimos expandido, menús que conservan expansión,
  controles de sesión/sonido/pistas/volumen. Hover usa eventos locales; no sondea
  posición global del ratón. La animación de presentación no impulsa Sesiones.

## Conexión exacta para B3

Crear una vez el dueño de documento y de Sesiones en Composition. Pasar sus puertos
`SessionCommands`, `SessionsReading`, `SessionClock` y
`document.appearanceSettings()` a `ShellHost(...)`; nunca pasar el documento entero
ni crear otro escritor de state.json. Comandos/servicios se ordenan en main.

```swift
let slots = ShellSlots(
    session: ShellContent(view: sessionScreen,
        refresh: { sessionScreen.refresh() },
        appearance: { sessionScreen.setAppearance($0) },
        focusPrimary: { /* foco local al control Pausar de SessionUI */ }),
    history: historyContent,
    calendar: calendarContent,
    sound: soundContent)
let shell = try ShellHost(commands: sessionCommands, reading: sessionsReading,
    clock: clock, appearance: document.appearanceSettings(), slots: slots,
    factories: factories, action: routeDomainIntent)
let window = ShellWindowController(host: shell, frameAutosaveName: autosaveName,
    presentationAllowed: presentationAllowed)
window.observeLifecycle()
```

`sessionScreen` debe construirse con `chrome: .shellOwned`. `setAppearance` es la
API estable anunciada por el frente Sesión; todavía no existe en esta base y no se
copió su implementación. Los fixtures pasan un callback de tema observable y
construyen pantallas reales con el tema inicial para cada captura. **La transición
real de tema dentro del SessionScreen nuevo deberá comprobarse tras integrar su
commit.** El cambio/persistencia/rollback de tema propio del shell sí se comprueba.

Conectar `shell.lifecycleSuspension = { try sessionLifecycle(for:..., reading:...).suspend() }`
(según throws del proveedor). Si no se conecta, el host conserva el fallback probado
pause + checkpoint a través de SessionCommands. Conectar `forceSoundPause` a la
pausa forzada de Sonido, incluso si ya está pausada la Sesión. Llamar
`sessionLifecycle(...).recoverReview` al restaurar el recorrido de cierre; pertenece
al proveedor, nunca reconstruir su borrador dentro del shell.

Conectar salida de estado de Sesión a `shell.update(ShellSessionStatus)` y acciones
propias de pantallas a los mismos comandos/composición; esto despierta o detiene el
pulse al iniciar/pausar desde controles alojados. Para preservar edición de duración
antes de iniciar y revisión de cierre, `ShellContent.command` permite que el proveedor
UI consuma una intención y devuelva true; false usa los comandos de sesión del host.
`shell.view.sessionOverlayPresented` debe seguir la apertura/cierre del editor de
nota de Sesión: oculta Música (incluido hit testing) solo mientras Sesión está
seleccionada. Es contrato explícito para B3, sin inspeccionar ni duplicar el editor.
Los fixtures inyectan overlay/acciones/foco y verifican ambos tamaños; la convivencia
con el editor real de SessionUI B2 queda pendiente de esa conexión.
`objective` entrega el objetivo actual al fallback de inicio. `shortcutsProtected`
indica el editor de nota/revisión que conserva sus atajos. No inspeccionar internos
ni campos de SessionUI desde AppShell. `focusPrimary` vuelve al control de Sesión
al pulsar mini-reloj; no pide foco global.

El integrador puede usar `SessionScreen.durationMinutes/sessionMode/selectDuration/`
`selectMode` y `sessionPreparation(for:reading).startPrepared` al conectar las
intenciones de otras pantallas. `connectPreparation` y `showPreparation` pertenecen
a SessionUI/Calendario: AppShell no revalida planes ni añade otro reloj.

`ShellAdapterFactories(pulse: { ShellTimerPulse() }, surfaces: { action in ... })`
construye explícitamente los adaptadores reales. Para el notch utilizar
`SystemNotchSurface(preferences: ShellDefaultsPreferences(defaults: injectedDefaults), action: action)`;
para barra, `SystemStatusSurface(completionFeedback: allowed) { shell.reopen() }`.
El integrador retiene/inyecta sin ciclos. Conectar `notchEnabled`/`toggleNotch` al
mismo adaptador/preferencia, y `shell.soundPresentation` al snapshot de Sonido.
`audioNeedsPulse` y `pollSound` permiten usar ese mismo pulse para seguimiento de
reproducción; no crear otro timer en Sonido/composición.

`routeDomainIntent` recibe sound/source/track/volume/previous/next/agenda/undo y las
acciones de menú exportHistory/credits/revealData/about/quit. Debe conectar las APIs
del dueño pertinente; estos puertos se ejercitan con handlers de prueba, no se
presentan como esos dominios terminados. Para las acciones del sistema existe `ShellSystemActions(host:window:directory:
presentationAllowed:exportHistory:musicCredits:terminate:)`. Implementa About,
créditos, exportación mediante NSSavePanel con escritura atómica al destino elegido,
abrir carpeta y salida tras acuse. `exportHistory`/`musicCredits` son proveedores del
dominio; no hay una segunda autoridad de historial/música. `handle` devuelve false
para intenciones de otros dominios. Con presentación deshabilitada no crea paneles,
abre rutas ni llama a proveedores/terminate. Sus servicios reales quedan compilados,
sin ejercitarse contra archivos o apps personales.

Para exportar, B3 construye `ProgressController(reading:storage:calendar:now:exporter:)`
con `exporter: document.sessions()` del MISMO CompatibleDocument (puerto
`SessionRecordExporting`). El handler de exportación del shell invoca al dueño de
Historial o recibe su Data mediante `ShellSystemActions.exportHistory`; AppShell
no importa Infrastructure, abre almacenamiento ni reconstruye JSON legacy.
No se ofrece fallback parcial cuando falte el exportador.

El menú se obtiene con `makeMenu()` y lo
instala Composition. Edición preserva el UndoManager del editor antes de Deshacer
Calendario. `makeOptionsMenu()` ofrece tema/exportación/créditos. `window.shouldTerminate()`
solo devuelve terminateNow tras acuse; un error devuelve terminateCancel.

## Evidencia observada

Primer recorrido local: `build/appshell-first/native-module.json`, 49 checks verdes,
con AppKit oculto, Sesiones real y CompatibleDocument/StateStore aislados.
Ampliaciones registradas (sin completar por rutina ni borrar runs):

| Run | Resultado | Motivo |
| --- | --- | --- |
| `20261024-221123-542682-b6557b55` | 221 unit + 49 shell, 44.91 s | Registro de grupo, primer host/UI y capturas |
| `20261024-221236-216101-48e0ca93` | 221 unit + 53 shell, 52.84 s | Formatos timer/stopwatch, capacidades de UI y lifecycle |
| `20261024-221425-424957-f5f34b26` | 221 unit + 65 shell, 40.59 s | Menús, atajo repetido, suspensión/reabrir y accesibilidad |
| `20261024-221540-041411-c6489adc` | 221 unit + 65 shell, 36.90 s | Puerto de suspensión del proveedor y tema inicial del sistema |
| `20261024-221651-013781-c1527c16` | 221 unit + 66 shell, 58.95 s | Animación notch y extremos |
| `20261024-221858-766866-5e9b6eed` | 221 unit + 68 shell, 44.62 s | Click notch finalizado/activo |
| `20261024-222118-263737-2a71332e` | 68 shell, 45.05 s | Grupo dirigido tras fallo temporal de unit |
| `20261024-222242-733908-7ff3a0fd` | 221 unit + 71 shell, 47.69 s | Atajos y editor local protegido |
| `20261024-222342-932710-f8f80782` | 221 unit + 78 shell | Adaptador de acciones de sistema sin presentación |
| `20261024-222446-316637-87a6efca` | 221 unit + 82 shell, 57.26 s | Menú estable y reintento audio |
| `20261024-222731-328183-bab0aa9a` | 224 unit + 84 shell, 74.12 s | Base durable y selección de sonido confirmada |
| `20261024-222906-701363-2f6b79b1` | 3958 checks, 599.44 s | Gate sin flags: durable invalidó evidencia común anterior; reutilizó shell, demás requeridos por selector |
| `20261024-224004-021420-bbd1ffa7` | 226 unit verdes; shell rojo | Harness nuevo envió hitTest en coordenadas locales incorrectas; informe conservado |
| `20261024-224118-400851-0e13c66f` | 226 unit + 104 shell, 36.06 s | Coordenadas corregidas; geometría/franja32/foco/overlay y parche upcoming |
| `20261024-224207-508271-6f137a5f` | 226 unit, 4.32 s; reutiliza29 grupos | Gate final sin flags; fuentes congeladas |

Los tiempos son del runner; no se suman con implementación/lecturas ni se atribuyen
ahorros. Los reintentos de compilación iniciales fueron errores de este frente
(setter internal, paréntesis de fixture y nombre de notificación AppKit), corregidos
antes del primer recorrido verde. No se repitió una suite completa durante esos
arreglos. No se ocultaron fallos; los errores del harness y el fallo temporal se detallan por separado.

Los harness envían NSEvent a handlers locales y acciones reales de NSButton/NSMenu.
Observan `NSApp.isActive`, notificación de activación y cambios de oclusión, además
de visibilidad al terminar cada recorrido. Reportes: becameActive=false,
windowCountVisible=0; no se crea motor de audio. SystemStatus/SystemNotch se compilan,
pero no se instancian ni presentan: esto **no acredita** interacción real con el
menú del sistema/notch, sonido audible, foco humano, VoiceOver ni servicios personales.

Cuatro matrices 560×660/420×520 claro/oscuro incluyen reposo, marcha, pausa, cierre,
reference B1 y un slot de Historial. `*-geometry.json` compara todos los píxeles
muestreados del centro (paso 2 a @2x): cero diferencias entre SessionScreen reference
y el contenido shellOwned alojado. Las bandas coinciden con B2. No se transforma
esa comprobación de alojamiento en identidad visual completa con legacy.
Las capturas `*-finished.png` cierran el core disponible y muestran el reposo de B1;
no prueban la revisión nueva. Recuperación/borrador/Undo de revisión se verifican con
el frente Sesión al integrar sus APIs anunciadas, no por estas capturas.

Referencia visual inspeccionada: `verification/swift/reference/*-ready.png` y las
capturas legacy conservadas en el worktree de base, run
`20261024-214945-069340-ab3cc716`, `appearance/matrix/light-normal-ready/simplify-appearance.png`
y `notch-snapshots/notch-music-expanded.png`. Se corrigieron controles circulares y
etiquetas del notch, esquinas inferiores, alineación de reloj y separador del botón
Música. Las diferencias del dial/controles internos de SessionUI permanecen bajo su
dueño; se usó la implementación B1 disponible, no una copia del Metal nuevo.

Impeccable context/craft-floor y originales de arquitectura/verificación consultados;
`build/appshell-impeccable.json` devuelve `[]` para las fuentes Swift. Ese detector
no acredita paridad visual nativa. Revisión visual y de accesibilidad local del modelo,
no prueba de VoiceOver. Sin investigación externa ni medición CPU/energía.

## Cierre

Recibo final (absoluto):
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-2f8078c9/verification/runtime/20261024-224207-508271-6f137a5f/delivery.json`.
`deliveryReady:true`; su `summary.json` tiene passed/sourcesUnchanged/snapshotUnchanged
true. Ejecuta unit226 y reutiliza29 grupos, incluido swift-shell104. No hubo cambios
de fuentes después de la verificación; este cierre solo completa documentación.

Capturas/reportes vigentes:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-2f8078c9/verification/runtime/20261024-224118-400851-0e13c66f/swift-shell/`.
Inspeccionadas claro/oscuro 560/420, marcha/pausa/reposo y notch expandido; matrices
incluyen `*-geometry.json`, `native-module.json` y restauración en proceso separado.
Revisión: `build/reviews/swift-b2-shell-footer-20261024T2242.json`.
Último diff sin espacios incorrectos; todos los Swift propios <=100 líneas.

Se preservaron los directorios originales y su cadena mediante symlinks, incluido
el recibo común `t3-a4853e39/.../20261024-223708-765723-5e45c79b`, y el dirigido
`t3-d0cc5346/.../20261024-223509-632863-2401a78b`. El runner resolvió compatibilidad;
no se editó/copió ningún informe. No se limpiaron runs ni evidencia entre worktrees.

Brechas B3: conectar views/acciones de Historial/Calendario/Sonido; SessionUI nuevo,
Metal y tema dinámico, preparación/revisión/draft, callback de overlay; instalar el
menú/factories en Composition cuando corresponda. Servicios reales del sistema se
compilan y sus efectos están bloqueados en fixtures; no se acreditan uso personal,
EventKit, reproducción YouTube ni presentación real de status/notch. Arranque legacy
permanece intacto. Este frente no certifica la migración de toda la app.
El run `20261024-222012-310031-f2edb0df` falló antes de ejecutar Swift: los 171 tests
Node fueron verdes, pero `runner_unit` midió 1.0111926 s frente a su límite de 1 s.
No se cambió la guarda ni se considera corregida la variación temporal. Se conserva
el informe fallido; Swift se ejecuta dirigido y la puerta final decidirá las
unitarias pendientes. Se corrigieron dos espacios finales detectados por diff.

El gate validó hashes/entorno sin modificar informes.
Medidor ejecutado una sola vez (UTC 22:01:32–22:42:16): `/tmp/deepwork-swift-b2-shell-usage.json`; ventana
compartida con otros trabajos, sin atribución individual de consumo.
