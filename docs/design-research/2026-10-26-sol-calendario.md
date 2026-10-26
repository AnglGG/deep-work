# Calendario: investigación adicional con GPT Sol

26/10/2026 · Investigación, sin implementación ni validación AppKit. Dirección conservada: monocromo, cristal suave y dial intactos; evolución fuerte del calendario y editor junto al bloque. Este informe complementa el [plan](2026-10-26-plan-rediseno.md) y corrige la lectura del [informe anterior](2026-10-26-calendario-historial.md) donde procede. No sustituye la composición pendiente de acuerdo.

## Resultado

Recomiendo priorizar **el detalle compacto según su contenido**, después **la franja de eventos realmente `allDay`** y **el ancho máximo de Día**. Mantener 64 pt/h, Previsto/Realizado y Semana combinada. La diferencia plan/registro debe leerse por luminosidad y texto, conservando además Profundo/Superficial y los estados de permisos. No convertir una duración larga en todo el día ni transformar el detalle de un tramo en formulario de planificación.

La evidencia nueva refuerza la dirección existente: no hace falta otra familia visual ni una biblioteca. El anclaje al bloque procede de la decisión de Ángel; las referencias examinadas usan paneles laterales, no demuestran ese anclaje.

## Evidencia consultada y trazabilidad

Leídos el cliente Swift existente antes de ejecutarlo, los esquemas del catálogo MCP, DESIGN.md —dirección y secciones vigentes de Calendario—, ambos informes previos y los cinco archivos solicitados de Calendar/UI. Se contrastaron también CalendarEventControl, CalendarStickyHeader, selección/gestos, acciones del editor, CalendarModal, CalendarSegments y CalendarSchedule para comprobar consumidores y semántica.

Seis búsquedas MCP de solo lectura; HTTP 200 en las seis. Credencial existente utilizada de forma no interactiva, sin imprimir su valor ni escribir llavero, configuración o cuentas. No se usó ningún modelo Claude ni se delegó. El nombre histórico del almacén que consulta el cliente no implica ejecución de Claude. No se crearon colecciones externas.

Se descargaron **13 imágenes de URLs `image_url` devueltas realmente por Mobbin**, y se inspeccionaron todas con `view_image`. Son cinco referencias de producto, con varias muestras por referencia cuando aportan estados distintos. Respuestas, peticiones, originales descargados y hashes: [evidence-manifest.json](../../build/design-sol-calendar-research/evidence-manifest.json). No se dedujo su contenido de los títulos de búsqueda.

También se inspeccionaron las dos capturas originales de Ángel:

- Calendario: `/Users/angelgallegogueto/.t3/userdata/attachments/25351fa8-8adf-450c-8096-070592835724-33917fb3-0133-45ab-94de-f7910d56fa07.png`.
- Detalle: `/Users/angelgallegogueto/.t3/userdata/attachments/25351fa8-8adf-450c-8096-070592835724-41e19fd3-a661-4bec-92d4-c58ff20b1fc0.png`.

**Observado en originales:** Día se extiende mucho en horizontal; «Examen SEM · 00:00–23:59» ocupa gran parte de la columna Previsto. Esa imagen no permite conocer su bandera `allDay`. El detalle muestra «1 h 6 efectivos · Profundo», título y dos fechas, con un gran vacío antes de las acciones: corresponde a trabajo registrado. No muestra Prioridad, Resultado ni objetivo esperado.

## Cinco referencias útiles

Las observaciones siguientes describen capturas históricas de Mobbin, no el funcionamiento actual de esos servicios. Las aplicaciones y fechas de ejemplo no son datos de Deep Work.

### 1. Amie: franja y jerarquía de semana

[Semana vacía de tareas](https://mobbin.com/screens/25b4ec7a-da00-471b-a805-ac8b51efb70c) y [semana con tareas](https://mobbin.com/screens/a80e3082-0d91-406c-84c8-eb3ca3d0b6d5). Capturas `amie-1.webp`, `amie-2.webp`.

**Observado:** fila «All day» debajo de los días; en una muestra hay dos chips y en otra cuatro apilados. Los bloques horarios tienen rellenos suaves y acentos verticales. La línea actual es intensa solo en el día actual; las divisiones de la rejilla son mucho más suaves. Las tareas sin fecha viven en otro panel.

**Trasladar:** franja separada y rejilla de menor peso, sin importar su panel de tareas, chat o paleta. El crecimiento de la franja plantea un límite real de altura; proponer dos filas más «+N», con expansión explícita, antes de consumir el contexto horario. Esto es recomendación, no comportamiento verificado en Amie. El ID antiguo `0352d620-9a82-4c67-aaa0-4ac09eed18af` no apareció en esta búsqueda; la nueva evidencia se atribuye únicamente a los dos IDs anteriores.

### 2. Clockwise: contexto visible y acción destructiva separada

[Edición de evento](https://mobbin.com/screens/da881801-6b6e-493f-8757-41bea87d46b8), [variante de edición](https://mobbin.com/screens/ef68bdcd-4df4-4bdb-9eaf-999b7bf92f6f) y [History](https://mobbin.com/screens/e7054460-8119-4b7c-a9d9-1988b42c30ca). Capturas `clockwise-1.webp`, `clockwise-2.webp`, `clockwise-history-2.webp`.

**Observado:** panel izquierdo mantiene la semana visible; dos filas compactas de fecha/hora, separadores de grupos y acciones en pie. En History se ven «Delete this event» abajo a la izquierda y «Save» a la derecha. La rejilla sigue siendo legible detrás de esa edición. Las dos primeras muestras son muy parecidas; no representan dos patrones diferentes.

**Trasladar:** grupos cortos, error cerca del horario y separación de Eliminar respecto de Guardar. No trasladar pestañas History/Find time, participantes, disponibilidad o búsqueda automática. El resultado adicional `7861233d…` (`clockwise-history-1.webp`) es un modal de borrar un enlace de reserva: inspeccionado y descartado como referencia para el detalle del bloque.

### 3. Square: previsto y registrado con una leyenda inequívoca

[Workday](https://mobbin.com/screens/9eba6531-f7ba-44e9-b6c0-07ccf28d85c8). Captura `square-2.webp`; se recuperó y verificó el ID previo.

**Observado:** eje horario horizontal y filas por persona; leyenda explícita con «Recorded hours» más intenso que «Scheduled hours», y tramas distintas para descansos. La muestra presenta turnos programados y totales de 0 min; no prueba una comparación completa de turnos trabajados superpuestos.

**Trasladar:** diferencia de intensidad más nombres explícitos. No importar eje horizontal, nóminas, colores por persona o nuevos tipos de descanso. En Deep Work hay dos ejes semánticos independientes: **plan/registro** y **profundo/superficial**; un único relleno no puede explicar ambos sin perder información.

### 4. Skiff: formulario corto y estados distintos del evento

[Saving event](https://mobbin.com/flows/aa9a1997-3620-41bc-b4e9-dc5895cc22bb). Cuatro capturas `skiff-1.webp` a `skiff-4.webp`; ID previo confirmado. IDs de pantalla y posiciones en el manifiesto.

**Observado:** título, fecha y rango horario juntos en el panel izquierdo; Cancel/Save al pie en la primera imagen. Las siguientes muestran Yes/No/Maybe y Close. No muestra un formulario de registro de trabajo. En No el bloque aparece tachado y discontinuo; en Maybe presenta trama diagonal. «Syncing» aparece fuera del formulario, en la cabecera del calendario.

**Trasladar:** agrupación compacta y sincronización diferenciada del borrador. No adoptar tachado o trama como «No hecho» de forma automática: en Skiff significan respuesta de asistencia, y Deep Work ya usa discontinuo para otros estados. Tampoco importar un control all-day editable: la franja no autoriza ampliar el contrato de escritura.

### 5. Front: fechas de varios días sin perder las horas

[Selector de fecha](https://mobbin.com/screens/7b392d71-6a5b-4441-9c8d-58d649f48a33) y [intervalo de varios días](https://mobbin.com/screens/17404fdf-b729-4ad3-a517-57e55fe7cab8). Capturas `front-1.webp`, `front-2.webp`.

**Observado:** editor derecho, rango en dos columnas con fechas encima de las horas y casilla All day separada. En la segunda captura el intervalo Aug 7–Aug 18 conserva 10:00 AM/10:30 AM y All day desmarcado, aunque el bloque se presenta arriba del calendario. El desplegable de fecha sí está junto a su campo, no junto al bloque.

**Trasladar:** claridad entre fecha, hora y todo el día. Para Deep Work conservar los eventos largos con hora en su intervalo; la colocación superior de Front no es una razón para reclasificarlos ni copiar ese patrón. No importar mini calendario lateral ni formulario de reuniones.

## Propuesta concreta para Deep Work

**Día y Semana.** Mantener 64 pt/h y los intervalos reales. Día: contenedor centrado con máximo inicial de 1000 pt, incluyendo su gutter, y cabecera alineada con la rejilla; es una cifra del plan a validar mediante renders, no medida de Mobbin. Previsto/Realizado conservan mitades iguales y una única línea de Ahora. Semana continúa combinada a partir de 720 pt disponibles; no duplicar dos subcolumnas en cada día. A 420 y 560 pt se prioriza Día. A 420, fecha/navegación y selector pueden ocupar dos filas deliberadas; mensajes de conflicto conservan su espacio propio.

**Todo el día.** Obtener una colección de presentación de eventos confirmados `allDay == true`, con las reglas de visibilidad/cancelación pertinentes; no reutilizar `CalendarDates.valid` para ella, pues los excluye expresamente. Excluir esos mismos eventos de las entradas horarias para evitar duplicados. Franja bajo días, fuera de la escala de horas, sin columna Realizado artificial. Mostrar título, contexto de todo el día y continuidad entre fechas sin alterar el dato ni su final exclusivo. No convertir ≥23 h ni restar un segundo para fabricar fechas. En esta primera evolución, detalle informativo de all-day, sin planificación/inicio que el dominio no permite. Varios días, DST y múltiples calendarios requieren fixtures propios.

**Plan frente a registro.** Plan con superficie de poca intensidad; registro con más peso. Mantener tipo escrito en detalle y una señal secundaria estable para Profundo/Superficial —por ejemplo borde/acento frente a contorno—, con comprobación de contraste en ambos temas. La propuesta cambia la precedencia actual de `CalendarEventControl`, donde el plan profundo usa `foreground` y el registro `soft`; debe tratarse como cambio visual deliberado. Texto accesible conserva Previsto/Realizado, tipo y estado; luminosidad sola no basta en Semana. Resultado, vínculo, ajeno y oculto no se deducen del tono. No usar discontinuo simultáneamente para borrador, permiso y cumplimiento sin contexto textual.

**Editor contextual.** Una sola familia de editor, con filas visibles calculadas y altura derivada del contenido. Ancho objetivo 320–360 pt; ancla al rectángulo visible del bloque o selección, buscando derecha/izquierda y ajustando arriba/abajo dentro del área útil. Resaltar el bloque sin crear otra copia ni alterar el scroll al refrescar. Si no cabe a su lado en 420/560, la misma tarjeta se contiene en el área del calendario con contexto de fecha/intervalo y scroll interior; el fallback concreto sigue pendiente de acuerdo. No afirmar que siempre cabrá junto al bloque.

- **Tramo cerrado:** título, Inicio, Final, «tiempo efectivo · tipo», vínculo si existe y acciones. Sin Expectativa/Prioridad/Resultado. Renombrar afecta a la Sesión; ampliar el intervalo no inventa tiempo efectivo. Altura de contenido, sin reservar el hueco de esos campos.
- **Plan existente:** título y horario según permisos; clasificación, objetivo esperado, prioridad, resultado opcional y tiempo vinculado cuando corresponda. Guardar primario; Cancelar explícito; Eliminar separado; Empezar solo si el contrato lo permite.
- **Nuevo plan:** conservar el alcance actual de campos; no añadir automáticamente propiedades disponibles solo para un plan existente. Borrador y horario permanecen visibles; cancelar descarta únicamente ese borrador.
- **Registro manual:** título, Inicio/Final, Profundo/Superficial y minutos efectivos editables. Conservar la regla actual: sigue el intervalo hasta que el usuario edita los minutos. No confundirlo con editar un tramo procedente de Sesión.
- **Ajeno/invitados:** horario/título informativos, clasificación local según contrato y «Guardar plan» si procede. El mensaje solo lectura debe explicar qué datos son externos y cuáles siguen siendo locales.

Reutilizar CalendarStyle, CalendarButton, CalendarTextField, NSDatePicker y controles actuales. CalendarEditor conserva borrador/visibilidad; CalendarLayout posee colocación; Timeline y StickyHeader deben compartir geometría de cabecera/franja; CalendarEventControl conserva identidad, apertura y gestos. CalendarDomain mantiene fechas, permisos, versiones y comandos; Sesión mantiene registros. CalendarUI declara consumidores DesktopComposition y verification; una franja nueva es presentación interna, no motivo para cambiar APIs o conectar módulos adicionales. No crear un renderer ni tokens globales por esta investigación.

## Riesgos y aceptación posterior

1. **Geometría:** `header`, altura total, dibujo, selección, Hoy y gestos deben incorporar el desplazamiento de la franja mediante una geometría local coherente. Mantener 64 no evita ese cambio de origen. Probar 5/15 min, solapes, medianoche, varios días y scroll con cabecera fija.
2. **Foco:** el ciclo actual incluye controles ocultos y la apertura intenta enfocar título incluso deshabilitado. La nueva composición debe usar solo campos visibles/habilitados, preservar selección durante refresh y devolver foco al bloque por identidad; hoy `closeEditor` lo devuelve a la pantalla. Si desaparece el bloque, fallback a la rejilla. No robar foco al reubicar la tarjeta.
3. **Versiones y permisos:** planes revalidan el evento; tramos pasan `expectedVersion` a Sesión. Mantener ambos caminos, tramo abierto sin edición, recurrente «solo esta ocurrencia» y borrado de serie fuera de Deep Work. Error/conflicto conserva borrador y acciones de recuperación visibles, sin sobrescribir datos nuevos.
4. **Guardar/Cancelar:** Esc cancela, ⌘Intro guarda; un clic fuera no debe perder cambios silenciosamente. La política exacta de cierre exterior debe acordarse con el fallback. Las acciones actuales pueden guardar evento y después actualizar plan: no prometer que Cancelar revierte una escritura ya realizada si falla el segundo paso. Revisar ese fallo parcial y su reintento antes de presentar un guardado como atómico.
5. **Lectura y estados:** claro/oscuro; 420×520, 560×660, ancho intermedio y grande; títulos largos, varios all-day, vacío, permiso ausente, carga, sincronización, error y conflicto. Conservar rejilla/contexto durante refresh; no comunicar Guardado antes del éxito. Acciones y errores deben seguir accesibles con scroll interior y teclado.

Primer recorrido recomendado: **abrir tramo cerrado → editar título/horario → cancelar y comprobar datos intactos → guardar → comprobar tiempo efectivo y foco**. Después planes y registro manual; luego franja y Semana. La investigación no ejecutó esos recorridos, compilaciones, pruebas ni la puerta de entrega. No se abrió la app instalada, no hubo audio ni input global. Solo se escribieron este informe y `build/design-sol-calendar-research/`; no se modificó producto, configuración ni evidencia de otros agentes.
