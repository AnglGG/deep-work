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
