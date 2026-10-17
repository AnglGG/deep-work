# Dirección visual y referencias

La sección «Simplificación — 17/10/2026» define el flujo vigente. Las secciones anteriores conservan la evolución y sus comprobaciones históricas.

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
- La barra de menús muestra el tiempo restante; su descripción incluye el tiempo efectivo, el total del día y el estado de pausa.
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
