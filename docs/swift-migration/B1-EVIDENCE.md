# B1 — evidencia y cobertura del primer recorrido

Responsable: Sol. Base comprobada `90df3cc5536659148c8eb156dcaa1362c2d60f8b`.
No se instala ni cambia el arranque de la app habitual. No se toca su estado.

## Recorrido y correspondencia

| Aceptación B1 | Ejecución nativa / evidencia |
|---|---|
| Configurar duración y tipo | UIChecks: botones AppKit y SessionCommands; 37 min superficial |
| Teclado preciso, arrastre relativo y cruce de cero | GestureChecks/UIChecks: NSEvent dirigido al handler real, sin entrada global |
| Editor 1–1440, rechazo de 0 y cancelar | GestureChecks: NSTextField, delegado real, parseo puro |
| Iniciar/pausar/reanudar/finalizar | LifecycleChecks y controles de UIChecks, reloj inyectado |
| Fusión <60 s y separación a 60 s | LifecycleChecks, comparación con reglas JS campo por campo |
| Guardar y restaurar | CompatibleSessionStore real aislado; segundo proceso --restore |
| Checkpoint y recuperación pausada | LifecycleChecks: no cuenta tiempo cerrado sin confirmar |
| Límite exacto y tick tardío | BoundaryChecks: 60 s y 12 h, endedAt en frontera |
| Fallo de almacenamiento y reintento | FailingStorage: start rollback, finish conserva activo pausado, no duplica |
| Nota y deshacer cierre | HistoryChecks y botones AppKit reales: guarda nota por ID, restaura pausado, nuevo tramo |
| Calendario no escribe tiempo | MetadataChecks: claves acotadas, revalida Codable, JSON aplanado compatible |
| Sonido y shell tras acuse | CompositionChecks: no emite éxito tras fallo; capacidades restringidas |
| Fronteras reales de módulos | swift_boundaries.py: swiftc rechaza ActiveSessions y setter de elapsedMs |
| Sin ciclos ni frameworks de UI en negocio | test_swift_migration.py: import graph, dueño y <=100 líneas |
| Paridad de datos | compatibility.mjs: Swift JSON leído por loadState y misma traza que session.js |
| Claro/oscuro, normal/compacto | 16 PNG nativos: ready/running/paused/saved, 560×660 y 420×520 @2x |

Este bloque no sustituye toda la matriz premium-dial/stopwatch/custom ni implementa
Calendario, Historial completo, Sonido o Shell. El mapa B0 conserva todos sus escenarios
para B2; ninguno se ha eliminado, silenciado ni dado por migrado por desaparecer el DOM.

## Pasadas dirigidas y revisión

La última pasada rápida previa a entrega es
`verification/runtime/20261024-211639-680662-c0655da1/summary.json`:
283 comprobaciones (208 unit/tooling y 75 swift-session), passed=true,
snapshotUnchanged=true y sourcesUnchanged=true; 28.33 s de runner.
Los PNG están en su carpeta swift-session. Cuatro informes *-comparison.json
registran diferencias medidas frente a las referencias B0; no tienen un umbral
inventado ni una afirmación automática de paridad. Geometría y estados se revisaron
visualmente. MAE de canales sRGB muestreados cada 4 píxeles: claro normal
0.00650, claro compacto 0.00882, oscuro normal 0.00902, oscuro compacto 0.01174
(escala 0–1; no es un umbral de aceptación). Impeccable detect sobre SessionUI devolvió [] (no acredita por sí solo
la calidad visual ni el comportamiento de AppKit).

Atestación previa a la puerta:
`build/reviews/swift-b0b1-20261024-2118.json`. Revisión de diff, consumidores,
transacciones, gestos y PNG vigentes, incluido arreglo del solapamiento en cierre.

Referencias originales de B0: run `20261024-205104-202038-51e2440f`,
2570 comprobaciones / 505.32 s. Acreditan su copia congelada; no se reutilizan como
prueba Swift. Copias ready versionadas en verification/swift/reference/.

Fallos de iteración conservados: captura explícita de self al compilar; estructura
del bundle ad hoc (artefactos ABI dentro de MacOS); ruta de módulos de las pruebas
negativas; imports de la extracción del runner. Se corrigieron sus causas. Una
pasada quick falló el presupuesto existente de <1 s (1.369 s), con aserciones verdes;
no se cambió el presupuesto ni se declara demostrada su causa por observar carga
concurrente. Los runs y logs no se borran. Véase RESULTS para comandos y retornos.

## Límites para revisar el resultado

Los goldens permiten comparar el diseño; la rasterización de controles AppKit,
la sombra y ciertos detalles del chrome difieren de WebKit. El primer bloque no
afirma equivalencia byte a byte ni cumplimiento de toda la migración. El dial porta
la malla, material y display originales a un adaptador OpenGL Swift: existe en macOS
14+, está deprecado y una retirada futura requeriría Metal u otro adaptador.

Los handlers reciben eventos locales y botones ejecutan acciones AppKit: esto prueba
gestos además de capturas. No acredita entrada humana global, VoiceOver, hápticos,
animación visible, audio audible ni servicios reales YouTube/EventKit. No se activan
ventanas para cubrir esas diferencias. No hay medición aislada de energía o CPU.

## Delta de verificación

Se conservan las 171 assertions Node y los 34 tests tooling de la base; se añaden
3 tests tooling estructurales y 75 comprobaciones del grupo swift-session. El grupo
nativo incluye reglas, UI, compatibilidad JS y pruebas negativas de compilación;
no depende de window.deepWork. El grupo legacy sigue usando ese contrato mientras
sus consumidores no hayan sido sustituidos por B2/B3.

La primera puerta encontró un fallo previo dependiente de la hora en planning-ui:
plan 2026-10-24T21:24:41.954Z–22:24:41.954Z (23:24–00:24 local) cruza medianoche y
se pinta en dos días, mientras su assertion espera dos filas totales incluyendo
el tramo real anterior. Sesión/plan conservados en calendar-ui/planning del run
20261024-211730-997830-876c2219. Se fija la hora del fixture a mediodía sin cambiar
las assertions ni las reglas web; las otras evidencias independientes se conservan.


## Entrega vigente

`verification/runtime/20261024-212805-042764-add049e4/delivery.json`:
deliveryReady:true, missingGroups:[], 28 grupos con fuente de evidencia trazable.
Su summary declara passed/snapshotUnchanged/sourcesUnchanged:true y sus inputHashes
coinciden con el árbol final de código. Último check sin flags: retorno 0, 208 checks,
1.17 s. No hubo ediciones de entradas durante las puertas.

La pasada amplia 20261024-211730-997830-876c2219 duró 560.16 s, contabilizó 3745
checks y conservó todos sus grupos verdes independientes. Tras corregir el fixture,
20261024-212656-650117-bef6f3e8 pasó unit+calendar-ui: 337 checks, 10.35 s. Se revisó
el delta en build/reviews/swift-b0b1-20261024-2128.json. La última puerta ejecutó unit
y reutilizó los demás informes compatibles, incluido swift-session (75 checks).
No se ejecutó otra suite completa por rutina.

Build legacy con Authority Apple Development: Ángel Gallego (FYT3CY62ZP), verificado
mediante codesign -dv. El harness nativo y las copias de verificación se firman ad hoc.
La app instalada y sus datos/permisos quedaron fuera de todas las operaciones.
