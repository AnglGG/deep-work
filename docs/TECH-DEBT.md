# Technical Debt

## Debt Ledger

Registro de observaciones del 17/10/2026. Riesgo y esfuerzo son estimaciones cualitativas, no métricas. Responsable: Ángel decide prioridades; implementación futura ejecuta tras aprobación.

| Item | Location | Type | Risk | Effort | Priority | Status |
|---|---|---|---|---|---|---|
| Un archivo de 503 líneas con estado global y múltiples responsabilidades | `web/app.js` | Estructura | Alto: efectos cruzados entre sesión/audio/calendario/DOM | Medio | P1 | Resuelto web: dominios, capas y composición en main |
| Varias sentencias por línea, callbacks y ramas comprimidos | `web/app.js`, `native/Audio/`, `native/App/`, `native/Calendar/` | Legibilidad | Medio: revisión y diagnóstico difíciles | Bajo por bloque | P1 | Resuelto JS y Swift: expansión de sentencias en fase nativa |
| Validación, reloj, totales y sugerencias mezclados con estado y DOM | `web/app.js` | Testabilidad | Medio: e2e más lentas para lógica pura | Medio | P1 | Resuelto web: reglas puras y pruebas unitarias sin dependencias |
| Aserciones finales repetidas y dependencias de restauración implícitas | Antiguo `scripts/verify.sh` | Herramientas | Medio: selección parcial frágil | Bajo | P1 | Resuelto en fase 1: manifiesto de grupos y validador común en `verification/runner.py` |
| Sin commit inicial; todos los archivos de proyecto sin seguimiento | Repositorio Git | Trazabilidad | Alto: sin baseline para diffs/revert/churn | Bajo | P1 | Resuelto: main `0d22bd0`, repositorio privado `AnglGG/deep-work` |
| Runner sin deadline global por proceso | `verification/runner.py` y scripts e2e | Herramientas | Medio: un WKWebView colgado puede bloquear la ejecución | Bajo | P2 | Registrado; sin ampliar alcance |
| Integraciones solo acreditadas con dobles en la suite silenciosa | YouTube/EventKit | Integración | Medio: cambios externos no detectados offline | Medio | P2 | Hueco explícito; pruebas reales requieren otra sesión/autorización |
| Corrupción de estado y fallos de escritura sin caracterización dedicada | `native/State/StateStore.swift`, `web/state/store.js` | Persistencia | Alto por historial personal | Medio | P1 | Backlog; verify falla sin mostrar alerta si el fixture es ilegible |
| Checks CSS y capturas sin interacción humana accesible | Web y notch | Verificación | Medio | Medio | P2 | VoiceOver, hover y animaciones pendientes |

En fase 1 no se detectaron bugs nuevos. Durante la extracción web se han fijado estas rarezas actuales sin corregirlas:

| ID | Comportamiento conservado | Ubicación / prueba | Riesgo / siguiente paso |
|---|---|---|---|
| WEB-01 | Una meta de 30 minutos se presenta como `0 h 30` | `progress/goalText`, `progress.test.js` | Presentación; decidir formato en cambio aparte |
| WEB-02 | El mapa de sonidos acepta propiedades heredadas como `toString`, también al restaurar estado | `sound/validSound`, `sound.test.js`, `state.test.js` | Puede conservar un nombre que no corresponde a fuente real si llega por estado/command; endurecer aparte, con decisión explícita |
| WEB-03 | Todo el tiempo activo se atribuye a hoy; una sesión guardada se atribuye por endedAt, sin repartir al cruzar medianoche | `progress/totals`, `progress.test.js` | Totales diarios alrededor de medianoche; decidir reparto antes de cambiarlo |
| WEB-04 | Una restauración YouTube con permutación correcta quedó pausada hasta timeout de 7 s; el mismo estado pasó al repetir solo restore | `verification/youtube-shuffle-restore.js`, fallo `20261017-143631-741247` y retry adyacente | **Abierta tras investigación de intermitencias**. No se ha vuelto a reproducir: 0/100 replays del archivo conservado tras el fallo y 0/3 grupos completos youtube-shuffle; 3/3 youtube también verdes. Causa no demostrada. No se cambian producto, timeout ni reintentos. Recuentos, condiciones e IDs completos en `verification/RESULTS.md`, sección Intermitencias. |

No se han corregido rarezas ni cambiado el formato guardado de sesiones. Los huecos de integraciones siguen siendo falta de evidencia, no defectos confirmados.

## Smell Inventory

| Smell | Location | Refactoring | Status |
|---|---|---|---|
| Responsabilidades y estado global concentrados | `web/app.js` | Extract Function/Module en pasos cubiertos | Resuelto web y native: dominios, WebBridge y composición App |
| Sentencias comprimidas | JS y puentes Swift | Expandir formato y nombres en bloque acotado | Aplicado web y Swift |
| Lógica pura dependiente del entorno visual | Duración, formato y agregados en `app.js` | Extract Function con pruebas de caracterización | Aplicado con caracterización previa y reloj explícito |
| Repetición de validación de reportes | Runner previo | Consolidar en función común + tabla de grupos | Aplicado en infraestructura de fase 1 |

## Sprout / Wrap Register

No se ha aplicado Sprout/Wrap a lógica de negocio. El runner nuevo concentra infraestructura existente; no deja un host de producto nuevo sin cubrir. `outputMuted` es un seam mínimo con valor predeterminado `false`: conserva el volumen lógico y controla la ganancia justo antes de reproducir o al cambiar volumen. Música y los informes nativos lo cubren. No es una extracción aprobada para otras responsabilidades.

Si una próxima modificación exige un sprout, registrar aquí host, comportamiento cubierto, hueco del host, responsable y condición para integrarlo; no perpetuar la excepción.

## Debt Budget & Broken-Windows Policy

- [x] Ángel autoriza un bloque de deuda por iteración, acotado al dominio y con pruebas; sin fijar un porcentaje ni duración inventados.
- Mantener la fase 1 como puerta. No tocar huecos del Safety Net Map sin caracterizarlos.
- Bugs descubiertos al caracterizar: registrar comportamiento y riesgo; confirmar corrección aparte, sin mezclar estructura y conducta.
- Baseline `0d22bd0` y commits locales separados de caracterización, estructura y documentación. No mezclar correcciones funcionales con extracción.

## Adopted Conventions

Fase 1 conservada como baseline. El encargo web de fases 2–5 autorizó: organización por dominio y capas, reglas puras, módulos ES y contrato exterior intacto; mantener patrones y pruebas existentes; build solo tras cambios de native/web; grupo afectado para iterar y suite completa al cerrar; datos aislados, pruebas silenciosas y sin foco. No instalar ni tocar datos reales; no ejecutar pruebas live. Las cinco decisiones de fase 1 ya están respondidas en el tracker. Native se aborda en la continuación autorizada del 17/10/2026; no se hace push ni merge.

## Límites de la extracción web

- Contrato global y estado mutable expuesto: conservados deliberadamente para Swift y verification; no los consumen los núcleos puros.
- Algunas vistas conservan una lista amplia de callbacks por la coordinación heredada del render. La ronda 1 reduce sesión a adapters de dominio y sonido a un único onChange, sin service locator ni DI container. Cualquier reducción adicional debe conservar el orden de efectos caracterizado.
- El generador WebAudio sigue en el adaptador de sonido, con su algoritmo original; el audio nativo y EventKit siguen en Swift, ahora separados por dominio y con el fixture fuera de Calendar.
- El ajuste mínimo de `native/main.swift` sirve módulos desde el bundle y sincroniza el arranque de verify. La continuación nativa extrae ese handler a Web/ y organiza las responsabilidades restantes.

## Rarezas nativas conservadas — NAT

| ID | Evidencia en código / comportamiento conservado | Riesgo / estado |
|---|---|---|
| NAT-01 | La lectura del estado solo exige JSON válido; la escritura exige objeto con version=1, sessions y menos de 20 MB. La restauración de ajustes hace además una lectura tolerante independiente. | Contrato asimétrico heredado; caracterizar corrupción/formatos en otro encargo. |
| NAT-02 | Ante JSON ilegible se intenta copiar el original con `try?`; un error de copia no cambia la alerta que afirma que hay copia. La app normal puede continuar con historial vacío. | No se endurece ni cambia la política de recuperación; falta prueba específica de disco/permisos. |
| NAT-03 | Calendar usa `Date()` si una fecha no cumple ISO8601 con fracciones. La búsqueda por marcador consulta todos los calendarios si fallan los identificadores. | Se conserva la selección y construcción del evento; decidir validación y alcance aparte. |
| NAT-04 | YouTube selecciona, espera estado 1/2/5 e índice/videoID y después hace seek con la intención de reproducción; callbacks y timer de 0,5 s sondean el reproductor. | **Hipótesis abierta para WEB-04**. 100 replays del archivo conservado y tres grupos completos de shuffle pasan; no se ha capturado un orden que deje la restauración pausada. No queda descartada una carrera o latencia excepcional de WebKit. Las políticas en memoria pasan, pero no prueban esa planificación. Sin causa demostrada ni cambio de conducta; véase Intermitencias en RESULTS. |
| NAT-05 | La terminación destruye YouTube y responde inmediatamente; el antiguo parámetro deadline de 8,2 s no se consultaba. | Se elimina solo el parámetro muerto, conservando la respuesta inmediata. No se añade espera. |
| NAT-06 | Un flag de verificación sin los dos argumentos posteriores no crea sesión ni directorio de salida; la ruta vuelve a Application Support como en producción. Algunas opciones siguen dependiendo de la presencia del flag. | Evidencia estática del parser heredado, conservada en NativeRuntime. No se ejecuta ese caso para evitar datos reales o presentación de ventanas; endurecer la CLI en otro encargo. |
| NAT-07 | Fallo histórico `20261017-160140-071182/native-audio`: ruido blanco no arranca, con «No se pudo iniciar la reproducción.». `bundled:A.wav` es metadato de la selección, no el ruido reproducido. | **Abierta tras investigación de intermitencias**. El camino del arranque prueba `prepareToPlay() == true` seguido de `play() == false` (`native/Audio/audio.swift:228–237`); la causa interna del false sigue desconocida. Descartados el fallo de prepare y un mero margen insuficiente para observar el reloj como explicación de ese informe. 0/22 native-audio, incluidas diez cadenas con custom/audio previos y la suite completa final (504 checks); runs en RESULTS; sin corrección a ciegas ni reintentos nuevos. |

Estos registros son observaciones o hipótesis explícitas, no autorización para corregir comportamiento. La suite offline no cubre EventKit/YouTube reales, paneles de archivos ni errores reales de disco.


## Ronda 1: módulos web más profundos

- Q1 resuelto como estructura: eliminado `selectionPlan.play`, muerto porque la selección debe volver a consultar la fase después de pausar sonido. La prueba conserva esa reentrada.
- Q2 resuelto como conducta en commit propio: `discardReview` comprueba active antes de construir discarded/leer el borrador. Prueba roja anterior al cambio y verde posterior; tras la extracción recibe el borrador como argumento y no consulta el DOM.
- C1 resuelto en este alcance: sesión dueña del fin/checkpoint y alternancia de pausa; adapters con nombre de dominio, snapshots y pruebas con reloj falso. La compatibilidad conserva helpers de observación/checkpoint además de las acciones; no se oculta el store mutable público ni se cambia el protocolo.
- C3 aplicado: intención y estado de peticiones localizados, engines NativeBridge/WebAudio y un único aviso de cambio. El alcance parcial/completo del aviso conserva el orden de efectos y los renders que pueden provocar fin; no se agrupan ni difieren peticiones nativas.
- C5 aplicado: retirados aliases globales sin consumidores, dayKey/days y escritura directa de volumen en main (la pinta sound-view). Se preservan state, $, animateDial, nativeAudio, source, audioContext, nativePause y deepWork.
- **WEB-05 — duplicación de ruido, pendiente deliberadamente**: `web/sound/web-audio-engine.js:4` y `native/Audio/audio.swift:290` generan ruido/normalizan el bucle por separado. No unificar en esta ronda; exigir equivalencia de señal y decisión de ownership antes de moverlo. No hay defecto de señal demostrado.
- Pruebas detectaron y corrigieron durante el refactor la captura prematura de `Date.now` (`session-actions.js:4`): ocultaba el avance de reloj de verification. Fallo de core conservado en `20261017-172016-947425`; repetición de core/motion verde en `20261017-172053-852962`. Hay regresión unitaria dedicada; no es una rareza de producto aceptada.

WEB-01–04 y NAT-01–07 permanecen abiertas sin cambiar conducta, tiempos ni reintentos. Protocolo web↔native, diccionarios y Swift quedan para ronda 2. La suite silenciosa sigue sin acreditar YouTube/EventKit reales, salida audible ni app instalada. La generación WebAudio se ha movido literalmente; la suite nativa ejercita el engine NativeBridge y los tests unitarios usan un engine local falso, sin afirmar una escucha o ejecución WebAudio real.


## Ronda 2: protocolo tipado y YouTube — 17/10/2026

- Q-Swift resuelta como estructura: argumento de callback sin uso eliminado y `self.` redundantes retirados solo fuera de closures que los necesitan.
- Q-Conducta resuelta en commit propio: el cierre captura el error de StateStore y emite storage-result antes de invocar completion, igual que la escritura del bridge. Guarda léxica y build; no se ha provocado un fallo real de disco durante la terminación y no se afirma que el aviso llegue a ser visible antes de salir.
- C2 resuelta para los consumidores solicitados: vocabulario JS/Swift común; AudioRequest/NativeStatus/StatusTrack/Command/YouTubeRestore tipados. El decode conserva defaults y el error original de acciones desconocidas. StatusBar, Notch, Audio y YouTube ya no reciben el diccionario del bridge. Snapshots de salida y Calendar siguen usando diccionarios para el wire existente; no se anuncia una migración completa de state.json ni del contrato Calendar.
- Conducta separada C2: el optional de volumen del reproductor ya no se fuerza al construir comandos. Ausente o no finito → 20; válido → mismo valor. Tres checks Swift lo protegen. El primer intento de prueba falló por no existir aún commandVolume (compilación), no fue una reproducción ejecutable del crash anterior.
- C4 resuelta en este alcance: verbos de dominio en YouTubePlayback, snapshots tipados y JS IFrame encapsulado en YouTubePlayer. Segundo adapter en memoria, Queue pura y políticas de restore ejercitadas sin WKWebView. El permiso de ejecutar comandos embebidos sigue limitado al adapter con API embebida.
- Nueva obligación de mantenimiento: los vocabularios JS/Swift se mantienen manualmente y un contrato léxico comprueba sus conjuntos y las claves reales del status. Esa guarda no demuestra compatibilidad semántica por sí sola; los casos Swift y WKWebView cubren defaults y recorrido funcional.
- WEB-04, NAT-04 y NAT-07 siguen abiertas. El fake facilita investigar orden de snapshots, pero no reproduce la latencia real de WebKit ni demuestra la hipótesis de NAT-04. No se cambian temporizadores, reintentos ni timeouts. Los resultados observados y cualquier intermitencia de esta ronda constan en RESULTS.

Se mantienen los límites de integración: sin YouTube/EventKit reales, app instalada, escucha física, paneles con foco ni errores reales de disco. Ninguna candidata se ha descartado por deletion test en esta ronda; los límites dinámicos restantes se conservan por alcance y compatibilidad.


Resultado observado de cierre: build y suite final sobre `26b778b`, código 0 y 456 checks, `verification/runtime/20261017-175715-278076/`. Sin reproducción de NAT-07 o WEB-04; no se cierran por ausencia de fallo. Cierre documentado después de la verificación; sin cambios de producto posteriores.

## Ronda 3: diseño y restos técnicos — 17/10/2026

- Hallazgos 1–8 de DESIGN-REVIEW resueltos, con sus commits y pruebas en ese informe y en RESULTS. No se cambian los núcleos puros, state.json ni el contrato `window.deepWork`.
- **R1 resuelto · `1e324df`**: `CalendarChoice` decodifica los campos existentes del protocolo, descarta destinos sin ID/título válido y conserva la selección anterior, preferencia Google y fallback. Sin forced unwraps; si no queda destino válido devuelve el error de calendario existente. Pruebas Foundation sin UI en `native-policy`.
- **R2 resuelto · `0257467`**: el catch de escritura al terminar registra el error mediante `Logger` (subsistema DeepWork, categoría Storage), además del evento existente, y mantiene completion sin esperas ni reintentos. Build y guarda de terminación comprobados; no se provocó un fallo real de disco ni se observó el mensaje en Console.
- WEB-04 y NAT-07 siguen abiertas; esta ronda no modifica tiempos ni reintentos. Se conservan las demás deudas ajenas al encargo.
- Límite de verificación: las ventanas ocultas mantienen `activeElement` pero no `:focus-within`/`:focus-visible`. Los tests de foco y radios actúan con JS dentro de la página. Calendario emula la regla CSS de foco de producción para inspeccionar su outline; no acredita Tab físico ni VoiceOver. Las capturas del notch son offscreen y no prueban hover o hardware real.


## Firma estable

`scripts/build.sh` selecciona una identidad válida de firma del llavero (prefiere Apple Development; si no existe, usa la primera válida). `DEEPWORK_SIGN_IDENTITY` permite fijar el nombre o SHA-1; una identidad explícita inválida hace fallar la firma. Sin identidades válidas, o con `DEEPWORK_SIGN_IDENTITY=-`, usa ad-hoc y avisa de que el permiso puede perderse. No se añaden hardened runtime, notarización ni entitlements: la app no está sandboxed y ya contiene `NSCalendarsFullAccessUsageDescription` para `requestFullAccessToEvents`.

Comprobado el 17/10/2026: Authority `Apple Development: Ángel Gallego (FYT3CY62ZP)`, TeamIdentifier `P8S62G64UF`. Dos builds sucesivas, una con un comentario temporal en `web/index.html` y otra tras retirarlo, producen CDHash `d1db0fc9c365d75087ab2358a120b2b4af16818b` y `fa3c88c5966d9d4367c0b60c963d382c20440fff`; `codesign --verify --deep --strict` pasa en ambas y `codesign -d -r-` devuelve exactamente el mismo requisito, sin cdhash:

```text
designated => identifier "local.angel.deepwork" and anchor apple generic and certificate leaf[subject.CN] = 0x4170706c6520446576656c6f706d656e743a20c3816e67656c2047616c6c65676f202846595433435936325a5029 and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */
```

La CN codificada es `Apple Development: Ángel Gallego (FYT3CY62ZP)`. Evidencia local: `verification/runtime/stable-signing/build-{2,final}-{signature,requirement}.txt`. El comentario de prueba está retirado. Selección de identidad comprobada con fixtures: preferencia Development, otra identidad válida, ausencia de identidades, override y ad-hoc explícito; sintaxis zsh y diff sin errores.

`verify.sh` no construye ni firma otro bundle: usa `build/Deep Work.app`, con el mismo bundle id que la app real. Se conserva esa conducta. En los grupos offline, `--verify` usa directorios de estado de cada run, `CalendarFixture` (incluido `calendar-live`, ejecutado como fake), audio silenciado y ventanas ocultas; no se invoca EventKit ni se solicita permiso TCC. Los snapshots del notch se renderizan offscreen. No se ejecuta `run-calendar-live.py`.

Tras instalar la primera build con esta firma, Ángel tendrá que conceder Calendario una última vez por el cambio desde ad-hoc. A partir de ahí se espera conservar el permiso al reconstruir/reinstalar con el mismo bundle id y requisito de firma. La persistencia TCC real no se ha ejercitado: no se instala ni abre la app real, no se modifica su estado ni se resetean permisos. Cambiar la identidad puede exigir otra autorización. Sin avisos del llavero durante estas builds.

Validación: `zsh scripts/verify.sh unit` → código 0, 45 checks (`20261017-192524-030883`); `calendar` → código 0, 101 checks (`20261017-192528-269146`); una única suite completa final → código 0, 504 checks (`20261017-192600-526760`), sin reintentos. Auditados los 29 informes WKWebView: calendario fake, sin activación, barra oculta y audio silenciado; snapshots offscreen correctos. Logs en `verification/runtime/stable-signing/{unit,calendar,full}.log`. No se tocaron `build/verified/`, `build/installed-*`, la app instalada ni su `state.json`.


## Nueva ronda de intermitencias: ciclo rápido (17/10/2026)

WEB-04 y su hipótesis NAT-04 permanecen abiertas: **0/3 grupos completos nuevos
`youtube-shuffle`**, con un proceso nuevo para cada restauración. NAT-07 también
permanece abierta: **0/10 ejecuciones nuevas `native-audio`**. Son recuentos
adicionales a la investigación anterior, no una corrección ni una demostración
de causa. Las pasadas completas se registran aparte en RESULTS.

Se incorporan sondas opcionales conectadas desde verificación: intención,
generación, request ID, snapshots y órdenes/errores IFrame; audio registra
prepare/play, sus resultados y reloj del dispositivo. Los JSON conservan hasta
512 eventos monotónicos bajo `diagnostics`; no cambian el contrato web, estado
persistido, deadlines JS ni reintentos. Runs y comandos en
[RESULTS](../verification/RESULTS.md#ciclo-rápido-y-verificación-paralela--17102026).
