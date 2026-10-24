# B2 — Sesión: implementación y evidencia

Responsable: GPT-6.1 Sol. Inicio UTC 2026-10-24T22:01:24Z.
Worktree T3 `t3-93986880`; HEAD inicial comprobado limpio:
`f32dacf728ffff10cb7d3f68c41be0867ae44bfc`.
Baseline único: `build/b2-session-baseline-20261025.json`, capturado 22:01:55.343982Z.
No se cambia el arranque legacy ni se presenta este frente como toda la aplicación.

## Dueño y cambios

`ActiveSessions` sigue siendo el único dueño de configuración, activo e historial.
Conserva `storage`, `clock`, `archive()` y `transaction(_:)` para Historial.
Los comandos guardan antes de anunciar éxito y conservan rollback/reintento.
La UI solo posee borradores de objetivo/nota, editor, selección y animación.

- Timer 1–1440, presets y editor exacto; cronómetro desde cero, segundos truncados,
  formato de horas, puntos de hora y límite de 12 horas. Extensión provisional de
  cinco minutos para el tramo abierto del cronómetro.
- Objetivo, inicio, pausa, continuación, fin automático/manual, nota con fallo y
  reintento, deshacer y nueva frontera de tramo. Suspensión por puerto de lifecycle.
- Recuperación contrastada con `web/state/store.js`: timer antiguo sin segmentos
  pausa; cronómetro antiguo sin segmentos conserva `since`; ambos con segmentos
  recuperan pausados en checkpoint. Se materializan tramos antiguos antes de resume/undo.
- Gestos por handlers AppKit: anillo de 44 pt, arrastre relativo y cruce de cero,
  rueda acumulada, flechas/Shift, Home/End, editor Enter/Escape/blur y flechas exactas.
  Contexto «Terminas a las…» durante ajuste (rueda 350 ms, teclado 650 ms); asentamiento
  130 ms y reduced motion. Hápticos `.levelChange`/`.alignment` como WebBridge; el
  harness sustituye el receptor y no emite efectos físicos.
- Correcciones visuales de placeholder/peso declarado, relieve y selección,
  separadores, atajo, sombra y tipo elegido. `.shellOwned` conserva las bandas
  top 52/36 y footer 88/80 pt; referencia B1 solo dibuja chrome de comparación.

La excepción autorizada a `verification/swift/GestureChecks.swift` corrige únicamente
la antigua aserción que exigía mantener abierto el editor inválido. Fuente:
`web/session/session-view.js`, `finishDurationEdit`, líneas 144–175 y blur en 216.
Ahora Enter/blur inválido cierra, conserva duración, avisa «Escribe entre 1 y 1440
minutos» durante 3500 ms y devuelve foco solo cuando procede. Escape descarta y Enter
válido guarda. Harness propio comprueba esas rutas por delegados/firstResponder;
no se acepta indistintamente la conducta antigua y la nueva.

## Conexiones exactas para integración B3

Consumidores importan las APIs públicas de `Sessions` y `SessionUI`:

- `sessionPreparation(for: reading)` → `SessionPreparedCommands?`.
  `startPrepared(PreparedSession)` recibe minutos/tipo/objetivo y `CalendarSyncFields`
  previamente validados por Calendario; crea activo timer sin sustituir preferencias.
- `SessionPreparationSource.revalidate() throws -> PreparedSession?` es el puerto
  entrante local. `SessionScreen.connectPreparation(_:commands:)` lo conecta;
  `showPreparation(_:)` muestra copia del plan. Cada intento de empezar revalida:
  nil/fallo impide iniciar desde caché. UI no importa políticas de Calendar.
- Opcional `SessionFeatures.SessionFeatureHost.connectPreparation(screen:reading:source:)`
  conecta ambas capacidades; no contiene estado ni escribe el documento.
- `SessionScreen.durationMinutes`, `sessionMode` son lectura;
  `selectDuration(minutes:)`, `selectMode(_:)`, `setAppearance(dark:)` son acciones.
- `sessionLifecycle(for: reading)` → `SessionLifecycleCommands?`:
  `suspend()` pausa/cierra en límite; `recoverReview()` finaliza revisión legacy.
  Shell conecta avisos de suspensión/cierre y llama al único `SessionScreen.pulse()`;
  no debe añadir otro reloj de negocio ni otro escritor de `state.json`.

El manifiesto `SessionFeatures` registra `swift-session-features` de forma autónoma.
`tests.dependencies:["Infrastructure"]` permite probar restauración real de archivos
sin convertir Infrastructure en dependencia de producción de la UI.

## Metal: portado y revisión visual

Se elimina OpenGL del manifiesto y su programa; queda un único backend Metal nativo,
sin MetalKit. Malla `DialMesh` intacta, cinco objetos, perfiles/estrías/pose y shaders
de materiales conservados. Conversión explícita del depth clip de [-1,1] a [0,1].
Textura display 1024² con orientación heredada; render 600² y salida lógica 300 pt.
Color/depth con MSAA ×4; resolve a RGBA8 y depth descartable. No se reduce geometría,
material ni sombra para pasar una métrica. La caché evita render si no cambian entradas;
no se añade bucle GPU continuo. Readback síncrono como la referencia; eficiencia de
CPU/energía no medida durante builds/suites. macOS 15 usa `mathMode.safe`, 14 conserva
la opción equivalente de compilación; no son backends distintos.

Device ausente/sin ×4/queue o pipeline inválido lanzan error al construir la pantalla;
el host debe representar ese error, no caer silenciosamente a otro render. Fallo de
command/framebuffer en dibujo limpia imagen y muestra aviso local. Harness inyecta
nil device y shader inválido; con device real comprueba ×4 y render de cinco buffers.
No se simula retirada real de GPU ni fallo del driver en ejecución.

16 pares originales conservados, antes/después de portado, `ready/running/paused/saved`
× `light/dark` × `560/420`, en:

- OpenGL: `verification/runtime/20261024-220915-223887-dd513241/swift-session/`.
- Metal: `verification/runtime/20261024-221226-529791-a81a83dc/swift-session/`.
- Láminas revisadas: `build/b2-session-metal-review/{light,dark}-{560,420}-pairs.png`.

Inspección de los 16 pares: mismo contorno inclinado, estrías, posición/escala de
cifras, brillo de bisel, reflejo superior/filo inferior y estado atenuado en pausa;
sin inversión de textura ni pérdida visible de malla. MSAA mantiene el borde del
bisel y los segmentos sin escalones evidentes. Se miraron además originales a @2x,
no solo láminas reducidas. Los captures de cronómetro shellOwned están en
`build/b2-session-manual-4/` (GL) y `build/b2-session-metal-1/` (Metal), 16 pares de
ready/stopwatch/hours/paused. `metal-opengl-comparison.json` en el segundo directorio
registra diferencias auxiliares de canal (media 0.00053–0.00089); no decide paridad.

Se comparó también con los cuatro PNG legacy `verification/swift/reference/*-ready.png`
y las matrices dial/stopwatch B0 en el worktree `t3-19084656`, run
`20261024-205104-202038-51e2440f`. Tipografía tiene rasterización AppKit/WK diferente;
no se afirma identidad byte a byte. La referencia de navegación/Música es de Shell,
no funcionalidad de este frente. La sombra final replica la elipse CSS y su blur;
las capturas finales y su revisión se registran al cerrar, después de ese ajuste.

Fuentes técnicas externas consultadas primero mediante Agent Reach/Exa, oficiales:
[resolveTexture](https://developer.apple.com/documentation/metal/mtlrenderpassattachmentdescriptor/resolvetexture),
[Metal Shading Language, §1.7](https://developer.apple.com/metal/Metal-Shading-Language-Specification.pdf),
[load/store actions](https://developer.apple.com/library/archive/documentation/3DDrawing/Conceptual/MTLBestPracticesGuide/LoadandStoreActions.html).
No fue necesario fallback externo.

## Ejecuciones y límites

| Evidencia | Resultado y causa |
|---|---|
| `20261024-220756-863186-a2a7b418` quick | Fallo común de fixture registry; corregido por lote autorizado ee8881d |
| `20261024-220915-223887-dd513241` Swift dirigido | Features 80 verdes; reporte Session verde pero colisión smoke común, corregida por mismo lote |
| `20261024-221131-309262-fd246c42` quick | Guarda prohibió constructor de evento; sustituido por NSEvent local, sin entrada global |
| `20261024-221226-529791-a81a83dc` quick | 413 verdes: unit 221 + features 88 + session 104, 43.81 s |
| `20261024-221703-618012-3ff741a7` quick | unit 221 y session 108 verdes; regresión propia observaba timeInterval de Timer no repetitivo (0); corregida a fireDate y disparo real del callback |
| `20261024-221823-654622-45dcc04f` quick | 453 verdes: unit 221 + features 124 + session 108, 53.59 s; quick volvió a seleccionar session junto al cambio de harness, repetición de feedback, no necesidad del producto |

La previsualización manual `build/b2-session-shadow-preview` usó deliberadamente
el binario anterior del harness: falló en su antigua aserción de editor abierto.
Solo su ready.png sirvió para corregir sombra; no se cuenta como evidencia funcional.
Los lotes comunes ee8881d y 27a4019 fueron cherry-picked autorizados (locales 457e60d,
c736ab6); sus checks no se presentan como recibo de entrega de producto.

Las ventanas son NSWindow reales ocultas y los botones ejecutan acciones reales.
Los informes observan `didBecomeActive` y número real de ventanas visibles (0),
no una constante de «headless». Rueda mediante subclase NSEvent local enviada a
`scrollWheel(with:)`; no entrada global. Reloj/storage/plan simulados y rutas
CompatibleSessionStore aisladas; no EventKit personal, reproducción, audio ni red.
No se acreditan foco humano/VoiceOver, hápticos o animación visible. Se preservan
informes referenciados y últimas pasadas, sin limpieza durante trabajos paralelos.

Lote durable revisado aplicado en orden 46fb781/6e846f7/9fcd3a2 (locales
783e4f1/a97c24a/2555f67). `reviewDraft` se consume tipado: finish prefiere y recorta
el draft; undo lo reinicia a la nota actual. Regresión real de archivo verifica draft
antiguo → actualizar nota → undo → reload → finish, extras y marcador legacy.
No se parchean campos conocidos mediante JSON opaco; un tramo legacy nuevo recibe
únicamente su marcador de compatibilidad. No se edita el core reservado.

- `20261024-222319-900346-5eda8390`: features 132 verdes, 47.32 s incluyendo build;
  sombra final × cuatro variantes inspeccionada. Se cambió el editor de nota después.
- `20261024-222629-384038-ccf25145`: unit 224, HistoryPersistence 70 y B1 108 verdes;
  propio detectó falta de refresh al abrir nota; corregido. Se conservan los grupos
  independientes verdes y se repiten solo consumidores de SessionUI.
- Fix común calendar 13f1c162 aplicado (local 9b7bb50). Evidencia original enlazada
  por symlink: t3-f8c44ddd runs 222420/222316 y t3-b59bbc77 run 221112, fechas 20261024;
  los informes siguen intactos. El dry-run posterior a durable invalida 26 grupos
  legacy por Infrastructure compartida; no se atribuye esa evidencia a paridad Swift.

Regresión de atajo: `NSButton.performKeyEquivalent` recibe NSEvent local ⌘↵;
antes de iniciar confirma el editor, rechaza inválido y bloquea inicio si falla guardar.
No inicia silenciosamente con la preferencia anterior. No usa entrada global.
La revisión de nota compacta corrigió invasión del borde inferior del dial, texto
Guardado durante edición y color de la acción principal de nota.

Contrato final Shell/Sesión aprobado por Astra: `.shellOwned` conserva toast/acciones
reales en últimos 32 pt; botones de 28 pt en `y=h-32`, margen inferior 4 pt.
Shell reserva esa subbanda y ubica Música centrada (112×34) en `y=h-67` compacto,
`y=h-73` normal. Sesión no dibuja Música ni crea otro dueño/host de completion.
El overlay nota conserva rectángulo (x=centro-145, ancho290, alto44): y=343 en
420×520, y=466 en 560×660. Acciones nota: y=391/512, alto28; no invaden Música
(y=453/587). El editor oculta únicamente Iniciar; no oculta/deshabilita Música.
Harness verifica separación de toast con Iniciar/Música, hit-testing y foco local
real en ambos botones, cuatro variantes; acciones guardar/cancelar/undo reales.

- `20261024-223341-943713-aefa2245`: 482 verdes (unit224, features150, B1 108),
  56.34s. La inspección posterior detectó solapamiento del toast shellOwned y lo
  corrigió con el contrato anterior; esos PNG quedan históricos, no finales.
- Fix upcoming07eab8d aplicado (local41c9f6c). Original dirigido enlazado por symlink
  `20261024-223509-632863-2401a78b` de t3-d0cc5346 (unit226/planning52).
- Recibo común final `20261024-223708-765723-5e45c79b` enlazado al original
  t3-a4853e39. El runner decide vigencia por hashes; no se alteran reportes.

Cierre final: producto `d1b0a42`, revisión
`build/reviews/b2-session-final-20261024-2243.json` (scope baseline único).
Último feedback `20261024-224205-061532-55bd2971`: unit226, features178 y B1 108
verdes (512 checks,49.29s); snapshotUnchanged/sourcesUnchanged true.
PNG finales: `verification/runtime/20261024-224205-061532-55bd2971/swift-session/`
(16 reference estados) y `swift-session-features/` (28 shellOwned ready/stopwatch/
hours/paused/saved/note/note-error). Láminas `build/b2-session-final-review/`
regeneradas desde esa copia, 16 pares GL/Metal revisados; se inspeccionaron además
originales @2x de cierre/nota/error. Sombra elíptica CSS equivalente, sin invasión
del editor; error completo, rectángulos cierre/Música sin intersección. El foco
visible de la captura es firstResponder local deliberado, no activación humana.

Correcciones de última revisión y repeticiones justificadas:
- `223814-979904-7d99cf9f`: propia falla hit-test; unit/B1 verdes conservados.
- `223928-110885-f66ad35f`: propia falla hit-test; B1 108 y unit226 verdes.
  Diagnóstico en `build/b2-session-hit-diagnosis/`: hitTest raíz recibe coordenadas
  del superview; harness pasaba punto flipped local. Conversión corregida, separado
  del foco. Botones custom aceptan firstResponder explícito. Error nota luego
  ampliado desde columna180 al ancho total; captura muestra mensaje íntegro.
- `224126-091741-1ba578fa`: Node176 verdes pero límite temporal <1s falló (1.24s),
  coincidió con compilación manual propia; no se cambia tooling ni límite. Se
  detuvo trabajo concurrente propio y pasada final unit verde. Una coincidencia no
  acredita causa única; el límite compartido sigue sensible a carga simultánea.
- Feedback dirigido fuerza consumidores UI al cambiar fuentes/harness; quick
  seleccionó además HistoryPersistence por delta común, pero abortó en unit.
  No se repite legacy ni se borra evidencia verde independiente.

`zsh scripts/check.sh` SIN flags terminó0:
`verification/runtime/20261024-224339-793202-ffc818a7/delivery.json`:
**deliveryReady:true**. `summary.json`: passed/sourcesUnchanged/snapshotUnchanged
true. Ejecutó unit226 (3.38s; total3.69s) y reutilizó29 grupos por hashes/entorno,
con cadena original preservada mediante symlinks. No completa extra.

B3 debe conectar preparation/lifecycle/pulse y la subbanda footer descritos; host
maneja el error de construcción Metal. Arranque real sigue legacy por contrato.
No hay backend pendiente ni segundo renderer. Servicios reales, foco humano,
VoiceOver, hápticos físicos, animación visible, retirada GPU y CPU/energía siguen
sin probar; fixtures aislados no acreditan esos efectos.
Medidor local ejecutado una sola vez, ventana hasta2026-10-24T22:43:47Z: `/tmp/deepwork-swift-b2-session-usage.json`; ventana compartida,
sin atribución individual ni ahorro estimado.
