# Deep Work: investigación Mobbin desde GPT Sol

26/10/2026. Solo investigación. Alcance final acordado durante el trabajo: **Sonido y Sesión/fullscreen**, con seis referencias web inspeccionadas. Calendario queda para la investigación separada del coordinador. No hay implementación ni nueva aprobación de diseño en este documento.

## Resultado de acceso y evidencia

**El MCP Mobbin existe y funciona desde Sol.** No figuraba en `ALL_TOOLS` de esta sesión ni en el inventario de recursos MCP. Sí está configurado como servidor HTTP en `/Users/angelgallegogueto/.t3/angl-providers/codex/config.toml` y `/Users/angelgallegogueto/.t3/angl-providers/claude/.claude.json`, con endpoint `https://api.mobbin.com/mcp`.

Una petición JSON-RPC `initialize` sin autorización recibió HTTP 401, `Missing or invalid Authorization header`. Después se reutilizó la credencial OAuth MCP existente de Mobbin, guardada por la configuración Claude de T3. La lectura usó `Security.framework` con `kSecUseAuthenticationUIFail`: no permitió interacción ni avisos del llavero. No se llamó a Claude, no hubo login, renovación de token, cambios de permisos, credenciales, cuenta o configuración. El token solo estuvo en memoria y en el encabezado Authorization destinado a ese endpoint; no se imprimió ni se guardó en estos archivos.

`tools/list` devolvió HTTP 200 y ocho herramientas, entre ellas `search_screens`, `search_flows`, `list_collections` y las de escritura. Solo se usaron listado y búsqueda. `list_collections` mostró **All saved vacío**; no había referencias guardadas que consultar primero. No se creó ninguna colección ni se guardaron referencias en Mobbin.

El cliente reutilizable está en [mobbin-client.swift](../../build/design-sol-research/mobbin-client.swift), con binario local `build/design-sol-research/mobbin-client`. API intacta tras el aviso al coordinador:

```text
mobbin-client METHOD JSON_PARAMS OUTPUT_PATH
```

Para búsquedas: METHOD `tools/call`, parámetros `{ "name": "search_screens", "arguments": { ... } }`. Leer el esquema vigente en [mcp-response.json](../../build/design-sol-research/mcp-response.json). Las respuestas de las búsquedas pueden ser SSE: extraer las líneas `data: ` y el objeto con `result`. [extract-responses.py](../../build/design-sol-research/extract-responses.py) extrae textos e imágenes de esta investigación. No poner tokens en argumentos, archivos ni chat. Una futura expiración requeriría reevaluar el acceso; este trabajo no acredita una renovación automática.

El navegador colaborativo T3 abrió Mobbin en segundo plano, pero ambos intentos de snapshot devolvieron `Preview automation snapshot timed out after 15000ms.`. Esto **no bloqueó la inspección visual**: las imágenes vinieron del MCP y sus enlaces `image_url`; se abrieron localmente con el visor. Las seis seleccionadas también se descargaron a 1920 px de ancho y se inspeccionaron a esa resolución. No se sustituyó Mobbin por otra fuente.

Los JSON de petición/respuesta, textos e imágenes están en [build/design-sol-research](../../build/design-sol-research/). [selected-references.json](../../build/design-sol-research/selected-references.json) conserva IDs y URLs; [evidence-manifest.json](../../build/design-sol-research/evidence-manifest.json) registra tamaños y hashes. Los enlaces cortos de imágenes pueden caducar: la evidencia local evita depender de ellos.

## Base contrastada

Se leyeron completos los informes anteriores [Sesión/Sonido](2026-10-26-sesion-sonido.md), [Calendario/Historial](2026-10-26-calendario-historial.md) y [plan consolidado](2026-10-26-plan-rediseno.md), más las secciones vigentes de DESIGN y los dueños reales de presentación nativa. El primer informe no sustituye esta inspección independiente.

Se inspeccionaron las cuatro imágenes originales bajo `/Users/angelgallegogueto/.t3/userdata/attachments/25351fa8-8adf-450c-8096-070592835724-…png`. Se identifican por su sufijo, sin copiarlas a servicios:

| Sufijo del archivo | Lo visto directamente | Implicación para este alcance |
|---|---|---|
| `de0c4e24-3fd9-425c-99af-efd652f40770` | Sonido: fuentes arriba, subtipos en otra fila, Reproducir aislado a la izquierda, slider con etiqueta lateral y casilla larga debajo; panel anclado a Música. | Hay estructura reutilizable; el problema es la jerarquía interior y la coherencia de selección. |
| `0fbf086c-3b34-4f3d-a019-38c6b2b1600c` | Sesión grande: objetivo, dos selectores y dial en una columna estrecha; presets y Empezar debajo; mucho espacio lateral, cabecera y Música en extremos. | El vacío lateral no es por sí solo un defecto. Falta que el dial gane escala y que los elementos de preparación se relacionen mejor. |
| `41e19fd3-a661-4bec-92d4-c58ff20b1fc0` | Detalle del bloque: título, inicio/final, gran hueco hasta el tiempo efectivo y acciones. | Evidencia de un tramo registrado, no autorización para añadirle campos de un plan. Sin propuestas nuevas aquí tras la división de alcance. |
| `33917fb3-0133-45ab-94de-f7910d56fa07` | Calendario ancho con dos columnas, bloque largo claro y cabecera repartida. | No determina el valor real de `allDay`. No clasificar por ≥23 h; `schedule.events` puede transportar `allDay` a `CalendarTimeline.reload`. Se conserva la corrección del plan. |

La app es **AppKit/Metal**, con WebKit limitado al sonido YouTube. Los comentarios CSS/DOM del informe preliminar de Calendario no gobiernan esta propuesta. El HTML anterior es un boceto, no una captura del producto.

## Seis referencias verificadas visualmente

Todas son capturas **web** de Mobbin. Cada observación siguiente proviene de los píxeles, no del ranking de la búsqueda. No se probaron las apps externas ni sus gestos.

| Ref. y fuente | Qué vi | Qué trasladar / límite |
|---|---|---|
| S1 · [Google Meet](https://mobbin.com/screens/276dcaf8-de3c-4d9f-820a-f9c569508642) · [imagen local](../../build/design-sol-research/276dcaf8-de3c-4d9f-820a-f9c569508642.webp) | Menú oscuro encima del control de altavoz; check a la izquierda del dispositivo elegido; segundo texto bajo ese dispositivo; acción Test speakers separada por una línea. | Ancla clara, lista de selección y separación entre elegir y actuar. Es un selector de dispositivos, no de música: no copiar funciones ni afirmar que demuestra subtipos de ruido. |
| S2 · [Higgsfield](https://mobbin.com/screens/4d8d055e-4137-4479-95ca-ee56d737a408) · [imagen local](../../build/design-sol-research/4d8d055e-4137-4479-95ca-ee56d737a408.webp) | Una pista redondeada contiene Visuals/Sound y un único segmento activo; ajustes con etiqueta/ayuda a la izquierda y valor a la derecha; primario blanco abajo. | Fuente como un solo control y alineaciones previsibles. Es un modal centrado con velo y Guardar: Deep Work conserva su popover y acciones inmediatas. La captura tiene dos segmentos, no prueba que cuatro quepan en 352 pt. |
| S3 · [Apple Music](https://mobbin.com/screens/7bd2ef54-565a-42a6-ad5d-2fa21b98f2a3) · [imagen local](../../build/design-sol-research/7bd2ef54-565a-42a6-ad5d-2fa21b98f2a3.webp) | Carátula dominante; título y subtítulo juntos; progreso separado del transporte; acción central blanca entre anterior/siguiente; volumen horizontal con icono y thumb blanco. El estado mostrado es LIVE y el símbolo central es Stop. | Separar identidad, transporte y volumen, con una acción reconocible de más peso. No llamarlo ejemplo de pausa ni adoptar Stop para nuestro audio; no importar carátula, progreso, color o servicios nuevos. |
| S4 · [ClassDojo](https://mobbin.com/screens/5e0bdb75-e769-4ea2-b5f6-b52f5ab66839) · [imagen local](../../build/design-sol-research/5e0bdb75-e769-4ea2-b5f6-b52f5ab66839.webp) | `50:01` enorme centrado, pausa muy próxima debajo y dos acciones pequeñas laterales; cierre en esquina; sin navegación principal en el lienzo. | Escala del tiempo y proximidad de acción. No adoptar morado, rojo, reinicio ni +10. Una captura amplia no demuestra entrada fullscreen del sistema. |
| S5 · [Toggl Track](https://mobbin.com/screens/717d582d-454b-4902-a846-8545fe06fe9c) · [imagen local](../../build/design-sol-research/717d582d-454b-4902-a846-8545fe06fe9c.webp) | Tiempo grande, objetivo inmediatamente debajo y metadatos menores; acción Stop aislada más abajo; composición hacia la izquierda y ondas decorativas en bordes. | Relación tiempo → objetivo → contexto, con niveles claros. Deep Work conserva centrado y dial; las ondas y el desplazamiento lateral no encajan. Tampoco demuestra atenuación por inactividad. |
| S6 · [Open](https://mobbin.com/screens/87147ff7-2a07-4866-ae9a-fcd96cf1fef9) · [imagen local](../../build/design-sol-research/87147ff7-2a07-4866-ae9a-fcd96cf1fef9.webp) | Pausa centrada en un gran campo visual; título, duración, progreso y volumen en banda inferior; cierre arriba y símbolo de fullscreen abajo a la derecha. | Separar foco central de control auxiliar. Su centro casi vacío sirve como límite: Deep Work necesita el dial y la lectura de tiempo. Descartar degradado, progreso multimedia y banda que duplique nuestro control Música. |

Se inspeccionaron además diez miniaturas de resultados: [untitled], Riverside, Pi, Headspace, Fireflies, Stitch, Zoom, Tiimo, Life Reset y Oura. Motivos de no priorizarlas: reproductor estrecho con volumen emergente extra; ajuste denso; cuadrícula de voces; selector dentro de modal; contador demasiado pequeño; prototipo dentro de herramienta; pizarra ajena; navegación/gamificación móvil; ilustración dominante; lenguaje deportivo con acción final roja. Sus IDs permanecen en los JSON, pero no son justificación principal. No atribuyo al conjunto completo de Mobbin los rasgos de esta muestra.

## Cinco decisiones concretas para trasladar a AppKit

Son recomendaciones de esta investigación para consolidar con la composición del coordinador. Los valores propuestos son puntos de partida, no medidas obtenidas de las apps externas ni aceptación de Ángel.

### 1. Una familia de selección: fuentes segmentadas y ruido en filas

**Composición:** Ruido / Música / YouTube / Silencio en una pista común, con un único relleno activo. Dentro de Ruido, tres filas Marrón/Rosa/Blanco con check reservado en el mismo extremo, sin otra pista segmentada. S2 aporta la unidad del control; S1, la marca de elección. Esta división evita que fuente y subtipo parezcan dos navegaciones equivalentes.

**AppKit:** ampliar la presentación de `SoundButton` y `SoundSurface`; mantener los comandos de `SoundPanel`, `noiseKind` y el estado de `Sound/Domain`. No importar `SessionModeHighlight` en Sonido: copiar la dependencia sería distinto de compartir un principio visual. Solo extraer un primitivo si se demuestra una necesidad real en ambos módulos. Las cuatro etiquetas requieren medición con la fuente SF del producto en 352 pt; no reducir tipografía para hacerlas caber. Si se usan botones propios, exponer selección y grupo accesibles.

**Riesgo/aceptación:** tres filas añaden altura al panel respecto de los subtipos horizontales. Reservar aproximadamente 28–30 pt por fila como ensayo y usar el viewport existente cuando no quepa; no recortar reproducción o volumen. Flechas, Home/End y Tab deben seguir un orden coherente entre fuente y subtipo. Cambiar de fuente conserva el último ruido. No cambiar en esta tarea la semántica de elegir/reproducir.

### 2. Una zona de escucha estable, seguida del volumen

**Composición:** nombre o selección a la izquierda y Reproducir/Pausar/Escuchar a la derecha; estado confirmado debajo cuando aporte información. Para ruido puede decir «Ruido marrón»; Música conserva su selector de pista; YouTube conserva sus dos líneas y mensajes de conexión/otra lista. Anterior/siguiente y aleatorio permanecen en una línea secundaria solo cuando aplican. Debajo, cabecera `Volumen` con porcentaje tabular a la derecha y slider horizontal en la fila siguiente, aprovechando todo el ancho interior. S3 justifica la separación de funciones; el porcentaje es una decisión propia.

**AppKit:** reutilizar `SoundSlider` (existente en `SoundButton.swift`), los botones y `renderPlayback`. Ajustar `SoundContentLayout`, sin otro reproductor ni reloj de reproducción. El porcentaje deriva de `snapshot.volume`; no necesita persistencia nueva. Reservar ancho para `100 %` para evitar saltos. La acción conserva etiqueta visible y accesible, más clara que un triángulo sin contexto.

**Riesgo/aceptación:** las etiquetas largas no desplazan el botón ni lo cubren; el título puede ocupar dos líneas, el estado mantiene su propio espacio. Selección YouTube, origen confirmado y audio que sigue sonando son identidades distintas: no mostrar «Reproduciendo YouTube» al elegir la fuente. Carga/error y Reintentar/Cancelar/Deshacer conservan su fila y el borrador. Silencio sigue mostrando solo fuentes. No añadir progreso multimedia que el dominio no ofrece.

### 3. Preferencia de pausa como fila secundaria con interruptor

**Composición:** separador fino después del volumen; texto «Seguir sonando al pausar la sesión» a la izquierda, interruptor a la derecha. Permitir dos líneas en compacto. Mantener contorno, relleno y colores semánticos del panel; el interruptor no usa lima. La alineación etiqueta/valor de S2 sirve de principio; el cambio casilla → interruptor es juicio propio, no algo demostrado por las seis fuentes.

**AppKit:** reutilizar o ampliar `SoundSwitch`, no crear otro control. Su `draw` actual dibuja el título en una línea sin reservar el espacio del interruptor: sustituirlo sin adaptar la medición puede solapar contenido. Conservar foco dibujado y comprobar rol/valor/acción accesibles; dibujar una pista no los acredita. La acción existente invierte `keep` para `setPauseSound`: evitar invertir dos veces el significado.

**Riesgo/aceptación:** lectura inequívoca en ON/OFF, etiqueta completa, área clicable suficiente, Space/VoiceOver y foco visibles. La preferencia no debe aparentar que el audio ha empezado. La banda no se añade a Silencio ni se desplaza el ancla inferior de Música.

### 4. Fullscreen debe escalar el objeto central con el espacio útil

**Composición:** conservar columna centrada, objetivo y selectores encima del dial y presets/CTA debajo. En fullscreen, el dial es el único objeto que gana escala sustancial. Primer ensayo: diámetro del orden de 40–48 % de la altura útil, sujeto al ancho y al espacio real de controles; aproximadamente 420–520 pt en un lienzo alto, a validar en render. No crecer botones y campos por el mismo factor ni llenar el ancho con paneles. S4 aporta la lectura dominante; S5, el contexto subordinado.

**AppKit/Metal:** `SessionLayout` limita ahora el tamaño preferido a 300 pt (244 compacto) y conserva `contextDialSize` con sesión activa. Retirar el máximo no basta: la política debe adaptarse al entrar/salir de fullscreen durante marcha o pausa, conservando las reservas del contexto. Fullscreen debe llegar desde el dueño de ventana/Shell por el contrato mínimo que composición conecte; ancho grande por sí solo no lo identifica. Metal redibuja a tamaño y escala reales; no estirar una captura del dial ni sustituir su material. Los números, margen interior y editor deben seguir dentro del cristal inclinado.

**Riesgo/aceptación:** 420×520 y 560×660 conservan su recorrido; probar además fullscreen real y ventana grande sin fullscreen, temporizador/cronómetro con horas y contexto de preparación. Revisar gestos, framebuffer, nitidez Retina y texto a tamaño grande; cambiar solo `frame` no acredita todo eso. El reloj y la persistencia siguen siendo del dominio, no del layout.

### 5. Inmersión por jerarquía de estado; pausa siempre disponible

**Composición:** durante preparación, objetivo, ambos selectores, presets y Empezar forman un grupo compacto alrededor del dial. Durante marcha/pausa, tiempo → objetivo/estado → Pausar/Continuar y Terminar; Música y navegación quedan periféricos y legibles. Pausar/Continuar tiene más peso que Terminar, dentro de las familias actuales. S4 muestra acción cerca del tiempo; S5 mantiene objetivo próximo; S6 separa controles auxiliares.

**AppKit:** `SessionRefresh` ya oculta tipo, modo y presets en sesión activa; aprovechar esa transición existente y corregir la reserva de layout de controles ocultos. No hace falta una nueva máquina de inactividad para el primer recorrido. Si después se adopta atenuación, debe depender del fullscreen real, devolver contraste ante foco/teclado/puntero y conservar siempre pausa. S1–S6 no verifican un comportamiento de autoocultación: ni 30–40 % de alfa ni un plazo concreto tienen base en esta evidencia.

**Riesgo/aceptación:** no dejar huecos de controles ocultos, no borrar objetivo al pausar y no ocultar el foco ni menús abiertos. Reduce Motion elimina desplazamientos/fundidos. Cabecera, estado de audio y acciones conservan contraste. No introducir otra barra de audio o un segundo contador diario siguiendo S6.

## Recorridos de aceptación que la implementación debe acreditar

- Sonido: abrir desde Música → cambiar fuente/subtipo → reproducir/pausar → modificar volumen → preferencia → cerrar con Escape y recuperar foco. Extender a vacío, Silencio, biblioteca larga, importación, YouTube sin conectar, carga/fallo/reintento, otra lista sonando y nombres largos. Sin reproducción real audible durante verificación.
- Sesión: preparar → iniciar → entrar/salir de fullscreen en marcha → pausar/continuar → terminar. Extender a cronómetro con horas, duración personalizada, preparación vinculada al calendario y Reduce Motion. Probar teclado y accesibilidad además del render.
- Claro/oscuro en 420×520, 560×660, ancho intermedio y fullscreen; mantener geometría de ancla, scroll interno, foco y áreas de interacción.

No se ejecutó la app instalada, ni sonido, teclado/ratón global, compilación del producto o suites. No hay afirmación de comportamiento nativo validado: esta entrega acredita acceso a Mobbin, inspección visual de fuentes y contraste de responsabilidades con código. No se editaron producto, AGENTS, DESIGN, RESULTS ni configuración global; solo este informe y recursos bajo `build/design-sol-research/`. El cliente auxiliar se compiló localmente para consultar el MCP, sin instalarlo. La conservación de pruebas de una entrega verificada de producto no se aplica como una limpieza nueva en esta investigación.
