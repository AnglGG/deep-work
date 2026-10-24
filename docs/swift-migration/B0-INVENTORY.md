# B0 — referencia e inventario de paridad

Base verificada: `90df3cc5536659148c8eb156dcaa1362c2d60f8b`; árbol limpio al comenzar.
Coordinación: Astra. Implementación: Sol, sin delegación anidada.
Inicio global: 2026-10-24T20:49:13Z. Primera marca UTC del implementador: 2026-10-24T20:50:30Z.
Baseline de tarea: `build/swift-b0b1-baseline.json` (antes de cambios).

## Referencia conservada

`verification/runtime/20261024-205104-202038-51e2440f/summary.json`: 2570 comprobaciones, 505.32 s, passed=true.
Captura de entradas: `inputs/`; grupos appearance, dial-appearance, stopwatch-appearance,
youtube-appearance y calendar-appearance. Las capturas se generaron con fixtures,
WKWebView efímero, audio silenciado, ventanas ocultas y sin EventKit real.
`sourcesUnchanged:false` es esperado porque se añadieron herramientas durante la pasada:
esta evidencia acredita su copia congelada de la referencia, no las fuentes nuevas.
No se usa como verde de la implementación Swift ni se cambia ese indicador.

- Reposo/marcha/cierre/historial: `appearance/matrix/{light,dark}-{normal,compact}-{ready,session,close,history,history-hover,history-objectives}/`.
- Pausa: `appearance/{light,dark}/paused/`.
- Dial: `dial-appearance/dial-matrix/{light,dark}-{normal,compact}-{ready,dragging,focus,long,editing}/`.
- Cronómetro: `stopwatch-appearance/stopwatch-matrix/{light,dark}-{normal,compact}-{ready,running,hours,focus,paused}/`.
- Vacío/error/edición: `youtube-appearance/youtube-matrix/{light,dark}-{normal,compact}-{empty,playing,editing,error,ordered}/`.
- Agenda/preparación: `calendar-appearance/{agenda-*,upcoming-*,calendar-*}/`.
- Conflicto, solo lectura, editor: `calendar-appearance/schedule-{light-conflict,light-readonly,light-editor}/`.
- Plan/prioridades/resultado: `calendar-appearance/planning-{light,dark}-{normal,compact}/`.
- Deshacer está ejercitado en los cierres y escenarios de Calendario; no se confunde una captura con interacción.

No fallos funcionales observados en esos grupos. No se prueba aquí sonido audible,
YouTube de red, EventKit real, VoiceOver ni interacción global de una ventana visible.

## Contrato visual extraído (sin rediseño)

| Elemento | Referencia vigente |
|---|---|
| Tamaños de contenido | 560×660 y 420×520 pt, capturas @2x |
| Fondo | radial ellipse 95% 65%, centro 50% 12%; claro #fff/#fafafa/#e9e9e9, oscuro #252526/#111/#09090a |
| Texto | sistema macOS, 13 pt base; secundario 11; objetivo 14; cifras segmentadas propias |
| Objetivo | ancho 340, alto 36/30, radio 8, padding horizontal 12 |
| Dial | 300 pt en (130,162); compacto 244 en (88,111); se conserva al iniciar/pausar/cerrar |
| Material dial | perfil torneado, estrías 112, pose −.17/−.23, materiales y display de `dial-renderer.js` |
| Pantalla dial | textura 1024², polígonos de siete segmentos, escala 4.15/3.35/2.85; segundos 2.25 |
| Acción principal | 294×43/40, cápsula, fuente 13/600; controles pausa/fin 112×36 |
| Movimiento | giro relativo y asentamiento 130 ms ease-out; reducir movimiento evita la interpolación |
| Interacción | flechas ±5, Shift ±1, Home 5, End 180; entrada exacta 1–1440; rueda acumulada; arrastre relativo con cruce de cero |
| Foco | local por responder; anillo visible; nunca activar ventana para verificar |

## Dueños por comportamiento y operación

| Comportamiento | Dueño destino / consumidores | Aceptación y fallo/reintento |
|---|---|---|
| Configurar duración/tipo/modo | Sesiones active/duration; dial y shell | Validar antes de escribir, bloqueado en activo; rollback de persistencia |
| Iniciar/pausar/reanudar/tick/checkpoint | Sesiones active; sonido/calendario/shell | Un reloj inyectado; pausas no suman tiempo; cap y recuperación en checkpoint |
| Finalizar/guardar | Sesiones active + almacén | No anunciar guardado antes de acuse; fallo conserva activo pausado y permite reintentar |
| Tramos y fusión <60 s | Sesiones core | Índices estables, tiempo efectivo distinto del intervalo; undo crea frontera |
| Nota/corrección/borrar/restaurar | Sesiones history; Progreso/Calendario | Transacción por ID, acuse y rollback; B2 completa edición/borrado |
| Listar/agrupar/objetivos/exportar | Progreso, lectura de Sesiones | Snapshot por valor; nunca mutar registros recibidos |
| Preparar bloque y revalidar inicio | Calendario preparation → SessionCommands | No iniciar desde caché sin revalidación; respetar tipo/visibles/destino |
| Agenda/rango/series | Calendario agenda/selection | Lectura de todos los visibles; lista vacía intencional; errores independientes |
| Plan/prioridad/resultado | Calendario planning | Sin inventar tiempo; persistencia local, confirmación tras acuse |
| CRUD, arrastre/resize, recurrencia | Calendario schedule | Permiso, versión y ocurrencia; borrador reversible; conflicto explícito |
| Solape/mover siguiente/deshacer | Calendario overlap | Solo propio sin invitados; relectura antes de escritura/reversión |
| Ledger y compensaciones | Calendario sync; puerto restringido Sesiones | Solo metadatos, nunca elapsed/start/end; conserve intentos/conflictos |
| Selección/biblioteca/audio/pausa | Sonido; SessionAudioControl | Motores independientes, no escribir activo ajeno; fallo conserva selección |
| YouTube cola/shuffle/restore | Sonido YouTube + adaptador WebKit | Swift decide; WebKit solo reproduce; stub no acredita red |
| Navegación/tema/avisos | Shell | Estado de presentación local; sesión intacta; atajos y foco |
| Menú/barra/notch/cierre/suspensión | Shell + puertos de Sesiones/Sonido | Sin reloj de negocio duplicado; suspensión fuerza pausa; acuse antes de terminar |
| JSON/migraciones/recuperación | Infraestructura compatible | Documento v1, campos desconocidos/ajenos conservados, escritura atómica |
| Verificación/fixtures/recibos | Composición y harness | Copia congelada, ad-hoc, offscreen; sourcesUnchanged y deliveryReady honestos |

## Inventario de las 56 fuentes web

Todas se mantienen como referencia hasta sustituir sus consumidores en B2/B3.
«Retirar» siempre depende de esa sustitución, nunca de un mero cambio de carpeta.

| Fuente | Destino y decisión | Consumidores actuales / pruebas |
|---|---|---|
| `web/calendar/agenda-view.js` | Migrar: Calendario / agenda presentación | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/agenda.css` | Migrar: Calendario / agenda | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/calendar-client.js` | Migrar: Calendario / calendar-client | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/calendar-ledger.js` | Migrar: Calendario / calendar-ledger | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/calendar-selection.js` | Migrar: Calendario / calendar-selection | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/calendar-view.js` | Migrar: Calendario / calendar presentación | calendar; unit, calendar-ui, calendar, calendar-planning, calendar-appearance |
| `web/calendar/calendar.js` | Migrar: Calendario / calendar | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/overlap-view.js` | Migrar: Calendario / overlap presentación | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/planning-view.js` | Migrar: Calendario / planning presentación | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/planning.css` | Migrar: Calendario / planning | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/planning.js` | Migrar: Calendario / planning | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/calendar/schedule-controller.js` | Migrar: Calendario / schedule acciones | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance |
| `web/calendar/schedule-view.js` | Migrar: Calendario / schedule presentación | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance |
| `web/calendar/schedule.css` | Migrar: Calendario / schedule | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance |
| `web/calendar/schedule.js` | Migrar: Calendario / schedule | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance |
| `web/calendar/session-preparation.js` | Migrar: Calendario / session-preparation | calendar; unit, calendar-ui, calendar, calendar-planning, core, calendar-appearance, appearance |
| `web/index.html` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/main.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/progress/objective-totals.js` | Migrar: Progreso / agregados y presentación | progress; unit, progress-ui, core, calendar, calendar-planning, appearance, calendar-appearance |
| `web/progress/progress-actions.js` | Migrar: Sesiones history (escrituras) + Progreso (consulta) | progress; unit, progress-ui, core, calendar, calendar-planning, appearance, calendar-appearance |
| `web/progress/progress-view.js` | Migrar: Progreso / agregados y presentación | progress; unit, progress-ui, core, appearance |
| `web/progress/progress.js` | Migrar: Progreso / agregados y presentación | progress; unit, progress-ui, core, appearance |
| `web/session/completion-view.js` | Migrar: Sesiones / history | session; unit, session-ui, stopwatch, core, premium-dial, custom, custom-ready, audio, music, youtube, youtube-shuffle, calendar, calendar-planning, appearance, youtube-appearance, motion, dial-appearance, stopwatch-appearance, calendar-appearance |
| `web/session/dial-renderer.js` | Migrar: Sesiones / duration y presentación | session; unit, session-ui, stopwatch, premium-dial, custom, custom-ready, motion, appearance, dial-appearance, stopwatch-appearance |
| `web/session/duration-dial-view.js` | Migrar: Sesiones / duration y presentación | session; unit, session-ui, stopwatch, premium-dial, custom, custom-ready, motion, appearance, dial-appearance, stopwatch-appearance |
| `web/session/duration-dial.js` | Migrar: Sesiones / duration y presentación | session; unit, session-ui, stopwatch, premium-dial, custom, custom-ready, motion, appearance, dial-appearance, stopwatch-appearance |
| `web/session/preparation-view.js` | Migrar: Sesiones / active/preparation | session; unit, session-ui, calendar-ui, calendar-planning, core, premium-dial, custom, custom-ready, stopwatch, appearance, calendar-appearance, dial-appearance, stopwatch-appearance |
| `web/session/segment-actions.js` | Migrar: Sesiones / history | session; unit, calendar-ui, session-ui, calendar, core, calendar-planning, calendar-appearance |
| `web/session/session-actions.js` | Migrar: Sesiones / active/preparation | session; unit, session-ui, stopwatch, core, premium-dial, custom, custom-ready, audio, music, youtube, youtube-shuffle, calendar, calendar-planning, appearance, youtube-appearance, motion, dial-appearance, stopwatch-appearance, calendar-appearance |
| `web/session/session-view.js` | Migrar: Sesiones / active/preparation | session; unit, session-ui, stopwatch, core, premium-dial, custom, custom-ready, audio, music, youtube, youtube-shuffle, calendar, calendar-planning, appearance, youtube-appearance, motion, dial-appearance, stopwatch-appearance, calendar-appearance |
| `web/session/session.js` | Migrar: Sesiones / active/preparation | session; unit, session-ui, stopwatch, core, premium-dial, custom, custom-ready, audio, music, youtube, youtube-shuffle, calendar, calendar-planning, appearance, youtube-appearance, motion, dial-appearance, stopwatch-appearance, calendar-appearance |
| `web/shared/appearance-view.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/dom.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/format.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/native-bridge.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/native-status.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/navigation-view.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/navigation.css` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/notice-view.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/protocol.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/work-kind-view.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/shared/work-kinds.js` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, native-policy |
| `web/sound/native-audio-engine.js` | Migrar: Sonido / native-audio-engine | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/playback-intent.js` | Migrar: Sonido / playback-intent | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/sound-player.js` | Migrar: Sonido / sound-player | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/sound-view.js` | Migrar: Sonido / sound-view | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/sound.js` | Migrar: Sonido / sound | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/web-audio-engine.js` | Migrar: retirar fallback navegador tras B3 | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/youtube-library-view.js` | Migrar: Sonido / youtube-library-view | sound; unit, youtube-library, youtube, youtube-appearance |
| `web/sound/youtube-library.css` | Migrar: Sonido / youtube-library | sound; unit, youtube-library, youtube, youtube-appearance, motion |
| `web/sound/youtube-library.js` | Migrar: Sonido / youtube-library | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/youtube-list.js` | Migrar: Sonido / youtube-list | sound; unit, sound-ui, youtube-library, audio, music, youtube, youtube-shuffle, appearance, youtube-appearance |
| `web/sound/youtube-view.js` | Migrar: Sonido / youtube-view | sound; unit, youtube-library, youtube, youtube-shuffle, youtube-appearance |
| `web/state/access.js` | Migrar: Infraestructura y puertos por dueño; retirar store web en B3 | state; unit |
| `web/state/store.js` | Migrar: Infraestructura y puertos por dueño; retirar store web en B3 | state; unit |
| `web/style.css` | Migrar: Shell/composición nativa; retirar puente general/DOM en B3 | composition; unit, session-ui, progress-ui, calendar-ui, sound-ui, youtube-library, stopwatch, premium-dial, custom-ready, appearance, youtube-appearance, dial-appearance, stopwatch-appearance, motion, calendar-appearance |

## Swift existente: reutilización y retirada

| Área | Decisión y consumidores destino |
|---|---|
| native/State/StateStore | Reutilizado en Infrastructure: acuse atómico/backup; ruta siempre inyectada |
| native/Audio + Playback | Reutilizar motores/coordinación en Sonido, reorganizar y dividir en B2 |
| native/YouTube | Reutilizar políticas/cola/restauración en Sonido; APIs públicas acotadas |
| native/Web/YouTubePlayer | Mantener solo como adaptador de reproducción YouTube |
| native/Calendar | Reutilizar EventKit/políticas con contratos Swift en B2 |
| native/Notch + StatusBar | Reutilizar presentación, conectar snapshots nativos en B2/B3 |
| native/App | Shell legacy conservado; composición nativa nueva aislada hasta B3 |
| native/Web/WebBridge + BundleSchemeHandler | Retirar en B3 al sustituir último consumidor y recurso |
| native/Protocol | Reutilizar vocabulario útil; retirar transporte general web en B3 |
| native/Verification | Mantener camino legacy; migrar escenarios a harness nativo por dueño |

## Mapa exhaustivo de escenarios actuales

Cada cadena se conserva íntegra en `group_manifest.py`; B1 añade `swift-session`,
no reemplaza silenciosamente ninguna comprobación antigua. Aquí se fija destino
por comportamiento para los siguientes frentes. El registro ejecutable de impacto
sigue siendo `contracts.py`/`swift_contracts.py`, no esta tabla.

| Grupo | Escenarios / destino |
|---|---|
| unit | Node y Python; Guardas/reglas por dominio B1–B4 |
| swift-session | harness sin JavaScript; B1: reglas, UI, persistencia y restauración en otro proceso |
| core | smoke, restore, controls, restore-controls, background, progress, review, legacy-review-restore; B2 Sesiones/Shell; integración B3 |
| appearance | appearance, paused-appearance, simplify-appearance; B2 Sesiones/Shell; integración B3 |
| youtube-appearance | youtube-appearance; B2 Sonido |
| appearance-choice | appearance-choice, appearance-choice-restore; B2 Shell |
| premium-dial | premium-dial, premium-dial-restore; B2 Sesiones/Shell; integración B3 |
| dial-appearance | premium-dial-appearance; B2 Sesiones/Shell; integración B3 |
| stopwatch | stopwatch, stopwatch-restore, stopwatch-recover-running; B2 Sesiones/Shell; integración B3 |
| stopwatch-appearance | stopwatch-appearance; B2 Sesiones/Shell; integración B3 |
| audio | audio; B2 Sonido |
| motion | motion; B2 Sesiones/Shell; integración B3 |
| music | music, music-restore; B2 Sonido |
| custom | custom-session, custom-restore; B2 Sesiones/Shell; integración B3 |
| custom-ready | custom-ready; B2 Sesiones/Shell; integración B3 |
| youtube-library | youtube-library; B2 Sonido |
| youtube | youtube, youtube-restore, youtube-controls, youtube-controls-restore; B2 Sonido |
| youtube-shuffle | youtube-shuffle, youtube-shuffle-restore; B2 Sonido |
| calendar | calendar-segments, calendar, calendar-restore, calendar-live; B2 Calendario + integración B3 |
| calendar-planning | upcoming, upcoming-restore; B2 Calendario + integración B3 |
| calendar-appearance | planning-appearance, schedule-appearance, agenda-appearance, upcoming-appearance, calendar-appearance; B2 Calendario + integración B3 |
| session-ui | session-ui; B2 Sesiones/Shell; integración B3 |
| progress-ui | progress-ui; B2 Historial/Progreso |
| sound-ui | sound-ui; B2 Sonido |
| calendar-ui | calendar-ui, schedule-ui, planning-ui, planning-restore; B2 Calendario + integración B3 |
| native-audio | harness sin JavaScript; B2 Sonido |
| native-policy | harness sin JavaScript; B2 Sesiones/Shell; integración B3 |
| notch-snapshots | harness sin JavaScript; B2 Shell |
