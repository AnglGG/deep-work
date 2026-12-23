# Editores de tarea y de bloque: decisiones (21/12/2026)

Qué acepta cada destino según su API: [destinos.md](destinos.md).

## Qué se ve, qué se pliega y qué sale

Un campo que casi no se usa pasa a «Más» o desaparece.

| Bloque | Decisión |
|---|---|
| Título, horario | Visible. El horario va en cifras grandes |
| Descripción | Visible |
| Deep work, color, calendario, tarea enlazada, todo el día | Chip visible (el color por defecto es el del calendario) |
| Aviso | **Entra** como chip |
| Ubicación, repetición, invitados, Meet | En «Más» |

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

**Pastillas, texto natural y «Más»** en los dos editores: el destino va en pastillas arriba; la fecha, la hora, la prioridad y el proyecto se escriben en
el título («vie 10:00 p2 #proyecto») y se ven interpretados debajo; lo raro va en «+ Más» (⌘.).

Se comparó con menús, selectores y «/» en el título. La elegida es más rápida y no necesita el ratón. A cambio hay que aprender la
sintaxis: la línea de debajo la enseña mientras se escribe, y los chips siguen ahí para quien prefiera el ratón.

Con «Reducir movimiento» queda solo un fundido de 120 ms, sin desenfoque del fondo ni animación de altura.
