> Referencia histórica del producto WebKit retirado del paquete. Para arquitectura y comandos vigentes, véanse ARCHITECTURE.md y TESTING.md.

# Improve Code Quality Plan

## Context

Inicio: 17/10/2026. App macOS local Deep Work, un solo usuario (Ángel). Stack: AppKit + WKWebView y JavaScript sin framework. Sin BD: `state.json` y EventKit. Dependencias externas: YouTube en WebView oculto y calendario del sistema. Núcleo inicial: `web/app.js`, especialmente sesiones, duración y progreso; ahora sustituido por los dominios de `web/`. Fallar puede alterar el historial/tiempo registrado o interrumpir una sesión de concentración; no se ha cuantificado el impacto.

La fase 1 dejó 387 comprobaciones silenciosas y quedó guardada en el commit inicial `0d22bd0`, en el repositorio privado `AnglGG/deep-work`. El encargo web se realizó en `refactor/web-domains` y quedó integrado en main. La continuación nativa de `refactor/native-domains` quedó integrada en main. La ronda actual profundiza módulos web en `refactor/deepen-modules`, desde `b3249a3`, sin push, merge, instalación ni pruebas live.

Ángel ha autorizado las cinco decisiones pendientes. Se aplican caracterización previa, organización por dominios y capas, reloj inyectado y commits de un solo propósito. La verificación conserva foco, ganancia cero e item invisible.

## Phase Status

| Phase | Skill | Status | Artifact | Date |
|---|---|---|---|---|
| 1 — Build the safety net | working-with-legacy-code | done | TESTING.md + TECH-DEBT.md (GATE) | 17/10/2026 |
| 2 — Make the web readable and organize domains | clean-code | done | TECH-DEBT.md + web/ | 17/10/2026 |
| 3 — Apply named refactorings | refactoring-patterns | done | Extract Function/Module, tests/unit | 17/10/2026 |
| 4 — Reduce web complexity | software-design-philosophy | done | Dominios, adaptadores y composición | 17/10/2026 |
| 5 — Draw the web/native architecture boundary | clean-architecture | done (web + native) | ARCHITECTURE.md + guarda unit | 17/10/2026 |
| Native — separación Swift (fase 5) | clean-architecture | done | native/ + guarda Swift + grupos silenciosos | 17/10/2026 |
| Ronda 1 — módulos web más profundos | codebase-design | done | ARCHITECTURE.md + RESULTS.md | 17/10/2026 |
| Ronda 2 — protocolo tipado y YouTube | codebase-design | done | ARCHITECTURE.md + RESULTS.md | 17/10/2026 |
| 6 — Lock in the habits | pragmatic-programmer | pending | TECH-DEBT.md | |
| 7 — Make it survive production | release-it | skipped: app local de un solo usuario | RELIABILITY.md | 17/10/2026 |
| 8 — Size for real load | system-design | skipped: app local de un solo usuario | ARCHITECTURE.md + RELIABILITY.md | 17/10/2026 |
| 9 — Get the data layer right | ddia-systems | skipped: app local de un solo usuario | ARCHITECTURE.md | 17/10/2026 |
| Optional — Domain language | domain-driven-design | deferred: fuera del encargo | ARCHITECTURE.md | 17/10/2026 |

Statuses: pending · in-progress · awaiting-evidence · done · deferred: <reason> · skipped: <reason>

Las fases 7–9 se omiten por decisión explícita del encargo, sin afirmar que datos o dependencias externas carezcan de riesgo. Reconsiderarlas si cambia el uso. Las fases 2–5 web están terminadas; la continuación nativa de la fase 5 está autorizada y se registra al final.

## Key Decisions

| Date | Phase | Decision | Rationale |
|---|---|---|---|
| 17/10/2026 | 1 | Conservar e2e WKWebView y puentes nativos con dobles externos | Fijan comportamiento real local sin red, permisos ni datos personales |
| 17/10/2026 | 1 | Ocultar item y silenciar ganancia en `--verify` sin `--live-notch` | Evitar interrupciones conservando volumen lógico, texto y tooltip verificables |
| 17/10/2026 | 1 | Tabla de grupos en `verification/runner.py`, entrada `scripts/verify.sh` | Mantener dependencias de restauración y aserciones sin duplicación |
| 17/10/2026 | 1 | Render del notch solo en suite completa, fuera de pantalla | Pruebas aisladas breves; sin panel ni interacción global |
| 17/10/2026 | 1 | Registrar deuda y decisiones; no refactorizar producto ni hacer commits | Alcance autorizado y ausencia de baseline Git |
| 17/10/2026 | 1 | Prueba musical aislada y una suite completa al final | Iteración proporcional con evidencia final de regresión |

## Respuestas de Ángel y acciones

- [x] Commit inicial: **sí**; repositorio privado GitHub, ya creado en `AnglGG/deep-work`, main `0d22bd0`.
- [x] Extraer lógica pura con **node --test**, sin dependencias.
- [x] Fase 2: **organización completa por dominios y capas**, clean code + clean architecture; no limitarse a legibilidad.
- [x] **Conservar rarezas y corregirlas aparte**; WEB-01–03 fijadas en unitarias; WEB-04 conserva informe e2e fallido y retry, con causa pendiente de aislar.
- [x] **Bloque de deuda por iteración**, acotado al dominio y protegido por pruebas; sin porcentaje inventado.
- [x] Caracterizar puntos de cambio y extraer shared/format, state, progress, session, calendar, sound y main en ese orden.
- [x] Puerta web final: completa del coordinador sobre HEAD final, código 0 y 412 checks (`20261017-152437-953268`). Los intentos y retries anteriores se conservan como evidencia histórica.
- [x] Native: **done**, dominios, opciones inyectadas, dos implementaciones Calendar, WebBridge y composición; suite completa final 414 checks, código 0, sin retry.
- [ ] Integraciones reales y accesibilidad humana: otra sesión, sin activaciones automáticas.

## Decisiones de fases 2–5

| Fecha | Decisión | Motivo |
|---|---|---|
| 17/10/2026 | Reglas puras por dominio y callbacks desde main; conservar contrato global | Cambios de estructura revisables sin alterar controles ni Swift |
| 17/10/2026 | ES modules mediante esquema del bundle y espera de inicialización en verify | file no inicializa; didFinish puede adelantarse al módulo |
| 17/10/2026 | `unit` primero en la suite y ejecutable sin build | Iteración de milisegundos, con tiempo real medido |
| 17/10/2026 | Swift se difirió en el encargo web; continuación nativa autorizada después | Alcance por bloques, sin instalación, push o merge |

## Evidencia de fase 1

- Build: `zsh scripts/build.sh`, retorno 0.
- `scripts/verify.sh --list`: retorno 0, once grupos.
- Grupo desconocido: retorno 1 antes de lanzar app (esperado).
- `scripts/verify.sh music`: retorno 0; `verification/runtime/20261017-132001-837137/`, 25 checks. El probe `silenceAtSeven` conserva volumen lógico 0,07 (equivale a 7/100), con `outputGain:0`, `outputMuted:true`; item invisible, sin activación en ambos procesos.
- Suite completa: `scripts/verify.sh`, retorno 0; `verification/runtime/20261017-132214-241834/` (`summary.json`, informes, nueve PNG del notch y `runner.log`). **387 checks**, frente a 330 de la base: **57 nuevos** (dos invariantes en cada uno de los 27 procesos WKWebView = 54, volumen lógico 7 con ganancia 0 = 1, audio nativo con volumen lógico 100 silenciado = 1 y render fuera de pantalla = 1).
- Los 27 informes WKWebView contienen `menuBar.isVisible:false`, `nativeAudio.outputGain:0`, `outputMuted:true` y `becameActive:false`. Texto y tooltip siguen pasando las comparaciones del grupo core. El informe del notch registra ausencia de ventanas visibles y `becameActive:false`; el ejecutable de audio es una prueba de Foundation/AVFoundation, sin NSApplication.
- Pasadas completas: **1**, sin fallos ni repeticiones. Una ejecución aislada de música, 25 checks. El build requirió `zsh scripts/build.sh` porque el archivo preexistente no tiene permiso ejecutable; no se cambió ese archivo. La comprobación auxiliar `node --check web/sound/tests/scenarios/music.js` no admite el cuerpo async usado por WKWebView: se corrigió la comprobación usando el constructor `AsyncFunction`, que pasó; no hubo cambio de producto por ese diagnóstico.
- No ejecutado: app normal/instalada, datos reales, pruebas live, servicios reales, escucha física y entradas globales. La conservación del modo normal se apoya en el valor predeterminado `outputMuted:false` y las ramas condicionadas a verify; no se abrió la app normal para comprobarla.

La valoración cualitativa de la red es 8/10 según el criterio de working-with-legacy-code, no un porcentaje de cobertura: hay e2e y seams de efectos, pero quedan lógica sin pruebas rápidas, huecos explícitos y ausencia de baseline Git. Para acercarse a 10/10: caracterizar los próximos puntos antes de tocarlos, mantener estructura y conducta separadas y cubrir los huecos elegidos; no se exige resolver todo el backlog para cerrar esta fase acotada.

## Evidencia de fases 2–5 web

- Build final: retorno 0. Unit primero: **25 casos en 0.072688 s**.
- Primera completa: **411 verdes** antes de la corrección de orden de sonido introducida por el refactor.
- Segunda completa sobre HEAD final: **falló** en youtube-shuffle-restore por timeout; el retry aislado del mismo estado pasó cinco checks. Calendario 85, audio nativo 42 y notch 1 pasaron después.
- Cobertura final repartida: **412 casos**; no equivale a comando completo final verde. Evidencia y estado de puerta: `verification/runtime/20261017-143631-741247/validation-summary.json`.
- Dos invocaciones completas, ninguna tercera. WEB-04 registra la intermitencia, de causa no aislada.
- Metadatos de silencio/foco/invisibilidad revisados en los 27 informes finales seleccionados y el fallido. Contrato/estado: siete checks en `verification/runtime/20261017-142922-946899-module-storage/`.
- Fases 2–4 done; fase 5 web **done**: suite completa del coordinador sobre el HEAD final, código 0, 412 checks, `verification/runtime/20261017-152437-953268/`. Native estaba pendiente al cerrar la web; su continuación se registra debajo. WEB-04 sigue abierta (intermitencia no reproducida en esta pasada).

## Continuación nativa — 17/10/2026

Base `main` 5f75700; rama `refactor/native-domains`, solo commits locales. Sin cambios en web ni runner, sin instalación, datos reales, foco, sonido o pruebas live. Contratos de mensajes, state.json e informes conservados.

Secuencia: estructura/build → RuntimeOptions y verificación → StateStore → StatusBar → WebBridge y transporte YouTube → composición App, guarda y documentación. Cada paso compila y pasa su grupo antes del commit. Puerta final: una suite completa; un único retry completo permitido si solo falla WEB-04.

- Completado: movimientos puros; el runner compila ahora `native/Audio/audio.swift`; se retiró el enlace simbólico provisional.
- Decisión: el dominio YouTube recibirá operaciones del reproductor mediante closures; Web/ conservará el WKWebView oculto. No se introduce un protocolo de reenvío.

### Avance nativo comprobado

- `565611e`: estructura/build; 306 checks seleccionados y notch offscreen, código 0.
- `ea5ffa0`: runtime/verificación; core 95, código 0.
- `2575451`: StateStore; core 95, código 0.
- `6ff6291`: StatusBar; core 95, código 0.
- `666c4ed`: WebBridge/transporte YouTube; core 95 + youtube 33 + shuffle 26, código 0. Build final de ese paso sin avisos nuevos.
- `66e7ec2`: backends Calendar; calendar 85, código 0.
- `6470e06`: App/main/ventana/menús y separación NotchVerification; core 95 + notch offscreen 1, código 0.
- Pasada final de legibilidad: sentencias Swift expandidas, sondeo YouTube dividido por fases y selección Calendar compartida entre backends. Dos guardas Swift añadidas: unit 27 verdes.
- `c94fe61`: legibilidad/guardas. Puerta final **done**: `zsh scripts/build.sh && zsh scripts/verify.sh`, código 0, **414 checks** en `verification/runtime/20261017-155133-969786/`. Una completa, sin retry; WEB-04 no reproducida y continúa abierta.
- Auditoría final: 27 informes WKWebView inactivos, item invisible, silenciados y ganancia cero; nueve PNG del notch; AVFoundation sin cambios de volumen del sistema. Build sin avisos nuevos. Fuente de evidencia: RESULTS y summary/runner/native-build del directorio final.
- No se detectan dependencias exteriores desde dominios con la guarda léxica. Permanecen contratos dinámicos y adaptadores de sistema; NAT-01–06 conservadas. Integraciones reales, paneles con foco, disco/permisos reales y flags inválidos no ejecutados.


## Ronda 1: módulos web más profundos — 17/10/2026

Base main `b3249a3`; rama local `refactor/deepen-modules`. Q1 (estructura) y Q2 (conducta con prueba roja/verde) están separados. C1 y C3 tienen commits previos de caracterización; C5 conserva solo los globals consumidos. Los nuevos controllers entran en la guarda de dependencias. Sin delegación, Swift, instalación, push, merge ni cambios en datos personales o snapshots protegidos.

| Candidata | Resultado / interface | Protección |
|---|---|---|
| Q1 | selectionPlan conserva selección y selectTrack; retirado play muerto | sound unit y selección con reentrada |
| Q2 | discardReview no construye discarded sin active | prueba roja/verde de no lectura DOM/efectos |
| C1 Strong | acciones con valores explícitos; command único de pausa; tick/snapshot/checkpoint; adapters storage/sound/presentation/training/calendar | sesión con reloj y adapters falsos; core/motion |
| C3 Worth exploring | playback intent con un engine y onChange; dos engines reales NativeBridge/WebAudio | intención con engine falso; audio/music/custom/custom-ready/native-audio |
| C5 Speculative | $, animateDial y cuatro getters consumidos, nativePause y deepWork completos; sin aliases dayKey/days | búsqueda rg de todos los nombres; core/appearance y suite final |

Deletion test favorable para sesión e intención: retirarlos devolvería coordinación y estado a varios callers. Se preserva la reentrada al refrescar reloj durante operaciones de audio y el umbral estricto del checkpoint. Ronda 2 queda pendiente para protocolo y Swift; no se han adelantado esos cambios. Evidencias y resultado final en `verification/RESULTS.md`, sección de esta ronda.

Puerta de cierre de ronda 1: **done**, una única suite completa con código 0 y **423 checks** (`verification/runtime/20261017-172629-507285/`), sin retry. Auditoría de 27 informes silenciosos/inactivos y nueve PNG offscreen; NAT-07 no se reproduce. Código final `c481c41`; cierre documental separado. Los IDs de todas las iteraciones, incluidos fallo y repetición de C1 y Q2 rojo/verde, constan en RESULTS.


## Ronda 2: protocolo tipado y YouTube — 17/10/2026

Base `7803379`, misma rama local `refactor/deepen-modules`. Q-Swift y protocolo son estructura; notificación de fallo de guardado y protección de volumen son conducta en commits propios. Caracterización de formas de mensajes antes de C2 y de restore Swift antes de C4. Sin delegación, instalaciones, push, merge, cambios en datos personales ni snapshots protegidos.

- Q-Swift: retirado callback info sin uso y self redundantes; build sin avisos nuevos.
- Q-Conducta: fallo de escritura al terminar sigue el evento storage-result existente. Prueba léxica; no simulación de disco fallando en terminación.
- C2 Strong: protocolo JS/Swift común; WebBridge decodifica AudioRequest/NativeStatus; Notch emite Command; restauración entra como YouTubeRestore. Calendar y snapshots serializados mantienen su interface dinámica anterior. Contrato léxico y guardas de arquitectura ampliados.
- C4 Worth exploring: YouTubePlayback usa verbos de dominio y devuelve snapshots tipados; YouTubePlayer encapsula JS, MemoryYouTubePlayer realiza la segunda implementación, y YouTubeQueue concentra shuffle/historial/restore. Grupo Foundation native-policy, sin UI ni dependencias nuevas; deletion test favorable como juicio de diseño.
- Verificación: grupos afectados individuales y una sola suite completa al final. Se añade selección explícita de notch-snapshots offscreen y el mecanismo mínimo native-policy en el runner existente. Tiempos/reintentos del producto y tests e2e intactos.

Las evidencias e incidencias están en RESULTS, sección «Ronda 2: protocolo tipado y YouTube». WEB-04/NAT-04/NAT-07 no se cierran por esta extracción.


Puerta final de ronda 2: **done**, código probado `26b778b`. Build sin warnings nuevos y `zsh scripts/verify.sh` con código 0, **456 checks**, `verification/runtime/20261017-175715-278076/`. Una completa terminada y sin retry de grupos; se registra un intento parcial detenido antes de corregir el último literal de arranque. Auditoría de 27 informes inactivos/invisibles/silenciados, nueve PNG offscreen y ausencia de cambio del volumen del sistema. NAT-07/WEB-04 no se reprodujeron. Solo documentación después de la puerta final.
