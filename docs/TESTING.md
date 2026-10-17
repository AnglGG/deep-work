# Testing

## Ciclo rápido y paralelismo

`zsh scripts/check.sh` ejecuta Node + las pruebas Python de herramientas y los
grupos afectados por `git diff main` (rama, índice, working tree y untracked).
`--working-tree` compara con HEAD; `--base <ref>` cambia la base; `--dry-run`
explica archivos/grupos. `--group <nombre>` fuerza selección y mantiene unitarias.
El mapa conservador se mantiene en `verification/groups.py`: contratos,
composición y archivos desconocidos amplían a toda la suite.

`verify` actualiza automáticamente una build obsoleta mediante huellas de
contenido y un lock compartido con build/check. Una eliminación o contenido
cambiado con mtime antiguo también invalida. Web/música solo actualizan recursos
y firma; Swift se compila si cambia native o la receta. `build.sh` sigue
forzando una build completa; `build.sh --incremental` reutiliza la vigente.

`zsh scripts/verify.sh --jobs 2` ejecuta grupos independientes en paralelo
(valor por defecto 2); `--jobs 1` conserva ejecución sin solapamientos. Las
cadenas restore permanecen ordenadas. Cada grupo tiene directorio, bundle ID,
preferencias y binarios auxiliares propios; las WebViews usan almacenes
nonPersistent y no necesitan puertos. `SERIAL_GROUPS` documenta por qué audio,
calendario y escenarios con audio real deben ejecutarse solos. Apariencia
selecciona silencio explícito antes de iniciar una sesión, por lo que puede
compartir el tramo paralelo; sus controles YouTube usan el stub. Un lock también
serializa los grupos de `SERIAL_GROUPS` entre dos runners del mismo repositorio.
Las copias de verificación se firman ad-hoc; no alteran la firma de la build de desarrollo.
Los grupos independientes más largos arrancan pronto cuando jobs > 1; unit
sigue primero y jobs=1 conserva el orden solicitado. Los procesos tienen deadline
de 120 s (300 s para las dos bolsas de 91 vídeos
de `youtube-shuffle`, cuyo baseline supera 120 s); los deadlines JS de cada
aserción se conservan. El log y `result.json` conservan fallos.
`--repeat N` registra cada intento, sin reintentos automáticos ni ocultar rojos.

**Obligatorio antes de integrar en main:** `zsh scripts/verify.sh --jobs 2`
completo con retorno 0. El ciclo rápido solo proporciona feedback durante la
iteración. Evidencia por grupo en `<run>/<grupo>/`, resumen y tiempos en
`<run>/summary.json`; los intentos repetidos viven en `repeat-NNN/`.

## Test Strategy

Fases 1–5 web, 17/10/2026. Núcleos por dominio en `web/session`, `progress`, `sound`, `calendar` y `shared/format.js`. `node --test tests/unit` ejecuta las pruebas rápidas sin dependencias; también puede ejecutarse un único `tests/unit/<dominio>.test.js`. Las caracterizaciones iniciales evaluaban las funciones existentes antes de extraerlas; ahora importan los módulos de producción. No se conserva copia del monolito ni se mide porcentaje de cobertura.

`unit` va primero en la suite completa y también funciona sin build: `scripts/verify.sh unit`. Guarda TAP, número de pruebas y duración real del proceso Node en `unit.tap` y `unit.json`; exige menos de un segundo. Las e2e siguen ejecutándose en WKWebView real con puentes nativos, estado aislado y dobles para servicios externos.

- Iteración: `scripts/verify.sh <grupo> [<grupo>…]`; `scripts/verify.sh --list` muestra los grupos. Cada grupo ejecuta sus fixtures y restauraciones en orden y comparte estado solo dentro de su cadena. Se validan únicamente los informes seleccionados.
- Puertas baratas en cada ejecución: `node --check` de todos los módulos web, `plutil` y `codesign` (solo grupos e2e), más ausencia de permiso de Apple Events en el plist. Los grupos desconocidos fallan antes de lanzar procesos de la app.
- Tras cambios de `native/` o `web/`: `zsh scripts/check.sh` actualiza automáticamente. Al finalizar: `scripts/verify.sh` completo. En esta fase se permite una pasada completa; una repetición exige un fallo o cambio que la justifique.
- `--verify` sin `--live-notch`: política `.prohibited`, ventana oculta, sin panel del notch, item de barra invisible. Audio nativo con `outputMuted:true` y ganancia real 0; volumen lógico conservado. Los informes prueban invisibilidad, silencio y `becameActive:false`. Música fija además volumen lógico 7 con ganancia 0. El contador sigue conservando texto y tooltip verificables.
- YouTube usa `youtube-stub.js`, sin red. Calendario usa el backend falso persistido como `calendar-fake.json`: no instancia EventKit real ni pide permisos. `calendar-live.js` dentro del grupo `calendar` se ejecuta con `--verify` sobre ese falso, pese a su nombre.
- `native-audio.swift` usa AVAudioPlayer real silenciado, WAV de fixtures y biblioteca temporal. La reproducción y su reloj sí avanzan; escuchar altavoces no forma parte de la prueba.
- La suite completa genera nueve PNG de notch fuera de pantalla usando `NSHostingView.cacheDisplay`, sin construir un panel ni ordenar una ventana al frente. `notch-snapshots.json` acredita ausencia de ventanas visibles y activación. Los grupos aislados omiten este paso.
- `summary.json` registra grupos y número de checks. Un fallo en un proceso, una aserción o un informe produce retorno no cero. Cada prueba conserva JSON, PNG y estado aislado en `verification/runtime/<fecha>/`; no usa la app instalada ni datos personales.

### Puntos de cambio, efectos y seams

`start/pause/resume/finish → state.active → render/renderClock + requestAudio + persist → puentes nativos → state.json`; guardar valoración afecta además historial, totales y sincronización de calendario. Por eso el grupo `core` incluye reinicios y el grupo `calendar` borrado/deshacer/reintentos.

Seams existentes: argumentos `--verify`/directorio de salida, inyección de estado inicial, `verifyLifecycle` para órdenes y notificaciones, stub de YouTube y backend falso de calendario. Los módulos puros reciben datos y reloj; store, player y cliente reciben sus adaptadores. Las vistas reciben callbacks de la composición. `LocalAudioController` mantiene el seam de ganancia silenciada de fase 1. Para módulos ES, verify espera hasta cinco segundos a que exista deepWork antes de ejecutar los scripts.

## Safety Net Map

Mapa leído de los checks reales de `verification/runtime/20261017-130719/` y de sus scripts, ampliado con los checks de esta fase. Los nombres de pruebas describen lo observado; «EventKit finds saved event» en el backend falso no demuestra EventKit real. La presencia de un módulo en la tabla no autoriza modificar los huecos sin caracterizarlos primero.

| Module | Pinned behaviors | Test files | Gaps |
|---|---|---|---|
| Sesión y persistencia (`web/session/` + `state/store.js`, puente `native/main.swift`) | Inicio, cuenta atrás, pausas excluidas, distracciones, revisión/continuación, guardado, recuperación pausada, cierre/suspensión simulados, límite al objetivo, checkpoint, preferencias tras reiniciar | `smoke.js`, `restore.js`, `controls.js`, `restore-controls.js`, `background.js` (`core`) | Suspensión física y atajos con teclado global; historial JSON corrupto y fallos de escritura no tienen casos dedicados en esta suite |
| Duración y objetivo (`web/session/`) | Editor con Intro/Espacio/Esc/flechas, rechazo de vacío/0/negativo/decimal/>1440, extremos 1/1440, presets, bloqueo durante sesión, objetivo vacío, persistencia y sugerencias de objetivos únicas hasta ocho | `custom-session.js`, `custom-restore.js`, `custom-ready.js`, `smoke.js` | Validación/formato cubiertos por unitarias; teclado y DOM siguen en e2e |
| Progreso, entrenamiento y valoración (`web/progress/`, `session/`) | Historial, totales tras borrar/deshacer, meta y gráfico de siete días, subir meta, sugerencias subir/bajar/mantener, caducidad de deshacer 8 s, nota y calidad | `smoke.js`, `restore.js`, `progress.js`, `review.js` | Día local, cambio de año y DST cubiertos en unitarias; cambios de zona del sistema durante una sesión siguen sin prueba específica |
| Audio y música (`native/audio.swift` + JS/puente) | Reloj nativo, ruido blanco/rosa/marrón, bucle real de 10 s y RMS 0,18, pausa/reanudación/stop, selección/next/previous, delegate al acabar, importación parcial, índice corrupto, archivos ausentes, biblioteca vacía y restauración sin original | `audio.js`, `music.js`, `music-restore.js`, `native-audio.swift` | Escucha subjetiva, dispositivos/salida física y errores de hardware; tests WAV no acreditan todos los codecs admitidos |
| YouTube (`native/youtube.swift` + JS) | Creación diferida y destrucción de WebView, polling, volumen, errores 100/101/150/2/5, dos reintentos y recuperación, pausas, persistencia índice/segundo; bolsa de 91 IDs sin repetir, recarga, historial y cambio de lista | `youtube.js`, `youtube-restore.js`, `youtube-shuffle.js`, `youtube-shuffle-restore.js`, `youtube-stub.js` | Servicio/red/reproductor YouTube real, anuncios y cambios del proveedor; comportamiento solo acreditado con stub |
| Calendario (`native/calendar.swift` + JS) | Apagado por defecto, permisos y selección simulados, contenido/fechas/notas/sin alarmas, no backfill, idempotencia, fallos pendientes y retry, borrar/deshacer serializados, selección perdida y reinicio | `calendar.js`, `calendar-restore.js`, `calendar-live.js` con falso, `calendar-appearance.js` | Permiso real, almacén EventKit, llegada a Google y latencia; errores del sistema solo simulados |
| Apariencia y accesibilidad web | Contraste de texto secundario y placeholder en claro/oscuro, etiquetas concretas, controles y calendario en 420×520, sin overflow, reglas CSS de movimiento reducido y animaciones acotadas | `appearance.js`, `motion.js`, `progress.js`, `review.js`, `custom-ready.js`, `calendar-appearance.js` | VoiceOver, navegación completa asistida, fluidez/animación real: `--verify` desactiva movimiento CSS; no es una auditoría AA completa |
| Menú y notch (`native/main.swift`, `native/notch.swift`) | Texto y tooltip coinciden con contador en controls/restore-controls/background; órdenes del notch por puente; nueve renders fuera de pantalla; invisibilidad y ganancia cero en verify (nuevos) | `controls.js`, `restore-controls.js`, `background.js`, `music.js`, informes nativos y `notch-snapshots.json` | Hover, clic real, capas sobre pantalla completa y múltiples pantallas no ejercitados por la suite silenciosa; PNG no se compara con golden master |
| Runner (`scripts/verify.sh`, `verification/runner.py`) | Selección de grupos/dependencias, fixture WAV antes de música, validación de informes seleccionados, retorno no cero en errores, grupos listados, total por grupo | Ejecución `music`, `--list`, rechazo de grupo desconocido y suite completa | No hay CI remota configurada; procesos limitados a 120 s (300 s en shuffle); interrupción del runner pendiente de caracterización |

### Unitarias por dominio y límites

| Módulo | Comportamientos fijados | Pruebas |
|---|---|---|
| Formato | Redondeo ceil del reloj, segundos/hora/minutos, 1 y 1440 minutos | `tests/unit/format.test.js` |
| Estado | Prioridad nativa, fallback localStorage, JSON inválido, valores por defecto, recuperación pausada, persistencia/fallo de adaptador | `tests/unit/state.test.js` |
| Progreso | Fechas locales, siete días, totales, medianoche, DST/año, entrenamiento y duraciones custom, objetivos únicos hasta ocho y exportación | `tests/unit/progress.test.js` |
| Sesión | start/pause/resume/distraction/finish/review, elapsed/remaining, tope objetivo, reloj hacia atrás, inmutabilidad y validación 1–1440 | `tests/unit/session.test.js` |
| Calendario | Destinos desaparecidos, payload íntegro, undo pendiente con calendario apagado, eliminación fallida sin bloquear otra restauración | `tests/unit/calendar.test.js` |
| Sonido | Selección, reproducción pendiente, respuesta obsoleta/no solicitada, pistas y persistencia de reanudación YouTube | `tests/unit/sound.test.js` |
| Arquitectura | Núcleos sin DOM/window/adaptadores; acceso único a webkit; vistas sin importar clientes/players | `tests/unit/architecture.test.js` |

Las pruebas de calendario y sonido incluyen un caso de sus adaptadores con transporte inyectado, sin DOM, sonido ni servicios. Las unitarias de fecha trabajan con reloj local explícito; para repetir en otra zona: `TZ=Europe/Madrid node --test tests/unit/progress.test.js`. No acreditan cambios de zona durante una sesión real.

El diagnóstico aislado de carga ES y estado usa WKWebView, inyección nativa y localStorage bajo `deepwork://app/`, además de comparar exactamente las propiedades de deepWork. Sus evidencias se registran al cierre. El esquema está limitado a recursos de web del bundle; no se amplía CSP ni navegación remota.

## Characterization Backlog

- [x] Fijadas y extraídas reglas de formato, duración, sesión, totales, sonido y calendario con `node --test`.
- [ ] P1, implementación posterior: caracterizar carga de `state.json` ilegible, fallo de escritura nativa y preservación del historial con fixtures aislados; conservar cualquier comportamiento observado y registrar fallos por separado.
- [x] Fijados límites de día local, siete días en DST, mes/año y payload temporal del evento. Cambio de zona durante sesión y cálculo EventKit quedan pendientes en native.
- [ ] P2, Ángel: decidir si autoriza más adelante pruebas reales de EventKit/YouTube; no necesarias para cerrar la red offline ni autorizadas por este documento.
- [ ] P2, Ángel: reservar una sesión futura para VoiceOver, hover/clic del notch y animación, cuando pueda ceder el primer plano.

## CI Gates

No hay CI instalada. La puerta local es build + grupo afectado durante la iteración + suite completa antes de entregar. Un build verde por sí solo no acredita comportamiento. No se instalan hooks, agentes ni programaciones. Evidencia y resultado final en `verification/RESULTS.md` y en el tracker; los huecos anteriores permanecen fuera del alcance de refactors hasta fijarlos.

## Evidencia final de la extracción web

Primera completa: 411 verdes. Segunda sobre HEAD final: timeout de youtube-shuffle-restore; retry puntual del mismo estado, cinco checks verdes. Grupos restantes completados por separado. **412 casos finales comprobados de forma repartida**, incluidos **25 unitarios en 0.072688 s**, sin tercera invocación completa. Puerta cerrada por el coordinador: tercera completa sobre el HEAD final, código 0, **412 checks**, `verification/runtime/20261017-152437-953268/`. Intento fallido anterior: `verification/runtime/20261017-143631-741247/validation-summary.json`. No se oculta ni reemplaza el informe fallido. WEB-04 conserva el síntoma y su causa no aislada. Contrato/origen/estado: siete checks en `verification/runtime/20261017-142922-946899-module-storage/`.
