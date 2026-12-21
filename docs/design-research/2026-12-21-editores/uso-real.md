# Uso real de campos: editor de evento/bloque y editor de tarea

Ventana: 2026-09-21 → 2026-12-21 (hoy). Investigación solo de lectura. Los números en bruto están en `usage.json`, en esta misma carpeta.

## 1. Fuentes, recuentos y método

| Fuente | Qué se contó | n |
|---|---|---|
| Google Calendar: principal + Universidad | Ocurrencias en la ventana (sin canceladas), sacadas de la caché local de Deep Work (`Calendar/google-calendar-cache.json`, son los mismos datos de la API de Google; el MCP confirma Universidad con 8 de 8) | 588 en total |
| · escritas automáticamente por Deep Work | eventID en `state.json` sessions[].calendarEvent o notas con «Minutos efectivos» | 139 (aparte) |
| · de otros (organizador ≠ yo) | reuniones recurrentes con invitados y Meet | 44 |
| · propias, quitando las auto de DW | | 405 |
| · propias, quitando además títulos Deep/Shallow work | **base para el editor de eventos** | 360 |
| Google Calendar: «Martina y Angel» (MCP) | eventos de la ventana, todos propios | 23 |
| Google Calendar: Familia (MCP) | 1 cumpleaños recurrente | 1 |
| Todoist (MCP) | 36 activas + 143 completadas en la ventana | 179 |
| Notion «Tareas · Cutmax + Budky» (SQL MCP) | páginas creadas en la ventana con Responsable = Ángel (590 en todo el tablero) | 116 |
| Notion personal «Tasks» | creadas en la ventana | 5 (casi sin uso) |
| Deep Work local | sesiones en la ventana (`state.json`), 69 bloques planificados (`calendarPlans`), `organizer-state.json` blockTasks | 124 sesiones |

No se leyeron los calendarios Todoist (espejo automático de Todoist), «Deep Work pruebas» (de pruebas), ETS, Festivos ni otros calendarios compartidos (calendarios de otros o de solo lectura).

## 2a. Editor de evento/bloque

Base: eventos propios, sin los de Deep Work. Columnas: P+U = principal + Universidad (n = 360), MyA = Martina y Angel (23), Fam = Familia (1). Combinado n = 384.

| Campo | P+U | MyA | Fam | Combinado | Notas |
|---|---|---|---|---|---|
| Título | 100 % | 100 % | 100 % | **100 %** | mediana de 16 caracteres |
| Fecha/inicio/fin | 100 % | 100 % | 100 % | **100 %** | duración mediana 60 min; las más frecuentes, 30, 60 y 45 |
| Todo el día | 3,1 % | 61 % | 100 % | **6,8 %** (26) | casi todo en MyA |
| Repetición | 0,3 % | 0 % | 100 % | **0,5 %** (2) | sí la tienen el 93 % de los eventos de otros (dailies) |
| Calendario ≠ el de por defecto | 2,2 % | 100 % | 100 % | **8,3 %** (32) | |
| Color (colorId ≠ el del calendario) | 4,2 % | 87 % | 0 % | **9,1 %** (35) | |
| Google Meet | 0 % | 0 % | 0 % | **0 %** | 93 % en eventos de otros (41/44) |
| Invitados (otras personas) | 0,6 % | 0 % | 0 % | **0,5 %** (2) | 95 % en eventos de otros |
| Descripción | 19,2 % | 43 % | 0 % | **20,6 %** (79) | las auto de DW: 100 % (plantilla) |
| Ubicación | 4,2 % | 4 % | 0 % | **4,2 %** (16) | 6 de 8 en Universidad |
| Recordatorio distinto del de por defecto | 8,3 % | 4 % | 0 % | **8,1 %** (31) | 2 de 8 en Universidad (1 día / 3 h antes) |
| Tarea enlazada | — | — | — | **~7 %** de los bloques de DW | blockTasks: 5 bloques con 9 enlaces; sessionTasks: 2. Sobre 69 bloques planificados |
| Marca «Deep work» | — | — | — | **11 %** de los propios no auto (45/405) | 123 etiquetas «deep» en calendarOverrides; 81 % de las 124 sesiones son deep |
| URL | 1,1 % | — | — | 1 % | |

Bloques de Deep Work (69 calendarPlans): outcome 5, expectation 0, prioridad 0. En las 124 sesiones: objetivo 77 %, resultado en texto 23 %, calidad 4 %, evento de calendario escrito 99 %, enlazadas a un evento planificado 44 %. Ninguno de esos eventos planificados lleva color, invitados ni Meet.

## 2b. Editor de tarea en línea

Columnas: Todoist (n = 179) y Notion CutMax+Budky, tareas mías (n = 116). Combinado n = 295.

| Campo | Todoist | Notion | Combinado | Notas |
|---|---|---|---|---|
| Título | 100 % | 100 % | **100 %** | mediana de 53 caracteres (Todoist) y 44 (Notion); en Inbox sin descripción, 31 |
| Fecha | 64,2 % | 0,9 % (Fecha límite) | **39,3 %** | activas de Todoist: 89 % |
| Hora | 32,4 % | 0 % | **19,7 %** | activas: 64 % (horas de entrega de la uni) |
| Prioridad ≠ por defecto | 49,7 % (≠p4) | 51,7 % (P1–P3); 54 % con alguna | **50,5 %** | Todoist: p4 50 %, p2 29 %, p1 11 %, p3 9 % |
| Proyecto/lista ≠ Inbox | 75,4 % | 97 % (Producto) | **84,1 %** | Proyecto (relación) en Notion: 29 % |
| Sección | 50,3 % | — | 50,3 % (solo Todoist) | |
| Etiquetas | 2,8 % | Tipo 90 %, Métrica 0 % | **2,8 %** estricto / 37 % si Tipo cuenta como etiqueta | Todoist ya no tiene etiquetas definidas («campus» se borró) |
| Descripción | 81,6 % | no medible por API | **81,6 %** (Todoist) | en Notion, la ficha en el cuerpo es obligatoria fuera de Backlog |
| Duración | 0 % | 0 % (Story points 82 % como estimación) | **0 %** | |
| Repetición | 0 % | 0 % | **0 %** | |
| Subtareas | 14 % son subtareas (25, de 2 padres) | 0 % | **8,5 %** | |
| Estado más allá de abierto/hecho | binario (80 % completadas) | 100 % fuera de Backlog: Hecho 61 %, Cancelado 35 %, En revisión 3 % | | «Cancelado» pesa mucho en Notion |
| Plazo (deadline) / recordatorios | 0 / 0 de 3 muestreadas | — | ~0 % | |

## 3. Datos muy usados que hoy no muestran los editores

- **Notion: Tipo (90 %), Story points (82 %), Área (60 %), Producto (97 %), Empezado/Terminado (70 %), PR (52 %), Ciclo (37 %), Proyecto (29 %), Cancelado como estado (35 %).** En las 590 tareas del tablero se repite el patrón: Tipo 95 %, SP 93 %, Producto 99 %, Responsable 92 %.
- **Sección de Todoist** (50 %; 72 % de las activas, sobre todo «📅 Fechas fijas del curso»).
- **Descripción de la tarea** (82 % en Todoist). Es larga y la suelen escribir agentes: contexto, enlaces, plazos reales.
- **Ubicación** en Universidad (6 de 8: aula o laboratorio) y **recordatorios personalizados** en entregas (1 día + 3 h antes). En el total pesan poco (4 % y 8 %), pero se concentran en exámenes y entregas.
- **Color** en el calendario compartido con Martina (87 %).
- **Invitados, Meet y repetición**: casi solo en eventos de otros (93–95 %). Para eventos propios, un editor de solo lectura o plegado bastaría.
- **postponedCount** (10 de 208 tareas en caché aplazadas) y la URL o origen de la tarea.

## 4. Tarea típica y evento típico

**Evento típico propio:** calendario principal, con hora, de 30 a 60 min (mediana 60), sin repetición, sin color, sin descripción, sin ubicación, sin invitados, sin Meet y con el recordatorio por defecto. Título corto, mediana de 16 caracteres (tipo «Comer», «Gym», «Estudiar»). Es la combinación más frecuente: 121 + 74 + 72 de 360 (74 %). En el 86 % de los casos (311/360) se editó por última vez el mismo día del evento, así que se planifica en el día.

**Tarea típica (Todoist):** «Universidad 4º» › sección, p2, fecha + hora, con descripción, ~53 caracteres (32 de 179; muchas las crea un bot o agente desde Moodle). La captura típica hecha a mano es otra: Inbox, p4, sin fecha, sin descripción, título de ~31 caracteres (28 casos). De las completadas con fecha, el 20 % vencía el mismo día en que se completó, el 10 % al día siguiente y el 55 % ya estaba vencida.

**Tarea típica (Notion):** Producto Budky, Tipo puesto, Story points puestos, sin prioridad (46 %), sin fecha (99 %), título de ~44 caracteres; acaba en Hecho o en Cancelado.

## 5. Advertencias

- Calendario principal: se leyó la caché local de Deep Work (`rawByCalendar`, sincronizada por syncToken; cobertura mensual: sep 182, oct 252, nov 147, dic 128 eventos) y no la API página a página. Los campos son los normalizados por la app; por ejemplo, el recordatorio se trata como distinto del de por defecto si `reminderMinutes` ≠ 30. Universidad se cotejó con el MCP y coincide (8 de 8).
- Martina y Angel: el MCP devolvió 23 eventos (el último, del 08/10) y ningún nextPageToken. Puede que no tenga más en la ventana.
- Muchos eventos y tareas los escriben agentes (Claude, el «bot Centro» o las marcas `[centro:…]`), no el usuario a mano. En las tareas activas de Todoist, 14 dicen «Creada por el bot Centro» y 5 vienen de examenes.txt. Eso infla la descripción, la hora y la prioridad p2.
- Todoist: las completadas solo cubren tareas no recurrentes (aviso de la API). La salida no trae duración, repetición ni plazo; se asume que valen 0 porque no aparecen en ninguna tarea. Los recordatorios solo se muestrearon (0 de 3). Las activas no traen fecha de creación, así que se incluyen todas.
- Notion: el cuerpo de la página (descripción) no se puede medir por SQL. «Mías» = Responsable contiene a Ángel.
- No existe ninguna carpeta `registro/`: el planFolder `~/Developer/t3-workspaces/organizador/omb` no está en disco. blockTasks solo guarda 5 bloques (es reciente).
- Eventos auto de Deep Work: 139 detectados por eventID o marca en las notas. Otros 45 eventos propios titulados «Deep work…» o «Shallow work» se contaron como marca Deep work, no como automáticos.
