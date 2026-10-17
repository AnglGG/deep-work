# Improve Code Quality Plan

## Context

Inicio: 17/10/2026. App macOS local Deep Work, un solo usuario (Ángel). Stack: AppKit + WKWebView y JavaScript sin framework. Sin BD: `state.json` y EventKit. Dependencias externas: YouTube en WebView oculto y calendario del sistema. Núcleo para este recorrido: `web/app.js`, especialmente sesiones, duración y progreso. Fallar puede alterar el historial/tiempo registrado o interrumpir una sesión de concentración; no se ha cuantificado el impacto.

Intake respondido en el encargo: hay e2e verdes, evidencia base `verification/runtime/20261017-130719/`; se trabaja solo la fase 1, sin reestructurar producto. El churn no puede medirse: aún no hay commits. El punto de partida se elige por núcleo funcional y trabajo próximo, no por un historial Git inexistente.

Ángel está concentrado: las decisiones se agrupan aquí para después. La autorización explícita del encargo sustituye las preguntas de entrada y el visto bueno previo a escribir documentos de la skill. No se solicita aprobación durante esta ejecución; las propuestas futuras no se implementan. No se hacen commits, instalaciones ni pruebas en vivo.

## Phase Status

| Phase | Skill | Status | Artifact | Date |
|---|---|---|---|---|
| 1 — Build the safety net | working-with-legacy-code | done | TESTING.md + TECH-DEBT.md (GATE) | 17/10/2026 |
| 2 — Make the code readable | clean-code | pending | TECH-DEBT.md | |
| 3 — Apply named refactorings | refactoring-patterns | pending | TECH-DEBT.md | |
| 4 — Reduce complexity | software-design-philosophy | pending | TECH-DEBT.md | |
| 5 — Draw the architecture boundary | clean-architecture | pending | ARCHITECTURE.md | |
| 6 — Lock in the habits | pragmatic-programmer | pending | TECH-DEBT.md | |
| 7 — Make it survive production | release-it | skipped: app local de un solo usuario | RELIABILITY.md | 17/10/2026 |
| 8 — Size for real load | system-design | skipped: app local de un solo usuario | ARCHITECTURE.md + RELIABILITY.md | 17/10/2026 |
| 9 — Get the data layer right | ddia-systems | skipped: app local de un solo usuario | ARCHITECTURE.md | 17/10/2026 |
| Optional — Domain language | domain-driven-design | deferred: fuera del encargo | ARCHITECTURE.md | 17/10/2026 |

Statuses: pending · in-progress · awaiting-evidence · done · deferred: <reason> · skipped: <reason>

Las fases 7–9 se omiten por decisión explícita del encargo, sin afirmar que datos o dependencias externas carezcan de riesgo. Reconsiderarlas si cambia el uso. Una fase 1 terminada permite planificar las siguientes, pero no autoriza trabajar en sus huecos ni comenzar esas fases sin la decisión de Ángel.

## Key Decisions

| Date | Phase | Decision | Rationale |
|---|---|---|---|
| 17/10/2026 | 1 | Conservar e2e WKWebView y puentes nativos con dobles externos | Fijan comportamiento real local sin red, permisos ni datos personales |
| 17/10/2026 | 1 | Ocultar item y silenciar ganancia en `--verify` sin `--live-notch` | Evitar interrupciones conservando volumen lógico, texto y tooltip verificables |
| 17/10/2026 | 1 | Tabla de grupos en `verification/runner.py`, entrada `scripts/verify.sh` | Mantener dependencias de restauración y aserciones sin duplicación |
| 17/10/2026 | 1 | Render del notch solo en suite completa, fuera de pantalla | Pruebas aisladas breves; sin panel ni interacción global |
| 17/10/2026 | 1 | Registrar deuda y decisiones; no refactorizar producto ni hacer commits | Alcance autorizado y ausencia de baseline Git |
| 17/10/2026 | 1 | Prueba musical aislada y una suite completa al final | Iteración proporcional con evidencia final de regresión |

## Next Actions

- [x] P1, implementación de esta fase: evidencia final registrada, 387 checks verdes; puerta de fase 1 cerrada.
- [ ] P1, Ángel, después de su concentración: responder las cinco decisiones cerradas siguientes.
- [ ] P1, implementación posterior: solo tras elegir fase 2, modificar bloques cuyo comportamiento esté fijado en TESTING.md; caracterizar antes cualquier hueco.
- [ ] P2, Ángel: revisar backlog de integraciones reales y accesibilidad en otra sesión, sin activaciones automáticas.

## Decisiones pendientes para Ángel

Todas pendientes, responsable Ángel. Son recomendaciones para después; no implican autorización.

1. **P1 — ¿Crear un commit inicial antes de fase 2? Sí / No.** Recomiendo **Sí**, revisando antes qué archivos entran. Permite separar commits de estructura y comportamiento, revisar diffs y revertir pasos. No se ha creado ninguno.
2. **P1 — ¿Extraer lógica pura a un módulo con `node --test`? Sí / No.** Recomiendo **Sí**, después de fijar sus casos actuales. Candidatos: formato del reloj, validación de duración, totales del día, baraja y datos del evento. Objetivo: pruebas de milisegundos; tiempo aún no medido. No se crea el módulo en esta fase.
3. **P1 — ¿Qué módulo abordar primero en fase 2? Duración/reloj de `app.js` / Calendario.** Recomiendo **Duración/reloj**, un bloque pequeño del núcleo con extremos, teclado y restauración ya cubiertos por `custom`; empezar por legibilidad y nombres, separar luego la extracción de fase 3. Calendario tiene más efectos y dependencias.
4. **P1 — ¿Conservar y registrar primero cualquier rareza detectada al caracterizar, corrigiéndola aparte? Sí / No.** Recomiendo **Sí**, para que cambios estructurales y correcciones no se confundan ni cambien comportamiento silenciosamente. En esta fase no apareció un bug funcional nuevo por caracterización.
5. **P2 — ¿Reservar un bloque de deuda cubierto por iteración? Sí / No.** Recomiendo **Sí**, acotado al módulo elegido, sin limpieza general. Hace sostenible el registro de deuda y mantiene revisables los pasos; sin presupuesto temporal impuesto.

## Evidencia de fase 1

- Build: `zsh scripts/build.sh`, retorno 0.
- `scripts/verify.sh --list`: retorno 0, once grupos.
- Grupo desconocido: retorno 1 antes de lanzar app (esperado).
- `scripts/verify.sh music`: retorno 0; `verification/runtime/20261017-132001-837137/`, 25 checks. El probe `silenceAtSeven` conserva volumen lógico 0,07 (equivale a 7/100), con `outputGain:0`, `outputMuted:true`; item invisible, sin activación en ambos procesos.
- Suite completa: `scripts/verify.sh`, retorno 0; `verification/runtime/20261017-132214-241834/` (`summary.json`, informes, nueve PNG del notch y `runner.log`). **387 checks**, frente a 330 de la base: **57 nuevos** (dos invariantes en cada uno de los 27 procesos WKWebView = 54, volumen lógico 7 con ganancia 0 = 1, audio nativo con volumen lógico 100 silenciado = 1 y render fuera de pantalla = 1).
- Los 27 informes WKWebView contienen `menuBar.isVisible:false`, `nativeAudio.outputGain:0`, `outputMuted:true` y `becameActive:false`. Texto y tooltip siguen pasando las comparaciones del grupo core. El informe del notch registra ausencia de ventanas visibles y `becameActive:false`; el ejecutable de audio es una prueba de Foundation/AVFoundation, sin NSApplication.
- Pasadas completas: **1**, sin fallos ni repeticiones. Una ejecución aislada de música, 25 checks. El build requirió `zsh scripts/build.sh` porque el archivo preexistente no tiene permiso ejecutable; no se cambió ese archivo. La comprobación auxiliar `node --check verification/music.js` no admite el cuerpo async usado por WKWebView: se corrigió la comprobación usando el constructor `AsyncFunction`, que pasó; no hubo cambio de producto por ese diagnóstico.
- No ejecutado: app normal/instalada, datos reales, pruebas live, servicios reales, escucha física y entradas globales. La conservación del modo normal se apoya en el valor predeterminado `outputMuted:false` y las ramas condicionadas a verify; no se abrió la app normal para comprobarla.

La valoración cualitativa de la red es 8/10 según el criterio de working-with-legacy-code, no un porcentaje de cobertura: hay e2e y seams de efectos, pero quedan lógica sin pruebas rápidas, huecos explícitos y ausencia de baseline Git. Para acercarse a 10/10: caracterizar los próximos puntos antes de tocarlos, mantener estructura y conducta separadas y cubrir los huecos elegidos; no se exige resolver todo el backlog para cerrar esta fase acotada.
