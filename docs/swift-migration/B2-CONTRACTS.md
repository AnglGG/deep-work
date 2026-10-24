# B2 — base común para cinco frentes

Responsable de implementación/verificación: Sol. Coordinación/integración: Astra.
Inicio UTC: 2026-10-24T21:38:44Z. HEAD inicial comprobado:
`22c54416c34ada5c3a974303d6dc84242c226d3f`, árbol limpio.
Ángel confirmó «Sí, delega todo lo necesario» para esta migración. Sustituye aquí
la prohibición antigua; no modifica preferencias globales ni autoriza subdelegación
anidada. Este bloque no ha delegado, cambiado el binding, instalado ni hecho push.

## Registro y compilación

Cada módulo posee `native-swift/<Nombre>/module.json`, fuentes `**/*.swift`, API
`apis/domain_to_domain/`, y sus adaptaciones de otros módulos en `interfaces/`.
No hay lista de cinco targets en el compilador ni en las guardas. El manifiesto
incluye dueño, estado, consumidores reales, dependencias, frameworks, fuentes,
impacto y contrato de pruebas. `scripts/swift_registry.py` valida el mismo registro
que consumen swiftc, contratos, grupos y harness. No es un cargador de plugins.

Ejemplo para un frente nuevo (el archivo no se añade hasta tener código/pruebas):

```json
{
  "name": "HistoryUI", "owner": "history", "state": "drafts and derived history",
  "api": "apis/domain_to_domain", "sources": "**/*.swift",
  "consumers": ["verification"], "dependencies": ["Sessions", "Contracts"],
  "frameworks": ["Foundation", "AppKit"], "extraSources": [],
  "kind": "ui", "impact": "local",
  "tests": {"group": "swift-history", "harness": "verification/swift-modules/HistoryUI",
            "runner": "module", "visual": true}
}
```

`kind` es rules/adapter/ui/composition; rules admite únicamente Foundation.
Dependencias y consumidores desconocidos, ciclos, manifiestos con claves extra,
fuentes sin dueño, imports no declarados o fuera de interfaces, `@testable` en
producción y fuentes Swift >100 líneas fallan. El único extra legacy permitido
es StateStore en Infrastructure. Solo composición puede importar módulos fuera
de interfaces. Los frameworks permitidos son explícitos; no se aceptan imports
ocultos/desconocidos. Las API del proveedor se consumen mediante aliases/adaptadores
locales; no se exportan tipos internos. El compilador prueba esa frontera también.

Comprobar un módulo y su cierre de dependencias, sin compilar los otros frentes:

```sh
python3 scripts/swift_targets.py build/history-modules --module HistoryUI
python3 scripts/swift_targets.py build/history-fixture --module HistoryUI --test
zsh scripts/check.sh --group swift-history
```

Un harness nuevo vive en `verification/swift-modules/<Nombre>/*.swift`, con main.swift.
Recibe el directorio aislado como argv[1], produce `native-module.json` con passed,
checks no vacíos (name/passed), verification.becameActive:false,
windowCountVisible:0 y nativeAudio.outputMuted:true. Debe observar esos valores si
usa AppKit/audio; no declarar un valor constante sobre efectos que sí ejecuta.
AppKit usa `.prohibited`, ventanas ocultas y eventos locales. El grupo se descubre
sin editar runner/group_manifest/contracts. Los harnesses B1 mantienen sus recorridos,
restauración en proceso separado, capturas, compatibilidad JS y pruebas negativas.

Los manifiestos, fuentes y harnesses están en el inventario congelado/hash existente.
La selección sigue dependencias inversas transitivas hacia consumidores, incluye
pruebas del proveedor y de sus consumidores, y nunca reduce la cobertura legacy.
Infrastructure, Contracts, Composition y herramientas compartidas seleccionan todos
los grupos. Nuevos módulos tienen contratos rápidos/integración/visual derivados
del mismo manifiesto. Cambiar un manifiesto/harness invalida la evidencia de sus
consumidores. No cambiar impact para ocultar una dependencia compartida.

## Un documento, capacidades restringidas

`CompatibleDocument.open(directory:)` es el único dueño del envelope Swift por ruta
canónica dentro del proceso. Aperturas repetidas devuelven la misma identidad; un
registro débil evita retener documentos cerrados. No existe init público alternativo.
Cada puerto retiene ese dueño; ni CompatibleSessionStore ni ajustes cachean envelopes.
Una transacción toma la última copia confirmada, aplica solo su escritura, serializa
con StateStore atómico y publica memoria después del acuse. El lock serializa acceso
a documento; las reglas y callbacks de dominios siguen ordenadas por composición/main.
No autoriza dos dueños lógicos de Sesiones ni dos procesos escribiendo el mismo archivo.
No hay reconciliación con un escritor externo: la app legacy conserva sus datos y el
camino Swift utiliza solo fixtures hasta el corte B3.

| Capacidad entregada al dominio | Escritura exclusiva |
|---|---|
| document.sessions() / SessionStorage | active, sessions; settings.minutes/mode/kind |
| calendarSettings() / CalendarSettingsStorage | calendarEnabled, calendarID, calendarVisibleIDs, calendarOverrides, calendarPlans |
| soundSettings() / SoundSettingsStorage | sound, trackID, volume, pauseSound, youtubeURL, youtubeLibrary, youtubeShuffleEnabled, youtubeIndex, youtubeTime, youtubeShuffle |
| appearanceSettings() / AppearanceSettingsStorage | appearance |
| progressSettings() / ProgressSettingsStorage | dailyGoalMin, objectivePeriod |

Las claves de ajustes son las del `web/state/access.js` real. Los puertos solo leen
su selección, rechazan íntegro un patch con una clave ajena y no conceden acceso al
documento. La infraestructura transporta StoredValue/SettingsPatch (Contracts,
Foundation, sin dependencias hacia dominios); la validación de producto y autoridad
lógica pertenecen a cada dominio. Eliminar clave es explícito y diferente de null o
lista vacía. Si un patch elimina y escribe la misma clave, la escritura prevalece.
Sesiones conserva sus tipos y puerto entrante; sus reglas no importan infraestructura.

Version/settings desconocidos/active/sessions/calendarDeletions y atributos antiguos
se conservan; el documento nuevo arranca con version:1. StateStore rechaza versiones
no compatibles en escritura, sin convertirlas silenciosamente. Lectura ilegible
conserva original y backup y propaga error; no cachea un envelope vacío. Fallo de
escritura conserva memoria y bytes confirmados; reintento mezcla cambios confirmados
intercalados. El rollback de reglas Sesiones permanece en su dueño, incluido finish.
La cola calendarDeletions se conserva intacta en B2: ningún puerto de ajustes puede
reescribirla; si el ledger necesita mutarla, el integrador añadirá una capacidad
específica antes de integrar ese recorrido, nunca un acceso general al documento.

## Cierre mínimo y edición de Historial

`SessionCompletionCommands` contiene exclusivamente updateNote y undoFinish. UI y
SessionComposition dependen de esa capacidad estable; ya no dependen de un protocolo
de edición de Historial. Se conserva el comportamiento y los mismos handlers reales.
La implementación actual vive en `Sessions/features/completion/`.

Historial añade su protocolo/factory separado en `Sessions/apis/domain_to_domain/history/`
y extensiones en `Sessions/features/history/`. Dentro del módulo puede resolver el
dueño ActiveSessions desde SessionsReading y utilizar su transacción existente.
No añade requisitos a SessionsAPI/SessionCompletionCommands ni modifica la composición
para que compile Sesión. Los nuevos comandos se conectan por Astra al integrar;
no se inventan aquí firmas de funciones futuras de producto ni un segundo almacén.

## Límites concretos de los frentes

| Frente | Paths exclusivos de escritura | Entrada / salida y dueño |
|---|---|---|
| Sesión | Sessions/features/active/SessionLifecycle.swift, Sessions/features/duration/, Sessions/features/completion/, Sessions/features/session/, Sessions/apis/domain_to_domain/active/, SessionUI/ y verification/swift-modules/SessionFeatures/; opcional SessionFeatures/module.json y sus fuentes | Commands/Reading/Completion; posee ciclo, borradores/gestos; produce intenciones, jamás escribe ajustes ajenos |
| Historial/Progreso | Sessions/features/history/, Sessions/apis/domain_to_domain/history/, HistoryUI/, Progress/, verification/swift-modules/{HistoryUI,Progress}/ | Reading por valor; extensiones transaccionales en dueño; ajustes de progreso por puerto; deriva agregados/exportación, sin copia autoritativa |
| Calendario | CalendarDomain/, CalendarUI/, CalendarAdapter/, verification/swift-modules/{CalendarDomain,CalendarUI,CalendarAdapter}/ | Reading + CalendarMetadata + CalendarSettingsStorage; posee planes/visibles/rangos/ledger y entrega intenciones; no escribe tiempo |
| Sonido | SoundDomain/, SoundUI/, SoundAdapter/, verification/swift-modules/{SoundDomain,SoundUI,SoundAdapter}/ | SessionSoundIntent, SessionAudioControl, SoundSettingsStorage; posee biblioteca/cola/motores; solo adaptador YouTube puede conservar WebKit |
| Shell | AppShell/, verification/swift-modules/AppShell/ | Reading/Commands, ShellSessionStatus, AppearanceSettingsStorage; posee navegación/tema/lifecycle y aloja vistas, sin estado de Sesión duplicado |

Paths relativos a native-swift salvo verification/. Los nuevos módulos llevan sus
propios manifiestos; carpetas por feature dentro de Sessions se descubren sin tocar
su manifiesto. Pruebas adicionales pertenecen a los paths del frente; el harness
compartido verification/swift/ permanece reservado al integrador.

Reservados a Astra/integrador: Sessions/core/, SessionPorts.swift, SessionRecord.swift,
CalendarMetadata.swift, SessionCompletion.swift, ActiveSessions.swift, manifiesto Sessions,
Contracts/, Infrastructure/, Composition/, scripts/, runner/contratos compartidos,
arranque native/App/, fuentes legacy, docs comunes y registro de RESULTS/STATUS.
SessionUI/interfaces/Sessions.swift conserva la capacidad mínima fijada; Sesión puede
añadir otras interfaces propias, Historial no toca este archivo. Una nueva necesidad
común se propone al integrador, se comprueba y se integra antes de los consumidores.
Cada hijo añade su evidencia a su documento de frente, sin competir por RESULTS.

Shell recibe `SessionScreen(..., chrome: .shellOwned)` (o el mismo parámetro de
SessionComposition). No dibuja la navegación ni Música provisional de B1. El default
.reference mantiene la referencia B1. El contenido conserva geometría de ventana
560×660/420×520: cabecera de 52/36 pt y pie de 88/80 pt reservados; shell coloca su
chrome en esas bandas sin reenmarcar el dial. La pantalla no navega ni reproduce
música por dibujar esa referencia. Shell aloja la vista completa y conecta sus
propios controles; no edita SessionDrawing/SessionScreen ni añade otro pulse.

## Aceptación, feedback e invalidación

- Base: tooling de registro rechaza frontera/dueño/ciclo/clave desconocida; swift-session
  compila y ejecuta cinco módulos desechables con manifiesto y harness propios, comprueba
  descubrimiento de grupos/contratos/selección transitiva y conserva el recorrido B1.
- Persistencia: intercalado Sesión→Calendario→Sonido→apariencia→Progreso→Sesión,
  rechazo atómico, eliminación/lista vacía, fallo real de archivo, rollback/reintento,
  restauración en proceso nuevo, carga antigua, backup/reintento y creación de documento.
- Shell: controles en vista hospedada, PNG reference/shell y comparación del centro
  sin diferencias; cabecera y pie distintos; app inactiva/ventanas ocultas.
- Cada frente ejecuta reglas y su grupo Swift nuevo, integración de sus consumidores
  reales y visuales B0 de sus estados. Escenarios B0-INVENTORY siguen obligatorios:
  legacy verde no acredita que un frente Swift haya alcanzado paridad.
- Infraestructura/estado/protocolos compartidos/herramientas invalidan cobertura amplia.
  Un cambio local sigue sus grupos y dependencias transitivas; no se reutilizan hashes
  incompatibles ni se borran informes. Revisar diff y PNG antes de registrar revisión;
  cierre con check.sh sin flags, deliveryReady:true y sourcesUnchanged:true.

No se implementan aquí los cinco frentes ni el corte de arranque. OpenGL sigue
siendo el adaptador deprecado de B1; su estrategia y las diferencias visuales B1
siguen pendientes. Servicios reales, VoiceOver, foco humano, hápticos y animación
visible no quedan acreditados por estos fixtures. Sin CPU/energía medida.
Medidor local una vez al cierre por Sol: /tmp/deepwork-swift-b2-foundation-usage.json,
ventana compartida, sin atribuir consumo individual.
