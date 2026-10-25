# B3 — revisión de paridad visual y composición

Base explícita: `f3cc06be04d219133486db7d2951ba478f7ac30a`. Responsable: Sol,
implementador sin subdelegación. Inicio UTC: `2026-10-25T02:54:28Z`.
Referencia B3: `38847c2`, worktree `t3-acde488b`.
Artefactos locales relativos al worktree `t3-0c11de53`.

**Centro exacto corregido y bloque de revisión/correcciones UI terminado con
feedback dirigido. No se declara paridad pixel con legacy, migración terminada,
entrega global ni `deliveryReady:true`.** Las diferencias residuales están abajo.

## Causa demostrada de centerCheck

Se conservaron las capturas rojas y se comparó el raster antes de codificar PNG,
los metadatos y el recorrido de captura. En light-560 había seis muestras distintas:

| Pixel @2x | Referencia raíz RGBA | Shell RGBA |
|---|---|---|
| 258,246 | 254,254,254,255 | 253,253,253,255 |
| 248,296 | 251,251,251,255 | 252,252,252,255 |
| 390,298 | 251,251,251,255 | 252,252,252,255 |
| 822,1014 | 238,238,238,255 | 237,237,237,255 |
| 302,1096 | 228,228,228,255 | 229,229,229,255 |
| 306,1096 | 198,198,198,255 | 199,199,199,255 |

Ambos PNG: 1120×1320, RGBA8, mismo perfil sRGB; la captura usa deviceRGB.
La diferencia bruta es un byte por canal en esas muestras. El máximo 0.003303468
observado tras conversión de NSColor no es una medida de diferencia de bytes.

Pruebas causales con **la misma instancia de referencia, sin cambiar su contenido**:

- Capturar dos veces cada host produce cero diferencias; no es variación de estado.
- La ida y vuelta por PNG conserva las muestras brutas: la divergencia ya estaba
  antes de la codificación.
- Reparentar la referencia raíz dentro de un NSView vacío reproduce exactamente
  el centro del Shell. Un padre negro o blanco da el mismo centro; las seis
  muestras tienen alpha 255. El fondo del padre no explica la diferencia.
- La variable aislada es el hosting raíz frente a hijo en el recorrido de raster
  de AppKit. No se atribuye a un algoritmo interno de redondeo no demostrado.

Corrección exclusivamente del comparador: alojar la referencia como hija de un
NSView antes de compararla con la sesión alojada por Shell. No se cambió el dibujo
del producto, la opacidad ni el color para hacer pasar el test. La aserción
`differences == 0` y su muestreo original siguen intactos. No se añadió tolerancia.
La regresión persiste diagnósticos antes de la aserción, incluso en fallos.

Evidencia: `build/b3-shell-diagnostic/{red,pipeline,green}/`,
`build/b3-visual-diagnostic/original-pixels.txt`, y
`swift-shell/*-raster-diagnostic.json` del feedback final. Con hosting desigual,
las diferencias muestreadas son 6/9/8/8 para light560/light420/dark560/dark420;
con hosting equivalente son cero en las cuatro variantes.

## Referencia real y criterio de contraste

Se leyeron `B0-INVENTORY.md`, matrices/evidencias B2 y `B3-INTEGRATION.md`, además
de fuentes legacy: `session-view.js`, `preparation-view.js`, `agenda-view.js`,
`agenda.css`, navegación, formato y estilos de las superficies comparadas.
Se aplicó angl-development y revisión Impeccable en modo Operate, conservando diseño.

Referencias conservadas:

- B0: `20261024-205104-202038-51e2440f`, inventariado en B0-INVENTORY.
- Matriz legacy concreta: worktree `t3-af25044f`,
  `verification/runtime/20261024-214945-069340-ab3cc716/`:
  `appearance/matrix/`, `stopwatch-appearance/stopwatch-matrix/`,
  `calendar-appearance/{upcoming-*,agenda-*,planning-*,schedule-*}/` y
  `youtube-appearance/youtube-matrix/`.
- Historial: copias versionadas `verification/swift-modules/HistoryUI/reference/`;
  `sources.json` conserva origen y SHA256. La composición nueva usa el mismo
  instante fijo y los mismos nueve registros (5 h 17 min, nueve objetivos).
- Sesión: `verification/swift/reference/` y evidencia B2 de SessionFeatures.

Las cinco superficies contrastadas son Temporizador, Cronómetro, Historial,
Calendario y Sonido; preparación/Agenda se contrastan como parte de Sesión.
Los fixtures de Calendario/Sonido nuevos ejercitan composición real pero no
replican todos los datos de cada captura legacy. Por ello su comparación es
estructural y visual, no una afirmación de igualdad de raster con datos idénticos.

## Correcciones y contratos conservados

- Preparación pasa a ser contexto inline entre selector y dial. Se conserva un
  único CTA principal «Empezar bloque»; duración libre y modo siguen operativos
  en composición, sin perder el vínculo. El inicio revalida el plan real.
- Agenda deja de sustituir/ocultar la sesión. Tiene un único disclosure secundario,
  después del CTA, en el mismo flujo desplazable. La altura del contexto se
  conserva al iniciar; el dial mantiene su frame en coordenadas de sesión.
- El flujo desplazable mantiene cabecera, Música, nota y cierre en sus bandas.
  Sus decoraciones se dibujan dentro del documento y se desplazan con los controles.
  Una transición de sesión vuelve al inicio del formulario; empezar desde Agenda
  devuelve el foco local a Pausar y evita un anillo de foco recortado en el pie.
  Al terminar se libera el foco de Pausar/Terminar ocultos, para que no desplace
  el objetivo cuando después se monta la preparación.
- Filas Agenda conservadas por evento: una actualización no destruye el control
  enfocado. «Empezar este bloque» cabe en compacto y se deshabilita durante sesión
  activa o consulta no lista. Escape cierra y devuelve foco al resumen.
- Preparación inline conserva confirmación, errores y Deshacer; su altura incluye
  el recibo aunque ya no haya solape. El host recibe el cambio de presentación.
- Historial recupera margen efectivo de 32 pt: se elimina el segundo margen de
  Shell que lo desplazaba a 56 pt. Shell y Calendario recuperan el fondo radial.
- El encabezado presenta horas/minutos como legacy y acota el texto al espacio
  anterior a navegación. Se separan el título largo del CTA y su atajo.

SessionUI posee solo presentación genérica de contexto/scroll y un callback de
duración confirmada; no importa Calendario. CalendarUI conserva disclosure,
filas/foco y representación de preparación. DesktopComposition conecta esos
contratos y el foco; dominio, documento durable, audio y NativeApp no se editan.
Historial y SoundUI no cambian su implementación; se verifica su hosting real.
No cambian dependencias de módulos. Las guardas y límites de 100 líneas pasan.

## Feedback y revisión propia

`zsh scripts/check.sh --group swift-shell --group swift-desktop --group swift-calendar-ui --group swift-session-features --group swift-session --group swift-history --group swift-sound-ui`, retorno 0.
Run `20261025-032742-051821-d18ce2b8`, 105.71 s, **990 comprobaciones**:
unit227 + Shell120 + Desktop151 + CalendarUI59 + SessionFeatures178 + Session108
+ History111 + SoundUI36. `passed`, `snapshotUnchanged`, `sourcesUnchanged`: true.
`build/b3-visual-current-inputs.json` confirma cobertura vigente de esos ocho
grupos por el selector existente; no acredita los demás grupos ni entrega.

Capturas completas: `swift-desktop/parity/`, 56 PNG @2x: cuatro combinaciones
light/dark × 560×660/420×520, catorce estados por combinación:
`ready`, `running`, `duration-error`, `note`, `history-reference`, `history`,
`stopwatch-ready`, `stopwatch-running`, `calendar`, `prepared`, `agenda`,
`prepared-running`, `sound`, `sound-error`. No son slots.
`build/b3-visual-capture-index.json` conserva dimensiones y SHA256.

Handlers ejercitados sobre módulos de dominio reales y servicios externos falsos:
arrastre relativo del dial cruzando cero dentro del scroll (55→65), flechas,
editor inválido, inicio/pausa/cierre, nota persistida, navegación, modo cronómetro
con 1:05 real, duración planificada personalizada de 55 min y vínculo, Agenda,
clasificación/actualización, Deshacer de solape, foco tras refresco/Escape/inicio,
Música única, error de motor y temas. Las ventanas permanecen ocultas y la app
inactiva; motor/servicios simulados no acreditan audio o EventKit reales.

Se revisaron diff, consumidores, layout/hit areas, PNG principales de las cuatro
variantes y referencias legacy. Esa revisión detectó y corrigió el solape de
Agenda con CTA en compacto, el atajo sobre el título, decoraciones fuera del
scroll, el recibo inline recortado y el foco de Agenda fuera del viewport al iniciar.
No se sustituyó una aserción fallida por una más permisiva.

## Diferencias residuales observadas

1. **No igualdad pixel con B0.** Historial con los mismos nueve registros difiere
   dentro de su zona de contenido (se excluye chrome): light560 125611/1164800,
   light420 65483/678720, dark560 615039/1164800 y dark420 342322/678720 píxeles
   RGBA distintos. Alpha coincide; máximos de canal bruto 232/232/228/228.
   Es una constatación, no una puntuación perceptual ni un umbral de aceptación.
   `build/b3-history-pixel-comparison.json` conserva métricas y rutas.
2. Persisten diferencias pequeñas de métricas tipográficas, disclosure nativo,
   barras/baselines, gradientes y color oscuro frente a CSS/WebKit. El menú «…»
   y controles AppKit no son réplicas de raster de los controles web.
3. Con preparación, especialmente en compacto, CTA+Agenda pueden necesitar desplazamiento; el
   disclosure no queda siempre visible a la vez que todo el formulario. ⌘J lo
   revela y mantiene la sesión montada. El resumen horario largo se trunca en
   su banda en lugar del ajuste de línea de legacy. La reserva de cierre/Música
   de B2 se conserva; no se declara igualdad geométrica con el pie legacy.
4. El popup de Sonido conserva controles AppKit y el error localizado del sistema;
   el error inyectado puede aparecer en inglés. No se replicó aquí toda la matriz
   YouTube con datos idénticos ni se verificaron servicios de red o paneles reales.
5. Agenda aún reconstruye encabezados de día y vuelve al inicio de su lista en
   layout; las filas y su foco sí se conservan. No se acredita restauración exacta
   de scroll después de cambios de datos.

Estas diferencias quedan abiertas para el contraste de migración. No se presentan
como igualdad visual ni se ocultan relajando checks.

## Ejecuciones, fallos conservados y alcance de cierre

| Run (20261025-) | Retorno / segundos | Resultado y motivo de repetición |
|---|---|---|
| `030247-538412-4255d430` | 1 / 98.75 | 795 checks verdes independientes; Desktop rojo por tecla del fixture. |
| `031439-606272-88f777fe` | 1 / 33.18 | Unit gate: harness de 122 líneas; se separó sin relajar guardas. |
| `031543-570112-367fe3a3` | 0 / 87.57 | 827 verdes; revisión posterior corrigió recibo inline y scroll al iniciar. |
| `031754-399551-a4964097` | 1 / 103.35 | CalendarUI rojo por consulta obsoleta del fixture; demás grupos verdes, incluido centro. |
| `031944-016220-8942fdf2` | 0 / 78.70 | 429 verdes; CalendarUI/Deshacer y composición. |
| `032127-714616-c67bdb2e` | 0 / 82.14 | 374 verdes; foco primario tras iniciar desde Agenda. |
| `032336-487553-b049acc5` | 0 / 88.87 | 986 verdes; revisión posterior detectó foco oculto al terminar cronómetro. |
| `032742-051821-d18ce2b8` | 0 / 105.71 | 990 verdes; se libera foco oculto al cerrar y se comprueba objetivo visible en las cuatro variantes. |

Los primeros diagnósticos dirigidos también se conservan en
`build/b3-desktop-ui/diagnostic-{3,4,5,6}/` y sus logs. El fixture inicial de tecla
usaba keyCode 0; se corrigió a 126. La preparación necesitó notificar
`service.onChange(.storeChanged)` para probar la conexión real, en vez de actualizar
solo el controlador. La primera regresión de Deshacer reutilizaba intencionalmente
una consulta obsoleta del test de conflicto anterior: se refrescó antes del nuevo
recorrido válido; se mantuvo intacta la aserción de rechazo por cambio externo.

La selección del repositorio trata DesktopComposition como transversal. Se hizo
una última pasada de todos los módulos UI dirigidos con las entradas finales,
sin alterar esa regla. Los informes anteriores, incluidos verdes parciales,
permanecen en sus rutas; los de B3 se enlazan a su ubicación original.
No se suman tiempos solapados ni se promete ahorro no medido.

Por instrucción posterior expresa, **no se ejecutó audio ni `check.sh` sin flags**:
el diagnóstico independiente de audio ya demuestra `play:false`/timeout CoreAudio
incluso con el mismo binario B2 antes verde; causa interna del entorno no determinada.
Informe externo: `t3-b9376907/docs/swift-migration/B3-AUDIO-DIAGNOSIS.md`, diagnóstico
`0c4feb4`, integrado por el padre en `3efaa99`. No se cherry-pickea para este bloque.
El contraste externo siguiente corresponde al padre. No se fabrica recibo global
ni atestación preflight sobre grupos faltantes.

Sin instalación/push/PR, app personal, state personal, permisos, daemons,
dispositivos, volumen/foco/entrada global ni ventanas visibles. Sin CPU/energía
medidos. Medidor local una vez al cierre:
`/tmp/deepwork-b3-visual-parity-usage.json`; ventana compartida, sin atribución
individual de consumo. Resultado `incomplete` por límites globales/paridad residual.

Medición completada, retorno 0: `02:54:28Z–03:29:59Z` (35 min 31 s de ventana,
no tiempo exclusivo). Incluye 12 sesiones Codex y una Claude simultáneas; no
atribuye tokens, cuota ni consumo individual a este implementador.
Commit del comparador exacto: `5fec9b0`.
