# Testing

## Producto Swift y referencia legacy

`swift-integration` ejecuta módulos reales sobre disco aislado y Calendar externo
fake durable; corta procesos en límites del journal/outbox y comprueba replay.
`swift-desktop` compila el grafo de producción y su entrada, empaqueta/firma una
copia ad hoc, sustituye solo la entrada por el harness inyectado y ejecuta vistas
reales en ventanas ocultas. Captura ambos tamaños/temas, planes, agenda, Sonido,
Historial y lifecycle. Nunca invoca las factories personales.

`build.sh` genera el producto Swift con la firma de desarrollo estable; el runner
legacy usa `build/legacy-reference/Deep Work.app` y sus escenarios originales. Sus
verdes caracterizan referencia, no prueban la nueva composición. No hay web de
producto en el bundle Swift. YouTube real/EventKit real no se ejercitan con estas
fixtures; se compilan sus adaptadores. No confundir compilación con esos servicios.



## Contratos de módulo y preparación de entrega — 23/10/2026

Fuente ejecutable: `verification/contracts.py`; `check.sh --contracts` muestra
responsabilidades, estado, API, consumidores y niveles quick/integration/visual.
Las reglas específicas preceden fallbacks; desconocidos, persistencia, composición,
protocolo y verificador siguen ampliando. Las guardas comprueban que todos los
archivos de producción tengan dueño y que los grupos declarados existan. El
registro es un mapa mantenido, no una demostración automática de aislamiento.
Las guardas de arquitectura existentes siguen protegiendo imports y escrituras.

Flujo de una tarea (los nombres de archivos de salida deben ser únicos):

```sh
zsh scripts/check.sh --snapshot build/tarea-base.json
# Implementar/iterar; el baseline incluye el trabajo previo sin commit.
zsh scripts/check.sh --since build/tarea-base.json --quick
# Si cambia interfaz, obtener y revisar los estados renderizados pertinentes:
zsh scripts/check.sh --since build/tarea-base.json --prepare
# Tras revisar diff y resultados; añade --visual-evidence <PNG_REAL> si cambió UI:
zsh scripts/check.sh --since build/tarea-base.json --record-review build/reviews/tarea.json --note 'Decisiones y casos revisados'
zsh scripts/check.sh
```

`--quick` ejecuta solamente feedback pertinente; `--prepare` añade visuales, sin
arrancar integraciones lentas por rutina. Ambos conservan fallos y no certifican
entrega. Un grupo rápido fallido se diagnostica antes de cerrar. Para una prueba
manual puntual sigue disponible `verify.sh <grupo>`; una completa manual no es
un requisito adicional de entrega.

Antes de iniciar grupos costosos, `check` exige una revisión trazable con feedback
verde pertinente. Comprueba hashes de código/tests/fixtures/herramientas, entorno,
reportes y PNG referenciados. Una captura debe pertenecer a un grupo verde vigente
aplicable al cambio. El campo note declara lo que el agente revisó; el programa no
puede demostrar comprensión del diff ni decidir si un diseño es bueno. No es una
solicitud de permiso al usuario. Una edición posterior invalida esa revisión y
solo se repite evidencia afectada. Si ya hay toda la cobertura y solo falta unit,
no se exige otra revisión/captura ni una suite completa.

Los módulos UI tienen recorridos cortos independientes: session-ui (editor,
modo, inicio/pausa), progress-ui (foco de días, totales, paginación, borrar/Undo),
sound-ui (fuentes por teclado, volumen y preferencia), calendar-ui (visibilidad,
foco, refresh y aviso con sesión activa), youtube-library (edición y lista).
Usan WKWebView real oculto y fixtures; no acreditan teclado físico, VoiceOver,
servicios reales ni recuperación tras cerrar el proceso. Las reglas puras de
cada dominio/State se comprueban con Node; native-policy cubre políticas Foundation.

Los grupos existentes se han descompuesto conservando las 168 instancias de
escenario de F1 y el nuevo calendar-segments de F2 y sus directorios/temas; una regresión fija esa cobertura previa. No se
han separado cadenas que compartan estado: core conserva ocho escenarios;
calendar conserva escrituras/restauración; calendar-planning conserva
upcoming/restore. Las matrices viven en calendar-appearance, youtube-appearance,
dial-appearance y stopwatch-appearance. Las visuales de Calendario siguen en
serie: también ejecutan casos de sesión y reproducción de música local.

Cambiar calendar-view requiere calendar-ui, integración calendar/planning y
calendar-appearance; no arrastra core ni toda appearance por el solo nombre del
módulo. Cambiar el cliente/ledger conserva sus consumidores más amplios. Cambiar
CSS local de YouTube requiere sus recorridos y youtube-appearance; el CSS global
conserva todas las matrices consumidoras. No se reducen assertions ni umbrales.

## Ciclo rápido y paralelismo

Biblioteca YouTube: `zsh scripts/verify.sh youtube-library` comprueba pegado,
deduplicación, metadatos/pausa sin reemplazar filas, borrador y selección de texto,
Intro/Cancelar/Escape, borrado y Deshacer en WKWebView real sin reproducir medios.
Es feedback rápido de la vista; `youtube` conserva integración con el reproductor.
Las guardas unitarias protegen el alcance de los selectores de
`web/sound/youtube-library.css` y las pruebas de tooling su selección por impacto.
Los estilos compartidos de `web/style.css` conservan su alcance transversal.

`zsh scripts/check.sh` es la puerta de entrega: ejecuta Node + las pruebas Python
de herramientas y los grupos sin evidencia verde vigente para las entradas actuales.
Reutiliza resultados por contenido y entorno, incluidos grupos verdes de una pasada
que falló en otro grupo. No añade una completa final si la cobertura ya está acreditada.
`--working-tree` compara con HEAD; `--base <ref>` compara con esa referencia;
ambos son feedback, no certifican la entrega. `--dry-run` explica la selección.
`--group <nombre>` fuerza selección de feedback y mantiene unitarias.
El mapa conservador se mantiene en `verification/contracts.py` (cadenas en groups.py): contratos,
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
de `youtube-shuffle`; guardia conservada aunque el recorrido representativo ya sea más corto); los deadlines JS de cada
aserción se conservan. El log y `result.json` conservan fallos.
`--repeat N` registra cada intento, sin reintentos automáticos ni ocultar rojos.

**Obligatorio sobre la versión final antes de entregar código, instalar o integrar en main:**
`zsh scripts/check.sh` sin flags de feedback, con retorno 0 y
`delivery.json` con `deliveryReady:true`. No ejecutes después una completa por rutina.
Si falta evidencia compatible, la puerta ejecuta los grupos necesarios, hasta toda
la suite. Evidencia por grupo en `<run>/<grupo>/`, resumen y tiempos en
`<run>/summary.json`; los intentos repetidos viven en `repeat-NNN/`.

## Test Strategy

Fases 1–5 web, 17/10/2026. Núcleos por dominio en `web/session`, `progress`, `sound`, `calendar` y `shared/format.js`. `node --test tests/unit` ejecuta las pruebas rápidas sin dependencias; también puede ejecutarse un único `tests/unit/<dominio>.test.js`. Las caracterizaciones iniciales evaluaban las funciones existentes antes de extraerlas; ahora importan los módulos de producción. No se conserva copia del monolito ni se mide porcentaje de cobertura.

`unit` va primero en la suite completa y también funciona sin build: `scripts/verify.sh unit`. Guarda TAP, número de pruebas y duración real del proceso Node en `unit.tap` y `unit.json`; exige menos de un segundo. Las e2e siguen ejecutándose en WKWebView real con puentes nativos, estado aislado y dobles para servicios externos.

- Iteración: `scripts/verify.sh <grupo> [<grupo>…]`; `scripts/verify.sh --list` muestra los grupos. Cada grupo ejecuta sus fixtures y restauraciones en orden y comparte estado solo dentro de su cadena. Se validan únicamente los informes seleccionados.
- Puertas baratas en cada ejecución: `node --check` de todos los módulos web, `plutil` y `codesign` (solo grupos e2e), más ausencia de permiso de Apple Events en el plist. Los grupos desconocidos fallan antes de lanzar procesos de la app.
- Tras cambios de `native/` o `web/`: `zsh scripts/check.sh` actualiza automáticamente. Al finalizar: `check.sh` sin flags de feedback, después de revisar diff y PNG. Un fallo exige diagnóstico y repetir los grupos cuya evidencia falta o se invalida; no invalida automáticamente los demás.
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

No hay CI instalada. La puerta local vigente es `zsh scripts/check.sh`: unitarias y verificación por impacto con evidencia verde de los demás grupos. La completa se selecciona ante cambios compartidos/desconocidos o falta de evidencia compatible. Un build verde por sí solo no acredita comportamiento. No se instalan hooks, agentes ni programaciones. Evidencia y resultado final en `verification/RESULTS.md` y en el tracker; los huecos anteriores permanecen fuera del alcance de refactors hasta fijarlos.

## Evidencia final de la extracción web

Primera completa: 411 verdes. Segunda sobre HEAD final: timeout de youtube-shuffle-restore; retry puntual del mismo estado, cinco checks verdes. Grupos restantes completados por separado. **412 casos finales comprobados de forma repartida**, incluidos **25 unitarios en 0.072688 s**, sin tercera invocación completa. Puerta cerrada por el coordinador: tercera completa sobre el HEAD final, código 0, **412 checks**, `verification/runtime/20261017-152437-953268/`. Intento fallido anterior: `verification/runtime/20261017-143631-741247/validation-summary.json`. No se oculta ni reemplaza el informe fallido. WEB-04 conserva el síntoma y su causa no aislada. Contrato/origen/estado: siete checks en `verification/runtime/20261017-142922-946899-module-storage/`.


## Entradas congeladas y base de tarea (21/10/2026)

`check.sh --snapshot build/task-baseline.json` captura hashes del estado real,
incluidos archivos ya modificados/sin seguimiento; rechaza sobrescribir una base.
`check.sh --since build/task-baseline.json --dry-run` muestra el delta posterior
y la regla que elige cada grupo. Las comparaciones con main/HEAD siguen disponibles
para alcance acumulado. Las reglas específicas se resuelven antes del fallback
por dominio; protocolo/composición desconocidos conservan selección completa.

El runner copia native/web/music/scripts/tests/verification (excluye runtime y
cachés) a `<run>/inputs/`, comprueba coherencia con la build y ejecuta desde esa
copia tanto Node/Python como Swift y escenarios web. Un cambio del árbol actual
no mezcla versiones dentro de la prueba: queda reflejado en `sourcesUnchanged`.
`passed` requiere resultados verdes y `snapshotUnchanged`; entregar/instalar la
versión actual exige además `sourcesUnchanged:true`. No hay caché de verdes ni
se reutilizan resultados de otra versión. Un lock rechaza suites concurrentes.

La lista de unitarias se descubre automáticamente por `.test.js`: añadir una
regresión ya no depende de actualizar una lista manual. Las dos permutaciones
completas de 91 vídeos se comprueban en `native-policy` contra YouTubeQueue real,
sin esperar WebKit; `youtube-shuffle` conserva dos bolsas representativas de
cinco IDs por el puente nativo y los casos de pausa, errores, lista e inicio/restauración.
No se ha reducido el alcance de Google/EventKit real: sigue sin acreditarse por los stubs.


## Aislamiento por capacidades (21/10/2026)

La referencia vigente de responsabilidades está al inicio de ARCHITECTURE.
`state-access.test.js` ejercita restricciones de escritura, lectura tras reemplazos,
borrado/deshacer, rollback, bloqueo de operaciones simultáneas y respuestas tardías
de Calendario. Sonido se prueba con un puerto real restringido y callback de Sesión.
Las guardas de arquitectura recorren todos los módulos web y comprueban importación,
ciclos, escrituras en vistas y conexiones de composición. No hay linter adicional
ni instalación necesaria; estas comprobaciones van dentro de `unit`.

`native-audio` compila también PlaybackCoordinator y el motor YouTube con su
adaptador en memoria. Comprueba selección de proveedor, pausa local al pasar a
YouTube, rechazo de emisiones del motor inactivo y destrucción al volver. No prueba
YouTube real ni produce sonido. La suite web completa verifica consumidores de las
nuevas acciones sin modificar escenarios para acomodar fallos.


## Puerta de entrega por impacto — 22/10/2026 (vigente)

`check.sh` sin flags inventaría las entradas reales y busca grupos observados
verdes en los summaries del runner. Reutiliza un grupo solo si se ejecutó con todas sus tentativas
verdes, snapshot intacto, entorno igual (SO, Python, Node, Swift) y sin diferencias
de entradas que el mapa de impacto atribuya a ese grupo. No es una caché basada
en nombre de rama, fecha, mtime o mera declaración de éxito.

Un grupo fallido no invalida los grupos independientes verdes de su misma pasada;
se exige éxito y checks reales en cada tentativa de cada grupo reutilizado, además
de integridad del snapshot. Nunca se reutiliza el grupo que falla.

Ejemplo: una completa falla solo en `custom`; se corrige únicamente
`verification/custom-session.js`. El cierre con `check.sh` ejecuta `unit` y
`custom`, conservando los otros grupos verdes. Si `custom` ya pasó dirigido sobre
esas mismas entradas, el cierre solo ejecuta `unit`. Conserva el fallo original.

La evidencia puede proceder de distintas ejecuciones: cada grupo conserva su
propio snapshot observado. Los grupos afectados se ejecutan contra una nueva
copia congelada; antes de certificar se comprueba que coincide con la selección
y con el árbol actual. `delivery.json` junto al nuevo summary contiene ejecutados,
referencias de grupos reutilizados, hashes actuales y `deliveryReady:true`.
No significa que todos se hayan reejecutado juntos sobre el árbol actual.

Cambiar selector/runner/herramientas desconocidas invalida toda la evidencia por
impacto, por lo que su adopción necesita una completa. Después, una nueva edición
local de presentación de Historial requiere unit+progress-ui+core+appearance; cambiar acciones
incluye Calendario. Datos estáticos del gráfico no introducen efectos de sincronía.
Las dependencias por callbacks también cuentan: la coordinación externa de vistas
se ha movido a main para que progress-view no conozca Calendario ni session-view
renderice otros dominios. Se conservan contratos y efectos reales en composición.

`check --dry-run` explica la selección. Los modos `--base`/`--since`/`--working-tree`/
`--group` siguen sirviendo al desarrollo; no acreditan por sí solos toda la entrega.
Si cambian entradas durante la selección o ejecución, se rechaza el cierre y se
vuelve a seleccionar. Si se borran evidencias o cambia el entorno, se ejecutan de
nuevo los grupos sin evidencia. Las garantías dependen de mantener el mapa y las
guardas; ni una regla léxica ni una carpeta prueban aislamiento por sí solas.


La puerta de unitarias se ejecuta antes de los trabajos gráficos/audio del runner,
sin solaparse con ellos. Conserva su presupuesto de un segundo; si falla, los
otros grupos quedan explícitamente sin ejecutar y no se anuncia entrega. Esto
corrige la competición creada por el propio scheduler; no garantiza la latencia
bajo cualquier carga externa del Mac. El informe conserva TAP y el fallo temporal.


## Calendario F1 — 23/10/2026

`calendar-sync.test.js` prueba migración al configurar, lista vacía, selección
independiente/solo lectura, avisos tipados, rango transportado y estado de carga/error.
`session-preparation.test.js` cubre preparación desde todos los visibles.
`native-policy.swift` ejecuta el debounce real con reloj asíncrono y valida rangos,
valores ISO, límites y selección editable. `upcoming.js` usa CalendarFixture y el
mismo notifier nativo para verificar avisos por puente con sesión pausada, foco
estable, rango, lista vacía, refresh explícito/primer plano y persistencia al reiniciar.
Las matrices de apariencia conservan los tamaños/temas existentes.

No se instancia EventKit en estos escenarios: quedan pendientes el permiso real,
la política de refresh del sistema, latencia de CalDAV/Google, recepción de
EKEventStoreChanged del servicio y validación de reset sobre datos reales. La
simulación de primer plano comprueba su aviso por puente sin activar ninguna app.

### Calendario F2 correcciones + F3
`calendar-ui` prueba el cambio externo inmediato tras una lectura/escritura,
planes ajenos/con invitados intactos, firmas y rechazo de ediciones externas,
agenda hoy/mañana, inicio arbitrario con tipo de serie, confirmación/escape/mover/
deshacer y bloqueo durante sesión. `native-policy` aplica las mismas políticas
Foundation de escritura y movimiento a permisos/invitados y versiones obsoletas.
`calendar-appearance` añade agenda normal/compacta, claro/oscuro con foco nativo
emulado, sin eliminar escenarios F1/F2. Query y preparación se aíslan también en
Node. Solo fixtures: no invitados reales, recurrencias de proveedor o entrega a
Google; VoiceOver y teclado global no ejercitados por la ventana oculta.


### Calendario F4

`tests/unit/schedule.test.js` cubre rango local/DST, combinación sin duplicados,
permisos de lectura, tiempos efectivos al ampliar/recortar, índices al borrar,
Deshacer, rechazo de tramos abiertos/obsoletos/solapados y rollback de persistencia.
`calendar-sync.test.js` añade aislamiento de las tres consultas ante notificaciones.
`native-policy` usa CalendarOccurrence real para versiones, invitados y marcadores.
`calendar-ui` conserva F3 y añade schedule-ui: CRUD/teclado/confirmación/Deshacer,
menú Edición vía adaptador nativo, arrastre sintético de hueco, rechazo de recurrencia futura sin escrituras,
conflicto con las dos elecciones y mini-reloj activo en Historial/Calendario.
La matriz calendar-appearance añade día estrecho claro, semana ancha oscura,
popover, invitados de solo lectura, activo y conflicto. El único cambio de tamaño
lo solicita el fixture `verifyLifecycle`, nunca la navegación de producto.

Toda interacción se ejecuta en WKWebView real oculto, con estado/calendario aislados,
sonido silenciado y sin entrada global. PointerEvents y KeyboardEvents son sintéticos;
no acreditan un arrastre físico ni VoiceOver. EventKit/Google, permisos reales,
excepciones complejas de recurrencia y reinicio entre edición y Deshacer quedan
fuera de estos fixtures. Los cambios futureEvents y el borrado recurrente se rechazan antes de escribir,
sin token de Deshacer. La edición de una ocurrencia y el ajuste/restauración
del plan por Sesión siguen disponibles.

## Primer recorrido Swift aislado

`zsh scripts/verify.sh swift-session` compila los módulos Swift nativos macOS 14+,
firma ad-hoc un bundle LSBackgroundOnly y usa almacenes fixture distintos de los
personales. Ejercita reglas con reloj inyectado, botones AppKit, NSEvent locales,
entrada exacta, arrastre con cruce de cero, rollback, tramos, nota/undo, metadatos
restringidos y restauración en otro proceso. Comprueba que un consumidor no puede
construir internos ni escribir snapshots, y carga el JSON final con el store web
para contrastar la traza con las reglas actuales. No usa `window.deepWork`.

Genera 16 PNG (claro/oscuro × 560/420 × reposo/marcha/pausa/guardado), junto a
reportes y métricas contra cuatro referencias web congeladas y versionadas en
`verification/swift/reference`. Las diferencias numéricas se informan sin crear
un umbral nuevo de aprobación visual. Una captura o build no sustituye los eventos
y aserciones del recorrido. La revisión registra PNG de un grupo verde vigente.

El selector y los recibos incluyen `native-swift/`; contratos compartidos,
persistencia y herramientas amplían de forma conservadora. Los grupos legacy y
sus cadenas permanecen. `check.sh` sin flags sigue siendo la única puerta de
entrega; una ejecución dirigida no genera deliveryReady. El harness permanece
oculto/silencioso y no acredita servicios reales, primer plano, VoiceOver o hápticos.
