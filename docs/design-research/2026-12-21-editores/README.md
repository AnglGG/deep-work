# Editores de tarea y de bloque: evidencia, destinos, prototipos y medida (21/12/2026)

Archivos:
- [uso-real.md](uso-real.md): uso de cada campo en los últimos 3 meses, calculado en solo lectura.
- [destinos.md](destinos.md): qué acepta cada destino según su API y qué falta en los adaptadores.
- [prototipo.html](prototipo.html): prototipo medible. `?v=TA|TB|EA|EB`, `&theme=light|dark`, `&bounce=none|soft|lively`, `&rm=1`.
- [guiones/](guiones/): guiones de grabación y de auditoría que se ejecutaron en el Helium de agentes.
- Grabaciones (fuera de Git, en `build/design-editores-20261221/`): `TA-tarea-pastillas-texto.mp4`, `TB-tarea-menu-selector.mp4`, `EA-evento-pastillas.mp4`, `EB-evento-menu-barra.mp4`, `rebote-1-ninguno.mp4`, `rebote-2-suave.mp4`, `rebote-3-vivo.mp4`, `EA-reducir-movimiento.mp4` y `tema-circulo.mp4`.

## 1. Qué se queda, qué se pliega y qué entra

Umbral: un campo por debajo del ~5 % pasa a «Más» o desaparece. Detalle y método en `uso-real.md`.

**Bloque** (384 eventos propios, sin los que escribe Deep Work):

| Campo | Uso | Decisión |
|---|---|---|
| Título, horario | 100 % | Visible. El horario va en cifras grandes |
| Descripción | 20,6 % | Visible |
| Deep work | 11 % | Chip visible |
| Color | 9,1 % | Chip visible (por defecto, el del calendario); casi todo el uso está en «Martina y Angel». Añadido tras las grabaciones, que no lo muestran |
| Calendario | 8,3 % | Chip visible |
| Aviso (recordatorio) | 8,1 % | **Entra**: hoy no se ve en el editor |
| Tarea enlazada | ~7 % de los bloques | Chip visible |
| Todo el día | 6,8 % | Chip visible |
| Ubicación | 4,2 % | En «Más» (6 de 8 casos son de Universidad) → **pregunta 4** |
| Repetición | 0,5 % | En «Más» |
| Invitados | 0,5 % | En «Más» |
| Meet | 0 % | En «Más» (en los eventos de otros sale un 93 %) |

**Tarea** (179 de Todoist y 116 de Notion):

| Campo | Uso | Decisión |
|---|---|---|
| Título | 100 % | Visible |
| Proyecto o lista | 84 % | Chip visible. **Entra**: hoy el editor en línea no lo tiene |
| Descripción | 82 % (Todoist) | Visible. **Entra** |
| Prioridad | 50,5 % | Chips P1–P3. **Entra** en el editor (hoy solo hay atajo) |
| Sección | 50 % (Todoist) | **Entra**, unida al proyecto: «Universidad 4º › Fechas fijas del curso» |
| Fecha | 39 % | En el texto del título (A) o con selector (B) |
| Hora | 20 % | Igual que la fecha |
| Notion: Tipo y Story points | 90 % y 82 % | **Entran**, solo con destino Notion |
| Subtareas | 8,5 % | En «Más» |
| Etiquetas | 2,8 % | En «Más» |
| Duración | 0 % | **Fuera** |
| Repetición | 0 % | **Fuera** |

## 2. Destinos

Tabla completa por API en `destinos.md`. Resumen de lo que hace el prototipo al cambiar de destino:
- Un campo que el nuevo destino no acepta y está vacío se oculta.
- Si tiene valor, aparece un aviso amarillo «Notion no guarda hora, ubicación. Se perderá al guardar aquí», con un enlace para volver al destino anterior. Nunca se pierde en silencio.
- Un campo con pérdida parcial lleva una nota (◐), por ejemplo «En Notion se guarda como "Fecha límite"».
- El borrador conserva todo, así que volver al destino anterior lo recupera.

### Ida y vuelta (crear, releer por API y comparar)

| Destino | Contenedor de prueba | Campos escritos | Releídos iguales | Resultado |
|---|---|---|---|---|
| Google Calendar | calendario «Deep Work pruebas» | título, inicio y fin (zona Madrid), descripción, ubicación, color 9, RRULE semanal ×2, Meet, 1 invitado ficticio sin aviso, aviso de 10 min | 10 de 10 | **Pasa**. Evento borrado después |
| Todoist | proyecto «Deep Work · pruebas (se puede borrar)» | título, fecha y hora, p2, descripción, etiqueta, duración 1 h | 5 de 6: la lectura no devuelve la duración | **Pasa** en lo que se usa. La duración tiene 0 % de uso y sale del editor. Tarea y proyecto borrados |
| Notion | base privada «Deep Work · pruebas de destino (se puede borrar)» en tu espacio personal, con el esquema del tablero | Tarea, Estado, Prioridad, Producto, Tipo, Story points, Fecha límite con hora, Deep Work id, cuerpo | 9 de 9 | **Pasa**. La base sigue ahí: borrarla pide tu confirmación |
| Deep Work (local) | — | — | — | **No se puede probar**: hoy no existen tareas ni bloques locales (`TaskOrigin` solo tiene todoist, notion y reminders) |

Límite: estas idas y vueltas usan los conectores de las API, no los adaptadores Swift de la app. Prueban que la tabla de campos es correcta, no que Deep Work ya los escriba. `destinos.md` lista lo que falta en cada adaptador: Notion no puede crear en el tablero real porque le falta la propiedad «Deep Work id», Todoist no manda prioridad ni descripción al crear y Google no escribe la ubicación.

## 3. Variantes y medida

- **A · pastillas + texto natural + «Más»**: destino en pastillas arriba. Fecha, hora, prioridad y proyecto se escriben en el título, como en Todoist («vie 10:00 p2 #uni4fechas»), y se ven interpretados debajo. Lo raro va en «+ Más» (⌘.).
- **B · menú + selectores + «/»**: destino en un menú. Fecha y hora con selectores, prioridad y proyecto en menús, y lo raro se añade escribiendo «/» en el título.

Escenarios sacados de `uso-real.md`:
- **T1** tarea escrita a mano: Inbox, p4, sin fecha.
- **T2** tarea típica de Todoist: Universidad 4º › Fechas fijas, P2, vie 10:00, descripción.
- **E1** bloque típico desde el teclado: «Estudiar Redes», mañana 17–18, calendario principal.
- **E2** el mismo bloque, dibujado en la rejilla.

Las pulsaciones no cuentan el texto del título ni de la descripción, que es igual en todas. Un atajo con ⌘ cuenta como una. Los segundos son una estimación KLM (K 0,28 s, M 1,35 s por decisión, clic con apuntar 1,2 s, mano al ratón 0,4 s), no un cronómetro con una persona.

| Escenario | Actual (leído del código) | A | B |
|---|---|---|---|
| T1 | 2 teclas · 1,9 s | 2 · 1,9 s | 2 · 1,9 s |
| T2 | 17 teclas + 1 clic · faltan proyecto, sección y descripción (**no se puede**) | **28 teclas · 11,9 s**, completa | 24 teclas · 13,5 s. **Error observado**: el menú de prioridad por teclado eligió P1 en vez de P2 |
| E1 | 20 teclas · 9,7 s | **15 teclas · 5,6 s** | 22 teclas · 10,2 s. Hacen falta dos Tab de más para pasar el botón de reloj de cada campo de hora |
| E2 | arrastre + ⌘↵ | arrastre + ⌘↵ | arrastre + ⌘↵ |

Comprobado en vivo en el Helium de agentes, con lo guardado releído del prototipo:
- TA–T2 guardó título limpio, 2026-12-25, 10:00, P2, «Universidad 4º › Fechas fijas del curso» y la descripción.
- TB–T2 necesitó corregir la prioridad.
- EA–E1 guardó 22/12 17:00–18:00 en Principal.

**Recomendación: A en los dos editores.**
- E1 baja de 20 a 15 pulsaciones (−25 %) y de ~9,7 s a ~5,6 s.
- T2 pasa de «no se puede» a completa sin tocar el ratón.
- T1 y E2 no pueden bajar de 2 acciones; A las iguala.
- B fue peor que el actual en E1 (22 frente a 20) y tuvo el único error de la sesión.
- A, en cambio, necesita aprender la sintaxis. La línea «→ viernes 25/12 · 10:00 · P2 · Universidad 4º › …» la enseña mientras se escribe, y los chips siguen ahí para quien prefiera el ratón.

### Accesibilidad del prototipo (no del producto)

`guiones/` contiene la auditoría ejecutada en claro y oscuro, con el aviso de pérdida y «Más» abiertos.

| Variante | Contraste | Teclado | Esc cierra |
|---|---|---|---|
| TA | 17 textos, 0 fallos | 9 controles, todos con nombre; destinos como grupo de radio con flechas (1 parada Tab) | sí |
| TB | 8 textos, 0 fallos | 7 de 7 alcanzables | sí |
| EA | 16 textos, 0 fallos | 10 controles, todos con nombre | sí |
| EB | 9 textos, 0 fallos | 10 de 10 alcanzables | sí |

El placeholder falló la primera pasada (3,29:1 en claro y 4,30:1 en oscuro): `faint` pasó a `#6F6A63` / `#A9A59E`.

Con «Reducir movimiento» queda solo un fundido de 120 ms, sin desenfoque del fondo ni animación de altura (`EA-reducir-movimiento.mp4`; comprobado `filter: none`).

**No se ejecutó la sonda del repo** (`OrganizerAuditChecks.swift`). Es Swift/AppKit y necesita macOS; el HP es Linux sin Swift.

## 4. Pendiente de Ángel

Ver las preguntas al final del mensaje de entrega. La implementación en Swift no empieza hasta que se resuelvan el bloqueo de compilación y la elección.
