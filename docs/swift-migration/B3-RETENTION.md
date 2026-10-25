# B3 — conservación y limpieza final

Cierre del 25/10/2026, sin código, builds, suites, instalación ni apertura de apps.
Base resuelta: `8f0c7f87c7faa93cbb02a23b7fa3096b6d3e5096`.
T3 confirmó `attached:true`, worktree `t3-15d1fe0d`, rama
`t3/b3-retention-cleanup`, raíz `/Users/angelgallegogueto/Developer/deep-work`.
Se consultaron `angl-development`, su referencia delegación/medidor y el AGENTS
raíz: sus 23 líneas ajenas añadidas siguen intactas. Sin subdelegación.

## Retirada ejecutada

Únicamente `/tmp/deepwork-b3-agents-193b0f4.md`: **16.990 bytes lógicos**,
20.480 bytes asignados al archivo según `stat`, un enlace duro, archivo regular.
SHA-256: `6b32483032b0fdecde1334d1f6a1e5e13ecb82cacb351105567c7ce23ea5270d`.
Era una copia exacta de `193b0f4:AGENTS.md`, recuperable desde Git. La búsqueda
textual en los 34 checkouts solo encontró dos inventarios que documentaban su
procedencia; ningún consumidor. `lsof` retornó 1 sin procesos. Se retiró mediante
`unlink` de esa ruta explícita tras revalidar contenido y ausencia de ejecuciones.

No se afirma ahorro físico neto en APFS: el manifiesto nuevo ocupa 9.349.022 bytes,
además del informe y auxiliares de auditoría. El volumen de auditoría supera esta
pequeña retirada. No se contabilizan como ahorro los intermedios propios archivados.

## Conservación y límites

Inventariados 1.157 artefactos de build/runtime y 165 entradas temporales Deep Work.
El manifiesto contiene rutas, tamaños, enlaces y motivos; sus sumas pueden contar
un mismo árbol por varios enlaces y no representan espacio físico único.
No se retiró ningún run, compilación, diagnóstico, captura, reporte ni worktree:
el conjunto mezcla evidencia reutilizada, pares visuales y pruebas exploratorias,
sin una clasificación global que demuestre qué compilaciones son prescindibles.
Se aplicó el fallback autorizado de conservar lo dudoso y limpiar el temporal inequívoco.

Se conservan todos los originales y 110 runs visibles desde el cierre final
(108 referencias externas), sus inputs/binarios/reportes y referencias transitivas;
también la última entrega válida anterior, la final y los tres runs más recientes
`20261025-101049-500823-ae28680d`, `20261025-104104-339769-12a45cd5` y
`20261025-104339-594581-a49a7284`. Al no retirar runs no se podó ningún grafo.
Se excluyeron de limpieza raíz y los worktrees sucios `t3-2e7f3df3` y
`t3-8da69e80`; los nueve archivos no seguidos quedaron intactos.
`build/verified` y `build/installed-*` no se recorrieron. Se conservan todos los
`/tmp/deepwork-*-usage.json` y reportes de recuperación de audio Terminal/T3.
No se leyó ni escribió el estado personal de la app.

## Invariantes comprobados

`ps` no mostró builds/tests/instalaciones activos antes de inventariar ni de borrar;
T3 solo mostró este hijo en ejecución. Los hashes antes/después coinciden para
12.102 archivos seguidos en 34 checkouts, los nueve no seguidos y 93.109 entradas
de evidencia del árbol final, siguiendo enlaces a sus originales; ninguno colgante.
El AGENTS raíz y su diff ajeno coinciden byte a byte. Las 612 entradas del recibo
coinciden con raíz, checkout final y este checkout, antes y después.

La instalada `~/Applications/Deep Work.app` (64 entradas) y la final
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-38c5b9e1/build/Deep Work.app`
(23 entradas) conservan todos sus hashes y firma Apple Development FYT3CY62ZP.
`codesign --verify --deep --strict --verbose=2` retornó 0 en ambas antes/después;
el orden de mensajes internos varió, su contenido coincide. Solo lectura, sin abrir.

Recibo conservado:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-38c5b9e1/verification/runtime/20261025-104339-594581-a49a7284/delivery.json`.
SHA-256: `f6c225c90c535685053b923baf21547f136e9f732140032950de3dfa0c4bdade`.
Sigue `deliveryReady:true`, con 41 grupos referenciados existentes y summary
`passed/snapshotUnchanged/sourcesUnchanged:true`. No se repitió ninguna suite;
la comprobación acredita conservación, no vuelve a probar comportamiento.

Manifiesto local completo en este worktree:
`build/b3-retention/retention-manifest.json.gz` (JSON gzip, lectura posterior validada).
SHA-256: `880f3589ff54f599836a61519440af10610a1568b9a9d27a9057bae13a73d3c5`.
Incluye inventarios, hashes antes/después, firmas, referencias, retirada y comparación.
Las lecturas de auditoría tardaron 28,75 s y 21,76 s; no son tiempo de runner.

Medidor: `/tmp/deepwork-b3-retention-usage.json`, una sola lectura local al cierre,
retorno 0, resultado `passed`, UTC `10:55:52Z–11:00:29Z` del 25/10/2026.
Ventana compartida (una sesión Codex y una Claude), sin atribución individual;
la documentación/commit posteriores a la lectura no se vuelven a medir.
