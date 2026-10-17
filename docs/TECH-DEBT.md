# Technical Debt

## Debt Ledger

Registro de observaciones del 17/10/2026. Riesgo y esfuerzo son estimaciones cualitativas, no métricas. Responsable: Ángel decide prioridades; implementación futura ejecuta tras aprobación.

| Item | Location | Type | Risk | Effort | Priority | Status |
|---|---|---|---|---|---|---|
| Un archivo de 503 líneas con estado global y múltiples responsabilidades | `web/app.js` | Estructura | Alto: efectos cruzados entre sesión/audio/calendario/DOM | Medio | P1 | Pendiente de decisión; no reestructurado |
| Varias sentencias por línea, callbacks y ramas comprimidos | `web/app.js`, `native/audio.swift`, `native/main.swift`, `native/calendar.swift` | Legibilidad | Medio: revisión y diagnóstico difíciles | Bajo por bloque | P1 | Pendiente; empezar con comportamiento cubierto |
| Validación, reloj, totales y sugerencias mezclados con estado y DOM | `web/app.js` | Testabilidad | Medio: e2e más lentas para lógica pura | Medio | P1 | Propuesta de módulo puro + `node --test`, sin implementar |
| Aserciones finales repetidas y dependencias de restauración implícitas | Antiguo `scripts/verify.sh` | Herramientas | Medio: selección parcial frágil | Bajo | P1 | Resuelto en fase 1: manifiesto de grupos y validador común en `verification/runner.py` |
| Sin commit inicial; todos los archivos de proyecto sin seguimiento | Repositorio Git | Trazabilidad | Alto: sin baseline para diffs/revert/churn | Bajo | P1 | Decisión pendiente de Ángel; no se hace commit |
| Runner sin deadline global por proceso | `verification/runner.py` y scripts e2e | Herramientas | Medio: un WKWebView colgado puede bloquear la ejecución | Bajo | P2 | Registrado; sin ampliar alcance |
| Integraciones solo acreditadas con dobles en la suite silenciosa | YouTube/EventKit | Integración | Medio: cambios externos no detectados offline | Medio | P2 | Hueco explícito; pruebas reales requieren otra sesión/autorización |
| Corrupción de estado y fallos de escritura sin caracterización dedicada | `native/main.swift`, `web/app.js` | Persistencia | Alto por historial personal | Medio | P1 | Backlog; verify falla sin mostrar alerta si el fixture es ilegible |
| Checks CSS y capturas sin interacción humana accesible | Web y notch | Verificación | Medio | Medio | P2 | VoiceOver, hover y animaciones pendientes |

No se detectó un bug funcional nuevo mediante caracterización que justifique alterar comportamiento normal. Los huecos son falta de evidencia, no defectos confirmados.

## Smell Inventory

| Smell | Location | Refactoring | Status |
|---|---|---|---|
| Responsabilidades y estado global concentrados | `web/app.js` | Extract Function/Module en pasos cubiertos | Propuesto P1, Ángel decide |
| Sentencias comprimidas | JS y puentes Swift | Expandir formato y nombres en bloque acotado | Propuesto P1; fase 2 |
| Lógica pura dependiente del entorno visual | Duración, formato y agregados en `app.js` | Extract Function con pruebas de caracterización | Propuesto P1; sin ejecutar |
| Repetición de validación de reportes | Runner previo | Consolidar en función común + tabla de grupos | Aplicado en infraestructura de fase 1 |

## Sprout / Wrap Register

No se ha aplicado Sprout/Wrap a lógica de negocio. El runner nuevo concentra infraestructura existente; no deja un host de producto nuevo sin cubrir. `outputMuted` es un seam mínimo con valor predeterminado `false`: conserva el volumen lógico y controla la ganancia justo antes de reproducir o al cambiar volumen. Música y los informes nativos lo cubren. No es una extracción aprobada para otras responsabilidades.

Si una próxima modificación exige un sprout, registrar aquí host, comportamiento cubierto, hueco del host, responsable y condición para integrarlo; no perpetuar la excepción.

## Debt Budget & Broken-Windows Policy

- [ ] P2, Ángel: acordar presupuesto de deuda por iteración; no se fija un porcentaje sin decidirlo.
- Mantener la fase 1 como puerta. No tocar huecos del Safety Net Map sin caracterizarlos.
- Bugs descubiertos al caracterizar: registrar comportamiento y riesgo; confirmar corrección aparte, sin mezclar estructura y conducta.
- En el estado actual sin commits, documentar cambios por archivo. Tras un eventual baseline autorizado: commits distintos para red de seguridad, estructura y comportamiento.

## Adopted Conventions

Acordado en el encargo: no reestructurar producto en fase 1; mantener patrones y pruebas existentes; build solo tras cambios de native/web; grupo afectado para iterar y suite completa al cerrar; datos aislados, pruebas silenciosas y sin foco. No instalar ni tocar datos reales; no ejecutar pruebas live. Las propuestas anteriores permanecen pendientes y no autorizan implementación.
