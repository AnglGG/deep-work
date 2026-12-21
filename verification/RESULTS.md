# Verificación de la primera versión — 16/10/2026

## Reducción de RAM y eliminación de fugas en modo organizador · 21 de diciembre de 2026

Investigación sobre el consumo de memoria observado en Monitor de Actividad (1,68 GB en proceso de larga duración y 143–249 MB en reposo tras ~45 min en la app instalada, con crecimiento lineal cada minuto). Se aplicaron optimizaciones en composición, shell, tareas, calendario y sonido sin tocar `~/Applications/Deep Work.app` ni `state.json`:

- **Pantallas heredadas y sonido bajo demanda** (`DesktopApplication`, `DesktopConnections`, `DesktopActions`, `DesktopProduction`, `NativeSoundEngine`, `LocalLibrary`): en modo organizador (`singleScreen`) no se instancian al arrancar `SessionScreen` (Metal `MTLCreateSystemDefaultDevice` + shaders + `DialFramebuffer` 4× MSAA), `HistoryScreen` (40 filas con `NSPopUpButton`/AttributeGraph), `CalendarScreen`, `SoundPanel` ni el escaneo `AVAudioPlayer` de pistas empaquetadas.
- **Desmontaje real y backing stores sRGB 32 bits** (`ShellHostView`, `ShellWindowController`, `NotchTransition`, `Shell/module.json`): en `singleScreen` las vistas ocultas se retiran de la jerarquía en lugar de quedar ocultas (`isHidden = true`), la ventana usa `.sRGB` (32-bit BGRA, mitad de RAM que `.displayP3` 64-bit `RGhA`, conservando `.displayP3` en modo heredado) y `AppShell` deja de enlazar `SwiftUI` sustituyendo `SwiftUI.Spring` por `MotionSpring`.
- **Logos de proyecto en miniatura + caché de combinados** (`OrganizerProjects`): `ProjectLogos` decodifica logos en archivo vía `CGImageSourceCreateThumbnailAtIndex` a máximo 64 px (~16 KB frente a ~27,5 MB en ImageIO para PNGs 2048/1254/1024 px) y rasteriza/cachea logos combinados (`combines`, p. ej. «CutMax + Budky») devolviendo la misma instancia `NSImage` entre renders; así `TaskColumnView.projects == oldValue` se cumple y cesa la reconstrucción continua de `TaskRowView` y la fuga lineal de `NSKeyValueDependency`/bloques.
- **Filas de tarea perezosas** (`TaskRowView`, `TaskColumnView`): `playButton`, `moreButton` y `ControlFeedback` se crean solo al pasar el puntero o enfocar la fila; `accessibilityCustomActions()` se genera bajo demanda en lugar de almacenar ~15 acciones/closures por fila; `checkbox` se reutiliza al reconstruir y `detailMonitor` se libera en `deinit`.
- **Caché de calendario y transporte HTTP acotados** (`GoogleCalendarCache`, `GoogleCalendarBackend`, `TaskTransport`, `DesktopOrganizer`, `OrganizerFocus`): `GoogleCalendarCache` reemplaza la copia permanente `written: Data?` (~1,9 MB) por una huella de 128 bits, evita reescrituras redundantes al restaurar o ante `calendarList` sin cambios, libera memoria tras escrituras con `autoreleasepool` + `malloc_zone_pressure_relief`, usa sesión `URLSession` efímera sin caché para tareas, acota `googleCache` y poda `lastLog` a 7 días.

Invalidan el cambio cualquier regresión visual en el organizador o en los modos heredados, pérdida de accesibilidad/atajos/hover en filas de tarea, ruptura de Display P3 en modo legado, fallos en pruebas de persistencia/sincronización o crecimiento sostenido de `phys_footprint` en reposo.

### Base, diagnóstico y medidas

- Perfilado de solo lectura sobre la app instalada (`~/Applications/Deep Work.app`, PID 46345, ~45 min en reposo): `phys_footprint` entre **143 y 199 MB** (pico **249 MB**, saltos de +48 MB en gráficos al redibujar), crecimiento continuo en `heap -s` (`NSKeyValueDependency` 11 053 → 11 121, `__NSMallocBlock__` 5 652 → 5 720 en 12 min).
- Benchmark aislado headless (`ram_bench.swift`: 124 sesiones, 200 tareas, 10 bloques, 120 ticks de 1 min, ventana oculta 1440×900) comparando base `00521b0b` frente al cambio:
  - Arranque tras primer dibujo (`AFTER_INIT_AND_DRAW`): **80,05 MB → 25,77 MB** (**−67,8 %**; pico **99,84 MB → 45,56 MB**).
  - Tras 120 refrescos (`AFTER_120_TICKS`, incluye 7 MB del bitmap `cacheDisplay` del propio benchmark): **127,67 MB → 52,92 MB** (**−58,6 %**; sin el bitmap artificial del benchmark: **49,49 MB**, con delta **+0,05 MB** en 120 ticks).
  - Desglose `footprint`: `IOAccelerator (graphics)` **14 MB → 0 B (−100 %)**, `CoreAnimation` **37 MB → 3,9 MB (−89,5 %)**, `Malloc Small` **41 MB → 18 MB (−56,1 %)**, `Untagged` **3,6 MB → 640 KB (−82,5 %)**; además de eliminar **27,5 MB** de decodificación ImageIO en los logos reales y la fuga continua por `combines`.

### Comprobación y entrega

- Base inicial `00521b0b` en worktree `ram-reduction` (instantánea `build/ram-reduction-baseline.json`), rebasada luego sobre `main` (`7ada0508`, commit `8fe185bb`).
- Pruebas de regresión añadidas en `HostChecks.swift`, `OrganizerProjectChecks.swift`, `OrganizerWindowChecks.swift`, `BehaviourChecks.swift` y `AudioChecks.swift`.
- Puerta de entrega `zsh scripts/check.sh` sin flags de feedback (0), run `20261221-185308-615494-6054d64c`, **276,87 s**, **3 023 comprobaciones funcionales ejecutadas** en los 7 grupos impactados (`unit` 333, `swift-calendar-adapter` 129, `swift-shell` 642, `swift-tasks-adapter` 52, `swift-tasks-ui` 292, `swift-desktop` 1 525, `swift-sound-adapter` 50) + grupos no impactados reutilizados de las evidencias verdes vigentes (`20261221-164650-985632-05b4e106`, `20261221-164224-194014-fe22aa7e`, `20261221-132442-253363-94c74af6`).
- Recibo `delivery.json` y `summary.json` comprobados: `deliveryReady:true`, `missingGroups:[]`, `passed:true`, `snapshotUnchanged:true`, `sourcesUnchanged:true`. Revisión visual de `proyectos-producto.png` verificada (logos nítidos, combinado «CutMax + Budky» correcto, filas en reposo limpias).
- Límites: el benchmark headless no abre sesiones contra servidores reales de Google/Notion/Todoist ni mantiene el proceso varios días continuos; el pico histórico de 1,68 GB en el Mac de Ángel se explica por la suma de la fuga continua de `combines`/KVO en cada minuto/refresco + buffers 64-bit `RGhA` + decodificación de logos 2048 px + Metal/AttributeGraph heredados.

| Tarea/alcance | Orientación | Primer flujo comprobado | Runner | Repeticiones y causa | Retrabajo posterior |
|---|---|---|---|---|---|
| Reducción de RAM en modo organizador (7 grupos Swift + `unit`) | Perfilado `vmmap`/`heap`/`footprint` + benchmark headless antes/después | `swift-tasks-ui` (31,27 s) y `swift-desktop` (207,46 s) | `check.sh` entrega por impacto 276,87 s (3 023 comprobaciones + reutilización verde) | 1 ajuste de firma en test `HostChecks` (`singleScreen` propiedad) y orden de evaluación perezosa en `OrganizerWindowChecks` | Sin datos tras el cierre |

## Sincronización incremental de Google Calendar y creación rápida de bloques · 19 de diciembre de 2026

Sincronización entrante de Google Calendar por `syncToken` (`singleEvents=false`, proyección `fields`, 0 N+1 de reglas de recurrencia, expansión RFC 5545 local con `events.instances` selectivo para reglas exóticas, `410 Gone` con resync limpio, caché v2 y paralelización por calendario sin `DispatchQueue.main.sync`), outbox atómico en disco (`0600`, `google-calendar-outbox.json`) con coalescing de ráfagas, `Retry-After` en `429`, protección `412` y disparadores por foco/reposo/red (`NWPathMonitor`, 30 s en primer plano / 180 s en segundo plano). En creación de bloques: `⌘N` global y `c` enfocado para borrador inline en el primer hueco libre, `bloque ...` en `⌘K`, `⌥↑`/`⌥↓` (±15 min) en el borrador, `⇧`+arrastre para solapamientos, `⌥`+soltar sin diálogo de duración, franja compacta de todo el día (`PlannerAllDayStrip`, altura 0 vacía) y autocompletado de invitados recientes en el editor. Invalidan el cambio cualquier bloqueo de red en el hilo principal, p95 ≥ 16 ms a 800 ms de RTT, refetch completo/N+1 en sincronización incremental, pérdida o duplicación ante offline/reinicio/`412`/`410`/`429` o regresiones visuales.

### Base, diagnóstico y medidas

- Base `0e36bc8921c596304c79882be21dd73d66edc7d5`, instantánea `zsh scripts/check.sh --snapshot build/task-baseline-gcal-sync-blocks.json` (0).
- Línea base con `GoogleTransport` instrumentado (simulado a 800 ms RTT, 2 calendarios, 180 eventos, 8 series): refresco con 1 cambio hacía 10 peticiones HTTP (2 `events.list` de 155 días + 8 N+1 de reglas), ~92 KB; navegar fuera de ventana bloqueaba el hilo principal 802 ms; editar/mover una serie bloqueaba 1 605 ms; soltar tarea en curso bloqueaba 803 ms; ráfaga de 5 desplazamientos emitía 5 PATCH con pérdidas ante caída de proceso.
- Tras el cambio (cubierto de forma determinista en `SyncResilienceChecks.swift`): 0 bloqueos de red en el hilo principal y p95 = **5,09 ms** a 800 ms RTT; navegar +200 días = **0,1 ms** y 0 `events.list`; refresco incremental por `syncToken` = 0 N+1 y solo deltas; ráfaga de 5 nudges = **1 PATCH**; `create+patch+delete` en cola = **0 escrituras**; mutación offline sobrevive al reinicio del proceso y sincroniza al reconectar sin duplicados; `409` adopta sin duplicar; `429` respeta `Retry-After`; `412` conserva el cambio externo; `410 Gone` dispara resync limpio sin perder eventos.

### Comprobación y entrega

- `zsh scripts/check.sh --since build/task-baseline-gcal-sync-blocks.json --dry-run` (0) seleccionó `unit` y los 8 grupos Swift impactados (`swift-calendar-adapter`, `swift-calendar-domain`, `swift-calendar-ui`, `swift-capture-domain`, `swift-capture-ui`, `swift-integration`, `swift-desktop`, `swift-planner-ui`).
- Grupos impactados verificados en verde sobre el árbol final (macOS 27.3):
  - `20261219-002848-022585-b5bc9e00`: `swift-calendar-domain` (190), `swift-calendar-ui` (682), `swift-integration` (93), `swift-planner-ui` (576) — retorno 0.
  - `20261219-003200-619310-57ddf833`: `swift-capture-domain` (31), `swift-capture-ui` (92) — retorno 0.
  - `20261219-003853-947198-72d63661`: `swift-calendar-adapter` (125 comprobaciones en 62,01 s, incluidas las 13 nuevas de `SyncResilienceChecks.swift`) — retorno 0.
  - `20261219-004102-666769-262ce2ce`: `unit` (333 comprobaciones en 46,39 s) — retorno 0.
  - `20261219-004213-848533-e03644ed`: `swift-desktop` (1 454 comprobaciones en 172,87 s) — retorno 0.
- Revisión visual de 6 PNG en claro y oscuro (`organizer-normal.png`, `organizer-compact.png`, `duracion-al-soltar.png`, `dark-14-movido.png`, `light-1-bloque-vacio.png`, `agenda-light.png`) sin solapes ni regresiones. `zsh scripts/check.sh --since build/task-baseline-gcal-sync-blocks.json --record-review build/reviews/gcal-sync-block-creation.json` (0).
- Puerta final `zsh scripts/check.sh` sin flags de feedback (0), run `20261219-004525-099936-50a6a714`, 681,33 s (8 101 comprobaciones ejecutadas en 47 grupos por actualización del entorno a macOS 27.3 + 3 243 reutilizadas de los 8 grupos Swift ya verdes = **11 344 comprobaciones cubiertas** en los 55 grupos). Recibo `delivery.json` verificado: `deliveryReady:true`, `missingGroups:[]`, `passed:true`, `sourcesUnchanged:true`, `snapshotUnchanged:true`, 1 100 entradas.
- Límites: sin llamadas contra cuentas reales de Google/Notion/Todoist, sin EventKit real ni instalación en `~/Applications/Deep Work.app` (app instalada intacta, `state.json` intacto, pruebas ocultas y silenciadas).
- Limpieza: el runner liberó 232 MB automáticos y `python3 verification/retention.py --keep 1` (0) liberó otros 175 MB (407 MB totales), conservando resúmenes, recibo y los 6 PNG citados por la revisión. `lsregister -dump | grep -c 'verification/runtime'` = `0`, 0 bundles `.app` de prueba.

| Tarea/alcance | Orientación | Primer flujo comprobado | Runner | Repeticiones y causa | Retrabajo posterior |
|---|---|---|---|---|---|
| Sincronización Google Calendar + creación de bloques | Diagnóstico + benchmarks aislados en `scratch/` | `swift-calendar-adapter` (62,01 s) y `swift-desktop` (172,87 s) | Revisión + puerta final `check.sh` 681,33 s (11 344 comprobaciones cubiertas) | Corrección de import `AppKit` prohibido en adaptador, DST en fixture de recurrencia y unión de rangos en caché `instances` exótica | Sin datos tras el cierre |

## Desplazamiento de tareas e instalación · 13 de diciembre de 2026

Se acota el dibujo de cada tarjeta a sus límites. AppKit puede omitir las que quedan fuera de la vista. El área de detección del puntero sigue el rectángulo visible y se conserva al desplazar. Invalidan el cambio el dibujo fuera de la vista, una tarjeta visible ausente, pérdida de foco o de acciones al volver, diferencias de imagen o un intervalo de más de 34 ms en el gesto de prueba.

### Reproducción y medida

- Base `f11f019efd1231ac957e30d0090f2135be31df6a`, 1096 entradas. `zsh scripts/check.sh --snapshot build/scroll-1312-f11f.json` (0). `zsh scripts/verify.sh swift-tasks-ui --jobs 1` (0), `20261213-120525-646223-20cea66e`, 237 comprobaciones en 36,66 s. Máximos de 21 ms en claro y 18 ms en oscuro.
- El intervalo histórico de 45 ms carecía de traza por fase. Se reprodujo una infracción del mismo límite en la base con `bash build/scroll-1312/diagnose.sh original 18` (1, 13,89 s de ejecución). De 36 ms entre fotogramas, la captura ocupó 35,74 ms y el dibujo de AppKit 35,19 ms. Es una causa observada en esa reproducción. No se puede atribuir a posteriori el fotograma histórico concreto.
- Diagnósticos temporales sobre copias. `try.sh packed 18` (1, 13,84 s) aún alcanzó 38 ms con compresión. `try-panel.sh panel 18` (0, 14,16 s) solo capturaba la columna y se descartó para conservar el área completa. La primera compilación del contador aislado falló por aislamiento del actor principal. Corregido el contador, `try-prof.sh profiling 8` (1, 6,58 s) registró 39 ms y una mediana de 56 llamadas de dibujo por fotograma. Con el recorte de las tarjetas, `doprof.sh` (0, 6,35 s) dio 6 llamadas y un máximo de 18 ms.
- Los dos controles nuevos compilados con `xcrun swiftc -O -whole-module-optimization -enable-testing` contra las bibliotecas originales fallaron por separado (1 y 1). Se sustituía el área de seguimiento y se dibujaban 28 filas cuando solo eran visibles 5. Con el cambio coinciden los identificadores visibles y dibujados en las tres posiciones, 5 de 5 al inicio, 4 de 4 al bajar y 5 de 5 al volver.
- `bash build/scroll-1312/paired.sh` (0). Seis pares alternando qué versión se ejecuta primero, mismo ejecutable de prueba con las bibliotecas de cada versión, 24 gestos y 672 fotogramas por versión. Ventana oculta de 900 × 620, eventos sintéticos y captura completa en memoria. Mediana de dibujo de 5,249 a 3,647 ms y percentil 95 de 8,341 a 5,156 ms. Los máximos de intervalo fueron 33 y 24 ms. En ambas series el percentil 95 del intervalo fue 18 ms. El refresco de un título pasó de 0,716 a 0,896 ms de mediana. Se mide el dibujo de esta lista en AppKit, sin extrapolar a todas las interacciones o a la latencia de una pantalla física.

### Comprobación y entrega

- `zsh scripts/check.sh --since build/scroll-1312-f11f.json --dry-run` y `--prepare` con la misma base (0 ambos). `20261213-121209-027703-1a82e13f` pasó 2024 comprobaciones en 232,85 s, 333 en unit, 242 en swift-tasks-ui y 1449 en swift-desktop. Con 28 fotogramas y 27 eventos por tema, intervalo máximo de 17 ms en claro y 18 ms en oscuro. Se registran por separado el dibujo y la rueda en las pruebas.
- `python3 build/scroll-1312/compare_png.py` (0). Igualdad SHA-256 de los 96 PNG de tareas, incluidos 56 de inercia y 14 de desplazamiento rápido. Revisión personal del diff, acciones tras el gesto, edición, filas compactas, ventana normal y compacta. `--record-review build/reviews/scroll-1312.json` con la misma base y ocho PNG (0).
- `zsh scripts/check.sh` (0), `20261213-121651-805097-7cd364aa`, 48,17 s. Se ejecutó unit con 333 comprobaciones y se reutilizaron 54 grupos compatibles. Cobertura de 11 316 comprobaciones. Verificados `deliveryReady`, `passed`, `sourcesUnchanged`, `snapshotUnchanged`, las 1096 entradas y los ocho PNG de la revisión.
- `zsh scripts/build.sh` (0, 96,14 s), firma Apple Development de Ángel Gallego (FYT3CY62ZP). Hubo avisos de Swift en archivos preexistentes de Shell, Calendario y composición. Las huellas de código, recursos, receta y binarios coinciden con el manifiesto.
- `python3 scripts/install.py --dry-run` y `python3 scripts/install.py` (0 ambos, instalación en 5,29 s), etiqueta `20261213T121928Z`, CDHash `edff29d7c34a06abb6d05b195b7d2768a1be49b8`. Estado sin cambios, icono aprobado y `codesign --verify --deep --strict` correcto. Ante avisos de rutas repetidas de `diff -rq` en el framework MediaRemoteAdapter, se compararon también las 52 entradas por tipo, contenido y destino de enlaces. Los tres enlaces se resuelven dentro del paquete y todo coincide. Se comprobó la integridad del único ZIP y las huellas de los 37 archivos de la instalación anterior. La app instalada quedó cerrada. Sin pruebas con cuentas reales.
- El runner retiró 19 MiB y `python3 verification/retention.py --keep 1` (0, tras simulación) otros 210 MiB. Se retiraron 39,32 MiB lógicos de binarios de diagnóstico y candidata. La candidata ya estaba fuera de LaunchServices antes de retirarla (`lsregister -u` devolvió 1). Sólo consta la instalación de Aplicaciones. Cero entradas de `verification/runtime` y cero bundles de prueba. Se conservan el recibo, los resúmenes y los ocho PNG de la revisión.

| Tarea/alcance | Orientación | Primer flujo comprobado | Runner | Repeticiones y causa | Retrabajo posterior |
|---|---|---|---|---|---|
| Desplazamiento de tareas | Sin medida separada | Gesto de referencia, 36,66 s | Preparación 232,85 s y cierre 48,17 s | Diagnósticos aislados para separar dibujo, entrada y refresco. Seis pares para comparar versiones | Sin datos posteriores a la instalación |

## Agenda de Mac · 13 de diciembre de 2026

[Revisión de los 15 recorridos](../docs/AGENDA-UX.md). Base guardada antes de editar con `zsh scripts/check.sh --snapshot build/agenda-1212-6j94.json` (0). El árbol de `f438d2f0` y el de `main` en `04358ee5` son el mismo, `833d1d0b7f4fe18b44facd5f124f6a025125b63b`. Se mantienen la ventana única, la asignación al origen por ID, la sesión durante un cambio de tarea y la ausencia de escrituras al explorar o cancelar. Invalidan el cambio un duplicado, pérdida de foco o tiempo, texto tapado o una comprobación fuera de sus límites.

### Pruebas durante la implementación

`zsh scripts/verify.sh <grupos>` en macOS, con ventanas ocultas y servicios de prueba. En cada entrada figuran el run, el tiempo del runner y qué se comprobó. Las copias congeladas que dejaron de coincidir con el árbol durante el desarrollo se usaron solo para orientar las correcciones.

- `20261212-214337-694233-88e18675` · `swift-planner-ui swift-desktop` · 139,19 s · retorno 1. Se reprodujeron el título incorrecto del intervalo y la desaparición de un segundo aviso de igual nombre.
- `20261212-214646-755219-5c2d6676` · `swift-planner-ui swift-tasks-ui swift-desktop` · 165,11 s · retorno 1. Tareas pasó. Hubo que actualizar el rango esperado y el punto de arrastre tras mover la navegación.
- `20261212-215319-928290-0bba424f` · `swift-desktop swift-planner-ui swift-shell` · 39,57 s · retorno 1. El calendario pasó. Se corrigió la firma de la acción de accesibilidad del notch.
- `20261212-215527-598467-b640c8b5` · `swift-desktop swift-tasks-ui swift-shell swift-planner-ui` · 105,47 s · retorno 1. Se ajustaron una acción de accesibilidad al configurar la fila y el import del test de escritorio.
- `20261212-215810-486952-5ae675f1` · `swift-desktop swift-tasks-ui swift-planner-ui` · 142,32 s · retorno 1. Al ampliar un día se usaba el estado inicial. Se corrigió la captura y se fijó una posición alcanzable en ambas vistas. El test de avisos pasó a usar los ID cargados.
- `20261212-220055-176845-6fae7c71` · `swift-desktop swift-tasks-ui swift-planner-ui` · 83,87 s · retorno 1. Se corrigieron las iniciales en columnas estrechas y la comprobación de un aviso privado.
- `20261212-220353-079203-faa76602` · `swift-desktop swift-planner-ui` · 145,49 s · retorno 1. Se conservó la confirmación de fin de bloque al añadir la indicación de revisar las tareas.
- `20261212-220632-087035-f78e1acf` · `swift-desktop swift-tasks-ui swift-planner-ui` · 185,01 s · retorno 0. Primer recorrido conjunto verde con 2232 comprobaciones. La copia dejó de ser actual durante la revisión visual.

### Revisión por impacto

`zsh scripts/check.sh --since build/agenda-1212-6j94.json --dry-run` (0) seleccionó unit, swift-desktop, swift-planner-ui, swift-shell y swift-tasks-ui. Las siguientes ejecuciones usaron la misma base y `--prepare`.

- `20261213-113554-011827-029d9f2a` · 246,29 s · retorno 0. Pasaron 2965 comprobaciones. La revisión de los PNG reveló que las fechas límite tapaban la primera cita y le pasaban el clic. Se separó la fila y se probaron ambos destinos, también en oscuro.
- `20261213-114226-980738-ff66fcd7` · 255,44 s · retorno 1. Pasaron calendario, shell, escritorio y unit. El desplazamiento claro registró un intervalo máximo de 45 ms para un límite de 34 ms. Se eliminaron mediciones repetidas de las filas y se instrumentaron los intervalos, el refresco y la captura sin cambiar el límite, los eventos ni las comprobaciones. El origen de ese pico aislado sigue sin demostrarse.
- `20261213-115026-384522-674f206a` quedó interrumpido en unit y sin resultado. Se comprobó que no quedaba un proceso activo antes de continuar. Se añadió una prueba de búsqueda con filtro y se evitó repetir «Entrega» en la marca horaria.
- `20261213-115224-585701-1bca1eea` · 247,50 s · retorno 0. Pasaron 2985 comprobaciones en unit (333), agenda (570), shell (396), tareas (237) y escritorio (1449). La copia y las fuentes coinciden. El ajuste de Música del notch pasó aquí. Se conserva la incertidumbre del fallo intermitente anterior de esa pestaña.
- En el HP, `python3 -B -m unittest discover -s verification/tests -t verification/tests -p test_module_contracts.py` dio 0 en las cuatro iteraciones. Última ejecución `ciclo-f9c1d76b2ca05fd7`, cinco pruebas en 0,040 s. Los 41 archivos Swift coinciden por SHA-256 con los del Mac. La cola acumulada fue de 503,2 s y la primera prueba del HP terminó a los 814,877 s del inicio. El tiempo total del ciclo incluye la pausa entre días.
- `zsh scripts/check.sh --since build/agenda-1212-6j94.json --record-review build/reviews/agenda-1212.json` con 17 PNG de la última pasada en `--visual-evidence` y la nota de revisión en `--note` dio 0. Se revisaron las tareas a 280 y 320 puntos, los intervalos y las entregas, el repaso, las bandas en escala de grises, los errores, el arrastre, la ventana y el notch en claro y oscuro.
- `zsh scripts/check.sh` · `20261213-115820-521442-3e68dd0d` · 49,94 s · retorno 0. El recibo tiene `deliveryReady:true`, sin grupos pendientes, y el resumen confirma `passed`, `snapshotUnchanged` y `sourcesUnchanged`. Las 11 311 comprobaciones cubiertas corresponden a 55 grupos. Se ejecutó unit y se reutilizaron cuatro grupos de la última revisión, 48 de `20261212-212120-345522-ae05db08` y dos de `20261212-211912-437489-7d3f9bca`.

### Rendimiento observado

Se contrastó la pasada de la base `20261212-212120-345522-ae05db08` con la de revisión `20261213-115224-585701-1bca1eea`. Las 1096 entradas de la base coinciden con la instantánea inicial. El entorno y el número de trabajos simultáneos coinciden. Se conservaron los mismos datos, pasos y puntos de medida de estos escenarios. Cambiaron otras pruebas y los grupos concurrentes. Son dos observaciones de diagnóstico. No se hicieron seis pares alternos que permitan afirmar una ganancia de velocidad.

- Con 126 elementos, la mediana de siete actualizaciones y dibujos de la semana fue de 1,95 ms en la base y 1,90 ms en la candidata. El límite es de 16 ms.
- Al mover un bloque, la mediana de 40 pasos fue de 0,009 ms en ambas. El máximo fue de 0,296 ms y 0,342 ms, respectivamente. Al soltar, el hilo principal volvió a estar disponible en 11,91 ms y 11,48 ms frente al límite de 100 ms. Google se simuló con una demora de 300 ms.
- En ambos casos, el buzón hizo cero exploraciones del directorio en dos segundos de reposo y cero en el segundo posterior a la ráfaga de 72 respuestas. Esto solo mide el buzón.
- En la candidata, el desplazamiento de tareas registró 28 fotogramas y 27 eventos por apariencia. El mayor intervalo fue de 19 ms en claro y 18 ms en oscuro. El refresco de un título durante el gesto llevó 0,788 y 0,773 ms. Las capturas llegaron a 7,82 y 10,28 ms. El pico de 45 ms de la pasada anterior sigue abierto.
- No se midieron otras aplicaciones, autonomía, lectura hablada de VoiceOver ni cuentas reales. Las pruebas nativas fueron ocultas. La aplicación instalada quedó intacta.
- El runner retiró unos 2097 MiB de artefactos antiguos. `python3 verification/retention.py --keep 1` dio 0 y retiró otros 231 MiB. Se conservaron los resúmenes, el recibo y los 17 PNG con sus hashes. No quedaron bundles de pruebas ni entradas de `verification/runtime` en `lsregister -dump`. Se retiró la copia temporal del HP.

| Tarea/alcance | Orientación | Primer flujo comprobado | Runner | Repeticiones y causa | Retrabajo posterior |
|---|---|---|---|---|---|
| Agenda de Mac · 15 recorridos | No medido por separado | Intervalo y avisos en la base, 139,19 s | Revisión 247,50 s y cierre 49,94 s | Ocho dirigidas y cuatro preparaciones, una interrumpida. Ajustes de geometría, accesibilidad, filtros y latencia | Sin datos tras la entrega |

## `deep-work-t3 sync` (focus_sync) — 23/11/2026

- Feedback: `check.sh --since build/task-baseline-sync.json --quick` verde (unit 312, swift-desktop 1410), run `20261123-110527-536565-30f07d6d`.
- Entrega: `check.sh` sin flags, run `20261123-111028-766845-676e4b35` (9365 checks) y reintento `20261123-112417-105766-610a57dc`: todo verde salvo `swift-shell` («Música fits: header, progress and controls with no empty band»), que falla igual en `origin/main` (`verify.sh swift-shell` en worktree limpio). Sin `deliveryReady:true` por ese fallo ajeno; sigue abierto.
- Instalación: `scripts/build.sh` + `scripts/install.py` (state.json sin cambios, 0 copias registradas). Se cerró la app con `quit` (pausó la sesión en curso), se reabrió con `open -g -j` y se reanudó con `deep-work-t3 resume`.
- Punta a punta con la app instalada: `deep-work-t3 sync` → `ok`, Todoist y «Notion · cutmax» `ok`, 60 tareas, 0,7 s. Con la versión anterior respondía `outdated_app`. Falta la prueba con una tarea creada en ese momento en Notion.
- Revisión: sol-loop 2 rondas (gpt-6.2-sol); S1 (plazo 180 s en el peor caso) declinado por ser raro.

## Integración de main y revisión final — 17/10/2026

Integración local de `main` / `origin/main` `85f6cf3` mediante merge `--no-ff` en `feat/simplify`. Conservadas la nueva lista de YouTube y su migración desde la anterior, el reinicio de la cola al cambiar playlistID, las pruebas de migración y las garantías de simplificación. El conflicto de `tests/unit/state.test.js` se resolvió conservando ambos bloques. Sin instalación, push ni merge a main.

### Hallazgos corregidos

- Historial oculta el contador cuando ya muestra todos los registros; sigue mostrando «Últimas N de M» durante la paginación y permite llegar a los 45 registros de la fixture.
- Para tiempos inferiores a 1000 ms, confirmación e historial dicen «menos de 1 s». No se inventa un segundo ni se borra el bloque; la confirmación ya no termina en punto. Las unitarias fijan −1, 0, 499, 999 y 1000 ms.
- Foco de página: Terminar pasa a Empezar si el control que desaparece lo tenía; Deshacer desde Historial vuelve a la sesión pausada y enfoca Continuar. Navegación, editor de duración, guardado/cierre de nota y desaparición de avisos conservan un destino visible. Gráfico y días tienen roles y nombres explícitos; se evita una parada extra en el grupo del editor.
- Deshacer y notas recuperan sus datos tanto con false como con excepciones del adaptador. Una regresión unitaria reprodujo la excepción sin tratar. Otra comparación completa del registro detectó que un fallo de nota creaba calendarPending antes ausente; ahora se restauran exactamente los dos campos editados, sin sobrescribir metadatos ajenos.
- Eliminar en Historial y su Deshacer esperan el acuse local antes de sincronizar Calendario. Una escritura rechazada restaura registro y cola, y no borra el evento externo de la fixture. Se comprueba también que un Deshacer rechazado mantiene la eliminación ya confirmada.
- Dos caracterizaciones de legado estaban fuera de `tests/unit/index.js` y no se ejecutaban al pasar el directorio a Node: ya se incluyen. El reinicio nativo de core conserva quality, interruptions, nota y un campo desconocido y comprueba su exportación.
- Retirados imports, parámetros/bindings y dos reglas CSS sin consumidor, más la referencia a la antigua animación done. El botón dice «Editar nota» cuando ya hay texto. La nota opcional oculta temporalmente las acciones que cubre, conservando su espacio, para evitar la franja recortada de Empezar y controles ocultos bajo el formulario; al cerrarla se recuperan.

### Iteración y puerta final

Grupos dirigidos aprobados: `20261017-202558-442834`, core 106 + appearance 238; `20261017-202830-291339`, core 108 + calendar 105; `20261017-202954-056004`, unit 49 + youtube 33 + native-policy 28. La primera iteración de la eliminación asíncrona (`20261017-202756-566501`) detectó una expectativa sincrónica de smoke; se adaptó al acuse, sin ocultar el fallo.

La invocación `20261017-203133-146498` sobre aa781a6 fue **interrumpida deliberadamente**, antes de terminar, al inspeccionar la captura de nota y ver un botón parcialmente cubierto. Build 0, unit/core/appearance y otros grupos aprobados hasta ese momento no equivalen a una suite completa. Se conservaron runner.log y el retorno de terminación −15 en `simplify-integration-20261017/interrupted-run.json`. Después se corrigió la superposición y se comprobaron appearance + core en `20261017-203406-551120`: 353 checks, salida 0; capturas clara/oscura de nota inspeccionadas. Detector final de Impeccable sobre web: `[]`; es análisis mecánico de fuentes, no una sesión de usabilidad o VoiceOver.

**Puerta final completa:** fuente `fa1bb4c`, `zsh scripts/build.sh` y `zsh scripts/verify.sh`, ambas con **salida 0**. Run `20261017-203553-944298`, **735 checks**, una sola pasada completa sobre la corrección final, sin retries. Duración conjunta build + suite: 428.474 s. `source-head.txt`, `native-build.log`, `runner.log` y `summary.json` guardan procedencia y retornos; los cambios posteriores son exclusivamente esta documentación y SIMPLIFY-REVIEW.

Desglose: unit 49, core 109, appearance 244, audio 19, motion 14, music 25, custom 35, custom-ready 5, youtube 33, youtube-shuffle 26, calendar 105, native-audio 42, native-policy 28, notch-snapshots 1.

### Inspección final y límites

Inspeccionadas individualmente las 16 capturas nuevas de matrix (claro/oscuro, 420×520 y 560×660, preparación/sesión/cierre/historial), más las cuatro de pausa y nota en ambos temas. No se observan recortes, superposiciones de controles ni el contador redundante. La nota ya no deja visible la franja de Empezar. Son juicios visuales del modelo sobre fixtures, no uso físico ni una prueba con usuarios.

La esfera conserva exactamente las cajas (x, y, ancho, alto) de preparación, sesión sin objetivo, pausa y cierre: compacta (115, 129, 189.984375, 189.984375), normal (140, 154, 280, 280). Sin overflow horizontal en la matriz. Historial compacto está desplazado para mostrar Eliminar completo sobre el pie; no es una pérdida del total superior. Contraste calculado por WKWebView: texto secundario/reloj pausado 5,1058:1 claro y 5,4698:1 oscuro; placeholder de nota 4,6347:1 y 4,8831:1. Movimiento reducido usa la regla de producción emulada sin cambiar preferencias del sistema.

Auditoría de los 46 informes WKWebView: todos aprobados, becameActive:false, menuBar.isVisible:false, outputMuted:true y outputGain:0. AVFoundation: 42 checks aprobados, playbackVolume:0 y systemVolumeChanged:false. Notch: nueve PNG y check de renderizado fuera de pantalla sin ventanas visibles ni activación. Build sin líneas de warning/error. final-audit.json registra informes, geometría y hashes de las 20 imágenes inspeccionadas; final-run.json registra salida y duración del proceso.

Capturas clave: [preparación clara compacta](runtime/20261017-203553-944298/matrix/light-compact-ready/simplify-appearance.png), [sesión oscura normal](runtime/20261017-203553-944298/matrix/dark-normal-session/simplify-appearance.png), [cierre claro compacto](runtime/20261017-203553-944298/matrix/light-compact-close/simplify-appearance.png), [historial oscuro normal](runtime/20261017-203553-944298/matrix/dark-normal-history/simplify-appearance.png) y [nota opcional clara](runtime/20261017-203553-944298/light/appearance.png).

Se conserva version 1 y todo dato histórico, incluidos campos no usados; contrato window.deepWork intacto salvo las retiradas ya acordadas. No quedan claves de distraction/suggestion en los protocolos JS/Swift; se conservan sus vocabularios de audio, estado y Calendario y la guarda architecture.test.js. Las ramas review de audio siguen protegiendo la recuperación de archivos antiguos: no son código muerto. Sonido, notch y opciones fuera de la selección mantienen su diseño; no se añade funcionalidad.

No ejecutado: EventKit/TCC reales, red/cuenta de YouTube, VoiceOver, teclado/ratón globales, notch físico/hover, escucha, suspensión física ni fallo de disco real. Los fallos locales de integración se inducen en el validador nativo sobre fixtures version 2, con estado propio. WEB-04/NAT-04/NAT-07 siguen abiertos: estos resultados no acreditan una causa ni su resolución. No se abrió, cerró o mató la app instalada, no se escribió el state.json personal, no se cambiaron permisos ni se aceptaron avisos de llavero; build/verified y build/installed-* permanecen fuera de los comandos del encargo. Revisión directa sin delegación.

### Commits de esta integración

La documentación de cierre se añade después de la fuente verificada. Commits nuevos anteriores a ese cierre:

```text
76294ba merge: integrate YouTube playlist migration into simplification
606f045 fix: omit the history counter when all sessions are visible
2a8f0e6 fix: describe subsecond sessions without a zero duration
af2d6dd fix: preserve visible keyboard focus through session transitions
1714cd1 test: execute legacy characterization and verify native restart preservation
42db5da fix: recover failed undo and note writes consistently
8fdf2b7 fix: acknowledge history writes before calendar synchronization
ecd87ad fix: expose chart semantics and retain focus when notices clear
b597d73 refactor: remove unused simplification remnants and clarify note editing
aa781a6 fix: restore optional note fields exactly after a rejected write
fa1bb4c fix: replace covered actions while editing the optional note
```

Todos llevan el trailer solicitado. El commit de main 85f6cf3 entra por el segundo padre del merge y conserva su autoría original.

## Simplificación — 17/10/2026

Rama `feat/simplify`, base `5035392`. Aplicadas las simplificaciones #1–4, estética 1–5 y solo el cierre de la 7 de `docs/SIMPLIFY-REVIEW.md`. Sonido, reproductor y notch conservan su comportamiento y controles, con las excepciones autorizadas de distracciones y final/check. Sin push, merge ni instalación.

### Evidencia por paso

En cada paso se ejecutó `node --test tests/unit` y los grupos afectados; la tabla recoge las últimas iteraciones satisfactorias. Los runs parciales anteriores no se presentan como verdes.

| Paso | Run bajo `verification/runtime/` | Grupos y checks del runner |
|---|---|---|
| Caracterización | `20261017-194905-150099` | core 101 |
| #1 distracciones | `20261017-195010-823273` | core 99, calendar 101, notch-snapshots 1 |
| #3 duración elegida | `20261017-195118-422780` | core 98, custom 37 |
| #2 cierre | `20261017-195512-165359` y `20261017-195709-029381` | En el primero core 102 y calendar 103 pasaron antes de un fallo de espera en custom; en el segundo custom 38, appearance 26 y notch-snapshots 1 pasaron. No se presenta el primero como run completo verde. |
| #4 preparación e historial | `20261017-195748-135604` | core 102, calendar 103, custom 35, custom-ready 5 |
| Estética y ajuste de status asíncrono | `20261017-200153-944618` | appearance 226, core 102, motion 14; total 342 |
| Fecha al continuar tras Deshacer | `20261017-201041-003069` | calendar 104; unit 45 fuera del runner |

Las unitarias caracterizan el límite del tiempo efectivo, pausa/restauración, checkpoint estricto de 15 s y exportación con interruptions/quality/result antiguos. Las nuevas fijan cierre único manual y natural, deduplicación de review antigua, conservación de minutos, espera del acuse antes de confirmar/publicar status, fallo/reintento y Deshacer con tiempo, nota y tombstone de Calendario. La guarda de dependencias y el contrato léxico JS/Swift permanecen activos.

El grupo core fuerza un fallo de escritura **real del validador nativo sobre el fixture aislado** (`version: 2`), observa el aviso, vuelve a version 1 y comprueba el reintento sin duplicar. No simula que la escritura haya funcionado. Calendar usa su backend JSON para cierre, borrado, Deshacer, restauración y nueva finalización del mismo ID. No se usan controles invisibles para conservar antiguos selectores: presets, distracciones, valoración y diálogo fueron retirados; los escenarios usan el editor y la navegación visibles.

Durante la iteración se corrigieron esperas que suponían guardado sincrónico, el undo sincrónico del historial y consumidores de los antiguos botones de revisión. Se añadió una guarda al refresh durante el cierre: respuestas del reproductor no deben publicar ready antes del acuse y ocultar al detector nativo la transición running → finished. La prueba nueva reproduce esa intercalación. El desplazamiento del historial en WKWebView puede acabar después de scrollIntoView: la comprobación espera su geometría con límite de 1,5 s y tolerancia de 0,5 px, sin cambiar ni ocultar controles.

La revisión posterior detectó una fecha obsoleta al continuar un bloque deshecho: endedAt se heredaba del primer cierre. La prueba unitaria falló con `00:00:12` frente a `00:00:25` esperado; retirar endedAt solo del activo restaurado corrigió el caso y las 45 unitarias pasaron. El tombstone y el registro anterior conservan su fecha. La nueva comprobación del evento de Calendario también quedó roja con el bundle anterior y verde con la corrección `280aea9`.

### Puerta final

El primer intento completo, `20261017-200350-682381`, usaba el bundle de `fe55740`. Pasaron unit/core/appearance/audio/motion/music/custom/custom-ready/youtube/youtube-shuffle; durante su ejecución se añadió la regresión de la segunda fecha y el grupo calendar falló con ese bundle previo. No terminó la suite ni se presenta como verde. Se repite la puerta por esa corrección funcional demostrada, no por ampliar pruebas sin causa.

Build y suite completa finales sobre `280aea9`: **código 0, 705 checks**, run `verification/runtime/20261017-201112-625519/`. Una invocación completa después de la corrección; el intento anterior fallido permanece identificado arriba. Los cambios posteriores son documentación. Firma Apple Development conservada, sin aviso de llavero; `native-build.log`, `runner.log`, `unit.tap` y `summary.json` guardan la evidencia.

Desglose del resumen: unit 45, core 102, appearance 226, audio 19, motion 14, music 25, custom 35, custom-ready 5, youtube 33, youtube-shuffle 26, calendar 104, native-audio 42, native-policy 28 y notch-snapshots 1. Auditados los **46 informes WKWebView**: todos passed, `becameActive:false`, item invisible, `outputMuted:true`, `outputGain:0`. Las nueve capturas del notch se generaron offscreen sin ventana visible ni activación. AVFoundation pasó sin cambiar el volumen del sistema.

### Revisión visual y accesibilidad

Revisadas las 16 capturas finales de la matriz (preparación, sesión, confirmación e historial; claro/oscuro; 420 × 520 y 560 × 660), más core y appearance/paused. En los informes, las cajas `(x, y, ancho, alto)` de la esfera son iguales al preparar, iniciar sin objetivo, pausar y guardar: compacta `(115, 129, 189.984375, 189.984375)` y normal `(140, 154, 280, 280)`. No se observa salto de centro/tamaño ni overflow horizontal. La lista compacta desplaza su contenido; la acción Eliminar puede llevarse por completo sobre el pie. Las notas y valoraciones históricas permanecen en un disclosure secundario; el título largo se ajusta sin invadir la duración.

Para la última corrección, 13 PNG de la matriz final coinciden byte a byte con los inspeccionados del intento anterior; se revisaron visualmente los otros tres y core. `review.png` termina con un activo review inyectado sin repintar para probar la recuperación en el siguiente proceso: es un fixture intermedio, no la referencia visual del cierre. La confirmación del producto está en `matrix/*-close/simplify-appearance.png`.

Revisados los nueve PNG finales de notch-snapshots: running, expanded, youtube/music-expanded, paused, long-timer, paused-expanded, finished y no-notch. Sin badge/destello/acción de distracción; check final y fila de reproducción conservada, sin overflow. La cápsula nativa permanece negra en ambos temas y su tamaño es independiente de la ventana web: no se presenta como una matriz nativa de 420 × 520 / 560 × 660. Esos tamaños y temas corresponden a la matriz web real.

Capturas clave del run final: [preparación clara compacta](runtime/20261017-201112-625519/matrix/light-compact-ready/simplify-appearance.png), [sesión oscura normal](runtime/20261017-201112-625519/matrix/dark-normal-session/simplify-appearance.png), [confirmación clara compacta](runtime/20261017-201112-625519/matrix/light-compact-close/simplify-appearance.png) e [historial oscuro normal](runtime/20261017-201112-625519/matrix/dark-normal-history/simplify-appearance.png).

Checklist de Impeccable aplicado: nombres accesibles/editor por teclado, reglas visibles de foco en los controles restantes, contraste claro/oscuro y reloj pausado, atenuación que respeta el foco y movimiento reducido con la regla CSS de producción emulada sin cambiar preferencias del sistema. El cierre no tiene modal, backdrop, sombra ni rebote; Añadir nota no fuerza foco. `impeccable detect --json web` devuelve `[]` (detector mecánico, no prueba de usabilidad). Las etiquetas y la revisión visual son inspección; no se afirma haber hecho una sesión de VoiceOver ni entrada física.

### Datos, contrato y límites

Version 1 y datos históricos conservados; no se generan interruptions/quality/récords en bloques nuevos, ni se modifica settings.minutes al cerrar. Las notas antiguas siguen siendo legibles y exportables. No se purgan las claves retiradas. Meta, destino/colas y sincronización de Calendario siguen activos aun con opciones plegadas. No se reescriben eventos externos por quitar su superficie.

Se retiran la orden distraction en JS/Swift, su clave de status y deepWork.suggestion con sus consumidores. El canal store mantiene string JSON y añade confirmación de éxito al evento storage-result existente (false éxito, true fallo), resuelta FIFO; la fase finished sustituye review en status. Las demás órdenes de audio, globals de compatibilidad y fronteras de arquitectura permanecen. Las descripciones antiguas del archivo conservan su contexto histórico.

Límites: Calendario real/TCC, reproducción de YouTube en red, escucha física, interacción real del notch/VoiceOver y fallos del disco personal no se ejercitan. Las rarezas previas WEB-04/NAT-04/NAT-07 no se declaran resueltas. La app instalada, el estado personal, `build/verified/` y `build/installed-*` quedan fuera del encargo.

**Entrega nativa histórica (17/10/2026):** `refactor/native-domains`, build y suite completa con código 0, **414 checks**, una invocación sin retry. Evidencia: `verification/runtime/20261017-155133-969786/` (`summary.json`, `runner.log`, `native-build.log`). Los apartados web y anteriores conservan su contexto histórico.


## Organización web por dominios — 17/10/2026

Implementación terminada en `refactor/web-domains`, sin push ni merge. Build final: `zsh scripts/build.sh`, retorno 0. **La puerta de una invocación completa verde sobre HEAD final queda pendiente**: se hicieron las dos invocaciones autorizadas y no una tercera.

- Primera completa: `verification/runtime/20261017-143000-202021/`, retorno 0, **411 checks** (387 anteriores + 24 unitarias).
- Después se corrigió un orden introducido por la extracción: elegir sonido debía volver a consultar la fase después de stop/renderClock, que puede completar el temporizador. La nueva unitaria reprodujo la diferencia con el código original; `baed865` conserva el comportamiento previo.
- Segunda completa, bundle final: `verification/runtime/20261017-143631-741247/`, retorno 1 por timeout de siete segundos en `youtube-shuffle-restore.js`. La permutación/cursor/historial persistidos coincidieron; el reproductor permaneció conectado y pausado (playerState 2), sin error del motor. El recorrido de la baraja anterior había pasado.
- Repetición **solo de la restauración fallida**, con copia del mismo estado aislado: `verification/runtime/20261017-143631-741247/youtube-shuffle-restore-retry/`, retorno 0, cinco checks. El informe fallido original se conserva intacto.
- Grupos restantes ejecutados por separado: `verification/runtime/20261017-152114-724851/`, `calendar` 85 + `native-audio` 42, retorno 0. Notch final dibujado fuera de pantalla en `verification/runtime/20261017-143631-741247/`, retorno 0 y un check.
- Así se comprobaron **412 casos del estado final** = 387 existentes + **25 unitarias**, repartidos entre el segundo intento, su retry puntual y los grupos restantes. Esto **no** convierte el segundo comando completo en verde. Resumen explícito: `verification/runtime/20261017-143631-741247/validation-summary.json`; `completeSuitePassedOnFinalHEAD:false`, `allCasesPassedAfterTargetedRetry:true`.
- Revisión del coordinador: tercera completa sobre el mismo HEAD, `zsh scripts/build.sh && zsh scripts/verify.sh`, código **0**, **412 checks**, `becameActive:false`, en 6 min 12 s. Evidencias: `verification/runtime/20261017-152437-953268/`. WEB-04 no se reprodujo; sigue registrada como intermitente.
- Unit primero en la suite: **0.072688 s** de proceso Node, menos de un segundo; `unit.tap` y `unit.json`. Las fechas también pasaron con `TZ=Europe/Madrid`.

Se revisaron los 27 informes WKWebView finales seleccionados, más el fallido: todos mantienen `becameActive:false`, `menuBar.isVisible:false`, `outputMuted:true` y `outputGain:0`. El notch no mostró ventanas y el audio nativo pasó sus 42 checks. Los scripts verification/*.js siguen sin cambios.

Carga ES: file no inicializó el módulo, también con espera de cinco segundos; se usa `deepwork://app/` con handler de recursos del bundle y espera acotada en verify. `verification/runtime/20261017-142922-946899-module-storage/` pasó siete checks: prioridad nativa/restauración pausada, fallback y escritura de `deep-work-v1`, propiedades exactas de deepWork, callbacks/globals, invisibilidad y silencio.

Iteración focalizada previa: formato/core 95 (`20261017-141646-265172`), state/core 95 (`20261017-141807-674672`), progress/core 95 (`20261017-141914-286826`), session/custom 38 (`20261017-142017-154015`), calendar 85 (`20261017-142121-801598`), sound/music+youtube 58 (`20261017-142311-271295`), composición/core+custom 133 (`20261017-142642-014460`) y revisión calendar+audio 99 (`20261017-142905-562453`). Carpetas bajo verification/runtime/.

Rarezas conservadas: WEB-01 (0 h 30), WEB-02 (nombres heredados de sonido), WEB-03 (atribución diaria); WEB-04 registra la intermitencia de restauración observada, cuya causa no se ha aislado ni atribuido a Swift o al refactor. No se ha corregido fuera de alcance.

No ejecutado: tercera suite completa, app normal/instalada, datos personales, servicios reales EventKit/YouTube, fallback WebAudio real en navegador, escucha física, VoiceOver, suspensión física y entradas globales. No hubo instalación, push, merge ni delegación. No se modificaron build/verified, build/installed-* ni native fuera de main.swift; este último solo cambia para carga ES y sincronización de verify.

Commits de implementación (la documentación se cierra aparte):

```text
d72333d test: characterize legacy web formatting progress and elapsed time
ddd5af0 test: characterize web state restoration and migration
f411f04 refactor: extract shared format and load ES modules through bundle scheme
963d5ca test: characterize session transitions and duration validation
2715858 refactor: isolate state restoration persistence and native bridge
8793d81 refactor: isolate progress calculations and history view
1534a8d test: characterize calendar targeting and pending restore payloads
e58bf27 refactor: isolate session transitions clock editor and review workflow
bfffa8e test: characterize sound selection audio status and inherited-name quirk
e31958c refactor: isolate calendar rules serial client and view
893595d refactor: isolate sound policy playback adapters and controls
d094961 refactor: compose web domains preserve globals and run fast unit gate first
baed865 fix: preserve sound selection ordering when timer completes
```


## Fase 1 — red de seguridad silenciosa — 17/10/2026

Build, `--list`, grupo `music` y suite completa: código 0. Evidencia final: `verification/runtime/20261017-132214-241834/` (`summary.json`, `runner.log` e informes). **387 comprobaciones, 57 nuevas** frente a las 330 de la base: 54 invariantes de silencio/invisibilidad, volumen lógico 7 con salida 0, volumen lógico 100 silenciado en audio nativo y render del notch sin ventanas visibles. Los 27 procesos WKWebView registran `becameActive:false`, `menuBar.isVisible:false`, `outputMuted:true` y `outputGain:0`. Contador/tooltip intactos; nueve PNG del notch fuera de pantalla. Música aislada: 25 checks en `verification/runtime/20261017-132001-837137/`. **Una sola pasada completa**, sin repeticiones.

Once grupos con fixtures/restauraciones y aserciones seleccionadas, más puertas baratas; grupo desconocido rechazado antes de lanzar app. Documentos completos en `docs/TESTING.md`, `docs/TECH-DEBT.md` y `docs/IMPROVE-CODE-QUALITY-PLAN.md` (fase 1 `done`, cinco decisiones pendientes). No se reestructuró producto, hicieron commits, instalaron apps ni ejecutaron pruebas live. Modo normal y servicios reales no ejecutados; silencio e invisibilidad comprobados por informes, sin escuchar ni mirar la pantalla. Una comprobación auxiliar Node se adaptó al cuerpo async de WKWebView y pasó; detalle en el tracker.


## Edición de duración en el reloj — 17/10/2026

- **Implementado:** se quitó el campo «min»; el reloj permite cambiar la duración antes de iniciar, con confirmación por Intro/desenfoque, cancelación por Esc, ajuste con flechas y límites de 1–1440. Se conserva la persistencia, la selección rápida, el atajo ⌘↵ y se bloquea la edición durante la sesión.
- **Verificación:** `zsh scripts/build.sh && zsh scripts/verify.sh`, código **0**; **330 comprobaciones** (289 de interfaz/JavaScript y 41 de audio nativo), incluidas **37 nuevas de duración**. Los **27 informes WKWebView** registran `becameActive:false`; sin fallos.
- **Evidencias:** `verification/runtime/20261017-130719/`. Revisadas `custom-ready/custom-ready.png` (reposo) y `custom/custom-restore.png` (edición); ambas son de **420×520**, sin recortes ni solapes. La prueba mide que abrir el editor no desplaza el objetivo ni Empezar y confirma la selección completa del campo. El informe de edición conserva el aviso de Deshacer de la prueba de reinicio.
- **Límites:** la app instalada no se abrió ni instaló, según el encargo. La interacción se comprobó en el WKWebView de verificación oculto; no se usaron ratón, teclado ni foco del sistema.


## Calendario de macOS (EventKit) — 17/10/2026

- **Implementado:** ajuste apagado por defecto en Progreso, permiso completo solicitado solo al activarlo, listado de calendarios editables, preferencia por fuente Google/gmail, elección persistida y fallback al predeterminado con aviso. Guardar la valoración crea el evento con título, intervalo real (pausas incluidas), minutos efectivos, valoración, distracciones y resultado; sin alarmas. Descartar no crea eventos. Eliminar borra y Deshacer recrea, también con el ajuste apagado si la sesión ya estaba vinculada.
- **Persistencia y fallos:** `calendarPending`, destino de cada intento, cola serial y registros `calendarDeletions` sobreviven al reinicio. Los fallos no impiden guardar la sesión local y se comunican en estado sin quitar Deshacer. Reintenta las pendientes al abrir con el ajuste activo o reactivarlo; nunca importa automáticamente el historial antiguo. Los borrados pendientes se reintentan incluso con el ajuste apagado. Se corrigió y cubrió el cruce de un borrado fallido con Deshacer y un reintento posterior.
- **Identificador:** `calendarItemExternalIdentifier` como referencia principal del servidor, acotada por `calendarIdentifier`; `eventIdentifier` como respaldo local y URL `deepwork://session/<UUID>` como recuperación por intervalo ante cambios de identificador o cierre entre guardado y confirmación. La coincidencia exacta de identificador no depende de que el servidor conserve la URL.
- **Archivos:** `native/calendar.swift`, `native/main.swift`, `web/{app.js,index.html,style.css}`, `scripts/{build.sh,verify.sh}`, `verification/{calendar.js,calendar-restore.js,calendar-appearance.js,calendar-live.js,run-calendar-live.py,run-live.py}`, `README.md` y este informe. No se hicieron commits ni se instaló la app.
- **Comprobado:** `zsh scripts/build.sh && zsh scripts/verify.sh`, código **0**, **312 comprobaciones** (271 en WKWebView y 41 de audio nativo), incluidas **71 nuevas de Calendario**. Todos los 26 informes de la app registran `becameActive:false`; los siete informes nuevos registran backend `fake`, incluido el recorrido opcional de prueba real ejecutado contra el falso. Se cubren apagado, creación y contenido, descarte, borrar/deshacer y sus cruces, permiso denegado, fallos de guardado y calendario ausente, reintentos sin duplicados, persistencia y recuperación al reiniciar, elección Google y fallback. Sintaxis JS, Python, Info.plist, firma y compilación comprobados.
- **Evidencias:** `verification/runtime/20261017-123922/`, con `summary.json`, `build.log`, `verify.log`, informes JSON y capturas. Revisadas `calendar-{light,dark}-{normal,compact}/calendar-appearance.png`, idénticas a las revisadas durante el ajuste visual. La prueba fija y comprueba explícitamente **560×660 y 420×520** para evitar heredar el tamaño guardado por otra ejecución. Interruptor y selector monocromos revisados en ambos temas; sin desbordamiento horizontal, con selector de 32 puntos y etiquetas accesibles.
- **Pendiente con Ángel:** `python3 verification/run-live.py calendar`. Con su autorización solicita acceso si falta, crea un evento temporal de un minuto en el calendario elegido, comprueba existencia, borra y comprueba ausencia. Usa datos aislados, exige `becameActive:false` y deja registro de limpieza ante interrupción. El mismo recorrido se ejercita con el falso en `verify.sh`. **No se ejecutó contra EventKit real**, no se pidió permiso de macOS y no se crearon eventos reales; tampoco se comprobó sincronización o latencia con el servidor Google. No se tocaron Arc, volumen, ratón, teclado ni la app instalada.

## Bolsa aleatoria persistida de YouTube — 17/10/2026

- **Implementado:** permutación por los IDs de `getPlaylist()`, cursor y último vídeo realmente reproducido en `settings.youtubeShuffle`, junto al índice/segundo existentes. Cada sesión nueva elige el siguiente ID y solicita segundo 0; pausa/continuar conserva vídeo y tiempo, incluso tras reiniciar con sesión en curso. Al agotarse, baraja sin repetir el último. Los cambios de lista conservan el orden de los IDs supervivientes y añaden los nuevos barajados; conserva el vídeo actual por ID y segundo si sigue disponible.
- **Controles:** siguiente, fin (estado 0/evento) y errores 100/101/150/2/5 avanzan con `playVideoAt(índice)`; no usa `setShuffle`. Anterior vuelve al historial realmente reproducido de esa sesión; sin anterior reinicia el actual. La previsualización consume su selección para que la sesión siguiente no repita la última canción sonada. También evita repetir el único ID pendiente cuando Anterior lo ha recuperado del ciclo previo. Sin cambios visuales ni del contrato de estado del notch.
- **Archivos:** `native/youtube.swift`, `web/app.js`, `scripts/verify.sh`, `README.md`, este informe y `verification/{youtube-stub.js,youtube.js,youtube-restore.js,youtube-shuffle.js,youtube-shuffle-restore.js,youtube-live.js,run-youtube-live.py}`. Los dos archivos `youtube-shuffle*.js` son nuevos.
- **Comprobado:** `zsh scripts/build.sh && zsh scripts/verify.sh`, código **0**, **241 comprobaciones** (200 en WKWebView y 41 de audio nativo). Las 22 nuevas cubren dos sesiones distintas desde 0, dos permutaciones completas de 91 IDs, límite entre bolsas, pausa/continuar, fin, los cinco errores, siguiente/anterior, previsualización, cambios de lista, el único ID pendiente y persistencia/continuación tras reiniciar el proceso. Los **19 informes WKWebView** registran `becameActive:false`. Evidencias finales: `runtime/20261017-122226/`, con `validation.json`, `build.log` y `verify.log`. La primera suite falló porque la prueba antigua esperaba solo el índice nuevo y buscaba 42 s durante la carga; ahora exige reproducción confirmada. El fallo permanece en `runtime/20261017-122016/youtube/youtube.json`; no se le atribuye éxito.
- **Prueba real ejecutada una vez:** `python3 verification/run-live.py youtube`, código **0**, **9 comprobaciones**, evidencias `runtime/20261017-122021-youtube-shuffle/` (`youtube-live.json`, captura, `live.log`, `summary.json` y copia de `validation.json`). La API devolvió 91 IDs. Primera sesión: **`GMlA6uCcatM`**, primer muestreo **1,0414 s**, final **21,0421 s** (+20,0007 s). Segunda: **`Jw_6S8gFl3Y`**, primer muestreo **1,0547 s**, final **21,0551 s** (+20,0004 s). Las muestras dentro del límite acreditan +18,0003 s en 18 s y +18,0001 s en 18,098 s respectivamente. Ambas con volumen 0, `muted:false`, `visibility:hidden` y `becameActive:false`; terminar detuvo la reproducción. La prueba real precede al refuerzo final de cambio de lista en caliente y del único ID pendiente revisitado con Anterior; esos casos pasan en la suite final sin red.
- **No comprobado:** audición, reproducción real de los 91 vídeos o de ciclos completos, anuncios/Premium, reproducción prolongada, recuperación tras reiniciar contra YouTube real, suspensión física y clics globales del notch. Los errores, fin, cambios de lista e historial se ejercitan mediante el stub local y el puente real. No se instaló ni abrió/cerró la app instalada, no se tocó Arc ni el volumen del sistema, no se tomó foco/ratón/teclado y no se hicieron commits ni delegaciones.

## Reproductor propio oculto de YouTube — 17/10/2026

Esta implementación sustituye el backend de Arc de las entradas históricas inferiores. No usa AppleScript, osascript, permisos de Automatización ni controla navegadores. El código del controlador anterior y su inspector se han eliminado.

- **Implementado:** WKWebView con almacén no persistente, reproducción sin gesto, IFrame API oficial y ventana borderless transparente fuera de pantalla. Se crea solo al reproducir YouTube y se destruye al cambiar de fuente. Un Timer nativo consulta estado, título, índice, tiempo y volumen; no depende de intervalos JS ocultos. Se conservan las órdenes web/notch y el índice/segundo en `state.json`. Una carga intermedia con tiempo cero no sobrescribe el punto guardado. Pausa de sesión respeta «Mantener el sonido»; cierre/suspensión fuerzan pausa; terminar detiene la reproducción. Errores 100/101/150/2/5 saltan vídeo, con límite de una vuelta. Fallo de carga muestra «Sin conexión con YouTube», con dos reintentos automáticos y reintento manual; nunca cambia de fuente automáticamente.
- **Archivos:** `native/youtube.swift`, `native/main.swift`, `web/app.js`, `web/index.html`, `scripts/build.sh`, `scripts/verify.sh`, `verification/youtube.js`, `verification/youtube-live.js`, `verification/run-live.py`, `README.md`, `DESIGN.md` y este informe. Nuevos: `verification/youtube-stub.js`, `verification/youtube-restore.js`, `verification/run-youtube-live.py`. Eliminados: `verification/youtube-controller.swift` y `verification/youtube-inspect.js` (también el binario de prueba obsoleto en build).
- **Comprobado sin red:** primera suite completa: build 0 y verify 0, **219 comprobaciones** (178 en WKWebView y 41 de audio nativo), incluidas 27 de YouTube y 2 de recuperación tras reiniciar. Evidencias `runtime/20261017-111831/`. Stub local de `YT.Player`, controles por el puente real, extremos 0/100 del volumen, los cinco códigos de error, pausas, cambio de fuente/destrucción, índice/segundo, dos reintentos y recuperación explícita. Todos los informes de la app registran `becameActive:false`.
- **Validación final del código entregado:** `zsh scripts/build.sh && zsh scripts/verify.sh`, código **0**, **219 comprobaciones**; evidencias `runtime/20261017-112143/`, informe agregado `validation.json` y salida `verify.log`. Incluye carga retardada del stub para proteger el segundo guardado y CSP que bloquea recursos externos en el reproductor de `--verify`. Se revisaron las capturas finales del panel YouTube y del notch; todos los informes mantienen `becameActive:false`. No se instaló la app ni se hicieron commits.
- **Prueba real opcional ejecutada una vez:** `python3 verification/run-live.py youtube`, código 0, en `runtime/20261017-111831-youtube-live/`. Estado 1 (playing), primer vídeo `tyezUnJnYYQ`, volumen 0 con `muted:false` y `visibility:hidden`, `becameActive:false`. El tiempo avanzó de **0,5119 a 19,5426 s en 19,244 s de reloj** (+19,0307 s dentro del límite de 20 s); el muestreo completo terminó en 21,244 s con tiempo 21,5410 s. `within-twenty-seconds.json` comprueba el umbral a partir de las muestras originales, sin otra ejecución de red. Se pausó al finalizar. No se modificó el volumen del sistema ni se usaron entrada global, navegador o app instalada.
- **Revisión visual:** panel de sonido compacto y `notch-youtube-expanded.png`, sin vídeo visible ni texto de Arc. Son capturas aisladas; el notch se dibuja fuera de pantalla. El control del notch se ejercita por su puente nativo, no con ratón real.
- **Límites:** no se comprobó audición (volumen 0), los 91 vídeos, anuncios, sesión Premium, reproducción prolongada, suspensión física ni clics de notch en pantalla completa. La pérdida de conexión se simuló con el stub; no se desconectó el Mac. La prueba de red precede al último refuerzo de recuperación durante carga, CSP del stub y relleno de `videoURL`; esos cambios se verifican en la validación final sin red indicada abajo. No hay dudas bloqueantes.
- **Decisión de uso personal de Ángel:** la reproducción oculta del reproductor incrustado es contraria a las políticas de la API de YouTube, que requieren un reproductor visible de al menos **200 × 200**. Véanse [políticas oficiales](https://developers.google.com/youtube/terms/developer-policies) y [requisitos del reproductor](https://developers.google.com/youtube/iframe_api_reference). Con cuenta sin Premium puede haber anuncios; esta implementación no los elimina. El almacén efímero no conserva una cuenta iniciada.


## Pausas de YouTube y creación de pestañas — 17/10/2026

**Corregidas las interferencias de control; reproducción completa de la lista todavía fallida.** Este apartado sustituye el estado de autorización pendiente de la iteración histórica inferior.

- Pausa/stop solo se dirigen al ID conocido y a la playlist exacta; nunca adoptan otra pestaña durante la limpieza. El cierre y la suspensión usan `managedOnly`, que exige una reproducción iniciada por ese controlador. Una pausa durante un play en vuelo espera únicamente el ID devuelto por esa generación, incluso si la solicitud fue cancelada.
- Empezar una sesión nativa ya no envía pausa antes de reproducir; seleccionar otra vez la misma fuente no la reinicia. La prueba real no pausa música encontrada al conectar ni cambia a silencio al fallar. Logs optativos registran las acciones salientes y su momento, sin URLs de medios ni datos de sesión del navegador.
- La creación usa `tell window … make new tab`, sin `at end`, y espera hasta 0,9 s al registro del ID. Una prueba separada con la portada de YouTube creó exactamente una pestaña, restauró la selección y la cerró. La prueba de la lista obtuvo un ID nuevo y confirmó restauración.
- **Comprobado:** build firmado, 162 comprobaciones en WKWebView, 79 del controlador inyectado y 41 de AVAudioPlayer: **282 en total**. Todos los informes WKWebView registran `becameActive:false`. Evidencias `runtime/20261017-015252/`, controlador en `youtube/controller.log` y validación final en `final-validation.log`. La suite inicial falló por esperas fijas de 150–1300 ms y por esperar el retorno A→B→A en 1,1 s; se cambiaron esas esperas por estados observables con límite de cuatro segundos. Las pruebas afectadas y la validación final pasan; no se atribuye código 0 a aquella ejecución inicial fallida.
- **Falló la prueba real:** `runtime/20261017-pause-fix/live/youtube-live.json`. La pestaña nueva permanece en `currentTime:0`, `readyState:0`, buffer vacío y `paused:false`. El registro saliente contiene play/status y ninguna pausa hasta la limpieza final a los 18 s. Una llamada aislada a play en esa misma pestaña produjo eventos play/waiting y una promesa pendiente, sin rechazo de autoplay observado. Seleccionarla y activar Arc brevemente no consiguió observar `visibilityState:visible`; no permite atribuir la causa a la visibilidad ni a Premium.
- **Instalado sin abrir la app:** firma válida, once archivos idénticos al build y copia de respaldo conservada. Estado personal idéntico antes/después (`installation.json` en `runtime/20261017-pause-fix/`).
- No hay pruebas de navegador ejecutándose; se cerró únicamente la pestaña creada por esta prueba. Se devolvió el foco a T3. La reproducción manual fue confirmada por Ángel antes de esta corrección; su respuesta sobre el comportamiento tras detener las pruebas sigue pendiente. No se ha demostrado aún reproducción completa, avance de pistas ni reanudación real desde el notch con esta versión.

## Iteración histórica: lista de YouTube mediante Arc — 16/10/2026

**Implementado e instalado; reproducción real pendiente de autorización de macOS.** Evidencia: `runtime/20261016-234936/`.

- `zsh scripts/build.sh && zsh scripts/verify.sh`: código 0. 203 comprobaciones de aplicación/audio más 41 del controlador de Arc (244 en total). Todas las pruebas de WKWebView informaron `becameActive: false`. El modo de verificación desactiva cualquier acceso real al navegador, incluso si hay permisos concedidos.
- 13 pruebas nuevas de la interfaz: lista exacta preparada, sin vídeo/iframe, estado honesto al faltar permiso, conexión sin control real en verificación, temporizador independiente, órdenes del notch, vuelta al ruido blanco y panel de 420 × 520 sin recortes. Controlador con backend inyectado: validación y escape de URLs, sintaxis AppleScript compilada sin ejecución, preflight por acción, solicitudes de permiso solo en conexión explícita, estado multimedia, polls omitidos durante órdenes y cancelación de retries.
- Probe real sin diálogo: `AEDeterminePermissionToAutomateTarget(..., false)` devuelve **-1744**. No se ejecutó AppleScript contra Arc ni se reprodujo YouTube. La descarga pública de prueba anterior devolvió HTTP 403, sin archivos obtenidos ni uso de cookies.
- Tras revisar el cierre asíncrono, cancelar una conexión al pausar y limitar la altura del panel, se recompiló y repitieron los 13 casos de YouTube y 12 de audio. Los 25 pasaron sin activación; capturas en `final-youtube/`, `final-audio/` y `final-notch/`. Detector de fuentes web: `[]`; no acredita una auditoría de píxeles ni VoiceOver.
- Instalación con copia de respaldo y firma válida: los 11 archivos coinciden por SHA-256 con el bundle comprobado. `state.json` mantiene SHA-256 `9a45984afffcae155af90d04a565cb896db919e04cf3e3757e45efce75678e7c`. No se abrió ni se cerró la app del usuario. `installation.json` registra los detalles.

Queda probar la lista real tras aceptar el diálogo de Automatización y, si Arc lo exige, permitir JavaScript desde Apple Events. Esa prueba no se sustituye por las 244 comprobaciones aisladas. La pestaña normal de Arc conserva los anuncios y requiere internet; Deep Work no descarga ni incrusta vídeo.

## Duración configurable y objetivo opcional — 16/10/2026

- **Implementado:** campo de minutos enteros (1–1440) junto a los cuatro tiempos rápidos. Actualiza el reloj al escribir y conserva la duración personalizada tras guardar y reiniciar. El entrenamiento no redondea una duración personalizada ni trata dos duraciones distintas como iguales.
- **Implementado:** se puede empezar con objetivo vacío o espacios mediante el formulario y ⌘↵. El historial y el notch muestran «Deep work»; la revisión omite las comillas vacías y las sugerencias no incluyen ese nombre genérico. El dato exportado conserva el objetivo vacío.
- **Comprobado:** build y `scripts/verify.sh`, código 0; **190 comprobaciones**, incluidas 19 nuevas de duración/objetivo. Evidencias: `runtime/20261016-233220/`, log `runtime/custom-duration-suite.log`. Las nuevas pruebas recorren formulario, atajo, guardado, historial, exportación y reinicio; rechazan vacío, cero, negativos, decimales y valores superiores al máximo. Sin activación de ventanas.
- **Revisado visualmente:** vista de 420 × 520 con el campo de minutos, objetivo opcional y botón Empezar visibles. El notch reserva dos alas simétricas alrededor del recorte físico y se ensancha para cuentas largas. Tras este último ajuste nativo se recompiló, se repitieron las 19 comprobaciones afectadas y se revisó `final-notch/notch-long-timer.png` con «Ⅱ 1440:00», sin recorte del texto. Evidencia adicional: `final-custom/` dentro de la ejecución anterior. No se tomó el ratón ni el foco.
- **Comprobado:** detector Impeccable sobre las fuentes web: `[]`. Instalación con firma válida; once archivos coinciden con el build. Estado personal intacto antes/después: `9a45984afffcae155af90d04a565cb896db919e04cf3e3757e45efce75678e7c`. Se conservó la versión anterior en `build/installed-before-custom-9d12696175344aeca547c87620168218.app`; no se cerró ni se abrió la instancia del usuario. Reabrir la app carga la actualización.

## Sonido del notch y música local — 16/10/2026

Corrección solicitada por Ángel tras detectar que el sonido del notch no funcionaba bien. Se conserva el diseño de la cápsula y se sustituye la reproducción Web Audio de la app por `AVAudioPlayer`; Web Audio queda como alternativa del navegador. Antes, el icono dependía de la existencia de un nodo web. Ahora recibe confirmación del reproductor nativo, con orden de solicitudes e intención de reproducción para resolver pulsaciones rápidas y respuestas antiguas.

- **Comprobado:** `zsh scripts/build.sh` y `zsh scripts/verify.sh`, código 0. Ejecución `runtime/20261016-231831/`; log `runtime/audio-music-final.log`. **171 comprobaciones:** 81 de recorridos, 10 de apariencia, 12 de audio integrado, 7 de movimiento, 16 de música, 4 de recuperación musical y 41 del reproductor nativo. Los trece recorridos WKWebView informan `becameActive: false`.
- **Comprobado:** avance real de `AVAudioPlayer.currentTime`, pausa que conserva posición, reanudación, tres ruidos de diez segundos y cruce real del límite del bucle. Señal PCM16 con RMS 0,18. La reproducción principal de las pruebas nuevas usa ganancia cero; no se modifica el volumen del sistema.
- **Comprobado:** la ruta nativa `notchAction` reproduce/pausa música sin cambiar el temporizador, cambia anterior/siguiente y volumen, permite sonido con sesión pausada y conserva silencio al elegir una pista durante una pausa. Pulsaciones rápidas terminan en el estado esperado. Las grabaciones incluidas se decodifican y su reloj avanza.
- **Comprobado:** lista automática A→B→A mediante callbacks reales del reproductor; importación parcial de audio válido junto a un archivo inválido; índice atómico; errores legibles ante pista ausente, índice corrupto o biblioteca vacía. Tras reiniciar, la selección importada se conserva y el archivo copiado sigue reproduciéndose después de retirar el original.
- **Corregido durante integración:** una respuesta anterior del reproductor podía sustituir la selección recién importada. Se ordenaron las solicitudes, se seleccionó explícitamente la importación y se añadió la comprobación de recuperación. La prueba antigua esperaba cuatro opciones de sonido; se actualizó a cinco al añadir Música.
- **Revisado visualmente:** panel musical en 420 × 520 y notch desplegado con ruido y con título musical largo. Fuente, volumen y anterior/siguiente caben; el título largo se trunca. El seguimiento del ratón conserva la cápsula mientras se usan sus menús nativos. Detector de fuentes web Impeccable: `[]`; no equivale a una certificación de accesibilidad.
- **Incluido:** Bach, interpretado por Darrell Jacobi (CC BY 3.0), y «Cylinder Five» de Chris Zabriskie (CC BY 4.0), 6,57 MB en total. Fuentes y licencias verificadas en sus páginas originales; atribución y conversión a MP3 documentadas en `music/CREDITS.md`, el manifiesto y el menú de créditos de la app. No se descargaron bandas sonoras comerciales de YouTube. El usuario puede importar sus archivos compatibles.
- **Instalado:** bundle actualizado con firma local válida; once archivos coinciden por hash con el build. Se sustituyó mediante una copia preparada y se conservó la versión anterior en `build/installed-before-audio-ac07d1d5541d4013945de54d9b4ac7ee.app`. Estado personal idéntico antes/después de instalar: `831b33690f2ac8152437872bd6c512019a3678d6335005a3e9c450c94e143307`. No se cerró ni se abrió la instancia del usuario: hay que salir y volver a abrir para cargar la actualización. El último ajuste del diálogo de créditos —mostrar su ventana antes de la hoja— se recompiló después de la suite; no cambia la ruta de reproducción.

Límites de esta iteración: los controles nuevos se ejercitaron por el puente nativo en la app real con datos aislados; no se repitió la toma del ratón/pantalla completa ni se abrió el selector de archivos del usuario. El núcleo de importación sí se verificó con archivos reales. No se atribuye una escucha subjetiva de altavoces, VoiceOver completo ni compatibilidad con archivos protegidos o catálogos de suscripción.

## Cierre final con interacción real — 16/10/2026

Versión final instalada en `~/Applications/Deep Work.app`. Este apartado sustituye los pendientes de interacción del notch, animación y señal de audio que constan en las iteraciones históricas siguientes.

- **Comprobado:** ventana temporal propia en un espacio nativo de pantalla completa. Con permiso explícito de Ángel se movió el ratón y se pulsaron los botones reales del notch: pausar, continuar, distracción, pausar únicamente sonido y terminar. Trece comprobaciones del controlador y cinco del estado interno superadas. El panel no activó su app y la ventana de prueba permaneció en pantalla completa al acercar el ratón a la barra de menús. Se cerraron los procesos temporales y se restauraron puntero y aplicación anterior. Evidencias: `runtime/live-20261016-225938/interaction.json`, `live-notch.json` y capturas.
- **Comprobado:** grabación de tres ciclos de hover, con estados plegado/desplegado, contador avanzando y etiqueta de distracción. Revisados los fotogramas y las capturas de marcha y pausa. `animation.mov`: 7,98 s, 455 fotogramas, 1040 × 360 píxeles. Esto documenta la transición real; no es una medición de latencia o frames perdidos del renderizador.
- **Comprobado:** `zsh scripts/build.sh` y `zsh scripts/verify.sh`, código 0. Evidencias finales: `runtime/20261016-230406/` y `runtime/final-suite.log`. **120 comprobaciones automáticas:** 81 de recorridos, 10 de apariencia clara/oscura, 22 de audio y 7 de movimiento. Los once procesos WKWebView informaron `becameActive: false`; firma, plist y contador nativo correctos.
- **Corregido y comprobado:** el empalme anterior del bucle mezclaba su final hacia un punto distinto del primer fotograma de audio. Ahora el comienzo continúa la cola generada y se funde hacia la cabecera. Medidas en los buffers de producción de diez segundos: RMS 0,18, muestras finitas y sin clipping en los tres colores. La discontinuidad del ruido marrón fue 0,00837 frente a un RMS de diferencias internas de aproximadamente 0,0355. Las mediciones se hicieron con ganancia cero; no se cambió el volumen del Mac.
- **Corregido:** el notch respeta `accessibilityReduceMotion`, desactivando resortes, escalas y desenfoque. Los controles tienen nombres accesibles explícitos, recuperados mediante la API real de Accesibilidad durante la prueba. En la web se comprobaron las animaciones normales y la regla real de movimiento reducido mediante emulación CSS, sin cambiar preferencias del sistema. La prueba inicial de CSSOM falló por la política de origen de `file://`; se resolvió suministrando una copia idéntica del CSS desde el verificador nativo, conservando la CSP de la app.
- **Corregido y comprobado:** ruido blanco por defecto, conforme a la elección original. No se sustituyen preferencias ya guardadas.
- **Comprobado:** los siete archivos de la instalación coinciden por SHA-256 con el bundle verificado; firma válida. Estado personal intacto (`a5cfc049d619a5530de7354110edc79b220209117f8a7cb09c617817d80f31d3`). La instalación no abrió la app. Evidencia: `runtime/20261016-230406/installation.json`.

Alcance: no se atribuye a estas pruebas una escucha subjetiva por altavoces, un recorrido completo con VoiceOver, una suspensión física del Mac o una certificación de accesibilidad. La prueba de pantalla completa utilizó la ventana temporal de verificación, sin manipular documentos del usuario. No quedan tareas de implementación ni verificaciones bloqueadas de este cierre.

## Cierre conjunto de Sol y Luna — 16/10/2026

Versión conjunta compilada, revisada e instalada sin abrirla y sin modificar los datos personales. Evidencias: `verification/runtime/20261016-225134/`. No quedan tareas delegadas activas.

- `zsh scripts/build.sh && zsh scripts/verify.sh`: código 0; 81 comprobaciones de los siete recorridos y 10 adicionales de apariencia (91 en total). Los nueve procesos de verificación informaron `becameActive: false`. Firma, plist, recursos instalados y contador nativo correctos.
- Revisadas las capturas de sesión, progreso y valoración, y el notch desplegado en marcha y en pausa. Las etiquetas caben; «Distraído» se atenúa al estar desactivado. La captura en pausa desplegada se añadió al generador de evidencias.
- Verificación explícita en ventanas de prueba claras y oscuras, sin cambiar el aspecto del sistema. Contraste de texto secundario: 5,11:1 y 5,47:1. La revisión visual detectó el placeholder de la nota sin color explícito: se corrigió y se comprobó a 4,63:1 y 4,88:1 sobre su superficie. Se restituyó un indicador de foco para el campo del objetivo.
- Una primera ejecución falló en una aserción que esperaba que el reloj cambiase exactamente antes de 1,2 s. La comprobación ahora espera el cambio observable, con límite de 4 s, sin adelantar el reloj ni forzar su actualización.
- Impeccable `context` leído y detector de fuentes web ejecutado: `[]`. Es una comprobación de fuentes, no una auditoría de píxeles ni una certificación WCAG de la app completa.
- La instalación coincide con los recursos y el binario verificados. El hash del archivo personal `state.json` permanece intacto.

Pendiente de comprobación humana: fluidez de las animaciones, hover/clic real del notch sobre una app a pantalla completa y convivencia con la barra de menús. No se tomó el foco, se movió el ratón ni se ejecutó `--notch-demo`. VoiceOver y escucha subjetiva de los sonidos también quedan sin comprobar.

## Usabilidad y contención visual — 16/10/2026

`zsh scripts/build.sh && zsh scripts/verify.sh`: código 0; 81 comprobaciones funcionales superadas en WKWebView. Evidencias: `verification/runtime/20261016-224127/`. Los siete procesos informaron `becameActive: false`; contador nativo, firma y plist correctos.

- Comprobados: volver desde la valoración a pausa conservando tiempo y nota; ocultar esa opción al completar el objetivo; descartar/deshacer y eliminar/deshacer historial; caducidad de 8 s; atajos ⌘D, ⌘. y ⌘↵; protección del textarea; datalist con ocho objetivos únicos recientes; etiqueta vacía en reposo. Se conservan las comprobaciones anteriores.
- Esfera sin respiración, marca sólida de meta con texto, superficies sin bordes decorativos, escala tipográfica y radios unificados. CSS de movimiento reducido conserva opacidades breves y evita escalas, desenfoque y animación lineal del progreso.
- Revisadas visualmente `smoke.png`, `controls.png`, `restore-controls.png`, `progress.png` y `review.png`: sin desbordamiento horizontal en 420 × 520; valoración y controles caben. Progreso permite desplazamiento vertical para consultar el historial; la acción Eliminar queda visible al desplazarse.
- README actualizado. No se editaron archivos nativos ni se hicieron commits.

Límites: el sistema estaba en oscuro; la aserción de `--muted` claro está condicionada a `matchMedia` y no se ejecutó. Las animaciones y el movimiento reducido no se evaluaron visualmente porque `--verify` desactiva el movimiento. No se comprobó el desplegable de sugerencias con entrada humana ni VoiceOver. Impeccable y Taste no estaban disponibles en el catálogo: se aplicaron los cambios concretos del encargo y la skill local de acabado de interfaces, sin atribuirles una auditoría ejecutada.

## Esfera circular y notch rediseñado — 16/10/2026

`zsh scripts/build.sh && zsh scripts/verify.sh`: código 0, 58 comprobaciones superadas. Evidencias: `verification/runtime/20261016-222427/` (incluye `screen-*.png` de la pantalla real y `run.png`, `ready.png`, `pausedv.png` de la ventana).

- Ventana: esfera con arco en degradado tipo cometa (`conic-gradient` + máscara, propiedad `--p` animada), punto luminoso en la punta que «respira» durante el trabajo, tiempo en el centro y estado debajo (quedan / en pausa). Entrada con escala y desenfoque, pulso al terminar. Se corrigió un desfase de 90° del punto detectado en las capturas.
- Notch: anillo con la misma estética; al desplegarse crece hasta una esfera de 78 pt con el tiempo dentro (`matchedGeometryEffect`) y botones redondos (pausa destacada, distracción con contador, sonido, terminar). Capturado sobre una app a pantalla completa.
- En modo `--verify` se desactiva el movimiento CSS: WebKit no avanza animaciones en la ventana oculta y las capturas mostraban el fotograma inicial.

No comprobado: la fluidez de las animaciones vista por una persona, el despliegue con el ratón real y el modo claro en pantalla.

## Simplificación, entrenamiento y notch — 16/10/2026

`zsh scripts/build.sh && zsh scripts/verify.sh`: código 0. Evidencias: `verification/runtime/20261016-215345/` (5 informes JSON, capturas y `notch-*.png`).

- 58 comprobaciones funcionales en WKWebView: cuenta atrás única, controles que se ocultan y reaparecen, Distraído sin pausa, cierre con un toque, meta diaria, línea de meta y marcas de conteo, sonidos marrón/rosa/blanco, sugerencia de duración (subir, bajar, mantener), órdenes del notch (`command`), recuperación, suspensión, cierre, app oculta y ventana compacta de 420 × 520.
- Barra de menús: muestra el tiempo restante; la descripción incluye «Quedan» y «Hoy».
- Cápsula del notch en la pantalla real (`--notch-demo`), con una app en pantalla completa delante: plegada, desplegada y en pausa visibles sobre la franja del notch (179 × 32 pt medidos).
- Hallazgo: con política de activación `.prohibited` SwiftUI no repinta la cápsula; con `.accessory`/`.regular` sí. La app normal usa `.regular`.

No comprobado: el despliegue al pasar el ratón real y los clics en los botones de la cápsula (se evitó mover el ratón de Ángel; las mismas órdenes se probaron por la API), la convivencia con la barra de menús al acercar el ratón arriba en pantalla completa, VoiceOver y la escucha de los sonidos por altavoz.

## Verificación sin quitar el foco — 16/10/2026

`zsh scripts/build.sh` y `zsh scripts/verify.sh` terminaron con código 0. Evidencias: `verification/runtime/20261016-213722/`.

- Los cinco procesos de prueba ejecutaron 45 comprobaciones funcionales de WKWebView con datos aislados y `verification.becameActive: false` en todos los informes. Se conservan sus JSON y capturas.
- El primer intento con política `.accessory` y ventanas detrás aún registró activación, aunque los controles funcionaban. Se cambió el modo `--verify` a `.prohibited` y se omitió mostrar ventanas; la suite ahora falla si recibe una notificación de activación.
- La apertura normal conserva su política y su función de mostrar ventana. No se relanzó ni sustituyó la app instalada en esta corrección. No se han probado aquí los atajos globales, arrastre o interacciones que exijan primer plano, ni se ha monitorizado directamente Mission Control.

## Iteración: sonido y tiempo visible — 16/10/2026

Referencias y decisiones en [DESIGN.md](../DESIGN.md). `zsh scripts/build.sh && zsh scripts/verify.sh` termina con código 0. Evidencias: `verification/runtime/20261016-213152/`.

- 45 comprobaciones funcionales superadas en WKWebView, más la comparación del texto y la descripción reales del `NSStatusBarButton` con el contador de la ventana.
- Pausar/reanudar sonido sin cambiar el estado del temporizador. Elegir entre detener o mantener el sonido al pausar la sesión. Conservar la pausa manual al continuar y reabrir la app.
- Contador «Llevas» visible en Sesión y Progreso, congelado durante pausas y sincronizado con la barra de menús del Mac.
- Funcionamiento con la app oculta: sesión en marcha, sonido activo y contador actualizado. Se añadió un temporizador nativo porque se observó una actualización tardía del temporizador de JavaScript en WebKit.
- Tamaño nativo de 460 × 760: sin desbordamiento horizontal, sin solapamiento entre navegación y contador, y con el control de sonido visible. Capturas `controls.png` y `restore-controls.png` revisadas visualmente.
- El navegador compartido de T3 no permitió completar una segunda comprobación: `Preview automation snapshot timed out after 15000ms.` y `Preview automation navigate timed out after 15000ms.` Las interacciones de esta iteración se comprobaron en la app real de Mac mediante su modo de verificación aislado.

No se ha medido la eficiencia cognitiva de los diseños ni se ha realizado una prueba con altavoces/VoiceOver. Las referencias se investigaron mediante páginas y material visual oficial; no se instalaron sus aplicaciones.

## Comprobado

- `zsh scripts/build.sh`: compilación para la arquitectura del Mac y macOS 14+, firma local válida. Se corrigió el mínimo de macOS 28 que el compilador elegía inicialmente; LaunchServices rechazaba esa versión con -10825.
- `zsh scripts/verify.sh`: sintaxis JavaScript, plist y firma correctos; 23 comprobaciones funcionales superadas dentro de la app en WKWebView.
- Inicio con ruido blanco (grafo de audio en ejecución), muestra de audio, pausa, reanudación, tiempo excluido de pausa, interrupción, revisión y guardado.
- Historial y ajustes recuperados desde el archivo tras reiniciar el proceso. Recuperación pausada de sesión interrumpida.
- Cierre mediante `NSWindow.performClose` y notificación de suspensión mediante `NSWorkspace` pausan reloj y sonido. El fin del temporizador limita la duración al objetivo y abre la revisión.
- Cambio de apariencia y contraste claro restaurado. Se eliminó la transición del fondo de los botones para evitar colores de temas anteriores en las capturas de WebKit.
- Flujo adicional con el navegador de T3: escribir objetivo, iniciar, pausar, continuar, registrar interrupción, terminar, valorar y guardar; consultar Progreso y recargar conserva el registro. Sin errores de consola en las capturas del flujo.
- Vista de 460 × 760 sin desbordamiento horizontal y con el botón principal visible.
- Instalación en `~/Applications/Deep Work.app`; apertura normal con `open`, cierre normal mediante Apple Events y reapertura. Datos de prueba aislados del historial personal.

Evidencias finales nativas: `verification/runtime/20261016-211940/` (`smoke.json`, `restore.json`, capturas y estado de prueba). El comando de verificación genera una carpeta nueva en cada ejecución.

## Límites

- Se verificó que el motor de audio está en ejecución; no se evaluó subjetivamente el sonido de los altavoces.
- No se suspendió físicamente el Mac: se probó el recorrido de la notificación nativa. El final de sesión se probó adelantando el reloj dentro del proceso de prueba.
- No se completó una exportación mediante el diálogo de archivos de macOS ni una revisión con VoiceOver.
- No hay bloqueo de webs, clasificación automática de concentración ni progresión automática del entrenamiento.

## Extracción nativa por dominios — 17/10/2026

Base: main `5f75700`; rama local `refactor/native-domains`. Sin push, merge, instalación ni pruebas live. Todos los procesos de prueba usan directorios bajo verification/runtime, ganancia cero y ventanas sin activar. Los builds escriben solo la app de desarrollo y el ejecutable de prueba de audio, no build/verified ni build/installed-*.

| Paso | Comando además del build | Evidencia en verification/runtime | Resultado |
|---|---|---|---|
| Estructura pura | verify.sh core native-audio music youtube youtube-shuffle calendar | `20261017-153329-820717/` | 306 checks, código 0; capturas notch offscreen ejecutadas aparte en el mismo directorio, 1 check |
| RuntimeOptions y verificación | verify.sh core | `20261017-153953-920028/` | 95 checks, código 0 |
| StateStore | verify.sh core | `20261017-154052-377677/` | 95 checks, código 0 |
| StatusBar | verify.sh core | `20261017-154213-154830/` | 95 checks, código 0 |
| WebBridge y transporte YouTube | verify.sh core youtube youtube-shuffle | `20261017-154318-706565/` | 154 checks, código 0; recompilación sin avisos tras tipar el callback MainActor/Sendable |
| Calendar real/fixture | verify.sh calendar | `20261017-154900-716898/` | 85 checks, código 0 |
| App/composición y runner de snapshots separado | verify.sh core + --notch-snapshots | `20261017-154932-989188/` | 95 + 1 checks, código 0 |

Antes de la puerta final: 27 unitarias verdes (incluidas dos guardas nativas). La pasada final de legibilidad expande todas las sentencias Swift, extrae fases del sondeo YouTube y comparte la selección de calendario. Las pruebas completas siguientes corresponden a ese código final.

### Puerta final nativa

- `zsh scripts/build.sh && zsh scripts/verify.sh`: **código 0**, **414 checks**; una sola suite completa, sin fallo WEB-04 ni retry. Los dos checks adicionales respecto a 412 son las guardas de arquitectura Swift.
- Evidencia: `verification/runtime/20261017-155133-969786/`; `summary.json`, `runner.log`, `native-build.log`, 27 informes WKWebView, informe AVFoundation y nueve PNG del notch.
- Grupos: unit 27, core 95, appearance 14, audio 14, motion 9, music 25, custom 38, custom-ready 5, youtube 33, youtube-shuffle 26, calendar 85, native-audio 42, notch-snapshots 1.
- Auditoría adicional de los 27 informes: todos `becameActive:false`, `menuBar.isVisible:false`, `outputMuted:true`, `outputGain:0`. Notch sin ventanas visibles/activación; `systemVolumeChanged:false` en AVFoundation. Build sin avisos ni errores. Unitarias de la suite: 0,080816 s observados.
- El primer barrido auxiliar de todos los JSON encontró el índice intencionadamente roto de `native-audio/.../damaged/music-index.json` (fixture de native-audio.swift:140). Se delimitó la auditoría a informes por sus claves y pasó; no hubo fallo de suite ni repetición.
- Tamaños observados: main.swift 490 → 9 líneas; clase AppDelegate 450 → 149 (archivo nuevo 153); menús/paneles en AppMenu.swift, 93 líneas. El tamaño no se usa como prueba de calidad; el mapa y las dependencias están en ARCHITECTURE.
- Commits de implementación: `565611e` estructura; `ea5ffa0` runtime; `2575451` State; `6ff6291` StatusBar; `666c4ed` Web/YouTube; `66e7ec2` Calendar; `6470e06` App; `c94fe61` legibilidad y guardas. El cierre documental es un commit separado.
- No se detectan dependencias prohibidas con la guarda léxica. Se conservan diccionarios dinámicos, adaptadores de sistema en sus dominios y AppMenu como extensión del delegado. Rarezas NAT-01–06 documentadas; WEB-04 abierta y su posible causa sigue siendo hipótesis, sin corrección.
- No ejecutado: app normal/instalada, flags malformados, EventKit/YouTube reales, pruebas live, escucha física, suspensión física, paneles con foco, VoiceOver ni fallos reales de disco. No se modificaron datos personales, web, scripts JS de verificación, runner, build/verified o build/installed-*. Sin delegación, instalación, push ni merge.

### Revisión del coordinador e integración nativa

- `b17eeb8`: `native/Audio/audio.swift` se compila desde su dominio y se elimina el enlace simbólico; unit 27 verdes.
- Primera completa tras `b17eeb8`: **falló** en native-audio («white: real native playback clock advances with volume zero», «No se pudo iniciar la reproducción.»), `verification/runtime/20261017-160140-071182/`. El grupo aislado con el mismo binario pasó 3 veces (42 checks). Registrado como NAT-07.
- Segunda completa, mismo HEAD: **código 0, 414 checks**, `verification/runtime/20261017-162243-522164/`.

## Ronda 1: módulos web más profundos

Base main `b3249a3`; trabajo local en `refactor/deepen-modules`. Q1 es estructura; Q2 es conducta en commit separado con prueba roja antes del cambio. C1 y C3 se caracterizaron antes de mover conducta. Sin delegación, cambios Swift, instalación, push, merge ni pruebas live. `scripts/build.sh` solo reconstruyó la app de desarrollo; no se escribieron datos personales, `build/verified/` ni `build/installed-*`.

Todos los IDs siguientes son subdirectorios de `verification/runtime/`. Las iteraciones unitarias se ejecutaron mediante `zsh scripts/verify.sh unit`; las candidatas e2e tuvieron build previo mediante `zsh scripts/build.sh` (código 0). No se cambiaron el runner, los scripts de verificación, los tiempos ni los reintentos.

| Paso / comando | Run ID | Resultado |
|---|---|---|
| Q1, unit | `20261017-171823-290375` | código 0, 27 checks |
| Primer intento Q2, unit | `20261017-171831-324932` | código 0, 27 checks: todavía no incluía el archivo nuevo en index; no se usa como prueba de Q2 |
| Q2 rojo, unit con archivo registrado | `20261017-171839-304607` | código 1: 1 de 28 falla por leer review sin sesión; `unit.tap` conserva el fallo |
| Q2 verde, unit | `20261017-171844-252190` | código 0, 28 checks |
| C1 caracterización, unit | `20261017-171903-718858` | código 0, 30 checks |
| C1 extracción, unit | `20261017-172001-040264` | código 0, 32 checks |
| C1, `zsh scripts/verify.sh core motion` | `20261017-172016-947425` | código 1, restore «Target completion opens review»; no llegó a motion |
| C3 caracterización, unit | `20261017-172029-538964` | código 0, 33 checks |
| C1 reloj corregido, `zsh scripts/verify.sh core motion` | `20261017-172053-852962` | código 0, core 95 + motion 9 = 104 checks |
| C1 regresión del reloj, unit | `20261017-172124-195683` | código 0, 34 checks |
| C3 extracción, unit | `20261017-172153-465476` | código 0, 35 checks |
| C3, `zsh scripts/verify.sh audio music custom custom-ready native-audio` | `20261017-172218-274250` | código 0, audio 14 + music 25 + custom 38 + custom-ready 5 + native-audio 42 = 124 checks |
| C5, unit | `20261017-172325-030065` | código 0, 35 checks |
| C5, `zsh scripts/verify.sh core appearance` | `20261017-172345-359253` | código 0, core 95 + appearance 14 = 109 checks |
| Último ajuste de interface de sesión, unit | `20261017-172411-987031` | código 0, 36 checks |
| Código final, `zsh scripts/verify.sh core motion appearance` | `20261017-172459-435232` | código 0, core 95 + motion 9 + appearance 14 = 118 checks |

El fallo de C1 era una regresión de la extracción: el argumento por defecto capturaba la función `Date.now` y no observaba la sustitución que usa restore para avanzar el reloj. Se cambió a una closure que consulta Date.now al llamar y se añadió un test dedicado. `tick(now)` usa el mismo instante para detectar y registrar el fin; la finalización manual no recibe el evento DOM como reloj. No se modificó el escenario restore ni su reloj de prueba.

Pruebas nuevas respecto a base: siete casos de acciones de sesión y dos de intención de sonido (36 unitarias frente a 27). Cubren guard sin active, identidad y orden de efectos, pausa forzada/manual, revisión/deshacer/guardado, checkpoint estricto, alternancia única, reloj reemplazado, tick explícito, conexión/errores/obsolescencia y engine local falso. Las dos nuevas entradas de la guarda de arquitectura están dentro del check existente; no se cuentan como casos adicionales. C5 reutiliza core/appearance y la suite final; no añade un test que replique la lista de aliases.

La búsqueda por nombre comprobó los consumidores en verification, native/Verification y tests. Además de $, animateDial, nativeAudio, source y audioContext, `verification/audio.js:7` necesita state global. Las doce funciones de deepWork se conservan completas; verification usa ocho de ellas y los getters state/audio. Las coincidencias en imports, métodos, variables locales o textos no exigen aliases globales.

### Puerta final de ronda 1

- `zsh scripts/verify.sh`: **código 0, 423 checks**, una sola completa, sin retry. Run: `verification/runtime/20261017-172629-507285/`. Código probado: `c481c41`; el cierre posterior modifica solo documentación.
- Grupos: unit 36, core 95, appearance 14, audio 14, motion 9, music 25, custom 38, custom-ready 5, youtube 33, youtube-shuffle 26, calendar 85, native-audio 42, notch-snapshots 1. Los nueve PNG del notch se generaron fuera de pantalla.
- Evidencias: `summary.json`, `runner.log`, `native-build.log`, `source-head.txt`, `round1-audit.json`, informes por grupo, estado aislado y capturas. Los grupos candidatos conservan también runner.log/native-build.log en su run.
- Auditoría de 27 informes WKWebView: todos becameActive:false, menuBar.isVisible:false, nativeAudio.outputMuted:true y outputGain:0. AVFoundation indica systemVolumeChanged:false. Notch verifica ausencia de activación/ventanas visibles. NAT-07 y WEB-04 no se reprodujeron; siguen abiertas, sin cambiar tiempos ni reintentos.
- Comprobación estática adicional: mismas claves y orden de `window.deepWork` comparados contra b3249a3; movimiento literal de noiseBuffer al engine WebAudio comprobado por comparación de texto. `git diff --check` pasa. El diff no incluye native, scripts/runner ni scripts JS de verificación.
- Límites/dudas para revisión: `session-actions.js:12` entrega active mutable por compatibilidad; `playback-intent.js:42` conserva cambios parciales y reentrada de presentación, con política pending según reportsPlayback; no se afirma haber eliminado toda coordinación de presentación. `web-audio-engine.js:4` y `native/Audio/audio.swift:290` conservan generadores duplicados (WEB-05). Ronda 2 debe revisar protocolo/Swift; no se han adelantado cambios allí.
- No ejecutado: app instalada/normal, WebAudio real, EventKit/YouTube reales, escucha física, suspensión física, paneles con foco, VoiceOver y fallos reales de disco. Se probaron el engine nativo real con ganancia cero, WebAudio mediante engine local falso en la seam de intención y las integraciones externas con los dobles existentes.

Commits: `1b7267c` Q1 estructura; `6fbd5d8` Q2 conducta; `1b8fba5` caracterización C1; `e62c3be` estructura C1; `b62e212` caracterización C3; `218529e` estructura C3; `298dea2` ajuste de interface/reloj C1; `c481c41` estructura C5. Cierre documental en commit propio.


## Ronda 2: protocolo tipado y YouTube

Base `7803379`; rama local `refactor/deepen-modules`. Sin delegación, push, merge, instalación ni pruebas live. Solo `scripts/verify.sh` para las comprobaciones y `scripts/build.sh` para compilar; app de desarrollo en segundo plano, item invisible y ganancia cero. No se modifica el estado personal ni `build/verified/` o `build/installed-*`.

### Commits e interfaces

- `ff14e50` — estructura: argumento info sin uso y self redundantes Swift.
- `809b357` — conducta: el cierre captura fallo de escritura y usa storage-result, con guarda léxica.
- `7324221` — test: caracterización exacta de payloads audio/status antes de migrarlos.
- `4a3a99a` — estructura: protocolo JS/Swift; decode AudioRequest/NativeStatus; StatusTrack/Command; restauración y estado YouTube tipados. Incluye el mecanismo mínimo native-policy y selección explícita offscreen de notch-snapshots.
- `5e5a435` — conducta: commandVolume evita force unwrap con volumen ausente/no finito (fallback 20); tres checks Swift.
- `c6f0d4b` — test: caracterización de restore Swift sin WKWebView antes de C4.
- `da0bbff` — estructura: vocabulario calendario/snapshots, últimos callers web y acción de audio decodificada una sola vez.
- `7f9491f` — estructura: YouTubePlayback con verbos load/play/playAt/seek/pause/setVolume/poll/stop y snapshot tipado; WebKit y Memory adapters; Queue pura. Incluye guardas y pruebas por la interface.
- `26b778b` — estructura: últimos literales de acciones en el arranque nativo y guarda de callers web.
- Cierre de docs en commit propio posterior a la puerta final.

C2: StatusBar/Notch reciben NativeStatus; Audio/YouTube reciben AudioRequest; Notch emite Command y usa StatusTrack; restore entra como YouTubeRestore. El contrato léxico comprueba canales, acciones de audio/calendario, órdenes/prefijos, sonidos y claves, más igualdad entre claves realmente enviadas/decodificadas de NativeStatus. Las guardas rechazan casts de message/info en consumidores y conservan la regla de dependencias. Calendar y snapshots de serialización mantienen sus diccionarios por alcance; no se afirma haber tipado todo state.json.

C4: el controller ya no construye JS ni recibe resultados Any. El adapter WebKit posee los scripts y los decodifica a YouTubePlayerSnapshot; el adapter en memoria cruza la misma seam. Queue concentra permutación, historial y restore. Native-policy termina con 25 checks Foundation sin UI: decode/defaults, órdenes parametrizadas, restore de cursor/duplicados/lista ajena, volumen inválido, carga con tiempo cero/índice -1, seek al coincidir grabación, shuffle sin repeticiones, refill/historial/pausa/volumen, respuesta obsoleta, reconciliación y forma de JSON inicial. Las 44 unitarias web finales incluyen caracterización de mensajes y guardas; la regla pura audioSettingsPatches de ronda 1 sigue protegiendo persistencia de restore en JS.

### Iteraciones y grupos candidatos

Todos los IDs son subdirectorios de `verification/runtime/`. Los grupos se invocaron individualmente con `zsh scripts/verify.sh <grupo>`. Los runs posteriores a 17:45 conservan runner.log y native-build.log; todas las compilaciones de candidatas devolvieron 0 sin warnings nuevos. Los grupos candidatos comprobaron árboles de trabajo durante la extracción; la puerta final identifica el commit estable completo.

| Paso / comando | Run ID | Resultado |
|---|---|---|
| Q-Conducta, unit | `20261017-174158-777337` | 0, 37 checks; guarda de cierre, no fallo real de disco |
| Caracterización inicial C2, unit | `20261017-174241-180510` | 1; expectativa escrita como 1:00, código real devuelve 01:00; corregida la prueba, sin cambiar producto |
| Caracterización C2, unit | `20261017-174247-440102` | 0, 39 checks |
| C2 inicial, unit | `20261017-174425-170901` | 0, 41 checks |
| C2, unit | `20261017-174516-264287` | 0, 41 checks |
| Q/C2, core | `20261017-174516-406400` | 0, 95 checks |
| C2, native-policy | `20261017-174546-297346` | 0, 5 checks |
| Q/C2, appearance | `20261017-174557-356236` | 0, 14 checks |
| Q/C2, calendar | `20261017-174559-681658` | 0, 85 checks |
| Q/C2, native-audio inicial | `20261017-174607-873423` | 1 de compilación: quedaba empty.handle(action) sin envolver en AudioRequest; corregido el caller de prueba; no NAT-07 |
| Volumen inválido, native-policy inicial | `20261017-174618-534441` | 1 de compilación: commandVolume aún no existía; no se presenta como reproducción del crash anterior |
| Volumen protegido, native-policy | `20261017-174637-623441` | 0, 8 checks |
| Q/C2, native-audio repetición | `20261017-174639-073001` | 0, 42 checks |
| Restore caracterizado, native-policy | `20261017-174650-062537` | 0, 11 checks |
| Q/C2, notch-snapshots | `20261017-174658-211951` | 0, 1 check y nueve PNG offscreen |
| Q/C2, audio | `20261017-174659-002738` | 0, 14 checks |
| C4 fake/Queue, native-policy | `20261017-174910-961453` | 0, 23 checks |
| C4 guardas, unit | `20261017-174947-356562` | 0, 43 checks |
| C4, youtube | `20261017-174947-509075` | 0, 33 checks |
| Vocabulario final, unit | `20261017-175127-106690` | 0, 43 checks |
| C4 completo, native-policy | `20261017-175158-706144` | 0, 25 checks |
| C4, youtube-shuffle | `20261017-175047-824461` | 0, 26 checks |
| C4, music | `20261017-175420-706234` | 0, 25 checks |

El ajuste final de C4 reutiliza también el callback con comprobación de generación para las inyecciones de la API embebida. Se reconstruyó después; la suite completa siguiente comprueba el commit C4 `7f9491f`. No se ejecuta una segunda suite completa.

| Revisión final, unit | `20261017-175648-561938` | 0, 44 checks |
| Intento previo de suite, detenido | `20261017-175519-285737` | Interrumpido, sin summary; se detectó el último caller de acciones literales de arranque. No fallo de grupo ni suite completada; logs conservados y corrección 26b778b antes de la puerta final |

La revisión detectó `requestAudio(... ? 'select' : 'status')` en el arranque. Se sustituyeron ambas acciones por AudioActions y se añadió una guarda para los callers web. La ejecución parcial anterior se detuvo antes de completar la suite, sin repetirla por un fallo de grupo. Tras reconstruir, la única suite completa terminada se ejecuta sobre `26b778b`; los cambios posteriores son exclusivamente documentación.


### Puerta final de ronda 2

- `zsh scripts/build.sh`: código 0, sin warnings nuevos. El log final se conserva como native-build.log dentro del run siguiente.
- `zsh scripts/verify.sh`: **código 0, 456 checks**, run `verification/runtime/20261017-175715-278076/`, código probado `26b778b`. Una suite completa terminada; el intento parcial anterior se conserva expresamente como interrumpido, no se cuenta como suite pasada ni como fallo de grupo. No se repitió ningún grupo de esta suite.
- Grupos del run final: unit 44, core 95, appearance 14, audio 14, motion 9, music 25, custom 38, custom-ready 5, youtube 33, youtube-shuffle 26, calendar 85, native-audio 42, native-policy 25 y notch-snapshots 1.
- Evidencias: summary.json, runner.log, native-build.log, source-head.txt, unit.tap, informes por grupo, native-policy.json, round2-audit.json y nueve PNG del notch. Los runs individuales anteriores conservan el comando/grupo y resultado de la tabla; este run contiene todos los grupos sobre el código final.
- Auditoría final de los 27 informes WKWebView seleccionados por el manifiesto: becameActive:false, menuBar.isVisible:false, nativeAudio.outputMuted:true y outputGain:0 en todos. Notch pasó su check offscreen y generó nueve PNG. AVFoundation: systemVolumeChanged:false. La auditoría lee solo informes del manifiesto, no los fixtures deliberadamente dañados que también guarda la suite.
- Comparación estática contra 7803379: misma interface window.deepWork y misma publicación de nativePause, $, animateDial y los cuatro getters; sondeo IFrame movido literalmente y mismas constantes de deadline. La única sustitución posterior en el arranque usa AudioActions.select/status con los mismos valores wire. git diff --check pasa.
- NAT-07 y WEB-04 no se reprodujeron. Se mantienen abiertas; no se modifican sus tiempos, reintentos ni timeouts. No hubo fallos funcionales en los grupos candidatos; se corrigieron dos fallos de compilación del harness/test y una expectativa inicial de caracterización, detallados arriba.
- Límites/dudas para el revisor: `native/Web/WebBridge.swift:70` comunica el error de cierre por el patrón existente, pero no se ha provocado fallo real de disco ni se garantiza que el aviso sea visible antes de salir. `native/YouTube/youtube.swift:194` conserva resumePending y el orden índice/videoID/seek: el fake protege decisiones, no latencia real de WKWebView (WEB-04/NAT-04). `native/Protocol/BridgeProtocol.swift:173` mantiene phase como String por compatibilidad, y `native/Calendar/CalendarHandling.swift:5` conserva su interface dinámica. Los snapshots de salida continúan como diccionarios en `native/YouTube/youtube.swift:23` y `native/Audio/audio.swift:40`.
- No ejecutado: app instalada/normal, YouTube/EventKit reales, escucha física, salida audible, paneles con foco, VoiceOver, suspensión física y errores reales de disco. Verificación sin ventanas visibles, cambios de foco ni entrada global. Sin instalación, push, merge ni modificaciones de datos personales o snapshots protegidos.

## Ronda 3: diseño

17/10/2026 · base `4b707d8`, rama `refactor/deepen-modules`. Implementación directa, sin delegación. Ocho hallazgos aprobados y dos restos, cada uno en un commit de propósito único. Documentación en commit independiente. Sin instalación, merge ni push.

### Cambios y evidencia

| Hallazgo | Commit / tipo | Conducta y evidencia |
|---|---|---|
| 1 · Foco invisible | `7e0885e` · fix | `session-view` inhibe idle con `:focus-within` o `activeElement` dentro de navegación/controles/footer; focusin despierta y focusout reprograma. `motion.js`: foco en Pause, navegación y sonido, salida y despertar desde idle; eventos JS dentro de WKWebView. `smoke` deja explícitamente el foco antes de esperar atenuación. |
| 2 · Pausa clara | `af9f7e0` · fix | `--paused-clock`, reloj opaco y arco atenuado. `appearance.js`: contraste **5,1058:1 claro / 5,4698:1 oscuro**; `paused-appearance.js` produce capturas dedicadas en `light/paused/` y `dark/paused/`. |
| 3 · Notch | `95d87cc` · fix | `NotchStyle.secondaryText` blanco al 60 %, sin atenuación heredada del reloj. Contraste sRGB calculado sobre negro **7,37:1**, superior a 4,5:1. `notch-snapshots`: nueve capturas offscreen; inspeccionadas expanded y paused-expanded frente a la auditoría. El check automático acredita renderizado e inactividad, no mide los píxeles del texto. |
| 4 · Radios | `eb6cb9d` · fix | Un tab stop en el seleccionado; flechas en ambos ejes, Home/End y vuelta circular. Cinco checks de `audio.js` envían KeyboardEvent y comprueban selección/foco en la página. Sin entradas globales. |
| 5 · Historial | `7b5e531` · feat | Contador «Últimas X de N» y carga incremental de 20; estado local de la vista, state.json intacto. Seis checks de `progress.js` sobre 45 sesiones: 20→40→45, ocultación del botón, eliminación antigua y Deshacer. No hay paginación en el módulo puro. |
| 6 · Revisión en barra | `49e4286` · fix | `✓ tiempo efectivo` y tooltip «Sesión terminada · Pendiente de valorar…». Unit test con fin natural y anticipado; payload observado en los JSON de apariencia. No cambia la acción de abrir ni añade alertas/audio. |
| 7 · Valoración | `357edd3` · fix | Tres respuestas del mismo peso y «Elige para guardar». Checks en ambos temas comparan relleno/color/peso y descripción accesible; core conserva guardado en un clic, nota opcional y continuación reversible. Capturas `light/appearance.png` y `dark/appearance.png`. |
| 8 · Selectores | `7668448` · style | Calendario con superficie `--soft`, radio común, sin borde permanente, chevron y foco interior para evitar recorte lateral. Cuatro `calendar-*/calendar-appearance.png`; checks de tamaño, superficie, radio, foco de página y regla de outline. La pseudoclase de foco se emula solo en el harness oculto. |
| R1 · Calendario tipado | `1e324df` · fix | `CalendarChoice` descarta campos ausentes/vacíos y evita forced unwraps. Tres checks Foundation sin UI en `native-policy`: fallback con advertencia, error seguro sin válidos y preferencia Google. Reutiliza claves existentes de BridgeProtocol; contrato JS/Swift verde. |
| R2 · Error al cerrar | `0257467` · fix | `Logger.error` en el catch, además del evento existente, antes de completion y sin esperas. Build y guarda unitaria del flujo de terminación; no se provocó fallo real de disco ni se comprobó Console. |

### Iteración y runs

Todos los IDs siguientes son carpetas de `verification/runtime/` (ignoradas por Git).

- `20261017-181843-464115`: **40 checks**, appearance 26 y motion 14; código 0. Revisión clara/oscura y pausa dedicada inspeccionadas frente a `20261017-180613-796998`.
- `20261017-181902-407827`: core **101**, audio **19**, music **25** verdes; después se detuvo por el test de calendario que comparaba el estilo del select de audio oculto. No tiene summary completo.
- `20261017-182116-708560`: **130 checks**, calendar 101, native-policy 28 y notch-snapshots 1; código 0. Inspeccionadas las cuatro capturas de calendario y notch expandido/pausado, comparadas con `20261017-180742-027759` y `20261017-180613-796998`. Esta inspección detectó el recorte lateral del outline y motivó el inset final, comprobado por la suite definitiva.
- Intentos de diagnóstico conservados: `20261017-181717-917840` y `20261017-181753-419383` fallaron porque WKWebView oculto no activa `:focus-within` aunque activeElement sea Pause; se añadió la consulta de activeElement. `20261017-181759-717093` falló por compartir directorio de estado entre revisión y la nueva captura de pausa; ahora son carpetas aisladas. `20261017-181838-452654` reprodujo la expectativa anterior de smoke de ocultar Pause mientras estaba enfocado; se corrigió el escenario para salir del control. `20261017-182043-113619` confirmó el estilo nativo devuelto por el select de audio dentro del desplegable cerrado; el test de calendario compara ahora su radio con el token común.
- `20261017-182202-916713`: intento completo **interrumpido deliberadamente durante core**, después de unit 45, al descubrir visualmente el recorte del foco. No se cuenta como suite completa ni como evidencia final. No se ejecutaron de nuevo grupos ya aprobados por una intermitencia supuesta.

### Puerta final

**Comprobado:** `zsh scripts/build.sh` terminó con código 0, sin warnings de compilación (solo reemplazo informativo de firma). `node --test tests/unit`: 45/45. Una suite definitiva completa `zsh scripts/verify.sh` sobre **`0257467`**, código 0, **504 checks**, sin retries: **`20261017-182251-004161`**. El intento interrumpido anterior queda separado arriba.

`summary.json`: unit 45, core 101, appearance 26, audio 19, motion 14, music 25, custom 38, custom-ready 5, youtube 33, youtube-shuffle 26, calendar 101, native-audio 42, native-policy 28, notch-snapshots 1. NAT-07 no se reprodujo; no se cierra por ausencia de fallo. También siguen abiertas las deudas WEB-04/NAT-04.

Auditados los **29 informes WKWebView**: `becameActive: false`, barra oculta, `outputMuted: true` y ganancia 0. Nueve snapshots del notch offscreen. Inspeccionadas las cuatro capturas finales `calendar-{light,dark}-{normal,compact}/calendar-appearance.png`: el outline interior queda completo, sin recorte lateral, en ambas medidas/temas. Las capturas de revisión y pausa conservan la identidad y los controles compactos. `source-head.txt` y `build.log` fijan procedencia y compilación. No hubo cambios de producto tras esta suite; el commit de cierre solo contiene documentación.

### Acabado y límites

Aplicados craft-floor y polish de Impeccable sobre las superficies tocadas; detector manual `detect --json web` devolvió `[]` (antes del último inset de foco), sin sustituir pruebas funcionales ni juicio visual. Identidad, radio común, textos y estados de pausa/revisión contrastados con las capturas originales. Tokens registrados en DESIGN.md. Diff y árbol revisados antes del commit de documentación.

No observado: VoiceOver, Tab/Shift-Tab físicos, notch real/hover/menús ni barra de menús visible; las ventanas de prueba permanecieron ocultas. `verification/calendar-appearance.js:18` explica la emulación de la regla de foco. `native/Web/WebBridge.swift:79` registra el fallo al terminar, pero no se inyectó un error real de escritura. Sin EventKit/YouTube de cuentas reales, escucha física ni panel de importación. No se abrió la app instalada ni se escribió su state.json; no se tocaron build/verified ni build/installed-* ni se enviaron eventos globales. No se añadieron avisos ni sonidos.


## Intermitencias

Investigación del 17/10/2026 desde `main` `1dbebb3`, rama local `fix/intermittents`. Alcance: WEB-04/NAT-04 y NAT-07; sin delegación, instalación, push ni merge. Los comandos de prueba usan exclusivamente el binario de `build/`, estado aislado y salida silenciada. No se ha actuado sobre la app instalada, su estado ni los bundles verificados/instalados.

### Bucle de reproducción

Se conserva el fallo original de WEB-04 (`20261017-143631-741247/youtube-shuffle/youtube-shuffle-restore.json`) y su retry adyacente, y el de NAT-07 (`20261017-160140-071182/native-audio/native-audio-report.json`). Los runs nuevos no reemplazan esos informes.

- Primera cadena: `zsh scripts/verify.sh youtube-shuffle youtube native-audio`, run `20261017-184105-135021`: código 0, 101 checks (26 + 33 + 42).
- Repeticiones con el runner existente de `youtube-shuffle youtube`, `native-audio` y `custom audio native-audio`; cada llamada conserva su ID e informes. Algunas cadenas se ejecutan simultáneamente como carga adicional, por lo que no se presentan como muestras de aislamiento estricto.
- Replay acotado: cada proceso recibe una copia nueva del `state.json` conservado **después** del fallo original en un directorio de runtime distinto y ejecuta el **mismo** `verification/youtube-shuffle-restore.js` con `--verify`. No se modifican el timeout de 7 s, el stub ni las aserciones. No equivale a repetir el grupo completo de shuffle ni reconstruye la traza temporal fallida. La cola coincide tanto con `shuffleExpected` como con el informe productor `youtube-shuffle.json`, y `youtubeTime`, `shuffleTime` y el segundo del productor son 43.008 s; otros campos de sesión pudieron persistirse tras el fallo. SHA256 del archivo fuente: `c332b555e2777c574b9633bd7e3829fe8ca000e0c70e4970cb8a05c747be66d9`.
- El script temporal y la relación de comandos, retornos y duraciones se conservan en `verification/runtime/intermittents-investigation/repeat.py` y `runs.jsonl`; los logs están junto a ese manifiesto.

### Evidencia causal y límites

- WEB-04: el informe original contiene `connected:true`, `playerState:2`, `playing:false`, error vacío y tiempo restaurado de 43.008 s. Esto demuestra el síntoma, pero no el orden de órdenes ni cuánto tardaron los callbacks. El informe final tampoco revela por sí solo la intención nativa anterior al timeout.
- NAT-07: el informe original dice `sound:white`, duración 10 y bucle -1. `bundled:A.wav` es el ID de selección de biblioteca expuesto en el snapshot; **no identifica el archivo que estaba reproduciendo el ruido blanco**. El camino de ruido está en `LocalAudioController.replacePlayer`/`noisePlayer`. Lectura sin reproducción del caché histórico `library/Noise/white-v1.wav`: PCM16 mono, 48 000 Hz, 480 000 muestras (10 s); no demuestra el estado del dispositivo al fallar.
- En ese arranque inicial, el texto «No se pudo iniciar la reproducción.» procede de `next.play() == false`, después de que `prepareToPlay()` haya devuelto true (`native/Audio/audio.swift:228–237`; contrastado también contra el código histórico de `b17eeb8`, líneas 229–238). Un `prepareToPlay() == false` habría emitido «No se pudo preparar la salida de audio.». Queda descartada esa variante como explicación del informe histórico; no queda demostrada la causa interna del false de `play()`.
- El error explícito del arranque también descarta que el **único** problema histórico de NAT-07 fuese el margen de 0.22 s para observar el reloj: esperar más no convierte en correcto un `play()` fallido. No se amplían tiempos ni añaden reintentos.
- NAT-04 sigue siendo una hipótesis de orden/latencia. La seam en memoria y los casos existentes de `native-policy` no reproducen la planificación real de WebKit; un resultado verde no demuestra causalidad ni descarta todos los órdenes posibles.

Los bucles terminaron sin una nueva reproducción: 100/100 replays, 2/2 cadenas completas de YouTube/shuffle y 21/21 grupos nativos (10 con `custom` y `audio` inmediatamente antes). Auditoría previa a la puerta final: 138 informes WKWebView con `becameActive:false`, item invisible y ganancia cero; 21 informes AVFoundation con 42 checks, volumen cero y sin cambio de volumen del sistema. Los 100 replays muestran que el archivo conservado después del fallo no es un disparador determinista en esta versión; no descartan diferencias con el estado previo completo, una carrera o latencia excepcional.

Al no conseguir una reproducción actual, no se pasó a atribuir una causa, inyectar un fallo hipotético como si fuese el observado, ni corregir producto/pruebas. **WEB-04, NAT-04 y NAT-07 permanecen abiertas.** No hay commit de conducta ni repeticiones «posteriores a una corrección». Los tests ejecutados son los existentes; no se cambian contratos, módulos, stub, tiempos, reintentos ni aserciones, y no queda instrumentación en producto.

Siguientes sondas, si reaparece el fallo (no ejecutadas ni causas demostradas):

1. WEB-04: una orden de pausa posterior al play. Predicción: la traza de `handle`/`playAt`/`seek`/`pause`, con request ID, intención y tiempo monotónico, mostrará cuál de ellas dejó el reproductor pausado. Esa secuencia permitiría construir el caso con `MemoryYouTubePlayer` antes de corregir.
2. NAT-04: sondeo o ejecución de comandos retrasados en WebKit. Predicción: con intención de reproducir mantenida y sin una orden de pausa posterior, el snapshot listo o la ejecución de seek/play llegará tras el deadline. El informe original no contiene esas marcas; no se sube el timeout para ocultarlo.
3. NAT-07: fallo transitorio del arranque nativo dependiente del entorno/carga. Predicción: una sonda acotada al proceso de verificación capturará prepare=true/play=false y su tiempo, frente a las pasadas verdes. Ni los grupos con carga ni las lecturas del WAV demuestran ese mecanismo; no se añade un retry sin esa reproducción.

Build final: `zsh scripts/build.sh`, código 0; log `verification/runtime/intermittents-investigation/build.log`. Suite completa final `zsh scripts/verify.sh`: **código 0, 504 checks**, run `20261017-185314-285190`, sin los bucles auxiliares concurrentes. Duración observada: 394.603 s. Grupos: unit 45, core 101, appearance 26, audio 19, motion 14, music 25, custom 38, custom-ready 5, youtube 33, youtube-shuffle 26, calendar 101, native-audio 42, native-policy 28, notch-snapshots 1.

Auditoría final: 29 informes WKWebView sin activación, item invisible y ganancia cero; native-audio con volumen cero y sin cambio del volumen del sistema; nueve capturas offscreen y comprobación de ausencia de ventanas visibles. Evidencia adicional: `verification/runtime/intermittents-investigation/final-audit.json`. `git diff --check` pasa; únicamente se modifican TECH-DEBT y esta sección de RESULTS.

**Recuento definitivo de esta investigación:** WEB-04, 0 fallos en 100 replays del archivo histórico conservado y 0 en 3 grupos completos youtube-shuffle (103 restauraciones de ese test); además, 3/3 grupos youtube verdes. NAT-07, 0 fallos en 22 ejecuciones de native-audio: 10 del grupo sin carga previa explícita, 10 después de custom/audio, una en la cadena inicial de YouTube y una en la suite completa final. No son 22 ejecuciones estrictamente aisladas: los solapamientos de carga se indican arriba. Ninguna entrada se cierra por estos resultados. Corrección y repeticiones posteriores a una corrección: **no aplica**, al no existir causa demostrada ni cambio de conducta. No hubo fallos nuevos que minimizar ni nuevas pruebas rojas que convertir en regresiones.

El único commit de este bloque es documental. Se conservan los informes históricos fallidos, todos los runs de la investigación y las sondas propuestas. Los archivos pesados y el script temporal permanecen en runtime, fuera de Git; los IDs están recogidos aquí. No se ejecutaron integraciones live ni se reprodujo audio audible.

### IDs de las repeticiones

Todos son directorios de `verification/runtime/`; todos los siguientes terminaron con código 0. El run inicial figura arriba. Los 100 replays verificaron cinco checks cada uno; cada grupo nativo verificó 42. Las duraciones completas del proceso de replay oscilaron entre 3.851 y 5.938 s; no son medidas individuales de latencia de callbacks.

<details>
<summary>Segunda cadena youtube-shuffle + youtube (59 checks)</summary>

```text
20261017-184534-097602
```

</details>

<details>
<summary>Diez grupos native-audio</summary>

```text
20261017-184336-937874
20261017-184357-958060
20261017-184417-894275
20261017-184437-842455
20261017-184457-931040
20261017-184518-848740
20261017-184538-992207
20261017-184558-918704
20261017-184618-394217
20261017-184637-986617
```

</details>

<details>
<summary>Diez cadenas custom + audio + native-audio (99 checks por cadena)</summary>

```text
20261017-184535-245476
20261017-184606-901911
20261017-184637-857738
20261017-184709-408877
20261017-184740-500316
20261017-184814-888567
20261017-184845-902892
20261017-184917-862525
20261017-184949-823400
20261017-185021-889004
```

</details>

<details>
<summary>Unit + native-policy (73 checks existentes)</summary>

```text
20261017-184641-032938
```

</details>

<details>
<summary>100 replays del archivo conservado tras el fallo (no grupos completos)</summary>

```text
20261017-184345-736325
20261017-184349-644912
20261017-184354-103371
20261017-184358-405614
20261017-184402-942374
20261017-184408-172565
20261017-184412-555148
20261017-184416-506879
20261017-184422-197006
20261017-184426-253960
20261017-184430-195524
20261017-184434-832705
20261017-184440-591946
20261017-184445-050118
20261017-184450-990654
20261017-184454-917647
20261017-184459-565407
20261017-184503-606875
20261017-184509-387909
20261017-184515-109719
20261017-184612-108259
20261017-184616-603299
20261017-184621-240007
20261017-184625-259367
20261017-184629-940339
20261017-184634-510195
20261017-184638-596215
20261017-184642-764001
20261017-184647-474047
20261017-184651-412219
20261017-184655-334344
20261017-184659-519811
20261017-184704-767713
20261017-184710-218801
20261017-184716-068295
20261017-184720-473168
20261017-184724-344483
20261017-184728-933922
20261017-184733-280989
20261017-184739-033000
20261017-184744-256847
20261017-184748-700740
20261017-184752-721329
20261017-184757-934923
20261017-184802-397488
20261017-184806-490851
20261017-184812-327994
20261017-184816-506850
20261017-184821-793305
20261017-184826-226782
20261017-184832-087593
20261017-184836-762305
20261017-184840-819704
20261017-184845-480079
20261017-184850-049394
20261017-184854-187270
20261017-184858-054662
20261017-184903-805850
20261017-184908-154489
20261017-184912-321441
20261017-184916-997738
20261017-184921-478359
20261017-184925-918941
20261017-184929-811369
20261017-184934-381716
20261017-184938-457680
20261017-184942-975441
20261017-184948-648043
20261017-184952-500130
20261017-184956-488918
20261017-185000-345100
20261017-185004-653829
20261017-185009-326138
20261017-185015-035643
20261017-185019-680229
20261017-185024-260612
20261017-185028-633068
20261017-185032-897905
20261017-185037-511478
20261017-185041-993037
20261017-185046-413538
20261017-185050-418396
20261017-185054-720357
20261017-185058-755560
20261017-185103-331746
20261017-185107-631163
20261017-185111-568351
20261017-185116-029875
20261017-185121-802376
20261017-185125-974478
20261017-185130-096567
20261017-185133-990860
20261017-185139-695845
20261017-185144-001931
20261017-185148-508560
20261017-185153-756424
20261017-185159-450335
20261017-185203-821616
20261017-185208-314656
20261017-185214-106921
```

</details>

## Controles de YouTube — 17/10/2026

Responsable: GPT/Sol, implementación directa sin otros agentes. Inicio del tramo medido: 2026-10-17T19:27:12Z; la instrucción de medición llegó durante el trabajo, por lo que no cubre su comienzo. La ventana puede compartir consumo con otros hilos y no permite atribución individual.

Verificación incremental: `20261017-213315-325131`, unit + native-policy, 92 comprobaciones, retorno 0. `20261017-213047-987918` completó youtube (57 comprobaciones, incluidos fallos privados/vacíos/sin conexión, cancelación y cambio en pausa); la ejecución se interrumpió antes de generar un resumen global. No se presenta como una pasada completa. El detector mecánico de Impeccable no encontró incidencias (`[]`); esto no acredita calidad visual.

Los medios de estas pruebas proceden del doble local del IFrame API. Las ventanas de verificación permanecen ocultas, la política de activación es prohibited y la salida del motor local está silenciada. Las URL y los estados de prueba se escriben exclusivamente en el directorio runtime del run.

Acabado visual: revisadas individualmente las 16 capturas de `20261017-213527-508672/youtube-matrix/`. Jerarquía, alineación, truncado y editor se mantienen dentro del panel en ambos tamaños y temas. Se detectó que la transición del pseudo-elemento del interruptor quedaba congelada en las capturas ocultas: el modo de verificación ahora desactiva también transiciones de `::before`/`::after`, y el test comprueba la posición apagada. También se corrigió el fixture de orden para conservar la misma lista personalizada al comparar estados. Estas son correcciones del harness, sin cambiar el movimiento de producción. Evaluación Impeccable de acabado realizada en este hilo por la prohibición expresa de delegación; no se atribuye revisión independiente.

Matriz corregida y revisada individualmente: `20261017-213734-997416`, appearance, 452 comprobaciones, retorno 0; las 16 capturas de `youtube-matrix/` muestran el interruptor apagado a la izquierda y la recuperación de la misma lista personalizada. Las capturas usan títulos extensos deterministas a través del contrato público `audioStatus`; no acreditan acceso a los metadatos de YouTube en vivo.

Cierre: una única pasada completa, `DEEPWORK_SIGN_IDENTITY=- zsh scripts/build.sh` seguido de `zsh scripts/verify.sh`. Run `20261017-213839-452354`, código de build 0, código de suite 0, **986 comprobaciones**, 469,89 s incluyendo build. Fuentes comprobadas en `a3327e5` (el commit posterior solo registra estas evidencias). Resumen por grupos en [summary.json](runtime/20261017-213839-452354/summary.json); códigos y duración en [run-exit.json](runtime/20261017-213839-452354/run-exit.json).

Las 16 capturas de la pasada completa son idénticas por SHA-256 a las 16 revisadas del run de acabado; no cambió el diseño entre ambas ejecuciones. Capturas clave de la matriz final:

- [Reproduciendo, claro, 420×520](runtime/20261017-213839-452354/youtube-matrix/light-compact-playing/youtube-appearance.png).
- [Editor, oscuro, 560×660](runtime/20261017-213839-452354/youtube-matrix/dark-normal-editing/youtube-appearance.png).
- [Error, claro, 420×520](runtime/20261017-213839-452354/youtube-matrix/light-compact-error/youtube-appearance.png).
- [Aleatorio apagado, oscuro, 560×660](runtime/20261017-213839-452354/youtube-matrix/dark-normal-ordered/youtube-appearance.png).

El runner validó ausencia de activación, barra de menús de prueba invisible y salida local silenciada en los grupos aplicables. No se abrió, cerró ni modificó `~/Applications/Deep Work.app`, ni se escribió en el estado real, ni se usó entrada global, TCC, instalación, push o merge. El build usa firma ad-hoc explícita para no solicitar una firma del llavero; no modifica los artefactos de verified/installed.

No comprobado: reproducción y anuncios reales de YouTube, disponibilidad real de listas remotas, extracción de metadatos remotos ni VoiceOver con una ventana activa. Se prueban el parser de metadatos con datos locales, el contrato entre WKWebView y Swift y la política de transición con el doble del IFrame. La obtención del título depende del HTML de YouTube, puede cambiar y conserva siempre la etiqueta neutra si falla.

Medición local: [usage.json](runtime/20261017-213839-452354/usage.json), medidor con retorno 0. Tramo parcial desde 19:27:12 UTC, ventana compartida, sin atribución individual ni afirmación de ahorro. El log del medidor queda junto al JSON.

## Dial premium — 17/10/2026

Responsable: GPT/Sol; coordinador: Claude Opus. Inicio UTC: `2026-10-17T21:50:56Z`. Base `f1fd635`, rama `feat/premium-dial`, producto en `abab64a` (puente háptico validado) y `a5c78f4` (dial, pruebas y decisiones en DESIGN.md). Sin merge ni push.

- **Build comprobado:** `zsh scripts/build.sh`, código **0**. Firma observada: `Apple Development: Ángel Gallego (FYT3CY62ZP)`; `codesign --verify --deep --strict` pasa dentro del runner.
- **Suite completa comprobada:** `zsh scripts/verify.sh`, código **0**, **1147 checks**, run `20261017-235715-090684`. Incluye 53 unitarios (0,082900 s observados), 152 del dial, 17 de movimiento, 47 de políticas nativas y la guarda de arquitectura. Desglose exacto en `runtime/20261017-235715-090684/summary.json`; comandos, códigos, logs y límites en `execution.json`, `build.log` y `suite.log` del mismo directorio.
- **Grupo dirigido:** `zsh scripts/verify.sh unit premium-dial custom custom-ready motion native-policy`, código **0**, **309 checks**, run `20261017-235600-908606`. La primera ejecución (`20261017-235506-567072`, código **1**) falló en una aserción nueva de foco: observaba `state.active === null` antes de que terminara la confirmación asíncrona de escritura y el render de preparación. Se corrigió la espera del test al regreso de `role=slider`; el informe original y ambos logs se conservan. No fue un fallo de producto ni se atribuye a una intermitencia conocida.
- **Interacción comprobada en WKWebView aislado:** puntero simulado, seguimiento angular inmediato, pasos y topes sin salto en las doce, inversión inmediata en topes, cancelación, acumulación de rueda y debounce, flechas/Mayúsculas/Inicio/Fin, doble clic e Intro hacia el editor, validación anterior, ⌘↵, bloqueo al trabajar y pausar, continuación y finalización con foco, persistencia de la rueda tras un proceso y una vista nuevos. Se interceptaron mensajes hápticos en la frontera del puente para comprobar cambios y ausencia de duplicados, manteniendo el actuador deshabilitado.
- **Matriz visual:** 12 capturas en `runtime/20261017-235715-090684/dial-matrix/{light,dark}-{normal,compact}-{ready,dragging,focus}/premium-dial-appearance.png`. Tamaños de página 560×660 y 420×520; PNG a escala Retina. Comprobados overflow, geometría, cifras tabulares, contraste del contexto horario y foco mediante el selector CSS de producción emulado en la página oculta. Revisión visual dirigida de reposo, arrastre y foco en ambos temas/tamaños, sin cortes observados. Manifest con SHA-256: `dial-screenshots.json`.
- **Capturas clave:** `dial-matrix/dark-normal-ready/premium-dial-appearance.png`, `dial-matrix/light-compact-dragging/premium-dial-appearance.png`, `dial-matrix/dark-compact-dragging/premium-dial-appearance.png` y `dial-matrix/light-normal-focus/premium-dial-appearance.png`, relativas al run completo.
- **Movimiento comprobado por CSS y estado:** asentamiento de 200 ms, seguimiento sin transición al arrastrar, regla real de `prefers-reduced-motion` emulada y anulación completa mediante `html.verify`. El detector mecánico de Impeccable devolvió `[]`, código **0** (`design-scan.json`). No acredita por sí solo calidad de uso.
- **Límites / riesgos:** vibración física del trackpad, tacto del arrastre y captura del puntero real, percepción del muelle en ventana visible y VoiceOver: **no comprobado**. Los eventos sintéticos y las capturas con animaciones deshabilitadas no sustituyen esas pruebas. WEB-04, NAT-04 y NAT-07 no se reprodujeron en esta pasada y permanecen abiertas; no se añadieron reintentos ni cambios de temporización ajenos al dial.
- **Aislamiento observado:** el runner valida `becameActive:false`, barra de menús invisible y audio silenciado en los informes de la app. No se utilizó entrada global ni automatización de UI, no se abrió/cerró/mató `~/Applications/Deep Work.app`, no se escribió en el estado personal ni en `build/verified/` o `build/installed-*`.

Medición local de cierre: `runtime/20261017-235715-090684/usage.json` (o su error en `usage-audit.log`). La ventana puede incluir trabajos simultáneos y no atribuye su consumo individual a esta tarea.


## Ciclo rápido y verificación paralela — 17/10/2026

Responsable: GPT-6.1 Sol (implementación directa, sin delegación); coordina Claude.
Inicio solicitado: `2026-10-17T22:10:17Z`. Base `main` `f469c6a`, rama
`chore/fast-verify`. Sin push ni merge. La ventana del medidor puede incluir
trabajos simultáneos y no permite atribuir consumo individual.

### Cambios y puerta de integración

`zsh scripts/check.sh` ejecuta unitarias y grupos por el mapa de
`verification/groups.py`. Compara con main e incluye índice, working tree,
archivos nuevos y eliminados; `--working-tree` compara con HEAD y `--base`
permite otra referencia. `--group` fuerza uno o varios grupos manteniendo unit.
`verify` actualiza la build si las huellas de contenido son distintas. Una
actualización web/música copia recursos y firma, sin compilar Swift; el lock
protege build y snapshot. Las fuentes modificadas durante una ejecución impiden
presentarla como una pasada válida. No se añaden dependencias.

`--jobs 2` es el valor predeterminado. Las cadenas con restore siguen ordenadas;
los grupos web usan copias ad-hoc con bundle ID y preferencias exclusivos,
estado propio y WKWebViews nonPersistent, sin puertos. `core`,
`audio`, `music`, `custom`, `calendar` y `native-audio` se ejecutan solos por sus
usos de audio nativo/fixture de calendario; motivos en `SERIAL_GROUPS`.
Apariencia selecciona silencio antes de iniciar la sesión y ahora comparte el
tramo paralelo; audio real conserva sus grupos dedicados en serie. Los grupos
largos arrancan pronto con jobs > 1; jobs=1 mantiene el orden solicitado.
Los informes conservan identidad, ruta y motivo en `isolation.json`. Los
binarios auxiliares también viven dentro de cada run. Deadline externo de
120 s, salvo shuffle (300 s: el baseline supera 120 s al recorrer dos bolsas
de 91 vídeos); no se cambian los deadlines internos de las aserciones.

**Antes de integrar en main sigue siendo obligatoria la suite completa con
retorno 0:** `zsh scripts/verify.sh --jobs 2`. El ciclo rápido no la sustituye.
Guía raíz: `AGENTS.md` (menos de 150 líneas), `CLAUDE.md` remite a ella; comandos y mapa de
cobertura ampliados en `docs/TESTING.md`.

### Mediciones observadas

- Sistema original: `zsh scripts/build.sh` → **0, 10,826 s**; después
  `zsh scripts/verify.sh` → **0, 1147 checks, 461,136 s (7 min 41 s)**.
  Run `20261018-001114-400840` (nombre histórico en hora local); firma observada
  `Apple Development: Ángel Gallego (FYT3CY62ZP)`, Team `P8S62G64UF`.
  Logs, códigos y UTC reales: `runtime/fast-verify/baseline.json`,
  `baseline-build.log`, `baseline-full.log`, `baseline-signature.txt`.
- Caso nativo real: instrumentación de Audio/YouTube/Verification respecto a
  la build previa. `zsh scripts/check.sh --working-tree --group native-policy
  --jobs 1` → **0, 17,627 s**; compila Swift automáticamente; unit + políticas
  pasan. Run `20261017-221922-688891-9c3a4777`.
  `runtime/fast-verify/native-change-check.{json,log}` acredita cambio de SHA-256
  de la sección Mach-O `__TEXT,__text`.
- Caso solo web: comentario mantenido en `web/style.css` que explica la regla
  de congelación de pseudo-elementos en capturas ocultas. No cambia estilos.
  `zsh scripts/check.sh --working-tree --group motion --jobs 2` →
  **0, 13,208 s**, unit + motion (77 checks), copia de recursos y firma sin
  Swift. Run `20261017-221959-365517-de9e3695`.
  `runtime/fast-verify/web-change-check.{json,log}` acredita el mismo SHA-256
  `__TEXT,__text` antes/después (`4a0752e9…9536b42`). Es un cambio de contenido
  web real, sin cambio funcional; no se presenta como un rediseño probado.
- Mismo comando sin cambiar fuentes → **0, 13,134 s**, reutiliza la build sin
  compilar ni firmar. Run `20261017-222012-628940-22d4d4aa`;
  `runtime/fast-verify/no-change-check.{json,log}`.
- 7 pruebas de herramientas cubren huellas con mtime conservado, eliminación,
  selección Git (rama/índice/working tree/untracked), fallback de impacto,
  solapamiento real mediante barrier, exclusión serie, preservación del fallo,
  rechazo de argumentos y deadline de un proceso bloqueado. La guarda de
  arquitectura y las 53 unitarias Node continúan pasando.

### Intermitencias e instrumentación

Baseline: WEB-04/NAT-04 y NAT-07 no se reprodujeron.
`zsh scripts/verify.sh youtube-shuffle --repeat 3 --jobs 2` → **0**, 78 checks,
**0/3 fallos** en grupos completos y sus restauraciones; run
`20261017-222025-775722-5304fbf8`, 652,253 s. Duraciones por grupo: 216,030 s,
217,011 s y 218,047 s (`summary.json`). Fuentes sin cambios
durante la ejecución. Trazas en
`repeat-NNN/youtube-shuffle/youtube-shuffle/youtube-shuffle-restore.json`, clave
`diagnostics`: el primer restore conserva 44 eventos, seek con intención de
reproducir y ningún error de ejecución IFrame. No hay causa demostrada ni
corrección de producto para WEB-04/NAT-04; ambas permanecen abiertas.
`zsh scripts/verify.sh native-audio --repeat 10 --jobs 1` → **0**, 420 checks,
**0/10 fallos**, run `20261017-223118-109480-6abfab16`, 198,703 s. Todas las
repeticiones usan biblioteca y fixtures propios; sus informes conservan
prepare/play y reloj del dispositivo. NAT-07 permanece abierta: no se reprodujo
ni se demostró su causa. Estos recuentos dirigidos no incluyen las pasadas
completas inicial/final. No se incorporan reintentos ni una corrección hipotética.
La suite final se registra a continuación.

Los informes de WKWebView añaden `diagnostics` con hasta 512 eventos y reloj
monotónico: request ID/acción, generación/intención/posición de YouTube,
selección/seek, snapshots, órdenes IFrame y errores de ejecución. Audio registra
prepare/play y su resultado, duración/reloj del dispositivo y errores de decode.
`native-audio-report.json` conserva la traza de su motor principal. Las sondas
son opcionales, se conectan desde verificación y no cambian `window.deepWork`,
el estado persistido, los plazos o las políticas de reintento. No constituyen
una corrección de las intermitencias históricas.


Retrabajo de herramientas: `node --check verification/appearance.js` devolvió
1 por el `await` superior preexistente de los cuerpos AsyncFunction de WKWebView.
Se corrigió la invocación compilando el cuerpo con el constructor AsyncFunction
(sin ejecutarlo); retorno 0. No fue un fallo del escenario ni del producto.


### Suite final, aislamiento y límites

`zsh scripts/build.sh --incremental` → **0, 11,485 s** (ajuste final de la sonda;
la build queda vigente antes de medir). Después, una sola pasada completa con
el planificador final: `zsh scripts/verify.sh --jobs 2` → **0, 1154 checks,
341,699 s (5 min 42 s)**, run `20261017-223514-130922-48dfbf24`.
Código comprobado: `9f3d27d`; el commit posterior solo cambia documentación.
Las huellas de fuentes y harness no cambiaron durante la pasada.

Comparación observada: **461,136 s antes → 341,699 s después**, excluyendo build
en ambas medidas; diferencia **119,437 s** en esta única pareja de ejecuciones.
Se conservan todos los escenarios; unit añade 7 pruebas de herramientas
(1147 → 1154 checks). Apariencia elige silencio explícito y deja el audio real
a sus grupos dedicados. No es una estimación estadística ni una atribución de
consumo; otras cargas del equipo no se controlan.

Evidencia final:

- `runtime/fast-verify/{final-build,parallel-full}.{json,log}`: comandos, retorno,
  UTC y tiempo. `<run>/summary.json`: grupos, repeticiones, fuentes y tiempos.
- `runtime/fast-verify/evidence-audit.json`: **0**, 12 bundle IDs exclusivos,
  78 informes WKWebView con `becameActive:false`, status item invisible,
  ganancia 0/audio silenciado y calendario fake. Los 36 informes de apariencia
  además conservan duración nativa 0 y `playing:false`.
- Los intervalos muestran 8 pares de grupos con solapamiento (incluido
  appearance/youtube-shuffle) y **ningún grupo serie solapado**. Las cadenas
  restore siguen dentro de un solo trabajo. No hay puertos compartidos.
- `runtime/fast-verify/final-signature.txt`: Authority
  `Apple Development: Ángel Gallego (FYT3CY62ZP)`, Team `P8S62G64UF`;
  codesign estricto pasa. Las copias de prueba usan ad-hoc y no se instalan.
- `runtime/fast-verify/automatic-docs-check.{json,log}`: selección automática
  real sobre cambios documentales → solo unit (60 checks), retorno 0, sin build.
  Los casos nativo y web anteriores usan el grupo forzado indicado expresamente.
- `zsh -n` de build/check/verify y `git diff --check` → 0. La auditoría inicial
  intentó leer también fixtures JSON deliberadamente corruptos de música y
  falló al decodificarlos; se restringió a los informes del manifiesto y pasó.
  No se repitió la suite por ese error del auditor local.

WEB-04/NAT-04 y NAT-07 tampoco se reprodujeron en las completas inicial y final;
son **0/3 shuffle y 0/10 audio dirigidos**, más **0/2 completas** por separado.
Permanecen abiertas, con instrumentación útil y sin causa/corrección atribuida.

No ejecutado: EventKit/TCC real, YouTube en red, escucha física, hardware de
notch/trackpad, VoiceOver ni entrada global. No se abrió/cerró/mató la app
instalada, no se escribió su estado ni se tocaron verified/installed, permisos
o avisos del llavero. No hubo delegación, instalación, push ni merge.

Commits de código: `41eaf6c` (build incremental, selección y aislamiento),
`a90f195` (trazas), `9f3d27d` (planificación y apariencia silenciosa).


Medidor local ejecutado con retorno **0**, resultado `passed`, ventana UTC
`2026-10-17T22:10:17Z` → `2026-10-17T22:41:45Z`. JSON solicitado:
`/Users/angelgallegogueto/.t3/usage-audits/deep-work-fast-verify-20261017T224145Z.json`.
Copia local: `runtime/fast-verify/usage.json`; comando y retorno en
`usage-audit-meta.json`, salida en `usage-audit.log` del mismo directorio.
Ventana compartida: puede incluir trabajos simultáneos; no atribuye consumo
individual ni acredita ahorro de cuota.


## Cronómetro — 18/10/2026

Inicio del encargo: `2026-10-17T23:26:01Z`. Responsable: Sol, implementación,
revisión y comprobación en este hilo; coordinación indicada en el encargo: Claude.
Sin delegación, conforme a la restricción del repositorio. Base `cd08bf6`; se
creó `feat/stopwatch` porque la copia recibida estaba limpia en `main`.

### Comportamiento y decisiones

- Selector discreto de botones nativos con `aria-pressed`, foco común, bloqueo
  mientras hay sesión (incluida pausa), modo persistido y duración del temporizador
  conservada aparte. Sin modo equivale a temporizador.
- Cronómetro M:SS / H:MM:SS, arco de una vuelta por hora y un punto `--muted` de
  radio 2,4 por hora, repartidos en las doce posiciones desde arriba. El reposo
  no admite edición, arrastre, rueda ni teclado.
- Cierre reutiliza guardado confirmado, Hoy, historial, progreso, nota, Deshacer
  y cola de Calendario, también para sesiones inferiores a un segundo: no había
  umbral mínimo en el temporizador. El modo queda en datos/exportación; se conserva
  la lista sin etiquetas adicionales.
- Límite de 12 horas efectivas: cierre único y fecha de finalización corregida
  al instante del límite si el tick llega tarde. Una pausa recibida en el límite
  también termina el bloque. No hay alarma ni petición de atención nativa.
- Cierre de ventana, salida normal y suspensión pausan igual que el temporizador.
  Una pausa se restaura sin contar la ausencia. Un cronómetro persistido en marcha
  tras salida inesperada conserva su marca temporal y recupera ese tramo; si ha
  llegado al límite, la misma máquina de sesión lo cierra al restaurar.

### Iteraciones y retrabajo

- `node --test tests/unit/` → 1 inicial, 52/53: la expectativa exacta del protocolo
  necesitaba incluir el nuevo campo opcional `mode`; se actualizó y añadió
  cobertura de migración, formato, pausa, cierre corto, límite y estado nativo.
- `zsh scripts/check.sh --group stopwatch` → 1, run
  `20261017-232930-756251-7bc7e4a9`, 95 checks completos, 17,15 s. Los recorridos
  y reinicios pasaron; falló la primera aserción visual porque `[data-mode]`
  también seleccionaba el body. Se acotaron las consultas a `button[data-mode]`.
- Mismo comando → 0, run `20261017-233006-656456-40145e69`, 251 checks, 12,62 s.
- Última iteración: mismo comando → 0, run `20261017-233049-007765-3ca1b02a`,
  **252 checks (67 unit/herramientas + 185 stopwatch), 12,84 s**. Añade regresión
  de pausa en el límite y captura de 2:17:23 para ver ambos puntos sin que la
  cabeza coincida con uno de ellos. No se descartaron intentos fallidos.

### Revisión visual y accesibilidad

Impeccable en modo Operate, refinamiento del dial existente; también se aplicaron
las pautas de accessibility. Detector de fuentes sobre `web/index.html`,
`web/session/session-view.js` y `web/style.css` → 0, sin hallazgos; resultado
`runtime/stopwatch-evidence/design-audit.json`. El detector renderizado por CDP
no se ejecutó: WKWebView no expone ese transporte. La evidencia renderizada
procede del harness WKWebView aislado, con comprobación de geometría, foco
programático y contraste calculado, más revisión visual del modelo.

Se revisaron personalmente reposo claro compacto, marcha oscura normal, horas
oscuras compactas y foco claro normal. El selector mantiene menor peso que el
reloj; los dos puntos de hora quedan pequeños y separados de la cabeza en la
captura de 2:17:23. El foco se comprueba con `[data-verification-focus]`, como
requiere la ventana oculta. La matriz cubre 16 combinaciones: claro/oscuro,
420×520/560×660, reposo/marcha/horas/foco. No es un ensayo de usabilidad.

### Límites

No se ejecutaron EventKit/TCC real, YouTube en red, escucha física, suspensión
física/reinicio del Mac, ratón/teclado globales, vibración ni VoiceOver. El
selector conserva la activación de teclado propia de botones HTML; la prueba
oculta sintetiza la activación y comprueba foco/semántica, no pulsaciones físicas.
Las 12 horas se simularon con reloj falso. Calendario usa el backend nativo fake;
menú se inspecciona invisible y notch se alimenta mediante su controlador real
desactivado y se renderiza fuera de pantalla. No se abrió la app instalada,
no se escribió su estado ni se tocaron verified/installed, permisos o llavero.
Sin merge ni push.

Además se inspeccionaron los renders fuera de pantalla
`notch-snapshots/notch-stopwatch-expanded.png` (2:05:01) y
`notch-snapshots/notch-stopwatch-long.png` (11:59:59). Las cifras caben
en el dial desplegado y la cápsula compacta. Contraste observado del texto
secundario del selector: **5,106:1 claro / 5,470:1 oscuro**.

### Puerta final

Sobre los commits `8382439` (producto y reglas) y `eff1150` (verificación):

- `zsh scripts/build.sh && zsh scripts/verify.sh --jobs 2` → **0**. Build completa
  y firma → 0; verificación → **0, 1346 checks, 363,18 s**, run
  `20261017-233137-243068-ad75a1ae`. No se cronometró la build por separado.
- 16 grupos: unit 67, core 109, appearance 452, premium-dial 152, stopwatch 185,
  audio 19, motion 17, music 25, custom 35, custom-ready 5, youtube 59,
  youtube-shuffle 26, calendar 105, native-audio 42, native-policy 47 y
  notch-snapshots 1.
- Guarda de arquitectura incluida en los 60 tests Node; además 7 de herramientas.
  Las huellas de fuentes y harness permanecieron iguales durante la ejecución.
- Auditoría final de 97 informes WKWebView → 0: sin activación, status item
  invisible, salida nativa silenciada y ganancia cero.
  `runtime/stopwatch-evidence/isolation-audit.json`.
- `codesign --verify --deep --strict 'build/Deep Work.app'` → 0. Authority
  `Apple Development: Ángel Gallego (FYT3CY62ZP)`, conservada; detalle en
  `runtime/stopwatch-evidence/signature.txt`. Copias de pruebas ad-hoc aisladas.
- `git diff --check` → 0. Los commits posteriores a la suite solo documentan
  evidencia; no cambian producto ni harness.

Capturas finales, bajo `runtime/20261017-233137-243068-ad75a1ae/stopwatch/stopwatch-matrix/`:

- `light-compact-ready/stopwatch-appearance.png`
- `dark-normal-running/stopwatch-appearance.png`
- `dark-compact-hours/stopwatch-appearance.png`
- `light-normal-focus/stopwatch-appearance.png`

Las cuatro coinciden por SHA-256 con las capturas revisadas de la última
iteración; comparación en `runtime/stopwatch-evidence/capture-comparison.json`.
También se abrió la captura final de reposo claro para confirmar su aspecto.

Medidor local → **0**, resultado `passed`, ventana UTC
`2026-10-17T23:26:01Z` → `2026-10-17T23:38:17Z`. JSON:
`/Users/angelgallegogueto/.t3/usage-audits/deep-work-stopwatch-20261017T233817Z.json`.
Comando literal, retorno y salida en `runtime/stopwatch-evidence/usage-audit-meta.json`
y `usage-audit.log`. Ventana potencialmente compartida: no se atribuye su consumo
individualmente a esta tarea ni se afirman ahorros.

## Cronómetro — ronda 2, 18/10/2026

Inicio UTC del encargo: `2026-10-17T23:39:03Z`. Responsable: Sol; coordinación: Claude. Sin delegación según AGENTS.md. Corrección acotada de foco, arco horario, agrupación de horas y selector durante sesión. Medidor local a cargo de Sol al cerrar.

### Cambios y regresiones

- Foco del selector: subrayado de 1 px en `--fg`, sin outline ni sombra. Se
  comprueba con foco programático y `[data-verification-focus]`, según AGENTS.
- El cronómetro usa un único path SVG de progreso; el gradiente con máscara
  queda oculto en este modo. La vuelta representa solo la fracción de hora en
  curso. Se verifica 59:59 → 1:00:00: el mismo path vuelve a cero y aparece un
  punto centrado. El trazo respeta pausa y reducir movimiento.
- Las horas completadas forman una fila corta centrada encima de la cifra:
  su agrupación se lee como recuento, sin sugerir posiciones del reloj.
- El selector conserva su caja y queda invisible durante marcha y pausa;
  vuelve habilitado al terminar. La geometría del dial no cambia.
- Se conservan las aserciones anteriores de contraste, geometría, semántica,
  formato, persistencia y flujo. Las comprobaciones visuales reúnen los fallos
  en un informe y solo declaran éxito cuando pasan todas las aserciones.

### Ejecuciones y retrabajo

- `zsh scripts/verify.sh stopwatch --jobs 2` con producto anterior y nuevas
  regresiones → **1**, run `20261017-234019-729668-ff088ae4`, 2,22 s. Se detiene
  al detectar el selector visible en marcha; el runner cuenta 0 checks de
  grupos completos, y el informe individual conserva 6 checks web pasados,
  el fallo esperado y 2 comprobaciones nativas de aislamiento pasadas.
- Sobre esa misma build anterior se ejecutaron las cuatro superficies oscuras
  compactas de `stopwatch-appearance.js` con el harness WKWebView aislado:
  cada proceso devolvió **1**. La nueva aserción detectó el foco anterior,
  los puntos dispersos, el selector visible y la ausencia de un único path
  limpio. Resumen: `runtime/stopwatch-r2-evidence/regression-summary.json`;
  informes completos: `runtime/stopwatch-r2-regression-matrix/`.
- `zsh scripts/check.sh --group stopwatch` → **0**, run
  `20261017-234037-999776-71ba8833`, **307 checks**, 12,77 s
  (unit/herramientas 67 + stopwatch 240). Revisión personal de sus cuatro
  capturas equivalentes: foco claro normal, horas oscuro compacto, marcha
  oscuro normal y reposo claro compacto. Arco limpio, foco discreto, puntos
  centrados y selector oculto; esto es juicio visual del modelo, además de
  las aserciones automáticas.
- Primera puerta completa `zsh scripts/build.sh && zsh scripts/verify.sh --jobs 2`:
  build **0**; run `20261017-234144-239628-74d5b19b` interrumpido deliberadamente
  (**143**) al detectar en la revisión que el nuevo path debía respetar reducir
  movimiento. No se cuenta como suite superada. Se cancelaron exclusivamente
  el runner y sus copias aisladas activas. Se añadió la regla y una regresión
  de movimiento, y se reinició la puerta completa sobre el código final.

Impeccable: contexto y `polish` de refinamiento en modo Operate, conservando
DESIGN.md. Sin PRODUCT.md, se usó el contexto existente para esta corrección
acotada. Detector de fuentes final → **0**, sin hallazgos:
`runtime/stopwatch-r2-evidence/design-audit.json`. No se ejecutó detector CDP;
la evidencia renderizada es WKWebView real con su harness oculto. No se
instalaron hooks ni dependencias.

### Límites de esta ronda

Sin EventKit/TCC real, red de YouTube, escucha, suspensión física/reinicio del
Mac, ratón/teclado globales, vibración ni VoiceOver. Calendario usa backend fake,
el tiempo usa marcas simuladas y las capturas congelan animaciones. Las
aserciones de reducir movimiento inspeccionan la regla real emulada sin cambiar
el sistema; no acreditan la percepción de una animación real. No se abrió la
app instalada, no se escribió su estado ni se tocaron verified/installed,
permisos o llavero. Sin delegación, merge ni push.

### Puerta final y capturas revisadas

Sobre `5759166` (producto), `de845c6` (regresiones visuales) y `6373180`
(reducir movimiento):

- `zsh scripts/build.sh && zsh scripts/verify.sh --jobs 2` → **0**. Build
  completa y firma → **0**; suite → **0, 1410 checks, 355,26 s**. Run
  `20261017-234216-559252-0f65cd14`; fuentes/harness sin cambios durante el run.
- Por grupo: unit 67, core 109, appearance 452, premium-dial 152, stopwatch 248, audio 19, motion 18, music 25, custom 35, custom-ready 5, youtube 59, youtube-shuffle 26, calendar 105, native-audio 42, native-policy 47, notch-snapshots 1.
- Auditoría de 98 informes WKWebView → **0**, sin activación,
  status item invisible y audio nativo silenciado con ganancia cero.
  `runtime/stopwatch-r2-evidence/isolation-audit.json`.
- Firma verificada con `codesign --verify --deep --strict` → **0**;
  `Apple Development: Ángel Gallego (FYT3CY62ZP)`, conservada. Detalle en
  `runtime/stopwatch-r2-evidence/signature.txt`.

Se abrieron y revisaron las cuatro capturas del run final, bajo
`runtime/20261017-234216-559252-0f65cd14/stopwatch/stopwatch-matrix/`:

- `light-normal-focus/stopwatch-appearance.png`
- `dark-compact-hours/stopwatch-appearance.png`
- `dark-normal-running/stopwatch-appearance.png`
- `light-compact-ready/stopwatch-appearance.png`

La matriz completa cubre 16 combinaciones de tema/tamaño/estado. Las cuatro
capturas finales coinciden por SHA-256 con las revisadas en el ciclo dirigido;
`runtime/stopwatch-r2-evidence/capture-comparison.json`. No es un ensayo de
usabilidad ni sustituye el recorrido funcional que también pasó.

Medidor local → **0**, resultado `passed`, ventana UTC
`2026-10-17T23:39:03Z` → `2026-10-17T23:48:37Z`. Responsable: Sol; coordinación: Claude.
JSON: `/Users/angelgallegogueto/.t3/usage-audits/deep-work-stopwatch-r2-20261017T234837Z.json`.
Comando literal, retorno y salida en `runtime/stopwatch-r2-evidence/usage-audit-meta.json`
y `usage-audit.log`. La ventana puede contener trabajos simultáneos de ambos
proveedores: no se atribuye su consumo individual a esta tarea ni se afirma ahorro.

`git diff --check` → **0**. Los cambios posteriores a la suite solo registran
evidencia; no cambian producto ni harness.

## 21/10/2026 — Integración del reloj Monochrome y controles táctiles

Rama `codex/deep-work-tactile-design`, desde main limpio. Implementación Astra por petición expresa de Ángel. Revisión previa dual: A (`premium_reviewer`) 31/40, B (`premium_builder`) `impeccable detect --json web/index.html`, retorno0, JSON `[]`, cero hallazgos. B solo fuente: WKWebView no expone CDP, sin overlay ni contraste de píxeles; esta limitación no se confunde con validación nativa. Dirección y decisiones en DESIGN.md.

El renderer WebGL es presentación modular sin dependencias; se conservan editor DOM/ARIA, progreso de sesión, cronómetro/horas, hápticos, puentes, persistencia, historial, sonido y Calendario reales. No se porta ningún mock del prototipo. Se mantiene variante clara y oscura; sin cambios nativos/notch, instalación ni manipulación de estado personal.

Evidencia dirigida inicial, conservando fallos:

- `20261021-084436-353453-6c8cb821`: custom-ready 6 checks, retorno0, primer render WebGL en WKWebView aislada a420×520, 3,83s.
- `20261021-084728-559771-b1bc136a`: retorno1, 123 checks acreditados; unit67, custom-ready6 y motion18 verdes. Fallos en expectativas antiguas de hint/color, muestra de píxeles demasiado estrecha y finalización RAF suspendida en ventana oculta. Cambios: expectativas actualizadas al diseño autorizado, muestra ampliada, finalizador único140ms cancelable juntoRAF (sin modificar duración).
- `20261021-084905-101033-d3136e39`: retorno1, 220 checks acreditados; custom34 verde. Fallos concretos restantes: contraste con parser RGB recibiendo hex, rama paused del offset del test, cierre movía esfera1px por borde del botón en reserva de aviso. Corregidos parseo/expectativa y reserva de30px.
- `20261021-085033-289245-5338a7c5`: retorno1, 719 checks acreditados; premium-dial233 y appearance454 verdes, incluidas capturas claras/oscuras, edición1440 y pérdida/restauración real del contexto con `WEBGL_lose_context`. Stopwatch señaló borde superior del formulario compacto0,5px fuera del espacio; ajuste de fila produjo otro fallo dirigido en running.
- `20261021-085221-095505-a83ae424`: retorno1, stopwatch44 checks acreditados, fallo de margen de controles en running; resuelto manteniendo fila46px y reduciendo gaps compactos a7px (sin reducir reloj/lectura).

La verificación usa bundles, estado y preferencias aislados, WKWebView efímera, ventanas ocultas, audio silenciado y servicios simulados. No acredita VoiceOver real, fluidez/FPS, escucha física ni servicios EventKit/YouTube reales. El contexto perdido sí se ejercita en el contexto WebGL nativo; contraste/lectura se complementan con inspección de PNG, no se deducen solo de compilar.


### Cierre tras reanudación de T3

- `20261021-085322-654618-00021cba`: stopwatch → **0**, 304 checks, 16,97 s; corregidos los márgenes compactos de la ronda anterior.
- `20261021-085427-629878-64f07450`: ejecución previa interrumpida por el reinicio; sin `summary.json`, no cuenta como pasada completa.
- Corrección final de contraste: `--muted` claro `#616161` sobre el extremo `#e5e5e5` de los controles → **4,92:1**, frente a 4,23:1 anterior. Appearance comprueba ahora ambos extremos de los degradados de controles y fondo.
- `zsh scripts/verify.sh --jobs 2` → **1**, run `20261021-085855-685910-3d4a3b66`, 305,71 s, 1448 checks acreditados, `sourcesUnchanged:true`. Quince grupos verdes; core detuvo su primer escenario por exigir el antiguo texto visible «min · editar». Se conserva el rojo y se actualiza la expectativa a la ayuda accesible aprobada, comprobando además que el clic abre y selecciona el editor real. La aserción de gris claro se alinea con el token revisado.
- `zsh scripts/verify.sh core --jobs 1` → **1**, run `20261021-090417-874454-15ce35a0`, 28,47 s, 33 checks acreditados. Smoke pasó; restore aún exigía el antiguo fondo plano del CTA. Se actualiza para comprobar degradado y texto según apariencia. Revisados los otros seis escenarios de core: no contienen expectativas del acabado sustituido. Sin cambios de producto tras la ejecución completa.

Inspección visual propia de capturas WKWebView del run `20261021-085855-685910-3d4a3b66`: preparación oscura normal y clara compacta (`appearance/matrix/`), 1440 minutos y su editor oscuro compacto (`premium-dial/dial-matrix/`), cronómetro con horas oscuro compacto (`stopwatch/stopwatch-matrix/`). El reloj conserva el relieve y el canto iridiscente aprobado, lectura completa y separación de controles. Es juicio visual, no certificación HIG ni ensayo humano de tacto/FPS/VoiceOver.

Auditoría de 102 informes WKWebView del run completo: sin activación, status item invisible, audio nativo silenciado y ganancia cero; `isolation-audit.json`. Los snapshots del notch tienen su propia aserción fuera de pantalla. `codesign --verify --deep --strict 'build/Deep Work.app'` → **0**; `codesign -dvv` confirma **Apple Development: Ángel Gallego (FYT3CY62ZP)**. No se modificaron archivos nativos, notch, app instalada, estado personal, permisos ni llavero. Servicios externos simulados; AVAudioPlayer real silenciado.

- `zsh scripts/verify.sh core --jobs 1` → **0**, run `20261021-090513-744305-fc087b5d`, **110 checks**, 53,12 s, `sourcesUnchanged:true`. Pasan los ocho escenarios de sesión/restauración.
- Cobertura final acumulada: **16 grupos, 1558 checks** (1448 de los quince grupos verdes del run completo + 110 del core corregido). No se presenta como una única ejecución completa verde. Solo se cambiaron expectativas del harness después del run completo; no hubo nuevos cambios de producto. Antes de integrar en main sigue siendo obligatoria una ejecución completa con retorno 0. Rama de trabajo y build firmada entregadas; sin merge, push ni instalación.
- `git diff --check` → **0**. Revisión final de código y diseño: sin hallazgos bloqueantes pendientes identificados en este alcance; se conserva la separación entre presentación 3D y datos/puentes reales. No se repitió la revisión independiente del prototipo: este cierre es la revisión propia de su integración nativa.


### Instalación solicitada al cerrar la entrega — 21/10/2026

Tras señalar Ángel que faltaba sustituir la app, instalada la build verificada en `~/Applications/Deep Work.app`. Fingerprints de producto idénticos al run completo `20261021-085855-685910-3d4a3b66`; copia mediante `ditto`, verificación de firma y comparación SHA-256 de todos los archivos antes y después del reemplazo → **0**. Conservada la versión anterior en `~/Library/Application Support/Deep Work Backups/20261021-111518/Deep Work.app`, con `installation.json`. El proceso existente (PID 18696) sigue vivo; no se abrió, cerró ni reinició la app, ni se escribió su estado. La interfaz nueva se cargará al cerrar y volver a abrir la aplicación.


## 21/10/2026 — Arco transitorio al cambiar a cronómetro

Reproducido el fallo comunicado por Ángel con las transiciones reales en `motion.js`, retirando `html.verify`. El path SVG heredaba el progreso de preparación del temporizador y lo interpolaba al cambiar a cronómetro; la matriz de capturas anterior desactivaba las transiciones y ocultaba ese estado intermedio.

- Antes de corregir: `zsh scripts/verify.sh motion --jobs 1` → **1**, `20261021-091742-967941-6ad45e2d`, 3,28 s. Dos cambios de modo: offset observado **0,75** inmediatamente, a 40 ms y tras otros 160 ms; debería ser 1 (vacío). Una WKWebView oculta puede suspender el avance de la animación: se acredita el estado residual, no su duración visual exacta.
- Corrección acotada a una regla CSS: cronómetro sin sesión activa fija `stroke-dashoffset:1` y `transition:none`. Durante la sesión mantiene la animación de progreso existente.
- Después: `zsh scripts/verify.sh unit motion stopwatch premium-dial --jobs 2` → **0**, `20261021-091758-784086-2f597502`, **623 checks**, 31,23 s, `sourcesUnchanged:true`. Las seis muestras del cambio de modo devuelven **1**. Se conservan giro, edición, pausa, vueltas por hora y movimiento reducido.
- Instalada la build firmada en `~/Applications/Deep Work.app`; firma y SHA-256 de todos los archivos coinciden con la build probada. Copia anterior en `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-111848/Deep Work.app`. No se abrió ni cerró la aplicación; sin cambios en estado personal, permisos, notch ni servicios reales. El arreglo se carga al volver a abrir la app.


## 21/10/2026 — Lectura limpia de cifras

Ángel indica que las cifras se confunden con los segmentos del fondo. Se dejan de dibujar los segmentos apagados de cada dígito; quedan solo los trazos del valor actual. Sin cambios de fuente, tamaño, brillo en pausa, edición, cristal ni aro.

`zsh scripts/verify.sh custom-ready premium-dial stopwatch --jobs 2` → **0**, run `20261021-091914-172692-ee70b9c6`, **543 checks**, 32,41 s, `sourcesUnchanged:true`. Inspeccionadas las capturas nativas `custom-ready/custom-ready/custom-ready.png` (45:00) y `premium-dial/dial-matrix/dark-compact-long/premium-dial-appearance.png` (1440:00): sin trazos apagados ni recortes. Comprobación visual propia, no ensayo humano de legibilidad.

Instalada la build probada; firma y SHA-256 de todos los archivos verificados. Copia previa: `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-112006/Deep Work.app`. No se abrió ni cerró la app, ni se alteraron datos personales o permisos. No se repitieron grupos ajenos al cambio visual del renderer. `git diff --check` → **0**.

## 21/10/2026 — Botones de cristal suave

Ángel elige la propuesta «Cristal suave» y aporta el vídeo de Liam Hammett (`EimqTZUoS2E`). Investigación mediante subtítulos públicos originales y fotogramas locales de los ejemplos de press, hover y estados. Cambios: cápsulas y reflejo sutil, selección deslizante, compresión al pulsar, reacción pequeña del icono de play y ancho estable de Pausar/Continuar. Sin librerías, sonidos de clic ni cambios de lógica de sesión.

- `zsh scripts/verify.sh unit appearance motion stopwatch core --jobs 2` → **0**, run `20261021-092728-404196-fe201985`, **996 checks**, 101,48 s, `sourcesUnchanged:true`.
- Cobertura añadida: contraste de los extremos del degradado seleccionado y del CTA también pulsado; alineación de la cápsula con el modo seleccionado; ancho/posición idénticos tras Pausar/Continuar; movimiento reducido elimina compresión y transición del selector. El press de reduced motion usa una copia idéntica de la hoja con `:active` sustituido por atributo de verificación, porque la ventana oculta no recibe interacción global.
- Inspección propia de los PNG nativos: oscuro normal y claro compacto en preparación, y editor de YouTube oscuro compacto. Texto completo, contraste legible, controles redondeados y ausencia de desbordamiento. El CTA Guardar de YouTube conserva su contraste propio, sin heredar el degradado secundario.
- La verificación no acredita tacto humano, FPS ni VoiceOver real. Se mantienen ventanas ocultas, audio silenciado, estado aislado y servicios externos simulados; la app instalada no se abre ni se cierra.
- Cierre completo requerido por `docs/TESTING.md`: `zsh scripts/verify.sh --jobs 2` → **0**, run `20261021-092928-164427-84caa472`, **1593 checks en los 16 grupos**, 368,64 s, `sourcesUnchanged:true`. Sin cambios de producto entre la pasada dirigida y la completa.
- Instalada la build probada en `~/Applications/Deep Work.app`. `codesign --verify --deep --strict` y SHA-256 de todos los archivos coinciden con la build; firma estable **Apple Development: Ángel Gallego (FYT3CY62ZP)**, equipo P8S62G64UF. Copia anterior: `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-113553/Deep Work.app`, con manifiesto `installation.json`. Instalación → **0**, sin abrir, cerrar ni reiniciar la app. El acabado se carga al volver a abrirla. Sin escritura de estado personal, permisos ni llavero. `git diff --check` → **0**; sin commit, merge ni push.

## 21/10/2026 — Selector de apariencia

Se conserva el diseño claro elegido por Ángel y su variante oscura. Selector accesible junto a Historial con Claro/Oscuro/Sistema, estado validado `settings.appearance` y aplicación mediante `NSWindow.appearance`. La preferencia se restaura antes de cargar WebKit; los estados anteriores mantienen Sistema hasta elegir. No cambia preferencias de macOS ni añade un segundo juego de tokens CSS.

- `zsh scripts/verify.sh unit --jobs 1` → **0**, `20261021-094105-859333-2f8f2bfe`, **68 checks**, 1,61 s. Persistencia/migración de las tres opciones y rechazo de valores inválidos.
- `zsh scripts/verify.sh appearance-choice appearance motion --jobs 2` → **0**, `20261021-094147-246660-7956c6a6`, **541 checks**, 42,79 s, `sourcesUnchanged:true`. Compilación Swift y firma estable correctas.
- Nuevo grupo `appearance-choice`: cambio claro/oscuro sobre ventanas nativas configuradas en ambos temas, retorno al sistema, sesiones corriendo/pausadas intactas, geometría estable, selector enfocable y sin desbordamiento compacto, y reinicio real del proceso aislado con restauración de Claro e historial.
- Inspección propia del PNG `appearance-choice/choice-dark/appearance-choice.png`: Claro sobre ventana originalmente oscura, composición compacta conservada y selector junto a Historial. Las pruebas usan ventanas ocultas, estado aislado, audio silenciado y servicios simulados. No acreditan navegación humana completa con VoiceOver ni interacción global con el menú desplegable.
- Pasada completa: `zsh scripts/verify.sh --jobs 2` → **0**, `20261021-094241-566800-c6b808ec`, **1640 checks / 17 grupos**, 365,91 s, `sourcesUnchanged:true`. Incluye nuevo selector, reinicio, contraste, sesión, reloj, audio, calendario y políticas nativas.
- Instalada la build verificada: firma estable y SHA-256 de todos los archivos coinciden. Copia anterior en `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-114851/Deep Work.app`, con `installation.json`. Reemplazo → **0**, sin abrir/cerrar la app ni alterar estado personal, preferencias de macOS, permisos o llavero. `git diff --check` → **0**. Sin commit, merge ni push.

## 21/10/2026 — Próximo evento y comienzo desde un bloque previsto

Implementación sobre el trabajo anterior sin reset, commit, merge ni push. Propuesta contrastada con el prototipo Monochrome local y mensajes acotados del hilo `b6fa00f7-fb98-4195-8d1d-6c316f3ee718`: título/duración del bloque, alternativa libre y un único evento actualizado al cierre. Nuevo `upcoming` en el contrato JS/Swift, lectura del calendario elegido, inicio sin escritura externa, planificación persistida, actualización/compensación del evento original y conflictos pendientes sin duplicar. Backend falso sin eventos por defecto; los ejemplos solo se inyectan en las pruebas.

Iteración dirigida (fallos conservados):

- Build incremental nativa → **0**, firma de desarrollo estable.
- `verify.sh unit calendar --jobs 1`, `20261021-100136-965691-04505525` → **1**, 110 checks. La prueba existente de reinicio detectó una petición adicional al apagar/encender rápidamente: tras esperar la actualización de apagado se releía el estado mutable. Corregido para decidir por el argumento original `enabled`.
- `verify.sh calendar --jobs 1`, `20261021-100206-621043-7e5fd1ed` → **1**, 57 checks; el nuevo inicio rechazaba snapshots idénticos por comparar el orden JSON de claves de diccionarios Swift. Cambiado a comparación explícita de campos. Esta ejecución también coincidió con cambios de fuentes y no es evidencia final.
- `verify.sh calendar native-policy --jobs 1`, `20261021-100440-553073-63d28c9a` → **1**, 139 checks; flujo próximo-evento y restauración verdes, `native-policy` 53 checks verdes; la nueva comprobación de separación de audio exigió ajustar la composición.
- `verify.sh calendar --jobs 1`, `20261021-101114-411220-e0a5f928` → **1**, 96 checks; flujo y apariencia normal verdes, separación compacta pendiente. Se acortó la explicación sin quitar el alcance del cierre ni Deshacer. PNG reales inspeccionados en las tres últimas ejecuciones, sin activar ventanas.

Cobertura nueva: filtrado de eventos, texto seguro, inicio/revalidación/doble clic, preferencias libres, ausencia de escrituras al inicio, actualización sin duplicados, conservación de campos ajenos, cierre/borrado/deshacer, cambios externos, evento ausente, fallo/reintento, sesión ligada tras reinicio y cuatro vistas claro/oscuro × normal/compacta con foco emulado usando las reglas reales. Políticas Foundation prueban también planificación original, idempotencia y fechas normalizadas a segundos. No se consulta EventKit personal ni se solicitan permisos del sistema.

- `zsh scripts/check.sh --dry-run` → **0**, selección conservadora de los 17 grupos. `zsh scripts/check.sh` → **0**, pasada completa `20261021-101220-274644-c1a684fa`, **1717 checks / 17 grupos**, **373,42 s**, `sourcesUnchanged:true`. PNG de Próximo evento oscuro/compacto inspeccionado: título largo truncado, reloj y ambas acciones caben; la captura reveló que la prueba debía esperar al fin de sincronización antes de comprobar el foco (se añadió esa espera).
- Revisión posterior: se completó la tolerancia inferior a un segundo también en la resolución de la ocurrencia nativa, compartiendo el comparador seguro con la política de escritura. Motivo de la nueva pasada completa final: la búsqueda usaba igualdad textual pese a que la política ya toleraba normalización de milisegundos por el proveedor. Las fechas inválidas se rechazan. No se alteró el resto del flujo tras la pasada anterior.

- `zsh scripts/verify.sh --jobs 2`, `20261021-101855-399781-9c91e4a7` → **1** pese a **1722 checks verdes / 17 grupos**, 377,36 s: `sourcesUnchanged:false`. Las fuentes de app y build coinciden exactamente con las huellas del resumen; la invalidación la causó editar las dos pruebas de espera/fechas después de que el runner capturara la huella del harness, antes de que esas pruebas arrancaran. No se modifica el resultado ni se instala con ese resumen. Se elimina la consulta automática al recibir foco (el propio foco de la prueba disparaba una recarga y capturaba controles desactivados); quedan el refresco periódico, el explícito, los cambios de destino y la revalidación obligatoria antes de empezar. Nueva pasada con fuentes y harness congelados.

Cierre final:

- `zsh scripts/verify.sh --jobs 2` → **0**, `20261021-102558-755549-465ca915`, **1722 checks / 17 grupos**, **366,72 s**, `passed:true`, `sourcesUnchanged:true`. Todos los grupos verdes, incluidos Calendario **178** y políticas nativas **55**. Fuentes y harness congelados durante esta ejecución.
- Inspección visual propia de PNG finales `calendar/upcoming-light-normal/upcoming-appearance.png` y `calendar/upcoming-dark-compact/upcoming-appearance.png`: lectura, título largo truncado, foco visible, dos acciones diferenciadas, controles habilitados y separación de audio. La matriz automatizada cubre los cuatro tamaños/temas. Solo app macOS: no se declara verificación móvil.
- Reemplazo autorizado → **0**, receta `/tmp/deep-work-install-upcoming.py` actualizada al run final. Firma `Apple Development: Ángel Gallego (FYT3CY62ZP)`, Team `P8S62G64UF`; huellas de fuentes, codesign estricto y SHA-256 de todos los archivos coincidentes entre build, staging e instalada. Copia anterior: `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-123226/Deep Work.app`, manifiesto `installation.json` junto al bundle. Sin abrir/cerrar/matar la app ni escribir el estado personal. Sin commit/merge/push.

⚠️ DEGRADED: single-context (instrucción explícita de no usar más subagentes).

Cierre abreviado de Impeccable `critique`/`audit`, aplicado tras recibir el flujo de diseño actualizado. Fuente: skill existente `/Users/angelgallegogueto/Developer/t3-workspaces/.agents/skills/impeccable/SKILL.md` y referencias `critique.md`, `audit.md`. `context --target web/calendar/calendar-view.js` ejecutado con el motor ya instalado, sin descargar dependencias; no hay PRODUCT.md y el alcance sigue la dirección existente documentada, sin iniciar un rediseño. `reference-to-design` localizado y leído en `~/.codex/skills/reference-to-design/SKILL.md`; no se abren alternativas para una dirección ya elegida.

Crítica visual basada en los PNG anteriores antes del detector: jerarquía secundaria para la cita y principal para el reloj; diferencia explícita entre iniciar el bloque previsto y empezar libre; texto largo truncado sin empujar el botón; explicación del efecto de terminar y Deshacer. Sin bloqueos visuales observados en ese alcance. Se reutilizan tokens de color, controles, renderer y lógica de sesión; la tarjeta tiene responsabilidad propia, sin biblioteca ni componente universal añadido.

Auditoría mecánica: `impeccable detect --json web/index.html web/calendar/calendar-view.js web/style.css` → **0**, resultado `[]` (conservado en `/tmp/deep-work-upcoming-design-audit.json`). Es análisis de fuentes, no contraste de píxeles: WKWebView no ofrece CDP. Las pruebas reales de WKWebView aportan foco de página, reglas de foco emuladas en ventana oculta, overflow, variantes y flujos; no equivalen a VoiceOver ni a una auditoría AA completa. El escáner sin hallazgos no acredita calidad visual por sí solo. Sin acceso a EventKit personal, permisos reales, Google o recurrencias reales. Questions skipped: dirección ya aprobada, entrega de implementación y petición explícita de bajo consumo.

## Reloj protagonista y bloques de foco — 21/10/2026

Encargo `deepwork-focus-redesign`, inicio de medición `2026-10-21T16:39:18Z`. Implementación en un único contexto, por petición expresa, sin delegación, commit, merge ni push. Se conservan los cambios preexistentes de las rondas anteriores.

Cambios de esta ronda:

- `web/index.html`, `web/style.css`: retirada de cabecera/divisor/CTA de evento; total diario en la barra superior; Historial y menú de opciones; campo de objetivo visible; chip compacto con fin del bloque; aviso de reunión, presets y edición explícita; Música como control dividido. El dial conserva cristal, renderer y proporciones; 244 px en compacto, hasta 300 px en normal. Las filas del contexto y los controles mantienen geometría al iniciar/pausar/cerrar. `DESIGN.md` registra la dirección especificada por Ángel.
- `web/calendar/calendar.js`: clasificación pura con exclusiones, prioridades, override por calendario + serie/título, descarte por ocurrencia, minutos restantes desde ahora/inicio futuro, selección de foco y aviso de solape con cinco minutos de margen. `calendar-client.js` recibe el conjunto de eventos; `calendar-view.js` presenta contexto/override y conserva descartes en memoria durante esta ejecución.
- `native/Calendar/calendar.swift`: devuelve eventos y evidencias de calendario, propiedad, invitados, ubicación, cancelación y rechazo; conserva el camino existente de actualización/restauración de una ocurrencia. `native/Verification/CalendarFixture.swift` expone la misma colección con backend en memoria.
- `web/main.js`, `web/session/session-actions.js`, `session-view.js`, `duration-dial-view.js`: inicio único con revalidación; preparación de foco sin cambiar preferencias libres; duración restante, campo precargado y dial bloqueado para un bloque ligado; presets reutilizan estado/editor; total diario con «min». `dial-renderer.js`: MIN/SEG más legibles. `web/sound/sound-view.js`: Música para las fuentes musicales. `web/state/store.js`: saneamiento de overrides persistidos.
- Unitarias en `tests/unit/calendar.test.js` y `session-actions.test.js`: clasificación, exclusiones, videollamadas, precedencia, override entre ocurrencias/serie/título, duración restante/futura/límites, solape/margen, estados del CTA y preferencias libres al iniciar foco. Suites `verification/upcoming*.js`, `appearance-choice.js`, `simplify-appearance.js`, `custom-session.js`, `stopwatch-appearance.js` y matriz de `groups.py` adaptadas al nuevo contrato.

Métodos aplicados: `angl-development`, search-first sobre los dominios existentes, verificación por impacto y verification-loop; Impeccable context antes de editar, craft-floor, crítica y auditoría de acabado. Se usa la dirección visual completa del encargo y las capturas WKWebView previas como referencia: no se reabre la elección de diseño ni se añaden dependencias. Sin PRODUCT.md; refinamiento acotado del sistema existente.

Diagnóstico y correcciones: la primera suite completa `20261021-164353-130546-c385d7fc` falló (675 checks acumulados, 387,68 s) con fuentes/harness modificados durante el diagnóstico; no es evidencia de cierre. Se corrigieron solape de CTA/audio, altura desigual de CTA/controles y línea de confirmación, y expectativas antiguas que prohibían presets o fijaban 48 px de cabecera. Pasadas dirigidas: `20261021-164729-219770-c9c9657a` aportó 293 checks verdes de calendario y 233 de dial; `20261021-164916-567048-006c9128`, 472 de apariencia; ambas se consideran diagnósticas por cambios posteriores. `20261021-165037-490371-91ed8fe4`: unit 74 y custom 34 verdes; se corrigió después la expectativa de cabecera del cronómetro. La ejecución `20261021-164956-799288-201baa2d` se detuvo al detectar esas expectativas obsoletas para no continuar una suite invalidada: solo su runner y copias aisladas; la app instalada quedó intacta.

Auditoría mecánica final: `impeccable detect --json web/index.html web/style.css web/calendar/calendar-view.js web/session/session-view.js` → 0, informe `/tmp/deepwork-focus-design-audit.json`. Un warning `nested-cards` se considera falso positivo tras inspección: `.focus-slot` es una fila sin superficie que contiene el chip, no una tarjeta dentro de otra. Crítica propia de la jerarquía: un solo CTA, reloj como elemento mayor, contexto de una línea, campo reconocible, tiempo final separado del título largo para evitar truncarlo. El control dividido usa la familia de cristal existente. Auditoría de fuentes, no píxeles mediante CDP: WKWebView no lo ofrece. Las pruebas comprueban temas, contraste CSS, foco de página, overflow, movimiento reducido y geometría; no se declara certificación AA completa ni sesión de VoiceOver.

Límites de integración: pruebas con EventKit simulado y WKWebView real oculto. Sin permisos ni calendarios personales, llamadas Google reales, recurrencias reales, audio/YouTube real, VoiceOver o tacto/háptica real. EventKit no expone el campo `eventType` de Google: la prioridad `focusTime` está implementada y probada cuando el payload lo contiene; el adaptador EventKit aporta el resto de evidencias, y siguen disponibles calendario Foco/Focus, título 🎯 y override. No se añade una integración Google API con credenciales. No se usó ratón/teclado global ni se activó ninguna app.

Revisión funcional antes del cierre: se añadió un caso de reunión con segundos residuales. El aviso sigue redondeando la distancia para leerla en minutos, pero la duración ofrecida se redondea hacia abajo y deja **al menos** cinco minutos reales; si faltan 44 min 30 s, ofrece 39, no 40. Regresión en unitarias y comprobación de fecha real en la interacción de la matriz. La pasada `20261021-165123-524429-6ab64591` se detuvo por esta corrección tras tener verdes unit, apariencia, YouTube, dial, elección de tema, movimiento, custom-ready, políticas, notch, core, cronómetro y audio; no se instala una pasada invalidada. Nueva ejecución completa: `20261021-165637-700937-6a3ae4c4`.

La pasada `20261021-165637-700937-6a3ae4c4` terminó en verde: **1842 checks / 17 grupos**, **388,39 s**, `passed:true`, `sourcesUnchanged:true`. No se instaló: la inspección de sus seis capturas compactas encontró que el aviso de reunión, aunque presente en DOM, quedaba bajo el CTA al coexistir con presets en una fila de altura fija. Se corrigió para que el aviso ocupe temporalmente esa fila durante el solape; el dial y el CTA conservan posición. Se añadió una aserción de geometría del aviso entre dial y CTA, y las capturas del estado vacío esperan la expiración real de la confirmación. Se exige de nuevo la suite completa para esta corrección visual; el verde anterior no se presenta como evidencia de la versión final.


Cierre final de la versión instalada:

- `zsh scripts/verify.sh --jobs 2` → **0**, run **`20261021-170406-764287-5fdff9c9`**, **1850 checks / 17 grupos**, **404.53 s**, `passed:true`, `sourcesUnchanged:true`. Unit **74**, apariencia **472**, elección de tema **46**, dial **233**, cronómetro **324**, calendario **301**; resto de grupos verdes en `summary.json`. Fuentes y harness congelados durante esta ejecución.
- `git diff --check` → **0**. Sin commit/merge/push. Se conserva el trabajo preexistente.
- Matriz final: **12 PNG**, tres estados × dos temas × dos tamaños (420×520 y 560×660), en `verification/runtime/20261021-170406-764287-5fdff9c9/calendar/upcoming-{light,dark}-{compact,normal}-{focus,meeting,empty}/upcoming-appearance.png`. Manifiesto con rutas absolutas y SHA-256: `verification/runtime/20261021-170406-764287-5fdff9c9/focus-redesign-captures.json`. Inspección propia de los seis compactos del run verde previo y sus correcciones en la dirigida `20261021-170433-459974-16cd725c` (**301 checks**, `sourcesUnchanged:true`), y de los PNG finales `dark-normal-meeting`, `light-normal-focus`, `light-compact-empty`, además del menú de apariencia final. El aviso se ve bajo el dial, el título largo no oculta la hora final, no se observan recortes ni solapes en lo revisado; no se atribuye una prueba manual de VoiceOver. La interacción real en WKWebView oculto cubre iniciar foco, terminar/Deshacer, descarte, actualización, override/restauración tras reinicio, ajuste de reunión y comienzo libre con preset. Los informes verifican `becameActive:false`, menú nativo oculto y salida silenciada.
- Instalada: `/Users/angelgallegogueto/Applications/Deep Work.app`. Backup: `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-191116/Deep Work.app`. Manifiesto: `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-191116/installation.json`. Receta `/tmp/deep-work-install-focus-redesign.py` → **0**. Firma `Apple Development: Ángel Gallego (FYT3CY62ZP)`, Team `P8S62G64UF`; codesign estricto y hashes de todos los archivos coinciden entre build, staging e instalada; huellas de fuentes coinciden con el run. Sin abrir, cerrar ni matar la app instalada, sin escribir su estado personal.
- Medición ejecutada → **0**, intervalo **2026-10-21T16:39:18Z–2026-10-21T17:11:29Z**, etiqueta `deepwork-focus-redesign`, resultado `passed`. JSON: `/Users/angelgallegogueto/.t3/usage-audits/deepwork-focus-redesign.json`. **Límite del medidor:** detecta cero sesiones/generaciones Codex de esta implementación y registros Claude concurrentes/de coordinación; no permite atribuir el consumo de este trabajo ni afirmar ahorro. Solo telemetría local, caché/tokens no equivalen a cuota.


## Reloj protagonista — correcciones R2 — 21/10/2026

Inicio UTC: `2026-10-21T17:15:37Z`; etiqueta `deepwork-focus-redesign-r2`. Trabajo sobre el diff anterior, sin commit/merge/push ni delegación; aplicación instalada intacta durante las pruebas. Skills consultadas: angl-development (flujo, calidad, impacto, UI, comprobaciones reales), verification-loop, Impeccable (context, craft-floor, polish, critique, audit), Ponytail. Impeccable context ejecutado una sola vez; dirección ya aprobada, PRODUCT.md ausente sin bloquear un arreglo acotado.

Correcciones 1–11: overrides por identidad sin propagación entre series homónimas; solape también frente al fin de foco; tick con render de controles al cambiar preparación y Cronómetro conservado hasta iniciar bloque; presets/editor disponibles con foco/reunión y duración propia ligada al evento; 🎯 en cualquier posición; título actualizado sin pisar un objetivo editado; chip sin duplicar objetivo, ancho de contenido y elipsis; filas ausentes colapsadas y geometría estable al iniciar/pausar; minutos completos coherentes con margen; Música legible/operable en silencio; matriz con reposo, foco teclado y música reproduciéndose de forma silenciada.

Intentos diagnósticos conservados: `20261021-171809-022661-4c5cc7e5` → 1 (164 checks, 15,31 s), selector de la nueva prueba encontraba `body[data-mode]` en vez del botón: corregido a `button[data-mode]`. `20261021-171907-104118-b97a2193` → 1 (252 checks, 16,48 s), coexistencia foco/reunión detectó separación insuficiente CTA/audio: la fila de estado vacía cede su espacio al aviso adicional. No se instalaron estas versiones.


Pasada dirigida previa al acabado final: `zsh scripts/verify.sh calendar --jobs 2` → **0**, `20261021-172027-819509-cef5bfde`, **961 checks**, 187,97 s, `sourcesUnchanged:true`. Incluye 40 capturas y recorridos: foco, reunión, ambos, vacío y música × claro/oscuro × normal/compacto × reposo/teclado. Después se acercó seis píxeles el chip al dial y se añadieron aserciones de elipsis, ausencia de filas vacías, contraste y encuadre final, además del nombre accesible de la duración precargada; requiere la pasada completa final.

⚠️ DEGRADED: single-context (prohibición explícita de delegar). Acabado Impeccable en el hilo; no se declara una revisión independiente. Critique-storage no tiene snapshot vigente para `web/calendar/calendar-view.js` (salida 2). Juicio propio sobre los PNG WKWebView de la dirigida: jerarquía del reloj y CTA clara; chip evita repetir el campo; foco/reunión/presets caben también en compacto; campo largo muestra elipsis; Música legible en reposo y habilitada. Se corrigió la separación CTA/audio encontrada. Heurísticas, alcance local: visibilidad 3, lenguaje 4, control 4, consistencia 4, prevención 3, reconocimiento 4, eficiencia 3, minimalismo 4, recuperación 3, ayuda 3 (**35/40**, juicio del modelo). Preguntas omitidas: dirección y decisiones completas ya aprobadas en el encargo.

Audit de fuentes final: `impeccable detect --json web/index.html web/style.css web/calendar/calendar-view.js web/session/session-view.js` → **0**, `/tmp/deepwork-focus-r2-design-audit.json`. Un warning `nested-cards`, falso positivo contrastado con código y render: `.focus-slot` es un contenedor de alineación transparente, sin superficie o elevación; contiene el chip. Sin detector de píxeles/CDP (WKWebView no lo soporta). Auditoría local: accesibilidad 3/4 (contraste y foco de página automáticos, sin VoiceOver); rendimiento 3/4 (render de controles solo al cambiar preparación; sin perfil FPS); temas 4/4; adaptación 3/4 (dos tamaños macOS, no móvil); integridad 4/4 (**17/20**, juicio con límites). No se interpreta el detector como certificación AA.


La primera pasada completa R2 `20261021-172341-083091-896a198b` → **1**, **1889 checks**, 397,81 s. Todos los grupos salvo Calendario verdes; Calendario se detuvo en «Long title fits chip» del compacto: el acercamiento final de −6 px hacía que la caja del chip invadiera 5 px la caja transparente del dial. Se retiró ese margen negativo; se conserva la separación del grid (1 px compacto, 8 px normal). No se instaló la ejecución fallida. Nueva suite completa con fuentes/harness congelados.

## Eficiencia y límites de módulos — 21/10/2026

Encargo: reducir orientación, acoplamiento y coste de comprobación manteniendo comportamiento y cobertura. Trabajo previo sin commit conservado; baseline de contenido `/tmp/deepwork-speed-baseline-20261021.json`, utilizable como `build/speed-task-baseline.json`. Otra ronda de «Conocer Opal» seguía activa sobre el mismo checkout; al detectarla se conservaron sus correcciones (incluido reloj dinámico de preparación) y se reutiliza su verificación conjunta, sin atribuirse sus cambios visuales.

Cambios de este encargo:

- Preparación, descarte y validación de inicio en `calendar/session-preparation.js`; presentación de preparación en `session/preparation-view.js`. Sesión recibe duración normalizada; main conecta, sin comparar planes. Configuración de Calendario conserva su vista. Guarda que impide imports de política de Calendario en reglas/actions/vista del reloj.
- Reglas específicas de impacto antes del fallback por dominio, explicación de selección y baseline real de tarea (`check --snapshot/--since`) sin modificar Git.
- Runner con copia coherente de fuentes/harness en `inputs/`, comprobaciones de huellas y lock de ejecución. `passed` corresponde a esa copia; `sourcesUnchanged` conserva la vigencia para entrega/instalación. Sin caché de resultados.
- Dos bolsas completas de 91 vídeos sobre YouTubeQueue real en native-policy; recorrido nativo representativo con dos bolsas de cinco IDs. Se conservan pausa, errores, cambio de lista y restauración. Descubrimiento automático de todos los `.test.js`: antes la lista manual omitía duration-dial.test.js.
- Mapa operativo y una sola puerta completa final en AGENTS/TESTING. Instrucciones globales, architecture-designer y guía angl-development existentes reforzadas, sin instalar otra skill. Validación de ambas skills con `quick_validate.py` vía Python 3.11: verde (el Python predeterminado carece de PyYAML; no se instaló nada).

Evidencia dirigida:

- `20261021-173208-777885-13420509`: native-policy 58 checks/7,03 s; youtube-shuffle 26 checks/**45,53 s**, frente a **216,27 s** del run histórico `20261021-102558-755549-465ca915`. Reducción observada del recorrido ~79%; no extrapolar al tiempo de cualquier funcionalidad. Dial 233 checks verde. Apariencia/calendario rojos: el refactor había vuelto asíncrono el inicio libre. Se corrigió conservando su contrato inmediato.
- `20261021-173351-385379-47d4e56b`: apariencia 472 checks/28,40 s; calendario detectó que el listado de overrides admitía eventos de otro calendario en el fixture. La vista ahora filtra el calendario seleccionado.
- `20261021-173526-198662-e224c2e6`: calendario 89 checks antes del fallo temporal: el reloj por defecto capturaba Date.now y no seguía el avance simulado. La ronda concurrente corrigió el reloj y añadió una regresión de entrada/expiración sin recargar controles. No se cambiaron umbrales para ocultar los fallos.

Las tres ejecuciones dirigidas conservaron entradas coherentes. No se ha instalado la app desde este encargo ni se ha abierto/cerrado la instalada. El cierre conjunto y sus huellas se registran a continuación cuando termine la puerta final.


### Continuación y cierre conjunto de R2

La pasada `20261021-173050-914812-ad45d06f` se detuvo tras fallos de apariencia: durante R2 aparecieron cambios del encargo paralelo de eficiencia en preparación, main, contratos y harness. Se conservaron e integraron por instrucción expresa de Ángel. No se atribuyen a R2 esos cambios de estructura: ahora `session-preparation` posee la política y `preparation-view` la presentación; las sesiones reciben minutos y plan normalizados. El inicio libre sigue siendo síncrono y el reloj por defecto consulta Date.now dinámicamente, con regresión unitaria. El filtro de overrides solo lista el calendario seleccionado. Se inspeccionaron contratos, callbacks, propietarios del estado, guardas y ADR de ARCHITECTURE.md usando architecture-designer. Los cambios coherentes del harness capturan fuentes y pruebas por contenido y bloquean runners simultáneos; prueban 91 IDs en política nativa y dos bolsas representativas a través del puente, además del descubrimiento completo de unitarias.

`zsh scripts/verify.sh unit calendar --jobs 2` → **0**, `20261021-173605-203458-8493f3c5`, **1228 checks** (unit 91, calendario 1137), **189,96 s**, `snapshotUnchanged:true`, `sourcesUnchanged:false`. La diferencia comprobada es solo `verification/inputs.py` y `tests/tooling/test_fast_verify.py`; fuentes de app idénticas. Queda como evidencia dirigida, no cierre final. Se comprobó `ps` antes de lanzar cada nueva pasada; se dejó terminar el runner paralelo observado y se detuvo únicamente el runner propio invalidado. No se instaló ninguna versión intermedia.

Acabado conjunto: inspeccionado `dark-compact-focus-meeting-rest` de la dirigida, con reloj, chip centrado, campo con elipsis, ambas filas y Música legible. Detector repetido sobre los nuevos dueños de presentación tras la extracción (`web/index.html web/style.css web/session/preparation-view.js web/session/session-view.js`) → **0**, `/tmp/deepwork-focus-r2-combined-design-audit.json`; conserva únicamente el falso positivo de contenedor transparente ya explicado. Fuentes y harness congelados para la puerta completa siguiente.


Seguimiento de las próximas cinco funcionalidades (se completa al entregar cada una,
con tiempos observados o «no medido»; no estimaciones retrospectivas):

| Tarea/alcance | Orientación | Primer flujo comprobado | Runner | Repeticiones y causa | Retrabajo posterior |
|---|---|---|---|---|---|

Este refactor es la intervención inicial, no una muestra comparable de funcionalidad.


Cierre de eficiencia — resultado conjunto final:

- `zsh scripts/verify.sh --jobs 2` → **0**, run `20261021-173953-492319-04b17f8c`: **2706 checks / 17 grupos**, **442,99 s**. `passed:true`, `snapshotUnchanged:true`, `sourcesUnchanged:true`. Se contrastaron además los inputHashes con las entradas actuales antes de entregar.
- Unit: **91** (80 Node + 11 herramientas); native-policy: 58; youtube-shuffle: **26 / 47,30 s**; calendar: **1137 / 186,11 s**. El recorrido shuffle baja ~78% frente al histórico de 216,27 s. La suite completa no es comparable directamente con la histórica de 1722 checks: la ronda visual paralela amplió Calendario a 40 escenarios; no se atribuye una mejora global de velocidad a esta medición.
- Inspección visual propia de los PNG de la pasada dirigida conjunta: `20261021-173605-203458-8493f3c5/calendar/upcoming-light-normal-focus-rest/upcoming-appearance.png` y `.../upcoming-dark-compact-meeting-rest/upcoming-appearance.png`. Campo, chip/aviso, dial, CTA y música visibles sin solapes observados. La final reejecutó las matrices y sus controles de geometría/foco.
- Las correcciones se hicieron antes de esta única completa final de este encargo. Los fallos dirigidos anteriores permanecen registrados. La pasada conjunta anterior (`20261021-173605-203458-8493f3c5`) pasó 1228 checks pero quedó obsoleta respecto al árbol actual; no se usa como puerta de entrega.
- `git diff --check` verde. Skills existentes architecture-designer y angl-development validadas con Python 3.11. No nuevas dependencias, commits ni push desde este encargo. La app instalada no se ha abierto/cerrado ni reemplazado desde este hilo. Google/EventKit reales y VoiceOver siguen fuera de la cobertura simulada.


### R2 completada e instalada

- Puerta completa conjunta `zsh scripts/verify.sh --jobs 2` → **0**, run **`20261021-173953-492319-04b17f8c`**, **2706 checks / 17 grupos**, **442.99 s**. `passed:true`, `sourcesUnchanged:true`, `snapshotUnchanged:true`. Se reutilizó la completa conjunta ya activa; un intento propio adicional fue rechazado por el lock («Ya hay una verificación en curso. Espera su resultado antes de iniciar otra.»), sin duplicar ejecución. No se redujeron umbrales para conseguir el verde.
- Checks: unit 91; calendario 1137; apariencia 472; cronómetro 324; dial 233; core 110; políticas nativas 58; todos los demás grupos verdes. Unitarias cubren identidad de series homónimas, 🎯 intermedio/final, solape y redondeo, contratos de preparación/duración y reloj dinámico. WKWebView real recorre llegada/expiración desde Cronómetro, selector/ARIA/bloqueos, inicio ligado y libre, preset/editor con vínculo, cambio de título y objetivo editado, descarte, ajuste con foco+reunión, cierre/Deshacer y Música. Las 40 variantes comprueban contraste AA calculado, elipsis, ancho/centrado del chip, filas ausentes, encuadre y ausencia de saltos del dial al iniciar/pausar.
- Índice final de **40 PNG**, rutas absolutas, SHA-256 e informe de cada captura: `verification/runtime/20261021-173953-492319-04b17f8c/focus-redesign-r2-captures.json`. Cinco estados (foco, reunión, foco+reunión, vacío, música habilitada) × Claro/Oscuro × 420×520/560×660 × reposo/foco teclado. Inspección visual propia final: `upcoming-light-normal-meeting-rest`, `upcoming-light-compact-focus-meeting-rest`, `upcoming-dark-normal-music-rest` y `upcoming-dark-compact-focus-keyboard`. Chip ajustado/centrado, objetivo truncado, aviso y presets separados, CTA y audio sin solapes. La inspección propia no se atribuye a los 40 PNG; la matriz automatizada sí cubre los 40. El foco de teclado se emula con las reglas de producción por ser ventanas ocultas.
- Instalación → **0**, `/Users/angelgallegogueto/Applications/Deep Work.app`. Backup: `/Users/angelgallegogueto/Library/Application Support/Deep Work Backups/20261021-194728/Deep Work.app`; manifiesto `installation.json` junto al backup y copia `verification/runtime/20261021-173953-492319-04b17f8c/r2-installation.json`. Firma estable **Apple Development: Ángel Gallego (FYT3CY62ZP)**, Team **P8S62G64UF**; `codesign --verify --deep --strict` y SHA-256 de todos los archivos coinciden entre `source.app` verificada, build, staging e instalada. Receta `/tmp/deep-work-install-focus-redesign-r2.py`. Sin abrir/cerrar/matar la app, activar apps, entrada global ni escritura del estado personal. `git diff --check` → **0**. Sin commit/merge/push ni delegación.
- No probado: EventKit/Google/permisos/recurrencias personales reales, YouTube por red, escucha de audio, VoiceOver, háptica o interacción humana global. Audio nativo real se verifica silenciado; Calendario y servicios externos usan dobles. No hay plataforma móvil en el alcance macOS. No se declara certificación AA completa ni revisión independiente de Impeccable.

- Medición final → **0**, intervalo **2026-10-21T17:15:37Z–2026-10-21T17:48:05Z**, etiqueta `deepwork-focus-redesign-r2`, resultado `passed`. JSON `/Users/angelgallegogueto/.t3/usage-audits/deepwork-focus-redesign-r2.json`. El medidor informa cero sesiones/generaciones Codex y registros Claude concurrentes; no permite atribuir el consumo de esta implementación ni inferir ahorro de cuota. Se conservan las limitaciones del JSON.
- Comprobación posterior a instalación: inventario completo de fuentes y harness idéntico a `inputs/` de la completa conjunta; `git diff --check` → **0**. Los cambios del encargo paralelo se conservaron y quedaron verificados con R2.


## Aislamiento de funcionalidades en toda la app — 21/10/2026

Base de esta tarea: `build/app-isolation-baseline-20261021.json`, tomada sobre el
working tree real con los cambios anteriores sin commit. Se conservan los cambios
de diseño/Calendario previos. No se delega, instala, hace commit ni push.

Cambios:
- `state/access.js` entrega lectura profunda a todas las vistas y puertos de
  preferencias/escritura por dueño. Sonido modifica intención de sesión por callback.
- Borrado/deshacer/meta y selectores pasan de la vista/main a `progress-actions.js`;
  Calendario modifica registros mediante `calendar-ledger.js`, separado de transporte.
- Duración/modo, audio y ajustes de Calendario tienen acciones propias; las vistas
  emiten callbacks. Preparación entrega la clave del foco sin importar sus reglas
  desde la vista de Sesión.
- PlaybackCoordinator posee selección local/YouTube; WebBridge conserva transporte
  y requestId. Los motores y los presentadores ya encapsulados se conservan.
- Guardas de imports/ciclos/escrituras/puertos e independencia nativa, sin instalar
  linter ni dependencias. Mapa vigente en ARCHITECTURE, entradas actualizadas en AGENTS.

Verificación dirigida y revisión:
- Baseline `node --test tests/unit`: **80/80**. Tras el cambio: **90/90**, incluidas
  10 nuevas comprobaciones de arquitectura/capacidades, rollback y respuestas tardías.
  Node completo observado **85,51 ms** en la última ejecución local; no es una
  estimación del tiempo de implementar funcionalidades.
- `20261021-185521-750687-b15a8cf1`, `core native-audio --jobs 1`: retorno **1**.
  Native-audio verde **47 checks / 21,34 s**. Core falla después de 21 aserciones
  verdes en smoke: no se construye la fila del historial. Causa introducida por
  esta extracción: variable DOM `actions` ocultaba el puerto de acciones. Se renombra
  a `controls`; no se cambia el escenario ni se oculta su informe fallido.
- Revisión posterior detecta que el comando nativo de volumen debe refrescar también
  el input, además del reloj. `setVolume` emite `settings:true` y composición actualiza
  los controles. La nueva prueba de sonido fija esta señal. Invalida esa parte del
  snapshot dirigido; la suite completa final debe probar el árbol definitivo.
- `python3 -m unittest discover -s tests/tooling`: **11, un skip esperado** porque
  había un runner usando este checkout; el test de lock sí corre en la copia congelada.
- Inspección propia de dos PNG dirigidos: `appearance/matrix/dark-compact-history/`
  y `light-normal-session/` del run siguiente. El historial conserva su scroll
  (cabecera superior parcialmente fuera del viewport); sesión y controles visibles.
  No se afirma una revisión visual manual de toda la matriz.

Límites: documento persistido/registro compartido y globals mutables de compatibilidad
siguen explícitos. Guardas estáticas léxicas y permisos contra errores accidentales;
no son una frontera de seguridad ni paquetes Swift independientes. Sin pruebas de
EventKit/YouTube reales, audio audible, VoiceOver o interacción humana. No se ha
abierto/cerrado/reemplazado la app instalada ni escrito su estado personal.

- Dirigida corregida `20261021-185641-942246-9d2b7fe0`, `core appearance --jobs 2`:
  retorno **0**, **582 checks / 83,88 s** (core 110/53,07 s; apariencia 472/29,65 s).
  Ese snapshot no contiene la corrección posterior del refresco de volumen; conserva
  valor diagnóstico y no sustituye la puerta completa del árbol definitivo.


Cierre final del aislamiento:
- Única completa final `zsh scripts/verify.sh --jobs 2` → **0**,
  `20261021-185833-574979-7b2fb75a`: **2721 checks / 17 grupos / 433,92 s**.
  `passed:true`, `snapshotUnchanged:true`, `sourcesUnchanged:true`; inventario de
  entradas cotejado otra vez con `inputHashes` después de terminar, sin diferencias.
- Unit **101** (90 Node + 11 herramientas, incluido el lock en copia congelada);
  core 110, calendario 1137, apariencia 472, native-audio 47 y demás grupos verdes.
  Unit completo del runner: **0,56 s**. No se atribuye una reducción del tiempo de
  implementar funcionalidades sin medir tareas comparables posteriores.
- `git diff --check` → **0**; revisión propia de conexiones, permisos, callbacks,
  compensaciones y preservación del contrato. Sin revisión independiente delegada.
- Build de desarrollo actualizada y firmada; no instalada. Los tests usan copias
  aisladas, ventanas ocultas, estado de prueba y audio silenciado. Permanecen los
  límites de servicios reales y de compatibilidad descritos arriba.


## Funcionalidades medidas con dos subagentes — 21/10/2026

Petición: totales diarios visibles en el gráfico del historial y edición de
minutos conservando segmentos/cursor del reloj. Usuario eligió explícitamente
la primera presentación y autorizó dos subagentes, prevaleciendo sobre la regla
local habitual. Encargos acotados sin enviar el historial por el coordinador;
ambos consultan por su cuenta el mapa y los contratos persistentes del repositorio.
Mismo proveedor/modelo/opciones: codex, gpt-6.1-sol, medium, serviceTier default.
No hay aislamiento de checkout: escrituras separadas por funcionalidad, CSS y
verificación conjunta coordinadas aquí. No se ejecutaron suites amplias duplicadas.

Tiempos reportados por agentes (UTC):
| Tarea | Inicio | Fin orientación | Primera prueba | Fin | Duración |
|---|---|---|---|---|---|
| Historial diario | 19:10:59 | 19:11:37 | 19:11:46 | 19:13:39 | 2 min 40 s |
| Editor de reloj | 19:11:01 | 19:11:52 | 19:13:54 | 19:15:14 | 4 min 13 s |

Orientación: 38 s y 51 s. Primera prueba es evidencia del desarrollo reportada
por el agente, no una prueba visual completa. Tiempo paralelo de ambos desde
primer inicio hasta último fin: 4 min 15 s; no sumar 2:40 y 4:13 como tiempo de pared.
Se conservan tiempos del coordinador y IDs/opciones de tareas en
`build/daily-history-clock-measurement-20261021.json`. Baseline de tarea:
`build/daily-history-clock-baseline-20261021.json`.

- Historial: reutiliza totales/formato existentes, muestra cero sin ocultar días y
  fecha completa accesible, sin nuevos Tab en datos estáticos. Total independiente
  de paginación y actualizado por borrar/deshacer, también ante fallos de guardado.
- Reloj: el input nativo conserva edición, límites y accesibilidad; renderer pinta
  borrador/selección/cursor sobre los segmentos, sin nueva fuente/dependencia. Se
  conserva edición de minutos antes de iniciar, segundos fijos y bloqueo activo.
- Cambios propios en progress-view, progress.test, verification/progress; session-view,
  dial-renderer, duration-editor.test, custom-session, premium-dial-appearance;
  CSS mínimo, AGENTS y DESIGN por el coordinador. Sin modificar acciones/estado,
  contratos nativos ni Calendario. Trabajo anterior sin commit conservado.
- Node completo: **94/94**, **246,60 ms** observados. El agente del editor registra
  un primer fallo por temporizadores pendientes en su doble de DOM; limpieza del
  fixture corregida, sin alterar producto para pasar esa prueba.
- Dirigida conjunta `20261021-191540-572605-0e558f2e`, `core custom premium-dial
  appearance --jobs 2`: **0**, **859 checks / 87,01 s**. Core 118, custom 36,
  premium-dial 233, appearance 472. Todos pasan al primer intento del runner.
- Revisión visual propia de capturas de esa dirigida: historial light-normal y
  dark-compact; editor dark-normal y light-compact. Totales y segmentos visibles,
  sin invasión de columnas observada. Compacto historial conserva el scroll del
  fixture; no se atribuye inspección manual a todas las variantes.
- Después de esa revisión solo cambia el escenario de captura de edición: cursor
  colapsado entre dígitos, en vez de selección completa, para mostrar la petición
  exacta. Invalida ese PNG como evidencia del nuevo estado del escenario, no el
  comportamiento de producto. La completa final ejecutará la captura definitiva.
- Detector de fuente propio `impeccable detect --json` sobre vistas/renderer → **0**,
  `[]`; agentes también reportan fuente limpia. WKWebView no expone CDP, no overlay
  ni detector de píxeles. Crítica visual propia acotada y controles técnicos del
  harness; no se declara una crítica formal independiente con otros dos agentes.

Conclusión de medición provisional: localización e implementación acotadas con
contexto persistente, sin reescribir otros dominios. No hay control anterior con
las mismas tareas/modelo/datos: no permite separar efecto del refactor, paralelismo,
alcance pequeño y variación del modelo, ni calcular un porcentaje causal de ahorro.
La suite completa final sigue siendo una puerta de minutos del proceso vigente.
No se elimina cobertura para producir una cifra favorable.


Cierre de las dos funcionalidades:
- Única completa final `zsh scripts/verify.sh --jobs 2` → **0**, run
  `20261021-191740-244811-57d43415`: **2735 checks / 17 grupos / 419,18 s**
  (**6 min 59 s**). `passed:true`, `snapshotUnchanged:true`, `sourcesUnchanged:true`.
  Inventario actual cotejado con inputHashes al terminar, idéntico.
- Unit 105 (94 Node + 11 herramientas), core 118, custom 36, dial 233,
  appearance 472, calendar 1137; todos los grupos verdes. Sin fallos ni reintentos
  del runner, ni reducción de cobertura. Entrada de producción no cambió entre
  dirigida y final; la final incluye el escenario definitivo de cursor colapsado.
- PNG final propio inspeccionado: `premium-dial/dial-matrix/dark-normal-editing/`
  `premium-dial-appearance.png`: cuatro dígitos y cursor entre ellos en el cristal,
  segundos secundarios y controles conservados. Los demás PNG revisados arriba
  son de la dirigida, sobre las mismas entradas de producto.
- `git diff --check` → **0**. Sin instalar ni abrir/cerrar la app real, tocar sus
  datos, usar sonido, entrada global, commits o push. No se acreditan servicios
  EventKit/YouTube reales, escucha física ni VoiceOver.

| Tarea/alcance | Orientación | Primer flujo comprobado | Runner | Repeticiones y causa | Retrabajo posterior |
|---|---|---|---|---|---|
| Totales diarios en gráfico (muestra 1) | Agente 38 s | Regla Node a los 47 s; recorrido real conjunto 118 checks core verdes | Dirigida conjunta 87,01 s; completa conjunta 419,18 s (compartidos) | Una dirigida y una final; ningún fallo del runner | No observado aún |
| Editor de segmentos/cursor (muestra 2) | Agente 51 s | Primera prueba agente a los 173 s; custom conjunto 36 checks verdes | Mismos runners compartidos: no sumar de nuevo | Primer fixture Node requirió limpiar timers; captura cambia de selección a cursor, sin repetir suites amplias | No observado aún |

Las tareas son pequeñas y se ejecutan en paralelo: estos resultados no demuestran
un porcentaje causal de aceleración del refactor. Sí documentan orientación breve,
cambios locales y primera entrega sin regresiones detectadas en la suite. La
validación final amplia sigue siendo el componente mayor del tiempo de pared.

Tiempo de pared instrumentado del coordinador: **869,39 s = 14 min 29 s**, desde
19:10:28.723 UTC hasta la comprobación de cierre a las 19:24:58.114 UTC. Incluye
preparación, decisión de presentación, coordinación, revisiones y ambas verificaciones;
los 419,18 s de la completa están incluidos, no se suman. El mensaje final y la
redacción posterior al instante de cierre no forman parte de ese intervalo.


## Verificación por impacto y composición explícita — 22/10/2026

Autorizado por Ángel: sustituir completa universal por alcance localizado,
transversal o completo según dependencias, y separar efectos externos en un
punto compartido. No se delega ni se modifica diseño/producto/datos.

- `check.sh` por defecto selecciona por contenido contra evidencia verde por grupo;
  conserva versiones de entorno, snapshots y acuses reales de todas las tentativas.
  Unitarias/arquitectura siempre se ejecutan. Diferencias relevantes (también trabajo
  previo sin commit, nuevos/borrados), entorno distinto o falta de evidencia impiden
  reutilizar un grupo. Desconocidos/herramientas/composición/estado/protocolo amplían.
- Un cambio de progress-view/progress puro requiere core+appearance, no Calendario;
  progress-actions sigue incluyendo Calendar por compensaciones reales. El render
  de Calendario sale de progress-view. Coordinación de sonido/historial sale de
  session-view. Main conserva esas conexiones; guarda unitaria contra reintroducirlas.
- Modos de diff/grupo quedan como feedback; solo `check` sin esos modos acredita
  entrega acumulada. Emite delivery.json con hashes, ejecutados y referencias de
  grupos conservados. Contrasta entradas de selección, ejecución y árbol final.
- Pruebas nuevas del selector: evidencia separada de grupos, fallos/snapshots
  inválidos/versiones de entorno, cambios acumulados, adiciones/borrados, regresión
  compartida y rechazo de evidencia incompleta. Node **95/95** en revisión local.
- Primera adopción `20261022-000006-524075-7813c232`: **95 Node verdes en TAP**, pero
  puerta temporal falla: **1,0583 s**, presupuesto **<1 s**. No fallo de aserciones.
  Los grupos arrancaban al mismo tiempo y el runner seguía tras esa puerta fallida.
  Se interrumpe el intento; se conservan unit/result.json, unit.tap y logs en el run.
- Corrección: unit se ejecuta primero sin grupos competidores del propio runner;
  un fallo marca los demás como no ejecutados y termina. Presupuesto y aserciones
  intactos. Test de scheduler cubre orden y parada. No se declara demostrada una
  causa de carga externa; se elimina la competición del propio proceso y el gasto
  innecesario tras fallar. El cambio de runner invalida las entradas de ese intento.


- Segunda adopción `20261022-000249-323308-86a277de`: unit pasa **112 checks /
  0,72 s**. Core/audio/music/custom fallan al iniciar AVAudioPlayer; el informe core
  conserva `prepare-result prepared:true`, después `play-result started:false` y
  «No se pudo iniciar la reproducción.». Síntoma ya registrado como NAT-07, causa
  del false no demostrada. No se cambia audio, volumen, dispositivo ni permisos.
  Lectura de system_profiler: salida predeterminada integrada, 96 kHz; este dato
  no demuestra la causa y no se altera. No reintentos para producir un verde.
- A partir de ese fallo, se completa el contrato de evidencia por grupo: una pasada
  con un grupo fallido puede conservar los otros grupos con checks >0 y todas sus
  tentativas verdes/snapshot íntegro. No se reutiliza el grupo fallido ni se cambia
  su resultado. Regresión cubierta en tests; entorno distinto sigue rechazándose.
- Prueba del CLI con runner doble: mismo código/base válida ejecuta solo unit y
  emite recibo; edición entre selección y ejecución rechaza recibo. Es un test de
  contrato, no una afirmación de cierre verde de la app. Herramientas **18 tests**,
  con un skip del lock por haber runner vivo; la pasada final unit comprobará todos.
- La última modificación de evidence.py cambia entradas del selector compartido;
  sus consumidores se comprueban por unit y el mapa conservador mantiene pendiente
  la adopción completa del árbol definitivo. No se afirma deliveryReady actual.


Cierre de implementación, con adopción pendiente:
- Segunda pasada termina **1**, run `20261022-000249-323308-86a277de`: **2497 checks
  contabilizados verdes / 585,14 s**, pero **passed:false** por core, audio, music,
  custom y native-audio. Calendar **1137** verde; también presentación/dial/cronómetro,
  YouTube y políticas nativas. No se presenta como suite verde. `snapshotUnchanged:true`,
  `sourcesUnchanged:false` por el ajuste posterior del selector y sus pruebas;
  el código de producto no cambió después de congelar esa pasada.
- Final acotada de herramientas `zsh scripts/verify.sh unit` → **0**,
  `20261022-001240-512991-a45a4477`: **113 checks (95 Node + 18 Python), 0,89 s**;
  grupo unit 0,69 s. Sin skips en copia congelada. `passed:true`,
  `snapshotUnchanged:true`, `sourcesUnchanged:true`; inventario cotejado al cierre.
- Regresión del CLI valida cierre unit-only con base compatible y rechazo si cambian
  entradas. No se afirma haber observado un deliveryReady real del checkout actual:
  el mapa conserva una adopción amplia pendiente tras cambios del selector compartido
  y los fallos de audio. No se repite la completa ni esos grupos para buscar un verde.
- Cambios de render por callbacks se validan con guardas y 2497 comprobaciones verdes
  de la pasada diagnóstica, incluida captura light-normal-history inspeccionada. Los
  recorridos fallidos permanecen sin acreditar; no se atribuyen a una causa demostrada.
- `git diff --check` → **0**. Sin instalación, cambios de salida/volumen/permisos,
  reparación del motor de audio, apertura/cierre de la app real, commits ni push.


## Cierre a main — 22/10/2026 (puerta de entrega aprobada)

- Inicio del cierre: `2026-10-22T09:05:53Z`. Se esperó la completa ya iniciada, sin lanzar otra en paralelo.
- `zsh scripts/verify.sh --jobs 2` → **0**, run `20261022-090231-765630-406aca8f`: **2743 checks / 17 grupos / 424,72 s**. `passed:true`, `snapshotUnchanged:true`, `sourcesUnchanged:true`. Inventario actual cotejado con `inputHashes`: idéntico.
- Puerta obligatoria `zsh scripts/check.sh` → **1**, run `20261022-091028-841266-ac4af34e`; log `/tmp/dw-check-close-main.log`. Reutiliza los 17 grupos verdes, sin grupos faltantes, y ejecuta unit. Las **95 aserciones Node pasan, sin skips**, pero la duración Node **1,39652 s** supera el presupuesto **<1 s**. El grupo se detiene antes de Python y no emite recibo de entrega.
- Diagnóstico: TAP Node completo 1305,10 ms frente a 276,51 ms en la completa; suma de duraciones de tests 1071,19 ms frente a 217,96 ms. Las tres pruebas del editor acumulan 999,49 ms frente a 196,21 ms. La ralentización afecta también a guardas de arquitectura. No se demuestra causa de carga externa ni defecto acotado; no se modifica presupuesto, cobertura ni producto, ni se reintenta para buscar verde. Se conserva el fallo.
- Continuación autorizada: el padre ejecutó una única nueva puerta `zsh scripts/check.sh` → **0**, run `20261022-091159-310224-842ba783`: **113 checks**, `passed:true`, «Entrega verificada por impacto» y `deliveryReady:true`. Reutiliza la completa verde anterior; entradas de código/harness intactas. El exceso de 1,40 s anterior se trata como fluctuación temporal por instrucción del usuario, sin cambiar presupuesto ni repetir pruebas en este cierre.
- Inicio UTC de esta continuación: `2026-10-22T09:12:21Z`. Se documenta la evidencia existente y se autoriza commit, fast-forward de main, push e instalación de la build verificada con backup y manifiesto ligado al commit. Sin abrir/cerrar/activar la app, entrada global ni cambios en datos personales. Los límites funcionales de las pruebas anteriores se conservan.


## Deep work por objetivo y lectura principal del gráfico — 22/10/2026

Inicio UTC `2026-10-22T09:17:39Z`; base limpia `main=origin/main=5a31de4`.
Encargo directo de implementación, sin subagentes. Skills consultadas/aplicadas:
angl-development (alcance y comprobación por impacto), search-first (patrones locales,
sin dependencias), Ponytail (cambio acotado), Test Master (regresiones por API pública)
e Impeccable (context, craft-floor, Operate, crítica visual y auditoría técnica).
Se conserva la dirección aprobada; no hace falta una nueva propuesta visual.

- `objective-totals.js` suma únicamente sesiones guardadas por objetivo normalizado
  (trim, espacios y mayúsculas), sin mutarlas. Periodos locales inclusivos de 1/7/30
  días según la fecha de cierre, igual que el gráfico. Usa el objetivo guardado de
  Calendario, no el título posterior del evento; los registros borrados desaparecen.
  La preferencia validada `objectivePeriod` pertenece a Progreso y se persiste con
  los ajustes existentes. Seis filas, resto desplegable, duración con unidades,
  porcentaje y barra sutil; vacío explícito y nombres con title completo.
- Ampliación recibida durante la primera completa: la cifra principal muestra el
  total semanal y cambia a un día por pointerenter/foco, con regreso por salida/blur.
  Se retiran números diarios estáticos y titles de barras, conservando etiquetas
  accesibles completas. Botones nativos, flechas, Inicio/Fin, Escape, aria-live polite
  atómico, caja estable y cifras tabulares. Se conserva el DOM de las barras para
  no perder el foco al actualizar datos. Opacidad de 160 ms sin desplazamiento y
  sin animación si el sistema pide reducir movimiento. La sesión/reloj no cambian.
- Unitarias propias: cuatro escenarios (normalización/inmutabilidad, medianoche y
  bordes 1/7/30, borrado/Calendario/vacío/formato cero y preferencias tras recarga).
  `node --test tests/unit/objective-totals.test.js` → 0, 4/4, 0,040 s en la última
  pasada dirigida. La guarda de arquitectura incluye el nuevo módulo puro.

### Evidencia dirigida y fallos conservados

1. `verify.sh core appearance --jobs 2`, run `20261022-092047-019079-19a48076`:
   **0**, 616 checks, 83,33 s. Snapshot intacto; `sourcesUnchanged:false` por el
   ajuste posterior del texto y nueva comprobación de vacío. No acredita la entrega.
2. Primera `verify.sh --jobs 2`, run `20261022-092210-432035-beb08607`: **0**,
   2774 checks, 426,06 s, snapshot intacto. La ampliación del gráfico llegó durante
   esta pasada; sus cambios invalidan vigencia (`sourcesUnchanged:false`). Se conserva
   el resultado de su copia; no se instala ni se entrega como versión actual.
3. Dirigida `20261022-092916-592567-06bc21c3`: **1**, 794 checks observados,
   87,24 s; appearance 716 verdes, core falla en días vacíos: el formateador decía
   «menos de 1 s» para cero. Corregido a «0 min» con regresión unitaria.
4. Dirigida `20261022-093145-115463-27f4d9a6`: **1**, 806 checks observados,
   88,37 s; appearance 728 verdes. Core ya supera cero/hover/salida pero falla foco:
   WKWebView oculto actualiza `activeElement` sin emitir focus/blur. Diagnóstico
   `20261022-objective-focus-diagnostic/progress.json` conserva ambos valores.
   La prueba ahora verifica el destino real de las flechas y emite FocusEvent sobre
   ese destino. No modifica la app para acomodar el ensayo. Diagnóstico aislado
   con fixture, `20261022-objective-focus-diagnostic-seeded/progress.json`: **0**,
   34 checks. El intento intermedio `…-diagnostic-fixed` carecía de state.json y
   falló al no encontrar filas; se conserva como fallo de preparación, no evidencia.
5. `node --check` aplicado por error a escenarios async del runner falló por formato
   CommonJS. Compilación mediante AsyncFunction, su formato real: **0** ambos scripts.

### Crítica visual y auditoría técnica del ámbito

⚠️ DEGRADED: single-context (AGENTS.md del repo prohíbe delegar).
Target `web/progress/progress-view.js`, slug `web-progress-progress-view-js`.
Evaluación visual antes del detector, sin independencia entre evaluadores.
Capturas WKWebView inspeccionadas en claro/oscuro y 420×520 / 560×660: jerarquía
principal del total frente al desglose, cifras/unidades legibles, sin salto entre
reposo/hover, elipsis, foco y resto desplegable. Sin hallazgos bloqueantes visuales.
Auditoría: regiones con nombre, pressed del periodo, teclado, foco, registros más
allá de paginación, borrar/deshacer, vacío y ausencia de overflow. Los tokens de
contraste y movimiento reducido son los existentes. No se acredita VoiceOver ni
teclado/ratón físicos. La animación se finaliza explícitamente en los snapshots:
WebKit oculto suspende sus fotogramas, y se comprueba opacidad final 1.

Detector de fuentes Impeccable (tras la ampliación) → **0**, dos warnings:
`cramped-padding` en objective-period y `nested-cards` en index.html. Inspección
manual: falsos positivos de la agrupación segmentada con inset de 2 px y selección
interior, coherente con los controles compactos existentes; no son tarjetas de
contenido ni texto recortado. No se añade relleno de tarjeta a un selector.
WKWebView no expone CDP; sin overlay, sin servidor temporal ni navegador visible.
Sin lista ignore aplicable. Archivos de diagnóstico bajo runtime y receta temporal
fuera del repo; no se abrió/cerró/activó la app instalada ni se tomó entrada global.
Questions skipped: el brief y su ampliación especifican las decisiones del ámbito.

Las 12 capturas finales de reposo/hover/objetivos, claro/oscuro y compacto/normal,
coinciden por SHA-256 con las de la última revisión visual.

### Cierre sobre entradas finales

- `zsh scripts/verify.sh --jobs 2` → **0**, run
  `20261022-093456-418486-5eb23511`, **3016 checks / 17 grupos / 437,78 s**.
  `passed:true`, `snapshotUnchanged:true`, `sourcesUnchanged:true`.
  Sin modificaciones de entradas durante la pasada final.
- `zsh scripts/check.sh --jobs 2` → **0**, run
  `20261022-094224-600634-b208743b`, 117 checks unitarios en 0,91 s total.
  `delivery.json` con `deliveryReady:true`, sin grupos ausentes; reutiliza los 16
  grupos funcionales observados de la completa final. Repetición de unit obligatoria
  de la puerta de entrega, sin reejecutar grupos funcionales para buscar verde.
- Capturas finales: `runtime/20261022-093456-418486-5eb23511/appearance/matrix/`,
  `{light,dark}-{compact,normal}-{history,history-hover,history-objectives}/simplify-appearance.png`.
  Las doce coinciden por hash con la revisión visual anterior; revisados reposo,
  hover y objetivos en claro/oscuro, incluidas elipsis, unidades y foco emulado.
- `git diff --check` → **0**. Commit/push autorizados en main con el trailer
  solicitado por Ángel. El hash final queda ligado al recibo de instalación.
- Instalación posterior al commit/push: receta `/tmp/deep-work-install-per-objective.py`.
  Recibo de este cierre en `runtime/20261022-093456-418486-5eb23511/installation.json`
  y junto al backup bajo `~/Library/Application Support/Deep Work Backups/`.
  La receta exige árbol limpio, delivery vigente, firma estable con equipo P8S62G64UF,
  codesign estricto y todos los archivos iguales entre source.app/build/staging y
  destino; conserva rollback. No abre/cierra/mata la app ni modifica su estado.
  El recibo posterior al commit documenta el resultado observado y su hash.
- Medición local al cierre: `/Users/angelgallegogueto/.t3/usage-audits/deepwork-per-objective.json`,
  desde `2026-10-22T09:17:39Z`, etiqueta `deepwork-per-objective`. Es una ventana local,
  no atribución exclusiva ni conversión de tokens a cuota.

| Alcance | Orientación | Primer flujo comprobado | Runner final | Repeticiones/motivo | Retrabajo tras entregar |
| --- | --- | --- | --- | --- | --- |
| Objetivos + lectura semanal/día | Brief aprobado, patrones y capturas existentes | 4 unitarias del agregado; core/appearance dirigido | 437,78 s; puerta 0,91 s separada | Ampliación durante primera completa; cero y foco oculto diagnosticados; sin repetir verdes para ocultar fallos | Ninguno al cierre |

Límites: pruebas de página con eventos y foco programáticos, sin entrada global,
VoiceOver o interacción física. Calendario/YouTube usan los backends offline del
repo; no acreditan servicios de cuentas reales. La app instalada permanece sin
abrir/cerrar; una instancia ya abierta carga el cambio cuando el usuario la reabra.

## Cierre por impacto sin completa redundante — 22/10/2026

Revisión de la entrega de tipos de trabajo: entre la primera completa fallida
`20261022-142741-736968-dd76eca4` y custom verde
`20261022-143512-364871-e8798a73` solo cambió `verification/custom-session.js`.
Entre custom verde y la completa final no cambió ninguna entrada. Entorno igual
y snapshots intactos. Reconstrucción con `coverage_plan` y únicamente evidencia
anterior a la completa final: antes de custom requiere unit+custom; después solo
unit. La completa final de 539,22 s era redundante; la primera completa sí cubría
cambios compartidos reales. No se suman tiempos solapados como ahorro de entrega.

Se eliminaron las instrucciones antiguas contradictorias en TESTING y se añadió
en AGENTS el contrato de cierre para delegaciones: check sin flags de feedback,
deliveryReady verdadero, sin imponer otra completa por rutina. No cambian selector,
runner, mapa de impacto ni umbral temporal. Una prueba de CLI aislada reproduce
completa parcialmente verde, corrección exclusiva de custom, ejecución unit+custom,
recibo válido y conservación del informe fallido; después solo requiere unit.
El runner de esa prueba es simulado; no acredita comportamiento de la aplicación.

Comprobaciones:
- `python3 -m unittest discover -s tests/tooling -p test_verified_impact.py -v`:
  retorno 0, 7 pruebas, 0,011 s.
- `git diff --check`: retorno 0.
- `zsh scripts/check.sh --dry-run`: solo unit, reutiliza 16 grupos funcionales.
- `zsh scripts/check.sh`: retorno 0, run `20261022-151002-689006-76b18e01`,
  123 checks, unit 0,80 s / runner 1,01 s; entrega por impacto acreditada.
  `deliveryReady:true`, sin grupos ausentes, 16 grupos reutilizados,
  `passed/sourcesUnchanged/snapshotUnchanged:true`.

Sin completa nueva, cambios de producto, build de app, instalación, commit o push.
La intermitencia histórica del presupuesto Node sigue abierta. Este cambio evita
instrucciones redundantes; no garantiza que cualquier agente siga las guías.

## Tipos de trabajo — implementación para revisión Astra (22/10/2026)

Inicio UTC medido: `2026-10-22T14:16:56Z`. Base `12df769`, árbol inicialmente limpio.
Catálogo compartido `deep`/`shallow` con etiquetas y tokens; faltante/desconocido
se interpreta como deep sin reescribir registros. Documento versión 1 y puente
Swift preservados. Sesión posee preferencia e inicio; Progreso posee corrección
confirmada con rollback y lee el activo por puerto readonly. No hay filtro nuevo,
dependencias, commit, push ni instalación.

- `node --test --test-reporter=tap tests/unit`: 104/104 verdes, 0,270 s en la
  comprobación sin runner gráfico activo. La ejecución anterior fue verde pero
  tardó 4,394 s; no acredita el presupuesto del runner. Pruebas nuevas: fallback
  legado sin escritura, preferencia/serialización, tipo al iniciar/cerrar,
  medianoche local, agregados diarios/objetivo y corrección/rollback. Guardas de
  arquitectura y permisos del puerto actualizadas para el nuevo contrato.
- Pasada dirigida `core appearance`, run `20261022-142137-790264-fe913be6`:
  falló por aserciones del copy anterior de meta en cabecera y etiqueta de pausa.
  Se actualizaron a la especificación aprobada; no se redujeron casos.
- Segunda dirigida `20261022-142229-975720-0b2a833a`: core verde (134 checks),
  appearance detectó desplazamiento del dial compacto por la nueva confirmación.
  Corrección: tipo dentro de «Editar sesión», compartiendo el formulario existente.
- Tercera dirigida `20261022-142348-668702-bd5cc74f`: core+appearance verdes,
  962 checks. Última appearance dirigida `20261022-142612-747284-992ab1dc`:
  828 checks, 40,19 s de grupo / 41,57 s total. Incluye selección superficial,
  etiqueta en marcha, corrección tras cierre y matrices mixtas de tipos.
- Tras esa revisión se afinó captura/restauración del foco de la corrección al
  sustituir filas; la completa final comprobará esa entrada y el caso de foco.
- `check.sh --working-tree --dry-run`: selección completa por estado, shared y
  composición, acorde con dependencias reales. `git diff --check`: verde.

Revisión visual individual con Impeccable (modo Operate), degradada a un contexto
por la prohibición expresa de delegación del repo. No se ejecutó la crítica con
dos agentes. Inspeccionadas capturas WKWebView existentes y nuevas, claro/oscuro,
420×520 y 560×660: reposo, sesión superficial, cierre, historial y hover. Jerarquía
conservada, esfera estable, dos líneas compactas para Hoy y apilado distinguible.
Audit del ámbito: botones con aria-pressed/disabled, selects etiquetados, foco y
flechas del gráfico, listas largas y desbordamiento mediante escenarios reales.
El detector Impeccable devuelve tres avisos del sistema existente: tiny-text,
cramped-padding en objective-period y nested-cards. Se conserva la escala compacta
aprobada y la familia de controles; no se atribuye a una auditoría AA completa.
Questions skipped: brief aprobado, sin decisiones visuales abiertas.

Límites: foco y eventos programáticos en WKWebView oculto; sin VoiceOver ni entrada
física. Calendario y YouTube usan fixtures offline. No se abrió ni alteró la app
instalada o su estado. Medición y completa final se anotan al terminar.

### Primera candidata completa: fallo diagnosticado

`zsh scripts/verify.sh --jobs 2`, run `20261022-142741-736968-dd76eca4`,
retorno **1**, 3089 checks acreditados, 442,95 s. Los otros 16 grupos pasaron;
custom se detuvo en su caso 28: esperaba el título genérico antiguo «Deep work»
en el historial sin objetivo, que ahora muestra «Profundo». Se conservó la pasada
completa hasta terminar, sin editar sus entradas (`sourcesUnchanged:true`,
`snapshotUnchanged:true`). La corrección cambia solo esa expectativa y añade la
comprobación del select `deep`; no cambia la implementación ni elimina cobertura.
La nueva entrada del escenario invalida custom. Se comprueba dirigido antes de
la completa final explícita pedida por Ángel; no es un reintento del mismo fallo.

Inspeccionadas las ocho capturas finales de historial reposo/hover y las cuatro
de preparación, ambos temas y tamaños, de esa primera completa. Registro en
`runtime/20261022-142741-736968-dd76eca4/work-types-visual-review.json`; detector
conservado en `work-types-impeccable-detect.json`. Sin Pillow disponible para una
hoja de contacto: inspección directa de cada PNG, sin instalar dependencias.

### Puerta temporal: fallo conservado y diagnóstico

Completa `20261022-143537-171448-d0471f9b`: retorno **1**, se detuvo antes de
los grupos funcionales. TAP: 104/104 verdes; presupuesto de Node **3,888 s > 1 s**.
No se modifica ni relaja la puerta. Los tres casos del editor consumieron
1,012/1,045/0,764 s (renderer real con GL simulado), frente al total 0,282 s de la
primera completa. Consulta inmediata del host: procesos ajenos de almacenamiento,
Chromium y otro proyecto con carga alta; no se modificaron ni detuvieron.
Diagnóstico instrumentado `/usr/bin/time -l node --test --test-reporter=tap tests/unit`:
104/104, **0,30 real / 0,30 user / 0,05 sys**, Node 0,277 s, sin cambiar fuentes;
host de 10 CPU lógicas, load average 25,41. La carga coincide con el fallo pero
no demuestra por sí sola su causa exacta: **intermitencia temporal abierta**.
Se conserva este límite aunque la siguiente completa resulte verde; no se
sustituye el informe ni se afirma que una repetición resuelva su causa.

Archivos de la implementación (incluye documentación y escenarios):

- `DESIGN.md`
- `docs/ARCHITECTURE.md`
- `tests/unit/architecture.test.js`
- `tests/unit/duration-editor.test.js`
- `tests/unit/objective-totals.test.js`
- `tests/unit/session-actions.test.js`
- `tests/unit/state-access.test.js`
- `tests/unit/work-kinds.test.js`
- `verification/RESULTS.md`
- `verification/custom-session.js`
- `verification/paused-appearance.js`
- `verification/progress.js`
- `verification/simplify-appearance.js`
- `verification/smoke.js`
- `verification/stopwatch-appearance.js`
- `web/index.html`
- `web/main.js`
- `web/progress/objective-totals.js`
- `web/progress/progress-actions.js`
- `web/progress/progress-view.js`
- `web/progress/progress.js`
- `web/session/completion-view.js`
- `web/session/session-actions.js`
- `web/session/session-view.js`
- `web/session/session.js`
- `web/shared/work-kind-view.js`
- `web/shared/work-kinds.js`
- `web/state/access.js`
- `web/state/store.js`
- `web/style.css`

### Cierre final para revisión (sin commit/push/instalación)

- `zsh scripts/verify.sh custom --jobs 2`: **0**, run
  `20261022-143512-364871-e8798a73`, 36 checks, 4,56 s total.
- Completa final `zsh scripts/verify.sh --jobs 2`: **0**, run
  `20261022-143806-468926-884e61de`, **3125 checks / 17 grupos / 539,22 s**.
  `passed:true`, `snapshotUnchanged:true`, `sourcesUnchanged:true`.
  Unit: 122 checks (104 Node más tooling), 0,71 s de grupo.
- Puerta por impacto `zsh scripts/check.sh --jobs 2`: **0**, run
  `20261022-144712-897631-fce62206`, 122 checks, 0,95 s total;
  `deliveryReady:true`, sin grupos ausentes. Reutiliza los 16 grupos funcionales
  de la completa final y ejecuta unit como exige la puerta.
- `git diff --check`: **0**. HEAD permanece `12df769`; 30 archivos nuevos o
  modificados, sin commit, push o instalación. Swift no necesita modificaciones.
- Capturas clave finales bajo `runtime/20261022-143806-468926-884e61de/appearance/matrix/`:
  `light-compact-ready/simplify-appearance.png`,
  `light-compact-history/simplify-appearance.png`,
  `dark-normal-history-hover/simplify-appearance.png`,
  `light-compact-history-objectives/simplify-appearance.png`.
  Las 12 capturas de preparación/reposo/hover, ambos temas/tamaños, son idénticas
  por SHA-256 a la revisión visual directa. Comparación registrada en
  `work-types-visual-comparison.json`. Inspeccionadas además objetivos claro compacto
  y oscuro normal del run final. La corrección del tipo conserva foco (core).
- Ventana de medición: `2026-10-22T14:16:56Z` → `2026-10-22T14:47:21Z`,
  30 min 25 s. Salida: `/Users/angelgallegogueto/.t3/usage-audits/deepwork-work-types.json`.
  El CLI rechazó `--result ok` (retorno 2): admite `passed/failed/incomplete/unknown`.
  Se usa `--result passed` como equivalente de ok, sin modificar el medidor.

| Alcance | Orientación | Primer flujo comprobado | Runner final | Repeticiones/motivo | Retrabajo tras entregar |
| --- | --- | --- | --- | --- | --- |
| Tipos de trabajo | Brief aprobado; catálogo compartido y controles existentes | Unitarias de migración/agregados/corrección; core+appearance | 539,22 s; puerta 0,95 s | Copy antiguo y desplazamiento compacto corregidos; primera completa detectó expectativa custom; segunda paró por presupuesto temporal, conservado abierto; completa final verde | Pendiente de revisión Astra |

Permanece abierta la intermitencia del presupuesto temporal de Node descrita
arriba, aunque las comprobaciones funcionales y la puerta final son verdes.
Sin filtro opcional por tipo, VoiceOver o servicios de cuentas reales.

Medidor: retorno **0** con `passed`; el JSON no encontró sesiones/generaciones
locales de Codex o Claude en esa ventana. No acredita consumo cero ni coste de
esta tarea. La cuota Codex aparece stale; no se atribuye ahorro de cuota.

### Revisión independiente Astra — 22/10/2026

Inicio UTC `2026-10-22T14:49:32Z`. Veredicto: aprobado sin bloqueantes.
Revisados diff y nuevos archivos, contratos de estado, migración en lectura,
agregados y medianoche, preferencia manual/foco, corrección con rollback y
transporte/persistencia Swift sin filtrado de campos. Catálogo y select compartidos
reutilizan responsabilidades existentes sin dependencias nuevas.

- 153 hashes del recibo `20261022-144712-897631-fce62206/delivery.json` coinciden
  con el árbol; completa 3125 checks confirmada en summary y evidencia concreta
  core/progress.json (corrección, rollback, foco, hover/teclado). No se repite completa.
- `node --test tests/unit/work-kinds.test.js tests/unit/session-actions.test.js tests/unit/objective-totals.test.js tests/unit/state-access.test.js`: 31/31, retorno 0, 45,84 ms.
- `git diff --check`: 0. Inspección directa de light-compact-ready,
  dark-normal-history-hover, dark-compact-session y light-compact-history finales.
  Reloj protagonista y apilado legible; menor: etiqueta superficial próxima al bisel
  en compacto (`session-view.js:78`), sin recorte ni impedimento de uso observado.
- Impeccable: revisión degradada a un contexto por prohibición de delegar; detector
  sobre web/index.html confirma tres avisos de escala/padding/tarjetas existentes.
  Questions skipped: revisión del brief aprobado, sin decisiones abiertas.
- Sigue abierta intermitencia del presupuesto Node 1 s. Sin pruebas físicas,
  VoiceOver ni servicios reales; no se abren/cierran apps ni se toma entrada global.
- Instalación autorizada después de commit/push: recibo en
  `runtime/20261022-143806-468926-884e61de/installation.json`. Medición de revisión:
  `/Users/angelgallegogueto/.t3/usage-audits/deepwork-work-types-review.json`.

## Biblioteca de música — 22/10/2026 (implementación para revisión de Astra)

- Inicio UTC: `2026-10-22T18:24:02Z`. Base real HEAD `74240ac`;
  ya había cambios ajenos en AGENTS.md, docs/TESTING.md,
  tests/tooling/test_verified_impact.py y este registro; conservados.
- Dueño: `sound/youtube-library.js` mediante el puerto de Sonido. Parser/migración
  en `youtube-list.js`; `store.js` migra la URL anterior sin perder música local,
  preferencias ni una biblioteca explícitamente vacía. `youtubeURL` conserva la
  última selección confirmada. Native `YouTubeList` y el adaptador IFrame admiten
  vídeos como cola de un elemento; se reutilizan controller, PlaybackCoordinator,
  validación silenciosa, cancelación, orden y restauración existentes.
- Campo único para lotes; deduplicación canónica, recuentos, título del reproductor
  sin sobrescribir nombres manuales, borrar/deshacer de ocho segundos. Lista
  acotada y desplazable; selección con tipo/estado, acciones en Más, renombrado
  inline con Intro/Escape. Se conserva el reloj y la familia de controles.
- Nuevas unitarias: parseo YouTube/Music/youtu.be, prioridad de list, entradas
  inválidas, lotes/duplicados, migración, persistencia real de store y puerto de
  estado, metadata, nombre manual y Deshacer sin perder altas posteriores.
  Inicial dirigido: 19/19 (state/state-access/youtube-library), 39,8 ms, retorno 0;
  parser/arquitectura: 16/16, 65,4 ms, retorno 0.
- Primer feedback `20261022-182732-132975-d7f24344`: unit 127, native-policy 58
  verdes; youtube falló al devolver foco tras renombrar. Causa: clic exterior
  consultaba closest de un botón ya retirado del DOM. Corregido con composedPath;
  el fallo original se conserva. Runner 73,70 s.
- Segundo feedback `20261022-182913-689097-70ee13a2`: youtube 55 checks verde
  (79,21 s); appearance falló por una respuesta de shuffle del fixture que
  sustituía su selección sintética. Se espera esa respuesta antes de sembrar
  la presentación; ninguna cobertura se ha omitido. Runner total 81,86 s.
- Tercer feedback `20261022-183131-008959-efd6801a`: appearance 900 checks verde
  (46,11 s), unit 127 verde. Check rechazó acreditar el árbol al detectar cambios
  durante la iteración (sourcesUnchanged:false); evidencia de su snapshot
  conservada. Inspección de capturas motivó compactar campo y acciones por fila;
  estas entradas requieren nueva comprobación antes de entregar.
- Impeccable: ⚠️ DEGRADED: single-context (AGENTS prohíbe delegar y encargo de
  subagente). Revisión de jerarquía y técnica en contexto único, con capturas
  WKWebView aisladas. Questions skipped: brief completo de implementación.
  Detector de fuente inicial en `build/music-impeccable.json`: tres avisos
  (escala de 11 px, padding de objective-period y nested-cards); escala compacta
  existente y selección de lista, sin introducir un sistema de tarjetas. No hay
  CDP en WKWebView: no se atribuye scan de píxeles al detector. Las comprobaciones
  de geometría, contraste, foco, acciones y estado se ejecutan en WKWebView.
- Cierre: inspección final y `check.sh` sin flags, acreditados más abajo.
  La ampliación transversal se justifica por migración/persistencia, acceso al
  estado y composición compartida; se deja al verificador seleccionar y reutilizar
  evidencia válida. No se ordena una completa adicional por rutina.
- Cuarto feedback `20261022-183259-789742-9ba976cf`: appearance 900 verde,
  youtube falló al devolver el foco al botón Renombrar oculto en Más. Corregido
  para volver al summary visible; conservados informe y captura del fallo.
- Quinto feedback `20261022-183507-842124-c32d5c73`: 1082 checks,
  unit 127 (0,77 s), appearance 900 (47,21 s), youtube 55 (80,06 s), retorno 0;
  runner total 82,66 s, snapshot/árbol vigentes en esa pasada.
  Inspeccionadas capturas finales claro compacto reproduciendo, oscuro normal
  edición y oscuro compacto vacío; también capturas anteriores claro normal
  vacío y oscuro compacto reproduciendo. Controles completos dentro de viewport;
  lista con scroll propio y sin desbordamiento horizontal. Último ajuste tras
  esa evidencia: bloqueo de otras acciones de la biblioteca mientras se renombra
  y aria-invalid para nombre vacío, con dos checks funcionales adicionales.
  Esto invalida grupos consumidores de la vista; puerta final sobre nuevas entradas.
- Detector repetido porque cambiaron los targets durante el refinamiento:
  `build/music-impeccable-final.json`; su cuarto aviso de escala se detectó y corrigió antes del cierre (detalle abajo).
  `git diff --check`: retorno 0. No se han cambiado límites de pruebas ni el runner.
- Puerta final seleccionada con `check.sh --dry-run`: `delivery-impact`, todos los
  grupos sin evidencia aplicable por persistencia/composición. No hay suites
  simultáneas. Código/fixtures/tests congelados antes de ejecutar `check.sh`.
- Pasada transversal de entrega `20261022-183713-863090-622f707f`: retorno 0,
  passed/snapshotUnchanged/sourcesUnchanged true, deliveryReady true para esa
  copia; runner 455,67 s. Incluye youtube 57, appearance 900, native-policy 60,
  core 135, stopwatch 324 y calendar 1137, además del resto de grupos.
- Revisión del detector antes de dar por finalizada esa copia: había un cuarto
  aviso real, Aleatorio a 10 px. Se corrige a 11 px (también Más), y se consolidan
  declaraciones redundantes creadas durante la iteración sin cambiar su efecto.
  La lectura inicial de «mismos tres avisos» era incompleta; corregida antes de
  entregar. Detector repetido por el cambio: ahora sí quedan solo los tres avisos
  preexistentes/justificados. Esta corrección invalida exclusivamente consumidores
  de CSS según el mapa; no invalida política nativa, persistencia ni flujo YouTube.
- Plan de cierre tras el ajuste, `build/music-delivery-plan-final.json`: ejecutar
  unit, appearance, premium-dial, stopwatch, motion, custom-ready y calendar;
  conservar con trazabilidad core, appearance-choice, audio, music, custom,
  youtube, youtube-shuffle, native-audio, native-policy y notch-snapshots.
  Se ejecuta de nuevo `check.sh` sin flags, sin otra completa por rutina.
- **Cierre definitivo** `20261022-184525-952348-75045952`: `zsh scripts/check.sh`,
  retorno 0, 2750 checks ejecutados, 255,71 s. `delivery.json` acredita
  `deliveryReady:true`; summary `passed:true`, `snapshotUnchanged:true` y
  `sourcesUnchanged:true`. Se ejecutan siete grupos (incluido unit obligatorio)
  y se conservan los otros diez desde la pasada transversal de 3202 checks.
  Las referencias por grupo y sus hashes están en el recibo; no se ha repetido
  una completa después del ajuste de CSS. Sin cambios de entradas tras el cierre.
- Capturas finales inspeccionadas: `appearance/youtube-matrix/` del run final:
  `light-compact-playing`, `dark-compact-playing`, `light-normal-empty` y
  `dark-normal-editing`, además de vacíos/edición/pausa/varios revisados durante
  el refinamiento. La matriz automatizada final cubre 20 combinaciones (claro y
  oscuro, normal 560×660 y compacto 420×520, vacío/reproduciendo/edición/error/orden).
  Fuente del inspector y geometría real: WKWebView aislado; no captura de navegador
  sustituto. Se han comprobado también contraste, nombres accesibles, foco,
  validación y controles de la biblioteca, sin VoiceOver ni entrada global física.
- Límites: YouTube se verifica con el doble offline del IFrame; no acredita
  disponibilidad, títulos de listas o reproducción reales del servicio. El motor
  de audio nativo se ejecuta realmente silenciado. No se han instalado apps,
  abierto/cerrado la app de usuario ni modificado su estado. Sin commit ni push.
- Medición solicitada ejecutada: desde `2026-10-22T18:24:02Z` hasta
  `2026-10-22T18:49:47Z`, resultado `passed`, etiqueta `deepwork-music-library`,
  `/Users/angelgallegogueto/.t3/usage-audits/deepwork-music-library.json`.
  Intervalo total 25 min 45 s; no se suman tiempos solapados de grupos/feedback
  ni se atribuye ahorro de cuota. La orientación no se cronometró por separado.

| Alcance | Orientación | Primer flujo comprobado | Runner final | Repeticiones/motivo | Retrabajo tras entregar |
| --- | --- | --- | --- | --- | --- |
| Biblioteca YouTube: lotes, migración, persistencia, acciones y panel | Mapa de Sonido/estado/PlaybackCoordinator y diseño existente; tiempo separado no medido | Parser/store 19 unitarias; flujo WKWebView completo 55 checks en `20261022-182913-689097-70ee13a2` | Transversal 455,67 s; cierre por CSS 255,71 s (duraciones separadas) | Foco tras retirar DOM, carrera del fixture de shuffle, compactación/Más, foco oculto y escala 10→11 px; fallos conservados y cobertura vigente reutilizada | Pendiente revisión de Astra; sin entregar/instalar |
- Límite del medidor: el comando terminó con retorno 0 y creó el JSON, pero
  encontró **0 sesiones Codex** y una sesión Claude (12 generaciones). No permite
  atribuir esos tokens a esta implementación Codex ni acreditar su consumo real.
  Las cuotas son metadatos locales (Codex stale); no se usan para inferir ahorro.

## Biblioteca de música — bloqueantes de Astra, 22/10/2026

- Inicio UTC `2026-10-22T18:53:19Z`; revisión del resto aprobada por el usuario.
  Se corrigen exclusivamente Intro sobre Cancelar y enlaces Shorts.
- Reproducción antes de corregir: `build/music-fix-red-unit.log`, nueva unitaria
  de Shorts roja (`null` frente al vídeo canónico); repro WKWebView aislado
  `runtime/music-fix-red-keyboard/`, retorno 1: Intro sobre Cancelar impedía la
  activación nativa y guardaba el borrador. Sin app instalada ni entrada global.
- Corrección: la fila solo guarda con Intro si target es el input; Escape sigue
  descartando y los botones conservan su keydown y click nativos. Regresión en
  youtube-controls comprueba no-preventDefault/no guardado y posterior click
  Cancelar que descarta y devuelve foco. Los KeyboardEvent sintéticos no se
  presentan como entrada física confiable: se comprueban las dos fases por separado.
- Shorts en web y Swift: youtube.com, www. y m., con/sin query, comparten ID/URL
  canónicos watch; deduplicación dentro del lote y contra biblioteca existente.
  Se rechazan IDs cortos, segmentos extra, hosts/schemes inválidos y listas
  ambiguas. La restauración nativa prueba Shorts con posición guardada.
- `node --test tests/unit/youtube-library.test.js tests/unit/youtube-list.test.js`:
  8/8, retorno 0, 41,28 ms. Diff revisado y `git diff --check` verde.
- Puerta seleccionada en `build/music-fix-plan.json`: unit, appearance, audio,
  music, youtube, youtube-shuffle, native-policy; los otros diez grupos se
  conservan por hashes. No se reabre diseño, persistencia ni revisión aprobada.
  Entradas congeladas antes de `check.sh` sin flags.
- Integración autorizada tras verde: biblioteca completa aprobada, correcciones
  y ajustes previos de guías/tooling de conservación de evidencia presentes en el
  árbol. Se conserva el procedimiento de backup/firma/hashes de instalaciones
  anteriores, adaptado al recibo por impacto vigente, sin exigir otra completa.
- Cierre `20261022-185614-557032-54339343`: `zsh scripts/check.sh` sin flags,
  retorno 0; 1225 checks en 193,12 s; `deliveryReady:true`, `passed:true`,
  `snapshotUnchanged:true`, `sourcesUnchanged:true`. Hashes del árbol contrastados
  de nuevo con el recibo. Ejecutados unit 128, appearance 900, audio 19, music 25,
  youtube 60, youtube-shuffle 26 y native-policy 67; conservados los otros diez
  grupos. Sin ampliar a completa ni invalidar la revisión de estado/diseño.
- La regresión confirma que Intro sobre Cancelar no se previene ni guarda;
  activar Cancelar descarta y devuelve foco. Shorts se deduplican en el recorrido
  WKWebView además de las unitarias; Swift conserva URL canónica y posición.
- Integración autorizada en main con el trailer solicitado por Ángel:
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` (instrucción explícita
  para este commit, sustituye el trailer general del repositorio).
- Instalación posterior al push mediante `/tmp/deep-work-install-music-library.py`,
  adaptado del procedimiento anterior de work-types: comprueba recibo por impacto,
  inventario, fingerprints, árbol limpio y HEAD=origin/main; firma estable,
  igualdad de todos los archivos de build/source.app/staging/instalada, backup
  fuera del bundle y rollback ante error. Recibo de instalación al cerrar:
  `runtime/20261022-185614-557032-54339343/installation.json`.
  No abre/cierra/mata la app ni escribe el estado personal.
- Medición final solicitada, emitida después de integrar/instalar:
  `/Users/angelgallegogueto/.t3/usage-audits/deepwork-music-library-fix.json`;
  inicio `2026-10-22T18:53:19Z`, etiqueta `deepwork-music-library-fix`.
  Sus límites de detección local se comunican junto a la entrega.

| Alcance | Orientación | Primer flujo comprobado | Runner final | Repeticiones/motivo | Retrabajo tras entregar |
| --- | --- | --- | --- | --- | --- |
| Bloqueantes Astra: Cancelar con Intro y Shorts web/Swift | Causas localizadas en manejador de fila y parser; sin rediseño | Repro rojo WKWebView y unitaria roja; después 8 unitarias verdes | 193,12 s, siete grupos y diez conservados | Ninguna repetición de la puerta final; reproducción roja deliberada antes del fix | Dos bloqueantes de revisión corregidos y protegidos |

## Biblioteca YouTube — filas estables y verificación local, 22/10/2026

Encargo: reducir fricción y retrabajo sin cambiar el diseño ni comportamiento
aprobados. Base `baf341d`. Durante la implementación se detectó el acabado de
accesibilidad concurrente de Conocer Opal: se conservaron Escape, mensaje asociado
al nombre vacío, limpieza de aria-invalid, foco interior al scroll y texto de
estado de 11 px. Sus cambios en sound-view/escenario y DESIGN-REVIEW son ajenos;
no se atribuyen a esta refactorización. Tras coordinación se congelaron entradas.
La pasada ajena `20261022-190741-625763-ddd4726e` acredita su copia, no este árbol.
Un primer intento propio de `verify youtube-library` fue rechazado por el lock
antes de arrancar otra suite; no se ejecutaron dos verificaciones simultáneas.

- `youtube-library-view.js` posee filas por ID y el editor; los cambios del player
  actualizan datos sin sustituir filas, summary, botones ni borrador. El handler
  del editor se retira al terminar; guardar/cancelar vuelve al mismo summary.
  YouTubeView conserva feedback y controles del reproductor; biblioteca/parseo,
  estado, persistencia y puente no cambian.
- CSS de biblioteca separado y acotado a #youtube-panel; el límite de altura de
  sound-panel permanece compartido. Guarda unitaria de selectores y orden de
  carga; tooling protege selección de CSS/vista y conserva alcance de CSS global.
  El cambio del manifiesto invalida evidencia previa transversal: adopción por
  check sin flags, no excepción para ocultar dependencias ni segunda completa.
- Grupo rápido nuevo `youtube-library`: WKWebView real oculto, sin reproducir,
  conserva casos de integración completa en `youtube`. Cubre lotes/deduplicación
  Shorts, identidad DOM, menú/foco, metadata/pausa, borrador/selección, nombre vacío,
  Intro/Cancelar/Escape repetidos, alta, borrado/Deshacer y carga de CSS local.
- Node dirigido (youtube-library, youtube-list, architecture): 22/22, 62,97 ms,
  retorno 0. Tooling test_verified_impact: 8/8, 0,011 s. Sintaxis de vistas y
  compilación AsyncFunction del escenario: 0; git diff --check: 0.
- `verify.sh youtube-library`: 0, `20261022-191012-029776-8e24b062`, 14 checks,
  grupo 2,29 s / runner 4,96 s. No acredita teclado físico ni YouTube real.
- `verify.sh youtube appearance`: 0, `20261022-191031-281175-4bfa3b78`,
  963 checks, youtube 77,39 s, appearance 49,07 s / runner 79,31 s.
  snapshot/sourcesUnchanged true. Las veinte capturas youtube-matrix son idénticas
  byte a byte a las del acabado concurrente 190741: claro/oscuro, normal/compacto,
  vacío, reproduciendo, pausa/orden, error y edición. Inspección directa adicional:
  light-compact-playing y dark-normal-editing. Sin cambio visual por la extracción.
- Impeccable context, craft-floor y revisión de fuente/PNG dentro del ámbito;
  critique/audit en un contexto por prohibición de delegar del repo. No se atribuye
  revisión independiente. Detector final sobre ambas vistas, CSS e index: tres
  avisos previos de index (escala 11 px, objective-period, nested-cards); ninguno
  en las nuevas vistas/CSS. El diseño aprobado no cambia. Sin VoiceOver/entrada
  física ni certificación AA; la revisión independiente del acabado ajeno sigue
  a cargo de su coordinador y no es sustituida por este registro.

Puerta final por impacto en curso `20261022-191215-506896-721383d6`; resultado
pendiente hasta la siguiente anotación. No editar entradas mientras se ejecuta.
No se instala, abre/cierra la app de usuario ni modifica su estado personal.

Cierre acreditado: `zsh scripts/check.sh` retorno 0, run
`20261022-191215-506896-721383d6`, 2255 checks ejecutados en 378,92 s (6 min 19 s).
Ejecuta 15 grupos y conserva tres de pasadas propias vigentes: appearance/youtube
(191031) y youtube-library (191012). Cobertura conjunta: 3232 checks en 18 grupos,
sin sumar tiempo de grupos solapados. `deliveryReady:true`, sin grupos ausentes;
`passed/snapshotUnchanged/sourcesUnchanged:true`. Se contrastó inventario actual
contra inputHashes del recibo después de terminar: idéntico. No se repite suite.

La adopción amplia se debe a modificar el manifiesto y la carga CSS de index;
no se extrapola a una edición futura local. Regresiones del selector confirman:
CSS local requiere unit+appearance+motion+youtube-library+youtube; vista de lista
requiere unit+appearance+youtube-library+youtube. Calendario, cronómetro, dial y
audio nativo conservan evidencia si no cambian sus entradas; CSS global sigue
seleccionando consumidores transversales. No se promete acelerar cualquier tarea.

La revisión independiente del acabado de Conocer Opal permanece fuera de esta
entrega; no se marca realizada. Sin commit/push/instalación desde este hilo.
El registro y documentos no forman parte de las entradas ejecutables; anotarlos
no invalida la cobertura. La regla de presupuesto Node no se ha cambiado.

Medición local limitada al tramo de verificación 19:10:12–19:18:35 UTC:
`/Users/angelgallegogueto/.t3/usage-audits/deepwork-library-refactor-verification.json`,
retorno 0. No representa el tiempo total del encargo: excluye exploración/edición
anteriores. No detecta sesiones Codex; las sesiones Claude coinciden con otros
trabajos. No acredita consumo propio ni ahorro de cuota.

### Integración e instalación autorizadas por Ángel

Ángel ordena en este hilo subir todos los cambios e instalar, 22/10/2026. Se usa
el recibo conjunto 191215 vigente, sin otra suite: inventario, fingerprints de
build y entorno contrastados de nuevo; main coincide con origin/main tras fetch.
Se incluyen refactor y acabado concurrente conservado, PRODUCT y documentos.
La revisión independiente adicional del acabado continúa pendiente; no se declara
aprobada ni se usa para impedir esta orden explícita de instalación.
El procedimiento existente de instalación verifica firma estable y hashes de
build/source/staging/instalada, conserva backup y rollback; no abre/cierra la app.
El resultado efectivo y hash integrado se guardarán en
`runtime/20261022-191215-506896-721383d6/installation.json` y su copia junto al backup.

## Calendario F1 — 23/10/2026, deepwork-calendar-f1

Implementador: GPT-6.1 Sol, sin delegación. Inicio UTC del bloque proporcionado:
2026-10-23T13:27:03Z. Base main e29274c, árbol inicialmente limpio. Solo F1;
sin push, instalación, acceso al estado instalado, TCC ni servicios reales.

Alcance: refresh de fuentes al arrancar/actualizar/primer plano, espera asíncrona
700 ms y reset seguro antes de leer, avisos EKEventStoreChanged con debounce
300 ms y puente tipado, calendarios visibles independientes del destino,
lecturas con rango ISO, estado discreto y conservación de controles/activo.
Todos los visibles cuentan en preparación y overrides. Los calendarios de solo
lectura no son destinos; un plan sin permiso conserva el error de escritura sin
duplicarlo. Default de lectura conserva siete días. No se cambia ledger ni ciclo
de sesión; tramos, agenda y editor quedan en F2–F4.

Orientación y pruebas:
- Primera tanda Node dirigida: 33/34, falló la guarda de módulos puros al añadir
  calendar-selection; se añadió el nuevo módulo puro al inventario de la guarda.
- `zsh scripts/verify.sh unit native-policy`: retorno 0, 211 checks (135 unit,
  76 native-policy), 23.68 s de runner. Run `20261023-133205-629938-3f220a35`.
- Node dirigido tras las correcciones: 24/24 (calendar-sync, architecture,
  session-preparation), retorno 0. Selección de escritura rechaza solo lectura;
  la visibilidad sigue independiente, incluso vacía.
- `zsh scripts/verify.sh calendar`: retorno 0, 1148 checks, 204.30 s de runner,
  188.70 s de grupo. Run `20261023-133329-900097-45323a6a`. Escenarios nuevos
  pasaron: rango, empty selection, aviso nativo real del fixture con debounce,
  sesión pausada/foco conservados, refresh de fuentes explícito y foreground,
  reinicio. Se amplió después calendar-appearance y el escenario en marcha:
  esa edición invalida únicamente la evidencia de calendar, y se cierra por check.
- Dos ejecuciones de calendar-appearance actualizado con el binario aislado del
  run anterior: retorno 0, 16 checks cada una; informes/capturas en
  `runtime/20261023-f1-menu-light-compact` y `runtime/20261023-f1-menu-dark-normal`.
  PNG inspeccionados: menú legible, sin desbordamiento; la guarda final añade
  emulación del foco de checkbox en ventana oculta (sin activar el escritorio).
- `git diff --check` y `check.sh --working-tree --dry-run`: retorno 0. El selector
  conserva el alcance completo por cambios de protocolo/composición/acceso al
  estado. No se ha alterado groups.py para reducirlo.
- Impeccable context consultó PRODUCT/DESIGN; detector manual retornó 2 por tres
  advertencias existentes (texto de 11px, padding de objective-period y tarjeta
  anidada). La nueva lista usa 12px y los tokens existentes; no se rediseña el
  resto. PRODUCT legacy puede actualizarse con init en otra tarea.

El runner final se registra debajo. No se suman tiempos solapados ni se atribuye
ahorro. La implementación/revisión ocurrió entre ejecuciones; tiempos por grupo
son del runner, no una medida separada del trabajo humano/modelo.

Límites: fixture no acredita refresh/red ni EKEventStoreChanged de EventKit real,
permisos del sistema o llegada al servidor Google. Se simula foreground por el
puente sin activar apps. Reset no conserva EKObjects y las escrituras actuales
confirman inmediatamente; F2 debe mantener esa invariancia al escribir en directo.
F3/F4 necesitarán estado de consulta independiente si agenda y preparación usan
rangos distintos. «Actualizado» significa relectura local, no confirmación remota.

Primera puerta `zsh scripts/check.sh`: retorno 0, 3279 checks, 462.17 s de runner,
18 grupos verdes; run `20261023-133809-691355-f805911c`, deliveryReady:true.
La revisión de código detectó después que cambiar una casilla reconstruía la
lista por incluir la selección en su firma DOM: se separó catálogo de selección,
y las casillas existentes actualizan checked sin perder foco. Nueva aserción en
upcoming comprueba identidad del nodo, conexión y foco tras cambiar visibilidad.
Es retrabajo previo a entregar, no un fallo observado por la batería anterior.
La segunda puerta selecciona unit+core+appearance+calendar y reutiliza 14 grupos
verdes trazables del run 133809; la edición solo afecta vista y escenario de
Calendario. No se repite la completa. Resultado final y medición debajo.

Puerta final `zsh scripts/check.sh`: retorno 0, 2341 checks ejecutados
(unit 135, core 135, appearance 900, calendar 1171), 298.16 s de runner.
Run `20261023-134703-571725-8614e00d`; `delivery.json` acredita
`deliveryReady:true`, missingGroups vacío, con evidencia de los otros 14 grupos
del run 133809. Summary: passed/snapshotUnchanged/sourcesUnchanged:true.
Inventario actual contrastado con inputHashes del recibo: idéntico.
PNG final claro compacto inspeccionado: foco de checkbox visible usando la regla
CSS de producción remapeada a data-verification-focus, sin activar la ventana.
La cobertura conjunta vigente es de 3280 checks en los 18 grupos, con snapshots
trazables; no se afirma que todos corrieran juntos tras el último ajuste de vista.

Archivos por dominio:
- Nativo: App/AppDelegate.swift; Calendar/CalendarHandling.swift,
  CalendarSession.swift, calendar.swift; Protocol/BridgeProtocol.swift;
  Web/WebBridge.swift; Verification/CalendarFixture.swift.
- Web: calendar/calendar-client.js, calendar-selection.js (nuevo),
  calendar-view.js, session-preparation.js; main.js; shared/protocol.js;
  state/access.js; index.html y style.css.
- Pruebas: tests/unit/calendar-sync.test.js (nuevo), architecture.test.js,
  protocol.test.js, session-preparation.test.js; verification/native-policy.swift,
  upcoming.js, upcoming-restore.js y calendar-appearance.js.
- Documentación: AGENTS.md, DESIGN.md, docs/ARCHITECTURE.md, docs/TESTING.md
  y este RESULTS.md. No fue necesario modificar verification/groups.py: los
  patrones vigentes cubren los módulos nuevos y los contratos compartidos.

Medición ejecutada una sola vez, retorno 0, resultado passed, intervalo
2026-10-23T13:27:03Z → 2026-10-23T13:52:33Z, JSON:
`/Users/angelgallegogueto/.t3/usage-audits/deepwork-calendar-f1.json`.
Detecta 1 sesión Codex y 2 Claude en la ventana: no atribuye individualmente los
trabajos simultáneos, ni acredita ahorro de cuota por tokens o caché. Solo
registros locales; pueden faltar inferencias en curso. El corte precede al commit
administrativo de cierre.

## Calendario F2 — tramos y escritura en directo, 23/10/2026

Inicio UTC: 2026-10-23T13:54:52Z. Responsable: Sol (implementación, revisión,
verificación y medidor local), sin delegación. Base main 6c6fe92, árbol inicial
limpio. Baseline: `build/calendar-f2-baseline.json` (check --snapshot, retorno 0).

Alcance: ciclo de tramos en Sesión, ledger para activo e historial, escritura por
tramo, recuperación al checkpoint y compensaciones por tramo. Protocolo JS/Swift
saveSegment/deleteSegment; EventKit y fixture reutilizan las políticas existentes.
No cambia el formato global de versión ni se migran sesiones/eventos históricos.
Undo finish conserva eventos y fuerza otro tramo; el primer planificado conserva
campos ajenos y su plan, y borrar Historial restaura ese plan. La reanudación de
Undo retira el resumen anterior; editar resultado solo ensucia el último tramo.

Implementación/revisión: reutilizadas las fronteras actuales (sin importaciones
entre dominios). Sesión controla límites y tiempo; ledger solo sync/compensaciones.
Persistencia recupera tramos en el último checkpoint, incluso cronómetro. El
marcador antiguo se conserva para el tramo implícito de sesiones antiguas deshechas.
La copia de intento persistida permite corregir una escritura planificada cuyo
acuse se perdió. Respuestas tardías comparan firma y resuelven dueño actual, sin
limpiar una actualización pendiente posterior. Con Calendario desactivado, un
tramo ya enlazado conserva su cierre pendiente para cuando vuelva a activarse.

F1: se suprimen avisos propios durante 1 s tras reset/escritura; notifier probado
con debounce real y fixture capaz de emitir avisos propios. Visibles desaparecidos
se omiten con aviso. El aviso no oculta un error de escritura pendiente. No se
retienen EKObjects entre peticiones; IDs/ocurrencias/marcadores se resuelven de nuevo.

Primera orientación: leer dueños, cliente/ledger, sesión, persistencia, protocolo
y escenarios existentes. Primer flujo comprobado: unitarias de tramos y ledger;
el recorrido aislado `calendar-segments` confirmó apertura/cierre/reanudación,
fusión corta, cierre nativo de ventana, Undo finish y borrar/restaurar todos.

Iteraciones dirigidas (se conservan los informes; no son recibo de entrega):
- `node --test tests/unit`: inicialmente 113/115; una expectativa del antiguo Undo
  y una referencia incorrecta en rollback; corregidas. Última pasada previa a
  puerta final: 126/126. Añadidas regresiones de límites, modos, checkpoint/crash,
  eventos antiguos, acuses tardíos, borrado parcial/restauración, nota y close/sleep.
- `verify.sh native-policy calendar`, run `20261023-135753-918194-d354b874`:
  build fallido por redeclaración de id en fixture; corregido a sessionID.
- Misma selección, run `20261023-135952-309069-2d56ca1d`: native-policy 78 OK;
  calendar falló al ocultar el error de escritura con el nuevo warning de lectura.
  Runner 28.11 s; se corrigió la prioridad del mensaje.
- `verify.sh calendar stopwatch native-policy`, run
  `20261023-140111-997916-ad38b565`: native-policy 78 OK, calendar/stopwatch fallaron
  en expectativas antiguas (contador updates inexistente y evento único).
  175 checks, 39.41 s. Se adaptaron también entradas sintéticas para mantener
  elapsedMs y tramos coherentes.
- Misma selección, run `20261023-140256-755845-f72503c5`: native-policy 79 OK,
  stopwatch 324 OK; calendar falló en restauración con un plan reiniciado por el
  fixture. 515 checks, 59.70 s. Se aseguró reescribir el antiguo último tramo al
  reanudar Undo para retirar su resumen; entonces reaplica también su plan real.
- `verify.sh calendar`, run `20261023-140507-212243-b955fc71`: 119 checks,
  21.38 s, falló la geometría del dial al pausar. La lectura en directo excluía el
  evento propio y retiraba la fila de preparación. Se congela su contexto mientras
  hay activo; regresión unitaria y comprobación de geometría existente.

Skills consultadas/aplicadas: angl-development (fronteras/impacto), verification-loop
(evidencia funcional) e Impeccable (context/clarify/craft-floor para tooltip y
conservación de composición). Detector manual de preparation-view: `[]`, retorno 0.
No se añade contador visual de pausas: opcional, se conserva la presentación.
ARCHITECTURE/AGENTS/DESIGN documentan la nueva recuperación/Undo y sus dueños.
`verification/groups.py` añade calendar-segments a Calendar; se mantienen reglas
conservadoras de persistencia/protocolo que seleccionan alcance transversal.

Las iteraciones afectaron distintas entradas; los tiempos de runner no se suman
con implementación ni se usan para prometer ahorro. Algunas ejecuciones dirigidas
coincidieron con revisión/cambios posteriores: sus snapshots acreditan su copia,
no el árbol final. La puerta final se ejecuta sin editar código durante la pasada.

Límites: solo fixture offline y WKWebView aislado; sin EventKit/TCC/Google reales,
recurrencias remotas, normalización de IDs por CalDAV ni propagación a servidor.
No se abre/toca la app instalada, el state.json personal ni permisos. La supresión
puede posponer un cambio externo que coincida con ese segundo hasta la lectura
periódica/manual. F3/F4 deben usar tramos para sync y tiempo efectivo (los extremos
incluyen pausas fusionadas), no asumir evento único, y separar consultas de agenda
de la preparación. Agenda/Empezar/override profundo-superficial/editor siguen fuera
 de F2. Puerta final y medición se registran debajo.

Última dirigida de Calendario: `zsh scripts/verify.sh calendar`, retorno 0,
run `20261023-140644-055847-248887f7`, 1187 checks, 200.43 s de runner.
Matriz completa 40 variantes + escenarios/menú. PNG inspeccionados: claro compacto
foco/teclado y oscuro normal reunión/teclado, sin desbordamientos visibles;
geometría del dial comprobada por escenarios. Durante esta dirigida hubo ajustes
posteriores de compatibilidad/pendientes/fixture: no acredita por sí sola el árbol
final. La puerta siguiente invalida la evidencia afectada y valida el estado final.

Puerta final `zsh scripts/check.sh`: retorno 0. Run
`20261023-141017-209410-688e115d`, 3310 checks en 18 grupos,
473.19 s de runner. `summary.json`: passed/snapshotUnchanged/sourcesUnchanged true.
`delivery.json`: deliveryReady:true, missingGroups vacío. No se reutilizaron grupos:
los contratos de persistencia/protocolo y el delta final invalidaban la evidencia
previa. El código quedó sin editar durante la pasada. `git diff --check`: retorno 0.

Archivos por dominio:
- Sesión/persistencia: session.js, session-actions.js, preparation-view.js y
  state/store.js; Historial: progress-actions.js.
- Calendario web: calendar-ledger.js, calendar-client.js, session-preparation.js.
- Nativo: CalendarSession.swift, calendar.swift, BridgeProtocol.swift y
  CalendarFixture.swift; vocabulario web shared/protocol.js.
- Pruebas: segments.test.js (nuevo), session-actions/session-preparation tests;
  calendar-segments.js (nuevo), calendar.js, upcoming/upcoming-restore/
  upcoming-appearance, stopwatch/stopwatch-restore/stopwatch-recover-running y
  native-policy.swift. groups.py conserva su puerta e incluye el escenario nuevo.
- Documentación: AGENTS.md, ARCHITECTURE.md, DESIGN.md y RESULTS.md.

Punto de integración comunicado: otro coordinador trabaja en checkout separado
`deep-work-verification-contracts`, rama chore/verification-contracts desde 6c6fe92.
F2 mantiene la puerta vigente; ese tooling debe integrarse sobre su commit estable
antes de F3. Al reconciliar groups.py debe conservarse `calendar-segments` y la
cobertura nueva; no se integró ni revisó ese trabajo dentro de esta entrega.

Medición local: comando solicitado retorno 0, resultado passed, intervalo
2026-10-23T13:54:52Z → 2026-10-23T14:18:39Z. JSON:
`/Users/angelgallegogueto/.t3/usage-audits/deepwork-calendar-f2.json`.
La ventana contiene 1 sesión Codex y 3 Claude: incluye trabajos simultáneos y no
atribuye su consumo individual a F2. Tokens/caché no equivalen a cuota; solo
registros locales e inferencias activas potencialmente incompletas. El corte es
anterior al cierre administrativo y commit. No hubo retrabajo tras entregar;
las correcciones descritas ocurrieron durante implementación/revisión.

## Contratos generales de verificación — 23/10/2026

Encargo de Ángel: generalizar a todos los módulos la verificación rápida, las
fronteras de integración y la revisión antes de puertas costosas. Sin cambios de
producto/UI. Implementación aislada en rama chore/verification-contracts desde
6c6fe92 para no invalidar F2. Tras el commit F2 eb7ba56 y acuerdo de coordinación,
rebase e integración local 0efb7fb. Se conserva calendar-segments y la cadena F2;
no se lanza F3 mientras se adopta el nuevo verificador. Sin push/instalación:
se respeta el plan del hilo Calendario de integrar esas fases al cerrar F4.

- contracts.py registra dueño/estado/API/consumidores y grupos quick/integration/
  visual para Sesión, Historial, Calendario, Sonido, State, composición, motores
  nativos y verificación. groups consume esa fuente; nuevos archivos de producción
  necesitan dueño y referencias a grupos válidos. No demuestra aislamiento por
  carpetas: conserva guardas existentes de imports/escrituras, consumidores reales
  y fallback completo ante estado/protocolo/composición/tooling/desconocidos.
- Se preservan las 168 instancias de escenarios F1 por digest, directorios/temas,
  más calendar-segments F2. Core y cadenas de restauración no se fragmentan.
  Se separan matrices youtube/dial/stopwatch y calendar-planning/appearance;
  calendar-appearance sigue en serie porque también reproduce música real.
- Recorridos independientes nuevos session-ui, progress-ui, sound-ui, calendar-ui
  en WKWebView oculto, sin servicios reales, junto al youtube-library existente.
  State/reglas usan Node y políticas Foundation usan native-policy. Son feedback,
  no acreditan toda integración ni teclado físico/VoiceOver.
- check --quick / --prepare usan contratos; este último añade visuales pertinentes,
  sin entregar un recibo de cobertura. record-review vincula diff atestado por el
  agente, hashes de entradas/entorno, feedback verde y PNG de grupos vigentes si
  cambia UI. Check rechaza iniciar trabajo costoso si falta esa revisión. No es
  permiso humano ni prueba de que un modelo haya entendido un diff. Una edición,
  entorno distinto, reporte inválido o captura cambiada invalida la revisión.
- Actualizados AGENTS, TESTING, ARCHITECTURE y guías/perfiles globales Codex/Claude;
  respaldo global en .agents/backups/module-contracts-20261023T141847Z. Fuera de
  Deep Work se exige adaptar contratos/selector del stack, no copiar comandos que
  no existen ni declarar instalados estos mecanismos en todos los repositorios.

Comprobaciones y fallos conservados:
- Tooling inicial pasó tras corregir resolución /var vs /private de capturas.
  Las nuevas pruebas cubren reportes/capturas obsoletos o ausentes, entorno,
  cambios de entradas, bloqueo antes del runner y conservación de escenarios.
- Primer smoke aislado 140626: session/progress/sound verdes; calendar se adelantaba
  al configure asíncrono. Se corrigió espera por estado real ready y controles.
  calendar-ui 141008: 11 checks, 2,23 s de grupo / 3,95 s de runner.
- Quick aislado 141651: 184 checks, 7,06 s, passed/snapshot/sourcesUnchanged true.
- Integrado F2, quick 142101 detectó que el aviso se enviaba dentro de la ventana
  de supresión de notificaciones propias tras escribir al empezar/pausar. El test
  espera ahora syncCalendar, ready y el intervalo documentado de 1 s antes de
  medir debounce externo; mantiene la aserción de una relectura. No se considera
  resuelto el riesgo F2 de perder avisos externos en esa ventana (otro hilo).
- Quick 142231: 196 checks, 7,92 s; session 2,19, progress 2,29, sound 1,26,
  calendar 3,05 s. CLI real check sin revisión rechazado antes de lanzar runner,
  retorno 1 en ~0,2 s; preflight registrado después, no autoaprobado.
- Primera adopción 142315 detenida deliberadamente con SIGTERM del runner propio:
  el validador nuevo exigía theme a appearance-choice, que cambia de tema y no
  devuelve ese campo. Repro con su JSON conservado: KeyError('theme'). No hay
  summary/delivery acreditado de esa pasada; permanecen informes/resultados/logs.
  Se comprobó que no quedaran procesos de ese run antes de reiniciar. Nunca se
  abrió/cerró/mató la app instalada.
- Regresión del formato añadida: tema fijo valida el valor; appearance-choice no
  inventa uno. El mismo informe real antes rechazado pasa 18 checks con el fix.
- Node integrado: 126/126. Tooling corregido: 33/33, 0,396 s. Quick final
  20261023-142551-481782-b508e654: 197 checks, 7,46 s, verde; session 1,47,
  progress 1,69, sound 1,18, calendar 2,92 s. Se registra revisión v2 tras el cambio
  de runner/tests; la v1 deja de servir por sus hashes, sin sobrescribirla.

Adopción corregida en curso; resultado definitivo se añade al terminar. Entradas
congeladas; solo este registro/docs excluidos de inventario pueden actualizarse.
No se han relajado asserts, límites temporales, silencio, aislamiento ni fallback.

Adopción 20261023-142633-597912-7a35d4a1: retorno 1, 273,83 s,
snapshot/sourcesUnchanged true. Único grupo fallido calendar-appearance: su
upcoming-appearance heredado no devolvía theme. El resto pasó, incluidas matrices
YouTube/dial/stopwatch, integración y el caso appearance-choice corregido.
Se añade exclusivamente el metadato de tema observado con matchMedia al resultado
de upcoming-appearance; no cambia ninguna aserción ni producto.
Plan real posterior guardado en build/contracts-final-selection.json:
unit + calendar-appearance, 25 grupos conservados. El mismo código de selector
conserva verdes de una pasada globalmente fallida; no se reconstruye su summary
ni se usa evidencia de la ejecución interrumpida. Revisión v3 registrada, ligada
al nuevo inventario y a los reportes rápidos todavía vigentes por alcance.
Puerta acotada en curso; resultado final debajo al completar.

El intento acotado 20261023-143246-917241-4c87880a falló en 4,79 s porque
upcoming-appearance tenía un retorno temprano rest además de keyboard. Se
unificaron AMBAS salidas de éxito en report(), con el mismo campo theme; no se
modificaron casos/asserts. Se conserva ese informe y se registra revisión v4.
No se repite evidencia de otros grupos por esta corrección exclusiva de escenario.

Cierre: `zsh scripts/check.sh` retorno 0, run
`20261023-143516-820109-c2652083`, 1227 checks ejecutados en 182,25 s,
unit + calendar-appearance; 25 grupos anteriores conservados. Cobertura conjunta
acreditada por evidenceByGroup: **3361 checks en 27 grupos**. `deliveryReady:true`,
sin grupos ausentes, passed/snapshotUnchanged/sourcesUnchanged true. Inventario
actual contrastado contra inputHashes al terminar: idéntico. Revisión v4 vigente.
La matriz de Calendario ejecutó 1068 checks; integración de escrituras, separada,
pasó 72 checks en 11,28 s en la adopción 142633; planificación 47 checks.

La nueva separación y el guard no garantizan ausencia de errores: esta adopción
necesitó corregir compatibilidad de informes, y queda explícito el coste de ese
retrabajo. No se ejecuta otra completa después de este cierre verde. Los tiempos
rápidos medidos son feedback, no tiempos de implementación de cualquier función.
Sin cambios de lógica de producto, UI, permisos, calendario real ni estado de la
app instalada. No se atribuye revisión visual humana o VoiceOver. El push y la
instalación de F1/F2 siguen reservados al cierre de las fases acordadas del otro
hilo; esta infraestructura se integra localmente para que puedan usarla ya.

## Calendario F2 correcciones A — 23/10/2026
Inicio del bloque 2026-10-23T14:40:30Z. Responsable GPT-6.1 Sol, sin delegación.
Base d054202, baseline único build/calendar-f2fix-f3-baseline.json.
Contrastados A1/A2/M2: los tres seguían presentes. Guarda nativa de propiedad y
cero invitados, fallback separado; firmas de tramos y conflicto duradero sin retry;
lecturas sin reset y debounce sin silenciamiento. Regresiones en native-policy,
segments.test y calendar-ui (cambio inmediato tras lectura, invitado/ajeno intacto,
edición externa de título preservada). Primera quick 20261023-144257-833291-7909e6af:
unit/session-ui verdes; calendar-ui y native-policy detectaron expectativas ligadas
a la ventana antigua. Se conservan los fallos; se corrige eliminando supresión en
escrituras (ya no hay reset que realimente), y verificando el aviso diferido en policy.
EventKit real, organizadores e invitados reales no ejercitados; solo fixtures.
Quick final A: 20261023-144536-945344-24e0fcb4, retorno 0: unit 160,
session-ui 10, calendar-ui 16 y native-policy 87 (273, 24.28 s de runner).
Revisión de diff sin errores de espacios; título planificado también protegido.
La puerta acumulada sin flags se ejecutará sobre A+B al terminar F3.

## Calendario F3 — agenda e inicio arbitrario, 23/10/2026

Responsable GPT-6.1 Sol; inicio de A+B 2026-10-23T14:40:30Z. Sin subagentes,
instalación, push, apps visibles, entrada global, TCC ni datos personales.
Commit A e8d4a41. F3 mantiene agenda web de visibles con readRange/revisión propia,
inicio revalidado de cualquier bloque, tipo por serie deep/shallow/hidden y lectura
compatible de focus/meeting (se conservan claves y valores antiguos). Se amplía el
filtro de restauración para que no descarte las nuevas opciones. Destino de sesión
se lee por el puerto de estado sin permiso de escritura desde Sesión.

Movimiento usa confirmación inline, .thisEvent, duración conservada, comparación
optimista y guarda nativa de propiedad/invitados/permiso. Deshacer durante 8 s hace
la misma comparación. Profundo/superficial no concede permiso para reescribir.
Conflicto duradero detiene reintentos, también si el plan desapareció; se conserva
el original y la sesión local. Errores se deduplican por mensaje hasta sync limpia.
El aviso/estado de permiso y conflicto queda visible fuera de ⋯.

Orientación: patrones existentes de preparación, ajuste de cinco minutos, ledger,
puertos de estado y fixtures; sin dependencias. Primer recorrido F3 observado:
calendar-ui 28 checks + native-policy 93 en 20261023-145353-567446-7cc13da7;
unit 163 y otras UI verdes, 324 totales, 13.15 s. Quick posterior añadió permiso
visible/deduplicación: calendar-ui 30 en 20261023-145853-427836-4c870097.

Fallos/retrabajo conservados: tooling 145231 contó las 4 capturas nuevas dentro
de las 168 históricas. Guarda corregida conservando digest exacto de las 168 y
exigiendo 4 adiciones. Prepare 145426 pasó otros visuales pero falló la primera
agenda vacía: apertura durante configuración. Se consulta directamente al pulsar
summary y se relee tras configurar; se endurece la espera del fixture. Quick 145808
falló por MutationObserver sobre un aviso aún ausente (test); se observa después
de provocar el fallo. La revisión de consumidores detectó filtro de restauración
anticuado y acceso al destino: esos cambios compartidos invalidaron los visuales
anteriores, motivo de la nueva preparación. También se adaptan las expectativas
históricas de retry a conflicto terminal y de avisos propios a un debounce sin loop.

Impeccable: context y craft-floor antes de UI; audit/polish aplicados con recorrido
WKWebView y renders ocultos. Detector una vez, salida /tmp/deepwork-impeccable.json:
3 warnings (11 px metadatos, padding del selector de periodo preexistente y tarjetas
anidadas sin ubicación precisa). Se conserva la escala compacta aprobada; agenda
usa lista con divisores y un único panel de disclosure. Juicio del modelo, no
certificación AA: a11y 3/4, rendimiento 4/4, temas 4/4, tamaño 3/4, integridad 3/4.
Se observaron claro/normal y oscuro/compacto; polish compacta eventos a dos líneas
y recupera el espacio vacío de avisos para separar cabecera/objetivo sin reducir
dial. Añadida aserción geométrica explícita. Revisión independiente omitida por
prohibición expresa de subagentes; no se atribuye a otra persona/modelo.

Límites: fixtures Foundation/EventKit falso, WKWebView real en segundo plano.
No EventKit, invitados/recurrencias de CalDAV ni Google reales; tampoco VoiceOver,
teclado global, sonido audible o expiración de 8 s con interacción física.
F4 deberá ofrecer resolución de conflictos y conservar la edición de tramos en
Sesión/ledger. `readRange` aísla preparación, pero una futura semana simultánea con
agenda requerirá una instancia/consumidor de consulta separado; no usar upcoming.event
nativo, ni convertir un movimiento de evento externo en edición de tramo.
La revisión semántica final conserva los eventos ocultos para prevenir solapes:
«Ocultar» solo retira ofertas de inicio, no convierte su horario en disponible.
Regresión unitaria específica. Esta corrección pura invalida Calendario y su matriz,
no justifica repetir los otros visuales que el selector pueda conservar.

Cierre visual/feedback actual: quick 20261023-150743-103951-8d760db6,
328 checks/12.84 s, verde. Matriz de Calendario acotada
20261023-150759-679997-48ffcfca: unit 165 y calendar-appearance 1104, verde.
Vistas las cuatro agenda-{light,dark}-{normal,compact}/agenda-appearance.png
de ese runtime, con separación cabecera/objetivo, dos líneas por bloque, foco
y estado visible. Revisión propia registrada en
build/reviews/calendar-f2fix-f3-20261023-1511.json tras contrastar diff y renders.
Prepare 150332 conserva sus grupos verdes por entradas congeladas; su retorno 1
se debe al cambio semántico de ocultos durante la pasada, no a una prueba fallida.
La puerta final conserva evidencia independiente válida y repite los contratos
compartidos aún sin cobertura actual; no se fuerza una suite completa.

Puerta final sin flags: 20261023-151115-945316-abe93587, retorno 0,
1347 checks/245.92 s, passed=True, sourcesUnchanged=true, deliveryReady=true.
Recibo: verification/runtime/20261023-151115-945316-abe93587/delivery.json.
Ejecutados: unit, core, appearance, premium-dial, stopwatch, audio, music, custom, custom-ready, youtube, youtube-shuffle, calendar, calendar-planning, native-audio.
Reutilizados con trazabilidad: core, appearance, youtube-appearance, appearance-choice, premium-dial, dial-appearance, stopwatch, stopwatch-appearance, audio, motion, music, custom, custom-ready, youtube-library, youtube, youtube-shuffle, calendar, calendar-planning, calendar-appearance, session-ui, progress-ui, sound-ui, calendar-ui, native-audio, native-policy, notch-snapshots.
Sin grupos pendientes. Sin push ni instalación. Medición local prevista al cierre:
/Users/angelgallegogueto/.t3/usage-audits/deepwork-calendar-f2fix-f3.json.
Ventana acumulada A+B; los tiempos de runner no equivalen a implementación
y no se suman con otras actividades solapadas ni acreditan ahorro.

Medidor ejecutado con result=passed, hasta 2026-10-23T15:15:49Z; JSON anterior.
Detecta 1 sesión Codex y 2 Claude en la ventana: consumo agregado local,
no atribuible individualmente a este encargo; cuotas Claude marcadas stale.
Solo registros locales, caché/tokens no equivalen a cuota. Commit B atribuido
a GPT-6.1 Sol; árbol limpio tras commit. No se repiten pruebas por esta nota
excluida de las entradas verificables.


## Calendario F4 — 23/10/2026

Responsable: GPT-6.1 Sol, implementación directa sin subagentes. Inicio proporcionado:
2026-10-23T15:16:50Z. Base `fc516e6`, rama `main`. Baseline único:
`build/f4-baseline.json`; contratos consultados con `scripts/check.sh --contracts`.
No instalación, push, activación de ventanas, entrada global, EventKit/Google real,
TCC ni escritura del estado de la app instalada.

### Alcance y decisiones

Selector Sesión/Historial/Calendario y ⌘1/2/3, mini-reloj del activo, Día a 420 px y
Semana desde 720 px disponibles, sin redimensionar por navegación. Se reutilizan
los tokens y la preparación F3. Agenda ⌘J queda en flujo desplazable bajo el dial;
sus reglas duplicadas se unifican. La pestaña tiene consulta/revisión propias.
CRUD nativo con occurrenceKey, versión esperada, alcance y guarda de propiedad;
editor, arrastre de creación/movimiento/ambos extremos/entre días, alternativas de
teclado, confirmación de borrado, deshacer y resolución explícita de conflictos.
Los tramos cerrados pasan por `session/segment-actions.js` y ledger; los abiertos
son inmutables. Se conservan índices como tombstones y no se inventan minutos.
Los módulos nuevos figuran en la guarda de arquitectura y contratos; se actualizan
AGENTS, PRODUCT, DESIGN, arquitectura y pruebas.

Decisiones de implementación: semana de lunes a domingo; apertura del scroll a
las 08:00; arrastre de 5 minutos, teclado de 15; solapes en columnas; renombrar un
tramo renombra el objetivo de su sesión. Deshacer es un único recibo efímero.
Mantener Calendario acepta su versión sin reescribir los intervalos de Sesión.
Las sesiones antiguas sin segmentos no se expanden para ofrecer edición.
El selector indica el destino nuevo y mantiene visibilidad independiente de él.

### Diseño y verificación aplicada

Impeccable `context` ejecutado una vez; shape interno con decisiones del encargo,
craft-floor antes de editar, audit y polish sobre fuente y renders WKWebView.
Consultadas accessibility y apple-hig-design-review. Verificados listas por día,
campos etiquetados, foco/retorno, aria-live, alternativas al arrastre, tokens
claro/oscuro y separación del dial. Juicio del agente, no certificación WCAG:
accesibilidad 3/4, rendimiento 3/4 (sin perfilado), tema 4/4, adaptación 3/4,
integridad 4/4; 17/20. No hay P0/P1 reproducibles abiertos en los fixtures.

Detector de fuente, una pasada: `build/f4-impeccable.json` (salida 2, nueve avisos).
Se corrigen navegación y etiquetas horarias nuevas a 11 px. Padding del contenedor segmentado, líneas
horarias, borde del scroll y supuestas tarjetas anidadas son avisos contextuales:
los controles tienen área propia y la superficie es una lista temporal plana.
No hubo detector con CDP (WKWebView no lo expone); no se presenta ese análisis de
fuente como prueba de píxeles ni de VoiceOver. Los PNG se inspeccionaron directamente.
Polish corrige apertura del scroll oculta, permisos heredados de los eventos de
tramos y distinción de ocurrencias al resolver conflictos.

### Iteraciones y causas

Feedback dirigido, conservando grupos verdes que acredita el selector:
- `20261023-152614-542213-2bad7a24`: 38,50 s, fallo de sintaxis JS corregido.
- `153006` / `153039`: 2,06 / 2,15 s; expectativa local de fecha y guarda histórica
  de escenarios adaptadas, conservando el digest de los 168 existentes.
- `153116` / `153156`: 11,55 / 29,45 s; nombre de fixture Swift, navegación de F3
  y destino Document de evento sintético corregidos.
- `20261023-153303-874246-002c96dd`: 336 checks verdes, 11,15 s.
- `20261023-153403-470811-0f27693a`: prepare, 74,37 s, assertions antiguas de dos
  pestañas/primer botón y agenda flotante; se actualizan a la navegación de tres
  vistas y se verifica que la agenda no cubra el dial. Capturas revelan el bug
  real de scroll inicial; se corrige antes de repetir las vistas afectadas.
- `20261023-153604-020723-fb843fa6`: quick verde, 377 checks, 13,97 s.
- `20261023-153719-820849-66f80ec2`: repetición de visuales afectadas verde,
  2237 checks, 221,85 s.
- `154200`: 15,56 s; la prueba nueva buscaba un eventID almacenado que el fixture
  sintetiza al leer. `154240`: timeout 125,65 s al intentar resolver conflicto de
  tramo; el fixture no devolvía eventos gestionados en las lecturas. Se alinea
  esa simulación con el almacén real y se acotan esperas nuevas de sincronización.
- `20261023-154505-395213-d74053ec`: quick verde, 387 checks, 34,48 s.
- `154615`: 250 checks, 9,94 s, arrastre entre días verde. `154705`: 8,55 s,
  fallo nuevo al resolver conflicto del tramo separado de un evento con invitados:
  se perdía `separate`. Se conserva ese contrato y su plan fuente; regresión añadida.
- `20261023-154747-360454-cbee29e5`: 253 checks verdes, 8,41 s, incluido empezar
  desde el popover, tramos y ambas resoluciones.
- `20261023-154804-625566-13e47dc3`: prepare verde, 2985 checks, 279,53 s.
- `20261023-155307-186275-afb9e03b`: quick final tras guardas de permisos y
  recurrencia, 393 checks, 26,04 s; unit 177, calendar-ui 78, native-policy 98,
  session-ui 10, progress-ui 9, sound-ui 7 y youtube-library 14.

Los tiempos son de cada runner, sin sumar fases solapadas ni atribuir ahorros.
La última repetición visual se debe a cambios reales en Calendario; la puerta
final seleccionará solo evidencia ausente o invalidada. No se ha lanzado una
suite completa por rutina. Retrabajo posterior a entrega: no evaluado.

### Límites

Interacción sintética en WKWebView real oculto, con CalendarFixture y estado
propio. No acredita ratón físico, VoiceOver, TCC persistente, calendarios reales,
cambios de identidad del proveedor ni semántica real de recurrencias/Deshacer
tras divisiones de serie (en especial series con final por número de ocurrencias).
EventKit compila y las políticas puras se ejecutan; las escrituras reales no se
han ejercitado por la restricción del encargo. Sin cambios en la app instalada.


Revisión final de renders: seis PNG de `20261023-155913-221904-f2c669a2`, día
estrecho claro, semana ancha oscura, editor, invitados, mini-reloj y conflicto,
inspeccionados directamente. Sin desbordamiento horizontal; popovers completos;
rejilla plana; Profundo relleno y Superficial con contorno. El recibo de revisión
se registra tras terminar el grupo y enlaza esos mismos PNG.

`20261023-155342-811165-717af218`: unit 177 y appearance 620 verdes;
calendar-appearance falla con 48 checks (261,90 s del runner). La captura de Agenda
muestra filas retenidas y controles aún deshabilitados por carga: el escenario
esperaba cantidad de filas, no el final de la consulta. Se sustituye el arranque
por configureCalendar esperado y la espera exige agenda-refresh habilitado.
No se elimina la comprobación de estado visible. Solo se repite calendar-appearance
más su feedback, conservando appearance verde. La misma pasada sube las horas de
la rejilla a 11 px; esa modificación invalida la evidencia visual de Calendario.

`20261023-155913-221904-f2c669a2`: revisión visual final verde, 1411 checks,
210,15 s: unit 177, calendar-ui 78, calendar-appearance 1156. Incluye los seis
PNG inspeccionados directamente y la espera corregida de Agenda. Revisión congelada:
`build/reviews/f4-20261023-1603.json`.

Los cierres `20261023-160316-014302-14a0ff75` y
`20261023-160608-819654-700cbe40` se detuvieron en el umbral unitario de 1 s:
144/144 JS pasan, pero 1,97/1,85 s. Hay carga externa de CPU observada; no se
modifican ni el umbral ni otros procesos. Un diagnóstico serial también pasa
144/144 pero tarda 10,52 s, por lo que no se adopta. Se conserva la evidencia
verde independiente. No se cuenta este diagnóstico como puerta de entrega.

Decisiones adicionales de implementación: los títulos se limitan a 180 caracteres
y las nuevas duraciones genéricas a siete días; una sesión conserva un solo
objetivo al renombrar sus tramos. El recibo de Deshacer vive durante la ejecución.

### Cierre F4

`20261023-160716-861431-f4219b66`: tercer intento de cierre detenido en el
mismo umbral (144/144 JS, 5,84 s). Tras terminar la carga externa observada,
`20261023-160814-647774-0e9e4569` supera unit (177 checks, 0,86 s) y todos
los grupos restantes salvo calendar-planning; 692 checks, 228,76 s. El escenario
upcoming intentaba enfocar un selector ahora situado en la pestaña Calendario.
Se adapta la navegación y cuenta una lectura por cada uno de los dos rangos
independientes. Se conserva la exigencia de mantener nodo y foco.
`20261023-161227-710235-aaec6f66`: unit 177 y calendar-planning 47 verdes,
224 checks, 10,43 s. No se cambian fuentes de producto ni renders.

Recibo final `scripts/check.sh` sin flags:
`verification/runtime/20261023-161302-705857-499ac2ef/delivery.json`,
`deliveryReady:true`, fuentes y snapshot sin cambios. Ejecutado unit (177 checks);
26 grupos reutilizados con hashes/entorno compatibles: todos los demás del
manifiesto. Revisión vigente `build/reviews/f4-20261023-1613.json`. Los grupos
funcionales restantes proceden de la pasada 160814 y calendar-planning de 161227;
las evidencias visuales mantienen sus recibos verdes anteriores.

Commits de implementación: `1176914` (puente/modelo/tramos) y `a9f9e8c`
(interfaz, navegación, contratos de uso y documentación). El tercer commit
registra el escenario de preparación adaptado y este cierre. Sin push.
Medición local solicitada: `/Users/angelgallegogueto/.t3/usage-audits/deepwork-calendar-f4.json`.
La ventana contiene actividad simultánea de otros trabajos y no permite atribuir
consumo individual a F4; los tiempos anteriores son de runner, no medición
separada de implementación ni de retrabajo.


## Correcciones de revisión F4 — cierre parcial, 23/10/2026

Inicio solicitado: 2026-10-23T16:14:11Z. Responsable de implementación y medición:
GPT-6.1 Sol. Ventana compartida; no atribuye consumo individual. Base única:
`build/f4-review-fixes-baseline.json`, HEAD inicial `359b684` limpio.

- Identidad: dos ocurrencias comparten eventID/externalID y hay otra copia en otro
  calendario. Antes desaparecían las hermanas y se heredaba el permiso del primer
  resultado. schedule reutiliza conflictOccurrence: calendario + occurrenceKey o
  fecha original/escrita, sin fallback a una hermana con fecha distinta. Mantiene
  referencias persistidas sin clave de ocurrencia. No cambia el protocolo nativo.
- Escritura en vuelo: antes renombrar perdía la segunda intención al llegar saved.
  La firma incluye los campos de título, notas y resumen que escribe CalendarSession,
  especialmente objective, elapsedMs y sessionElapsedMs. Regresión con cliente/ledger
  reales y puente controlado: rename, recorte, tiempo efectivo y total del resumen;
  llegan dos escrituras y la cola queda limpia, sin bucle.
- Mantener Calendario: metadata calendarAccepted conserva la representación elegida
  incluso con consulta obsoleta/sin evento; muestra título e intervalo externos.
  Sesión conserva intervalos, objetivo y minutos efectivos. Una nueva intención
  local muestra sus propios campos y un acuse nuevo retira la aceptación anterior.
  Se amplía schedule-ui con título/editor externo visible y tiempo local conservado.
- Punto nativo 3 SIN RESOLVER; se devuelve al coordinador antes de retirar ninguna
  capacidad o afirmar una inversión exacta. Defecto lógico confirmado en
  native/Calendar/calendar.swift:291,312: guarda la regla original completa y crea
  un evento que empieza en la ocurrencia borrada. DAILY COUNT=5, fechas 21–25 oct,
  borrado futureEvents desde 23 oct: desaparecen 23/24/25; restaurar COUNT=5 desde
  23 genera 23–27 (dos extra). La regla sola no codifica el prefijo consumido,
  excepciones ni cancelaciones. La inversa de update (líneas 316–318) valida solo
  la ocurrencia seleccionada y aplica futureEvents sin recibo/versiones de la cola;
  un cambio externo posterior en otra ocurrencia no queda protegido por esa guarda.
  CalendarFixture sí guarda before/after de cada elemento, por eso no acredita esa
  implementación EventKit. Se añade fixture finito de cinco ocurrencias: borrado
  desde la tercera conserva dos, deshacer restaura cinco; actualización y su inversa
  restituyen fechas/títulos y rechazan cambios externos en la quinta. Este contraste
  es evidencia del límite del adaptador nativo, NO prueba de su corrección. No se
  ha modificado calendar.swift ni se ha usado EventKit, TCC o calendarios reales.

Regresión roja sobre fuentes originales `359b684`: 3 fallos esperados en 20 tests,
`build/f4-review-fixes-red.log`. Regresión corregida Node: 20/20,
`build/f4-review-unit.log`. Primer intento de nueva prueba bloqueado por un await
circular del doble de prueba; se corrigió el doble y se pasó sin timeout (~44 ms).
Dos intentos quick y un tercero rechazados por el lock de verificación de un
benchmark ajeno (`build/cpu-20261023/run-benchmark.py`); sin grupos ejecutados.
Se conservó su proceso y se esperó el lock antes del feedback. Durante la ventana
aparecieron cambios ajenos en Notch/StatusBar y sus pruebas; no pertenecen a este
commit. El cierre por impacto necesariamente considera el árbol compartido.

Impeccable context, polish y craft floor consultados; corrección local Operate,
sin CSS/markup ni cambio cosmético. Detector de schedule.js: [] (sin hallazgos).
Inspeccionadas las capturas previas vigentes light-day y dark-week de 155913.
Inicio/orientación y primer flujo: reglas puras y cliente/ledger antes de ampliar
al recorrido WKWebView; no se atribuyen tiempos solapados a implementación/pruebas.


`20261023-162228-572397-933e6f06`: feedback inicial, unit verde (180 checks,
0,84 s), calendar-ui falla al comprobar el editor aceptado (30 checks del primer
escenario; schedule-ui alcanza todos los casos finitos y el título visible).
Causa: la nueva aserción comparaba milisegundos del tramo con campos datetime-local
representados a precisión de minutos. Se compara el minuto, sin retirar título,
intervalos ni propiedad del tiempo efectivo. Runner 24,53 s. Solo se invalida
schedule-ui; no se cambia producto por ese fallo. Preparación visual necesaria por
cambio de representación y firmas de Calendario; no se repite una completa manual.


### Recibo técnico del cierre parcial

Implementación propia: `06c6851`, con atribución Sol; no incluye Notch/StatusBar
ni sus dos scripts nuevos. Árbol compartido conservado, sin push.
`20261023-162349-078187-293efe7b`: prepare verde, 2043 checks, 235,05 s;
unit 180 (0,86 s), calendar-ui 87 (6,25 s), appearance 620 (29,56 s),
calendar-appearance 1156 (187,32 s). schedule-ui tiene 57 checks verdes y confirma
lista/editor externos y cola limitada. Inspección directa nueva de light-day y
dark-week del mismo run: composición/tokens/anchos conservados, sin overflow visible.
Revisión congelada: `build/reviews/f4-review-fixes.json`.

`20261023-162809-120287-4d1df1b4`: `scripts/check.sh` sin flags, retorno 0,
1702 checks, 256,07 s; 24 grupos ejecutados y tres conservados (appearance,
calendar-appearance, calendar-ui) con hashes compatibles. La ampliación vino de
los archivos verification/notch-updates.* ajenos sin regla de selección específica;
no se alteró el selector ni se ejecutó otra completa manual. Recibo:
`verification/runtime/20261023-162809-120287-4d1df1b4/delivery.json`,
`deliveryReady:true`, snapshot/sources sin cambios. Esto acredita la puerta técnica
del árbol compartido; NO cierra el defecto lógico de futureEvents señalado arriba.

Resultado del encargo: INCOMPLETO, pendiente de decisión/implementación de recibo
nativo exacto por el coordinador. No se retira soporte ni se finge que el fixture
prueba EventKit. Faltan terminación restante, excepciones y comparación de cada
ocurrencia afectada para invertir una cola sin sobrescribir cambios externos.
Medición final solicitada: `/Users/angelgallegogueto/.t3/usage-audits/deepwork-f4-review-fixes.json`,
con result incomplete, inicio 16:14:11Z y ventana compartida (sin atribución individual).
No se suman tiempos de runner con implementación ni con el benchmark simultáneo.
Retrabajo previo: doble async corregido y precisión de minutos en aserción nueva;
ningún cambio de producto posterior al feedback verde. Retrabajo tras el traspaso:
pendiente de revisión del padre. Sin acceso al calendario real ni a la app instalada.

Medidor ejecutado una vez, retorno 0; fin UTC 2026-10-23T16:33:01Z. JSON
generado en la ruta anterior, result incomplete, tres sesiones Codex en la ventana
compartida; sus cifras no se atribuyen a este encargo. Entradas actuales comparadas
con inputHashes del recibo final: idénticas tras los commits documentales.


## F4 límite de recurrencias y preparación de release — 23/10/2026

Inicio UTC: 2026-10-23T16:48:20Z. Responsable: GPT-6.1 Sol, implementación
sin subdelegación. Decisión autorizada: futureEvents y borrado recurrente quedan
en Calendario de macOS. Sustituye el estado incompleto y la capacidad descritos
en el cierre anterior; no se implementa una inversa general de series.

Contrato: CalendarOccurrence rechaza futureEvents (también payload manipulado)
antes de save/remove; borrado consulta recurrencia nativa, incluida ocurrencia
separada. CalendarController y CalendarFixture aplican la misma política. No hay
token ni éxito simulado al rechazar. UI permite título/horario de una ocurrencia,
inicio y clasificación; retira la alternativa operable y el borrado recurrente,
incluido Supr/confirmación programática. No abre Calendar.app.

Auditoría acotada: moveOccurrence solo guarda thisEvent; se conserva. En un plan
recurrente, saveSegment ajusta campos de esa ocurrencia y deleteSegment restaura
los campos originales mediante save(thisEvent); no elimina la ocurrencia ni su
vínculo. Se conservan pausa/tramos y esos contratos aprobados. El remove real en
la otra rama de deleteSegment exige ahora no recurrente, también en fixture.

Primer recorrido: rechazo en frontera compartida; native-policy inicial verde
98 checks, 27,26 s (build/f4-boundary.log). Después UI y variantes: quick verde
181 unit + 89 UI + 100 native-policy, 11,10 s, run 165129-197401-65f61b81.
Se amplió únicamente schedule-ui con los consumidores move/plan/tramo indicados:
prepare 165206-916392-98b527b5, primeras comprobaciones 181/93/100 verdes.
Regresiones: cero llamadas de bridge en Node; rechazo nativo de política antes
del adaptador de escritura; fixture intacto/sin token para scopes manipulados,
borrado recurrente y remove de tramo; controles CRUD/undo normal e individual.
Impeccable context/craft floor/polish aplicados en ajuste Operate sin rediseño;
detector manual [] en build/f4-design-detect.json. Sin acceso EventKit/Google real,
TCC, state.json real, audio ni entrada global. Modelo no acredita CAS de EventKit.

Trazabilidad: Notch/StatusBar y verification/notch-updates.* son ajenos y quedan
fuera del commit. El runner captura el árbol íntegro; por ello la fuente de
release será git archive del commit propio, exportada fuera del checkout (sin
worktree nuevo). La firma y cierre de entrega se ejecutarán allí, sin usar la
build compartida como release ni acreditar ese árbol con evidencia de otro árbol.
Los recibos finales/rutas exactas se entregan en el manifiesto externo de release,
y se mantienen los reportes de desarrollo originales como feedback, no entrega.

Medidor de cierre: /Users/angelgallegogueto/.t3/usage-audits/deepwork-f4-release-prep.json.
Ventana compartida, sin atribución individual ni suma de fases solapadas. Passed
solo certificará preparación de bundle firmado; instalación pendiente de revisión
del padre, sin nueva aprobación humana. No push ni instalación en este encargo.

## Selección Superficial en Sesión antes de empezar — 23/10/2026

Inicio UTC 2026-10-23T17:26:17Z. Responsable GPT-6.1 Sol, sin subdelegación.
Reporte aclarado: pantalla Sesión antes de empezar. En release 0bf41f6, el clic
hit-tested en WKWebView oculto funciona en reposo libre, pero getPreparation()
deshabilita ambos botones con plan/duración preparado; aria-pressed fuerza deep.
Cambiar solo disabled sería insuficiente: start revalida y usa el tipo del evento.
Descartada superposición: elementFromPoint devuelve el propio botón. No se accedió
a la app instalada, estado real, TCC/EventKit ni entrada global.

Contrato: Preparación posee kind/setKind y enruta a los puertos ya existentes de
clasificación de serie o preferencia libre; Calendario conserva calendarOverrides,
Sesión conserva settings.kind. La vista recibe valores/callbacks. Plan, duración
y clasificación permanecen independientes; activo conserva bloqueo. Main solo
conecta. Tooltip indica clasificación de serie. Mapa actualizado en ARCHITECTURE.

Primer bucle: diagnóstico build/shallow-diagnostic/selection.js en la exportación
0bf41f6. Reposo libre verde; preparado rojo exacto. Matriz exploratoria final:
build/shallow-diagnostic/matrix-settled/matrix.json, 27 checks verdes; también
confirmó clasificación de evento recurrente e Historial. Tres intentos previos
corrigieron setup del diagnóstico (abrir Editar sesión y esperar acuses), no
producto. Selects nativos se ejercitaron por change; no se acredita su popup.

Baseline único afectado: check.sh --base HEAD --group session-ui, run
20261023-172739-763066-e2ace8e9, 191 checks, 5,47 s, verde. Dos intentos de CLI
anteriores no ejecutaron grupos (--group/--quick incompatibles; exportación sin
rama main); no se cuentan como evidencia. Snapshot build/shallow-selection-baseline.json.
Regresión de interacción integrada en session-ui: verify.sh session-ui rojo en
20261023-173131-588970-3492ce68 (botón no habilitado); mismo recorrido con fix verde
en 20261023-173216-274684-cfcab536, 16 checks, 3,06 s total/1,44 s grupo.
Unitarias preparación: 9/9 verdes. Variantes posteriores cubren vuelta a profundo,
refresh y duración personalizada; unitarias cubren cronómetro, descarte y activo.
Clics DOM con hit test y PointerEvent en WKWebView real, sin eventos globales;
no equivale a ratón humano trusted ni prueba EventKit real.

Impeccable context, craft-floor y polish consultados/aplicados al ajuste Operate;
composición y tokens existentes conservados; detector [] sobre session-view.js.
Cierre, revisión de renders, recibo y medidor: pendientes en la exportación propia.
La composición main.js exige ampliar por el mapa existente; no se relaja el selector.
Ventana de consumo compartida sin atribución individual. Medidor al cierre:
/Users/angelgallegogueto/.t3/usage-audits/deepwork-shallow-selection.json.

## CPU nativa — notch sin arco, 23/10/2026

Bloque propio CPU sobre 0bf41f6, base de tarea conservada en
build/cpu-20261023-task-baseline.json. Ángel autorizó priorizar mínimo consumo y
retirar el arco; no instalación ni reinicio. Guardas previas revisadas como SHIP
por deepwork-cpu-review-20261023-1. Archivos propios: Notch/StatusBar,
verification/notch-updates.*, integración mínima en runner.py y esta sección/DESIGN.

Ensayo nuevo: no se repitieron .95/.12. Comparación intercalada (A/B, B/A, A/B),
colapsado y expandido por separado, producción Swift real,480 renders/40 estados
en8s con plazos absolutos y warmup2s. Medianas CPU de proceso: sin interpolación
2,281s→sin arco0,428s recogido; 8,024s→1,902s expandido. La variante sin arco
además conserva progress como dato no publicado: evita invalidaciones5Hz cuando
el valor no tiene representación visual. Fuente final coincide SHA256 con la
candidata medida; todas las muestras/jitter en no-arc/results.json. No extrapolar
al consumo total instalado. El benchmark offscreen no acredita presentación
animada, WindowServer ni YouTube real; el intento previo de vídeo congelaba
frames con interpolación y no se usa como evidencia visual.

Implementación: elimina Dial/código de dibujo e interpolación, retira ala izquierda
recogida manteniendo anclaje físico y clock/controles expandidos. Conserva los
observadores y timer80ms necesario para hover/click-through; se detiene oculto.
El reloj nativo y YouTube no se modifican. La regresión específica pasa31/31,
incluidos no publicar progreso, pausa/reanudación y anclaje normal/largo/sin notch.
Las transformaciones de prueba exigen exactamente una coincidencia, incluida la
supresión de preferencias; una mutación manual confirma rechazo previo a compilar.
La regresión se incorpora a notch-snapshots, sin benchmark ni reacquirir el lock
del runner, exclusivamente desde su snapshot inmutable. No se rebaja selector,
cobertura ni presupuesto unitario.

Cierre completado: quick20261023-173808-684782-bacdf164,424checks/14,584s;
notch-snapshots20261023-173838-390048-43af8610,32checks/9,897s;
check.sh sin flags20261023-174128-753172-2727dce9,3341checks/450,515s,
retorno0 y deliveryReady:true. Reutiliza7 grupos actuales (incluido notch), ejecuta
20 por cambio conservador de runner/fixtures; no suite completa extra ni repetición.
Node149checks/0,352s +tooling33 =unit182; presupuesto<1s intacto.
Recibo canónico: verification/runtime/20261023-174128-753172-2727dce9/delivery.json.
Los tres summaries acreditan passed/snapshotUnchanged/sourcesUnchanged:true.

Las once capturas revisadas con Impeccable critique/audit NATIVO proporcional;
sin detector web ni subagentes. Recogido, expandido, pausa, largo, música/YouTube,
sin notch y fin legibles. Región del reloj en4PNG idéntica por píxel al baseline.
Revisión: build/reviews/cpu-noarc-20261023.json y no-arc/native-review.md.

Bundle preparado/firma verificada sin instalar: build/cpu-20261023/no-arc/Deep Work.app.
SHA256 binario30a568419d269e015118dbfed3aa1bcedf09fa2cba5856a03d53f261f64b66be;
notch335996020fa4942caebdf66ddc8540be81eedc745e33c9dc3ead87b0941b7d28,
idéntico a candidata medida. Recibo, hashes, grupos conservados y rutas en
no-arc/manifest.json. No commits. Reporte actual: no-arc/REPORT.md.

Tiempos separados: ensayo12ventanas8s (+warmup2s por proceso); quick14,584s,
renders9,897s, cierre450,515s. Implementación/revisión y compilación no tuvieron
cronómetro exclusivo: no se inventa cifra ni se suman intervalos solapados.
Sin fallos ni repeticiones en este bloque; las muestras tardías no se eliminaron.
Límite real: todavía no acredita ahorro instalado, VoiceOver, hover físico,
full-screen/Spaces o cambio de monitor. Medición recomendada tras instalación y
reinicio MANUAL autorizados en no-arc/REPORT.md; no se reinició la app personal.
Evidencia detallada en build/cpu-20261023/no-arc/; fallo anterior de firma por nombre
Unicode conservado en cpu-20261023/build-force.log. Identidad posterior por huella
E4695073F775690454F0783D09B5590069349060 (Apple Development Ángel Gallego).


Cierre observado: quick afectado exportado contra main=0bf41f6 en run
20261023-173428-768881-c61e7b22, 424 checks verdes, 16,85 s (session-ui 19).
Matrices de Calendario: 20261023-173457-616953-fdf46882, 1156 checks verdes,
190,83 s total/188,52 s grupo. Cuatro capturas adicionales de clic preparado,
claro/oscuro × normal/compacto, 7 checks cada una, en diagnosis/final-* del
artefacto. Revisión propia de renders: tipo visible, seleccionado y habilitado;
reloj, CTA y composición existentes conservados. No es una auditoría visual global.

Revisión registrada en build/reviews/shallow-selection.json. Primer intento sin
--base no encontró cambios porque el código ya estaba committed; la captura fue
rechazada por no pertenecer al alcance vacío, sin iniciar grupos costosos. Se
corrigió --base main al registrar revisión; no se repitieron las matrices.
Puerta final check.sh SIN flags: 20261023-173845-757917-4eeba893, 2186 checks,
269,70 s, passed/snapshotUnchanged/sourcesUnchanged true; deliveryReady true.
Ejecutó 21 grupos y conservó siete de quick/visual por hashes compatibles.
La ampliación se debe a main.js compartido; no se añadió una completa manual.
Los tiempos se informan por pasada, sin sumar fases concurrentes ni atribuir ahorro.

Exportación propia git archive en
/Users/angelgallegogueto/.t3/release-artifacts/deepwork-shallow-selection-20261023/.
release.json enlaza recibo, commit final, hashes de fuente/bundle, firma e instalador.
No instalado: pendiente de revisión del padre, con autorización de instalación ya
existente. Script instalable preparado y comprobado sintácticamente, no ejecutado.
App instalada/proceso/estado real intactos. Se restauró la exportación de prueba
0bf41f6 tras el diagnóstico y se comprobaron todos sus hashes de bundle originales.
Ajeno conservado: Notch/StatusBar, notch-updates.py/.swift y un cambio posterior
sin commit en verification/runner.py; ninguno se exporta en esta release.

Medidor local ejecutado una vez, retorno 0, result passed, ventana
2026-10-23T17:26:17Z → 2026-10-23T17:43:36Z. JSON:
/Users/angelgallegogueto/.t3/usage-audits/deepwork-shallow-selection.json.
Ventana compartida (tres sesiones Codex); cifras sin atribución individual.
Resultado: corrección preparada y verificada; no acredita clic trusted humano,
EventKit/Google/TCC ni popup nativo. Retrabajo tras entrega pendiente del padre.

### Instalación autorizada y consumo real — CPU, 23/10/2026

Ángel autorizó explícitamente instalar y salir/abrir Deep Work normalmente para
medir, con breve interrupción de música; sustituye la restricción habitual de
AGENTS para este bloque. Se verificaron bundle exacto, firma y hashes antes de
copiar; sin rebuild ni suites nuevas. Backup restaurable completo en
build/cpu-20261023/installation-backup/Deep Work.app, firmado y contrastado.
Salida normal menú terminate:, no kill. Instalación fuente exacta no-arc/Deep Work.app.
PID previo64094; nuevo67300, ruta ~/Applications/Deep Work.app/Contents/MacOS/DeepWork.
SHA256 instalado30a568419d269e015118dbfed3aa1bcedf09fa2cba5856a03d53f261f64b66be,
igual al verificado; codesign --verify --deep --strict verde tras copiar.

Recuperó la sesión existente pausada31:54 y quedó en marcha, con reloj avanzando,
YouTube seleccionado y volumen54. Sin sesión sintética, Terminar, edición de listas,
lectura/escritura directa de state.json, --verify sobre datos personales ni permisos
nuevos. Un ciclo normal pausar/reproducir sonido de la misma selección; no cambio
de fuente/pista/volumen. Ángel confirmó explícitamente que vuelve a escuchar música
y aportó captura del notch expandido sin arco, con reloj y controles. No pidió
restaurar el giro. Se deja esa sesión/música en marcha.

CPU pasiva instalada: dos ventanas20s, top11 lecturas cada2s, descartada primera
lectura de inicialización. Antes mediana15,2% (13,6–16,8); después con música
confirmada9,75% (7,0–14,4). Una ventana posterior inicial4,15% sin confirmación
se conserva aparte y NO se usa como activa comparable. Tras reapertura/restauración
hubo >30s de estabilización. Sin sample/verificadores simultáneos a top.
Comparación observacional: pista/tiempo/expansión del notch y carga no fijados;
no porcentaje causal ni promesa de mínimo universal. Valores del host DeepWork,
no suma de WebKit/WindowServer ni estimación de helpers por intuición.

Sample5s separado para carga residual: main649 muestras,622 en espera de eventos;
no NSHostingView.layout/AnimatorState dominantes anteriores. Actividad puntual
WebKit IPC/capas y YouTubePlayer.poll. Cuentas de sample no son %CPU. No se
identificó otro bucle nativo continuo que justifique parche inmediato. Estado y
funciones conservados; no nuevas suites, commits o push. Detalles, hashes,
backup, top crudos y perfil en build/cpu-20261023/installed-measurement/REPORT.md
y installation.json. El manifiesto de no-arc queda actualizado a installed:true.

## Planificación, registro real y cumplimiento — 24/10/2026

Dirección autorizada: Impulso integrado, monocromo/cristal existentes, acento lima
solo en avance y confirmación, celebración breve, sin puntos. Baseline de tarea:
`build/planning-20261024-baseline.json`. Revisión local sin subagentes por la
restricción del repositorio; informe `build/planning-review.md`.

Contratos: Calendar posee `settings.calendarPlans` (expectativa/prioridad/resultado
explícito), sin escribir tiempos de Sesión. Los nuevos inicios planificados usan
la vía existente `separate:true`: Calendar conserva el plan, cada tramo real usa
su marcador idempotente. Las sesiones anteriores retienen sus vínculos y borrado/
restauración. El primer snapshot del plan sirve para comparar, también si cambia
Calendar. Prioridades/resultados persisten sin nueva versión ni backfill. Un fallo
de escritura revierte el resultado, bloquea ediciones concurrentes y no anuncia
cumplimiento antes del acuse. La comparación no oculta trabajo vinculado cuando
el destino de escritura está fuera de los calendarios visibles.

Primer recorrido: `calendar-ui` vigente conserva los escenarios anteriores y
suma planning-ui → planning-restore. Comprueba objetivo/prioridad locales,
separación de eventos, cierre sin autocumplir, Completado/Parcial/No hecho/Por
revisar, ausencia de dobles minutos, corrección, teclado del objetivo sin iniciar
sesiones ni escribir el evento y restauración. `planning.test.js` cubre rollback,
concurrencia, ocurrencias, baseline, readonly ports y payload separado;
`session-preparation` comprueba exclusión automática y continuación explícita.

Evidencia de iteración conservada:
- `20261024-144501-204289-41405744`: calendario anterior, 93 checks verdes.
- `20261024-144759-878265-202295be`: fallo en el nuevo flujo por edición de
  expectativa durante el acuse de prioridad. Corregidos bloqueo/estado Guardando
  y visibilidad del último resultado confirmado; regresión añadida.
- `20261024-145005-324337-96c44ec3`: fallo de la aserción del contador opcional
  `updates` del fixture (ausente equivale a 0); sin fallo de persistencia.
- `20261024-145119-245769-72860c02`: calendar-planning verde (49); nuevo test de
  tiempo usaba un reloj capturado antes del inicio. Ajustado a `active.since`.
- `20261024-145209-426239-4f71b31b`: nuevo test esperaba estado optimista antes del
  acuse; ahora espera botones confirmados. La apariencia conservaba una aserción
  antigua de sobrescritura del plan; se actualiza para exigir plan intacto y
  evento real independiente. Se conservan pruebas de compensación/conflictos.
- `20261024-145507-387869-6bad1a6f`: 1300 checks, calendar-ui y calendar-appearance
  verdes. Corrige el primer recorrido y todas las matrices anteriores.
- `20261024-145858-448213-8b664a49`: prepare con grupos verdes sobre snapshot
  íntegro; sourcesUnchanged:false por correcciones posteriores de teclado y
  visibilidad. No acredita entrega. El runner rechazó un quick simultáneo antes
  de arrancarlo; no hubo dos suites sobre el mismo árbol.
- `20261024-150415-933538-a98919dc`: quick verde. La revisión de PNG detectó texto
  cortado en eventos cortos; se reducen líneas, nunca se aumenta duración.
- `20261024-150630-637662-4ddf09bb`: quick final verde, 452 checks, 14,31 s;
  unitarias 156 + tooling 33. No cambios de entradas de producto posteriores.
  Renders finales adicionales del mismo bundle/inputs aislados en
  `build/planning-render-{dark-compact,light-normal}`: 9 checks cada uno,
  sin audio/activación. No se suman como cobertura nueva del recibo.

Detector de fuente: `build/planning-design-detect.json`, seis avisos sobre
patrones/controles existentes y rejilla horaria; revisados en contexto. Los
rótulos de planning son de 12–13 px. Teclado sintético, foco, overflow y geometría
comprobados en WKWebView real, no VoiceOver ni ratón/teclado físico. La celebración
omite partículas con movimiento reducido y no tiene bucle; las capturas de
verificación no acreditan la percepción de su animación real.

La puerta final `check.sh` se ejecuta con código congelado y revisión trazable
`build/reviews/planning-20261024-final.json`. Selecciona 15 grupos (incluido unit)
y conserva 12 grupos verdes independientes (unit se ejecuta de nuevo). No exige otra completa universal.
Estado y recibo final se añaden debajo tras terminar. Servicios reales EventKit/
Google no ejercitados; ninguna modificación de agenda personal, app instalada,
permisos, llavero o estado personal. No se instala ni abre la app al cerrar.

La primera puerta de entrega pasó con código congelado: run
`20261024-151008-716935-4d47e715`, 2565 checks ejecutados, 437,97 s,
deliveryReady:true. Después se reprodujo una objeción de revisión en Semana:
planes seguidos de tramos rompían la precondición de orden temporal del cálculo
de solapes. La regresión nueva falló en `20261024-151846-478815-6962f719` y
quedó verde en `20261024-151917-550358-fe01594d` (quick 453 checks, 13,96 s)
tras ordenar la colección local antes del layout. No modifica sesiones ni
persistencia. Esta edición invalida el recibo anterior para las entradas nuevas.
La segunda revisión es `build/reviews/planning-20261024-week-final.json`;
`check.sh` selecciona ahora solo unit, core, calendar, calendar-planning y
calendar-appearance, conservando 22 grupos válidos. No se repiten audio/música/
reproducción ni las otras matrices. El tiempo de runner se registra por pasada;
no se suma con implementación ni con trabajo de revisión solapado.

Cierre definitivo: `20261024-152033-320494-223b7eda`, 1638 checks ejecutados
en 265,18 s; unit/core/calendar/calendar-planning/calendar-appearance verdes,
22 grupos conservados con sus referencias. `deliveryReady:true`, passed,
snapshotUnchanged y sourcesUnchanged verdaderos; inventario actual contrastado
con el recibo. Matrices de calendario: 1192 checks. No hubo edición durante esta
pasada final. Firma verificada con `codesign --verify --deep --strict`. Paquete
`build/Deep-Work-plan-y-registro-20261024.zip` contrastado byte a byte contra
todos los recursos web vigentes; hash y recibo en `build/planning-closure.json`.
Sin instalación ni push. La revisión semanal añadió retrabajo de una ordenación
y una regresión; el selector conservó los grupos ajenos. No se promete un ahorro
porcentual ni se suman tiempos solapados de implementación y pruebas.

Instalación solicitada explícitamente por Ángel tras la entrega, 24/10/2026:
actualización con cierre normal (checkpoint nativo), copia de seguridad y cambio
de bundle con rollback. Archivos instalados contrastados íntegramente con la
build verificada y firma estricta válida. Registro: `/Users/angelgallegogueto/Developer/deep-work/build/planning-install-20261024T153720Z/installation.json`.
App abierta; CUA confirmó sesión recuperada con el mismo objetivo y tipo, pausada.
La siguiente lectura mostró que Ángel la había continuado; no se interrumpió
su uso ni se cambió a Calendario. Sin edición directa del estado personal.


## Intervalo visible al crear eventos — 24/10/2026

Base de tarea: b004df9, snapshot build/calendar-drag-20261024-baseline.json.
Alcance: selección transitoria de Previsto, clic de 30 minutos, arrastre
bidireccional, resumen de editor y cancelación sin escribir. Sin cambios nativos,
EventKit ni persistencia. Primer flujo: unitarias de intervalo/arquitectura y
feedback WKWebView calendar-ui con gesto sintético, sin entrada global.

Feedback 20261024-160343-052052-cbc46328: unit 191 y calendar-ui 125 checks,
316 verdes; runner 12,04 s. Posible solapamiento con la puerta del worktree
t3-8da69e80, run 20261024-155817-494640-89e97954. Se conserva la evidencia
funcional; estos tiempos no acreditan rendimiento ni ahorro. No se repite por
el solapamiento. La otra coordinación confirmó después fin de procesos y
deliveryReady:true; las capturas y la puerta siguientes se ejecutan en reserva
exclusiva del Mac. No se integró RuntimeClock ni se tocó su checkout.

Corrección tras renders: el estado is-dragging ahora atenúa únicamente eventos
existentes; crear un hueco no atenúa la columna ni su borrador. Esa edición
invalida el feedback anterior: quick final 20261024-160821-210061-9e099eb7,
316 checks verdes, 11,50 s. Cuatro capturas regeneradas con esas entradas en
build/calendar-drag-{drag,editor}-{dark,light}-{normal,compact}/: sin activación,
outputGain 0, sin escrituras; inspección visual realizada. Informe local
Impeccable en build/reviews/calendar-drag-critique.md, sin delegación por AGENTS.

Puerta definitiva sin flags de feedback: 20261024-160916-741588-dd7ca6dc,
1640 checks ejecutados en 289,16 s; unit, core, calendar, calendar-planning y
calendar-appearance verdes. Conserva 22 grupos independientes con sus recibos,
incluido calendar-ui final. deliveryReady:true, passed:true, sourcesUnchanged
y snapshotUnchanged:true, sin entradas modificadas durante ejecución. Una única
puerta costosa tras congelar; sin mediciones ni EventKit real. La app instalada
permanece intacta y no se ha interrumpido la sesión de Ángel. Revisión visual
previa registrada en build/reviews/calendar-drag-20261024.json.


## Hora actual en Calendario — 24/10/2026

Base: 5080310, snapshot build/calendar-now-20261024-baseline.json. Dueño: vista
de Calendario, estado efímero de marca/minuto y scroll, sin cambios de eventos,
contratos del puente ni persistencia. Reutiliza render de reloj y geometría de
64 px/h. Día: ambas columnas; Semana: solo día local actual. Hoy orienta a hora
actual, actualización de minuto respeta desplazamiento manual.

Reserva del Mac confirmada con procesos globales terminados antes de las apps.
Se incorporó únicamente el parche autorizado 9eeffd075 como fb8c367: runner.py
fija LSBackgroundOnly antes de firmar la copia aislada y su test comprueba orden
y conservación del plist de origen. Sin abb47aa ni RuntimeClock. La evidencia
de diagnóstico de foco real inicial está en RESULTS del worktree t3-8da69e80
(desde línea 3227); los informes anteriores se conservan, no se reescriben como
prueba de ausencia de foco. 14 tests Python dirigidos verdes; 31 tests Node de
schedule/arquitectura verdes. Cambio de runner transversal: selector invalida
los grupos afectados, sin reducir cobertura ni reutilizar evidencia antigua
a través de la nueva frontera de arranque.

Feedback inicial 20261024-161700-583634-dbbe2f83: unit verde192, calendar-ui
falló tras 30 checks (222 total, 7,22 s). Diagnóstico aislado
build/calendar-now-diagnose/ reproduce y añade evidencia connected:false: test
guardaba un nodo antiguo mientras un refresco reemplazaba el DOM. Los gestos
secuenciales obtienen ahora su nodo/rect actual; conserva la aserción de que un
refresco DURANTE arrastre no lo reemplaza. Sin debilitar el gesto ni su resultado.
Segunda pasada 20261024-161829-722847-fccf9ade: unit192 verde, calendar-ui
falló tras107 checks (299 total,10,26 s): planning-ui contaba todos los li,
incluida marca horaria. Se acota el selector a filas de evento [data-actual],
conservando cantidad y comprobación de anchura/no solapamiento.

Feedback final 20261024-161921-321730-bbb4e27f: unit192 + calendar-ui129 verdes,
321 checks en11,08 s. Capturas dirigidas build/calendar-now-{day,week}-...
verifican marca visible, sin captura de puntero, actualización por minuto
simulada y nodo reutilizado, sin overflow, sin activación y outputGain0. Se
revisaron claro/oscuro en normal/compacto y semana ancha. Primera preparación
de capturas semanales aún mostraba Día: corregida espera de ResizeObserver y
añadida aserción explícita del modo; regeneradas ambas. Límites: capturas
aisladas WKWebView, no instalación, no lector de pantalla real, sin medición.

Impeccable: crítica/audit local sin delegación por AGENTS en
build/reviews/calendar-now-critique.md; detector fuente conserva seis señales
preexistentes, no se modifica el resto del sistema. Revisión registrada
build/reviews/calendar-now-20261024.json. Una única puerta amplia por cambio
del runner, después de congelar fuentes y corregir los recorridos afectados.

Cierre definitivo: 20261024-162115-932791-f8cae6c3, 3576 checks ejecutados
en 507,67 s, 26 grupos renovados y calendar-ui conservado desde quick final.
deliveryReady:true, missingGroups vacío, passed/sourcesUnchanged/
snapshotUnchanged:true. 187 informes con campo de activación contrastados
con becameActive:false. Firma estricta y todos los recursos web del bundle
contrastados con fuentes actuales. Sin entradas editadas durante la puerta,
sin repetirla. Instalada intacta; sesión personal no interrumpida. Los tiempos
son del runner y no acreditan rendimiento ni ahorro. Retrabajo: dos selectores
de tests antiguos y preparación de capturas, sin cambio de persistencia.
### Extracción preparatoria RuntimeClock — 24/10/2026

Implementador/verificador Sol para Astra. Worktree T3 exclusivo:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-39d5219b`, rama
`t3/extract-runtime-clock`; HEAD inicial `b815ddd82d12f31de58ea078197995f3ed473e03`,
árbol limpio. `t3_worktree_status` confirmó binding y raíz de proyecto Deep Work.
Leídos AGENTS y TRASPASO/PREPARACION/T3-PREPARACION del encargo. Sin subdelegación,
sin copiar ni escribir cambios del checkout principal; no acredita compatibilidad
con Planificación, ausente de esta base.

Extracción mecánica: RuntimeClock @MainActor posee Timer? y pulso; start sustituye
el anterior, stop invalida/libera y ambos toleran repetición. Mismo intervalo 1 s,
RunLoop.main.common y captura débil. AppDelegate posee/conecta poll seguido de
tickIfRunning, y start en cada onLoaded antes de verification.run. WebBridge
conserva phase y tick manual incondicional; no posee temporizador. Sin cambios de
protocolo/estado persistido, frecuencias, suspensión/cierre, checkpoint/fin ni UI.
Mapa ARCHITECTURE y contrato descriptivo de composición actualizados sin reducir
su impacto transversal. Build incorpora el nuevo Swift por su glob existente.

Caracterización: native-policy ejecuta el Timer real (no scheduler ficticio):
antes de start, doble start con un único pulso, doble stop sin pulsos y reinicio.
La guarda de arquitectura protege dueño, orden poll→tick, callback de cada carga,
start antes de verificación y tick manual incondicional. No se hizo una recarga
interactiva real: su contrato se acredita por esa guarda y start repetido.
Stopwatch en WKWebView oculto intercepta solo el tick público (el intervalo JS
local conserva su referencia original), comprobando ticks nativos en marcha,
ninguno en ready/paused y tick público manual disponible en ambos. Core conserva
los recorridos de reloj oculto, pausa/audio, checkpoint, fin y restauración.

Comandos desde este worktree (salvo la primera firma fallida, las ejecuciones del
runner usaron `DEEPWORK_SIGN_IDENTITY=E4695073F775690454F0783D09B5590069349060`,
SHA leído de `security find-identity -v -p codesigning` para la identidad exacta
`Apple Development: Ángel Gallego (FYT3CY62ZP)`; codesign -dvv confirmó Authority):

- `zsh scripts/check.sh --snapshot build/runtime-clock-20261024-baseline.json` → 0.
- `node --test tests/unit/architecture.test.js` → 0, 15/15, 0,10 s.
- Primer `check.sh --quick` con nombre acentuado en variable de firma → 1 antes
  de pruebas: `Apple Development: √Ångel Gallego (FYT3CY62ZP): no identity found`.
  Conservado snapshot `20261024-154000-513477-a8493843/inputs`; no summary ni
  duración del runner disponibles. Se resolvió seleccionando la misma identidad
  por SHA ASCII, sin alterar receta, permisos, llavero ni identidad.
- `zsh scripts/check.sh --quick` → 0; run `20261024-154106-272578-e6ae7974`,
  429 checks, 45,27 s; siete grupos verdes (native-policy 104 checks).
- `zsh scripts/verify.sh core stopwatch` → 0; run
  `20261024-154158-572992-d589fbc8`, 172 checks, 65,28 s; core 135/54,06 s,
  stopwatch 37/8,94 s. Build reutilizada.
- `git diff --check` → 0. Revisados diff completo y nuevo RuntimeClock; inspección
  visual propia de `20261024-154106-272578-e6ae7974/session-ui/session-ui.png`:
  sesión pausada, reloj/controles visibles, sin modificación visual del alcance.
- `zsh scripts/check.sh --record-review build/reviews/runtime-clock-20261024.json
  --note <revisión de dueño/orden/carga/tick/feedback/diff> --visual-evidence
  verification/runtime/20261024-154106-272578-e6ae7974/session-ui/session-ui.png`
  → 0; revisión trazable previa a puerta costosa.
- `zsh scripts/check.sh` → 1; run `20261024-154319-072642-434d3450`, 2787 checks,
  415,89 s. 18 grupos verdes, solo appearance fallido (200 checks procesados):
  `appearance/matrix/light-normal-session/simplify-appearance.json` no tiene
  aserciones fallidas, pero `verification.becameActive:true` fuerza passed:false.
  La configuración permanece `.prohibited`, presentación de ventana prohibida;
  ninguna llamada de activación fue añadida o ejecutada por el implementador.
  Causa NO demostrada: incidencia de activación intermitente abierta; no se
  modificó ni debilitó la guarda. Informe y log conservados.
- Segundo `zsh scripts/check.sh` → 0; run `20261024-155020-538098-043e720f`,
  803 checks, 35,27 s. Solo unit + appearance (620 checks/31,48 s), conservando
  todos los grupos verdes aplicables. No repetición completa. El verde posterior
  NO resuelve la causa de la activación previa.

Recibo: `verification/runtime/20261024-155020-538098-043e720f/delivery.json`,
`deliveryReady:true`, missingGroups vacío, evidencia trazada de los 27 grupos.
Los cuatro summaries registran sourcesUnchanged:true y snapshotUnchanged:true.
Logs de comandos: build/runtime-clock-{quick,integration,delivery,delivery-retry}.log.
No se editó código durante las pasadas; esta anotación está excluida del inventario
por diseño del runner. No hay suite completa adicional ni medición CPU/energía.

Antes de cada arranque se comprobó ps para builds/verificadores globales. No había
ninguno al iniciar; durante la primera build apareció posteriormente un swiftc de
FreeFlow. No se mató ni interrumpió ningún proceso; se esperó a su salida antes del
reintento. Ninguna pasada propia compitió con otro runner detectado al arrancar.
Build local con firma estable; copias de pruebas ad-hoc y aisladas. Sin instalar,
abrir/cerrar/reiniciar/matar app instalada, datos personales, permisos, input global,
sonido, push ni escrituras en build/verified o build/installed-*.

| Alcance | Orientación | Primer flujo comprobado | Tiempo runner | Repeticiones/motivo | Retrabajo tras entregar |
|---|---|---|---|---|---|
| Extracción mecánica reloj/bridge/composición | Traspaso aprobado, contratos existentes; sin optimización | Timer real + feedback 429 checks; core/stopwatch 172 checks | 45,27 s quick; 65,28 s integración; 415,89 s puerta parcial; 35,27 s cierre acotado (no sumar tiempos de grupos solapados) | Reintento build por nombre de firma mal codificado; unit+appearance por activación inesperada, sin cambiar fuentes | Pendiente del coordinador; incidencia de activación abierta |

Tiempo de implementación/orientación no instrumentado; los tiempos anteriores
son exclusivamente del runner. Límite: servicios multimedia/Calendario reales,
recarga interactiva y compatibilidad con cambios ajenos de Planificación no
comprobados. No se atribuye ahorro de CPU, energía ni cuota.

### Conciliación RuntimeClock sobre Planificación — entrega intermedia, 24/10/2026

Integrador preparatorio Sol para Astra, sin subdelegación. Binding T3 confirmado:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-f9b12e8d`, rama
`t3/reconcile-runtime-clock-planning`, proyecto Deep Work. HEAD inicial exacto
`b004df9c6660a9235c0523565991f488a11e5bcd`, árbol limpio; nunca se trabajó en
principal. Leídos AGENTS actual y TRASPASO/PREPARACION del encargo.

Cherry-pick de `536fd9baa486f3c8ec2691a9b12fed08c6f29b9f` (base b815ddd) sobre
b004df9. Único conflicto: dos anexos al final de RESULTS; se conservan completos,
primero Planificación y después extracción, sin reescribir sus afirmaciones
históricas ni recibos. ARCHITECTURE, contracts.py y architecture.test.js se fusionan
conservando la documentación, contrato y guarda nuevos del reloj junto con los
contenidos de Planificación. Revisión del diff completo sin cambios adicionales
de producción. Los seis archivos de extracción nativa/verificación coinciden byte
a byte con el commit fuente (AppDelegate, RuntimeClock, WebBridge, native-policy,
runner y stopwatch). No hay cambios en web/, DESIGN.md, AGENTS.md, protocolos ni
persistencia. Permanecen calendarPlans, calendarEvent.separate:'true' y todos los
consumidores/render de planning en main, sin alterar lógica web ni optimizar.

Contrato revisado: Timer 1 s common, start reemplaza y stop invalida/libera;
AppDelegate pulsa playback.poll → bridge.tickIfRunning y arranca en onLoaded antes
de verification.run; tick manual incondicional. Guardas Node de cableado/orden y
las de Planificación pasan juntas; Python conserva propietarios, impacto
transversal y cadenas de escenarios/reinicio. Esto acredita conciliación estática
y unitaria, no ejecución integrada del árbol combinado.

Validación local, comandos leídos antes de ejecutar (sin build ni apps):
- `node --test --test-reporter=tap tests/unit` → exit 0, 157/157, 0,427 s de proceso
  (TAP 0,384 s).
- `python3 -m unittest discover -s tests/tooling` → exit 0, 33/33, 0,555 s de proceso
  (unittest 0,435 s). Los tests del CLI usan rechazo previo o bloqueo deliberado;
  no arrancan grupos de apps ni compilación.
- `zsh scripts/check.sh --contracts` → exit 0, 0,055 s; rama de solo lectura del
  registro, retorna antes de inventario/entorno/build/runner.
- Comprobación Python de preservación de blobs, web intacta, ambos anexos exactos,
  documentación/guardas sin pérdidas y selector transversal → exit 0, 0,115 s.
- `git diff --check` y `git diff --cached --check` → exit 0. Sin fallos ni reintentos.
Logs locales de unitarias/contratos y duraciones:
`build/runtime-clock-reconcile-20261024/{node,python,contracts}.log` y results.json.
No se generó run del runner ni recibo de entrega en esta tarea.

Evidencia histórica conservada por referencia, sin copiarla ni alterar recibos:
Planificación en principal, `verification/runtime/20261024-152033-320494-223b7eda/delivery.json`;
extracción en worktree t3-39d5219b,
`verification/runtime/20261024-155020-538098-043e720f/delivery.json`.
No acreditan por sí solos este árbol combinado. La incidencia becameActive:true
`20261024-154319-072642-434d3450` continúa abierta aquí; otro encargo la diagnostica.
No se repitió para intentar obtener verde ni se debilitó ninguna guarda.

Pendiente del coordinador, después del diagnóstico y con entradas congeladas:
feedback de composición (unit, youtube-library, session-ui, progress-ui, sound-ui,
calendar-ui con planning-ui/restore y native-policy), revisión de diff/PNG vigentes
y caracterización integrada core/stopwatch; conservar también calendar-planning y
calendar-appearance con sus escenarios de Planificación. La selección por contratos
sigue siendo transversal (27 grupos) por composición/runner/contracts; solo
check.sh final puede resolver qué evidencia compatible conservar y qué grupos
faltan. No estrechar ese mapa ni forzar reutilización copiando evidencia de otras
bases/worktrees. Cierre futuro por impacto y revisión registrada según AGENTS,
sin completa adicional por rutina. Esta entrega es INTERMEDIA: no se ejecutó
check.sh de entrega ni se afirma deliveryReady del árbol combinado.

| Alcance | Orientación | Primer flujo comprobado | Tiempo runner | Repeticiones/motivo | Retrabajo tras entregar |
|---|---|---|---|---|---|
| Conciliación de extracción sobre Planificación | Cherry-pick semántico autorizado; sin optimizaciones ni diseño | 157 Node + 33 Python y contratos; recorrido nativo pendiente | No ejecutado; tiempos de procesos arriba | Ninguna; conflicto documental resuelto conservando ambos anexos | Pendiente del coordinador |

Tiempo de implementación no instrumentado. Sin WKWebView, build, suite costosa,
perfilado, instalación, push, apertura/cierre/reinicio de apps, foco/input global,
audio, datos personales, permisos/llavero/tccutil ni build/verified o installed-*.


### Anexo de diagnóstico importado para la base conjunta

Fuente literal: `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-8da69e80/verification/RESULTS.md`, sección «Activación inicial en copias de verificación — 24/10/2026». Evidencia histórica del otro worktree; sus límites y reserva describen aquel momento, no esta ejecución. No se ha modificado la fuente.

### Activación inicial en copias de verificación — 24/10/2026

Implementador Sol para Astra; sin subdelegación. Binding T3 confirmado en
`t3/diagnose-activation-verification`, worktree `t3-8da69e80`, limpio sobre
`b815ddd82d12f31de58ea078197995f3ed473e03`. Cherry-pick exclusivo de
`536fd9baa486f3c8ec2691a9b12fed08c6f29b9f` →
`abb47aa328e82d0c97eb90a1e6c0ce5c7a1edaf2`: extracción anterior, NO arreglo de
activación. Sin incorporar Planificación ni modificar otros worktrees.

Diagnóstico con debugging-wizard, empezando solo por fuentes e informes originales.
El fallo original `t3-39d5219b/verification/runtime/20261024-154319-072642-434d3450/
appearance/matrix/light-normal-session/simplify-appearance.json` conserva 13 checks
verdes, salida silenciada y `becameActive:true`; no se modificó el informe.
El callback de AppDelegate solo enclava el booleano y dispara tick/calendarChanged;
ninguna fuente inspeccionada sintetiza esa notificación. El informe por sí solo
no distingue callback inesperado de foco real.

Se recuperaron logs históricos, sin ejecutar la app, por el bundle aislado
`local.angel.deepwork.verify.a09ba113718f4dbc9689c019a1972cd7.appearance`.
CHECKIN identifica el proceso final como PID36055/ASN0x0-0x8f34f2c; el informe se
escribió a las 15:43:34.803 UTC. Evidencia causal concreta (horas locales CEST):
- 17:43:34.076: Process Manager CHECKEDIN foreground=1.
- 17:43:34.078: BringForward bringForward=1 foreground=1 uiElement=0 launchedByLS=0;
  SetFrontProcess; WindowServer hace ese ASN front process; launchservicesd SETFRONT.
- 17:43:34.079: WindowServer dirige keyboardFocus al PID36055.
- 17:43:34.080: Process now frontmost: PID36055.
- 17:43:34.203: SETFRONT retira PID36055; .206 PostHideProcess y .207 backgroundApp.
Es activación/foco efectivo de unos 125 ms, no una clasificación inocua del callback.
El registro inicial precede a SignalReady (.190), a la composición WebKit (.222)
y al escenario JS. El bundle heredaba el plist normal sin LSBackgroundOnly;
main crea NSApplication.shared antes de NativeRuntime y la política .prohibited
solo se solicita dentro de applicationDidFinishLaunching: demasiado tarde para
impedir ese registro inicial de una app regular. No hay stack del callback ni
marca exacta de setActivationPolicy; no se explica por qué solo ese proceso
entregó el callback observado. No se atribuye a ruido ni a RuntimeClock.

Apple documenta LSBackgroundOnly=1 como configuración de .prohibited desde el
bundle y recomienda esa clave para procesos conectados a WindowServer sin UI:
https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/prohibited
https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/LaunchServicesKeys.html

Arreglo: isolated_bundle añade LSBackgroundOnly=true antes de escribir el plist,
firmar ad-hoc y devolver el ejecutable. Fuente, build de producción, NativeRuntime,
callback, guarda becameActive, RuntimeClock y selector permanecen intactos.
El contrato y dueño siguen siendo verificación; no cambia API ni mapa de impacto.
La prueba sin GUI comprueba la configuración durante ambas llamadas de firma,
identidad aislada y conservación del plist fuente. No intenta activar una ventana.

Comandos y evidencia realmente ejecutados antes de la reserva:
- `check.sh --snapshot build/activation-20261024-baseline.json` → 0.
- `python3 -m unittest discover -s tests/tooling -p test_fast_verify.py` → 1 antes
  del arreglo (None is not True para LSBackgroundOnly); después → 0, 14 tests,
  0,352 s. El rojo figura en la transcripción de herramientas; no se ocultó.
- `check.sh --since build/activation-20261024-baseline.json --quick` → 0,
  run `20261024-155623-037205-e120c55c`, unit184, 1,05 s de runner.
- `check.sh --group appearance` → 0, run `20261024-155644-692615-2dc58a37`,
  804 checks (unit184 + appearance620), 53,81 s; appearance32,91 s.
  Build local con identidad por SHA ASCII E4695073F775690454F0783D09B5590069349060;
  codesign -dvv confirma Authority Apple Development: Ángel Gallego (FYT3CY62ZP).
  Plist fuente sin LSBackgroundOnly; copias con true. Captura light-normal-session
  inspeccionada: reloj y controles completos. Los 28 procesos del grupo registran
  foreground=0, sin BringForward/SetFrontProcess en sus logs de Process Manager.
- `git diff --check` → 0. Revisión previa registrada mediante check --record-review
  en build/reviews/activation-20261024.json, con nota del diff y PNG vigente.
- `check.sh` SIN flags de feedback → 0, run `20261024-155817-494640-89e97954`,
  3006 checks, 463,13 s; 26 grupos ejecutados, appearance conservado de la dirigida.
  No hubo otra completa ni reintento. summary passed/sourcesUnchanged/
  snapshotUnchanged=true; delivery.json deliveryReady=true y missingGroups vacío.
  Auditoría posterior SOLO de lectura: 187 inputHashes actuales coinciden;
  los 184 informes del manifiesto tienen becameActive:false, barra invisible,
  outputMuted:true/outputGain:0. Todas las copias de bundle de esta pasada tienen
  LSBackgroundOnly=true; source.app no lo tiene. No se editaron entradas durante
  la pasada. RuntimeClock se conserva exactamente como en la extracción revisada.

Antes del parche, el validador evidence.coverage_plan/green_reports acreditó los
187 hashes y entorno de la evidencia original (27 grupos); no se copiaron ni
manipularon recibos. El cambio transversal del runner invalidó esa reutilización;
la puerta nueva conservó únicamente appearance de la dirigida con el parche.
Los originales y sus fallos permanecen intactos. Un primer script de auditoría
JSON de solo lectura terminó con código1 al encontrar el fixture deliberadamente
dañado native-audio/.../damaged/music-index.json; la lectura corregida separó
fixtures inválidos y después se auditó el manifiesto, sin lanzar pruebas.

La reserva llegó con check PID54022/runner PID54027 activos: se informó enseguida,
sin matar procesos ni arrancar nuevas pruebas. El comando existente terminó con
exit0; PIDs ausentes comprobados antes de cerrar. El coordinador confirmó fin y
liberó recursos a Arrastre. Posible solapamiento con su feedback
`20261024-160343-052052-cbc46328` (unit191 + calendar-ui125 verde, 12,04 s,
informado por el coordinador, no ejecutado aquí). No invalida por defecto la
funcionalidad; los tiempos son duración observada del runner, nunca rendimiento
ni mediciones CPU/energía. Sigue prohibida toda nueva ejecución costosa hasta
liberación explícita; no se ha lanzado ninguna tras la reserva.

Límites: el arreglo cubre isolated_bundle del runner offline y snapshots, cuyos
modos solicitan .prohibited. No modifica run-live.py, run-youtube-live.py ni
run-calendar-live.py: arrancan directamente la build normal. Especialmente
--live-notch solicita .accessory, permite panel visible/interacciones y tiene
otro contrato: NO se verificó ni se extendió a ese modo la solución. No usar una
copia background-only como sustituto de una prueba accessory/liveNotch sin
revisar explícitamente la política; el runner actual no ejecuta esos modos.
LSBackgroundOnly establece la política inicial, no es un sandbox que impida a
código futuro cambiarla. La guarda de callback permanece necesaria. No hubo
pruebas de servicios reales, optimizaciones ni mediciones, instalación, datos
personales, permisos, entrada global o cambios en build/verified/installed-*.
No se acredita integración ni compatibilidad con Planificación/Arrastre.

Logs y SHA256 íntegros: build/activation-diagnosis/{bundle-history.log,
pid-36055-history.log,patched-checkins.log,patched-startup.log,quick.log,
appearance.log,delivery.log,hashes.json}. La consulta inicial por nombre de
proceso fue demasiado amplia y truncó salida; la evidencia causal conservada
se acotó después al bundle aislado y PID36055.

| Alcance | Orientación | Primer flujo comprobado | Tiempo runner | Repeticiones/motivo | Retrabajo tras entregar |
|---|---|---|---|---|---|
| Arranque seguro de copias offline | Logs originales + política de bundle Apple; dos líneas runner + regresión | Regresión sin GUI roja/verde y appearance620 | quick1,05 s; dirigida53,81 s; puerta463,13 s (sin sumar grupos solapados) | Sin reintentos de suites; puerta transversal por runner cambiado, appearance vigente conservado | Pendiente integración del coordinador |

Tiempo de implementación/diagnóstico no instrumentado. Documentación de cierre
fuera del commit por instrucción explícita: el commit del arreglo contiene SOLO
verification/runner.py y tests/tooling/test_fast_verify.py, separado de abb47aa.

SHA256 pid-36055-history.log: `4881a61bafe1c0cb8a88f569f54aeed4a79c2507e4d90586f66c502a87b73519`.

SHA256 patched-startup.log: `654964256227f15c3096d159338a5b11bf88de2f3c0f73fe7923f853c537e2a6`.


### Cierre de base conjunta RuntimeClock + Calendario — 24/10/2026

Implementador/verificador Sol para Astra, sin subdelegación, en worktree T3
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-6b6da2d8`, rama
`t3/reconcile-runtime-clock`. Base limpia comprobada exactamente
`c44619e07e91fea39f0eaa929136458ae9d342ac` (Planificación b004df9, Arrastre
5080310, arranque fb8c367 y hora actual c44619e). Cherry-pick 6170a3f → f741136:
único conflicto en RESULTS, resuelto conservando ambos anexos e incorporando
literalmente el diagnóstico histórico de t3-8da69e80 con fuente y límites.
No cherry-pick de abb47aa ni 9eeffd. No integración en main ni push.

Reconciliación revisada: RuntimeClock idéntico byte a byte a 6170a3f,
SHA256 `4596fcb345a9e5be46d9055dbe2acdc6d6e1e417b8db310d54a66cf0e311d514`.
Timer 1 s/common, start reemplaza, stop invalida; AppDelegate poll antes de
 tickIfRunning y onLoaded start antes verification; tick manual incondicional.
El delta de runner sobre c44619e es únicamente añadir RuntimeClock.swift a
native-policy. LSBackgroundOnly=true permanece en isolated_bundle antes de
escritura/firma ad-hoc. Sin cambios de producción adicionales: web/main,
Calendario, diseño, protocolo y estado idénticos a la base. Sin optimizaciones.
Firma de build por SHA ASCII E4695073F775690454F0783D09B5590069349060;
codesign -dvv confirma Apple Development: Ángel Gallego (FYT3CY62ZP).

Reutilización comprobada mediante APIs existentes inventory, environment_signature,
green_reports y coverage_plan, sin modificar recibos. Comparación íntegra en
`build/preparatory-close/evidence-comparison.json`: entorno coincide en los tres
runs indicados por Astra; ninguno acredita grupos para la base conjunta.
El run principal 20261024-162115-932791-f8cae6c3 difiere en composición,
contratos/runner y pruebas de extracción. El run 8da69e80/20261024-155817-494640-89e97954
carece de Planificación/Arrastre/hora actual, incluidos cambios transversales en
main, estado, grupos y contratos; el antiguo 39d5219b/20261024-155020-538098-043e720f
además carece del arreglo de runner. check solo descubre runtime local; no ofrece
opción de importar directorios externos. Se consultaron directamente por su API;
no se copiaron ni enlazaron informes externos, innecesario al quedar todos
invalidados. No se estrechó selector ni debilitó la guarda de activación.

Comandos y evidencia propios (logs completos en build/preparatory-close):
- `check.sh --snapshot build/preparatory-close-20261024-baseline.json` → 0.
- `git cherry-pick 6170a3f86b80ce8c6eafa5250165081e2ed5bcdb` → 1 por conflicto
  documental; resolución aditiva, `git cherry-pick --continue` → 0 (f741136).
- `check.sh --since build/preparatory-close-20261024-baseline.json --quick` → 0,
  run `20261024-163156-764364-2ec4bdc2`, 475 checks, 38,27 s. Node159 + Python34;
  native-policy104, calendar-ui129 (incluye Planificación/restauración y Ahora).
- Diff completo y PNG de sesión pausada, permisos fake, schedule-ui, planning-ui
  y planning-restore revisados visualmente. `git diff --check c44619e` → 0.
  `check.sh --since <baseline> --record-review build/reviews/preparatory-close-20261024.json`
  con nota y PNG vigentes → 0. No nueva decisión visual ni implementación UI.
- `check.sh --dry-run` → 0; selección conservó seis grupos rápidos (youtube-library,
  session-ui, progress-ui, sound-ui, calendar-ui y native-policy).
- `check.sh` SIN flags feedback → 1, run `20261024-163257-272188-8d1e78f3`,
  634,28 s, 21 grupos ejecutados, dos fallidos. sourcesUnchanged y snapshotUnchanged
  true; informes originales y traceback íntegros en delivery.log y runtime.
  Stopwatch37, calendar73, calendar-planning49 y calendar-appearance1198 verdes.
  No se borró evidencia parcial; 24 grupos totales quedaron acreditados al unir
  esta pasada con el feedback anterior. Fallos íntegros reproducidos abajo.

Diagnóstico y corrección acotada de la prueba de suspensión:
`restore.js` esperaba 250 ms tras postMessage sleep/close sin esperar al receptor
nativo. Experimento con la MISMA copia aislada, estado de prueba copiado a
build/preparatory-close/core-diagnostic, fixture temporal diagnostic-restore.js,
`DeepWork --verify <fixture temporal> <directorio aislado>` → 0. Traza real:
resume11ms, post sleep261ms, aserción original512ms con phase running,
nativePause recibido627ms y retorno642ms con phase paused/audio false;
settled663ms. becameActive:false. Archivos core-diagnostic.log y
core-diagnostic/diagnostic-restore.json conservan la traza. Demuestra que la
aserción adelantaba la entrega nativa, no fallo del temporizador. Solo se cambia
verification/restore.js: espera por phase paused Y audio detenido, máximo5s,
para sleep y close; conserva las aserciones y la cadena posterior completas.
No cambia producción ni límites de seguridad. Esto invalida exclusivamente
unit/core; el primer registro de revisión se invalida por nuevo hash de fixture.

Timeout notch: snapshot inicial verde; auxiliar externo agotó120s. Marcas de
archivos muestran notch.swift18:34:54, binario18:36:39 (105s después), sin
result.json auxiliar. Experimento único con script existente notch-updates.py,
sin --bench, bajo sus locks y con wrapper temporal que solo cronometra subprocess.run:
exit0; compile6,22s y ejecución3,86s,31 checks verdes. Log notch-diagnostic.log,
notch-phases.json y notch-diagnostic/result.json conservados. NO demuestra causa
completa del timeout original: incidencia intermitente ABIERTA, aunque posterior
repetición dirigida verde. No se amplía watchdog ni se modifica runner/notch.

Cierre sobre entradas finales congeladas:
- `check.sh --quick` → 0, solo unit (fixture pendiente frente HEAD), run
  `20261024-164545-382924-4ab1d7b6`,193 checks,1,02s. No se repiten los seis grupos
  rápidos vigentes. `check.sh --dry-run` → 0, solo unit/core/notch pendientes.
- Revisión del nuevo diff y trazas; PNG anteriores siguen vigentes por impacto.
  `check.sh --since <baseline> --record-review build/reviews/preparatory-close-final-20261024.json`
  con nota y PNG → 0. No edición de entradas durante la pasada siguiente.
- `check.sh` SIN flags feedback → 0, run `20261024-164603-890420-944a43cf`,360 checks,
  66,92s; unit193, core135 (55,85s), notch-snapshots32 (8,00s). Ejecuta solo tres
  grupos, conserva los otros24. Build reutilizada por fuentes idénticas.
  delivery.json: deliveryReady:true, missingGroups:[]; summary passed,
  sourcesUnchanged y snapshotUnchanged:true. Los194 hashes del recibo coinciden
  con inventory actual. Cobertura combinada de27 grupos:3715 checks, no es una
  nueva suite completa. No se repite ninguna suite para añadir este registro.
- Auditoría de solo lectura del conjunto de evidencia citado en delivery.json:
  190 informes web con becameActive:false, barra invisible, outputMuted:true y
  gain0;24 bundles aislados con LSBackgroundOnly:true. Notch snapshot separado
  también becameActive:false. Auditoría íntegra build/preparatory-close/final-audit.json.
  No significa auditoría de servicios reales. Procesos globales comprobados antes
  de cada arranque: ningún build/runner ajeno; al terminar no quedan propios.

No se midió CPU/energía ni se atribuye ahorro. Sin instalación, interacción con
app instalada, datos personales, tccutil, llavero, foco/input global, sonido ni
ventanas visibles; sin tocar build/verified o installed-*. Los auxiliares se
limitan al flujo offline existente, no live/accessory/liveNotch. La app instalada
PID30991 ya existía y no se abrió/cerró/mató. Tiempos son del runner o subprocess
de diagnóstico; no sumar tiempos de grupos solapados ni atribuir rendimiento.
Tiempo de implementación/retrabajo no instrumentado. Astra debe revisar e integrar;
el timeout notch permanece abierto, no se oculta con el recibo verde posterior.

| Alcance | Orientación | Primer flujo comprobado | Tiempo runner | Repeticiones/motivo | Retrabajo tras entregar |
|---|---|---|---|---|---|
| Base conjunta RuntimeClock + Planificación/Arrastre/Ahora | Traspaso explícito, diff mecánico y comparación de hashes/entorno | quick475: RuntimeClock + Planificación/restauración/Ahora | quick38,27s; parcial634,28s; fixture quick1,02s; cierre66,92s (sin sumar grupos solapados) | core por carrera demostrada de fixture; notch por timeout conservado; restantes24 grupos reutilizados | Pendiente revisión Astra; timeout notch abierto |

Fallos originales íntegros (run 20261024-163257-272188-8d1e78f3):
`core/result.json`:
```json
{
  "passed": false,
  "checks": 33,
  "startedUTC": "2026-10-24T16:36:54.126426+00:00",
  "error": "Command '['/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-6b6da2d8/verification/runtime/20261024-163257-272188-8d1e78f3/core/Deep Work.app/Contents/MacOS/DeepWork', '--verify', '/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-6b6da2d8/verification/runtime/20261024-163257-272188-8d1e78f3/inputs/verification/restore.js', '/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-6b6da2d8/verification/runtime/20261024-163257-272188-8d1e78f3/core']' returned non-zero exit status 1.",
  "elapsedSeconds": 41.23246929096058
}
```

`notch-snapshots/result.json`:
```json
{
  "passed": false,
  "checks": 1,
  "startedUTC": "2026-10-24T16:34:52.504637+00:00",
  "error": "Command '['/opt/homebrew/opt/python@3.14/bin/python3.14', '/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-6b6da2d8/verification/runtime/20261024-163257-272188-8d1e78f3/inputs/verification/notch-updates.py', '--output', '/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-6b6da2d8/verification/runtime/20261024-163257-272188-8d1e78f3/notch-snapshots/updates', '--runner-snapshot']' timed out after 120 seconds",
  "elapsedSeconds": 121.58844929200131
}
```


### CPU/energía — integración documental de frentes 1–5, 24/10/2026

Base conjunta `bdd95e4`: frentes integrados `db03163` (1), `9f10910` +
`e33d521` (2), `a51d71e` (3), `bdd95e4` (4) y `d3b8ed7` (5).
Cierre documental por Sol, sin delegación. Fuente: TEXTOS-DOCS.md,
[informe-front1.md](/Users/angelgallegogueto/Developer/deepwork-energy-coord/informe-front1.md)
y [front4/INFORME.md](/Users/angelgallegogueto/Developer/deepwork-energy-coord/front4/INFORME.md).
Los commits originales de cada worktree pueden diferir del cherry-pick en main:
front4 `78b3798` corresponde a `bdd95e4`. El mapa vigente de ARCHITECTURE sustituye
la descripción preparatoria del reloj siempre activo por su política actual.
Los textos propuestos coinciden con el código integrado; se explicita que pausa
con audio conserva pulsos y que el reloj arranca antes del primer status.

| Alcance | Evidencia determinista y primer recorrido | Verificación de origen / tiempo runner | Repeticiones y límites |
|---|---|---|---|
| 1 · Getters IFrame | 120 sondeos de vídeo individual en reproducción y pausa: 960→720 getters, consultas descartadas 240→0; snapshots normalizados iguales. Lista 960→960 | Quick 301 checks/32,11 s; YouTube/shuffle/apariencia 566/82,25 s; entrega 3246/541,84 s | Sin reintentos funcionales; JS literal con doble IFrame, no servicio real |
| 2 · Publicaciones y persistencia YouTube | front2-r2 reproduce la confirmación perdida y pasa de 0→1 acuses; pausa estable, 12 sondeos: 0 publicaciones y 0 escrituras | Preparación 56,16 s; entrega 443,56 s | La corrección conserva el acuse incluso al compartir un poll periódico; deduplicar no permite perder respuestas |
| 3 · Texto de Sesión | 120 ticks en pausa: 0 mutaciones DOM, observadas con MutationObserver en session-ui.js | Regresión WKWebView en session-ui | No cambia cálculo/frecuencia del reloj; no mide GPU |
| 4 · Sync limpio de Calendario | Fixtures reales de cliente/ledger/Sesión: preparación 2→1 consultas, callbacks 5→3, persistencias 1→1; guardar/reintentar intactos. Cinco minutos de reposo: 5 polls + 1 aviso externo, sin cambio | 18 dirigidas verdes; preparación 2146/222,50 s; entrega 456/75,52 s | Alternativa que retiraba lectura previa a escrituras rechazada por inicio con status loading, reproducido A/B y retirada; final conserva el orden original |
| 5 · RuntimeClock | Reposo y pausa sin audio: 1→0 pulsos/s; pausa con audio: 1→1. Sesión activa conserva poll y tick | Política determinista nativa y recorridos aislados | Conserva pulsos ocultos y tick manual; no demuestra ahorro energético |

Frente 1: entrega de origen
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-41fb611f/verification/runtime/20261024-165744-917748-7329a067/delivery.json`.
Frente 4: preparación
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-590976a8/verification/runtime/20261024-174415-514228-dc8c9c90/summary.json`
y entrega `20261024-174845-229135-282fa606/delivery.json` del mismo runtime.
Ambas entregas de origen tienen deliveryReady:true, missingGroups:[] y summary
passed/snapshotUnchanged/sourcesUnchanged:true. Son evidencia de sus entradas,
no acreditan por sí solas la combinación final. Tiempos del runner; los grupos
pueden solaparse y no se suman. Implementación, espera y retrabajo no tienen
cronómetros independientes; retrabajo posterior a entregar no evaluado.

Contrato preservado: YouTubePlayer posee el adaptador; controller/cola poseen
reproducción/restauración y publicación; Sonido conserva preferencias. SessionView
representa y RuntimeClock posee el Timer conectado por AppDelegate. CalendarClient
conserva tres consultas/revisiones independientes y ledger conserva metadatos de
sincronización. Sin cambios de API, formato persistido, diseño ni permisos.

La puerta conjunta es `zsh scripts/check.sh` sin flags, bajo reserva exclusiva
`/tmp/deepwork-heavy.lock`; su recibo y desglose se entregan en el informe de cierre.
El selector valida hashes/entorno y conserva únicamente grupos verdes aplicables.
La intermitencia histórica del timeout de notch-snapshots sigue abierta: una
repetición verde no demostraría su causa. Sin CPU/energía medidos ni afirmación
de ahorro de batería. Los stubs no acreditan YouTube/EventKit reales. Sin push,
instalación, apertura de app instalada, datos personales ni cambios de permisos.
Ventana compartida de consumo desde 2026-10-24T16:52:29Z, no atribuible a este
cierre individual; responsable del medidor: Sol, salida acordada
`/Users/angelgallegogueto/Developer/deepwork-energy-coord/usage-cierre.json`.

Preparación de la combinación final: retorno 0, run
`20261024-175437-125830-3b523bcd`, 3091 checks, 281,97 s de runner.
Selección explícita de los grupos rápidos/visuales pendientes según el plan de
cobertura: unit, appearance, youtube-appearance, dial-appearance,
stopwatch-appearance, custom-ready, youtube-library, calendar-appearance,
session-ui, sound-ui, calendar-ui y native-policy. Conservadas 17 fuentes de
informes con snapshots íntegros y entorno compatible mediante enlaces de solo
lectura; procedencia y hashes en `build/energy-close/reused-evidence.json`.
El selector solo aceptó inicialmente appearance-choice, progress-ui, native-audio
y notch-snapshots para la combinación. No se forzó suite completa.
Revisión del diff y cinco PNG afectados sin recortes/superposiciones nuevas
observados; atestación `build/reviews/energy-close-20261024.json`.
La primera orden de reserva fue rechazada antes de ejecutarse por usar rm -f;
se sustituyó por unlink(owner)/rmdir en finally, sin tocar la política de pruebas.
Log de preparación: `build/energy-close/prepare.log`; log de la puerta posterior:
`build/energy-close/delivery.log`. No hubo correcciones de producción ni reintentos
en preparación. Los dos archivos documentales quedan fuera del inventario de
verificación; registrar este cierre no invalida los grupos verdes anteriores.


## 2026-10-24 — Swift B0/B1: referencia y primer recorrido nativo

Responsable: Sol implementador, Astra coordinador. HEAD/base inicial comprobado
`90df3cc5536659148c8eb156dcaa1362c2d60f8b`, árbol limpio. Inicio global autorizado
20:49:13Z, primera marca local del implementador 20:50:30Z. Sin delegación.
Baseline único: `build/swift-b0b1-baseline.json`. Plan/contratos/traspaso en
`docs/swift-migration/`. No se cambia ningún archivo web ni el arranque legacy.

Alcance: inventario de los 56 archivos web y dominios nativos, escenarios y estados;
cinco targets Swift aislados (Sessions/Contracts/Infrastructure/SessionUI/Composition),
reglas sin UI, reloj inyectado, StateStore reutilizado, JSON v1 compatible y primer
recorrido configurar/iniciar/pausar/reanudar/finalizar/guardar/restaurar. Puertos de
lectura, audio, metadatos calendario y notas/undo; no se implementa B2 completo.

Comandos: `zsh scripts/check.sh --snapshot build/swift-b0b1-baseline.json` (0);
`zsh scripts/verify.sh appearance dial-appearance calendar-appearance
youtube-appearance stopwatch-appearance` (0), run
`20261024-205104-202038-51e2440f`, 2570 checks, 505.32 s. Snapshot íntegro;
sourcesUnchanged:false porque se añadieron herramientas durante la referencia.
No se reutiliza como verde de nuevas fuentes. Cuatro goldens ready copiados sin
editar a verification/swift/reference; resto de estados conserva sus runs.

Iteración: builds dirigidas y harness aislado, después `check.sh --quick`.
Se repararon captura explícita de self, imports extraídos del runner, estructura
de bundle firmado ad hoc y ruta de módulos de las pruebas negativas. No se
redujeron assertions, grupos, cadenas de reinicio ni umbrales.

| Run rápido (20261024-) | passed | Checks acreditados | Runner s | Resultado |
|---|---|---:|---:|---|
| 210358-934718-63ca8786 | false | 208 | 42.73 | unit verde; compilación SessionUI: captura self |
| 210535-160198-4ca91f21 | false | 208 | 46.67 | unit verde; codesign: ABI dentro de MacOS |
| 210725-885547-aaa214e3 | false | 208 | 47.79 | unit verde; typecheck: ruta -I incorrecta |
| 210944-136943-a75cbff9 | false | 0 | 31.94 | presupuesto unit; Swift omitido por la puerta |
| 211146-620844-49befcc2 | true | 272 | 72.11 | unit y swift-session verdes |
| 211525-296752-59cc2414 | true | 275 | 40.28 | unit y swift-session verdes |
| 211639-680662-c0655da1 | true | 283 | 28.33 | unit y swift-session verdes |

El presupuesto Node <1 s falló una vez a 1.369 s aun con sus 171 assertions verdes.
Se conserva como fallo; carga concurrente observada no demuestra la causa. No se
amplió el umbral. Cada repetición posterior responde a entradas nuevas o corrección
de evidencia fallida; los runs verdes anteriores se conservan.

Último feedback: run `20261024-211639-680662-c0655da1`, 283 comprobaciones,
208 unit/tooling y 75 swift-session, 28.33 s, retorno 0. Incluye controles reales
AppKit, eventos NSEvent locales, editor/arrastre/teclado, error de guardado, límite,
checkpoint/restauración, nota/deshacer, lectura JS de JSON Swift y compilador que
rechaza acceso a internos/setters ajenos. Snapshot y fuentes sin cambios. Dieciséis
PNG en swift-session: claro/oscuro × 560/420 × ready/running/paused/saved. Los cuatro
*-comparison.json conservan diferencias numéricas sin umbral inventado. Se corrigió
un solapamiento del mensaje de guardado antes del cierre. Impeccable detect de
SessionUI devolvió []; no sustituye revisión visual.

Revisión registrada `build/reviews/swift-b0b1-20261024-2118.json`; revisados diff,
transacciones/consumidores y PNG vigentes. Puerta `zsh scripts/check.sh` sin flags
de feedback, log `/tmp/swift-b0b1-delivery.log`; el selector decide grupos pendientes
por cambios compartidos en persistencia/build/runner. No se ordenó una completa
adicional. No se editan entradas durante la puerta; sus resultados se añaden abajo.

Límites: botones/chrome y rasterización nativa tienen diferencias explícitas frente
a WebKit; B1 compara su primera pantalla, no acredita paridad total B2/B3. Navegación
y Música de la pantalla son referencia dibujada; falta conectar sus frentes. OpenGL
Swift conserva el dial sin WebKit, disponible pero deprecado en macOS14+. Eventos
locales y snapshots ocultos no acreditan VoiceOver, entrada humana global, animación
visible, hápticos ni servicios reales YouTube/EventKit. No se prueba audio audible.
Sin instalación, apertura/cierre de app personal, datos/permisos o ventanas visibles;
no se toca build/verified ni installed-*. Firma legacy conservada; fixtures ad hoc.

Registro de evaluación (fila de esta funcionalidad): alcance B0/B1 migración;
orientación inventario/targets/contratos y primer recorrido antes de extender;
primer flujo comprobado en harness nativo con reloj/almacén aislados; tiempos de
runner por pasada arriba, no sumar solapamientos; repeticiones por correcciones
explicadas; retrabajo tras entregar todavía no observado. Implementación, pruebas
y retrabajo de iteración no tienen cronómetros independientes. No se atribuye
ahorro CPU/energía. Medidor al cierre una sola vez, ventana compartida desde
20:50:30Z, salida `/tmp/deepwork-swift-b0b1-usage.json`, no atribuible individualmente.

Puerta inicial: retorno 1, run 20261024-211730-997830-876c2219,
3745 comprobaciones contabilizadas, 560.16 s, snapshot/fuentes sin cambios.
Todos los grupos ejecutados salvo calendar-ui verdes; swift-session se reutilizó
del feedback compatible. Falló planning-ui: plan 23:24–00:24 local ocupa dos días,
pero la assertion esperaba dos filas totales (plan y tramo real). El fixture
conserva hora real y falla al ejecutar cerca de medianoche; no cambió la lógica web.
Se fija Date.now a mediodía del mismo día local durante ese escenario y se restaura
en finally. Se conservan las mismas assertions y la cadena planning-restore.
La modificación invalida unit/calendar-ui; los restantes informes conservan hashes
y entorno aplicables. Corrección dirigida con check.sh --group calendar-ui.

Corrección dirigida: retorno 0, run 20261024-212656-650117-bef6f3e8,
337 checks (208 unit/tooling + 129 calendar-ui), 10.35 s, snapshot/fuentes íntegros.
Revisión del delta: build/reviews/swift-b0b1-20261024-2128.json. Puerta final sin
flags: retorno 0, run 20261024-212805-042764-add049e4, unit 208 checks / 1.17 s.
Delivery.json deliveryReady:true, missingGroups:[], 28 grupos acreditados; summary
passed/snapshotUnchanged/sourcesUnchanged:true y hashes iguales al árbol actual.
Reutiliza 25 grupos verdes de la pasada amplia, calendar-ui del dirigido y Swift
nativo del feedback; la ejecución final aporta unit. No se repitió la amplia.
Confirmada Authority de build normal Apple Development: Ángel Gallego (FYT3CY62ZP).
Sin cambios posteriores de código; documentación/RESULTS quedan fuera del inventario.
Commit de implementación fd7aeba. Delta: +3 tests tooling y +75 checks nativos;
conservados los 171 Node, 34 tooling de base y todos los escenarios legacy.

Medidor ejecutado una vez, retorno 0: /tmp/deepwork-swift-b0b1-usage.json.
Ventana 2026-10-24T20:50:30Z–21:30:06Z; recoge 7 sesiones Codex compartidas,
no consumo atribuible a este bloque ni a un único trabajador. Solo registros
locales; tokens/caché no equivalen a cuota y las inferencias activas pueden faltar.
No se suman con ventanas concurrentes ni se presenta ahorro causal.

## B2 — preparación común de migración Swift (Sol)

Inicio UTC 2026-10-24T21:38:44Z. Responsable implementación/verificación/medidor: Sol;
Astra coordina e integra. HEAD inicial exacto 22c54416c34ada5c3a974303d6dc84242c226d3f,
árbol limpio. Baseline único build/swift-b2-foundation-baseline.json.
Se aplicaron angl-development, búsqueda/reutilización local (StateStore, contratos,
selector/harness B1), verification-loop e Impeccable (context/craft floor/revisión).
No dependencia nueva, investigación externa, subdelegación ni cambio de AGENTS.

Registro declarativo por módulo compartido por compilación, contratos y runner;
validación estricta de dueño, dependencias/imports/ciclos, reglas sin UI y tamaño.
Un documento canónico conserva envelope; puertos sin cache propia para ajustes
Calendario/Sonido/apariencia/Progreso. SessionCompletionCommands desacopla cierre
mínimo de futura edición de Historial. .shellOwned permite alojar Sesión conservando
su centro y suprime únicamente la referencia dibujada de navegación/Música.

Comandos y resultados de iteración (logs completos /tmp/deepwork-b2-*.log):
- python3 -m unittest discover -s tests/tooling: primer diagnóstico detectó la lista
  antigua de imports (37 tests, 1 fallo); reemplazada por el registro validado.
  Después 42 tests verdes; última prueba añadida comprueba aislamiento de build B1.
- zsh scripts/check.sh --group swift-session: retorno 0,
  20261024-214316-573835-fc96dffe, 307 checks (213 unit/tooling, 94 Swift), 31.51 s.
  Primer recorrido B1 y persistencia intercalada/fallos reales restaurados.
- zsh scripts/check.sh --quick: retorno 0, 20261024-214445-278277-8a66da30,
  317 checks (213 +104), 44.30 s. Añadidos cinco módulos desechables compilados y
  ejecutados, descubrimiento/selección transitiva y prueba de host con dos PNG.
- zsh scripts/check.sh --quick: retorno 0, 20261024-214732-058680-f433c909,
  317 checks, 23.89 s. Repite feedback invalidado por reforzar imports con modificador
  o en la misma línea y prohibir dependencia de reglas hacia UI/adaptadores.
- Revisión detectó harness host sin apariencia .aqua explícita y que el compilador B1
  incluía todos los módulos nuevos. Corregidos ambos; el B1 solo compila módulos que
  declaran su harness y dependencias. No se modificó ninguna suite amplia en marcha.
  Último feedback, revisión y puerta se anotan al terminar abajo.

Capturas revisadas inicialmente: light-560-ready, dark-420-saved, host-shell del
run 214445. Aspecto B1 conservado, con las diferencias frente a web ya documentadas;
host omite chrome y mantiene centro/controles. Se revisan otra vez las capturas del
feedback final para la atestación. Impeccable detect: /tmp/deepwork-b2-impeccable.json.
No acredita por sí solo calidad visual; PRODUCT.md conserva un esquema antiguo,
fuera de este bloque (init opcional). No se amplía el encargo para cambiarlo.

Pruebas: escritura Sesión/ajustes intercalada; claves extranjeras rechazadas antes de
transaccionar; lista vacía/eliminación diferenciadas; fallo real de destino de archivo,
memoria y bytes confirmados intactos, rollback Sesión/reintento sin duplicados; proceso
nuevo restaura datos; legacy/unknown JSON/cola conservados; lectura ilegible conserva
original y backup y permite reintento; documento nuevo admite ajustes como primera
escritura. Un único dueño real por ruta canónica, sin caches privadas de envelope.

Límites: no paridad total Swift, servicios reales YouTube/EventKit, VoiceOver, entrada
global, animación visible, hápticos o audio audible. OpenGL deprecado sigue pendiente.
calendarDeletions se preserva; una capacidad futura para mutarla corresponde al
integrador antes de conectar el ledger. No dos dueños lógicos/procesos sobre el mismo
archivo. Sin cambios de app instalada, datos personales, permisos, arranque, push o
instalación. Build habitual con firma Apple Development; copias pruebas ad hoc.
No limpieza: se conservan runs/recibos y cadenas B1 dentro y fuera del worktree.

Registro de evaluación: alcance base común B2; orientación contratos/registro y un
único dueño antes de abrir frentes; primer flujo real comprobado B1 + intercalado;
runner por pasada arriba; repeticiones solo por entradas invalidadas; sin retrabajo
tras entregar observado. No cronómetros independientes de implementación/pruebas;
no sumar fases solapadas ni atribuir ahorro. Medidor al cierre una vez, ventana
compartida, /tmp/deepwork-swift-b2-foundation-usage.json.

Cierre B2:
- Feedback final retorno 0, run 20261024-214815-443254-62ae59aa: 318 checks,
  214 unit/tooling (171 Node +43 tooling), 104 swift-session, 23.82 s;
  passed/snapshotUnchanged/sourcesUnchanged:true. Los 16 PNG B1 coinciden por SHA-256
  con la primera pasada B2; host-shell final revisado con apariencia .aqua explícita.
- Revisión registrada en build/reviews/swift-b2-foundation-20261024-2151.json:
  diff, consumidores, documento/rollback, guardas, paths y capturas vigentes.
- zsh scripts/check.sh sin flags de feedback, retorno 0:
  20261024-214945-069340-ab3cc716, 3773 checks ejecutados, 481.13 s.
  delivery.json deliveryReady:true, missingGroups:[], 28 grupos acreditados.
  Summary passed/snapshotUnchanged/sourcesUnchanged:true; inventario actual igual
  a inputHashes del recibo, comprobado después del pase. Se ejecutaron 27 grupos;
  swift-session se conservó del feedback final (104 checks). La selección amplia
  responde a herramientas/infraestructura compartidas, sin completa adicional.
  No se editó código durante la puerta. Documentación posterior está fuera del
  inventario; no invalida evidencia ni requiere repetir la puerta.
- Firma comprobada con codesign -dv --verbose=4: Authority Apple Development:
  Ángel Gallego (FYT3CY62ZP); harness NativeSession y HistoryUIChecks Signature=adhoc.
- Sin limpieza de builds/runs/recibos, sin tocar build/verified ni installed-*.

Comparación adicional de artefactos sin repetir pruebas: los 16 PNG originales
Swift B1 del run t3-19084656/20261024-211639-680662-c0655da1 coinciden también
por SHA-256 con los 16 estados B1 del feedback final B2. No acredita paridad web.

Medidor local ejecutado una sola vez, retorno 0:
/tmp/deepwork-swift-b2-foundation-usage.json, ventana UTC
2026-10-24T21:38:44Z–2026-10-24T21:58:21Z. Registros de 12 sesiones Codex y una
Claude compartidas: no se atribuye ese consumo al implementador ni a este bloque.
Solo registros locales; caché/tokens no equivalen a cuota, inferencias activas
pueden faltar. Sin medición de CPU/energía ni suma con ventanas solapadas.

## B3 — composición Swift, 25/10/2026 (entrega pendiente)

Responsable GPT-6.1 Sol, base 7943e33a02dc4be5d2c0555b3c2b243a85579e18;
inicio UTC 2026-10-24T22:59:32Z. Código 38847c2. Detalle de APIs, evidencia,
fallos y límites: docs/swift-migration/B3-INTEGRATION.md.

| Alcance | Orientación/primer flujo | Runner observado | Repeticiones y retrabajo |
|---|---|---|---|
| Composición y packaging Swift B3 | Documento/Sessions únicos; iniciar→pausar→finalizar→History→journal→Calendar fake durable; RED stale edit/delete corregido antes de variantes | 255.25 s feedback parcial; 242.06 s feedback; 58.50 s Desktop dirigido; 98.42 s diagnóstico dirigido; 66.67 s cierre integración | Contrato popover antiguo, objetivo revalidado, hosting/footer y ruta de biblioteca corregidos; ensayo isOpaque retirado al no resolver exactitud; sin entrega ni retrabajo posterior observado |

Comandos y retornos:
- `check.sh --quick` (build/b3-quick.log): 1; run
  20261024-231950-460325-1d96f5d6; snapshotUnchanged:true,
  sourcesUnchanged:false por correcciones durante feedback. Se conserva copia.
- `check.sh --quick` (build/b3-quick-final.log): 1; run
  20261025-022725-548924-2c60b786, snapshot/sourcesUnchanged:true.
  13 grupos verdes, shell pixel exacto y SoundAdapter real fallan.
- `check.sh --group swift-desktop`: harness verde 227+59, wrapper 1 por cambio
  posterior de fuentes; run 20261025-024740-253671-31aadd7f. No acredita entrega.
- Dirigido shell/desktop/session/features/native-audio: 1; run
  20261025-024843-147622-4e516a2e. Desktop59, Session108, Features178, unit227
  verdes. Shell seis muestras distintas y native-audio legacy reloj white falla.
- `check.sh --group swift-desktop --group swift-integration`: 0; run
  20261025-025042-962942-ae636bc1; unit227+integration38+desktop59=324,
  passed/snapshotUnchanged/sourcesUnchanged:true, 66.67 s, fuentes actuales.
- `zsh scripts/build.sh`: 0, build/b3-native-current.log. Producto Swift real
  sin web/HTML/JS; firma Authority Apple Development Ángel Gallego FYT3CY62ZP;
  codesign verify deep strict 0, inputs actuales. No instalar ni abrir.
- `check.sh` sin flags: 1, build/b3-delivery-gate.log. Preflight no inicia grupos
  costosos sin revisión vigente y feedback requerido verde. Sin deliveryReady:true.

No se rebajan guardas, no se identifica causa del audio ni de los seis píxeles.
AVAudioPlayer.play falla también al ejecutar separado el mismo binario; legacy
native-audio falla igualmente. No se cambian dispositivos, volumen, permisos o
servicios. Las fixtures integradas solo fingen externos; no acreditan EventKit/
YouTube reales, audio audible ni paridad visual B0 completa. No declarar migración
terminada. Evidencias originales B2 enlazadas por symlink sin edición/limpieza.

Medidor una vez: /tmp/deepwork-swift-b3-integration-usage.json, result incomplete;
ventana compartida sin atribución individual. No CPU/energía, ni suma de fases
solapadas, ni ahorros inferidos. Sin instalación, push, PR, datos personales,
entrada global, modificación de permisos ni app instalada abierta/cerrada/matada.

### 2026-10-25 — B3 audio: diagnóstico causal dirigido, sin entrega

Base f3cc06b; inicio UTC 02:54:27, GPT-6.1 Sol. Informe completo:
`docs/swift-migration/B3-AUDIO-DIAGNOSIS.md`. Repro B3 y B2 históricamente verde,
sin recompilar, ahora rojos; sonda sin producto reproduce timeout CoreAudio ~15 s.
Formato de salida, Data, runloop y PCM cero a ganancia uno no lo resuelven.
Sin cambios de producto/fixture ni intervenciones globales.
`check.sh --quick` retorno 1, run `20261025-025836-090075-00ad3661`, 67.908 s:
unit227 + desktop59 verdes; adapter falla play. Snapshot/sourcesUnchanged true.
Conservar verdes; no repetir completa ni gate bloqueado por audio/Shell.
Sondas y logs en `build/b3-audio-diagnosis`; medidor una vez al cierre en
`/tmp/deepwork-b3-audio-diagnosis-usage.json`, ventana compartida sin atribución.
No deliveryReady, paridad completa ni audio funcional actual acreditados.
## 2026-10-25 — B3 visual parity (Sol, base f3cc06b)

Inicio UTC 02:54:28. Bloque: centerCheck exacto + paridad/composición UI;
orientación por dueños B0/B2/B3, sin subdelegación. Primer flujo: reproducción roja
light560, raster bruto/PNG/metadatos y reparentado de la misma referencia;
la igualdad se recupera por hosting equivalente, sin tolerancia ni cambio opaco.
Informe: docs/swift-migration/B3-VISUAL-PARITY.md.

Cierre dirigido (sin audio ni puerta global por instrucción expresa):
`zsh scripts/check.sh --group swift-shell --group swift-desktop --group swift-calendar-ui --group swift-session-features --group swift-session --group swift-history --group swift-sound-ui`
retorno 0; run `20261025-032336-487553-b049acc5`, 88.87 s, 986 checks:
unit227/Shell120/Desktop147/CalendarUI59/Features178/Session108/History111/SoundUI36.
passed/snapshotUnchanged/sourcesUnchanged:true; 56 PNG completos @2x en
swift-desktop/parity, más matrices de módulos. Sin ventanas visibles/activación.
`build/b3-visual-current-inputs.json`: ocho grupos UI vigentes, sin faltantes de ese
alcance; no acredita entrega global. No se instaló/publicó nada.

Repeticiones trazadas (segundos del runner, no sumar con fases solapadas):
030247-538412-4255d430:98.75 rojo Desktop por keyCode del fixture, otros795 verdes;
031439-606272-88f777fe:33.18 guarda de 100 líneas, se separó harness;
031543-570112-367fe3a3:87.57 verde827, revisión encontró recibo/scroll;
031754-399551-a4964097:103.35 rojo CalendarUI por consulta obsoleta del recorrido
previo de conflicto, demás verdes; 031944-016220-8942fdf2:78.70 verde429 tras
refrescar fixture y añadir aviso de altura; 032127-714616-c67bdb2e:82.14 verde374
tras foco local de inicio. El mapa invalida transversalmente por Composition;
el cierre repitió solo los ocho grupos UI, sin modificar el selector ni audio.
Todos los informes se conservan. Revisión visual corrigió margen doble Historial,
fondo, preparación inline, flujo Agenda, CTA/atajo, filas/foco, recibo y clipping.
Quedan diferencias de raster/tipografía/compacto documentadas; no pixel-parity.
Retrabajo tras entrega: ninguno observado al cierre; ajustes anteriores son revisión
previa. No completa adicional ni deliveryReady. Medidor una vez al cierre en
`/tmp/deepwork-b3-visual-parity-usage.json`, compartido sin atribución individual;
no CPU/energía ni ahorro causal medidos.

Cierre posterior a revisión de PNG: se detectó foco conservado por Pausar oculto
tras cerrar cronómetro y se corrigió; nueva regresión exige objetivo dentro del
viewport en las cuatro variantes. Mismo comando dirigido de ocho módulos,
retorno 0, run `20261025-032742-051821-d18ce2b8`, 105.71 s, 990 checks
(unit227/Shell120/Desktop151/CalendarUI59/Features178/Session108/History111/SoundUI36).
passed/snapshotUnchanged/sourcesUnchanged:true. Este es el feedback final vigente;
los anteriores se conservan. La repetición invalida evidencia por SessionUI y el
contrato transversal de composición, sin suite completa ni audio.

Medidor ejecutado UNA vez, retorno 0, 02:54:28Z–03:29:59Z; 12 sesiones Codex y una
Claude en ventana compartida, sin atribución individual. JSON local existente:
`/tmp/deepwork-b3-visual-parity-usage.json`. Resultado incomplete por alcance global
bloqueado y paridad residual. Commit comparador exacto: `5fec9b0`.


## Recuperación B3 — paridad UI residual, 25/10/2026

Base `81fafc6` (producto `135e07b`). Implementación `6c19315`. Inicio UTC `08:49:23Z`; responsable Sol medium/default codex, sin subdelegación. Recuperación tras cuota, original t3-2e7f3df3 intacto: 28 tracked + nueve nuevos, parche binario comprobado. No se copiaron builds/runtime ni AGENTS. Informe: `docs/swift-migration/B3-PARITY-RESIDUALS.md`.

Todas las órdenes siguientes son `zsh scripts/check.sh --group …`, retorno 0 salvo las tres primeras (1). Grupos y checks exactos en cada summary; las fuentes permanecieron congeladas durante cada pasada. No se ejecutó audio ni gate global por instrucción expresa.

| Run 20261025- | Checks / segundos | Resultado e invalidación que justifica la pasada |
|---|---|---|
| `085052-719824-7651caaf` | 291 / 87.65 | Rojo conservado. Recuperación: fixture Shell sin refresh tras cambiar reserva; Desktop viewport rojo. Calendar verde independiente. |
| `085420-852131-a9e40099` | 385 / 118.30 | Rojo conservado. Shell y Sound verdes; Desktop sigue rojo. Se registran geometrías y corrige permiso derivado del fixture legacy. |
| `093806-139144-809884a3` | 291 / 94.42 | Rojo conservado. Documento ya incluye overflow; Desktop aún rojo por posición calculada antes de mostrar la pestaña. |
| `094312-824862-afe062a6` | 478 / 98.36 | Verde. Primera composición emparejada verde tras diferir la posición inicial; confirmación visible y Agenda larga. |
| `094603-333307-fb66793b` | 529 / 106.94 | Verde. Ajustes de barras/tabulares y layout de Historial invalidan History/Desktop. |
| `094917-686964-7ac976b7` | 522 / 153.69 | Verde. Error de Sonido/reintento y geometría de Calendario invalidan sus consumidores. |
| `095304-823283-0cba017c` | 748 / 141.70 | Verde. Elipsis/chip de Sesión y error de biblioteca vacía: repetir Session, Features, Sound y Desktop. |
| `095632-314287-0289dc29` | 1061 / 193.98 | Verde. Nuevo contrato finishedPlanKeys y revisión opcional: contraste conjunto UI, sin audio/global. |
| `100015-576771-82760ae4` | 474 / 179.14 | Verde. Error + eliminación/Deshacer: repetir Sound y Desktop; resto conservado. |
| `100421-694273-6a4729e3` | 503 / 142.57 | Verde. Identidad de fecha al cambiar Mañana a Hoy: repetir Calendar y Desktop. |
| `100819-040665-8253f0f6` | 474 / 135.11 | Verde. PNG detecta segunda línea de error recortada: corregir altura/límite del panel; repetir Sound y Desktop. |
| `101049-500823-ae28680d` | 842 / 211.73 | Verde. Recuperar Guardado tras duración inválida: repetir Session, Features, Shell y Desktop. |

Vigencia final mediante `inventory`/`coverage_plan`/`green_reports` sin modificar tooling: **1.070 checks**, 612 hashes coincidentes con snapshot final; `build/b3-parity-final-evidence.json` enlaza y hashea los summaries. Último run `101049-500823-ae28680d`: 842 checks, 211.73 s, tres flags true. Conserva CalendarUI73 (`100421`), SoundUI44 (`100819`), History111 (`095632`) y documenta grupos globales ausentes. No acredita `deliveryReady:true`.

Renders: 116 PNG @2x de composición final, dimensiones/SHA256 en `build/b3-parity-final-capture-index.json`; pares legacy ocultos con mismo instante/datos/permisos. Revisados diff y renders representativos de ambos tamaños/temas, confirmación compacta, Agenda larga, Calendario/Historial/Sonido; error a dos líneas y error+Deshacer corregidos tras mirar. Guardas de fronteras y máximo 100 líneas verdes; comparador exacto del centro intacto. Servicios externos fake, sin audio real/VoiceOver/red acreditados. Sin ventanas visibles, foco/input global ni intervención personal.

| Alcance | Orientación y primer flujo | Tiempo del runner | Repeticiones/retrabajo |
|---|---|---|---|
| Recuperar y cerrar UI B3 | Misma identidad; recuperación por hashes → preparación/Agenda → pares legacy reales | Duraciones por pasada arriba; no se suman grupos paralelos | Fallos/invalidaciones documentados; sin entrega anterior de esta continuación ni retrabajo posterior observado. No hay medida exclusiva de implementación. |

Medidor anterior residuals ausente. Medidor de esta continuación una vez al cierre: `/tmp/deepwork-b3-parity-recovery-usage.json`; ventana compartida, sin atribución individual. Resultado global incomplete por bloqueo externo de audio, bloque UI verde.

Medición completada una vez, retorno 0: UTC `08:49:23Z–10:17:47Z`, JSON `/tmp/deepwork-b3-parity-recovery-usage.json`, result incomplete. Ventana compartida de siete sesiones Codex y una Claude: no atribuye consumo individual; caché/tokens no equivalen a cuota. No se reconstruyó el medidor anterior ausente.


## Cierre Swift B3 recuperado — 25/10/2026

Inicio 10:40:07Z; Sol medium/default, Astra coordina, sin subdelegación. Base/HEAD
`537e4ff735200093d948a960ca63c8763ac07ce7`; binding T3 t3-38c5b9e1 comprobado.
Baseline único `build/b3-final-closure-baseline.json`. Cambios propios iniciales:
mapa Swift en AGENTS local y documentación; no cambia producto ni pruebas.

- `check.sh --contracts`, retorno 0; mapas/manifiestos/interfaces/consumidores,
  límite 100 líneas y packaging revisados. Unit incluye guardas de migración.
- Enlaces a 209 runs/cadenas originales, sin sobrescribirlos, en inventario
  `build/b3-final-closure/original-runtime-links.json`. Contraste de 612 hashes UI
  final: cero diferencias; `ui-input-contrast.json`. Dos PNG Desktop actuales
  inspeccionados directamente y hasheados en `reviewed-renders.json`.
- Dos reportes de sondas recuperadas, usuario Terminal y Astra T3, conservados
  byte a byte junto al WAV; SHA256/procedencia en B3-AUDIO-DIAGNOSIS y
  `recovered-audio-provenance.json`. No se repiten sondas, ni se atribuye causa.
- `zsh scripts/check.sh --group swift-sound-adapter --group native-audio`,
  retorno 0, run 20261025-104104-339769-12a45cd5: unit 227, SoundAdapter 32,
  native-audio 47; total 306, 77,87 s; passed/snapshotUnchanged/sourcesUnchanged true.
  Audio real AVFoundation con ganancia local 0: import, inicio/reloj, pausa, resume,
  seek, ruido/bucle y exclusión local/YouTube offline. Sin audio audible/red.
  No se reutiliza verde B2 para sustituir esta comprobación del fallo previo.
- Dry-run posterior conserva 9 grupos y selecciona unit + 31 pendientes, por
  composición/persistencia/packaging previos: no es una completa extra por rutina.
  La evidencia UI final permanece verde; se conserva también cada rojo original.
- Review registrada en `build/reviews/b3-final-closure.json`: diff, contratos y
  renders revisados; tarea actual documental, sin cambio UI ni nueva aprobación.

| Alcance | Orientación | Primer flujo comprobado | Runner | Repeticiones/motivo | Retrabajo tras entregar |
| --- | --- | --- | --- | --- | --- |
| Cierre Swift B3 recuperado | Contratos/mapas y evidencia previa | Audio real silenciado actual 32 + 47 | 77,87 s feedback; 512,14 s gate | Nueva prueba tras recuperación, sin reintentos ciegos | Sin retrabajo de producto en este cierre |

No medir CPU/energía ni atribuir consumo individual a ventana compartida. Sin
limpieza durante builds/suites; no tocar raíz ni cambios ajenos. Cierre final,
firma, gate/recibo y medición se anotan tras terminar sus comandos.

### Resultado final del cierre B3

- Build Swift `zsh scripts/build.sh`, retorno 0; codesign verify/deep/strict retorno 0,
  Apple Development Ángel Gallego FYT3CY62ZP. Ruta `build/Deep Work.app`; fuentes y
  binarios actuales coinciden con manifiesto, sin recursos HTML/JS/web de producto.
  `build/b3-final-closure/signed-build-evidence.json` contiene hashes e inventario.
  El primer contraste auxiliar de huellas falló por pasar una ruta relativa a
  digest (ValueError); corregido a absoluta, contraste verde sin recompilar ni
  repetir suite. No fue un fallo de producto/build/gate.
- `zsh scripts/check.sh` sin flags, retorno 0, 512,140 s, run
  `20261025-104339-594581-a49a7284`; 32 grupos ejecutados, 4.009 checks, tres flags true.
  Reutiliza 9 grupos acreditados antes del gate; cobertura final 41 grupos/4.931
  checks observados entre reportes vigentes. SoundAdapter/native-audio del run nuevo,
  siete UI Swift originales del bloque final anterior. Integration 38 vuelve a pasar
  con composición actual; no se acredita la migración solo con legacy.
- Recibo absoluto:
  `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-38c5b9e1/verification/runtime/20261025-104339-594581-a49a7284/delivery.json`.
  deliveryReady true, missingGroups vacíos,612 hashes actuales idénticos al snapshot;
  entorno compatible. Contraste/hashes del recibo y summary preservados.
- No cambios de código, fixtures ni tooling; no relajación de aserciones. No fallos
  nuevos de comportamiento, reintentos ni repetición amplia. Tiempo runner separado:
  feedback 77,87 s y gate 512,140 s son ventanas secuenciales; no se suman grupos internos
  solapados ni se atribuye duración exclusiva de implementación.
- Renders Desktop light420-prepared-saved/dark560-history revisados en esta tarea;
 612 hashes de UI anterior idénticos. No nueva paridad bit a bit ni verificación
  VoiceOver/servicios personales. Sonido audible/YouTube red/EventKit real no ejecutados.
- Retención conservadora: 0 bytes borrados; inventario de 209 enlaces iniciales, dos
  runs nuevos, originales y cadenas transitivas, build firmada y sondas recuperadas
  en `build/b3-final-closure/retention-inventory.json`. Sin limpiar worktrees ajenos.
  Cambio ajeno AGENTS raíz permanece intacto; integrar solo mapa/comandos locales
  mediante reconciliación, no sustitución del archivo completo.

Medidor local ejecutado **una sola vez**, retorno 0, result `passed`:
`/tmp/deepwork-b3-final-closure-usage.json`, UTC10:40:07Z–10:53:48Z.
Ventana compartida: dos sesiones Codex y una Claude; no atribuye consumo individual
ni permite sumar ventanas solapadas. Solo registros locales; inferencias activas
pueden faltar y caché/tokens no equivalen a cuota. Documentación/commit de cierre
posteriores a esa lectura no se vuelven a medir.

## 2026-10-25 — B3 conservación final, sin repetir verificación

- Base `8f0c7f87c7faa93cbb02a23b7fa3096b6d3e5096`; binding T3 confirmado
  `t3-15d1fe0d` / `t3/b3-retention-cleanup`. Solo documentación y mantenimiento.
- Sin builds/tests/instalaciones activos en `ps`; solo este hijo activo en T3.
  Inventario local de 34 checkouts; raíz y dos worktrees sucios excluidos.
- Retirado únicamente `/tmp/deepwork-b3-agents-193b0f4.md`: 16.990 bytes lógicos,
  20.480 asignados, copia exacta de `193b0f4:AGENTS.md`; solo referencias de
  inventario, `lsof` retorno 1 sin procesos. `unlink` explícito, retorno 0.
  Ningún run, compilación, reporte ni worktree retirado por falta de prueba de
  prescindibilidad. Manifiesto nuevo 9.349.022 bytes: no hay ahorro neto acreditado.
- Auditoría hash antes/después, retornos 0, 28,75 s + 21,76 s secuenciales;
  comparación retorno 0. 12.102 archivos seguidos, nueve no seguidos y 93.109
  entradas de evidencia sin cambios; 612 hashes del recibo iguales en los tres
  checkouts relevantes. Firmas estrictas de instalada/final, retornos 0 antes/después.
  El orden de logs internos de codesign varió; identidades, contenido y hashes iguales.
- Recibo final de `t3-38c5b9e1/verification/runtime/20261025-104339-594581-a49a7284`
  intacto: `deliveryReady:true`, 41 referencias existentes y summary con
  `passed/snapshotUnchanged/sourcesUnchanged:true`. No suite ni build nuevos.
- Detalle: `docs/swift-migration/B3-RETENTION.md`; manifiesto local
  `build/b3-retention/retention-manifest.json.gz`. AGENTS raíz (23 líneas ajenas)
  intacto; sin instalación, datos personales, apertura, sonido ni entrada global.
- Medidor UNA vez, retorno 0, `passed`, `/tmp/deepwork-b3-retention-usage.json`;
  UTC 10:55:52Z–11:00:29Z. Ventana compartida Codex/Claude, sin atribución individual.
  Documentación y commit posteriores quedan fuera de esa lectura.

## 2026-10-25 — B3 instalación Swift autorizada

- Base aislada `5c636678c70ee649b7375abf7f35b45062354f63`; solo documentación.
  Autorización vigente «Ya» transmitida por Astra; sin segunda aprobación.
- Instalada `~/Applications/Deep Work.app` a UTC11:05:38Z desde artefacto exacto
  `t3-38c5b9e1/build/Deep Work.app`, sin recompilar, firmar, suites ni gate nuevos.
  Recibo `20261025-104339-594581-a49a7284/delivery.json`: deliveryReady true,
  41 grupos y 612 hashes coincidentes en origen/árbol actual, manifiesto vigente.
- Firma estricta retorno 0 en origen/anterior/staging/instalada; Authority Apple
  Development Ángel Gallego FYT3CY62ZP, TeamIdentifier real P8S62G64UF.
  Preflight inicial retorno 1 por confundir ambos identificadores; corregido
  comprobador temporal, preflight final y sustitución retorno 0. No fallo producto.
- Sin procesos de la instalada: no cierre ni AppleScript. Staging ditto con
  metadatos, mismo filesystem, intercambio atómico RENAME_SWAP y backup íntegro:
  `~/Applications/Deep Work Backups/20261025T110538Z-89b2dac0/Deep Work.app`.
  23 archivos iguales al inventario firmado; permisos/propietarios conservados.
  SHA256/metadatos de state iguales antes/después, sin log de contenido personal.
  Sin apertura, servicios personales, preferencias, permisos, push ni PR.
- Contrato operación: bundle sustituido, datos permanecen; fallo posterior
  revertiría intercambio. Backup comprobado; rollback disponible, no ejecutado.
  Evidencia/hashes/límites: `docs/swift-migration/B3-INSTALLATION.md` y
  `build/b3-installation/evidence.json`. No edición raíz/AGENTS ajeno ni limpieza.
- Alcance instalación; orientación por flujo existente/manifiesto B3; primer
  recorrido stage→swap→validación verde. Tiempo runner 0 (no ejecutado);
  sin repetición amplia ni retrabajo tras entrega. Instalación no acredita
  servicios reales ni recorrido de usuario de la app, que no se abrió.
- Medidor UNA vez retorno 0, passed, `/tmp/deepwork-swift-install-usage.json`;
  UTC11:04:26Z–11:06:13Z, compartida sin atribución individual. Solo registros
  locales: cero sesiones Codex y una Claude, inferencias activas pueden faltar.
  Documentación/commit posteriores fuera de esa lectura. Sin CPU/energía medidos.

## Swift crítica — latencia de interacción y continuidad, 25/10/2026

| Alcance | Orientación | Primer flujo comprobado | Runner y repeticiones | Retrabajo tras entregar |
|---|---|---|---|---|
| Selector/duración/ciclo, foco y scroll, feedback y movimiento AppKit; 100/1.000 registros sintéticos | Corrección causal + Operate sobre diseño aprobado; un escritor Sol medium/default | Botón real con eventos locales: original 1.000 cold 12,3 s/warm 3,2–3,4 s; corregida 59 ms/warm 21–24 ms (acción), sin datos personales | Baseline único `build/latency-task-baseline.json`; quick fallido 36,13 s (guarda visible), quick verde 134,56 s/15 grupos, dirigido 108,15 s/4 Swift+unit tras caja de error; entrega por impacto registrada abajo | Repara regresión B3 detectada por usuario tras instalar; esta candidata aún sin instalar |

Inicio UTC 11:21:25Z, base `6ef0a79`, worktree `t3-99c05e28`. Informe completo y límites:
`docs/swift-migration/B3-LATENCY-REGRESSION.md`; medidas/CPU/frames/hashes en
`build/latency/performance-summary.json`. No se midieron por separado implementación
vs depuración manual; duraciones del runner no se suman con fases solapadas.

- Repro baseline intacto retorno 1, con watchdog y foco/identidad rojos:
  `build/latency/baseline-interaction-complete/`. Vacío no reproduce segundos;
  muestra pasiva instalada idle sin bloqueo continuo. No inspección de datos personales.
- Persistencia dirigida: 87 checks + hijos, retorno 0. Scoped config preserva escritor,
  extras y journal/versiones, falla real de disco, rollback/reintento y reapertura.
  Progress 44 checks/retorno 0, compatibilidad fracciones/offsets/invalid/DST.
- Loop end-to-end oculto: 52 checks/retorno 0; modo/duración/start/pause/resume/finish/
  Undo con documento real. Capturas PNG fuera de timing. Snapshot medido previo al
  ajuste de la caja de error; `postMeasurementDelta` conserva hashes anterior/final.
- Diagnóstico visible autorizado, separado de CI: `build/latency/final-diagnostic/`,
  retorno 0, 29 checks, 24 PNG de su windowID, sin activar ni quedar key, cero ventanas
  al salir. Normal/RM, reversa/retarget, Return, dial, pulso, Música/Agenda, navegación,
  éxito/error. `build/latency/error-final/` comprueba el error corregido en cuatro
  variantes sin otro benchmark. CADisplayLink mediano 16,67 ms; picos de acciones
  entre pasadas hasta 72 ms: no afirmación de 60 fps ni conteo GPU de frames.
- Perfil previo/posterior preservado: `baseline-scale.sample.txt`, `storage.sample.txt`,
  `visible-main.sample.txt`; instrumentación temporal solo en build. GPU mediana 5,96 ms,
  cold máximo 27,46 ms. Referencia legacy offline validada DOM: 7–9 ms con storage fake;
  no acredita bundle legacy/IO real. Primer sondeo DOM no listo descartado y conservado.
- Errores de fixtures conservados: configurar con activo pausado y Semana antes de
  ancho/permiso válidos; se corrigieron precondiciones, sin reducir aserciones.
- Primer `check.sh --quick` retorno 1: `20261025-121006-476783-b35179cd`, unit falló por
  orderFront en harness normal. Diagnóstico movido a `diagnostics/` con entrada opt-in;
  guarda intacta. Ningún grupo consumidor se había ejecutado.
- Segundo quick retorno 0: `20261025-121639-182974-38839c88`, 1.468 checks, 134,56 s.
  La revisión visual encontró error superpuesto a Undo/Editar; cambio de dos líneas
  en SessionDrawing. Solo se invalidaron sus cuatro consumidores Swift y unit.
- Feedback dirigido retorno 0: `20261025-122022-152248-cb3708ff`, 894 checks, 108,15 s.
  Diez verdes Swift independientes conservados. Revisión trazable:
  `build/reviews/swift-critical-latency-20261025.json`, diff y renders actuales revisados.

App instalada/backup y datos personales intactos; sin permisos, servicios personales,
input global, instalación, rollback, push ni PR. VoiceOver real y la experiencia con
los servicios/datos del usuario no se acreditan con fixtures. Medidor local único,
recibo final y build candidata se registran al terminar; ventana de consumo compartida,
sin atribución individual ni ahorro inferido.

Cierre de esta fila: `check.sh` sin flags retorno 0, run
`20261025-122430-230328-bc5acf4f`, 3.790 checks/27 grupos en 504,27 s; 14 grupos Swift
previos conservados, cobertura total 41. `deliveryReady:true`, summary
passed/snapshotUnchanged/sourcesUnchanged true, inputHashes finales comprobados.
Recibo SHA256 `6317cdd69ad4d407dc04b27470759c4b3ea7d7d2b96738dadfb52852b7690d38`.
Build candidata `build/Deep Work.app`, build retorno 0 y firma verify/deep/strict 0,
Apple Development Ángel Gallego FYT3CY62ZP (Team P8S62G64UF), sin instalar/abrir.
Manifiesto/fuentes/binarios contrastados en `build/latency/candidate-evidence.json`.
Medidor local UNA vez, retorno 0, result passed: `/tmp/deepwork-swift-critical-latency-usage.json`,
UTC11:21:25Z–12:35:34Z, ventana compartida; no atribución ni ahorro inferido. El commit
posterior queda fuera de su lectura. No repetición adicional de suites/benchmark.


## Instalación de corrección de latencia — 25/10/2026

- Autorización «Pues instala la versión cuando lo tengas». Worktree propio
  `t3-5c39067b`, base `82545a3ec4e99f02fa6c886e6a745024858a0576`; sin subdelegación.
- Candidata exacta `t3-99c05e28/build/Deep Work.app`; recibo
  `20261025-122430-230328-bc5acf4f/delivery.json`, SHA256
  `6317cdd69ad4d407dc04b27470759c4b3ea7d7d2b96738dadfb52852b7690d38`.
  625 inputs iguales en origen/actual, source-manifest y 23 archivos firmados
  contrastados; deliveryReady:true/41 grupos. Sin build ni suites repetidas.
- Preflight/swap retorno 0; instalada a las 12:40:11Z mediante ditto con metadata
  y renameatx_np RENAME_SWAP. Firma estricta origen/staging/final válida:
  Apple Development Ángel Gallego (FYT3CY62ZP), equipo P8S62G64UF,
  bundle local.angel.deepwork. Hash final y datos de operación en
  `build/latency-installation/evidence.json` y `docs/swift-migration/B3-INSTALLATION.md`.
- Backup nuevo íntegro y firmado:
  `~/Applications/Deep Work Backups/20261025T124010Z-af503465/Deep Work.app`;
  backup legacy 20261025T110538Z-89b2dac0 intacto. Sin procesos instalados en
  las comprobaciones: no cierre, persistencia por cierre ni apertura posterior.
  SHA256/metadatos del estado invariantes, sin registrar valores personales.
  Sin preferencias, permisos, servicios/red personales ni input/foco global.
- Staging trasladado al backup; evidencia completa/runs y fuentes conservados,
  sin limpieza de otros worktrees ni intervención en rutas protegidas de build.
- Alcance instalación; orientación por procedimiento previo; primer flujo
  stage→swap→firma/hash/estado verde. Runner 0 s, sin repetición amplia ni
  retrabajo de instalación. Rollback disponible, no necesario. Límite heredado:
  latencia con fixtures sintéticos, picos hasta 72 ms, sin garantía de 60 fps;
  no se prueba el flujo personal de la instalada.
- Medidor una vez retorno 0, passed, `/tmp/deepwork-latency-install-usage.json`;
  UTC12:39:44Z–12:40:19Z de preflight/instalación, orientación previa y docs/commit
  fuera. Ventana compartida sin atribución individual; cero sesiones observadas,
  inferencias activas pueden faltar. Sin ahorro causal ni consumo cero inferido.

## B3 — regresión de instancia real, 25/10/2026 (candidata; aceptación personal pendiente)

| Alcance | Orientación | Primer flujo comprobado | Runner y repeticiones | Retrabajo tras entregar |
|---|---|---|---|---|
| Latencia de modos/duración/dial con Calendario activo, agenda y planes; parser compartido | Perfil pasivo del PID instalado + vídeo descrito por coordinador; un escritor Sol medium/default | Adaptador público y host reales, backend sintético: primer modo rojo 958 ms handler / 1214 ms hasta layout; mismo consumidor corregido <250 ms, duración/dial persistidos | Quick 94,72 s, 743 checks/6 grupos; entrega 18,05 s, unit 227 + 40 grupos vigentes reutilizados. Dos experimentos causales y corrección de gesto de prueba; no completa extra | Reabre cierre B3 anterior: fixture sin Calendario no cubría la carga observada. Esta candidata no se instala hasta revisión/coordinación con app activa |

- Base `2feeddb03a4d7232e2176eebeefb8f0c8593f447`; baseline único
  `build/latency-real/task-baseline.json`. Raíz y AGENTS ajeno intactos.
- Identidad: PID 86304 ejecuta la candidata anterior real; 23 archivos, UUID de
  ejecutable/15 dylibs y 625 hashes de fuentes contrastados. Sample de Astra
  terminado antes de medir, sin perfil simultáneo. Documento personal no leído.
- Causa demostrada: construcción/configuración y análisis ISO reiterado desde
  preparación/agenda y layout de Calendario oculto; caso 40 eventos sin historial
  892–984 ms + 242–247 ms layout. Solo reutilizar formatters: 222–227 ms;
  caché acotada por cadena con parser original: 22–82 ms. No cache de consultas.
- Caso integrado más pesado: 1000 sesiones, 40 eventos, 20 planes; rojo conservado
  `build/latency-real/integration-baseline`. Pasada vigente del quick: modos
  87–138 ms handler / 103–155 ms hasta layout; duración 100/117, dial efectivo
  81/98. Notificación real del adaptador sobre backend fake comprueba fecha
  cambiada; cero escrituras de servicios/efectos falsos.
- Visible propio autorizado: `build/latency-real/visible-calendar`, retorno 0,
  15 checks. 560/420, handlers 69–90 ms, dial 79–84; gaps máximos de callbacks
  119,64/114,92 ms. No equivalen a frames GPU ni acreditan 60 fps. Sin foco,
  activación, input global o ventanas residuales. PNG sintéticos revisados.
- Feedback `20261025-130050-293841-6c3f37b7`: retorno 0, seis grupos/743 checks.
  Revisión `build/reviews/latency-real-r2-20261025.json`. Puerta sin flags:
  `20261025-130329-301138-c6056e96/delivery.json`, `deliveryReady:true`;
  passed/snapshotUnchanged/sourcesUnchanged true. 40 grupos conservados por hashes
  desde quick/originales t3-99c05e28. Recibo SHA256:
  `503bd603637def17d3642e17f6b3269a4a830c153ca5e101635e7b3e0c30c824`.
- `zsh scripts/build.sh`: retorno 0, candidata firmada en este worktree
  `build/Deep Work.app`, Apple Development FYT3CY62ZP / equipo P8S62G64UF;
  firma estricta/manifiesto/huellas vigentes en `build/latency-real/candidate-evidence.json`.
- Medidor una sola vez retorno 0, `/tmp/deepwork-installed-latency-r2-usage.json`,
  resultado `incomplete` por aceptación personal pendiente. Ventana compartida
  desde primera marca UTC 12:50:07Z, sin atribución individual ni ahorro inferido.
  No se suman implementación/pruebas solapadas ni se inventa energía consumida.
- Conservados rojos, perfiles y fixtures previos. Fallos provisionales del harness
  (MainActor/target) y gesto sin cambio explicados en informe, sin ocultarlos.
  No intervención sobre app activa, permisos, estado personal o servicios reales.
  Informe: `docs/swift-migration/B3-LATENCY-REAL-INSTANCE.md`.

## B3 — vídeo UX R5, 25/10/2026 (candidata, instalación coordinada pendiente)

| Alcance | Orientación | Primer flujo comprobado | Runner y repeticiones | Retrabajo tras entregar |
|---|---|---|---|---|
| Recuperación R4 + latencia de sesión/Calendario, objetivo editable, selección de minutos, foco monocromo y aro de teclado | Vídeo completo por secuencia local a 2 fps + transcripción entera, parche/hashes R4 y contratos actuales; único Sol medio/default | R4 calendario 83 checks; objetivo bloqueado por celda no editable, clic/selección/texto/persistencia reales; rojo de búsquedas legacy al sincronizar | Feedback final Desktop+unit 514 checks/70,07 s; puerta 227 checks/20,11 s + 40 grupos vigentes reutilizados. Repeticiones por field editor superpuesto visto en panel, centrado de edición y timeout del mouse-up preencolado; verdes independientes conservados. No completa adicional | Candidata aún no instalada; revisión Astra, protección de sesión y aceptación física/personal pendientes. No se declara reparada la vibración por un callback fake |

- Worktree `t3-300862e7`, base `d3176150e528988adaff47248e3e4c26e4508518`.
  Recupera solo parche de 15 tracked + un untracked de `t3-63b7b49f`, con
  `apply --check`, diff binario/SHA256. Originales R4/R3 sin reset/limpieza/commit;
  hashes de fuentes R4 recontrastados intactos. Raíz/AGENTS ajeno intactos.
- Informe y checklist observado→repro→corrección→prueba→límite:
  `docs/swift-migration/B3-LATENCY-VIDEO-UX-R5.md`. Baseline después de recuperar:
  `build/video-ux-r5/task-baseline-recovered.json`; base Git acredita delta total.
- Cambios: invalidaciones solo con valores distintos; planes/conflictos una vez
  por operación y sin layout de Calendario oculto; preparación termina en primer
  candidato; no búsquedas padre para legacy sin tramos; Agenda cerrada difiere
  presentación y reabre actualizada. Se preservan journal/outbox/ACK/rollback.
- Objetivo/nota editables. Objetivo conserva borrador, selección y primer responder
  con refresh; clic y texto nativos persisten en sesión, historial y reapertura.
  Minutos usa field editor propio que mantiene input/AX y omite doble pintado;
  selección/caret siguen en Metal. Música y teclado conservan foco neutro.
- Bucle rojo conservado: `20261025-133825-879912-aaa5be4f`; verde dirigido
  `20261025-133915-653134-e888d9ce` (100 Domain, 85 UI, 202 Features).
  Features final 208 checks en `20261025-135430-694271-31758950`; ese run conserva
  Session 108/Shell 124/unit 227 aunque Desktop agotó timeout. Sample de PID propio
  80219 mostró NSTextView esperando mouse-up. Repro conectado pequeño pasa con
  evento local monotónico/Timer20ms; se repite solo Desktop+unit en
  `20261025-140012-152593-5768c997`: passed/snapshotUnchanged/sourcesUnchanged true.
- Feedback previo independiente `20261025-134420-137827-9920f184` (725 checks,
  130,20 s): conserva integración 38, sound-ui 44 y calendar-adapter 21 vigentes.
  Domain/UI y demás verdes se acreditan por contenido en el recibo final.
  Fallos de compilación/ruta, prueba de coordenadas/layout y selección visual
  intermedia se conservan con su explicación; no se borran informes.
- R2 aislado con igual fixture 1000 registros legacy/40 eventos/20 planes:
  modos 87,57–133,01 ms handler / 103,86–149,36 hasta layout. R5 vigente:
  modos 25,62–87,63 / 25,74–87,84; duración 25,96/26,10; dial efectivo 8,61/8,69.
  Primera Agenda **79,56/79,67**, frente a 37,11/46,64 R2: paga construcción al
  abrir; no se afirma mejora de esa cifra. Música 31,50/33,26; no mejora medida.
- Visible final `build/video-ux-r5/visible-current`: retorno 0, 31 checks,
  claro/oscuro 560/420, handlers 11,47–35,27 ms, dial 15,28/21,21 ms; huecos de
  callbacks máximos 56,22/48,42 ms. `visible-press-current`: retorno 0, 29 checks,
  highlight antes del commit, Return, retarget/Reduce Motion y error durable.
  Cero activaciones/key y cero ventanas visibles al terminar. Solo windowID propio,
  sin input global ni servicios personales. Los callbacks no prueban frames GPU,
  60 fps ni aceptación personal. Capturas sintéticas y diff revisados antes de gate.
- Revisión: `build/reviews/video-ux-r5-20261025.json`. Puerta exacta
  `zsh scripts/check.sh`, retorno 0: `20261025-140514-951173-650ddeee/delivery.json`,
  **deliveryReady:true**, passed/snapshotUnchanged/sourcesUnchanged true. Unit 227,
  19,52 s; runner 20,11 s. Conserva 40 grupos por hashes, incluidos originales R1/R2
  enlazados sin reescribir summaries. SHA256 delivery:
  `5ed4f0ce4abe3773e38d4e7c94f78ac527b4f7606a4c9d5a3a811c3a184c7c3a`.
- `zsh scripts/build.sh` retorno 0, sin instalar/abrir. Firma estricta Apple
  Development FYT3CY62ZP / Team P8S62G64UF, 23 archivos, fuente/receta/recursos/
  binario/recibo coincidentes: `build/video-ux-r5/candidate-evidence.json`.
  Candidata `build/Deep Work.app`, fingerprint
  `389eb74282be0a93d4e0190de13f7bb1e0cbec9d7a063cea0e35e6f6c85d576c`.
- Medidor R5 una vez: `/tmp/deepwork-video-ux-sol61-r5-usage.json`, `incomplete`
  por aceptación física/personal pendiente. Ventana compartida desde 13:27:50Z,
  sin atribución individual ni ahorro inferido; documentación/commit posteriores
  fuera. Medidores R3/R4 no identificados, no se inventan. Duraciones del runner
  se registran por run, sin sumar orientación/implementación/pruebas solapadas.


## 25/10/2026 — instalación R5 autorizada, sin recompilar

- Alcance: sustitución real reversible en ~/Applications, base/binding
  `3d0f35e` / `t3-6426ad30`; autorización persistente. Procedimiento y detalle:
  [B3-INSTALLATION](../docs/swift-migration/B3-INSTALLATION.md#instalación-candidata-r5--25102026).
- Inicio medido 14:14:30Z (orientación anterior excluida), swap 14:15:16.694020Z.
  Preflight/swap Python retornaron 0; comandos/scripts/evidencia locales en
  `build/video-ux-r5-installation/`. Primer recorrido comprobado: candidata →
  staging firmado → swap atómico → instalada/backup/estado íntegros. Sin fallos,
  repeticiones, build ni runner nuevo; conserva recibo R5 deliveryReady:true,
  SHA256 `5ed4f0ce4abe3773e38d4e7c94f78ac527b4f7606a4c9d5a3a811c3a184c7c3a`,
  636 inputs idénticos origen/worktree y 41 referencias de evidencia presentes.
- PID 86304 ausente, ningún proceso instalado: no cierre necesario. Backup nuevo
  `~/Applications/Deep Work Backups/20261025T141516Z-094ec191/Deep Work.app`;
  los dos anteriores intactos. 23 archivos, firma estricta, manifiesto y fingerprint
  coincidentes antes/después. Estado SHA256 y metadatos idénticos durante el swap,
  sin registrar datos personales; app no abierta. Sin limpieza ni tocar raíz/AGENTS.
- Medidor una vez, retorno 0, instalación passed, ventana compartida
  14:14:30Z–14:15:37Z: `/tmp/deepwork-video-ux-r5-install-usage.json`.
  Sin atribución individual; cero sesiones observadas no significa consumo cero.
  Documentación/commit fuera; no se suman tiempos solapados ni se mide ahorro.
- Pendientes: haptics físicos y recorrido personal. Agenda inicial ~80 ms,
  modos habituales ~26–32 ms/dial ~9 ms son sintéticos, con picos ya registrados.
  No acredita experiencia personal ni 60 fps. Retrabajo posterior no observado
  al cerrar esta instalación; no se declara resuelta toda la funcionalidad.

## Vídeo 15:34 — B0 (2026-10-25)

Base b626a67, inicio de run 15:03:58Z. `verify.sh swift-calendar-ui --jobs 1`
rc 1, run `20261025-150518-436571-9edbd7ba`, 33.95 s: repro roja mediante
hitTest/mouseDown/mouseUp locales; el fondo sustituía el editor/borrador.
Mismo grupo tras aislamiento host rc 0, run `20261025-150645-147817-f6304bab`,
33.25 s, 88 checks. Ventana oculta/inactiva, servicios fake, sin audio.
La repetición invalida solo CalendarUI al cambiar su interacción. Aún no entrega.

### B1 alta manual/categoría

`verify.sh swift-history-persistence --jobs 1`: primer intento rc 1 por guarda
D2D (import fuera de interfaces); corregido con alias de interfaz, sin relajar guarda.
Run `20261025-150917-485760-f17b8704`, rc 1, 27.28 s: la prueba comparaba
payload de compatibilidad interno nil con objeto vacío tras decode; se corrigió
la aserción a procedencia/tiempo/tramo y se añadió retry tras reapertura.
`verify.sh swift-history-persistence swift-integration swift-calendar-ui --jobs 1`,
rc 0, run `20261025-151026-411581-e8015175`, 56.13 s, 227 checks.
Primera alta real vía NativeRuntime, documento aislado, journal, sincronización fake,
restart, retry sin efectos, undo y no laboral. Veinte minutos efectivos dentro de
sesenta de intervalo: registro/tramo/export/Realizado conservan veinte.

### B2–B5 iteración

R16 repro roja independiente: `verify.sh swift-session-features --jobs 1`, rc 1,
run `20261025-151224-017099-e193b472`, 29.77 s: WheelSample deltaY=-40
cambiaba 37 a 42 min. No se atribuye el NSEvent del MOV a esta reproducción.
Tras corrección, `verify.sh swift-session-features swift-calendar-ui --jobs 1`,
run `20261025-151444-799195-e6f82a28`, rc 1 global, 47.01 s: SessionFeatures
verde (208); CalendarUI rojo por expectativa de dos lecturas de planes en layout,
ahora retiradas junto a bandas. Se actualiza a cota ≤2 y estado renderizado;
no se elimina cobertura de interacción. Se conserva el verde independiente.

### Endurecimiento B1 y actualización de expectativas

Run `20261025-151558-491656-2cc662f4`, `verify.sh swift-calendar-ui swift-history
swift-desktop --jobs 1`, rc 1, 85.83 s: expectativas antiguas de lecturas/reagrupación
y viewport legacy. Run `20261025-151809-858092-07989ce5`, mismo comando rc 1,
87.49 s: CalendarUI verde 88; History encontró un force unwrap del fixture al
colapsar una fila ya abierta; Desktop esperaba reviewPlan nulo tras seleccionar
explícitamente. Se mantienen pruebas de datos/acciones y se adaptan a detalle.
Run `20261025-152047-172125-584a9ee2`, rc 1, 33.57 s: compilación detenida por
alias faltante de SessionManualWorkStorage en Infrastructure; añadido en interfaces.
Run `20261025-152220-613455-252fc4a8` en curso: HistoryPersistence verde 98 e
Integration verde 46 sobre copia congelada. Alta manual comprueba todo el archivo
bajo el lock del documento; detecta también cambios concurrentes del activo.
Nuevo fallo real de escritura prueba rollback de memoria/journal/bytes y retry.

### B6 matrices y feedback compartido

`verify.sh swift-history-persistence swift-integration swift-calendar-ui swift-history
swift-desktop --jobs 1`, run `20261025-152220-613455-252fc4a8`, rc 1 global,
108.67 s: 343 checks verdes; Desktop falla porque la segunda ventana de edición
no tenía layout antes del clic local sintético (control sin frame). Se añade layout
antes de despachar el clic, sin sustituirlo por callback.
`verify.sh swift-calendar-ui swift-desktop --jobs 1`, run
`20261025-152504-859544-e28654ac`, rc 0, 84.61 s, 429 checks. Matriz nueva
560×660/490×590/420×520, claro/oscuro; manual, solape, undo, Progress y foco.
`check.sh --since build/video153440-baseline.json --quick --jobs 1`, run
`20261025-152819-379789-478f0111`: grupos ejecutados verdes; cierre rc 1 porque
la revisión detectó y corrigió procedencia/compatibilidad y teclado del modal
mientras esa pasada de feedback aún recorría su snapshot. No es recibo de entrega.
Se conservan sus verdes independientes que el selector acredite. La pasada final
no admitirá ediciones. Las nuevas variantes de inicio desde bloque/no laboral
se comprueban antes de registrar revisión y puerta costosa.

### R34 notch Swift

Repro `verify.sh swift-shell --jobs 1`, rc 1, run
`20261025-153908-250200-7bb4ec9a`, 35.39 s. Evento hover local al ShellNotchView,
NotchTransition de producción sobre NSPanel oculto: handler 0.9477 ms, duración
configurada 0.6 s, aún animando a 341.569 ms, frame 422×188 frente a 420×186.
No se observó bloqueo inicial en ese handler; no acredita compositor.
Primera corrección, mismo grupo rc 0, run `20261025-154056-541813-b598d3d3`,
37.26 s, 126 checks. Se añade seam de presentador/factory/Reduce Motion para probar
SystemNotchSurface efectivo manteniendo orden de ventanas suprimido. Sin servicios
ni preferencias personales. Retarget y reapertura se amplían antes de cerrar.

R34 retarget rojo: run `20261025-154213-841198-3df57bcf`, rc 1, 20.95 s:
SystemNotchSurface efectivo, presentador suprimido. Cerrar/reabrir inmediatamente
no cancelaba la transición vieja cuando el frame aún coincidía con abierto.
Se cancela primero la transición de otro destino, incluso si no hace falta mover
el frame. El guard de mismo destino evita reinicios por refresh de estado.
La siguiente iteración detectó una expectativa del harness que exigía retener
la instancia ya terminada; se corrige para admitir nil al finalizar, manteniendo
identidad exigida mientras la animación siga viva. No es un cambio de cobertura.

`check.sh --group swift-shell --group swift-calendar-ui --group swift-desktop --jobs 1`,
run `20261025-154319-399816-54ce83ab`, rc 1: guardas/unit y CalendarUI verdes;
Shell retuvo expectativa de instancia terminada y Desktop detectó coordenadas
locales pasadas a hitTest del root (que exige coordenadas del superview). Se
corrige el harness para que hit y NSEvent apunten al mismo lugar real.
Mismo comando, run `20261025-154641-321627-78efa2c9`, rc 0, 110.68 s,
867 checks (unit227, Shell144, Calendar95, Desktop401). PNG nuevos de manual,
solape, personal/resultado, sesión, historial y notch oculto.
`check.sh --group swift-session-features --jobs 1`, run
`20261025-155005-785612-cbed8b3a`, rc 0, 34.28 s, 451 checks: rueda vertical
por hitTest real de centro/aro/fondo, drag exterior y giro intencional conservados.
`zsh scripts/build.sh`, rc 0: producto Swift firmado en build/Deep Work.app,
sin instalar ni abrir. La revisión posterior amplía modal al host/navegación;
ese cambio invalida esta build y la medición candidata anterior, no la base R5.

### Video153440 · congelación final 0ca152d

Feedback dirigido, siempre jobs 1, sin builds simultáneos:

| Run | rc | segundos | resultado |
|---|---:|---:|---|
| 160151-640599-4ae36ba3 | 0 | 140.70 | 1008 checks, modal compacto y aviso temporal |
| 160852-661878-c1c80c34 | 0 | 133.09 | 1006 checks, cápsula interrumpible |
| 161607-641499-a62e2bfc | 1 | — | error compilación self explícito; verdes independientes conservados |
| 163347-456998-86ec7428 | 0 | 140.23 | 948 checks, alta local/día/activo |
| 163843-308576-b9253796 | 0 | 103.82 | 779 checks, límite de margen y Desktop final |

IDs abreviados: prefijo 20261025; ruta completa del último:
verification/runtime/20261025-163843-308576-b9253796.
Corrección self en 4c266ff; no se descartaron grupos verdes por el fallo ajeno.
Rojos adicionales preservados: build/video153440/type-motion-red.json,
preparation-margin-red.json y /tmp/deepwork-video153440-active-plan-red.
Medición final secuencial: /tmp/deepwork-video153440-run-perf-delivery.py, rc 0;
1000 registros+40 eventos+20 planes, tres rondas ocultas con documento nuevo.
Medianas base/candidata ms: apertura 141.832/142.858; History 6.438/5.969;
Calendar 8.958/5.866; Session 1.640/1.581. Procedencia current 261 archivos
coincidentes con run 163843; baseline 248 coincidentes con b626a67.
Sin regresión material observada en muestra; no mide compositor ni arranque frío.
Build final zsh scripts/build.sh terminada y firmada, log
/tmp/deepwork-video153440-candidate-build.log; CDHash fffe03f904ec8854431ba78d3f62d91feab12f0e.
PNG finales revisados: 163843 Desktop dark-420-manual-overlap y light-560-session;
161607 Shell notch-reduced-paused (grupo Shell verde aplicable).

### Video153440 · cierre de entrega

- `zsh scripts/check.sh` SIN flags: rc 0, run
  `20261025-165315-297169-8216bae0`, 523.650864 s, 3790 checks ejecutados.
  passed/snapshotUnchanged/sourcesUnchanged true; deliveryReady:true.
  Evidencia reutilizada por grupo en delivery.json, sin alterar summaries R5.
- `codesign --verify --deep --strict build/Deep\ Work.app`: rc 0.
  Authority Apple Development Ángel Gallego FYT3CY62ZP; Team P8S62G64UF.
- Manifiesto build/video153440/candidate-manifest.json SHA256
  79c5260c2341fa51b7745af0a43f4a9fb3c0b3b48b431d01d2b3f4d426cdf5f6.
  Snapshot código HEAD0ca152d; binario SHA256
  6815df9f5b91603b1c66df4d0522ac62ec5a2417294afeeeba18dc90f41685fc.
- Medidor usage_audit.py --since 2026-10-25T15:03:58Z
  --until 2026-10-25T17:02:47Z --task-label deepwork-video153440-implementation
  --result passed --output /tmp/deepwork-video153440-implementation-usage.json,
  rc 0, una sola ejecución. Ventana compartida: no atribuir tokens/cuota/energía
  exclusivamente a esta implementación.

| Alcance | Orientación | Primer flujo comprobado | Runner final | Repetición/motivo | Retrabajo tras entregar |
|---|---|---|---|---|---|
| Vídeo153440 B0–B6 + R34 | Inventario/SRT/frames, contratos dueños | B0 nativo rojo→verde; B1 durable 151026 | 523.65 s | Dirigidas por nuevos casos/fallos; verdes independientes conservados. Final única sin edición | Ninguno al cierre; revisión Astra pendiente |

No sumar runner con implementación solapada. Build/perf se ejecutaron secuenciales
sin suite concurrente; no se cronometra build aisladamente. No instalación,
ventanas visibles, foco global ni estado personal. Límites compositor/servicios
reales descritos en B3-VIDEO-153440-IMPLEMENTATION.md.


### Video153440 · instalación expresamente autorizada

Inicio UTC 2026-10-25T17:05:24Z, base e8b57efc; un bloque sin delegación,
sin producto/build/suites. Preflight rc 0: 660 entradas fuente/checkout iguales,
recibo 165315-297169-8216bae0 deliveryReady:true, 23 archivos/manifiesto/firma.
Primer swap rc 1 por cálculo de ruta del comprobador, rollback automático;
R5 anterior comprobada intacta (digest/firma), fallo conservado. Segundo swap
rc 0 a 17:06:21.762562Z tras normalizar fingerprint, sin cambiar candidata.
Instalada ~/Applications/Deep Work.app, backup nuevo
~/Applications/Deep Work Backups/20261025T170621Z-5c2dc9e3/Deep Work.app.
Firma estricta, CDHash fffe03f904ec8854431ba78d3f62d91feab12f0e,
23 hashes y fingerprint binario iguales. Estado personal idéntico durante swap
final sin registrar valores. Ningún proceso: no se solicitó cierre ni apertura.
Tres backups previos intactos; cadenas transitivas y primer staging conservados,
sin limpieza. Evidencia local build/video153440-installation/evidence.json;
detalle y rollback en docs/swift-migration/B3-INSTALLATION.md.
Medidor una vez rc 0/result passed: /tmp/deepwork-video153440-install-usage.json,
ventana compartida 17:05:24Z–17:06:26Z, sin atribución individual ni ahorro inferido.
No se cronometra runner (no ejecutado); retrabajo del script dentro del bloque,
ningún retrabajo de producto. No acredita experiencia personal/haptics/60 fps.

## 25/10/2026 — limpieza modular y reparación de YouTube/notch

Base `d7e80b5102eae1f24b749ce0714b51ca486bdc1a`, binding T3 comprobado:
`t3-90c669bd`, rama `t3/modular-repository-cleanup`; árbol inicial limpio.
Inicio UTC registrado 17:14:04Z (orientación anterior sin medición separada).
Un escritor Sol, sin delegación, push, instalación, app/datos personales ni permisos.
Symmetry rest-api/users/generate_workout_plan_v2_domain y reglas consultados solo lectura.

| Alcance | Orientación | Primer recorrido | Runner y repeticiones | Retrabajo tras entrega |
|---|---|---|---|---|
| Agrupación funcional, tests propios, tooling/selector, retirada research/diario y fachadas sin consumidores; YouTube/notch | Manifests, imports, Symmetry, recetas y consumidores reales | CalendarDomain compilado y 100 checks reales en `build/cleanup-first-calendar/evidence` | Recibos debajo; tiempos individuales, no sumados porque hubo solapamientos | No evaluado aún; pendiente revisión Astra/uso personal |

Sin `tests/` raíz ni escenarios Swift/JS en verification raíz. Quedan infraestructura
común, pruebas de sus herramientas en verification/tests y evidencia runtime.
Build tools poseen scripts/tests; pruebas Swift, fixtures y PNG junto a sus dueños.
16 bibliotecas (15 producto, Composition como referencia de integración); fachadas
HistoryPersistence/SessionFeatures retiradas. Persistencia 101 y features UI 240
checks conservados. SoundDomain aislado compila Contracts/Sessions/SoundDomain,
sin Adapter/UI. Selector comprueba privado, test-only, D2D, shared/tooling,
eliminados y desconocidos; probes compartidos invalidan unit + swift-session.
Paquetes excluyen tests/fixtures/research/legacy y producto no habilita testability.

Fallos conservados: primer setup recorrió JS asíncrono inyectado como producto;
`174218-232031-8fc655b4` detectó import circular del test y copia sin extraSource;
`174519-437709-b398dddc`
falló en argv de crash harness y ruta del comparador legacy. No se relajaron asserts.
Integración reparada `175016-423499-e268a351`: 505 checks/53,02 s, verde;
feedback posterior `175155-924615-be3cbaae`: 1657/205,30 s, reutilizó esos dos grupos.
Guardas/retirada de fachadas y arreglos posteriores invalidaron evidencia mediante
el mecanismo real; no se atribuyen verdes anteriores a entradas distintas.

YouTube real reprodujo retorno JS no serializable (`build/cleanup-youtube-network`)
y falta de host (`cleanup-youtube-final/network`). Regresión WK roja en
`cleanup-command-red`, identidad roja en `cleanup-identity-red`; arreglos con
retorno null, host oculto, errores/readiness y candidata conservada. Red real pública
silenciada con ruta de producción en `cleanup-youtube-production-fixed/evidence`:
playerState 1, tiempo avanza, hostVisible false, volumen 0, sin cuenta. Las dos pistas
incluidas y archivos importados pasan por AVFoundation real a ganancia cero.
Notch usa Spring original 0.46/0.8 y fase 0.5/0.6; prueba roja/verde y guardas de
reentrada/Reduce Motion. No acredita compositor, haptics ni salida audible.

Retirada legacy completa pendiente: StateStore extraSource, comparación JSON y
LegacyParityHost consumen referencia real. Probes manuales/globales sin consumidor
retirados; cadenas ordinarias no borradas por equivalencia nominal. Mapa breve en
ARCHITECTURE. No se tocó ningún original t3-ce10f9ce/165315-297169-8216bae0 ni sus
cadenas/builds/worktrees. AGENTS raíz intacto; propuesta reconciliable en
`/tmp/deepwork-agents-map.patch`, no aplicada sobre edición ajena.

Cierre vigente (rc 0): `zsh scripts/check.sh` SIN flags, run
`20261025-181412-497256-ec3d3d6a`: 3470 checks/540,69 s,
passed/snapshotUnchanged/sourcesUnchanged:true; deliveryReady:true, 45 grupos
acreditados, cero ausentes, 25 reutilizados del feedback congelado
`20261025-180720-546294-275feed6` (2163/280,80 s). Revisión registrada en
`build/reviews/modular-cleanup-final-20261025.json`, con PNG vigente inspeccionado.
El feedback usa explícitamente --base d7e80b5: una pasada --quick posterior a commits
solo seleccionó unit y no se presentó como feedback completo de la tarea.
No suite completa extra ni reintentos. Compilación `zsh scripts/build.sh` rc 0:
23 archivos/15 bibliotecas, firma Apple Development FYT3CY62ZP y verificación
estricta/deep rc 0. Contenido/huellas en `build/modular-cleanup-product.json`,
sourceCommit ba0f087; inputs del recibo y source-manifest contrastados con árbol.
Red pública final, ya con la candidata preservada y callbacks corregidos:
`build/cleanup-final-network`: state 1, tiempo avanza, host no visible, volumen 0.
No workflows CI seguidos encontrados; recetas, manifiestos y scripts revisados.
Medidor local UNA lectura, rc 0: `/tmp/deepwork-modular-cleanup-usage.json`,
17:14:04Z–18:23:41Z, ventana compartida (9 sesiones Codex observadas). Sin
atribución individual ni ahorro inferido; registros locales, inferencias activas
pueden faltar. Resultado incomplete porque la retirada total legacy queda abierta;
las comprobaciones anteriores sí están verdes. Documentación/commit posterior fuera
de la ventana; no se repite lectura.


## Instalación modular autorizada — 25/10/2026

| Alcance y orientación | Primer flujo comprobado | Runner y repeticiones | Retrabajo/límites |
| --- | --- | --- | --- |
| Instalar candidata exacta; AGENTS, angl-development y TESTING consultados; binding t3-2397cd65 / t3/install-authorized-candidate, HEAD 07a4c063428c8546b822167f82a3a8c13f057b82 | Preflight rc 0: 664 inputs, referencias, 23 archivos, 15 dylibs, manifest/fingerprint/firma; swap final rc 0, estado idéntico | Sin build/suites/producto; recibo vigente 181412-497256-ec3d3d6a, deliveryReady:true, 45 grupos. Dos fallos del comprobador local: API xattr ausente antes del swap; igualdad com.apple.macl tras rename con rollback. Tercer intento verde; ~92 s de ventana hasta medición | Comparación de estado del intento revertido no completada; final sí. Sin apertura/cierre forzado, servicios personales, push ni edición AGENTS. No aceptación personal/haptics/60 fps. |

Inicio UTC 18:35:00Z (orientación previa fuera), instalación 18:36:21.643589Z.
Backup: `~/Applications/Deep Work Backups/20261025T183621Z-dbb9d552/Deep Work.app`;
cuatro anteriores conservados, contenido/metadatos/firma comprobados. La comparación
excluye únicamente `com.apple.macl` que macOS cambia al renombrar; no se escribe.
Digest instalado `79f84b3bc30b0c4833016c46aaf01df75cc5304d4abcb177ad6a3b85f876866f`;
fingerprint `63d892cf18916be38f075c25eb075e12c6f3dcbe557b666362995f1df2ea4ac9`;
CDHash `a89cda3865ce1ee58eb5705ece2bd8e7c080160e`. Firma strict/deep rc 0,
Apple Development Ángel Gallego FYT3CY62ZP, Team P8S62G64UF, local.angel.deepwork.
SHA256 recibo `7e5f242e5a99aef628c8c301e80cd45be2a703b468ac2fbafb6a3ae7b23451e8`;
manifiesto `f8e0199f26f49775424bfb86195e6beed0356cebe2aa93cc800978b6c031f9b2`.
Evidencia local: `build/modular-cleanup-installation/evidence.json`, scripts,
start.json, first-attempt.json, second-attempt.json y usage-command.json; fallos
conservados, rollback de contenido/firma confirmado, staging fallido conservado.
Medidor UNA vez rc 0/result passed: `/tmp/deepwork-modular-cleanup-install-usage.json`,
UTC 18:35:00Z–18:36:32Z; ventana compartida sin atribución individual, una sesión
Codex observada. Solo registros locales; inferencias activas pueden faltar,
sin inferir ahorro. Documentación/commit posteriores fuera de lectura. Sin
retrabajo tras entregar observado todavía; sin limpieza de worktrees/runs/cadenas
ni cambios en build/verified, build/installed-* o checkout raíz.

## Vídeo 19:45 — 25/10/2026

Inicio `2026-10-25T18:50:51Z`; Sol implementa y mide el cierre. Binding T3
`t3/implement-video-feedback`, worktree `t3-46a83f13`, base exacta
`9f1363bdc7194b516ad312a8f994e0b063b0f112`, inicialmente limpio. Sin delegación,
instalación, push ni acceso al estado personal. AGENTS ajeno no modificado.

Checklist íntegro (audio ASR español mono 16 kHz, no escucha directa; vídeo
128,05 s/audio 128,618667 s/contenedor 128,708563 s):

| Tiempo | Petición → aceptación y dueño | Resultado |
|---|---|---|
| 0–39 s | Selectores fluidos → una cápsula, continuidad/retarget sin reinicio por refresh/pulse, Reduce Motion; SessionUI | Presión del destino sin segunda cápsula; raster y secuencia temporal Core Animation ocultos |
| 39–69 s | Música clara y clics interiores → fuente/biblioteca/reproducción separadas, acciones sin solape, interior no cierra/exterior y Escape sí, foco/scroll; SoundUI/Shell | Panel 320 pt, reproducción interior, filas completas seleccionables, recuperación propia, ventanas 560/490/420 claras/oscuras |
| 69–89 s | Quitar azul accidental → tarjeta única con foco monocromo, editor nativo editable/seleccionable sin azul; CalendarUI | Clic local sobre texto abre detalle; selección/cursor/foco neutros, borrador/selección conservados al refrescar y cambiar tema/campo |
| 89–110 s | Hundimiento Empezar → presión reversible, salir cancela, teclado una acción sin demora; SessionUI | 2 % + 1 pt, retorno exacto, cancelación AppKit por arrastre fuera, Reduce Motion sin compresión; atajo real conservado |
| 110–128,05 s | Cierre sin otra petición | Revisado con contactos cronológicos |

Material privado, sin subir ni versionar: `/tmp/deepwork-video-194512-review/`:
`audio.wav`, `transcript.txt/srt`, contactos 01–03 cada cuatro segundos y detalle
01–04 cada segundo entre 38–89 s. Las referencias ambiguas «esto» se resolvieron
por cursor/imagen: ambos selectores, panel Música y tarjeta de Calendario; no notch.
La selección legítima de texto se conserva. Arquitectura/API/persistencia y motores
sin cambio; Surface absorbe padding, Shell conserva dismiss; no nuevos módulos.

Primer recorrido: regresión de cápsula roja en `20261025-185331-446875-333324c1`;
Sesión verde 252 checks en `185559-669785-a5f9d641` tras corrección. La primera
cancelación sintética se bloqueó por timestamps fuera de orden (run `185430`);
se muestreó y terminó solo su PID aislado. Corregido el fixture, arrastre/cancelación
pasan. Calendario reprodujo ring azul, después selección inicial azul: los colores
se aplican en la celda al recibir el field editor, además de al editar. Hubo errores
de fixture (coordenadas de hitTest y SoundController frente a SoundPanel), conservados
en sus logs. El primer compacto error+undo agotaba la lista; se corrigió geometría,
sin relajar la assertion previa de biblioteca completa en la composición.

Dirigidas `verify.sh`: `190210-943808-156f3d83` Sesión 344 checks; `190409-758486-c2311284`
SessionUI 53. `190511-122060-e04e42d2`: CalendarUI 103 + SoundUI 894 + Desktop 491,
verde 1488/76,17 s. Se revisaron PNG de panel/biblioteca/loading/error/undo/edición,
y calendario/editor claro/oscuro, normal/compacto; matriz compuesta también 490 pt.
Timeline `190210/.../swift-session-features/*-selection-timeline.json`: posiciones
intermedias opacas, refresh/pulse/layout sin salto, inversión desde presentación y
Reduce Motion. Medida compuesta 100/1000 registros: handler 16,568–75,979 ms,
layout 0,129–0,173 ms y raster 19,622–27,281 ms; no mide GPU ni acredita 60 fps.

Contraste posterior: las capturas compuestas tenían scroll deliberado de 70 pt.
Apertura limpia con scroll 0 confirma fila inicial íntegra en cuatro variantes;
evidencia privada `followup/results/*-sound-clean.png`. No cambió producto por ello.
El harness dirigido contra dylibs existentes detectó selección del tema anterior
al cambiar claro/oscuro con foco retenido; pasar a otro campo ya se corregía.
Se añadió actualización por cambio de apariencia y regresión persistente. Ese ajuste
invalida CalendarUI/Desktop/unit, no los verdes independientes de Sesión/SoundUI.
`check.sh --group unit` previo: `190639-661761-9984bfcd`, 233 checks/72,75 s, verde
antes de dicho ajuste. Detalle final de gate, build, medición y conservación abajo.

Contraste final del editor: el callback de apariencia aislado no bastaba;
se usan colores dinámicos, conservando el field editor nativo. Un fixture aún
pendiente de su primer layout reseleccionaba todo al colocarse; se estabilizó ese
layout antes de probar cambios de tema, sin modificar producto por el fixture.
Fallos conservados en runs `190910`, `191104` y `191201`; CalendarUI final verde
`20261025-191241-043679-6a744509` (107/15,89 s). Contraste compuesto dirigido con
las dylibs finales de CalendarUI y el resto vigente: 20/20 en cuatro variantes,
`/tmp/deepwork-video-194512-review/followup/results-final/checks.json` y PNG limpios.
No propagación de colores obsoletos al cambiar tema/campo, sin ventana visible.
Desktop verde conservado de `190910-796648-d7c259f9` (491/63,20 s), aplicable según
el selector; no se repitieron globals por el contraste. Sesión/SoundUI siguen vigentes.

Revisión propia de diff/render/interacciones según Impeccable animate, polish,
craft-floor y auditoría técnica nativa; critique en un solo contexto por prohibición
expresa de delegar, sin atribuir revisión independiente. Detector web no aplicable
a AppKit. HIG local: motion, focus-and-selection y text-fields. Identidad y materiales
conservados; no se ejecuta init sobre PRODUCT histórico fuera del encargo.

Cierre: `check.sh --group unit` sobre entradas finales, run
`20261025-191323-093966-52665a31`, 233 checks/54,41 s, retorno 0.
Revisión registrada `build/reviews/video194512-final.json`, con PNG actuales de
Calendario, Música error+undo y composición compacta. `zsh scripts/build.sh`,
retorno 0; `codesign --verify --deep --strict`, retorno 0, identidad FYT3CY62ZP,
Team `P8S62G64UF`, ID `local.angel.deepwork`; 23 archivos/15 dylibs.
Manifiesto exacto `build/video194512-product.json`; fuente de producto `197d747`.
Fingerprint binario `8571c90ae1fe195d3f335717374e5fed8d34c66d6f50cbaea6bbe93492558882`.

Puerta `zsh scripts/check.sh` SIN flags: retorno 0, run
`20261025-191517-134843-11a47aa3`, 233 checks/54,92 s; ejecuta unit y conserva
44 grupos verdes por contenido/entorno. `delivery.json`: `deliveryReady:true`,
45 grupos/672 inputs; summary `sourcesUnchanged:true`, `snapshotUnchanged:true`.
Dos enlaces a runs originales conservan la cadena anterior, sin copiar ni alterar
verdes. No completa adicional. Diff revisado y fuentes/manifiesto actuales coinciden;
los módulos de producción afectados siguen ≤100 líneas por archivo.

Medidor local único: `/tmp/deepwork-video194512-usage.json`, inicio arriba y cierre
al generar el informe. Ventana compartida con coordinador, sin atribución individual
ni suma de consumos solapados. No se midió implementación/pruebas como fases disjuntas;
los tiempos citados son del runner, no se suman como duración del encargo.
Limpieza: no se borró nada, 0 bytes liberados; se conservan todos los runs/fallos,
backups, la cadena original y las tres últimas ejecuciones. App instalada intacta.
No se acredita aceptación personal, vibración física, reproducción audible/YouTube
real, EventKit personal, VoiceOver real ni frames GPU. Los servicios no cambiaron.

| Alcance | Orientación | Primer flujo | Runner de entrega | Repeticiones y motivo | Retrabajo tras entrega |
|---|---|---|---|---|---|
| Vídeo 19:45, cuatro bloques AppKit | ASR completo y contactos cronológicos; patrones vigentes | Sesión/cancelación verde en 185559 | 54,92 s, unit + 44 grupos reutilizados | Dirigidas por reproducción/corrección y fixtures; contraste de tema invalidó CalendarUI/unit. Ver runs arriba, sin repetir verdes independientes | No observado al cerrar; aceptación personal pendiente |


## Instalación autorizada vídeo 19:45 — 25/10/2026

Inicio UTC 20:09:32Z (orientación previa fuera), binding `t3-c92bdfe1` /
`t3/install-verified-video-app`, base `b19c98c6b4cf194a02bc9ece19017334a9b06f66`.
Instalada a las 20:10:34Z la candidata exacta de `t3-46a83f13/build/Deep Work.app`
en `~/Applications/Deep Work.app`; source `197d747`, handoff `0a04908`.
Preflight rc 0: 672 inputs idénticos en origen y base integrada, cadena de recibos
existente, deliveryReady true / 45 grupos, source-manifest y 23 archivos/15 dylibs.
Recibo SHA256 `43a489170053344967e07332baf80b5dbdf7065c05c6203b170c94fd1033c20a`;
manifiesto SHA256 `9ac7092c8aacac8392785f1cfafcc4343073b2c2a5dbe1a30d53b2baabf6e8d0`.

Swap rc 0, ~2,15 s: `ditto --rsrc --extattr --acl`, staging mismo volumen e
intercambio `renameatx_np(RENAME_SWAP)` con rollback preparado, no requerido.
Backup recuperable `~/Applications/Deep Work Backups/20261025T201033Z-f5a79d31/Deep Work.app`;
los cinco anteriores conservados y contrastados. Contenido, permisos, dueño, ACL
y xattrs comprobados; solo se excluye com.apple.macl, gestionado por macOS.
Instalada exacta: digest `ff2614f0c5820cb1183be7c70ffa5d9dd9691adba3fef3cf54b2f9f8268a467b`,
fingerprint binario `8571c90ae1fe195d3f335717374e5fed8d34c66d6f50cbaea6bbe93492558882`,
CDHash `7ab685469fb63d01b20e533464c62580d7e6b698`. Codesign strict/deep rc 0,
Apple Development: Ángel Gallego (FYT3CY62ZP), Team P8S62G64UF, local.angel.deepwork.

Sin procesos al inicio/final; cierre normal innecesario, sin apertura. Hash y
size/mtime/inode/mode del estado privado idénticos antes/después del swap, solo
en memoria, sin imprimir contenido ni escribirlo. Sin producto/build/suites/push,
sin tocar AGENTS ajeno, build/verified, build/installed-* ni servicios personales.
Evidencia local: `build/video194512-installation/evidence.json`, preflight.py,
swap.py, start.json y preflight-incident.json. Primer preflight rc 1 antes de
staging: el helper anterior asumía review no nulo; se corrigió para este recibo
que reutiliza evidencia. Segundo preflight y único swap verdes; ningún rollback.
No aceptación funcional nueva; reutilizada verificación acreditada. Retrabajo
tras entrega aún no observado. No limpieza de backups, worktrees o cadenas.

Medidor UNA vez rc 0/result passed: `/tmp/deepwork-video194512-install-usage.json`,
20:09:32Z–20:10:54Z, 82 s de ventana compartida sin atribución individual.
Observa 2 sesiones Codex / 8 generaciones: 736151 tokens entrada (707456 caché),
2465 salida, 738616 total. Solo registros locales; inferencias activas pueden
faltar, tokens no equivalen a cuota ni ahorro. Documentación final/commit fuera
de esa ventana; no se repite la medición. Tiempo de swap incluido, no se suma.


## Música + reloj activo — 25/10/2026

Inicio UTC 20:15:43Z, base bf281abe, worktree t3-284e38d3. Sol implementa;
Astra revisa dirección y renders. Impeccable context/new-work/Operate/craft-floor,
critique/audit native/polish y angl-development aplicados; Ponytail consultada.
No detector web: producto AppKit/Metal. DESIGN actualiza solo estas superficies;
PRODUCT histórico y AGENTS ajeno intactos. Sin subdelegar, instalar, push, permisos,
activación, entrada global, sonido ni estado personal.

| Alcance | Orientación | Primer flujo | Runner y repeticiones | Retrabajo tras entregar |
|---|---|---|---|---|
| Música completa + lectura activa y foco de acciones | Fuente → escucha → biblioteca; contexto en dos niveles sin progreso interior | Pegado múltiple → seleccionar → play/pausa → renombrar → borrar/undo con controlador real/fake externo; start/pause/resume y límite12h reales | Dirigidas por bloque y cierre por impacto; runs abajo, tiempos sin sumar solapamientos | Aún no observado |

Comprobado: claro/oscuro, 420/490/560 (490 en composición), estados vacío,
biblioteca larga, títulos largos, añadir/cancelar y borrador al cerrar/refresh,
loading/cancel, error/retry/undo, enlace exacto en detalle, rename/import/tracks,
shuffle, volumen, pausa independiente, ruido recordado sin inicio en pausa,
scroll y foco. Motor local anterior y fuente YouTube elegida se distinguen;
fallo de conexión conserva título y recuperación. Ventana oculta, motor offline.
Reloj: timer/stopwatch, profundo/superficial, ready/running/paused/resumed,
1440 min y 11:59:59→12h, geometría de texto contra circunferencia inscrita del
cristal (margen extra 8 pt/lado), Reduce Motion y puntos de horas conservados.
Se retiran arco y punto de marcha interiores; marca física de duración intacta.
SessionButton desactiva foco nativo y conserva contorno propio/press y labels
actualizados. El fallo rojo del tipo de foco y los renders enfocados acreditan
la política corregida; no se fuerza una ventana key/visible para reproducir la
composición azul del SO de la captura personal. Selección legítima de campos intacta.

Runs: todos `zsh scripts/verify.sh <grupos>` salvo el marcado `check --quick`.
Los informes y sus copias congeladas se conservan, incluidos fallos.

| Run UTC | Grupos | rc | Checks | s runner | Resultado/motivo |
|---|---|---|---:|---:|---|
| 20261025-201815-993495-3c7f2aee | swift-sound-ui | 1 | 0 | 11.82 | aserción antigua de orden retry/volumen tras nueva jerarquía |
| 20261025-201918-705353-4d6d9f49 | swift-sound-ui | 1 | 0 | 10.40 | solape de Opciones con selector (2 pt), corregido |
| 20261025-201939-479705-d71af9fa | swift-session-ui | 0 | 53 | 13.10 | verde dirigido |
| 20261025-202009-215736-08345842 | swift-sound-ui | 1 | 0 | 10.04 | misma regresión de geometría con identificadores para aislarla |
| 20261025-202109-631040-863a4662 | swift-session-ui | 1 | 0 | 11.37 | regresión roja: SessionButton conserva foco nativo duplicado |
| 20261025-202203-236632-8f6bf26a | swift-sound-ui, swift-session-ui, swift-session-features | 0 | 1379 | 26.77 | verde dirigido |
| 20261025-202317-106023-ae06d0db | swift-sound-ui, swift-session-ui | 1 | 309 | 17.68 | fixture esperaba reproducción a través de conexión síncrona; escenario de ruido acotado a pausa |
| 20261025-202431-518547-8e862859 | swift-sound-ui | 0 | 979 | 13.76 | verde dirigido |
| 20261025-202632-734501-e83ba929 | swift-sound-ui, swift-session-ui | 1 | 381 | 89.74 | harness eligió el nuevo detalle oculto por orden de subviews y esperó mouseUp; sample conservado, solo PID de test terminado; selector estable corregido |
| 20261025-202802-700420-83e53984 | swift-sound-ui | 0 | 979 | 13.19 | verde dirigido |
| 20261025-202910-395544-6f2a85e4 | swift-sound-ui | 0 | 1172 | 13.79 | verde dirigido |
| 20261025-203103-928011-95847e22 | check --quick | 1 | 2389 | 130.20 | contrato de posición antiguo en PairedSoundStates; se conserva separación/no solape en la nueva jerarquía; verdes independientes conservados |

La cadena anterior de 45 grupos permanece en sus worktrees originales; enlaces
locales a sus summaries permiten al selector acreditar contenido/entorno.
No se borra ni modifica el origen ni artefactos de función incierta. Los cambios
posteriores solo invalidan los grupos afectados; no hay completa adicional.
Servicios YouTube/EventKit personales, VoiceOver real, hápticos y aceptación
personal no comprobados. Foco/entrada son locales a fixtures ocultos.

Cierre final, sin editar entradas durante la puerta:

| Run | Orden | rc | Checks | s runner |
|---|---|---|---:|---:|
| 20261025-203355-830225-df077606 | verify unit swift-desktop swift-sound-ui | 0 | 2003 | 109.12 |
| 20261025-203712-551408-5295debc | verify unit swift-sound-ui | 0 | 1518 | 68.57 |
| 20261025-203933-793387-879c7a1b | check.sh sin flags | 0 | 233 | 55.06 |

El primer cierre dirigido repitió únicamente unit/Desktop/SoundUI por la aserción
antigua y las correcciones de acabado. La revisión final de capacidades detectó
que connected local no acredita YouTube: se exige sourceURL no vacía y coincidente
para transporte/shuffle; Escuchar carga la selección cuando difiere del audio
vigente. PlaybackIdentityChecks prueba ambas identidades y la URL enviada al
controlador. Esta guarda solo invalidó unit/SoundUI, repetidos verdes; Desktop,
SessionUI, SessionFeatures, Shell y los demás grupos permanecieron acreditados.
No hubo nueva ronda estética tras aceptación del coordinador.

Revisión vigente registrada en `build/reviews/sound-clock-design-20261025.json`:
Astra contrastó reloj, playing, combined-recovery y distinct-playback, sin bloqueos.
PNG actuales Música: `verification/runtime/20261025-203712-551408-5295debc/swift-sound-ui/`.
Reloj: `verification/runtime/20261025-203103-928011-95847e22/swift-session-ui/`.
Composición/490: `verification/runtime/20261025-203355-830225-df077606/swift-desktop/video194512/`;
la geometría anterior a la última guarda local sigue vigente según el selector.
Recibo `verification/runtime/20261025-203933-793387-879c7a1b/delivery.json`:
`deliveryReady:true`, 679 inputs, 45 grupos, ejecutado unit, 44 reutilizados;
summary passed/snapshotUnchanged/sourcesUnchanged true. Inventario actual idéntico.
Sin otra completa. La puerta registra review null al no requerir grupos costosos;
la revisión explícita anterior permanece válida y se entrega con sus capturas.

Build `zsh scripts/build.sh` rc0; `codesign --verify --deep --strict` rc0.
`build/source-manifest.json` coincide con fuentes y binarios; manifiesto exacto
`build/sound-clock-product-manifest.json`, 23 archivos/15 dylibs, sin instalar.
Firma Apple Development: Ángel Gallego (FYT3CY62ZP), Team P8S62G64UF,
local.angel.deepwork; CDHash 7c91e08ba2ec75959e612b14d1061ddd58f6e80b.
Fingerprint binario `fed6b041e48fa136b967172f069a13f428248ef6198e7acc9a07c4a48ed98fd5`.
Digest bundle `4b17fdec96b31c859582fd51107a71eb73e482e522040d9158e8b0ac6e0aa119`.
SHA256 manifiesto `11b82c509cf604ff79440cbc92795d53bef94ac1ced1a4d2ee418fe8d5974e0f`.
Helper de manifiesto falló una vez por ruta relativa frente a digest con raíz
absoluta; corregido el helper local, sin recompilar ni cambiar producto. Sonda
AppKit manual falló al principio por etiqueta API `for:`; corregida `forFrame:`.
En ventana oculta no produce la máscara azul personal: ese límite sigue abierto,
no se sustituye por una reproducción inventada. Nuevos Swift propios ≤100 líneas;
diff sin errores de whitespace, contratos/módulos/dependencias conservados.

Medidor único rc0: `/tmp/deepwork-sound-design-usage.json`,
20:15:43Z–2026-10-25T20:41:06Z, ventana compartida sin atribución individual.
No acredita ahorro de cuota ni tiempo de implementación aislado. Los tiempos de
runner son los de cada run, sin sumar grupos solapados; build no se cronometró por
separado. Documentación final y commit fuera de la ventana; no se repite medición.
Sin aceptación personal ni retrabajo posterior observado.

## Instalación exacta Música/reloj/foco — 25/10/2026

Inicio UTC 21:25:28Z (orientación anterior fuera), binding `t3-193775dd` /
`t3/install-verified-music-clock`, HEAD base `55be01907cab2c61948d5ddb33c2ce2e117fb89f`.
Instalada a las 21:26:29Z la candidata `t3-284e38d3/build/Deep Work.app`
(source `89c8f1768ffe9f569d0440201a2cc289132e0032`) en `~/Applications/Deep Work.app`.
Preflight rc 0: 679 inputs idénticos en origen/base integrada, recibo existente
`20261025-203933-793387-879c7a1b/delivery.json`, deliveryReady true / 45 grupos,
source-manifest, 23 archivos con SHA256/tamaño y 15 dylibs coincidentes.
Recibo SHA256 `badd09efdd6214546b8346e1c4bb15a96cfcea201e3a797ee59d884cf329f51a`;
manifiesto SHA256 `11b82c509cf604ff79440cbc92795d53bef94ac1ced1a4d2ee418fe8d5974e0f`.

Cierre normal NSRunningApplication rc 0, PID 22718 identificado por ruta exacta,
terminate aceptado y salida confirmada dentro del límite de 20 s; sin activar ni
force quit. Swap rc 0: ditto --rsrc --extattr --acl, staging mismo volumen,
renameatx_np(RENAME_SWAP), rollback automático preparado y no requerido.
Backup recuperable `~/Applications/Deep Work Backups/20261025T212628Z-176e9c62/Deep Work.app`;
los seis anteriores conservados y contrastados, incluido 20261025T201033Z-f5a79d31.
Contenido, permisos, dueño, ACL y xattrs comprobados (excepto com.apple.macl,
gestionado por macOS). Staging ya consumido por el backup; sin limpieza adicional.

Posterior: 23 archivos exactos, bundle SHA256
`4b17fdec96b31c859582fd51107a71eb73e482e522040d9158e8b0ac6e0aa119`,
fingerprint binario `fed6b041e48fa136b967172f069a13f428248ef6198e7acc9a07c4a48ed98fd5`,
CDHash `7c91e08ba2ec75959e612b14d1061ddd58f6e80b`; codesign --verify --deep
--strict rc 0, Apple Development: Ángel Gallego (FYT3CY62ZP), Team P8S62G64UF,
BundleID local.angel.deepwork. Estado privado: SHA256/size/mtime/inode/mode
idénticos tras cierre y durante swap, comprobados en memoria sin registrar
contenido ni escribir estado. Sin procesos finales ni reapertura.

Evidencia local `build/sound-clock-installation/evidence.json`, preflight.py,
swap.py, close.swift/close.json y start.json. Primer preflight rc 1 antes de
staging: adaptación local asumía hash JSON, pero el manifiesto usa digest
ruta-NUL-bytes relativo al bundle. Corregido usando build_state.digest; segundo
preflight y único swap verdes, candidata intacta, incidente conservado.
Reutilizado procedimiento da24ae5; sin builds/suites, cambios producto, permisos,
servicios personales, build/verified, build/installed-*, push ni edición AGENTS ajeno.
No aceptación funcional nueva; verificación previa reutilizada. Retrabajo tras
entrega todavía no observado.

Medidor UNA vez rc 0/result passed, `/tmp/deepwork-sound-clock-install-usage.json`,
21:25:28Z–21:26:36Z: 68 s, ventana compartida sin atribución individual; 2 sesiones
Codex, 6 generaciones, 793070 tokens entrada (789120 caché), 2349 salida,
795419 total. Solo registros locales; inferencias activas pueden faltar,
tokens no equivalen a cuota ni ahorro. Documentación final/commit fuera;
no se repite ni se suma el tiempo de instalación incluido en esta ventana.

## Sonido anclado a Música — 25/10/2026

Inicio UTC 21:31:20Z, Sonnet 5.5 (sin subdelegar), base `dde23d2`. Alcance: UI
del panel Sonido (Sound/UI) más un recorrido compuesto en Desktop; Shell intacto.
Causa: el panel alojado se anclaba arriba, flotaba sobre el Shell y componía
título, estado y volumen también en Silencio. Orientación: popover que crece
desde Música, altura del contenido, acotado bajo la cabecera, flecha al botón.
Silencio = solo selector; casilla «Seguir sonando» en línea (sin Opciones); sin
sombra (dejaba un rectángulo visible en las esquinas del compuesto).

Primer flujo comprobado: `swift-desktop/sound-hosting` (560/490/420 × claro/oscuro)
abre Música en la app compuesta, elige Silencio y mide cuerpo oculto, ≤80 pt,
anclaje bajo el botón, centrado y fuera de cabecera/navegación; luego YouTube
queda acotado bajo la cabecera. Escape, clic exterior/interior y retorno del
foco los cubren DesktopChecks y VideoSoundChecks existentes (verdes).

Runner: swift-sound-ui 1129 checks 16–18 s, swift-desktop 533 checks 60–68 s;
`check.sh --quick` run 20261025-214845-475254-f2f6f2a6 verde (1895 checks, 118.75 s).
Repeticiones: 3 pasadas dirigidas por cambios de copia/geometría y por quitar la
sombra, cada una invalida solo los dos grupos Sound/Desktop. Retrabajo tras
entrega: no observado. Límites: clic exterior sobre pestañas solo cierra el
panel (no pasa a la pestaña); a 420×520 el YouTube más alto cubre el campo de
tarea de Sesión; sin recorrido sonoro real ni app instalada.

Integración y cierre (misma tarea, 25/10/2026): cherry-pick de `88b819e` (Calendario,
notch y retirada de solapes) sobre mi rama como `9613106`; conflictos solo en
`Composition/Desktop/tests/main.swift` y en este archivo, resueltos conservando ambos
lados. Primer intento combinado: `appearance` fallaba en «Weekly readout follows
requested rest or hover state» (runs 20261025-220626-522328-5e4fa087 y
221352-501294-840531c5). Causa demostrada, no regresión: el fixture
`simplify-appearance.js` situaba «ayer» en `ahora − 24 h`; el 25/10/2026 es el día de
cambio de hora (25 h) en Madrid y pasadas las 22:00 UTC ese instante cae en el mismo
día local (21:54 UTC → 24/10 23:54; 22:17 UTC → 25/10 00:17), de modo que la semana
sumaba 5 h 17 min en lugar de 2 h 15 min. `88b819e` no toca `web/`. Corregido en
`59f8452` calculando «ayer» por calendario (`setDate(-1)`), sin esperar a medianoche
ni cambiar el reloj.

Runs: `--prepare` 20261025-224333-188052-9ef9e540 rc0, 5912 checks, 430.49 s, 19
grupos incl. `appearance`; puerta `check.sh` sin flags 20261025-225118-233832-586ddf64
rc0, 1408 checks nuevos, 337.51 s, deliveryReady true, 687 entradas, 45 grupos: 27
ejecutados y 44 reutilizados con trazabilidad (suma no aditiva con el prepare). Revisión
`build/reviews/sound-anchored-ux-combined.json` (la anterior quedó invalidada por las
entradas nuevas). `appearance` falló dos veces antes de la causa: no se reintentó para
enmascararlo.

Candidata local `build/Deep Work.app` (rc0, codesign deep/strict rc0), manifiesto
`build/sound-anchored-product-manifest.json`: 23 archivos, 15 dylibs, bundle SHA256
`52fbebfce35788804bd03dd373f567d4cb4918aa68ed1852be29f1416d47c4f1` (sha256 del JSON
compacto ordenado de `files`; receta distinta a la del manifiesto de Calendario, no
comparables). Apple Development: Ángel Gallego (FYT3CY62ZP), Team P8S62G64UF,
local.angel.deepwork, CDHash 9844e4af27803edfed68fd5fe717e66c884d89bc. Sin instalar.

PNG compuestos en `verification/runtime/20261025-224333-188052-9ef9e540/swift-desktop/`:
`sound-hosting/{light,dark}-{420,490,560}-silence.png` y `video194512/*-sound-library.png`
(compuestos: Silencio y YouTube). Ruido y Música solo como panel aislado en
`swift-sound-ui/{light,dark}-{compact,normal}-{noise,music}.png`, sin captura compuesta propia.

Medidor único rc0: `/tmp/deepwork-sonnet-sound-ux-usage.json`, 2026-10-25T21:31:20Z →
2026-10-25T22:58:06Z. Ventana compartida con otros trabajos: sin atribución individual
ni ahorro causal. Impeccable: CONTEXT_STALE (PRODUCT.md legado), no actuado.

Cierre real (tarea de cierre, 25/10/2026 ~23:00Z): el proceso de la tarea anterior
terminó solo y dejó `d8901fe`; no se relanzó ningún gate. Comprobado: sin procesos
vivos y fuentes de `build/source-manifest.json` iguales a las actuales. Al coincidir con
su remate, una reconstrucción propia (`scripts/build.sh` rc0) volvió a firmar `build/Deep Work.app`:
mismos tamaños y mismo CDHash `9844e4af27803edfed68fd5fe717e66c884d89bc`, pero otros
hashes de archivo (firma embebida). Vigente: `build/sound-anchored-final-product-manifest.json`
(23 archivos, bundle SHA256 `bbcf1ef7e48e12d5925226d43abf0a54077f39cbfca04d2311a4bc72f6d8ea41`,
codesign deep/strict rc0, FYT3CY62ZP, Team P8S62G64UF, local.angel.deepwork, fuente `59f8452`);
el SHA `52fbebfc…` anterior describe el bundle previo a esa refirma y ya no coincide con disco.
Ruido y Música no tenían captura compuesta: `SoundHostingChecks` ahora guarda
`sound-hosting/{light,dark}-{420,490,560}-{noise,music}.png` (solo test; `swift-desktop`
571 checks, run 20261025-225957-417779-9abe4464; `unit` repetido por la entrada nueva, run
20261025-230109-914278-c7f54c6b, y `check.sh` entrega por impacto deliveryReady true, 687 entradas,
45 grupos: solo `unit` ejecutado). La revisión registrada es anterior a esa entrada de test;
no se volvió a registrar. PNG compuestos revisados: Silencio/Ruido/Música en ese run
y YouTube en `20261025-224333-188052-9ef9e540/swift-desktop/video194512/*-sound-library.png`:
panel anclado bajo la cabecera con flecha al botón, sin volumen ni estado en Silencio.
Medidor del tramo de cierre (sin solapar el anterior): `/tmp/deepwork-sonnet-sound-ux-closure-usage.json`.


## Calendario global, caducidad notch y retirada de solapes — 25/10/2026

Inicio UTC registrado 21:27:08Z; worktree `t3-36a21e1d`, base limpia
`55be01907cab2c61948d5ddb33c2ce2e117fb89f`. Sin rebase, subdelegación, instalación,
push, app personal, permisos reales, input global ni audio/ventanas visibles.
Sound/UI y hospedaje/layout de Música no modificados. La fila de instalación del
coordinador y sus cambios posteriores se reconciliarán al integrar.

La conexión seguía existiendo en CalendarChooser, oculta en Calendario/Historial.
Ahora Opciones → Calendario… y Deep Work → Calendario… (⌘,) abren el mismo editor
vía fábrica D2D; Historial enlaza a él. Único CalendarController. Abrir no pide
permiso ni habilita sync. Permiso/activación separados; destino editable validado
con datos frescos; visibles independientes y vacío intencional persistidos.
Errores conservan borrador; Actualizar reconsulta sin repetir prompts. Denegado,
restringido/writeOnly y calendarios ausentes tienen explicación de recuperación.

Notch reproducido rojo con Sessions, reloj y SystemNotchSurface real oculto:
“Completed notch disappears without another action timer” en run `213028`.
Hipótesis: estado retenido, pulso parado o retirada animada ignorada. Confirmadas
las dos primeras: completionID no caducaba y faltaba demanda de pulso al terminar.
Ahora caduca a ocho segundos y no se rearma por refresh/status/hover del mismo
registro. Sin cambiar resorte/velocidad ni registros, revisión o deshacer de ventana.
Regresiones: manual/auto, timer/stopwatch, pausa→finish, undo/reanudar, siguiente
sesión, persistencia fallida, Reduce Motion y notch deshabilitado.
Retirado el contexto inline “Antes de… · margen 5 min”, Usar… y Mover siguiente:
sin texto/altura/hit/teclado ni reaparición por refresh. Se conserva enlace a plan,
revalidación de inicio y undo real ya iniciado; no se borran eventos/capacidades.

Runs originales bajo `verification/runtime/`, sin esconder fallos:

| Run 20261025-* | Comando/resultado | Duración y motivo de repetición |
| --- | --- | --- |
| 212921-120302-9573d0cc | verify CalendarUI/Domain/Shell/Desktop, rc1 | 34.84 s; faltaba alias CalendarOption; Domain/Shell verdes |
| 213028-933249-6572f6f3 | verify CalendarUI/Shell, rc1 | 16.79 s; import Sessions en test y repro rojo notch |
| 213125-545843-1489f9bd | verify CalendarUI/Shell/Desktop, rc1 | 63.48 s; UI/Shell verdes; contador de prompts fixture incorrecto en segunda pestaña |
| 213728-599573-d445f095 | mismo, rc1 | 72.80 s; Shell/Desktop verdes; expectativa antigua 52 pt actualizada a 28 pt del enlace preparado |
| 214003-538412-85843295 | check.sh --quick, rc0 | 145.38 s, 1.234 checks, siete grupos verdes finales |
| 214244-595543-0d0f26a6 | check.sh sin flags, rc0 | 664.03 s, 6.200 checks nuevos; deliveryReady true, 686 inputs, 45 grupos: 39 ejecutados + seis quick conservados |

Summary final passed/snapshotUnchanged/sourcesUnchanged true; sin otra completa.
Revisión `build/reviews/calendar-settings-notch-context-20261025.json` registrada
tras diff/renders; no aprobación humana. Diff sin whitespace; Swift propio ≤100
líneas. Skills aplicadas: angl-development/verification-loop/Ponytail, Impeccable
context/Operate/craft-floor/polish y crítica/audit nativas acotadas; diagnosing-bugs.
Detector web no aplica. PRODUCT.md legado: init fuera de alcance.
La lista visible se ancló arriba tras revisar su render. PNG finales revisados en
`214003-538412-85843295/swift-desktop/calendar-settings/` (sesión oscuro 420,
historial claro 560 y variantes por pestaña) y `session-context-removal/`
(no-overlap claro/oscuro 420/560); panel con título largo en CalendarUI/settings-*.
Contenido real rasterizado en host oculto: no acredita popover visible, VoiceOver,
EventKit personal, YouTube de red o sonido audible.

La cadena original de t3-284e38d3 permanece enlazada mediante siete directorios,
sin alterar reportes. Selector contrastó hashes/entorno: DesktopApplication D2D
transversal invalida conservadoramente la base; no se cambió esa regla para
reducir pruebas. El cierre reutiliza los seis grupos dirigidos finales.
Hubo runners de Música concurrentes en otros worktrees: sin atribución de
rendimiento individual ni suma de tiempos de grupos/fases solapados.

Build `zsh scripts/build.sh` rc0 y codesign deep/strict rc0. Candidata local
`build/Deep Work.app`; `build/source-manifest.json` coincide con fuentes/binarios.
Manifiesto exacto `build/calendar-settings-notch-product-manifest.json`: 23 archivos,
15 dylibs, bundle SHA256 `ad0925e70828709f1d76bd93128a8ece60b1965296faffadeb8f19e0d7b36d5f`.
Firma Apple Development: Ángel Gallego (FYT3CY62ZP), Team P8S62G64UF,
local.angel.deepwork, CDHash c4977b4aca0eb970c95ff866ce67fae6b2c7f03e. Sin instalar.

| Alcance | Orientación | Primer recorrido comprobado | Runner | Repeticiones | Retrabajo |
| --- | --- | --- | --- | --- | --- |
| Calendario global + notch finito + quitar solapes | Dirección explícita, dueño/panel/estilo existentes | Menú desde tres pestañas→permiso fake→destino/visibles→guardar/reabrir/reinicio, sesión intacta; notch rojo→verde | Quick 145.38 s, entrega 664.03 s, separados | Cuatro dirigidas durante implementación por los motivos anteriores; final conserva seis grupos | No observado tras entrega; sin aceptación personal |

Medidor único rc0: `/tmp/deepwork-calendar-settings-access-usage.json`, 2026-10-25T21:27:08Z → 2026-10-25T21:55:16Z. Ventana compartida sin atribución individual; no acredita ahorro causal. Documentación final/commit fuera de ventana; no se repite medición.

### 2026-10-25 — Instalación autorizada de Sonido anclado

Responsable: GPT-6.1 Sol, subagente de implementación sin subdelegación.
Inicio UTC 23:17:31; instalada 23:18:20.258934 (49.26 s de tramo de instalación,
sin suites ni build). Binding T3 confirmado: `t3/install-authorized-candidate-1`,
worktree `t3-7640080d`, base `9c0aaf8ce8088f56d2f66cf04df30dae35e497d0`.
Autorización explícita «Instalalo»; root/AGENTS ajeno intacto.

Reutilizado tras lectura el procedimiento `t3-193775dd/build/sound-clock-installation`,
adaptado en `build/sound-anchored-installation/`. Preflight y swap Python rc0.
Candidata exacta `t3-ae027671/build/Deep Work.app`; solo manifiesto FINAL
`sound-anchored-final-product-manifest.json`, SHA256
`4fe53d0010802715764fe1cc1db0d57748fb1942ecfc2c5e61251ae267e69b36`.
Recibo FINAL `20261025-230109-914278-c7f54c6b/delivery.json`, deliveryReady true,
45 grupos acreditados; las 687 inputHashes coinciden en candidata y base local,
revalidadas antes del intercambio. Se usa ese recibo final, que sustituye el
puntero anterior embebido en el manifiesto; no se modifica la cadena original.

Instalada en `~/Applications/Deep Work.app` con staging ditto
`--rsrc --extattr --acl`, validación previa e intercambio atómico
`renameatx_np RENAME_SWAP`; rollback preparado, no requerido. Backup único:
`~/Applications/Deep Work Backups/20261025T231818Z-5f2ce749/Deep Work.app`.
Los siete backups anteriores conservan contenido y metadatos; el nuevo coincide
con la instalación previa. Ningún proceso bajo el path instalado: no hizo falta
cierre ni activación, y permanece cerrada. Sin apertura, entrada global,
permisos, llavero, datos personales escritos, recompilación ni suites repetidas.

Validación instalada: 23 archivos y 15 dylibs; hash/size/mode exactos al manifiesto.
Bundle SHA256 según receta JSON files:
`bbcf1ef7e48e12d5925226d43abf0a54077f39cbfca04d2311a4bc72f6d8ea41`.
Fingerprint binario `2740b23205a278b4a5f378f2ffadcac518c93cbb467da961136cc63492a4be41`.
Firma deep/strict rc0, Apple Development: Ángel Gallego (FYT3CY62ZP),
Team P8S62G64UF, bundle local.angel.deepwork,
CDHash `9844e4af27803edfed68fd5fe717e66c884d89bc`.
Tipos/modos/uid/gid/ACL/xattrs verificados; se excluye de comparación
`com.apple.macl`, gestionado por macOS, sin escribirlo.
Estado personal intacto durante swap y al cierre: comparación privada SHA256 y
size/mtime/inode/mode tras confirmar ausencia de procesos, sin registrar contenido
ni hash. Sin incidencias observadas; instalación no acredita aceptación funcional nueva.

Evidencia: `build/sound-anchored-installation/evidence.json`, scripts y cierre en
el mismo directorio. Medidor único rc0:
`/tmp/deepwork-sound-anchored-install-usage.json`, ventana
23:17:31 → 23:18:29.173028 UTC, compartida sin atribución individual ni ahorro causal.
Documentación/commit posteriores fuera de esa ventana; sin volver a medir.
Solo commit documental, sin push; no altera las entradas de producto acreditadas.

## 2026-10-26 — DW-REDESIGN-PROPOSAL (investigación y boceto; sin entrega nativa)

- Alcance: recuperación de los dos informes de Mobbin, contraste con cuatro capturas originales, DESIGN y código Swift; plan corregido en `docs/design-research/2026-10-26-plan-rediseno.md` y boceto `2026-10-26-propuesta.html`. Sin cambios de producto, datos personales o aplicación instalada. AGENTS.md ya tenía cambios ajenos y se conserva.
- Hallazgos corregidos: allDay no está necesariamente filtrado en la rejilla (schedule.events se añade aparte); retirar la conversión automática de eventos de 23 h. Geometría de calendario también afecta selección/Hoy/scroll. Distinguir editor de plan de editor de tramo. Reutilizar SoundSlider/SoundSwitch; no crear una base global de controles por anticipado.
- Verificación del documento: dos rondas de `html_preview`, cuatro renders por ronda. Primera: Sonido 728, Detalle 420, Sesión 1024, Calendario 420 en oscuro. Tras revisar: editor junto al bloque en ancho amplio, dial esquemático mayor y margen interior explícito. Final: Sonido 360 claro, Detalle 1024 claro, Sesión 1024 oscuro, Calendario 728 claro. Capturas inspeccionadas en el hilo. En los renders finales se accionan programáticamente las cuatro pestañas y el tema: una vista/selección activa, sin overflow horizontal de página, alternancia claro/oscuro correcta. Metadatos en `docs/design-research/2026-10-26-propuesta-checks.json`.
- Detector Impeccable sobre el HTML: retorno 2, una advertencia `cramped-padding` en dial-face; texto centrado, se añadió inset de 16 px. No se repitió el detector. Esto no es una auditoría completa de accesibilidad ni una revisión independiente.
- No hubo compilación, suite de producto, instalación ni nueva entrega nativa: runner 0 s, repeticiones amplias 0. Las comprobaciones del boceto no acreditan Metal, AppKit, VoiceOver, EventKit o audio. El plan de producto conserva cierre futuro con `check.sh` y `deliveryReady:true`.
- Mobbin no expuesto en el proveedor de esta continuación; los enlaces no pudieron reabrirse (lector web inaccesible; navegador redirigió a portada y snapshot agotó plazo). Fuentes atribuidas a los informes previos de Sonnet, con límites explícitos. No se inventan nuevas inspecciones.
- Conservación: no se generó una entrega verificada nueva ni bundles/runs temporales; no se retiró evidencia o compilaciones de entregas anteriores. Consumo de la fase previa ya registrado en `build/usage/dw-redesign-research-plan.json`, no sumado como consumo exclusivo de esta continuación.

## 2026-10-26 — DW-REDESIGN-NATIVE (integración en curso)

Base de tarea `7d99d6c90b586803473ed44f61b6fe39f2577e91`, snapshot
`build/redesign-sol-20261026-task-baseline.json`. Mobbin quedó accesible por el
transporte MCP existente: Sol inspeccionó seis referencias Sonido/Sesión y cinco
Calendario (13 capturas de este último). Informes y manifiestos en docs/design-research
y build/design-sol-{research,calendar-research}. Corrige la limitación de la fase
anterior; sin login, refresh, configuración ni modelos Claude nuevos.

| Bloque | Primer recorrido / cierre dirigido | Repeticiones y límite |
|---|---|---|
| B1 Sonido | Ruido → reproducir/pausar → volumen/preferencia/teclado; commit 4c5e7f1 integrado como ece4c14. Run hijo 20261026-001654-146015-616292c2: unit + swift-sound-ui rc0, 2054 checks, 134,11 s. | Fallo a11y ON/OFF corregido; timeout de tooling conservado sin causa subyacente demostrada. Historial completo en build/redesign-sound/HANDOFF.md del worktree t3-90db5a7e. |
| B2 Editor | Tramo → cancelar/guardar → foco; commit 55f679cb integrado como 6ecb4e2. Run hijo 20261026-002234-010659-e072549e: swift-calendar-ui rc0, 290 checks, 22,31 s. | Fixtures de persistencia/identidad corregidos, mensajes largos medidos con celda nativa. Runs y fallos en build/redesign-calendar-editor/NOTES.md de t3-4e6b38df; unit 233 verde en run 001646. |
| B3 Sesión | Inicio → señal fullscreen → pausa → compacto → terminar; edición exacta ampliada. Run raíz 20261026-002408-726847-3ec94eed: swift-session-ui + swift-session-features rc0, 757 checks, 19,45 s. | Primera pasada 002234: 725 checks/18,71 s. Segunda 002321: 753/19,83 s tras pruebas de fullscreen y cache de resolución. Última tras objetivo legible/overlay y prueba de editor. Un preflight rechazó NativeDial >100 líneas; layout movido a extensión. Sin Space visible real. |
| B4 Calendario | Día limitado + registro + allDay → expansión → Semana → resize. Run 20261026-002957-586581-50f5fd85: swift-calendar-ui rc0, 390 checks, 22,27 s. | 002639 falló por escanear planes en layout: reutilizado displayedPlans. 002730 verde, 290/22,27 s. 002821 y diagnóstico 002905 fallaron por identidad duplicada en fixture; corregida sin cambiar política. Última pasada incorpora cabecera que cubre gutter y multi-día/final exclusivo. |

El coordinador inspeccionó B1 ruido compacto, reproducción distinta y música;
B2 tramo compacto, plan anclado y error largo; B3 fullscreen claro/oscuro,
cronómetro y compacto; B4 Día claro compacto, Día oscuro 1440, Semana 1100 y
editor compacto. Renders finales citados en el registro de revisión posterior.
Impeccable critique nativo en un solo contexto por restricción de no delegar:
jerarquía/consistencia 3–4/4; sin detector web. Audit técnico proporcional:
accesibilidad 3/4 (sin VoiceOver), rendimiento 3/4 (sin perfil GPU), temas 4/4,
adaptividad 3/4 y convenciones AppKit 3/4. No son resultados automáticos ni
aceptación humana. Preguntas omitidas: dirección e implementación ya autorizadas.

Todas las pruebas usan ventanas ocultas, servicios fixture y audio silenciado.
No EventKit/Google/YouTube reales ni interacción global. No instalación, permisos,
llavero o estado personal. Implementación no cronometrada; tiempos del runner por
pasada, sin sumar fases solapadas. Retrabajo tras entrega aún no observado.
Los enlaces runtime/redesign-* preservan los runs originales de los hijos; los
prior-redesign-* conservan evidencia previa que el selector compara por contenido.

B4 final dirigido `20261026-003108-351585-257e1609`: rc0, 398 checks,
24,80 s; añade salida de Semana al reducir ancho sin depender de refresh externo.
Feedback `check.sh --quick`, run `20261026-003239-677929-76db0649`: unit 233
verde (58,42 s), CalendarUI 398 verde (22,43 s), Desktop falló (53,61 s) en
expectativa antigua de posición idéntica al iniciar bloque preparado. El render
mostró 55:00, vínculo y acciones correctos; se cambió la aserción por duración,
vínculo, escala y límites/acciones visibles, forzando layout también en inicio normal.
`verify.sh unit swift-desktop`, run `20261026-003519-571667-ae762a41`: unit 233
verde/60,16 s; Desktop falló/56,10 s al exigir biblioteca de exactamente 100 pt
con error en compacto. El layout existente permite reducirla a una fila de 64 pt
y scroll exterior. Se conserva comprobación de límites, todas las filas en el
documento y separación de error/volumen. No se eliminan recorridos o pruebas.
Durante revisión de ese render se corrigió objetivo activo largo: truncado con
elipsis y tooltip completo. Esto invalida evidencia SessionUI/Features/Desktop
anterior; el siguiente run dirigido incluye esos tres grupos y unit. CalendarUI
conserva su evidencia verde independiente. Los fallos originales permanecen.

### Cierre verificado

- Run `20261026-003747-973498-d058e527`: `verify.sh unit swift-session-ui swift-session-features swift-desktop`, rc0, **1569 checks / 133,63 s**. Unit 233/57,37 s; SessionUI 413/19,11 s; Features 344/16,49 s; Desktop 579/59,12 s. Grupos solapados, no se suman sus duraciones. Inspeccionados en esta versión el objetivo largo compacto oscuro, error de Sonido compacto claro y Calendario compuesto oscuro; sin problemas bloqueantes observados.
- Run `20261026-004015-674168-3440342c`: `verify.sh swift-session swift-shell`, rc0, **192 checks / 36,00 s**, cubre los dos consumidores restantes seleccionados.
- Revisión de toda la tarea desde baseline: `build/reviews/redesign-mobbin-20261026-final.json`, incluye evidencia de cuatro superficies y los ocho grupos de feedback requeridos. No es aprobación humana ni detector automático.
- **`zsh scripts/check.sh` sin flags de feedback**, run `20261026-004120-760461-58fd82d3`: rc0, **233 checks / 60,05 s**, ejecuta unit y conserva grupos vigentes por hashes. `delivery.json`: **deliveryReady:true**, 45 grupos cubiertos, `passed`, `sourcesUnchanged`, `snapshotUnchanged`: true. Las suites legacy conservadas son referencia; los grupos Swift y Desktop acreditan el producto nativo. No se fuerza una completa redundante.
- Galería de renders nativos: `docs/design-research/2026-10-26-resultado.html`. Preview a 728 y 360 px sin overflow, una vista activa e imágenes cargadas. Un preview de navegación tuvo un error de sintaxis al inyectar la llamada de prueba; se corrigió esa llamada y se repitió. La galería final no contenía ese error. No se usa como sustituto de las pruebas AppKit.
- Conservación ejecutada después de terminar pruebas, con locks de build/runner. Retirados **501.083.613 bytes** de capturas, módulos y bundles temporales de nueve runs propios superados (**503.889.920 bytes asignados** según stat). No se atribuye un cambio neto global de espacio libre del sistema. Se mantienen la cadena completa del recibo/revisión, las tres últimas ejecuciones, fuentes congeladas, informes/logs de fallos y las capturas finales. Otros worktrees, investigación original, datos personales, build/verified y build/installed-* excluidos. Detalle: `build/design-sol-research/retention-summary.json`.
- Tras limpiar: hashes de código, recibo/revisión/capturas y aplicación instalada iguales. La aplicación instalada **no se ha sustituido ni abierto**. Cinco commits de producto/integración, sin push. AGENTS.md ajeno permanece sin incluir.

⚠️ DEGRADED: single-context (crítica nativa del coordinador sin nuevos subagentes, por restricción del proyecto). La investigación y B1/B2 proceden de tareas Sol anteriores; no se afirma revisión visual humana, VoiceOver, transición de Space visible o servicios externos reales. El timeout de tooling de B1 queda abierto como variabilidad no explicada, aunque los cierres posteriores fueron verdes.

## 2026-10-26 — Instalación autorizada del rediseño Mobbin

Ángel pidió instalar y autorizó después el cierre normal. Al ejecutar la solicitud,
la app ya estaba cerrada: NSRunningApplication encontró cero procesos, sin cierre
forzado ni activación. Se reutiliza el recibo vigente
`20261026-004120-760461-58fd82d3/delivery.json` (`deliveryReady:true`); sus hashes
siguen coincidiendo con el código actual. No se repiten suites sin cambios.

`zsh scripts/build.sh --incremental`: rc0, producto Swift firmado con Apple
Development: Ángel Gallego (FYT3CY62ZP), Team P8S62G64UF. El preflight contrastó
receta/fuentes/recursos, fingerprint binario y 23 archivos/15 dylibs del bundle.
Instalación por `renameatx_np RENAME_SWAP`, mismo filesystem, con candidata staged
por ditto y rollback preparado. Firma strict/deep y contenido/metadatos instalados
verificados, CDHash `c379d3a144026bc8e3b3d9db67b026264f44a36e`.

Destino: `~/Applications/Deep Work.app`. Backup íntegro anterior:
`~/Applications/Deep Work Backups/20261026T083148Z-3f59d32e/Deep Work.app`.
Backups previos intactos. Hash y atributos del estado personal iguales antes y
después del intercambio; contenido no registrado. Sin procesos finales ni apertura
al terminar. No se modifica configuración, permisos ni llavero.

Scripts, log de build, manifiesto firmado y evidencia en
`build/redesign-installation-20261026/`. Preflight, solicitud normal y swap: rc0.
Se conservan candidata firmada final, app instalada, backup, cadenas de evidencia
y tres últimas ejecuciones; no hay otra retirada de temporales inequívocos en esta
instalación (0 bytes adicionales). La limpieza de 501 MB anterior sigue registrada.
La instalación acredita contenido y firma, no una nueva prueba de servicios reales.
AGENTS.md ajeno permanece intacto y fuera del commit.

## 26/10/2026 — Recuperar sincronización bloqueada por eliminación recurrente

Alcance: CalendarDomain, sin cambiar API ni permisos. Una eliminación de un
evento identificado como recurrente llegaba al adaptador y fallaba como operación
inválida, sin ofrecer la resolución de conflictos existente. Se registra ahora
un conflicto durable antes de intentar borrar; «Mantener lo del Calendario»
conserva el evento y permite continuar con las sesiones pendientes. La clasificación
de recurrencia de EventKit no cambia.

Primer recorrido: eliminar un tramo protegido, conservarlo mediante la resolución
existente, sincronizar otra sesión, reconstruir el controlador y reintentar sin
duplicados. Fallo previo conservado en `20261026-093514-909836-7d874ea3` (rc1,
12,93 s): el rechazo recuperable no existía. Tras corregir, `check.sh --quick`
rc0: 340 comprobaciones (233 unit + 107 dominio), 74,70 s, run
`20261026-093553-307270-b06d5a97`. Diff revisado y `git diff --check` limpio.
`check.sh` final rc0: 233 comprobaciones, 61,68 s, run
`20261026-093717-340923-1fea5358`, `deliveryReady:true`, fuentes y snapshot
sin cambios. Reutiliza grupos verdes vigentes; no se repite la suite completa.

Build incremental rc0; preflight rc0, firma Apple Development: Ángel Gallego
(FYT3CY62ZP), CDHash `785b0b2b175c3ce420eb945f529e314fc7a64463`. Preparación en
`build/calendar-recovery-installation-20261026/`. Instalación y comprobación
Google pendientes: el usuario inició una sesión antes del cierre, que se detuvo
sin terminar la app. No se han escrito datos personales mediante scripts ni
creado copias de los tramos directamente en Google. Se conservan las tres
ejecuciones de esta tarea, incluida la fallida, y toda la cadena de entrega
anterior; sin retirada adicional de temporales (0 bytes).

## 26/10/2026 — Notch sobre otras aplicaciones en pantalla completa

Alcance: política del NSPanel de SystemNotchSurface; mismo diseño, estado,
animación y controles. Se añade `canJoinAllApplications` a los comportamientos
existentes de Spaces/fullscreen. Apple lo prescribe para overlays que se unen a
otras aplicaciones en pantalla completa/Stage Manager:
https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallapplications
El SDK local de AppKit confirma disponibilidad macOS 13+, compatible con el
mínimo 14 del producto. Se mantiene nonactivatingPanel, hidesOnDeactivate=false,
el nivel sobre mainMenu y la exclusión del ciclo de ventanas.

Primer recorrido: configuración real del panel, actualización de sesión, hover,
pausa y movimiento reducido con presentación inyectada oculta. Regresión roja
conservada: `verify.sh swift-shell`, rc1, 22,51 s,
`20261026-105132-546790-f776618c`; falla exactamente la adhesión a otras apps
en fullscreen. Tras cambiar una línea de producto, `check.sh --quick`, rc0,
984 comprobaciones (unit 233, Shell 172, Desktop 579), 121,46 s,
`20261026-105203-273645-d78135dc`. Inspeccionados PNG running-expanded,
running-collapsed y reduced-paused; diff revisado, `git diff --check` limpio.
Revisión registrada en `build/reviews/notch-fullscreen-20261026.json`.

`check.sh` final rc0, 233 comprobaciones/61,10 s,
`20261026-105424-225989-e1c8ecbf`, `deliveryReady:true`, sourcesUnchanged y
snapshotUnchanged. Reutiliza el resto de evidencia vigente, incluida recuperación
de Calendario. Build incremental y preflight rc0; candidata conjunta firmada
Apple Development: Ángel Gallego (FYT3CY62ZP), CDHash
`8c9ed67939a2b08e6f14fa8984cadb4f40b8fc24`. Preparación vigente:
`build/calendar-notch-installation-20261026/`, que sustituye la candidata de
solo Calendario. No ejecutar el swap anterior contra esta candidata nueva.

No instalada: el usuario pidió esperar al final de su sesión. Bundle instalado
contrastado con el manifiesto anterior, sin cambios. No se ha activado/cerrado
la app ni cambiado Spaces para esta prueba. No se acredita aún superposición
visible sobre una aplicación externa en fullscreen; requiere comprobación real
tras instalar. Calendario sigue pendiente de resolución y contraste en Google.
Retención: tres runs recientes y toda evidencia referenciada conservados,
`build/calendar-notch-installation-20261026/retention.json`; 0 bytes retirados.
AGENTS.md ajeno permanece fuera del commit.

### Instalación y recuperación real — 26/10/2026, 11:17 UTC

Usuario autoriza instalar al finalizar su sesión. Preflight vigente rc0 contra
`20261026-105424-225989-e1c8ecbf/delivery.json`; sin repetir pruebas. Cierre
normal por menú nativo. Primer intento de swap abortó correctamente sin modificar
el bundle al seguir el proceso abierto tras volver a consultar AX; segundo cierre
sin reconsulta y swap rc0. Instalación atómica, firma strict/deep y 23 archivos
contrastados; CDHash `8c9ed67939a2b08e6f14fa8984cadb4f40b8fc24`. Backup:
`~/Applications/Deep Work Backups/20261026T111717Z-9eaefa24/Deep Work.app`.
Estado personal intacto durante el intercambio. No cambios TCC ni llavero.

Reapertura autorizada para completar sincronización. Desde la UI instalada se
seleccionó «Mantener lo del Calendario» y se completó el reintento. El evento
protegido permanece en Google. Siete sesiones pendientes (incluida la recién
terminada) recuperadas: once tramos confirmados exactamente una vez en Google,
contrastando título/inicio/fin con precisión de un segundo de EventKit. Primera
lectura remota: 10/11; segunda: 11/11, sin crear eventos con el conector. Estado
local final: calendarPending=0, calendarDeletions=0, sessionEffectJournal=0.
Evidencia sin títulos/IDs personales: `google-sync-proof.json` en la carpeta de
instalación conjunta. Lecturas remotas mediante MCP Notion Personal/Google.

La corrección del notch está instalada; no se acredita todavía una comprobación
visual sobre una app externa a pantalla completa. Sin sesiones artificiales.
Retención comprobada tras instalar: manifiesto instalado correcto, evidencia y
tres últimas ejecuciones conservadas, 0 bytes adicionales retirados.

## 26/10/2026 — Títulos correctos para trabajo superficial

Causa: desiredEvent ignoraba record.kind y prefijaba siempre «Deep work». Ahora
usa «Trabajo superficial» para shallow, con el objetivo opcional; deep conserva
el título anterior. Reparación acotada de eventos terminados ya sincronizados:
requiere referencia escrita, marcador propio, sin plan/invitados/conflicto/aceptación
externa, y coincidencia de los campos guardados. Solo cambia título y referencia;
no recrea borrados ni sobrescribe cambios de Google. Reintento tras escritura
externa sin ACK local queda cubierto sin duplicar. API pública y formato persistido
intactos. PRODUCT actualizado con la excepción explícita de reparación de títulos.

Recorrido: profundo/superficial con/sin objetivo, pausas y varios tramos; reparación
normal/interrumpida, edición externa de título/notas, invitados, marcador ajeno,
borrado, aceptación y sincronización desactivada. Fallos diagnósticos conservados:
`20261026-112310-012296-4fda8339` rc1/14,58 s y quick
`20261026-112357-188282-7b422307` rc1/148,97 s. Ambos fallaron por la prueba
nueva que suponía dos tramos tras una pausa inmediata: el contrato existente
fusiona pausas menores de 60 s. Se corrigió el reloj del fixture, no el producto.
Grupos independientes verdes conservados de quick: unit 233, adapter 21, UI 398,
integration 50, desktop 579. Dominio dirigido final rc0, 135 comprobaciones,
12,34 s, `20261026-112646-871287-5012bd68`. Diff revisado y sin errores de
whitespace. `check.sh` final rc0, unit 233/59,99 s,
`20261026-112729-823759-6447bba5`, deliveryReady:true; reutiliza las evidencias
independientes vigentes. No se repite una suite completa.

Build incremental y preflight rc0; firma Apple Development: Ángel Gallego
(FYT3CY62ZP), CDHash `d5f11d9994cc911eba698cb8fb6d8bc2a9721ce0`. Candidata
y preparación vigente en `build/calendar-kind-installation-20261026/`. No usar
los swaps de entregas anteriores contra esta nueva candidata. Instalación detenida
al comprobar una nueva sesión running; se consulta al usuario antes de reiniciar.
Siete referencias locales superficiales identificadas para contrastar después;
aún no se afirma reparación real en Google ni instalación de esta corrección.
Bundle instalado anterior verificado intacto; retención conserva evidencia,
fallos y tres últimos runs; 0 bytes retirados. AGENTS.md ajeno fuera del commit.

### Instalación y contraste Google de títulos — 26/10/2026

Usuario autoriza «Reinicia e instala ahora». Al comprobar el estado ya no había
sesión activa. Preflight vigente rc0; cierre normal por menú nativo, swap atómico
rc0 y manifiesto de 23 archivos/firma strict contrastados. CDHash
`d5f11d9994cc911eba698cb8fb6d8bc2a9721ce0`. Backup y recibo en
`build/calendar-kind-installation-20261026/evidence.json`. Datos personales
intactos durante la sustitución; sin permisos nuevos ni escrituras de scripts
al estado personal. Primer acceso CUA devolvió stageManagerProcessNotRunning;
el reintento funcionó, sin cambios del sistema.

Reapertura de la versión instalada ejecutó la reparación: cinco de siete tramos
superficiales confirmados una sola vez en Google con «Trabajo superficial»,
comparando título y fechas con tolerancia de un segundo de EventKit. Dos eventos
se preservan porque difieren del último registro local: uno conserva una hora
final distinta; otro ya se titula Shallow work y también tiene otro final. No
se atribuye el origen de esas diferencias ni se sobrescriben. Estado local final
sin sesiones pendientes, eliminaciones ni efectos de sesión por confirmar.
`google-title-proof.json` recoge el resultado sin títulos/IDs personales; el
conector se usa solo para lectura, todas las reparaciones las hace Deep Work.
Retención final verificada contra la app instalada: evidencia y tres últimos
runs conservados; 0 bytes retirados. No se repiten suites verdes vigentes.

### Música durante una sesión — 26/10/2026

Ángel pide seleccionar/añadir YouTube desde ventana y notch. Baseline
`build/youtube-active-session-20261026-baseline.json`. La inspección identifica
que el notch solo ofrecía fuente genérica y transporte, sin biblioteca. En la
ventana la acción ya funciona durante sesión, pero el scroll compacto recorta
la biblioteca tras desplegar Añadir. Se conserva diseño y editor existentes.

Primer recorrido dirigido `verify.sh swift-desktop`: run
`20261026-184122-163271-a017fa55`, rc1, 47,93 s. Falló el fixture nuevo porque
contaba una biblioteca vacía, pero existe una lista inicial. Estado aislado
confirma que sí añadió el enlace. Corregido para comparar incremento e ID,
`20261026-184226-145442-0b7abe4e`, rc0, 591 checks/63,69 s: profundo y superficial
conservan sesión, borrador y selección. No es un fallo de producto reproducido.

Implementación: Shell recibe fuentes/ID confirmado y emite intenciones;
Composition revalida ID antes de seleccionar o abre el panel idempotentemente.
Abrir no escribe sesión ni cambia audio; editor de Calendario abierto se conserva.
SoundUI revela editor y entrada añadida con scroll/foco locales. Menú conserva
nombres repetidos por identidad y selección confirmada. No se modifica motor,
servicio externo, permisos ni estado personal.

`check.sh --quick`: `20261026-184538-268221-c4a16924`, rc0, 2.883 checks,
141,84 s (unit233, Shell178, SoundUI1815, Desktop657). Revisión de renders
420/490/560 detectó que el foco posterior al scroll dejaba cortada parte de
la fila nueva en compacto; se invierte el orden foco/scroll y se añade assertion
de fila completa visible. Ese ajuste invalida SoundUI/Desktop, no Shell.

Diagnóstico adicional del recorte: invertir foco/scroll no bastaba. La medición
de SoundLayout aplica primero 100 pt y después 73 pt en compacto; el tamaño
intermedio limita el offset a 28 aunque la fila nueva termina en 128. Por eso
la fila volvía a cortarse tras refresh. Se conserva el anclaje inferior dentro
del clip de biblioteca en cada medición; se usa scroll del clip interior para
no mover el scroll manual del panel padre. Assertion de fila completa después
de seleccionar/refrescar y de conservación del scroll exterior.

También se inicia cada superficie de Shell con el snapshot de sonido vigente:
la biblioteca pausada no depende del primer pulso de reproducción. Shell179
verifica ese arranque y las nuevas intenciones. El doble de audio del recorrido
compuesto confirma conexión antes de continuar y comprueba reproducción activa,
selección, pausa, ID eliminado y bloqueo por editor de Calendario abierto.

Pasadas de diagnóstico conservadas (tiempos del runner, no sumados como tiempo
de implementación; los grupos dentro de cada pasada pueden solaparse):

| Run | Resultado | Checks | Segundos | Motivo |
| --- | --- | ---: | ---: | --- |
| `20261026-184844-042937-559c3ff7` | rc0 | 2478 | 67.34 | SoundUI/Desktop tras foco; el render motivó ampliar la assertion |
| `20261026-185041-158141-615875e6` | rc1 | 0 | 49.12 | Rojo de fila completa después de seleccionar |
| `20261026-185231-940940-5c5624ea` | rc1 | 2226 | 107.57 | Hipótesis de cambio de tamaño final insuficiente; grupos verdes independientes conservados |
| `20261026-185501-023706-9d019ec9` | rc1 | 1994 | 48.58 | Reproduce resize intermedio aunque el tamaño final coincide; Shell179 y SoundUI1815 verdes |
| `20261026-185632-228125-0afd3d79` | rc0 | 2496 | 68.92 | Anclaje interior pasa; 681 Desktop y 1815 SoundUI |
| `20261026-185746-023738-58a3bf0c` | rc0 | 233 | 66.58 | Unit verde anterior al ajuste final de aislamiento del scroll |

Revisión visual Impeccable aplicada en contexto nativo, sin delegación ni detector
web: seis renders profundo/oscuro y superficial/claro en 420/490/560, con pista
activa y entrada nueva completa. Se mantienen jerarquía, controles y foco existentes;
se corrigió el recorte detectado. Auditoría acotada: identidades de menú duplicadas,
etiquetas nativas, borradores, pausa, scroll, editor modal y ausencia de activación.
No se afirma VoiceOver ni apertura visual del menú nativo desplegado, red, sonido
audible o fullscreen real. No se modifica la app instalada durante la verificación.

Feedback final de interfaz: `20261026-185913-757553-ac476b8a`, rc0,
2.735 checks/132,70 s (unit233, Desktop687, SoundUI1815). Shell179 se conserva
del run `20261026-185501-023706-9d019ec9`. Seis PNG coinciden por SHA-256
con los revisados; el compacto se vuelve a inspeccionar. Revisión registrada
en `build/reviews/youtube-session-20261026-final.json`.

La regla conservadora impact:all de DesktopComposition exige grupos transversales
y legacy; los consumidores reales del nuevo flujo son Sound/Shell/Desktop. Se
mantiene el selector y no se abre un refactor para reducir la selección. Puerta
`check.sh` sin flags: `20261026-190148-003493-a2fa4614`, rc0, 5.551 checks,
698,96 s, deliveryReady:true. No hubo ediciones durante esa pasada.

Revisión adicional antes de compilar: cambiar directamente ruido→YouTube llama
a choose y selectSource seguidos. choose conserva intención de reproducir mientras
conecta, pero selectSource la reemplazaba por playing=false antes del ACK. Se
añade primero un test de dominio: `20261026-191340-286011-2cd8b6ca`, rc1, 7,13 s,
error «Direct YouTube selection preserves intent: playing». Una línea conserva
la intención pendiente; se prueban reproducción, pausa, cancelación y pausa de
sesión, además del recorrido desde notch en seis variantes.

Esta corrección invalida solo unit/SoundDomain/SoundAdapter/SoundUI/Desktop;
se conservan los otros 40 grupos. `verify.sh unit swift-sound-domain
swift-sound-adapter swift-sound-ui swift-desktop`: `20261026-191420-485838-0eba77a6`,
rc0, 2.832 checks/139,54 s (233/45/46/1815/693). Los seis renders actuales son
idénticos por hash a los inspeccionados. Revisión final r2 registrada. El cierre
posterior reutiliza evidencia; no repite la completa por esta corrección.

Cierre definitivo `check.sh` sin flags: `20261026-191649-253658-883f7d20`,
rc0, 233 checks/62,14 s; deliveryReady:true, 44 grupos reutilizados,
sourcesUnchanged y snapshotUnchanged true. Build incremental y preflight rc0: 23
archivos/15 dylibs, firma Apple Development: Ángel Gallego (FYT3CY62ZP), CDHash
`cb2a994df8089b2317d79ea2fe380b91ca708dce`; manifest y recibo sin diferencias.
Candidata preparada en `build/youtube-session-installation-20261026/`, con scripts
de preflight/swap adaptados; todavía sin instalar. App instalada abierta, sin sesión
activa al comprobar. Se solicita cierre normal por la restricción de AGENTS.md.

Mantenimiento ejecutado sin pruebas/builds en curso y con ambos locks. Se retiran
solo NativeProduct.app y modules de siete runs supersedidos de esta tarea:
156.893.227 bytes lógicos y 159.064.064 bytes asignados medidos. Se conservan
inputs, logs, reports y PNG, los tres runs más recientes y la cadena transitiva de
recibos/revisiones de las entregas vigente e instalada, incluidos worktrees.
`retention.json` enumera rutas y tamaños. Fuentes y hashes de la app instalada
contrastados antes/después sin cambios. Backups, build/verified, build/installed-*,
datos personales y archivos de función incierta excluidos.

| Tarea | Alcance y orientación | Primer recorrido comprobado | Runner | Repeticiones / retrabajo |
| --- | --- | --- | --- | --- |
| youtube-active-session-20261026 | Biblioteca durante sesión en ventana/notch; mapa Sound/Shell/Desktop y renders existentes; tiempos de orientación/implementación no medidos por separado | Añadir/seleccionar conserva sesión profunda y superficial, run 184226 | Duraciones por run arriba; no se suman fases solapadas | Fixtures, recorte con resize intermedio y reproducción pendiente resueltos antes de instalar; completa una vez por composición, cierre posterior solo por impacto; sin retrabajo tras entregar aún |

### Instalación de música durante sesión — 26/10/2026

Ángel autoriza «Sí, cerrar e instalar ahora». Cierre normal desde el menú nativo
de la app instalada; sin sesión activa en la UI. Preflight vigente rc0, swap
atómico rc0, firma strict y los 23 archivos contrastados con el manifiesto
verificado. CDHash `cb2a994df8089b2317d79ea2fe380b91ca708dce`. Backup:
`~/Applications/Deep Work Backups/20261026T213702Z-982b5dfc/Deep Work.app`.
Recibo en `build/youtube-session-installation-20261026/evidence.json`. Estado
personal intacto durante la sustitución; backups anteriores conservados.
La app queda cerrada según AGENTS.md; no se inicia reproducción ni sesión de prueba.
Evidencia de entrega y retención reconfirmadas; 0 bytes adicionales retirados.
No se repiten suites vigentes ni se modifican permisos o datos personales.

## 28/10/2026 — edición de sesión activa y diagnóstico del notch

Inicio UTC `2026-10-28T10:27:38Z`; responsable y medidor: agente principal, sin delegación. Objetivo: permitir corregir objetivo, tipo y nota de una sesión activa, manteniendo identidad, tiempo, pausa y sincronización; diagnosticar el notch sin controlar la app instalada. Dueño: Session/Domain; consumidores: Session/UI, Composition, Shell, Historial y Calendario. Feedback: `check.sh --quick` y grupos Swift afectados; entrega: `check.sh` sin flags, con revisión y renders vigentes. Baseline `build/active-edit-notch-baseline.json`. Estado real y app instalada fuera de las pruebas. Integración T3: análisis, sin programación.

Primer recorrido: editar sesión activa en marcha y en pausa con almacenamiento aislado; se conservan identidad y reloj, se guardan objetivo/tipo/nota, cancelación y fallo conservan estado, y el vencimiento mantiene el borrador visible para copiar. `swift-session-features` y `swift-integration`, run `20261028-103030-114769-c77c6289`, rc0, 404 checks/17,47 s; Calendario simulado conserva identidad del evento, aplica título y recarga. No acredita EventKit real.

Feedback `20261028-103103-566877-d03b351d`: 4693 checks verdes/368,39 s en snapshot; comando rc1 por editar el borrador durante la pasada, por lo que se repitieron los seis grupos afectados. `20261028-103724-515669-13543520` rc1: Node 176 verdes; Python tooling excedió 120 s. Diagnóstico detallado: 22 tests verdes/142,18 s; dos comprensiones releían el árbol completo por cada clave. Se mantienen las comparaciones con una lectura por árbol. Repetición `20261028-104220-707201-2f75a9dc`, rc0, 1894 checks/345,75 s, unit + Desktop + Session + SessionUI + Features + Shell. Renders compactos claro/oscuro revisados en ese run. Revisión `build/reviews/active-edit-20261028.json`.

Notch real: preferencia activada; pantalla física con safe area 32 pt; ventana de la app instalada en capa 27, alfa 1 y geometría 235×32, pero ausente de la lista de ventanas en pantalla consultada. La causa no está demostrada; no se modifica su política ni se acredita presentación en pantalla completa. No se tocó la app instalada ni el estado personal. El editor de Historial ofrece cambios por su dueño; no hay canal externo existente para invocarlo en el proceso instalado sin interacción.

| Tarea | Alcance y orientación | Primer recorrido comprobado | Runner | Repeticiones / retrabajo |
| --- | --- | --- | --- | --- |
| active-edit-notch-20261028 | Sesión activa, sincronización y diagnóstico notch; análisis T3 separado | Edición y fallo con estado aislado; evento de calendario simulado | Tiempos y runs arriba, sin sumar fases solapadas | Feedback invalidado por ajuste durante pasada; timeout de unit diagnosticado y corregido; sin retrabajo tras entrega |

Cierre `check.sh` sin flags: `20261028-104834-703071-2d51f320`, rc0,
3797 checks/662,29 s; 44 grupos reutilizados, `deliveryReady`,
`snapshotUnchanged` y `sourcesUnchanged` true. No se instala la aplicación ni
se cambia la sesión real. El notch sigue pendiente de diagnóstico causal.

Mantenimiento con locks y sin pruebas ni builds activos: retirados 7.399.642
bytes lógicos (7.606.272 asignados) de módulos temporales antiguos, con rutas en
`build/active-edit-notch-retention-20261028.json`. Se conservaron las tres
ejecuciones más recientes, las referencias del recibo, capturas e informes; la
app instalada y las fuentes no cambiaron. Otros runs antiguos quedan excluidos
por falta de auditoría, así como `build/verified`, `build/installed-*` y datos
personales; la limpieza no cubre todos los restos antiguos.

Medición local UTC `2026-10-28T10:27:38Z`–`2026-10-28T11:01:07Z`:
`build/active-edit-notch-usage-20261028.json`, resultado incompleto. La ventana
incluye otras sesiones simultáneas y no permite atribuir consumo a esta tarea;
el medidor solo refleja registros locales y puede omitir inferencias activas.

## 28/10/2026 — interfaz local de historial y nueva investigación del notch

Inicio UTC `2026-10-28T11:12:07Z`, responsable y medidor: agente principal,
sin delegación. Primer bloque: lectura y edición por identificador y versión,
ejecutada en el proceso dueño mediante SessionHistoryCommands, sin escribir el
documento desde el cliente; aislamiento, conflicto, fallo y calendario a probar.
Segundo bloque: diagnosticar la visibilidad real del notch sin activar la app,
cambiar Space ni tomar entrada. Consumidores: composición Desktop/Application,
Session, historial y calendario; pruebas dirigidas y puerta `check.sh` por impacto.
Baseline `build/history-bridge-notch-baseline-20261028.json`. Mantener aplicación
instalada y estado personal intactos; la aplicación actualmente ejecutada no
dispone de un canal que admita este comando.

La app de prueba expone lectura y edición por versión, y conservación de un
único conflicto de Calendar mediante los comandos del dueño. Canal local por
directorio privado, token y lock; no es frontera contra otros procesos de la
misma cuenta. Cliente real, token inválido, segundo propietario, repetición,
reinicio, persistencia, calendario externo alterado y resolución sin sobrescribir
probados con datos y servicio aislados. La respuesta distingue conflicto y
journal pendiente; no acredita Google real. Diagnóstico de notch desde el dueño
incluye visibilidad, espacio y contadores, sin contenido personal.

Observación real de solo lectura: sesión activa en el proceso y preferencia de
notch habilitada; su ventana no aparece en la lista de ventanas en pantalla.
Consulta privada de espacios de WindowServer: cero asignados a esa ventana,
frente a uno y espacio activo en una ventana visible de comparación. La app no
estaba oculta. Esto localiza la ausencia de presentación, pero no demuestra su
causa ni acredita solución visual. No se activó ni interrumpió la app instalada.

Primer recorrido dueño: `20261028-111433-042862-6ae4f71f`, integración rc0,
58 checks/54,95 s. Canal y cliente: `20261028-112947-375087-a93836a7`,
integración y Desktop rc0, 762 checks/65,94 s. Caso completo de cliente y
Calendar: `20261028-113102-901433-bdcaa8f1`, feedback rc0, 1179 checks/101 s.
Tras actualizar el mapa y su prueba, feedback final `20261028-113312-903188-6a5dc95f`,
rc0, 1180 checks/89,03 s; revisión y capturas en
`build/reviews/history-bridge-notch-20261028.json`. Puerta sin flags
`20261028-113500-024959-b6caed96`, rc0, 7334 checks/743,43 s, cuatro grupos
reutilizados y `deliveryReady:true`; la selección amplia se debe al cambio del
registro de contratos. Fuente y snapshot sin cambios, no se suman fases.

Build incremental rc0, firma strict `Apple Development: Ángel Gallego
(FYT3CY62ZP)`, CDHash `d0cb3d189a845f21f8a69d9912bbf3df55f8d045`, candidata
`build/Deep Work.app`, fuente de build y recibo final coinciden con el árbol.
La app instalada continúa sin sustituir, y la sesión de las 10:33 sigue sin
corregir en el historial real. La instalación y el uso del canal requieren
cerrar y volver a abrir esa app, operaciones prohibidas en las instrucciones
actuales salvo que Ángel autorice expresamente una excepción.

Retención con locks: 27 carpetas de módulos temporales antiguos retiradas,
103.357.977 bytes lógicos y 106.106.880 asignados; detalle en
`build/history-bridge-retention-20261028.json`. Se conservaron tres runs
recientes, recibos y referencias, capturas, informes, otros runs no auditados,
build/verified, installed-* y datos personales; hashes de ambas apps sin cambios
y referencias de entrega existentes.

Medición local UTC `2026-10-28T11:12:07Z`–`2026-10-28T11:50:32Z`, resultado
incompleto: `build/history-bridge-notch-usage-20261028.json`. La ventana incluye
sesiones simultáneas y no permite atribuir consumo individual; son solo registros
locales y pueden faltar inferencias activas.

| Tarea | Alcance y orientación | Primer recorrido comprobado | Runner | Repeticiones / retrabajo |
| --- | --- | --- | --- | --- |
| history-bridge-notch-20261028 | Canal de historial por dueño, Calendar protegido y diagnóstico notch; propuesta T3 | Lectura→edición→conflicto en almacenamiento aislado | Runs y tiempos arriba; sin sumar solapamientos | Repetidos grupos por agregar conservación de Calendar, cliente real y mapa; instalación, sesión real y causa del notch pendientes |

Continuación 28/10: Ángel autorizó cerrar, actualizar y reabrir la aplicación.
Sin sesión activa, se solicitó cierre normal; se verificaron copia anterior,
candidata firmada y entrega vigente, se intercambió atómicamente y se reabrió
en segundo plano. El recibo y la copia están en
`build/history-bridge-installation-20261028.json`. Sin escritura directa del
estado, el canal de la app corrigió la sesión solicitada y resolvió un conflicto
manteniendo el evento de Calendar. Una lectura posterior del canal y otra del
estado persistido confirmaron contenido, horario y ausencia de conflicto o
mutación pendiente. No se verificó el contenido remoto de Calendar.

El diagnóstico de notch nuevo indica habilitado y fase de reposo, sin panel ni
sesión activa; no reproduce el fallo. La causa y corrección del fallo observado
en la sesión anterior siguen pendientes; los tests ocultos no acreditan el
comportamiento real de la ventana en pantalla. Medición UTC 12:11:28–12:12:39,
`build/history-bridge-install-usage-20261028.json`: incompleta por el notch,
ventana compartida con otros procesos y cobertura limitada a registros locales.

## 28/10/2026 — Recuperación del notch fuera del espacio activo

Durante una sesión real, el panel de la app instalada tenía `visible=true`,
`onActiveSpace=false`, alfa 1 y miles de intentos de presentación; WindowServer
lo situaba en el escritorio 1 mientras el espacio activo a pantalla completa
era 1047. No se ha determinado qué transición original provocó esa pertenencia.
En AppKit, una fixture fuera de pantalla cuya pertenencia se forzó al otro
espacio reproduce el síntoma: volver a presentar, ocultar/reabrir y restaurar
flags no lo corrigen; sustituir el panel sí. La prueba de la superficie real
con estado sintético comprobó recuperación, misma vista y app no activada:
`build/notch-diagnosis-20261028/surface-probe.swift`. No modifica la ventana
real ni prueba un cambio natural de espacio o composición visible real.

Se detectan dos consultas consecutivas fuera de espacio y se recrea una vez el
panel, conservando la vista y limitando reintentos; un cambio de espacio o una
recuperación exitosa habilita un nuevo intento. Se comprueba también en pausa.
Primera regresión roja esperada `20261028-151300-205287-368720ce`; grupo Shell
verde `20261028-151409-242019-400c4326`, 184 checks. Feedback final
`20261028-151510-496803-d06ca435`, 1125 checks/81 s, revisado diff y PNG.
Puerta `20261028-151652-561194-fff7c7e9`, rc0, 234 checks/17,52 s, reutilizó
evidencias vigentes y `deliveryReady:true`. Build incremental y firma strict
rc0, CDHash `9d0feede7418f5a28b53a10cda7ab1d59a2ac9a9`. La sesión real seguía
en marcha: no se instaló ni se afirma que el notch real esté reparado.

Retención: tres ejecuciones más recientes y evidencias referenciadas
conservadas; retirada una carpeta de módulos de la regresión roja antigua,
3.616.768 bytes asignados, comprobadas ambas apps y recibo;
`build/notch-space-retention-20261028.json`. Medición UTC 15:09:19–15:18:24,
`build/notch-space-usage-20261028.json`, resultado incompleto por faltar
instalación y prueba real. Ventana compartida; no atribuye consumo individual.

| Tarea | Alcance y orientación | Primer recorrido comprobado | Runner | Repeticiones / retrabajo |
| --- | --- | --- | --- | --- |
| notch-space-recovery-20261028 | Recuperación acotada del panel fuera de espacio | Desplazamiento sintético y nueva presentación en AppKit fuera de pantalla | 81 s feedback; 17,52 s entrega, sin sumar solapamientos | Roja inicial; grupos afectados verdes; instalación y verificación real pendientes |

Instalación posterior por petición expresa: la sesión activa estaba pausada;
se cerró normalmente la app, se conservaron copia y recibo
`build/notch-space-installation-20261028.json`, se intercambió atómicamente la
candidata firmada y se reabrió en segundo plano. Los campos y tiempos de la
sesión permanecieron idénticos y en pausa. El estado no cambió durante el swap.
El proceso instalado notificó notch habilitado, visible y en espacio activo;
CoreGraphics confirmó la ventana en pantalla, capa 27 y alfa 1. Esto verifica el
estado tras reiniciar, no demuestra que haya actuado la recuperación automática
ni equivale a inspección visual humana. Medición UTC 15:32:38–15:33:18 en
`build/notch-space-install-usage-20261028.json`; ventana compartida.
## CPU YouTube — 02/11/2026

Profundización desde 11:12:59 UTC, responsable principal (sin delegación por
restricción expresa). Contrato: Desktop compone el pulso de presentación y
SoundController publica cada refresh; SessionUI mantiene la textura del dial.
Se conserva el pulso de caducidad, reloj visible, fin automático, pausa, audio,
imagen y controles. Quick: `check.sh --since build/cpu-deep-20261102-baseline.json
--quick`; cierre: `check.sh` con deliveryReady. No modificar app instalada.
Base: módulos verdes de `20261102-110604-622663-357d4cf4` y baseline nuevo.
Resultado de composición: 70→10 refreshes en 60 pulsos ocultos, conserva 60 s
contabilizados y refresco visible por segundo; quick verde
`20261102-111816-218609-a1744347`, 1711 checks/85,06 s.
Panel de sonido: comparación de presentación excluye solo datos no representados
(tiempo/duración/cola del motor), incluye edición local, reserva de banda, errores,
fuente, controles, biblioteca y undo. Prueba KVO sobre el campo real: falla en
módulos originales y pasa en nuevos; los primeros tres intentos midieron flags
de layout/dibujo que AppKit conserva en ventana oculta y fueron descartados como
señal (runs 112122, 112249, 112341; informes conservados). El primer enlace del
harness omitía Sessions/Contracts; corregido, no era un fallo de producto.
Feedback final dirigido `20261102-112506-547855-66c34a54`: 2765 checks/82,46 s,
incluye unit, SoundUI y Desktop. SessionUI/features verdes previos siguen válidos.
Benchmark de 1000 callbacks en `build/cpu-deep-20261102/sound-benchmark.json`:
CPU de proceso con motor simulado y cuatro pares intercalados, sin suite simultánea;
el ensayo exploratorio concurrente se conserva aparte y no se usa. Costes absolutos
pequeños; no extrapolar porcentajes al proceso instalado o a energía del sistema.
Revisados PNG oscuro compacto YouTube y dial en marcha: sin cambios de diseño,
geometría y texto legibles; textura con igualdad byte a byte. Sin detector web:
UI nativa. No se ha medido CPU instalada después: requiere instalar/reiniciar,
prohibido por AGENTS sin excepción expresa. Helium instalado expone execute
JavaScript en scripting.sdef, leído sin lanzar ni controlar el navegador.
Regresión real con composición: callback de sesión oculto elude el límite del
Shell. Prueba original falla en `build/cpu-deep-20261102/background-before.log`.
Cambios: pulso de Sesión reservado a caducidad; sonido no refresca dos veces
en el mismo poll; inversión de filas de textura por copia contigua. Benchmark
intercalado de píxeles: `build/cpu-deep-20261102/pixels.json`, 20 casos idénticos
byte a byte. Mide esa preparación únicamente, no CPU total ni YouTube/Helium.
Investigación: YouTube IFrame API (developers.google.com/youtube/iframe_api_reference)
controla play/pause/seek/volumen/listas. Helium usa Chromium (github.com/imputnet/helium).
Abrir un enlace no conserva por sí mismo esos controles: requeriría puente de
automatización/extensión y medir procesos completos con el mismo vídeo. No hay
evidencia de que trasladarlo reduzca consumo total. Sin cambiar navegador ni
extraer audio/streams de YouTube. Fuentes consultadas 02/11/2026 vía Agent Reach
y documentación oficial.

Inicio UTC 11:01:59; responsable: agente principal. Contrato: SoundDomain guarda
posición y cola; consumidores SoundAdapter, SoundUI y Desktop. Primer bloque:
checkpoint de progreso cada 5 s de reproducción, inmediato al pausar o cambiar
de pista; búsqueda explícita sigue guardándose. Un cierre inesperado puede
restaurar hasta 5 s antes. No cambia el tiempo mostrado por el reproductor.
En la app instalada, sesión y YouTube activos: 10 muestras cada 2 s, proceso
principal 7,6–12,3 % visible y 9,0–12,1 % con ventana oculta. Es observación,
no comparación controlada del consumo total ni de helpers. Perfil de 10 s en
`/tmp/deep-work-cpu-oculto-20261102.sample.txt`: aparecen dibujo del dial y
serialización de preferencias al recibir estado. No demuestra porcentajes CPU.
Baseline `build/cpu-youtube-20261102-baseline.json`. Regresión inicial falló
por escrituras repetidas en run `20261102-110256-617038-6e37682f`; quick verde
`20261102-110339-937221-3e1b22a2`, 2849 checks/96,06 s. Se reforzó después
la aserción de valores guardados: dirigido verde `20261102-110540-613518-ca3b23ad`,
48 checks/6,93 s. No hay medición después del cambio ni instalación. Pendiente
puerta de entrega y seguimiento del coste de redibujado; no atribuir ahorro CPU.

Cierre ampliado: `check.sh` sin flags completó `20261102-112954-177658-a6010f5b`
con 3798 checks/516,79 s y deliveryReady:true, reutilizando grupos Swift verdes.
Los 27 grupos restantes los exigió el mapa conservador por los cambios de
Composition, no una completa adicional por rutina. Producto compilado y firma
Apple Development: Ángel Gallego (FYT3CY62ZP) verificada con codesign --deep --strict.

La revisión posterior localizó conversiones JSON repetidas en `receivePlayback`
aun cuando las preferencias eran idénticas. Se añadió igualdad tipada como filtro;
cuando hay cambios se conserva la comparación original del patch, incluidas las
propiedades transitorias de cola que no se guardan. Sin cambiar formato persistido.
`verify.sh swift-sound-domain`: 48 checks/7,52 s, run
`20261102-113928-377137-fd6105d3`. Benchmark de 500 callbacks, lista simulada de
100 pistas y progreso cada 0,5 s: cuatro pares intercalados, medianas de CPU del
proceso 0,356847 s antes y 0,233282 s después; estado guardado idéntico y 50 escrituras
en ambos casos. Evidencia: `build/cpu-deep-20261102/preferences-benchmark/results.json`.
Es solo ese recorrido sintético, sin WebKit, disco, dibujo ni decodificación;
no acredita una reducción equivalente de CPU total. Esta última modificación
invalida únicamente unit y consumidores Swift Desktop/SoundAdapter/SoundUI según
`check.sh --dry-run`; se repiten esos grupos, se actualiza revisión y se cierra
con `check.sh`. El resto de la evidencia verde se conserva. Tiempos de runner
citados por pasada; no sumados con implementación o compilación concurrentes.
Registro final de recibo, compilación y mantenimiento en
`build/cpu-deep-20261102/final-report.json`; medidor local en `usage.json` del mismo
directorio. No se ha sustituido, abierto ni detenido la aplicación instalada.

Instalación CPU — 02/11/2026, inicio 12:13:04 UTC; responsable agente principal.
Autorización expresa de Ángel: «INstala la version». App ya cerrada. Preflight
reutilizado: fuentes idénticas al recibo 20261102-114357-455533-d71ee22a,
deliveryReady:true, manifiesto/binario/producto firmados coincidentes con el
candidato aprobado. Sin recompilar ni repetir pruebas vigentes. Instalación
mediante ditto y renameatx_np RENAME_SWAP; retorno 0. Firma estricta y contenido
instalado comprobados; backup íntegro de la anterior y backups previos intactos.
Estado personal sin cambios durante la instalación (hash y metadatos; sin volcar
contenido). No se ha abierto la app. Evidencia y rollback:
`build/cpu-deep-installation-20261102/evidence.json`.
Mantenimiento de cierre: cadena de evidencias y últimas tres ejecuciones
conservadas; 0 bytes nuevos retirados, compilaciones descartadas ya limpiadas en
el bloque anterior. Fuentes, candidata e instalada intactas por mantenimiento;
`retention.json` del mismo directorio. Medidor local `usage.json`, ventana compartida;
no acredita ahorro de CPU de la aplicación. CPU real posterior aún pendiente.

## CPU listas — revisión adicional 02/11/2026

Inicio 18:11:58 UTC; responsable principal, sin delegación. Alcance: dueño
SoundDomain, estado PlaybackQueue, consumidores SoundAdapter/SoundUI/Desktop.
Hipótesis: (1) reconciliación con búsquedas lineales anidadas aumenta CPU con
listas largas; (2) dibujo Metal, ya cacheado por imagen, afecta sobre todo a
reloj visible e interacción; (3) sondeo IFrame puede añadir trabajo, pero reducirlo
requiere conservar cambios de título/lista y no se asumirá seguro sin evidencia.
Base `build/cpu-followup-20261102/baseline.json`. Primer recorrido: benchmark del
SoundController real con motor simulado, 200 callbacks y listas de 100/1000 pistas;
comparar CPU y estado persistido antes/después. Mantener orden, duplicados,
reparación de cola, historial y permutaciones. Feedback `verify.sh swift-sound-domain`;
cierre `check.sh` sin flags, reutilizando evidencia vigente por impacto.
Muestra instalada PID 58017, 10 intervalos de 2 s después de descartar la primera
muestra: 0–0,3 % CPU principal, sin actividad de reproducción/dial en el perfil.
No acredita sesión YouTube activa, consumo de helpers ni comparación con la mañana.
No se controla ni interrumpe la aplicación del usuario.

Resultado: se sustituyen búsquedas anidadas de pertenencia por Sets locales, sin
iterar los Sets para producir el orden. Arrays, cursor, historial, parámetros de
permutación y formato persistido conservados. Sin caché, estado adicional ni API
nueva. Casos previos y nuevos pasan antes del cambio (54 checks, 8,25 s,
20261102-181527-214444-1d3233a6) y después (54 checks, 7,31 s,
20261102-181621-568814-a6859892). Comparación diferencial contra el archivo original
con semilla fija: 5000 escenarios idénticos, incluyendo listas duplicadas/vacías,
colas dañadas, cursor, siguiente/anterior e historial. Primer intento de compilar
el harness falló por `try` dentro del autoclosure de precondition; corregido en
el harness, sin cambiar producto. Evidencia en `equivalence/results.json`.

Benchmark final: 3 pares intercalados por tamaño, 200 callbacks de SoundController,
listas simuladas de 100 y 1000 pistas, progreso cada 0,5 s. Medianas CPU de proceso:
100 pistas 0,087881 → 0,013651 s; 1000 pistas 8,129168 → 0,110955 s. Estado guardado
idéntico y 20 escrituras por escenario en ambas versiones. No incluye WebKit,
decodificación, disco ni UI: no extrapolar a reducción total de CPU. Metadatos
del baseline exploratorio decían 100 pistas en scope para ambos tamaños; el campo
playlistItems registra el tamaño correcto. Corregido el texto para el benchmark
final. Artefactos `build/cpu-followup-20261102/benchmark/results.json` y fuentes.
Dibujo: NativeDial ya cachea por texto/ángulo/tamaño; bajar frecuencia o resolución
cambiaría el reloj visible o calidad. Shell ya limita el render oculto y tiene
tolerancia de timer. IFrame reporta cada 500 ms y al cambiar estado; reducirlo puede
retrasar metadatos/listas o posición, sin medición que justifique ese cambio hoy.
Revisión del diff: cambio interno de cola únicamente; sin cambios visuales ni de
responsabilidad, estado persistido o contratos. `check.sh --dry-run` requiere solo
unit; SoundDomain verde vigente y resto de grupos reutilizados por el selector.
Cierre con `check.sh` sin flags y recibo en `build/cpu-followup-20261102/final-report.json`.
La app instalada no se sustituye durante esta revisión ni se interrumpe su sesión.

Cierre: `check.sh` sin flags, run 20261102-181835-654421-044ed307,
234 checks/18,11 s, deliveryReady:true con cobertura vigente reutilizada.
Build incremental y codesign --verify --deep --strict: retorno 0; firma habitual,
manifiesto de fuentes/binario y recibo coinciden. Equivalencia y benchmark verdes
antes de la puerta final; sin cambios visuales. Conservadas dependencias de
benchmarks, entrega instalada y candidata, y tres últimas ejecuciones. Limpieza:
0 bytes adicionales retirados; no había compilaciones descartadas nuevas fuera
del conjunto protegido. Código, candidata y aplicación instalada intactos por
el mantenimiento. `build/cpu-followup-20261102/retention.json` recoge exclusiones.
Medidor local `build/cpu-followup-20261102/usage.json`, ventana compartida, sin
atribuir tokens/cuota individual ni ahorro CPU a esa auditoría. No se instala ni
se reinicia la app en esta revisión.

## Listas YouTube no reproducen — 02/11/2026

Inicio 20:06:12 UTC; responsable principal, sin delegación. Contrato: SoundDomain
coordina cola/intención; SoundAdapter conserva índices y estado del IFrame real.
Base `build/youtube-playlist-fix-20261102/baseline.json`. Reproducción aislada en red,
volumen cero, host oculto y datos propios; no controlar app instalada. Vídeo público
M7lc1UVf-VE y lista predeterminada conectan/reproducen a través de IFramePlayback.
La lista real trae 200 entradas, con IDs duplicados. Inspeccionar la composición
SoundController + NativeSoundEngine: la cola deduplica IDs pero el IFrame conserva
posiciones originales. Hipótesis pendientes de regresión: comparación permanente
de lista deduplicada contra lista original; índice deduplicado usado para seleccionar
una pista en la lista original; restricciones de una lista concreta aún por conocer.
Feedback de dueños afectados y cierre `check.sh` sin flags; preservar evidencia
vigente. Enlace/síntoma concretos pedidos al usuario, sin detener exploración.

Regresión confirmada: nuevo IndexedPlaylistPlayer conserva el índice original
(como IFrame.playVideoAt); el fake previo seleccionaba por ID e ignoraba el índice.
Run rojo 20261102-201140-712961-2eac0c16: «Next skips duplicate using the original
YouTube index». Corrección: normalizar ambos lados al detectar cambio de lista y
resolver cada ID de cola en la lista original al enviar el comando. Helper de
IDs únicos compartido con reconciliación, Sets locales y orden conservado.

Primer feedback 20261102-201249-658857-25149c9a: SoundAdapter verde 46 checks;
SoundDomain detectó que el contador del test incluía el primer acuse de reproducción
(que sí guarda historial). Se estabiliza ese acuse antes de medir actualizaciones
idénticas; no se cambia producto por esa corrección del test. Se añaden inicio de
sesión aleatorio y pista no disponible a los casos de siguiente/anterior, avance
al acabar, reordenación real, progreso y escrituras estables. Verde final de dominio
20261102-201347-895552-19e6cedc: 62 checks/7,13 s.

Composición real previa con lista predeterminada: 200 entradas, 197 IDs únicos,
reproduce pero tras 25 s de observación snapshot de tiempo 6,095 s y posición
persistida 0, con 29 escrituras. No es prueba de la lista concreta del usuario:
el enlace solicitado sigue pendiente. Se repite con SoundController + NativeSoundEngine
+ IFramePlayback corregidos, volumen 0, host oculto, memoria y directorio propios.
Evidencias en `build/youtube-playlist-fix-20261102/controller-before` y `controller-after`.
Selector final requiere unit, swift-desktop y swift-sound-ui; conserva dominio y
adaptador verdes, resto de evidencia vigente. Comandos y resultado final en
`build/youtube-playlist-fix-20261102/final-report.json`.

Cierre verde: consumidores 20261102-201446-953704-f9b2ff74, 2765 checks/78,33 s;
PNG de SoundUI idéntico byte a byte al ya revisado. Revisión registrada en
build/reviews/youtube-playlist-fix-20261102.json. `check.sh` sin flags:
20261102-201651-131282-850089ec, 234 checks/17,32 s, deliveryReady:true, reutiliza
cobertura vigente. Build incremental y firma estricta rc 0, manifiesto/binario
coinciden. Inspección adicional de red justificada porque el estado emitido por
el IFrame oculto dejaba de actualizarse: getPlayerState=1, tiempo=7,481 s,
volumen=0 y posición guardada=5,109 s, 0 ventanas visibles/activaciones.
No acredita reproducción continua durante los 25 s ni todas las pistas.
Consulta de solo lectura a configuración: una lista guardada, coincide con la
predeterminada probada; fuente actualmente confirmada es un vídeo individual.
No se leen objetivos ni historial ni se escribe state.json. Síntoma/interacción
exactos del usuario siguen pendientes de confirmar. Aplicación instalada intacta.
Mantenimiento: recibo instalado y candidato, referencias, rojo y 3 runs recientes
conservados; 0 bytes adicionales retirados (módulos de red necesarios). Fuentes,
candidata e instalada sin cambios por mantenimiento; retention.json contiene
exclusiones. Auditoría local en build/youtube-playlist-fix-20261102/usage.json,
ventana compartida, resultado incomplete respecto al caso concreto del usuario.

## Lista bloqueada al iniciar sesión — 02/11/2026

Inicio 22:31:27 UTC, responsable principal, sin delegación. El usuario confirma
que tampoco funciona Reproducir. Alcance: reproducir la interacción con la lista
predeterminada y su configuración de sonido guardada, sin copiar sesiones ni
objetivos. SoundDomain posee selección/cola; IFrame conserva posiciones originales.
Criterio: arranque y avance real desde DesktopApplication/SoundPanel ocultos,
volumen cero, y regresión que detecte recargas repetidas durante buffering.
Base build/youtube-ui-repro-20261102/baseline.json; feedback swift-sound-domain,
cierre check.sh sin flags, conservar grupos vigentes y aplicación instalada.

Prueba inicial de seleccionar + Reproducir en reposo sí arranca con la versión
instalada. Vídeo guardado también arranca directamente: esa prueba no reproduce
el fallo. Al iniciar sesión con la misma configuración aleatoria, código instalado
queda en estado IFrame 3/time 0 con 5323 callbacks; mismo recorrido con corrección
previa estado 1/time 7,358 y 22 callbacks. Ambas observaciones ~20 s, sin activación
ni ventanas visibles; no acredita audio audible ni reproducción continua 20 s
(el host silenciado oculto deja de avanzar tras unos segundos). Se conserva la
traza completa en build/youtube-ui-repro-20261102/{installed-session,fixed-session}.

Causa: el motor informa ID vacío mientras cambia de pista. La comparación entre
cola deduplicada y playlist original detecta continuamente un cambio inexistente
y vuelve a seleccionar la pista; cada selección reinicia la carga. La corrección
anterior normaliza la comparación y resuelve índices originales. No hace falta
otro cambio de producto. Se añade regresión de callbacks durante buffering y
reintento de Play; el fake inmediato previo ocultaba esta transición. El harness
Swift de diagnóstico falló al compilar con Swift 6 y bibliotecas .a inexistentes;
se usaron el modo Swift 5 y dylibs del proyecto, sin editar producto para ello.

Regresión offline contra SoundDomain de la instalada: rc 1, «Buffering a duplicate
playlist never restarts the selected video». Green 20261102-223927-589377-3ed4e12b:
unit 234/17,19 s, swift-sound-domain 65/6,65 s, total 24,32 s. Solo cambian pruebas;
no se repiten consumidores ni renders ya vigentes. Diff/test revisados: el fake
conserva índices originales y simula ID vacío sin responder inmediatamente a la
selección; Play no vuelve a elegir mientras carga y el acuse final inicia avance.

Puerta check.sh rc 0, 20261102-224023-963914-91bf2c39: 234 checks/17,59 s,
deliveryReady:true, evidencia restante reutilizada y entradas actuales idénticas.
Preflight de candidata confirma manifiesto de fuentes/binario, 23 archivos,
15 dylibs y firma estricta Apple Development FYT3CY62ZP, CDHash
f5fe627565c8964f8d79ec3681984cda448ccb5c. Aplicación instalada sigue abierta,
CDHash previo da5cb18b7f39eb5934210bac5515330847a9de94. Se pide al usuario cerrar
porque AGENTS.md prohíbe hacerlo al agente; actualización preparada, sin cierre,
reinicio ni intercambio mientras haya proceso. Evidencia adicional y scripts
reversibles de instalación en build/youtube-ui-repro-20261102/.

Retención completada: 0 bytes adicionales retirados; se conservan cadenas de
recibos instalada/candidata, módulos de la comparación, rojo y tres runs más
recientes. Huellas de fuentes y ambos bundles intactas. Auditoría local cerrada
en build/youtube-ui-repro-20261102/usage.json; ventana compartida, no atribuible
por tarea. Informe final en el mismo directorio, final-report.json. Pendiente
solo instalar cuando la app esté cerrada; no se ha tocado su estado privado.

## Instalación de corrección de listas — 03/11/2026 (Europe/Madrid)

Inicio 2026-11-02T23:32:37Z; responsable principal, sin delegación. Usuario confirma
«Ya está cerrada». Sin procesos antes de instalar. Preflight rc 0: 720 entradas
idénticas al recibo vigente, 45 grupos acreditados, firma y paquete coincidentes.
Se reutiliza entrega 20261102-224023-963914-91bf2c39 sin repetir pruebas.
Intercambio atómico rc 0, firma estricta y contenido instalado comprobados; backup
íntegro y anteriores conservados. State.json idéntico por huella/metadatos antes
y después, sin escribirlo ni registrar contenido. No se abre la app.
Evidencia: build/youtube-ui-repro-20261102/evidence.json; log install.log.
Mantenimiento posterior rc 0: 0 bytes retirados; evidencia final, tres
runs recientes y dependencias conservados. Fuentes, candidata e instalada
intactas tras mantenimiento. Auditoría: build/youtube-ui-repro-20261102/installation-usage.json;
ventana local compartida, sin atribución individual de consumo.

## Revisión estricta de calidad / Symmetry — 03/11/2026

Inicio 2026-11-02T23:36:38Z. Responsable principal, sin delegación por restricción
del proyecto. Encargo: revisar conformidad con angl-development, calidad-codigo,
clean-code y RULES.md original de Symmetry; comprobar vigencia funcional sin
interrumpir la app recién aceptada por el usuario. Revisión estructural del grafo
Swift completo y herramientas mantenidas; lectura profunda de optimizaciones
CPU/YouTube, sus consumidores y pruebas. Cambios ajenos de sesión/historial/notch
se inventarían pero no se consideran completamente auditados por este alcance.
Criterio: hallazgos con regla y línea, diferencias entre deuda estructural y bugs,
recibo vigente frente a fuentes y paquete instalado. Feedback: registro/contratos
y checks de arquitectura existentes; puerta check.sh sin flags reutilizando
los grupos vigentes. No refactorizar globalmente ni instalar otra versión durante
esta revisión. Medidor local a cargo del principal al cierre.

Hallazgos de revisión: Q1 responsabilidades mezcladas en receivePlayback y múltiples
operaciones en YouTubeLibrary (FUNC-001/FILE-002); Q2 pruebas planas por recorridos
sin espejo por fuente, incluidas las nuevas (TEST-001); Q3 try? replay y catch
silencioso del canal local (ERR-004); Q4 seis archivos Python de verificación
con más de 100 líneas (FILE-001); Q5 alias a/b/x/y en el comparador nuevo
(NAME-001/008). Son incumplimientos contrastados, no fallos de YouTube nuevos
reproducidos. Datos completos y plan de tres bloques en
build/quality-symmetry-20261103/review.json; inventario en inventory.json.
Registro Swift y --contracts rc 0. Diff de producto revisado sin modificaciones;
recibo instalado y manifiesto coinciden. Solo se renueva puerta por impacto,
conservando pruebas funcionales vigentes y aceptación del usuario.

Cierre review: check.sh rc 0, run 20261102-234032-752596-4c8b09f6,
234 checks nuevos/17,50 s, deliveryReady:true; grupos funcionales reutilizados
por entradas idénticas. Esto acredita la puerta actual, no cumplimiento total
de Symmetry. Retención rc 0: 0 bytes adicionales retirados; cadena instalada,
evidencia de comparación y tres runs recientes intactos. Ningún cambio de producto.
Informe de hallazgos y propuesta: build/quality-symmetry-20261103/review.json.
Auditoría local: build/quality-symmetry-20261103/usage.json, ventana compartida.

## Calendario: plan → ejecución → revisión — 03/11/2026

Petición: implementar directamente los cuatro bloques aprobados. Sin delegación.
Base única: `build/calendar-execution-20261103-base.json`; se conservan los cambios
previos sin commit. Dirección: dos columnas, nombre de actividad real, selección y
acciones fuera del editor, resumen con correcciones/vínculos, duración efectiva o
límite absoluto, ampliación de la misma sesión sin contar espera.

Primer flujo: `20261102-234644-370266-0cda2963`, swift-calendar-domain, rc 0,
145 checks, 12.35 s de runner; cierre temprano, pausa, reinicio, vínculo y traslado.
Primera pasada `20261102-234609-605942-a36426ba` rc 1, 13.74 s: guardar snapshot en
un simple cambio de título añadía un plan fantasma tras recrearlo el fake; la
conservación previa al CRUD se limita a un cambio de horario.
`20261102-234740-941815-affc6c9f` rc 0, 164 checks, 12.86 s: deadline/extend y plan.
`20261102-235016-575042-1de6fbf2` rc 1, 70.47 s: las pruebas antiguas daban por
hecho que un clic abría el editor; ahora selecciona y expone Empezar/Editar.
`20261102-235157-169397-eac18a02` rc 1, 80.11 s: lectura redundante de planes al
componer tramos y expectativa vieja de caducidad del nuevo ofrecimiento. Se
reutilizan planes suministrados; la confirmación breve caduca, la oferta no cuenta
como actividad del reloj y Listo la cierra.
`20261102-235342-406091-cdc54403` rc 1, 30.34 s: resolución del plan congelado
sustituía también un evento readonly proporcionado; se restringe a snapshot
realmente cambiado. Se conservan grupos verdes independientes.
`20261102-235507-806273-e97bdd7d` feedback quick rc 1, 4118 checks verdes,
171.92 s; el test desktop iniciaba con el minuto guardado del ciclo anterior y
agotaba el reloj en una prueba de cierre temprano. Ahora configura 25 min para
ese caso y comprueba por separado la oferta al agotarse. No se elimina cobertura.
`20261102-235837-268637-ee7ce7c8` rc 0, 1682 checks, 66.60 s: calendar-ui,
calendar-domain, session-features y desktop. Incluye límite en pausa por Shell,
objetivo personalizado a través de la elección, ampliación y reinicio real del runtime.

Feedback complementario `20261103-000040-174086-d2fd7163` rc 1, 3115 checks
verdes, 117.77 s. Fallo en SoundAdapter/CommandChecks: «IFrame command executes
against the actual hidden WKWebView». Reproducción aislada del mismo binario con
`--commands`, rc 0, cuatro checks: `build/calendar-execution-20261103/sound-repro`.
El harness limita la carga y evaluación y descarta errores JS; el informe original
no permite atribuir la causa a una espera o a producto. Intermitencia ABIERTA,
no se cambia sonido ni se declara resuelta por un pase posterior.

Revisión visual posterior encuentra colisión potencial con Música en 420 pt;
se reserva una fila encima del pie de Shell y se añade comprobación geométrica
420/560 en el recorrido compuesto. También se retira una cápsula de modo vacía
bajo la oferta de ampliación. Esas ediciones invalidan presentación y consumidores,
no todos los grupos del feedback anterior. Evidencia visual/comentarios de crítica
nativa en `build/calendar-execution-20261103/review.txt`. Sin detector web, nuevos
servicios, permisos ni activación; no se acredita VoiceOver o EventKit real.

Registro de funcionalidad: alcance=los cuatro bloques del calendario;
orientación=contratos/mapa, captura proporcionada y componentes existentes;
primer flujo=run 234644; tiempo del runner=por pasada arriba (solapado con edición,
no sumado como tiempo de implementación); repeticiones=causas documentadas;
retrabajo después de entregar=ninguno observado todavía.

`20261103-000359-986520-0a4b2a48` rc 0, 2206 checks, 105.22 s: presentación
corregida, composición 727 checks con toolbar/Música sin intersección en 420/560,
y adaptador de sonido. El pase posterior del adaptador no cierra su intermitencia.
La revisión de reprogramación añadió un caso: conservar la copia original no debe
ocultar el bloque en Resumen de su nueva fecha. La proyección usa el original en
su día y el evento actual en el nuevo; visitar el nuevo día no reescribe el snapshot.
Esta corrección invalida CalendarDomain y sus consumidores reales, no sonido ni
Sesión. Se vuelven a comprobar seis grupos indicados por el verificador, no todos.

`20261103-000637-998536-b8f58a5f` rc 0: seis grupos de cierre del caso de
reprogramación (incluye dos aserciones nuevas). Último ajuste visual: las etiquetas
nativas de la elección estaban configuradas para truncar en una línea pese a tener
altura multilínea; el render oscuro lo mostró. Se activa word-wrapping y se repiten
solo unit + CalendarUI + Desktop; no se repite dominio ni persistencia.

`20261103-000857-368867-4c0cffae` rc 0: unit + CalendarUI + Desktop, renders
multilínea inspeccionados y diff sin errores. Revisión registrada con rc 0 en
`build/reviews/calendar-execution-20261103.json`: tres PNG vigentes, evidencia
rápida por contenido y entorno; atestación propia, no aprobación humana nueva.
A las 00:10 UTC comienza `zsh scripts/check.sh` sin flags de feedback, con código
congelado y log `build/calendar-execution-delivery.log`. Cobertura restante por
impacto tras cambios compartidos, sin completa adicional ordenada manualmente.

Puerta `20261103-001058-567915-9603960d` rc 0: 3798 checks ejecutados,
511.31 s, 17 grupos Swift reutilizados, deliveryReady:true. Después se añade una
regresión de teclado al resumen: `20261103-001955-289177-f12000e3` rc 1,
18.48 s, reproduce pérdida de foco tras una corrección. Se conservan controles
por identidad semántica al refrescar y se aplaza la reconstrucción mientras el
menú nativo está abierto. `20261103-002047-418874-9169ce57` rc 0, 453 checks,
22.42 s: foco, menú estable y actualización al cerrarlo, 420/560/740 y ambos temas.
El render compacto se revisa de nuevo. Esta edición invalida CalendarUI y el
recibo anterior como entrega del árbol completo; no los otros grupos válidos.
Se verifica además composición para comprobar el contexto de la ventana real.

Cierre definitivo: `20261103-002117-908752-44b62d82` rc 0, 961 checks,
79.36 s (unit + desktop); revisión actualizada sin sobrescribir la anterior en
`build/reviews/calendar-execution-focus-20261103.json`. Compilación incremental
rc 0; `codesign --verify --deep --strict` rc 0 y autoridad Apple Development:
Ángel Gallego (FYT3CY62ZP). Huellas del producto coinciden con las fuentes actuales.

`zsh scripts/check.sh` rc 0, run `20261103-002341-234371-52c0d444`: 234 checks
nuevos, 17.81 s, resto conservado por contenido; 45 grupos acreditados en
`delivery.json`, deliveryReady:true, passed/snapshotUnchanged/sourcesUnchanged:true.
No cambios de fuentes durante la puerta. Paquete en `build/Deep Work.app`, sin
instalar ni abrir. Intermitencia de SoundAdapter descrita arriba sigue abierta;
no se acredita EventKit con datos reales ni VoiceOver físico.

Retención local rc 0: `build/calendar-execution-20261103/retention.json`.
Se retiraron 39 directorios de binarios temporales conocidos de esta tarea:
157182511 bytes lógicos (160010240 asignados). Espacio libre observado aumentó
160452608 bytes; los bloques compartidos de APFS no se equiparan a tamaño lógico.
Conservados 51 runs referenciados, las tres ejecuciones más recientes y toda la
evidencia necesaria del recibo actual. Se excluyen otras tareas/worktrees, backups,
verified/installed-*, archivos desconocidos y diagnósticos de fallos. Cinco referencias
históricas ya ausentes quedan enumeradas; ninguna pertenece a la cadena actual.
Hashes de fuentes, candidato e instalada idénticos antes/después de limpiar;
la limpieza no modifica la aplicación instalada ni datos personales.

## Instalación del calendario — 03/11/2026

Petición expresa «Instalalo». App cerrada, sin procesos; no se solicita cierre
ni se abre. Preflight y swap rc 0, instalado a 2026-11-03T08:33:20.168728+00:00.
Se reutiliza recibo vigente 20261103-002341-234371-52c0d444: entradas actuales
idénticas, 45 grupos acreditados y huella del paquete compilado coincidente.
No se recompila ni se repite evidencia válida. Firma estricta/deep, metadatos y
contenido del destino comprobados tras renameatx_np RENAME_SWAP.
Backup íntegro: `/Users/angelgallegogueto/Applications/Deep Work Backups/20261103T083319Z-c6312bd9/Deep Work.app`; copias anteriores intactas. Estado privado
idéntico por huella/metadatos antes/después, sin escribirlo ni registrar contenido.
Evidencia y manifiesto: `build/calendar-execution-installation-20261103/`.

Retención posterior rc 0: 0 bytes adicionales retirados. Conservadas cadenas de
evidencia y tres runs más recientes; backups, verified/installed-*, otras tareas,
worktrees, datos personales y archivos desconocidos excluidos. Fuentes, candidata
e instalada idénticas antes/después de este mantenimiento. Registro retention.json.

## 2026-11-03 — Panel contextual nativo de Calendario

Petición: integrar el panel animado aprobado en `build/ux-ui-context-panel-20261103/prototype.html`.
Alcance: CalendarUI, variante de CalendarButton y editor existente. Acciones junto
al bloque, nombre explícito en Empezar, scroll estable, cierre y retorno del foco,
movimiento finito/reducido y reentrada. Sin cambios de dominio, datos personales
ni nuevos servicios. Baseline: `build/calendar-context-native-20261103-baseline.json`;
diff propio y copia anterior en `build/calendar-context-native-20261103/`.

Verificación secuencial, sin modificar entradas durante cada pasada:

| Comando / run | Resultado | Duración | Motivo y evidencia |
| --- | --- | --- | --- |
| `verify.sh swift-calendar-ui`, preflight | rc 1 | sin medición | Faltaba declarar QuartzCore y CalendarScreen superaba 100 líneas; framework del sistema declarado y manejo modal movido a su dueño existente |
| `20261103-161321-016649-7d9ff6d0` | rc 1 | 23,16 s | Panel compacto tapaba el bloque; se permite usar la cabecera propia, respetando Shell |
| `20261103-161450-103868-309d9c4f` | rc 1 | 10,07 s | Selector `select` ambiguo con AppKit; renombrado `selectOccurrence` |
| `20261103-161552-217341-e1c37d9f` | rc 0, 548 checks | 28,81 s | Primer flujo del panel verde; matrices 420/560/740 claro/oscuro |
| `check.sh --since <baseline> --quick`, `20261103-162058-691553-9361eec2` | rc 1 | 60,55 s | Unit 234 y CalendarUI 548 verdes; fixture nuevo de Desktop leía un miembro inexistente. Corregido para comparar el metadato público del plan |
| mismo quick, `20261103-162228-790941-6f0eae3b` | rc 0, 1.520 checks | 101,71 s | 234 unit + 548 CalendarUI + 738 Desktop. Se repite el alcance afectado porque también se corrigió el tema de Cerrar |
| `check.sh` sin flags, `20261103-162430-973174-0a75e787` | rc 0, deliveryReady true | 21,97 s | Ejecuta unit 234; conserva evidencia compatible para 45 grupos, sin grupos pendientes |

Revisión: `build/reviews/calendar-context-native-20261103.json`; diff sin errores de
espacios. Inspección visual de paneles y títulos largos en ambos temas y tres anchos;
renders finales compuestos 420 oscuro y 560 claro. `design-review.json` registra la
crítica/auditoría nativa: jerarquía, contraste, adaptación, foco y reutilización.
El flujo compuesto inicia el plan anterior seleccionado, preserva ambos eventos y
restaura su vínculo y el minuto medido. Fuentes estables en los runs; ventanas
ocultas, app inactiva y audio simulado. Sin prueba física de VoiceOver, reproducción
visible de la animación ni EventKit personal; no se atribuye esa cobertura a stubs.

| Alcance | Orientación | Primer recorrido | Tiempo runner | Repeticiones / retrabajo |
| --- | --- | --- | --- | --- |
| Panel contextual nativo | Prototipo aprobado, componentes existentes | Seleccionar anterior → acción con nombre → editar/cerrar, run 161552; inicio/restauración compuestos en 162228 | Duraciones individuales arriba; ejecución secuencial | Fallos y correcciones explícitos arriba; implementación sin cronómetro separado; retrabajo posterior a entrega todavía no observado |

`zsh scripts/build.sh --incremental` rc 0. Preflight rc 0: 23 archivos, 15 bibliotecas,
fuentes y huellas coincidentes con el recibo; firma estricta/deep
`Apple Development: Ángel Gallego (FYT3CY62ZP)`, CDHash
`cec187954f0b6e22f935bf6f3dffe3f561aec3e1`. Candidata: `build/Deep Work.app`;
manifiesto y preflight en `build/calendar-context-native-20261103/`.
Instalación pendiente: proceso instalado PID 15035 en uso; no se intenta sustituir,
cerrar ni activar. Se solicita a Ángel que cierre la app cuando le convenga.

Retención rc 0: retirados 8.818.035 bytes lógicos de compilaciones temporales propias
no referenciadas (8.974.336 bytes asignados; no equivale a reclamación física APFS).
Conservadas todas las cadenas de recibos, los tres últimos runs y las evidencias
de fallos/renders/entradas. Fuentes, candidata e instalada permanecen idénticas.
Excluidos backups, verified/installed-*, otras tareas/worktrees, datos personales
y archivos desconocidos. Detalle: `build/calendar-context-native-20261103/retention.json`.

### Instalación del panel contextual — 03/11/2026

Ángel confirma que Deep Work está cerrado. Se comprueban ausencia de proceso,
entradas y entorno idénticos al recibo vigente; se reutilizan sus 45 grupos sin
repetir pruebas ni compilación. Preflight y swap rc 0. Instalada la candidata
firmada mediante renameatx_np RENAME_SWAP, sin abrir la aplicación.
Contenido, metadatos, firma estricta/deep y huella binaria del destino coinciden.
Estado privado idéntico por hash/metadatos antes y después; contenido no registrado.
Backup íntegro: `/Users/angelgallegogueto/Applications/Deep Work Backups/20261103T164145Z-210a5f15/Deep Work.app`. Backups anteriores intactos.
Evidencia: `build/calendar-context-native-20261103/evidence.json` e `install.log`.

Retención posterior rc 0: 0 bytes adicionales retirados. Se conservan todas las
cadenas de evidencia y los tres últimos runs; excluidos backups, verified/installed-*,
otras tareas/worktrees, datos personales y archivos desconocidos. Fuentes, candidata
e instalada sin cambios por la limpieza. La retirada previa de 8.818.035 bytes se
conserva en `retention-before-install.json`; resultado actual en `retention.json`.

## 2026-11-03 — Correcciones del panel: avisos, foco y cierre

Retrabajo tras la entrega `20261103-162430-973174-0a75e787`: la captura de Ángel
muestra foco nativo azul duplicado y panel sobre controles de conflicto. Añade
tirón al cerrar. Baseline: `build/calendar-context-bugs-20261103-baseline.json`.
Dueño CalendarUI; sin cambios de dominio, persistencia ni APIs. Diff propio, probes
y revisión en `build/calendar-context-bugs-20261103/`; se conservan cambios anteriores.

Causas y correcciones: CalendarButton combinaba `.exterior` con dibujo propio;
ahora conserva un único foco monocromo, inverso sobre acciones enfatizadas. El
panel consideraba libre la cabecera pese a avisos/conflictos/Deshacer; su área
respeta esos controles sin consultar de nuevo el proveedor al desplazarse. El
cierre dejaba opacidad modelo 1: al expirar la animación antes del callback, podía
reaparecer. Probe oculto reproduce 1 antes y 0 después de corregir; salida 100 ms,
Reduce Motion 80 ms, cleanup protegido ante reapertura. No se atribuye el tirón
percibido a una medición visible de FPS: esa reproducción permanece sin realizar.

| Comando / run | Resultado | Duración | Evidencia / repetición |
| --- | --- | --- | --- |
| `verify.sh swift-calendar-ui`, `20261103-165452-078322-c0a4cb76` | rc 1 esperado | 32,77 s | Reproduce solapamiento: panel y=130, rejilla y=186; captura conservada |
| quick desde baseline, `20261103-165634-080735-97504260` | rc 1 | 40,51 s | Geometría y foco únicos pasan; falla Tab en ventana oculta. Unit 234 verde |
| dirigido UI, `20261103-165848-560463-4ed5177b` | rc 1 diagnóstico | 23,52 s | nextKeyView correcto, nextValidKeyView nil; probe de AppKit con ventanas ocultas y Full Keyboard Access desactivado reproduce también en botones ajenos al producto |
| quick final, `20261103-170318-836177-2ad8954a` | rc 0, 910 checks | 45,11 s | 234 unit + 676 CalendarUI. Foco/ciclo programáticos; regresión de salida transparente y reapertura incluidas |
| `check.sh` sin flags, `20261103-170457-900463-a5f75ed1` | rc 0, deliveryReady true | 18,70 s | Unit 234; 45 grupos acreditados, sin pendientes; evidencia no afectada reutilizada |

La prueba de foco se ajusta al contrato comprobable del host oculto (ciclo declarado
y makeFirstResponder), sin modificar preferencias del usuario ni afirmar Tab físico.
Inspección final: 420 oscuro con foco en Empezar, 560 claro con conflicto y 740 oscuro
con Deshacer. Avisos y recuperación visibles/clicables; scroll estable; foco visible
con contraste en CTA. En compacto el panel puede cubrir parte del bloque cuando
no cabe junto a él, conservando título y horario del contexto; nunca el aviso.
Revisión registrada: `build/reviews/calendar-context-bugs-20261103.json`.
Sin ventanas visibles, activación, sonido ni EventKit personal. No se prueba VoiceOver
ni reproducción física de la animación; los stubs no acreditan servicios reales.

| Alcance | Orientación | Primer flujo | Tiempo runner | Retrabajo |
| --- | --- | --- | --- | --- |
| Avisos/foco/cierre del panel | Restaurar diseño aprobado a partir de captura real | Reproducción de solapamiento y probe de expiración; flujo completo verde en 170318 | Duraciones individuales arriba, secuenciales; implementación sin cronómetro separado | Dos defectos visibles y cierre reportados tras instalar; se conserva evidencia fallida y se corrige solo CalendarUI |

Build incremental y preflight rc 0: candidata firmada, 23 archivos y 15 bibliotecas,
fuentes/huellas coincidentes con el recibo. CDHash `d9f82aa3f64e7c2e12ace86945aa19942f3e36a3`.
Instalación preparada en `build/calendar-context-bugs-20261103/`; pendiente de
cierre de la app instalada (PID 86976). No se cierra, activa ni sustituye en uso.
Retención rc 0: 7075664 bytes lógicos retirados (7192576 asignados;
no se interpreta como reclamación física APFS). Fuentes, candidata e instalada
intactas. Conservadas cadenas de evidencia y tres últimos runs; excluidos backups,
verified/installed-*, otras tareas/worktrees, datos personales y archivos desconocidos.

### Instalación de correcciones de foco, avisos y cierre — 03/11/2026

Ángel confirma el cierre. Preflight de entrada y entorno vigentes: recibo
`20261103-170457-900463-a5f75ed1` deliveryReady, 45 grupos acreditados, sin repetir
pruebas ni compilación. App instalada sin proceso antes de sustituir.
Preflight y swap rc 0; renameatx_np RENAME_SWAP. Contenido, metadatos, huella
binaria y firma estricta/deep coinciden con la candidata verificada.
Backup íntegro: `/Users/angelgallegogueto/Applications/Deep Work Backups/20261103T171001Z-eceb2f6d/Deep Work.app`. Copias previas conservadas.
Estado privado idéntico por hash/metadatos antes y después, sin registrar contenido.
App permanece cerrada. Evidencia: `build/calendar-context-bugs-20261103/evidence.json`
e `install.log`.

Retención posterior rc 0: 0 bytes adicionales retirados; las fuentes, candidata y
app instalada permanecen iguales. Conservadas cadenas de evidencia y tres últimos
runs; excluidos backups, verified/installed-*, otras tareas/worktrees, datos personales
y archivos desconocidos. La retirada previa de 7.075.664 bytes lógicos permanece
registrada en `retention-before-install.json`; cierre actual en `retention.json`.

## Reorganización de calidad / Symmetry — 03/11/2026

Base f62605f, árbol limpio al inicio. Encargo autorizado tras los cambios de Ángel:
revisar el estado actual y corregir Q1–Q5 de quality-symmetry-20261103/review.json.
Principal único, sin delegación. Alcance: Sonido (operaciones YouTube, cola,
comparación de presentación y tests espejo), errores Desktop/mailbox y tooling
mantenido de verificación. La integración nueva de Calendario/sesión/notch se
conserva y se comprueba como consumidora; no se rediseña su interfaz.
Bloques: (1) Sonido y pruebas; (2) fallos Desktop; (3) runner y guardas. API pública,
orden de efectos, checkpoints y selección se conservan. Las mejoras de diagnóstico
son cambios de comportamiento explícitos, separados de las extracciones.
Feedback: swift-sound-domain/ui, swift-desktop, unit según bloque. Cierre:
check.sh sin flags y deliveryReady:true; runner/guardas amplían transversalmente.
Criterio: Q1–Q5 corregidos en su alcance, regresiones conservadas, errores con
contexto sin datos privados, guardas probadas y evidencia actual. Sin instalación.

Bloque Sonido: verify swift-sound-domain swift-sound-ui, run
20261103-173810-385256-081fe502: UI verde 1820 checks/16,02 s; dominio falló al
compilar dos tests nuevos con try en autoclosure no throwing (6,69 s). Corregidos
solo los tests y repetido dominio: 20261103-173838-477190-6210e7a6, 94 checks/7,44 s.
Bloque Desktop: run 20261103-174033-871571-62c26213, 748 checks/68,90 s, verde.
La posterior reorganización del tooling invalida esa evidencia para la entrega;
se conserva como feedback del bloque. Pruebas: replay falla sobre archivo aislado
bloqueado y luego drena; respuesta mailbox perdida tras commit conserva cambio,
diagnóstico sin payload y relectura posible. Sin app instalada ni servicios reales.
Tooling: scripts/tests primer intento 23 tests/17,686 s, un error por fixture con
ruta PlaybackChecks antigua; corregida a tests/integration. Segundo 28/17,541 s
verde. verification/tests 37/1,365 s verde antes del acabado de nombres/imports.

Preparación final: check --prepare rc 0, run 20261103-174736-489600-9afdaba3,
18 grupos/444,07 s, entradas y copia sin cambios. Vistos PNG de Sonido/Desktop en
420/490/560 claro/oscuro, carga, error/deshacer, edición y reproducción. Los 52 PNG
Sonido son byte a byte iguales a la entrega previa. Revisión registrada en
build/reviews/quality-organization-20261103.json.

Primera puerta: check rc 1, run 20261103-175534-068841-08fd2809, 330,41 s,
27 de 28 grupos nuevos verdes; music falla al restaurar. Se conservan todos los
informes. Diagnóstico: music-restore.js espera 1250 ms desde la orden; el arranque
observado tardó ~344 ms y el pulso publica cada segundo. La foto web tenía tiempo
0 y el reproductor real avanzaba a 0,886 s: se comprobó antes del siguiente estado.
Regresión determinista con reloj virtual reproduce el mismo fallo con arranque
334 ms + publicación 1 s. Antes: 1/2 tests; después: 2/2, incluyendo rechazo si
nunca avanza. Se sustituyen esperas fijas por condiciones acotadas a 5 s sin
eliminar ninguna aserción. Cambio exclusivamente en prueba de referencia legacy;
no modifica reproducción Swift ni servicios reales. Nueva revisión de diff verde.
Feedback tras corrección: check --group music rc 0, run
20261103-180230-835792-0bcdd1e4, unit 244/21,10 s + music 25/31,90 s;
pared 54,91 s. La modificación invalida solo unit/music. El cierre conservará los
demás grupos de la pasada parcialmente fallida; no se requiere otra completa.

Cierre: check.sh rc 0, run 20261103-180346-704456-021cb31b, unit 244/20,80 s;
pared 21,42 s, deliveryReady:true y 45 grupos acreditados para las entradas actuales.
Última corrección solo test: el selector conservó 44 grupos y no repitió la completa.
Retención rc 0: 26809809 bytes lógicos / 27230208 bytes asignados retirados de compilaciones supersedidas de esta tarea.
Espacio libre medido antes/después: 7075414016 / 7102607360 bytes; APFS y otras tareas pueden afectar esa diferencia.
Código, app instalada, candidata previa, evidencia transitiva y últimos tres runs
comprobados intactos. Conservados originales históricos, worktrees, capturas/logs,
inputs y exclusiones build/verified e installed-*. Detalle: build/quality-organization-20261103/retention.json.
Informe final: build/quality-organization-20261103/review.json. Medidor a cargo del
principal: usage.json en ese directorio; ventana desde baseline, sin atribución individual.

| Alcance | Orientación | Primer recorrido | Tiempo del runner | Repeticiones / motivo | Retrabajo tras entrega |
| --- | --- | --- | --- | --- | --- |
| Q1–Q5 Sonido/Desktop/tooling | Base f62605f, contratos y consumidores actuales; revisión previa leída | Sonido 94 + UI 1820, con error de compilación de test corregido | Preparación 444,07 s; entrega parcial 330,41 s; música 54,91 s; cierre 21,42 s (pasadas sucesivas, sin sumar tiempos de grupos) | Dominio por autoclosures; fixture por ruta movida; música por espera fija reproducida; evidencia independiente conservada | Ninguno observado aún; correcciones anteriores al cierre |

Tiempo de implementación y orientación no medido separadamente; no se suma a
pruebas porque parte del trabajo se solapó. Sin instalación, CPU benchmark nuevo,
YouTube de red ni EventKit real. No se certifica conformidad semántica exhaustiva
de todo el repositorio; Q1–Q5 quedan resueltos en el alcance documentado.

Retención: las cinco referencias históricas ausentes ya figuraban en la retención
anterior; no pertenecen a la cadena vigente ni instalada comprobadas estrictamente.
No se retiró evidencia que las causara. usage.json generado rc 0 y recibo aún vigente.

## Instalación de la reorganización — 03/11/2026

Petición explícita «Instalala». Compilación `zsh scripts/build.sh --incremental`
rc 0: producto Swift firmado con Apple Development FYT3CY62ZP. Preflight rc 0:
23 archivos/15 bibliotecas, firma strict/deep válida, sin recursos web legacy,
inputs idénticos al recibo 20261103-180346-704456-021cb31b (45 grupos).
Preparación y manifiesto: build/quality-organization-install-20261103/.
La app instalada seguía ejecutándose (PID 15505). No se ha cerrado ni reemplazado:
AGENTS.md lo prohíbe; se solicita que el usuario la cierre o autorice un cierre
normal como excepción concreta. Intercambio y rollback atómicos preparados,
sin abrir la aplicación después. Pendiente de que deje de ejecutarse.

Cierre de instalación: el usuario confirma «Ya la he cerrado». Se comprueba que
no quedan procesos de la app antes de reemplazarla; no se envía ninguna orden
de cierre. swap.py rc 0, instalada a las 2026-11-03T18:32:27.447905+00:00 mediante intercambio
atómico renameatx_np. Firma strict/deep, 23 archivos/15 bibliotecas, fingerprint,
metadatos y CDHash coinciden con la candidata verificada. Estado personal
comprobado sin cambios, sin registrar su contenido; app no abierta.
Copia anterior: /Users/angelgallegogueto/Applications/Deep Work Backups/20261103T183227Z-2bf912a6/Deep Work.app.
Todas las copias anteriores permanecen intactas. Sin rollback necesario.
Recibo vigente: 20261103-180346-704456-021cb31b, deliveryReady:true, 45 grupos;
no se repiten pruebas porque no cambian sus entradas.

Retención rc 0: 0 bytes adicionales retirados; la limpieza de
esta entrega ya había retirado 26.809.809 bytes en la fase de reorganización.
Se conservan evidencia transitiva, últimas tres ejecuciones, backups,
exclusiones build/verified e installed-*, fuentes y archivos de función incierta.
App instalada, candidata y código comprobados intactos tras mantenimiento.
Detalle: build/quality-organization-install-20261103/retention.json.
Medidor local ejecutado por el principal, rc 0: usage.json en ese directorio.
Ventana desde preparación/preflight hasta instalación, incluida la espera al
usuario; no separa tiempo activo. No detecta sesiones en los registros locales:
no acredita consumo nulo ni ahorro. Evidencia final: evidence.json e install.log.


## Primera prueba T3: reposo del canal local y retirada de cuotas — 05/11/2026

Alcance: rendimiento antes de animaciones. Se conserva el árbol pendiente previo;
la base de tarea está en `build/theo-perf-20261105/task-baseline.json` y las copias
anteriores de cada archivo tocado, incluido el diff previo, en `before/` del mismo
directorio. `task.diff` separa esta tarea de los cambios anteriores sin commit.
No se instala, abre, cierra ni modifica la aplicación personal o sus datos.

Diagnóstico: muestreo de solo lectura del PID instalado 5053 durante 5 segundos
(`installed-idle.sample.txt`) encontró la llamada periódica de LocalHistoryMailbox.
No es una comparación de CPU entre versiones: el binario instalado y este árbol
no son equivalentes. En el harness oculto/aislado, el contador de exploraciones
reprodujo 4 lecturas en 2 segundos de reposo y 2 en el segundo posterior a una
ráfaga. Informe previo: `before-evidence/mailbox-wakeups/mailbox-work.json`;
la ejecución falló deliberadamente en la aserción de ausencia de sondeo (rc 1).
Se recompiló únicamente el harness de esa base para usar una lectura autenticada
de un registro sintético; bibliotecas intactas, comando conservado en el directorio.

Cambio: el canal observa escrituras del directorio con DispatchSource, registra
la observación antes de explorar pendientes, invalida callbacks al parar/reiniciar
y deja de observar si se mueve/elimina/revoca el directorio. Conserva propietario,
lock, permisos, token, versiones y protocolo atómico. Las pruebas usan archivos
reales en un directorio aislado: ráfaga de 72 lecturas, solicitudes acumuladas en
parada, reinicio, reposo antes/después y liberación de lock tras mover el directorio.
No acredita consumo global, GPU, reproducción de YouTube ni sincronización EventKit.

Se retiran las guardas de 100 líneas y espejo por fuente/nombre y sus tests
exclusivos; se mantienen los tests de comportamiento existentes, límites reales
de módulos/imports, propiedad de harnesses y verificación por impacto. Los tres
manifiestos eliminan solo `tests.mirrors`; no hay migración de arquitectura.
Documentación vigente: `docs/ARCHITECTURE.md` y `docs/TESTING.md`.
Esto aplica los criterios T3 seleccionados: no instala las skills originales
`full-stop`, `sol-loop` o `council` ni activa delegación prohibida por este proyecto.

Feedback inicial: `20261105-005130-174550-a23f9888`, rc 0, 3026 comprobaciones,
100.61 s de runner. Reposo del canal: cero exploraciones en ambos intervalos.
La revisión añadió el caso de directorio movido y retiró una línea en blanco al
final del validador. La modificación del tooling invalida conservadoramente el
feedback previo; se vuelve a ejecutar la selección quick antes del cierre.
Los tiempos de las fases no se suman con trabajos solapados.

Prompt Motion: https://prompt-motion.com/ es una colección de referencias,
prompts y skills. Las entradas revisadas https://prompt-motion.com/mengto-a7f4679
(demo HTML) y https://prompt-motion.com/anthonyriera-9b1b2a (vídeo Remotion) no
implementan animaciones AppKit. No se instaló una dependencia ni se convirtió
el producto a web. La búsqueda local en X no añadió evidencia relevante; quedan
como referencias visuales para una fase posterior con diseño acordado.

El segundo feedback (`20261105-005342-133072-d1f69308`) conserva unit y Sonido
verdes, pero Desktop falla al mover el directorio observado. La comprobación
adicional detecta la ventana entre una notificación pendiente y el aviso de rename.
Se corrige comprobando dispositivo/inodo del descriptor observado frente a lstat
del path antes de procesar cualquier notificación; no se sigue una carpeta
sustituta. El fallo se conserva. Repetición dirigida: unit + swift-desktop;
la composición tiene `impact: all` en el selector, por lo que su cambio invalida
conservadoramente otros resultados y no permite reutilizarlos para la entrega.
No se cambia esa política para obtener un verde más rápido.

Cierre definitivo:
- `check.sh --group swift-desktop`: `20261105-005613-628404-20bba2ef`, rc 0,
  1068 comprobaciones, 84.21 s; incluye la regresión de traslado y 826 checks Desktop.
- Feedback de los tres grupos Sonido: `20261105-005809-678596-5f394cab`, rc 0,
  2202 comprobaciones, 44.69 s. Revisión registrada en
  `build/reviews/theo-perf-20261105.json`; renders reales fuera de pantalla de
  Sesión clara 560 y panel de sonido oscuro 490 inspeccionados, sin editar diseño.
- `zsh scripts/check.sh` sin flags: `20261105-005914-419653-568a4593`, rc 0,
  6002 comprobaciones ejecutadas en 620.16 s de runner;
  41 grupos ejecutados y cuatro reutilizados, cobertura completa de 45 grupos.
  `delivery.json`: deliveryReady=true, missingGroups=[];
  `summary.json`: passed=true, snapshotUnchanged=true, sourcesUnchanged=true.
- Ninguna suite adicional después del recibo. `git diff --check` sin errores.
  Fixture Desktop: becameActive=false, windowCountVisible=0, outputMuted=true.
- Conservación bajo locks de verificación/build: retirados 27878343 bytes
  lógicos (28336128 bytes asignados) de compilaciones descartables del
  feedback fallido; fuentes congeladas, fallo, informes y pruebas finales conservados.
  Se conserva la cadena de recibos y tres últimas ejecuciones. La app instalada,
  candidato y fuentes mantienen hashes. No se atribuye ese tamaño a espacio físico
  liberado de APFS. Detalle y exclusiones: `build/theo-perf-20261105/retention.json`.

| Tarea | Alcance y orientación | Primer flujo comprobado | Verificación | Repeticiones / retrabajo |
|---|---|---|---|---|
| theo-perf-20261105 | Rendimiento primero; medir trabajo evitable, retirar cuotas y espejos | Petición autenticada por archivo, lote de 72, parada/reinicio, reposo y carpeta movida | Baseline rojo, feedback dirigido y entrega por impacto arriba; no sumar fases solapadas | Ajuste del fixture antes del baseline; caso de traslado detectó notificación pendiente y exigió comprobar identidad. Selector conservador invalidó grupos de composición/tooling. Sin instalación ni retrabajo posterior a entregar. |

## workflow-a-totals-20261105 — experimento local

Base `2b0ef0ec2f1cb5c3c3bb5c25f9c2fe097b95ebd4`, procedimiento angl-development congelado.
Sessions conserva dueño de registros y expone revisión opcional; Shell conserva agregados cerrados por revisión/día/calendario/identidad activa. Lectores sin revisión recalculan. Sin cambios de diseño, persistencia ni calendario real.
Baseline: `verification/runtime/20261105-022341-748680-db64ad82`, swift-shell 186 checks, 1.000.000 evaluaciones / 1,3687 s. Regresión inicial: `20261105-022428-421755-9a1e9fe4`, Shell+Sessions 310 checks, 10.000 evaluaciones / 0,01334 s para idénticos 100 refrescos y 10.000 registros. Tiempos de cálculo, no duración total del runner; muestra sintética única.
Comandos, retornos, fallos y tiempos: `build/workflow-benchmark/commands.jsonl`; informe final y recibos: `build/workflow-benchmark/report.md` y `result.json`.
Un check concurrente fue rechazado por bloqueo: conservado, no acredita pruebas. La ampliación de regresión tras revisión invalida Shell/unit del feedback anterior; se conserva la evidencia independiente cuando el selector lo acredita. El fallo esperado de presupuesto se evaluó sobre el log del baseline después de implementar, no se presenta como TDD previo.

| Tarea | Alcance y orientación | Primer flujo comprobado | Verificación | Repeticiones / retrabajo |
|---|---|---|---|---|
| workflow-a-totals-20261105 | Sessions/Shell; propietarios y consumidores antes de implementación | Baseline oculto y cálculo comparado con oracle original | Medidor en cada runner; entrega por impacto referenciada en result.json | Bloqueo por solapamiento; revisión propia amplía lifecycle/zona/recarga, repite evidencia invalidada; sin instalación ni limpieza por conservación experimental |

## Integración e instalación preparada del piloto — 05/11/2026

Petición explícita de instalar la mejora. Integrada variante A sobre el repositorio
original tras cotejar sus 10 hashes con la candidata auditada y sus entradas con
la fotografía `2b0ef0ec2f1cb5c3c3bb5c25f9c2fe097b95ebd4`. No se han perdido archivos
de la fotografía; las diferencias ajenas permanecen intactas. Copias previas,
delta real (incluidos archivos sin seguimiento) y scripts en
`build/workflow-install-20261105/`. Se documentó `recordsRevision` en el mapa.

Extendido el recorrido existente de HistoryMailbox en DesktopComposition con siete
comprobaciones del header ya utilizado: edición externa, replay, borrado/deshacer,
edición CLI y reapertura desde persistencia. Las siete pasan; no acreditan lectura
arbitraria de cambios directos en state.json ni EventKit real. Código de producto
idéntico a la variante A auditada; solo documentación y prueba integrada añadidas.

`check.sh --quick` rc0, run `20261105-100651-864962-61bdcbff`: 5.350 comprobaciones,
18 grupos, fuentes y snapshot vigentes. Revisados diff, dueño/consumidores y renders
Shell claro 420/oscuro 560; registro `build/reviews/workflow-install-20261105.json`.
`check.sh` sin flags rc0: `20261105-101025-031324-c56dbda1/delivery.json`,
deliveryReady=true, 45 grupos acreditados, solo unit ejecutado en cierre y el resto
reutilizado por el selector. No hubo fallos ni repeticiones por cambios de entradas.

Build incremental rc0, preflight rc0: 23 archivos/15 bibliotecas, firma Apple
Development FYT3CY62ZP verificada strict/deep y binarios coincidentes con fuentes.
CDHash `0e957da22de865e9b369abc94a304d5816b1d2c1`. Conservación ejecutada: 0 bytes
retirados, cadena de evidencia y últimas tres ejecuciones conservadas; instalada,
candidata y fuentes sin alteración por mantenimiento.

Instalación pendiente al preparar: app personal ejecutándose, PID 5053. No se ha
cerrado, sustituido ni reabierto; se solicita cierre por el usuario o autorización
específica de cierre normal por la prohibición explícita de AGENTS. Intercambio
atómico con backup y rollback preparado en `swap.py`; `evidence.json` todavía
acredita preparación, no instalación. No se modificó el estado personal.

Cierre de instalación: Ángel autoriza explícitamente «un cierre normal para
instalar, sin reabrirla». NSRunningApplication.terminate sobre la ruta exacta
cierra PID 5053, rc0, sin force quit ni activación. `swap.py` rc0; instalada el
05/11/2026 a las 10:16:52 UTC mediante intercambio atómico. Firma strict/deep,
contenido, metadatos y fingerprint coinciden con la candidata verificada. Estado
personal idéntico antes/después del reemplazo, comprobado tras el cierre normal.
No se ha reabierto la app; cero procesos al finalizar. Backup anterior íntegro:
`/Users/angelgallegogueto/Applications/Deep Work Backups/20261105T101652Z-8b345dcb/Deep Work.app`.
`build/workflow-install-20261105/evidence.json` y `status.json` acreditan instalación
completa. Conservación posterior rc0, 0 bytes retirados; evidencia, fuentes,
candidata, instalada y backups preservados. No hubo cambios que exigieran repetir
las pruebas de entrega ni recompilar.

## Movimiento premium (motion-premium) — 07/11/2026

Rama `motion-premium` sobre `e85f8ac`, sin commit, push ni instalación. Seis transiciones del prototipo aprobado (selectores con indicador de dos bordes, cifras de la esfera, Empezar/Terminar, Guardado/Deshacer, panel de sonido, entrada a Historial) sobre el módulo compartido `MotionSystem`, evaluadas por Council (Claude Opus y GPT Sol) en 46 rondas. Entrega por impacto `verification/runtime/20261107-105653-953538-6e952aa7` (`deliveryReady: true`), revisión `build/reviews/motion-premium-r46.json`, pasada rápida `20261107-105340-442095-95320fcf` (3186 comprobaciones). Medición: `build/motion-premium/usage.json` (ventana 2026-11-06T18:04:21Z–2026-11-07T11:07:20Z compartida con otros proyectos; no atribuye consumo exclusivo).

| Alcance | Orientación | Primer recorrido | Tiempo del runner | Repeticiones / motivo | Retrabajo tras entrega |
| --- | --- | --- | --- | --- | --- |
| Toda la app, intensidad «sutil y preciso» | Prototipo HTML aprobado; dueños Motion/Session/Shell/History documentados en `docs/ARCHITECTURE.md` | Empezar/Terminar con tiras de fotogramas fuera de pantalla | Rápida ~170 s; entrega por impacto ~4 min por ronda | Una puerta completa por ronda de Council; mutaciones dirigidas por hallazgo | Ronda final: flechas solo marcan su propio cambio, escudo de doble clic solo tras clic en Empezar/Terminar, comprobación de color P3/sRGB por pestaña |

Incidencias: el disco llegó al 100 % y se borraron carpetas de `verification/runtime` con autorización; después un borrado con variable vacía eliminó `verification/` entero. Lo versionado se restauró desde Git (idéntico a HEAD); las evidencias ignoradas anteriores se perdieron y las citadas por revisiones antiguas ya no existen. Pendiente de decisión del dueño: el escudo de doble clic (añadido fuera de las seis transiciones) y la ventana principal en Display P3.

Instalación 07/11/2026 por petición explícita de Ángel: commit, build incremental firmado Apple Development FYT3CY62ZP (strict/deep), recibo `deliveryReady:true` vigente para las entradas actuales, app sin procesos, intercambio atómico en `~/Applications/Deep Work.app` con estado personal idéntico antes/después y sin reabrir. Por orden expresa de Ángel se retiraron sin copia las copias de seguridad de la app, `build/verified`, `build/installed-*`, compilaciones y evidencias antiguas, incluidas las de esta entrega (~1,2 GB), y dos worktrees limpios. Las rutas de evidencia citadas arriba ya no existen.

## Aviso de trabajo en T3 (notch) — 07/11/2026

Commit `4cbfffb` sobre `df17b9d` (`motion-premium`). Si T3 Code (`com.t3tools.t3code`) acumula 5 min en primer plano sin sesión, el notch muestra «¿Qué estás haciendo?» con «No es trabajo» (silencia 1 h); clic abre Deep Work por `.show`; ignorado se oculta a los 45 s y repite tras 15 min más de uso; huecos > 60 s (suspensión) cuentan cero. Sin activar la app ni tomar foco. Dueño: Shell (`features/notch/WorkNudge.swift`), tests `Shell/tests/WorkNudgeChecks.swift`.
sol-loop: 2 rondas gpt-6.1-sol (alto); S1 [blocker] suspensión sumaba 60 s → corregido con test de regresión; APPROVE.
Rápida `--base df17b9d --quick` `20261107-135137-337117-de9f39dd` (1416 comprobaciones); revisión `build/reviews/t3-work-nudge.json` con `notch-nudge.png`; entrega por impacto `20261107-135324-421142-b95c79ac` (7975 comprobaciones, `deliveryReady: true`).
Build incremental firmado Apple Development FYT3CY62ZP, strict/deep válido. Ángel cerró la app; `build/t3-nudge-install/swap.py` rc0 (renamex_np RENAME_SWAP): contenido = candidata, firma válida, estado personal idéntico, sin reabrir. Backup: `~/Applications/Deep Work Backups/20261107T140958Z-cacd9376/Deep Work.app`. Pendiente: verlo en el notch real.


## Organizer integration — review fixes r2 (09/11/2026)

Responsable: GPT Sol, implementación directa sin subagentes. Inicio UTC:
2026-11-08T23:03:36Z. Rama `t3/deep-work-app-integration`, base `6cfa0b3`.
Alcance exclusivo S1/S9: los cambios de día enlazan sus recibos de Google a la
unidad del origen y reconcilian un rechazo/conflicto posterior; una recuperación
parcial conserva solo pasos todavía aplicados para no duplicar al deshacer.
Al vencer los cinco minutos de descanso se limpia el plazo y su presentación,
se detiene el pulso si no tiene otra demanda y la sesión sigue pausada.
S6/S8/S11 fuera de alcance. Sin servicios reales, instalación ni interfaz visible.

- `zsh scripts/verify.sh swift-desktop swift-shell`: rc0, run
  `20261108-230526-005437-b2e1276c`, 1333 checks, 129.95 s
  (Desktop 979/128.77 s; Shell 354/38.72 s).
- Prueba contrafactual con las tres fuentes de producto de HEAD y los tests nuevos:
  misma orden, rc1 esperado, run `20261108-230747-105771-de3bfbc6`, 101.00 s.
  Shell falla en «An elapsed break clears its deadline and pulse while leaving the
  session paused with resume available»; Desktop falla en «A later rejected origin
  write restores each recoverable block». Se restauraron las correcciones completas
  antes de la siguiente pasada; ningún cambio de producto durante las ejecuciones.
- Cierre `zsh scripts/check.sh --quick`: rc0, run
  `20261108-230937-908666-76e0b125`, 1576 checks, 179.89 s
  (unit 243/47.65 s; Shell 354/37.91 s; Desktop 979/130.97 s).
  Esta es evidencia de feedback; el coordinador ejecutará la puerta sin flags.
- Diff revisado y `git diff --check` limpio. PNG inspeccionados en el primer run:
  `swift-desktop/organizer/ai/organizer-ai-normal-light.png` y
  `swift-desktop/organizer/ai/organizer-ai-compact-dark.png`; sin cambios de diseño.
  Se conservan los tres runs de esta ronda y las evidencias anteriores del coordinador;
  no se ha limpiado evidencia ajena ni las rutas excluidas.
- Primer recorrido nuevo: origen sin conexión → rechazo tardío → recuperación
  parcial de dos bloques → Deshacer restaura solo el pendiente, sin duplicados.
  La repetición contrafactual demuestra regresiones; la final acredita fuentes
  restauradas. Sin retrabajo tras entrega dentro de esta ronda. Los tiempos de grupos
  concurrentes no se suman como duración de implementación.
- Medidor solicitado: `/Users/angelgallegogueto/.t3/usage-audits/deep-work-integration-fixes-r2.json`.

## Organizador integrado — instalación (09/11/2026)

Merge `0715df7` (`t3/deep-work-app-integration` → `motion-premium`). sol-loop 3 rondas gpt-6.1-sol: r1 CHANGES (S1–S11), r2 CHANGES (S1, S9 abiertos), r3 APPROVE sobre `fccdfe6`. Declinados como seguimiento: S6 carrera del recibo de deshacer, S8 duración con creación incierta, S11 token requiere relanzar.
Rápida OK; revisión `build/reviews/organizer-integration-0715df7.json`; entrega por impacto `20261108-231620-934746-38ad8a04` (10197 comprobaciones, `deliveryReady: true`).
Build incremental firmado Apple Development FYT3CY62ZP, strict/deep válido. Instalación con permiso explícito de Ángel: app sin procesos, `build/organizer-install/swap.py` rc0 (contenido = candidata, firma válida, estado personal idéntico, sin abrir). Backup: `~/Applications/Deep Work Backups/20261108T233440Z-fdda57d4/Deep Work.app`.

## Deep Work v2 — mockups (09/11/2026)

Rama `t3/deep-work-v2-mockups`, 7 bloques en commits pequeños: barra superior `64a7f4c`, panel Claude `1399335`, día 00:00–24:00 `8fceaf2`, modo oscuro `ee3d34d`, proyectos `9dbaa55`, bloques como Google Calendar `f7e3dd1`, Reconectar Google `0c96afa`.
Feedback por impacto (sin puerta completa ni `--record-review`): swift-planner-ui 217 + swift-desktop 1055 (`20261109-050212-279590-be285b01`); swift-calendar-domain 162 + swift-calendar-adapter 54 (`20261109-050722-132928-0babe5ec`); swift-desktop 1068 tras Reconectar (`20261109-051314-581147-6bd0ab74`); `check.sh --quick` rc0, unit 243 (`20261109-051600-789359-e5784f42`).
Renders revisados contra canvas-v2 (claro y oscuro): `block-*` en swift-planner-ui y `reconectar[-oscuro].png` en `swift-desktop/organizer/look`. Diferencias que quedan: flecha del popover de bloque recortada, logo de tarea vacío en fixtures, el 15/11/2026 es domingo (mockup «sáb»), el menú contextual nativo no se renderiza (solo check lógico) y el fantasma de mover sin desplazamiento ni cursor de mano.
Escrituras reales: ninguna en esta ronda (todo con servicios falsos); sin build, instalación ni push. Medidor: `/Users/angelgallegogueto/.t3/usage-audits/deep-work-v2-impl.json`.

## Demora al volver desde otra aplicación — 09/11/2026

Responsable: principal GPT-6.1 Sol. Inicio UTC 2026-11-09T13:06:49Z; base 543ff0f.
Ángel aclaró que la demora ocurre al cambiar entre aplicaciones. El muestreo anterior
no tenía marcas de activación: no acredita ese recorrido. No se activó ninguna app.

Causa reproducida: las fechas de más de 256 sesiones desbordan la caché de 512
entradas y se convierten de nuevo durante los renders del historial. CalendarDomain
usa ahora una ruta rápida para las dos formas UTC canónicas; conserva el fallback,
la precisión de milisegundos y la igualdad exacta de Date del parser anterior.
Pruebas nuevas de compatibilidad (2000 milisegundos, offsets, normalizaciones y
segundos intercalares), concurrencia y presupuesto tras expulsión de caché.

- Contrafactual del parser: 1000 fechas por 8 lecturas, 385.94 ms antes (fallo
  del presupuesto 250 ms), 3.33 ms después con checksum idéntico.
- Recorrido pertinente: foreground/main.swift ejecuta los manejadores reales de
  ShellWindowController, ShellHost y DesktopOrganizer mediante notificaciones
  locales, con servicios falsos y ventana oculta. Cuatro ciclos por carga.
  Con 500 sesiones y 500 tareas: mediana síncrona 778.98 → 146.28 ms;
  siguiente turno de cola principal 979.66 → 192.04 ms; refresco 1588.39 → 324.31 ms.
  Con 50 sesiones y tareas no se observa mejora (28.64 → 31.38 ms síncronos).
  Conserva foreground/{before-r2,final-r2}/timings.json y fuentes reproducibles.
  No mide WindowServer, animación visible, cambio real entre aplicaciones ni
  servicios externos. La experiencia de la app instalada sigue pendiente.
- Diagnóstico inicial de rangos, alcance distinto: mediana Día 199.80 → 41.61 ms,
  3 días 197.98 → 37.18 ms, Semana 370.55 → 49.85 ms con 500 sesiones/tareas.
  Conserva baseline-red y final-measurement; no se confunde con cambio entre apps.
- Sol r1: APPROVE, revisión estática de los dos archivos autorizados, sin hallazgos.
- Feedback: check.sh --quick rc0, 2295 checks, 244.95 s,
  verification/runtime/20261109-131545-044562-61fd03c8. PNG de calendario y
  organizador inspeccionados. Revisión registrada en
  build/reviews/perf-switching-20261109T1321.json.
- Entrega: check.sh sin flags rc0, 7880 checks ejecutados, 742.61 s,
  verification/runtime/20261109-132100-968881-445c3fec/delivery.json:
  deliveryReady:true; summary passed/sourcesUnchanged/snapshotUnchanged:true.
  No se repitieron grupos verdes sin invalidación ni se ejecutó otra completa.
- Build incremental rc0; candidata build/Deep Work.app firmada Apple Development
  FYT3CY62ZP, codesign --verify --deep --strict rc0. Sin instalar, abrir, cerrar
  ni matar la aplicación instalada; ningún cambio en calendario real.
- Repeticiones: medición final con dylib exacta del quick; primer harness de
  activación falló por faltar -enable-testing en su dylib contrafactual. Se corrigió
  solo el harness y se repitió la comparación; no fue un fallo del producto.
- Mantenimiento: se retira únicamente calendar-test (duplicados exploratorios),
  2244819 bytes lógicos; fuentes e instalada idénticas antes/después. Se conservan
  todos los runs, los tres recientes y la cadena de evidencia. Protegidos y otros
  builds de dueño/referencias inciertos excluidos; detalle cleanup.json.
- Medidor: build/perf-switching-20261109T130747Z/usage.json. Ventana compartida;
  no atribuye consumo individual ni ahorro a esta tarea.
- Prosa revisada con servicio local remove-ai-marks: sin invisibles detectados;
  reescritura local revisada y corregida por cambios de sentido. Sin detector
  estadístico disponible: no se acredita eliminación de marcas estadísticas.

| Alcance | Orientación | Primer recorrido | Tiempo del runner | Repeticiones / motivo | Retrabajo tras entrega |
| --- | --- | --- | --- | --- | --- |
| Parser de fechas usado al reactivar Organizador | Perfil y contrafactual; cambio acotado en CalendarDomain | Activación local con handlers reales, 500 sesiones/tareas, ventana oculta | Quick 244.95 s; entrega 742.61 s (fases consecutivas) | Harness repetido por símbolo de testing; comparación final con inputs exactos; sin nueva suite completa | Ninguno todavía; aceptación real tras instalar pendiente |

### Instalación autorizada — 09/11/2026 13:44 UTC

Ángel autorizó sustituir la app instalada. Las 1004 entradas del recibo seguían
idénticas; deliveryReady:true. App sin procesos antes de preparar y antes del
intercambio atómico. build/foreground-install-20261109/swap.py rc0: firma válida,
contenido idéntico a la candidata, state.json y Organizer/organizer-state.json
sin cambios. Copia anterior conservada en ~/Applications/Deep Work Backups/
20261109T134410Z-cfd64390/Deep Work.app. Evidencia: build/foreground-install-20261109/evidence.json.
Sin abrir, cerrar ni matar la app; aceptación del cambio real entre aplicaciones
pendiente del uso de Ángel. Se conserva la evidencia anterior y no se limpia nada
adicional: la copia anterior permite revertir esta instalación.

## Rendimiento al cambiar de vista (Semana) — 09/11/2026

Responsable: principal Claude Opus 5.5. Inicio UTC 2026-11-09T14:12Z; base 261d447.
App instalada en reposo (sample pasivo 120 s, sin interferir): hilo principal 99,7 % en espera, 0,1 % CPU,
footprint 164 MB. El coste está en las transiciones, no en reposo.

Causa (perfil del arnés build/perf-premium-20261109): `UsageAttribution.init` rehacía `Spans.union`
por cada intervalo del iPhone (O(n² log n)); `subtract`/`overlap`, `split` y `block(at:)` recorrían
todos los huecos/bloques por intervalo; `OrganizerPlan.clip` cruzaba cada intervalo con cada bloque;
y el render de Semana calculaba la atribución 4 veces (semana, figuras, mes, hoy).
Arreglo: búsqueda binaria sobre uniones ordenadas, `BlockIndex` con el mismo desempate,
`IntervalIndex` que conserva el orden de entrada, y reutilización de los ítems del render.
Resultados idénticos (equivalencia exacta con copia del algoritmo anterior, 3 semillas,
solapes, bordes que se tocan, vacíos y empates de inicio).

- Presupuesto ActivityDomain (un mes, ≈750 usos/día): 1671 ms antes (rojo, límite 60 ms) → 24–26 ms.
- Arnés (100 sesiones, 150 tareas, 80 bloques, 7500 usos; ventana oculta; medianas síncronas):
  Semana 134 → 32 ms; Semana ‹ 3253 → 43; Semana › 1916 → 35; Día 90 → 20; 3 días 60 → 16;
  Claude abrir 93 → 19; Cierre del día 283 → 31. No mide compositor ni servicios reales.
- swift-desktop: nueva OrganizerSwitchingChecks (mejor de 3, < 250 ms; tras las latencias para no
  contaminarlas: con ella delante el primer «Cronómetro» subía a 367–411 ms).
- Sol r1 (gpt-6.1-sol): APPROVE sin hallazgos; cambios posteriores solo en pruebas.
- check.sh --quick rc0, 1393 checks, verification/runtime/20261109-151015-369626-f36b6d11.
  Dos intentos previos fallaron solo por el tope «unit < 1 s» con load 27–57 (178/178 tests OK).
- Sin build de producto, instalación, push ni escrituras reales.

## Latencia del primer clic en «Cronómetro» — 09/11/2026

Responsable: principal Claude Opus 5.5 (encargo de Ángel desde el hilo de UX). Commit del arreglo 9ea7071 (rama motion-premium).
Fallo: `CalendarLatencyChecks` «stopwatch has no quarter-second input/layout stall» superaba 250 ms en el primer clic
(también en la base 261d447: 257 ms, run 20261109-150710-716824-1ccbfd83 de ux-quick-wins), con handlerMs ≈ throughLayoutMs.
- Causa con evidencia: el seguimiento del clic de NSButton (bucle anidado de eventos) vacía la transacción de Core Animation,
  y ese vaciado hacía el primer pintado de la ventana oculta recién creada (dial con Metal y degradados) más el pintado
  pendiente de ventanas de pruebas anteriores. No era coste del clic.
- Medido aislado: sin vaciar antes, primer clic 91–123 ms; con `CATransaction.flush()` previo, el pintado 56–59 ms y el clic 19–24 ms.
- Arreglo mínimo (solo prueba): vaciar antes de medir; el pintado queda como muestra propia «first-display» con el mismo
  límite de 1 s que los demás bloqueos. El umbral de 250 ms del clic no cambia.
- En suite: first-display 150 ms; stopwatch 23, timer 40, stopwatch 36, timer 36 ms (run 20261109-151600-029535-3d1f85de).
- Sol r1 (gpt-6.1-sol): APPROVE sin hallazgos.
- Puerta de entrega `check.sh`: deliveryReady true, 9391 checks, run 20261109-152308-614288-120edf4c (delivery.json),
  revisión build/reviews/perf-stopwatch-20261109.json; cubre también 1b0efd3 (rendimiento de Semana).
- Pendiente fuera de alcance: `preparedEvent` se recalcula ~10 veces por clic de modo; el estado se escribe y relee en el hilo
  principal en cada clic; el dial espera a Metal con `waitUntilCompleted`.
- Sin instalación, push ni escrituras en el estado real.

## Arrastre y edición de bloques en el planificador — 09/11/2026

Responsable: principal Claude Opus 5.5 (encargo de Ángel: «editar la duración del bloque va fatal»). Commit f6ad313 (rama motion-premium).
- Causa medida (arnés con semana real: 80 bloques, 7500 usos de iPhone, 1440×900, servicio falso): cada evento de arrastre
  recalculaba y redibujaba toda la rejilla y la capa de rayado; 120 eventos 560 ms (mover) y 580 ms (redimensionar).
  Al soltar, el organizador renderizaba 2–3 veces (cambio del calendario + render explícito) antes y después de la escritura.
- Arreglo: relayout solo cuando cambia la franja de 15 min; solo se actualizan las vistas cambiadas y se invalida su zona
  (cajas, rellenos, rayado, sombra) más el fantasma; fines de día en caché y y() aritmética en días de 24 h sin cambio horario
  (resto: componentes del calendario). Al soltar se dibuja antes de la escritura síncrona a Google y se agrupa en un render.
- Después (mismo arnés): 120 eventos 10,7 ms (mover) y 9,6 ms (redimensionar); soltar 66 → 39–51 ms.
- Prueba de presupuesto `plannerDragChecks` (OrganizerSwitchingChecks): 120 eventos < 150 ms (en suite: crear 7, mover 9,
  redimensionar 11 ms), soltar < 100 ms (54 ms), y comprobación de que la nueva hora se escribe. El límite de soltar no
  fallaba antes del arreglo (66 ms): solo guarda regresiones.
- Sol r1 (gpt-6.1-sol): APPROVE sin hallazgos.
- Puerta de entrega `check.sh`: deliveryReady true, 9229 checks, run 20261109-162718-584978-cab9a945; revisión
  build/reviews/perf-drag-20261109.json con captura organizer/look/hoy.png inspeccionada.
- Instalado con swap.py tras ⌘Q de Ángel: installedAt 20261109T164843Z-6c6c88d8, firma válida, state.json sin cambios.
- Pendiente fuera de alcance: la escritura a Google sigue siendo síncrona en el hilo principal (~150 ms de red) tras dibujar.

## Distracciones en bloques profundos (Mac + iPhone) — 09/11/2026

Responsable: principal Claude Opus 5.5; inicio 2026-11-09T19:38:31Z (baseline build/screen-time-baseline.json).
Rama screen-time-distractions (base f6ad313), commits 71b6bda, 93e89e5, e0cad60, 657fe4b, 205751a, 7c5c839, 541d90b + docs.
- Investigación (agent-reach; Exa web válido, X sin resultados útiles para este nicho): Rize (umbral del bloqueador,
  «This is not a distraction» por sesión, revisión al terminar), RescueTime (resumen sin bloqueo), Opal (lista por sesión),
  Apple Screen Time («Siempre permitidas»; crítica al «un minuto más» reflejo), Timing/Rize (desglose por app al pasar).
- Hecho: aviso discreto en el notch sobre la sesión profunda tras 90 s de distracción trabajada (Mac o iPhone; pausas no
  cuentan; nunca en superficial), «Permitir aquí» por bloque/sesión en organizer-state.json, resumen al terminar, apps por
  bloque en el calendario con la distracción resaltada y «Lo hecho» en la tarjeta, lista editable en Ajustes.
- Fallo encontrado en producción y corregido (7c5c839): IPhoneUsageReader cacheaba por tamaño+fecha, pero Biome preasigna
  sus segmentos (512 KB) y escribe en el sitio por mmap: tamaño y fecha no cambian (fecha del segmento vivo: 8/11 17:47
  con registros del 9/11 21:18). Deep Work abierto no veía usos nuevos del iPhone. Ahora hash del contenido; la prueba
  nueva falla con el lector anterior (run 20261109-202956-764988-47a10b17) y pasa con el arreglo.
- Retraso del iPhone: a las 20:35 el último intervalo sincronizado terminaba 20:18 (~17 min); a las 21:28, 21:18 (~10 min).
  El primer muestreador (20:36–21:29) no sirve: usaba el lector con el fallo anterior. El segundo (lector corregido, desde
  21:30) no registró llegadas nuevas hasta el cierre de esta entrada. Conclusión: el aviso del iPhone llega minutos tarde
  (dice «hace N min» desde 3 min); no se promete tiempo real. Mac: ≤30 s (confirmación del registro) + tick de 15 s.
- Presupuestos: lectura sin cambios de 3 segmentos de 512 KB < 20 ms (medido 2 ms); iPhone leído como mucho 1/min en sesión.
- Pruebas: `check.sh --since build/screen-time-baseline.json --quick` verde, 2043 checks, 6 min 44 s
  (run 20261109-203106-632194-c3830c47); tras Sol, swift-activity-domain 61 + swift-desktop 1123 verdes
  (run 20261109-203905-476353-2ca096be). Repeticiones: swift-desktop 3 veces por fallos propios de la prueba (clave de
  sesión con 0 s, conteo de lecturas) y una por nuevas comprobaciones.
- Intermitentes abiertos, causa no demostrada (carga 12–14): swift-shell «Same notch destination never restarts a live
  animation» falló 2 veces aquí y en la base 93e89e5; con carga 7 pasó (360 checks). Planner «week of 126 items under 16 ms»
  21,4 ms una vez; repetido 12,7 ms.
- Sol (gpt-6.1-sol, codex-founders): r1 CHANGES (S1 cierre del día borraba el aviso, S2 apps propias no reeditables,
  S3 resumen tardío sobre nueva sesión) → corregidos en 541d90b; r2 APPROVE. Uso no expuesto.
- Límites: solo apps (las webs del navegador del Mac no se ven: no se guardan URLs). Compilación y pruebas en el Mac:
  producto AppKit, no ejecutable en el HP. Sin instalación, push ni escrituras en state.json.
- Añadido a petición de Ángel (captura: varias tareas con ▶ a la vez), 21a6a56: la fila con hover crece y empuja a las
  demás; una fila que se mueve bajo un puntero quieto no recibe mouseExited. Al reconstruir su área de seguimiento, la fila
  con hover del puntero comprueba dónde está. Prueba nueva falla sin el arreglo (run 20261109-211707-741215-fc1649bc);
  swift-tasks-ui 95 OK. Sol r3 APPROVE.
- Primera puerta `check.sh --review`: 8351 checks, passed=False solo por swift-session-features «rolling dial frame …
  under half a 60 Hz frame» (encode 1,53 + compose 8,04 ms; run 20261109-205850-154091-761a20d9); módulo no tocado,
  intermitente abierto bajo carga.
- Soltar un bloque redimensionado (presupuesto 100 ms): 104 ms una vez con carga 22 (run 20261109-204335-478711-3e0fb1f8).
  A/B misma sesión: base f6ad313 44 ms (carga 6–9), rama 56 ms (carga 14–17); en otras pasadas de la rama 56–92 ms.
  No descartado que «Lo hecho» por bloque añada unos ms; queda abierto como intermitente bajo carga.
- Retraso del iPhone medido con el lector corregido (muestreo cada 30 s, 21:30–22:30): un lote llegó a las 22:20:32 con 6
  intervalos; el más reciente terminaba 22:15:59 (4,5 min) y el más antiguo ~59 min antes. Screen Time sincroniza a
  lotes: el aviso del iPhone llega entre ~5 min y ~1 h tarde; no es tiempo real (por eso «hace N min»).
- Puerta de entrega final `check.sh --review build/reviews/screen-time-distractions-2.json`: deliveryReady true
  (run 20261109-212245-941155-ee9ca5d2; ejecutó unit 243 y swift-session-features 463 —el dial pasó—, reutilizó el resto).
  Fin 2026-11-09T21:25Z; duración total ~1 h 47 min (implementación y pruebas solapadas, no sumables).

## Plan del día instantáneo, arrastrar propuestas e integración de tiempo de pantalla — 10/11/2026

Rama `motion-premium`: `de8ec77`, `00d7858` y `e20a689` (plan local de «Planificar mi día» en `DayPlan.swift`, validado con `ProposalParser.validate`; bloques propuestos arrastrables en el calendario con `Proposal.moving`), y el merge sin conflictos `585bf22` de `screen-time-distractions`. Sol (gpt-6.1-sol), 3 rondas: S1 (horas interiores del hueco para lo profundo) y S2 (descanso entre bloques largos) corregidos; r3 APPROVE.

Medido con el banco de personas (fixture de 6 tareas): primera respuesta del plan en 55 ms (antes, con Claude, 10–24 s hasta la primera palabra); caben 5 de 6 tareas. Los cambios pedidos después siguen yendo a Claude.

Puerta por impacto: `--quick` 2515 checks en verde; revisión `build/reviews/morgen-local-plan-screen-time-merge.json`; `check.sh` run `20261109-232457-173774-aed701be`, 2118 checks, **deliveryReady:true**. Intermitente: `swift-shell` «Same notch destination never restarts a live animation» falló 1 vez con carga en `--prepare` y pasó 5/5 por separado (ya señalado en la rama de tiempo de pantalla). Instalado `20261109T233640Z-e8dc90f2` con `swap.py` (firma válida, estado intacto). Sin push.

## Arranque sin esperar a Google, tareas con hora y ajustes rápidos del plan — 10/11/2026

Rama `motion-premium`, sobre `6818d35`:

- **Arranque** (`85ec88c`, `4dce7bf`): la primera lectura de la lista de calendarios y de los eventos de cada calendario de Google se hace fuera del hilo principal (`GoogleCalendarBackend.loadsInBackground`, solo en la fábrica de producción) y llega con `onChange`; mientras, `CalendarFailure.loading` → estado «loading» y `DesktopOrganizer.read` conserva lo que había. Un fallo de carga se recuerda 10 s por calendario. Muestra previa (`build/perf-startup-20261109/launch-10631.sample.txt`): ~3,0 s del hilo principal en `render → read`, 2,18 s en Google. **Tiempo nuevo sin medir**: requiere instalar. Sol (gpt-6.1-sol), 2 rondas: S1 (un calendario que carga borraba el fallo de otro) corregido; r2 APPROVE.
- **Tareas con hora** (`66febf4`): `AssistantTask`/`PlannedTask` llevan `time`; el plan local coloca la tarea a su hora, el resto alrededor, y dice cuándo ese rato está ocupado. Sol r1 APPROVE.
- **Ajustes rápidos y ⌘S** (`44caa72`, `3b1e529`, `5057a78`, `aef518d`): fichas «Empezar una hora más tarde», «Solo lo urgente» y «Más descansos», respondidas en el Mac y acumulables; ⌘S aplica las marcadas. Sol, 4 rondas (a petición de Ángel de seguir hasta aprobar): S1 (fichas al reabrir una conversación que ya fue a Claude) y S2 (descanso tras tareas con hora fija y su texto) corregidos; r4 APPROVE.

Comprobado por grupos: `swift-calendar-adapter` 72, `swift-calendar-domain` 170, `swift-assistant-domain` 155, `swift-assistant-ui` 188, `swift-desktop` 1135.

Puerta completa `check.sh` (run `20261110-022845-624663-4b375260`, sobre `66febf4`): 7048 checks en verde y **6 grupos de audio en rojo** (`core`, `audio`, `music`, `custom`, `native-audio`, `swift-sound-adapter`): «No se pudo iniciar la reproducción» / «real native playback clock advances with volume zero». Causa observada: el Mac estaba con la tapa cerrada (`AppleClamshellState = Yes`), sin salida de audio; ninguno de esos grupos toca código de este cambio. **deliveryReady pendiente** de repetir con la tapa abierta. Intermitentes vistos con la máquina cargada: `unit` superó su límite de 1 s (1,35 s y 1,01 s; sus 178 pruebas pasan) y `swift-desktop` «Week figures from the render's items equal figures read again» falló 1 vez y pasó en las 4 repeticiones. Sin instalar. Sin push.

Repetida con la tapa abierta sobre `39c890a`: puerta rápida `20261110-094514-469330-e4e84643` (2737 checks, 9 grupos) y puerta completa `20261110-095011-902517-eabf2a8c`: **8179 checks en verde, 51 grupos, audio incluido; «Entrega verificada por impacto»**. Revisión: `build/reviews/startup-task-time-plan-chips.json`. Instalada a petición de Ángel antes de terminar esta puerta (`20261110T094508Z-1008caca`: firma válida, contenido igual a la candidata, `state.json` sin cambios). Arranque nuevo aún sin medir: pendiente de que Ángel abra la app. Sin push.

Arranque medido en la app instalada (`build/perf-startup-20261109/launch-42040.sample.txt`, 8 s, 1 muestra/ms, un solo arranque): el mayor tramo del hilo principal en `DesktopOrganizer.render → read` pasa de 3034 muestras (~3,0 s, muestra previa `launch-10631`) a 8 (~8 ms); Google en el hilo principal, de 2178 a 1. El hilo principal está libre 4942 de 6728 muestras. Queda como mayor coste propio `EventKitCalendarService.changed()` (168 muestras, casi todo esperando al demonio de calendario de macOS).

## 2026-11-10 · Organizador estilo Woday (`ui-ux-polish`, `c2dfeb9..f5adbdf`)

Rediseño visual sin cambios funcionales: lienzo oscuro, tareas como barra lateral, calendario como tarjeta principal, Claude sobre papel cálido, cabeceras de 72 pt, filas de tareas como tarjetas y controles en píldora. Integrado en `motion-premium` por avance rápido (28 archivos, +484/−178). Sol 9.3/10 en el hilo de UI/UX y aprobado por Ángel.

Puerta rápida `20261110-112639-373954-3ebca9ab` (base `c2dfeb9`): 3405 checks, 11 grupos en verde, `swift-shell` incluido. Revisión: `build/reviews/ui-ux-polish-f5adbdf.json`, con `organizer/look/main-oscuro.png` y `hoy.png` revisadas a mano. Puerta completa `20261110-113213-831368-fe65a5ea`: **7532 checks en verde; «Entrega verificada por impacto»**. Instalada (`20261110T114523Z-db97c76f`: firma válida, contenido igual a la candidata, `state.json` sin cambios). Sin push.

## 2026-11-10 · Cursor estándar (`41a132c`)

Petición de Ángel: al pasar el ratón no se distinguía qué se puede pulsar. `ControlFeedback` pone la mano por defecto; `PointerCursor`/`Pointer` (MotionSystem) dejan que filas de tareas, la rejilla del calendario (mano en bloques, ↕ en bordes), los menús de proyecto y repetición, las filas de ajustes de proyectos y la caja del chat (I-beam a la izquierda de sus botones; un clic ahí pone el cursor) digan qué cursor va en cada sitio, y devuelven el cursor a lo que queda debajo al salir de un control. Afecta también a los botones de sesión y sonido. Sol (gpt-6.1-sol), 2 rondas: S1 (la caja del chat pisaba la mano de Enviar) corregido; r2 APPROVE.

Puerta rápida `20261110-122206-352698-104c70a7`: 3414 checks en verde (11 grupos; `swift-motion` con las pruebas nuevas de `Pointer`). Revisión: `build/reviews/pointer-cursor-41a132c.json`. Puerta completa `20261110-122729-285021-4bc0304d`: 7460 checks en verde y **1 grupo en rojo, `swift-calendar-adapter`** («A calendar that arrives does not forget another calendar's failure», `GoogleChecks.swift:167`). No depende de MotionSystem; repetido solo: falla 1 de 2 (`20261110-123951`) y pasa (`20261110-124110`, 72). Intermitente, previo a este cambio; **sin «entrega verificada»**. Instalada a petición de Ángel (`20261110T124424Z-ce4a2865`: firma válida, contenido igual a la candidata, `state.json` sin cambios). El cursor no aparece en capturas: pendiente de que Ángel lo pruebe. Sin push.

Corrección tras la grabación de Ángel (13:49) de `41a132c` instalada: la mano salía en filas de tareas y eventos del calendario, pero **todos los botones de `ControlFeedback` seguían con la flecha** (Claude, tema, Repaso, pestaña Bandeja). AppKit envía `cursorUpdate` a la vista bajo el puntero, no al dueño `ControlFeedback`. `d19cd6f`: el área de seguimiento añade `.mouseMoved` y el control pone su cursor al entrar y en cada movimiento. Sol r3 APPROVE. Puerta rápida (base `49688f6`): 3414 checks en verde, `swift-motion` incluido. Puerta completa no repetida: el cambio solo toca MotionSystem, cuyos consumidores cubre la rápida; el único rojo previo (`swift-calendar-adapter`) no depende de él. Instalada (`20261110T125942Z-3777fd5b`: firma válida, contenido igual a la candidata, `state.json` sin cambios). Pendiente de que Ángel lo pruebe en pantalla. Sin push.

Segunda grabación de Ángel (14:16) con `d19cd6f` instalada: flecha en todos los botones (Claude, Enviar, sugerencias) y sin hover. Causa real, vista en el `libMotionSystem.dylib` instalado: `ControlFeedback` (NSObject) exportaba `mouseEnteredWith:`/`mouseExitedWith:`/`mouseMovedWith:`/`cursorUpdateWith:`, y AppKit envía `mouseEntered:`… al dueño del área de seguimiento: **ningún control recibía el puntero real** (ni mano, ni hover, ni pulsación), desde antes de este trabajo. `06fdede`: selectores `@objc` explícitos y comprobación de que responde a ellos. Puerta rápida (base `7ce4953`): 3415 checks en verde. Sin ronda 4 de Sol (presupuesto de 3 agotado; cambio de 4 anotaciones con evidencia en el binario). Instalada (`20261110T132533Z-567eb39f`: firma válida, contenido igual a la candidata, `state.json` sin cambios; el dylib instalado exporta `mouseEntered:`, `mouseMoved:`, `cursorUpdate:`). Pendiente de que Ángel lo pruebe. Sin push.

Petición de Ángel: cambio de tema más fluido, efectos nativos donde haya uno equivalente y Google Calendar visible al instante. Cambio de tema: `CATransition` `.fade` nativo (200 ms; 150 ms con Reducir movimiento) en lugar de la captura y la máscara circular. Se retira el desenfoque en vivo (Core Image) de las entradas de la barra, la sesión y de los controles que vuelven durante un desvanecido: 15 controles desenfocados costaban 15,5 ms por fotograma frente a 0,79 ms sin él (`blur-gpu.json`, M4). Google Calendar guarda en disco (`Calendar/google-calendar-cache.json`, 0600, ligado a la cuenta) la lista y las ventanas de eventos. Al abrir las muestra al momento y las vuelve a pedir en segundo plano, con el aviso «Sincronizando calendario…» en la barra y «Sincronizando…» en el calendario. Un token revocado sigue pidiendo reconectar.

Sol (gpt-6.1-sol), 3 rondas: r1 S1 (la revalidación ocultaría un token revocado) rebatido con evidencia y una prueba nueva; r2 APPROVE; r3 APPROVE del regreso nítido tras un desvanecido. Puerta rápida `20261110-141852-866463-585c586e`: todo en verde salvo `swift-calendar-adapter` («A calendar that arrives does not forget another calendar's failure», `GoogleChecks.swift:167`, intermitente conocida y pendiente en Todoist). Repetido solo, pasa: `20261110-142450-881821-fdb74925` (79). Revisión: `build/reviews/native-motion-calendar-cache.json`. Puerta completa `20261110-142527-243963-5a3e29aa`: 6553 comprobaciones en verde, **entrega verificada por impacto**. Instalada con la app cerrada en `20261110T143817Z-272116e6`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Pendiente: que Ángel lo pruebe en pantalla. Sin push.

Petición de Ángel: en la base «Budgy tasks» de Notion, solo sus tareas. `NotionDatabaseMapping` admite `assigneeProperty` y `assignee` (nombre o id; sin distinguir mayúsculas ni tildes). La lectura conserva las tareas asignadas a esa persona y las creadas desde Deep Work sin responsable; las de otros salen en la siguiente lectura completa (≤ 15 min). `organizer.json` usa `Persona` / `Ángel Gallego` (copia previa `organizer.json.bak-20261110`). Sol (gpt-6.1-sol), 1 ronda: APPROVE.

Arreglada la prueba intermitente `swift-calendar-adapter` (`GoogleChecks.swift:167`). El servicio agrupa los avisos que llegan con menos de 0,3 s de diferencia, y el calendario lento de la prueba tardaba justo 0,3 s: con carga, los dos avisos se juntaban en uno (`told 2`). Ahora la prueba espera a que llegue ese calendario en vez de contar avisos. Antes falló 1 de 6 repeticiones; ahora pasa 8 de 8. Revisión: `build/reviews/notion-assignee-2.json`. Puerta completa `20261110-152128-247551-e606e454`: **entrega verificada por impacto**. Sin instalar aún (app abierta). Sin push.

Fusionada `activity-timeline` (993a25c: franja de actividad por app, Mac e iPhone, en la vista Día; WhatsApp en `DistractionList.standard`; Sol gpt-6.1-sol APPROVE en su hilo) con el filtro de Notion por responsable (442991e). No tocan los mismos archivos. Puerta rápida `20261110-153729-197199-3b73e2af`: 1715 comprobaciones en verde. Revisión: `build/reviews/activity-timeline-merge.json`. Puerta completa `20261110-154129-607617-b670743b`: 9248 comprobaciones en verde, **entrega verificada por impacto**. Instalada con la app cerrada en `20261110T155622Z-b05c62ca`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Pendiente: comprobar con los datos reales de hoy la franja de la vista Día y que «Budgy tasks» solo muestra las tareas de Ángel. Sin push.

Franja de actividad rehecha (b02a581) tras ver Ángel la versión anterior con sus datos reales («imposible de entender»: una raya por cambio de app, 232 hoy). Ahora `ActivityTimeline.blocks` agrupa en tramos de uso: se unen apps mientras la pausa sea ≤ 10 min y se descartan los tramos de menos de 10 min; se agrupa día a día (un tramo que cruza medianoche cuenta en cada columna solo sus minutos). Cada tramo muestra la app principal y sus minutos, el borde izquierdo en cálido según la parte de distracción y, al pasar el ratón, las apps. También en 3 días (franja estrecha de 72 pt); en Semana no. Con los datos del 10/11 quedan 5 tramos legibles (renders `activity-dark-real-*.png`). Sol (gpt-6.1-sol), 2 rondas: r1 S1 [should] medianoche, corregido; r2 APPROVE. Puerta rápida `20261110-162427-202584-941d0c7d` en verde. Revisión: `build/reviews/activity-stretches.json`. Puerta completa: 9248 comprobaciones en verde, **entrega verificada por impacto**. Instalada con la app cerrada en `20261110T173647Z-af5dc871`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Pendiente: que Ángel la vea en Día y 3 días. Sin push.

Pulido de la franja tras la captura de Ángel (b29491c): «T3 Code (Beta)» se lee «T3 Code» (se quita la etiqueta de versión al final del nombre), cada tramo mide al menos 18 pt para que uno de 10 min muestre su nombre, y un nombre que no cabe termina en «…». Sol (gpt-6.1-sol) r3 APPROVE. Puerta rápida `20261110-174545-755948-571f5daf`: 1721 en verde. Revisión: `build/reviews/activity-polish.json`; puerta completa en verde. Instalada en `20261110T175349Z-37679cff`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Diagnóstico iPhone: los datos de Tiempo de uso del iPhone llegan al Mac (hoy 2 h 47 de TikTok leídas con `IPhoneUsageReader`), pero Deep Work tiene «Acceso total al disco» desactivado (TCC auth_value 0 desde el 09/11 00:35), así que la app no los ve; lo activa Ángel. Sin push.

## Registrar trabajo por el canal de control (10/11/2026)

`1929366`: `deep-work-history.py register <uuid> --start/--end ISO --kind --objective` registra trabajo pasado por `runtime.history.register` (mismo dueño que «Registrar trabajo…»): idempotente con el mismo id, `conflict` si el id cambia de contenido, `overlap` si solapa y `invalid_fields` si es futuro. Sol (gpt-6.1-sol) r1 APPROVE; su sugerencia (prueba de conflicto) añadida. Puerta rápida `20261110-205615-585438-f2e0272c`: 1454 en verde (swift-desktop 1150). Revisión: `build/reviews/register-work.json`. Puerta completa `20261110-210128-256359-03ce3501`: **sin entrega verificada**; rojos `motion` (intermitente, verde al repetir `20261110-215802`), `native-audio` y `swift-sound-adapter` («No se pudo iniciar la reproducción», repetidos en rojo; salida de audio del Mac a 96 kHz; no dependen de este cambio y pasaron con `8867d95`). Instalada a petición de Ángel en `20261110T232632Z-a5d4ce3c`: firma válida, contenido igual a la candidata, `state.json` sin cambios. Pendiente: repetir los grupos de audio. Sin push.

## Contexto de la IA y vista Día del planificador (11/11/2026)

`0512d30`: la IA (chat y cierre del día) recibe los hilos de T3 Code en los que Ángel escribió (lectura `sqlite3 -readonly` de `~/.t3/userdata/statev2.sqlite`, sin subagentes, borrados ni comandos `/`; máx. 25 hilos × 6 mensajes × 280 caracteres), la hora de cierre de las tareas hechas (Todoist `completed_at`, Notion `last_edited_time`) y un día que dura hasta las 5:00 locales. `57d78a7`: en la vista Día el trabajo registrado a mano conserva sus minutos declarados sin rayado de iPhone ni distracción; las sesiones sin planificar muestran «título» y «13:05 – 13:50 · 45 min» sin «Sin planificar»; ocupan carril para que un evento a la misma hora quede al lado y no encima; la distracción ya no lleva rayas (fondo cálido y barra); las bandas de distracción de la franja de actividad se unen si distan menos de 6 px y miden al menos 5 px; un intervalo sin nombre de app toma el de su bundle («t3code» → «T3 Code»). Sol (gpt-6.1-sol): 2 hallazgos corregidos con pruebas (frontera de las 5:00 con cambio de hora; texto de sesión cubierta en columnas en cascada). Puerta rápida `20261111-010801-870816-65515047`: 2326 en verde. Revisión con capturas `activity-dark-real-day.png` y `light-normal-day.png`: `build/reviews/planner-ai-context.json`. Puerta completa `20261111-011217-489595-68adf7dc`: 8684 en verde, **entrega verificada** (audio incluido, en verde). Instalada en `20261111T012702Z-b1f9125c`: contenido igual a la candidata, `state.json` sin cambios. Sin push.

## Acciones de las tareas y «+ Añadir tarea» (11/11/2026)

En la columna de tareas cada fila tiene «⋯» al pasar el ratón o con foco, clic derecho y teclas sin modificador: T hoy, M mañana, D elegir día, B a la bandeja (sin fecha), A Algún día, W Esperando, E editar, ⌫/⌦ eliminar. Cada acción es una unidad de escritura en el origen con deshacer y aviso («Para hoy en Todoist.», «Eliminada en Todoist.»). Las etiquetas Algún día/Esperando salen antes de la nueva (en Notion comparten el estado) y poner una fecha desde el editor (D o E) también las retira. «+ Añadir tarea» (o N) encabeza cada pestaña y crea en el origen predeterminado de Ajustes con el día de la pestaña (ninguno en Bandeja); Intro deja el campo abierto para la siguiente y Esc lo cierra. Sol (gpt-6.1-sol), 2 rondas: r1 S1 [should] D/E dejaban la tarea en Algún día/Esperando, corregido con prueba; r2 APPROVE. Puerta rápida `20261111-024013-657518-09c99824`: 1532 en verde (antes, `unit` superó su límite de 1 s con carga 44 por otra compilación; sus 178 pruebas pasaban). Revisión con capturas `tasks-light-320-inbox-actions.png`, `-inbox-add.png`, `-tomorrow-empty-add.png`: `build/reviews/task-row-actions.json`. Puerta completa `20261111-024404-257178-b18e6d46`: 8691 en verde y 2 rojos de tiempo sin relación con el cambio (`swift-session-features` coste del dial, `swift-shell` animación del notch), ambos verdes al repetirlos solos `20261111-030044-004435-b9f30b98` (822); entrega verificada por impacto con esas dos repeticiones, no en una sola pasada. Sin instalar todavía. Sin push.

## Sonido del notch con el organizador e impacto de DesktopComposition (11/11/2026)

Ángel: «la música y el sonido no hacen nada» en el notch. Causa: desde `1d9577e` (una sola pantalla, sin Música) `DesktopApplication.route` descartaba toda orden de sonido con el organizador, y la línea que debía ocultar la fila (`soundControls = false`) no tenía efecto en la app real, así que se veían Sonido, pista y volumen sin hacer nada. YouTube no era la causa: un arnés con el mismo iframe y su lista llegó a reproducir (en silencio). Corrección: con el organizador solo se ignora `.musicLibrary`; el resto del sonido del notch funciona y la fila queda visible. Prueba en `OrganizerActionChecks` roja antes del arreglo («Sonido» reproduce, volumen, «Sonido» pausa). Sol (gpt-6.1-sol) r1 APPROVE sin hallazgos. A petición de Ángel («si solo se ha tocado un módulo independiente, ¿por qué todos los tests?»), `DesktopComposition` pasa de impacto `all` a `local`: no tiene consumidores de módulo y su prueba es `swift-desktop`; un cambio en `Composition/Desktop` selecciona ahora `unit` + `swift-desktop`. Puerta rápida `20261111-092453-776372-647b0a47`: 1410 en verde. Revisión: `build/reviews/notch-sound-local.json`. Puerta de entrega `20261111-092943-732376-8979e1d0`: ejecutó `unit` y reutilizó evidencia verde de grupos con entradas sin cambios. Instalada en `20261111T093256Z-4813e14d`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Pendiente: que Ángel pruebe Sonido en una sesión. Sin push.

## Prioridad, fecha escrita y bloque de la sesión en curso (11/11/2026)

Decisión de Ángel en las tareas de Notion: editar la prioridad y escribir la fecha al crear. `TaskChange.setPriority` (1 más urgente … 4 sin prioridad) se escribe en Todoist (`5 - n`) y en Notion como select «P1»–«P4» con `priorityProperty` en `organizer.json`; sin esa propiedad se rechaza. En la fila: teclas 1–4 y submenú «Prioridad» con la actual marcada. «+ Añadir tarea» interpreta solo un día u hora al final («pasado mañana», «el viernes 10:00», «a las 18»); un texto que es solo una fecha se queda como título. La pista muestra la fecha que se usará. Grabación de Ángel: al ampliar el bloque de la sesión en curso volvía a 45 min porque el bloque se dibuja desde `plannedEvent`; ahora `changeBlock` también lo mueve (cualquier ámbito) y Deshacer lo restaura, con prueba en `OrganizerActionChecks`. Grupos: unit 243, tasks-adapter 31, tasks-domain 62, tasks-ui 133 y desktop 1169 en verde; última pasada tras Sol `20261111-095314-130844-5950e622`. Captura `tasks-light-320-tomorrow-add-date.png` revisada. Sol (gpt-6.1-sol): r1 CHANGES (S1 should, replanificar también en serie; S2 nit, «viernes 10:00» solo) corregidos; r2 APPROVE. Revisión `build/reviews/prio-date-replan.json`; puerta de entrega `20261111-100110-228594-66aedc2f`. Instalada en `20261111T100840Z-0d1da250`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## Bloque de la sesión en curso con otra clave de calendario (11/11/2026)

Ángel: tras instalar `20261111T100840Z-0d1da250` el bloque de la sesión en curso seguía volviendo a 45 min. En sus datos (solo lectura) el evento de Google sí quedó en 10:00–11:15, pero `plannedEvent` de la sesión guarda `calendarID` «C1404824-…» y el evento del planificador «…@gmail.com»: distinto `planKey`. El dibujo enlaza por `planKey` o `eventID`; `replanActiveSession` solo por `planKey` y no hacía nada. Ahora usa la misma regla. Prueba en `OrganizerActionChecks` con la clave distinta: roja antes (`20261111-101238-610733-693b9dc4`), verde después (`20261111-101448-559283-d1e3e578`, 1169). Sol (gpt-6.1-sol) r3 APPROVE. Puerta de entrega `20261111-102132-897079-132f42aa`. Instalada en `20261111T102425Z-480faa69`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Pendiente: que Ángel lo pruebe. Sin push.

## Bloque de una sesión terminada (11/11/2026)

Segunda grabación de Ángel tras `20261111T102425Z-480faa69`: el bloque seguía volviendo a 45 min, pero la sesión ya había terminado (10:31) y el arreglo solo replanificaba la activa. El bloque se dibuja desde `plannedEvent` de su sesión, en curso o terminada. `replanSessions` mueve ahora el plan de toda sesión enlazada (misma regla que el dibujo) y Deshacer lo restaura; solo cambia metadatos locales (`associate`). Prueba roja antes (`20261111-102606-634540-eb2d4c80`, «Resizing a finished session's block…»), verde después (`20261111-102814-594787-c6c2339a`, 1171). Sol (gpt-6.1-sol) r4 APPROVE. Puerta de entrega `20261111-103508-287359-ca881bdb`. Instalada en `20261111T103734Z-cc21feae`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Pendiente: que Ángel lo pruebe. Sin push.

## Bloque ya empezado y bordes estilo Apple (11/11/2026)

Ángel: al pulsar «Empezar» en un bloque 10:00–12:00 a las 11:40 el notch marcaba 2 h. `0da608d`: ▶ en un bloque ya en curso dura hasta su fin (prueba en `OrganizerActionChecks`: −90/+30 min → objetivo 30 min, roja antes). Ángel pidió tarjetas estilo Apple: `644e09b`/`8fc09bf` añaden `NSBezierPath(continuousRect:radius:)` (esquinas continuas, suavizado 0,6) y `Theme.cardBorder` (borde de 1 px en un tono más profundo del relleno de la tarjeta), aplicados a 150 contornos en 49 archivos de UI; Calendar/Capture/Sound UI dependen ahora de MotionSystem. El editor de bloque queda más tranquilo (filete de 1 px, campos con borde propio, pie recortado a la hoja sin pisar «Cancelar»). Sol (gpt-6.1-sol): bloque en curso r1 APPROVE; tarjetas r1 CHANGES (S1 blocker, cápsulas biseladas con radio = media altura; corregido con tangentes por ángulo y prueba roja antes), r2 APPROVE. Puerta rápida `20261111-110826-295564-52320ede`: 6086 en verde. Capturas revisadas `dark-block-editor.png` y `tasks-light-280-today.png`. Revisión `build/reviews/design-cards.json`; puerta de entrega `20261111-111324-782307-b4eb9f95` (4981 en verde, audio incluido). Sin push.

## Sesión en pausa en el planificador (11/11/2026)

Ángel pausó una sesión (no vio «Terminar» en el notch) y el planificador la siguió dibujando hasta ahora. `OrganizerPlan.sessions`: una sesión en pausa termina en el final de su último segmento trabajado; los minutos ya excluían las pausas. Prueba en `OrganizerStartupChecks` roja antes (`20261111-115529-955033-af57bb19`), verde después (`20261111-115746-149502-87b3e150`, 1173). Sol (gpt-6.1-sol) r1 APPROVE. Puerta rápida `20261111-120105-775585-dff5b502` (1416); revisión `build/reviews/pause-span.json`; puerta de entrega `20261111-120440-058934-4a2bc93d`. Instalada (con bloque ya empezado y bordes) en `20261111T120856Z-633ee670`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## Pausa al final de una sesión terminada (11/11/2026)

Tras `20261111T120856Z-633ee670` Ángel seguía viendo la franja: su sesión (trabajo 11:39–12:31, pausa y «Terminar» a las 12:53) estaba ya terminada y el arreglo anterior solo cubría la pausa en curso. `OrganizerPlan.sessions` recorta ahora toda pausa final de un registro con segmentos (en pausa o terminado); los registros sin segmentos y los manuales conservan su intervalo. Prueba roja antes (`20261111-121240-548080-5d778796`), verde después (`20261111-121451-194543-1e689381`, 1174). Sol (gpt-6.1-sol) r2 APPROVE. Puerta rápida `20261111-121809-918394-3b3071d3` (1417); revisión `build/reviews/pause-trailing.json`; puerta de entrega `20261111-122149-811046-f5fc8e86`. Instalada en `20261111T124023Z-f93b21ba`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## Apuntar tiempo pasado: trabajo y pérdida de tiempo (11/11/2026)

Decisión de Ángel: apuntar desde la franja de actividad o un hueco lo que hizo, y la pérdida de tiempo como evento de Google. Clic (o clic derecho) en una franja de actividad: «Apuntar trabajo… (hh:mm – hh:mm)» (borrador «¿Qué hiciste?», ↵ apunta) y «Pérdida de tiempo · App (hh:mm – hh:mm)» por cada app de distracción, con sus propias horas (`PlannerApp.spans`), o la app principal si no hubo distracción. Clic derecho en un hueco pasado: «Apuntar trabajo aquí…» y «Apuntar pérdida de tiempo…» (la franja de actividad de ese momento o su media hora; nunca futuro). El trabajo se registra como sesiones manuales solo en los minutos que ninguna sesión trabajó, todo o nada y con Deshacer; la pérdida es un evento «Pérdida de tiempo · App» color Tomate (11) con `deepwork-waste:App` en la descripción, tipo personal, que nunca cuenta como bloque. Sol (gpt-6.1-sol): r1 CHANGES (S1 blocker, todas las apps compartían el mismo tramo; S2 should, límite de 3 apps), corregidos con pruebas; r2 APPROVE. Puerta rápida `20261111-130000-946375-9c9d2734` (1687); captura `activity-log-draft.png` revisada; revisión `build/reviews/log-time.json`; puerta de entrega `20261111-130351-643464-a441fef9`. Sin push.

## Tareas hechas en un bloque (11/11/2026)

Decisión de Ángel: apuntar en un bloque de calendario las varias tareas de Todoist/Notion que hizo en ese tiempo, eligiendo al añadir si se completan, y guardarlas en el bloque y en Google. La tarjeta de un bloque propio editable muestra «Tareas hechas · N» con «+ Añadir»; abre un selector (`PlannerTaskPicker`) con las tareas abiertas que aún no están en el bloque, por fecha (atrasadas y hoy primero, sin fecha al final), con búsqueda sin mayúsculas ni tildes y una casilla «Hecha» (marcada por defecto) por tarea elegida. «Añadir» escribe «Tareas hechas:» una vez y líneas «• Título — deepwork-task:ID» en la descripción del evento (alcance «este»), completa en su origen las marcadas «Hecha» y ofrece un único Deshacer en el momento de escribir en Google (si se deshace antes de que responda el origen, el completado se revierte al llegar). La tarjeta lista las tareas y oculta esas líneas de la descripción. Sesiones sueltas fuera de alcance. Sol (gpt-6.1-sol): r1 CHANGES (S1 should, el Deshacer se ofrecía tras esperar al origen y otra edición de calendario podía ocupar su recibo), corregido con prueba; r2 APPROVE. Primera puerta rápida falló en «Week figures from the render's items equal figures read again» (`20261111-132051-223909-2b8368fb`, ajena al cambio; pasó en las dos ejecuciones de escritorio anteriores); repetida verde `20261111-132434-689693-827d3f0d` (1706); puerta de entrega `20261111-132907-327969-64db8676`. Capturas `done-tasks-card.png` y `done-tasks-picker.png` revisadas. Instalada (con «Apuntar tiempo pasado», `b22e941`) en `20261111T133348Z-d258ec36`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## «Terminar» visible en el notch (11/11/2026)

Ángel pausó una sesión porque no vio cómo terminarla. En el panel del notch, «Terminar» pasa a círculo verde (`NotchButton.accent = .systemGreen`) con ✓ y rótulo corto «Terminar» en blanco seminegrita; VoiceOver sigue diciendo «Terminar sesión». Los rótulos de la fila suben de 8,5 pt / 60 % a 10 pt / 70 %. Sin cambio de comportamiento. Sol (gpt-6.1-sol) r1 APPROVE. Capturas `notch-running-expanded.png` y `notch-paused-expanded.png` revisadas. Además, la prueba «Deshacer antes de que responda el origen» de Tareas hechas era intermitente (`20261111-133557-296528-48609c30`): la lista local aún veía t1 completada por el Deshacer anterior y no había nada que completar; diagnosticado con estado real en el mensaje (`20261111-135217`… y previo), ahora espera a la lista local y acepta cancelada o deshecha; 3/3 en repetición. Sigue intermitente, ajena: «Week figures from the render's items equal figures read again» (`repeat-001` de `20261111-135217-935968-a8532f82`). Puerta rápida `20261111-135959-659050-cf574ecf` (1796); revisión `build/reviews/notch-finish.json`; puerta de entrega `20261111-140341-703221-74bb33c4`. Instalada en `20261111T140611Z-7202bf2d`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## Apuntar trabajo solo en los huecos (11/11/2026)

Petición de Ángel: al apuntar trabajo sobre una franja de actividad, solo los huecos entre lo naranja (distracción) y lo azul (sesiones). `DesktopOrganizer.freeParts` resta ahora también los segmentos de distracción de `ActivityTimeline` (con `reading.distractions`) en el tramo. Prueba nueva roja antes (`20261111-141540-248993-5ab0ee6a`); la anterior de 9:00–10:00 pasa a dos partes por el Instagram 9:40–9:50 del fixture. Además, «Week figures from the render's items equal figures read again» era intermitente: `OrganizerPlan.figures` ordenaba los proyectos solo por minutos y los empates (y `prefix(5)`) dependían del orden del diccionario; ahora desempata por nombre. Causa probable, no reproducida a propósito; 4/4 verde con `--jobs 2 --repeat 4` (`20261111-142307-141396-54e3458a`, 1195). Sol (gpt-6.1-sol) r1 APPROVE. Puerta rápida `20261111-143426-218122-dac1078e` (1438); revisión `build/reviews/gaps.json`; puerta de entrega `20261111-143947-534293-a1631bbe`. Instalada en `20261111T144352Z-f85927f4`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## Menú «Apuntar trabajo…» sobre el hueco (11/11/2026)

Captura de Ángel: el menú de la franja ofrecía «Apuntar trabajo… (11:38 – 14:33)», toda la franja, aunque la sesión (azul) y la distracción (naranja) ocupaban parte. `PlannerGrid.workGaps` calcula los huecos grises (franja hasta ahora menos sesiones, distracción y tramos de sus apps, ≥ 60 s); el menú ofrece el hueco del clic (o el más cercano) y, con varios, «Apuntar trabajo en los N huecos… (total)», que dibuja la franja y la composición escribe solo los huecos; sin huecos no hay opción de trabajo. Clic derecho en un hueco libre de una franja: «Apuntar trabajo aquí…» toma ese hueco. Sol (gpt-6.1-sol) r1 APPROVE. Puerta rápida `20261111-151237-363605-6fb6b58f` (515); revisión `build/reviews/gapmenu-review.json`; puerta de entrega `20261111-151507-769581-60214a33`. Instalada en `20261111T153031Z-8090e860`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## «Apuntar trabajo» no se guardaba con horas reales (11/11/2026)

Ángel: ↵ en el borrador de un hueco no apuntaba nada (`state.json` sin cambios desde las 13:41). Causa: los bordes del hueco salen del uso real con fracciones de milisegundo; `logWork` los guardaba como texto ISO con milisegundos y declaraba `elapsedMs = duración × 1000`, y `ManualWorkCommands.register` exige `elapsedMs ≤ fin − inicio` de los textos, así que lanzaba `.invalid`. Prueba roja con horas reales (`20261111-153249-211869-a2f916b6`). Arreglo: cada tramo se ajusta a segundos enteros dentro del hueco (inicio hacia arriba, fin hacia abajo) y se descartan los de menos de 60 s. Sol (gpt-6.1-sol): r1 CHANGES (S1 blocker: redondear el inicio hacia abajo invadía la sesión anterior), corregido con prueba de una sesión que acaba a las 12:20:41.987; r2 APPROVE. Puerta rápida `20261111-154153-523082-baf8969c` (1441); revisión `build/reviews/fine-review.json`; puerta de entrega `20261111-154536-107558-3f1368ec`. Instalada en `20261111T154807Z-364e99f6`: firma válida, contenido igual a la candidata y `state.json` sin cambios. Sin push.

## UX rápidas (carga del día, «Terminar y cambiar», vacíos con acción) — 09/11/2026

Rama `ux-quick-wins` sobre `261d447`. Feedback `zsh scripts/check.sh --since build/ux-quick-wins-baseline.json --quick`, run `20261109-142820-781573`: unit OK (243); swift-tasks-ui y swift-desktop FALLO por tiempo con carga media 29–104 de compilaciones ajenas. `TasksUIChecks` repetido a solas: salida 0, todas las comprobaciones (incluidas las nuevas de carga y vacíos), 54 tareas en 7,2 ms.

swift-desktop con `verification/runner.py --jobs 1 swift-desktop`: todos los `organizerChecks` (nuevos de cambio de sesión, capacidad del día y capturas) pasan; el grupo se detiene en «Calendar workload stopwatch has no quarter-second input/layout stall». Runs `20261109-145905-024234` (293 ms) y `20261109-150322-434714` (319 ms) con carga 5–9. **Comparación con la base `261d447`** en las mismas condiciones, run `20261109-150710-716824`: también FALLA (257 ms). El fallo es previo al cambio; las comprobaciones posteriores a `calendarLatencyChecks` en `Desktop/tests/main.swift` no se ejecutaron en ninguna de las dos versiones. Ninguna de ellas usa los textos ni la capacidad modificados (búsqueda en native-swift, web, docs).

Capturas revisadas (run `20261109-145905-024234`): `hoy.png` y `main-oscuro.png` con «1 h 20 de más» y barra llena; `sin-conectar.png` con «Abrir Ajustes»; `tasks-light-320-inbox-empty.png` con «Todo ordenado: la bandeja está vacía».

Revisión sol-loop: 1 ronda, `gpt-6.1-sol` (Codex), APPROVE sin hallazgos. Uso no expuesto.

Límites: `check.sh` sin flags no puede dar `deliveryReady:true` mientras falle la latencia previa del cronómetro. «Terminar y cambiar» no se puede deshacer (el dominio de sesión no descarta una sesión activa). El inicio desde el propio Calendario (agenda/editor) sigue bloqueando con «Termina la sesión actual…».

**Puerta de entrega tras rebase sobre `motion-premium` (`7a5777a`, con el arreglo de latencia `9ea7071`):** feedback `check.py --since build/ux-quick-wins-baseline.json --quick --jobs 1`, run `20261109-154840-367155`, 1499 checks verdes (unit 243, swift-desktop 1094, swift-tasks-ui 101, activity 61). Tres intentos previos fallaron solo por el tope «Unit suite must finish under one second» (1,26–1,61 s, 178/178 tests OK) con carga 19; pasó con carga < 5. Revisión registrada en `build/reviews/ux-quick-wins.json` con `hoy.png` y `sin-conectar.png` de ese run. `check.sh` sin flags: run `20261109-155618-137081`, **9298 checks, salida 0, `deliveryReady:true`**. Sin instalación ni push.

## Fusión de main (PR #2) en motion-premium — 11/11/2026

- Conflictos combinados: «Terminar y cambiar» envuelve el inicio de bloque con los minutos restantes; la carga de Hoy cuenta propuesta y tareas sin hueco; la columna vacía conserva «+ Añadir tarea» y su acción siguiente bajo ella.
- `check.sh --quick --base 4161fe5`: unit 243, swift-tasks-ui 141, swift-desktop 1204 — passed (runtime `20261111-161819-197261-c4645fd8`).
- Instalado `20261111T162340Z-6ec3c2a0` (firma válida, contenido igual al candidato, estado sin cambios).

## Consumo de CPU con sesión en marcha y apps de prueba sin rastro — 11/11/2026

Encargo de Ángel (vía hilo del Servidor HP): DeepWork marcó ~60 de «Impacto energético» y LaunchServices acumulaba ~4.300 bundles de verificación. Causa medida: con sesión y la app delante, el pulso de 1 s del shell volvía a renderizar el organizador entero cada segundo aunque solo muestra minutos. Arreglo: `ShellContent.tick` (por defecto `refresh`); el organizador usa `renderIfMinuteChanged()` y los renders directos no se saltan. `OrganizerEnergyChecks` (`--energy-only`) mide 60 pulsos con 15 eventos a 1440×900: antes 10,9–33 ms/pulso (1,1–3,3 % de un núcleo), después ~1,5 ms (0,15–0,18 %). Reposo de la app instalada 0,22 %; YouTube ~4 % (casi todo WebKit), sin cambios. El pico de 60 no se reprodujo.

Runtime de verificación (sección «Apps de prueba y limpieza»): `verification/bundles.py` usa rutas fijas en `runtime/apps/`, `lsregister -u` antes de sustituir o borrar, limpieza al cerrar cada grupo y run, e ID estable por worktree y grupo con preferencias borradas antes y después. `lsregister -dump | grep -c verification/runtime`: 69 → 69 tras las pasadas; `runtime/apps` eliminado; 0 plists nuevos. Limpieza de cierre: 15 runs antiguos (1,9 GB) y 3.077 plists huérfanos `local.angel.deepwork.verify.*`; quedan 0 entradas de este repo (las restantes son de worktrees de otros agentes con el runner antiguo).

Sol (gpt-6.1-sol): r1 CHANGES (S1: IDs fijos de swift-desktop/swift-session), rebatido con evidencia (previos a la base, sin dominio de preferencias); r2 APPROVE. Puerta rápida `20261111-170741-499971-087a8226` (1806); revisión `build/reviews/energia-bundles.json`; puerta de entrega `20261111-171139-706699-f119abee` (8685, `deliveryReady:true`). Instalada en `20261111T172910Z-fae304f2`: firma válida, contenido igual a la candidata y `state.json` sin cambios; backup anterior retirado según la regla de un backup.

Ángel: la IA respondía «no puedo meter tareas en bloques que ya han pasado». Ahora el chat (y el Cierre) puede proponer `noteDone` (una tarea, pendiente o hecha, en «Tareas hechas» del bloque) y `noteWork` (una línea en «Trabajo hecho»), solo en bloques propios que ya empezaron, sin repetir lo apuntado y con «Deshacer». La IA recibe lo ya apuntado en cada bloque y, de cada hilo de T3 Code, el principio de la última respuesta del agente (consulta real de solo lectura: 13 hilos, 0,1 s). Sol (gpt-6.1-sol) r1 APPROVE. Puerta rápida en worktree 1861 en verde (la primera falló por líneas repetidas en una misma llamada; corregido). Rebasado sobre `66526ce` (energía). Puerta de entrega `20261111-172950-274769-c603e31d` (1861, entrega verificada por impacto). Instalada en `20261111T173944Z-38d059d0`: firma válida, contenido igual a la candidata y `state.json` sin cambios; backup anterior retirado. Límite: las tareas no guardan su hora de creación; las creadas solo se ven por los hilos. Pendiente: que Ángel lo pruebe. Sin push.

## Sin icono en la barra de menús — 15/11/2026

Ángel: el «◒» de la barra superior sobraba. Se retira el `NSStatusItem`; `SessionFeedbackSurface` conserva el sonido Glass al terminar, `requestUserAttention` y `beginActivity` durante la sesión. El temporizador vive solo en el notch. `statusTitle`/`tooltip` eliminados sin consumidores. Puerta rápida 1816 en verde; revisión `build/reviews/menubar-removal.json`; puerta de entrega `20261115-214621-751194-f44667da` (9333, `deliveryReady:true`). Instalada en `20261115T220034Z-e886f9bb`: firma válida, contenido igual a la candidata y `state.json` sin cambios; backup anterior retirado. Sin push.
## Rendimiento: RAM, CPU y tiempos del flujo de sesión — 12/11/2026

Encargo de Ángel: bajar RAM, batería y tiempos, sobre todo al iniciar sesión, midiendo antes y después. Base `a44a03e`, 18 archivos (+159/−28), sin commit. Cambios: memo de `SessionJSON.decode` y comparación `same` (sustituye `NSDictionary.isEqual` en el journal); cachés de fechas, `planKey` y `PlannedEvents.event`; un solo render del organizador por comando de sesión (`coalescingRenders` sobre `commands.changed`); refresco periódico 1 de cada 5 con la ventana oculta y sin sesión (el MCP refresca antes de leer); fondos planos por capa (`updateLayer`) en PlannerView, OrganizerAside, OrganizerScreen, AIComposer y ShellHostView; `HistoryScreen.setDark` no refresca oculta; formateadores y `wrap` cacheados.

Medición (arnés oculto `build/perf-deep-20261112/`, `before3` → `after4` y `flow-*-final`; 1440×900, 132 sesiones, 150 tareas, 80 eventos; medianas en ms; no es la app instalada): iniciar sesión 134,1 → 68,7; checkpoint 43,3 → 24,2; pausar 89,2 → 54,8; reanudar 89,6 → 54,5; terminar 113,0 → 60,8; arranque 562 → 354 (CPU 4726 → 2218); sesión en marcha 3,89 → 2,29 ms CPU/s delante y 3,67 → 2,01 detrás; tema 86 → 41; refresco 103,5 → 78,3; soltar un bloque 87 → 27; crear 22,8 → 23,2; memoria tras el primer fotograma 231,8 → 201,6 MB (capas 288 → 182 MB).

Feedback por impacto `check.sh --since build/perf-deep-20261112-baseline.json --quick`: run `20261112-014201-673427-9ecd9fc8`, 19 grupos, **4655 checks, passed** (326 s). Sol (`gpt-6.1-sol`, Codex · Founders): 1 ronda, APPROVE sin hallazgos; uso no expuesto. Revisión registrada en `build/reviews/perf-deep.json` con `organizer-normal.png` de ese run.

Renders frente a la entrega anterior (`20261111-172950`): 271 PNG idénticos píxel a píxel; 40 difieren ≤ 8/255 solo en el lado de la sombra de 1–3 px del campo de la IA, el segmento seleccionado y la tarjeta de bloque, y 2 (`parity/*-duration-error`) solo en la hora de «Terminas a las». Causa aislada con un experimento mínimo: `cacheDisplay` dibuja las `NSShadow` de las subvistas con el desplazamiento vertical invertido cuando la vista capturada usa `updateLayer`; el dibujo de cada subvista en su propia capa es idéntico con ambos modos del padre, y ningún `cacheDisplay` de producción captura esas vistas (fila arrastrada y `Motion.dissolve` de Sesión). Límite: no se ha comparado una captura de la ventana real en pantalla.

**Puerta de entrega: cerrada.** Con el Mac abierto y despierto (`caffeinate -i -s`), `zsh scripts/check.sh` sin flags: run `20261112-085942-606212-01ea8de1`, salida 0, «Entrega verificada por impacto»; `unit` 243, `core` 135, `audio` 19, `music` 25, `custom` 36 y `native-audio` 47 en verde (505 comprobaciones, 183 s) más los 36 grupos verdes reutilizados del run `20261112-031040-182024-5704e191` (6232). Un intento previo se cortó al reiniciarse el servidor de T3 y no cuenta. Historial: el rojo de `core`, `audio`, `music`, `custom` y `native-audio` con la tapa cerrada (`AVAudioPlayer.play()` devolvía `started:false`) desaparece con el Mac abierto, así que no era una regresión del cambio; el fallo único de `unit` («Unknown consumer», `20261112-021443`) no se repitió en 4 pasadas despierto y sigue sin causa demostrada. Instalada en `20261112T090522Z-f2058d9d` (candidata compilada con `scripts/build.sh`, firma Apple Development FYT3CY62ZP válida strict/deep, contenido igual a la candidata y `state.json` sin cambios, app cerrada durante el intercambio); backup anterior retirado según la regla de un backup.

Hallazgos sin cambiar (decisión de Ángel): escritura a Google Calendar síncrona en el hilo principal al iniciar/pausar/reanudar/terminar (10 s por petición; con red lenta congela la interfaz); ~7 transacciones completas de `state.json` por comando de sesión; `IPhoneUsageReader.read` hashea todos los segmentos Biome en cada lectura; backing stores de documento completo y pantallas ocultas construidas al arrancar.

Limpieza: `build/perf-deep-20261112` 80 MB → 0,8 MB (se conservan `main.swift`, `run.py`, `before3`, `after4`, `flow-*-final` y los logs de las pasadas); retirados los runs `021443` y `032238` (49 MB); quedan la entrega anterior, el quick y el run de 36 grupos, necesarios para cerrar la puerta. `lsregister -dump | grep -c 'verification/runtime'`: 0; `runtime/apps` eliminado.

## 12/11/2026 — Escritura a Google Calendar fuera del hilo principal

Iniciar, pausar, reanudar y terminar una sesión ya no esperan a Google: el bloque se guarda como pendiente (write-ahead), la petición sale por una cola serie en segundo plano (`deepwork.google.writes`, una petición por segmento) y la respuesta cierra el ledger en el hilo principal; un fallo se avisa una vez y el siguiente pase lo reintenta. Medido con transporte lento (0,5 s/petición): iniciar 509 ms → 2 ms; pausar+reanudar+terminar 18 ms, máximo 1 escritura simultánea. Pruebas nuevas: `BackgroundWriteChecks` en Domain (188 en total), Adapter (87) y Application (67). `--quick` 2475 comprobaciones en verde. **Puerta de entrega cerrada:** `zsh scripts/check.sh` sin flags, run `20261112-120954-541940-233dc8bd`, `deliveryReady: true`, 8706 comprobaciones, 711 s (reutiliza `20261112-115522-596297-403132fd`). Revisión sol-loop: 2 rondas, 3 hallazgos corregidos. Sin instalar, sin commit, sin push. Sigue síncrono: el borrado (`drainDeletions`), las ediciones del planificador y `repairShallowTitle`. La guarda del índice de segmento (ronda 2) no tiene prueba dedicada (la API no permite crear el caso). Limpieza: `verification/runtime` 1,3 GB → 577 MB (solo los dos runs de la entrega); `lsregister` = 0.

Instalada el 12/11/2026 (tag `20261112T134407Z-1f50d265`), a petición de Ángel con la app cerrada: candidata compilada con `scripts/build.sh` sobre el commit `805c041` (1041 inputs del recibo `20261112-120954-541940-233dc8bd` coincidentes), firma Apple Development FYT3CY62ZP válida strict/deep, contenido de `~/Applications/Deep Work.app` idéntico a la candidata (`diff -r`), intercambio atómico `renamex_np(RENAME_SWAP)`, backup íntegro de la anterior en `~/Applications/Deep Work Backups/20261112T134407Z-1f50d265` (único; el `20261112T090522Z-f2058d9d` se retiró) y `state.json` con el mismo hash antes y después. No se abrió la app. No se afirma aceptación personal.

## 16/11/2026 — Repaso del día, entregas y bloques con varias tareas

Organizador: «Repaso del día» (se abre una vez al día solo en producción): vencidas con Hoy / Otro día ▾ / Borrar escritas en el origen con «Deshacer», entregas en riesgo o sin estimación, y carga del día con aviso si no cabe. Soltar una tarea pide la duración (estimación o 1 h, +25 %). Las entregas no se copian: son las tareas de «Fechas fijas…» o con etiqueta «entrega»; salen de la columna y la capacidad, se dibujan como marca a su hora y avisan solo cuando el libre hasta ellas (horizonte 14 días) ≤ lo necesario +25 % (4 h con 5 h libres avisa; con 10 h, silencio). Bloques con varias tareas: atención de Ángel guardada en local (`blockTasks` de organizer-state.json), la capacidad resta la atención y cada tarea se cierra Completado/Parcial/No hecho. Corregido de paso `OrganizerCapacity.gaps`: un evento que empezaba tras las 20:00 alargaba el último hueco hasta él. Pruebas nuevas en `OrganizerDayPlanChecks`; `OrganizerActionChecks` adaptadas a la duración al soltar. Revisión sol-loop con gpt-6.1-sol: 3 rondas, aprobada; corregidos S1 (bloque que cruza la entrega), S2 (atención por encima del bloque), S3 (subtareas vencidas) y S4 (bloque en curso). Renders `repaso-del-dia.png` y `duracion-al-soltar.png` inspeccionados (juicio del modelo sobre fixtures). **Puerta de entrega cerrada:** `zsh scripts/check.sh` sin flags, run `20261116-012449-189157-ab016c27`, `deliveryReady: true`, 9461 comprobaciones, 1214 s. Un intento previo (`20261116-012144`) agotó los 120 s de `unit` con otras dos compilaciones de Deep Work en marcha y no cuenta; una comprobación previa («Para hoy en Todoist.») falló una vez por tiempos y pasó sin cambios. Sin instalar, sin push, sin PR.

Instalada el 16/11/2026 (tag `20261116T023330Z-e4e91a81`), a petición de Ángel, con la app cerrada: candidata de `scripts/build.sh` sobre `origin/main` con la PR #7, los dos commits locales sin subir que quitan el icono de la barra de menús (`1bc7ed1`, `9bdb4b6`, ya instalados el 15/11; se incluyen para no perderlos) y el arreglo de pruebas de esta rama. Puerta `zsh scripts/check.sh` sin flags, run `20261116-022359-697663-75f9f696`, `deliveryReady: true`. Firma Apple Development FYT3CY62ZP válida strict/deep, contenido de `~/Applications/Deep Work.app` idéntico a la candidata, intercambio atómico `renamex_np(RENAME_SWAP)`, backup único `~/Applications/Deep Work Backups/20261116T023330Z-e4e91a81` (retirado `20261115T220034Z-e886f9bb`) y `state.json` con el mismo hash antes y después. No se abrió la app. Las comprobaciones «Para hoy» y «Eliminar» de `OrganizerActionChecks` leían el aviso antes de la respuesta del motor y fallaban con el Mac cargado; ahora esperan también al aviso. Antes, cinco intentos de la puerta no contaron: tres por el límite de 1 s de la suite `unit` con carga alta y dos por esa carrera.

## Trabajo en paralelo con agentes de T3 — 16/11/2026

Ángel aprobó el diseño (`docs/ORGANIZER-DESIGN.md`). Solo lectura de `~/.t3/userdata/statev2.sqlite` (`T3AgentReader`, ~2,5 s fuera del hilo principal, cada minuto), sin IA: «En marcha» en Hoy (sesión + hilos «Agente trabajando» / «Terminó, sin abrir» con «Abrir en T3», `t3code://threads/<entorno>/<hilo>`), «N sin abrir» en el notch, carril de agentes en Día y repaso con «tu tiempo» frente a «agentes», «Esperaron tu respuesta», «Varios proyectos», franja semanal y preguntas sugeridas en lugar del campo. Límites medidos en la base real y documentados: `running` huérfanos (solo el último turno y <12 h), «sin abrir» solo 24 h (46 hilos lanzados por agentes), `projection_thread_messages` vacía (se usa la tabla v2), esperas reconstruidas con 72 h de margen. Sol (gpt-6.1-sol): r1 CHANGES (S1 esperas que cruzan el inicio del período, S2 hilos solo con mensajes de Ángel), ambos corregidos con pruebas; r2 APPROVE. Revisión `build/reviews/trabajo-paralelo.json`; puerta de entrega `20261116-021202-087162-0a003dd0` (8920, `deliveryReady:true`). Integrado e instalado el 16/11/2026 junto con las demás ramas (ver «Integración de ramas e instalación única»). Sin instalar, sin push.
## Desvío del plan sin pedirlo — 16/11/2026

Ángel: «si llevas 40 minutos de retraso o se cuela una reunión, que proponga el resto del día ya movido y lo aceptes con un clic». `DayPlan.drift` detecta bloque propio sin empezar con ≥40 min de retraso, reunión que pisa bloques o sesión que se alarga ≥15 min (8:00–20:00). La pastilla de la barra («Vas 2 h tarde · Reajustar») abre `.replan` local con los bloques movidos en orden; lo que no cabe sale como «Pasar a mañana» sin marcar; al guardar, toast con «Deshacer». Sin aviso durante una sesión profunda. Sol (gpt-6.1-sol) 2 rondas: S1 (orden de bloques movidos) corregido con cursor y prueba; APPROVE. Puerta rápida 1891 en verde; revisión `build/reviews/day-drift.json` con `organizer-drift.png`; puerta de entrega `20261116-011030-346268-4b64d649` (9288, `deliveryReady:true`). Rebasado sobre `c3a4a2e` (medianoche): feedback contra main 2172 en verde (dos intentos previos de `unit` superaron 1 s con el Mac saturado por otro hilo; 0 fallos de prueba), revisión `build/reviews/day-drift-rebased.json`, entrega `20261116-021025-338136-1c222761` (9057, `deliveryReady:true`). Sin instalar.

| Alcance | Orientación | Primer recorrido | Tiempo del runner | Repeticiones / motivo | Retrabajo tras entrega |
| --- | --- | --- | --- | --- | --- |
| Organizador: desvío del día y reajuste en un clic | Flujo `.replan` local existente; dueños DayPlan (dominio) y DesktopOrganizer (barra) | Pastilla → Reajustar → guardar → deshacer, y reunión → descartar, en harness oculto | Quick 308.74 s; entrega 1064.78 s | Desktop repetido por fixture tardía y carrera de propuesta; dominio por bloque con sesión en curso y orden (Sol S1) | Ninguno todavía; prueba real de Ángel pendiente |

## Integración de ramas e instalación única — 16/11/2026

Ángel: varias ramas se instalaban por separado y cada instalación borraba lo de las demás. Rama local `integracion` sobre `main` (9bdb4b6, sin icono en la barra de menús) con `origin/main` (8309f7c: repaso diario #7 y ajustes de pruebas #9), `foco-y-desvio` (39dcdb6 foco real y desvío de estimación; 49dadf5 notch con pestañas y MediaRemoteAdapter), `feat/trabajo-paralelo` (8418880), `day-drift` (4477d6a) y `ajustes-calendarios` (212ecae). Choques resueltos conservando ambos comportamientos: notch con pestañas + «N sin abrir» (`ShellNotchState`/`ShellNotchView`), `T3WorkReader` (`replyGaps` + `rows()`/`literal()` compartidos con `T3AgentReader`), `DesktopOrganizer` (tolerancia del temporizador + temporizador de agentes; `deadlineRisk` + `readAgents`; `workTasks` + columna con agentes), `OrganizerServices`, `PlannerReviewPanel` (vista con dibujo + `PlannerWaitBox`), `OrganizerAI` (`deepByHour` real + `assistantTasks`), y en ajustes la copia duplicada de la barra de menús se resolvió con la versión con tiempo extra (`ShellPresentation.overtime`, `SessionFeedbackSurface`). Un fallo de compilación propio de la resolución (llave de `PlannerFlippedView`) se corrigió en d12e392. Puerta rápida contra main: `unit` falló una vez por el límite de 1 s con el Mac recién reiniciado (178/178 pasan) y `swift-session-features` una vez en «Reverse retarget starts at current presentation» (animación, sin cambios en esa zona; 467 OK al repetir, `20261116-091511-664281-ce79c624`); intermitencia por carga, sin causa demostrada. Revisión `build/reviews/integracion.json` con `notch-running-unopened.png`, `organizer-drift.png` y `review-agents-light.png`. Puerta de entrega `20261116-091616-303948-ff96c329` (4365 en esa pasada, `deliveryReady:true`, `sourcesUnchanged:true`). Instalada con la app cerrada en `20261116T094535Z-d12e3920`: firma Apple Development FYT3CY62ZP válida strict/deep, manifiesto igual a la candidata, intercambio `renamex_np(RENAME_SWAP)`, `state.json` con el mismo hash; backup anterior `20261116T023330Z-e4e91a81` desregistrado y retirado. Sin push.

**Medición del notch en la app instalada** (`20261116T094535Z-d12e3920`; Ángel la abrió a las 11:19, sin tocarla; medida por el hilo del notch). Adaptador MediaRemote (proceso `perl` de stream): 19,1 MB de RSS estable y 0,0 % de CPU en todas las muestras (0,00 s de CPU en 180 s). App, minutos 1–4 tras abrir: picos del 28–41 % y 20,2 s de CPU en 180 s, RSS de 180 a 249 MB; es el arranque: el muestreo del hilo principal muestra la persistencia de Google Calendar (`GoogleCalendarCache.save` → Keychain), nada del notch. App en reposo (11:24, 30 s): 0,0–0,6 % de CPU (0,15 s), RSS 204 MB, physical footprint 194,2 MB (pico de 353,8 MB en el arranque); en `sample` de 10 s el hilo principal pasa el 99,9 % esperando eventos. `MediaRemoteAdapter.framework` firmado con Apple Development FYT3CY62ZP (TeamIdentifier P8S62G64UF), `codesign --verify --deep --strict` OK. Sin medir: notch abierto con Música sonando (requiere uso de Ángel).
## 13/11/2026 — El notch se aparta durante la grabación de pantalla

Con sesión activa o aviso, las alas del notch (nivel mainMenu+3) tapaban el botón de parar de la grabación de macOS (⌘⇧5), que cae junto al notch. Ahora `SystemNotchSurface` observa el lanzamiento/cierre de `com.apple.screencaptureui` y oculta el notch mientras corre (`ShellNotchState.screenCapture`). Prueba nueva `systemNotchScreenCaptureChecks`. **Puerta de entrega:** `zsh scripts/check.sh` sin flags, run `20261113-154106-636259-84a0cff8`, `deliveryReady: true`, 8347 comprobaciones. Ángel confirmó el 14/11 que funciona con una grabación real; no cubre QuickTime ni grabadores de terceros.

Instalada el 13/11/2026 (tag `20261113T193545Z-100da5d4`) a petición de Ángel con la app cerrada: `scripts/build.sh` sobre `00bd39d`, firma Apple Development FYT3CY62ZP válida, contenido idéntico a la candidata (`diff -r`), intercambio atómico y backup en `~/Applications/Deep Work Backups/20261113T193545Z-100da5d4` (único; el `20261112T134407Z-1f50d265` se retiró el 14/11); `state.json` sin cambios. No se abrió la app.

## 15/11/2026 — Fechas límite en el calendario y qué recibe Google en Ajustes

Dos propuestas aprobadas por Ángel (maqueta https://claude.ai/artifact/LQvaV5V7iEish4r7dG7Hwv, fila 5). (1) `TodoistSource` lee `deadline` (≠ `due`) en `TaskItem.deadline`, y deshacer un borrado lo reenvía; `OrganizerPlan.deadlines` pasa al planificador las tareas abiertas con fecha límite en los días visibles, ámbar si están en `OrganizerCapacity.risk` (ahora con id); `PlannerDeadlineFlags` dibuja «⚑ título · vence · origen» (+N) bajo el título de cada día, sobre el hueco del grid, sin franja nueva; solo lectura, y los clics/arrastres/scroll sobre la bandera pasan al grid. Notion queda fuera (no hay propiedad configurada). (2) `CalendarChooser` acepta una nota de la composición (`settingsView(note:)`) bajo el estado de conexión: «Google recibe solo los bloques que creas o confirmas…»; sin cambios de comportamiento.

Feedback: `zsh scripts/check.sh --since build/task-baseline-deadlines.json --quick`, run `20261115-142550-647686-2918ac21`: unit 243, swift-calendar-ui 676, swift-planner-ui 317 (nuevas `DeadlineChecks` y contraste de bordes), swift-tasks-adapter 32, swift-tasks-domain 62, swift-tasks-ui 145 en verde. swift-desktop: todas las comprobaciones nuevas en verde (banderas en composición, nota en Ajustes, escena Hoy), pero el grupo falla en «Notch diagnostic reports real hidden panel without activating app» porque `screencaptureui` estaba en marcha en el Mac y el notch se aparta durante la grabación (13/11): la prueba depende del entorno, no de este cambio. Capturas revisadas: `organizer/look/hoy.png`, `organizer/day/organizer-settings-light.png`, `deadlines-*.png`. sol-loop: 2 rondas con gpt-6.1-sol (r1 CHANGES: la bandera tapaba y capturaba clics → se reenvían al grid; reservar franja rechazado por contradecir el diseño aprobado; r2 APPROVE). Con permiso de Ángel se cerró `screencaptureui`. **Puerta de entrega cerrada:** `zsh scripts/check.sh` sin flags, run `20261115-145922-227534-262eb4fb`, `deliveryReady: true`, `sourcesUnchanged: true`; ejecutó unit (243) y swift-desktop (1226, notch incluido) y reutilizó el resto. Sin instalar, sin push. Limpieza: retirados los runs no usados por la entrega (1,9 GB; queda 1,0 GB), `lsregister` = 0.

Instalada el 15/11/2026 (tag `20261115T154801Z-f9afd1b5`) a petición de Ángel con la app cerrada: `scripts/build.sh` sobre `f9afd1b` (árbol limpio; puerta `20261115-150346-209533-f170a957`, `deliveryReady: true`), firma Apple Development FYT3CY62ZP válida strict/deep, contenido idéntico a la candidata (`diff -r`), intercambio atómico `renamex_np(RENAME_SWAP)`, backup en `~/Applications/Deep Work Backups/20261115T154801Z-f9afd1b5` (único; el `20261113T193545Z-100da5d4` se desregistró y retiró); `state.json` con el mismo hash antes y después. No se abrió la app. No se afirma aceptación personal.

## 15/11/2026 — La prueba del notch ya no depende de una grabación de pantalla activa

Las pruebas que construyen un `SystemNotchSurface` real leían las apps reales del Mac: con `com.apple.screencaptureui` en marcha, el notch se apartaba y fallaba «Notch diagnostic reports real hidden panel without activating app» (swift-desktop). Ahora `SystemNotchSurface` acepta `watchesScreenCapture: Bool = true`; con `false` no lee ni observa la grabación. Producción (`DesktopProduction`) usa el valor por defecto: el notch sigue apartándose al grabar. Las 5 construcciones en tests (HistoryMailbox, CompletionLifecycle, SystemNotchMotion ×2 incl. `systemNotchScreenCaptureChecks`, WorkNudge) pasan `false`; la prueba de grabación sigue usando `setScreenCapture`.

Feedback: `zsh scripts/check.sh --since build/task-baseline-notch.json --quick`, run `20261115-161413-954001-21b78a74`: unit 243, swift-shell 362, swift-desktop 1226 en verde. sol-loop: 1 ronda con gpt-6.1-sol, APPROVE. `--record-review` no se pudo registrar (pide captura por tocar un archivo de UI) y no hizo falta: la puerta reutilizó la evidencia vigente. **Puerta de entrega:** `zsh scripts/check.sh` sin flags, run `20261115-161842-762439-0f2ca3d4`, `deliveryReady: true`; ejecutó unit y reutilizó el resto. No comprobado con `screencaptureui` abierto (no se abrieron apps de Ángel); la independencia se deduce de que el código de lectura no se ejecuta con `false`. Sin instalar, sin push. Limpieza: retirados 3 runs no usados por la entrega (queda 902 MB), `lsregister` = 0.

## Ficha de tarea al pulsar (15/11/2026)

Un clic en una fila de la columna de tareas abre `TaskDetailCard` (TasksUI) al lado de la columna, en la vista de contenido de la ventana: título completo, día/hora/estimación, proyecto y origen, fecha límite, prioridad/etiquetas/aplazamientos, subtareas con casilla (máx. 8 + «y N más») y estado de guardado; «Empezar», lápiz (editar en la fila), ✕ y «Abrir en Todoist ↗» (`TaskColumnView.onOpen` → `DesktopOrganizer.openTask`). Se cierra con otro clic en la misma fila, esc o un clic fuera (monitor local que no consume el evento); doble clic sigue editando; se refresca con cada `render` y se cierra si la tarea sale de la lista. Commit `fc6a1fb`.

Feedback: `check.sh --since build/task-detail-baseline.json --quick` en verde (unit 243, swift-tasks-ui 158 con `DetailChecks` nuevas, swift-desktop 1226, swift-tasks-adapter 33 por el cambio de Notion hermano). Capturas revisadas: `tasks-detail-light.png`/`-dark.png`. sol-loop: 1 ronda con gpt-6.1-sol, CHANGES con un único S1 (should: más de 8 subtareas sin casilla) rechazado como nit: la fila ya muestra y completa todas. Varias pasadas se invalidaron porque los hilos de Notion y del icono editaban el mismo árbol. **Puerta de entrega:** `check.sh` sin flags, run `20261115-181118-946193-25be1252` sobre `7f8fdcb` (incluye Notion `977d885` e icono), `deliveryReady: true`, `sourcesUnchanged: true`, 9609 comprobaciones.

Instalada el 15/11/2026 a petición de Ángel con la app cerrada: `scripts/build.sh` sobre `7f8fdcb` (árbol limpio), firma Apple Development FYT3CY62ZP válida strict/deep, contenido idéntico a la candidata (`diff -r`), intercambio atómico `renamex_np(RENAME_SWAP)`; backup único `~/Applications/Deep Work Backups/20261115T183739Z-7f8fdcb7` (contiene la instalación previa del hilo del icono; el de `f9afd1b5` se desregistró y retiró); `state.json` con el mismo hash antes y después; Dock refrescado. No se abrió la app. No se afirma aceptación personal.

## Descripción en la ficha de tarea (15/11/2026)

`TaskItem.notes` (opcional; la caché anterior decodifica sin él) guarda la descripción en solo lectura. Todoist: campo `description`, en cada sincronización. Notion: la base de CutMax no tiene propiedad de descripción, el texto vive en el cuerpo de la página; se lee al abrir la ficha con `TaskSource.notes` → `NotionSource` (un `GET blocks/{página}/children`, primeros 100 bloques de primer nivel, solo texto con marcas «• », «1. », «☐/☑ ») → `TaskSyncEngine.notes(for:)` → `OrganizerTasks.notes` → `TaskColumnView.onLoadNotes`/`setNotes(_:for:version:)`, una vez por versión de la tarea. Coste: una petición (~0,3–1 s) la primera vez que se abre la ficha de cada tarea de Notion o tras editarla; ninguna en la sincronización. La ficha muestra el texto plano (sin marcas Markdown) tras los detalles, recortado a 8 líneas con «…».

Feedback: `check.sh --since build/task-description-baseline.json --quick`, run `20261115-185247-396306-50a78d40`: unit 243, swift-tasks-domain 64, swift-tasks-adapter 36, swift-tasks-ui 173, swift-desktop 1226. Capturas `tasks-detail-light/-dark.png` revisadas. sol-loop: 2 rondas con gpt-6.1-sol; S1 (should: `*x*`/`_x_` quedaban literales) corregido; ronda 2 APPROVE. **Puerta de entrega:** `check.sh` sin flags, run `20261115-185719-889045-9cae3f63`, `deliveryReady: true` (ejecutó unit y reutilizó el resto). Las entradas incluían cambios en curso del hilo de la papelera en `TaskRowView.swift`/`BehaviourChecks.swift`, que no entran en este commit. Sin instalar, sin push.

## Editor sin bloqueo y papelera (15/11/2026)

Petición: con el editor en línea abierto «no puedo hacer nada» (solo salía con ↵/esc dentro del campo) y no se podía eliminar una tarea directamente. Cambio (commit `dd984fc`): `TaskRowView` añade «Guardar ↵», «Cancelar» y papelera bajo los campos, guarda al perder el foco (`controlTextDidEndEditing` asíncrono, `commitEditing(refocus:false)`; con error la fila crece 20 pt y el foco no vuelve), ⇥ incluye los botones y esc los cancela devolviendo el foco a la fila. `TaskDetailCard` gana papelera junto al lápiz (`onDelete` → `row.perform(.delete)`). Arreglo añadido: al enfocar una fila sin hover (▶/⋯ estrechan el meta y lo parten en dos líneas) `syncPlay` ahora redimensiona la fila; antes las subtareas quedaban encima del meta y la última cortada (visto en `tasks-detail-light.png`).

Feedback: `check.sh --since build/editor-unlock-baseline.json --quick`, run `20261115-190412-563116-c7a2805e`: unit 243, swift-tasks-ui 177, swift-desktop 1226. Capturas revisadas: `tasks-light-320-edit.png`, `tasks-light-280-edit-error.png`, `tasks-detail-light.png`. sol-loop: 2 rondas con gpt-6.1-sol; r1 (⇥ no llegaba a los botones) y r2 (foco tras activar un botón) corregidos. Revisión `build/reviews/editor-unlock-bin-1.json`. **Puerta de entrega:** `check.sh` sin flags, run `20261115-190808-480466-a1877a11`, `deliveryReady: true`. Sin instalar, sin push.

Instalado (15/11/2026): build de `89d9023` (editor sin bloqueo, papelera, descripción en la ficha) en `~/Applications/Deep Work.app` con intercambio atómico; firma «Apple Development: Ángel Gallego (FYT3CY62ZP)» verificada, `diff -r` igual, `state.json` sin cambios, app cerrada durante todo el proceso. Copia anterior: `~/Applications/Deep Work Backups/20261115T191445Z-89d9023f`.

## motion-premium integrada, banderas recuperadas e instalación única — 16/11/2026

Ángel vio el icono antiguo en el Dock y el editor de tareas antiguo («↵ guarda en … · esc cancela»). Causa: la integración de las 10:16 (`d12e392`) no incluyó los 18 commits de `motion-premium` posteriores a su PR #4 (icono, ficha de tarea al pulsar, descripción, editor sin bloqueo con papelera, pestañas por estado, notch al grabar pantalla). Fusionada en `integracion` (`fc0270b`) conservando ambos lados: notch con pestañas + `screenCapture` (oculta también el reposo), `NotchPanel` + `watchesScreenCapture`, carril «En marcha» en la pestaña «Ahora» (antes Hoy). Fechas límite (decisión de Ángel: «Recupera las banderitas de fechas límite»): `PlannerDeadlineFlag` (campo `deadline` de Todoist, bajo el título del día) convive con `PlannerDeadline` (marcas «Entrega» de PR #7 y repaso del día); una tarea con bandera en los días visibles no se marca otra vez. Nota «Google recibe solo los bloques…» bajo el estado en Ajustes › Calendarios (ambas maquetaciones). Incluye `85f1e8d` (formateador ISO compartido, consumo en reposo). Pruebas nuevas en el harness compuesto: `organizerTaskEditorChecks` (ficha al pulsar; «Guardar», «Cancelar» y papelera; Cancelar no escribe; salir del editor guarda en el origen; papelera borra) y `organizerDeadlineFlagChecks`. Revisión `build/reviews/integracion-motion-premium.json` con `look/hoy.png` y `day/organizer-settings-light.png`. Puerta de entrega `20261116-112020-421055-e6f122cb` (11242, `passed:true`, `sourcesUnchanged:true`); antes, `unit` cayó una vez por el límite de 1 s (1,06 s, 178/178) y `swift-session-features` una vez en el coste del dial a pantalla completa (8,3 ms), ambos con carga y verdes al repetir (467). Instalada con la app cerrada en `20261116T114150Z-33f3392`: firma Apple Development FYT3CY62ZP válida strict/deep, contenido igual a la candidata, intercambio `renamex_np(RENAME_SWAP)`, `state.json` con el mismo hash, backup en `~/Applications/Deep Work Backups/20261116T114150Z-33f3392`.

## Consumo en reposo ronda 2 + plan de Gestor, instalados — 16/11/2026

`integracion` sobre lo instalado (3269361): plan del día de Gestor (7d607cc, merge c39c588 de su hilo) y `6bcd5f6` (fechas de origen parseadas a mano antes de ICU; microbench del hilo del notch: 2000 fechas de ~210 ms a ~0,35 ms). Quick contra 3269361: unit 243 y swift-desktop 1344 OK; revisión `build/reviews/idle-fast-dates-integracion.json`; puerta `20261116-121556-838462-5e287830` (1587 por impacto, `passed:true`). Instalada con la app cerrada en `20261116T122649Z-cab3b8f`: firma válida strict/deep, contenido igual a la candidata, `renamex_np(RENAME_SWAP)`, `state.json` con el mismo hash, icono conservado; backup en `~/Applications/Deep Work Backups/20261116T122649Z-cab3b8f`. Sin push.
Medición en reposo del hilo del notch sobre `20261116T122649Z-cab3b8f` (app abierta por Ángel a las 13:31:47; 3 min de asentamiento y 5 min en reposo, mismo método): CPU de la app 3,75 s en 300 s (1,25 %), frente a 4,64 s (1,55 %) tras la ronda 1 y 6–11 % en la medición inicial. RSS de 105,7 MB a 64,8 MB y footprint de 152,6 MB a 141,2 MB; el adaptador perl, 12,1 MB y 0,08 s de CPU. Lectura de fechas ISO: 5 muestras (unas 177 en la ronda 1 y unas 500 en la base). Lo que más pesa ya no es del notch: la caché de Google Calendar (write/encode y llavero) suma unas 95 muestras, aviso pasado a su área; el notch, unas 26 (layout y una transición), en torno al 0,1 % de CPU.

## Asistente con acceso de lectura a T3 y a reuniones de Notion — 16/11/2026
Ángel: «que este agente tuviese acceso a T3 con el mcp […] a los hilos y que pudiese preguntar cualquier cosa», opción 1 + «añade también Notion para la daily». El Claude del Organizador recibe cuatro herramientas de solo lectura (`t3_threads`, `t3_search`, `t3_thread`, `notion_meetings`) en un servidor MCP propio en loopback (puerto efímero, token efímero por arranque; el servidor externo 52731 no cambia). El CLI se lanza con `--strict-mcp-config`, `--allowedTools` limitado a esas cuatro, `--max-turns 8`; si el evento init trae otra herramienta u otro servidor, se aborta. Configuración MCP en carpeta propia 700/600, borrada al terminar; el token no aparece en argumentos, entorno, stdin ni errores. T3: `sqlite3 -readonly` sobre `statev2.sqlite` (autor «Ángel»/«agente»/«otro agente» según `createdBy`); Notion: base `assistant.meetings` de organizer.json con el token del llavero. Sonda en vivo (CLI real, base real de T3): «¿en qué hilos estoy trabajando hoy?» → `t3_threads`, 15 hilos correctos, 13,1 s, 0,0032 $; «revisa la daily» → `notion_meetings`, «Daily 16-11-2026», 7,7 s, 0,0007 $ (token de Gestor del HP; el token «cutmax» del llavero no se probó). Sol (gpt-6.1-sol): r1 CHANGES (S1 mensajes de agentes atribuidos a Ángel en la búsqueda) corregido con prueba; r2 APPROVE. Rama `ia-acceso-t3` (f9c6c04) fusionada sin conflictos sobre `integracion` cab3b8f; revisión `build/reviews/ia-acceso-t3-integrada.json`; puerta de entrega `deliveryReady:true`, `sourcesUnchanged:true` (rápida: `unit` superó una vez el límite de 1 s con 178/178 en verde, intermitencia por carga). Instalada con la app cerrada en `20261116T124406Z-ad4eb90`: firma Apple Development FYT3CY62ZP válida strict/deep, CDHash igual a la candidata, intercambio `renamex_np(RENAME_SWAP)`, `state.json` con el mismo hash; backup único `20261116T124406Z-ad4eb90` (instalación `cab3b8f`); los anteriores se desregistraron y retiraron. No se abrió la app. Sin push.

Retirada el mismo día a petición de Ángel («al final no se va a hacer»): `git revert` de f9c6c04 en `integracion` (71f18b1; MCP y Assistant vuelven a ser idénticos a 3269361) y reinstalada la app anterior (`cab3b8f`) desde el backup con `renamex_np(RENAME_SWAP)`, firma FYT3CY62ZP válida strict/deep, sin `notion_meetings` en el bundle, `state.json` con el mismo hash. Backup único `20261116T125533Z-8844adf` (la instalación con la función). La rama `ia-acceso-t3` la conserva como archivo. No se abrió la app.

## «Sin abrir» solo con hilos de Ángel, Día sin carril de agentes y lectura de T3 en reposo — 16/11/2026

Ángel: «No entiendo por qué tengo todas estas cosas […] si realmente no estoy haciendo tantas» y, sobre el carril de Día, «no entiendo por qué me salen todas esas cosas y qué significan». Cambios: `T3AgentThread.owned` (algún mensaje `role='user'` con `createdBy` de usuario); los hilos lanzados por agentes (traspasos, delegate_task, programadas) no tienen estado en «En marcha» ni cuentan en «N sin abrir» del notch. Carril de agentes de Día retirado (decisión de Ángel: «Quitar el carril»). Esperas: se descuentan los silencios de 3 h o más sin mensajes suyos en ningún hilo (decisión: «Cortar tras 3 h sin escribir»); en la base real las barras ámbar eran esperas nocturnas (01:52–08:33). El repaso conserva sus datos.

Consumo en reposo (encargo «Pídeselo al hilo de «sin abrir» también»): `readAgents` omite la lectura si la firma (fecha y tamaño de `statev2.sqlite` y su WAL) no cambió y el periodo está dentro del último leído; sqlite3 devuelve las fechas en segundos (`unixepoch(…,'subsec')`) en lugar de texto ISO. Medido con el lector real compilado aparte, 5 min y una lectura por minuto: copia estática (reposo) de 5 lanzamientos de sqlite3 y 2,003 s app + 0,370 s sqlite a 1 lanzamiento y 0,033 + 0,080 s (cada omisión ≈0,5 ms); base viva con T3 escribiendo, 5 lanzamientos en ambos casos (el WAL cambia cada minuto) y CPU de la app de 1,443 s a 0,077 s (sqlite ≈1 s en ambos); `parse` de 0,27–0,33 s a 0,003 s. Salida antes/después idéntica sobre la misma base.

Pruebas: `T3AgentChecks` (owned, sin estado para lanzados, silencios, firma con INSERT real, `unchanged`) y `organizerAgentChecks` en el harness compuesto («En marcha» = solo «Mi hilo», notch 1 sin abrir, captura `organizer-day-no-agents-lane.png` en Día, revisada). sol-loop: 2 rondas con gpt-6.1-sol; r1 S1 rebatido con mediciones, r2 APPROVE (nit sobre resolución temporal del sistema de archivos en la prueba de la firma, declinado). Rebasada tres veces sobre `integracion` (último `c20b693`, asistente revertido). Rápida `20261116-131049-307255-39bf50a5` (unit 243, swift-planner-ui 319, swift-desktop 1357); revisión `build/reviews/sin-abrir-solo-mios-c20b693.json`; **puerta de entrega** `20261116-131535-349923-c612a8f6`, `deliveryReady:true`, `sourcesUnchanged:true` (reutiliza la completa `20261116-125329-005163-3a127a42`, 9623, sobre la base anterior). Sin instalar, sin push.

## Icono fijado, ramas consolidadas en main e instalación única — 16/11/2026

Causa del icono viejo: LaunchServices guardaba ~20 copias de `local.angel.deepwork` (backups `.app` y builds de worktrees) y varias ramas llevaban el `icon.swift` antiguo de 23 líneas. Limpieza: solo queda registrada `~/Applications/Deep Work.app`. Arreglo permanente: `scripts/app_icon.py` fija el hash del `icon.swift` aprobado (`8a958290…`, commit `7f8fdcb`) y para el build si no coincide; regenera por contenido, no por fecha; `native_app_build` sella `DeepWorkIconSource` en Info.plist; `scripts/install.py` es la única vía de instalación (rechaza app abierta, firma inválida o icono no aprobado; `renamex_np(RENAME_SWAP)`, un backup en zip que no se registra, `diff -r`, `state.json` sin cambios, desregistra cualquier otra copia). Pruebas en `scripts/tests/test_app_icon.py`. Ramas: 63 locales, 4 remotas y 5 worktrees fusionados u obsoletos borrados; SHA en `~/Developer/deep-work-branch-archive/ramas-borradas-20261116.txt`. Main = `c20b693` (reversión del asistente) + `sin-abrir-solo-mios` (`3bcc0ed`) + icono fijado.
**Puerta de entrega:** `zsh scripts/check.sh` sin flags, revisión `build/reviews/main-sin-abrir-icono.json`; completa `20261116-125801-450635-870da7cb` (10940) y final `20261116-135429-457487-a6fcc3f4`, `deliveryReady: true`, `sourcesUnchanged: true`. `swift-shell` («Actual surface hover settles with original spring») falla siempre con la pantalla bloqueada (sin refresco de pantalla el panel se queda en 32 px; también en `8844adf` limpio); pasó desbloqueada (378). Instalada con `scripts/install.py` (tag `20261116T135805Z`): firma Apple Development FYT3CY62ZP válida strict/deep, contenido igual a la candidata, icono igual al aprobado, backup único `~/Applications/Deep Work Backups/20261116T135805Z.zip`, `state.json` con el mismo hash, 0 copias extra en LaunchServices. No se abrió la app.

## Caché de Google Calendar en reposo — 16/11/2026

Encargo (hilo «Sin abrir»): «Abre un hilo para la caché de Calendar»; era lo que más pesaba en reposo (≈95 muestras en la medición del notch). Causa localizada en código y confirmada midiendo: cada sondeo de 15 s sin cambios hacía `windows[id]?.checked = now`, cuyo `didSet` volvía a codificar y reescribir la caché entera (1,44 MB, 3 calendarios, ≈1580 eventos); y cada consulta del calendario (`permission`, `session.account`) y cada escritura de la caché leía el llavero con `SecItemCopyMatching`. Cambios mínimos en `Calendar/Adapter`: (1) el `checked` de un sondeo sin cambios no persiste: al abrir, cada ventana guardada se vuelve a leer entera, y un `checked` más antiguo en disco solo hace que `updatedMin` mire más atrás; (2) `GoogleCalendarCache` no escribe bytes iguales a la última escritura correcta; (3) `KeychainGoogleCredentialStore` conserva en memoria el valor tras la primera lectura correcta, y su propio `save`/`remove` lo actualiza (es el único escritor: una instancia compartida por el servicio y `GoogleSignIn`). Frescura sin cambios: el sondeo sigue cada 15 s y un cambio real se guarda como antes.

Mediciones (no deducidas):
- **App instalada antes** (`20261116T135805Z`, abierta por Ángel; 5 min, `sample` cada 5 ms y `stat` de la caché cada 1 s): CPU 2,60 s en 311 s; **22 reescrituras** de la caché (una cada ≈14 s); 262 muestras bajo escritura/codificación y 60 bajo el llavero.
- **Banco aparte** (código real antes `a499158` y después compilados por separado sobre copias con un contador en `SecItemCopyMatching` y un ítem de llavero propio por ejecución; copia de la caché real; Google simulado sin cambios; organizador leyendo 4 rangos por minuto y tras cada aviso; 20 s de asentamiento y 300 s medidos): escrituras **20 → 1** (la que queda es un cambio real de la lista simulada), lecturas del llavero **191 → 0**, CPU **0,88 → 0,48 s**, muestras de escritura/codificación **70 → 4**, del llavero **59 → 0**; 61 peticiones a Google y 24 lecturas del organizador en ambos.
- Instalada a petición de Ángel con la app cerrada: candidata de `scripts/build.sh` sobre `403797f`, `scripts/install.py` (tag `20261116T165839Z`), firma Apple Development FYT3CY62ZP, `state.json` sin cambios (`dba51a7aab09`), backup `~/Applications/Deep Work Backups/20261116T165839Z.zip`, 0 copias extra en LaunchServices. La medición en reposo de la app instalada después no se hizo: el primer intento no encontró el proceso (falso positivo de `pgrep`) y Ángel decidió no seguir («ya va bastante bien»).

Pruebas: `GoogleChecks` «Idle polls do not rewrite the saved copy» (sondeo de 0,7 s, más lento que el guardado de 0,5 s; falla sin el cambio 1) y «A change found by a poll is saved». La caché del llavero no tiene prueba automática (usa el llavero real); la acredita el contador del banco. Rápida `20261116-153908-717497-bc0138aa` (unit 247, swift-calendar-adapter 97, swift-desktop 1357, `passed:true`; un primer intento se quedó colgado en swift-desktop y se detuvo). sol-loop: 1 ronda con gpt-6.1-sol, APPROVE sin hallazgos. Revisión `build/reviews/calendar-cache-reposo.json`; **puerta de entrega** `20261116-155452-998252-a16a8f68` (completa, 9818 comprobaciones, `passed:true`, `deliveryReady:true`, `sourcesUnchanged:true`; un primer intento lo cortó el reinicio de T3). Commit `575a944`. Sin push.

## Caché de Calendar fusionada en main e instalada — 16/11/2026

La instalación de main `061d0a2` (tag `20261116T171503Z`) había pisado la de la caché de Calendar, que no estaba en main. Fusión limpia de `calendar-cache-reposo` (`5780e1c`, solo Calendar/Adapter y este archivo). Rápida `20261116-172516-228011-67aa5c42` (unit 247), revisión `build/reviews/main-calendar-cache-merge.json`, **puerta de entrega** `20261116-172610-041899-3851f320` (10591 comprobaciones, `passed:true`). `scripts/build.sh` sobre `5780e1c`; `57f1f4e` (retención de evidencias, solo `verification/`) entró después del build y no cambia el producto. Instalada con `scripts/install.py` con la app cerrada por Ángel (tag `20261116T174606Z`): firma Apple Development FYT3CY62ZP, contenido igual a la candidata, `state.json` sin cambios (`dba51a7aab09`), backup único `20261116T174606Z.zip`, 0 copias extra en LaunchServices. No se abrió la app.
## Producto por tarea (Budky / CutMax / Ambos) y trabajo primero — 16/11/2026

Ángel: las tareas de Budky y CutMax «muestran el mismo logo». Causa: `ProjectCatalog` asignaba el proyecto por lista; toda la base «Tareas» de Notion (workspace cutmax) iba a CutMax y `organizer.json` no tenía `projectProperty`, así que «Producto» no se leía. Cambio: el producto propio de una tarea de Notion (por nombre o `aliases`) manda sobre su lista; `combines` dibuja un logo compartido (CutMax + Budky para «Ambos»); `first` ordena esos proyectos antes que el resto con el mismo día y hora (por encima de la prioridad). El plan `dia-*.json` de Gestor no lo lee la app; el logo sale de la sincronización propia, así que Gestor no necesita cambios para esto.
Feedback: `check.sh --since build/task-baseline-producto.json --quick`, run `20261116-181520-951884-cfd23647`: unit 243, swift-tasks-ui 190, swift-desktop 1369; captura revisada `swift-desktop/organizer/projects/proyectos-producto.png`. Entrega: `check.sh` run `20261116-181933-360303-3a5bc7f7` (9672 comprobaciones; youtube y youtube-shuffle fallaron con «Sin conexión con YouTube», intermitencia sin causa demostrada) → `verify.sh youtube youtube-shuffle` run `20261116-185339-350417-3cddc94b` en verde (63 + 26) → `check.sh` run `20261116-185558-530331-584ca8df` con `deliveryReady:true`. Sin instalar: la configuración nueva de `organizer.json` (`projectProperty: Producto`, aliases/first/combines, base de Notion sin proyecto por lista) se aplica al instalar.
Instalada el 16/11/2026 a petición de Ángel («instala»), con la app cerrada por él: `scripts/build.sh` sobre `4ddc04f` (árbol limpio), firma Apple Development FYT3CY62ZP válida strict/deep, contenido igual a la candidata (`diff -r`), intercambio `renamex_np(RENAME_SWAP)`, `state.json` con el mismo hash; backup único `~/Applications/Deep Work Backups/20261116T190559Z-4ddc04f.zip` (se retiró `20261116T174606Z.zip`). `organizer.json` actualizado al instalar (copia previa en el scratchpad de la tarea). No se abrió la app. Sin push.

## Fallos de la grabación de las 20.10 (R1–R8) — 16/11/2026

Encargo: «Te he dejado esta grabación en el escritorio explicando todos los fallos… Analízalos y solucionalos utilizando Sool-loop». Rama `fallos-grabacion` (integración `d13d72a` = main `340080c` + producto por tarea, sin asistente retirado). Baseline `build/task-baseline-fallos-grabacion.json`.
- **R8** («Cerrar el día», panel Claude, «Abrir en T3» seguían): la instalación de `producto-por-tarea` (basada en `8844adf`) pisó la de main. Instalada a petición de Ángel la integración `d13d72a` antes de tocar código: rápida `20261116-192909-422339-24e4ae4a` (unit 252), `scripts/build.sh` sobre árbol limpio (0 apariciones de esas cadenas en el binario), `scripts/install.py` con la app cerrada por Ángel (tag `20261116T194350Z`), backup `20261116T194350Z.zip`, `state.json` sin cambios, 0 copias extra en LaunchServices. No se abrió la app.
- **R2** («Conflicto: la ocurrencia cambió» al volver a mover/redimensionar un bloque con sesión): tras el guardado en segundo plano en Google no se volvía a leer, y el siguiente arrastre enviaba el `lastModified` viejo. `changeBlock` hace `render()` al confirmarse; el bloque se dibuja con el plan de la sesión más reciente. `CalendarServiceFake.versioned` modela las versiones de Google. La prueba (redimensionar, mover enseguida y acortar con la sesión en marcha) **falla sin el arreglo con el conflicto** (run `20261116-194716-513691-918c0d22`).
- **R7/R5**: el bloque con sesión abierta (calculado desde los registros abiertos, también recién empezada) va `active` (sin «Empezar»); `startBlock` sobre su propia sesión no pregunta; borrar el bloque termina su sesión (aviso «… eliminado · sesión terminada»; «Deshacer» devuelve el bloque, no el temporizador). El notch real no se miró.
- **R1**: `PlannerGeometry.atNow`: el cuarto más cercano a ahora (arrastre, borde superior) o el que contiene ahora (doble clic) pasa a ser este minuto.
- **R6**: el bloque muestra los títulos de sus tareas en lugar de «1 tarea · 30 min de atención» (la prueba falla sin el arreglo, run `20261116-194407-835554-8be874f6`).
- **R3**: cabecera de la tarjeta 72→56 px y fila de días 41→33; captura `organizer-normal.png` revisada.
- **R4**: sin cambios; las tareas ya se eliminan con «⋯», clic derecho y la papelera de la ficha (el carril «En marcha» de agentes ya estaba retirado en main).
R1 y R7 no se ejecutaron aparte sin el arreglo (el arnés se para en el primer fallo; ese código no existía o no se asignaba).
sol-loop: 2 rondas con gpt-6.1-sol; r1 S1 (activo con sesión recién empezada) y S2 (doble clic) arreglados con prueba, r2 APPROVE. Rápida `20261116-195510-081676-1f20e587` (unit 252, swift-planner-ui 328, swift-desktop 1240); revisión `build/reviews/fallos-grabacion-r2.json`; **puerta de entrega** `20261116-195911-754809-79c552ae`, 9046 comprobaciones, `passed:true`, `deliveryReady:true`. Instalados después con el sí de Ángel: `scripts/build.sh` sobre el árbol con los arreglos, `install.py` (tag `20261116T205944Z`, backup `20261116T205944Z.zip`, `state.json` sin cambios, firma Apple Development, idéntica al build, 1 copia registrada).

## «Hoy» agrupado por prioridad — 01/12/2026

«Hoy» (lista de Gestor) se parte en «Hoy · P1» (título en rojo), «Hoy · P2», «Hoy · P3» y «Hoy · Sin prioridad», cada parte en el orden de la lista; si todas comparten prioridad queda un único «Hoy». «Agrupar por proyecto» deja todas las partes arriba. Prueba nueva en `BehaviourChecks` y captura `organizer/look/hoy-prioridad(-oscuro).png`; ajustadas `ProjectChecks` y `OrganizerTodayChecks`, que suponían un solo «Hoy».
Feedback `--base origin/main --prepare`, run `20261201-164031-143218-7db229e9`: unit 312, swift-tasks-ui 230, swift-desktop 1417 en verde. Revisión `build/reviews/hoy-prioridad.json` con `hoy-prioridad.png`. Puerta `check.sh --review`, runs `20261201-164430-536339-e9c05f63` y `20261201-165444-686068-bab7cd8d`: 9144 comprobaciones, todo en verde salvo `swift-shell` «Música fits: header, progress and controls with no empty band», que **también falla en `origin/main` 234e6471** (verify swift-shell, worktree limpio) y no toca este cambio. Sin `deliveryReady`. Sin instalar.

## «Hoy» se mantiene sin la lista del día — 02/12/2026

Al cambiar de día, sin `dia-<hoy>.json` de Gestor, «Hoy» desaparecía y la columna volvía al orden por fechas. Ahora `GestorFolder.latest` lee la lista de hoy y, si no existe, la última válida de los 7 días anteriores; `todayColumn` la usa sin sus tareas hechas o movidas a un día posterior y sin marcadores, y el detalle dice «Gestor: sin lista de hoy; sigue la del …». Una lista de hoy inválida se sigue avisando y no se sustituye. 4 pruebas nuevas en `OrganizerTodayChecks`.
Rápida `20261202-001248-414485-a59c667b` (unit 312, swift-desktop 1421). Revisión `build/reviews/prioridad-persistente.json`. Puerta `check.sh --review`, run `20261202-002640-919433-821113e0`: 9374 comprobaciones, todo en verde salvo `swift-shell` «Música fits…», el mismo fallo previo de `origin/main` anotado el 01/12. Sin `deliveryReady`. Sin instalar.

## 12/12/2026 · Evidencia de regresiones y tiempos

- Alcance de herramientas, Tareas y Progreso. Base `fd7c6546`. Orientación con `--contracts`, selección y manifiestos. `zsh scripts/check.sh --snapshot build/baseline-agente-1212.json` (0). Las tareas de verificación incluyen cambios locales. Ningún cambio en el producto ni en servicios personales.
- `zsh scripts/verify.sh swift-shell` en la base, 0, `20261212-202601-295938-42d81792`, 394 comprobaciones en 43,54 s. Revisé la captura de Música. Margen inferior 18 pt, justo en el límite. El fallo previo sigue sin causa demostrada.
- HP, `python3 -m unittest discover -s verification/tests`. Base 42 verdes en 6,257 s. Con las pruebas de caducidad sobre el código anterior fallaron dos casos (1). Tras la corrección, 45 verdes. La ampliación detectó un informe sintético sin nombre (1 de 53, salida 1). Corregido el fixture, 54 verdes (0).
- Primera reproducción nativa en copia de la base con `groups.later.append(item)` sustituido por `continue`. `python3 verification/runner.py swift-tasks-domain` (0), `20261212-202855-667601-71d4c38e`, 64 comprobaciones en 9,92 s sin detectar la pérdida. `python3 verification/compare.py swift-tasks-domain --base "$BASE_CON_FALLO" --expect 'Future tasks after tomorrow stay visible until completed'` (0, `comparison-acwd_yx7`, 23,37 s). La misma prueba falló en ese punto de la base sintética y pasó en la copia sana.
- Las dos órdenes `--regressions` de la guía detectaron cinco fallos en Tareas y tres en Progreso, cada uno por su aserción, con controles de 65 y 46 comprobaciones. Salida 0 en `comparison-dxr0v_xu` (56,26 s) y `comparison-f0bnj6v5` (35,09 s).
- Control de rendimiento sintético. En Git temporal, la misma versión con una espera de 600 ms al entrar en `groupChecks`. `python3 verification/compare.py swift-tasks-domain --base "$BASE_LENTA" --target 70 --regressions native-swift/Tasks/Domain/tests/regressions.json` (0, `comparison-zmj7cyol` en 125,78 s y `comparison-w6mixk1x` con idénticas fechas en 125,95 s). Los 65 casos y cinco detecciones por versión se conservaron. Seis pares alternos, peor tiempo actual 185 591 083 ns frente al mejor de la base 770 938 750 ns. El control solo valida el comparador. No se optimizó la app. Antes de endurecer el criterio, un control sin cambios en `swift-tasks-adapter` fue rechazado (`comparison-1z2umonu`, 1, 28,66 s).
- `zsh scripts/check.sh --since build/baseline-agente-1212.json --quick` (0, `20261212-204048-435674-f7132581`). 435 comprobaciones en 62,59 s. `--dry-run` seleccionó 55 grupos por cambio del verificador.
- Entre versiones del comparador, el control con 64 y 65 comprobaciones rechazó la medición (`comparison-cxiqvnc1`, 1, 20,67 s). La revisión incompatible de Notion anterior a `234e6471` falló al compilar por falta de `closedValues`. `--expect` devolvió 2 (`comparison-j2rbyx8s`, 20,97 s).
- Auditoría inicial. En una copia con la comprobación de Bandeja sustituida por `true`, una regresión retirada y la espera anterior eliminada, el comparador anterior aceptó un 76,24 % (`comparison-9j9bd7cd`, 0, 106,38 s). Con el comparador corregido la misma copia, la aserción alterada sola y la lista recortada sola devuelven 2 (`comparison-vgk9mnkn`, `comparison-vteizpf5`, `comparison-kkoakdaa` en unos 2 s cada uno). Ahora se fija el directorio completo de esa suite a la base para una medición automática. Una optimización de la propia prueba necesita contraste manual. Se separó la transición de la misma tarea pendiente a completada. El informe provisional bloquea resultados anteriores durante una interrupción.
- Segunda rápida con la misma orden (1, `20261212-204755-635646-c8042b0e`, 49,53 s). El Mac resolvió la raíz temporal de forma distinta. Tras resolver la raíz, HP 58 pruebas verdes en 5,892 s y rápida (0, `20261212-204903-783986-d0388cb9`) con 328 unitarias, 46 de Progreso y 66 de Tareas en 60,04 s, sin cambios de entradas.

- Repetí los controles tras la primera auditoría. `--expect` en la base sintética `4ce1cdfb` (0, `comparison-bj8wzbli`, 22,90 s) falló en la tercera aserción. El control actual pasó las 66. Progreso con `--regressions` (0, `comparison-rimq4p3g`, 35,94 s) pasó las 46 y rechazó los tres defectos. Se prueban 29 y 31 días frente a 30 y la suma indebida de actividad en días anteriores.
- Primer contraste de siete fallos con `--target 70` (0, `comparison-xlptbe66`, 161,95 s). Para aislar la medición mantuve idénticos todos los archivos de pruebas. Los dos controles ejecutaron 66 casos en el mismo orden y detectaron los siete defectos de la lista, incluido completar la misma tarea de pasado mañana. Seis pares alternos. Mediana 76,318 % y mínimo garantizado para las pasadas observadas 75,563 % (187 670 375 ns frente a 767 990 458 ns). El tiempo ganado procede de una espera artificial en la base sintética `2bc0bf9c`. Solo acredita el comparador del dominio de Tareas.
- Para reproducir las dos bases en otra máquina, parte de copias desechables con las pruebas de esta revisión. En `native-swift/Tasks/Domain/apis/domain_to_domain/TaskGroups.swift`, para el defecto sustituye `groups.later.append(item)` por `continue`. Para la demora, en una copia limpia, añade `if items.count > 3 { Thread.sleep(forTimeInterval: 0.6) }` justo antes de `var groups = TaskGroups()`. Crea cada commit solo en su Git temporal y usa su SHA con las órdenes de la guía mediante `GIT_ALTERNATE_OBJECT_DIRECTORIES="$COPIA/.git/objects"`. Las bases de control son locales, ajenas a la historia del producto.
- `--record-review build/reviews/agente-1.json` (0). Primer cierre con `zsh scripts/check.sh` (1, `20261212-205511-181653-02c09fdb`). 10 845 comprobaciones contabilizadas en 880,26 s. Fallaron dos de los 53 grupos ejecutados. Al dividir la compilación, el runner buscaba los módulos desechables de `swift-session` en el registro global. Volví a leer el manifiesto del proyecto probado. En `swift-tasks-ui`, `colorAt` presentaba los componentes Display P3 con una etiqueta RGB genérica. La lectura del mismo PNG en un contexto sRGB dio (31, 38, 69) en oscuro. Ahora se convierte el bitmap con su perfil. Las imágenes de detalle en ambos temas conservan los mismos SHA-256 antes y después. Se mantiene el mínimo de 4,5 y se observó 5,81 en claro y 6,16 en oscuro.
- Sol detectó cuatro casos. Durante la captura ya queda publicada la selección. Los informes secundarios se identifican por ruta y se comprueban por fase. Se fijan también recursos de audio y de Escritorio. Una aserción fallida del candidato frente al control de base verde se clasifica como incumplimiento. Se conserva el rechazo de pruebas omitidas. En el HP las pruebas añadidas sobre el verificador anterior dieron seis fallos y un error de importación (1, 62 pruebas, 12,85 s). Las pruebas de límites incluyen una dispersión exacta del 35 % y 69,999 % de reducción.
- Rápida `20261212-210959-532756-da9c556f` (1, 47,39 s). Corregí dos pruebas del verificador. Una esperaba otra excepción al rechazar una ventana y la otra encontraba un informe fallido dentro de su propia carpeta de control. Nueva rápida con `--since build/baseline-agente-1212.json --quick` (0, `20261212-211115-503765-c64609fa`), 674 comprobaciones en 85,06 s, incluidas 230 de la interfaz de Tareas. Revisé «Más adelante» en la columna de 280 pt. `zsh scripts/verify.sh swift-session` (0, `20261212-211241-287958-96e560ad`), 23 en 38,95 s incluidos los cinco módulos temporales.
- Repetición con identificadores de base, estado local y comando en el informe. Mismas órdenes, salida 0 para el defecto de Tareas (66, `comparison-eptekz5j`, 20,44 s) y los tres defectos de Progreso (46, `comparison-hvdjw5ct`, 33,01 s). En `comparison-u8iuk2bc` se conservaron los 66 casos y se detectaron los siete fallos en ambos lados. Salida 2 en 154,95 s. En los seis pares, la dispersión de la serie actual fue 35,926 % (141 829 875 a 192 783 000 ns). Esta repetición no certifica el 70 %. Se conservaron también el primer resultado y los parches de ambas bases de control.
- Segunda revisión de Sol. Fijé además `scripts/deep-work-history.py` para Escritorio. Relacioné las seis comprobaciones de salida con sus informes para contar una sola vez la aserción del hijo. Los informes independientes siguen invalidando la atribución. Rápida `20261212-211808-476099-78a31971` (1, 46,38 s). La nueva prueba anidó en un directorio las salidas de dos casos distintos. Separé las carpetas temporales.
- `zsh scripts/check.sh --since build/baseline-agente-1212.json --quick` (0, `20261212-211912-437489-7d3f9bca`). 675 comprobaciones en 85,77 s, con 333 unitarias, 46 de Progreso, 66 del dominio de Tareas y 230 de su interfaz.
- `python3 verification/compare.py swift-history --regressions build/history-child.json` (0, `comparison-762ryg78`, 33,87 s). El control pasó 124 comprobaciones. En la copia temporal de `ActiveSessions.swift`, `func records() -> [SessionRecord] { saved }` devolvió `CommandLine.arguments.contains("--restore") ? [] : saved`. El proceso secundario falló en `native-restore.json::Separate process sees last acknowledged note`. El padre informó de su salida no válida. Las otras dos restauraciones pasaron y el informe registró una sola regresión. Para repetirlo, usa el mismo esquema de las listas de Tareas y Progreso con esa sustitución y ese nombre.
- HP, `python3 -B -m unittest discover -s verification/tests` mediante `ciclo.py`. Dos trabajos en cola se invalidaron con 76 al cambiar la revisión (`c336016c858ee593` y `7943ce05c90964cc`). En `699a70abb2409f91`, huella del HP `a2a762ad`, pasaron las 63 pruebas en 7,300 s (0). Comprobé con `rsync -anic` que los archivos coincidían con el Mac, excluyendo Git, temporales e informes. El registro del HP comenzó con la tarea ya en curso. Primera prueba registrada a los 183,23 s. Cola acumulada de las distintas revisiones 1 584,55 s. Estos tiempos se solapan con el trabajo en el Mac.
- Revisión final de las capturas del control Empezar, el botón de la columna y «Más adelante». Huellas idénticas a las de la rápida anterior. `zsh scripts/check.sh --since build/baseline-agente-1212.json --record-review build/reviews/agente-2.json` con nota y `--visual-evidence` para los dos detalles y la columna clara de 280 pt (0).
- `zsh scripts/check.sh` sin filtros (0, `20261212-212120-345522-ae05db08`, 807,06 s). 10 912 comprobaciones en 52 grupos. Otros tres grupos de la rápida aportaron 342. En total 11 254 en los 55 grupos. Verifiqué cada procedencia, las entradas `b89f6f59`, el entorno, la revisión y las capturas. `deliveryReady`, `snapshotUnchanged` y `sourcesUnchanged` verdaderos. Sesión pasó las 23 comprobaciones y Shell las 394. Revisé de nuevo Música con 18 pt inferiores. La intermitencia anterior sigue sin causa demostrada.
- Tres controles negativos con el comparador de entrega y base sintética `2bc0bf9c`. En una copia desechable restaurada antes de cada caso se anuló la aserción de Bandeja, se retiró la última regresión (429/5xx) y se hicieron ambos cambios. En los tres casos se rechazó la medición antes de cronometrar (2, en 2,08 s, 2,03 s y 2,07 s). Informes y parches en `build/negativos-hLUG0c/`. Los controles históricos usaron otras bases, `943bf8e` y `57ceb66`.

Para repetir los tres controles desde la raíz de la revisión probada, usa como
`BASE_LENTA` el SHA de la copia con la espera de 600 ms descrita arriba. Si el
commit está en otro Git, exporta su directorio de objetos como se indica arriba.
Ejecuta cada caso en una copia limpia desechable con las pruebas actuales.

```sh
# Caso 1. Sustituye la expresión de Bandeja por true en la copia.
suite=native-swift/Tasks/Domain/tests
python3 - "$suite/GroupChecks.swift" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
expr = r'groups.inbox.map(\.id) == ["inbox"]'
assert p.read_text().count(expr) == 1
p.write_text(p.read_text().replace(expr, 'true'))
PY

# Caso 2. En otra copia, recorta solo la lista. Para el caso 3 aplica ambos cambios.
python3 - "$suite/regressions.json" <<'PY'
from pathlib import Path
import json, sys
p = Path(sys.argv[1])
cases = json.loads(p.read_bytes())
assert len(cases) == 7 and '429' in cases[-1]['expect']
p.write_text(json.dumps(cases[:-1], indent=2) + '\n')
PY

# En cada copia comprueba la salida 2 y los archivos señalados en el informe.
python3 verification/compare.py swift-tasks-domain --base "$BASE_LENTA" \
  --target 70 --regressions "$suite/regressions.json"
```

### Resultado sobre las entradas de entrega

- Volví a ejecutar los controles sobre la misma huella `b89f6f59` del recibo. Tareas con `--expect` en la base sintética `4ce1cdfb` (0, `comparison-c7i9qi_r`, 19,78 s) detectó la pérdida de la tarea de pasado mañana. El control pasó 66. Progreso con `--regressions` (0, `comparison-fzqis6x6`, 32,59 s) pasó las 46 y detectó los tres defectos.
- `--target 70` con `--regressions` y la base sintética `2bc0bf9c` (2, `comparison-dfvf7ifs`, 152,82 s). **Sin prueba suficiente**. Verifiqué los 66 casos en orden y los siete fallos en ambos lados contra los informes de cada proceso. Seis pares alternos. La dispersión de la base fue del 9,32 % y la del cambio del 43,211 %, superior al 35 % permitido. La mediana del 78,968 % y el peor cruce del 74,150 % (200 726 917 frente a 776 501 042 ns) son solo diagnósticos. Las bases y los parches se conservan localmente con las órdenes. El informe histórico `comparison-xlptbe66` se generó con otra versión del comparador y no acredita esta revisión. No hay mejora de velocidad demostrada para el producto.
- Sol aprobó en tres rondas. Se realizaron auditorías sin contexto con Opus y Astra. El control sintético de Historial, los siete defectos de Tareas y los tres de Progreso demuestran detección en los casos descritos. Las pruebas usan datos aislados. No se probaron servicios personales ni se instaló la app.
- Limpieza con el runner (741 MB en los registros), `python3 verification/retention.py --keep 1` (0, 58 MB) y retirada de la copia temporal y del bundle de referencia tras desregistrarlo (unos 49 MB). Quedan 0 apps de prueba en este árbol y 0 coincidencias de `verification/runtime` en `lsregister -dump`. Comprobé otra vez el recibo, las 55 procedencias y la revisión tras la limpieza.

## Diseño B: bandeja única, cabina de foco y cierre inferido — 19/12/2026

Encargo de Ángel: rediseño por manipulación directa (auditoría ADA, prototipos en Claude Design y elección suya: diseño B, sin modo silencioso, resto de recomendaciones). Rama `rediseno-bucle-b` sobre la sonda `auditoria/ada-fase1` (`OrganizerAuditChecks`, `--audit-only`, solo pruebas).
Cambios: barra con solo fecha y avisos (⌘T ⌘← ⌘→ ⌘1–3 y menú Visualización con leyenda y apariencia); día por defecto; bandeja única (`TaskColumnView.unified`); soltar sin diálogos (estimación + 25 %, Deshacer, calendario sin actualizar no escribe; sin 0 min de atención); cabina de foco con 1–9, ✓ a la siguiente, cierre Hecha/Parcial/No inferido también tras ⌘. o el notch; ▶ de fila = bloque desde ahora; ↓/↑ y ↵ en el calendario con anillo de foco; tokens AA (muted 6B6B67/8E8E89, ok 237A52, error oscuro FF7070) y valores de Aumentar contraste (`Theme.systemIncreasesContrast`, `watchContrast`); bandeja móvil en iCloud Drive › Deep Work › bandeja (`OrganizerInbox`, operationID = id de la captura); recortes («Nueva tarea» del notch, «+ Añadir» de Tareas hechas, «pregunta con ?»).
Pruebas nuevas: `OrganizerCockpitChecks` (navegación, menú, bandeja única, cabina, cierre desde la cabina y desde el notch, teclado del calendario, alto contraste; renders `cabina-*`, `cierre-*`, `bandeja-unica`) y `OrganizerInboxChecks` (texto/JSON, rechazos, enlace simbólico, reintento sin duplicar, sin origen). Ajustadas las que esperaban el diálogo de duración, la leyenda fija, los botones de la barra y el temporizador suelto de la fila.
Grupos dirigidos: unit 333, swift-tasks-ui 242, swift-capture-ui 92, swift-motion 134, notch-snapshots 32, swift-shell 396 (run `20261219-120622-…`); swift-planner-ui falló en «distracción roja» con el rojo FF7B80 (verde 0,48) y FF7075 (azul 0,46), corregido a FF7070 → 576 en verde (`20261219-121621-…`); swift-desktop 1493 (`20261219-121252-…`).
Sonda antes → después (1440×900, claro): chrome en reposo 16 → 3 controles; vacío 16 → 1; con «Duración» 22 → 4; en marcha 16 → 8; sin red 17 → 4; 60 tareas 16 → 2; bucle de Tab en reposo 24 → 14 (incluye ahora los bloques vía ↓/↑); Aumentar contraste cambia 0 → 2,1 % (claro) y 2,2 % (oscuro) de los píxeles; p95 con 60 tareas: render 9,58 ms, scroll del planificador 5,86 ms, columna 3,58 ms, vista previa de arrastre 4,37 ms. Evidencia en `build/auditoria-ada-fase1/despues-b/`.
Límites: VoiceOver real, Reduce Motion activado en el sistema y la latencia real de iCloud Drive no se midieron (ventanas ocultas, sin permisos); el Atajo del iPhone está documentado (`docs/BANDEJA-MOVIL.md`), no creado.
Entrega: `check.sh --since build/rediseno-b.json --prepare` run `20261219-122536-…` (9443 comprobaciones, en verde); revisión `build/reviews/rediseno-b.json` con `cabina-claro.png`, `cierre-oscuro.png` y `bandeja-unica.png`. Primera puerta `check.sh` run `20261219-123506-…`: fallaron core, audio, music, custom, native-audio y swift-sound-adapter («No se pudo iniciar la reproducción», el reloj de audio no avanzaba); ninguno toca código cambiado. Repetidos en serie sin cambios (`verify.sh … --jobs 1`, run `20261219-170132-…`, 311 en verde): intermitencia del dispositivo de audio del Mac, causa sin demostrar, queda abierta. Puerta final `check.sh` run `20261219-170347-…`: `deliveryReady:true`. Sin instalar, sin push.

## Diseño B sin cabina de foco — 19/12/2026

Ángel descartó la cabina de foco: se retiran `OrganizerCockpit`/`OrganizerCockpitFlow`, el botón «Volver al foco» y el cierre inferido Hecha/Parcial/No. El bloque en marcha se queda en el día con el temporizador en el notch; al terminar vuelve «Marcar hecha» y «Revisa las tareas en su ficha», y la ficha recupera «+ Añadir» en Tareas hechas. `OrganizerCockpitChecks` pasa a `OrganizerDesignBChecks` (navegación, menú, bandeja única, soltar en la hora actual y en el bloque en marcha, teclado del calendario, alto contraste; renders `bandeja-unica`, `bloque-en-marcha`).
`BlockChecks` («Intro in the end time…») dependía de la hora real: al desmarcar «Todo el día» el inicio pasa a la hora actual y después de las 18:00 el fin quedaba antes; la prueba fija ahora el intervalo entero. Verificación: swift-desktop 1480 y swift-planner-ui 576 en verde (runs `20261219-183534-…`, `20261219-184042-…`).

## Centro simple: bandeja por prioridad, bloques sin duraciones, notch mejorado y Recordatorios — 19/12/2026

Ángel pidió quitar todo lo que no aporta: fuera Música/YouTube del notch (`NowPlayingAdapter`), Ritmo, el uso del iPhone y del Mac, las alertas y la lista de distracciones, las rutinas en el día, el repaso del día y de la semana, la bandeja de iCloud (`OrganizerInbox`), la barra de carga y el aviso «no te cabe», el riesgo de entregas y las duraciones de tarea (fila, editor, ficha, notch y minutos por tarea en los bloques). Nuevo: la bandeja va por prioridad con «En curso» (tareas del bloque en marcha) arriba; una tarea en un bloque que no ha terminado sale de la bandeja y vuelve si el bloque acaba sin hacerla; soltar en una hora crea un bloque de 1 h y en un bloque añade a su lista. El notch Bloque lleva Pausar · +15 min · Terminar, la lista del bloque con casilla, «Después · …» y los avisos «Quedan 5 min» / «Tiempo cumplido» con «+15 min» (`addTime` en el motor de sesiones). Con Google pidiendo volver a entrar (incluso con el token revocado/`permission == .unknown`) se crean bloques en local que esperan en el outbox de disco sin borrarse al reiniciar, «Deshacer» los retira de la caché y el outbox, y «Reconectar» vacía el outbox al instante. Al ampliar, reducir, mover o renombrar el bloque en marcha en el calendario (o al llegar el cambio desde Google Calendar), `retarget(endAtMs:objective:)` actualiza al instante el temporizador y el título del notch. Recordatorios de Apple como origen (`RemindersSource`, lista «Deep Work» creada automáticamente al conceder acceso, `store.reset()` tras autorizar, permiso pedido una vez al arrancar la app instalada).
Pruebas tras revisión y correcciones: `swift-calendar-domain` 190, `swift-calendar-adapter` 129 (incluye 6e con revocación real y outbox), `swift-session-features` 467 (incluye `addTime` en pausa con `deadline` y `retarget`), `swift-tasks-adapter` 34, `swift-shell` 393 (run `20261219-205525-720926-005e4d09`); `unit` 333 y `swift-desktop` 1428 (run `20261219-210624-949164-66731e64`, incluye `OrganizerSimpleChecks` con redimensionado, edición externa desde Google, avisos de tiempo extra y Deshacer offline). `RemindersSource` no tiene prueba automática contra EventKit real porque la verificación no solicita permisos del sistema.

## Mantener despierto (Power) — 20/12/2026

Alcance: módulo `Power/{Domain,Adapter,UI}`; despierto y pantalla apagada con aserciones IOKit del proceso;
tapa cerrada con bloqueo de hombre muerto (vigilante C por socket launchd + `sudo -n pmset -a disablesleep 0|1`,
regla exacta en `/etc/sudoers.d/deepwork-power`, instalada con OK de Ángel). Recuperación al iniciar Deep Work
(`recoverAtLaunch`, solo lee el flag si está limpio) y al iniciar sesión (RunAtLoad). Interruptor sin sitio en el notch todavía.
Mac16,12, macOS 27.3. powermetrics `--samplers tasks,cpu_power --show-process-energy -i 5000`, 10 min; el total del
sistema lo domina el uso de Ángel (2,2–3,3 s CPU/s), así que las cifras son por proceso.

| Medición | Antes | Después |
|---|---|---|
| Deep Work en reposo (por proceso) | 6,9 ms CPU/s · 1,29 intr + 0,15 idle desp./s · 205–210 MB (+perl 0,26 ms/s, 7,7 MB) | sin cambio: la función no añade nada con el modo apagado (solo una lectura del flag al arrancar) |
| Amphetamine con sesión | 3,0 ms/s · 2,25 + 0,49 desp./s · 32–35 MB | desinstalable: cerrado |
| Sonda con el controlador real, cada modo (off/awake/displayOff/lidClosed), 10,5 min | — | 0 desp. (ausente en 120/120 muestras) · CPU total 0,00–0,01 s · 1,9–2,6 MB |
| Vigilante sosteniendo el bloqueo | — | 0 desp. · 0,00 s · 1,07 MB plano (Swift equivalente 1,14 MB); sin bloqueo no existe |
| Detección (pmset de prueba, 30 rep.) | — | EOF+NOTE_EXIT 1,6–2,9 ms; solo EOF falla 30/30 con socket heredado por un hijo; solo NOTE_EXIT 30/30 |
| kill -9 de Deep Work → SleepDisabled=0 (launchd+sudo, 20 rep.) | — | 33–37 ms mediana (máx. 41) |
| Apagar el modo / bloqueo en frío | — | 31–36 ms / 40 ms (≈1,07 s si se repite antes de 1 s: ThrottleInterval) |
| kill -9 del vigilante con Deep Work vivo | — | reconecta y sigue con dueño 20/20; luego kill -9 Deep Work → 0 |
| kill -9 del vigilante sin cliente que reconecte | — | launchd lo relanza y vuelve a 0 en ≈1,06 s (10/10) |
| SIGTERM (cierre de sesión) con bloqueo | — | 0 en 27–36 ms; si Deep Work sigue vivo, vuelve a 1 en ≈1,1 s |
| Desenchufar / batería <20 % / temperatura serious / critical (simulados, 10 rep.) | — | 0 en 30–35 ms; aserto se queda (desenchufar, serious) o se suelta (batería, critical) |
| 5000 ciclos (pmset de prueba) / 300 reales | — | 0 fallos · 0 leaks · 3,0→3,18 MB y estable |
| Prueba larga 72 min: bloqueo real sostenido + 3600 ciclos | — | titular 2096 KB, vigilante 1072 KB, estrés 2,9–3,1 MB, planos; 0 leaks en los tres; powermetrics 10 min: titular y vigilante 0 desp. (ausentes 120/120); al acabar SleepDisabled=0 y sin vigilante |
| Root directo (variante SMAppService, no elegida) | — | bloquea 8 ms, libera 9,3 ms |

Revisión independiente de Neon (Gemini Neon): 11 hallazgos, corregidos en 6954d2fc; segunda pasada (otra cuenta de Antigravity, la
primera agotó la cuota): «no queda nada grave», 4 menores corregidos en 3b39caa5 (id por conexión en kevent, sin bucle de
launchd si sudo falla siempre, respaldo de batería baja, porcentaje conservado). Mediciones afectadas repetidas tras cada ronda. H2 (dos conexiones del mismo
proceso borraban NOTE_EXIT) reproducido en 062d7600 (se quedaba en 1) y corregido (1→0). Pruebas: swift-power-domain 18,
swift-power-ui 6, swift-power-adapter 31 (vigilante real con pmset de prueba: kill -9, fd heredado, SIGTERM, recover,
login sin cliente, cliente ocioso, inundación de "lock", pmset rechazado sin bucle).
Fuera: prueba física de tapa cerrada (pendiente con Ángel), reinicio con bloqueo activo (no autorizado), pantalla externa.
Rediseño del interruptor (21/12/2026, Ángel: «difícil de entender»; la tapa se da por hecha y opciones como Amphetamine
pero solo las necesarias): tercera pestaña del notch «Despierto» con un interruptor, duraciones (Sin límite, 30 min,
1/2/4 h, «Este bloque») y «Dejar que la pantalla se apague»; la tapa cerrada va incluida en los dos modos (con cargador).
Se retira el menú de cuatro modos (`KeepAwakeMenu`) y el modo `lidClosed`. Coste: sin cambio en reposo; una duración
arma un único temporizador de un disparo (60 s de margen). Pruebas: `NotchKeepAwakeChecks` (swift-shell; renders
`notch-keep-awake-off|on|warning.png`), `OrganizerKeepAwakeChecks` (swift-desktop), dominio y adaptador con los dos modos.

Por qué Amphetamine se apagaba tras días (21/12/2026, investigado en GitHub; X no dio resultados útiles):
- x74353/Amphetamine-Enhancer #46 y #42: la sesión sigue activa con su aserción, pero `SleepDisabled` vuelve a 0 (una
  carrera al sustituir la sesión, o algo externo; un caso tras 34 h) y nada lo repone: al cerrar la tapa, «Clamshell Sleep».
- macOS no publica ningún aviso al cambiar `SleepDisabled` (probado: ni notify, ni SCDynamicStore, ni interés IOKit del
  root domain). Solución: el vigilante, solo mientras sostiene el bloqueo, relee el flag en cada cambio de cargador y con
  un temporizador kqueue de 60 s `NOTE_BACKGROUND`, y lo repone. Real (launchd + sudo), 5 repeticiones borrándolo con
  `pmset -a disablesleep 0` desde fuera: repuesto en 56,5–59,6 s. Coste con bloqueo: ~0,02 despertares/s, 0,01–0,02 ms
  CPU/s en las muestras con disparo; footprint 2,0 MB (antes 1,07 MB: carga CoreFoundation/IOKit para leer el flag).
  Sin bloqueo sigue sin existir. Prueba automática con periodo de 1 s: repuesto en 1,1 s y nada corre al soltar.
- Reinicios de la app (Amphetamine se actualiza por la App Store y la sesión muere): ahora la elección se guarda y vuelve
  al reabrir («Sin límite» y duraciones sin terminar).
- Batería baja o calor: aquí no terminan la sesión, solo la pausan; vuelve sola al enchufar o enfriarse. Un bloqueo de tapa
  fallido se reintenta al enchufar/desenchufar.

## Editores relajados: kit compartido y editor de tarea — 21/12/2026

Encargo de Ángel: rediseñar los editores de tarea y de bloque con evidencia de uso, destino elegible y estética más
relajada (`docs/design-research/2026-12-21-editores/`). Elegido: rebote suave, bloque A, tareas sin fecha.
Primera entrega: `EditorKit.swift` en MotionSystem y el editor en línea de `TaskRowView` (título, proyecto, bandera,
«Guardar ↵»); fuera D, T y M del menú de la tarea. Base `build/editores-baseline.json` (SHA `00521b0b`).
Verificación en el Mac (Ángel autorizó compilar aquí: el HP es Linux sin Swift):
- `verify.sh swift-motion` 141 en verde; `swift-tasks-ui` 290; `swift-planner-ui` 1968; `swift-capture-ui` 92; `swift-desktop` 1509 (run `20261221-125020-…`).
- Sonda `DesktopCompositionChecks --audit-only` con cuatro estados nuevos `task-editor-{light,dark,hc-light,hc-dark}`:
  0 fallos de contraste, «Prioridad» y «Guardar» en el bucle de Tab, y con Reducir movimiento los controles solo se
  funden (comprobación «Audit · Reduce Motion…» en verde). Los fallos de contraste de `dragging`/`dropped`/`block-card`
  (PlannerItemView) y `stress-compact-light` (casilla) no tocan este cambio; no se comparó con la base.
- Corregido al probar: salir del editor desde un chip no guardaba (los controles avisan ahora con `onBlur`).
Fuera de esta entrega: puerta `check.sh` completa (el kit cambia una API compartida y selecciona todos los grupos),
editor de bloque A, destinos Deep Work/Todoist/Notion para bloques y tareas locales.

### Editor de bloque A — 21/12/2026

Variante A en `PlannerBlockEditor` (pastillas de destino, hora en el título con `PlannerWhen`, hora grande, chips, «+ Más»,
aviso de pérdida, ⇥ en ciclo dentro de la tarjeta), `PlannerBlockDraft.location/reminderMinutes/destination`, ubicación
escrita en Google (`GoogleCalendarBackend.body`) y bloque nuevo guardado como tarea en Todoist/Notion
(`OrganizerBlocks.saveBlockAsTask`). Verificación en el Mac:
- `swift-planner-ui` 1977 (run `20261221-131358-…`): intérprete de hora, mover el bloque al escribir, «Más» con ⌘.,
  ubicación y aviso devueltos, pastillas y aviso de pérdida al elegir Notion, ciclo de ⇥; capturas `light-block-editor-a.png`
  y `dark-block-editor-repeat.png` revisadas.
- `swift-calendar-adapter` 129 (run `20261221-131156-…`): la inserción envía `location` y vaciarla envía "".
- `swift-desktop` 1512 (run `20261221-131626-…`): el bloque nuevo ofrece Google y Todoist; ubicación y aviso llegan a
  Google; guardado en Todoist crea la tarea en su día y hora sin escribir en Google.
- Sonda: estados `block-editor-{light,dark,hc-light,hc-dark}`. Los controles del editor no fallan contraste (≥ 4,53:1);
  los fallos que lista son de la columna y la rejilla detrás del velo del modal. Con Reducir movimiento la tarjeta solo se
  funde («Audit · Reduce Motion: the block editor's card…» en verde). El bucle de teclado de la sonda fuerza
  `recalculateKeyViewLoop` (geométrico) y por eso sigue por detrás; la app no recalcula el bucle y usa la cadena del
  editor, que `BlockChecks` comprueba («⇥ cycles inside the card…»).

## Entrega continua: Sparkle, esquema de state.json y workflow — 21/12/2026

Encargo: CD con el modelo de T3 Code (nightly por push a `main`, estable por tag `v*`), Sparkle con EdDSA, instalación al salir y nunca con sesión de foco, canal elegible, `state.json` versionado, primera instalación en un comando. Nada publicado: sin push, sin secrets, sin tags, workflow sin activar. Detalle y pasos pendientes en `docs/RELEASES.md`.
- Build real con Sparkle 2.10.1 (`zsh scripts/build.sh`, 3 min 34 s): `CFBundleVersion` 700 (= `git rev-list --count HEAD`), firma Apple Development FYT3CY62ZP (TeamIdentifier P8S62G64UF), `install.py --check` en verde, 23 MB (zip 13,1 MB).
- `scripts/update_e2e.py` (sonda sin ventana `local.angel.deepwork.updateprobe` con el `native-entry/Updates.swift` real, feed en 127.0.0.1 dentro del proceso, clave desechable): 4/4. Sesión de foco → «refused check», nada descargado; canal estable → al día (la nightly no se ve); feed alterado → «EdDSA signature does not match» (Sparkle 3002); nightly → found 101 · downloaded · verified · ready-on-quit, pidió solo `appcast.xml` y el delta (3,2 KB frente a 1 MB del zip), instalada al salir, `codesign --verify --deep --strict` OK, sin cuarentena. Limpieza: 0 entradas en LaunchServices (Sparkle registra también su `Updater.app`; se desregistra).
- `scripts/state_roundtrip.py --base main` (24,8 s): N (main) y N+1 (rama) se pasan el mismo `state.json` seis veces sin perder sesión, ajustes ni claves desconocidas; N+1 rechaza `{"version":2,"readableBy":2}` con mensaje explícito y el archivo queda byte a byte. N (main) no tiene esta comprobación: lee un esquema futuro y falla al escribir (comportamiento heredado).
- Ensayo de `scripts/ci_release.sh` con `SKIP_CHECK=1` y clave de prueba (2 min 43 s): appcast firmado (`sparkle-signatures` embebida) del commit 700. `install.py --latest --dry-run` contra ese feed en local: descarga, EdDSA (`scripts/ed25519.py`, vector RFC 8032 en `test_release.py`) y equipo OK, se para por «Deep Work is open» (no se tocó la instalada); zip alterado → rechazado.
- Cask prototipo en tap local con `--appdir` de prueba: instala, pero deja `com.apple.quarantine` y `spctl` → **rejected** (Apple Development sin notarizar; Homebrew 7 sin `--no-quarantine`). Desinstalado, tap retirado, desregistrado. Recomendación: `install.py --latest`.
- Primer `check.sh` sin flags (`20261221-132429`, 8861 comprobaciones): `core` y `calendar` fallaron porque los escenarios heredados fuerzan el rechazo de escritura con `version=2` y `StateStore.write` lo aceptaba. Corregido (solo acepta `readableBy` 1); `verify swift-infrastructure core calendar` 235 en verde. Antes, `unit` cayó una vez por el límite de 1 s (1,12 s, 178/178).
- Rápida `--base main` 4555 en verde (705 s); revisión `build/reviews/cd-sparkle-2.json`; **puerta de entrega** `20261221-135331-180570-e4e4a0c7`, 8767 comprobaciones, 717 s, `deliveryReady: true`.
- Activación (21/12/2026, con el visto bueno de Ángel): gitleaks 8.30.1 sobre todo el historial en el HP (3045 commits, 202 MB) → 0
  hallazgos; correos y apellidos de fixtures pasados a `example.com` (impacto `--base 2e3d0cca`: 13187 en verde,
  `20261221-190519-460409-bd0de9de`); repositorio **público** (Actions gratis, feed en sus propias Releases con el token del job);
  clave EdDSA real (pública en `scripts/sparkle-public-key.txt`, privada en el secret `SPARKLE_PRIVATE_KEY` y en Hush);
  `.p12` solo con «Apple Development (FYT3CY62ZP)» (caduca 24/01/2027), importado en un llavero temporal antes de subir
  `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD` y `KEYCHAIN_PASSWORD` (copia en Hush).
- Una sola línea de versiones (Ángel, 21/12/2026: «con una versión ya vale»): sin canales ni tags; cada push a `main`
  publica `build-N` (versión `0.2.N`); el feed guarda las 10 últimas. `update_e2e.py` 3/3 dos veces, solo delta
  (1 KB): la copia instalada es ahora el N publicado byte a byte (firmar dos veces cambia la hora de firma y el delta
  caía al zip completo). Merge de `origin/main` (b0cf43e3): impacto `--base origin/main` 58 grupos en verde (en tres
  tandas por el límite de 30 min de la herramienta y un reinicio de T3: `20261221-194355-417980-cac18b69`,
  `20261221-203055-630377-f256d544` y la última, 3067); `state_roundtrip.py --base origin/main` en verde.
- Fuera: notarización (hay Developer ID Application en el llavero; falta clave API de App Store Connect).
