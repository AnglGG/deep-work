⚠️ DEGRADED: single-context (encargo expreso de revisión sin agentes anidados). Astra debe contrastar transcripción e imágenes antes de repartir correcciones. Es una revisión de requisitos, no una reproducción ni una implementación.

# B3 — revisión completa del vídeo 15:34:40

Base comprobada: `c8e409bfa211a59da6548251e127cd96663bc440`. Inicio UTC registrado: **2026-10-25T14:45:37Z**; marca de inicio de extracción local: 14:45:52Z. Revisor: gpt-6.1-sol. No se ha bajado de modelo ni se ha delegado.

## Alcance, autorización y privacidad

Se revisa exclusivamente el vídeo nuevo identificado en el encargo, de **450,667146 s**, **269445527 bytes**, **1278×1518**, con audio y vídeo. No es el vídeo de 79,497 s de R5. R5 ya está instalada/verificada según el encargo; su documento se consulta para orientar responsables, sin usar sus métricas como refutación del recorrido personal.

La instrucción posterior autoriza **todos los cambios del vídeo sin otra confirmación**, con continuación inmediata del coordinador tras contrastar este informe. El revisor entrega especificación; no implementa. La app personal está activa y en uso: no cerrar, reiniciar, sustituir, activar, instalar ni mostrar ventanas de diagnóstico. La instalación queda diferida mientras siga en uso. Las comprobaciones posteriores deben ser ocultas, aisladas, silenciosas, sin entrada global, foco ni servicios/datos personales.

Solo se modifica este documento. Original intacto; audio, transcripciones y capturas se mantienen localmente en `/tmp/deepwork-video-153440-review/`. No se suben ni se incorporan a Git. Los ejemplos de tareas, nombres, contenido de calendario y cifras personales se omiten del informe. Las etiquetas de controles sí se conservan para poder identificar el requisito.

## Método y cobertura comprobada

- `ffprobe` comprobó identidad, tamaño, resolución y pistas. El contenedor llega a **7:30,667146**; la pista de vídeo termina en **7:28,265**. La pista de audio empieza en 0,128479 s y llega al final del contenedor. La cola final se cubre por audio; no existen nuevos fotogramas que inspeccionar allí.
- `ffmpeg` extrajo todo el audio a WAV mono de 16 kHz. `whisper-cli`, con el modelo local `ggml-small.bin`, idioma español, produjo **transcripción completa SRT/TXT/JSON**. Se leyó entera. No se afirma haber escuchado directamente el audio: la evidencia verbal procede de ASR local, contrastada con imagen y contexto.
- Se retranscribieron los recortes contextuales **2:20–3:15**, **3:50–4:35** y **5:10–6:05**. Aclaran las peticiones sobre título/tipo, el editor, el inicio de bloque, el gesto vertical, foco y selector; no eliminan todas las ambigüedades.
- Se vieron mediante `view_image` los cinco contactos cronológicos a 0,2 fps, y después **las 30 hojas de la secuencia completa a 2 fps**, ordenadas por filas, hasta el último fotograma disponible. No se sustituyó el audio completo por capturas representativas.
- Se ampliaron y vieron todas las **51 hojas adicionales**: editor 2:48–3:00 a 4 fps; inicio/gesto 3:58–4:28 a 4 fps; Agenda/ajuste 4:34–5:07 a 4 fps; foco 5:08–5:20 a 4 fps; modos 5:19–5:53 a 8 fps; tipo 5:50–6:02 a 8 fps; cierre de Calendario 6:55–7:28,265 a 2 fps. Los selectores tienen recortes más grandes para comparar hover, press y selección.
- Se vieron también ampliaciones de resolución original en 2:16, 2:38, 2:50, 2:57, 3:58, 5:10, 5:20, 5:27, 5:55, 7:10 y 7:28,100. Hay otros frames extraídos disponibles en el índice, sin atribuirles una inspección individual que no se hizo.
- Tiempos del inventario: rangos contextuales aproximados, no latencias de hardware. ASR segmenta frases con precisión limitada y empieza sobre el audio extraído; el desplazamiento inicial de 128 ms y el remuestreo de frames impiden atribuir el clic exacto a una cifra de milisegundos.

Evidencia privada para Astra, fuera del repo:

| Artefacto | Ruta dentro de `/tmp/deepwork-video-153440-review/` |
| --- | --- |
| Audio y transcripción íntegros | `audio.wav`, `full.srt`, `full.txt`, `full.json`, `whisper.log` |
| Recortes contextuales | `context-140-195.*`, `context-230-275.*`, `context-310-365.*`; sumar el inicio del nombre al tiempo local de cada SRT |
| Contactos iniciales | `contact-01.jpg` a `contact-05.jpg` |
| Secuencia completa | `sequence/sheet-01.jpg` a `sheet-30.jpg`; 6×5, 15 s por hoja |
| Ampliaciones cronológicas | `details/{editor,start,agenda,focus,modes,kinds,calendar-final}-NN.jpg` |
| Índice y cobertura sin huecos | `frame-index.json`, `coverage.json`, `coverage.csv`, `make-coverage.py`, `details/clips.json` |
| Identidad/pistas | `probe.txt`; inicio en `start-utc.txt` |

En la secuencia de 2 fps, tiempo nominal = `15×(hoja−1) + 0,5×(celda−1)`, con celdas por filas. En detalles, = `inicio + 16/fps×(hoja−1) + (celda−1)/fps`. El índice conserva recorte y cadencia. Las celdas negras al final son relleno de `tile`, no contenido del vídeo. Se intentó buscar una hoja 31 y un frame posterior a la pista de vídeo; el sondeo explica su ausencia. No se inventa contenido para rellenar la cola.

## Lectura principal para el coordinador

El problema de este vídeo es también de **modelo mental y densidad**, además de varios fallos de interacción. El recorrido real obliga a usar títulos como categorías, crea planes cuando se quiere registrar algo ya hecho, ofrece iniciar actividades no laborales, insiste con la revisión y duplica Calendario en Agenda. El objetivo de simplificación atraviesa las tres pestañas, sin pedir sustituir el reloj ni la identidad visual.

Las prioridades más altas son el **editor que permite actuar sobre el fondo**, los **minutos que cambian con un gesto vertical no deseado**, y un **recorrido inequívoco para registrar tiempo real y comenzar un bloque elegido**. El resto incluye decisiones concretas ya autorizadas: retirar Agenda de Sesión, retirar el resumen «Por objetivo», hacer protagonista la rejilla y llevar las opciones secundarias al contexto que corresponde. Mantener el acceso a las capacidades útiles no exige conservar todos los botones permanentemente visibles.

No se ha establecido ninguna causa raíz de runtime. Las rutas de código que siguen son puntos de entrada probables, comprobados en el mapa/manifests y por lectura acotada; no prueban por sí mismas la causa del síntoma.

## Inventario exhaustivo y aceptación

Prioridades: **P1** dificultad importante o modificación involuntaria; **P2** fricción/preferencia sustancial; **P3** pulido; **Conservar** señala restricciones positivas. No hay evidencia de pérdida durable de datos personales ni de una caída de la app que justifique inventar un P0. «Dicho» es paráfrasis depurada del ASR; «Visual» es observación de los fotogramas. La aceptación es propuesta para la siguiente implementación, aún no ejecutada.

### R01 · Conservar la distinción Previsto / Realizado

- **Tiempo:** 0:07–0:33. **Tipo/prioridad:** positivo, Conservar.
- **Dicho:** está bien disponer de previsto y realizado; su crítica posterior pide relacionarlos mejor.
- **Visual:** dos columnas temporales y un plan con check; hay un tramo registrado en la otra columna. La imagen no demuestra que ambos pertenezcan al mismo plan.
- **Esperado:** mantener la diferencia entre intención, tiempo realmente registrado y resultado declarado, aunque cambie su presentación.
- **Dueño probable:** CalendarUI, CalendarDomain; Sessions/Progress siguen siendo dueños del tiempo.
- **Aceptación:** con plan sin trabajo, trabajo ligado y trabajo libre, se puede distinguir cada caso. Completar un plan no crea minutos ni duplica un tramo. No convertir «juntar» en sumar intervalos distintos.

### R02 · Relacionar o reunir lo previsto que ya se ha realizado

- **Tiempo:** 0:07–0:33. **Tipo/prioridad:** UX, P2.
- **Dicho:** quiere que al haberse hecho se junten, exista un filtro o alguna señal que permita entender que lo previsto ya se hizo. Plantea alternativas, no elige literalmente un filtro.
- **Visual:** señala y recorre la rejilla y el bloque marcado; los elementos siguen separados.
- **Esperado:** relación clara entre plan y ejecución, y lectura menos duplicada de los completados.
- **Dueño probable:** CalendarUI/CalendarDomain; enlace estable de plan y sesión existente.
- **Aceptación:** un fixture con plan y dos tramos ligados ofrece una lectura de conjunto identificable, conservando acceso a los horarios reales y previstos. Un plan marcado completo sin tiempo se distingue del ejecutado; títulos iguales sin vínculo no se fusionan. El coordinador puede elegir una presentación agrupada con detalle progresivo, sin pedir otra confirmación.

### R03 · Admitir eventos de calendario que no son trabajo

- **Tiempo:** 0:33–0:52; contexto 1:37–2:26. **Tipo/prioridad:** capacidad/semántica, P1.
- **Dicho:** el calendario incluye desplazamientos y actividades personales; no son ni trabajo profundo ni superficial.
- **Visual:** examina el selector de clasificación de un evento existente. Solo aparecen Profundo, Superficial y Ocultar en Deep Work. Después crea otro evento personal que queda en Previsto.
- **Esperado:** poder conservar una actividad personal visible sin obligarla a ser trabajo. Ocultar un evento no equivale a representarlo como no laboral.
- **Dueño probable:** CalendarDomain clasificación/preparación; CalendarUI editor/timeline. Sessions/Progress solo reciben tiempo de trabajo explícito.
- **Aceptación:** un evento no laboral permanece visible, con horario, sin sumarse a metas/tiempo profundo o superficial ni ofrecer inicio de trabajo. Cambiar esta clasificación no renombra ni borra el evento externo. No reinterpretar todos los eventos antiguos automáticamente.

### R04 · Sacar la revisión permanente del plano principal

- **Tiempo:** 0:52–1:14; vuelve en 7:08–7:23. **Tipo/prioridad:** UX, P2.
- **Dicho:** cuestiona la utilidad de preguntar siempre si una actividad ya se completó; puede ser útil, pero preferiría que estuviera dentro del detalle/editor y no ocupando espacio continuamente.
- **Visual:** la banda «¿Has completado…?» y los cuatro resultados siguen visibles incluso con un bloque ya completado. Abre el editor como posible ubicación.
- **Esperado:** revisión opcional, contextual y editable a demanda, sin banda persistente en la rejilla ni obligación para actividades personales.
- **Dueño probable:** CalendarUI revisión/selección y CalendarDomain outcomes.
- **Aceptación:** abrir Calendario sin selección, seleccionar un bloque completado y desplazar la rejilla no mantiene una banda de valoración ocupando altura. En el detalle se puede consultar/cambiar/restablecer el resultado, con persistencia y rollback ante error; el tiempo no cambia por valorar.

### R05 · No ofrecer «Empezar este bloque» para actividades no laborales

- **Tiempo:** 1:14–1:18. **Tipo/prioridad:** coherencia/prevención, P1.
- **Dicho:** ese botón no debería estar en el editor si es del otro tipo, refiriéndose a la actividad no laboral previa.
- **Visual:** el botón aparece en el editor del evento personal existente.
- **Esperado:** visibilidad y disponibilidad de inicio dependen del tipo de actividad, no solo de que exista el evento.
- **Dueño probable:** CalendarUI editor y CalendarDomain prepareStart; conexión en DesktopComposition.
- **Aceptación:** para no laboral no hay inicio de trabajo por editor, teclado ni ruta pública; profundo/superficial sí conservan inicio. Cambiar la clasificación o recibir cambio externo revalida la acción antes de iniciar.

### R06 · Registrar lo ya hecho desde Calendario

- **Tiempo:** 1:18–1:37 y 2:17–2:26. **Tipo/prioridad:** capacidad/descubribilidad, P1.
- **Dicho:** solo consigue colocarlo como previsto, cuando desea ponerlo como hecho.
- **Visual:** prueba huecos y arrastres; aparece «Nuevo bloque» y finalmente eventos en Previsto. La columna Realizado no ofrece en el recorrido una creación equivalente.
- **Esperado:** distinguir al crear entre planificar y registrar un intervalo ya ocurrido. No obligar a fabricar un plan pasado ni a arrancar el reloj para registrarlo retrospectivamente.
- **Dueño probable:** CalendarUI; contrato de registro manual con Sessions y lectura Progress/CalendarDomain. El API actual leído de Historial permite editar/borrar/restaurar, no acredita un alta manual ya disponible.
- **Aceptación:** con un intervalo pasado explícito, título neutro y tipo superficial, la acción de registrar crea una única entrada real identificable como manual, con el intervalo confirmado, y aparece coherentemente en Realizado e Historial. Cancelar no escribe; fallo de guardado no deja medio registro; reintentar no duplica. Un evento personal pasado puede marcarse ocurrido sin inventar una sesión de trabajo. Ver decisión contextual A2 antes de ampliar variantes.

### R07 · Ajustar el horario real al registrar retrospectivamente

- **Tiempo:** 1:37–2:22. **Tipo/prioridad:** precisión de entrada, P2.
- **Dicho:** describe un trabajo superficial ya ocurrido y corrige la hora propuesta por la que corresponde.
- **Visual:** edita título y componente horario de Inicio, guarda y ve el bloque en la rejilla. Usa el título para expresar superficialidad.
- **Esperado:** seleccionar y corregir inicio/final del intervalo real sin confundirlo con un plan ni inferir el horario a partir del momento de entrada.
- **Dueño probable:** CalendarUI editor; Sessions valida el registro manual; CalendarDomain convierte geometría/fechas.
- **Aceptación:** el alta manual permite revisar inicio, final y duración antes de guardar, respeta el intervalo confirmado y fecha local. Final anterior/igual al inicio produce error útil sin perder el borrador. Cambiar inicio no altera silenciosamente otro dato sin una regla visible; probar límites de día y duración del contrato finalmente elegido.

### R08 · Separar título de categoría de trabajo y de lo que se publica fuera

- **Tiempo:** 2:26–2:47, con ejemplo superficial desde 1:37. **Tipo/prioridad:** semántica/privacidad de contenido, P1.
- **Dicho:** quiere clasificar como Deep Work sin escribir esa categoría en el título que aparecerá en otro calendario.
- **Visual:** escribe y borra términos de categoría en el campo Título y acaba usando el nombre de la tarea. No hay selector de tipo visible en Nuevo bloque.
- **Esperado:** título describe la actividad; profundo/superficial/no laboral son datos explícitos independientes. No depender de convenciones textuales para la intención manual.
- **Dueño probable:** CalendarDomain settings/clasificación, CalendarUI editor; CalendarAdapter para límites de escritura externos.
- **Aceptación:** crear dos eventos con el mismo título y distintos tipos conserva la elección explícita y publica únicamente el título solicitado. Cambiar tipo no antepone etiquetas al título ni cambia eventos ajenos. Los heurísticos existentes, si se conservan como sugerencia, no pisan una elección explícita.

### R09 · Elegir tipo en el momento de crear

- **Tiempo:** 2:26–2:57. **Tipo/prioridad:** formulario incompleto, P1.
- **Dicho:** el tipo de trabajo que quiere no está disponible donde está creando el bloque.
- **Visual:** Nuevo bloque contiene Título, Inicio, Final y Guardar/Cancelar, con un gran vacío; al editar un evento existente sí aparece la clasificación.
- **Esperado:** alta y edición comparten las elecciones esenciales, sin guardar primero para volver a clasificar.
- **Dueño probable:** CalendarUI CalendarEditor/CalendarEditorActions y CalendarDomain.
- **Aceptación:** desde clic, arrastre y alta explícita se puede crear profundo, superficial o no laboral en un solo recorrido; el tipo elegido se ve tras guardar y al reabrir. El valor se conserva ante validación fallida y no altera globalmente otra serie sin explicar el alcance. No añadir prioridades/resultados obligatorios a esa creación simple.

### R10 · El editor debe aislar el fondo y conservar su borrador

- **Tiempo:** 2:47–3:22; evidencia ampliada 2:48–3:00. **Tipo/prioridad:** fallo de interacción, P1.
- **Dicho:** al pulsar con el editor abierto se selecciona lo que está detrás; no quiere que cambie o se deseleccione su edición.
- **Visual:** cambia el contorno de selección de la rejilla bajo el panel, se reemplazan título/horarios del borrador y llega a abrirse el editor del evento situado detrás. No es solo un cambio de foco decorativo.
- **Esperado:** los clics/arrastres en el área del editor pertenecen a la edición; el fondo no crea/selecciona/arrastra eventos mientras el editor está abierto. Cualquier cierre exterior adoptado debe ser explícito y no ejecutar además la acción de fondo.
- **Dueño probable:** CalendarUI CalendarEditor, CalendarEditorActions, CalendarTimelineSelection/CalendarEventGestures; revisar hit testing real antes de afirmar causa.
- **Aceptación:** reproducir con eventos debajo del panel; escribir un borrador, pulsar espacios vacíos del panel, sus etiquetas y controles, arrastrar y pulsar fuera. No cambia evento seleccionado, intervalo, título ni store hasta Guardar. Cancelar/Escape devuelve foco de forma definida. Probar clic nativo real local en host aislado; un setter o assert de propiedad no acredita este fallo.

### R11 · Reducir elementos en Sesión y aclarar la preparación

- **Tiempo:** 3:06–3:38; 4:56–5:08. **Tipo/prioridad:** UX transversal de Sesión, P2.
- **Dicho:** se pierde, hay muchos elementos y los controles no encajan bien en el contexto general.
- **Visual:** objetivo, dos selectores, nombre del siguiente bloque, Ajustar, Mover siguiente, dial, presets, edición, CTA, Agenda y Música compiten en la misma superficie.
- **Esperado:** iniciar trabajo y entender la duración actual deben ser claros; las excepciones de Calendario se revelan cuando son pertinentes.
- **Dueño probable:** SessionUI + CalendarUI inline preparation; DesktopComposition posee la conexión.
- **Aceptación:** en reposo libre, próximo bloque, solape y bloque preparado hay una acción principal inequívoca y se puede explicar qué tiempo iniciará. No quedan filas vacías, duplicaciones o avisos sin contexto después de iniciar/cerrar/cambiar pestaña. Mantener reloj, música y modos; no tratarlo como permiso para un rediseño general.

### R12 · Retirar «Agenda · hoy y mañana» de Sesión

- **Tiempo:** 3:22–3:38; 4:38–4:56. **Tipo/prioridad:** preferencia explícita de simplificación, P2.
- **Dicho:** casi la quitaría: ya dispone de Calendario y no necesita otra agenda. Más tarde vuelve a cuestionar el botón.
- **Visual:** abre/cierra la sección y recorre eventos duplicados respecto a Calendario.
- **Esperado:** eliminar la Agenda duplicada de la pantalla de sesión; el acceso al inicio de bloques elegidos se resuelve en Calendario y su preparación.
- **Dueño probable:** DesktopComposition composición de Agenda, CalendarUI superficie pública; SessionUI reservas de espacio.
- **Aceptación:** Sesión no contiene el disclosure ni la lista Hoy/mañana ni su hueco reservado; cambiar de pestaña no la restaura. Se puede iniciar un bloque elegido desde Calendario y volver a Sesión sin una lista duplicada. Conservar estados y APIs necesarios de consulta, sin borrar datos ni debilitar permisos.

### R13 · Explicar «Ajustar a 6/5» y el siguiente bloque

- **Tiempo:** 3:38–4:00; 4:56–5:08. **Tipo/prioridad:** lenguaje/modelo mental, P1.
- **Dicho:** no entiende qué significa ajustar a ese número; intenta deducir si es el tiempo que queda hasta la tarea.
- **Visual:** aparece el nombre de un bloque y «Ajustar a 6», sin unidad ni explicación visible del margen, junto a «Mover siguiente».
- **Esperado:** explicar qué se ajusta, a cuántos minutos y frente a qué horario; distinguir esperar/iniciar el plan de recortar una sesión libre antes del siguiente evento.
- **Dueño probable:** CalendarUI preparación y CalendarDomain reglas de solape; SessionUI presenta duración confirmada.
- **Aceptación:** con una duración libre que solapa el siguiente evento, la interfaz muestra la duración propuesta y el motivo antes de aplicarla. El reloj final coincide con la elección y el usuario puede iniciar el plan completo o trabajar libre sin interpretar números desnudos. Sin solape/si no cabe un margen válido, no ofrecer una acción engañosa.

### R14 · Poder volver atrás después de ajustar duración

- **Tiempo:** 4:56–5:08, tras prueba visible en 3:38–3:50. **Tipo/prioridad:** control/reversibilidad, P1.
- **Dicho:** después de pulsar ajustar ya no puede volver al siguiente; le resulta incoherente.
- **Visual:** al pasar a seis minutos desaparece la pareja de acciones y el contexto anterior. El referente exacto de «al siguiente» no queda inequívoco: puede ser la alternativa Mover siguiente o volver a la preparación previa.
- **Esperado:** ajuste reversible conservando acceso al bloque/alternativa, sin forzar a reconstruir la duración a mano ni alterar el evento externo por sorpresa.
- **Dueño probable:** CalendarUI preparación; CalendarDomain detach/overlap; Sessions configuración.
- **Aceptación:** elegir 50 min, aplicar un ajuste más corto, volver al valor/contexto previo y elegir después el bloque o la alternativa de mover. Ningún paso cambia el horario externo salvo acción explícita de mover; error/fecha externa cambiada se revalida. Cubrir ambas lecturas de la frase con una sola vuelta atrás comprensible.

### R15 · Elegir un bloque y su duración sin buscar otra superficie

- **Tiempo:** 4:00–4:19, con búsqueda 3:50–4:06. **Tipo/prioridad:** recorrido principal, P1.
- **Dicho:** quiere trabajar en una tarea del calendario y pregunta cómo seleccionar ese tiempo; encuentra «Empezar este bloque» en Agenda.
- **Visual:** pasa por pestañas/modos, abre Agenda y finalmente inicia un temporizador con la duración del bloque; pausa y termina la sesión breve. No prueba que el bloque se haya iniciado con una duración errónea: la duda principal es cómo seleccionarlo y qué acaba de hacer.
- **Esperado:** desde el bloque elegido, duración y efecto claros, con inicio directo coherente al retirar Agenda.
- **Dueño probable:** CalendarUI editor/selección, CalendarDomain prepareStart, DesktopComposition y Sessions.
- **Aceptación:** seleccionar un plan profundo/superficial muestra su intervalo y minutos; iniciar crea una única sesión con vínculo y tipo correctos y abre Sesión. Personalizar duración no modifica el plan original. Con sesión activa no se inicia otra; ante evento cambiado/borrado no arranca una copia obsoleta. Inicio futuro/anticipado respeta la política explícita ya existente y la explica.

### R16 · Evitar cambios de minutos por gesto vertical accidental

- **Tiempo:** 4:19–4:25; secuencia visible 4:14–4:28. **Tipo/prioridad:** interacción, P1.
- **Dicho:** al mover arriba/abajo manteniendo pulsado ahí cambia el tiempo y no lo quiere.
- **Visual:** el valor salta entre varios minutos con el puntero sobre o cerca del dial, después de cerrar la sesión breve. También hay desplazamiento de contenido. El vídeo no aporta tipos NSEvent, así que no distingue con certeza rueda/trackpad, arrastre o combinación.
- **Esperado:** scroll o arrastre vertical no intencional no edita duración; giro deliberado del aro y editor explícito siguen disponibles.
- **Dueño probable:** SessionUI NativeDial/DialInteraction; consumidor de cambios en Sessions y layout/scroll compuesto.
- **Aceptación:** reproducir por separado rueda/trackpad vertical sobre centro/aro/fondo, arrastre vertical iniciado fuera del aro y giro intencional. Los primeros no cambian configuración; el giro/editor sí y permiten teclado. En activo/preparado/cronómetro se mantienen bloqueos de duración. Documentar qué evento reproducía el síntoma antes de elegir la corrección; no basta cambiar una propiedad del dial.

### R17 · Mantener geometría del reloj al mostrar contenido secundario

- **Tiempo:** 4:25–4:46; 4:34–4:56. **Tipo/prioridad:** preferencia visual, P2.
- **Dicho:** no le gusta que eso se haga más pequeño al usar Agenda.
- **Visual:** varias aperturas desplazan el dial hasta recortarlo en la parte superior; en otros estados el dial se reduce y el CTA se mueve. «Más pequeño» no debe reducirse a un único diámetro: también hay desplazamiento/recorte.
- **Esperado:** contenido secundario no encoge ni esconde el control principal inesperadamente.
- **Dueño probable:** SessionUI SessionLayout/SessionContextLayout, DesktopComposition y AppShell reserva de bounds.
- **Aceptación:** después de retirar Agenda, comparar reposo, bloque preparado, inicio, pausa, cierre, aviso y mensaje de error: reloj y controles esenciales permanecen legibles y estables en la ventana habitual y compacta. El scroll deliberado puede desplazar contenido, pero abrir/cerrar una opción no salta la posición ni reduce la esfera sin necesidad.

### R18 · Conservar la utilidad de «Mover siguiente», simplificando su encaje

- **Tiempo:** 4:46–4:56, enlazado con 4:56–5:08. **Tipo/prioridad:** positivo condicionado/UX, P2.
- **Dicho:** lo del siguiente no está mal, pero tampoco termina de convencerle; reconoce que está indicando lo que no le gusta sin definir una solución.
- **Visual:** vuelve a las acciones de solape; no completa un movimiento externo en este segmento.
- **Esperado:** conservar la capacidad útil, con propósito y efecto claros y menos presencia permanente. No interpretar la valoración tibia como exigencia de borrar la función.
- **Dueño probable:** CalendarUI preparación; CalendarDomain moveFollowing y CalendarAdapter escrituras.
- **Aceptación:** desde un conflicto relevante se llega a mover la ocurrencia propia sin invitados, con destino/efecto y opción de deshacer; cancelar no escribe. No se ofrece para ajenos/invitados ni se mueve una serie entera. Revalidar cambios externos y fallo; no dar el servicio real por probado con el doble offline.

### R19 · Conservar el objetivo de Sesión

- **Tiempo:** 5:08–5:19. **Tipo/prioridad:** positivo, Conservar.
- **Dicho:** «En qué vas a trabajar» no está mal.
- **Visual:** escribe, borra y sitúa el cursor en el campo; la edición ahora es posible.
- **Esperado:** mantener el objetivo opcional y editable. La petición posterior de quitar «objetivo» pertenece al resumen de Historial, no a eliminar este campo.
- **Dueño probable:** SessionUI SessionObjective y Sessions configuración.
- **Aceptación:** escribir/seleccionar/reemplazar texto y empezar guarda el objetivo confirmado; se puede empezar vacío. Los refresh no roban texto ni selección durante edición. No quitarlo al retirar «Por objetivo».

### R20 · Deseleccionar/desenfocar objetivo al pulsar fuera

- **Tiempo:** 5:08–5:19. **Tipo/prioridad:** foco, P2.
- **Dicho:** al pulsar fuera no se deselecciona y quiere que lo haga.
- **Visual:** el contorno de edición y cursor permanecen tras desplazarse/pulsar fuera; después se observa texto seleccionado aun al operar otros controles.
- **Esperado:** un clic en fondo no interactivo finaliza la edición sin borrar el objetivo; otros controles reciben su foco de forma coherente. No ocultar indiscriminadamente foco de teclado.
- **Dueño probable:** SessionUI SessionObjective/SessionFocus y host AppShell.
- **Aceptación:** escribir, seleccionar parte, clicar fondo: desaparecen caret/selección activa y contorno de edición; texto confirmado conservado. Tab vuelve a permitir editar con foco visible. Clic en modo, música y navegación funciona a la primera, sin reponer una selección anterior tras refresh.

### R21 · Igualar extensión visual, hover, press y selección del selector de modo

- **Tiempo:** 5:19–5:49; contexto hasta 5:53. **Tipo/prioridad:** interacción visual, P2.
- **Dicho:** el control parece ocupar una región entera al pulsarlo, pero después solo una parte pequeña; quiere que sea entero de forma consistente.
- **Visual:** los recortes a 8 fps muestran resalte ancho de hover/press y cápsula seleccionada más estrecha alrededor del texto. Se alternan ambos modos repetidamente. Es una diferencia de extensión/feedback, no evidencia suficiente de un hit target roto.
- **Esperado:** cada mitad del selector tiene una región visual y accionable coherente, y la selección cubre esa mitad con los mismos márgenes que la interacción. No pintar el selector entero como si ambos modos estuvieran activos.
- **Dueño probable:** SessionUI SessionModeHighlight, SessionButton/ModeTrack y layout de los botones.
- **Aceptación:** capturar reposo, hover, press mantenido, selección y retarget en ambos sentidos. La cápsula llena la mitad elegida de forma uniforme; no se contrae a una pastilla de texto al soltar. Cualquier punto de esa mitad activa el mismo modo, con teclado/valor accesible coherentes. Verificar Reduce Motion y fallo de persistencia sin anunciar un modo no confirmado.

### R22 · Mejorar la transición Profundo / Superficial

- **Tiempo:** 5:49–6:01. **Tipo/prioridad:** preferencia de motion/consistencia, P2.
- **Dicho:** tampoco le gusta la transición entre ambos tipos.
- **Visual:** hay subrayado de selección y resalte de botón bajo el puntero; al alternar se cruzan señales distintas. No se puede deducir una duración ideal pedida por Ángel.
- **Esperado:** cambio discreto y coherente con la familia de selectores; estado actual claro sin salto ni doble selección aparente.
- **Dueño probable:** SessionUI selección de tipo y botones; Sessions posee tipo confirmado.
- **Aceptación:** alternancias rápidas y mantenidas reflejan un único tipo actual; hover no se confunde con selección y no desplaza texto/controles. Estado final coincide con configuración/sesión, con Reduce Motion y rollback. El coordinador puede adoptar el patrón consistente de R21, sin exigir que todas las superficies usen una animación nueva.

### R23 · Simplificar Historial en conjunto

- **Tiempo:** 6:01–6:35. **Tipo/prioridad:** UX, P2.
- **Dicho:** hay muchas cosas complejas; quiere hacerlo más simple y quitar elementos.
- **Visual:** gráfico, desglose, opciones, tabla por objetivos y lista de sesiones requieren varios desplazamientos.
- **Esperado:** tiempo y sesiones legibles sin varios niveles de resumen que compiten. La retirada de un bloque no justifica perder edición/borrado/restauración.
- **Dueño probable:** HistoryUI; Progress conserva agregación/exportación.
- **Aceptación:** en la ventana habitual se distingue resumen de tiempo y acceso a sesiones recientes. Datos largos/cero/muchos registros no hacen crecer controles repetidos; las acciones secundarias se revelan por contexto y son operables por teclado. Total, tipos y acciones no cambian por simplificar presentación.

### R24 · Retirar «Por objetivo» del Historial visible

- **Tiempo:** 6:08–6:26. **Tipo/prioridad:** preferencia explícita, P2.
- **Dicho:** depende demasiado de títulos libres parecidos; casi lo quitaría por poca utilidad.
- **Visual:** señala varias agrupaciones con nombres similares y el resumen «Por objetivo»; no está señalando el campo del objetivo en Sesión.
- **Esperado:** retirar esa agrupación de la interfaz de Historial, sin sustituirla por otra taxonomía compleja ni borrar objetivos de los registros.
- **Dueño probable:** HistoryUI ProgressLayout/HistoryObjectiveRow; Progress solo si se retira trabajo de agregación que ya no tenga consumidores.
- **Aceptación:** no aparece tabla/periodos/Otros por objetivo al entrar ni tras refresh; siguen existiendo títulos guardados en sesiones y exportación. Los totales temporales y tipos coinciden antes/después sobre el mismo fixture. Verificar consumidores antes de eliminar APIs o estado histórico.

### R25 · Reducir densidad y repetición de la lista de sesiones

- **Tiempo:** 6:23–6:35. **Tipo/prioridad:** UX, P2.
- **Dicho:** «esto igual» y muchísima cantidad que habría que ajustar de otra forma; le resulta complejo.
- **Visual:** desplaza la lista de sesiones con título, fecha, duración, selector de tipo, Eliminar y Editar repetidos por fila. El referente final es esa lista, no solo la tabla anterior.
- **Esperado:** conservar historial útil con filas fáciles de recorrer y detalle/acciones a demanda.
- **Dueño probable:** HistoryUI filas/scroll; Sessions HistoryAPI para mutaciones.
- **Aceptación:** con muchas sesiones y títulos largos, fecha/duración/tipo se leen sin una botonera repetida dominante. Abrir detalle, editar tipo/nota, borrar y deshacer siguen funcionando con identidad estable, errores y foco devuelto. La paginación/«Ver anteriores» no pierde acceso a registros.

### R26 · Dar más espacio y jerarquía a la rejilla de Calendario

- **Tiempo:** 6:51–7:08. **Tipo/prioridad:** preferencia visual principal, P2.
- **Dicho:** la pantalla está sobrecargada; lo principal es el calendario y debería ser más grande.
- **Visual:** cabecera, cuatro botones, aviso, prioridades, encabezados y banda de revisión dejan una franja reducida de horas visible y requieren scroll.
- **Esperado:** la rejilla gana altura útil retirando/reubicando elementos secundarios, sin exigir agrandar la ventana personal.
- **Dueño probable:** CalendarUI CalendarLayout y AppShell bounds; reutilizar cabecera/menús.
- **Aceptación:** comparar el mismo fixture y tamaño antes/después: se ve más intervalo temporal y los bloques mantienen proporción/legibilidad; no basta aumentar escala de todo. Selección, creación por clic/arrastre, edición, ahora, navegación y scroll se conservan sin solapes.

### R27 · Reducir la botonera permanente de Calendario

- **Tiempo:** 6:57–7:08. **Tipo/prioridad:** preferencia explícita, P2.
- **Dicho:** enumera Nuevo bloque, Deshacer, Calendarios y Actualizar; no quiere tantos botones porque añaden complejidad.
- **Visual:** señala la fila superior, que mantiene cuatro cápsulas al mismo nivel.
- **Esperado:** menos acciones siempre visibles; alta por rejilla y acciones secundarias en un acceso contextual coherente. Deshacer debe aparecer cuando haya una operación relevante, sin quitar la capacidad de recuperación.
- **Dueño probable:** CalendarUI herramientas/navegación; CalendarDomain mantiene selección/sync/undo.
- **Aceptación:** la vista inicial carece de la fila de cuatro botones equivalentes. Se puede crear por rejilla/teclado, cambiar calendarios, refrescar y deshacer cuando procede. Estados desconectado/permiso denegado/carga/error tienen acceso a resolver o reintentar sin recuperar ruido permanente.

### R28 · Quitar o aclarar la fila de prioridades redundante

- **Tiempo:** 6:57–7:08. **Tipo/prioridad:** comprensión/simplificación, P2.
- **Dicho:** «Elige tus prioridades» y «Elegir» le resultan raros y no sabe para qué sirven.
- **Visual:** señala ambos textos en la misma fila; no llega a completar la selección de prioridades en este vídeo.
- **Esperado:** retirar la invitación redundante del plano principal. Si se conserva prioridad, debe ser una propiedad comprensible del bloque, no un paso previo obligatorio.
- **Dueño probable:** CalendarUI CalendarLayout/editor; CalendarDomain prioridad/progreso local.
- **Aceptación:** sin prioridades no hay dos llamadas redundantes ni fila vacía; se puede trabajar sin configurarlas. Al consultar un bloque, el significado de prioridad y su alcance local son claros; cambiarla no altera duración ni resultado. Los valores anteriores no se borran al ocultar el resumen.

### R29 · Hacer comprensibles y contextuales los resultados

- **Tiempo:** 7:08–7:23; enlaza con R04. **Tipo/prioridad:** comprensión/feedback, P2.
- **Dicho:** señala los estados, en particular «No hecho», como elementos raros dentro de una pantalla demasiado cargada.
- **Visual:** prueba Parcial, Completado y No hecho; cambia el check del bloque y el mensaje. «Completado» mantiene el énfasis lima como acción incluso cuando el mensaje dice No hecho, lo que puede confundirse con el estado elegido. Esto último es observación del revisor, no una acusación verbal explícita.
- **Esperado:** resultados opcionales dentro del detalle, diferenciando acción disponible y resultado guardado. No eliminar silenciosamente estados existentes por resultar complejos.
- **Dueño probable:** CalendarUI revisión; CalendarDomain updatePlan/outcomes.
- **Aceptación:** cada estado guardado se identifica inequívocamente, incluido Por revisar; un botón de acción no aparenta un resultado distinto al actual. Cambiar, limpiar y reabrir conserva el resultado; no modifica tiempo real y muestra error/rollback si no guarda. Reutilizar R04 para liberar la rejilla.

### R30 · Conservar cierre/borrado del registro de prueba y recuperación

- **Tiempo:** 4:06–4:38. **Tipo/prioridad:** recorrido observado, Conservar.
- **Dicho:** quiere quitar el registro de unos segundos creado durante la demostración.
- **Visual:** inicia, pausa, termina, entra en Historial, encuentra ese registro y lo elimina; aparece confirmación y Deshacer.
- **Esperado:** seguir pudiendo corregir un inicio accidental, sin que la simplificación de Historial o Calendario lo impida.
- **Dueño probable:** Sessions cierre/HistoryAPI, HistoryUI, CalendarDomain compensaciones.
- **Aceptación:** cerrar una sesión breve, localizarla por identidad, borrarla y deshacer restaura exactamente registro, tipo y vínculo, sin duplicar ni borrar el plan original. El vídeo no muestra una restauración completa ni acredita sincronización externa: esa comprobación sigue pendiente.

### R31 · Diseñar para el tamaño habitual de trabajo

- **Tiempo:** 7:08–7:30. **Tipo/prioridad:** restricción de diseño, P1 para aceptación.
- **Dicho:** normalmente trabaja con ese tamaño de ventana; todo debe ajustarse a él.
- **Visual:** mantiene la misma ventana principal al señalar Calendario. El archivo mide 1278×1518 píxeles y contiene margen/fondo de escritorio: esas cifras no son puntos de ventana. No se deduce un tamaño compacto exacto ni soporte móvil.
- **Esperado:** resolver densidad en la ventana habitual, no mediante maximización. Reutilizar tamaños normal/compacto del proyecto.
- **Dueño probable:** CalendarUI/HistoryUI/SessionUI; AppShell y DesktopComposition bounds.
- **Aceptación:** recorridos en 560×660 y 420×520 puntos, más ancho intermedio si cambia el reparto de controles, claro/oscuro y texto largo. En el tamaño normal no exigir ampliar para ver agenda temporal/acción principal; no activar ventanas personales ni usar entrada global para comprobarlo.

### R32 · Cierre del feedback y cola completa

- **Tiempo:** 6:35–6:51 y 7:23–7:30,667. **Tipo/prioridad:** cobertura, sin petición nueva.
- **Dicho:** comenta que no ha sido del todo claro y finaliza el feedback; vuelve antes de acabar para añadir la sobrecarga de Calendario y el tamaño habitual.
- **Visual:** navega por opciones/pestañas y finalmente vuelve a Sesión. La pista visual termina en 7:28,265, el audio continúa hasta el fin.
- **Esperado:** conservar el alcance hasta la cola del archivo.
- **Dueño probable:** coordinador de revisión/cobertura; sin cambio de producto.
- **Aceptación:** no omitir el último bloque de Calendario por el primer cierre verbal; no convertir toda navegación exploratoria en una petición. Cubierto con R26–R31 y registro local de cola, sin inventar otra funcionalidad.

### R33 · Observación adicional: avisos de Calendario fuera de contexto

- **Tiempo:** aproximadamente 5:20–7:28,265, visible también en Historial. **Tipo/prioridad:** observación visual relacionada, P2; no petición verbal independiente.
- **Dicho:** no hay una petición específica sobre ese mensaje; se relaciona con el exceso general de elementos.
- **Visual:** el aviso sobre recurrencias de Calendario permanece en el pie de Sesión/Historial y llega a repetirse con otro texto equivalente dentro de Calendario.
- **Esperado:** mensajes asociados a la operación y superficie pertinentes, sin duplicación persistente ni contenido de calendario en el pie de Sesión sin contexto.
- **Dueño probable:** CalendarUI mensajes y AppShell/ DesktopComposition transporte de avisos.
- **Aceptación:** provocar el caso de recurrencia con fixture, salir de la superficie y volver: el mensaje útil sigue accesible en su contexto, sin duplicados globales o huecos reservados permanentes. No ocultar errores pendientes reales del ledger para obtener una pantalla limpia.

## Ambigüedades resueltas por contexto y límites

**A1 — «Que se junten» (R02).** La dirección es relacionar y reducir duplicación. Filtro, agrupación o relación visual son ejemplos de Ángel, no tres requisitos simultáneos. El coordinador puede resolver con una presentación integrada y detalle; no debe fusionar registros ni perder horarios. Identidad por plan, nunca por título parecido.

**A2 — «Como hecho» (R06–R07).** El contexto mezcla trabajo retrospectivo y actividad personal. Se propone un alta explícita de intervalo real para trabajo y una marca de ocurrido para no laboral. Es la interpretación más completa del recorrido, no evidencia de que Ángel haya elegido una nueva estructura de persistencia. Antes de implementar variantes, Astra fija el contrato de procedencia manual, minutos efectivos explícitos y ausencia de duplicados. Marcar Completado por sí solo nunca equivale a registrar todo el intervalo como trabajado.

**A3 — «Lo de atrás» (R10).** La retranscripción no da una formulación técnica; las imágenes sí muestran cambios del borrador y de la rejilla. El síntoma es firme; la causa de hit testing/responder no está diagnosticada. No atribuirlo automáticamente a la causa corregida en el vídeo antiguo.

**A4 — «Se actualiza la hora» (R16).** Por la imagen se refiere al valor de minutos del dial, no a que se haya demostrado una escritura del horario del evento. No se puede saber el NSEvent concreto desde un MOV. Repro separada de rueda, arrastre y scroll requerida.

**A5 — «Volver al siguiente» (R14).** Contexto compatible con recuperar la alternativa y la preparación previa. Cubrir ambos con una acción reversible y conservar el bloque, sin dos soluciones competidoras ni nueva pregunta al usuario.

**A6 — «Entero» (R21).** Se refiere al área de una opción del selector, comparando hover/press con selección. No solicita cubrir las dos opciones a la vez. Los recortes ampliados sustentan esta lectura. La latencia exacta del cambio no se mide en esta revisión.

**A7 — «Quitar objetivo» (R24).** Se refiere a la agrupación por títulos de Historial. El objetivo de Sesión recibe valoración positiva inmediatamente antes (R19); retirarlo sería contrario al contexto.

**A8 — Tamaño (R31).** Es una restricción de uso real, sin medida en puntos proporcionada. Los presets 560×660/420×520 sirven como matriz del proyecto; no confundir el tamaño del MOV ni una reducción visual durante un gesto del sistema con la elección de una nueva ventana mínima.

**A9 — Audio.** ASR devuelve términos deformados en el título de trabajo superficial y alguna palabra de enlace; no tienen efecto en el requisito y no se copian como citas literales. Los tres recortes no contradicen la lectura principal. Ni frases dubitativas ni silencios se convierten en aprobaciones de un diseño concreto. La autorización posterior sí permite resolver e implementar sin consulta adicional.

## Revisión de UX aplicada y límites del método

Skills consultadas: `angl-development` y sus guías de UI/delegación, `diagnosing-bugs`, Impeccable (contexto y playbook critique) y `ux-heuristics`. Métodos aplicados: lectura cronológica completa, separación dicho/observado/hipótesis, prioridad por impacto, heurísticas de visibilidad de estado, control/reversibilidad, reconocimiento y minimalismo. La crítica se hace en contexto único por prohibición del encargo, con contraste independiente pendiente de Astra. La plataforma es nativa AppKit/Metal; no se ejecuta detector web ni se presenta una inspección de DOM como evidencia.

Estimación heurística **del recorrido grabado**, no nota global ni puerta de entrega: **4/10**. Orientación de pestañas y acción principal existen, pero fallan tres diagnósticos relevantes: comprender el estado/efecto de preparar (−2), volver atrás con claridad tras ajustar (−2), y reconocer las opciones sin densidad/confusión (−2). Búsqueda web, móvil y comportamiento sin hover no se puntúan como defectos desde este vídeo. El objetivo para cerrar esas penalizaciones es cumplir R10–R17 y la simplificación R23–R29, no añadir texto instructivo a todas las superficies.

`diagnosing-bugs` exige un bucle rojo antes de diagnosticar causas: aquí no se construye porque el encargo prohíbe implementación/pruebas de la app y pide especificación. Por ello no se pasa a hipótesis de causa ni se declara ningún bug corregido. Las aceptaciones describen el bucle que deberá implementar el trabajador posterior. No se afirma conformidad de teclado, accesibilidad, hardware háptico, servicios reales o rendimiento por leer código/ver vídeo.

El contexto de Impeccable informa que PRODUCT conserva un esquema antiguo y una descripción histórica de WKWebView. El mapa vigente y R5 identifican AppKit/Metal; no se reescribe PRODUCT ni se ejecuta init como efecto lateral de esta revisión.

## Bloques completos, contratos y dependencias para continuar

Cada bloque incluye reproducción/decisión mínima, implementación, corrección y evidencia. El coordinador contrasta primero `full.srt`, las 30 hojas y los recortes señalados; después sigue sin esperar respuesta de Ángel. No fragmentar por archivos ni asignar capas dependientes en paralelo.

| Bloque | Resultado y requisitos | Contrato/estado dueño | Dependencia y primer recorrido comprobable |
| --- | --- | --- | --- |
| B0 · Editor aislado | R10; base de formularios fiable | CalendarUI posee borrador/selección; ninguna mutación del fondo mientras edita; guardar delega al dominio | Primero: título escrito + clic en panel/fondo + cancelar/guardar, con eventos detrás. Resolver antes de ampliar altas. |
| B1 · Actividad y registro real | R03/R05–R09, R01 | CalendarDomain posee categoría/identidad del plan; Sessions posee registro real y procedencia manual; Progress lee. Contrato mínimo de alta atómica/undo/sync/errores antes de repartir consumidores | Depende B0. Primero: intervalo pasado superficial explícito aparece una vez en Realizado/Historial, no altera plan ni activo; no laboral no suma trabajo. Después profundo, no laboral, fecha y fallos. |
| B2 · Preparar e iniciar sin Agenda | R11–R18, R30; conservar R19 | CalendarDomain devuelve preparación revalidada; Sessions posee configuración/activo; DesktopComposition conecta; SessionUI solo intención/presentación | Depende del contrato B1 de categoría. Primero: elegir bloque en Calendario → ver duración → iniciar → pausar/cerrar, plan intacto. Luego solape, ajuste/vuelta, mover/deshacer y eventos externos cambiados. |
| B3 · Entrada y selectores de Sesión | R16/R20–R22/R17 | SessionUI gestos/foco/motion; configuración confirmada en Sessions; mismo contrato de preparación que B2 | Puede investigarse tras fijar B2 sin tocar su composición en paralelo. Primero: scroll vertical no cambia minutos y giro deliberado sí; luego blur, dos selectores y Reduce Motion. |
| B4 · Calendario centrado en la rejilla | R02/R04/R26–R29/R31; R33 contextual | CalendarUI distribución/revisión; CalendarDomain plan/resultado/prioridad; shell solo aviso contextual. Reutilizar familias/tokens/editor | Depende B0/B1 y acuerdo interno de selección/inicio B2. Primero: plan realizado se entiende y detalle permite revisar sin banda fija; después toolbar/prioridad, errores/undo y tamaños. |
| B5 · Historial simple | R23–R25/R30/R31 | HistoryUI presentación/acciones; Sessions HistoryAPI conserva escrituras y recibos; Progress agregación | Depende de B1 si debe representar altas manuales; el retiro de «Por objetivo» se puede preparar sin cambiar su API. Primero: resumen + sesiones, editar/borrar/deshacer la manual y la cronometrada. |
| B6 · Integración/candidata | Todos; conservar R01/R19/R30 | Integrador único DesktopComposition; contratos/manifests y guardas vigentes | Solo sobre combinación congelada. Recorrido completo del vídeo con fixtures anonimizados, revisión de renders ocultos y puerta por impacto vigente. Candidata verificada; instalación diferida. |

Contratos de operaciones que el coordinador debe fijar con el trabajador antes de ampliar:

- **Alta real:** entrada de intervalo/tipo/título/tiempo efectivo explícitos, ID estable y procedencia manual; salida de registro durable; consumidores Realizado/Historial/Progress/sync. No escribir un plan al pulsar Registrar, no inventar tiempo al valorar, no alterar activo. Fallo atómico y reintento sin duplicación; deshacer/restaurar por ID. Decidir política de solapes con registros existentes y advertencia/edición, sin sumar dos veces un mismo registro.
- **Categoría:** conservar identidad de evento/ocurrencia/serie y alcance visible; elegir no laboral no oculta ni borra el evento. El tipo no se filtra al título externo. Reevaluar inicio/contadores tras cambios; preservar defaults de documentos antiguos sin migración masiva de servicios externos.
- **Preparar/iniciar:** entrada de ocurrencia/versiones actuales y duración confirmada; salida de una sesión ligada. Permisos/readonly/invitados y cambios externos se revalidan en el dominio. Recuperar ajuste anterior no mueve eventos; mover es una operación distinta, limitada a ocurrencia propia sin invitados, con undo y fallo recuperable.
- **Editor:** entrada de una copia identificada + versión, borrador propiedad de CalendarUI; salir cancela o confirma una única intención. El fondo no modifica selección ni escribe. Error conserva borrador; evento cambiado durante edición exige tratamiento explícito sin pisarlo.
- **Revisión/presentación:** quitar banda o agregación no borra resultados, prioridades, objetivos ni sesiones. Mantener acceso a correcciones previas y avisos reales; no esconder una cola de sync pendiente para simplificar.

## Verificación posterior que acreditaría la entrega

No se ejecutaron suite, build ni app en esta revisión, por encargo. La revisión documental no necesita correr `check.sh` ni instalar una candidata. Para implementación posterior:

1. Repro nativo oculto y local de R10 y R16, con entrada real al control y salida observable: selección/borrador/configuración/store. Conservar el rojo y el evento que lo provoca; no sustituir clic por setter ni confundir callback con interacción acreditada.
2. Primer recorrido de B1 y B2 de punta a punta, con documento aislado, adapters falsos, reinicio aislado del harness y comprobación de registros/journal/undo. El servicio personal no se consulta. El doble no acredita EventKit real.
3. Matrices ocultas de Sesión/Calendario/Historial en claro/oscuro y normal/compacto, con mismos datos antes/después; secuencias de hover/press/selección/retarget, foco/teclado y Reduce Motion. Comparar área de rejilla y estabilidad geométrica, no solo propiedades. No ventanas visibles ni captura de escritorio.
4. Usar manifests y selector vigente para quick/integration/visual: `swift-calendar-domain`, `swift-calendar-ui`, `swift-session`, `swift-session-features`, `swift-history`, `swift-shell`, `swift-desktop` y persistencia/integración que indiquen los contratos realmente cambiados. No inventar un mapa alternativo ni reducir cobertura por el tiempo de la tarea.
5. Revisar diff, consumidores y renders de la combinación final; registrar review con evidencia verde vigente y cerrar con `zsh scripts/check.sh` sin flags de feedback y `deliveryReady:true`. Conservar grupos verdes cuya evidencia siga válida. No editar durante la pasada final ni añadir una completa rutinaria tras cambiar de agente.
6. Candidata con firma estable y manifiesto/recibo coincidentes. No tocar la instalación activa. La aceptación física de hápticos y experiencia personal queda separada, cuando se pueda hacer sin interrumpir al usuario; no defender este vídeo con watchdogs sintéticos ni dar 60 fps por un callback.

## Registro de cierre de esta revisión

Se cubren todos los intervalos contiguos de 0 a 7:30,667146 en `coverage.json/csv`, con ASR completo, 30 hojas de secuencia y 51 ampliaciones realmente vistas. No hubo pruebas de producto, cambios funcionales, instalación, intervención en la app activa, red ni servicios personales. La lectura de código fue solo orientativa; falta reproducción para atribuir causas.

Medidor local ejecutado **una vez**, retorno 0, resultado de revisión `passed`: `/tmp/deepwork-video-153440-review-usage.json`. Ventana 14:45:37Z–15:00:28Z; cierre documental/commit y traspaso posteriores quedan fuera. Su ventana es **compartida**, no consumo individual del revisor ni ahorro causal; no sumar con otras ventanas solapadas. Resultado de la tarea de revisión puede ser passed aunque las correcciones estén pendientes, porque se entrega inventario y evidencia, no una reparación. El JSON recoge sus limitaciones locales; no convierte el contraste de Astra o la implementación pendiente en tareas ya realizadas. Comprobación documental: 33 IDs con campos completos, cobertura contigua y 30+51 hojas existentes; el primer chequeo detectó etiquetas incompletas en la entrada de cobertura R32 y se corrigieron. ASR completo: 20,66 s según su log; no representa todo el tiempo de revisión. Extracción/ASR/contactos/ampliaciones retornaron 0. Sin suite/build por alcance expreso. El commit se comunica al coordinador junto al informe.
