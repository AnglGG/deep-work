# B3 — cierre de diferencias de paridad UI

Bloque UI completado en `6c19315`. Los puntos funcionales y geométricos 1–4 del
encargo están corregidos y comprobados. No se declara igualdad bit a bit entre
AppKit/Metal y WebKit, migración global terminada ni `deliveryReady:true`.
Audio y puerta global no se ejecutan por instrucción expresa; véase
[B3-AUDIO-DIAGNOSIS](B3-AUDIO-DIAGNOSIS.md).

## Recuperación y base

- Responsable: Sol, medium/default, proveedor codex, sin subdelegación.
- Inicio UTC de esta continuación: `2026-10-25T08:49:23Z`.
- Base: `81fafc6dda075f911783453545ddf6d11c5545ff`; producto igual a `135e07b`.
- Origen interrumpido **por cuota**: tarea `deepwork-b3-parity-residuals-20261025-r2`,
  `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-2e7f3df3`,
  HEAD `135e07b0672277928965575d7a9f1e2ad63d4b20`.
- Recuperados 28 tracked mediante `git diff --binary HEAD`, con `git apply --check`
  antes de aplicar, y los nueve untracked enumerados en el encargo. No se copió AGENTS.
  Parche SHA256 `980a45a3e32b85f87de08e1a9dcf9867a79144b79574001c2f7dd3384f60802d`;
  manifiesto individual `/tmp/deepwork-b3-recovery-manifest.json`.
- Los 37 hashes del origen se volvieron a contrastar: ninguna modificación del
  original. No se revirtió, limpió ni creó commit allí. No se copiaron builds/runtime.

La ejecución original `20261025-034707-668834-a84fa8cb` dejó 827 checks verdes
independientes, snapshotUnchanged:true y sourcesUnchanged:false. Fallaron Shell
(geometría del pie) y CalendarUI (acciones sobre el pie). Seis fuentes posteriores
no coincidían con su snapshot: CalendarReviewPresentation, CalendarLayout,
CalendarStyle, FooterChecks, PairedSoundHistory y PairedReference. Por ello no se
atribuyó ese verde al código recuperado. `build/b3-recovery-original-coverage.json`
conserva el contraste mediante el selector existente antes de las correcciones.
La evidencia aprobada de `032742` y el diagnóstico de centro permanecen intactos.

El medidor anterior `/tmp/deepwork-b3-parity-residuals-usage.json` no existe;
no se reconstruye ni se supone ejecutado tras agotar cuota. El inicio original
registrado era `03:32:08Z`; no se atribuye esa ventana a esta continuación.

## Correcciones y contratos

### Preparación, cabecera y confirmación

El formulario reserva las bandas reales de cabecera y pie y el disclosure Agenda.
El dial se ajusta al espacio disponible al preparar y conserva su caja al iniciar;
no se recortan CTA ni disclosure para ocultar el problema. Ambos son visibles sin
scroll en las cuatro variantes. Abrir Agenda desplaza el flujo de forma explícita;
la sesión sigue montada. Escape y el inicio mantienen el foco local previsto.

Música usa la banda inferior legacy cuando no hay confirmación y reserva otros
32 puntos mientras existe la confirmación de cierre. Calendario y Sonido reciben
esa reserva desde composición. La nota y las acciones de cierre siguen perteneciendo
a Sesión. El chip compacto respeta 260 puntos; el objetivo largo trunca con elipsis
y conserva su texto editable/accesible. La cabecera ajusta el resumen por palabras
con hasta tres líneas en compacto, sin la anterior elipsis de una sola línea.

La falta de «Guardado» con Deshacer/Editar tenía una causa funcional: configurar
limpiaba el mensaje aunque la confirmación siguiera vigente. Tras una operación
correcta se restaura «Guardado» mientras exista completionID; tras fallo se muestra
el error. Corregir una duración inválida vuelve a la confirmación. El texto dibuja
la duración del registro guardado. Regresión real: finalizar → duración inválida →
duración válida; PNG `*-prepared-saved.png` incluye «Guardado · 1 s» y ambas acciones.
No se ha usado clipping como arreglo.

### Agenda e identidad

Las filas se conservan por occurrenceKey y reciben el evento actualizado, incluidos
sus nombres accesibles. Los encabezados se conservan por fecha local, no por el
texto «Hoy»/«Mañana». La misma fecha conserva su nodo al cambiar de etiqueta a
medianoche. Antes de reemplazar datos se guarda la ocurrencia visible y su
inset; layout restaura ese ancla y limita solo el extremo del documento.

Recorrido oculto con 20 eventos: scroll intermedio, foco en clasificación, Actualizar,
cambio de tema, actualización de título y eliminación de una entrada anterior al
ancla. Se conservan nodo, encabezado, foco y offset exactos. Cerrar/reabrir mantiene
el scroll. Hay una regresión adicional de Mañana → Hoy. El reset del flujo de
Sesión sigue limitado a una transición intencional de sesión.

### Calendario

El reloj de presentación es inyectado: Ahora, Hoy, rango y fixture comparten el
mismo instante. La posición inicial se calcula al mostrar por primera vez la
pestaña con sus dimensiones finales, no mientras estaba oculta y vacía. Los
refresh posteriores conservan la posición manual.

La altura del documento incluye un bloque mínimo de 28 puntos que desborde el
final del día; antes quedaba fija en 1586. Esto explicaba la discrepancia al abrir
junto a medianoche. Se conserva la aserción original de viewport, sin relajarla.
Bloques mínimos muestran título/tiempo efectivo; los demás conservan hora y título
ajustado. Realizado usa la superficie suave. El cierre opcional ocupa espacio solo
si hay un plan revisable; texto y acciones quedan sobre el pie.

La revisión automática se basa en sesiones **finalizadas**, incluidas las de cero
segundos, no en elapsedMs positivo de una sesión activa. DesktopComposition proyecta
las claves de sus registros terminados por una lectura inyectada `finishedPlanKeys`;
CalendarUI no importa Sessions ni abre persistencia. Se conserva selección explícita
y la alternativa de prioridad vencida. Pruebas: activo con tiempo no ofrece revisión;
terminar ofrece su plan; cero segundos sigue siendo revisable.

### Historial y Sonido

Los fondos usan los RGB sRGB de los tokens CSS, incluidos los canales azul de los
extremos oscuros. Historial recupera geometría del gráfico, 109 puntos interiores
más borde, mezcla superficial 38 %, barras de objetivos redondeadas, cifra tabular
y ancho de duración medido. La semilla canónica de nueve registros y referencias
versionadas se conserva; no se alteraron datos para igualar el dibujo.

Sonido recupera superficie, selección activa y cápsulas de la familia existente.
Los errores se sitúan bajo pista/controles; no reducen la biblioteca cuando hay
espacio. Reintento, volumen y Deshacer tienen bandas propias. El error admite dos
líneas completas. Cuando todo el contenido requiere más alto, solo se reduce el
viewport desplazable de la lista para respetar el pie. Se comprobaron biblioteca
vacía con error y error junto a eliminar/Deshacer; no se oculta el error ni la acción.

No hay cambios de dominio, persistencia, adaptadores de audio, tooling, dependencias
o límites de módulos. Todos los Swift tocados tienen como máximo 100 líneas y se
conservan interfaces/domain_to_domain. El comparador exacto de centro no cambia;
sus aserciones siguen en Shell. No se rehízo su diagnóstico ni se añadieron tolerancias.

## Referencia emparejada y revisión visual

Se aplicaron angl-development, Ponytail e Impeccable en modo Operate sobre el diseño
aprobado. Se revisaron DESIGN, contexto B2/B3, fuentes legacy y renders reales.
No se abrió una nueva dirección de diseño. La revisión nativa de jerarquía/foco,
tema, ajuste y overflow se hizo dentro del bloque; el detector web no se presenta
como prueba de AppKit. No se ejecutó VoiceOver ni una sesión visible de usuario.

`LegacyParityHost` es exclusivamente un harness WKWebView oculto, offline y con
almacén efímero. Lee web/ del mismo snapshot congelado. No entra en producto:
WebKit de producto sigue limitado a YouTube. Calendar y audio externos son fakes.

Las cuatro combinaciones 560×660/420×520 × claro/oscuro tienen los mismos eventos,
instante, registros, doce fuentes, URL elegida, pista y estados pausa/reproducción/
error en ambos renderers. Se comprueban IDs, tiempos, tipo, objetivo, biblioteca,
URL y playback. Se corrigió un error del fixture: Codable no incluye el derivado
ownedWithoutGuests; el par legacy debe recibirlo explícitamente. La diferencia
anterior de bloque sólido frente a solo lectura no justificaba cambiar el producto.
Calendario incluye viewport inicial y franja de mañana a offset 512. Historial añade un par
vivo con todos los registros de la composición además de la semilla canónica de nueve.

El último Desktop genera **116 PNG completos @2x** (1120×1320 o 840×1040).
`build/b3-parity-final-capture-index.json` contiene dimensiones, rutas y SHA256.
Se inspeccionaron renders representativos de ambos tamaños/temas, preparación,
confirmación, Agenda larga, Calendario, Historial y estados de Sonido, y se corrigieron
los recortes encontrados. Las matrices completas y las aserciones geométricas de
las cuatro variantes quedan en runtime; no se afirma inspección humana de cada PNG.

Se conservan diferencias de raster, baselines/antialiasing y representación de
controles AppKit frente a CSS/WebKit (select, edición, foco y menús). No se exige
igualdad bit a bit ni se inventa un umbral perceptual. No quedan defectos funcionales
o geométricos identificados pendientes dentro de los recorridos del encargo.

## Evidencia final y alcance

`build/b3-parity-final-evidence.json` usa inventory + coverage_plan + green_reports
originales del runner. Acredita **1.070 checks UI/unit vigentes**, con 612 hashes de
entrada actuales; cero diferencias con el snapshot final. No es un delivery.json.

- Unit227, Shell122, Session108, SessionFeatures178 y Desktop207:
  `verification/runtime/20261025-101049-500823-ae28680d/summary.json`.
- CalendarUI73: `verification/runtime/20261025-100421-694273-6a4729e3/summary.json`.
- SoundUI44: `verification/runtime/20261025-100819-040665-8253f0f6/summary.json`.
- History111: `verification/runtime/20261025-095632-314287-0289dc29/summary.json`.

Cada run tiene passed/snapshotUnchanged/sourcesUnchanged:true al finalizar; el
selector acredita qué grupos siguen vigentes tras los ajustes posteriores.
El mapa incluye SHA256 de cada summary y enumera grupos globales ausentes.
La pasada amplia de UI `095632` respondió al nuevo contrato de composición de
revisión opcional; las correcciones posteriores repitieron solo consumidores
invalidados. No se repitió una completa por rutina ni se ejecutó audio.

Los fallos, comandos, duración de cada pasada e invalidaciones están en
[RESULTS](../../verification/RESULTS.md), sección de recuperación B3. No se editó
código durante las pasadas. `git diff --check` y guardas de estructura verdes.
No se atribuyen tiempos exclusivos de implementación ni ahorros causales; las
ventanas de runner son secuenciales, sus grupos internos se solapan.

El cierre global corresponde a Astra después del contraste externo de audio y
la puerta de entrega por impacto. No hay instalación, push, PR, intervención en
app/state personales, permisos, daemons, dispositivos, volumen, foco/entrada global
ni ventanas visibles. No se limpian fuentes ni evidencias.

Medición ejecutada una sola vez, retorno 0: `08:49:23Z–10:17:47Z`,
`/tmp/deepwork-b3-parity-recovery-usage.json`, resultado `incomplete` por el cierre
global bloqueado. Ventana compartida: siete sesiones Codex y una Claude; no
atribuye consumo individual ni permite sumar esta ventana a otras solapadas.
