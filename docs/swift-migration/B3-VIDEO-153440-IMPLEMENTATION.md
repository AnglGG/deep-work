# Vídeo 15:34:40 — implementación

Inicio UTC: 2026-10-25T15:03:58Z (inicio del run T3; medidor al cierre una vez).
Base: `b626a67d1e2987bbd95443555e14f74caeae166e`. Binding comprobado:
`t3/implement-video-1534-changes`, worktree `t3-ce10f9ce`. Sol 6.1 medio estándar,
único escritor; no delegación. Instalación diferida; app personal intacta.

## Bloques y contrato

B0 editor modal → B1 categoría/alta durable → B2 preparación sin Agenda →
B3 gestos/selectores → B4 Calendario → B5 Historial → B6 integración/candidata.
Cada bloque incluye interacción/pruebas y revisión, sin suite completa por bloque.

Alta manual: Sessions recibe ID estable, inicio/final pasado positivo (≤1440 min),
tipo deep/shallow, objetivo y tiempo efectivo explícito positivo ≤intervalo.
Crea un registro finished con un tramo cerrado y procedencia manual, sin plan
artificial ni cambios al activo. La transacción durable y su journal son los
existentes de Historial. Reintento idéntico devuelve el mismo registro; ID con
contenido distinto falla. Solape con tramo real/activo falla con explicación.
Undo elimina por ID y restaurar conserva el mismo ID/metadatos. Progress y
Calendario leen la misma entrada. Error conserva memoria/disco previos.

## Estado R01–R33

Pendientes de implementación y evidencia; no se da cobertura por conservar el ID.
- [x] R01 Conservar la distinción Previsto / Realizado — Columnas conservadas; NativeApp/ManualChecks y VideoPlanChecks: valorar no crea minutos; originales intactos.
- [x] R02 Relacionar o reunir lo previsto que ya se ha realizado — CalendarPlan.planKey/CalendarSegmentEntry.plannedKey; etiqueta Vinculado y detalle efectivos. LedgerChecks conserva dos tramos del mismo plan sin fusionar títulos.
- [x] R03 Admitir eventos de calendario que no son trabajo — workKind personal visible; prioridad lo excluye. VideoPlanChecks y NativeApp/ManualChecks: ocurrido sin SessionRecord.
- [x] R04 Sacar la revisión permanente del plano principal — CalendarLayout sin banda; resultado en CalendarEditor.outcome. Matrices de detalle y rollback ScheduleChecks.
- [x] R05 No ofrecer «Empezar este bloque» para actividades no laborales — Editor oculta inicio personal/hidden; prepareStart rechaza. VideoPlanChecks y ManualChecks.
- [x] R06 Registrar lo ya hecho desde Calendario — Menú Registrar trabajo y selección Realizado; propietario Sessions, ID/retry/journal/undo. VideoWorkChecks nativo y HistoryPersistence.
- [x] R07 Ajustar el horario real al registrar retrospectivamente — Inicio/final/intervalo/efectivo revisables; default sigue intervalo hasta edición explícita. ManualBoundaryChecks: inválidos, futuro, máximo, medianoche.
- [x] R08 Separar título de categoría de trabajo y de lo que se publica fuera — Tipo independiente de título, overrides por ID/serie. VideoPlanChecks: mismo título, shallow/personal distintos; no prefijos externos.
- [x] R09 Elegir tipo en el momento de crear — Nuevo editor ofrece profundo/superficial/no laboral antes de guardar; conserva borrador. create(kind:) y matriz manual; sin prioridades obligatorias.
- [x] R10 El editor debe aislar el fondo y conservar su borrador — ModalChecks: hitTest/mouseDown/mouseUp local, fondo y etiquetas, error conserva borrador, Escape devuelve foco; ciclo de teclado interno y revalidación externa.
- [x] R11 Reducir elementos en Sesión y aclarar la preparación — Una acción principal, preparación inline contextual y sin Agenda; PNG Sesión libre/preparada/activa y matrices.
- [x] R12 Retirar «Agenda · hoy y mañana» de Sesión — DesktopSessionContext no compone Agenda ni reserva su pie. Atajo antiguo conduce Calendario; APIs conservadas.
- [x] R13 Explicar «Ajustar a 6/5» y el siguiente bloque — Usar N min, contexto Antes de HH:mm · margen 5 min; sin acción inválida. AuxiliaryChecks.
- [x] R14 Poder volver atrás después de ajustar duración — Volver N min restaura duración y attachment anteriores; conserva alternativa al revertir. AuxiliaryChecks y preparación compuesta.
- [x] R15 Elegir un bloque y su duración sin buscar otra superficie — VideoPlanChecks: hitTest del bloque y mouse nativo local → detalle → inicio shallow ligado y navegación a Sesión; stale/segunda sesión rechazados.
- [x] R16 Evitar cambios de minutos por gesto vertical accidental — Rojo rueda vertical conservado; GestureChecks: centro/aro/fondo por hitTest, drag exterior, giro deliberado, editor/teclado y bloqueos conservados.
- [x] R17 Mantener geometría del reloj al mostrar contenido secundario — Sin Agenda ni reducción por disclosure; PreparedParity y VisualParity verifican geometría estable en inicio/pausa/cierre.
- [x] R18 Conservar la utilidad de «Mover siguiente», simplificando su encaje — Movimiento solo conflicto editable, confirma destino y conserva undo. AuxiliaryChecks/ScheduleChecks revalidan cambios y ocurrencia.
- [x] R19 Conservar el objetivo de Sesión — Objetivo opcional conservado; ObjectiveInputChecks inserta/selecciona texto nativo y verifica refresh y comienzo.
- [x] R20 Deseleccionar/desenfocar objetivo al pulsar fuera — VideoWorkChecks: edición nativa, clic local fondo, conserva texto y termina selección. Foco de teclado custom permanece.
- [x] R21 Igualar extensión visual, hover, press y selección del selector de modo — SessionModeHighlight/SessionButton misma región; press/selected, estado accesible, retarget/Reduce Motion y rollback; matrices SessionFeatures.
- [x] R22 Mejorar la transición Profundo / Superficial — Tipo usa misma familia sin subrayado, única selección confirmada. SessionFeatures y composición; sin afirmación de frames físicos.
- [x] R23 Simplificar Historial en conjunto — Resumen y sesiones accesibles; HistoryUI 111 checks, matrices vacías/datos/error/undo.
- [x] R24 Retirar «Por objetivo» del Historial visible — buildObjectives retirado de composición, no APIs/datos. UI afirma ausencia y conserva agregación/export/títulos.
- [x] R25 Reducir densidad y repetición de la lista de sesiones — Filas compactas con Detalles, tipo/nota/editar/borrar a demanda; paginación devuelve foco a detalle nuevo; tests extendidos.
- [x] R26 Dar más espacio y jerarquía a la rejilla de Calendario — Rejilla gana altura frente a legacy mismo fixture; PairedReference compara permisos, fecha y altura; PNG revisados.
- [x] R27 Reducir la botonera permanente de Calendario — Menú nativo accesible con Nuevo/Registrar/Calendarios/Actualizar; undo contextual y atajos preservados.
- [x] R28 Quitar o aclarar la fila de prioridades redundante — Sin fila Elige/Elegir; prioridad local en detalle, datos y API conservados.
- [x] R29 Hacer comprensibles y contextuales los resultados — Popup Por revisar/Completado/Parcial/No hecho refleja guardado al reabrir; escritura local atómica con categoría, error conserva draft.
- [x] R30 Conservar cierre/borrado del registro de prueba y recuperación — VideoPlanChecks cierra sesión breve, borra desde fila real y restaura mismo ID/tipo/vínculo; plan intacto. Journals y compensaciones en integración.
- [x] R31 Diseñar para el tamaño habitual de trabajo — VideoWorkChecks 560×660/490×590/420×520 claro/oscuro y título largo; campos de una línea y cabecera compacta pulidos tras PNG.
- [x] R32 Cierre del feedback y cola completa — Cobertura íntegra heredada del informe y SRT completo leído; cola no omitida; sin cambio artificial.
- [x] R33 Observación adicional: avisos de Calendario fuera de contexto — Mensajes Calendar en superficie Calendar; runtime syncError se presenta allí, no pie global duplicado. Errores durables no se borran.

B1 mínimo comprobado: run `20261025-151026-411581-e8015175`, 227 checks verdes.
Procedencia/efectivo/tramo/export/reinicio, retry/undo y no laboral cubiertos por
HistoryPersistence/ManualChecks y NativeApp/ManualChecks. UI manual/matrices y fallos adicionales comprobados en B6; no acredita EventKit real.

## Dirección y revisión aplicada

Decisiones del coordinador, inventario íntegro y SRT íntegro leídos. Vistos
privadamente frames 170, 327 y 430 s: editor sin aislamiento, cápsulas de distinta
extensión y densidad de Calendario. No se copian al repositorio. Impeccable
Operate/craft-floor/critique/polish, apple-design y make-interfaces-feel-better
aplicados a coherencia, control/reversibilidad, foco, hit regions y motion.
Crítica en contexto único por prohibición expresa de delegación anidada; sin
análisis DOM para AppKit/Metal. Preguntas omitidas: dirección ya autorizada.

Reutilización: CalendarEditor/CalendarButton, SessionModeHighlight/SessionButton,
HistoryRow/HistoryButton. Variantes: alta manual de editor y cápsula de tipo.
Nuevo: menú nativo de Calendario y capacidad durable manual. Sin dependencias.
Calendario mantiene Previsto/Realizado, relación por planKey en detalle y etiqueta
Vinculado; tiempos efectivos vienen del tramo, nunca del intervalo pared.
Resultados y categoría del editor comparten una sola escritura local de settings.
Sesión conserva objetivo/reloj/música, sin Agenda ni su reserva de espacio.
Historial conserva agregación/API/export y muestra resumen más filas con Detalles.

Renders inspeccionados durante iteración: run 151809, CalendarUI dark-420-editor,
Desktop parity light-560-prepared, HistoryUI light-420-history. Editor compacto
cabe y mantiene acciones; Sesión conserva dial y objetivo, sin Agenda; Historial
reduce repetición y permite ver sesiones recientes. Inspección final realizada sobre
163843: dark-420-manual-overlap y light-560-session; notch-reduced-paused de
161607 (grupo Shell verde aplicable). Sin atribuir física/60fps.

Mapa de responsabilidad: Sessions register(ManualWork) valida y publica; nuevo
SessionManualWorkStorage exige validación de archivo completo bajo lock.
Infrastructure implementa commitManual y conserva extras/journals ajenos.
NativeApp conecta CalendarWorkRecording con el mismo HistoryCommands/recibo;
CalendarDomain no posee registros. CalendarUI emite alta/undo y representa
categoría/resultado/contexto; DesktopComposition conecta inicio y navegación.
Los module.json existentes ya incluyen estos consumidores y glob de fuentes;
no se añade dependencia directa UI→Sessions ni se debilitan guardas.

Pulido de PNG nuevos: el título largo del editor nativo envolvía texto y lo
recortaba verticalmente; se configura campo de una sola línea con scroll de
edición. En 420×520 la cabecera compartida envolvía «profundo» al mostrar horas;
la duración compacta usa 2h15, conservando cifras/tipo y las dos líneas. Estas
correcciones invalidan los renders afectados y exigen repetir sus grupos.

Las expectativas de diagnósticos visibles sobre Agenda también se actualizan al
nuevo destino Calendario, conservando su prueba de región de cápsula. No se
han ejecutado esos diagnósticos: su requisito de ventana visible está prohibido
en este encargo. Los recorridos ocultos cubren interacción/estado; haptics,
experiencia personal y frames realmente presentados siguen pendientes físicos.

## R34 · Apertura lenta del notch (petición añadida durante B6)

Ruta efectiva comprobada: native-entry → DesktopProduction
crea SystemNotchSurface en factories.surfaces → ShellNotchView.mouseEntered →
geometryChanged → SystemNotchSurface.layout → NotchTransition (NSAnimation).
El notch legacy no es el runtime de producto. Trigger de expansión: hover; click
abre la ventana solo en terminado. Se añade reproducción oculta con evento local,
medición de handler, duración, progreso/tail y retarget; no notch personal.

- [x] R34 Apertura del notch — rojo 153908 y retarget rojo 154213; SystemNotchSurface real con presenter oculto, 144 checks Shell verdes en 154641. Respuesta inicial <1 ms en repro; 600→220/160 ms configurados, sin cola/reinicio, Reduce Motion inmediato.

## Rendimiento comparado y candidata

Carga sintética: 1000 registros, 40 eventos, 20 planes. Tres repeticiones
secuenciales, documentos nuevos aislados; creación de fixture fuera de medición.
Mismo proceso calentado, sin builds/suites simultáneos. Base medida con módulos
originales de R5 run 140012: sus 248 archivos de producto coinciden con b626a67.
Candidata medida con módulos run 163843: sus 261 archivos de producto coinciden
con el árbol final; ninguna diferencia de código de producto tras esa medición.

Medianas ms, base → candidata: apertura+primer layout 141.832 → 142.858;
navegar Historial 6.438 → 5.969; Calendario 8.958 → 5.866; Sesión 1.640 → 1.581.
No se observa regresión material en esas muestras; no es inferencia estadística,
arranque frío de disco, compositor, 60fps ni energía individual. Fuentes, resultados
y trazabilidad: build/video153440/performance-{comparison,provenance}.json y
performance-source; datos crudos /tmp/deepwork-video153440-performance-*.

Puerta final por impacto, manifiesto/hash y recibo de entrega completados.
Build Swift firmada generada sin instalar ni abrir. R34 no cambió el
alcance previo: se entregan conjuntamente B0–B6 y R01–R34.

Revisión final R10: el host tenía navegación por encima del CalendarScreen.
Se amplía el aislamiento con una capacidad modal genérica de AppShell, conectada
por DesktopComposition, para interceptar también esos clics externos sin navegar
ni descartar. El harness ahora despacha un clic al hit real de la navegación
mientras hay borrador. Este cambio invalida AppShell/Desktop y su build/perf previa;
se repiten solo sus grupos y la medición de la candidata actual.

## Congelación final de producto

HEAD 0ca152d: B0–B6 y R01–R34 completos. Run 163843, rc 0,
103.82 s, 779 checks: unit 227, CalendarUI 97, Desktop 455. Run 163347
valida además Domain 100, Adapter 21 e Integration 50; los verdes independientes
de 161607 conservan Shell 144, Session 108, HistoryPersistence 101, History 111,
Progress 44, SessionFeatures 240 y Sound. El selector contrasta entradas actuales.
Alta manual sin destino externo visible; cambia al día confirmado; crear plan
clasificado durante activo conserva activo y sigue impidiendo un segundo inicio.
Margen imposible no ofrece ajuste ni fila vacía; retorno conserva contexto.
Rojo conservado: build/video153440/type-motion-red.json y
preparation-margin-red.json; /tmp/deepwork-video153440-active-plan-red.

Build final firmada Apple Development FYT3CY62ZP / Team P8S62G64UF,
CDHash fffe03f904ec8854431ba78d3f62d91feab12f0e. Nunca instalada ni abierta.
Puerta final sin flags completada; no se editaron sus entradas durante la pasada.

## Entrega conjunta

`zsh scripts/check.sh`, rc 0, run `20261025-165315-297169-8216bae0`: 3790 checks
ejecutados, 523.65 s. `passed`, `snapshotUnchanged`, `sourcesUnchanged` verdaderos;
`delivery.json` acredita `deliveryReady:true` con entradas actuales y procedencia
por grupo. Sin otra completa ni repetición de los verdes Swift aplicables.

Candidata: build/Deep Work.app. Manifiesto con hashes de todos los archivos del
bundle y recibo: build/video153440/candidate-manifest.json, SHA256
79c5260c2341fa51b7745af0a43f4a9fb3c0b3b48b431d01d2b3f4d426cdf5f6.
Binario producto SHA256 6815df9f5b91603b1c66df4d0522ac62ec5a2417294afeeeba18dc90f41685fc.
Firma strict/deep verificada, autoridad y Team conservados; instalación diferida.

Inicio UTC 2026-10-25T15:03:58Z; medidor local ejecutado una sola vez al cierre,
rc 0, ventana hasta 17:02:47Z: /tmp/deepwork-video153440-implementation-usage.json.
La ventana incluye otras sesiones/coordinación: no atribuye consumo individual,
cuota ni ahorro a este trabajo. No se hizo limpieza de informes ni cadenas.

Sin fallos de software conocidos abiertos dentro de los recorridos comprobados.
Límites físicos: compositor/fluidez percibida del notch, haptics, VoiceOver real,
EventKit personal y reproducción/servicios reales no probados por restricciones.
Astra hará revisión independiente e integración; app personal intacta.
