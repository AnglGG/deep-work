# Desbloqueo del registro B2

Base: `0e7a709dc9141ba4d6a1d43bb8de369ba9e59bd8`.
Inicio UTC: `2026-10-24T22:07:14Z`. Responsable: implementación Sol.
Medidor al cierre: `/tmp/deepwork-swift-registry-fix-usage.json`; ventana compartida.

El fixture conserva fuentes y harness reales (`verification/swift` y
`verification/swift-modules`). Los módulos añadidos usan nombres sintéticos;
si existe el nombre de módulo o harness, se busca un sufijo libre antes de escribir.
El smoke aplica la misma política y conserva compilación, ejecución, selección
de grupos y propagación desde Sessions. No modifica módulos de producto.

Regresión: `test_swift_registry_isolation.py` crea cinco frentes preexistentes,
un nombre sintético ocupado y sus harness. Comprueba conservación byte a byte,
carga real del registro, selección real en subprocess y los cinco grupos nuevos.
Solo la ejecución del compilador se sustituye en esa prueba unitaria; el smoke
real se ejecuta aparte.

Antes del fix: `/tmp/deepwork-registry-before.log`, dos casos, un fallo y un error
(`FileExistsError` y harness ausentes). Después: `/tmp/deepwork-registry-after.log`,
8 pruebas verdes (`python3 -m unittest discover -s tests/tooling -p 'test_swift_registry*.py'`).
Las guardas negativas existentes de imports, ciclos, dueños y tamaño siguen activas.

## Dependencias exclusivas de harness

Formato exacto dentro de `module.json` (los otros campos de `tests` permanecen):

```json
"tests": {
  "group": "swift-historyui",
  "harness": "verification/swift-modules/HistoryUI",
  "runner": "module",
  "visual": true,
  "dependencies": ["Infrastructure"]
}
```

`tests.dependencies` es opcional, con valor predeterminado `[]`; solo admite una
lista de nombres de módulos existentes. No autoriza imports en producción ni
cambia `dependencies`. La biblioteca se construye con su grafo de producción;
`--module HistoryUI --test` construye y enlaza además los proveedores de prueba y
sus dependencias de producción. El build B1 sin módulo conserva su harness
implícito y agrega las dependencias de prueba de sus módulos de sesión.
No se agregan las dependencias de harness de los proveedores: no se ejecutan
sus pruebas como parte de otro harness.

Los ciclos de producción siguen rechazados; un harness que usa una biblioteca
que a su vez consume el módulo probado no constituye un ciclo de compilación.
Los harness son terminales del grafo, sin dependencias entrantes de producción.
Un cambio en proveedor o dependencia de producción selecciona el harness
consumidor e invalida su evidencia, sin propagar un vínculo de prueba hacia los
consumidores de producción posteriores. La selección conserva cadenas B1.

`Metal` se admite como framework declarado de UI/adapters; `rules` sigue limitado
a Foundation. No se habilita MetalKit ni se modifican manifests de los frentes.

Validación dirigida: 16 pruebas Swift verdes, incluyendo propagación e invalidación
mediante `groups`/`coverage_plan` reales en subprocess. Log:
`/tmp/deepwork-harness-feedback.log`. Enlace real compilado y ejecutado de
`CompatibleDocument` desde harness sin dependencia de producción en Infrastructure:
`verification/runtime/registry-harness-real/group.log`; build de producción no
produce `libInfrastructure.dylib`, build de test sí. El fixture también copia las
fuentes externas declaradas para que ese build use el StateStore real aislado.
Smoke compilado 5/5: `verification/runtime/registry-fix-smoke/group.log`.

## Cierre y límite observado

Commits funcionales cherry-pickeables, en orden: `ee8881d`, `27a4019`.
Revisión del diff sin errores (`git diff --check`); código mantenido <100 líneas
por archivo. `scripts/swift_sources.py` conserva sus guardas sin cambios.

| Comando | Retorno | Evidencia / duración |
| --- | --- | --- |
| unittest `test_swift_registry_isolation.py`, antes | fallo | 1 fallo + 1 error; logs preservados en `verification/runtime/registry-fix-smoke/` |
| unittest `test_swift*.py`, después | 0 | 16 tests, 1,36 s; guardas negativas y selección/invalidation reales |
| Smoke compilado con frentes preexistentes | 0 | 5 harness; `verification/runtime/registry-fix-smoke/group.log` |
| Build producción y harness con Infrastructure | 0 | `verification/runtime/registry-harness-real/group.log` |
| `zsh scripts/check.sh --quick` | 0 | run `20261024-221032-145635-8afc5932`, 221 checks, 2,39 s |
| `zsh scripts/check.sh` sin flags | 1 | run `20261024-221112-147959-5099f0d3`, 571,47 s, 27/28 grupos verdes |

La puerta requirió cobertura amplia porque scripts/registro/smoke son tooling
compartido. Se conservaron sin modificación los summaries B2 originales para
validación automática; sus grupos fueron invalidados por los cambios compartidos.
No se repitió ninguna suite completa adicional ni se excluyeron pruebas.
`swift-session`: 104 checks verdes, incluyendo compilación y ejecución del smoke.
El informe final conserva `sourcesUnchanged:true` y `snapshotUnchanged:true`.

Único fallo: `calendar-ui/schedule-ui`, «Week pointer move crosses to the adjacent
day». El bloque está en domingo 25/10/2026 y el escenario exige moverlo a la
derecha hasta el lunes siguiente, fuera de la semana visible. Escenario y
`schedule-controller.js` tienen los mismos hashes que la base B2 verde anterior
a medianoche local. Es ajeno a los cambios de este parche y queda pendiente al
integrador: no se editaron sus archivos ni se reintentó para ocultar el fallo.
No hay recibo `deliveryReady:true`; los 27 grupos verdes quedan disponibles.

Resumen original:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-b59bbc77/verification/runtime/20261024-221112-147959-5099f0d3/summary.json`.
Revisión: `build/reviews/registry-fix-20261024.json`.
Medidor ejecutado una vez, resultado `incomplete` por el gate pendiente:
`/tmp/deepwork-swift-registry-fix-usage.json`. Ventana compartida con otros trabajos;
no atribuye consumo individual ni se suman tiempos solapados.

Registro de evaluación: alcance tooling B2; orientación con mapa/skill existente;
primer flujo reproducido antes y verde después; runner 571,47 s; ninguna repetición
amplia; sin retrabajo posterior a entrega hasta este cierre. La ampliación de
harness/Metal fue autorizada durante la implementación, antes del gate final.
