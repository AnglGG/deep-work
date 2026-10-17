# Deep Work

App local de macOS para abrir, definir un objetivo y empezar una sesión con ruido blanco. Diseño monocromo con modo claro y oscuro. Sin telemetría propia ni servidor en ejecución. Ruido y música local funcionan sin conexión; YouTube usa un reproductor propio oculto y requiere internet.

## Usar

Abre `~/Applications/Deep Work.app`. Elige un tiempo rápido (25, 45, 60 o 90 minutos) o pulsa el reloj para editar la duración (de 1 a 1440 minutos). El objetivo es opcional: puedes pulsar Empezar directamente (`⌘ ↵` empieza, pausa o continúa). Para cambiarla, pulsa el reloj, escribe los minutos y confirma con Intro; Esc cancela. También puedes ajustar un minuto con ↑/↓ (cinco con Mayús). Las sesiones sin objetivo aparecen como «Deep work» en el historial y el notch.

- **Cuenta atrás única.** Durante la sesión solo quedan el objetivo, el reloj y una línea de progreso. Pausar, Distraído y Terminar se ocultan a los 2,5 s sin mover el ratón y reaparecen al moverlo.
- **Notch.** Mientras hay sesión, una cápsula negra fusionada con el notch muestra el anillo de progreso y el tiempo restante, también sobre apps en pantalla completa y en todos los escritorios. Al pasar el ratón se despliega con el objetivo y los controles. La fila inferior permite elegir ruido o música, ajustar el volumen y cambiar de pista. En pausa muestra Ⅱ; al terminar, «Hecho» (púlsala para valorar). En pantallas sin notch aparece centrada arriba. Se desactiva en el menú de la app → «Contador en el notch».
- **Distraído** suma una marca sin parar el reloj (`⌘D`). `⌘.` termina la sesión y abre la valoración. Los atajos de sesión no actúan mientras escribes la valoración.
- **Sonido.** El botón del pie reproduce o pausa; la flecha abre ruido marrón, rosa, blanco, música local, YouTube o silencio, el volumen y «Mantener el sonido en pausa». La reproducción nativa de macOS funciona con la ventana oculta; los ruidos se generan en el Mac. La pausa manual del sonido y la pausa del temporizador son independientes.
- **Música sin YouTube.** Elige Música: incluye una interpretación de Bach por Darrell Jacobi y «Cylinder Five» de Chris Zabriskie. Se reproducen en lista continua sin conexión. «Añadir archivos…» importa tus bandas sonoras o música clásica en MP3, M4A, AAC, WAV, AIFF o CAF sin protección. Se copian a la biblioteca de la app; puedes mover los originales después. Seleccionar otra pista durante una pausa conserva el silencio. Créditos y licencias en el menú de la app → «Créditos de la música…» y en [music/CREDITS.md](music/CREDITS.md).
- **Tu lista de YouTube.** Elige YouTube y pulsa Reproducir sonido o empieza una sesión. La lista «Best movie soundtracks for studying» se reproduce en un WKWebView propio, invisible y fuera de pantalla, sin abrir ni controlar el navegador y sin activar ventanas. Ventana y notch permiten pausar, continuar, anterior, siguiente y volumen. Cada sesión nueva empieza desde el segundo 0 en el siguiente vídeo de una bolsa aleatoria persistida: recorre toda la lista sin repetir y vuelve a barajar evitando repetir el último. Pausar y continuar en la misma sesión conserva vídeo y segundo, también tras reiniciar la app. Anterior vuelve al historial real de esa sesión (sin anterior, reinicia el actual); siguiente, fin y errores avanzan por la bolsa. Previsualizar fuera de sesión también avanza por ella, para que la próxima sesión no repita la última canción escuchada. Si cambia la lista, conserva el orden de los IDs supervivientes y añade los nuevos barajados. El reproductor se crea solo al reproducir y se destruye al cambiar de fuente; su almacén web no es persistente. Sin conexión muestra «Sin conexión con YouTube» y hace como máximo dos reintentos automáticos; puedes reintentar desde el panel. Los vídeos no disponibles (100/101/150/2/5) se saltan con un límite de una vuelta a la lista. No se cambia a otra fuente automáticamente. El cierre y la suspensión fuerzan la pausa aunque hayas elegido mantener el sonido.

  **Uso personal decidido por Ángel:** la reproducción oculta del reproductor incrustado es contraria a las políticas de la API de YouTube, que exigen un reproductor visible de al menos 200 × 200. Véanse [políticas](https://developers.google.com/youtube/terms/developer-policies) y [requisitos del reproductor](https://developers.google.com/youtube/iframe_api_reference). No se eliminan anuncios; con una cuenta sin Premium puede haber anuncios. El almacén efímero no conserva una sesión de cuenta de YouTube.

- **Hoy** muestra el total del día frente a la meta diaria (3 h por defecto; se cambia en Progreso).
- **Entrenamiento.** Para los tiempos rápidos, tras dos sesiones completas y profundas de la misma duración se sugiere el siguiente escalón; tras una sesión dispersa o abandonada (<60 %), el anterior. Al guardar, la duración sugerida queda seleccionada. Las duraciones personalizadas se conservan tal como las elegiste.
- **Cierre.** Un toque en Dispersa, A ratos o Profunda guarda la sesión; la nota es opcional. «Seguir trabajando» vuelve a pausa conservando tiempo y nota si aún no se ha alcanzado la duración objetivo. «Descartar» permite deshacer durante 8 s desde el aviso de estado. Empezar otra sesión cierra esa oportunidad.
- **Progreso.** Horas de la semana con marcas de conteo (una por hora), días con la meta cumplida, barras de 7 días con una marca de la meta y la lista de sesiones. Cada sesión permite «Eliminar» y deshacer durante 8 s.
- La apariencia sigue al modo claro u oscuro del Mac. La barra de menús muestra el tiempo restante.

El campo de objetivo sugiere los últimos 8 objetivos únicos del historial, del más reciente al más antiguo.

Las pausas no suman tiempo. Cerrar la ventana pausa y detiene el sonido; minimizarla u ocultarla permite seguir. Suspender el Mac pausa. Tras un cierre inesperado la sesión se recupera pausada. Al terminar suena un aviso.

## Datos

`~/Library/Application Support/Deep Work/state.json` contiene historial, ajustes y sesión pendiente. Escrituras atómicas. El menú de la app permite abrir la carpeta y exportar el historial como JSON (`⌘ E`). La exportación es una copia para conservar tus datos; esta versión todavía no incluye importación.

`~/Library/Application Support/Deep Work/Audio/` guarda la música importada, su índice y la caché de ruido. El historial exportado no incluye los archivos musicales. Las grabaciones incluidas viajan dentro del bundle de la app, con sus créditos. La importación recibe archivos de audio; los enlaces de YouTube se reproducen mediante la opción separada de YouTube, sin descargar las canciones.

## Desarrollo

AppKit + WKWebView del sistema y HTML/CSS/JavaScript sin dependencias externas. La cápsula del notch es SwiftUI nativo (`native/notch.swift`); `native/audio.swift` usa AVAudioPlayer para ruido y música. `native/youtube.swift` aloja la IFrame API en un WKWebView oculto con almacén efímero; un Timer nativo consulta estado y tiempo porque los intervalos JS se congelan en páginas ocultas. La vista web conserva Web Audio como alternativa para el navegador. Requiere las herramientas de desarrollo de Apple para compilar. El binario se genera para la arquitectura del Mac que lo compila.

```sh
zsh scripts/build.sh
zsh scripts/verify.sh
open 'build/Deep Work.app'
```

Node se usa para comprobar sintaxis y ejecutar pruebas unitarias sin dependencias. No es necesario para ejecutar la app. La firma es local, sin notarización para distribuirla a otros equipos.

Las comprobaciones ejecutan la interfaz real dentro de WKWebView con datos aislados en `verification/runtime/`, incluidos audio, temporizador, pausas, revisión, historial, reinicio, tema y recuperación. El modo de prueba impide activar la app y no muestra sus ventanas; cada ejecución falla si macOS comunica que ha pasado al primer plano. Para suspensión se emite la notificación de macOS sin suspender físicamente el equipo. El caso de fin del temporizador adelanta el reloj de prueba; no requiere esperar 25 minutos. Se conservan JSON y capturas. El modo de verificación solo se activa al ejecutar el binario con `--verify`. `--notch-snapshots <dir>` dibuja la cápsula fuera de pantalla en sus estados.

La red de seguridad permite iterar por grupos sin ejecutar el resto:

```sh
scripts/verify.sh --list
scripts/verify.sh unit
node --test tests/unit/session.test.js
scripts/verify.sh music
scripts/verify.sh custom calendar
scripts/verify.sh  # suite completa al terminar
```

Cada grupo e2e incluye restauraciones, fixtures, aserciones, sintaxis JavaScript, plist y firma. `unit` funciona sin compilar ni lanzar la app y se ejecuta primero en la suite completa. Recompila con `zsh scripts/build.sh` cuando cambies `native/` o `web/`. El runner está en `verification/runner.py`. Un grupo desconocido falla antes de lanzar la app. Las evidencias incluyen `summary.json` con el total por grupo.

En `--verify` sin `--live-notch`, el item de la barra de menús es invisible y `LocalAudioController` fuerza ganancia real cero, conservando el volumen lógico solicitado. Los informes comprueban `menuBar.isVisible:false`, `nativeAudio.outputMuted:true`, `nativeAudio.outputGain:0` y `becameActive:false`. Música comprueba además volumen lógico 7 con salida cero. El texto y tooltip del contador siguen probándose. No se modifica el volumen del sistema. La suite completa genera las imágenes del notch con un `NSHostingView` fuera de pantalla y acredita ausencia de ventanas visibles/activación en `notch-snapshots.json`; los grupos aislados omiten ese paso. Las pruebas en vivo siguen fuera de este comando.

La web usa módulos ES por dominios servidos desde el bundle mediante `deepwork://app/`; el mapa y las dependencias están en [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

Estrategia, cobertura observada y decisiones futuras: [docs/TESTING.md](docs/TESTING.md), [docs/TECH-DEBT.md](docs/TECH-DEBT.md) y [plan](docs/IMPROVE-CODE-QUALITY-PLAN.md).

`youtube.js`, `youtube-restore.js`, `youtube-shuffle.js` y `youtube-shuffle-restore.js` recorren el puente real, los controles del notch, reproducción/pausa/pistas/volumen, errores de vídeo, reintentos acotados, destrucción del reproductor, pausas de sesión/cierre/suspensión y persistencia tras reiniciar. `youtube-stub.js` inyecta un `YT.Player` local sin red; `--verify` siempre usa este doble, incluso si se añaden argumentos de prueba real. La suite de bolsa recorre dos ciclos completos de 91 IDs y comprueba nuevas sesiones, cambios de lista, historial, previsualización y persistencia entre procesos. Estas pruebas no acreditan sonido ni red de YouTube.

La prueba opcional `python3 verification/run-live.py youtube`, fuera de `verify.sh`, usa red y datos aislados. Ejecuta el binario de build con `--youtube-live-test`, volumen del reproductor 0 sin silenciar, y exige dos sesiones con IDs iniciales distintos, comienzo cerca de 0 s, estado playing, avance ≥10 s en 20 s en cada una, reproductor oculto y `becameActive:false`. No toma foco, ratón ni teclado, ni modifica el volumen del sistema. Guarda tiempos, muestras, JSON y captura en `verification/runtime/<fecha>-youtube-shuffle/`.


`audio.js` comprueba el avance real del reproductor nativo, pausa y bucles de diez segundos con ganancia cero. `native-audio.swift` verifica la señal PCM, el cruce real del bucle, la lista automática, importaciones, errores y persistencia. `music.js` y `music-restore.js` recorren los controles del notch por su puente nativo, importan datos aislados y comprueban la reproducción tras retirar el archivo original y reiniciar. `motion.js` comprueba las animaciones de entrada/cierre y emula la regla CSS de movimiento reducido, sin cambiar los ajustes del Mac. El notch nativo respeta `accessibilityReduceMotion`.

La prueba separada `verification/run-live.py` **sin el argumento youtube** usa pantalla completa, ratón y captura de pantalla; **solo debe ejecutarse cuando el usuario haya cedido el control**. No forma parte de `verify.sh`. Está calibrada para la pantalla de 1470 × 956 puntos de este Mac; requiere permisos de Accesibilidad y Grabación de pantalla. Compila primero `verification/mac-input.swift` y `verification/fullscreen-fixture.swift` con `xcrun swiftc`, con salida respectivamente a `build/mac-input` y `build/fullscreen-fixture`. El script abre una ventana temporal propia, pulsa los controles del notch real y restaura el puntero y la aplicación anterior al terminar. `--live-notch` habilita el panel nativo durante esa verificación aislada; `--notch-demo <dir>` es una demostración visual, sin comprobar los controles.

## Alcance inicial

Registra duración y valoración personal, sin inferir automáticamente si has estado concentrado. No bloquea webs. La opción YouTube controla únicamente el reproductor de Deep Work.

## Guardar las sesiones en Calendario

En **Progreso**, activa «Guardar en Calendario» y elige un calendario editable de la cuenta de Google sincronizada en Calendario de macOS. Está apagado por defecto; hasta activarlo no solicita permiso. macOS 14 o posterior pedirá acceso **completo a eventos**, necesario para elegir el destino y borrar eventos. Si se deniega, permite el acceso en Ajustes del Sistema → Privacidad y seguridad → Calendarios y vuelve a activar el ajuste.

Se preselecciona la primera fuente cuyo nombre contiene «Google» o «gmail»; si no existe, el calendario por defecto para nuevos eventos (o el primer editable si aquel no permite cambios). Se conserva `calendarIdentifier`. Si desaparece, se avisa y se usa el predeterminado. El selector muestra calendario y fuente para distinguir nombres repetidos.

Guardar la valoración crea «Deep work · <objetivo>», o «Deep work» sin objetivo. Las fechas son `startedAt` y `endedAt`: el intervalo real incluye las pausas; las notas indican los minutos efectivos, valoración, distracciones y resultado escrito. No hay alarmas. Descartar no crea eventos. Eliminar del historial borra el evento; «Deshacer» lo recrea, incluso si después se apagó el ajuste.

Un fallo nunca impide guardar la sesión local: aparece el motivo en la zona de estado y queda `calendarPending`. Las nuevas sesiones con el ajuste apagado y las antiguas sin vínculo no se sincronizan. Con el ajuste activo, las pendientes se reintentan al abrir la app o volver a activar el ajuste. Los borrados fallidos se conservan en `calendarDeletions` y también se reintentan. Las operaciones se serializan para resolver borrado/deshacer mientras EventKit responde.

Cada sesión vinculada conserva `calendarEvent.externalID` (`calendarItemExternalIdentifier`), `eventID` como respaldo local y `calendarID` del destino. El identificador externo procede del servidor y es adecuado para CalDAV/Google; se contrasta con el calendario porque puede tener varias coincidencias ([Apple](https://developer.apple.com/documentation/eventkit/ekcalendaritem/calendaritemexternalidentifier)). Como ningún identificador garantiza sobrevivir a toda sincronización, una URL `deepwork://session/<UUID>` permite encontrar el mismo evento por su intervalo original, incluso tras un cierre entre guardado y confirmación, evitando duplicarlo. No se escriben credenciales ni se usa la API de Google. La sincronización con Google queda a cargo de macOS.

`native/calendar.swift` usa EventKit, enlazado en `scripts/build.sh`, y el bundle declara `NSCalendarsFullAccessUsageDescription`. En `--verify` se inyecta siempre un backend falso persistido en la carpeta de prueba: **no construye EKEventStore, no pide permisos ni toca calendarios reales**, incluso combinando argumentos de prueba real. `calendar.js`, `calendar-restore.js` y `calendar-appearance.js` prueban el flujo, los fallos, reintentos, reinicio y ambos temas/tamaños. El recorrido de prueba real también se ejecuta contra el falso en la suite.

### Prueba real opcional, con autorización de Ángel

Después de compilar y cuando quieras autorizar el permiso y el evento temporal:

```sh
python3 verification/run-live.py calendar
```

Usa el binario de `build/`, sin instalar ni activar la app, sin ratón/teclado global, navegador ni cambios de volumen. Lee solo el identificador de calendario elegido en los ajustes reales y utiliza datos aislados para la prueba; si no existe elección, aplica la selección por defecto descrita arriba. Solicita permiso si falta, crea un evento temporal de un minuto, comprueba su existencia en EventKit, lo borra y comprueba su ausencia. El bloque de limpieza se ejecuta también si falla una comprobación. Conserva JSON, captura y log en `verification/runtime/<fecha>-calendar-live/`; exige `becameActive:false`. Si se interrumpe el proceso, `state.json` conserva el registro de limpieza. Esta comprobación acredita el almacén local de EventKit, no la llegada al servidor de Google ni su latencia. **No se ejecutó durante la implementación.**
