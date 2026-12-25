# Editores de tarea y de bloque: decisiones (21/12/2026)

Qué acepta cada destino según su API: [destinos.md](destinos.md).

## Qué se ve, qué se pliega y qué sale

Un campo que casi no se usa pasa a «Más» o desaparece.

| Bloque | Decisión |
|---|---|
| Título, horario y duración | Visible en una línea discreta (menú de duración a la derecha; campos exactos al pulsar la hora) |
| Tareas del bloque | Lista limpia con logo y «×» al pasar el puntero; «＋ Añadir tarea» abre un popover buscable |
| Repetición, aviso, calendario no habitual, sin Deep work, Meet, descripción, destino no Google | Solo se ven cuando tienen valor (o se salen de lo habitual); lo demás vive en «Más opciones ⌄» (`⌘E`) |
| Ubicación, invitados | Conservados del evento, no se editan aquí |

| Tarea | Decisión |
|---|---|
| Título | Visible |
| Proyecto o lista, con su sección | **Entra** como chip |
| Descripción | **Entra**, visible |
| Prioridad | **Entra**: chips P1–P3 |
| Fecha y hora | En el texto del título |
| Subtareas, etiquetas | En «Más» |
| Duración, repetición | **Fuera** |

## Al cambiar de destino

- Un campo vacío que el nuevo destino no acepta se oculta.
- Si tiene valor, un aviso dice qué se perderá al guardar ahí, con un enlace para volver al destino anterior. Nunca se pierde en silencio.
- Los campos que un tablero de Notion pide aparecen al elegirlo ([regla 4](destinos.md#3-regla-al-cambiar-de-destino)).
- Un campo que se guarda a medias lleva una nota (◐), por ejemplo «En Notion se guarda como "Fecha límite"».
- El borrador conserva todo: volver al destino anterior lo recupera.

## La variante elegida

En el editor de tareas, pastillas, texto natural y «Más» (⌘.). En el **editor de bloques** (simplificado el 25/12/2026), la regla es enseñar solo lo que el bloque tiene, sin cajas ni filas de chips: el único botón relleno es Guardar, y las opciones secundarias viven en el menú «Más opciones ⌄» (`⌘E`). El horario se sigue entendiendo en el título («mañana 17-18») mientras se escribe.

Con «Reducir movimiento» queda solo un fundido de 120 ms, sin desenfoque del fondo ni animación de altura.
