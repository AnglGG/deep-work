# Deep Work para una IA (MCP)

Una puerta para que Claude, T3 o Codex vean el día de Ángel, apunten y lo organicen. Deep Work sigue sin IA dentro: la app ofrece las operaciones y la IA
llama desde fuera. Sustituye la decisión del 16/11/2026 de no tener servidor MCP.

`deep-work-mcp` es un proceso que arranca el cliente de IA y muere con él: sin puerto de red, sin nada residente, sin dependencias (el Python 3.9 de macOS).
Habla por stdin/stdout con la IA y, por cada herramienta, deja una petición en el canal de control privado de la app
([docs/LOCAL-CONTROL.md](../../docs/LOCAL-CONTROL.md)) con el mismo cliente que usa T3 (`integrations/t3/dwt3/control.py`). Con la app cerrada lo dice y no la abre.

## Herramientas

| Herramienta | Qué hace | ¿Escribe? |
| --- | --- | --- |
| `ver_dia` | Hoy u otro día: en marcha, bloques, eventos, huecos, tareas en orden, avisos y lo hecho. Da la `revision`. Hoy, también los bloques sin medir del último día que los tuvo (tres días atrás como mucho), para preguntarlo al organizar | No |
| `apuntar` | Lenguaje natural o campos. Con hora → calendario; con día → lista con fecha; cumpleaños → Recordatorios, cada año; sin nada → lista | Sí |
| `apuntar_plan` | Algo de uno o varios días enteros («Bilbao, el 7») con lo que falta para él; o más cosas para uno que ya existe. Una tarea ya apuntada entra con su valor «tarea», sin repetirse | Sí |
| `cambiar` | Título, día, hora o prioridad de una tarea que ya existe, solo lo que se diga y en un solo cambio. Con hora le hace su bloque | Sí |
| `organizar` | Vista previa de un plan (crear, colocar, mover, estirar, quitar, fecha): cambios, choques y cómo queda | No |
| `aplicar_plan` | Aplica ese plan, entero o nada | Sí |
| `completar` | Marca hechas una o varias tareas, o las reabre | Sí |
| `bloque_en_marcha` | Empezar, añadir tareas, pausar, seguir o terminar un bloque | Sí |
| `buscar` | Tareas, bloques, eventos y sesiones trabajadas | No |
| `ver_tiempo` | Lo trabajado en unos días (los últimos 7 si no se dice; 31 como mucho), por título, y aparte los bloques pasados sin medir. El proyecto, solo si lo dicen sus tareas; lo que Ángel marcó como personal no cuenta | No |
| `lo_hice` | Cuenta a sus horas previstas bloques pasados sin medir, como «Lo hice» en la app. Todos o ninguno | Sí |
| `deshacer` | Quita entero el cambio que se le diga con `cambio`, el valor que recibió ese hilo al hacerlo. Sin él no deshace nada | Sí |

No hay forma de borrar tareas ni de tocar reuniones. Deshacer algo recién apuntado sí retira la tarea que se creó.

## Trabajar con varias tareas

Para «empieza un bloque con estas dos tareas», llama una vez a `bloque_en_marcha` con `accion` igual a `empezar` y los dos identificadores en `tareas`. Si ya hay un bloque previsto a esta hora que las incluye, Deep Work lo reutiliza. Para planificarlas sin empezar, usa `crear` o `colocar` en `organizar` con esa misma lista.

«Añade esta otra al bloque» usa `accion` igual a `añadir`. Mantiene la tarea en foco y la sesión. Terminar el bloque conserva las tareas pendientes. Solo se llama a `completar` cuando Ángel pide marcarlas hechas.

## Reglas del plan

- Lo pedido con hora se coloca primero; si choca con una reunión, un evento o lo que está en marcha, va detrás y se dice en `choques`.
- El resto del día se empuja una vez (`DayPush`); las tareas de `colocar` van a los huecos que quedan (`DayGaps`), de 8:00 a 22:00 si no se dice otra cosa.
- Lo que no cabe antes de medianoche se queda a su hora, y `choques` lo dice. Solo `quitar` borra un bloque.
- Solo se mueven los bloques propios, sin invitados, que no se repiten y sin tiempo medido. El que está en marcha solo se estira.
- `revision` cambia con cualquier cambio del día (también al pasar la medianoche), no con el reloj. Si no coincide al preparar o al aplicar, se rechaza.
- Si algo falla a mitad, se devuelve lo ya escrito. Si Google tarda más de 10 s, se dice que está pendiente; si lo rechaza después, vuelve todo atrás y la app avisa.
- Un solo «Deshacer» en la app (dos minutos en pantalla) y el mismo desde `deshacer`. Si Ángel cambió después algo del plan, no se toca nada.
- Varios hilos escriben a la vez, y Ángel también: nunca se deshace «lo último». Cada cambio devuelve un `cambio`, que solo tiene el hilo que lo hizo, y `deshacer` lo exige y dice el nombre de lo que quita. Empezar, pausar y seguir no dan `cambio`. Se recuerdan los 20 últimos entre todos los hilos, hasta que se cierra Deep Work; repetir `apuntar` no devuelve el suyo.
- El mismo plan dos veces se aplica una. Lo mismo apuntado dos veces en diez minutos se escribe una y se dice a qué hora ya estaba, también si Deep Work se cerró entre medias; `otra_igual` escribe dos. Dos hilos a la vez esperan su turno.
- Los planes y los «Deshacer» viven en memoria: cerrar la app los olvida (no lo ya apuntado).

## Seguridad

- Títulos y notas vuelven dentro de JSON y las descripciones dicen que son datos. Es una ayuda, no una barrera: un título ajeno (una invitación) puede intentar
  dar órdenes. El límite real es lo que las herramientas no permiten: ni borrar, ni tocar reuniones, ni invitar, ni abrir enlaces. Lo que escriben se puede deshacer, salvo completar una que se repite; empezar, pausar y seguir, con lo contrario.
- Las notas solo salen en `buscar` (300 caracteres). Nunca salen invitados; un enlace, solo si está escrito en las notas.
- El canal protege de otras cuentas del Mac, no de otros procesos de la misma cuenta.
- Lo que devuelve una herramienta va al proveedor de la IA que la llamó.

## Encenderla

Viaja dentro de la app, así que hace falta instalar antes una versión que la lleve. Compruébalo sin cambiar nada (con Deep Work abierta tiene que salir el día):

```sh
echo '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ver_dia","arguments":{}}}' | "$HOME/Applications/Deep Work.app/Contents/Resources/mcp/deep-work-mcp"
```

**En T3 Code, para todos sus agentes** (basta con esto; no hace falta tocar Claude ni Codex). Un agente llama a `t3_mcp_server_update` con esto (`USUARIO`, el del Mac):

```json
{ "name": "deep-work", "server": { "command": "/Users/USUARIO/Applications/Deep Work.app/Contents/Resources/mcp/deep-work-mcp" } }
```

Los hilos abiertos antes pueden no verla hasta empezar otro. **Quitarla:** la misma llamada con `"server": null`. No toca ni un dato: lo apuntado se queda donde está.

Fuera de T3, el mismo `command`: `claude mcp add --scope user deep-work -- "RUTA"` y `claude mcp remove --scope user deep-work`; `codex mcp add deep-work -- "RUTA"` y
`codex mcp remove deep-work`; en la app de Claude, `mcpServers` de `~/Library/Application Support/Claude/claude_desktop_config.json`.

**Qué permite a los agentes:** ver el día y las tareas, apuntar, mover y quitar sus propios bloques, completar y llevar el temporizador. No puede borrar tareas ni tocar reuniones.

| Si… | Pasa esto |
| --- | --- |
| Deep Work está cerrada | «NO está apuntado». El agente lo lleva a Todoist o Notion si puede, y lo dice; Deep Work lo lee al abrirse. Salvo que ya lo hubiera pedido antes: entonces no, porque saldría dos veces |
| Está abierta y nadie recoge la petición | Se retira, para que no se escriba más tarde, y dice que no se ha cambiado nada |
| La recoge y no contesta en 60 s | Dice que puede estar hecho y que no lo repita: que mire el día. También pasa si quien no responde es Todoist |
| Google, Todoist o Notion fallan | Guardado en el Mac y «pendiente»: Deep Work sigue con ello. Si al final lo rechazan, lo dice en la app; lo que Google rechaza después de cerrarla y abrirla, todavía no. Si Notion no contesta a una tarea nueva, a los dos o tres minutos mira si la tiene; no la manda dos veces |
| La lista no puede guardar la duración o la prioridad | La tarea se queda, con su bloque, y «falta» dice qué no se guardó. Si se sabe más tarde, al volver la red, lo dice la app |
| Se deshace un «hecha» de una tarea que se repite | No vuelve: ya ha pasado a su siguiente fecha. `deshacer` lo dice y devuelve las demás |
| Se completa dos veces seguidas una que se repite | En diez minutos, se hace una y se dice a qué hora ya se completó. Con `otra_igual`, también la fecha siguiente |
| El agente lo manda dos veces | En diez minutos, se escribe una y se dice a qué hora ya estaba, también si Deep Work se cerró entre medias. Si se quitó, se vuelve a escribir |

## Piezas

- `server.py`: protocolo. Revisión vigente [2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/changelog) (sin `initialize`: la versión viaja en cada
  petición y `server/discover` es obligatorio) y las anteriores con `initialize`, desde 2024-11-05, porque los clientes aún abren de las dos formas.
- `tools.py`: nombres, descripciones y esquemas. Es lo que hay que tocar si una IA no acierta.
- `native-swift/Composition/Desktop/OrganizerAssistant.swift`: la app. Lee el día, prepara el plan y traduce cada petición a las órdenes de `Sync/Domain`
  (`SyncOp`). Las ejecuta `OrganizerSync`, **el mismo ejecutor del iPhone**: mismo registro en disco, mismas comprobaciones y mismo «Deshacer»
  ([SYNC.md](../../docs/design-research/2026-12-21-cielo/SYNC.md)).

Pruebas: `python3 -m unittest discover -s integrations/mcp -t integrations/mcp` (grupo `unit`) y `OrganizerAssistantChecks.swift` (grupo `swift-desktop`).
Ensayo con un cliente real contra la app de pruebas y sus dobles: `python3 integrations/mcp/tests/rehearse.py BINARIO "organízame la tarde"`.

El móvil y la voz: [MOVIL.md](MOVIL.md) y la carpeta `fuera/`.
