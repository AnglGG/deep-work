# B3 — recuperación R4 y correcciones del recorrido del vídeo

Implementación única gpt-6.1-sol medio/default, sin subdelegación. Worktree T3
`t3-300862e7`, base `d3176150e528988adaff47248e3e4c26e4508518`. Astra revisa y
coordina instalación; aquí no se instala, abre, cierra ni modifica la app personal.
La autorización de instalar se conserva, con backup/cierre gracioso del trabajo
activo a cargo del coordinador. La aceptación personal no queda sustituida por
un fixture.

## Recuperación y alcance

El checkout original `t3-63b7b49f` permanece intacto, igual que R3. Antes de aplicar
se capturaron HEAD, diff binario y SHA256 de los 15 archivos modificados y del
untracked propio `CalendarWorkChecks.swift`; `git apply --check` pasó en el nuevo
checkout limpio. Se aplicó solo ese parche y se copió ese único untracked, sin
aplicar de nuevo R3, sin reset, commits o limpieza del original ni copia de builds.

Huellas y parche: `build/video-ux-r5/recovery-hashes.json`, `recovery.patch`;
originales `/tmp/deepwork-r4-recovery-{hashes.json,patch}`. SHA256 del parche:
`8efe68cb4b56ae7dba50de1e241dbfe79fc42217ac83cdaaa1df7f3d36beefe0`.
El baseline local `task-baseline-recovered.json` se capturó después de recuperar;
el delta total sigue siendo el diff frente al HEAD base identificado arriba.
No se toca AGENTS ajeno, servicios personales ni permisos.

Skills consultadas: angl-development, diagnosing-bugs, verification-loop,
debugging-wizard, Ponytail e Impeccable Operate/craft-floor/animate/polish/
critique/audit nativo; apoyo HIG local y accessibility. Se aplican diagnóstico
con regresiones, cambio mínimo, revisión renderizada y selección por impacto.
La crítica visual es **degradada, un solo contexto por prohibición expresa de
subdelegación**; Astra realiza la revisión independiente. El detector web no
aplica a AppKit/Metal. PRODUCT conserva su descripción histórica de WKWebView;
no se ejecuta init ni se modifica configuración por ese drift.

## Vídeo y audio: checklist completo

Se leyó la transcripción local completa y se inspeccionó visualmente el vídeo
original hasta el final mediante una secuencia local a 2 fps hasta el final (79,497 s). Contacto temporal en
`/tmp/deepwork-review-r5-contact.png`, sin imágenes/contenido personal en el repo.
La transcripción original está en `/tmp/deepwork-video-review-transcript.srt`.
No se subió audio/vídeo ni se volvieron a ejecutar modelos de transcripción.

| Momento y observado | Reproducción y corrección | Prueba y límite |
| --- | --- | --- |
| 0–8: Temporizador/Cronómetro tarda mucho | R2 con 1000 registros, 40 eventos, 20 planes y adaptador público. Se evitan invalidaciones iguales de Calendario, contexto y Shell; preparación deja de inspeccionar tras el primer candidato válido. Sin cache de planes entre revisiones. | Botones con tracking AppKit local, commit persistido, handler y layout separados; pendiente repetir en la instalación personal. |
| 9–18: dial/duración a saltos | Mismo host/carga; gesto real de 20° que debe persistir 60 minutos. Se quitan consultas repetidas y búsquedas de historial que terminaban sin trabajo. | No se utiliza como evidencia el gesto que no supera un paso. Selección/edición nativa y Return exacto se prueban aparte. No se prometen 60 fps. |
| 19–29: falta vibración; Historial/Sesión mejorable | Producción usa `NSHapticFeedbackManager.defaultPerformer` con app activa; el callback ocurre después del cambio confirmado. La reducción de trabajo evita demorar ese punto. Se conserva el mapeo de pasos/hitos y las alternativas visuales/teclado. | GestureChecks verifica pasos/hitos con callback fake. No se prueba vibración física ni configuración del trackpad en segundo plano: **pendiente de aceptación física**, no se declara reparada solo por el stub. Navegación se mide en el host real aislado. |
| 30–41: no permite escribir objetivo | Sustituir la celda de NSTextField dejaba edición/selección deshabilitadas. Se activan explícitamente en objetivo y nota; mantiene objetivo libre y personalizado de plan. El hit test recuperado tenía coordenadas erróneas y se corrigió para el padre AppKit. | Clic local crea field editor; selección/reemplazo real, primer responder, inicio, historial, Undo y reapertura de store. Host compuesto conserva texto/selección durante refresh y objetivo propio con vínculo planificado. No se usa setter como única prueba. |
| 42–47: Agenda lenta, Música relativamente aceptable | Agenda cerrada conserva nodos sin reconstruirlos; al abrir lee y representa el contenido actual. En cada render abierto comparte una lectura de eventos entre títulos y filas. No se modifica el servicio de música. | Identidad, scroll/foco y cambios externos mientras cerrada/reabierta; medición Agenda/Música con carga. No acredita red YouTube/audio audible real. |
| 48–55: azul al cerrar Música y caja sobre minutos | ShellButton/SoundButton dibujan foco neutro; editor elimina focus ring y selección AppKit duplicados. La selección sigue dibujada en las cifras Metal con contraste monocromo. | Capturas claro/oscuro normal/compacto; selección, reemplazo y Return nativos; foco vuelve a Música. No se elimina navegación de teclado ni accesibilidad. |
| 56–63: círculo exterior adicional | El círculo separado del dial corresponde al indicador de teclado persistente tras el clic. El puntero conserva first responder sin ese indicador; una acción de teclado vuelve a mostrarlo. | GestureChecks exige foco de dial operable sin aro al arrastrar y visible con teclado. Materiales, malla y aro físico Metal se conservan. |
| 64–69 y cola hasta 79,497 | Cierre verbal «eso es todo»; no se identifica otra petición funcional en la cola visual. | No se inventan errores ni acciones a partir de la ausencia de texto. |

## Causas y contratos

- `CalendarScreen.reservesCompletionBand` y `ShellHostView.sessionOverlayPresented`
  invalidaban layout aun con igual valor. `setPreparationContext` también invalidaba
  geometría idéntica. Cambios reales siguen invalidando.
- Layout de Calendario leía planes/progreso/revisión y conflictos repetidamente.
  Comparte planes dentro de la operación, calcula conflictos una vez por layout,
  comparte planes con timeline y omite layout oculto. Draw calcula su mensaje de
  conflicto una vez. No hay cache de estado de dominio entre revisiones.
- `preparedEvent` filtraba todos los eventos para tomar el primero. Usa `first`;
  `overlappingEvent` utiliza el foco ya calculado en esa misma consulta. Se mantiene
  revalidación antes de iniciar y todas las reglas de visibilidad/tipo/fecha.
- `synchronize` pedía actualizar el flag padre incluso sin tramos; esa función
  volvía a buscar todo el historial antes de retornar. Se comprueba la misma
  condición antes de llamarla. Para registros con tramos conserva la función,
  lecturas vigentes, escrituras y orden exactos. No cambia ACK, outbox, journal,
  versión, replay, rollback ni ownership de la persistencia.
- Agenda cerrada difiere solo presentación. Abrir siempre refresca y representa;
  no cachea lecturas externas ni presenta datos cerrados como actuales.

Módulos/consumidores se mantienen en sus manifests; archivos Swift modificados
siguen ≤100 líneas. No hay dependencia, background worker, API de prueba/hook de
producción ni patrón visual nuevo. El único API ampliado reutiliza planes ya
leídos para calcular progreso en CalendarDomain, sin trasladar reglas a UI.

## Bucle rojo y evidencia conservada

R4 sí había terminado el cambio de conflictos una vez por layout: el recuperado
pasa CalendarUI (83 checks). Sus fallos y reportes originales se conservan en su
worktree; no se heredan como verdes sin revisar. El rojo de objetivo editable y
los hit tests incorrectos figuran allí; el último no era prueba de un overlay.

R5 conserva fallos de tooling/prueba, sin borrarlos:
- Primer contacto de frames no pudo usar PIL (no instalado); se utilizó ffmpeg
  existente, sin dependencias nuevas.
- Baseline con ruta `build/swift-modules` inexistente: error de compilación.
- Baseline de producto se solapó con una compilación de pruebas y falló el watchdog;
  se descarta para comparar rendimiento. La repetición aislada usa los módulos
  R2 originales y no tiene builds/suites/sampler concurrentes.
- WorkBudgetChecks inicial intentó asignar una propiedad let: corregido solo el
  harness. Rojo válido posterior: búsquedas del historial al sincronizar legacy.
  La guarda previa lo deja verde sin reducir registros/eventos ni umbrales.
- Prueba de igualdad del contexto sin terminar el layout de alta: su flag aún
  reflejaba el alta anterior. Se vacía ese layout antes de medir la asignación
  igual; se conserva el fallo y se repite únicamente SessionFeatures.

El rojo de historial está en `20261025-133825-879912-aaa5be4f`, el verde dirigido
CalendarDomain/CalendarUI/SessionFeatures en `20261025-133915-653134-e888d9ce`.
Las correcciones finales de pruebas de edición/contexto tienen su verde propio.

La primera revisión visible R5 (`visible-final`, 31 checks verdes) reveló un fallo
que los asserts de propiedades y el bitmap oculto no demostraban: AppKit seguía
dibujando selección inactiva sobre los dígitos. Se conserva esa evidencia y se
corrige con un field editor **dedicado** para minutos: sigue siendo NSTextView,
con entrada, selección, teclado y accesibilidad nativos; únicamente omite su
pintado y el caret duplicados porque Metal ya los representa. No se oculta el
view, no se pone alpha a cero ni se modifica el field editor compartido del resto
de campos. Se corrige también el marco de edición del objetivo para mantener
el mismo padding y centrado que el estado de lectura. Estas correcciones
invalidan los grupos que consumen SessionUI; se repiten los afectados, no
CalendarDomain/CalendarUI/adaptador/sonido ya independientes.

Se revisó además el callback de expansión en DesktopComposition. Su regla de
impacto es transversal; se conserva esa coordinación y su contrato existentes,
con las optimizaciones acotadas a CalendarUI. La primera apertura de Agenda
paga construir sus controles; no se vende el coste desplazado de Agenda cerrada
como ahorro global. No se cambia el selector ni se exceptúa una dependencia para
reducir la verificación.

El cierre dirigido `20261025-135430-694271-31758950` conserva unit (227),
SessionFeatures (208), Session (108) y Shell (124) verdes; Desktop agota timeout
por el clic de objetivo del harness. Sample de su PID **aislado** 80219:
`/tmp/deepwork-r5-isolated-hang.sample.txt` (1 s), main en NSTextView.mouseDown
esperando eventos, no CPU de negocio. El mouse-up preencolado podía consumirse
antes de que el campo entrara en su seguimiento nativo tras centrar la edición.
Se corrige solo `ObjectiveInputChecks`: timestamp monotónico y mouse-up local
entregado durante el tracking loop por Timer de 20 ms. El repro pequeño
`build/video-ux-r5/connected-repro/run.log` pasa el recorrido conectado completo;
no se quita el clic ni se sustituye por setter. Se repite Desktop + unit, sin
repetir los tres grupos verdes independientes. No se muestrea la app personal.

## Medidas finales y revisión temporal

No hay builds/suites/sampler concurrentes con las medidas finales. El caso
integrado conserva **1000 registros del fixture R2 (forma legacy), 40 eventos,
20 planes**, el adaptador público EventKitCalendarService con backend en memoria,
el host y las vistas reales. No es una lectura del calendario/documento personal.
No se rebaja el watchdog de 250 ms ni se reduce carga para conseguir verde.

| Entrada local | R2 handler / hasta layout (ms) | R5 vigente handler / hasta layout (ms) |
| --- | --- | --- |
| Primer Cronómetro | 133,01 / 149,36 | 87,63 / 87,84 |
| Siguientes modos | 87,57–92,78 / 103,86–109,13 | 25,62–32,40 / 25,74–32,53 |
| Duración | 100,34 / 116,78 | 25,96 / 26,10 |
| Dial, persiste 60 | 83,16 / 100,88 | 8,61 / 8,69 |
| Primera Agenda | 37,11 / 46,64 | 79,56 / 79,67 |
| Música | 28,31 / 30,75 | 31,50 / 33,26 |
| Historial / Calendario / Sesión | 7,37 / 16,22 / 10,97 hasta layout | 6,84 / 7,43 / 1,66 hasta layout |

Agenda paga su primera construcción al abrir, en lugar de reconstruir mientras
está cerrada; **no mejora esa cifra concreta**. Sigue bajo el mismo watchdog, con
reapertura actualizada y scroll/foco conservados. Música no muestra una mejora
medida en esta muestra. No se extrapolan los resultados de modos/dial al resto.

R2 aislado: `build/video-ux-r5/r2-baseline-isolated/`; R5 vigente:
`verification/runtime/20261025-140012-152593-5768c997/swift-desktop/calendar-latency/`.
El sample real instalado previo sigue siendo evidencia separada en B3-LATENCY-
REAL-INSTANCE; esta candidata no certifica su experiencia personal.

Pasada visible final autorizada `build/video-ux-r5/visible-current`: retorno 0,
31 checks, 560×660 y 420×520, claro/oscuro. Modos 11,47–35,27 ms de handler;
dial 15,28/21,21 ms. Hueco máximo de callbacks CADisplayLink 56,22/48,42 ms,
cero huecos >100 ms en esta muestra. Los callbacks **no son frames GPU
presentados**, no certifican 60 fps ni retraso cero. PNG de objetivo editado,
minutos seleccionados y foco de Música revisados: ya no aparece la selección
AppKit duplicada ni azul; objetivo centrado, selección legible, dial físico intacto.

`visible-press-current`: retorno 0, 29 checks. El botón muestra highlight mientras
mantiene modo confirmado Timer; mouse-up local a 80 ms permite el commit y la
transición. Primer callback con highlight a 10,47 ms desde iniciar la sonda;
no equivale a latencia de hardware. Handler/layout se miden aparte de raster
oculto y de las posiciones de presentación Core Animation. La secuencia también
comprueba Return del editor, retarget/reduce motion, lifecycle y error durable.
Las dos pasadas son no activantes, sin ventana key, sin input global, audio real
ni servicios personales, y terminan sin ventanas visibles.

Crítica/acabado nativos: se conservaron jerarquía, composición, materiales y
familias; las prioridades bloqueantes de edición y doble selección se corrigieron
antes de la puerta. Foco de teclado visible y neutro, selección/Return/Escape y
rollback cubiertos por los grupos. No se ejecutó VoiceOver/Accessibility Inspector
ni vibración física: no se declara conformidad asistiva completa. No hace falta
un ancho intermedio nuevo para este ajuste local, sin cambios responsive; se
conserva la cobertura normal/compacta del proyecto.

## Cierre por impacto

Los grupos quick requeridos tienen feedback dirigido verde vigente; se evita
repetirlos mediante un --quick completo solo para obtener la misma evidencia.
`--record-review build/reviews/video-ux-r5-20261025.json` valida esos grupos,
diff/consumidores y PNG actuales de SessionFeatures y CalendarUI. Es atestación
del implementador, no aprobación humana. La revisión independiente sigue con Astra.

`zsh scripts/check.sh` **sin flags**: retorno 0, unit 227 (19,52 s; runner 20,11 s)
y 40 grupos conservados por hashes; `deliveryReady:true`, passed,
snapshotUnchanged y sourcesUnchanged true. Recibo:
`verification/runtime/20261025-140514-951173-650ddeee/delivery.json`.
Informes originales R1/R2 enlazados localmente en runtime, sin reescribir sus
summaries; huellas en `build/video-ux-r5/reused-evidence-originals.json`. No se
cambia el mapa de selección ni se añade una suite completa adicional.

El último feedback Desktop + unit pasó 514 checks en 70,07 s. Los informes
parciales conservan los verdes independientes y el timeout original. Todos los
comandos, fallos y renders quedan disponibles; no se borran runs. No se suman
fases de orientación, implementación y pruebas solapadas como ahorro medido.

## Candidata y traspaso

`zsh scripts/build.sh`: retorno 0. Candidata no instalada ni abierta:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-300862e7/build/Deep Work.app`.
Firma estricta válida: Apple Development: Ángel Gallego (FYT3CY62ZP),
TeamIdentifier P8S62G64UF. Inventario de 23 archivos, manifiesto de fuentes/receta/
recursos, binarios y entradas del recibo coinciden. Evidencia:
`build/video-ux-r5/candidate-evidence.json`; fingerprint binario
`389eb74282be0a93d4e0190de13f7bb1e0cbec9d7a063cea0e35e6f6c85d576c`.
SHA256 de delivery:
`5ed4f0ce4abe3773e38d4e7c94f78ac527b4f7606a4c9d5a3a811c3a184c7c3a`.

Medidor ejecutado una vez por R5, ventana compartida sin atribución individual,
`/tmp/deepwork-video-ux-sol61-r5-usage.json`. Inicio registrado
13:27:50.613693Z; orientación anterior, documentación/commit posterior fuera de
la ventana. Resultado `incomplete` por aceptación personal/hardware pendientes,
aunque la puerta técnica está verde. Marca inicial conservada en
`build/video-ux-r5/usage-start.json`. No se identificó un medidor R3/R4 en las
rutas disponibles; no se inventa ni se reconstruye su consumo. No se suman
ventanas compartidas ni se infiere ahorro de cuota.

Astra debe revisar diff/evidencia y la candidata antes de coordinar la instalación
ya autorizada, protegiendo trabajo activo con backup y cierre gracioso. Después
hay que repetir el recorrido del vídeo sobre la instalación, especialmente el
trackpad físico. La ausencia de vibración no tiene aquí una causa física probada;
el callback fake no la da por reparada. No se afirma que todos los problemas
personales hayan desaparecido por estos resultados sintéticos. No hubo cambios
de permisos, tccutil, llavero, volumen, daemons, red YouTube, EventKit personal,
lectura del documento personal, input global ni intervención sobre la app activa.
