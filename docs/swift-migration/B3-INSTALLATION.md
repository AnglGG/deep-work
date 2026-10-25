# B3 — instalación Swift final

Implementador único: GPT-6.1 Sol medium/default, sin subdelegación.
Inicio UTC: 2026-10-25T11:04:26Z; sustitución: 2026-10-25T11:05:38.768470+00:00.
Base aislada: `5c636678c70ee649b7375abf7f35b45062354f63`. Solo documentación en este worktree;
checkout raíz y su AGENTS ajeno sin editar. Se consultó angl-development,
medición local, mapa del proyecto, build_state y cierre B3-INTEGRATION.

## Autorización y operación

Autorización vigente transmitida por Astra: «Ya» a sustituir la app conservando
sus datos, con cierre normal si fuese necesario. Prevalece para esta operación
sobre la prohibición anterior de intervenir en la app instalada. No autoriza
apertura, cierre forzado, cambios de datos, permisos ni servicios personales.

Instalada: `/Users/angelgallegogueto/Applications/Deep Work.app`.
Artefacto exacto: `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-38c5b9e1/build/Deep Work.app`.
Backup recuperable: `/Users/angelgallegogueto/Applications/Deep Work Backups/20261025T110538Z-89b2dac0/Deep Work.app`.

Inventario de procesos por proc_pidpath: ninguno dentro del bundle instalado,
al principio, antes del intercambio y al terminar. No se envió AppleScript ni
solicitud de cierre; no hubo persistencia por cierre. Copia nueva con
`ditto --rsrc --extattr --acl` a ruta temporal única del mismo filesystem;
contenido, tipos/permisos/propietarios y firma comprobados antes de sustituir.
Intercambio atómico `renameatx_np(RENAME_SWAP)`; la app anterior se trasladó
íntegra al backup. La operación tenía reversión mediante otro intercambio si
fallaba la validación posterior. No hizo falta rollback ni se mezclaron bundles.

Para deshacer: con la app sin procesos, intercambiar el bundle instalado por el
backup mediante el mismo procedimiento atómico, verificando antes su contenido y
firma y conservando la versión sustituida. No ejecutar el backup para restaurar;
no tocar datos ni preferencias. Este procedimiento no se ha ejecutado.

## Evidencia comprobada

Recibo: `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-38c5b9e1/verification/runtime/20261025-104339-594581-a49a7284/delivery.json`.
SHA256: `f6c225c90c535685053b923baf21547f136e9f732140032950de3dfa0c4bdade`.
`deliveryReady:true`, 41 grupos; 612 hashes coinciden en fuente y worktree actual.
Summary original mantiene passed/snapshotUnchanged/sourcesUnchanged true.
Fuentes/receta/recursos y binarios coinciden con source-manifest y evidencia
firmada B3. No se ejecutaron build, suites ni una nueva puerta de entrega:
se conserva la evidencia acreditada, sin cambios de código/fixtures/tooling.

Identidad: `Apple Development: Ángel Gallego (FYT3CY62ZP)`.
TeamIdentifier real: `P8S62G64UF`; FYT3CY62ZP pertenece al nombre del
certificado. BundleID compatible anterior/final: `local.angel.deepwork`.
`codesign --verify --deep --strict` retorna 0 para origen, anterior, staging e
instalada. No se recompiló ni cambió ninguna firma.

Los 23 archivos instalados coinciden exactamente con el inventario firmado.
Digest agregado (SHA256 del JSON de rutas→SHA256, claves ordenadas, separadores
compactos): `09ef96af8cd58cecf11f4660bab4e8f3bbad37a20404510bd603b353e371e54d`.
Huella binarios del manifiesto: `0e78b642689279fc9490bc4e73d23e3069284115f2fb73c6be4c7be2d337041d`.
Backup coincide con el contenido y metadatos de la app anterior; digest agregado:
`8199d242f721205263bb5f7af97ea027ec76cadf419032373cad73eb84d63afa`. Evidencia compacta local:
`build/b3-installation/evidence.json`.

Estado personal: SHA256 y size/mtime/inode/mode de state.json idénticos justo antes
y después de sustituir, con app detenida. No se registró contenido ni huella
personal en los informes; no se escribió state ni se intervinieron preferencias.
Datos y preferencias permanecen en sus ubicaciones. No se probaron servicios,
red, calendario personal, reproducción ni flujo de usuario de la app instalada.
No apertura, foco global, permisos, instalaciones adicionales, push ni PR.

## Incidencias y medición

El primer preflight retornó 1 por equiparar erróneamente FYT3CY62ZP con
TeamIdentifier. Se contrastó codesign: la Authority es la solicitada y el equipo
es P8S62G64UF. Se corrigió solo el comprobador temporal; segundo preflight y
sustitución retornaron 0. Ningún fallo de producto ni modificación de app en el
preflight fallido. Sin repetición de suites ni retrabajo tras entregar.

Medidor local una vez al cierre: `/tmp/deepwork-swift-install-usage.json`.
Ventana compartida, sin atribución individual ni medición CPU/energía.
Medidor retorno 0, result passed, UTC11:04:26Z–11:06:13Z. Solo registros locales;
no encontró sesiones Codex y sí una Claude: las inferencias activas pueden faltar,
por lo que no mide el consumo de este implementador. Documentación y commit
posteriores quedan fuera de la lectura; no se repite el medidor.


## Actualización corregida por latencia — 25/10/2026

Instalación autorizada expresamente: «Pues instala la versión cuando lo tengas».
Implementador único GPT-6.1 Sol medium/default, sin subdelegación. Binding de este
worktree `t3-5c39067b`, base resuelta `82545a3ec4e99f02fa6c886e6a745024858a0576`.
Solo se actualiza documentación aquí; no se modifica raíz ni AGENTS ajeno.
Inicio del preflight UTC 12:39:44Z; intercambio 12:40:11Z. La orientación documental
previa queda fuera de la ventana del medidor.

Candidata exacta: `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-99c05e28/build/Deep Work.app`.
Recibo: `t3-99c05e28/verification/runtime/20261025-122430-230328-bc5acf4f/delivery.json`,
SHA256 `6317cdd69ad4d407dc04b27470759c4b3ea7d7d2b96738dadfb52852b7690d38`.
`deliveryReady:true`, 41 grupos; **625 inputs** contrastados en origen y en este
worktree sin diferencias. Summary passed/snapshotUnchanged/sourcesUnchanged true.
Fuente/receta/recursos coinciden con source-manifest y candidate-evidence;
fingerprint binario `bfbab62673599e944459fe0aacb3970578a0b8ef13931b5a290abfecf959ba13`.
No build, suites ni puerta adicional: se conserva la evidencia vigente revisada
por el coordinador (diff de persistencia/motion y PNG).

Preflight y sustitución retornaron 0. `proc_pidpath` no encontró procesos dentro
del bundle instalado al principio, antes del swap ni al terminar. No se solicitó
cierre: no hubo persistencia por cierre normal. Copia con
`ditto --rsrc --extattr --acl`, comprobación de contenido, tipos, permisos,
propietarios y firma; intercambio `renameatx_np(RENAME_SWAP)` en el mismo filesystem.
Backup recuperable nuevo:
`/Users/angelgallegogueto/Applications/Deep Work Backups/20261025T124010Z-af503465/Deep Work.app`.
Coincide con contenido/metadatos anteriores, con firma estricta válida. Digest
anterior `09ef96af8cd58cecf11f4660bab4e8f3bbad37a20404510bd603b353e371e54d`.
El backup legacy `20261025T110538Z-89b2dac0/Deep Work.app` conserva contenido y
metadatos. Rollback previsto por intercambio inverso, disponible y no ejecutado.

Origen, staging e instalada: firma estricta válida, Authority
`Apple Development: Ángel Gallego (FYT3CY62ZP)`, TeamIdentifier `P8S62G64UF`,
BundleID `local.angel.deepwork`. Los 23 archivos finales coinciden exactamente;
digest agregado `a45d4e5b288f5fcbbe7a2b483ab1092174768ecbfcf74dae982c37bb947886ad`.
Estado personal idéntico en SHA256 y size/mtime/inode/mode antes/después con app
sin procesos; valores solo en memoria, sin contenido ni huella personal registrada.
Sin escrituras de estado/preferencias, permisos, llavero, servicios personales,
red, daemons, foco ni input global. No se abrió la instalada al terminar.
Evidencia compacta: `build/latency-installation/evidence.json`.

El staging pasó a ser el backup mediante rename: no queda staging residual.
Se conservan candidata, fuentes, instalada, backups y todos los runs/evidencias
existentes, incluida cadena y últimos tres; no se hizo auditoría ni limpieza de
otros worktrees, ni se tocó build/verified o build/installed-*.

La corrección de latencia se acredita con fixtures sintéticos según
[B3-LATENCY-REGRESSION](B3-LATENCY-REGRESSION.md); hubo picos hasta 72 ms,
sin promesa de 60 fps. Esta sustitución no prueba el recorrido personal instalado.
Medidor ejecutado una vez, retorno 0, result passed:
`/tmp/deepwork-latency-install-usage.json`, ventana compartida UTC
12:39:44Z–12:40:19Z, sin atribución individual. Cero sesiones Codex/Claude
observadas; inferencias activas pueden faltar, no acredita consumo cero ni ahorro.
Documentación/commit posteriores fuera de la lectura; no se repite el medidor.
