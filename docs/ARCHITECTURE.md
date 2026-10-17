# Arquitectura de Deep Work

La web se organiza por dominio, con reglas puras, adaptadores y vistas dentro de cada dominio. `main.js` es la raíz de composición: carga el store, conecta callbacks entre dominios, registra órdenes/atajos y tick, y publica el contrato con Swift. No hay bundler, npm, clases de servicio ni contenedor de dependencias.

## Mapa de dominios y capas

```text
web/
  main.js
  index.html / style.css
  state/store.js
  shared/
    format.js / dom.js
    native-bridge.js / native-status.js
    navigation-view.js / notice-view.js
  session/
    session.js
    session-actions.js
    session-view.js / review-view.js
  progress/
    progress.js / progress-view.js
  calendar/
    calendar.js / calendar-client.js / calendar-view.js
  sound/
    sound.js / sound-player.js / sound-view.js
```

| Dominio | Reglas independientes del entorno | Adaptación y presentación |
|---|---|---|
| Sesión | Transiciones que devuelven datos nuevos; elapsed, revisión, validación decimal 1–1440; reloj recibido como argumento | Actions conserva identidad del objeto activo y orden de efectos. Vistas controlan editor, dial, revisión y foco interno de WKWebView |
| Progreso | Fechas locales, siete días, totales, entrenamiento, objetivos recientes y exportación con reloj explícito | Historial, gráfico, meta y borrado/deshacer; sincronización inyectada |
| Calendario | Selección del destino pendiente, selección de escrituras y datos de sesión que recibe EventKit | Cliente serializa solicitudes, reintentos y tombstones; vista muestra selección y avisos |
| Sonido | Selección, intención de reproducción, rechazo de estados obsoletos y preferencias persistidas | Player adapta audio nativo/WebAudio/YouTube y conserva generación de ruido; vista gestiona biblioteca, controles y errores |
| Estado | Forma inicial y migración en `loadState`, sin consultar globals | `createStore` recibe almacenamiento y puente; persiste en store nativo o clave `deep-work-v1` |
| Shared | Formato y presentador del estado nativo | `$`, navegación, aviso/deshacer y transporte nativo |

La construcción del evento (título, notas, fechas y búsqueda por identificador) sigue en `native/Calendar/`: no se duplica en JS. `calendar/eventSession` conserva el payload completo y fija el destino original.

## Regla de dependencias

Los módulos `session.js`, `progress.js`, `sound.js`, `calendar.js` y `shared/format.js` no conocen DOM, window, almacenamiento, WebKit ni adaptadores. Reciben datos y, cuando procede, `now`; devuelven datos. Las vistas importan utilidades puras/DOM y reciben acciones como callbacks desde main. No importan clientes ni players. Los adaptadores importan reglas, nunca al revés. `native-bridge.js` es el único acceso a `webkit` de toda la web.

`tests/unit/architecture.test.js` protege estas dependencias y el acceso único al puente. El estado mutable compartido se mantiene en las capas externas por compatibilidad: los consumidores del contrato pueden modificar `deepWork.state`. Las funciones puras no lo capturan.

## Contratos preservados

`window.deepWork` conserva exactamente state, audio, elapsed, checkpoint, tick, command, exportText, suggestion, audioStatus, musicImported, calendarResult, calendarRequest, syncCalendar y configureCalendar, con getters para state y audio. Swift invoca esas funciones a través de `callWeb`; `window.nativePause` conserva el callback de suspensión/cierre.

`main.js` publica explícitamente las funciones antes globales y getters de state, nativeAudio, source y audioContext que usan los scripts de verificación. Los scripts `verification/*.js` no se han renombrado ni adaptado. La exposición global es solo una frontera de compatibilidad; los módulos se comunican por imports y callbacks, sin consultarla.

## Violaciones restantes y límites

| Ubicación | Situación | Tratamiento |
|---|---|---|
| Núcleos puros web | Sin dependencia exterior detectada por la guarda de arquitectura | Mantener prueba en `unit` |
| `window.deepWork.state` y globals de verificación | Acceso mutable público heredado; excepción consciente de encapsulación en la frontera, no dependencia de los núcleos | Preservado por contrato; retirarlo exige otro encargo |
| Composición / vistas | Render coordinado mediante callbacks y store compartido; interfaz de algunos factories todavía amplia | Deuda de simplicidad, sin service locator; reducir solo con nuevos casos caracterizados |
| `native/` | Separación por dominios, adaptadores Web y composición App | Véase sección nativa; contratos dinámicos y dependencias del sistema conservados |

## Registro de decisiones

| Decisión | Evidencia y motivo |
|---|---|
| Módulos ES sin bundler | `<script type="module" src="main.js">`; Node 24 permite importar los `.js` ES desde las pruebas sin package.json |
| `deepwork://app/` mediante WKURLSchemeHandler | El primer `core` sobre `loadFileURL` no inicializó deepWork (`20261017-141447-781022`). Un segundo diagnóstico con espera acotada confirmó que file tampoco inicializaba en cinco segundos (`20261017-141625-995868`). El esquema del bundle sí ejecutó módulos e imports y pasó core (`20261017-141646-265172`) |
| Espera acotada en el arranque de verificación | Con módulos, didFinish puede preceder a su ejecución; la verificación espera deepWork hasta cinco segundos antes de ejecutar sus scripts. No cambia el contrato JS ni el flujo normal |
| Origen y estado | WKWebView ya usa `nonPersistent`; no había localStorage persistente del origen file que migrar entre procesos. La fuente nativa continúa inyectándose a documentStart. Se mantienen prioridad nativa, fallback y clave `deep-work-v1`; prueba de WKWebView aislada y unitarias verifican ambos caminos |
| Secuencia de extracción | Caracterización antes de extraer, luego shared/format, state, progress, session, calendar, sound y composición; commits separados de pruebas, estructura y documentación |
| Rarezas | Se conservan WEB-01–03 en TECH-DEBT; WEB-04 registra el timeout intermitente de restauración de la segunda suite, de causa no aislada. Ninguna corrección funcional de esas rarezas se mezcla |

Durante la extracción web no se instaló la app, hizo push/merge ni reorganizó Swift. La app normal, sus datos y las integraciones reales permanecen fuera de la verificación de este encargo.

## Revisión cualitativa

Juicio del modelo, no métricas ni porcentaje de cobertura: arquitectura web 9/10 (regla de dependencias comprobada; frontera mutable heredada), simplicidad 8/10 (listas de callbacks amplias), legibilidad 8/10 (algunos renderizadores largos) y seguridad del refactor 9/10 (caracterización, unitarias y e2e; integraciones reales fuera de alcance). Para mejorar: reducir coordinación y renderizadores en otro bloque caracterizado, y mantener las fronteras Swift descritas en la continuación nativa. Estas valoraciones no sustituyen los resultados observados de TESTING y RESULTS.

Puerta final: la primera completa pasó 411 checks; la segunda falló en restauración YouTube y el retry puntual pasó. Los 412 casos finales se comprobaron de forma repartida, sin una tercera completa. Véase `verification/RESULTS.md`; después, la revisión del coordinador ejecutó una completa sobre el HEAD final con código 0 y 412 checks (`verification/runtime/20261017-152437-953268/`); la fase 5 web queda done.

## Arquitectura nativa — fase 5

```text
native/
  App/
    main.swift                 # arranque y composición de runtime
    AppDelegate.swift          # composición de dominios y ciclo de vida
    MainWindow.swift           # configuración de la ventana
    AppMenu.swift              # menús y paneles del delegado
    RuntimeOptions.swift       # valores y efecto de arranque inyectables
  Web/
    WebBridge.swift             # mensajes, respuestas JS, reloj y navegación
    BundleSchemeHandler.swift  # recursos del bundle bajo deepwork://app/
    YouTubePlayer.swift         # ventana invisible, WebKit y API IFrame
  State/StateStore.swift       # lectura, copia ante corrupción y escritura atómica
  StatusBar/StatusBarController.swift # texto, tooltip, aviso y actividad de macOS
  Audio/audio.swift            # biblioteca, importación, ruido y AVAudioPlayer
  YouTube/
    youtube.swift              # intención, restauración, permutación y sondeo
    YouTubePlayback.swift      # operaciones del reproductor recibidas como closures
  Calendar/
    calendar.swift             # adaptador EventKit
    CalendarHandling.swift     # contrato con dos implementaciones
    CalendarSession.swift      # selección, fechas, título y notas
  Notch/notch.swift             # modelo, vistas, panel y snapshots genéricos
  Verification/
    NativeRuntime.swift        # argumentos, fixtures y selección de modo
    VerificationController.swift # mensajes de prueba, espera de módulos e informes/captura
    CalendarFixture.swift      # backend JSON de calendario aislado
    NotchVerification.swift    # capturas offscreen y demo existente
  audio.swift -> Audio/audio.swift
```

El enlace conserva la entrada fija del runner de AVFoundation, sin modificar `verification/runner.py`. El glob de archivos regulares de `scripts/build.sh` recoge los Swift anidados ordenados y excluye el enlace para evitar definiciones duplicadas.

### Dependencias y decisiones nativas

- `App/` crea dominios, adaptadores Web, estado, barra de menús y opciones. Conecta callbacks y ciclo de vida. `main.swift` solo crea NSApplication, runtime y delegado, mantiene su vida y ejecuta el run loop.
- Audio, YouTube, Calendar, State y Notch no nombran AppDelegate, WKWebView ni tipos de verificación y no leen argumentos. La guarda unitaria escanea los tipos declarados en las carpetas externas y rechaza sus referencias desde dominios; también prohíbe WebKit y comandos de verificación allí.
- `WebBridge` registra store/status/audio/calendar y conserva los payloads y globals. Solo Web/ y Verification/ evalúan JS. El reloj nativo sigue compensando el throttling de WebKit en ventanas ocultas. El scheme handler mantiene la validación de origen y ruta del bundle.
- YouTube conserva restauración, permutación, historial, reintentos y tiempos. Recibe load/evaluate/stop y timeout mediante `YouTubePlayback`, un conjunto de closures, sin protocolo de reenvío. `YouTubePlayer` contiene la ventana invisible y sus callbacks de navegación; recibe la API embebida desde la composición.
- Calendar tiene dos implementaciones reales de `CalendarHandling`: EventKit y el fixture JSON. El runtime decide cuál construir; el dominio no sabe qué modo ejecuta. Ambos reutilizan `CalendarSession` para selección del calendario, fechas, títulos y notas. EventKit sigue construyéndose de forma perezosa y los permisos siguen ligados a la solicitud explícita.
- `RuntimeOptions` concentra ganancia silenciada, visibilidad, presentación, paneles, aviso final, notch, apariencia y directorio. Solo `Verification/NativeRuntime.swift` interpreta los flags. La composición inyecta el observador de activación y conecta la sesión de verificación opcional.
- `StateStore` recibe el directorio y conserva las dos lecturas, la validación asimétrica, la copia y los errores existentes. Menús y ventanas permanecen en AppKit, con sus selectores originales en una extensión del delegado.
- Los scripts, claves de informes, state.json y mensajes no se versionan ni migran en este cambio. Los comentarios conservados explican throttling, límites de rutas, recuperación y orden de restauración; se expanden las sentencias comprimidas.

### Límites y violaciones restantes

No se detectan dependencias de los dominios hacia App, Web o Verification con la guarda estática. Es una comprobación léxica, no un sistema de módulos Swift ni una prueba de ausencia de efectos.

La comunicación sigue usando diccionarios `[String: Any]` y nombres JS dinámicos por contrato. Audio/EventKit/AppKit/SwiftUI siguen como adaptadores dentro de sus dominios; solo `CalendarSession` y la política de YouTube se separan del motor exterior que antes los rodeaba. No se afirma que toda la capa nativa sea pura ni independiente de los frameworks del sistema. `AppMenu` es una extensión de AppDelegate y conserva acceso al estado de composición para los paneles; separar esa superficie en objetos adicionales no aportaba un límite nuevo en este encargo.

Las rarezas NAT-01–06 se conservan en TECH-DEBT. WEB-04 sigue abierta; NAT-04 documenta una hipótesis estática, sin causalidad demostrada. La suite silenciosa no verifica EventKit/YouTube reales, la app instalada, paneles con foco, escucha física, animaciones/VoiceOver ni fallos reales de almacenamiento.

### Evidencia de cierre nativo

Build y suite completa sobre el código final: código 0, **414 checks**, `verification/runtime/20261017-155133-969786/`; una sola completa, sin retry. Los dos checks nuevos protegen las fronteras Swift. Auditoría de 27 informes: sin activación, item invisible, audio silenciado y ganancia cero. Nueve capturas del notch fuera de pantalla y prueba AVFoundation sin cambiar el volumen del sistema. Main 490 → 9 líneas; clase AppDelegate 450 → 149 más extensión de menús/paneles (93). Véanse RESULTS y el plan para pasos, commits y límites.
