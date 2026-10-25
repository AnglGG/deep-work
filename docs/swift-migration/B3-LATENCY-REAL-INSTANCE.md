# B3 — latencia de la instancia real (regresión todavía pendiente de validación personal)

Único implementador Sol medium/default, sin subdelegación. Worktree T3
`t3-4c8351c7`, base resuelta `2feeddb03a4d7232e2176eebeefb8f0c8593f447`.
Árbol inicialmente limpio; raíz/AGENTS ajeno intactos. Skills: diagnosing-bugs,
angl-development/verification-loop y ponytail. No cambia diseño, interacción,
motion, persistencia, IDs ni contratos públicos. Baseline único
`build/latency-real/task-baseline.json`. Primera marca UTC guardada: 12:50:07Z;
la orientación inicial precede la ventana del medidor.

## Identidad real y evidencia acotada

PID 86304, ejecutable `/Users/angelgallegogueto/Applications/Deep Work.app/Contents/MacOS/DeepWork`;
arranque 25/10/2026 13:47:45 +0100. Los **23 archivos** coinciden byte a byte
con la candidata anterior de `t3-99c05e28/build/Deep Work.app`. Firma estricta
válida; UUID del ejecutable y las 15 dylibs cargadas en el sample coinciden con
los Mach-O instalados. Los **625 hashes** del recibo original coinciden con HEAD
base de esta tarea. `build/latency-real/identity.json` registra hashes, UUID,
source-manifest y comparación. No hay evidencia de copia vieja.

Astra terminó el sample pasivo antes de empezar aquí: retorno 0,
`/tmp/deepwork-installed-latency-86304.sample.txt`, 20 s / intervalo solicitado
10 ms, inicio local 13:48:32.720 +0100. No se inició otro perfil de producción.
Se analizaron solo identidad y stacks; no documento, memoria, contenidos de
Calendario, logs generales, permisos ni servicios personales.

1595 muestras de main. Cuentas inclusivas del árbol, sin sumar tabla plana:
430 bajo RuntimeCommands.configure (cuatro ramas independientes); 254 bajo
NativeDial.mouseDragged; 163 bajo SessionButton.invokeAction. De las 430,
varias ramas descienden a synchronize → refreshCalendar y onChange → refresh →
DesktopSessionContext.refresh → preparación/agenda. 40 muestras adicionales
bajo CalendarScreen.layout → layoutControls → plans/priorityProgress/reviewPlan.
12 bajo Metal.waitUntilCompleted. La construcción ISO8601DateFormatter aparece
216 veces muestreadas en ramas de main; dateFromString, 133. No son duración por
clic ni conteo de llamadas. No se demuestra bloqueo de EventKit o red en estas
ramas. La confirmación del usuario de qué acciones realizó durante el sample
seguía pendiente; los stacks prueban entrada real, no identifican cada control.

Vídeo original local conservado sin modificar/exportar: el coordinador comunicó
79,497 s, cambios de modo visibles aproximadamente 3,5–7,5 s, dial/duración
10–17 s, Historial 20–25 s, Agenda ~40 s, Música ~45 s y editor ~55/70 s.
No se copian imágenes personales ni contenido al repositorio. Esa revisión fue
del coordinador, no una inspección de frames por este implementador. No se
sincronizan relojes de vídeo/sample ni se infiere mouseDown desde el cursor.

## Por qué la prueba anterior no lo detectaba

`seedLatency` tenía Calendario desactivado y cero eventos. Las pruebas visibles
anteriores solo añadían un evento después de medir modos/dial. Cambiar modo
publica el commit y sincroniza; ambos caminos refrescan el contexto de Sesión.
Con eventos reales, preparación/agenda vuelven a validar y analizar fechas
muchas veces. La optimización previa evitaba renderizar Calendario oculto,
pero `session.onPresentationChange` sigue asignando `reservesCompletionBand`;
su didSet invalida layout incluso si el valor no cambió. AppKit puede recorrer
el árbol oculto, y layoutControls lee planes varias veces. Este trabajo sí está
en el sample real. No se atribuye al tamaño personal un número inventado.

## Bucle rojo y experimentos de una variable

Sin builds, suites ni sampler durante medidas; todos los datos son sintéticos.
Se conservaron binarios originales en `build/latency-real/baseline-modules`.

Comando inicial:
`python3 build/latency-real/run.py build/latency-real/baseline-modules build/latency-real/baseline-events-r2`.
Retorno **1**, 40 eventos: cuatro handlers 892–984 ms, layout 242–247 ms;
0 eventos: 1–10 ms / 0,24–0,35 ms; 10 eventos: 236–240 / 61–64 ms.
Botones reales con tracking local, NativeRuntime, DesktopApplication,
ShellWindowController y runloop reales, Calendario oculto. Backend externo fake.
La espera explícita de runloop de 100 ms no se presenta como latencia de clic.

Hipótesis enviadas antes del cambio: construir/configurar parser por fecha;
repetición de lecturas de preparación/planes; espera Metal/servicios.
Primer cambio: dos formatters con las mismas opciones originales, serializados
por NSLock. `parser-events-r2`: retorno 0; 40 eventos, handler 222–227 ms,
layout 63–81 ms. La misma semántica mejora, pero queda trabajo repetido.
Segundo cambio: NSCache limitada a 512 fechas por cadena completa, con el mismo
parser original y lock. `cached-events`: retorno 0; handler 22–82 ms,
layout 10–16 ms. No se cachean eventos, planes ni consultas; fechas cambiadas
son claves nuevas. Evicción afecta coste, nunca validez. No se cambia el parser
por FormatStyle ni se normaliza el JSON persistido.

Se elevó el seam para evitar otro verde engañoso:
`python3 build/latency-real/integration.py build/latency-real/baseline-modules build/latency-real/integration-baseline`.
Adaptador público EventKitCalendarService con backend en memoria, 1000 sesiones,
40 eventos, 20 planes, host y entradas locales reales. Retorno **1**:
958 ms handler / **1214 ms hasta layout**, watchdog 250 ms rojo.
Mismo consumidor con parser corregido en `integration-final-r2`: retorno 0;
modos/duración, dial que persiste 60 minutos, Agenda, Música, Historial,
Calendario y vuelta, cambio externo por debounce real del adaptador; cero
escrituras del servicio y cero efectos falsos. El grupo swift-desktop conserva
este recorrido. Los fallos quedan guardados; no se rebaja el umbral.

## Ventana visible propia y límites

Comando opt-in autorizado:
`python3 verification/swift-modules/DesktopComposition/diagnostics/run.py --allow-visible --calendar-workload build/latency-real/visible-calendar`.
Retorno 0, 15 checks. Panel no activante, datos sintéticos, identidad ad-hoc,
autocierre, sin input global/foco. Cero activaciones/key y cero ventanas visibles
al terminar. Escritorio 560 y compacto 420; capturas solo del windowID propio
fuera del tramo temporal, revisadas. Conserva diseño y flujo existentes.

Handlers visibles modo/duración: 69–90 ms; dial que cambia duración, 79–84 ms.
CADisplayLink: huecos máximos 119,64 / 114,92 ms, 5 / 4 huecos >100 ms en 77
intervalos por tamaño durante ráfagas. Son callbacks, no frames GPU presentados.
No se promete 60 fps, fluidez máxima ni cero retraso. Esta carga es mayor que
el fixture anterior; no se comparan sus máximos como iguales. El vídeo real
sirve como recorrido de aceptación pendiente de repetir sobre la candidata.

## Verificación y candidata

Feedback `check.sh --quick`: retorno 0, **743 checks / 6 grupos**, 94,72 s.
Run `20261025-130050-293841-6c3f37b7`, passed/snapshotUnchanged/sourcesUnchanged
true. Cubre unit, CalendarDomain, CalendarAdapter, CalendarUI, Desktop y NativeApp.
Parser: igualdad exacta con el original para fracciones/offsets/inválidos/DST,
1200 lecturas concurrentes y 600 claves distintas para probar evicción.
La pasada congelada acredita modos 87–138 ms / 103–155 ms hasta layout;
dial con cambio persistido 81 / 98 ms; duración 100 / 117 ms. No se sustituyen
estas cifras por las del fixture sin planes.

Diff completo y PNG propios/Calendario revisados. Revisión trazable:
`build/reviews/latency-real-r2-20261025.json`. `check.sh` **sin flags** retorno 0:
`verification/runtime/20261025-130329-301138-c6056e96/delivery.json`,
SHA256 `503bd603637def17d3642e17f6b3269a4a830c153ca5e101635e7b3e0c30c824`.
**deliveryReady:true**, passed/snapshotUnchanged/sourcesUnchanged true; ejecuta
unit (227 checks, 18,05 s) y conserva 40 grupos: cinco del quick actual y 35
independientes de t3-99c05e28. Se enlazan los informes originales mediante
symlinks locales ignorados de verification/runtime, sin modificar sus hashes ni
su evidencia. No completa adicional. No código editado durante la entrega.

`zsh scripts/build.sh`: retorno 0. Candidata **sin instalar ni abrir**:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-4c8351c7/build/Deep Work.app`.
Firma estricta válida, Apple Development: Ángel Gallego (FYT3CY62ZP),
TeamIdentifier P8S62G64UF. Los 23 archivos están inventariados; source-manifest,
fuentes/receta/recursos y huella de binarios coinciden. Binary fingerprint:
`f88d05b3ca7591bfdb1997c03df01459a4aca88200ebd1d7d736d101ae80d48e`.
Evidencia `build/latency-real/candidate-evidence.json`.

El rojo y los dos experimentos se conservan, además de dos fallos del harness
provisional: compilación sin contexto MainActor y un deployment target omitido.
Se corrigió únicamente ese tooling temporal antes de medir. No se confunden con
fallos de producto. En revisión se detectó que el primer gesto de dial no
superaba su paso de redondeo: esa muestra de 0,2 ms no acredita una edición;
se cambió el gesto a 20° y se exige persistir 60 minutos. Solo se repitió la
medición afectada antes del quick; las cifras finales usan el gesto efectivo.

Medidor ejecutado **una vez**, retorno 0, ventana compartida sin atribución
individual: `/tmp/deepwork-installed-latency-r2-usage.json`. Resultado
`incomplete` porque falta aceptación de la instancia personal. La ventana UTC
figura en el JSON; orientación previa y documentación/commit posterior quedan
fuera. Disponibilidad de registros no acredita consumo cero ni ahorro.

Último inventario del PID 86304: sigue abierto en la ruta instalada. No instalar,
cerrar, reiniciar ni sustituir la app activa sin coordinación del responsable:
«No instalar candidato sin revisión coordinador». La autorización de instalación
previa se conserva; requiere proteger el trabajo activo. El siguiente checkpoint
es revisión y sustitución coordinada, después repetir modos/dial/Historial/Agenda/
Música/editor del vídeo con la candidata y correlacionar observación/perfil si
persiste demora. No se considera resuelta la experiencia personal por resultados
de laboratorio. No hubo acceso al documento personal, EventKit store, audio de
red, input global, cambios de permisos ni intervención sobre la app instalada.
