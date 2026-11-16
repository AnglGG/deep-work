# Verificación vigente

## Módulos y selección

Cada manifest anidado `native-swift/**/module.json` declara sus suites dentro de
`tests`, fixtures y referencias visuales propios. `tests.suites` permite recorridos
independientes del mismo dueño sin crear un módulo de producto ficticio. El runner,
la captura de entradas, la selección y los recibos comunes permanecen en
`verification/`; sus pruebas están en `verification/tests`. Las herramientas de
build/registro tienen pruebas en `scripts/tests`. No existe `tests/` en la raíz.

```sh
python3 scripts/swift_targets.py build/calendar-module --module CalendarDomain
python3 scripts/swift_targets.py build/calendar-checks --module CalendarDomain --test
zsh scripts/verify.sh swift-calendar-domain
zsh scripts/verify.sh swift-sound-domain
zsh scripts/verify.sh swift-assistant-domain swift-assistant-adapter # IA: contexto por flujo, propuestas y claude aislado (proceso simulado, nunca el CLI real)
zsh scripts/verify.sh swift-assistant-ui # panel de la IA y lista de propuestas: bloqueo, destinos, Cierre y renders claro/oscuro 400/300
zsh scripts/verify.sh swift-activity-domain swift-activity-adapter # uso Mac/iPhone; Biome sintético
zsh scripts/verify.sh swift-tasks-domain swift-tasks-adapter # Todoist/Notion stub HTTP, sin red ni llavero
zsh scripts/verify.sh swift-routines-domain swift-capture-domain swift-capture-ui # rutinas locales, parser ⌘K y panel offscreen; ⌥Space se registra y libera una vez
zsh scripts/verify.sh swift-mcp # MCP local: HTTP real por 127.0.0.1, token, Origin/Host, límites y solo propuestas
zsh scripts/verify.sh swift-tasks-ui # columna Hoy/Mañana/Bandeja, fila y edición en línea; PNG claro/oscuro fuera de pantalla
zsh scripts/verify.sh swift-planner-ui # calendario del organizador: capas plan/real, interacciones y renders Día/3 días/Semana
zsh scripts/verify.sh swift-integration swift-desktop
python3 -m unittest discover -s scripts/tests -p test_colocated_modules.py
zsh scripts/check.sh --contracts
```

`--module` compila la unidad y sus dependencias reales; `--test` añade únicamente
los proveedores del harness. No es despliegue parcial de la app. `sources` excluye
`tests` en cualquier nivel y las builds de producto no habilitan `-enable-testing`.
Las huellas de producto excluyen tests; el inventario de verificación sí incluye
su contenido, fixtures, PNG y herramientas, también en la copia congelada.

Selección comprobada por `test_colocated_modules.py`:

- Implementación interna de SoundDomain → unit + swift-sound-domain.
- Test de SoundDomain → unit + su suite; journal de Sessions → su suite persistence.
- Contrato D2D de SoundDomain → su suite, Adapter, UI y composición consumidora.
- Contrato común, manifest con impacto global, herramientas o ruta desconocida →
  ampliación conservadora. Archivos con declaraciones públicas fuera de D2D y
  fuentes eliminadas incluyen consumidores conservadoramente. La selección de consumidores viene del grafo de imports
  declarado y de enlaces test-only, no de proximidad de carpetas.

Un cambio interno se comprueba por la interfaz del dueño. Si cambia su significado
externo, incluye el contrato y sus consumidores en el alcance; las pruebas locales
no demuestran por sí solas ausencia de regresiones de integración. Los grupos
compuestos mantienen casos sobre documentos, journals, crashes y vistas reales.

## Cierre trazable

```sh
zsh scripts/check.sh --snapshot build/tarea-base-unica.json
zsh scripts/check.sh --quick
# Cuando cambia interfaz, obtener y revisar renders afectados:
zsh scripts/check.sh --prepare
zsh scripts/check.sh --record-review build/reviews/tarea-unica.json --note 'Diff y evidencia revisados' --visual-evidence RUTA_PNG_REAL
zsh scripts/check.sh
```

La última orden es la puerta de entrega por impacto. Solo `deliveryReady:true`
para entradas actuales acredita cierre. `--quick`, `--prepare`, `--working-tree`,
`--since`, `--base` y `--group` son feedback. Se conserva evidencia verde por
contenido/entorno, incluidos grupos independientes de runs parcialmente fallidos;
no hay completa adicional por rutina. Ediciones invalidan solo evidencia afectada.
El review registrado es atestación del agente, no nueva aprobación del usuario.
No se edita durante la pasada final. SnapshotUnchanged acredita la copia;
sourcesUnchanged acredita que sigue coincidiendo con el árbol actual.

Los grupos Swift construyen harnesses ocultos sin fabricar un bundle legacy.
`swift-desktop` empaqueta el grafo real, firma ad hoc su copia y sustituye solo la
entrada por el harness. `swift-integration` comprueba disco/replay en procesos
separados. El IFrame offline no acredita reproducción YouTube real ni EventKit real.
Audio local usa AVFoundation silenciado. Prueba YouTube con red, explícita y fuera
 de los grupos offline (vídeo público, volumen 0, host siempre oculto):
 `SoundAdapterChecks DIRECTORIO_NUEVO --youtube-network` tras compilar con --test.
 Captura estado real y errores en youtube-network.json; no usa cuentas ni instalada. Los diagnósticos visibles son opt-in y no
se ejecutan por los grupos ordinarios. Sin foco, input global ni app personal.

Las cadenas legacy de referencia se mantienen en `group_manifest.py`; sus escenarios
viven en `web/<dueño>/tests/scenarios`, resueltos por `scenarios.py`. La suite Node
vive en `web/<dueño>/tests`. Los probes nativos están en `native/<dueño>/tests`.
Se conservan las 168 instancias originales más ampliaciones y cadenas de restore.
Solo `build_legacy_reference.sh` construye esa referencia, nunca producto Swift.

## Instalación y retención

Compilar no instala. `zsh scripts/build.sh` empaqueta y firma con Apple Development
FYT3CY62ZP; las copias aisladas se firman ad hoc. Una instalación requiere artefacto
exacto, recibo vigente, firma y contenido comprobados; intercambio atómico en el
mismo filesystem, app sin procesos, backup íntegro y rollback comprobable. No se
abre automáticamente ni se escriben datos personales como parte de verificar.

Evidencia de la instalación anterior conservada en su origen:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-ce10f9ce/verification/runtime/20261025-165315-297169-8216bae0/delivery.json`.
Candidata firmada: `t3-ce10f9ce/build/Deep Work.app`. Evidencia del intercambio:
`t3-520f17a1/build/video153440-installation/`. Backup documentado:
`~/Applications/Deep Work Backups/20261025T170621Z-5c2dc9e3/Deep Work.app`.
Estos originales, sus cadenas transitivas, `build/verified` y `build/installed-*`
son intocables en esta tarea. Las nuevas rutas fuente no reescriben recibos viejos.

Última instalación autorizada («Instálalo»), 25/10/2026 18:36:21Z: candidata
`t3-90c669bd/build/Deep Work.app`, manifiesto `build/modular-cleanup-product.json`
y recibo `verification/runtime/20261025-181412-497256-ec3d3d6a/delivery.json`
del mismo origen. 664 inputs coincidentes en origen y base `07a4c063`; 45 grupos
acreditados, sin recompilar ni repetir suites. Instalada en `~/Applications/Deep Work.app`:
23 archivos/15 dylibs, fingerprint `63d892cf18916be38f075c25eb075e12c6f3dcbe557b666362995f1df2ea4ac9`,
firma strict/deep válida FYT3CY62ZP, Team P8S62G64UF, ID local.angel.deepwork.
Backup nuevo: `~/Applications/Deep Work Backups/20261025T183621Z-dbb9d552/Deep Work.app`;
cuatro anteriores conservados. Sin procesos, cierre ni apertura. Estado privado
idéntico durante el swap final (hash y metadatos solo en memoria).
Intercambio reversible `renameatx_np(RENAME_SWAP)` tras `ditto --rsrc --extattr --acl`.
Rollback anterior ejecutado y contenido/firma restaurados: macOS añadió
`com.apple.macl` al renombrar; se excluyó solo ese atributo gestionado por el SO
sin modificarlo. El primer comprobador falló antes del swap por API Python xattr
no disponible. Ese intento de rollback no completó comparación de estado;
el intercambio final sí. Staging fallido `~/Applications/.Deep Work-stage-20261025T183550Z-9083dbe3.app`
y reserva de backup vacía del mismo tag conservados. Para deshacer, con app
sin procesos, verificar backup, intercambiar atómicamente y conservar ambas versiones;
no ejecutar el backup ni escribir datos. Evidencia/scripts/incidentes locales:
`t3-2397cd65/build/modular-cleanup-installation/`. No se afirma aceptación personal.

Acceso global a Calendario, caducidad de notch y retirada de solapes de Sesión:
`Calendar/UI/tests/SettingsChecks.swift` comprueba permiso/activación separados,
destino editable, visibles independientes, vacío intencional, errores y borrador.
`Composition/Desktop/tests/CalendarSettingsChecks.swift` recorre menú→panel desde
las tres pestañas, guarda/reabre y reinicia el runtime con sesión intacta; sus PNG
420/560 claro/oscuro montan el contenido real en un host oculto. No muestran el
popover del sistema ni acreditan su posicionamiento en pantalla/VoiceOver.
`SessionOverlapRemovalChecks.swift` impide reaparición por refresh/preparación.
`Shell/tests/CompletionLifecycleChecks.swift` usa Sessions, reloj inyectado y
SystemNotchSurface real con presentador oculto: cierre manual/automático,
cronómetro, pausa, undo/reanudación, fallo de escritura, Reduce Motion y notch
deshabilitado, caducidad sin interacción y no resurrección del registro terminado.
No se solicitan permisos EventKit reales ni se abren Ajustes del Sistema.

Organizador (`Composition/Desktop/tests/Organizer*Checks.swift`, modo
`--organizer-only` del harness): ventana compuesta, acciones de tareas y planificador,
IA/propuestas y `OrganizerDayChecks` (⌘K, «Marcar hecha» tras la sesión, «Cerrar el
día» con reloj inyectado y cambio de hora, MCP `readDay`/propuestas, «Ajustes» y
organizer.json ausente/por defecto/no válido). Todo con fakes (`OrganizerFixtures`):
sin red, llavero ni servidor real; las ventanas siguen ocultas. PNG revisados:
`organizer-closeday-{normal,compact}-{light,dark}.png` y
`organizer-settings-{light,dark}.png`; Shell añade `notch-notice.png`.
`OrganizerProjectChecks`: projects en organizer.json, reglas automáticas y elegidas,
filtro recordado, 35 % en el calendario y guardado solo de `projects` con 0600. Look:
`proyectos-{a,b,c,d}[-oscuro].png` y `ajustes-proyectos[-oscuro].png` (logos dibujados
en el test, nunca imágenes personales).
Bloques: `BlockChecks` (PlannerUI) cubre reglas de repetición, editor (fechas, validación,
invitados, todo el día, menú y panel de repetición, esc/⌘↵), tarjeta, atajos, menú
contextual, ⌥-arrastrar, diálogo de alcance y toast; look `block-popover`, `block-editor`,
`block-editor-repeat` y `block-gesture-{move,resize,create,toast,repeat}` en claro y oscuro.
`OrganizerBlockChecks` (Desktop) escribe de punta a punta en el Google falso: crear en línea
y con editor, tarjeta propia/ajena, editar, duplicar, copiar/pegar, color, eliminar con
«Deshacer» y ⌘Z, alcance de series (`saveSeries`/`deleteSeries`) y teclas por el shell.
Reconectar: `BlockEditorChecks` (CalendarDomain) distingue `signin` de `error` y prueba
`reconnect`; `GoogleChecks` comprueba `signsIn` y que sin token se lanza el inicio de sesión
(falso, nunca el llavero real); `OrganizerReconnectChecks` cubre píldora, eventos «sin
actualizar» de solo lectura, popover, «Ahora no» y «Reconectar». Look `reconectar[-oscuro].png`.
`OrganizerDayPlanChecks`: duración al soltar (+25 %, cancelar no escribe), regla de
entregas (4 h/5 h avisa, 10 h no), marcas y entregas fuera de la columna, repaso
(vencidas Hoy/Soltar/Borrar, estimar, apertura única y «Listo» persistido) y bloques
compartidos (atención, subtítulo, capacidad, «Deshacer», Completado/Parcial).
Renders `repaso-del-dia.png` y `duracion-al-soltar.png`.

## Guardas y pruebas de comportamiento

Los harnesses pertenecen a su módulo y prueban resultados y contratos, sin exigir
un archivo de test por fuente, nombres `test_shouldX_whenY` ni un límite de líneas.
Se conservan los escenarios existentes, incluidos los reorganizados previamente;
retirar la regla de espejo no elimina pruebas de comportamiento.

El compilador incluye pruebas anidadas; un subdirectorio con `main.swift` delimita
otra suite y se excluye. La misma enumeración alimenta la guarda de aislamiento.
Siguen activos dueños, dependencias, imports, separación de producción/tests y
prohibición de efectos externos o activación del escritorio en los fixtures.
Argumentos, delta de tarea y certificación conservan `check.sh` como entrada;
las tablas legacy se componen con los contratos Swift sin cambiar su prioridad.

`MailboxWakeupChecks` prueba recepción asíncrona real por archivos, lotes que
superan el máximo de una pasada, parada/reinicio y ausencia de sondeo en reposo.
`mailbox-work.json` cuenta exploraciones del directorio, no porcentaje de CPU
de toda la app. Los casos existentes siguen cubriendo autorización, edición
durable, versiones obsoletas, respuesta perdida y el cliente Python real.
