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
