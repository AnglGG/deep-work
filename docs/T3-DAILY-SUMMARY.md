# Resumen diario de T3 en Deep Work: propuesta

Al final del día, Deep Work podría mostrar un borrador con una sección por
proyecto: temas tratados, decisiones y pendientes encontrados en los chats,
con enlace a cada hilo y fragmento que los respalde. Cuando una conversación
no permita concluir que algo se terminó, se indicaría como tema tratado, no
como resultado terminado. Lo que no se pueda asignar se agruparía como «Sin
proyecto identificado». El usuario podría corregir y guardar el borrador.

Con el contexto facilitado para el 28/10, un ejemplo de temas sería:

- SIAC: Bote Tickets.
- Cluely: referencias y rediseño.
- Budgy y CutMax: consultas, sin repartirlas más sin fuentes.
- Sin proyecto identificado: facturación, captura de Mac, almacenamiento y
  Docker, y planificación del día.

Esto es solo un ejemplo con lo indicado en la conversación: no certifica qué
se terminó ni sustituye una lectura de los chats de ese día.

Un conector podría listar proyectos con `t3_project_list`, paginar hilos con
`t3_thread_list` y leer mensajes con `t3_thread_read`, guardando referencias,
estado de paginación y cobertura. Los listados pueden cambiar entre páginas;
los mensajes exponen `updatedAt`, no necesariamente fecha de creación. Antes
de automatizar hay que resolver cómo obtener una fecha de mensaje fiable,
detectar ediciones y cubrir hilos antiguos actualizados ese día. Una lectura
truncada, error o permiso ausente debe aparecer como cobertura incompleta. Los
mensajes heredados o de subagentes requieren deduplicación por identidad y
procedencia; no duplicar el mismo resultado en varios proyectos.

Los tiempos efectivos proceden de sesiones registradas por Deep Work, con sus
pausas y correcciones. Una marca de un mensaje solo acredita actividad del chat,
no duración de trabajo. Una sesión con varios proyectos no se divide por tiempo
sin una asignación explícita fiable. El registro diario debería guardar fuente,
identificador, fecha conocida, cobertura y correcciones; conservar los datos
originales y permitir rehacer el resumen sin duplicar entradas.

Falta definir dónde se guarda el borrador, horario y zona del cierre, alcance
de proyectos y tratamiento de fallos/offline antes de escoger el mecanismo de
ejecución. No hay programación instalada ni escritura automática en historial
o Calendar para este resumen.
