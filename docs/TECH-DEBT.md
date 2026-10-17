# Technical Debt

## Debt Ledger

Registro de observaciones del 17/10/2026. Riesgo y esfuerzo son estimaciones cualitativas, no métricas. Responsable: Ángel decide prioridades; implementación futura ejecuta tras aprobación.

| Item | Location | Type | Risk | Effort | Priority | Status |
|---|---|---|---|---|---|---|
| Un archivo de 503 líneas con estado global y múltiples responsabilidades | `web/app.js` | Estructura | Alto: efectos cruzados entre sesión/audio/calendario/DOM | Medio | P1 | Resuelto web: dominios, capas y composición en main |
| Varias sentencias por línea, callbacks y ramas comprimidos | `web/app.js`, `native/audio.swift`, `native/main.swift`, `native/calendar.swift` | Legibilidad | Medio: revisión y diagnóstico difíciles | Bajo por bloque | P1 | Resuelto JS; Swift pending |
| Validación, reloj, totales y sugerencias mezclados con estado y DOM | `web/app.js` | Testabilidad | Medio: e2e más lentas para lógica pura | Medio | P1 | Resuelto web: reglas puras y pruebas unitarias sin dependencias |
| Aserciones finales repetidas y dependencias de restauración implícitas | Antiguo `scripts/verify.sh` | Herramientas | Medio: selección parcial frágil | Bajo | P1 | Resuelto en fase 1: manifiesto de grupos y validador común en `verification/runner.py` |
| Sin commit inicial; todos los archivos de proyecto sin seguimiento | Repositorio Git | Trazabilidad | Alto: sin baseline para diffs/revert/churn | Bajo | P1 | Resuelto: main `0d22bd0`, repositorio privado `AnglGG/deep-work` |
| Runner sin deadline global por proceso | `verification/runner.py` y scripts e2e | Herramientas | Medio: un WKWebView colgado puede bloquear la ejecución | Bajo | P2 | Registrado; sin ampliar alcance |
| Integraciones solo acreditadas con dobles en la suite silenciosa | YouTube/EventKit | Integración | Medio: cambios externos no detectados offline | Medio | P2 | Hueco explícito; pruebas reales requieren otra sesión/autorización |
| Corrupción de estado y fallos de escritura sin caracterización dedicada | `native/main.swift`, `web/app.js` | Persistencia | Alto por historial personal | Medio | P1 | Backlog; verify falla sin mostrar alerta si el fixture es ilegible |
| Checks CSS y capturas sin interacción humana accesible | Web y notch | Verificación | Medio | Medio | P2 | VoiceOver, hover y animaciones pendientes |

En fase 1 no se detectaron bugs nuevos. Durante la extracción web se han fijado estas rarezas actuales sin corregirlas:

| ID | Comportamiento conservado | Ubicación / prueba | Riesgo / siguiente paso |
|---|---|---|---|
| WEB-01 | Una meta de 30 minutos se presenta como `0 h 30` | `progress/goalText`, `progress.test.js` | Presentación; decidir formato en cambio aparte |
| WEB-02 | El mapa de sonidos acepta propiedades heredadas como `toString`, también al restaurar estado | `sound/validSound`, `sound.test.js`, `state.test.js` | Puede conservar un nombre que no corresponde a fuente real si llega por estado/command; endurecer aparte, con decisión explícita |
| WEB-03 | Todo el tiempo activo se atribuye a hoy; una sesión guardada se atribuye por endedAt, sin repartir al cruzar medianoche | `progress/totals`, `progress.test.js` | Totales diarios alrededor de medianoche; decidir reparto antes de cambiarlo |
| WEB-04 | Una restauración YouTube con permutación correcta quedó pausada hasta timeout de 7 s; el mismo estado pasó al repetir solo restore | `verification/youtube-shuffle-restore.js`, intento `20261017-143631-741247` y retry adyacente | Intermitencia observada; causa no aislada. Conservar fallo y retry; investigar en encargo posterior sin cambiar native aquí |

No se han corregido rarezas ni cambiado el formato guardado de sesiones. Los huecos de integraciones siguen siendo falta de evidencia, no defectos confirmados.

## Smell Inventory

| Smell | Location | Refactoring | Status |
|---|---|---|---|
| Responsabilidades y estado global concentrados | `web/app.js` | Extract Function/Module en pasos cubiertos | Resuelto web; native pendiente |
| Sentencias comprimidas | JS y puentes Swift | Expandir formato y nombres en bloque acotado | Aplicado web; Swift pendiente |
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

Fase 1 conservada como baseline. Fases 2–5 autorizadas solo para la web: organización por dominio y capas, reglas puras, módulos ES y contrato exterior intacto; mantener patrones y pruebas existentes; build solo tras cambios de native/web; grupo afectado para iterar y suite completa al cerrar; datos aislados, pruebas silenciosas y sin foco. No instalar ni tocar datos reales; no ejecutar pruebas live. Las cinco decisiones de fase 1 ya están respondidas en el tracker. Native queda pending; no se hace push ni merge.

## Límites de la extracción web

- Contrato global y estado mutable expuesto: conservados deliberadamente para Swift y verification; no los consumen los núcleos puros.
- Algunas factories tienen una lista amplia de callbacks por la coordinación heredada del render. No hay service locator ni DI container. Reducir esa superficie es deuda de simplicidad; no justifica cambiar comportamiento en esta iteración.
- El generador WebAudio sigue en el adaptador de sonido, con su algoritmo original; el audio nativo y EventKit siguen en Swift, sin reorganizar.
- El ajuste mínimo de `native/main.swift` sirve módulos desde el bundle y sincroniza el arranque de verify. El resto de la arquitectura Swift está pendiente.
