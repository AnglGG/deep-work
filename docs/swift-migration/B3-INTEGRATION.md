# B3 — integración Swift

Responsable: GPT-6.1 Sol (implementador único); Astra coordina/revisa.
Inicio UTC: 2026-10-24T22:59:32Z. Base: 7943e33a02dc4be5d2c0555b3c2b243a85579e18.
Medidor al cierre, una vez: /tmp/deepwork-swift-b3-integration-usage.json;
ventana compartida, sin atribución individual. Sin subdelegación.

## Plan y contratos

1. Documento único → Sessions único → iniciar/pausar/finalizar → Historial real →
   journal durable → reconciliación Calendar → ACK → sincronización. Probar replay
   en límites de caída, cambios posteriores y rollback. Solo servicios externos fake.
2. Preparación revalidada con metadatos atómicos al inicio, edición/undo de tramos,
   un pulse, Sonido y surfaces. Resolver hosting completo de Calendario/Sonido.
3. Entrada/packaging Swift real y pruebas de interacción/composición ocultas;
   conservar referencia legacy hasta acreditar sustitutos.
4. Revisar PNG/diff, puerta por impacto sin flags, commits/evidencia/mapas.

Composition conecta capacidades; no posee registros ni reimplementa políticas.
El drainer y synchronize comparten exclusión serial: ninguna compensación se
consume antes del ACK del journal. Un error conserva el pendiente para reintento.
La UI solo recibe capacidades/vistas. No instalar ni abrir la app personal.

## Estado

Composición y packaging implementados en `38847c2`. Primer flujo y variantes
integradas verdes. Entrega/paridad pendientes; no se acredita migración completa.

## Implementación integrada

- `NativeRuntime` abre CompatibleDocument una vez y crea un único SessionsAPI.
  ProgressController exporta mediante ese mismo store. Shell no abre un documento.
- Historial confirma transacción+outbox antes de despertar composición. El drainer
  serial reconcilia cada pendingHistoryMutation, ACKea su ID tras metadatos y
  compensaciones durables y después sincroniza. Calendar.beforeSynchronization
  impide que una acción de UI consuma compensaciones antes del ACK. Los fallos
  conservan pendientes; entradas editadas/borradas posteriormente no atascan replay.
- CompatibleSessionStore escribe registros y SessionEffectJournal atómicamente.
  Recibos versionados se coalescen por ID; metadata/audioPaused no generan efectos
  de tiempo. Replay de lifecycle no importa indiscriminadamente todo el historial.
- Calendar.preparedSession revalida y entrega metadata `plannedEvent`, destino y
  `separate:true` a startPrepared en la misma transacción. No se utiliza attachPlan
  después del inicio. Objetivo personalizado, preferencias libres y plan intacto.
- RuntimeSegmentEditing compara la versión actual de Calendar y adapta al esperado
  actual de History; conserva HistoryReceipt para undo.
- AppShell posee Timer y tick; Sessions.tick posee checkpoint/cierre. SessionScreen
  solo refresca su presentación. El cierre automático anuncia toast/notas; el pulso
  de presentación expira el toast sin otro tick. Sonido recibe fase/identidad
  confirmadas antes de reproducir; pausa manual escribe audioPaused por Sessions;
  cierre/suspensión fuerzan pausa incluso si se permitía seguir escuchando.
- Hosting completo: Sesión/Calendario/Sonido reciben bounds; Historial contenido
  reservado. Un Música, sin popover ni segundo footer. Escape/foco local y hits
  exteriores pertenecen al shell. SessionOverlayPresented se conecta explícitamente:
  las notas actuales son inline y no excluyen Música como un overlay completo.
- Se conectan CalendarAgendaView/CalendarPreparationView, opciones Calendar y export
  de Historial, tema, menú, status/notch, cierre/reinicio y acciones de Sonido.
  El disclosure de agenda/preparación aún requiere contraste final con legacy;
  conservar capacidades no acredita paridad visual completa.
- DesktopProduction conserva el directorio raíz de la biblioteca legacy (Music/,
  music-index.json), los recursos music del bundle y la identidad de preferencias.
  Sus factories reales solo se compilan en fixtures; no se ejecutan contra datos
  personales. DesktopLaunch sí se ejecuta con servicios inyectados y ventana oculta.

## Packaging y verificación

`build.sh` ahora compila DesktopComposition y native-entry/main.swift; empaqueta
bibliotecas Swift, icono y música, sin web/HTML/JS de producto ni WebBridge. WebKit
solo aparece en SoundAdapter/YouTube. La identidad requerida FYT3CY62ZP se resuelve
por SHA-1 para evitar el error de codesign al recibir el nombre con tilde.
Los módulos copiados también se firman. Build_state comprueba sus hashes para
reutilización, además del ejecutable y las entradas/receta.

El runner legacy conserva su receta en build_legacy_reference.sh y su bundle en
build/legacy-reference. El grupo swift-desktop compila la entrada de producción y
su paquete ad hoc, sustituye únicamente la entrada por el harness inyectado y
conserva módulos reales. No se usa una suite web verde como prueba de esta app.
No se han eliminado ni relajado escenarios ni comparaciones de píxeles.

### Evidencia observada

Primer RED funcional: build/b3-first-red, invalidTransition al drenar una edición
seguida de borrado sin callback. Corrección en CalendarHistoryMutation y GREEN en
build/b3-first-green. Crash checks usan procesos que salen realmente con 73 en:
antes del callback; tras primera escritura parcial; reconciliado antes de ACK;
efecto externo antes de persistir acuse. Reapertura/replay repetidos verifican
journal/compensaciones vacíos y eventos sin pérdida/duplicados. También lifecycle
antes de wake y tras guardar evento externo antes de acuse. Todos módulos reales;
solo CalendarService externo fake y durable.

`20261024-231950-460325-1d96f5d6` (255.25 s): feedback parcial; fallaron contrato
antiguo soundPopover (compilación), objetivo de plan fresco y audio. Se corrigieron
los dos primeros. snapshotUnchanged:true; sourcesUnchanged:false por correcciones
durante feedback, no es una entrega. No se modificaron las entradas congeladas.

`20261025-022725-548924-2c60b786` (242.06 s): snapshot/sourcesUnchanged:true;
13 grupos verdes, 227 unit/tooling; swift-desktop 51; swift-integration 38;
SessionFeatures 178. Fallos conservados: shell comparación estricta y SoundAdapter.

`20261025-024740-253671-31aadd7f` (58.50 s): unit 227 y Desktop 59 verdes;
se añadió expiración del toast, hits exteriores y fase antes de audio. El chequeo
no acredita entrega porque un ensayo posterior de opacidad cambió fuentes.

`20261025-024843-147622-4e516a2e` (98.42 s): Desktop 59, Session 108,
SessionFeatures 178, unit 227 verdes. Shell y native-audio fallan. Ensayo de
isOpaque no resolvió el pixel check; se retiró. Corrección posterior de ruta de
biblioteca invalida composición según el mapa. Pasada actual anotada debajo.

Las cinco evidencias originales B2 están enlazadas por symlink en runtime, sin
editar informes ni cadenas. Cambios de composición, infraestructura y herramientas
invalidan su aplicación al nuevo grafo según selector; no se fuerzan verdes.

### Bloqueos que requieren revisión de Astra

1. `swift-shell`: la guarda exacta de centro falla. Medición de los PNG light-560:
   seis muestras distintas entre 0..1119 x 104..1143; delta RGB máximo observado
   0.003303468 (inferior a 1/255 tras conversión deviceRGB). No se ha demostrado
   causa; no se acepta como intermitencia resuelta ni se cambia tolerancia.
   Las imágenes se han inspeccionado: no se aprecia desplazamiento, pero eso no
   satisface la comparación exacta. La comparación es entre dos pantallas Swift,
   no una demostración de paridad web.
2. `swift-sound-adapter`: AVAudioPlayer.play devuelve false en audio silenciado.
   Reproducción dirigida del mismo binario también falla (build/b3-sound-diagnostic).
   `native-audio` legacy falla igualmente: reloj white no avanza con volumen cero.
   Hay salida integrada por defecto a 96 kHz según lectura de system_profiler;
   no se ha identificado causa ni cambiado dispositivo, volumen, permiso o daemon.
3. Falta paridad visual/funcional completa contra B0 y entrega `deliveryReady:true`.
   No se declara la migración terminada ni se retira la referencia legacy.
   Las pruebas inyectadas no acreditan YouTube/EventKit reales, paneles del sistema,
   audio audible, VoiceOver ni superficies físicas notch/status; sus factories
   compilan y las políticas/vistas tienen pruebas por módulo.

Sin instalación, push, PR, apertura de app personal, escritura de state personal,
permisos, tcc/keychain, foco global ni limpieza de evidencia. No CPU/energía medidos.


## Cierre de este encargo de implementación

Estado de código: `38847c2` (base explícita conservada). Build actual:
`build/Deep Work.app`; `zsh scripts/build.sh` retorno 0 en
build/b3-native-current.log. `codesign --verify --deep --strict` retorno 0;
Authority Apple Development: Ángel Gallego (FYT3CY62ZP), comprobado en
build/b3-native-signature.txt. Inventario de build coincide con fuentes actuales.
Resources no contiene .html/.js ni web. No instalada ni abierta.

`20261025-025042-962942-ae636bc1`, retorno 0, 66.67 s:
unit 227 + swift-integration 38 + swift-desktop 59 = 324 comprobaciones.
passed/snapshotUnchanged/sourcesUnchanged:true. Incluye el directorio de biblioteca
corregido y retiro del ensayo de opacidad. No prueba factories personales reales.

Se revisaron diff/contratos y PNG reales: session/history/calendar/sound en tamaños
420x520/560x660 y ambos temas; preparación/agenda en ambos temas. Se corrigió pie
Calendar solapado, fila agenda truncada/alineación y hosting. Continúa pendiente
comparación final exhaustiva con B0, especialmente disclosure de preparación.
No se declara paridad total por inspección de estas capturas.

`zsh scripts/check.sh` sin flags, retorno 1, build/b3-delivery-gate.log:
preflight rechazó iniciar grupos costosos por faltar revisión registrada vigente
con feedback pertinente verde. Los fallos de shell/audio siguen abiertos; no se
fabricó review ni delivery.json. **No existe deliveryReady:true para este B3.**
No se ejecutó otra completa ni se borraron verdes. Antes de una entrega futura:
resolver guardas/audio y paridad; regenerar solo evidencia invalidada/faltante
según selector; registrar revisión válida; ejecutar check sin flags.

Medidor ejecutado una vez al cierre: /tmp/deepwork-swift-b3-integration-usage.json,
result incomplete. Ventana compartida desde 2026-10-24T22:59:32Z; no atribuir su
consumo al implementador ni a B3 individualmente. Sin medición de CPU/energía.


## Cierre final B3 — verificado, 25/10/2026

Responsable único: GPT-6.1 Sol medium/default; Astra coordina. Inicio UTC
2026-10-25T10:40:07Z. Base explícita y HEAD inicial comprobados:
`537e4ff735200093d948a960ca63c8763ac07ce7`; binding T3
`t3-38c5b9e1`, rama `t3/complete-swift-audio-closure`. Sin subdelegación.
Medidor local encargado a Sol una sola vez al cierre:
`/tmp/deepwork-b3-final-closure-usage.json`; ventana compartida, sin atribución
individual ni medición CPU/energía.

Se consultaron angl-development, verification-loop, pruebas-por-impacto, medición
de delegacion-t3, Ponytail y los mapas/evidencias B2/B3. El contrato no cambia:
NativeRuntime posee documento/Sessions únicos y drain serial durable; composición
conecta capacidades y Timer sin otro dueño de registros. Se revisaron manifiestos,
interfaces y guardas <=100 líneas, entrada y packaging Swift. No se redefine UI.

Contraste de `t3-e143e78f/build/b3-parity-final-evidence.json`: 612 hashes iguales
al árbol actual, cero diferencias. Enlaces originales y cadenas completas en
`build/b3-final-closure/original-runtime-links.json`; no se reescriben reports.
Se inspeccionaron directamente PNG actuales de Desktop light420-prepared-saved y
dark560-history: preparación/CTA/Agenda/Guardado y acciones visibles, gráfico y
objetivos, sin nuevo defecto identificado. La revisión completa anterior conserva
sus límites de raster/controles; no se afirma igualdad pixel absoluta.

AGENTS.md local recupera solo el mapa Swift de 193b0f4. Se conservan reglas,
restricciones y referencia legacy. Astra debe reconciliar ese parche con la edición
ajena de retención en raíz: no reemplazar AGENTS entero ni incorporar cambios
ajenos. Este bloque no escribe el checkout raíz.

### Resultado final y límites

`zsh scripts/build.sh`, retorno 0: producto actual firmado en
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-38c5b9e1/build/Deep Work.app`.
`codesign --verify --deep --strict`, retorno 0; Authority Apple Development:
Ángel Gallego (FYT3CY62ZP). Fuentes/receta/recursos y huella de binarios coinciden
con source-manifest. Resources no contiene web/HTML/JS legacy. Inventario de archivos,
hashes y firma: `build/b3-final-closure/signed-build-evidence.json`, logs contiguos.
Huella nativa `880d4a05546e1c3c86f06de30aadb103c254caffb03871bd1cac614a97cf0377`;
huella binarios `0e78b642689279fc9490bc4e73d23e3069284115f2fb73c6be4c7be2d337041d`.
No se abre ni instala.

`zsh scripts/check.sh` **sin flags**, retorno 0, run
`20261025-104339-594581-a49a7284`: 4.009 checks ejecutados en 512,140 s, 32 grupos.
`passed/snapshotUnchanged/sourcesUnchanged:true`. Cobertura total 41 grupos con
4.931 checks, incluidos 9 grupos vigentes consumidos de evidencia original.
No son 4.931 ejecuciones nuevas. `swift-integration` 38 y grupos de dominio/
persistencia nativos pasan ahora; Desktop 207/Shell 122 y UI final se acreditan
por contenido idéntico, sin sustituirlos por los grupos legacy.

Recibo absoluto:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-38c5b9e1/verification/runtime/20261025-104339-594581-a49a7284/delivery.json`.
`deliveryReady:true`, `missingGroups:[]`; contraste local de 612 hashes contra
árbol actual, cero diferencias y entorno compatible. Review previa válida:
`build/reviews/b3-final-closure.json`. Procedencia/SHA256 del recibo y summary en
`build/b3-final-closure/delivery-current-contrast.json`. Sin editar entradas durante
la pasada final ni repetir suite completa después. Cambios posteriores solo docs.

Audio actual se acredita por run `20261025-104104-339769-12a45cd5`, no por B2:
SoundAdapter 32, native-audio 47, unit 227; 306 checks/77,87 s y tres flags true.
El fallo temporal anterior permanece sin causa demostrada. Paridad funcional y
geométrica dentro del alcance B3 comprobada; diferencias de raster/controles
AppKit documentadas, sin igualdad pixel absoluta. No se han probado servicios
YouTube de red, EventKit personal, audio audible, paneles personales del sistema,
VoiceOver ni superficies físicas notch/status; sus dobles/políticas/renders y
factories compiladas no sustituyen esa evidencia. No se afirma ahorro CPU/energía.

El cierre técnico B3 queda acreditado por estos artefactos, sujeto a revisión e
integración de Astra; las secciones anteriores son historial de las pasadas rojas
y parciales, no bloqueos actuales de entrega. La intermitencia de audio conserva
su límite causal abierto. Contratos/APIs no cambian en este bloque.

Retención: no se borra nada, 0 bytes liberados. Inventario completo en
`build/b3-final-closure/retention-inventory.json`; conserva final, todos los runs
locales/vinculados, snapshots, cadenas transitivas originales y evidencia firmada.
Incluye un único candidato temporal propio (/tmp, extracto AGENTS) de mantenimiento
opcional; ningún worktree ajeno se limpia. Astra debe conservar estas cadenas
al integrar y reconciliar el parche limitado AGENTS con su diff ajeno de retención.

Medidor local ejecutado **una sola vez**, retorno 0, result `passed`:
`/tmp/deepwork-b3-final-closure-usage.json`, UTC10:40:07Z–10:53:48Z.
Ventana compartida: dos sesiones Codex y una Claude; no atribuye consumo individual
ni permite sumar ventanas solapadas. Solo registros locales; inferencias activas
pueden faltar y caché/tokens no equivalen a cuota. Documentación/commit de cierre
posteriores a esa lectura no se vuelven a medir.
