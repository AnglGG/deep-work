# La agenda de Deep Work en Mac

## Qué debe poder decidir Ángel de un vistazo

Al abrir la ventana, las tres preguntas más importantes son qué está haciendo, cuánto día le queda y qué tarea puede poner en ese tiempo. Al volver después de una interrupción necesita distinguir lo que planeó de lo que ya hizo. El borde conserva el plan, el relleno muestra el trabajo y el notch permite cambiar de tarea con el reloj en marcha.

La revisión sigue las [15 propuestas de Todoist](https://app.todoist.com/app/task/6j94CXgX6JFxhj3H). Los números permiten localizar cada decisión en la lista.

## Qué tomé de otras apps

- [Woday](https://www.woday.app/) sirvió de referencia para la lectura conjunta de las tareas de hoy y la agenda. En Deep Work conservé la columna de 320 puntos, una sola ventana y el reloj en el notch.
- La [búsqueda de Things](https://culturedcode.com/things/support/articles/2803584/) sirvió de referencia para llegar a un elemento desde el teclado. Aquí se puede salir de una búsqueda y recuperar el intervalo, la pestaña y la posición anterior.
- La [creación de eventos de Fantastical](https://flexibits.com/fantastical/help/adding-events-and-tasks) y las [duraciones de Todoist](https://www.todoist.com/help/todoist/features/set-a-task-duration-L1kYkZv8d) orientaron la previsualización. El margen del 25 % sigue siendo una regla propia de Deep Work.
- La [planificación por bloques de Sunsama](https://help.sunsama.com/docs/usage-guides/timeboxing/) sirvió para contrastar la estimación y el tiempo empleado. En Deep Work una sesión puede repartirse entre tareas sin contar pausas.
- Para la respuesta de los controles usé la [guía de Apple](https://developer.apple.com/documentation/xcode/improving-app-responsiveness). La prueba de arrastre exige que el hilo principal vuelva a estar disponible en menos de 100 ms al soltar. Una respuesta rápida de la interfaz todavía puede estar pendiente de confirmación por el servidor.

## Orientarse

**01 · Fecha y actividad.** La vista de tres días solo nombraba el primero. Ahora las flechas de navegación están sobre la agenda. El título indica los extremos del intervalo, también si cambia el mes o el año. Se ha reducido el peso de la cuadrícula y reforzado el borde del bloque activo.

**02 · Títulos largos.** Los controles disputaban la misma línea al nombre de la tarea. Las filas admiten hasta dos líneas y desplazan las acciones junto a los datos secundarios cuando falta espacio. Al pasar el puntero se conserva el salto de línea. La prueba compara dos nombres similares a 280 y 320 puntos, cambia el ancho y después actualiza el texto.

**05 · Una lista para hoy.** Ahora, Tareas del notch y Ritmo comparten el orden del día. La tarea activa conserva un sitio y los totales se calculan antes del límite de 12 filas por grupo del notch. Si se recupera una lista anterior, la fecha aparece en la columna. Los marcadores de tareas que todavía no se han cargado quedan fuera de las acciones del notch.

**06 · Semana.** La fecha límite de Todoist cubría el primer evento visible y le enviaba el clic. Tiene una fila independiente que se retira cuando queda vacía. Si coinciden varias fechas, el número adicional abre la lista del día. En columnas estrechas se usan iniciales o una hora junto al control para dejar el ancho del título libre. Pulsar el día amplía la columna sin perder la hora de lectura. Las entregas con hora siguen situadas en la cuadrícula. Si todas las posiciones de su etiqueta están ocupadas, queda una marca en el margen.

## Encontrar y reservar tiempo

**03 · Arrastre.** La guía de 30 minutos podía contradecir lo que ocurría al soltar. Una estimación de 20 minutos propone 25, una de 60 propone 75 y la ausencia de estimación propone 75. Se indica si va a empezar ahora, a añadirse a un bloque, a solaparse o si ya está asignada. Salir del arrastre elimina la propuesta.

**04 · Sobrecarga.** Ignorar un aviso ocultaba otras tareas en riesgo. Cada aviso se identifica por su tarea y muestra el tiempo que falta. «Ignorar esta» afecta solo a esa tarea durante el día. «Ver hueco» permite consultar la agenda sin escribir.

**07 · Búsqueda.** «Buscar o apuntar» hace visible ⌘K. Abrir un resultado localiza su identificador, desplaza la lista y enfoca la fila. Si un filtro la excluye aparece como excepción temporal. Esc devuelve la vista anterior. Si la entrega está fuera de la columna, se muestra su hora.

**09 · Relación entre tarea y calendario.** El foco de una fila marca todos sus bloques visibles, incluidos los compartidos. Dos títulos idénticos no se confunden. El realce es estático y no cambia la selección de eventos.

**11 · Repaso.** El mismo saldo de cinco horas puede significar un tramo de cinco horas o cinco de una. El repaso muestra el número de huecos y el mayor tramo disponible, permite visitar un hueco y omite secciones vacías. La capacidad sigue descontando la atención asignada en bloques compartidos.

**12 · Primer uso.** Una cuadrícula vacía ofrece configurar Google, reconectar o preparar un primer bloque según el estado de la cuenta. El borrador dura una hora y se puede cancelar antes de guardar.

**14 · Teclado.** Con una tarea enfocada, P abre «Planificar…» en el editor de bloques. La tarea ya está vinculada y la duración incorpora el margen. Se puede ajustar la fecha y la hora, confirmar con Intro desde los campos compatibles o con ⌘Intro desde el editor, o cancelar con Esc y volver a la fila.

## Trabajar, corregir y cerrar

**08 · Cambio de tarea.** Durante un bloque, Tareas del notch ofrece «Cambiar a esta tarea». Si el reloj está pausado, la acción indica que lo reanudará. Se conserva la sesión y el cambio no completa la tarea anterior.

**10 · Cierre.** Detener el reloj deja pendiente la revisión de las tareas. La ficha distingue la atención prevista del tiempo efectivo. El botón de completar nombra Todoist o Notion. «Parcial» y «No hecho» permiten registrar el resultado local.

**13 · Sincronización.** La tarea o el bloque muestran si el cambio está pendiente, guardado o rechazado. Tras un movimiento fallido se puede reintentar desde la ficha si el evento de origen sigue intacto y es editable. Un segundo clic no repite la operación. Las creaciones y las series recurrentes quedan fuera de ese reintento. El aviso de deshacer respeta la altura de la leyenda.

**15 · Accesibilidad.** El borde, el relleno, los huecos y los trazos distinguen el plan, el trabajo, las pausas y las distracciones. Las acciones de accesibilidad incluyen ampliar un día y mostrar una fecha límite. Se comprobaron nombres, acciones, áreas de pulsación, contraste y capturas claras, oscuras y en escala de grises.

## Rendimiento y alcance

La agenda reutiliza un índice por identificador y agrupa las referencias de origen cuando hay una lista de Gestor. Los contadores comparten un cálculo. Cada fila conserva las medidas de su título, duración y distintivo mientras su contenido lo permita. El arrastre reutiliza el cálculo mientras se mantengan la tarea, el bloque y la franja. El [registro de pruebas](../verification/RESULTS.md#agenda-de-mac--13-de-diciembre-de-2026) conserva los resultados y los fallos observados.

El contraste con otras apps es funcional y visual. El producto examinado es la app nativa de macOS. Las pruebas se ejecutaron con ventanas ocultas y servicios simulados. Falta evidencia de uso con personas, VoiceOver hablado, cuentas en vivo, consumo de batería durante una jornada y comparación de rendimiento en dispositivos equivalentes. No se desarrollaron clientes para otros sistemas.
