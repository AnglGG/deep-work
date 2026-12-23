# Deep Work para una IA (MCP)

Una puerta para que Claude, T3 o Codex vean el día de Ángel, apunten y lo organicen. Deep Work sigue sin IA dentro: la app ofrece las operaciones y la IA
llama desde fuera. Sustituye la decisión del 16/11/2026 de no tener servidor MCP.

`deep-work-mcp` es un proceso que arranca el cliente de IA y muere con él: sin puerto de red, sin nada residente, sin dependencias (el Python 3.9 de macOS).
Habla por stdin/stdout con la IA y, por cada herramienta, deja una petición en el canal de control privado de la app
([docs/LOCAL-CONTROL.md](../../docs/LOCAL-CONTROL.md)) con el mismo cliente que usa T3 (`integrations/t3/dwt3/control.py`). Con la app cerrada lo dice y no la abre.

## Herramientas

| Herramienta | Qué hace | ¿Escribe? |
| --- | --- | --- |
| `ver_dia` | Hoy u otro día: en marcha, bloques, eventos, huecos, tareas en orden, avisos y lo hecho. Da la `revision` | No |
| `apuntar` | Lenguaje natural o campos. Con hora → calendario; con día → lista con fecha; cumpleaños → Recordatorios, cada año; sin nada → lista | Sí |
| `organizar` | Vista previa de un plan (crear, colocar, mover, estirar, quitar, fecha): cambios, choques y cómo queda | No |
| `aplicar_plan` | Aplica ese plan, entero o nada | Sí |
| `completar` | Marca hechas una o varias tareas, o las reabre | Sí |
| `bloque_en_marcha` | Empezar, pausar, seguir, terminar | Sí |
| `buscar` | Tareas, bloques, eventos y sesiones trabajadas | No |
| `deshacer` | Quita entero el último cambio hecho desde aquí; otra vez, el anterior | Sí |

No hay forma de borrar tareas ni de tocar reuniones. Deshacer algo recién apuntado sí retira la tarea que se creó.

## Reglas del plan

- Lo pedido con hora se coloca primero; si choca con una reunión, un evento o lo que está en marcha, va detrás y se dice en `choques`.
- El resto del día se empuja una vez (`DayPush`); las tareas de `colocar` van a los huecos que quedan (`DayGaps`), de 8:00 a 22:00 si no se dice otra cosa.
- Lo que no cabe antes de medianoche vuelve a la lista de ese día.
- Solo se mueven los bloques propios, sin invitados, que no se repiten y sin tiempo medido. El que está en marcha solo se estira.
- `revision` cambia con cualquier cambio del día (también al pasar la medianoche), no con el reloj. Si no coincide al preparar o al aplicar, se rechaza.
- Si algo falla a mitad, se devuelve lo ya escrito. Si Google tarda más de 10 s, se dice que está pendiente; si lo rechaza después, vuelve todo atrás y la app avisa.
- Un solo «Deshacer» en la app (dos minutos en pantalla) y el mismo desde `deshacer`. Si Ángel cambió después algo del plan, no se toca nada.
- El mismo plan dos veces se aplica una. Lo mismo apuntado dos veces en diez minutos se escribe una y se dice a qué hora ya estaba, también si Deep Work se cerró entre medias; `otra_igual` escribe dos. Dos hilos a la vez esperan su turno.
- Los planes y los «Deshacer» viven en memoria: cerrar la app los olvida (no lo ya apuntado).

## Seguridad

- Títulos y notas vuelven dentro de JSON y las descripciones dicen que son datos. Es una ayuda, no una barrera: un título ajeno (una invitación) puede intentar
  dar órdenes. El límite real es lo que las herramientas no permiten: ni borrar, ni tocar reuniones, ni invitar, ni abrir enlaces, y todo se deshace.
- Las notas solo salen en `buscar` (300 caracteres). Nunca salen invitados ni enlaces.
- El canal protege de otras cuentas del Mac, no de otros procesos de la misma cuenta.
- Lo que devuelve una herramienta va al proveedor de la IA que la llamó.

## Registrarlo (pendiente de que Ángel lo pida)

Hace falta la app instalada con esta versión. Con el repo en `~/Developer/deep-work` y esto en `main`:

```sh
# Claude Code, en todos los proyectos
claude mcp add --scope user deep-work -- "$HOME/Developer/deep-work/integrations/mcp/deep-work-mcp"
# Codex
codex mcp add deep-work -- "$HOME/Developer/deep-work/integrations/mcp/deep-work-mcp"
```

T3 Code (todos sus agentes): pedirle a un agente que llame a `t3_mcp_server_update` con
`{"name": "deep-work", "server": {"command": "/Users/angelgallegogueto/Developer/deep-work/integrations/mcp/deep-work-mcp"}}`. Con esto no hace falta registrarlo aparte en Claude y
Codex para los hilos de T3.

App de Claude del Mac, en `~/Library/Application Support/Claude/claude_desktop_config.json`:

```json
{ "mcpServers": { "deep-work": { "command": "/Users/angelgallegogueto/Developer/deep-work/integrations/mcp/deep-work-mcp" } } }
```

Quitarlo: `claude mcp remove --scope user deep-work`, `codex mcp remove deep-work`, `t3_mcp_server_update` con `"server": null`, o borrar esa clave.

## Piezas

- `server.py`: protocolo. Revisión vigente [2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/changelog) (sin `initialize`: la versión viaja en cada
  petición y `server/discover` es obligatorio) y las anteriores con `initialize`, desde 2024-11-05, porque los clientes aún abren de las dos formas.
- `tools.py`: nombres, descripciones y esquemas. Es lo que hay que tocar si una IA no acierta.
- `native-swift/Composition/Desktop/OrganizerAssistant.swift`: la app. Lee el día, prepara el plan y traduce cada petición a las órdenes de `Sync/Domain`
  (`SyncOp`). Las ejecuta `OrganizerSync`, **el mismo ejecutor del iPhone**: mismo registro en disco, mismas comprobaciones y mismo «Deshacer»
  ([SYNC.md](../../docs/design-research/2026-12-21-cielo/SYNC.md)).

Pruebas: `python3 -m unittest discover -s integrations/mcp -t integrations/mcp` (grupo `unit`) y `OrganizerAssistantChecks.swift` (grupo `swift-desktop`).
Ensayo con un cliente real contra la app de pruebas y sus dobles: `python3 integrations/mcp/tests/rehearse.py BINARIO "organízame la tarde"`.

El móvil y la voz: [MOVIL.md](MOVIL.md).
