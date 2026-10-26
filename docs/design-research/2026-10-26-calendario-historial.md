# Investigación de diseño: Calendario (Día/Semana/popover) e Historial

> Informe preliminar de la investigación delegada. Sus estimaciones y propuestas no son decisiones aprobadas. Consultar las correcciones técnicas, el alcance y los límites de evidencia en [el plan consolidado](2026-10-26-plan-rediseno.md).

Fecha: 2026-10-26. Alcance: solo investigación; no se ha tocado código del producto ni se ha guardado nada en Mobbin.

Convención: **[Obs]** = observado en una captura de Mobbin (con enlace). **[Juicio]** = criterio propio, no observado. Mobbin NO devolvió Notion Calendar, Sunsama, Akiflow, Reclaim, Fantastical, Google Calendar ni Apple Calendar (la búsqueda por nombre devolvió 0 resultados o apps genéricas). Para esas apps lo que digo es conocimiento previo del modelo, marcado [Juicio], sin verificar en esta sesión; no se ha ejecutado Agent Reach. Queda como límite.

Búsquedas Mobbin ejecutadas: 16 (screens web/iOS, 3 de flows; no se usó search_sections por falta de secciones de marketing pertinentes).

## 1. Diagnóstico concreto

Base: capturas Día y modal "Detalle del bloque", PRODUCT.md y DESIGN.md (Calendario F4, Plan y registro, Creación por intervalo, Orientación por hora).

1. Escala: 64 px/h con ventana 560x660 deja ~8 h visibles; la rejilla compite con una cabecera alta y controles de planificación. En ventanas grandes el contenido se estira en ancho sin ganar densidad útil [Juicio, por capturas].
2. Jerarquía: Previsto y Realizado tienen el mismo peso visual que la rejilla; falta un único foco (el bloque/ahora). Hora, título y estado del bloque compiten dentro de cajas pequeñas [Juicio].
3. Edición modal: "Detalle del bloque" es un modal centrado que tapa la rejilla; el usuario pierde el contexto temporal mientras edita hora y duración. Es la decisión (b) del usuario: sustituir por popover anclado.
4. Densidad del editor: título, fecha/hora, duración, tipo, prioridad, resultado y borrar viven en un solo plano; la acción destructiva no está separada del flujo normal [Juicio].
5. Cabecera: navegación Día/Semana, fecha, Hoy y estado de sincronización ocupan varias filas en 560 px; en las referencias lo habitual es una sola fila [Obs, ver R3, R5].
6. Todo el día / ajenos / ocultos: se resuelven con atenuado, pero sin una franja propia; los eventos de día completo se mezclan con la rejilla [Juicio].
7. Historial: resumen + filas, sin ritmo semanal visible; el resumen no responde "¿cómo voy esta semana?" de un vistazo [Juicio].

## 2. Referencias priorizadas (≥12)

| # | App / pantalla | Enlace | Patrón concreto [Obs] | Por qué encaja (juicio) |
|---|---|---|---|---|
| R1 | Skiff Calendar, Saving event (flow) | https://mobbin.com/flows/aa9a1997-3620-41bc-b4e9-dc5895cc22bb | Panel de edición lateral estrecho: título, fecha, rango horario con flecha, Todo el día/Repetir, paleta de colores, Cancelar/Guardar. El bloque editado queda visible en la rejilla; estados Sí/No/Quizá como segmentado; evento rechazado tachado y punteado | Estructura del formulario compacto y segmentado, con la rejilla visible; el tachado/punteado inspira "No hecho" sin color |
| R2 | Clockwise, event panel con History | https://mobbin.com/screens/e7054460-8119-4b7c-a9d9-1988b42c30ca | Panel con pestañas Event/Find time/History, "Delete this event" al fondo a la izquierda en contorno, Guardar a la derecha; bloques traslúcidos tintados y una línea de ahora roja con punto | Separa la acción destructiva en el pie y la aleja del primario; bloques traslúcidos encajan con cristal suave |
| R3 | Front, Creating an event (flow) | https://mobbin.com/flows/15d5b8d3-7685-4275-b3a1-7cc1274ae027 | Cabecera de una fila (Hoy, flechas, mes, selector Semana); selector de hora como lista en pasos de 15 min con marca de selección; calendario desplegable bajo el campo de fecha | Lista de hora en pasos coincide con pasos de 5 min; cabecera en una fila |
| R4 | Amie, week with all-day row | https://mobbin.com/screens/0352d620-9a82-4c67-aaa0-4ac09eed18af | Franja "All day" fija bajo los días con chips; bloques con borde izquierdo de color y relleno suave; línea de ahora roja con marca de hora en el eje | Franja de día completo propia; línea de ahora anclada en el eje |
| R5 | Motion, week + panel de tareas | https://mobbin.com/screens/28001df3-b3ba-4ed4-854c-cea779f7ec2f | Eventos ajenos atenuados/rayados, menú contextual del bloque (Marcar completo, Deshacer programación, Eliminar), lista del día a la derecha | Menú contextual como alternativa a handles; no se adopta el panel lateral por ancho |
| R6 | ClickUp Planner, Día | https://mobbin.com/screens/98725157-dec0-46de-a5d8-3e929a80e05e | Vista Día vacía y aireada: eje de horas fino, bloques planos con título + rango, línea de ahora con chip de hora | Muestra que Día con pocas marcas funciona; apoya aligerar rejilla |
| R7 | Toggl Track, Day view Calendar/List/Timesheet | https://mobbin.com/screens/7471d106-27f9-4050-ae32-9d5486816a7d | Un selector segmentado Calendar/List/Timesheet, total de semana en cabecera, bloque con proyecto y duración | Total visible en cabecera y alternancia de vista como segmentado |
| R8 | Toggl Track (reporte/semana) | https://mobbin.com/screens/60bdbc4c-bf79-471b-aaa8-5432f246bce7 | Resumen con totales y barras por día | Base del resumen semanal de Historial |
| R9 | Square Workday, Recorded vs Scheduled | https://mobbin.com/screens/9eba6531-f7ba-44e9-b6c0-07ccf28d85c8 | Barras horizontales con leyenda "Recorded hours / Scheduled hours" por relleno pleno vs suave | Lógica de Previsto (suave) vs Realizado (pleno) sin color extra |
| R10 | Midday, time tracker | https://mobbin.com/screens/672a436d-0483-43ba-bd6e-40394e6ec8d9 | Tracker oscuro con totales y barras sobrias | Ejemplo de dashboard monocromo oscuro |
| R11 | Brick, Weekly Activity | https://mobbin.com/screens/cf442781-3a85-4de9-8c0b-2a169eec4767 | Cifra grande con delta, 7 barras monocromas con línea de media discontinua, filas por día "0h 0m · 0 sesiones" | Resumen de Historial sin puntos ni premios: una cifra, una gráfica, filas |
| R12 | TIDE, Focus Log | https://mobbin.com/screens/dfe864b5-f474-4b87-8e34-8ad576677191 | Filas con fecha, tipo y duración; enlace "ver más registros" | Filas de Historial compactas y calmadas |
| R13 | Headspace, Activity History | https://mobbin.com/screens/e779c6a0-bcdf-47e5-ad1b-77d69d21efa0 | Lista agrupada por día con línea de tiempo vertical y cabeceras de fecha | Agrupación por día con ritmo claro |
| R14 | Bloom, Session History | https://mobbin.com/screens/b2b4bbac-5fea-485d-9940-fdb41d02ce86 | Filas con icono de estado (check relleno/reproducción) y duración alineada a la derecha | Estado compacto de resultado en la fila |
| R15 | Jobber, Upcoming event (modal) | https://mobbin.com/flows/f2cfa024-1c79-4bbf-885f-fceeefa658de | Modal clásico con inicio/fin, Todo el día, Repetir y Guardar | Descartado como patrón principal: es justo el modal centrado que se abandona |
| R16 | Basecamp, Adding an event | https://mobbin.com/flows/7362cb9c-7ddf-42d4-8f6d-e81b5cc4f958 | Formulario inline con muchos campos y opciones de notificación | Descartado: demasiados campos |
| R17 | Trello Planner | https://mobbin.com/screens/35866f9f-2f8d-48c5-ab1c-08b9406e452c | Planificador por semana con carriles | Descartado: densidad de equipo, no encaja 560 px |
| R18 | Zoho CRM Day | https://mobbin.com/screens/1d83ff92-a192-4ae5-a9b5-76e73fda96e9 | Día con franja "All-Day" azul y banner de pendientes | Solo la franja; el banner se descarta |
| R19 | timespent / Jomo (iOS) | https://mobbin.com/screens/4bf89dbc-99ee-46de-ba7d-17ddfea5bd79 , https://mobbin.com/screens/1e81e6f2-25ef-4787-8471-1fc3448d9688 | Anillo de total y barras horarias coloreadas | Descartado: anillo/colores y lenguaje de gamificación |

Descartes con motivo: R15, R16, R17, R19 (arriba). Apps nombradas sin captura Mobbin: ver límite en la cabecera.

## 3. Propuestas por superficie

Coste/riesgo AppKit/WKWebView: todo es CSS/JS/DOM salvo indicación; el contenedor AppKit no cambia.

### P1. Popover anclado de edición (prioridad máxima)
- Patrón: panel flotante de ~320 px anclado al borde del bloque, flip izquierda/derecha y arriba/abajo según espacio; sin velo ni cierre de la rejilla. Pie con Borrar (contorno, a la izquierda) y Hecho a la derecha. [Obs R1, R2; juicio sobre posicionamiento]
- Contenido en orden: título; fecha + rango (hora inicio → fin, lista en pasos de 5 min, duración derivada); Profundo/Superficial segmentado; Prioridad como interruptor; Resultado Completado/Parcial/No hecho como segmentado con tercer estado "Por revisar" sin seleccionar; Borrar al pie.
- Impacto: alto. Coste: medio (cálculo de ancla con getBoundingClientRect, colisión con bordes, foco atrapado, Esc cierra, vuelta del foco al bloque). Riesgo: en 420x520 no cabe al lado; fallback a hoja anclada al borde inferior sobre la rejilla (sigue sin velo completo).
- Se mantiene: Intro abre popover, Supr confirma borrado, ⌘Z/Deshacer 8 s, solo "Solo este" en recurrencia, ajenos solo lectura con botón info y sin handles, resultados sin inventar tiempo, aria-live, campos nativos.

### P2. Cabecera de una fila
- Patrón: flecha, rango/fecha, Hoy, segmentado Día/Semana y estado de sync en un solo renglón; total previsto/realizado como texto secundario. [Obs R3, R7; juicio]
- Impacto: alto. Coste: bajo. Riesgo: truncado en 420 px; plegar el total.
- Se mantiene: ⌘1/⌘2/⌘3, Semana solo con ≥720 px, sync visible fuera de popovers.

### P3. Día: Previsto/Realizado por relleno, no por duplicar chrome
- Patrón: Previsto con relleno suave y borde fino; Realizado con relleno pleno monocromo; una línea de ahora única que cruza ambas columnas. [Obs R9 para lógica; R4 para línea de ahora]
- Impacto: alto. Coste: bajo-medio (CSS de relleno y z-index). Riesgo: contraste en oscuro; usar luminosidad, no color.
- Se mantiene: 64 px/h, pasos de 5 min, "Ahora · HH:mm", Hoy abre una hora antes, borrador discontinuo neutro, sin inventar tiempo.

### P4. Escala y tipografía para ventanas grandes
- Patrón: escala de densidad por breakpoints (px/h y tamaño de texto crecen con la altura útil; ancho máximo de columna Día y centrado), eje de horas en tipografía tabular fina. [Juicio; R6 como referencia de aire]
- Impacto: alto en ventanas grandes. Coste: medio (variables CSS + recalcular hit-testing de arrastre). Riesgo: romper constante 64 px/h usada por arrastre y tests; hacerla variable tokenizada.
- Se mantiene: 64 px/h como valor de referencia en la ventana normal.

### P5. Semana
- Patrón: columnas iguales, encabezado con día y número (hoy como círculo relleno neutro), franja de día completo fija, bloques con borde izquierdo y relleno suave. [Obs R4, R3]
- Impacto: medio. Coste: medio. Riesgo: texto ilegible en bloques de 15 min; mostrar solo título en una línea y detalle en el popover.
- Se mantiene: Semana solo cuando cabe (≥720 px).

### P6. Día completo
- Patrón: franja propia bajo la cabecera, plegable, con chips atenuados; recuento cuando hay más de dos. [Obs R4, R18]
- Impacto: medio. Coste: bajo. Riesgo: robar altura en 520 px; plegado por defecto en compacto.
- Se mantiene: ajenos de solo lectura.

### P7. Estados del bloque (prioridad, resultado, oculto, hecho)
- Patrón: prioridad como marca discreta (pequeño indicador monocromo); resultado como glifo en el borde (check relleno = Completado, medio relleno = Parcial, tachado/punteado = No hecho); oculto atenuado; ajenos con trama fina y candado. [Obs R1 para tachado/punteado, R5 para atenuado/trama, R14 para glifos de estado]
- Impacto: medio. Coste: bajo. Riesgo: confundir Parcial con Completado en pequeño; incluir texto accesible.
- Se mantiene: lima solo en avance/confirmación (celebración de 550 ms), sin puntos ni sonidos.

### P8. Historial
- Patrón: arriba una cifra grande de la semana con delta, siete barras monocromas con línea de media y selección de día; debajo filas agrupadas por día con duración alineada a la derecha y glifo de resultado. [Obs R11, R13, R14, R12]
- Impacto: medio. Coste: medio (SVG/CSS de barras, agrupación). Riesgo: densidad en 420 px; barras 7 columnas caben; filas truncan título.
- Se mantiene: resumen + filas; sin puntos ni recompensas; lima solo si hay avance verificado.

## 4. Anti-objetivos
- No adoptar color por categoría ni paletas multicolor (R1, R4, R5 usan color; aquí solo luminosidad y trama).
- No añadir panel lateral de tareas ni sidebar de calendarios (R5, R2): rompe 560/420 px.
- No gamificar: sin rachas, puntos, anillos ni mapas de calor competitivos (R19).
- No modal centrado ni formularios largos (R15, R16).
- No inventar tiempo efectivo en bloques sin sesión; no migrar nada de Calendario de macOS ni abrirlo.
- No cambiar las constantes y atajos (64 px/h, 5 min, ⌥↑/↓, ⇧⌥↑/↓) sin tokenizarlos.
- No imitar a una app concreta (PRODUCT.md: sin estética ajena ni nueva ronda de comps).

## 5. Límites
- Mobbin no cubrió las apps de calendario nombradas; el patrón de popover de Notion Calendar/Fantastical/Apple Calendar no está verificado aquí. El popover anclado se apoya en paneles laterales (R1, R2) y en juicio.
- Capturas de Mobbin son de apps web e iOS; ninguna es macOS nativa.
- No se ha medido rendimiento ni probado nada en la app.
