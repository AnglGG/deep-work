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
