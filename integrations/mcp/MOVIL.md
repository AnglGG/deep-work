# Deep Work desde el móvil y por voz con Claude

Investigado el 21/12/2026. **No hay nada montado.** Este servidor MCP es local: la app de Claude del móvil no lo ve.

## En corto

1. **Hoy, sin montar nada:** los conectores oficiales de Google Calendar y Todoist en Claude. Los datos de Deep Work viven ahí, así que lo que Claude cambie por voz aparece
   en la app en la siguiente lectura. Se pierde lo propio de Deep Work: huecos, empujar, plan entero o nada y el bloque en marcha.
2. **Con el Mac encendido, sin abrir nada a internet:** registrar este servidor y usar Claude Code con [Remote Control](https://code.claude.com/docs/en/remote-control) desde la app del
   móvil: los servidores MCP locales siguen disponibles. No he encontrado que documente el modo de voz ahí.
3. **Un conector propio para el modo de voz:** posible, pero **no lo montaría todavía**. La documentación dice que la voz usa los conectores; hay fallos abiertos, de hace menos de un
   mes, justo con los conectores propios en iOS. Antes, una prueba de diez minutos con datos inventados (abajo).

## ¿Usa conectores el modo de voz?

- **Documentación oficial: sí.** «Connected tools work the same way in voice mode as they do in text chat», en iOS, Android, escritorio y web
  ([Use voice mode](https://support.claude.com/en/articles/11101966-use-voice-mode)). Pone de ejemplo Gmail, Google Calendar, Docs y Slack; **no menciona los conectores propios**.
- **En la práctica, según usuarios** (sin respuesta de Anthropic que haya visto):
  - [#1368](https://github.com/anthropics/claude-ai-mcp/issues/1368), abierto, 26/11/2026: en iOS la voz no carga un conector propio; sí Gmail y Calendar. Funcionaba un mes antes.
  - [#1370](https://github.com/anthropics/claude-ai-mcp/issues/1370), abierto, 27/11/2026: la voz carga 12 de las 49 herramientas de un conector propio. Aquí son 8.
  - [#1310](https://github.com/anthropics/claude-ai-mcp/issues/1310), abierto, 14/11/2026: a la voz le faltan nueve herramientas del conector de Notion.

## Qué exige un conector propio

- Claude se conecta **desde la nube de Anthropic**, también desde el móvil: hace falta una dirección pública, HTTPS y puerto 443. Detrás de una VPN o un cortafuegos no funciona
  ([conectores propios](https://support.claude.com/en/articles/11175166)). Por eso Tailscale normal no basta.
- El transporte es Streamable HTTP, no stdio; límites de unos 150.000 caracteres por respuesta y 240 s por llamada ([guía](https://claude.com/docs/connectors/building)).
- Acceso: OAuth, o una clave fija en una cabecera, que se admite en conectores propios de todos los planes ([autenticación](https://claude.com/docs/connectors/building/authentication)).
- Las direcciones de Anthropic (`160.79.104.0/21` y `153.61.216.0/21` para conectores) las comparten todos sus clientes: valen como segunda barrera, **nunca como única**
  ([direcciones](https://platform.claude.com/docs/en/api/ip-addresses)).
- El túnel MCP de Anthropic, que evita abrir nada, es solo para planes Enterprise (mismo artículo de conectores propios).

## Opciones

| | Quién ve los datos | Con el Mac apagado o dormido | Coste y mantenimiento | Veredicto |
|---|---|---|---|---|
| **A. Conectores oficiales** (Calendar, Todoist) | Anthropic, además de Google y Todoist, que ya los tienen | Funciona | Ninguno | **Empezar aquí** |
| **B. Remote Control** con este servidor | Anthropic | No funciona | Dejar `claude` abierto en el Mac | Para organizar de verdad desde fuera |
| **C. Túnel directo al Mac** | Anthropic y, según el túnel, su proveedor | No funciona | Un servicio siempre en marcha en el Mac | Expone el Mac; no |
| **D. HP + Cloudflare Tunnel + Access** | Anthropic y Cloudflare (el tráfico se descifra en su red) | Lee la última copia y deja órdenes en cola | Dominio propio; dos servicios en el HP | **La mejor si se quiere voz** |
| **E. HP + Tailscale Funnel** | Anthropic (Tailscale no descifra) | Igual que D | La puerta la cierra nuestro código; Funnel sigue en beta | Alternativa a D |
| **F. Servidor en la nube** | Anthropic y otro proveedor, con copia guardada | Igual que D | Cuota, copias y parches | Sin ventaja sobre D para una persona |

- **D.** Con [Managed OAuth](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/managed-oauth/), Access hace de servidor OAuth: nadie llega al HP sin
  entrar como Ángel, y no hay que escribir un inicio de sesión. El servidor debe comprobar además el JWT de Access. No he probado Managed OAuth con Claude.
- **E.** [Funnel](https://tailscale.com/kb/1223/funnel) publica una dirección `ts.net` y cifra de extremo a extremo, pero no pide identidad. Necesitaría clave fija larga en `Authorization`,
  comparación en tiempo constante, límite de intentos y filtro de direcciones.

## Mac apagado

Solo el Mac escribe en Google, Todoist y Notion. Para D, E o F, el HP sería un cliente más de la sincronización ([SYNC.md](../../docs/design-research/2026-12-21-cielo/SYNC.md)): guarda la
última **foto** y una cola de **órdenes**.

- Leer: siempre, diciendo de cuándo es la foto.
- Escribir: queda en cola y se aplica al volver el Mac. Claude debe decir «apuntado, pendiente del Mac». Un plan sobre un día que cambió se rechaza entero al llegar, y nadie lo verá hasta abrir algo.
- Falta un transporte Mac–HP por la red privada (Tailscale). iCloud no sirve para esto: la clave de servidor de CloudKit solo da acceso a la base
  [pública](https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/SettingUpWebServices.html).

## Qué saldría

- **Hacia Anthropic**, solo al usar una herramienta: títulos, horas, proyectos, lo hecho y, en `buscar`, hasta 300 caracteres de notas. Queda en la conversación. En voz, por defecto se
  borra el audio y se guarda la transcripción (artículo del modo de voz).
- **En el HP:** la foto (sin notas, invitados ni enlaces) y las órdenes pendientes. Si solo se quiere el día, `buscar` puede quedarse fuera del conector remoto.
- **Riesgo nuevo:** un título ajeno que intente dar órdenes, con otros conectores activos en la misma conversación. Conviene pedir confirmación en Claude para `aplicar_plan`, `completar` y `deshacer`.

## Si Ángel quiere seguir

1. Probar una semana la opción A por voz.
2. Si se queda corta, prueba con **datos inventados**: un conector propio con dos herramientas falsas, y mirar si el modo de voz del iPhone las ve. Si no las ve, parar: D no serviría.
3. Solo entonces D. Necesita su permiso para el dominio, el túnel y los servicios residentes del HP, y revisar antes la seguridad.
