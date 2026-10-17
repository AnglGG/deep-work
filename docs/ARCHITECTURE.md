# Arquitectura web de Deep Work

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

La construcción del evento (título, notas, fechas y búsqueda por identificador) sigue en `native/calendar.swift`: no se duplica en JS ni se reorganiza Swift. `calendar/eventSession` conserva el payload completo y fija el destino original.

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
| `native/` | Mezcla de AppKit, persistencia, reglas e integraciones existente | **pending**, encargo posterior; aquí solo cambia la carga necesaria para ES modules |

## Registro de decisiones

| Decisión | Evidencia y motivo |
|---|---|
| Módulos ES sin bundler | `<script type="module" src="main.js">`; Node 24 permite importar los `.js` ES desde las pruebas sin package.json |
| `deepwork://app/` mediante WKURLSchemeHandler | El primer `core` sobre `loadFileURL` no inicializó deepWork (`20261017-141447-781022`). Un segundo diagnóstico con espera acotada confirmó que file tampoco inicializaba en cinco segundos (`20261017-141625-995868`). El esquema del bundle sí ejecutó módulos e imports y pasó core (`20261017-141646-265172`) |
| Espera acotada en el arranque de verificación | Con módulos, didFinish puede preceder a su ejecución; la verificación espera deepWork hasta cinco segundos antes de ejecutar sus scripts. No cambia el contrato JS ni el flujo normal |
| Origen y estado | WKWebView ya usa `nonPersistent`; no había localStorage persistente del origen file que migrar entre procesos. La fuente nativa continúa inyectándose a documentStart. Se mantienen prioridad nativa, fallback y clave `deep-work-v1`; prueba de WKWebView aislada y unitarias verifican ambos caminos |
| Secuencia de extracción | Caracterización antes de extraer, luego shared/format, state, progress, session, calendar, sound y composición; commits separados de pruebas, estructura y documentación |
| Rarezas | Se conservan WEB-01–03 en TECH-DEBT; WEB-04 registra el timeout intermitente de restauración de la segunda suite, de causa no aislada. Ninguna corrección funcional de esas rarezas se mezcla |

No se ha instalado la app, hecho push/merge ni reorganizado Swift. La app normal, sus datos y las integraciones reales permanecen fuera de la verificación de este encargo.

## Revisión cualitativa

Juicio del modelo, no métricas ni porcentaje de cobertura: arquitectura web 9/10 (regla de dependencias comprobada; frontera mutable heredada), simplicidad 8/10 (listas de callbacks amplias), legibilidad 8/10 (algunos renderizadores largos) y seguridad del refactor 9/10 (caracterización, unitarias y e2e; integraciones reales fuera de alcance). Para mejorar: reducir coordinación y renderizadores en otro bloque caracterizado, y abordar Swift por separado. Estas valoraciones no sustituyen los resultados observados de TESTING y RESULTS.

Puerta final: la primera completa pasó 411 checks; la segunda falló en restauración YouTube y el retry puntual pasó. Los 412 casos finales se comprobaron de forma repartida, sin una tercera completa. Véase `verification/RESULTS.md`; después, la revisión del coordinador ejecutó una completa sobre el HEAD final con código 0 y 412 checks (`verification/runtime/20261017-152437-953268/`); la fase 5 web queda done.
