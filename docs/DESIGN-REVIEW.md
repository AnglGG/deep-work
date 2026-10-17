⚠️ DEGRADED: single-context (el encargo prohíbe delegar; valoración visual A cerrada antes de consultar el detector B).

# Revisión de diseño · Deep Work

17 de octubre de 2026. Base: `refactor/deepen-modules`, `edd56e0`, árbol inicialmente limpio. Auditoría en modo **Operate**, sin cambios de producto. Las ocho propuestas fueron aprobadas por Ángel y aplicadas en ronda 3 (estado junto a cada hallazgo). Prioridad: trabajar sin interrupciones, conservando blanco y negro.

## Criterio y procedencia

Se ejecutó el launcher de Impeccable `context` desde el repositorio real y se leyeron `DESIGN.md`, los playbooks `critique`, `audit` y `audit.native`, y la guía `accessibility` para contrastar foco, semántica y contraste. No existe `PRODUCT.md`; no se creó. El launcher no reconoció automáticamente la implementación visual, por lo que se inspeccionaron directamente `web/`, `native/Notch/` y `native/StatusBar/`. No existe variante `critique.native` en la skill. Las recomendaciones móviles de `audit.native` (44 pt, Dynamic Type, gestos iOS) no se trasladan mecánicamente a macOS.

**Veredicto visual del modelo:** el diseño tiene una identidad adecuada al producto. El reloj domina, el historial queda apartado y el notch negro se integra con su entorno. La oportunidad está en mantener visibles los estados y el foco sin aumentar el ruido visual. No se propone rediseño.

**Detector determinista:** `impeccable detect --json web` devolvió `[]`, salida 0. No es una certificación de accesibilidad. En el navegador T3 se pudo modificar el DOM, pero la CSP bloqueó la ejecución de un script inyectado de prueba; no se montó overlay ni se debilitó la CSP. WKWebView no ofrece el recorrido CDP del playbook. El detector se aplicó únicamente al código web, nunca a SwiftUI.

## Evidencia y cobertura

Todas las rutas de runs siguientes son relativas a `verification/runtime/`.

- **`20261017-180613-796998`**, generado en esta revisión tras `zsh scripts/build.sh`: `appearance`, `notch-snapshots`, `core`; **110 checks aprobados** (14 + 1 + 95). Capturas nuevas de revisión clara/oscura, preparación, sesión/pausa, historial y notch contraído, desplegado, pausado, revisión, música, YouTube, reloj largo y pantalla sin notch. `summary.json` conserva los resultados. El único check de snapshots nativos certifica renderizado sin ventanas visibles ni activación, no la usabilidad de cada píxel.
- **`20261017-180742-027759`**: **152 checks aprobados** de movimiento reducido (9), calendario (85), YouTube (33) y música (25); resultados detallados en sus JSON y `summary.json`. Calendario y YouTube usan fixtures; no son pruebas de cuentas o red reales.
- **`20261017-175715-278076`**, run previo aportado como base: consultadas capturas de pausa, revisión, música, YouTube y calendario y el informe de movimiento. Su `source-head.txt` identifica `26b778b`, no `edd56e0`; `git diff 26b778b..edd56e0 -- web native` no muestra cambios de producto. No se atribuye a esta auditoría la ejecución de sus 456 checks.
- **Navegador T3**, pestaña propia oculta en `http://127.0.0.1:8769/`: inspección visual y árbol accesible de preparación, interacción de sesión con Silencio, pausa, cierre y progreso; comprobación DOM de foco/opacity y semántica de radios. Sin `window.webkit`: esta evidencia no demuestra el bridge nativo. El servidor temporal se detuvo al terminar.

Las capturas WKWebView están a escala Retina: sus píxeles no equivalen directamente a puntos CSS. Los cálculos de contraste de los hallazgos usan luminancia relativa sRGB y composición de opacidades del código; se distinguen de las medidas del harness y de los juicios visuales.

## Hallazgos priorizados

**8 hallazgos: P0 0 · P1 3 · P2 4 · P3 1.** No se observó bloqueo del flujo principal. P1 identifica barreras de accesibilidad; P2, dificultades con alternativa; P3, refinamiento visual.

### 1. P1 · El foco permanece en controles invisibles

**Resuelto en ronda 3 · `7e0885e`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** sesión en curso, navegación y controles web.
- **Evidencia:** `web/session/session-view.js:191` y `:249`; `web/style.css:71`. Reproducción en T3: elegir Silencio, iniciar, enfocar `#pause` y esperar 3,3 s devuelve `{idle: 'true', focused: 'pause', opacity: '0'}`. El temporizador no consulta si un control conserva el foco.
- **Problema:** desaparecen el botón enfocado y su indicador; la persona que navega con teclado pierde su posición aunque la acción siga disponible. El siguiente evento despierta la UI, pero no evita el periodo con foco invisible.
- **Propuesta:** conservar la atenuación automática, inhibiéndola mientras navegación o controles tengan `:focus-within`; despertar con `focusin` y reprogramar al salir. Comprobar Tab/Shift-Tab y espera sin ratón dentro de WKWebView.
- **Coste:** bajo. Guía: foco visible. Acción sugerida: `/impeccable harden`.

### 2. P1 · El reloj pausado pierde contraste en tema claro

**Resuelto en ronda 3 · `af9f7e0`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** reloj principal en pausa.
- **Evidencia:** `web/style.css:1`, `:2`, `:50`; `20261017-180613-796998/controls.png` muestra el tratamiento atenuado oscuro. T3 confirmó `opacity: 0.4` al terminar la transición. Cálculo claro: `#161616` al 40 % sobre `#fafafa` produce gris ≈159, **2,54:1**, por debajo de 3:1 para texto grande. Oscuro: ≈`#696969` sobre `#111`, **3,44:1**, supera ese umbral; no se denuncia el mismo fallo en ambos temas.
- **Problema:** la información principal de una sesión pausada cuesta más leer, aunque el reloj siga siendo relevante.
- **Propuesta:** usar un color semántico de pausa que alcance al menos 3:1 en ambos temas; mantener «en pausa» y atenuar el arco, en lugar de reducir globalmente el reloj al 40 %. Añadir la pausa clara al cálculo de contraste del harness.
- **Coste:** bajo. Acción sugerida: `/impeccable harden`.

### 3. P1 · Los textos auxiliares del notch no conservan contraste

**Resuelto en ronda 3 · `95d87cc`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** notch desplegado y pausa.
- **Evidencia:** `native/Notch/notch.swift:212`, `:215`, `:221`; `20261017-180613-796998/notch-expanded.png` y `notch-paused-expanded.png`. Blanco al 45 % sobre negro calcula **4,41:1**, justo por debajo de 4,5:1 para «Llevas…» (11 pt). En «en pausa», el 45 % interno y el 60 % del contenedor componen 27 %: **2,18:1**. Son cálculos del estilo, no una medición de VoiceOver ni de píxeles antialiasados.
- **Problema:** el estado de pausa de la cápsula queda especialmente débil; bajar la opacidad del grupo atenúa también el texto que debería explicar ese estado.
- **Propuesta:** separar la opacidad del reloj y sus etiquetas; llevar texto secundario activo a un gris con margen sobre 4,5:1 (p. ej. blanco al 60 % sobre negro) y dejar la atenuación en el dial. Verificar capturas al tamaño real.
- **Coste:** bajo. Acción sugerida: `/impeccable harden`.

### 4. P2 · El grupo de sonido anuncia radios, pero funciona como seis botones

**Resuelto en ronda 3 · `eb6cb9d`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** opciones de sonido web.
- **Evidencia:** `web/index.html:64`; `web/sound/sound-view.js:103`. En T3 los seis `role=radio` tienen `tabIndex: 0`; ArrowLeft sintético sobre Silencio no cambia foco ni selección. La lectura del código confirma que solo se enlazan clics; no se realizó una prueba de teclado físico ni con lector de pantalla.
- **Problema:** la semántica promete la interacción habitual de un grupo de radio, pero exige recorrer seis paradas Tab. Hay alternativa con Tab y activación; no es un bloqueo.
- **Propuesta:** usar radios HTML nativos manteniendo su apariencia o implementar foco itinerante y flechas/Home/End coherentes con el grupo; probar teclado real mediante automatización del navegador, sin eventos globales.
- **Coste:** bajo. Acción sugerida: `/impeccable harden`.

### 5. P2 · El historial oculta las sesiones a partir de la número 21

**Resuelto en ronda 3 · `7b5e531`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** Progreso → Sesiones.
- **Evidencia:** `web/progress/progress-view.js:66` limita el render a `slice(0, 20)`; no añade contador, paginación ni acción para revelar las restantes. Hallazgo de código, sin captura de una biblioteca con más de 20 sesiones.
- **Problema:** las sesiones siguen guardadas y alimentan el progreso, pero no pueden consultarse ni eliminarse desde esta lista al quedar fuera del recorte. Puede parecer una pérdida de datos.
- **Propuesta:** mostrar «Últimas 20 de N» y «Ver anteriores» con carga incremental de 20; conservar la pantalla inicial compacta y el borrado reversible.
- **Coste:** medio. Acción sugerida: `/impeccable harden`.

### 6. P2 · La barra de menús representa la revisión como una pausa

**Resuelto en ronda 3 · `49e4286`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** item de barra de menús; texto enviado desde web.
- **Evidencia:** `web/shared/native-status.js:15` y `:17`; `native/StatusBar/StatusBarController.swift:28`. Invocar el formateador real con fase `review` y cero restante devuelve `Ⅱ 00:00` y «Quedan 00:00 · Llevas 45 min…». Cualquier fase activa distinta de running recibe el símbolo de pausa; el notch, en cambio, usa checkmark en revisión (`native/Notch/notch.swift:166`).
- **Problema:** quien termina un bloque y solo consulta la barra no distingue finalización de pausa; en un cierre anticipado verá tiempo restante de una sesión ya terminada.
- **Propuesta:** una rama explícita para review: «✓» o «✓ 45 min», tooltip «Sesión terminada · Pendiente de valorar…». Conservar la acción actual de abrir la ventana; no añadir avisos ni sonido.
- **Coste:** bajo. Acción sugerida: `/impeccable clarify`.

### 7. P2 · «Profunda» tiene el aspecto de respuesta elegida antes de valorar

**Resuelto en ronda 3 · `357edd3`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** revisión final, ambos temas.
- **Evidencia:** `web/style.css:137` y `:139`; `20261017-180613-796998/light/appearance.png` y `dark/appearance.png`. El último botón tiene siempre el relleno de acción primaria; los tres envían y guardan directamente (`web/index.html:94`).
- **Problema:** juicio visual del modelo: la jerarquía sugiere una respuesta recomendada o preseleccionada y puede sesgar la reflexión. La probabilidad de sesgo no está medida con usuarios.
- **Propuesta:** dar el mismo peso visual a las tres respuestas y añadir una breve instrucción «Elige para guardar»; conservar el guardado en un clic y la nota opcional. No añadir un paso obligatorio.
- **Coste:** bajo. Acción sugerida: `/impeccable clarify`.

### 8. P3 · El borde de 1 px del calendario no sigue el tratamiento del audio

**Resuelto en ronda 3 · `7668448`.** Evidencia actualizada en `verification/RESULTS.md`, «Ronda 3: diseño». La evidencia y propuesta originales se conservan debajo como registro de la auditoría.

- **Superficie:** selector de Calendario, en Progreso.
- **Evidencia:** `web/style.css:164` frente al selector de música en `:88`; `20261017-180742-027759/calendar-light-compact/calendar-appearance.png` y `calendar-dark-compact/calendar-appearance.png`. Calendario usa borde de 1 px, radio 6 y fondo de página; música, sin borde y radio 8. Es el detalle ya conocido del encargo.
- **Problema:** juicio visual: el calendario parece un campo de otro sistema. El borde calcula solo 1,20:1 en claro y 1,25:1 en oscuro; no se considera por sí solo incumplimiento, porque texto, chevron y etiqueta también identifican el control.
- **Propuesta:** unificar los selects con fondo de superficie y radio común sin borde permanente, manteniendo chevron e indicador de foco claramente visible. Validar las cuatro capturas de calendario antes de decidir.
- **Coste:** bajo. Acción sugerida: `/impeccable polish`.

## Valoración heurística

Puntuaciones **del modelo**, escala 0–4; no son resultados de los checks ni una evaluación con usuarios.

| Heurística de Nielsen | Puntos | Motivo |
|---|---:|---|
| Visibilidad del estado | 2 | Atenuación y revisión en la barra ambiguas |
| Lenguaje y mundo real | 3 | Acciones breves; cierre en un clic poco explícito |
| Control y libertad | 3 | Continuar y Deshacer; historial recortado |
| Consistencia y convenciones | 2 | Radios y revisión nativa/web difieren |
| Prevención de errores | 3 | Objetivo opcional, límites de duración, nota conservada |
| Reconocer antes que recordar | 3 | Objetivos recientes; edición del reloj solo se revela al pasar/focalizar |
| Flexibilidad y eficiencia | 3 | Atajos y controles compactos; seis paradas en sonido |
| Estética y minimalismo | 4 | Reloj y espacio tranquilos, progreso separado |
| Recuperación de errores | 3 | Reintento y Deshacer; falta observación real de servicios |
| Ayuda y documentación | 2 | Ayuda contextual breve; faltan señales de recorte y guardado |
| **Total** | **28/40** | **Buen fundamento, con barreras concretas pendientes** |

Carga cognitiva: foco único, agrupación visual, jerarquía, secuencia, memoria y revelado progresivo funcionan. Dos alertas de la checklist (grupos y número de opciones): sonido presenta seis fuentes simultáneas; revisión anticipada reúne tres valoraciones, continuar y descartar. No se recomienda esconder esas acciones por superar un número arbitrario: sus grupos ya tienen sentido. El recorrido emocional empieza fácil (objetivo opcional), es tranquilo durante el trabajo y concentra su incertidumbre en el cierre, donde no se explica que valorar guarda.

## Auditoría técnica

| Dimensión | Web /4 | Nativo /4 | Alcance |
|---|---:|---:|---|
| Accesibilidad | 2 | 2 | Foco y contraste; etiquetas presentes, VoiceOver sin probar |
| Rendimiento | 3 | 3 | Código acotado; sin perfil de frames/energía |
| Temas / apariencia | 3 | 3 | Ambos temas web; notch negro deliberado, secundarios pendientes |
| Adaptación web / convenciones nativas | 3 | 3 | Ventana compacta comprobada; semántica de revisión mejorable |
| Integridad web / adaptación nativa | 3 | 3 | Sistema coherente; notch largo/sin notch renderizados, no interactuados |
| **Total orientativo** | **14/20** | **14/20** | Juicio sobre evidencia parcial, sin certificación AA |

No se encontró evidencia para pedir un cambio de arquitectura, sustituir SwiftUI ni introducir una librería de UI. Los 110 checks aprobados cubren flujos importantes, pero no comprueban los ocho hallazgos anteriores.

## No tocar

- La identidad monocroma, tipografía del sistema, cifras tabulares y un único reloj dominante.
- El objetivo opcional, el inicio directo y la separación entre sesión y progreso.
- La independencia de pausa de sesión y sonido, con texto de acción y estado confirmado por reproducción.
- El cierre reversible: seguir trabajando conserva nota y tiempo; descartar/eliminar ofrecen Deshacer.
- El notch negro y sus controles etiquetados; no añadir un reproductor de vídeo ni animación decorativa. Conservar las alternativas de movimiento reducido existentes.

## Límites y siguiente ronda

No se abrió la app instalada, no se escribió el estado personal y no se usó ratón/teclado global. Los runs nuevos informan `becameActive: false`, item de barra oculto y salida de audio silenciada.

No observado: barra de menús realmente visible (se auditaron payload y controlador); interacción real del notch con hover/menús, VoiceOver y foco nativo; animación nativa con la preferencia del sistema activada; reproducción de YouTube en red real, permisos reales de Calendario o importador de archivos del sistema. El movimiento reducido web se prueba emulando la regla CSS de producción, sin cambiar la preferencia del Mac. Los estados de error/carga de servicios se inspeccionaron mediante fixtures y código; no hay captura dedicada de cada uno. Tampoco hay captura actual de historial >20, biblioteca musical vacía ni pruebas de texto ampliado/zoom.

Los run JSON de apariencia miden contraste secundario de **5,11:1 claro / 5,47:1 oscuro** y placeholder de revisión de **4,63:1 / 4,88:1**: esos estados pasan; no extrapolar a la pausa ni al notch. La ausencia de hallazgos del detector no invalida los cálculos manuales.

Orden propuesto en la auditoría original (ejecutado en ronda 3): `/impeccable harden` para foco/contraste/radios/historial; `/impeccable clarify` para revisión y barra; `/impeccable polish` al final para unificar el selector. Se pueden elegir por separado o en otro orden; después conviene repetir `/impeccable audit` con evidencia de los estados corregidos.

Questions skipped: el encargo pide solo auditoría y deja la selección de propuestas para una ronda posterior. No se persiste `.impeccable/critique/`: la única escritura versionada autorizada es este informe.
