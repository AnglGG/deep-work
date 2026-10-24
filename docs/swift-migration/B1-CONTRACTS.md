# B1 — contratos y conexión para B2

## Targets y dirección de dependencias

`scripts/swift_targets.py <output>` compila módulos Swift macOS 14+, sin descargar
paquetes ni arrancar aplicaciones: Sessions, Contracts, Infrastructure, SessionUI
y Composition. El harness enlaza esos módulos; los internos no se exportan.

- `Sessions`: Foundation. Sus APIs están en `apis/domain_to_domain`; core contiene
  tiempo/tramos, active conserva el ciclo y history conserva notas/undo del cierre.
- `SessionUI`: AppKit y adaptador OpenGL nativo. Consume Sesiones exclusivamente
  mediante aliases en `interfaces/Sessions.swift`; no recibe estado escribible.
- `Infrastructure`: implementa SessionStorage sobre StateStore existente, importando
  la superficie de Sesiones por `interfaces/`. Reloj de sistema fuera de reglas.
- `Contracts`: valores de intención para Calendario/Sonido/shell, sin frameworks UI.
- `Composition`: único lugar que conecta el dueño de registros, pantalla y efectos.

La guarda de tooling rechaza imports prohibidos y ciclos y exige <=100 líneas
por archivo nuevo mantenido. El harness pide al compilador rechazar un consumidor
que intente construir `ActiveSessions` o escribir `SessionRecord.elapsedMs`.
El código legacy aún no sustituido sigue inventariado para su retirada B2–B4;
no se considera una excepción permanente de tamaño.

## Sesiones y estado

`makeSessions(storage:clock:identify:)` devuelve capacidades segregables:

| Puerto | Operaciones / consumidor |
|---|---|
| SessionCommands | configure, start, pause, resume, finish, checkpoint, tick; UI/shell/preparación |
| SessionsReading | snapshot y records por valor; UI/Historial/Progreso/Calendario |
| SessionHistoryCommands | undoFinish y updateNote por ID; cierre/Historial |
| SessionAudioControl | setAudioPaused; Sonido solicita, Sesiones escribe |
| SessionCalendarMetadata | lectura/parche solo de claves permitidas por ID/índice; ledger Calendario |
| SessionStorage | load/save con acuse síncrono y throws; infraestructura |
| SessionClock | milisegundos epoch inyectados; reloj lógico y fixtures |

Los structs de salida tienen setters internos. Recibir una copia no permite
modificar el dueño; el compilador comprueba esa restricción. El reloj no crea timers.
Las operaciones son síncronas y ordenadas por la composición; B2 debe entregar
callbacks de servicios al ejecutor de composición (main), sin llamadas concurrentes.
No se autoriza un segundo controlador sobre el mismo archivo. Un archivo por
composición aislada es responsabilidad de quien compone, igual que los fixtures.

`configure` valida 1–1440, timer/stopwatch y deep/shallow, y solo actúa en reposo.
Guardar es transaccional: un error restaura el estado anterior; finish conserva
el activo pausado en el tiempo intentado, sin anunciar éxito. Reintentar no duplica
el registro. El total se limita al target, y un tick tardío cierra en la frontera
real. Recovery de un registro segmentado en marcha conserva solo el checkpoint
confirmado, sin sumar el tiempo con el proceso cerrado. Pausa <60 s fusiona el
tramo; 60 s abre otro. Undo de cierre fuerza otro tramo aunque se reanude enseguida.

CalendarSyncFields admite exclusivamente las claves calendarEvent/Pending/Target/
Attempt/Conflict/Accepted/Deleted/Restore y plannedEvent. Son valores opacos de
Calendario; Sesiones no interpreta versiones ni eventos y rechaza tiempo ajeno.
El adaptador aplana esos campos al esquema anterior; no añade calendarSync al JSON.
Los próximos frentes pueden añadir features dentro de Sessions usando su transacción
interna; no tienen que cambiar SessionTime ni abrir un segundo dueño de registros.

## Persistencia compatible

CompatibleSessionStore usa el mismo StateStore (validación, backup ante lectura
ilegible y escritura atómica). La ruta es obligatoria e inyectada; no decide una
ruta personal. Conserva versión 1, settings ajenos, campos desconocidos, metadatos
de registros/tramos, calendarDeletions y preferencias. Normaliza defaults de los
registros antiguos sin borrar sus atributos no migrados. Un error de lectura se
propaga; no reemplaza silenciosamente el historial por un archivo vacío.

Solo el nuevo controlador escribe active/sessions en su archivo aislado. El camino
legacy continúa siendo el único dueño de la app habitual. No hay puente entre ambos
almacenes ni sincronización bidireccional. B3 hará el corte de composición y retirará
el dueño web, una vez verificados todos los consumidores.

## Composición y siguientes frentes exactos

SessionComposition admite almacenamiento/reloj, conecta SessionScreen a comandos y
lectura, y emite intenciones de sonido y estado shell después del acuse de guardado.
Expone audioControl y calendarMetadata como capacidades restringidas para conectar B2.
Sus salidas por defecto no tienen efectos externos. No reproduce audio, pide permiso,
crea status items ni presenta ventanas. SessionScreen se puede hospedar en un NSWindow
sin cambiar reglas; el harness usa una ventana borderless oculta.

1. Sesiones: completar modos/preparación/ciclo de vida, checkpoint periódico desde
   shell, gestos de edición avanzada, reducción de movimiento y equivalencia de
   toda la matriz premium-dial/stopwatch/custom. Extender features sin editar core.
2. Historial/Progreso: consumir SessionsReading, añadir edición/borrado/restauración
   en la feature history, agregados por día/tipo/objetivo y exportación. No almacenar
   otra copia autoritativa de registros.
3. Calendario: implementar dominio y adaptador EventKit; conectar reconciliación de
   CalendarSessionIntent y el puerto restringido de metadatos. Planes/visibles/rangos/
   conflictos siguen siendo propios de Calendario. El ledger no escribe tiempo.
4. Sonido: adaptar motores existentes a SessionSoundIntent y usar SessionAudioControl;
   biblioteca/cola/configuración Swift, WebKit exclusivamente en YouTubePlayback.
5. Shell: implementar navegación/apariencia/status/notch/avisos/menús, hospedar pantalla
   nativa y conservar un solo pulse inyectado. La navegación y Música dibujadas en la
   pantalla B1 son referencia de chrome, no implementaciones de esos frentes.

Antes de B3 no se añade una opción que lance el target experimental contra datos
personales. No se cambia el main.swift legacy ni se instala el harness.

## Límites precisos

El adaptador gráfico porta literalmente malla/materiales/display del dial a Swift
con OpenGL de macOS. No usa WebKit ni JavaScript. OpenGL está deprecado, pero existe
en macOS 14+; el compilador avisa. Una retirada futura de OpenGL exige portar este
adaptador a Metal; no se declara resuelta por esta prueba. Rasterización y controles
AppKit se revisan contra las referencias, no se promete identidad byte a byte.

Los gestos se envían como NSEvent a handlers locales, y los botones ejecutan su
acción AppKit. Esto verifica las rutas reales de presentación sin entrada global.
No acredita interacción humana en primer plano, VoiceOver, animación visible,
hápticos, audio audible, YouTube real ni EventKit. Ninguna de esas pruebas se activa
para compensar una limitación offscreen.
