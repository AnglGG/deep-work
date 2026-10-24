# B2 — carrera de creación en upcoming

Inicio UTC: 2026-10-24T22:34:22Z. Responsable: GPT-6.1 Sol,
implementación directa sin subdelegación. Base confirmada:
`4225e0bbfe3c255bb78fe9a2ec7f4d69d13b2837`, árbol inicialmente limpio.
Medidor único al cierre: `/tmp/deepwork-upcoming-fixture-usage.json`.
Ventana compartida con otros frentes; no atribuye consumo individual.

## Causa y alcance

Evidencia original, conservada íntegra:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-a4853e39/verification/runtime/20261024-222650-448340-91abf037/calendar-planning/upcoming/`.
`upcoming.json` falla en «External plan edits are preserved while a failed
real-segment write stays pending». `calendar-fake.json` conserva creates=4,
notas del plan «Cambio externo» y ningún evento para el nuevo ID de sesión.
`state.json` conserva el tramo pendiente con calendarEvent={separate:true}
en su intento; no hay referencia reconocida de creación. El fallo podía afectar
la creación inicial en vez de la actualización que pretendía comprobar.

Solo se cambian upcoming.js, su regresión y este documento. No producto,
herramientas ni otros fixtures. El archivo legacy no se divide por rutina;
el código añadido y el nuevo archivo de pruebas quedan bajo 100 líneas.
Registro equivalente a RESULTS aquí por propiedad exclusiva del encargo.

## Contrato corregido

Antes de editar externamente el plan o activar failSave, espera observable con
plazo explícito de 3000 ms: creates===5, events[linked.id] existente, sesión y
primer tramo sin pendiente, referencia local del mismo ID/calendario Google,
separate=true y referencia de sesión reconocida. El helper evalúa con await
el resultado del predicado; una Promise resuelta en false no permite continuar.
El sondeo de 50 ms conserva un límite; no se añade un sleep de preparación.

Se registra una comprobación verde de esa precondición antes de inyectar el
fallo. Se comprueba además que el UPDATE fallido conserva exactamente el evento
ya creado y que el retry actualiza su fin con el mismo ID y contenido distinto.
Se mantienen todas las aserciones existentes: creates===5, pendiente, notas
externas, retry sin duplicación, conflictos protegidos y cadena de reinicio.
No hay otra precondición análoga que necesite cambios para este fallo concreto.

## Regresión

`node --test tests/unit/upcoming-fixture.test.js`: antes del fix, retorno 1,
0/2; falla por inyección sin creación observada y por aceptar Promise(false).
Después del fix, retorno 0, 2/2, 0.083 s. Ejecuta el helper y el bloque reales
del fixture, con borde calendarRequest simulado: primero creates=4 sin evento,
después creates=5 sin evento, después evento sin reconocimiento local, finalmente
referencia reconocida y estado limpio. Solo entonces admite ambas inyecciones.
El segundo caso usa reloj controlado y exige timeout de 100 ms ante false async.
Esta regresión fuerza creación diferida sin modificar el producto ni el fake
nativo; la integración WKWebView se acredita por separado.

## Feedback verde para integración

`zsh scripts/check.sh --group calendar-planning`: retorno 0, run
`20261024-223509-632863-2401a78b`, 278 checks, 48.83 s de runner incluido build
inicial. Unit: 226 checks, 4.60 s. Calendar-planning: 52 checks, 9.04 s,
cadena completa upcoming → upcoming-restore. Summary passed,
sourcesUnchanged y snapshotUnchanged true. La precondición nueva, el UPDATE
fallido que retiene el evento, el retry del mismo ID y el conflicto/restauración
tras reinicio pasan en WKWebView real con Calendario fake. Menú invisible,
becameActive=false y salida nativa silenciada. No acredita EventKit real.

Diff y regresiones revisados; `git diff --check` verde. No cambios visuales de
producto, ni nueva matriz necesaria. No se repite la cadena para buscar verde.
El summary del gate durable original aún no existe al terminar la dirigida;
sus grupos comunes no pueden acreditarse hasta que el runner lo cierre.

## Traspaso y límite de entrega

Commit de código y feedback verde: `07eab8d`.
`zsh scripts/check.sh --dry-run` reconoce unit/calendar-planning locales y
requiere los otros 27 grupos por ausencia de evidencia común en este worktree.
No se ejecuta check sin flags todavía: lanzaría cobertura amplia sin el summary
durable, compitiendo con el gate autorizado. Queda pendiente disponer de esos
verdes comunes mediante el lector de evidencia existente y cerrar con
`zsh scripts/check.sh` sin flags, comprobando deliveryReady=true y sus hashes.
No se declara entrega global acreditada. No se han editado ni copiado reportes
originales, ni se ha lanzado completa adicional o reintento de grupo.

La cadena conserva upcoming-restore.json en el mismo directorio upcoming:
7 checks verdes, incluido el conflicto protegido y el nuevo tramo tras reinicio;
upcoming aporta 45 checks. Ambas ejecuciones acreditan segundo plano silencioso.
El medidor se ejecuta una sola vez para 22:34:22Z–22:36:30Z, resultado incomplete
por el cierre común pendiente; ventana compartida, sin atribución individual.
No hay retrabajo tras entregar ni cambios de producto en este bloque.
