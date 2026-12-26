# Deep Work ↔ T3

Una sola sesión de foco, que se maneja desde Deep Work, desde el panel dentro de T3 o pidiéndoselo a T3 en un hilo. Al
terminar, T3 abre un hilo de cierre que:

- resume lo hecho en T3 durante esa hora;
- reparte los minutos por proyecto;
- compara el plan con lo hecho;
- con el visto bueno de Ángel, marca en Notion los criterios cumplidos y el estado, y guarda el resumen en la sesión de
  Deep Work.

Una sesión que cruza la medianoche reparte sus minutos entre los días (y semanas) en que ocurrieron. La vista «Semana» y la skill `informe-semanal-foco` dan las horas por proyecto, el plan frente a lo hecho y el informe
semanal.

## Piezas

| Pieza | Qué hace |
| --- | --- |
| Canal de control de Deep Work (`docs/LOCAL-CONTROL.md`) | Operaciones `focus_*` y `sessions` en la app, en el hilo principal. Empezar pasa por el organizador (bloque de calendario y tarea) igual que en la app. |
| `deep-work-t3` (`dwt3/`) | Orden y servidor local sin dependencias (Python 3.9+). Su estado está en `~/Library/Application Support/Deep Work T3/` (0700): cierres, resultados y ajustes. |
| `panel/` | Panel provisional para el visor de T3. Solo usa los ids del HTML, `[hidden]`, `aria-pressed`, `data-status`/`data-phase` y los controles `[data-view]`, `[data-kind]` y `[data-minutes]` (buscados por su atributo, sin depender del marcado que los rodea), `[data-stat]` en la semana, `[data-state]` en los indicadores de conexión y las plantillas `<template>` (`tpl-closing`, `tpl-bar`, `tpl-line`) con sus `[data-slot]` y `[data-action]`: el rediseño cambia el marcado y el CSS, incluidas filas de cierre y barras, sin tocar la lógica. |
| Skills `deep-work-foco` e `informe-semanal-foco` | Empezar o terminar el foco desde un hilo, cerrar sesiones e informe semanal. |
| Notion personal: «Sesiones de foco» | Una fila por sesión cerrada (resumen, reparto, objetivo). |

## Uso

- En T3, el script **Deep Work** del proyecto lanza `deep-work-t3 serve` y abre `http://127.0.0.1:4766/` en el visor.
  Si ya estaba en marcha, reutiliza el existente.
- No hay que vincular nada: los hilos se abren con el comando `t3` que instala T3 Code (`~/.t3/bin/t3 thread start|send|show|list`),
  que usa las credenciales locales de este Mac. Con T3 cerrado, el cierre queda «fallido: T3 Code no estaba abierto».
- Desde cualquier hilo: «empieza una hora de foco en la práctica de Danza», o `deep-work-t3 start --minutes 60 --task ID`. Repite `--task ID` para añadir más tareas al mismo bloque. La primera queda en foco.
- Al terminar una sesión, desde donde sea (app, notch, panel o T3), Deep Work llama a `deep-work-t3 auto-close ID`
  (`T3CloseTrigger.swift`). Es un proceso breve (vigila el arranque del agente del cierre 90 s y termina), no
  un agente residente. Con el panel abierto, su vigilante hace lo mismo.
  - Según los ajustes, el cierre se abre en el proyecto Personal de T3: sesiones de 10 min o más, con T3 abierto y
    terminadas hace menos de 30 min.
  - Si no se puede abrir, queda pendiente o fallido con su motivo, y se puede abrir con «Cerrar en T3». Si falla el
    cierre automático, una notificación de macOS lo dice y explica cómo arreglarlo (sin abrir ninguna ventana).
  - Cada sesión se reclama antes de abrir el hilo. Cada turno lleva una referencia («Ref. del cierre») guardada antes
    de llamar a T3; un reintento busca el hilo que dejó un arranque interrumpido (mismo título, creado desde el primer
    intento) y mira sus mensajes antes de reenviar: termina el mismo hilo sin abrir otro ni enviar dos veces el turno.
    Si el panel o un «termina» desde T3 abrió el cierre antes, el disparador de Deep Work vigila ese mismo turno. Un cierre interrumpido más de 2 min aparece como fallido, con
    «Reintentar en T3». Si el agente del cierre se detiene en T3 (ejecución fallida, interrumpida o cancelada), también.
  - Cada turno y cada propuesta quedan ligados al final de sesión que revisaron (`turnFor`, `sessionEndedAt`) y la
    propuesta también a sus tramos (`segmentsKey`): si la sesión se reanuda o se mueve un tramo, no se reutilizan y
    `complete-close` responde `stale_close`.
  - Un cierre con cambios de Notion sin aplicar (`"pending": true`) se muestra como «Resumen guardado · Notion
    pendiente», ofrece «Revisar Notion pendiente» (reabre el mismo hilo y pide el visto bueno) y sigue en la lista
    principal hasta aplicarlos.
  - Mover un tramo de una sesión ya cerrada la devuelve a pendiente («Actualizar en T3», mismo hilo).
  - Si la sesión se reanuda después de su cierre, al volver a terminar el cierre pasa a pendiente («Actualizar en T3»)
    y se reabre en el mismo hilo para ampliarlo. Mientras tanto, el informe atribuye los minutos nuevos al proyecto
    de inicio o de la tarea (`cierre parcial`).
- El puente guarda la ruta de su lanzador en `~/Library/Application Support/Deep Work T3/launcher`, de donde la leen
  Deep Work y las skills.

Órdenes: `status`, `tasks`, `sync`, `projects`, `start`, `pause`, `resume`, `finish`, `closings`, `close-info`, `close`,
`auto-close`, `complete-close`, `skip-close`, `set-project`, `activity`, `week [--markdown]`, `settings`.

`sync` pide a la app abierta que vuelva a leer ya Notion y Todoist (útil tras crear una tarea) y devuelve el número de
tareas abiertas y el estado de cada origen; después `tasks` ya la incluye.

## Seguridad y límites

- El servidor solo escucha en 127.0.0.1.
  - Exige un `Host` local, rechaza `Origin` ajenos y pide un token por proceso (inyectado en la página) en cada llamada
    a `/api`.
  - Solo acepta JSON de hasta 32 KB y no registra peticiones.
  - Eso basta frente a otras webs abiertas en el navegador, pero no frente a procesos de la misma cuenta, igual que el
    canal de control.
- La actividad de T3 se lee en solo lectura de su base local (`statev2.sqlite`), que es interna y puede cambiar.
  - Las PRs salen de cada hilo (`pullRequests` del hilo v2, con su estado y fusión según la última copia de GitHub) y,
    si existe, de la tabla antigua `projection_thread_pull_requests`.
  - Si falla, `activity.available` es falso y la skill usa las herramientas de hilos de T3.
  - No se leen textos de mensajes.
- Los minutos son los de foco de Deep Work, sin pausas. El reparto por proyecto es una estimación que Ángel aprueba en
  cada cierre. Sin cierre, el informe atribuye la sesión al proyecto elegido al empezar o al de su tarea, y lo indica.
- El resumen de T3 se guarda en la nota de la sesión, pero no sale de Deep Work: el evento de calendario solo lleva la
  nota propia de Ángel (lo anterior a «— Resumen de T3 —», `CalendarController.calendarResult`).

## Pruebas

`python3 -m unittest discover -s integrations/t3/tests -t integrations/t3`. Forman parte del grupo `unit` de
`scripts/check.sh` y `verify.sh unit`. Las operaciones de la app se prueban en `native-swift/Composition/Desktop/tests/FocusControlChecks.swift`.
