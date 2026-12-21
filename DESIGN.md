# Dirección visual y referencias

Las decisiones más recientes de cada superficie prevalecen sobre las anteriores. Las secciones conservan la evolución y sus comprobaciones históricas.

## Objetivo

Ángel quiere abrir una app local en su Mac y empezar a trabajar enseguida, con una interfaz monocroma próxima a la sobriedad de T3 Code y Grok. La sesión es la pantalla principal; el historial queda aparte. La interfaz usa la tipografía del sistema, cifras tabulares y controles con texto que explican su acción actual.

## Investigación del 16/10/2026

- [Flow](https://www.flow.app/), [funciones](https://www.flow.app/features): en la captura oficial destaca un único temporizador y un control principal, con estadísticas en otra vista y reloj en la barra de menús del Mac. Es la referencia visual más próxima al uso solicitado. Adoptamos esa jerarquía; conservamos la duración flexible de las sesiones de Deep Work.
- [Session](https://www.stayinsession.com/): su material oficial separa el objetivo y temporizador del registro de sesiones. Adoptamos esa separación y mantenemos el cierre con valoración breve.
- [Endel](https://endel.io/): su propuesta está organizada alrededor del audio para distintas actividades. Sirve de referencia funcional para tratar el sonido como un control propio; no se adoptan sus servicios ni se atribuyen efectos cognitivos al ruido blanco.

Se consultaron las páginas oficiales y se inspeccionaron las imágenes oficiales de Flow y Session. No se instalaron estas aplicaciones ni se realizó un benchmark de eficiencia. Las elecciones que siguen son decisiones de diseño para este flujo, no resultados medidos.

## Aplicación concreta

- «Pausar sesión» y «Pausar sonido» son acciones distintas y se identifican con texto.
- La opción menos frecuente —si el sonido continúa durante una pausa— vive en un desplegable secundario, accesible desde «Opciones de sonido».
- La ventana principal muestra una sola cuenta atrás y el total del día. El notch muestra el tiempo restante; al desplegarse añade «Llevas» con el tiempo efectivo. Las pausas congelan el reloj.
- Sin icono en la barra de menús (retirado el 15/11/2026): el tiempo vive solo en el notch.
- Se conserva la pausa manual del sonido durante la sesión, incluso al reabrir la app. Cerrar la ventana o suspender el Mac detiene el audio siempre.
- Se reduce el espacio vertical para mantener accesibles los controles durante el trabajo. Las cifras mantienen ancho estable y la interfaz respeta la preferencia de reducir movimiento.

## Simplificación y notch — 16/10/2026

Criterio de Ángel: solo lo extremadamente útil. Referencias: Flow (un reloj, controles mínimos), Session (objetivo antes de empezar), NotchNook/[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) (cápsula en el notch) y el marcador de horas de *Deep Work*. Mobbin no fue accesible sin cuenta.

- Un solo reloj: cuenta atrás. Lo trabajado en la sesión se deduce; lo que importa acumular es el total del día frente a la meta.
- Ángel trabaja en pantalla completa, donde la barra de menús se oculta: el tiempo vive en el notch, negro sobre la franja negra, sin tapar contenido. Se implementó nativamente (sin la librería) para no cambiar el sistema de compilación de un único `swiftc`.
- Fuera: textos decorativos, logotipo, botón de tema, dibujo de onda, prueba de sonido de 6 s, métricas sin decisión asociada, exportación en pantalla (pasa al menú).
- Distraído no pausa: el entrenamiento es resistir el impulso sin cortar el bloque.

## Refinamiento de usabilidad — 16/10/2026

Se conserva la dirección monocroma y la esfera circular. El punto de progreso queda fijo, sin respiración decorativa. La tipografía y los radios siguen una escala común; los botones del notch tienen etiquetas y la meta del gráfico se indica con una marca sólida y texto.

Las acciones reversibles forman parte del flujo: «Seguir trabajando» vuelve desde una valoración anticipada a pausa conservando tiempo y nota; descartar o eliminar ofrece «Deshacer» durante ocho segundos. Los objetivos recientes se sugieren al escribir. Los atajos ⌘D y ⌘. se suman a ⌘↵ sin intervenir en la nota de valoración.

El contraste claro y oscuro se ha comprobado en WKWebView mediante ventanas aisladas. El campo del objetivo conserva un indicador de foco y el placeholder de la nota usa el token secundario explícito. Las capturas y pruebas se recogen en `verification/RESULTS.md`.

## Cierre de la interacción nativa — 16/10/2026

Hover y clics comprobados con el ratón real sobre una ventana temporal en pantalla completa: pausar, continuar, registrar distracción, pausar solo el audio y terminar. La cápsula no activó su aplicación durante esos controles. Se grabaron tres ciclos de despliegue y recogida para revisar las transiciones.

El notch consulta `accessibilityReduceMotion`: desactiva resortes, escalas y desenfoque cuando está activo, conservando cambios breves de opacidad. La preferencia equivalente en la interfaz web se comprueba activando su regla CSS real en una vista aislada. El audio inicial vuelve a ser blanco, según la elección de Ángel; los ajustes ya guardados se conservan.

## Audio nativo y música local — 16/10/2026

Se conserva la cápsula y su jerarquía. Una fila secundaria dentro del notch desplegado reúne la fuente de audio y el volumen; con música aparecen anterior/siguiente. El botón de sonido mantiene su función de reproducir o pausar. La selección usa menús nativos y no abre YouTube. Mientras un menú está abierto, el seguimiento del ratón mantiene desplegada la cápsula.

La ventana conserva el desplegable del sonido: añade Música, una lista de pistas y «Añadir archivos…». Incluye Bach y una pieza ambiental de Chris Zabriskie con créditos y licencias en el bundle. Las importaciones se copian al Mac. Cambiar de pista en pausa mantiene el silencio y la última selección se recupera al abrir la app.

AVAudioPlayer sustituye al contexto de audio web en la app instalada. Los iconos reciben confirmación del reproductor; las respuestas antiguas no sustituyen una orden más reciente. La reproducción ya no depende de la visibilidad de WKWebView. La versión del navegador conserva el generador de ruido web.

## Inicio directo y duración personalizada — 16/10/2026

Ángel quiere poder empezar sin describir la tarea y elegir cuánto va a trabajar. El objetivo queda opcional; en una sesión sin título se oculta el campo durante el trabajo y se usa «Deep work» en el notch y el historial. El dato guardado conserva el objetivo vacío, para no convertir el nombre genérico en una sugerencia futura.

La misma fila de tiempos rápidos añade un campo numérico con unidad «min». Actualiza la cuenta atrás al escribir, admite minutos enteros entre 1 y 1440 y conserva el valor tras guardar y reiniciar. La sugerencia de entrenamiento no redondea una duración personalizada. El notch ensancha sus márgenes para que también quepan cuentas atrás de más de 99 minutos.

## Lista personal de YouTube — 16/10/2026

La opción YouTube reutiliza el desplegable de sonido, sin vídeo ni minirreproductor dentro de Deep Work. Mantiene seis fuentes en dos filas, con una conexión explícita a Arc y mensajes de permiso o reproducción. Los controles de pista y volumen mantienen el patrón de Música en la ventana y el notch. El estado procede del elemento multimedia de la pestaña normal de YouTube, con errores visibles de permisos, carga y autoplay; el tiempo de trabajo sigue siendo independiente.

Se eligió una pestaña de Arc porque Ángel quiere su lista concreta, escuchar sin vídeo visible y no tiene Premium. La descarga pública de prueba devolvió HTTP 403; no se intentaron cookies ni mecanismos para eludirlo. El reproductor oficial incrustado oculto no se utiliza. Arc conserva la reproducción y los anuncios normales. La primera conexión requiere consentimiento de Automatización de macOS y permitir JavaScript desde Apple Events en Arc.

## Reproductor propio de YouTube — 17/10/2026

Sustituye la decisión histórica de Arc: el panel conserva su estructura y los controles de pista/volumen, con «Reintentar YouTube» y estado de conexión. No existe vídeo en la ventana ni en el notch. El WKWebView de medios tiene una ventana transparente fuera de pantalla y no activa la app. La decisión de uso personal y la incompatibilidad con las políticas de YouTube están documentadas en README.md.

## Ronda 3: estados y controles — 17/10/2026

Se conserva la identidad monocroma y la prioridad de trabajar sin interrupciones. No hay avisos, sonidos ni pasos obligatorios nuevos.

- `--paused-clock`: `#6b6b6b` en claro y `#8a8a8a` en oscuro; color semántico del reloj pausado, sin opacidad global. Contraste sRGB observado por el harness: 5,11:1 y 5,47:1. El arco conserva su atenuación existente.
- `--control-radius`: 8 px, extraído del radio común existente y reutilizado en controles y selects. Calendario usa `--soft` sobre el fondo de página; audio conserva `--bg` sobre su panel `--soft`. Sin borde permanente, con chevron y la regla de foco común. `--select-focus-offset` (−3 px) sitúa el indicador dentro del selector de calendario para evitar que el contenedor desplazable recorte sus laterales.
- `NotchStyle.secondaryText`: blanco al 60 % sobre negro (7,37:1 calculado). «Llevas», «quedan» y «en pausa» conservan este color; solo el dial se atenúa en el notch desplegado.
- Navegación, controles y sonido permanecen despiertos mientras contienen foco. Se consulta también `activeElement`, porque WKWebView oculto conserva el elemento enfocado sin activar las pseudoclases de foco.
- Los radios de sonido usan una sola parada Tab y flechas/Home/End. Historial revela 20 sesiones por acción con contador; el límite es estado local de la vista y no se persiste. Las tres valoraciones tienen el mismo peso y «Elige para guardar» explica el guardado en un clic.

El acabado se contrastó con las capturas de la auditoría. Pruebas, runs y límites de observación en `verification/RESULTS.md`.

## Simplificación — 17/10/2026

Selección expresa de Ángel sobre `docs/SIMPLIFY-REVIEW.md`: simplificaciones 1–4, estética 1–5 y solo el cierre de la 7. No se aplica la simplificación 5 ni la estética 6; el panel de sonido, los motores y los controles de reproducción del notch se conservan.

- Preparación: objetivo opcional de 17 px y un único editor en la esfera, con la pista persistente «min · editar». Admite 1–1440 y recuerda la duración exacta. Sin presets, sugerencias de entrenamiento ni récord de bloque continuo.
- La esfera mantiene la misma caja al preparar, iniciar, pausar y guardar, incluso sin objetivo. La fila del objetivo reserva su altura. Pausar/Continuar usa una superficie suave; Terminar queda como texto secundario. La entrada conserva una transición breve de opacidad/desenfoque, sin escala; el cierre no rebota.
- Terminar o llegar a cero guarda el tiempo efectivo y vuelve a preparación. Solo tras confirmar la escritura aparece «Guardado», con Deshacer y Añadir nota durante ocho segundos. La nota se abre por elección, sin foco automático; si ya está abierta puede terminarse después del aviso. Un fallo mantiene la sesión recuperable y muestra el error. No hay modal, sombra ni backdrop de cierre.
- Deshacer restaura el mismo bloque pausado, su tiempo y nota. Calendario usa la cola de borrado/restauración existente. No hay nueva valoración ni seguimiento de distracciones, tampoco ⌘D o badge/destello +1 del notch. El estado final del notch muestra el check y permite abrir la ventana; los demás controles conservan su diseño.
- «Historial» queda arriba a la derecha y «Volver a sesión» ocupa el mismo lugar. Conserva total, gráfico, paginación y lista. Meta y Calendario viven en «Opciones de historial», con valores y sincronización intactos; la comparación diaria se muestra al desplegar estas opciones. Sin tally ni recuento de días con meta cumplida.
- Las filas de historial separan tarea y duración tabular; la fecha es secundaria. Nota y valoración antigua se consultan en «Nota y detalles». Eliminar es una acción terciaria siempre disponible al desplazar la lista, sin depender del hover. Los datos antiguos permanecen exportables, sin cambiar la versión del estado.

La matriz de capturas cubre claro/oscuro y 420 × 520 / 560 × 660. Las comprobaciones de geometría, overflow, foco, contraste y movimiento reducido y los límites de observación están en `verification/RESULTS.md`, sección «Simplificación»; no sustituyen un ensayo de usabilidad ni una sesión real de VoiceOver.

## Controles de YouTube — 17/10/2026

Modo Operate; refinamiento del menú de sonido existente. La lista ocupa la cabecera (peso medio) con «Cambiar» a la derecha; la pista usa el nivel secundario, ambas en una línea truncada con nombre completo accesible. Debajo, anterior/siguiente y Aleatorio. No se amplía la pantalla principal ni el notch.

La edición vive en el mismo panel, con etiqueta, campo y Guardar/Cancelar; Intro confirma y Esc cancela. El error permanece junto al campo. La lista anterior sigue sonando durante la comprobación silenciosa de la nueva; la URL solo se guarda tras confirmar medios reproducibles. La opción por defecto solo aparece para una lista distinta. Al guardar o cancelar el foco vuelve a Cambiar.

Se reutilizan `--bg`, `--fg`, `--muted`, `--line`, `--soft`, `--control-radius`, 11/12 px y el interruptor de Calendario. `--compact-control-height` (28 px) fija el mínimo de acciones del panel; el área de Aleatorio ocupa toda la fila. Transiciones de 120–150 ms y ninguna traslación con movimiento reducido. El nombre ausente es «Lista de YouTube»; nunca se atribuye un título supuesto.

La metainformación se lee sin clave desde el renderer de metadatos de la página de la lista; es una mejora opcional y su ausencia conserva la etiqueta neutra. El editor contiene Intro para evitar que se propague al atajo general de sesión.

El acabado se revisó en las 16 combinaciones de tema, tamaño y estado; la matriz final coincide por SHA-256 con la revisada. La verificación de interacción, contraste, objetivos de 28 px, foco y movimiento reducido y los límites del ensayo offline se recogen en `verification/RESULTS.md`, sección «Controles de YouTube».

## Dial de duración — 17/10/2026

Modo Operate. La esfera existente se convierte en un control de manipulación directa, sin añadir botones ni color. En preparación, una vuelta representa 180 minutos: el arco muestra `minutos / 180` y el tirador hace visible la duración elegida. En sesión conserva el progreso transcurrido, el aspecto de pausa y la cuenta atrás anteriores.

- El anillo tiene una zona de agarre de 44 px centrada en su trazo. El cursor cambia de grab a grabbing; la cifra sigue disponible mediante doble clic y el dial tiene una única parada de teclado. No se selecciona texto ni se mueve la ventana desde el dial.
- El ángulo se integra entre muestras y se limita en cada movimiento a 5–180 minutos. No hay vuelta de 180 a 5 al cruzar las doce ni recorrido muerto al invertir en un tope. El arco y el punto siguen el ángulo continuo, sin transición durante el arrastre; la cifra usa pasos de cinco minutos. Al soltar se ajustan al paso en 200 ms, con `cubic-bezier(.2,.85,.25,1)`, sin rebote.
- La rueda suma deltas hasta 40 px, limita cada evento a un paso y reinicia el resto tras 180 ms de inactividad. El guardado se agrupa tras 350 ms; el teclado guarda al cambiar. Flechas: cinco minutos; Mayúsculas: uno; Inicio/Fin: 5/180. El clic háptico acompaña cada paso cambiado, con un acento en 25/45/60/90. El ajuste fino solo pulsa al alcanzar un múltiplo de cinco. La verificación silenciosa deshabilita el actuador nativo.
- «Terminas a las HH:MM» usa la hora local y el token `--muted`. Se superpone a la pista de edición dentro de su caja reservada, sin alterar la geometría; se desvanece en 150 ms. Tras teclado permanece 650 ms, tras rueda hasta el guardado y tras arrastre hasta soltar. `prefers-reduced-motion` elimina el movimiento del arco y del punto; `html.verify` elimina todas las animaciones.
- Intro (también Espacio) abre el editor anterior de 1–1440 minutos; conserva validación, Esc y ⌘↵. Un valor superior a 180 llena el arco; el próximo arrastre vuelve al rango físico. El slider anuncia el valor exacto en minutos. Su rango accesible habitual es 5–180 y se amplía temporalmente para incluir valores escritos menores o mayores; así `aria-valuenow` nunca queda fuera de su rango. El texto de ayuda describe ambos modos. Durante una sesión el contenedor vuelve a `role=timer` y sale de la secuencia Tab.

Las pruebas automáticas comprueban geometría, mensajes, estado, persistencia, interacción con eventos de página y capturas de WKWebView aislado. No comprueban la vibración real, el tacto del arrastre ni VoiceOver.

## Cronómetro — 18/10/2026

Modo Operate; se conserva el dial monocromo. «Temporizador · Cronómetro» usa
botones de texto de 11 px entre objetivo y esfera, `--fg` / `--muted`, sin
superficie permanente. El foco subraya la palabra con 1 px en `--fg`, sin caja.
Ambos botones se bloquean y el selector se oculta durante una sesión, también
pausada; reaparece al terminar. Su caja permanece estable para no mover el dial.

El cronómetro en preparación muestra `0:00` y «sin límite», sin tirador ni
edición. En marcha muestra M:SS y, desde una hora, H:MM:SS con un tamaño que
cabe en la esfera compacta. Un único trazo SVG completa una vuelta por hora y
reinicia sobre el track, sin acumular vueltas ni máscaras. Las horas completadas
forman una fila corta centrada justo encima de la cifra: se leen como un recuento,
sin confundirse con posiciones horarias del anillo. Los puntos de 2,4 unidades
SVG usan `--muted`, separados 8 unidades; la cabeza conserva `--fg`.

Se recuerda el modo y se mantiene aparte la duración del temporizador. Los
registros conservan el modo en los datos/exportación sin añadir etiquetas a
la lista. Cierre, nota, Deshacer, progreso y Calendario usan el mismo flujo,
incluidas las sesiones inferiores a un segundo. No hay alarma ni petición de
atención al terminar un cronómetro; el límite de seguridad registra exactamente
12 horas y su fecha de finalización real aunque el tick llegue tarde.

Cerrar la ventana, terminar la app o suspender el Mac pausa como el temporizador.
Un cierre inesperado recupera un cronómetro que estaba corriendo desde su marca
de tiempo persistida; una pausa permanece congelada. Los estados antiguos sin
modo mantienen la recuperación pausada y las reglas del temporizador.

## Reloj y controles táctiles — 21/10/2026

Esta revisión sustituye las decisiones visuales anteriores de aro plano, cifras uniformes y controles sin relieve. Dirección autorizada tras prototipo Monochrome: un objeto central de aluminio mecanizado, cristal oscuro con reflejo iridiscente localizado en el canto, cifras blancas sin segmentos apagados de fondo y botones negros con bisel; CTA blanco en oscuro. Fondo negro con degradado sobrio, sin paisajes, luces ambientales ni paneles añadidos. Se conserva una variante clara basada en los tokens existentes; no se fuerza la apariencia de macOS ni del notch.

La revisión previa fue dual e independiente (A: premium_reviewer, B: premium_builder), 31/40 en A y cero hallazgos del detector de fuente sobre `web/index.html` en B. El scan no midió píxeles ni el runtime WKWebView (sin CDP); no hubo overlay ni app visible. Decisiones posteriores del coordinador: conservar DOM accesible, progreso de sesión, editor real, hápticos, persistencia y recuperación de WebGL; mantener todo el comportamiento de negocio fuera del renderer.

El renderer es un módulo de presentación WebGL1 sin dependencias. Bisel, estrías y marcador giran, iluminación y lectura permanecen fijas. Gesto relativo: agarrar no cambia duración; reagarrar interrumpe el asentamiento desde el ángulo visible. Ajustes relativos hasta 1440 minutos; snap de 5, flechas Shift de 1 y Home/End de 5/180. Editor exacto 1–1440 dentro de la esfera; clic o dobleclic, Intro/Espacio, selección inicial, Enter/blur, Escape, flechas ±1/Shift±5 y CmdEnter conservan el flujo real. Los segundos son secundarios; 100:00 y 1440:00 siguen mostrando todos los minutos. Cronómetro conserva h:mm:ss y puntos de horas completas.

El progreso sigue los snapshots de sesión, con un trazo discreto dentro del cristal y estado explícito de pausa. El canvas es decorativo para accesibilidad; `#clock`, ARIA y controles permanecen en DOM. Si no hay WebGL o se pierde su contexto, aparece el reloj DOM y el editor sigue disponible; al restaurarse se reconstruye la presentación actual. Render bajo demanda, sin bucle en reposo; asentamiento de 130 ms con finalización acotada a 140 ms si una ventana oculta suspende RAF. El finalizador se cancela al reagarrar/perder contexto y nunca cambia minutos.

Botones: respuesta de press inmediata, con sombra y desplazamiento corto; CTA conserva contraste desde el primer frame, sin transición de transparente a claro. Reduced motion elimina desplazamiento y asentamiento. La composición mantiene tamaños 560×660 y 420×520, con separación mínima de 8 px entre CTA y control de audio; audio, historial y Calendario conservan sus controles y datos reales. No se añade el calendario ficticio del prototipo ni se modifica el notch.

Cierre de revisión nativa: el texto secundario claro pasa de `#6b6b6b` a `#616161` para conservar 4,92:1 en el extremo `#e5e5e5` del bisel (antes 4,23:1). Se comprueban ambos extremos de los degradados de controles y fondo. Criterio: `apple-hig-design-review/references/hig/accessibility.md`, «Vision», contraste mínimo de texto pequeño; `motion.md`, «Providing feedback», respuesta breve e interrumpible. Se mantiene la composición aprobada: un reloj protagonista y controles familiares; no se añaden adornos.

## Cristal suave e interacción de botones — 21/10/2026

Ángel elige «Cristal suave» del comparador y pide aplicar ideas de [7 Tiny Tricks That Make Buttons Feel Alive, Liam Hammett](https://www.youtube.com/watch?v=EimqTZUoS2E). Revisados los subtítulos originales y ejemplos visuales del vídeo: [compresión al pulsar, 1:00](https://www.youtube.com/watch?v=EimqTZUoS2E&t=60s), [hover, 1:18](https://www.youtube.com/watch?v=EimqTZUoS2E&t=78s), [estados, 3:39](https://www.youtube.com/watch?v=EimqTZUoS2E&t=219s). Esta decisión sustituye el bisel de los botones de la revisión anterior.

Cápsulas con degradado tenue y un único reflejo superior; sin borde doble ni sombra de botón elevado. Temporizador/cronómetro comparten una cápsula deslizante de 200 ms y dos áreas de clic iguales; el texto y `aria-pressed` cambian inmediatamente. CTA de alto contraste con contorno redondo. Se conservan tamaños y posiciones de la composición nativa. El acabado se dibuja en CSS y no se presenta como el material nativo Liquid Glass.

Del vídeo se aplica una compresión del 2 % al pulsar, con respuesta de 80 ms; un resalte tenue en hover y desplazamiento de 1 px del icono de reproducción; y ancho fijo de Pausar/Continuar para que cambiar de estado no mueva los controles. Se usan los estados reales existentes, sin esperas ni animaciones de carga ficticias. El movimiento reducido elimina compresión, deslizamiento y movimiento del icono, también al mantener pulsado. El foco de teclado conserva su contorno visible.

No se incorporan sonidos de clic a una aplicación de concentración ni vibración móvil a una interfaz de macOS. Los hápticos del dial siguen su implementación anterior. La fuente recomienda elegir las mejoras por contexto, sin aplicarlas todas a cada control (4:56).

## Apariencia elegible — 21/10/2026

Ángel confirma como referencia el diseño claro de la derecha de la entrega anterior y pide poder usarlo en claro y oscuro. Se conserva esa composición y se añade un selector compacto junto a Historial: Claro, Oscuro y Sistema. La preferencia `settings.appearance` se valida y guarda con el estado existente; los estados anteriores siguen el sistema hasta que el usuario elige.

El selector modifica `NSWindow.appearance`, por lo que la ventana y los controles de WebKit usan la misma apariencia. Se reutilizan los tokens y los media queries existentes, sin duplicar temas ni modificar la apariencia de macOS. La selección se restaura antes de cargar el contenido; cambiarla no inicia, pausa ni reinicia sesiones. El encabezado mantiene su comportamiento de concentración y no se oculta mientras el selector tiene foco.

## Próximo evento real — 21/10/2026

La nueva petición de Ángel incorpora el bloque de calendario del prototipo Monochrome (`/tmp/deep-work-monochrome-20261021/concept.html`, `plannedMinutes:90`, inicio ligado y alternativa libre). Se sustituye su contenido simulado por la primera cita con horario del calendario editable elegido en Historial: en curso o dentro de siete días. Se excluyen los eventos de día completo y los registros ya producidos por Deep Work. No se incorpora un organizador ni se crean ejemplos en el producto.

«Conectar» reutiliza la activación explícita existente y su permiso completo; las consultas posteriores nunca solicitan permiso. La tarjeta muestra título como texto, fecha y horario local, duración y alcance del cierre. Ofrece actualizar, estados desconectado/vacío/error y «Empezar». Cuando hay un evento, el botón habitual se llama «Empezar libre», conservando el objetivo que estuviera escrito. Se consulta de nuevo antes de iniciar: un cambio exige revisar la tarjeta; un evento borrado no inicia una sesión obsoleta.

«Empezar» inicia el temporizador real con el título y la duración completa prevista (redondeo al minuto superior, mínimo uno, máximo 1440); no modifica las preferencias libres ni escribe en Calendario. La sesión conserva una copia de las fechas y notas originales y la referencia al evento. Al terminar con Calendario activado se actualizan solo fechas y notas de esa ocurrencia, sin crear otra entrada ni cambiar título, URL, asistentes, ubicación o alarmas. Las notas conservan la planificación y añaden el tiempo efectivo. Deshacer el cierre o borrar su registro recupera las fechas y notas originales; deshacer ese borrado vuelve a aplicar los tiempos reales. La cola existente serializa las compensaciones y persiste reintentos. Si faltan el evento/calendario o hay cambios externos en los campos que se modificarían, se conserva el registro local pendiente sin sobrescribir ni duplicar el evento. Un destino previsto nunca se redirige al cambiar de calendario.

La tarjeta tiene jerarquía secundaria y el mismo vocabulario monocromo. Su espacio se reserva mientras la sesión está activa, con contenido invisible e inerte, para que el reloj no salte al empezar o pausar. Se ajustan las proporciones del reloj y las filas compactas para mantener los controles en 420×520 y 560×660. Se conserva el renderer, la apariencia elegida, el sonido y el notch. La verificación usa exclusivamente el backend de calendario simulado; no acredita permisos, recurrencias o sincronización Google reales.

## Reloj protagonista y bloques de foco — 21/10/2026

Dirección especificada por Ángel: se conserva el reloj de cristal suave y su renderer, y se retira la cabecera de evento. El total diario vive a la izquierda de la barra superior, con unidades explícitas; Historial y el menú de opciones están a la derecha. Apariencia conserva el selector y persistencia existentes dentro del menú, junto a Actualizar calendario y las clasificaciones manuales por evento/serie/título.

El objetivo es un campo visible de fondo sutil. El modo permanece secundario. Una fila compacta sobre el dial muestra únicamente un foco en curso o que empieza dentro de diez minutos; permite descartarlo durante esta ejecución. El título y los minutos restantes preparan el temporizador sin alterar las preferencias libres. Un único CTA inicia el bloque ligado; sin foco dice Empezar. El efecto de actualizar el evento y restaurarlo con Deshacer se explica en el tooltip. Una reunión que solapa la duración elegida o el bloque de foco muestra un aviso bajo el dial y ofrece dejar cinco minutos de margen; con menos de cinco minutos solo informa. Los presets 25/50/90 y Editar minutos reutilizan el editor y las reglas de duración, y se ocultan en cronómetro. Su fila conserva altura al iniciar para mantener el centro del reloj. Durante un solape, el aviso tiene su propia fila; los presets y Editar minutos siguen disponibles en Temporizador. Elegir una duración propia conserva el vínculo con el evento y lo explica en el tooltip del chip. El control de música une reproducción y opciones en un botón dividido.

Se reutilizan renderer, campo, selector, flujo de sesión/calendario/Deshacer, tokens y variantes de controles. Nuevas piezas de responsabilidad acotada: chip de foco, aviso de solape y menú de opciones. No se añaden dependencias ni una dirección visual nueva. Fuente visual: captura WKWebView de la ronda anterior y brief completo de Ángel; no se necesitan alternativas ni nuevas referencias externas. Verificación de esta revisión y límites en RESULTS.md.


### Correcciones de la ronda 2

El chip evita repetir el objetivo: «🎯 Bloque del calendario» cuando coincide con el título; el título del evento cuando el usuario escribe otro objetivo. Se ajusta al contenido, centrado sobre el dial y limitado a unos 300 px (260 en compacto). El campo trunca con elipsis al perder foco. Sin foco de calendario, su fila desaparece; en Cronómetro desaparece también la fila vacía de duraciones. Al iniciar/pausar se conserva la geometría con contenido contextual invisible e inerte.

La llegada de un foco no cambia Cronómetro: el selector, ARIA y las cifras conservan ese modo; Empezar bloque inicia un Temporizador ligado y refleja su modo inmediatamente. La llegada, expiración y descarte actualizan los controles completos. Un cambio de título de la misma ocurrencia actualiza únicamente el objetivo todavía sin editar. Los overrides usan calendario e identidad estable (serie, externalID o evento); título solo sin ninguna identidad.

El aviso cuenta minutos completos hacia abajo y descuenta cinco: «en 44 min · Ajustar a 39». Música en silencio sigue siendo un control legible y abre la elección de fuentes; el chevron conserva su acceso propio. Se conservan tokens y familia de cristal, con capturas separadas de reposo y foco de teclado. Fuente de esta corrección: revisión de Astra y decisiones explícitas del coordinador, sin reabrir la dirección visual.


## Totales diarios y edición directa — 21/10/2026

Modo Operate, dos cambios acotados aprobados por Ángel. El gráfico existente de
siete días muestra el tiempo efectivo de cada fecha bajo su inicial, incluidos
«0 min» en días vacíos. Reutiliza el formato de duración del historial, cifras
tabulares y color heredado; no añade tarjetas, selectores ni paradas Tab a datos
estáticos. Las barras anuncian fecha local completa y total. Las cifras incluyen
todos los registros, aunque la lista esté paginada, y cambian con borrar/deshacer.

La edición de duración conserva los segmentos y las unidades MIN/SEG del reloj.
El input nativo mantiene edición, selección, teclado y accesibilidad; el renderer
pinta su borrador, selección y cursor en el mismo cristal. No cambia el estado
persistido hasta confirmar. Se conservan 1–1440 minutos, segundos fijos, Intro,
Escape, blur y flechas, y el bloqueo durante sesión o preparación en Cronómetro.
Sin WebGL se conserva el editor DOM legible. No se añaden dependencias ni un
segundo sistema de estado.

Referencias de esta revisión: dos capturas proporcionadas por Ángel (editor fino
con subrayado que se sustituye y reloj de segmentos que se conserva), más las
capturas WKWebView existentes. Totales visibles en el gráfico elegidos explícitamente
por el usuario. Las evidencias nuevas y límites están en verification/RESULTS.md.


## Tiempo por objetivo — 22/10/2026

Modo Operate; ampliación acotada según el brief de Ángel. Historial conserva el
gráfico semanal y añade «Por objetivo» antes de Sesiones: Hoy, Semana (los últimos
 siete días incluido hoy) y 30 días. La elección se guarda en los ajustes. Solo
 cuenta tiempo efectivo guardado, por fecha local de cierre, igual que el gráfico;
 no se reparte artificialmente una sesión entre días ni se suma la sesión activa.
 El objetivo es la copia guardada al trabajar, también para bloques de Calendario.
 Se unifican espacios y mayúsculas, conservando el primer nombre encontrado;
 el vacío se llama «Sin objetivo». Seis filas por tiempo y «Otros (n)» desplegable
 con total y porcentaje conjunto; dentro aparecen los objetivos restantes.

Se reutilizan tokens de tema, tipografía del sistema, cifras tabulares, controles
 segmentados y details nativo. Barras de 2 px secundarias, nombres con elipsis y
 title completo, duración con unidades y porcentaje del total guardado del periodo.
 Estado vacío en texto, sin tarjetas ni nuevos colores. La vista de sesión y el
 reloj conservan su composición. Fuente: brief completo y capturas WKWebView
 existentes; no hay decisiones visuales abiertas que exijan nuevas alternativas.


### Lectura principal del gráfico — ampliación del 22/10/2026

Sustituye los totales diarios estáticos del 21/10: una sola cifra grande muestra
 el total de siete días. Hover o foco de cada barra cambia esa cifra y la etiqueta
 al día local; salir restaura la semana (o el día que aún tiene foco). Sin title
 nativo ni números junto a las iniciales. Barras con botones nativos, Tab,
 flechas, Inicio/Fin y Escape; aria-live polite y atómico en la lectura principal.
 La caja ocupa todo el ancho y mantiene altura y cifras tabulares. El cambio de
 tiempo usa opacidad breve sin desplazamiento, omitida con movimiento reducido.
 «Por objetivo» permanece debajo, en tipografía secundaria. No se añaden métricas.

## Tipos de trabajo — 22/10/2026

Modo Operate; ampliación según el brief aprobado del coordinador. Profundo y
Superficial comparten un catálogo de ID, etiqueta y token de color. El selector
discreto ocupa la misma fila que Temporizador/Cronómetro, sin añadir altura al
reloj. Recuerda la elección; los bloques de foco del calendario inician Profundo
sin modificar la clasificación foco/reunión ni la preferencia manual. En marcha,
la etiqueta del dial incluye el tipo; «Editar sesión» en la confirmación permite
corregirlo junto a la nota. El historial ofrece la misma corrección con select
nativo, guardado confirmado y rollback ante error.

Hoy prioriza tiempo profundo y presenta el total en una segunda línea secundaria
para conservar el ancho compacto. La meta sigue contando solo profundo. Historial
mantiene una sola cifra principal: total de siete días, o del día en hover/foco,
con desglose por tipo debajo y barras apiladas (profundo sólido, superficial
atenuado). Por objetivo conserva la agrupación y añade desglose por tipo a cada
fila. Se reutilizan controles, tokens, disclosures y navegación existentes.
Los registros sin tipo se interpretan como Profundo sin reescribirlos. Se conserva
la fecha local de cierre como día de imputación y todo el activo pertenece a hoy.


## Biblioteca de música — 22/10/2026

Modo Operate; ampliación del panel existente según la especificación de Ángel.
Se conservan fuentes, volumen, pausa y controles del reproductor. YouTube presenta
un único campo multilínea para pegar vídeos o listas; Añadir e Intro guardan sin
cambiar la reproducción. Los enlaces repetidos/no reconocidos reciben un recuento
breve. La lista guardada tiene scroll interno (156 px, 100 px en compacto), título
truncado con texto completo en title, tipo y estado activo Reproduciendo/En pausa.
Seleccionar conserva la pausa y valida antes de reemplazar; errores de carga dejan
la fuente actual. Renombrar es inline con Intro/Escape y foco devuelto; Eliminar
reutiliza Deshacer de ocho segundos. El vacío explica cómo empezar.

Se reutilizan tokens claro/oscuro, controles compactos, foco y radiogroup de fuentes.
No hay dependencias nuevas ni expansión de playlists. El título procede del
reproductor cuando está disponible; el nombre manual tiene prioridad. El panel
completo sigue acotado al viewport. Fuente visual: DESIGN vigente, captura aislada
previa del panel y brief completo; no se abren decisiones de identidad visual.

Acabado de la biblioteca: acciones por fila dentro de Más (details nativo),
regreso del foco a ese summary tras editar, y reproducción/aleatorio en una fila.
Sin biblioteca ni reproducción se ocultan esos controles; el vacío queda breve.
Durante un renombrado se bloquean otras acciones de la lista para conservar un
único borrador; un nombre vacío conserva el editor y anuncia invalidez nativa.

Las actualizaciones de reproducción o metadatos conservan las filas, el menú
abierto y el foco. El borrador y su selección de texto no se sustituyen durante
una actualización; guardar o cancelar devuelve foco al mismo control Más.
La separación de estilos de biblioteca conserva la composición y tokens vigentes.


## Sincronización de Calendario F1 — 23/10/2026

Modo Operate, ampliación mínima del menú existente. «Calendarios visibles» usa
checkboxes nativos etiquetados con calendario y fuente; «Guardar sesiones en»
conserva el selector de destino del historial. Los calendarios de solo lectura
solo se ofrecen como visibles. La lista vacía es una elección válida.
El menú muestra estado secundario: Actualizando, última relectura o error; el
botón de actualizar se deshabilita durante la lectura. Se conservan controles,
fuentes, tokens y scroll del menú, sin una ventana nueva. Actualizaciones sin
cambios conservan nodos/foco y no renderizan Sesión durante una sesión activa.

## Tramos de Calendario F2 — 23/10/2026

Se conserva la composición y geometría aprobada. Preparación congela el contexto
al trabajar para que la exclusión del evento propio escrito en directo no mueva
el dial al pausar. El tooltip explica que el primer tramo actualiza el evento
en directo y que Deshacer el cierre conserva los tramos. Historial mantiene una
sola sesión y sus controles. Esta decisión sustituye el borrado compensatorio
de Undo finish y la recuperación en marcha del cronómetro: con tramos se recupera
pausado en el último checkpoint. Borrar desde Historial sí restaura el plan y
elimina los tramos creados; su Undo los recrea.

## Agenda F3 — 23/10/2026 (vigente)

Modo Operate; conserva monocromo, cristal suave y reloj protagonista. Agenda es
un disclosure secundario bajo los controles, con resumen a una línea y ⌘J. Al
abrir, un panel anclado sobre esa línea muestra hoy/mañana, máximo 340 px con
scroll, agrupación por día, horas tabulares, título truncado, select nativo de
serie y «Empezar este bloque». Escape cierra y devuelve foco al resumen. La
consulta independiente usa todos los calendarios visibles; no usa `upcoming.event`
nativo. Durante sesión los inicios se deshabilitan con explicación visible.

Sustituye los dos ejes históricos: un único ajuste de serie Profundo (defecto),
Superficial u Ocultar en Deep Work. Ocultar no borra del calendario; puede revertirse
en las opciones existentes, donde siguen apareciendo los eventos ocultos. Valores
antiguos `focus` y `meeting` se leen como profundo y superficial respectivamente,
conservando claves/valores hasta una elección explícita. Foco/reunión se deriva
del evento; iniciar respeta el tipo de la serie sin cambiar la preferencia libre.

El solape reutiliza «Ajustar» con cinco minutos de margen y considera el siguiente
evento visible, también un bloque propio. «Mover el siguiente…» es secundaria,
solo para evento propio editable sin invitados. Confirmación inline indica horario
y «Solo esta ocurrencia», con foco en confirmar, Cancelar y Escape. Deshacer dura
ocho segundos y vuelve a comparar la versión movida antes de restaurarla. Avisos
polite, controles nativos y foco visible conservan teclado sin activar ventanas.
El estado de sincronización está siempre junto al resumen, fuera de ⋯; conflictos
y falta de permiso se muestran sin colores de alarma ni avisos repetidos.

Sustituye las afirmaciones anteriores de reescritura incondicional: solo se
reescribe el plan propio sin invitados; en otro caso se crea un tramo separado.
Desde el 23/11/2026 un bloque empezado en el organizador vuelve a reescribirse así
(antes cada tramo iba siempre aparte y el bloque quedaba entero): la pausa se ve en
Google como el final del bloque, y el planificador la dibuja como hueco. Un bloque
recurrente o con invitados sigue con tramos separados.
La consulta F3 y su revisión pertenecen a Calendario, independientes de la
preparación. La pestaña día/semana y resolución explícita de conflictos son F4.


## Calendario F4 — 23/10/2026 (vigente)

Modo Operate dentro de la identidad existente, según las decisiones confirmadas
por Ángel. Sesión · Historial · Calendario forman un selector permanente con
⌘1/⌘2/⌘3. El reloj conserva su composición; fuera de Sesión, un mini-reloj siempre
visible muestra el activo y vuelve a Pausar. La ventana nunca cambia de tamaño
por navegación. Día se presenta a cualquier ancho; Semana se ofrece únicamente
con 720 px disponibles en la pestaña. El marco aprovecha el ancho existente.

La rejilla plana tiene horas tabulares, scroll interno y listas semánticas por día.
Profundo se rellena y Superficial usa contorno; Oculto aparece atenuado con borde
discontinuo. Los invitados/ajenos conservan botón informativo y explicación de
solo lectura, sin asas. El cristal suave se limita al selector y los controles,
reutilizando los tokens claros/oscuros. Los eventos solapados comparten columnas.
La agenda de ⌘J pasa a flujo con scroll: no flota sobre el dial. Se unifican las
reglas duplicadas de sus filas conservando las dos líneas de F3.

Anterior/Hoy/Siguiente, Nuevo bloque y Deshacer están en la cabecera. Doble clic
o arrastre en hueco prepara un bloque; arrastrar mueve y las asas ajustan los
extremos con pasos de cinco minutos; en Semana también se mueve entre días. ⌥↑/↓ mueve quince minutos; ⇧⌥↑/↓ ajusta el
final. Intro abre el popover y Supr pide confirmación. El editor usa campos nativos,
Escape/cierre ligero y retorno de foco; los resultados se anuncian con aria-live.
Una recurrencia siempre abre el editor antes de escribir, con Solo este como único alcance. Los cambios de serie y el borrado recurrente
se indican brevemente como tareas de Calendario de macOS, sin abrirlo. ⌘Z y Edición → Deshacer
revierten la última edición sin interceptar el deshacer de texto dentro de un campo.
El recibo de Deshacer dura hasta la siguiente edición o cierre de la app.

Calendarios visibles y clasificación de series se trasladan al popover Calendarios
de la pestaña; el destino configurado sigue siendo el de los eventos nuevos.
El popover del evento también clasifica la serie e inicia el bloque mediante la
revalidación de F3. La barra de sincronización/permiso y el conflicto están fuera
de los popovers. Resolver exige Mantener lo del Calendario o Aplicar lo de Deep Work;
esta última acción relee la versión antes de aplicar la intención conservada.

Los tramos abiertos no se editan. Editar un tramo cerrado es una intención sobre
su Sesión; renombrar modifica el objetivo de esa sesión. Ampliar su intervalo no
suma tiempo efectivo, acortarlo solo lo limita. Borrar conserva el índice del
marcador como tombstone y Deshacer recupera el tramo. Nunca se envían estos cambios
por el CRUD genérico de eventos. Las sesiones antiguas sin tramos conservan su
historial y no se expanden artificialmente para ofrecer edición.


## Selección de tipo antes de empezar — 23/10/2026

Corrección local en modo Operate: Profundo/Superficial permanece seleccionable
antes de empezar, también con un bloque de calendario preparado y con duración
personalizada o Cronómetro. En ese contexto representa y clasifica la serie del
bloque, igual que Agenda/Calendario; el tooltip lo explica. Iniciar conserva el
vínculo y usa la clasificación seleccionada. Sin plan, conserva la preferencia
libre. En marcha sigue bloqueado. Sin cambios de geometría, estilos ni tokens.

## Notch sin arco — CPU, 23/10/2026

Elección explícita de Ángel: priorizar el mínimo consumo aunque desaparezca el
arco. Se retira Dial y su interpolación, conservando reloj, modos, pausa/reanudación,
fuente, pista, volumen y controles de sesión/música. En recogido solo se extiende
el reloj a la derecha del notch físico; se elimina el ala izquierda que alojaba
el dial, manteniendo exactamente el anclaje del reloj. Sin notch físico, el reloj
queda centrado. En expandido se conserva la posición del tiempo y de los controles,
sin añadir decoración ni una nueva composición. Check de fin, hover, expansión y
reducir movimiento mantienen su comportamiento. El progreso sigue en el espejo
para los consumidores de verificación, sin invalidar la vista a cada entrega.

Fuente: decisión del usuario y comparación de código nativo offscreen con igual
carga; no nuevas referencias externas. Las medidas y sus límites están en
build/cpu-20261023/no-arc/ y verification/RESULTS.md. No equivalen a ahorro medido
en la app instalada ni acreditan la animación real de una ventana visible.

## Plan y registro — Impulso integrado, 24/10/2026

Ángel acepta separar planificación, tiempo real y cumplimiento, sin puntos ni
premios. Eligió Impulso, con la corrección explícita de integrarlo en la identidad
actual: conservar fondos claro/oscuro, tipografía del sistema, reloj y controles
de cristal suave. El lima se reserva al avance y la confirmación de cumplimiento;
el cierre puede usar un check y una celebración breve, sin animación permanente.
Esta dirección sustituye el ciruela/lavanda de los prototipos exploratorios.

Composición aprobada tras `build/design-day-integrated/prototype.html`. La
implementación reutiliza encabezado, selector, herramientas y tokens actuales;
Día añade columnas Previsto/Realizado. El cierre opcional permanece accesible
mientras se desplaza la agenda, en 560×660 y 420×520. Semana conserva su lectura
combinada. El selector del plan ofrece Prioridad del día y objetivo opcional,
guardados solo en Deep Work. El resultado se elige en el panel fijo, con vuelta
a Por revisar; no hay un modal de cierre ni una valoración obligatoria.

El lima pertenece a avance y confirmación: botones normales hasta completar,
check y texto de éxito al confirmar persistencia. Una celebración de 550 ms
acompaña el cambio explícito a Completado y omite partículas con movimiento
reducido. Sin puntos, sonidos, animaciones de reposo ni cambios en el notch.
Las alturas de agenda siguen intervalos reales; el tiempo efectivo se etiqueta
aparte porque un intervalo puede incluir pausas breves. Los planes se conservan
en las sesiones nuevas; los antiguos mantienen sus referencias y restauraciones.


### Creación visible por intervalo, 24/10/2026

Corrección solicitada por Ángel: en Previsto, un clic abre un borrador de
30 minutos; arrastrar dibuja desde el primer momento la extensión exacta,
con inicio, final y duración. Se puede seleccionar hacia arriba o abajo,
en pasos de cinco minutos. El contorno permanece al abrir el editor y sigue
los cambios de horario; cancelar lo elimina, Guardar crea el evento. Realizado
conserva su función de registro de trabajo y no crea planes desde un hueco.

Se reutilizan rejilla, editor y tokens actuales. El borrador usa fondo neutro
y borde discontinuo, sin apropiarse del lima de cumplimiento. Semana utiliza
el mismo gesto en cada día. El editor incluye un resumen legible del intervalo
en tamaños normales y compactos; teclado, cierre y permisos existentes siguen
siendo los del editor. No hay nueva biblioteca ni cambio de persistencia.

Referencia de interacción: ayuda oficial de Google Calendar,
https://support.google.com/calendar/answer/72143?hl=en&co=GENIE.Platform%3DDesktop
(clic en un hueco y arrastre para ampliar). Se inspeccionaron capturas públicas
guardadas en build/calendar-drag-reference/ para la relación visual entre bloque
y editor. El navegador no permitió abrir una sesión de Google Calendar; las
capturas históricas no acreditan su interfaz actual en vivo.


### Orientación por hora actual, 24/10/2026

Petición de Ángel: localizar la hora actual dentro de Calendario. Se reutiliza
la geometría de 64 px/h y el primer plano semántico: línea de un píxel, punto
y etiqueta «Ahora · HH:mm» sobre el día local actual, cruzando ambas columnas
en Día y solo el día correspondiente en Semana. No usa lima de cumplimiento,
no captura puntero ni modifica eventos. Cerca de medianoche la etiqueta se
coloca bajo la línea para respetar el encabezado.

Hoy abre cerca de la hora actual (una hora de contexto previo, limitada por el
scroll disponible); el botón Hoy vuelve a esa posición. Navegar a otro día
conserva el inicio habitual a las 08:00. Las actualizaciones del reloj no
reposicionan el scroll manual. La marca se actualiza por minuto dentro del
render existente, sin añadir temporizadores ni persistencia. Se conserva el
editor, rejilla, componentes y paleta aprobados. Referencia: patrón de orientación
temporal solicitado y calendario existente; no una nueva dirección visual.


## Fluidez Swift — 25/10/2026

Modo Operate; refinamiento autorizado de la composición monocroma/cristal vigente,
tras reproducir bloqueos de varios segundos. El stack real es AppKit/Metal; la
descripción web de PRODUCT es histórica y no se ha migrado en esta tarea.

- Respuesta de press inmediata mediante el estado nativo de los botones existentes,
  con tinte neutro del 10 %, sin esperar una animación ni anticipar persistencia.
- Temporizador/Cronómetro conserva una sola cápsula: 200 ms, ease-out, retarget desde
  la posición de presentación al invertir. Texto, valor accesible y estado final
  reflejan solo la configuración confirmada. El hit region y el foco no se mueven.
- Pestañas: entrada de opacidad de 120 ms; Música: 140 ms al mostrar y 100 ms al
  cerrar. Reabrir reemplaza el cierre pendiente; el panel que sale deja de capturar
  clics inmediatamente y devuelve foco. No se bloquean comandos durante un fade.
- Reduce Motion elimina deslizamiento/fades y mantiene selección/press/foco. No hay
  animaciones de reposo, entradas de filas ni celebraciones nuevas. Agenda conserva
  su flujo y scroll; el dial conserva el asentamiento acotado de 130 ms existente.
- Historial y Calendario conservan nodos sin cambios, foco y scroll durante refresh.
  Cambios reales de registro/evento se reflejan; las pantallas ocultas no reconstruyen
  listas por una selección de modo. El editor conserva borrador y selección nativos.

Familias reutilizadas: SessionButton, ShellButton, SoundButton, CalendarButton y
HistoryButton. Pieza nueva: SessionModeHighlight, exclusivamente visual, sin eventos
ni estado de negocio. Shell posee fades, dismiss y foco del panel.

Fuentes: decisiones anteriores de DESIGN (Cristal suave), brief y aprobación
expresa de Astra transmitida por Ángel; Impeccable animate/polish/craft-floor y HIG
local motion › Providing feedback, buttons › Best practices, focus-and-selection ›
Best practices, feedback, accessibility, layout, typography, color y macOS.

Verificación: copia ad-hoc aislada, ventana no activante, cuatro variantes y
eventos locales. Capturas solo de su windowID y secuencia de posiciones de Core
Animation con CADisplayLink; sin captura de escritorio, input global ni datos
personales. Los callbacks no prueban por sí solos frames GPU presentados ni 60 fps.
Medidas, límites, incidencias y recibo en B3-LATENCY-REGRESSION y RESULTS.

### Edición y foco Swift — corrección del vídeo, 25/10/2026

Modo Operate; conserva composición y materiales del dial. El objetivo y la nota
usan celdas de texto editables y seleccionables. El objetivo conserva entrada,
selección y foco nativos durante actualizaciones, con contorno y selección neutros.
Música devuelve un foco monocromo visible al cerrar. El editor de minutos mantiene
el teclado y la selección dibujada dentro del dial, sin un segundo recuadro nativo
azul encima de las cifras. El clic en el aro conserva el primer responder para
las flechas y oculta solo el indicador exterior de teclado; usar teclado vuelve
a mostrarlo. No se retira el aro físico ni se alteran los materiales Metal.

Fuente: vídeo y transcripción completos proporcionados por Ángel (0–79,497 s),
DESIGN vigente, Impeccable Operate/craft-floor/animate/polish y HIG local
focus-and-selection › Best practices, text-fields › Best practices,
playing-haptics › Desktop (macOS), motion › Providing feedback y accessibility.
Es una restauración del comportamiento solicitado, sin dirección estética nueva.
Los callbacks hápticos verificados con dobles no acreditan vibración física;
la aceptación del trackpad y del recorrido personal sigue tras la instalación
coordinada. No se añaden animaciones ni se cambian Reduce Motion/retargeting.

### Vídeo 15:34 y notch — dirección vigente, 25/10/2026

Modo Operate, refinamiento autorizado de la identidad monocroma AppKit/Metal.
Sesión conserva objetivo y reloj, sin Agenda duplicada. Ambos selectores usan
la misma cápsula sobre toda la mitad; scroll no edita minutos. Calendario prioriza
la rejilla: secundarios en menú, undo contextual, categoría y resultado en detalle
modal. Previsto/Realizado se relacionan por identidad, conservando sus tiempos.
Historial muestra resumen y filas con detalle, sin agrupación Por objetivo.
El notch recupera el resorte original de `native/Notch/notch.swift`:
SwiftUI Spring response 0.46, dampingRatio 0.8 para apertura/cierre; cambios de fase usan 0.5/0.6 como el original. Reduce Motion es inmediato. Un destino idéntico no reinicia
la transición y reabrir cancela el cierre anterior. Sin cambios a su geometría.
Fuente: vídeo nuevo completo de 450,667 s, decisiones autorizadas del coordinador
y petición R34 de Ángel. Evidencia, conservación y límites físicos en
`docs/ARCHITECTURE.md`.

### Vídeo 19:45 — interacción y claridad, 25/10/2026

Refinamiento autorizado en modo Operate. Los selectores conservan una sola cápsula:
la presión del destino no dibuja otra superficie. Empezar se comprime un 2 % y
baja un punto mientras se pulsa; arrastrar fuera cancela, y Reduce Motion conserva
el tinte sin desplazamiento. No se espera al feedback para ejecutar la acción.
Música reutiliza sus controles en un panel de 320 puntos: Fuente, Biblioteca y
reproducción separadas; reproducción/pausa interior, acciones de recuperación en
su propia fila y biblioteca con scroll. Sus huecos interiores no cierran el panel.
Calendario conserva edición y selección nativas con foco/selección monocromos,
actualizados también al cambiar tema sin abandonar el campo; la tarjeta usa solo
su indicador de foco dibujado. Fuente: vídeo completo de 128,05 s, ASR local y
contraste del coordinador; sin nueva dirección visual ni cambios de motores.


### Música y lectura activa — rediseño del 25/10/2026

Modo Operate, dirección aprobada por el coordinador tras las tres capturas de
Ángel. Sustituye la organización anterior del panel, conservando monocromo,
AppKit, SF y cristal suave. Sonido ocupa como máximo 352 pt: cuatro fuentes
legibles, Ruido con Marrón/Rosa/Blanco contextual y último subtipo conservado al
cambiar de fuente. La escucha precede a la biblioteca: título real en dos líneas,
play/pausa de alto contraste, estado confirmado, transporte y volumen. Elegir
YouTube sin conectar no convierte el último audio local en reproducción YouTube;
se identifica como último audio en pausa. Carga y fallo conservan recuperación.

Añadir… despliega el campo multilínea; Cancelar cierra el editor conservando su
borrador. Las filas usan dos líneas de título, estado y un único símbolo SF
ellipsis con tinte por tema; dentro están renombrar, eliminar y el enlace exacto
seleccionable. Los nombres ausentes son Lista/Vídeo guardado y su posición,
sin atribuir metadatos; URL e ID no dominan la lista. «Seguir sonando al pausar la sesión» es una casilla en línea (sin «Opciones»), sin mover el anclaje ni el foco. La biblioteca conserva scroll propio;
la combinación excepcional de editor/opciones/recuperación dispone además de
scroll nativo acotado al viewport. No se amplía la ventana.

El reloj conserva aro, marca de duración, gestos y puntos de horas. Se retiran
solo el arco de progreso interior y el punto de marcha de la textura. El estado
y el tipo activo se componen en dos niveles de 11 pt dentro de una circunferencia
inscrita en el cristal inclinado, con margen lateral adicional de 8 pt por lado.
Pausar/Continuar y las acciones dibujadas conservan press y contorno monocromo;
se desactiva únicamente su foco nativo duplicado. Los campos siguen editables y
seleccionables, con selección y cursor neutros en Música.

### Sonido anclado a Música — 25/10/2026

El panel ya no flota sobre el Shell: es un popover que crece hacia arriba desde el
botón Música (borde inferior fijo, flecha de 16×8 centrada en el botón) y su altura
es la del contenido, siempre bajo la cabecera de Sesión/Historial/Calendario, que
nunca cubre. Silencio muestra solo el selector de fuente: sin título, estado,
volumen ni controles deshabilitados que simulen contenido. Cada fuente compone su
propia pila: Ruido (subtipo), Música (pista, transporte, volumen y casilla) y
YouTube (escucha, biblioteca y añadir progresivo). Anterior/Siguiente son símbolos
SF con tooltip y etiqueta accesible; el título de fila mide una o dos líneas. Sin
sombra: contorno separador y relleno plano de tema. Escape, clic fuera y retorno
del foco a Música siguen en el Shell; los clics interiores no cierran.

Fuentes: capturas originales y revisión de renders AppKit/Metal ocultos del
coordinador; Impeccable new-work/Operate, craft-floor, critique, audit native y
polish. Sin referencias externas nuevas, detector web ni dependencias. No modifica
motores, reglas de tiempo, persistencia, notch ni otras pantallas. La evidencia
sintética y sus límites se registran en RESULTS; no acredita aceptación personal.

## Acceso a Calendario y retirada de solapes — 25/10/2026

Modo Operate; dirección explícita del encargo, sin rediseño global. El menú
«Opciones» de cualquier pestaña y Deep Work → Calendario… (⌘,) abren el editor
nativo existente. Historial enlaza al mismo panel. Se reutilizan CalendarStyle,
CalendarButton, checkbox y selector nativos: conexión/permiso reales, activación,
destino editable y visibles de lectura independientes. Abrir no solicita permiso;
«Solicitar acceso» lo pide por gesto y «Actualizar» reconsulta tras cambios externos.
Guardar confirma persistencia antes de cerrar; error conserva borrador y panel.

Por petición posterior de Ángel se retira entero el contexto de solape de Sesión:
«Antes de… · margen 5 min», «Usar…» y «Mover siguiente», sin reemplazo ni espacio
reservado. Se conserva el enlace a un bloque preparado y Deshacer de un movimiento
ya iniciado. Las reglas de inicio y seguridad de Calendario siguen vigentes.
El check final del notch confirma brevemente el guardado durante ocho segundos;
después se oculta sin interacción y no reaparece por hover/refresco. El resorte,
velocidad y tratamiento de Reduce Motion aprobados permanecen intactos.

## Rediseño nativo basado en Mobbin — 26/10/2026

Evolución aprobada: se conserva el monocromo, cristal suave y dial Metal. Fuentes
contrastadas y límites en `docs/design-research/2026-10-26-sol-mobbin.md` y
`2026-10-26-sol-calendario.md` (once referencias). La maqueta HTML anterior es
solo una propuesta; la entrega se revisa sobre renders AppKit ocultos.

- Sonido: pista común para cuatro fuentes; ruido en tres filas con check.
  Estado confirmado y Reproducir/Pausar forman la primera zona; volumen con
  porcentaje tabular y slider ancho. SoundSwitch sustituye la casilla anterior,
  reserva espacio para texto adaptable y expone ON/OFF. Se conservan los 352 pt,
  el anclaje inferior, la biblioteca y los estados de recuperación.
- Sesión: fullscreen real permite un dial de hasta 520 pt dentro del espacio útil.
  La resolución Metal sigue el tamaño y la escala de pantalla; cambiar el tamaño
  durante una sesión no conserva una dimensión obsoleta. El objetivo activo es
  texto de lectura, sin apariencia de campo deshabilitado. La pila activa reserva
  solo objetivo, reloj y acciones; Pausar/Continuar y Terminar siguen visibles.
  No hay autoocultación por inactividad ni cambios del reloj o del notch.
- Calendario: Día centra la rejilla con máximo de 1000 pt; Semana conserva el
  umbral real de 740 pt. La cabecera usa dos filas por debajo de 480 pt. Hora,
  selección, arrastre y desplazamiento comparten 64 pt/h. Los planes son suaves
  y el trabajo profundo registrado tiene mayor contraste; el tiempo efectivo
  y las columnas explican la diferencia sin depender solo del color.
- Todo el día: solo la bandera allDay lleva un evento a la franja fija. No se
  reinterpretan eventos largos. Dos filas iniciales, expansión y scroll interior
  cuando hace falta; título completo y fechas en tooltip/etiqueta accesible.
  El final exclusivo limita las fechas cubiertas. Cancelados/rechazados quedan
  fuera de la franja. Es información de solo lectura, sin nuevas escrituras.
- Editor: misma tarjeta de 340 pt junto al fragmento visible del bloque; fallback
  contenido en el calendario. Altura por campos, scroll interior y acciones fijas.
  Plan, registro y manual conservan sus reglas distintas. Esc/Cancelar descartan
  el borrador; clic exterior no lo descarta. Foco de vuelta por identidad. Un
  guardado externo parcial conserva la versión confirmada y permite reintentar
  los metadatos locales pendientes, sin prometer atomicidad entre proveedores.

Las familias existentes se reutilizan; CalendarAllDayView es la única superficie
nueva, con estado de expansión puramente visual. No hay dependencias ni API pública
nuevas. Historial conserva sus datos y presentación: no se añaden métricas o vistas
ajenas a las cuatro prioridades de este encargo. La prueba de fullscreen inyecta
la señal de NSWindow sin abrir Spaces visibles; no acredita una transición humana.

## Música durante la sesión — 26/10/2026

Petición de Ángel para ventana y notch; refinamiento Operate del patrón actual.
El menú nativo del notch incluye vídeos/listas guardados, selección confirmada
y «Cambiar o añadir música…», que abre el mismo panel de Música. No se añade
otro editor ni se cambia la geometría del notch. Abrir conserva la reproducción;
elegir una entrada conserva la pausa y usa la validación del reproductor existente.
En la ventana, Añadir revela el campo dentro del scroll; un guardado correcto
cierra ese campo y muestra/enfoca la entrada nueva. Error conserva el borrador.
Reloj, tipo y sesión siguen independientes. Fuente: controles y renders AppKit
vigentes y petición explícita del usuario; sin nueva dirección visual.

## Ejecutar y revisar el plan — 03/11/2026

Dirección aprobada por Ángel en la conversación de integración del calendario:
se conservan las dos columnas y la identidad AppKit monocroma. Un clic selecciona
el bloque y resalta su correspondencia. Clic, Intro o Espacio abren un panel
flotante anclado al bloque con horario, `Empezar «nombre»` y «Editar bloque»;
Realizado ofrece «Editar trabajo». Doble clic abre directamente el editor. Realizado
prioriza el nombre y conserva horas y minutos efectivos. Resumen del día ocupa la
misma zona desplazable y permite corregir resultados y vínculos sin alterar tiempo.

Se reutilizan CalendarButton, SessionButton, los controles nativos y sus estilos.
CalendarStartChoice protege una decisión de duración; CalendarDaySummary presenta
la revisión; SessionExtensionView permite continuar trabajo ya guardado. Son piezas
de presentación sin dueño de persistencia. No hay nueva dependencia ni rediseño.
La elección ante solape mantiene el plan y explica que el límite incluye pausas.
La ampliación informa de coincidencias y espera una segunda acción para confirmarlas.
La espera queda fuera del reloj. Listo conserva el cierre; no hay pregunta de
cumplimiento obligatoria. Ventanas compacta 420×520 y normal 560×660, más 740 pt;
no se declara soporte móvil para esta app macOS. Fuente: captura del usuario,
patrones existentes y acuerdos del plan; no se han añadido referencias externas.

Refinamiento aprobado: `build/ux-ui-context-panel-20261103/prototype.html`.
El panel queda fuera de la rejilla desplazable, se coloca junto al bloque y cambia
de lado según el espacio disponible. Puede ocupar la cabecera del calendario en
compacto cuando está libre; los avisos, conflictos y Deshacer reservan la cabecera
y sus acciones. Respeta la navegación de Shell y el pie. CalendarButton utiliza
solo su foco monocromo, con color inverso en acciones enfatizadas, sin el segundo
contorno de AppKit. Seleccionar, editar y cerrar
conserva el desplazamiento. Escape/Cerrar devuelve el foco al bloque; un clic fuera
cierra el detalle, pero no descarta el formulario. Una acción obsoleta no inicia
otra selección. Se reutilizan CalendarButton y el editor; CalendarContextPanel
añade solo presentación. El nombre completo sigue disponible en accesibilidad y
tooltip si debe truncarse. El contenido desborda verticalmente dentro del panel.
CalendarPopover comparte entrada de 220 ms, cambio de posición de 180 ms y salida
de 100 ms mediante opacidad y 8 pt de desplazamiento. Reducir movimiento conserva
solo una transición de opacidad de 80 ms. La salida fija el estado transparente
antes de animar: un retraso de limpieza no puede volver a mostrar el panel.
No se anima ni desplaza la rejilla.

## Movimiento premium (06/11/2026)

Referencia: prompt-motion.com y sus vídeos monocromos de cambio de forma; prototipo aprobado por Ángel con intensidad «sutil y preciso». El estado del modelo es final de inmediato; solo se anima la presentación, y cada animación tiene una clave reemplazable que continúa desde lo dibujado.

- `MotionSystem` define los escalonados como valores comunes (salida 18 ms, cifras 28 ms, barras 35 ms, filas que entran 60 ms) y cuatro resortes (respuesta/amortiguación): snappy 0,32/0,9 para controles y cifras; smooth 0,46/0,86 para desplazamientos y paneles, de la misma familia que el notch; leading 0,26/0,9 y trailing 0,40/0,9 para los dos bordes de un indicador. Ningún resorte supera un 1 % de rebote.
- Selectores de modo/tipo y navegación: la cápsula avanza primero por el borde delantero y lo sigue el trasero, de modo que se estira y se asienta en el ancho exacto del destino; los extremos redondeados no se deforman. El contenido de la pestaña entra con un desenfoque de 4 px y 3 px de subida; volver a pulsar la pestaña activa no corta su entrada. A diferencia del prototipo, el contenido anterior no sale con su propio fundido de 110 ms: se oculta al instante, de modo que el cambio de pestaña es inmediato y solo se anima lo que llega.
- Esfera: al cambiar la duración de forma discreta (25/50/90, Deshacer, volver tras terminar) solo las cifras de minutos que cambian ruedan dentro de su celda (recorrido de 34 px, algo más de media cifra; la cifra que sale desaparece en el primer 35 % del recorrido y la que entra aparece entre el 20 % y el 70 %, así sus segmentos apenas coinciden y nunca forman un glifo ilegible), escalonadas 28 ms, cuando el número de cifras no cambia (si cambia, la composición se reescala y el cambio es en el sitio); un valor mayor entra desde abajo y uno menor desde arriba. El giro parte siempre del último fotograma dibujado: un cambio a mitad de giro continúa sin saltos, y si se vuelve al valor anterior la cifra que salía regresa desde donde está, sin una segunda copia. El reloj en marcha, el cronómetro, el cambio de modo, el arrastre, las flechas, el ±5 de VoiceOver (sin mostrar la hora de fin), la edición confirmada y los segundos cambian en el sitio. Las flechas y VoiceOver marcan solo su propio cambio: la indicación de ajuste que sigue visible un momento no impide que un cambio discreto posterior ruede.
- Empezar/Terminar: los tiempos son los del prototipo aprobado. Los controles que salen se disuelven en 110 ms con 5 px de desenfoque, por filas de arriba abajo cada 18 ms (objetivo vacío; modo y tipo con sus cápsulas; preajustes y contexto; Empezar con Deshacer y Nota), de modo que todo ha salido hacia los 165 ms. Son imágenes no accesibles que parten de su opacidad, posición, desenfoque y (en una cápsula que aún se estira) anchura dibujados, con sus extremos redondeados intactos, y conservan el orden de apilado de la vista que sustituyen: una cápsula nunca tapa la etiqueta que sale con ella; la esfera y el objetivo se deslizan de centro a centro con el resorte smooth tras 40 ms; los controles que llegan entran por filas desde 150 ms, cada 60 ms, con 5 px de desenfoque, 6 px de subida y el resorte smooth. El contexto de preparación entra y sale con la fila de los preajustes, también cuando la composición lo actualiza antes que la sesión; si aparece después, entra a la misma hora que la fila de los preajustes, y la esfera y el objetivo siguen su deslizamiento hasta el nuevo sitio desde donde están dibujados (un deslizamiento sobre una vista que aún sube en su entrada parte de esa subida dibujada); Deshacer y Nota entran como última fila y se disuelven al deshacer. La pista de Temporizador/Cronómetro y los puntos entre 25 · 50 · 90 son vistas propias que salen y entran con su fila (antes las dibujaba la pantalla y aparecían de golpe). Las tiras de fotogramas `start-filmstrip.png` y `finish-filmstrip.png` (en `swift-session-features`) muestran la coreografía real congelada a 0–1000 ms, sin ventana en pantalla y sin el desenfoque, que ese render no aplica. El segundo clic de un doble clic en Empezar/Terminar, dentro del intervalo de doble clic del sistema (como mucho 0,5 s, lo que tardan en verse las filas que llegan, para que un ajuste de doble clic lento en Accesibilidad no se trague un clic deliberado), no llega al control que aparece en el mismo sitio (Empezar → Pausar) y no mueve el foco; es una regla de comportamiento, así que también vale con Reducir movimiento. Solo se arma cuando el cambio lo provoca un clic en esos botones: el fin del temporizador, el notch o un atajo no retienen ningún clic. Los clics sencillos, el teclado y VoiceOver actúan al instante. Es el único añadido fuera de los seis movimientos y queda pendiente de la aprobación de Ángel: antes, ese segundo clic ya pausaba la sesión porque los controles se intercambiaban al instante; con la coreografía, Pausar todavía es invisible durante ~150 ms y ese clic accidental sería aún menos comprensible.
- Panel de sonido: crece desde el botón Música (escala 0,96, 6 px, desenfoque 6 px); si un aviso oculta Música (apertura desde el notch o un atajo), crece desde el centro. Es la única entrada con escala porque nace de un control concreto; crece el panel entero, sin el escalonado de sus elementos que tenía el prototipo (70 + 40 ms por elemento), para mantenerlo sutil; el cierre conserva el fundido de 100 ms. Si se cierra a mitad de entrada, el fundido parte de lo dibujado: mantiene el desplazamiento y limpia el desenfoque restante con él; si se reabre a mitad de cierre, sube desde la opacidad dibujada y devuelve el desplazamiento a su sitio.
- Historial: al entrar, las barras crecen desde la línea base de izquierda a derecha, escalonadas 35 ms con el resorte smooth del prototipo; datos, foco y accesibilidad son finales desde el primer fotograma, y las barras que se cargan justo después de mostrar la pestaña también crecen; cerrar el editor de un registro no las hace crecer de nuevo.
- **Reducir movimiento y visibilidad.** Reducir movimiento deja solo fundidos de opacidad de 120 ms (o el cambio inmediato); `Motion.policy` es la fuente por defecto de cápsulas, botones, Shell y pantallas; sus puntos de inyección quedan solo para pruebas. Nada se anima en ventanas invisibles, minimizadas o tapadas por completo, ni en vistas ocultas (una ventana recién traída al frente cuyo estado de oclusión aún no es visible aplica el estado final sin animar: nunca anima de más), y los efectos dibujados por CPU (cifras, barras) se asientan al instante si la ventana se oculta o minimiza a mitad de efecto. Al cambiar de pestaña o activar Reducir movimiento, las entradas, deslizamientos, desenfoques, imágenes de salida y efectos dibujados por CPU en curso terminan en su estado final, también el fundido del panel de sonido que continúa una entrada interrumpida (`Motion.fade`), y los controles y el contexto de preparación que se ocultan a mitad de su entrada (inversión rápida Empezar/Terminar, cambio a cronómetro).
  - **Continuidad y cambio de destino.** Una salida nunca muestra un control que estaba dentro de un contenedor oculto ni más opaco de lo que se veía. Una segunda entrada sobre una vista que ya está entrando continúa desde lo dibujado (`Motion.fade`) en lugar de volver a empezar desde transparente, y conserva el retardo de su fila; una tercera entrada mientras esa continuación espera o avanza (incluso en el mismo instante) la continúa igual. Cerrar algo cuya entrada aún no se ha dibujado (abrir y cerrar el panel de sonido en el mismo instante, o antes de que llegue su retardo) funde desde invisible, sin destello; si un fundido con desenfoque se interrumpe, retira también su desenfoque. Un deslizamiento o una cápsula que cambian de destino a mitad de camino conservan la posición y la velocidad dibujadas (el resorte arranca con esa velocidad, medida desde que Core Animation empezó a dibujarlo), así que una inversión rápida se curva en lugar de frenar en seco y volver a arrancar; al redirigir un deslizamiento en marcha no se espera el retardo de salida. Un reajuste que deja la vista en el mismo marco no corta el deslizamiento que va hacia él, y una imagen de salida de un control anidado (en el cuerpo con scroll) parte también de su desplazamiento dibujado. La esfera no rueda en su primer dibujo: muestra su primer valor en el sitio.
  - **Desenfoque.** Solo se desenfoca el contenido: la pista, las cápsulas y los puntos entran sin desenfoque. El desenfoque de una entrada llega a 0 a mitad de su progreso, cuando el control aún es tenue y se mueve, y su filtro se retira entonces, sin esperar a la cola del resorte; al retirar el último filtro, la vista deja de componerse con Core Image. Ocurre igual si la ventana se cierra, se minimiza o queda tapada. Una imagen de salida es estática: su versión desenfocada se calcula una vez con Core Graphics al crearla, y la disolución es un fundido cruzado entre la imagen nítida y la suave, sin filtros por fotograma.
  - **Rendimiento.** La coreografía de Empezar/Terminar desenfoca como mucho 10 capas a la vez (se comprueba; en la última pasada, 3 en Empezar y 9 en Terminar). El desenfoque se midió en GPU fuera de pantalla con 15 capas y con la pestaña entera; ambos caben con margen en un fotograma de 60 Hz en la GPU de este equipo (`blur-gpu.json` en `swift-motion`), sin medición en otras GPU ni de la composición de WindowServer. Un control cuya entrada aún no se ha dibujado (en el mismo turno o esperando su fila) nunca se vio en su sitio anterior: no se desliza desde allí, y su entrada sube en el sitio nuevo como el resto de su fila. El cierre del panel de sonido espera a su fundido solo cuando ese fundido se anima (misma política de movimiento). La copia desenfocada que se precalcula para las salidas conserva el espacio de color de la imagen nítida, así que el fundido entre ambas no cambia el tono. Las cifras y barras siguen la pantalla con un máximo de 60 Hz. El giro de la esfera no hace esperar al hilo principal por la GPU: el fotograma anterior sigue en pantalla hasta que llega el nuevo, un fotograma tardío nunca sustituye a uno más reciente, un fallo se muestra una vez sin reintentos y la memoria en reposo queda acotada; el funcionamiento del render y sus invariantes están en `docs/ARCHITECTURE.md` («Render de la esfera durante el giro»). Se mide al tamaño de la ventana y al máximo de 2048 px (pantalla completa Retina); se comprueba la parte del hilo principal de un fotograma a 2048 px, codificarlo y componer la imagen nueva con su sombra en el dibujo de la esfera (menos de medio fotograma de 60 Hz; la ventana principal dibuja en Display P3 y la esfera se renderiza ya en ese espacio, con los mismos colores, así que su composición no convierte colores por fotograma; se mide en un mapa de bits del espacio de color de la ventana) y el render completo, que depende de la GPU y de la carga, queda como dato. En la ventana principal no se dibuja en «device RGB» (se leería como P3 y saturaría en una pantalla sRGB): los fondos degradados usan sRGB. Una vista que cambia de tamaño al deslizarse (la esfera en pantalla completa al empezar o terminar) escala desde su tamaño anterior con el mismo resorte, sin saltar; si se invierte a mitad, conserva también la velocidad con la que crecía o encogía. Mientras la esfera se desliza, su fotograma nuevo se renderiza fuera del hilo principal y el deslizamiento lleva la imagen anterior hasta que llega, así que el clic no espera a la GPU. Si se termina mientras los controles de preparación aún se disuelven, cada control vuelve desde lo que dibuja su imagen de salida (opacidad, desenfoque y desplazamiento) y la retira, en lugar de entrar otra vez desde transparente con el retraso de su fila. Empezar y Terminar con toda su coreografía se comprueban por su tiempo de CPU en el hilo principal, por debajo de dos fotogramas de 60 Hz. Las cifras de cada pasada están en sus artefactos, no aquí (`dial-roll-frames.json`, `start-transition-latency.json` y `finish-transition-latency.json` en `swift-session-features`). Se mantienen sin cambios el notch, el periodo de Historial y las fuentes de sonido.


## Editores relajados: tarea y bloque — propuesta del 21/12/2026 (pendiente de Ángel)

Propuesta para el editor de tarea en línea (`TaskRowView`) y el editor de bloque
(`PlannerBlockEditor`). No sustituye nada hasta que Ángel elija variante y rebote;
el resto de superficies conserva la dirección monocroma vigente. Evidencia de uso,
tabla de destinos, prototipo medible y medidas en `docs/design-research/2026-12-21-editores/`;
grabaciones en `build/design-editores-20261221/` (fuera de Git). Variante recomendada:
A (destino en pastillas, fecha/prioridad/proyecto en texto natural, lo raro en «Más»).

Referencia principal: un panel de widgets (vídeo de X de @alexpursue). Se toma:
tarjetas iguales de radio grande sin borde en claro, crema/carbón, números grandes
en peso ligero, etiquetas pequeñas fuera de la tarjeta, color solo en pastillas de
estado y un acento azul; foco con crecimiento y fondo desenfocado; cambios de
contenido con desenfoque y altura recalculada.

Referencias secundarias (Mobbin, 21/12/2026):
- [Things 3 · nueva tarea](https://mobbin.com/screens/fedbdf36-bc06-45ed-ae8f-8d914408a82e):
  la tarjeta solo muestra título y notas; lo secundario son iconos discretos y el
  destino («Inbox») va como control propio. Se toma: lo que no se usa no ocupa sitio.
- [Linear · nueva incidencia](https://mobbin.com/screens/ffa2e456-85c7-4005-b361-de79dc6b6dc7):
  propiedades como fila de chips bajo el título, «Create more» y ⌘↵. Se toma: los
  campos frecuentes como chips de un clic, no como filas etiquetadas.
- [Amie · evento](https://mobbin.com/screens/e0aa2b7a-da53-4755-a486-887651fc5e54):
  horario en una línea con «All day» y «Repeat» al lado, Meet como chip junto a la
  ubicación, y una fila de iconos para color/visibilidad al pie. Se toma: el horario
  como protagonista y Meet/ubicación juntos y plegados.
- [Amie · tarea por texto](https://mobbin.com/screens/f99ce92a-168f-45e6-8bc6-5578d110684c):
  fecha, duración, repetición y lista como chips derivados del texto. Se toma: la
  fecha en lenguaje natural con su interpretación visible debajo.
- Notion Calendar no devolvió pantallas del editor en Mobbin; no se usa.

### Tokens

| Token | Valor | Uso |
|---|---|---|
| `card.radius` | 28 pt | Tarjeta del editor y tarjetas del panel; igual en todas |
| `card.padding` | 20 pt | Relleno interior único |
| `card.width` | 440 pt tarea · 560 pt bloque | Ancho de la tarjeta enfocada |
| `card.shadow` | 0 18 48 −12, negro cálido 14 % (claro) / 55 % (oscuro), más 0 1 2 al 4 % | Sombra difusa y baja; sin borde en claro |
| `card.hairline` | 1 pt blanco al 8 % | Solo en oscuro |
| `bg` | `#F3EFE7` claro · `#141414` oscuro | Crema / carbón |
| `card.fill` | `#FFFFFF` · `#1C1C1C` | |
| `field.fill` | tinta al 4,5 % · blanco al 5,5 % | Campos sin borde |
| `text.faint` | `#6F6A63` · `#A9A59E` | Placeholders; ≥ 4,5:1 sobre `field.fill` (auditado) |
| `field.hover` | tinta al 7 % · blanco al 8,5 % | |
| `field.radius` | 14 pt | |
| `field.focus` | anillo 2 pt acento al 55–60 %, relleno pasa a `card.fill` | Único borde visible |
| `pill.radius` | cápsula | Destino, estado, chips |
| `space.gap` | 12 pt entre campos · 6 pt entre chips · 18 pt antes del pie | |
| `text.label-out` | 12 pt, `muted`, fuera de la tarjeta, 8 pt encima | «Nueva tarea», «Nuevo bloque» |
| `text.big` | 34 pt peso 300, cifras tabulares | Horario del bloque |
| `text.serif` | New York cursiva 12 pt | Solo el día bajo el horario |
| `accent` | `#2F6FEB` · `#5B8EF5` | Guardar, foco |
| Estado | verde «Guardado en X», azul «En curso», amarillo «Borrador · guardado» | Únicos colores además del acento y el destino |
| Destino | Deep Work grafito · Todoist rojo · Notion negro · Google azul | Pastilla rellena cuando está elegida; punto de color si no |
| `scrim` | fondo al 55 % (claro) / 50 % (oscuro), desenfoque 14 pt, opacidad 75 % | Fondo al enfocar |

### Movimiento

| Movimiento | SwiftUI | Reducir movimiento |
|---|---|---|
| Entrada del editor | escala 0,96 → 1 con `.spring(response: 0.44, dampingFraction: 0.72)` (opción «suave», ~4 % de sobrepaso de la escala) + opacidad 160 ms ease-out; fondo `blur(14)` y opacidad 0,75 con `.spring(response: 0.42, dampingFraction: 0.9)` | Solo opacidad 120 ms; fondo sin desenfoque, opacidad 0,6 |
| Variantes de rebote a elegir | ninguno `(0.42, 0.9)` · suave `(0.44, 0.72)` · vivo `(0.5, 0.6)` | — |
| Cambio de destino / contenido | sale opacidad + `blur(6)` 140 ms ease-in; entra igual al revés con `.spring(response: 0.38, dampingFraction: 0.9)`; la altura con el mismo muelle | Cambio inmediato; altura sin animar |
| Campos secundarios («Más») | opacidad 0 → 1, `blur(6)` → 0, 4 pt de subida, escalonado 30 ms, `.spring(response: 0.38, dampingFraction: 0.9)` | Aparecen sin movimiento |
| Cierre | escala 0,98 + opacidad 160 ms ease-in, sin rebote | Opacidad 120 ms |
| Cambio de tema | círculo desde el botón, 1,2 s `cubic-bezier(.22,1,.36,1)` | Cambio inmediato |

Excepción declarada: «Movimiento premium (06/11/2026)» limita el rebote al 1 %.
Esta propuesta solo lo supera en la entrada del editor y únicamente si Ángel elige
«suave» o «vivo»; con «ninguno» la regla anterior se mantiene intacta.

### Decisiones de Ángel y primera entrega en Swift — 21/12/2026

- Rebote de entrada **suave** (`EditorTokens.entry`, 0,44/0,72). Editor de bloque: **variante A**.
- **Las tareas no llevan fecha**: «prioridad y ya, yo las asigno cuando quiera». El editor de tarea es la misma
  tarjeta que la captura rápida ⌥Espacio: título, chip de proyecto (con su logo; el proyecto decide el destino) y
  chip de bandera P1–P4 (⌘1–4), «Guardar ↵», esc descarta y salir guarda. Sin fecha, sin Cancelar ni papelera.
  Las fechas que una tarea ya trae de su origen no se tocan. Fuera también «Elegir día…» (D), «Para hoy» (T) y
  «Para mañana» (M): la tarea se planifica soltándola en el día.
- Destino por defecto: Deep Work. Google Calendar no es destino de tareas.
- Piezas compartidas en `MotionSystem` (`EditorKit.swift`): `EditorTokens`, `EditorDestination` (qué guarda cada
  destino y el aviso «se perderá»), `EditorChip` (marca a la izquierda, menú con detalle gris y ⌘), `EditorSaveButton`
  y `Motion.openEditor` / `Motion.showEditorField`. La captura rápida (otro hilo) las reutiliza.
- Editor de bloque A (`PlannerBlockEditor`): tarjeta de 560 pt, radio 28, relleno 20, sombra difusa y borde de 1 px
  solo en oscuro; entra con `Motion.openEditor` (rebote suave; con Reducir movimiento solo fundido). Arriba, los
  destinos en pastillas (Google y los orígenes de tareas conectados; un bloque existente muestra solo el suyo). El
  título lleva la hora en palabras (`PlannerWhen`: «mañana 17-18», «lun 10:45-12», «vie a las 9», «18:30»; un número
  suelto solo cuenta tras un día o «a las») y se ve en grande (34 pt ligero, día en serif, duración); un clic en la hora
  abre los campos exactos. Chips: Deep work, calendario, color, aviso (nuevo), todo el día, tarea enlazada. Descripción
  en campo sin borde. «+ Más» (⌘.) con ubicación (nueva, se escribe en Google), repetición, Meet e invitados. Al elegir
  Todoist o Notion, lo que no se guarda se nombra («Notion no guarda aviso y ubicación. Se perderá al guardar aquí.»)
  y lo que se guarda con pérdida lleva su nota; el bloque se crea allí como tarea en su día y hora, con su duración como
  estimación. ⇥ da la vuelta dentro de la tarjeta.
- Pendiente: chip de proyecto activo (espera la escritura `place` de la captura) y bloques propios de Deep Work
  (destino local).
