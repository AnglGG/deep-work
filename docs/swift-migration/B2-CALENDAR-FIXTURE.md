# B2 — corrección del fixture semanal de Calendario

Inicio: 2026-10-24T22:22:30Z. Responsable: GPT-6.1 Sol, implementación directa,
sin subdelegación. Medición al cierre: `/tmp/deepwork-calendar-week-fixture-usage.json`;
ventana compartida con otros frentes, sin atribución individual de consumo.

## Base y causa

HEAD inicial: `008d375ad8f73181be4cbaa5649f5a06b701f6a8`.
`92ec992c35d6e33865f711b27b5c7c7e0f090470` NO es ancestro literal
(merge-base `0e7a709dc9141ba4d6a1d43bb8de369ba9e59bd8`). Su documento
B2-REGISTRY-FIX sí está integrado: el diff completo entre ambos HEAD solo contiene
la ampliación de B2-COORDINATION. Las entradas de verificación coinciden con la
pasada fallida salvo los dos archivos del fix; no se ha modificado la base.

Informe original conservado intacto:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-b59bbc77/verification/runtime/20261024-221112-147959-5099f0d3/summary.json`.
27/28 grupos verdes, 571.469 s, snapshotUnchanged/sourcesUnchanged true.
El fallo `Week pointer move crosses to the adjacent day` se explica por desplazar
siempre una columna a la derecha desde el día actual: el domingo queda fuera de
la semana visible lunes–domingo. No exige cambios de producto.

## Cambio y contrato

Solo fixture legacy, regresión del fixture y este documento. Sin cambios en web,
native, módulos Swift, scripts o runner. Se mantiene el nombre y toda la cadena
calendar-ui; no se divide el archivo legacy por tamaño en este encargo.

El fixture elige la columna derecha cuando existe y la izquierda desde la última.
Usa la posición real de ambas columnas para el desplazamiento sintético y
`setDate` local para la fecha esperada. La aserción sigue exigiendo la fecha/hora
exacta; además conserva duración y verifica que Deshacer restaura ambos extremos
exactos. Ahora/Hoy siguen consultando el reloj real de la aplicación.

## Evidencia dirigida y reutilización

- `node --test tests/unit/schedule-ui-fixture.test.js`: retorno 0, 3/3.
  Miércoles 21/10/2026 14:30 → jueves 22, +120 px; domingo 25/10/2026
  14:30 → sábado 24, −120 px y −25 h por DST; domingo 29/03/2026 → sábado
  28, −23 h. Se ejecuta la función real del fixture en Node; no acredita layout
  WKWebView en miércoles. Zona de esta prueba aislada: Europe/Madrid.
- `zsh scripts/check.sh --group calendar-ui`: run
  `20261024-222316-555042-25ed45b7`, retorno 0: unit 224 checks (4.27 s),
  calendar-ui 130 checks (12.23 s); total 354, runner 45.79 s con build inicial.
  passed/sourcesUnchanged/snapshotUnchanged true. WKWebView real en domingo
  25/10 local: cruce a sábado y Deshacer exacto verdes; Ahora/Hoy verdes.
- Evidencia previa expuesta al lector existente mediante enlace simbólico del
  directorio original en verification/runtime, sin copiar ni editar recibos,
  hashes o resultados. `check.sh --dry-run` reconoce los 26 grupos independientes
  no unit de la pasada previa y solo pide unit + calendar-ui. Entorno compatible;
  diferencias de inventario: tests/unit/schedule-ui-fixture.test.js y
  verification/schedule-ui.js. El runner decide la vigencia por contenido.
- Baseline local `build/calendar-week-fixture-baseline.json` capturado después del
  cambio; no se usa como prueba de base verde ni para seleccionar entrega.

No se ejecuta completa adicional. La evidencia heredada depende de conservar la
ruta original. No acredita EventKit real, red ni futuras integraciones de otros
frentes; cada integración debe volver a evaluar vigencia por contenido.

## Cierre

Fix disponible en `13f1c162a5e23b4b73bb41f5c222587e6a544345` antes de
la puerta final, para desbloquear integración de los frentes.

`zsh scripts/check.sh` sin flags: retorno 0, run
`20261024-222420-101975-63795732`, 224 checks unit (3.31 s), runner 3.68 s.
`delivery.json`: deliveryReady true, executedGroups [unit], 27 grupos
reutilizados (calendar-ui de la dirigida y 26 de la pasada previa), missingGroups
vacío. Summary passed/snapshotUnchanged/sourcesUnchanged true; inventario actual
contrastado con inputHashes y coincidente. No se repitió completa, ni se modificó
código después de la dirigida. La repetición de unit la impone la puerta existente.

Revisión: diff y regresiones revisados, sin UI de producto modificada ni matriz
visual nueva requerida. El runtime de calendario contiene las comprobaciones
verdes exactas de Ahora, Hoy, desplazamiento semanal y Deshacer. El caso interior
se acredita con la regresión de la función real, no con otro recorrido WKWebView.
No reintentos, no fallos nuevos ni retrabajo tras entregar dentro de esta ventana.
Registro equivalente a RESULTS en este documento por propiedad exclusiva del encargo.
Medidor ejecutado una sola vez para 22:22:30Z–22:24:25Z; ventana compartida.
