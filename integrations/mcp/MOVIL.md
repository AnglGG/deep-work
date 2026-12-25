# Deep Work desde el móvil y por voz con Claude

«Oye Claude, apúntame…» desde el iPhone, también con el Mac dormido o con Deep Work cerrada. Escrito el 24/12/2026; sustituye al estudio del 21/12, que está en Git.

```
Claude (móvil, voz o texto) ──HTTPS + clave──▶ puerta.py (HP, cola en disco) ◀──red privada── puente.py (Mac) ──▶ Deep Work
```

- **`fuera/puerta.py`**, en el HP: servidor MCP por HTTP. Guarda en disco lo que se apunta, cambia o completa **antes** de contestar.
- **`fuera/puente.py`**, en el Mac: sale a preguntar; nadie entra al Mac. Lo arranca launchd cuando se abre Deep Work y acaba con ella.
- **`fuera/encender.py`**: lo pone todo, y `--quitar` lo quita. También deja que Deep Work se abra sola, oculta, al iniciar sesión en el Mac: cerrada, lo apuntado esperaría. Si Ángel la cierra, cerrada se queda.

## Qué pasa en cada caso

| Si… | Pasa esto |
| --- | --- |
| El Mac está despierto con Deep Work abierta | Todo funciona al momento, como la puerta de T3 |
| Está dormido o con la app cerrada | Apuntar, cambiar y completar se guardan en el HP y entran al volver. `ver_dia` da la última copia y dice de cuándo es. Organizar y el bloque en marcha dicen que ahora no se puede |
| Se corrige algo que aún no ha salido | Se cambia la misma nota: entra una sola, ya corregida |
| La hora o el día pasaron mientras esperaba | Entra igual, sin hora o para hoy, y Claude lo cuenta la próxima vez (`de_antes`) |
| Se pierde una respuesta por el camino | El puente recuerda en disco lo que ya hizo, y ante la duda busca el título antes de repetir |

Hasta que el Mac no la recoge, una nota no sale en la app del iPhone.

## Por qué así

- **Solo la versión 2026-07-28 del protocolo.** Si el servidor ofrece también las anteriores, la voz pierde herramientas ([#1370](https://github.com/anthropics/claude-ai-mcp/issues/1370)). Por eso mismo los nombres llevan `deepwork_`.
- **En voz, Claude puede pedir un toque** para lo que escribe aunque esté en «Permitir siempre» ([#1245](https://github.com/anthropics/claude-ai-mcp/issues/1245), abierto el 23/12). No depende de nosotros.
- **En el HP y no en el Mac:** el Mac duerme con la tapa. En la nube habría otro proveedor más con sus datos.

## Seguridad

- Clave de 256 bits que se comprueba antes de leer nada, y otra distinta para el puente. El puente escucha en otro puerto, solo en la red privada: desde internet no se llega.
- No se puede borrar tareas ni tocar reuniones. Las notas de `buscar` no salen. Los registros no llevan títulos ni claves.
- En el HP quedan la cola y la copia de hoy y mañana, solo legibles por su usuario; lo hecho se borra a los 30 días.
- Lo que Claude lee va a Anthropic, como en cualquier conversación.
- Un título ajeno puede intentar dar órdenes: el límite es lo que las herramientas no permiten.

## Pruebas

`tests/test_fuera.py` (HTTP real, cola real y una app falsa) y, con un Claude de verdad y datos inventados, `tests/rehearse_fuera.py BINARIO dormido "apúntame…" "mañana y urgente"`.
La voz en el iPhone solo se puede probar allí.
