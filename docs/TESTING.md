# Testing

## Test Strategy

Fase 1, 17/10/2026. Núcleo: `web/app.js` (sesiones, duración y progreso). La red existente es principalmente e2e: JavaScript ejecutado en el WKWebView real de la app compilada, con el puente AppKit y persistencia en un directorio de pruebas. Se conserva esa red antes de extraer lógica. No hay pruebas unitarias de JS ni porcentaje de cobertura medido.

- Iteración: `scripts/verify.sh <grupo> [<grupo>…]`; `scripts/verify.sh --list` muestra los grupos. Cada grupo ejecuta sus fixtures y restauraciones en orden y comparte estado solo dentro de su cadena. Se validan únicamente los informes seleccionados.
- Puertas baratas en cada ejecución: `node --check web/app.js`, `plutil` y `codesign`, más ausencia de permiso de Apple Events en el plist. Los grupos desconocidos fallan antes de lanzar procesos de la app.
- Tras cambios de `native/` o `web/`: `zsh scripts/build.sh`. Al finalizar: `scripts/verify.sh` completo. En esta fase se permite una pasada completa; una repetición exige un fallo o cambio que la justifique.
- `--verify` sin `--live-notch`: política `.prohibited`, ventana oculta, sin panel del notch, item de barra invisible. Audio nativo con `outputMuted:true` y ganancia real 0; volumen lógico conservado. Los informes prueban invisibilidad, silencio y `becameActive:false`. Música fija además volumen lógico 7 con ganancia 0. El contador sigue conservando texto y tooltip verificables.
- YouTube usa `youtube-stub.js`, sin red. Calendario usa el backend falso persistido como `calendar-fake.json`: no instancia EventKit real ni pide permisos. `calendar-live.js` dentro del grupo `calendar` se ejecuta con `--verify` sobre ese falso, pese a su nombre.
- `native-audio.swift` usa AVAudioPlayer real silenciado, WAV de fixtures y biblioteca temporal. La reproducción y su reloj sí avanzan; escuchar altavoces no forma parte de la prueba.
- La suite completa genera nueve PNG de notch fuera de pantalla usando `NSHostingView.cacheDisplay`, sin construir un panel ni ordenar una ventana al frente. `notch-snapshots.json` acredita ausencia de ventanas visibles y activación. Los grupos aislados omiten este paso.
- `summary.json` registra grupos y número de checks. Un fallo en un proceso, una aserción o un informe produce retorno no cero. Cada prueba conserva JSON, PNG y estado aislado en `verification/runtime/<fecha>/`; no usa la app instalada ni datos personales.

### Puntos de cambio, efectos y seams

`start/pause/resume/finish → state.active → render/renderClock + requestAudio + persist → puentes nativos → state.json`; guardar valoración afecta además historial, totales y sincronización de calendario. Por eso el grupo `core` incluye reinicios y el grupo `calendar` borrado/deshacer/reintentos.

Seams existentes: argumentos `--verify`/directorio de salida, inyección de estado inicial, `verifyLifecycle` para órdenes y notificaciones, stub de YouTube y backend falso de calendario. La única separación nueva de producto es la ganancia silenciada de `LocalAudioController`, activada explícitamente en pruebas y con valor predeterminado normal sin silencio. No se extrae lógica de negocio en esta fase.

## Safety Net Map

Mapa leído de los checks reales de `verification/runtime/20261017-130719/` y de sus scripts, ampliado con los checks de esta fase. Los nombres de pruebas describen lo observado; «EventKit finds saved event» en el backend falso no demuestra EventKit real. La presencia de un módulo en la tabla no autoriza modificar los huecos sin caracterizarlos primero.

| Module | Pinned behaviors | Test files | Gaps |
|---|---|---|---|
| Sesión y persistencia (`web/app.js`, puente `native/main.swift`) | Inicio, cuenta atrás, pausas excluidas, distracciones, revisión/continuación, guardado, recuperación pausada, cierre/suspensión simulados, límite al objetivo, checkpoint, preferencias tras reiniciar | `smoke.js`, `restore.js`, `controls.js`, `restore-controls.js`, `background.js` (`core`) | Suspensión física y atajos con teclado global; historial JSON corrupto y fallos de escritura no tienen casos dedicados en esta suite |
| Duración y objetivo (`web/app.js`) | Editor con Intro/Espacio/Esc/flechas, rechazo de vacío/0/negativo/decimal/>1440, extremos 1/1440, presets, bloqueo durante sesión, objetivo vacío, persistencia y sugerencias de objetivos únicas hasta ocho | `custom-session.js`, `custom-restore.js`, `custom-ready.js`, `smoke.js` | Validación/formato sin DOM; no se mide churn por falta de commits |
| Progreso, entrenamiento y valoración (`web/app.js`) | Historial, totales tras borrar/deshacer, meta y gráfico de siete días, subir meta, sugerencias subir/bajar/mantener, caducidad de deshacer 8 s, nota y calidad | `smoke.js`, `restore.js`, `progress.js`, `review.js` | Cambios de zona horaria/día/DST y combinaciones de fechas no están fijados por una matriz específica |
| Audio y música (`native/audio.swift` + JS/puente) | Reloj nativo, ruido blanco/rosa/marrón, bucle real de 10 s y RMS 0,18, pausa/reanudación/stop, selección/next/previous, delegate al acabar, importación parcial, índice corrupto, archivos ausentes, biblioteca vacía y restauración sin original | `audio.js`, `music.js`, `music-restore.js`, `native-audio.swift` | Escucha subjetiva, dispositivos/salida física y errores de hardware; tests WAV no acreditan todos los codecs admitidos |
| YouTube (`native/youtube.swift` + JS) | Creación diferida y destrucción de WebView, polling, volumen, errores 100/101/150/2/5, dos reintentos y recuperación, pausas, persistencia índice/segundo; bolsa de 91 IDs sin repetir, recarga, historial y cambio de lista | `youtube.js`, `youtube-restore.js`, `youtube-shuffle.js`, `youtube-shuffle-restore.js`, `youtube-stub.js` | Servicio/red/reproductor YouTube real, anuncios y cambios del proveedor; comportamiento solo acreditado con stub |
| Calendario (`native/calendar.swift` + JS) | Apagado por defecto, permisos y selección simulados, contenido/fechas/notas/sin alarmas, no backfill, idempotencia, fallos pendientes y retry, borrar/deshacer serializados, selección perdida y reinicio | `calendar.js`, `calendar-restore.js`, `calendar-live.js` con falso, `calendar-appearance.js` | Permiso real, almacén EventKit, llegada a Google y latencia; errores del sistema solo simulados |
| Apariencia y accesibilidad web | Contraste de texto secundario y placeholder en claro/oscuro, etiquetas concretas, controles y calendario en 420×520, sin overflow, reglas CSS de movimiento reducido y animaciones acotadas | `appearance.js`, `motion.js`, `progress.js`, `review.js`, `custom-ready.js`, `calendar-appearance.js` | VoiceOver, navegación completa asistida, fluidez/animación real: `--verify` desactiva movimiento CSS; no es una auditoría AA completa |
| Menú y notch (`native/main.swift`, `native/notch.swift`) | Texto y tooltip coinciden con contador en controls/restore-controls/background; órdenes del notch por puente; nueve renders fuera de pantalla; invisibilidad y ganancia cero en verify (nuevos) | `controls.js`, `restore-controls.js`, `background.js`, `music.js`, informes nativos y `notch-snapshots.json` | Hover, clic real, capas sobre pantalla completa y múltiples pantallas no ejercitados por la suite silenciosa; PNG no se compara con golden master |
| Runner (`scripts/verify.sh`, `verification/runner.py`) | Selección de grupos/dependencias, fixture WAV antes de música, validación de informes seleccionados, retorno no cero en errores, grupos listados, total por grupo | Ejecución `music`, `--list`, rechazo de grupo desconocido y suite completa | No hay CI remota configurada ni prueba de interrupción/timeout del runner; un cuelgue del proceso requiere detenerlo externamente |

## Characterization Backlog

- [ ] P1, Ángel (decidir) / implementación posterior: fijar funciones puras de formato, duración y totales con casos sin DOM antes de extraerlas; candidatos para `node --test`.
- [ ] P1, implementación posterior: caracterizar carga de `state.json` ilegible, fallo de escritura y preservación del historial con fixtures aislados; conservar cualquier comportamiento observado y registrar fallos por separado.
- [ ] P2, implementación posterior: fijar límites de día/zona horaria/DST para totales y fechas de eventos con reloj controlado.
- [ ] P2, Ángel: decidir si autoriza más adelante pruebas reales de EventKit/YouTube; no necesarias para cerrar la red offline ni autorizadas por este documento.
- [ ] P2, Ángel: reservar una sesión futura para VoiceOver, hover/clic del notch y animación, cuando pueda ceder el primer plano.

## CI Gates

No hay CI instalada. La puerta local es build + grupo afectado durante la iteración + suite completa antes de entregar. Un build verde por sí solo no acredita comportamiento. No se instalan hooks, agentes ni programaciones. Evidencia y resultado final en `verification/RESULTS.md` y en el tracker; los huecos anteriores permanecen fuera del alcance de refactors hasta fijarlos.
