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


## Instalación candidata R5 — 25/10/2026

Autorización persistente de Ángel: «Pues instala la versión cuando lo tengas»;
incluye sustitución coordinada y cierre normal si fuese necesario, nunca forzado.
Implementador único GPT-6.1 Sol, sin subdelegación. Binding T3 comprobado:
`t3/install-r5-candidate`, worktree `t3-6426ad30`, HEAD/base explícita
`3d0f35e503eb7229bd898fbcf4c42d7d57c9f4bb` (integra candidata `0a8ad80`).
AGENTS, angl-development, build_state y procedimiento/última instalación leídos.
Checkout raíz y su edición ajena de AGENTS sin tocar; solo documentación aquí.

Inicio registrado UTC **14:14:30Z**; orientación anterior fuera de la ventana.
Intercambio **14:15:16.694020Z**. Candidata exacta:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-300862e7/build/Deep Work.app`.
Destino: `/Users/angelgallegogueto/Applications/Deep Work.app`.
Backup nuevo recuperable:
`/Users/angelgallegogueto/Applications/Deep Work Backups/20261025T141516Z-094ec191/Deep Work.app`.
Los dos backups anteriores `20261025T110538Z-89b2dac0` y
`20261025T124010Z-af503465` conservan contenido, tipos, permisos y propietarios.

Recibo exacto R5: `t3-300862e7/verification/runtime/20261025-140514-951173-650ddeee/delivery.json`,
SHA256 `5ed4f0ce4abe3773e38d4e7c94f78ac527b4f7606a4c9d5a3a811c3a184c7c3a`.
`deliveryReady:true`, sin grupos ausentes, 41 grupos; **636 inputHashes**
contrastados sin diferencias tanto en origen como en este worktree. Referencias
de los summaries presentes; summary final passed/snapshotUnchanged/sourcesUnchanged
true. Revisión de diff objetivo/input/calendario y PNG objetivo/minutos/musicfocus
transmitida por el coordinador; este instalador no afirma haberla repetido.
No producto, build, suites ni puerta nueva: se conserva el recibo vigente.

Fuente/receta/recursos de ambos worktrees coinciden con source-manifest.
SHA256 manifiesto `91d9f0f5551f825d3f7ede5b97ef21997a074378a30dcd95fc70eee073ff4900`.
Los 23 archivos de origen, staging e instalada coinciden con candidate-evidence.
Digest agregado instalado (JSON rutas→SHA256 ordenado compacto):
`de0e18760efd952fbdda1efe8ab4a8a409d72fdd679032442ce997b8e83dedcf`.
Fingerprint binario origen/instalada y manifiesto:
`389eb74282be0a93d4e0190de13f7bb1e0cbec9d7a063cea0e35e6f6c85d576c`.
Firma estricta `codesign --verify --deep --strict` válida para origen, anterior,
staging, instalada y backup; Authority Apple Development: Ángel Gallego
(FYT3CY62ZP), TeamIdentifier P8S62G64UF, BundleID local.angel.deepwork.

Inventario `proc_pidpath`: ningún proceso dentro del bundle instalado al inicio,
antes del intercambio ni al terminar. PID anterior 86304 ya no existía al
reidentificarlo. No hizo falta cierre; no se enviaron solicitudes de terminación.
Copia `ditto --rsrc --extattr --acl`, validación de contenido/metadatos/firma y
mismo filesystem; intercambio atómico `renameatx_np(RENAME_SWAP)` y traslado de
la anterior al backup, con reversión prevista ante fallo. No hizo falta rollback.
Digest del backup/anterior:
`a45d4e5b288f5fcbbe7a2b483ab1092174768ecbfcf74dae982c37bb947886ad`.
El staging se trasladó al backup; no queda staging residual. Para deshacer,
seguir el intercambio inverso descrito arriba con app sin procesos, conservando
ambas versiones; no ejecutar el backup ni cambiar datos.

Estado personal idéntico antes/después de sustituir con app detenida: SHA256,
size, mtime, inode y modo; valores solo en memoria, sin registrar contenido ni
huella personal. Sin escrituras de state/preferencias, apertura final, foco,
entrada global, sonido, permisos, llavero, servicios ni tccutil. No se tocó
build/verified ni build/installed-*. Se conservaron fuentes/candidata/runs/cadena;
no se hizo limpieza ni auditoría expansiva.

Preflight y swap retornaron 0; validación binaria instalada posterior también.
Evidencia local y scripts exactos: `build/video-ux-r5-installation/` (evidence.json,
preflight.py, swap.py, start.json y usage-command.json). No se suben al repositorio.
Medidor local ejecutado **una sola vez**, retorno 0/result passed para instalación:
`/tmp/deepwork-video-ux-r5-install-usage.json`, ventana compartida
14:14:30Z–14:15:37Z, sin atribución individual. Cero sesiones observadas; las
inferencias activas pueden faltar, no acredita consumo cero ni ahorro.
Documentación/commit posteriores fuera de esa lectura; no se repite el medidor.

La sustitución acredita integridad del artefacto y del estado durante el swap,
no la experiencia personal instalada. Haptics físicos y recorrido personal
siguen pendientes. Primera Agenda ~80 ms y modos habituales ~26–32 ms/dial
~9 ms proceden de carga sintética; hay picos mayores documentados en RESULTS,
sin promesa de 60 fps ni resolución total basada en tests sintéticos.


## Instalación Video153440 — 25/10/2026

Autorización expresa actual de Ángel: «Instalalo», revocando el aplazamiento;
cierre normal autorizado, nunca forzado y sin apertura posterior. Implementador
único GPT-6.1 Sol, sin delegación. AGENTS, angl-development, medición y procedimiento
R5 consultados. Binding T3 confirmado por t3_worktree_status: rama
`t3/install-verified-build`, worktree `t3-520f17a1`; HEAD/base exacta
`e8b57efc672b89b5f8c4555853e832dc5e711f3c`, árbol inicialmente limpio.
Inicio de ventana UTC **17:05:24Z**; orientación previa fuera de medición.
Instalación comprobada a **17:06:21.762562Z**.

Candidata exacta: `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-ce10f9ce/build/Deep Work.app`.
Destino: `/Users/angelgallegogueto/Applications/Deep Work.app`.
Backup recuperable nuevo:
`/Users/angelgallegogueto/Applications/Deep Work Backups/20261025T170621Z-5c2dc9e3/Deep Work.app`.
Los tres backups anteriores conservan contenido, tipos, permisos y propietarios.

Preflight rc 0: recibo `t3-ce10f9ce/verification/runtime/20261025-165315-297169-8216bae0/delivery.json`,
SHA256 `667a52c8b6eed34e48b8046a82c1b0ccfea60ee88c6b2baccfbfe62b33d438a1`;
deliveryReady:true, 41 grupos, sin grupos ausentes, summary
passed/snapshotUnchanged/sourcesUnchanged:true. **660 inputHashes** coinciden tanto
en fuente como en este worktree; referencias de summaries presentes. Fuente,
receta y recursos coinciden con source-manifest. Revisión crítica y tres PNG
transmitidos por Astra; este instalador no declara haber repetido esa revisión.
No producto, build, suites ni puerta nueva: se conserva evidencia vigente.

Manifiesto `build/video153440/candidate-manifest.json` del origen SHA256
`79c5260c2341fa51b7745af0a43f4a9fb3c0b3b48b431d01d2b3f4d426cdf5f6`.
Origen, staging e instalada coinciden exactamente en los 23 archivos.
Digest agregado JSON rutas→SHA256 ordenado compacto:
`158c511419a5885709c96ec5c3aade2b440997f44cd6eacee653ca209fabaf1f`.
Fingerprint binario instalado/origen, normalizando las rutas como en build_state:
`6815df9f5b91603b1c66df4d0522ac62ec5a2417294afeeeba18dc90f41685fc`.
CDHash `fffe03f904ec8854431ba78d3f62d91feab12f0e`.
Firma estricta/deep válida en origen, anterior, staging, instalada y backup;
Authority `Apple Development: Ángel Gallego (FYT3CY62ZP)`, equipo `P8S62G64UF`,
BundleID `local.angel.deepwork`.

Identificación Info.plist/executable y proc_pidpath: sin procesos dentro del bundle
instalado al inicio, antes del intercambio y al terminar. No hizo falta solicitar
terminación normal. Copia `ditto --rsrc --extattr --acl`, comprobación de contenido,
metadatos y firma; intercambio atómico reversible `renameatx_np(RENAME_SWAP)` en
mismo filesystem; traslado íntegro de la anterior al backup.
Digest de la anterior/backup:
`de0e18760efd952fbdda1efe8ab4a8a409d72fdd679032442ce997b8e83dedcf`.
Estado personal idéntico en SHA256/size/mtime/inode/mode inmediatamente antes y
después del intercambio final, con app detenida. Valores solo en memoria; no
contenido ni huella personal registrados. Sin escrituras manuales de estado,
preferencias, permisos, servicios personales, red, sonido, foco, input global,
llavero, tccutil, push ni PR. No se abrió la instalada.

Incidente conservado: primer swap rc 1 por error del comprobador temporal al
calcular relative_to del destino respecto al worktree fuente. Reversión automática
realizada; digest R5 anterior y firma estricta confirmados antes de reintentar.
Se corrigió únicamente el cálculo de fingerprint usando rutas normalizadas;
segundo swap rc 0. Ninguna recompilación ni repetición de suites. Staging de ese
primer intento conservado, sin limpieza ambigua:
`/Users/angelgallegogueto/Applications/.Deep Work-stage-20261025T170600Z-ff0d6bd8.app`.
Directorio de backup reservado en ese intento, `20261025T170600Z-ff0d6bd8`, vacío
conservado; el backup recuperable es el de 17:06:21Z indicado arriba.
El staging final pasó al backup. Para deshacer, seguir el intercambio inverso
inicial de este documento con app sin procesos y conservando ambas versiones;
no ejecutar el backup ni modificar datos. No se ejecutó esa restauración final.

Evidencia y scripts locales: `build/video153440-installation/` (evidence.json,
preflight.py, swap.py, first-attempt.json, start.json y usage-command.json).
Se conservan fuentes, candidata, runs y cadenas transitivas; sin limpieza ni
modificación de build/verified, build/installed-* o AGENTS ajeno.
Medidor UNA vez, rc 0/result passed: `/tmp/deepwork-video153440-install-usage.json`,
ventana compartida UTC 17:05:24Z–17:06:26Z; dos sesiones Codex observadas, sin
atribución individual. Solo registros locales; inferencias activas pueden faltar,
tokens/caché no acreditan cuota ni ahorro. Documentación y commit posteriores
fuera de lectura; no se repite. Esta instalación acredita integridad de artefacto
y estado durante el swap; no aceptación personal, haptics físicos ni 60 fps.
